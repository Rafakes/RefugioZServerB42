--[[ RZUI/Art.lua ---------------------------------------------------------------------------

    Ilustracoes coloridas do kit (arte grande, diferente dos glifos de RZUI.Icons): recompensas,
    beneficios, veiculos, fundos, brasoes e banners. Geradas por .claude/skills/refugioz-ui/scripts/gen_ui_art.py
    em media/ui/RZUI/art/<pasta>/<nome>.png.

    Uso:
        RZUI.Art.draw(ui, "rewards/dinheiro", x, y, 56)             -- quadrada, lado 56
        RZUI.Art.draw(ui, "banners/ruinas_entardecer", x, y, w, h)  -- retangular
        local tex = RZUI.Art.get("emblems/temporada")               -- textura (ou nil)
        local name = RZUI.Art.forItem("Base.Crowbar")               -- "rewards/pe_de_cabra" (ou nil)
        local name = RZUI.Art.forVoucher(250)                       -- "rewards/voucher_200"
        local name = RZUI.Art.forPlace(1)                           -- "trophies/ouro"

    Ilustracao ausente (nome errado ou PNG faltando) = nada e desenhado e draw devolve false.
    Nunca erro: quem usa cai no proprio fallback (icone do item, glifo do kit).

    Diferente dos icones, a arte ja tem cor: `tint` (0-1) so escurece (ex.: 0.55 = resgatado/apagado).
    Banners tem 4:1 e somem para a esquerda (alfa): desenhe encostado a direita do cabecalho.

    Para uma ilustracao nova: funcao em gen_ui_art.py + entrada em ART de la + nome em
    `Art.names` abaixo + rodar o script (o teste offline confere os PNGs).
]]

require "RZUI/Tokens"

RZUI.Art = RZUI.Art or {}
local A = RZUI.Art

-- Mantenha em sincronia com ART de gen_ui_art.py (o teste offline confere).
A.names = {
    -- recompensas (128x128)
    "rewards/dinheiro", "rewards/feijao", "rewards/pe_de_cabra", "rewards/machado",
    "rewards/atadura", "rewards/agua", "rewards/pregos", "rewards/kit_curativos",
    "rewards/kit_piloto", "rewards/presente", "rewards/veiculo", "rewards/bau",
    "rewards/voucher_100", "rewards/voucher_200", "rewards/voucher_300",
    -- beneficios / vantagens (128x128)
    "benefits/apoiador", "benefits/zpoints", "benefits/safehouse", "benefits/veiculo",
    -- veiculos (128x128): protegido (escudo+cadeado), garagem com vagas, chave alugada, titulo, vaga vazia
    "vehicles/protegido", "vehicles/garagem", "vehicles/chave", "vehicles/titulo", "vehicles/vaga_vazia",
    -- fundos: retrato do personagem (128x256)
    "backgrounds/retrato",
    -- trofeus (128x128): taca de ouro / prata / bronze (podio, premiacao)
    "trophies/ouro", "trophies/prata", "trophies/bronze",
    -- brasoes (128x128): temporada, faccoes (escudo + bandeiras), megafone (anuncio), carta (caixa de entrada)
    "emblems/temporada", "emblems/faccoes", "emblems/megafone", "emblems/carta",
    -- banners (1024x256)
    "banners/ruinas_entardecer",
}

local PATH = "media/ui/RZUI/art/"
local cache = {}

--- Textura da ilustracao `name` ("pasta/nome", sem .png), ou nil.
function A.get(name)
    if not name or name == "" then return nil end
    local t = cache[name]
    if t == nil then
        t = getTexture(PATH .. name .. ".png") or false
        cache[name] = t
    end
    return t or nil
end

--- Desenha em (x, y) com largura w e altura h (h omitido = quadrada). alpha e tint opcionais.
--- Devolve true se desenhou.
function A.draw(ui, name, x, y, w, h, alpha, tint)
    local tex = A.get(name)
    if not tex then return false end
    local k = tint or 1
    ui:drawTextureScaled(tex, x, y, w, h or w, alpha or 1, k, k, k)
    return true
end

-- Item do jogo -> ilustracao. Mods podem acrescentar: RZUI.Art.items["Base.X"] = "rewards/y".
A.items = A.items or {
    ["Base.Money"] = "rewards/dinheiro",
    ["Base.TinnedBeans"] = "rewards/feijao",
    ["Base.Bandage"] = "rewards/atadura",
    ["Base.WaterBottle"] = "rewards/agua",
    ["Base.WaterBottleFull"] = "rewards/agua",
    ["Base.NailsBox"] = "rewards/pregos",
    ["Base.Crowbar"] = "rewards/pe_de_cabra",
    ["Base.Axe"] = "rewards/machado",
    ["Base.FirstAidKit"] = "rewards/kit_curativos",
}

--- Nome da ilustracao para um item (fullType), ou nil.
function A.forItem(fullType)
    return fullType and A.items[fullType] or nil
end

--- Taca do lugar (1 = ouro, 2 = prata, 3 = bronze), ou nil para outros lugares.
local PLACES = { "trophies/ouro", "trophies/prata", "trophies/bronze" }
function A.forPlace(pos)
    return PLACES[tonumber(pos) or 0]
end

--- Vale de zPoints: prata < 200, dourado >= 200, dourado com brilho >= 300 (ou `special`).
function A.forVoucher(points, special)
    points = tonumber(points) or 0
    if special or points >= 300 then return "rewards/voucher_300" end
    return points >= 200 and "rewards/voucher_200" or "rewards/voucher_100"
end

return A
