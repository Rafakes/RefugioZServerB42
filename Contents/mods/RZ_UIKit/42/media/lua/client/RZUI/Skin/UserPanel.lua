--[[ RZUI/Skin/UserPanel.lua ----------------------------------------------------------------

    Painel de Utilizador (ISUserPanelUI, botao CLIENT do canto da tela). Opcao: skin_panels (a mesma
    da moldura: a dica dela ja cita o painel do usuario).

    Por cima da moldura de Skin/Panels.lua:
      - faixa de titulo (`title`, topo arredondado) com a linha vermelha de 2 px e o titulo
        reposicionado dentro dela (mesma fonte Medium do vanilla);
      - TODOS os botoes filhos vestidos com RZUI.reskinButton (inclusive os que outros mods
        acrescentam: "Informacoes dos Outposts" do ZonesRefugioZ etc.), com icone por `internal`;
      - caixas de selecao (ISTickBox, as do jogo e as de mods como o BetterSafehouse) com a caixa
        arredondada do kit, visto verde de estado e texto nas cores do kit.

    Nada muda de posicao, tamanho, clique, dica ou permissao: so o desenho. Desligar a opcao (ou a
    skin cair por erro) devolve o desenho vanilla na hora, tambem com o painel aberto.
    LIMITES: joypad usa o contorno de foco do kit, mas a navegacao e a do jogo; nao visto no jogo.
]]

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "RZUI/Skin"
require "RZUI/Draw"
require "RZUI/Icons"
require "RZUI/Opacity"
require "RZUI/SkinButton"
require "RZUI/Skin/Panels"

pcall(require, "ISUI/ISTickBox")
pcall(require, "ISUI/UserPanel/ISUserPanelUI")

local S = RZUI.Skin
local T = RZUI.T
local D = RZUI.Draw
local P = RZUI.Opacity
local floor = math.floor

local SKIN = "panels"

RZUI.UserPanel = RZUI.UserPanel or {}
local U = RZUI.UserPanel

-- internal do botao -> icone (DADOS). Botao sem regra fica sem icone.
U.icons = U.icons or {
    FACTIONPANEL   = "users",
    SAFEHOUSEPANEL = "home",
    TICKETS        = "mail",
    SERVEROPTIONS  = "gear",
    CANCEL         = "close",
}
-- campo do painel -> icone, para botoes de mods criados sem `internal`
U.fields = U.fields or {
    zrzOutpostInfoButton = "map_pin",
}

--- Outro mod pode declarar o icone do proprio botao: RZUI.UserPanel.register("MEU_INTERNAL", "star").
function U.register(key, icon, byField)
    if byField then U.fields[key] = icon else U.icons[key] = icon end
end

local function iconFor(panel, btn)
    local internal = btn.internal
    if internal ~= nil and internal ~= "" and U.icons[internal] then return U.icons[internal] end
    for field, icon in pairs(U.fields) do
        if panel[field] == btn then return icon end
    end
    return nil
end

--- Altura da faixa de titulo. O vanilla poe o 1o botao em fonteMedium + 21; a faixa termina antes.
function U.bandH()
    return T.fontH.title + 12
end

-- Caixa de selecao ----------------------------------------------------------------------------------
-- ISTickBox:render desenha, por opcao: caixa (drawRectBorder no tamanho boxSize) ou, com o mouse
-- em cima / foco do joypad, drawRect cinza (1, .3, .3, .3); o visto (tickTexture) e o texto. As
-- chamadas reconhecidas viram desenho do kit; o resto (dica, texturas das opcoes) segue vanilla.

local function isBox(s, x, w, h)
    return x == s.leftMargin and w == s.boxSize and h == s.boxSize
end

local function optionDisabled(s, str)
    return s.enable == false or (s.disabledOptions and s.disabledOptions[str]) and true or false
end

local function tickOverrides(s)
    local baseText, baseRect, baseBorder, baseTex = s.drawText, s.drawRect, s.drawRectBorder, s.drawTextureScaled
    local a = s.enable == false and 0.5 or 1
    -- o desenho do kit chama de novo drawRect/drawRectBorder/drawTextureScaled na mesma instancia:
    -- enquanto ele roda, as chamadas vao direto para o vanilla (sem reconhecer nada)
    local busy = false
    local function kit(fn, ...)
        busy = true
        local ok, err = pcall(fn, ...)
        busy = false
        if not ok then error(err, 0) end
    end
    local function box(ui, x, y, w, h, fill, line, alpha)
        D.fill(ui, x, y, w, h, "chip", fill, alpha)
        D.outline(ui, x, y, w, h, "chip", line, alpha)
    end
    return {
        drawRectBorder = function(ui, x, y, w, h, ca, cr, cg, cb)
            if not busy then
                if isBox(ui, x, w, h) then
                    return kit(box, ui, x, y, w, h, "content", "border", a)
                end
                if x == ui.leftMargin - 2 and S.isRGBA(ca, cr, cg, cb, 1, 0.6, 0.6, 0.6) then
                    return kit(D.outline, ui, x, y, w, h, "chip", "accentHot")    -- foco do joypad
                end
            end
            return baseBorder(ui, x, y, w, h, ca, cr, cg, cb)
        end,
        drawRect = function(ui, x, y, w, h, ca, cr, cg, cb)
            if not busy and isBox(ui, x, w, h) and S.isRGBA(ca, cr, cg, cb, 1, 0.3, 0.3, 0.3) then
                return kit(box, ui, x, y, w, h, "hover", "label", 1)
            end
            return baseRect(ui, x, y, w, h, ca, cr, cg, cb)
        end,
        drawTextureScaled = function(ui, tex, x, y, w, h, ca, cr, cg, cb)
            if not busy and tex ~= nil and tex == ui.tickTexture then
                -- o vanilla desenha o visto em (caixa + 2, tamanho - 4): volta a caixa inteira
                local bx, by, bs = x - 2, y - 2, w + 4
                local isz = bs >= 28 and 24 or 16
                if isz > bs then isz = bs end
                return kit(RZUI.Icons.draw, ui, "check", bx + floor((bs - isz) / 2), by + floor((bs - isz) / 2), isz, "good", a)
            end
            return baseTex(ui, tex, x, y, w, h, ca, cr, cg, cb)
        end,
        drawText = function(ui, str, x, y, cr, cg, cb, ca, font)
            local idx = nil
            for i, v in ipairs(ui.options or {}) do
                if v == str then idx = i; break end
            end
            if not idx then return baseText(ui, str, x, y, cr, cg, cb, ca, font) end
            local color = "label"
            if optionDisabled(ui, str) then
                color = "dim"
            elseif ui.selected[idx] == true or (ui.mouseOverOption == idx and ui:isMouseOver()) then
                color = "text"
            end
            local ta, tr, tg, tb = D.comps(color)
            return baseText(ui, str, x, y, tr, tg, tb, ta, T.font.body)
        end,
    }
end

local function skinTickBox(tick)
    if rawget(tick, "_rzuiTick") then return end
    local base = tick.render                        -- render da classe (ISTickBox ou derivada)
    rawset(tick, "_rzuiTick", true)
    rawset(tick, "render", function(self, ...)
        if not S.active(SKIN) then return base(self, ...) end
        return S.with(SKIN, self, tickOverrides(self), base, self, ...)
    end)
end
U.skinTickBox = skinTickBox

-- Filhos --------------------------------------------------------------------------------------------

local function skinChildren(panel)
    local children = panel.children or (panel.getChildren and panel:getChildren())
    if not children then return end
    for _, c in pairs(children) do
        if type(c) == "table" then
            if c.isTickBox then
                skinTickBox(c)
            elseif not rawget(c, "_rzuiBtn") and ISButton and getmetatable(c) ~= nil
                and c.onclick ~= nil and c.title ~= nil then
                rawset(c, "_rzuiBtn", true)
                -- o tamanho do botao e o do vanilla: se o texto nao cabe junto do icone, fica sem icone
                local icon = iconFor(panel, c)
                if icon and RZUI.Button.fitWidth(c.title, icon) > c.width then icon = nil end
                RZUI.reskinButton(c, SKIN, "neutral", icon)
            end
        end
    end
end
U.skinChildren = skinChildren

-- Painel ----------------------------------------------------------------------------------------------

if ISUserPanelUI then
    S.wrap(SKIN, ISUserPanelUI, "prerender", function(orig, self, ...)
        local a, b, c = orig(self, ...)
        local w, h = self.width, self.height
        local band = U.bandH()
        if band < h then
            D.fill(self, 0, 0, w, band, "top8", "title", P.mul(SKIN))
            D.accentLine(self, 0, band - T.accentLine, w)
            D.outline(self, 0, 0, w, h, "window", "border")       -- a faixa cobriu o topo do contorno
        end
        skinChildren(self)
        return a, b, c
    end)

    S.wrap(SKIN, ISUserPanelUI, "render", function(orig, self, ...)
        local title = getText("UI_mainscreen_userpanel")
        local baseText = self.drawText
        return S.with(SKIN, self, {
            drawText = function(ui, str, x, y, r, g, b, alpha, font)
                if str == title and font == UIFont.Medium then   -- rzui-lint: ok (reconhece a chamada do vanilla)
                    local ty = floor((U.bandH() - T.accentLine - T.fontH.title) / 2)
                    D.text(ui, str, floor(ui.width / 2), ty, "text", "title", "center")
                    return
                end
                return baseText(ui, str, x, y, r, g, b, alpha, font)
            end,
        }, orig, self, ...)
    end)
end
