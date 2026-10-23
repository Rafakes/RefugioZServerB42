local function extendCollectSeeds()
    local sm = getScriptManager()
    local recipe = sm:getCraftRecipe("CollectSeeds")
    if not recipe then return end

    local inputs = recipe:getInputs()
    for i = 0, inputs:size() - 1 do
        local input = inputs:get(i)
        if string.find(input:getOriginalLine(), "Base.Tomato") then
            inputs:remove(input)
            break
        end
    end

    -- itemMapper entries can't be cleared, so this uses a new mapper name
    -- ("veggieDried") instead of reusing vanilla's "veggie" one, to avoid
    -- duplicating entries in it. The output has to be repointed at the new
    -- mapper name too, or it stays wired to the now-unused "veggie" one.
    recipe:Load(recipe:getName(), [[{
        inputs
        {
            item 1 [Base.BellPepper;Base.Cucumber;Base.PepperHabanero;Base.PepperJalapeno;Base.Pumpkin;Base.Tomato;Base.Strewberrie;Base.Watermelon;Base.Zucchini;FoodDrying.TomatoDried;FoodDrying.BellPepperDried] flags[AllowRottenItem;ItemCount] mappers[veggieDried] mode:destroy,
        }
    }]])

    recipe:getOutputs():clear()
    recipe:Load(recipe:getName(), "{ outputs { item 1 mapper:veggieDried, } }")

    recipe:Load(recipe:getName(), [[{
        itemMapper veggieDried
        {
            Base.BellPepperSeed = Base.BellPepper,
            Base.CucumberSeed = Base.Cucumber,
            Base.HabaneroSeed = Base.PepperHabanero,
            Base.JalapenoSeed = Base.PepperJalapeno,
            Base.PumpkinSeed = Base.Pumpkin,
            Base.StrewberrieSeed = Base.Strewberrie,
            Base.TomatoSeed = Base.Tomato,
            Base.WatermelonSeed = Base.Watermelon,
            Base.ZucchiniSeed = Base.Zucchini,
            Base.TomatoSeed = FoodDrying.TomatoDried,
            Base.BellPepperSeed = FoodDrying.BellPepperDried,
        }
    }]])
end

-- OnInitWorld is client-only and OnGameBoot fires too early on the server
-- (before craft recipes are registered, so getCraftRecipe() returns nil and
-- the patch silently never applies there) - the resulting client/server
-- mismatch is what breaks this action in MP. OnInitGlobalModData fires on
-- both sides after scripts are loaded, same fix AcceleratedLeatherProcessing
-- already uses for the same kind of runtime recipe patch.
Events.OnInitGlobalModData.Add(extendCollectSeeds)
