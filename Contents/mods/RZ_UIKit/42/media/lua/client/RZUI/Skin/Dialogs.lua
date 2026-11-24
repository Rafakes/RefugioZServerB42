--[[ RZUI/Skin/Dialogs.lua ------------------------------------------------------------------

    Pop-ups sim/nao/ok (ISModalDialog), caixas de digitar texto (ISTextBox) e botoes da tela de
    morte (ISPostDeathUI). Opcao: skin_dialogs.

    POP-UP: corpo `window` arredondado, contorno `border`, linha vermelha de 2 px no topo (detalhe).
    Os botoes (criados em ISModalDialog:initialise) viram RZUI.SkinButton (RZUI/SkinButton.lua):
    continuam sendo o mesmo ISButton (clique, joypad, internal = "YES"/"NO"/"OK"), so muda o
    desenho. Sim/OK = primario; Nao = neutro.

    CAIXA DE TEXTO (ISTextBox): corpo + faixa de titulo (a textura vanilla vira `title` com linha
    vermelha) + contorno sao reconhecidos em Skin/Panels.lua (skin_panels); aqui so os botoes
    (Ok = primario, Cancelar = neutro).

    TELA DE MORTE: so os 3 botoes (Renascer = primario; Sair e Fechar o jogo = neutros). O texto
    e a faixa preta de cada linha seguem vanilla.

    Os botoes valem ao vivo (skin desligada ou erro => desenho do ISButton vanilla). A troca de
    metatable acontece na criacao da janela; janelas criadas com a skin desligada ficam vanilla
    ate serem recriadas.
]]

require "ISUI/ISModalDialog"
require "ISUI/ISTextBox"
require "ISUI/ISPostDeathUI"
require "ISUI/ISButton"
require "RZUI/Skin"
require "RZUI/Draw"
require "RZUI/Opacity"
require "RZUI/SkinButton"

local S = RZUI.Skin
local T = RZUI.T
local D = RZUI.Draw
local P = RZUI.Opacity
local sameColor = S.sameColor

S.define("dialogs", "UI_RZUI_Opt_skin_dialogs", "UI_RZUI_Opt_skin_dialogs_tip")

local function reskin(btn, kind, icon)
    RZUI.reskinButton(btn, "dialogs", kind, icon)
end

-- Pop-up ---------------------------------------------------------------------------------------

S.wrap("dialogs", ISModalDialog, "initialise", function(orig, self, ...)
    local r1, r2, r3 = orig(self, ...)
    reskin(self.yes, "primary", "check")
    reskin(self.no, "neutral", "close")
    reskin(self.ok, "primary", "check")
    return r1, r2, r3
end)

S.wrap("dialogs", ISModalDialog, "prerender", function(orig, self, ...)
    local baseRect, baseBorder = self.drawRect, self.drawRectBorder
    local f = P.mul("dialogs")
    return S.with("dialogs", self, {
        drawRect = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == 0 and w == s.width and h == s.height and sameColor(s.backgroundColor, a, r, g, b) then
                D.fill(s, x, y, w, h, "card", "window", f)
                D.rect(s, 8, 0, w - 16, T.accentLine, "accent")          -- detalhe de 2 px
                return
            end
            return baseRect(s, x, y, w, h, a, r, g, b)
        end,
        drawRectBorder = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == 0 and w == s.width and h == s.height and sameColor(s.borderColor, a, r, g, b) then
                D.outline(s, x, y, w, h, "card", "border")
                return
            end
            return baseBorder(s, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end)

-- Caixa de digitar texto -----------------------------------------------------------------------

S.wrap("dialogs", ISTextBox, "initialise", function(orig, self, ...)
    local r1, r2, r3 = orig(self, ...)
    reskin(self.yes, "primary", "check")
    reskin(self.no, "neutral", "close")
    return r1, r2, r3
end)

-- Tela de morte --------------------------------------------------------------------------------

S.wrap("dialogs", ISPostDeathUI, "createChildren", function(orig, self, ...)
    local r1, r2, r3 = orig(self, ...)
    reskin(self.buttonRespawn, "primary", "heart")
    reskin(self.buttonExit, "neutral", nil)
    reskin(self.buttonQuit, "neutral", nil)
    return r1, r2, r3
end)
