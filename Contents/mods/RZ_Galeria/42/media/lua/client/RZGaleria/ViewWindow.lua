--[[ RZ_Galeria - janela "Ver pintura" (so leitura) --------------------------------------------------------

    RZGaleriaViewWindow.open(obra)   obra = { id, w, h, pal, px = "RLE", titulo, autor }
    Uma janela por vez; abrir outra obra troca o conteudo.
]]

require "RZUI/Window"
require "RZGaleria/Art"
require "RZGaleria/Editor"
require "RZGaleria/Widgets"

local T = RZUI.T
local D = RZUI.Draw
local A = RZGaleria.Art

RZGaleriaViewWindow = RZUI.Window:derive("RZGaleriaViewWindow")
local V = RZGaleriaViewWindow

V.CELL = 10

function V:new(x, y, obra, pixels)
    local editor = RZGaleria.Editor.new({ w = obra.w, h = obra.h, pal = obra.pal, px = pixels })
    local canvasW = editor.w * V.CELL + 2
    local canvasH = editor.h * V.CELL + 2
    local title = (obra.titulo and obra.titulo ~= "") and obra.titulo or getText("UI_RZGaleria_SemTitulo")
    local o = RZUI.Window.new(self, x, y, canvasW + 2 * T.padWindow, 100, title)
    o.titleIcon = "brush"
    o.editor = editor
    o.obra = obra
    o.canvasH = canvasH
    o:setHeight(o:titleBarHeight() + 2 * T.padWindow + canvasH + T.space.sm + T.fontH.body)
    return o
end

function V:createChildren()
    RZUI.Window.createChildren(self)
    local cx, cy = self:contentRect()
    self.canvas = RZGaleriaCanvas:new(cx, cy, self.editor, V.CELL)
    self.canvas.readOnly = true
    self.canvas.showGrid = false
    self.canvas:initialise()
    self:addChild(self.canvas)
end

function V:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then return end
    local cx, cy, cw = self:contentRect()
    local by = getText("UI_RZGaleria_Autor", tostring(self.obra.autor or "?"))
    D.text(self, D.truncate(by, cw, "body"), cx, cy + self.canvasH + T.space.sm, "label", "body")
end

function V:render()
    RZUI.Window.render(self)
end

function V:close()
    self:setVisible(false)
    self:removeFromUIManager()
    if V.instance == self then V.instance = nil end
end

function V.open(obra)
    local pal = A.palette(obra.pal)
    local w, h = tonumber(obra.w), tonumber(obra.h)
    if not pal or not w or not h or not A.sizeAllowed(w, h) then return nil end
    local pixels = A.decode(obra.px, w * h, #pal.colors)
    if not pixels then return nil end
    local old = V.instance
    local x, y
    if old then
        x, y = old:getX(), old:getY()
        old:close()
    end
    local core = getCore()
    local win = V:new(0, 0, obra, pixels)
    win:setX(x or math.floor((core:getScreenWidth() - win:getWidth()) / 2))
    win:setY(y or math.floor((core:getScreenHeight() - win:getHeight()) / 2))
    win:initialise()
    win:addToUIManager()
    win:setVisible(true)
    win:bringToTop()
    V.instance = win
    return win
end
