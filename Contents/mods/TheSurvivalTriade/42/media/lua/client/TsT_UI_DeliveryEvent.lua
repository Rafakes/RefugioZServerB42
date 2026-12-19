-- ============================================================
-- TsT_UI_DeliveryEvent.lua - HUD icon + info panel for the admin-controlled
-- global DELIVERY event ("Entrega Global")
-- Mod: The Survival Triade | Build 42
--
-- Talks to the server through module "TsT_Delivery" (TsT_DeliveryEvent.lua).
-- Same shape as TsT_UI_FishingEvent.lua (HUD icon, drag/dock, info panel with
-- Informacoes/Ranking tabs, connect-time sync retry) plus an "ENTREGAR" button
-- that hands in every requested item the player is carrying.
-- ============================================================

require "ISUI/ISPanel"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "TsT_UI_Style"
require "TsT_UI_EventInfo"

local S = TsT_Style
local E = TsT_EventInfo

local MODULE = "TsT_Delivery"
local ICON_SIZE = 44
local BOX_W = 190
local BOX_H = 44
local GAP = 8
local DOCK_GAP = 8
local HIDDEN_Y = -1000

local INFO_W = E.W
local INFO_H = 360
local PANEL_PAD = E.PAD
local PANEL_GAP = 12
local SECTION_PAD = 12
local SECTION_GAP = 8
local BAR_H = 8
local ITEM_ICON_SIZE = 28
local TAB_TOP_GAP = 8
local TAB_H = 24
local DELIVER_BTN_H = 30

local FONT_SECTION = S.font.title
local FONT_BODY = S.font.body

local C_GOLD = S.c.gold
local C_TITLE = S.c.title
local C_GREEN = S.c.green
local C_TEXT = S.c.text
local C_MUTED = S.c.muted

local openInfoPanel
local requestSync
local requestRanking

local syncReceived = false

local TsT_DeliveryIcon = ISPanel:derive("TsT_DeliveryIcon")
local widget = nil
local savedIconPos = nil

local DeliveryState = {
    active = false,
    completed = false,
    progress = 0,
    goal = 0,
    requiredItems = {},
    title = "Entrega Global",
    description = "",
    rewardDescription = "",
    rewardItems = {},
    timeLimitHours = 0,
    timeRemaining = 0,
    minDeliveredForReward = 0,
    claimWindowHours = 48,
    topContributors = {},
    totalContributors = 0,
    selfRank = nil,
    selfDelivered = 0,
}

local function shouldShow()
    return DeliveryState.active == true
end

local function halo(player, text, r, g, b)
    if player and player.HaloText then
        player:HaloText(text, r or 255, g or 255, b or 255)
    end
end

local function fontHeight(font)
    local ok, h = pcall(function() return getTextManager():MeasureStringY(font or FONT_BODY, "ABC") end)
    if ok and h and h > 0 then return h end
    return 16
end

local function wrapText(text, font, maxWidth)
    local tm = getTextManager()
    local lines = {}
    local current = nil
    for word in tostring(text or ""):gmatch("%S+") do
        local candidate = current and (current .. " " .. word) or word
        if current and tm:MeasureStringX(font, candidate) > maxWidth then
            table.insert(lines, current)
            current = word
        else
            current = candidate
        end
    end
    if current then table.insert(lines, current) end
    return lines
end

local function ellipsizeText(text, font, maxWidth)
    text = tostring(text or "")
    font = font or FONT_BODY
    local tm = getTextManager()
    if tm:MeasureStringX(font, text) <= maxWidth then return text end
    local suffix = "..."
    while #text > 0 and tm:MeasureStringX(font, text .. suffix) > maxWidth do
        text = text:sub(1, #text - 1)
    end
    return text .. suffix
end

local function formatDuration(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    if h > 0 then return h .. "h" .. string.format("%02d", m) .. "m" end
    return m .. "m"
end

local function saveIconPosition(icon)
    savedIconPos = { x = icon:getX(), y = icon:getY() }
    local player = getPlayer()
    if player and isClient() then
        sendClientCommand(player, MODULE, "SaveIconPos", { x = savedIconPos.x, y = savedIconPos.y })
    end
end

function TsT_DeliveryIcon:new()
    local sw = getCore():getScreenWidth()
    local w = ICON_SIZE + GAP + BOX_W
    local o = ISPanel:new((sw - w) / 2, 10, w, ICON_SIZE)
    setmetatable(o, self)
    self.__index = self
    o.moveWithMouse = false
    o._dragging = false
    o._hasMoved = false
    o.background = false
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    return o
end

function TsT_DeliveryIcon:clampToScreen()
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    self:setX(math.max(0, math.min(sw - self:getWidth(), self:getX())))
    self:setY(math.max(0, math.min(sh - ICON_SIZE, self:getY())))
end

-- Docks above the Fishing icon, else the Weekend icon, else the mission HUD
-- icon - whichever is currently showing - so the stack never overlaps.
local function getDockRect()
    if TsT and TsT.FishingUI and TsT.FishingUI.getIconRect then
        local x, y = TsT.FishingUI.getIconRect()
        if x then return x, y end
    end
    if TsT and TsT.WeekendUI and TsT.WeekendUI.getIconRect then
        local x, y = TsT.WeekendUI.getIconRect()
        if x then return x, y end
    end
    if TsT and TsT.Client and TsT.Client.getHUDIconRect then
        local x, y = TsT.Client.getHUDIconRect()
        if x then return x, y end
    end
    return nil
end

local FALLBACK_CHAT_GAP = 12

local function fallbackPosition(width)
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local stack = FALLBACK_CHAT_GAP + ICON_SIZE + (DOCK_GAP + ICON_SIZE) * 3
    local x, y
    if ISChat and ISChat.instance then
        x = ISChat.instance:getX()
        y = ISChat.instance:getY() - stack
    else
        x, y = 15, sh - 400 - stack
    end
    return math.max(0, math.min(sw - width, x)), math.max(0, math.min(sh - ICON_SIZE, y))
end

function TsT_DeliveryIcon:prerender()
    local show = shouldShow()
    if self._shown ~= show then
        self._shown = show
        if show then self:bringToTop() end
    end

    if not show then
        if self:getY() ~= HIDDEN_Y then self:setY(HIDDEN_Y) end
        return
    end

    if self._dragging then return end

    if savedIconPos then
        if self:getX() ~= savedIconPos.x then self:setX(savedIconPos.x) end
        if self:getY() ~= savedIconPos.y then self:setY(savedIconPos.y) end
        self:clampToScreen()
        return
    end

    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local dockX, dockY = getDockRect()
    local x, y
    if dockX then
        x = math.max(0, math.min(sw - self:getWidth(), dockX))
        y = math.max(0, math.min(sh - ICON_SIZE, dockY - ICON_SIZE - DOCK_GAP))
    else
        x, y = fallbackPosition(self:getWidth())
    end
    if self:getX() ~= x then self:setX(x) end
    if self:getY() ~= y then self:setY(y) end
end

function TsT_DeliveryIcon:render()
    if not shouldShow() then return end

    local completed = DeliveryState.completed
    local borderColor = completed and S.c.green or S.c.gold

    S.hudBox(self, 0, 0, ICON_SIZE, ICON_SIZE, borderColor)
    -- No dedicated texture: the first requested item's own icon doubles as the
    -- event icon, with a text fallback.
    local first = DeliveryState.requiredItems and DeliveryState.requiredItems[1]
    local tex = first and TsT.getItemIconTexture and TsT.getItemIconTexture(first.type)
    if tex then
        self:drawTextureScaled(tex, 6, 6, ICON_SIZE - 12, ICON_SIZE - 12, 1)
    else
        self:drawTextCentre("ENTREGA", ICON_SIZE / 2, ICON_SIZE / 2 - 8, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, S.font.body)
    end

    local boxX = ICON_SIZE + GAP
    S.hudBox(self, boxX, 0, BOX_W, BOX_H, borderColor)

    local title = completed and "Concluido!" or (DeliveryState.title or "Entrega Global")
    title = ellipsizeText(title, S.font.body, BOX_W - 8)
    self:drawTextCentre(title, boxX + BOX_W / 2, 4, borderColor.r, borderColor.g, borderColor.b, 1, S.font.body)
    local line = tostring(DeliveryState.progress or 0) .. " / " .. tostring(DeliveryState.goal or 0) .. " itens"
    self:drawTextCentre(line, boxX + BOX_W / 2, 22, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, S.font.body)
end

function TsT_DeliveryIcon:onMouseDown(x, y)
    if not shouldShow() then return end
    self:bringToTop()
    self._dragging = true
    self._hasMoved = false
    return true
end

function TsT_DeliveryIcon:onMouseMove(dx, dy)
    if not self._dragging then return end
    if math.abs(dx) + math.abs(dy) > 0 then self._hasMoved = true end
    self:setX(self:getX() + dx)
    self:setY(self:getY() + dy)
    self:clampToScreen()
end

function TsT_DeliveryIcon:onMouseMoveOutside(dx, dy)
    if self._dragging then self:onMouseMove(dx, dy) end
end

function TsT_DeliveryIcon:onMouseUp(x, y)
    local moved = self._hasMoved
    self._dragging = false
    self._hasMoved = false
    if not shouldShow() then return end
    if moved then
        saveIconPosition(self)
    else
        openInfoPanel()
    end
    return true
end

function TsT_DeliveryIcon:onMouseUpOutside(x, y)
    local moved = self._hasMoved
    self._dragging = false
    self._hasMoved = false
    if moved then saveIconPosition(self) end
end

-- ------------------------------------------------------------
-- Info panel
-- ------------------------------------------------------------

local TsT_DeliveryInfo = S.WindowBase:derive("TsT_DeliveryInfo")
TsT_DeliveryInfo.instance = nil

function TsT_DeliveryInfo:new(x, y, w, h)
    local o = S.newWindow(self, x, y, w, h, DeliveryState.title or "Entrega Global")
    o.activeTab = "info"
    return o
end

function TsT_DeliveryInfo:createChildren()
    S.baseCreateChildren(self)

    local window = self
    local function setTab(tab)
        window.activeTab = tab
        window:updateTabStyles()
        if tab == "ranking" then requestRanking() end
    end

    self.tabInfoBtn, self.tabRankingBtn = E.makeTabs(self, function() setTab("info") end, function() setTab("ranking") end)

    self.deliverBtn = S.button(E.PAD, 0, self:getWidth() - E.PAD * 2, DELIVER_BTN_H, "ENTREGAR ITENS", self, function()
        local player = getPlayer()
        if player and isClient() then
            sendClientCommand(player, MODULE, "Deliver", {})
        end
    end, { kind = "primary", icon = "check" })
    self.deliverBtn:initialise()
    self.deliverBtn:instantiate()
    self:addChild(self.deliverBtn)

    self:updateTabStyles()
end

function TsT_DeliveryInfo:updateTabStyles()
    local function style(btn, active)
        if not btn then return end
        S.tabButton(btn, S.c.brand, active)
    end
    style(self.tabInfoBtn, self.activeTab ~= "ranking")
    style(self.tabRankingBtn, self.activeTab == "ranking")
end

-- Body drawn by TsT_UI_EventInfo.lua (compact cards shared by every event).
function TsT_DeliveryInfo:render()
    S.WindowBase.render(self)
    -- Janela recolhida (sem o alfinete, mouse fora): o jogo para de desenhar texto e
    -- retangulos, mas nao as texturas, e os icones dos cartoes ficavam soltos na tela.
    if self.isCollapsed then return end
    local st = DeliveryState
    local y = E.top(self)

    local showDeliver = false
    if self.activeTab == "ranking" then
        local rows = {}
        for _, c in ipairs(st.topContributors or {}) do
            table.insert(rows, { name = c.username, value = tostring(c.delivered or 0) .. " itens" })
        end
        y = E.rankingCard(self, y, {
            title = "MAIORES ENTREGADORES", icon = "trophy", rows = rows,
            empty = "Ninguem entregou ainda neste ciclo.",
            selfRank = st.selfRank, total = st.totalContributors,
            selfValue = tostring(st.selfDelivered or 0) .. " itens",
            selfEmpty = "Voce ainda nao entregou neste ciclo.",
        })
    else
        local goal = st.goal or 0
        local progress = math.min(st.progress or 0, goal)
        y = E.progressCard(self, y, {
            icon = "backpack",
            value = tostring(progress),
            goal = "/ " .. tostring(goal) .. " itens",
            frac = (goal > 0) and (progress / goal) or nil,
            completed = st.completed,
            timeRemaining = ((st.timeLimitHours or 0) > 0) and (st.timeRemaining or 0) or nil,
            self = st.selfRank and ("Voce: " .. tostring(st.selfDelivered or 0) .. " itens  -  #" .. tostring(st.selfRank)
                .. " de " .. tostring(st.totalContributors or st.selfRank)) or nil,
        })

        -- Requested items: delivered/needed and how many the player holds.
        local player = getPlayer()
        local inv = player and player:getInventory() or nil
        local rows = {}
        for _, it in ipairs(st.requiredItems or {}) do
            local done = (it.delivered or 0) >= (it.count or 0)
            local label = E.itemName(it.type)
            if inv and not done then
                local ok, have = pcall(function() return TsT.getItemCount(inv, it.type) end)
                if ok and have and have > 0 then label = label .. "  (voce tem " .. tostring(have) .. ")" end
            end
            table.insert(rows, {
                type = it.type, label = label,
                right = tostring(it.delivered or 0) .. " / " .. tostring(it.count or 0),
                color = done and S.c.green or nil,
            })
        end
        y = E.itemRowsCard(self, y, "backpack", "ITENS PEDIDOS", rows)

        y = E.rulesCard(self, y, {
            description = st.description,
            reward = st.rewardDescription,
            requirement = ((st.minDeliveredForReward or 0) > 0)
                and ("Minimo de " .. tostring(st.minDeliveredForReward) .. " itens entregues neste ciclo para receber a premiacao.") or nil,
        })
        y = E.rewardsCard(self, y, st.rewardItems, st.claimWindowHours, "evento")
        showDeliver = st.active and not st.completed
    end

    if self.deliverBtn then
        self.deliverBtn:setVisible(showDeliver)
        if showDeliver then
            self.deliverBtn:setY(y)
            y = y + DELIVER_BTN_H + E.GAP
        end
    end

    E.finish(self, y)
    self.title = st.title or "Entrega Global"
end

function TsT_DeliveryInfo:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    TsT_DeliveryInfo.instance = nil
end

openInfoPanel = function()
    if TsT_DeliveryInfo.instance and TsT_DeliveryInfo.instance.javaObject then
        TsT_DeliveryInfo.instance:close()
        return
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local ui = TsT_DeliveryInfo:new(math.floor((sw - INFO_W) / 2), math.floor((sh - INFO_H) / 2), INFO_W, INFO_H)
    ui:initialise()
    ui:addToUIManager()
    ui:bringToTop()
    TsT_DeliveryInfo.instance = ui
    requestSync()
    -- the progress card shows the player's own position too
    requestRanking()
end

-- With the kit's HUD bar (RZUI.HudDock) this event shows as one icon in the shared bar
-- (state outline, progress strip, title and count in the tooltip) instead of the
-- floating icon + box above; see TsT_Style.dockEvent.
local dockedId = nil

local function ensureWidget()
    if dockedId then return end
    if S.dockEvent({
        id = "tst_delivery", order = 130,
        -- No dedicated texture: the first requested item's own icon, as before.
        texture = function()
            local first = DeliveryState.requiredItems and DeliveryState.requiredItems[1]
            return first and TsT.getItemIconTexture and TsT.getItemIconTexture(first.type) or nil
        end,
        inset = 0.14, fallback = "ENTREGA",
        visible = shouldShow,
        completed = function() return DeliveryState.completed == true end,
        title = function() return DeliveryState.title or "Entrega Global" end,
        line = function()
            return tostring(DeliveryState.progress or 0) .. " / " .. tostring(DeliveryState.goal or 0) .. " itens"
        end,
        progress = function() return DeliveryState.progress, DeliveryState.goal end,
        onClick = function() openInfoPanel() end,
    }) then
        dockedId = "tst_delivery"
        return
    end
    if widget and widget.javaObject then return end
    widget = TsT_DeliveryIcon:new()
    widget:initialise()
    widget:addToUIManager()
    widget:bringToTop()
end

TsT.DeliveryUI = TsT.DeliveryUI or {}
function TsT.DeliveryUI.getIconRect()
    if dockedId then
        if not shouldShow() then return nil end
        return RZUI.HudDock.getItemRect(dockedId)
    end
    if not (shouldShow() and widget) then return nil end
    return widget:getX(), widget:getY(), ICON_SIZE, ICON_SIZE
end

local function applyState(args)
    DeliveryState.active = args.active == true
    DeliveryState.completed = args.completed == true
    DeliveryState.progress = tonumber(args.progress) or 0
    DeliveryState.goal = tonumber(args.goal) or 0
    DeliveryState.requiredItems = args.requiredItems or {}
    DeliveryState.title = args.title or DeliveryState.title
    DeliveryState.description = args.description or DeliveryState.description
    DeliveryState.rewardDescription = args.rewardDescription or DeliveryState.rewardDescription
    DeliveryState.rewardItems = args.rewardItems or {}
    DeliveryState.timeLimitHours = tonumber(args.timeLimitHours) or 0
    DeliveryState.timeRemaining = tonumber(args.timeRemaining) or 0
    DeliveryState.minDeliveredForReward = tonumber(args.minDeliveredForReward) or 0
    DeliveryState.claimWindowHours = tonumber(args.claimWindowHours) or DeliveryState.claimWindowHours

    local pos = args.iconPos
    if pos and pos.x ~= nil and pos.y ~= nil then
        savedIconPos = { x = tonumber(pos.x) or 0, y = tonumber(pos.y) or 0 }
    end
end

local function onServerCommand(module, command, args)
    if module ~= MODULE then return end
    args = args or {}
    if command == "Sync" then
        syncReceived = true
        applyState(args)
        return
    end
    if command == "RankingSync" then
        DeliveryState.topContributors = args.topContributors or {}
        DeliveryState.totalContributors = tonumber(args.totalContributors) or 0
        DeliveryState.selfRank = tonumber(args.selfRank)
        DeliveryState.selfDelivered = tonumber(args.selfDelivered) or 0
        return
    end
    if command == "DeliverOk" then
        halo(getPlayer(), tostring(args.msg or "Entregue!"), 120, 255, 140)
        return
    end
    if command == "DeliverError" then
        halo(getPlayer(), tostring(args.msg or "Nada para entregar."), 255, 90, 90)
        return
    end
    if command == "Announce" then
        halo(getPlayer(), args.msg or "", args.r, args.g, args.b)
        return
    end
end

requestSync = function()
    local player = getPlayer()
    if not player then return end
    if isClient() then
        sendClientCommand(player, MODULE, "RequestSync", {})
    end
end

-- Connect-time sync retry (same race as the Weekend/Fishing icons).
local SYNC_RETRY_TICKS = 120
local SYNC_RETRY_LIMIT = 15
local retryTicks = 0
local retryCount = 0
local retryRunning = false
local onSyncRetryTick

onSyncRetryTick = function()
    if syncReceived or retryCount >= SYNC_RETRY_LIMIT then
        Events.OnTick.Remove(onSyncRetryTick)
        retryRunning = false
        return
    end
    retryTicks = retryTicks + 1
    if retryTicks < SYNC_RETRY_TICKS then return end
    retryTicks = 0
    retryCount = retryCount + 1
    requestSync()
end

local function startSyncRetry()
    if not isClient() then return end
    if retryRunning or syncReceived then return end
    retryTicks = 0
    retryCount = 0
    retryRunning = true
    Events.OnTick.Add(onSyncRetryTick)
end

requestRanking = function()
    local player = getPlayer()
    if not player then return end
    if isClient() then
        sendClientCommand(player, MODULE, "RequestRanking", {})
    end
end

Events.OnServerCommand.Add(onServerCommand)
Events.OnCreatePlayer.Add(function()
    ensureWidget()
    requestSync()
    startSyncRetry()
end)
Events.OnGameStart.Add(function()
    ensureWidget()
    requestSync()
    startSyncRetry()
end)

print("[TsT] TsT_UI_DeliveryEvent.lua carregado.")
