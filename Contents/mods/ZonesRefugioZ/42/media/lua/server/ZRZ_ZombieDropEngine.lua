-- Zones Refugio Z - server-authoritative zombie corpse drops by zone loot rules.

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._zombieDropEngineLoaded then return end
ZRZ._zombieDropEngineLoaded = true

local S = ZRZ.Server
local CHANCE_SCALE = 10000
local invalidItemIds = {}

local function dropLogEnabled(options)
    return (options and options.logMode or ZRZ.LOG_OFF) >= ZRZ.LOG_DEBUG
end

local function dropOptions()
    local vars = SandboxVars and SandboxVars.ZonesRefugioZ or {}
    return {
        logMode = math.floor(ZRZ.clamp(vars.ZombieLogMode, 1, 3, ZRZ.LOG_SUMMARY)),
    }
end

local function percentRoll(chancePercent)
    local chance = tonumber(chancePercent) or 0
    if chance <= 0 then return false end
    if chance >= 100 then return true end
    local threshold = math.max(1, math.floor(chance * CHANCE_SCALE + 0.5))
    return ZombRand(100 * CHANCE_SCALE) < threshold
end

local function quantityFor(entry)
    local minimum = math.max(1, math.floor(tonumber(entry.minAmount) or 1))
    local maximum = math.max(minimum, math.floor(tonumber(entry.maxAmount) or minimum))
    if maximum <= minimum then return minimum end
    return ZombRand(minimum, maximum + 1)
end

local function addItemToZombie(zombie, itemId)
    if not zombie or not zombie.getInventory then return false end
    local inventory = zombie:getInventory()
    if not inventory then return false end
    local ok, item = pcall(function() return inventory:AddItem(itemId) end)
    if ok and item then return true, item end
    if not invalidItemIds[itemId] then
        invalidItemIds[itemId] = true
        ZRZ.log("WARN", "Zombie drop item invalido ignorado: " .. tostring(itemId))
    end
    return false, nil
end

local function resolveZombieDropZone(x, y, z)
    local zones = S.getZonesAt and S.getZonesAt(x, y, z) or nil
    local blockedByDisabled = false
    local sawLootZone = false
    for _, zone in ipairs(zones or {}) do
        local loot = zone and zone.rules and zone.rules.loot or nil
        if loot then
            sawLootZone = true
            if loot.mode == "disabled" then blockedByDisabled = true end
        end
        if loot
            and loot.mode ~= "disabled"
            and loot.zombieDropsEnabled == true
            and type(loot.zombieDrops) == "table"
            and #loot.zombieDrops > 0 then
            return zone, loot, nil
        end
    end
    if blockedByDisabled then return nil, nil, "loot_disabled" end
    if sawLootZone then return nil, nil, "no_enabled_drop_rules" end
    return nil, nil, "no_zone"
end

local function applyZombieDrops(zombie)
    if not S.isReady() or not ZRZ.sandboxEnabled() or not zombie then return end
    local options = dropOptions()
    local md = zombie:getModData()
    if md and md.ZRZZombieDropsDone then return end

    local zone, rules, skipReason = resolveZombieDropZone(zombie:getX(), zombie:getY(), zombie:getZ())
    if not zone or not rules then
        if dropLogEnabled(options) and skipReason ~= "no_zone" then
            ZRZ.log("LOOT", "Zombie drops skipped: reason=" .. tostring(skipReason)
                .. " x=" .. tostring(math.floor(tonumber(zombie:getX()) or 0))
                .. " y=" .. tostring(math.floor(tonumber(zombie:getY()) or 0))
                .. " z=" .. tostring(math.floor(tonumber(zombie:getZ()) or 0)))
        end
        return
    end

    local dropped = 0
    local rolledEntries = 0
    local skippedChance = 0
    local failedAdds = 0
    for _, entry in ipairs(rules.zombieDrops) do
        if entry.enabled ~= false and percentRoll(entry.chancePercent) then
            rolledEntries = rolledEntries + 1
            local quantity = quantityFor(entry)
            for _ = 1, quantity do
                local ok, item = addItemToZombie(zombie, entry.itemId)
                if ok and item then
                    dropped = dropped + 1
                else
                    failedAdds = failedAdds + 1
                end
            end
        elseif entry.enabled ~= false then
            skippedChance = skippedChance + 1
        end
    end

    if md then md.ZRZZombieDropsDone = true end
    if dropLogEnabled(options) or dropped > 0 then
        ZRZ.log("LOOT", "Zombie drops evaluated: zone=" .. tostring(zone.name)
            .. " zoneId=" .. tostring(zone.id)
            .. " entries=" .. tostring(#(rules.zombieDrops or {}))
            .. " rolled=" .. tostring(rolledEntries)
            .. " skippedChance=" .. tostring(skippedChance)
            .. " failedAdds=" .. tostring(failedAdds)
            .. " total=" .. tostring(dropped))
    end
end

Events.OnZombieDead.Add(function(zombie)
    -- A dead NPC is a dead person, not a walker: their corpse carries what
    -- they were wearing and nothing this engine rolls.
    if ZRZ.isNPCBody then
        local person, result = pcall(ZRZ.isNPCBody, zombie)
        if person and result then return end
    end
    local ok, err = pcall(applyZombieDrops, zombie)
    if not ok then
        ZRZ.log("ERROR", "Zombie drop engine: " .. tostring(err))
    end
end)
