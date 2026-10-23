if isServer() and not isClient() then return end

require "ISUI/ISWorldObjectContextMenu"
require "TimedActions/ISBaseTimedAction"
require "Vehicles/TimedActions/ISPathFindAction"
require "ZRZ_OutpostCreateDialog"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostContextMenuLoaded then return end
ZRZ._outpostContextMenuLoaded = true

local C = ZRZ.Outposts and ZRZ.Outposts.Client or nil

local function getLocalOutpostAtPlayer(playerObj)
    if not playerObj or not C or not C.getSnapshot then return nil, nil end
    local snapshot = C.getSnapshot()
    local definition = ZRZ.findOutpostDefinitionAt(snapshot.definitions or {}, playerObj:getX(), playerObj:getY(), playerObj:getZ())
    if not definition then return nil, nil end
    return definition, snapshot.outposts and snapshot.outposts[definition.id] or nil
end

local function onClaimOutpost(worldobjects, playerObj, definition)
    if not definition or not C or not C.sendRequest then return end
    if C.showHalo then
        C.showHalo("Req: faccao, area limpa, centro do posto e gerador ativo.", 255, 220, 120)
    end
    C.sendRequest("requestClaimOutpost", { outpostId = definition.id })
end

-- Admin claim: the server skips every requirement and runs the outpost
-- without a generator.
local function onAdminClaimOutpost(worldobjects, playerObj, definition)
    if not definition or not C or not C.sendRequest then return end
    C.sendRequest("requestClaimOutpost", { outpostId = definition.id, adminClaim = true })
end

local function onReplaceGenerator(worldobjects, playerObj, definition)
    if not definition or not C or not C.sendRequest then return end
    C.sendRequest("requestReplaceGenerator", { outpostId = definition.id })
end

local function onMaintainOutpost(worldobjects, playerObj, definition)
    if not definition or not C or not C.sendRequest then return end
    C.sendRequest("requestMaintainOutpost", { outpostId = definition.id })
end

local function onUpgradeOutpost(worldobjects, playerObj, definition)
    if not definition or not C or not C.sendRequest then return end
    C.sendRequest("requestUpgradeOutpostLevel", { outpostId = definition.id })
end

local function onContestBid(worldobjects, playerObj, definition, amount)
    if not definition or not C or not C.sendRequest then return end
    C.sendRequest("requestContestBid", { outpostId = definition.id, amount = amount or 100 })
end

local function onOpenOutpostPanel(worldobjects, playerObj, definition)
    if not definition or not ZRZ_OutpostWindow or not ZRZ_OutpostWindow.openForAccess then return end
    ZRZ_OutpostWindow.openForAccess(definition.id)
end

local function onOpenVisitorShop(worldobjects, playerObj, definition)
    if not definition or not ZRZ_OutpostWindow or not ZRZ_OutpostWindow.openVisitorShop then return end
    ZRZ_OutpostWindow.openVisitorShop(definition.id)
end

local function isAdminBypass(playerObj)
    if not playerObj then return false end
    local ok, result = pcall(function()
        return playerObj:isAccessLevel("admin") or playerObj:isAccessLevel("gm")
    end)
    if ok and result then return true end
    local okLevel, level = pcall(function() return string.lower(tostring(playerObj:getAccessLevel() or "")) end)
    return okLevel and (level == "admin" or level == "gm")
end

local function isOwnerFaction(snapshot, runtime)
    if not snapshot or not runtime or not runtime.ownerFactionId then return false end
    return tostring(snapshot.playerFactionId or "") ~= "" and tostring(snapshot.playerFactionId) == tostring(runtime.ownerFactionId)
end

local function isGeneratorObject(object)
    if not object then return false end
    local ok, result = pcall(function() return instanceof(object, "IsoGenerator") end)
    return ok and result == true
end

local function linkedOutpostForGenerator(snapshot, generator)
    if not snapshot or not generator then return nil, nil end
    local square = nil
    pcall(function() square = generator:getSquare() end)
    if not square then return nil, nil end
    local x, y, z = math.floor(square:getX()), math.floor(square:getY()), math.floor(square:getZ())
    for outpostId, runtime in pairs(snapshot.outposts or {}) do
        local linked = runtime and runtime.generator or nil
        if runtime and runtime.status == "owned" and runtime.ownerFactionId and linked and linked.linked == true
            and math.floor(tonumber(linked.x) or -10000001) == x
            and math.floor(tonumber(linked.y) or -10000001) == y
            and math.floor(tonumber(linked.z) or -10000001) == z
        then
            return tostring(outpostId), runtime
        end
    end
    return nil, nil
end

local function playerFromArgument(player)
    if type(player) == "number" then return getSpecificPlayer(player) end
    if player and player.getPlayerNum then return player end
    return nil
end

local function sendGeneratorToggleRequest(playerObj, outpostId, active)
    if not C or not C.sendRequest then return end
    C.sendRequest("requestSetOutpostGeneratorActive", {
        outpostId = outpostId,
        active = active,
    })
end

local function isPlayerAdjacentToSquare(playerObj, square)
    if not playerObj or not square then return false end
    local playerSquare = nil
    pcall(function() playerSquare = playerObj:getSquare() end)
    if not playerSquare then return false end
    local diffX = math.abs(square:getX() + 0.5 - playerObj:getX())
    local diffY = math.abs(square:getY() + 0.5 - playerObj:getY())
    local okReach, reachable = pcall(function() return playerSquare:canReachTo(square) end)
    return diffX <= 1.6 and diffY <= 1.6 and okReach and reachable == true
end

-- Walk the player up to the generator, then send the request once they
-- arrive.  Do not queue vanilla's ISActivateGenerator: its waitToStart()
-- relies on character:shouldBeTurning(), a known B42 check that can get
-- stuck returning true forever, leaving the action permanently pending.
-- The server independently re-checks faction ownership, the linked object
-- and a 3-tile distance before applying the change.
local function queueGeneratorToggleRequest(playerObj, generator, outpostId, active)
    if not playerObj or not generator then return end
    local square = nil
    pcall(function() square = generator:getSquare() end)
    if square and isPlayerAdjacentToSquare(playerObj, square) then
        sendGeneratorToggleRequest(playerObj, outpostId, active)
        return
    end
    -- Mirrors vanilla's luautils.walkAdj default: clicking this option takes
    -- priority over whatever else was queued, same as the original handler.
    ISTimedActionQueue.clear(playerObj)
    local action = ISPathFindAction:pathAdjacentToMultiTileObject(playerObj, generator, false)
    if not action then
        if C and C.showHalo then
            C.showHalo("Nao foi possivel alcancar o gerador.", 255, 90, 90)
        end
        return
    end
    action:setOnComplete(sendGeneratorToggleRequest, playerObj, outpostId, active)
    ISTimedActionQueue.add(action)
end

local originalOnActivateGenerator = ISWorldObjectContextMenu.onActivateGenerator
if originalOnActivateGenerator then
    ISWorldObjectContextMenu.onActivateGenerator = function(worldobjects, enable, generator, player)
        local snapshot = C and C.getSnapshot and C.getSnapshot() or {}
        local outpostId, runtime = linkedOutpostForGenerator(snapshot, generator)
        if outpostId and runtime then
            local playerObj = playerFromArgument(player)
            if not isOwnerFaction(snapshot, runtime) and not isAdminBypass(playerObj) then
                if C and C.showHalo then
                    C.showHalo("Somente a faccao dona pode controlar este gerador.", 255, 90, 90)
                end
                return
            end
            queueGeneratorToggleRequest(playerObj, generator, outpostId, enable == true)
            return
        end
        return originalOnActivateGenerator(worldobjects, enable, generator, player)
    end
end

local function removeOptionAt(menu, index)
    if not menu or not menu.options or not menu.options[index] then return end
    if menu.optionPool then table.insert(menu.optionPool, menu.options[index]) end
    table.remove(menu.options, index)
    for current, option in ipairs(menu.options) do option.id = current end
    menu.numOptions = #menu.options + 1
    if menu.calcHeight then menu:calcHeight() end
    if menu.calcWidth and menu.setWidth then menu:setWidth(menu:calcWidth()) end
end

local function optionGeneratorObject(option)
    if not option then return nil end
    if isGeneratorObject(option.target) then return option.target end
    for index = 1, 10 do
        local value = option["param" .. tostring(index)]
        if isGeneratorObject(value) then return value end
    end
    return nil
end

local function suppressUnauthorizedGeneratorInteractions(menu, snapshot)
    if not menu or not menu.options then return false end
    local removedAny = false
    for index = #menu.options, 1, -1 do
        local option = menu.options[index]
        local removedFromSubMenu = false
        if option and option.subOption and menu.getSubMenu then
            local ok, subMenu = pcall(function() return menu:getSubMenu(option.subOption) end)
            if ok and subMenu then removedFromSubMenu = suppressUnauthorizedGeneratorInteractions(subMenu, snapshot) end
        end
        local generator = optionGeneratorObject(option)
        if removedFromSubMenu then
            removeOptionAt(menu, index)
            removedAny = true
        elseif generator then
            local _, runtime = linkedOutpostForGenerator(snapshot, generator)
            if runtime and not isOwnerFaction(snapshot, runtime) then
                removeOptionAt(menu, index)
                removedAny = true
            end
        end
    end
    return removedAny
end

local function clickedSquareFrom(worldobjects)
    if not worldobjects then return nil end
    for _, obj in ipairs(worldobjects) do
        local okSquare, square = pcall(function() return obj and obj.getSquare and obj:getSquare() end)
        if okSquare and square then return square end
    end
    return nil
end

local function onCreateOutpostHere(worldobjects, playerObj, square)
    if not square or not ZRZ_OutpostCreateDialog or not ZRZ_OutpostCreateDialog.open then return end
    ZRZ_OutpostCreateDialog.open(square)
end

local function addCreateOutpostOption(context, worldobjects, playerObj, snapshot)
    local square = clickedSquareFrom(worldobjects)
    if not square then return end
    local existing = ZRZ.findOutpostDefinitionAt(snapshot.definitions or {}, square:getX(), square:getY(), square:getZ())
    if existing then return end
    context:addOption("Criar Posto Avancado Aqui", worldobjects, onCreateOutpostHere, playerObj, square)
end

local function onFillWorldObjectContextMenu(playerIndex, context, worldobjects, test)
    if test then return end
    local playerObj = getSpecificPlayer(playerIndex)
    if not playerObj then return end

    local snapshot = C and C.getSnapshot and C.getSnapshot() or {}
    if not isAdminBypass(playerObj) then
        suppressUnauthorizedGeneratorInteractions(context, snapshot)
    end

    if isAdminBypass(playerObj) then
        addCreateOutpostOption(context, worldobjects, playerObj, snapshot)
    end

    local definition, runtime = getLocalOutpostAtPlayer(playerObj)
    if not definition then
        if C and C.sendRequest then C.sendRequest("requestLocalContext", {}) end
        return
    end

    if isAdminBypass(playerObj) and runtime and runtime.status == "free" then
        local option = context:addOption(getText("UI_ZRZ_OPM_CtxAdminClaim", tostring(definition.name)), worldobjects, onAdminClaimOutpost, playerObj, definition)
        local tooltip = ISWorldObjectContextMenu.addToolTip()
        tooltip.description = getText("UI_ZRZ_OPM_CtxAdminClaimTip")
        option.toolTip = tooltip
    end

    if isAdminBypass(playerObj) or isOwnerFaction(snapshot, runtime) then
        context:addOption("Gerenciar Posto Avancado: " .. tostring(definition.name), worldobjects, onOpenOutpostPanel, playerObj, definition)
        return
    end

    if runtime and runtime.status == "free" then
        context:addOption("Reivindicar Posto Avancado: " .. tostring(definition.name), worldobjects, onClaimOutpost, playerObj, definition)
        return
    end

    -- When the server sells through a hired keeper, the counter is the
    -- person, not the ground: the option moves onto their own menu
    -- (ZRZ_OutpostNPCClient) and the server refuses purchases made without
    -- them anyway.
    if ZRZ.Outposts.NPC and ZRZ.getOutpostNPCOptions then
        local okOptions, npcOptions = pcall(ZRZ.getOutpostNPCOptions)
        if okOptions and npcOptions and npcOptions.requiredForShop and ZRZ.Outposts.NPC.available
            and ZRZ.Outposts.NPC.available() then
            return
        end
    end

    context:addOption("Acessar Loja Local: " .. tostring(definition.name), worldobjects, onOpenVisitorShop, playerObj, definition)
end

Events.OnFillWorldObjectContextMenu.Add(onFillWorldObjectContextMenu)



