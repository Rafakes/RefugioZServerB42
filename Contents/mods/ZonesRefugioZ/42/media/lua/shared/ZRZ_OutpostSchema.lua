local ZRZ = ZonesRefugioZ
if ZRZ._outpostSchemaLoaded then return end
ZRZ._outpostSchemaLoaded = true

function ZRZ.validateOutpostRootState(value)
    if type(value) ~= "table" then return false, "root_not_table" end
    if value.schemaVersion and tonumber(value.schemaVersion) > ZRZ.OUTPOSTS_SCHEMA_VERSION then
        return false, "future_schema"
    end
    for _, key in ipairs({ "definitions", "outposts", "factionRuntime", "typeProfiles", "lootProfiles", "shopProfiles", "audit" }) do
        if value[key] ~= nil and type(value[key]) ~= "table" then
            return false, key .. "_not_table"
        end
    end
    return true
end
