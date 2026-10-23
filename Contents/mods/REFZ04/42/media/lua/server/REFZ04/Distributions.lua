require "REFZ04/Shared"
require "REFZ04/License"
require "Items/ProceduralDistributions"

local ITEM = "REFZ04.UnderglowKit"
local LIGHT = "REFZ04.NeonLightTube"
local MAGAZINE = "REFZ04.NeonInstallationMagazine"
local initialized = false

local function addToDistribution(name, itemType, weight)
    local distribution = ProceduralDistributions
        and ProceduralDistributions.list
        and ProceduralDistributions.list[name]

    if not distribution or not distribution.items then return end
    table.insert(distribution.items, itemType)
    table.insert(distribution.items, weight)
end

local function initializeLoot()
    if initialized then return end
    if not SandboxVars or not SandboxVars.REFZ04 then return end
    initialized = true

    if not REFZ04.License.isAuthorized() then
        return
    end

    if not REFZ04.isWorldLootEnabled() then
        return
    end

    addToDistribution("CrateMechanics", ITEM, 0.35)
    addToDistribution("GarageMechanics", ITEM, 0.45)
    addToDistribution("MechanicShelfMisc", ITEM, 0.35)
    addToDistribution("MechanicShelfTools", ITEM, 0.20)
    addToDistribution("StoreShelfMechanics", ITEM, 0.20)

    addToDistribution("CrateMechanics", LIGHT, 1.20)
    addToDistribution("GarageMechanics", LIGHT, 1.50)
    addToDistribution("MechanicShelfMisc", LIGHT, 1.20)
    addToDistribution("MechanicShelfTools", LIGHT, 0.80)
    addToDistribution("StoreShelfMechanics", LIGHT, 1.00)

    addToDistribution("GarageMechanics", MAGAZINE, 0.18)
    addToDistribution("MechanicShelfMisc", MAGAZINE, 0.20)
    addToDistribution("MagazineRackMixed", MAGAZINE, 0.10)
    addToDistribution("BookstoreBooks", MAGAZINE, 0.08)
end

Events.OnGameBoot.Add(initializeLoot)
