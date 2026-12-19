-- Zones Refugio Z: as janelas menores dos outposts no padrao do servidor (RZ_UIKit).
--
--   Loja do posto      (ZRZ_OutpostShopPanel.open)         produtos + cartao do item, quantidade, total
--   Visitante          (ZRZ_OutpostWindow.openForAccess)   visao geral, reivindicar, abrir loja, disputa
--   Criar posto        (ZRZ_OutpostCreateDialog.open)      admin: nome, categoria, raios
--   Contratar          (ZRZ_OutpostHireDialog.open)        sexo e nome do NPC
--
-- Os arquivos classicos continuam carregados: este arquivo so troca a porta
-- de entrada deles quando o kit esta ativo. Sem o kit, nada muda. Os
-- comandos mandados ao servidor sao os mesmos das janelas classicas.

if isServer() and not isClient() then return end

require "ISUI/ISTextEntryBox"
require "ZRZ_OutpostUI"
require "ZRZ_OutpostShop"
require "ZRZ_OutpostCreateDialog"
require "ZRZ_OutpostNPCClient"
require "ZRZ_OutpostManager"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostKitWindowsLoaded then return end
ZRZ._outpostKitWindowsLoaded = true

local Data = ZRZ.OutpostUIData
local N = ZRZ.Outposts.NPC
ZRZ.Outposts.KitWindows = ZRZ.Outposts.KitWindows or {}
local KW = ZRZ.Outposts.KitWindows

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
KW.tr = tr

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
KW.kitActive = kitActive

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
local function hours(value) return string.format("%.1f", tonumber(value) or 0) end
local function pct(value) return tostring(math.floor((tonumber(value) or 0) + 0.5)) .. "%" end
local function money(value) return tr("UI_ZRZ_OPM_Money", "$%1", tostring(num(value))) end

local function notify(text, kind)
    if RZUI and RZUI.Toast and RZUI.Toast.show then RZUI.Toast.show(text, kind or "info") return end
    local C = client()
    if C and C.showHalo then C.showHalo(text, 255, 90, 90) end
end

local function playerInside(snap, outpostId)
    local player = getPlayer()
    if player == nil then return false end
    local here = ZRZ.findOutpostDefinitionAt(snap.definitions or {}, player:getX(), player:getY(), player:getZ())
    return here ~= nil and tostring(here.id) == tostring(outpostId)
end

local ART_PATH = "media/ui/ZonesRefugioZ/Manager/"
local arts = {}
local function art(name)
    if arts[name] == nil then arts[name] = getTexture(ART_PATH .. name .. ".png") or false end
    return arts[name] or nil
end

--- Gerador: chave de texto e cor (token) de estado.
function KW.generatorState(runtime)
    if runtime and runtime.generator and runtime.generator.adminPowered == true then
        return tr("UI_ZRZ_OPM_GenAdmin", "Energia do admin"), "good"
    end
    local value = tostring(runtime and (runtime.lastSeenGeneratorState or (runtime.generator and runtime.generator.state)) or "missing")
    if value == "active" then return tr("UI_ZRZ_OPM_GenActive", "Ligado"), "good" end
    if value == "nofuel" then return tr("UI_ZRZ_OPM_GenNoFuel", "Sem combustivel"), "bad" end
    if value == "inactive" then return tr("UI_ZRZ_OPM_GenOff", "Desligado"), "warn" end
    return tr("UI_ZRZ_OPM_GenMissing", "Sem gerador"), "bad"
end

--- Lider da disputa (PURO): nome e lance, ou nil.
function KW.contestLeader(runtime)
    local rows = Data.contestRows(runtime)
    return rows[1]
end

local function headerState(runtime, definition)
    local M = ZRZ.Outposts.Manager
    local loaded = runtime ~= nil
    local owned = loaded and runtime.status == "owned"
    local contestOpen = loaded and runtime.contest and runtime.contest.open == true
    local percent = loaded and Data.degradationPercent(runtime) or 0
    return M.headerState(loaded, owned, contestOpen, percent, definition and definition.type)
end

-- =========================================================== pecas comuns

local Common = nil
local function common()
    if Common then return Common end
    local T, D, I = RZUI.T, RZUI.Draw, RZUI.Icons
    Common = { T = T, D = D, I = I }
    Common.PAD = T.pad
    Common.GAP = T.space.sm
    Common.SMALL = T.space.xs
    Common.BTN = T.btnH
    Common.LINE = T.snap(T.fontH.body + T.space.xs)
    Common.HEAD = math.max(48, T.snap(T.fontH.section + T.fontH.body + T.space.sm))
    Common.BAR_H = 8

    function Common.button(self, title, onClick, kind, icon, tip)
        local b = RZUI.Button:new(0, 0, 100, Common.BTN, title or "", self, onClick, { kind = kind or "neutral", icon = icon })
        b:initialise()
        b:instantiate()
        if tip then b:setTooltip(tip) end
        self:addChild(b)
        return b
    end

    function Common.entry(self, text, numbers)
        local e = ISTextEntryBox:new(text or "", 0, 0, 100, Common.BTN)
        e:initialise()
        e:instantiate()
        if numbers and e.setOnlyNumbers then e:setOnlyNumbers(true) end
        self:addChild(e)
        return e
    end

    function Common.place(widget, x, y, w, h)
        widget:setX(x)
        widget:setY(y)
        if w then widget:setWidth(w) end
        if h then widget:setHeight(h) end
    end

    function Common.setAction(b, title, why, tip)
        if title then b:setTitle(title) end
        b:setEnable(why == nil)
        b:setTooltip(why or tip)
    end

    --- Rotulo a esquerda (com icone) e valor a direita, numa largura.
    function Common.pair(ui, x, y, w, label, value, color, icon)
        local tx = x
        if icon then
            I.draw(ui, icon, x, y + math.floor((T.fontH.body - 16) / 2), 16, "label")
            tx = x + 16 + T.space.sm
        end
        D.text(ui, label, tx, y, "label", "body")
        if value and value ~= "" then
            local room = x + w - tx - D.textW(label, "body") - T.space.md
            D.text(ui, D.truncate(value, room, "body"), x + w, y, color or "text", "body", "right")
        end
    end

    --- Cabecalho de posto: arte do tipo, estado, linha de baixo e um bloco a direita.
    function Common.header(ui, x, y, w, artName, status, statusColor, sub, subColor, rightLabel, rightValue)
        local tx = x
        local tex = art(artName) or art("base_active")
        if tex then
            ui:drawTextureScaledAspect(tex, x, y, Common.HEAD, Common.HEAD, 1, 1, 1, 1)
            tx = x + Common.HEAD + Common.PAD
        end
        local right = x + w
        local rightW = 0
        if rightLabel then
            rightW = math.max(D.textW(rightLabel, "meta"), D.textW(rightValue or "", "body"))
            local by = y + math.floor((Common.HEAD - T.fontH.meta - T.fontH.body) / 2)
            D.text(ui, rightLabel, right, by, "dim", "meta", "right")
            D.text(ui, D.truncate(rightValue or "-", 180, "body"), right, by + T.fontH.meta, "text", "body", "right")
            rightW = math.min(rightW, 180)
        end
        local room = right - rightW - Common.PAD - tx
        local ty = y + math.floor((Common.HEAD - T.fontH.section - T.fontH.body) / 2)
        D.text(ui, D.truncate(status, room, "section"), tx, ty, statusColor, "section")
        D.text(ui, D.truncate(sub or "", room, "body"), tx, ty + T.fontH.section, subColor or "label", "body")
    end

    return Common
end

-- ================================================================ loja

local ShopWindow = nil

local function defineShop()
    if ShopWindow then return ShopWindow end
    local C = common()
    local T, D, I = C.T, C.D, C.I
    local PAD, GAP, SMALL, BTN, LINE = C.PAD, C.GAP, C.SMALL, C.BTN, C.LINE
    local ITEM_ART = 32
    local HERO = 48
    local ROW_H = T.snap(math.max(ITEM_ART + T.space.sm, 2 * T.fontH.body + T.space.sm))
    local LIST_W = 380
    local DETAIL_W = 268
    local QTY_W = 52
    local LIST_ROWS = 6
    local TOTAL_H = T.snap(T.fontH.section + T.space.xs)

    ShopWindow = RZUI.Window:derive("ZRZ_OutpostShopWindow")

    function ShopWindow:new(x, y, outpostId, title)
        local o = RZUI.Window.new(self, x, y, PAD + LIST_W + PAD + DETAIL_W + PAD + T.padWindow * 2 - PAD * 2, 400, title)
        o.titleIcon = "coin"
        o.outpostId = outpostId
        o.qty = 1
        o.selectedId = nil
        o.lastRevision = -1
        o.nextRefreshAt = 0
        o.dataChanged = true
        return o
    end

    local function productRow(list, row, index, x, y, w, h, selected, hover)
        local tx = x + T.accentBar + T.space.sm
        if row.texture then
            list:drawTextureScaledAspect(row.texture, tx, y + math.floor((h - ITEM_ART) / 2), ITEM_ART, ITEM_ART, 1, 1, 1, 1)
        end
        tx = tx + ITEM_ART + T.space.md
        local right = x + w - T.space.md
        local priceW = D.textW(row.priceText, "body")
        local top = y + math.floor((h - 2 * T.fontH.body) / 2)
        D.text(list, D.truncate(tostring(row.displayName or row.itemId), right - tx - priceW - T.space.md, "body"), tx, top, "text", "body")
        I.draw(list, "backpack", tx, top + T.fontH.body + math.floor((T.fontH.body - 16) / 2), 16, "dim")
        D.text(list, row.stockText, tx + 20, top + T.fontH.body, "label", "body")
        D.text(list, row.priceText, right, y + math.floor((h - T.fontH.body) / 2), "gold", "body", "right")
    end

    function ShopWindow:createChildren()
        RZUI.Window.createChildren(self)
        local cx, cy, cw = self:contentRect()
        local L = {}
        self.L = L
        L.headY = cy
        local y = cy + C.HEAD + GAP
        L.decayY = y
        y = y + LINE + C.BAR_H + PAD
        L.sectionY = y
        y = y + LINE + SMALL
        L.bodyY = y
        local detailNatural = PAD + HERO + GAP + LINE + SMALL + BTN + GAP + TOTAL_H + GAP + BTN + SMALL + BTN + PAD
        L.bodyH = math.max(ROW_H * LIST_ROWS, detailNatural)

        self.list = RZUI.List:new(cx, L.bodyY, LIST_W, L.bodyH)
        self.list.rowH = ROW_H
        self.list:setRowRenderer(productRow)
        self.list:setBackground("content")
        self.list:setEmptyText(tr("UI_ZRZ_SHOP_EmptyShop", "Nenhum item a venda no momento."))
        self.list:setOnSelect(self, function(win) win.selectionDirty = true end)
        self:addChild(self.list)

        L.dx = cx + LIST_W + PAD
        L.dw = cx + cw - L.dx
        L.ix = L.dx + PAD
        L.iw = L.dw - PAD * 2
        L.heroY = L.bodyY + PAD
        L.unitY = L.heroY + HERO + GAP
        L.qtyY = L.unitY + LINE + SMALL
        L.totalY = L.qtyY + BTN + GAP
        L.buyAllY = L.bodyY + L.bodyH - PAD - BTN
        L.buyY = L.buyAllY - SMALL - BTN

        local stepX = L.ix + L.iw - (BTN * 2 + QTY_W + SMALL * 2)
        self.lessBtn = C.button(self, "", ShopWindow.onLess, "neutral", "minus")
        C.place(self.lessBtn, stepX, L.qtyY, BTN)
        L.qtyBoxX = stepX + BTN + SMALL
        self.moreBtn = C.button(self, "", ShopWindow.onMore, "neutral", "plus")
        C.place(self.moreBtn, L.qtyBoxX + QTY_W + SMALL, L.qtyY, BTN)
        self.buyBtn = C.button(self, "", ShopWindow.onBuy, "primary", "check")
        C.place(self.buyBtn, L.ix, L.buyY, L.iw)
        self.buyAllBtn = C.button(self, "", ShopWindow.onBuyAll, "neutral", "backpack")
        C.place(self.buyAllBtn, L.ix, L.buyAllY, L.iw)

        L.hintY = L.bodyY + L.bodyH + GAP
        self:setHeight(L.hintY + T.snap(T.fontH.body + T.space.xs) + T.padWindow - T.space.xs)
        self:refresh()
        self.dataChanged = false
    end

    function ShopWindow:data()
        local snap = snapshot()
        local id = self.outpostId
        return snap, snap.definitions and snap.definitions[id] or nil, snap.outposts and snap.outposts[id] or nil
    end

    function ShopWindow:refresh()
        local snap, definition, runtime = self:data()
        self.lastRevision = num(snap.stateRevision)
        self.nextRefreshAt = (getTimestampMs and getTimestampMs() or 0) + 1000
        local v = {}
        local loaded = runtime ~= nil and runtime.shop ~= nil
        v.loaded = loaded
        v.status, v.statusColor, v.artName = headerState(loaded and runtime or nil, definition)
        v.owner = loaded and tostring(runtime.ownerFactionNameCached or "-") or "-"
        if loaded then
            local genText, genColor = KW.generatorState(runtime)
            v.sub = tr("UI_ZRZ_SHOP_Sub", "Nivel %1 - Gerador: %2", tostring(num(runtime.level or 1)), genText)
            v.subColor = genColor == "good" and "label" or genColor
        else
            v.sub, v.subColor = tr("UI_ZRZ_OPM_LoadingSub", "Aguardando o servidor..."), "label"
        end
        local percent = loaded and Data.degradationPercent(runtime) or 0
        v.decay = math.max(0, math.min(100, percent))
        v.decayText = tr("UI_ZRZ_OPM_IntegrityValue", "%1 (~%2 h)", pct(percent), hours(loaded and Data.estimatedRealHoursLeft(runtime) or 0))
        v.decayColor = loaded and ZRZ.Outposts.Manager.integrityColor(percent) or "dim"

        if self.dataChanged or self.rows == nil then
            local rows = loaded and Data.aggregateListings(runtime) or {}
            local mine = tostring(snap.playerFactionId or "")
            local isMember = mine ~= "" and runtime ~= nil and mine == tostring(runtime.ownerFactionId or "")
            for _, row in ipairs(rows) do
                row.unitPrice = ZRZ.outpostEffectiveUnitPrice(row.unitPrice, runtime and runtime.shop, isMember)
                row.priceText = money(row.unitPrice)
                row.stockText = tr("UI_ZRZ_SHOP_Stock", "Estoque: %1", tostring(row.amount))
            end
            local discount, surcharge = ZRZ.outpostShopRates(runtime and runtime.shop)
            if isMember and discount > 0 then
                self.rateNote = tr("UI_ZRZ_SHOP_RateMember", "", tostring(discount) .. "%")
            elseif not isMember and surcharge > 0 then
                self.rateNote = tr("UI_ZRZ_SHOP_RateOutsider", "", tostring(surcharge) .. "%")
            else
                self.rateNote = nil
            end
            local keep = self.list:getSelected()
            keep = keep and keep.listingId
            self.rows = rows
            self.list:setItems(rows, true)
            self.list:setSelected(nil, true)
            for index, row in ipairs(rows) do
                if row.listingId == keep then self.list:setSelected(index, true) break end
            end
            if self.list:getSelected() == nil and #rows > 0 then self.list:setSelected(1, true) end
        end
        v.countText = #self.rows == 1 and tr("UI_ZRZ_SHOP_ItemCountOne", "1 item")
            or tr("UI_ZRZ_SHOP_ItemCount", "%1 itens", tostring(#self.rows))
        v.hint = self.rateNote or tr("UI_ZRZ_SHOP_Hint", "")

        local row = self.list:getSelected()
        if row and row.listingId ~= self.selectedId then
            self.qty = 1
            self.selectedId = row.listingId
        end
        local why = nil
        if not loaded then
            why = tr("UI_ZRZ_OPM_WhyLoading", "Carregando...")
        elseif row == nil then
            why = tr("UI_ZRZ_SHOP_Pick", "Selecione um item da loja.")
        elseif not playerInside(snap, self.outpostId) then
            why = tr("UI_ZRZ_SHOP_WhyInside", "Fique dentro do posto para comprar.")
        end
        local d = {}
        if row then
            self.qty = math.max(1, math.min(self.qty, row.amount))
            d.row = row
            d.qtyText = tostring(self.qty)
            d.totalText = money(row.unitPrice * self.qty)
            C.setAction(self.lessBtn, nil, self.qty <= 1 and tr("UI_ZRZ_SHOP_WhyMin", "") or nil, tr("UI_ZRZ_SHOP_Less", ""))
            C.setAction(self.moreBtn, nil, self.qty >= row.amount and tr("UI_ZRZ_SHOP_WhyMax", "", tostring(row.amount)) or nil,
                tr("UI_ZRZ_SHOP_More", ""))
            C.setAction(self.buyBtn, tr("UI_ZRZ_SHOP_Buy", "Comprar %1", tostring(self.qty)), why, tr("UI_ZRZ_SHOP_TipBuy", ""))
            C.setAction(self.buyAllBtn, tr("UI_ZRZ_SHOP_BuyAll", "Comprar tudo (%1)", tostring(row.amount)), why, tr("UI_ZRZ_SHOP_TipBuyAll", ""))
        else
            d.qtyText = "-"
            d.totalText = money(0)
            local pick = why or tr("UI_ZRZ_SHOP_Pick", "Selecione um item da loja.")
            C.setAction(self.lessBtn, nil, pick)
            C.setAction(self.moreBtn, nil, pick)
            C.setAction(self.buyBtn, tr("UI_ZRZ_SHOP_Buy", "Comprar %1", "0"), pick)
            C.setAction(self.buyAllBtn, tr("UI_ZRZ_OPM_BuyAll", "Comprar todos"), pick)
        end
        v.detail = d
        v.why = why
        self.view = v
    end

    function ShopWindow:update()
        RZUI.Window.update(self)
        local snap, definition, runtime = self:data()
        if definition ~= nil then
            self.hadDefinition = true
        elseif self.hadDefinition and num(snap.stateRevision) > 0 then
            self:close()
            return
        end
        self.dataChanged = self.dataChanged or num(snap.stateRevision) ~= self.lastRevision or runtime ~= self.lastRuntime
        self.lastRuntime = runtime
        local now = getTimestampMs and getTimestampMs() or 0
        if self.dataChanged or self.selectionDirty or now >= self.nextRefreshAt then self:refresh() end
        self.dataChanged = false
        self.selectionDirty = false
    end

    function ShopWindow:prerender()
        RZUI.Window.prerender(self)
        local v = self.view
        if self.isCollapsed or v == nil then return end
        local L = self.L
        local cx, _, cw = self:contentRect()
        C.header(self, cx, L.headY, cw, v.artName, v.status, v.statusColor, v.sub, v.subColor,
            tr("UI_ZRZ_SHOP_Owner", "Dono"), v.owner)
        C.pair(self, cx, L.decayY, cw, tr("UI_ZRZ_OPM_Integrity", "Integridade"), v.decayText, v.decayColor, "battery")
        D.bar(self, cx, L.decayY + LINE, cw, C.BAR_H, v.decay, v.decayColor)
        C.pair(self, cx, L.sectionY, cw, tr("UI_ZRZ_SHOP_Products", "Produtos a venda"), v.countText, "text", "coin")

        -- cartao do item
        D.fill(self, L.dx, L.bodyY, L.dw, L.bodyH, "card", "card")
        D.outline(self, L.dx, L.bodyY, L.dw, L.bodyH, "card", "border")
        local d = v.detail
        local row = d.row
        if row == nil then
            D.text(self, tr("UI_ZRZ_SHOP_PickPrompt", "Escolha um item na lista."), L.dx + math.floor(L.dw / 2),
                L.heroY + math.floor((HERO - T.fontH.body) / 2), "dim", "body", "center")
        else
            if row.texture then self:drawTextureScaledAspect(row.texture, L.ix, L.heroY, HERO, HERO, 1, 1, 1, 1) end
            local nx = L.ix + HERO + GAP
            local ny = L.heroY + math.floor((HERO - 2 * T.fontH.body) / 2)
            D.text(self, D.truncate(tostring(row.displayName or row.itemId), L.ix + L.iw - nx, "body"), nx, ny, "text", "body")
            D.text(self, row.stockText, nx, ny + T.fontH.body, "label", "body")
            D.rect(self, L.ix, L.unitY - math.floor(GAP / 2), L.iw, 1, "border")
            C.pair(self, L.ix, L.unitY, L.iw, tr("UI_ZRZ_SHOP_UnitPrice", "Preco unitario"), row.priceText, "gold")
        end
        D.text(self, tr("UI_ZRZ_SHOP_Quantity", "Quantidade"), L.ix, L.qtyY + math.floor((BTN - T.fontH.body) / 2), "label", "body")
        D.fill(self, L.qtyBoxX, L.qtyY, QTY_W, BTN, "btn", "content")
        D.outline(self, L.qtyBoxX, L.qtyY, QTY_W, BTN, "btn", "border")
        D.text(self, d.qtyText, L.qtyBoxX + math.floor(QTY_W / 2), L.qtyY + math.floor((BTN - T.fontH.body) / 2), "text", "body", "center")
        D.rect(self, L.ix, L.totalY - math.floor(GAP / 2), L.iw, 1, "border")
        D.text(self, tr("UI_ZRZ_SHOP_Total", "Total"), L.ix, L.totalY + math.floor((TOTAL_H - T.fontH.body) / 2), "label", "body")
        D.text(self, d.totalText, L.ix + L.iw, L.totalY, row and "gold" or "dim", "section", "right")

        -- rodape: nota de preco e o motivo de nao poder comprar
        local whyW = 0
        if v.why and row ~= nil then
            whyW = math.min(D.textW(v.why, "body") + 20, math.floor(cw / 2))
            I.draw(self, "warning", cx + cw - whyW, L.hintY + math.floor((T.fontH.body - 16) / 2), 16, "warn")
            D.text(self, D.truncate(v.why, whyW - 20, "body"), cx + cw, L.hintY, "warn", "body", "right")
        end
        D.text(self, D.truncate(v.hint, cw - whyW - PAD, "body"), cx, L.hintY, "dim", "body")
    end

    function ShopWindow:onLess() self.qty = math.max(1, self.qty - 1); self:refresh() end
    function ShopWindow:onMore()
        local row = self.list:getSelected()
        if row then self.qty = math.min(row.amount, self.qty + 1) end
        self:refresh()
    end

    function ShopWindow:buy(all)
        local row = self.list:getSelected()
        if not row then return end
        send("requestBuyOutpostListing", { outpostId = self.outpostId, listingId = row.listingId, amount = all and row.amount or self.qty })
    end
    function ShopWindow:onBuy() self:buy(false) end
    function ShopWindow:onBuyAll() self:buy(true) end

    function ShopWindow:close()
        if KW.shop == self then KW.shop = nil end
        if ZRZ_OutpostWindow and ZRZ_OutpostWindow.instance == self then ZRZ_OutpostWindow.instance = nil end
        if Data.releaseOutpostDetail then Data.releaseOutpostDetail(self.outpostId) end
        self:setVisible(false)
        self:removeFromUIManager()
    end
    ShopWindow.onClose = ShopWindow.close

    return ShopWindow
end

function KW.openShop(outpostId)
    if outpostId == nil then return nil end
    outpostId = tostring(outpostId)
    if Data.requestOutpostDetail then Data.requestOutpostDetail(outpostId) end
    if KW.shop then KW.shop:close() end
    local Win = defineShop()
    local snap = snapshot()
    local definition = snap.definitions and snap.definitions[outpostId] or nil
    local win = Win:new(0, 0, outpostId, tr("UI_ZRZ_SHOP_Title", "Loja do Posto - %1", tostring(definition and definition.name or outpostId)))
    win:initialise()
    win:instantiate()
    local core = getCore()
    win:setX(math.max(0, math.floor((core:getScreenWidth() - win:getWidth()) / 2)))
    win:setY(math.max(0, math.floor((core:getScreenHeight() - win:getHeight()) / 2)))
    win:addToUIManager()
    win:setVisible(true)
    KW.shop = win
    if ZRZ_OutpostWindow then ZRZ_OutpostWindow.instance = win end
    return win
end

-- ============================================================ visitante

local VisitorWindow = nil

local function defineVisitor()
    if VisitorWindow then return VisitorWindow end
    local C = common()
    local T, D, I = C.T, C.D, C.I
    local PAD, GAP, SMALL, BTN, LINE = C.PAD, C.GAP, C.SMALL, C.BTN, C.LINE
    local ROW_H = T.snap(math.max(24, T.fontH.body + T.space.sm))
    local BID_ROWS = 5
    local WIDTH = 560

    VisitorWindow = RZUI.Window:derive("ZRZ_OutpostVisitorWindow")

    function VisitorWindow:new(x, y, outpostId, title)
        local o = RZUI.Window.new(self, x, y, WIDTH, 400, title)
        o.titleIcon = "map_pin"
        o.outpostId = outpostId
        o.tab = "overview"
        o.nextRefreshAt = 0
        return o
    end

    local function bidRow(list, row, index, x, y, w, h)
        local tx = x + T.accentBar + T.space.sm
        local ty = y + math.floor((h - T.fontH.body) / 2)
        I.draw(list, index == 1 and "trophy" or "users", tx, y + math.floor((h - 16) / 2), 16, index == 1 and "gold" or "label")
        local value = tr("UI_ZRZ_OPM_BidValue", "%1 OutCoin", tostring(row.ruby))
        local vw = D.textW(value, "body")
        D.text(list, D.truncate(row.factionName, x + w - tx - 20 - vw - T.space.md * 2, "body"), tx + 20, ty, "text", "body")
        D.text(list, value, x + w - T.space.md, ty, "gold", "body", "right")
    end

    function VisitorWindow:createChildren()
        RZUI.Window.createChildren(self)
        local cx, cy, cw = self:contentRect()
        local L = {}
        self.L = L
        L.headY = cy
        self.tabs = RZUI.TabBar:new(cx, cy + C.HEAD + GAP, cw)
        self.tabs:setTabs({
            { id = "overview", label = tr("UI_ZRZ_OVI_TabOverview", "Visao geral"), icon = "home" },
            { id = "contest", label = tr("UI_ZRZ_OVI_TabContest", "Disputa"), icon = "sword" },
        })
        self.tabs:setOnChange(self, function(win, id) win:setTab(id) end)
        self:addChild(self.tabs)
        L.cardY = self.tabs:getY() + self.tabs:getHeight()
        L.x0 = cx + PAD
        L.w0 = cw - PAD * 2
        local half = math.floor((L.w0 - SMALL) / 2)
        local top = L.cardY + PAD
        local heights = {}

        -- visao geral: barra, linhas, botoes
        local y = top
        L.decayY = y
        y = y + LINE + C.BAR_H + PAD
        L.rowsY = y
        L.rows = 6
        y = y + LINE * L.rows + GAP
        self.claimBtn = C.button(self, tr("UI_ZRZ_OVI_Claim", "Reivindicar posto"), VisitorWindow.onClaim, "primary", "shield")
        C.place(self.claimBtn, L.x0, y, half)
        self.shopBtn = C.button(self, tr("UI_ZRZ_OVI_OpenShop", "Abrir loja"), VisitorWindow.onShop, "neutral", "coin",
            tr("UI_ZRZ_OVI_OpenShopTip", "Abre a loja deste posto."))
        C.place(self.shopBtn, L.x0 + half + SMALL, y, L.w0 - half - SMALL)
        y = y + BTN
        heights.overview = y - top

        -- disputa: linhas, lances, lance novo
        y = top
        L.contestY = y
        y = y + LINE * 3 + GAP
        self.bidList = RZUI.List:new(L.x0, y, L.w0, ROW_H * BID_ROWS)
        self.bidList.rowH = ROW_H
        self.bidList:setRowRenderer(bidRow)
        self.bidList:setBackground("content")
        self.bidList:setSelectable(false)
        self.bidList:setEmptyText(tr("UI_ZRZ_OPM_NoBids", "Nenhum lance."))
        self:addChild(self.bidList)
        y = y + ROW_H * BID_ROWS + GAP
        self.bidEntry = C.entry(self, "100", true)
        C.place(self.bidEntry, L.x0, y, 120)
        self.bidBtn = C.button(self, tr("UI_ZRZ_OVI_Bid", "Dar lance"), VisitorWindow.onBid, "primary", "coin")
        C.place(self.bidBtn, L.x0 + 120 + SMALL, y, L.w0 - 120 - SMALL)
        y = y + BTN
        heights.contest = y - top

        self.tabControls = { overview = { self.claimBtn, self.shopBtn }, contest = { self.bidList, self.bidEntry, self.bidBtn } }
        L.cardH = math.max(heights.overview, heights.contest) + PAD * 2
        self:setHeight(L.cardY + L.cardH + T.padWindow)
        self:setTab(self.tab)
        self:refresh()
    end

    function VisitorWindow:setTab(id)
        self.tab = id
        if self.tabs:getActive() ~= id then self.tabs:setActive(id, true) end
        for tabId, controls in pairs(self.tabControls) do
            for _, c in ipairs(controls) do c:setVisible(tabId == id) end
        end
    end

    function VisitorWindow:data()
        local snap = snapshot()
        local id = self.outpostId
        return snap, snap.definitions and snap.definitions[id] or nil, snap.outposts and snap.outposts[id] or nil
    end

    function VisitorWindow:refresh()
        local snap, definition, runtime = self:data()
        self.nextRefreshAt = (getTimestampMs and getTimestampMs() or 0) + 1000
        local v = {}
        v.status, v.statusColor, v.artName = headerState(runtime, definition)
        local A = ZRZ.Outposts.Admin
        local typeText = A and A.typeLabel and A.typeLabel(definition and definition.type) or tostring(definition and definition.type or "-")
        v.sub = tr("UI_ZRZ_OVI_Sub", "%1 - Nivel %2", typeText, tostring(math.max(1, num(runtime and runtime.level or 1))))
        v.owner = runtime and runtime.status == "owned" and tostring(runtime.ownerFactionNameCached or "-")
            or tr("UI_ZRZ_OPM_StateFree", "Livre")

        local percent = runtime and Data.degradationPercent(runtime) or 0
        v.decay = math.max(0, math.min(100, percent))
        v.decayText = tr("UI_ZRZ_OPM_IntegrityValue", "%1 (~%2 h)", pct(percent), hours(runtime and Data.estimatedRealHoursLeft(runtime) or 0))
        v.decayColor = runtime and runtime.status == "owned" and ZRZ.Outposts.Manager.integrityColor(percent) or "dim"

        local genText, genColor = KW.generatorState(runtime)
        local contest = runtime and runtime.contest or {}
        local listings = runtime and Data.aggregateListings(runtime) or {}
        local total = num(runtime and runtime.inventory and runtime.inventory.totalItems)
        local maxItems = num(runtime and runtime.inventory and runtime.inventory.maxItems)
        local discount, surcharge = ZRZ.outpostShopRates(runtime and runtime.shop)
        local mine = tostring(snap.playerFactionId or "")
        local isMember = mine ~= "" and runtime ~= nil and mine == tostring(runtime.ownerFactionId or "")
        local priceNote = tr("UI_ZRZ_OVI_PriceList", "Preco de tabela")
        if isMember and discount > 0 then
            priceNote = tr("UI_ZRZ_OVI_PriceMember", "Membros: -%1", tostring(discount) .. "%")
        elseif not isMember and surcharge > 0 then
            priceNote = tr("UI_ZRZ_OVI_PriceOutsider", "Visitantes: +%1", tostring(surcharge) .. "%")
        end
        v.rows = {
            { "shield", tr("UI_ZRZ_SHOP_Owner", "Dono"), v.owner, runtime and runtime.status == "owned" and "text" or "dim" },
            { "bulb", tr("UI_ZRZ_OPM_Generator", "Gerador"), genText, genColor },
            { "backpack", tr("UI_ZRZ_OPM_Storage", "Armazem"), tr("UI_ZRZ_OPM_Count", "%1 / %2", total, maxItems), "text" },
            { "coin", tr("UI_ZRZ_OVI_ShopRow", "Loja"), tr("UI_ZRZ_OVI_ShopValue", "%1 produtos - %2", #listings, priceNote), "text" },
            { "sword", tr("UI_ZRZ_OPM_Contest", "Disputa"), contest.open and tr("UI_ZRZ_OPM_ContestOpen", "Aberta")
                or tr("UI_ZRZ_OPM_ContestIn", "em ~%1 h", hours(Data.hoursUntilContest(runtime))), contest.open and "bad" or "text" },
            { "skull", tr("UI_ZRZ_OVI_Zombies", "Zumbis por perto"), runtime and runtime.hasZombiesNearby and tr("UI_ZRZ_OVI_Yes", "Sim")
                or tr("UI_ZRZ_OVI_No", "Nao"), runtime and runtime.hasZombiesNearby and "bad" or "text" },
        }

        local claimWhy = nil
        if runtime == nil then
            claimWhy = tr("UI_ZRZ_OPM_WhyLoading", "Carregando...")
        elseif runtime.status ~= "free" then
            claimWhy = tr("UI_ZRZ_OVI_WhyClaim", "So da para reivindicar um posto livre.")
        elseif mine == "" then
            claimWhy = tr("UI_ZRZ_OVI_WhyNoFaction", "Voce precisa estar numa faccao.")
        end
        C.setAction(self.claimBtn, nil, claimWhy, tr("UI_ZRZ_OVI_ClaimTip", "Reivindica este posto para a sua faccao."))
        C.setAction(self.shopBtn, nil, (#listings == 0 and runtime ~= nil) and tr("UI_ZRZ_SHOP_EmptyShop", "Nenhum item a venda.") or nil,
            tr("UI_ZRZ_OVI_OpenShopTip", "Abre a loja deste posto."))

        -- disputa
        local leader = KW.contestLeader(runtime)
        local ruby = num(snap.playerFactionState and snap.playerFactionState.rubyBalance)
        v.contestRows = {
            { "sword", tr("UI_ZRZ_OVI_ContestState", "Estado"), contest.open and tr("UI_ZRZ_OPM_ContestOpen", "Aberta")
                or tr("UI_ZRZ_OPM_ContestClosed", "Fechada"), contest.open and "bad" or "dim" },
            { "trophy", tr("UI_ZRZ_OVI_Leader", "Lider"), leader and tr("UI_ZRZ_OVI_LeaderValue", "%1 (%2 OutCoin)", leader.factionName, leader.ruby) or "-",
                leader and "gold" or "dim" },
            { "coin", tr("UI_ZRZ_OVI_YourRuby", "OutCoin da sua faccao"), tostring(ruby), "gold" },
        }
        local rows = Data.contestRows(runtime)
        self.bidList:setItems(rows, true)
        local amount = num(self.bidEntry:getText())
        local bidWhy = nil
        if not (runtime and runtime.status == "owned" and contest.open == true) then
            bidWhy = tr("UI_ZRZ_OVI_WhyBidClosed", "Lances so com a disputa aberta.")
        elseif Data.isOwnerFaction(snap, runtime) then
            bidWhy = tr("UI_ZRZ_OVI_WhyBidOwner", "Sua faccao ja e a dona.")
        elseif amount <= 0 then
            bidWhy = tr("UI_ZRZ_OVI_WhyBidAmount", "Digite quanto OutCoin oferecer.")
        elseif amount > ruby then
            bidWhy = tr("UI_ZRZ_OPM_WhyNoRuby", "OutCoin insuficiente: %1 de %2.", tostring(ruby), tostring(amount))
        end
        C.setAction(self.bidBtn, tr("UI_ZRZ_OVI_BidAmount", "Dar lance de %1 OutCoin", tostring(amount)), bidWhy,
            tr("UI_ZRZ_OVI_BidTip", "Oferece OutCoin para disputar este posto."))
        self.lastBidText = self.bidEntry:getText()
        self.view = v
    end

    function VisitorWindow:update()
        RZUI.Window.update(self)
        local snap, definition = self:data()
        if definition ~= nil then
            self.hadDefinition = true
        elseif self.hadDefinition and num(snap.stateRevision) > 0 then
            self:close()
            return
        end
        local now = getTimestampMs and getTimestampMs() or 0
        if now >= self.nextRefreshAt or self.bidEntry:getText() ~= self.lastBidText then self:refresh() end
    end

    function VisitorWindow:prerender()
        RZUI.Window.prerender(self)
        local v = self.view
        if self.isCollapsed or v == nil then return end
        local L = self.L
        local cx, _, cw = self:contentRect()
        C.header(self, cx, L.headY, cw, v.artName, v.status, v.statusColor, v.sub, "label")
        D.fill(self, cx, L.cardY, cw, L.cardH, "card", "card")
        D.outline(self, cx, L.cardY, cw, L.cardH, "card", "border")
        if self.tab == "overview" then
            C.pair(self, L.x0, L.decayY, L.w0, tr("UI_ZRZ_OPM_Integrity", "Integridade"), v.decayText, v.decayColor, "battery")
            D.bar(self, L.x0, L.decayY + LINE, L.w0, C.BAR_H, v.decay, v.decayColor)
            for index, row in ipairs(v.rows) do
                C.pair(self, L.x0, L.rowsY + (index - 1) * LINE, L.w0, row[2], row[3], row[4], row[1])
            end
        else
            for index, row in ipairs(v.contestRows) do
                C.pair(self, L.x0, L.contestY + (index - 1) * LINE, L.w0, row[2], row[3], row[4], row[1])
            end
        end
    end

    function VisitorWindow:onClaim() send("requestClaimOutpost", { outpostId = self.outpostId }) end
    function VisitorWindow:onShop()
        local id = self.outpostId
        self:close()
        KW.openShop(id)
    end
    function VisitorWindow:onBid()
        local amount = num(self.bidEntry:getText())
        if amount > 0 then send("requestContestBid", { outpostId = self.outpostId, amount = amount }) end
    end

    function VisitorWindow:close()
        if ZRZ_OutpostWindow and ZRZ_OutpostWindow.instance == self then ZRZ_OutpostWindow.instance = nil end
        if Data.releaseOutpostDetail then Data.releaseOutpostDetail(self.outpostId) end
        self:setVisible(false)
        self:removeFromUIManager()
    end
    VisitorWindow.onClose = VisitorWindow.close

    return VisitorWindow
end

function KW.openVisitor(outpostId)
    local Win = defineVisitor()
    local snap = snapshot()
    local definition = snap.definitions and snap.definitions[outpostId] or nil
    local win = Win:new(0, 0, outpostId, tostring(definition and definition.name or tr("UI_ZRZ_OPM_Title", "Outpost")))
    win:initialise()
    win:instantiate()
    local core = getCore()
    win:setX(math.max(0, math.floor((core:getScreenWidth() - win:getWidth()) / 2)))
    win:setY(math.max(0, math.floor((core:getScreenHeight() - win:getHeight()) / 2)))
    win:addToUIManager()
    win:setVisible(true)
    if ZRZ_OutpostWindow then ZRZ_OutpostWindow.instance = win end
    return win
end

-- ========================================================== criar posto

local CreateWindow = nil

local function defineCreate()
    if CreateWindow then return CreateWindow end
    local C = common()
    local T, D = C.T, C.D
    local PAD, GAP, SMALL, BTN, LINE = C.PAD, C.GAP, C.SMALL, C.BTN, C.LINE

    CreateWindow = RZUI.Window:derive("ZRZ_OutpostCreateWindow")

    function CreateWindow:new(x, y, square)
        local o = RZUI.Window.new(self, x, y, 400, 300, tr("UI_ZRZ_OCR_Title", "Criar outpost"))
        o.titleIcon = "plus"
        o.square = square
        o.typeIndex = 1
        return o
    end

    function CreateWindow:createChildren()
        RZUI.Window.createChildren(self)
        local cx, cy, cw = self:contentRect()
        local L = {}
        self.L = L
        L.locY = cy
        local y = cy + LINE + GAP
        L.nameY = y
        y = y + LINE
        self.nameEntry = C.entry(self, "", false)
        C.place(self.nameEntry, cx, y, cw)
        y = y + BTN + PAD
        L.typeY = y
        y = y + LINE
        self.prevBtn = C.button(self, "", CreateWindow.onPrevType, "neutral", "chevron_left")
        C.place(self.prevBtn, cx, y, BTN)
        self.nextBtn = C.button(self, "", CreateWindow.onNextType, "neutral", "chevron_right")
        C.place(self.nextBtn, cx + cw - BTN, y, BTN)
        L.typeBoxY = y
        y = y + BTN + PAD
        local half = math.floor((cw - GAP) / 2)
        L.radiusY = y
        L.half = half
        y = y + LINE
        self.captureEntry = C.entry(self, "20", true)
        C.place(self.captureEntry, cx, y, half)
        self.generatorEntry = C.entry(self, "20", true)
        C.place(self.generatorEntry, cx + half + GAP, y, cw - half - GAP)
        y = y + BTN + PAD
        self.createBtn = C.button(self, tr("UI_ZRZ_OCR_Create", "Criar"), CreateWindow.onCreate, "primary", "check")
        C.place(self.createBtn, cx, y, half)
        self.cancelBtn = C.button(self, tr("UI_Cancel", "Cancelar"), CreateWindow.onCancel, "ghost", "close")
        C.place(self.cancelBtn, cx + half + GAP, y, cw - half - GAP)
        y = y + BTN
        self:setHeight(y + T.padWindow)
    end

    function CreateWindow:typeId() return ZRZ.OUTPOST_TYPES[self.typeIndex] end

    function CreateWindow:update()
        RZUI.Window.update(self)
        local name = ZRZ.trim(self.nameEntry:getText() or "", 80)
        C.setAction(self.createBtn, nil, name == "" and tr("UI_ZRZ_OCR_WhyName", "Informe um nome para o posto.") or nil,
            tr("UI_ZRZ_OCR_CreateTip", "Cria o posto com o centro neste quadrado."))
    end

    function CreateWindow:prerender()
        RZUI.Window.prerender(self)
        if self.isCollapsed then return end
        local L = self.L
        local cx, _, cw = self:contentRect()
        local sq = self.square
        C.pair(self, cx, L.locY, cw, tr("UI_ZRZ_OCR_Location", "Local"),
            string.format("%d, %d, %d", sq:getX(), sq:getY(), sq:getZ()), "text", "map_pin")
        D.text(self, tr("UI_ZRZ_OCR_Name", "Nome do posto"), cx, L.nameY, "label", "body")
        D.text(self, tr("UI_ZRZ_OCR_Type", "Categoria"), cx, L.typeY, "label", "body")
        local boxX = cx + BTN + SMALL
        local boxW = cw - 2 * (BTN + SMALL)
        D.fill(self, boxX, L.typeBoxY, boxW, BTN, "btn", "content")
        D.outline(self, boxX, L.typeBoxY, boxW, BTN, "btn", "border")
        local typeId = self:typeId()
        local A = ZRZ.Outposts.Admin
        local label = A and A.typeLabel and A.typeLabel(typeId) or tostring(typeId)
        local icon = A and A.typeIcon and A.typeIcon(typeId) or "map_pin"
        local tw = D.textW(label, "body") + 22
        local tx = boxX + math.floor((boxW - tw) / 2)
        C.I.draw(self, icon, tx, L.typeBoxY + math.floor((BTN - 16) / 2), 16, "label")
        D.text(self, label, tx + 22, L.typeBoxY + math.floor((BTN - T.fontH.body) / 2), "text", "body")
        D.text(self, tr("UI_ZRZ_OCR_Capture", "Raio de captura"), cx, L.radiusY, "label", "body")
        D.text(self, tr("UI_ZRZ_OCR_Generator", "Raio do gerador"), cx + L.half + GAP, L.radiusY, "label", "body")
    end

    function CreateWindow:onPrevType()
        self.typeIndex = self.typeIndex - 1
        if self.typeIndex < 1 then self.typeIndex = #ZRZ.OUTPOST_TYPES end
    end

    function CreateWindow:onNextType()
        self.typeIndex = self.typeIndex + 1
        if self.typeIndex > #ZRZ.OUTPOST_TYPES then self.typeIndex = 1 end
    end

    function CreateWindow:onCreate()
        local name = ZRZ.trim(self.nameEntry:getText() or "", 80)
        if name == "" then notify(tr("UI_ZRZ_OCR_WhyName", "Informe um nome para o posto."), "bad") return end
        local sq = self.square
        send("requestAdminCreateOutpost", {
            name = name,
            type = self:typeId(),
            center = { x = sq:getX(), y = sq:getY(), z = sq:getZ() },
            captureRadius = math.max(1, num(tonumber(self.captureEntry:getText()) or 20)),
            generatorRadius = math.max(1, num(tonumber(self.generatorEntry:getText()) or 20)),
        })
        self:onCancel()
    end

    function CreateWindow:onCancel()
        if KW.create == self then KW.create = nil end
        self:setVisible(false)
        self:removeFromUIManager()
    end
    CreateWindow.close = CreateWindow.onCancel

    return CreateWindow
end

function KW.openCreate(square)
    if not square then return nil end
    if KW.create then KW.create:onCancel() end
    local Win = defineCreate()
    local win = Win:new(0, 0, square)
    win:initialise()
    win:instantiate()
    local core = getCore()
    win:setX(math.floor((core:getScreenWidth() - win:getWidth()) / 2))
    win:setY(math.floor((core:getScreenHeight() - win:getHeight()) / 2))
    win:addToUIManager()
    win:setVisible(true)
    win:setAlwaysOnTop(true)
    KW.create = win
    return win
end

-- ============================================================ contratar

local HireWindow = nil

local KIND_TITLE = { keeper = "UI_ZRZ_OPM_Keeper", merc = "UI_ZRZ_OPM_Merc", clerk = "UI_ZRZ_OPM_Clerk" }
local SEXES = {
    { key = "UI_ZRZ_Hire_Male", fallback = "Homem", female = false, icon = "male" },
    { key = "UI_ZRZ_Hire_Female", fallback = "Mulher", female = true, icon = "female" },
    { key = "UI_ZRZ_Hire_Either", fallback = "Tanto faz", female = nil, icon = "users" },
}
KW.SEXES = SEXES

local function defineHire()
    if HireWindow then return HireWindow end
    local C = common()
    local T, D = C.T, C.D
    local PAD, GAP, SMALL, BTN, LINE = C.PAD, C.GAP, C.SMALL, C.BTN, C.LINE

    HireWindow = RZUI.Window:derive("ZRZ_OutpostHireWindow")

    function HireWindow:new(x, y, outpostId, kind)
        local k = N.normalizeKind(kind)
        local o = RZUI.Window.new(self, x, y, 400, 300, tr("UI_ZRZ_Hire_Title", "Contratar %1", tr(KIND_TITLE[k], k)))
        o.titleIcon = "user"
        o.outpostId = tostring(outpostId)
        o.kind = k
        o.sex = 3
        return o
    end

    function HireWindow:createChildren()
        RZUI.Window.createChildren(self)
        local cx, cy, cw = self:contentRect()
        local L = {}
        self.L = L
        L.sexY = cy
        local y = cy + LINE
        local third = math.floor((cw - SMALL * 2) / 3)
        self.sexBtns = {}
        for index, sex in ipairs(SEXES) do
            local b = C.button(self, tr(sex.key, sex.fallback), HireWindow.onSex, "neutral", sex.icon)
            b.internal = index
            local x = cx + (index - 1) * (third + SMALL)
            C.place(b, x, y, index == #SEXES and (cx + cw - x) or third)
            self.sexBtns[index] = b
        end
        y = y + BTN + PAD
        L.nameY = y
        y = y + LINE
        self.nameEntry = C.entry(self, "", false)
        if self.nameEntry.setMaxTextLength then self.nameEntry:setMaxTextLength(30) end
        C.place(self.nameEntry, cx, y, cw)
        y = y + BTN + SMALL
        L.hintY = y
        y = y + LINE + GAP
        local cost = N.costsOf(ZRZ.getOutpostNPCOptions(), self.kind)
        local cancelText = tr("UI_Cancel", "Cancelar")
        local cancelW = math.min(math.floor(cw / 3), RZUI.Button.fitWidth(cancelText, "close"))
        self.hireBtn = C.button(self, tr("UI_ZRZ_OPM_Hire", "Contratar - %1 OutCoin", tostring(cost)), HireWindow.onConfirm, "primary", "check")
        C.place(self.hireBtn, cx, y, cw - cancelW - GAP)
        self.cancelBtn = C.button(self, cancelText, HireWindow.close, "ghost", "close")
        C.place(self.cancelBtn, cx + cw - cancelW, y, cancelW)
        y = y + BTN
        self:setHeight(y + T.padWindow)
        self:paintSex()
    end

    function HireWindow:paintSex()
        for index, b in ipairs(self.sexBtns) do b:setKind(index == self.sex and "primary" or "neutral") end
    end

    function HireWindow:onSex(b)
        self.sex = b.internal
        self:paintSex()
    end

    function HireWindow:onConfirm()
        local name = tostring(self.nameEntry:getText() or "")
        name = name:gsub("^%s+", ""):gsub("%s+$", "")
        N.sendHire(self.outpostId, self.kind, SEXES[self.sex].female, name ~= "" and name or nil)
        self:close()
    end

    function HireWindow:prerender()
        RZUI.Window.prerender(self)
        if self.isCollapsed then return end
        local L = self.L
        local cx, _, cw = self:contentRect()
        D.text(self, tr("UI_ZRZ_Hire_Sex", "Sexo"), cx, L.sexY, "label", "body")
        D.text(self, tr("UI_ZRZ_Hire_Name", "Nome (opcional)"), cx, L.nameY, "label", "body")
        D.text(self, D.truncate(tr("UI_ZRZ_Hire_NameHint", ""), cw, "meta"), cx, L.hintY, "dim", "meta")
    end

    function HireWindow:close()
        if KW.hire == self then KW.hire = nil end
        self:setVisible(false)
        self:removeFromUIManager()
    end

    return HireWindow
end

function KW.openHire(outpostId, kind)
    if outpostId == nil then return nil end
    if KW.hire then KW.hire:close() end
    local Win = defineHire()
    local win = Win:new(0, 0, outpostId, kind)
    win:initialise()
    win:instantiate()
    local core = getCore()
    win:setX(math.floor((core:getScreenWidth() - win:getWidth()) / 2))
    win:setY(math.floor((core:getScreenHeight() - win:getHeight()) / 2))
    win:addToUIManager()
    win:setVisible(true)
    win:setAlwaysOnTop(true)
    win:bringToTop()
    KW.hire = win
    return win
end

-- ======================================================= portas de entrada
-- Com o kit ativo, as portas das janelas classicas abrem as novas.

local function wrap(holder, name, kitFn)
    if holder == nil or holder["zrzKit_" .. name] then return end
    local classic = holder[name]
    holder["zrzKit_" .. name] = classic or true
    holder[name] = function(...)
        if kitActive() then return kitFn(...) end
        if classic then return classic(...) end
    end
end

wrap(ZRZ_OutpostShopPanel, "open", KW.openShop)
wrap(ZRZ_OutpostCreateDialog, "open", KW.openCreate)
wrap(ZRZ_OutpostHireDialog, "open", KW.openHire)

-- Visitante: o dono (ou admin) continua indo para o Gerenciador.
wrap(ZRZ_OutpostWindow, "openForAccess", function(outpostId)
    if not outpostId then return nil end
    outpostId = tostring(outpostId)
    ZRZ_OutpostWindow.closeOpen()
    if Data.requestOutpostDetail then Data.requestOutpostDetail(outpostId) end
    local snap = snapshot()
    local runtime = snap.outposts and snap.outposts[outpostId] or nil
    local player = getPlayer()
    if (Data.isAdminBypass(player) or Data.isOwnerFaction(snap, runtime))
        and ZRZ_OutpostManagerPanel and ZRZ_OutpostManagerPanel.openPanel then
        return ZRZ_OutpostManagerPanel.openPanel(outpostId)
    end
    return KW.openVisitor(outpostId)
end)
