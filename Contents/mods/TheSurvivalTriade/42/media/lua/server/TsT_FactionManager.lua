-- ============================================================
-- TsT_FactionManager.lua - Reform progression manager (server)
-- Mod: The Survival Triade | Build 42
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.ProgressionManager = {}

local PLAYER_STORE = "TsT_PlayerState"
local RANKING_STORE = "TsT_PathRankings"
local RECENT_HISTORY_LIMIT = 8
local SESSION_STATE = {}

local function cloneTable(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do
        copy[cloneTable(k)] = cloneTable(v)
    end
    return copy
end

local function addEventHandler(eventName, handler)
    local event = Events and Events[eventName] or nil
    if event and event.Add then
        event.Add(handler)
        return true
    end
    print("[TsT] AVISO: Events." .. eventName .. " indisponivel neste ambiente.")
    return false
end

local function getTriadeSandboxValue(key, legacyKey)
    local sb = SandboxVars
    if not sb then return nil end
    local modSb = sb.TheSurvivalTriade
    if modSb and modSb[key] ~= nil then return modSb[key] end
    return sb[legacyKey]
end

local function canAdminBypassMissionObjectives(player)
    if getTriadeSandboxValue("AdminBypassMissionObjectives", "TsT_AdminBypassMissionObjectives") ~= true then
        return false
    end
    local access = player and player.getAccessLevel and player:getAccessLevel() or ""
    access = string.lower(tostring(access or ""))
    return access == "admin" or access == "moderator"
end

local function getPlayerIdentity(player)
    local username = tostring(player:getUsername() or "")
    local usernameLower = string.lower(username)
    local steamId = nil
    local okSteam, rawSteamId = pcall(function() return player:getSteamID() end)
    if okSteam and rawSteamId and tonumber(rawSteamId) and tonumber(rawSteamId) ~= 0 then
        steamId = tostring(rawSteamId)
        -- RZ_AccountLookup (Storm, servidor): a mesma chave de hoje, ou o SteamID exato quando essa chave ja pertence a outro SteamID (getSteamID() perde digitos no Lua).
        if RZ_SteamIdForKey then
            local okKey, part = pcall(RZ_SteamIdForKey, player)
            if okKey and part then steamId = tostring(part) end
        end
    end
    return { username = username, usernameLower = usernameLower, steamId = steamId }
end

local function getPlayerStoreKeys(player)
    local identity = getPlayerIdentity(player)
    local keys = {}
    local seen = {}
    local function addKey(key)
        if key and key ~= "" and not seen[key] then
            seen[key] = true
            table.insert(keys, key)
        end
    end
    if identity.steamId then addKey("steam:" .. identity.steamId) end
    if not identity.steamId and identity.usernameLower ~= "" then addKey("user:" .. identity.usernameLower) end
    return keys, identity
end

local function getPrimaryStoreKey(player)
    local keys, identity = getPlayerStoreKeys(player)
    return keys[1], identity
end

local function getLegacyUserKey(identity)
    if identity and identity.usernameLower and identity.usernameLower ~= "" then
        return "user:" .. identity.usernameLower
    end
    return nil
end

local function isValidSnapshot(snapshot)
    return type(snapshot) == "table" and snapshot.schema == TsT.SCHEMA_ID
end

local function snapshotSteamMatches(snapshot, steamId)
    return steamId and snapshot and snapshot.steamId and tostring(snapshot.steamId) == steamId
end

local function cachePlayerData(player, data)
    local md = player:getModData()
    md.TsT = TsT.ensureReformData(cloneTable(data))
end

local findSnapshot

-- One-time bridge for saves created before mission kill progress moved from
-- a player:getZombieKills() delta (startKills) to a server-incremented
-- counter (killsRealizados, see TsT_MissionManager.lua). Runs whenever a
-- legacy snapshot is loaded from disk; converts the old field to the new one
-- using the most accurate reading available (the live delta right now) and
-- clears startKills so it never re-triggers. Without this, upgrading on an
-- existing save would reset in-progress kill counts on any active mission.
local function migrateLegacyKillProgress(player, data)
    for _, held in ipairs(TsT.getActiveMissionList(data)) do
        local mData = held.missionData
        if mData and mData.startKills ~= nil then
            local ok, gk = pcall(function() return player:getZombieKills() end)
            mData.killsRealizados = math.max(0, ((ok and gk) or 0) - (tonumber(mData.startKills) or 0))
            mData.startKills = nil
        end
    end
    -- Scans every specialization: a daily can be held on any of them now.
    local _, pathData = TsT.getActiveDailyContext(data)
    local dData = pathData and pathData.activeDailyMissionData
    if dData and dData.startKills ~= nil then
        local ok, gk = pcall(function() return player:getZombieKills() end)
        dData.killsRealizados = math.max(0, ((ok and gk) or 0) - (tonumber(dData.startKills) or 0))
        dData.startKills = nil
    end
end

local function ensurePlayerData(player)
    local primaryKey = getPrimaryStoreKey(player)
    if primaryKey and SESSION_STATE[primaryKey] then
        return SESSION_STATE[primaryKey]
    end

    local store = ModData.getOrCreate(PLAYER_STORE)
    local saved = findSnapshot and findSnapshot(store, player) or nil
    local data = saved and TsT.ensureReformData(cloneTable(saved)) or TsT.createDefaultData()
    migrateLegacyKillProgress(player, data)

    if primaryKey then SESSION_STATE[primaryKey] = data end
    cachePlayerData(player, data)
    return data
end

function TsT.ProgressionManager.ensurePlayerData(player)
    return ensurePlayerData(player)
end

local function buildSnapshot(player, data)
    local _, identity = getPlayerStoreKeys(player)
    local snapshot = cloneTable(data)
    snapshot.username = identity.username
    snapshot.usernameLower = identity.usernameLower
    snapshot.steamId = identity.steamId
    return snapshot
end

local function writeSnapshot(store, player, snapshot)
    local keys = getPlayerStoreKeys(player)
    for _, key in ipairs(keys) do
        store[key] = cloneTable(snapshot)
    end
end

findSnapshot = function(store, player)
    local keys, identity = getPlayerStoreKeys(player)
    for _, key in ipairs(keys) do
        local saved = store[key]
        if isValidSnapshot(saved) then
            return saved, key
        end
    end

    if identity.steamId then
        for key, saved in pairs(store) do
            if isValidSnapshot(saved) and snapshotSteamMatches(saved, identity.steamId) then
                return saved, key
            end
        end

        local legacyKey = getLegacyUserKey(identity)
        local legacy = legacyKey and store[legacyKey] or nil
        if isValidSnapshot(legacy)
            and (not legacy.steamId or tostring(legacy.steamId) == "" or snapshotSteamMatches(legacy, identity.steamId)) then
            print("[TsT] Migrando progresso legado seguro de " .. tostring(legacyKey) .. " para steam:" .. tostring(identity.steamId))
            return legacy, legacyKey
        end

        return nil, nil
    end

    for key, saved in pairs(store) do
        if isValidSnapshot(saved) then
            local sameUser = saved.usernameLower and saved.usernameLower == identity.usernameLower
            if sameUser then
                return saved, key
            end
        end
    end
    return nil, nil
end

-- Ranking keys are now "<identityKey>|<pathId>": every player holds ONE entry
-- per specialization instead of a single entry for whichever path they had
-- locked. That is what makes both the per-specialization rankings and the
-- general (total fame) ranking possible.
local function buildRankingKey(identityKey, pathId)
    return tostring(identityKey) .. "|" .. tostring(pathId)
end

local function rankingEntryIdentityKey(entry, storeKey)
    if entry.steamId and tostring(entry.steamId) ~= "" then return "steam:" .. tostring(entry.steamId) end
    if entry.usernameLower and tostring(entry.usernameLower) ~= "" then return "user:" .. tostring(entry.usernameLower) end
    return tostring(storeKey)
end

local function writeRankingEntriesForIdentity(rankings, identity, identityKey, advancedProgress)
    -- Drop every entry belonging to this identity first, including the
    -- pre-reform single-entry format, so stale rows can never double-count in
    -- the general ranking or linger on a specialization.
    local removeKeys = {}
    for key, entry in pairs(rankings) do
        if type(entry) == "table" and entry.schema == TsT.SCHEMA_ID then
            local sameSteam = identity.steamId and entry.steamId and tostring(entry.steamId) == identity.steamId
            -- Username matches too even when a steamId is present: a save
            -- migrated from a non-Steam server can still carry rows written
            -- under the old "user:<name>" identity for this same person.
            local sameUser = identity.usernameLower and tostring(identity.usernameLower) ~= ""
                and entry.usernameLower == identity.usernameLower
            if sameSteam or sameUser or key == identityKey or key == identity.username then
                table.insert(removeKeys, key)
            end
        end
    end
    for _, key in ipairs(removeKeys) do rankings[key] = nil end

    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        local pathData = advancedProgress and advancedProgress[pathId] or nil
        rankings[buildRankingKey(identityKey, pathId)] = {
            schema = TsT.SCHEMA_ID,
            username = identity.username,
            usernameLower = identity.usernameLower,
            steamId = identity.steamId,
            pathId = pathId,
            fame = tonumber(pathData and pathData.fame) or 0,
        }
    end
end

local function updateRankingSnapshot(player)
    local data = ensurePlayerData(player)
    if data.stage ~= "advanced" then return end

    local identityKey, identity = getPrimaryStoreKey(player)
    if not identityKey then return end
    local rankings = ModData.getOrCreate(RANKING_STORE)
    writeRankingEntriesForIdentity(rankings, identity, identityKey, data.advancedProgress)
end

-- Fame each mission pays: index[pathId][missionId]. Never kept between ticks,
-- because admins edit missions and rewards while the server runs.
local function buildMissionFameIndex()
    local index = {}
    for _, mission in ipairs(TsT.Missions or {}) do
        if mission.pathId and TsT.isAdvancedPath(mission.pathId) then
            local fameById = index[mission.pathId]
            if not fameById then
                fameById = {}
                index[mission.pathId] = fameById
            end
            fameById[mission.id] = (fameById[mission.id] or 0) + (tonumber(mission.rewards and mission.rewards.fame) or 0)
        end
    end
    return index
end

-- fameIndex (optional): the result of buildMissionFameIndex() for this tick.
local function reconcileCompletedMissionFame(data, fameIndex)
    if type(data) ~= "table" or type(data.advancedProgress) ~= "table" then return false end
    local earnedByPath = {}
    for pathId, fameById in pairs(fameIndex or buildMissionFameIndex()) do
        local pathData = data.advancedProgress[pathId]
        for missionId, done in pairs(pathData and pathData.completedMissions or {}) do
            if done == true and fameById[missionId] then
                earnedByPath[pathId] = (earnedByPath[pathId] or 0) + fameById[missionId]
            end
        end
    end

    local changed = false
    for pathId, earnedFame in pairs(earnedByPath) do
        local pathData = data.advancedProgress[pathId]
        if pathData and (tonumber(pathData.fame) or 0) < earnedFame then
            pathData.fame = earnedFame
            changed = true
        end
    end
    return changed
end

function TsT.ProgressionManager.savePlayerData(player, allowRegression)
    local store = ModData.getOrCreate(PLAYER_STORE)
    local primaryKey = getPrimaryStoreKey(player)
    local data = ensurePlayerData(player)
    reconcileCompletedMissionFame(data)
    if primaryKey then SESSION_STATE[primaryKey] = data end
    writeSnapshot(store, player, buildSnapshot(player, data))
    cachePlayerData(player, data)
    updateRankingSnapshot(player)
end

-- True when both values hold exactly the same content.
local function sameContent(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do
        if not sameContent(v, b[k]) then return false end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end

-- Written by buildSnapshot on top of the player's data.
local IDENTITY_FIELDS = { username = true, usernameLower = true, steamId = true }

local function storeIsCurrent(saved, data, identity)
    if type(saved) ~= "table" then return false end
    for field in pairs(IDENTITY_FIELDS) do
        if saved[field] ~= identity[field] then return false end
    end
    for k, v in pairs(data) do
        if not IDENTITY_FIELDS[k] and not sameContent(v, saved[k]) then return false end
    end
    for k in pairs(saved) do
        if not IDENTITY_FIELDS[k] and data[k] == nil then return false end
    end
    return true
end

local function rankingIsCurrent(identityKey, identity, data)
    if data.stage ~= "advanced" then return true end
    local rankings = ModData.getOrCreate(RANKING_STORE)
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        local entry = rankings[buildRankingKey(identityKey, pathId)]
        local pathData = data.advancedProgress and data.advancedProgress[pathId] or nil
        if type(entry) ~= "table" or entry.schema ~= TsT.SCHEMA_ID or entry.pathId ~= pathId
            or entry.username ~= identity.username or entry.usernameLower ~= identity.usernameLower
            or entry.steamId ~= identity.steamId
            or entry.fame ~= (tonumber(pathData and pathData.fame) or 0) then
            return false
        end
    end
    return true
end

-- savePlayerData for the periodic backup: writes only the players whose data
-- differs from what is already stored. A save copies the whole progress several
-- times and walks the full ranking, and the backup runs every game minute for
-- every online player, almost always with nothing new. The stored copies
-- themselves are compared, so no caller has to remember to flag a change.
function TsT.ProgressionManager.saveChangedPlayers(players)
    local store = ModData.getOrCreate(PLAYER_STORE)
    local fameIndex = buildMissionFameIndex()
    for _, player in ipairs(players) do
        local data = ensurePlayerData(player)
        reconcileCompletedMissionFame(data, fameIndex)
        local primaryKey, identity = getPrimaryStoreKey(player)
        local current = primaryKey
            and storeIsCurrent(store[primaryKey], data, identity)
            and sameContent(data, player:getModData().TsT)
            and rankingIsCurrent(primaryKey, identity, data)
        if not current then TsT.ProgressionManager.savePlayerData(player) end
    end
end

local function restoreFromStore(player)
    local store = ModData.getOrCreate(PLAYER_STORE)
    local saved = findSnapshot(store, player)
    local primaryKey = getPrimaryStoreKey(player)
    local data = saved and TsT.ensureReformData(cloneTable(saved)) or TsT.createDefaultData()
    migrateLegacyKillProgress(player, data)
    if primaryKey then SESSION_STATE[primaryKey] = data end
    cachePlayerData(player, data)
    TsT.ProgressionManager.savePlayerData(player, true)
    return saved ~= nil
end

local function snapshotPayload(player, data)
    return {
        schema = data.schema,
        stage = data.stage,
        currentPath = data.currentPath,
        welcomeSeen = data.welcomeSeen == true,
        survivorProgress = cloneTable(data.survivorProgress or {}),
        advancedProgress = cloneTable(data.advancedProgress or {}),
        money = TsT.getMoney(data),
        activeMissions = cloneTable(data.activeMissions or {}),
        eventContrib = cloneTable(data.eventContrib or {}),
        pendingEventRewards = cloneTable(data.pendingEventRewards or {}),
        lastDailyCompletionTime = data.lastDailyCompletionTime,
        monitorPosition = cloneTable(data.monitorPosition),
        monitorCompact = data.monitorCompact == true,
        iconPosition = cloneTable(data.iconPosition),
        recentHistory = cloneTable(data.recentHistory or {}),
        adminBypassMissionObjectives = canAdminBypassMissionObjectives(player),
    }
end

function TsT.ProgressionManager.addRecentHistoryEntry(player, entry, forceSave)
    if not player or type(entry) ~= "table" then return false end
    local data = ensurePlayerData(player)
    data.recentHistory = data.recentHistory or {}
    table.insert(data.recentHistory, 1, {
        kind = entry.kind or "misc",
        title = entry.title or "?",
        pathId = entry.pathId,
        timestamp = tonumber(entry.timestamp) or TsT.getTimestamp(),
        rewardText = entry.rewardText,
    })
    while #data.recentHistory > RECENT_HISTORY_LIMIT do
        table.remove(data.recentHistory)
    end
    TsT.ProgressionManager.savePlayerData(player, forceSave == true)
    return true
end

function TsT.ProgressionManager.getPlayerStore()
    return ModData.getOrCreate(PLAYER_STORE)
end

function TsT.ProgressionManager.saveSnapshotForStoreEntry(entry)
    if type(entry) ~= "table" or entry.schema ~= TsT.SCHEMA_ID then return false end
    local store = ModData.getOrCreate(PLAYER_STORE)
    local snapshot = cloneTable(entry)
    if entry.steamId and tostring(entry.steamId) ~= "" then
        store["steam:" .. tostring(entry.steamId)] = cloneTable(snapshot)
        return true
    end
    if entry.usernameLower and tostring(entry.usernameLower) ~= "" then
        store["user:" .. tostring(entry.usernameLower)] = cloneTable(snapshot)
        return true
    end
    return false
end

function TsT.ProgressionManager.sendSync(player, requireOpen)
    local data = ensurePlayerData(player)
    local payload = snapshotPayload(player, data)
    payload.requireOpen = requireOpen == true
    if TsT.AdminOverrides and TsT.AdminOverrides.buildSyncPayload then
        payload.adminCatalog = TsT.AdminOverrides.buildSyncPayload()
    end
    sendServerCommand(player, "TsT", "SyncData", payload)
end

function TsT.ProgressionManager.sync(player)
    restoreFromStore(player)
    TsT.ProgressionManager.savePlayerData(player)
    TsT.ProgressionManager.sendSync(player, false)
end

function TsT.ProgressionManager.markWelcomeSeen(player)
    local data = ensurePlayerData(player)
    data.welcomeSeen = true
    TsT.ProgressionManager.savePlayerData(player)
    sendServerCommand(player, "TsT", "WelcomeSeen", snapshotPayload(player, data))
    return true, "ok"
end

-- Sets the player's FOCUS specialization. Since the reform this is purely a UI
-- preference: it decides which specialization the mission board and shop
-- pre-select. It unlocks nothing (finishing the survivor route already unlocked
-- all five) and, critically, it no longer wipes any progress.
function TsT.ProgressionManager.chooseAdvancedPath(player, pathId)
    pathId = TsT.normalizePathId(pathId)
    if not TsT.isAdvancedPath(pathId) then
        return false, "Caminho avancado invalido: " .. tostring(pathId)
    end

    local data = ensurePlayerData(player)
    if not TsT.isSurvivorRouteComplete(data) then
        return false, "Complete o trajeto de Sobrevivente antes de escolher."
    end

    data.stage = "advanced"
    data.currentPath = pathId
    data.advancedProgress[pathId] = data.advancedProgress[pathId] or TsT.newAdvancedPathState()

    TsT.ProgressionManager.savePlayerData(player)
    sendServerCommand(player, "TsT", "AdvancedPathChosen", snapshotPayload(player, data))
    return true, "ok"
end

-- Switching focus is free and non-destructive now: fame, tampinhas and
-- completed missions of every specialization are preserved, and the active
-- mission keeps running even if it belongs to another specialization.
function TsT.ProgressionManager.changeAdvancedPath(player, pathId)
    pathId = TsT.normalizePathId(pathId)
    if not TsT.isAdvancedPath(pathId) then
        return false, "Caminho avancado invalido: " .. tostring(pathId)
    end

    local data = ensurePlayerData(player)
    if data.stage ~= "advanced" then
        return false, "Complete o trajeto de Sobrevivente antes de escolher."
    end
    if data.currentPath == pathId then
        return false, "Essa especializacao ja e o seu foco."
    end

    data.currentPath = pathId
    data.advancedProgress[pathId] = data.advancedProgress[pathId] or TsT.newAdvancedPathState()

    TsT.ProgressionManager.savePlayerData(player, true)
    sendServerCommand(player, "TsT", "AdvancedPathChanged", snapshotPayload(player, data))
    return true, "ok"
end

-- Admin-only focus override. Same non-destructive semantics as the player
-- action above: nothing is reset, since specializations are no longer
-- exclusive and there is nothing to "swap out of".
function TsT.ProgressionManager.adminChangePlayerPath(player, pathId)
    pathId = TsT.normalizePathId(pathId)
    if not TsT.isAdvancedPath(pathId) then return false, "Caminho invalido." end

    local data = ensurePlayerData(player)
    if data.stage ~= "advanced" then
        return false, "Jogador ainda nao concluiu o trajeto de Sobrevivente."
    end
    if data.currentPath == pathId then
        return false, "Jogador ja esta com esse foco."
    end

    data.currentPath = pathId
    data.advancedProgress[pathId] = data.advancedProgress[pathId] or TsT.newAdvancedPathState()

    TsT.ProgressionManager.savePlayerData(player, true)
    sendServerCommand(player, "TsT", "AdvancedPathChanged", snapshotPayload(player, data))
    return true, "ok"
end

-- Admin-only: edits the single global wallet. mode is "set" (default),
-- "add" or "remove".
function TsT.ProgressionManager.adminSetMoney(player, amount, mode)
    local data = ensurePlayerData(player)
    local current = TsT.getMoney(data)
    local delta = tonumber(amount) or 0
    local newValue
    if mode == "add" then
        newValue = current + delta
    elseif mode == "remove" then
        newValue = current - delta
    else
        newValue = delta
    end
    data.money = math.max(0, math.floor(newValue))
    TsT.ProgressionManager.savePlayerData(player, true)
    return data.money
end

-- Spends from the single global wallet shared by every specialization.
function TsT.ProgressionManager.removeMoney(player, quantidade)
    local data = ensurePlayerData(player)
    quantidade = tonumber(quantidade) or 0
    local current = TsT.getMoney(data)
    if current < quantidade then return false end
    data.money = current - quantidade
    TsT.ProgressionManager.savePlayerData(player)
    return true
end

function TsT.ProgressionManager.jaConcluiu(player, missionId)
    local data = ensurePlayerData(player)
    return TsT.isMissionCompleted(data, missionId)
end

-- One-time (per server boot) rebuild of the ranking store from the player
-- store, which is the authoritative source of every specialization's fame.
-- This retires the pre-reform layout, where each player had a single entry for
-- their locked path; leaving those behind would both hide the other four
-- specializations and skew the general ranking.
local rankingStoreRebuilt = false

local function rebuildRankingStoreFromPlayerStore()
    if rankingStoreRebuilt then return end
    rankingStoreRebuilt = true

    local store = ModData.getOrCreate(PLAYER_STORE)
    local rankings = ModData.getOrCreate(RANKING_STORE)
    for key in pairs(rankings) do rankings[key] = nil end

    -- Pass 1: collapse the store to one authoritative snapshot per human.
    -- Dedupe is by username, not by store key, because a save migrated from a
    -- non-Steam server keeps BOTH a "user:<name>" and a "steam:<id>" snapshot
    -- for the same person; ranking them separately would list them twice and
    -- double-count their fame in the general ranking.
    local best = {}
    for storeKey, snapshot in pairs(store) do
        if isValidSnapshot(snapshot) and snapshot.stage == "advanced" then
            local dedupeKey = snapshot.usernameLower
                and tostring(snapshot.usernameLower) ~= "" and tostring(snapshot.usernameLower)
                or tostring(storeKey)
            local hasSteam = snapshot.steamId and tostring(snapshot.steamId) ~= ""
            local current = best[dedupeKey]
            -- Steam-keyed snapshots win, matching findSnapshot's precedence.
            if not current or (hasSteam and not current.hasSteam) then
                best[dedupeKey] = { snapshot = snapshot, storeKey = storeKey, hasSteam = hasSteam }
            end
        end
    end

    -- Pass 2: write the five per-specialization rows for each human.
    local count = 0
    for _, chosen in pairs(best) do
        local snapshot = chosen.snapshot
        writeRankingEntriesForIdentity(rankings, {
            username = snapshot.username or snapshot.usernameLower or tostring(chosen.storeKey),
            usernameLower = snapshot.usernameLower,
            steamId = snapshot.steamId,
        }, rankingEntryIdentityKey(snapshot, chosen.storeKey), snapshot.advancedProgress)
        count = count + 1
    end
    print("[TsT] Ranking reconstruido por especializacao: " .. tostring(count) .. " jogador(es).")
end

local function collectRankingEntries(filterPathId)
    rebuildRankingStoreFromPlayerStore()
    local rankings = ModData.getOrCreate(RANKING_STORE)
    local byIdentity = {}
    for key, entry in pairs(rankings) do
        if type(entry) == "table" and entry.schema == TsT.SCHEMA_ID
            and (filterPathId == nil or entry.pathId == filterPathId) then
            local identityKey = rankingEntryIdentityKey(entry, key)
            local fame = tonumber(entry.fame) or 0
            local current = byIdentity[identityKey]
            if not current then
                byIdentity[identityKey] = {
                    username = entry.username or entry.usernameLower or tostring(key),
                    fame = fame,
                }
            elseif filterPathId == nil then
                -- General ranking: sum the player's fame across every
                -- specialization instead of picking one of them.
                current.fame = (current.fame or 0) + fame
            elseif fame > (current.fame or 0) then
                current.fame = fame
            end
        end
    end

    local result = {}
    for _, entry in pairs(byIdentity) do table.insert(result, entry) end
    table.sort(result, function(a, b)
        if (a.fame or 0) == (b.fame or 0) then
            return tostring(a.username) < tostring(b.username)
        end
        return (a.fame or 0) > (b.fame or 0)
    end)
    return result
end

function TsT.ProgressionManager.getRanking(pathId)
    pathId = TsT.normalizePathId(pathId)
    if not TsT.isAdvancedPath(pathId) then return {} end
    return collectRankingEntries(pathId)
end

-- Ranking by total fame earned across all five specializations.
function TsT.ProgressionManager.getRankingGeral()
    return collectRankingEntries(nil)
end

local function onPlayerConnect(player)
    if not player then return end
    -- Runs only once per server boot; retires any pre-reform ranking layout
    -- before the first ranking request can read it.
    rebuildRankingStoreFromPlayerStore()
    restoreFromStore(player)
    ensurePlayerData(player)
    TsT.ProgressionManager.savePlayerData(player)
end

addEventHandler("OnPlayerConnect", onPlayerConnect)

print("[TsT] TsT_FactionManager.lua reform carregado.")
