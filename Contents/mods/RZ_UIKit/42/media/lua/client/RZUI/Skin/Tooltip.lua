--[[ RZUI/Skin/Tooltip.lua ------------------------------------------------------------------

    Skin das caixas de tooltip: o tooltip de ITEM (ISToolTipInv) e o tooltip SIMPLES (ISToolTip:
    sobre botoes, opcoes de menu, barras de skill). Opcao: skin_tooltip.

    So a CAIXA e nossa: o conteudo do tooltip de item e desenhado em Java (item:DoTooltip) e o do
    simples e um painel de texto rico, entao linhas, cores e layout internos ficam como estao.
    Cada classe pinta a caixa com um drawRect e um drawRectBorder sobre o elemento inteiro; trocamos
    essas duas chamadas por fill + outline arredondados (raio 4, para nao cortar o texto da quina).

    Outros mods tambem fazem wrap de ISToolTipInv.render (HFO, Lifestyle...). Nosso wrap chama o
    render que existia ANTES (a cadeia continua) e so sobrepoe o desenho durante a chamada.
]]

require "ISUI/ISToolTipInv"
require "ISUI/ISToolTip"
require "RZUI/Skin"
require "RZUI/Draw"
require "RZUI/Opacity"

local S = RZUI.Skin
local D = RZUI.Draw
local P = RZUI.Opacity
local isRGBA, sameColor = S.isRGBA, S.sameColor

S.define("tooltip", "UI_RZUI_Opt_skin_tooltip", "UI_RZUI_Opt_skin_tooltip_tip")

S.wrap("tooltip", ISToolTipInv, "render", function(orig, self, ...)
    local baseRect, baseBorder = self.drawRect, self.drawRectBorder
    local f = P.mul("tooltip")
    return S.with("tooltip", self, {
        drawRect = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == 0 and w == s.width and h == s.height and sameColor(s.backgroundColor, a, r, g, b) then
                D.fill(s, x, y, w, h, "chip", "window", f)
                return
            end
            return baseRect(s, x, y, w, h, a, r, g, b)
        end,
        drawRectBorder = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == 0 and w == s.width and h == s.height and sameColor(s.borderColor, a, r, g, b) then
                D.outline(s, x, y, w, h, "chip", "border")
                return
            end
            return baseBorder(s, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end)

S.wrap("tooltip", ISToolTip, "render", function(orig, self, ...)
    local baseRect, baseBorder = self.drawRect, self.drawRectBorder
    local f = P.mul("tooltip")
    return S.with("tooltip", self, {
        drawRect = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == 0 and w == s.width and h == s.height and isRGBA(a, r, g, b, 0.7, 0.05, 0.05, 0.05) then
                D.fill(s, x, y, w, h, "chip", "window", f)
                return
            end
            return baseRect(s, x, y, w, h, a, r, g, b)
        end,
        drawRectBorder = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == 0 and w == s.width and h == s.height and isRGBA(a, r, g, b, 0.5, 0.9, 0.9, 1.0) then
                D.outline(s, x, y, w, h, "chip", "border")
                return
            end
            return baseBorder(s, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end)
