require "NPCs/BodyLocations"

local group = BodyLocations.getGroup("Human")
local loc = ItemBodyLocation.get(ResourceLocation.of("HM:WB_LegBag"))

if loc and group:getLocation(loc) == nil then
    group:getOrCreateLocation(loc)
    print("[WB] WB_BodyLocations.lua: HM:WB_LegBag added to Human group")
end
