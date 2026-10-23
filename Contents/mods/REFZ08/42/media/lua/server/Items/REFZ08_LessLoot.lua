require "Items/Distributions.lua"
require "Items/ProceduralDistributions.lua"
require "Items/SuburbsDistributions.lua"
require "Vehicles/VehicleDistributions.lua"

local DEFAULT_MAX_ROLLS = 1
local MIN_MAX_ROLLS = 1
local MAX_MAX_ROLLS = 4

local function getMaxRolls()
    local value = DEFAULT_MAX_ROLLS
    if SandboxVars and SandboxVars.REFZ08 and SandboxVars.REFZ08.MaxRolls ~= nil then
        value = tonumber(SandboxVars.REFZ08.MaxRolls) or DEFAULT_MAX_ROLLS
    end

    value = math.floor(value)
    return math.max(MIN_MAX_ROLLS, math.min(MAX_MAX_ROLLS, value))
end

local function tweakRolls(zoneKey, zone, maxRolls)
    if zone.rolls and zone.rolls > maxRolls then
        zone.rolls = maxRolls
    end
end

local function loopOnTable(table, maxRolls)
    for zoneKey, zone in pairs(table) do
        if type(zone) == "table" then
            if zone and zone.items then
                tweakRolls(zoneKey, zone, maxRolls)
                if zone.junk and zone.junk.items[1] then
                    tweakRolls(zoneKey, zone.junk, maxRolls)
                end
            else
                if zone and not zone.procedural then
                    loopOnTable(zone, maxRolls) -- recursive call until we find zone.items or zone.procedural
                end
            end
        end
    end
end

local function modifyAllLootRolls()
    ProceduralDistributions = ProceduralDistributions or {}
    VehicleDistributions = VehicleDistributions or {}
    SuburbsDistributions = SuburbsDistributions or {}
    Distributions = Distributions or {}
    local maxRolls = getMaxRolls()
    -- Loop on tables to limit rolls to the server sandbox setting.
    loopOnTable(SuburbsDistributions, maxRolls)
    loopOnTable(Distributions, maxRolls)
    loopOnTable(ProceduralDistributions.list, maxRolls)
    loopOnTable(VehicleDistributions, maxRolls)
end

Events.OnPreDistributionMerge.Add(modifyAllLootRolls)
