-- Zones Refugio Z - environment engine (server).
--
--   radiation  health drains while a player stands in a radioactive zone,
--              unless a filtered gas mask or a hazmat suit is worn. The server
--              copy of the player is the one that counts in B42.
--   hunting    wild animals are spawned in hunting zones near players, up to
--              a cap per zone, and traps inside get a second roll.
--
-- The green haze and the forage bonus live on the client (ZRZ_Environment.lua).

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._environmentEngineLoaded then return end
ZRZ._environmentEngineLoaded = true
local S = ZRZ.Server

local RADIATION_STEP_MS = 5000
local HUNTING_STEP_MS = 30000
local SPAWN_MIN_DISTANCE = 18      -- tiles from the nearest player
local SPAWN_MAX_DISTANCE = 60
local SPAWN_ATTEMPTS = 24
local COUNT_MARGIN = 30            -- animals that wandered just outside still count

local lastRadiation = 0
local lastHunting = 0
local lastSpawnHour = {}           -- zoneId -> world age hour of the last spawn

local function now() return getTimestampMs and getTimestampMs() or 0 end

local function worldHours()
    local ok, value = pcall(function() return getGameTime():getWorldAgeHours() end)
    return ok and tonumber(value) or 0
end

local function onlinePlayers()
    local out = {}
    local players = getOnlinePlayers and getOnlinePlayers() or nil
    if not players then return out end
    for i = 0, players:size() - 1 do
        local player = players:get(i)
        if player then out[#out + 1] = player end
    end
    return out
end

-- ------------------------------------------------------------------ radiation

local function wornTypes(player)
    local out = {}
    pcall(function()
        local worn = player:getWornItems()
        for i = 0, worn:size() - 1 do
            local item = worn:getItemByIndex(i)
            if item then out[#out + 1] = item:getFullType() end
        end
    end)
    return out
end

local function immune(player)
    local result = false
    pcall(function()
        if player:isDead() then result = true return end
        if player.isGodMod and player:isGodMod() then result = true return end
        if player.isInvincible and player:isInvincible() then result = true end
    end)
    return result
end

local function radiationStep(seconds)
    for _, player in ipairs(onlinePlayers()) do
        local x, y, z = math.floor(player:getX()), math.floor(player:getY()), math.floor(player:getZ())
        local zone, rules = S.resolveGroup(x, y, z, "radiation")
        if zone and rules and rules.mode == "override" and (tonumber(rules.damagePerMinute) or 0) > 0
            and not immune(player) and not ZRZ.radiationShielded(rules, wornTypes(player)) then
            local amount = rules.damagePerMinute * seconds / 60
            pcall(function() player:getBodyDamage():ReduceGeneralHealth(amount) end)
        end
    end
end

-- -------------------------------------------------------------------- hunting

local speciesById = {}
for _, def in ipairs(ZRZ.HUNTING_SPECIES) do speciesById[def.id] = def end

local function inZoneWithMargin(zone, x, y, margin)
    for _, area in ipairs(zone.areas or {}) do
        if x >= area.x1 - margin and x <= area.x2 + margin and y >= area.y1 - margin and y <= area.y2 + margin then
            return true
        end
    end
    return false
end

local function wildAnimalsNear(zone)
    local count = 0
    pcall(function()
        local list = getCell():getObjectList()
        for i = 0, list:size() - 1 do
            local obj = list:get(i)
            if obj and instanceof(obj, "IsoAnimal") and inZoneWithMargin(zone, obj:getX(), obj:getY(), COUNT_MARGIN) then
                count = count + 1
            end
        end
    end)
    return count
end

local function nearestPlayerDistance(players, x, y)
    local best = math.huge
    for _, player in ipairs(players) do
        local dx, dy = player:getX() - x, player:getY() - y
        local d = math.sqrt(dx * dx + dy * dy)
        if d < best then best = d end
    end
    return best
end

-- A loaded, free, outdoor ground square inside the zone, out of the players'
-- faces but close enough that its chunk is streamed in.
local function pickSquare(zone, players)
    local areas = zone.areas or {}
    if #areas == 0 then return nil end
    local cell = getCell()
    for _ = 1, SPAWN_ATTEMPTS do
        local area = areas[ZombRand(#areas) + 1]
        local x = area.x1 + ZombRand(area.x2 - area.x1 + 1)
        local y = area.y1 + ZombRand(area.y2 - area.y1 + 1)
        local distance = nearestPlayerDistance(players, x, y)
        if distance >= SPAWN_MIN_DISTANCE and distance <= SPAWN_MAX_DISTANCE then
            local square = cell:getGridSquare(x, y, 0)
            local ok = false
            if square then
                pcall(function() ok = square:isOutside() and square:isFree(false) end)
                if ok then
                    local water = false
                    pcall(function() water = square:Is(IsoFlagType.water) end)
                    ok = not water
                end
            end
            if ok then return square end
        end
    end
    return nil
end

local function spawnOne(def, square)
    local animalType = def.types[ZombRand(#def.types) + 1]
    local breedName = def.breeds[ZombRand(#def.breeds) + 1]
    local ok, err = pcall(function()
        local breed = AnimalDefinitions.getDef(animalType):getBreedByName(breedName)
        local animal = addAnimal(getCell(), square:getX(), square:getY(), square:getZ(), animalType, breed, false)
        animal:addToWorld()
    end)
    if not ok then ZRZ.debug("Hunting spawn failed (" .. tostring(animalType) .. "): " .. tostring(err)) end
    return ok
end

local function playersNear(zone, players)
    local near = {}
    for _, player in ipairs(players) do
        if inZoneWithMargin(zone, player:getX(), player:getY(), SPAWN_MAX_DISTANCE) then near[#near + 1] = player end
    end
    return near
end

local function huntingStep()
    if not (addAnimal and AnimalDefinitions and AnimalDefinitions.getDef) then return end
    local players = onlinePlayers()
    if #players == 0 then return end
    local hour = worldHours()
    for id, zone in pairs(S.getZones()) do
        local rules = zone.enabled ~= false and zone.rules and zone.rules.hunting
        if rules and rules.mode == "override" and rules.spawnEnabled and #rules.species > 0 and rules.maxAnimals > 0 then
            local last = lastSpawnHour[id]
            if not last or hour - last >= rules.spawnIntervalHours then
                local near = playersNear(zone, players)
                if #near > 0 then
                    local room = rules.maxAnimals - wildAnimalsNear(zone)
                    if room > 0 then
                        local def = speciesById[rules.species[ZombRand(#rules.species) + 1]]
                        local square = def and pickSquare(zone, near)
                        if square then
                            local spawned = 0
                            for _ = 1, math.min(room, rules.groupSize) do
                                if spawnOne(def, square) then spawned = spawned + 1 end
                            end
                            ZRZ.debug("Hunting zone " .. tostring(id) .. ": spawned " .. spawned .. " " .. def.id)
                        end
                    end
                    -- Counted as a try even when full or no square was found,
                    -- so a crowded zone is not scanned every step.
                    lastSpawnHour[id] = hour
                end
            end
        end
    end
end

-- Traps inside a hunting zone roll again when the vanilla check caught nothing.
local function installTrapBonus()
    if not (STrapGlobalObject and STrapGlobalObject.checkForAnimal) then return end
    if STrapGlobalObject._zrzHuntingWrapped then return end
    STrapGlobalObject._zrzHuntingWrapped = true
    local original = STrapGlobalObject.checkForAnimal
    STrapGlobalObject.checkForAnimal = function(self, square, ...)
        original(self, square, ...)
        if square or self.destroyed or (self.animal and self.animal.type) then return end
        local ok, bonus = pcall(function()
            if not S.isReady() or not ZRZ.sandboxEnabled() then return 0 end
            local _, rules = S.resolveGroup(math.floor(self.x), math.floor(self.y), math.floor(self.z or 0), "hunting")
            if rules and rules.mode == "override" then return rules.bonusPercent or 0 end
            return 0
        end)
        if ok and bonus > 0 and ZombRand(100) < bonus then
            original(self, square, ...)
        end
    end
end

-- ----------------------------------------------------------------------- loop

local function onTick()
    if not S.isReady() or not ZRZ.sandboxEnabled() then return end
    local t = now()
    if t - lastRadiation >= RADIATION_STEP_MS then
        local seconds = lastRadiation > 0 and math.min(30, (t - lastRadiation) / 1000) or RADIATION_STEP_MS / 1000
        lastRadiation = t
        local ok, err = pcall(radiationStep, seconds)
        if not ok then ZRZ.debug("Radiation step error: " .. tostring(err)) end
    end
    if t - lastHunting >= HUNTING_STEP_MS then
        lastHunting = t
        local ok, err = pcall(huntingStep)
        if not ok then ZRZ.debug("Hunting step error: " .. tostring(err)) end
    end
end

installTrapBonus()
Events.OnTick.Add(onTick)
