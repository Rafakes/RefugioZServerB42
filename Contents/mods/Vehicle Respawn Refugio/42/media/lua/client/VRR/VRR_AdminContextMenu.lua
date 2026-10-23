if isServer() then
    return
end

if not VRR then
    return
end

local Shared = VRR
local AdminMenu = Shared.AdminMenu or {}
Shared.AdminMenu = AdminMenu

local function isAdminToolsVisible(playerObj)
    if not playerObj then
        return false
    end

    local options = Shared.getOptions and Shared.getOptions() or nil
    if not options or not options.adminToolsEnabled then
        return false
    end

    if isAdmin and isAdmin() then
        return true
    end

    return Shared.isAdminPlayer(playerObj)
end

local function getContextSquare(worldObjects, playerObj)
    if worldObjects then
        for _, object in ipairs(worldObjects) do
            if object and object.getSquare then
                local square = object:getSquare()
                if square then
                    return square
                end
            end
        end
    end

    if playerObj and playerObj.getSquare then
        return playerObj:getSquare()
    end

    return nil
end

function AdminMenu.forceRespawnArea(playerObj, square)
    if not playerObj then
        return
    end

    local options = Shared.getOptions()
    local x = playerObj:getX()
    local y = playerObj:getY()
    local z = playerObj:getZ()
    if square then
        x = square:getX()
        y = square:getY()
        z = square:getZ()
    end

    sendClientCommand(playerObj, Shared.MOD_ID, Shared.COMMAND_FORCE_RESPAWN_AREA, {
        x = x,
        y = y,
        z = z,
        radius = options.adminForceRegionRadius,
        count = options.adminForceSpawnCount
    })
end

function AdminMenu.onFillWorldObjectContextMenu(playerNum, context, worldObjects, test)
    if test then
        return
    end

    local playerObj = getSpecificPlayer(playerNum)
    if not isAdminToolsVisible(playerObj) then
        return
    end

    local square = getContextSquare(worldObjects, playerObj)
    local rootOption = context:addOption(getText("ContextMenu_VRR_AdminRoot"), worldObjects, nil)
    local subMenu = context:getNew(context)
    context:addSubMenu(rootOption, subMenu)
    subMenu:addOption(getText("ContextMenu_VRR_ForceRespawnArea"), playerObj, AdminMenu.forceRespawnArea, square)
end

if Events.OnFillWorldObjectContextMenu then
    Events.OnFillWorldObjectContextMenu.Add(AdminMenu.onFillWorldObjectContextMenu)
end
