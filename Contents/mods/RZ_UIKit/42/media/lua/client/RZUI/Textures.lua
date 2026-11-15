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

--- Canto arredondado. kind: "f" preenchimento | "o" contorno. pos: "tl" | "tr" | "bl" | "br".
function Tex.corner(kind, radius, pos)
    return load(CORNER_PATH .. "c" .. radius .. "_" .. kind .. "_" .. pos .. ".png")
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
