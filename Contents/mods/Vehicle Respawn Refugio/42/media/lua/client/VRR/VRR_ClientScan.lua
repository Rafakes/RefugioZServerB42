if isServer() then
    return
end

if not VRR then
    return
end

require "VehicleZoneDefinition"

local Shared = VRR
local Client = Shared.Client or {}
Shared.Client = Client

Client.BAD_TILE_PATTERNS = {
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

Client.ROAD_TILE_PATTERNS = {
    "asphalt",
    "concrete",
    "pavement",
    "street",
    "road",
    "parking"
}

function Client.log(options, message)
    if not options.debugLogs then
        return
    end
    print("[VRR] " .. tostring(message))
end

function Client.getContextOptions()
    return Shared.getOptions()
end

function Client.isIntersectingSafehouse(square)
    if not square or not SafeHouse or not SafeHouse.getSafeHouseList then
        return false
    end

    local list = SafeHouse.getSafeHouseList()
    if not list then
        return false
    end

    local carX = square:getX()
    local carY = square:getY()
    local carW = 3
    local carH = 5
    for index = 0, list:size() - 1 do
        local sh = list:get(index)
        if sh then
            local shX = sh:getX()
            local shY = sh:getY()
            local shW = sh:getW()
            local shH = sh:getH()
            if (carX < shX + shW) and (carX + carW > shX) and (carY < shY + shH) and (carY + carH > shY) then
                return true
            end
        end
    end

    return false
end

function Client.hasBadPattern(name, patterns)
    local lowered = string.lower(tostring(name or ""))
    for _, pattern in ipairs(patterns) do
        if string.find(lowered, pattern) then
            return true
        end
    end
    return false
end

function Client.isBadTile(square)
    if not square then
        return true
    end

    local floor = square:getFloor()
    if floor and floor:getSprite() and floor:getSprite():getName() then
        if Client.hasBadPattern(floor:getSprite():getName(), Client.BAD_TILE_PATTERNS) then
            return true
        end
    end

    local objects = square:getObjects()
    if objects then
        for index = 0, objects:size() - 1 do
            local object = objects:get(index)
            local sprite = object and object:getSprite() or nil
            if sprite and sprite:getName() and Client.hasBadPattern(sprite:getName(), Client.BAD_TILE_PATTERNS) then
                return true
            end
        end
    end

    return false
end

function Client.isPaved(square)
    if not square then
        return false
    end

    local floor = square:getFloor()
    if floor and floor:getSprite() and floor:getSprite():getName() then
        return Client.hasBadPattern(floor:getSprite():getName(), Client.ROAD_TILE_PATTERNS)
    end

    return false
end

function Client.isZoneParkingLike(zoneType)
    local normalized = string.lower(tostring(zoneType or ""))
    return normalized == "parkingstall" or normalized == "trailerpark" or normalized == "garage" or normalized == "junkyard"
end

function Client.hasAvailableVehiclePool(zoneType, options)
    -- Pool ownership is server-side. The client only proposes safe squares;
    -- the authoritative server decides whether a normal or burnt script is
    -- currently available and rejects the candidate otherwise.
    return true
end

function Client.isSpotClear(square, strict, isHorizontal, isParking, options, ignoreLocalPlayerDistance)
    if not square then
        return false
    end

    local player = getPlayer()
    if player and not ignoreLocalPlayerDistance then
        local dx = player:getX() - square:getX()
        local dy = player:getY() - square:getY()
        if ((dx * dx) + (dy * dy)) < (options.minPlayerDistance * options.minPlayerDistance) then
            return false
        end
    end

    if not strict then
        return not square:isVehicleIntersecting()
    end

    if options.safehouseProtection and Client.isIntersectingSafehouse(square) then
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
            if not isParking and testSquare:getRoom() then
                return false
            end
            if Client.isBadTile(testSquare) then
                return false
            end
            if not isParking and not Client.isPaved(testSquare) then
                return false
            end
        end
    end

    return true
end

function Client.collectCandidateZones(centerX, centerY, radius, options)
    local meta = getWorld() and getWorld():getMetaGrid() or nil
    if not meta or not meta.getZonesAt then
        return {}
    end

    local result = {}
    local seen = {}
    local step = 6
    local radiusInt = math.floor(radius)
    for tx = math.floor(centerX - radiusInt), math.floor(centerX + radiusInt), step do
        for ty = math.floor(centerY - radiusInt), math.floor(centerY + radiusInt), step do
            local dx = tx - centerX
            local dy = ty - centerY
            if ((dx * dx) + (dy * dy)) <= (radiusInt * radiusInt) then
                local zones = meta:getZonesAt(tx, ty, 0)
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
                                    result[#result + 1] = zone
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return result
end

function Client.tryZoneCandidate(zone, options, forced, centerX, centerY, radius)
    local cell = getCell()
    local zoneType = zone:getType()
    local zoneWidth = zone:getWidth()
    local zoneHeight = zone:getHeight()
    local isParking = Client.isZoneParkingLike(zoneType)

    local pad = isParking and 2 or 0
    local xMin = zone:getX() + pad
    local yMin = zone:getY() + pad
    local xMax = zone:getX() + math.max(pad, zoneWidth - 1 - pad)
    local yMax = zone:getY() + math.max(pad, zoneHeight - 1 - pad)
    if xMax < xMin then xMax = zone:getX() end
    if yMax < yMin then yMax = zone:getY() end

    -- Enumerate every tile in the padded box and shuffle it, instead of
    -- sampling 20 random points with replacement. A busy lot with only one
    -- free stall left could easily dodge 20 random draws and get reported as
    -- full, pushing the spawn out to a road/town candidate even though a
    -- marked parking slot was still open.
    local tiles = {}
    for tx = xMin, xMax do
        for ty = yMin, yMax do
            tiles[#tiles + 1] = { tx, ty }
        end
    end
    for index = #tiles, 2, -1 do
        local swapIndex = ZombRand(index) + 1
        tiles[index], tiles[swapIndex] = tiles[swapIndex], tiles[index]
    end

    local attempts = math.min(#tiles, 200)
    for i = 1, attempts do
        local tx, ty = tiles[i][1], tiles[i][2]
        local dx = tx - centerX
        local dy = ty - centerY
        local withinRadius = ((dx * dx) + (dy * dy)) <= (radius * radius)
        local square = withinRadius and cell:getGridSquare(tx, ty, 0) or nil
        if square then
            local isHorizontal = ZombRand(2) == 1
            local strict = not isParking
            if Client.isSpotClear(square, strict, isHorizontal, isParking, options, forced == true) then
                if Client.hasAvailableVehiclePool(zoneType, options) then
                    local dir = "N"
                    if isHorizontal then
                        dir = (ZombRand(2) == 0) and "E" or "W"
                    else
                        dir = (ZombRand(2) == 0) and "N" or "S"
                    end

                    return {
                        x = square:getX(),
                        y = square:getY(),
                        z = square:getZ(),
                        dir = dir,
                        zoneType = zoneType
                    }
                end
            end
        end
    end

    return nil
end

function Client.tryForcedPavedCandidate(centerX, centerY, radius, options)
    local cell = getCell()
    local radiusInt = math.floor(radius)
    for _ = 1, 80 do
        local tx = ZombRand(math.floor(centerX - radiusInt), math.floor(centerX + radiusInt) + 1)
        local ty = ZombRand(math.floor(centerY - radiusInt), math.floor(centerY + radiusInt) + 1)
        local dx = tx - centerX
        local dy = ty - centerY
        if ((dx * dx) + (dy * dy)) <= (radiusInt * radiusInt) then
            local square = cell:getGridSquare(tx, ty, 0)
            local isHorizontal = ZombRand(2) == 1
            if Client.isSpotClear(square, true, isHorizontal, false, options, true) then
                local dir = "N"
                if isHorizontal then
                    dir = (ZombRand(2) == 0) and "E" or "W"
                else
                    dir = (ZombRand(2) == 0) and "N" or "S"
                end

                return {
                    x = square:getX(),
                    y = square:getY(),
                    z = square:getZ(),
                    dir = dir,
                    zoneType = "parkingstall"
                }
            end
        end
    end

    return nil
end

function Client.tryRandomZonePointCandidate(centerX, centerY, radius, options, forced)
    local cell = getCell()
    local meta = getWorld() and getWorld():getMetaGrid() or nil
    if not meta or not meta.getZonesAt then
        return nil
    end

    local radiusInt = math.floor(radius)
    for _ = 1, 80 do
        local dist = ZombRand(0, radiusInt + 1)
        local angle = ZombRandFloat(0.0, 6.28318)
        local tx = math.floor(centerX + dist * math.cos(angle))
        local ty = math.floor(centerY + dist * math.sin(angle))
        local zones = meta:getZonesAt(tx, ty, 0)
        if zones then
            for index = 0, zones:size() - 1 do
                local zone = zones:get(index)
                if zone then
                    local zoneType = string.lower(zone:getType() or "")
                    if Shared.isVehicleZoneAllowed(zoneType, options) then
                        local isParking = Client.isZoneParkingLike(zoneType)
                        local square = cell:getGridSquare(tx, ty, 0)
                        if isParking then
                            local pad = 2
                            local zoneWidth = zone:getWidth()
                            local zoneHeight = zone:getHeight()
                            if zoneWidth > (pad * 2) and zoneHeight > (pad * 2) then
                                if tx < (zone:getX() + pad)
                                or tx >= (zone:getX() + zoneWidth - pad)
                                or ty < (zone:getY() + pad)
                                or ty >= (zone:getY() + zoneHeight - pad)
                                then
                                    square = nil
                                end
                            end
                        end

                        if square then
                            local isHorizontal = ZombRand(2) == 1
                            local strict = not isParking
                            if Client.isSpotClear(square, strict, isHorizontal, isParking, options, forced == true) then
                                if Client.hasAvailableVehiclePool(zoneType, options) then
                                    local dir = "N"
                                    if isHorizontal then
                                        dir = (ZombRand(2) == 0) and "E" or "W"
                                    else
                                        dir = (ZombRand(2) == 0) and "N" or "S"
                                    end

                                    return {
                                        x = square:getX(),
                                        y = square:getY(),
                                        z = square:getZ(),
                                        dir = dir,
                                        zoneType = zoneType
                                    }
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    return nil
end

function Client.performScan(args)
    local options = Client.getContextOptions()
    local centerX = tonumber(args.x)
    local centerY = tonumber(args.y)
    local centerZ = tonumber(args.z) or 0
    local radius = tonumber(args.radius) or options.scanRadius
    local desiredCount = tonumber(args.desiredCount) or 1
    local forced = args.forced == true
    if not centerX or not centerY then
        return
    end

    local zones = Client.collectCandidateZones(centerX, centerY, radius, options)
    local candidates = {}
    if #zones > 1 then
        for index = #zones, 2, -1 do
            local swapIndex = ZombRand(index) + 1
            zones[index], zones[swapIndex] = zones[swapIndex], zones[index]
        end
    end

    if options.preferParkingSpawns then
        -- Keep the parking-like zones (already shuffled above) ahead of road
        -- zones so the loop below exhausts every designated slot in range
        -- before it ever falls back to a road/town candidate.
        local parkingZones = {}
        local otherZones = {}
        for _, zone in ipairs(zones) do
            if Client.isZoneParkingLike(zone:getType()) then
                parkingZones[#parkingZones + 1] = zone
            else
                otherZones[#otherZones + 1] = zone
            end
        end
        for _, zone in ipairs(otherZones) do
            parkingZones[#parkingZones + 1] = zone
        end
        zones = parkingZones
    end

    for _, zone in ipairs(zones) do
        if #candidates >= desiredCount * 4 then
            break
        end

        local candidate = Client.tryZoneCandidate(zone, options, forced, centerX, centerY, radius)
        if candidate then
            candidates[#candidates + 1] = candidate
        end
    end

    while #candidates < desiredCount * 4 do
        local candidate = Client.tryRandomZonePointCandidate(centerX, centerY, radius, options, forced)
        if not candidate then
            break
        end
        candidates[#candidates + 1] = candidate
    end

    if forced then
        while #candidates < desiredCount * 4 do
            local candidate = Client.tryForcedPavedCandidate(centerX, centerY, radius, options)
            if not candidate then
                break
            end
            candidates[#candidates + 1] = candidate
        end
    end

    local player = getPlayer()
    Client.log(options,
        string.format("Completed scan request id=%s player=%s forced=%s center=%d,%d radius=%d zones=%d candidates=%d desired=%d",
            tostring(args.requestId),
            player and player:getUsername() or "unknown",
            tostring(forced),
            math.floor(centerX),
            math.floor(centerY),
            math.floor(radius),
            #zones,
            #candidates,
            desiredCount))

    sendClientCommand(Shared.MOD_ID, Shared.COMMAND_SUBMIT_SCAN_RESULTS, {
        requestId = args.requestId,
        x = centerX,
        y = centerY,
        z = centerZ,
        candidates = candidates
    })
end

function Client.onServerCommand(module, command, args)
    if module ~= Shared.MOD_ID then
        return
    end

    if command == Shared.COMMAND_REQUEST_SCAN then
        Client.performScan(args or {})
    end
end

if Events.OnServerCommand then
    Events.OnServerCommand.Add(Client.onServerCommand)
end
