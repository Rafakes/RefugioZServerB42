--[[ RZUI/Skin/Windows.lua ------------------------------------------------------------------

    Moldura generica das janelas do jogo, abas e listas de linhas. Duas opcoes:
      skin_windows  moldura (ISCollapsableWindow) + abas (ISTabPanel)
      skin_lists    linhas das listas de saude (partes do corpo) e da mecanica de veiculo

    POR QUE GENERICA: ISCollapsableWindow e a base da janela do personagem, da mecanica de
    veiculo, de construcao, de crafting, da fogueira e de dezenas de outras (inclusive de outros
    mods). Vestir a classe veste todas; a janela do personagem (5 abas) e a mecanica ganham o
    tema sem arquivo proprio. Janelas que desligam a moldura (drawFrame = false, como as do kit)
    nao fazem essas chamadas e nao sao afetadas.

    MOLDURA (ISCollapsableWindow:prerender/render). Reconhecemos pelas coordenadas e pelas cores:
      barra de titulo (rect 0,0,w,altura)  -> `title`, topo arredondado + linha vermelha de 2 px
      textura Panel_TitleBar / contorno da barra -> suprimidos (a barra ja e nossa)
      corpo (rect 0,altura,w,resto)        -> `window`
      textura da barra de status           -> `title`
      contornos                            -> `border`; contorno externo com topo arredondado

    ABAS (ISTabPanel:render): so o topo arredondado; ativa = `card` + indicador vermelho de 2 px;
    inativa = `title`; hover = `hover`. Texto, scroll de abas e arrastar abas seguem vanilla.

    LISTAS: linha selecionada = `hover` + barra vermelha de 3 px; sob o mouse = `hover` 50%; os
    contornos brancos de "parte selecionada"/"arrastando" viram contorno `label`.

    BOTOES DA BARRA: fechar / info / fixar / recolher (criados em ISCollapsableWindow:createChildren)
    viram RZUI.SkinButton "ghost" com icones do kit (close, info, pin, chevron_up).

    ISCollapsableWindowJoypad (diario, maquiagem, gancho de acougue, galinheiro, midia, simbolos do
    mapa...) COPIA as funcoes de ISCollapsableWindow no carregamento; por isso a moldura e os botoes
    tambem sao instalados nela (se a copia ainda for a funcao original).

    LIMITES: base reta (filhos quadrados cobririam cantos); janelas que desenham a propria moldura
    fora desses metodos nao mudam (ver Skin/Panels.lua para as que pintam o par corpo+contorno).
]]

require "ISUI/ISCollapsableWindow"
require "ISUI/ISCollapsableWindowJoypad"
require "ISUI/ISTabPanel"
require "XpSystem/ISUI/ISHealthPanel"
require "Vehicles/ISUI/ISVehicleMechanics"
require "RZUI/Skin"
require "RZUI/Draw"
require "RZUI/Opacity"
require "RZUI/SkinButton"

local S = RZUI.Skin
local T = RZUI.T
local D = RZUI.Draw
local P = RZUI.Opacity
local near, sameColor, isRGBA = S.near, S.sameColor, S.isRGBA

S.define("windows", "UI_RZUI_Opt_skin_windows", "UI_RZUI_Opt_skin_windows_tip")
S.define("lists", "UI_RZUI_Opt_skin_lists", "UI_RZUI_Opt_skin_lists_tip")

-- Moldura -------------------------------------------------------------------------------------

local function framePrerender(orig, self, ...)
    local baseRect, baseBorder, baseTex = self.drawRect, self.drawRectBorder, self.drawTextureScaled
    local th = self:titleBarHeight()
    local f = P.mul("windows")

    return S.with("windows", self, {
        drawRect = function(s, x, y, w, h, a, r, g, b)
            if sameColor(s.backgroundColor, a, r, g, b) and x == 0 and w == s:getWidth() then
                if y == 0 and h == th then
                    D.fill(s, 0, 0, w, th, s.isCollapsed and "window" or "top8", "title", f) -- barra de titulo
                    D.accentLine(s, 0, th - T.accentLine, w)
                    return
                end
                if y == th then
                    D.rect(s, x, y, w, h, "window", f)                                      -- corpo
                    return
                end
            end
            return baseRect(s, x, y, w, h, a, r, g, b)
        end,
        drawTextureScaled = function(s, tex, x, y, w, h, a, r, g, b)
            if tex ~= nil and tex == s.titlebarbkg and x == 2 and y == 1 then
                return                                                                      -- textura da barra: ja desenhada
            end
            return baseTex(s, tex, x, y, w, h, a, r, g, b)
        end,
        drawRectBorder = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == 0 and w == s:getWidth() and h == th and sameColor(s.borderColor, a, r, g, b) then
                return                                                                      -- contorno da barra de titulo
            end
            return baseBorder(s, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end

local function frameRender(orig, self, ...)
    local baseBorder, baseTex = self.drawRectBorder, self.drawTextureScaled
    local th = self:titleBarHeight()
    local frameH = self.isCollapsed and th or self:getHeight()
    local f = P.mul("windows")

    return S.with("windows", self, {
        drawRectBorder = function(s, x, y, w, h, a, r, g, b)
            if sameColor(s.borderColor, a, r, g, b) then
                if x == 0 and y == 0 and w == s:getWidth() and h == frameH then
                    D.outline(s, x, y, w, h, "top8", "border")                               -- contorno externo
                    return
                end
                local ba, br, bg, bb = D.comps("border")
                return baseBorder(s, x, y, w, h, ba, br, bg, bb)                            -- contorno da area de redimensionar
            end
            return baseBorder(s, x, y, w, h, a, r, g, b)
        end,
        drawTextureScaled = function(s, tex, x, y, w, h, a, r, g, b)
            if tex ~= nil and tex == s.statusbarbkg then
                D.rect(s, x, y, w, h, "title", f)                                           -- barra de status
                return
            end
            return baseTex(s, tex, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end

-- Botoes da barra (fechar / info / fixar / recolher) viram botoes "ghost" com icones do kit.
-- Vale ao vivo (RZUI.SkinButton cai no desenho vanilla se a skin for desligada).
local function barButtons(orig, self, ...)
    local r1, r2, r3 = orig(self, ...)
    RZUI.reskinButton(self.closeButton, "windows", "ghost", "close")
    RZUI.reskinButton(self.infoButton, "windows", "ghost", "info")
    RZUI.reskinButton(self.pinButton, "windows", "ghost", "pin")
    RZUI.reskinButton(self.collapseButton, "windows", "ghost", "chevron_up")
    return r1, r2, r3
end

S.wrap("windows", ISCollapsableWindow, "prerender", framePrerender)
S.wrap("windows", ISCollapsableWindow, "render", frameRender)
S.wrap("windows", ISCollapsableWindow, "createChildren", barButtons)

-- ISCollapsableWindowJoypad COPIA os campos de ISCollapsableWindow no carregamento (for k,v in
-- pairs(...)), entao guarda as funcoes ORIGINAIS: diario, simbolos do mapa, maquiagem, gancho de
-- acougue, galinheiro, midia e opcoes do minimapa herdam dela e nao passariam pelo wrap acima.
-- Se a copia ja for a nossa funcao (carregou depois de nos), nao embrulha de novo.
if ISCollapsableWindowJoypad then
    local J = ISCollapsableWindowJoypad
    if J.prerender ~= ISCollapsableWindow.prerender then S.wrap("windows", J, "prerender", framePrerender) end
    if J.render ~= ISCollapsableWindow.render then S.wrap("windows", J, "render", frameRender) end
    if J.createChildren ~= ISCollapsableWindow.createChildren then S.wrap("windows", J, "createChildren", barButtons) end
end

-- Abas ----------------------------------------------------------------------------------------

S.wrap("windows", ISTabPanel, "render", function(orig, self, ...)
    local baseRect, baseBorder, baseTex = self.drawRect, self.drawRectBorder, self.drawTextureScaled
    local f = P.mul("windows")

    return S.with("windows", self, {
        drawRect = function(s, x, y, w, h, a, r, g, b)
            -- fundo da area das vistas (so se o painel tiver fundo): `card`
            if x == 0 and y == s.tabHeight and w == s.width and sameColor(s.backgroundColor, a, r, g, b) then
                if a > 0 then D.rect(s, x, y, w, h, "card", a * f) end
                return
            end
            return baseRect(s, x, y, w, h, a, r, g, b)
        end,
        drawRectBorder = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == s.tabHeight and w == s.width and sameColor(s.borderColor, a, r, g, b) then
                local ba, br, bg, bb = D.comps("border")
                return baseBorder(s, x, y, w, h, ba, br, bg, bb)
            end
            return baseBorder(s, x, y, w, h, a, r, g, b)
        end,
        drawTextureScaled = function(s, tex, x, y, w, h, a, r, g, b)
            if y == 0 and h == s.tabHeight - 1 and tex ~= nil then
                if tex == ISTabPanel.tabUnSelected and near(a, s.tabTransparency) then
                    D.fill(s, x, 0, w, h, "top8", "title", f)                               -- aba inativa
                    return
                end
                if tex == ISTabPanel.tabSelected then
                    if near(a, s.tabTransparency) then
                        D.fill(s, x, 0, w, h, "top8", "card", f)                            -- aba ativa
                        D.accentLine(s, x, h - T.accentLine, w)
                        return
                    end
                    if a < 0.2 + 0.001 and r == 1 and g == 1 and b == 1 then
                        if a > 0.001 then D.fill(s, x, 0, w, h, "top8", "hover", math.min(1, a * 4)) end
                        return                                                              -- hover (fade 0..0.2)
                    end
                end
            end
            return baseTex(s, tex, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end)

-- Listas de linhas ----------------------------------------------------------------------------

local function listOverrides(selectedAlpha)
    return function(orig, self, ...)
        local baseRect, baseBorder = self.drawRect, self.drawRectBorder
        return S.with("lists", self, {
            drawRect = function(s, x, y, w, h, a, r, g, b)
                if x == 0 and w == s:getWidth() and r == 1.0 and g == 1.0 and b == 1.0 then
                    if near(a, selectedAlpha) then
                        D.rect(s, x, y, w, h, "hover")
                        D.rect(s, x, y, T.accentBar, h, "accent")
                        return
                    end
                    if near(a, 0.05) then
                        D.rect(s, x, y, w, h, "hover", 0.5)
                        return
                    end
                end
                return baseRect(s, x, y, w, h, a, r, g, b)
            end,
            drawRectBorder = function(s, x, y, w, h, a, r, g, b)
                if x == 0 and w == s:getWidth() - 1 and isRGBA(a, r, g, b, 1.0, 1.0, 1.0, 1.0) then
                    D.outline(s, x, y, w, h, "chip", "label")                               -- parte selecionada / arrastando
                    return
                end
                return baseBorder(s, x, y, w, h, a, r, g, b)
            end,
        }, orig, self, ...)
    end
end

-- Mecanica de veiculo: selecionada 0.1 branco; saude: selecionada 0.2 branco. Ambas: hover 0.05.
-- A mecanica copia ISVehicleMechanics.doDrawItem para as listas em createChildren, depois deste load.
S.wrap("lists", ISVehicleMechanics, "doDrawItem", listOverrides(0.1))
S.wrap("lists", ISHealthBodyPartListBox, "doDrawItem", listOverrides(0.2))
