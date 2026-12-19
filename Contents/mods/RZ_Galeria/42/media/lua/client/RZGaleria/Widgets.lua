--[[ RZ_Galeria - widgets da janela de pintura -----------------------------------------------------------

    RZGaleriaCanvas   a tela em pixels (desenha e recebe o mouse; o estado fica no RZGaleria.Editor)
    RZGaleriaPalette  as amostras de cor clicaveis

    Desempenho: celulas vizinhas da mesma cor numa linha viram UM retangulo (run merging). Tela 32x32
    vazia = 32 retangulos; pior caso (xadrez) = 1024. A grade sao mais 62 linhas de 1 px.
]]

require "ISUI/ISPanel"
require "RZUI/Tokens"
require "RZUI/Draw"
require "RZGaleria/Art"
require "RZGaleria/Editor"

local T = RZUI.T
local D = RZUI.Draw
local A = RZGaleria.Art

local floor = math.floor

RZGaleria.UI = RZGaleria.UI or {}

--- Cores da paleta no formato do kit ({ r, g, b, a } de 0 a 1), em cache por paleta.
local paletteCache = {}
function RZGaleria.UI.colors(palId)
    local cached = paletteCache[palId]
    if cached then return cached end
    local pal = A.palette(palId)
    local out = {}
    for i, c in ipairs(pal.colors) do
        local col = {}
        col.r, col.g, col.b, col.a = c[1] / 255, c[2] / 255, c[3] / 255, 1
        out[i] = col
    end
    paletteCache[palId] = out
    return out
end

local function mouseHeld(button)
    if type(isMouseButtonDown) ~= "function" then return true end
    local ok, held = pcall(isMouseButtonDown, button)
    return not ok or held
end

-- Tela ------------------------------------------------------------------------------------------------

RZGaleriaCanvas = ISPanel:derive("RZGaleriaCanvas")

--- editor = RZGaleria.Editor; cell = lado de cada pixel na tela, em px.
function RZGaleriaCanvas:new(x, y, editor, cell)
    local w = editor.w * cell + 2      -- +2 = contorno de 1 px
    local h = editor.h * cell + 2
    local o = ISPanel.new(self, x, y, w, h)
    o.editor = editor
    o.cell = cell
    o.showGrid = true
    o.readOnly = false     -- true = so mostra (janela "Ver pintura")
    o.background = false
    o.held = nil           -- 0 = esquerdo, 1 = direito, durante um traco
    o.onChange = nil       -- function(target) chamada quando a tela muda
    o.onChangeTarget = nil
    return o
end

function RZGaleriaCanvas:setOnChange(target, fn)
    self.onChangeTarget, self.onChange = target, fn
end

function RZGaleriaCanvas:changed()
    if self.onChange then self.onChange(self.onChangeTarget, self) end
end

--- Celula (x, y) de um ponto local do painel; fora da tela devolve nil.
function RZGaleriaCanvas:cellAt(mx, my)
    local cx = floor((mx - 1) / self.cell) + 1
    local cy = floor((my - 1) / self.cell) + 1
    if cx < 1 or cy < 1 or cx > self.editor.w or cy > self.editor.h then return nil end
    return cx, cy
end

function RZGaleriaCanvas:prerender()
    local ed, c = self.editor, self.cell
    local w, h = self.width, self.height
    local colors = RZGaleria.UI.colors(ed.pal)

    -- contorno reto (os pixels sao quadrados; canto arredondado cortaria o desenho)
    D.rect(self, 0, 0, w, 1, "border")
    D.rect(self, 0, h - 1, w, 1, "border")
    D.rect(self, 0, 1, 1, h - 2, "border")
    D.rect(self, w - 1, 1, 1, h - 2, "border")

    -- pixels, juntando trechos da mesma cor em cada linha
    local px, W = ed.px, ed.w
    for y = 1, ed.h do
        local row = (y - 1) * W
        local x = 1
        while x <= W do
            local col = px[row + x]
            local x2 = x + 1
            while x2 <= W and px[row + x2] == col do x2 = x2 + 1 end
            D.rect(self, 1 + (x - 1) * c, 1 + (y - 1) * c, (x2 - x) * c, c, colors[col] or colors[1])
            x = x2
        end
    end

    if self.showGrid then
        local gh, gw = ed.h * c, ed.w * c
        for k = 1, ed.w - 1 do D.rect(self, 1 + k * c, 1, 1, gh, "dim", 0.35) end
        for k = 1, ed.h - 1 do D.rect(self, 1, 1 + k * c, gw, 1, "dim", 0.35) end
    end

    -- previa da ferramenta na celula sob o mouse
    if not self.readOnly and self:isMouseOver() then
        local hx, hy = self:cellAt(self:getMouseX(), self:getMouseY())
        if hx then
            local x0, y0 = 1 + (hx - 1) * c, 1 + (hy - 1) * c
            if ed.tool == "brush" then
                D.rect(self, x0, y0, c, c, colors[ed.color], 0.7)
            elseif ed.tool == "eraser" then
                D.rect(self, x0, y0, c, c, colors[A.CANVAS], 0.85)
            end
            D.rect(self, x0, y0, c, 1, "window")
            D.rect(self, x0, y0 + c - 1, c, 1, "window")
            D.rect(self, x0, y0 + 1, 1, c - 2, "window")
            D.rect(self, x0 + c - 1, y0 + 1, 1, c - 2, "window")
        end
    end
end

function RZGaleriaCanvas:update()
    ISPanel.update(self)
    -- soltou o botao fora da janela sem o jogo avisar: fecha o traco
    if self.held ~= nil and not mouseHeld(self.held) then self:finish() end
end

function RZGaleriaCanvas:start(x, y, button, toolOverride)
    if self.readOnly then return end
    local cx, cy = self:cellAt(x, y)
    if not cx then return end
    if self.held ~= nil then self:finish() end
    local before = self.editor.color
    local changed = self.editor:beginStroke(cx, cy, toolOverride)
    if self.editor:isStroking() then self.held = button end
    if changed or self.editor.color ~= before then self:changed() end
end

function RZGaleriaCanvas:drag()
    if self.held == nil then return end
    local mx, my = self:getMouseX(), self:getMouseY()
    local cx = floor((mx - 1) / self.cell) + 1
    local cy = floor((my - 1) / self.cell) + 1
    if self.editor:dragTo(cx, cy) then self:changed() end
end

function RZGaleriaCanvas:finish()
    if self.held == nil then return end
    self.held = nil
    self.editor:endStroke()
    self:changed()
end

function RZGaleriaCanvas:onMouseDown(x, y)
    self:start(x, y, 0, nil)
    return true
end

function RZGaleriaCanvas:onRightMouseDown(x, y)
    self:start(x, y, 1, "eraser")          -- botao direito apaga, com qualquer ferramenta
    return true
end

function RZGaleriaCanvas:onMouseMove(dx, dy) self:drag() end
function RZGaleriaCanvas:onMouseMoveOutside(dx, dy) self:drag() end
function RZGaleriaCanvas:onMouseUp(x, y) self:finish(); return true end
function RZGaleriaCanvas:onMouseUpOutside(x, y) self:finish() end
function RZGaleriaCanvas:onRightMouseUp(x, y) self:finish(); return true end
function RZGaleriaCanvas:onRightMouseUpOutside(x, y) self:finish() end

-- Paleta ----------------------------------------------------------------------------------------------

RZGaleriaPalette = ISPanel:derive("RZGaleriaPalette")

RZGaleriaPalette.COLS = 4
RZGaleriaPalette.SWATCH = 28

function RZGaleriaPalette.size(ncolors)
    local cols, s, gap = RZGaleriaPalette.COLS, RZGaleriaPalette.SWATCH, T.space.xs
    local rows = math.ceil(ncolors / cols)
    return cols * s + (cols - 1) * gap, rows * s + (rows - 1) * gap
end

function RZGaleriaPalette:new(x, y, editor)
    local w, h = RZGaleriaPalette.size(editor.ncolors)
    local pad = 2                                     -- espaco para o contorno da cor escolhida
    local o = ISPanel.new(self, x - pad, y - pad, w + 2 * pad, h + 2 * pad)
    o.editor = editor
    o.pad = pad
    o.background = false
    o.onPick = nil
    o.onPickTarget = nil
    return o
end

function RZGaleriaPalette:setOnPick(target, fn)
    self.onPickTarget, self.onPick = target, fn
end

function RZGaleriaPalette:swatchRect(i)
    local cols, s, gap = RZGaleriaPalette.COLS, RZGaleriaPalette.SWATCH, T.space.xs
    local col = (i - 1) % cols
    local row = floor((i - 1) / cols)
    return self.pad + col * (s + gap), self.pad + row * (s + gap), s, s
end

function RZGaleriaPalette:indexAt(mx, my)
    for i = 1, self.editor.ncolors do
        local x, y, w, h = self:swatchRect(i)
        if mx >= x and my >= y and mx < x + w and my < y + h then return i end
    end
    return nil
end

function RZGaleriaPalette:prerender()
    local ed = self.editor
    local colors = RZGaleria.UI.colors(ed.pal)
    local hover = self:isMouseOver() and self:indexAt(self:getMouseX(), self:getMouseY()) or nil
    for i = 1, ed.ncolors do
        local x, y, w, h = self:swatchRect(i)
        D.fill(self, x, y, w, h, "chip", colors[i])
        D.outline(self, x, y, w, h, "chip", "border")
        if i == ed.color then
            -- cor escolhida: borda de foco vermelha de 2 px (detalhe permitido)
            D.outline(self, x - 1, y - 1, w + 2, h + 2, "chip", "accent")
            D.outline(self, x - 2, y - 2, w + 4, h + 4, "chip", "accent")
        elseif i == hover then
            D.outline(self, x - 1, y - 1, w + 2, h + 2, "chip", "text")
        end
    end
end

function RZGaleriaPalette:onMouseDown(x, y)
    local i = self:indexAt(x, y)
    if i then
        self.editor:setColor(i)
        if self.editor.tool == "eraser" or self.editor.tool == "picker" then self.editor:setTool("brush") end
        if self.onPick then self.onPick(self.onPickTarget, i) end
    end
    return true
end
