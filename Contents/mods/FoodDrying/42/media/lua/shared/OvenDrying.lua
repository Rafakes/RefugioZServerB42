OvenDrying = {}

-- Public (not local) so compatibility-patch mods can add entries for
-- foods from other mods without editing this file directly.
OvenDrying.dryableTypes = {
    ["Base.MushroomGeneric1"] = "FoodDrying.DriedMushroomsA",
    ["Base.MushroomGeneric2"] = "FoodDrying.DriedMushroomsA",
    ["Base.MushroomGeneric3"] = "FoodDrying.DriedMushroomsB",
    ["Base.MushroomGeneric4"] = "FoodDrying.DriedMushroomsA",
    ["Base.MushroomGeneric5"] = "FoodDrying.DriedMushroomsB",
    ["Base.MushroomGeneric6"] = "FoodDrying.DriedMushroomsA",
    ["Base.MushroomGeneric7"] = "FoodDrying.DriedMushroomsA",
    ["Base.MushroomsButton"] = "FoodDrying.MushroomsButtonDried",
    ["Base.BeautyBerry"] = "FoodDrying.BeautyBerryDried",
    ["Base.BerryBlue"] = "FoodDrying.BerryBlueDried",
    ["Base.BerryBlack"] = "FoodDrying.BerryBlackDried",
    ["Base.WinterBerry"] = "FoodDrying.WinterBerryDried",
    ["Base.HollyBerry"] = "FoodDrying.HollyBerryDried",
    ["Base.BerryGeneric1"] = "FoodDrying.BerryGeneric1Dried",
    ["Base.BerryGeneric2"] = "FoodDrying.BerryGeneric2Dried",
    ["Base.BerryGeneric3"] = "FoodDrying.BerryGeneric3Dried",
    ["Base.BerryGeneric4"] = "FoodDrying.BerryGeneric4Dried",
    ["Base.BerryGeneric5"] = "FoodDrying.BerryGeneric5Dried",
    ["Base.BerryPoisonIvy"] = "FoodDrying.BerryPoisonIvyDried",
    ["Base.Strewberrie"] = "FoodDrying.StrewberrieDried",
    ["Base.Apple"] = "FoodDrying.AppleDried",
    ["Base.Banana"] = "FoodDrying.BananaDried",
    ["Base.Cherry"] = "FoodDrying.CherryDried",
    ["Base.Grapefruit"] = "FoodDrying.GrapefruitDried",
    ["Base.Grapes"] = "FoodDrying.GrapesDried",
    ["Base.Lemon"] = "FoodDrying.LemonDried",
    ["Base.Lime"] = "FoodDrying.LimeDried",
    ["Base.Mango"] = "FoodDrying.MangoDried",
    ["Base.Orange"] = "FoodDrying.OrangeDried",
    ["Base.Peach"] = "FoodDrying.PeachDried",
    ["Base.Pear"] = "FoodDrying.PearDried",
    ["Base.Pineapple"] = "FoodDrying.PineappleDried",
    ["Base.Tomato"] = "FoodDrying.TomatoDried",
    ["Base.BellPepper"] = "FoodDrying.BellPepperDried",
    ["Base.Carrots"] = "FoodDrying.CarrotsDried",
    ["Base.Onion"] = "FoodDrying.OnionDried",
    ["Base.Corn"] = "FoodDrying.CornDried",
    ["Base.RedRadish"] = "FoodDrying.RedRadishDried",
    ["Base.Broccoli"] = "FoodDrying.BroccoliDried",
    ["Base.Cauliflower"] = "FoodDrying.CauliflowerDried",
    ["Base.Kale"] = "FoodDrying.KaleDried",
    ["Base.Leek"] = "FoodDrying.LeekDried",
    ["Base.Eggplant"] = "FoodDrying.EggplantDried",
    ["Base.Greenpeas"] = "FoodDrying.GreenpeasDried",
    ["Base.Daikon"] = "FoodDrying.DaikonDried",
    ["Base.Edamame"] = "FoodDrying.EdamameDried",
    ["Base.Spinach"] = "FoodDrying.SpinachDried",
    ["Base.WheatSheaf"] = "Base.WheatSheafDried",
    ["Base.SunflowerHead"] = "Base.SunflowerHeadDried",
}

function OvenDrying.onContainerFilled(craftRecipeData, character)
    local items = craftRecipeData:getAllConsumedItems()
    local createdItems = craftRecipeData:getAllCreatedItems()

    if not items or not createdItems or createdItems:size() == 0 then
        return
    end

    local result = createdItems:get(0)
    local poisonData = {}

    for i = 0, items:size() - 1 do
        local item = items:get(i)
        local fullType = item:getFullType()

        if OvenDrying.dryableTypes[fullType] then
            local power = item:getPoisonPower()
            local detection = item:getPoisonDetectionLevel()
            local aged = item:getAge() / item:getOffAgeMax()
            local hungerChange = item:getHungerChange() or 0
            table.insert(poisonData, { rawType = fullType, driedType = OvenDrying.dryableTypes[fullType], power = power, detection = detection, agedRatio = aged, hungerChange = hungerChange })
        end
    end

    local modData = result:getModData()
    modData.poisonData = poisonData
    result:syncItemFields()
end

function OvenDrying.onContainerEmptied(craftRecipeData, character)
    local items = craftRecipeData:getAllConsumedItems()

    if not items or items:size() == 0 then
        return
    end

    local char = character or getPlayer()
    local container = items:get(0)
    local modData = container:getModData()
    local poisonData = modData.poisonData or {}
    local cooked = container:isCooked()

    for i = 1, #poisonData do
        local entry = poisonData[i]
        local outputType

        if cooked then
            outputType = entry.driedType
        else
            outputType = entry.rawType
        end

        local newItem = instanceItem(outputType)

        if not newItem then
            print("FOODDRYING ERROR: instanceItem() returned nil for outputType='" .. tostring(outputType) .. "' (cooked=" .. tostring(cooked) .. ", rawType='" .. tostring(entry.rawType) .. "', driedType='" .. tostring(entry.driedType) .. "')")
        else

        local ok, err = pcall(function()
            if entry.power and entry.power > 0 then
                newItem:setPoisonPower(entry.power)
                newItem:setPoisonDetectionLevel(entry.detection or 0)
            end

            if not cooked then
                newItem:setAge(newItem:getOffAgeMax() * entry.agedRatio)
            end
            newItem:setHungChange(entry.hungerChange or 0)
        end)
        if not ok then
            print("FOODDRYING WARNING: could not copy poison/age/hunger data onto '" .. tostring(outputType) .. "': " .. tostring(err))
        end

        char:getInventory():AddItem(newItem)
        sendAddItemToContainer(char:getInventory(), newItem)
        end
    end
end

function OvenDrying.onItemDried(item)
    local fullType = item:getFullType()

    if fullType == "FoodDrying.BakingTrayMushrooms" then
        item:setStaticModel("FoodDrying.BakingTrayMushroomsDried")
        item:setWorldStaticModel("FoodDrying.BakingTrayMushroomsDried")
        item:setName(getText("IGUI_FoodDrying_BakingTrayMushroomsDried"))
    elseif fullType == "FoodDrying.BakingTrayBerries" then
        item:setStaticModel("FoodDrying.BakingTrayBerriesDried")
        item:setWorldStaticModel("FoodDrying.BakingTrayBerriesDried")
        item:setName(getText("IGUI_FoodDrying_BakingTrayBerriesDried"))
    elseif fullType == "FoodDrying.BakingTrayFruit" then
        item:setStaticModel("FoodDrying.BakingTrayFruitDried")
        item:setWorldStaticModel("FoodDrying.BakingTrayFruitDried")
        item:setName(getText("IGUI_FoodDrying_BakingTrayFruitDried"))
    elseif fullType == "FoodDrying.BakingTrayVegetables" then
        item:setStaticModel("FoodDrying.BakingTrayVegetablesDried")
        item:setWorldStaticModel("FoodDrying.BakingTrayVegetablesDried")
        item:setName(getText("IGUI_FoodDrying_BakingTrayVegetablesDried"))
    elseif fullType == "FoodDrying.BakingTrayWheat" then
        item:setStaticModel("FoodDrying.BakingTrayWheatDried")
        item:setWorldStaticModel("FoodDrying.BakingTrayWheatDried")
        item:setName(getText("IGUI_FoodDrying_BakingTrayWheatDried"))
    elseif fullType == "FoodDrying.BakingTraySunflower" then
        item:setStaticModel("FoodDrying.BakingTraySunflowerDried")
        item:setWorldStaticModel("FoodDrying.BakingTraySunflowerDried")
        item:setName(getText("IGUI_FoodDrying_BakingTraySunflowerDried"))
    elseif fullType == "FoodDrying.SkewerMushrooms" then
        item:setStaticModel("FoodDrying.SkewerMushroomsDried")
        item:setWorldStaticModel("FoodDrying.SkewerMushroomsDried")
        item:setName(getText("IGUI_FoodDrying_SkewerMushroomsDried"))
    elseif fullType == "FoodDrying.SkewerBerries" then
        item:setStaticModel("FoodDrying.SkewerBerriesDried")
        item:setWorldStaticModel("FoodDrying.SkewerBerriesDried")
        item:setName(getText("IGUI_FoodDrying_SkewerBerriesDried"))
    elseif fullType == "FoodDrying.SkewerFruit" then
        item:setStaticModel("FoodDrying.SkewerFruitDried")
        item:setWorldStaticModel("FoodDrying.SkewerFruitDried")
        item:setName(getText("IGUI_FoodDrying_SkewerFruitDried"))
    elseif fullType == "FoodDrying.SkewerVegetables" then
        item:setStaticModel("FoodDrying.SkewerVegetablesDried")
        item:setWorldStaticModel("FoodDrying.SkewerVegetablesDried")
        item:setName(getText("IGUI_FoodDrying_SkewerVegetablesDried"))
    end
end