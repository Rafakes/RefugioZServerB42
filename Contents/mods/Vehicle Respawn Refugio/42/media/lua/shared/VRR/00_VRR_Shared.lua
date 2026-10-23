VRR = VRR or {}

local Shared = VRR

Shared.MOD_ID = "VRR"
Shared.PZ_MOD_ID = "VehicleRespawnRefugio"
Shared.STATE_KEY = "VRR_State"
Shared.MOD_VERSION = "0.3.1"
Shared.SPAWN_POLICY_ID = "source-scoped-v2"
Shared.VERSION = 1
Shared.REGION_SIZE = 100
Shared.LOG_OFF = 1
Shared.LOG_SUMMARY = 2
Shared.LOG_DEBUG = 3

Shared.COMMAND_REQUEST_SCAN = "requestScan"
Shared.COMMAND_SUBMIT_SCAN_RESULTS = "submitScanResults"
Shared.COMMAND_FORCE_RESPAWN_AREA = "forceRespawnArea"

Shared.DEFAULTS = {
    EnableRespawn = true,
    DisableVehicleStoryEvents = true,
    RespawnIntervalHours = 120,
    RegionRespawnIntervalHours = 96,
    ActivationRadius = 80,
    ScanRadius = 96,
    SpawnBatchSize = 4,
    MaxRegionSpawnsPerPass = 1,
    MaxGlobalSpawnsPerPass = 6,
    MaxRegionVehicleTarget = 6,
    MaxRegionBurntVehicleTarget = 4,
    MinPlayerDistance = 45,
    MinVehicleSpacing = 12,
    SafehouseProtection = true,
    AllowParkingSpawns = true,
    AllowRoadSpawns = false,
    PreferParkingSpawns = true,
    RandomizeCondition = true,
    ConditionMin = 35,
    ConditionMax = 95,
    RandomizeFuel = true,
    FuelMin = 0,
    FuelMax = 85,
    RandomizeBattery = true,
    BatteryMin = 25,
    BatteryMax = 100,
    EnableBurntRespawn = true,
    BurntSpawnChance = 65,
    SpawnBlacklist = "",
    AdminToolsEnabled = true,
    AdminForceRegionRadius = 80,
    AdminForceSpawnCount = 3,
    DebugLogs = false,
    DisableVanillaSpawns = true
}

Shared.BURNT_VEHICLES = {
    "Base.AmbulanceBurnt",
    "Base.CarNormalBurnt",
    "Base.LuxuryCarBurnt",
    "Base.ModernCar02Burnt",
    "Base.ModernCarBurnt",
    "Base.NormalCarBurntPolice",
    "Base.OffRoadBurnt",
    "Base.PickupBurnt",
    "Base.PickupSpecialBurnt",
    "Base.PickUpVanBurnt",
    "Base.PickUpVanLightsBurnt",
    "Base.RaceCarBurnt",
    "Base.SmallCar02Burnt",
    "Base.SmallCarBurnt",
    "Base.SportsCarBurnt",
    "Base.SUVBurnt",
    "Base.TaxiBurnt",
    "Base.VanBurnt",
    "Base.VanRadioBurnt",
    "Base.VanSeatsBurnt"
}

-- Complete Project Zomboid B42.19 VehicleScript manifest.
-- Automatic world/respawn policy uses exact script identity; mods that use the
-- Base module remain allowed unless they reuse one of these vanilla scripts.
Shared.VANILLA_VEHICLES = {
    ["Base.AmbulanceBurnt"] = true,
    ["Base.CarLightsBulletinSheriff"] = true,
    ["Base.CarLightsKST"] = true,
    ["Base.CarLightsLouisvilleCounty"] = true,
    ["Base.CarLightsMuldraughPolice"] = true,
    ["Base.CarLightsPolice"] = true,
    ["Base.CarLightsRanger"] = true,
    ["Base.CarLightsSmashedFront"] = true,
    ["Base.CarLightsSmashedLeft"] = true,
    ["Base.CarLightsSmashedRear"] = true,
    ["Base.CarLightsSmashedRight"] = true,
    ["Base.CarLuxury"] = true,
    ["Base.CarLuxurySmashedFront"] = true,
    ["Base.CarLuxurySmashedLeft"] = true,
    ["Base.CarLuxurySmashedRear"] = true,
    ["Base.CarLuxurySmashedRight"] = true,
    ["Base.CarNormal"] = true,
    ["Base.CarNormalBurnt"] = true,
    ["Base.CarNormalSmashedFront"] = true,
    ["Base.CarNormalSmashedLeft"] = true,
    ["Base.CarNormalSmashedRear"] = true,
    ["Base.CarNormalSmashedRight"] = true,
    ["Base.CarSmall02SmashedFront"] = true,
    ["Base.CarSmall02SmashedLeft"] = true,
    ["Base.CarSmall02SmashedRear"] = true,
    ["Base.CarSmall02SmashedRight"] = true,
    ["Base.CarSmallSmashedFront"] = true,
    ["Base.CarSmallSmashedLeft"] = true,
    ["Base.CarSmallSmashedRear"] = true,
    ["Base.CarSmallSmashedRight"] = true,
    ["Base.CarStationWagon"] = true,
    ["Base.CarStationWagon2"] = true,
    ["Base.CarStationWagonSmashedFront"] = true,
    ["Base.CarStationWagonSmashedLeft"] = true,
    ["Base.CarStationWagonSmashedRear"] = true,
    ["Base.CarStationWagonSmashedRight"] = true,
    ["Base.CarTaxi"] = true,
    ["Base.CarTaxi2"] = true,
    ["Base.LuxuryCarBurnt"] = true,
    ["Base.ModernCar"] = true,
    ["Base.ModernCar_Martin"] = true,
    ["Base.ModernCar02"] = true,
    ["Base.ModernCar02Burnt"] = true,
    ["Base.ModernCar02SmashedFront"] = true,
    ["Base.ModernCar02SmashedLeft"] = true,
    ["Base.ModernCar02SmashedRear"] = true,
    ["Base.ModernCar02SmashedRight"] = true,
    ["Base.ModernCarBurnt"] = true,
    ["Base.ModernCarLightsCityLouisvillePD"] = true,
    ["Base.ModernCarLightsMeadeSheriff"] = true,
    ["Base.ModernCarLightsWestPoint"] = true,
    ["Base.ModernCarSmashedFront"] = true,
    ["Base.ModernCarSmashedLeft"] = true,
    ["Base.ModernCarSmashedRear"] = true,
    ["Base.ModernCarSmashedRight"] = true,
    ["Base.NormalCarBurntPolice"] = true,
    ["Base.OffRoad"] = true,
    ["Base.OffRoadBurnt"] = true,
    ["Base.OffRoadSmashedFront"] = true,
    ["Base.OffRoadSmashedLeft"] = true,
    ["Base.OffRoadSmashedRear"] = true,
    ["Base.OffRoadSmashedRight"] = true,
    ["Base.PickupBurnt"] = true,
    ["Base.PickupSpecialBurnt"] = true,
    ["Base.PickUpTruck"] = true,
    ["Base.PickUpTruck_Camo"] = true,
    ["Base.PickUpTruckJPLandscaping"] = true,
    ["Base.PickUpTruckLightsAirport"] = true,
    ["Base.PickUpTruckLightsAirportSecurity"] = true,
    ["Base.PickUpTruckLightsFire"] = true,
    ["Base.PickUpTruckLightsFossoil"] = true,
    ["Base.PickUpTruckLightsRanger"] = true,
    ["Base.PickUpTruckLightsSmashedFront"] = true,
    ["Base.PickUpTruckLightsSmashedLeft"] = true,
    ["Base.PickUpTruckLightsSmashedRear"] = true,
    ["Base.PickUpTruckLightsSmashedRight"] = true,
    ["Base.PickUpTruckMccoy"] = true,
    ["Base.PickUpTruckSmashedFront"] = true,
    ["Base.PickUpTruckSmashedLeft"] = true,
    ["Base.PickUpTruckSmashedRear"] = true,
    ["Base.PickUpTruckSmashedRight"] = true,
    ["Base.PickUpVan"] = true,
    ["Base.PickUpVan_Camo"] = true,
    ["Base.PickUpVanBrickingIt"] = true,
    ["Base.PickUpVanBuilder"] = true,
    ["Base.PickUpVanBurnt"] = true,
    ["Base.PickUpVanCallowayLandscaping"] = true,
    ["Base.PickUpVanHeltonMetalWorking"] = true,
    ["Base.PickUpVanKimbleKonstruction"] = true,
    ["Base.PickUpVanLightsBurnt"] = true,
    ["Base.PickUpVanLightsCarpenter"] = true,
    ["Base.PickUpVanLightsFire"] = true,
    ["Base.PickUpVanLightsFossoil"] = true,
    ["Base.PickUpVanLightsKentuckyLumber"] = true,
    ["Base.PickUpVanLightsLouisvilleCounty"] = true,
    ["Base.PickUpVanLightsPolice"] = true,
    ["Base.PickUpVanLightsRanger"] = true,
    ["Base.PickUpVanLightsSmashedFront"] = true,
    ["Base.PickUpVanLightsSmashedLeft"] = true,
    ["Base.PickUpVanLightsSmashedRear"] = true,
    ["Base.PickUpVanLightsSmashedRight"] = true,
    ["Base.PickUpVanLightsStatePolice"] = true,
    ["Base.PickUpVanMarchRidgeConstruction"] = true,
    ["Base.PickUpVanMccoy"] = true,
    ["Base.PickUpVanMetalworker"] = true,
    ["Base.PickUpVanSmashedFront"] = true,
    ["Base.PickUpVanSmashedLeft"] = true,
    ["Base.PickUpVanSmashedRear"] = true,
    ["Base.PickUpVanSmashedRight"] = true,
    ["Base.PickUpVanWeldingbyCamille"] = true,
    ["Base.PickUpVanYingsWood"] = true,
    ["Base.RaceCar12"] = true,
    ["Base.RaceCar34"] = true,
    ["Base.RaceCar58"] = true,
    ["Base.RaceCarBurnt"] = true,
    ["Base.SmallCar"] = true,
    ["Base.SmallCar02"] = true,
    ["Base.SmallCar02Burnt"] = true,
    ["Base.SmallCarBurnt"] = true,
    ["Base.SportsCar"] = true,
    ["Base.SportsCar_ez"] = true,
    ["Base.SportsCarBurnt"] = true,
    ["Base.StepVan"] = true,
    ["Base.StepVan_Blacksmith"] = true,
    ["Base.StepVan_Butchers"] = true,
    ["Base.StepVan_Cereal"] = true,
    ["Base.StepVan_Citr8"] = true,
    ["Base.StepVan_CompleteRepairShop"] = true,
    ["Base.StepVan_Florist"] = true,
    ["Base.StepVan_Genuine_Beer"] = true,
    ["Base.StepVan_Glass"] = true,
    ["Base.StepVan_Heralds"] = true,
    ["Base.StepVan_HuangsLaundry"] = true,
    ["Base.StepVan_Jorgensen"] = true,
    ["Base.StepVan_LouisvilleMotorShop"] = true,
    ["Base.StepVan_LouisvilleSWAT"] = true,
    ["Base.StepVan_MarineBites"] = true,
    ["Base.StepVan_Masonry"] = true,
    ["Base.StepVan_Mechanic"] = true,
    ["Base.StepVan_MobileLibrary"] = true,
    ["Base.StepVan_Plonkies"] = true,
    ["Base.StepVan_Propane"] = true,
    ["Base.StepVan_RandisPlants"] = true,
    ["Base.StepVan_Scarlet"] = true,
    ["Base.StepVan_SmartKut"] = true,
    ["Base.StepVan_SouthEasternHosp"] = true,
    ["Base.StepVan_SouthEasternPaint"] = true,
    ["Base.StepVan_USL"] = true,
    ["Base.StepVan_Zippee"] = true,
    ["Base.StepVanAirportCatering"] = true,
    ["Base.StepVanMail"] = true,
    ["Base.StepVanMailSmashedFront"] = true,
    ["Base.StepVanMailSmashedLeft"] = true,
    ["Base.StepVanMailSmashedRear"] = true,
    ["Base.StepVanMailSmashedRight"] = true,
    ["Base.StepVanSmashedFront"] = true,
    ["Base.StepVanSmashedLeft"] = true,
    ["Base.StepVanSmashedRear"] = true,
    ["Base.StepVanSmashedRight"] = true,
    ["Base.SUV"] = true,
    ["Base.SUVBurnt"] = true,
    ["Base.SUVSmashedFront"] = true,
    ["Base.SUVSmashedLeft"] = true,
    ["Base.SUVSmashedRear"] = true,
    ["Base.SUVSmashedRight"] = true,
    ["Base.TaxiBurnt"] = true,
    ["Base.Trailer"] = true,
    ["Base.Trailer_Horsebox"] = true,
    ["Base.Trailer_Livestock"] = true,
    ["Base.TrailerAdvert"] = true,
    ["Base.TrailerCover"] = true,
    ["Base.Van"] = true,
    ["Base.Van_Blacksmith"] = true,
    ["Base.Van_BugWipers"] = true,
    ["Base.Van_Charlemange_Beer"] = true,
    ["Base.Van_CraftSupplies"] = true,
    ["Base.Van_Glass"] = true,
    ["Base.Van_HeritageTailors"] = true,
    ["Base.Van_KnoxDisti"] = true,
    ["Base.Van_Leather"] = true,
    ["Base.Van_LectroMax"] = true,
    ["Base.Van_Locksmith"] = true,
    ["Base.Van_Masonry"] = true,
    ["Base.Van_MassGenFac"] = true,
    ["Base.Van_Perfick_Potato"] = true,
    ["Base.Van_Transit"] = true,
    ["Base.Van_VoltMojo"] = true,
    ["Base.VanAmbulance"] = true,
    ["Base.VanBeckmans"] = true,
    ["Base.VanBrewsterHarbin"] = true,
    ["Base.VanBuilder"] = true,
    ["Base.VanBurnt"] = true,
    ["Base.VanCarpenter"] = true,
    ["Base.VanCoastToCoast"] = true,
    ["Base.VanDeerValley"] = true,
    ["Base.VanFossoil"] = true,
    ["Base.VanGardener"] = true,
    ["Base.VanGardenGods"] = true,
    ["Base.VanGreenes"] = true,
    ["Base.VanJohnMcCoy"] = true,
    ["Base.VanJonesFabrication"] = true,
    ["Base.VanKerrHomes"] = true,
    ["Base.VanKnobCreekGas"] = true,
    ["Base.VanKnoxCom"] = true,
    ["Base.VanKorshunovs"] = true,
    ["Base.VanLouisvilleLandscaping"] = true,
    ["Base.VanMail"] = true,
    ["Base.VanMccoy"] = true,
    ["Base.VanMechanic"] = true,
    ["Base.VanMeltingPointMetal"] = true,
    ["Base.VanMetalheads"] = true,
    ["Base.VanMetalworker"] = true,
    ["Base.VanMicheles"] = true,
    ["Base.VanMobileMechanics"] = true,
    ["Base.VanMooreMechanics"] = true,
    ["Base.VanOldMill"] = true,
    ["Base.VanOvoFarm"] = true,
    ["Base.VanPennSHam"] = true,
    ["Base.VanPlattAuto"] = true,
    ["Base.VanPluggedInElectrics"] = true,
    ["Base.VanRadio"] = true,
    ["Base.VanRadio_3N"] = true,
    ["Base.VanRadioBurnt"] = true,
    ["Base.VanRiversideFabrication"] = true,
    ["Base.VanRosewoodworking"] = true,
    ["Base.VanSchwabSheetMetal"] = true,
    ["Base.VanSeats"] = true,
    ["Base.VanSeats_Creature"] = true,
    ["Base.VanSeats_LadyDelighter"] = true,
    ["Base.VanSeats_Mural"] = true,
    ["Base.VanSeats_Prison"] = true,
    ["Base.VanSeats_Space"] = true,
    ["Base.VanSeats_Trippy"] = true,
    ["Base.VanSeats_Valkyrie"] = true,
    ["Base.VanSeatsAirportShuttle"] = true,
    ["Base.VanSeatsBurnt"] = true,
    ["Base.VanSpiffo"] = true,
    ["Base.VanTreyBaines"] = true,
    ["Base.VanUncloggers"] = true,
    ["Base.VanUtility"] = true,
    ["Base.VanWPCarpentry"] = true,
}
Shared.VEHICLE_ZONE_ALLOWLIST = {
    parkingstall = true,
    trailerpark = true,
    garage = true,
    junkyard = true,
    nav = true,
    townzone = true
}

local function clampNumber(value, minValue, maxValue)
    if value < minValue then
        return minValue
    end
    if value > maxValue then
        return maxValue
    end
    return value
end

local function toBoolean(value, defaultValue)
    if value == nil then
        return defaultValue
    end
    if value == true or value == false then
        return value
    end
    if value == 1 or value == "1" or value == "true" then
        return true
    end
    if value == 0 or value == "0" or value == "false" then
        return false
    end
    return defaultValue
end

local function toInteger(value, defaultValue, minValue, maxValue)
    local numeric = tonumber(value)
    if numeric == nil then
        numeric = defaultValue
    end
    numeric = math.floor(numeric)
    return clampNumber(numeric, minValue, maxValue)
end

local function toLogMode(value, defaultValue)
    if type(value) == "string" then
        local normalized = string.lower(value)
        if normalized == "off" or normalized == "false" then
            return Shared.LOG_OFF
        end
        if normalized == "debug" or normalized == "verbose" then
            return Shared.LOG_DEBUG
        end
        return Shared.LOG_SUMMARY
    end

    return toInteger(value, defaultValue, Shared.LOG_OFF, Shared.LOG_DEBUG)
end

function Shared.parseCSV(value)
    local result = {}
    if type(value) ~= "string" or value == "" then
        return result
    end

    value = value:gsub('\\"', '"'):gsub("^%s+", ""):gsub("%s+$", "")
    if value == '""' or value == "''" then
        return result
    end
    if (#value >= 2) and ((string.sub(value, 1, 1) == '"' and string.sub(value, -1) == '"') or (string.sub(value, 1, 1) == "'" and string.sub(value, -1) == "'")) then
        value = string.sub(value, 2, -2)
    end

    for entry in string.gmatch(value, "([^,]+)") do
        local clean = entry:gsub("^%s+", ""):gsub("%s+$", "")
        clean = clean:gsub('"', ""):gsub("'", "")
        if clean ~= "" then
            result[#result + 1] = clean
        end
    end

    return result
end

function Shared.arrayToLookup(values)
    local result = {}
    for _, value in ipairs(values or {}) do
        result[tostring(value)] = true
    end
    return result
end

local function readSandboxBranch()
    if SandboxVars and SandboxVars.VRR then
        return SandboxVars.VRR
    end
    return nil
end

local function readSandboxOption(optionName)
    local branch = readSandboxBranch()
    if branch and branch[optionName] ~= nil then
        return branch[optionName]
    end

    if getSandboxOptions then
        local options = getSandboxOptions()
        if options and options.getOptionByName then
            local option = options:getOptionByName("VRR." .. optionName)
            if option then
                local ok, value = pcall(function()
                    return option:getValue()
                end)
                if ok then
                    return value
                end
            end
        end
    end

    return nil
end

function Shared.getOptions()
    local defaults = Shared.DEFAULTS
    local options = {}

    options.enableRespawn = toBoolean(readSandboxOption("EnableRespawn"), defaults.EnableRespawn)
    options.disableVehicleStoryEvents = toBoolean(readSandboxOption("DisableVehicleStoryEvents"), defaults.DisableVehicleStoryEvents)
    options.respawnIntervalHours = toInteger(readSandboxOption("RespawnIntervalHours"), defaults.RespawnIntervalHours, 1, 8760)
    options.regionRespawnIntervalHours = toInteger(readSandboxOption("RegionRespawnIntervalHours"), defaults.RegionRespawnIntervalHours, 1, 8760)
    options.activationRadius = toInteger(readSandboxOption("ActivationRadius"), defaults.ActivationRadius, 16, 256)
    options.scanRadius = toInteger(readSandboxOption("ScanRadius"), defaults.ScanRadius, 24, 256)
    options.spawnBatchSize = toInteger(readSandboxOption("SpawnBatchSize"), defaults.SpawnBatchSize, 1, 32)
    options.maxRegionSpawnsPerPass = toInteger(readSandboxOption("MaxRegionSpawnsPerPass"), defaults.MaxRegionSpawnsPerPass, 1, 16)
    options.maxGlobalSpawnsPerPass = toInteger(readSandboxOption("MaxGlobalSpawnsPerPass"), defaults.MaxGlobalSpawnsPerPass, 1, 64)
    options.maxRegionVehicleTarget = toInteger(readSandboxOption("MaxRegionVehicleTarget"), defaults.MaxRegionVehicleTarget, 0, 128)
    options.maxRegionBurntVehicleTarget = toInteger(readSandboxOption("MaxRegionBurntVehicleTarget"), defaults.MaxRegionBurntVehicleTarget, 0, 128)
    options.minPlayerDistance = toInteger(readSandboxOption("MinPlayerDistance"), defaults.MinPlayerDistance, 8, 256)
    options.minVehicleSpacing = toInteger(readSandboxOption("MinVehicleSpacing"), defaults.MinVehicleSpacing, 2, 32)
    options.safehouseProtection = toBoolean(readSandboxOption("SafehouseProtection"), defaults.SafehouseProtection)
    options.allowParkingSpawns = toBoolean(readSandboxOption("AllowParkingSpawns"), defaults.AllowParkingSpawns)
    options.allowRoadSpawns = toBoolean(readSandboxOption("AllowRoadSpawns"), defaults.AllowRoadSpawns)
    options.preferParkingSpawns = toBoolean(readSandboxOption("PreferParkingSpawns"), defaults.PreferParkingSpawns)
    options.randomizeCondition = toBoolean(readSandboxOption("RandomizeCondition"), defaults.RandomizeCondition)
    options.conditionMin = toInteger(readSandboxOption("ConditionMin"), defaults.ConditionMin, 1, 100)
    options.conditionMax = toInteger(readSandboxOption("ConditionMax"), defaults.ConditionMax, options.conditionMin, 100)
    options.randomizeFuel = toBoolean(readSandboxOption("RandomizeFuel"), defaults.RandomizeFuel)
    options.fuelMin = toInteger(readSandboxOption("FuelMin"), defaults.FuelMin, 0, 100)
    options.fuelMax = toInteger(readSandboxOption("FuelMax"), defaults.FuelMax, options.fuelMin, 100)
    options.randomizeBattery = toBoolean(readSandboxOption("RandomizeBattery"), defaults.RandomizeBattery)
    options.batteryMin = toInteger(readSandboxOption("BatteryMin"), defaults.BatteryMin, 0, 100)
    options.batteryMax = toInteger(readSandboxOption("BatteryMax"), defaults.BatteryMax, options.batteryMin, 100)
    options.enableBurntRespawn = toBoolean(readSandboxOption("EnableBurntRespawn"), defaults.EnableBurntRespawn)
    options.burntSpawnChance = toInteger(readSandboxOption("BurntSpawnChance"), defaults.BurntSpawnChance, 0, 100)
    options.spawnBlacklist = tostring(readSandboxOption("SpawnBlacklist") or defaults.SpawnBlacklist)
    options.spawnBlacklistList = Shared.parseCSV(options.spawnBlacklist)
    options.spawnBlacklistMap = Shared.arrayToLookup(options.spawnBlacklistList)
    options.adminToolsEnabled = toBoolean(readSandboxOption("AdminToolsEnabled"), defaults.AdminToolsEnabled)
    options.adminForceRegionRadius = toInteger(readSandboxOption("AdminForceRegionRadius"), defaults.AdminForceRegionRadius, 16, 256)
    options.adminForceSpawnCount = toInteger(readSandboxOption("AdminForceSpawnCount"), defaults.AdminForceSpawnCount, 1, 16)
    options.debugLogs = toBoolean(readSandboxOption("DebugLogs"), defaults.DebugLogs)
    options.disableVanillaSpawns = toBoolean(readSandboxOption("DisableVanillaSpawns"), defaults.DisableVanillaSpawns)
    options.logMode = options.debugLogs and Shared.LOG_DEBUG or Shared.LOG_SUMMARY

    return options
end

function Shared.getWorldAgeHours()
    local gameTime = GameTime and GameTime.getInstance and GameTime.getInstance()
    if not gameTime then
        return 0
    end
    return tonumber(gameTime:getWorldAgeHours()) or 0
end

function Shared.javaListToArray(list)
    local output = {}
    if not list or not list.size then
        return output
    end
    for index = 0, list:size() - 1 do
        output[#output + 1] = list:get(index)
    end
    return output
end

function Shared.regionKeyFromXY(x, y)
    local rx = math.floor((tonumber(x) or 0) / Shared.REGION_SIZE)
    local ry = math.floor((tonumber(y) or 0) / Shared.REGION_SIZE)
    return tostring(rx) .. ":" .. tostring(ry)
end

function Shared.chunkKey(wx, wy)
    return tostring(wx) .. ":" .. tostring(wy)
end

function Shared.isVehicleZoneAllowed(zoneType, options)
    local normalized = string.lower(tostring(zoneType or ""))
    if normalized == "" then
        return false
    end
    if normalized == "parkingstall" or normalized == "trailerpark" or normalized == "garage" or normalized == "junkyard" then
        return options.allowParkingSpawns == true
    end
    if normalized == "nav" or normalized == "townzone" then
        return options.allowRoadSpawns == true
    end
    return Shared.VEHICLE_ZONE_ALLOWLIST[normalized] == true
end

function Shared.isVanillaVehicle(scriptName)
    return scriptName ~= nil
       and Shared.VANILLA_VEHICLES[tostring(scriptName)] == true
end

function Shared.isVehicleScriptBlacklisted(scriptName, options)
    if not scriptName or not options then
        return false
    end
    return options.spawnBlacklistMap[tostring(scriptName)] == true
end

function Shared.getAutomaticVehicleBlockReason(scriptName, options)
    if not scriptName or not options then
        return "invalid"
    end
    if Shared.isVehicleScriptBlacklisted(scriptName, options) then
        return "blacklist"
    end
    -- Burnt vehicles are world decoration and remain eligible even though
    -- their scripts are vanilla. The explicit blacklist still has priority.
    if Shared.isBurntScript(scriptName) then
        return nil
    end
    if options.disableVanillaSpawns and Shared.isVanillaVehicle(scriptName) then
        return "vanilla_disabled"
    end
    return nil
end

function Shared.isAutomaticVehicleScriptAllowed(scriptName, options)
    return Shared.getAutomaticVehicleBlockReason(scriptName, options) == nil
end

function Shared.isTrailerScript(scriptName)
    local normalized = string.lower(tostring(scriptName or ""))
    return string.find(normalized, "trailer", 1, true) ~= nil
end

function Shared.isBurntScript(scriptName)
    local normalized = string.lower(tostring(scriptName or ""))
    return string.find(normalized, "burnt", 1, true) ~= nil
        or string.find(normalized, "burned", 1, true) ~= nil
end

function Shared.vehicleScriptExists(scriptName)
    if not scriptName or tostring(scriptName) == "" or not getScriptManager then
        return false
    end
    local manager = getScriptManager()
    if not manager or not manager.getVehicle then
        return false
    end
    local ok, vehicleScript = pcall(function()
        return manager:getVehicle(tostring(scriptName))
    end)
    return ok and vehicleScript ~= nil
end

local function getInstalledPoolCacheKey(options)
    return tostring(options and options.disableVanillaSpawns == true)
        .. "|" .. table.concat(options and options.spawnBlacklistList or {}, ",")
end

function Shared.clearInstalledVehiclePoolCache()
    Shared._installedVehiclePoolCache = nil
end

function Shared.getInstalledVehiclePools(options)
    local cacheKey = getInstalledPoolCacheKey(options)
    local cache = Shared._installedVehiclePoolCache
    if cache and cache.key == cacheKey then
        return cache.normal, cache.burnt
    end

    local normal = {}
    local burnt = {}
    local seenNormal = {}
    local seenBurnt = {}
    local manager = getScriptManager and getScriptManager() or nil
    local scripts = manager and manager.getAllVehicleScripts and manager:getAllVehicleScripts() or nil
    if scripts and scripts.size then
        for index = 0, scripts:size() - 1 do
            local vehicleScript = scripts:get(index)
            local scriptName = vehicleScript and vehicleScript:getFullName() or nil
            if scriptName and Shared.isAutomaticVehicleScriptAllowed(scriptName, options) then
                scriptName = tostring(scriptName)
                if Shared.isBurntScript(scriptName) then
                    if not seenBurnt[scriptName] then
                        seenBurnt[scriptName] = true
                        burnt[#burnt + 1] = scriptName
                    end
                elseif not Shared.isTrailerScript(scriptName) and not seenNormal[scriptName] then
                    seenNormal[scriptName] = true
                    normal[#normal + 1] = scriptName
                end
            end
        end
    end

    -- Defensive fallback for environments that expose individual scripts but
    -- not getAllVehicleScripts(). Every entry is verified by the caller before
    -- the server creates it.
    if #burnt == 0 then
        for _, scriptName in ipairs(Shared.BURNT_VEHICLES) do
            if Shared.vehicleScriptExists(scriptName)
            and Shared.isAutomaticVehicleScriptAllowed(scriptName, options)
            then
                burnt[#burnt + 1] = scriptName
            end
        end
    end

    table.sort(normal)
    table.sort(burnt)
    Shared._installedVehiclePoolCache = {
        key = cacheKey,
        normal = normal,
        burnt = burnt
    }
    return normal, burnt
end

function Shared.getSpawnPoolForZone(zoneType, options)
    local finalPool = {}
    local seen = {}
    local zoneKey = string.lower(tostring(zoneType or ""))
    local dist = nil

    if VehicleZoneDistribution then
        dist = VehicleZoneDistribution[zoneType] or VehicleZoneDistribution[zoneKey]
    end

    if dist and dist.vehicles then
        for scriptName, _ in pairs(dist.vehicles) do
            scriptName = tostring(scriptName)
            if not seen[scriptName]
            and not Shared.isBurntScript(scriptName)
            and Shared.vehicleScriptExists(scriptName)
            and Shared.isAutomaticVehicleScriptAllowed(scriptName, options)
            then
                finalPool[#finalPool + 1] = scriptName
                seen[scriptName] = true
            end
        end
    end

    -- Many vehicle packs do not register every variant in
    -- VehicleZoneDistribution. All installed, allowed normal cars therefore
    -- remain eligible for VRR respawn, regardless of their module name.
    local installedNormal = Shared.getInstalledVehiclePools(options)
    for _, scriptName in ipairs(installedNormal) do
        if not seen[scriptName] then
            finalPool[#finalPool + 1] = scriptName
            seen[scriptName] = true
        end
    end

    return finalPool
end

function Shared.getBurntSpawnPool(options)
    local _, burnt = Shared.getInstalledVehiclePools(options)
    return burnt
end

function Shared.getAccessLevelName(playerObj)
    if not playerObj or not playerObj.getAccessLevel then
        return "none"
    end
    local level = string.lower(playerObj:getAccessLevel() or "none")
    if level == "" then
        level = "none"
    end
    return level
end

function Shared.isAdminPlayer(playerObj)
    local level = Shared.getAccessLevelName(playerObj)
    return level == "admin" or level == "moderator" or level == "gm" or level == "overseer"
end
