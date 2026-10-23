-- NPCZ Events, client: the admin window -- event spots and the scheduler.
--
-- Staff only (the server checks every command again). Opened from the NPCs
-- panel ("Eventos") or the ground menu (NPCZ: Evento de NPCs > Gerenciar).
-- Three sections, top to bottom:
--   * the scheduler: system and automatic events on or off, events running
--     out of the maximum, when the next automatic one starts (or why it
--     does not), the rules; pause/resume, "next one now";
--   * the marked spots: mark where I stand, start an event at one, rename,
--     remove;
--   * the events going on: end one, or sweep everything.
-- Everything comes from one server answer, evAdmin (NPCZ_30_Events), sent
-- again after every command; the window also asks every few seconds while
-- it is open. Same look as the NPCs panel (NPCZ_25_RosterUI): its colours,
-- fonts and 4 px grid.

if isServer() and not isClient() then return end

require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"

NPCZ = NPCZ or {}
NPCZ.EventsAdmin = NPCZ.EventsAdmin or {}

local A = NPCZ.EventsAdmin
local E = NPCZ.Events
local C = NPCZ.Client

-- ------------------------------------------------------------ constants

local PAD = 16
local GAP = 12
local WIN_W = 688     -- room for the five spot buttons in one row

local FONT_TITLE = UIFont.Medium
local FONT_BODY = UIFont.Small
local FONT_META = UIFont.NewSmall
local FH_TITLE = getTextManager():getFontHeight(FONT_TITLE)
local FH_BODY = getTextManager():getFontHeight(FONT_BODY)
local FH_META = getTextManager():getFontHeight(FONT_META)

local function up4(n) return math.ceil(n / 4) * 4 end
local function textW(font, text) return getTextManager():MeasureStringX(font, text) end

local BTN_H = math.max(24, up4(FH_BODY + 8))
local LINE_H = FH_BODY + 4
local ROW_H = up4(FH_BODY + FH_META + 16)
local SPOT_ROWS = 6
local EVENT_ROWS = 3
local ASK_EVERY_MS = 5000

local STATUS_LABELS = { "Sistema", "Automatico", "Ativos", "Proximo evento", "Regras" }
local LABEL_W = 0
for index = 1, #STATUS_LABELS do LABEL_W = math.max(LABEL_W, textW(FONT_BODY, STATUS_LABELS[index])) end
LABEL_W = up4(LABEL_W + GAP)
local STATUS_H = PAD + LINE_H * #STATUS_LABELS + GAP + BTN_H + PAD

-- The NPCs panel's palette (NPCZ_25_RosterUI), with a fallback of the same
-- values should it not be loaded.
local function palette()
    local col = NPCZ.RosterUI and NPCZ.RosterUI.COL
    if col then return col end
    return {
        text = { r = 1, g = 1, b = 1 }, label = { r = 0.7, g = 0.7, b = 0.7 }, dim = { r = 0.5, g = 0.5, b = 0.5 },
        border = { r = 0.4, g = 0.4, b = 0.4 }, accent = { r = 0.95, g = 0.5, b = 0.1 },
        good = { r = 0.45, g = 0.75, b = 0.4 }, warn = { r = 0.95, g = 0.75, b = 0.2 }, bad = { r = 0.9, g = 0.2, b = 0.2 },
    }
end
local COL = palette()

local function truncate(text, width, font)
    if NPCZ.RosterUI and NPCZ.RosterUI.truncate then return NPCZ.RosterUI.truncate(text, width, font) end
    return tostring(text or "")
end

local function buttonW(text) return up4(textW(FONT_BODY, text) + 24) end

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

-- The line that says when the next automatic event starts, or why none will.
local function nextText(status, spotCount)
    if not status.enabled then return "sistema de eventos desligado no sandbox", COL.bad end
    if not status.auto then return "eventos automaticos desligados no sandbox", COL.dim end
    if status.paused then return "pausado pela administracao", COL.warn end
    if spotCount == 0 then return "nenhum local marcado", COL.warn end
    if (status.active or 0) >= (status.max or 0) then return "limite de eventos ativos atingido", COL.dim end
    if (status.freeSpots or 0) == 0 then return "todos os locais estao com evento", COL.dim end
    if (status.readySpots or 0) == 0 then return "aguardando um local livre sem jogadores por perto", COL.dim end
    local minutes = tonumber(status.nextIn) or 0
    if minutes <= 0 then return "iniciando agora...", COL.good end
    if minutes >= 60 then
        return "em " .. math.floor(minutes / 60) .. " h " .. (minutes % 60) .. " min", COL.text
    end
    return "em " .. minutes .. " min", COL.text
end

NPCZ_EventsAdminStatus = ISPanel:derive("NPCZ_EventsAdminStatus")

function NPCZ_EventsAdminStatus:new(x, y, w, h, window)
    local o = ISPanel:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self
    o.window = window
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.4 }
    o.borderColor = { r = COL.border.r, g = COL.border.g, b = COL.border.b, a = 1 }
    return o
end

function NPCZ_EventsAdminStatus:createChildren()
    ISPanel.createChildren(self)
    local y = self.height - PAD - BTN_H
    local pauseW = math.max(buttonW("Pausar automatico"), buttonW("Retomar automatico"))
    self.pauseBtn = ISButton:new(PAD, y, pauseW, BTN_H, "Pausar automatico", self.window, NPCZ_EventsAdminWindow.onPause)
    self.nowBtn = ISButton:new(PAD + pauseW + 8, y, buttonW("Proximo agora"), BTN_H, "Proximo agora",
        self.window, NPCZ_EventsAdminWindow.onNow)
    local refreshW = buttonW("Atualizar")
    self.refreshBtn = ISButton:new(self.width - PAD - refreshW, y, refreshW, BTN_H, "Atualizar",
        self.window, NPCZ_EventsAdminWindow.onRefresh)
    for _, button in ipairs({ self.pauseBtn, self.nowBtn, self.refreshBtn }) do
        button:initialise()
        button:instantiate()
        self:addChild(button)
    end
    self.nowBtn.tooltip = "Pula o cooldown: o proximo evento automatico comeca assim que houver vaga e local livre."
end

local function statusLine(panel, label, value, y, color)
    panel:drawText(label, PAD, y, COL.label.r, COL.label.g, COL.label.b, 1, FONT_BODY)
    color = color or COL.text
    panel:drawText(truncate(value, panel.width - PAD * 2 - LABEL_W, FONT_BODY), PAD + LABEL_W, y,
        color.r, color.g, color.b, 1, FONT_BODY)
    return y + LINE_H
end

function NPCZ_EventsAdminStatus:render()
    ISPanel.render(self)
    local data = state()
    local y = PAD
    if data == nil then
        self:drawText("Carregando...", PAD, y, COL.dim.r, COL.dim.g, COL.dim.b, 1, FONT_BODY)
        self.pauseBtn:setEnable(false)
        self.nowBtn:setEnable(false)
        return
    end
    local status = data.status or {}
    local spotCount = #(data.spots or {})

    y = statusLine(self, "Sistema", status.enabled and "ligado" or "desligado no sandbox",
        y, status.enabled and COL.good or COL.bad)
    local autoText, autoCol = "ligado", COL.good
    if not status.auto then
        autoText, autoCol = "desligado no sandbox", COL.dim
    elseif status.paused then
        autoText, autoCol = "pausado", COL.warn
    end
    y = statusLine(self, "Automatico", autoText, y, autoCol)
    y = statusLine(self, "Ativos", tostring(status.active or 0) .. " de " .. tostring(status.max or 0)
        .. "   (" .. spotCount .. " local(is), " .. tostring(status.freeSpots or 0) .. " livre(s))", y)
    local text, color = nextText(status, spotCount)
    y = statusLine(self, "Proximo evento", text, y, color)
    statusLine(self, "Regras", "cooldown " .. tostring(status.cooldown or "?") .. " min, duracao "
        .. tostring(status.duration or "?") .. " h (tempo real)", y, COL.label)

    self.pauseBtn:setTitle(status.paused and "Retomar automatico" or "Pausar automatico")
    self.pauseBtn:setEnable(status.auto == true)
    self.nowBtn:setEnable(status.enabled == true and status.auto == true and not status.paused)
end

-- ------------------------------------------------------------------ lists

-- Two lines per row: the main text and, right-aligned, a coloured tag; the
-- meta line below in the small font.
local function drawTwoLine(list, y, item, alt, main, tag, tagColor, meta)
    local w = list:getWidth()
    local h = list.itemheight
    if list.items[list.selected] == item then
        list:drawRect(0, y, w, h, 0.3, COL.accent.r, COL.accent.g, COL.accent.b)
    elseif alt then
        list:drawRect(0, y, w, h, 0.15, 0.3, 0.3, 0.3)
    end
    list:drawRect(0, y + h - 1, w, 1, 0.4, COL.border.r, COL.border.g, COL.border.b)
    local tagW = tag and (textW(FONT_BODY, tag) + 8) or 0
    list:drawText(truncate(main, w - 16 - tagW - 8, FONT_BODY), 8, y + 8, COL.text.r, COL.text.g, COL.text.b, 1, FONT_BODY)
    if tag then
        list:drawTextRight(tag, w - 8, y + 8, tagColor.r, tagColor.g, tagColor.b, 1, FONT_BODY)
    end
    list:drawText(truncate(meta, w - 16, FONT_META), 8, y + 8 + FH_BODY, COL.label.r, COL.label.g, COL.label.b, 1, FONT_META)
    return y + h
end

local function drawSpotRow(list, y, item, alt)
    local spot = item.item
    local where = tostring(spot.x) .. ", " .. tostring(spot.y) .. (tonumber(spot.z) and spot.z > 0 and (", andar " .. spot.z) or "")
    local distance = distanceTo(spot.x, spot.y)
    local meta = where .. "   " .. tostring(spot.n or 0) .. " posicoes"
    if distance then meta = meta .. "   a " .. distance .. " m" end
    if spot.by then meta = meta .. "   por " .. tostring(spot.by) end
    local tag, tagColor = "livre", COL.dim
    if spot.event then tag, tagColor = "evento " .. tostring(spot.event), COL.warn end
    local main = tostring(spot.name or spot.id) .. "  -  " .. spotTierName(spot)
    return drawTwoLine(list, y, item, alt, main, tag, tagColor, meta)
end

local function drawEventRow(list, y, item, alt)
    local ev = item.item
    local main = tostring(ev.id) .. " - " .. tierName(ev.tier)
    local tag = tostring(ev.n or 0) .. "/" .. tostring(ev.total or 0) .. " vivos"
    local meta = (ev.spot and ("local " .. ev.spot) or (tostring(ev.x) .. ", " .. tostring(ev.y)))
    local left = E.timeLeftText and E.timeLeftText(ev.left)
    if left then meta = meta .. "   restam " .. left end
    if ev.by then meta = meta .. "   por " .. tostring(ev.by) end
    return drawTwoLine(list, y, item, alt, main, tag, (ev.n or 0) > 0 and COL.good or COL.dim, meta)
end

-- ----------------------------------------------------------------- window

NPCZ_EventsAdminWindow = ISCollapsableWindow:derive("NPCZ_EventsAdminWindow")

local function sectionH(rows) return FH_TITLE + 8 + ROW_H * rows + 8 + BTN_H end

function NPCZ_EventsAdminWindow:new(x, y)
    local o = ISCollapsableWindow:new(x, y, WIN_W, 100)
    setmetatable(o, self)
    self.__index = self
    local wanted = o:titleBarHeight() + PAD + STATUS_H + GAP + sectionH(SPOT_ROWS) + GAP + sectionH(EVENT_ROWS) + PAD
    o.height = math.min(wanted, getCore():getScreenHeight() - 32)
    o.title = "Eventos de NPC"
    o.resizable = false
    o.askedAt = -1e12
    o.shownAt = nil
    return o
end

function NPCZ_EventsAdminWindow:addButton(x, y, text, handler, tooltip)
    local button = ISButton:new(x, y, buttonW(text), BTN_H, text, self, handler)
    button:initialise()
    button:instantiate()
    button.tooltip = tooltip
    self:addChild(button)
    return button, x + button.width + 8
end

function NPCZ_EventsAdminWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    local innerW = self.width - PAD * 2
    local y = self:titleBarHeight() + PAD

    self.status = NPCZ_EventsAdminStatus:new(PAD, y, innerW, STATUS_H, self)
    self.status:initialise()
    self:addChild(self.status)
    y = y + STATUS_H + GAP

    -- Spots.
    self.spotsTitleY = y
    y = y + FH_TITLE + 8
    local spotsH = ROW_H * SPOT_ROWS
    self.spots = ISScrollingListBox:new(PAD, y, innerW, spotsH)
    self.spots:initialise()
    self.spots:instantiate()
    self.spots.itemheight = ROW_H
    self.spots.font = FONT_BODY
    self.spots.drawBorder = true
    self.spots.doDrawItem = drawSpotRow
    self:addChild(self.spots)
    y = y + spotsH + 8
    local x = PAD
    self.markBtn, x = self:addButton(x, y, "Marcar onde estou", NPCZ_EventsAdminWindow.onMark,
        "Marca um local de evento onde voce esta (as posicoes dos NPCs sao calculadas agora, com o chao carregado).")
    self.startBtn, x = self:addButton(x, y, "Iniciar evento aqui", NPCZ_EventsAdminWindow.onStartSpot,
        "Inicia agora um evento de dificuldade aleatoria no local selecionado (respeita o maximo de eventos).")
    self.renameBtn, x = self:addButton(x, y, "Renomear", NPCZ_EventsAdminWindow.onRename)
    self.tierBtn, x = self:addButton(x, y, "Dificuldade...", NPCZ_EventsAdminWindow.onTier,
        "A dificuldade dos eventos neste local: aleatoria (padrao) ou sempre a mesma.")
    self.removeBtn = self:addButton(x, y, "Remover", NPCZ_EventsAdminWindow.onRemove,
        "Remove o local. Um evento que ja esta nele continua ate terminar.")
    y = y + BTN_H + GAP

    -- Events going on.
    self.eventsTitleY = y
    y = y + FH_TITLE + 8
    local eventsH = ROW_H * EVENT_ROWS
    self.events = ISScrollingListBox:new(PAD, y, innerW, eventsH)
    self.events:initialise()
    self.events:instantiate()
    self.events.itemheight = ROW_H
    self.events.font = FONT_BODY
    self.events.drawBorder = true
    self.events.doDrawItem = drawEventRow
    self:addChild(self.events)
    y = y + eventsH + 8
    x = PAD
    self.stopBtn, x = self:addButton(x, y, "Encerrar evento", NPCZ_EventsAdminWindow.onStop,
        "Os NPCs que restam vao embora sem deixar nada. Conta como fim de evento: o cooldown recomeca.")
    local clearW = buttonW("Limpar tudo (forcar)")
    self.clearBtn = ISButton:new(self.width - PAD - clearW, y, clearW, BTN_H, "Limpar tudo (forcar)", self,
        NPCZ_EventsAdminWindow.onClear)
    self.clearBtn:initialise()
    self.clearBtn:instantiate()
    self.clearBtn.tooltip = "Apaga todos os eventos e todo NPC de evento (inclusive orfaos). Use quando algo ficar preso."
    self:addChild(self.clearBtn)
end

-- The lists follow the last answer; the selection is kept by id.
local function refill(list, rows, keepId)
    local selectedId = keepId
    list:clear()
    local keep = nil
    for _, row in ipairs(rows or {}) do
        list:addItem(tostring(row.name or row.id), row)
        if selectedId ~= nil and tostring(row.id) == tostring(selectedId) then keep = #list.items end
    end
    list.selected = keep or (#list.items > 0 and 1 or 0)
end

local function selectedRow(list)
    local item = list.items[list.selected]
    return item and item.item or nil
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
    ISCollapsableWindow.update(self)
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
    ISCollapsableWindow.render(self)
    local data = state() or {}
    self:drawText("Locais de evento (" .. #(data.spots or {}) .. ")", PAD, self.spotsTitleY,
        COL.text.r, COL.text.g, COL.text.b, 1, FONT_TITLE)
    self:drawText("Eventos ativos (" .. #(data.events or {}) .. ")", PAD, self.eventsTitleY,
        COL.text.r, COL.text.g, COL.text.b, 1, FONT_TITLE)
    if #(data.spots or {}) == 0 then
        self:drawTextCentre("Nenhum local. Use \"Marcar onde estou\" ou o menu de contexto no chao.",
            self.width / 2, self.spots:getY() + math.floor(self.spots.height / 2 - FH_BODY / 2),
            COL.dim.r, COL.dim.g, COL.dim.b, 1, FONT_BODY)
    end
    if #(data.events or {}) == 0 then
        self:drawTextCentre("Nenhum evento acontecendo.", self.width / 2,
            self.events:getY() + math.floor(self.events.height / 2 - FH_BODY / 2),
            COL.dim.r, COL.dim.g, COL.dim.b, 1, FONT_BODY)
    end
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
