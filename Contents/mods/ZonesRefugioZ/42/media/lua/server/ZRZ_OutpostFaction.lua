if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._outpostFactionLoaded then return end
ZRZ._outpostFactionLoaded = true

local function safeCall(obj, methodName)
    if not obj or not methodName or not obj[methodName] then return nil end
    local ok, value = pcall(obj[methodName], obj)
    if ok then return value end
    return nil
end

-- Batch cache.  A server maintenance pass (the outpost minute tick, the
-- ownership poll) asks about the same factions dozens of times: every owned
-- outpost, every bid, every online player and every remembered faction record
-- resolves through the native list, and each answer walked that whole list
-- calling Java getters.  The native faction list cannot change while one Lua
-- pass runs (faction packets are handled between ticks), so inside a batch the
-- list, each faction's aliases/ids/members and each player's faction object are
-- read once.  Outside a batch nothing is cached and every call reads the
-- engine, exactly as before.
local batch = nil

local NIL = {}

local function batchSlot(faction)
    local slot = batch.byFaction[faction]
    if not slot then
        slot = {}
        batch.byFaction[faction] = slot
    end
    return slot
end

-- Memoizes a single-value getter of a faction object for the current batch.
local function cachedFactionValue(faction, field, compute)
    if not batch or not faction then return compute(faction) end
    local slot = batchSlot(faction)
    local value = slot[field]
    if value == nil then
        value = compute(faction)
        slot[field] = value == nil and NIL or value
        return value
    end
    if value == NIL then return nil end
    return value
end

local function readPlayerFaction(player)
    local ok, faction = pcall(function()
        return Faction and Faction.getPlayerFaction and Faction.getPlayerFaction(player)
    end)
    if ok then return faction end
    return nil
end

local function factionObjectFromPlayer(player)
    if not batch or not player then return readPlayerFaction(player) end
    local faction = batch.byPlayer[player]
    if faction == nil then
        faction = readPlayerFaction(player)
        batch.byPlayer[player] = faction == nil and NIL or faction
        return faction
    end
    if faction == NIL then return nil end
    return faction
end

local function readNativeFactionId(faction)
    if not faction then return nil end
    local id = safeCall(faction, "getID")
    if id ~= nil and tostring(id) ~= "" then
        return "native:id:" .. ZRZ.trim(id, 96)
    end

    id = safeCall(faction, "getId")
    if id ~= nil and tostring(id) ~= "" then
        return "native:id:" .. ZRZ.trim(id, 96)
    end

    id = safeCall(faction, "getUniqueID")
    if id ~= nil and tostring(id) ~= "" then
        return "native:uid:" .. ZRZ.trim(id, 96)
    end

    id = safeCall(faction, "getUniqueId")
    if id ~= nil and tostring(id) ~= "" then
        return "native:uid:" .. ZRZ.trim(id, 96)
    end

    id = safeCall(faction, "getUUID")
    if id ~= nil and tostring(id) ~= "" then
        return "native:uuid:" .. ZRZ.trim(id, 96)
    end

    id = safeCall(faction, "getUuid")
    if id ~= nil and tostring(id) ~= "" then
        return "native:uuid:" .. ZRZ.trim(id, 96)
    end

    id = safeCall(faction, "getFactionId")
    if id ~= nil and tostring(id) ~= "" then
        return "native:faction:" .. ZRZ.trim(id, 96)
    end

    return nil
end

local function nativeFactionIdFromObject(faction)
    return cachedFactionValue(faction, "nativeId", readNativeFactionId)
end

local function readFactionTag(faction)
    local id = safeCall(faction, "getTag")
    if id and tostring(id) ~= "" then
        return ZRZ.trim(id, 64)
    end
    return nil
end

local function factionTagFromObject(faction)
    return cachedFactionValue(faction, "tag", readFactionTag)
end

local function readFactionName(faction)
    local name = safeCall(faction, "getName")
    if name and tostring(name) ~= "" then
        return ZRZ.trim(name, 64)
    end
    return nil
end

local function factionNameFromObject(faction)
    return cachedFactionValue(faction, "name", readFactionName)
end

local function readFactionOwnerName(faction)
    local owner = safeCall(faction, "getOwner")
    if owner and tostring(owner) ~= "" then
        return ZRZ.trim(owner, 64)
    end
    owner = safeCall(faction, "getOwnerUsername")
    if owner and tostring(owner) ~= "" then
        return ZRZ.trim(owner, 64)
    end
    return nil
end

local function factionOwnerNameFromObject(faction)
    return cachedFactionValue(faction, "owner", readFactionOwnerName)
end

local function readAllFactions()
    local ok, list = pcall(function()
        if Faction and Faction.getFactions then return Faction.getFactions() end
        return nil
    end)
    if not ok or not list then return {} end

    local result = {}
    local size = nil
    if list.size then
        local okSize, value = pcall(list.size, list)
        if okSize then size = value end
    end

    if size then
        for index = 0, size - 1 do
            result[#result + 1] = list:get(index)
        end
        return result
    end

    for _, faction in pairs(list) do
        result[#result + 1] = faction
    end

    return result
end

-- Callers only iterate the result, so inside a batch the same table is shared.
local function listAllFactions()
    if not batch then return readAllFactions() end
    if not batch.factions then batch.factions = readAllFactions() end
    return batch.factions
end

-- The native faction list is deserialized together with the map metagrid, which
-- the engine only reads after GlobalModData.init() has already fired
-- OnInitGlobalModData.  Every lookup made before that point reports each
-- faction as non-existent, so callers that delete persisted data must ask
-- whether the list can be trusted yet instead of assuming an empty list means
-- "no factions exist".
local factionListSeen = false

local function factionListReady()
    if factionListSeen then return true end
    if #listAllFactions() > 0 then
        factionListSeen = true
    end
    return factionListSeen
end

local function getRuntimeRegistry()
    local server = ZRZ.Outposts and ZRZ.Outposts.Server or nil
    local currentState = server and server.getState and server.getState() or nil
    if not currentState then return nil end
    currentState.factionRuntime = currentState.factionRuntime or {}
    currentState.factionRuntime.records = currentState.factionRuntime.records or {}
    currentState.factionRuntime.aliasToStableId = currentState.factionRuntime.aliasToStableId or {}
    currentState.factionRuntime.nextStableId = math.floor(ZRZ.clamp(currentState.factionRuntime.nextStableId, 1, 2147483647, 1))
    return currentState.factionRuntime
end

local function persistRegistry()
    local server = ZRZ.Outposts and ZRZ.Outposts.Server or nil
    if server and server.persist then
        server.persist()
    end
end

local function aliasKey(prefix, value)
    local normalized = ZRZ.trim(value, 96)
    if normalized == "" then return nil end
    return tostring(prefix) .. ":" .. string.lower(normalized)
end

local function readFactionAliases(faction)
    local aliases = {}
    local tag = factionTagFromObject(faction)
    local name = factionNameFromObject(faction)
    local founder = factionOwnerNameFromObject(faction)

    local tagKey = aliasKey("tag", tag)
    if tagKey then aliases[tagKey] = true end

    local nameKey = aliasKey("name", name)
    if nameKey then aliases[nameKey] = true end

    local founderKey = aliasKey("founder", founder)
    if founderKey then aliases[founderKey] = true end

    return aliases, tag, name, founder
end

-- The alias table is only read by its callers, never changed, so it is safe to
-- hand the same one out for the whole batch.
local function collectFactionAliases(faction)
    if not batch or not faction then return readFactionAliases(faction) end
    local slot = batchSlot(faction)
    if not slot.aliases then
        local aliases, tag, name, founder = readFactionAliases(faction)
        slot.aliases = { aliases, tag, name, founder }
    end
    local a = slot.aliases
    return a[1], a[2], a[3], a[4]
end

local function applyAliases(registry, stableId, aliases)
    local changed = false
    for key in pairs(aliases or {}) do
        if registry.aliasToStableId[key] ~= stableId then
            registry.aliasToStableId[key] = stableId
            changed = true
        end
    end
    return changed
end

local function registerStableFaction(faction, preferredStableId)
    local registry = getRuntimeRegistry()
    if not registry or not faction then return nil end

    local aliases, tag, name, founder = collectFactionAliases(faction)
    local stableId = nil
    for key in pairs(aliases) do
        stableId = registry.aliasToStableId[key]
        if stableId then break end
    end

    if not stableId and preferredStableId and preferredStableId ~= "" then
        stableId = preferredStableId
    end

    if not stableId then
        stableId = "stable:" .. tostring(registry.nextStableId)
        registry.nextStableId = registry.nextStableId + 1
    end

    local record = registry.records[stableId] or {
        stableId = stableId,
        aliases = {},
    }
    local recordChanged = registry.records[stableId] == nil
    record.currentTag = tag
    record.currentName = name
    record.founder = founder
    record.lastSeenAt = getTimestampMs and getTimestampMs() or 0
    for key in pairs(aliases) do
        if record.aliases[key] ~= true then
            record.aliases[key] = true
            recordChanged = true
        end
    end
    registry.records[stableId] = record

    local aliasChanged = applyAliases(registry, stableId, aliases)
    if aliasChanged or recordChanged or not record.registeredAt then
        record.registeredAt = record.registeredAt or record.lastSeenAt
        persistRegistry()
    end

    return stableId
end

local function resolveNativeFactionById(factionId)
    for _, faction in ipairs(listAllFactions()) do
        if nativeFactionIdFromObject(faction) == factionId then
            return faction
        end
    end
    return nil
end

local function resolveStableFactionById(factionId)
    local registry = getRuntimeRegistry()
    local record = registry and registry.records and registry.records[factionId] or nil
    if not record then return nil end

    for _, faction in ipairs(listAllFactions()) do
        local aliases = collectFactionAliases(faction)
        for alias in pairs(aliases) do
            if record.aliases and record.aliases[alias] then
                registerStableFaction(faction)
                return faction
            end
        end
    end

    if record.founder and record.founder ~= "" then
        local found = nil
        local matchCount = 0
        for _, faction in ipairs(listAllFactions()) do
            if tostring(factionOwnerNameFromObject(faction) or "") == tostring(record.founder) then
                found = faction
                matchCount = matchCount + 1
                if matchCount > 1 then break end
            end
        end
        if matchCount == 1 and found then
            registerStableFaction(found, factionId)
            return found
        end
    end

    return nil
end

local function factionIdFromObject(faction)
    local nativeId = nativeFactionIdFromObject(faction)
    if nativeId then return nativeId end
    return registerStableFaction(faction)
end

local function resolveFactionById(factionId)
    if not factionId or factionId == "" then return nil end
    if string.sub(tostring(factionId), 1, 7) == "native:" then
        return resolveNativeFactionById(factionId)
    end
    return resolveStableFactionById(factionId)
end

local function readFactionMemberNames(faction)
    local out = {}
    local seen = {}
    if not faction then return out end

    local function addName(name)
        name = ZRZ.trim(name, 64)
        if name ~= "" and not seen[string.lower(name)] then
            seen[string.lower(name)] = true
            out[#out + 1] = name
        end
    end

    addName(factionOwnerNameFromObject(faction))

    local okMembers, members = pcall(function()
        if faction.getPlayers then return faction:getPlayers() end
        return nil
    end)
    if okMembers and members then
        if type(members) == "table" then
            for _, value in ipairs(members) do
                addName(value)
            end
        elseif members.size and members.get then
            for index = 0, members:size() - 1 do
                addName(members:get(index))
            end
        end
    end

    table.sort(out, function(a, b)
        return string.lower(a) < string.lower(b)
    end)
    return out
end

-- Callers may keep or change the list they get, so each one gets its own copy.
local function collectFactionMemberNames(faction)
    if not batch or not faction then return readFactionMemberNames(faction) end
    local slot = batchSlot(faction)
    if not slot.members then slot.members = readFactionMemberNames(faction) end
    local copy = {}
    for i = 1, #slot.members do copy[i] = slot.members[i] end
    return copy
end

ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.Faction = ZRZ.Outposts.Faction or {}

-- Opens a batch (nested calls are counted).  Always pair with endBatch(), even
-- when the work errors: ZRZ.Outposts.Faction.withBatch() does that for you.
ZRZ.Outposts.Faction.beginBatch = function()
    if batch then
        batch.depth = batch.depth + 1
    else
        batch = { depth = 1, byFaction = {}, byPlayer = {}, factions = nil }
    end
end

ZRZ.Outposts.Faction.endBatch = function()
    if not batch then return end
    batch.depth = batch.depth - 1
    if batch.depth <= 0 then batch = nil end
end

-- Runs fn(...) inside a batch and closes it even when fn raises; the error is
-- raised again afterwards with its original message.
ZRZ.Outposts.Faction.withBatch = function(fn, ...)
    ZRZ.Outposts.Faction.beginBatch()
    local ok, err = pcall(fn, ...)
    ZRZ.Outposts.Faction.endBatch()
    if not ok then error(err, 0) end
end

ZRZ.Outposts.Faction.inBatch = function()
    return batch ~= nil
end

ZRZ.Outposts.Faction.resolvePlayerFaction = function(player)
    local faction = factionObjectFromPlayer(player)
    if not faction then return nil end
    local factionId = factionIdFromObject(faction)
    if not factionId then return nil end
    return {
        id = factionId,
        name = factionNameFromObject(faction) or factionId,
        founder = factionOwnerNameFromObject(faction),
        object = faction,
    }
end

ZRZ.Outposts.Faction.canQuery = function()
    return factionListReady()
end

ZRZ.Outposts.Faction.exists = function(factionId)
    return resolveFactionById(factionId) ~= nil
end

ZRZ.Outposts.Faction.resolveById = function(factionId)
    local faction = resolveFactionById(factionId)
    if not faction then return nil end
    return {
        id = factionIdFromObject(faction),
        name = factionNameFromObject(faction) or factionId,
        founder = factionOwnerNameFromObject(faction),
        members = collectFactionMemberNames(faction),
        object = faction,
    }
end

ZRZ.Outposts.Faction.isFounder = function(player, factionInfo)
    if not player or not factionInfo then return false end
    if factionInfo.founder and factionInfo.founder ~= "" then
        local username = ZRZ.Server and ZRZ.Server.usernameOf and ZRZ.Server.usernameOf(player) or ""
        -- The native faction API preserves the original username casing while
        -- multiplayer identity can arrive with a different casing.  Founder
        -- checks must use the same case-insensitive identity semantics as the
        -- member and treasurer checks.
        return string.lower(ZRZ.trim(username, 64)) == string.lower(ZRZ.trim(factionInfo.founder, 64))
    end
    return false
end

-- Enumerates every faction the engine currently knows about.  Resolving each
-- one also refreshes its alias registry, which is what keeps a renamed faction
-- attached to the ruby balance it earned under the old name.
ZRZ.Outposts.Faction.listAll = function()
    local out = {}
    for _, faction in ipairs(listAllFactions()) do
        local factionId = factionIdFromObject(faction)
        if factionId then
            out[#out + 1] = {
                id = factionId,
                name = factionNameFromObject(faction) or factionId,
                tag = factionTagFromObject(faction),
                founder = factionOwnerNameFromObject(faction),
                members = collectFactionMemberNames(faction),
            }
        end
    end
    return out
end

ZRZ.Outposts.Faction.getMemberUsernames = function(factionId)
    local faction = resolveFactionById(factionId)
    return collectFactionMemberNames(faction)
end
