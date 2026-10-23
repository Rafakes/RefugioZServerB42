require "REFZ07_EVE/Shared"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISLabel"

local M = REFZ07_EVE
local UI = ISPanel:derive("REFZ07_EVE_UI")
local state = {
    nextDay = 1, campaign = 1, remaining = 0, campaignLength = 7, adminBypass = false, completed = false,
    preferences = { loginNotice = true, eventNotice = true, escBadge = true },
    mutedEvents = {},
}
local receivedAt = 0 -- os.time() when `state` was last refreshed from the server.
local hasSyncedOnce = false

-- Last notice sent by the server, echoed inside the panel. The Say bubble on
-- its own sits behind the open window, so a refused or failed claim looks
-- exactly like nothing happening at all.
local notice = { message = nil, ok = true, at = 0 }
local NOTICE_VISIBLE_SECONDS = 12

local function send(command, args)
    local player = getPlayer()
    if not player then return end
    if isClient() then
        sendClientCommand(player, M.MOD_ID, command, args or {})
    else
        -- Exercise the same server command handler in singleplayer.
        triggerEvent("OnClientCommand", M.MOD_ID, command, player, args or {})
    end
end

-- Ticks the last known cooldown down locally between server polls, so the
-- panel doesn't need to be reopened to see the timer move.
local function campaignFinished()
    return state.completed == true
end

local function effectiveRemaining()
    if campaignFinished() then return 0 end
    if state.adminBypass then return 0 end
    local elapsed = os.time() - (receivedAt or os.time())
    return math.max(0, (state.remaining or 0) - elapsed)
end

local function fmtRemaining(seconds)
    seconds = math.max(0, tonumber(seconds) or 0)
    if seconds <= 0 then return "DISPONIVEL AGORA" end
    return "DISPONIVEL EM " .. M.formatDuration(seconds)
end

local function setTooltip(control, text)
    if control.setTooltip then control:setTooltip(text) else control.tooltip = text end
end

-- ===================== font metrics =====================

-- Project Zomboid scales every font with the UI-scale option, so a layout built
-- on hardcoded pixel offsets starts overlapping (and text starts spilling out of
-- its box) as soon as the player leaves the smallest scale. Every offset in this
-- file is derived from the measured font metrics instead.
local function fontH(font)
    return getTextManager():getFontHeight(font)
end

local function textW(font, text)
    return getTextManager():MeasureStringX(font, tostring(text or ""))
end

-- ===================== calendar date helpers =====================

local MONTH_NAMES = { "JANEIRO", "FEVEREIRO", "MARCO", "ABRIL", "MAIO", "JUNHO", "JULHO", "AGOSTO", "SETEMBRO", "OUTUBRO", "NOVEMBRO", "DEZEMBRO" }
local WEEKDAY_LABELS = { "DOM", "SEG", "TER", "QUA", "QUI", "SEX", "SAB" }

local function safeTime(spec)
    local ok, t = pcall(os.time, spec)
    if ok then return t end
    return nil
end

local function daysInMonth(year, month)
    local nextMonth, nextYear = month % 12 + 1, (month == 12 and year + 1 or year)
    local t = safeTime({ year = nextYear, month = nextMonth, day = 1, hour = 12 })
    if not t then return 30 end
    local ok, d = pcall(os.date, "%d", t - 86400)
    return (ok and tonumber(d)) or 30
end

local function weekdayOfFirst(year, month)
    local t = safeTime({ year = year, month = month, day = 1, hour = 12 })
    if not t then return 1 end
    local ok, w = pcall(os.date, "%w", t)
    return (ok and tonumber(w) or 0) + 1 -- 1=Sunday..7=Saturday
end

local function todayParts()
    local ok, t = pcall(os.date, "*t")
    if ok and t then return t end
    return { year = 2026, month = 1, day = 1 }
end

-- An event covers startsAt..endsAt; endsAt is optional and defaults to a
-- single-day event. Guarded against a bad config describing a huge span.
local MAX_EVENT_DAYS = 90

local function eventDays(event)
    local startEpoch = M.parseIso8601(event.startsAt)
    if not startEpoch then return {} end
    local endEpoch = M.parseIso8601(event.endsAt) or startEpoch
    if endEpoch < startEpoch then endEpoch = startEpoch end
    local okStart, s = pcall(os.date, "*t", startEpoch)
    local okEnd, e = pcall(os.date, "*t", endEpoch)
    if not okStart or not okEnd then return {} end
    -- Step from midday to midday: a daylight-saving shift can make a calendar
    -- day 23 or 25 hours long, which would skip or repeat a day at midnight.
    local cursor = safeTime({ year = s.year, month = s.month, day = s.day, hour = 12 })
    local last = safeTime({ year = e.year, month = e.month, day = e.day, hour = 12 })
    if not cursor or not last then return {} end
    local days = {}
    while cursor <= last and #days < MAX_EVENT_DAYS do
        local ok, dt = pcall(os.date, "*t", cursor)
        if not ok then break end
        days[#days + 1] = { year = dt.year, month = dt.month, day = dt.day }
        cursor = cursor + 86400
    end
    return days
end

-- Epoch the event stops being "current"; falls back to its start.
local function eventEndEpoch(event)
    return M.parseIso8601(event.endsAt) or M.parseIso8601(event.startsAt)
end

local function eventsForMonth(events, year, month)
    local map = {}
    for _, event in ipairs(events or {}) do
        for _, d in ipairs(eventDays(event)) do
            if d.year == year and d.month == month then
                map[d.day] = map[d.day] or {}
                table.insert(map[d.day], event)
            end
        end
    end
    return map
end

local function eventsOnDate(events, key)
    local y, mo, d = tostring(key or ""):match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
    if not y then return {} end
    y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
    local list = {}
    for _, event in ipairs(events or {}) do
        for _, span in ipairs(eventDays(event)) do
            if span.year == y and span.month == mo and span.day == d then
                list[#list + 1] = event
                break
            end
        end
    end
    return list
end

local function formatDateLabel(key)
    local y, mo, d = tostring(key or ""):match("^(%d%d%d%d)-(%d%d)-(%d%d)$")
    if not y then return tostring(key or "") end
    return d .. "/" .. mo .. "/" .. y
end

-- ===================== text helpers =====================

-- Shortens text with a trailing "..." until it fits width, for single-line
-- fields where reserving space for a second wrapped line isn't practical.
local function truncateToFit(text, width, font)
    text = tostring(text or "")
    if textW(font, text) <= width then return text end
    local truncated = text
    while #truncated > 1 and textW(font, truncated .. "...") > width do
        truncated = truncated:sub(1, #truncated - 1)
    end
    return truncated .. "..."
end

-- Wraps on word boundaries, then clips every produced line to the box: a single
-- word wider than the box ("Sobrevivencia" on a narrow card) has no boundary to
-- wrap at and would otherwise bleed over the card border.
local function wrapIntoLines(text, width, font, maxLines)
    local words, line, lines = {}, "", {}
    maxLines = math.max(1, maxLines or 1)
    for word in tostring(text or ""):gmatch("%S+") do table.insert(words, word) end
    for _, word in ipairs(words) do
        local candidate = line == "" and word or (line .. " " .. word)
        if textW(font, candidate) > width and line ~= "" then
            table.insert(lines, line); line = word
            if #lines >= maxLines then break end
        else
            line = candidate
        end
    end
    if #lines < maxLines and line ~= "" then table.insert(lines, line) end
    -- Last visible line got cut short: mark it so callers know text is missing.
    if #lines == maxLines and line ~= lines[maxLines] and line ~= "" then
        lines[maxLines] = lines[maxLines] .. "..."
    end
    for index = 1, #lines do lines[index] = truncateToFit(lines[index], width, font) end
    return lines
end

local function wrappedHeight(lines, font)
    return #lines * (fontH(font) + 3)
end

local function drawWrapped(panel, text, x, y, width, font, r, g, b, maxLines)
    local lines = wrapIntoLines(text, width, font, maxLines)
    local lineHeight = fontH(font) + 3
    for index, value in ipairs(lines) do panel:drawText(value, x, y + (index - 1) * lineHeight, r, g, b, 1, font) end
    return #lines * lineHeight
end

local function drawWrappedCentre(panel, text, cx, y, width, font, r, g, b, maxLines)
    local lines = wrapIntoLines(text, width, font, maxLines)
    local lineHeight = fontH(font) + 3
    for index, value in ipairs(lines) do panel:drawTextCentre(value, cx, y + (index - 1) * lineHeight, r, g, b, 1, font) end
    return #lines * lineHeight
end

-- "WaterBottleFull" -> "Water Bottle Full": lets item type names wrap/fit
-- on word boundaries instead of overflowing as one unbreakable token.
local function humanizeItemName(itemType)
    local name = tostring(itemType or ""):gsub("^Base%.", ""):gsub("_", " ")
    return (name:gsub("(%l)(%u)", "%1 %2"))
end

-- ===================== panel =====================

function UI:new(x, y, width, height)
    local o = ISPanel.new(self, x, y, width, height)
    setmetatable(o, self)
    self.__index = self
    o.activeTab = "daily"
    o.selectedDay = 1
    local today = todayParts()
    o.calYear, o.calMonth = today.year, today.month
    o.selectedDate = nil
    o.updatesScroll = 0
    o.backgroundColor = { r = 0.04, g = 0.04, b = 0.04, a = 0.96 }
    o.borderColor = { r = 0.72, g = 0.08, b = 0.08, a = 1 }
    o.moveWithMouse = true
    return o
end

-- Single source of truth for the window's vertical rhythm. Everything that
-- draws or hit-tests reads these numbers, so two text rows can never drift
-- into each other when the font height changes.
function UI:metrics()
    local small, medium, large = fontH(UIFont.Small), fontH(UIFont.Medium), fontH(UIFont.Large)
    local m = {
        small = small,
        medium = medium,
        large = large,
        lineSmall = small + 3,
        pad = 18,
    }
    m.scale = math.max(1, small / 12)
    m.buttonH = medium + 14
    m.headerH = large + 20
    m.tabY = m.headerH + 8
    m.tabH = small + 18
    m.contentY = m.tabY + m.tabH + 18
    m.icon = math.floor(34 * m.scale)
    m.iconBig = math.floor(72 * m.scale)
    -- Right-hand column (reward details / event agenda), shared by both tabs.
    m.detailW = math.max(240, math.floor(self.width * 0.30))
    m.detailX = self.width - m.detailW - m.pad
    m.panelY = m.contentY - 8
    m.panelH = self.height - m.panelY - m.pad
    m.claimH = m.buttonH
    m.claimY = self.height - m.pad - 12 - m.claimH
    return m
end

-- Card grid geometry, shared by renderDaily and the mouse hit-test.
function UI:dailyCardLayout(m)
    local count = math.max(1, #(M.DailyRewards or {}))
    local gap = 7
    local areaW = m.detailX - m.pad - 14
    local cardW = math.max(48, math.floor((areaW - gap * (count - 1)) / count))
    local cardH = 8 + m.small + 6 + m.icon + 8 + m.small + 4 + 2 * m.lineSmall + 6 + m.small + 8
    local cardY = m.contentY + m.medium + 6 + m.small + 16
    return cardW, cardH, cardY, gap, count
end

function UI:createChildren()
    self.tabOrder = { "daily", "calendar", "updates", "settings" }
    local titles = { daily = "[+]  RESGATES", calendar = "[O]  CALENDARIO", updates = "[!]  ATUALIZACOES", settings = "[#]  CONFIG" }
    self.tabButtons = {}
    for _, id in ipairs(self.tabOrder) do
        local button = ISButton:new(0, 0, 10, 10, titles[id], self, function(target)
            target.activeTab = id
            target:refresh()
        end)
        button:initialise(); button:instantiate(); button.font = UIFont.Small
        self:addChild(button); self.tabButtons[id] = button
    end
    self.closeButton = ISButton:new(0, 0, 10, 10, "X", self, function(target) target:setVisible(false) end)
    self.closeButton:initialise(); self.closeButton:instantiate(); self:addChild(self.closeButton)
    self.claimButton = ISButton:new(0, 0, 10, 10, "RESGATAR RECOMPENSA", self, function()
        if self.selectedDay == state.nextDay and (effectiveRemaining() <= 0 or state.adminBypass) then
            print("[REFZ07_EVE] client requested daily claim")
            self.claimButton.title = "ENVIANDO..."
            self.claimButton.enable = false
            send(M.Commands.ClaimDaily)
        end
    end)
    self.claimButton:initialise(); self.claimButton:instantiate(); self.claimButton.font = UIFont.Small; self:addChild(self.claimButton)

    -- Calendar month navigation.
    self.calPrevButton = ISButton:new(0, 0, 10, 10, "<", self, function(target) target:shiftMonth(-1) end)
    self.calPrevButton:initialise(); self.calPrevButton:instantiate(); self:addChild(self.calPrevButton)
    self.calNextButton = ISButton:new(0, 0, 10, 10, ">", self, function(target) target:shiftMonth(1) end)
    self.calNextButton:initialise(); self.calNextButton:instantiate(); self:addChild(self.calNextButton)
    self.calTodayButton = ISButton:new(0, 0, 10, 10, "HOJE", self, function(target) target:goToToday() end)
    self.calTodayButton:initialise(); self.calTodayButton:instantiate(); self.calTodayButton.font = UIFont.Small; self:addChild(self.calTodayButton)

    -- Updates pagination (mouse wheel also works, see onMouseWheel).
    self.updatesUpButton = ISButton:new(0, 0, 10, 10, "^", self, function(target)
        target.updatesScroll = math.max(0, (target.updatesScroll or 0) - 1); target:refresh()
    end)
    self.updatesUpButton:initialise(); self.updatesUpButton:instantiate(); self:addChild(self.updatesUpButton)
    self.updatesDownButton = ISButton:new(0, 0, 10, 10, "v", self, function(target)
        target.updatesScroll = (target.updatesScroll or 0) + 1; target:refresh()
    end)
    self.updatesDownButton:initialise(); self.updatesDownButton:instantiate(); self:addChild(self.updatesDownButton)

    -- Admin-only: reload REFZ07_EVE.ini without restarting the server.
    self.reloadButton = ISButton:new(0, 0, 10, 10, "RECARREGAR REFZ07_EVE.INI", self, function()
        send(M.Commands.ReloadConfig)
    end)
    self.reloadButton:initialise(); self.reloadButton:instantiate(); self.reloadButton.font = UIFont.Small
    self.reloadButton:setVisible(false); self:addChild(self.reloadButton)

    -- Admin-only: resets the caller's own claim progress back to day 1 for testing.
    self.resetButton = ISButton:new(0, 0, 10, 10, "RESETAR MEUS RESGATES", self, function()
        send(M.Commands.ResetRewards)
    end)
    self.resetButton:initialise(); self.resetButton:instantiate(); self.resetButton.font = UIFont.Small
    self.resetButton:setVisible(false); self:addChild(self.resetButton)

    -- Admin-only: grants every day's reward at once, ignoring cooldown/order, for testing.
    self.claimAllButton = ISButton:new(0, 0, 10, 10, "RESGATAR TUDO (TESTE)", self, function()
        send(M.Commands.ClaimAllRewards)
    end)
    self.claimAllButton:initialise(); self.claimAllButton:instantiate(); self.claimAllButton.font = UIFont.Small
    self.claimAllButton:setVisible(false); self:addChild(self.claimAllButton)

    self:applyLayout()
    self:refresh()
end

-- Positions every child widget from the current font metrics. Cheap enough to
-- run on each refresh, which keeps the window correct even if the player
-- changes the UI scale while it is open.
function UI:applyLayout()
    local m = self:metrics()
    if self.closeButton then
        local size = m.headerH - 14
        self.closeButton:setX(self.width - size - 8)
        self.closeButton:setY(7)
        self.closeButton:setWidth(size)
        self.closeButton:setHeight(size)
    end

    if self.tabButtons then
        local gap, widths, total = 8, {}, 0
        for index, id in ipairs(self.tabOrder or {}) do
            widths[index] = textW(UIFont.Small, self.tabButtons[id].title) + 30
            total = total + widths[index]
        end
        local available = self.width - m.pad * 2 - gap * math.max(0, #widths - 1)
        if total > available and #widths > 0 then
            -- Long labels at a large UI scale: share the row evenly instead of
            -- letting the last tab run off the window edge.
            local uniform = math.floor(available / #widths)
            for index = 1, #widths do widths[index] = uniform end
        end
        local x = m.pad
        for index, id in ipairs(self.tabOrder or {}) do
            local button = self.tabButtons[id]
            button:setX(x); button:setY(m.tabY)
            button:setWidth(widths[index]); button:setHeight(m.tabH)
            x = x + widths[index] + gap
        end
    end

    if self.claimButton then
        self.claimButton:setX(m.detailX + 14)
        self.claimButton:setY(m.claimY)
        self.claimButton:setWidth(m.detailW - 28)
        self.claimButton:setHeight(m.claimH)
    end

    if self.calPrevButton then
        local navY, navH = m.contentY - 4, m.buttonH
        local monthW = math.max(textW(UIFont.Medium, "SETEMBRO 8888") + 24, 150)
        self.calMonthX, self.calMonthW, self.calNavY = m.pad + navH + 8, monthW, navY
        self.calPrevButton:setX(m.pad); self.calPrevButton:setY(navY)
        self.calPrevButton:setWidth(navH); self.calPrevButton:setHeight(navH)
        self.calNextButton:setX(self.calMonthX + monthW + 8); self.calNextButton:setY(navY)
        self.calNextButton:setWidth(navH); self.calNextButton:setHeight(navH)
        self.calTodayButton:setX(self.calNextButton:getRight() + 12); self.calTodayButton:setY(navY)
        self.calTodayButton:setWidth(textW(UIFont.Small, "HOJE") + 30); self.calTodayButton:setHeight(navH)
    end

    if self.updatesUpButton then
        local size = m.buttonH
        self.updatesDownButton:setX(self.width - m.pad - size); self.updatesDownButton:setY(m.contentY - 4)
        self.updatesDownButton:setWidth(size); self.updatesDownButton:setHeight(size)
        self.updatesUpButton:setX(self.width - m.pad - size * 2 - 6); self.updatesUpButton:setY(m.contentY - 4)
        self.updatesUpButton:setWidth(size); self.updatesUpButton:setHeight(size)
    end

    if self.reloadButton then
        local adminButtons = { self.reloadButton, self.resetButton, self.claimAllButton }
        for _, button in ipairs(adminButtons) do
            button:setWidth(textW(UIFont.Small, button.title) + 30)
            button:setHeight(m.buttonH)
        end
    end
end

function UI:shiftMonth(delta)
    self.calMonth = self.calMonth + delta
    if self.calMonth < 1 then self.calMonth = 12; self.calYear = self.calYear - 1
    elseif self.calMonth > 12 then self.calMonth = 1; self.calYear = self.calYear + 1 end
    self:refresh()
end

function UI:goToToday()
    local today = todayParts()
    self.calYear, self.calMonth = today.year, today.month
    self.selectedDate = string.format("%04d-%02d-%02d", today.year, today.month, today.day)
    self:refresh()
end

function UI:refreshClaimButton()
    if not self.claimButton then return end
    self.claimButton:setVisible(self.activeTab == "daily")
    local remaining = effectiveRemaining()
    local isCurrent = self.selectedDay == state.nextDay and not campaignFinished()
    local available = isCurrent and (remaining <= 0 or state.adminBypass)
    self.claimButton.enable = available
    if campaignFinished() then
        self.claimButton.title = "CICLO CONCLUIDO"
        self.claimButton.backgroundColor = { r = 0.10, g = 0.10, b = 0.10, a = 1 }
        self.claimButton.borderColor = { r = 0.40, g = 0.40, b = 0.40, a = 1 }
        setTooltip(self.claimButton, "Todas as recompensas do ciclo ja foram resgatadas.")
    elseif available then
        self.claimButton.title = "RESGATAR RECOMPENSA"
        self.claimButton.backgroundColor = { r = 0.06, g = 0.28, b = 0.10, a = 1 }
        self.claimButton.borderColor = { r = 0.18, g = 0.82, b = 0.28, a = 1 }
        setTooltip(self.claimButton, state.adminBypass and "Bypass de administrador ativo para testes." or "Resgate a recompensa diaria agora.")
    elseif not isCurrent then
        self.claimButton.title = self.selectedDay < state.nextDay and "RECOMPENSA RECEBIDA" or "RECOMPENSA BLOQUEADA"
        self.claimButton.backgroundColor = { r = 0.10, g = 0.10, b = 0.10, a = 1 }
        self.claimButton.borderColor = { r = 0.48, g = 0.12, b = 0.12, a = 1 }
        setTooltip(self.claimButton, self.selectedDay < state.nextDay and "Esta recompensa ja foi recebida." or "Resgate o anterior e volte amanha!")
    else
        self.claimButton.title = "LIBERA EM " .. M.formatDuration(remaining)
        self.claimButton.backgroundColor = { r = 0.10, g = 0.10, b = 0.10, a = 1 }
        self.claimButton.borderColor = { r = 0.48, g = 0.12, b = 0.12, a = 1 }
        setTooltip(self.claimButton, "Resgate o anterior e volte amanha!")
    end
    -- A long title at a large UI scale would render past the button border.
    self.claimButton.title = truncateToFit(self.claimButton.title, math.max(40, self.claimButton.width - 16), UIFont.Small)
end

-- Draws the last server notice as a banner, and reports the height it used so
-- the caller can keep laying out below it.
function UI:drawNotice(m, x, y, width)
    if not notice.message or notice.message == "" then return 0 end
    if os.time() - (notice.at or 0) > NOTICE_VISIBLE_SECONDS then return 0 end
    local r, g, b = 0.35, 0.85, 0.40
    if not notice.ok then r, g, b = 0.95, 0.32, 0.28 end
    local lines = wrapIntoLines(notice.message, width - 20, UIFont.Small, 3)
    local height = wrappedHeight(lines, UIFont.Small) + 14
    self:drawRect(x, y, width, height, 0.85, 0.07, 0.07, 0.07)
    self:drawRectBorder(x, y, width, height, 1, r * 0.85, g * 0.85, b * 0.85)
    for index, value in ipairs(lines) do
        self:drawText(value, x + 10, y + 7 + (index - 1) * m.lineSmall, r, g, b, 1, UIFont.Small)
    end
    return height + 10
end

function UI:refresh()
    self:applyLayout()
    for id, button in pairs(self.tabButtons or {}) do
        local selected = id == self.activeTab
        button.backgroundColor = selected and { r = 0.35, g = 0.04, b = 0.04, a = 1 } or { r = 0.10, g = 0.10, b = 0.10, a = 1 }
        button.borderColor = selected and { r = 0.90, g = 0.12, b = 0.12, a = 1 } or { r = 0.35, g = 0.35, b = 0.35, a = 1 }
    end
    self:refreshClaimButton()

    local onCalendar = self.activeTab == "calendar"
    if self.calPrevButton then
        self.calPrevButton:setVisible(onCalendar)
        self.calNextButton:setVisible(onCalendar)
        self.calTodayButton:setVisible(onCalendar)
    end

    local onUpdates = self.activeTab == "updates"
    if self.updatesUpButton then
        local total, visible = #(M.Updates or {}), self:updatesVisibleCount()
        local maxScroll = math.max(0, total - visible)
        self.updatesScroll = math.max(0, math.min(maxScroll, self.updatesScroll or 0))
        self.updatesUpButton:setVisible(onUpdates)
        self.updatesDownButton:setVisible(onUpdates)
        self.updatesUpButton.enable = self.updatesScroll > 0
        self.updatesDownButton.enable = self.updatesScroll < maxScroll
    end

    local onAdminSettings = self.activeTab == "settings" and state.adminBypass == true
    if self.reloadButton then self.reloadButton:setVisible(onAdminSettings) end
    if self.resetButton then self.resetButton:setVisible(onAdminSettings) end
    if self.claimAllButton then self.claimAllButton:setVisible(onAdminSettings) end
end

function UI:prerender()
    ISPanel.prerender(self)
    local m = self:metrics()
    self:drawRect(0, 0, self.width, m.headerH, 1, 0.09, 0.09, 0.09)
    self:drawText("REFUGIO Z  |  EVENTOS", m.pad, math.floor((m.headerH - m.large) / 2), 0.95, 0.95, 0.95, 1, UIFont.Large)
    self:drawRectBorder(0, 0, self.width, self.height, 1, 0.72, 0.08, 0.08)
    if self.activeTab == "daily" then self:renderDaily(m)
    elseif self.activeTab == "calendar" then self:renderCalendar(m)
    elseif self.activeTab == "settings" then self:renderSettings(m)
    else self:renderUpdates(m) end
end

function UI:renderDaily(m)
    m = m or self:metrics()
    self:refreshClaimButton()
    local remaining = effectiveRemaining()
    local y = m.contentY
    self:drawText("RESGATES DIARIOS - CICLO " .. tostring(state.campaign or 1), m.pad, y, 0.95, 0.95, 0.95, 1, UIFont.Medium)
    y = y + m.medium + 6
    local canClaim = (remaining <= 0 or state.adminBypass) and not campaignFinished()
    local availabilityText
    if campaignFinished() then
        availabilityText = "CICLO CONCLUIDO - TODAS AS RECOMPENSAS FORAM RESGATADAS"
    elseif state.adminBypass then
        availabilityText = "ADMIN: BYPASS DE TESTE ATIVO"
    else
        availabilityText = fmtRemaining(remaining)
    end
    self:drawText(availabilityText, m.pad, y, canClaim and 0.25 or 0.80, canClaim and 0.88 or 0.80, canClaim and 0.35 or 0.80, 1, UIFont.Small)

    local cardW, cardH, cardY, gap = self:dailyCardLayout(m)
    self.dailyHitRegions = {}
    for i, reward in ipairs(M.DailyRewards) do
        local x = m.pad + (i - 1) * (cardW + gap)
        local completed = i < state.nextDay
        local current = i == state.nextDay and not campaignFinished()
        local available = current and (remaining <= 0 or state.adminBypass)
        local selected = i == self.selectedDay
        self:drawRect(x, cardY, cardW, cardH, selected and 0.32 or (available and 0.26 or 0.12), selected and (available and 0.10 or 0.18) or (available and 0.25 or 0.04), selected and 0.04 or (available and 0.06 or 0.04), selected and 0.04 or (available and 0.06 or 0.04))
        self:drawRectBorder(x, cardY, cardW, cardH, 1, selected and (available and 0.25 or 0.98) or (available and 0.22 or 0.35), selected and (available and 0.95 or 0.16) or (available and 0.82 or 0.35), selected and (available and 0.34 or 0.16) or (available and 0.28 or 0.35))

        local cx, inner = x + cardW / 2, cardW - 10
        local cy = cardY + 8
        self:drawTextCentre(truncateToFit("DIA " .. i, inner, UIFont.Small), cx, cy, 0.95, 0.95, 0.95, 1, UIFont.Small)
        cy = cy + m.small + 6
        local icon = self:getRewardIcon(reward)
        if icon then self:drawTextureScaled(icon, x + (cardW - m.icon) / 2, cy, m.icon, m.icon, 1, 1, 1, 1) end
        cy = cy + m.icon + 8
        local kind = reward.kind == "vehicle" and "[CARRO]" or (reward.kind == "bundle" and "[KIT]" or (reward.kind == "voucher" and "[VOUCHER]" or "[ITEM]"))
        self:drawTextCentre(truncateToFit(kind, inner, UIFont.Small), cx, cy, 0.85, 0.20, 0.20, 1, UIFont.Small)
        cy = cy + m.small + 4
        drawWrappedCentre(self, reward.label, cx, cy, inner, UIFont.Small, 0.85, 0.85, 0.85, 2)
        local cardStatus = completed and "RECEBIDO" or (available and "DISPONIVEL" or "BLOQUEADO")
        self:drawTextCentre(truncateToFit(cardStatus, inner, UIFont.Small), cx, cardY + cardH - 8 - m.small, (completed or available) and 0.30 or 0.90, (completed or available) and 0.85 or 0.25, (completed or available) and 0.30 or 0.25, 1, UIFont.Small)
        self.dailyHitRegions[#self.dailyHitRegions + 1] = { x = x, y = cardY, w = cardW, h = cardH, day = i }
    end

    self:drawNotice(m, m.pad, cardY + cardH + 16, m.detailX - m.pad - 14)

    local reward = M.getReward(self.selectedDay) or M.getReward(state.nextDay)
    if not reward then return end
    local completed = self.selectedDay < state.nextDay
    local current = self.selectedDay == state.nextDay and not campaignFinished()
    local available = current and (remaining <= 0 or state.adminBypass)
    local status = completed and "RECEBIDO" or (available and "DISPONIVEL" or "BLOQUEADO")
    local kind = reward.kind == "vehicle" and "VEICULO" or (reward.kind == "bundle" and "KIT DE ITENS" or (reward.kind == "voucher" and "VOUCHER" or "ITEM"))

    local detailX, detailW = m.detailX, m.detailW
    local centreX = detailX + detailW / 2
    self:drawRect(detailX, m.panelY, detailW, m.panelH, 0.94, 0.055, 0.055, 0.055)
    self:drawRectBorder(detailX, m.panelY, detailW, m.panelH, 1, 0.82, 0.10, 0.10)

    local dy = m.panelY + 12
    self:drawTextCentre(truncateToFit("DETALHES DA RECOMPENSA", detailW - 24, UIFont.Small), centreX, dy, 0.95, 0.95, 0.95, 1, UIFont.Small)
    dy = dy + m.small + 12

    local previewX, previewW = detailX + 14, detailW - 28
    local labelLines = wrapIntoLines(reward.label or "Recompensa", previewW - 20, UIFont.Small, 2)
    local labelH = wrappedHeight(labelLines, UIFont.Small)
    local previewH = 12 + m.medium + 8 + m.iconBig + 10 + m.small + 4 + labelH + 4 + m.small + 12
    self:drawRect(previewX, dy, previewW, previewH, 1, 0.10, 0.02, 0.02)
    self:drawRectBorder(previewX, dy, previewW, previewH, 1, 0.90, 0.12, 0.12)

    local py = dy + 12
    self:drawTextCentre("DIA " .. tostring(self.selectedDay), centreX, py, 0.95, 0.95, 0.95, 1, UIFont.Medium)
    py = py + m.medium + 8
    local detailIcon = self:getRewardIcon(reward)
    if detailIcon then self:drawTextureScaled(detailIcon, detailX + (detailW - m.iconBig) / 2, py, m.iconBig, m.iconBig, 1, 1, 1, 1) end
    py = py + m.iconBig + 10
    self:drawTextCentre("[" .. kind .. "]", centreX, py, 0.90, 0.20, 0.20, 1, UIFont.Small)
    py = py + m.small + 4
    for index, line in ipairs(labelLines) do
        self:drawTextCentre(line, centreX, py + (index - 1) * m.lineSmall, 0.95, 0.95, 0.95, 1, UIFont.Small)
    end
    py = py + labelH + 4
    self:drawTextCentre(status, centreX, py, (completed or available) and 0.30 or 0.95, (completed or available) and 0.85 or 0.25, (completed or available) and 0.30 or 0.25, 1, UIFont.Small)

    -- Everything under the preview shares whatever vertical space is left above
    -- the claim button, so the description can never run underneath it.
    local textY = dy + previewH + 14
    local bottom = m.claimY - 12
    local description = reward.description or (reward.kind == "vehicle" and "O veiculo sera criado proximo ao seu personagem." or "Recompensa entregue diretamente no seu inventario.")
    local descLines = math.max(1, math.min(4, math.floor((bottom - textY) / m.lineSmall)))
    textY = textY + drawWrapped(self, description, detailX + 14, textY, detailW - 28, UIFont.Small, 0.86, 0.86, 0.86, descLines) + 10

    if reward.kind == "bundle" and type(reward.items) == "table" and textY + m.small + 8 + m.lineSmall <= bottom then
        self:drawText("CONTEUDO DO KIT", detailX + 14, textY, 0.95, 0.20, 0.20, 1, UIFont.Small)
        textY = textY + m.small + 8
        for _, entry in ipairs(reward.items) do
            if textY + m.lineSmall > bottom then
                self:drawText("...", detailX + 14, textY, 0.84, 0.84, 0.84, 1, UIFont.Small)
                break
            end
            local line = truncateToFit("- " .. tostring(entry.amount or 1) .. "x " .. humanizeItemName(entry.item), detailW - 28, UIFont.Small)
            self:drawText(line, detailX + 14, textY, 0.84, 0.84, 0.84, 1, UIFont.Small)
            textY = textY + m.lineSmall
        end
    end
end

-- Resolves the texture for one item type, or nil when the item's mod isn't
-- installed (a voucher without Server Shop, say).
local function itemTexture(itemType)
    if type(itemType) ~= "string" or itemType == "" then return nil end
    -- Ask the item's own script for its icon instead of guessing a texture
    -- name from the item type: the two only match by coincidence (e.g.
    -- NailsBox's Icon happens to be "NailsBox", but TinnedBeans' Icon is
    -- "Beans" and ShotgunShellsBox's is "ShotgunAmmoBox").
    local ok, scriptItem = pcall(function() return getScriptManager():FindItem(itemType) end)
    if ok and scriptItem then
        local okTex, tex = pcall(function() return scriptItem:getNormalTexture() end)
        if okTex and tex then return tex end
    end
    return getTexture("Item_" .. tostring(itemType):gsub("^Base%.", ""))
end

function UI:getRewardIcon(reward)
    if reward.icon then
        local icon = getTexture("media/ui/REFZ07_EVE/Rewards/" .. tostring(reward.icon))
        if icon then return icon end
    end
    local direct = itemTexture(reward.item)
    if direct then return direct end
    -- A bundle with no custom icon: show the first of its items rather than
    -- leaving the card blank.
    for _, entry in ipairs(reward.items or {}) do
        local tex = itemTexture(entry.item)
        if tex then return tex end
    end
    return nil
end

-- ===================== calendar tab =====================

function UI:calendarLayout(m)
    m = m or self:metrics()
    local gridX = m.pad
    local navY = m.contentY - 4
    -- Weekday header sits between the month nav row and the first cell row.
    local gridY = navY + m.buttonH + 14 + m.small + 6
    local gridW = m.detailX - m.pad - 14
    return m, gridX, gridY, gridW, m.detailX, m.detailW
end

function UI:renderCalendar(m)
    local gridX, gridY, gridW, agendaX, detailW
    m, gridX, gridY, gridW, agendaX, detailW = self:calendarLayout(m)
    self:drawTextCentre(MONTH_NAMES[self.calMonth] .. " " .. tostring(self.calYear),
        (self.calMonthX or m.pad) + (self.calMonthW or 150) / 2,
        (self.calNavY or m.contentY) + math.floor((m.buttonH - m.medium) / 2),
        0.95, 0.95, 0.95, 1, UIFont.Medium)

    local cols, rows, cellGap = 7, 6, 4
    local cellW = math.floor((gridW - cellGap * (cols - 1)) / cols)
    local availH = self.height - gridY - m.pad
    local cellH = math.max(m.small + 16, math.floor((availH - cellGap * (rows - 1)) / rows))

    for i, label in ipairs(WEEKDAY_LABELS) do
        local x = gridX + (i - 1) * (cellW + cellGap)
        self:drawTextCentre(label, x + cellW / 2, gridY - m.small - 6, 0.6, 0.6, 0.6, 1, UIFont.Small)
    end

    local firstWeekday = weekdayOfFirst(self.calYear, self.calMonth)
    local totalDays = daysInMonth(self.calYear, self.calMonth)
    local eventsByDay = eventsForMonth(M.Events, self.calYear, self.calMonth)
    local today = todayParts()
    local todayKey = string.format("%04d-%02d-%02d", today.year, today.month, today.day)
    local now = os.time()
    local dotSize = math.max(6, math.floor(5 * m.scale))

    self.calendarHitRegions = {}
    for day = 1, totalDays do
        local slot = firstWeekday - 1 + (day - 1)
        local row, col = math.floor(slot / cols), slot % cols
        local x = gridX + col * (cellW + cellGap)
        local y = gridY + row * (cellH + cellGap)
        local key = string.format("%04d-%02d-%02d", self.calYear, self.calMonth, day)
        local dayEvents = eventsByDay[day]
        local isToday = key == todayKey
        local isSelected = key == self.selectedDate
        local bg = isSelected and 0.24 or 0.10
        self:drawRect(x, y, cellW, cellH, 1, bg, bg * 0.5, bg * 0.5)
        self:drawRectBorder(x, y, cellW, cellH, 1, isToday and 0.85 or 0.32, isToday and 0.68 or 0.32, isToday and 0.20 or 0.32)
        if isSelected then self:drawRectBorder(x, y, cellW, cellH, 1, 0.90, 0.14, 0.14) end
        self:drawText(tostring(day), x + 6, y + 4, isToday and 0.95 or 0.80, isToday and 0.80 or 0.80, isToday and 0.30 or 0.80, 1, UIFont.Small)
        if dayEvents then
            local dotX = x + 6
            local maxDots = math.max(1, math.floor((cellW - 12) / (dotSize + 3)))
            for index, event in ipairs(dayEvents) do
                if index > maxDots then break end
                local endEpoch = eventEndEpoch(event)
                local ended = endEpoch and endEpoch < now
                local isNotice = event.kind == "aviso"
                local alpha = ended and 0.35 or 1
                self:drawRect(dotX, y + cellH - dotSize - 6, dotSize, dotSize, alpha, 0.85, isNotice and 0.63 or 0.15, 0.15)
                dotX = dotX + dotSize + 3
            end
            self.calendarHitRegions[#self.calendarHitRegions + 1] = { x = x, y = y, w = cellW, h = cellH, key = key }
        end
    end

    self:renderAgenda(m, agendaX, detailW)
end

function UI:renderAgenda(m, x, w)
    self:drawRect(x, m.panelY, w, m.panelH, 0.94, 0.055, 0.055, 0.055)
    self:drawRectBorder(x, m.panelY, w, m.panelH, 1, 0.82, 0.10, 0.10)
    local innerX, innerW = x + 16, w - 32
    local bottom = m.panelY + m.panelH - 12
    local y = m.panelY + 14

    self.notifyHitRegions = {}
    if not self.selectedDate then
        self:drawTextCentre("SELECIONE UM DIA MARCADO", x + w / 2, y + 40, 0.6, 0.6, 0.6, 1, UIFont.Small)
        self:drawTextCentre("NO CALENDARIO", x + w / 2, y + 40 + m.lineSmall, 0.6, 0.6, 0.6, 1, UIFont.Small)
        return
    end

    local today = todayParts()
    local isToday = self.selectedDate == string.format("%04d-%02d-%02d", today.year, today.month, today.day)
    self:drawText(truncateToFit(formatDateLabel(self.selectedDate) .. (isToday and "  (HOJE)" or ""), innerW, UIFont.Medium), innerX, y, 0.95, 0.95, 0.95, 1, UIFont.Medium)
    y = y + m.medium + 10
    local dayEvents = eventsOnDate(M.Events, self.selectedDate)
    if #dayEvents == 0 then
        self:drawText(isToday and "Nenhum evento hoje!" or "Nenhum evento neste dia.", innerX, y, 0.7, 0.7, 0.7, 1, UIFont.Small)
        return
    end

    local now = os.time()
    for _, event in ipairs(dayEvents) do
        -- Rough height of one entry; stop before drawing anything that would
        -- spill past the panel instead of overprinting the border.
        if y + m.small * 3 + m.lineSmall > bottom then
            self:drawText("...", innerX, y, 0.6, 0.6, 0.6, 1, UIFont.Small)
            break
        end
        local epoch = M.parseIso8601(event.startsAt)
        local endEpoch = eventEndEpoch(event)
        local ended = endEpoch and endEpoch < now
        local running = epoch and endEpoch and epoch <= now and now <= endEpoch
        local kind = event.kind or "aviso"
        self:drawRect(innerX, y, innerW, 3, 1, kind == "aviso" and 0.80 or 0.85, kind == "aviso" and 0.60 or 0.15, 0.15)
        y = y + 11
        local timeText = tostring(event.startsAt or ""):sub(12, 16)
        local timeW = textW(UIFont.Small, timeText)
        self:drawText(truncateToFit(kind == "aviso" and "AVISO" or "EVENTO", innerW - timeW - 8, UIFont.Small), innerX, y, kind == "aviso" and 0.85 or 0.90, kind == "aviso" and 0.65 or 0.20, 0.20, 1, UIFont.Small)
        self:drawText(timeText, innerX + innerW - timeW, y, 0.8, 0.8, 0.8, 1, UIFont.Small)
        y = y + m.small + 6
        y = y + drawWrapped(self, event.title, innerX, y, innerW, UIFont.Small, 0.95, 0.95, 0.95, 2) + 2
        -- Multi-day events repeat on every day they cover, so each of those
        -- days states the full period rather than just the day being viewed.
        local startDay = formatDateLabel(tostring(event.startsAt):sub(1, 10))
        local endDay = event.endsAt and formatDateLabel(tostring(event.endsAt):sub(1, 10)) or nil
        if endDay and endDay ~= startDay then
            local period = "PERIODO: " .. startDay .. " A " .. endDay
            self:drawText(truncateToFit(period, innerW, UIFont.Small), innerX, y, 0.75, 0.75, 0.75, 1, UIFont.Small)
            y = y + m.lineSmall
        end
        if event.location and event.location ~= "" then
            self:drawText(truncateToFit("LOCAL: " .. tostring(event.location), innerW, UIFont.Small), innerX, y, 0.75, 0.75, 0.75, 1, UIFont.Small)
            y = y + m.lineSmall
        end
        local descLines = math.max(1, math.min(3, math.floor((bottom - y) / m.lineSmall) - 1))
        y = y + drawWrapped(self, event.description, innerX, y, innerW, UIFont.Small, 0.82, 0.82, 0.82, descLines) + 4
        if ended then
            self:drawText("ENCERRADO", innerX, y, 0.55, 0.55, 0.55, 1, UIFont.Small)
            y = y + m.small + 6
        elseif running then
            local closing = endEpoch and (" - TERMINA EM " .. M.formatDuration(endEpoch - now)) or ""
            self:drawText(truncateToFit("ACONTECENDO AGORA" .. closing, innerW, UIFont.Small), innerX, y, 0.95, 0.75, 0.20, 1, UIFont.Small)
            y = y + m.small + 6
        elseif epoch then
            self:drawText(truncateToFit("FALTAM " .. M.formatDuration(epoch - now), innerW, UIFont.Small), innerX, y, 0.35, 0.85, 0.40, 1, UIFont.Small)
            y = y + m.small + 6
        end

        if not ended and kind ~= "aviso" and event.id and y + m.small + 8 <= bottom then
            local muted = state.mutedEvents and state.mutedEvents[event.id]
            local boxSize = m.small
            local boxY = y + 1
            self:drawRectBorder(innerX, boxY, boxSize, boxSize, 1, 0.7, 0.7, 0.7)
            if not muted then self:drawRect(innerX + 3, boxY + 3, boxSize - 6, boxSize - 6, 1, 0.30, 0.85, 0.35) end
            local labelX = innerX + boxSize + 8
            self:drawText(truncateToFit("Notificar-me antes do inicio", innerW - boxSize - 8, UIFont.Small), labelX, y, 0.8, 0.8, 0.8, 1, UIFont.Small)
            self.notifyHitRegions[#self.notifyHitRegions + 1] = { x = innerX, y = boxY, w = innerW, h = boxSize + 4, eventId = event.id }
            y = y + boxSize + 10
        end
        y = y + 8
        self:drawRect(innerX, y - 8, innerW, 1, 0.5, 0.3, 0.3, 0.3)
    end
end

-- ===================== updates tab =====================

function UI:updatesRowHeight(m)
    return m.small + 6 + 2 * m.lineSmall + 14
end

function UI:updatesVisibleCount()
    local m = self:metrics()
    local top = m.contentY + m.medium + 14
    local availH = self.height - top - m.pad - m.small - 8
    return math.max(1, math.floor(availH / self:updatesRowHeight(m)))
end

function UI:renderUpdates(m)
    m = m or self:metrics()
    self:drawText("ATUALIZACOES DO SERVIDOR", m.pad, m.contentY, 0.95, 0.95, 0.95, 1, UIFont.Medium)
    local total = #(M.Updates or {})
    local visible = self:updatesVisibleCount()
    local maxScroll = math.max(0, total - visible)
    self.updatesScroll = math.max(0, math.min(maxScroll, self.updatesScroll or 0))
    local rowH = self:updatesRowHeight(m)
    local rowW = self.width - m.pad * 2 - 12
    local y = m.contentY + m.medium + 14
    for index = self.updatesScroll + 1, math.min(total, self.updatesScroll + visible) do
        local update = M.Updates[index]
        local heading = "[" .. update.kind .. "]  " .. update.date .. "  -  " .. update.title
        self:drawText(truncateToFit(heading, rowW, UIFont.Small), m.pad + 6, y, 0.95, 0.18, 0.18, 1, UIFont.Small)
        drawWrapped(self, update.description, m.pad + 6, y + m.small + 6, rowW, UIFont.Small, 0.82, 0.82, 0.82, 2)
        self:drawRect(m.pad + 6, y + rowH - 8, rowW, 1, 0.4, 0.3, 0.3, 0.3)
        y = y + rowH
    end
    if maxScroll > 0 then
        self:drawTextCentre((self.updatesScroll + 1) .. "-" .. math.min(total, self.updatesScroll + visible) .. " DE " .. total,
            self.width / 2, self.height - m.pad - m.small, 0.6, 0.6, 0.6, 1, UIFont.Small)
    end
    if self.updatesUpButton then
        self.updatesUpButton.enable = self.updatesScroll > 0
        self.updatesDownButton.enable = self.updatesScroll < maxScroll
    end
end

-- ===================== settings tab =====================

function UI:renderSettings(m)
    m = m or self:metrics()
    self:drawText("CONFIGURACOES", m.pad, m.contentY, 0.95, 0.95, 0.95, 1, UIFont.Medium)
    self:drawText("Preferencias locais de notificacao", m.pad, m.contentY + m.medium + 6, 0.6, 0.6, 0.6, 1, UIFont.Small)

    local prefs = state.preferences or {}
    local rows = {
        { key = "loginNotice", label = "Aviso de resgate ao entrar", desc = "Mensagem de chat quando ha resgate disponivel no login." },
        { key = "eventNotice", label = "Avisar antes de eventos", desc = "Notificacao " .. math.floor(M.EVENT_NOTICE_SECONDS / 60) .. " min antes do inicio de um evento." },
        { key = "escBadge", label = "Selo no menu ESC", desc = "Marcador em EVENTOS quando ha algo disponivel." },
    }

    self.settingsHitRegions = {}
    local y = m.contentY + m.medium + 6 + m.small + 18
    local rowW = self.width - m.pad * 2
    local boxSize = m.small + 4
    local rowH = 10 + m.small + 6 + m.small + 10
    for _, row in ipairs(rows) do
        local value = prefs[row.key]
        if value == nil then value = true end
        self:drawRect(m.pad, y, rowW, rowH, 0.7, 0.08, 0.08, 0.08)
        self:drawRectBorder(m.pad, y, rowW, rowH, 1, 0.3, 0.3, 0.3)
        local textW1 = rowW - 24 - boxSize - 24
        self:drawText(truncateToFit(row.label, textW1, UIFont.Small), m.pad + 12, y + 10, 0.92, 0.92, 0.92, 1, UIFont.Small)
        self:drawText(truncateToFit(row.desc, textW1, UIFont.Small), m.pad + 12, y + 10 + m.small + 6, 0.6, 0.6, 0.6, 1, UIFont.Small)
        local boxX, boxY = m.pad + rowW - boxSize - 18, y + math.floor((rowH - boxSize) / 2)
        self:drawRectBorder(boxX, boxY, boxSize, boxSize, 1, 0.7, 0.7, 0.7)
        if value then self:drawRect(boxX + 3, boxY + 3, boxSize - 6, boxSize - 6, 1, 0.30, 0.85, 0.35) end
        self.settingsHitRegions[#self.settingsHitRegions + 1] = { x = m.pad, y = y, w = rowW, h = rowH, key = row.key, value = value }
        y = y + rowH + 8
    end

    y = y + 12
    if state.adminBypass then
        local noteLines = wrapIntoLines("Bypass de cooldown ativo para testes. Recarregar aplica o .ini para todos os jogadores conectados.", rowW - 24, UIFont.Small, 2)
        local blockH = 10 + m.small + 8 + wrappedHeight(noteLines, UIFont.Small) + 12 + m.buttonH + 10 + m.buttonH + 12
        self:drawRect(m.pad, y, rowW, blockH, 0.7, 0.08, 0.06, 0.02)
        self:drawRectBorder(m.pad, y, rowW, blockH, 1, 0.85, 0.65, 0.20)
        local ay = y + 10
        self:drawText("ADMINISTRACAO", m.pad + 12, ay, 0.9, 0.75, 0.30, 1, UIFont.Small)
        ay = ay + m.small + 8
        for index, line in ipairs(noteLines) do
            self:drawText(line, m.pad + 12, ay + (index - 1) * m.lineSmall, 0.7, 0.7, 0.7, 1, UIFont.Small)
        end
        ay = ay + wrappedHeight(noteLines, UIFont.Small) + 12
        if self.reloadButton then
            self.reloadButton:setX(m.pad + 12); self.reloadButton:setY(ay); self.reloadButton:setVisible(true)
            self.resetButton:setX(self.reloadButton:getRight() + 10); self.resetButton:setY(ay); self.resetButton:setVisible(true)
            self.claimAllButton:setX(m.pad + 12); self.claimAllButton:setY(ay + m.buttonH + 10); self.claimAllButton:setVisible(true)
        end
        self:drawNotice(m, m.pad, y + blockH + 12, rowW)
    else
        if self.reloadButton then self.reloadButton:setVisible(false) end
        if self.resetButton then self.resetButton:setVisible(false) end
        if self.claimAllButton then self.claimAllButton:setVisible(false) end
        self:drawNotice(m, m.pad, y, rowW)
    end
end

-- ===================== input =====================

function UI:onMouseDown(x, y)
    -- Hit regions are recorded by the render pass, so they always match what
    -- the player is actually looking at, whatever the current font metrics are.
    if self.activeTab == "daily" then
        for _, region in ipairs(self.dailyHitRegions or {}) do
            if x >= region.x and x <= region.x + region.w and y >= region.y and y <= region.y + region.h then
                self.selectedDay = region.day
                self:refresh()
                return true
            end
        end
    elseif self.activeTab == "calendar" then
        for _, region in ipairs(self.calendarHitRegions or {}) do
            if x >= region.x and x <= region.x + region.w and y >= region.y and y <= region.y + region.h then
                self.selectedDate = region.key
                self:refresh()
                return true
            end
        end
        for _, region in ipairs(self.notifyHitRegions or {}) do
            if x >= region.x and x <= region.x + region.w and y >= region.y and y <= region.y + region.h then
                send(M.Commands.ToggleEventMute, { eventId = region.eventId })
                return true
            end
        end
    elseif self.activeTab == "settings" then
        for _, region in ipairs(self.settingsHitRegions or {}) do
            if x >= region.x and x <= region.x + region.w and y >= region.y and y <= region.y + region.h then
                send(M.Commands.SetPreference, { key = region.key, value = not region.value })
                return true
            end
        end
    end
    return ISPanel.onMouseDown(self, x, y)
end

function UI:onMouseWheel(del)
    if self.activeTab == "updates" then
        -- del<0 scrolls toward earlier rows, del>0 toward later ones, matching
        -- ISScrollingListBox's convention.
        local maxScroll = math.max(0, #(M.Updates or {}) - self:updatesVisibleCount())
        self.updatesScroll = math.max(0, math.min(maxScroll, (self.updatesScroll or 0) + del))
        self:refresh()
        return true
    end
    return ISPanel.onMouseWheel(self, del)
end

function UI:open()
    self:setVisible(true); self:bringToTop(); send(M.Commands.RequestState)
end

local function getUI()
    if UI.instance then return UI.instance end
    -- The window itself grows with the UI scale, otherwise the extra font
    -- height eats the space the cards and the agenda need.
    local scale = math.min(1.6, math.max(1, fontH(UIFont.Small) / 12))
    local w = math.min(math.floor(1200 * scale), getCore():getScreenWidth() - 40)
    local h = math.min(math.floor(600 * scale), getCore():getScreenHeight() - 40)
    UI.instance = UI:new((getCore():getScreenWidth() - w) / 2, (getCore():getScreenHeight() - h) / 2, w, h)
    UI.instance:initialise()
    -- When opened from ESC this must be a MainScreen child, exactly like
    -- Server Shop; otherwise the pause screen can consume its mouse input.
    if MainScreen and MainScreen.instance and MainScreen.instance.inGame then
        MainScreen.instance:addChild(UI.instance)
    else
        UI.instance:addToUIManager()
    end
    return UI.instance
end

local function openUI()
    getUI():open()
end

local function requestStateRefresh()
    if getPlayer() then send(M.Commands.RequestState) end
end

-- EveryTenMinutes is measured in game time, not real time: with a fast day
-- length setting, 10 in-game minutes can pass every fraction of a real
-- second, which was flooding the server with a RequestState burst from every
-- online player several times a second. Gate the periodic auto-refresh to a
-- real-world cadence so it stays a light background sync regardless of how
-- the server's time multiplier is configured.
--
-- The mod's actual job (claim one reward a day via a click) never needs a
-- background sync at all - everything that changes server-side already pushes
-- State back on its own (claim/preference/mute/reload). This timer only exists
-- to keep the open panel's countdown/admin-bypass/config from drifting stale
-- during a long session, so it has nothing to do while the panel is closed.
-- Skipping it then also means it no longer matters that EveryTenMinutes fires
-- at the same real-world instant for every connected client: with the panel
-- closed for most players most of the time, their refreshes stop lining up
-- into the same server tick.
local AUTO_REFRESH_MIN_REAL_SECONDS = 120
local lastAutoRefreshAt = 0

local function autoRequestStateRefresh()
    if not (UI.instance and UI.instance:getIsVisible()) then return end
    local now = os.time()
    if now - lastAutoRefreshAt < AUTO_REFRESH_MIN_REAL_SECONDS then return end
    lastAutoRefreshAt = now
    requestStateRefresh()
end

local function onServerCommand(module, command, args)
    if module ~= M.MOD_ID then return end
    if command == M.Commands.State then
        local previousNextDay = state.nextDay
        state = args or state
        state.preferences = state.preferences or { loginNotice = true, eventNotice = true, escBadge = true }
        state.mutedEvents = state.mutedEvents or {}
        state.completed = state.completed == true
        receivedAt = os.time()
        hasSyncedOnce = true
        if type(args.dailyRewards) == "table" then M.DailyRewards = args.dailyRewards end
        if type(args.events) == "table" then M.Events = args.events end
        if type(args.updates) == "table" then M.Updates = args.updates end
        if tonumber(args.eventNoticeSeconds) then M.EVENT_NOTICE_SECONDS = tonumber(args.eventNoticeSeconds) end
        if UI.instance then
            -- After a successful claim, keep the preview on the newly unlocked
            -- day. On the last claim nextDay runs one past the campaign, which
            -- is not a real card, so the preview stays on the final reward.
            if UI.instance.selectedDay == previousNextDay and state.nextDay ~= previousNextDay then
                UI.instance.selectedDay = state.nextDay
            end
            local lastDay = #(M.DailyRewards or {})
            if lastDay > 0 and UI.instance.selectedDay > lastDay then
                UI.instance.selectedDay = lastDay
            end
            UI.instance:refresh()
        end
    elseif command == M.Commands.Notice then
        local message = tostring(args and args.message or "")
        notice.message, notice.ok, notice.at = message, (args and args.ok) ~= false, os.time()
        if getPlayer() then getPlayer():Say(message) end
        -- Also re-enables the claim button, which the click handler disabled
        -- while the request was in flight.
        if UI.instance then UI.instance:refresh() end
    end
end

-- Drives the small badge on the ESC-menu "EVENTOS" entry.
local function hasPendingNotice()
    if not hasSyncedOnce then return false end
    if state.preferences and state.preferences.escBadge == false then return false end
    if not campaignFinished() and effectiveRemaining() <= 0 then return true end
    local now = os.time()
    for _, event in ipairs(M.Events or {}) do
        if not (state.mutedEvents and event.id and state.mutedEvents[event.id]) then
            local epoch = M.parseIso8601(event.startsAt)
            if epoch then
                local secondsUntil = epoch - now
                if secondsUntil > 0 and secondsUntil <= M.EVENT_NOTICE_SECONDS then return true end
            end
        end
    end
    return false
end

-- Fallback access. The pause-menu integration below is intentionally best effort.
local function onKeyPressed(key)
    if key == ((Keyboard and Keyboard.KEY_F8) or 66) then openUI() end
    -- The panel had no Escape handling at all, so it relied entirely on the X
    -- button to close. Players instinctively press Escape like on every other
    -- window (inventory, crafting...), leaving it visible - and therefore still
    -- polling via autoRequestStateRefresh below - for the rest of the session.
    if key == ((Keyboard and Keyboard.KEY_ESCAPE) or 1) and UI.instance and UI.instance:getIsVisible() then
        UI.instance:setVisible(false)
    end
end

-- The ESC screen is MainScreen with inGame=true, the same supported extension
-- point Server Shop uses. Build 42.20 renamed the "quit to desktop" label from
-- MainScreen.quitToDesktop to MainScreen.quitToDesktopOption and reused the old
-- name for a plain function, so a nil-guard on the old name passed and indexing
-- it crashed instantiate. Resolve the anchor by shape instead of by one name.
local MENU_ENTRY_SPACING = 16

local function bottomPanelAnchor(screen)
    local candidates = { screen.quitToDesktopOption, screen.quitToDesktop, screen.exitOption }
    for _, candidate in ipairs(candidates) do
        if type(candidate) == "table" and type(candidate.x) == "number" and type(candidate.y) == "number" then
            return candidate
        end
    end
    return nil
end

-- Where this entry sits in the stack under the vanilla quit-to-desktop option.
-- Slot 1 belongs to Server Shop, which hardcodes quitToDesktopOption.y +
-- labelHgt + 16 (ServerShopMainScreenButton.lua), so this takes slot 2 and the
-- two sit on consecutive lines.
--
-- The position is derived from the vanilla anchor alone, never from where the
-- other mod entries currently are. Reading their positions looks smarter, but
-- at least one neighbour re-anchors itself under whatever label is lowest: two
-- entries each following the other move a little further down every frame, and
-- that is what made the whole menu flicker. A fixed slot cannot feed anything
-- back, so both sides settle immediately.
local MENU_SLOT = 2

local function layoutEventsEntry(entry)
    local screen = entry.refz07Screen or MainScreen.instance
    if not screen then return end
    local anchor = bottomPanelAnchor(screen)
    if not anchor then return end
    local step = entry:getHeight()
    if type(step) ~= "number" or step <= 0 then step = anchor:getHeight() end
    step = step + MENU_ENTRY_SPACING
    entry:setX(anchor.x)
    entry:setY(anchor.y + step * MENU_SLOT)
    entry:setWidth(anchor.width)
    entry.name = hasPendingNotice() and "EVENTOS *" or "EVENTOS"
end

-- Server Shop resets bottomPanel's height to its own entry's bottom on every
-- render, which would leave this label outside the panel and unclickable.
-- Wrapping setHeight means the panel can never shrink past this entry, no
-- matter which mod calls it or in what order.
local function guardPanelHeight(panel, entry)
    if panel.__refz07HeightGuard then return end
    panel.__refz07HeightGuard = true
    local baseSetHeight = panel.setHeight
    panel.setHeight = function(target, height)
        local ok, bottom = pcall(entry.getBottom, entry)
        if ok and type(bottom) == "number" and type(height) == "number" and bottom > height then
            height = bottom
        end
        return baseSetHeight(target, height)
    end
end

-- Vanilla resets child.prerender for every bottomPanel label near the end of
-- MainScreen:instantiate, so the hook has to be (re)installed after each of
-- those runs, not only when the label is first created.
local function attachEntryPrerender(screen, entry)
    local basePrerender = screen.prerenderBottomPanelLabel
    entry.prerender = function(target)
        layoutEventsEntry(target)
        if basePrerender then basePrerender(target) end
    end
end

local function patchMainScreen()
    if type(MainScreen) ~= "table" or MainScreen.__REFZ07EventsPatched then return false end
    MainScreen.__REFZ07EventsPatched = true

    local baseInstantiate = MainScreen.instantiate

    function MainScreen:instantiate()
        baseInstantiate(self)
        if not self.inGame or not isClient() then return end
        if self.refz07EventsOption then
            attachEntryPrerender(self, self.refz07EventsOption)
            layoutEventsEntry(self.refz07EventsOption)
            return
        end
        if not self.bottomPanel then return end
        local anchor = bottomPanelAnchor(self)
        if not anchor then return end

        local labelHeight = getTextManager():getFontHeight(UIFont.Large) + 16
        local entry = ISLabel:new(
            anchor.x,
            anchor.y + (labelHeight + MENU_ENTRY_SPACING) * MENU_SLOT,
            labelHeight,
            "EVENTOS",
            0.92, 0.20, 0.20, 1,
            UIFont.Large,
            true
        )
        entry.internal = "REFZ07_EVENTS"
        entry.refz07Screen = self
        entry:initialise()
        entry:setWidth(anchor.width)
        entry.onMouseDown = function()
            getSoundManager():playUISound("UIActivateMainMenuItem")
            openUI()
        end
        entry.onMouseMove = function(target)
            if target.fade then target.fade:setFadeIn(true) end
        end
        entry.onMouseMoveOutside = function(target)
            if target.fade then target.fade:setFadeIn(false) end
        end
        entry.fade = UITransition.new()
        entry.fade:setFadeIn(false)
        -- The label paints itself every frame, which is the one hook no other
        -- mod can take over: re-anchor from here.
        attachEntryPrerender(self, entry)
        self.bottomPanel:addChild(entry)
        self.refz07EventsOption = entry
        guardPanelHeight(self.bottomPanel, entry)
        layoutEventsEntry(entry)
    end
    return true
end

Events.OnServerCommand.Add(onServerCommand)
Events.OnKeyPressed.Add(onKeyPressed)
Events.OnCreatePlayer.Add(requestStateRefresh)
if Events.EveryTenMinutes then Events.EveryTenMinutes.Add(autoRequestStateRefresh) end
if Events.OnGameBoot then Events.OnGameBoot.Add(patchMainScreen) else patchMainScreen() end
