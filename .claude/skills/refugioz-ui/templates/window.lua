--[[ MeuMod/UI/MeuMod_Window.lua ------------------------------------------------------------------

    Modelo de janela do Refugio Z. Copie, renomeie MeuMod/MinhaJanela e troque o conteudo.
    Regras: so tokens (RZUI.T), so primitivas do kit (RZUI.Draw), textos por getText().

    mod.info do mod consumidor:  require=RZ_UIKit
]]

require "RZUI/Window"

MinhaJanela = RZUI.Window:derive("MinhaJanela")

local T = RZUI.T
local D = RZUI.Draw

local WIN_W, WIN_H = 480, 320

function MinhaJanela:new(x, y)
    local o = RZUI.Window.new(self, x, y, WIN_W, WIN_H, getText("IGUI_MeuMod_Titulo"))
    return o
end

function MinhaJanela:createChildren()
    RZUI.Window.createChildren(self)   -- botoes fechar/recolher do kit
    -- widgets filhos (ISButton etc.) entram aqui, posicionados a partir de self:contentRect()
end

function MinhaJanela:prerender()
    RZUI.Window.prerender(self)        -- moldura, titulo, linha vermelha
    if self.isCollapsed then return end

    local cx, cy, cw, ch = self:contentRect()

    -- cartao de conteudo
    D.fill(self, cx, cy, cw, ch, "card", "card")
    D.outline(self, cx, cy, cw, ch, "card", "border")

    local x, y = cx + T.pad, cy + T.pad
    D.text(self, getText("IGUI_MeuMod_Secao"), x, y, "text", "section")
    y = y + T.fontH.section + T.space.xs
    D.text(self, getText("IGUI_MeuMod_Corpo"), x, y, "label", "body")
end

function MinhaJanela:render()
    RZUI.Window.render(self)           -- contorno (por cima dos filhos)
end

-- Abrir/alternar ---------------------------------------------------------------------------------

function MinhaJanela.toggle()
    local inst = MinhaJanela.instance
    if inst then
        inst:setVisible(not inst:getIsVisible())
        if inst:getIsVisible() then inst:bringToTop() end
        return inst
    end
    local core = getCore()
    inst = MinhaJanela:new(math.floor((core:getScreenWidth() - WIN_W) / 2),
                           math.floor((core:getScreenHeight() - WIN_H) / 2))
    inst:initialise()
    inst:addToUIManager()
    inst:setVisible(true)
    MinhaJanela.instance = inst
    return inst
end
