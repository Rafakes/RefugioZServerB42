if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._configLoaded then return end
ZRZ._configLoaded = true
local S = ZRZ.Server

function ZRZ.ExportConfig()
    local state = S.getState()
    if not state or not ZRZ.SaveEditableData then return false, "state_not_ready" end
    local ok = ZRZ.SaveEditableData(state)
    if not ok then return false, "save_failed" end
    return true, table.concat({ ZRZ.EDITABLE_PRESETS_FILE, ZRZ.EDITABLE_TEMPLATES_FILE, ZRZ.EDITABLE_ZONES_FILE }, ", ")
end

function ZRZ.ImportConfig(replace)
    local state = S.getState()
    if not state or not ZRZ.LoadEditableData then return false, "state_not_ready" end
    ZRZ.LoadEditableData(state, replace == true)
    S.persistAndSync("import", nil, replace == true and "replace" or "merge")
    return true
end
