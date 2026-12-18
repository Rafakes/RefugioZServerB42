if isClient() and not isServer() then return end

require "ZRZ_BundledZoneData"

local ZRZ = ZonesRefugioZ
if ZRZ._dataFilesLoaded then return end
ZRZ._dataFilesLoaded = true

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
        local prefix
        if type(key) == "number" then
            prefix = "[" .. tostring(key) .. "]"
        else
            prefix = "[" .. string.format("%q", tostring(key)) .. "]"
        end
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

local function readFileTable(path)
    local reader = getFileReader(path, false)
    if not reader then return nil, "file_not_found" end
    local content = readAll(reader)
    reader:close()
    if ZRZ.trim(content) == "" then return nil, "file_empty" end
    local result, err = ZRZ.parseSerializedTable(content)
    if result == nil then return nil, "parse_failed: " .. tostring(err) end
    if type(result) ~= "table" then return nil, "expected_table" end
    return result, nil
end

local function loadFileTable(path, fallback)
    local result, err = readFileTable(path)
    if result ~= nil then return result end
    if err ~= "file_not_found" then
        ZRZ.log("WARN", "Editable data load failed for " .. tostring(path) .. ": " .. tostring(err))
    end
    return fallback
end

local function saveFileTable(path, header, data)
    local writer = getFileWriter(path, true, false)
    if not writer then
        ZRZ.log("WARN", "Editable data save failed for " .. tostring(path))
        return false
    end
    writer:write("-- " .. header .. "\n")
    writer:write("return " .. serialize(data) .. "\n")
    writer:close()
    return true
end

local function normalizePresets(raw)
    local out = ZRZ.defaultLootPresets()
    for name, loot in pairs(type(raw) == "table" and raw or {}) do
        local rules = ZRZ.normalizeRules({ loot = ZRZ.deepCopy(loot) }, "neutral")
        out[ZRZ.trim(name, 64)] = ZRZ.deepCopy(rules.loot)
    end
    return out
end

local function normalizeTemplates(raw)
    local out = {}
    for name, template in pairs(type(raw) == "table" and raw or {}) do
        local templateName = ZRZ.trim(name, 64)
        local source = type(template) == "table" and template or {}
        local rawRules = source.rules
        if type(rawRules) ~= "table" then rawRules = source end
        local preset = ZRZ.arrayContains(ZRZ.PRESETS, source.preset) and source.preset or "neutral"
        out[templateName] = {
            enabled = source.enabled ~= false,
            preset = preset,
            priority = math.floor(ZRZ.clamp(source.priority, -1000000, 1000000, 0)),
            rules = ZRZ.normalizeRules(ZRZ.deepCopy(rawRules), preset),
        }
    end
    return out
end

local function normalizeZones(raw, strict)
    local out = {}
    for id, source in pairs(type(raw) == "table" and raw or {}) do
        local zone, err = ZRZ.normalizeZone(source, tostring(id))
        if zone then
            out[zone.id] = zone
        else
            local prefix = strict and "Invalid editable zone " or "Ignored invalid editable zone "
            ZRZ.log("WARN", prefix .. tostring(id) .. ": " .. tostring(err))
            if strict then return nil, "invalid_zone " .. tostring(id) .. ": " .. tostring(err) end
        end
    end
    return out, nil
end

local function countEntries(value)
    local count = 0
    for _ in pairs(value or {}) do count = count + 1 end
    return count
end

-- useBundled: a world with no saved zone data starts from the server's own
-- zones, presets and templates when its editable files are missing. Reloads
-- from the admin UI leave it off, so a missing file never swaps live data.
function ZRZ.LoadEditableData(targetState, replaceZones, useBundled)
    targetState = targetState or {}
    local bundled = useBundled == true
    targetState.lootPresets = normalizePresets(loadFileTable(ZRZ.EDITABLE_PRESETS_FILE,
        bundled and ZRZ.BUNDLED_LOOT_PRESETS or targetState.lootPresets or {}))
    targetState.templates = normalizeTemplates(loadFileTable(ZRZ.EDITABLE_TEMPLATES_FILE,
        bundled and ZRZ.BUNDLED_ZONE_TEMPLATES or targetState.templates or {}))
    local loadedZones = normalizeZones(loadFileTable(ZRZ.EDITABLE_ZONES_FILE,
        bundled and ZRZ.BUNDLED_ZONES or {}))
    if replaceZones == true then
        targetState.zones = loadedZones
    else
        for id, zone in pairs(loadedZones) do targetState.zones[id] = zone end
    end
    return targetState
end

-- Atomic live reload used by the admin UI. Zones are mandatory because they are
-- the primary editable dataset. Missing preset/template files keep their current
-- in-memory values, while malformed files abort the whole reload.
function ZRZ.ReloadEditableData(targetState)
    if not targetState then return false, "state_not_ready" end

    local rawZones, zonesErr = readFileTable(ZRZ.EDITABLE_ZONES_FILE)
    if rawZones == nil then
        return false, tostring(ZRZ.EDITABLE_ZONES_FILE) .. ": " .. tostring(zonesErr)
    end
    local loadedZones, normalizeErr = normalizeZones(rawZones, true)
    if not loadedZones then return false, normalizeErr end

    local rawPresets, presetsErr = readFileTable(ZRZ.EDITABLE_PRESETS_FILE)
    if rawPresets == nil and presetsErr ~= "file_not_found" then
        return false, tostring(ZRZ.EDITABLE_PRESETS_FILE) .. ": " .. tostring(presetsErr)
    end

    local rawTemplates, templatesErr = readFileTable(ZRZ.EDITABLE_TEMPLATES_FILE)
    if rawTemplates == nil and templatesErr ~= "file_not_found" then
        return false, tostring(ZRZ.EDITABLE_TEMPLATES_FILE) .. ": " .. tostring(templatesErr)
    end

    local loadedPresets = rawPresets and normalizePresets(rawPresets) or ZRZ.deepCopy(targetState.lootPresets or {})
    local loadedTemplates = rawTemplates and normalizeTemplates(rawTemplates) or ZRZ.deepCopy(targetState.templates or {})

    targetState.zones = loadedZones
    targetState.lootPresets = loadedPresets
    targetState.templates = loadedTemplates

    return true, {
        zones = countEntries(loadedZones),
        presets = countEntries(loadedPresets),
        templates = countEntries(loadedTemplates),
    }
end

function ZRZ.SaveEditableData(state)
    if not state then return false end
    local ok1 = saveFileTable(ZRZ.EDITABLE_PRESETS_FILE, "Zones Refugio Z loot presets", state.lootPresets or {})
    local ok2 = saveFileTable(ZRZ.EDITABLE_TEMPLATES_FILE, "Zones Refugio Z templates", state.templates or {})
    local ok3 = saveFileTable(ZRZ.EDITABLE_ZONES_FILE, "Zones Refugio Z zones", state.zones or {})
    return ok1 and ok2 and ok3
end

function ZRZ.SaveEditableZones(state)
    if not state then return false end
    return saveFileTable(ZRZ.EDITABLE_ZONES_FILE, "Zones Refugio Z zones", state.zones or {})
end

function ZRZ.SaveEditableTemplates(state)
    if not state then return false end
    return saveFileTable(ZRZ.EDITABLE_TEMPLATES_FILE, "Zones Refugio Z templates", state.templates or {})
end

-- Backups of the admin-edited zone data, in rotating slot files next to the
-- editable files (mod_storage/<mod>/ZonesRefugioZ_backup_<slot>.ini).
local function backupPath(slot)
    return "ZonesRefugioZ_backup_" .. tostring(math.floor(tonumber(slot) or 0)) .. ".ini"
end

function ZRZ.WriteBackupFile(slot, data)
    return saveFileTable(backupPath(slot), "Zones Refugio Z backup", data or {})
end

function ZRZ.ReadBackupFile(slot)
    return readFileTable(backupPath(slot))
end

function ZRZ.SaveEditablePresets(state)
    if not state then return false end
    return saveFileTable(ZRZ.EDITABLE_PRESETS_FILE, "Zones Refugio Z loot presets", state.lootPresets or {})
end
