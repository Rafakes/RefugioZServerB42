local ZRZ=ZonesRefugioZ
if ZRZ._schemaLoaded then return end
ZRZ._schemaLoaded=true
function ZRZ.validateRootState(value)
    if type(value)~="table" then return false,"root_not_table" end
    if value.schemaVersion and tonumber(value.schemaVersion)>ZRZ.SCHEMA_VERSION then return false,"future_schema" end
    if value.zones~=nil and type(value.zones)~="table" then return false,"zones_not_table" end
    return true
end

