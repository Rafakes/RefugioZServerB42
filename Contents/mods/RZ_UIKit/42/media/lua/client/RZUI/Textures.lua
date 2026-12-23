--[[ RZUI/Textures.lua -----------------------------------------------------------------------

    Carrega e guarda as texturas do kit, sob demanda (nada de getTexture no carregamento do
    arquivo: a ordem de load dos mods nao importa).

    Textura ausente NAO e erro: devolve nil e quem desenha cai para retangulo reto. Um cliente
    que tenha o Lua mas nao os PNGs ve a interface quadrada, nunca uma janela quebrada.
]]

require "RZUI/Tokens"

RZUI.Tex = RZUI.Tex or {}
local Tex = RZUI.Tex

local CORNER_PATH = "media/ui/RZUI/corners/"
local cache = {}

local function load(path)
    local t = cache[path]
    if t == nil then
        t = getTexture(path) or false
        cache[path] = t
    end
    return t or nil
end

-- Cantos ja achados: corners[kind][radius][pos] = textura, ou false se nao existe. Cada caixa
-- arredondada pede ate 8 cantos por quadro; montar o caminho do arquivo (texto novo) em toda
-- chamada era boa parte do lixo de memoria das janelas.
local corners = {}

--- Canto arredondado. kind: "f" preenchimento | "o" contorno. pos: "tl" | "tr" | "bl" | "br".
function Tex.corner(kind, radius, pos)
    local byRadius = corners[kind]
    if not byRadius then
        byRadius = {}
        corners[kind] = byRadius
    end
    local byPos = byRadius[radius]
    if not byPos then
        byPos = {}
        byRadius[radius] = byPos
    end
    local t = byPos[pos]
    if t == nil then
        t = load(CORNER_PATH .. "c" .. radius .. "_" .. kind .. "_" .. pos .. ".png") or false
        byPos[pos] = t
    end
    return t or nil
end

--- Maior raio com textura que cabe em `maxR`, ou nil se nenhum (< menor raio gerado).
function Tex.fitRadius(maxR)
    local best
    for _, r in ipairs(RZUI.T.radii) do
        if r <= maxR then best = r end
    end
    return best
end

return Tex
