--[[ RZUI/Equip/Slot.lua ------------------------------------------------------------------------

    Caixa do painel de equipamento (RZUI.EquipSlot). Tres tipos:
      worn    caixa de roupa (id de E.SLOTS): mostra a peca de cima; as outras camadas viram "chips"
              ao lado (icones pequenos); clicar nos chips abre a lista de camadas
      hand    mao (primary = true: principal; false: secundaria)
      hotbar  ponto de fixacao do hotbar do jogo (index = posicao)

    ARRASTAR E SOLTAR segue o protocolo do jogo (ISMouseDrag.dragging / draggingFocus), entao
    funciona com o painel de itens do vanilla nos dois sentidos:
      painel de itens -> caixa      veste / poe na mao / prende no hotbar
      caixa -> painel de itens      o painel faz a transferencia (o vanilla tira a peca antes)
      caixa -> caixa                veste / poe na mao / prende
      caixa -> chao                 soltar fora de qualquer janela (ou na faixa "Soltar" do painel)
    Clique duplo = tirar. Clique direito = menu do item (o mesmo do inventario).

    Visual: corpo `card`, contorno `border`; destino valido durante o arrasto = contorno `good`, invalido =
    `bad`. Vermelho de marca nao e usado aqui.
]]

require "ISUI/ISPanel"
require "RZUI/Draw"
require "RZUI/Icons"
require "RZUI/Equip/Catalog"
require "RZUI/Equip/Actions"

RZUI.EquipSlot = ISPanel:derive("RZUI_EquipSlot")
local C = RZUI.EquipSlot
local T = RZUI.T
local D = RZUI.Draw
local E = RZUI.Equip

local floor, max = math.floor, math.max

local DRAG_PX = 5            -- distancia para o clique virar arrasto
local CHIP = 16              -- lado do chip de camada
local CHIP_MAX = 3

local PLACEHOLDER_ICON = {
    head = "user", face = "eye", torso = "shirt", jacket = "shirt", hands = "hand", bag = "backpack",
}

--- Lado de uma caixa em px (cresce com a fonte).
function E.slotSize()
    return T.snap(max(48, T.fontH.body * 2 + 12))
end

--- Largura da area de chips ao lado da caixa.
function E.chipWidth()
    return CHIP + T.space.xs
end

--- Desenha o icone de um item (usa o desenhista do jogo; cai na textura crua).
function E.drawItem(ui, item, x, y, w, h, alpha)
    if not item then return end
    if ISInventoryItem and ISInventoryItem.renderItemIcon then
        local ok = pcall(ISInventoryItem.renderItemIcon, ui, item, x, y, alpha or 1, w, h)
        if ok then return end
    end
    local tex = item.getTexture and item:getTexture()
    if tex then ui:drawTextureScaled(tex, x, y, w, h, alpha or 1, 1, 1, 1) end
end

function E.clearDrag()
    ISMouseDrag.dragging = nil
    ISMouseDrag.draggingFocus = nil
end

local function dragItems()
    if not ISMouseDrag or not ISMouseDrag.dragging then return {} end
    return ISInventoryPane.getActualItems(ISMouseDrag.dragging)
end

-- Construcao -------------------------------------------------------------------------------------

--- opts: kind ("worn"|"hand"|"hotbar"), id (caixa), primary (mao), index (hotbar), side ("L"|"R"),
---       label (texto), panel (painel dono), player, size (lado em px; padrao E.slotSize())
function C:new(x, y, opts)
    local size = opts.size or E.slotSize()
    local chipW = (opts.kind == "worn") and E.chipWidth() or 0
    local o = ISPanel.new(self, x, y, size + chipW, size)
    o.background = false
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.kind = opts.kind
    o.slotId = opts.id
    o.primary = opts.primary
    o.index = opts.index
    o.side = opts.side or "L"
    o.label = opts.label or ""
    o.panel = opts.panel
    o.player = opts.player
    o.size = size
    o.chipW = chipW
    -- a caixa fica do lado do boneco; os chips, do lado de fora
    o.boxX = (o.side == "L" and o.kind == "worn") and chipW or 0
    o.items = {}
    o.hover = false
    return o
end

function C:setItems(items)
    self.items = items or {}
end

function C:topItem()
    return self.items[#self.items]
end

-- Regras de destino --------------------------------------------------------------------------------

--- Item arrastado que esta caixa aceitaria, ou nil.
function C:acceptable(items)
    local player = self.player
    for _, item in ipairs(items) do
        if self.kind == "worn" then
            if E.isWearable(item) and E.slotForItem(item) == self.slotId and not player:isEquipped(item) then
                return item
            end
        elseif self.kind == "hand" then
            if item ~= self:topItem() then return item end
        elseif self.kind == "hotbar" then
            if item ~= self:topItem() and E.canAttach(player, item, self.index) then return item end
        end
    end
    return nil
end

function C:acceptDrop(item)
    local player = self.player
    if self.kind == "worn" then return E.wear(player, item) end
    if self.kind == "hand" then return E.equipHand(player, item, self.primary) end
    if self.kind == "hotbar" then return E.attach(player, item, self.index) end
    return false
end

--- Tira o item da caixa (clique duplo / chip).
function C:release(item)
    item = item or self:topItem()
    if not item then return false end
    if self.kind == "hotbar" then return E.detach(self.player, item) end
    return E.unwear(self.player, item)
end

-- Desenho ----------------------------------------------------------------------------------------

function C:prerender()
    local sz, bx = self.size, self.boxX
    local dragging = ISMouseDrag and ISMouseDrag.dragging ~= nil
    local over = self:isMouseOver()
    local fill = (over and not dragging) and "hover" or "card"
    D.fill(self, bx, 0, sz, sz, "card", fill)

    local border, bAlpha = "border", 1
    if dragging and over and ISMouseDrag.draggingFocus ~= self then
        border = self:acceptable(dragItems()) and "good" or "bad"
    elseif over then
        border = "label"
    end
    D.outline(self, bx, 0, sz, sz, "card", border, bAlpha)
end

local function conditionBar(self, item, bx, sz)
    local cur, mx
    if item.getCondition and item.getConditionMax then
        local ok1, c = pcall(item.getCondition, item)
        local ok2, m = pcall(item.getConditionMax, item)
        if ok1 and ok2 then cur, mx = c, m end
    end
    if not cur or not mx or mx <= 0 or cur >= mx then return end
    local pct = cur / mx
    local color = pct > 0.5 and "good" or (pct > 0.25 and "warn" or "bad")
    local w = sz - 2 * T.space.xs
    D.rect(self, bx + T.space.xs, sz - 5, w, 2, "content")
    D.rect(self, bx + T.space.xs, sz - 5, floor(w * pct), 2, color)
end

function C:render()
    local sz, bx = self.size, self.boxX
    local item = self:topItem()
    local pad = 6

    if item then
        E.drawItem(self, item, bx + pad, pad, sz - 2 * pad, sz - 2 * pad, 1)
        conditionBar(self, item, bx, sz)
        if self.kind == "worn" and #self.items > 1 then
            D.text(self, "+" .. (#self.items - 1), bx + sz - T.space.xs, T.space.xs - 2, "label", "meta", "right")
        end
        if self.kind == "hand" and self.both then
            D.text(self, "2x", bx + sz - T.space.xs, T.space.xs - 2, "label", "meta", "right")
        end
    else
        local icon = PLACEHOLDER_ICON[self.slotId]
        if self.kind == "hand" then icon = "hand" elseif self.kind == "hotbar" then icon = nil end
        if icon then
            local isz = sz > 40 and 24 or 16
            RZUI.Icons.draw(self, icon, bx + floor((sz - isz) / 2), floor((sz - isz) / 2) - 4, isz, "dim", 0.45)
        end
        -- rotulo so se couber inteiro (nunca cortado com "..."); o nome completo aparece ao passar o mouse
        local text = self.kind == "hotbar" and tostring(self.index) or self.label
        if D.textW(text, "meta") <= sz - 2 * T.space.xs then
            D.text(self, text, bx + floor(sz / 2), sz - T.fontH.meta - 3, "dim", "meta", "center", 0.8)
        end
    end

    -- chips das camadas de baixo (so caixa de roupa)
    if self.kind == "worn" and #self.items > 1 then
        local cx = (self.side == "L") and 0 or (sz + T.space.xs)
        local n = #self.items - 1
        for i = 1, math.min(n, CHIP_MAX) do
            local it = self.items[n - i + 1]
            local cy = (i - 1) * (CHIP + 2)
            D.fill(self, cx, cy, CHIP, CHIP, "chip", "card")
            E.drawItem(self, it, cx, cy, CHIP, CHIP, 1)
            D.outline(self, cx, cy, CHIP, CHIP, "chip", "border")
        end
        if n > CHIP_MAX then
            D.text(self, "+" .. (n - CHIP_MAX), cx + floor(CHIP / 2), CHIP_MAX * (CHIP + 2), "label", "meta", "center")
        end
    end
end

-- Mouse ------------------------------------------------------------------------------------------

function C:inChips(x)
    if self.kind ~= "worn" or #self.items < 2 then return false end
    if self.side == "L" then return x < self.chipW end
    return x >= self.size + T.space.xs
end

function C:onMouseDown(x, y)
    self.pressX, self.pressY = x, y
    self.pressed = true
    self.dragSource = false
    return true
end

local function startDragIfMoved(self, x, y)
    if not self.pressed or self.dragSource then return end
    local item = self:topItem()
    if not item then return end
    if math.abs(x - self.pressX) < DRAG_PX and math.abs(y - self.pressY) < DRAG_PX then return end
    self.dragSource = true
    self.dragItem = item
    ISMouseDrag.dragging = { item }
    ISMouseDrag.draggingFocus = self
    if self.panel then self.panel.dragFrom = self end
end

function C:onMouseMove(dx, dy)
    startDragIfMoved(self, self:getMouseX(), self:getMouseY())
    return true
end

function C:onMouseMoveOutside(dx, dy)
    startDragIfMoved(self, self:getMouseX(), self:getMouseY())
end

function C:endDrag()
    self.pressed = false
    self.dragSource = false
    self.dragItem = nil
    if self.panel and self.panel.dragFrom == self then self.panel.dragFrom = nil end
end

function C:onMouseUp(x, y)
    -- Alguem (painel de itens ou outra caixa) tratou o soltar e nos avisa com (0, 0).
    if self.dragSource then
        self:endDrag()
        return true
    end

    -- Soltar de outro lugar em cima desta caixa.
    if ISMouseDrag and ISMouseDrag.dragging ~= nil and ISMouseDrag.draggingFocus ~= nil
            and ISMouseDrag.draggingFocus ~= self then
        local item = self:acceptable(dragItems())
        if item then self:acceptDrop(item) end
        local src = ISMouseDrag.draggingFocus
        if src and src.endDrag then
            src:endDrag()
            E.clearDrag()
        end
        return true
    end

    -- Clique simples: chips abrem a lista de camadas.
    if self.pressed and self:inChips(x) and self.panel then
        self.panel:openLayers(self)
    end
    self.pressed = false
    return true
end

function C:onMouseUpOutside(x, y)
    -- O painel (update) resolve soltar no chao / cancelar quando e arrasto; aqui so limpa clique.
    if not self.dragSource then self.pressed = false end
end

function C:onMouseDoubleClick(x, y)
    if self.kind == "worn" and self:inChips(x) then return true end
    self:release()
    return true
end

--- Menu de clique direito do item (o mesmo do inventario).
function C:onRightMouseUp(x, y)
    local item = self:topItem()
    local pn = self.player:getPlayerNum()
    if item then
        ISInventoryPaneContextMenu.createMenu(pn, true, { item }, getMouseX(), getMouseY())
    elseif self.kind == "hotbar" then
        local hb = E.hotbar(self.player)
        if hb then hb:doMenu(self.index) end
    end
    return true
end

return C
