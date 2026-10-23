local WB_LOC_ID = "HM:WB_LegBag"

if not ItemBodyLocation.get(ResourceLocation.of(WB_LOC_ID)) then
    ItemBodyLocation.register(WB_LOC_ID)
    print("[WB] registries.lua registered body location: " .. WB_LOC_ID)
end
