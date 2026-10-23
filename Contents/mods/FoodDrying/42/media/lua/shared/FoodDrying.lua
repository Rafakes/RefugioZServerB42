FoodDrying = {}

function FoodDrying.SaltLickTest(item, character)
    local opts = SandboxVars.FoodDrying
    if not opts or opts.SaltHarvestingEnabled == nil then return true end
    return opts.SaltHarvestingEnabled
end

function FoodDrying.OvenDryingTest(item, character)
    local opts = SandboxVars.FoodDrying
    if not opts or opts.OvenDryingEnabled == nil then return true end
    return opts.OvenDryingEnabled
end

function FoodDrying.DryingRack_OnCreate(craftRecipeData, character)
    local consumed = craftRecipeData:getAllConsumedItems()
    local created = craftRecipeData:getAllCreatedItems()

    if not consumed or not created or consumed:size() == 0 or created:size() == 0 then
        return
    end

    -- Input is a single tagged variable block (no tools/extra slots),
    -- so consumed and created are always 1:1 in order.
    for i = 0, created:size() - 1 do
        local rawItem = consumed:get(i)
        local driedItem = created:get(i)

        driedItem:setHungChange(rawItem:getHungerChange())
        driedItem:setCalories(rawItem:getCalories())
        driedItem:setCarbohydrates(rawItem:getCarbohydrates())
        driedItem:setLipids(rawItem:getLipids())
        driedItem:setProteins(rawItem:getProteins())

        if rawItem:getPoisonPower() and rawItem:getPoisonPower() > 0 then
            driedItem:setPoisonPower(rawItem:getPoisonPower())
            driedItem:setPoisonDetectionLevel(rawItem:getPoisonDetectionLevel() or 0)
        end

        driedItem:syncItemFields()
    end
end
