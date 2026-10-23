-- Zones Refugio Z outpost loot profiles
--
-- These are the vanilla Build 42 defaults used when an administrator applies
-- a category template.  minLevel controls when each entry becomes eligible.
return {
    ["agriculture_default"] = {
        id = "agriculture_default",
        items = {
            -- Level 1: basic seeds and soil care.
            { itemId = "Base.CabbageBagSeed2", chance = 75, minAmount = 1, maxAmount = 1, minLevel = 1 },
            { itemId = "Base.CarrotBagSeed2", chance = 70, minAmount = 1, maxAmount = 1, minLevel = 1 },
            { itemId = "Base.CornBagSeed", chance = 60, minAmount = 1, maxAmount = 1, minLevel = 1 },
            -- Levels 2-5: broader crops, supplies and farming tools.
            { itemId = "Base.PotatoBagSeed2", chance = 55, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.TomatoBagSeed2", chance = 50, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.Fertilizer", chance = 45, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.BroccoliBagSeed2", chance = 35, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.CompostBag", chance = 30, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.GardenHoe", chance = 20, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.GardenFork", chance = 15, minAmount = 1, maxAmount = 1, minLevel = 5 },
            { itemId = "Base.HandShovel", chance = 15, minAmount = 1, maxAmount = 1, minLevel = 5 },
        },
    },
    ["ammo_default"] = {
        id = "ammo_default",
        items = {
            -- Level 1: common civilian ammunition.
            { itemId = "Base.Bullets9mmBox", chance = 75, minAmount = 1, maxAmount = 1, minLevel = 1 },
            { itemId = "Base.Bullets38Box", chance = 70, minAmount = 1, maxAmount = 1, minLevel = 1 },
            { itemId = "Base.ShotgunShellsBox", chance = 65, minAmount = 1, maxAmount = 1, minLevel = 1 },
            -- Levels 2-5: handgun, rifle and specialist ammunition.
            { itemId = "Base.Bullets45Box", chance = 55, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.Bullets357Box", chance = 45, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.308Bullets", chance = 35, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.556Bullets", chance = 28, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.Bullets9mm", chance = 25, minAmount = 6, maxAmount = 12, minLevel = 4 },
            { itemId = "Base.Bullets38", chance = 20, minAmount = 6, maxAmount = 12, minLevel = 5 },
        },
    },
    ["fishing_default"] = {
        id = "fishing_default",
        items = {
            -- Level 1: basic consumables for fishing.
            { itemId = "Base.FishingHook", chance = 75, minAmount = 1, maxAmount = 2, minLevel = 1 },
            { itemId = "Base.FishingLine", chance = 70, minAmount = 1, maxAmount = 1, minLevel = 1 },
            { itemId = "Base.Worm", chance = 65, minAmount = 1, maxAmount = 3, minLevel = 1 },
            -- Levels 2-5: rods, bait and advanced equipment.
            { itemId = "Base.BaitFish", chance = 50, minAmount = 1, maxAmount = 2, minLevel = 2 },
            { itemId = "Base.FishingRod", chance = 40, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.FishingHookBox", chance = 35, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.PremiumFishingLine", chance = 30, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.Tarp", chance = 25, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.FishingNet", chance = 15, minAmount = 1, maxAmount = 1, minLevel = 5 },
            { itemId = "Base.Tacklebox", chance = 12, minAmount = 1, maxAmount = 1, minLevel = 5 },
        },
    },
    ["food_default"] = {
        id = "food_default",
        items = {
            -- Level 1: durable basic food.
            { itemId = "Base.CannedCarrots", chance = 75, minAmount = 1, maxAmount = 2, minLevel = 1 },
            { itemId = "Base.CannedCorn", chance = 70, minAmount = 1, maxAmount = 2, minLevel = 1 },
            -- Levels 2-5: variety, cooking ingredients and rare rations.
            { itemId = "Base.CannedChili", chance = 60, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.CannedSardines", chance = 55, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.CannedMushroomSoup", chance = 45, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.Coffee2", chance = 35, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.Sugar", chance = 35, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.CannedBolognese", chance = 28, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.OilVegetable", chance = 25, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.BeefJerky", chance = 18, minAmount = 1, maxAmount = 1, minLevel = 5 },
        },
    },
    ["fuel_default"] = {
        id = "fuel_default",
        items = {
            -- Level 1: fuel and simple vehicle maintenance.
            { itemId = "Base.PetrolCan", chance = 75, minAmount = 1, maxAmount = 1, minLevel = 1 },
            { itemId = "Base.TirePump", chance = 55, minAmount = 1, maxAmount = 1, minLevel = 1 },
            -- Levels 2-5: parts, power and charging equipment.
            { itemId = "Base.Battery", chance = 50, minAmount = 1, maxAmount = 2, minLevel = 2 },
            { itemId = "Base.EngineParts", chance = 45, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.CarBattery1", chance = 30, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.CarBattery2", chance = 25, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.CarBattery3", chance = 18, minAmount = 1, maxAmount = 1, minLevel = 5 },
            { itemId = "Base.CarBatteryCharger", chance = 15, minAmount = 1, maxAmount = 1, minLevel = 5 },
        },
    },
    ["materials_default"] = {
        id = "materials_default",
        items = {
            -- Level 1: building essentials.
            { itemId = "Base.NailsBox", chance = 75, minAmount = 1, maxAmount = 1, minLevel = 1 },
            { itemId = "Base.Plank", chance = 70, minAmount = 1, maxAmount = 2, minLevel = 1 },
            -- Levels 2-5: repair, metalwork and bulk supplies.
            { itemId = "Base.DuctTape", chance = 55, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.SheetMetal", chance = 50, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.Twine", chance = 45, minAmount = 1, maxAmount = 2, minLevel = 2 },
            { itemId = "Base.ElectricWire", chance = 40, minAmount = 1, maxAmount = 2, minLevel = 3 },
            { itemId = "Base.MetalPipe", chance = 35, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.Woodglue", chance = 30, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.WireStack", chance = 25, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.NailsCarton", chance = 15, minAmount = 1, maxAmount = 1, minLevel = 5 },
        },
    },
    ["medical_default"] = {
        id = "medical_default",
        items = {
            -- Level 1: immediate first aid.
            { itemId = "Base.Bandage", chance = 80, minAmount = 1, maxAmount = 2, minLevel = 1 },
            { itemId = "Base.AlcoholWipes", chance = 70, minAmount = 1, maxAmount = 2, minLevel = 1 },
            -- Levels 2-5: treatment and advanced supplies.
            { itemId = "Base.Disinfectant", chance = 55, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.Tweezers", chance = 50, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.Pills", chance = 40, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.PillsBeta", chance = 35, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.SutureNeedle", chance = 30, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.FirstAidKit", chance = 22, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.Antibiotics", chance = 15, minAmount = 1, maxAmount = 1, minLevel = 5 },
            { itemId = "Base.AlcoholBandage", chance = 15, minAmount = 1, maxAmount = 1, minLevel = 5 },
        },
    },
    ["tools_default"] = {
        id = "tools_default",
        items = {
            -- Level 1: common hand tools.
            { itemId = "Base.Hammer", chance = 75, minAmount = 1, maxAmount = 1, minLevel = 1 },
            { itemId = "Base.Screwdriver", chance = 70, minAmount = 1, maxAmount = 1, minLevel = 1 },
            { itemId = "Base.Wrench", chance = 65, minAmount = 1, maxAmount = 1, minLevel = 1 },
            -- Levels 2-5: repair, cutting and demolition tools.
            { itemId = "Base.Crowbar", chance = 55, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.Saw", chance = 50, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.DuctTape", chance = 45, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.PipeWrench", chance = 35, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.Woodglue", chance = 30, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.Axe", chance = 25, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.HandAxe", chance = 20, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.Sledgehammer", chance = 10, minAmount = 1, maxAmount = 1, minLevel = 5 },
            { itemId = "Base.Sledgehammer2", chance = 8, minAmount = 1, maxAmount = 1, minLevel = 5 },
        },
    },
    ["workshop_default"] = {
        id = "workshop_default",
        items = {
            -- Level 1: reusable scrap and basic metal stock.
            { itemId = "Base.ScrapMetal", chance = 75, minAmount = 1, maxAmount = 2, minLevel = 1 },
            { itemId = "Base.MetalBar", chance = 65, minAmount = 1, maxAmount = 1, minLevel = 1 },
            -- Levels 2-5: mechanical and welding supplies.
            { itemId = "Base.EngineParts", chance = 55, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.MetalPipe", chance = 45, minAmount = 1, maxAmount = 1, minLevel = 2 },
            { itemId = "Base.SmallSheetMetal", chance = 40, minAmount = 1, maxAmount = 2, minLevel = 3 },
            { itemId = "Base.BlowTorch", chance = 30, minAmount = 1, maxAmount = 1, minLevel = 3 },
            { itemId = "Base.WeldingRods", chance = 28, minAmount = 1, maxAmount = 2, minLevel = 3 },
            { itemId = "Base.WeldingMask", chance = 20, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.PropaneTank", chance = 18, minAmount = 1, maxAmount = 1, minLevel = 4 },
            { itemId = "Base.Propane_Refill", chance = 12, minAmount = 1, maxAmount = 1, minLevel = 5 },
            { itemId = "Base.MetalDrum", chance = 10, minAmount = 1, maxAmount = 1, minLevel = 5 },
        },
    },
}
