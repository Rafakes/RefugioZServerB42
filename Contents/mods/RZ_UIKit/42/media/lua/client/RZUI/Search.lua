--[[ RZUI/Search.lua -----------------------------------------------------------------------

    Busca de texto, funcoes PURAS (sem UI), usadas pela barra de busca do inventario/loot e
    reutilizaveis por qualquer lista do servidor:

        local terms = RZUI.Search.parse("cartao cid")            -- nil se vazio
        if RZUI.Search.matches(terms, "Cartão de Cidadão", "Literatura") then ... end

    Regras: sem diferenciar maiusculas/minusculas e SEM acentos ("cartao" acha "Cartão"); varios
    termos separados por espaco = TODOS precisam aparecer (em qualquer ordem) no nome OU na
    categoria. Os textos de grupo do inventario vem com prefixo ("equipped:", "hotbar:", "keyring:")
    que e ignorado.
]]

RZUI = RZUI or {}
RZUI.Search = RZUI.Search or {}
local S = RZUI.Search

-- Letras acentuadas UTF-8 de 2 bytes (lead byte 195). Maiusculas: 128-159; minusculas: +32.
local BASE = {
    [128] = "a", [129] = "a", [130] = "a", [131] = "a", [132] = "a", [133] = "a",
    [135] = "c",
    [136] = "e", [137] = "e", [138] = "e", [139] = "e",
    [140] = "i", [141] = "i", [142] = "i", [143] = "i",
    [145] = "n",
    [146] = "o", [147] = "o", [148] = "o", [149] = "o", [150] = "o",
    [153] = "u", [154] = "u", [155] = "u", [156] = "u",
}

--- minusculas e sem acento (so as letras latinas acentuadas mais comuns; o resto passa intacto).
function S.normalize(str)
    str = tostring(str or "")
    str = str:gsub("\195([\128-\191])", function(c)
        local b = c:byte()
        local letter = BASE[b] or (b >= 160 and BASE[b - 32]) or nil
        if letter then return letter end
        return "\195" .. c
    end)
    return str:lower()
end

--- Quebra a consulta em termos normalizados. Devolve nil se nao houver termo (busca vazia).
function S.parse(query)
    query = S.normalize(query)
    local terms = {}
    for word in query:gmatch("%S+") do
        terms[#terms + 1] = word
    end
    if #terms == 0 then return nil end
    return terms
end

--- Tira o prefixo de estado que o inventario poe no nome do grupo.
function S.stripPrefix(name)
    name = tostring(name or "")
    name = name:gsub("^equipped:", ""):gsub("^hotbar:", ""):gsub("^keyring:", "")
    return name
end

--- true se TODOS os termos aparecem em (nome + " " + categoria). terms nil = tudo passa.
function S.matches(terms, name, category)
    if not terms then return true end
    local hay = S.normalize(S.stripPrefix(name)) .. " " .. S.normalize(category or "")
    for _, t in ipairs(terms) do
        if not hay:find(t, 1, true) then return false end
    end
    return true
end

--- Filtra `list` (tabela de grupos do inventario: { name =, cat = }) devolvendo uma lista nova.
function S.filterGroups(terms, list)
    if not terms then return list end
    local out = {}
    for _, g in ipairs(list) do
        if S.matches(terms, g.name, g.cat) then out[#out + 1] = g end
    end
    return out
end

return S
