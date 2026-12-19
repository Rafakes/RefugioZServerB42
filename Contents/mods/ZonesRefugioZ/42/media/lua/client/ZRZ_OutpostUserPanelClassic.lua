-- Zones Refugio Z (classic look, used when RZ_UIKit is off): "Informacoes dos Outposts", opened from the player's
-- user panel (the vanilla ISUserPanelUI).
--
-- A read-only look at the outposts of the player's faction plus the one the
-- player is standing in: state, level, generator and integrity. Same look as
-- the manager window (ZRZ_OutpostManager.lua, UI_PADRAO.md): vanilla
-- ISCollapsableWindow, 4 px grid, two fonts, one accent. Nothing here acts;
-- upkeep stays inside the outpost.

if isServer() and not isClient() then return end

require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
require "ZRZ_OutpostUI"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostUserPanelClassicLoaded then return end
ZRZ._outpostUserPanelClassicLoaded = true

local D = ZRZ.OutpostUIData

ZRZ_OutpostQuickInfoPanel = ISCollapsableWindow:derive("ZRZ_OutpostQuickInfoPanel")

-- Layout constants (4 px grid) -- change here only.
local FONT        = UIFont.Small
local HGT         = getTextManager():getFontHeight(FONT)
local FONT_HGT_SMALL = HGT
local PAD         = 12
local GAP         = 12
local ICON        = 32
local BAR_H       = 8
local BTN_H       = 28
local REFRESH_W   = 112
local WIDTH       = 480
local LIST_PAD    = 8
local SCROLL_W    = 16
local LIST_ROWS   = 4
local REFRESH_MS  = 1000
local UI_BORDER_SPACING = 10
local BUTTON_HGT  = FONT_HGT_SMALL + 6

local function roundUp4(v) return math.ceil(v / 4) * 4 end

local LINE_H = roundUp4(HGT + 4)
local ROW_H  = roundUp4(math.max(ICON + 16, 2 * HGT + 4 + BAR_H + 16))
local LIST_H = ROW_H * LIST_ROWS

local COL_TEXT   = { r = 1.0,  g = 1.0,  b = 1.0 }
local COL_LABEL  = { r = 0.7,  g = 0.7,  b = 0.7 }
local COL_OFF    = { r = 0.5,  g = 0.5,  b = 0.5 }
local COL_BORDER = { r = 0.4,  g = 0.4,  b = 0.4 }
local COL_ACCENT = { r = 0.95, g = 0.5,  b = 0.1 }
local COL_GOOD   = { r = 0.45, g = 0.82, b = 0.45 }
local COL_BAD    = { r = 0.9,  g = 0.2,  b = 0.2 }
local BORDER     = { r = COL_BORDER.r, g = COL_BORDER.g, b = COL_BORDER.b, a = 1 }

local GEN_TEXT = {
    active = "UI_ZRZ_OPM_GenActive", nofuel = "UI_ZRZ_OPM_GenNoFuel", inactive = "UI_ZRZ_OPM_GenOff",
}

local ICON_PATH = "media/ui/ZonesRefugioZ/Manager/"
local icons = {}
local function icon(name)
    if icons[name] == nil then
        icons[name] = getTexture(ICON_PATH .. name .. ".png") or false
    end
    return icons[name] or nil
end

-- --------------------------------------------------------------- helpers

local function client()
    return ZRZ.Outposts and ZRZ.Outposts.Client or nil
end

local function snapshot()
    local C = client()
    return C and C.getSnapshot and C.getSnapshot() or {}
end

local function requestOverview()
    local C = client()
    if C and C.sendRequest then C.sendRequest("requestPlayerOverview", {}) end
end

local function num(value) return math.floor(tonumber(value) or 0) end
local function hours(value) return string.format("%.1f", tonumber(value) or 0) end
local function pct(value) return tostring(math.floor((tonumber(value) or 0) + 0.5)) .. "%" end

local function textW(text)
    return getTextManager():MeasureStringX(FONT, tostring(text or ""))
end

-- Cut a string with "..." so it fits in maxWidth.
local function fitText(text, maxWidth, font)
    text = tostring(text or "")
    font = font or FONT
    if not maxWidth or maxWidth <= 0 then return "" end
    local tm = getTextManager()
    if tm:MeasureStringX(font, text) <= maxWidth then return text end
    local ellipsisW = tm:MeasureStringX(font, "...")
    if ellipsisW >= maxWidth then return "..." end
    while #text > 1 and tm:MeasureStringX(font, text) + ellipsisW > maxWidth do
        text = string.sub(text, 1, #text - 1)
    end
    return text .. "..."
end

-- The outposts of the player's faction, then the one the player stands in.
-- The server sends exactly these in the overview; the client only sorts them.
local function collectVisibleOutposts(snap)
    local definitions = snap.definitions or {}
    local runtimes = snap.outposts or {}
    local playerFactionId = tostring(snap.playerFactionId or "")
    local player = getPlayer()
    local rows, seen = {}, {}
    local ownedCount, localCount = 0, 0

    if playerFactionId ~= "" then
        for outpostId, runtime in pairs(runtimes) do
            if tostring(runtime and runtime.ownerFactionId or "") == playerFactionId then
                rows[#rows + 1] = { outpostId = outpostId, definition = definitions[outpostId], runtime = runtime, owned = true }
                seen[outpostId] = true
                ownedCount = ownedCount + 1
            end
        end
    end

    if player then
        local px, py, pz = player:getX(), player:getY(), player:getZ()
        for outpostId, definition in pairs(definitions) do
            if not seen[outpostId] and ZRZ.zoneContains(definition, px, py, pz) then
                rows[#rows + 1] = { outpostId = outpostId, definition = definition, runtime = runtimes[outpostId], owned = false }
                seen[outpostId] = true
                localCount = localCount + 1
            end
        end
    end

    table.sort(rows, function(a, b)
        if a.owned ~= b.owned then return a.owned end
        return tostring(a.definition and a.definition.name or a.outpostId) < tostring(b.definition and b.definition.name or b.outpostId)
    end)
    return rows, ownedCount, localCount
end

-- Everything one list row draws, built outside render().
local function buildRow(entry, listW)
    local definition = entry.definition or {}
    local runtime = entry.runtime
    local outpostType = tostring(definition.type or "base")
    local owned = runtime ~= nil and runtime.status == "owned"
    local percent = runtime and math.max(0, math.min(100, D.degradationPercent(runtime))) or 0
    local contestOpen = runtime and runtime.contest and runtime.contest.open == true

    local row = { outpostId = entry.outpostId }
    if runtime == nil then
        row.status, row.statusCol, row.iconName = getText("UI_ZRZ_OPM_Loading"), COL_OFF, outpostType .. "_free"
    elseif not owned then
        row.status, row.statusCol, row.iconName = getText("UI_ZRZ_OPM_StateFree"), COL_OFF, outpostType .. "_free"
    elseif contestOpen then
        row.status, row.statusCol, row.iconName = getText("UI_ZRZ_OPM_StateContest"), COL_BAD, outpostType .. "_danger"
    elseif percent <= 40 then
        row.status, row.statusCol, row.iconName = getText("UI_ZRZ_OPM_StateWarn"), COL_BAD, outpostType .. "_danger"
    else
        row.status, row.statusCol, row.iconName = getText("UI_ZRZ_OPM_StateSafe"), COL_ACCENT, outpostType .. "_active"
    end
    if icon(row.iconName) == nil then row.iconName = "base_active" end

    local genState = tostring(runtime and runtime.lastSeenGeneratorState or "missing")
    row.detail = getText("UI_ZRZ_OPI_RowDetail",
        getText(entry.owned and "UI_ZRZ_OPI_SourceFaction" or "UI_ZRZ_OPI_SourceLocal"),
        tostring(math.max(1, num(runtime and runtime.level or 1))),
        getText((runtime and runtime.generator and runtime.generator.adminPowered == true and "UI_ZRZ_OPM_GenAdmin")
            or GEN_TEXT[genState] or "UI_ZRZ_OPM_GenMissing"))
    row.detailCol = (owned and genState ~= "active") and COL_BAD or COL_LABEL

    row.integrityFrac = percent / 100
    row.integrityText = getText("UI_ZRZ_OPM_IntegrityValue", pct(percent), hours(runtime and D.estimatedRealHoursLeft(runtime) or 0))
    row.integrityCol = (not owned) and COL_OFF or (row.integrityFrac <= 0.2 and COL_BAD) or (row.integrityFrac > 0.66 and COL_GOOD) or COL_ACCENT

    local textRoom = listW - SCROLL_W - LIST_PAD - ICON - GAP - LIST_PAD
    row.name = fitText(definition.name or entry.outpostId or "Outpost", textRoom - textW(row.status) - GAP)
    row.detail = fitText(row.detail, textRoom - textW(row.integrityText) - GAP)
    return row
end

-- ------------------------------------------------------------------ list

local function drawOutpostRow(list, y, item)
    local row = item.item
    local w = list:getWidth() - SCROLL_W
    local h = item.height
    if list.mouseoverselected == item.index then
        list:drawRect(0, y, w, h, 0.06, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b)
    end
    if item.index > 1 then
        list:drawRect(LIST_PAD, y, w - LIST_PAD * 2, 1, 0.5, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)
    end

    local tex = icon(row.iconName)
    if tex then list:drawTextureScaled(tex, LIST_PAD, y + (h - ICON) / 2, ICON, ICON, 1, 1, 1, 1) end

    local x = LIST_PAD + ICON + GAP
    local right = w - LIST_PAD
    local top = y + (h - (2 * HGT + 4 + BAR_H)) / 2
    list:drawText(row.name, x, top, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT)
    list:drawTextRight(row.status, right, top, row.statusCol.r, row.statusCol.g, row.statusCol.b, 1, FONT)
    list:drawText(row.detail, x, top + HGT, row.detailCol.r, row.detailCol.g, row.detailCol.b, 1, FONT)
    list:drawTextRight(row.integrityText, right, top + HGT, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)

    local barY = top + 2 * HGT + 4
    local barW = right - x
    list:drawRect(x, barY, barW, BAR_H, 0.6, 0, 0, 0)
    if row.integrityFrac > 0 then
        local col = row.integrityCol
        list:drawRect(x, barY, math.max(1, barW * row.integrityFrac), BAR_H, 0.9, col.r, col.g, col.b)
    end
    list:drawRectBorder(x, barY, barW, BAR_H, 1, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)
    return y + h
end

-- ---------------------------------------------------------------- window

function ZRZ_OutpostQuickInfoPanel:new(x, y)
    local o = ISCollapsableWindow:new(x, y, WIDTH, 100)
    setmetatable(o, self)
    self.__index = self
    o:setTitle(getText("UI_ZRZ_OPI_Title"))
    o:setResizable(false)
    o.view = nil
    o.lastKey = nil
    o.nextRefreshAt = 0
    return o
end

function ZRZ_OutpostQuickInfoPanel:createChildren()
    ISCollapsableWindow.createChildren(self)

    local innerW = self.width - PAD * 2
    local y = self:titleBarHeight() + PAD
    self.layout = {}
    local L = self.layout

    L.headerY = y
    y = y + LINE_H + GAP

    self.list = ISScrollingListBox:new(PAD, y, innerW, LIST_H)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = ROW_H
    self.list.font = FONT
    self.list.drawBorder = true
    self.list.borderColor = BORDER
    self.list.backgroundColor = { r = 0, g = 0, b = 0, a = 0.5 }
    self.list.doDrawItem = drawOutpostRow
    self:addChild(self.list)
    L.listY = y
    y = y + LIST_H + GAP

    self.refreshButton = ISButton:new(self.width - PAD - REFRESH_W, y, REFRESH_W, BTN_H,
        getText("UI_ZRZ_OPI_Refresh"), self, ZRZ_OutpostQuickInfoPanel.onRefresh)
    self.refreshButton:initialise()
    self.refreshButton:instantiate()
    self.refreshButton.borderColor = BORDER
    self.refreshButton:setTooltip(getText("UI_ZRZ_OPI_RefreshTip"))
    self:addChild(self.refreshButton)
    L.footerY = y + (BTN_H - HGT) / 2
    y = y + BTN_H

    self:setHeight(y + PAD)
    self:refresh()
end

-- Everything render() draws is built here, at most once a second or when
-- a new overview arrives.
function ZRZ_OutpostQuickInfoPanel:refresh()
    local snap = snapshot()
    self.nextRefreshAt = (getTimestampMs and getTimestampMs() or 0) + REFRESH_MS
    local innerW = self.width - PAD * 2

    local entries, ownedCount, localCount = collectVisibleOutposts(snap)
    local v = {}
    v.rubyText = getText("UI_ZRZ_OPI_Ruby", tostring(num(snap.playerFactionState and snap.playerFactionState.rubyBalance)))
    v.counts = fitText(getText("UI_ZRZ_OPI_Counts", tostring(ownedCount), tostring(localCount)), innerW - textW(v.rubyText) - GAP)
    v.footer = fitText(getText("UI_ZRZ_OPI_ReadOnly"), innerW - REFRESH_W - GAP)
    v.empty = #entries == 0
    v.emptyText = fitText(getText(tostring(snap.playerFactionId or "") == "" and "UI_ZRZ_OPI_NoneNoFaction" or "UI_ZRZ_OPI_None"), innerW - LIST_PAD * 2)

    local rows = {}
    local ids = {}
    for index, entry in ipairs(entries) do
        rows[index] = buildRow(entry, self.list:getWidth())
        ids[index] = tostring(entry.outpostId)
    end

    -- Same outposts as before: swap the row data in place so the scroll
    -- position survives the once-a-second refresh.
    local key = table.concat(ids, "|")
    if key == self.lastKey and #self.list.items == #rows then
        for index, row in ipairs(rows) do self.list.items[index].item = row end
    else
        self.lastKey = key
        self.list:clear()
        for _, row in ipairs(rows) do
            local item = self.list:addItem(row.name, row)
            item.height = ROW_H
        end
    end
    self.list.selected = 0
    self.view = v
end

function ZRZ_OutpostQuickInfoPanel:update()
    ISCollapsableWindow.update(self)
    local snap = snapshot()
    local generation = tostring(num(snap.stateRevision)) .. ":" .. tostring(num(snap.snapshotGeneration))
    local now = getTimestampMs and getTimestampMs() or 0
    if generation ~= self.lastGeneration or now >= self.nextRefreshAt then
        self.lastGeneration = generation
        self:refresh()
    end
end

local function drawDivider(self, y)
    self:drawRect(PAD, y, self.width - PAD * 2, 1, 0.5, COL_BORDER.r, COL_BORDER.g, COL_BORDER.b)
end

function ZRZ_OutpostQuickInfoPanel:render()
    ISCollapsableWindow.render(self)
    local v = self.view
    if self.isCollapsed or v == nil then return end
    local L = self.layout

    self:drawText(v.counts, PAD, L.headerY, COL_LABEL.r, COL_LABEL.g, COL_LABEL.b, 1, FONT)
    self:drawTextRight(v.rubyText, self.width - PAD, L.headerY, COL_TEXT.r, COL_TEXT.g, COL_TEXT.b, 1, FONT)
    drawDivider(self, L.listY - GAP / 2)

    if v.empty then
        self:drawTextCentre(v.emptyText, self.width / 2, L.listY + (LIST_H - HGT) / 2, COL_OFF.r, COL_OFF.g, COL_OFF.b, 1, FONT)
    end

    drawDivider(self, L.listY + LIST_H + GAP / 2)
    self:drawText(v.footer, PAD, L.footerY, COL_OFF.r, COL_OFF.g, COL_OFF.b, 1, FONT)
end

function ZRZ_OutpostQuickInfoPanel:onRefresh()
    requestOverview()
    self.nextRefreshAt = 0
end

function ZRZ_OutpostQuickInfoPanel:close()
    if ZRZ.Outposts and ZRZ.Outposts.UserPanel and ZRZ.Outposts.UserPanel.instance == self then
        ZRZ.Outposts.UserPanel.instance = nil
    end
    self:setVisible(false)
    self:removeFromUIManager()
end

-- Kept for callers of the old panel.
function ZRZ_OutpostQuickInfoPanel:onClose()
    self:close()
end

ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.UserPanel = ZRZ.Outposts.UserPanel or {}

function ZRZ.Outposts.UserPanel.open()
    requestOverview()
    local existing = ZRZ.Outposts.UserPanel.instance
    if existing then
        existing:setVisible(true)
        existing:addToUIManager()
        existing:bringToTop()
        return existing
    end

    local core = getCore()
    local panel = ZRZ_OutpostQuickInfoPanel:new(0, 0)
    panel:initialise()
    panel:instantiate()
    panel:setX(math.floor((core:getScreenWidth() - panel:getWidth()) / 2))
    panel:setY(math.floor((core:getScreenHeight() - panel:getHeight()) / 2))
    panel:addToUIManager()
    panel:setVisible(true)
    panel:setAlwaysOnTop(true)
    ZRZ.Outposts.UserPanel.instance = panel
    return panel
end

-- ------------------------------------------------- ISUserPanelUI button

local function isUIElement(o)
    return type(o) == "table" and o.getX and o.getY and o.getWidth and o.getHeight
end

local function findCloseButton(self)
    local candidates = { self.closeBtn, self.closeButton, self.btnClose, self.close, self.ok, self.okBtn }
    for _, candidate in ipairs(candidates) do
        if isUIElement(candidate) and candidate.setY then
            return candidate
        end
    end
    if self and self.children then
        for _, child in pairs(self.children) do
            if child and child.Type == "ISButton" and child.setY and child.title then
                local title = string.lower(tostring(child.title))
                if title:find("fechar", 1, true) or title:find("close", 1, true) or title:find("ok", 1, true) then
                    return child
                end
            end
        end
    end
    return nil
end

local function findAnchorControl(self)
    local closeBtn = findCloseButton(self)
    local best = nil
    local bestBottom = -1
    for _, child in pairs(self and self.children or {}) do
        if child ~= closeBtn and isUIElement(child) and child.getY and child.getHeight then
            local bottom = child:getY() + child:getHeight()
            if bottom > bestBottom then
                best = child
                bestBottom = bottom
            end
        end
    end
    return best
end

local function relayoutUserPanelControls(self)
    if not self or not self.zrzOutpostInfoButton then return end

    local closeBtn = findCloseButton(self)
    local anchor = self.showServerInfo or self.showConnectionInfo
    if not isUIElement(anchor) then
        anchor = findAnchorControl(self)
    end
    if not isUIElement(anchor) then return end

    local baseX = anchor:getX()
    local baseY = anchor:getY() + anchor:getHeight() + 6
    local baseW = anchor:getWidth()
    local gap = 6

    self.zrzOutpostInfoButton:setX(baseX)
    self.zrzOutpostInfoButton:setY(baseY)
    self.zrzOutpostInfoButton:setWidth(baseW)

    local controls = {}
    for _, child in pairs(self.children or {}) do
        if child ~= self.zrzOutpostInfoButton and child ~= closeBtn and isUIElement(child) and child.getY and child.getHeight then
            if child:getY() >= baseY - 2 then
                controls[#controls + 1] = child
            end
        end
    end

    table.sort(controls, function(a, b)
        if a:getY() == b:getY() then
            return a:getX() < b:getX()
        end
        return a:getY() < b:getY()
    end)

    local nextY = self.zrzOutpostInfoButton:getY() + self.zrzOutpostInfoButton:getHeight() + gap
    for _, control in ipairs(controls) do
        control:setY(nextY)
        nextY = control:getY() + control:getHeight() + gap
    end

    if closeBtn and isUIElement(closeBtn) then
        if closeBtn:getY() < nextY then
            closeBtn:setY(nextY + 4)
        end
        if self.setHeight and self.getHeight then
            self:setHeight(closeBtn:getY() + closeBtn:getHeight() + UI_BORDER_SPACING)
        end
    end
end

local function addOutpostInfoButton(self)
    if not self or self._ZRZOutpostInfoButtonAdded then return end
    self._ZRZOutpostInfoButtonAdded = true

    local anchor = self.showServerInfo or self.showConnectionInfo or findAnchorControl(self)
    local x = 20
    local y = 0
    local w = (self.getWidth and self:getWidth() or 360) - 40

    if isUIElement(anchor) then
        x = anchor:getX()
        y = anchor:getY() + anchor:getHeight() + 6
        w = anchor:getWidth()
    else
        y = 70 + (BUTTON_HGT + 5) * 4
    end

    local btn = ISButton:new(x, y, w, BUTTON_HGT, fitText(getText("UI_ZRZ_OPI_Button"), w - 12, UIFont.Small), self, function()
        if ZRZ.Outposts and ZRZ.Outposts.UserPanel and ZRZ.Outposts.UserPanel.open then
            ZRZ.Outposts.UserPanel.open()
        end
    end)
    btn:initialise()
    btn:instantiate()
    btn.tooltip = getText("UI_ZRZ_OPI_ButtonTip")
    self:addChild(btn)
    self.zrzOutpostInfoButton = btn

    relayoutUserPanelControls(self)
end

local function patchUserPanel()
    if not ISUserPanelUI then return end
    if ISUserPanelUI._ZRZOutpostInfoPatched then return end

    local methodName = nil
    if ISUserPanelUI.create then
        methodName = "create"
    elseif ISUserPanelUI.createChildren then
        methodName = "createChildren"
    else
        return
    end

    local original = ISUserPanelUI[methodName]
    ISUserPanelUI._ZRZOutpostInfoPatched = true

    ISUserPanelUI[methodName] = function(self, ...)
        if original then original(self, ...) end
        addOutpostInfoButton(self)
    end

    local originalPrerender = ISUserPanelUI.prerender
    if originalPrerender and not ISUserPanelUI._ZRZOutpostInfoPrerenderPatched then
        ISUserPanelUI._ZRZOutpostInfoPrerenderPatched = true
        ISUserPanelUI.prerender = function(self, ...)
            local result = originalPrerender(self, ...)
            if self and self.zrzOutpostInfoButton then
                relayoutUserPanelControls(self)
            end
            return result
        end
    end
end

Events.OnGameBoot.Add(patchUserPanel)
Events.OnGameStart.Add(patchUserPanel)
