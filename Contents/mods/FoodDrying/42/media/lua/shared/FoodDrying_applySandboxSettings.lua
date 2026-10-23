-- Applies FoodDrying.ShelfLifeMultiplier to dried food's DaysFresh/
-- DaysTotallyRotten. Always recomputed from this fixed base table (not from
-- the item's current, possibly already-multiplied value) - same technique
-- as DryingRackSpeed.lua's baseTimes, needed because this runs on every
-- OnInitGlobalModData (every load), and reading-then-multiplying the
-- current value would compound further on each subsequent load.
local baseShelfLife = {
    ["fooddrying:driedfruit"] = { fresh = 180, rotten = 365 },
    ["fooddrying:driedberries"] = { fresh = 180, rotten = 365 },
    ["fooddrying:driedmushrooms"] = { fresh = 180, rotten = 365 },
    ["fooddrying:driedvegetables"] = { fresh = 150, rotten = 300 },
    ["fooddrying:driedmeat"] = { fresh = 90, rotten = 240 },
    ["fooddrying:driedfish"] = { fresh = 120, rotten = 270 },
}

local function applyFoodDryingSandboxSettings()
    if not SandboxVars or not SandboxVars.FoodDrying then return end
    local multiplier = SandboxVars.FoodDrying.ShelfLifeMultiplier
    if not multiplier or multiplier == 1 then return end

    local scriptManager = getScriptManager()

    for tagName, base in pairs(baseShelfLife) do
        -- ItemTag.register() is NOT idempotent - calling it twice for the
        -- same tag throws "Tried to register duplicate object" (confirmed
        -- live). These tags are registered exactly once in registries.lua,
        -- so here we only need to look the already-registered tag up.
        local tag = ItemTag.get(ResourceLocation.of(tagName))
        local items = tag and scriptManager:getItemsTag(tag)
        if items then
            local newFresh = math.floor(base.fresh * multiplier)
            local newRotten = math.floor(base.rotten * multiplier)
            for i = 0, items:size() - 1 do
                local item = items:get(i)
                item:setDaysFresh(newFresh)
                item:setDaysTotallyRotten(newRotten)
            end
            print("FOODDRYING: Applied " .. multiplier .. "x shelf life to " .. items:size() .. " items tagged " .. tagName)
        end
    end
end

Events.OnInitGlobalModData.Add(applyFoodDryingSandboxSettings)
