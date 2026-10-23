-- ============================================================
-- TsT_UI_FishingEvent.lua - HUD icon for the admin-controlled global fishing
-- tournament
-- Mod: The Survival Triade | Build 42
--
-- Talks to the server through module "TsT_Fishing" (see TsT_FishingEvent.lua)
-- but does NOT depend on it to decide whether the icon exists. Removing this
-- file, its server counterpart and the TsT_FishingIcon.png texture fully
-- removes the feature.
--
-- Structure is a straight clone of TsT_UI_WeekendEvent.lua (same lifecycle,
-- same drag/dock behaviour, same info-panel/tabs shape) with kills swapped
-- for kg of fish caught, plus one addition: a "cycle record" line for the
-- single biggest fish landed this cycle, which the kill challenge has no
-- equivalent of.
--
-- Including the connect-time sync retry that keeps the icon from silently
-- never appearing on join (startSyncRetry, bottom of this file).
-- ============================================================

require "ISUI/ISPanel"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"

local MODULE = "TsT_Fishing"
local ICON_SIZE = 44
local BOX_W = 190
local BOX_H = 44
local GAP = 8
-- Vertical spacing kept between this widget and whichever icon it docks on
-- top of (the Weekend challenge icon when it is showing, otherwise the
-- mission HUD icon - see getDockRect below).
local DOCK_GAP = 8
local HIDDEN_Y = -1000

local INFO_W = 420
local INFO_H = 320
local PANEL_PAD = 16
local PANEL_GAP = 12
local SECTION_PAD = 12
local SECTION_GAP = 8
local BAR_H = 8
local ITEM_ICON_SIZE = 28
local TAB_TOP_GAP = 8
local TAB_H = 24

local FONT_SECTION = UIFont.Medium
local FONT_BODY = UIFont.Small

local C_BG = { r = 0.08, g = 0.08, b = 0.10, a = 0.97 }
local C_BORDER = { r = 0.38, g = 0.38, b = 0.38, a = 1 }
local C_GOLD = { r = 0.95, g = 0.80, b = 0.20, a = 1 }
local C_GREEN = { r = 0.20, g = 0.80, b = 0.20, a = 1 }
local C_TEXT = { r = 0.88, g = 0.88, b = 0.84, a = 1 }
local C_MUTED = { r = 0.58, g = 0.58, b = 0.58, a = 1 }
local C_BLUE = { r = 0.55, g = 0.78, b = 1.00, a = 1 }

local openInfoPanel
local requestSync
local requestRanking

-- True once the server has answered at least one RequestSync this session.
-- See startSyncRetry below - same connect-time race as TsT_UI_WeekendEvent.
local syncReceived = false

local TsT_FishingIcon = ISPanel:derive("TsT_FishingIcon")
local widget = nil
local iconTexture = nil
local savedIconPos = nil

local FishingState = {
    active = false,
    completed = false,
    progress = 0,
    goal = 60,
    title = "Torneio de Pesca",
    description = "",
    rewardDescription = "",
    rewardItems = {},
    timeLimitHours = 0,
    timeRemaining = 0,
    minWeightForReward = 0,
    claimWindowHours = 48,
    -- { username, species, weightKg, lengthCm } or nil - biggest single fish
    -- landed this cycle, across every contributor, one per metric (a longer
    -- fish is not necessarily the heaviest one, and vice versa).
    cycleRecordWeight = nil,
    cycleRecordLength = nil,
    topContributors = {},
    totalContributors = 0,
    selfRank = nil,
    selfWeightKg = 0,
    selfCatches = 0,
}

local function shouldShow()
    return FishingState.active == true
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

local function formatKg(value)
    return string.format("%.2f", tonumber(value) or 0)
end

local function saveIconPosition(icon)
    savedIconPos = { x = icon:getX(), y = icon:getY() }
    local player = getPlayer()
    if player and isClient() then
        sendClientCommand(player, MODULE, "SaveIconPos", { x = savedIconPos.x, y = savedIconPos.y })
    end
end

function TsT_FishingIcon:new()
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

function TsT_FishingIcon:clampToScreen()
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    self:setX(math.max(0, math.min(sw - self:getWidth(), self:getX())))
    self:setY(math.max(0, math.min(sh - ICON_SIZE, self:getY())))
end

-- Docks above the Weekend challenge icon when it is currently showing, so the
-- two never overlap; falls back to the mission HUD icon otherwise (Weekend
-- inactive, or its UI file not installed at all).
local function getDockRect()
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

-- Where the icon sits when there is nothing to dock onto (neither the Weekend
-- icon nor the mission HUD icon exists yet this frame). Used INSTEAD of
-- bailing out of prerender, which left the panel at HIDDEN_Y - invisible for
-- the rest of the session even with a tournament running. Same reasoning and
-- same layout as fallbackPosition in TsT_UI_WeekendEvent.lua, one icon-row
-- higher so the two do not land on top of each other.
local FALLBACK_CHAT_GAP = 12

local function fallbackPosition(width)
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local stack = FALLBACK_CHAT_GAP + ICON_SIZE + (DOCK_GAP + ICON_SIZE) * 2
    local x, y
    if ISChat and ISChat.instance then
        x = ISChat.instance:getX()
        y = ISChat.instance:getY() - stack
    else
        x, y = 15, sh - 400 - stack
    end
    return math.max(0, math.min(sw - width, x)), math.max(0, math.min(sh - ICON_SIZE, y))
end

function TsT_FishingIcon:prerender()
    -- Re-raise on the hidden -> shown edge only: anything opened while this
    -- icon was parked off-screen is above it in the z-order, and repositioning
    -- alone would bring it back underneath. Mirrors TsT_UI_WeekendEvent.lua.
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

function TsT_FishingIcon:render()
    if not shouldShow() then return end

    local completed = FishingState.completed
    local borderColor = completed and { r = 0.35, g = 0.85, b = 0.35 } or { r = 0.88, g = 0.70, b = 0.20 }

    self:drawRect(0, 0, ICON_SIZE, ICON_SIZE, 0.92, 0.05, 0.05, 0.09)
    self:drawRectBorder(0, 0, ICON_SIZE, ICON_SIZE, 1, borderColor.r, borderColor.g, borderColor.b)
    if iconTexture == nil then
        iconTexture = getTexture("media/textures/UI/TsT_FishingIcon.png") or false
    end
    if iconTexture then
        self:drawTextureScaled(iconTexture, 2, 2, ICON_SIZE - 4, ICON_SIZE - 4, 1)
    else
        self:drawTextCentre("PESCA", ICON_SIZE / 2, ICON_SIZE / 2 - 8, 0.95, 0.82, 0.22, 1, UIFont.Small)
    end

    local boxX = ICON_SIZE + GAP
    self:drawRect(boxX, 0, BOX_W, BOX_H, 0.85, 0.05, 0.05, 0.08)
    self:drawRectBorder(boxX, 0, BOX_W, BOX_H, 1, borderColor.r, borderColor.g, borderColor.b)

    local title = completed and "Concluido!" or (FishingState.title or "Torneio de Pesca")
    title = ellipsizeText(title, UIFont.Small, BOX_W - 8)
    self:drawTextCentre(title, boxX + BOX_W / 2, 4, borderColor.r, borderColor.g, borderColor.b, 1, UIFont.Small)
    -- goal <= 0 means "sem meta" (see TsT_FishingEvent.lua's applyConfig) -
    -- there is nothing to show a fraction of, so this just reports the
    -- running total instead of a fake "/ 0 kg".
    local line = (FishingState.goal or 0) > 0
        and (formatKg(FishingState.progress) .. " / " .. tostring(FishingState.goal) .. " kg")
        or (formatKg(FishingState.progress) .. " kg pescados")
    self:drawTextCentre(line, boxX + BOX_W / 2, 22, 0.9, 0.9, 0.9, 1, UIFont.Small)
end

function TsT_FishingIcon:onMouseDown(x, y)
    if not shouldShow() then return end
    self:bringToTop()
    self._dragging = true
    self._hasMoved = false
    return true
end

function TsT_FishingIcon:onMouseMove(dx, dy)
    if not self._dragging then return end
    if math.abs(dx) + math.abs(dy) > 0 then self._hasMoved = true end
    self:setX(self:getX() + dx)
    self:setY(self:getY() + dy)
    self:clampToScreen()
end

function TsT_FishingIcon:onMouseMoveOutside(dx, dy)
    if self._dragging then self:onMouseMove(dx, dy) end
end

function TsT_FishingIcon:onMouseUp(x, y)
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

function TsT_FishingIcon:onMouseUpOutside(x, y)
    local moved = self._hasMoved
    self._dragging = false
    self._hasMoved = false
    if moved then saveIconPosition(self) end
end

-- ------------------------------------------------------------
-- Info panel: what the event is, what the reward is, where it stands.
-- ------------------------------------------------------------

local TsT_FishingInfo = ISCollapsableWindow:derive("TsT_FishingInfo")
TsT_FishingInfo.instance = nil

function TsT_FishingInfo:new(x, y, w, h)
    local o = ISCollapsableWindow:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self
    o.title = FishingState.title or "Torneio de Pesca"
    o.resizable = false
    o.backgroundColor = C_BG
    o.borderColor = C_BORDER
    o.activeTab = "info"
    return o
end

function TsT_FishingInfo:createChildren()
    ISCollapsableWindow.createChildren(self)

    local window = self
    local function setTab(tab)
        window.activeTab = tab
        window:updateTabStyles()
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

function TsT_FishingInfo:updateTabStyles()
    local function style(btn, active)
        if not btn then return end
        btn.backgroundColor = active and { r = 0.22, g = 0.22, b = 0.30, a = 1 } or { r = 0.10, g = 0.10, b = 0.13, a = 1 }
        btn.borderColor = active and C_GOLD or C_BORDER
    end
    style(self.tabInfoBtn, self.activeTab ~= "ranking")
    style(self.tabRankingBtn, self.activeTab == "ranking")
end

function TsT_FishingInfo:drawSection(title, lines, y)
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

function TsT_FishingInfo:drawRewardItemsSection(y)
    local items = FishingState.rewardItems or {}
    if #items == 0 then return y end

    local innerW = self:getWidth() - PANEL_PAD * 2
    local headerH = fontHeight(FONT_SECTION)
    local lineH = fontHeight(FONT_BODY)
    local rowH = math.max(ITEM_ICON_SIZE, fontHeight(FONT_BODY)) + 6
    local noteLines = wrapText(
        "Resgate na aba Evento do mod de missoes. A premiacao continua disponivel mesmo depois do torneio encerrar, " ..
        "por ate " .. tostring(FishingState.claimWindowHours or 48) .. "h a partir do encerramento - depois disso ela e perdida.",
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

-- Cycle-record section: the biggest single fish landed so far this cycle,
-- one line per metric (weight and length) since they don't always agree on
-- the same fish. Own bordered box, drawn only once someone has actually
-- caught something - both FishingState.cycleRecordWeight/Length stay nil
-- until then.
-- record.species may already come pre-dressed with its own length suffix
-- (e.g. "Robalo Grande - 32cm" - see TsT_FishingEvent.lua's fishLabel), so
-- appending "- Xcm" unconditionally used to print it twice; only append it
-- here when it's not already in there.
local function formatRecordLine(prefix, record)
    if not record then return nil end
    local species = tostring(record.species or "Peixe")
    local lengthTxt = ""
    if record.lengthCm and not string.find(species, tostring(record.lengthCm) .. "cm", 1, true) then
        lengthTxt = " - " .. tostring(record.lengthCm) .. "cm"
    end
    return prefix .. tostring(record.username or "?") .. ": " .. species .. lengthTxt ..
        "  (" .. formatKg(record.weightKg) .. "kg)"
end

function TsT_FishingInfo:drawCycleRecordSection(y)
    local weightRecord = FishingState.cycleRecordWeight
    local lengthRecord = FishingState.cycleRecordLength
    if not weightRecord and not lengthRecord then return y end

    local rawLines = {}
    if weightRecord then table.insert(rawLines, formatRecordLine("Mais pesado - ", weightRecord)) end
    if lengthRecord then table.insert(rawLines, formatRecordLine("Mais comprido - ", lengthRecord)) end

    local innerW = self:getWidth() - PANEL_PAD * 2
    local textW = innerW - SECTION_PAD * 2
    local headerH = fontHeight(FONT_SECTION)
    local lineH = fontHeight(FONT_BODY)

    -- Wrapped instead of ellipsized: ellipsizeText cuts from the tail, which
    -- is exactly where the "(Ykg)" / "Xcm" figures live, so a long username
    -- or species used to eat the very numbers this section exists to show.
    local lines = {}
    for _, raw in ipairs(rawLines) do
        for _, wrapped in ipairs(wrapText(raw, FONT_BODY, textW)) do
            table.insert(lines, wrapped)
        end
    end

    local boxH = SECTION_PAD * 2 + headerH + SECTION_GAP + lineH * #lines

    self:drawRect(PANEL_PAD, y, innerW, boxH, 0.42, 0.07, 0.07, 0.08)
    self:drawRectBorder(PANEL_PAD, y, innerW, boxH, 0.28, C_BORDER.r, C_BORDER.g, C_BORDER.b)

    local tx = PANEL_PAD + SECTION_PAD
    local ty = y + SECTION_PAD
    self:drawText("RECORDES DO CICLO", tx, ty, C_BLUE.r, C_BLUE.g, C_BLUE.b, 1, FONT_SECTION)
    ty = ty + headerH + SECTION_GAP

    for _, line in ipairs(lines) do
        self:drawText(line, tx, ty, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
        ty = ty + lineH
    end

    return y + boxH + PANEL_GAP
end

function TsT_FishingInfo:drawRankingSection(y)
    local innerW = self:getWidth() - PANEL_PAD * 2
    local headerH = fontHeight(FONT_SECTION)
    local lineH = fontHeight(FONT_BODY)
    local contributors = FishingState.topContributors or {}
    local rowCount = math.max(1, #contributors)
    local boxH = SECTION_PAD * 2 + headerH + SECTION_GAP + (rowCount * lineH)
        + SECTION_GAP + 1 + SECTION_GAP + lineH

    self:drawRect(PANEL_PAD, y, innerW, boxH, 0.42, 0.07, 0.07, 0.08)
    self:drawRectBorder(PANEL_PAD, y, innerW, boxH, 0.28, C_BORDER.r, C_BORDER.g, C_BORDER.b)

    local tx = PANEL_PAD + SECTION_PAD
    local ty = y + SECTION_PAD
    self:drawText("MAIORES CONTRIBUINTES (KG)", tx, ty, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_SECTION)
    ty = ty + headerH + SECTION_GAP

    local player = getPlayer()
    local myUsername = player and player.getUsername and player:getUsername()
    local nameMaxW = innerW - SECTION_PAD * 2 - 110

    if #contributors == 0 then
        self:drawText("Ninguem contribuiu ainda neste ciclo.", tx, ty, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
        ty = ty + lineH
    else
        for i, c in ipairs(contributors) do
            local isMe = myUsername and string.lower(myUsername) == string.lower(tostring(c.username or ""))
            local color = isMe and C_GOLD or C_TEXT
            local label = ellipsizeText(tostring(i) .. ". " .. tostring(c.username) .. (isMe and " (voce)" or ""), FONT_BODY, nameMaxW)
            self:drawText(label, tx, ty, color.r, color.g, color.b, 1, FONT_BODY)
            self:drawText(formatKg(c.weightKg) .. "kg (" .. tostring(c.catches or 0) .. ")", tx + nameMaxW + 10, ty, color.r, color.g, color.b, 1, FONT_BODY)
            ty = ty + lineH
        end
    end

    ty = ty + SECTION_GAP
    self:drawRect(tx, ty, innerW - SECTION_PAD * 2, 1, 0.35, C_BORDER.r, C_BORDER.g, C_BORDER.b)
    ty = ty + 1 + SECTION_GAP

    if FishingState.selfRank then
        local total = FishingState.totalContributors or FishingState.selfRank
        local label = ellipsizeText("Sua posicao: #" .. tostring(FishingState.selfRank) .. " de " .. tostring(total), FONT_BODY, nameMaxW)
        self:drawText(label, tx, ty, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_BODY)
        self:drawText(formatKg(FishingState.selfWeightKg or 0) .. "kg (" .. tostring(FishingState.selfCatches or 0) .. ")", tx + nameMaxW + 10, ty, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_BODY)
    else
        self:drawText("Sua posicao: voce ainda nao pontuou neste ciclo.", tx, ty, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_BODY)
    end
    ty = ty + lineH

    return y + boxH + PANEL_GAP
end

function TsT_FishingInfo:render()
    ISCollapsableWindow.render(self)

    local innerW = self:getWidth() - PANEL_PAD * 2
    local textW = innerW - SECTION_PAD * 2
    local headerH = fontHeight(FONT_SECTION)
    local lineH = fontHeight(FONT_BODY)
    local y = self:titleBarHeight() + TAB_TOP_GAP + TAB_H + PANEL_GAP

    if self.activeTab == "ranking" then
        y = self:drawRankingSection(y)
    else
        y = self:drawSection("COMO FUNCIONA", wrapText(FishingState.description, FONT_BODY, textW), y)

        local rewardLines = wrapText(FishingState.rewardDescription, FONT_BODY, textW)
        if (FishingState.minWeightForReward or 0) > 0 then
            local reqLines = wrapText("Requisito: pelo menos " .. formatKg(FishingState.minWeightForReward) .. "kg pessoais neste ciclo para receber a premiacao.", FONT_BODY, textW)
            for _, line in ipairs(reqLines) do table.insert(rewardLines, line) end
        end
        y = self:drawSection("RECOMPENSA", rewardLines, y)
        y = self:drawRewardItemsSection(y)
        y = self:drawCycleRecordSection(y)

        -- goal <= 0 means "sem meta" (torneio guiado so por tempo/admin - see
        -- TsT_FishingEvent.lua's applyConfig): no fraction to show, no bar,
        -- and "completed" never becomes true for this cycle shape (it closes
        -- via time limit or admin stop instead - see that file's closeCycle).
        local hasGoal = (FishingState.goal or 0) > 0
        local hasTimeLimit = (FishingState.timeLimitHours or 0) > 0
        local extraLine = hasTimeLimit and 1 or 0

        local statusText
        if hasGoal then
            local goal = FishingState.goal
            local progress = math.min(FishingState.progress or 0, goal)
            statusText = FishingState.completed
                and ("Meta atingida! " .. formatKg(progress) .. " / " .. tostring(goal) .. " kg")
                or (formatKg(progress) .. " / " .. tostring(goal) .. " kg de peixe pescado")
        else
            statusText = "Sem meta de peso - " .. formatKg(FishingState.progress or 0) .. " kg pescados. Vale pelo ranking ate o torneio encerrar."
        end
        -- "Sem meta" wording grows with the progress figure and can exceed
        -- one line at this panel width - wrap it like every other section
        -- instead of letting drawText run past the box (and the window).
        local statusLines = wrapText(statusText, FONT_BODY, textW)
        local boxH = SECTION_PAD * 2 + headerH + SECTION_GAP + lineH * (#statusLines + extraLine) + SECTION_GAP
            + (hasGoal and BAR_H or 0)

        self:drawRect(PANEL_PAD, y, innerW, boxH, 0.42, 0.07, 0.07, 0.08)
        self:drawRectBorder(PANEL_PAD, y, innerW, boxH, 0.28, C_BORDER.r, C_BORDER.g, C_BORDER.b)

        local tx = PANEL_PAD + SECTION_PAD
        local ty = y + SECTION_PAD
        self:drawText("PROGRESSO", tx, ty, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_SECTION)
        ty = ty + headerH + SECTION_GAP

        local statusColor = FishingState.completed and C_GREEN or C_TEXT
        for _, line in ipairs(statusLines) do
            self:drawText(line, tx, ty, statusColor.r, statusColor.g, statusColor.b, 1, FONT_BODY)
            ty = ty + lineH
        end

        if hasTimeLimit then
            local timeColor = (FishingState.timeRemaining or 0) <= 0 and { r = 0.85, g = 0.35, b = 0.35 } or C_MUTED
            self:drawText("Tempo restante: " .. formatDuration(FishingState.timeRemaining), tx, ty, timeColor.r, timeColor.g, timeColor.b, 1, FONT_BODY)
            ty = ty + lineH
        end
        ty = ty + SECTION_GAP

        if hasGoal then
            local pct = math.min(FishingState.progress or 0, FishingState.goal) / FishingState.goal
            local barW = textW
            self:drawRect(tx, ty, barW, BAR_H, 0.50, 0.12, 0.12, 0.13)
            if pct > 0 then
                local fill = FishingState.completed and C_GREEN or C_GOLD
                self:drawRect(tx, ty, math.max(2, math.floor(barW * pct)), BAR_H, 0.88, fill.r, fill.g, fill.b)
            end
        end

        y = y + boxH
    end

    local targetH = y + PANEL_PAD
    if math.abs(self:getHeight() - targetH) > 1 then self:setHeight(targetH) end
    self.title = FishingState.title or "Torneio de Pesca"
end

function TsT_FishingInfo:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    TsT_FishingInfo.instance = nil
end

openInfoPanel = function()
    if TsT_FishingInfo.instance and TsT_FishingInfo.instance.javaObject then
        TsT_FishingInfo.instance:close()
        return
    end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local ui = TsT_FishingInfo:new(math.floor((sw - INFO_W) / 2), math.floor((sh - INFO_H) / 2), INFO_W, INFO_H)
    ui:initialise()
    ui:addToUIManager()
    ui:bringToTop()
    TsT_FishingInfo.instance = ui
    requestSync()
end

local function ensureWidget()
    if widget and widget.javaObject then return end
    widget = TsT_FishingIcon:new()
    widget:initialise()
    widget:addToUIManager()
    widget:bringToTop()
end

local function applyState(args)
    FishingState.active = args.active == true
    FishingState.completed = args.completed == true
    FishingState.progress = tonumber(args.progress) or 0
    FishingState.goal = tonumber(args.goal) or FishingState.goal
    FishingState.title = args.title or FishingState.title
    FishingState.description = args.description or FishingState.description
    FishingState.rewardDescription = args.rewardDescription or FishingState.rewardDescription
    FishingState.rewardItems = args.rewardItems or {}
    FishingState.timeLimitHours = tonumber(args.timeLimitHours) or 0
    FishingState.timeRemaining = tonumber(args.timeRemaining) or 0
    FishingState.minWeightForReward = tonumber(args.minWeightForReward) or 0
    FishingState.claimWindowHours = tonumber(args.claimWindowHours) or FishingState.claimWindowHours
    FishingState.cycleRecordWeight = args.cycleRecordWeight
    FishingState.cycleRecordLength = args.cycleRecordLength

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
        FishingState.topContributors = args.topContributors or {}
        FishingState.totalContributors = tonumber(args.totalContributors) or 0
        FishingState.selfRank = tonumber(args.selfRank)
        FishingState.selfWeightKg = tonumber(args.selfWeightKg) or 0
        FishingState.selfCatches = tonumber(args.selfCatches) or 0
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

-- Same connect-time race as TsT_UI_WeekendEvent.lua: sync is pull-only and
-- the server only re-broadcasts on a state change, so one lost request at
-- OnCreatePlayer meant no icon for the whole session. Retry until an answer
-- arrives, then stop.
local SYNC_RETRY_TICKS = 120   -- ~2s between attempts at 60fps
local SYNC_RETRY_LIMIT = 15    -- give up after ~30s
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

print("[TsT] TsT_UI_FishingEvent.lua carregado.")
