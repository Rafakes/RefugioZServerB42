-- Zones Refugio Z: o Gerenciador do outpost (o que a faccao dona abre).
--
-- Mesmo conteudo da janela classica (ZRZ_OutpostManagerClassic.lua), no
-- padrao do servidor (RZ_UIKit): cabecalho com o estado e o OutCoin da
-- faccao, abas Resumo / Estoque / Loja / Deposito / Equipe / Faccao, barras
-- com cor de estado e botoes que dizem no tooltip por que estao bloqueados.
--
-- Sem o kit ativo, ZRZ_OutpostManagerPanel.openPanel continua abrindo a
-- janela classica. A janela so le e pede: toda acao e um comando que o
-- servidor confere (os mesmos de antes).

if isServer() and not isClient() then return end

require "ISUI/ISTextEntryBox"
require "ISUI/ISModalDialog"
require "ZRZ_OutpostNPCShared"
require "ZRZ_OutpostUI"
require "ZRZ_OutpostArea"
require "ZRZ_OutpostManagerClassic"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostManagerLoaded then return end
ZRZ._outpostManagerLoaded = true

local Data = ZRZ.OutpostUIData
local N = ZRZ.Outposts.NPC

ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.Manager = ZRZ.Outposts.Manager or {}
local M = ZRZ.Outposts.Manager
M.instances = M.instances or {}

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
M.tr = tr

-- O require do kit vem depois de conferir que ele esta ativo: um require que
-- falha marca o mod inteiro com [ERRORS] no menu, mesmo dentro de pcall.
local function kitActive()
    local mods = getActivatedMods and getActivatedMods() or nil
    if mods and mods.contains and not mods:contains("RZ_UIKit") then return false end
    pcall(require, "RZUI/Window")
    pcall(require, "RZUI/TabBar")
    pcall(require, "RZUI/Button")
    pcall(require, "RZUI/List")
    pcall(require, "RZUI/Icons")
    pcall(require, "RZUI/Toast")
    return RZUI ~= nil and RZUI.Window ~= nil and RZUI.TabBar ~= nil and RZUI.Button ~= nil
        and RZUI.List ~= nil and RZUI.Icons ~= nil
end
M.kitActive = kitActive

-- ================================================================ dados

local DEPOT_MODULE = "ZonesRefugioZOutpostDepot"
local DEPOT_FLUID = "Petrol"
local DEPOT_PART = "Base.ElectronicsScrap"
local REFRESH_MS = 1000
local AREA_VIEW_RANGE = 80   -- tiles: o chao mais longe nao esta carregado

local TABS = {
    { id = "summary", key = "UI_ZRZ_OPM_TabSummary", fallback = "Resumo", icon = "home" },
    { id = "stock", key = "UI_ZRZ_OPM_TabStock", fallback = "Estoque", icon = "backpack" },
    { id = "shop", key = "UI_ZRZ_OPM_TabShop", fallback = "Loja", icon = "coin" },
    { id = "depot", key = "UI_ZRZ_OPM_TabDepot", fallback = "Deposito", icon = "fuel" },
    { id = "staff", key = "UI_ZRZ_OPM_TabStaff", fallback = "Equipe", icon = "users" },
    { id = "faction", key = "UI_ZRZ_OPM_TabFaction", fallback = "Faccao", icon = "shield" },
}

local STAFF_KIND = {
    keeper = { title = "UI_ZRZ_OPM_Keeper", desc = "UI_ZRZ_OPM_KeeperDesc", tip = "UI_ZRZ_OPM_KeeperTip", icon = "Keeper" },
    clerk = { title = "UI_ZRZ_OPM_Clerk", desc = "UI_ZRZ_OPM_ClerkDesc", icon = "Clerk", fallback = "Keeper" },
    merc = { title = "UI_ZRZ_OPM_Merc", desc = "UI_ZRZ_OPM_MercDesc", icon = "Merc" },
}

local STAFF_STATE = {
    active = { "UI_ZRZ_OPM_StaffWorking", "good" },
    hungry = { "UI_ZRZ_OPM_StaffHungry", "warn" },
    starving = { "UI_ZRZ_OPM_StaffStarving", "bad" },
}

local ART_PATH = "media/ui/ZonesRefugioZ/Manager/"
local arts = {}
local function art(name)
    if arts[name] == nil then
        arts[name] = getTexture(ART_PATH .. name .. ".png") or false
    end
    return arts[name] or nil
end

local function staffArt(kind, hired)
    local spec = STAFF_KIND[kind]
    local suffix = hired and "" or "Off"
    return art(spec.icon .. suffix) or (spec.fallback and art(spec.fallback .. suffix)) or nil
end

local function client() return ZRZ.Outposts and ZRZ.Outposts.Client or nil end

local function snapshot()
    local C = client()
    return C and C.getSnapshot and C.getSnapshot() or {}
end

local function send(command, args)
    local C = client()
    if C and C.sendRequest then C.sendRequest(command, args) end
end

local function num(value) return math.floor(tonumber(value) or 0) end
local function str(value) return tostring(num(value)) end
local function hours(value) return string.format("%.1f", tonumber(value) or 0) end
local function pct(value) return tostring(math.floor((tonumber(value) or 0) + 0.5)) .. "%" end
local function litres(value) return string.format("%.1f", tonumber(value) or 0) end

local function playerName()
    local player = getPlayer()
    if player == nil then return "" end
    local ok, name = pcall(function() return tostring(player:getUsername() or "") end)
    return ok and name or ""
end

local function isTreasurer(runtime)
    local me = string.lower(playerName())
    if me == "" then return false end
    for _, user in ipairs(runtime and runtime.treasurerUsers or {}) do
        if string.lower(tostring(user)) == me then return true end
    end
    return false
end

local function playerInside(snap, outpostId)
    local player = getPlayer()
    if player == nil then return false end
    local here = ZRZ.findOutpostDefinitionAt(snap.definitions or {}, player:getX(), player:getY(), player:getZ())
    return here ~= nil and tostring(here.id) == tostring(outpostId)
end

--- Cor de estado (token) da integridade em %.
function M.integrityColor(percent)
    percent = tonumber(percent) or 0
    if percent <= 20 then return "bad" end
    if percent <= 40 then return "warn" end
    return "good"
end

--- Estado do cabecalho: texto, cor (token) e a arte do tipo de posto.
function M.headerState(loaded, owned, contestOpen, percent, outpostType)
    outpostType = tostring(outpostType or "base")
    if not loaded then return tr("UI_ZRZ_OPM_Loading", "Carregando..."), "dim", outpostType .. "_free" end
    if not owned then return tr("UI_ZRZ_OPM_StateFree", "Livre"), "dim", outpostType .. "_free" end
    if contestOpen then return tr("UI_ZRZ_OPM_StateContest", "Em disputa"), "bad", outpostType .. "_danger" end
    if (tonumber(percent) or 0) <= 40 then return tr("UI_ZRZ_OPM_StateWarn", "Precisa de manutencao"), "warn", outpostType .. "_danger" end
    return tr("UI_ZRZ_OPM_StateSafe", "Seguro"), "good", outpostType .. "_active"
end

-- O que o jogador carrega de um suprimento do deposito: litros de gasolina
-- (qualquer recipiente cujo fluido principal e gasolina) ou sucata eletronica.
local function carriedSupply(kind)
    local player = getPlayer()
    local inventory = player and player:getInventory() or nil
    if inventory == nil then return 0 end
    local total = 0
    local function walk(container, depth)
        local ok, list = pcall(function() return container:getItems() end)
        if not ok or list == nil then return end
        for index = 0, list:size() - 1 do
            local item = list:get(index)
            if item then
                if kind == "fuel" then
                    pcall(function()
                        local fluid = item:getFluidContainer()
                        local primary = fluid and fluid:getPrimaryFluid() or nil
                        if primary and tostring(primary:getFluidTypeString()) == DEPOT_FLUID then
                            total = total + (tonumber(fluid:getAmount()) or 0)
                        end
                    end)
                elseif item:getFullType() == DEPOT_PART then
                    total = total + 1
                end
                if depth < 3 and item.getInventory then
                    local okInv, inner = pcall(function() return item:getInventory() end)
                    if okInv and inner then walk(inner, depth + 1) end
                end
            end
        end
    end
    walk(inventory, 0)
    return total
end

local function walkRects(outpostId, kind)
    local hired = N.clientHired and N.clientHired(outpostId, kind) or nil
    local wander = hired and hired.wander
    return type(wander) == "table" and type(wander.rects) == "table" and wander.rects or nil
end

-- ================================================================ janela

local Window = nil

local function defineWindow()
    if Window then return Window end
    local T, D, I = RZUI.T, RZUI.Draw, RZUI.Icons
    local PAD = T.pad
    local GAP = T.space.sm
    local SMALL = T.space.xs
    local BTN = T.btnH
    local LINE = T.snap(T.fontH.body + T.space.xs)
    local HEAD = math.max(48, T.snap(T.fontH.section + T.fontH.body + T.space.sm))
    local BAR_H = 8
    local ROW_H = T.snap(math.max(24, T.fontH.body + T.space.sm))
    local STAFF_ART = 32
    local STAFF_ROW = T.snap(math.max(STAFF_ART + T.space.sm, 2 * T.fontH.body + T.space.sm))
    local LIST_ROWS = 7
    local BID_ROWS = 3
    local PRICE_W = 96
    local WIDTH = 600

    Window = RZUI.Window:derive("ZRZ_OutpostManagerWindow")

    function Window:new(x, y, outpostId, title)
        local o = RZUI.Window.new(self, x, y, WIDTH, 400, title)
        o.titleIcon = "home"
        o.outpostId = outpostId
        o.tab = "summary"
        o.view = nil
        o.lastRevision = -1
        o.lastRuntime = nil
        o.nextRefreshAt = 0
        o.selectionKey = ""
        o.dataChanged = true
        return o
    end

    local function button(self, onClick, kind, icon)
        local b = RZUI.Button:new(0, 0, 100, BTN, "", self, onClick, { kind = kind or "neutral", icon = icon })
        b:initialise()
        b:instantiate()
        self:addChild(b)
        return b
    end

    local function entry(self, text, numbers)
        local e = ISTextEntryBox:new(text or "", 0, 0, 100, BTN)
        e:initialise()
        e:instantiate()
        if numbers and e.setOnlyNumbers then e:setOnlyNumbers(true) end
        self:addChild(e)
        return e
    end

    local function place(widget, x, y, w, h)
        widget:setX(x)
        widget:setY(y)
        if w then widget:setWidth(w) end
        if h then widget:setHeight(h) end
    end

    -- Um botao de acao: titulo, liberado ou nao, e o motivo no tooltip.
    local function setAction(b, title, why, tip)
        b:setTitle(title)
        b:setEnable(why == nil)
        b:setTooltip(why or tip)
    end

    -- Linha das listas: textura do item (ou icone do kit), nome e valor a direita.
    local function itemRow(list, row, index, x, y, w, h, selected, hover)
        local tx = x + T.accentBar + T.space.sm
        local iy = y + math.floor((h - 16) / 2)
        if row.texture then
            list:drawTextureScaledAspect(row.texture, tx, iy, 16, 16, 1, 1, 1, 1)
            tx = tx + 16 + T.space.sm
        elseif row.icon then
            I.draw(list, row.icon, tx, iy, 16, "label")
            tx = tx + 16 + T.space.sm
        end
        local ty = y + math.floor((h - T.fontH.body) / 2)
        local right = row.valueText or ""
        local rw = right ~= "" and D.textW(right, "body") or 0
        local room = x + w - T.space.md - rw - T.space.md - tx
        D.text(list, D.truncate(tostring(row.displayName or row.itemId or "?"), room, "body"), tx, ty,
            selected and "text" or "text", "body")
        if right ~= "" then D.text(list, right, x + w - T.space.md, ty, "label", "body", "right") end
    end

    local function newList(self, empty)
        local list = RZUI.List:new(0, 0, 100, 100)
        list.rowH = ROW_H
        list:setRowRenderer(itemRow)
        list:setBackground("content")
        list:setEmptyText(empty)
        list:setOnSelect(self, function(win) win.selectionDirty = true end)
        self:addChild(list)
        return list
    end

    function Window:createChildren()
        RZUI.Window.createChildren(self)
        local cx, cy, cw = self:contentRect()

        self.tabs = RZUI.TabBar:new(cx, cy + HEAD + GAP, cw)
        local tabs = {}
        for _, tab in ipairs(TABS) do
            tabs[#tabs + 1] = { id = tab.id, label = tr(tab.key, tab.fallback), icon = tab.icon }
        end
        self.tabs:setTabs(tabs)
        self.tabs:setOnChange(self, function(win, id) win:setTab(id) end)
        self:addChild(self.tabs)

        -- resumo
        self.maintainBtn = button(self, Window.onMaintain, "primary", "wrench")
        self.autoBtn = button(self, Window.onAutoMaintain, "neutral", "refresh")
        self.upgradeBtn = button(self, Window.onUpgrade, "neutral", "star")
        self.generatorBtn = button(self, Window.onGenerator, "neutral", "bulb")
        self.areaBtn = button(self, Window.onShowArea, "neutral", "eye")
        -- estoque
        self.stockList = newList(self, tr("UI_ZRZ_OPM_Empty", "Vazio"))
        self.takeOneBtn = button(self, Window.onTakeOne, "neutral", "hand")
        self.takeAllBtn = button(self, Window.onTakeAll, "neutral", "backpack")
        self.sellOneBtn = button(self, Window.onSellOne, "neutral", "coin")
        self.sellAllBtn = button(self, Window.onSellAll, "neutral", "coin")
        -- loja
        self.shopList = newList(self, tr("UI_ZRZ_OPM_Empty", "Vazio"))
        self.priceEntry = entry(self, "0", true)
        self.priceBtn = button(self, Window.onSetPrice, "neutral", "edit")
        self.buyOneBtn = button(self, Window.onBuyOne, "neutral", "hand")
        self.buyAllBtn = button(self, Window.onBuyAll, "neutral", "backpack")
        -- deposito
        self.fuelBtn = button(self, Window.onDepositFuel, "neutral", "fuel")
        self.partsBtn = button(self, Window.onDepositParts, "neutral", "wrench")
        -- equipe
        self.staffBtns, self.walkBtns = {}, {}
        for _, kind in ipairs(N.KINDS) do
            local b = button(self, Window.onStaff, "neutral", "user")
            b.internal = kind
            self.staffBtns[kind] = b
            local w = button(self, Window.onWalk, "neutral", "map_pin")
            w.internal = kind
            self.walkBtns[kind] = w
        end
        -- faccao
        self.treasurerEntry = entry(self, "", false)
        self.treasurerBtn = button(self, Window.onTreasurer, "neutral", "user")
        self.distributeBtn = button(self, Window.onDistribute, "neutral", "coin")
        self.memberRateBtn = button(self, Window.onRate, "neutral", "users")
        self.memberRateBtn.internal = "member"
        self.outsiderRateBtn = button(self, Window.onRate, "neutral", "user")
        self.outsiderRateBtn.internal = "outsider"
        self.bidList = newList(self, tr("UI_ZRZ_OPM_NoBids", "Nenhum lance"))
        self.bidList:setSelectable(false)
        self.abandonBtn = button(self, Window.onAbandon, "danger", "trash")

        self.tabControls = {
            summary = { self.maintainBtn, self.autoBtn, self.upgradeBtn, self.generatorBtn, self.areaBtn },
            stock = { self.stockList, self.takeOneBtn, self.takeAllBtn, self.sellOneBtn, self.sellAllBtn },
            shop = { self.shopList, self.priceEntry, self.priceBtn, self.buyOneBtn, self.buyAllBtn },
            depot = { self.fuelBtn, self.partsBtn },
            staff = {},
            faction = { self.treasurerEntry, self.treasurerBtn, self.distributeBtn, self.memberRateBtn,
                self.outsiderRateBtn, self.bidList, self.abandonBtn },
        }
        for _, kind in ipairs(N.KINDS) do
            table.insert(self.tabControls.staff, self.staffBtns[kind])
            table.insert(self.tabControls.staff, self.walkBtns[kind])
        end

        self:layout()
        self:setTab(self.tab)
        self:refresh()
        self.dataChanged = false
    end

    -- Posicoes fixas (a janela nao muda de tamanho): todas as abas ganham a
    -- altura da mais alta, para trocar de aba nao pular nada.
    function Window:layout()
        local cx, _, cw = self:contentRect()
        local L = {}
        self.L = L
        L.cardY = self.tabs:getY() + self.tabs:getHeight()
        L.x0 = cx + PAD
        L.w0 = cw - PAD * 2
        local half = math.floor((L.w0 - SMALL) / 2)
        local x2, w2 = L.x0 + half + SMALL, L.w0 - half - SMALL
        local top = L.cardY + PAD
        L.top = top
        local heights = {}

        -- resumo: duas barras, 5 linhas, botoes
        local y = top
        L.integrityY = y
        y = y + LINE + BAR_H + PAD
        L.storageY = y
        y = y + LINE + BAR_H + PAD
        L.rowsY = y
        y = y + LINE * 5 + GAP
        place(self.maintainBtn, L.x0, y, L.w0)
        y = y + BTN + SMALL
        place(self.upgradeBtn, L.x0, y, L.w0)
        y = y + BTN + SMALL
        place(self.autoBtn, L.x0, y, half)
        place(self.generatorBtn, x2, y, w2)
        y = y + BTN + SMALL
        place(self.areaBtn, L.x0, y, L.w0)
        y = y + BTN
        heights.summary = y - top

        -- estoque
        y = top
        L.stockTitleY = y
        y = y + LINE + SMALL
        L.listH = ROW_H * LIST_ROWS
        place(self.stockList, L.x0, y, L.w0, L.listH)
        y = y + L.listH + GAP
        place(self.takeOneBtn, L.x0, y, half)
        place(self.takeAllBtn, x2, y, w2)
        y = y + BTN + SMALL
        place(self.sellOneBtn, L.x0, y, half)
        place(self.sellAllBtn, x2, y, w2)
        y = y + BTN
        heights.stock = y - top

        -- loja
        y = top
        L.shopTitleY = y
        y = y + LINE + SMALL
        place(self.shopList, L.x0, y, L.w0, L.listH)
        y = y + L.listH + GAP
        place(self.priceEntry, L.x0, y, PRICE_W)
        place(self.priceBtn, L.x0 + PRICE_W + SMALL, y, L.w0 - PRICE_W - SMALL)
        y = y + BTN + SMALL
        place(self.buyOneBtn, L.x0, y, half)
        place(self.buyAllBtn, x2, y, w2)
        y = y + BTN
        heights.shop = y - top

        -- deposito
        y = top
        L.depotTitleY = y
        y = y + LINE + GAP
        L.depotFuelY = y
        y = y + LINE + BAR_H + PAD
        L.depotPartsY = y
        y = y + LINE + BAR_H + PAD
        L.depotRowsY = y
        y = y + LINE * 3 + GAP
        place(self.fuelBtn, L.x0, y, half)
        place(self.partsBtn, x2, y, w2)
        y = y + BTN
        heights.depot = y - top

        -- equipe
        y = top
        L.staff = {}
        for index, kind in ipairs(N.KINDS) do
            if index > 1 then y = y + PAD end
            L.staff[kind] = y
            y = y + STAFF_ROW + SMALL
            place(self.staffBtns[kind], L.x0, y, half)
            place(self.walkBtns[kind], x2, y, w2)
            y = y + BTN
        end
        y = y + GAP
        L.staffReasonY = y
        y = y + LINE
        heights.staff = y - top

        -- faccao
        y = top
        L.factionRowsY = y
        y = y + LINE * 4 + GAP
        place(self.treasurerEntry, L.x0, y, half)
        place(self.treasurerBtn, x2, y, w2)
        y = y + BTN + SMALL
        place(self.distributeBtn, L.x0, y, L.w0)
        y = y + BTN + SMALL
        place(self.memberRateBtn, L.x0, y, half)
        place(self.outsiderRateBtn, x2, y, w2)
        y = y + BTN + PAD
        L.bidsTitleY = y
        y = y + LINE + SMALL
        place(self.bidList, L.x0, y, L.w0, ROW_H * BID_ROWS)
        y = y + ROW_H * BID_ROWS + GAP
        place(self.abandonBtn, L.x0, y, L.w0)
        y = y + BTN
        heights.faction = y - top

        local contentH = 0
        for _, h in pairs(heights) do contentH = math.max(contentH, h) end
        L.cardH = contentH + PAD * 2
        self:setHeight(L.cardY + L.cardH + T.padWindow)
    end

    -- ------------------------------------------------------------ estado

    function Window:data()
        local snap = snapshot()
        local id = self.outpostId
        return snap, snap.definitions and snap.definitions[id] or nil, snap.outposts and snap.outposts[id] or nil
    end

    local function selectedRow(list)
        local row = list:getSelected()
        return row
    end

    -- Recarrega a lista mantendo a selecao na mesma chave e a rolagem.
    local function fillList(list, rows, key)
        local keep = selectedRow(list)
        keep = keep and keep[key]
        list:setItems(rows, true)
        list:setSelected(nil, true)
        if keep == nil then return end
        for index, row in ipairs(rows) do
            if row[key] == keep then list:setSelected(index, true); return end
        end
    end

    -- Tudo o que o desenho usa e montado aqui, no maximo 1x/s ou quando o
    -- servidor manda uma revisao nova.
    function Window:refresh()
        local snap, definition, runtime = self:data()
        self.lastRevision = num(snap.stateRevision)
        self.nextRefreshAt = (getTimestampMs and getTimestampMs() or 0) + REFRESH_MS

        local v = {}
        local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
        local loaded = runtime ~= nil and runtime.inventory ~= nil
        local owner = Data.isOwnerFaction(snap, runtime)
        local owned = runtime ~= nil and runtime.status == "owned"
        local ruby = num(snap.playerFactionState and snap.playerFactionState.rubyBalance)
        local founder = owner and Data.isFounderPlayer(runtime)
        v.loaded = loaded

        local blocked = nil
        if not loaded then
            blocked = tr("UI_ZRZ_OPM_WhyLoading", "Carregando os dados do outpost.")
        elseif not owner then
            blocked = tr("UI_ZRZ_OPM_WhyReadOnly", "Sua faccao nao e dona deste outpost.")
        elseif not owned then
            blocked = tr("UI_ZRZ_OPM_WhyNotOwned", "O outpost nao tem dono.")
        end
        local function needRuby(cost)
            if blocked then return blocked end
            if cost > 0 and ruby < cost then
                return tr("UI_ZRZ_OPM_WhyNoRuby", "OutCoin insuficiente: %1 de %2.", tostring(ruby), tostring(cost))
            end
            return nil
        end

        local percent = loaded and Data.degradationPercent(runtime) or 0
        local contestOpen = loaded and runtime.contest and runtime.contest.open == true
        v.status, v.statusColor, v.artName = M.headerState(loaded, owned, contestOpen, percent, definition and definition.type)
        if art(v.artName) == nil then v.artName = "base_active" end
        v.ruby = tostring(ruby)
        if not loaded then
            v.sub, v.subColor = tr("UI_ZRZ_OPM_LoadingSub", "Aguardando o servidor..."), "label"
        elseif not owner then
            v.sub, v.subColor = tr("UI_ZRZ_OPM_ReadOnly", "Somente leitura"), "warn"
        else
            v.sub, v.subColor = tr("UI_ZRZ_OPM_Subtitle", "Nivel %1 - %2", str(runtime.level or 1),
                tostring(runtime.ownerFactionNameCached or "-")), "label"
        end

        self:refreshSummary(v, snap, runtime, opts, loaded, needRuby, blocked, percent)
        self:refreshStock(v, runtime, loaded, blocked)
        self:refreshShop(v, snap, definition, runtime, loaded, blocked)
        self:refreshDepot(v, snap, runtime, loaded, blocked)
        self:refreshStaff(v, snap, runtime, loaded, needRuby, blocked)
        self:refreshFaction(v, runtime, loaded, blocked, founder)
        self.view = v
    end

    function Window:refreshSummary(v, snap, runtime, opts, loaded, needRuby, blocked, percent)
        local left = loaded and Data.estimatedRealHoursLeft(runtime) or 0
        local maxHours = loaded and Data.estimatedRealHoursMax(runtime) or 0
        v.integrity = math.max(0, math.min(100, percent))
        v.integrityText = tr("UI_ZRZ_OPM_IntegrityValue", "%1 (~%2 h)", pct(percent), hours(left))
        v.integrityColor = loaded and M.integrityColor(percent) or "dim"

        local total = num(runtime and runtime.inventory and runtime.inventory.totalItems)
        local maxItems = num(runtime and runtime.inventory and runtime.inventory.maxItems)
        local full = maxItems > 0 and total >= maxItems
        v.storage = maxItems > 0 and math.max(0, math.min(100, total * 100 / maxItems)) or 0
        v.storageText = tr("UI_ZRZ_OPM_Count", "%1 / %2", tostring(total), tostring(maxItems))
        v.storageColor = full and "warn" or "info"

        local genState = tostring(runtime and (runtime.lastSeenGeneratorState
            or (runtime.generator and runtime.generator.state)) or "missing")
        local genActive = genState == "active"
        local genKey = ({ active = "UI_ZRZ_OPM_GenActive", nofuel = "UI_ZRZ_OPM_GenNoFuel",
            inactive = "UI_ZRZ_OPM_GenOff" })[genState] or "UI_ZRZ_OPM_GenMissing"
        local adminPowered = runtime and runtime.generator and runtime.generator.adminPowered == true
        if adminPowered then genKey = "UI_ZRZ_OPM_GenAdmin"; genActive = true end

        local baseRate = tonumber(opts.baseDecayPerRealHour) or 1.0
        local factor = baseRate > 0 and (Data.currentDecayRate(runtime) / baseRate) or 1
        local wearText, wearColor = tr("UI_ZRZ_OPM_WearNormal", "Normal"), "text"
        if factor > 1.05 then
            wearText, wearColor = tr("UI_ZRZ_OPM_WearFaster", "%1x mais rapido", string.format("%.1f", factor)), "warn"
        end

        local contestText, contestColor = tr("UI_ZRZ_OPM_ContestIn", "em ~%1 h", hours(Data.hoursUntilContest(runtime))), "text"
        if runtime and runtime.contest and runtime.contest.open then
            contestText, contestColor = tr("UI_ZRZ_OPM_ContestOpen", "Aberta"), "bad"
        end

        local prodText, prodColor = tr("UI_ZRZ_OPM_ProdOn", "Produzindo"), "good"
        if runtime == nil or runtime.status ~= "owned" then
            prodText, prodColor = tr("UI_ZRZ_OPM_WhyNotOwned", "O outpost nao tem dono."), "dim"
        elseif not genActive then
            prodText, prodColor = tr("UI_ZRZ_OPM_ProdNoGen", "Parada: sem gerador"), "bad"
        elseif full then
            prodText, prodColor = tr("UI_ZRZ_OPM_ProdFull", "Parada: estoque cheio"), "warn"
        end

        v.rows = {
            { "bulb", tr("UI_ZRZ_OPM_Generator", "Gerador"), tr(genKey, genState), genActive and "good" or "bad" },
            { "hourglass", tr("UI_ZRZ_OPM_Wear", "Desgaste"), wearText, wearColor },
            { "sword", tr("UI_ZRZ_OPM_Contest", "Disputa"), contestText, contestColor },
            { "gear", tr("UI_ZRZ_OPM_Production", "Producao"), prodText, prodColor },
            { "coin", tr("UI_ZRZ_OPM_Treasury", "Tesouro"), tr("UI_ZRZ_OPM_Money", "$%1", str(runtime and runtime.treasuryBalance)), "gold" },
        }

        local maintainCost = num(opts.maintenanceRubyCost)
        local restorePct = tonumber(opts.maintenanceRestorePercent) or 10
        local why = needRuby(maintainCost)
        if why == nil and percent >= 99.5 then why = tr("UI_ZRZ_OPM_WhyFull", "A integridade ja esta cheia.") end
        setAction(self.maintainBtn,
            tr("UI_ZRZ_OPM_BtnMaintain", "Manutencao (+%1 h) - %2 OutCoin", hours(maxHours * restorePct / 100), tostring(maintainCost)),
            why, tr("UI_ZRZ_OPM_TipMaintain", "Recupera %1 da integridade.", pct(restorePct)))

        local autoOn = runtime ~= nil and runtime.autoMaintain == true
        self.autoBtn:setKind(autoOn and "primary" or "neutral")
        setAction(self.autoBtn, tr(autoOn and "UI_ZRZ_OPM_BtnAutoOn" or "UI_ZRZ_OPM_BtnAutoOff", autoOn and "Auto: ligada" or "Auto: desligada"),
            blocked, opts.treasuryCoversMaintenance == true
                and tr("UI_ZRZ_OPM_TipAutoMaintainTreasury", "", pct(tonumber(opts.autoMaintainThresholdPercent) or 30),
                    tostring(maintainCost * math.max(1, num(opts.treasuryMoneyPerOutCoin))), tostring(maintainCost))
                or tr("UI_ZRZ_OPM_TipAutoMaintain", "", pct(tonumber(opts.autoMaintainThresholdPercent) or 30), tostring(maintainCost)))

        local level = math.max(1, num(runtime and runtime.level or 1))
        local maxLevel = math.max(1, num(opts.maxOutpostLevel or 5))
        local upgradeCost = num(opts.levelUpgradeRubyCost)
        if level >= maxLevel then
            setAction(self.upgradeBtn, tr("UI_ZRZ_OPM_BtnUpgradeMax", "Nivel maximo"),
                blocked or tr("UI_ZRZ_OPM_WhyMaxLevel", "Ja esta no nivel maximo."))
        else
            setAction(self.upgradeBtn, tr("UI_ZRZ_OPM_BtnUpgrade", "Subir ao nivel %1 - %2 OutCoin", tostring(level + 1), tostring(upgradeCost)),
                needRuby(upgradeCost), tr("UI_ZRZ_OPM_TipUpgrade", "+%1 h de integridade.", "6"))
        end

        local generatorBlocked = blocked
        local owner = Data.isOwnerFaction(snap, runtime)
        if loaded and runtime.status == "owned" and not owner and Data.isAdminBypass(getPlayer()) then generatorBlocked = nil end
        setAction(self.generatorBtn, tr("UI_ZRZ_OPM_BtnGenerator", "Trocar gerador"),
            generatorBlocked or (adminPowered and tr("UI_ZRZ_OPM_WhyAdminPowered", "Energia do admin.")) or nil,
            tr("UI_ZRZ_OPM_TipGenerator", ""))

        local definition = snap.definitions and snap.definitions[self.outpostId] or nil
        local player = getPlayer()
        local far = definition == nil or player == nil
            or (ZRZ.Area.distanceTo(definition.areas, player:getX(), player:getY()) or 1e9) > AREA_VIEW_RANGE
        local viewing = ZRZ.Area.isViewing(self:areaKey())
        self.areaBtn:setIcon(viewing and "eye_off" or "eye")
        setAction(self.areaBtn, tr(viewing and "UI_ZRZ_OPM_HideArea" or "UI_ZRZ_OPM_ShowArea", viewing and "Esconder area" or "Ver area"),
            (not viewing and far) and tr("UI_ZRZ_OPM_WhyFar", "Chegue mais perto do outpost.") or nil,
            tr("UI_ZRZ_OPM_TipShowArea", ""))
    end

    function Window:refreshStock(v, runtime, loaded, blocked)
        v.stockTitle = tr("UI_ZRZ_OPM_StockTitle", "Estoque")
        v.stockCount = tr("UI_ZRZ_OPM_Count", "%1 / %2", str(runtime and runtime.inventory and runtime.inventory.totalItems),
            str(runtime and runtime.inventory and runtime.inventory.maxItems))
        if self.dataChanged then
            local rows = loaded and Data.aggregateInventory(runtime) or {}
            for _, row in ipairs(rows) do row.valueText = tr("UI_ZRZ_OPM_Amount", "x%1", tostring(row.amount)) end
            fillList(self.stockList, rows, "itemId")
        end
        local why = blocked
        if why == nil and selectedRow(self.stockList) == nil then why = tr("UI_ZRZ_OPM_WhyPickStock", "Escolha um item da lista.") end
        setAction(self.takeOneBtn, tr("UI_ZRZ_OPM_TakeOne", "Pegar 1"), why)
        setAction(self.takeAllBtn, tr("UI_ZRZ_OPM_TakeAll", "Pegar todos"), why)
        setAction(self.sellOneBtn, tr("UI_ZRZ_OPM_ListOne", "Por 1 na loja"), why)
        setAction(self.sellAllBtn, tr("UI_ZRZ_OPM_ListAll", "Por todos na loja"), why)
    end

    function Window:refreshShop(v, snap, definition, runtime, loaded, blocked)
        local pricing = runtime and runtime.shop and runtime.shop.allowPlayerPricing == true
        v.shopTitle = tr("UI_ZRZ_OPM_ShopTitle", "Loja")
        v.shopPricing = tr(pricing and "UI_ZRZ_OPM_PricingOn" or "UI_ZRZ_OPM_PricingOff", pricing and "Precos livres" or "Precos fixos")
        v.shopPricingColor = pricing and "good" or "dim"
        if self.dataChanged then
            local rows = loaded and Data.aggregateListings(runtime) or {}
            for _, row in ipairs(rows) do
                row.valueText = tr("UI_ZRZ_OPM_ListingValue", "x%1 - $%2", tostring(row.amount), tostring(row.unitPrice))
            end
            fillList(self.shopList, rows, "listingId")
        end

        local row = selectedRow(self.shopList)
        local pick = row == nil and tr("UI_ZRZ_OPM_WhyPickShop", "Escolha um anuncio da lista.") or nil
        local priceWhy = blocked or pick or (not pricing and tr("UI_ZRZ_OPM_WhyPricing", "Os precos deste outpost sao fixos.")) or nil
        setAction(self.priceBtn, tr("UI_ZRZ_OPM_SetPrice", "Definir preco"), priceWhy)
        self.priceEntry:setEditable(priceWhy == nil)

        -- A caixa de preco segue a selecao, mas nunca apaga o que esta sendo digitado.
        local key = row and tostring(row.itemId) or ""
        if key ~= self.priceKey and not self.priceEntry:isFocused() then
            self.priceKey = key
            self.priceEntry:setText(row and tostring(Data.currentConfigPrice(snap, runtime, definition, row.itemId)) or "0")
        end

        local buyWhy = (not loaded and tr("UI_ZRZ_OPM_WhyLoading", "Carregando os dados do outpost.")) or pick
        setAction(self.buyOneBtn, tr("UI_ZRZ_OPM_BuyOne", "Comprar 1"), buyWhy)
        setAction(self.buyAllBtn, tr("UI_ZRZ_OPM_BuyAll", "Comprar todos"), buyWhy)
    end

    function Window:refreshDepot(v, snap, runtime, loaded, blocked)
        local options = ZRZ.getOutpostNPCOptions()
        local maxFuel = tonumber(options.depotMaxFuelLitres) or 40
        local maxParts = num(options.depotMaxScrap)
        local depot = runtime and runtime.depot or {}
        local fuel = math.max(0, tonumber(depot.fuel) or 0)
        local parts = num(depot.parts)

        v.depotTitle = tr("UI_ZRZ_OPM_DepotTitle", "Deposito do zelador")
        v.depotFuelText = tr("UI_ZRZ_OPM_DepotLitres", "%1 / %2 L", litres(fuel), litres(maxFuel))
        v.depotFuel = maxFuel > 0 and math.max(0, math.min(100, fuel * 100 / maxFuel)) or 0
        v.depotFuelColor = (maxFuel > 0 and fuel >= maxFuel) and "good" or "info"
        v.depotPartsText = tr("UI_ZRZ_OPM_Count", "%1 / %2", tostring(parts), tostring(maxParts))
        v.depotParts = maxParts > 0 and math.max(0, math.min(100, parts * 100 / maxParts)) or 0
        v.depotPartsColor = (maxParts > 0 and parts >= maxParts) and "good" or "info"

        local keeper = N.clientAvailable() and N.clientHired and N.clientHired(self.outpostId, N.KIND_KEEPER) or nil
        v.depotRows = {}
        if keeper and options.generatorService then
            v.depotRows[1] = { "check", tr("UI_ZRZ_OPM_DepotKeeper", "%1 cuida do gerador.", tostring(keeper.name or "?")), "good" }
        elseif keeper then
            v.depotRows[1] = { "warning", tr("UI_ZRZ_OPM_DepotServiceOff", "O servico do zelador esta desligado."), "warn" }
        else
            v.depotRows[1] = { "warning", tr("UI_ZRZ_OPM_DepotNoKeeper", "Sem zelador: ninguem usa o deposito."), "warn" }
        end
        v.depotRows[2] = { "fuel", tr("UI_ZRZ_OPM_DepotRefuel", "Abastece abaixo de %1.", pct(options.refuelBelowPercent)), "label" }
        v.depotRows[3] = { "wrench", tr("UI_ZRZ_OPM_DepotRepair", "Conserta abaixo de %1 (%2 por sucata).", pct(options.repairBelowPercent),
            tostring(num(options.repairPerScrap))), "label" }

        local why = blocked
        if why == nil and not playerInside(snap, self.outpostId) then why = tr("UI_ZRZ_OPM_WhyInside", "Entre no outpost.") end
        local fuelWhy, partsWhy = why, why
        if fuelWhy == nil and maxFuel <= 0 then fuelWhy = tr("UI_ZRZ_OPM_WhyDepotOff", "Deposito desligado.") end
        if fuelWhy == nil and fuel >= maxFuel - 0.001 then fuelWhy = tr("UI_ZRZ_OPM_WhyDepotFull", "Deposito cheio.") end
        if fuelWhy == nil and carriedSupply("fuel") <= 0.001 then fuelWhy = tr("UI_ZRZ_OPM_WhyNoFuel", "Voce nao carrega gasolina.") end
        if partsWhy == nil and maxParts <= 0 then partsWhy = tr("UI_ZRZ_OPM_WhyDepotOff", "Deposito desligado.") end
        if partsWhy == nil and parts >= maxParts then partsWhy = tr("UI_ZRZ_OPM_WhyDepotFull", "Deposito cheio.") end
        if partsWhy == nil and carriedSupply("parts") <= 0 then partsWhy = tr("UI_ZRZ_OPM_WhyNoParts", "Voce nao carrega sucata eletronica.") end
        setAction(self.fuelBtn, tr("UI_ZRZ_OPM_DepositFuel", "Entregar gasolina"), fuelWhy, tr("UI_ZRZ_OPM_TipDepositFuel", ""))
        setAction(self.partsBtn, tr("UI_ZRZ_OPM_DepositParts", "Entregar sucata"), partsWhy, tr("UI_ZRZ_OPM_TipDepositParts", ""))
    end

    function Window:refreshStaff(v, snap, runtime, loaded, needRuby, blocked)
        local options = ZRZ.getOutpostNPCOptions()
        local npcz = N.clientAvailable()
        local inside = playerInside(snap, self.outpostId)
        v.staff = {}
        local commonWhy = nil

        for _, kind in ipairs(N.KINDS) do
            local spec = STAFF_KIND[kind]
            local hired = npcz and N.clientHired and N.clientHired(self.outpostId, kind) or nil
            local cost, wage = N.costsOf(options, kind)
            local s = { kind = kind, title = tr(spec.title, kind), hired = hired ~= nil }
            local staffBtn, walkBtn = self.staffBtns[kind], self.walkBtns[kind]

            if hired then
                local state = STAFF_STATE[tostring(hired.state)] or STAFF_STATE.active
                s.state, s.stateColor = tr(state[1], ""), state[2]
                if num(hired.meta and hired.meta.unpaidDays) > 0 then
                    s.state, s.stateColor = tr("UI_ZRZ_OPM_StaffUnpaid", "Sem pagamento"), "bad"
                end
                s.line = tr("UI_ZRZ_OPM_StaffLine", "%1 - vida %2, comida %3, agua %4", tostring(hired.name or "?"),
                    pct(hired.hp or 100), pct(hired.food), pct(hired.water))
                staffBtn:setKind("danger")
                staffBtn:setIcon("close")
                setAction(staffBtn, tr("UI_ZRZ_OPM_Dismiss", "Dispensar %1", tostring(hired.name or "?")), blocked)
                staffBtn.hiredName = tostring(hired.name or "?")
                setAction(walkBtn, tr("UI_ZRZ_OPM_WalkArea", "Area de circulacao"),
                    blocked or (not inside and tr("UI_ZRZ_OPM_WhyInside", "Entre no outpost.")) or nil,
                    tr("UI_ZRZ_OPM_TipWalkArea", "", tostring(hired.name or "?")))
            else
                s.state, s.stateColor = tr("UI_ZRZ_OPM_Nobody", "Ninguem"), "dim"
                s.line = tr(spec.desc, "")
                local why = nil
                if not npcz then why = tr("UI_ZRZ_OPM_WhyNoNPCZ", "O mod NPCZ nao esta ativo.") end
                why = why or needRuby(cost)
                if why == nil and not inside then why = tr("UI_ZRZ_OPM_WhyInside", "Entre no outpost.") end
                commonWhy = commonWhy or why
                staffBtn:setKind("neutral")
                staffBtn:setIcon("plus")
                setAction(staffBtn, tr("UI_ZRZ_OPM_Hire", "Contratar - %1 OutCoin", tostring(cost)), why, tr(spec.tip or spec.desc, ""))
                staffBtn.hiredName = nil
                setAction(walkBtn, tr("UI_ZRZ_OPM_WalkArea", "Area de circulacao"), tr("UI_ZRZ_OPM_WhyHireFirst", "Contrate primeiro."))
            end
            s.wage = tr("UI_ZRZ_OPM_Wage", "%1/dia", tostring(wage))
            v.staff[kind] = s
        end
        v.staffReason = commonWhy
    end

    function Window:refreshFaction(v, runtime, loaded, blocked, founder)
        local names = {}
        for _, user in ipairs(runtime and runtime.treasurerUsers or {}) do names[#names + 1] = tostring(user) end
        v.factionRows = {
            { "shield", tr("UI_ZRZ_OPM_Owner", "Dona"), tostring(runtime and runtime.ownerFactionNameCached or "-"), "text" },
            { "users", tr("UI_ZRZ_OPM_Treasurers", "Tesoureiros"), #names > 0 and table.concat(names, ", ") or "-", "text" },
            { "chart", tr("UI_ZRZ_OPM_Revenue", "Receita"), tr("UI_ZRZ_OPM_Money", "$%1", str(runtime and runtime.treasuryEarned)), "gold" },
            { "wrench", tr("UI_ZRZ_OPM_TreasuryMaint", "Gasto em manutencao"),
                tr("UI_ZRZ_OPM_Money", "$%1", str(runtime and runtime.treasurySpentOnMaintenance)), "text" },
        }

        local founderWhy = blocked or (not founder and tr("UI_ZRZ_OPM_WhyFounder", "So o fundador pode fazer isso.")) or nil
        self.treasurerEntry:setEditable(founderWhy == nil)
        local typed = self.treasurerEntry:getText() or ""
        local treasurerWhy = founderWhy
        if treasurerWhy == nil and typed == "" then treasurerWhy = tr("UI_ZRZ_OPM_WhyTypeName", "Digite o nome do jogador.") end
        setAction(self.treasurerBtn, tr("UI_ZRZ_OPM_ToggleTreasurer", "Tesoureiro: sim/nao"), treasurerWhy)

        local treasury = num(runtime and runtime.treasuryBalance)
        local distributeWhy = blocked
        if distributeWhy == nil and not (founder or isTreasurer(runtime)) then distributeWhy = tr("UI_ZRZ_OPM_WhyTreasurer", "So o fundador ou um tesoureiro.") end
        if distributeWhy == nil and treasury <= 0 then distributeWhy = tr("UI_ZRZ_OPM_WhyEmptyTreasury", "O tesouro esta vazio.") end
        setAction(self.distributeBtn, tr("UI_ZRZ_OPM_Distribute", "Distribuir $%1", tostring(treasury)), distributeWhy)

        local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
        local discount, surcharge = ZRZ.outpostShopRates(runtime and runtime.shop, opts)
        local ratesWhy = blocked
        if ratesWhy == nil and not (founder or isTreasurer(runtime)) then ratesWhy = tr("UI_ZRZ_OPM_WhyTreasurer", "So o fundador ou um tesoureiro.") end
        setAction(self.memberRateBtn, tr("UI_ZRZ_OPM_BtnMemberRate", "Desconto membros: %1", tostring(discount) .. "%"),
            ratesWhy or ((tonumber(opts.maxMemberDiscountPercent) or 0) <= 0 and tr("UI_ZRZ_OPM_WhyRateOff", "Desligado no servidor.") or nil),
            tr("UI_ZRZ_OPM_TipMemberRate", "", tostring(num(opts.maxMemberDiscountPercent)) .. "%"))
        setAction(self.outsiderRateBtn, tr("UI_ZRZ_OPM_BtnOutsiderRate", "Taxa visitantes: %1", tostring(surcharge) .. "%"),
            ratesWhy or ((tonumber(opts.maxOutsiderSurchargePercent) or 0) <= 0 and tr("UI_ZRZ_OPM_WhyRateOff", "Desligado no servidor.") or nil),
            tr("UI_ZRZ_OPM_TipOutsiderRate", "", tostring(num(opts.maxOutsiderSurchargePercent)) .. "%"))

        local contestOpen = runtime and runtime.contest and runtime.contest.open == true
        v.bidsTitle = tr("UI_ZRZ_OPM_Bids", "Lances da disputa")
        v.bidsState = tr(contestOpen and "UI_ZRZ_OPM_ContestOpen" or "UI_ZRZ_OPM_ContestClosed", contestOpen and "Aberta" or "Fechada")
        v.bidsStateColor = contestOpen and "bad" or "dim"
        if self.dataChanged then
            local rows = {}
            for _, bid in ipairs(loaded and Data.contestRows(runtime) or {}) do
                rows[#rows + 1] = { factionId = bid.factionId, displayName = bid.factionName, icon = "users",
                    valueText = tr("UI_ZRZ_OPM_BidValue", "%1 OutCoin", tostring(bid.ruby)) }
            end
            fillList(self.bidList, rows, "factionId")
        end
        setAction(self.abandonBtn, tr("UI_ZRZ_OPM_Abandon", "Abandonar outpost"), founderWhy)
    end

    -- ---------------------------------------------------------- quadros

    function Window:update()
        RZUI.Window.update(self)
        local snap, definition, runtime = self:data()
        if definition ~= nil then
            self.hadDefinition = true
        elseif self.hadDefinition and num(snap.stateRevision) > 0 then
            self:close()   -- um admin excluiu o outpost
            return
        end
        local revision = num(snap.stateRevision)
        self.dataChanged = self.dataChanged or revision ~= self.lastRevision or runtime ~= self.lastRuntime
        self.lastRuntime = runtime

        local key = tostring(self.treasurerEntry:getText() or "")
        local typed = key ~= self.selectionKey
        self.selectionKey = key

        local now = getTimestampMs and getTimestampMs() or 0
        if self.dataChanged or self.selectionDirty or typed or now >= self.nextRefreshAt then
            self:refresh()
        end
        self.dataChanged = false
        self.selectionDirty = false
    end

    local function pair(self, y, label, value, color, icon)
        local x = self.L.x0
        if icon then
            I.draw(self, icon, x, y + math.floor((T.fontH.body - 16) / 2), 16, "label")
            x = x + 16 + T.space.sm
        end
        D.text(self, label, x, y, "label", "body")
        if value and value ~= "" then
            local room = self.L.x0 + self.L.w0 - x - D.textW(label, "body") - T.space.md
            D.text(self, D.truncate(value, room, "body"), self.L.x0 + self.L.w0, y, color or "text", "body", "right")
        end
    end

    local function bar(self, y, value, color)
        D.bar(self, self.L.x0, y, self.L.w0, BAR_H, value, color)
    end

    local function divider(self, y)
        D.rect(self, self.L.x0, y, self.L.w0, 1, "border")
    end

    function Window:drawHeader(v)
        local cx, cy, cw = self:contentRect()
        local tex = art(v.artName)
        local x = cx
        if tex then
            self:drawTextureScaledAspect(tex, cx, cy, HEAD, HEAD, 1, 1, 1, 1)
            x = cx + HEAD + PAD
        end
        -- OutCoin da faccao a direita
        local rubyW = math.max(D.textW(v.ruby, "section") + 16 + T.space.xs, D.textW(tr("UI_ZRZ_OPM_Ruby", "OutCoin"), "meta"))
        local right = cx + cw
        local blockY = cy + math.floor((HEAD - T.fontH.meta - T.fontH.section) / 2)
        D.text(self, tr("UI_ZRZ_OPM_Ruby", "OutCoin"), right, blockY, "dim", "meta", "right")
        D.text(self, v.ruby, right, blockY + T.fontH.meta, "gold", "section", "right")
        I.draw(self, "coin", right - D.textW(v.ruby, "section") - 16 - T.space.xs,
            blockY + T.fontH.meta + math.floor((T.fontH.section - 16) / 2), 16, "gold")

        local room = right - rubyW - PAD - x
        local ty = cy + math.floor((HEAD - T.fontH.section - T.fontH.body) / 2)
        D.text(self, D.truncate(v.status, room, "section"), x, ty, v.statusColor, "section")
        D.text(self, D.truncate(v.sub, room, "body"), x, ty + T.fontH.section, v.subColor, "body")
    end

    function Window:prerender()
        RZUI.Window.prerender(self)
        local v = self.view
        if self.isCollapsed or v == nil then return end
        local L = self.L
        local cx, _, cw = self:contentRect()
        self:drawHeader(v)
        D.fill(self, cx, L.cardY, cw, L.cardH, "card", "card")
        D.outline(self, cx, L.cardY, cw, L.cardH, "card", "border")

        local tab = self.tab
        if tab == "summary" then
            pair(self, L.integrityY, tr("UI_ZRZ_OPM_Integrity", "Integridade"), v.integrityText, v.integrityColor, "battery")
            bar(self, L.integrityY + LINE, v.integrity, v.integrityColor)
            pair(self, L.storageY, tr("UI_ZRZ_OPM_Storage", "Armazem"), v.storageText, "text", "backpack")
            bar(self, L.storageY + LINE, v.storage, v.storageColor)
            divider(self, L.rowsY - math.floor(PAD / 2))
            for index, row in ipairs(v.rows) do
                pair(self, L.rowsY + (index - 1) * LINE, row[2], row[3], row[4], row[1])
            end
        elseif tab == "stock" then
            pair(self, L.stockTitleY, v.stockTitle, v.stockCount, "text", "backpack")
        elseif tab == "shop" then
            pair(self, L.shopTitleY, v.shopTitle, v.shopPricing, v.shopPricingColor, "coin")
        elseif tab == "depot" then
            pair(self, L.depotTitleY, v.depotTitle, "", nil, "wrench")
            pair(self, L.depotFuelY, tr("UI_ZRZ_OPM_DepotFuel", "Gasolina"), v.depotFuelText, "text", "fuel")
            bar(self, L.depotFuelY + LINE, v.depotFuel, v.depotFuelColor)
            pair(self, L.depotPartsY, tr("UI_ZRZ_OPM_DepotParts", "Sucata eletronica"), v.depotPartsText, "text", "gear")
            bar(self, L.depotPartsY + LINE, v.depotParts, v.depotPartsColor)
            divider(self, L.depotRowsY - math.floor(PAD / 2))
            for index, row in ipairs(v.depotRows) do
                local y = L.depotRowsY + (index - 1) * LINE
                I.draw(self, row[1], L.x0, y + math.floor((T.fontH.body - 16) / 2), 16, row[3])
                D.text(self, D.truncate(row[2], L.w0 - 24, "body"), L.x0 + 24, y, row[3], "body")
            end
        elseif tab == "staff" then
            for index, kind in ipairs(N.KINDS) do
                local s = v.staff[kind]
                local y = L.staff[kind]
                if index > 1 then divider(self, y - math.floor(PAD / 2)) end
                local tex = staffArt(kind, s.hired)
                if tex then
                    self:drawTextureScaledAspect(tex, L.x0, y + math.floor((STAFF_ROW - STAFF_ART) / 2), STAFF_ART, STAFF_ART, 1, 1, 1, 1)
                end
                local x = L.x0 + STAFF_ART + PAD
                local right = L.x0 + L.w0
                local ly = y + math.floor((STAFF_ROW - T.fontH.body * 2) / 2)
                local stateW = D.textW(s.state, "body")
                local wageW = D.textW(s.wage, "body")
                D.text(self, D.truncate(s.title, right - x - stateW - T.space.md, "body"), x, ly, "text", "body")
                D.text(self, s.state, right, ly, s.stateColor, "body", "right")
                D.text(self, D.truncate(s.line, right - x - wageW - T.space.md, "body"), x, ly + T.fontH.body, "label", "body")
                D.text(self, s.wage, right, ly + T.fontH.body, "dim", "body", "right")
            end
            if v.staffReason then
                I.draw(self, "info", L.x0, L.staffReasonY + math.floor((T.fontH.body - 16) / 2), 16, "warn")
                D.text(self, D.truncate(v.staffReason, L.w0 - 24, "body"), L.x0 + 24, L.staffReasonY, "warn", "body")
            end
        elseif tab == "faction" then
            for index, row in ipairs(v.factionRows) do
                pair(self, L.factionRowsY + (index - 1) * LINE, row[2], row[3], row[4], row[1])
            end
            divider(self, L.bidsTitleY - math.floor(PAD / 2))
            pair(self, L.bidsTitleY, v.bidsTitle, v.bidsState, v.bidsStateColor, "sword")
        end
    end

    -- ---------------------------------------------------------- abas

    function Window:setTab(id)
        self.tab = id
        if self.tabs:getActive() ~= id then self.tabs:setActive(id, true) end
        for tabId, controls in pairs(self.tabControls) do
            for _, control in ipairs(controls) do control:setVisible(tabId == id) end
        end
    end

    -- ---------------------------------------------------------- acoes

    function Window:onMaintain() send("requestMaintainOutpost", { outpostId = self.outpostId }) end

    function Window:onAutoMaintain()
        local _, _, runtime = self:data()
        send("requestSetOutpostAutoMaintain", { outpostId = self.outpostId, enabled = not (runtime and runtime.autoMaintain == true) })
    end

    function Window:onUpgrade() send("requestUpgradeOutpostLevel", { outpostId = self.outpostId }) end
    function Window:onGenerator() send("requestReplaceGenerator", { outpostId = self.outpostId }) end

    function Window:deposit(kind)
        local args = { outpostId = self.outpostId, kind = kind }
        if isClient and isClient() and sendClientCommand then
            sendClientCommand(DEPOT_MODULE, "requestDepositOutpostDepot", args)
            return
        end
        local player = getSpecificPlayer and getSpecificPlayer(0)
        if player and triggerEvent then
            pcall(triggerEvent, "OnClientCommand", DEPOT_MODULE, "requestDepositOutpostDepot", player, args)
        end
    end

    function Window:onDepositFuel() self:deposit("fuel") end
    function Window:onDepositParts() self:deposit("parts") end

    function Window:withStock(command, all)
        local row = selectedRow(self.stockList)
        if row == nil then return end
        send(command, { outpostId = self.outpostId, itemId = row.itemId, amount = all and row.amount or 1 })
    end

    function Window:onTakeOne() self:withStock("requestWithdrawOutpostItem", false) end
    function Window:onTakeAll() self:withStock("requestWithdrawOutpostItem", true) end
    function Window:onSellOne() self:withStock("requestSendOutpostItemToShop", false) end
    function Window:onSellAll() self:withStock("requestSendOutpostItemToShop", true) end

    function Window:onSetPrice()
        local row = selectedRow(self.shopList)
        local price = tonumber(self.priceEntry:getText() or "")
        if row == nil or price == nil or price < 0 then return end
        send("requestSetOutpostItemPrice", { outpostId = self.outpostId, itemId = row.itemId, unitPrice = math.floor(price) })
    end

    function Window:buy(all)
        local row = selectedRow(self.shopList)
        if row == nil then return end
        send("requestBuyOutpostListing", { outpostId = self.outpostId, listingId = row.listingId, amount = all and row.amount or 1 })
    end

    function Window:onBuyOne() self:buy(false) end
    function Window:onBuyAll() self:buy(true) end

    function Window:confirm(text, onYes)
        local w, h = 400, 160
        local modal = ISModalDialog:new(self:getX() + (self.width - w) / 2, self:getY() + (self.height - h) / 2,
            w, h, text, true, self, function(target, b)
                if b and b.internal == "YES" then onYes(target) end
            end)
        modal:initialise()
        modal:addToUIManager()
        modal:setAlwaysOnTop(true)
        return modal
    end

    function Window:onStaff(b)
        local kind = b.internal
        if b.hiredName == nil then
            if N.requestHire then N.requestHire(self.outpostId, kind) end
            return
        end
        self:confirm(tr("UI_ZRZ_OPM_ConfirmDismiss", "Dispensar %1?", b.hiredName), function(target)
            if N.requestDismiss then N.requestDismiss(target.outpostId, kind) end
        end)
    end

    function Window:areaKey() return "outpost:" .. tostring(self.outpostId) end

    function Window:onShowArea()
        local key = self:areaKey()
        if ZRZ.Area.isViewing(key) then
            ZRZ.Area.hideView()
        else
            local outpostId = self.outpostId
            local edit = nil
            if Data.isAdminBypass(getPlayer()) then
                edit = {
                    layer = 1,
                    others = function()
                        local rects = {}
                        for id, other in pairs(snapshot().definitions or {}) do
                            if tostring(id) ~= outpostId and other.enabled ~= false then
                                for _, area in ipairs(other.areas or {}) do rects[#rects + 1] = area end
                            end
                        end
                        return rects
                    end,
                    onSave = function(rects)
                        send("requestAdminResizeOutpostArea", { outpostId = outpostId, areas = rects })
                    end,
                }
            end
            ZRZ.Area.view(key, tr("UI_ZRZ_Area_ViewTitle", "Area") .. ": " .. tostring(self.title or ""), function()
                local definition = (snapshot().definitions or {})[outpostId]
                return {
                    { rects = definition and definition.areas, color = ZRZ.Area.COLOR.outpost, label = tr("UI_ZRZ_Area_Outpost", "Outpost") },
                    { rects = walkRects(outpostId, N.KIND_KEEPER), color = ZRZ.Area.COLOR.keeper, label = tr("UI_ZRZ_Area_KeeperWalk", "Zelador") },
                    { rects = walkRects(outpostId, N.KIND_MERC), color = ZRZ.Area.COLOR.merc, label = tr("UI_ZRZ_Area_MercWalk", "Mercenario") },
                    { rects = walkRects(outpostId, N.KIND_CLERK), color = ZRZ.Area.COLOR.clerk, label = tr("UI_ZRZ_Area_ClerkWalk", "Balconista") },
                }
            end, edit)
        end
        self:refresh()
    end

    function Window:onWalk(b)
        local kind = b.internal
        local _, definition = self:data()
        local hired = N.clientHired and N.clientHired(self.outpostId, kind) or nil
        if definition == nil or hired == nil or N.requestWalk == nil then return end
        local name = tostring(hired.name or "?")
        local outpostId = self.outpostId
        ZRZ.Area.hideView()
        self:setVisible(false)
        ZRZ.Area.draw({
            title = tr("UI_ZRZ_Area_DrawTitle", "Area de %1", name),
            bounds = definition.areas,
            current = walkRects(outpostId, kind),
            confirmText = tr("UI_ZRZ_Area_Confirm", "", name),
            onDone = function(rect) N.requestWalk(outpostId, kind, rect) end,
            wholeText = tr("UI_ZRZ_Area_ConfirmWhole", "", name),
            onWhole = function() N.requestWalk(outpostId, kind, nil) end,
            onClose = function()
                if M.instances[outpostId] == self then
                    self:setVisible(true)
                    self:bringToTop()
                end
            end,
        })
    end

    function Window:onTreasurer()
        local name = self.treasurerEntry:getText() or ""
        if name == "" then return end
        send("requestSetOutpostTreasurer", { outpostId = self.outpostId, username = name })
    end

    function Window:onDistribute() send("requestDistributeOutpostTreasury", { outpostId = self.outpostId }) end

    -- Cada clique sobe a taxa um decimo do teto (arredondado) e volta a 0 depois do teto.
    function Window:onRate(b)
        local _, _, runtime = self:data()
        local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
        local discount, surcharge = ZRZ.outpostShopRates(runtime and runtime.shop, opts)
        local isMember = b.internal == "member"
        local ceiling = num(isMember and opts.maxMemberDiscountPercent or opts.maxOutsiderSurchargePercent)
        if ceiling <= 0 then return end
        local current = isMember and discount or surcharge
        local step = math.max(1, 5 * math.ceil(ceiling / 50))
        local nextValue = current + step
        if nextValue > ceiling then nextValue = current < ceiling and ceiling or 0 end
        send("requestSetOutpostShopRates", {
            outpostId = self.outpostId,
            memberDiscountPercent = isMember and nextValue or discount,
            outsiderSurchargePercent = isMember and surcharge or nextValue,
        })
    end

    function Window:onAbandon()
        self:confirm(tr("UI_ZRZ_OPM_ConfirmAbandon", "Abandonar %1?", self.title or ""), function(target)
            send("requestAbandonOutpost", { outpostId = target.outpostId })
            target:close()
        end)
    end

    function Window:close()
        if M.instances[self.outpostId] == self then M.instances[self.outpostId] = nil end
        if Data.releaseOutpostDetail then Data.releaseOutpostDetail(self.outpostId) end
        self:setVisible(false)
        self:removeFromUIManager()
    end

    return Window
end

-- ============================================================ abrir/fechar

function M.open(outpostId)
    if outpostId == nil then return nil end
    outpostId = tostring(outpostId)
    if Data.requestOutpostDetail then Data.requestOutpostDetail(outpostId) end
    local existing = M.instances[outpostId]
    if existing then
        existing:setVisible(true)
        existing:addToUIManager()
        existing:bringToTop()
        return existing
    end
    local Win = defineWindow()
    local snap = snapshot()
    local definition = snap.definitions and snap.definitions[outpostId] or nil
    local title = definition and definition.name and tostring(definition.name) or tr("UI_ZRZ_OPM_Title", "Outpost")
    local core = getCore()
    local win = Win:new(0, 0, outpostId, title)
    win:initialise()
    win:instantiate()
    -- perto do mouse, mas inteira na tela
    local x = (getMouseX and getMouseX() or 0) + 10
    local y = (getMouseY and getMouseY() or 0) + 10
    win:setX(math.max(0, math.min(x, core:getScreenWidth() - win:getWidth())))
    win:setY(math.max(0, math.min(y, core:getScreenHeight() - win:getHeight())))
    win:addToUIManager()
    win:setVisible(true)
    M.instances[outpostId] = win
    return win
end

function M.closeAll()
    local open = {}
    for _, win in pairs(M.instances) do open[#open + 1] = win end
    for _, win in ipairs(open) do win:close() end
end

-- Quem chama ZRZ_OutpostManagerPanel.openPanel (ZRZ_OutpostUI) ganha a
-- janela nova quando o kit esta ativo; sem ele, a classica.
local Classic = ZRZ_OutpostManagerPanel
if Classic and not Classic.zrzKitWrapped then
    Classic.zrzKitWrapped = true
    local classicOpen = Classic.openPanel
    local classicCloseAll = Classic.closeAll
    function Classic.openPanel(outpostId)
        if kitActive() then return M.open(outpostId) end
        return classicOpen(outpostId)
    end
    function Classic.closeAll()
        if classicCloseAll then classicCloseAll() end
        M.closeAll()
    end
end
