--[[ RZUI/Skin/Sidebar.lua -----------------------------------------------------------------

    BARRA LATERAL do jogo (ISEquippedItem: inventario, saude, crafting, construcao, mobiliario,
    busca, zonas de animais, mapa, CLIENT, ADMIN, guerra) nas cores do kit. Opcao: skin_sidebar.

    Os DESENHOS sao os do proprio jogo: nada de arte nova nem PNG do jogo copiado. Por botao:
      - fundo: quadrado arredondado do kit (`window` + contorno `border`) atras do icone; a
        transparencia do fundo tem controle proprio (regiao `sidebar` de RZUI.Opacity, padrao 60%,
        ate 100% = so o contorno);
      - fechado: o icone "Off" do jogo (cinza) tingido com `label`;
      - aberto:  o MESMO icone "Off" tingido com `text` (branco), fundo `hover`, contorno `label` e a
                 linha vermelha de 2 px abaixo do icone, como a aba ativa. (O "On" colorido do jogo, coracao
                 rosa, mapa verde, CLIENT verde..., e trocado pelo Off para a paleta ficar neutra.)
      - modos do mobiliario (pegar, colocar, girar...): o icone do modo, sem tinta (as setas verdes
        sao estado), com o fundo de aberto.
    O prerender vanilla escolhe a imagem a cada quadro; depois dele, trocamos imagem e tinta e
    pintamos os fundos (o prerender do pai roda antes do render dos botoes). Botoes, cliques, dicas,
    menus suspensos e ordem sao os do jogo. O mapa aparece aberto com o mapa-mundi na tela.

    Desligar a opcao (ou a skin cair por erro) devolve imagem e tinta originais no quadro seguinte.
    Sem skin: depuracao, ARF, maos e o botao de seguranca (PVP). LIMITES: nao visto no jogo.
]]

require "RZUI/Skin"
require "RZUI/Draw"
require "RZUI/Opacity"
pcall(require, "ISUI/ISEquippedItem")

local S = RZUI.Skin
local T = RZUI.T
local D = RZUI.Draw
local P = RZUI.Opacity
local SKIN = "sidebar"

S.define(SKIN, "UI_RZUI_Opt_skin_sidebar", "UI_RZUI_Opt_skin_sidebar_tip")

RZUI.Sidebar = RZUI.Sidebar or {}
local SB = RZUI.Sidebar

-- botao -> campos das texturas aberto / fechado (DADOS; nomes do ISEquippedItem do jogo)
SB.buttons = {
    { btn = "invBtn",        on = "inventoryTextureOn",  off = "inventoryTextureOff" },
    { btn = "healthBtn",     on = "heartIconOn",         off = "heartIconOff" },
    { btn = "craftingBtn",   on = "craftingIconOn",      off = "craftingIconOff" },
    { btn = "buildBtn",      on = "moveableIconBuildOn", off = "moveableIconBuildOff" },
    { btn = "movableBtn",    on = "movableIconOn",       off = "movableIconOff", modes = true },
    { btn = "searchBtn",     on = "searchIconOn",        off = "searchIconOff" },
    { btn = "zoneBtn",       on = "zoneIconOn",          off = "zoneIconOff" },
    { btn = "mapBtn",        on = "mapIconOn",           off = "mapIconOff", map = true },
    { btn = "clientBtn",     on = "clientIconOn",        off = "clientIconOff" },
    { btn = "adminBtn",      on = "adminIconOn",         off = "adminIconOff" },
    { btn = "warManagerBtn", on = "warIconOn",           off = "warIconOff" },
}

local function mapOpen()
    return ISWorldMap_instance ~= nil and ISWorldMap_instance:isVisible() == true
end

local function visible(b)
    if b.getIsVisible then return b:getIsVisible() ~= false end
    return b.visible ~= false
end

--- Estado do botao: "off", "on" ou "mode" (icone de modo do mobiliario).
function SB.state(self, def, b)
    if def.map then return mapOpen() and "on" or "off" end
    local img = b.image
    if img == nil then return nil end
    if img == self[def.off] then return "off" end
    if img == self[def.on] then return "on" end
    if def.modes then return "mode" end
    return nil                                   -- imagem que nao conhecemos: nao mexe
end

local function saveOrig(b)
    if rawget(b, "_rzuiSideTint") == nil then
        local c = b.textureColor or { r = 1, g = 1, b = 1, a = 1 }   -- rzui-lint: ok (tinta neutra = sem tinta)
        rawset(b, "_rzuiSideTint", { r = c.r, g = c.g, b = c.b, a = c.a })
    end
end

local function restore(self)
    for _, def in ipairs(SB.buttons) do
        local b = self[def.btn]
        local orig = b and rawget(b, "_rzuiSideTint")
        if orig then
            b.textureColor = orig
            rawset(b, "_rzuiSideTint", nil)
            if def.map and self[def.off] then b:setImage(self[def.off]) end
        end
    end
end

-- O icone do jogo ocupa o botao inteiro: o fundo passa 2 px de cada lado e desce 7 px, e a linha
-- vermelha fica nessa faixa de baixo, fora do desenho (o espaco entre botoes do jogo e >= 10 px).
SB.PAD, SB.FOOT = 2, 7

local function tile(self, b, st)
    local pad, foot = SB.PAD, SB.FOOT
    local x, y, w, h = b.x - pad, b.y - pad, b.width + pad * 2, b.height + pad + foot
    local on = st ~= "off"
    local f = P.mul("sidebar")
    if f > 0 then D.fill(self, x, y, w, h, "card", on and "hover" or "window", f) end   -- 100% = so o contorno
    D.outline(self, x, y, w, h, "card", on and "label" or "border")
    if on then
        local lw = math.floor(b.width * 0.5)
        D.accentLine(self, b.x + math.floor((b.width - lw) / 2), b.y + b.height + math.floor((foot - T.accentLine) / 2), lw)
    end
end

--- Depois do prerender vanilla: troca imagem e tinta e pinta os fundos.
function SB.apply(self)
    for _, def in ipairs(SB.buttons) do
        local b = self[def.btn]
        if b and visible(b) then
            local st = SB.state(self, def, b)
            if st then
                saveOrig(b)
                if st == "mode" then
                    b.textureColor = { r = 1, g = 1, b = 1, a = 1 }   -- rzui-lint: ok (tinta neutra: as setas verdes do jogo sao estado)
                else
                    if self[def.off] and b.image ~= self[def.off] then b:setImage(self[def.off]) end
                    local _, r, g, bl = D.comps(st == "on" and "text" or "label")
                    b.textureColor = { r = r, g = g, b = bl, a = 1 }
                end
                tile(self, b, st)
            end
        end
    end
    rawset(self, "_rzuiSideOn", true)
end

if ISEquippedItem and type(ISEquippedItem.prerender) == "function" then
    local orig = ISEquippedItem.prerender
    ISEquippedItem.prerender = function(self, ...)
        local a, b, c = orig(self, ...)
        if S.active(SKIN) then
            local ok, err = pcall(SB.apply, self)
            if not ok then
                S.fail(SKIN, err)
                pcall(restore, self)
                rawset(self, "_rzuiSideOn", nil)
            end
        elseif rawget(self, "_rzuiSideOn") then
            restore(self)
            rawset(self, "_rzuiSideOn", nil)
        end
        return a, b, c
    end
end
