--[[ RZUI/List.lua -------------------------------------------------------------------------

    Lista virtual de linhas de altura fixa: so as linhas VISIVEIS sao desenhadas (centenas de
    itens custam o mesmo que dez). Selecao com barra vermelha de 3 px + elevacao neutra, hover,
    barra de rolagem fina, roda do mouse, clique duplo.

        local list = RZUI.List:new(x, y, w, h)
        list:setItems({ { label = "Fulano", icon = "user", right = "1200" }, ... })
        list:setOnSelect(self, function(self, item, index) ... end)
        list:setOnDoubleClick(self, function(self, item, index) ... end)
        self:addChild(list)

    Linha padrao: item.icon (nome de icone), item.label (ou tostring), item.right (texto a direita,
    cor `dim`). Linha propria:
        list:setRowRenderer(function(list, item, index, x, y, w, h, selected, hover)
            -- desenhe em `list` (ex.: RZUI.Draw.text(list, ...)); (x, y) e o canto da linha
        end)
    A cor da linha selecionada/hover o kit desenha ANTES de chamar o renderer.

    Lista vazia: list:setEmptyText("Nada aqui") e, opcional, list:setEmptyArt("emblems/carta")
    (ilustracao de RZUI.Art acima do texto; some sozinha se a lista for baixa demais ou o PNG faltar).

    Nao ha navegacao por joypad/teclado nesta versao.
]]

require "ISUI/ISPanel"
require "RZUI/Draw"
require "RZUI/Icons"

RZUI.List = ISPanel:derive("RZUI_List")
local L = RZUI.List
local T = RZUI.T
local D = RZUI.Draw

local floor, ceil, min, max = math.floor, math.ceil, math.min, math.max

local BAR_W = 4
local BAR_MARGIN = 2
local BAR_HIT = BAR_W + 2 * BAR_MARGIN + 4   -- zona clicavel da barra
local THUMB_MIN = 24

function L:new(x, y, width, height)
    local o = ISPanel.new(self, x, y, width, height)
    o.background = false
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.items = {}
    o.count = 0
    o.rowH = T.snap(T.fontH.body + T.rowPad)
    o.scroll = 0
    o.selected = nil
    o.hoverIdx = nil
    o.drag = nil
    o.visibleCount = 0           -- linhas desenhadas no ultimo quadro (diagnostico)
    o.emptyText = nil
    o.emptyArt = nil
    o.selectable = true          -- false: lista so de leitura (ranking): sem selecao nem hover
    o.bgColor = nil
    o.rowRenderer = L.defaultRow
    return o
end

-- API --------------------------------------------------------------------------------------------

function L:setItems(items, keepScroll)
    self.items = items or {}
    self.count = #self.items
    if self.selected and self.selected > self.count then self.selected = nil end
    if not keepScroll then self.scroll = 0 end
    self:setScroll(self.scroll)
end

function L:getSelected()
    if self.selected then return self.items[self.selected], self.selected end
    return nil, nil
end

function L:setSelected(index, silent)
    if index and (index < 1 or index > self.count) then index = nil end
    self.selected = index
    if index and not silent and self.onSelectFn then
        self.onSelectFn(self.onSelectTarget, self.items[index], index)
    end
end

function L:setOnSelect(target, fn) self.onSelectTarget, self.onSelectFn = target, fn end
function L:setOnDoubleClick(target, fn) self.onDoubleTarget, self.onDoubleFn = target, fn end
function L:setRowRenderer(fn) self.rowRenderer = fn or L.defaultRow end
function L:setEmptyText(text) self.emptyText = text end
function L:setEmptyArt(name) self.emptyArt = name end
function L:setBackground(colorName) self.bgColor = colorName end
--- false = lista so de leitura: clique nao seleciona e nao ha destaque de hover (a barra de rolagem continua).
function L:setSelectable(on)
    self.selectable = on and true or false
    if not self.selectable then self.selected, self.hoverIdx = nil, nil end
end

function L:maxScroll()
    return max(0, self.count * self.rowH - self.height)
end

function L:setScroll(px)
    self.scroll = min(max(0, px), self:maxScroll())
end

function L:scrollToIndex(index)
    local top = (index - 1) * self.rowH
    if top < self.scroll then
        self:setScroll(top)
    elseif top + self.rowH > self.scroll + self.height then
        self:setScroll(top + self.rowH - self.height)
    end
end

-- Linha padrao -----------------------------------------------------------------------------------

function L.defaultRow(list, item, index, x, y, w, h, selected, hover)
    local pad = T.space.sm
    local tx = x + T.accentBar + pad
    local isz = 16
    if type(item) == "table" and item.icon then
        RZUI.Icons.draw(list, item.icon, tx, y + floor((h - isz) / 2), isz, selected and "text" or "label")
        tx = tx + isz + T.space.xs
    end
    local label = type(item) == "table" and (item.label or "") or tostring(item)
    local right = type(item) == "table" and item.right or nil
    local rw = right and D.textW(right, "meta") or 0
    local maxText = (x + w) - tx - pad - (rw > 0 and (rw + pad) or 0) - BAR_HIT
    D.text(list, D.truncate(label, maxText, "body"), tx, y + floor((h - T.fontH.body) / 2),
        selected and "text" or "label", "body")
    if right then
        D.text(list, right, x + w - BAR_HIT - pad, y + floor((h - T.fontH.meta) / 2), "dim", "meta", "right")
    end
end

-- Entrada ----------------------------------------------------------------------------------------

local function rowAt(self, my)
    local i = floor((my + self.scroll) / self.rowH) + 1
    if i < 1 or i > self.count then return nil end
    return i
end

local function thumbGeometry(self)
    local maxS = self:maxScroll()
    if maxS <= 0 then return nil end
    local trackH = self.height
    local thumbH = max(THUMB_MIN, floor(trackH * self.height / (self.count * self.rowH)))
    local y = floor((trackH - thumbH) * (self.scroll / maxS))
    return y, thumbH
end

local function dragTo(self, my)
    local d = self.drag
    local _, thumbH = thumbGeometry(self)
    if not d or not thumbH then return end
    local travel = self.height - thumbH
    if travel <= 0 then return end
    local frac = (my - d.startMouse) / travel
    self:setScroll(d.startScroll + frac * self:maxScroll())
end

function L:onMouseWheel(del)
    self:setScroll(self.scroll + del * self.rowH * 2)
    return true
end

function L:onMouseMove(dx, dy)
    if self.drag then
        dragTo(self, self:getMouseY())
    else
        self.hoverIdx = rowAt(self, self:getMouseY())
    end
end

function L:onMouseMoveOutside(dx, dy)
    if self.drag then
        dragTo(self, self:getMouseY())
    else
        self.hoverIdx = nil
    end
end

function L:onMouseDown(x, y)
    if self:maxScroll() > 0 and x >= self.width - BAR_HIT then
        local ty, th = thumbGeometry(self)
        if y >= ty and y < ty + th then
            self.drag = { startMouse = y, startScroll = self.scroll }
        else
            -- clique na trilha: pagina para o lado do clique
            self:setScroll(self.scroll + (y < ty and -self.height or self.height))
        end
        return true
    end
    local i = rowAt(self, y)
    if i and self.selectable then self:setSelected(i) end
    return true
end

function L:onMouseDoubleClick(x, y)
    local i = rowAt(self, y)
    if i and self.selectable and self.onDoubleFn then
        self.selected = i
        self.onDoubleFn(self.onDoubleTarget, self.items[i], i)
    end
    return true
end

function L:onMouseUp(x, y) self.drag = nil end
function L:onMouseUpOutside(x, y) self.drag = nil end

-- Desenho ----------------------------------------------------------------------------------------

function L:render()
    local w, h = self.width, self.height
    local rowH = self.rowH

    if self.bgColor then
        D.fill(self, 0, 0, w, h, "card", self.bgColor)
    end

    self:setStencilRect(0, 0, w, h)

    if self.count == 0 then
        local textY = floor((h - T.fontH.body) / 2)
        if self.emptyArt and RZUI.Art then
            -- ilustracao + texto centrados juntos; so quando cabem (lista baixa = so o texto)
            local size = min(72, floor(h * 0.45))
            if size >= 40 then
                local top = floor((h - size - T.space.sm - T.fontH.body) / 2)
                if RZUI.Art.draw(self, self.emptyArt, floor((w - size) / 2), top, size) then
                    textY = top + size + T.space.sm
                end
            end
        end
        if self.emptyText then
            D.text(self, self.emptyText, floor(w / 2), textY, "dim", "body", "center")
        end
        self.visibleCount = 0
        self:clearStencilRect()
        return
    end

    local first = floor(self.scroll / rowH) + 1
    local last = min(self.count, ceil((self.scroll + h) / rowH))
    local hover = (self.selectable and not self.drag and self:isMouseOver()) and self.hoverIdx or nil
    local contentW = w - BAR_HIT

    for i = first, last do
        local y = (i - 1) * rowH - self.scroll
        local selected = (i == self.selected)
        local hovered = (i == hover)
        if selected then
            D.fill(self, 0, y + 1, contentW, rowH - 2, "chip", "hover")
            D.rect(self, 0, y + 1, T.accentBar, rowH - 2, "accent")
        elseif hovered then
            D.fill(self, 0, y + 1, contentW, rowH - 2, "chip", "hover", 0.5)
        end
        self.rowRenderer(self, self.items[i], i, 0, y, contentW, rowH, selected, hovered)
    end
    self.visibleCount = last - first + 1

    local ty, th = thumbGeometry(self)
    if ty then
        local bx = w - BAR_W - BAR_MARGIN
        D.fill(self, bx, ty, BAR_W, th, "chip", (self.drag or self:isMouseOver()) and "label" or "border")
    end

    self:clearStencilRect()
end

return L
