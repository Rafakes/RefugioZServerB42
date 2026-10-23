local overlayMap = {}
overlayMap.VERSION = 1
overlayMap["zhb9_59"] = {{ name = "other", tiles = {"zhb9_64", "zhb9_62"} }}
overlayMap["zhb9_60"] = {{ name = "other", tiles = {"zhb9_63", "zhb9_61"} }}

if not TILEZED then
	getContainerOverlays():addOverlays(overlayMap)
end

return overlayMap
