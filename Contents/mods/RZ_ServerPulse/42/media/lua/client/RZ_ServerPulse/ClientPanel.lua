if not isClient() then
    return
end

require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "RZ_ServerPulse/Net"

if _G.__RZ_ServerPulse_ClientLoaded then
    return
end
_G.__RZ_ServerPulse_ClientLoaded = true

RZ_ServerPulse.Client = RZ_ServerPulse.Client or {}

local Net = RZ_ServerPulse.Net
local Const = RZ_ServerPulse.Const
local Client = {
    panel = nil,
    historyPanel = nil,
    latestSnapshot = nil,
    lastPollMs = 0,
}

local Theme = {
    panelBg = { r = 0.05, g = 0.05, b = 0.06, a = 0.94 },
    panelBorder = { r = 0.34, g = 0.22, b = 0.16, a = 1.00 },
    cardBg = { r = 0.09, g = 0.09, b = 0.11, a = 0.96 },
    cardBorder = { r = 0.20, g = 0.20, b = 0.24, a = 1.00 },
    cardHeader = { r = 0.12, g = 0.11, b = 0.12, a = 0.98 },
    accent = { r = 0.86, g = 0.68, b = 0.34, a = 1.00 },
    accentSoft = { r = 0.78, g = 0.57, b = 0.27, a = 1.00 },
    text = { r = 0.94, g = 0.94, b = 0.95, a = 1.00 },
    textDim = { r = 0.72, g = 0.72, b = 0.75, a = 1.00 },
    textSoft = { r = 0.84, g = 0.84, b = 0.86, a = 1.00 },
    good = { r = 0.48, g = 0.78, b = 0.50, a = 1.00 },
    warn = { r = 0.92, g = 0.70, b = 0.34, a = 1.00 },
    bad = { r = 0.92, g = 0.42, b = 0.36, a = 1.00 },
    button = { r = 0.30, g = 0.38, b = 0.46, a = 1.00 },
    buttonHover = { r = 0.38, g = 0.47, b = 0.56, a = 1.00 },
    rowA = { r = 0.11, g = 0.11, b = 0.13, a = 0.92 },
    rowB = { r = 0.08, g = 0.08, b = 0.10, a = 0.92 },
    rowHover = { r = 0.16, g = 0.16, b = 0.20, a = 0.96 },
    rowSelected = { r = 0.21, g = 0.18, b = 0.12, a = 0.98 },
}

local function nowMs()
    if getTimestampMs then
        local ok, value = pcall(getTimestampMs)
        if ok and type(value) == "number" then
            return math.floor(value)
        end
    end
    return math.floor(((os.time and os.time()) or 0) * 1000)
end

local function T(key, fallback)
    if not getText then
        return fallback or key
    end
    local value = getText(key)
    if value == key then
        return fallback or key
    end
    return value
end

local function cleanText(value, maxLen)
    local text = tostring(value or "")
    text = text:gsub("[\r\n\t]", " ")
    if maxLen and #text > maxLen then
        return text:sub(1, maxLen - 3) .. "..."
    end
    return text
end

local function formatCount(value)
    return tostring(math.floor(tonumber(value) or 0))
end

local function formatTps(value)
    return string.format("%.1f", tonumber(value) or 0)
end

local function fitTextToWidth(font, value, maxWidth)
    local text = tostring(value or "")
    if not getTextManager or maxWidth == nil or maxWidth <= 0 then
        return text
    end

    local textManager = getTextManager()
    if textManager:MeasureStringX(font, text) <= maxWidth then
        return text
    end

    local ellipsis = "..."
    local ellipsisWidth = textManager:MeasureStringX(font, ellipsis)
    if ellipsisWidth >= maxWidth then
        return ellipsis
    end

    local out = text
    while #out > 1 and textManager:MeasureStringX(font, out) + ellipsisWidth > maxWidth do
        out = out:sub(1, #out - 1)
    end

    return out .. ellipsis
end

local function getPlayerAccess()
    local playerObj = getPlayer()
    if not playerObj or not playerObj.getAccessLevel then
        return "None"
    end
    local ok, value = pcall(playerObj.getAccessLevel, playerObj)
    if ok and value and value ~= "" then
        return tostring(value)
    end
    return "None"
end

local function isStaff()
    local access = string.lower(getPlayerAccess())
    return access ~= "" and access ~= "none"
end

local function requestSnapshot()
    local playerObj = getPlayer()
    if not playerObj then
        return
    end
    sendClientCommand(playerObj, Net.Module, Net.Cmd.RequestSnapshot, {})
end

local function maybePollSnapshot(force)
    local tickMs = nowMs()
    if not force and (tickMs - (Client.lastPollMs or 0)) < Const.ClientPollMs then
        return
    end
    requestSnapshot()
    Client.lastPollMs = tickMs
end

local function formatClock(ts)
    local value = tonumber(ts) or 0
    if os and os.date then
        local ok, text = pcall(os.date, "%H:%M:%S", value)
        if ok and text then
            return text
        end
    end
    return tostring(value)
end

local function drawCard(target, rect, title, accentColor)
    local accent = accentColor or Theme.accent
    target:drawRect(rect.x, rect.y, rect.w, rect.h, Theme.cardBg.a, Theme.cardBg.r, Theme.cardBg.g, Theme.cardBg.b)
    target:drawRectBorder(rect.x, rect.y, rect.w, rect.h, Theme.cardBorder.a, Theme.cardBorder.r, Theme.cardBorder.g, Theme.cardBorder.b)

    if title and title ~= "" then
        target:drawRect(rect.x, rect.y, rect.w, 24, Theme.cardHeader.a, Theme.cardHeader.r, Theme.cardHeader.g, Theme.cardHeader.b)
        target:drawRect(rect.x, rect.y, 4, 24, accent.a, accent.r, accent.g, accent.b)
        target:drawText(title, rect.x + 10, rect.y + 4, Theme.accent.r, Theme.accent.g, Theme.accent.b, 1, UIFont.Small)
    end
end

local function setLabelText(label, text, color)
    if not label then
        return
    end
    if label.setNameWithoutMoving then
        label:setNameWithoutMoving(text or "")
    else
        label:setName(text or "")
    end
    if color then
        label.r = color.r
        label.g = color.g
        label.b = color.b
        label.a = color.a or 1
    end
end

local function placeLabel(label, x, y)
    if not label then
        return
    end
    label:setX(x)
    label:setY(y)
    label.originalX = x
end

local function setTooltip(target, text)
    if not target then
        return
    end
    target.tooltip = text
end

local function refreshListScrollBar(list)
    if not list or not list.vscroll then
        return
    end

    list.vscroll:setX(list.width - 16)
    list.vscroll:setY(0)
    list.vscroll:setHeight(list.height)
    list:updateScrollbars()
end

local function getAssessmentTooltip(causeCode)
    if causeCode == "server_load" then
        return T(
            "UI_RZSP_TipAssessServerLoad",
            "The server spiked without much client-command traffic. This usually points to world streaming, zombie AI, pathfinding, Java/GC, database work, or another server-side load."
        )
    end
    if causeCode == "server_push" then
        return T(
            "UI_RZSP_TipAssessServerPush",
            "The server spiked while sending a lot of Lua state outward. Suspect heavy sendServerCommand payloads, ModData sync, or another server-side push."
        )
    end
    if causeCode == "mod_pressure" then
        return T(
            "UI_RZSP_TipAssessModPressure",
            "One module is dominating recent client commands. This often means a mod or UI is polling too often or spamming requests."
        )
    end
    if causeCode == "mod_mixed" then
        return T(
            "UI_RZSP_TipAssessModMixed",
            "Most recent command traffic is coming from mods, but not from a single module alone. Check Top Modules and Top Commands together."
        )
    end
    if causeCode == "mixed" then
        return T(
            "UI_RZSP_TipAssessMixed",
            "Tick gaps are elevated, but the source looks mixed. Check commands first, then inspect server loops, sweeps, and world load."
        )
    end
    return T(
        "UI_RZSP_TipAssessStable",
        "No strong spike was detected in the current sample. Keep the panel open during the lag window to capture the cause."
    )
end

local function formatCauseText(cause)
    local code = cause and cause.code or nil
    if code == "callback_pressure" then
        return "Lua callback suspect: " .. cleanText(cause and cause.owner or "Unknown", 34)
            .. " | " .. cleanText(cause and cause.key or "event", 24)
            .. " | peak " .. formatCount(cause and cause.elapsed) .. " ms"
    end
    if code == "server_load" then
        return T(
            "UI_RZSP_CauseServerLoad",
            "Lag spike without much client-command traffic. Suspect world load, zombies, map streaming, Java, or database work."
        )
    end
    if code == "server_push" then
        local owner = cleanText(cause and cause.owner or T("UI_RZSP_UnknownOwner", "Unknown mod"), 32)
        local key = cleanText(cause and cause.key or "", 42)
        if key ~= "" and owner ~= T("UI_RZSP_UnknownOwner", "Unknown mod") then
            return owner .. " | " .. key .. " | "
                .. T("UI_RZSP_CauseServerPush", "Lag spike while the server was pushing a lot of Lua state outward.")
        end
        return T(
            "UI_RZSP_CauseServerPush",
            "Lag spike while the server was pushing a lot of Lua state outward."
        )
    end
    if code == "mod_pressure" then
        local owner = cleanText(cause and cause.owner or T("UI_RZSP_UnknownOwner", "Unknown mod"), 32)
        return owner .. " " .. T("UI_RZSP_CauseModPressureSuffix", "is dominating recent client commands. This looks mod-related.")
    end
    if code == "mod_mixed" then
        return T(
            "UI_RZSP_CauseModMixed",
            "Recent command volume is mostly mod traffic. Check the top modules and commands first."
        )
    end
    if code == "mixed" then
        return T(
            "UI_RZSP_CauseMixed",
            "Tick gaps are elevated, but the source is mixed. Check commands first, then server-side sweeps and world load."
        )
    end
    return T(
        "UI_RZSP_CauseStable",
        "No strong spike detected right now. Keep the panel open during a lag window for a better sample."
    )
end

local function getAlertTooltip(alert)
    if not alert then
        return T(
            "UI_RZSP_TipAlertNone",
            "No recent alert. When lag happens, keep this panel open so the next spike can be recorded."
        )
    end

    if alert.kind == "tick-gap" then
        return T(
            "UI_RZSP_TipAlertTickGap",
            "Tick gap means the server went this long without finishing a tick. High values usually feel like freezes or global delay for players."
        )
    end
    if alert.kind == "cmd-burst-key" then
        return T(
            "UI_RZSP_TipAlertCmdKey",
            "This alert fires when one specific module.command bursts too hard inside a single second."
        )
    end
    if alert.kind == "cmd-burst-total" then
        return T(
            "UI_RZSP_TipAlertCmdTotal",
            "This alert fires when the total number of client commands in one second gets too high."
        )
    end
    if alert.kind == "out-push-key" then
        return T(
            "UI_RZSP_TipAlertOutKey",
            "This alert fires when one sendServerCommand path starts pushing too often in a single second."
        )
    end
    if alert.kind == "out-moddata-key" then
        return T(
            "UI_RZSP_TipAlertModDataKey",
            "This alert fires when one ModData table is being transmitted too often in a single second."
        )
    end
    if alert.kind == "out-weight-key" or alert.kind == "out-weight-total" then
        return T(
            "UI_RZSP_TipAlertOutWeight",
            "This alert uses an estimated outbound payload score for Lua pushes. It helps spot heavy sendServerCommand or ModData syncs even when the event count is low."
        )
    end

    return cleanText(alert.text or "", 240)
end

local function formatAlertText(alert)
    if not alert then
        return T("UI_RZSP_NoAlerts", "No recent alerts.")
    end

    local data = alert.data or {}
    if alert.kind == "tick-gap" and data.gapMs then
        return T("UI_RZSP_AlertTickGapPrefix", "Tick gap reached ")
            .. formatCount(data.gapMs)
            .. T("UI_RZSP_AlertTickGapSuffix", " ms.")
    end
    if alert.kind == "cmd-burst-key" and data.key and data.count then
        return cleanText(data.key, 44)
            .. T("UI_RZSP_AlertCmdKeyMiddle", " hit ")
            .. formatCount(data.count)
            .. T("UI_RZSP_AlertCmdKeySuffix", " commands in the current second.")
    end
    if alert.kind == "cmd-burst-total" and data.count then
        return T("UI_RZSP_AlertCmdTotalPrefix", "Client commands hit ")
            .. formatCount(data.count)
            .. T("UI_RZSP_AlertCmdTotalSuffix", " in the current second.")
    end
    if alert.kind == "out-push-key" and data.key and data.count then
        return cleanText(data.key, 44)
            .. T("UI_RZSP_AlertOutKeyMiddle", " sent ")
            .. formatCount(data.count)
            .. T("UI_RZSP_AlertOutKeySuffix", " server pushes in the current second.")
    end
    if alert.kind == "out-moddata-key" and data.key and data.count then
        return cleanText(data.key, 44)
            .. T("UI_RZSP_AlertModDataKeyMiddle", " synced ")
            .. formatCount(data.count)
            .. T("UI_RZSP_AlertModDataKeySuffix", " times in the current second.")
    end
    if alert.kind == "out-weight-key" and data.key and data.weight then
        return cleanText(data.key, 44)
            .. T("UI_RZSP_AlertOutWeightKeyMiddle", " reached estimated outbound load ")
            .. formatCount(data.weight)
            .. T("UI_RZSP_AlertOutWeightKeySuffix", " in the current second.")
    end
    if alert.kind == "out-weight-total" and data.weight then
        return T("UI_RZSP_AlertOutWeightTotalPrefix", "Server Lua pushes reached estimated outbound load ")
            .. formatCount(data.weight)
            .. T("UI_RZSP_AlertOutWeightTotalSuffix", " in the current second.")
    end

    return cleanText(alert.text or "", 190)
end

local function drawListRow(list, y, item, alt)
    local row = item.item or {}
    local h = list.itemheight or 48
    local bg = alt and Theme.rowA or Theme.rowB
    local leftPad = 10
    local rightPad = 10
    if list:isVScrollBarVisible() then
        local scrollWidth = 13
        if list.vscroll and list.vscroll.getWidth then
            scrollWidth = list.vscroll:getWidth()
        end
        rightPad = scrollWidth + 14
    end
    local textWidth = math.max(40, list:getWidth() - leftPad - rightPad)
    local primaryText = fitTextToWidth(UIFont.Small, row.primary or "", textWidth)
    local secondaryText = fitTextToWidth(UIFont.Small, row.secondary or "", textWidth)

    if list.selected == item.index then
        bg = Theme.rowSelected
    elseif list.mouseoverselected == item.index then
        bg = Theme.rowHover
    end

    list:drawRect(0, y, list:getWidth(), h, bg.a, bg.r, bg.g, bg.b)
    list:drawRectBorder(0, y, list:getWidth(), h, 0.20, Theme.cardBorder.r, Theme.cardBorder.g, Theme.cardBorder.b)

    if row.placeholder then
        list:drawText(primaryText, leftPad, y + 14, Theme.textDim.r, Theme.textDim.g, Theme.textDim.b, 1, UIFont.Small)
        return y + h
    end

    list:drawText(primaryText, leftPad, y + 7, Theme.text.r, Theme.text.g, Theme.text.b, 1, UIFont.Small)
    if row.tertiary and row.tertiary ~= "" then
        local tertiaryText = fitTextToWidth(UIFont.Small, row.tertiary, textWidth)
        list:drawText(secondaryText, leftPad, y + 23, Theme.textDim.r, Theme.textDim.g, Theme.textDim.b, 1, UIFont.Small)
        list:drawText(tertiaryText, leftPad, y + 39, Theme.textSoft.r, Theme.textSoft.g, Theme.textSoft.b, 1, UIFont.Small)
    else
        list:drawText(secondaryText, leftPad, y + 25, Theme.textDim.r, Theme.textDim.g, Theme.textDim.b, 1, UIFont.Small)
    end
    return y + h
end

RZServerPulsePanel = ISCollapsableWindow:derive("RZServerPulsePanel")

function RZServerPulsePanel:new(x, y, width, height)
    local o = ISCollapsableWindow:new(x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    o.title = T("UI_RZSP_Title", "Server Pulse")
    o.resizable = true
    o.pin = false
    o.snapshot = nil
    o.lastRequestMs = 0
    o.moveWithMouse = true
    o.backgroundColor = { r = Theme.panelBg.r, g = Theme.panelBg.g, b = Theme.panelBg.b, a = Theme.panelBg.a }
    o.borderColor = { r = Theme.panelBorder.r, g = Theme.panelBorder.g, b = Theme.panelBorder.b, a = Theme.panelBorder.a }
    o.layout = {}
    o.metricWidgets = {}
    return o
end

function RZServerPulsePanel:initialise()
    ISCollapsableWindow.initialise(self)
end

function RZServerPulsePanel:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if Client.panel == self then
        Client.panel = nil
    end
end

function RZServerPulsePanel:createMetricWidgets()
    local titles = {
        T("UI_RZSP_CardPlayers", "Players Online"),
        T("UI_RZSP_CardRhythm", "Server Rhythm"),
        T("UI_RZSP_CardCommands", "Command Load"),
        T("UI_RZSP_CardStalls", "Stalls"),
    }

    for i = 1, 4 do
        local card = {}

        card.title = ISLabel:new(0, 0, 16, titles[i], Theme.accent.r, Theme.accent.g, Theme.accent.b, 1, UIFont.Small, true)
        card.title:initialise()
        card.title:instantiate()
        self:addChild(card.title)

        card.value = ISLabel:new(0, 0, 20, "-", Theme.text.r, Theme.text.g, Theme.text.b, 1, UIFont.Medium, true)
        card.value:initialise()
        card.value:instantiate()
        self:addChild(card.value)

        card.sub = ISLabel:new(0, 0, 16, "", Theme.textDim.r, Theme.textDim.g, Theme.textDim.b, 1, UIFont.Small, true)
        card.sub:initialise()
        card.sub:instantiate()
        self:addChild(card.sub)

        self.metricWidgets[i] = card
    end
end

function RZServerPulsePanel:createChildren()
    ISCollapsableWindow.createChildren(self)

    self:createMetricWidgets()

    self.refreshButton = ISButton:new(0, 0, 92, 22, T("UI_RZSP_Refresh", "Refresh"), self, self.onManualRefresh)
    self.refreshButton:initialise()
    self.refreshButton:instantiate()
    self.refreshButton.backgroundColor = { r = Theme.button.r, g = Theme.button.g, b = Theme.button.b, a = Theme.button.a }
    self.refreshButton.backgroundColorMouseOver = { r = Theme.buttonHover.r, g = Theme.buttonHover.g, b = Theme.buttonHover.b, a = Theme.buttonHover.a }
    self:addChild(self.refreshButton)

    self.historyButton = ISButton:new(0, 0, 92, 22, T("UI_RZSP_History", "History"), self, self.onOpenHistory)
    self.historyButton:initialise()
    self.historyButton:instantiate()
    self.historyButton.backgroundColor = { r = Theme.button.r, g = Theme.button.g, b = Theme.button.b, a = Theme.button.a }
    self.historyButton.backgroundColorMouseOver = { r = Theme.buttonHover.r, g = Theme.buttonHover.g, b = Theme.buttonHover.b, a = Theme.buttonHover.a }
    self:addChild(self.historyButton)
    setTooltip(self.historyButton, T("UI_RZSP_HistoryButtonTooltip", "Open recent peaks and period rollups."))

    self.assessmentLabel = ISLabel:new(0, 0, 18, "", Theme.textSoft.r, Theme.textSoft.g, Theme.textSoft.b, 1, UIFont.Small, true)
    self.assessmentLabel:initialise()
    self.assessmentLabel:instantiate()
    self:addChild(self.assessmentLabel)

    self.alertLabel = ISLabel:new(0, 0, 18, "", Theme.textSoft.r, Theme.textSoft.g, Theme.textSoft.b, 1, UIFont.Small, true)
    self.alertLabel:initialise()
    self.alertLabel:instantiate()
    self:addChild(self.alertLabel)

    self.modulesList = ISScrollingListBox:new(0, 0, 100, 100)
    self.modulesList:initialise()
    self.modulesList:instantiate()
    self.modulesList.itemheight = 48
    self.modulesList.doDrawItem = drawListRow
    self.modulesList.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    self:addChild(self.modulesList)

    self.commandsList = ISScrollingListBox:new(0, 0, 100, 100)
    self.commandsList:initialise()
    self.commandsList:instantiate()
    self.commandsList.itemheight = 48
    self.commandsList.doDrawItem = drawListRow
    self.commandsList.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    self:addChild(self.commandsList)

    self.playersList = ISScrollingListBox:new(0, 0, 100, 100)
    self.playersList:initialise()
    self.playersList:instantiate()
    self.playersList.itemheight = 48
    self.playersList.doDrawItem = drawListRow
    self.playersList.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    self:addChild(self.playersList)

    self.callbacksList = ISScrollingListBox:new(0, 0, 100, 100)
    self.callbacksList:initialise()
    self.callbacksList:instantiate()
    self.callbacksList.itemheight = 48
    self.callbacksList.doDrawItem = drawListRow
    self.callbacksList.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    self:addChild(self.callbacksList)

    self.noteLabel = ISLabel:new(0, 0, 16, "", Theme.textDim.r, Theme.textDim.g, Theme.textDim.b, 1, UIFont.Small, true)
    self.noteLabel:initialise()
    self.noteLabel:instantiate()
    self:addChild(self.noteLabel)

    self:applyLayout()
    self:refreshFromSnapshot()
end

function RZServerPulsePanel:buildLayout()
    local pad = 14
    local gap = 10
    local contentX = pad
    local contentY = 34
    local contentW = self.width - (pad * 2)
    local contentH = self.height - contentY - pad

    local metricH = 74
    local cardsPerRow = 4
    local metricW = math.floor((contentW - (gap * (cardsPerRow - 1))) / cardsPerRow)

    local metrics = {}
    for i = 1, 4 do
        metrics[i] = {
            x = contentX + ((i - 1) * (metricW + gap)),
            y = contentY,
            w = metricW,
            h = metricH,
        }
    end

    local assessY = contentY + metricH + gap
    local assessH = 50
    local alertY = assessY + assessH + gap
    local alertH = 50
    local listsY = alertY + alertH + gap
    local footerH = 34
    local availableH = self.height - listsY - footerH - pad
    local profilerH = math.max(112, math.floor(availableH * 0.48))
    local listH = availableH - profilerH - gap
    local colW = math.floor((contentW - (gap * 2)) / 3)

    return {
        pad = pad,
        gap = gap,
        metrics = metrics,
        assess = { x = contentX, y = assessY, w = contentW, h = assessH },
        alert = { x = contentX, y = alertY, w = contentW, h = alertH },
        lists = {
            { x = contentX, y = listsY + profilerH + gap, w = colW, h = listH, title = T("UI_RZSP_TopModules", "Top Modules") },
            { x = contentX + colW + gap, y = listsY + profilerH + gap, w = colW, h = listH, title = T("UI_RZSP_TopCommands", "Top Commands") },
            { x = contentX + ((colW + gap) * 2), y = listsY + profilerH + gap, w = colW, h = listH, title = T("UI_RZSP_TopPlayers", "Top Players") },
        },
        profiler = { x = contentX, y = listsY, w = contentW, h = profilerH, title = T("UI_RZSP_CallbackProfiler", "Lua Callback Profiler - estimated cost (10s)") },
        footer = { x = contentX, y = self.height - footerH - 8, w = contentW, h = footerH },
    }
end

function RZServerPulsePanel:applyLayout()
    self.layout = self:buildLayout()
    local layout = self.layout

    self.refreshButton:setX(self.width - 112)
    self.refreshButton:setY(32)
    self.historyButton:setX(self.width - 216)
    self.historyButton:setY(32)

    for i, card in ipairs(self.metricWidgets) do
        local rect = layout.metrics[i]
        placeLabel(card.title, rect.x + 12, rect.y + 8)
        placeLabel(card.value, rect.x + 12, rect.y + 28)
        placeLabel(card.sub, rect.x + 12, rect.y + 50)
    end

    placeLabel(self.assessmentLabel, layout.assess.x + 12, layout.assess.y + 27)

    placeLabel(self.alertLabel, layout.alert.x + 12, layout.alert.y + 27)

    self.modulesList:setX(layout.lists[1].x + 1)
    self.modulesList:setY(layout.lists[1].y + 25)
    self.modulesList:setWidth(layout.lists[1].w - 2)
    self.modulesList:setHeight(layout.lists[1].h - 26)
    refreshListScrollBar(self.modulesList)

    self.commandsList:setX(layout.lists[2].x + 1)
    self.commandsList:setY(layout.lists[2].y + 25)
    self.commandsList:setWidth(layout.lists[2].w - 2)
    self.commandsList:setHeight(layout.lists[2].h - 26)
    refreshListScrollBar(self.commandsList)

    self.playersList:setX(layout.lists[3].x + 1)
    self.playersList:setY(layout.lists[3].y + 25)
    self.playersList:setWidth(layout.lists[3].w - 2)
    self.playersList:setHeight(layout.lists[3].h - 26)
    refreshListScrollBar(self.playersList)

    self.callbacksList:setX(layout.profiler.x + 1)
    self.callbacksList:setY(layout.profiler.y + 25)
    self.callbacksList:setWidth(layout.profiler.w - 2)
    self.callbacksList:setHeight(layout.profiler.h - 26)
    refreshListScrollBar(self.callbacksList)

    placeLabel(self.noteLabel, layout.footer.x + 10, layout.footer.y + 10)
end

function RZServerPulsePanel:prerender()
    ISCollapsableWindow.prerender(self)

    local layout = self.layout
    if not layout or not layout.metrics then
        return
    end

    for i = 1, 4 do
        drawCard(self, layout.metrics[i], nil, Theme.accent)
    end

    drawCard(self, layout.assess, T("UI_RZSP_Assessment", "Assessment"), Theme.warn)
    drawCard(self, layout.alert, T("UI_RZSP_RecentAlert", "Recent Alert"), Theme.bad)

    for i = 1, 3 do
        drawCard(self, layout.lists[i], layout.lists[i].title, Theme.accentSoft)
    end
    drawCard(self, layout.profiler, layout.profiler.title, Theme.warn)

    drawCard(self, layout.footer, nil, Theme.accent)
end

function RZServerPulsePanel:onManualRefresh()
    maybePollSnapshot(true)
end

function RZServerPulsePanel:onOpenHistory()
    RZ_ServerPulse.Client.OpenHistoryPanel()
end

function RZServerPulsePanel:setSnapshot(snapshot)
    self.snapshot = snapshot
    self:refreshFromSnapshot()
end

function RZServerPulsePanel:fillList(list, rows, placeholderText)
    list:clear()

    if not rows or #rows == 0 then
        list:addItem("", {
            placeholder = true,
            primary = placeholderText,
        })
        refreshListScrollBar(list)
        return
    end

    for _, row in ipairs(rows) do
        list:addItem("", row)
    end
    refreshListScrollBar(list)
end

function RZServerPulsePanel:refreshFromSnapshot()
    local data = self.snapshot
    local playersTooltip = T(
        "UI_RZSP_TipPlayers",
        "Shows how many players are online right now. Use this to compare lag against player count and peak population."
    )
    local rhythmTooltip = T(
        "UI_RZSP_TipRhythm",
        "TPS shows the server rhythm in the 10-second window. Avg is the average tick gap and Peak is the worst pause. Lower TPS and higher ms usually mean the server is struggling."
    )
    local commandsTooltip = T(
        "UI_RZSP_TipCommands",
        "Shows inbound client commands and outbound Lua pushes in 10s and 60s. The outbound side includes sendServerCommand and ModData transmit, with an estimated payload score in the history tooltip."
    )
    local stallsTooltip = T(
        "UI_RZSP_TipStalls",
        "Warn stalls count tick gaps from "
            .. tostring(Const.StallWarnMs)
            .. " ms upward. Bad stalls count severe gaps from "
            .. tostring(Const.StallBadMs)
            .. " ms upward."
    )

    for i, tooltip in ipairs({ playersTooltip, rhythmTooltip, commandsTooltip, stallsTooltip }) do
        setTooltip(self.metricWidgets[i].title, tooltip)
        setTooltip(self.metricWidgets[i].value, tooltip)
        setTooltip(self.metricWidgets[i].sub, tooltip)
    end

    if not data then
        setLabelText(self.metricWidgets[1].value, "-", Theme.text)
        setLabelText(self.metricWidgets[1].sub, T("UI_RZSP_Waiting", "Waiting for server sample..."), Theme.textDim)

        setLabelText(self.metricWidgets[2].value, "-", Theme.text)
        setLabelText(self.metricWidgets[2].sub, "", Theme.textDim)

        setLabelText(self.metricWidgets[3].value, "-", Theme.text)
        setLabelText(self.metricWidgets[3].sub, "", Theme.textDim)

        setLabelText(self.metricWidgets[4].value, "-", Theme.text)
        setLabelText(self.metricWidgets[4].sub, "", Theme.textDim)

        setLabelText(self.assessmentLabel, T("UI_RZSP_Waiting", "Waiting for server sample..."), Theme.textSoft)
        setLabelText(self.alertLabel, T("UI_RZSP_NoAlerts", "No recent alerts."), Theme.textDim)
        setLabelText(self.noteLabel, T("UI_RZSP_FooterHint", "This panel tracks client commands plus Lua outbound pushes like sendServerCommand and ModData. Vanilla streaming, zombies, and map sync can still spike outside this view."), Theme.textDim)
        setTooltip(self.assessmentLabel, getAssessmentTooltip(nil))
        setTooltip(self.alertLabel, getAlertTooltip(nil))
        setTooltip(self.noteLabel, T("UI_RZSP_FooterHint", "This panel tracks client commands plus Lua outbound pushes like sendServerCommand and ModData. Vanilla streaming, zombies, and map sync can still spike outside this view."))

        self:fillList(self.modulesList, nil, T("UI_RZSP_EmptyModules", "No module traffic yet."))
        self:fillList(self.commandsList, nil, T("UI_RZSP_EmptyCommands", "No command samples yet."))
        self:fillList(self.playersList, nil, T("UI_RZSP_EmptyPlayers", "No player bursts yet."))
        self:fillList(self.callbacksList, nil, T("UI_RZSP_EmptyCallbacks", "No profiled callbacks yet. ServerPulse must load before monitored mods."))
        return
    end

    setLabelText(self.metricWidgets[1].value, formatCount(data.onlinePlayers), Theme.text)
    setLabelText(self.metricWidgets[1].sub, T("UI_RZSP_OnlineNow", "online now"), Theme.textDim)

    setLabelText(self.metricWidgets[2].value, "TPS " .. formatTps(data.tick10 and data.tick10.tps), Theme.text)
    setLabelText(
        self.metricWidgets[2].sub,
        "Avg " .. formatCount(data.tick10 and data.tick10.avgMs) .. " ms | " ..
        T("UI_RZSP_Peak", "Peak") .. " " .. formatCount(data.tick10 and data.tick10.maxGap) .. " ms",
        Theme.textDim
    )

    setLabelText(
        self.metricWidgets[3].value,
        "In " .. formatCount(data.commands10) .. " | Out " .. formatCount(data.outbound10 and data.outbound10.total),
        Theme.text
    )
    setLabelText(
        self.metricWidgets[3].sub,
        "60s " .. formatCount(data.commands60) .. " / " .. formatCount(data.outbound60 and data.outbound60.total)
            .. " | est " .. formatCount(data.outbound10 and data.outbound10.weight),
        Theme.textDim
    )

    local warnCount = formatCount(data.tick10 and data.tick10.stallWarn)
    local badCount = formatCount(data.tick10 and data.tick10.stallBad)
    local stallColor = Theme.good
    if tonumber(data.tick10 and data.tick10.stallBad) and tonumber(data.tick10.stallBad) > 0 then
        stallColor = Theme.bad
    elseif tonumber(data.tick10 and data.tick10.stallWarn) and tonumber(data.tick10.stallWarn) > 0 then
        stallColor = Theme.warn
    end
    setLabelText(self.metricWidgets[4].value, warnCount .. " | " .. badCount, stallColor)
    setLabelText(
        self.metricWidgets[4].sub,
        T("UI_RZSP_LabelWarn", "Warn stalls") .. " | " .. T("UI_RZSP_LabelBad", "Bad stalls"),
        Theme.textDim
    )

    local causeText = cleanText(formatCauseText(data.cause), 190)
    local causeColor = Theme.textSoft
    if data.cause and data.cause.code == "callback_pressure" then
        causeColor = Theme.bad
    elseif data.cause and data.cause.code == "mod_pressure" then
        causeColor = Theme.warn
    elseif data.cause and data.cause.code == "server_push" then
        causeColor = Theme.warn
    elseif data.cause and data.cause.code == "server_load" then
        causeColor = Theme.bad
    elseif data.cause and data.cause.code == "stable" then
        causeColor = Theme.good
    end
    setLabelText(self.assessmentLabel, causeText, causeColor)
    setTooltip(self.assessmentLabel, getAssessmentTooltip(data.cause and data.cause.code or nil))

    local firstAlert = data.alerts and data.alerts[1] or nil
    if firstAlert then
        setLabelText(self.alertLabel, cleanText(formatAlertText(firstAlert), 190), Theme.bad)
    else
        setLabelText(self.alertLabel, T("UI_RZSP_NoAlerts", "No recent alerts."), Theme.textDim)
    end
    setTooltip(self.alertLabel, getAlertTooltip(firstAlert))

    local moduleRows = {}
    for i, row in ipairs(data.topModules or {}) do
        moduleRows[i] = {
            primary = cleanText(row.module, 26),
            secondary = cleanText(row.owner, 18) .. " | 10s " .. formatCount(row.count10) .. " | 60s " .. formatCount(row.count60),
        }
    end

    local commandRows = {}
    for i, row in ipairs(data.topCommands or {}) do
        commandRows[i] = {
            primary = cleanText(row.key, 34),
            secondary = "10s " .. formatCount(row.count10) .. " | 60s " .. formatCount(row.count60),
        }
    end

    local playerRows = {}
    for i, row in ipairs(data.topPlayers or {}) do
        playerRows[i] = {
            primary = cleanText(row.label, 18) .. " [" .. cleanText(row.access, 10) .. "]",
            secondary = "10s " .. formatCount(row.count10) .. " | " .. cleanText(row.last, 22),
        }
    end

    local callbackRows = {}
    local profiler = data.profiler or {}
    for i, row in ipairs(profiler.top10 or {}) do
        callbackRows[i] = {
            primary = cleanText(row.mod, 24) .. " | " .. cleanText(row.event, 22) .. " | " .. formatCount(row.estimatedMs) .. " ms est",
            secondary = "avg " .. tostring(row.avgMs or 0) .. " ms | peak " .. formatCount(row.maxMs) .. " ms | "
                .. cleanText(row.source, 64) .. ":" .. formatCount(row.line),
            tooltip = tostring(row.source or "unknown") .. ":" .. tostring(row.line or 0)
                .. "\nSamples: " .. tostring(row.samples or 0) .. " (1/" .. tostring(profiler.sampleEvery or 1) .. ")",
        }
    end

    self:fillList(self.modulesList, moduleRows, T("UI_RZSP_EmptyModules", "No module traffic yet."))
    self:fillList(self.commandsList, commandRows, T("UI_RZSP_EmptyCommands", "No command samples yet."))
    self:fillList(self.playersList, playerRows, T("UI_RZSP_EmptyPlayers", "No player bursts yet."))
    self:fillList(self.callbacksList, callbackRows, T("UI_RZSP_EmptyCallbacks", "No profiled callbacks yet. Check load order and profiler coverage."))

    local coverage = "Profiler: " .. formatCount(profiler.capturedCallbacks) .. " callbacks | "
        .. formatCount(profiler.hookedEvents) .. " events | sample 1/" .. formatCount(profiler.sampleEvery)
        .. " | log " .. cleanText(profiler.logFile or "disabled", 34)
    setLabelText(self.noteLabel, coverage, Theme.textDim)
    setTooltip(self.noteLabel, coverage .. "\nOnly callbacks registered after ServerPulse are covered. Java/engine work is outside this profiler.")
end

function RZServerPulsePanel:update()
    ISUIElement.update(self)
    maybePollSnapshot(false)
end

function RZServerPulsePanel:onResize()
    ISUIElement.onResize(self)
    self:applyLayout()
end

local function formatHistoryWindow(minutes)
    local value = math.max(0, math.floor(tonumber(minutes) or 0))
    if value >= 60 and (value % 60) == 0 then
        return tostring(math.floor(value / 60)) .. "h"
    end
    return tostring(value) .. "m"
end

local formatHistoryTopCommand
local formatHistoryTopModule
local formatHistoryCommandSummary
local formatHistoryTopOutbound
local formatHistoryTopModData
local formatHistoryOutboundSummary

local function buildHistoryPeriodTooltip(period)
    if not period then
        return T("UI_RZSP_HistoryEmpty", "No peak history recorded yet.")
    end

    local topModule = period.topModule and cleanText(period.topModule.module, 24) or T("UI_RZSP_HistoryNoPeak", "no top module")
    local topCommand = period.topCommand and cleanText(period.topCommand.key, 36) or T("UI_RZSP_HistoryNoPeak", "no top command")
    local topOutbound = formatHistoryTopOutbound(period, 28)
    local topModData = formatHistoryTopModData(period, 24)
    return formatHistoryWindow(period.minutes)
        .. " | TPS "
        .. formatTps(period.tps)
        .. " | "
        .. T("UI_RZSP_HistoryAvgShort", "Avg")
        .. " "
        .. formatCount(period.avgMs)
        .. " ms | "
        .. T("UI_RZSP_Peak", "Peak")
        .. " "
        .. formatCount(period.maxGap)
        .. " ms | "
        .. formatCount(period.commandsTotal)
        .. " "
        .. T("UI_RZSP_HistoryCommandsShort", "cmds")
        .. " | "
        .. T("UI_RZSP_HistoryTopModuleShort", "Mod")
        .. " "
        .. topModule
        .. " | "
        .. T("UI_RZSP_HistoryTopCommandShort", "Cmd")
        .. " "
        .. topCommand
        .. " | "
        .. T("UI_RZSP_HistoryOutShort", "Out")
        .. " "
        .. formatCount(period.outboundTotal)
        .. " | "
        .. T("UI_RZSP_HistoryPushShort", "Push")
        .. " "
        .. topOutbound
        .. " | "
        .. T("UI_RZSP_HistoryModDataShort", "MD")
        .. " "
        .. topModData
end

formatHistoryTopCommand = function(row, maxLen)
    return row and row.topCommand and cleanText(row.topCommand.key, maxLen or 30)
        or T("UI_RZSP_HistoryNoCommand", "no top command")
end

formatHistoryTopModule = function(row, maxLen)
    return row and row.topModule and cleanText(row.topModule.module, maxLen or 18)
        or T("UI_RZSP_HistoryNoPeak", "no top module")
end

formatHistoryCommandSummary = function(row)
    local commandsTotal = tonumber(row and row.commandsTotal) or tonumber(row and row.commands10) or 0
    if commandsTotal <= 0 then
        return formatCount(commandsTotal) .. " " .. T("UI_RZSP_HistoryCommandsShort", "cmds")
            .. " | " .. T("UI_RZSP_HistoryNoCommandBurst", "no command burst")
    end

    return formatCount(commandsTotal) .. " " .. T("UI_RZSP_HistoryCommandsShort", "cmds")
        .. " | " .. T("UI_RZSP_HistoryTopCommandShort", "Cmd")
        .. " "
        .. formatHistoryTopCommand(row, 24)
end

formatHistoryTopOutbound = function(row, maxLen)
    return row and row.topOutbound and cleanText(row.topOutbound.key, maxLen or 28)
        or T("UI_RZSP_HistoryNoOutbound", "no outbound push")
end

formatHistoryTopModData = function(row, maxLen)
    return row and row.topModData and cleanText(row.topModData.key, maxLen or 24)
        or T("UI_RZSP_HistoryNoModData", "no moddata sync")
end

formatHistoryOutboundSummary = function(row)
    local outboundTotal = tonumber(row and row.outboundTotal)
        or tonumber(row and row.outbound10 and row.outbound10.total)
        or 0
    if outboundTotal <= 0 then
        return T("UI_RZSP_HistoryOutShort", "Out") .. " " .. formatCount(outboundTotal)
            .. " | " .. T("UI_RZSP_HistoryNoOutbound", "no outbound push")
    end

    return T("UI_RZSP_HistoryOutShort", "Out") .. " " .. formatCount(outboundTotal)
        .. " | " .. T("UI_RZSP_HistoryPushShort", "Push")
        .. " " .. formatHistoryTopOutbound(row, 24)
end

RZServerPulseHistoryPanel = ISCollapsableWindow:derive("RZServerPulseHistoryPanel")

function RZServerPulseHistoryPanel:new(x, y, width, height)
    local o = ISCollapsableWindow:new(x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    o.title = T("UI_RZSP_HistoryTitle", "Peak History")
    o.resizable = true
    o.pin = false
    o.snapshot = nil
    o.moveWithMouse = true
    o.backgroundColor = { r = Theme.panelBg.r, g = Theme.panelBg.g, b = Theme.panelBg.b, a = Theme.panelBg.a }
    o.borderColor = { r = Theme.panelBorder.r, g = Theme.panelBorder.g, b = Theme.panelBorder.b, a = Theme.panelBorder.a }
    o.layout = {}
    o.summaryWidgets = {}
    return o
end

function RZServerPulseHistoryPanel:initialise()
    ISCollapsableWindow.initialise(self)
end

function RZServerPulseHistoryPanel:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if Client.historyPanel == self then
        Client.historyPanel = nil
    end
end

function RZServerPulseHistoryPanel:createSummaryWidgets()
    for i = 1, #(Const.HistoryPeriods or {}) do
        local card = {}

        card.title = ISLabel:new(0, 0, 16, "-", Theme.accent.r, Theme.accent.g, Theme.accent.b, 1, UIFont.Small, true)
        card.title:initialise()
        card.title:instantiate()
        self:addChild(card.title)

        card.value = ISLabel:new(0, 0, 20, "-", Theme.text.r, Theme.text.g, Theme.text.b, 1, UIFont.Medium, true)
        card.value:initialise()
        card.value:instantiate()
        self:addChild(card.value)

        card.sub = ISLabel:new(0, 0, 16, "", Theme.textDim.r, Theme.textDim.g, Theme.textDim.b, 1, UIFont.Small, true)
        card.sub:initialise()
        card.sub:instantiate()
        self:addChild(card.sub)

        card.detail = ISLabel:new(0, 0, 16, "", Theme.textSoft.r, Theme.textSoft.g, Theme.textSoft.b, 1, UIFont.Small, true)
        card.detail:initialise()
        card.detail:instantiate()
        self:addChild(card.detail)

        self.summaryWidgets[i] = card
    end
end

function RZServerPulseHistoryPanel:createChildren()
    ISCollapsableWindow.createChildren(self)

    self:createSummaryWidgets()

    self.incidentsList = ISScrollingListBox:new(0, 0, 100, 100)
    self.incidentsList:initialise()
    self.incidentsList:instantiate()
    self.incidentsList.itemheight = 62
    self.incidentsList.doDrawItem = drawListRow
    self.incidentsList.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    self:addChild(self.incidentsList)

    self.noteLabel = ISLabel:new(0, 0, 16, "", Theme.textDim.r, Theme.textDim.g, Theme.textDim.b, 1, UIFont.Small, true)
    self.noteLabel:initialise()
    self.noteLabel:instantiate()
    self:addChild(self.noteLabel)

    self:applyLayout()
    self:refreshFromSnapshot()
end

function RZServerPulseHistoryPanel:buildLayout()
    local pad = 14
    local gap = 10
    local contentX = pad
    local contentY = 34
    local contentW = self.width - (pad * 2)
    local cardCount = math.max(1, #(Const.HistoryPeriods or {}))
    local summaryH = 92
    local summaryW = math.floor((contentW - (gap * (cardCount - 1))) / cardCount)
    local summary = {}

    for i = 1, cardCount do
        summary[i] = {
            x = contentX + ((i - 1) * (summaryW + gap)),
            y = contentY,
            w = summaryW,
            h = summaryH,
        }
    end

    local listY = contentY + summaryH + gap
    local footerH = 34
    local listH = self.height - listY - footerH - pad

    return {
        summary = summary,
        list = { x = contentX, y = listY, w = contentW, h = listH, title = T("UI_RZSP_HistoryIncidents", "Recent Peaks") },
        footer = { x = contentX, y = self.height - footerH - 8, w = contentW, h = footerH },
    }
end

function RZServerPulseHistoryPanel:applyLayout()
    self.layout = self:buildLayout()
    local layout = self.layout

    for i, card in ipairs(self.summaryWidgets) do
        local rect = layout.summary[i]
        placeLabel(card.title, rect.x + 12, rect.y + 8)
        placeLabel(card.value, rect.x + 12, rect.y + 28)
        placeLabel(card.sub, rect.x + 12, rect.y + 49)
        placeLabel(card.detail, rect.x + 12, rect.y + 67)
    end

    self.incidentsList:setX(layout.list.x + 1)
    self.incidentsList:setY(layout.list.y + 25)
    self.incidentsList:setWidth(layout.list.w - 2)
    self.incidentsList:setHeight(layout.list.h - 26)
    refreshListScrollBar(self.incidentsList)

    placeLabel(self.noteLabel, layout.footer.x + 10, layout.footer.y + 10)
end

function RZServerPulseHistoryPanel:prerender()
    ISCollapsableWindow.prerender(self)

    local layout = self.layout
    if not layout or not layout.summary then
        return
    end

    for i = 1, #layout.summary do
        drawCard(self, layout.summary[i], nil, Theme.accent)
    end

    drawCard(self, layout.list, layout.list.title, Theme.accentSoft)
    drawCard(self, layout.footer, nil, Theme.accent)
end

function RZServerPulseHistoryPanel:fillList(list, rows, placeholderText)
    list:clear()

    if not rows or #rows == 0 then
        list:addItem("", {
            placeholder = true,
            primary = placeholderText,
        })
        refreshListScrollBar(list)
        return
    end

    for _, row in ipairs(rows) do
        list:addItem("", row)
    end
    refreshListScrollBar(list)
end

function RZServerPulseHistoryPanel:setSnapshot(snapshot)
    self.snapshot = snapshot
    self:refreshFromSnapshot()
end

function RZServerPulseHistoryPanel:refreshFromSnapshot()
    local data = self.snapshot
    local history = data and data.history or nil
    local periods = history and history.periods or nil
    local incidents = history and history.incidents or nil

    for i, card in ipairs(self.summaryWidgets) do
        local period = periods and periods[i] or nil
        setLabelText(card.title, formatHistoryWindow((Const.HistoryPeriods or {})[i] or 0), Theme.accent)
        if period then
            setLabelText(card.value, T("UI_RZSP_Peak", "Peak") .. " " .. formatCount(period.maxGap) .. " ms", Theme.text)
            setLabelText(
                card.sub,
                formatHistoryCommandSummary(period),
                Theme.textDim
            )
            setLabelText(
                card.detail,
                formatHistoryOutboundSummary(period),
                Theme.textSoft
            )
            local tooltip = buildHistoryPeriodTooltip(period)
            setTooltip(card.title, tooltip)
            setTooltip(card.value, tooltip)
            setTooltip(card.sub, tooltip)
            setTooltip(card.detail, tooltip)
        else
            setLabelText(card.value, "-", Theme.text)
            setLabelText(card.sub, T("UI_RZSP_HistoryEmpty", "No peak history recorded yet."), Theme.textDim)
            setLabelText(card.detail, "", Theme.textSoft)
            setTooltip(card.title, T("UI_RZSP_HistoryEmpty", "No peak history recorded yet."))
            setTooltip(card.value, T("UI_RZSP_HistoryEmpty", "No peak history recorded yet."))
            setTooltip(card.sub, T("UI_RZSP_HistoryEmpty", "No peak history recorded yet."))
            setTooltip(card.detail, T("UI_RZSP_HistoryEmpty", "No peak history recorded yet."))
        end
    end

    local incidentRows = {}
    for i, row in ipairs(incidents or {}) do
        local incidentOutboundTotal = tonumber(row.outbound10 and row.outbound10.total) or 0
        local tertiaryText = T("UI_RZSP_HistoryTopCommandShort", "Cmd") .. " " .. formatHistoryTopCommand(row, 20)
            .. " | " .. formatHistoryOutboundSummary(row)
        if row.topModData then
            tertiaryText = tertiaryText .. " | " .. T("UI_RZSP_HistoryModDataShort", "MD") .. " " .. formatHistoryTopModData(row, 18)
        elseif incidentOutboundTotal > 0 then
            tertiaryText = tertiaryText .. " | " .. T("UI_RZSP_HistoryModDataShort", "MD") .. " " .. formatHistoryTopModData(row, 18)
        end
        incidentRows[i] = {
            primary = formatClock(row.ts) .. " | " .. cleanText(formatAlertText(row), 44),
            secondary = "TPS " .. formatTps(row.tick10 and row.tick10.tps) .. " | "
                .. T("UI_RZSP_Peak", "Peak") .. " " .. formatCount(row.tick10 and row.tick10.maxGap) .. " ms | "
                .. formatCount(row.commands10) .. " " .. T("UI_RZSP_HistoryCommandsShort", "cmds"),
            tertiary = tertiaryText,
        }
    end

    self:fillList(self.incidentsList, incidentRows, T("UI_RZSP_HistoryEmpty", "No peak history recorded yet."))
    setLabelText(
        self.noteLabel,
        T("UI_RZSP_HistoryFooter", "This history is collected on the server even while the live panel is closed."),
        Theme.textDim
    )
    setTooltip(
        self.noteLabel,
        T("UI_RZSP_HistoryFooter", "This history is collected on the server even while the live panel is closed.")
    )
end

function RZServerPulseHistoryPanel:update()
    ISUIElement.update(self)
    maybePollSnapshot(false)
end

function RZServerPulseHistoryPanel:onResize()
    ISUIElement.onResize(self)
    self:applyLayout()
end

local function ensurePanel()
    if Client.panel then
        if not Client.panel:getIsVisible() then
            Client.panel:addToUIManager()
            Client.panel:setVisible(true)
            Client.panel:bringToTop()
            Client.panel:setSnapshot(Client.latestSnapshot)
            maybePollSnapshot(true)
        end
        return Client.panel
    end

    local core = getCore()
    local width = math.floor(math.max(980, core:getScreenWidth() * 0.68))
    local height = math.floor(math.max(620, core:getScreenHeight() * 0.60))
    local x = math.floor((core:getScreenWidth() - width) / 2)
    local y = math.floor((core:getScreenHeight() - height) / 2)

    local panel = RZServerPulsePanel:new(x, y, width, height)
    panel:initialise()
    panel:instantiate()
    panel:addToUIManager()
    panel:setVisible(true)
    panel:setSnapshot(Client.latestSnapshot)
    maybePollSnapshot(true)

    Client.panel = panel
    return panel
end

local function ensureHistoryPanel()
    if Client.historyPanel then
        if not Client.historyPanel:getIsVisible() then
            Client.historyPanel:addToUIManager()
            Client.historyPanel:setVisible(true)
            Client.historyPanel:bringToTop()
            Client.historyPanel:setSnapshot(Client.latestSnapshot)
            maybePollSnapshot(true)
        end
        return Client.historyPanel
    end

    local core = getCore()
    local width = math.floor(math.max(920, core:getScreenWidth() * 0.62))
    local height = math.floor(math.max(520, core:getScreenHeight() * 0.52))
    local x = math.floor((core:getScreenWidth() - width) / 2) + 24
    local y = math.floor((core:getScreenHeight() - height) / 2) + 24

    local panel = RZServerPulseHistoryPanel:new(x, y, width, height)
    panel:initialise()
    panel:instantiate()
    panel:addToUIManager()
    panel:setVisible(true)
    panel:setSnapshot(Client.latestSnapshot)
    maybePollSnapshot(true)

    Client.historyPanel = panel
    return panel
end

local function togglePanel()
    if not isStaff() then
        return
    end

    if Client.panel and Client.panel:getIsVisible() then
        Client.panel:close()
        return
    end

    ensurePanel()
end

function RZ_ServerPulse.Client.OpenPanel()
    if not isStaff() then
        return nil
    end
    return ensurePanel()
end

function RZ_ServerPulse.Client.OpenHistoryPanel()
    if not isStaff() then
        return nil
    end
    return ensureHistoryPanel()
end

function RZ_ServerPulse.Client.ClosePanel()
    if Client.panel then
        Client.panel:close()
    end
end

function RZ_ServerPulse.Client.CloseHistoryPanel()
    if Client.historyPanel then
        Client.historyPanel:close()
    end
end

function RZ_ServerPulse.Client.TogglePanel()
    togglePanel()
end

Events.OnServerCommand.Add(function(moduleName, commandName, args)
    if moduleName ~= Net.Module or commandName ~= Net.Cmd.Snapshot then
        return
    end
    Client.latestSnapshot = args or {}
    if Client.panel then
        Client.panel:setSnapshot(Client.latestSnapshot)
    end
    if Client.historyPanel then
        Client.historyPanel:setSnapshot(Client.latestSnapshot)
    end
end)
