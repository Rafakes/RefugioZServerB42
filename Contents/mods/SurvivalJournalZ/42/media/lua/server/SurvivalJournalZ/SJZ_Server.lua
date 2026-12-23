require "SurvivalJournalZ/SJZ_Shared"
require "SurvivalJournalZ/SJZ_Crafting"
require "Logs/ISLogSystem"

SurvivalJournalZ.Server = SurvivalJournalZ.Server or {}
local Server = SurvivalJournalZ.Server
local SJZ = SurvivalJournalZ

Server.runtime = Server.runtime or {
    locks = {},
    tokens = {},
    applyingRecovery = {},
    observedXP = {},
    xpTrackingReadyAt = {},
    pendingXPChecks = {},
}
Server.runtime.observedXP = Server.runtime.observedXP or {}
Server.runtime.xpTrackingReadyAt = Server.runtime.xpTrackingReadyAt or {}
Server.runtime.pendingXPChecks = Server.runtime.pendingXPChecks or {}

local XP_TRACKING_WARMUP_MS = 2000
local ACTION_TOKEN_GRACE_MS = 10 * 60 * 1000
local EPSILON = 0.0001
-- Skills listed in the overwrite warning; the rest is shown as a count.
local OVERWRITE_WARNING_ROWS = 8
local TRAIT_DEFINITIONS_CACHE = false
local LEDGER_COMPACT_VERSION = 7
local RECOVERY_LIMIT_MIGRATION_VERSION = 1
local MAX_LEDGER_LIVES_PER_ACCOUNT = 3
-- Safety-valve TTLs for dead ModData that the normal flows never mark for
-- removal (e.g. an item burned or deleted outside the mod, or a player who
-- never returns). Long enough that no realistic playthrough trips them.
local ORPHAN_JOURNAL_TTL_MS = 120 * 24 * 60 * 60 * 1000
local ORPHAN_ACCOUNT_TTL_MS = 180 * 24 * 60 * 60 * 1000
-- A life that is no longer its account's active life (the character died) is
-- kept only as recovery history: journal claims/writers are keyed by its id.
-- Its startingRecipes/startingSkillXP baselines are never read again, and they
-- were the bulk of the ledger (up to ~25 KB per life). Wait a day before
-- dropping them so a death/respawn in progress is never touched.
local ARCHIVE_LIFE_AFTER_MS = 24 * 60 * 60 * 1000
-- Ledger housekeeping walks every journal and every life. Its shortest
-- deadline is a day, so once an hour (real time) is plenty.
local LEDGER_COMPACT_INTERVAL_MS = 60 * 60 * 1000

local function nowMs()
    return tonumber(getTimestampMs()) or 0
end

local function bracket(value)
    return "[" .. tostring(value or "") .. "]"
end

local function getPlayerSteamId(player)
    if not player then return "" end
    if player.getSteamIDString then
        local ok, value = pcall(function() return player:getSteamIDString() end)
        if ok and value and tostring(value) ~= "0" then return tostring(value) end
    end
    if player.getSteamID then
        local ok, value = pcall(function() return player:getSteamID() end)
        if ok and value and tostring(value) ~= "0" then return tostring(value) end
    end
    return ""
end

local function getPlayerPositionText(player)
    if not player then return "server" end
    local ok, value = pcall(function()
        return math.floor(player:getX()) .. "," .. math.floor(player:getY()) .. "," .. math.floor(player:getZ())
    end)
    if ok then return value end
    return "invalid object"
end

local function getPlayerName(player)
    if not player then return "server" end
    return tostring(player:getUsername() or player:getDisplayName() or "unknown")
end

local function writePerkAuditLog(player, action, details)
    local text = bracket(getPlayerSteamId(player))
        .. bracket(getPlayerName(player))
        .. bracket(getPlayerPositionText(player))
        .. bracket("SurvivalJournalZ " .. tostring(action))
    if details and tostring(details) ~= "" then
        text = text .. " " .. tostring(details)
    end

    if isServer() and writeLog then
        writeLog("PerkLog", text)
    else
        print(text)
    end
end

local function audit(action, player, details)
    if not SJZ.getSandbox("EnableAuditLog") then return end
    writePerkAuditLog(player, action, details)
end

local function journalActionLabel(kind)
    if kind == "record" then return "Write Journal" end
    if kind == "recover" then return "Read Journal" end
    return "Journal Action"
end

function Server.getAccountKey(player)
    if not player then return "unknown" end
    local steamID = ""
    -- Some B42 builds expose an exact string accessor and others only expose
    -- getSteamID() as a Java long. Never stringify that long through Lua: a
    -- 64-bit Steam ID can be rounded. The authenticated username is the safe
    -- server account fallback on B42.19.
    if player.getSteamIDString then
        local ok, value = pcall(function() return player:getSteamIDString() end)
        if ok and value then steamID = tostring(value) end
    end
    if steamID ~= "" and steamID ~= "0" then
        return "steam:" .. steamID
    end
    return "account:" .. tostring(player:getUsername() or player:getDisplayName() or "unknown")
end

local function isLegacyNumericSteamKey(value)
    return type(value) == "string" and string.match(value, "^steam:[%d%.]+[Ee][%+%-]?%d+$") ~= nil
end

-- Character ids currently mirrored in an online player's own modData. During a
-- session that table and ledger.characters[id] are the same Lua object, so a
-- life in this set must never be slimmed, whatever activeCharacters says.
local function onlineCharacterIds()
    local ids = {}
    if not (isServer and isServer()) or not getOnlinePlayers then return ids end
    local online = getOnlinePlayers()
    if not online then return ids end
    for i = 0, online:size() - 1 do
        local player = online:get(i)
        local playerData = player and player:getModData() or nil
        local sjzData = playerData and playerData[SJZ.MOD_DATA_KEY] or nil
        if type(sjzData) == "table" and sjzData.characterId then
            ids[tostring(sjzData.characterId)] = true
        end
    end
    return ids
end

-- Keeps every life record small:
--   * startingSkillXP drops perks at 0 (same meaning: readers default to 0);
--   * a life that is not active, not online and idle for a day loses both
--     baselines and is flagged archived. See ARCHIVE_LIFE_AFTER_MS.
local function slimCharacterRecords(ledger, now)
    local activeIds = {}
    for _, id in pairs(ledger.activeCharacters) do activeIds[tostring(id)] = true end
    local onlineIds = onlineCharacterIds()
    local archived = 0
    for id, character in pairs(ledger.characters) do
        if type(character) == "table" then
            local skillXP = character.startingSkillXP
            if type(skillXP) == "table" then
                local zeros = nil
                for perkId, value in pairs(skillXP) do
                    if not ((tonumber(value) or 0) > 0) then
                        zeros = zeros or {}
                        zeros[#zeros + 1] = perkId
                    end
                end
                if zeros then
                    for i = 1, #zeros do skillXP[zeros[i]] = nil end
                end
            end

            local idKey = tostring(id)
            if character.archived ~= true
                    and not activeIds[idKey]
                    and not onlineIds[idKey]
                    and (now - (tonumber(character.updatedAtMs) or 0)) > ARCHIVE_LIFE_AFTER_MS then
                character.startingRecipes = nil
                character.startingSkillXP = nil
                character.archived = true
                archived = archived + 1
            end
        end
    end
    if archived > 0 then
        print("[SurvivalJournalZ][ledger-compacted] archivedLives=" .. tostring(archived))
    end
end

local function compactLedger(ledger, includeJournals)
    if type(ledger) ~= "table" then return end
    ledger.journals = type(ledger.journals) == "table" and ledger.journals or {}
    ledger.characters = type(ledger.characters) == "table" and ledger.characters or {}
    ledger.activeCharacters = type(ledger.activeCharacters) == "table" and ledger.activeCharacters or {}
    ledger.pendingNewLife = type(ledger.pendingNewLife) == "table" and ledger.pendingNewLife or {}
    ledger.accountLastSeenMs = type(ledger.accountLastSeenMs) == "table" and ledger.accountLastSeenMs or {}

    local now = nowMs()
    local removedJournals = 0
    local removedOrphanJournals = 0
    if includeJournals ~= false then
        for uuid, journal in pairs(ledger.journals) do
            if type(journal) ~= "table" or journal.destroyed == true or tonumber(journal.boundItemId) == 0 then
                ledger.journals[uuid] = nil
                removedJournals = removedJournals + 1
            else
                -- Safety valve: an item destroyed/removed outside the mod's own
                -- flow (fire, rot, admin delete, another mod) never gets marked
                -- destroyed, so it would otherwise sit in the ledger forever.
                -- Only prune after a long real-time TTL with no confirmed sighting.
                local lastVerified = tonumber(journal.lastVerifiedMs) or tonumber(journal.createdAtMs) or 0
                if lastVerified > 0 and (now - lastVerified) > ORPHAN_JOURNAL_TTL_MS then
                    ledger.journals[uuid] = nil
                    removedJournals = removedJournals + 1
                    removedOrphanJournals = removedOrphanJournals + 1
                end
            end
        end
    end

    if removedJournals > 0 then
        print("[SurvivalJournalZ][ledger-compacted] journals=" .. tostring(removedJournals) .. " orphanedByTTL=" .. tostring(removedOrphanJournals))
    end

    -- Keep a small, useful server-side recovery history without allowing old
    -- character records to grow forever. The active life always wins a slot.
    local charactersByAccount = {}
    for id, character in pairs(ledger.characters) do
        if type(character) ~= "table" or type(character.account) ~= "string" or character.account == "" then
            ledger.characters[id] = nil
        else
            local account = character.account
            charactersByAccount[account] = charactersByAccount[account] or {}
            charactersByAccount[account][#charactersByAccount[account] + 1] = {
                id = id,
                updatedAt = tonumber(character.updatedAtMs) or tonumber(character.createdAt) or 0,
                active = ledger.activeCharacters[account] == id
            }
        end
    end

    local removedCharacters = 0
    local removedCharacterIds = {}
    local hasRemovedCharacterIds = false
    local removedAccounts = 0
    for account, records in pairs(charactersByAccount) do
        table.sort(records, function(a, b)
            if a.active ~= b.active then return a.active end
            return a.updatedAt > b.updatedAt
        end)

        -- Abandoned accounts (no activity for a very long time) lose their
        -- entire history instead of just being capped at MAX_LEDGER_LIVES_PER_ACCOUNT,
        -- so a server with high player churn doesn't accumulate accounts forever.
        local lastSeen = tonumber(ledger.accountLastSeenMs[account]) or 0
        local abandoned = lastSeen > 0 and (now - lastSeen) > ORPHAN_ACCOUNT_TTL_MS

        local keepLimit = abandoned and 0 or MAX_LEDGER_LIVES_PER_ACCOUNT
        for index = keepLimit + 1, #records do
            ledger.characters[records[index].id] = nil
            removedCharacterIds[records[index].id] = true
            hasRemovedCharacterIds = true
            removedCharacters = removedCharacters + 1
        end
        local activeId = ledger.activeCharacters[account]
        if activeId and ledger.characters[activeId] == nil then
            ledger.activeCharacters[account] = nil
        end
        if abandoned then
            ledger.pendingNewLife[account] = nil
            ledger.accountLastSeenMs[account] = nil
            removedAccounts = removedAccounts + 1
        end
    end

    if removedCharacters > 0 then
        print("[SurvivalJournalZ][ledger-compacted] characters=" .. tostring(removedCharacters) .. " maxPerAccount=" .. tostring(MAX_LEDGER_LIVES_PER_ACCOUNT) .. " abandonedAccounts=" .. tostring(removedAccounts))
    end

    slimCharacterRecords(ledger, now)

    -- Journals keep a per-character writers/claims flag forever; strip the
    -- ones pointing at character ids we just pruned so they don't linger as
    -- dead references indexed by an id that no longer exists anywhere.
    if hasRemovedCharacterIds then
        for _, journal in pairs(ledger.journals) do
            if type(journal) == "table" then
                if type(journal.writers) == "table" then
                    for id in pairs(removedCharacterIds) do journal.writers[id] = nil end
                end
                if type(journal.claims) == "table" then
                    for id in pairs(removedCharacterIds) do journal.claims[id] = nil end
                end
            end
        end
    end
end

local function logLedgerStats(ledger, reason)
    if type(ledger) ~= "table" then return end
    local journalCount = 0
    for _ in pairs(type(ledger.journals) == "table" and ledger.journals or {}) do
        journalCount = journalCount + 1
    end
    local legacyCharacterCount = 0
    for _ in pairs(type(ledger.characters) == "table" and ledger.characters or {}) do
        legacyCharacterCount = legacyCharacterCount + 1
    end
    print("[SurvivalJournalZ][ledger-state] reason=" .. tostring(reason or "") .. " journals=" .. tostring(journalCount) .. " legacyCharacters=" .. tostring(legacyCharacterCount) .. " compactVersion=" .. tostring(ledger.compactVersion or 0))
end

local function syncItemState(player, item)
    if not isServer() or not item then return end
    if syncItemFields and player then
        pcall(function() syncItemFields(player, item) end)
    end
    if item.syncItemFields then
        pcall(function() item:syncItemFields() end)
    end
    if sendItemStats then
        pcall(function() sendItemStats(item) end)
    end
end

local function removeInventoryItem(item)
    if not item then return false end
    local container = item:getContainer()
    if not container then return false end
    local removed = pcall(function() container:Remove(item) end)
    if not removed then return false end
    if isServer() and sendRemoveItemFromContainer then
        pcall(function() sendRemoveItemFromContainer(container, item) end)
    end
    return true
end

local function runtimePlayerKey(player)
    return Server.getAccountKey(player) .. "#" .. tostring(player and player:getOnlineID() or -1)
end

local function tokenRuntimeKey(token)
    if type(token) ~= "table" then return nil end
    return tostring(token.account or "unknown") .. "#" .. tostring(token.playerOnlineId or -1)
end

-- Events.AddXP is only a notification. During character load the engine may
-- emit it while restoring/reconciling passive skills, so its amount must never
-- be treated as authoritative progress. Keep a server-side observation of the
-- real XP totals and only accept a positive delta that exists on the player.
local function syncObservedXP(player, useWarmup)
    if not player or not player.getXp then return end
    local xp = player:getXp()
    if not xp then return end

    local snapshot = {}
    for _, perk in ipairs(SJZ.getPerkList()) do
        local perkId = SJZ.getPerkId(perk)
        if perkId then
            snapshot[perkId] = math.max(0, tonumber(xp:getXP(perk)) or 0)
        end
    end

    local runtimeKey = runtimePlayerKey(player)
    Server.runtime.observedXP[runtimeKey] = snapshot
    if useWarmup then
        Server.runtime.xpTrackingReadyAt[runtimeKey] = nowMs() + XP_TRACKING_WARMUP_MS
    elseif Server.runtime.xpTrackingReadyAt[runtimeKey] == nil then
        Server.runtime.xpTrackingReadyAt[runtimeKey] = 0
    end
end

local function getRealXPDelta(player, perk, perkId)
    local runtimeKey = runtimePlayerKey(player)
    local snapshot = Server.runtime.observedXP[runtimeKey]
    if not snapshot then
        syncObservedXP(player, true)
        return 0
    end

    local currentXP = math.max(0, tonumber(player:getXp():getXP(perk)) or 0)
    local previousXP = snapshot[perkId]
    snapshot[perkId] = currentXP

    -- Fail closed while the loaded player state settles. Refreshing the
    -- observation here prevents restored Strength/Fitness XP from becoming
    -- recordable progress after a restart.
    if nowMs() < (tonumber(Server.runtime.xpTrackingReadyAt[runtimeKey]) or 0) then
        return 0
    end
    if previousXP == nil then return 0 end
    return currentXP - math.max(0, tonumber(previousXP) or 0)
end

-- Vanilla radio, television and VHS skill rewards all enter through
-- ISRadioInteractions. Classify the source on the AddXP call itself so the
-- result belongs to the exact player receiving XP; proximity is not evidence.
local function isMediaXPSource()
    if not getCurrentCoroutine or not getCoroutineCallframeStack or not getFilenameOfCallframe then
        return false
    end
    local ok, filename = pcall(function()
        local frame = getCoroutineCallframeStack(getCurrentCoroutine(), 0)
        return frame and getFilenameOfCallframe(frame) or nil
    end)
    if not ok or type(filename) ~= "string" then return false end
    local normalized = string.gsub(filename, "\\", "/")
    local basename = string.match(normalized, "([^/]+)$") or normalized
    basename = string.gsub(basename, "%.lua$", "")
    return basename == "ISRadioInteractions"
end

-- Journal recipes are stored packed: ledger.recipeNames is a shared list of
-- recipe ids (only ever appended to) and journal.recipeList holds 2 printable
-- characters per recipe, its index in that list in base 92. A plain set of
-- names was ~23 bytes per recipe and the bulk of the ledger (~5 MB for 531
-- journals); packed it is 2. Read through getJournalRecipes (returns a set,
-- never mutate it) and write through setJournalRecipes. A journal that still
-- has a journal.recipes table (legacy, or an index past the packing range)
-- is read as is.
local RECIPE_PACK_VERSION = 1
local PACK_BASE = 92
local PACK_FIRST = 35 -- "#" .. "~"
local PACK_CAPACITY = PACK_BASE * PACK_BASE

local function recipePackRuntime(ledger)
    local names = ledger.recipeNames
    if type(names) ~= "table" then
        names = {}
        ledger.recipeNames = names
    end
    local rt = Server.runtime.recipePack
    if not rt or rt.names ~= names then
        rt = { names = names, index = {}, count = 0, cache = {} }
        Server.runtime.recipePack = rt
    end
    local i = rt.count + 1
    while names[i] ~= nil do
        rt.index[tostring(names[i])] = i
        i = i + 1
    end
    rt.count = i - 1
    return rt
end

local function packIndex(i)
    local n = i - 1
    return string.char(PACK_FIRST + math.floor(n / PACK_BASE), PACK_FIRST + (n % PACK_BASE))
end

local EMPTY_RECIPES = {}

local function getJournalRecipes(journal)
    if type(journal) ~= "table" then return EMPTY_RECIPES end
    if type(journal.recipes) == "table" then return journal.recipes end
    local packed = journal.recipeList
    if type(packed) ~= "string" or packed == "" then return EMPTY_RECIPES end
    local rt = recipePackRuntime(ModData.getOrCreate(SJZ.LEDGER_KEY))
    local cacheKey = tostring(journal.uuid)
    local cached = rt.cache[cacheKey]
    if cached and cached.packed == packed then return cached.set end
    local set = {}
    for p = 1, #packed - 1, 2 do
        local hi = string.byte(packed, p) - PACK_FIRST
        local lo = string.byte(packed, p + 1) - PACK_FIRST
        local name = rt.names[hi * PACK_BASE + lo + 1]
        if name ~= nil then set[tostring(name)] = true end
    end
    rt.cache[cacheKey] = { packed = packed, set = set }
    return set
end

local function setJournalRecipes(ledger, journal, set)
    local rt = recipePackRuntime(ledger)
    local names = {}
    for name, enabled in pairs(set or {}) do
        if enabled then names[#names + 1] = tostring(name) end
    end
    table.sort(names)
    local parts = {}
    for _, name in ipairs(names) do
        local i = rt.index[name]
        if not i then
            i = rt.count + 1
            rt.names[i] = name
            rt.index[name] = i
            rt.count = i
        end
        if i > PACK_CAPACITY then
            -- out of packing range: keep this journal as a plain set
            local plain = {}
            for _, n in ipairs(names) do plain[n] = true end
            journal.recipes = plain
            journal.recipeList = nil
            rt.cache[tostring(journal.uuid)] = nil
            return
        end
        parts[#parts + 1] = packIndex(i)
    end
    journal.recipeList = table.concat(parts)
    journal.recipes = nil
    rt.cache[tostring(journal.uuid)] = nil
end

local function packLegacyJournalRecipes(ledger)
    local packed, before, after = 0, 0, 0
    for _, journal in pairs(ledger.journals) do
        if type(journal) == "table" and type(journal.recipes) == "table" then
            for name, enabled in pairs(journal.recipes) do
                if enabled then before = before + #tostring(name) + 5 end
            end
            setJournalRecipes(ledger, journal, journal.recipes)
            after = after + #(journal.recipeList or "")
            packed = packed + 1
        end
    end
    print("[SurvivalJournalZ][ledger-compacted] packedRecipeJournals=" .. tostring(packed)
        .. " recipeNames=" .. tostring(recipePackRuntime(ledger).count)
        .. " bytesBefore~" .. tostring(before) .. " bytesAfter~" .. tostring(after))
end

function Server.getLedger()
    local ledger = ModData.getOrCreate(SJZ.LEDGER_KEY)
    ledger.schema = SJZ.SCHEMA
    ledger.journals = ledger.journals or {}
    ledger.characters = ledger.characters or {}
    ledger.activeCharacters = ledger.activeCharacters or {}
    ledger.pendingNewLife = ledger.pendingNewLife or {}
    ledger.accountLastSeenMs = ledger.accountLastSeenMs or {}
    ledger.audit = ledger.audit or { unidentifiedMedia = 0 }
    -- One-time migration for journals that existed before tier-specific limits
    -- were enforced. Run before compaction so an exhausted journal is revived
    -- instead of being discarded as stale state.
    if (tonumber(ledger.recoveryLimitMigrationVersion) or 0) < RECOVERY_LIMIT_MIGRATION_VERSION then
        local resetCount = 0
        for _, journal in pairs(ledger.journals) do
            if type(journal) == "table" then
                journal.uses = 0
                journal.destroyed = false
                journal.recoveryLimitMigratedAt = SJZ.getWorldHours()
                resetCount = resetCount + 1
            end
        end
        ledger.recoveryLimitMigrationVersion = RECOVERY_LIMIT_MIGRATION_VERSION
        audit("recovery-limit-migrated", nil, "resetJournals=" .. tostring(resetCount))
    end
    if ledger.compactVersion ~= LEDGER_COMPACT_VERSION then
        logLedgerStats(ledger, "before-compact")
        compactLedger(ledger)
        ledger.compactVersion = LEDGER_COMPACT_VERSION
        logLedgerStats(ledger, "after-compact")
    end
    if (tonumber(ledger.recipePackVersion) or 0) < RECIPE_PACK_VERSION then
        packLegacyJournalRecipes(ledger)
        ledger.recipePackVersion = RECIPE_PACK_VERSION
    end
    return ledger
end

local function makeUUID(prefix)
    return string.format("%s-%s-%s-%s", prefix or "sjz", tostring(nowMs()), tostring(ZombRand(1000000000)), tostring(ZombRand(1000000000)))
end

local function getHoursSurvived(player)
    if not player or not player.getHoursSurvived then return 0 end
    return math.max(0, tonumber(player:getHoursSurvived()) or 0)
end

local function tryCallNoArg(target, methodName)
    local fn = target and target[methodName] or nil
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, target)
    if ok then return value end
    return nil
end

local function getZombieKillCount(player)
    local methods = { "getZombieKills", "getZombieKillsTotal", "getNumKills", "getKills" }
    for _, methodName in ipairs(methods) do
        local value = tryCallNoArg(player, methodName)
        value = tonumber(value)
        if value ~= nil then
            return math.max(0, math.floor(value))
        end
    end
    return 0
end

local function getNewLifeFallback(activeCharacter, descriptorId, hoursSurvived)
    if type(activeCharacter) ~= "table" then return false, nil end

    local previousHours = tonumber(activeCharacter.lastSeenHours)
    if previousHours and hoursSurvived + 0.01 < previousHours then
        return true, "hours-rolled-back"
    end

    local previousDescriptorId = tonumber(activeCharacter.descriptorId) or -1
    if previousDescriptorId >= 0 and descriptorId >= 0
            and previousDescriptorId ~= descriptorId then
        return true, "descriptor-changed"
    end

    return false, nil
end

function Server.ensureCharacter(player)
    local ledger = Server.getLedger()
    local account = Server.getAccountKey(player)
    local descriptor = player:getDescriptor()
    local descriptorId = descriptor and tonumber(descriptor:getID()) or -1
    local hoursSurvived = getHoursSurvived(player)
    local playerData = player:getModData()
    local sjzData = playerData[SJZ.MOD_DATA_KEY]
    if type(sjzData) ~= "table" then
        sjzData = {}
        playerData[SJZ.MOD_DATA_KEY] = sjzData
    end

    local character = type(sjzData.character) == "table" and sjzData.character or nil
    local activeCharacterId = ledger.activeCharacters[account]
    local activeCharacter = activeCharacterId and ledger.characters[activeCharacterId] or nil
    local createNewLife = ledger.pendingNewLife[account] == true
    local fallbackNewLife, fallbackReason = getNewLifeFallback(activeCharacter, descriptorId, hoursSurvived)
    if not createNewLife and fallbackNewLife then
        createNewLife = true
        ledger.pendingNewLife[account] = true
        audit("character-life-fallback", player, tostring(fallbackReason) .. " previous=" .. tostring(activeCharacter.id))
    end

    if character and character.account ~= account and isLegacyNumericSteamKey(character.account) then
        character.account = account
        audit("account-migrated", player, character.id)
    end

    -- Player modData can be empty or transient during MP joins and resyncs.
    -- The global ledger is the server-authoritative fallback; only a confirmed
    -- death is allowed to advance to a new character life.
    if not createNewLife and type(activeCharacter) == "table" and activeCharacter.account == account then
        character = activeCharacter
        sjzData.characterId = character.id
        sjzData.character = character
    end

    if createNewLife or not character or character.account ~= account then
        local characterId = makeUUID("life")
        character = {
            id = characterId,
            schema = SJZ.SCHEMA,
            account = account,
            descriptorId = descriptorId,
            playerName = tostring(player:getDisplayName() or player:getUsername() or "Unknown"),
            createdAt = SJZ.getWorldHours(),
            startingRecipes = SJZ.knownRecipesToSet(player),
            startingSkillXP = SJZ.snapshotStartingSkillXP(player),
            baseProgress = {},
            actualProgress = {},
            mediaBase = {},
            mediaActualProgress = {},
            mediaUnsafe = {},
        }
        sjzData.characterId = characterId
        sjzData.character = character
        sjzData.schema = SJZ.SCHEMA
        ledger.pendingNewLife[account] = nil
        audit("character-created", player, characterId)
    end

    -- Defensive: an archived (dead) life has no baselines left. It should never
    -- become active again, but if it does, re-baseline on the player's CURRENT
    -- recipes/XP. That is the conservative side: nothing already known can be
    -- recorded as learned in this life, so it cannot be farmed.
    if character.archived == true then
        audit("archived-life-reactivated", player, tostring(character.id))
        character.archived = nil
        character.startingRecipes = SJZ.knownRecipesToSet(player)
        character.startingSkillXP = SJZ.snapshotStartingSkillXP(player)
    end

    character.schema = SJZ.SCHEMA
    character.descriptorId = descriptorId
    character.lastSeenHours = hoursSurvived
    character.updatedAtMs = nowMs()
    character.startingRecipes = character.startingRecipes or {}
    character.startingSkillXP = character.startingSkillXP or {}
    character.baseProgress = character.baseProgress or {}
    character.actualProgress = character.actualProgress or {}
    character.mediaBase = character.mediaBase or {}
    character.mediaActualProgress = character.mediaActualProgress or {}
    character.mediaUnsafe = character.mediaUnsafe or {}
    -- Mirrored onto the character table, which is saved both inside the
    -- global ledger and inside this player's own modData (alongside their
    -- Xp/Perks). See commitRecover: this is the durable receipt used to
    -- detect a replayed recovery if the global ledger's claim update was
    -- lost to a crash before the next autosave.
    character.recoveredJournals = character.recoveredJournals or {}
    sjzData.characterId = character.id
    sjzData.character = character
    sjzData.schema = SJZ.SCHEMA
    ledger.characters[character.id] = character
    ledger.activeCharacters[account] = character.id
    ledger.accountLastSeenMs[account] = nowMs()
    return character
end

local function getItem(player, itemId)
    itemId = tonumber(itemId)
    if not player or not itemId then return nil end
    local item = player:getInventory():getItemWithID(itemId)
    if not item or not SJZ.isJournal(item) then return nil end
    return item
end

local function getRegisteredOwnerName(journal)
    if not journal then return "" end
    return tostring(journal.ownerName or "")
end

local function ensureJournal(player, item)
    local ledger = Server.getLedger()
    local itemData = SJZ.getJournalData(item, true)
    itemData.schema = SJZ.SCHEMA
    local assignedUUID = false
    if not itemData.uuid then
        itemData.uuid = makeUUID("journal")
        assignedUUID = true
    end

    local uuid = tostring(itemData.uuid)
    local journal = ledger.journals[uuid]
    if not journal then
        journal = {
            uuid = uuid,
            schema = SJZ.SCHEMA,
            fullType = item:getFullType(),
            boundItemId = item:getID(),
            createdAt = SJZ.getWorldHours(),
            createdAtMs = nowMs(),
            ownerAccount = false,
            ownerName = "",
            author = "",
            uses = 0,
            skills = {},
            recipeList = "",
            claims = {},
            writers = {},
            destroyed = false,
            survivedHours = 0,
            zombieKills = 0,
        }
        ledger.journals[uuid] = journal
        audit("journal-created", player, uuid .. " item=" .. tostring(item:getID()))
    elseif tonumber(journal.schema) ~= SJZ.SCHEMA then
        audit("unsupported-schema", player, uuid .. " schema=" .. tostring(journal.schema))
        return nil, "unsupportedSchema"
    elseif journal.boundItemId ~= item:getID() then
        audit("duplicate-rejected", player, uuid .. " expected=" .. tostring(journal.boundItemId) .. " got=" .. tostring(item:getID()))
        return nil, "duplicateUUID", journal
    end

    journal.schema = SJZ.SCHEMA
    journal.fullType = journal.fullType or item:getFullType()
    journal.skills = journal.skills or {}
    if journal.recipes == nil and journal.recipeList == nil then journal.recipeList = "" end
    journal.claims = journal.claims or {}
    journal.writers = journal.writers or {}
    journal.uses = tonumber(journal.uses) or 0
    journal.survivedHours = tonumber(journal.survivedHours) or 0
    journal.zombieKills = tonumber(journal.zombieKills) or 0
    -- The item was just resolved from a live inventory, so it's confirmed to
    -- still exist. Refresh the TTL safety-valve timestamp used by compactLedger.
    journal.lastVerifiedMs = nowMs()
    if assignedUUID then syncItemState(player, item) end
    return journal
end

local function ownerMatches(player, journal)
    if not journal.ownerAccount or journal.ownerAccount == false then return true end
    local current = Server.getAccountKey(player)
    if journal.ownerAccount == current then return true end
    local username = tostring(player:getUsername() or player:getDisplayName() or "")
    if isLegacyNumericSteamKey(journal.ownerAccount) and tostring(journal.ownerName or "") == username then
        journal.ownerAccount = current
        audit("owner-migrated", player, journal.uuid)
        return true
    end
    return false
end

local function hasAdminAccess(player)
    if not player or not player.getAccessLevel then return false end
    return string.lower(tostring(player:getAccessLevel() or "")) == "admin"
end

local function getJournalRecordedActualTotal(journal)
    local total = 0
    for _, row in pairs((journal and journal.skills) or {}) do
        total = total + math.max(0, tonumber(row and row.actual) or 0)
    end
    return total
end

local function getMaxRecoveries(tierOrJournal)
    local tier = nil
    if type(tierOrJournal) == "table" and tierOrJournal.maxUsesOption then
        tier = tierOrJournal
    elseif type(tierOrJournal) == "table" then
        tier = SJZ.getTier(tierOrJournal.fullType)
    elseif tierOrJournal then
        tier = SJZ.getTier(tostring(tierOrJournal))
    end

    local option = tier and tier.maxUsesOption or nil
    local value = option and tonumber(SJZ.getSandbox(option)) or nil
    if value == nil then
        value = tonumber(SJZ.getSandbox("MaxRecoveriesPerJournal")) or 0
    end
    return math.max(0, math.floor(value))
end

local function hasRecoveryLimit(maxUses)
    return (tonumber(maxUses) or 0) > 0
end

local function getJournalTooltipSkills(journal)
    local result = {}
    for perkId, raw in pairs(journal.skills or {}) do
        local actual = math.max(0, tonumber(raw and raw.actual) or 0)
        local perk = SJZ.getPerkById(perkId)
        if perk and actual > EPSILON then
            result[#result + 1] = {
                id = perkId,
                name = tostring(perk:getName()),
                actual = SJZ.round(actual, 2),
            }
        end
    end
    table.sort(result, function(a, b) return string.lower(a.name) < string.lower(b.name) end)
    return result
end

local function getJournalRecordedSkillCount(journal)
    local count = 0
    for _, row in pairs((journal and journal.skills) or {}) do
        if math.max(0, tonumber(row and row.base) or 0) > EPSILON then
            count = count + 1
        end
    end
    return count
end

local function syncJournalTooltipSummary(item, journal)
    if not item or not journal then return end
    SJZ.setJournalTooltipSummary(item, {
        recordedActualTotal = SJZ.round(getJournalRecordedActualTotal(journal), 2),
        recordedSkillCount = getJournalRecordedSkillCount(journal),
        recordedRecipeCount = SJZ.countSet(getJournalRecipes(journal)),
        lastRecordedText = journal.lastRecordedText or "",
        uses = tonumber(journal.uses) or 0,
        maxUses = getMaxRecoveries(journal),
        skills = getJournalTooltipSkills(journal),
    })
end

-- Pens/pencils have a tiny vanilla ConditionMax (1-2), so tracking uses via
-- item condition breaks them almost instantly. Track remaining uses in
-- ModData instead, seeded once per item from the sandbox total.
local function getToolUsesLeft(tool)
    local data = tool:getModData()
    if data.SJZ_ToolUsesLeft == nil then
        local total = math.max(0, tonumber(SJZ.getSandbox("WritingToolUses")) or 0)
        if total <= 0 then return nil end
        data.SJZ_ToolUsesLeft = total
    end
    return data.SJZ_ToolUsesLeft
end

local function findWritingTool(player)
    if not SJZ.getSandbox("RequireWritingTool") then return true, nil end
    local tool = player:getInventory():getFirstTagRecurse(ItemTag.WRITE)
    if not tool then return false, nil end
    local usesLeft = getToolUsesLeft(tool)
    if usesLeft ~= nil and usesLeft <= 0 then return false, nil end
    return true, tool
end

local function consumeWritingTool(player, tool)
    if not tool or not SJZ.getSandbox("RequireWritingTool") then return end
    local usesLeft = getToolUsesLeft(tool)
    if usesLeft == nil then return end
    usesLeft = usesLeft - 1
    tool:getModData().SJZ_ToolUsesLeft = usesLeft
    if usesLeft <= 0 then
        removeInventoryItem(tool)
    else
        syncItemState(player, tool)
    end
end

local function hasNearbyZombie(player)
    if not SJZ.getSandbox("BlockUseNearZombies") then return false end
    local radius = math.max(0, tonumber(SJZ.getSandbox("ZombieRadius")) or 0)
    if radius <= 0 then return false end
    local radiusSq = radius * radius
    local zombies = getCell():getZombieList()
    for i = 0, zombies:size() - 1 do
        local zombie = zombies:get(i)
        if zombie and not zombie:isDead() and math.abs(zombie:getZ() - player:getZ()) < 0.5 then
            local dx = zombie:getX() - player:getX()
            local dy = zombie:getY() - player:getY()
            if dx * dx + dy * dy <= radiusSq then return true end
        end
    end
    return false
end

local function validateEnvironment(player, needsTool)
    if not SJZ.getSandbox("EnableMod") then return false, "disabled" end
    if not player or player:isDead() then return false, "dead" end
    if SJZ.getSandbox("RequireLightForUse") and player:tooDarkToRead() then return false, "tooDark" end
    if hasNearbyZombie(player) then return false, "zombiesNearby" end
    if needsTool then
        local ok, tool = findWritingTool(player)
        if not ok then return false, "writingTool", nil end
        return true, nil, tool
    end
    return true
end

local function normalizePositive(value)
    return math.max(0, tonumber(value) or 0)
end

local function getKnownRecipesCached(player, context)
    context = context or {}
    if context.knownRecipes == nil then
        context.knownRecipes = SJZ.knownRecipesToSet(player)
    end
    return context.knownRecipes
end

local function getMultiplierCached(player, perk, context)
    context = context or {}
    context.multipliers = context.multipliers or {}
    local perkId = SJZ.getPerkId(perk)
    if perkId and context.multipliers[perkId] ~= nil then
        return context.multipliers[perkId]
    end
    local multiplier = SJZ.getCharacterMultiplier(player, perk)
    if perkId then
        context.multipliers[perkId] = multiplier
    end
    return multiplier
end

local function copySet(source)
    local result = {}
    for key, enabled in pairs(source or {}) do
        if enabled then result[key] = true end
    end
    return result
end

local function countRecordedSkills(skills)
    local count = 0
    for _, row in pairs(skills or {}) do
        if normalizePositive(row and row.base) > EPSILON then
            count = count + 1
        end
    end
    return count
end

local function getTrackedProgress(character, perkId)
    local totalBase = normalizePositive(character.baseProgress and character.baseProgress[perkId])
    local mediaBase = math.min(totalBase, normalizePositive(character.mediaBase and character.mediaBase[perkId]))
    local totalActual = normalizePositive(character.actualProgress and character.actualProgress[perkId])
    local mediaActual = math.min(totalActual, normalizePositive(character.mediaActualProgress and character.mediaActualProgress[perkId]))
    return totalBase, mediaBase, math.max(0, totalBase - mediaBase),
        totalActual, mediaActual, math.max(0, totalActual - mediaActual)
end

local function reconcileCharacterXP(player, character, context)
    if not player or not character or not player.getXp then return end
    local xp = player:getXp()
    if not xp then return end
    context = context or {}
    if context.reconciledXP then return end
    context.reconciledXP = true

    local repaired = 0
    local repairedActual = 0
    for _, perk in ipairs(SJZ.getEligiblePerks()) do
        local perkId = SJZ.getPerkId(perk)
        if perkId then
            local rawCurrent = normalizePositive(xp:getXP(perk))
            local startingXP = normalizePositive(character.startingSkillXP and character.startingSkillXP[perkId])
            local currentActual = math.max(0, rawCurrent - startingXP)
            local trackedActual = normalizePositive(character.actualProgress and character.actualProgress[perkId])
            if currentActual > trackedActual + EPSILON then
                local missingActual = currentActual - trackedActual
                local multiplier = getMultiplierCached(player, perk, context)
                local missingBase = missingActual / math.max(0.0001, multiplier)
                character.actualProgress[perkId] = currentActual
                character.baseProgress[perkId] = normalizePositive(character.baseProgress and character.baseProgress[perkId]) + missingBase
                repaired = repaired + 1
                repairedActual = repairedActual + missingActual
            end
        end
    end

    if repaired > 0 then
        syncObservedXP(player, false)
        audit("xp-reconciled", player, "skills=" .. repaired .. " actual=" .. SJZ.round(repairedActual, 2))
    end
end

-- An admin release repairs a journal whose previous life was not detected.
-- In that exceptional path the active character record can still contain the
-- old life's tracked progress. Rebase it to the reader's real engine XP
-- before calculating recovery, otherwise the stale record makes every saved
-- skill look already recovered. This deliberately does not modify the journal
-- snapshot and is only used while adminReleasePending is set.
local function rebaseCharacterXPToPlayer(player, character, context)
    if not player or not character or not player.getXp then return end
    local xp = player:getXp()
    if not xp then return end
    context = context or {}
    for _, perk in ipairs(SJZ.getEligiblePerks()) do
        local perkId = SJZ.getPerkId(perk)
        if perkId then
            local rawActual = normalizePositive(xp:getXP(perk))
            local startingXP = normalizePositive(character.startingSkillXP and character.startingSkillXP[perkId])
            local actual = math.max(0, rawActual - startingXP)
            local multiplier = getMultiplierCached(player, perk, context)
            character.actualProgress[perkId] = actual
            character.baseProgress[perkId] = actual / math.max(0.0001, multiplier)
            -- The game cannot tell us which pre-existing XP came from media.
            -- Treat it as regular progress so a released journal never grants
            -- media XP that the reader already has.
            character.mediaActualProgress[perkId] = 0
            character.mediaBase[perkId] = 0
        end
    end
    syncObservedXP(player, false)
    audit("admin-release-xp-rebased", player, "character=" .. tostring(character.id or ""))
end

local function getJournalSkillData(raw)
    raw = type(raw) == "table" and raw or {}
    local totalBase = normalizePositive(raw.base)
    local totalActual = normalizePositive(raw.actual)
    local mediaBase = math.min(totalBase, normalizePositive(raw.mediaBase))
    local mediaActual = math.min(totalActual, normalizePositive(raw.mediaActual))
    return {
        base = totalBase,
        actual = totalActual,
        mediaBase = mediaBase,
        mediaActual = mediaActual,
        regularBase = math.max(0, totalBase - mediaBase),
        regularActual = math.max(0, totalActual - mediaActual),
        recordMultiplier = math.max(0.0001, tonumber(raw.recordMultiplier) or 1),
    }
end

local function journalSkillsEqual(left, right)
    local seen = {}
    for perkId, row in pairs(left or {}) do
        local other = right and right[perkId] or nil
        local a = getJournalSkillData(row)
        local b = getJournalSkillData(other)
        if not other
            or math.abs(a.base - b.base) > EPSILON
            or math.abs(a.actual - b.actual) > EPSILON
            or math.abs(a.mediaBase - b.mediaBase) > EPSILON
            or math.abs(a.mediaActual - b.mediaActual) > EPSILON
            or math.abs(a.recordMultiplier - b.recordMultiplier) > EPSILON then
            return false
        end
        seen[perkId] = true
    end
    for perkId, row in pairs(right or {}) do
        if not seen[perkId] and getJournalSkillData(row).base > EPSILON then
            return false
        end
    end
    return true
end

local function journalRecipesEqual(left, right)
    for recipeId, enabled in pairs(left or {}) do
        if enabled ~= (right and right[recipeId] or nil) then
            return false
        end
    end
    for recipeId, enabled in pairs(right or {}) do
        if enabled ~= (left and left[recipeId] or nil) then
            return false
        end
    end
    return true
end

local function canGrantPerkXP(player, perk)
    if not Perks or perk ~= Perks.Fitness then return true end
    local nutrition = player and player:getNutrition() or nil
    return not nutrition or nutrition:canAddFitnessXp()
end

local function buildRecordPlan(player, character, journal, context)
    reconcileCharacterXP(player, character, context)

    local plan = {
        skills = {},
        recipes = {},
        skillCount = 0,
        recipeCount = 0,
        baseTotal = 0,
        actualTotal = 0,
        identical = false,
    }
    local includeMedia = SJZ.getSandbox("RecoverTVVHSXP")
    for _, perk in ipairs(SJZ.getEligiblePerks()) do
        local perkId = SJZ.getPerkId(perk)
        local totalBase, mediaBase, _, totalActual, mediaActual = getTrackedProgress(character, perkId)
        local recordMultiplier = getMultiplierCached(player, perk, context)
        local storedBase = totalBase
        local storedActual = totalActual
        local storedMediaBase = mediaBase
        local storedMediaActual = mediaActual
        if not includeMedia then
            storedBase = math.max(0, totalBase - mediaBase)
            storedActual = math.max(0, totalActual - mediaActual)
            storedMediaBase = 0
            storedMediaActual = 0
        end
        if storedBase > EPSILON then
            plan.skills[perkId] = {
                base = SJZ.round(storedBase, 6),
                actual = SJZ.round(storedActual, 6),
                recordMultiplier = SJZ.round(recordMultiplier, 6),
                mediaBase = SJZ.round(storedMediaBase, 6),
                mediaActual = SJZ.round(storedMediaActual, 6),
            }
            plan.skillCount = plan.skillCount + 1
            plan.baseTotal = plan.baseTotal + storedBase
            plan.actualTotal = plan.actualTotal + storedActual
        end
    end

    -- Lifestyle hidden skills: a new life starts them at 0 and no trait bonus
    -- applies, so the character's current total is the progress to store.
    for _, skill in ipairs(SJZ.getHiddenSkills()) do
        local total = SJZ.getSkillXP(player, skill)
        if total > 0 then
            plan.skills[SJZ.getPerkId(skill)] = {
                base = total, actual = total, recordMultiplier = 1, mediaBase = 0, mediaActual = 0,
            }
            plan.skillCount = plan.skillCount + 1
            plan.baseTotal = plan.baseTotal + total
            plan.actualTotal = plan.actualTotal + total
        end
    end

    if SJZ.getSandbox("RecoverRecipes") then
        local known = getKnownRecipesCached(player, context)
        for recipeId in pairs(known) do
            if not character.startingRecipes[recipeId] then
                plan.recipes[recipeId] = true
                plan.recipeCount = plan.recipeCount + 1
            end
        end
    end

    if journal then
        plan.identical = journalSkillsEqual(journal.skills, plan.skills) and journalRecipesEqual(getJournalRecipes(journal), plan.recipes)
    end
    return plan
end

-- What the journal would LOSE if this plan were written over it, or nil when
-- nothing relevant gets worse. A fresh character writing over the journal of
-- the previous life is the case this exists for: the whole snapshot is replaced
-- and cannot be undone, so the player has to accept it first (beginAction).
-- Levels are shown on top of the character's own starting XP, so skills that
-- start above 0 (Strength, Fitness, profession skills) read as in the game.
local function buildOverwriteLoss(player, character, journal, plan, context)
    local includeMedia = SJZ.getSandbox("RecoverTVVHSXP")
    local rows = {}
    for perkId, raw in pairs(journal.skills or {}) do
        local perk = SJZ.getPerkById(perkId)
        if perk and SJZ.isPerkEligible(perk) then
            local stored = getJournalSkillData(raw)
            local savedXP = includeMedia and stored.actual or stored.regularActual
            local newXP = normalizePositive(plan.skills[perkId] and plan.skills[perkId].actual)
            local startingXP = normalizePositive(character.startingSkillXP and character.startingSkillXP[perkId])
            local savedLevel = SJZ.getLevelForXP(perk, startingXP + savedXP)
            local newLevel = SJZ.getLevelForXP(perk, startingXP + newXP)
            local lost = savedXP - newXP
            -- 1% / 1 XP of slack: rounding must not raise the warning.
            if newLevel < savedLevel or lost > math.max(1, savedXP * 0.01) then
                rows[#rows + 1] = {
                    id = perkId,
                    savedLevel = savedLevel,
                    newLevel = newLevel,
                    savedXP = SJZ.round(savedXP, 1),
                    newXP = SJZ.round(newXP, 1),
                    lost = lost,
                }
            end
        end
    end

    local recipeCount = 0
    if SJZ.getSandbox("RecoverRecipes") then
        local known = getKnownRecipesCached(player, context)
        for recipeId, recorded in pairs(getJournalRecipes(journal)) do
            if recorded and not plan.recipes[recipeId] and not known[recipeId] then
                recipeCount = recipeCount + 1
            end
        end
    end

    if #rows <= 0 and recipeCount <= 0 then return nil end
    table.sort(rows, function(a, b)
        local da, db = a.savedLevel - a.newLevel, b.savedLevel - b.newLevel
        if da ~= db then return da > db end
        if a.lost ~= b.lost then return a.lost > b.lost end
        return a.id < b.id
    end)
    local shown = {}
    for i = 1, math.min(#rows, OVERWRITE_WARNING_ROWS) do
        rows[i].lost = nil
        shown[i] = rows[i]
    end
    return { skills = shown, skillCount = #rows, recipeCount = recipeCount }
end

-- currentActual is the XP this life really gained (tracked actual progress),
-- not currentBase * the reader's multiplier: base XP earned with a different
-- bonus than the reader's would otherwise look bigger or smaller than it is.
--
-- baseRatio is how much journal base each granted XP point consumes, so the
-- reader keeps the base that XP was really EARNED with:
--   * reader's bonus higher than the earning one (the original XP caps the
--     grant): the journal's own base/actual ratio. Using the reader's
--     multiplier here collapsed XP earned at x0.25 into x1 whenever a reader
--     with the bonus recovered it, and the next reader without the bonus
--     then lost 75% of it.
--   * reader's bonus lower or equal (the bonus caps the grant): 1/multiplier,
--     so a later reader with that same lower bonus gets all of it back.
-- That is the larger of the two ratios, and it never exceeds targetBase.
local function buildRecoveryComponent(storedBase, storedActual, currentActual, currentMultiplier, effectiveFactor)
    local targetBase = storedBase * effectiveFactor
    local targetActualByCurrent = targetBase * currentMultiplier
    local targetActualCap = storedActual * effectiveFactor
    local targetActual = math.min(targetActualByCurrent, targetActualCap)
    local readerRatio = 1 / math.max(0.0001, currentMultiplier)
    local journalRatio = storedActual > EPSILON and (storedBase / storedActual) or readerRatio
    local baseRatio = math.max(journalRatio, readerRatio)
    return {
        storedBase = storedBase,
        storedActual = storedActual,
        currentActual = currentActual,
        targetBase = targetBase,
        targetActualByCurrent = targetActualByCurrent,
        targetActualCap = targetActualCap,
        targetActual = targetActual,
        baseRatio = baseRatio,
        grantActual = math.max(0, targetActual - currentActual),
    }
end

local function calculateRecovery(player, character, journal, context)
    reconcileCharacterXP(player, character, context)

    local tier = SJZ.getTier(journal.fullType)
    local effective, tierPercent, wearPenalty = SJZ.getEffectivePercent(tier, journal.uses)
    local effectiveFactor = effective / 100
    local includeMedia = SJZ.getSandbox("RecoverTVVHSXP")
    local result = {
        skills = {},
        recipes = {},
        skillCount = 0,
        recipeCount = 0,
        xpTotal = 0,
        baseTotal = 0,
        effectivePercent = effective,
        tierPercent = tierPercent,
        wearPenalty = wearPenalty,
        hasEligibleContent = false,
        alreadyKnown = false,
        survivedHoursGrant = 0,
        zombieKillsGrant = 0,
    }

    for perkId, rawSkill in pairs(journal.skills or {}) do
        local perk = SJZ.getPerkById(perkId)
        if perk and SJZ.isPerkEligible(perk) and canGrantPerkXP(player, perk) then
            local stored = getJournalSkillData(rawSkill)
            local storedBase = includeMedia and stored.base or stored.regularBase
            local storedActual = includeMedia and stored.actual or stored.regularActual
            local storedMediaBase = includeMedia and stored.mediaBase or 0
            local storedMediaActual = includeMedia and stored.mediaActual or 0
            if storedBase > EPSILON then
                result.hasEligibleContent = true

                local currentMultiplier = getMultiplierCached(player, perk, context)
                local _, _, _, _, currentMediaActual, currentRegularActual = getTrackedProgress(character, perkId)
                local hidden = SJZ.isHiddenSkill(perk)
                if hidden then currentRegularActual = SJZ.getSkillXP(player, perk) end
                if not includeMedia then
                    currentMediaActual = 0
                end

                local regular = buildRecoveryComponent(stored.regularBase, stored.regularActual, currentRegularActual, currentMultiplier, effectiveFactor)
                local media = buildRecoveryComponent(storedMediaBase, storedMediaActual, currentMediaActual, currentMultiplier, effectiveFactor)
                -- Lifestyle only keeps whole XP points for hidden skills.
                if hidden then regular.grantActual = math.floor(regular.grantActual + EPSILON) end
                local requestedGrantXP = regular.grantActual + media.grantActual
                local currentXP = SJZ.getSkillXP(player, perk)
                local maxGrantXP = math.max(0, perk:getTotalXpForLevel(10) - currentXP)
                local scale = requestedGrantXP > EPSILON and math.min(1, maxGrantXP / requestedGrantXP) or 0
                local grantRegularXP = regular.grantActual * scale
                local grantMediaXP = media.grantActual * scale
                local grantXP = grantRegularXP + grantMediaXP
                local grantRegularBase = grantRegularXP * regular.baseRatio
                local grantMediaBase = grantMediaXP * media.baseRatio
                local targetActual = regular.targetActual + media.targetActual
                local targetActualByCurrent = regular.targetActualByCurrent + media.targetActualByCurrent
                local lossReason = "none"
                if currentMultiplier + EPSILON < stored.recordMultiplier then
                    lossReason = "lostBonus"
                elseif targetActual + EPSILON < targetActualByCurrent then
                    lossReason = "cappedToOriginal"
                elseif effectiveFactor + EPSILON < 1 then
                    lossReason = "tierWear"
                end

                result.skills[perkId] = {
                    -- The snapshot is sent to the client: no Lua functions in it.
                    perk = not hidden and perk or nil,
                    perkId = perkId,
                    id = perkId,
                    name = tostring(perk:getName()),
                    category = SJZ.getPerkCategory(perk),
                    currentLevel = SJZ.getSkillLevel(player, perk),
                    currentXP = SJZ.round(currentXP, 2),
                    recordedBase = SJZ.round(storedBase, 2),
                    recordedActual = SJZ.round(storedActual, 2),
                    recordMultiplier = SJZ.round(stored.recordMultiplier, 3),
                    currentMultiplier = SJZ.round(currentMultiplier, 3),
                    multiplier = SJZ.round(currentMultiplier, 3),
                    grantMultiplier = currentMultiplier,
                    regularBaseRatio = regular.baseRatio,
                    mediaBaseRatio = media.baseRatio,
                    recoverableXP = SJZ.round(grantXP, 2),
                    targetActual = SJZ.round(targetActual, 2),
                    estimatedLevel = SJZ.getLevelForXP(perk, currentXP + grantXP),
                    alreadyKnown = grantXP <= EPSILON,
                    lossReason = lossReason,
                    grantXP = grantXP,
                    grantBase = grantRegularBase + grantMediaBase,
                    grantRegularBase = grantRegularBase,
                    grantMediaBase = grantMediaBase,
                    grantRegularXP = grantRegularXP,
                    grantMediaXP = grantMediaXP,
                }

                if grantXP > EPSILON then
                    result.skillCount = result.skillCount + 1
                    result.xpTotal = result.xpTotal + grantXP
                    result.baseTotal = result.baseTotal + grantRegularBase + grantMediaBase
                end
            end
        end
    end

    if SJZ.getSandbox("RecoverRecipes") then
        local known = getKnownRecipesCached(player, context)
        for recipeId, recorded in pairs(getJournalRecipes(journal)) do
            if recorded then
                result.hasEligibleContent = true
                if not known[recipeId] then
                    result.recipes[recipeId] = true
                    result.recipeCount = result.recipeCount + 1
                end
            end
        end
    end

    -- Survival time and zombie kills are always recorded (see commitRecord),
    -- but only ever recovered when their sandbox option is on, and only ever
    -- upward: recovering a journal must never make a character regress.
    if SJZ.getSandbox("RecoverSurvivalTime") then
        local recordedSurvivedHours = normalizePositive(journal.survivedHours)
        if recordedSurvivedHours > EPSILON then
            result.hasEligibleContent = true
            if recordedSurvivedHours > getHoursSurvived(player) + EPSILON then
                result.survivedHoursGrant = recordedSurvivedHours
            end
        end
    end
    if SJZ.getSandbox("RecoverZombieKills") then
        local recordedZombieKills = normalizePositive(journal.zombieKills)
        if recordedZombieKills > EPSILON then
            result.hasEligibleContent = true
            if recordedZombieKills > getZombieKillCount(player) then
                result.zombieKillsGrant = recordedZombieKills
            end
        end
    end

    result.alreadyKnown = result.hasEligibleContent and result.skillCount <= 0 and result.recipeCount <= 0
        and result.survivedHoursGrant <= 0 and result.zombieKillsGrant <= 0
    return result
end

local function sortedSkillSnapshot(recovery)
    local rows = {}
    for _, row in pairs(recovery.skills or {}) do
        table.insert(rows, row)
    end
    table.sort(rows, function(a, b)
        local ao = SJZ.CATEGORY_ORDER[a.category] or 99
        local bo = SJZ.CATEGORY_ORDER[b.category] or 99
        if ao == bo then return string.lower(a.name) < string.lower(b.name) end
        return ao < bo
    end)
    return rows
end

local function recipeDisplayName(recipeId)
    if getRecipeDisplayName then
        local value = getRecipeDisplayName(recipeId)
        if value and value ~= "" then return tostring(value) end
    end
    return tostring(recipeId)
end

local function sortedRecipeSnapshot(player, journal, context)
    local known = getKnownRecipesCached(player, context)
    local rows = {}
    local recipesEnabled = SJZ.getSandbox("RecoverRecipes")
    for recipeId, recorded in pairs(getJournalRecipes(journal)) do
        if recorded then
            table.insert(rows, {
                id = recipeId,
                name = recipeDisplayName(recipeId),
                recorded = true,
                known = known[recipeId] == true,
                recoverable = recipesEnabled and not known[recipeId],
            })
        end
    end
    table.sort(rows, function(a, b) return string.lower(a.name) < string.lower(b.name) end)
    return rows
end

local function getPlayerCharacterName(player)
    local fullName = tryCallNoArg(player, "getFullName")
    if fullName and tostring(fullName):match("%S") then
        return tostring(fullName)
    end
    local descriptor = tryCallNoArg(player, "getDescriptor")
    if descriptor then
        local forename = tryCallNoArg(descriptor, "getForename") or ""
        local surname = tryCallNoArg(descriptor, "getSurname") or ""
        local full = (tostring(forename or "") .. " " .. tostring(surname or "")):gsub("^%s+", ""):gsub("%s+$", "")
        if full:match("%S") then return full end
    end
    local displayName = tryCallNoArg(player, "getDisplayName")
    if displayName and tostring(displayName):match("%S") then
        return tostring(displayName)
    end
    local username = tryCallNoArg(player, "getUsername")
    if username and tostring(username):match("%S") then
        return tostring(username)
    end
    return "Unknown"
end

local function isTraitTranslationKey(value)
    return value and tostring(value):match("^UI_trait_") ~= nil
end

local function translateKey(key)
    key = key and tostring(key) or nil
    if not key or key == "" or not getText then return nil end
    local ok, translated = pcall(function() return getText(key) end)
    if ok and translated and tostring(translated):match("%S") and tostring(translated) ~= key then
        return tostring(translated)
    end
    return nil
end

local function prettifyTraitId(value)
    value = value and tostring(value) or nil
    if not value or value == "" then return nil end
    value = value:gsub("^UI_trait_", "")
    value = value:gsub("^Trait_", "")
    value = value:gsub("^[^:]+:", "")
    value = value:gsub("[_%-%s]+", " ")
    value = value:gsub("(%l)(%u)", "%1 %2")
    value = value:gsub("^%s+", ""):gsub("%s+$", "")
    if value == "" then return nil end
    return value:gsub("(%S+)", function(word)
        if word:upper() == word then return word end
        return word:sub(1, 1):upper() .. word:sub(2)
    end)
end

local function normalizeTraitLabel(label, id)
    label = label and tostring(label) or nil
    id = id and tostring(id) or nil

    if label and label:match("%S") then
        if isTraitTranslationKey(label) then
            return translateKey(label) or translateKey(id) or prettifyTraitId(id) or prettifyTraitId(label)
        end
        return label
    end

    if id and id:match("%S") then
        return translateKey(id) or translateKey("UI_trait_" .. id) or prettifyTraitId(id)
    end
    return nil
end

local function resolveTraitLabel(entry)
    local id = nil
    local label = nil

    if type(entry) == "string" then
        id = entry
    elseif entry then
        label = tryCallNoArg(entry, "getLabel")
        id = tryCallNoArg(entry, "getType") or tryCallNoArg(entry, "getTraitID") or tryCallNoArg(entry, "name")
    end

    -- B42 stores the character's active traits as CharacterTrait values.
    -- Resolve those values through the definition registry, just like the
    -- vanilla character screen does, before trying legacy APIs.
    if entry and (not label or tostring(label) == "") and CharacterTraitDefinition
            and CharacterTraitDefinition.getCharacterTraitDefinition then
        local okDefinition, definition = pcall(function()
            return CharacterTraitDefinition.getCharacterTraitDefinition(entry)
        end)
        if okDefinition and definition then
            local definitionLabel = tryCallNoArg(definition, "getLabel")
            if definitionLabel and tostring(definitionLabel):match("%S") then
                label = definitionLabel
            end
            id = tryCallNoArg(definition, "getType") or id
        end
    end

    if (not label or tostring(label) == "" or isTraitTranslationKey(label)) and id and TraitFactory and TraitFactory.getTrait then
        local ok, traitDef = pcall(function() return TraitFactory.getTrait(tostring(id)) end)
        if ok and traitDef then
            local fromFactory = tryCallNoArg(traitDef, "getLabel")
            if fromFactory and tostring(fromFactory):match("%S") and not isTraitTranslationKey(fromFactory) then
                label = fromFactory
            end
        end
    end

    if (not label or tostring(label) == "" or isTraitTranslationKey(label)) and id then
        local key = "UI_trait_" .. tostring(id)
        local localized = translateKey(key)
        if localized and localized ~= key and tostring(localized):match("%S") then
            label = localized
        end
    end

    return normalizeTraitLabel(label, id)
end

local function getTraitDefinitions()
    if TRAIT_DEFINITIONS_CACHE then
        return TRAIT_DEFINITIONS_CACHE
    end

    local result = {}
    if CharacterTraitDefinition and CharacterTraitDefinition.getTraits then
        local okTraits, traitDefs = pcall(function() return CharacterTraitDefinition.getTraits() end)
        local sizeFn = okTraits and traitDefs and traitDefs.size or nil
        local getFn = okTraits and traitDefs and traitDefs.get or nil
        if type(sizeFn) == "function" and type(getFn) == "function" then
            local okSize, size = pcall(sizeFn, traitDefs)
            size = okSize and tonumber(size) or 0
            for i = 0, math.max(0, size - 1) do
                local okEntry, entry = pcall(getFn, traitDefs, i)
                if okEntry and entry then
                    local traitId = tryCallNoArg(entry, "getType") or tryCallNoArg(entry, "getTraitID") or tryCallNoArg(entry, "name")
                    if traitId and tostring(traitId):match("%S") then
                        result[#result + 1] = {
                            id = traitId,
                            label = resolveTraitLabel(entry),
                        }
                    end
                end
            end
        end
    end

    TRAIT_DEFINITIONS_CACHE = result
    return TRAIT_DEFINITIONS_CACHE
end

local function getPlayerTraits(player)
    local result = {}
    local seen = {}

    local function addTraitLabel(label)
        label = label and tostring(label) or nil
        if not label or label == "" or seen[label] then return end
        seen[label] = true
        result[#result + 1] = label
    end

    -- Build 42 source of truth. This is the same path used by
    -- ISCharacterScreen.setDisplayedTraits in the vanilla UI.
    local characterTraits = tryCallNoArg(player, "getCharacterTraits")
    local knownTraits = tryCallNoArg(characterTraits, "getKnownTraits")
    local knownSizeFn = knownTraits and knownTraits.size or nil
    local knownGetFn = knownTraits and knownTraits.get or nil
    if type(knownSizeFn) == "function" and type(knownGetFn) == "function" then
        local okSize, size = pcall(knownSizeFn, knownTraits)
        size = okSize and tonumber(size) or 0
        for i = 0, math.max(0, size - 1) do
            local okEntry, entry = pcall(knownGetFn, knownTraits, i)
            if okEntry and entry then
                addTraitLabel(resolveTraitLabel(entry))
            end
        end
    end

    if #result == 0 and player and player.hasTrait then
        for _, trait in ipairs(getTraitDefinitions()) do
            local okHasTrait, value = pcall(function() return player:hasTrait(trait.id) end)
            if okHasTrait and value == true then
                addTraitLabel(trait.label or trait.id)
            end
        end
    end

    if #result == 0 then
        -- Compatibility fallback for older builds/modded character objects.
        local traits = tryCallNoArg(player, "getTraits")
        local sizeFn = traits and traits.size or nil
        local getFn = traits and traits.get or nil
        if type(sizeFn) == "function" and type(getFn) == "function" then
            local okSize, size = pcall(sizeFn, traits)
            size = okSize and tonumber(size) or 0
            for i = 0, math.max(0, size - 1) do
                local okEntry, entry = pcall(getFn, traits, i)
                if okEntry then
                    addTraitLabel(resolveTraitLabel(entry))
                end
            end
        end
    end

    table.sort(result, function(a, b) return string.lower(a) < string.lower(b) end)
    return result
end

local function makeSnapshot(player, item, journal, character, reason)
    local context = {}
    local tier = SJZ.getTier(journal.fullType or item:getFullType())
    local recovery = calculateRecovery(player, character, journal, context)
    local effective, tierPercent, wearPenalty = SJZ.getEffectivePercent(tier, journal.uses)
    local maxUses = getMaxRecoveries(journal)
    local sameLife = journal.writers[character.id] == true
    local claimed = journal.claims[character.id] == true
    local ownerOK = ownerMatches(player, journal)
    local exhausted = (hasRecoveryLimit(maxUses) and journal.uses >= maxUses) or journal.destroyed == true
    local canRecover = ownerOK and not sameLife and not claimed and not exhausted and recovery.hasEligibleContent
    local recordPlan = buildRecordPlan(player, character, journal, context)
    -- An admin-released journal must be recovered before it can be written
    -- again. Otherwise a recipient could overwrite the stranded recovery
    -- data before becoming the new owner.
    local canRecord = ownerOK and not journal.adminReleasePending and not journal.destroyed and not recordPlan.identical and (recordPlan.skillCount > 0 or recordPlan.recipeCount > 0)

    return {
        valid = true,
        reason = reason,
        itemId = item:getID(),
        itemName = tostring(item:getDisplayName()),
        uuid = journal.uuid,
        owner = journal.ownerName or "",
        ownerMatch = ownerOK,
        author = journal.author or "",
        tier = tier and tier.id or "Unknown",
        tierPercent = SJZ.round(tierPercent, 1),
        wearPenalty = SJZ.round(wearPenalty, 1),
        effectivePercent = SJZ.round(effective, 1),
        totalLossPercent = SJZ.round(100 - effective, 1),
        integrity = SJZ.round(math.max(0, 100 - wearPenalty), 1),
        uses = journal.uses,
        maxUses = maxUses,
        destroyed = journal.destroyed == true,
        claimed = claimed,
        sameLife = sameLife,
        alreadyKnown = recovery.alreadyKnown,
        recordedSkillCount = countRecordedSkills(journal.skills),
        recordedRecipeCount = SJZ.countSet(getJournalRecipes(journal)),
        lastRecordedAt = journal.lastRecordedAt or 0,
        lastRecordedText = journal.lastRecordedText or "",
        characterName = getPlayerCharacterName(player),
        survivedHours = SJZ.round(math.max(0, SJZ.getWorldHours() - (tonumber(character.createdAt) or 0)), 2),
        zombieKills = getZombieKillCount(player),
        traits = getPlayerTraits(player),
        canRecord = canRecord,
        canRecover = canRecover,
        recordableSkillCount = recordPlan.skillCount,
        recordableRecipeCount = recordPlan.recipeCount,
        recoverableXP = SJZ.round(recovery.xpTotal, 2),
        recoverableSkillCount = recovery.skillCount,
        recoverableRecipeCount = recovery.recipeCount,
        willDestroy = hasRecoveryLimit(maxUses) and journal.uses + 1 >= maxUses,
        recoverRecipesEnabled = SJZ.getSandbox("RecoverRecipes"),
        recoverMediaEnabled = SJZ.getSandbox("RecoverTVVHSXP"),
        skills = sortedSkillSnapshot(recovery),
        recipes = sortedRecipeSnapshot(player, journal, context),
    }
end

local function send(player, command, args)
    args = args or {}
    if player then args.playerOnlineId = player:getOnlineID() end
    if isServer() then
        sendServerCommand(player, SJZ.MODULE, command, args)
    elseif SJZ.Client and SJZ.Client.onServerCommand then
        SJZ.Client.onServerCommand(SJZ.MODULE, command, args)
    end
end

local function reject(player, reason, itemId, duplicateJournal)
    local uuid = ""
    local item = getItem(player, itemId)
    local data = item and SJZ.getJournalData(item, false) or nil
    if data and data.uuid then uuid = tostring(data.uuid) end
    audit("rejected", player, tostring(reason) .. " item=" .. tostring(itemId or "") .. " uuid=" .. uuid)
    local response = { reason = reason, itemId = itemId }
    if reason == "duplicateUUID" then
        local registeredOwner = getRegisteredOwnerName(duplicateJournal)
        if registeredOwner ~= "" then response.duplicateOwner = registeredOwner end
    end
    send(player, "actionRejected", response)
end

local function sendState(player, itemId, reason)
    local item = getItem(player, itemId)
    if not item then
        send(player, "state", { valid = false, reason = "itemMissing", itemId = itemId })
        return
    end
    local journal, errorCode, duplicateJournal = ensureJournal(player, item)
    if not journal then
        local response = { valid = false, reason = errorCode, itemId = itemId }
        if errorCode == "duplicateUUID" then
            local registeredOwner = getRegisteredOwnerName(duplicateJournal)
            if registeredOwner ~= "" then response.duplicateOwner = registeredOwner end
        end
        send(player, "state", response)
        return
    end
    local character = Server.ensureCharacter(player)
    send(player, "state", makeSnapshot(player, item, journal, character, reason))
end

local function makeToken(player, item, journal, kind, seconds)
    local account = Server.getAccountKey(player)
    local tokenId = makeUUID("token")
    local issued = nowMs()
    local actionMs = math.max(1000, math.floor((tonumber(seconds) or 1) * 1000))
    local token = {
        id = tokenId,
        account = account,
        playerOnlineId = player:getOnlineID(),
        itemId = item:getID(),
        uuid = journal.uuid,
        kind = kind,
        issuedAt = issued,
        earliestAt = issued + math.max(750, actionMs - 250),
        expiresAt = issued + actionMs + ACTION_TOKEN_GRACE_MS,
    }
    Server.runtime.tokens[tokenId] = token
    Server.runtime.locks[journal.uuid] = tokenId
    return token
end

local function clearToken(token)
    if not token then return end
    Server.runtime.tokens[token.id] = nil
    if Server.runtime.locks[token.uuid] == token.id then
        Server.runtime.locks[token.uuid] = nil
    end
end

local auditToken

local function getLockToken(journal)
    if not journal or not journal.uuid then return nil end
    local tokenId = Server.runtime.locks[journal.uuid]
    if not tokenId then return nil end
    local token = Server.runtime.tokens[tokenId]
    if not token then
        Server.runtime.locks[journal.uuid] = nil
        return nil
    end
    return token
end

local function releaseStaleLockForPlayer(player, journal)
    local token = getLockToken(journal)
    if not token then return false end

    local currentTime = nowMs()
    if currentTime > (tonumber(token.expiresAt) or 0) then
        auditToken("token-expired", player, token, "item=" .. tostring(token.itemId or ""))
        clearToken(token)
        return true
    end

    if token.account == Server.getAccountKey(player) and token.playerOnlineId ~= player:getOnlineID() then
        auditToken("token-replaced", player, token, "item=" .. tostring(token.itemId or "") .. " oldOnlineId=" .. tostring(token.playerOnlineId) .. " newOnlineId=" .. tostring(player:getOnlineID()))
        clearToken(token)
        return true
    end

    return false
end

auditToken = function(action, player, tokenOrId, details)
    local tokenId = type(tokenOrId) == "table" and tokenOrId.id or tokenOrId
    audit(action, player, "token=" .. tostring(tokenId or "") .. " " .. tostring(details or ""))
end

local function logActionStarted(player, args)
    local token = Server.runtime.tokens[tostring(args and args.token or "")]
    if not token then
        audit("Journal Action START IGNORED", player, "reason=missing-token token=" .. tostring(args and args.token or "") .. " item=" .. tostring(args and args.itemId or ""))
        return
    end
    if token.account ~= Server.getAccountKey(player)
            or token.playerOnlineId ~= player:getOnlineID()
            or token.itemId ~= tonumber(args and args.itemId)
            or token.kind ~= tostring(args and args.kind or "") then
        audit("Journal Action START IGNORED", player, "reason=mismatch token=" .. tostring(token.id or "") .. " item=" .. tostring(args and args.itemId or ""))
        return
    end
    audit(journalActionLabel(token.kind) .. " START", player, "token=" .. tostring(token.id or "") .. " item=" .. tostring(token.itemId or "") .. " uuid=" .. tostring(token.uuid or ""))
end

local function beginAction(player, args, kind)
    local itemId = args and args.itemId
    local item = getItem(player, itemId)
    if not item then return reject(player, "itemMissing", itemId) end
    local journal, errorCode, duplicateJournal = ensureJournal(player, item)
    if not journal then return reject(player, errorCode, itemId, duplicateJournal) end
    releaseStaleLockForPlayer(player, journal)
    if getLockToken(journal) then return reject(player, "busy", itemId) end
    if not ownerMatches(player, journal) then return reject(player, "wrongOwner", itemId) end

    local character = Server.ensureCharacter(player)
    local ok, envReason, tool = validateEnvironment(player, kind == "record")
    if not ok then return reject(player, envReason, itemId) end
    local context = {}

    local recordedSkillCount = 0
    local recoverableSkillCount = 0
    if kind == "record" then
        if journal.adminReleasePending then return reject(player, "adminReleaseMustRecover", itemId) end
        local plan = buildRecordPlan(player, character, journal, context)
        recordedSkillCount = plan.skillCount
        if plan.skillCount + plan.recipeCount <= 0 or plan.identical then return reject(player, "nothingToRecord", itemId) end
        local loss = buildOverwriteLoss(player, character, journal, plan, context)
        if loss then
            local details = "item=" .. tostring(itemId) .. " uuid=" .. tostring(journal.uuid)
                .. " lowerSkills=" .. loss.skillCount .. " lostRecipes=" .. loss.recipeCount
            if args.confirmOverwrite ~= true then
                local maxUses = getMaxRecoveries(journal)
                local recovery = calculateRecovery(player, character, journal, context)
                loss.itemId = item:getID()
                loss.canRecover = not journal.destroyed and not journal.claims[character.id]
                    and not journal.writers[character.id]
                    and not (hasRecoveryLimit(maxUses) and journal.uses >= maxUses)
                    and recovery.skillCount + recovery.recipeCount > 0
                audit("Write Journal OVERWRITE WARNING", player, details)
                return send(player, "confirmOverwrite", loss)
            end
            audit("Write Journal OVERWRITE CONFIRMED", player, details)
        end
    else
        local maxUses = getMaxRecoveries(journal)
        if journal.destroyed or (hasRecoveryLimit(maxUses) and journal.uses >= maxUses) then return reject(player, "exhausted", itemId) end
        if journal.claims[character.id] then return reject(player, "alreadyClaimed", itemId) end
        if journal.writers[character.id] then return reject(player, "sameLife", itemId) end
        if journal.adminReleasePending then
            rebaseCharacterXPToPlayer(player, character, context)
        end
        local recovery = calculateRecovery(player, character, journal, context)
        recoverableSkillCount = recovery.skillCount
        if not recovery.hasEligibleContent then return reject(player, "nothingToRecover", itemId) end
        if recovery.alreadyKnown then return reject(player, "alreadyKnown", itemId) end
    end

    -- Only skills cost time. Recipes are stored and restored as metadata in the
    -- same operation: charging for each one made characters who know many
    -- recipes spend minutes writing, and tens of minutes recovering.
    local seconds
    if kind == "record" then
        local speed = math.max(0.1, tonumber(SJZ.getSandbox("RecordSpeedMultiplier")) or 1)
        seconds = math.max(3, recordedSkillCount * 2 / speed)
    else
        seconds = math.max(3, recoverableSkillCount * (tonumber(SJZ.getSandbox("ReadSecondsPerSkill")) or 4))
    end
    local token = makeToken(player, item, journal, kind, seconds)
    token.toolId = tool and tool:getID() or nil
    audit(journalActionLabel(kind) .. " ACCEPTED", player, "token=" .. tostring(token.id or "") .. " item=" .. tostring(item:getID()) .. " uuid=" .. tostring(journal.uuid) .. " durationSeconds=" .. tostring(SJZ.round(seconds, 2)))
    send(player, "actionAccepted", {
        kind = kind,
        token = token.id,
        itemId = item:getID(),
        toolId = token.toolId,
        seconds = seconds,
    })
end

local function validateCommit(player, args, expectedKind)
    local tokenId = args and tostring(args.token or "")
    local token = Server.runtime.tokens[tokenId]
    if not token then
        auditToken("token-rejected", player, tokenId, "reason=missing expected=" .. tostring(expectedKind) .. " item=" .. tostring(args and args.itemId or ""))
        return nil, nil, nil, "invalidToken"
    end
    if token.kind ~= expectedKind then
        auditToken("token-rejected", player, token, "reason=kind expected=" .. tostring(expectedKind) .. " actual=" .. tostring(token.kind))
        return nil, nil, nil, "invalidToken"
    end
    if token.account ~= Server.getAccountKey(player) or token.playerOnlineId ~= player:getOnlineID() then
        auditToken("token-rejected", player, token, "reason=player expectedAccount=" .. tostring(token.account) .. " actualAccount=" .. tostring(Server.getAccountKey(player)) .. " expectedOnlineId=" .. tostring(token.playerOnlineId) .. " actualOnlineId=" .. tostring(player:getOnlineID()))
        clearToken(token)
        return nil, nil, nil, "invalidToken"
    end
    local currentTime = nowMs()
    if currentTime < token.earliestAt then
        clearToken(token)
        return nil, nil, nil, "tooEarly"
    end
    if currentTime > token.expiresAt then
        clearToken(token)
        return nil, nil, nil, "expiredToken"
    end
    local item = getItem(player, token.itemId)
    if not item then clearToken(token); return nil, nil, nil, "itemMissing" end
    local journal, errorCode = ensureJournal(player, item)
    if not journal or journal.uuid ~= token.uuid then
        auditToken("token-rejected", player, token, "reason=journal expectedUuid=" .. tostring(token.uuid) .. " actualUuid=" .. tostring(journal and journal.uuid or "") .. " error=" .. tostring(errorCode or ""))
        clearToken(token)
        return nil, nil, nil, errorCode or "invalidToken"
    end
    if Server.runtime.locks[journal.uuid] ~= token.id then
        auditToken("token-rejected", player, token, "reason=lock expected=" .. tostring(token.id) .. " actual=" .. tostring(Server.runtime.locks[journal.uuid] or ""))
        clearToken(token)
        return nil, nil, nil, "invalidToken"
    end
    return token, item, journal, nil
end

local function commitRecord(player, args)
    local requested = Server.runtime.tokens[tostring(args and args.token or "")]
    local rejectItemId = requested and requested.itemId or (args and args.itemId)
    local token, item, journal, errorCode = validateCommit(player, args, "record")
    if not token then return reject(player, errorCode, rejectItemId) end
    local character = Server.ensureCharacter(player)
    local ok, envReason, tool = validateEnvironment(player, true)
    if not ok then clearToken(token); return reject(player, envReason, item:getID()) end
    if token.toolId and (not tool or tool:getID() ~= token.toolId) then
        clearToken(token)
        return reject(player, "writingTool", item:getID())
    end
    if not ownerMatches(player, journal) then clearToken(token); return reject(player, "wrongOwner", item:getID()) end
    if journal.adminReleasePending then clearToken(token); return reject(player, "adminReleaseMustRecover", item:getID()) end

    local plan = buildRecordPlan(player, character, journal, {})
    if plan.skillCount + plan.recipeCount <= 0 or plan.identical then
        clearToken(token)
        return reject(player, "nothingToRecord", item:getID())
    end

    if not journal.ownerAccount or journal.ownerAccount == false then
        journal.ownerAccount = Server.getAccountKey(player)
        journal.ownerName = tostring(player:getUsername() or player:getDisplayName() or "Unknown")
        journal.author = tostring(player:getDisplayName() or player:getUsername() or "Unknown")
    end
    journal.skills = {}
    for perkId, row in pairs(plan.skills) do
        journal.skills[perkId] = {
            base = row.base,
            actual = row.actual,
            recordMultiplier = row.recordMultiplier,
            mediaBase = row.mediaBase,
            mediaActual = row.mediaActual,
        }
    end
    setJournalRecipes(Server.getLedger(), journal, plan.recipes)
    -- Always captured regardless of the RecoverSurvivalTime/RecoverZombieKills
    -- sandbox options: those toggles only gate whether a later recovery
    -- applies the value, not whether it gets recorded.
    journal.survivedHours = SJZ.round(getHoursSurvived(player), 2)
    journal.zombieKills = getZombieKillCount(player)
    journal.writers[character.id] = true
    journal.lastRecordedAt = SJZ.getWorldHours()
    journal.lastRecordedText = os.date and os.date("%d/%m/%Y %H:%M") or ""
    journal.fullType = item:getFullType()
    syncJournalTooltipSummary(item, journal)
    consumeWritingTool(player, tool)
    syncItemState(player, item)
    clearToken(token)

    audit("Write Journal STOP", player, "uuid=" .. tostring(journal.uuid) .. " savedSkills=" .. plan.skillCount .. " savedRecipes=" .. plan.recipeCount .. " savedBaseXP=" .. SJZ.round(plan.baseTotal, 2))
    send(player, "result", { kind = "record", success = true, itemId = item:getID(), skillCount = plan.skillCount, recipeCount = plan.recipeCount, baseTotal = SJZ.round(plan.baseTotal, 2) })
    sendState(player, item:getID(), "record")
end

local function getEngineGrantFactor(player, perk)
    if not Perks or perk ~= Perks.Strength then return 1 end
    local nutrition = player and player:getNutrition() or nil
    if not nutrition then return 1 end
    local proteins = tonumber(nutrition:getProteins()) or 0
    if proteins > 50 and proteins < 300 then return 1.5 end
    if proteins < -300 then return 0.7 end
    return 1
end

local function applyExactXP(xp, perk, amount)
    if not xp or not perk or amount <= 0 then return false end

    local attempts = {
        function()
            xp:AddXP(perk, amount, false, false, true)
        end,
        function()
            xp:AddXP(perk, amount, false, false, false, true)
        end,
        function()
            xp:AddXP(perk, amount)
        end,
    }

    for _, attempt in ipairs(attempts) do
        if pcall(attempt) then
            return true
        end
    end

    return false
end

local function grantXPExact(player, row)
    local skill = SJZ.getPerkById(row.id)
    if SJZ.isHiddenSkill(skill) then
        return SJZ.setHiddenSkillXP(player, skill, SJZ.getSkillXP(player, skill) + row.grantXP + EPSILON)
    end

    local xp = player:getXp()
    local before = xp:getXP(row.perk)
    local target = before + math.max(0, tonumber(row.grantXP) or 0)
    local factor = getEngineGrantFactor(player, row.perk)

    for _ = 1, 3 do
        local current = xp:getXP(row.perk)
        local remaining = target - current
        if remaining <= 0.001 then break end
        local requested = remaining / math.max(0.0001, factor)
        if not applyExactXP(xp, row.perk, requested) then
            error("unable to apply XP delta")
        end
        local after = xp:getXP(row.perk)
        local delta = after - current
        if delta <= 0.0001 then break end
        if math.abs(requested) > 0.0001 then
            factor = math.max(0.0001, delta / requested)
        end
    end

    return math.max(0, xp:getXP(row.perk) - before)
end

local function commitRecover(player, args)
    local requested = Server.runtime.tokens[tostring(args and args.token or "")]
    local rejectItemId = requested and requested.itemId or (args and args.itemId)
    local token, item, journal, errorCode = validateCommit(player, args, "recover")
    if not token then return reject(player, errorCode, rejectItemId) end
    local character = Server.ensureCharacter(player)
    local ok, envReason = validateEnvironment(player, false)
    if not ok then clearToken(token); return reject(player, envReason, item:getID()) end
    if not ownerMatches(player, journal) then clearToken(token); return reject(player, "wrongOwner", item:getID()) end
    if journal.claims[character.id] then clearToken(token); return reject(player, "alreadyClaimed", item:getID()) end
    if journal.writers[character.id] then clearToken(token); return reject(player, "sameLife", item:getID()) end
    -- Belt-and-braces against the global ledger reverting to a pre-claim state
    -- after a server crash (it saves on its own cadence, separate from this
    -- player's own save). character.recoveredJournals is saved together with
    -- this player's Xp, so it survives even when the ledger's claim does not.
    character.recoveredJournals = character.recoveredJournals or {}
    if character.recoveredJournals[journal.uuid] then clearToken(token); return reject(player, "alreadyClaimed", item:getID()) end

    local maxUses = getMaxRecoveries(journal)
    if journal.destroyed or (hasRecoveryLimit(maxUses) and journal.uses >= maxUses) then clearToken(token); return reject(player, "exhausted", item:getID()) end
    local recovery = calculateRecovery(player, character, journal, {})
    if not recovery.hasEligibleContent then
        clearToken(token)
        return reject(player, "nothingToRecover", item:getID())
    end
    if recovery.alreadyKnown then
        clearToken(token)
        return reject(player, "alreadyKnown", item:getID())
    end

    local bindReleasedJournal = journal.adminReleasePending == true

    -- Reserve the claim/use before granting. If an unexpected Lua error occurs
    -- after a partial grant, the recovery cannot be replayed for free.
    local usesBefore = journal.uses
    journal.claims[character.id] = true
    journal.uses = usesBefore + 1
    character.recoveredJournals[journal.uuid] = true

    local runtimeKey = runtimePlayerKey(player)
    Server.runtime.applyingRecovery[runtimeKey] = true
    local actualXP = 0
    local actualSkills = 0
    local hiddenXP = {}
    local hiddenLevelsBefore = {}
    local hasHiddenXP = false
    local learnedRecipes = 0
    local appliedSurvivalTime = false
    local appliedZombieKills = false
    local okApply, applyError = pcall(function()
        for perkId, row in pairs(recovery.skills) do
            if row.grantXP > EPSILON then
                local skill = SJZ.getPerkById(perkId)
                local granted = grantXPExact(player, row)
                if granted > EPSILON and SJZ.isHiddenSkill(skill) then
                    -- Its progress is read from the character itself, not tracked.
                    hiddenXP[perkId] = SJZ.getSkillXP(player, skill)
                    hiddenLevelsBefore[perkId] = row.currentLevel
                    hasHiddenXP = true
                    actualXP = actualXP + granted
                    actualSkills = actualSkills + 1
                elseif granted > EPSILON then
                    -- Base keeps the journal's own base/actual ratio (see
                    -- buildRecoveryComponent), never the reader's multiplier.
                    local requestedGrant = math.max(EPSILON, normalizePositive(row.grantXP))
                    local mediaShare = math.min(1, normalizePositive(row.grantMediaXP) / requestedGrant)
                    local grantedMediaActual = granted * mediaShare
                    local grantedRegularActual = granted - grantedMediaActual
                    local grantedMediaBase = grantedMediaActual * normalizePositive(row.mediaBaseRatio)
                    local grantedBase = grantedRegularActual * normalizePositive(row.regularBaseRatio) + grantedMediaBase
                    character.baseProgress[perkId] = normalizePositive(character.baseProgress[perkId]) + grantedBase
                    character.actualProgress[perkId] = normalizePositive(character.actualProgress[perkId]) + granted
                    character.mediaBase[perkId] = normalizePositive(character.mediaBase[perkId]) + math.min(grantedBase, grantedMediaBase)
                    character.mediaActualProgress[perkId] = normalizePositive(character.mediaActualProgress[perkId]) + math.min(granted, grantedMediaActual)
                    if character.mediaBase[perkId] > character.baseProgress[perkId] then
                        character.mediaBase[perkId] = character.baseProgress[perkId]
                    end
                    if character.mediaActualProgress[perkId] > character.actualProgress[perkId] then
                        character.mediaActualProgress[perkId] = character.actualProgress[perkId]
                    end
                    actualXP = actualXP + granted
                    actualSkills = actualSkills + 1
                end
            end
        end
        -- learnRecipe(id) looks for "meta" recipes after EVERY recipe: it walks
        -- all the craft recipes in the game, searching the player's known list
        -- for each one. A journal with hundreds of recipes froze the server
        -- for seconds. Add them without that search (second argument false)
        -- and run it once at the end for all of them.
        for recipeId in pairs(recovery.recipes) do
            if player:learnRecipe(recipeId, false) then
                learnedRecipes = learnedRecipes + 1
            end
        end
        if learnedRecipes > 0 then
            pcall(function() getScriptManager():checkMetaRecipes(player) end)
        end
        if recovery.survivedHoursGrant > EPSILON then
            player:setHoursSurvived(recovery.survivedHoursGrant)
            appliedSurvivalTime = true
        end
        if recovery.zombieKillsGrant > 0 then
            player:setZombieKills(math.floor(recovery.zombieKillsGrant))
            appliedZombieKills = true
        end
    end)
    if not okApply then
        applyError = tostring(applyError)
    end
    Server.runtime.applyingRecovery[runtimeKey] = nil
    -- Recovery deliberately bypasses AddXP tracking and updates baseProgress
    -- above. Move the real-XP observation forward so a later legitimate event
    -- cannot count the same recovery grant twice through the event listener.
    syncObservedXP(player, false)

    if actualXP <= EPSILON and learnedRecipes <= 0 and not appliedSurvivalTime and not appliedZombieKills then
        journal.claims[character.id] = nil
        journal.uses = usesBefore
        character.recoveredJournals[journal.uuid] = nil
        clearToken(token)
        if not okApply then
            audit("Read Journal ERROR", player, "uuid=" .. tostring(journal.uuid) .. " error=" .. tostring(applyError))
            return reject(player, "serverError", item:getID())
        end
        return reject(player, recovery.alreadyKnown and "alreadyKnown" or "nothingToRecover", item:getID())
    end

    -- An administrator can release a journal after a bad life transition.
    -- Bind it only after a successful recovery, never to the administrator
    -- who released it and never after a failed or partial-empty action.
    if bindReleasedJournal then
        journal.ownerAccount = Server.getAccountKey(player)
        journal.ownerName = tostring(player:getUsername() or player:getDisplayName() or "Unknown")
        journal.adminReleasePending = false
    end

    journal.lastRecoveredAt = SJZ.getWorldHours()
    local destroyed = hasRecoveryLimit(maxUses) and journal.uses >= maxUses
    if destroyed then
        journal.destroyed = true
        journal.boundItemId = 0
        removeInventoryItem(item)
    else
        syncJournalTooltipSummary(item, journal)
        syncItemState(player, item)
    end
    clearToken(token)

    if isServer() and actualXP > EPSILON and SyncXp then
        pcall(function() SyncXp(player) end)
    end
    -- The client owns Lifestyle's hidden skills and keeps pushing its own copy:
    -- hand it the new totals now, or the next push would undo the recovery.
    if hasHiddenXP then
        send(player, "hiddenSkills", { totals = hiddenXP, levelsBefore = hiddenLevelsBefore })
    end
    if isServer() and learnedRecipes > 0 and sendSyncPlayerFields then
        pcall(function() sendSyncPlayerFields(player, 0x00000001) end)
    end

    -- Tell the server-side anti-cheat only after this recovery has passed all
    -- journal validation and the XP mutation has completed.  The anti-cheat
    -- replaces its baseline immediately instead of opening a timed whitelist.
    if actualXP > EPSILON and _G.NoCheatServer
            and type(_G.NoCheatServer.acceptSkillBaseline) == "function" then
        pcall(function()
            _G.NoCheatServer.acceptSkillBaseline(player, {
                source = "SurvivalJournalZ",
                action = "journal_recovery",
                recoveredXP = SJZ.round(actualXP, 2),
                recoveredSkills = actualSkills,
                journalUUID = journal.uuid,
            })
        end)
    end

    local auditAction = okApply and "Read Journal STOP" or "Read Journal STOP PARTIAL"
    audit(auditAction, player, "uuid=" .. tostring(journal.uuid) .. " recoveredSkills=" .. actualSkills .. " recoveredRecipes=" .. learnedRecipes .. " recoveredXP=" .. SJZ.round(actualXP, 2) .. " survivalTime=" .. tostring(appliedSurvivalTime) .. " zombieKills=" .. tostring(appliedZombieKills) .. " use=" .. journal.uses .. (okApply and "" or " error=" .. tostring(applyError)))
    send(player, "result", {
        kind = "recover", success = true, itemId = item:getID(),
        skillCount = actualSkills, recipeCount = learnedRecipes,
        xpTotal = SJZ.round(actualXP, 2), uses = journal.uses, destroyed = destroyed,
        partial = not okApply,
        survivalTimeRecovered = appliedSurvivalTime,
        zombieKillsRecovered = appliedZombieKills,
    })
    if not destroyed then sendState(player, item:getID(), "recover") end
end

local function adminReleaseJournal(player, args)
    local itemId = args and args.itemId
    if not hasAdminAccess(player) then return reject(player, "adminRequired", itemId) end

    local item = getItem(player, itemId)
    if not item then return reject(player, "itemMissing", itemId) end
    local journal, errorCode, duplicateJournal = ensureJournal(player, item)
    if not journal then return reject(player, errorCode, itemId, duplicateJournal) end
    releaseStaleLockForPlayer(player, journal)
    if getLockToken(journal) then return reject(player, "busy", itemId) end

    local previousOwner = tostring(journal.ownerName or "")
    journal.uses = 0
    journal.destroyed = false
    journal.claims = {}
    journal.writers = {}
    journal.ownerAccount = false
    journal.ownerName = ""
    journal.adminReleasePending = true
    journal.lastAdminReleaseAt = SJZ.getWorldHours()
    syncJournalTooltipSummary(item, journal)
    syncItemState(player, item)
    audit("admin-journal-released", player, "uuid=" .. tostring(journal.uuid) .. " previousOwner=" .. previousOwner)
    send(player, "adminReleased", { itemId = item:getID() })
    sendState(player, item:getID(), "adminRelease")
end

function Server.onJournalUpgrade(player, oldJournal, newJournal, uuid)
    if not player or not oldJournal or not newJournal or not uuid then return end
    local ledger = Server.getLedger()
    local entry = ledger.journals[tostring(uuid)]
    if not entry then return end
    if entry.boundItemId ~= oldJournal:getID() then
        audit("upgrade-rejected", player, tostring(uuid) .. " old binding mismatch")
        return
    end
    local oldTier = SJZ.getTier(entry.fullType)
    local newTier = SJZ.getTier(newJournal)
    if not oldTier or not newTier or newTier.rank ~= oldTier.rank + 1 then
        audit("upgrade-rejected", player, tostring(uuid) .. " invalid tier")
        return
    end
    entry.boundItemId = newJournal:getID()
    entry.fullType = newJournal:getFullType()
    entry.lastUpgradedAt = SJZ.getWorldHours()
    syncJournalTooltipSummary(newJournal, entry)
    syncItemState(player, newJournal)
    audit("upgrade", player, tostring(uuid) .. " tier=" .. newTier.id)
end

-- (o Kahlua do servidor nao tem next(): testa "nao vazio" com pairs)
local function hasEntries(value)
    if type(value) ~= "table" then return false end
    for _ in pairs(value) do return true end
    return false
end

-- Read-only check for other mods (e.g. Survivor Shop) that must only trade
-- journals nobody has written or read yet. The item only carries uuid +
-- tooltip; ownership, uses, claims and writers live in the ledger, so the
-- ledger is authoritative. The tooltip is a fallback for entries the ledger
-- no longer has. Never mutates the item or the ledger. Returns
-- pristine, reason (reason is set only when not pristine, for logging).
function Server.isJournalItemPristine(item)
    if not item or not SJZ.isJournal(item) then return false, "notJournal" end
    local data = SJZ.getJournalData(item, false)
    if type(data) ~= "table" then return true end

    local tooltip = type(data.tooltip) == "table" and data.tooltip or nil
    if tooltip then
        if (tonumber(tooltip.uses) or 0) > 0 then return false, "tooltipUses" end
        if (tonumber(tooltip.recordedSkillCount) or 0) > 0 then return false, "tooltipSkills" end
        if (tonumber(tooltip.recordedRecipeCount) or 0) > 0 then return false, "tooltipRecipes" end
        if (tonumber(tooltip.recordedActualTotal) or 0) > EPSILON then return false, "tooltipXP" end
        if tostring(tooltip.lastRecordedText or "") ~= "" then return false, "tooltipRecorded" end
    end

    if not data.uuid then return true end
    local journal = Server.getLedger().journals[tostring(data.uuid)]
    if type(journal) ~= "table" then return true end

    -- boundItemId is deliberately not compared: a copy carrying a pristine
    -- journal's uuid holds nothing to launder, and a copy of a used journal
    -- is already caught by the owner/uses/content checks below.
    if journal.ownerAccount and journal.ownerAccount ~= false then return false, "owner" end
    if tostring(journal.ownerName or "") ~= "" or tostring(journal.author or "") ~= "" then return false, "owner" end
    if (tonumber(journal.uses) or 0) > 0 then return false, "uses" end
    if journal.destroyed == true then return false, "destroyed" end
    if journal.adminReleasePending == true then return false, "adminRelease" end
    if journal.lastRecordedAt or journal.lastRecoveredAt then return false, "used" end
    if hasEntries(journal.skills) or hasEntries(getJournalRecipes(journal)) then return false, "content" end
    if hasEntries(journal.claims) or hasEntries(journal.writers) then return false, "claims" end
    return true
end

local function onClientCommand(module, command, player, args)
    if module ~= SJZ.MODULE then return end
    args = type(args) == "table" and args or {}
    if (command == "commitRecord" or command == "commitRecover") and args.cancel then
        local token = Server.runtime.tokens[tostring(args.token or "")]
        if token and token.account == Server.getAccountKey(player) and token.playerOnlineId == player:getOnlineID() then
            audit(journalActionLabel(token.kind) .. " CANCELLED", player, "token=" .. tostring(token.id or "") .. " item=" .. tostring(args.itemId or "") .. " uuid=" .. tostring(token.uuid or ""))
            clearToken(token)
        else
            audit("Journal Action CANCEL IGNORED", player, "token=" .. tostring(args.token or "") .. " item=" .. tostring(args.itemId or ""))
        end
        return
    elseif command == "requestState" then
        Server.ensureCharacter(player)
        if args.itemId then sendState(player, args.itemId, "refresh") end
    elseif command == "beginRecord" then
        beginAction(player, args, "record")
    elseif command == "actionStarted" then
        logActionStarted(player, args)
    elseif command == "commitRecord" then
        commitRecord(player, args)
    elseif command == "beginRecover" then
        beginAction(player, args, "recover")
    elseif command == "commitRecover" then
        commitRecover(player, args)
    elseif command == "adminReleaseJournal" then
        adminReleaseJournal(player, args)
    end
end

Server.onClientCommand = onClientCommand

local function addBaseProgress(character, perkId, baseAmount)
    baseAmount = normalizePositive(baseAmount)
    if baseAmount <= EPSILON then return end
    character.baseProgress[perkId] = normalizePositive(character.baseProgress[perkId]) + baseAmount
end

local function addActualProgress(character, perkId, actualAmount)
    actualAmount = normalizePositive(actualAmount)
    if actualAmount <= EPSILON then return end
    character.actualProgress[perkId] = normalizePositive(character.actualProgress[perkId]) + actualAmount
end

local function addMediaBase(character, perkId, baseAmount)
    baseAmount = normalizePositive(baseAmount)
    if baseAmount <= EPSILON then return end
    local currentTotal = normalizePositive(character.baseProgress[perkId])
    local nextMedia = normalizePositive(character.mediaBase[perkId]) + baseAmount
    character.mediaBase[perkId] = math.min(currentTotal, nextMedia)
end

local function addMediaActualProgress(character, perkId, actualAmount)
    actualAmount = normalizePositive(actualAmount)
    if actualAmount <= EPSILON then return end
    local currentTotal = normalizePositive(character.actualProgress[perkId])
    local nextMedia = normalizePositive(character.mediaActualProgress[perkId]) + actualAmount
    character.mediaActualProgress[perkId] = math.min(currentTotal, nextMedia)
end

local function recordRealXP(character, perk, perkId, realAmount, isMedia)
    local savedCharacter = Server.ensureCharacter(character)
    local multiplier = SJZ.getCharacterMultiplier(character, perk)
    local baseAmount = realAmount / math.max(0.0001, multiplier)
    addBaseProgress(savedCharacter, perkId, baseAmount)
    addActualProgress(savedCharacter, perkId, realAmount)
    if isMedia then
        addMediaBase(savedCharacter, perkId, baseAmount)
        addMediaActualProgress(savedCharacter, perkId, realAmount)
    end
end

local function onAddXP(character, perk, amount)
    if not character or not perk or amount == nil then return end
    if not instanceof(character, "IsoPlayer") then return end
    local runtimeKey = runtimePlayerKey(character)
    if Server.runtime.applyingRecovery[runtimeKey] then return end
    Server.ensureCharacter(character)
    local perkId = SJZ.getPerkId(perk)
    if not perkId then return end
    local isMedia = isMediaXPSource()

    local realAmount = getRealXPDelta(character, perk, perkId)
    if realAmount > EPSILON then
        recordRealXP(character, perk, perkId, realAmount, isMedia)
        return
    end

    -- Some engine paths notify AddXP before the XP object is mutated. Recheck
    -- on the next tick; the observed snapshot still makes duplicate and load
    -- notifications resolve to zero.
    if (tonumber(amount) or 0) > 0 then
        Server.runtime.pendingXPChecks[runtimeKey] = Server.runtime.pendingXPChecks[runtimeKey] or {}
        local previousCheck = Server.runtime.pendingXPChecks[runtimeKey][perkId]
        Server.runtime.pendingXPChecks[runtimeKey][perkId] = {
            player = character,
            perk = perk,
            perkId = perkId,
            isMedia = isMedia or (previousCheck and previousCheck.isMedia == true),
        }
    end
end

local function processPendingXPChecks()
    local checks = Server.runtime.pendingXPChecks
    Server.runtime.pendingXPChecks = {}
    for runtimeKey, byPerk in pairs(checks) do
        if not Server.runtime.applyingRecovery[runtimeKey] then
            for perkId, check in pairs(byPerk) do
                local player = check.player
                local perk = check.perk
                if player and perk and not player:isDead() then
                    local realAmount = getRealXPDelta(player, perk, perkId)
                    if realAmount > EPSILON then
                        recordRealXP(player, perk, perkId, realAmount, check.isMedia == true)
                    end
                end
            end
        end
    end
end

local function cleanupTokens()
    local current = nowMs()
    for _, token in pairs(Server.runtime.tokens) do
        if current > token.expiresAt then clearToken(token) end
    end

    local onlineKeys = nil
    if isServer() then
        onlineKeys = {}
        local online = getOnlinePlayers()
        for playerIndex = 0, online:size() - 1 do
            local player = online:get(playerIndex)
            if player then
                onlineKeys[runtimePlayerKey(player)] = true
            end
        end
    end

    local function isOfflineRuntimeKey(runtimeKey)
        return onlineKeys and onlineKeys[runtimeKey] ~= true
    end

    if onlineKeys then
        for _, token in pairs(Server.runtime.tokens) do
            if isOfflineRuntimeKey(tokenRuntimeKey(token)) then
                clearToken(token)
            end
        end
    end

    for runtimeKey in pairs(Server.runtime.applyingRecovery) do
        if isOfflineRuntimeKey(runtimeKey) then
            Server.runtime.applyingRecovery[runtimeKey] = nil
        end
    end
    for runtimeKey in pairs(Server.runtime.observedXP) do
        if isOfflineRuntimeKey(runtimeKey) then
            Server.runtime.observedXP[runtimeKey] = nil
            Server.runtime.xpTrackingReadyAt[runtimeKey] = nil
            Server.runtime.pendingXPChecks[runtimeKey] = nil
        end
    end

    if current - (Server.runtime.lastCompactAtMs or 0) >= LEDGER_COMPACT_INTERVAL_MS then
        Server.runtime.lastCompactAtMs = current
        compactLedger(Server.getLedger())
    end
end

local function onServerStarted()
    Server.getLedger()
    audit("started", nil, "version=" .. SJZ.VERSION .. " schema=" .. SJZ.SCHEMA)
end

local function onCreatePlayer(playerIndexOrPlayer, player)
    -- B42 can invoke this event as (playerIndex, player) or with the player
    -- directly. Accept both forms so a real character creation is never lost.
    if not player and playerIndexOrPlayer and playerIndexOrPlayer.getModData then
        player = playerIndexOrPlayer
    end
    if player then
        Server.ensureCharacter(player)
        syncObservedXP(player, true)
    end
end

-- A new life is an authoritative server event. Do not infer it from missing
-- player modData: that data may be temporarily absent during MP resyncs.
local function onPlayerDeath(player)
    if not player then return end

    local ledger = Server.getLedger()
    local account = Server.getAccountKey(player)
    local playerData = player:getModData()
    local sjzData = playerData and playerData[SJZ.MOD_DATA_KEY]
    local character = type(sjzData) == "table" and sjzData.character or nil
    if type(character) == "table" and character.account == account and character.id then
        ledger.characters[character.id] = character
        ledger.activeCharacters[account] = character.id
    end
    ledger.pendingNewLife[account] = true
    audit("character-death", player, tostring(character and character.id or "unknown"))
end

Events.OnClientCommand.Add(onClientCommand)
Events.AddXP.Add(onAddXP)
Events.OnTick.Add(processPendingXPChecks)
Events.EveryOneMinute.Add(cleanupTokens)
Events.OnServerStarted.Add(onServerStarted)
Events.OnCreatePlayer.Add(onCreatePlayer)
Events.OnPlayerDeath.Add(onPlayerDeath)

return Server
