if isClient() and not isServer() then return end

require "TimedActions/ISTakeFuel"
require "Vehicles/TimedActions/ISRefuelFromGasPump"
pcall(require, "SurvivorShopFuelEconomyShared")
require "ZRZ_OutpostServerHelpers"
require "ZRZ_OutpostFactionAdmin"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostServerLoaded then return end
ZRZ._outpostServerLoaded = true

local H = ZRZ.Outposts.ServerHelpers

local state = nil
local ready = false
local loadingState = false
local softDirty = false
local lastSoftPersistMs = 0
local SOFT_PERSIST_INTERVAL_MS = 60000
local fuelPurchaseSessions = {}
local fuelSessionRetryAt = {}
local FUEL_SESSION_SETTLE_DELAY_MS = 10 * 60 * 1000
local FUEL_SESSION_START_DELAY_MS = 45 * 1000
local FUEL_SESSION_RETRY_INTERVAL_MS = 60 * 1000
local FUEL_SESSION_HARD_RETENTION_MS = 30 * 24 * 60 * 60 * 1000
-- Join sync can be requested twice on the first client tick and retried while
-- the server is busy.  Cache the shared portion and debounce per player.
local snapshotCache = { key = nil, createdAt = 0, payload = nil }
local SNAPSHOT_CACHE_MS = 3000
local detailSubscriptions = {}
local detailLastSentSignatures = {}
local publicSummarySignatures = {}
local playerLocalContexts = {}
local mapRevision = 0
local mapSnapshotCache = { key = nil, payload = nil }
local lastFactionOwnershipPollAt = 0
local DETAIL_SUBSCRIPTION_MS = 120000
local FACTION_OWNERSHIP_POLL_MS = 5000
local recalcInventory
local getTypeProfileForDefinition
local getLootProfileForDefinition
local getShopProfileForDefinition
local cycleHoursFor

local function removeFuelSessionRecord(sessionKey)
    fuelPurchaseSessions[sessionKey] = nil
    fuelSessionRetryAt[sessionKey] = nil
end
local syncLootCycleClock
-- refundContestBids() and loseOutpost() are compiled above the definitions of
-- these two, so without a forward declaration their calls resolved to globals
-- and every bid refund / contest handover raised "attempt to call a nil value",
-- silently swallowing the ruby that was staked on the bid.
local awardFactionRuby
local broadcastFactionUpdate
local runtimeShopState
local materializeOutpostProfiles

local function appendAudit(action, player, outpostId, detail)
    local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
    if opts.enableAudit ~= true then
        return
    end
    local normalizedAction = tostring(action or "")
    local debugAction = string.find(normalizedAction, "debug", 1, true) ~= nil
    if debugAction and opts.enableDebugAudit ~= true then
        return
    end
    state.audit = state.audit or {}
    state.audit[#state.audit + 1] = {
        at = getTimestampMs and getTimestampMs() or 0,
        action = ZRZ.trim(normalizedAction, 40),
        actor = H.usernameOf(player),
        outpostId = outpostId,
        detail = ZRZ.trim(detail, 160),
    }
    while #state.audit > 100 do table.remove(state.audit, 1) end
end

local function referencedFactionIds()
    local referenced = {}
    for _, runtime in pairs(state and state.outposts or {}) do
        if runtime and runtime.status == "owned" and runtime.ownerFactionId then
            referenced[tostring(runtime.ownerFactionId)] = true
        end
        if runtime and type(runtime.contest) == "table" and type(runtime.contest.bids) == "table" then
            for _, bid in ipairs(runtime.contest.bids) do
                if type(bid) == "table" then
                    local factionId = ZRZ.trim(bid.factionId, 96)
                    if factionId ~= "" then
                        referenced[factionId] = true
                    end
                end
            end
        end
    end
    return referenced
end

-- A faction whose native object cannot be resolved right now is not
-- necessarily gone: the metagrid that carries the faction list is read after
-- OnInitGlobalModData, tag/name/founder aliases can all change in the same
-- session, and a rename lands as two separate packets.  Ruby balances are the
-- faction's savings, so an unresolvable faction is only forgotten once it has
-- stayed unresolvable for this long.
local FACTION_PRUNE_GRACE_MS = 7 * 24 * 60 * 60 * 1000

local function pruneDeadFactionRuntime()
    if not state or type(state.factionRuntime) ~= "table" then return false end
    state.factionRuntime.factions = state.factionRuntime.factions or {}
    state.factionRuntime.records = state.factionRuntime.records or {}
    state.factionRuntime.aliasToStableId = state.factionRuntime.aliasToStableId or {}

    local faction = ZRZ.Outposts and ZRZ.Outposts.Faction or nil
    if not faction or not faction.exists then return false end
    -- Before the engine has read the faction list every lookup answers "does
    -- not exist".  Pruning then wiped the ruby balance of every faction that
    -- owned no outpost on each server restart.
    if faction.canQuery and not faction.canQuery() then return false end

    -- No clock means no grace period, and without one the only safe answer is
    -- to keep everything.
    local now = getTimestampMs and getTimestampMs() or 0
    if now <= 0 then return false end

    local changed = false
    local keepIds = referencedFactionIds()
    local removedIds = {}
    local missing = {}

    -- Returns true only when the faction has been unresolvable for longer than
    -- the grace period; the "missing since" stamp lives on the persisted entry
    -- so the clock survives restarts.
    local function expired(factionId, entry)
        local key = tostring(factionId)
        if keepIds[key] or faction.exists(factionId) then
            if type(entry) == "table" and entry.missingSinceMs ~= nil then
                entry.missingSinceMs = nil
                changed = true
            end
            missing[key] = false
            return false
        end
        missing[key] = true
        if type(entry) ~= "table" then return true end
        local since = tonumber(entry.missingSinceMs)
        if not since or since <= 0 or since > now then
            entry.missingSinceMs = now
            changed = true
            return false
        end
        return (now - since) >= FACTION_PRUNE_GRACE_MS
    end

    for factionId, entry in pairs(state.factionRuntime.factions) do
        if expired(factionId, entry) then
            state.factionRuntime.factions[factionId] = nil
            removedIds[tostring(factionId)] = true
            changed = true
        end
    end

    for stableId, record in pairs(state.factionRuntime.records) do
        local key = tostring(stableId)
        if removedIds[key] then
            state.factionRuntime.records[stableId] = nil
            changed = true
        elseif missing[key] == false then
            if type(record) == "table" and record.missingSinceMs ~= nil then
                record.missingSinceMs = nil
                changed = true
            end
        elseif state.factionRuntime.factions[stableId] == nil and expired(stableId, record) then
            -- A record with no balance attached carries only the alias
            -- bookkeeping, so it is safe to drop once the grace period passed.
            state.factionRuntime.records[stableId] = nil
            removedIds[key] = true
            changed = true
        end
    end

    for alias, stableId in pairs(state.factionRuntime.aliasToStableId) do
        if removedIds[tostring(stableId)] then
            state.factionRuntime.aliasToStableId[alias] = nil
            changed = true
        end
    end

    return changed
end

local function runtimeForPersistence(runtime)
    local copy = ZRZ.deepCopy(runtime or {})
    copy.lastZombieCount = nil
    copy.hasZombiesNearby = nil
    copy.cleanup = nil
    copy.audit = nil
    return copy
end

local function persist()
    if not ready or not state then return end
    pruneDeadFactionRuntime()
    local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
    local store = ModData.getOrCreate(ZRZ.OUTPOSTS_STORE_KEY)
    store.schemaVersion = state.schemaVersion
    store.stateRevision = state.stateRevision
    store.audit = opts.enableAudit == true and ZRZ.deepCopy(state.audit) or nil
    store.definitions = ZRZ.deepCopy(state.definitions)
    store.outposts = {}
    for outpostId, runtime in pairs(state.outposts or {}) do
        store.outposts[outpostId] = runtimeForPersistence(runtime)
    end
    store.factionRuntime = ZRZ.deepCopy(state.factionRuntime)
    store.typeProfiles = ZRZ.deepCopy(state.typeProfiles)
    store.lootProfiles = ZRZ.deepCopy(state.lootProfiles)
    store.shopProfiles = ZRZ.deepCopy(state.shopProfiles)
    store.fuelPurchaseSessions = H.hasTableEntries(fuelPurchaseSessions) and ZRZ.deepCopy(fuelPurchaseSessions) or nil
end

local function persistCommonStoreFields(store, opts, includeFactionRuntime, includeFuelSessions)
    if not store or not state then return end
    opts = opts or (ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {})
    store.schemaVersion = state.schemaVersion
    store.stateRevision = state.stateRevision
    store.audit = opts.enableAudit == true and ZRZ.deepCopy(state.audit) or nil
    if includeFactionRuntime == true then
        store.factionRuntime = ZRZ.deepCopy(state.factionRuntime)
    end
    if includeFuelSessions == true then
        store.fuelPurchaseSessions = H.hasTableEntries(fuelPurchaseSessions) and ZRZ.deepCopy(fuelPurchaseSessions) or nil
    end
end

local function persistOutposts(outpostIds)
    if not ready or not state then return end
    pruneDeadFactionRuntime()
    local store = ModData.getOrCreate(ZRZ.OUTPOSTS_STORE_KEY)
    if type(store.outposts) ~= "table" or type(store.definitions) ~= "table" then
        persist()
        return
    end
    local ids = {}
    if type(outpostIds) == "table" then
        for key, value in pairs(outpostIds) do
            if value == true then
                ids[#ids + 1] = tostring(key)
            elseif type(value) == "string" or type(value) == "number" then
                ids[#ids + 1] = tostring(value)
            end
        end
    elseif outpostIds ~= nil then
        ids[#ids + 1] = tostring(outpostIds)
    end
    if #ids == 0 then
        persistCommonStoreFields(store, nil, true, true)
        return
    end
    persistCommonStoreFields(store, nil, true, true)
    for _, outpostId in ipairs(ids) do
        local runtime = state.outposts and state.outposts[outpostId] or nil
        if runtime then
            store.outposts[outpostId] = runtimeForPersistence(runtime)
        else
            store.outposts[outpostId] = nil
        end
    end
end

local function persistFuelSessions()
    if not ready or not state then return end
    local store = ModData.getOrCreate(ZRZ.OUTPOSTS_STORE_KEY)
    if type(store) ~= "table" then
        persist()
        return
    end
    persistCommonStoreFields(store, nil, false, true)
end

local function persistRuntimeState()
    if not ready or not state then return end
    pruneDeadFactionRuntime()
    local store = ModData.getOrCreate(ZRZ.OUTPOSTS_STORE_KEY)
    if type(store) ~= "table" then
        persist()
        return
    end
    persistCommonStoreFields(store, nil, true, true)
end

local function ensureFactionRuntimeState()
    state.factionRuntime = state.factionRuntime or {}
    local reserved = {
        factions = true,
        records = true,
        aliasToStableId = true,
        nextStableId = true,
        lastOnlineRubyTickWorldHour = true,
    }
    local migrated = state.factionRuntime.factions ~= nil
    local factions = state.factionRuntime.factions or {}
    if not migrated then
        for key, value in pairs(state.factionRuntime) do
            if not reserved[key] and type(value) == "table" and (value.rubyBalance ~= nil or value.stats ~= nil) then
                factions[key] = value
                state.factionRuntime[key] = nil
            end
        end
    end
    state.factionRuntime.factions = factions
    state.factionRuntime.factions = state.factionRuntime.factions or {}
    state.factionRuntime.records = state.factionRuntime.records or {}
    state.factionRuntime.aliasToStableId = state.factionRuntime.aliasToStableId or {}
    state.factionRuntime.nextStableId = math.floor(ZRZ.clamp(state.factionRuntime.nextStableId, 1, 2147483647, 1))
    state.factionRuntime.lastOnlineRubyTickWorldHour = tonumber(state.factionRuntime.lastOnlineRubyTickWorldHour) or 0
end

local function ensureRuntimeStates()
    ensureFactionRuntimeState()
    state.outposts = state.outposts or {}
    for id, definition in pairs(state.definitions or {}) do
        state.outposts[id] = ZRZ.normalizeOutpostRuntimeState(definition, state.outposts[id])
        if state.outposts[id].inventory then
            local opts = ZRZ.getOutpostSandboxOptions()
            state.outposts[id].inventory.maxItems = ZRZ.outpostInventoryLimit(definition, state.outposts[id].level, opts)
        end
    end
    for id in pairs(state.outposts or {}) do
        if not state.definitions[id] then
            state.outposts[id] = nil
        end
    end
end

local function getFactionRuntime(factionId, createIfMissing)
    ensureFactionRuntimeState()
    local factions = state.factionRuntime.factions
    local entry = factions[factionId]
    if entry or not createIfMissing then return entry end
    entry = {
        rubyBalance = 0,
        onlineRubyProgress = 0,
        lastRubyTickWorldHour = ZRZ.getWorldAgeHours(),
        stats = {
            kills = 0,
            onlineRubyGranted = 0,
            spentOnMaintenance = 0,
            spentOnLevels = 0,
            spentOnBids = 0,
        },
    }
    factions[factionId] = entry
    return entry
end

local function getOutpostState(outpostId)
    local definition = state and state.definitions and state.definitions[outpostId] or nil
    if not definition then return nil, nil end
    state.outposts[outpostId] = ZRZ.normalizeOutpostRuntimeState(definition, state.outposts[outpostId])
    return definition, state.outposts[outpostId]
end

local function distance(x1, y1, x2, y2)
    local dx = x1 - x2
    local dy = y1 - y2
    return math.sqrt(dx * dx + dy * dy)
end

local function countZombiesAroundOutpost(definition)
    if not definition or not definition.center then return 0 end
    local cell = getCell()
    if not cell then return 0 end
    if not cell:getGridSquare(math.floor(definition.center.x), math.floor(definition.center.y), math.floor(definition.center.z)) then
        return nil
    end
    local zombies = cell:getZombieList()
    if not zombies then return 0 end
    local count = 0
    local radius = definition.captureRadius or 25
    for index = 0, zombies:size() - 1 do
        local zombie = zombies:get(index)
        -- NPCs are IsoZombie objects too. Counting the outpost's own hired
        -- keeper as a walker would put the post permanently in the
        -- "overrun" penalty and decay it to nothing.
        local person = false
        if zombie and ZRZ.isNPCBody then
            local ok, result = pcall(ZRZ.isNPCBody, zombie)
            person = ok and result == true
        end
        if zombie and not person and not zombie:isDead() and zombie:getZ() == definition.center.z then
            local d = distance(zombie:getX(), zombie:getY(), definition.center.x, definition.center.y)
            if d <= radius then
                count = count + 1
            end
        end
    end
    return count
end

local function countZombiesForOwnedOutposts()
    local counts = {}
    local buckets = {}
    local bucketSize = 100
    local cell = getCell()
    for id, runtime in pairs(state and state.outposts or {}) do
        local definition = state.definitions and state.definitions[id] or nil
        if definition and definition.center and runtime.status == "owned" and runtime.ownerFactionId then
            local centerSquare = cell and cell:getGridSquare(
                math.floor(definition.center.x),
                math.floor(definition.center.y),
                math.floor(definition.center.z)
            ) or nil
            if centerSquare then
                counts[id] = 0
                local radius = tonumber(definition.captureRadius) or 25
                local bx1 = math.floor((definition.center.x - radius) / bucketSize)
                local by1 = math.floor((definition.center.y - radius) / bucketSize)
                local bx2 = math.floor((definition.center.x + radius) / bucketSize)
                local by2 = math.floor((definition.center.y + radius) / bucketSize)
                for bx = bx1, bx2 do
                    for by = by1, by2 do
                        local key = tostring(bx) .. ":" .. tostring(by)
                        buckets[key] = buckets[key] or {}
                        buckets[key][#buckets[key] + 1] = { id = id, definition = definition, radius = radius }
                    end
                end
            end
        end
    end
    if not H.hasTableEntries(buckets) then return counts end
    local zombies = cell and cell:getZombieList() or nil
    if not zombies then return {} end
    for index = 0, zombies:size() - 1 do
        local zombie = zombies:get(index)
        if zombie and not zombie:isDead() then
            local x, y, z = zombie:getX(), zombie:getY(), zombie:getZ()
            local key = tostring(math.floor(x / bucketSize)) .. ":" .. tostring(math.floor(y / bucketSize))
            -- NPCs are IsoZombie objects too (the outpost's own keeper and
            -- mercenary, NPC event bandits): counted as walkers they put the
            -- post "under attack" and decay it. Asked only for a zombie that
            -- is inside some outpost's radius, at most once -- the rest of
            -- the list costs nothing extra.
            local person = nil
            for _, candidate in ipairs(buckets[key] or {}) do
                local definition = candidate.definition
                if z == definition.center.z and distance(x, y, definition.center.x, definition.center.y) <= candidate.radius then
                    if person == nil then
                        person = false
                        if ZRZ.isNPCBody then
                            local ok, result = pcall(ZRZ.isNPCBody, zombie)
                            person = ok and result == true
                        end
                    end
                    if not person then
                        counts[candidate.id] = (counts[candidate.id] or 0) + 1
                    end
                end
            end
        end
    end
    return counts
end


-- Called for every object on up to 41x41 squares when an outpost looks for a
-- generator, so it avoids building two closures per object.
local function isGeneratorObject(obj)
    if not obj then return false end
    local okClass, resultClass = pcall(instanceof, obj, "IsoGenerator")
    if okClass and resultClass then
        return true
    end
    local okName, objectName = pcall(obj.getObjectName, obj)
    if okName and objectName then
        objectName = string.lower(tostring(objectName))
        if string.find(objectName, "generator", 1, true) then
            return true
        end
    end
    return false
end

local function getGeneratorFuel(generator)
    if not generator then return 0 end
    local okFuel, fuel = pcall(function()
        return generator:getFuel()
    end)
    if okFuel and fuel then
        return tonumber(fuel) or 0
    end
    return 0
end

-- Same vocabulary getGeneratorState() reports to the clients, so a generator
-- found by a radius scan and one found at the linked square describe
-- themselves the same way.
local function classifyGenerator(generator)
    if not generator then return "missing" end
    if getGeneratorFuel(generator) <= 0 then
        return "nofuel"
    end
    local okActive, active = pcall(function()
        return generator:isActivated()
    end)
    if okActive and active == true then
        return "active"
    end
    return "inactive"
end

local GENERATOR_STATE_RANK = { active = 3, inactive = 2, nofuel = 1 }

local GENERATOR_STATE_REASONS = {
    missing = "Nao ha nenhum gerador dentro do raio do posto",
    nofuel = "O gerador encontrado esta sem combustivel",
    inactive = "O gerador encontrado esta desligado",
}

local function getObjectSquarePosition(obj)
    if not obj then return nil, nil, nil end
    local okSquare, square = pcall(function()
        return obj:getSquare()
    end)
    if okSquare and square then
        return math.floor(square:getX()), math.floor(square:getY()), math.floor(square:getZ())
    end
    return nil, nil, nil
end

-- Returns the best generator inside the outpost radius plus its state, so
-- callers can tell "there is no generator at all" apart from "there is one but
-- it is off / dry".  A running generator always wins; otherwise a fuelled but
-- idle one beats an empty one.
local function findNearbyGenerator(definition, radius)
    if not definition or not definition.center then return nil, "missing" end
    local cell = getCell()
    if not cell then return nil, "missing" end
    local checkRadius = math.floor(radius or definition.generatorRadius or 20)
    local cx = math.floor(definition.center.x)
    local cy = math.floor(definition.center.y)
    local cz = math.floor(definition.center.z)
    local best, bestState, bestRank = nil, "missing", 0

    for x = cx - checkRadius, cx + checkRadius do
        for y = cy - checkRadius, cy + checkRadius do
            local square = cell:getGridSquare(x, y, cz)
            if square then
                local collections = { square:getObjects(), square:getSpecialObjects() }
                for _, objects in ipairs(collections) do
                    if objects then
                        for index = 0, objects:size() - 1 do
                            local obj = objects:get(index)
                            if isGeneratorObject(obj) then
                                local objState = classifyGenerator(obj)
                                local rank = GENERATOR_STATE_RANK[objState] or 0
                                if rank > bestRank then
                                    best, bestState, bestRank = obj, objState, rank
                                    if rank >= 3 then return best, bestState end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return best, bestState
end

local function findGeneratorObjectAt(runtime)
    if not runtime or not runtime.generator or not runtime.generator.linked then return nil, false end
    local cell = getCell()
    if not cell then return nil, false end
    local x = runtime.generator.x
    local y = runtime.generator.y
    local z = runtime.generator.z
    if x == nil or y == nil or z == nil then return nil, false end
    local square = cell:getGridSquare(math.floor(x), math.floor(y), math.floor(z))
    if not square then return nil, false end
    local collections = { square:getObjects(), square:getSpecialObjects() }
    for _, objects in ipairs(collections) do
        if objects then
            for index = 0, objects:size() - 1 do
                local obj = objects:get(index)
                if isGeneratorObject(obj) then
                    return obj, true
                end
            end
        end
    end
    return nil, true
end

-- An outpost claimed by an admin runs without a generator: it reports a
-- running one, so decay, production and staff behave as on any powered outpost.
local function isAdminPowered(runtime)
    return runtime ~= nil and type(runtime.generator) == "table" and runtime.generator.adminPowered == true
end

local function getGeneratorState(runtime)
    if isAdminPowered(runtime) then
        return "active", true
    end
    if not runtime or not runtime.generator or not runtime.generator.linked then
        return "missing", true
    end
    local generator, observed = findGeneratorObjectAt(runtime)
    if not observed then
        return runtime.lastSeenGeneratorState or "missing", false
    end
    if not generator then
        return "missing", true
    end
    local fuel = getGeneratorFuel(generator)
    if fuel <= 0 then
        return "nofuel", true
    end
    local okActive, active = pcall(function()
        return generator:isActivated()
    end)
    if okActive and active == true then
        return "active", true
    end
    return "inactive", true
end

local function generatorCondition(generator)
    local ok, value = pcall(function() return generator:getCondition() end)
    return ok and math.floor(tonumber(value) or 0) or 0
end

local function generatorIsConnected(generator)
    local ok, value = pcall(function() return generator:isConnected() end)
    return ok and value == true
end

local function generatorIsActivated(generator)
    local ok, value = pcall(function() return generator:isActivated() end)
    return ok and value == true
end

local function setGeneratorActivated(generator, active)
    if not generator then return false end
    if generatorIsActivated(generator) == (active == true) then return true end
    local ok = pcall(function()
        generator:setActivated(active == true)
        generator:sync()
    end)
    return ok and generatorIsActivated(generator) == (active == true)
end

local function reconcileGeneratorDesiredState(runtime)
    if not runtime or not runtime.generator or not runtime.generator.linked then return false end
    local generator, observed = findGeneratorObjectAt(runtime)
    if not observed or not generator then return false end
    local desired = runtime.generator.desiredActive ~= false
    local active = generatorIsActivated(generator)
    if desired == active then return false end
    if desired and (getGeneratorFuel(generator) <= 0 or generatorCondition(generator) <= 0 or not generatorIsConnected(generator)) then
        return false
    end
    if not setGeneratorActivated(generator, desired) then return false end
    runtime.generator.state = desired and "active" or "inactive"
    runtime.lastSeenGeneratorState = runtime.generator.state
    appendAudit("generator_reconcile", nil, runtime.id, desired and "reactivated" or "deactivated")
    return true
end

-- One radius scan per outpost per minute at most; the tick itself already runs
-- on EveryOneMinute, this only guards against a faster caller.
local GENERATOR_RELINK_INTERVAL_MS = 60000
local generatorRelinkAttemptAt = {}

-- A linked generator can vanish for reasons the owners cannot control (picked
-- up, destroyed, chunk reset).  getGeneratorState() only ever looks at the
-- stored square, so without this the outpost would report "missing" forever --
-- decaying at the penalty rate -- even with a brand new generator running two
-- tiles away.  Adopt any generator standing inside the outpost radius instead.
local function ensureGeneratorLink(definition, runtime, nowMs)
    if not definition or not definition.center then return false end
    if not runtime or runtime.status ~= "owned" or not runtime.ownerFactionId then return false end
    if isAdminPowered(runtime) then return false end

    local linked = runtime.generator
    if linked and linked.linked == true then
        local generator, observed = findGeneratorObjectAt(runtime)
        -- Chunk not streamed in: the link is still presumed good.
        if not observed then return false end
        if generator then return false end
    end

    -- runtime.id can be absent on states saved by older builds; the definition
    -- id is the authoritative key here.
    local relinkKey = tostring(definition.id)
    local lastAttempt = tonumber(generatorRelinkAttemptAt[relinkKey]) or 0
    if nowMs > 0 and lastAttempt > 0 and nowMs - lastAttempt < GENERATOR_RELINK_INTERVAL_MS then
        return false
    end
    generatorRelinkAttemptAt[relinkKey] = nowMs

    local cell = getCell()
    if not cell then return false end
    -- Cheap guard: with the centre unloaded the whole scan would be nil squares.
    if not cell:getGridSquare(math.floor(definition.center.x), math.floor(definition.center.y), math.floor(definition.center.z)) then
        return false
    end

    local generator, generatorState = findNearbyGenerator(definition, definition.generatorRadius or 20)
    if not generator then return false end
    local gx, gy, gz = getObjectSquarePosition(generator)
    if gx == nil or gy == nil or gz == nil then return false end
    if linked and linked.linked == true and linked.x == gx and linked.y == gy and linked.z == gz then return false end

    runtime.generator = {
        linked = true,
        x = gx,
        y = gy,
        z = gz,
        objectId = nil,
        state = generatorState,
        -- Mirror whatever the player left the new generator doing: adopting it
        -- must never switch it on or off behind their back.
        desiredActive = generatorState == "active",
    }
    runtime.lastSeenGeneratorState = generatorState
    appendAudit("generator_relinked", nil, definition.id, tostring(gx) .. "," .. tostring(gy) .. "," .. tostring(gz) .. ":" .. tostring(generatorState))
    return true
end

local function outpostsEnabled()
    if ZRZ.outpostsSandboxEnabled then
        return ZRZ.outpostsSandboxEnabled()
    end
    return ZRZ.sandboxEnabled()
end

local function levelDecayMax(level, opts)
    local currentLevel = math.max(1, math.floor(tonumber(level) or 1))
    local baseHours = tonumber(opts.baseRealDecayHours) or 72
    local decayPerHour = tonumber(opts.baseDecayPerRealHour) or 1.0
    local totalHours = baseHours + (math.max(0, currentLevel - 1) * 6)
    local value = totalHours * math.max(0.01, decayPerHour)
    return math.max(1, value)
end

local function updateContestThreshold(runtime, opts)
    if not runtime or not runtime.contest then return end
    local percent = 0
    if (runtime.degradationMax or 0) > 0 then
        percent = (runtime.degradationCurrent / runtime.degradationMax) * 100
    end
    runtime.contest.open = percent <= (opts.contestThresholdPercent or 20)
end

local function normalizeContestState(runtime)
    if not runtime then return end
    if type(runtime.contest) ~= "table" then runtime.contest = {} end
    if type(runtime.contest.bids) ~= "table" then runtime.contest.bids = {} end
    runtime.contest.nextOrder = math.floor(ZRZ.clamp(runtime.contest.nextOrder, 1, 2147483647, 1))
    runtime.contest.winnerFactionId = runtime.contest.winnerFactionId or nil
    runtime.contest.winnerRuby = math.max(0, math.floor(tonumber(runtime.contest.winnerRuby) or 0))
    runtime.contest.winnerAt = math.max(0, math.floor(tonumber(runtime.contest.winnerAt) or 0))
end

local function clearContestState(runtime)
    normalizeContestState(runtime)
    runtime.contest.bids = {}
    runtime.contest.nextOrder = 1
    runtime.contest.winnerFactionId = nil
    runtime.contest.winnerRuby = 0
    runtime.contest.winnerAt = 0
end

local function resetOutpostOwnership(definition, runtime)
    local newState = ZRZ.defaultOutpostRuntimeState(definition)
    newState.inventory.maxItems = runtime and runtime.inventory and runtime.inventory.maxItems or newState.inventory.maxItems
    state.outposts[definition.id] = newState
end

local function getOwnedOutpostCountForFactionExcept(factionId, excludedOutpostId)
    local count = 0
    for outpostId, runtime in pairs(state.outposts or {}) do
        if outpostId ~= excludedOutpostId and runtime.ownerFactionId == factionId and runtime.status == "owned" then
            count = count + 1
        end
    end
    return count
end

local function contestBidAllowedForFaction(factionId, outpostId, opts)
    if not factionId then return false end
    local cap = ZRZ.outpostsAllowedPerFaction(opts)
    if cap <= 0 then
        return true
    end
    return getOwnedOutpostCountForFactionExcept(factionId, outpostId) < cap
end

local function recomputeContestWinner(runtime, definition, opts)
    normalizeContestState(runtime)
    local winner = nil
    for _, bid in ipairs(runtime.contest.bids) do
        local amount = math.max(0, math.floor(tonumber(bid.ruby) or 0))
        local factionId = ZRZ.trim(bid.factionId, 96)
        local order = math.max(0, math.floor(tonumber(bid.order) or 0))
        if amount > 0 and factionId ~= "" then
            local factionExists = ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.exists and ZRZ.Outposts.Faction.exists(factionId)
            local canOwn = contestBidAllowedForFaction(factionId, definition and definition.id or nil, opts)
            if factionExists and canOwn and factionId ~= tostring(runtime.ownerFactionId or "") then
                if not winner
                    or amount > winner.ruby
                    or (amount == winner.ruby and order > 0 and order < winner.order)
                then
                    winner = {
                        factionId = factionId,
                        factionName = bid.factionName,
                        ruby = amount,
                        order = order,
                    }
                end
            end
        end
    end
    runtime.contest.winnerFactionId = winner and winner.factionId or nil
    runtime.contest.winnerRuby = winner and winner.ruby or 0
    runtime.contest.winnerAt = winner and winner.order or 0
    return winner
end

local function refundContestBids(runtime, reason)
    normalizeContestState(runtime)
    local refunded = 0
    for _, bid in ipairs(runtime.contest.bids) do
        local factionId = ZRZ.trim(bid.factionId, 96)
        local amount = math.max(0, math.floor(tonumber(bid.ruby) or 0))
        if factionId ~= "" and amount > 0 then
            local factionExists = ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.exists and ZRZ.Outposts.Faction.exists(factionId)
            if factionExists then
                awardFactionRuby(factionId, amount, nil)
                broadcastFactionUpdate(factionId)
                refunded = refunded + amount
            end
        end
    end
    clearContestState(runtime)
    return refunded
end

local function assignOutpostToFaction(definition, runtime, factionInfo, opts, takeoverReason)
    local previous = runtime
    resetOutpostOwnership(definition, previous)
    local _, fresh = getOutpostState(definition.id)
    fresh.status = "owned"
    fresh.ownerFactionId = factionInfo.id
    fresh.ownerFactionNameCached = factionInfo.name
    fresh.founderUser = factionInfo.founder or ""
    fresh.treasurerUsers = {}
    fresh.level = 1
    fresh.degradationMax = levelDecayMax(1, opts)
    fresh.degradationCurrent = fresh.degradationMax
    fresh.lastRealTimestamp = getTimestampMs and getTimestampMs() or 0
    fresh.lastWorldAgeHours = ZRZ.getWorldAgeHours()
    fresh.lastSeenGeneratorState = "missing"
    fresh.lastPenaltyMode = "base"
    fresh.generator = {
        linked = false,
        x = nil,
        y = nil,
        z = nil,
        objectId = nil,
        state = "missing",
        desiredActive = true,
    }
    clearContestState(fresh)
    fresh.contest.open = false
    fresh.loot.cycleHours = cycleHoursFor(definition, opts)
    fresh.loot.lastGenerationWorldHour = fresh.lastWorldAgeHours
    local shopProfile = getShopProfileForDefinition(definition)
    if fresh.shop and shopProfile then
        runtimeShopState(fresh).allowPlayerPricing = shopProfile.allowPlayerPricing == true
    end
    getFactionRuntime(factionInfo.id, true)
    appendAudit("outpost_takeover", nil, definition.id, tostring(takeoverReason or "contest") .. ":" .. tostring(factionInfo.name))
    return fresh
end

local function loseOutpost(definition, runtime, reason)
    local oldOwner = tostring(runtime.ownerFactionNameCached or runtime.ownerFactionId or "-")
    appendAudit("outpost_lost", nil, definition.id, tostring(reason or "unknown") .. ":" .. oldOwner)
    local opts = ZRZ.getOutpostSandboxOptions()
    local winner = recomputeContestWinner(runtime, definition, opts)
    if winner and winner.factionId then
        local factionInfo = ZRZ.Outposts and ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.resolveById and ZRZ.Outposts.Faction.resolveById(winner.factionId) or nil
        if factionInfo and contestBidAllowedForFaction(factionInfo.id, definition.id, opts) then
            assignOutpostToFaction(definition, runtime, factionInfo, opts, reason)
            broadcastFactionUpdate(factionInfo.id)
            return
        end
    end
    resetOutpostOwnership(definition, runtime)
end

awardFactionRuby = function(factionId, amount, statKey)
    local value = math.floor(tonumber(amount) or 0)
    if not factionId or value <= 0 then return false end
    local entry = getFactionRuntime(factionId, true)
    entry.rubyBalance = math.floor(tonumber(entry.rubyBalance) or 0) + value
    softDirty = true
    if statKey and entry.stats and entry.stats[statKey] ~= nil then
        entry.stats[statKey] = math.floor(tonumber(entry.stats[statKey]) or 0) + value
    end
    return true
end

local function spendFactionRuby(factionId, amount, statKey)
    local value = math.floor(tonumber(amount) or 0)
    if not factionId or value <= 0 then return false, "invalid_amount" end
    local entry = getFactionRuntime(factionId, true)
    local balance = math.floor(tonumber(entry.rubyBalance) or 0)
    if balance < value then return false, "insufficient_ruby" end
    entry.rubyBalance = balance - value
    softDirty = true
    if statKey and entry.stats and entry.stats[statKey] ~= nil then
        entry.stats[statKey] = math.floor(tonumber(entry.stats[statKey]) or 0) + value
    end
    return true
end

local function collectOnlineFactionCounts()
    local counts = {}
    local players = getOnlinePlayers()
    if not players then return counts end
    for index = 0, players:size() - 1 do
        local player = players:get(index)
        local factionInfo = ZRZ.Outposts and ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.resolvePlayerFaction and ZRZ.Outposts.Faction.resolvePlayerFaction(player) or nil
        if factionInfo and factionInfo.id then
            counts[factionInfo.id] = (counts[factionInfo.id] or 0) + 1
        end
    end
    return counts
end

local function factionSnapshotForPlayer(player)
    local factionInfo = ZRZ.Outposts and ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.resolvePlayerFaction and ZRZ.Outposts.Faction.resolvePlayerFaction(player) or nil
    if not factionInfo then
        return nil, nil
    end
    return factionInfo.id, ZRZ.deepCopy(getFactionRuntime(factionInfo.id, true))
end

local function sendFactionUpdate(player)
    local factionId, factionState = factionSnapshotForPlayer(player)
    H.sendOne(player, "factionRubyUpdate", {
        hasPlayerFaction = factionId ~= nil,
        factionId = factionId,
        factionState = factionState,
    })
end

broadcastFactionUpdate = function(factionId)
    local players = getOnlinePlayers()
    if not players then return end
    for index = 0, players:size() - 1 do
        local player = players:get(index)
        local factionInfo = ZRZ.Outposts and ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.resolvePlayerFaction and ZRZ.Outposts.Faction.resolvePlayerFaction(player) or nil
        if factionInfo and tostring(factionInfo.id) == tostring(factionId) then
            sendFactionUpdate(player)
        end
    end
end

local function getOwnedOutpostCountForFaction(factionId)
    local count = 0
    for _, runtime in pairs(state.outposts or {}) do
        if runtime.ownerFactionId == factionId and runtime.status == "owned" then
            count = count + 1
        end
    end
    return count
end

local function canPlayerManageOutpost(player, runtime)
    if not player or not runtime or not runtime.ownerFactionId then return false, nil end
    local factionInfo = ZRZ.Outposts and ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.resolvePlayerFaction and ZRZ.Outposts.Faction.resolvePlayerFaction(player) or nil
    if not factionInfo then return false, nil end
    if tostring(factionInfo.id) ~= tostring(runtime.ownerFactionId) then
        return false, factionInfo
    end
    return true, factionInfo
end

local function loadState()
    local store = ModData.getOrCreate(ZRZ.OUTPOSTS_STORE_KEY)
    local loaded = ZRZ.outpostRootDefaults()
    loaded.stateRevision = math.floor(ZRZ.clamp(store.stateRevision, 0, 2147483647, 0))
    if type(store.definitions) == "table" then
        for id, raw in pairs(store.definitions) do
            local definition, err = ZRZ.normalizeOutpostDefinition(raw, tostring(id))
            if definition then
                definition.revision = math.floor(ZRZ.clamp(raw.revision, 0, 2147483647, 0))
                loaded.definitions[definition.id] = definition
            else
                ZRZ.log("WARN", "Ignored invalid saved outpost definition " .. tostring(id) .. ": " .. tostring(err))
            end
        end
    end
    if type(store.outposts) == "table" then loaded.outposts = ZRZ.deepCopy(store.outposts) end
    if type(store.factionRuntime) == "table" then loaded.factionRuntime = ZRZ.deepCopy(store.factionRuntime) end
    if type(store.typeProfiles) == "table" then loaded.typeProfiles = ZRZ.deepCopy(store.typeProfiles) end
    if type(store.lootProfiles) == "table" then loaded.lootProfiles = ZRZ.deepCopy(store.lootProfiles) end
    if type(store.shopProfiles) == "table" then loaded.shopProfiles = ZRZ.deepCopy(store.shopProfiles) end
    if type(store.audit) == "table" then loaded.audit = ZRZ.deepCopy(store.audit) end
    fuelPurchaseSessions = type(store.fuelPurchaseSessions) == "table" and ZRZ.deepCopy(store.fuelPurchaseSessions) or {}
    fuelSessionRetryAt = {}
    local loadedAtMs = getTimestampMs and getTimestampMs() or 0
    for sessionKey, session in pairs(fuelPurchaseSessions) do
        if type(session) ~= "table" then
            removeFuelSessionRecord(sessionKey)
        elseif tonumber(session.approvedAt) == nil or tonumber(session.approvedAt) <= 0 then
            -- Legacy sessions receive a fresh recovery window instead of being
            -- discarded immediately during migration.
            session.approvedAt = loadedAtMs
        end
        if type(session) == "table" then
            session.sourceKind = session.sourceKind or "pump"
            session.lastActivityAt = tonumber(session.lastActivityAt) or tonumber(session.approvedAt) or loadedAtMs
            session.remainingItemIds = type(session.remainingItemIds) == "table" and session.remainingItemIds or {}
            if session.reservationDebited ~= true then session.reservationDebited = false end
        end
    end

    local hasPersistedDefinitions = type(store.definitions) == "table"
    if ZRZ.LoadEditableOutpostData then
        ZRZ.LoadEditableOutpostData(loaded, true, hasPersistedDefinitions)
    end
    local materializedProfiles = materializeOutpostProfiles and materializeOutpostProfiles(loaded, false) or 0
    state = loaded
    ensureRuntimeStates()
    pruneDeadFactionRuntime()
    local opts = ZRZ.getOutpostSandboxOptions()
    local currentWorldHour = ZRZ.getWorldAgeHours()
    local systemEnabled = outpostsEnabled()
    for id, definition in pairs(state.definitions or {}) do
        local runtime = state.outposts and state.outposts[id] or nil
        if runtime then
            recalcInventory(runtime)
            runtime.loot = runtime.loot or {}
            syncLootCycleClock(runtime, definition, opts, currentWorldHour)
            if not systemEnabled and runtime.status == "owned" then
                runtime.loot.lastGenerationWorldHour = currentWorldHour
            end
            local shopProfile = getShopProfileForDefinition(definition)
            if runtime.shop and shopProfile then
                runtimeShopState(runtime).allowPlayerPricing = shopProfile.allowPlayerPricing == true
            end
        end
    end
    ready = true
    mapRevision = tonumber(state.stateRevision) or 0
    mapSnapshotCache.payload = nil
    playerLocalContexts = {}
    if materializedProfiles > 0 and ZRZ.SaveEditableOutpostData then
        ZRZ.SaveEditableOutpostData(state)
    end
    persist()
    ZRZ.log("INFO", "Loaded " .. tostring(ZRZ.countTableKeys(state.definitions)) .. " outposts at revision " .. tostring(state.stateRevision))
end


local function ensureStateLoaded()
    if ready then return true end
    if loadingState then return false end
    loadingState = true
    local ok, err = pcall(loadState)
    loadingState = false
    if not ok then
        ZRZ.log("ERROR", "Outposts state load failed: " .. tostring(err))
    end
    return ready == true
end
local function publicDefinitionSummary(definition, fallbackFuelPrice)
    local typeProfile = getTypeProfileForDefinition and getTypeProfileForDefinition(definition) or nil
    local profilePrice = tonumber(typeProfile and typeProfile.fuelPricePerLiter) or 0
    local fallbackPrice = tonumber(fallbackFuelPrice)
    if fallbackPrice == nil then fallbackPrice = tonumber(ZRZ.getOutpostSandboxOptions().fuelPricePerLiter) or 0 end
    return {
        id = definition.id,
        revision = definition.revision,
        name = definition.name,
        enabled = definition.enabled ~= false,
        type = definition.type,
        areas = ZRZ.deepCopy(definition.areas),
        center = ZRZ.deepCopy(definition.center),
        fuelPricingEnabled = definition.fuelPricingEnabled == true
            or (typeProfile and typeProfile.fuelPricingEnabled == true) or false,
        fuelPricePerLiter = profilePrice > 0 and profilePrice or fallbackPrice,
    }
end

local function publicRuntimeSummary(runtime)
    local generator = runtime and runtime.generator or nil
    return {
        id = runtime and runtime.id or nil,
        status = runtime and runtime.status or "free",
        ownerFactionId = runtime and runtime.ownerFactionId or nil,
        ownerFactionNameCached = runtime and runtime.ownerFactionNameCached or nil,
        hasZombiesNearby = runtime and runtime.hasZombiesNearby == true or false,
        generator = generator and {
            linked = generator.linked == true,
            adminPowered = generator.adminPowered == true or nil,
            x = generator.x,
            y = generator.y,
            z = generator.z,
            state = generator.state,
        } or nil,
    }
end

local function publicMapDefinition(definition)
    if not definition or definition.enabled == false or not definition.center then return nil end
    return {
        id = definition.id,
        revision = definition.revision,
        name = definition.name,
        enabled = true,
        type = definition.type,
        center = ZRZ.deepCopy(definition.center),
    }
end

local function publicMapRuntime(runtime)
    return {
        id = runtime and runtime.id or nil,
        status = runtime and runtime.status or "free",
        ownerFactionId = runtime and runtime.ownerFactionId or nil,
        -- Map icon state and its hover card (ZRZ_OutpostMap.lua).
        ownerFactionName = runtime and runtime.ownerFactionNameCached or nil,
        contestOpen = runtime and runtime.contest and runtime.contest.open == true or false,
        hasZombiesNearby = runtime and runtime.hasZombiesNearby == true or false,
    }
end

local function publicSummarySignature(definition, runtime)
    local center = definition and definition.center or nil
    return table.concat({
        tostring(definition and definition.enabled ~= false),
        tostring(definition and definition.name or ""),
        tostring(definition and definition.type or ""),
        tostring(center and center.x or ""),
        tostring(center and center.y or ""),
        tostring(center and center.z or ""),
        tostring(runtime and runtime.status or "free"),
        tostring(runtime and runtime.ownerFactionId or ""),
        tostring(runtime and runtime.hasZombiesNearby == true),
        tostring(runtime and runtime.ownerFactionNameCached or ""),
        tostring(runtime and runtime.contest and runtime.contest.open == true),
    }, "|")
end

local function publicSummaryChanged(outpostId)
    local definition = state.definitions and state.definitions[outpostId] or nil
    local runtime = state.outposts and state.outposts[outpostId] or nil
    local signature = publicSummarySignature(definition, runtime)
    local changed = publicSummarySignatures[outpostId] ~= signature
    publicSummarySignatures[outpostId] = signature
    return changed
end

local function publicSessionSnapshot()
    return {
        schemaVersion = state.schemaVersion,
        stateRevision = state.stateRevision,
        enabled = outpostsEnabled(),
        adminDataIncluded = false,
        definitions = {},
        outposts = {},
    }
end

local function publicMapSnapshot()
    local definitions, outposts = {}, {}
    for id, definition in pairs(state.definitions or {}) do
        local projected = publicMapDefinition(definition)
        if projected then
            definitions[id] = projected
            outposts[id] = publicMapRuntime(state.outposts and state.outposts[id] or nil)
        end
        publicSummarySignatures[id] = publicSummarySignature(definition, state.outposts and state.outposts[id] or nil)
    end
    return {
        mapRevision = mapRevision,
        enabled = outpostsEnabled(),
        definitions = definitions,
        outposts = outposts,
    }
end

local function cachedMapSnapshot()
    local key = tostring(mapRevision) .. ":" .. tostring(outpostsEnabled())
    if mapSnapshotCache.payload and mapSnapshotCache.key == key then return mapSnapshotCache.payload end
    mapSnapshotCache.key = key
    mapSnapshotCache.payload = publicMapSnapshot()
    return mapSnapshotCache.payload
end

local function publicMapPatch(outpostIds)
    local definitions, outposts, deleted = {}, {}, {}
    for _, outpostId in ipairs(outpostIds or {}) do
        local definition = state.definitions and state.definitions[outpostId] or nil
        local projected = publicMapDefinition(definition)
        if projected then
            definitions[outpostId] = projected
            outposts[outpostId] = publicMapRuntime(state.outposts and state.outposts[outpostId] or nil)
        else
            deleted[#deleted + 1] = outpostId
        end
    end
    return {
        mapRevision = mapRevision,
        enabled = outpostsEnabled(),
        definitions = definitions,
        outposts = outposts,
        deleted = deleted,
    }
end

local function sendMapSubscribers(command, payload)
    local now = getTimestampMs and getTimestampMs() or 0
    local players = getOnlinePlayers()
    if not players then return end
    for index = 0, players:size() - 1 do
        local player = players:get(index)
        local user = H.usernameOf(player)
        local expiresAt = H.mapSubscriptions[user]
        if expiresAt and expiresAt >= now then
            H.sendOne(player, command, payload)
        elseif expiresAt then
            H.mapSubscriptions[user] = nil
        end
    end
end

local function sendMapSnapshot(player)
    if ready then H.sendOne(player, "outpostMapSnapshot", cachedMapSnapshot()) end
end

local function sendMapSnapshotToSubscribers()
    if ready then sendMapSubscribers("outpostMapSnapshot", cachedMapSnapshot()) end
end

local function localContextSignature(definition, runtime, player)
    local generator = runtime and runtime.generator or nil
    -- A player can join or leave a faction without changing the outpost.  Keep
    -- the client-side context permission in sync while they are near it;
    -- otherwise the context-menu guard can keep treating a new faction member
    -- as an outsider until they reconnect or another faction update happens.
    local factionId = factionSnapshotForPlayer(player)
    return table.concat({
        tostring(definition and definition.revision or 0),
        publicSummarySignature(definition, runtime),
        tostring(factionId or ""),
        tostring(generator and generator.linked == true),
        tostring(generator and generator.adminPowered == true),
        tostring(generator and generator.x or ""),
        tostring(generator and generator.y or ""),
        tostring(generator and generator.z or ""),
        tostring(generator and generator.state or ""),
    }, "|")
end

local function clearPlayerLocalContext(player, user)
    user = user or H.usernameOf(player)
    if playerLocalContexts[user] then
        playerLocalContexts[user] = nil
        H.sendOne(player, "outpostLocalClear", {})
    end
end

local function trackPlayerContext(player)
    if not ready or not player or not outpostsEnabled() then
        if player then clearPlayerLocalContext(player) end
        return
    end
    local definition = ZRZ.findOutpostDefinitionAt(
        state.definitions or {}, player:getX(), player:getY(), player:getZ()
    )
    if not definition then
        clearPlayerLocalContext(player)
        return
    end
    local runtime = state.outposts and state.outposts[definition.id] or nil
    local user = H.usernameOf(player)
    local signature = localContextSignature(definition, runtime, player)
    local previous = playerLocalContexts[user]
    if previous and previous.id == definition.id and previous.signature == signature then return end
    playerLocalContexts[user] = { id = definition.id, signature = signature }
    local factionId, factionState = factionSnapshotForPlayer(player)
    H.sendOne(player, "outpostLocalContext", {
        stateRevision = state.stateRevision,
        enabled = outpostsEnabled(),
        outpostId = definition.id,
        definition = publicDefinitionSummary(definition),
        runtime = publicRuntimeSummary(runtime),
        hasPlayerFaction = factionId ~= nil,
        playerFactionId = factionId,
        playerFactionState = factionState,
    })
end

local function trackOnlinePlayerContexts()
    local players = getOnlinePlayers()
    if not players then return end
    for index = 0, players:size() - 1 do
        trackPlayerContext(players:get(index))
    end
end

local function publicSnapshot(includeAdminData, includeAudit)
    if includeAdminData ~= true then return publicSessionSnapshot() end
    local payload = {
        schemaVersion = state.schemaVersion,
        stateRevision = state.stateRevision,
        enabled = outpostsEnabled(),
        adminDataIncluded = includeAdminData == true,
        definitions = ZRZ.deepCopy(state.definitions),
        outposts = ZRZ.deepCopy(state.outposts),
        typeProfiles = ZRZ.deepCopy(state.typeProfiles),
        shopProfiles = ZRZ.deepCopy(state.shopProfiles),
    }
    if includeAdminData == true then
        payload.lootProfiles = ZRZ.deepCopy(state.lootProfiles)
    end
    local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
    if includeAudit == true and opts.enableAudit == true then
        payload.audit = ZRZ.deepCopy(state.audit)
    end
    return payload
end

local function cachedPublicSnapshot(includeAdminData, includeAudit)
    local now = getTimestampMs and getTimestampMs() or 0
    local key = tostring(state.stateRevision) .. ":" .. tostring(outpostsEnabled()) .. ":" .. tostring(includeAdminData == true) .. ":" .. tostring(includeAudit == true)
    if snapshotCache.payload and snapshotCache.key == key and now - snapshotCache.createdAt < SNAPSHOT_CACHE_MS then
        return snapshotCache.payload, true
    end
    snapshotCache.key = key
    snapshotCache.createdAt = now
    snapshotCache.payload = publicSnapshot(includeAdminData, includeAudit)
    return snapshotCache.payload, false
end

local function sendSnapshot(player, includeAdminData, includeAudit)
    if not ready then
        H.sendOne(player, "notReady", { reason = "state_not_ready" })
        return
    end
    local startedAt = getTimestampMs and getTimestampMs() or 0
    local effectiveAdminData = includeAdminData == true
    -- Never add player-specific faction data to the cached table.
    local shared, cacheHit = cachedPublicSnapshot(effectiveAdminData, includeAudit)
    local payload = {}
    for key, value in pairs(shared) do payload[key] = value end
    payload.playerFactionId, payload.playerFactionState = factionSnapshotForPlayer(player)
    payload.hasPlayerFaction = payload.playerFactionId ~= nil
    local builtAt = getTimestampMs and getTimestampMs() or startedAt
    H.sendOne(player, "snapshot", payload)
    local finishedAt = getTimestampMs and getTimestampMs() or builtAt
    if finishedAt - startedAt >= 100 then
        ZRZ.log("WARN", "Slow outposts snapshot for " .. H.usernameOf(player)
            .. ": total=" .. tostring(finishedAt - startedAt) .. "ms"
            .. ", build=" .. tostring(builtAt - startedAt) .. "ms"
            .. ", send=" .. tostring(finishedAt - builtAt) .. "ms"
            .. ", cached=" .. tostring(cacheHit)
            .. ", outposts=" .. tostring(ZRZ.countTableKeys(state.definitions)))
    end
end

local broadcastSubscribedOutpostDetail

local function broadcastSnapshot()
    mapRevision = mapRevision + 1
    mapSnapshotCache.payload = nil
    playerLocalContexts = {}
    sendMapSnapshotToSubscribers()
    broadcastSubscribedOutpostDetail(nil)
end

local function reject(player, code, message, messageArgs)
    H.sendOne(player, "rejected", {
        code = code,
        message = message or code,
        messageArgs = type(messageArgs) == "table" and messageArgs or nil,
        stateRevision = state and state.stateRevision or 0,
    })
end

local function info(player, message, messageKey, messageArgs)
    H.sendOne(player, "info", { message = message, messageKey = messageKey, messageArgs = messageArgs })
end

local function overviewRuntime(runtime)
    local linkedGenerator = runtime and runtime.generator
    return {
        id = runtime and runtime.id or nil,
        status = runtime and runtime.status or "free",
        ownerFactionId = runtime and runtime.ownerFactionId or nil,
        ownerFactionNameCached = runtime and runtime.ownerFactionNameCached or nil,
        level = math.max(1, math.floor(tonumber(runtime and runtime.level) or 1)),
        degradationMax = tonumber(runtime and runtime.degradationMax) or 0,
        degradationCurrent = tonumber(runtime and runtime.degradationCurrent) or 0,
        lastSeenGeneratorState = runtime and runtime.lastSeenGeneratorState or "missing",
        contest = { open = runtime and runtime.contest and runtime.contest.open == true or false },
        -- Every client that can see this outpost (owner or merely nearby)
        -- needs the generator's linkage/coordinates, not just its state, so
        -- it can recognize the object and hide/guard it client-side even
        -- before ever opening this outpost's management panel.
        generator = linkedGenerator and {
            linked = linkedGenerator.linked == true,
            adminPowered = linkedGenerator.adminPowered == true or nil,
            x = linkedGenerator.x,
            y = linkedGenerator.y,
            z = linkedGenerator.z,
        } or nil,
    }
end

local function visitorRuntime(runtime)
    local summary = overviewRuntime(runtime)
    summary.inventory = {
        maxItems = math.max(0, math.floor(tonumber(runtime and runtime.inventory and runtime.inventory.maxItems) or 0)),
        totalItems = math.max(0, math.floor(tonumber(runtime and runtime.inventory and runtime.inventory.totalItems) or 0)),
    }
    local memberDiscount, outsiderSurcharge = ZRZ.outpostShopRates(runtime and runtime.shop)
    summary.shop = {
        enabled = runtime and runtime.shop and runtime.shop.enabled ~= false or false,
        listings = ZRZ.deepCopy(runtime and runtime.shop and runtime.shop.listings or {}),
        -- Already clamped to the sandbox ceilings.
        memberDiscountPercent = memberDiscount,
        outsiderSurchargePercent = outsiderSurcharge,
    }
    summary.contest = ZRZ.deepCopy(runtime and runtime.contest or {})
    -- Keep the linkage/coordinates from overviewRuntime() alongside state:
    -- the client fully replaces its cached runtime with this payload, so
    -- dropping linked/x/y/z here would make it forget the generator is
    -- protected until a manager-level detail payload arrives again.
    summary.generator = {
        linked = runtime and runtime.generator and runtime.generator.linked == true or false,
        adminPowered = runtime and runtime.generator and runtime.generator.adminPowered == true or nil,
        x = runtime and runtime.generator and runtime.generator.x or nil,
        y = runtime and runtime.generator and runtime.generator.y or nil,
        z = runtime and runtime.generator and runtime.generator.z or nil,
        state = runtime and runtime.generator and runtime.generator.state or summary.lastSeenGeneratorState,
    }
    return summary
end

local function detailAccess(player, definition, runtime)
    if H.isStaff(player) then return "admin" end
    if not player or not definition
        or not ZRZ.zoneContains(definition, player:getX(), player:getY(), player:getZ())
    then
        return nil
    end
    local canManage = canPlayerManageOutpost(player, runtime)
    return canManage and "manager" or "visitor"
end

local function stableTableSignature(value, depth, seen)
    local valueType = type(value)
    if valueType ~= "table" then return valueType .. ":" .. tostring(value) end
    depth = math.floor(tonumber(depth) or 0)
    if depth > 8 then return "table:<max-depth>" end
    seen = seen or {}
    if seen[value] then return "table:<cycle>" end
    seen[value] = true
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for _, key in ipairs(keys) do
        parts[#parts + 1] = tostring(key) .. "=" .. stableTableSignature(value[key], depth + 1, seen)
    end
    seen[value] = nil
    return "{" .. table.concat(parts, ",") .. "}"
end

local function sendOutpostDetail(player, outpostId, subscribe, silent)
    if not ready then
        if not silent then H.sendOne(player, "notReady", { reason = "state_not_ready" }) end
        return false
    end
    local id = ZRZ.trim(outpostId, 96)
    local definition = state.definitions and state.definitions[id] or nil
    local runtime = state.outposts and state.outposts[id] or nil
    if not definition or not runtime then
        if not silent then reject(player, "outpost_not_found") end
        return false
    end
    local access = detailAccess(player, definition, runtime)
    if not access then
        detailSubscriptions[H.usernameOf(player)] = nil
        detailLastSentSignatures[H.usernameOf(player)] = nil
        if not silent then reject(player, "player_not_in_outpost", "O jogador nao esta dentro da area do posto avancado") end
        return false
    end
    if subscribe == true then
        detailSubscriptions[H.usernameOf(player)] = {
            outpostId = id,
            expiresAt = (getTimestampMs and getTimestampMs() or 0) + DETAIL_SUBSCRIPTION_MS,
        }
    end
    local factionId, factionState = factionSnapshotForPlayer(player)
    local detailDefinition = ZRZ.deepCopy(definition)
    local definitionSummary = publicDefinitionSummary(definition)
    detailDefinition.fuelPricingEnabled = definitionSummary.fuelPricingEnabled
    detailDefinition.fuelPricePerLiter = definitionSummary.fuelPricePerLiter
    local detailRuntime = access == "visitor" and visitorRuntime(runtime) or ZRZ.deepCopy(runtime)
    local payload = {
        stateRevision = state.stateRevision,
        outpostId = id,
        access = access,
        definition = detailDefinition,
        runtime = detailRuntime,
        hasPlayerFaction = factionId ~= nil,
        playerFactionId = factionId,
        playerFactionState = factionState,
        shopProfiles = {},
    }
    if access ~= "visitor" then
        local shopProfile = getShopProfileForDefinition and getShopProfileForDefinition(definition) or nil
        local profileId = ZRZ.trim(definition.shopProfileId, 64)
        if shopProfile and profileId ~= "" then payload.shopProfiles[profileId] = ZRZ.deepCopy(shopProfile) end
    end
    local signature = table.concat({
        tostring(id),
        tostring(access),
        stableTableSignature(payload.definition),
        stableTableSignature(payload.runtime),
        tostring(payload.hasPlayerFaction),
        tostring(payload.playerFactionId),
        stableTableSignature(payload.playerFactionState),
        stableTableSignature(payload.shopProfiles),
    }, "|")
    local user = H.usernameOf(player)
    local last = detailLastSentSignatures[user]
    local automaticRefresh = silent == true
    if automaticRefresh and last and last.outpostId == id and last.access == access and last.signature == signature then
        return true
    end
    detailLastSentSignatures[user] = { outpostId = id, access = access, signature = signature }
    H.sendOne(player, "outpostDetail", payload)
    return true
end

local function sendPlayerOverview(player)
    if not ready then H.sendOne(player, "notReady", { reason = "state_not_ready" }); return end
    local factionId, factionState = factionSnapshotForPlayer(player)
    local definitions = {}
    local outposts = {}
    -- Numbers only the owning faction sees, for its "my outposts" summary.
    -- Kept apart from outposts[]: public snapshots replace those runtimes.
    local factionSummary = {}
    local fallbackFuelPrice = tonumber(ZRZ.getOutpostSandboxOptions().fuelPricePerLiter) or 0
    for id, definition in pairs(state.definitions or {}) do
        local runtime = state.outposts and state.outposts[id] or nil
        local owned = factionId ~= nil and runtime and tostring(runtime.ownerFactionId or "") == tostring(factionId)
        local localToPlayer = player and ZRZ.zoneContains(definition, player:getX(), player:getY(), player:getZ())
        if owned or localToPlayer then
            definitions[id] = publicDefinitionSummary(definition, fallbackFuelPrice)
            outposts[id] = overviewRuntime(runtime)
        end
        if owned then
            local inventory = runtime.inventory or {}
            factionSummary[id] = {
                totalItems = math.max(0, math.floor(tonumber(inventory.totalItems) or 0)),
                maxItems = math.max(0, math.floor(tonumber(inventory.maxItems) or 0)),
                treasuryBalance = math.floor(tonumber(runtime.treasuryBalance) or 0),
                treasuryEarned = math.floor(tonumber(runtime.treasuryEarned) or 0),
                treasurySpentOnMaintenance = math.floor(tonumber(runtime.treasurySpentOnMaintenance) or 0),
                autoMaintain = runtime.autoMaintain == true,
                hasZombiesNearby = runtime.hasZombiesNearby == true,
            }
        end
    end
    H.sendOne(player, "playerOverview", {
        stateRevision = state.stateRevision,
        definitions = definitions,
        outposts = outposts,
        hasPlayerFaction = factionId ~= nil,
        playerFactionId = factionId,
        playerFactionState = factionState,
        factionSummary = factionSummary,
    })
end

function broadcastSubscribedOutpostDetail(outpostId)
    local now = getTimestampMs and getTimestampMs() or 0
    local players = getOnlinePlayers()
    if not players then return end
    local targetId = outpostId and tostring(outpostId) or nil
    for index = 0, players:size() - 1 do
        local player = players:get(index)
        local user = H.usernameOf(player)
        local subscription = detailSubscriptions[user]
        if subscription and subscription.expiresAt >= now then
            local subscribedId = tostring(subscription.outpostId or "")
            if subscribedId ~= "" and (not targetId or subscribedId == targetId) then
                sendOutpostDetail(player, subscribedId, true, true)
            end
        elseif subscription and subscription.expiresAt < now then
            detailSubscriptions[user] = nil
            detailLastSentSignatures[user] = nil
        end
    end
end

local function commit(action, player, outpostId, detail, forceFullSnapshot)
    state.stateRevision = state.stateRevision + 1
    appendAudit(action, player, outpostId, detail or "")
    ensureRuntimeStates()
    if not forceFullSnapshot and outpostId and state.definitions[outpostId] and state.outposts[outpostId] then
        persistOutposts(outpostId)
    else
        persist()
    end
    if not forceFullSnapshot and outpostId and state.definitions[outpostId] and state.outposts[outpostId] then
        if publicSummaryChanged(outpostId) then
            mapRevision = mapRevision + 1
            mapSnapshotCache.payload = nil
            sendMapSubscribers("outpostMapPatch", publicMapPatch({ outpostId }))
        end
    else
        broadcastSnapshot()
    end
    if player and H.isStaff(player) and (forceFullSnapshot == true or not outpostId) then
        sendSnapshot(player, true, true)
    end
    if outpostId then broadcastSubscribedOutpostDetail(outpostId) end
end

-- Kept in one table: this file is close to Lua's limit of 200 locals.
local Care = {
    LOW_ALERT_REPEAT_MS = 30 * 60 * 1000,
    AUTO_MAINTAIN_MAX_STEPS = 10,
}

-- One maintenance's worth of integrity, charged or not by the caller. Any
-- open contest bids are refunded; returns how many.
function Care.restoreIntegrity(runtime, opts)
    local restoreAmount = runtime.degradationMax * ((tonumber(opts.maintenanceRestorePercent) or 10) / 100)
    runtime.degradationCurrent = math.min(runtime.degradationMax, runtime.degradationCurrent + restoreAmount)
    local refunded = 0
    if runtime.contest and runtime.contest.bids and #runtime.contest.bids > 0 then
        refunded = refundContestBids(runtime, "maintenance")
    end
    updateContestThreshold(runtime, opts)
    return refunded
end

function Care.integrityPercent(runtime)
    local max = tonumber(runtime.degradationMax) or 0
    if max <= 0 then return 0 end
    return math.max(0, math.min(100, ((tonumber(runtime.degradationCurrent) or 0) / max) * 100))
end

-- Tells every online member of the owning faction. The client decides whether
-- the member carries the alert item (a beeper) when the alert needs one.
function Care.alertOwners(definition, runtime, opts, kind, spent, spentMoney)
    local payload = {
        kind = kind,
        outpostId = definition.id,
        name = definition.name,
        percent = math.floor(Care.integrityPercent(runtime)),
        spent = spent,
        spentMoney = spentMoney,
        itemType = opts.lowIntegrityAlertItem,
        sound = opts.lowIntegrityAlertSound,
    }
    local players = getOnlinePlayers()
    if not players then return end
    for index = 0, players:size() - 1 do
        local player = players:get(index)
        local factionInfo = ZRZ.Outposts and ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.resolvePlayerFaction and ZRZ.Outposts.Faction.resolvePlayerFaction(player) or nil
        if factionInfo and tostring(factionInfo.id) == tostring(runtime.ownerFactionId) then
            H.sendOne(player, "outpostAlert", payload)
        end
    end
end

-- Dollars one maintenance costs when the treasury pays it.
function Care.maintenanceMoneyCost(opts)
    local cost = math.floor(tonumber(opts.maintenanceRubyCost) or 0)
    return cost * math.max(1, math.floor(tonumber(opts.treasuryMoneyPerOutCoin) or 10))
end

-- Pays one automatic maintenance.  The shop revenue in the treasury goes
-- first when the sandbox allows it, so holding a productive outpost keeps it
-- up by itself; the faction's OutCoin covers whatever the treasury cannot.
-- Returns ok, source ("treasury" | "outcoin" | nil when free), errorCode.
function Care.payMaintenance(runtime, opts)
    local cost = math.floor(tonumber(opts.maintenanceRubyCost) or 0)
    if cost <= 0 then return true, nil, nil end
    if opts.treasuryCoversMaintenance == true then
        local money = Care.maintenanceMoneyCost(opts)
        local balance = tonumber(runtime.treasuryBalance) or 0
        if balance >= money then
            runtime.treasuryBalance = balance - money
            runtime.treasurySpentOnMaintenance = (tonumber(runtime.treasurySpentOnMaintenance) or 0) + money
            return true, "treasury", nil
        end
    end
    local ok, err = spendFactionRuby(runtime.ownerFactionId, cost, "spentOnMaintenance")
    if not ok then return false, nil, err end
    return true, "outcoin", nil
end

-- Automatic maintenance (opt-in per outpost) and the low-integrity warning.
-- Returns true when the runtime changed.
function Care.processIntegrityCare(definition, runtime, opts, nowMs)
    local touched = false
    local failure = nil
    if runtime.autoMaintain == true then
        local spent, spentMoney = 0, 0
        local cost = math.floor(tonumber(opts.maintenanceRubyCost) or 0)
        for _ = 1, Care.AUTO_MAINTAIN_MAX_STEPS do
            if Care.integrityPercent(runtime) > opts.autoMaintainThresholdPercent then break end
            local ok, source, err = Care.payMaintenance(runtime, opts)
            if not ok then failure = err; break end
            Care.restoreIntegrity(runtime, opts)
            if source == "treasury" then
                spentMoney = spentMoney + Care.maintenanceMoneyCost(opts)
            else
                spent = spent + cost
            end
            touched = true
        end
        if touched then
            broadcastFactionUpdate(runtime.ownerFactionId)
            Care.alertOwners(definition, runtime, opts, "autoOk", spent, spentMoney)
        end
    end

    if Care.integrityPercent(runtime) < opts.lowIntegrityAlertPercent then
        local sinceAlert = nowMs - (tonumber(runtime.lowAlertAtMs) or 0)
        if sinceAlert < 0 or sinceAlert >= Care.LOW_ALERT_REPEAT_MS then
            Care.alertOwners(definition, runtime, opts, failure == "insufficient_ruby" and "noRuby" or "low")
            runtime.lowAlertAtMs = nowMs
            touched = true
        end
    elseif runtime.lowAlertAtMs ~= nil then
        runtime.lowAlertAtMs = nil
        touched = true
    end
    return touched
end

local function processOwnedOutpostTick(definition, runtime, opts, nowMs, observedZombieCount)
    if not definition or not runtime or runtime.status ~= "owned" or not runtime.ownerFactionId then return false, nil end
    local lastReal = tonumber(runtime.lastRealTimestamp) or 0
    if lastReal <= 0 then
        runtime.lastRealTimestamp = nowMs
        runtime.lastWorldAgeHours = ZRZ.getWorldAgeHours()
        runtime.degradationMax = levelDecayMax(runtime.level, opts)
        runtime.degradationCurrent = math.min(runtime.degradationCurrent or runtime.degradationMax, runtime.degradationMax)
        updateContestThreshold(runtime, opts)
        return true, nil
    end

    local previousGeneratorState = runtime.lastSeenGeneratorState
    local previousZombieCount = tonumber(runtime.lastZombieCount) or 0
    local previousHasZombiesNearby = runtime.hasZombiesNearby == true
    local previousPenaltyMode = runtime.lastPenaltyMode
    local previousContestOpen = runtime.contest and runtime.contest.open == true
    local previousPercent = runtime.degradationMax and runtime.degradationMax > 0
        and math.floor(((tonumber(runtime.degradationCurrent) or 0) / runtime.degradationMax) * 100) or 0
    local elapsedHours = math.max(0, (nowMs - lastReal) / 3600000)
    if elapsedHours <= 0 then return false, nil end

    runtime.degradationMax = levelDecayMax(runtime.level, opts)

    -- The sandbox's per-level storage can change while the server runs.
    local inventoryLimit = ZRZ.outpostInventoryLimit(definition, runtime.level, opts)
    local limitChanged = runtime.inventory ~= nil and runtime.inventory.maxItems ~= inventoryLimit
    if limitChanged then runtime.inventory.maxItems = inventoryLimit end

    ensureGeneratorLink(definition, runtime, nowMs)
    reconcileGeneratorDesiredState(runtime)
    local generatorState, generatorObserved = getGeneratorState(runtime)
    if generatorObserved then
        runtime.lastSeenGeneratorState = generatorState
    end

    local zombieCount = observedZombieCount
    local zombiesObserved = zombieCount ~= nil
    local hasZombies = zombiesObserved and zombieCount > 0 or runtime.hasZombiesNearby == true
    if zombiesObserved then
        runtime.lastZombieCount = zombieCount
        runtime.hasZombiesNearby = zombieCount > 0
    end
    local penaltyMode = runtime.lastPenaltyMode or "base"
    if generatorObserved or zombiesObserved then
        if hasZombies and generatorState ~= "active" then
            -- Both failures at once: overrun and without power.  Recorded as
            -- the loss reason in the audit; the actual rate comes from
            -- ZRZ.outpostDecayRate().
            penaltyMode = "critical"
        elseif hasZombies or generatorState ~= "active" then
            penaltyMode = "extra"
        else
            penaltyMode = "base"
        end
    end
    runtime.lastPenaltyMode = penaltyMode

    local rate = ZRZ.outpostDecayRate(opts, generatorState == "active", hasZombies)

    runtime.degradationCurrent = math.max(0, math.min(runtime.degradationMax, (tonumber(runtime.degradationCurrent) or runtime.degradationMax) - (elapsedHours * rate)))
    runtime.lastRealTimestamp = nowMs
    runtime.lastWorldAgeHours = ZRZ.getWorldAgeHours()
    updateContestThreshold(runtime, opts)

    if runtime.degradationCurrent <= 0 then
        loseOutpost(definition, runtime, penaltyMode)
        return true, "lost"
    end

    Care.processIntegrityCare(definition, runtime, opts, nowMs)

    local currentPercent = runtime.degradationMax > 0
        and math.floor(((tonumber(runtime.degradationCurrent) or 0) / runtime.degradationMax) * 100) or 0
    local publicChanged = limitChanged
        or previousGeneratorState ~= runtime.lastSeenGeneratorState
        or previousZombieCount ~= (tonumber(runtime.lastZombieCount) or 0)
        or previousHasZombiesNearby ~= (runtime.hasZombiesNearby == true)
        or previousPenaltyMode ~= runtime.lastPenaltyMode
        or previousContestOpen ~= (runtime.contest and runtime.contest.open == true)
        or previousPercent ~= currentPercent
    return publicChanged, nil, true
end

local function processOnlineRubyTick(opts)
    local currentHour = ZRZ.getWorldAgeHours()
    ensureFactionRuntimeState()
    if state.factionRuntime.lastOnlineRubyTickWorldHour <= 0 then
        state.factionRuntime.lastOnlineRubyTickWorldHour = currentHour
        return false
    end

    local elapsed = math.max(0, currentHour - state.factionRuntime.lastOnlineRubyTickWorldHour)
    if elapsed <= 0 then return false end
    state.factionRuntime.lastOnlineRubyTickWorldHour = currentHour

    local counts = collectOnlineFactionCounts()
    local changed = false
    for factionId, onlineCount in pairs(counts) do
        if onlineCount > 0 and (opts.rubyPerOnlineMemberPerGameHour or 0) > 0 then
            local entry = getFactionRuntime(factionId, true)
            entry.onlineRubyProgress = tonumber(entry.onlineRubyProgress) or 0
            entry.onlineRubyProgress = entry.onlineRubyProgress + (elapsed * onlineCount * opts.rubyPerOnlineMemberPerGameHour)
            local whole = math.floor(entry.onlineRubyProgress)
            if whole > 0 then
                entry.onlineRubyProgress = entry.onlineRubyProgress - whole
                awardFactionRuby(factionId, whole, "onlineRubyGranted")
                broadcastFactionUpdate(factionId)
                changed = true
            end
            entry.lastRubyTickWorldHour = currentHour
        end
    end
    return changed
end

getTypeProfileForDefinition = function(definition)
    if not definition then return nil end
    local requested = ZRZ.trim(definition.typeProfileId, 64)
    if requested ~= "" and state.typeProfiles and state.typeProfiles[requested] then
        return state.typeProfiles[requested]
    end
    return nil
end

local function hasEnabledLootItems(profile)
    for _, entry in ipairs(profile and profile.items or {}) do
        if ZRZ.trim(entry and entry.itemId, 128) ~= "" and entry.enabled ~= false then
            return true
        end
    end
    return false
end

getLootProfileForDefinition = function(definition)
    if not definition then return nil end
    local requested = ZRZ.trim(definition.lootProfileId, 64)
    local requestedProfile = requested ~= "" and state.lootProfiles and state.lootProfiles[requested] or nil
    return requestedProfile
end

getShopProfileForDefinition = function(definition)
    if not definition then return nil end
    local requested = ZRZ.trim(definition.shopProfileId, 64)
    if requested ~= "" and state.shopProfiles and state.shopProfiles[requested] then
        return state.shopProfiles[requested]
    end
    return nil
end

runtimeShopState = function(runtime)
    runtime.shop = runtime.shop or {}
    runtime.shop.listings = runtime.shop.listings or {}
    runtime.shop.customPrices = runtime.shop.customPrices or {}
    return runtime.shop
end

-- Templates are copy sources only.  Every outpost keeps concrete profiles so
-- later edits affect that location alone; applying a template is an explicit
-- reset/copy operation rather than runtime inheritance.
materializeOutpostProfiles = function(targetState, forceReset, onlyOutpostId)
    if not targetState then return 0 end
    targetState.typeProfiles = targetState.typeProfiles or {}
    targetState.lootProfiles = targetState.lootProfiles or {}
    targetState.shopProfiles = targetState.shopProfiles or {}
    local changed = 0

    for outpostId, definition in pairs(targetState.definitions or {}) do
        if not onlyOutpostId or tostring(outpostId) == tostring(onlyOutpostId) then
            local typeId = string.lower(tostring(definition.type or ""))
            local templateType = targetState.typeProfiles[typeId] or {}
            local templateLoot = targetState.lootProfiles[typeId .. "_default"] or targetState.lootProfiles[typeId] or { items = {} }
            local templateShop = targetState.shopProfiles[typeId .. "_default"] or targetState.shopProfiles[typeId] or { prices = {} }
            local typeIdForOutpost = tostring(definition.id) .. "_type"
            local lootIdForOutpost = tostring(definition.id) .. "_loot"
            local shopIdForOutpost = tostring(definition.id) .. "_shop"
            local currentLoot = targetState.lootProfiles[ZRZ.trim(definition.lootProfileId, 64)]
            local hasLocalIds = ZRZ.trim(definition.typeProfileId, 64) == typeIdForOutpost
                and ZRZ.trim(definition.lootProfileId, 64) == lootIdForOutpost
                and ZRZ.trim(definition.shopProfileId, 64) == shopIdForOutpost
            local localMode = definition.lootConfigMode == "local"
            if not localMode and hasLocalIds and currentLoot and hasEnabledLootItems(currentLoot) then
                definition.lootConfigMode = "local"
                localMode = true
                changed = changed + 1
            end
            local needsCopy = forceReset == true or not localMode or not hasLocalIds or currentLoot == nil

            if needsCopy then
                local typeProfile = ZRZ.deepCopy(templateType)
                local lootProfile = ZRZ.deepCopy(templateLoot)
                local shopProfile = ZRZ.deepCopy(templateShop)
                typeProfile.id = typeIdForOutpost
                typeProfile.displayName = tostring(definition.name or definition.id)
                lootProfile.id = lootIdForOutpost
                lootProfile.displayName = tostring(definition.name or definition.id)
                lootProfile.items = lootProfile.items or {}
                shopProfile.id = shopIdForOutpost
                shopProfile.displayName = tostring(definition.name or definition.id)
                shopProfile.prices = shopProfile.prices or {}
                targetState.typeProfiles[typeIdForOutpost] = typeProfile
                targetState.lootProfiles[lootIdForOutpost] = lootProfile
                targetState.shopProfiles[shopIdForOutpost] = shopProfile
                definition.typeProfileId = typeIdForOutpost
                definition.lootProfileId = lootIdForOutpost
                definition.shopProfileId = shopIdForOutpost
                definition.lootConfigMode = "local"
                changed = changed + 1
            end
        end
    end
    return changed
end

local invalidLootItemWarnings = {}

local function isValidScriptItem(itemId)
    itemId = ZRZ.trim(itemId, 128)
    if itemId == "" then return false end
    local ok, scriptItem = pcall(function()
        return ScriptManager and ScriptManager.instance and ScriptManager.instance:FindItem(itemId) or nil
    end)
    return ok and scriptItem ~= nil
end

local function warnInvalidLootItem(itemId)
    itemId = ZRZ.trim(itemId, 128)
    if itemId == "" or invalidLootItemWarnings[itemId] then return end
    invalidLootItemWarnings[itemId] = true
    ZRZ.log("WARN", "Ignoring invalid outpost loot item: " .. tostring(itemId))
end

local function normalizedLootItems(profile)
    local rows = {}
    for _, entry in ipairs(profile and profile.items or {}) do
        local itemId = ZRZ.trim(entry and entry.itemId, 128)
        if itemId ~= "" and entry.enabled ~= false and isValidScriptItem(itemId) then
            rows[#rows + 1] = {
                itemId = itemId,
                chance = math.max(0, tonumber(entry.chance or entry.chancePercent) or 100),
                minAmount = math.max(1, math.floor(tonumber(entry.minAmount or entry.baseAmount) or 1)),
                maxAmount = math.max(1, math.floor(tonumber(entry.maxAmount or entry.baseAmount) or entry.minAmount or 1)),
                minLevel = math.max(1, math.floor(tonumber(entry.minLevel) or 1)),
                extraPerLevel = math.max(0, math.floor(tonumber(entry.extraPerLevel) or 0)),
            }
        elseif itemId ~= "" and entry.enabled ~= false then
            warnInvalidLootItem(itemId)
        end
    end
    table.sort(rows, function(a, b) return a.itemId < b.itemId end)
    return rows
end

local function allowedItemConfigForDefinition(definition, itemId)
    if not definition then return nil end
    itemId = ZRZ.trim(itemId, 128)
    if itemId == "" then return nil end
    for _, entry in ipairs(normalizedLootItems(getLootProfileForDefinition(definition))) do
        if entry.itemId == itemId then
            return entry
        end
    end
    return nil
end

local function itemAllowedInOutpost(definition, itemId)
    return allowedItemConfigForDefinition(definition, itemId) ~= nil
end

local function normalizeFuelUnitPrice(value)
    local amount = tonumber(value) or 0
    if amount <= 0 then return 0 end
    return math.floor((amount * 100) + 0.5) / 100
end

local function typeFuelPriceForDefinition(definition)
    local typeProfile = getTypeProfileForDefinition(definition) or {}
    local profilePrice = tonumber(typeProfile.fuelPricePerLiter)
    if profilePrice and profilePrice > 0 then
        return normalizeFuelUnitPrice(profilePrice)
    end
    local opts = ZRZ.getOutpostSandboxOptions()
    return normalizeFuelUnitPrice(opts.fuelPricePerLiter)
end

recalcInventory = function(runtime)
    if not runtime or not runtime.inventory then return end
    runtime.inventory.items = runtime.inventory.items or {}
    local normalized = {}
    local total = 0
    for _, entry in ipairs(runtime.inventory.items) do
        if type(entry) == "table" then
            local itemId = ZRZ.trim(entry.itemId, 128)
            local amount = math.max(0, math.floor(tonumber(entry.amount) or 0))
            if itemId ~= "" and amount > 0 and isValidScriptItem(itemId) then
                entry.itemId = itemId
                entry.amount = amount
                normalized[#normalized + 1] = entry
                total = total + amount
            elseif itemId ~= "" and amount > 0 then
                warnInvalidLootItem(itemId)
            end
        end
    end
    runtime.inventory.items = normalized
    runtime.inventory.totalItems = total
end

local function nextGeneratedEntryId(runtime)
    runtime.inventory = runtime.inventory or { items = {} }
    runtime.inventory.nextEntryId = math.floor(ZRZ.clamp(runtime.inventory.nextEntryId, 1, 2147483647, 1))
    local value = runtime.inventory.nextEntryId
    runtime.inventory.nextEntryId = value + 1
    return "entry:" .. tostring(value)
end

local function currentRealTimestamp()
    return getTimestampMs and getTimestampMs() or 0
end

local function resolveShopUnitPrice(definition, itemId)
    local profile = getShopProfileForDefinition(definition)
    if not profile then return 0 end
    local prices = profile.prices or {}
    local value = prices[itemId]
    return math.max(0, math.floor(tonumber(value) or 0))
end

local function currentUnitPriceForItem(runtime, definition, itemId)
    local shop = runtimeShopState(runtime)
    local customValue = shop.customPrices and shop.customPrices[itemId]
    if shop.allowPlayerPricing == true and customValue ~= nil then
        return math.max(0, math.floor(tonumber(customValue) or 0))
    end
    return resolveShopUnitPrice(definition, itemId)
end

local function addGeneratedInventoryEntry(runtime, itemId, amount, rarityRoll, worldHour, realTimestamp)
    if not runtime or not runtime.inventory then return false end
    recalcInventory(runtime)
    local freeSpace = math.max(0, math.floor((runtime.inventory.maxItems or 0) - (runtime.inventory.totalItems or 0)))
    if freeSpace <= 0 then return false end
    local grant = math.min(freeSpace, math.max(0, math.floor(tonumber(amount) or 0)))
    if grant <= 0 then return false end
    runtime.inventory.items[#runtime.inventory.items + 1] = {
        entryId = nextGeneratedEntryId(runtime),
        itemId = ZRZ.trim(itemId, 128),
        amount = grant,
        generatedAtWorldHour = worldHour,
        generatedAtRealTimestamp = realTimestamp,
        source = "generated",
        rarityRoll = tonumber(rarityRoll) or 0,
    }
    runtime.inventory.totalItems = (runtime.inventory.totalItems or 0) + grant
    return true
end

local function itemsPerCycleFor(definition, runtime, opts)
    local typeProfile = getTypeProfileForDefinition(definition) or {}
    local base = math.max(1, math.floor(tonumber(typeProfile.baseItemsPerCycle) or 1))
    local level = math.max(1, math.floor(tonumber(runtime.level) or 1))
    return base * level
end

cycleHoursFor = function(definition, opts)
    local typeProfile = getTypeProfileForDefinition(definition) or {}
    -- The sandbox value is the global default.  Old bundled profiles contained
    -- lootCycleHours = 12, which accidentally shadowed that default forever.
    -- A per-type value is now only an override when explicitly saved as one.
    local explicitOverride = tonumber(typeProfile.lootCycleHoursOverride)
    if explicitOverride then
        return math.max(1, explicitOverride)
    end

    -- Preserve intentional legacy custom values while letting the former
    -- bundled default (12) fall through to the sandbox setting.
    local legacyCustomValue = tonumber(typeProfile.lootCycleHours)
    if legacyCustomValue and legacyCustomValue ~= 12 then
        return math.max(1, legacyCustomValue)
    end

    return math.max(1, tonumber(opts.lootGenerationCycleGameHours) or 12)
end

syncLootCycleClock = function(runtime, definition, opts, worldHour)
    if not runtime then return false end
    runtime.loot = runtime.loot or {}
    local previousCycleHours = tonumber(runtime.loot.cycleHours)
    local nextCycleHours = cycleHoursFor(definition, opts)
    runtime.loot.cycleHours = nextCycleHours
    if previousCycleHours and previousCycleHours > 0
        and math.abs(previousCycleHours - nextCycleHours) > 0.000001
    then
        runtime.loot.lastGenerationWorldHour = worldHour or ZRZ.getWorldAgeHours()
        return true
    end
    return false
end

local function chooseWeightedLootItem(items, level)
    local eligible = {}
    local totalWeight = 0
    for _, entry in ipairs(items or {}) do
        local weight = math.max(0, tonumber(entry.chance) or 0)
        if level >= entry.minLevel and weight > 0 then
            totalWeight = totalWeight + weight
            eligible[#eligible + 1] = { entry = entry, upperBound = totalWeight }
        end
    end
    if totalWeight <= 0 then return nil, 0 end

    local roll = (ZombRand(0, 1000000) / 1000000) * totalWeight
    for _, candidate in ipairs(eligible) do
        if roll < candidate.upperBound then
            return candidate.entry, (roll / totalWeight) * 100
        end
    end
    return eligible[#eligible].entry, 100
end

local function quantityForLootEntry(entry, level)
    local bonus = math.max(0, math.floor(tonumber(entry.extraPerLevel) or 0)) * math.max(0, math.floor(tonumber(level) or 1) - 1)
    local minimum = math.max(1, math.floor(tonumber(entry.minAmount or entry.baseAmount) or 1)) + bonus
    local maximum = math.max(minimum, math.floor(tonumber(entry.maxAmount or entry.baseAmount) or minimum)) + bonus
    if maximum <= minimum then return minimum end
    return ZombRand(minimum, maximum + 1)
end

local function generateLootForCycle(definition, runtime, opts, worldHour, realTimestamp)
    local lootProfile = getLootProfileForDefinition(definition)
    local items = normalizedLootItems(lootProfile)
    if #items <= 0 then
        ZRZ.log("WARN", "Outpost " .. tostring(definition and definition.id or "?") .. " has no eligible local loot items.")
        return false
    end
    if not runtime or not runtime.inventory then return false end
    recalcInventory(runtime)
    if (runtime.inventory.totalItems or 0) >= (runtime.inventory.maxItems or 0) then return false end

    local budget = itemsPerCycleFor(definition, runtime, opts)
    local level = math.max(1, math.floor(tonumber(runtime.level) or 1))
    local changed = false
    for _ = 1, budget do
        if (runtime.inventory.totalItems or 0) >= (runtime.inventory.maxItems or 0) then break end
        local entry, rarityRoll = chooseWeightedLootItem(items, level)
        if not entry then break end
        local amount = quantityForLootEntry(entry, level)
        local granted = addGeneratedInventoryEntry(runtime, entry.itemId, amount, rarityRoll, worldHour, realTimestamp)
        if not granted then break end
        changed = true
    end
    return changed
end

local function processLootGenerationTick(definition, runtime, opts)
    if not definition or not runtime or runtime.status ~= "owned" then return false, false end
    local worldHour = ZRZ.getWorldAgeHours()
    runtime.loot = runtime.loot or {}
    if syncLootCycleClock(runtime, definition, opts, worldHour) then
        return false, true
    end
    if not runtime.loot.lastGenerationWorldHour or runtime.loot.lastGenerationWorldHour <= 0 then
        runtime.loot.lastGenerationWorldHour = worldHour
        return false, true
    end

    local elapsed = math.max(0, worldHour - runtime.loot.lastGenerationWorldHour)
    local cycles = math.floor(elapsed / runtime.loot.cycleHours)
    if cycles <= 0 then return false, false end

    -- Consume every expired cycle up front. Paused generators and full
    -- inventories therefore cannot bank production for later use.
    local firstCycleWorldHour = runtime.loot.lastGenerationWorldHour + runtime.loot.cycleHours
    runtime.loot.lastGenerationWorldHour = runtime.loot.lastGenerationWorldHour + (cycles * runtime.loot.cycleHours)

    local generatorState = runtime.lastSeenGeneratorState or "missing"
    if generatorState ~= "active" then return false, true end

    recalcInventory(runtime)
    local freeSpace = math.max(0, math.floor((runtime.inventory.maxItems or 0) - (runtime.inventory.totalItems or 0)))
    if freeSpace <= 0 then return false, true end

    local changed = false
    local realTimestamp = currentRealTimestamp()
    -- Each productive cycle grants at least one unit, so processing more
    -- cycles than the available space cannot affect the result.
    local cyclesToGenerate = math.min(cycles, freeSpace)
    for cycleIndex = 1, cyclesToGenerate do
        local generatedAtWorldHour = firstCycleWorldHour + ((cycleIndex - 1) * runtime.loot.cycleHours)
        if generateLootForCycle(definition, runtime, opts, generatedAtWorldHour, realTimestamp) then
            changed = true
        end
        recalcInventory(runtime)
        if (runtime.inventory.totalItems or 0) >= (runtime.inventory.maxItems or 0) then
            break
        end
    end
    return changed, true
end

local function removeInventoryAmount(runtime, itemId, requestedAmount)
    if not runtime or not runtime.inventory then return 0 end
    recalcInventory(runtime)
    local remaining = math.max(0, math.floor(tonumber(requestedAmount) or 0))
    if remaining <= 0 then return 0 end
    local removed = 0
    local kept = {}
    for _, entry in ipairs(runtime.inventory.items or {}) do
        if ZRZ.trim(entry.itemId, 128) == itemId and remaining > 0 then
            local take = math.min(entry.amount, remaining)
            entry.amount = entry.amount - take
            remaining = remaining - take
            removed = removed + take
        end
        if entry.amount > 0 then
            kept[#kept + 1] = entry
        end
    end
    runtime.inventory.items = kept
    recalcInventory(runtime)
    return removed
end

local function addShopListing(runtime, definition, itemId, amount, createdBy)
    if not runtime or not runtime.shop or not itemAllowedInOutpost(definition, itemId) then return false end
    local shop = runtimeShopState(runtime)
    local unitPrice = currentUnitPriceForItem(runtime, definition, itemId)
    for _, listing in ipairs(runtime.shop.listings) do
        if listing.itemId == itemId and math.floor(tonumber(listing.unitPrice) or 0) == unitPrice then
            listing.amount = math.floor(tonumber(listing.amount) or 0) + amount
            return true
        end
    end
    shop.nextListingId = math.floor(ZRZ.clamp(shop.nextListingId, 1, 2147483647, 1))
    local listingId = "listing:" .. tostring(shop.nextListingId)
    shop.nextListingId = shop.nextListingId + 1
    shop.listings[#shop.listings + 1] = {
        listingId = listingId,
        itemId = itemId,
        amount = amount,
        unitPrice = unitPrice,
        ownerOutpostId = definition.id,
        createdBy = createdBy,
        createdAt = currentRealTimestamp(),
    }
    return true
end

local function playerInsideOutpost(player, definition)
    if not player or not definition then return false end
    return ZRZ.zoneContains(definition, player:getX(), player:getY(), player:getZ())
end

local function getBankBridge()
    local bridge = SurvivorShop and SurvivorShop.ServerBridge or nil
    if not bridge then return nil end
    if not bridge.debitBalanceForKey or not bridge.creditBalanceForKey then return nil end
    return bridge
end

local function roundMoney(value)
    local amount = tonumber(value) or 0
    if amount <= 0 then return 0 end
    return math.floor((amount * 100) + 0.5) / 100
end

-- Survivor Shop stores bank balances as whole currency units: its bridge
-- floors every debit/credit.  Fuel reservations must therefore use the same
-- rounding rule, otherwise a decimal reservation can be approved locally but
-- debit $0 (or refund the wrong amount) in Survivor Shop.
local function roundBankMoney(value)
    local amount = tonumber(value) or 0
    if amount <= 0 then return 0 end
    local rounded = math.floor(amount + 0.5)
    return math.max(1, rounded)
end

local function bankOperationSucceeded(result)
    return result == true or (type(result) == "table" and result[1] == true)
end

local function prepareBankAccountForPlayer(bridge, player, accountKey)
    if not bridge or not player then return end
    if bridge.registerPlayerAccount then
        pcall(function() bridge.registerPlayerAccount(player) end)
    end
    if bridge.sendBankSnapshot then
        pcall(function() bridge.sendBankSnapshot(player, false) end)
    elseif bridge.notifyBankAccount and accountKey then
        pcall(function() bridge.notifyBankAccount(accountKey) end)
    end
end

local function getBankAvailableBalance(bridge, accountKey)
    if not bridge or not bridge.getBalances or not bridge.getBalanceForKey or not accountKey then return nil end
    local okBalances, balances = pcall(function() return bridge.getBalances() end)
    if not okBalances or not balances then return nil end
    local okBalance, balance = pcall(function() return bridge.getBalanceForKey(balances, accountKey) end)
    if not okBalance then return nil end
    return math.max(0, roundMoney(balance))
end

local function debitBankAccount(bridge, accountKey, amount)
    amount = roundBankMoney(amount)
    if amount <= 0 then return true end
    if not bridge or not bridge.debitBalanceForKey or not accountKey then return false end
    local ok, result = pcall(function() return bridge.debitBalanceForKey(accountKey, amount) end)
    return ok and bankOperationSucceeded(result)
end

local function creditBankAccount(bridge, accountKey, amount)
    amount = roundBankMoney(amount)
    if amount <= 0 then return true end
    if not bridge or not bridge.creditBalanceForKey or not accountKey then return false end
    local ok, result = pcall(function() return bridge.creditBalanceForKey(accountKey, amount) end)
    return ok and result ~= nil
end

local function refundBankReservation(bridge, accountKey, amount)
    amount = math.max(0, roundMoney(amount))
    if amount <= 0 then return true end
    if not creditBankAccount(bridge, accountKey, amount) then
        ZRZ.log("ERROR", "Falha ao reembolsar reserva bancaria de " .. tostring(amount) .. " para " .. tostring(accountKey))
        return false
    end
    if bridge.notifyBankAccount then pcall(function() bridge.notifyBankAccount(accountKey) end) end
    return true
end

-- Physical-cash (Base.Money) fallback for fuel billing, mirroring Survivor
-- Shop's own fuel economy. Uses the cash helpers Survivor Shop exposes on
-- the shared bridge (SurvivorShop.ServerBridge.countCashInInventory /
-- takeCashFromInventory / giveCashToPlayer).
local function getCashAvailable(bridge, player)
    if not bridge or not bridge.countCashInInventory or not player then return 0 end
    local ok, count = pcall(bridge.countCashInInventory, player)
    if not ok then return 0 end
    return math.max(0, math.floor(tonumber(count) or 0))
end

local function takeCashFromPlayer(bridge, player, amount)
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    if amount <= 0 then return 0 end
    if not bridge or not bridge.takeCashFromInventory or not player then return 0 end
    local ok, taken = pcall(bridge.takeCashFromInventory, player, amount)
    if not ok then return 0 end
    return math.max(0, math.floor(tonumber(taken) or 0))
end

local function giveCashToPlayer(bridge, player, amount)
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    if amount <= 0 then return true end
    if not bridge or not bridge.giveCashToPlayer or not player then return false end
    return pcall(bridge.giveCashToPlayer, player, amount)
end

local function getFuelSessionKey(player)
    return H.usernameOf(player)
end

local function clearFuelSessionForPlayer(player)
    local key = getFuelSessionKey(player)
    removeFuelSessionRecord(key)
end

local function getVehiclePartById(vehicleId, partId)
    if not vehicleId or not partId then return nil, nil end
    local vehicle = getVehicleById(vehicleId)
    if not vehicle then return nil, nil end
    local part = vehicle:getPartById(partId)
    if not part then return vehicle, nil end
    return vehicle, part
end

local function findFuelPumpObjectAt(x, y, z, expectedObjectIndex)
    if x == nil or y == nil or z == nil then return nil end
    local cell = getCell()
    if not cell then return nil end
    local square = cell:getGridSquare(math.floor(x), math.floor(y), math.floor(z))
    if not square then return nil end
    local objects = square:getObjects()
    if not objects then return nil end

    local requestedIndex = tonumber(expectedObjectIndex)
    if requestedIndex and requestedIndex >= 0 and requestedIndex < objects:size() then
        local requested = objects:get(math.floor(requestedIndex))
        local ok, amount = pcall(function() return tonumber(requested:getPipedFuelAmount()) end)
        if ok and amount and amount > 0 then return requested end
    end

    local bestObject, bestAmount = nil, 0
    for index = 0, objects:size() - 1 do
        local obj = objects:get(index)
        local okAmount, amount = pcall(function() return tonumber(obj:getPipedFuelAmount()) end)
        if okAmount and amount and amount > bestAmount then
            bestObject, bestAmount = obj, amount
        end
    end
    return bestObject
end

local function positionsNear(x1, y1, z1, x2, y2, z2, maxDistance)
    if x1 == nil or y1 == nil or z1 == nil or x2 == nil or y2 == nil or z2 == nil then return false end
    if math.floor(z1) ~= math.floor(z2) then return false end
    return distance(x1, y1, x2, y2) <= maxDistance
end

local function fuelPricingEnabledForDefinition(definition)
    if not definition then return false end
    if definition.fuelPricingEnabled == true then return true end
    local typeProfile = getTypeProfileForDefinition and getTypeProfileForDefinition(definition) or nil
    return typeProfile and typeProfile.fuelPricingEnabled == true or false
end

local function findFuelOutpostForPosition(x, y, z)
    local definition = ZRZ.findOutpostDefinitionAt(state and state.definitions or {}, x, y, z)
    if not definition or not fuelPricingEnabledForDefinition(definition) then return nil, nil end
    local runtime = state and state.outposts and state.outposts[definition.id] or nil
    if not runtime or runtime.status ~= "owned" or not runtime.ownerFactionId then return nil, nil end
    return definition, runtime
end

local function normalizeTreasurerUsers(runtime)
    runtime.treasurerUsers = runtime.treasurerUsers or {}
    local input = runtime.treasurerUsers
    local normalized = {}
    local out = {}
    if input.size and input.get then
        for index = 0, input:size() - 1 do
            local name = ZRZ.trim(input:get(index), 64)
            if name ~= "" then
                local lower = string.lower(name)
                if not normalized[lower] then
                    normalized[lower] = true
                    out[#out + 1] = name
                end
            end
        end
    else
        for _, value in pairs(input) do
            local name = ZRZ.trim(value, 64)
            if name ~= "" then
                local lower = string.lower(name)
                if not normalized[lower] then
                    normalized[lower] = true
                    out[#out + 1] = name
                end
            end
        end
    end
    table.sort(out, function(a, b) return string.lower(a) < string.lower(b) end)
    runtime.treasurerUsers = out
    return out
end

local function isTreasurerUser(runtime, username)
    if not runtime or not username then return false end
    local lower = string.lower(tostring(username))
    for _, value in ipairs(normalizeTreasurerUsers(runtime)) do
        if string.lower(tostring(value)) == lower then
            return true
        end
    end
    return false
end

local function canDistributeTreasury(player, runtime, factionInfo)
    if not player or not runtime or not factionInfo then return false end
    if ZRZ.Outposts and ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.isFounder and ZRZ.Outposts.Faction.isFounder(player, factionInfo) then
        return true
    end
    return isTreasurerUser(runtime, H.usernameOf(player))
end

local function resolveBankAccountKeyForUsername(username, bridge)
    bridge = bridge or getBankBridge()
    if not bridge then return nil end
    username = ZRZ.trim(username, 64)
    if username == "" then return nil end
    local info = bridge.resolveAccountByName and bridge.resolveAccountByName(username) or nil
    if info and info.key and tostring(info.key) ~= "" then
        return tostring(info.key), info
    end
    return nil, nil
end

-- Survivor Shop has used both Steam and username account keys across its
-- versions.  A player whose historical balance remains under `user:<name>`
-- must not appear bankrupt merely because the current server exposes a Steam
-- key.  Use the legacy key only when it demonstrably holds enough money; the
-- current key always remains the default.
local function resolvePlayerBankAccountForCharge(player, bridge, requiredAmount)
    if not player or not bridge or not SurvivorShop or not SurvivorShop.getAccountKey then return nil, nil end
    local primaryKey = SurvivorShop.getAccountKey(player)
    if not primaryKey or tostring(primaryKey) == "" then return nil, nil end
    primaryKey = tostring(primaryKey)
    prepareBankAccountForPlayer(bridge, player, primaryKey)

    local primaryBalance = getBankAvailableBalance(bridge, primaryKey)
    requiredAmount = math.max(0, roundMoney(requiredAmount))
    if primaryBalance == nil or primaryBalance >= requiredAmount then
        return primaryKey, primaryBalance
    end

    local username = ZRZ.trim(H.usernameOf(player), 64)
    local candidates, seen = {}, { [primaryKey] = true }
    local function addCandidate(key)
        key = tostring(key or "")
        if key ~= "" and not seen[key] then
            seen[key] = true
            candidates[#candidates + 1] = key
        end
    end

    -- Some dedicated-server sessions briefly expose getSteamIDString() as
    -- "0" after login, even though getSteamID() already has the stable ID.
    -- Com o RZ_AccountLookup (Storm) a chave steam: ja vem resolvida em primaryKey;
    -- a chave crua com perda poderia ser de outro SteamID, entao so entra sem ele.
    local okSteam, numericSteamId = pcall(function() return player:getSteamID() end)
    if not RZ_SteamIdForKey and okSteam and numericSteamId and tostring(numericSteamId) ~= "0" then
        addCandidate("steam:" .. tostring(numericSteamId))
    end
    if username ~= "" then addCandidate("user:" .. username) end

    -- Finally inspect the Survivor Shop account directory through its public
    -- bridge.  This recovers persistent legacy keys without trusting a client
    -- supplied key or selecting somebody else's balance.
    local balanceStore = nil
    if bridge.getBalances then
        local okBalances, result = pcall(function() return bridge.getBalances() end)
        if okBalances then balanceStore = result end
    end
    local balanceMap = balanceStore and balanceStore.balances or nil
    if username ~= "" and type(balanceMap) == "table" and bridge.getKnownNameForKey then
        for key in pairs(balanceMap) do
            local okName, knownName = pcall(function() return bridge.getKnownNameForKey(key, "") end)
            if okName and string.lower(ZRZ.trim(knownName, 64)) == string.lower(username) then
                addCandidate(key)
            end
        end
    end

    for _, candidateKey in ipairs(candidates) do
        local candidateBalance = getBankAvailableBalance(bridge, candidateKey)
        if candidateBalance ~= nil and candidateBalance >= requiredAmount then
            ZRZ.log("WARN", "Resolved Survivor Shop account fallback for " .. username
                .. ": " .. primaryKey .. " -> " .. candidateKey)
            return candidateKey, candidateBalance
        end
    end
    return primaryKey, primaryBalance
end

local function findListing(runtime, listingId)
    if not runtime or not runtime.shop or not runtime.shop.listings then return nil, nil end
    for index, listing in ipairs(runtime.shop.listings) do
        if tostring(listing.listingId or "") == tostring(listingId or "") then
            return listing, index
        end
    end
    return nil, nil
end

local function removeListingAt(runtime, index)
    if not runtime or not runtime.shop or not runtime.shop.listings or not index then return end
    table.remove(runtime.shop.listings, index)
end

local function removeItemsFromPlayerInventory(player, items)
    if not player or not items then return end
    local inv = player:getInventory()
    if not inv then return end
    for index = #items, 1, -1 do
        local item = items[index]
        if item then
            pcall(function()
                inv:Remove(item)
                if sendRemoveItemFromContainer then
                    sendRemoveItemFromContainer(inv, item)
                end
            end)
        end
    end
end

local function giveItemsToPlayerTracked(player, itemId, amount)
    if not player or amount <= 0 then return 0, {} end
    local inventory = player:getInventory()
    if not inventory then return 0, {} end
    local created = {}
    local given = 0
    for _ = 1, amount do
        local ok, item = pcall(function() return inventory:AddItem(itemId) end)
        if ok and item then
            created[#created + 1] = item
            given = given + 1
        else
            break
        end
    end

    -- On a dedicated server AddItem mutates the authoritative container, but
    -- remote clients only see the new item after the vanilla container packet.
    local synced = {}
    for _, item in ipairs(created) do
        local okSync = type(sendAddItemToContainer) == "function" and pcall(function()
            sendAddItemToContainer(inventory, item)
        end)
        if not okSync then
            for index = #created, 1, -1 do
                pcall(function() inventory:Remove(created[index]) end)
            end
            for index = #synced, 1, -1 do
                pcall(function()
                    if sendRemoveItemFromContainer then
                        sendRemoveItemFromContainer(inventory, synced[index])
                    end
                end)
            end
            return 0, {}
        end
        synced[#synced + 1] = item
    end
    return given, created
end

local function claimOutpost(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Os postos avancados estao desativados")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end
    if runtime.status ~= "free" or runtime.ownerFactionId then
        reject(player, "outpost_already_owned", "Este posto avancado ja foi reivindicado")
        return
    end

    -- Admin claim: no distance, zombie, faction-limit or generator checks;
    -- the outpost runs as if its generator were always on.
    local adminClaim = args and args.adminClaim == true
    if adminClaim and not H.isStaff(player) then
        reject(player, "admin_required")
        return
    end

    local factionInfo = ZRZ.Outposts and ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.resolvePlayerFaction and ZRZ.Outposts.Faction.resolvePlayerFaction(player) or nil
    if not factionInfo then
        reject(player, "faction_required", "O jogador precisa pertencer a uma faccao")
        return
    end

    local opts = ZRZ.getOutpostSandboxOptions()
    local generator, gx, gy, gz = nil, nil, nil, nil
    if not adminClaim then
        local outpostCap = ZRZ.outpostsAllowedPerFaction(opts)
        if outpostCap > 0 and getOwnedOutpostCountForFaction(factionInfo.id) >= outpostCap then
            reject(player, "outpost_limit_reached", ZRZ.outpostLimitText(outpostCap), { outpostCap })
            return
        end

        local px = player:getX()
        local py = player:getY()
        local pz = player:getZ()
        if not ZRZ.zoneContains(definition, px, py, pz) then
            reject(player, "player_not_in_outpost", "O jogador nao esta dentro da area do posto avancado")
            return
        end

        local captureRadius = definition.captureRadius or 25
        local d = distance(px, py, definition.center.x, definition.center.y)
        if pz ~= definition.center.z or d > captureRadius then
            reject(player, "player_too_far", "O jogador esta muito longe do centro do posto avancado")
            return
        end

        local zombieCount = countZombiesAroundOutpost(definition)
        if zombieCount > 0 then
            reject(player, "outpost_not_clear", "Ainda ha zumbis no local: " .. tostring(zombieCount))
            return
        end

        local generatorState
        generator, generatorState = findNearbyGenerator(definition, definition.generatorRadius or 20)
        if generatorState ~= "active" then
            reject(player, "generator_required", (GENERATOR_STATE_REASONS[generatorState] or "Nao ha gerador ativo e abastecido por perto")
                .. " (raio de " .. tostring(definition.generatorRadius or 20) .. " tiles do centro)")
            return
        end

        gx, gy, gz = getObjectSquarePosition(generator)
    end
    runtime.status = "owned"
    runtime.ownerFactionId = factionInfo.id
    runtime.ownerFactionNameCached = factionInfo.name
    runtime.founderUser = factionInfo.founder or H.usernameOf(player)
    runtime.treasurerUsers = {}
    runtime.generator = {
        linked = gx ~= nil,
        x = gx,
        y = gy,
        z = gz,
        objectId = nil,
        state = "active",
        desiredActive = true,
        adminPowered = adminClaim or nil,
    }
    runtime.lastSeenGeneratorState = "active"
    runtime.lastPenaltyMode = "base"
    runtime.level = 1
    runtime.degradationMax = levelDecayMax(1, opts)
    runtime.degradationCurrent = runtime.degradationMax
    runtime.lastRealTimestamp = getTimestampMs and getTimestampMs() or 0
    runtime.lastWorldAgeHours = ZRZ.getWorldAgeHours()
    runtime.contest.open = false
    runtime.loot.cycleHours = cycleHoursFor(definition, opts)
    runtime.loot.lastGenerationWorldHour = runtime.lastWorldAgeHours
    local shopProfile = getShopProfileForDefinition(definition)
    if runtime.shop and shopProfile then
        runtimeShopState(runtime).allowPlayerPricing = shopProfile.allowPlayerPricing == true
    end
    getFactionRuntime(factionInfo.id, true)
    commit(adminClaim and "admin_claim" or "claim", player, outpostId, factionInfo.name)
    broadcastFactionUpdate(factionInfo.id)
    if adminClaim then
        info(player, "Posto avancado reivindicado pelo admin (sem gerador): " .. tostring(definition.name))
    else
        info(player, "Posto avancado reivindicado: " .. tostring(definition.name))
    end
end

local function replaceGenerator(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Os postos avancados estao desativados")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end

    -- Staff may re-link the generator of any claimed outpost (e.g. after a
    -- map wipe removed it), without belonging to the owning faction.
    local allowed = canPlayerManageOutpost(player, runtime)
    if not allowed and H.isStaff(player) and runtime.status == "owned" and runtime.ownerFactionId then
        allowed = true
    end
    if not allowed then
        reject(player, "not_outpost_owner", "O jogador nao pode gerenciar este posto avancado")
        return
    end
    if isAdminPowered(runtime) then
        reject(player, "generator_admin_powered", "Este posto foi reivindicado pelo admin e nao precisa de gerador")
        return
    end

    -- Deliberately accepts an idle or empty generator: requiring it to be
    -- running first is what used to strand an outpost whose generator was
    -- destroyed.  The outpost simply reports the real state, and
    -- reconcileGeneratorDesiredState() starts it once it is plugged and fuelled.
    local generator, generatorState = findNearbyGenerator(definition, definition.generatorRadius or 20)
    if not generator then
        reject(player, "generator_required", GENERATOR_STATE_REASONS.missing
            .. " (raio de " .. tostring(definition.generatorRadius or 20) .. " tiles do centro)")
        return
    end

    local gx, gy, gz = getObjectSquarePosition(generator)
    if gx == nil or gy == nil or gz == nil then
        reject(player, "generator_required", "Nao foi possivel localizar a posicao do gerador")
        return
    end
    runtime.generator = {
        linked = true,
        x = gx,
        y = gy,
        z = gz,
        objectId = nil,
        state = generatorState,
        desiredActive = true,
    }
    runtime.lastSeenGeneratorState = generatorState
    commit("replace_generator", player, outpostId, H.usernameOf(player))
    if generatorState == "active" then
        info(player, "Gerador vinculado e ativo: " .. tostring(definition.name))
    else
        info(player, "Gerador vinculado (" .. tostring(GENERATOR_STATE_REASONS[generatorState] or generatorState)
            .. "). O posto so gera itens com o gerador ligado.")
    end
end

local function setOutpostGeneratorActive(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Os postos avancados estao desativados")
        return
    end
    if type(args and args.active) ~= "boolean" then
        reject(player, "invalid_generator_state", "Estado do gerador invalido")
        return
    end

    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end
    if runtime.status ~= "owned" or not runtime.ownerFactionId then
        reject(player, "outpost_not_owned", "O posto avancado nao possui uma faccao dona")
        return
    end
    local allowed = canPlayerManageOutpost(player, runtime) or H.isStaff(player)
    if not allowed then
        reject(player, "not_outpost_owner", "Somente a faccao dona pode controlar este gerador")
        return
    end
    if not runtime.generator or not runtime.generator.linked then
        reject(player, "generator_not_linked", "O posto nao possui gerador vinculado")
        return
    end

    local generator, observed = findGeneratorObjectAt(runtime)
    if not observed then
        reject(player, "generator_not_loaded", "O gerador vinculado nao esta carregado")
        return
    end
    if not generator then
        reject(player, "generator_missing", "O gerador vinculado nao foi encontrado")
        return
    end
    local gx, gy, gz = getObjectSquarePosition(generator)
    if gx == nil or gy == nil or gz == nil
        or math.floor(player:getZ()) ~= gz
        or distance(player:getX(), player:getY(), gx, gy) > 3
    then
        reject(player, "player_too_far", "O jogador esta muito longe do gerador vinculado")
        return
    end

    local desired = args.active == true
    if desired and (getGeneratorFuel(generator) <= 0 or generatorCondition(generator) <= 0 or not generatorIsConnected(generator)) then
        reject(player, "generator_unavailable", "O gerador precisa estar conectado, abastecido e em boas condicoes")
        return
    end
    if not setGeneratorActivated(generator, desired) then
        reject(player, "generator_toggle_failed", "Falha ao alterar o estado do gerador")
        return
    end

    runtime.generator.desiredActive = desired
    runtime.generator.state = desired and "active" or "inactive"
    runtime.lastSeenGeneratorState = runtime.generator.state
    commit(desired and "activate_generator" or "deactivate_generator", player, outpostId, H.usernameOf(player))
    if desired then
        info(player, "Gerador do posto ligado.")
    else
        info(player, "Gerador desligado: o outpost nao vai gerar loot enquanto ele permanecer desligado.")
    end
end

local function withdrawOutpostItem(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local itemId = ZRZ.trim(args and args.itemId, 128)
    local requestedAmount = math.max(1, math.floor(tonumber(args and args.amount) or 1))
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end
    local allowed = canPlayerManageOutpost(player, runtime)
    if not allowed then
        reject(player, "not_outpost_owner", "Player cannot manage this outpost")
        return
    end
    if not playerInsideOutpost(player, definition) then
        reject(player, "player_not_in_outpost", "Player is not inside the outpost area")
        return
    end
    recalcInventory(runtime)
    local available = 0
    for _, entry in ipairs(runtime.inventory.items or {}) do
        if entry.itemId == itemId then
            available = available + math.floor(tonumber(entry.amount) or 0)
        end
    end
    if available <= 0 then
        reject(player, "item_not_found", "Item indisponivel no inventario do posto")
        return
    end
    local grantAmount = math.min(requestedAmount, available)
    local given = 0
    local created = nil
    given, created = giveItemsToPlayerTracked(player, itemId, grantAmount)
    if given <= 0 then
        reject(player, "inventory_receive_failed", "Falha ao adicionar item ao inventario do jogador")
        return
    end
    removeInventoryAmount(runtime, itemId, given)
    commit("withdraw_item", player, outpostId, itemId .. ":" .. tostring(given))
    if given < grantAmount then
        info(player, "Retirada parcial: " .. tostring(given) .. "x " .. tostring(itemId))
    else
        info(player, "Retirado: " .. tostring(given) .. "x " .. tostring(itemId))
    end
end

local function sendOutpostItemToShop(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local itemId = ZRZ.trim(args and args.itemId, 128)
    local requestedAmount = math.max(1, math.floor(tonumber(args and args.amount) or 1))
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end
    local allowed = canPlayerManageOutpost(player, runtime)
    if not allowed then
        reject(player, "not_outpost_owner", "Player cannot manage this outpost")
        return
    end
    if not playerInsideOutpost(player, definition) then
        reject(player, "player_not_in_outpost", "Player is not inside the outpost area")
        return
    end
    recalcInventory(runtime)
    local available = 0
    for _, entry in ipairs(runtime.inventory.items or {}) do
        if entry.itemId == itemId then
            available = available + math.floor(tonumber(entry.amount) or 0)
        end
    end
    if available <= 0 then
        reject(player, "item_not_found", "Item not available in the outpost inventory")
        return
    end
    if not itemAllowedInOutpost(definition, itemId) then
        reject(player, "item_not_sellable", "Apenas itens configurados no respawn do posto podem ser vendidos aqui")
        return
    end
    local moved = removeInventoryAmount(runtime, itemId, math.min(requestedAmount, available))
    if moved <= 0 then
        reject(player, "item_move_failed", "Falha ao mover item para a loja")
        return
    end
    if not addShopListing(runtime, definition, itemId, moved, H.usernameOf(player)) then
        addGeneratedInventoryEntry(runtime, itemId, moved, 0, ZRZ.getWorldAgeHours(), currentRealTimestamp())
        reject(player, "item_move_failed", "Failed to move item to shop")
        return
    end
    commit("send_item_to_shop", player, outpostId, itemId .. ":" .. tostring(moved))
    info(player, "Enviado para a loja: " .. tostring(moved) .. "x " .. tostring(itemId))
end

local function buyOutpostListing(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local listingId = ZRZ.trim(args and args.listingId, 96)
    local requestedAmount = math.max(1, math.floor(tonumber(args and args.amount) or 1))
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end
    if not playerInsideOutpost(player, definition) then
        reject(player, "player_not_in_outpost", "Player is not inside the outpost area")
        return
    end
    local listing, listingIndex = findListing(runtime, listingId)
    if not listing then
        reject(player, "listing_not_found", "Anuncio nao encontrado")
        return
    end
    local available = math.max(0, math.floor(tonumber(listing.amount) or 0))
    if available <= 0 then
        reject(player, "listing_empty", "O anuncio nao tem estoque")
        return
    end
    local quantity = math.min(requestedAmount, available)
    -- The owner's price policy: faction members pay less, outsiders more.
    -- Same function the shop window uses, so what is shown is what is charged.
    local isMember = canPlayerManageOutpost(player, runtime) == true
    local unitPrice = ZRZ.outpostEffectiveUnitPrice(listing.unitPrice, runtime.shop, isMember)
    local totalPrice = unitPrice * quantity
    local bridge = getBankBridge()
    if not bridge or not SurvivorShop or not SurvivorShop.getAccountKey then
        reject(player, "bank_bridge_missing", "Survivor Shop bank bridge is not available")
        return
    end

    local buyerKey, availableBalance = resolvePlayerBankAccountForCharge(player, bridge, totalPrice)
    if not buyerKey then
        reject(player, "bank_account_missing")
        return
    end
    if availableBalance ~= nil and availableBalance < totalPrice then
        ZRZ.log("WARN", "Saldo insuficiente na compra do posto: account=" .. tostring(buyerKey)
            .. " balance=" .. tostring(availableBalance) .. " required=" .. tostring(totalPrice))
        reject(player, "insufficient_bank_funds", "Saldo bancario insuficiente")
        return
    end
    if not debitBankAccount(bridge, buyerKey, totalPrice) then
        ZRZ.log("WARN", "Falha ao debitar compra do banco " .. tostring(buyerKey)
            .. " valor=" .. tostring(totalPrice)
            .. " saldo=" .. tostring(availableBalance == nil and "unknown" or availableBalance))
        reject(player, "insufficient_bank_funds", "Saldo bancario insuficiente")
        return
    end

    local given, created = giveItemsToPlayerTracked(player, listing.itemId, quantity)
    if given ~= quantity then
        removeItemsFromPlayerInventory(player, created)
        if totalPrice > 0 then refundBankReservation(bridge, buyerKey, totalPrice) end
        reject(player, "inventory_receive_failed")
        return
    end

    listing.amount = available - quantity
    if listing.amount <= 0 then
        removeListingAt(runtime, listingIndex)
    end
    runtime.treasuryBalance = roundMoney((tonumber(runtime.treasuryBalance) or 0) + totalPrice)
    runtime.treasuryEarned = roundMoney((tonumber(runtime.treasuryEarned) or 0) + totalPrice)
    commit("buy_listing", player, outpostId, tostring(listing.itemId) .. ":" .. tostring(quantity))
    if bridge.notifyBankAccount then
        bridge.notifyBankAccount(buyerKey)
    end
    info(player, nil, "UI_ZRZ_Server_purchase_complete", { tostring(quantity), tostring(listing.itemId) })
    -- Whoever serves the counter thanks the customer (ZRZ_OutpostNPCServer).
    if ZRZ.Outposts.NPC and ZRZ.Outposts.NPC.onPurchase then
        local okThanks, errThanks = pcall(ZRZ.Outposts.NPC.onPurchase, player, outpostId)
        if not okThanks then ZRZ.log("ERROR", "outpost NPC purchase line: " .. tostring(errThanks)) end
    end
end

local function setOutpostTreasurer(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local targetUser = ZRZ.trim(args and args.username, 64)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end
    local allowed, factionInfo = canPlayerManageOutpost(player, runtime)
    if not allowed or not factionInfo then
        reject(player, "not_outpost_owner", "Player cannot manage this outpost")
        return
    end
    if not ZRZ.Outposts.Faction.isFounder or not ZRZ.Outposts.Faction.isFounder(player, factionInfo) then
        reject(player, "founder_required", "Apenas o fundador da faccao pode gerenciar tesoureiros")
        return
    end
    if targetUser == "" then
        reject(player, "invalid_username", "O nome do tesoureiro e obrigatorio")
        return
    end
    local members = ZRZ.Outposts.Faction.getMemberUsernames and ZRZ.Outposts.Faction.getMemberUsernames(runtime.ownerFactionId) or {}
    local isMember = false
    for _, username in ipairs(members) do
        if string.lower(username) == string.lower(targetUser) then
            isMember = true
            break
        end
    end
    if not isMember then
        reject(player, "member_required", "O tesoureiro precisa ser um membro atual da faccao")
        return
    end
    normalizeTreasurerUsers(runtime)
    local removed = false
    for index = #runtime.treasurerUsers, 1, -1 do
        if string.lower(runtime.treasurerUsers[index]) == string.lower(targetUser) then
            table.remove(runtime.treasurerUsers, index)
            removed = true
        end
    end
    if not removed then
        runtime.treasurerUsers[#runtime.treasurerUsers + 1] = targetUser
        table.sort(runtime.treasurerUsers, function(a, b) return string.lower(a) < string.lower(b) end)
    end
    commit(removed and "remove_treasurer" or "add_treasurer", player, outpostId, targetUser)
    info(player, (removed and "Tesoureiro removido: " or "Tesoureiro adicionado: ") .. targetUser)
end

local function setOutpostItemPrice(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local itemId = ZRZ.trim(args and args.itemId, 128)
    local unitPrice = math.max(0, math.floor(tonumber(args and args.unitPrice) or -1))
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end
    local allowed = canPlayerManageOutpost(player, runtime)
    if not allowed then
        reject(player, "not_outpost_owner", "Player cannot manage this outpost")
        return
    end
    if not playerInsideOutpost(player, definition) then
        reject(player, "player_not_in_outpost", "Player is not inside the outpost area")
        return
    end
    if itemId == "" or unitPrice < 0 then
        reject(player, "invalid_price_request", "Item e preco sao obrigatorios")
        return
    end
    if not itemAllowedInOutpost(definition, itemId) then
        reject(player, "item_not_sellable", "Este item nao esta configurado para este posto")
        return
    end
    local shop = runtimeShopState(runtime)
    if shop.allowPlayerPricing ~= true then
        reject(player, "player_pricing_disabled", "A definicao de preco pela faccao esta desativada neste posto")
        return
    end
    shop.customPrices[itemId] = unitPrice
    for _, listing in ipairs(shop.listings or {}) do
        if listing.itemId == itemId then
            listing.unitPrice = unitPrice
        end
    end
    commit("set_item_price", player, outpostId, itemId .. ":$" .. tostring(unitPrice))
    info(player, "Preco do item atualizado: " .. tostring(itemId))
end

function ensureAdminProfileIds(definition)
    local changed = false
    local typeProfileId = ZRZ.trim(definition.typeProfileId, 64)
    if typeProfileId == "" then
        typeProfileId = tostring(definition.id) .. "_type"
        definition.typeProfileId = typeProfileId
        changed = true
    end
    local lootProfileId = ZRZ.trim(definition.lootProfileId, 64)
    if lootProfileId == "" then
        lootProfileId = tostring(definition.id) .. "_loot"
        definition.lootProfileId = lootProfileId
        changed = true
    end
    local shopProfileId = ZRZ.trim(definition.shopProfileId, 64)
    if shopProfileId == "" then
        shopProfileId = tostring(definition.id) .. "_shop"
        definition.shopProfileId = shopProfileId
        changed = true
    end
    return typeProfileId, lootProfileId, shopProfileId, changed
end

function pruneShopStateForDefinition(runtime, definition)
    local allowed = {}
    for _, entry in ipairs(normalizedLootItems(getLootProfileForDefinition(definition))) do
        allowed[entry.itemId] = true
    end
    local shop = runtimeShopState(runtime)
    for itemId in pairs(shop.customPrices or {}) do
        if not allowed[itemId] then
            shop.customPrices[itemId] = nil
        end
    end
    local kept = {}
    for _, listing in ipairs(shop.listings or {}) do
        if allowed[tostring(listing.itemId or "")] then
            kept[#kept + 1] = listing
        end
    end
    shop.listings = kept
end

function validateLootConfigItems(items)
    for _, source in ipairs(type(items) == "table" and items or {}) do
        local itemId = ZRZ.trim(source and source.itemId, 128)
        if itemId ~= "" and not isValidScriptItem(itemId) then
            return false, itemId
        end
    end
    return true, nil
end

function saveAdminOutpostConfig(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not H.isStaff(player) then
        reject(player, "admin_required")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end
    local validItems, invalidItemId = validateLootConfigItems(args and args.items)
    if not validItems then
        reject(player, "invalid_loot_item", "Item de respawn invalido: " .. tostring(invalidItemId))
        return
    end

    local typeProfileId, lootProfileId, shopProfileId = ensureAdminProfileIds(definition)
    local oldTypeProfile = getTypeProfileForDefinition(definition) or {}
    local oldShopProfile = getShopProfileForDefinition(definition) or {}
    local typeProfile = ZRZ.deepCopy(oldTypeProfile)
    local shopProfile = ZRZ.deepCopy(oldShopProfile)
    local lootProfile = { id = lootProfileId, displayName = tostring(definition.name or definition.id), items = {} }

    typeProfile.id = typeProfileId
    typeProfile.displayName = tostring(definition.name or definition.id)
    typeProfile.defaultInventoryLimit = oldTypeProfile.defaultInventoryLimit or 10
    typeProfile.fuelPricingEnabled = definition.type == "fuel" or oldTypeProfile.fuelPricingEnabled == true
    typeProfile.lootCycleHoursOverride = math.max(1, tonumber(args and args.lootCycleHours) or tonumber(oldTypeProfile.lootCycleHoursOverride) or tonumber(oldTypeProfile.lootCycleHours) or 12)
    typeProfile.baseItemsPerCycle = math.max(1, math.floor(tonumber(args and args.baseItemsPerCycle) or tonumber(oldTypeProfile.baseItemsPerCycle) or 1))
    typeProfile.fuelPricePerLiter = roundMoney(tonumber(args and args.fuelPricePerLiter) or tonumber(oldTypeProfile.fuelPricePerLiter) or 0)

    shopProfile.id = shopProfileId
    shopProfile.displayName = tostring(definition.name or definition.id)
    shopProfile.allowPlayerPricing = args and args.allowPlayerPricing == true or false
    shopProfile.prices = {}

    for _, source in ipairs(type(args and args.items) == "table" and args.items or {}) do
        local itemId = ZRZ.trim(source and source.itemId, 128)
        if itemId ~= "" then
            local chance = math.max(0, math.min(100, tonumber(source.chance) or 100))
            local baseAmount = math.max(1, math.floor(tonumber(source.baseAmount or source.minAmount) or 1))
            local extraPerLevel = math.max(0, math.floor(tonumber(source.extraPerLevel) or 0))
            local minLevel = math.max(1, math.floor(tonumber(source.minLevel) or 1))
            local price = math.max(0, math.floor(tonumber(source.price) or 0))
            lootProfile.items[#lootProfile.items + 1] = {
                itemId = itemId,
                enabled = true,
                chance = chance,
                minAmount = baseAmount,
                maxAmount = baseAmount,
                minLevel = minLevel,
                extraPerLevel = extraPerLevel,
            }
            shopProfile.prices[itemId] = price
        end
    end

    state.typeProfiles[typeProfileId] = typeProfile
    state.lootProfiles[lootProfileId] = lootProfile
    state.shopProfiles[shopProfileId] = shopProfile
    definition.lootConfigMode = "local"
    runtime.loot = runtime.loot or {}
    syncLootCycleClock(runtime, definition, ZRZ.getOutpostSandboxOptions())
    runtimeShopState(runtime).allowPlayerPricing = shopProfile.allowPlayerPricing == true
    pruneShopStateForDefinition(runtime, definition)
    if ZRZ.SaveEditableOutpostData then
        ZRZ.SaveEditableOutpostData(state)
    end
    commit("admin_save_config", player, outpostId, tostring(#lootProfile.items) .. "_items", true)
    info(player, "Configuracao do posto salva: " .. tostring(definition.name))
end

function saveCategoryLootTemplate(player, args, applyToOutposts)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not H.isStaff(player) then
        reject(player, "admin_required")
        return
    end

    local typeId = string.lower(ZRZ.trim(args and args.typeId, 32))
    if not ZRZ.arrayContains(ZRZ.OUTPOST_TYPES or {}, typeId) then
        reject(player, "invalid_outpost_type")
        return
    end
    local validItems, invalidItemId = validateLootConfigItems(args and args.items)
    if not validItems then
        reject(player, "invalid_loot_item", "Item de respawn invalido: " .. tostring(invalidItemId))
        return
    end

    local previousType = state.typeProfiles[typeId] or {}
    local typeProfile = ZRZ.deepCopy(previousType)
    local lootProfile = { id = typeId .. "_default", displayName = typeId, items = {} }
    local shopProfile = { id = typeId .. "_default", displayName = typeId, prices = {} }

    typeProfile.id = typeId
    typeProfile.displayName = tostring(previousType.displayName or typeId)
    typeProfile.defaultInventoryLimit = previousType.defaultInventoryLimit or 10
    typeProfile.fuelPricingEnabled = typeId == "fuel" or previousType.fuelPricingEnabled == true
    typeProfile.lootCycleHoursOverride = math.max(1, tonumber(args and args.lootCycleHours) or tonumber(previousType.lootCycleHoursOverride) or tonumber(previousType.lootCycleHours) or 12)
    typeProfile.baseItemsPerCycle = math.max(1, math.floor(tonumber(args and args.baseItemsPerCycle) or tonumber(previousType.baseItemsPerCycle) or 1))
    typeProfile.fuelPricePerLiter = roundMoney(tonumber(args and args.fuelPricePerLiter) or tonumber(previousType.fuelPricePerLiter) or 0)
    shopProfile.allowPlayerPricing = args and args.allowPlayerPricing == true or false

    for _, source in ipairs(type(args and args.items) == "table" and args.items or {}) do
        local itemId = ZRZ.trim(source and source.itemId, 128)
        if itemId ~= "" then
            local chance = math.max(0, math.min(100, tonumber(source.chance) or 100))
            local baseAmount = math.max(1, math.floor(tonumber(source.baseAmount or source.minAmount) or 1))
            lootProfile.items[#lootProfile.items + 1] = {
                itemId = itemId,
                enabled = true,
                chance = chance,
                minAmount = baseAmount,
                maxAmount = baseAmount,
                minLevel = math.max(1, math.floor(tonumber(source.minLevel) or 1)),
                extraPerLevel = math.max(0, math.floor(tonumber(source.extraPerLevel) or 0)),
            }
            shopProfile.prices[itemId] = math.max(0, math.floor(tonumber(source.price) or 0))
        end
    end

    state.typeProfiles[typeId] = typeProfile
    state.lootProfiles[typeId .. "_default"] = lootProfile
    state.shopProfiles[typeId .. "_default"] = shopProfile

    local applied = 0
    if applyToOutposts == true then
        for outpostId, definition in pairs(state.definitions or {}) do
            if string.lower(tostring(definition.type or "")) == typeId then
                materializeOutpostProfiles(state, true, outpostId)
                local runtime = state.outposts and state.outposts[outpostId] or nil
                if runtime then
                    runtime.loot = runtime.loot or {}
                    syncLootCycleClock(runtime, definition, ZRZ.getOutpostSandboxOptions())
                    local appliedShopProfile = getShopProfileForDefinition(definition) or {}
                    runtimeShopState(runtime).allowPlayerPricing = appliedShopProfile.allowPlayerPricing == true
                    pruneShopStateForDefinition(runtime, definition)
                end
                applied = applied + 1
            end
        end
    end

    if ZRZ.SaveEditableOutpostData then
        ZRZ.SaveEditableOutpostData(state)
    end
    commit(applyToOutposts == true and "admin_apply_category_template" or "admin_save_category_template", player, nil, typeId .. ":" .. tostring(applied))
    info(player, applyToOutposts == true
        and ("Template aplicado a " .. tostring(applied) .. " postos de " .. typeId)
        or ("Template salvo para a categoria " .. typeId))
end

-- Explicitly restores the shipped B42 template.  This is intentionally a
-- separate admin action: normal reloads must preserve administrator edits.
function restoreBundledCategoryLootTemplate(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not H.isStaff(player) then
        reject(player, "admin_required")
        return
    end

    local typeId = string.lower(ZRZ.trim(args and args.typeId, 32))
    if not ZRZ.arrayContains(ZRZ.OUTPOST_TYPES or {}, typeId) then
        reject(player, "invalid_outpost_type")
        return
    end

    local templateId = typeId .. "_default"
    local bundled = ZRZ.BUNDLED_OUTPOST_LOOT_TEMPLATES and ZRZ.BUNDLED_OUTPOST_LOOT_TEMPLATES[templateId]
    if type(bundled) ~= "table" then
        reject(player, "bundled_template_missing")
        return
    end

    state.lootProfiles = state.lootProfiles or {}
    state.shopProfiles = state.shopProfiles or {}
    local restored = ZRZ.deepCopy(bundled)
    restored.id = templateId
    restored.displayName = typeId
    state.lootProfiles[templateId] = restored

    local previousShop = state.shopProfiles[templateId] or {}
    state.shopProfiles[templateId] = {
        id = templateId,
        displayName = typeId,
        allowPlayerPricing = previousShop.allowPlayerPricing == true,
        prices = {},
    }

    local applied = 0
    if args and args.applyToOutposts == true then
        for outpostId, definition in pairs(state.definitions or {}) do
            if string.lower(tostring(definition.type or "")) == typeId then
                materializeOutpostProfiles(state, true, outpostId)
                local runtime = state.outposts and state.outposts[outpostId] or nil
                if runtime then
                    runtime.loot = runtime.loot or {}
                    syncLootCycleClock(runtime, definition, ZRZ.getOutpostSandboxOptions())
                    local appliedShopProfile = getShopProfileForDefinition(definition) or {}
                    runtimeShopState(runtime).allowPlayerPricing = appliedShopProfile.allowPlayerPricing == true
                    pruneShopStateForDefinition(runtime, definition)
                end
                applied = applied + 1
            end
        end
    end

    if ZRZ.SaveEditableOutpostData then
        ZRZ.SaveEditableOutpostData(state)
    end
    commit("admin_restore_bundled_category_template", player, nil, typeId .. ":" .. tostring(applied))
    info(player, "Template padrao B42 restaurado para " .. typeId .. " e aplicado a " .. tostring(applied) .. " postos")
end

function resetOutpostToCategoryTemplate(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not H.isStaff(player) then
        reject(player, "admin_required")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end

    materializeOutpostProfiles(state, true, outpostId)
    runtime.loot = runtime.loot or {}
    syncLootCycleClock(runtime, definition, ZRZ.getOutpostSandboxOptions())
    local shopProfile = getShopProfileForDefinition(definition) or {}
    runtimeShopState(runtime).allowPlayerPricing = shopProfile.allowPlayerPricing == true
    pruneShopStateForDefinition(runtime, definition)
    if ZRZ.SaveEditableOutpostData then
        ZRZ.SaveEditableOutpostData(state)
    end
    commit("admin_reset_outpost_template", player, outpostId, tostring(definition.type or ""), true)
    info(player, "Configuracao do posto restaurada pelo template da categoria.")
end

function distributeOutpostTreasury(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end
    local allowed, factionInfo = canPlayerManageOutpost(player, runtime)
    if not allowed or not factionInfo then
        reject(player, "not_outpost_owner", "Player cannot manage this outpost")
        return
    end
    if not canDistributeTreasury(player, runtime, factionInfo) then
        reject(player, "treasurer_or_founder_required", "Apenas fundador ou tesoureiro pode distribuir a tesouraria")
        return
    end
    local treasury = math.max(0, math.floor(tonumber(runtime.treasuryBalance) or 0))
    if treasury <= 0 then
        reject(player, "empty_treasury", "A tesouraria esta vazia")
        return
    end
    local bridge = getBankBridge()
    if not bridge then
        reject(player, "bank_bridge_missing", "Survivor Shop bank bridge is not available")
        return
    end
    local members = ZRZ.Outposts.Faction.getMemberUsernames and ZRZ.Outposts.Faction.getMemberUsernames(runtime.ownerFactionId) or {}
    if #members <= 0 then
        reject(player, "faction_members_not_found", "Nenhum membro da faccao esta disponivel para distribuicao")
        return
    end
    local perMember = math.floor(treasury / #members)
    if perMember <= 0 then
        reject(player, "treasury_too_small", "A tesouraria e pequena demais para distribuir igualmente")
        return
    end

    local resolved = {}
    for _, username in ipairs(members) do
        local key = nil
        local info = nil
        key, info = resolveBankAccountKeyForUsername(username, bridge)
        if not key then
            reject(player, "member_account_unresolved", "Nao foi possivel localizar a conta bancaria do membro da faccao: " .. tostring(username))
            return
        end
        resolved[#resolved + 1] = { username = username, key = key, info = info }
    end

    local totalPaid = 0
    local credited = {}
    for _, member in ipairs(resolved) do
        if not creditBankAccount(bridge, member.key, perMember) then
            for _, rollback in ipairs(credited) do
                if not debitBankAccount(bridge, rollback.key, rollback.amount) then
                    ZRZ.log("ERROR", "Falha ao reverter distribuicao parcial da tesouraria para " .. tostring(rollback.key))
                elseif bridge.notifyBankAccount then
                    pcall(function() bridge.notifyBankAccount(rollback.key) end)
                end
            end
            reject(player, "treasury_distribution_failed", "Falha ao creditar a conta bancaria do membro: " .. tostring(member.username))
            return
        end
        credited[#credited + 1] = { key = member.key, amount = perMember }
        if bridge.notifyBankAccount then
            pcall(function() bridge.notifyBankAccount(member.key) end)
        end
        totalPaid = totalPaid + perMember
    end

    runtime.treasuryBalance = treasury - totalPaid
    commit("distribute_treasury", player, outpostId, tostring(totalPaid))
    info(player, "Tesouraria distribuida: $" .. tostring(totalPaid))
end

-- The owner's price policy for the shop: a discount for the faction's own
-- members and a surcharge for everyone else, both capped by the sandbox.
-- Money policy, so it is the founder's or a treasurer's call, not any member's.
function setOutpostShopRates(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end
    local allowed, factionInfo = canPlayerManageOutpost(player, runtime)
    if not allowed or not factionInfo then
        reject(player, "not_outpost_owner", "Player cannot manage this outpost")
        return
    end
    if not canDistributeTreasury(player, runtime, factionInfo) then
        reject(player, "treasurer_or_founder_required", "Apenas fundador ou tesoureiro pode definir as taxas da loja")
        return
    end
    local opts = ZRZ.getOutpostSandboxOptions()
    local shop = runtimeShopState(runtime)
    local function pick(value, ceiling, current)
        local number = tonumber(value)
        if number == nil then return current end
        return math.max(0, math.min(ceiling, math.floor(number)))
    end
    shop.memberDiscountPercent = pick(args and args.memberDiscountPercent, opts.maxMemberDiscountPercent, shop.memberDiscountPercent or 0)
    shop.outsiderSurchargePercent = pick(args and args.outsiderSurchargePercent, opts.maxOutsiderSurchargePercent, shop.outsiderSurchargePercent or 0)
    commit("set_shop_rates", player, outpostId,
        "member=-" .. tostring(shop.memberDiscountPercent) .. "%:outsider=+" .. tostring(shop.outsiderSurchargePercent) .. "%")
    info(player, "Taxas da loja atualizadas: " .. tostring(definition.name))
end

function abandonOutpost(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end

    local allowed, factionInfo = canPlayerManageOutpost(player, runtime)
    if not allowed or not factionInfo then
        reject(player, "not_outpost_owner", "Player cannot manage this outpost")
        return
    end
    if not ZRZ.Outposts.Faction.isFounder or not ZRZ.Outposts.Faction.isFounder(player, factionInfo) then
        reject(player, "founder_required", "Somente o fundador da faccao dona pode abandonar o posto")
        return
    end
    if not playerInsideOutpost(player, definition) then
        reject(player, "player_not_in_outpost", "Player is not inside the outpost area")
        return
    end

    local oldOwnerFactionId = runtime.ownerFactionId
    local refunded = 0
    if runtime.contest and runtime.contest.bids and #runtime.contest.bids > 0 then
        refunded = refundContestBids(runtime, "abandon")
    end
    resetOutpostOwnership(definition, runtime)
    commit("abandon_outpost", player, outpostId, tostring(H.usernameOf(player)) .. ":refund=" .. tostring(refunded))
    if oldOwnerFactionId then
        broadcastFactionUpdate(oldOwnerFactionId)
    end
    info(player, "Posto avancado abandonado: " .. tostring(definition.name))
end

-- Staff recovery path.  This deliberately does not reuse the player abandon
-- permission checks: staff must be able to recover a claim even when its
-- founder is offline, has left, or the faction is otherwise in a bad state.
local function forceReleaseOutpost(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    if not H.isStaff(player) then
        reject(player, "admin_required")
        return
    end

    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end
    if runtime.status ~= "owned" or not runtime.ownerFactionId then
        reject(player, "outpost_not_owned", "O posto avancado ja esta livre")
        return
    end

    local oldOwnerFactionId = runtime.ownerFactionId
    local refunded = 0
    if runtime.contest and runtime.contest.bids and #runtime.contest.bids > 0 then
        refunded = refundContestBids(runtime, "admin_release")
    end
    resetOutpostOwnership(definition, runtime)
    -- The administrator panel holds a full snapshot rather than a detail
    -- subscription, so force an immediate authoritative refresh for it.
    commit("admin_release_outpost", player, outpostId,
        tostring(oldOwnerFactionId) .. ":refund=" .. tostring(refunded), true)
    if oldOwnerFactionId then
        broadcastFactionUpdate(oldOwnerFactionId)
    end
    info(player, "Posto avancado libertado: " .. tostring(definition.name))
end

local function slugifyOutpostName(text)
    local slug = string.lower(ZRZ.trim(text, 80))
    slug = slug:gsub("[^%w]+", "_")
    slug = slug:gsub("^_+", ""):gsub("_+$", "")
    if slug == "" then slug = "outpost" end
    return slug
end

local function nextOutpostId(name)
    local base = slugifyOutpostName(name)
    local candidate = base
    local suffix = 1
    while state.definitions[candidate] do
        suffix = suffix + 1
        candidate = base .. "_" .. tostring(suffix)
    end
    return candidate
end

local function adminCreateOutpost(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not H.isStaff(player) then
        reject(player, "admin_required")
        return
    end
    local name = ZRZ.trim(args and args.name, 80)
    if name == "" then
        reject(player, "name_required", "Informe um nome para o posto avancado")
        return
    end
    local center = type(args and args.center) == "table" and args.center or {}
    local captureRadius = math.floor(ZRZ.clamp(args and args.captureRadius, 1, 1000, 20))
    local generatorRadius = math.floor(ZRZ.clamp(args and args.generatorRadius, 1, 1000, 20))
    local cx = math.floor(tonumber(center.x) or 0)
    local cy = math.floor(tonumber(center.y) or 0)
    local cz = math.floor(tonumber(center.z) or 0)

    local existing = ZRZ.findOutpostDefinitionAt(state.definitions or {}, cx, cy, cz)
    if existing then
        reject(player, "outpost_overlap", "Ja existe um posto avancado nesta area: " .. tostring(existing.name))
        return
    end

    local definitionId = nextOutpostId(name)
    local definition, err = ZRZ.normalizeOutpostDefinition({
        id = definitionId,
        name = name,
        type = args and args.type,
        center = { x = cx, y = cy, z = cz },
        areas = {
            { x1 = cx - captureRadius, y1 = cy - captureRadius, x2 = cx + captureRadius, y2 = cy + captureRadius, minZ = cz, maxZ = cz },
        },
        captureRadius = captureRadius,
        generatorRadius = generatorRadius,
        ownership = { source = "admin_context_menu", createdBy = H.usernameOf(player) },
    }, definitionId)
    if not definition then
        reject(player, "invalid_outpost_definition", tostring(err))
        return
    end

    state.definitions[definition.id] = definition
    state.outposts[definition.id] = ZRZ.normalizeOutpostRuntimeState(definition, nil)
    commit("admin_create_outpost", player, definition.id, tostring(definition.name), true)
    if ZRZ.SaveEditableOutpostData then ZRZ.SaveEditableOutpostData(state) end
    info(player, "Posto avancado criado: " .. tostring(definition.name))
end

local function adminDeleteOutpost(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not H.isStaff(player) then
        reject(player, "admin_required")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition then
        reject(player, "outpost_not_found")
        return
    end
    if runtime and runtime.status == "owned" and runtime.ownerFactionId then
        reject(player, "outpost_owned", "Liberte o posto da faccao antes de exclui-lo")
        return
    end
    local removedName = definition.name
    state.definitions[outpostId] = nil
    state.outposts[outpostId] = nil
    for user, subscription in pairs(detailSubscriptions) do
        if subscription and tostring(subscription.outpostId) == tostring(outpostId) then
            detailSubscriptions[user] = nil
            detailLastSentSignatures[user] = nil
        end
    end
    commit("admin_delete_outpost", player, nil, tostring(outpostId) .. ":" .. tostring(removedName), true)
    if ZRZ.SaveEditableOutpostData then ZRZ.SaveEditableOutpostData(state) end
    info(player, "Posto avancado excluido: " .. tostring(removedName))
end

-- An admin dragged the sides of the outpost's areas on the ground. Only x/y
-- change: each area keeps its floors, and the centre (capture, generator)
-- stays where it was.
-- args: { outpostId, areas = { {x1,y1,x2,y2}, ... } } -- one per area, in order.
-- (Helpers kept inside: this file is close to Lua's 200-locals limit.)
local function adminResizeOutpostArea(player, args)
    local MAX_AREA_SIDE = 2001
    local function rectsOverlap(a, b)
        return a.x1 <= b.x2 and b.x1 <= a.x2 and a.y1 <= b.y2 and b.y1 <= a.y2
            and (a.minZ or 0) <= (b.maxZ or 7) and (b.minZ or 0) <= (a.maxZ or 7)
    end
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not H.isStaff(player) then
        reject(player, "admin_required")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition = getOutpostState(outpostId)
    if not definition then
        reject(player, "outpost_not_found")
        return
    end
    local sources = type(args and args.areas) == "table" and args.areas or {}
    local current = definition.areas or {}
    if #sources ~= #current or #current == 0 then
        reject(player, "invalid_area", "A lista de areas nao confere com o posto")
        return
    end

    local areas = {}
    for index, old in ipairs(current) do
        local source = sources[index]
        local x1, y1 = tonumber(source and source.x1), tonumber(source and source.y1)
        local x2, y2 = tonumber(source and source.x2), tonumber(source and source.y2)
        if x1 == nil or y1 == nil or x2 == nil or y2 == nil then
            reject(player, "invalid_area", "Area invalida")
            return
        end
        local area = ZRZ.normalizeRect({ x1 = x1, y1 = y1, x2 = x2, y2 = y2, minZ = old.minZ, maxZ = old.maxZ })
        if area.x2 - area.x1 + 1 > MAX_AREA_SIDE or area.y2 - area.y1 + 1 > MAX_AREA_SIDE then
            reject(player, "area_too_big", "Area grande demais (max " .. tostring(MAX_AREA_SIDE) .. " tiles por lado)")
            return
        end
        for otherId, other in pairs(state.definitions or {}) do
            if tostring(otherId) ~= outpostId and other.enabled ~= false then
                for _, otherArea in ipairs(other.areas or {}) do
                    if rectsOverlap(area, otherArea) then
                        reject(player, "outpost_overlap", "A area invade o posto " .. tostring(other.name or otherId))
                        return
                    end
                end
            end
        end
        areas[index] = area
    end

    definition.areas = areas
    definition.revision = math.floor(tonumber(definition.revision) or 0) + 1
    local a = areas[1]
    commit("admin_resize_area", player, outpostId,
        tostring(a.x1) .. "," .. tostring(a.y1) .. "-" .. tostring(a.x2) .. "," .. tostring(a.y2), true)
    if ZRZ.SaveEditableOutpostData then ZRZ.SaveEditableOutpostData(state) end
    -- A drawn walk area that no longer fits falls back to the whole outpost.
    local NPC = ZRZ.Outposts and ZRZ.Outposts.NPC
    if NPC and NPC.refreshWalk then pcall(NPC.refreshWalk, outpostId) end
    info(player, "Area do posto ajustada: " .. tostring(definition.name))
end

function placeContestBid(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local bidAmount = math.floor(tonumber(args and args.amount) or 0)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end
    if runtime.status ~= "owned" or not runtime.ownerFactionId then
        reject(player, "outpost_not_owned", "O posto avancado nao esta ocupado no momento")
        return
    end
    if bidAmount <= 0 then
        reject(player, "invalid_bid_amount", "O valor do lance deve ser maior que zero")
        return
    end
    if not playerInsideOutpost(player, definition) then
        reject(player, "player_not_in_outpost", "Player is not inside the outpost area")
        return
    end
    local opts = ZRZ.getOutpostSandboxOptions()
    updateContestThreshold(runtime, opts)
    if not runtime.contest or runtime.contest.open ~= true then
        reject(player, "contest_not_open", "A disputa nao esta aberta para este posto")
        return
    end

    local factionInfo = ZRZ.Outposts and ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.resolvePlayerFaction and ZRZ.Outposts.Faction.resolvePlayerFaction(player) or nil
    if not factionInfo then
        reject(player, "faction_required", "Player must belong to a faction")
        return
    end
    if tostring(factionInfo.id) == tostring(runtime.ownerFactionId) then
        reject(player, "owner_cannot_bid", "A faccao dona nao pode disputar o proprio posto")
        return
    end
    if not contestBidAllowedForFaction(factionInfo.id, outpostId, opts) then
        local outpostCap = ZRZ.outpostsAllowedPerFaction(opts)
        reject(player, "outpost_limit_reached", ZRZ.outpostLimitText(outpostCap), { outpostCap })
        return
    end
    local okSpend, spendErr = spendFactionRuby(factionInfo.id, bidAmount, "spentOnBids")
    if not okSpend then
        reject(player, spendErr == "insufficient_ruby" and "insufficient_ruby" or "contest_bid_failed", "OutCoin insuficiente")
        return
    end

    normalizeContestState(runtime)
    local existing = nil
    for _, bid in ipairs(runtime.contest.bids) do
        if tostring(bid.factionId or "") == tostring(factionInfo.id) then
            existing = bid
            break
        end
    end
    if not existing then
        existing = {
            factionId = factionInfo.id,
            factionName = factionInfo.name,
            ruby = 0,
            order = runtime.contest.nextOrder,
        }
        runtime.contest.nextOrder = runtime.contest.nextOrder + 1
        runtime.contest.bids[#runtime.contest.bids + 1] = existing
    end
    existing.factionName = factionInfo.name
    existing.ruby = math.max(0, math.floor(tonumber(existing.ruby) or 0)) + bidAmount
    local winner = recomputeContestWinner(runtime, definition, opts)
    commit("contest_bid", player, outpostId, tostring(factionInfo.name) .. ":" .. tostring(bidAmount))
    broadcastFactionUpdate(factionInfo.id)
    info(player, "Lance registrado: " .. tostring(existing.ruby) .. " OutCoin" .. (winner and winner.factionId == factionInfo.id and " (liderando)" or ""))
end

function pumpCoordinates(fuelPump)
    local square = fuelPump and fuelPump.getSquare and fuelPump:getSquare() or nil
    return square and square:getX() or nil, square and square:getY() or nil, square and square:getZ() or nil
end

function resolvePumpBilling(vehicle, fuelPump)
    local pumpX, pumpY, pumpZ = pumpCoordinates(fuelPump)
    if outpostsEnabled() and vehicle then
        local definition, runtime = findFuelOutpostForPosition(vehicle:getX(), vehicle:getY(), vehicle:getZ())
        if definition and runtime and ZRZ.zoneContains(definition, pumpX, pumpY, pumpZ) then
            local price = typeFuelPriceForDefinition(definition)
            if price <= 0 then return false, 0, nil, nil, "free" end
            return true, price, definition, runtime, "outpost"
        end
    end
    return false, 0, nil, nil, "free"
end

function resolvePumpContainerBilling(fuelPump)
    local pumpX, pumpY, pumpZ = pumpCoordinates(fuelPump)
    if not outpostsEnabled() or pumpX == nil then return false, 0, nil, nil, "free" end
    local definition, runtime = findFuelOutpostForPosition(pumpX, pumpY, pumpZ)
    if definition and runtime and ZRZ.zoneContains(definition, pumpX, pumpY, pumpZ) then
        local price = typeFuelPriceForDefinition(definition)
        if price <= 0 then return false, 0, nil, nil, "free" end
        return true, price, definition, runtime, "outpost_container"
    end
    return false, 0, nil, nil, "free"
end

ZRZ.Outposts.FuelBilling = ZRZ.Outposts.FuelBilling or {}
ZRZ.Outposts.FuelBilling.serverOwnsPump = function(vehicle, fuelPump)
    local required
    if vehicle then
        required = resolvePumpBilling(vehicle, fuelPump)
    else
        required = resolvePumpContainerBilling(fuelPump)
    end
    return required == true
end

if SurvivorShop and SurvivorShop.FuelEconomy and SurvivorShop.FuelEconomy.registerPumpExemptionProvider then
    SurvivorShop.FuelEconomy.registerPumpExemptionProvider("ZonesRefugioZ", function(vehicle, fuelPump, side)
        if side ~= nil and side ~= "server" then return false end
        local required
        if vehicle then
            required = resolvePumpBilling(vehicle, fuelPump)
        else
            required = resolvePumpContainerBilling(fuelPump)
        end
        return required == true
    end)
end


function getFuelContainerFromInventory(player, itemId)
    local inventory = player and player:getInventory() or nil
    if not inventory then return nil end
    if inventory.getItemWithIDRecursiv then return inventory:getItemWithIDRecursiv(itemId) end
    return inventory:getItemWithID(itemId)
end

function collectAuthorizedPumpContainers(player, rawIds)
    local allowed, starts, freeTotal, seen, accepted = {}, {}, 0, {}, 0
    for _, rawId in pairs(type(rawIds) == "table" and rawIds or {}) do
        if accepted >= 64 then break end
        local itemId = tonumber(rawId)
        if itemId and not seen[tostring(itemId)] then
            seen[tostring(itemId)] = true
            local item = getFuelContainerFromInventory(player, itemId)
            local fluid = item and item.getFluidContainer and item:getFluidContainer() or nil
            local amount = fluid and tonumber(fluid:getAmount()) or 0
            local free = fluid and tonumber(fluid:getFreeCapacity()) or 0
            local locked = true
            if fluid and fluid.isInputLocked then
                local ok, value = pcall(fluid.isInputLocked, fluid)
                locked = not ok or value == true
            elseif fluid then
                locked = false
            end
            local acceptsPetrol = false
            if fluid and not locked and free > 0 then
                local empty = false
                pcall(function() empty = fluid:isEmpty() end)
                if empty then
                    acceptsPetrol = true
                elseif Fluid and Fluid.Petrol then
                    pcall(function() acceptsPetrol = fluid:contains(Fluid.Petrol) end)
                end
            end
            if acceptsPetrol then
                local key = tostring(item:getID())
                allowed[key] = true
                starts[key] = amount
                freeTotal = freeTotal + free
                accepted = accepted + 1
            end
        end
    end
    return allowed, starts, freeTotal
end

function debitBankReservation(bridge, accountKey, amount)
    return debitBankAccount(bridge, accountKey, amount)
end

function requestFuelPurchaseStart(player, args)
    if not ready or not state then reject(player, "state_not_ready") return end
    local sourceKind = tostring(args and args.sourceKind or "pump")
    if sourceKind ~= "pump" and sourceKind ~= "container" then reject(player, "invalid_fuel_source") return end
    local sessionKey = getFuelSessionKey(player)
    local existingSession = fuelPurchaseSessions[sessionKey]
    if existingSession then
        local nowMs = getTimestampMs and getTimestampMs() or 0
        local approvedAt = tonumber(existingSession.approvedAt) or 0
        local ageMs = approvedAt > 0 and math.max(0, nowMs - approvedAt) or 0
        -- Preserve a just-approved reservation: its NetTimedAction may still be
        -- in transit.  Only clean up a reservation that never began after the
        -- same grace period used by the server-side expiry path.
        if existingSession.actionStarted == true or ageMs < FUEL_SESSION_START_DELAY_MS then
            reject(player, "fuel_session_active")
            return
        end
        -- Fail closed if the bank refund/settlement cannot be confirmed.  Never
        -- overwrite an unsettled reservation with a new one.
        if not settleFuelSession(sessionKey, player, "superseded") then
            reject(player, "fuel_session_active")
            return
        end
    end

    local vehicleId, partId, vehicle, part = -1, "", nil, nil
    local tankStart, tankFree = 0, 0
    if sourceKind == "pump" then
        vehicleId = tonumber(args and args.vehicleId) or -1
        partId = ZRZ.trim(args and args.partId, 96)
        if vehicleId < 0 or partId == "" then reject(player, "invalid_fuel_request") return end
        vehicle, part = getVehiclePartById(vehicleId, partId)
        if not vehicle or not part then reject(player, "vehicle_or_part_missing") return end
        if not positionsNear(player:getX(), player:getY(), player:getZ(), vehicle:getX(), vehicle:getY(), vehicle:getZ(), 8) then
            reject(player, "fuel_context_too_far")
            return
        end
        tankStart = tonumber(part:getContainerContentAmount()) or 0
        local capacity = tonumber(part:getContainerCapacity()) or 0
        tankFree = math.max(0, capacity - tankStart)
        if capacity <= 0 or tankFree <= 0 then reject(player, "tank_full") return end
    end

    local maxLitres, pricePerLiter, outpostDefinition, outpostRuntime, billingScope = 0, 0, nil, nil, nil
    local remainingItemIds, itemStarts = {}, {}
    local fuelPump = findFuelPumpObjectAt(
        tonumber(args and args.pumpX), tonumber(args and args.pumpY), tonumber(args and args.pumpZ),
        args and args.pumpObjectIndex
    )
    if not fuelPump then reject(player, "fuel_pump_missing") return end
    local pumpX, pumpY, pumpZ = pumpCoordinates(fuelPump)
    if not positionsNear(player:getX(), player:getY(), player:getZ(), pumpX, pumpY, pumpZ, sourceKind == "container" and 6 or 12) then
        reject(player, "fuel_context_too_far")
        return
    end
    if sourceKind == "pump" and not positionsNear(vehicle:getX(), vehicle:getY(), vehicle:getZ(), pumpX, pumpY, pumpZ, 12) then
        reject(player, "fuel_context_too_far")
        return
    end
    local chargeEnabled
    if sourceKind == "container" then
        chargeEnabled, pricePerLiter, outpostDefinition, outpostRuntime, billingScope = resolvePumpContainerBilling(fuelPump)
    else
        chargeEnabled, pricePerLiter, outpostDefinition, outpostRuntime, billingScope = resolvePumpBilling(vehicle, fuelPump)
    end
    if not chargeEnabled then reject(player, "fuel_billing_not_required") return end
    if not outpostDefinition or not outpostRuntime or not playerInsideOutpost(player, outpostDefinition) then
        reject(player, "player_not_in_outpost")
        return
    end
    local pumpUnits = tonumber(fuelPump:getPipedFuelAmount()) or 0
    if sourceKind == "container" then
        local freeTotal
        remainingItemIds, itemStarts, freeTotal = collectAuthorizedPumpContainers(player, args and args.itemIds)
        if not H.hasTableEntries(remainingItemIds) then reject(player, "fuel_canister_missing") return end
        maxLitres = math.min(freeTotal, math.max(0, pumpUnits))
    else
        local pumpLitres = math.max(0, pumpUnits * (Vehicles.JerryCanLitres / 8))
        maxLitres = math.min(tankFree, pumpLitres)
    end
    if maxLitres <= 0 then reject(player, "invalid_estimated_litres") return end
    pricePerLiter = tonumber(pricePerLiter) or 0
    if pricePerLiter <= 0 then reject(player, "fuel_price_invalid") return end
    local quotedScope = tostring(args and args.billingScope or "")
    local quotedOutpostId = ZRZ.trim(args and args.outpostId, 96)
    local authoritativeOutpostId = outpostDefinition and tostring(outpostDefinition.id) or ""
    -- The client price is presentation-only.  Its snapshot can legitimately be
    -- behind the server after a profile/sandbox refresh, while the pump, vehicle
    -- and outpost are still the same.  Rejecting that harmless desync made paid
    -- refuels fail with "fuel_context_changed".  The server already computes
    -- pricePerLiter above and remains the sole authority for the reservation.
    if quotedScope ~= tostring(billingScope or "")
        or quotedOutpostId ~= authoritativeOutpostId
    then
        reject(player, "fuel_context_changed")
        return
    end

    local bridge = getBankBridge()
    if not bridge or not SurvivorShop or not SurvivorShop.getAccountKey then reject(player, "bank_bridge_missing") return end
    -- Do not reject the whole interaction just because the player cannot pay
    -- for a completely empty tank.  This matches Survivor Shop's own fuel
    -- economy: reserve only the litres the current bank balance can cover.
    -- The approved cap is sent back to the client and enforced by the timed
    -- action below, so it cannot be used to obtain extra fuel.
    local requestedAmount = roundBankMoney(maxLitres * pricePerLiter)
    local buyerKey, availableBalance = resolvePlayerBankAccountForCharge(player, bridge, requestedAmount)
    if not buyerKey then
        reject(player, "bank_account_missing")
        return
    end
    availableBalance = math.max(0, tonumber(availableBalance) or 0)

    -- Fall back to physical cash (Base.Money) in the player's inventory to
    -- cover whatever the bank balance can't, mirroring Survivor Shop's own
    -- global pump billing.
    local cashAvailable = 0
    if requestedAmount > availableBalance then
        cashAvailable = getCashAvailable(bridge, player)
    end
    if requestedAmount > availableBalance + cashAvailable then
        maxLitres = math.min(maxLitres, math.max(0, (availableBalance + cashAvailable) / pricePerLiter))
    end
    local reservedAmount = roundBankMoney(maxLitres * pricePerLiter)
    if maxLitres <= 0 or reservedAmount <= 0 or (availableBalance + cashAvailable) < reservedAmount then
        ZRZ.log("WARN", "Saldo insuficiente na reserva de combustivel: player=" .. H.usernameOf(player)
            .. " account=" .. tostring(buyerKey)
            .. " balance=" .. tostring(availableBalance)
            .. " cash=" .. tostring(cashAvailable)
            .. " required=" .. tostring(reservedAmount)
            .. " litres=" .. tostring(maxLitres)
            .. " price=" .. tostring(pricePerLiter))
        reject(player, "insufficient_bank_funds")
        return
    end

    local reservedBalance = math.min(reservedAmount, availableBalance)
    local reservedCash = reservedAmount - reservedBalance
    if reservedCash > 0 then
        local taken = takeCashFromPlayer(bridge, player, reservedCash)
        if taken < reservedCash then
            if taken > 0 then giveCashToPlayer(bridge, player, taken) end
            ZRZ.log("WARN", "Falha ao retirar dinheiro do inventario para combustivel: player=" .. H.usernameOf(player))
            reject(player, "insufficient_bank_funds")
            return
        end
    end
    if reservedBalance > 0 and not debitBankReservation(bridge, buyerKey, reservedBalance) then
        if reservedCash > 0 then giveCashToPlayer(bridge, player, reservedCash) end
        ZRZ.log("WARN", "Falha ao reservar combustivel no banco " .. tostring(buyerKey)
            .. " valor=" .. tostring(reservedBalance)
            .. " saldo=" .. tostring(availableBalance == nil and "unknown" or availableBalance))
        reject(player, "insufficient_bank_funds")
        return
    end
    if bridge.notifyBankAccount then pcall(function() bridge.notifyBankAccount(buyerKey) end) end

    local nowMs = getTimestampMs and getTimestampMs() or 0
    local sessionId = tostring(nowMs) .. ":" .. tostring(vehicleId) .. ":" .. tostring(partId) .. ":" .. sourceKind
    fuelPurchaseSessions[sessionKey] = {
        sessionId = sessionId,
        sourceKind = sourceKind,
        billingScope = billingScope,
        outpostId = outpostDefinition and outpostDefinition.id or nil,
        vehicleId = vehicleId,
        partId = partId,
        buyerKey = buyerKey,
        tankStart = tankStart,
        maxLitres = maxLitres,
        transferredLitres = 0,
        pricePerLiter = pricePerLiter,
        estimatedCost = reservedAmount,
        reservedAmount = reservedAmount,
        reservedBalance = reservedBalance,
        reservedCash = reservedCash,
        reservationDebited = true,
        approvedAt = nowMs,
        lastActivityAt = nowMs,
        pumpX = pumpX,
        pumpY = pumpY,
        pumpZ = pumpZ,
        pumpObjectIndex = tonumber(args and args.pumpObjectIndex),
        remainingItemIds = remainingItemIds,
        itemStarts = itemStarts,
    }
    fuelSessionRetryAt[sessionKey] = nil
    persistFuelSessions()
    H.sendOne(player, "fuelPumpApproved", {
        sessionId = sessionId,
        sourceKind = sourceKind,
        outpostId = outpostDefinition and outpostDefinition.id or nil,
        vehicleId = vehicleId,
        partId = partId,
        requestId = ZRZ.trim(args and args.requestId, 128),
        maxLitres = maxLitres,
    })
end

function rollbackFuelTransfer(vehicle, part, session, transferredLitres)
    local fuelPump = findFuelPumpObjectAt(session.pumpX, session.pumpY, session.pumpZ)
    if not fuelPump then return false end
    local currentAmount = tonumber(part and part:getContainerContentAmount()) or 0
    local restoredTankAmount = math.max(0, currentAmount - math.max(0, transferredLitres or 0))
    local tankRestored = pcall(function()
        part:setContainerContentAmount(restoredTankAmount)
        vehicle:transmitPartModData(part)
    end)
    local pumpRestored = pcall(function()
        local pumpUnitsPerLiter = Vehicles.JerryCanLitres / 8
        fuelPump:setPipedFuelAmount((tonumber(fuelPump:getPipedFuelAmount()) or 0) + (transferredLitres / pumpUnitsPerLiter))
    end)
    return tankRestored and pumpRestored
end

function settleFuelSession(sessionKey, player, reason)
    local session = fuelPurchaseSessions[sessionKey]
    if not session then return true end
    local transferredLitres = math.max(0, tonumber(session.transferredLitres) or 0)
    local vehicle, part = nil, nil
    if session.sourceKind == "container" then
        local targetPlayer = player
        local bridgeForLookup = getBankBridge()
        if not targetPlayer and bridgeForLookup and bridgeForLookup.findOnlinePlayerByKey then
            local ok, found = pcall(function() return bridgeForLookup.findOnlinePlayerByKey(session.buyerKey) end)
            if ok then targetPlayer = found end
        end
        local observed, observedAny = 0, false
        if targetPlayer then
            for itemId, startAmount in pairs(type(session.itemStarts) == "table" and session.itemStarts or {}) do
                local item = getFuelContainerFromInventory(targetPlayer, tonumber(itemId))
                local fluid = item and item.getFluidContainer and item:getFluidContainer() or nil
                if fluid then
                    observedAny = true
                    observed = observed + math.max(0, (tonumber(fluid:getAmount()) or 0) - (tonumber(startAmount) or 0))
                end
            end
        end
        if observedAny then transferredLitres = math.max(transferredLitres, observed) end
        if not observedAny and session.actionStarted == true and transferredLitres <= 0 then return false end
    else
        vehicle, part = getVehiclePartById(session.vehicleId, session.partId)
        if vehicle and part then
            local currentAmount = tonumber(part:getContainerContentAmount()) or 0
            local observedTransfer = math.max(0, currentAmount - (tonumber(session.tankStart) or 0))
            transferredLitres = math.max(transferredLitres, observedTransfer)
        elseif session.actionStarted == true and transferredLitres <= 0 then
            return false
        end
    end
    transferredLitres = math.max(0, math.min(transferredLitres or 0, tonumber(session.maxLitres) or 0))
    local totalPrice = roundBankMoney(transferredLitres * (tonumber(session.pricePerLiter) or 0))
    local bridge = getBankBridge()
    if session.reservationDebited == true then
        local reservedAmount = roundBankMoney(session.reservedAmount or session.estimatedCost or 0)
        local refund = math.max(0, reservedAmount - totalPrice)
        if refund > 0 then
            -- Refund the cash-funded portion as physical bills when possible;
            -- anything that can't be handed back as cash (player offline,
            -- bridge missing the API) falls back to a bank credit so the
            -- refund is never lost.
            local reservedCash = math.max(0, roundBankMoney(session.reservedCash or 0))
            local cashRefund = math.min(refund, reservedCash)
            local balanceRefund = refund - cashRefund
            if cashRefund > 0 then
                local cashPlayer = player
                if not cashPlayer and bridge and bridge.findOnlinePlayerByKey then
                    local okPlayer, foundPlayer = pcall(function() return bridge.findOnlinePlayerByKey(session.buyerKey) end)
                    if okPlayer then cashPlayer = foundPlayer end
                end
                if not (cashPlayer and giveCashToPlayer(bridge, cashPlayer, cashRefund)) then
                    balanceRefund = balanceRefund + cashRefund
                end
            end
            if balanceRefund > 0 and (not bridge or not refundBankReservation(bridge, session.buyerKey, balanceRefund)) then
                return false
            end
        end
    else
        if not bridge or not debitBankReservation(bridge, session.buyerKey, totalPrice) then
            if session.sourceKind == "pump" and vehicle and part and rollbackFuelTransfer(vehicle, part, session, transferredLitres) then
                removeFuelSessionRecord(sessionKey)
                persistFuelSessions()
                return true
            end
            return false
        end
    end

    local definition, runtime = session.outpostId and getOutpostState(session.outpostId) or nil, nil
    if definition then runtime = state.outposts and state.outposts[definition.id] or nil end
    removeFuelSessionRecord(sessionKey)
    local detail = string.format("%.2f", transferredLitres) .. "L:$" .. tostring(totalPrice) .. ":" .. tostring(session.billingScope or session.sourceKind or "fuel") .. ":" .. tostring(reason or "finalize")
    if runtime then
        runtime.treasuryBalance = roundMoney((tonumber(runtime.treasuryBalance) or 0) + totalPrice)
        runtime.treasuryEarned = roundMoney((tonumber(runtime.treasuryEarned) or 0) + totalPrice)
        commit("fuel_purchase", player, definition.id, detail)
    else
        appendAudit("global_fuel_purchase", player, nil, detail)
        persistFuelSessions()
    end
    if bridge and bridge.notifyBankAccount then pcall(function() bridge.notifyBankAccount(session.buyerKey) end) end
    if player and transferredLitres > 0 then
        info(player, nil, "UI_ZRZ_Server_fuel_complete", { string.format("%.2f", transferredLitres), tostring(totalPrice) })
    end
    return true
end

function cancelFuelPurchase(player, args)
    if not ready or not state then return end
    local sessionKey = getFuelSessionKey(player)
    local session = fuelPurchaseSessions[sessionKey]
    local sessionId = ZRZ.trim(args and args.sessionId, 128)
    -- Only the buyer may cancel its own, not-yet-started reservation.  Once the
    -- timed action started, its server hooks are responsible for settlement.
    if not session or sessionId == "" or tostring(session.sessionId) ~= sessionId or session.actionStarted == true then return end
    settleFuelSession(sessionKey, player, "client_cancelled")
end

function finalizeFuelPurchase(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    local sessionKey = getFuelSessionKey(player)
    local session = fuelPurchaseSessions[sessionKey]
    local sessionId = ZRZ.trim(args and args.sessionId, 128)
    if not session or sessionId == "" or tostring(session.sessionId) ~= sessionId then
        reject(player, "fuel_session_missing", "A sessao de compra de combustivel nao foi encontrada")
        return
    end
    -- Compatibility only for pre-rc39 clients. The authoritative NetTimedAction
    -- complete/serverStop hooks perform settlement; a client command must never
    -- be able to finalize a reservation before the server records the transfer.
    session.clientFinalizeRequested = true
    persistFuelSessions()
end

function fuelActionIdentity(action)
    local vehicle = action and action.vehicle or nil
    local part = action and action.part or nil
    return vehicle, part, vehicle and vehicle:getId() or nil, part and part:getId() or nil
end

function pumpSessionMatches(session, action)
    if not session or session.sourceKind ~= "pump" then return false end
    local _, _, vehicleId, partId = fuelActionIdentity(action)
    local pumpX, pumpY, pumpZ = pumpCoordinates(action and action.fuelStation or nil)
    return tostring(session.vehicleId) == tostring(vehicleId)
        and tostring(session.partId) == tostring(partId)
        and tonumber(session.pumpX) == tonumber(pumpX)
        and tonumber(session.pumpY) == tonumber(pumpY)
        and tonumber(session.pumpZ) == tonumber(pumpZ)
end

function pumpContainerSessionMatches(session, action)
    if not session or session.sourceKind ~= "container" then return false end
    local itemId = action and action.petrolCan and action.petrolCan:getID() or nil
    local pumpX, pumpY, pumpZ = pumpCoordinates(action and action.fuelStation or nil)
    return itemId ~= nil
        and type(session.remainingItemIds) == "table"
        and session.remainingItemIds[tostring(itemId)] == true
        and tonumber(session.pumpX) == tonumber(pumpX)
        and tonumber(session.pumpY) == tonumber(pumpY)
        and tonumber(session.pumpZ) == tonumber(pumpZ)
end

function pumpActionRequiresBilling(action)
    local vehicle = action and action.vehicle or nil
    local fuelPump = action and action.fuelStation or nil
    if not vehicle or not fuelPump then return false end
    return resolvePumpBilling(vehicle, fuelPump)
end

function pumpContainerActionRequiresBilling(action)
    local fuelPump = action and action.fuelStation or nil
    if not fuelPump then return false end
    return resolvePumpContainerBilling(fuelPump)
end

function blockFuelTimedAction(action, sourceKind)
    action.zrzFuelBlocked = true
    if sourceKind == "container" then
        action.amount = 0
        action.itemTarget = tonumber(action.itemStart) or 0
    else
        action.tankTarget = tonumber(action.tankStart) or 0
        action.amountSent = action.tankTarget
    end
    if sourceKind == "pump" then
        action.pumpTarget = tonumber(action.pumpStart) or 0
    elseif sourceKind ~= "container" then
        action.itemTarget = tonumber(action.itemStart) or 0
    end
    if action.netAction and action.netAction.forceComplete then
        action.netAction:forceComplete()
    elseif action.forceComplete then
        action:forceComplete()
    end
end

function authorizeFuelTimedAction(action, sourceKind)
    local player = action and action.character or nil
    local sessionKey = player and getFuelSessionKey(player) or nil
    local session = sessionKey and fuelPurchaseSessions[sessionKey] or nil
    local matches = sourceKind == "container" and pumpContainerSessionMatches(session, action) or pumpSessionMatches(session, action)
    if matches then
        local currentAmount, expectedAmount
        if sourceKind == "container" then
            local itemId = tostring(action.petrolCan:getID())
            currentAmount = tonumber(action.petrolCan:getFluidContainer():getAmount()) or 0
            expectedAmount = tonumber(session.itemStarts and session.itemStarts[itemId]) or currentAmount
        else
            currentAmount = tonumber(action.part:getContainerContentAmount()) or 0
            expectedAmount = tonumber(session.tankStart) or currentAmount
        end
        local mustMatchQuotedState = sourceKind == "container"
            or math.max(0, math.floor(tonumber(session.startedActions) or 0)) == 0
        if mustMatchQuotedState and math.abs(currentAmount - expectedAmount) > 0.1
        then
            settleFuelSession(sessionKey, player, "tank_state_changed")
            blockFuelTimedAction(action, sourceKind)
            return false
        end
        action.zrzFuelSessionKey = sessionKey
        action.zrzFuelActionStart = currentAmount
        action.zrzFuelSourceKind = sourceKind
        session.actionStarted = true
        session.startedActions = math.max(0, math.floor(tonumber(session.startedActions) or 0)) + 1
        session.lastActivityAt = getTimestampMs and getTimestampMs() or session.approvedAt
        persistFuelSessions()
        return true
    end
    local billingRequired = sourceKind == "container" and pumpContainerActionRequiresBilling(action) or pumpActionRequiresBilling(action)
    if billingRequired then
        blockFuelTimedAction(action, sourceKind)
        ZRZ.log("WARN", "Blocked " .. tostring(sourceKind) .. " vehicle refuel without matching paid session for " .. tostring(player and H.usernameOf(player) or "unknown"))
        return false
    end
    return true
end

function recordFuelTimedActionTransfer(action)
    if not action or action.zrzFuelTransferRecorded or action.zrzFuelBlocked then return nil end
    action.zrzFuelTransferRecorded = true
    local sessionKey = action.zrzFuelSessionKey
    local session = sessionKey and fuelPurchaseSessions[sessionKey] or nil
    if not session then return nil end
    local currentAmount, actionStart
    if action.zrzFuelSourceKind == "container" then
        local fluid = action.petrolCan and action.petrolCan:getFluidContainer() or nil
        if not fluid then return nil end
        currentAmount = tonumber(fluid:getAmount()) or 0
        actionStart = tonumber(action.zrzFuelActionStart) or tonumber(action.itemStart) or currentAmount
    else
        if not action.part then return nil end
        currentAmount = tonumber(action.part:getContainerContentAmount()) or 0
        actionStart = tonumber(action.zrzFuelActionStart) or tonumber(action.tankStart) or currentAmount
    end
    local added = math.max(0, currentAmount - actionStart)
    local previous = math.max(0, tonumber(session.transferredLitres) or 0)
    session.transferredLitres = math.min(tonumber(session.maxLitres) or previous + added, previous + added)
    session.lastActivityAt = getTimestampMs and getTimestampMs() or session.lastActivityAt
    if action.zrzFuelSourceKind == "container" and action.petrolCan then
        session.remainingItemIds = type(session.remainingItemIds) == "table" and session.remainingItemIds or {}
        session.remainingItemIds[tostring(action.petrolCan:getID())] = nil
    end
    persistFuelSessions()
    return sessionKey, session
end

function hasRemainingAuthorizedCanisters(session)
    return session and type(session.remainingItemIds) == "table" and H.hasTableEntries(session.remainingItemIds)
end

function finishFuelTimedAction(action, stopped)
    local sessionKey, session = recordFuelTimedActionTransfer(action)
    if not sessionKey or not session then return end
    if not stopped and action.zrzFuelSourceKind == "container" and hasRemainingAuthorizedCanisters(session) then
        local pumpAmount = action.fuelStation and tonumber(action.fuelStation:getPipedFuelAmount()) or 0
        if pumpAmount > 0 then return end
    end
    settleFuelSession(sessionKey, action.character, stopped and "server_stop" or "server_complete")
end

-- Kahlua limits a Lua chunk to 200 locals.  Keep the original timed-action
-- methods in one table so these compatibility hooks do not exhaust the
-- module-level local-variable budget.
local originalFuelTimedActionMethods = {
    pumpServerStart = ISRefuelFromGasPump.serverStart,
    pumpStart = ISRefuelFromGasPump.start,
    pumpServerStop = ISRefuelFromGasPump.serverStop,
    pumpStop = ISRefuelFromGasPump.stop,
    pumpComplete = ISRefuelFromGasPump.complete,
    containerServerStart = ISTakeFuel.serverStart,
    containerStart = ISTakeFuel.start,
    containerServerStop = ISTakeFuel.serverStop,
    containerStop = ISTakeFuel.stop,
    containerComplete = ISTakeFuel.complete,
}

function ISRefuelFromGasPump:serverStart(...)
    if not authorizeFuelTimedAction(self, "pump") then return end
    if originalFuelTimedActionMethods.pumpServerStart then return originalFuelTimedActionMethods.pumpServerStart(self, ...) end
end

function ISRefuelFromGasPump:start(...)
    if H.singlePlayer and not authorizeFuelTimedAction(self, "pump") then return end
    return originalFuelTimedActionMethods.pumpStart(self, ...)
end

function ISRefuelFromGasPump:serverStop(...)
    local original = originalFuelTimedActionMethods.pumpServerStop
    local result = original and original(self, ...) or nil
    finishFuelTimedAction(self, true)
    return result
end

function ISRefuelFromGasPump:stop(...)
    local result = originalFuelTimedActionMethods.pumpStop(self, ...)
    if H.singlePlayer then finishFuelTimedAction(self, true) end
    return result
end

function ISRefuelFromGasPump:complete(...)
    local result = originalFuelTimedActionMethods.pumpComplete(self, ...)
    finishFuelTimedAction(self, false)
    return result
end

function ISTakeFuel:serverStart(...)
    if not authorizeFuelTimedAction(self, "container") then return end
    if originalFuelTimedActionMethods.containerServerStart then return originalFuelTimedActionMethods.containerServerStart(self, ...) end
end

function ISTakeFuel:start(...)
    if H.singlePlayer and not authorizeFuelTimedAction(self, "container") then return end
    return originalFuelTimedActionMethods.containerStart(self, ...)
end

function ISTakeFuel:serverStop(...)
    local original = originalFuelTimedActionMethods.containerServerStop
    local result = original and original(self, ...) or nil
    finishFuelTimedAction(self, true)
    return result
end

function ISTakeFuel:stop(...)
    local result = originalFuelTimedActionMethods.containerStop(self, ...)
    if H.singlePlayer then finishFuelTimedAction(self, true) end
    return result
end

function ISTakeFuel:complete(...)
    local result = originalFuelTimedActionMethods.containerComplete(self, ...)
    finishFuelTimedAction(self, false)
    return result
end

function maintainOutpost(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end

    local allowed, factionInfo = canPlayerManageOutpost(player, runtime)
    if not allowed or not factionInfo then
        reject(player, "not_outpost_owner", "Player cannot manage this outpost")
        return
    end

    local opts = ZRZ.getOutpostSandboxOptions()
    local cost = math.floor(tonumber(opts.maintenanceRubyCost) or 0)
    -- A free maintenance (cost 0 in the sandbox) has nothing to charge;
    -- spendFactionRuby rejects zero amounts.
    local okSpend, spendErr = true, nil
    if cost > 0 then
        okSpend, spendErr = spendFactionRuby(factionInfo.id, cost, "spentOnMaintenance")
    end
    if not okSpend then
        reject(player, spendErr == "insufficient_ruby" and "insufficient_ruby" or "maintenance_failed", "OutCoin insuficiente")
        return
    end

    local refunded = Care.restoreIntegrity(runtime, opts)
    commit("maintenance", player, outpostId, H.usernameOf(player) .. ":refund=" .. tostring(refunded))
    broadcastFactionUpdate(factionInfo.id)
    info(player, "Manutencao aplicada: " .. tostring(definition.name))
end

function setOutpostAutoMaintain(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end

    local allowed, factionInfo = canPlayerManageOutpost(player, runtime)
    if not allowed or not factionInfo then
        reject(player, "not_outpost_owner", "Player cannot manage this outpost")
        return
    end

    local enabled = args and args.enabled == true
    if (runtime.autoMaintain == true) == enabled then return end
    runtime.autoMaintain = enabled or nil
    commit("auto_maintain", player, outpostId, H.usernameOf(player) .. ":" .. tostring(enabled))
end

function upgradeOutpostLevel(player, args)
    if not ready or not state then
        reject(player, "state_not_ready")
        return
    end
    if not outpostsEnabled() then
        reject(player, "system_disabled", "Outposts are disabled")
        return
    end
    local outpostId = ZRZ.trim(args and args.outpostId, 96)
    local definition, runtime = getOutpostState(outpostId)
    if not definition or not runtime then
        reject(player, "outpost_not_found")
        return
    end

    local allowed, factionInfo = canPlayerManageOutpost(player, runtime)
    if not allowed or not factionInfo then
        reject(player, "not_outpost_owner", "Player cannot manage this outpost")
        return
    end

    local opts = ZRZ.getOutpostSandboxOptions()
    local currentLevel = math.max(1, math.floor(tonumber(runtime.level) or 1))
    if currentLevel >= (opts.maxOutpostLevel or 5) then
        reject(player, "max_level_reached", "O posto avancado ja esta no nivel maximo")
        return
    end

    local upgradeCost = math.floor(tonumber(opts.levelUpgradeRubyCost) or 0)
    local okSpend, spendErr = true, nil
    if upgradeCost > 0 then
        okSpend, spendErr = spendFactionRuby(factionInfo.id, upgradeCost, "spentOnLevels")
    end
    if not okSpend then
        reject(player, spendErr == "insufficient_ruby" and "insufficient_ruby" or "level_upgrade_failed", "OutCoin insuficiente")
        return
    end

    local oldMax = runtime.degradationMax
    runtime.level = currentLevel + 1
    if runtime.inventory then
        runtime.inventory.maxItems = ZRZ.outpostInventoryLimit(definition, runtime.level, opts)
    end
    runtime.degradationMax = levelDecayMax(runtime.level, opts)
    runtime.degradationCurrent = math.min(runtime.degradationMax, runtime.degradationCurrent + math.max(0, runtime.degradationMax - oldMax))
    updateContestThreshold(runtime, opts)
    commit("level_up", player, outpostId, tostring(runtime.level))
    broadcastFactionUpdate(factionInfo.id)
    info(player, "Nivel do posto melhorado: " .. tostring(definition.name))
end

function validateFactionOwnerships(changedIds)
    local changed = false
    changedIds = changedIds or {}
    for id, runtime in pairs(state.outposts or {}) do
        local definition = state.definitions and state.definitions[id] or nil
        if definition and runtime and runtime.ownerFactionId and runtime.status == "owned" then
            local factionInfo = ZRZ.Outposts and ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.resolveById and ZRZ.Outposts.Faction.resolveById(runtime.ownerFactionId) or nil
            if not factionInfo then
                appendAudit("faction_dissolved", nil, id, tostring(runtime.ownerFactionNameCached or runtime.ownerFactionId))
                local oldOwnerFactionId = runtime.ownerFactionId
                loseOutpost(definition, runtime, "faction_dissolved")
                changed = true
                changedIds[id] = true
                if oldOwnerFactionId then
                    broadcastFactionUpdate(oldOwnerFactionId)
                end
            elseif runtime.ownerFactionNameCached ~= factionInfo.name then
                runtime.ownerFactionNameCached = factionInfo.name
                changed = true
                changedIds[id] = true
                broadcastFactionUpdate(runtime.ownerFactionId)
            end
        end
    end
    return changed
end

function validateContestBids(changedIds)
    local changed = false
    changedIds = changedIds or {}
    local opts = ZRZ.getOutpostSandboxOptions()
    for outpostId, runtime in pairs(state.outposts or {}) do
        local definition = state.definitions and state.definitions[outpostId] or nil
        if definition and runtime and runtime.contest then
            local outpostChanged = false
            normalizeContestState(runtime)
            local filtered = {}
            for _, bid in ipairs(runtime.contest.bids) do
                local factionId = type(bid) == "table" and ZRZ.trim(bid.factionId, 96) or ""
                local amount = type(bid) == "table" and math.max(0, math.floor(tonumber(bid.ruby) or 0)) or 0
                if type(bid) == "table"
                    and factionId ~= ""
                    and amount > 0
                    and factionId ~= tostring(runtime.ownerFactionId or "")
                    and ZRZ.Outposts
                    and ZRZ.Outposts.Faction
                    and ZRZ.Outposts.Faction.exists
                    and ZRZ.Outposts.Faction.exists(factionId)
                    and contestBidAllowedForFaction(factionId, outpostId, opts)
                then
                    bid.ruby = amount
                    bid.order = math.max(1, math.floor(tonumber(bid.order) or 1))
                    filtered[#filtered + 1] = bid
                else
                    changed = true
                    outpostChanged = true
                end
            end
            if #filtered ~= #runtime.contest.bids then
                runtime.contest.bids = filtered
            end
            local oldWinnerId = runtime.contest.winnerFactionId
            local oldWinnerRuby = runtime.contest.winnerRuby
            recomputeContestWinner(runtime, definition, opts)
            if runtime.contest.winnerFactionId ~= oldWinnerId or runtime.contest.winnerRuby ~= oldWinnerRuby then
                changed = true
                outpostChanged = true
            end
            if outpostChanged then
                changedIds[outpostId] = true
            end
        end
    end
    return changed
end

function expireStaleFuelSessions(nowMs)
    for key, session in pairs(fuelPurchaseSessions) do
        local approvedAt = tonumber(session and session.approvedAt) or 0
        local lastActivityAt = math.max(approvedAt, tonumber(session and session.lastActivityAt) or 0)
        local idleMs = lastActivityAt > 0 and math.max(0, nowMs - lastActivityAt) or 0
        local ageMs = approvedAt > 0 and math.max(0, nowMs - approvedAt) or 0
        if approvedAt <= 0 then
            session.approvedAt = nowMs
            session.lastActivityAt = nowMs
        else
            local settleDelay = session.actionStarted == true and FUEL_SESSION_SETTLE_DELAY_MS or FUEL_SESSION_START_DELAY_MS
            if idleMs >= settleDelay and nowMs >= (tonumber(fuelSessionRetryAt[key]) or 0) then
                fuelSessionRetryAt[key] = nowMs + FUEL_SESSION_RETRY_INTERVAL_MS
                local settled = settleFuelSession(key, nil, "timeout")
                if settled then
                    fuelSessionRetryAt[key] = nil
                elseif ageMs >= FUEL_SESSION_HARD_RETENTION_MS then
                    local detail = tostring(session.vehicleId) .. ":" .. tostring(session.partId) .. ":estimated=" .. tostring(session.estimatedCost or 0)
                    if session.reservationDebited == true then
                        if session.hardRetentionWarned ~= true then
                            session.hardRetentionWarned = true
                            appendAudit("fuel_session_retained", nil, session.outpostId, detail)
                            ZRZ.log("WARN", "Sessao de combustivel retida para preservar reserva bancaria: " .. tostring(key) .. " " .. detail)
                            persistFuelSessions()
                        end
                        fuelSessionRetryAt[key] = nowMs + (60 * 60 * 1000)
                    else
                        removeFuelSessionRecord(key)
                        appendAudit("fuel_session_expired", nil, session.outpostId, detail)
                        persistFuelSessions()
                    end
                end
            end
        end
    end
end

function onDisconnect(player)
    if player then
        local user = H.usernameOf(player)
        H.snapshotRequestAt[user] = nil
        detailSubscriptions[user] = nil
        detailLastSentSignatures[user] = nil
        H.detailRequestAt[user] = nil
        H.overviewRequestAt[user] = nil
        H.mapSubscriptions[user] = nil
        H.mapRequestAt[user] = nil
        playerLocalContexts[user] = nil
    end
    if not ready or not player then return end
    local session = fuelPurchaseSessions[getFuelSessionKey(player)]
    if session then
        session.lastActivityAt = getTimestampMs and getTimestampMs() or session.lastActivityAt
        persistFuelSessions()
    end
end

-- Helpers of the minute maintenance, kept in one table: this file is close to
-- Lua's limit of 200 locals in one chunk.
local Tick = {
    -- When one pass takes long enough to be felt as a server hitch it logs
    -- where the time went (at most once every few minutes), so a slow outpost
    -- tick can be traced from the server log.
    SLOW_LOG_MS = 100,
    SLOW_LOG_INTERVAL_MS = 5 * 60 * 1000,
    lastSlowLogAt = 0,
}

-- Runs fn(...) inside a faction batch: the native faction list and each
-- faction's aliases are read once for the whole pass instead of once per
-- lookup (see ZRZ_OutpostFaction.lua).  Falls back to a plain call.
function Tick.withFactionBatch(fn, ...)
    local faction = ZRZ.Outposts and ZRZ.Outposts.Faction or nil
    if faction and faction.withBatch then return faction.withBatch(fn, ...) end
    return fn(...)
end

function Tick.now()
    return getTimestampMs and getTimestampMs() or 0
end

function Tick.newClock()
    local now = Tick.now()
    return { startedAt = now, last = now, parts = {} }
end

function Tick.mark(clock, name, elapsedMs)
    local now = Tick.now()
    if elapsedMs == nil then
        elapsedMs = now - clock.last
        clock.last = now
    end
    clock.parts[#clock.parts + 1] = name .. "=" .. tostring(elapsedMs)
end

function Tick.report(clock, extra)
    local now = Tick.now()
    local total = now - clock.startedAt
    if total < Tick.SLOW_LOG_MS then return end
    if Tick.lastSlowLogAt > 0 and now - Tick.lastSlowLogAt < Tick.SLOW_LOG_INTERVAL_MS then return end
    Tick.lastSlowLogAt = now
    ZRZ.log("WARN", "Slow outpost tick: " .. tostring(total) .. "ms [" .. table.concat(clock.parts, " ") .. "] " .. tostring(extra or ""))
end

function Tick.maintenance()
    if not ready then return end
    local clock = Tick.newClock()
    local opts = ZRZ.getOutpostSandboxOptions()
    local nowMs = getTimestampMs and getTimestampMs() or 0
    expireStaleFuelSessions(nowMs)
    if not outpostsEnabled() then
        local worldHour = ZRZ.getWorldAgeHours()
        local disabledDirtyIds = {}
        for id, runtime in pairs(state.outposts or {}) do
            local definition = state.definitions and state.definitions[id] or nil
            if definition and runtime and runtime.status == "owned" then
                if syncLootCycleClock(runtime, definition, opts, worldHour) then
                    softDirty = true
                    disabledDirtyIds[id] = true
                end
                if tonumber(runtime.loot.lastGenerationWorldHour) ~= tonumber(worldHour) then
                    runtime.loot.lastGenerationWorldHour = worldHour
                    softDirty = true
                    disabledDirtyIds[id] = true
                end
            end
        end
        if softDirty and (lastSoftPersistMs <= 0 or nowMs - lastSoftPersistMs >= SOFT_PERSIST_INTERVAL_MS) then
            if H.hasTableEntries(disabledDirtyIds) then
                persistOutposts(disabledDirtyIds)
            else
                persistRuntimeState()
            end
            lastSoftPersistMs = nowMs
            softDirty = false
        end
        return
    end
    local changedIds = {}
    local dirtyOutpostIds = {}
    local factionsToBroadcast = {}
    local zombieSampleStartedAt = getTimestampMs and getTimestampMs() or 0
    local zombieCounts = countZombiesForOwnedOutposts()
    local zombieSampleFinishedAt = getTimestampMs and getTimestampMs() or zombieSampleStartedAt
    Tick.mark(clock, "zombies")
    local ownedMs, lootMs, outpostCount = 0, 0, 0
    if zombieSampleFinishedAt - zombieSampleStartedAt >= 100 then
        local cell = getCell()
        local zombies = cell and cell:getZombieList()
        ZRZ.log("WARN", "Slow outpost zombie sample: " .. tostring(zombieSampleFinishedAt - zombieSampleStartedAt)
            .. "ms zombies=" .. tostring(zombies and zombies:size() or 0)
            .. " outposts=" .. tostring(ZRZ.countTableKeys(state.outposts)))
    end
    for id, runtime in pairs(state.outposts or {}) do
        local definition = state.definitions and state.definitions[id] or nil
        local stageStartedAt = Tick.now()
        outpostCount = outpostCount + 1
        local publicChanged, _, stateTouched = processOwnedOutpostTick(definition, runtime, opts, nowMs, zombieCounts[id])
        local lootStartedAt = Tick.now()
        ownedMs = ownedMs + (lootStartedAt - stageStartedAt)
        if stateTouched then
            softDirty = true
            dirtyOutpostIds[id] = true
        end
        if publicChanged then
            changedIds[id] = true
            dirtyOutpostIds[id] = true
            if runtime and runtime.ownerFactionId then
                factionsToBroadcast[runtime.ownerFactionId] = true
            end
        end
        local lootChanged, lootStateTouched = processLootGenerationTick(definition, runtime, opts)
        lootMs = lootMs + (Tick.now() - lootStartedAt)
        if lootStateTouched then
            softDirty = true
            dirtyOutpostIds[id] = true
        end
        if lootChanged then
            changedIds[id] = true
            dirtyOutpostIds[id] = true
        end
    end
    Tick.mark(clock, "owned", ownedMs)
    Tick.mark(clock, "loot", lootMs)
    clock.last = Tick.now()
    if processOnlineRubyTick(opts) then
        softDirty = true
    end
    Tick.mark(clock, "ruby")
    -- Context snapshots also carry the player's faction identity. Refresh them
    -- once per minute so faction joins/leaves take effect without a reconnect.
    trackOnlinePlayerContexts()
    Tick.mark(clock, "contexts")
    validateFactionOwnerships(changedIds)
    Tick.mark(clock, "owners")
    validateContestBids(changedIds)
    Tick.mark(clock, "bids")
    for id in pairs(changedIds) do dirtyOutpostIds[id] = true end
    if pruneDeadFactionRuntime() then
        softDirty = true
    end
    Tick.mark(clock, "prune")
    for factionId in pairs(factionsToBroadcast) do broadcastFactionUpdate(factionId) end
    Tick.mark(clock, "broadcast")
    local hasPublicChanges = H.hasTableEntries(changedIds)
    if hasPublicChanges then
        state.stateRevision = state.stateRevision + 1
        persistOutposts(dirtyOutpostIds)
        lastSoftPersistMs = nowMs
        softDirty = false
        local ids = {}
        for id in pairs(changedIds) do ids[#ids + 1] = id end
        local publicIds = {}
        for _, id in ipairs(ids) do
            if publicSummaryChanged(id) then publicIds[#publicIds + 1] = id end
        end
        if #publicIds > 0 then
            mapRevision = mapRevision + 1
            mapSnapshotCache.payload = nil
            sendMapSubscribers("outpostMapPatch", publicMapPatch(publicIds))
        end
        for _, id in ipairs(ids) do broadcastSubscribedOutpostDetail(id) end
    elseif softDirty and (lastSoftPersistMs <= 0 or nowMs - lastSoftPersistMs >= SOFT_PERSIST_INTERVAL_MS) then
        if H.hasTableEntries(dirtyOutpostIds) then
            persistOutposts(dirtyOutpostIds)
        else
            persistRuntimeState()
        end
        lastSoftPersistMs = nowMs
        softDirty = false
    end
    Tick.mark(clock, "publish")
    local players = getOnlinePlayers()
    Tick.report(clock, "outposts=" .. tostring(outpostCount)
        .. " players=" .. tostring(players and players:size() or 0))
end

function onTick()
    Tick.withFactionBatch(Tick.maintenance)
end

-- Native faction removal does not provide a reliable server-side Lua event in
-- every B42 environment.  Do a small, isolated ownership reconciliation so a
-- dissolved faction releases its outposts within seconds instead of waiting
-- for the one-minute maintenance cycle above.
local function pollFactionOwnership()
    if not ready or not outpostsEnabled() then return end
    local now = getTimestampMs and getTimestampMs() or 0
    if now - lastFactionOwnershipPollAt < FACTION_OWNERSHIP_POLL_MS then return end
    lastFactionOwnershipPollAt = now

    local changedIds = {}
    Tick.withFactionBatch(validateFactionOwnerships, changedIds)
    for outpostId in pairs(changedIds) do
        commit("faction_ownership_reconciled", nil, outpostId, "poll")
    end
end

function onClientCommand(module, command, player, args)
    if module ~= H.MODULE then return end
    args = args or {}
    if not ready and not ensureStateLoaded() then
        H.sendOne(player, "notReady", { reason = "state_not_ready" })
        return
    end

    -- An outpost that has hired a keeper sells through them. When the
    -- keeper is dead, gone or starving, buying over the counter is refused
    -- here and the player is told why (ZRZ_OutpostNPCServer).
    if ZRZ.Outposts.NPC and ZRZ.Outposts.NPC.blocksCommand then
        local ok, blocked = pcall(ZRZ.Outposts.NPC.blocksCommand, player, command, args)
        if ok and blocked then return end
    end

    if command == "requestSnapshot" then
        if H.allowSnapshotRequest(player) then
            sendSnapshot(player)
        end
        return
    end

    if command == "requestMapSnapshot" then
        if H.allowMapSnapshotRequest(player) then
            H.subscribeMap(player)
            sendMapSnapshot(player)
        end
        return
    end

    if command == "requestOutpostDetail" then
        if H.allowDetailRequest(player, args.outpostId) then
            sendOutpostDetail(player, args.outpostId, true, false)
        end
        return
    end

    if command == "requestLocalContext" then
        trackPlayerContext(player)
        return
    end

    if command == "closeOutpostDetail" then
        local user = H.usernameOf(player)
        local subscription = detailSubscriptions[user]
        if not args.outpostId or not subscription or tostring(subscription.outpostId) == tostring(args.outpostId) then
            detailSubscriptions[user] = nil
            detailLastSentSignatures[user] = nil
        end
        return
    end

    if command == "requestPlayerOverview" then
        if H.allowOverviewRequest(player) then sendPlayerOverview(player) end
        return
    end

    if command == "requestAdminSnapshot" then
        if not ready then reject(player, "state_not_ready") return end
        if not H.isStaff(player) then reject(player, "admin_required") return end
        if not H.allowAdminSnapshotRequest(player) then return end
        sendSnapshot(player, true, true)
        return
    end

    if command == "requestClaimOutpost" then
        claimOutpost(player, args)
        return
    end

    if command == "requestReplaceGenerator" then
        replaceGenerator(player, args)
        return
    end

    if command == "requestSetOutpostGeneratorActive" then
        setOutpostGeneratorActive(player, args)
        return
    end

    if command == "requestMaintainOutpost" then
        maintainOutpost(player, args)
        return
    end

    if command == "requestSetOutpostAutoMaintain" then
        setOutpostAutoMaintain(player, args)
        return
    end

    if command == "requestFuelPurchaseStart" then
        requestFuelPurchaseStart(player, args)
        return
    end

    if command == "requestCancelFuelPurchase" then
        cancelFuelPurchase(player, args)
        return
    end

    if command == "requestFinalizeFuelPurchase" then
        finalizeFuelPurchase(player, args)
        return
    end

    if command == "requestContestBid" then
        placeContestBid(player, args)
        return
    end

    if command == "requestUpgradeOutpostLevel" then
        upgradeOutpostLevel(player, args)
        return
    end

    if command == "requestWithdrawOutpostItem" then
        withdrawOutpostItem(player, args)
        return
    end

    if command == "requestSendOutpostItemToShop" then
        sendOutpostItemToShop(player, args)
        return
    end

    if command == "requestBuyOutpostListing" then
        buyOutpostListing(player, args)
        return
    end

    if command == "requestSetOutpostItemPrice" then
        setOutpostItemPrice(player, args)
        return
    end

    if command == "requestDistributeOutpostTreasury" then
        distributeOutpostTreasury(player, args)
        return
    end

    if command == "requestSetOutpostShopRates" then
        setOutpostShopRates(player, args)
        return
    end

    if command == "requestAbandonOutpost" then
        abandonOutpost(player, args)
        return
    end

    if command == "requestAdminReleaseOutpost" then
        forceReleaseOutpost(player, args)
        return
    end

    if command == "requestAdminCreateOutpost" then
        adminCreateOutpost(player, args)
        return
    end

    if command == "requestAdminDeleteOutpost" then
        adminDeleteOutpost(player, args)
        return
    end

    if command == "requestAdminResizeOutpostArea" then
        adminResizeOutpostArea(player, args)
        return
    end

    if command == "requestSetOutpostTreasurer" then
        setOutpostTreasurer(player, args)
        return
    end

    if not ready then
        reject(player, "state_not_ready")
        return
    end

    if not H.isStaff(player) then
        reject(player, "admin_required")
        return
    end

    if command == "reloadEditableOutpostData" then
        if ZRZ.LoadEditableOutpostData then
            ZRZ.LoadEditableOutpostData(state, true)
            local materializedProfiles = materializeOutpostProfiles(state, false)
            if materializedProfiles > 0 and ZRZ.SaveEditableOutpostData then
                ZRZ.SaveEditableOutpostData(state)
            end
            commit("reload_data", player, nil, "outpost_editable_files")
        else
            reject(player, "editable_loader_missing")
        end
        return
    end

    if command == "saveAdminOutpostConfig" then
        saveAdminOutpostConfig(player, args)
        return
    end

    if command == "saveCategoryLootTemplate" then
        saveCategoryLootTemplate(player, args, false)
        return
    end

    if command == "applyCategoryLootTemplate" then
        saveCategoryLootTemplate(player, args, true)
        return
    end

    if command == "restoreBundledCategoryLootTemplate" then
        restoreBundledCategoryLootTemplate(player, args)
        return
    end

    if command == "resetOutpostToCategoryTemplate" then
        resetOutpostToCategoryTemplate(player, args)
        return
    end

    if command == "requestAdminFactionLedger" then
        if ZRZ.Outposts.FactionAdmin then ZRZ.Outposts.FactionAdmin.sendList(player) end
        return
    end

    if command == "requestAdminAdjustFactionRuby" then
        if ZRZ.Outposts.FactionAdmin then ZRZ.Outposts.FactionAdmin.adjustRuby(player, args) end
        return
    end

    reject(player, "unknown_command")
end

function onInitGlobalModData()
    ensureStateLoaded()
end

function onZombieDead(zombie)
    if not ready or not outpostsEnabled() or not zombie then return end
    -- Killing a person earns no ruby: the reward is for clearing walkers.
    if ZRZ.isNPCBody then
        local ok, person = pcall(ZRZ.isNPCBody, zombie)
        if ok and person then return end
    end
    local killer = nil
    local okGet, killerResult = pcall(function() return zombie:getAttackedBy() end)
    if okGet then killer = killerResult end
    if not killer then return end

    local isPlayer = false
    pcall(function() isPlayer = instanceof(killer, "IsoPlayer") end)
    if not isPlayer then return end

    local factionInfo = ZRZ.Outposts and ZRZ.Outposts.Faction and ZRZ.Outposts.Faction.resolvePlayerFaction and ZRZ.Outposts.Faction.resolvePlayerFaction(killer) or nil
    if not factionInfo then return end

    if awardFactionRuby(factionInfo.id, 1, "kills") then
        broadcastFactionUpdate(factionInfo.id)
    end
end

ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.Server = ZRZ.Outposts.Server or {}
ZRZ.Outposts.Server.isReady = function() return ready end
ZRZ.Outposts.Server.getState = function() return state end
ZRZ.Outposts.Server.getDefinitions = function() return state and state.definitions or {} end
ZRZ.Outposts.Server.getRuntimeStates = function() return state and state.outposts or {} end
ZRZ.Outposts.Server.sendOne = H.sendOne
ZRZ.Outposts.Server.sendAll = H.sendAll
ZRZ.Outposts.Server.sendMapSnapshot = sendMapSnapshot
ZRZ.Outposts.Server.sendMapSnapshotToSubscribers = sendMapSnapshotToSubscribers
ZRZ.Outposts.Server.trackPlayerContext = trackPlayerContext
ZRZ.Outposts.Server.commit = commit
ZRZ.Outposts.Server.persist = persist
ZRZ.Outposts.Server.reject = reject
ZRZ.Outposts.Server.info = info
ZRZ.Outposts.Server.getFactionRuntime = getFactionRuntime
ZRZ.Outposts.Server.broadcastFactionUpdate = broadcastFactionUpdate
-- The ruby purse, for satellite systems (the outpost keeper hires and pays
-- wages through these two).
ZRZ.Outposts.Server.spendFactionRuby = spendFactionRuby
ZRZ.Outposts.Server.awardFactionRuby = function(factionId, amount, statKey)
    return awardFactionRuby(factionId, amount, statKey)
end
-- The linked generator, for the keeper who refuels and repairs it:
-- generator (or nil), observed (false: its ground is not loaded).
-- For the depot (ZRZ_OutpostDepot.lua): who may hand supplies in, and where.
ZRZ.Outposts.Server.getOutpostState = getOutpostState
ZRZ.Outposts.Server.outpostsEnabled = outpostsEnabled
ZRZ.Outposts.Server.canPlayerManageOutpost = canPlayerManageOutpost
ZRZ.Outposts.Server.playerInsideOutpost = playerInsideOutpost
ZRZ.Outposts.Server.findLinkedGenerator = function(runtime)
    if isAdminPowered(runtime) then return nil, false end
    return findGeneratorObjectAt(runtime)
end

Events.OnInitGlobalModData.Add(onInitGlobalModData)
Events.OnClientCommand.Add(onClientCommand)
Events.EveryOneMinute.Add(onTick)
Events.OnTick.Add(pollFactionOwnership)
Events.OnZombieDead.Add(onZombieDead)
if Events.OnDisconnect then Events.OnDisconnect.Add(onDisconnect) end

