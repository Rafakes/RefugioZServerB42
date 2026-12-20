--[[ RZAgenda/Window.lua -------------------------------------------------------------------------

    Janela da agenda (kit RZ_UIKit). Quatro abas:
      calendar  grade do mes a esquerda; a direita a lista do dia escolhido, que abre o detalhe
      upcoming  todos os eventos que ainda nao terminaram (lista) + detalhe
      mine      os que eu criei ou em que marquei Vou/Talvez + detalhe
      create    formulario de criacao

    Detalhe: tipo, quando, onde, organizador, vagas, descricao, a lista "Vao" com o nome de cada
    jogador que confirmou e a lista "Talvez"; botoes Vou / Talvez / Nao vou, Ver no mapa, Cancelar
    (dono) e, para admin, Oficial e Apagar. Eventos oficiais do REFZ07_EVE sao so leitura.

    Todo texto de tela vem de getText (UI_RZAgenda_*); cores, fontes e espacos so de RZUI.T.
]]

require "RZAgenda/Shared"
require "RZAgenda/Client"
require "RZUI/Window"
require "RZUI/TabBar"
require "RZUI/Button"
require "RZUI/List"
require "RZUI/Icons"
require "ISUI/ISTextEntryBox"
require "ISUI/ISModalDialog"

local A = RZAgenda
local Client = A.Client
local C = A.Commands
local T = RZUI.T
local D = RZUI.Draw
local I = RZUI.Icons
local tr = A.tr
local floor, max, min = math.floor, math.max, math.min

RZAgenda_Window = RZUI.Window:derive("RZAgenda_Window")
local W = RZAgenda_Window

local WIN_W, WIN_H = 880, 600

local TABS = {
    { id = "calendar", key = "Tab_Calendar", icon = "calendar" },
    { id = "upcoming", key = "Tab_Upcoming", icon = "clock" },
    { id = "mine",     key = "Tab_Mine",     icon = "user" },
    { id = "create",   key = "Tab_Create",   icon = "plus" },
}

-- Ajudantes de texto e data -------------------------------------------------------------------

local function lineH(font) return T.fontH[font or "body"] + 2 end

local function wrap(text, width, font, maxLines)
    local lines, cur = {}, ""
    for word in tostring(text or ""):gmatch("%S+") do
        local try = (cur == "") and word or (cur .. " " .. word)
        if D.textW(try, font) <= width then
            cur = try
        else
            if cur ~= "" then lines[#lines + 1] = cur end
            cur = word
            if maxLines and #lines >= maxLines then break end
        end
    end
    if cur ~= "" and (not maxLines or #lines < maxLines) then lines[#lines + 1] = cur end
    if maxLines and #lines > maxLines then
        while #lines > maxLines do table.remove(lines) end
    end
    if maxLines and #lines == maxLines then
        lines[maxLines] = D.truncate(lines[maxLines], width, font)
    end
    return lines
end

--- Epoch (relogio do servidor) -> tabela de data no relogio do PC.
local function localParts(epoch)
    local ok, t = pcall(os.date, "*t", (tonumber(epoch) or 0) - (Client.offset or 0))
    if ok and t then return t end
    return { year = 2026, month = 1, day = 1, hour = 0, min = 0, wday = 1 }
end

local function todayParts()
    local ok, t = pcall(os.date, "*t")
    if ok and t then return t end
    return { year = 2026, month = 1, day = 1, hour = 12, min = 0, wday = 1 }
end

local function dateKey(y, m, d) return string.format("%04d-%02d-%02d", y, m, d) end

local function eventDayKey(e)
    local t = localParts(e.start)
    return dateKey(t.year, t.month, t.day)
end

local function fmtDate(t)
    return tr("DateFmt", tr("Week_" .. tostring(t.wday)), string.format("%02d", t.day), string.format("%02d", t.month))
end

local function fmtClock(t) return string.format("%02d:%02d", t.hour, t.min) end

local function fmtWhen(e)
    local s = localParts(e.start)
    return fmtDate(s) .. "  " .. fmtClock(s)
end

local function daysInMonth(year, month)
    local ny, nm = (month == 12) and year + 1 or year, month % 12 + 1
    local ok, t = pcall(os.time, { year = ny, month = nm, day = 1, hour = 12 })
    if not ok then return 30 end
    local okD, d = pcall(os.date, "%d", t - 86400)
    return (okD and tonumber(d)) or 30
end

local function weekdayOfFirst(year, month)
    local ok, t = pcall(os.time, { year = year, month = month, day = 1, hour = 12 })
    if not ok then return 1 end
    local okW, w = pcall(os.date, "%w", t)
    return (okW and tonumber(w) or 0) + 1
end

local function typeName(e)
    if e.server and e.notice then return tr("Type_aviso") end
    return tr("Type_" .. A.typeInfo(e.type).id)
end

local function typeColor(e)
    if e.official then return "accent" end
    return A.typeInfo(e.type).color
end

--- Texto e cor do estado (sempre texto junto da cor).
local function statusText(e)
    local now = Client.now()
    local st = A.status(e, now)
    if st == "ended" then return tr("Status_Ended"), "dim", "check" end
    if st == "live" then return tr("Status_Live"), "good", "bell" end
    if st == "soon" then return tr("Status_In", A.formatDuration(e.start - now)), "warn", "clock" end
    return tr("Status_In", A.formatDuration(e.start - now)), "label", "clock"
end

-- Janela --------------------------------------------------------------------------------------

function W:new(x, y, w, h)
    local o = RZUI.Window.new(self, x, y, w, h, tr("Title"))
    o.titleIcon = "calendar"
    o.activeTab = "calendar"
    local today = todayParts()
    o.calYear, o.calMonth = today.year, today.month
    o.selectedDate = dateKey(today.year, today.month, today.day)
    o.selectedId = nil
    o.detailFromDay = false
    o.form = W.defaultForm()
    o.pending = false
    o.seenRevision = -1
    return o
end

function W.defaultForm()
    local now = todayParts()
    local hour = now.hour + 1
    local dayOffset = 0
    if hour >= 24 then hour = 0; dayOffset = 1 end
    return { typeIdx = 1, dayOffset = dayOffset, hour = hour, minute = 0, dur = A.DUR_DEFAULT,
             slotsIdx = 1, visIdx = 1, x = nil, y = nil, z = 0 }
end

function W:metrics()
    local cx, cy, cw, ch = self:contentRect()
    local m = { cx = cx, cy = cy, cw = cw, ch = ch }
    m.cardY = cy + T.btnH
    m.cardH = ch - T.btnH
    m.ix = cx + T.pad
    m.iy = m.cardY + T.pad
    m.iw = cw - 2 * T.pad
    m.ih = m.cardH - 2 * T.pad
    m.detailW = max(300, floor(m.iw * 0.38))
    m.detailX = m.ix + m.iw - m.detailW
    m.leftW = m.iw - m.detailW - T.space.lg
    return m
end

local function addButton(self, title, onClick, kind, icon, tip)
    local b = RZUI.Button:new(0, 0, 10, T.btnH, title or "", self, onClick, { kind = kind or "neutral", icon = icon })
    b:initialise()
    if tip then b.tooltip = tip end
    self:addChild(b)
    return b
end

local function place(w, x, y, width, height)
    w:setX(x); w:setY(y)
    if width then w:setWidth(width) end
    if height then w:setHeight(height) end
end

local function fit(b)
    b:setWidth(RZUI.Button.fitWidth(b.title, b.iconName))
end

function W:createChildren()
    RZUI.Window.createChildren(self)
    local m = self:metrics()

    self.tabBar = RZUI.TabBar:new(m.cx, m.cy, m.cw)
    local tabs = {}
    for _, t in ipairs(TABS) do tabs[#tabs + 1] = { id = t.id, label = tr(t.key), icon = t.icon } end
    self.tabBar:setTabs(tabs)
    self.tabBar:setOnChange(self, function(target, id) target:selectTab(id) end)
    self.tabBar:setActive(self.activeTab, true)
    self:addChild(self.tabBar)

    -- Calendario
    self.calPrev = addButton(self, "", function(t) t:shiftMonth(-1) end, "ghost", "chevron_left", tr("Cal_Prev"))
    self.calNext = addButton(self, "", function(t) t:shiftMonth(1) end, "ghost", "chevron_right", tr("Cal_Next"))
    self.calToday = addButton(self, tr("Cal_Today"), function(t) t:goToday() end, "neutral", "calendar")

    -- Listas
    self.dayList = RZUI.List:new(0, 0, 10, 10)
    self.mainList = RZUI.List:new(0, 0, 10, 10)
    for _, list in ipairs({ self.dayList, self.mainList }) do
        list.rowH = T.snap(T.space.sm + T.fontH.body + 2 + T.fontH.meta + T.space.sm)
        list:setBackground("content")
        list:setRowRenderer(W.renderRow)
        list:setOnSelect(self, function(target, item) target:selectEvent(item and item.id, list == target.dayList) end)
        self:addChild(list)
    end
    self.dayList:setEmptyText(tr("Day_Empty"))
    self.mainList:setEmptyArt("emblems/megafone")

    -- Detalhe
    self.backBtn = addButton(self, tr("Back"), function(t) t:selectEvent(nil) end, "ghost", "chevron_left")
    self.goBtn = addButton(self, tr("Rsvp_Going"), function(t) t:rsvp("going") end, "neutral", "check")
    self.maybeBtn = addButton(self, tr("Rsvp_Maybe"), function(t) t:rsvp("maybe") end, "neutral", "star_o")
    self.noBtn = addButton(self, tr("Rsvp_No"), function(t) t:rsvp("none") end, "neutral", "close")
    self.mapBtn = addButton(self, tr("ShowOnMap"), function(t) t:showOnMap() end, "neutral", "map_pin")
    self.cancelBtn = addButton(self, tr("CancelEvent"), function(t) t:askRemove(C.Cancel) end, "danger", "trash")
    self.officialBtn = addButton(self, tr("Admin_Official"), function(t) t:toggleOfficial() end, "neutral", "star")
    self.deleteBtn = addButton(self, tr("Admin_Delete"), function(t) t:askRemove(C.Delete) end, "danger", "trash")

    -- Formulario
    self.titleEntry = self:addEntry(A.TITLE_MAX)
    self.placeEntry = self:addEntry(A.PLACE_MAX)
    self.descEntry = self:addEntry(A.DESC_MAX)
    self.steppers = {}
    self:addStepper("type", function(t, d) t:stepForm("typeIdx", d, #A.TYPES, true) end)
    self:addStepper("day", function(t, d) t:stepDay(d) end)
    self:addStepper("hour", function(t, d) t.form.hour = (t.form.hour + d) % 24 end)
    self:addStepper("minute", function(t, d) t.form.minute = (t.form.minute + d * 15) % 60 end)
    self:addStepper("dur", function(t, d)
        t.form.dur = max(A.DUR_MIN, min(A.DUR_MAX, t.form.dur + d * A.DUR_STEP))
    end)
    self:addStepper("slots", function(t, d) t:stepForm("slotsIdx", d, #A.SLOTS, false) end)
    self:addStepper("vis", function(t, d) t:stepForm("visIdx", d, #A.VISIBILITY, true) end)
    self.hereBtn = addButton(self, tr("Form_Here"), function(t) t:useMyPosition() end, "neutral", "figure")
    self.pickBtn = addButton(self, tr("Form_PickMap"), function(t) t:pickOnMap() end, "neutral", "map_pin")
    self.createBtn = addButton(self, tr("Form_Create"), function(t) t:submit() end, "primary", "check")
    self.clearBtn = addButton(self, tr("Form_Clear"), function(t) t:clearForm() end, "ghost", "refresh")

    self:applyLayout()
    self:onData()
end

function W:addEntry(maxLen)
    local e = ISTextEntryBox:new("", 0, 0, 100, T.btnH)
    e:initialise()
    e:instantiate()
    if maxLen and e.setMaxTextLength then pcall(function() e:setMaxTextLength(maxLen) end) end
    self:addChild(e)
    return e
end

function W:addStepper(id, step)
    local prev = addButton(self, "", function(t) step(t, -1) end, "ghost", "chevron_left")
    local nxt = addButton(self, "", function(t) step(t, 1) end, "ghost", "chevron_right")
    self.steppers[id] = { prev = prev, next = nxt }
end

-- Layout --------------------------------------------------------------------------------------

function W:formRows(m)
    -- Duas colunas de campos; cada linha = rotulo em cima (meta) + controle.
    local rowH = T.fontH.meta + T.space.xs + T.btnH + T.space.md
    local colW = floor((m.iw - T.space.lg) / 2)
    return rowH, colW
end

function W:applyLayout()
    local m = self:metrics()
    local tab = self.activeTab

    -- calendario
    local monthW = max(D.textW("Setembro 8888", "section") + 2 * T.space.lg, 170)
    self.calMonthX, self.calMonthW = m.ix + T.btnH + T.space.xs, monthW
    place(self.calPrev, m.ix, m.iy, T.btnH, T.btnH)
    place(self.calNext, self.calMonthX + monthW + T.space.xs, m.iy, T.btnH, T.btnH)
    fit(self.calToday)
    place(self.calToday, self.calNext:getX() + T.btnH + T.space.sm, m.iy)

    -- lista do dia (direita do calendario)
    local dayTop = m.iy + T.fontH.section + T.space.xs + T.accentLine + T.space.md
    place(self.dayList, m.detailX, dayTop, m.detailW, m.iy + m.ih - dayTop)

    -- lista principal (esquerda)
    place(self.mainList, m.ix, m.iy, m.leftW, m.ih)

    -- detalhe: botoes no rodape do painel da direita
    local inner = m.detailW - 2 * T.pad
    local bx = m.detailX + T.pad
    local by = m.iy + m.ih - T.pad - T.btnH
    local third = floor((inner - 2 * T.space.xs) / 3)
    local half = floor((inner - T.space.xs) / 2)
    self.detailRows = {}
    -- de baixo para cima: admin, mapa/cancelar, presenca
    place(self.officialBtn, bx, by, half); place(self.deleteBtn, bx + half + T.space.xs, by, half)
    self.adminRowY = by
    place(self.mapBtn, bx, by, half); place(self.cancelBtn, bx + half + T.space.xs, by, half)
    place(self.goBtn, bx, by, third); place(self.maybeBtn, bx + third + T.space.xs, by, third)
    place(self.noBtn, bx + 2 * (third + T.space.xs), by, third)
    fit(self.backBtn)
    place(self.backBtn, m.detailX + T.pad, m.iy + T.space.sm)

    -- formulario
    local rowH, colW = self:formRows(m)
    local x1, x2 = m.ix + T.pad, m.ix + T.pad + colW + T.space.lg
    local fw = colW - T.pad
    local y = m.iy + T.pad + T.fontH.meta + T.space.xs
    self.formY0 = m.iy + T.pad
    place(self.titleEntry, x1, y, fw, T.btnH)
    place(self.placeEntry, x2, y, fw, T.btnH)
    y = y + rowH
    place(self.descEntry, x1, y, 2 * colW + T.space.lg - T.pad, T.btnH)
    y = y + rowH
    self.formStepY = y
    local function stepper(id, x, yy, w)
        local s = self.steppers[id]
        place(s.prev, x, yy, T.btnH, T.btnH)
        place(s.next, x + w - T.btnH, yy, T.btnH, T.btnH)
        s.x, s.y, s.w = x, yy, w
    end
    local half2 = floor((fw - T.space.sm) / 2)
    stepper("type", x1, y, fw)
    stepper("vis", x2, y, fw)
    y = y + rowH
    stepper("day", x1, y, fw)
    stepper("hour", x2, y, half2)
    stepper("minute", x2 + half2 + T.space.sm, y, half2)
    y = y + rowH
    stepper("dur", x1, y, fw)
    stepper("slots", x2, y, fw)
    y = y + rowH
    self.formPlaceY = y
    fit(self.hereBtn); fit(self.pickBtn)
    place(self.hereBtn, x2, y)
    place(self.pickBtn, x2 + self.hereBtn:getWidth() + T.space.sm, y)
    y = y + rowH
    self.formHintY = y
    local cbW = max(160, RZUI.Button.fitWidth(self.createBtn.title, "check"))
    local btnY = m.iy + m.ih - T.pad - T.snap(T.btnH + 4)
    place(self.createBtn, m.ix + m.iw - T.pad - cbW, btnY, cbW, T.snap(T.btnH + 4))
    fit(self.clearBtn)
    place(self.clearBtn, self.createBtn:getX() - T.space.sm - self.clearBtn:getWidth(), btnY + 2)
end

-- Dados ---------------------------------------------------------------------------------------

function W:listItems(tab)
    local now = Client.now()
    local out = {}
    for _, e in ipairs(Client.allEvents()) do
        local st = A.status(e, now)
        if tab == "upcoming" then
            if st ~= "ended" then out[#out + 1] = e end
        elseif tab == "mine" then
            if Client.isMine(e) or Client.myRsvp(e) then out[#out + 1] = e end
        end
    end
    return out
end

function W:dayItems(key)
    local out = {}
    for _, e in ipairs(Client.allEvents()) do
        if eventDayKey(e) == key then out[#out + 1] = e end
    end
    return out
end

local function indexOf(items, id)
    for i, e in ipairs(items) do if e.id == id then return i end end
    return nil
end

function W:onData()
    self.seenRevision = Client.revision
    local tab = self.activeTab
    if tab == "upcoming" or tab == "mine" then
        self.mainList:setEmptyText(tr(tab == "mine" and "Mine_Empty" or "Upcoming_Empty"))
        local items = self:listItems(tab)
        self.mainList:setItems(items, true)
        local i = indexOf(items, self.selectedId)
        if i then self.mainList:setSelected(i, true) else self.mainList:setSelected(nil, true) end
    end
    if tab == "calendar" then
        local items = self:dayItems(self.selectedDate)
        self.dayList:setItems(items, true)
        local i = indexOf(items, self.selectedId)
        if i then self.dayList:setSelected(i, true) else self.dayList:setSelected(nil, true) end
    end
    if self.selectedId and not Client.find(self.selectedId) then self.selectedId = nil end
    self:refreshWidgets()
end

function W:onResult(ok, key)
    self.pending = false
    if ok and key == "Ok_Created" then
        self:clearForm()
        self:selectTab("mine")
    end
    self:refreshWidgets()
end

-- Navegacao -----------------------------------------------------------------------------------

function W:selectTab(id)
    self.activeTab = id
    if self.tabBar:getActive() ~= id then self.tabBar:setActive(id, true) end
    if id ~= "calendar" then self.detailFromDay = false end
    if id == "calendar" and self.selectedId then
        local e = Client.find(self.selectedId)
        self.detailFromDay = e ~= nil and eventDayKey(e) == self.selectedDate
        if not self.detailFromDay then self.selectedId = nil end
    end
    if id == "create" then Client.requestSync() end
    self:onData()
end

function W:shiftMonth(delta)
    self.calMonth = self.calMonth + delta
    if self.calMonth < 1 then self.calMonth = 12; self.calYear = self.calYear - 1
    elseif self.calMonth > 12 then self.calMonth = 1; self.calYear = self.calYear + 1 end
end

function W:goToday()
    local t = todayParts()
    self.calYear, self.calMonth = t.year, t.month
    self:selectDate(dateKey(t.year, t.month, t.day))
end

function W:selectDate(key)
    self.selectedDate = key
    self.selectedId = nil
    self.detailFromDay = false
    self:onData()
end

function W:selectEvent(id, fromDay)
    self.selectedId = id
    if self.activeTab == "calendar" then self.detailFromDay = id ~= nil end
    self:refreshWidgets()
end

function W:selected()
    return self.selectedId and Client.find(self.selectedId) or nil
end

-- Acoes ---------------------------------------------------------------------------------------

function W:rsvp(status)
    local e = self:selected()
    if not e or e.server then return end
    Client.send(C.Rsvp, { id = e.id, status = status })
end

function W:showOnMap()
    local e = self:selected()
    if not e or not e.x or not A.Map then return end
    A.Map.focus(e)
end

function W:toggleOfficial()
    local e = self:selected()
    if not e or e.server then return end
    Client.send(C.SetOfficial, { id = e.id, on = not e.official })
end

function W:askRemove(command)
    local e = self:selected()
    if not e or e.server then return end
    local text = tr(command == C.Delete and "Confirm_Delete" or "Confirm_Cancel", e.title)
    local core = getCore()
    local modal = ISModalDialog:new(floor((core:getScreenWidth() - 360) / 2), floor((core:getScreenHeight() - 150) / 2),
        360, 150, text, true, self, function(target, button)
            if button.internal == "YES" then Client.send(command, { id = e.id }) end
        end)
    modal:initialise()
    modal:addToUIManager()
end

-- Formulario ----------------------------------------------------------------------------------

function W:stepForm(field, d, count, loop)
    local v = self.form[field] + d
    if loop then v = ((v - 1) % count) + 1 else v = max(1, min(count, v)) end
    self.form[field] = v
end

function W:stepDay(d)
    local maxDays = tonumber(Client.me.maxDays) or 30
    self.form.dayOffset = max(0, min(maxDays, self.form.dayOffset + d))
end

--- Data local do dia escolhido (passo de meio-dia em meio-dia: horario de verao nao pula dia).
function W:formDay()
    local t = todayParts()
    local ok, noon = pcall(os.time, { year = t.year, month = t.month, day = t.day, hour = 12 })
    if not ok then return t end
    local okD, d = pcall(os.date, "*t", noon + self.form.dayOffset * 86400)
    return okD and d or t
end

--- Inicio no relogio do SERVIDOR (o que vai no pedido).
function W:formStart()
    local d = self:formDay()
    local ok, t = pcall(os.time, { year = d.year, month = d.month, day = d.day,
        hour = self.form.hour, min = self.form.minute, sec = 0 })
    if not ok then return nil end
    return t + (Client.offset or 0)
end

function W:useMyPosition()
    local p = getPlayer()
    if not p then return end
    self.form.x, self.form.y, self.form.z = floor(p:getX()), floor(p:getY()), floor(p:getZ())
end

function W:pickOnMap()
    if not A.Map then return end
    local window = self
    self:setVisible(false)
    A.Map.startPick(function(x, y)
        if x and y then window.form.x, window.form.y, window.form.z = floor(x), floor(y), 0 end
        window:setVisible(true)
        window:bringToTop()
    end, self.form.x, self.form.y)
end

function W:clearForm()
    self.form = W.defaultForm()
    self.titleEntry:setText("")
    self.placeEntry:setText("")
    self.descEntry:setText("")
end

--- Motivo para nao poder criar agora (texto) ou nil.
function W:formProblem()
    local me = Client.me
    if not Client.synced then return tr("Form_Wait") end
    if self.pending then return tr("Form_Sending") end
    if not me.admin and (tonumber(me.active) or 0) >= (tonumber(me.maxActive) or 3) then
        return tr("Err_MaxActive", tostring(me.maxActive or 3))
    end
    if not me.admin and (tonumber(me.cooldownLeft) or 0) > 0 then
        local left = (tonumber(me.cooldownLeft) or 0) - (os.time() - (self.syncSeenAt or os.time()))
        if left > 0 then return tr("Err_Cooldown", A.formatDuration(left)) end
    end
    if #A.cleanText(self.titleEntry:getText(), A.TITLE_MAX) < A.TITLE_MIN then return tr("Err_Title") end
    local start = self:formStart()
    if not start or start < Client.now() + A.MIN_LEAD_SECONDS then return tr("Err_TooSoon") end
    if not self.form.x then return tr("Err_Place") end
    if A.VISIBILITY[self.form.visIdx] == "faction" and not me.hasFaction then return tr("Err_NoFaction") end
    return nil
end

function W:submit()
    if self:formProblem() then return end
    self.pending = true
    Client.send(C.Create, {
        title = self.titleEntry:getText(),
        place = self.placeEntry:getText(),
        desc = self.descEntry:getText(),
        type = A.TYPES[self.form.typeIdx].id,
        start = self:formStart(),
        dur = self.form.dur,
        x = self.form.x, y = self.form.y, z = self.form.z,
        vis = A.VISIBILITY[self.form.visIdx],
        slots = A.SLOTS[self.form.slotsIdx],
    })
    self:refreshWidgets()
end

-- Estado dos widgets --------------------------------------------------------------------------

function W:refreshWidgets()
    local tab = self.activeTab
    local onCal, onList, onCreate = tab == "calendar", tab == "upcoming" or tab == "mine", tab == "create"
    self.calPrev:setVisible(onCal); self.calNext:setVisible(onCal); self.calToday:setVisible(onCal)
    self.mainList:setVisible(onList)

    local e = self:selected()
    local showDetail = e ~= nil and (onList or (onCal and self.detailFromDay))
    self.dayList:setVisible(onCal and not showDetail)
    self.backBtn:setVisible(onCal and showDetail)

    local m = self:metrics()
    local me = Client.me
    local editable = showDetail and not e.server
    local mine = editable and Client.isMine(e)
    local ended = showDetail and A.status(e, Client.now()) == "ended"
    local admin = editable and me.admin == true
    local rsvp = editable and Client.myRsvp(e) or nil

    -- empilha as linhas de botoes de baixo para cima
    local by = m.iy + m.ih - T.pad - T.btnH
    local function row(buttons, visible)
        for _, b in ipairs(buttons) do b:setVisible(visible) end
        if visible then
            for _, b in ipairs(buttons) do b:setY(by) end
            by = by - T.btnH - T.space.xs
        end
    end
    row({ self.officialBtn, self.deleteBtn }, admin)
    local hasMap = showDetail and e.x ~= nil and A.Map ~= nil
    self.mapBtn:setVisible(hasMap)
    self.cancelBtn:setVisible(mine and not ended)
    if hasMap or (mine and not ended) then
        self.mapBtn:setY(by); self.cancelBtn:setY(by)
        by = by - T.btnH - T.space.xs
    end
    row({ self.goBtn, self.maybeBtn, self.noBtn }, editable and not ended)
    self.detailButtonsTop = by + T.btnH

    if editable then
        local full = A.isFull(e) and rsvp ~= "going"
        self.goBtn:setKind(rsvp == "going" and "primary" or "neutral")
        self.goBtn:setEnable(not full and rsvp ~= "going")
        self.goBtn.tooltip = full and tr("Err_Full") or nil
        self.maybeBtn:setKind("neutral")
        self.maybeBtn:setIcon(rsvp == "maybe" and "star" or "star_o")
        self.maybeBtn:setEnable(rsvp ~= "maybe" and not mine)
        self.noBtn:setEnable(rsvp ~= nil and not mine)
        self.noBtn.tooltip = mine and tr("Err_OwnerStays") or nil
        self.maybeBtn.tooltip = mine and tr("Err_OwnerStays") or nil
        self.officialBtn.title = e.official and tr("Admin_Unofficial") or tr("Admin_Official")
        self.officialBtn:setIcon(e.official and "star_o" or "star")
    end

    -- formulario
    for _, w in ipairs({ self.titleEntry, self.placeEntry, self.descEntry, self.hereBtn, self.pickBtn,
                         self.createBtn, self.clearBtn }) do
        w:setVisible(onCreate)
    end
    for _, s in pairs(self.steppers) do s.prev:setVisible(onCreate); s.next:setVisible(onCreate) end
    if onCreate then
        local allowed = ISWorldMap and ISWorldMap.IsAllowed and ISWorldMap.IsAllowed()
        self.pickBtn:setEnable(allowed == true)
        self.pickBtn.tooltip = allowed and nil or tr("Form_NoMap")
        local problem = self:formProblem()
        self.createBtn:setEnable(problem == nil)
        self.createBtn.tooltip = problem
    end
end

-- Desenho -------------------------------------------------------------------------------------

function W:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then return end
    local m = self:metrics()
    D.fill(self, m.cx, m.cardY, m.cw, m.cardH, "card", "card")
    local tab = self.activeTab
    if tab == "calendar" then
        self:renderCalendar(m)
        if self.backBtn:getIsVisible() then self:renderDetail(m) else self:renderDayHeader(m) end
    elseif tab == "create" then
        self:renderForm(m)
    else
        if self:selected() then self:renderDetail(m) else self:renderNoSelection(m) end
    end
end

function W:update()
    if RZUI.Window.update then RZUI.Window.update(self) end
    if self.seenRevision ~= Client.revision then
        self.syncSeenAt = os.time()
        self:onData()
    end
    -- contagens regressivas e o botao Criar acompanham o relogio
    self._tick = (self._tick or 0) + 1
    if self._tick % 15 == 0 then self:refreshWidgets() end
end

function W:render()
    RZUI.Window.render(self)
end

-- calendario ----------------------------------------------------------------------------------

function W:renderCalendar(m)
    D.text(self, tr("Month_" .. tostring(self.calMonth)) .. " " .. tostring(self.calYear),
        self.calMonthX + floor(self.calMonthW / 2), m.iy + floor((T.btnH - T.fontH.section) / 2), "text", "section", "center")

    local gridX, gridW = m.ix, m.leftW
    local headerY = m.iy + T.btnH + T.space.md
    local gridY = headerY + T.fontH.meta + T.space.xs
    local cols, rows, gap = 7, 6, T.space.xs
    local cellW = floor((gridW - gap * (cols - 1)) / cols)
    local cellH = max(T.fontH.body + 12, floor((m.iy + m.ih - gridY - gap * (rows - 1)) / rows))

    for i = 1, 7 do
        D.text(self, tr("Week_" .. tostring(i)), gridX + (i - 1) * (cellW + gap) + floor(cellW / 2), headerY, "dim", "meta", "center")
    end

    local byDay = {}
    for _, e in ipairs(Client.allEvents()) do
        local t = localParts(e.start)
        if t.year == self.calYear and t.month == self.calMonth then
            byDay[t.day] = byDay[t.day] or {}
            table.insert(byDay[t.day], e)
        end
    end

    local today = todayParts()
    local todayKey = dateKey(today.year, today.month, today.day)
    local now = Client.now()
    local mx, my = self:getMouseX(), self:getMouseY()
    local first = weekdayOfFirst(self.calYear, self.calMonth)
    local chipH = T.snap(T.fontH.meta + 4)
    self.calHits = {}
    for day = 1, daysInMonth(self.calYear, self.calMonth) do
        local slot = first - 1 + day - 1
        local x = gridX + (slot % cols) * (cellW + gap)
        local y = gridY + floor(slot / cols) * (cellH + gap)
        local key = dateKey(self.calYear, self.calMonth, day)
        local evs = byDay[day]
        local selected = key == self.selectedDate
        local hovered = mx >= x and mx < x + cellW and my >= y and my < y + cellH
        D.fill(self, x, y, cellW, cellH, "card", (selected or hovered) and "hover" or (evs and "card" or "content"),
            (hovered and not selected) and 0.8 or 1)
        if selected then D.outline(self, x, y, cellW, cellH, "card", "accent")
        elseif key == todayKey then D.outline(self, x, y, cellW, cellH, "card", "text", 0.8)
        else D.outline(self, x, y, cellW, cellH, "card", "border", 0.6) end
        D.text(self, tostring(day), x + T.space.sm, y + T.space.xs, (evs or key == todayKey) and "text" or "label", "body")
        if evs then
            local top = y + T.space.xs + T.fontH.body + T.space.xs
            local fitN = max(1, floor((y + cellH - T.space.xs - top + 2) / (chipH + 2)))
            local shown = (#evs > fitN) and (fitN - 1) or #evs
            local cx, cw = x + T.space.xs, cellW - 2 * T.space.xs
            for i = 1, shown do
                local e = evs[i]
                local cy = top + (i - 1) * (chipH + 2)
                local alpha = A.status(e, now) == "ended" and 0.45 or 1
                D.fill(self, cx, cy, cw, chipH, "chip", "hover", 0.85 * alpha)
                D.rect(self, cx, cy, 3, chipH, typeColor(e), alpha)
                local label = fmtClock(localParts(e.start)) .. " " .. tostring(e.title)
                D.text(self, D.truncate(label, cw - 3 - 2 * T.space.xs, "meta"), cx + 3 + T.space.xs,
                    cy + floor((chipH - T.fontH.meta) / 2), alpha < 1 and "dim" or "text", "meta")
            end
            if shown < #evs then
                D.text(self, "+" .. tostring(#evs - shown), cx + T.space.xs, top + shown * (chipH + 2), "label", "meta")
            end
        end
        self.calHits[#self.calHits + 1] = { x = x, y = y, w = cellW, h = cellH, key = key }
    end
end

function W:renderDayHeader(m)
    local y, mo, d = tostring(self.selectedDate or ""):match("^(%d+)-(%d+)-(%d+)$")
    local label = ""
    if y then
        local ok, t = pcall(os.time, { year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = 12 })
        if ok then label = fmtDate(os.date("*t", t)) end
    end
    D.text(self, D.truncate(label, m.detailW, "section"), m.detailX, m.iy, "text", "section")
    D.accentLine(self, m.detailX, m.iy + T.fontH.section + T.space.xs, 32)
end

function W:onMouseDown(x, y)
    if self.activeTab == "calendar" and self.calHits then
        for _, h in ipairs(self.calHits) do
            if x >= h.x and x < h.x + h.w and y >= h.y and y < h.y + h.h then
                self:selectDate(h.key)
                return true
            end
        end
    end
    return RZUI.Window.onMouseDown(self, x, y)
end

-- linha de lista ------------------------------------------------------------------------------

function W.renderRow(list, e, index, x, y, w, h, selected, hover)
    local now = Client.now()
    local ended = A.status(e, now) == "ended"
    local alpha = ended and 0.55 or 1
    local info = e.official and A.OFFICIAL_TYPE or A.typeInfo(e.type)
    local px = x + T.space.sm + 2
    D.rect(list, px, y + T.space.sm, 3, h - 2 * T.space.sm, typeColor(e), alpha)
    px = px + 3 + T.space.sm
    local iconY = y + floor((h - 16) / 2)
    I.draw(list, info.icon, px, iconY, 16, ended and "dim" or "label")
    px = px + 16 + T.space.sm

    local status, color, sicon = statusText(e)
    local rightW = D.textW(status, "meta") + 16 + T.space.xs
    local ty = y + T.space.sm
    local titleW = w - (px - x) - rightW - T.space.md
    local title = tostring(e.title)
    if e.official then title = title .. "  [" .. tr("Official") .. "]" end
    D.text(list, D.truncate(title, titleW, "body"), px, ty, ended and "dim" or "text", "body")

    local meta = fmtWhen(e)
    if e.place and e.place ~= "" then meta = meta .. "  ·  " .. e.place end
    if not e.server then meta = meta .. "  ·  " .. tr("GoingCount", tostring(#(e.going or {}))) end
    D.text(list, D.truncate(meta, w - (px - x) - T.space.md, "meta"), px, ty + T.fontH.body + 2, "dim", "meta")

    local sx = x + w - T.space.md - rightW
    I.draw(list, sicon, sx, ty + floor((T.fontH.body - 16) / 2), 16, color)
    D.text(list, status, sx + 16 + T.space.xs, ty + floor((T.fontH.body - T.fontH.meta) / 2), color, "meta")
    local r = Client.myRsvp(e)
    if r then
        local word = tr(r == "going" and "Rsvp_YouGo" or "Rsvp_YouMaybe")
        D.text(list, word, x + w - T.space.md, ty + T.fontH.body + 2, r == "going" and "good" or "warn", "meta", "right")
    end
end

-- detalhe -------------------------------------------------------------------------------------

function W:renderNoSelection(m)
    local x, w = m.detailX, m.detailW
    D.panel(self, x, m.iy, w, m.ih, "card", "content", "border")
    I.draw(self, "calendar", x + floor((w - 24) / 2), m.iy + floor(m.ih / 3), 24, "dim")
    local lines = wrap(tr("SelectEvent"), w - 2 * T.pad, "body", 3)
    for i, l in ipairs(lines) do
        D.text(self, l, x + floor(w / 2), m.iy + floor(m.ih / 3) + 24 + T.space.sm + (i - 1) * lineH(), "dim", "body", "center")
    end
end

local function iconLine(ui, icon, text, x, y, w, color)
    I.draw(ui, icon, x, y + floor((T.fontH.body - 16) / 2), 16, "label")
    D.text(ui, D.truncate(text, w - 16 - T.space.sm, "body"), x + 16 + T.space.sm, y, color or "text", "body")
    return y + lineH() + T.space.xs
end

--- Nomes separados por virgula, quebrados em linhas; corta com "+N" se faltar espaco.
local function drawNames(ui, names, x, y, w, maxY)
    if #names == 0 then
        D.text(ui, tr("Nobody"), x, y, "dim", "body")
        return y + lineH()
    end
    local maxLines = max(1, floor((maxY - y) / lineH()))
    local lines, cur, shown = {}, "", 0
    for i, name in ipairs(names) do
        local piece = (cur == "") and name or (cur .. ", " .. name)
        if D.textW(piece, "body") <= w then
            cur = piece; shown = i
        else
            if #lines + 1 >= maxLines then break end
            lines[#lines + 1] = cur .. ","
            cur = name; shown = i
        end
    end
    if cur ~= "" then lines[#lines + 1] = cur end
    if shown < #names then
        local more = " " .. tr("AndMore", tostring(#names - shown))
        lines[#lines] = D.truncate(lines[#lines], w - D.textW(more, "body"), "body") .. more
    end
    for i, l in ipairs(lines) do D.text(ui, l, x, y + (i - 1) * lineH(), "text", "body") end
    return y + #lines * lineH()
end

function W:renderDetail(m)
    local e = self:selected()
    if not e then return end
    local x, w = m.detailX, m.detailW
    D.panel(self, x, m.iy, w, m.ih, "card", "content", "border")
    local ix, iw = x + T.pad, w - 2 * T.pad
    local y = m.iy + T.pad
    if self.backBtn:getIsVisible() then y = self.backBtn:getY() + T.btnH + T.space.sm end
    local bottom = (self.detailButtonsTop or (m.iy + m.ih)) - T.space.sm

    -- titulo + linha
    D.text(self, D.truncate(tostring(e.title), iw, "section"), ix, y, "text", "section")
    y = y + T.fontH.section + T.space.xs
    D.accentLine(self, ix, y, 32)
    y = y + T.accentLine + T.space.sm

    -- chips: tipo e oficial
    local info = e.official and A.OFFICIAL_TYPE or A.typeInfo(e.type)
    local chipH = T.snap(T.fontH.meta + 8)
    local cx = ix
    local function chip(icon, text, color)
        local cw = 16 + T.space.xs + D.textW(text, "meta") + 2 * T.space.sm
        D.fill(self, cx, y, cw, chipH, "chip", "hover")
        D.rect(self, cx, y, 3, chipH, color)
        I.draw(self, icon, cx + T.space.sm, y + floor((chipH - 16) / 2), 16, "text")
        D.text(self, text, cx + T.space.sm + 16 + T.space.xs, y + floor((chipH - T.fontH.meta) / 2), "text", "meta")
        cx = cx + cw + T.space.xs
    end
    chip(A.typeInfo(e.type).icon, typeName(e), A.typeInfo(e.type).color)
    if e.official then chip(A.OFFICIAL_TYPE.icon, tr("Official"), "accent") end
    if e.vis == "faction" then chip("lock", tr("Vis_faction"), "border") end
    y = y + chipH + T.space.sm

    -- quando / estado
    local s = localParts(e.start)
    local whenText = fmtWhen(e)
    if e.dur then whenText = whenText .. "  ·  " .. A.formatDuration(e.dur * 60)
    elseif e.finish and A.dayKey(e.finish) ~= A.dayKey(e.start) then
        local f = localParts(e.finish)
        whenText = whenText .. "  -  " .. fmtDate(f)
    end
    y = iconLine(self, "clock", whenText, ix, y, iw)
    local st, color, sicon = statusText(e)
    I.draw(self, sicon, ix, y + floor((T.fontH.body - 16) / 2), 16, color)
    D.text(self, st, ix + 16 + T.space.sm, y, color, "body")
    y = y + lineH() + T.space.xs

    -- onde
    local where = (e.place and e.place ~= "") and e.place or nil
    if e.x then
        local coords = string.format("X %d  Y %d", e.x, e.y)
        where = where and (where .. "  ·  " .. coords) or coords
    end
    if where then y = iconLine(self, "map_pin", where, ix, y, iw) end
    if e.owner then y = iconLine(self, "user", tr("Organizer", e.owner), ix, y, iw) end
    if not e.server then
        local going = #(e.going or {})
        local slots = tonumber(e.slots) or 0
        local text = slots > 0 and tr("Slots", tostring(going), tostring(slots)) or tr("SlotsFree", tostring(going))
        y = iconLine(self, "users", text, ix, y, iw, (slots > 0 and going >= slots) and "warn" or "text")
    end
    if e.server then y = iconLine(self, "megaphone", tr("ServerEvent"), ix, y, iw, "label") end

    -- descricao
    if e.desc and e.desc ~= "" and y + lineH() < bottom then
        y = y + T.space.xs
        for _, l in ipairs(wrap(e.desc, iw, "body", 3)) do
            D.text(self, l, ix, y, "label", "body")
            y = y + lineH()
        end
    end

    if e.server then return end

    -- quem vai / talvez
    local going, maybe = e.going or {}, e.maybe or {}
    local reserve = (#maybe > 0) and (T.fontH.meta + T.space.xs + lineH() + T.space.sm) or 0
    if y + T.fontH.meta + lineH() < bottom then
        y = y + T.space.sm
        D.text(self, tr("GoingList", tostring(#going)), ix, y, "label", "meta")
        y = y + T.fontH.meta + T.space.xs
        y = drawNames(self, going, ix, y, iw, bottom - reserve)
    end
    if #maybe > 0 and y + T.fontH.meta + lineH() < bottom then
        y = y + T.space.sm
        D.text(self, tr("MaybeList", tostring(#maybe)), ix, y, "label", "meta")
        y = y + T.fontH.meta + T.space.xs
        drawNames(self, maybe, ix, y, iw, bottom)
    end
end

-- formulario ----------------------------------------------------------------------------------

function W:renderForm(m)
    local rowH, colW = self:formRows(m)
    local x1, x2 = m.ix + T.pad, m.ix + T.pad + colW + T.space.lg
    local function label(text, x, yControl)
        D.text(self, text, x, yControl - T.fontH.meta - T.space.xs, "label", "meta")
    end
    label(tr("Form_Title"), x1, self.titleEntry:getY())
    label(tr("Form_PlaceName"), x2, self.placeEntry:getY())
    label(tr("Form_Desc"), x1, self.descEntry:getY())

    local function stepperText(id, text, icon)
        local s = self.steppers[id]
        local inner = s.w - 2 * T.btnH
        D.fill(self, s.x + T.btnH, s.y, inner, T.btnH, "chip", "content")
        local tx = s.x + T.btnH + floor(inner / 2)
        local ty = s.y + floor((T.btnH - T.fontH.body) / 2)
        if icon then
            local tw = 16 + T.space.xs + D.textW(text, "body")
            local left = tx - floor(tw / 2)
            I.draw(self, icon, left, s.y + floor((T.btnH - 16) / 2), 16, "label")
            D.text(self, D.truncate(text, inner - 16 - T.space.sm, "body"), left + 16 + T.space.xs, ty, "text", "body")
        else
            D.text(self, D.truncate(text, inner - T.space.sm, "body"), tx, ty, "text", "body", "center")
        end
    end

    local f = self.form
    local ti = A.TYPES[f.typeIdx]
    label(tr("Form_Type"), x1, self.steppers.type.y)
    stepperText("type", tr("Type_" .. ti.id), ti.icon)
    D.rect(self, self.steppers.type.x + T.btnH, self.steppers.type.y, 3, T.btnH, ti.color)
    label(tr("Form_Vis"), x2, self.steppers.vis.y)
    local vis = A.VISIBILITY[f.visIdx]
    stepperText("vis", tr("Vis_" .. vis), vis == "faction" and "lock" or "users")

    label(tr("Form_Day"), x1, self.steppers.day.y)
    local day = self:formDay()
    local dayText = fmtDate(day)
    if f.dayOffset == 0 then dayText = dayText .. "  (" .. tr("Today") .. ")" end
    stepperText("day", dayText, "calendar")
    label(tr("Form_Time"), x2, self.steppers.hour.y)
    stepperText("hour", string.format("%02d h", f.hour))
    stepperText("minute", string.format("%02d min", f.minute))

    label(tr("Form_Duration"), x1, self.steppers.dur.y)
    stepperText("dur", A.formatDuration(f.dur * 60), "hourglass")
    label(tr("Form_Slots"), x2, self.steppers.slots.y)
    local slots = A.SLOTS[f.slotsIdx]
    stepperText("slots", slots == 0 and tr("Slots_None") or tr("Slots_N", tostring(slots)), "users")

    -- ponto de encontro
    local py = self.formPlaceY
    label(tr("Form_MeetPoint"), x1, py)
    local fw = colW - T.pad
    D.fill(self, x1, py, fw, T.btnH, "chip", "content")
    local ty = py + floor((T.btnH - T.fontH.body) / 2)
    if f.x then
        I.draw(self, "map_pin", x1 + T.space.sm, py + floor((T.btnH - 16) / 2), 16, "good")
        D.text(self, string.format("X %d  Y %d", f.x, f.y), x1 + T.space.sm + 16 + T.space.xs, ty, "text", "body")
    else
        I.draw(self, "map_pin", x1 + T.space.sm, py + floor((T.btnH - 16) / 2), 16, "dim")
        D.text(self, D.truncate(tr("Form_NoPoint"), fw - 32, "body"), x1 + T.space.sm + 16 + T.space.xs, ty, "dim", "body")
    end

    -- dicas: horario local, limites e o motivo de nao poder criar
    local hy = self.formHintY - T.fontH.meta - T.space.xs
    D.text(self, tr("Form_LocalTime"), x1, hy, "dim", "meta")
    hy = hy + T.fontH.meta + T.space.xs
    local me = Client.me
    if Client.synced and not me.admin then
        D.text(self, tr("Form_Limits", tostring(me.active or 0), tostring(me.maxActive or 3), tostring(me.maxDays or 30)),
            x1, hy, "dim", "meta")
        hy = hy + T.fontH.meta + T.space.xs
    end
    local problem = self:formProblem()
    if problem and not self.pending then
        local by = self.createBtn:getY() + floor((self.createBtn:getHeight() - T.fontH.body) / 2)
        local maxW = self.clearBtn:getX() - x1 - T.space.md
        I.draw(self, "info", x1, by + floor((T.fontH.body - 16) / 2), 16, "warn")
        D.text(self, D.truncate(problem, maxW - 16 - T.space.sm, "body"), x1 + 16 + T.space.sm, by, "warn", "body")
    end
end

-- Abrir / fechar ------------------------------------------------------------------------------

local function create()
    local core = getCore()
    local w = min(WIN_W, core:getScreenWidth() - 40)
    local h = min(WIN_H, core:getScreenHeight() - 40)
    local inst = W:new(floor((core:getScreenWidth() - w) / 2), floor((core:getScreenHeight() - h) / 2), w, h)
    inst:initialise()
    inst:addToUIManager()
    W.instance = inst
    return inst
end

function W.toggle()
    local inst = W.instance
    if inst and inst:getIsVisible() then
        inst:setVisible(false)
        return
    end
    W.open()
end

function W.open(tab, eventId)
    local inst = W.instance or create()
    inst:setVisible(true)
    inst:bringToTop()
    Client.requestSync()
    if tab then inst:selectTab(tab) end
    if eventId then
        local e = Client.find(eventId)
        if e then
            if inst.activeTab == "calendar" then
                local t = localParts(e.start)
                inst.calYear, inst.calMonth = t.year, t.month
                inst:selectDate(eventDayKey(e))
            end
            inst:selectEvent(eventId, true)
            inst:onData()
        end
    end
    return inst
end

function W:close()
    self:setVisible(false)
end
