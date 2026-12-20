--[[ RZUI/Skin/Sidebar.lua -----------------------------------------------------------------

    BARRA LATERAL do jogo (ISEquippedItem: inventario, saude, crafting, construcao, mobiliario,
    busca, zonas de animais, mapa, CLIENT, ADMIN, guerra) nas cores do kit. Opcao: skin_sidebar.

    ICONES: os redesenhados do servidor (cinza + detalhes vermelhos, no estilo do jogo), em
    media/ui/RZUI/sidebar/<largura>/<Nome>.png, importados por scripts/import_sidebar_icons.py nas 5
    larguras do jogo (a largura vem da textura vanilla da saude). Por botao:
      - fundo: quadrado arredondado do kit (`window` + contorno `border`) atras do icone; a
        transparencia do fundo tem controle proprio (regiao `sidebar` de RZUI.Opacity, padrao 60%,
        ate 100% = so o contorno);
      - fechado: o nosso icone Off;
      - aberto:  o nosso icone On, fundo `hover`, contorno `label` e a linha vermelha de 2 px abaixo
                 do icone, como a aba ativa;
      - modos do mobiliario (pegar, colocar, girar, desmontar, reparar): o nosso icone do modo, com o
        fundo de aberto.
    RESERVA: se faltar o nosso PNG de um botao, usa o icone "Off" do JOGO tingido (`label` fechado,
    `text` aberto); modo do mobiliario sem PNG fica com o do jogo, sem tinta.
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

-- botao -> nome do nosso PNG (sem _On/_Off); modo do mobiliario: campo do jogo -> PNG
SB.files = {
    invBtn = "Inventory", healthBtn = "Heart", craftingBtn = "Carpentry", buildBtn = "Build",
    movableBtn = "Furniture", searchBtn = "Search", zoneBtn = "AnimalZone", mapBtn = "Map",
    clientBtn = "Client_Icon", adminBtn = "Admin_Icon", warManagerBtn = "War",
}
SB.modeFiles = {
    movableIconPickup = "Furniture_Pickup", movableIconPlace = "Furniture_Place",
    movableIconRotate = "Furniture_Rotate", movableIconScrap = "Furniture_Disassemble",
    moveableIconRepair = "Furniture_Repair",
}
SB.DIR = "media/ui/RZUI/sidebar/"
SB.WIDTHS = { 48, 64, 80, 96, 128 }

local NEUTRAL = { r = 1, g = 1, b = 1, a = 1 }   -- rzui-lint: ok (tinta neutra = sem tinta)

--- Largura dos nossos PNGs que corresponde a da barra (pela textura vanilla da saude).
function SB.widthFor(self)
    local ref = self.heartIconOff
    local w = (ref and ref.getWidthOrig and ref:getWidthOrig()) or 48
    local best, diff = 48, math.huge
    for _, c in ipairs(SB.WIDTHS) do
        local d = math.abs(c - w)
        if d < diff then best, diff = c, d end
    end
    return best
end

--- Nossa textura `name` (ex.: "Heart_On") na largura da barra; nil se o PNG nao existir.
function SB.tex(self, name)
    local cache = rawget(self, "_rzuiSideTex")
    if not cache then
        cache = { w = SB.widthFor(self), t = {} }
        rawset(self, "_rzuiSideTex", cache)
    end
    local t = cache.t[name]
    if t == nil then
        t = getTexture(SB.DIR .. cache.w .. "/" .. name .. ".png") or false
        cache.t[name] = t
    end
    return t or nil
end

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
        end
        -- a imagem: o vanilla refaz a cada quadro; o mapa so recebe ao criar, entao devolvemos aqui
        if b and def.map and self[def.off] and b.image ~= self[def.off] then b:setImage(self[def.off]) end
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

--- Depois do prerender vanilla: troca a imagem (ou a tinta, na reserva) e pinta os fundos.
function SB.apply(self)
    for _, def in ipairs(SB.buttons) do
        local b = self[def.btn]
        if b and visible(b) then
            local st = SB.state(self, def, b)
            if st then
                saveOrig(b)
                local mine
                if st == "mode" then
                    for field, file in pairs(SB.modeFiles) do
                        if b.image == self[field] then mine = SB.tex(self, file); break end
                    end
                else
                    mine = SB.tex(self, SB.files[def.btn] .. (st == "on" and "_On" or "_Off"))
                end
                if mine then
                    if b.image ~= mine then b:setImage(mine) end
                    b.textureColor = NEUTRAL
                elseif st == "mode" then
                    b.textureColor = NEUTRAL                  -- modo sem PNG nosso: o do jogo, sem tinta
                else
                    -- reserva: icone Off do jogo tingido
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
