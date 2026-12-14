require "ISUI/Animal/ISAnimalContextMenu"
require "REFZ_CalmanteAnimal/Shared"
require "TimedActions/ISREFZCalmAnimal"

-- Adiciona "Aplicar calmante" no menu do animal (no mundo e no inventario).

local function findCalmItems(playerObj)
    local found = {}
    local inv = playerObj:getInventory()
    for _, fullType in ipairs(REFZCalm.ITEMS) do
        local item = inv:getFirstTypeRecurse(fullType)
        if item then
            local count = inv:getCountTypeRecurse(fullType)
            table.insert(found, { item = item, count = count })
        end
    end
    return found
end

local function onApplyCalm(playerObj, animal, item)
    if not playerObj or not animal or not item then return end
    ISWorldObjectContextMenu.transferIfNeeded(playerObj, item)
    if animal:isExistInTheWorld() and animal:getSquare() then
        animal:stopAllMovementNow()
        if not luautils.walkAdj(playerObj, animal:getSquare()) then return end
    end
    ISTimedActionQueue.add(ISREFZCalmAnimal:new(playerObj, animal, item))
end

local function addTooltip(option, text)
    local tooltip = ISWorldObjectContextMenu.addToolTip()
    tooltip.description = text
    option.toolTip = tooltip
end

local function addCalmOptions(playerObj, animal, menu)
    if not playerObj or not animal or not menu then return end
    local items = findCalmItems(playerObj)
    if #items == 0 then return end

    local parent = menu:addOption(getText("ContextMenu_REFZCalm_Apply"), nil, nil)
    parent.iconTexture = items[1].item:getTex()
    local stress = math.floor((animal:getStress() or 0) + 0.5)

    if not REFZCalm.isStressed(animal) then
        parent.notAvailable = true
        addTooltip(parent, getText("Tooltip_REFZCalm_NotStressed", tostring(stress), tostring(REFZCalm.getMinStress())))
        return
    end

    local sub = ISContextMenu:getNew(menu)
    menu:addSubMenu(parent, sub)
    for _, entry in ipairs(items) do
        local item = entry.item
        local label = item:getDisplayName() .. " (" .. tostring(entry.count) .. ")"
        local option = sub:addOption(label, playerObj, onApplyCalm, animal, item)
        option.iconTexture = item:getTex()
        local after = math.max(0, stress - REFZCalm.getReduction(item))
        addTooltip(option, getText("Tooltip_REFZCalm_Effect", tostring(stress), tostring(after)))
    end
end

-- Submenu do animal no mundo: o vanilla cria a opcao com onHighlightParams = { animal }.
local function lastOptionIndex(context)
    return (context.numOptions or (#context.options + 1)) - 1
end

local function findAnimalSubMenu(context, animal, firstIndex)
    for i = lastOptionIndex(context), firstIndex, -1 do
        local option = context.options[i]
        if option and option.subOption and option.onHighlightParams
                and option.onHighlightParams[1] == animal then
            return context:getSubMenu(option.subOption)
        end
    end
    return nil
end

local originalDoMenu = AnimalContextMenu.doMenu
AnimalContextMenu.doMenu = function(player, context, animal, test, ...)
    local firstIndex = lastOptionIndex(context) + 1
    local result = originalDoMenu(player, context, animal, test, ...)
    if test then return result end
    local ok, err = pcall(function()
        local subMenu = findAnimalSubMenu(context, animal, firstIndex)
        if subMenu then
            addCalmOptions(getSpecificPlayer(player), animal, subMenu)
        end
    end)
    if not ok then print("[REFZ_CalmanteAnimal] doMenu: " .. tostring(err)) end
    return result
end

-- Animal carregado no inventario (galinha, coelho, filhote...).
local originalDoInventoryMenu = AnimalContextMenu.doInventoryMenu
AnimalContextMenu.doInventoryMenu = function(player, context, animalInv, test, ...)
    local result = originalDoInventoryMenu(player, context, animalInv, test, ...)
    if test then return result end
    local ok, err = pcall(function()
        local animal = animalInv and animalInv:getAnimal()
        if animal then
            addCalmOptions(getSpecificPlayer(player), animal, context)
        end
    end)
    if not ok then print("[REFZ_CalmanteAnimal] doInventoryMenu: " .. tostring(err)) end
    return result
end
