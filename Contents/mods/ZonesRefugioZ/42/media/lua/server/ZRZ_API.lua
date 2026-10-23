if isClient() and not isServer() then return end

local ZRZ=ZonesRefugioZ
if ZRZ._apiLoaded then return end
ZRZ._apiLoaded=true
local S=ZRZ.Server
ZRZ.API=ZRZ.API or {}

function ZRZ.API.getZonesAt(x,y,z) return ZRZ.deepCopy(S.getZonesAt(x,y,z or 0)) end
function ZRZ.API.getEffectiveRulesAt(x,y,z)
    local out={}
    for _,group in ipairs(ZRZ.GROUPS) do
        local zone,rules=S.resolveGroup(x,y,z or 0,group)
        out[group]={zoneId=zone and zone.id or nil,rules=ZRZ.deepCopy(rules)}
    end
    return out
end
function ZRZ.API.getZonesBySource(source)
    local out={}; for _,zone in pairs(S.getZones()) do if zone.ownership and zone.ownership.source==source then out[#out+1]=ZRZ.deepCopy(zone) end end
    return out
end
function ZRZ.API.createZone(spec,source)
    if not S.isReady() then return nil,"not_ready" end
    spec=ZRZ.deepCopy(spec or {}); spec.ownership={source=ZRZ.trim(source or "api",64),createdBy="api"}
    local zone,err=ZRZ.normalizeZone(spec); if not zone then return nil,err end
    zone.revision=1; S.getState().zones[zone.id]=zone; S.persistAndSync("api_create",zone.id,zone.name); return zone.id
end
function ZRZ.API.createTemporaryZone(spec,ttl,source)
    spec=ZRZ.deepCopy(spec or {}); spec.lifecycle={persistent=false,expiresAt=getTimestampMs()+ZRZ.clamp(ttl,1,31536000,60)*1000}
    return ZRZ.API.createZone(spec,source)
end
function ZRZ.API.removeOwnedZone(id,source)
    local zone=S.getZones()[id]; if not zone then return false,"not_found" end
    if not zone.ownership or zone.ownership.source~=source then return false,"not_owner" end
    S.getState().zones[id]=nil; S.persistAndSync("api_remove",id,zone.name); return true
end
