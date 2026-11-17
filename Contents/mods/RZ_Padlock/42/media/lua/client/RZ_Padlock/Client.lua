--[[ RZ_Padlock/Client.lua ----------------------------------------------------------------------

    Lado do jogador: menu de clique direito na porta, conversa com o servidor, pedir a senha,
    esconder o sprite da barricada e impedir a marreta em porta trancada.

    Fluxo de uma acao protegida (destrancar / trocar senha / remover):
        andar ate a porta -> "probe" -> servidor diz se ja conhece este jogador
            sim -> segue a acao
            nao -> janela de senha -> "auth" -> certo: segue a acao | errado: aviso na janela
]]

require "RZ_Padlock/Core"
require "TimedActions/WalkToTimedAction"

local P = RZPadlock
local M = P.MODULE

P.Client = P.Client or {}
local C = P.Client

-- Avisos -----------------------------------------------------------------------------------------

function C.notify(text, kind)
    if RZUI and RZUI.Toast and RZUI.Toast.show then
        RZUI.Toast.show(text, kind or "info")
        return
    end
    local p = getSpecificPlayer(0)
    if p then p:setHaloNote(text) end
end

local function errText(err)
    return getText("IGUI_RZPadlock_Err_" .. tostring(err or "cant"))
end

local function send(cmd, door, extra)
    local player = getSpecificPlayer(0)
    if not player or not door or not door:getSquare() then return end
    local args = P.doorArgs(door)
    if extra then for k, v in pairs(extra) do args[k] = v end end
    sendClientCommand(player, M, cmd, args)
end

-- Pedir senha ------------------------------------------------------------------------------------
-- mode "set" (definir: digitos visiveis) ou "enter" (digitar: digitos ocultos).
-- Com o RZ_UIKit usa a janela de teclado; sem ele, a caixa de texto do jogo.

function C.askCode(mode, door, onSubmit)
    if RZPadlock_CodeWindow then
        RZPadlock_CodeWindow.open(mode, door, onSubmit)
        return
    end
    local key = (mode == "set") and "IGUI_RZPadlock_PromptSet" or "IGUI_RZPadlock_PromptEnter"
    local prompt = getText(key, tostring(P.opt("MinDigits")), tostring(P.MAX_DIGITS))
    local w, h = 300, 180
    local core = getCore()
    local box = ISTextBox:new(math.floor((core:getScreenWidth() - w) / 2), math.floor((core:getScreenHeight() - h) / 2),
        w, h, prompt, "", nil, function(_, button)
            if button.internal ~= "OK" then return end
            local code = button.parent.entry:getText()
            if mode == "set" and not P.cleanCode(code) then
                C.notify(errText("code"), "bad")
                return
            end
            onSubmit(code)
        end, 0)
    box:initialise()
    box:addToUIManager()
    box:setOnlyNumbers(true)
end

local function closeCodeWindow()
    if RZPadlock_CodeWindow and RZPadlock_CodeWindow.current then
        RZPadlock_CodeWindow.current:close()
    end
end

-- Acoes ------------------------------------------------------------------------------------------

local function walkThen(playerNum, door, fn)
    local playerObj = getSpecificPlayer(playerNum)
    if not playerObj then return end
    ISTimedActionQueue.clear(playerObj)
    if AdjacentFreeTileFinder.isTileOrAdjacent(playerObj:getCurrentSquare(), door:getSquare()) then
        fn()
        return
    end
    local adjacent = AdjacentFreeTileFinder.FindWindowOrDoor(door:getSquare(), door, playerObj)
    if adjacent then
        local action = ISWalkToTimedAction:new(playerObj, adjacent)
        action:setOnComplete(fn)
        ISTimedActionQueue.add(action)
    end
end

function C.startInstall(playerNum, door)
    walkThen(playerNum, door, function()
        C.askCode("set", door, function(code) send("install", door, { code = code }) end)
    end)
end

function C.startLock(playerNum, door)
    walkThen(playerNum, door, function() send("lock", door) end)
end

--- purpose: "unlock" | "change" | "remove"
function C.startSecured(playerNum, door, purpose)
    walkThen(playerNum, door, function() send("probe", door, { purpose = purpose }) end)
end

local function proceed(purpose, door)
    if purpose == "unlock" then
        send("unlock", door)
    elseif purpose == "remove" then
        send("remove", door)
    elseif purpose == "change" then
        C.askCode("set", door, function(code) send("change", door, { code = code }) end)
    end
end

-- Respostas do servidor --------------------------------------------------------------------------

local pendingHides, pendingCount = {}, 0

local Reply = {}

function Reply.probe(a)
    local door = P.doorAt(a)
    if a.err or not door then
        C.notify(errText(a.err or "nodoor"), "bad")
        return
    end
    if a.ok then
        proceed(a.purpose, door)
    else
        C.askCode("enter", door, function(code) send("auth", door, { code = code, purpose = a.purpose }) end)
    end
end

function Reply.auth(a)
    local door = P.doorAt(a)
    if a.ok and door then
        closeCodeWindow()
        proceed(a.purpose, door)
        return
    end
    local text
    if a.err then
        text = errText(a.err)
    elseif a.wait then
        text = getText("IGUI_RZPadlock_Wait", tostring(a.wait))
    else
        text = getText("IGUI_RZPadlock_Wrong", tostring(a.left or 0))
    end
    local win = RZPadlock_CodeWindow and RZPadlock_CodeWindow.current
    if win and not a.err then
        win:setError(text)
    else
        closeCodeWindow()
        C.notify(text, "bad")
    end
    local p = getSpecificPlayer(0)
    if p then p:playSound("DoorIsLocked") end
end

local SOUND = { install = "LockDoor", lock = "LockDoor", unlock = "UnlockDoor", remove = "UnlockDoor" }

function Reply.done(a)
    if not a.ok then
        C.notify(errText(a.err), "bad")
        return
    end
    C.notify(getText("IGUI_RZPadlock_Done_" .. tostring(a.action)), "good")
    local p = getSpecificPlayer(0)
    if p and SOUND[a.action] then p:playSound(SOUND[a.action]) end
    if a.action == "install" or a.action == "remove" then
        local pdata = getPlayerData(0)
        if pdata and pdata.playerInventory then pdata.playerInventory:refreshBackpacks() end
    end
    C.rescanSoon()
end

function Reply.hide(a)
    local key = P.keyOf(a)
    if not pendingHides[key] then pendingCount = pendingCount + 1 end
    pendingHides[key] = { x = a.x, y = a.y, z = a.z, n = a.n, tries = 150 }
end

Events.OnServerCommand.Add(function(module, command, args)
    if module ~= M or type(args) ~= "table" then return end
    local fn = Reply[command]
    if fn then fn(args) end
end)

-- Menu de clique direito -------------------------------------------------------------------------

local function addTip(option, text)
    local tip = ISWorldObjectContextMenu.addToolTip()
    tip.description = text
    option.toolTip = tip
end

local function onFillMenu(playerNum, context, worldobjects, test)
    if test then return end
    local door = P.findDoor(worldobjects)
    if not door then return end
    local playerObj = getSpecificPlayer(playerNum)
    if not playerObj then return end

    local state = P.getState(door)
    if not state then
        local item = playerObj:getInventory():getFirstTypeRecurse(P.ITEM)
        if not item then return end
        local option = context:addOption(getText("ContextMenu_RZPadlock_Install"), playerNum, C.startInstall, door)
        option.iconTexture = item:getTex()
        if door:isBarricaded() then
            option.notAvailable = true
            addTip(option, errText("barricaded"))
        elseif P.opt("BlockCommercial") and P.isCommercialDoor(door)
               and not (P.opt("AdminBypass") and P.isAdmin(playerObj)) then
            option.notAvailable = true
            addTip(option, errText("commercial"))
        end
        return
    end

    if state == "locked" then
        -- a barricada invisivel e o cadeado: tirar as opcoes do jogo que passariam por cima dele
        context:removeOptionByName(getText("ContextMenu_Open_door"))
        context:removeOptionByName(getText("ContextMenu_Close_door"))
        context:removeOptionByName(getText("ContextMenu_LockDoor"))
        context:removeOptionByName(getText("ContextMenu_UnlockDoor"))
        context:removeOptionByName(getText("ContextMenu_Unbarricade"))
    end

    local parent = context:addOption(getText("ContextMenu_RZPadlock_Menu"))
    local owner = door:getModData().RZPL_Owner
    if owner then addTip(parent, getText("ContextMenu_RZPadlock_Owner", tostring(owner))) end
    local sub = ISContextMenu:getNew(context)
    context:addSubMenu(parent, sub)
    if state == "locked" then
        sub:addOption(getText("ContextMenu_RZPadlock_Unlock"), playerNum, C.startSecured, door, "unlock")
    else
        sub:addOption(getText("ContextMenu_RZPadlock_Lock"), playerNum, C.startLock, door)
    end
    sub:addOption(getText("ContextMenu_RZPadlock_Change"), playerNum, C.startSecured, door, "change")
    sub:addOption(getText("ContextMenu_RZPadlock_Remove"), playerNum, C.startSecured, door, "remove")
end
Events.OnFillWorldObjectContextMenu.Add(onFillMenu)

-- Esconder a barricada / lista de portas com cadeado ---------------------------------------------
-- A barricada chega do servidor com o sprite de chapa; cada cliente troca pelo tile invisivel.
-- C.doors (portas com cadeado perto do jogador) tambem alimenta o marcador (Marker.lua).

C.doors = {}

local SCAN_RADIUS = 16
local SCAN_TICKS = 60
local scanCounter = SCAN_TICKS

function C.rescanSoon() scanCounter = SCAN_TICKS - 10 end

local function treatDoor(door)
    if P.isLocked(door) then
        P.hideBarricadesFor(door)
        if P.opt("Indestructible") then P.setProtected(door, true) end
    end
end

local function scan()
    local doors = {}
    local playerObj = getSpecificPlayer(0)
    local cell = getCell()
    if playerObj and cell then
        local px, py, pz = math.floor(playerObj:getX()), math.floor(playerObj:getY()), math.floor(playerObj:getZ())
        for x = px - SCAN_RADIUS, px + SCAN_RADIUS do
            for y = py - SCAN_RADIUS, py + SCAN_RADIUS do
                local sq = cell:getGridSquare(x, y, pz)
                if sq then
                    local objs = sq:getObjects()
                    for i = 0, objs:size() - 1 do
                        local o = objs:get(i)
                        if P.isDoor(o) and P.hasPadlock(o) then
                            doors[#doors + 1] = o
                            treatDoor(o)
                        end
                    end
                end
            end
        end
    end
    C.doors = doors
end

Events.OnTick.Add(function()
    scanCounter = scanCounter + 1
    if scanCounter >= SCAN_TICKS then
        scanCounter = 0
        scan()
    end
    if pendingCount > 0 then
        for key, p in pairs(pendingHides) do
            local door = P.doorAt(p)
            local hidden = false
            if door and door:isBarricaded() then
                P.hideBarricadesFor(door)
                hidden = true
            end
            p.tries = p.tries - 1
            if hidden or p.tries <= 0 then
                pendingHides[key] = nil
                pendingCount = pendingCount - 1
            end
        end
    end
end)

-- Porta que entra na area carregada ja com cadeado (longe demais para a varredura acima).
Events.LoadGridsquare.Add(function(square)
    if not square then return end
    local objs = square:getObjects()
    for i = 0, objs:size() - 1 do
        local o = objs:get(i)
        if P.isDoor(o) and P.isLocked(o) then treatDoor(o) end
    end
end)

-- Marreta / desmontar ----------------------------------------------------------------------------

local function isProtected(obj)
    if not obj then return false end
    if P.isDoor(obj) then return P.isLocked(obj) end
    if instanceof(obj, "IsoBarricade") then
        for _, door in ipairs(C.doors) do
            if P.isLocked(door) and (door:getBarricadeOnSameSquare() == obj or door:getBarricadeOnOppositeSquare() == obj) then
                return true
            end
        end
    end
    return false
end

local originalCanDestroy = nil
Events.OnGameStart.Add(function()
    if not ISDestroyCursor or originalCanDestroy then return end
    originalCanDestroy = ISDestroyCursor.canDestroy
    ISDestroyCursor.canDestroy = function(self, object)
        if P.opt("Indestructible") and isProtected(object) then return false end
        return originalCanDestroy(self, object)
    end
end)
