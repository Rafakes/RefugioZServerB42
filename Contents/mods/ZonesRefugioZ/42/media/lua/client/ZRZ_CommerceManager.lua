-- Zones Refugio Z - Comercio: Gerenciador do Comercio (janela RZ_UIKit).
--
--   Meu ponto   dados do ponto, nome e tipo, expandir (+1 fileira por vez),
--               pagar manutencao, debito automatico, mostrar no chao, ver
--               no mapa e abandonar. Sem ponto: botao para montar um.
--   Socios      quem ajuda no ponto (repoe estoque, muda precos); o dono
--               convida pelo nome (jogador online) e tira; o socio pode sair.
--   Admin       desenhar Zona de Comercio e lote, lista de tudo, gerenciar,
--               ver no mapa, abrir/encerrar feira e remover.
--   Banca (Kit de Banca): sem expansao nem manutencao; mostra quando desmonta
--               e "Desmontar" devolve o kit.
--
-- Precisa do RZ_UIKit (o pacote do servidor ja traz). Sem o kit, abrir o
-- Gerenciador so avisa; o resto do comercio (menu do chao, ferramenta de
-- clamar, mapa) continua funcionando.

if isServer() and not isClient() then return end

require "ISUI/ISTextEntryBox"
require "ZRZ_CommerceClient"
require "ZRZ_CommerceClaimTool"

local ZRZ = ZonesRefugioZ
if ZRZ._commerceManagerLoaded then return end
ZRZ._commerceManagerLoaded = true

local C = ZRZ.Commerce
local Client = C.Client
local Tool = C.ClaimTool
local tr = Client.tr

C.Manager = C.Manager or {}
local M = C.Manager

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
    return RZUI ~= nil and RZUI.Window ~= nil and RZUI.TabBar ~= nil and RZUI.Button ~= nil
        and RZUI.List ~= nil and RZUI.Icons ~= nil
end

local KIND_LABEL = {
    shop = { "UI_ZRZ_Commerce_Kind_shop", "Loja" },
    service = { "UI_ZRZ_Commerce_Kind_service", "Oficina" },
    trade = { "UI_ZRZ_Commerce_Kind_trade", "Posto de troca" },
    food = { "UI_ZRZ_Commerce_Kind_food", "Restaurante" },
}
local DIR_LABEL = {
    north = { "UI_ZRZ_Commerce_Dir_north", "Norte" },
    south = { "UI_ZRZ_Commerce_Dir_south", "Sul" },
    west = { "UI_ZRZ_Commerce_Dir_west", "Oeste" },
    east = { "UI_ZRZ_Commerce_Dir_east", "Leste" },
}

function M.kindLabel(kind)
    local def = KIND_LABEL[kind] or KIND_LABEL.shop
    return tr(def[1], def[2])
end

--- "3d 4h" / "5h 10min" a partir de milissegundos.
function M.duration(ms)
    local minutes = math.max(0, math.floor((tonumber(ms) or 0) / 60000))
    local days = math.floor(minutes / 1440)
    local hours = math.floor((minutes % 1440) / 60)
    if days > 0 then return tostring(days) .. "d " .. tostring(hours) .. "h" end
    return tostring(hours) .. "h " .. tostring(minutes % 60) .. "min"
end

--- PURO: situacao da manutencao -> texto, cor (token).
function M.upkeepStatus(stall, settings, serverNow)
    local daily = C.upkeepPerDay(stall.rect, settings)
    if daily <= 0 then return tr("UI_ZRZ_Commerce_UpkeepFree", "Sem manutencao"), "good" end
    local left = (tonumber(stall.paidUntil) or 0) - serverNow
    if left > C.DAY_MS then
        return tr("UI_ZRZ_Commerce_PaidFor", "Pago por mais %1", M.duration(left)), "good"
    elseif left > 0 then
        return tr("UI_ZRZ_Commerce_PaidFor", "Pago por mais %1", M.duration(left)), "warn"
    end
    local closeIn = left + settings.graceDays * C.DAY_MS
    return tr("UI_ZRZ_Commerce_Overdue", "Vencido: fecha em %1 sem pagamento", M.duration(closeIn)), "bad"
end

local Window = nil

local function defineWindow()
    if Window then return Window end
    local T = RZUI.T
    local D = RZUI.Draw
    local I = RZUI.Icons
    local WIN_W, WIN_H = 600, 600
    local PAD = T.pad
    local GAP = T.space.sm
    local LINE = T.snap(T.fontH.body + T.space.xs)
    local SECTION = T.snap(T.fontH.section + T.space.xs)
    local BTN = T.btnH

    Window = RZUI.Window:derive("ZRZ_CommerceManagerWindow")

    function Window:new(x, y)
        local o = RZUI.Window.new(self, x, y, WIN_W, WIN_H, tr("UI_ZRZ_Commerce_ManagerTitle", "Gerenciador do Comercio"))
        o.tab = "stall"
        o.stallId = nil
        o.showGround = false
        o.adminRows = {}
        return o
    end

    local function button(self, title, onClick, kind, icon)
        local b = RZUI.Button:new(0, 0, 100, BTN, title, self, onClick, { kind = kind or "neutral", icon = icon })
        b:initialise()
        b:instantiate()
        self:addChild(b)
        return b
    end

    local function entry(self, width)
        local e = ISTextEntryBox:new("", 0, 0, width, BTN)
        e:initialise()
        e:instantiate()
        self:addChild(e)
        return e
    end

    local function place(widget, x, y, w)
        widget:setX(x)
        widget:setY(y)
        if w then widget:setWidth(w) end
    end

    function Window:createChildren()
        RZUI.Window.createChildren(self)
        local cx, cy, cw = self:contentRect()
        self.tabs = RZUI.TabBar:new(cx, cy, cw)
        self.tabs:setOnChange(self, function(win, id) win.tab = id win:refresh() end)
        self:addChild(self.tabs)

        -- Meu ponto
        self.prevBtn = button(self, "", Window.onPrev, "ghost", "chevron_left")
        self.nextBtn = button(self, "", Window.onNext, "ghost", "chevron_right")
        self.nameEntry = entry(self, 220)
        self.kindBtn = button(self, "", Window.onKind, "neutral", "swap")
        self.saveBtn = button(self, tr("UI_ZRZ_Commerce_Save", "Salvar"), Window.onSave, "primary", "check")
        self.expandBtns = {}
        for _, dir in ipairs(C.DIRECTIONS) do
            local b = button(self, "", Window.onExpand, "neutral", "plus")
            b.direction = dir
            self.expandBtns[#self.expandBtns + 1] = b
        end
        self.payBtns = {}
        for _, days in ipairs({ 1, 7, 0 }) do
            local b = button(self, "", Window.onPay, "neutral", "coin")
            b.days = days
            self.payBtns[#self.payBtns + 1] = b
        end
        self.autopayBtn = button(self, "", Window.onAutopay, "neutral", "refresh")
        self.groundBtn = button(self, "", Window.onGround, "neutral", "eye")
        self.mapBtn = button(self, tr("UI_ZRZ_Commerce_ShowMap", "Ver no mapa"), Window.onMap, "neutral", "map_pin")
        self.releaseBtn = button(self, tr("UI_ZRZ_Commerce_Release", "Abandonar"), Window.onRelease, "danger", "trash")
        -- Estoque e vendas moram no Survivor Shop (janela Comercio Local), se ele estiver ativo.
        self.shopBtn = button(self, tr("UI_ZRZ_Commerce_ShopStock", "Estoque"), Window.onShop, "neutral", "backpack")
        self.claimBtn = button(self, tr("UI_ZRZ_Commerce_ClaimHere", "Montar ponto aqui"), Window.onClaim, "primary", "plus")

        -- Socios
        self.partnerEntry = entry(self, 200)
        self.partnerAddBtn = button(self, tr("UI_ZRZ_Commerce_PartnerAdd", "Adicionar socio"), Window.onPartnerAdd, "primary", "plus")
        self.partnerList = RZUI.List:new(0, 0, 100, 100)
        self.partnerList:setEmptyText(tr("UI_ZRZ_Commerce_PartnersEmpty", "Nenhum socio ainda."))
        self:addChild(self.partnerList)
        self.partnerRemoveBtn = button(self, tr("UI_ZRZ_Commerce_PartnerRemove", "Tirar socio"), Window.onPartnerRemove, "danger", "trash")
        self.partnerLeaveBtn = button(self, tr("UI_ZRZ_Commerce_PartnerLeave", "Sair da sociedade"), Window.onPartnerLeave, "danger", "close")

        -- Admin
        self.adminName = entry(self, 200)
        self.adminPrice = entry(self, 120)
        self.drawDistrictBtn = button(self, tr("UI_ZRZ_Commerce_DrawDistrict", "Desenhar Zona de Comercio"),
            Window.onDrawDistrict, "neutral", "map_pin")
        self.drawLotBtn = button(self, tr("UI_ZRZ_Commerce_DrawLot", "Desenhar lote"), Window.onDrawLot, "neutral", "home")
        self.adminList = RZUI.List:new(0, 0, 100, 100)
        self.adminList:setEmptyText(tr("UI_ZRZ_Commerce_AdminEmpty", "Nenhuma zona ou ponto ainda."))
        self.adminList:setOnDoubleClick(self, Window.onAdminManage)
        self:addChild(self.adminList)
        self.adminManageBtn = button(self, tr("UI_ZRZ_Commerce_Manage", "Gerenciar"), Window.onAdminManage, "neutral", "gear")
        self.adminMapBtn = button(self, tr("UI_ZRZ_Commerce_ShowMap", "Ver no mapa"), Window.onAdminMap, "neutral", "map_pin")
        self.adminRemoveBtn = button(self, tr("UI_ZRZ_Commerce_Remove", "Remover"), Window.onAdminRemove, "danger", "trash")
        self.adminFairBtn = button(self, tr("UI_ZRZ_Commerce_FairStart", "Abrir feira"), Window.onAdminFair, "neutral", "star")

        self:layout()
        self:refresh()
    end

    -- Posicoes: o texto desenhado em prerender usa os mesmos y.
    function Window:layout()
        local cx, cy, cw, ch = self:contentRect()
        local x0, w0 = cx + PAD, cw - PAD * 2
        local card = cy + BTN
        local y = card + PAD
        self.L = { cardY = card, x0 = x0, w0 = w0 }
        place(self.nextBtn, x0 + w0 - BTN, y, BTN)
        place(self.prevBtn, x0 + w0 - BTN * 2 - GAP, y, BTN)
        y = y + SECTION + GAP
        self.L.infoY = y
        y = y + LINE * 6 + GAP
        self.L.nameSectionY = y
        y = y + SECTION
        local third = math.floor((w0 - GAP * 2) / 3)
        place(self.nameEntry, x0, y, third)
        place(self.kindBtn, x0 + third + GAP, y, third)
        place(self.saveBtn, x0 + (third + GAP) * 2, y, third)
        y = y + BTN + GAP * 2
        self.L.expandSectionY = y
        y = y + SECTION
        local quarter = math.floor((w0 - GAP * 3) / 4)
        for i, b in ipairs(self.expandBtns) do place(b, x0 + (i - 1) * (quarter + GAP), y, quarter) end
        y = y + BTN + GAP * 2
        self.L.paySectionY = y
        y = y + SECTION
        for i, b in ipairs(self.payBtns) do place(b, x0 + (i - 1) * (quarter + GAP), y, quarter) end
        place(self.autopayBtn, x0 + 3 * (quarter + GAP), y, quarter)
        local bottom = cy + ch - PAD - BTN
        if SurvivorShopLocalOverlay then
            place(self.groundBtn, x0, bottom, quarter)
            place(self.mapBtn, x0 + quarter + GAP, bottom, quarter)
            place(self.shopBtn, x0 + (quarter + GAP) * 2, bottom, quarter)
            place(self.releaseBtn, x0 + (quarter + GAP) * 3, bottom, quarter)
        else
            place(self.groundBtn, x0, bottom, third)
            place(self.mapBtn, x0 + third + GAP, bottom, third)
            place(self.releaseBtn, x0 + (third + GAP) * 2, bottom, third)
        end
        place(self.claimBtn, x0 + math.floor((w0 - 220) / 2), card + PAD + SECTION * 3, 220)

        -- Admin
        y = card + PAD
        self.L.adminLabelY = y
        y = y + LINE
        place(self.adminName, x0, y, math.floor(w0 * 0.6) - GAP)
        place(self.adminPrice, x0 + math.floor(w0 * 0.6), y, w0 - math.floor(w0 * 0.6))
        y = y + BTN + GAP
        local half = math.floor((w0 - GAP) / 2)
        place(self.drawDistrictBtn, x0, y, half)
        place(self.drawLotBtn, x0 + half + GAP, y, half)
        y = y + BTN + GAP * 2
        local listBottom = bottom - GAP
        self.adminList:setX(x0)
        self.adminList:setY(y)
        self.adminList:setWidth(w0)
        self.adminList:setHeight(math.max(BTN * 2, listBottom - y))
        place(self.adminManageBtn, x0, bottom, quarter)
        place(self.adminMapBtn, x0 + quarter + GAP, bottom, quarter)
        place(self.adminFairBtn, x0 + (quarter + GAP) * 2, bottom, quarter)
        place(self.adminRemoveBtn, x0 + (quarter + GAP) * 3, bottom, quarter)

        -- Socios
        y = card + PAD
        self.L.partnerLabelY = y
        y = y + SECTION + LINE * 3 + GAP
        local twoThirds = w0 - third - GAP
        place(self.partnerEntry, x0, y, twoThirds)
        place(self.partnerAddBtn, x0 + twoThirds + GAP, y, third)
        y = y + BTN + GAP * 2
        self.partnerList:setX(x0)
        self.partnerList:setY(y)
        self.partnerList:setWidth(w0)
        self.partnerList:setHeight(math.max(BTN * 2, bottom - GAP - y))
        place(self.partnerRemoveBtn, x0 + w0 - third, bottom, third)
        place(self.partnerLeaveBtn, x0 + w0 - third, bottom, third)
    end

    function Window:currentStall()
        local snap = Client.getSnapshot()
        local stall = self.stallId and snap.stalls[self.stallId] or nil
        if stall and (C.isOwner(stall, Client.username()) or Client.isStaff()) then return stall end
        local mine = Client.myStalls()
        stall = mine[1]
        self.stallId = stall and stall.id or nil
        return stall
    end

    local function setVisible(list, on)
        for _, w in ipairs(list) do w:setVisible(on) end
    end

    function Window:refresh()
        if not self.tabs then return end
        local staff = Client.isStaff()
        local tabs = { { id = "stall", label = tr("UI_ZRZ_Commerce_TabStall", "Meu ponto"), icon = "home" } }
        local partnerOf = Client.partnerStalls()
        local hasOwn = #Client.myStalls() > 0
        if hasOwn or #partnerOf > 0 or (staff and self.stallId) then
            tabs[#tabs + 1] = { id = "partners", label = tr("UI_ZRZ_Commerce_TabPartners", "Socios"), icon = "users" }
        elseif self.tab == "partners" then
            self.tab = "stall"
        end
        if staff then tabs[#tabs + 1] = { id = "admin", label = tr("UI_ZRZ_Commerce_TabAdmin", "Admin"), icon = "shield" } end
        self.tabs:setTabs(tabs)
        if self.tab == "admin" and not staff then self.tab = "stall" end
        self.tabs:setActive(self.tab, true)

        local settings = C.settings()
        local stall = self:currentStall()
        local onStall = self.tab == "stall"
        local owned = onStall and stall ~= nil and stall.ownerUser ~= nil
        local fixed = owned and stall.origin == "kit"
        setVisible({ self.nameEntry, self.kindBtn, self.saveBtn, self.groundBtn, self.mapBtn }, onStall and stall ~= nil)
        setVisible(self.expandBtns, owned and not fixed)
        setVisible(self.payBtns, owned and not fixed)
        self.autopayBtn:setVisible(owned and not fixed)
        self.releaseBtn:setVisible(owned)
        self.releaseBtn:setTitle(fixed and tr("UI_ZRZ_Commerce_KitPack", "Desmontar")
            or tr("UI_ZRZ_Commerce_Release", "Abandonar"))
        self.shopBtn:setVisible(owned and SurvivorShopLocalOverlay ~= nil and C.canWork(stall, Client.username()))
        self.claimBtn:setVisible(onStall and stall == nil and (settings.allowPlayerClaims or staff))
        local many = #Client.myStalls() > 1
        setVisible({ self.prevBtn, self.nextBtn }, onStall and many)

        if stall then
            if self.loadedStallId ~= stall.id then
                self.loadedStallId = stall.id
                self.nameEntry:setText(stall.name or "")
                self.kind = stall.kind
            end
            self.kindBtn:setTitle(tr("UI_ZRZ_Commerce_KindButton", "Tipo: %1", M.kindLabel(self.kind or stall.kind)))
            local w, h = C.rectSize(stall.rect)
            for _, b in ipairs(self.expandBtns) do
                local dir = DIR_LABEL[b.direction]
                local cost = C.expandCost(stall.rect, b.direction, settings)
                b:setTitle(tr(dir[1], dir[2]) .. "  $" .. tostring(cost))
                local grows = (b.direction == "north" or b.direction == "south") and h or w
                b:setEnable(grows < settings.maxSize or staff)
            end
            local daily = C.upkeepPerDay(stall.rect, settings)
            for _, b in ipairs(self.payBtns) do
                local days = b.days > 0 and b.days or settings.maxPrepaidDays
                local label = b.days > 0 and tr("UI_ZRZ_Commerce_PayDays", "+%1d", tostring(days))
                    or tr("UI_ZRZ_Commerce_PayMax", "Encher")
                b:setTitle(label .. "  $" .. tostring(days * daily))
                b:setEnable(daily > 0)
            end
            self.autopayBtn:setTitle(stall.autopay ~= false and tr("UI_ZRZ_Commerce_AutopayOn", "Debito: sim")
                or tr("UI_ZRZ_Commerce_AutopayOff", "Debito: nao"))
        end
        self.groundBtn:setTitle(self.showGround and tr("UI_ZRZ_Commerce_GroundHide", "Esconder area")
            or tr("UI_ZRZ_Commerce_GroundShow", "Mostrar area"))

        local onAdmin = self.tab == "admin"
        setVisible({ self.adminName, self.adminPrice, self.drawDistrictBtn, self.drawLotBtn, self.adminList,
            self.adminManageBtn, self.adminMapBtn, self.adminRemoveBtn, self.adminFairBtn }, onAdmin)
        if onAdmin then self:refreshAdminList() end
        self:refreshPartners()
    end

    --- Ponto mostrado na aba Socios: o que esta aberto (dono/staff) ou o primeiro em que e socio.
    function Window:partnerStall()
        local me = Client.username()
        local stall = self:currentStall()
        if stall and stall.ownerUser and (C.isOwner(stall, me) or Client.isStaff()) then return stall end
        local snap = Client.getSnapshot()
        local chosen = self.partnerStallId and snap.stalls[self.partnerStallId] or nil
        if chosen and C.isPartner(chosen, me) then return chosen end
        chosen = Client.partnerStalls()[1]
        self.partnerStallId = chosen and chosen.id or nil
        return chosen
    end

    function Window:refreshPartners()
        local on = self.tab == "partners"
        local stall = on and self:partnerStall() or nil
        local me = Client.username()
        local boss = stall ~= nil and (C.isOwner(stall, me) or Client.isStaff())
        setVisible({ self.partnerEntry, self.partnerAddBtn, self.partnerRemoveBtn }, on and boss)
        self.partnerLeaveBtn:setVisible(on and stall ~= nil and not boss and C.isPartner(stall, me))
        self.partnerList:setVisible(on and stall ~= nil)
        if not on or not stall then return end
        local rows = {}
        for _, p in ipairs(stall.partners or {}) do
            rows[#rows + 1] = { label = tostring(p.name or p.user), icon = "user", user = p.user,
                right = tr("UI_ZRZ_Commerce_PartnerRole", "repoe e muda precos") }
        end
        self.partnerList:setItems(rows, true)
        self.partnerAddBtn:setEnable(#rows < C.settings().maxPartners)
    end

    function Window:refreshAdminList()
        local snap = Client.getSnapshot()
        local rows = {}
        for _, d in pairs(snap.districts or {}) do
            local w, h = C.rectSize(d.rect)
            local fair = Client.fairOfDistrict(d.id)
            local right = w .. "x" .. h
            if fair then
                right = tr("UI_ZRZ_Commerce_RowFair", "FEIRA ate %1", M.duration(fair.endsAt - Client.serverNow())) .. "  " .. right
            end
            rows[#rows + 1] = { label = tr("UI_ZRZ_Commerce_RowDistrict", "Zona: %1", tostring(d.name)), icon = "map_pin",
                right = right, fair = fair ~= nil, kind = "district", id = d.id, rect = d.rect, sort = "0" .. tostring(d.name) }
        end
        for _, s in pairs(snap.stalls or {}) do
            local w, h = C.rectSize(s.rect)
            local who = s.ownerUser and tostring(s.ownerName or s.ownerUser) or tr("UI_ZRZ_Commerce_Vacant", "vago")
            rows[#rows + 1] = { label = tostring(s.name ~= "" and s.name or s.id),
                icon = s.origin == "admin" and "home" or (s.origin == "kit" and "backpack" or "coin"),
                right = who .. "  " .. w .. "x" .. h, kind = "stall", id = s.id, rect = s.rect, sort = "1" .. tostring(s.name) }
        end
        table.sort(rows, function(a, b) return a.sort < b.sort end)
        local selected = self.adminList:getSelected()
        self.adminRows = rows
        self.adminList:setItems(rows, true)
        if selected then
            for i, row in ipairs(rows) do
                if row.id == selected.id then self.adminList:setSelected(i, true) end
            end
        end
    end

    -- ------------------------------------------------------------ desenho

    local function sectionTitle(self, text, y)
        D.text(self, text, self.L.x0, y, "text", "section")
    end

    local function infoRow(self, y, icon, label, value, color)
        local x = self.L.x0
        I.draw(self, icon, x, y + math.floor((T.fontH.body - 16) / 2), 16, "label")
        D.text(self, label, x + 24, y, "label", "body")
        local vx = x + 24 + 150
        D.text(self, D.truncate(tostring(value), self.L.w0 - (vx - x), "body"), vx, y, color or "text", "body")
    end

    function Window:prerender()
        RZUI.Window.prerender(self)
        if self.isCollapsed then return end
        local cx, cy, cw, ch = self:contentRect()
        local cardY = self.L.cardY
        D.fill(self, cx, cardY, cw, cy + ch - cardY, "card", "card")
        D.outline(self, cx, cardY, cw, cy + ch - cardY, "card", "border")
        if self.tab == "stall" then self:drawStall() end
        if self.tab == "partners" then self:drawPartners() end
        if self.tab == "admin" then
            D.text(self, tr("UI_ZRZ_Commerce_AdminNameLabel", "Nome  /  aluguel do lote ou horas da feira (vazio = padrao)"),
                self.L.x0, self.L.adminLabelY, "label", "body")
        end
    end

    function Window:drawStall()
        local stall = self:currentStall()
        local x0, y = self.L.x0, self.L.cardY + PAD
        local settings = C.settings()
        if not stall then
            D.text(self, tr("UI_ZRZ_Commerce_NoStall", "Voce ainda nao tem um ponto comercial."), x0, y, "text", "section")
            y = y + SECTION
            local hint = settings.onlyInsideZone
                and tr("UI_ZRZ_Commerce_NoStallHintZone", "Va ate uma Zona de Comercio (azul no mapa) e monte o seu.")
                or tr("UI_ZRZ_Commerce_NoStallHint", "Escolha um lugar aberto, sem construcao, e monte o seu.")
            D.text(self, D.truncate(hint, self.L.w0, "body"), x0, y, "label", "body")
            y = y + LINE
            local w = settings.baseSize
            D.text(self, tr("UI_ZRZ_Commerce_NoStallCost", "Custo: $%1 + %2 dia(s) de manutencao. Comeca com %3x%3.",
                tostring(settings.claimCost), tostring(settings.prepaidDaysOnClaim), tostring(w)), x0, y, "label", "body")
            return
        end
        local title = stall.name ~= "" and stall.name or tr("UI_ZRZ_Commerce_Unnamed", "Ponto sem nome")
        D.text(self, D.truncate(title, self.L.w0 - BTN * 3, "section"), x0, y, "text", "section")
        D.accentLine(self, x0, y + T.fontH.section + 2, math.min(self.L.w0 - BTN * 3, D.textW(title, "section")))

        y = self.L.infoY
        local w, h = C.rectSize(stall.rect)
        local snap = Client.getSnapshot()
        local district = stall.districtId and snap.districts[stall.districtId] or nil
        local owner = stall.ownerUser and tostring(stall.ownerName or stall.ownerUser) or tr("UI_ZRZ_Commerce_VacantLot", "Lote vago")
        infoRow(self, y, "user", tr("UI_ZRZ_Commerce_Owner", "Dono"), owner)
        y = y + LINE
        infoRow(self, y, "scale", tr("UI_ZRZ_Commerce_Size", "Tamanho"),
            tr("UI_ZRZ_Commerce_SizeValue", "%1x%2 (maximo %3x%3)", tostring(w), tostring(h), tostring(settings.maxSize)))
        y = y + LINE
        infoRow(self, y, "map_pin", tr("UI_ZRZ_Commerce_District", "Zona"),
            district and district.name or (stall.origin == "admin" and tr("UI_ZRZ_Commerce_AdminLot", "Lote do admin")
                or tr("UI_ZRZ_Commerce_NoDistrict", "Fora de zona")))
        y = y + LINE
        local daily = C.upkeepPerDay(stall.rect, settings)
        infoRow(self, y, "coin", tr("UI_ZRZ_Commerce_Upkeep", "Manutencao"), stall.origin == "kit"
            and tr("UI_ZRZ_Commerce_KitNoUpkeep", "Nenhuma (banca do kit)")
            or tr("UI_ZRZ_Commerce_UpkeepValue", "$%1 por dia", tostring(daily)))
        y = y + LINE
        local fair = Client.fairOfStall(stall)
        if stall.origin == "kit" then
            local left = (tonumber(stall.expiresAt) or 0) - Client.serverNow()
            infoRow(self, y, "clock", tr("UI_ZRZ_Commerce_Status", "Situacao"),
                tr("UI_ZRZ_Commerce_KitLeft", "Banca: desmonta em %1", M.duration(left)), left > 3600000 and "good" or "warn")
        elseif fair and stall.ownerUser then
            infoRow(self, y, "star", tr("UI_ZRZ_Commerce_Status", "Situacao"),
                tr("UI_ZRZ_Commerce_FairNow", "Feira \"%1\": sem manutencao por %2", tostring(fair.name),
                    M.duration(fair.endsAt - Client.serverNow())), "good")
        elseif stall.ownerUser and stall.paidUntil then
            local text, color = M.upkeepStatus(stall, settings, Client.serverNow())
            infoRow(self, y, "clock", tr("UI_ZRZ_Commerce_Status", "Situacao"), text, color)
        elseif not stall.ownerUser then
            local rent = stall.rentPrice or settings.claimCost
            infoRow(self, y, "ticket", tr("UI_ZRZ_Commerce_Rent", "Aluguel"), "$" .. tostring(rent))
        end
        y = y + LINE
        infoRow(self, y, "info", tr("UI_ZRZ_Commerce_Coords", "Local"),
            tostring(stall.rect.x1) .. ", " .. tostring(stall.rect.y1) .. "  (z " .. tostring(stall.rect.z or 0) .. ")")

        sectionTitle(self, tr("UI_ZRZ_Commerce_SectionName", "Nome e tipo"), self.L.nameSectionY)
        if stall.ownerUser and stall.origin ~= "kit" then
            sectionTitle(self, tr("UI_ZRZ_Commerce_SectionExpand", "Expandir (+1 fileira)"), self.L.expandSectionY)
            sectionTitle(self, tr("UI_ZRZ_Commerce_SectionPay", "Manutencao"), self.L.paySectionY)
        end

        if self.showGround then
            local player = getPlayer()
            if player then Tool.paintRect(player, stall.rect, true) end
        end
    end

    function Window:drawPartners()
        local x0, y = self.L.x0, self.L.partnerLabelY
        local stall = self:partnerStall()
        if not stall then
            D.text(self, tr("UI_ZRZ_Commerce_NoStall", "Voce ainda nao tem um ponto comercial."), x0, y, "text", "section")
            return
        end
        local title = tr("UI_ZRZ_Commerce_PartnersOf", "Socios de \"%1\"", tostring(stall.name))
        D.text(self, D.truncate(title, self.L.w0, "section"), x0, y, "text", "section")
        D.accentLine(self, x0, y + T.fontH.section + 2, math.min(self.L.w0, D.textW(title, "section")))
        y = y + SECTION
        D.text(self, D.truncate(tr("UI_ZRZ_Commerce_PartnersHelp1",
            "Socio repoe o estoque, muda precos e mexe nos moveis do ponto."), self.L.w0, "body"), x0, y, "label", "body")
        y = y + LINE
        D.text(self, D.truncate(tr("UI_ZRZ_Commerce_PartnersHelp2",
            "Nao expande, nao paga e nao abandona. O dinheiro das vendas e do dono."), self.L.w0, "body"), x0, y, "label", "body")
        y = y + LINE
        D.text(self, D.truncate(tr("UI_ZRZ_Commerce_PartnersMax", "Maximo: %1 socio(s), chamados pelo nome (online).",
            tostring(C.settings().maxPartners)), self.L.w0, "body"), x0, y, "label", "body")
    end

    function Window:render()
        RZUI.Window.render(self)
    end

    -- ------------------------------------------------------------ acoes

    function Window:onPrev() self:cycle(-1) end
    function Window:onNext() self:cycle(1) end

    function Window:cycle(step)
        local mine = Client.myStalls()
        if #mine < 2 then return end
        local index = 1
        for i, s in ipairs(mine) do if s.id == self.stallId then index = i end end
        index = ((index - 1 + step) % #mine) + 1
        self.stallId = mine[index].id
        self:refresh()
    end

    function Window:onKind()
        local current = self.kind or "shop"
        local nextKind = C.KINDS[1]
        for i, k in ipairs(C.KINDS) do
            if k == current then nextKind = C.KINDS[(i % #C.KINDS) + 1] end
        end
        self.kind = nextKind
        self:refresh()
    end

    function Window:onSave()
        local stall = self:currentStall()
        if not stall then return end
        Client.send("update", { stallId = stall.id, name = self.nameEntry:getText(), kind = self.kind })
    end

    function Window:onExpand(btn)
        local stall = self:currentStall()
        if not stall then return end
        local settings = C.settings()
        local cost = C.expandCost(stall.rect, btn.direction, settings)
        local dir = DIR_LABEL[btn.direction]
        Tool.confirm(tr("UI_ZRZ_Commerce_ExpandConfirm", "Expandir 1 fileira para %1 por $%2?\nFique dentro do ponto.",
            tr(dir[1], dir[2]), tostring(cost)), function()
            Client.send("expand", { stallId = stall.id, direction = btn.direction })
        end)
    end

    function Window:onPay(btn)
        local stall = self:currentStall()
        if not stall then return end
        local days = btn.days > 0 and btn.days or C.settings().maxPrepaidDays
        Client.send("payUpkeep", { stallId = stall.id, days = days })
    end

    function Window:onAutopay()
        local stall = self:currentStall()
        if not stall then return end
        Client.send("update", { stallId = stall.id, autopay = stall.autopay == false })
    end

    function Window:onGround()
        self.showGround = not self.showGround
        self:refresh()
    end

    function Window:onMap()
        local stall = self:currentStall()
        if stall and C.Map and C.Map.focus then C.Map.focus(stall.rect) end
    end

    function Window:onShop()
        local stall = self:currentStall()
        if stall and SurvivorShopLocalOverlay and SurvivorShopLocalOverlay.open then
            local inside = false
            local p = getPlayer()
            if p then inside = C.rectContains(stall.rect, p:getX(), p:getY(), p:getZ()) end
            SurvivorShopLocalOverlay.open({ mode = inside and "stock" or "mine", stallId = stall.id })
        end
    end

    function Window:onRelease()
        local stall = self:currentStall()
        if not stall then return end
        if stall.origin == "kit" then
            Tool.confirm(tr("UI_ZRZ_Commerce_KitPackConfirm", "Desmontar a banca \"%1\"? O kit volta para o inventario.",
                tostring(stall.name)), function() Client.send("release", { stallId = stall.id }) end)
            return
        end
        local text = stall.origin == "admin"
            and tr("UI_ZRZ_Commerce_ReleaseLotConfirm", "Devolver o lote \"%1\"? O dinheiro pago nao volta.", tostring(stall.name))
            or tr("UI_ZRZ_Commerce_ReleaseConfirm", "Abandonar o ponto \"%1\"? A area fica livre e o dinheiro pago nao volta.",
                tostring(stall.name))
        Tool.confirm(text, function() Client.send("release", { stallId = stall.id }) end)
    end

    function Window:onClaim()
        Tool.open()
    end

    local function adminName(self) return C.normalizeName(self.adminName:getText()) end

    function Window:onDrawDistrict()
        local name = adminName(self)
        Tool.open({ mode = "drag", kind = "district", onDone = function(rect)
            Client.send("adminCreateDistrict", { name = name, rect = rect })
        end })
    end

    function Window:onDrawLot()
        local name = adminName(self)
        local price = tonumber(self.adminPrice:getText())
        Tool.open({ mode = "drag", kind = "lot", onDone = function(rect)
            Client.send("adminCreateLot", { name = name, rect = rect, rentPrice = price })
        end })
    end

    function Window:onAdminManage()
        local row = self.adminList:getSelected()
        if not row or row.kind ~= "stall" then return end
        self.stallId = row.id
        self.loadedStallId = nil
        self.tab = "stall"
        self:refresh()
    end

    function Window:onAdminMap()
        local row = self.adminList:getSelected()
        if row and C.Map and C.Map.focus then C.Map.focus(row.rect) end
    end

    function Window:onAdminRemove()
        local row = self.adminList:getSelected()
        if not row then return end
        if row.kind == "district" then
            Tool.confirm(tr("UI_ZRZ_Commerce_RemoveDistrictConfirm", "Remover a Zona de Comercio \"%1\"? Os pontos dentro dela continuam.",
                row.label), function() Client.send("adminDeleteDistrict", { districtId = row.id }) end)
        else
            Tool.confirm(tr("UI_ZRZ_Commerce_RemoveStallConfirm", "Remover o ponto \"%1\" de vez?", row.label),
                function() Client.send("adminRemoveStall", { stallId = row.id }) end)
        end
    end

    function Window:onPartnerAdd()
        local stall = self:partnerStall()
        local name = self.partnerEntry:getText()
        if not stall or not name or name == "" then return end
        Client.send("addPartner", { stallId = stall.id, username = name })
        self.partnerEntry:setText("")
    end

    function Window:onPartnerRemove()
        local stall = self:partnerStall()
        local row = self.partnerList:getSelected()
        if not stall or not row then return end
        Tool.confirm(tr("UI_ZRZ_Commerce_PartnerRemoveConfirm", "Tirar %1 da sociedade?", tostring(row.label)),
            function() Client.send("removePartner", { stallId = stall.id, username = row.user }) end)
    end

    function Window:onPartnerLeave()
        local stall = self:partnerStall()
        if not stall then return end
        Tool.confirm(tr("UI_ZRZ_Commerce_PartnerLeaveConfirm", "Sair da sociedade de \"%1\"?", tostring(stall.name)),
            function() Client.send("removePartner", { stallId = stall.id, username = Client.username() }) end)
    end

    function Window:onAdminFair()
        local row = self.adminList:getSelected()
        if not row or row.kind ~= "district" then
            Client.notify(tr("UI_ZRZ_Commerce_FairPick", "Escolha uma Zona de Comercio na lista."), "bad")
            return
        end
        if row.fair then
            Tool.confirm(tr("UI_ZRZ_Commerce_FairEndConfirm", "Encerrar a feira agora?"),
                function() Client.send("adminEndFair", { districtId = row.id }) end)
            return
        end
        local hours = tonumber(self.adminPrice:getText()) or C.settings().fairHours
        local name = adminName(self)
        Tool.confirm(tr("UI_ZRZ_Commerce_FairConfirm", "Abrir uma feira nesta zona por %1h? Todos online recebem o aviso.",
            tostring(hours)), function()
            Client.send("adminStartFair", { districtId = row.id, hours = hours, name = name })
        end)
    end

    function Window:close()
        self:setVisible(false)
        self:removeFromUIManager()
        if M.instance == self then M.instance = nil end
    end

    return Window
end

--- Abre o Gerenciador (no ponto `stallId`, se dado).
function M.open(stallId, tab)
    if not kitActive() then
        Client.notify(tr("UI_ZRZ_Commerce_NeedKit", "O Gerenciador precisa do mod RZ_UIKit."), "bad")
        return nil
    end
    local Win = defineWindow()
    local inst = M.instance
    if not inst then
        local core = getCore()
        inst = Win:new(math.floor((core:getScreenWidth() - 600) / 2), math.floor((core:getScreenHeight() - 600) / 2))
        inst:initialise()
        inst:addToUIManager()
        M.instance = inst
    end
    inst:setVisible(true)
    inst:bringToTop()
    if stallId then inst.stallId = stallId inst.loadedStallId = nil end
    if tab then inst.tab = tab end
    inst:refresh()
    Client.requestSnapshot()
    return inst
end

Client.onChange(function()
    local inst = M.instance
    if inst and inst:getIsVisible() then inst:refresh() end
end)
