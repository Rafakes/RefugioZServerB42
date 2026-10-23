local ZRZ=ZonesRefugioZ
if ZRZ._geometryLoaded then return end
ZRZ._geometryLoaded=true
function ZRZ.rectsOverlap(a,b)
    return not (a.x2<b.x1 or b.x2<a.x1 or a.y2<b.y1 or b.y2<a.y1 or (a.maxZ or 7)<(b.minZ or 0) or (b.maxZ or 7)<(a.minZ or 0))
end
function ZRZ.zonesOverlap(a,b)
    for _,ra in ipairs(a.areas or {}) do for _,rb in ipairs(b.areas or {}) do if ZRZ.rectsOverlap(ra,rb) then return true end end end
    return false
end

