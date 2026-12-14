--[[ RZUI/Skin/ContextMenu.lua --------------------------------------------------------------

    Skin do menu de clique direito (ISContextMenu:render). Opcao: skin_menu.
    O menu e REUSADO (um por jogador) e vale para todos os menus do jogo e de outros mods; por isso
    so trocamos cor/forma de chamadas reconhecidas e nao mexemos em texto, tamanho nem comportamento.

      corpo (backgroundColor)        -> `window` com cantos arredondados (raio 6)
      faixa dos icones (0.25 cinza)  -> `title` translucido
      linha sob o mouse (0.8 cinza)  -> `hover` + barra vermelha de 3 px
      linha desabilitada sob mouse   -> `hover` leve
      borda da linha (0.15 azulada)  -> removida (o `hover` ja delimita)
      separador (borderColor, 1 px)  -> `border`
      contorno (estatico)            -> `border`, arredondado
      setas de rolagem (0.8 escuro)  -> `title`

    Pendente (precisa de icones novos): icones nos verbos vanilla (Comer, Equipar, Soltar...).
]]

require "ISUI/ISContextMenu"
require "RZUI/Skin"
require "RZUI/Draw"
require "RZUI/Opacity"

local S = RZUI.Skin
local T = RZUI.T
local D = RZUI.Draw
local P = RZUI.Opacity
local isRGBA, sameColor = S.isRGBA, S.sameColor

S.define("menu", "UI_RZUI_Opt_skin_menu", "UI_RZUI_Opt_skin_menu_tip")

S.wrap("menu", ISContextMenu, "render", function(orig, self, ...)
    local baseRect, baseBorder, baseStatic = self.drawRect, self.drawRectBorder, self.drawRectBorderStatic
    local f = P.mul("menu")

    return S.with("menu", self, {
        drawRect = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and w == s.width and sameColor(s.backgroundColor, a, r, g, b) then
                D.fill(s, x, y, w, h, "card", "window", f)               -- corpo
                return
            end
            if x == 0 and isRGBA(a, r, g, b, 0.25, 0.1, 0.1, 0.1) then
                D.rect(s, x, y, w, h, "title", 0.6 * f)                  -- faixa dos icones
                return
            end
            if x == 0 and w == s.width and isRGBA(a, r, g, b, 0.8, 0.5, 0.5, 0.5) then
                D.rect(s, x, y, w, h, "hover")                           -- linha sob o mouse
                D.rect(s, x, y, T.accentBar, h, "accent")
                return
            end
            if x == 0 and w == s.width and isRGBA(a, r, g, b, 0.1, 0.05, 0.05, 0.05) then
                D.rect(s, x, y, w, h, "hover", 0.35)                     -- desabilitada sob o mouse
                return
            end
            if x == 0 and w == s.width and h == 1 and sameColor(s.borderColor, a, r, g, b) then
                D.rect(s, x, y, w, h, "border")                          -- separador
                return
            end
            if x == 0 and w == s.width and isRGBA(a, r, g, b, 0.8, 0.1, 0.1, 0.1) then
                D.rect(s, x, y, w, h, "title", f)                        -- indicador de rolagem
                return
            end
            return baseRect(s, x, y, w, h, a, r, g, b)
        end,
        drawRectBorder = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and w == s.width and isRGBA(a, r, g, b, 0.15, 0.9, 0.9, 1.0) then
                return                                                   -- borda de linha: removida
            end
            return baseBorder(s, x, y, w, h, a, r, g, b)
        end,
        drawRectBorderStatic = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and w == s.width and sameColor(s.borderColor, a, r, g, b) then
                D.outline(D.static(s), x, y, w, h, "card", "border")     -- contorno
                return
            end
            return baseStatic(s, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end)
