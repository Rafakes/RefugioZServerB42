if isClient() and not isServer() then return end

require "ZRZ_OutpostBundledDefaults"
require "ZRZ_OutpostLootDefaults"
require "ZRZ_OutpostProfileDefaults"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostDataFilesLoaded then return end
ZRZ._outpostDataFilesLoaded = true

local function serialize(value, indent)
    indent = indent or ""
    local valueType = type(value)
    if valueType == "nil" then return "nil" end
    if valueType == "number" or valueType == "boolean" then return tostring(value) end
    if valueType == "string" then return string.format("%q", value) end
    if valueType ~= "table" then return "nil" end

    local parts = { "{\n" }
    local nextIndent = indent .. "    "
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, key in ipairs(keys) do
        local prefix = type(key) == "number" and ("[" .. tostring(key) .. "]") or ("[" .. string.format("%q", tostring(key)) .. "]")
        parts[#parts + 1] = nextIndent .. prefix .. " = " .. serialize(value[key], nextIndent) .. ",\n"
    end
    parts[#parts + 1] = indent .. "}"
    return table.concat(parts)
end

local function readAll(reader)
    local lines = {}
    local line = reader:readLine()
    while line do
        lines[#lines + 1] = line
        line = reader:readLine()
    end
    return table.concat(lines, "\n")
end

local function loadFileTable(path, fallback)
    local reader = getFileReader(path, false)
    if not reader then return fallback, false end
    local content = readAll(reader)
    reader:close()
    if ZRZ.trim(content) == "" then return fallback, true end
    local result, err = ZRZ.parseSerializedTable(content)
    if type(result) ~= "table" then
        ZRZ.log("WARN", "Outpost editable data load failed for " .. tostring(path) .. ": " .. tostring(err))
        return fallback, true
    end
    return result, true
end

local function saveFileTable(path, header, data)
    local writer = getFileWriter(path, true, false)
    if not writer then
        ZRZ.log("WARN", "Outpost editable data save failed for " .. tostring(path))
        return false
    end
    writer:write("-- " .. header .. "\n")
    writer:write("return " .. serialize(data) .. "\n")
    writer:close()
    return true
end

local function normalizeDefinitions(raw)
    local out = {}
    for id, source in pairs(type(raw) == "table" and raw or {}) do
        local definition, err = ZRZ.normalizeOutpostDefinition(source, tostring(id))
        if definition then
            out[definition.id] = definition
        else
            ZRZ.log("WARN", "Ignored invalid editable outpost " .. tostring(id) .. ": " .. tostring(err))
        end
    end
    return out
end

local function countKeys(tbl)
    local count = 0
    for _ in pairs(type(tbl) == "table" and tbl or {}) do
        count = count + 1
    end
    return count
end

-- The writable Lua file stores saved category edits and local outpost profiles.
-- Merge missing shipped category templates after every read, rather than using
-- the writable file as their only source.  Existing administrator templates
-- always win; only absent defaults are supplied by the mod.
local function mergeBundledLootTemplates(lootProfiles)
    local merged = ZRZ.deepCopy(lootProfiles or {})
    for profileId, profile in pairs(ZRZ.BUNDLED_OUTPOST_LOOT_TEMPLATES or {}) do
        if merged[profileId] == nil then
            merged[profileId] = ZRZ.deepCopy(profile)
        end
    end
    return merged
end

-- Same for the shop templates of each category.
local function mergeBundledShopTemplates(shopProfiles)
    local merged = ZRZ.deepCopy(shopProfiles or {})
    for profileId, profile in pairs(ZRZ.BUNDLED_OUTPOST_SHOP_TEMPLATES or {}) do
        if merged[profileId] == nil then
            merged[profileId] = ZRZ.deepCopy(profile)
        end
    end
    return merged
end

-- Per-outpost profiles the server had edited away from their category's
-- template. They only fill a store whose editable file does not exist yet.
local function addBundledExtras(profiles, extras)
    for profileId, profile in pairs(extras or {}) do
        if profiles[profileId] == nil then
            profiles[profileId] = ZRZ.deepCopy(profile)
        end
    end
end

function ZRZ.LoadEditableOutpostData(targetState, replaceDefinitions, skipDefinitions)
    targetState = targetState or ZRZ.outpostRootDefaults()
    local typeProfiles, hasTypeProfiles = loadFileTable(ZRZ.EDITABLE_OUTPOST_TYPES_FILE, targetState.typeProfiles or ZRZ.defaultOutpostTypeProfiles())
    local lootProfiles, hasLootProfiles = loadFileTable(ZRZ.EDITABLE_OUTPOST_LOOT_FILE, targetState.lootProfiles or {})
    local shopProfiles, hasShopProfiles = loadFileTable(ZRZ.EDITABLE_OUTPOST_SHOPS_FILE, targetState.shopProfiles or {})

    targetState.typeProfiles = ZRZ.deepCopy(typeProfiles)
    targetState.lootProfiles = mergeBundledLootTemplates(lootProfiles)
    targetState.shopProfiles = mergeBundledShopTemplates(shopProfiles)

    local extras = ZRZ.BUNDLED_OUTPOST_EXTRA_PROFILES or {}
    if hasTypeProfiles ~= true then addBundledExtras(targetState.typeProfiles, extras.types) end
    if hasLootProfiles ~= true then addBundledExtras(targetState.lootProfiles, extras.loot) end
    if hasShopProfiles ~= true then addBundledExtras(targetState.shopProfiles, extras.shops) end

    -- ModData is the authoritative store for outpost definitions once it has
    -- persisted state (mirrors ZRZ_Server.lua's zone loading). Re-reading the
    -- editable file on every restart would resurrect an outpost that was
    -- deliberately removed in-game (via reloadEditableOutpostData) if a later
    -- file write ever failed or lagged behind. Callers pass skipDefinitions
    -- true for normal boots once ModData already owns the definitions list;
    -- the explicit "reloadEditableOutpostData" admin action still passes it
    -- false to intentionally re-import the file.
    if skipDefinitions ~= true then
        local rawDefinitions, hasDefinitionsFile = loadFileTable(ZRZ.EDITABLE_OUTPOSTS_FILE, {})
        local definitions = normalizeDefinitions(rawDefinitions)
        -- Once an editable definitions file exists, it is the administrator's
        -- complete list. Do not merge shipped entries back into it: doing so makes
        -- a deliberately removed outpost reappear after a restart. Bundled
        -- definitions are only used to seed a missing editable file on first run.
        if hasDefinitionsFile ~= true then
            definitions = type(ZRZ.BUNDLED_OUTPOST_DEFINITIONS) == "table"
                and normalizeDefinitions(ZRZ.BUNDLED_OUTPOST_DEFINITIONS)
                or {}
        end
        if replaceDefinitions == true then
            targetState.definitions = definitions
        else
            targetState.definitions = targetState.definitions or {}
            for id, definition in pairs(definitions) do
                targetState.definitions[id] = definition
            end
        end

        if hasDefinitionsFile ~= true and countKeys(definitions) > 0 then
            saveFileTable(ZRZ.EDITABLE_OUTPOSTS_FILE, "Zones Refugio Z outposts", definitions)
        end
    end
    if hasTypeProfiles ~= true then
        saveFileTable(ZRZ.EDITABLE_OUTPOST_TYPES_FILE, "Zones Refugio Z outpost type profiles", targetState.typeProfiles or {})
    end
    if hasLootProfiles ~= true then
        saveFileTable(ZRZ.EDITABLE_OUTPOST_LOOT_FILE, "Zones Refugio Z outpost loot profiles", targetState.lootProfiles or {})
    end
    if hasShopProfiles ~= true then
        saveFileTable(ZRZ.EDITABLE_OUTPOST_SHOPS_FILE, "Zones Refugio Z outpost shop profiles", targetState.shopProfiles or {})
    end
    return targetState
end

function ZRZ.SaveEditableOutpostData(state)
    if not state then return false end
    local ok1 = saveFileTable(ZRZ.EDITABLE_OUTPOSTS_FILE, "Zones Refugio Z outposts", state.definitions or {})
    local ok2 = saveFileTable(ZRZ.EDITABLE_OUTPOST_TYPES_FILE, "Zones Refugio Z outpost type profiles", state.typeProfiles or {})
    local ok3 = saveFileTable(ZRZ.EDITABLE_OUTPOST_LOOT_FILE, "Zones Refugio Z outpost loot profiles", state.lootProfiles or {})
    local ok4 = saveFileTable(ZRZ.EDITABLE_OUTPOST_SHOPS_FILE, "Zones Refugio Z outpost shop profiles", state.shopProfiles or {})
    return ok1 and ok2 and ok3 and ok4
end
