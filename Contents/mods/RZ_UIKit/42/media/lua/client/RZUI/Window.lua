--[[ RZUI/Window.lua -------------------------------------------------------------------------

    Moldura padrao de janela do servidor: corpo escuro translucido de cantos arredondados, barra
    de titulo de topo arredondado, linha de destaque vermelha no pe da barra, contorno de 1 px.

    Deriva de ISCollapsableWindow para manter tudo que o jogo ja faz com janela (mover, salvar
    posicao no layout, botoes fechar/recolher, joypad). So o DESENHO e nosso: drawFrame e
    background ficam desligados e prerender/render pintam a moldura do kit.

    Uso:
        MinhaJanela = RZUI.Window:derive("MinhaJanela")
        function MinhaJanela:new(x, y) return RZUI.Window.new(self, x, y, 480, 320, "Titulo") end
        -- area util: local cx, cy, cw, ch = self:contentRect()
        -- icone antes do titulo (opcional): o.titleIcon = "trophy"

    TRANSPARENCIA: corpo e barra de titulo seguem o slider da regiao `self.opacityRegion` (padrao
    "kit" = "Janelas do Refugio Z" na aba Mods; o painel de equipamento usa "inventory").
]]

require "ISUI/ISCollapsableWindow"
require "RZUI/Tokens"
require "RZUI/Draw"
require "RZUI/Opacity"
require "RZUI/Icons"

RZUI.Window = ISCollapsableWindow:derive("RZUI_Window")
local W = RZUI.Window
local T = RZUI.T
local D = RZUI.Draw

local floor = math.floor

function W:titleBarHeight()
    return T.snap(T.fontH.title + T.space.md)
end

function W:new(x, y, width, height, title)
    local o = ISCollapsableWindow.new(self, x, y, width, height)
    o.title = title
    o.titleBarFont = T.font.title   -- o vanilla deixa nil; minTitleBarWidth() mede o titulo com ela
    o.resizable = false
    o.drawFrame = false     -- a moldura vanilla fica desligada; desenhamos a nossa
    o.background = false
    o.opacityRegion = "kit"   -- RZUI/Opacity.lua
    return o
end

function W:createChildren()
    ISCollapsableWindow.createChildren(self)

    -- Botoes da barra: quadrados, a direita (fechar mais a direita), centrados na barra.
    local th = self:titleBarHeight()
    local size = th - T.accentLine - 2 * T.space.xs
    local y = T.space.xs
    local x = self.width - size - T.space.xs

    local function place(btn, bx)
        if not btn then return end
        btn:setWidth(size)
        btn:setHeight(size)
        btn:setX(bx)
        btn:setY(y)
        btn.anchorLeft = false
        btn.anchorRight = true
    end

    place(self.closeButton, x)
    x = x - size - T.space.xs
    place(self.collapseButton, x)
    place(self.pinButton, x)
    x = x - size - T.space.xs
    place(self.infoButton, x)
end

--- Retangulo util (x, y, w, h) dentro do corpo, com o padding padrao de janela.
function W:contentRect()
    local th = self:titleBarHeight()
    local p = T.padWindow
    return p, th + p, self.width - 2 * p, self.height - th - 2 * p
end

function W:prerender()
    local th = self:titleBarHeight()
    local w = self:getWidth()
    local collapsed = self.isCollapsed
    local h = collapsed and th or self:getHeight()
    local f = RZUI.Opacity.mul(self.opacityRegion or "kit")

    if not collapsed then
        D.fill(self, 0, th, w, h - th, "bot8", "window", f)
    end
    D.fill(self, 0, 0, w, th, collapsed and "window" or "top8", "title", f)
    D.accentLine(self, 0, th - T.accentLine, w)

    if self.title then
        local ty = floor((th - T.accentLine - T.fontH.title) / 2)
        local tx = T.pad
        -- `self.titleIcon` (nome de RZUI.Icons): icone antes do titulo, na cor do texto.
        if self.titleIcon and RZUI.Icons then
            local isz = T.fontH.title > 20 and 24 or 16
            RZUI.Icons.draw(self, self.titleIcon, tx, floor((th - T.accentLine - isz) / 2), isz, "text")
            tx = tx + isz + T.space.sm
        end
        D.text(self, self.title, tx, ty, "text", "title")
    end

    if self.clearStentil then
        self:setStencilRect(0, 0, w, h)
    end
end

function W:render()
    local th = self:titleBarHeight()
    local h = self.isCollapsed and th or self:getHeight()

    if self.clearStentil then
        self:clearStencilRect()
    end

    D.outline(self, 0, 0, self:getWidth(), h, "window", "border")

    if self.drawJoypadFocus then
        D.outline(self, 0, 0, self:getWidth(), self:getHeight(), "window", "accentHot")
    end
end

return W
