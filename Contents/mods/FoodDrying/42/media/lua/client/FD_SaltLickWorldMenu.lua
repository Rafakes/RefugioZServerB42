require "TimedActions/FD_ISHarvestSaltLick"

-- Must match Mov_SaltLick's WorldObjectSprite (media/scripts/generated/items/moveable.txt is vanilla, not ours -
-- see gamefiles/media/scripts/generated/items/moveable.txt for the source of truth).
local SALTLICK_SPRITE = "location_farm_accesories_01_12"

local function onHarvestSaltLick(player, object)
    local playerObj = getSpecificPlayer(player)
    if not luautils.walkAdjObject(playerObj, object, true) then return end
    ISWorldObjectContextMenu.equip(playerObj, playerObj:getPrimaryHandItem(), FD_ISHarvestSaltLick.isValidTool, true, true)
    ISTimedActionQueue.add(FD_ISHarvestSaltLick:new(playerObj, object))
end

local function onFillWorldObjectContextMenu(player, context, worldobjects, test)
    local opts = SandboxVars.FoodDrying
    if opts and opts.SaltHarvestingEnabled == false then return end

    for _, v in ipairs(worldobjects) do
        local sprite = v:getSprite()
        if sprite and sprite:getName() == SALTLICK_SPRITE then
            if test then return ISWorldObjectContextMenu.setTest() end

            local playerObj = getSpecificPlayer(player)
            local option = context:addOption(getText("ContextMenu_FD_HarvestSaltLick"), player, onHarvestSaltLick, v)

            local hasTool = FD_ISHarvestSaltLick.isValidTool(playerObj:getPrimaryHandItem())
                or playerObj:getInventory():getFirstEvalRecurse(FD_ISHarvestSaltLick.isValidTool) ~= nil
            if not hasTool then
                option.notAvailable = true
                local toolTip = ISWorldObjectContextMenu.addToolTip()
                toolTip.description = getText("Tooltip_FD_HarvestSaltLick_NoTool")
                option.toolTip = toolTip
            end
            break
        end
    end
end

Events.OnFillWorldObjectContextMenu.Add(onFillWorldObjectContextMenu)
