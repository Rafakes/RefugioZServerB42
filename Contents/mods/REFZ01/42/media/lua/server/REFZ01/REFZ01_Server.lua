if isClient() and not isServer() then return end

local STATE_BROADCAST_RADIUS = 30
local STATE_REQUEST_RADIUS = 30
local ADMIN_ACTION_RADIUS = 4
local SET_INFINITE_COOLDOWN_MS = 1000
local STATE_REQUEST_COOLDOWN_MS = 1000
local MAX_GENERATORS_PER_MAINTENANCE = 20

local state = {
    generators = {},
}
local requestCooldowns = {}
local maintenanceCursor = 1
-- chunk key -> keys of state.generators in that chunk; nil = rebuild on the next chunk load
local generatorsByChunk = nil
local generatorCount = 0

local function nowMs()
    if getTimestampMs then return getTimestampMs() end
    return math.floor((os.time() or 0) * 1000)
end

local function usernameOf(playerObj)
    if not playerObj or not playerObj.getUsername then return "" end
    local ok, username = pcall(function() return playerObj:getUsername() end)
    if ok and username then return tostring(username) end
    return ""
end

local function logReject(playerObj, reason, detail)
    print("[REFZ01] rejected " .. tostring(reason) .. " player=" .. tostring(usernameOf(playerObj)) .. " detail=" .. tostring(detail or ""))
end

local function cooldownKey(playerObj, command)
    return tostring(usernameOf(playerObj)) .. ":" .. tostring(command)
end

local function allowCommand(playerObj, command, cooldown)
    local key = cooldownKey(playerObj, command)
    local now = nowMs()
    local previous = requestCooldowns[key]
    if previous and now - previous < cooldown then
        return false
    end
    requestCooldowns[key] = now
    return true
end

local function sendNotice(playerObj, message)
    if not playerObj or not message then return end
    if isClient() and isServer() then
        triggerEvent("OnServerCommand", REFZ01.MODULE, REFZ01.Command.Notice, { message = message })
    else
        sendServerCommand(playerObj, REFZ01.MODULE, REFZ01.Command.Notice, { message = message })
    end
end

local function sendGeneratorState(playerObj, x, y, z, enabled)
    if not playerObj then return end
    local args = { x = x, y = y, z = z, enabled = enabled == true }
    if isClient() and isServer() then
        triggerEvent("OnServerCommand", REFZ01.MODULE, REFZ01.Command.State, args)
    else
        sendServerCommand(playerObj, REFZ01.MODULE, REFZ01.Command.State, args)
    end
end

local function distance2D(playerObj, x, y)
    local dx = (playerObj:getX() or 0) - x
    local dy = (playerObj:getY() or 0) - y
    return math.sqrt(dx * dx + dy * dy)
end

local function isPlayerNear(playerObj, x, y, z, radius)
    if not playerObj then return false end
    return distance2D(playerObj, x, y) <= radius and math.abs((playerObj:getZ() or 0) - z) <= 1
end

local function broadcastGeneratorStateNearby(x, y, z, enabled, radius, fallbackPlayer)
    radius = tonumber(radius) or STATE_BROADCAST_RADIUS
    local sentFallback = false
    if not getOnlinePlayers then
        if fallbackPlayer then sendGeneratorState(fallbackPlayer, x, y, z, enabled) end
        return
    end

    local players = getOnlinePlayers()
    if not players then
        if fallbackPlayer then sendGeneratorState(fallbackPlayer, x, y, z, enabled) end
        return
    end

    for index = 0, players:size() - 1 do
        local playerObj = players:get(index)
        if isPlayerNear(playerObj, x, y, z, radius) then
            sendGeneratorState(playerObj, x, y, z, enabled)
            if fallbackPlayer and playerObj == fallbackPlayer then sentFallback = true end
        end
    end

    if fallbackPlayer and not sentFallback then
        sendGeneratorState(fallbackPlayer, x, y, z, enabled)
    end
end

local function persist()
    generatorsByChunk = nil
    local store = ModData.getOrCreate(REFZ01.STORE_KEY)
    store.generators = {}
    for key, entry in pairs(state.generators or {}) do
        if entry and entry.enabled == true then
            store.generators[key] = {
                x = math.floor(tonumber(entry.x) or 0),
                y = math.floor(tonumber(entry.y) or 0),
                z = math.floor(tonumber(entry.z) or 0),
                enabled = true,
            }
        end
    end
end

local function loadState()
    state.generators = {}
    local store = ModData.getOrCreate(REFZ01.STORE_KEY)
    local saved = store and store.generators or {}
    for key, entry in pairs(saved) do
        local x = tonumber(entry and entry.x)
        local y = tonumber(entry and entry.y)
        local z = tonumber(entry and entry.z)
        local safeKey = REFZ01.keyFromCoords(x, y, z)
        if safeKey and entry.enabled == true then
            state.generators[safeKey] = {
                x = math.floor(x),
                y = math.floor(y),
                z = math.floor(z),
                enabled = true,
            }
        end
    end
    persist()
end

local function findGeneratorAt(x, y, z)
    local cell = getCell()
    if not cell then return nil end
    local square = cell:getGridSquare(math.floor(x), math.floor(y), math.floor(z))
    return REFZ01.findGeneratorOnSquare(square)
end

local function setGeneratorInfiniteFlag(generator, enabled)
    if not generator or not generator.getModData then return end
    local ok, modData = pcall(function() return generator:getModData() end)
    if not ok or not modData then return end

    local value = enabled == true
    if modData[REFZ01.FLAG_KEY] == value then return end
    modData[REFZ01.FLAG_KEY] = value
    if generator.transmitModData then
        pcall(function() generator:transmitModData() end)
    end
end

local function topUpGenerator(generator)
    if not generator then return false end
    local changed = false

    local okActivated, activated = pcall(function() return generator:isActivated() end)
    local wasInactive = okActivated and activated ~= true

    local okFuel, fuel = pcall(function() return generator:getFuel() end)
    if okFuel and (tonumber(fuel) or 0) < 100 then
        pcall(function() generator:setFuel(100) end)
        changed = true
    end

    local okCondition, condition = pcall(function() return generator:getCondition() end)
    if okCondition and (tonumber(condition) or 0) < 100 then
        pcall(function() generator:setCondition(100) end)
        changed = true
    elseif not okCondition then
        pcall(function() generator:setCondition(100) end)
        changed = true
    end

    -- Only reactivate + sync when reviving a starved/off generator. A plain
    -- fuel/condition top-up must NOT call sync()/setConnected() on a generator
    -- that is already running: re-transmitting the object re-evaluates the
    -- building's power connection and can knock it offline or leave the
    -- on/off button stuck.
    if wasInactive then
        pcall(function() generator:setActivated(true) end)
        changed = true
        if generator.sync then
            pcall(function() generator:sync() end)
        end
    end

    return changed
end

local function requestGeneratorState(playerObj, args)
    if not allowCommand(playerObj, REFZ01.Command.RequestState, STATE_REQUEST_COOLDOWN_MS) then return end

    local x = math.floor(tonumber(args and args.x) or 0)
    local y = math.floor(tonumber(args and args.y) or 0)
    local z = math.floor(tonumber(args and args.z) or -1)
    local key = REFZ01.keyFromCoords(x, y, z)
    if not key or z < 0 then
        logReject(playerObj, "invalid_state_request", key)
        return
    end

    if not isPlayerNear(playerObj, x, y, z, STATE_REQUEST_RADIUS) then
        logReject(playerObj, "state_request_too_far", key)
        return
    end

    local generator = findGeneratorAt(x, y, z)
    if not generator then
        sendGeneratorState(playerObj, x, y, z, false)
        return
    end

    local enabled = state.generators[key] and state.generators[key].enabled == true
    if enabled then
        setGeneratorInfiniteFlag(generator, true)
        topUpGenerator(generator)
    end
    sendGeneratorState(playerObj, x, y, z, enabled)
end

local function setInfinite(playerObj, args)
    if not allowCommand(playerObj, REFZ01.Command.SetInfinite, SET_INFINITE_COOLDOWN_MS) then return end

    if not REFZ01.isAdmin(playerObj) then
        logReject(playerObj, "admin_only")
        sendNotice(playerObj, REFZ01.Text.AdminOnly)
        return
    end

    local x = math.floor(tonumber(args and args.x) or 0)
    local y = math.floor(tonumber(args and args.y) or 0)
    local z = math.floor(tonumber(args and args.z) or -1)
    local key = REFZ01.keyFromCoords(x, y, z)
    if not key or z < 0 then
        logReject(playerObj, "invalid_generator", key)
        sendNotice(playerObj, REFZ01.Text.GeneratorMissing)
        return
    end

    if not isPlayerNear(playerObj, x, y, z, ADMIN_ACTION_RADIUS) then
        logReject(playerObj, "too_far", key)
        sendNotice(playerObj, REFZ01.Text.TooFar)
        return
    end

    local generator = findGeneratorAt(x, y, z)
    if not generator then
        logReject(playerObj, "generator_missing", key)
        sendNotice(playerObj, REFZ01.Text.GeneratorMissing)
        return
    end

    local enabled = args and args.enabled == true
    if not enabled then
        state.generators[key] = nil
        setGeneratorInfiniteFlag(generator, false)
        persist()
        broadcastGeneratorStateNearby(x, y, z, false, STATE_BROADCAST_RADIUS, playerObj)
        sendNotice(playerObj, REFZ01.Text.Disabled)
        print("[REFZ01] Infinite generator disabled by " .. tostring(usernameOf(playerObj)) .. " at " .. key)
        return
    end

    state.generators[key] = {
        x = x,
        y = y,
        z = z,
        enabled = true,
    }
    setGeneratorInfiniteFlag(generator, true)
    topUpGenerator(generator)
    persist()
    broadcastGeneratorStateNearby(x, y, z, true, STATE_BROADCAST_RADIUS, playerObj)
    sendNotice(playerObj, REFZ01.Text.Enabled)
    print("[REFZ01] Infinite generator enabled by " .. tostring(usernameOf(playerObj)) .. " at " .. key)
end

local function collectGeneratorKeys()
    local keys = {}
    for key in pairs(state.generators or {}) do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

local function maintainInfiniteGenerators()
    local keys = collectGeneratorKeys()
    local total = #keys
    if total <= 0 then
        maintenanceCursor = 1
        return
    end

    local limit = math.min(MAX_GENERATORS_PER_MAINTENANCE, total)
    for _ = 1, limit do
        if maintenanceCursor > total then maintenanceCursor = 1 end
        local key = keys[maintenanceCursor]
        maintenanceCursor = maintenanceCursor + 1
        local entry = state.generators[key]
        if entry and entry.enabled == true then
            local generator = findGeneratorAt(entry.x, entry.y, entry.z)
            if generator then
                setGeneratorInfiniteFlag(generator, true)
                topUpGenerator(generator)
            end
        else
            state.generators[key] = nil
        end
    end
end

-- LoadGridsquare fires for every square the server streams in (thousands a second), so the check
-- runs once per chunk (LoadChunk, fired after all its squares are loaded) against the generators
-- grouped by chunk. With no infinite generator in the chunk it costs a couple of calls.
local CHUNK_SIZE = 8

local function chunkKey(cx, cy)
    return cx * 100000 + cy
end

local function rebuildGeneratorIndex()
    generatorsByChunk = {}
    generatorCount = 0
    for key, entry in pairs(state.generators) do
        local ck = chunkKey(math.floor(entry.x / CHUNK_SIZE), math.floor(entry.y / CHUNK_SIZE))
        local list = generatorsByChunk[ck]
        if not list then
            list = {}
            generatorsByChunk[ck] = list
        end
        list[#list + 1] = key
        generatorCount = generatorCount + 1
    end
end

local function anySquareOf(chunk)
    local square = chunk:getGridSquare(0, 0, 0)
    if square then return square end
    for z = chunk:getMinLevel(), chunk:getMaxLevel() do
        for x = 0, CHUNK_SIZE - 1 do
            for y = 0, CHUNK_SIZE - 1 do
                square = chunk:getGridSquare(x, y, z)
                if square then return square end
            end
        end
    end
    return nil
end

local function onLoadChunk(chunk)
    if not generatorsByChunk then rebuildGeneratorIndex() end
    if generatorCount == 0 or not chunk then return end
    local first = anySquareOf(chunk)
    if not first then return end
    local cx = math.floor(first:getX() / CHUNK_SIZE)
    local cy = math.floor(first:getY() / CHUNK_SIZE)
    local list = generatorsByChunk[chunkKey(cx, cy)]
    if not list then return end

    for i = 1, #list do
        local entry = state.generators[list[i]]
        if entry and entry.enabled == true then
            local square = chunk:getGridSquare(entry.x - cx * CHUNK_SIZE, entry.y - cy * CHUNK_SIZE, entry.z)
            local generator = REFZ01.findGeneratorOnSquare(square)
            if generator then
                setGeneratorInfiniteFlag(generator, true)
                topUpGenerator(generator)
            end
        end
    end
end

local function onObjectRemoved(obj)
    if not REFZ01.isGeneratorObject(obj) then return end
    local x, y, z = REFZ01.generatorCoords(obj)
    local key = REFZ01.keyFromCoords(x, y, z)
    if not key or not state.generators[key] then return end

    state.generators[key] = nil
    persist()
    broadcastGeneratorStateNearby(x, y, z, false, STATE_BROADCAST_RADIUS)
    print("[REFZ01] Infinite generator entry cleared (object removed) at " .. key)
end

local function onClientCommand(module, command, playerObj, args)
    if module ~= REFZ01.MODULE then return end
    if command == REFZ01.Command.SetInfinite then
        setInfinite(playerObj, args)
    elseif command == REFZ01.Command.RequestState then
        requestGeneratorState(playerObj, args)
    end
end

Events.OnInitGlobalModData.Add(loadState)
Events.OnClientCommand.Add(onClientCommand)
if Events.LoadChunk then
    Events.LoadChunk.Add(onLoadChunk)
end
if Events.OnObjectAboutToBeRemoved then
    Events.OnObjectAboutToBeRemoved.Add(onObjectRemoved)
end
if Events.EveryTenMinutes then
    Events.EveryTenMinutes.Add(maintainInfiniteGenerators)
elseif Events.EveryHours then
    Events.EveryHours.Add(maintainInfiniteGenerators)
end