REFZ04 = REFZ04 or {}

REFZ04.MODULE = "REFZ04"
REFZ04.PART_ID = "REFZ04Underglow"
REFZ04.ITEM_TYPE = "REFZ04.UnderglowKit"
REFZ04.REQUIRED_MECHANICS = 8
REFZ04.STATE_KEY = "REFZ04"
REFZ04.STATE_VERSION = 2
REFZ04.DEFAULT_COLOR = 6
REFZ04.GLOW_CACHE_MS = 250
REFZ04.GLOW_WASH_ALPHA = 0.55
REFZ04.GLOW_HALO_ALPHA = 1.00
REFZ04.GLOW_TUBE_ALPHA = 0.98
REFZ04.GLOW_FOOTPRINT_SCALE_X = 0.96
REFZ04.GLOW_FOOTPRINT_SCALE_Z = 0.96
REFZ04.GLOW_HALO_FOOTPRINT_SCALE = 1.00
REFZ04.GLOW_WASH_FOOTPRINT_SCALE = 1.04
-- B42 draws players before the neon layer, so the glow is masked out behind
-- each standing player. Lateral values are |dx - dy| tiles from the player's
-- feet; depth values are (player x+y) - (ground x+y), positive = behind.
-- Legs are narrower than the torso + arms, so the cut is narrow near the
-- ground and widens between HIP_LO and HIP_HI (depth units).
REFZ04.GLOW_OCCLUDER_LEGS_LATERAL_IN = 0.14
REFZ04.GLOW_OCCLUDER_LEGS_LATERAL_OUT = 0.28
REFZ04.GLOW_OCCLUDER_LATERAL_IN = 0.30
REFZ04.GLOW_OCCLUDER_LATERAL_OUT = 0.52
REFZ04.GLOW_OCCLUDER_HIP_LO = 1.50
REFZ04.GLOW_OCCLUDER_HIP_HI = 2.30
REFZ04.GLOW_OCCLUDER_FRONT_OUT = -0.30
REFZ04.GLOW_OCCLUDER_FRONT_IN = -0.08
REFZ04.GLOW_OCCLUDER_BACK_IN = 3.40
REFZ04.GLOW_OCCLUDER_BACK_OUT = 4.20
REFZ04.GLOW_OCCLUDER_MIN_CELL = 0.14
-- Colored IsoLightSources placed around active neon vehicles (client-side).
-- Each light sits at least RADIUS tiles from the vehicle centre so it does
-- not tint the car body; MARGIN is the minimum gap beyond the body edge.
REFZ04.NATIVE_LIGHT_RADIUS = 3
REFZ04.NATIVE_LIGHT_INTENSITY = 0.85
REFZ04.NATIVE_LIGHT_MARGIN = 0.5
-- Vehicles longer than this (tiles) get side lights near each axle.
REFZ04.NATIVE_LIGHT_SPLIT_LENGTH = 5.5
REFZ04.NATIVE_LIGHT_UPDATE_MS = 200
-- Only vehicles within this many tiles of a local player get lights.
REFZ04.NATIVE_LIGHT_MAX_DISTANCE = 35
-- Above this speed a vehicle's lights are moved at most every FAST_MOVE_MS,
-- because every move makes the game recalculate lighting.
REFZ04.NATIVE_LIGHT_FAST_KMH = 30
REFZ04.NATIVE_LIGHT_FAST_MOVE_MS = 600

REFZ04.Colors = {
    { key = "White",  r = 0.88, g = 0.94, b = 1.00, washR = 0.68, washG = 0.78, washB = 1.00, coreR = 1.00, coreG = 1.00, coreB = 1.00, washAlpha = 0.52, haloAlpha = 0.78, tubeAlpha = 0.95 },
    { key = "Red",    r = 1.00, g = 0.05, b = 0.02, washR = 1.00, washG = 0.03, washB = 0.01, coreR = 1.00, coreG = 0.50, coreB = 0.36, washAlpha = 0.72, haloAlpha = 0.92, tubeAlpha = 1.00 },
    { key = "Orange", r = 1.00, g = 0.28, b = 0.02, washR = 1.00, washG = 0.20, washB = 0.01, coreR = 1.00, coreG = 0.68, coreB = 0.32, washAlpha = 0.64, haloAlpha = 0.86, tubeAlpha = 1.00 },
    { key = "Yellow", r = 1.00, g = 0.76, b = 0.04, washR = 1.00, washG = 0.62, washB = 0.01, coreR = 1.00, coreG = 0.96, coreB = 0.54, washAlpha = 0.48, haloAlpha = 0.74, tubeAlpha = 0.96 },
    { key = "Green",  r = 0.04, g = 1.00, b = 0.12, washR = 0.02, washG = 0.90, washB = 0.08, coreR = 0.48, coreG = 1.00, coreB = 0.56, washAlpha = 0.60, haloAlpha = 0.84, tubeAlpha = 1.00 },
    { key = "Cyan",   r = 0.03, g = 0.82, b = 1.00, washR = 0.02, washG = 0.70, washB = 1.00, coreR = 0.50, coreG = 0.95, coreB = 1.00, washAlpha = 0.52, haloAlpha = 0.78, tubeAlpha = 0.98 },
    { key = "Blue",   r = 0.08, g = 0.38, b = 1.00, washR = 0.04, washG = 0.24, washB = 1.00, coreR = 0.42, coreG = 0.72, coreB = 1.00, washAlpha = 0.72, haloAlpha = 0.98, tubeAlpha = 1.00 },
    { key = "Purple", r = 0.66, g = 0.10, b = 1.00, washR = 0.52, washG = 0.04, washB = 1.00, coreR = 0.84, coreG = 0.50, coreB = 1.00, washAlpha = 0.70, haloAlpha = 0.96, tubeAlpha = 1.00 },
    { key = "Pink",   r = 1.00, g = 0.08, b = 0.48, washR = 1.00, washG = 0.04, washB = 0.36, coreR = 1.00, coreG = 0.52, coreB = 0.74, washAlpha = 0.62, haloAlpha = 0.90, tubeAlpha = 1.00 },
    -- New colors must be appended: the saved color is stored as an index.
    { key = "Lime",      r = 0.55, g = 1.00, b = 0.05, washR = 0.45, washG = 0.95, washB = 0.02, coreR = 0.80, coreG = 1.00, coreB = 0.50, washAlpha = 0.58, haloAlpha = 0.82, tubeAlpha = 1.00 },
    { key = "Turquoise", r = 0.05, g = 1.00, b = 0.62, washR = 0.02, washG = 0.92, washB = 0.55, coreR = 0.50, coreG = 1.00, coreB = 0.82, washAlpha = 0.56, haloAlpha = 0.80, tubeAlpha = 1.00 },
    { key = "Magenta",   r = 1.00, g = 0.04, b = 0.90, washR = 1.00, washG = 0.02, washB = 0.78, coreR = 1.00, coreG = 0.50, coreB = 0.95, washAlpha = 0.68, haloAlpha = 0.92, tubeAlpha = 1.00 },
    { key = "Rose",      r = 1.00, g = 0.45, b = 0.65, washR = 1.00, washG = 0.30, washB = 0.55, coreR = 1.00, coreG = 0.75, coreB = 0.85, washAlpha = 0.58, haloAlpha = 0.84, tubeAlpha = 1.00 },
    { key = "Indigo",    r = 0.28, g = 0.10, b = 1.00, washR = 0.20, washG = 0.05, washB = 1.00, coreR = 0.62, coreG = 0.52, coreB = 1.00, washAlpha = 0.72, haloAlpha = 0.96, tubeAlpha = 1.00 },
    { key = "Ice",       r = 0.60, g = 0.88, b = 1.00, washR = 0.45, washG = 0.75, washB = 1.00, coreR = 0.90, coreG = 0.98, coreB = 1.00, washAlpha = 0.50, haloAlpha = 0.76, tubeAlpha = 0.98 },
}

REFZ04.Create = REFZ04.Create or {}
REFZ04.Init = REFZ04.Init or {}
REFZ04.Install = REFZ04.Install or {}
REFZ04.Uninstall = REFZ04.Uninstall or {}
REFZ04.InstallTest = REFZ04.InstallTest or {}
REFZ04.UninstallTest = REFZ04.UninstallTest or {}

local allowlistCache = { raw = nil, values = {} }

local function sandboxSettings()
    return SandboxVars and SandboxVars.REFZ04 or nil
end

local function optionIsTrue(value)
    return value == true or tostring(value) == "true"
end

local function normalizedAccessLevel(value)
    local text = tostring(value or "")
    if text == "nil" then
        return ""
    end
    return string.lower(text)
end

function REFZ04.isWorldLootEnabled()
    local settings = sandboxSettings()
    return settings ~= nil and optionIsTrue(settings.EnableWorldLoot)
end

function REFZ04.isVehicleAllowlistEnabled()
    local settings = sandboxSettings()
    return settings ~= nil and optionIsTrue(settings.UseVehicleAllowlist)
end

function REFZ04.isNativeLightEnabled()
    local settings = sandboxSettings()
    -- Saves created before this option existed keep the light on.
    if settings == nil or settings.EnableNativeLight == nil then return true end
    return optionIsTrue(settings.EnableNativeLight)
end

function REFZ04.isUninstallPrevented()
    local settings = sandboxSettings()
    return settings ~= nil and optionIsTrue(settings.PreventUninstall)
end

local function allowedVehicleScripts()
    local settings = sandboxSettings()
    local raw = settings and tostring(settings.AllowedVehicleScripts or "") or ""

    if allowlistCache.raw == raw then
        return allowlistCache.values
    end

    local values = {}
    for scriptName in raw:gmatch("[^,%s;]+") do
        values[string.lower(scriptName)] = true
    end

    allowlistCache.raw = raw
    allowlistCache.values = values
    return values
end

function REFZ04.isVehicleScriptAllowed(script)
    if not script then return false end
    if not REFZ04.isVehicleAllowlistEnabled() then return true end

    local fullName = script:getFullName()
    return fullName ~= nil
        and allowedVehicleScripts()[string.lower(tostring(fullName))] == true
end

function REFZ04.isVehicleAllowed(vehicle)
    return vehicle ~= nil and REFZ04.isVehicleScriptAllowed(vehicle:getScript())
end

function REFZ04.isAdminCharacter(chr)
    if not chr then return false end

    if isClient() and isAdmin and isAdmin() then
        return true
    end

    if chr.getAccessLevel then
        return normalizedAccessLevel(chr:getAccessLevel()) == "admin"
    end

    if getAccessLevel then
        return normalizedAccessLevel(getAccessLevel()) == "admin"
    end

    return false
end

function REFZ04.shouldShowLootDisabledMessage(chr)
    return not REFZ04.isWorldLootEnabled() and not REFZ04.isAdminCharacter(chr)
end

function REFZ04.Create.Empty(vehicle, part)
    part:setInventoryItem(nil)
end

function REFZ04.Init.Underglow(vehicle, part)
    if isClient() or not vehicle or not part then return end

    local item = part:getInventoryItem()
    local state = REFZ04.readState(part)

    -- BaseVehicle:createPhysics() calls every part's init callback after loading
    -- the saved item and modData. Preserve a legitimately installed kit here.
    if item
            and item:getFullType() == REFZ04.ITEM_TYPE
            and type(state) == "table" then
        REFZ04.migrateInstalledKit(vehicle, part)
        return
    end

    -- VehiclePart:repair() creates every missing itemType and then calls init.
    -- A repair-created kit has no installation state, so remove only that item.
    if item then
        part:setInventoryItem(nil)
        vehicle:transmitPartItem(part)
    end

    if state ~= nil then
        part:getModData()[REFZ04.STATE_KEY] = nil
        vehicle:transmitPartModData(part)
    end
end

function REFZ04.Install.complete(vehicle, part)
    local state = REFZ04.ensureState(part)
    state.enabled = false
    vehicle:transmitPartModData(part)
end

function REFZ04.InstallTest.CanInstall(vehicle, part, chr)
    if not vehicle or not part or not chr then return false end
    if not REFZ04.isVehicleAllowed(vehicle) then return false end

    local mechanicsCheat = ISVehicleMechanics and ISVehicleMechanics.cheat == true
    local isAdmin = REFZ04.isAdminCharacter(chr)
    if not mechanicsCheat and not isAdmin
        and chr:getPerkLevel(Perks.Mechanics) < REFZ04.REQUIRED_MECHANICS then
        return false
    end

    return Vehicles
        and Vehicles.InstallTest
        and Vehicles.InstallTest.Default
        and Vehicles.InstallTest.Default(vehicle, part, chr)
        or false
end

function REFZ04.UninstallTest.CanUninstall(vehicle, part, chr)
    if not vehicle or not part or not chr then return false end

    if REFZ04.isUninstallPrevented() then
        local mechanicsCheat = ISVehicleMechanics and ISVehicleMechanics.cheat == true
        if not mechanicsCheat and not REFZ04.isAdminCharacter(chr) then
            return false
        end
    end

    return Vehicles
        and Vehicles.UninstallTest
        and Vehicles.UninstallTest.Default
        and Vehicles.UninstallTest.Default(vehicle, part, chr)
        or false
end

function REFZ04.Uninstall.complete(vehicle, part, item)
    part:getModData()[REFZ04.STATE_KEY] = nil
    vehicle:transmitPartModData(part)
end

function REFZ04.getInstalledPart(vehicle)
    if not vehicle then return nil end

    local part = vehicle:getPartById(REFZ04.PART_ID)
    if not part then return nil end

    local item = part:getInventoryItem()
    if not item or item:getFullType() ~= REFZ04.ITEM_TYPE then return nil end

    return part
end

function REFZ04.readState(part)
    if not part then return nil end
    return part:getModData()[REFZ04.STATE_KEY]
end

function REFZ04.normalizedColorIndex(value)
    local index = math.floor(tonumber(value) or REFZ04.DEFAULT_COLOR)
    if index < 1 or index > #REFZ04.Colors then
        return REFZ04.DEFAULT_COLOR
    end
    return index
end

function REFZ04.ensureState(part)
    local modData = part:getModData()
    local state = modData[REFZ04.STATE_KEY]

    if type(state) ~= "table" then
        state = {}
        modData[REFZ04.STATE_KEY] = state
    end

    state.version = REFZ04.STATE_VERSION
    state.enabled = state.enabled == true
    state.color = REFZ04.normalizedColorIndex(state.color)
    return state
end

function REFZ04.migrateInstalledKit(vehicle, part)
    if not vehicle or not part then return REFZ04.ensureState(part) end

    local previous = REFZ04.readState(part)
    local previousVersion = previous
        and (tonumber(previous.version) or 1)
        or REFZ04.STATE_VERSION
    local state = REFZ04.ensureState(part)

    if previousVersion < 2 and not isClient() then
        local item = part:getInventoryItem()
        if item and item:getConditionMax() >= 100 and item:getCondition() <= 10 then
            part:setCondition(math.min(100, item:getCondition() * 10))
            vehicle:transmitPartCondition(part)
        end
        vehicle:transmitPartModData(part)
    end

    return state
end
