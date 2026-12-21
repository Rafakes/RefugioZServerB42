-- NPCZ Events, client: the admin window -- event spots and the scheduler.
--
-- Staff only (the server checks every command again). Opened from the NPCs
-- panel ("Eventos") or the ground menu (NPCZ (admin) > Evento de NPCs > Gerenciar).
-- Three sections, top to bottom:
--   * the scheduler: system and automatic events on or off, events running
--     out of the maximum, when the next automatic one starts (or why it
--     does not), the rules; pause/resume, "next one now";
--   * the marked spots: mark where I stand, start an event at one, rename,
--     remove (double-click a spot = start an event there, with a confirmation);
--   * the events going on: end one, or sweep everything.
-- Everything comes from one server answer, evAdmin (NPCZ_30_Events), sent
-- again after every command; the window also asks every few seconds while
-- it is open.
--
-- Look: the Refugio Z kit (RZ_UIKit), like the NPCs panel (NPCZ_25_RosterUI,
-- whose helpers it shares). Destructive buttons are "danger", the rest neutral.
-- Without the kit (a soft dependency) this file stands down; everything that
-- calls into it already checks that NPCZ.EventsAdmin exists.

if isServer() and not isClient() then return end

local UI = NPCZ and NPCZ.RosterUI
if not (RZUI and RZUI.Window and RZUI.Button and RZUI.List and UI and UI.URGENCY) then return end

NPCZ.EventsAdmin = NPCZ.EventsAdmin or {}

local A = NPCZ.EventsAdmin
local E = NPCZ.Events
local C = NPCZ.Client
local T = RZUI.T
local D = RZUI.Draw

-- ------------------------------------------------------------ constants

local PAD = T.padWindow
local CARD_PAD = T.pad
local GAP = T.space.md

local FH_BODY = T.fontH.body
local FH_META = T.fontH.meta
local FH_TITLE = T.fontH.title

local function up4(n) return math.ceil(n / 4) * 4 end
local function textW(font, text) return D.textW(text, font) end
local function buttonW(text, icon) return up4(textW("body", text) + 24 + (icon and 20 or 0)) end

-- Wide enough for the five spot buttons in ONE row (icons and a bigger font included).
local WIN_W = math.max(688, 2 * PAD + 4 * 8 + buttonW("Marcar onde estou", "map_pin")
    + buttonW("Iniciar evento aqui", "chevron_right") + buttonW("Renomear", "edit")
    + buttonW("Dificuldade...", "sort") + buttonW("Remover", "trash"))

local BTN_H = math.max(T.btnH, up4(FH_BODY + 10))
local LINE_H = FH_BODY + 4
local ROW_H = up4(FH_BODY + FH_META + 16)
local SPOT_ROWS = 6     -- at most; fewer on a short screen (see NPCZ_EventsAdminWindow:new)
local MIN_SPOT_ROWS = 3
local EVENT_ROWS = 3
local ASK_EVERY_MS = 5000

local STATUS_LABELS = { "Sistema", "Automatico", "Ativos", "Proximo evento", "Regras" }
local LABEL_W = 0
for index = 1, #STATUS_LABELS do LABEL_W = math.max(LABEL_W, textW("body", STATUS_LABELS[index])) end
LABEL_W = up4(LABEL_W + GAP)
local STATUS_H = CARD_PAD + LINE_H * #STATUS_LABELS + GAP + BTN_H + CARD_PAD

local function state() return E.admin end

local function tierName(index)
    local tier = E.tier(index)
    return tier and tier.name or "?"
end

-- A spot's tier as the admin reads it: fixed, or random (the default).
local function spotTierName(spot)
    local tier = E.tier(tonumber(spot and spot.tier) or 0)
    return tier and tier.name or "Aleatoria"
end

local function me()
    return getSpecificPlayer and getSpecificPlayer(0) or nil
end

local function distanceTo(x, y)
    local player = me()
    local px, py = player and NPCZ.invoke(player, "getX"), player and NPCZ.invoke(player, "getY")
    if px == nil or x == nil then return nil end
    return math.floor(math.sqrt(NPCZ.distance2(px, py, x, y)))
end

-- -------------------------------------------------------------- scheduler

-- The line that says when the next automatic event starts, or why none will
-- (text, state colour name).
local function nextText(status, spotCount)
    if not status.enabled then return "sistema de eventos desligado no sandbox", "bad" end
    if not status.auto then return "eventos automaticos desligados no sandbox", "dim" end
    if status.paused then return "pausado pela administracao", "warn" end
    if spotCount == 0 then return "nenhum local marcado", "warn" end
    if (status.active or 0) >= (status.max or 0) then return "limite de eventos ativos atingido", "dim" end
    if (status.freeSpots or 0) == 0 then return "todos os locais estao com evento", "dim" end
    if (status.readySpots or 0) == 0 then return "aguardando um local livre, sem jogadores nem safehouse por perto", "dim" end
    local minutes = tonumber(status.nextIn) or 0
    if minutes <= 0 then return "iniciando agora...", "good" end
    if minutes >= 60 then
        return "em " .. math.floor(minutes / 60) .. " h " .. (minutes % 60) .. " min", "text"
    end
    return "em " .. minutes .. " min", "text"
end

NPCZ_EventsAdminStatus = ISPanel:derive("NPCZ_EventsAdminStatus")

function NPCZ_EventsAdminStatus:new(x, y, w, h, window)
    local o = ISPanel.new(self, x, y, w, h)
    o.window = window
    o.background = false
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    return o
end

function NPCZ_EventsAdminStatus:createChildren()
    ISPanel.createChildren(self)
    local y = self.height - CARD_PAD - BTN_H
    local pauseW = math.max(buttonW("Pausar automatico", "clock"), buttonW("Retomar automatico", "clock"))
    self.pauseBtn = RZUI.Button:new(CARD_PAD, y, pauseW, BTN_H, "Pausar automatico", self.window,
        NPCZ_EventsAdminWindow.onPause, { icon = "clock" })
    self.nowBtn = RZUI.Button:new(CARD_PAD + pauseW + 8, y, buttonW("Proximo agora", "chevron_right"), BTN_H,
        "Proximo agora", self.window, NPCZ_EventsAdminWindow.onNow, { icon = "chevron_right" })
    local refreshW = buttonW("Atualizar", "refresh")
    self.refreshBtn = RZUI.Button:new(self.width - CARD_PAD - refreshW, y, refreshW, BTN_H, "Atualizar",
        self.window, NPCZ_EventsAdminWindow.onRefresh, { icon = "refresh" })
    for _, button in ipairs({ self.pauseBtn, self.nowBtn, self.refreshBtn }) do
        button:initialise()
        button:instantiate()
        self:addChild(button)
    end
    self.nowBtn.tooltip = "Pula o cooldown: o proximo evento automatico comeca assim que houver vaga e local livre."
end

local function statusLine(panel, label, value, y, color)
    D.text(panel, label, CARD_PAD, y, "label", "body")
    D.text(panel, D.truncate(value, panel.width - CARD_PAD * 2 - LABEL_W, "body"), CARD_PAD + LABEL_W, y,
        color or "text", "body")
    return y + LINE_H
end

-- The card goes in prerender: render runs AFTER the children, and would paint over the buttons.
function NPCZ_EventsAdminStatus:prerender()
    D.fill(self, 0, 0, self.width, self.height, "card", "card")
    D.outline(self, 0, 0, self.width, self.height, "card", "border")
end

function NPCZ_EventsAdminStatus:render()
    local data = state()
    local y = CARD_PAD
    if data == nil then
        D.text(self, "Carregando...", CARD_PAD, y, "dim", "body")
        self.pauseBtn:setEnable(false)
        self.nowBtn:setEnable(false)
        return
    end
    local status = data.status or {}
    local spotCount = #(data.spots or {})

    y = statusLine(self, "Sistema", status.enabled and "ligado" or "desligado no sandbox",
        y, status.enabled and "good" or "bad")
    local autoText, autoCol = "ligado", "good"
    if not status.auto then
        autoText, autoCol = "desligado no sandbox", "dim"
    elseif status.paused then
        autoText, autoCol = "pausado", "warn"
    end
    y = statusLine(self, "Automatico", autoText, y, autoCol)
    y = statusLine(self, "Ativos", tostring(status.active or 0) .. " de " .. tostring(status.max or 0)
        .. "   (" .. spotCount .. " local(is), " .. tostring(status.freeSpots or 0) .. " livre(s))", y)
    local text, color = nextText(status, spotCount)
    y = statusLine(self, "Proximo evento", text, y, color)
    statusLine(self, "Regras", "cooldown " .. tostring(status.cooldown or "?") .. " min, duracao "
        .. tostring(status.duration or "?") .. " h (tempo real)", y, "label")

    self.pauseBtn:setTitle(status.paused and "Retomar automatico" or "Pausar automatico")
    self.pauseBtn:setEnable(status.auto == true)
    self.nowBtn:setEnable(status.enabled == true and status.auto == true and not status.paused)
end

-- ------------------------------------------------------------------ lists

-- Two lines per row: the main text and, right-aligned, a coloured tag; the
-- meta line below in the small font.
local function drawTwoLine(list, x, y, w, main, tag, tagColor, meta)
    local tagW = tag and (textW("body", tag) + 8) or 0
    D.text(list, D.truncate(main, w - 16 - tagW - 8, "body"), x + 10, y + 8, "text", "body")
    if tag then
        D.text(list, tag, x + w - 8, y + 8, tagColor, "body", "right")
    end
    D.text(list, D.truncate(meta, w - 20, "meta"), x + 10, y + 8 + FH_BODY, "label", "meta")
end

local function drawSpotRow(list, spot, index, x, y, w, h, selected, hover)
    local where = tostring(spot.x) .. ", " .. tostring(spot.y) .. (tonumber(spot.z) and spot.z > 0 and (", andar " .. spot.z) or "")
    local distance = distanceTo(spot.x, spot.y)
    local meta = where .. "   " .. tostring(spot.n or 0) .. " posicoes"
    if distance then meta = meta .. "   a " .. distance .. " m" end
    if spot.by then meta = meta .. "   por " .. tostring(spot.by) end
    local tag, tagColor = "livre", "dim"
    if spot.safehouse then tag, tagColor = "safehouse", "bad" end
    if spot.event then tag, tagColor = "evento " .. tostring(spot.event), "warn" end
    local main = tostring(spot.name or spot.id) .. "  -  " .. spotTierName(spot)
    drawTwoLine(list, x, y, w, main, tag, tagColor, meta)
end

local function drawEventRow(list, ev, index, x, y, w, h, selected, hover)
    local main = tostring(ev.id) .. " - " .. tierName(ev.tier)
    local tag = tostring(ev.n or 0) .. "/" .. tostring(ev.total or 0) .. " vivos"
    local meta = (ev.spot and ("local " .. ev.spot) or (tostring(ev.x) .. ", " .. tostring(ev.y)))
    local left = E.timeLeftText and E.timeLeftText(ev.left)
    if left then meta = meta .. "   restam " .. left end
    if ev.by then meta = meta .. "   por " .. tostring(ev.by) end
    drawTwoLine(list, x, y, w, main, tag, (ev.n or 0) > 0 and "good" or "dim", meta)
end

-- ----------------------------------------------------------------- window

NPCZ_EventsAdminWindow = RZUI.Window:derive("NPCZ_EventsAdminWindow")

local function sectionH(rows) return FH_TITLE + 8 + ROW_H * rows + 8 + BTN_H end

function NPCZ_EventsAdminWindow:new(x, y)
    local o = RZUI.Window.new(self, x, y, WIN_W, 100, "Eventos de NPC")
    -- As many spot rows as the screen allows: a short screen gets a shorter list
    -- instead of a window that runs off its edge.
    local room = getCore():getScreenHeight() - 32
    o.spotRows = SPOT_ROWS
    local function wanted() return o:titleBarHeight() + PAD + STATUS_H + GAP + sectionH(o.spotRows) + GAP + sectionH(EVENT_ROWS) + PAD end
    while o.spotRows > MIN_SPOT_ROWS and wanted() > room do o.spotRows = o.spotRows - 1 end
    o.height = math.min(wanted(), room)
    o.askedAt = -1e12
    o.shownAt = nil
    return o
end

function NPCZ_EventsAdminWindow:addButton(x, y, text, handler, tooltip, opts)
    local button = RZUI.Button:new(x, y, buttonW(text, opts and opts.icon), BTN_H, text, self, handler, opts)
    button:initialise()
    button:instantiate()
    button.tooltip = tooltip
    self:addChild(button)
    return button, x + button.width + 8
end

local function makeList(x, y, w, h, renderer, emptyText, target, onDouble)
    local list = RZUI.List:new(x, y, w, h)
    list:setBackground("content")
    list.rowH = ROW_H
    list:setRowRenderer(renderer)
    list:setEmptyText(emptyText)
    if onDouble then list:setOnDoubleClick(target, onDouble) end
    return list
end

function NPCZ_EventsAdminWindow:createChildren()
    RZUI.Window.createChildren(self)
    local innerW = self.width - PAD * 2
    local y = self:titleBarHeight() + PAD

    self.status = NPCZ_EventsAdminStatus:new(PAD, y, innerW, STATUS_H, self)
    self.status:initialise()
    self:addChild(self.status)
    y = y + STATUS_H + GAP

    -- Spots.
    self.spotsTitleY = y
    y = y + FH_TITLE + 8
    local spotsH = ROW_H * self.spotRows
    self.spots = makeList(PAD, y, innerW, spotsH, drawSpotRow,
        "Nenhum local. Use \"Marcar onde estou\" ou o menu de contexto no chao.", self,
        NPCZ_EventsAdminWindow.onStartSpot)
    self:addChild(self.spots)
    y = y + spotsH + 8
    local x = PAD
    self.markBtn, x = self:addButton(x, y, "Marcar onde estou", NPCZ_EventsAdminWindow.onMark,
        "Marca um local de evento onde voce esta (as posicoes dos NPCs sao calculadas agora, com o chao carregado).",
        { icon = "map_pin", kind = "primary" })
    self.startBtn, x = self:addButton(x, y, "Iniciar evento aqui", NPCZ_EventsAdminWindow.onStartSpot,
        "Inicia agora um evento de dificuldade aleatoria no local selecionado (respeita o maximo de eventos). Duplo clique na linha faz o mesmo.",
        { icon = "chevron_right" })
    self.renameBtn, x = self:addButton(x, y, "Renomear", NPCZ_EventsAdminWindow.onRename, nil, { icon = "edit" })
    self.tierBtn, x = self:addButton(x, y, "Dificuldade...", NPCZ_EventsAdminWindow.onTier,
        "A dificuldade dos eventos neste local: aleatoria (padrao) ou sempre a mesma.", { icon = "sort" })
    self.removeBtn = self:addButton(x, y, "Remover", NPCZ_EventsAdminWindow.onRemove,
        "Remove o local. Um evento que ja esta nele continua ate terminar.", { icon = "trash", kind = "danger" })
    y = y + BTN_H + GAP

    -- Events going on.
    self.eventsTitleY = y
    y = y + FH_TITLE + 8
    local eventsH = ROW_H * EVENT_ROWS
    self.events = makeList(PAD, y, innerW, eventsH, drawEventRow, "Nenhum evento acontecendo.")
    self:addChild(self.events)
    y = y + eventsH + 8
    x = PAD
    self.stopBtn, x = self:addButton(x, y, "Encerrar evento", NPCZ_EventsAdminWindow.onStop,
        "Os NPCs que restam vao embora sem deixar nada. Conta como fim de evento: o cooldown recomeca.",
        { icon = "close", kind = "danger" })
    local clearW = buttonW("Limpar tudo (forcar)", "trash")
    self.clearBtn = RZUI.Button:new(self.width - PAD - clearW, y, clearW, BTN_H, "Limpar tudo (forcar)", self,
        NPCZ_EventsAdminWindow.onClear, { icon = "trash", kind = "danger" })
    self.clearBtn:initialise()
    self.clearBtn:instantiate()
    self.clearBtn.tooltip = "Apaga todos os eventos e todo NPC de evento (inclusive orfaos). Use quando algo ficar preso."
    self:addChild(self.clearBtn)
end

-- The lists follow the last answer; the selection is kept by id.
local function refill(list, rows, keepId)
    rows = rows or {}
    local keep = nil
    for index, row in ipairs(rows) do
        if keepId ~= nil and tostring(row.id) == tostring(keepId) then keep = index end
    end
    list:setItems(rows, true)
    list:setSelected(keep or (#rows > 0 and 1 or nil), true)
end

local function selectedRow(list)
    return (list:getSelected())
end

function NPCZ_EventsAdminWindow:rebuild()
    local data = state()
    if data == nil or self.shownAt == E.adminAt then return end
    self.shownAt = E.adminAt
    local spot = selectedRow(self.spots)
    local ev = selectedRow(self.events)
    refill(self.spots, data.spots, spot and spot.id)
    refill(self.events, data.events, ev and ev.id)
end

function NPCZ_EventsAdminWindow:ask(force)
    local now = NPCZ.msNow()
    if not force and now - self.askedAt < ASK_EVERY_MS and now >= self.askedAt then return end
    self.askedAt = now
    C.send("evAdmin", {})
end

function NPCZ_EventsAdminWindow:update()
    RZUI.Window.update(self)
    self:ask(false)
    self:rebuild()
    local data = state()
    local enabled = data ~= nil and data.status and data.status.enabled == true
    local spot = selectedRow(self.spots)
    local ev = selectedRow(self.events)
    self.markBtn:setEnable(enabled)
    self.startBtn:setEnable(enabled and spot ~= nil and spot.event == nil)
    self.renameBtn:setEnable(spot ~= nil)
    self.tierBtn:setEnable(spot ~= nil)
    self.removeBtn:setEnable(spot ~= nil)
    self.stopBtn:setEnable(ev ~= nil)
end

function NPCZ_EventsAdminWindow:render()
    RZUI.Window.render(self)
    if self.isCollapsed then return end
    local data = state() or {}
    D.text(self, "Locais de evento (" .. #(data.spots or {}) .. ")", PAD, self.spotsTitleY, "text", "title")
    D.text(self, "Eventos ativos (" .. #(data.events or {}) .. ")", PAD, self.eventsTitleY, "text", "title")
end

-- --------------------------------------------------------------- actions

function NPCZ_EventsAdminWindow:onRefresh() self:ask(true) end

function NPCZ_EventsAdminWindow:onPause()
    local status = state() and state().status or {}
    C.send("evAutoPause", { paused = not status.paused })
end

function NPCZ_EventsAdminWindow:onNow()
    C.send("evAutoNow", {})
end

function NPCZ_EventsAdminWindow:onMark()
    local player = me()
    if player == nil then return end
    E.markSpot(NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY"), NPCZ.invoke(player, "getZ") or 0)
end

function NPCZ_EventsAdminWindow:onStartSpot()
    local spot = selectedRow(self.spots)
    if spot == nil then return end
    -- A spot that already has an event cannot start another (the button is off for it too).
    if spot.event ~= nil then
        UI.toast("Este local ja tem um evento em andamento.", "warn")
        return
    end
    C.confirm("Iniciar um evento (" .. spotTierName(spot) .. ") em \"" .. tostring(spot.name) .. "\" agora?\n\nTodos os jogadores serao alertados.", function()
        C.send("evSpotStart", { id = spot.id })
    end)
end

function NPCZ_EventsAdminWindow:onRename()
    local spot = selectedRow(self.spots)
    if spot == nil then return end
    E.prompt("Novo nome do local:", spot.name, function(name)
        if name ~= "" then C.send("evSpotRename", { id = spot.id, name = name }) end
    end)
end

-- The spot's tier, picked from a small menu at the mouse: random (the
-- default) or one of the tiers. The current one is marked.
function NPCZ_EventsAdminWindow:onTier()
    local spot = selectedRow(self.spots)
    if spot == nil then return end
    local current = tonumber(spot.tier) or 0
    local context = ISContextMenu.get(0, getMouseX(), getMouseY())
    local function pick(_, tier)
        C.send("evSpotTier", { id = spot.id, tier = tier })
    end
    context:addOption("Aleatoria (padrao)" .. (current == 0 and "  - atual" or ""), nil, pick, 0)
    for index, tier in ipairs(E.TIERS) do
        if not tier.manual then
            context:addOption(tier.name .. " (" .. tier.blurb .. ")" .. (current == index and "  - atual" or ""), nil, pick, index)
        end
    end
end

function NPCZ_EventsAdminWindow:onRemove()
    local spot = selectedRow(self.spots)
    if spot == nil then return end
    C.confirm("Remover o local \"" .. tostring(spot.name) .. "\"?\n\nUm evento que ja esta nele continua ate terminar.", function()
        C.send("evSpotDel", { id = spot.id })
    end)
end

function NPCZ_EventsAdminWindow:onStop()
    local ev = selectedRow(self.events)
    if ev == nil then return end
    C.confirm("Encerrar o evento " .. tostring(ev.id) .. "?\n\nOs NPCs que restam vao embora sem deixar nada.", function()
        C.send("evStop", { id = ev.id })
    end)
end

function NPCZ_EventsAdminWindow:onClear()
    C.confirm("Limpar TODOS os eventos de NPC?\n\nTodos os eventos terminam, todo NPC de evento some (inclusive os que ficaram sem evento) e o mapa de todos e limpo.", function()
        C.send("evClear", {})
    end)
end

function NPCZ_EventsAdminWindow:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if A.window == self then A.window = nil end
end

-- ------------------------------------------------------------------ api

-- The server answered: redraw at the next update.
function A.changed()
    if A.window then A.window.shownAt = nil end
end

function A.open()
    if A.window == nil then
        local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
        A.window = NPCZ_EventsAdminWindow:new(math.floor((sw - WIN_W) / 2), 0)
        A.window:setY(math.max(16, math.floor((sh - A.window.height) / 2)))
        A.window:initialise()
        A.window:addToUIManager()
    end
    A.window:setVisible(true)
    A.window:bringToTop()
    A.window:ask(true)
end

function A.toggle()
    if A.window and A.window:getIsVisible() then
        A.window:close()
    else
        A.open()
    end
end
