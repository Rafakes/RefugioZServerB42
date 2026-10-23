-- ============================================================
-- TsT_UI_WeekendEvent.lua - HUD icon for the admin-controlled global kill
-- challenge
-- Mod: The Survival Triade | Build 42
--
-- Talks to the server through module "TsT_Weekend" (see TsT_WeekendEvent.lua)
-- but does NOT depend on it to decide whether the icon exists. Removing this
-- file, its server counterpart and the TsT_WeekendIcon.png texture fully
-- removes the feature.
--
-- Lifecycle mirrors TsT_Client.lua's TsT_HUDIcon (the always-on "Clique
-- aqui!" corner icon that reliably shows up): the panel is created once, at
-- full size, and never removed or recreated.
--
-- Visibility now follows the SERVER's "active" flag (synced via the "Sync"
-- command) instead of a sandbox switch: there is no more sandbox option for
-- this feature at all - name, description, prize and whether the challenge
-- is running are all admin-panel-driven (TsT_UI_AdminPanel.lua, "Desafio
-- Global" tab). The icon simply mirrors whatever the server last reported.
--
-- Because that report is pull-only, "the server said active" must be made to
-- arrive reliably, or the icon silently never shows up on join: see
-- startSyncRetry at the bottom of this file. Once it is active the icon is
-- shown unconditionally, like the mission icon - nothing else gates it.
-- ============================================================

require "ISUI/ISPanel"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"

local MODULE = "TsT_Weekend"
local ICON_SIZE = 44
local BOX_W = 190
local BOX_H = 44
local GAP = 8
-- Vertical spacing kept between this widget and the mission HUD icon it docks
-- on top of.
local DOCK_GAP = 8
-- Off-screen parking spot used while no challenge is active.
local HIDDEN_Y = -1000

-- Info panel layout. Every offset derives from these constants and is a
-- multiple of 4 -- change spacing here, never inline.
local INFO_W = 420
local INFO_H = 320
local PANEL_PAD = 16
local PANEL_GAP = 12
local SECTION_PAD = 12
local SECTION_GAP = 8
local BAR_H = 8
local ITEM_ICON_SIZE = 28
-- Tab strip (Informacoes / Ranking) sat right under the title bar.
local TAB_TOP_GAP = 8
local TAB_H = 24

-- Two roles only: section headings and body copy. Matches the scale
-- TsT_UI_MissionBoard.lua already uses (FONT_SECTION/FONT_BODY).
local FONT_SECTION = UIFont.Medium
local FONT_BODY = UIFont.Small

-- Same palette as TsT_UI_MissionBoard.lua so the window does not look foreign
-- next to the rest of the mod.
local C_BG = { r = 0.08, g = 0.08, b = 0.10, a = 0.97 }
local C_BORDER = { r = 0.38, g = 0.38, b = 0.38, a = 1 }
local C_GOLD = { r = 0.95, g = 0.80, b = 0.20, a = 1 }
local C_GREEN = { r = 0.20, g = 0.80, b = 0.20, a = 1 }
local C_TEXT = { r = 0.88, g = 0.88, b = 0.84, a = 1 }
local C_MUTED = { r = 0.58, g = 0.58, b = 0.58, a = 1 }

-- Defined further down; declared here so the icon's click handler (and the
-- Ranking tab button) can reach them as upvalues.
local openInfoPanel
local requestSync
local requestRanking

-- True once the server has answered at least one RequestSync this session.
-- Until then the icon has no idea whether a challenge is running, so it shows
-- nothing - which is exactly how players ended up with no icon at all when
-- the connect-time request was lost (see startSyncRetry).
local syncReceived = false

local TsT_WeekendIcon = ISPanel:derive("TsT_WeekendIcon")
local widget = nil
local iconTexture = nil
-- Player's own placement, once they have dragged the icon. While nil the icon
-- auto-docks above the mission HUD icon; after a drag this wins and the icon
-- stays exactly where it was dropped, like TsT_HUDIcon always behaved.
local savedIconPos = nil

-- Server-supplied numbers/text only. Never gates whether the icon is shown by
-- itself - WeekendState.active is what does that (see shouldShow()).
local WeekendState = {
    active = false,
    completed = false,
    progress = 0,
    goal = 3000,
    title = "Desafio Global",
    description = "",
    rewardDescription = "",
    rewardItems = {},
    timeLimitHours = 0,
    timeRemaining = 0,
    minKillsForReward = 0,
    -- How long the queued prize stays claimable in the mission board's Evento
    -- tab after the event is closed. Server-supplied (see buildSyncPayload in
    -- TsT_WeekendEvent.lua) so the number in the text is never a client-side
    -- guess that drifts from the real rule.
    claimWindowHours = 48,
    topContributors = {},
    -- Filled by the same "RankingSync" reply as topContributors: how many
    -- players have scored at all this cycle, and where THIS player sits in
    -- that full list (selfRank nil = no kills logged yet).
    totalContributors = 0,
    selfRank = nil,
    selfKills = 0,
}

local function shouldShow()
    return WeekendState.active == true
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

-- Greedy word wrap. The explanation is prose, so it has to reflow to the
-- panel width instead of being drawn as fixed pre-broken lines.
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

-- Mirrors saveIconPosition() in TsT_Client.lua: remember locally right away so
-- the icon never snaps back while the round trip is in flight, and persist it
-- server-side so it survives a reconnect.
local function saveIconPosition(icon)
    savedIconPos = { x = icon:getX(), y = icon:getY() }
    local player = getPlayer()
    if player and isClient() then
        sendClientCommand(player, MODULE, "SaveIconPos", { x = savedIconPos.x, y = savedIconPos.y })
    end
end

function TsT_WeekendIcon:new()
    local sw = getCore():getScreenWidth()
    local w = ICON_SIZE + GAP + BOX_W
    local o = ISPanel:new((sw - w) / 2, 10, w, ICON_SIZE)
    setmetatable(o, self)
    self.__index = self
    o.moveWithMouse = false
    o._dragging = false
    o._hasMoved = false
    -- ISPanel:prerender() paints its own background and border whenever
    -- self.background is true (defaults: bg a=0.5, border a=1). Everything
    -- here is hand-drawn in render(), so that chrome would show through as a
    -- stray box whenever render() draws nothing -- exactly what was left on
    -- screen after the challenge was switched off. Same idiom as
    -- TsT_UI_MissionMonitor.lua.
    o.background = false
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    return o
end

-- Where the icon sits while there is nothing to dock onto - the mission HUD
-- icon has not been created yet this frame, or TsT_Client.lua is not
-- installed at all. Mirrors TsT_Client.lua's own defaultIconPosition (just
-- above the chat box, one icon-row higher so the two never overlap).
--
-- This exists because prerender used to simply bail out when the dock anchor
-- was missing, which left the panel sitting at HIDDEN_Y: invisible for the
-- rest of the session even though the challenge was active. An active
-- challenge must always end up somewhere on screen, exactly like the mission
-- icon, which never depends on anything to be shown.
local FALLBACK_CHAT_GAP = 12

local function fallbackPosition(width)
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local x, y
    if ISChat and ISChat.instance then
        x = ISChat.instance:getX()
        y = ISChat.instance:getY() - FALLBACK_CHAT_GAP - ICON_SIZE - DOCK_GAP - ICON_SIZE
    else
        x, y = 15, sh - 400 - FALLBACK_CHAT_GAP - ICON_SIZE - DOCK_GAP - ICON_SIZE
    end
    return math.max(0, math.min(sw - width, x)), math.max(0, math.min(sh - ICON_SIZE, y))
end

function TsT_WeekendIcon:clampToScreen()
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    self:setX(math.max(0, math.min(sw - self:getWidth(), self:getX())))
    self:setY(math.max(0, math.min(sh - ICON_SIZE, self:getY())))
end

-- Position policy, in priority order:
--   1. mid-drag  -> hands off entirely, or the drag would fight this method
--                   and the icon would snap back every frame (which is what
--                   made it feel like it could only be dragged once).
--   2. saved     -> the player placed it themselves; that always wins.
--   3. default   -> auto-dock above the mission HUD icon, which is itself
--                   draggable, so it is re-read every frame.
function TsT_WeekendIcon:prerender()
    -- Every window opened while this icon was parked off-screen sits above it
    -- in the UI manager's z-order, so a plain reposition would bring it back
    -- underneath them. Re-raise it on the hidden -> shown edge only, never
    -- every frame (that would fight whatever the player has focused).
    local show = shouldShow()
    if self._shown ~= show then
        self._shown = show
        if show then self:bringToTop() end
    end

    if not show then
        -- Parked off-screen rather than resized to 0 or hidden with
        -- setVisible: the element stays live in the UI manager, so prerender
        -- keeps running and it can come straight back the moment the server
        -- reports the challenge active again.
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

    local hudX, hudY
    if TsT and TsT.Client and TsT.Client.getHUDIconRect then
        hudX, hudY = TsT.Client.getHUDIconRect()
    end

    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local x, y
    if hudX then
        x = math.max(0, math.min(sw - self:getWidth(), hudX))
        y = math.max(0, math.min(sh - ICON_SIZE, hudY - ICON_SIZE - DOCK_GAP))
    else
        -- No anchor: park it at the default spot rather than bailing out and
        -- leaving it at HIDDEN_Y (see fallbackPosition).
        x, y = fallbackPosition(self:getWidth())
    end
    if self:getX() ~= x then self:setX(x) end
    if self:getY() ~= y then self:setY(y) end
end

function TsT_WeekendIcon:render()
    if not shouldShow() then return end

    local completed = WeekendState.completed
    local borderColor = completed and { r = 0.35, g = 0.85, b = 0.35 } or { r = 0.88, g = 0.70, b = 0.20 }

    self:drawRect(0, 0, ICON_SIZE, ICON_SIZE, 0.92, 0.05, 0.05, 0.09)
    self:drawRectBorder(0, 0, ICON_SIZE, ICON_SIZE, 1, borderColor.r, borderColor.g, borderColor.b)
    if iconTexture == nil then
        iconTexture = getTexture("media/textures/UI/TsT_WeekendIcon.png") or false
    end
    if iconTexture then
        self:drawTextureScaled(iconTexture, 2, 2, ICON_SIZE - 4, ICON_SIZE - 4, 1)
    else
        self:drawTextCentre("2X", ICON_SIZE / 2, ICON_SIZE / 2 - 8, 0.95, 0.82, 0.22, 1, UIFont.Medium)
    end

    local boxX = ICON_SIZE + GAP
    self:drawRect(boxX, 0, BOX_W, BOX_H, 0.85, 0.05, 0.05, 0.08)
    self:drawRectBorder(boxX, 0, BOX_W, BOX_H, 1, borderColor.r, borderColor.g, borderColor.b)

    local title = completed and "Concluido!" or (WeekendState.title or "Desafio Global")
    title = ellipsizeText(title, UIFont.Small, BOX_W - 8)
    self:drawTextCentre(title, boxX + BOX_W / 2, 4, borderColor.r, borderColor.g, borderColor.b, 1, UIFont.Small)
    local line = tostring(WeekendState.progress) .. " / " .. tostring(WeekendState.goal) .. " zumbis"
    self:drawTextCentre(line, boxX + BOX_W / 2, 22, 0.9, 0.9, 0.9, 1, UIFont.Small)
end

-- Drag/click handling copied from TsT_HUDIcon in TsT_Client.lua so both HUD
-- icons behave identically: press and move to drag (saving on release), press
-- and release without moving to activate.
function TsT_WeekendIcon:onMouseDown(x, y)
    if not shouldShow() then return end
    self:bringToTop()
    self._dragging = true
    self._hasMoved = false
    return true
end

function TsT_WeekendIcon:onMouseMove(dx, dy)
    if not self._dragging then return end
    if math.abs(dx) + math.abs(dy) > 0 then self._hasMoved = true end
    self:setX(self:getX() + dx)
    self:setY(self:getY() + dy)
    self:clampToScreen()
end

function TsT_WeekendIcon:onMouseMoveOutside(dx, dy)
    if self._dragging then self:onMouseMove(dx, dy) end
end

function TsT_WeekendIcon:onMouseUp(x, y)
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

function TsT_WeekendIcon:onMouseUpOutside(x, y)
    local moved = self._hasMoved
    self._dragging = false
    self._hasMoved = false
    if moved then saveIconPosition(self) end
end

-- ------------------------------------------------------------
-- Info panel: what the event is, what the reward is, where it stands.
-- ------------------------------------------------------------

local TsT_WeekendInfo = ISCollapsableWindow:derive("TsT_WeekendInfo")
TsT_WeekendInfo.instance = nil

function TsT_WeekendInfo:new(x, y, w, h)
    local o = ISCollapsableWindow:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self
    o.title = WeekendState.title or "Desafio Global"
    o.resizable = false
    o.backgroundColor = C_BG
    o.borderColor = C_BORDER
    o.activeTab = "info"
    return o
end

-- Two tabs: "Informacoes" (the original sections) and "Ranking" (top
-- contributors this cycle). Buttons are real children (so they are
-- clickable) added once here; the vanilla close/collapse chrome is preserved
-- by chaining into ISCollapsableWindow.createChildren first.
function TsT_WeekendInfo:createChildren()
    ISCollapsableWindow.createChildren(self)

    local window = self
    local function setTab(tab)
        window.activeTab = tab
        window:updateTabStyles()
        -- Ranking data is fetched only when the player actually looks at
        -- this tab (see requestRanking below) - not on every routine sync -
        -- so ask for a fresh copy right when they switch to it.
        if tab == "ranking" then requestRanking() end
    end

    local tabY = self:titleBarHeight() + TAB_TOP_GAP
    local tabW = math.floor((self:getWidth() - PANEL_PAD * 2 - GAP) / 2)

    self.tabInfoBtn = ISButton:new(PANEL_PAD, tabY, tabW, TAB_H, "Informacoes", self, function() setTab("info") end)
    self.tabInfoBtn:initialise()
    self.tabInfoBtn:instantiate()
    self:addChild(self.tabInfoBtn)

    self.tabRankingBtn = ISButton:new(PANEL_PAD + tabW + GAP, tabY, tabW, TAB_H, "Ranking", self, function() setTab("ranking") end)
    self.tabRankingBtn:initialise()
    self.tabRankingBtn:instantiate()
    self:addChild(self.tabRankingBtn)

    self:updateTabStyles()
end

function TsT_WeekendInfo:updateTabStyles()
    local function style(btn, active)
        if not btn then return end
        btn.backgroundColor = active and { r = 0.22, g = 0.22, b = 0.30, a = 1 } or { r = 0.10, g = 0.10, b = 0.13, a = 1 }
        btn.borderColor = active and C_GOLD or C_BORDER
    end
    style(self.tabInfoBtn, self.activeTab ~= "ranking")
    style(self.tabRankingBtn, self.activeTab == "ranking")
end

-- Draws one bordered section and returns the y where the next one starts, so
-- sections stack without any caller doing manual offset math.
function TsT_WeekendInfo:drawSection(title, lines, y)
    local innerW = self:getWidth() - PANEL_PAD * 2
    local headerH = fontHeight(FONT_SECTION)
    local lineH = fontHeight(FONT_BODY)
    local boxH = SECTION_PAD * 2 + headerH + SECTION_GAP + (#lines * lineH)

    self:drawRect(PANEL_PAD, y, innerW, boxH, 0.42, 0.07, 0.07, 0.08)
    self:drawRectBorder(PANEL_PAD, y, innerW, boxH, 0.28, C_BORDER.r, C_BORDER.g, C_BORDER.b)

    local tx = PANEL_PAD + SECTION_PAD
    local ty = y + SECTION_PAD
    self:drawText(title, tx, ty, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_SECTION)
    ty = ty + headerH + SECTION_GAP
    for _, line in ipairs(lines) do
        self:drawText(line, tx, ty, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
        ty = ty + lineH
    end

    return y + boxH + PANEL_GAP
end

-- Reward-items section: same bordered-box shape as drawSection, but drawing a
-- row of icon+name+qty instead of wrapped text lines.
function TsT_WeekendInfo:drawRewardItemsSection(y)
    local items = WeekendState.rewardItems or {}
    if #items == 0 then return y end

    local innerW = self:getWidth() - PANEL_PAD * 2
    local headerH = fontHeight(FONT_SECTION)
    local lineH = fontHeight(FONT_BODY)
    local rowH = math.max(ITEM_ICON_SIZE, fontHeight(FONT_BODY)) + 6
    -- Nothing here is handed out automatically, and the prize outlives the
    -- event itself - so the rule is spelled out right under the items, where
    -- the player is already looking at what they can win.
    local noteLines = wrapText(
        "Resgate na aba Evento do mod de missoes. A premiacao continua disponivel mesmo depois do evento encerrar, " ..
        "por ate " .. tostring(WeekendState.claimWindowHours or 48) .. "h a partir do encerramento - depois disso ela e perdida.",
        FONT_BODY, innerW - SECTION_PAD * 2)
    local boxH = SECTION_PAD * 2 + headerH + SECTION_GAP + (#items * rowH) + SECTION_GAP + (#noteLines * lineH)

    self:drawRect(PANEL_PAD, y, innerW, boxH, 0.42, 0.07, 0.07, 0.08)
    self:drawRectBorder(PANEL_PAD, y, innerW, boxH, 0.28, C_BORDER.r, C_BORDER.g, C_BORDER.b)

    local tx = PANEL_PAD + SECTION_PAD
    local ty = y + SECTION_PAD
    self:drawText("ITENS DE PREMIACAO", tx, ty, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_SECTION)
    ty = ty + headerH + SECTION_GAP

    for _, it in ipairs(items) do
        local tex = TsT.getItemIconTexture and TsT.getItemIconTexture(it.type)
        if tex then
            self:drawTextureScaled(tex, tx, ty, ITEM_ICON_SIZE, ITEM_ICON_SIZE, 1)
        else
            self:drawRect(tx, ty, ITEM_ICON_SIZE, ITEM_ICON_SIZE, 0.45, 0.10, 0.10, 0.12)
            self:drawRectBorder(tx, ty, ITEM_ICON_SIZE, ITEM_ICON_SIZE, 0.55, 0.35, 0.35, 0.38)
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

-- Ranking tab content: top contributors this cycle, one row each (position,
-- name, kill count). Same bordered-box shape as the info-tab sections, so the
-- two tabs don't look like different apps.
function TsT_WeekendInfo:drawRankingSection(y)
    local innerW = self:getWidth() - PANEL_PAD * 2
    local headerH = fontHeight(FONT_SECTION)
    local lineH = fontHeight(FONT_BODY)
    local contributors = WeekendState.topContributors or {}
    local rowCount = math.max(1, #contributors)
    -- +1 row (and its divider) for the player's own placement, always drawn
    -- under the top rows.
    local boxH = SECTION_PAD * 2 + headerH + SECTION_GAP + (rowCount * lineH)
        + SECTION_GAP + 1 + SECTION_GAP + lineH

    self:drawRect(PANEL_PAD, y, innerW, boxH, 0.42, 0.07, 0.07, 0.08)
    self:drawRectBorder(PANEL_PAD, y, innerW, boxH, 0.28, C_BORDER.r, C_BORDER.g, C_BORDER.b)

    local tx = PANEL_PAD + SECTION_PAD
    local ty = y + SECTION_PAD
    self:drawText("MAIORES CONTRIBUINTES", tx, ty, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_SECTION)
    ty = ty + headerH + SECTION_GAP

    local player = getPlayer()
    local myUsername = player and player.getUsername and player:getUsername()
    local nameMaxW = innerW - SECTION_PAD * 2 - 90

    if #contributors == 0 then
        self:drawText("Ninguem contribuiu ainda neste ciclo.", tx, ty, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
        ty = ty + lineH
    else
        for i, c in ipairs(contributors) do
            local isMe = myUsername and string.lower(myUsername) == string.lower(tostring(c.username or ""))
            local color = isMe and C_GOLD or C_TEXT
            local label = ellipsizeText(tostring(i) .. ". " .. tostring(c.username) .. (isMe and " (voce)" or ""), FONT_BODY, nameMaxW)
            self:drawText(label, tx, ty, color.r, color.g, color.b, 1, FONT_BODY)
            self:drawText(tostring(c.kills) .. " kills", tx + nameMaxW + 10, ty, color.r, color.g, color.b, 1, FONT_BODY)
            ty = ty + lineH
        end
    end

    -- The player's own line. The list above is only the top 5, so without
    -- this a player further down had no way to tell whether they were 6th or
    -- 60th. Drawn even when they ARE in the top 5, so the row is always in
    -- the same place instead of appearing and vanishing between cycles.
    ty = ty + SECTION_GAP
    self:drawRect(tx, ty, innerW - SECTION_PAD * 2, 1, 0.35, C_BORDER.r, C_BORDER.g, C_BORDER.b)
    ty = ty + 1 + SECTION_GAP

    if WeekendState.selfRank then
        local total = WeekendState.totalContributors or WeekendState.selfRank
        local label = ellipsizeText("Sua posicao: #" .. tostring(WeekendState.selfRank) .. " de " .. tostring(total), FONT_BODY, nameMaxW)
        self:drawText(label, tx, ty, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_BODY)
        self:drawText(tostring(WeekendState.selfKills or 0) .. " kills", tx + nameMaxW + 10, ty, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_BODY)
    else
        self:drawText("Sua posicao: voce ainda nao pontuou neste ciclo.", tx, ty, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
    end
    ty = ty + lineH

    return y + boxH + PANEL_GAP
end

function TsT_WeekendInfo:render()
    ISCollapsableWindow.render(self)

    local innerW = self:getWidth() - PANEL_PAD * 2
    local textW = innerW - SECTION_PAD * 2
    local headerH = fontHeight(FONT_SECTION)
    local lineH = fontHeight(FONT_BODY)
    local y = self:titleBarHeight() + TAB_TOP_GAP + TAB_H + PANEL_GAP

    if self.activeTab == "ranking" then
        y = self:drawRankingSection(y)
    else
        y = self:drawSection("COMO FUNCIONA", wrapText(WeekendState.description, FONT_BODY, textW), y)

        local rewardLines = wrapText(WeekendState.rewardDescription, FONT_BODY, textW)
        if (WeekendState.minKillsForReward or 0) > 0 then
            local reqLines = wrapText("Requisito: pelo menos " .. tostring(WeekendState.minKillsForReward) .. " kills pessoais neste ciclo para receber a premiacao.", FONT_BODY, textW)
            for _, line in ipairs(reqLines) do table.insert(rewardLines, line) end
        end
        y = self:drawSection("RECOMPENSA", rewardLines, y)
        y = self:drawRewardItemsSection(y)

        -- Progress section: same box shape as the others, plus the bar.
        local goal = math.max(1, WeekendState.goal or 1)
        local progress = math.min(WeekendState.progress or 0, goal)
        local pct = progress / goal
        local hasTimeLimit = (WeekendState.timeLimitHours or 0) > 0
        local extraLine = hasTimeLimit and 1 or 0
        local boxH = SECTION_PAD * 2 + headerH + SECTION_GAP + lineH * (1 + extraLine) + SECTION_GAP + BAR_H

        self:drawRect(PANEL_PAD, y, innerW, boxH, 0.42, 0.07, 0.07, 0.08)
        self:drawRectBorder(PANEL_PAD, y, innerW, boxH, 0.28, C_BORDER.r, C_BORDER.g, C_BORDER.b)

        local tx = PANEL_PAD + SECTION_PAD
        local ty = y + SECTION_PAD
        self:drawText("PROGRESSO", tx, ty, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_SECTION)
        ty = ty + headerH + SECTION_GAP

        local statusColor = WeekendState.completed and C_GREEN or C_TEXT
        local statusText = WeekendState.completed
            and ("Meta atingida! " .. progress .. " / " .. goal .. " zumbis")
            or (progress .. " / " .. goal .. " zumbis eliminados")
        self:drawText(statusText, tx, ty, statusColor.r, statusColor.g, statusColor.b, 1, FONT_BODY)
        ty = ty + lineH

        if hasTimeLimit then
            local timeColor = (WeekendState.timeRemaining or 0) <= 0 and { r = 0.85, g = 0.35, b = 0.35 } or C_MUTED
            self:drawText("Tempo restante: " .. formatDuration(WeekendState.timeRemaining), tx, ty, timeColor.r, timeColor.g, timeColor.b, 1, FONT_BODY)
            ty = ty + lineH
        end
        ty = ty + SECTION_GAP

        local barW = textW
        self:drawRect(tx, ty, barW, BAR_H, 0.50, 0.12, 0.12, 0.13)
        if pct > 0 then
            local fill = WeekendState.completed and C_GREEN or C_GOLD
            self:drawRect(tx, ty, math.max(2, math.floor(barW * pct)), BAR_H, 0.88, fill.r, fill.g, fill.b)
        end

        y = y + boxH
    end

    -- Height follows the content, so wrapped prose/item lists/ranking rows
    -- never overflow the frame, regardless of which tab is active.
    local targetH = y + PANEL_PAD
    if math.abs(self:getHeight() - targetH) > 1 then self:setHeight(targetH) end
    self.title = WeekendState.title or "Desafio Global"
end

function TsT_WeekendInfo:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    TsT_WeekendInfo.instance = nil
end

openInfoPanel = function()
    if TsT_WeekendInfo.instance and TsT_WeekendInfo.instance.javaObject then
        TsT_WeekendInfo.instance:close()
        return
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local ui = TsT_WeekendInfo:new(math.floor((sw - INFO_W) / 2), math.floor((sh - INFO_H) / 2), INFO_W, INFO_H)
    ui:initialise()
    ui:addToUIManager()
    ui:bringToTop()
    TsT_WeekendInfo.instance = ui
    -- Pull fresh numbers so an opened panel is never showing a stale count.
    requestSync()
end

local function ensureWidget()
    if widget and widget.javaObject then return end
    widget = TsT_WeekendIcon:new()
    widget:initialise()
    widget:addToUIManager()
    widget:bringToTop()
end

-- Exported so a sibling HUD icon (TsT_UI_FishingEvent.lua) can dock itself
-- above this one when it is showing, the same way this icon docks above
-- TsT_Client.lua's mission icon via TsT.Client.getHUDIconRect. Returns nil
-- while the challenge is inactive, so a caller can fall through to the next
-- icon down the stack instead of docking above an invisible one.
TsT.WeekendUI = TsT.WeekendUI or {}
function TsT.WeekendUI.getIconRect()
    if not (shouldShow() and widget) then return nil end
    return widget:getX(), widget:getY(), ICON_SIZE, ICON_SIZE
end

local function applyState(args)
    WeekendState.active = args.active == true
    WeekendState.completed = args.completed == true
    WeekendState.progress = tonumber(args.progress) or 0
    WeekendState.goal = tonumber(args.goal) or WeekendState.goal
    WeekendState.title = args.title or WeekendState.title
    WeekendState.description = args.description or WeekendState.description
    WeekendState.rewardDescription = args.rewardDescription or WeekendState.rewardDescription
    WeekendState.rewardItems = args.rewardItems or {}
    WeekendState.timeLimitHours = tonumber(args.timeLimitHours) or 0
    WeekendState.timeRemaining = tonumber(args.timeRemaining) or 0
    WeekendState.minKillsForReward = tonumber(args.minKillsForReward) or 0
    WeekendState.claimWindowHours = tonumber(args.claimWindowHours) or WeekendState.claimWindowHours
    -- topContributors is NOT part of this payload (see buildSyncPayload in
    -- TsT_WeekendEvent.lua) - it rides its own "RankingSync" reply instead,
    -- requested only when the player opens the Ranking tab. Left untouched
    -- here so a routine Sync never wipes an already-fetched ranking.

    -- iconPos rides only on the per-player sync (connect / RequestSync), never
    -- on the shared progress broadcast, so its absence means "no news about
    -- your placement" -- never "reset it".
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
        -- No rebuild needed: TsT_WeekendInfo:render() reads WeekendState
        -- directly every frame, same as everything else in this window.
        WeekendState.topContributors = args.topContributors or {}
        WeekendState.totalContributors = tonumber(args.totalContributors) or 0
        -- nil on purpose when the player has no kills this cycle - the render
        -- branches on it, so it must not be coerced to 0.
        WeekendState.selfRank = tonumber(args.selfRank)
        WeekendState.selfKills = tonumber(args.selfKills) or 0
        return
    end
    if command == "Announce" then
        halo(getPlayer(), args.msg or "", args.r, args.g, args.b)
        return
    end
end

-- Assigns the forward declaration near the top of the file (not a new local),
-- so openInfoPanel above resolves it as an upvalue.
requestSync = function()
    local player = getPlayer()
    if not player then return end
    if isClient() then
        sendClientCommand(player, MODULE, "RequestSync", {})
    end
end

-- Connect-time sync is a PULL: the server has no OnPlayerConnect push (see
-- the tail comment in TsT_WeekendEvent.lua) and only re-broadcasts when the
-- challenge state actually CHANGES. So a single request fired from
-- OnCreatePlayer was one lost/early message away from the icon staying
-- invisible for the whole session on a server whose challenge had been
-- running unchanged for hours -- which is precisely the "the global event
-- icon never showed up when I joined" report. OnCreatePlayer can fire before
-- the client is able to round-trip a command, so ask again until an answer
-- lands, then stop for good.
local SYNC_RETRY_TICKS = 120   -- ~2s between attempts at 60fps
local SYNC_RETRY_LIMIT = 15    -- give up after ~30s; the server is not coming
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
    -- Single player has no server to answer, so there is nothing to retry.
    if not isClient() then return end
    if retryRunning or syncReceived then return end
    retryTicks = 0
    retryCount = 0
    retryRunning = true
    Events.OnTick.Add(onSyncRetryTick)
end

-- Sent only when the player switches to the Ranking tab (see setTab in
-- TsT_WeekendInfo:createChildren) - deliberately not part of the routine
-- Sync, so the server never has to recompute/broadcast this on every kill.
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

print("[TsT] TsT_UI_WeekendEvent.lua carregado.")
