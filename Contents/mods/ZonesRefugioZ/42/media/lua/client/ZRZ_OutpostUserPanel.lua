-- Zones Refugio Z: "Meus outposts", aberto pelo painel do jogador (o botao
-- "Informacoes dos Outposts" do ISUserPanelUI, que fica no arquivo classico).
--
-- Resumo da faccao no padrao do servidor (RZ_UIKit): totais no topo
-- (OutCoin, postos, energia baixa, disputa, tesouro somado) e uma linha por
-- posto com energia, horas restantes, gerador, estoque e tesouro. Os mais
-- urgentes primeiro. So le: manutencao continua dentro do posto.
--
-- Tambem avisa, uma vez por sessao, quando um posto da faccao esta abaixo do
-- limite de energia baixa do servidor (o mesmo do alerta do pager), mesmo
-- para quem nao carrega o pager. O alerta com som do servidor nao muda.
--
-- Sem o kit ativo, ZRZ.Outposts.UserPanel.open continua abrindo a janela
-- classica (ZRZ_OutpostUserPanelClassic.lua).

if isServer() and not isClient() then return end

require "ZRZ_OutpostUI"
require "ZRZ_OutpostClient"
require "ZRZ_OutpostUserPanelClassic"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostUserPanelLoaded then return end
ZRZ._outpostUserPanelLoaded = true

local Data = ZRZ.OutpostUIData

ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.UserPanel = ZRZ.Outposts.UserPanel or {}
ZRZ.Outposts.MyOutposts = ZRZ.Outposts.MyOutposts or {}
local U = ZRZ.Outposts.MyOutposts

local function tr(key, fallback, ...)
    local params = { ... }
    local text = getText and getText(key, unpack(params)) or key
    if text == nil or text == key then
        text = tostring(fallback or key)
        for i, value in ipairs(params) do
            text = string.gsub(text, "%%" .. i, function() return tostring(value) end)
        end
    end
    return text
end
U.tr = tr

local function kitActive()
    local mods = getActivatedMods and getActivatedMods() or nil
    if mods and mods.contains and not mods:contains("RZ_UIKit") then return false end
    pcall(require, "RZUI/Window")
    pcall(require, "RZUI/Button")
    pcall(require, "RZUI/List")
    pcall(require, "RZUI/Icons")
    pcall(require, "RZUI/Toast")
    return RZUI ~= nil and RZUI.Window ~= nil and RZUI.Button ~= nil and RZUI.List ~= nil and RZUI.Icons ~= nil
end
U.kitActive = kitActive

local function client() return ZRZ.Outposts and ZRZ.Outposts.Client or nil end

local function snapshot()
    local C = client()
    return C and C.getSnapshot and C.getSnapshot() or {}
end

local function requestOverview()
    local C = client()
    if C and C.sendRequest then C.sendRequest("requestPlayerOverview", {}) end
end
U.requestOverview = requestOverview

local function num(value) return math.floor(tonumber(value) or 0) end

local GEN_TEXT = {
    active = { "UI_ZRZ_OPM_GenActive", "Ligado" },
    nofuel = { "UI_ZRZ_OPM_GenNoFuel", "Sem combustivel" },
    inactive = { "UI_ZRZ_OPM_GenOff", "Desligado" },
}

--- Separador de milhar com ponto (1234567 -> "1.234.567").
function U.thousands(n)
    local s = tostring(math.floor(math.abs(tonumber(n) or 0)))
    local out = s:reverse():gsub("(%d%d%d)", "%1."):reverse()
    if out:sub(1, 1) == "." then out = out:sub(2) end
    if (tonumber(n) or 0) < 0 then out = "-" .. out end
    return out
end

local function lowLimit(opts)
    return tonumber(opts and opts.lowIntegrityAlertPercent) or 20
end

--- Linhas do resumo (PURO sobre o snapshot): postos da faccao primeiro, os
--- mais urgentes no topo (disputa, depois menos energia), e o posto onde o
--- jogador esta (de outra faccao ou livre) no fim.
function U.buildRows(snap, opts, here)
    snap = snap or {}
    local definitions = snap.definitions or {}
    local runtimes = snap.outposts or {}
    local summary = snap.factionSummary or {}
    local factionId = tostring(snap.playerFactionId or "")
    local limit = lowLimit(opts)
    local rows, seen = {}, {}

    local function add(id, mine)
        local definition = definitions[id] or {}
        local runtime = runtimes[id]
        local extra = mine and summary[id] or nil
        local owned = runtime ~= nil and runtime.status == "owned"
        local percent = runtime and math.max(0, math.min(100, Data.degradationPercent(runtime))) or 0
        local genState = tostring(runtime and runtime.lastSeenGeneratorState or "missing")
        local adminPowered = runtime and runtime.generator and runtime.generator.adminPowered == true
        local row = {
            outpostId = tostring(id),
            mine = mine,
            name = tostring(definition.name or id),
            typeId = tostring(definition.type or "base"),
            center = definition.center,
            owned = owned,
            level = math.max(1, num(runtime and runtime.level or 1)),
            percent = percent,
            hoursLeft = runtime and Data.estimatedRealHoursLeft(runtime) or 0,
            contest = runtime and runtime.contest and runtime.contest.open == true or false,
            genOk = adminPowered or genState == "active",
            genState = adminPowered and "admin" or genState,
            totalItems = extra and num(extra.totalItems) or nil,
            maxItems = extra and num(extra.maxItems) or nil,
            treasury = extra and num(extra.treasuryBalance) or nil,
            earned = extra and num(extra.treasuryEarned) or nil,
            autoMaintain = extra and extra.autoMaintain == true or false,
            zombies = extra and extra.hasZombiesNearby == true or false,
        }
        row.low = mine and owned and percent < limit
        rows[#rows + 1] = row
        seen[tostring(id)] = true
    end

    if factionId ~= "" then
        for id, runtime in pairs(runtimes) do
            if tostring(runtime and runtime.ownerFactionId or "") == factionId then add(id, true) end
        end
    end
    table.sort(rows, function(a, b)
        if a.contest ~= b.contest then return a.contest end
        if math.abs(a.percent - b.percent) > 0.5 then return a.percent < b.percent end
        return a.name < b.name
    end)
    if here and not seen[tostring(here)] and definitions[here] then add(here, false) end
    return rows
end

--- Totais do topo (PURO).
function U.totals(rows)
    local t = { mine = 0, low = 0, contest = 0, treasury = 0, earned = 0, noGen = 0 }
    for _, row in ipairs(rows or {}) do
        if row.mine then
            t.mine = t.mine + 1
            if row.low then t.low = t.low + 1 end
            if row.contest then t.contest = t.contest + 1 end
            if row.owned and not row.genOk then t.noGen = t.noGen + 1 end
            t.treasury = t.treasury + (row.treasury or 0)
            t.earned = t.earned + (row.earned or 0)
        end
    end
    return t
end

--- Postos da faccao abaixo do limite que ainda nao foram avisados nesta
--- sessao (PURO; `warned` e atualizado). Um posto que volta acima do limite
--- pode avisar de novo depois.
function U.pendingAlerts(snap, opts, warned)
    local out = {}
    for _, row in ipairs(U.buildRows(snap, opts, nil)) do
        if row.low then
            if not warned[row.outpostId] then
                warned[row.outpostId] = true
                out[#out + 1] = row
            end
        else
            warned[row.outpostId] = nil
        end
    end
    return out
end

U.warned = U.warned or {}

local function hoursText(value) return string.format("%.1f", tonumber(value) or 0) end

local function showAlert(row)
    local text = tr("UI_ZRZ_OPU_LowAlert", "Outpost %1 com pouca energia: %2% (~%3 h).",
        row.name, tostring(math.floor(row.percent + 0.5)), hoursText(row.hoursLeft))
    if kitActive() and RZUI.Toast and RZUI.Toast.show then
        RZUI.Toast.show(text, "warn")
    end
    local C = client()
    if C and C.showHalo then C.showHalo(text, 255, 200, 90) end
end

local function onOverview(snap)
    local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
    for _, row in ipairs(U.pendingAlerts(snap, opts, U.warned)) do showAlert(row) end
end
U.onOverview = onOverview

-- ================================================================ janela

local Window = nil

local function defineWindow()
    if Window then return Window end
    local T, D, I = RZUI.T, RZUI.Draw, RZUI.Icons
    local PAD = T.pad
    local GAP = T.space.sm
    local BTN = T.btnH
    local CHIP_H = T.snap(T.fontH.body + T.space.sm)
    local ART = 32
    local BAR_H = 8
    local ROW_H = T.snap(math.max(ART + T.space.md, 2 * T.fontH.body + T.space.xs + BAR_H + T.space.md))
    local LIST_ROWS = 5
    local WIDTH = 640

    local ART_PATH = "media/ui/ZonesRefugioZ/Manager/"
    local arts = {}
    local function art(name)
        if arts[name] == nil then arts[name] = getTexture(ART_PATH .. name .. ".png") or false end
        return arts[name] or nil
    end

    Window = RZUI.Window:derive("ZRZ_MyOutpostsWindow")

    function Window:new(x, y)
        local o = RZUI.Window.new(self, x, y, WIDTH, 400, tr("UI_ZRZ_OPU_Title", "Meus outposts"))
        o.titleIcon = "map_pin"
        o.rows = {}
        o.lastGeneration = nil
        o.nextRefreshAt = 0
        return o
    end

    local function button(self, title, onClick, kind, icon, tip)
        local b = RZUI.Button:new(0, 0, 100, BTN, title, self, onClick, { kind = kind or "neutral", icon = icon })
        b:initialise()
        b:instantiate()
        if tip then b:setTooltip(tip) end
        self:addChild(b)
        return b
    end

    local function statusOf(row)
        if not row.owned then return tr("UI_ZRZ_OPM_StateFree", "Livre"), "dim" end
        if row.contest then return tr("UI_ZRZ_OPM_StateContest", "Em disputa"), "bad" end
        if row.low then return tr("UI_ZRZ_OPU_StateLow", "Pouca energia"), "bad" end
        if row.percent <= 40 then return tr("UI_ZRZ_OPM_StateWarn", "Precisa de manutencao"), "warn" end
        return tr("UI_ZRZ_OPM_StateSafe", "Seguro"), "good"
    end

    local function barColor(row)
        if not row.owned then return "dim" end
        if row.low or row.percent <= 20 then return "bad" end
        if row.percent <= 40 then return "warn" end
        return "good"
    end

    local function detailLine(row)
        local gen = GEN_TEXT[row.genState]
        local genText = row.genState == "admin" and tr("UI_ZRZ_OPM_GenAdmin", "Energia do admin")
            or (gen and tr(gen[1], gen[2])) or tr("UI_ZRZ_OPM_GenMissing", "Sem gerador")
        local parts = {
            tr("UI_ZRZ_OPU_Level", "Nivel %1", row.level),
            tr("UI_ZRZ_OPU_Gen", "Gerador: %1", genText),
        }
        if row.totalItems then
            parts[#parts + 1] = tr("UI_ZRZ_OPU_Stock", "Estoque %1/%2", row.totalItems, row.maxItems or 0)
        end
        if row.treasury then
            parts[#parts + 1] = tr("UI_ZRZ_OPU_Treasury", "Tesouro $%1", U.thousands(row.treasury))
        end
        if not row.mine then parts[#parts + 1] = tr("UI_ZRZ_OPU_Here", "voce esta aqui") end
        return table.concat(parts, "  -  ")
    end

    local function outpostRow(list, row, index, x, y, w, h, selected, hover)
        local left = x + T.accentBar + T.space.sm
        local suffix = (not row.owned and "_free") or ((row.contest or row.percent <= 40) and "_danger") or "_active"
        local tex = art(row.typeId .. suffix) or art("base" .. suffix) or art("base_active")
        if tex then
            list:drawTextureScaledAspect(tex, left, y + math.floor((h - ART) / 2), ART, ART, 1, 1, 1, 1)
        end
        local tx = left + ART + T.space.md
        local right = x + w - T.space.md
        local top = y + math.floor((h - (2 * T.fontH.body + T.space.xs + BAR_H)) / 2)

        local status, statusColor = statusOf(row)
        local statusW = D.textW(status, "body")
        D.text(list, D.truncate(row.name, right - tx - statusW - T.space.md - 20, "body"), tx, top, "text", "body")
        D.text(list, status, right, top, statusColor, "body", "right")
        local warnIcon = row.contest and "sword" or (row.low and "warning") or (row.zombies and "skull") or nil
        if warnIcon then
            I.draw(list, warnIcon, right - statusW - 20, top + math.floor((T.fontH.body - 16) / 2), 16, statusColor)
        end

        local power = tr("UI_ZRZ_OPU_Power", "%1% (~%2 h)", tostring(math.floor(row.percent + 0.5)), hoursText(row.hoursLeft))
        local powerW = D.textW(power, "body")
        D.text(list, D.truncate(detailLine(row), right - tx - powerW - T.space.md, "body"), tx, top + T.fontH.body,
            row.owned and not row.genOk and "warn" or "label", "body")
        D.text(list, power, right, top + T.fontH.body, "label", "body", "right")
        D.bar(list, tx, top + 2 * T.fontH.body + T.space.xs, right - tx, BAR_H, row.percent, barColor(row))
    end

    function Window:createChildren()
        RZUI.Window.createChildren(self)
        local cx, cy, cw = self:contentRect()
        local L = {}
        self.L = L
        L.chipY = cy
        local y = cy + CHIP_H + GAP
        self.list = RZUI.List:new(cx, y, cw, ROW_H * LIST_ROWS)
        self.list.rowH = ROW_H
        self.list:setRowRenderer(outpostRow)
        self.list:setBackground("content")
        self.list:setOnSelect(self, function(win) win:refreshButtons() end)
        self.list:setOnDoubleClick(self, function(win) win:onMap() end)
        self:addChild(self.list)
        y = y + ROW_H * LIST_ROWS + GAP

        local third = math.floor((cw - 2 * T.space.xs) / 3)
        self.mapBtn = button(self, tr("UI_ZRZ_OPU_Map", "Ver no mapa"), Window.onMap, "neutral", "map_pin",
            tr("UI_ZRZ_OPU_MapTip", "Abre o mapa centrado no outpost escolhido."))
        self.manageBtn = button(self, tr("UI_ZRZ_OPU_Manage", "Gerenciar"), Window.onManage, "primary", "gear")
        self.refreshBtn = button(self, tr("UI_ZRZ_OPI_Refresh", "Atualizar"), Window.onRefresh, "neutral", "refresh",
            tr("UI_ZRZ_OPI_RefreshTip", "Pede ao servidor os dados atuais dos postos."))
        local x = cx
        for _, b in ipairs({ self.mapBtn, self.manageBtn, self.refreshBtn }) do
            b:setX(x); b:setY(y); b:setWidth(third)
            x = x + third + T.space.xs
        end
        self.refreshBtn:setWidth(cx + cw - self.refreshBtn:getX())
        y = y + BTN + GAP
        L.footerY = y
        y = y + T.snap(T.fontH.meta + T.space.xs)
        self:setHeight(y + T.padWindow - T.space.xs)
        self:refresh()
    end

    function Window:hereId()
        local player = getPlayer()
        if not player then return nil end
        local snap = snapshot()
        local here = ZRZ.findOutpostDefinitionAt(snap.definitions or {}, player:getX(), player:getY(), player:getZ())
        return here and tostring(here.id) or nil
    end

    function Window:refresh()
        local snap = snapshot()
        local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
        self.nextRefreshAt = (getTimestampMs and getTimestampMs() or 0) + 1000
        local keep = self.list:getSelected()
        keep = keep and keep.outpostId
        self.rows = U.buildRows(snap, opts, self:hereId())
        self.totals = U.totals(self.rows)
        self.ruby = num(snap.playerFactionState and snap.playerFactionState.rubyBalance)
        self.hasFaction = tostring(snap.playerFactionId or "") ~= ""
        self.list:setItems(self.rows, true)
        self.list:setSelected(nil, true)
        for index, row in ipairs(self.rows) do
            if row.outpostId == keep then self.list:setSelected(index, true) break end
        end
        self.list:setEmptyText(tr(self.hasFaction and "UI_ZRZ_OPI_None" or "UI_ZRZ_OPI_NoneNoFaction",
            self.hasFaction and "Nenhum posto da sua faccao e nenhum posto aqui." or "Voce nao tem faccao e nao esta em um posto."))
        self:refreshButtons()
    end

    function Window:refreshButtons()
        local row = self.list:getSelected()
        local pick = row == nil and tr("UI_ZRZ_OPU_WhyPick", "Escolha um outpost da lista.") or nil
        self.mapBtn:setEnable(pick == nil and row.center ~= nil)
        self.mapBtn:setTooltip(pick or tr("UI_ZRZ_OPU_MapTip", "Abre o mapa centrado no outpost escolhido."))
        local why = pick
        if why == nil and row.outpostId ~= self:hereId() then why = tr("UI_ZRZ_OPM_WhyInside", "Entre no outpost.") end
        self.manageBtn:setEnable(why == nil)
        self.manageBtn:setTooltip(why or tr("UI_ZRZ_OPU_ManageTip", "Abre o gerenciador deste outpost."))
    end

    function Window:update()
        RZUI.Window.update(self)
        local snap = snapshot()
        local generation = tostring(num(snap.stateRevision)) .. ":" .. tostring(num(snap.snapshotGeneration))
        local now = getTimestampMs and getTimestampMs() or 0
        if generation ~= self.lastGeneration or now >= self.nextRefreshAt then
            self.lastGeneration = generation
            self:refresh()
        end
    end

    local function chipW(icon, text)
        return D.textW(text, "body") + (icon and 22 or 0) + T.space.md * 2
    end

    local function chip(self, x, y, icon, text, color)
        local w = chipW(icon, text)
        D.panel(self, x, y, w, CHIP_H, "chip", "content", "border")
        local tx = x + T.space.md
        if icon then
            I.draw(self, icon, tx, y + math.floor((CHIP_H - 16) / 2), 16, color or "label")
            tx = tx + 22
        end
        D.text(self, text, tx, y + math.floor((CHIP_H - T.fontH.body) / 2), color == "gold" and "gold" or "text", "body")
        return x + w + GAP
    end

    function Window:prerender()
        RZUI.Window.prerender(self)
        if self.isCollapsed or not self.totals then return end
        local cx, _, cw = self:contentRect()
        local t = self.totals
        -- Em ordem de importancia; o que nao cabe na linha fica de fora.
        local chips = {
            { "coin", tr("UI_ZRZ_OPU_SumRuby", "OutCoin: %1", U.thousands(self.ruby)), "gold" },
            { "map_pin", tr("UI_ZRZ_OPU_SumMine", "Postos: %1", t.mine) },
        }
        if t.low > 0 then chips[#chips + 1] = { "warning", tr("UI_ZRZ_OPU_SumLow", "Pouca energia: %1", t.low), "bad" } end
        if t.contest > 0 then chips[#chips + 1] = { "sword", tr("UI_ZRZ_OPU_SumContest", "Em disputa: %1", t.contest), "bad" } end
        if t.noGen > 0 then chips[#chips + 1] = { "bulb", tr("UI_ZRZ_OPU_SumNoGen", "Sem gerador: %1", t.noGen), "warn" } end
        if t.treasury > 0 then
            chips[#chips + 1] = { "chart", tr("UI_ZRZ_OPU_SumTreasury", "Tesouros: $%1", U.thousands(t.treasury)), "gold" }
        end
        local x = cx
        for _, c in ipairs(chips) do
            if x + chipW(c[1], c[2]) <= cx + cw then x = chip(self, x, self.L.chipY, c[1], c[2], c[3]) end
        end
        D.text(self, D.truncate(tr("UI_ZRZ_OPI_ReadOnly", "Somente leitura. Manutencao so dentro do posto."), cw, "meta"),
            cx, self.L.footerY, "dim", "meta")
    end

    function Window:onMap()
        local row = self.list:getSelected()
        if not row or not row.center then return end
        local A = ZRZ.Outposts.Admin
        if A and A.showOnMap then A.showOnMap(row.center) end
    end

    function Window:onManage()
        local row = self.list:getSelected()
        if not row or row.outpostId ~= self:hereId() then return end
        if ZRZ_OutpostManagerPanel and ZRZ_OutpostManagerPanel.openPanel then ZRZ_OutpostManagerPanel.openPanel(row.outpostId) end
    end

    function Window:onRefresh()
        requestOverview()
        self.nextRefreshAt = 0
    end

    function Window:close()
        if U.instance == self then U.instance = nil end
        self:setVisible(false)
        self:removeFromUIManager()
    end

    return Window
end

function U.open()
    requestOverview()
    local Win = defineWindow()
    local win = U.instance
    if not win then
        local core = getCore()
        win = Win:new(0, 0)
        win:initialise()
        win:instantiate()
        win:setX(math.floor((core:getScreenWidth() - win:getWidth()) / 2))
        win:setY(math.floor((core:getScreenHeight() - win:getHeight()) / 2))
        U.instance = win
    end
    win:addToUIManager()
    win:setVisible(true)
    win:bringToTop()
    return win
end

-- O botao do painel do jogador chama ZRZ.Outposts.UserPanel.open: com o kit,
-- a janela nova; sem ele, a classica.
local UserPanel = ZRZ.Outposts.UserPanel
if not UserPanel.zrzKitWrapped then
    UserPanel.zrzKitWrapped = true
    local classicOpen = UserPanel.open
    function UserPanel.open()
        if kitActive() then return U.open() end
        if classicOpen then return classicOpen() end
    end
end

-- ================================================= aviso ao entrar no jogo

do
    local C = client()
    if C then C.onPlayerOverview = onOverview end
end

-- Pede o resumo uma vez, um pouco depois de entrar (o servidor ja mandou o
-- estado inicial); a resposta dispara o aviso dos postos com pouca energia.
local LOGIN_DELAY_MS = 20000
local loginAt = nil
local function loginTick()
    local now = getTimestampMs and getTimestampMs() or 0
    if loginAt == nil then loginAt = now + LOGIN_DELAY_MS end
    if now < loginAt then return end
    Events.OnTick.Remove(loginTick)
    if getPlayer() then requestOverview() end
end
if Events and Events.OnGameStart then
    Events.OnGameStart.Add(function() Events.OnTick.Add(loginTick) end)
end
