--[[ RZUI/Equip/Panel.lua ------------------------------------------------------------------------

    PAINEL DE EQUIPAMENTO (RZUI.EquipPanel), opcao `equip_panel`. Uma janela do kit (RZUI.Window) com:

        barra de botoes     olho (esconde o equipado da lista do inventario), camisa (tira tudo / veste
                            de volta), cabide (guarda-roupa), corrente (acoplar / soltar)
        boneco 3D           o personagem no meio (arraste para girar)
        14 caixas de roupa  7 de cada lado; camadas extras viram chips ao lado da caixa
        2 maos              nos cantos de baixo do boneco, com um botao de trocar entre elas
        hotbar              os pontos de fixacao do hotbar do jogo, logo abaixo
        faixa "Soltar"      arraste uma peca ate ela para jogar no chao

    ACOPLADA (padrao) a janela segue o inventario, grudada no lado esquerdo (ou direito, opcao
    `equip_dock_right`; vira o outro lado se nao couber na tela) e nao se move. SOLTA, arrasta-se pela
    barra de titulo e redimensiona-se pelo canto: as caixas mantem o tamanho e o boneco/espacos
    absorvem a diferenca.

    ESTADO por personagem em getModData().RZUI_EquipUI = { open, docked, hide, x, y, w, h }.
    Abrir/fechar: RZUI.EquipPanel.toggle(player).

    LIMITES: sem joypad (o jogo nao navega por foco nesta janela); o boneco usa o modelo 3D do jogo
    (mesmo da tela do personagem); nada disto foi visto dentro do jogo ainda.
]]

require "RZUI/Window"
require "RZUI/Button"
require "RZUI/Draw"
require "RZUI/Icons"
require "RZUI/Options"
require "ISUI/ISUI3DModel"
require "ISUI/ISToolTipInv"
require "RZUI/Equip/Catalog"
require "RZUI/Equip/Actions"
require "RZUI/Equip/Slot"

RZUI.EquipPanel = RZUI.Window:derive("RZUI_EquipPanel")
local P = RZUI.EquipPanel
local T = RZUI.T
local D = RZUI.Draw
local E = RZUI.Equip

local floor, max, min = math.floor, math.max, math.min

RZUI.Options.register("equip_dock_right", false, "UI_RZUI_Opt_equip_dock_right", "UI_RZUI_Opt_equip_dock_right_tip")

P.instances = P.instances or {}      -- playerNum -> painel aberto

local HOTBAR_GAP = 4
local ROWS = 7

-- Estado salvo -----------------------------------------------------------------------------------

function E.uiState(player)
    local md = player:getModData()
    if type(md.RZUI_EquipUI) ~= "table" then md.RZUI_EquipUI = { docked = true } end
    return md.RZUI_EquipUI
end

-- Medidas ----------------------------------------------------------------------------------------

local function metrics(self)
    local m = {}
    m.sz = E.slotSize()
    m.colW = m.sz + E.chipWidth()
    m.gap = T.space.sm
    m.pad = T.padWindow
    m.th = self:titleBarHeight()
    m.btn = T.btnH
    m.midMin = max(m.sz * 3, 120)
    m.minW = 2 * m.pad + 2 * m.colW + 2 * m.gap + m.midMin
    m.colMinH = ROWS * m.sz + (ROWS - 1) * 4
    m.minH = m.th + m.pad + m.btn + m.gap + m.colMinH + m.gap + m.sz + m.gap + m.btn + m.pad
    return m
end

-- Construcao -------------------------------------------------------------------------------------

function P:new(player, page)
    local o = RZUI.Window.new(self, 0, 0, 100, 100, getText("UI_RZUI_Equip_Title"))
    o.player = player
    o.pn = player:getPlayerNum()
    o.page = page
    o.opacityRegion = "inventory"   -- transparencia junto com o inventario (RZUI/Opacity.lua)
    o.slots = {}              -- caixas de roupa por id
    o.hands = {}
    o.hotbarSlots = {}
    o.pin = true
    o.tick = 0
    o.layoutW, o.layoutH = 0, 0
    o.worn = {}
    o.stateUI = E.uiState(player)
    o.resizable = true
    local m = metrics(o)
    o.minimumWidth, o.minimumHeight = m.minW, m.minH
    local st = o.stateUI
    o:setWidth(st.w and max(st.w, m.minW) or m.minW + 40)
    o:setHeight(st.h and max(st.h, m.minH) or m.minH)
    return o
end

local function addButton(self, icon, tipKey, fn)
    local b = RZUI.Button:new(0, 0, T.btnH, T.btnH, "", self, fn, { kind = "ghost", icon = icon })
    b.tooltip = getText(tipKey)
    b:initialise()
    b:instantiate()
    self:addChild(b)
    return b
end

function P:createChildren()
    RZUI.Window.createChildren(self)
    local player = self.player

    for _, s in ipairs(E.SLOTS) do
        local slot = RZUI.EquipSlot:new(0, 0, {
            kind = "worn", id = s.id, side = s.side, panel = self, player = player,
            label = getText("UI_RZUI_Equip_Slot_" .. s.id),
        })
        slot:initialise()
        slot:instantiate()
        self:addChild(slot)
        self.slots[s.id] = slot
    end

    for _, primary in ipairs({ true, false }) do
        local slot = RZUI.EquipSlot:new(0, 0, {
            kind = "hand", primary = primary, side = primary and "R" or "L", panel = self, player = player,
            label = getText(primary and "UI_RZUI_Equip_Hand_Primary" or "UI_RZUI_Equip_Hand_Secondary"),
        })
        slot:initialise()
        slot:instantiate()
        self:addChild(slot)
        self.hands[primary and "primary" or "secondary"] = slot
    end

    self.btnHide = addButton(self, "eye", "UI_RZUI_Equip_Tip_Hide", self.onToggleHide)
    self.btnStrip = addButton(self, "shirt", "UI_RZUI_Equip_Tip_Strip", self.onToggleStrip)
    self.btnWardrobe = addButton(self, "hanger", "UI_RZUI_Equip_Tip_Wardrobe", self.onWardrobe)
    self.btnDock = addButton(self, "link", "UI_RZUI_Equip_Tip_Dock", self.onToggleDock)
    self.btnSwap = addButton(self, "swap", "UI_RZUI_Equip_Tip_Swap", self.onSwapHands)

    -- Boneco 3D: mesma sequencia da tela do personagem do jogo.
    local avatar = ISUI3DModel:new(0, 0, 100, 100)
    avatar:setVisible(true)
    self:addChild(avatar)
    avatar:setOutfitName("Foreman", false, false)
    avatar:setState("idle")
    avatar:setDirection(IsoDirections.S)
    avatar:setIsometric(false)
    avatar:setCharacter(player)
    self.avatar = avatar

    self:layoutAll()
    self:refresh()
    self:syncButtons()
end

-- Layout -----------------------------------------------------------------------------------------

function P:layoutAll()
    local m = metrics(self)
    local w, h = self.width, self.height
    self.layoutW, self.layoutH = w, h
    self.m = m

    -- barra de botoes, a direita
    local bx = w - m.pad - m.btn
    local by = m.th + m.pad
    for _, b in ipairs({ self.btnDock, self.btnWardrobe, self.btnStrip, self.btnHide }) do
        b:setX(bx); b:setY(by); b:setWidth(m.btn); b:setHeight(m.btn)
        bx = bx - m.btn - T.space.xs
    end

    local colTop = by + m.btn + m.gap
    local colBottom = h - m.pad - m.btn - m.gap - m.sz - m.gap
    local colH = max(colBottom - colTop, m.colMinH)
    local step = floor((colH - m.sz) / (ROWS - 1))
    self.colTop, self.colH, self.step = colTop, colH, step

    local function place(side)
        local list = E.slotsOf(side)
        local x = (side == "L") and m.pad or (w - m.pad - m.colW)
        for i, s in ipairs(list) do
            local slot = self.slots[s.id]
            slot:setX(x)
            slot:setY(colTop + (i - 1) * step)
        end
    end
    place("L")
    place("R")

    -- meio: boneco + maos
    local mx = m.pad + m.colW + m.gap
    local mw = w - 2 * mx
    self.midX, self.midW = mx, mw
    self.avatar:setX(mx); self.avatar:setY(colTop)
    self.avatar:setWidth(mw); self.avatar:setHeight(colH - m.sz - 4)
    local handY = colTop + colH - m.sz
    self.hands.secondary:setX(mx); self.hands.secondary:setY(handY)
    self.hands.primary:setX(mx + mw - self.hands.primary.width); self.hands.primary:setY(handY)
    local sw = 24
    self.btnSwap:setWidth(sw); self.btnSwap:setHeight(sw)
    self.btnSwap:setX(mx + floor((mw - sw) / 2)); self.btnSwap:setY(handY + floor((m.sz - sw) / 2))

    -- hotbar
    self.hotbarY = colTop + colH + m.gap
    self:layoutHotbar()

    -- faixa de soltar no chao
    self.floorRect = { x = m.pad, y = h - m.pad - m.btn, w = w - 2 * m.pad, h = m.btn }
end

function P:layoutHotbar()
    local m = self.m
    local n = #self.hotbarSlots
    if n == 0 then return end
    local avail = self.width - 2 * m.pad
    local size = min(m.sz, floor((avail - (n - 1) * HOTBAR_GAP) / n))
    local total = n * size + (n - 1) * HOTBAR_GAP
    local x = floor((self.width - total) / 2)
    for _, slot in ipairs(self.hotbarSlots) do
        slot:setX(x); slot:setY(self.hotbarY)
        slot:setWidth(size); slot:setHeight(size)
        slot.size = size
        x = x + size + HOTBAR_GAP
    end
end

function P:rebuildHotbar(list)
    for _, s in ipairs(self.hotbarSlots) do self:removeChild(s) end
    self.hotbarSlots = {}
    for _, e in ipairs(list) do
        local slot = RZUI.EquipSlot:new(0, 0, {
            kind = "hotbar", index = e.index, panel = self, player = self.player,
            size = self.m and self.m.sz or E.slotSize(), label = "",
        })
        slot:initialise()
        slot:instantiate()
        self:addChild(slot)
        self.hotbarSlots[#self.hotbarSlots + 1] = slot
    end
    self:layoutHotbar()
end

-- Dados ------------------------------------------------------------------------------------------

function P:refresh()
    local player = self.player
    local bySlot = E.collect(player)
    for id, slot in pairs(self.slots) do
        slot:setItems(bySlot[id])
    end
    local p, s, both = E.hands(player)
    self.hands.primary:setItems(p and { p } or {})
    self.hands.secondary:setItems(s and { s } or {})
    self.hands.primary.both = both
    self.hands.secondary.both = false
    if both then self.hands.secondary:setItems({}) end

    local list = E.hotbarSlots(player)
    if #list ~= #self.hotbarSlots then self:rebuildHotbar(list) end
    for i, e in ipairs(list) do
        local slot = self.hotbarSlots[i]
        slot:setItems(e.item and { e.item } or {})
        slot.label = getTextOrNull and (getTextOrNull("IGUI_HotbarAttachment_" .. tostring(e.slot.slotType)) or e.slot.name) or ""
    end
end

--- Assinatura do que esta vestido (para reatribuir o boneco quando a roupa muda).
local function wornSignature(player)
    local _, all = E.collect(player)
    local ids = {}
    for i, it in ipairs(all) do ids[i] = tostring(it:getID()) end
    return table.concat(ids, ",")
end

-- Botoes -----------------------------------------------------------------------------------------

function P:syncButtons()
    local st = self.stateUI
    self.btnHide:setIcon(st.hide and "eye_off" or "eye")
    self.btnHide.tooltip = getText(st.hide and "UI_RZUI_Equip_Tip_Show" or "UI_RZUI_Equip_Tip_Hide")
    local stripped = E.isStripped(self.player)
    self.btnStrip.tooltip = getText(stripped and "UI_RZUI_Equip_Tip_Redress" or "UI_RZUI_Equip_Tip_Strip")
    self.btnDock:setIcon(st.docked and "link" or "unlink")
    self.btnDock.tooltip = getText(st.docked and "UI_RZUI_Equip_Tip_Undock" or "UI_RZUI_Equip_Tip_Dock")
    self:setResizable(not st.docked)
    self.moveWithMouse = not st.docked
end

function P:refreshInventoryList()
    local page = getPlayerInventory and getPlayerInventory(self.pn)
    if page and page.inventoryPane then page.inventoryPane:refreshContainer() end
end

function P:onToggleHide()
    local st = self.stateUI
    st.hide = not st.hide
    self:syncButtons()
    self:refreshInventoryList()
end

function P:onToggleStrip()
    E.toggleStrip(self.player)
    self:syncButtons()
end

function P:onSwapHands()
    E.swapHands(self.player)
end

function P:onWardrobe()
    if RZUI.Wardrobe then RZUI.Wardrobe.toggle(self.player, self) end
end

function P:onToggleDock()
    local st = self.stateUI
    st.docked = not st.docked
    if not st.docked then
        st.x, st.y = self:getX(), self:getY()
    end
    self:syncButtons()
end

-- Janela da camada (popup de camadas) ----------------------------------------------------------------

local Layers = ISPanel:derive("RZUI_EquipLayers")

function Layers:new(panel, slot)
    local rowH = T.snap(T.fontH.body + 12)
    local items = {}
    for i = #slot.items, 1, -1 do items[#items + 1] = slot.items[i] end   -- de cima para baixo
    local w = 220
    local h = #items * rowH + 2 * T.space.xs
    local o = ISPanel.new(self, 0, 0, w, h)
    o.background = false
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.panel, o.slot, o.items, o.rowH = panel, slot, items, rowH
    o.away = 0
    return o
end

function Layers:prerender()
    D.fill(self, 0, 0, self.width, self.height, "card", "card")
    D.outline(self, 0, 0, self.width, self.height, "card", "border")
end

function Layers:rowAt(y)
    local i = floor((y - T.space.xs) / self.rowH) + 1
    if i >= 1 and i <= #self.items then return i end
    return nil
end

function Layers:render()
    local my = self:getMouseY()
    local hover = self:isMouseOver() and self:rowAt(my) or nil
    for i, item in ipairs(self.items) do
        local y = T.space.xs + (i - 1) * self.rowH
        if i == hover then D.rect(self, 1, y, self.width - 2, self.rowH, "hover") end
        E.drawItem(self, item, T.space.sm, y + floor((self.rowH - 24) / 2), 24, 24, 1)
        D.text(self, D.truncate(item:getDisplayName(), self.width - 24 - 3 * T.space.sm, "body"),
            T.space.sm + 24 + T.space.sm, y + floor((self.rowH - T.fontH.body) / 2), i == 1 and "text" or "label", "body")
    end
end

function Layers:onMouseUp(x, y)
    local i = self:rowAt(y)
    if i then self.slot:release(self.items[i]) end
    self.panel:closeLayers()
    return true
end

function Layers:onRightMouseUp(x, y)
    local i = self:rowAt(y)
    if i then
        ISInventoryPaneContextMenu.createMenu(self.panel.pn, true, { self.items[i] }, getMouseX(), getMouseY())
    end
    return true
end

function Layers:update()
    if self:isMouseOver() or self.slot:isMouseOver() then self.away = 0 else self.away = self.away + 1 end
    if self.away > 25 then self.panel:closeLayers() end
end

function P:openLayers(slot)
    self:closeLayers()
    if #slot.items < 2 then return end
    local pop = Layers:new(self, slot)
    pop:initialise()
    pop:instantiate()
    local x = slot:getX() + slot.boxX + slot.size + T.space.xs
    local y = slot:getY()
    if x + pop.width > self.width then x = slot:getX() + slot.boxX - pop.width - T.space.xs end
    pop:setX(max(0, x)); pop:setY(max(0, min(y, self.height - pop.height)))
    self:addChild(pop)
    pop:bringToTop()
    self.layers = pop
end

function P:closeLayers()
    if self.layers then
        self:removeChild(self.layers)
        self.layers = nil
    end
end

-- Quadro ------------------------------------------------------------------------------------------

-- nao chamar de "dock": o ISUIElement do B42.22 define o.dock = ISDock.None na instancia
function P:dockToPage()
    local page = self.page
    if not page or not page:getIsVisible() or page.isCollapsed then
        self:setVisible(false)
        return
    end
    self:setVisible(true)
    local sw = getCore():getScreenWidth()
    local right = RZUI.Options.enabled("equip_dock_right")
    local px, py = page:getAbsoluteX(), page:getAbsoluteY()
    local x = right and (px + page:getWidth()) or (px - self.width)
    if x < 0 then x = px + page:getWidth() end                         -- nao cabe a esquerda
    if x + self.width > sw then x = max(0, px - self.width) end         -- nao cabe a direita
    self:setX(x)
    self:setY(py)
end

local function overAnyUI()
    local mx, my = getMouseX(), getMouseY()
    local uis = UIManager.getUI()
    for i = 0, uis:size() - 1 do
        if uis:get(i):isPointOver(mx, my) then return true end
    end
    return false
end

--- Soltou uma peca arrastada de uma caixa nossa e ninguem tratou: fora de toda janela = chao.
function P:resolveDrag()
    local src = ISMouseDrag.draggingFocus
    if not src or src.panel ~= self or isMouseButtonDown(0) then return end
    if ISMouseDrag.dragging ~= nil and not overAnyUI() then
        for _, item in ipairs(ISInventoryPane.getActualItems(ISMouseDrag.dragging)) do
            E.drop(self.player, item)
        end
    end
    src:endDrag()
    E.clearDrag()
end

function P:updateTooltip()
    local item
    self.hoverLabel = nil
    if not (ISMouseDrag and ISMouseDrag.dragging) then
        local function pick(slot)
            if slot:isMouseOver() and not self:layersOver() then
                item = item or slot:topItem()
                if not slot:topItem() and slot.label ~= "" then
                    self.hoverLabel = slot.label
                end
            end
        end
        for _, s in pairs(self.slots) do pick(s) end
        pick(self.hands.primary); pick(self.hands.secondary)
        for _, s in ipairs(self.hotbarSlots) do pick(s) end
    end
    local menu = getPlayerContextMenu and getPlayerContextMenu(self.pn)
    if item and not (menu and menu:isAnyVisible()) then
        if self.toolRender then
            self.toolRender:setItem(item)
            self.toolRender:bringToTop()
        else
            self.toolRender = ISToolTipInv:new(item)
            self.toolRender:initialise()
            self.toolRender:addToUIManager()
            self.toolRender:setOwner(self)
            self.toolRender:setCharacter(self.player)
        end
        self.toolRender:setVisible(true)
    elseif self.toolRender then
        self.toolRender:setVisible(false)
    end
end

function P:layersOver()
    return self.layers ~= nil and self.layers:isMouseOver()
end

function P:update()
    ISCollapsableWindow.update(self)
    self.tick = self.tick + 1

    -- personagem morreu / renasceu: este painel e do personagem antigo
    if getSpecificPlayer(self.pn) ~= self.player or self.player:isDead() then
        self.stateUI.open = false
        self:close()
        return
    end

    if self.stateUI.docked then self:dockToPage() end
    if self.width ~= self.layoutW or self.height ~= self.layoutH then self:layoutAll() end
    if not self:getIsVisible() then return end

    if self.tick % 5 == 0 then
        self:refresh()
        self:syncButtons()
        local st = self.stateUI
        if not st.docked then
            st.x, st.y, st.w, st.h = self:getX(), self:getY(), self.width, self.height
        end
    end
    if self.tick % 10 == 0 then
        local sig = wornSignature(self.player)
        if sig ~= self.wornSig then
            self.wornSig = sig
            self.avatar:setCharacter(self.player)
        end
    end

    self:resolveDrag()
    self:updateTooltip()
end

function P:prerender()
    RZUI.Window.prerender(self)
    -- fundo do boneco
    if self.midX then
        D.fill(self, self.midX, self.colTop, self.midW, self.colH - self.m.sz - 4, "card", "content",
            RZUI.Opacity.mul(self.opacityRegion))
        D.outline(self, self.midX, self.colTop, self.midW, self.colH - self.m.sz - 4, "card", "border", 0.6)
    end
end

function P:render()
    RZUI.Window.render(self)

    -- faixa de soltar no chao
    local fr = self.floorRect
    if fr then
        local dragging = ISMouseDrag and ISMouseDrag.dragging ~= nil and self.dragFrom ~= nil
        local over = dragging and self:getMouseX() >= fr.x and self:getMouseX() < fr.x + fr.w
            and self:getMouseY() >= fr.y and self:getMouseY() < fr.y + fr.h
        D.fill(self, fr.x, fr.y, fr.w, fr.h, "card", over and "hover" or "content")
        D.outline(self, fr.x, fr.y, fr.w, fr.h, "card", over and "good" or "border", dragging and 1 or 0.6)
        local label = getText("UI_RZUI_Equip_Drop")
        local lw = D.textW(label, "body") + 20
        local lx = fr.x + floor((fr.w - lw) / 2)
        RZUI.Icons.draw(self, "drop", lx, fr.y + floor((fr.h - 16) / 2), 16, dragging and "text" or "dim")
        D.text(self, label, lx + 20, fr.y + floor((fr.h - T.fontH.body) / 2), dragging and "text" or "dim", "body")
    end

    -- nome da caixa vazia sob o mouse
    if self.hoverLabel then
        local lw = D.textW(self.hoverLabel, "body") + 2 * T.space.sm
        local lh = T.fontH.body + T.space.sm
        local lx = min(self:getMouseX() + 14, self.width - lw - 2)
        local ly = self:getMouseY() + 18
        D.fill(self, lx, ly, lw, lh, "chip", "title")
        D.outline(self, lx, ly, lw, lh, "chip", "border")
        D.text(self, self.hoverLabel, lx + T.space.sm, ly + floor((lh - T.fontH.body) / 2), "text", "body")
    end

    -- o item arrastado acompanha o mouse
    local from = self.dragFrom
    if from and from.dragItem and ISMouseDrag.dragging ~= nil then
        local mx, my = self:getMouseX(), self:getMouseY()
        E.drawItem(self, from.dragItem, mx - 16, my - 16, 32, 32, 0.9)
    end
end

--- Soltar sobre a faixa do chao (o painel recebe o mouse-up, as caixas nao).
function P:onMouseUp(x, y)
    local from = self.dragFrom
    local fr = self.floorRect
    if from and ISMouseDrag.dragging ~= nil and fr and x >= fr.x and x < fr.x + fr.w and y >= fr.y and y < fr.y + fr.h then
        for _, item in ipairs(ISInventoryPane.getActualItems(ISMouseDrag.dragging)) do
            E.drop(self.player, item)
        end
        from:endDrag()
        E.clearDrag()
        return true
    end
    return RZUI.Window.onMouseUp(self, x, y)
end

-- Abrir / fechar -----------------------------------------------------------------------------------

function P:close()
    local st = self.stateUI
    if not st.docked then st.x, st.y, st.w, st.h = self:getX(), self:getY(), self.width, self.height end
    st.open = false
    self:closeLayers()
    if self.toolRender then
        self.toolRender:removeFromUIManager()
        self.toolRender:setVisible(false)
        self.toolRender = nil
    end
    if RZUI.Wardrobe then RZUI.Wardrobe.closeFor(self.player) end
    P.instances[self.pn] = nil
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
end

--- Abre o painel do jogador (cria se preciso). `page` = janela de inventario dele.
function P.open(player, page)
    local pn = player:getPlayerNum()
    local inst = P.instances[pn]
    if inst then return inst end
    page = page or getPlayerInventory(pn)
    local panel = P:new(player, page)
    panel:initialise()
    panel:instantiate()
    panel.stateUI.open = true
    local st = panel.stateUI
    if not st.docked and st.x then
        panel:setX(st.x); panel:setY(st.y)
    end
    panel:addToUIManager()
    panel:setVisible(true)
    P.instances[pn] = panel
    return panel
end

function P.toggle(player, page)
    local inst = P.instances[player:getPlayerNum()]
    if inst then inst:close() else P.open(player, page) end
end

return P
