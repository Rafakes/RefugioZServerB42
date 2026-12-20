-- Zones Refugio Z - shared model and pure helpers.
-- This file never mutates authoritative world state.

ZonesRefugioZ = ZonesRefugioZ or {}
local ZRZ = ZonesRefugioZ
if ZRZ._sharedLoaded then return end
ZRZ._sharedLoaded=true

ZRZ.VERSION = "1.0.0-rc39"
ZRZ.SCHEMA_VERSION = 2
ZRZ.MODULE = "ZonesRefugioZ"
ZRZ.STORE_KEY = "ZonesRefugioZ_State"
ZRZ.ZOMBIE_RUNTIME_STATE_KEY = "ZonesRefugioZ_ZombieRuntime"
ZRZ.LOOT_RUNTIME_STATE_KEY = "ZonesRefugioZ_LootRuntime"
ZRZ.CHUNK_SIZE = 8

ZRZ.LOG_OFF = 1
ZRZ.LOG_SUMMARY = 2
ZRZ.LOG_DEBUG = 3
-- B42's getFileWriter only allows writing files whose extension is in the
-- engine's ALLOWED_FILE_EXTENSIONS set (ini/cfg/txt/log) -- .lua is rejected
-- (returns a null writer, silently no-op'ing every save). These files are
-- plain Lua source ("return {...}") read back with ZRZ.parseSerializedTable
-- (see ZRZ_Shared.lua) regardless of extension, so .ini is safe and restores
-- the ability to actually persist.
ZRZ.EDITABLE_PRESETS_FILE = "ZonesRefugioZ_presets.ini"
ZRZ.EDITABLE_TEMPLATES_FILE = "ZonesRefugioZ_templates.ini"
ZRZ.EDITABLE_ZONES_FILE = "ZonesRefugioZ_zones.ini"

ZRZ.GROUPS = { "access", "loot", "zombies", "protection", "pvp", "presentation", "radiation", "hunting" }

-- Hunting zones: wild species the server may spawn, as vanilla animal types
-- (adult female and male) and the breeds each one can roll.
ZRZ.HUNTING_SPECIES = {
    { id = "deer", types = { "doe", "buck" }, breeds = { "whitetailed" } },
    { id = "rabbit", types = { "rabdoe", "rabbuck" }, breeds = { "swamp", "appalachian", "cottontail" } },
    { id = "raccoon", types = { "raccoonsow", "raccoonboar" }, breeds = { "grey" } },
}

-- Foraging categories that the hunting bonus raises.
ZRZ.HUNTING_FORAGE_CATEGORIES = { Animals = true, DeadAnimals = true, FishBait = true }

-- Worn items that shield from radiation. Masks only with a filter in.
ZRZ.RADIATION_MASKS = { ["Base.Hat_GasMask"] = true, ["Base.Hat_NBCmask"] = true }
ZRZ.RADIATION_SUITS = { ["Base.HazmatSuit"] = true }
ZRZ.GROUP_MODES = { inherit = true, override = true, disabled = true }
ZRZ.PRESETS = { "neutral", "visual_refuge", "visual_danger" }

ZRZ.DANGER = {
    low = { r = 0.20, g = 0.78, b = 0.30, a = 0.18 },
    medium = { r = 0.92, g = 0.72, b = 0.10, a = 0.18 },
    high = { r = 0.88, g = 0.20, b = 0.16, a = 0.18 },
    extreme = { r = 0.55, g = 0.15, b = 0.72, a = 0.20 },
    commercial = { r = 0.05, g = 0.42, b = 0.95, a = 0.18 },
    safe = { r = 0.86, g = 0.92, b = 0.98, a = 0.16 },
    camping = { r = 1.00, g = 0.52, b = 0.08, a = 0.18 },
    fishing = { r = 0.10, g = 0.85, b = 0.85, a = 0.18 },
    hunting = { r = 0.72, g = 0.46, b = 0.22, a = 0.20 },
    bar = { r = 0.98, g = 0.32, b = 0.66, a = 0.18 },
    radiation = { r = 0.68, g = 0.95, b = 0.10, a = 0.20 },
    event = { r = 1.00, g = 0.80, b = 0.27, a = 0.20 },
}

-- Order shown in the danger dropdowns (each needs a banner_<id>.png and translations).
ZRZ.DANGER_ORDER = {
    "low", "medium", "high", "extreme", "commercial",
    "safe", "camping", "fishing", "hunting", "bar", "radiation", "event",
}

ZRZ.LOOT_CATEGORY_DEFS = {
    { id = "food", label = "UI_ZRZ_LootCategory_Food", option = "FoodLootNew" },
    { id = "canned", label = "UI_ZRZ_LootCategory_Canned", option = "CannedFoodLootNew" },
    { id = "cookware", label = "UI_ZRZ_LootCategory_Cookware", option = "CookwareLootNew" },
    { id = "medical", label = "UI_ZRZ_LootCategory_Medical", option = "MedicalLootNew" },
    { id = "farming", label = "UI_ZRZ_LootCategory_Farming", option = "FarmingLootNew" },
    { id = "melee", label = "UI_ZRZ_LootCategory_Melee", option = "WeaponLootNew" },
    { id = "ranged", label = "UI_ZRZ_LootCategory_Ranged", option = "RangedWeaponLootNew" },
    { id = "ammo", label = "UI_ZRZ_LootCategory_Ammo", option = "AmmoLootNew" },
    { id = "survival", label = "UI_ZRZ_LootCategory_Survival", option = "SurvivalGearsLootNew" },
    { id = "tools", label = "UI_ZRZ_LootCategory_Tools", option = "ToolLootNew" },
    { id = "materials", label = "UI_ZRZ_LootCategory_Materials", option = "MaterialLootNew" },
    { id = "mechanics", label = "UI_ZRZ_LootCategory_Mechanics", option = "MechanicsLootNew" },
    { id = "clothing", label = "UI_ZRZ_LootCategory_Clothing", option = "ClothingLootNew" },
    { id = "containers", label = "UI_ZRZ_LootCategory_Containers", option = "ContainerLootNew" },
    { id = "literature", label = "UI_ZRZ_LootCategory_Literature", option = "LiteratureLootNew" },
    { id = "keys", label = "UI_ZRZ_LootCategory_Keys", option = "KeyLootNew" },
    { id = "media", label = "UI_ZRZ_LootCategory_Media", option = "MediaLootNew" },
    { id = "mementos", label = "UI_ZRZ_LootCategory_Mementos", option = "MementoLootNew" },
    { id = "other", label = "UI_ZRZ_LootCategory_Other", option = "OtherLootNew" },
}

ZRZ.LEGACY_LOOT_CATEGORY_ALIASES = {
    FoodLoot = "FoodLootNew",
    CannedFoodLoot = "CannedFoodLootNew",
    MedicalLoot = "MedicalLootNew",
    WeaponLoot = "WeaponLootNew",
    RangedWeaponLoot = "RangedWeaponLootNew",
    AmmoLoot = "AmmoLootNew",
    SurvivalGearsLoot = "SurvivalGearsLootNew",
    MechanicsLoot = "MechanicsLootNew",
    LiteratureLoot = "LiteratureLootNew",
    OtherLoot = "OtherLootNew",
}

function ZRZ.defaultLootPresets()
    return {
        SpawnSeguro = {
            mode = "override",
            enabled = true,
            respawnHours = 24,
            unseenHours = 6,
            maxItemsPerContainer = 2,
            refillThreshold = 1,
            hardItemCap = 2,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {
                FoodLootNew = 1.1, CannedFoodLootNew = 1.1, CookwareLootNew = 1.05, MedicalLootNew = 0.9,
                WeaponLootNew = 1.45, RangedWeaponLootNew = 0.2, AmmoLootNew = 0.1, SurvivalGearsLootNew = 0.7,
                ToolLootNew = 0.9, MaterialLootNew = 0.8, ClothingLootNew = 1.1, LiteratureLootNew = 1.0,
                OtherLootNew = 0.9
            },
        },
        SpawnEscasso = {
            mode = "override",
            enabled = true,
            respawnHours = 18,
            unseenHours = 6,
            maxItemsPerContainer = 1,
            refillThreshold = 0,
            hardItemCap = 1,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {
                FoodLootNew = 0.9, CannedFoodLootNew = 0.9, CookwareLootNew = 0.9, MedicalLootNew = 0.7,
                WeaponLootNew = 1.25, RangedWeaponLootNew = 0.1, AmmoLootNew = 0.05, SurvivalGearsLootNew = 0.6,
                ToolLootNew = 0.7, ClothingLootNew = 0.9, LiteratureLootNew = 0.9, OtherLootNew = 0.8
            },
        },
        BaixoRisco = {
            mode = "override",
            enabled = true,
            respawnHours = 48,
            unseenHours = 18,
            maxItemsPerContainer = 3,
            refillThreshold = 1,
            hardItemCap = 3,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {
                FoodLootNew = 1.15, CannedFoodLootNew = 1.1, MedicalLootNew = 0.95, WeaponLootNew = 1.1,
                RangedWeaponLootNew = 0.5, AmmoLootNew = 0.4, ToolLootNew = 0.95, ClothingLootNew = 1.0,
                LiteratureLootNew = 1.0, OtherLootNew = 1.0
            },
        },
        RiscoMedio = {
            mode = "override",
            enabled = true,
            respawnHours = 72,
            unseenHours = 24,
            maxItemsPerContainer = 3,
            refillThreshold = 1,
            hardItemCap = 4,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {
                FoodLootNew = 1.0, CannedFoodLootNew = 1.0, MedicalLootNew = 1.05, WeaponLootNew = 1.15,
                RangedWeaponLootNew = 1.0, AmmoLootNew = 1.0, SurvivalGearsLootNew = 1.05,
                ToolLootNew = 1.1, MaterialLootNew = 1.1, MechanicsLootNew = 1.1, OtherLootNew = 1.0
            },
        },
        AltoRisco = {
            mode = "override",
            enabled = true,
            respawnHours = 96,
            unseenHours = 30,
            maxItemsPerContainer = 3,
            refillThreshold = 0,
            hardItemCap = 4,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {
                MedicalLootNew = 1.15, WeaponLootNew = 1.3, RangedWeaponLootNew = 1.35, AmmoLootNew = 1.35,
                SurvivalGearsLootNew = 1.2, ToolLootNew = 1.1, MaterialLootNew = 1.1,
                FoodLootNew = 0.8, CannedFoodLootNew = 0.9, OtherLootNew = 0.95
            },
        },
        Extremo = {
            mode = "override",
            enabled = true,
            respawnHours = 144,
            unseenHours = 48,
            maxItemsPerContainer = 2,
            refillThreshold = 0,
            hardItemCap = 3,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {
                MedicalLootNew = 1.2, WeaponLootNew = 1.45, RangedWeaponLootNew = 1.6, AmmoLootNew = 1.7,
                SurvivalGearsLootNew = 1.35, ToolLootNew = 1.2, MaterialLootNew = 1.15, MechanicsLootNew = 1.15,
                FoodLootNew = 0.6, CannedFoodLootNew = 0.7, OtherLootNew = 0.85
            },
        },
        ["Centro Comercial"] = {
            mode = "disabled",
            enabled = false,
            respawnHours = 0,
            unseenHours = 0,
            amountMultiplier = 0,
            maxItemsPerContainer = 0,
            refillThreshold = 0,
            hardItemCap = 0,
            preserveExisting = true,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {},
            containerAllow = {},
            containerDeny = {},
        },
        Residencial = {
            mode = "override",
            enabled = true,
            respawnHours = 72,
            unseenHours = 24,
            maxItemsPerContainer = 3,
            refillThreshold = 1,
            hardItemCap = 4,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = { FoodLootNew = 1.2, CannedFoodLootNew = 1.15, MedicalLootNew = 0.9, WeaponLootNew = 0.7, RangedWeaponLootNew = 0.6, AmmoLootNew = 0.6, OtherLootNew = 1.0 },
        },
        Comercial = {
            mode = "override",
            enabled = true,
            respawnHours = 48,
            unseenHours = 24,
            maxItemsPerContainer = 4,
            refillThreshold = 1,
            hardItemCap = 5,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = { FoodLootNew = 1.2, CannedFoodLootNew = 1.2, MedicalLootNew = 1.0, OtherLootNew = 1.15, CookwareLootNew = 1.1 },
        },
        Supermercado = {
            mode = "override",
            enabled = true,
            respawnHours = 60,
            unseenHours = 18,
            maxItemsPerContainer = 4,
            refillThreshold = 1,
            hardItemCap = 5,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {
                FoodLootNew = 1.5, CannedFoodLootNew = 1.7, CookwareLootNew = 1.25, ContainerLootNew = 1.15,
                ClothingLootNew = 0.8, WeaponLootNew = 0.35, RangedWeaponLootNew = 0.15, AmmoLootNew = 0.1,
                MedicalLootNew = 0.8, OtherLootNew = 1.0
            },
        },
        Medico = {
            mode = "override",
            enabled = true,
            respawnHours = 96,
            unseenHours = 24,
            maxItemsPerContainer = 3,
            refillThreshold = 1,
            hardItemCap = 4,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = { MedicalLootNew = 1.8, FoodLootNew = 0.7, CannedFoodLootNew = 0.6, WeaponLootNew = 0.5, RangedWeaponLootNew = 0.4, AmmoLootNew = 0.4, LiteratureLootNew = 1.1, OtherLootNew = 1.05 },
        },
        Oficina = {
            mode = "override",
            enabled = true,
            respawnHours = 84,
            unseenHours = 24,
            maxItemsPerContainer = 3,
            refillThreshold = 1,
            hardItemCap = 4,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {
                ToolLootNew = 1.6, MaterialLootNew = 1.4, MechanicsLootNew = 1.55, ContainerLootNew = 1.15,
                FoodLootNew = 0.7, CannedFoodLootNew = 0.7, MedicalLootNew = 0.7, LiteratureLootNew = 0.8,
                WeaponLootNew = 0.7, OtherLootNew = 0.95
            },
        },
        Industrial = {
            mode = "override",
            enabled = true,
            respawnHours = 96,
            unseenHours = 30,
            maxItemsPerContainer = 3,
            refillThreshold = 0,
            hardItemCap = 4,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {
                MaterialLootNew = 1.55, ContainerLootNew = 1.25, ToolLootNew = 1.2, MechanicsLootNew = 1.1,
                FoodLootNew = 0.6, CannedFoodLootNew = 0.6, MedicalLootNew = 0.6, ClothingLootNew = 0.7,
                OtherLootNew = 0.9
            },
        },
        Fazenda = {
            mode = "override",
            enabled = true,
            respawnHours = 72,
            unseenHours = 24,
            maxItemsPerContainer = 3,
            refillThreshold = 1,
            hardItemCap = 4,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {
                FarmingLootNew = 1.7, ToolLootNew = 1.25, FoodLootNew = 1.15, CannedFoodLootNew = 1.05,
                WeaponLootNew = 0.9, RangedWeaponLootNew = 0.5, AmmoLootNew = 0.4, SurvivalGearsLootNew = 1.0,
                MaterialLootNew = 1.0, OtherLootNew = 0.95
            },
        },
        Delegacia = {
            mode = "override",
            enabled = true,
            respawnHours = 108,
            unseenHours = 30,
            maxItemsPerContainer = 3,
            refillThreshold = 0,
            hardItemCap = 4,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {
                WeaponLootNew = 1.15, RangedWeaponLootNew = 1.45, AmmoLootNew = 1.35, KeyLootNew = 1.25,
                LiteratureLootNew = 1.05, MedicalLootNew = 0.95, FoodLootNew = 0.6, CannedFoodLootNew = 0.7,
                OtherLootNew = 0.95
            },
        },
        Biblioteca = {
            mode = "override",
            enabled = true,
            respawnHours = 72,
            unseenHours = 18,
            maxItemsPerContainer = 3,
            refillThreshold = 1,
            hardItemCap = 4,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = {
                LiteratureLootNew = 1.8, MediaLootNew = 1.45, MementoLootNew = 1.15,
                FoodLootNew = 0.7, CannedFoodLootNew = 0.7, MedicalLootNew = 0.6,
                WeaponLootNew = 0.2, RangedWeaponLootNew = 0.05, AmmoLootNew = 0.05, OtherLootNew = 0.9
            },
        },
        Militar = {
            mode = "override",
            enabled = true,
            respawnHours = 120,
            unseenHours = 36,
            maxItemsPerContainer = 3,
            refillThreshold = 0,
            hardItemCap = 4,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = { WeaponLootNew = 1.6, RangedWeaponLootNew = 1.8, AmmoLootNew = 1.9, SurvivalGearsLootNew = 1.4, MedicalLootNew = 1.1, FoodLootNew = 0.6, CannedFoodLootNew = 0.8, ToolLootNew = 1.3, MaterialLootNew = 1.2 },
        },
        Pobre = {
            mode = "override",
            enabled = true,
            respawnHours = 120,
            unseenHours = 36,
            maxItemsPerContainer = 2,
            refillThreshold = 0,
            hardItemCap = 2,
            onlyLooted = true,
            blockSafehouses = true,
            blockPlayerBuilt = true,
            categoryMultipliers = { FoodLootNew = 0.6, CannedFoodLootNew = 0.6, MedicalLootNew = 0.5, WeaponLootNew = 0.3, RangedWeaponLootNew = 0.2, AmmoLootNew = 0.2, OtherLootNew = 0.5, ClothingLootNew = 0.5, ContainerLootNew = 0.5 },
        },
    }
end

local function finiteNumber(value, fallback)
    local n = tonumber(value)
    if not n or n ~= n or n == math.huge or n == -math.huge then return fallback end
    return n
end

function ZRZ.clamp(value, minimum, maximum, fallback)
    local n = finiteNumber(value, fallback or minimum)
    if n < minimum then return minimum end
    if n > maximum then return maximum end
    return n
end

function ZRZ.trim(value, maximum)
    local s = tostring(value or "")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    if maximum and #s > maximum then s = string.sub(s, 1, maximum) end
    return s
end

function ZRZ.deepCopy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local out = {}
    seen[value] = out
    for k, v in pairs(value) do out[ZRZ.deepCopy(k, seen)] = ZRZ.deepCopy(v, seen) end
    return out
end

-- B42.20.4 dropped loadstring/load from the mod Lua sandbox, so the editable
-- .ini data files (plain "return {...}" Lua literals written by serialize()
-- in ZRZ_DataFiles.lua / ZRZ_OutpostDataFiles.lua) can no longer be executed
-- to read them back. This is a hand-written recursive-descent parser for that
-- same literal subset (nil/true/false/number/string/table -- no expressions,
-- no function calls), so reading a saved file never needs loadstring again.
local ESCAPE_MAP = {
    n = "\n", t = "\t", r = "\r",
    a = string.char(7), b = string.char(8), f = string.char(12), v = string.char(11),
    ["\\"] = "\\", ["\""] = "\"", ["'"] = "'",
}

local function parseLuaLiteral(content)
    local i = 1
    local n = #content

    local function skipTrivia()
        while i <= n do
            local c = string.sub(content, i, i)
            if c == " " or c == "\t" or c == "\r" or c == "\n" then
                i = i + 1
            elseif c == "-" and string.sub(content, i + 1, i + 1) == "-" then
                if string.sub(content, i + 2, i + 3) == "[[" then
                    local closeAt = string.find(content, "]]", i + 4, true)
                    if not closeAt then error("unterminated block comment") end
                    i = closeAt + 2
                else
                    local nl = string.find(content, "\n", i, true)
                    i = nl and (nl + 1) or (n + 1)
                end
            else
                break
            end
        end
    end

    local function peek()
        skipTrivia()
        return string.sub(content, i, i)
    end

    local function readString(quote)
        i = i + 1
        local buf = {}
        while true do
            if i > n then error("unterminated string") end
            local ch = string.sub(content, i, i)
            if ch == quote then
                i = i + 1
                break
            elseif ch == "\\" then
                local nextCh = string.sub(content, i + 1, i + 1)
                if ESCAPE_MAP[nextCh] then
                    buf[#buf + 1] = ESCAPE_MAP[nextCh]
                    i = i + 2
                elseif nextCh == "\n" or nextCh == "\r" then
                    buf[#buf + 1] = "\n"
                    i = i + 2
                elseif nextCh:match("%d") then
                    local digits = string.match(content, "^%d%d?%d?", i + 1)
                    buf[#buf + 1] = string.char(tonumber(digits))
                    i = i + 1 + #digits
                elseif nextCh == "" then
                    error("unterminated string")
                else
                    buf[#buf + 1] = nextCh
                    i = i + 2
                end
            else
                buf[#buf + 1] = ch
                i = i + 1
            end
        end
        return table.concat(buf)
    end

    local function readNumber()
        local numStr = string.match(content, "^%-?%d+%.?%d*[eE]?[%+%-]?%d*", i)
        if not numStr or numStr == "" then
            numStr = string.match(content, "^%-?%.%d+[eE]?[%+%-]?%d*", i)
        end
        if not numStr or numStr == "" then error("invalid number") end
        i = i + #numStr
        local value = tonumber(numStr)
        if not value then error("invalid number literal: " .. numStr) end
        return value
    end

    local function readIdent()
        local ident = string.match(content, "^[%a_][%w_]*", i)
        if not ident then error("expected identifier") end
        i = i + #ident
        return ident
    end

    local parseValue, parseTable

    parseTable = function()
        i = i + 1 -- consume "{"
        local result = {}
        local arrayIndex = 1
        while true do
            local c = peek()
            if c == "}" then
                i = i + 1
                break
            elseif c == "" then
                error("unterminated table")
            end
            local key, hasKey = nil, false
            if c == "[" then
                i = i + 1
                key = parseValue()
                hasKey = true
                skipTrivia()
                if string.sub(content, i, i) ~= "]" then error("expected ']'") end
                i = i + 1
                skipTrivia()
                if string.sub(content, i, i) ~= "=" then error("expected '=' after key") end
                i = i + 1
            elseif c:match("[%a_]") then
                local savedPos = i
                local ident = readIdent()
                skipTrivia()
                if string.sub(content, i, i) == "=" then
                    key = ident
                    hasKey = true
                    i = i + 1
                else
                    i = savedPos
                end
            end
            local value = parseValue()
            if hasKey then
                result[key] = value
            else
                result[arrayIndex] = value
                arrayIndex = arrayIndex + 1
            end
            skipTrivia()
            local sep = string.sub(content, i, i)
            if sep == "," or sep == ";" then
                i = i + 1
            end
        end
        return result
    end

    parseValue = function()
        local c = peek()
        if c == "{" then
            return parseTable()
        elseif c == "\"" or c == "'" then
            return readString(c)
        elseif c == "-" then
            local afterMinus = string.sub(content, i + 1, i + 1)
            if afterMinus:match("[%a_]") then
                i = i + 1
                local ident = readIdent()
                if ident == "inf" then return -math.huge end
                if ident == "nan" then return 0 / 0 end
                error("unexpected identifier: -" .. ident)
            end
            return readNumber()
        elseif c:match("[%d%.]") then
            return readNumber()
        elseif c:match("[%a_]") then
            local ident = readIdent()
            if ident == "nil" then return nil end
            if ident == "true" then return true end
            if ident == "false" then return false end
            if ident == "inf" then return math.huge end
            if ident == "nan" then return 0 / 0 end
            error("unexpected identifier: " .. ident)
        else
            error("unexpected character: '" .. c .. "'")
        end
    end

    skipTrivia()
    if string.sub(content, i, i + 5) == "return" then
        local after = string.sub(content, i + 6, i + 6)
        if after == "" or not after:match("[%w_]") then
            i = i + 6
        end
    end
    local value = parseValue()
    return value
end

--- Parses the "return {...}" Lua-literal format written by this mod's
--- saveFileTable()/serialize() helpers, without executing any code.
--- Returns (value, nil) on success or (nil, errorMessage) on failure.
function ZRZ.parseSerializedTable(content)
    local ok, result = pcall(parseLuaLiteral, content)
    if not ok then return nil, tostring(result) end
    return result, nil
end

function ZRZ.arrayContains(array, wanted)
    if type(array) ~= "table" then return false end
    for _, value in ipairs(array) do
        if value == wanted then return true end
    end
    return false
end

function ZRZ.defaultRules(preset)
    local danger = "low"
    local title = ""
    local subtitle = ""
    if preset == "visual_refuge" then
        title = "Refugio"
        subtitle = "Area protegida"
    elseif preset == "visual_danger" then
        danger = "high"
        title = "Zona de Perigo"
        subtitle = "Entre por sua conta e risco"
    end
    local rules = {
        access = {
            mode = "inherit", policy = "everyone", allowUsers = {}, denyUsers = {},
            allowFactions = {}, denyAction = "pushback", message = "", staffBypass = true,
        },
        loot = {
            mode = "inherit", enabled = false, respawnHours = 0, unseenHours = 0,
            amountMultiplier = 1.0, maxItemsPerContainer = 0, refillThreshold = 1, hardItemCap = 0,
            preserveExisting = true, blockSafehouses = true, blockPlayerBuilt = true,
            onlyLooted = true, categoryMultipliers = {}, containerAllow = {}, containerDeny = {},
            zombieDropsEnabled = false, zombieDrops = {},
        },
        zombies = {
            mode = "inherit", populationControl = false, populationMode = "Total", target = 0,
            spawnEnabled = true, trimExcess = false, trimPopulationExcess = false,
            trimInjectionExcess = false, existingAction = "Leave", banditAction = "Leave",
            minimumPopulation = 0, maximumPopulation = 0, tolerancePercent = 10,
            vanillaMultiplier = 1.0, respawnEnabled = false, respawnHours = 24,
            unseenHours = 0, allowRespawnWhileOccupied = false,
            spawnBatchSize = 3, spawnBatchIntervalSeconds = 10,
            minimumPlayerDistance = 35, maximumPlayerDistance = 90,
            maxSpawnAttempts = 12, avoidPlayerSight = true, blockSafehouses = true,
            injectionMode = "disabled", injectionAmount = 0,
            injectionLifetimeLimit = 0, injectionDurationHours = 0,
            injectionIntervalHours = 24, injectionMaximumPopulation = 0,
            blockEntry = false, blockExit = false,
            baseSpeed = "Default", sprinterChance = 0, toughness = "Default",
            sight = "Default", hearing = "Default", memory = "Default",
            cognition = "Default", strength = "Default",
        },
        protection = {
            mode = "inherit", noBuilding = false, noPlacing = false, noPickup = false,
            noScrap = false, noDestruction = false, noSafehouse = false,
            noFireStart = false, noFireSpread = false, protectContainers = false,
            noLiteratureRemoval = false, allowLiteratureRemovalUsers = {},
        },
        pvp = {
            state = "disabled", mode = "override", allowed = false, autoSafety = "inherit",
            entryCountdown = 0, exitGrace = 0,
        },
        presentation = {
            mode = "override",
            title = title,
            subtitle = subtitle,
            danger = danger,
            color = nil,
            showBanner = true,
            showExit = false,
            showOnMap = true,
            showNameOnMap = true,
            showMapFill = false,
            mapBorderStyle = "dashed",
            overlayOpacity = 0.18,
            visibility = "everyone",
        },
        -- Radioactive area: health drains while inside, unless a filtered
        -- gas mask or a hazmat suit is worn. The client draws a green haze.
        radiation = {
            mode = "inherit", damagePerMinute = 2, maskProtects = true, suitProtects = true,
            showFog = true, fogStrength = 0.35,
        },
        -- Hunting ground: the server keeps wild animals around (up to a cap)
        -- and traps / foraging for animals do better here.
        hunting = {
            mode = "inherit", spawnEnabled = true, species = { "deer", "rabbit" },
            maxAnimals = 6, spawnIntervalHours = 6, groupSize = 2,
            bonusPercent = 50,
        },
    }
    if preset == "visual_refuge" then
        rules.access.mode = "override"
        rules.pvp.mode = "override"
        rules.pvp.allowed = false
        rules.zombies.mode = "override"
        rules.zombies.populationControl = true
        rules.zombies.target = 0
        rules.zombies.spawnEnabled = false
        rules.zombies.trimExcess = true
        rules.zombies.trimPopulationExcess = true
        rules.zombies.trimInjectionExcess = true
        rules.zombies.existingAction = "Remove"
        rules.zombies.blockEntry = true
    elseif preset == "visual_danger" then
        rules.pvp.state = "optional"
        rules.pvp.mode = "override"
        rules.pvp.allowed = true
        rules.loot.mode = "override"
        rules.loot.enabled = true
        rules.loot.respawnHours = 168
        rules.loot.amountMultiplier = 1.5
        rules.zombies.mode = "override"
        rules.zombies.populationControl = true
        rules.zombies.populationMode = "DensityPer100Tiles"
        rules.zombies.target = 2
        rules.zombies.respawnEnabled = true
        rules.zombies.respawnHours = 72
    end
    return rules
end

function ZRZ.normalizeRect(rect)
    if type(rect) ~= "table" then return nil, "rect_not_table" end
    local x1 = math.floor(finiteNumber(rect.x1, 0))
    local y1 = math.floor(finiteNumber(rect.y1, 0))
    local x2 = math.floor(finiteNumber(rect.x2, 0))
    local y2 = math.floor(finiteNumber(rect.y2, 0))
    if x1 > x2 then x1, x2 = x2, x1 end
    if y1 > y2 then y1, y2 = y2, y1 end
    local minZ = math.floor(ZRZ.clamp(rect.minZ, -32, 32, 0))
    local maxZ = math.floor(ZRZ.clamp(rect.maxZ, -32, 32, 7))
    if minZ > maxZ then minZ, maxZ = maxZ, minZ end
    return { x1 = x1, y1 = y1, x2 = x2, y2 = y2, minZ = minZ, maxZ = maxZ }
end

function ZRZ.rectArea(rect)
    return (rect.x2 - rect.x1 + 1) * (rect.y2 - rect.y1 + 1) * (rect.maxZ - rect.minZ + 1)
end

function ZRZ.rectContains(rect, x, y, z)
    z = z or 0
    return x >= rect.x1 and x <= rect.x2
       and y >= rect.y1 and y <= rect.y2
       and z >= (rect.minZ or 0) and z <= (rect.maxZ or 7)
end

function ZRZ.zoneContains(zone, x, y, z)
    if not zone or zone.enabled == false or type(zone.areas) ~= "table" then return false end
    for _, area in ipairs(zone.areas) do
        if ZRZ.rectContains(area, x, y, z) then return true end
    end
    return false
end

function ZRZ.zoneArea(zone)
    local total = 0
    for _, area in ipairs(zone and zone.areas or {}) do total = total + ZRZ.rectArea(area) end
    return total
end

function ZRZ.normalizeRules(rules, preset)
    local defaults = ZRZ.defaultRules(preset)
    if type(rules) ~= "table" then return defaults end
    for _, group in ipairs(ZRZ.GROUPS) do
        local input = rules[group]
        if type(input) ~= "table" then
            rules[group] = defaults[group]
        else
            for key, value in pairs(defaults[group]) do
                if input[key] == nil then input[key] = ZRZ.deepCopy(value) end
            end
            if not ZRZ.GROUP_MODES[input.mode] then input.mode = defaults[group].mode end
        end
    end
    local p = rules.presentation
    if not ZRZ.DANGER[p.danger] then p.danger = "low" end
    p.title = ZRZ.trim(p.title, 80)
    p.subtitle = ZRZ.trim(p.subtitle, 160)
    p.showMapFill = p.showMapFill == true
    if p.mapBorderStyle ~= "solid" then p.mapBorderStyle = "dashed" end
    p.overlayOpacity = ZRZ.clamp(p.overlayOpacity, 0.02, 0.80, 0.18)
    if type(p.color) == "table" then
        p.color = {
            r = ZRZ.clamp(p.color.r, 0, 1, 1),
            g = ZRZ.clamp(p.color.g, 0, 1, 1),
            b = ZRZ.clamp(p.color.b, 0, 1, 1),
            a = ZRZ.clamp(p.color.a, 0.02, 0.80, p.overlayOpacity),
        }
    else
        p.color = nil
    end
    local access = rules.access
    local policies = { everyone = true, allowlist = true, denylist = true, faction = true, safehouse = true, staff = true }
    if not policies[access.policy] then access.policy = "everyone" end
    for _, key in ipairs({ "allowUsers", "denyUsers", "allowFactions" }) do
        if type(access[key]) ~= "table" then access[key] = {} end
    end
    local loot = rules.loot
    loot.respawnHours = ZRZ.clamp(loot.respawnHours, 0, 1000000, 0)
    loot.unseenHours = ZRZ.clamp(loot.unseenHours, 0, 1000000, 0)
    loot.amountMultiplier = ZRZ.clamp(loot.amountMultiplier, 0, 5, 1)
    loot.maxItemsPerContainer = math.floor(ZRZ.clamp(loot.maxItemsPerContainer, 0, 50, 0))
    loot.refillThreshold = math.floor(ZRZ.clamp(loot.refillThreshold, 0, 1000000, 1))
    loot.hardItemCap = math.floor(ZRZ.clamp(loot.hardItemCap, 0, 1000000, 0))
    loot.enabled = loot.enabled == true
    loot.preserveExisting = loot.preserveExisting ~= false
    loot.blockSafehouses = loot.blockSafehouses == true
    loot.blockPlayerBuilt = loot.blockPlayerBuilt == true
    loot.onlyLooted = loot.onlyLooted ~= false
    loot.zombieDropsEnabled = loot.zombieDropsEnabled == true
    if type(loot.categoryMultipliers) ~= "table" then loot.categoryMultipliers = {} end
    if type(loot.containerAllow) ~= "table" then loot.containerAllow = {} end
    if type(loot.containerDeny) ~= "table" then loot.containerDeny = {} end
    if type(loot.zombieDrops) ~= "table" then loot.zombieDrops = {} end
    local allowedCategoryOptions = {}
    for _, def in ipairs(ZRZ.LOOT_CATEGORY_DEFS) do
        allowedCategoryOptions[def.option] = true
    end
    local normalizedMultipliers = {}
    for key, value in pairs(loot.categoryMultipliers) do
        local mappedKey = tostring(key)
        if not allowedCategoryOptions[mappedKey] then
            mappedKey = ZRZ.LEGACY_LOOT_CATEGORY_ALIASES[mappedKey]
        end
        if mappedKey and allowedCategoryOptions[mappedKey] then
            normalizedMultipliers[mappedKey] = ZRZ.clamp(value, 0, 5, 1)
        end
    end
    loot.categoryMultipliers = normalizedMultipliers
    local normalizedZombieDrops = {}
    for _, entry in ipairs(loot.zombieDrops) do
        if #normalizedZombieDrops >= 50 then break end
        if type(entry) == "table" then
            local itemId = ZRZ.trim(entry.itemId, 128)
            if itemId ~= "" then
                local minAmount = math.floor(ZRZ.clamp(entry.minAmount, 1, 1000, 1))
                local maxAmount = math.floor(ZRZ.clamp(entry.maxAmount, minAmount, 1000, minAmount))
                local chancePercent = ZRZ.clamp(entry.chancePercent, 0.0001, 100, 1)
                normalizedZombieDrops[#normalizedZombieDrops + 1] = {
                    itemId = itemId,
                    minAmount = minAmount,
                    maxAmount = maxAmount,
                    chancePercent = chancePercent,
                    enabled = entry.enabled ~= false,
                }
            end
        end
    end
    loot.zombieDrops = normalizedZombieDrops
    local zed = rules.zombies
    zed.target = ZRZ.clamp(zed.target, 0, 1000000, 0)
    zed.sprinterChance = ZRZ.clamp(zed.sprinterChance, 0, 100, 0)
    local populationModes = { Total = true, DensityPer100Tiles = true, GlobalMultiplier = true, VanillaMultiplier = true }
    if not populationModes[zed.populationMode] then zed.populationMode = "Total" end
    local actions = { Leave = true, MoveOut = true, Remove = true }
    if not actions[zed.existingAction] then zed.existingAction = "Leave" end
    local protection = rules.protection
    protection.noLiteratureRemoval = protection.noLiteratureRemoval == true
    if type(protection.allowLiteratureRemovalUsers) ~= "table" then
        protection.allowLiteratureRemovalUsers = {}
    end
    local normalizedLitUsers = {}
    local seenLitUsers = {}
    for _, value in ipairs(protection.allowLiteratureRemovalUsers) do
        local user = ZRZ.trim(value, 64)
        local key = string.lower(user)
        if user ~= "" and not seenLitUsers[key] then
            seenLitUsers[key] = true
            normalizedLitUsers[#normalizedLitUsers + 1] = user
        end
    end
    protection.allowLiteratureRemovalUsers = normalizedLitUsers
    if not actions[zed.banditAction] then zed.banditAction = "Leave" end
    zed.populationControl = zed.populationControl == true
    zed.spawnEnabled = zed.spawnEnabled == true
    zed.trimExcess = zed.trimExcess == true
    zed.trimPopulationExcess = zed.trimPopulationExcess == true
    zed.trimInjectionExcess = zed.trimInjectionExcess == true
    zed.minimumPopulation = math.floor(ZRZ.clamp(zed.minimumPopulation, 0, 1000000, 0))
    zed.maximumPopulation = math.floor(ZRZ.clamp(zed.maximumPopulation, 0, 1000000, 0))
    zed.tolerancePercent = math.floor(ZRZ.clamp(zed.tolerancePercent, 0, 100, 10))
    zed.vanillaMultiplier = ZRZ.clamp(zed.vanillaMultiplier, 0, 20, 1)
    zed.respawnEnabled = zed.respawnEnabled == true
    zed.respawnHours = ZRZ.clamp(zed.respawnHours, 0, 87600, 24)
    zed.unseenHours = ZRZ.clamp(zed.unseenHours, 0, 87600, 0)
    zed.allowRespawnWhileOccupied = zed.allowRespawnWhileOccupied == true
    zed.spawnBatchSize = math.floor(ZRZ.clamp(zed.spawnBatchSize, 1, 50, 3))
    zed.spawnBatchIntervalSeconds = math.floor(ZRZ.clamp(zed.spawnBatchIntervalSeconds, 1, 3600, 10))
    zed.minimumPlayerDistance = math.floor(ZRZ.clamp(zed.minimumPlayerDistance, 5, 300, 35))
    zed.maximumPlayerDistance = math.floor(ZRZ.clamp(zed.maximumPlayerDistance, zed.minimumPlayerDistance + 1, 1000, 90))
    zed.maxSpawnAttempts = math.floor(ZRZ.clamp(zed.maxSpawnAttempts, 1, 100, 12))
    zed.avoidPlayerSight = zed.avoidPlayerSight ~= false
    zed.blockSafehouses = zed.blockSafehouses ~= false
    local injectionModes = { disabled = true, once = true, wave = true, maintain = true }
    if not injectionModes[zed.injectionMode] then zed.injectionMode = "disabled" end
    zed.injectionAmount = math.floor(ZRZ.clamp(zed.injectionAmount, 0, 1000000, 0))
    zed.injectionLifetimeLimit = math.floor(ZRZ.clamp(zed.injectionLifetimeLimit, 0, 1000000, 0))
    zed.injectionDurationHours = ZRZ.clamp(zed.injectionDurationHours, 0, 87600, 0)
    zed.injectionIntervalHours = ZRZ.clamp(zed.injectionIntervalHours, 0.1, 87600, 24)
    zed.injectionMaximumPopulation = math.floor(ZRZ.clamp(zed.injectionMaximumPopulation, 0, 1000000, 0))
    zed.blockEntry = zed.blockEntry == true
    zed.blockExit = zed.blockExit == true
    if zed.maximumPopulation > 0 and zed.minimumPopulation > zed.maximumPopulation then
        zed.minimumPopulation = zed.maximumPopulation
    end
    local pvp = rules.pvp
    local states = { disabled = true, active = true, optional = true }
    if not states[pvp.state] then
        if pvp.mode == "override" and pvp.allowed == true then
            pvp.state = "active"
        else
            pvp.state = "disabled"
        end
    end
    if pvp.state == "disabled" then
        pvp.mode = "override"
        pvp.allowed = false
    else
        pvp.mode = "override"
        pvp.allowed = true
    end
    pvp.entryCountdown = ZRZ.clamp(pvp.entryCountdown, 0, 3600, 0)
    pvp.exitGrace = ZRZ.clamp(pvp.exitGrace, 0, 3600, 0)
    local radiation = rules.radiation
    radiation.damagePerMinute = ZRZ.clamp(radiation.damagePerMinute, 0, 50, 2)
    radiation.maskProtects = radiation.maskProtects ~= false
    radiation.suitProtects = radiation.suitProtects ~= false
    radiation.showFog = radiation.showFog ~= false
    radiation.fogStrength = ZRZ.clamp(radiation.fogStrength, 0, 1, 0.35)
    local hunting = rules.hunting
    hunting.spawnEnabled = hunting.spawnEnabled ~= false
    local knownSpecies = {}
    for _, def in ipairs(ZRZ.HUNTING_SPECIES) do knownSpecies[def.id] = true end
    local species, seenSpecies = {}, {}
    for _, id in ipairs(type(hunting.species) == "table" and hunting.species or {}) do
        id = tostring(id)
        if knownSpecies[id] and not seenSpecies[id] then
            seenSpecies[id] = true
            species[#species + 1] = id
        end
    end
    hunting.species = species
    hunting.maxAnimals = math.floor(ZRZ.clamp(hunting.maxAnimals, 0, 40, 6))
    hunting.spawnIntervalHours = ZRZ.clamp(hunting.spawnIntervalHours, 0.5, 720, 6)
    hunting.groupSize = math.floor(ZRZ.clamp(hunting.groupSize, 1, 6, 2))
    hunting.bonusPercent = math.floor(ZRZ.clamp(hunting.bonusPercent, 0, 300, 50))
    return rules
end

--- PURE: does a list of worn full types shield from these radiation rules?
--- A mask without its filter is a different item type (*_nofilter), so it
--- never matches RADIATION_MASKS.
function ZRZ.radiationShielded(rules, wornTypes)
    if type(rules) ~= "table" then return false end
    for _, fullType in ipairs(wornTypes or {}) do
        if rules.suitProtects ~= false and ZRZ.RADIATION_SUITS[fullType] then return true end
        if rules.maskProtects ~= false and ZRZ.RADIATION_MASKS[fullType] then return true end
    end
    return false
end

function ZRZ.generateId()
    local stamp = getTimestampMs and getTimestampMs() or 0
    local random = ZombRand and ZombRand(100000000) or math.random(1, 100000000)
    return "zrz_" .. tostring(stamp) .. "_" .. tostring(random)
end

function ZRZ.normalizeZone(input, existingId)
    if type(input) ~= "table" then return nil, "zone_not_table" end
    local preset = ZRZ.arrayContains(ZRZ.PRESETS, input.preset) and input.preset or "neutral"
    local areas = {}
    if type(input.areas) == "table" then
        for index, source in ipairs(input.areas) do
            if index > 64 then return nil, "too_many_areas" end
            local area, err = ZRZ.normalizeRect(source)
            if not area then return nil, err end
            areas[#areas + 1] = area
        end
    end
    if #areas == 0 then return nil, "area_required" end
    local name = ZRZ.trim(input.name, 80)
    if name == "" then return nil, "name_required" end
    local requestedId = ZRZ.trim(input.id, 96)
    local zoneId = existingId
    if not zoneId or zoneId == "" then
        zoneId = requestedId ~= "" and requestedId or ZRZ.generateId()
    end
    return {
        schemaVersion = ZRZ.SCHEMA_VERSION,
        id = zoneId,
        revision = math.floor(ZRZ.clamp(input.revision, 0, 2147483647, 0)),
        name = name,
        enabled = input.enabled ~= false,
        preset = preset,
        priority = math.floor(ZRZ.clamp(input.priority, -1000000, 1000000, 0)),
        areas = areas,
        ownership = {
            source = ZRZ.trim(input.ownership and input.ownership.source or "admin", 64),
            createdBy = ZRZ.trim(input.ownership and input.ownership.createdBy or "", 64),
        },
        requirements = { mods = {}, missingModPolicy = "disable-zone" },
        lifecycle = {
            persistent = not (input.lifecycle and input.lifecycle.persistent == false),
            expiresAt = input.lifecycle and finiteNumber(input.lifecycle.expiresAt, nil) or nil,
        },
        rules = ZRZ.normalizeRules(ZRZ.deepCopy(input.rules), preset),
    }
end

function ZRZ.groupApplies(zone, group)
    local rules = zone and zone.rules and zone.rules[group]
    return rules and rules.mode ~= "inherit"
end

function ZRZ.compareZones(a, b)
    local ap, bp = tonumber(a.priority) or 0, tonumber(b.priority) or 0
    if ap ~= bp then return ap > bp end
    local aa, ba = ZRZ.zoneArea(a), ZRZ.zoneArea(b)
    if aa ~= ba then return aa < ba end
    return tostring(a.id) > tostring(b.id)
end

function ZRZ.rectsOverlap(a, b)
    return a.x1 <= b.x2 and b.x1 <= a.x2
       and a.y1 <= b.y2 and b.y1 <= a.y2
       and (a.minZ or 0) <= (b.maxZ or 7) and (b.minZ or 0) <= (a.maxZ or 7)
end

-- Enabled zones whose areas touch `candidate`'s, sorted by name.
-- Each entry: { id, name, candidateWins } where candidateWins tells whether
-- `candidate` rules the shared tiles (same order as ZRZ.compareZones).
function ZRZ.zoneOverlaps(zones, candidate)
    local out = {}
    if not candidate or candidate.enabled == false or type(candidate.areas) ~= "table" then return out end
    for id, other in pairs(zones or {}) do
        if id ~= candidate.id and other.enabled ~= false and type(other.areas) == "table" then
            local touches = false
            for _, a in ipairs(candidate.areas) do
                for _, b in ipairs(other.areas) do
                    if ZRZ.rectsOverlap(a, b) then touches = true; break end
                end
                if touches then break end
            end
            if touches then
                out[#out + 1] = { id = id, name = other.name, candidateWins = ZRZ.compareZones(candidate, other) }
            end
        end
    end
    table.sort(out, function(x, y) return string.lower(tostring(x.name)) < string.lower(tostring(y.name)) end)
    return out
end

-- Overlaps of `after` that are new compared with `before` (nil for a new
-- zone): zones it did not touch before, or where the winner changed.
function ZRZ.newZoneOverlaps(zones, before, after)
    local old = {}
    for _, entry in ipairs(ZRZ.zoneOverlaps(zones, before)) do old[entry.id] = entry.candidateWins end
    local out = {}
    for _, entry in ipairs(ZRZ.zoneOverlaps(zones, after)) do
        if old[entry.id] == nil or old[entry.id] ~= entry.candidateWins then out[#out + 1] = entry end
    end
    return out
end

function ZRZ.getZonesAt(zones, x, y, z)
    local result = {}
    for _, zone in pairs(zones or {}) do
        if ZRZ.zoneContains(zone, x, y, z) then result[#result + 1] = zone end
    end
    table.sort(result, ZRZ.compareZones)
    return result
end

function ZRZ.resolveGroup(zones, x, y, z, group)
    for _, zone in ipairs(ZRZ.getZonesAt(zones, x, y, z)) do
        if ZRZ.groupApplies(zone, group) then return zone, zone.rules[group] end
    end
    return nil, nil
end

function ZRZ.presentationAt(zones, x, y, z)
    return ZRZ.resolveGroup(zones, x, y, z, "presentation")
end

function ZRZ.presentationColor(zone)
    local p = zone and zone.rules and zone.rules.presentation or {}
    if type(p.color) == "table" then return p.color end
    local base = ZRZ.DANGER[p.danger] or ZRZ.DANGER.low
    return { r = base.r, g = base.g, b = base.b, a = p.overlayOpacity or base.a }
end

function ZRZ.sandboxEnabled()
    local vars = SandboxVars and SandboxVars.ZonesRefugioZ
    return not vars or vars.Enabled ~= false
end

function ZRZ.getSandboxOption(branchName, optionName)
    local branch = SandboxVars and SandboxVars[branchName]
    if branch and branch[optionName] ~= nil then
        return branch[optionName]
    end
    if getSandboxOptions then
        local options = getSandboxOptions()
        if options and options.getOptionByName then
            local option = options:getOptionByName(branchName .. "." .. optionName)
            if option then
                local ok, value = pcall(function() return option:getValue() end)
                if ok then return value end
            end
        end
    end
    return nil
end

function ZRZ.getWorldAgeHours()
    local gameTime = GameTime and GameTime.getInstance and GameTime.getInstance()
    if not gameTime then return 0 end
    return tonumber(gameTime:getWorldAgeHours()) or 0
end

function ZRZ.chunkKey(wx, wy)
    return tostring(wx) .. ":" .. tostring(wy)
end

function ZRZ.countTableKeys(target)
    local total = 0
    for _ in pairs(target or {}) do total = total + 1 end
    return total
end

function ZRZ.zoneHasConstruction(zone)
    if not zone then return false end
    local ok, result = pcall(function() return zone.haveConstruction == true end)
    return ok and result or false
end

function ZRZ.getActiveModMapDirectories(forceRefresh)
    if ZRZ._activeModMapDirectories and not forceRefresh then
        return ZRZ._activeModMapDirectories
    end

    local directories = {}
    if getActivatedMods and getMapFoldersForMod then
        local mods = getActivatedMods()
        if mods and mods.size then
            for index = 0, mods:size() - 1 do
                local modID = tostring(mods:get(index))
                local mapFolders = getMapFoldersForMod(modID)
                if mapFolders and mapFolders.size then
                    for folderIndex = 0, mapFolders:size() - 1 do
                        local folderName = tostring(mapFolders:get(folderIndex))
                        directories[string.lower(folderName)] = folderName
                    end
                end
            end
        end
    end

    ZRZ._activeModMapDirectories = directories
    return directories
end

local function readMapDirectoryFromHeader(header, source)
    local mapFiles = header and header.mapFiles or nil
    if mapFiles and mapFiles.mapDirectoryName then
        return tostring(mapFiles.mapDirectoryName), source
    end
    return nil, nil
end

function ZRZ.resolveChunkMapDirectory(chunk)
    if not chunk then return nil, "none" end
    local ok, mapDirectory, mapSource = pcall(function()
        if chunk.getHeader then
            local header = chunk:getHeader()
            local directory, source = readMapDirectoryFromHeader(header, "getHeader")
            if directory then return directory, source end
        end
        if chunk.lotheader then
            local directory, source = readMapDirectoryFromHeader(chunk.lotheader, "lotheader")
            if directory then return directory, source end
        end
        return nil, "none"
    end)
    if ok and mapDirectory and mapDirectory ~= "" then return mapDirectory, mapSource end
    if ok then return nil, mapSource or "none" end
    return nil, "error"
end

function ZRZ.classifyChunkScope(chunk, options)
    local mapDirectory, mapSource = ZRZ.resolveChunkMapDirectory(chunk)
    if mapDirectory then
        local activeModMaps = ZRZ.getActiveModMapDirectories(false)
        if activeModMaps[string.lower(mapDirectory)] then
            return "modded", mapDirectory, mapSource
        end
        return "vanilla", mapDirectory, mapSource
    end
    return "unknown", "unknown", mapSource
end

function ZRZ.shouldManageChunk(chunk, options)
    local scope, label, mapSource = ZRZ.classifyChunkScope(chunk, options)
    if scope == "modded" then
        return options.applyToModMaps, scope, label, mapSource
    end
    if scope == "vanilla" then
        return options.applyToVanillaMaps, scope, label, mapSource
    end
    if scope == "unknown" and options.fallbackUnknownChunksAsModded then
        return options.applyToModMaps, scope, label, mapSource
    end
    return false, scope, label, mapSource
end

function ZRZ.log(level, message)
    print("[ZonesRefugioZ][" .. tostring(level or "INFO") .. "] " .. tostring(message))
end

function ZRZ.debug(message)
    local vars = SandboxVars and SandboxVars.ZonesRefugioZ
    if vars and vars.DebugMode == true then ZRZ.log("DEBUG", message) end
end

require "ZRZ_Constants"
require "ZRZ_Schema"
require "ZRZ_Geometry"
require "ZRZ_Resolver"
require "ZRZ_OutpostConstants"
require "ZRZ_OutpostSchema"
require "ZRZ_OutpostShared"
