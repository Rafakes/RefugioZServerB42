-- Zones Refugio Z: the outpost keeper, client half.
--
-- Two places to click:
--   * the keeper themself -- "Loja do Posto" opens the store the outpost
--     already has, once the server says they are willing to serve;
--   * the ground inside an outpost your faction owns -- hire or dismiss.
--
-- Hiring asks first who comes: man, woman or either, and a name (blank:
-- NPCZ rolls one) -- ZRZ_OutpostHireDialog below.
--
-- The panel and the shop are the existing ones; this file only adds the
-- doors into them. With the NPCZ mod absent nothing here draws anything.

if isServer() and not isClient() then return end

require "ZRZ_OutpostNPCShared"
require "ISUI/ISModalDialog"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostNPCClientLoaded then return end
ZRZ._outpostNPCClientLoaded = true

local N = ZRZ.Outposts.NPC
local MODULE = ZRZ.OUTPOSTS_NPC_MODULE
local wired = false

local function client()
    return ZRZ.Outposts and ZRZ.Outposts.Client or nil
end

local function say(text, r, g, b)
    local C = client()
    if C and C.showHalo then
        C.showHalo(tostring(text), r or 255, g or 220, b or 150)
        return
    end
    if NPCZ and NPCZ.Client and NPCZ.Client.receive then
        NPCZ.Client.receive("toast", { text = tostring(text), r = r, g = g, b = b })
    end
end

local function send(command, args)
    if isClient and isClient() and sendClientCommand then
        sendClientCommand(MODULE, command, args or {})
        return
    end
    -- Single player: the server half is in this same process.
    if triggerEvent then
        local player = getSpecificPlayer and getSpecificPlayer(0)
        if player then pcall(triggerEvent, "OnClientCommand", MODULE, command, player, args or {}) end
    end
end

local function snapshot()
    local C = client()
    if C == nil or C.getSnapshot == nil then return {} end
    return C.getSnapshot() or {}
end

local function outpostAt(playerObj)
    local snap = snapshot()
    local definition = ZRZ.findOutpostDefinitionAt(snap.definitions or {},
        playerObj:getX(), playerObj:getY(), playerObj:getZ())
    if definition == nil then return nil, nil, snap end
    return definition, (snap.outposts or {})[definition.id], snap
end

local function ownsOutpost(snap, runtime)
    if snap == nil or runtime == nil or runtime.ownerFactionId == nil then return false end
    local mine = tostring(snap.playerFactionId or "")
    return mine ~= "" and mine == tostring(runtime.ownerFactionId)
end

-- --------------------------------------------------------- the keeper

local function onOpenShop(_, playerObj, npc)
    if NPCZ == nil or NPCZ.Client == nil then return end
    NPCZ.Client.action(npc.stamp.id, "outpostShop", {})
end

-- Which outpost this person keeps. The snapshot knows, but a player can
-- walk up to somebody before the first sync arrives, so the owner key
-- stamped on the body is the fallback -- it is always there.
local function outpostIdOf(npc)
    local fromSummary = npc.summary and npc.summary.meta and npc.summary.meta.outpostId
    if fromSummary ~= nil then return tostring(fromSummary) end
    local owner = npc.stamp and npc.stamp.owner
    if owner == nil then return nil end
    return N.outpostIdFromOwner(owner)
end

local function onKeeperMenu(submenu, playerObj, npc)
    local outpostId = outpostIdOf(npc)
    if outpostId == nil then return end
    -- The mercenary guards; the shop is the keeper's.
    if N.kindOf(npc.summary or npc.stamp) == N.KIND_MERC then return end
    local snap = snapshot()
    local definition = (snap.definitions or {})[tostring(outpostId)]
    local name = definition and definition.name or "Posto"
    local option = submenu:addOption("Loja do Posto: " .. tostring(name), nil, onOpenShop, playerObj, npc)
    -- The keeper's main service: NPCZ's visitor window shows it as the big
    -- button (NPCZ_21_Menu.actionsFor).
    if type(option) == "table" then
        option.npczFeatured = true
        option.npczHint = "Compre e venda com o posto " .. tostring(name) .. "."
    end
end

-- The server's answer to "will you serve me".
local function onActionResult(result)
    if result == nil or result.action ~= "outpostShop" then return end
    if result.ok ~= true then
        say(N.reasonText(result.code), 255, 180, 120)
        return
    end

    local outpostId = tostring(result.code or "")
    if outpostId == "" or ZRZ_OutpostWindow == nil then return end

    local snap = snapshot()
    local runtime = (snap.outposts or {})[outpostId]
    if ownsOutpost(snap, runtime) and ZRZ_OutpostWindow.openForAccess then
        ZRZ_OutpostWindow.openForAccess(outpostId)
    elseif ZRZ_OutpostWindow.openVisitorShop then
        ZRZ_OutpostWindow.openVisitorShop(outpostId)
    end
end

-- ------------------------------------------------------- hire / dismiss

local function onHire(_, playerObj, definition, kind)
    if N.requestHire then N.requestHire(definition.id, kind) end
end

-- Dismissing cannot be undone (the fee is not refunded): asked first, with
-- the same wording as the manager window.
local function onDismiss(_, playerObj, definition, kind)
    local hired = N.clientHired and N.clientHired(definition.id, kind) or nil
    local name = tostring(hired and hired.name or "?")
    local modal = ISModalDialog:new(0, 0, 440, 160, getText("UI_ZRZ_OPM_ConfirmDismiss", name), true, nil,
        function(_, button)
            if button and button.internal == "YES" then
                send("requestDismissOutpostNPC", { outpostId = definition.id, kind = kind })
            end
        end)
    modal:setX(math.floor((getCore():getScreenWidth() - modal:getWidth()) / 2))
    modal:setY(math.floor((getCore():getScreenHeight() - modal:getHeight()) / 2))
    modal:initialise()
    modal:addToUIManager()
end

-- The live person of this kind at this outpost, as NPCZ last synced it.
-- Dead and gone records stay in the sync for a while; they do not count.
function N.clientHired(outpostId, kind)
    if NPCZ == nil or NPCZ.Client == nil or NPCZ.Client.forOwner == nil then return nil end
    for _, summary in pairs(NPCZ.Client.forOwner(N.keyFor(outpostId, kind))) do
        if summary.state ~= "dead" and summary.state ~= "gone" then return summary end
    end
    return nil
end

-- Hire / dismiss requests for the manager window. Hiring opens the dialog
-- first; the dialog sends. female: true / false / nil (either).
N.sendHire = function(outpostId, kind, female, name)
    send("requestHireOutpostNPC", { outpostId = outpostId, kind = kind, female = female, name = name })
end
N.requestHire = function(outpostId, kind)
    if ZRZ_OutpostHireDialog then ZRZ_OutpostHireDialog.open(outpostId, kind) end
end
N.requestDismiss = function(outpostId, kind) send("requestDismissOutpostNPC", { outpostId = outpostId, kind = kind }) end
-- Where they walk: a rect inside the outpost, or nil for the whole outpost.
N.requestWalk = function(outpostId, kind, rect)
    send("requestSetOutpostNPCWalk", { outpostId = outpostId, kind = kind, rect = rect })
end

local HIRE_TEXT = {
    keeper = "UI_ZRZ_OPM_CtxHireKeeper",
    merc = "UI_ZRZ_OPM_CtxHireMerc",
    clerk = "UI_ZRZ_OPM_CtxHireClerk",
}

local function onFillGroundMenu(playerIndex, context, worldobjects, test)
    if test then return end
    if not N.clientAvailable() then return end

    local playerObj = getSpecificPlayer(playerIndex)
    if playerObj == nil then return end

    local definition, runtime, snap = outpostAt(playerObj)
    if definition == nil or runtime == nil then return end
    if not ownsOutpost(snap, runtime) then return end
    if runtime.status ~= "owned" then return end

    local options = ZRZ.getOutpostNPCOptions()
    for _, kind in ipairs(N.KINDS) do
        local hired = N.clientHired(definition.id, kind)
        if hired == nil then
            context:addOption(getText(HIRE_TEXT[kind], (N.costsOf(options, kind))),
                worldobjects, onHire, playerObj, definition, kind)
        else
            -- How they are doing is in the manager window and the NPC's own
            -- panel; the menu only hires and dismisses.
            context:addOption(getText("UI_ZRZ_OPM_CtxDismiss", tostring(hired.name)),
                worldobjects, onDismiss, playerObj, definition, kind)
        end
    end
end

-- ------------------------------------------------------- hire dialog
--
-- Who is hired: man, woman or either (the default), and a name. Laid out
-- like the manager window (UI_PADRAO.md): vanilla ISCollapsableWindow, 4 px
-- grid, one accent. The server checks everything again and cleans the name.

local FONT = UIFont.Small
local HGT = getTextManager():getFontHeight(FONT)
local D_PAD = 12
local D_GAP = 12
local D_BTN_H = 28
local D_BTN_GAP = 4
local D_WIDTH = 360
local D_LINE_H = math.ceil((HGT + 4) / 4) * 4
local NAME_MAX = 30

local D_TEXT = { r = 1.0, g = 1.0, b = 1.0 }
local D_LABEL = { r = 0.7, g = 0.7, b = 0.7 }
local D_ON = { r = 0.95, g = 0.5, b = 0.1, a = 0.45 }
local D_ON_HOVER = { r = 0.95, g = 0.5, b = 0.1, a = 0.55 }
local D_OFF = { r = 0, g = 0, b = 0, a = 1 }
local D_OFF_HOVER = { r = 0.3, g = 0.3, b = 0.3, a = 1 }

local KIND_TITLE = {
    keeper = "UI_ZRZ_OPM_Keeper",
    merc = "UI_ZRZ_OPM_Merc",
    clerk = "UI_ZRZ_OPM_Clerk",
}

-- The three sex choices: the button's text and what goes on the wire.
local SEXES = {
    { key = "UI_ZRZ_Hire_Male", female = false },
    { key = "UI_ZRZ_Hire_Female", female = true },
    { key = "UI_ZRZ_Hire_Either", female = nil },
}

ZRZ_OutpostHireDialog = ISCollapsableWindow:derive("ZRZ_OutpostHireDialog")

function ZRZ_OutpostHireDialog:new(outpostId, kind)
    local o = ISCollapsableWindow:new(0, 0, D_WIDTH, 100)
    setmetatable(o, self)
    self.__index = self
    o.outpostId = tostring(outpostId)
    o.kind = N.normalizeKind(kind)
    o.sex = 3
    o.title = getText("UI_ZRZ_Hire_Title", getText(KIND_TITLE[o.kind]))
    o.resizable = false
    return o
end

function ZRZ_OutpostHireDialog:createChildren()
    ISCollapsableWindow.createChildren(self)
    local innerW = self.width - D_PAD * 2
    local y = self:titleBarHeight() + D_PAD

    self.sexLabelY = y
    y = y + D_LINE_H
    self.sexButtons = {}
    local third = math.floor((innerW - D_BTN_GAP * 2) / 3)
    for index, sex in ipairs(SEXES) do
        local x = D_PAD + (index - 1) * (third + D_BTN_GAP)
        local w = index == #SEXES and (innerW - (third + D_BTN_GAP) * 2) or third
        local b = ISButton:new(x, y, w, D_BTN_H, getText(sex.key), self, ZRZ_OutpostHireDialog.onSex)
        b.internal = index
        b:initialise()
        b:instantiate()
        self:addChild(b)
        self.sexButtons[index] = b
    end
    y = y + D_BTN_H + D_GAP

    self.nameLabelY = y
    y = y + D_LINE_H
    self.nameEntry = ISTextEntryBox:new("", D_PAD, y, innerW, D_BTN_H)
    self.nameEntry:initialise()
    self.nameEntry:instantiate()
    self.nameEntry:setMaxTextLength(NAME_MAX)
    self:addChild(self.nameEntry)
    y = y + D_BTN_H + D_BTN_GAP
    self.hintY = y
    y = y + D_LINE_H + D_GAP

    local half = math.floor((innerW - D_BTN_GAP) / 2)
    local cost = N.costsOf(ZRZ.getOutpostNPCOptions(), self.kind)
    self.hireButton = ISButton:new(D_PAD, y, half, D_BTN_H, getText("UI_ZRZ_OPM_Hire", tostring(cost)), self,
        ZRZ_OutpostHireDialog.onConfirm)
    self.hireButton:initialise()
    self.hireButton:instantiate()
    self:addChild(self.hireButton)
    self.cancelButton = ISButton:new(D_PAD + half + D_BTN_GAP, y, innerW - half - D_BTN_GAP, D_BTN_H,
        getText("UI_Cancel"), self, ZRZ_OutpostHireDialog.close)
    self.cancelButton:initialise()
    self.cancelButton:instantiate()
    self:addChild(self.cancelButton)
    y = y + D_BTN_H + D_PAD

    self:setHeight(y)
    self:paintSex()
end

function ZRZ_OutpostHireDialog:paintSex()
    for index, b in ipairs(self.sexButtons) do
        local on = index == self.sex
        b.backgroundColor = on and D_ON or D_OFF
        b.backgroundColorMouseOver = on and D_ON_HOVER or D_OFF_HOVER
    end
end

function ZRZ_OutpostHireDialog:onSex(button)
    self.sex = button.internal
    self:paintSex()
end

function ZRZ_OutpostHireDialog:onConfirm()
    local name = tostring(self.nameEntry:getText() or "")
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    N.sendHire(self.outpostId, self.kind, SEXES[self.sex].female, name ~= "" and name or nil)
    self:close()
end

function ZRZ_OutpostHireDialog:render()
    ISCollapsableWindow.render(self)
    if self.isCollapsed then return end
    self:drawText(getText("UI_ZRZ_Hire_Sex"), D_PAD, self.sexLabelY, D_TEXT.r, D_TEXT.g, D_TEXT.b, 1, FONT)
    self:drawText(getText("UI_ZRZ_Hire_Name"), D_PAD, self.nameLabelY, D_TEXT.r, D_TEXT.g, D_TEXT.b, 1, FONT)
    self:drawText(getText("UI_ZRZ_Hire_NameHint"), D_PAD, self.hintY, D_LABEL.r, D_LABEL.g, D_LABEL.b, 1, FONT)
end

function ZRZ_OutpostHireDialog:close()
    if ZRZ_OutpostHireDialog.instance == self then ZRZ_OutpostHireDialog.instance = nil end
    self:setVisible(false)
    self:removeFromUIManager()
end

-- One dialog at a time: opening another replaces it.
function ZRZ_OutpostHireDialog.open(outpostId, kind)
    if outpostId == nil then return end
    local current = ZRZ_OutpostHireDialog.instance
    if current then current:close() end
    local dialog = ZRZ_OutpostHireDialog:new(outpostId, kind)
    dialog:initialise()
    dialog:addToUIManager()
    dialog:setX(math.floor((getCore():getScreenWidth() - dialog:getWidth()) / 2))
    dialog:setY(math.floor((getCore():getScreenHeight() - dialog:getHeight()) / 2))
    dialog:setAlwaysOnTop(true)
    dialog:bringToTop()
    ZRZ_OutpostHireDialog.instance = dialog
    return dialog
end

-- --------------------------------------------------------------- wiring

local function onServerCommand(module, command, args)
    if module ~= MODULE then return end
    args = type(args) == "table" and args or {}
    if command == "outpostNPCMessage" then
        say(args.text, args.r, args.g, args.b)
        return
    end

    if command == "outpostNPCStatus" then
        if args.hasKeeper ~= true or args.keeper == nil then
            local none = (args.kind == N.KIND_MERC and "sem_mercenario")
                or (args.kind == N.KIND_CLERK and "sem_atendente") or "sem_npc"
            say(N.reasonText(none), 255, 180, 120)
            return
        end
        local keeper = args.keeper
        local line = tostring(keeper.name) .. ": comida " .. tostring(keeper.food)
            .. "%, agua " .. tostring(keeper.water) .. "%"
            .. " | despensa " .. tostring(keeper.supplies.food) .. "/" .. tostring(keeper.supplies.water)
        if keeper.canWork ~= true then
            line = line .. " | " .. N.reasonText(keeper.reason)
        elseif (tonumber(keeper.unpaidDays) or 0) > 0 then
            line = line .. " | salario atrasado"
        end
        say(line, 200, 230, 255)
        return
    end
end

-- NPCZ may load after Zones; hook into it once, as soon as it is there.
local function wire()
    if wired then return end
    if NPCZ == nil or NPCZ.Menu == nil or NPCZ.Client == nil then return end
    wired = true
    NPCZ.Menu.register(onKeeperMenu)
    NPCZ.Client.onActionResult(onActionResult)
end

Events.OnServerCommand.Add(onServerCommand)
Events.OnFillWorldObjectContextMenu.Add(onFillGroundMenu)
Events.OnGameStart.Add(wire)
Events.EveryOneMinute.Add(wire)
