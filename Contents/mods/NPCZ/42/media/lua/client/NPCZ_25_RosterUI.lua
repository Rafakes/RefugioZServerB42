-- NPCZ, client: the NPCs panel.
--
-- A list of every NPC the player may watch (NPCZ.Roster), most urgent first,
-- and the details of the one selected: health, food, water, the pantry, how
-- long it all lasts, and a supplies handover when the NPC is close enough.
--
-- Look: the Refugio Z kit (RZ_UIKit) -- neutral dark surfaces, rounded corners,
-- red only as a detail, green/yellow/red only as STATE and always with an icon
-- or a word. No literal colours or fonts in this file: everything is RZUI.T.
--
-- Practical bits: double-click a row to open the interaction panel; the filter
-- buttons carry their counts ("Atencao (3)"); the search box has its hint and a
-- clear button; why "Interagir" is off is written under it, not only in a
-- tooltip; the window remembers where you left it.
--
-- RZ_UIKit is a SOFT dependency (client only), as RankingZ's: without it this
-- panel (and the interaction/events windows that build on it) stands down and
-- the ground menu keeps working.

if isServer() and not isClient() then return end

require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISTextEntryBox"

NPCZ = NPCZ or {}

-- The activation check comes FIRST: a require() that fails flags the whole mod
-- with "[ERRORS]" in the pause-menu list even inside pcall (see RankingZ README).
NPCZ.UIKIT_ID = "RZ_UIKit"
local askActive = NPCZ.isModActive
if askActive == nil or askActive(NPCZ.UIKIT_ID) ~= false then
    pcall(require, "RZUI/Window")
    pcall(require, "RZUI/TabBar")
    pcall(require, "RZUI/Button")
    pcall(require, "RZUI/List")
    pcall(require, "RZUI/Icons")
end

if not (RZUI and RZUI.Window and RZUI.TabBar and RZUI.Button and RZUI.List and RZUI.Icons) then
    print("[NPCZ] RZ_UIKit nao esta ativo: paineis de NPC desativados (o menu do chao continua).")
    return
end

NPCZ.RosterUI = NPCZ.RosterUI or {}

local UI = NPCZ.RosterUI
local Roster = NPCZ.Roster
local C = NPCZ.Client
local T = RZUI.T
local D = RZUI.Draw

-- ------------------------------------------------------------ constants

local PAD = T.padWindow
local GAP = T.space.md
local CARD_PAD = T.pad
local LIST_W = 272
local WIN_W = 752
local BAR_H = 8

local FH_BODY = T.fontH.body
local FH_META = T.fontH.meta
local FH_TITLE = T.fontH.title
local ROW_H = T.snap(FH_BODY + FH_META + BAR_H + 16)

-- Everything below is measured from the player's font size: a larger UI
-- font must grow the columns and the window, never draw over its neighbours.
local function up4(n) return math.ceil(n / 4) * 4 end
local function textW(font, text) return D.textW(text, font) end

local BTN_H = math.max(T.btnH, up4(FH_BODY + 10))
local TAB_H = T.btnH
local LINE_H = FH_BODY + 4
local BARLINE_H = FH_BODY + 8

local LABELS = { "Vida", "Comida", "Agua", "Confianca", "Despensa", "Comida dura", "Agua dura",
    "Carteira", "Funcao", "Posto", "Contratado por", "Arma", "Municao", "Local", "Ordens",
    "Assassino", "Ultimo golpe", "Quando", "Data no jogo", "Causa" }
local LABEL_W = 0
for index = 1, #LABELS do LABEL_W = math.max(LABEL_W, textW("body", LABELS[index])) end
LABEL_W = up4(LABEL_W + GAP)
local PCT_W = up4(textW("body", "100%") + 8)

-- Detail panel, top to bottom: name, state, four bars, pantry + two
-- forecasts, up to nine facts, the reason line, the handover button.
local DETAIL_H = PAD + FH_TITLE + 4 + FH_BODY + GAP
    + BARLINE_H * 4 + 4
    + LINE_H * 4 + GAP
    + LINE_H * 9 + GAP
    + FH_META + 4 + BTN_H + PAD

local function buttonW(text) return up4(textW("body", text) + 24) end

-- ------------------------------------------------------------ shared helpers
-- Used by the interaction window (NPCZ_26) and the events window (NPCZ_31) too,
-- so every NPC screen speaks the same visual language.

-- Urgency 0 fine, 1 running low, 2 hungry / out of ammo, 3 starving / unpaid:
-- a state colour AND an icon (colour never alone).
UI.URGENCY = {
    [0] = { color = "good", icon = "check" },
    [1] = { color = "warn", icon = "clock" },
    [2] = { color = "warn", icon = "warning" },
    [3] = { color = "bad", icon = "close" },
}

function UI.urgency(level)
    return UI.URGENCY[level] or UI.URGENCY[0]
end

function UI.needColor(value)
    value = tonumber(value) or 0
    if value <= NPCZ.NEED_STARVING_AT then return "bad" end
    if value <= NPCZ.NEED_HUNGRY_AT then return "warn" end
    return "good"
end

function UI.hpColor(value)
    value = tonumber(value) or 100
    if value < 25 then return "bad" end
    if value < 50 then return "warn" end
    return "good"
end

--- Cuts text with "..." to fit `width` (font: "body" | "meta" | "title").
function UI.truncate(text, width, fontName)
    return D.truncate(tostring(text or ""), width, fontName or "body")
end

UI.NEED_MARKS = { NPCZ.NEED_STARVING_AT, NPCZ.NEED_HUNGRY_AT }
UI.bar = D.bar
UI.chip = D.chip

--- A veteran badge colour: a token (the podium gold), the same everywhere.
UI.VETERAN = "gold"

--- The NPC toast (NPCZ_20 draws it, in 0-255 RGB) in a token's colour: "warn" | "bad" | "good" | "label".
function UI.toast(text, tone)
    local c = T.color[tone or "label"] or T.color.label
    C.receive("toast", { text = text, r = math.floor(c.r * 255), g = math.floor(c.g * 255), b = math.floor(c.b * 255) })
end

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

--- Vanilla text entry restyled with kit tokens (colours only; behaviour untouched).
function UI.styleEntry(entry)
    local c, b = T.color.content, T.color.border
    entry.backgroundColor = { r = c.r, g = c.g, b = c.b, a = 0.9 }
    entry.borderColor = { r = b.r, g = b.g, b = b.b, a = 1 }
end

-- ---------------------------------------------------------------- list

local function drawRow(list, row, index, x, y, w, h, selected, hover)
    local urgency = UI.urgency(Roster.urgency(row))
    RZUI.Icons.draw(list, urgency.icon, x + 8, y + 8 + math.floor((FH_BODY - 16) / 2), 16, urgency.color)

    local textX = x + 8 + 16 + 8
    local maxW = x + w - textX - 8
    D.text(list, D.truncate(row.name or "?", maxW, "body"), textX, y + 8, "text", "body")
    D.text(list, D.truncate(row.label or row.role or "", maxW, "meta"), textX, y + 8 + FH_BODY, "label", "meta")

    -- Three mini bars: health, food, water (4 px high = flat bars, 8 px below the row's end).
    local barY = y + h - 4 - 8
    local barW = math.floor((maxW - 8) / 3)
    D.bar(list, textX, barY, barW, BAR_H - 4, row.hp, UI.hpColor(row.hp))
    D.bar(list, textX + barW + 4, barY, barW, BAR_H - 4, row.food, UI.needColor(row.food))
    D.bar(list, textX + (barW + 4) * 2, barY, barW, BAR_H - 4, row.water, UI.needColor(row.water))
end

-- --------------------------------------------------------------- detail

NPCZ_RosterDetail = ISPanel:derive("NPCZ_RosterDetail")

function NPCZ_RosterDetail:new(x, y, w, h, window)
    local o = ISPanel.new(self, x, y, w, h)
    o.window = window
    o.background = false
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    return o
end

function NPCZ_RosterDetail:createChildren()
    ISPanel.createChildren(self)
    self.deliver = RZUI.Button:new(PAD, self.height - PAD - BTN_H, self.width - PAD * 2, BTN_H,
        "Interagir", self, NPCZ_RosterDetail.onDeliver, { kind = "primary", icon = "user" })
    self:addChild(self.deliver)
    self.bottomButton = self.deliver
end

function NPCZ_RosterDetail:onDeliver()
    local row = self.window:selectedRow()
    if row == nil then return end
    local entry, why = reachableBody(row)
    if entry == nil then
        -- Same feedback as every other NPC answer: a toast, not silence.
        UI.toast(why, "warn")
        return
    end
    if NPCZ.Interact and NPCZ.Interact.open then
        NPCZ.Interact.open(getPlayer(), { zed = entry.zed, stamp = entry.stamp, summary = C.get(row.id) })
    elseif NPCZ.Menu and NPCZ.Menu.deliver then
        NPCZ.Menu.deliver(getPlayer(), entry)
        self.window.refreshAfter = NPCZ.msNow() + 2500
    end
end

local function line(panel, label, value, y, colorName)
    -- Never into the button's strip: a line that would not fit is left out.
    if y + LINE_H > panel.bottomButton:getY() - FH_META - 8 then return y end
    D.text(panel, label, PAD, y, "label", "body")
    D.text(panel, D.truncate(value, panel.width - PAD * 2 - LABEL_W, "body"), PAD + LABEL_W, y,
        colorName or "text", "body")
    return y + LINE_H
end

local function barLine(panel, label, value, y, colorName, marks)
    D.text(panel, label, PAD, y, "label", "body")
    local barX = PAD + LABEL_W
    local barW = panel.width - PAD * 2 - LABEL_W - PCT_W
    D.bar(panel, barX, y + math.floor((FH_BODY - BAR_H) / 2), barW, BAR_H, value, colorName, marks)
    D.text(panel, tostring(math.floor(tonumber(value) or 0)) .. "%", panel.width - PAD, y, "text", "body", "right")
    return y + BARLINE_H
end

-- The card goes in prerender: render runs AFTER the children, and would paint over the button.
function NPCZ_RosterDetail:prerender()
    D.fill(self, 0, 0, self.width, self.height, "card", "content")
    D.outline(self, 0, 0, self.width, self.height, "card", "border")
end

function NPCZ_RosterDetail:render()

    local row = self.window:selectedRow()
    if row == nil then
        self.deliver:setVisible(false)
        local text = #Roster.list() == 0 and "Nenhum NPC para acompanhar."
            or (#self.window.list.items == 0 and "Nenhum NPC nesta aba." or "Selecione um NPC na lista.")
        D.text(self, text, self.width / 2, math.floor(self.height / 2 - FH_BODY / 2), "dim", "body", "center")
        return
    end
    self.deliver:setVisible(true)

    local y = PAD
    D.text(self, D.truncate(row.name or "?", self.width - PAD * 2 - (row.veteran and 112 or 0), "title"), PAD, y,
        "text", "title")
    if row.veteran then
        D.chip(self, self.width - PAD - 96, y + math.floor((FH_TITLE - T.snap(FH_BODY + 4)) / 2), "Veterano", UI.VETERAN, "star")
    end
    y = y + FH_TITLE + 4
    local urgency = UI.urgency(Roster.urgency(row))
    local cw = D.chip(self, PAD, y, Roster.stateText(row), urgency.color, urgency.icon)
    y = y + T.snap(FH_BODY + 4) + GAP - 4

    y = barLine(self, "Vida", row.hp, y, UI.hpColor(row.hp))
    y = barLine(self, "Comida", row.food, y, UI.needColor(row.food), UI.NEED_MARKS)
    y = barLine(self, "Agua", row.water, y, UI.needColor(row.water), UI.NEED_MARKS)
    y = barLine(self, "Confianca", row.trust, y, "info")
    y = y + 4

    local supplies = row.supplies or {}
    local cap = tonumber(row.cap) or NPCZ.SUPPLY_CAP
    y = line(self, "Despensa", "comida " .. tostring(supplies.food or 0) .. "/" .. cap
        .. "   agua " .. tostring(supplies.water or 0) .. "/" .. cap, y)
    local forecast = row.forecast or {}
    y = line(self, "Comida dura", Roster.hoursText(forecast.foodHours), y,
        (forecast.foodHours and forecast.foodHours < 24) and "warn" or nil)
    y = line(self, "Agua dura", Roster.hoursText(forecast.waterHours), y,
        (forecast.waterHours and forecast.waterHours < 24) and "warn" or nil)
    local walletLevel, walletText = Roster.walletWarning(row)
    if walletText then
        y = line(self, "Carteira", walletText, y, walletLevel >= 2 and "bad" or (walletLevel == 1 and "warn" or nil))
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
        y = line(self, "Municao", ammoText, y, ammoLevel >= 2 and "bad" or (ammoLevel == 1 and "warn" or nil))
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
    -- The reason is written, not hidden in a tooltip.
    if why then
        D.text(self, D.truncate(why, self.width - PAD * 2, "meta"), PAD, self.deliver:getY() - FH_META - 4, "warn", "meta")
    end
end

-- ------------------------------------------------------------- kill log
-- Who killed which outpost NPC (server: NPCZ_16_KillLog). Asked for when the
-- "Log de mortes" tab opens, every LOG_POLL_MS while it stays open, and on
-- "Atualizar".

local LOG_POLL_MS = 10000

local Log = { entries = {}, staff = false, serverNow = nil, receivedAt = nil, requestedAt = -1e12, version = 0 }
UI.Log = Log

function Log.request()
    Log.requestedAt = NPCZ.msNow()
    C.send("killLog", {})
end

C.on("killLog", function(args)
    local fresh = {}
    for _, entry in ipairs(args.entries or {}) do
        if type(entry) == "table" and entry.seq then fresh[#fresh + 1] = entry end
    end
    Log.entries = fresh
    Log.staff = args.staff == true
    Log.serverNow = tonumber(args.now)
    Log.receivedAt = NPCZ.msNow()
    Log.version = Log.version + 1
end)

function Log.get(seq)
    if seq == nil then return nil end
    for _, entry in ipairs(Log.entries) do
        if tostring(entry.seq) == tostring(seq) then return entry end
    end
    return nil
end

-- "ha 5 min": on the server's clock, so a client clock that is off does not matter.
function Log.ageText(entry)
    local at = tonumber(entry and entry.at)
    if at == nil or Log.serverNow == nil then return "-" end
    local now = Log.serverNow + math.max(0, NPCZ.msNow() - (Log.receivedAt or NPCZ.msNow()))
    local minutes = math.floor(math.max(0, now - at) / 60000)
    if minutes < 1 then return "agora mesmo" end
    if minutes < 60 then return "ha " .. minutes .. " min" end
    local hours = math.floor(minutes / 60)
    if hours < 48 then return "ha " .. hours .. "h" end
    return "ha " .. math.floor(hours / 24) .. " dia(s)"
end

-- A player kill in `bad` with an X; anything else (a walker, a fall) in `warn`.
local function logLook(entry)
    if entry.killer then return "bad", "close", "Morto por jogador" end
    return "warn", "warning", "Morte sem jogador"
end

local function drawLogRow(list, entry, index, x, y, w, h, selected, hover)
    local colorName, icon = logLook(entry)
    RZUI.Icons.draw(list, icon, x + 8, y + 8 + math.floor((FH_BODY - 16) / 2), 16, colorName)
    local textX = x + 8 + 16 + 8
    local maxW = x + w - textX - 8
    D.text(list, D.truncate(entry.name or "?", maxW, "body"), textX, y + 8, "text", "body")
    local who = entry.killer and ("por " .. entry.killer) or "sem jogador"
    D.text(list, D.truncate(who .. " - " .. Log.ageText(entry), maxW, "meta"), textX, y + 8 + FH_BODY,
        entry.killer and "label" or "dim", "meta")
    local place = entry.label or entry.role or ""
    if place ~= "" then
        D.text(list, D.truncate(place, maxW, "meta"), textX, y + 8 + FH_BODY + FH_META, "dim", "meta")
    end
end

local LOG_ROW_H = T.snap(FH_BODY + FH_META * 2 + 16)

NPCZ_KillLogDetail = ISPanel:derive("NPCZ_KillLogDetail")

function NPCZ_KillLogDetail:new(x, y, w, h, window)
    local o = ISPanel.new(self, x, y, w, h)
    o.window = window
    o.background = false
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    return o
end

function NPCZ_KillLogDetail:createChildren()
    ISPanel.createChildren(self)
    self.deleteBtn = RZUI.Button:new(PAD, self.height - PAD - BTN_H, self.width - PAD * 2, BTN_H,
        "Apagar este registro", self, NPCZ_KillLogDetail.onDelete, { kind = "danger", icon = "trash" })
    self:addChild(self.deleteBtn)
    self.bottomButton = self.deleteBtn
end

function NPCZ_KillLogDetail:onDelete()
    local entry = self.window:selectedLogEntry()
    if entry == nil or not Log.staff then return end
    C.confirm("Apagar o registro da morte de " .. tostring(entry.name or "?") .. "?\n\nNao da para desfazer.", function()
        C.send("killLogDelete", { seq = entry.seq })
    end)
end

function NPCZ_KillLogDetail:prerender()
    D.fill(self, 0, 0, self.width, self.height, "card", "content")
    D.outline(self, 0, 0, self.width, self.height, "card", "border")
end

function NPCZ_KillLogDetail:render()
    local entry = self.window:selectedLogEntry()
    self.deleteBtn:setVisible(entry ~= nil and Log.staff)
    if entry == nil then
        local text = Log.receivedAt == nil and "Carregando o log..."
            or (#Log.entries == 0 and "Nenhuma morte de NPC registrada." or "Selecione um registro na lista.")
        D.text(self, text, self.width / 2, math.floor(self.height / 2 - FH_BODY / 2), "dim", "body", "center")
        return
    end

    local y = PAD
    D.text(self, D.truncate(entry.name or "?", self.width - PAD * 2, "title"), PAD, y, "text", "title")
    y = y + FH_TITLE + 4
    local colorName, icon, title = logLook(entry)
    D.chip(self, PAD, y, title, colorName, icon)
    y = y + T.snap(FH_BODY + 4) + GAP

    y = line(self, "Assassino", entry.killer or "nenhum jogador", y, entry.killer and "bad" or "dim")
    if entry.killer then
        y = line(self, "Arma", entry.weapon or "maos / desconhecida", y)
    elseif entry.lastHit then
        -- Hit by a player, but long enough before the death not to count as the kill.
        y = line(self, "Ultimo golpe", entry.lastHit .. " (mais de 30s antes)", y, "warn")
    end
    y = line(self, "Quando", Log.ageText(entry), y)
    if entry.date then y = line(self, "Data no jogo", entry.date, y) end
    y = y + GAP

    if entry.label then y = line(self, "Posto", entry.label, y) end
    if entry.role then y = line(self, "Funcao", entry.role, y) end
    if entry.hiredBy then y = line(self, "Contratado por", entry.hiredBy, y) end
    y = line(self, "Local", tostring(entry.x or 0) .. ", " .. tostring(entry.y or 0) .. ", " .. tostring(entry.z or 0), y)
    if entry.reason then y = line(self, "Causa", entry.reason, y) end
end

-- --------------------------------------------------------------- window

NPCZ_RosterWindow = RZUI.Window:derive("NPCZ_RosterWindow")

local lastWindowX, lastWindowY = nil, nil

function NPCZ_RosterWindow:new(x, y)
    local o = RZUI.Window.new(self, x, y, WIN_W, 100, "NPCs")
    o.onlyAttention = false
    -- Tabs: outpost NPCs, the kill log, and for staff event (bandit) NPCs.
    o.tab = "outpost"
    o.hasTabs = true
    o.staff = false
    o.selectedId = nil
    o.selectedSeq = nil
    o.shownLogVersion = -1
    o.shownVersion = -1
    o.shownFilter = nil
    o.refreshAfter = nil
    return o
end

-- As tall as the detail panel needs, within the screen.
function NPCZ_RosterWindow:wantedHeight()
    local top = self:titleBarHeight() + PAD + (self.hasTabs and TAB_H or 0) + CARD_PAD
    return math.min(top + BTN_H + GAP + DETAIL_H + CARD_PAD + PAD, getCore():getScreenHeight() - 32)
end

-- Places every element from the current state (tabs or not, button widths).
-- Called when the window is built, when the staff status changes and when the
-- counts in the button titles change their widths.
function NPCZ_RosterWindow:layout()
    local th = self:titleBarHeight()
    local top = th + PAD
    if self.hasTabs then
        self.tabBar:setX(PAD)
        self.tabBar:setY(top)
        self.tabBar:setWidth(self.width - PAD * 2)
        top = top + TAB_H
    end
    self.tabBar:setVisible(self.hasTabs)

    self:setHeight(self:wantedHeight())
    self.cardX, self.cardY, self.cardW = PAD, top, self.width - PAD * 2
    self.cardH = self.height - PAD - top

    local rowY = top + CARD_PAD
    local x = PAD + CARD_PAD
    local right = self.width - PAD - CARD_PAD
    local isLog = self.tab == "log"

    -- The kill log has no filters; staff get "Limpar log" in their place.
    self.allBtn:setVisible(not isLog)
    self.attnBtn:setVisible(not isLog)
    self.clearBtn:setVisible(isLog and Log.staff)
    self.list.rowH = isLog and LOG_ROW_H or ROW_H
    self.list:setRowRenderer(isLog and drawLogRow or drawRow)
    self.detail:setVisible(not isLog)
    self.logDetail:setVisible(isLog)

    local refreshW = buttonW("Atualizar") + 20
    if isLog then
        if Log.staff then
            local clearW = buttonW("Limpar log") + 20
            self.clearBtn:setX(x); self.clearBtn:setY(rowY); self.clearBtn:setWidth(clearW)
            x = x + clearW + GAP
        end
    else
        local allW, attnW = buttonW(self.allBtn:getTitle()), buttonW(self.attnBtn:getTitle()) + 20   -- + the warning icon
        self.allBtn:setX(x); self.allBtn:setY(rowY); self.allBtn:setWidth(allW)
        x = x + allW + 4
        self.attnBtn:setX(x); self.attnBtn:setY(rowY); self.attnBtn:setWidth(attnW)
        x = x + attnW + GAP
    end

    self.refreshBtn:setX(right - refreshW); self.refreshBtn:setY(rowY); self.refreshBtn:setWidth(refreshW)
    right = right - refreshW - 4
    if self.eventsBtn:getIsVisible() and not isLog then
        local eventsW = buttonW("Eventos") + 20
        self.eventsBtn:setX(right - eventsW); self.eventsBtn:setY(rowY); self.eventsBtn:setWidth(eventsW)
        right = right - eventsW - 4
    end
    if self.charsBtn and self.charsBtn:getIsVisible() and not isLog then
        local charsW = buttonW("Personagens") + 20
        self.charsBtn:setX(right - charsW); self.charsBtn:setY(rowY); self.charsBtn:setWidth(charsW)
        right = right - charsW - 4
    end
    -- The search takes whatever is left.
    self.search:setX(x); self.search:setY(rowY)
    self.search:setWidth(math.max(96, right - GAP - x))

    local bodyY = rowY + BTN_H + GAP
    local bodyH = self.height - PAD - CARD_PAD - bodyY
    self.listBox = { x = PAD + CARD_PAD, y = bodyY, w = LIST_W, h = bodyH }
    self.list:setX(PAD + CARD_PAD); self.list:setY(bodyY); self.list:setHeight(bodyH)
    local detailX = PAD + CARD_PAD + LIST_W + GAP
    self.detail:setX(detailX); self.detail:setY(bodyY)
    self.detail:setWidth(self.width - PAD - CARD_PAD - detailX)
    self.detail:setHeight(bodyH)
    self.detail.deliver:setY(bodyH - PAD - BTN_H)
    self.detail.deliver:setWidth(self.detail.width - PAD * 2)
    self.logDetail:setX(detailX); self.logDetail:setY(bodyY)
    self.logDetail:setWidth(self.detail.width)
    self.logDetail:setHeight(bodyH)
    self.logDetail.deleteBtn:setY(bodyH - PAD - BTN_H)
    self.logDetail.deleteBtn:setWidth(self.detail.width - PAD * 2)
end

function NPCZ_RosterWindow:createChildren()
    RZUI.Window.createChildren(self)

    self.tabBar = RZUI.TabBar:new(PAD, 0, self.width - PAD * 2)
    self.staff = Roster.isStaff()
    self:setTabLabels(nil, nil)
    self.tabBar:setOnChange(self, NPCZ_RosterWindow.onTab)
    self:addChild(self.tabBar)

    self.allBtn = RZUI.Button:new(0, 0, 80, BTN_H, "Todos", self, NPCZ_RosterWindow.onFilter, { kind = "primary" })
    self.allBtn.internal = "all"
    self.attnBtn = RZUI.Button:new(0, 0, 80, BTN_H, "Atencao", self, NPCZ_RosterWindow.onFilter, { icon = "warning" })
    self.attnBtn.internal = "attention"
    self.attnBtn.tooltip = "So os NPCs que precisam de atencao: fome, municao, pagamento ou vida baixa."
    self.search = ISTextEntryBox:new("", 0, 0, 192, BTN_H)
    self.refreshBtn = RZUI.Button:new(0, 0, 100, BTN_H, "Atualizar", self, NPCZ_RosterWindow.onRefresh,
        { icon = "refresh" })
    self.eventsBtn = RZUI.Button:new(0, 0, 100, BTN_H, "Eventos", self, NPCZ_RosterWindow.onEvents, { icon = "gear" })
    self.eventsBtn.tooltip = "Eventos de NPC: locais, eventos automaticos e eventos ativos (admin)"
    self.eventsBtn:setVisible(false)
    self.charsBtn = RZUI.Button:new(0, 0, 100, BTN_H, "Personagens", self, NPCZ_RosterWindow.onChars, { icon = "user" })
    self.charsBtn.tooltip = "Personagens: NPCs da historia com aparencia, falas, conversa e loja editaveis (admin)"
    self.charsBtn:setVisible(false)
    self.clearBtn = RZUI.Button:new(0, 0, 100, BTN_H, "Limpar log", self, NPCZ_RosterWindow.onClearLog,
        { kind = "danger", icon = "trash" })
    self.clearBtn.tooltip = "Apaga todos os registros do log de mortes (admin)"
    self.clearBtn:setVisible(false)

    self.search.font = T.font.body
    self.search:initialise()
    self.search:instantiate()
    self.search:setPlaceholderText("Buscar por nome ou posto...")
    self.search:setClearButton(true)
    UI.styleEntry(self.search)
    for _, el in ipairs({ self.allBtn, self.attnBtn, self.search, self.refreshBtn, self.eventsBtn, self.charsBtn, self.clearBtn }) do
        self:addChild(el)
    end

    self.list = RZUI.List:new(0, 0, LIST_W, 100)
    self.list:setBackground("content")
    self.list.rowH = ROW_H
    self.list:setRowRenderer(drawRow)
    self.list:setOnSelect(self, NPCZ_RosterWindow.onPick)
    self.list:setOnDoubleClick(self, NPCZ_RosterWindow.onOpen)
    self:addChild(self.list)

    self.detail = NPCZ_RosterDetail:new(0, 0, 100, 100, self)
    self.detail:initialise()
    self:addChild(self.detail)

    self.logDetail = NPCZ_KillLogDetail:new(0, 0, 100, 100, self)
    self.logDetail:initialise()
    self.logDetail:setVisible(false)
    self:addChild(self.logDetail)

    self:layout()
    self:paintFilter()
end

-- Outposts, the kill log, and (staff) events; counts when known.
function NPCZ_RosterWindow:setTabLabels(outposts, events)
    local function count(n) return n and (" (" .. n .. ")") or "" end
    local tabs = { { id = "outpost", label = (self.staff and "NPCs de outpost" or "NPCs") .. count(outposts) } }
    if self.staff then tabs[#tabs + 1] = { id = "event", label = "NPCs de evento" .. count(events) } end
    tabs[#tabs + 1] = { id = "log", label = "Log de mortes" .. count(Log.receivedAt and #Log.entries or nil) }
    self.tabBar:setTabs(tabs)
    self.tabBar:setActive(self.tab, true)
end

function NPCZ_RosterWindow:onClearLog()
    if not Log.staff then return end
    local n = #Log.entries
    C.confirm("Apagar TODOS os " .. n .. " registro(s) do log de mortes?\n\nNao da para desfazer.", function()
        C.send("killLogClear", {})
    end)
end

function NPCZ_RosterWindow:selectedLogEntry()
    return Log.get(self.selectedSeq)
end

function NPCZ_RosterWindow:paintFilter()
    self.allBtn:setKind(self.onlyAttention and "neutral" or "primary")
    self.attnBtn:setKind(self.onlyAttention and "primary" or "neutral")
    self.tabBar:setActive(self.tab, true)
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

function NPCZ_RosterWindow:onTab(id)
    local wasLog = self.tab == "log"
    self.tab = id
    self:paintFilter()
    self.shownVersion = -1
    self.shownLogVersion = -1
    if (id == "log") ~= wasLog then self:layout() end
    if id == "log" then Log.request() end
end

function NPCZ_RosterWindow:onRefresh()
    if self.tab == "log" then
        Log.request()
    else
        Roster.request(true)
    end
end

function NPCZ_RosterWindow:onEvents()
    if NPCZ.EventsAdmin and NPCZ.EventsAdmin.open then NPCZ.EventsAdmin.open() end
end

function NPCZ_RosterWindow:onChars()
    if NPCZ.CharEditor and NPCZ.CharEditor.open then NPCZ.CharEditor.open() end
end

function NPCZ_RosterWindow:onPick(row)
    if row == nil then return end
    if self.tab == "log" then
        self.selectedSeq = row.seq
    else
        self.selectedId = row.id
    end
end

-- Double-click on a row = "Interagir" (when the NPC is close enough; else the toast says why).
function NPCZ_RosterWindow:onOpen(row)
    if self.tab == "log" then return end
    if row then
        self.selectedId = row.id
        self.detail:onDeliver()
    end
end

function NPCZ_RosterWindow:selectedRow()
    return Roster.get(self.selectedId)
end

local function matches(row, needle)
    if needle == "" then return true end
    local hay = string.lower(tostring(row.name or "") .. " " .. tostring(row.label or ""))
    return string.find(hay, needle, 1, true) ~= nil
end

-- Counts for the tab labels and the filter buttons, whatever the search says.
-- Returns the NPCs in the current tab and how many of them need attention.
function NPCZ_RosterWindow:countTabs()
    local outposts, events, attention = 0, 0, 0
    local wantEvents = self.tab == "event"
    for _, row in ipairs(Roster.list()) do
        local ev = isEventRow(row)
        if ev then events = events + 1 else outposts = outposts + 1 end
        if ev == wantEvents and Roster.urgency(row) > 0 then attention = attention + 1 end
    end
    self:setTabLabels(outposts, events)
    return wantEvents and events or outposts, attention
end

local function logMatches(entry, needle)
    if needle == "" then return true end
    local hay = string.lower(tostring(entry.name or "") .. " " .. tostring(entry.label or "") .. " "
        .. tostring(entry.killer or "") .. " " .. tostring(entry.hiredBy or ""))
    return string.find(hay, needle, 1, true) ~= nil
end

-- The kill log tab: rebuilt when the log, the search or the tab changed.
function NPCZ_RosterWindow:rebuildLog(needle)
    local filter = needle .. "|log"
    if self.shownLogVersion == Log.version and self.shownFilter == filter then return end
    self.shownLogVersion = Log.version
    self.shownFilter = filter
    -- The "Limpar log" button follows what the server says about this player.
    if self.clearBtn:getIsVisible() ~= Log.staff then self:layout() end

    local shown, keep = {}, nil
    for _, entry in ipairs(Log.entries) do
        if logMatches(entry, needle) then
            shown[#shown + 1] = entry
            if tostring(entry.seq) == tostring(self.selectedSeq) then keep = #shown end
        end
    end
    self.list:setItems(shown, true)
    if keep then
        self.list:setSelected(keep, true)
    elseif #shown > 0 then
        self.list:setSelected(1, true)
        self.selectedSeq = shown[1].seq
    else
        self.list:setSelected(nil, true)
        self.selectedSeq = nil
    end
    self.list.items = shown
    self.list:setEmptyText(Log.receivedAt == nil and "Carregando..."
        or (#Log.entries == 0 and "Nenhuma morte registrada." or "Nada com essa busca."))
end

-- Rebuild the list only when the data, the filter or the search changed.
function NPCZ_RosterWindow:rebuild()
    local needle = string.lower(self.search:getText() or "")
    -- Tab counts (the log's included) follow both data sets.
    local countsKey = tostring(Roster.version()) .. "|" .. tostring(Log.version)
    if self.tab == "log" then
        if self.shownCounts ~= countsKey then
            self.shownCounts = countsKey
            self:countTabs()
        end
        return self:rebuildLog(needle)
    end
    local filter = tostring(self.onlyAttention) .. "|" .. needle .. "|" .. self.tab
    if self.shownVersion == Roster.version() and self.shownFilter == filter and self.shownCounts == countsKey then return end
    self.shownCounts = countsKey
    self.shownVersion = Roster.version()
    self.shownFilter = filter

    local wantEvents = self.tab == "event"
    local inTab, attention = self:countTabs()
    local allTitle, attnTitle = "Todos (" .. inTab .. ")", "Atencao (" .. attention .. ")"
    if self.allBtn:getTitle() ~= allTitle or self.attnBtn:getTitle() ~= attnTitle then
        self.allBtn:setTitle(allTitle)
        self.attnBtn:setTitle(attnTitle)
        self:layout()
    end

    local shown, keep = {}, nil
    for _, row in ipairs(Roster.list()) do
        if isEventRow(row) == wantEvents
            and (not self.onlyAttention or Roster.urgency(row) > 0) and matches(row, needle) then
            shown[#shown + 1] = row
            if tostring(row.id) == tostring(self.selectedId) then keep = #shown end
        end
    end
    self.list:setItems(shown, true)
    if keep then
        self.list:setSelected(keep, true)
    elseif #shown > 0 then
        self.list:setSelected(1, true)
        self.selectedId = shown[1].id
    else
        self.list:setSelected(nil, true)
        self.selectedId = nil
    end
    self.list.items = shown
    self.list:setEmptyText(#Roster.list() == 0 and "Nenhum NPC para acompanhar." or "Nada com esse filtro.")
end

function NPCZ_RosterWindow:update()
    RZUI.Window.update(self)
    if self.list and self.staff ~= Roster.isStaff() and not self.isCollapsed then
        self.staff = Roster.isStaff()
        if not self.staff and self.tab == "event" then self.tab = "outpost" end
        self.shownFilter = nil
        self.shownCounts = nil
        self:setTabLabels(nil, nil)
        self:layout()
    end
    -- The kill log, while its tab is open.
    if self.tab == "log" and not self.isCollapsed and NPCZ.msNow() - Log.requestedAt >= LOG_POLL_MS then
        Log.request()
    end
    if self.eventsBtn then
        local show = Roster.isStaff() and NPCZ.EventsAdmin ~= nil and NPCZ.EventsAdmin.open ~= nil
            and self.tab ~= "log"
        local showChars = Roster.isStaff() and NPCZ.CharEditor ~= nil and NPCZ.CharEditor.open ~= nil
            and self.tab ~= "log"
        if self.charsBtn and self.charsBtn:getIsVisible() ~= showChars then
            self.charsBtn:setVisible(showChars)
            self:layout()
        end
        if self.eventsBtn:getIsVisible() ~= show then
            self.eventsBtn:setVisible(show)
            self:layout()
        end
    end
    if self.refreshAfter and NPCZ.msNow() >= self.refreshAfter then
        self.refreshAfter = nil
        Roster.request(true)
    end
    self:rebuild()
end

function NPCZ_RosterWindow:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed or not self.cardY then return end
    -- When the numbers are from, in the title bar, left of its buttons.
    local at = Roster.receivedAt()
    local text = "aguardando..."
    if at then
        local seconds = math.max(0, math.floor((NPCZ.msNow() - at) / 1000))
        text = "atualizado ha " .. seconds .. "s"
    end
    local th = self:titleBarHeight()
    -- Right-aligned, ending left of the title-bar buttons (the leftmost one wins).
    local edge = self.width
    for _, btn in ipairs({ self.closeButton, self.collapseButton, self.pinButton, self.infoButton }) do
        if btn and btn:getIsVisible() then edge = math.min(edge, btn:getX()) end
    end
    D.text(self, text, edge - T.space.md, math.floor((th - T.accentLine - FH_META) / 2), "dim", "meta", "right")
    D.fill(self, self.cardX, self.cardY, self.cardW, self.cardH, "card", "card")
    D.outline(self, self.cardX, self.cardY, self.cardW, self.cardH, "card", "border")
end

function NPCZ_RosterWindow:close()
    ISCollapsableWindow.close(self)
    lastWindowX, lastWindowY = self:getX(), self:getY()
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
        UI.window = NPCZ_RosterWindow:new(lastWindowX or math.floor((sw - WIN_W) / 2), 0)
        UI.window:initialise()
        UI.window:addToUIManager()
        UI.window:setY(lastWindowY or math.max(16, math.floor((sh - UI.window.height) / 2)))
    end
    if selectId then
        UI.window.selectedId = selectId
        -- Open on the tab the NPC is in.
        local row = Roster.get(selectId)
        if row then
            local wasLog = UI.window.tab == "log"
            UI.window.tab = (isEventRow(row) and UI.window.staff) and "event" or "outpost"
            UI.window:paintFilter()
            if wasLog then UI.window:layout() end
        end
        UI.window.shownVersion = -1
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
