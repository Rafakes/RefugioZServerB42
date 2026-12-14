--[[ RZUI/Skin/Inventory.lua ----------------------------------------------------------------

    Skin do inventario e das janelas de loot (ISInventoryPage) e da lista de itens (ISInventoryPane).
    Opcao: skin_inventory.

    JANELA (ISInventoryPage:prerender/render). O vanilla pinta o corpo com self.backgroundColor, a
    barra de titulo com a TEXTURA Panel_TitleBar.png (nao recolorivel), a coluna de mochilas com o
    mesmo backgroundColor e os contornos com self.borderColor. Reconhecemos essas chamadas pelas
    coordenadas e pelas cores e as trocamos:
      corpo          -> janela translucida, topo arredondado (a base fica reta: a barra de status
                        e o painel de itens sao retos e cobririam um canto arredondado)
      barra de titulo-> cor `title`, topo arredondado, linha vermelha de 2 px no pe
      coluna mochilas-> `title` translucido (o vanilla a pintava igual ao corpo e ela sumia)
      contornos      -> cor `border`; contorno externo com topo arredondado
      barra de status-> `title` (a textura vanilla e escura demais para o tema)

    LISTA (ISInventoryPane:renderdetails, ~390 linhas, quase nenhuma e aparencia). Em vez de copiar o
    metodo, remapeamos as cores literais no ponto de desenho:
      linha selecionada (0.20 branco)  -> `label` 14% (translucido: e pintada por cima dos icones)
                                          + barra vermelha de 3 px
      linha sob o mouse (0.05 branco)  -> `label` 6%
      fundo normal (0.4 / 0.2 preto)   -> `content`
      fundo alternado (0.02 branco)    -> `hover` leve
      progresso de acao (0.2 verde)    -> `good` 20%
    O que nao reconhecemos (calor, "nao pode soltar" em vermelho, destaque piscante) segue vanilla.
    scripts/check_vanilla_skins.py confere essas constantes contra o jogo instalado.

    TRANSPARENCIA (RZUI/Opacity.lua, regiao "inventory"): o alfa das superficies acima (corpo, barra
    de titulo, coluna de mochilas, barra de status, fundo das linhas) e multiplicado pelo valor do
    jogador. O que o vanilla pinta preto e opaco tambem acompanha: a coluna dos icones (0.6 preto),
    a faixa do cabecalho (1.0 preto) e os botoes do cabecalho (expandir, filtro, Tipo, Categoria).
    Linha selecionada / sob o mouse, progresso, texto, icones e contornos nao mudam.

    LIMITES CONHECIDOS: a base da janela continua reta; nao ha skin do modo "icones" da lista;
    outro mod que copie ISInventoryPage.lua/ISInventoryPane.lua inteiros anula esta skin.
]]

require "ISUI/ISInventoryPage"
require "ISUI/ISInventoryPane"
require "RZUI/Skin"
require "RZUI/Draw"
require "RZUI/Opacity"

local S = RZUI.Skin
local T = RZUI.T
local D = RZUI.Draw
local P = RZUI.Opacity
local near, sameColor, isRGBA = S.near, S.sameColor, S.isRGBA

S.define("inventory", "UI_RZUI_Opt_skin_inventory", "UI_RZUI_Opt_skin_inventory_tip")

-- Janela ---------------------------------------------------------------------------------------

S.wrap("inventory", ISInventoryPage, "prerender", function(orig, self, ...)
    local baseRect, baseBorder, baseTex = self.drawRect, self.drawRectBorder, self.drawTextureScaled
    local th = self:titleBarHeight()
    local f = P.mul("inventory")

    return S.with("inventory", self, {
        drawRect = function(s, x, y, w, h, a, r, g, b)
            local bg = s.backgroundColor
            if sameColor(bg, a, r, g, b) then
                if x == 0 and y == 0 and w == s:getWidth() then
                    D.fill(s, x, y, w, h, "top8", "window", f)            -- corpo
                    return
                end
                if x == s:getWidth() - s.buttonSize then
                    D.rect(s, x, y, w, h, "title", 0.6 * f)               -- coluna de mochilas
                    return
                end
            end
            return baseRect(s, x, y, w, h, a, r, g, b)
        end,
        drawTextureScaled = function(s, tex, x, y, w, h, a, r, g, b)
            if tex ~= nil and tex == s.titlebarbkg and x == 2 and y == 1 then
                local tw = s:getWidth()
                D.fill(s, 0, 0, tw, th, "top8", "title", f)               -- barra de titulo
                D.accentLine(s, 0, th - T.accentLine, tw)
                return
            end
            return baseTex(s, tex, x, y, w, h, a, r, g, b)
        end,
        drawRectBorder = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == 0 and w == s:getWidth() and h == th then
                return                                                    -- contorno da barra de titulo
            end
            return baseBorder(s, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end)

S.wrap("inventory", ISInventoryPage, "render", function(orig, self, ...)
    local baseBorder, baseTex = self.drawRectBorder, self.drawTextureScaled
    local th = self:titleBarHeight()
    local frameH = self.isCollapsed and th or self:getHeight()
    local f = P.mul("inventory")

    return S.with("inventory", self, {
        drawRectBorder = function(s, x, y, w, h, a, r, g, b)
            if sameColor(s.borderColor, a, r, g, b) then
                if x == 0 and y == 0 and w == s:getWidth() and h == frameH then
                    D.outline(s, x, y, w, h, "top8", "border")            -- contorno externo
                    return
                end
                local ba, br, bg, bb = D.comps("border")
                return baseBorder(s, x, y, w, h, ba, br, bg, bb)           -- demais contornos, cor do token
            end
            return baseBorder(s, x, y, w, h, a, r, g, b)
        end,
        drawTextureScaled = function(s, tex, x, y, w, h, a, r, g, b)
            if tex ~= nil and tex == s.statusbarbkg then
                D.rect(s, x, y, w, h, "title", f)                         -- barra de status
                return
            end
            return baseTex(s, tex, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end)

-- Lista de itens ---------------------------------------------------------------------------------

-- Botoes do cabecalho da lista: ISButton / ISResizableButton com fundo PRETO OPACO (o padrao do
-- ISButton), entao sem isto a faixa do cabecalho nunca ficaria transparente. Uma vez por botao
-- instalamos NA INSTANCIA um prerender que chama o da classe (o vanilla, achado na hora pela
-- metatable) e so multiplica o alfa do fundo do botao inteiro. Skin desligada, desativada por erro
-- ou transparencia 0 => chamada direta ao vanilla, sem sobreposicao nenhuma.
local HEADER_BUTTONS = { "expandAll", "collapseAll", "filterMenu", "nameHeader", "typeHeader" }

local function fadedHeaderPrerender(self, ...)
    local cls = getmetatable(self)
    local orig = cls and cls.prerender
    if type(orig) ~= "function" or orig == fadedHeaderPrerender then return end
    local f = S.active("inventory") and P.mul("inventory") or 1
    if f >= 1 then return orig(self, ...) end
    local baseRect = self.drawRect
    return S.with("inventory", self, {
        drawRect = function(s, x, y, w, h, a, r, g, b)
            if x == 0 and y == 0 and w == s.width and h == s.height then
                return baseRect(s, x, y, w, h, a * f, r, g, b)            -- fundo do botao
            end
            return baseRect(s, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end

local function fadeHeaderButtons(pane)
    for _, name in ipairs(HEADER_BUTTONS) do
        local btn = pane[name]
        if type(btn) == "table" and rawget(btn, "prerender") == nil then   -- outro mod ja mexeu: nao toca
            rawset(btn, "prerender", fadedHeaderPrerender)
        end
    end
end

S.wrap("inventory", ISInventoryPane, "renderdetails", function(orig, self, ...)
    local baseRect, baseRectS = self.drawRect, self.drawRectStatic
    local f = P.mul("inventory")
    fadeHeaderButtons(self)

    return S.with("inventory", self, {
        -- coluna dos icones (0.6 preto, altura toda) e faixa do cabecalho (1.0 preto): mesma cor do
        -- vanilla, alfa multiplicado pela transparencia (f = 1 => chamada identica ao vanilla)
        drawRectStatic = function(s, x, y, w, h, a, r, g, b)
            if y == 0 and r == 0 and g == 0 and b == 0 then
                if x == 0 and w == s.column2 and h == s.height and near(a, 0.6) then
                    return baseRectS(s, x, y, w, h, a * f, r, g, b)
                end
                if x == 1 and w == s.width - 2 and h == s.headerHgt and near(a, 1) then
                    return baseRectS(s, x, y, w, h, a * f, r, g, b)
                end
            end
            return baseRectS(s, x, y, w, h, a, r, g, b)
        end,
        drawRect = function(s, x, y, w, h, a, r, g, b)
            local rowW = s:getWidth() - 1
            -- linha selecionada / destacada: branco 0.20, largura total. O vanilla pinta isto DEPOIS
            -- dos icones, entao o realce tem de ser translucido (clarear), nunca opaco, ou cobre o icone.
            if isRGBA(a, r, g, b, 0.20, 1.0, 1.0, 1.0) and w == rowW then
                D.rect(s, x, y, w, h, "label", 0.14)
                D.rect(s, x, y, T.accentBar, h, "accent")
                return
            end
            -- linha sob o mouse: branco 0.05, largura total (tambem por cima do icone: translucido)
            if isRGBA(a, r, g, b, 0.05, 1.0, 1.0, 1.0) and w == rowW then
                D.rect(s, x, y, w, h, "label", 0.06)
                return
            end
            -- fundo normal da linha: preto 0.4 ou 0.2
            if h == s.itemHgt and r == 0.0 and g == 0.0 and b == 0.0 then
                if near(a, 0.4) then
                    D.rect(s, x, y, w, h, "content", f)
                    return
                elseif near(a, 0.2) then
                    D.rect(s, x, y, w, h, "content", 0.7 * f)
                    return
                end
            end
            -- fundo alternado: branco 0.02
            if isRGBA(a, r, g, b, 0.02, 1.0, 1.0, 1.0) and h == s.itemHgt then
                D.rect(s, x, y, w, h, "hover", 0.25 * f)
                return
            end
            -- progresso de uma acao sobre o item: verde 0.2
            if isRGBA(a, r, g, b, 0.2, 0.4, 1.0, 0.3) and h == s.itemHgt then
                D.rect(s, x, y, w, h, "good", 0.25)
                return
            end
            return baseRect(s, x, y, w, h, a, r, g, b)
        end,
    }, orig, self, ...)
end)
