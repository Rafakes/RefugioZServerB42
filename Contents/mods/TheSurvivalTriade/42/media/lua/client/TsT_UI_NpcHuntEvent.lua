-- ============================================================
-- TsT_UI_NpcHuntEvent.lua - HUD icon + info panel for the admin-controlled
-- global NPC hunt ("Cacada Global")
-- Mod: The Survival Triade | Build 42
--
-- Talks to the server through module "TsT_NpcHunt" (TsT_NpcHuntEvent.lua).
-- Same shape as the Entrega Global HUD (icon, drag/dock, info panel with
-- Informacoes/Ranking tabs, connect-time sync retry), counting bandits of the
-- NPCZ events killed.
-- ============================================================

require "ISUI/ISPanel"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "TsT_UI_Style"

local S = TsT_Style

local MODULE = "TsT_NpcHunt"
local ICON_SIZE = 44
local BOX_W = 190
local BOX_H = 44
local GAP = 8
local DOCK_GAP = 8
local HIDDEN_Y = -1000

local INFO_W = 440
local INFO_H = 360
local PANEL_PAD = 16
local PANEL_GAP = 12
local SECTION_PAD = 12
local SECTION_GAP = 8
local BAR_H = 8
local ITEM_ICON_SIZE = 28
local TAB_TOP_GAP = 8
local TAB_H = 24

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

local TsT_NpcHuntIcon = ISPanel:derive("TsT_NpcHuntIcon")
local widget = nil
local savedIconPos = nil

local HuntState = {
    active = false,
    completed = false,
    progress = 0,
    goal = 0,
    title = "Cacada Global",
    description = "",
    rewardDescription = "",
    rewardItems = {},
    timeLimitHours = 0,
    timeRemaining = 0,
    minKillsForReward = 0,
    npczInstalled = true,
    claimWindowHours = 48,
    topContributors = {},
    totalContributors = 0,
    selfRank = nil,
    selfKills = 0,
}

local function shouldShow()
    return HuntState.active == true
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

function TsT_NpcHuntIcon:new()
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

function TsT_NpcHuntIcon:clampToScreen()
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    self:setX(math.max(0, math.min(sw - self:getWidth(), self:getX())))
    self:setY(math.max(0, math.min(sh - ICON_SIZE, self:getY())))
end

-- Docks above the Fishing icon, else the Weekend icon, else the mission HUD
-- icon - whichever is currently showing - so the stack never overlaps.
local function getDockRect()
    if TsT and TsT.DeliveryUI and TsT.DeliveryUI.getIconRect then
        local x, y = TsT.DeliveryUI.getIconRect()
        if x then return x, y end
    end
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
    local stack = FALLBACK_CHAT_GAP + ICON_SIZE + (DOCK_GAP + ICON_SIZE) * 4
    local x, y
    if ISChat and ISChat.instance then
        x = ISChat.instance:getX()
        y = ISChat.instance:getY() - stack
    else
        x, y = 15, sh - 400 - stack
    end
    return math.max(0, math.min(sw - width, x)), math.max(0, math.min(sh - ICON_SIZE, y))
end

function TsT_NpcHuntIcon:prerender()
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

function TsT_NpcHuntIcon:render()
    if not shouldShow() then return end

    local completed = HuntState.completed
    local borderColor = completed and S.c.green or S.c.gold

    S.hudBox(self, 0, 0, ICON_SIZE, ICON_SIZE, borderColor)
    -- No dedicated texture: a kit icon when RZ_UIKit is there, text otherwise.
    if not (RZUI and RZUI.Icons and RZUI.Icons.draw(self, "users", 10, 10, 24, borderColor)) then
        self:drawTextCentre("NPC", ICON_SIZE / 2, ICON_SIZE / 2 - 8, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, S.font.body)
    end

    local boxX = ICON_SIZE + GAP
    S.hudBox(self, boxX, 0, BOX_W, BOX_H, borderColor)

    local title = completed and "Concluido!" or (HuntState.title or "Cacada Global")
    title = ellipsizeText(title, S.font.body, BOX_W - 8)
    self:drawTextCentre(title, boxX + BOX_W / 2, 4, borderColor.r, borderColor.g, borderColor.b, 1, S.font.body)
    local line = (HuntState.goal or 0) > 0
        and (tostring(HuntState.progress or 0) .. " / " .. tostring(HuntState.goal) .. " bandidos")
        or (tostring(HuntState.progress or 0) .. " bandidos abatidos")
    self:drawTextCentre(line, boxX + BOX_W / 2, 22, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, S.font.body)
end

function TsT_NpcHuntIcon:onMouseDown(x, y)
    if not shouldShow() then return end
    self:bringToTop()
    self._dragging = true
    self._hasMoved = false
    return true
end

function TsT_NpcHuntIcon:onMouseMove(dx, dy)
    if not self._dragging then return end
    if math.abs(dx) + math.abs(dy) > 0 then self._hasMoved = true end
    self:setX(self:getX() + dx)
    self:setY(self:getY() + dy)
    self:clampToScreen()
end

function TsT_NpcHuntIcon:onMouseMoveOutside(dx, dy)
    if self._dragging then self:onMouseMove(dx, dy) end
end

function TsT_NpcHuntIcon:onMouseUp(x, y)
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

function TsT_NpcHuntIcon:onMouseUpOutside(x, y)
    local moved = self._hasMoved
    self._dragging = false
    self._hasMoved = false
    if moved then saveIconPosition(self) end
end

-- ------------------------------------------------------------
-- Info panel
-- ------------------------------------------------------------

local TsT_NpcHuntInfo = S.WindowBase:derive("TsT_NpcHuntInfo")
TsT_NpcHuntInfo.instance = nil

function TsT_NpcHuntInfo:new(x, y, w, h)
    local o = S.newWindow(self, x, y, w, h, HuntState.title or "Cacada Global")
    o.activeTab = "info"
    return o
end

function TsT_NpcHuntInfo:createChildren()
    S.baseCreateChildren(self)

    local window = self
    local function setTab(tab)
        window.activeTab = tab
        window:updateTabStyles()
        if tab == "ranking" then requestRanking() end
    end

    local tabY = self:titleBarHeight() + TAB_TOP_GAP
    local tabW = math.floor((self:getWidth() - PANEL_PAD * 2 - GAP) / 2)

    self.tabInfoBtn = S.button(PANEL_PAD, tabY, tabW, TAB_H, "Informacoes", self, function() setTab("info") end)
    self.tabInfoBtn:initialise()
    self.tabInfoBtn:instantiate()
    self:addChild(self.tabInfoBtn)

    self.tabRankingBtn = S.button(PANEL_PAD + tabW + GAP, tabY, tabW, TAB_H, "Ranking", self, function() setTab("ranking") end)
    self.tabRankingBtn:initialise()
    self.tabRankingBtn:instantiate()
    self:addChild(self.tabRankingBtn)

    self:updateTabStyles()
end

function TsT_NpcHuntInfo:updateTabStyles()
    local function style(btn, active)
        if not btn then return end
        S.tabButton(btn, S.c.brand, active)
    end
    style(self.tabInfoBtn, self.activeTab ~= "ranking")
    style(self.tabRankingBtn, self.activeTab == "ranking")
end

function TsT_NpcHuntInfo:drawSection(title, lines, y)
    local innerW = self:getWidth() - PANEL_PAD * 2
    local headerH = fontHeight(FONT_SECTION)
    local lineH = fontHeight(FONT_BODY)
    local boxH = SECTION_PAD * 2 + headerH + SECTION_GAP + (#lines * lineH)

    S.frame(self, PANEL_PAD, y, innerW, boxH)

    local tx = PANEL_PAD + SECTION_PAD
    local ty = y + SECTION_PAD
    self:drawText(title, tx, ty, C_TITLE.r, C_TITLE.g, C_TITLE.b, 1, FONT_SECTION)
    ty = ty + headerH + SECTION_GAP
    for _, line in ipairs(lines) do
        self:drawText(line, tx, ty, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
        ty = ty + lineH
    end
    return y + boxH + PANEL_GAP
end

function TsT_NpcHuntInfo:drawRewardItemsSection(y)
    local items = HuntState.rewardItems or {}
    if #items == 0 then return y end

    local innerW = self:getWidth() - PANEL_PAD * 2
    local headerH = fontHeight(FONT_SECTION)
    local lineH = fontHeight(FONT_BODY)
    local rowH = math.max(ITEM_ICON_SIZE, fontHeight(FONT_BODY)) + 6
    local noteLines = wrapText(
        "Resgate na aba Evento do mod de missoes. A premiacao continua disponivel mesmo depois do evento encerrar, " ..
        "por ate " .. tostring(HuntState.claimWindowHours or 48) .. "h a partir do encerramento - depois disso ela e perdida.",
        FONT_BODY, innerW - SECTION_PAD * 2)
    local boxH = SECTION_PAD * 2 + headerH + SECTION_GAP + (#items * rowH) + SECTION_GAP + (#noteLines * lineH)

    S.frame(self, PANEL_PAD, y, innerW, boxH)

    local tx = PANEL_PAD + SECTION_PAD
    local ty = y + SECTION_PAD
    self:drawText("ITENS DE PREMIACAO", tx, ty, C_TITLE.r, C_TITLE.g, C_TITLE.b, 1, FONT_SECTION)
    ty = ty + headerH + SECTION_GAP

    for _, it in ipairs(items) do
        local tex = TsT.getItemIconTexture and TsT.getItemIconTexture(it.type)
        if tex then
            self:drawTextureScaled(tex, tx, ty, ITEM_ICON_SIZE, ITEM_ICON_SIZE, 1)
        else
            S.quiet(self, tx, ty, ITEM_ICON_SIZE, ITEM_ICON_SIZE)
        end
        local name = (TsT.getItemDisplayName and TsT.getItemDisplayName(it.type)) or tostring(it.type)
        local label = name .. "  x" .. tostring(it.count or 1) .. (it.top3Only and "  (TOP 3)" or "")
        local labelColor = it.top3Only and C_GOLD or C_TEXT
        self:drawText(label, tx + ITEM_ICON_SIZE + 8, ty + math.floor((ITEM_ICON_SIZE - fontHeight(FONT_BODY)) / 2),
            labelColor.r, labelColor.g, labelColor.b, 1, FONT_BODY)
        ty = ty + rowH
    end

    ty = ty + SECTION_GAP
    for _, line in ipairs(noteLines) do
        self:drawText(line, tx, ty, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
        ty = ty + lineH
    end
    return y + boxH + PANEL_GAP
end

function TsT_NpcHuntInfo:drawRankingSection(y)
    local innerW = self:getWidth() - PANEL_PAD * 2
    local headerH = fontHeight(FONT_SECTION)
    local lineH = fontHeight(FONT_BODY)
    local contributors = HuntState.topContributors or {}
    local rowCount = math.max(1, #contributors)
    local boxH = SECTION_PAD * 2 + headerH + SECTION_GAP + (rowCount * lineH)
        + SECTION_GAP + 1 + SECTION_GAP + lineH

    S.frame(self, PANEL_PAD, y, innerW, boxH)

    local tx = PANEL_PAD + SECTION_PAD
    local ty = y + SECTION_PAD
    self:drawText("MAIORES CACADORES (BANDIDOS)", tx, ty, C_TITLE.r, C_TITLE.g, C_TITLE.b, 1, FONT_SECTION)
    ty = ty + headerH + SECTION_GAP

    local player = getPlayer()
    local myUsername = player and player.getUsername and player:getUsername()
    local nameMaxW = innerW - SECTION_PAD * 2 - 80

    if #contributors == 0 then
        self:drawText("Ninguem abateu bandidos ainda neste ciclo.", tx, ty, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
        ty = ty + lineH
    else
        for i, c in ipairs(contributors) do
            local isMe = myUsername and string.lower(myUsername) == string.lower(tostring(c.username or ""))
            local color = isMe and C_GOLD or C_TEXT
            local label = ellipsizeText(tostring(i) .. ". " .. tostring(c.username) .. (isMe and " (voce)" or ""), FONT_BODY, nameMaxW)
            self:drawText(label, tx, ty, color.r, color.g, color.b, 1, FONT_BODY)
            self:drawText(tostring(c.kills or 0), tx + nameMaxW + 10, ty, color.r, color.g, color.b, 1, FONT_BODY)
            ty = ty + lineH
        end
    end

    ty = ty + SECTION_GAP
    S.divider(self, tx, ty, innerW - SECTION_PAD * 2)
    ty = ty + 1 + SECTION_GAP

    if HuntState.selfRank then
        local total = HuntState.totalContributors or HuntState.selfRank
        local label = ellipsizeText("Sua posicao: #" .. tostring(HuntState.selfRank) .. " de " .. tostring(total), FONT_BODY, nameMaxW)
        self:drawText(label, tx, ty, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_BODY)
        self:drawText(tostring(HuntState.selfKills or 0), tx + nameMaxW + 10, ty, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_BODY)
    else
        self:drawText("Sua posicao: voce ainda nao abateu bandidos neste ciclo.", tx, ty, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
    end
    ty = ty + lineH

    return y + boxH + PANEL_GAP
end

function TsT_NpcHuntInfo:render()
    S.WindowBase.render(self)

    local innerW = self:getWidth() - PANEL_PAD * 2
    local textW = innerW - SECTION_PAD * 2
    local headerH = fontHeight(FONT_SECTION)
    local lineH = fontHeight(FONT_BODY)
    local y = self:titleBarHeight() + TAB_TOP_GAP + TAB_H + PANEL_GAP

    if self.activeTab == "ranking" then
        y = self:drawRankingSection(y)
    else
        y = self:drawSection("COMO FUNCIONA", wrapText(HuntState.description, FONT_BODY, textW), y)
        if not HuntState.npczInstalled then
            y = self:drawSection("AVISO", wrapText("O mod NPCZ nao esta ativo no servidor: nenhuma morte sera contada.", FONT_BODY, textW), y)
        end

        local rewardLines = wrapText(HuntState.rewardDescription, FONT_BODY, textW)
        if (HuntState.minKillsForReward or 0) > 0 then
            local reqLines = wrapText("Requisito: abater pelo menos " .. tostring(HuntState.minKillsForReward) .. " bandidos neste ciclo para receber a premiacao.", FONT_BODY, textW)
            for _, line in ipairs(reqLines) do table.insert(rewardLines, line) end
        end
        y = self:drawSection("RECOMPENSA", rewardLines, y)
        y = self:drawRewardItemsSection(y)

        local goal = HuntState.goal or 0
        local progress = math.min(HuntState.progress or 0, goal)
        local statusText
        if goal <= 0 then
            progress = HuntState.progress or 0
            statusText = "Sem meta - " .. tostring(progress) .. " bandidos abatidos. Vale pelo ranking ate a cacada encerrar."
        elseif HuntState.completed then
            statusText = "Meta atingida! " .. tostring(progress) .. " / " .. tostring(goal) .. " bandidos"
        else
            statusText = tostring(progress) .. " / " .. tostring(goal) .. " bandidos abatidos"
        end
        local hasTimeLimit = (HuntState.timeLimitHours or 0) > 0
        local statusLines = wrapText(statusText, FONT_BODY, textW)
        local boxH = SECTION_PAD * 2 + headerH + SECTION_GAP + lineH * (#statusLines + (hasTimeLimit and 1 or 0)) + SECTION_GAP + ((goal > 0) and BAR_H or 0)

        S.frame(self, PANEL_PAD, y, innerW, boxH)

        local tx = PANEL_PAD + SECTION_PAD
        local ty = y + SECTION_PAD
        self:drawText("PROGRESSO", tx, ty, C_TITLE.r, C_TITLE.g, C_TITLE.b, 1, FONT_SECTION)
        ty = ty + headerH + SECTION_GAP

        local statusColor = HuntState.completed and C_GREEN or C_TEXT
        for _, line in ipairs(statusLines) do
            self:drawText(line, tx, ty, statusColor.r, statusColor.g, statusColor.b, 1, FONT_BODY)
            ty = ty + lineH
        end
        if hasTimeLimit then
            local timeColor = (HuntState.timeRemaining or 0) <= 0 and S.c.red or C_MUTED
            self:drawText("Tempo restante: " .. formatDuration(HuntState.timeRemaining), tx, ty, timeColor.r, timeColor.g, timeColor.b, 1, FONT_BODY)
            ty = ty + lineH
        end
        ty = ty + SECTION_GAP

        if goal > 0 then
            S.bar(self, tx, ty, textW, BAR_H, progress / goal, HuntState.completed and C_GREEN or C_GOLD)
        end
        y = y + boxH
    end

    local targetH = y + PANEL_PAD
    if math.abs(self:getHeight() - targetH) > 1 then self:setHeight(targetH) end
    self.title = HuntState.title or "Cacada Global"
end

function TsT_NpcHuntInfo:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    TsT_NpcHuntInfo.instance = nil
end

openInfoPanel = function()
    if TsT_NpcHuntInfo.instance and TsT_NpcHuntInfo.instance.javaObject then
        TsT_NpcHuntInfo.instance:close()
        return
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local ui = TsT_NpcHuntInfo:new(math.floor((sw - INFO_W) / 2), math.floor((sh - INFO_H) / 2), INFO_W, INFO_H)
    ui:initialise()
    ui:addToUIManager()
    ui:bringToTop()
    TsT_NpcHuntInfo.instance = ui
    requestSync()
end

local function ensureWidget()
    if widget and widget.javaObject then return end
    widget = TsT_NpcHuntIcon:new()
    widget:initialise()
    widget:addToUIManager()
    widget:bringToTop()
end

TsT.NpcHuntUI = TsT.NpcHuntUI or {}
function TsT.NpcHuntUI.getIconRect()
    if not (shouldShow() and widget) then return nil end
    return widget:getX(), widget:getY(), ICON_SIZE, ICON_SIZE
end

local function applyState(args)
    HuntState.active = args.active == true
    HuntState.completed = args.completed == true
    HuntState.progress = tonumber(args.progress) or 0
    HuntState.goal = tonumber(args.goal) or 0
    HuntState.title = args.title or HuntState.title
    HuntState.description = args.description or HuntState.description
    HuntState.rewardDescription = args.rewardDescription or HuntState.rewardDescription
    HuntState.rewardItems = args.rewardItems or {}
    HuntState.timeLimitHours = tonumber(args.timeLimitHours) or 0
    HuntState.timeRemaining = tonumber(args.timeRemaining) or 0
    HuntState.minKillsForReward = tonumber(args.minKillsForReward) or 0
    HuntState.npczInstalled = args.npczInstalled ~= false
    HuntState.claimWindowHours = tonumber(args.claimWindowHours) or HuntState.claimWindowHours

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
        HuntState.topContributors = args.topContributors or {}
        HuntState.totalContributors = tonumber(args.totalContributors) or 0
        HuntState.selfRank = tonumber(args.selfRank)
        HuntState.selfKills = tonumber(args.selfKills) or 0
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

print("[TsT] TsT_UI_NpcHuntEvent.lua carregado.")
