if isClient() then
    return
end

if not VRR then
    return
end

require "Map/SGlobalObjectSystem"
require "VehicleZoneDefinition"
require "Vehicles/ProfessionVehicles"

local Shared = VRR
local Server = Shared.Server or {}
Shared.Server = Server

Server.state = nil
Server.stateDirty = false
Server.runtime = nil
Server.initialized = false
Server.vehicleStoriesDisabled = false
Server.vehicleSpawnFiltersInstalled = false
Server.originalProfessionOnCreateRegion = nil
Server.originalProfessionCheckSwap = nil
Server.SPAWN_SCOPE_WORLDGEN = "worldgen"

Server.BAD_TILE_PATTERNS = {
    "grass",
    "vegetation",
    "crops",
    "flora",
    "corn",
    "natural",
    "wall",
    "door",
    "window",
    "fence",
    "furniture",
    "roof",
    "lighting_outdoor",
    "street_decoration"
}

Server.ROAD_TILE_PATTERNS = {
    "asphalt",
    "concrete",
    "pavement",
    "street",
    "road",
    "parking"
}

local function safeString(value)
    if value == nil then
        return "nil"
    end
    return tostring(value)
end

local function finiteNumber(value)
    local numeric = tonumber(value)
    if not numeric
    or numeric ~= numeric
    or numeric == math.huge
    or numeric == -math.huge
    then
        return nil
    end
    return numeric
end

function Server.log(options, level, message)
    options = options or Shared.getOptions()
    if (options.logMode or Shared.LOG_SUMMARY) < level then
        return
    end
    print("[VRR] " .. tostring(message))
end

function Server.disableVehicleStoryEvents(options)
    if not options
    or (not options.disableVehicleStoryEvents and not options.disableVanillaSpawns)
    then
        return false
    end

    local world = getWorld and getWorld() or nil
    if not world or not world.getRandomizedVehicleStoryList then
        Server.log(options, Shared.LOG_SUMMARY,
            "Vehicle story disable requested, but the RandomizedVehicleStory list is unavailable.")
        return false
    end

    local list = world:getRandomizedVehicleStoryList()
    if not list then
        Server.log(options, Shared.LOG_SUMMARY,
            "Vehicle story disable requested, but the world returned no vehicle story list.")
        return false
    end

    if Server.vehicleStoriesDisabled and list.size and list:size() <= 0 then
        return true
    end

    local stories = Shared.javaListToArray(list)
    local disabledCount = 0
    local names = {}

    for _, story in ipairs(stories) do
        if story then
            disabledCount = disabledCount + 1
            if story.setChance then
                pcall(function()
                    story:setChance(0)
                end)
            end
            if story.getName then
                local okName, name = pcall(function()
                    return story:getName()
                end)
                if okName and name and name ~= "" then
                    names[#names + 1] = tostring(name)
                end
            end
        end
    end

    pcall(function()
        RandomizedVehicleStoryBase.baseChance = 0
    end)

    local cleared = false
    pcall(function()
        list:clear()
        cleared = true
    end)

    if cleared or disabledCount > 0 then
        Server.vehicleStoriesDisabled = true
        Server.log(options, Shared.LOG_SUMMARY,
            string.format("Vehicle story events disabled. stories=%d cleared=%s", disabledCount, tostring(cleared)))
        if options.debugLogs and #names > 0 then
            Server.log(options, Shared.LOG_DEBUG,
                "Disabled vehicle stories: " .. table.concat(names, ", "))
        end
        return true
    end

    Server.log(options, Shared.LOG_SUMMARY,
        "Vehicle story disable requested, but no vehicle stories were changed.")
    return false
end

function Server.ensureRuntime()
    if Server.runtime then
        return Server.runtime
    end

    Server.runtime = {
        pendingRequests = {},
        pendingConditionApplications = {},
        pendingBlockedVehicles = {},
        pendingBlockedVehicleSet = {},
        pendingSpawnAudits = {},
        spawnPoolsByType = {},
        fallbackSpawnPool = {},
        requestSequence = 0
    }

    return Server.runtime
end

function Server.markStateDirty()
    Server.stateDirty = true
end

function Server.getState()
    if Server.state then
        return Server.state
    end

    local state = ModData.getOrCreate(Shared.STATE_KEY)
    local changed = false

    if state.version == nil then
        state.version = Shared.VERSION
        changed = true
    end
    if state.lastRunHour == nil then
        state.lastRunHour = 0
        changed = true
    end
    if state.roundRobinIndex == nil then
        state.roundRobinIndex = 0
        changed = true
    end
    if state.globalTarget == nil then
        state.globalTarget = 0
        changed = true
    end
    if state.totalSpawned == nil then
        state.totalSpawned = 0
        changed = true
    end
    if state.regions == nil then
        state.regions = {}
        changed = true
    end

    Server.state = state
    if changed then
        Server.markStateDirty()
    end

    return state
end

function Server.saveState()
    if Server.state and Server.stateDirty then
        ModData.add(Shared.STATE_KEY, Server.state)
        Server.stateDirty = false
    end
end

function Server.getOnlinePlayersArray()
    if getOnlinePlayers then
        local ok, players = pcall(function()
            return getOnlinePlayers()
        end)
        if ok and players then
            local output = Shared.javaListToArray(players)
            if #output > 0 then
                return output
            end
        end
    end

    if GameServer and GameServer.getPlayers then
        local ok, players = pcall(function()
            return GameServer.getPlayers()
        end)
        if ok and players then
            return Shared.javaListToArray(players)
        end
    end

    return {}
end

function Server.isSquareInSafehouse(square)
    if not square or not SafeHouse or not SafeHouse.getSafeHouseList then
        return false
    end

    local list = SafeHouse.getSafeHouseList()
    if not list then
        return false
    end

    local sx = square:getX()
    local sy = square:getY()
    for index = 0, list:size() - 1 do
        local safehouse = list:get(index)
        if safehouse then
            local shx = safehouse:getX()
            local shy = safehouse:getY()
            local shw = safehouse:getW()
            local shh = safehouse:getH()
            if sx >= shx and sx < (shx + shw) and sy >= shy and sy < (shy + shh) then
                return true
            end
        end
    end

    return false
end

function Server.countVehiclesNear(x, y, radius)
    local cell = getCell()
    if not cell or not cell.getVehicles then
        return 0, 0
    end

    local okVehicles, vehicles = pcall(function()
        return cell:getVehicles()
    end)
    if not okVehicles then
        return 0, 0
    end
    if not vehicles then
        return 0, 0
    end

    local radiusSq = radius * radius
    local total = 0
    local burnt = 0

    local function countVehicle(vehicle)
        if not vehicle then
            return
        end
        if vehicle.isRemovedFromWorld and vehicle:isRemovedFromWorld() then
            return
        end

        local vx = vehicle.getX and vehicle:getX() or nil
        local vy = vehicle.getY and vehicle:getY() or nil
        if not vx or not vy then
            return
        end

        local dx = vx - x
        local dy = vy - y
        if ((dx * dx) + (dy * dy)) <= radiusSq then
            total = total + 1
            local scriptName = vehicle.getScriptName and vehicle:getScriptName() or nil
            if Shared.isBurntScript(scriptName) or (vehicle.isBurnt and vehicle:isBurnt()) then
                burnt = burnt + 1
            end
        end
    end

    if vehicles.iterator then
        local iter = vehicles:iterator()
        while iter and iter:hasNext() do
            countVehicle(iter:next())
        end
    elseif vehicles.size and vehicles.get then
        for index = 0, vehicles:size() - 1 do
            countVehicle(vehicles:get(index))
        end
    else
        for _, vehicle in ipairs(vehicles) do
            countVehicle(vehicle)
        end
    end

    return total, burnt
end

function Server.countVehicleZonesNear(x, y, radius, options)
    local metaGrid = getWorld() and getWorld():getMetaGrid() or nil
    if not metaGrid or not metaGrid.getZonesAt then
        return 0
    end

    local radiusInt = math.floor(radius)
    local seen = {}
    local count = 0
    local step = 6
    for tx = math.floor(x - radiusInt), math.floor(x + radiusInt), step do
        for ty = math.floor(y - radiusInt), math.floor(y + radiusInt), step do
            local dx = tx - x
            local dy = ty - y
            if ((dx * dx) + (dy * dy)) <= (radiusInt * radiusInt) then
                local zones = metaGrid:getZonesAt(tx, ty, 0)
                if zones then
                    for index = 0, zones:size() - 1 do
                        local zone = zones:get(index)
                        if zone then
                            local zoneType = string.lower(zone:getType() or "")
                            if Shared.isVehicleZoneAllowed(zoneType, options) then
                                local key = table.concat({
                                    tostring(zone:getX()),
                                    tostring(zone:getY()),
                                    tostring(zone:getWidth()),
                                    tostring(zone:getHeight()),
                                    zoneType
                                }, ":")
                                if not seen[key] then
                                    seen[key] = true
                                    count = count + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return count
end

function Server.ensureRegionState(regionKey, centerX, centerY, options)
    local state = Server.getState()
    local regions = state.regions
    local regionState = regions[regionKey]
    if regionState then
        return regionState
    end

    local currentCount, currentBurnt = Server.countVehiclesNear(centerX, centerY, options.activationRadius)
    local currentNormal = math.max(0, currentCount - currentBurnt)
    local zoneCount = Server.countVehicleZonesNear(centerX, centerY, options.activationRadius, options)
    local normalTargetCount = 0
    local burntTargetCount = 0
    if zoneCount > 0 then
        normalTargetCount = math.min(zoneCount, options.maxRegionVehicleTarget)
        if options.enableBurntRespawn then
            burntTargetCount = math.min(zoneCount, options.maxRegionBurntVehicleTarget)
        end
    else
        -- Dedicated servers can under-report vehicle zones in places where the
        -- connected client can still scan them. Keep a conservative target so
        -- the client-side VLCS-style scan gets a chance to prove there are
        -- valid parking zones before the server mutates the world.
        normalTargetCount = math.min(1, options.maxRegionVehicleTarget)
    end
    local targetCount = normalTargetCount + burntTargetCount

    regionState = {
        targetCount = targetCount,
        normalTargetCount = normalTargetCount,
        burntTargetCount = burntTargetCount,
        baselineVehicles = currentCount,
        baselineNormalVehicles = currentNormal,
        baselineBurntVehicles = currentBurnt,
        baselineZones = zoneCount,
        lastProcessedHour = 0,
        lastSpawnHour = 0,
        totalSpawned = 0
    }

    regions[regionKey] = regionState
    state.globalTarget = (state.globalTarget or 0) + targetCount
    Server.markStateDirty()
    Server.log(options, Shared.LOG_SUMMARY,
        string.format("Initialized region %s target=%d normalTarget=%d burntTarget=%d baselineNormal=%d baselineBurnt=%d baselineZones=%d", regionKey, targetCount, normalTargetCount, burntTargetCount, currentNormal, currentBurnt, zoneCount))

    return regionState
end

function Server.getRegionTargets(regionState, options)
    local normalTarget = regionState and regionState.normalTargetCount
    if normalTarget == nil then
        normalTarget = options.maxRegionVehicleTarget or 0
    else
        normalTarget = math.min(normalTarget, options.maxRegionVehicleTarget or 0)
    end

    local burntTarget = regionState and regionState.burntTargetCount
    if burntTarget == nil then
        burntTarget = options.maxRegionBurntVehicleTarget or 0
    else
        burntTarget = math.min(burntTarget, options.maxRegionBurntVehicleTarget or 0)
    end

    if options.enableBurntRespawn then
        return normalTarget, burntTarget
    end

    return normalTarget, 0
end

function Server.chooseScriptForCandidate(candidate, regionState, options, currentNormalCount, currentBurntCount, forced)
    local normalPool = Shared.getSpawnPoolForZone(candidate.zoneType, options)
    local burntPool = Shared.getBurntSpawnPool(options)
    if forced then
        if options.enableBurntRespawn and #burntPool > 0 and (ZombRand(100) < options.burntSpawnChance or #normalPool <= 0) then
            return burntPool[ZombRand(#burntPool) + 1], true
        end
        if #normalPool > 0 then
            return normalPool[ZombRand(#normalPool) + 1], false
        end
        if #burntPool > 0 then
            return burntPool[ZombRand(#burntPool) + 1], true
        end
        return nil
    end

    local normalTarget, burntTarget = Server.getRegionTargets(regionState, options)
    local normalMissing = math.max(0, normalTarget - (currentNormalCount or 0))
    local burntMissing = math.max(0, burntTarget - (currentBurntCount or 0))

    if normalMissing <= 0 and burntMissing <= 0 then
        return nil
    end

    local useBurnt = false
    if options.enableBurntRespawn and burntMissing > 0 and #burntPool > 0 then
        if normalMissing <= 0 or ZombRand(100) < options.burntSpawnChance then
            useBurnt = true
        end
    end

    if useBurnt then
        return burntPool[ZombRand(#burntPool) + 1], true
    end

    if normalMissing <= 0 or #normalPool <= 0 then
        return nil
    end

    return normalPool[ZombRand(#normalPool) + 1], false
end

function Server.applyVehicleCondition(vehicleObj, options, isBurnt)
    if not vehicleObj then
        return false, "missing_vehicle"
    end

    if isBurnt then
        return false, "burnt_vehicle"
    end

    local partCount = vehicleObj:getPartCount()
    local fuelMin = options.fuelMin / 100.0
    local fuelMax = options.fuelMax / 100.0
    local batteryMin = options.batteryMin / 100.0
    local batteryMax = options.batteryMax / 100.0
    local conditionMin = tonumber(options.conditionMin) or 1
    local conditionMax = tonumber(options.conditionMax) or conditionMin
    vehicleObj:setRust(0.0)

    local changedParts = 0
    for index = 0, partCount - 1 do
        local part = vehicleObj:getPartByIndex(index)
        if part then
            if options.randomizeCondition then
                part:setCondition(ZombRand(conditionMin, conditionMax + 1))
            else
                part:setCondition(conditionMax)
            end

            if part:getId() == "GasTank" then
                local cap = part:getContainerCapacity()
                if cap and cap > 0 then
                    local pct = options.randomizeFuel and ZombRandFloat(fuelMin, fuelMax) or 1.0
                    part:setContainerContentAmount(cap * pct)
                end
            elseif part:getId() == "Battery" then
                local batteryItem = part:getInventoryItem()
                if batteryItem and batteryItem.setUsedDelta then
                    local pct = options.randomizeBattery and ZombRandFloat(batteryMin, batteryMax) or 1.0
                    batteryItem:setUsedDelta(pct)
                end
            end

            vehicleObj:transmitPartCondition(part)
            changedParts = changedParts + 1
        end
    end

    vehicleObj:updatePartStats()
    return true, changedParts
end

function Server.queueVehicleConditionApplication(square, scriptName, options, isBurnt)
    if isBurnt or not square or not scriptName then
        return
    end

    local runtime = Server.ensureRuntime()
    runtime.pendingConditionApplications[#runtime.pendingConditionApplications + 1] = {
        x = square:getX(),
        y = square:getY(),
        z = square:getZ(),
        scriptName = scriptName,
        options = options,
        attemptsLeft = 20
    }
end

function Server.processPendingConditionApplications()
    if not Server.runtime or not Server.runtime.pendingConditionApplications then
        return
    end

    local pending = Server.runtime.pendingConditionApplications
    if #pending <= 0 then
        return
    end

    local remaining = {}
    for _, entry in ipairs(pending) do
        local square = getCell():getGridSquare(entry.x, entry.y, entry.z)
        local vehicleObj = Server.findSpawnedVehicle(square, entry.scriptName)
        if vehicleObj then
            local applied, changedParts = Server.applyVehicleCondition(vehicleObj, entry.options, false)
            if applied then
                Server.log(entry.options, Shared.LOG_DEBUG,
                    string.format("Reapplied delayed spawn options to %s parts=%d condition=%d-%d fuel=%d-%d battery=%d-%d", tostring(entry.scriptName), tonumber(changedParts) or 0, entry.options.conditionMin, entry.options.conditionMax, entry.options.fuelMin, entry.options.fuelMax, entry.options.batteryMin, entry.options.batteryMax))
            end
        else
            entry.attemptsLeft = (entry.attemptsLeft or 0) - 1
            if entry.attemptsLeft > 0 then
                remaining[#remaining + 1] = entry
            else
                Server.log(entry.options, Shared.LOG_DEBUG, "Delayed vehicle option application expired for " .. tostring(entry.scriptName))
            end
        end
    end

    Server.runtime.pendingConditionApplications = remaining
end

function Server.queueBlockedVehicleRemoval(vehicleObj, scriptName, options, reason)
    if not vehicleObj then
        return
    end

    local runtime = Server.ensureRuntime()
    if runtime.pendingBlockedVehicleSet[vehicleObj] then
        return
    end
    runtime.pendingBlockedVehicleSet[vehicleObj] = true
    runtime.pendingBlockedVehicles[#runtime.pendingBlockedVehicles + 1] = {
        vehicle = vehicleObj,
        scriptName = scriptName,
        options = options,
        reason = reason or "blocked_spawn",
        attemptsLeft = 20
    }
end

function Server.processBlockedVehicleRemovals()
    if not Server.runtime or not Server.runtime.pendingBlockedVehicles then
        return
    end

    local pending = Server.runtime.pendingBlockedVehicles
    if #pending <= 0 then
        return
    end

    local remaining = {}
    for _, entry in ipairs(pending) do
        local vehicleObj = entry.vehicle
        local removed = false

        if vehicleObj and vehicleObj.permanentlyRemove then
            local ok = pcall(function()
                -- This also deletes the persistent VehiclesDB2 record. Merely
                -- removing the object from the square can resurrect it later.
                vehicleObj:permanentlyRemove()
            end)
            removed = ok
        end

        if removed then
            Server.runtime.pendingBlockedVehicleSet[vehicleObj] = nil
            Server.log(entry.options, Shared.LOG_SUMMARY,
                "Removed blocked vehicle " .. tostring(entry.scriptName)
                .. " reason=" .. tostring(entry.reason))
        else
            entry.attemptsLeft = (entry.attemptsLeft or 0) - 1
            if entry.attemptsLeft > 0 then
                remaining[#remaining + 1] = entry
            else
                Server.runtime.pendingBlockedVehicleSet[vehicleObj] = nil
                Server.log(entry.options, Shared.LOG_SUMMARY,
                    "Failed to remove blocked vehicle " .. tostring(entry.scriptName)
                    .. " reason=" .. tostring(entry.reason))
            end
        end
    end

    Server.runtime.pendingBlockedVehicles = remaining
end

function Server.findSpawnedVehicle(square, scriptName)
    if not square or not scriptName then
        return nil
    end

    local movingObjects = square:getMovingObjects()
    if not movingObjects then
        return nil
    end

    local function matchesScript(object)
        if object and object.getScriptName and object:getScriptName() == scriptName then
            return object
        end
        return nil
    end

    if movingObjects.iterator then
        local iter = movingObjects:iterator()
        while iter and iter:hasNext() do
            local match = matchesScript(iter:next())
            if match then
                return match
            end
        end
    elseif movingObjects.size and movingObjects.get then
        for index = 0, movingObjects:size() - 1 do
            local match = matchesScript(movingObjects:get(index))
            if match then
                return match
            end
        end
    else
        for _, object in ipairs(movingObjects) do
            local match = matchesScript(object)
            if match then
                return match
            end
        end
    end

    return nil
end

function Server.hasBadPattern(name, patterns)
    local lowered = string.lower(tostring(name or ""))
    for _, pattern in ipairs(patterns) do
        if string.find(lowered, pattern) then
            return true
        end
    end
    return false
end

function Server.isBadTile(square)
    if not square then
        return true
    end

    local floor = square:getFloor()
    if floor and floor:getSprite() and floor:getSprite():getName() then
        if Server.hasBadPattern(floor:getSprite():getName(), Server.BAD_TILE_PATTERNS) then
            return true
        end
    end

    local objects = square:getObjects()
    if objects then
        for index = 0, objects:size() - 1 do
            local object = objects:get(index)
            local sprite = object and object:getSprite() or nil
            if sprite and sprite:getName() and Server.hasBadPattern(sprite:getName(), Server.BAD_TILE_PATTERNS) then
                return true
            end
        end
    end

    return false
end

function Server.isPaved(square)
    if not square then
        return false
    end

    local floor = square:getFloor()
    if floor and floor:getSprite() and floor:getSprite():getName() then
        return Server.hasBadPattern(floor:getSprite():getName(), Server.ROAD_TILE_PATTERNS)
    end

    return false
end

function Server.isServerFallbackSpotClear(square, isHorizontal, options)
    if not square then
        return false
    end
    if square:isVehicleIntersecting() then
        return false
    end
    if options.safehouseProtection and Server.isSquareInSafehouse(square) then
        return false
    end
    if Server.isBadTile(square) then
        return false
    end
    if not Server.isPaved(square) then
        return false
    end

    -- Match the proven VLCS parking behavior: parking slots are accepted with
    -- light validation because painted lines and parking blocks often make a
    -- full footprint/free-square check reject otherwise valid vehicle slots.
    return true
end

function Server.isServerFallbackStrictSpotClear(square, isHorizontal, options)
    if not square then
        return false
    end
    if square:isVehicleIntersecting() then
        return false
    end
    if options.safehouseProtection and Server.isSquareInSafehouse(square) then
        return false
    end

    local xMin, xMax, yMin, yMax
    if isHorizontal then
        xMin, xMax = -2, 2
        yMin, yMax = -1, 1
    else
        xMin, xMax = -1, 1
        yMin, yMax = -2, 2
    end

    local cell = getCell()
    for ox = xMin, xMax do
        for oy = yMin, yMax do
            local testSquare = cell:getGridSquare(square:getX() + ox, square:getY() + oy, square:getZ())
            if not testSquare then
                return false
            end
            if testSquare:isVehicleIntersecting() then
                return false
            end
            if testSquare:HasTree() then
                return false
            end
            if not testSquare:isFree(false) then
                return false
            end
            if testSquare:getRoom() then
                return false
            end
            if Server.isBadTile(testSquare) then
                return false
            end
            if not Server.isPaved(testSquare) then
                return false
            end
        end
    end

    return true
end

function Server.isParkingZoneType(zoneType)
    local normalized = string.lower(tostring(zoneType or ""))
    return normalized == "parkingstall"
        or normalized == "trailerpark"
        or normalized == "garage"
        or normalized == "junkyard"
end

function Server.getAllowedVehicleZoneType(square, options)
    if not square or not options then
        return nil
    end

    local world = getWorld and getWorld() or nil
    local meta = world and world.getMetaGrid and world:getMetaGrid() or nil
    if not meta or not meta.getZonesAt then
        return nil
    end

    local ok, zones = pcall(function()
        return meta:getZonesAt(square:getX(), square:getY(), square:getZ())
    end)
    if not ok or not zones or not zones.size or not zones.get then
        return nil
    end

    local roadZoneType = nil
    for index = 0, zones:size() - 1 do
        local zone = zones:get(index)
        local zoneType = zone and zone.getType and zone:getType() or nil
        if Shared.isVehicleZoneAllowed(zoneType, options) then
            local normalized = string.lower(tostring(zoneType))
            -- Parking zones often overlap TownZone/Nav. Prefer the tighter
            -- zone so painted slots keep their intentionally lighter check.
            if Server.isParkingZoneType(normalized) then
                return normalized
            end
            roadZoneType = roadZoneType or normalized
        end
    end
    return roadZoneType
end

function Server.collectForcedFallbackCandidates(request, options, desiredCount)
    local candidates = {}
    if not request or not request.forced then
        return candidates
    end

    local centerX = tonumber(request.centerX)
    local centerY = tonumber(request.centerY)
    local centerZ = tonumber(request.centerZ) or 0
    local radius = tonumber(request.radius) or options.adminForceRegionRadius
    if not centerX or not centerY then
        return candidates
    end

    local cell = getCell()
    local radiusInt = math.floor(radius)
    local maxCandidates = math.max(1, desiredCount or 1) * 4
    local seen = {}

    for ring = 0, radiusInt, 2 do
        for x = math.floor(centerX - ring), math.floor(centerX + ring), 2 do
            for y = math.floor(centerY - ring), math.floor(centerY + ring), 2 do
                if #candidates >= maxCandidates then
                    return candidates
                end
                local dx = x - centerX
                local dy = y - centerY
                if ((dx * dx) + (dy * dy)) <= (radiusInt * radiusInt) then
                    local key = tostring(x) .. ":" .. tostring(y)
                    if not seen[key] then
                        seen[key] = true
                        local square = cell:getGridSquare(x, y, centerZ)
                        local isHorizontal = ZombRand(2) == 1
                        if Server.isServerFallbackSpotClear(square, isHorizontal, options) then
                            local dir = "N"
                            if isHorizontal then
                                dir = (ZombRand(2) == 0) and "E" or "W"
                            else
                                dir = (ZombRand(2) == 0) and "N" or "S"
                            end

                            candidates[#candidates + 1] = {
                                x = square:getX(),
                                y = square:getY(),
                                z = square:getZ(),
                                dir = dir,
                                zoneType = "parkingstall",
                                serverFallback = true
                            }
                        end
                    end
                end
            end
        end
    end

    return candidates
end

function Server.validateCandidate(candidate, options, request)
    if type(candidate) ~= "table" then
        return false, "candidate_not_table"
    end

    local x = finiteNumber(candidate.x)
    local y = finiteNumber(candidate.y)
    local z = finiteNumber(candidate.z) or 0
    if not x or not y then
        return false, "invalid_coords"
    end

    if request then
        local centerX = finiteNumber(request.centerX)
        local centerY = finiteNumber(request.centerY)
        local radius = finiteNumber(request.radius)
        if not centerX or not centerY or not radius or radius < 0 then
            return false, "invalid_request_bounds"
        end
        local dx = x - centerX
        local dy = y - centerY
        if ((dx * dx) + (dy * dy)) > (radius * radius) then
            return false, "outside_request_radius"
        end
    end

    local square = getCell():getGridSquare(math.floor(x), math.floor(y), math.floor(z))
    if not square then
        return false, "square_unloaded"
    end

    if options.safehouseProtection and Server.isSquareInSafehouse(square) then
        return false, "safehouse_block"
    end


    -- Candidate coordinates and labels originate on a client because only the
    -- nearby client has all rendered parking geometry. The server resolves the
    -- real meta-zone again and never trusts the submitted zoneType.
    local serverZoneType = Server.getAllowedVehicleZoneType(square, options)
    local isHorizontal = candidate.dir == "E" or candidate.dir == "W"
    if serverZoneType then
        candidate.zoneType = serverZoneType
        if not Server.isParkingZoneType(serverZoneType)
        and not Server.isServerFallbackStrictSpotClear(square, isHorizontal, options)
        then
            return false, "road_footprint_block"
        end
    elseif request and request.forced == true then
        if not Server.isServerFallbackSpotClear(square, isHorizontal, options) then
            return false, "forced_paved_spot_block"
        end
        candidate.zoneType = "parkingstall"
    else
        return false, "vehicle_zone_block"
    end

    -- The client only proves the spot was free at scan time. World state can
    -- change during the round trip, so the exact target square is always
    -- re-checked here regardless of the configured spacing radius. Without
    -- this, a low MinVehicleSpacing sandbox value let two vehicles validate
    -- onto the very same parking slot.
    if square:isVehicleIntersecting() then
        return false, "vehicle_intersecting"
    end

    if not (request and request.forced == true) then
        local nearCount = Server.countVehiclesNear(x, y, options.minVehicleSpacing)
        if nearCount > 0 then
            return false, "vehicle_spacing_block"
        end
    end

    local onlinePlayers = Server.getOnlinePlayersArray()
    for _, player in ipairs(onlinePlayers) do
        local skipDistanceCheck = request
            and request.forced == true
            and request.playerName
            and player.getUsername
            and player:getUsername() == request.playerName
        if not skipDistanceCheck then
            local dx = player:getX() - x
            local dy = player:getY() - y
            if ((dx * dx) + (dy * dy)) < (options.minPlayerDistance * options.minPlayerDistance) then
                return false, "player_too_close"
            end
        end
    end

    return true, square
end

function Server.spawnFromCandidate(candidate, regionState, options, request)
    local valid, squareOrReason = Server.validateCandidate(candidate, options, request)
    if not valid then
        return false, squareOrReason
    end

    local square = squareOrReason
    local currentTotal, currentBurnt = Server.countVehiclesNear(candidate.centerX or candidate.x, candidate.centerY or candidate.y, options.activationRadius)
    local currentNormal = math.max(0, currentTotal - currentBurnt)
    local scriptName, isBurnt = Server.chooseScriptForCandidate(candidate, regionState, options, currentNormal, currentBurnt, request and request.forced == true)
    if not scriptName then
        return false, "no_spawn_pool"
    end
    if not Shared.isAutomaticVehicleScriptAllowed(scriptName, options) then
        return false, "server_spawn_policy_block"
    end
    -- BaseVehicle:setScript() falls back to a random script when given an
    -- unknown name. Validate at the last possible moment so an obsolete zone
    -- entry can never turn an automatic VRR spawn into a vanilla vehicle.
    if not Server.vehicleScriptExists(scriptName) then
        Server.log(options, Shared.LOG_SUMMARY,
            "Rejected automatic spawn for missing vehicle script " .. tostring(scriptName))
        return false, "vehicle_script_not_installed"
    end

    local dir = IsoDirections.N
    if candidate.dir == "S" then dir = IsoDirections.S end
    if candidate.dir == "E" then dir = IsoDirections.E end
    if candidate.dir == "W" then dir = IsoDirections.W end

    local spawnOk, vehicleObj = pcall(function()
        return addVehicleDebug(scriptName, dir, nil, square)
    end)
    if not spawnOk then
        Server.log(options, Shared.LOG_SUMMARY,
            "Automatic vehicle spawn failed for " .. tostring(scriptName)
            .. " error=" .. tostring(vehicleObj))
        return false, "add_vehicle_failed"
    end
    if not vehicleObj then
        vehicleObj = Server.findSpawnedVehicle(square, scriptName)
    end
    if not vehicleObj then
        Server.log(options, Shared.LOG_SUMMARY,
            "Automatic vehicle object was not found after addVehicleDebug for " .. tostring(scriptName))
        return false, "spawned_vehicle_not_found"
    end

    local actualScript = vehicleObj.getScriptName and vehicleObj:getScriptName() or nil
    if actualScript ~= scriptName then
        Server.queueBlockedVehicleRemoval(
            vehicleObj,
            actualScript or "unknown",
            options,
            "automatic_spawn_script_mismatch"
        )
        Server.log(options, Shared.LOG_SUMMARY,
            "Rejected automatic vehicle script mismatch requested=" .. tostring(scriptName)
            .. " actual=" .. tostring(actualScript))
        return false, "spawn_script_mismatch"
    end

    local applied, changedParts = Server.applyVehicleCondition(vehicleObj, options, isBurnt)
    if applied then
        Server.log(options, Shared.LOG_DEBUG,
            string.format("Applied spawn options to %s parts=%d condition=%d-%d fuel=%d-%d battery=%d-%d", tostring(scriptName), tonumber(changedParts) or 0, options.conditionMin, options.conditionMax, options.fuelMin, options.fuelMax, options.batteryMin, options.batteryMax))
    else
        Server.log(options, Shared.LOG_DEBUG,
            string.format("Skipped vehicle option application for %s reason=%s", tostring(scriptName), tostring(changedParts)))
    end
    Server.queueVehicleConditionApplication(square, scriptName, options, isBurnt)

    regionState.lastSpawnHour = Shared.getWorldAgeHours()
    regionState.totalSpawned = (regionState.totalSpawned or 0) + 1
    Server.getState().totalSpawned = (Server.getState().totalSpawned or 0) + 1
    Server.markStateDirty()

    return true, scriptName
end

function Server.buildAutomaticSpawnPools(options)
    local runtime = Server.ensureRuntime()
    runtime.spawnPoolsByType = {}
    runtime.fallbackSpawnPool = {}
    local fallbackSeen = {}

    local function addWeighted(pool, scriptName, weight)
        scriptName = tostring(scriptName or "")
        if scriptName == "" then
            return
        end
        weight = math.max(1, tonumber(weight) or 1)
        for _, entry in ipairs(pool) do
            if entry.scriptName == scriptName then
                entry.weight = entry.weight + weight
                return
            end
        end
        pool[#pool + 1] = { scriptName = scriptName, weight = weight }
    end

    local function addGlobalCandidate(scriptName)
        scriptName = tostring(scriptName or "")
        if scriptName == ""
        or fallbackSeen[scriptName]
        or not Shared.isAutomaticVehicleScriptAllowed(scriptName, options)
        or not Server.vehicleScriptExists(scriptName)
        then
            return
        end
        fallbackSeen[scriptName] = true
        runtime.fallbackSpawnPool[#runtime.fallbackSpawnPool + 1] = {
            scriptName = scriptName,
            weight = 1
        }
    end

    -- Read distributions for category preference only. Never delete or reseed
    -- VehicleZoneDistribution: B42 builds its ParkingStall definitions from
    -- these tables and emptying them can suppress all initial vehicle spawns.
    if VehicleZoneDistribution then
        for zoneName, zoneData in pairs(VehicleZoneDistribution) do
            if zoneData and zoneData.vehicles then
                local zoneKey = string.lower(tostring(zoneName))
                local zonePool = runtime.spawnPoolsByType[zoneKey] or {}
                runtime.spawnPoolsByType[zoneKey] = zonePool
                for scriptName, vehicleData in pairs(zoneData.vehicles) do
                    if Shared.isAutomaticVehicleScriptAllowed(scriptName, options)
                    and Server.vehicleScriptExists(scriptName)
                    then
                        local weight = type(vehicleData) == "table"
                            and vehicleData.spawnChance or 1
                        addWeighted(zonePool, tostring(scriptName), weight)
                        addGlobalCandidate(scriptName)
                    end
                end
            end
        end
    end

    local totalScripts = 0
    local allowedNormal = 0
    local allowedBurnt = 0
    local blockedVanilla = 0
    local blockedBlacklist = 0
    local manager = getScriptManager and getScriptManager() or nil
    local allScripts = manager and manager.getAllVehicleScripts
        and manager:getAllVehicleScripts() or nil
    if allScripts and allScripts.size then
        for index = 0, allScripts:size() - 1 do
            local vehicleScript = allScripts:get(index)
            local scriptName = vehicleScript and vehicleScript:getFullName() or nil
            if scriptName then
                scriptName = tostring(scriptName)
                totalScripts = totalScripts + 1
                if Shared.isVehicleScriptBlacklisted(scriptName, options) then
                    blockedBlacklist = blockedBlacklist + 1
                elseif Shared.isBurntScript(scriptName) then
                    allowedBurnt = allowedBurnt + 1
                    addGlobalCandidate(scriptName)
                elseif options.disableVanillaSpawns
                and Shared.isVanillaVehicle(scriptName)
                then
                    blockedVanilla = blockedVanilla + 1
                else
                    allowedNormal = allowedNormal + 1
                    addGlobalCandidate(scriptName)
                end
            end
        end
    end

    table.sort(runtime.fallbackSpawnPool, function(a, b)
        return tostring(a.scriptName) < tostring(b.scriptName)
    end)

    Server.log(options, Shared.LOG_SUMMARY,
        "Automatic vehicle pools ready installed=" .. tostring(totalScripts)
        .. " allowedNormal=" .. tostring(allowedNormal)
        .. " allowedBurnt=" .. tostring(allowedBurnt)
        .. " blockedVanilla=" .. tostring(blockedVanilla)
        .. " blockedBlacklist=" .. tostring(blockedBlacklist))
    if options.debugLogs then
        local allowedNames = {}
        for _, entry in ipairs(runtime.fallbackSpawnPool) do
            allowedNames[#allowedNames + 1] = entry.scriptName
        end
        Server.log(options, Shared.LOG_DEBUG,
            "Allowed automatic vehicle scripts: " .. table.concat(allowedNames, ","))
    end
end

function Server.vehicleScriptExists(scriptName)
    return Shared.vehicleScriptExists(scriptName)
end

function Server.getVehicleScriptDimensions(scriptName)
    if not scriptName or not getScriptManager then
        return nil, nil
    end
    local ok, width, length = pcall(function()
        local script = getScriptManager():getVehicle(scriptName)
        local extents = script and script:getExtents() or nil
        if not extents then
            return nil, nil
        end
        return tonumber(extents:x()), tonumber(extents:z())
    end)
    if not ok then
        return nil, nil
    end
    return width, length
end

function Server.isBurntLikeScript(scriptName)
    return Shared.isBurntScript(scriptName)
end

function Server.isVehicleBurnt(vehicleObj, scriptName)
    if Shared.isBurntScript(scriptName) then
        return true
    end
    if vehicleObj and vehicleObj.isBurnt then
        local ok, burnt = pcall(function()
            return vehicleObj:isBurnt()
        end)
        return ok and burnt == true
    end
    return false
end

function Server.isAutomaticVehicleAllowed(vehicleObj, scriptName, options)
    if not scriptName or not options then
        return false
    end
    -- Explicit blacklist always wins, including for burnt vehicles.
    if Shared.isVehicleScriptBlacklisted(scriptName, options) then
        return false
    end
    if Server.isVehicleBurnt(vehicleObj, scriptName) then
        return true
    end
    return Shared.isAutomaticVehicleScriptAllowed(scriptName, options)
end

function Server.getVehicleSpawnType(vehicleObj)
    if not vehicleObj or not vehicleObj.getVehicleType then
        return nil
    end
    local ok, vehicleType = pcall(function()
        return vehicleObj:getVehicleType()
    end)
    if ok and vehicleType and tostring(vehicleType) ~= "" then
        return tostring(vehicleType)
    end
    return nil
end

function Server.getSpawnPolicyScope(vehicleObj)
    if not vehicleObj or (vehicleObj.isCreated and vehicleObj:isCreated()) then
        return nil
    end

    -- B42 world generation and RandomizedVehicleStory code assign vehicleType
    -- before OnSpawnVehicleStart. /addvehicle and addVehicleDebug() (used by
    -- Server Shop) do not assign it. Never infer an automatic origin merely
    -- from a new object or a blacklisted script: that was the v0.2.4 bug that
    -- caused manual vehicles to be silently replaced.
    if Server.getVehicleSpawnType(vehicleObj) then
        return Server.SPAWN_SCOPE_WORLDGEN
    end
    return nil
end

function Server.pickWeightedVehicle(entries)
    local total = 0
    for _, entry in ipairs(entries or {}) do
        total = total + math.max(1, tonumber(entry.weight) or 1)
    end
    if total <= 0 then
        return nil
    end

    local roll = ZombRand(total)
    for _, entry in ipairs(entries) do
        roll = roll - math.max(1, tonumber(entry.weight) or 1)
        if roll < 0 then
            return entry.scriptName
        end
    end
    return entries[#entries] and entries[#entries].scriptName or nil
end

function Server.getCompatibleVehicleSpawnPool(originalScript, vehicleObj, options)
    local pool = {}
    local weights = {}
    local wantsTrailer = Shared.isTrailerScript(originalScript)
    local wantsBurnt = Server.isBurntLikeScript(originalScript)
    local originalWidth, originalLength = Server.getVehicleScriptDimensions(originalScript)

    local function addCandidate(entry)
        local scriptName = tostring(entry and entry.scriptName or "")
        if scriptName == "" then
            return
        end
        if not Shared.isAutomaticVehicleScriptAllowed(scriptName, options) then
            return
        end
        if Shared.isTrailerScript(scriptName) ~= wantsTrailer then
            return
        end
        if not wantsTrailer and Server.isBurntLikeScript(scriptName) ~= wantsBurnt then
            return
        end
        if not Server.vehicleScriptExists(scriptName) then
            return
        end
        local candidateWidth, candidateLength = Server.getVehicleScriptDimensions(scriptName)
        local sizeBonus = 0
        if originalWidth and originalWidth > 0 and candidateWidth and candidateWidth > 0 then
            local widthRatio = candidateWidth / originalWidth
            if widthRatio >= 0.75 and widthRatio <= 1.30 then
                sizeBonus = sizeBonus + 1
            end
        end
        if originalLength and originalLength > 0 and candidateLength and candidateLength > 0 then
            local lengthRatio = candidateLength / originalLength
            if lengthRatio >= 0.75 and lengthRatio <= 1.35 then
                sizeBonus = sizeBonus + 1
            end
        end
        local weight = math.max(1, tonumber(entry.weight) or 1) + sizeBonus
        if weights[scriptName] then
            weights[scriptName].weight = weights[scriptName].weight + weight
        else
            local candidate = { scriptName = scriptName, weight = weight }
            weights[scriptName] = candidate
            pool[#pool + 1] = candidate
        end
    end

    local runtime = Server.ensureRuntime()
    local vehicleType = Server.getVehicleSpawnType(vehicleObj)
    local preferredPool = vehicleType
        and runtime.spawnPoolsByType[string.lower(tostring(vehicleType))]
        or nil
    if preferredPool then
        for _, entry in ipairs(preferredPool) do
            addCandidate(entry)
        end
    end

    -- Category entries receive their normal spawnChance as preference, while
    -- every other installed/allowed compatible script keeps a base chance.
    -- This prevents a small category table from monopolizing world generation.
    for _, entry in ipairs(runtime.fallbackSpawnPool or {}) do
        addCandidate(entry)
    end

    return pool
end

function Server.enforceVehicleSpawnPolicy(vehicleObj, options, scope)
    -- Defense in depth: even if a future caller invokes this function for a
    -- manual vehicle, the blacklist/vanilla policy cannot mutate it without a
    -- confirmed automatic scope.
    if scope ~= Server.SPAWN_SCOPE_WORLDGEN
    or not Server.shouldFilterAutomaticVehicleSpawns(options)
    or not vehicleObj
    or (vehicleObj.isCreated and vehicleObj:isCreated())
    then
        return true
    end

    local script = vehicleObj:getScript()
    local originalScript = script and script:getFullName() or nil
    if not originalScript then
        Server.queueBlockedVehicleRemoval(vehicleObj, "unknown", options, "missing_vehicle_script")
        Server.log(options, Shared.LOG_SUMMARY,
            "Vehicle spawn without a valid script queued for removal.")
        return false
    end
    if Server.isAutomaticVehicleAllowed(vehicleObj, originalScript, options) then
        return true
    end

    local pool = Server.getCompatibleVehicleSpawnPool(originalScript, vehicleObj, options)
    local replacement = Server.pickWeightedVehicle(pool)
    if replacement then
        local ok, err = pcall(function()
            vehicleObj:setScriptName(replacement)
            vehicleObj:scriptReloaded(true)
        end)
        local replacementScript = vehicleObj:getScript()
        local finalScript = replacementScript and replacementScript:getFullName() or nil
        if ok and finalScript == replacement
        and Server.isAutomaticVehicleAllowed(vehicleObj, finalScript, options)
        then
            Server.log(options, Shared.LOG_DEBUG,
                "Replaced blocked vehicle spawn " .. tostring(originalScript)
                .. " with " .. tostring(replacement)
                .. " type=" .. tostring(Server.getVehicleSpawnType(vehicleObj) or "unknown"))
            return true
        end
        Server.log(options, Shared.LOG_SUMMARY,
            "Failed to replace blocked vehicle " .. tostring(originalScript)
            .. " with " .. tostring(replacement)
            .. " finalScript=" .. tostring(finalScript)
            .. " error=" .. tostring(err))
    end

    local removalReason = replacement and "compatible_replacement_failed" or "no_compatible_allowed_script"
    Server.queueBlockedVehicleRemoval(vehicleObj, originalScript, options, removalReason)
    Server.log(options, Shared.LOG_SUMMARY,
        "Blocked vehicle spawn queued for removal script=" .. tostring(originalScript)
        .. " trailer=" .. tostring(Shared.isTrailerScript(originalScript))
        .. " compatiblePool=" .. tostring(#pool))
    return false
end

function Server.shouldFilterAutomaticVehicleSpawns(options)
    if not options then
        return false
    end
    if options.disableVanillaSpawns == true then
        return true
    end
    -- next() is not reliably callable from mod Lua on some server builds and
    -- was crashing this check on every worldgen vehicle spawn, which then got
    -- treated as "blocked" and deleted the vehicle. pairs() is always safe.
    for _ in pairs(options.spawnBlacklistMap or {}) do
        return true
    end
    return false
end

function Server.getAllowedProfessionVehicles(list, options)
    local allowed = {}
    for _, scriptName in ipairs(list or {}) do
        if Shared.isAutomaticVehicleScriptAllowed(scriptName, options)
        and Server.vehicleScriptExists(scriptName)
        then
            allowed[#allowed + 1] = scriptName
        end
    end
    return allowed
end

function Server.isUniqueProfessionVehicle(scriptName)
    if not ProfessionVehicles or not ProfessionVehicles.UniqueVehicles then
        return false
    end
    for _, uniqueScript in ipairs(ProfessionVehicles.UniqueVehicles) do
        if uniqueScript == scriptName then
            return true
        end
    end
    return false
end

function Server.pickProfessionVehicle(list, options)
    local allowed = Server.getAllowedProfessionVehicles(list, options)
    if #allowed <= 0 then
        return nil
    end
    return allowed[ZombRand(#allowed) + 1]
end

function Server.onProfessionVehicleCreateRegion(region, square, direction)
    local options = Shared.getOptions()
    if not Server.shouldFilterAutomaticVehicleSpawns(options) then
        if Server.originalProfessionOnCreateRegion then
            return Server.originalProfessionOnCreateRegion(region, square, direction)
        end
        return
    end

    if not region or region == "General" or not square or not ProfessionVehicles then
        return
    end

    -- ProfessionVehicles.OnCreateRegion calls addVehicleDebug(), which has no
    -- vehicleType and is intentionally indistinguishable from a manual/shop
    -- spawn at OnSpawnVehicleStart. Filter it here, where its automatic source
    -- is known, instead of broadening the global vehicle event.
    local pick = Server.pickProfessionVehicle(ProfessionVehicles[region], options)
    if not pick then
        Server.log(options, Shared.LOG_DEBUG,
            "Profession region spawn skipped because no allowed script exists. region="
            .. tostring(region))
        return
    end

    if Server.isUniqueProfessionVehicle(pick) then
        local uniqueState = ModData.getOrCreate("UniqueVehiclesSpawned")
        if uniqueState[pick] then
            Server.log(options, Shared.LOG_DEBUG,
                "Unique profession vehicle already spawned. script=" .. tostring(pick))
            return
        end
        uniqueState[pick] = true
    end

    local ok, vehicleOrError = pcall(function()
        return addVehicleDebug(pick, direction, nil, square)
    end)
    if not ok or not vehicleOrError then
        Server.log(options, Shared.LOG_SUMMARY,
            "Failed to create allowed profession vehicle. region=" .. tostring(region)
            .. " script=" .. tostring(pick)
            .. " error=" .. tostring(ok and "no_vehicle_returned" or vehicleOrError))
    end
end

function Server.onProfessionVehicleCheckSwap(vehicleObj, options, scope)
    options = options or Shared.getOptions()
    if scope ~= Server.SPAWN_SCOPE_WORLDGEN then
        return
    end

    if not Server.shouldFilterAutomaticVehicleSpawns(options) then
        if Server.originalProfessionCheckSwap then
            return Server.originalProfessionCheckSwap(vehicleObj)
        end
        return
    end

    if not vehicleObj or (vehicleObj.isCreated and vehicleObj:isCreated()) then
        return
    end

    local square = vehicleObj:getSquare()
    if not square or not ProfessionVehicles then
        return
    end

    local region = square:getSquareRegion() or "General"
    local script = vehicleObj:getScript()
    local scriptName = script and script:getName() or nil
    local fullScriptName = script and script:getFullName() or nil
    if not scriptName then
        return
    end

    local professionConfig = ProfessionVehicles[scriptName]
    local list = professionConfig
       and (professionConfig[region] or professionConfig.General)
       or nil
    if not list then
        return
    end

    local pick = Server.pickProfessionVehicle(list, options)
    if not pick then
        Server.log(options, Shared.LOG_DEBUG,
            "Blocked vanilla profession vehicle swap source=" .. tostring(fullScriptName)
            .. " region=" .. tostring(region))
        return
    end

    if scriptName == pick or fullScriptName == pick then
        return
    end

    if Server.isUniqueProfessionVehicle(pick) then
        local uniqueState = ModData.getOrCreate("UniqueVehiclesSpawned")
        if uniqueState[pick] then
            local alternate = professionConfig.Alternate
            pick = Server.pickProfessionVehicle(alternate, options)
            if not pick then
                return
            end
            if scriptName == pick or fullScriptName == pick then
                return
            end
        else
            uniqueState[pick] = true
        end
    end

    vehicleObj:setScriptName(pick)
    vehicleObj:scriptReloaded(true)
end

function Server.onVehicleSpawnStart(vehicleObj)
    local options = Shared.getOptions()
    local scope = Server.getSpawnPolicyScope(vehicleObj)
    if not scope then
        return
    end

    local professionOk, professionError = pcall(function()
        Server.onProfessionVehicleCheckSwap(vehicleObj, options, scope)
    end)
    if not professionOk then
        Server.log(options, Shared.LOG_SUMMARY,
            "Profession vehicle filtering failed; applying general policy. error="
            .. tostring(professionError))
    end

    local policyOk, allowed = pcall(function()
        return Server.enforceVehicleSpawnPolicy(vehicleObj, options, scope)
    end)
    if not policyOk then
        -- A policy-check crash is a mod bug, not evidence the vehicle is
        -- disallowed. Deleting it here was the actual bug: a single recurring
        -- error (see the next() fix above) was silently wiping out nearly
        -- every worldgen-placed vehicle. Fail open, like the profession
        -- check above, and just log it.
        local script = vehicleObj and vehicleObj:getScript() or nil
        local scriptName = script and script:getFullName() or "unknown"
        Server.log(options, Shared.LOG_SUMMARY,
            "Vehicle spawn policy check failed; leaving vehicle in place. script="
            .. tostring(scriptName) .. " error=" .. tostring(allowed))
        return
    end
    if allowed then
        Server.ensureRuntime().pendingSpawnAudits[vehicleObj] = {
            options = options,
            scope = scope
        }
    end
end

function Server.onVehicleSpawnEnd(vehicleObj)
    local runtime = Server.ensureRuntime()
    local audit = runtime.pendingSpawnAudits[vehicleObj]
    if not audit then
        return
    end
    runtime.pendingSpawnAudits[vehicleObj] = nil

    local script = vehicleObj and vehicleObj:getScript() or nil
    local scriptName = script and script:getFullName() or nil
    if not Server.isAutomaticVehicleAllowed(vehicleObj, scriptName, audit.options) then
        Server.queueBlockedVehicleRemoval(
            vehicleObj,
            scriptName or "unknown",
            audit.options,
            "blocked_by_later_spawn_handler"
        )
        Server.log(audit.options, Shared.LOG_SUMMARY,
            "Final spawn audit blocked script=" .. tostring(scriptName)
            .. " scope=" .. tostring(audit.scope))
    end
end

function Server.installVehicleSpawnFilters(options)
    if Server.vehicleSpawnFiltersInstalled then
        return true
    end

    if Events.OnSpawnVehicleStart
    and Events.OnSpawnVehicleStart.Remove
    and Events.OnSpawnVehicleStart.Add
    then
        if ProfessionVehicles then
            Server.originalProfessionOnCreateRegion = ProfessionVehicles.OnCreateRegion
            Server.originalProfessionCheckSwap = ProfessionVehicles.CheckSwap
            if Server.originalProfessionCheckSwap then
                Events.OnSpawnVehicleStart.Remove(Server.originalProfessionCheckSwap)
            end
        end
        Events.OnSpawnVehicleStart.Add(Server.onVehicleSpawnStart)
    else
        Server.log(options, Shared.LOG_SUMMARY,
            "OnSpawnVehicleStart unavailable; worldgen vehicle filter was not installed.")
        return false
    end

    if Events.OnSpawnVehicleEnd and Events.OnSpawnVehicleEnd.Add then
        Events.OnSpawnVehicleEnd.Add(Server.onVehicleSpawnEnd)
    else
        Server.log(options, Shared.LOG_SUMMARY,
            "OnSpawnVehicleEnd unavailable; final vehicle spawn audit was not installed.")
    end

    if not ProfessionVehicles then
        Server.log(options, Shared.LOG_SUMMARY,
            "ProfessionVehicles unavailable; profession worldgen filter was not installed.")
    else
        ProfessionVehicles.OnCreateRegion = Server.onProfessionVehicleCreateRegion
    end

    Server.vehicleSpawnFiltersInstalled = true
    Server.log(options, Shared.LOG_SUMMARY,
        "Automatic worldgen/profession filters installed; /addvehicle, addVehicleDebug and Server Shop are exempt.")
    return true
end

function Server.createScanRequest(player, centerX, centerY, centerZ, radius, desiredCount, regionKey, forced)
    local runtime = Server.ensureRuntime()
    local playerName = player:getUsername()
    -- Only one live request per player is useful. Replacing an unanswered one
    -- also prevents disconnected clients from growing this table indefinitely.
    for existingId, pending in pairs(runtime.pendingRequests) do
        if pending and pending.playerName == playerName then
            runtime.pendingRequests[existingId] = nil
        end
    end
    runtime.requestSequence = runtime.requestSequence + 1
    local requestId = tostring(runtime.requestSequence)
    local options = Shared.getOptions()

    runtime.pendingRequests[requestId] = {
        playerName = playerName,
        centerX = centerX,
        centerY = centerY,
        centerZ = centerZ or 0,
        radius = radius,
        desiredCount = desiredCount,
        regionKey = regionKey,
        forced = forced == true,
        createdHour = Shared.getWorldAgeHours()
    }

    sendServerCommand(player, Shared.MOD_ID, Shared.COMMAND_REQUEST_SCAN, {
        requestId = requestId,
        x = centerX,
        y = centerY,
        z = centerZ or 0,
        radius = radius,
        desiredCount = desiredCount,
        forced = forced == true
    })

    Server.log(options, Shared.LOG_DEBUG,
        string.format("Queued scan request id=%s player=%s forced=%s center=%d,%d,%d radius=%d desired=%d region=%s",
            requestId,
            player:getUsername(),
            tostring(forced == true),
            math.floor(centerX),
            math.floor(centerY),
            math.floor(centerZ or 0),
            math.floor(radius),
            math.floor(desiredCount or 0),
            tostring(regionKey)))
end

function Server.expirePendingRequests()
    local runtime = Server.ensureRuntime()
    local nowHour = Shared.getWorldAgeHours()
    local options = Shared.getOptions()
    for requestId, request in pairs(runtime.pendingRequests) do
        local createdHour = tonumber(request and request.createdHour) or nowHour
        if createdHour > nowHour or (nowHour - createdHour) >= 1 then
            Server.log(options, Shared.LOG_SUMMARY,
                string.format("Scan request expired without a client response id=%s player=%s region=%s forced=%s",
                    requestId,
                    safeString(request and request.playerName),
                    safeString(request and request.regionKey),
                    tostring(request and request.forced == true)))
            runtime.pendingRequests[requestId] = nil
        end
    end
end

function Server.processRegionForPlayer(player, centerX, centerY, centerZ, forced, forcedCount, forcedRadius)
    if not player then
        return
    end

    local options = Shared.getOptions()
    local regionKey = Shared.regionKeyFromXY(centerX, centerY)
    local regionState = Server.ensureRegionState(regionKey, centerX, centerY, options)
    local nowHour = Shared.getWorldAgeHours()

    if not forced and (nowHour - (regionState.lastProcessedHour or 0)) < options.regionRespawnIntervalHours then
        Server.log(options, Shared.LOG_DEBUG,
            string.format("Skipped region check player=%s region=%s reason=region_cooldown elapsed=%.2f required=%d",
                player:getUsername(),
                regionKey,
                nowHour - (regionState.lastProcessedHour or 0),
                options.regionRespawnIntervalHours))
        return
    end

    local currentCount, currentBurnt = Server.countVehiclesNear(centerX, centerY, options.activationRadius)
    local currentNormal = math.max(0, currentCount - currentBurnt)
    local normalTarget, burntTarget = Server.getRegionTargets(regionState, options)
    local normalMissing = math.max(0, normalTarget - currentNormal)
    local burntMissing = math.max(0, burntTarget - currentBurnt)
    local desiredMissing = normalMissing + burntMissing
    local requestCount = math.min(desiredMissing, options.maxRegionSpawnsPerPass)

    if forced then
        requestCount = math.max(1, math.min(forcedCount or options.adminForceSpawnCount, options.maxGlobalSpawnsPerPass))
    end

    Server.log(options, Shared.LOG_DEBUG,
        string.format("Region check player=%s forced=%s region=%s center=%d,%d currentNormal=%d currentBurnt=%d targetNormal=%d targetBurnt=%d missingNormal=%d missingBurnt=%d requestCount=%d",
            player:getUsername(),
            tostring(forced == true),
            regionKey,
            math.floor(centerX),
            math.floor(centerY),
            currentNormal,
            currentBurnt,
            normalTarget,
            burntTarget,
            normalMissing,
            burntMissing,
            requestCount))

    if requestCount <= 0 then
        regionState.lastProcessedHour = nowHour
        Server.markStateDirty()
        return
    end

    -- lastProcessedHour is intentionally NOT stamped here. Stamping it at
    -- request time punished regions whose client scan never answered: they
    -- would sit blocked for a full regionRespawnIntervalHours cooldown despite
    -- never having spawned anything. It is stamped instead once the round
    -- trip actually completes (Server.onScanResults), so a region that never
    -- gets a response is retried on the very next automatic pass.
    local radius = forced and (forcedRadius or options.adminForceRegionRadius) or options.scanRadius
    Server.createScanRequest(player, centerX, centerY, centerZ, radius, requestCount, regionKey, forced)
end

function Server.runAutomaticPass()
    local options = Shared.getOptions()
    if not options.enableRespawn then
        Server.log(options, Shared.LOG_DEBUG, "Automatic respawn skipped reason=disabled")
        return
    end

    local state = Server.getState()
    local nowHour = Shared.getWorldAgeHours()
    local lastRunHour = tonumber(state.lastRunHour) or 0
    local elapsedHours = nowHour - lastRunHour
    if elapsedHours < 0 then
        Server.log(options, Shared.LOG_SUMMARY,
            string.format("Automatic respawn cooldown reset because lastRunHour is in the future. now=%.2f last=%.2f", nowHour, lastRunHour))
        state.lastRunHour = 0
        Server.markStateDirty()
        elapsedHours = nowHour
    end

    if lastRunHour > 0 and elapsedHours < options.respawnIntervalHours then
        Server.log(options, Shared.LOG_DEBUG,
            string.format("Automatic respawn skipped reason=global_cooldown elapsed=%.2f required=%d", elapsedHours, options.respawnIntervalHours))
        return
    end

    local players = Server.getOnlinePlayersArray()
    if #players <= 0 then
        Server.log(options, Shared.LOG_DEBUG, "Automatic respawn skipped reason=no_online_players")
        return
    end

    local processed = 0
    local playerIndex = state.roundRobinIndex or 0
    local limit = math.min(options.spawnBatchSize, #players)
    for _ = 1, limit do
        local player = players[(playerIndex % #players) + 1]
        if player then
            Server.processRegionForPlayer(player, player:getX(), player:getY(), player:getZ(), false, nil, nil)
            processed = processed + 1
            playerIndex = playerIndex + 1
        end
    end

    state.roundRobinIndex = playerIndex
    state.lastRunHour = nowHour
    Server.markStateDirty()
    if processed > 0 then
        Server.log(options, Shared.LOG_SUMMARY, "Automatic respawn pass queued for " .. tostring(processed) .. " region(s).")
    end
end

function Server.onScanResults(player, args)
    if type(args) ~= "table" then
        return
    end
    local runtime = Server.ensureRuntime()
    local requestId = tostring(args.requestId or "")
    local request = runtime.pendingRequests[requestId]
    if not request then
        return
    end

    if not player or player:getUsername() ~= request.playerName then
        return
    end
    runtime.pendingRequests[requestId] = nil

    local options = Shared.getOptions()
    local state = Server.getState()
    local regionState = state.regions[request.regionKey]
    if not regionState then
        return
    end

    local candidates = type(args.candidates) == "table" and args.candidates or {}
    local spawned = 0
    local maxSpawn = math.min(request.desiredCount or 0, options.maxGlobalSpawnsPerPass)
    local candidateLimit = math.max(4, maxSpawn * 4)
    Server.log(options, Shared.LOG_DEBUG,
        string.format("Received scan results id=%s player=%s forced=%s region=%s candidates=%d maxSpawn=%d",
            requestId,
            player:getUsername(),
            tostring(request.forced == true),
            request.regionKey,
            #candidates,
            maxSpawn))

    if request.forced and #candidates < maxSpawn then
        candidates = Server.collectForcedFallbackCandidates(request, options, maxSpawn)
        Server.log(options, Shared.LOG_SUMMARY,
            string.format("Forced server fallback scan player=%s region=%s candidates=%d radius=%d",
                player:getUsername(),
                request.regionKey,
                #candidates,
                math.floor(tonumber(request.radius) or 0)))
    end

    local checkedCandidates = 0
    for _, candidate in ipairs(candidates) do
        if spawned >= maxSpawn then
            break
        end
        checkedCandidates = checkedCandidates + 1
        if checkedCandidates > candidateLimit then
            break
        end

        candidate.centerX = request.centerX
        candidate.centerY = request.centerY
        local success, result = Server.spawnFromCandidate(candidate, regionState, options, request)
        if success then
            spawned = spawned + 1
            Server.log(options, Shared.LOG_SUMMARY,
                string.format("Spawned %s at %d,%d zone=%s region=%s", tostring(result), tonumber(candidate.x) or -1, tonumber(candidate.y) or -1, safeString(candidate.zoneType), request.regionKey))
        elseif options.debugLogs then
            Server.log(options, Shared.LOG_DEBUG,
                string.format("Skipped candidate at %s,%s reason=%s", safeString(candidate.x), safeString(candidate.y), safeString(result)))
        end
    end

    if spawned <= 0 then
        Server.log(options, Shared.LOG_DEBUG,
            string.format("No valid vehicle spawned for player=%s forced=%s region=%s candidates=%d",
                player:getUsername(),
                tostring(request.forced == true),
                request.regionKey,
                #candidates))
    end

    -- The round trip completed (whether or not it produced a spawn), so the
    -- region's cooldown starts now. See the comment in processRegionForPlayer
    -- for why this is not stamped when the scan request is merely queued.
    regionState.lastProcessedHour = Shared.getWorldAgeHours()
    Server.markStateDirty()
end

function Server.onClientCommand(module, command, player, args)
    if module ~= Shared.MOD_ID then
        return
    end

    if command == Shared.COMMAND_SUBMIT_SCAN_RESULTS then
        Server.onScanResults(player, args)
    elseif command == Shared.COMMAND_FORCE_RESPAWN_AREA then
        if not Shared.isAdminPlayer(player) then
            return
        end
        local options = Shared.getOptions()
        if not options.adminToolsEnabled then
            return
        end
        local commandArgs = type(args) == "table" and args or {}
        local x = finiteNumber(commandArgs.x) or player:getX()
        local y = finiteNumber(commandArgs.y) or player:getY()
        local z = finiteNumber(commandArgs.z) or player:getZ()
        local radius = finiteNumber(commandArgs.radius) or options.adminForceRegionRadius
        local count = finiteNumber(commandArgs.count) or options.adminForceSpawnCount
        radius = math.max(16, math.min(256, math.floor(radius)))
        count = math.max(1, math.min(options.maxGlobalSpawnsPerPass, math.floor(count)))
        Server.processRegionForPlayer(player, x, y, z, true, count, radius)
        Server.log(options, Shared.LOG_SUMMARY,
            string.format("Admin %s forced respawn at %d,%d radius=%d count=%d", player:getUsername(), math.floor(x), math.floor(y), math.floor(radius), math.floor(count)))
    end
end

function Server.init()
    if Server.initialized then
        return
    end

    local options = Shared.getOptions()
    Server.getState()
    Server.ensureRuntime()
    Shared.clearInstalledVehiclePoolCache()
    Server.disableVehicleStoryEvents(options)
    Server.buildAutomaticSpawnPools(options)
    Server.installVehicleSpawnFilters(options)
    Server.initialized = true
    Server.log(options, Shared.LOG_SUMMARY,
        "VRR initialized. modVersion=" .. tostring(Shared.MOD_VERSION)
        .. " stateVersion=" .. tostring(Shared.VERSION)
        .. " policy=" .. tostring(Shared.SPAWN_POLICY_ID)
        .. " disableVanillaSpawns=" .. tostring(options.disableVanillaSpawns)
        .. " manualSpawns=unfiltered")
    Server.saveState()
end

if Events.OnInitGlobalModData then
    Events.OnInitGlobalModData.Add(Server.init)
end

if Events.OnInitWorld then
    Events.OnInitWorld.Add(function()
        local options = Shared.getOptions()
        Server.disableVehicleStoryEvents(options)
        if Server.initialized then
            Shared.clearInstalledVehiclePoolCache()
            Server.buildAutomaticSpawnPools(options)
        end
    end)
end

if Events.OnClientCommand then
    Events.OnClientCommand.Add(Server.onClientCommand)
end

if Events.EveryHours then
    Events.EveryHours.Add(function()
        if not Server.initialized then
            Server.init()
        end
        Server.disableVehicleStoryEvents(Shared.getOptions())
        Server.expirePendingRequests()
        Server.runAutomaticPass()
        Server.saveState()
    end)
end

if Events.OnTick then
    Events.OnTick.Add(function()
        Server.processPendingConditionApplications()
        Server.processBlockedVehicleRemovals()
    end)
end
