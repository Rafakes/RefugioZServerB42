local ZRZ = ZonesRefugioZ
if ZRZ._outpostLootDefaultsLoaded then return ZRZ.BUNDLED_OUTPOST_LOOT_TEMPLATES or {} end
ZRZ._outpostLootDefaultsLoaded = true

-- Built-in vanilla Build 42 category templates.  They are deliberately kept
-- in the mod media instead of the writable Lua directory, so a saved local
-- outpost profile can never make the defaults disappear after a reload.
local rowsByType = {
    agriculture = {
        { "Base.CabbageBagSeed2", 75, 1, 1, 1 }, { "Base.CarrotBagSeed2", 70, 1, 1, 1 }, { "Base.CornBagSeed", 60, 1, 1, 1 },
        { "Base.PotatoBagSeed2", 55, 1, 1, 2 }, { "Base.TomatoBagSeed2", 50, 1, 1, 2 }, { "Base.Fertilizer", 45, 1, 1, 3 },
        { "Base.BroccoliBagSeed2", 35, 1, 1, 3 }, { "Base.CompostBag", 30, 1, 1, 4 }, { "Base.GardenHoe", 20, 1, 1, 4 },
        { "Base.GardenFork", 15, 1, 1, 5 }, { "Base.HandShovel", 15, 1, 1, 5 },
    },
    ammo = {
        { "Base.Bullets9mmBox", 75, 1, 1, 1 }, { "Base.Bullets38Box", 70, 1, 1, 1 }, { "Base.ShotgunShellsBox", 65, 1, 1, 1 },
        { "Base.Bullets45Box", 55, 1, 1, 2 }, { "Base.Bullets357Box", 45, 1, 1, 3 }, { "Base.308Bullets", 35, 1, 1, 3 },
        { "Base.556Bullets", 28, 1, 1, 4 }, { "Base.Bullets9mm", 25, 6, 12, 4 }, { "Base.Bullets38", 20, 6, 12, 5 },
    },
    fishing = {
        { "Base.FishingHook", 75, 1, 2, 1 }, { "Base.FishingLine", 70, 1, 1, 1 }, { "Base.Worm", 65, 1, 3, 1 },
        { "Base.BaitFish", 50, 1, 2, 2 }, { "Base.FishingRod", 40, 1, 1, 2 }, { "Base.FishingHookBox", 35, 1, 1, 3 },
        { "Base.PremiumFishingLine", 30, 1, 1, 4 }, { "Base.Tarp", 25, 1, 1, 4 }, { "Base.FishingNet", 15, 1, 1, 5 },
        { "Base.Tacklebox", 12, 1, 1, 5 },
    },
    food = {
        { "Base.CannedCarrots", 75, 1, 2, 1 }, { "Base.CannedCorn", 70, 1, 2, 1 }, { "Base.CannedChili", 60, 1, 1, 2 },
        { "Base.CannedSardines", 55, 1, 1, 2 }, { "Base.CannedMushroomSoup", 45, 1, 1, 3 }, { "Base.Coffee2", 35, 1, 1, 3 },
        { "Base.Sugar", 35, 1, 1, 3 }, { "Base.CannedBolognese", 28, 1, 1, 4 }, { "Base.OilVegetable", 25, 1, 1, 4 },
        { "Base.BeefJerky", 18, 1, 1, 5 },
    },
    fuel = {
        { "Base.PetrolCan", 75, 1, 1, 1 }, { "Base.TirePump", 55, 1, 1, 1 }, { "Base.Battery", 50, 1, 2, 2 },
        { "Base.EngineParts", 45, 1, 1, 3 }, { "Base.CarBattery1", 30, 1, 1, 3 }, { "Base.CarBattery2", 25, 1, 1, 4 },
        { "Base.CarBattery3", 18, 1, 1, 5 }, { "Base.CarBatteryCharger", 15, 1, 1, 5 },
    },
    materials = {
        { "Base.NailsBox", 75, 1, 1, 1 }, { "Base.Plank", 70, 1, 2, 1 }, { "Base.DuctTape", 55, 1, 1, 2 },
        { "Base.SheetMetal", 50, 1, 1, 2 }, { "Base.Twine", 45, 1, 2, 2 }, { "Base.ElectricWire", 40, 1, 2, 3 },
        { "Base.MetalPipe", 35, 1, 1, 3 }, { "Base.Woodglue", 30, 1, 1, 3 }, { "Base.WireStack", 25, 1, 1, 4 },
        { "Base.NailsCarton", 15, 1, 1, 5 },
    },
    medical = {
        { "Base.Bandage", 80, 1, 2, 1 }, { "Base.AlcoholWipes", 70, 1, 2, 1 }, { "Base.Disinfectant", 55, 1, 1, 2 },
        { "Base.Tweezers", 50, 1, 1, 2 }, { "Base.Pills", 40, 1, 1, 3 }, { "Base.PillsBeta", 35, 1, 1, 3 },
        { "Base.SutureNeedle", 30, 1, 1, 4 }, { "Base.FirstAidKit", 22, 1, 1, 4 }, { "Base.Antibiotics", 15, 1, 1, 5 },
        { "Base.AlcoholBandage", 15, 1, 1, 5 },
    },
    tools = {
        { "Base.Hammer", 75, 1, 1, 1 }, { "Base.Screwdriver", 70, 1, 1, 1 }, { "Base.Wrench", 65, 1, 1, 1 },
        { "Base.Crowbar", 55, 1, 1, 2 }, { "Base.Saw", 50, 1, 1, 2 }, { "Base.DuctTape", 45, 1, 1, 2 },
        { "Base.PipeWrench", 35, 1, 1, 3 }, { "Base.Woodglue", 30, 1, 1, 3 }, { "Base.Axe", 25, 1, 1, 4 },
        { "Base.HandAxe", 20, 1, 1, 4 }, { "Base.Sledgehammer", 10, 1, 1, 5 }, { "Base.Sledgehammer2", 8, 1, 1, 5 },
    },
    workshop = {
        { "Base.ScrapMetal", 75, 1, 2, 1 }, { "Base.MetalBar", 65, 1, 1, 1 }, { "Base.EngineParts", 55, 1, 1, 2 },
        { "Base.MetalPipe", 45, 1, 1, 2 }, { "Base.SmallSheetMetal", 40, 1, 2, 3 }, { "Base.BlowTorch", 30, 1, 1, 3 },
        { "Base.WeldingRods", 28, 1, 2, 3 }, { "Base.WeldingMask", 20, 1, 1, 4 }, { "Base.PropaneTank", 18, 1, 1, 4 },
        { "Base.Propane_Refill", 12, 1, 1, 5 }, { "Base.MetalDrum", 10, 1, 1, 5 },
    },
}

local templates = {}
for typeId, rows in pairs(rowsByType) do
    local profile = { id = typeId .. "_default", displayName = typeId, items = {} }
    for _, row in ipairs(rows) do
        profile.items[#profile.items + 1] = {
            itemId = row[1], chance = row[2], minAmount = row[3], maxAmount = row[4], minLevel = row[5],
            enabled = true, extraPerLevel = 0,
        }
    end
    templates[profile.id] = profile
end

ZRZ.BUNDLED_OUTPOST_LOOT_TEMPLATES = templates
return templates
