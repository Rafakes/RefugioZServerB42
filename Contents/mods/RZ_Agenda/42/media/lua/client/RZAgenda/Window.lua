--[[ RZAgenda/Window.lua -------------------------------------------------------------------------

    Janela da agenda (kit RZ_UIKit). Quatro abas:
      calendar  grade do mes a esquerda; a direita a lista do dia escolhido, que abre o detalhe
      upcoming  todos os eventos que ainda nao terminaram (lista) + detalhe
      mine      os que eu criei ou em que marquei Vou/Talvez + detalhe
      create    formulario de criacao

    Detalhe: tipo, quando, onde, organizador, vagas, descricao, a lista "Vao" com o nome de cada
    jogador que confirmou e a lista "Talvez"; botoes Vou / Talvez / Nao vou, Ver no mapa, Cancelar
    (dono) e, para admin, Oficial e Apagar. Eventos oficiais do REFZ07_EVE sao so leitura.

    TAMANHO: o jogador redimensiona pelo canto inferior direito (largura e altura) ou pela borda de
    baixo (altura). O minimo sai da largura real dos textos na fonte do jogador (W.needs); tamanho e
    posicao ficam em RZAgenda_Window.txt. O detalhe quebra linha e rola em vez de cortar texto.

    Caractere fora do ASCII escrito neste arquivo aparece como "?" no jogo: separador vem de tr("Sep").

    Todo texto de tela vem de getText (UI_RZAgenda_*); cores, fontes e espacos so de RZUI.T.
]]

require "RZAgenda/Shared"
require "RZAgenda/Client"
require "RZUI/Window"
require "RZUI/TabBar"
require "RZUI/Button"
require "RZUI/List"
require "RZUI/Icons"
require "ISUI/ISPanel"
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

local WIN_W, WIN_H = 880, 600     -- tamanho inicial com a fonte pequena; cresce com a fonte
local MAX_FONT_SCALE = 1.4
local SCREEN_MARGIN = 40
local STATE_FILE = "RZAgenda_Window.txt"
local BAR_W = 4                   -- barra de rolagem do detalhe
local THUMB_MIN = 24

local TABS = {
    { id = "calendar", key = "Tab_Calendar", icon = "calendar" },
    { id = "upcoming", key = "Tab_Upcoming", icon = "clock" },
    { id = "mine",     key = "Tab_Mine",     icon = "user" },
    { id = "create",   key = "Tab_Create",   icon = "plus" },
}

-- Ajudantes de texto e data -------------------------------------------------------------------

local function lineH(font) return T.fontH[font or "body"] + 2 end

local function sep() return "  " .. tr("Sep") .. "  " end

--- Quebra o texto em linhas de ate `width` px. Palavra maior que a linha e truncada.
local function wrap(text, width, font)
    local lines, cur = {}, ""
    for word in tostring(text or ""):gmatch("%S+") do
        local try = (cur == "") and word or (cur .. " " .. word)
        if D.textW(try, font) <= width then
            cur = try
        else
            if cur ~= "" then lines[#lines + 1] = cur end
            cur = D.truncate(word, width, font)
        end
    end
    if cur ~= "" then lines[#lines + 1] = cur end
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
    o.resizable = true
    o.needs = W.needs()
    local core = getCore()
    o.minimumWidth = min(o.needs.w, core:getScreenWidth() - SCREEN_MARGIN)
    o.minimumHeight = min(o.needs.h, core:getScreenHeight() - SCREEN_MARGIN)
    return o
end

--- Menores medidas em que nenhum rotulo fixo e cortado, na fonte e no idioma do jogador.
--- detail = painel da direita; left = calendario; w, h = janela inteira.
function W.needs()
    local fitW = RZUI.Button.fitWidth
    local n = {}

    -- painel da direita: os 3 botoes de presenca lado a lado; os outros podem empilhar
    local inner = fitW(tr("Rsvp_Going"), "check") + fitW(tr("Rsvp_Maybe"), "star") + fitW(tr("Rsvp_No"), "close")
        + 2 * T.space.xs
    for _, key in ipairs({ "Back", "ShowOnMap", "CancelEvent", "Admin_Official", "Admin_Unofficial", "Admin_Delete" }) do
        inner = max(inner, fitW(tr(key), "star"))
    end
    inner = max(inner, D.textW(tr("Day_Empty"), "body"))
    n.detail = max(300, inner + 2 * T.pad)

    -- calendario: cabecalho do mes e a hora inteira dentro da celula
    local month = 0
    for i = 1, 12 do month = max(month, D.textW(tr("Month_" .. i) .. " 8888", "section")) end
    n.month = month + 2 * T.space.lg
    local cell = D.textW("88:88", "meta") + 3 + 4 * T.space.xs
    n.left = max(7 * cell + 6 * T.space.xs,
        2 * (T.btnH + T.space.xs) + n.month + T.space.sm + fitW(tr("Cal_Today"), "calendar"))

    -- formulario: 2 colunas; a da direita tem os dois botoes do ponto de encontro
    local col = max(fitW(tr("Form_Here"), "figure") + T.space.sm + fitW(tr("Form_PickMap"), "map_pin"),
        D.textW(tr("Form_PlaceName"), "meta")) + T.pad
    local tabs = 0
    for _, t in ipairs(TABS) do tabs = tabs + max(72, fitW(tr(t.key), t.icon) + T.space.sm) + T.space.xs end

    local card = max(n.detail + T.space.lg + n.left, 2 * col + T.space.lg) + 2 * T.pad
    n.w = max(card, tabs) + 2 * T.padWindow

    -- altura: 6 semanas com uma linha de evento, ou o formulario inteiro
    local bar = T.snap(T.fontH.title + T.space.md)
    n.cellH = T.fontH.body + T.fontH.meta + T.space.sm
    local cal = T.btnH + T.space.md + T.fontH.meta + T.space.xs + 6 * n.cellH + 5 * T.space.xs
    local rowH = T.fontH.meta + T.space.xs + T.btnH + T.space.md
    local form = 2 * T.pad + 6 * rowH + 2 * (T.fontH.meta + T.space.xs)
        + T.space.xs + lineH() + T.space.sm + T.snap(T.btnH + 4)
    n.h = bar + 2 * T.padWindow + T.btnH + 2 * T.pad + max(cal, form)
    return n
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
    local n = self.needs
    m.detailW = max(n.detail, min(floor(m.iw * 0.38), m.iw - T.space.lg - n.left))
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

-- Detalhe rolavel -----------------------------------------------------------------------------
-- Filho com recorte proprio (como RZUI.List): o texto nunca passa por baixo dos botoes.

local Detail = ISPanel:derive("RZAgenda_Detail")

function Detail:new(owner)
    local o = ISPanel.new(self, 0, 0, 10, 10)
    o.background = false
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.owner = owner
    o.scroll, o.contentH = 0, 0
    return o
end

function Detail:maxScroll() return max(0, self.contentH - self.height) end

function Detail:setScroll(px) self.scroll = max(0, min(px, self:maxScroll())) end

function Detail:thumb()
    local maxS = self:maxScroll()
    if maxS <= 0 then return nil end
    local h = min(self.height, max(THUMB_MIN, floor(self.height * self.height / self.contentH)))
    return floor((self.height - h) * self.scroll / maxS), h
end

function Detail:onMouseWheel(del)
    self:setScroll(self.scroll + del * lineH() * 2)
    return true
end

function Detail:onMouseDown(x, y)
    local ty, th = self:thumb()
    if ty and x >= self.width - 3 * BAR_W then
        if y >= ty and y < ty + th then
            self.drag = { mouse = y, scroll = self.scroll }
        else
            self:setScroll(self.scroll + (y < ty and -self.height or self.height))
        end
    end
    return true
end

function Detail:dragTo()
    local d = self.drag
    if not d then return end
    local _, th = self:thumb()
    if not th or th >= self.height then return end
    self:setScroll(d.scroll + (self:getMouseY() - d.mouse) / (self.height - th) * self:maxScroll())
end

function Detail:onMouseMove() self:dragTo() end
function Detail:onMouseMoveOutside() self:dragTo() end
function Detail:onMouseUp() self.drag = nil end
function Detail:onMouseUpOutside() self.drag = nil end

function Detail:render()
    local e = self.owner:selected()
    if not e or self.height <= 0 then return end
    if self.eventId ~= e.id then self.eventId, self.scroll = e.id, 0 end
    self:setStencilRect(0, 0, self.width, self.height)
    local top = -floor(self.scroll)
    self.contentH = self.owner:drawDetail(self, e, top, self.width - 3 * BAR_W) - top
    self:clearStencilRect()
    self:setScroll(self.scroll)     -- o conteudo ou a altura podem ter encolhido
    local ty, th = self:thumb()
    if ty then
        D.fill(self, self.width - BAR_W, ty, BAR_W, th, "chip", (self.drag or self:isMouseOver()) and "label" or "border")
    end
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
    self.detailView = Detail:new(self)
    self.detailView:initialise()
    self:addChild(self.detailView)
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
    self.layoutW, self.layoutH = self.width, self.height
    place(self.tabBar, m.cx, m.cy, m.cw)

    -- calendario
    local monthW = self.needs.month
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

    -- detalhe (os botoes do rodape sao posicionados em refreshWidgets, conforme os visiveis)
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
    if onList then
        self.mainList:setEmptyText(D.truncate(tr(tab == "mine" and "Mine_Empty" or "Upcoming_Empty"),
            self.mainList:getWidth() - 2 * T.space.sm, "body"))
    end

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

    self.officialBtn:setVisible(admin); self.deleteBtn:setVisible(admin)
    self.mapBtn:setVisible(showDetail and e.x ~= nil and A.Map ~= nil)
    self.cancelBtn:setVisible(mine and not ended)
    for _, b in ipairs({ self.goBtn, self.maybeBtn, self.noBtn }) do b:setVisible(editable and not ended) end
    if editable then
        self.officialBtn.title = e.official and tr("Admin_Unofficial") or tr("Admin_Official")
        self.officialBtn:setIcon(e.official and "star_o" or "star")
    end

    -- Botoes de baixo para cima. Cada linha divide a sobra entre os botoes visiveis; se os textos
    -- nao couberem lado a lado, um botao por linha.
    local bx, inner = m.detailX + T.pad, m.detailW - 2 * T.pad
    local by = m.iy + m.ih - T.pad - T.btnH
    local function row(buttons)
        local shown, total = {}, -T.space.xs
        for _, b in ipairs(buttons) do
            if b:getIsVisible() then
                shown[#shown + 1] = b
                total = total + RZUI.Button.fitWidth(b.title, b.iconName) + T.space.xs
            end
        end
        if #shown == 0 then return end
        if total <= inner then
            local extra, x = floor((inner - total) / #shown), bx
            for i, b in ipairs(shown) do
                local bw = RZUI.Button.fitWidth(b.title, b.iconName) + extra
                if i == #shown then bw = bx + inner - x end
                place(b, x, by, bw)
                x = x + bw + T.space.xs
            end
            by = by - T.btnH - T.space.xs
        else
            for i = #shown, 1, -1 do
                place(shown[i], bx, by, inner)
                by = by - T.btnH - T.space.xs
            end
        end
    end
    row({ self.officialBtn, self.deleteBtn })
    row({ self.mapBtn, self.cancelBtn })
    row({ self.goBtn, self.maybeBtn, self.noBtn })

    self.detailView:setVisible(showDetail)
    local top = m.iy + T.pad
    if onCal then top = self.backBtn:getY() + T.btnH + T.space.sm end
    place(self.detailView, bx, top, m.detailW - T.pad - T.space.xs, max(0, by + T.btnH - T.space.sm - top))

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
    if self.width ~= self.layoutW or self.height ~= self.layoutH then
        self:applyLayout()
        self:refreshWidgets()
    end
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
    if self._tick % 15 == 0 then
        self:refreshWidgets()
        self:saveState()
    end
end

function W:render()
    RZUI.Window.render(self)
    if self.isCollapsed or not self.resizable then return end
    -- alca do canto: triangulo de pontos (a area de arrastar e o ISResizeWidget do jogo)
    for i = 0, 2 do
        for j = 0, 2 - i do
            D.rect(self, self.width - 7 - i * 4, self.height - 7 - j * 4, 2, 2, "label")
        end
    end
end

-- calendario ----------------------------------------------------------------------------------

function W:renderCalendar(m)
    D.text(self, tr("Month_" .. tostring(self.calMonth)) .. " " .. tostring(self.calYear),
        self.calMonthX + floor(self.calMonthW / 2), m.iy + floor((T.btnH - T.fontH.section) / 2), "text", "section", "center")

    local gridX, gridW = m.ix, m.leftW
    local headerY = m.iy + T.btnH + T.space.md
    local gridY = headerY + T.fontH.meta + T.space.xs
    local first, days = weekdayOfFirst(self.calYear, self.calMonth), daysInMonth(self.calYear, self.calMonth)
    local cols, gap = 7, T.space.xs
    local rows = max(5, math.ceil((first - 1 + days) / cols))
    local cellW = floor((gridW - gap * (cols - 1)) / cols)
    local cellH = max(T.fontH.body + T.space.sm, floor((m.iy + m.ih - gridY - gap * (rows - 1)) / rows))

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
    local chipTop = 2 + T.fontH.body + 2
    local chipH = min(T.snap(T.fontH.meta + 2), cellH - chipTop - 2)
    self.calHits = {}
    for day = 1, days do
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
        D.text(self, tostring(day), x + T.space.sm, y + 2, (evs or key == todayKey) and "text" or "label", "body")
        if evs then
            local top = y + chipTop
            local fitN = max(1, floor((y + cellH - top) / (chipH + 2)))
            local shown = (#evs > fitN) and (fitN - 1) or #evs
            local cx, cw = x + T.space.xs, cellW - 2 * T.space.xs
            for i = 1, shown do
                local e = evs[i]
                local cy = top + (i - 1) * (chipH + 2)
                local alpha = A.status(e, now) == "ended" and 0.45 or 1
                D.fill(self, cx, cy, cw, chipH, "chip", "hover", 0.85 * alpha)
                D.rect(self, cx, cy, 3, chipH, typeColor(e), alpha)
                -- celula estreita: so a hora, inteira, em vez de "21:0..."
                local clock, room = fmtClock(localParts(e.start)), cw - 3 - 2 * T.space.xs
                local label = clock .. " " .. tostring(e.title)
                if D.textW(clock .. " MMM...", "meta") > room then label = clock end
                D.text(self, D.truncate(label, room, "meta"), cx + 3 + T.space.xs,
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
    if e.place and e.place ~= "" then meta = meta .. sep() .. e.place end
    if not e.server then meta = meta .. sep() .. tr("GoingCount", tostring(#(e.going or {}))) end
    local r = Client.myRsvp(e)
    local word = r and tr(r == "going" and "Rsvp_YouGo" or "Rsvp_YouMaybe") or nil
    local wordW = word and (D.textW(word, "meta") + T.space.sm) or 0
    D.text(list, D.truncate(meta, w - (px - x) - T.space.md - wordW, "meta"), px, ty + T.fontH.body + 2, "dim", "meta")

    local sx = x + w - T.space.md - rightW
    I.draw(list, sicon, sx, ty + floor((T.fontH.body - 16) / 2), 16, color)
    D.text(list, status, sx + 16 + T.space.xs, ty + floor((T.fontH.body - T.fontH.meta) / 2), color, "meta")
    if word then
        D.text(list, word, x + w - T.space.md, ty + T.fontH.body + 2, r == "going" and "good" or "warn", "meta", "right")
    end
end

-- detalhe -------------------------------------------------------------------------------------

function W:renderNoSelection(m)
    local x, w = m.detailX, m.detailW
    D.panel(self, x, m.iy, w, m.ih, "card", "content", "border")
    I.draw(self, "calendar", x + floor((w - 24) / 2), m.iy + floor(m.ih / 3), 24, "dim")
    local lines = wrap(tr("SelectEvent"), w - 2 * T.pad, "body")
    for i, l in ipairs(lines) do
        D.text(self, l, x + floor(w / 2), m.iy + floor(m.ih / 3) + 24 + T.space.sm + (i - 1) * lineH(), "dim", "body", "center")
    end
end

--- Linhas de texto; devolve o y seguinte.
local function drawLines(ui, lines, x, y, color, font)
    for _, l in ipairs(lines) do
        D.text(ui, l, x, y, color, font)
        y = y + lineH(font)
    end
    return y
end

--- Icone + texto, quebrado em quantas linhas precisar.
local function iconLine(ui, icon, text, x, y, w, color, iconColor)
    I.draw(ui, icon, x, y + floor((T.fontH.body - 16) / 2), 16, iconColor or "label")
    local tx = 16 + T.space.sm
    return drawLines(ui, wrap(text, w - tx, "body"), x + tx, y, color or "text", "body") + T.space.xs
end

function W:renderDetail(m)
    if not self:selected() then return end
    D.panel(self, m.detailX, m.iy, m.detailW, m.ih, "card", "content", "border")
end

--- Conteudo do detalhe em `ui` (Detail) a partir de `y`, com `w` px de texto. Devolve o y final.
function W:drawDetail(ui, e, y, w)
    -- titulo + linha
    y = drawLines(ui, wrap(e.title, w, "section"), 0, y, "text", "section") + T.space.xs
    D.accentLine(ui, 0, y, 32)
    y = y + T.accentLine + T.space.sm

    -- chips: tipo, oficial e faccao
    local chipH = T.snap(T.fontH.meta + 8)
    local cx = 0
    local function chip(icon, text, color)
        local cw = 16 + T.space.xs + D.textW(text, "meta") + 2 * T.space.sm
        if cx > 0 and cx + cw > w then
            cx = 0
            y = y + chipH + T.space.xs
        end
        D.fill(ui, cx, y, cw, chipH, "chip", "hover")
        D.rect(ui, cx, y, 3, chipH, color)
        I.draw(ui, icon, cx + T.space.sm, y + floor((chipH - 16) / 2), 16, "text")
        D.text(ui, text, cx + T.space.sm + 16 + T.space.xs, y + floor((chipH - T.fontH.meta) / 2), "text", "meta")
        cx = cx + cw + T.space.xs
    end
    chip(A.typeInfo(e.type).icon, typeName(e), A.typeInfo(e.type).color)
    if e.official then chip(A.OFFICIAL_TYPE.icon, tr("Official"), "accent") end
    if e.vis == "faction" then chip("lock", tr("Vis_faction"), "border") end
    y = y + chipH + T.space.sm

    -- quando / estado
    local whenText = fmtWhen(e)
    if e.dur then whenText = whenText .. sep() .. A.formatDuration(e.dur * 60)
    elseif e.finish and A.dayKey(e.finish) ~= A.dayKey(e.start) then
        whenText = whenText .. "  -  " .. fmtDate(localParts(e.finish))
    end
    y = iconLine(ui, "calendar", whenText, 0, y, w)
    local st, color, sicon = statusText(e)
    y = iconLine(ui, sicon, st, 0, y, w, color, color)

    -- onde
    local where = (e.place and e.place ~= "") and e.place or nil
    local coords = e.x and string.format("X %d  Y %d", e.x, e.y) or nil
    if where then y = iconLine(ui, "map_pin", where, 0, y, w) end
    if coords then y = iconLine(ui, where and "crosshair" or "map_pin", coords, 0, y, w, where and "label" or "text") end
    if e.owner then y = iconLine(ui, "user", tr("Organizer", e.owner), 0, y, w) end
    if not e.server then
        local going = #(e.going or {})
        local slots = tonumber(e.slots) or 0
        local text = slots > 0 and tr("Slots", tostring(going), tostring(slots)) or tr("SlotsFree", tostring(going))
        y = iconLine(ui, "users", text, 0, y, w, (slots > 0 and going >= slots) and "warn" or "text")
    end
    if e.server then y = iconLine(ui, "megaphone", tr("ServerEvent"), 0, y, w, "label") end

    -- descricao
    if e.desc and e.desc ~= "" then
        y = drawLines(ui, wrap(e.desc, w, "body"), 0, y + T.space.xs, "label", "body")
    end
    if e.server then return y end

    -- quem vai / talvez
    local function people(key, names)
        y = y + T.space.sm
        D.text(ui, tr(key, tostring(#names)), 0, y, "label", "meta")
        y = y + T.fontH.meta + T.space.xs
        if #names == 0 then
            y = drawLines(ui, { tr("Nobody") }, 0, y, "dim", "body")
        else
            y = drawLines(ui, wrap(table.concat(names, ", "), w, "body"), 0, y, "text", "body")
        end
    end
    people("GoingList", e.going or {})
    if #(e.maybe or {}) > 0 then people("MaybeList", e.maybe) end
    return y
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
    local warnY = self.createBtn:getY() - T.space.sm - lineH()
    local function hint(text)     -- tela baixa demais: a dica some em vez de ficar sob o aviso
        if hy + T.fontH.meta > warnY then return end
        D.text(self, D.truncate(text, m.iw - 2 * T.pad, "meta"), x1, hy, "dim", "meta")
        hy = hy + T.fontH.meta + T.space.xs
    end
    hint(tr("Form_LocalTime"))
    local me = Client.me
    if Client.synced and not me.admin then
        hint(tr("Form_Limits", tostring(me.active or 0), tostring(me.maxActive or 3), tostring(me.maxDays or 30)))
    end
    local problem = self:formProblem()
    if problem and not self.pending then
        -- linha propria, acima dos botoes: nunca divide espaco com as dicas nem com "Limpar"
        local by = warnY
        local maxW = m.iw - 2 * T.pad
        I.draw(self, "info", x1, by + floor((T.fontH.body - 16) / 2), 16, "warn")
        D.text(self, D.truncate(problem, maxW - 16 - T.space.sm, "body"), x1 + 16 + T.space.sm, by, "warn", "body")
    end
end

-- Abrir / fechar ------------------------------------------------------------------------------

--- "x y largura altura" da ultima vez, ou nil.
local function loadState()
    if not getFileReader then return nil end
    local st
    local ok, err = pcall(function()
        local f = getFileReader(STATE_FILE, false)
        if not f then return end
        local x, y, w, h = tostring(f:readLine() or ""):match("^(%-?%d+) (%-?%d+) (%d+) (%d+)")
        f:close()
        if x then st = { x = tonumber(x), y = tonumber(y), w = tonumber(w), h = tonumber(h) } end
    end)
    if not ok then print("[RZAgenda] erro ao ler o tamanho da janela (" .. tostring(err) .. ")") end
    return st
end

local function stateLine(win)
    return string.format("%d %d %d %d", floor(win:getX()), floor(win:getY()), floor(win.width), floor(win.height))
end

--- Grava tamanho e posicao so quando mudaram e o jogador ja soltou o mouse.
function W:saveState()
    if not getFileWriter or self.moving then return end
    local a, b = self.resizeWidget, self.resizeWidget2
    if (a and a.resizing) or (b and b.resizing) then return end
    local line = stateLine(self)
    if line == self.savedState then return end
    self.savedState = line
    local ok, err = pcall(function()
        local f = getFileWriter(STATE_FILE, true, false)
        if not f then return end
        f:write(line .. "\n")
        f:close()
    end)
    if not ok then print("[RZAgenda] erro ao gravar o tamanho da janela (" .. tostring(err) .. ")") end
end

local function create()
    local core = getCore()
    local sw, sh = core:getScreenWidth(), core:getScreenHeight()
    local scale = max(1, min(MAX_FONT_SCALE, T.fontH.body / 16))
    local st = loadState() or {}
    local inst = W:new(0, 0, WIN_W, WIN_H)
    local w = max(inst.minimumWidth, min(st.w or floor(WIN_W * scale), sw - SCREEN_MARGIN))
    local h = max(inst.minimumHeight, min(st.h or floor(WIN_H * scale), sh - SCREEN_MARGIN))
    inst:setWidth(w); inst:setHeight(h)
    inst:setX(max(0, min(st.x or floor((sw - w) / 2), sw - w)))
    inst:setY(max(0, min(st.y or floor((sh - h) / 2), sh - h)))
    inst.savedState = stateLine(inst)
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
    self:saveState()
    self:setVisible(false)
end
