--[[ RZUI/Draw.lua ---------------------------------------------------------------------------

    Primitivas de desenho com cantos arredondados, todas sobre um ISUIElement (`ui`) e cores do
    token (nome ou tabela {r,g,b,a}).

    COMO O ARREDONDADO FUNCIONA: cada canto e uma textura-mascara branca (r x r) tingida pela cor;
    as bordas retas e o miolo sao drawRect. O elemento e particionado em 3 faixas sem sobreposicao
    (topo, meio, base), entao fundo translucido nao escurece nas emendas.

    DEGRADACAO: se o elemento for menor que 2*raio, o raio encolhe para o maior que tem textura;
    se nao houver textura nenhuma (PNGs ausentes), desenha retangulo reto. Nunca da erro.
]]

require "RZUI/Tokens"
require "RZUI/Textures"

RZUI.Draw = RZUI.Draw or {}
local D = RZUI.Draw
local T = RZUI.T

local floor, min = math.floor, math.min

local function comps(color, alphaMul)
    local c = color
    if type(c) == "string" then c = T.color[c] end
    if not c then c = T.color.text end
    return (c.a or 1) * (alphaMul or 1), c.r, c.g, c.b
end

-- RETANGULO SOLIDO. ISUIElement:drawRect do jogo NAO desenha nada quando `self.isCollapsed` (janela
-- recolhida): o vanilla so mostra a barra de titulo recolhida porque ela e uma TEXTURA. Como o kit
-- pinta a barra com retangulos, sem este desvio ela fica transparente ao recolher (inventario, loot,
-- toda ISCollapsableWindow). drawTextureScaled com textura nil faz a mesma chamada Java do drawRect,
-- sem o corte. O desvio vale SO dentro da barra de titulo: o conteudo da janela recolhida segue
-- escondido, como no vanilla.
local function solid(ui, x, y, w, h, a, r, g, b)
    if ui.isCollapsed and ui.titleBarHeight and y >= 0 and y + h <= ui:titleBarHeight() then
        return ui:drawTextureScaled(nil, x, y, w, h, a, r, g, b)
    end
    return ui:drawRect(x, y, w, h, a, r, g, b)
end

local function resolve(shape, w, h)
    local s = T.shape[shape] or T.shape.card
    local r = RZUI.Tex.fitRadius(min(s.r, floor(w / 2), floor(h / 2)))
    return s, r
end

--- Preenchimento com a forma `shape` (ver T.shape).
function D.fill(ui, x, y, w, h, shape, color, alphaMul)
    if w <= 0 or h <= 0 then return end
    local a, cr, cg, cb = comps(color, alphaMul)
    local s, r = resolve(shape, w, h)
    if not r then
        solid(ui, x, y, w, h, a, cr, cg, cb)
        return
    end

    local function corner(round, pos, cx, cy)
        local tex = round and RZUI.Tex.corner("f", r, pos)
        if tex then
            ui:drawTextureScaled(tex, cx, cy, r, r, a, cr, cg, cb)
        else
            solid(ui, cx, cy, r, r, a, cr, cg, cb)
        end
    end

    corner(s.tl, "tl", x, y)
    corner(s.tr, "tr", x + w - r, y)
    corner(s.bl, "bl", x, y + h - r)
    corner(s.br, "br", x + w - r, y + h - r)

    local midW = w - 2 * r
    if midW > 0 then
        solid(ui, x + r, y, midW, r, a, cr, cg, cb)
        solid(ui, x + r, y + h - r, midW, r, a, cr, cg, cb)
    end
    local midH = h - 2 * r
    if midH > 0 then
        solid(ui, x, y + r, w, midH, a, cr, cg, cb)
    end
end

--- Contorno de 1 px (T.border) com a forma `shape`.
function D.outline(ui, x, y, w, h, shape, color, alphaMul)
    if w <= 0 or h <= 0 then return end
    local a, cr, cg, cb = comps(color, alphaMul)
    local s, r = resolve(shape, w, h)
    local bt = T.border
    if not r then
        ui:drawRectBorder(x, y, w, h, a, cr, cg, cb)
        return
    end

    -- Canto so conta como arredondado se a textura existir; senao a linha segue ate a quina.
    local function round(flag, pos)
        if not flag then return false end
        local tex = RZUI.Tex.corner("o", r, pos)
        return tex
    end
    local tl, tr = round(s.tl, "tl"), round(s.tr, "tr")
    local bl, br = round(s.bl, "bl"), round(s.br, "br")

    if tl then ui:drawTextureScaled(tl, x, y, r, r, a, cr, cg, cb) end
    if tr then ui:drawTextureScaled(tr, x + w - r, y, r, r, a, cr, cg, cb) end
    if bl then ui:drawTextureScaled(bl, x, y + h - r, r, r, a, cr, cg, cb) end
    if br then ui:drawTextureScaled(br, x + w - r, y + h - r, r, r, a, cr, cg, cb) end

    -- Linhas retas entre os cantos. Em quina reta a linha horizontal cobre a quina; a vertical
    -- comeca/termina 1 px depois para nao desenhar o mesmo pixel duas vezes (alfa dobraria).
    -- (lados de altura/largura 0 -- pilula de 8 px com raio 4 -- nao viram drawRect)
    local function line(lx, ly, lw, lh)
        if lw > 0 and lh > 0 then solid(ui, lx, ly, lw, lh, a, cr, cg, cb) end
    end
    local topL, topR = tl and r or 0, tr and r or 0
    local botL, botR = bl and r or 0, br and r or 0
    line(x + topL, y, w - topL - topR, bt)
    line(x + botL, y + h - bt, w - botL - botR, bt)

    local leftTop = tl and r or bt
    local leftBot = bl and r or bt
    line(x, y + leftTop, bt, h - leftTop - leftBot)
    local rightTop = tr and r or bt
    local rightBot = br and r or bt
    line(x + w - bt, y + rightTop, bt, h - rightTop - rightBot)
end

--- Preenchimento + contorno.
function D.panel(ui, x, y, w, h, shape, fillColor, borderColor)
    D.fill(ui, x, y, w, h, shape, fillColor)
    if borderColor then D.outline(ui, x, y, w, h, shape, borderColor) end
end

--- Retangulo reto (sem cantos) na cor do token. Para barras e divisores.
function D.rect(ui, x, y, w, h, color, alphaMul)
    if w <= 0 or h <= 0 then return end
    solid(ui, x, y, w, h, comps(color, alphaMul))
end

--- Linha de destaque (vermelho da marca) de T.accentLine px. E um DETALHE: nunca aumentar.
function D.accentLine(ui, x, y, w, color)
    solid(ui, x, y, w, T.accentLine, comps(color or "accent"))   -- rzui-lint: ok (detalhe de 2 px)
end

--- Componentes (a, r, g, b) de uma cor de token ou tabela, com alfa multiplicado.
D.comps = comps

--- Texto com cor e fonte por nome de token. align: "left" (padrao) | "center" | "right".
function D.text(ui, str, x, y, colorName, fontName, align, alphaMul)
    local a, cr, cg, cb = comps(colorName or "text", alphaMul)
    local font = T.font[fontName or "body"] or T.font.body
    if align == "center" then
        ui:drawTextCentre(str, x, y, cr, cg, cb, a, font)
    elseif align == "right" then
        ui:drawTextRight(str, x, y, cr, cg, cb, a, font)
    else
        ui:drawText(str, x, y, cr, cg, cb, a, font)
    end
end

--- Largura em px do texto na fonte do token.
function D.textW(str, fontName)
    return getTextManager():MeasureStringX(T.font[fontName or "body"] or T.font.body, str)
end

--- Barra de progresso 0-100 com trilho: trilho `content`, preenchimento na cor do token, marcas finas
--- opcionais (`marks` = lista de valores 0-100, ex.: limiares de fome) e contorno `border`.
--- Altura >= 8 vira pilula (raio 4); menor, retangulo. A cor deve ter sentido (estado) ou ser `info`.
function D.bar(ui, x, y, w, h, value, colorName, marks)
    if w <= 0 or h <= 0 then return end
    value = tonumber(value) or 0
    if value < 0 then value = 0 elseif value > 100 then value = 100 end
    local shape = h >= 8 and "chip" or nil
    if shape then
        D.fill(ui, x, y, w, h, shape, "content")
    else
        D.rect(ui, x, y, w, h, "content")
    end
    local fillW = floor(w * value / 100)
    if fillW > 0 then
        if shape and fillW >= 8 then
            D.fill(ui, x, y, fillW, h, shape, colorName or "good", 0.9)
        else
            D.rect(ui, x, y, fillW, h, colorName or "good", 0.9)
        end
    end
    for i = 1, #(marks or {}) do
        local mx = x + floor(w * marks[i] / 100)
        D.rect(ui, mx, y, 1, h, "border", 0.9)
    end
    if shape then
        D.outline(ui, x, y, w, h, shape, "border", 0.8)
    else
        ui:drawRectBorder(x, y, w, h, comps("border", 0.8))
    end
end

--- Chip de estado: fundo na cor a 18%, contorno e texto na cor, icone opcional (cor nunca sozinha).
--- Devolve a largura desenhada. Altura = snap(fonte do corpo + 4).
function D.chip(ui, x, y, text, colorName, iconName)
    local h = T.snap(T.fontH.body + 4)
    local iconW = iconName and (16 + T.space.xs) or 0
    local w = D.textW(text, "body") + 2 * T.space.sm + iconW
    D.fill(ui, x, y, w, h, "chip", colorName, 0.18)
    D.outline(ui, x, y, w, h, "chip", colorName, 0.9)
    local tx = x + T.space.sm
    if iconName and RZUI.Icons then
        RZUI.Icons.draw(ui, iconName, tx, y + floor((h - 16) / 2), 16, colorName)
        tx = tx + 16 + T.space.xs
    end
    D.text(ui, text, tx, y + floor((h - T.fontH.body) / 2), colorName, "body")
    return w, h
end

--- Proxy "estatico" de um ui: as primitivas do kit desenhadas por ele usam drawRectStatic /
--- drawTextureScaledStatic (ignoram a rolagem). Para elementos que desenham fora do scroll,
--- como o contorno do menu de clique direito:  D.outline(D.static(ui), x, y, w, h, shape, cor)
local staticProxies = setmetatable({}, { __mode = "k" })
function D.static(ui)
    local p = staticProxies[ui]
    if not p then
        p = setmetatable({
            drawRect = function(_, ...) return ui:drawRectStatic(...) end,
            drawTextureScaled = function(_, ...) return ui:drawTextureScaledStatic(...) end,
            drawRectBorder = function(_, ...) return ui:drawRectBorderStatic(...) end,
        }, { __index = ui })
        staticProxies[ui] = p
    end
    return p
end

--- Corta `str` com "..." para caber em `maxW` px (nao parte caractere UTF-8 ao meio).
--- Sempre use antes de desenhar texto em coluna de largura fixa.
function D.truncate(str, maxW, fontName)
    local tm = getTextManager()
    local font = T.font[fontName or "body"] or T.font.body
    if tm:MeasureStringX(font, str) <= maxW then return str end
    local ell = "..."
    local ew = tm:MeasureStringX(font, ell)
    if maxW <= ew then return "" end
    local lo, hi = 0, #str
    while lo < hi do
        local mid = math.ceil((lo + hi) / 2)
        if tm:MeasureStringX(font, str:sub(1, mid)) + ew <= maxW then lo = mid else hi = mid - 1 end
    end
    -- recua se o proximo byte for continuacao UTF-8 (cortaria um caractere acentuado)
    while lo > 0 do
        local nb = str:byte(lo + 1)
        if nb and nb >= 0x80 and nb < 0xC0 then lo = lo - 1 else break end
    end
    return str:sub(1, lo) .. ell
end

return D
