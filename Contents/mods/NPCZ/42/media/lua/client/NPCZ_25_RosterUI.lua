-- NPCZ, client: the NPCs panel.
--
-- A list of every NPC the player may watch (NPCZ.Roster), most urgent first,
-- and the details of the one selected: health, food, water, the pantry, how
-- long it all lasts, and a supplies handover when the NPC is close enough.
--
-- Vanilla widgets underneath, NeatUI helpers on top when the framework is
-- active (NeatTool.truncateText); the panel works the same without it.

if isServer() and not isClient() then return end

require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"

NPCZ = NPCZ or {}
NPCZ.RosterUI = NPCZ.RosterUI or {}

local UI = NPCZ.RosterUI
local Roster = NPCZ.Roster
local C = NPCZ.Client

-- ------------------------------------------------------------ constants

local PAD = 16
local GAP = 12
local LIST_W = 272
local WIN_W = 752
local BAR_H = 8

local FONT_TITLE = UIFont.Medium
local FONT_BODY = UIFont.Small
local FONT_META = UIFont.NewSmall
local FH_BODY = getTextManager():getFontHeight(FONT_BODY)
local FH_META = getTextManager():getFontHeight(FONT_META)
local FH_TITLE = getTextManager():getFontHeight(FONT_TITLE)
local ROW_H = math.ceil((FH_BODY + FH_META + BAR_H + 16) / 4) * 4

-- Everything below is measured from the player's font size: a larger UI
-- font must grow the columns and the window, never draw over its neighbours.
local function up4(n) return math.ceil(n / 4) * 4 end
local function textW(font, text) return getTextManager():MeasureStringX(font, text) end

local BTN_H = math.max(24, up4(FH_BODY + 8))
local LINE_H = FH_BODY + 4
local BARLINE_H = FH_BODY + 8

local LABELS = { "Vida", "Comida", "Agua", "Confianca", "Despensa", "Comida dura", "Agua dura",
    "Carteira", "Funcao", "Posto", "Contratado por", "Arma", "Municao", "Local", "Ordens" }
local LABEL_W = 0
for index = 1, #LABELS do LABEL_W = math.max(LABEL_W, textW(FONT_BODY, LABELS[index])) end
LABEL_W = up4(LABEL_W + GAP)
local PCT_W = up4(textW(FONT_BODY, "100%") + 8)

-- Detail panel, top to bottom: name, state, three bars, pantry + two
-- forecasts, up to eight facts, the handover button.
local DETAIL_H = PAD + FH_TITLE + 4 + FH_BODY + GAP
    + BARLINE_H * 4 + 4
    + LINE_H * 4 + GAP
    + LINE_H * 8 + GAP
    + BTN_H + PAD

local function buttonW(text) return up4(textW(FONT_BODY, text) + 24) end

local COL_TEXT = { r = 1, g = 1, b = 1 }
local COL_LABEL = { r = 0.7, g = 0.7, b = 0.7 }
local COL_DIM = { r = 0.5, g = 0.5, b = 0.5 }
local COL_BORDER = { r = 0.4, g = 0.4, b = 0.4 }
local COL_ACCENT = { r = 0.95, g = 0.5, b = 0.1 }
local COL_GOOD = { r = 0.45, g = 0.75, b = 0.4 }
local COL_WARN = { r = 0.95, g = 0.75, b = 0.2 }
local COL_BAD = { r = 0.9, g = 0.2, b = 0.2 }
local COL_TRUST = { r = 0.4, g = 0.65, b = 0.95 }

local URGENCY_COL = { [0] = COL_GOOD, [1] = COL_WARN, [2] = COL_ACCENT, [3] = COL_BAD }

local function needColor(value)
    value = tonumber(value) or 0
    if value <= NPCZ.NEED_STARVING_AT then return COL_BAD end
    if value <= NPCZ.NEED_HUNGRY_AT then return COL_WARN end
    return COL_GOOD
end

local function hpColor(value)
    value = tonumber(value) or 100
    if value < 25 then return COL_BAD end
    if value < 50 then return COL_WARN end
    return COL_GOOD
end

local function truncate(text, width, font)
    text = tostring(text or "")
    if NeatTool and NeatTool.truncateText then
        local ok, out = pcall(NeatTool.truncateText, text, width, font, "...")
        if ok and out then return out end
    end
    local tm = getTextManager()
    if tm:MeasureStringX(font, text) <= width then return text end
    while #text > 0 and tm:MeasureStringX(font, text .. "...") > width do
        text = string.sub(text, 1, #text - 1)
    end
    return text .. "..."
end

-- A 0-100 bar with a background track; `marks` draws thin ticks (the hungry
-- and starving thresholds).
local function drawBar(el, x, y, w, h, value, color, marks)
    value = NPCZ.clamp(value, 0, 100, 0)
    el:drawRect(x, y, w, h, 0.6, 0.1, 0.1, 0.1)
    local fill = math.floor(w * value / 100)
    if fill > 0 then el:drawRect(x, y, fill, h, 0.9, color.r, color.g, color.b) end
    for index = 1, #(marks or {}) do
        local mx = x + math.floor(w * marks[index] / 100)
        el:drawRect(mx, y, 1, h, 0.8, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)
    end
    el:drawRectBorder(x, y, w, h, 0.8, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)
end

local NEED_MARKS = { NPCZ.NEED_STARVING_AT, NPCZ.NEED_HUNGRY_AT }

-- Shared with the interaction panel (NPCZ_26_Interact), so both draw the
-- same bars in the same colours.
UI.drawBar = drawBar
UI.needColor = needColor
UI.hpColor = hpColor
UI.truncate = truncate
UI.NEED_MARKS = NEED_MARKS
UI.COL = {
    text = COL_TEXT, label = COL_LABEL, dim = COL_DIM, border = COL_BORDER,
    accent = COL_ACCENT, good = COL_GOOD, warn = COL_WARN, bad = COL_BAD, trust = COL_TRUST,
}
UI.URGENCY_COL = URGENCY_COL

local function playerDistance(row)
    local player = getPlayer and getPlayer()
    if player == nil or row.x == nil then return nil end
    local px, py = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY")
    if px == nil then return nil end
    return math.sqrt(NPCZ.distance2(px, py, row.x, row.y))
end

-- The body when it is here and close enough for a handover.
local function reachableBody(row)
    local entry = C.bodyById(row.id)
    if entry == nil then return nil, "Longe demais: o NPC precisa estar perto de voce." end
    local player = getPlayer and getPlayer()
    local px, py = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY")
    local bx, by = NPCZ.invoke(entry.zed, "getX"), NPCZ.invoke(entry.zed, "getY")
    local range = NPCZ.sandboxNumber("InteractRange", 1, 20, NPCZ.INTERACT_RANGE)
    if px == nil or bx == nil or NPCZ.distance2(px, py, bx, by) > range * range then
        return nil, "Chegue a " .. tostring(math.floor(range)) .. " tiles do NPC para interagir."
    end
    return entry, nil
end

-- ---------------------------------------------------------------- list

local function drawRow(list, y, item, alt)
    local row = item.item
    local w = list:getWidth()
    local h = list.itemheight
    local selected = list.items[list.selected] == item

    if selected then
        list:drawRect(0, y, w, h, 0.3, COL_ACCENT.r, COL_ACCENT.g, COL_ACCENT.b)
    elseif alt then
        list:drawRect(0, y, w, h, 0.15, 0.3, 0.3, 0.3)
    end
    list:drawRect(0, y + h - 1, w, 1, 0.4, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)

    local urgency = URGENCY_COL[Roster.urgency(row)] or COL_GOOD
    list:drawRect(8, y + 8 + math.floor((FH_BODY - 8) / 2), 8, 8, 1, urgency.r, urgency.g, urgency.b)

    local textX = 24
    local textW = w - textX - 8
    list:drawText(truncate(row.name or "?", textW, FONT_BODY), textX, y + 8,
        COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT_BODY)
    list:drawText(truncate(row.label or row.role or "", textW, FONT_META), textX, y + 8 + FH_BODY,
        COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT_META)

    -- Three mini bars: health, food, water.
    local barY = y + h - BAR_H - 8
    local barW = math.floor((textW - 8) / 3)
    drawBar(list, textX, barY, barW, BAR_H - 4, row.hp, hpColor(row.hp))
    drawBar(list, textX + barW + 4, barY, barW, BAR_H - 4, row.food, needColor(row.food))
    drawBar(list, textX + (barW + 4) * 2, barY, barW, BAR_H - 4, row.water, needColor(row.water))
    return y + h
end

-- --------------------------------------------------------------- detail

NPCZ_RosterDetail = ISPanel:derive("NPCZ_RosterDetail")

function NPCZ_RosterDetail:new(x, y, w, h, window)
    local o = ISPanel:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self
    o.window = window
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.4 }
    o.borderColor = { r = COL_BORDER.r, g = COL_BORDER.g, b = COL_BORDER.b, a = 1 }
    return o
end

function NPCZ_RosterDetail:createChildren()
    ISPanel.createChildren(self)
    self.deliver = ISButton:new(PAD, self.height - PAD - BTN_H, self.width - PAD * 2, BTN_H,
        "Interagir", self, NPCZ_RosterDetail.onDeliver)
    self.deliver:initialise()
    self.deliver:instantiate()
    self:addChild(self.deliver)
end

function NPCZ_RosterDetail:onDeliver()
    local row = self.window:selectedRow()
    if row == nil then return end
    local entry = reachableBody(row)
    if entry == nil then return end
    if NPCZ.Interact and NPCZ.Interact.open then
        NPCZ.Interact.open(getPlayer(), { zed = entry.zed, stamp = entry.stamp, summary = C.get(row.id) })
    elseif NPCZ.Menu and NPCZ.Menu.deliver then
        NPCZ.Menu.deliver(getPlayer(), entry)
        self.window.refreshAfter = NPCZ.msNow() + 2500
    end
end

local function line(panel, label, value, y, valueColor)
    -- Never into the button's strip: a line that would not fit is left out.
    if y + LINE_H > panel.deliver:getY() - 4 then return y end
    panel:drawText(label, PAD, y, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT_BODY)
    local color = valueColor or COL_TEXT
    panel:drawText(truncate(value, panel.width - PAD * 2 - LABEL_W, FONT_BODY), PAD + LABEL_W, y,
        color.r, color.g, color.b, 1, FONT_BODY)
    return y + LINE_H
end

local function barLine(panel, label, value, y, color, marks)
    panel:drawText(label, PAD, y, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT_BODY)
    local barX = PAD + LABEL_W
    local barW = panel.width - PAD * 2 - LABEL_W - PCT_W
    drawBar(panel, barX, y + math.floor((FH_BODY - BAR_H) / 2), barW, BAR_H, value, color, marks)
    panel:drawTextRight(tostring(math.floor(tonumber(value) or 0)) .. "%", panel.width - PAD, y,
        COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT_BODY)
    return y + BARLINE_H
end

function NPCZ_RosterDetail:render()
    ISPanel.render(self)
    local row = self.window:selectedRow()
    if row == nil then
        self.deliver:setVisible(false)
        local text = #Roster.list() == 0 and "Nenhum NPC para acompanhar."
            or (#self.window.list.items == 0 and "Nenhum NPC nesta aba." or "Selecione um NPC na lista.")
        self:drawTextCentre(text, self.width / 2, math.floor(self.height / 2 - FH_BODY / 2),
            COL_DIM.r, COL_DIM.g, COL_DIM.b, 1, FONT_BODY)
        return
    end
    self.deliver:setVisible(true)

    local y = PAD
    local badge = row.veteran and "  Veterano" or ""
    local badgeW = badge ~= "" and textW(FONT_BODY, badge) or 0
    local nameText = truncate(row.name or "?", self.width - PAD * 2 - badgeW, FONT_TITLE)
    self:drawText(nameText, PAD, y, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT_TITLE)
    if badge ~= "" then
        local vc = Roster.VETERAN_COL
        self:drawText(badge, PAD + textW(FONT_TITLE, nameText), y + FH_TITLE - FH_BODY,
            vc.r, vc.g, vc.b, 1, FONT_BODY)
    end
    y = y + FH_TITLE + 4
    local urgency = URGENCY_COL[Roster.urgency(row)] or COL_GOOD
    self:drawText(Roster.stateText(row), PAD, y, urgency.r, urgency.g, urgency.b, 1, FONT_BODY)
    y = y + FH_BODY + GAP

    y = barLine(self, "Vida", row.hp, y, hpColor(row.hp))
    y = barLine(self, "Comida", row.food, y, needColor(row.food), NEED_MARKS)
    y = barLine(self, "Agua", row.water, y, needColor(row.water), NEED_MARKS)
    y = barLine(self, "Confianca", row.trust, y, COL_TRUST)
    y = y + 4

    local supplies = row.supplies or {}
    local cap = tonumber(row.cap) or NPCZ.SUPPLY_CAP
    y = line(self, "Despensa", "comida " .. tostring(supplies.food or 0) .. "/" .. cap
        .. "   agua " .. tostring(supplies.water or 0) .. "/" .. cap, y)
    local forecast = row.forecast or {}
    y = line(self, "Comida dura", Roster.hoursText(forecast.foodHours), y,
        (forecast.foodHours and forecast.foodHours < 24) and COL_WARN or nil)
    y = line(self, "Agua dura", Roster.hoursText(forecast.waterHours), y,
        (forecast.waterHours and forecast.waterHours < 24) and COL_WARN or nil)
    local walletLevel, walletText = Roster.walletWarning(row)
    if walletText then
        y = line(self, "Carteira", walletText, y, walletLevel >= 2 and COL_BAD or (walletLevel == 1 and COL_WARN or nil))
    end
    y = y + GAP

    local meta = row.meta or {}
    y = line(self, "Funcao", tostring(row.role or "-"), y)
    if row.label then y = line(self, "Posto", tostring(row.label), y) end
    if meta.hiredBy and meta.hiredBy ~= "" then y = line(self, "Contratado por", tostring(meta.hiredBy), y) end
    local weapon = row.weapon and string.gsub(tostring(row.weapon), "^Base%.", "") or "-"
    y = line(self, "Arma", weapon, y)
    local ammoLevel, ammoText = Roster.ammoWarning(row)
    if ammoText then
        y = line(self, "Municao", ammoText, y, ammoLevel >= 2 and COL_BAD or (ammoLevel == 1 and COL_WARN or nil))
    end
    local distance = playerDistance(row)
    local where = tostring(math.floor(row.x or 0)) .. ", " .. tostring(math.floor(row.y or 0))
    if distance then where = where .. "  (" .. tostring(math.floor(distance)) .. " tiles)" end
    y = line(self, "Local", where, y)
    y = line(self, "Zumbis mortos", tostring(math.floor(tonumber(row.kills) or 0)), y)

    line(self, "Ordens", Roster.ordersText(row), y)

    local entry, why = reachableBody(row)
    self.deliver:setEnable(entry ~= nil)
    self.deliver.tooltip = why
end

-- --------------------------------------------------------------- window

NPCZ_RosterWindow = ISCollapsableWindow:derive("NPCZ_RosterWindow")

function NPCZ_RosterWindow:new(x, y)
    local o = ISCollapsableWindow:new(x, y, WIN_W, 100)
    setmetatable(o, self)
    self.__index = self
    -- As tall as the detail panel needs, within the screen.
    local wanted = o:titleBarHeight() + PAD + BTN_H + GAP + DETAIL_H + PAD
    o.height = math.min(wanted, getCore():getScreenHeight() - 32)
    o.title = "NPCs"
    o.resizable = false
    o.onlyAttention = false
    -- Staff get two tabs: outpost NPCs and event (bandit) NPCs.
    o.tab = "outpost"
    o.hasTabs = false
    o.selectedId = nil
    o.shownVersion = -1
    o.shownFilter = nil
    o.refreshAfter = nil
    return o
end

-- Top of the filter row: below the tab row when the tabs are there.
function NPCZ_RosterWindow:rowTop()
    local top = self:titleBarHeight() + PAD
    if self.hasTabs then top = top + BTN_H + 4 end
    return top
end

-- As tall as the detail panel needs, within the screen.
function NPCZ_RosterWindow:wantedHeight()
    return math.min(self:rowTop() + BTN_H + GAP + DETAIL_H + PAD, getCore():getScreenHeight() - 32)
end

-- Staff status arrived (or went) after the window was built: add or drop the
-- tab row and move everything under it.
function NPCZ_RosterWindow:relayout()
    local rowY = self:rowTop()
    self:setHeight(self:wantedHeight())
    for _, el in ipairs({ self.allBtn, self.attnBtn, self.search, self.refreshBtn, self.eventsBtn }) do
        el:setY(rowY)
    end
    self.outpostBtn:setVisible(self.hasTabs)
    self.eventBtn:setVisible(self.hasTabs)
    if not self.hasTabs then
        self.tab = "outpost"
        self.shownFilter = nil
    end
    local bodyY = rowY + BTN_H + GAP
    local bodyH = self.height - bodyY - PAD
    self.list:setY(bodyY)
    self.list:setHeight(bodyH)
    if self.list.vscroll then self.list.vscroll:setHeight(bodyH) end
    self.detail:setY(bodyY)
    self.detail:setHeight(bodyH)
    self.detail.deliver:setY(bodyH - PAD - BTN_H)
end

function NPCZ_RosterWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    local top = self:titleBarHeight() + PAD

    local allW, attnW, refreshW = buttonW("Todos"), buttonW("Atencao"), buttonW("Atualizar")
    self.allBtn = ISButton:new(PAD, top, allW, BTN_H, "Todos", self, NPCZ_RosterWindow.onFilter)
    self.allBtn.internal = "all"
    self.attnBtn = ISButton:new(PAD + allW + 4, top, attnW, BTN_H, "Atencao", self, NPCZ_RosterWindow.onFilter)
    self.attnBtn.internal = "attention"
    local searchX = PAD + allW + 4 + attnW + GAP
    self.search = ISTextEntryBox:new("", searchX, top, 192, BTN_H)
    self.refreshBtn = ISButton:new(self.width - PAD - refreshW, top, refreshW, BTN_H, "Atualizar", self, NPCZ_RosterWindow.onRefresh)
    self.refreshW = refreshW
    for _, el in ipairs({ self.allBtn, self.attnBtn, self.search, self.refreshBtn }) do
        el:initialise()
        el:instantiate()
        self:addChild(el)
    end
    self.search.tooltip = "Buscar por nome ou posto"

    -- Staff: the NPC events window (NPCZ_31_EventsAdmin), after the search.
    local eventsW = buttonW("Eventos")
    self.eventsBtn = ISButton:new(searchX + 192 + GAP, top, eventsW, BTN_H, "Eventos", self, NPCZ_RosterWindow.onEvents)
    self.eventsBtn:initialise()
    self.eventsBtn:instantiate()
    self.eventsBtn.tooltip = "Eventos de NPC: locais, eventos automaticos e eventos ativos (admin)"
    self.eventsBtn:setVisible(false)
    self:addChild(self.eventsBtn)

    -- Tabs (staff only): above the filter row, placed by layout().
    local tabW = buttonW("NPCs de evento (999)")
    self.outpostBtn = ISButton:new(PAD, top, tabW, BTN_H, "NPCs de outpost", self, NPCZ_RosterWindow.onTab)
    self.outpostBtn.internal = "outpost"
    self.eventBtn = ISButton:new(PAD + tabW + 4, top, tabW, BTN_H, "NPCs de evento", self, NPCZ_RosterWindow.onTab)
    self.eventBtn.internal = "event"
    for _, el in ipairs({ self.outpostBtn, self.eventBtn }) do
        el:initialise()
        el:instantiate()
        el:setVisible(false)
        self:addChild(el)
    end
    self.hasTabs = Roster.isStaff()
    local rowY = self:rowTop()
    self:setHeight(self:wantedHeight())
    for _, el in ipairs({ self.allBtn, self.attnBtn, self.search, self.refreshBtn, self.eventsBtn }) do
        el:setY(rowY)
    end
    self.outpostBtn:setVisible(self.hasTabs)
    self.eventBtn:setVisible(self.hasTabs)

    local bodyY = rowY + BTN_H + GAP
    local bodyH = self.height - bodyY - PAD
    self.list = ISScrollingListBox:new(PAD, bodyY, LIST_W, bodyH)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = ROW_H
    self.list.font = FONT_BODY
    self.list.drawBorder = true
    self.list.doDrawItem = drawRow
    self.list:setOnMouseDownFunction(self, NPCZ_RosterWindow.onPick)
    self:addChild(self.list)

    local detailX = PAD + LIST_W + GAP
    self.detail = NPCZ_RosterDetail:new(detailX, bodyY, self.width - detailX - PAD, bodyH, self)
    self.detail:initialise()
    self:addChild(self.detail)

    self:paintFilter()
end

function NPCZ_RosterWindow:paintFilter()
    local on = { r = COL_ACCENT.r, g = COL_ACCENT.g, b = COL_ACCENT.b, a = 0.6 }
    local off = { r = 0, g = 0, b = 0, a = 0.6 }
    self.allBtn.backgroundColor = self.onlyAttention and off or on
    self.attnBtn.backgroundColor = self.onlyAttention and on or off
    self.outpostBtn.backgroundColor = self.tab == "outpost" and on or off
    self.eventBtn.backgroundColor = self.tab == "event" and on or off
end

-- An event (bandit) NPC, by our own marks: meta.bandit and the event owner
-- key (see isEventRecord in NPCZ_30_Events).
local function isEventRow(row)
    if row.meta and row.meta.bandit == true then return true end
    local prefix = NPCZ.Events and NPCZ.Events.OWNER_PREFIX
    if prefix == nil then return false end
    return string.sub(tostring(row.owner or ""), 1, #prefix) == prefix
end

function NPCZ_RosterWindow:onFilter(button)
    self.onlyAttention = button.internal == "attention"
    self:paintFilter()
    self.shownVersion = -1
end

function NPCZ_RosterWindow:onTab(button)
    self.tab = button.internal
    self:paintFilter()
    self.shownVersion = -1
end

function NPCZ_RosterWindow:onRefresh()
    Roster.request(true)
end

function NPCZ_RosterWindow:onEvents()
    if NPCZ.EventsAdmin and NPCZ.EventsAdmin.open then NPCZ.EventsAdmin.open() end
end

function NPCZ_RosterWindow:onPick(row)
    if row then self.selectedId = row.id end
end

function NPCZ_RosterWindow:selectedRow()
    return Roster.get(self.selectedId)
end

local function matches(row, needle)
    if needle == "" then return true end
    local hay = string.lower(tostring(row.name or "") .. " " .. tostring(row.label or ""))
    return string.find(hay, needle, 1, true) ~= nil
end

-- Rebuild the list only when the data, the filter or the search changed.
function NPCZ_RosterWindow:rebuild()
    local needle = string.lower(self.search:getText() or "")
    local filter = tostring(self.onlyAttention) .. "|" .. needle .. "|" .. self.tab
    if self.shownVersion == Roster.version() and self.shownFilter == filter then return end
    self.shownVersion = Roster.version()
    self.shownFilter = filter

    -- Counts for the tab labels, whatever the filter or the search says.
    local outposts, events = 0, 0
    for _, row in ipairs(Roster.list()) do
        if isEventRow(row) then events = events + 1 else outposts = outposts + 1 end
    end
    self.outpostBtn:setTitle("NPCs de outpost (" .. outposts .. ")")
    self.eventBtn:setTitle("NPCs de evento (" .. events .. ")")

    self.list:clear()
    local keep = nil
    local wantEvents = self.tab == "event"
    for _, row in ipairs(Roster.list()) do
        if isEventRow(row) == wantEvents
            and (not self.onlyAttention or Roster.urgency(row) > 0) and matches(row, needle) then
            self.list:addItem(tostring(row.name or "?"), row)
            if tostring(row.id) == tostring(self.selectedId) then keep = #self.list.items end
        end
    end
    if keep then
        self.list.selected = keep
    elseif #self.list.items > 0 then
        self.list.selected = 1
        self.selectedId = self.list.items[1].item.id
    else
        self.list.selected = 0
        self.selectedId = nil
    end
end

function NPCZ_RosterWindow:update()
    ISCollapsableWindow.update(self)
    if self.list and self.hasTabs ~= Roster.isStaff() and not self.isCollapsed then
        self.hasTabs = Roster.isStaff()
        self:relayout()
    end
    if self.eventsBtn then
        self.eventsBtn:setVisible(Roster.isStaff() and NPCZ.EventsAdmin ~= nil and NPCZ.EventsAdmin.open ~= nil)
    end
    if self.refreshAfter and NPCZ.msNow() >= self.refreshAfter then
        self.refreshAfter = nil
        Roster.request(true)
    end
    self:rebuild()
end

function NPCZ_RosterWindow:prerender()
    ISCollapsableWindow.prerender(self)
end

function NPCZ_RosterWindow:render()
    ISCollapsableWindow.render(self)
    -- When the numbers are from, next to the refresh button.
    local at = Roster.receivedAt()
    local text = "aguardando..."
    if at then
        local seconds = math.max(0, math.floor((NPCZ.msNow() - at) / 1000))
        text = "atualizado ha " .. seconds .. "s"
    end
    local top = self:rowTop()
    self:drawTextRight(text, self.width - PAD - self.refreshW - 8, top + math.floor((BTN_H - FH_META) / 2),
        COL_DIM.r, COL_DIM.g, COL_DIM.b, 1, FONT_META)
end

function NPCZ_RosterWindow:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if UI.window == self then UI.window = nil end
end

-- ------------------------------------------------------------------ api

function UI.isOpen()
    return UI.window ~= nil and UI.window:getIsVisible()
end

function UI.open(selectId)
    if UI.window == nil then
        local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
        UI.window = NPCZ_RosterWindow:new(math.floor((sw - WIN_W) / 2), 0)
        UI.window:initialise()
        UI.window:setY(math.max(16, math.floor((sh - UI.window.height) / 2)))
        UI.window:addToUIManager()
    end
    if selectId then
        UI.window.selectedId = selectId
        -- Open on the tab the NPC is in.
        local row = Roster.get(selectId)
        if row and UI.window.hasTabs then
            UI.window.tab = isEventRow(row) and "event" or "outpost"
            UI.window:paintFilter()
        end
    end
    UI.window:setVisible(true)
    UI.window:bringToTop()
    Roster.request(true)
end

function UI.toggle()
    if UI.isOpen() then
        UI.window:close()
    else
        UI.open()
    end
end
