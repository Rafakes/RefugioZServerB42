-- Applies FoodDrying's 6 per-category "days to dry" sandbox options to the
-- physical Drying Rack recipes' base time - one direct value per category
-- instead of a shared multiplier, since realistic drying time genuinely
-- differs a lot by food type (mushrooms dry fast, meat/fish take much
-- longer). Same technique as AcceleratedLeatherProcessing's
-- leatherDryingChange.lua (recipe:Load(name, "{ time = X, }") only touches
-- the time field, leaving inputs/outputs/itemMapper/etc. untouched) - but
-- these Drying Rack recipes are b42 Entity-system recipes (zombie.scripting.
-- entity.components.crafting.CraftRecipe, a different class from ALP's plain
-- craftRecipe), which ScriptManager only resolves under their fully
-- module-qualified name ("FoodDrying.DryMushrooms"), not the bare recipe
-- name ALP uses - confirmed via a failed bare lookup returning nil while the
-- qualified one worked.
local DAY_SECONDS = 86400

local recipeOptions = {
    DryMushrooms = { option = "DryingRackDaysMushrooms", default = 3 },
    DryFruit = { option = "DryingRackDaysFruit", default = 5 },
    DryBerries = { option = "DryingRackDaysBerries", default = 7 },
    DryVegetables = { option = "DryingRackDaysVegetables", default = 7 },
    DryFish = { option = "DryingRackDaysFish", default = 14 },
    DryMeat = { option = "DryingRackDaysMeat", default = 21 },
}

local function applyDryingRackSpeed()
    for recipeName, info in pairs(recipeOptions) do
        local days = info.default
        if SandboxVars.FoodDrying and SandboxVars.FoodDrying[info.option] then
            days = SandboxVars.FoodDrying[info.option]
        end

        local qualifiedName = "FoodDrying." .. recipeName
        local recipe = ScriptManager.instance:getCraftRecipe(qualifiedName)
        if recipe then
            local newTime = math.floor(days * DAY_SECONDS)
            recipe:Load(qualifiedName, "{ time = " .. tostring(newTime) .. ", }")
        end
    end
end

Events.OnInitGlobalModData.Add(applyDryingRackSpeed)
