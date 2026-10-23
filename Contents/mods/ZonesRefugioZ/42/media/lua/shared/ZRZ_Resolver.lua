local ZRZ=ZonesRefugioZ
if ZRZ._resolverLoaded then return end
ZRZ._resolverLoaded=true
function ZRZ.explainResolution(zones,x,y,z)
    local result={candidates={}}
    for _,zone in ipairs(ZRZ.getZonesAt(zones,x,y,z)) do result.candidates[#result.candidates+1]={id=zone.id,name=zone.name,priority=zone.priority,area=ZRZ.zoneArea(zone)} end
    for _,group in ipairs(ZRZ.GROUPS) do local zone=ZRZ.resolveGroup(zones,x,y,z,group); result[group]=zone and zone.id or nil end
    return result
end

