require "REFZ04/Shared"

-- Applies the authoritative state broadcast and keeps colored native
-- IsoLightSources around every active neon vehicle near a local player, so
-- the ground, players and zombies around the car are lit by the game's own
-- lighting. Lights are client-side only: each client builds its own from the
-- synced part state, so they add no network traffic.

local NativeLights = {}

local lights = {}
local seenVehicles = {}
local desiredTiles = {}
local desiredXs = {}
local desiredYs = {}
local nearbyXs = {}
local nearbyYs = {}
local nearbyCount = 0
local lightPos = Vector3f.new()
local nextUpdate = 0
local loggedError = false

local function removeRecord(vehicleId)
    local record = lights[vehicleId]
    if not record then return end

    local cell = getCell()
    for tileKey, source in pairs(record.sources) do
        if cell then
            cell:removeLamppost(source)
        end
        record.sources[tileKey] = nil
    end
    lights[vehicleId] = nil
end

local function removeAll()
    for vehicleId in pairs(lights) do
        removeRecord(vehicleId)
    end
end

local function activeState(vehicle)
    if not vehicle or not vehicle:getScript() then return nil end
    if not vehicle:getSquare() then return nil end
    if vehicle:getBatteryCharge() <= 0.0 then return nil end

    local part = REFZ04.getInstalledPart(vehicle)
    local state = part and REFZ04.readState(part)
    if not state or state.enabled ~= true then return nil end
    return state
end

-- Lights only matter where a local player can see them. Every client builds
-- its own lights, so vehicles far from this client's players are skipped.
local function gatherLocalPlayers()
    nearbyCount = 0
    for index = 0, getNumActivePlayers() - 1 do
        local player = getSpecificPlayer(index)
        if player then
            nearbyCount = nearbyCount + 1
            nearbyXs[nearbyCount] = player:getX()
            nearbyYs[nearbyCount] = player:getY()
        end
    end
end

local function isNearLocalPlayer(vehicle, maxDistance)
    local x = vehicle:getX()
    local y = vehicle:getY()
    local limit = maxDistance * maxDistance
    for index = 1, nearbyCount do
        local dx = x - nearbyXs[index]
        local dy = y - nearbyYs[index]
        if dx * dx + dy * dy <= limit then return true end
    end
    return false
end

local function addTile(vehicle, localX, localZ)
    vehicle:getWorldPos(localX, 0.0, localZ, lightPos)
    local x = math.floor(lightPos:x())
    local y = math.floor(lightPos:y())
    local tileKey = x .. "," .. y
    desiredTiles[tileKey] = true
    desiredXs[tileKey] = x
    desiredYs[tileKey] = y
end

local function updateVehicle(cell, vehicle, state, now)
    local vehicleId = vehicle:getId()
    seenVehicles[vehicleId] = true

    local colorIndex = REFZ04.normalizedColorIndex(state.color)
    local z = math.floor(vehicle:getZ())
    local radius = math.floor(tonumber(REFZ04.NATIVE_LIGHT_RADIUS) or 3)
    local style = colorIndex .. ":" .. z .. ":" .. radius

    -- Every lamppost add/remove makes the game recalculate lighting. A fast
    -- car changes tiles several times per second, so while it is fast its
    -- lights are moved at a slower rate and briefly trail behind.
    local record = lights[vehicleId]
    if record and record.style == style and now < record.nextMove then
        return
    end

    local script = vehicle:getScript()
    local extents = script:getShadowExtents()
    local offset = script:getShadowOffset()
    local centerX = offset and offset:x() or 0.0
    local centerZ = offset and offset:y() or 0.0
    local length = extents and extents:y() or 0.0
    local width = extents and extents:x() or 0.0

    -- The vehicle model's ambient colour is the light on the square under its
    -- centre (IsoGridSquare.interpolateLight), so a light under the car tints
    -- the whole body. Lights sit around the car instead, at least `radius`
    -- tiles from the centre, so they light the ground and people next to it
    -- while barely reaching the square the body samples.
    local margin = tonumber(REFZ04.NATIVE_LIGHT_MARGIN) or 0.5
    local side = math.max(width * 0.5 + margin, radius)
    local ends = math.max(length * 0.5 + margin, radius)

    for tileKey in pairs(desiredTiles) do
        desiredTiles[tileKey] = nil
        desiredXs[tileKey] = nil
        desiredYs[tileKey] = nil
    end
    if length > (tonumber(REFZ04.NATIVE_LIGHT_SPLIT_LENGTH) or 5.5) then
        addTile(vehicle, centerX + side, centerZ + length * 0.25)
        addTile(vehicle, centerX - side, centerZ + length * 0.25)
        addTile(vehicle, centerX + side, centerZ - length * 0.25)
        addTile(vehicle, centerX - side, centerZ - length * 0.25)
    else
        addTile(vehicle, centerX + side, centerZ)
        addTile(vehicle, centerX - side, centerZ)
    end
    addTile(vehicle, centerX, centerZ + ends)
    addTile(vehicle, centerX, centerZ - ends)

    if record and record.style ~= style then
        removeRecord(vehicleId)
        record = nil
    end
    if not record then
        record = { style = style, sources = {}, nextMove = 0 }
        lights[vehicleId] = record
    end

    -- Only touch the lights whose tile actually changed.
    local changed = false
    for tileKey, source in pairs(record.sources) do
        if not desiredTiles[tileKey] then
            cell:removeLamppost(source)
            record.sources[tileKey] = nil
            changed = true
        end
    end

    local color = REFZ04.Colors[colorIndex]
    local intensity = tonumber(REFZ04.NATIVE_LIGHT_INTENSITY) or 0.85
    local r = math.min(1.0, color.r * intensity)
    local g = math.min(1.0, color.g * intensity)
    local b = math.min(1.0, color.b * intensity)
    for tileKey in pairs(desiredTiles) do
        if not record.sources[tileKey] then
            record.sources[tileKey] = cell:addLamppost(
                desiredXs[tileKey], desiredYs[tileKey], z, r, g, b, radius)
            changed = true
        end
    end

    local fastKmh = tonumber(REFZ04.NATIVE_LIGHT_FAST_KMH) or 30
    if changed and math.abs(vehicle:getCurrentSpeedKmHour()) > fastKmh then
        record.nextMove = now + (tonumber(REFZ04.NATIVE_LIGHT_FAST_MOVE_MS) or 600)
    else
        record.nextMove = 0
    end
end

local function update(now)
    local cell = getCell()
    if not cell then return end

    if not REFZ04.isNativeLightEnabled() then
        removeAll()
        return
    end

    for vehicleId in pairs(seenVehicles) do
        seenVehicles[vehicleId] = nil
    end

    gatherLocalPlayers()
    local maxDistance = tonumber(REFZ04.NATIVE_LIGHT_MAX_DISTANCE) or 35

    local vehicles = cell:getVehicles()
    if vehicles and nearbyCount > 0 then
        local iterator = vehicles:iterator()
        while iterator:hasNext() do
            local vehicle = iterator:next()
            if vehicle and isNearLocalPlayer(vehicle, maxDistance) then
                local state = activeState(vehicle)
                if state then
                    updateVehicle(cell, vehicle, state, now)
                end
            end
        end
    end

    for vehicleId in pairs(lights) do
        if not seenVehicles[vehicleId] then
            removeRecord(vehicleId)
        end
    end
end

function NativeLights.invalidate()
    nextUpdate = 0
end

local function onTick()
    local now = getTimestampMs()
    if now < nextUpdate then return end
    nextUpdate = now + (tonumber(REFZ04.NATIVE_LIGHT_UPDATE_MS) or 200)

    local ok, err = pcall(update, now)
    if not ok and not loggedError then
        loggedError = true
        print("[REFZ04] native light error: " .. tostring(err))
    end
end

local function onServerCommand(module, command, args)
    if module ~= REFZ04.MODULE then return end
    if command == "Notice" then
        local message = type(args) == "table" and tostring(args.message or "") or ""
        local playerObj = getPlayer()
        if message ~= "" and playerObj and playerObj.Say then
            pcall(function() playerObj:Say(message) end)
        end
        return
    end
    if command ~= "State" then return end
    if type(args) ~= "table" then return end

    local vehicleId = tonumber(args.vehicleId)
    local vehicle = vehicleId and getVehicleById(vehicleId)
    if not vehicle then return end

    local part = vehicle:getPartById(REFZ04.PART_ID)
    if not part then return end

    local state = REFZ04.ensureState(part)
    state.enabled = args.enabled == true
    state.color = REFZ04.normalizedColorIndex(args.color)

    if REFZ04.VisualGlow and REFZ04.VisualGlow.invalidateCache then
        REFZ04.VisualGlow.invalidateCache()
    end
    NativeLights.invalidate()
end

Events.OnTick.Add(onTick)
Events.OnServerCommand.Add(onServerCommand)

REFZ04.NativeLights = NativeLights
