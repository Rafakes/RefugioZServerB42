-- Cosmetic light only. Equipped items already arrive through vanilla player sync.
-- No inventory changes, modData, packets or persistent world lights.
if isServer() then return end

local MASK = "RZHalloween.RZHW_PumpkinHead"
local lights = {}
local nextUpdate = 0
local INTERVAL = 100 -- milliseconds, independent of rendering frame rate
local VIEW_RANGE = 32

local function removeLight(player)
    local record = lights[player]
    if record then
        record.cell:removeLamppost(record.light)
        lights[player] = nil
    end
end

local function clearLights()
    for player in pairs(lights) do removeLight(player) end
    if RZHWViewpointLights then RZHWViewpointLights.clear() end
    nextUpdate = 0
end

local function hasMask(player)
    local worn = player:getWornItems()
    for i = 0, worn:size() - 1 do
        local item = worn:getItemByIndex(i)
        if item and item:getFullType() == MASK then return true end
    end
    return false
end

local function isNearby(player, viewers)
    for _, viewer in ipairs(viewers) do
        if math.abs(player:getX() - viewer:getX()) <= VIEW_RANGE
            and math.abs(player:getY() - viewer:getY()) <= VIEW_RANGE
            and math.abs(player:getZ() - viewer:getZ()) < 1 then
            return true
        end
    end
    return false
end

local function updatePlayer(player, cell, viewers, seen, bridge)
    if seen[player] then return end
    seen[player] = true
    if player:isDead() or not player:getCurrentSquare()
        or not isNearby(player, viewers) or not hasMask(player) then
        removeLight(player)
        return
    end

    if bridge then
        removeLight(player) -- Viewpoint otherwise places this source at ceiling height.
        bridge.add(player)
        return
    end

    local x, y, z = math.floor(player:getX()), math.floor(player:getY()), math.floor(player:getZ())
    local record = lights[player]
    if record and record.cell == cell and record.x == x and record.y == y and record.z == z then
        return -- keep a stationary light; don't invalidate lighting every frame
    end
    removeLight(player)
    -- Recreate only when crossing a tile: add/remove invalidates B42's light cache.
    local light = IsoLightSource.new(x, y, z, 0.85, 0.32, 0.055, 3)
    cell:addLamppost(light)
    lights[player] = { light = light, cell = cell, x = x, y = y, z = z }
end

local function onTick()
    local now = getTimestampMs()
    if now < nextUpdate then return end
    nextUpdate = now + INTERVAL
    local cell = getCell()
    if not cell then clearLights(); return end
    local bridge = RZHWViewpointLights
    if bridge and bridge.available() then
        bridge.begin()
    else
        if bridge then bridge.clear() end -- don't retain a 3D batch while in isometric view
        bridge = nil
    end

    local viewers = {}
    for i = 0, getNumActivePlayers() - 1 do
        local player = getSpecificPlayer(i)
        if player then viewers[#viewers + 1] = player end
    end
    local seen = {}
    for _, player in ipairs(viewers) do updatePlayer(player, cell, viewers, seen, bridge) end
    if isClient() then
        local online = getOnlinePlayers()
        if online then
            for i = 0, online:size() - 1 do
                updatePlayer(online:get(i), cell, viewers, seen, bridge)
            end
        end
    end
    if bridge then bridge.commit() end
    for player in pairs(lights) do
        if not seen[player] then removeLight(player) end
    end
end

Events.OnTick.Add(onTick)
Events.OnGameStart.Add(clearLights)
Events.OnDisconnect.Add(clearLights)
Events.OnMainMenuEnter.Add(clearLights)
