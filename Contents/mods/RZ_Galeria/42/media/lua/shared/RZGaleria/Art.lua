--[[ RZ_Galeria - formato do desenho (PURO: nao usa nada do jogo) ------------------------------------

    Usado pelo cliente (janela de pintura) e, a partir da etapa 2, pelo servidor (validacao) e pelo
    script externo (tools/), que le o mesmo formato.

    Desenho na memoria:  { w = 32, h = 32, pal = 1, px = { 1, 1, 5, ... } }   (w*h indices de cor)
    Desenho em texto:    px = "a5bc3..."  (RLE)

    RLE: cada trecho e UMA LETRA (a cor) seguida da QUANTIDADE em decimal; quantidade 1 e omitida.
      cor 1..26  -> 'a'..'z'
      cor 27..52 -> 'A'..'Z'
    Exemplo: "a5bc3" = cor 1 x5, cor 2 x1, cor 3 x3. Linha a linha, da esquerda para a direita,
    de cima para baixo. Pior caso de uma tela 32x32: 1024 letras (cada pixel diferente do vizinho).

    Lua do jogo = Kahlua (~5.1): ver b42-pitfalls.md da skill refugioz-ui (recursos que nao existem).
]]

RZGaleria = RZGaleria or {}
RZGaleria.Art = RZGaleria.Art or {}
local A = RZGaleria.Art

A.VERSION = 1
A.SIZES = { 32 }            -- telas quadradas permitidas (w = h)
A.DEFAULT_SIZE = 32
A.MAX_TITLE = 40            -- caracteres (nao bytes)
A.MAX_PX_LEN = 4096         -- bytes do RLE; acima disso o desenho e recusado
A.MAX_COLORS = 52           -- limite do RLE (a-z, A-Z)
A.CANVAS = 1                -- indice da cor da tela (borracha e "limpar")

-- Paletas fixas, em 0-255 (o site e o script externo usam os mesmos numeros).
-- Sao cores de TINTA (conteudo do desenho), nao cores de interface: nao passam pelos tokens.
A.PALETTES = {
    [1] = {
        id = 1,
        name = "Tinta 16",
        colors = {
            { 238, 232, 214 },  --  1 tela (fundo)
            {  28,  26,  30 },  --  2 preto
            {  86,  84,  92 },  --  3 cinza escuro
            { 164, 162, 168 },  --  4 cinza claro
            { 178,  40,  42 },  --  5 vermelho
            { 222, 118,  40 },  --  6 laranja
            { 236, 196,  64 },  --  7 amarelo
            { 120, 178,  74 },  --  8 verde claro
            {  46,  98,  58 },  --  9 verde escuro
            {  72, 168, 176 },  -- 10 ciano
            {  52,  96, 170 },  -- 11 azul
            {  34,  44,  92 },  -- 12 azul escuro
            { 110,  64, 140 },  -- 13 roxo
            { 220, 130, 150 },  -- 14 rosa
            { 112,  70,  42 },  -- 15 marrom
            { 222, 176, 132 },  -- 16 bege
        },
    },
}
A.DEFAULT_PALETTE = 1

function A.palette(id)
    return A.PALETTES[tonumber(id) or A.DEFAULT_PALETTE]
end

function A.sizeAllowed(w, h)
    if w ~= h then return false end
    for i = 1, #A.SIZES do
        if A.SIZES[i] == w then return true end
    end
    return false
end

-- Letras do RLE -------------------------------------------------------------------------------------

local BYTE_a, BYTE_z, BYTE_A, BYTE_Z = string.byte("a"), string.byte("z"), string.byte("A"), string.byte("Z")

function A.colorChar(idx)
    if idx >= 1 and idx <= 26 then return string.char(BYTE_a + idx - 1) end
    if idx >= 27 and idx <= 52 then return string.char(BYTE_A + idx - 27) end
    return nil
end

function A.charColor(ch)
    local b = string.byte(ch)
    if not b then return nil end
    if b >= BYTE_a and b <= BYTE_z then return b - BYTE_a + 1 end
    if b >= BYTE_A and b <= BYTE_Z then return b - BYTE_A + 27 end
    return nil
end

-- Tela em branco ------------------------------------------------------------------------------------

function A.blank(w, h, pal)
    w = w or A.DEFAULT_SIZE
    h = h or w
    local px = {}
    for i = 1, w * h do px[i] = A.CANVAS end
    return { w = w, h = h, pal = pal or A.DEFAULT_PALETTE, px = px }
end

function A.copyPixels(px)
    local out = {}
    for i = 1, #px do out[i] = px[i] end
    return out
end

-- RLE -------------------------------------------------------------------------------------------------

--- px (lista de indices) -> texto RLE.
function A.encode(px)
    local parts = {}
    local n = #px
    local i = 1
    while i <= n do
        local c = px[i]
        local j = i + 1
        while j <= n and px[j] == c do j = j + 1 end
        local run = j - i
        local ch = A.colorChar(c) or "a"
        parts[#parts + 1] = run > 1 and (ch .. run) or ch
        i = j
    end
    return table.concat(parts)
end

--- Texto RLE -> px. `n` = quantidade exata de pixels (w*h); `ncolors` = cores da paleta.
--- Devolve px ou nil, motivo.
function A.decode(s, n, ncolors)
    if type(s) ~= "string" then return nil, "px_tipo" end
    if #s == 0 then return nil, "px_vazio" end
    if #s > A.MAX_PX_LEN then return nil, "px_grande" end
    ncolors = ncolors or A.MAX_COLORS
    local px = {}
    local count = 0
    local pos = 1
    local len = #s
    while pos <= len do
        local c = A.charColor(string.sub(s, pos, pos))
        if not c then return nil, "px_letra" end
        if c > ncolors then return nil, "px_cor" end
        pos = pos + 1
        local d0 = pos
        while pos <= len do
            local b = string.byte(s, pos)
            if b < 48 or b > 57 then break end
            pos = pos + 1
        end
        local run = 1
        if pos > d0 then
            if string.sub(s, d0, d0) == "0" then return nil, "px_zero" end
            if pos - d0 > 5 then return nil, "px_trecho" end
            run = tonumber(string.sub(s, d0, pos - 1))
        end
        if count + run > n then return nil, "px_sobra" end
        for k = count + 1, count + run do px[k] = c end
        count = count + run
    end
    if count ~= n then return nil, "px_falta" end
    return px
end

-- Hash (detectar copia/alteracao; NAO e criptografico) ------------------------------------------------

local function hex8(v)
    local digits = "0123456789abcdef"
    local out = {}
    for i = 8, 1, -1 do
        local d = v % 16
        out[i] = string.sub(digits, d + 1, d + 1)
        v = math.floor(v / 16)
    end
    return table.concat(out)
end

--- djb2 de 32 bits sobre "w|h|pal|px". Mesmo resultado em Lua, Python e JS:
---   h = 5381; para cada byte: h = (h * 33 + byte) mod 2^32
function A.hash(w, h, pal, pxText)
    local s = tostring(w) .. "|" .. tostring(h) .. "|" .. tostring(pal) .. "|" .. tostring(pxText)
    local v = 5381
    for i = 1, #s do
        v = (v * 33 + string.byte(s, i)) % 4294967296
    end
    return hex8(v)
end

-- Titulo ----------------------------------------------------------------------------------------------

--- Limpa o titulo: tira caracteres de controle, junta espacos, apara e corta em MAX_TITLE caracteres
--- (sem partir caractere UTF-8).
function A.cleanTitle(s)
    s = tostring(s or "")
    s = string.gsub(s, "%c", " ")
    s = string.gsub(s, "%s+", " ")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    local chars = 0
    local cut = #s
    for i = 1, #s do
        local b = string.byte(s, i)
        if b < 128 or b >= 192 then           -- inicio de caractere
            chars = chars + 1
            if chars > A.MAX_TITLE then
                cut = i - 1
                break
            end
        end
    end
    s = string.sub(s, 1, cut)
    s = string.gsub(s, "%s+$", "")
    return s
end

-- Validacao (o servidor usa esta mesma funcao na etapa 2) ---------------------------------------------

--- t = { w, h, pal, px (texto), titulo }. Devolve { w, h, pal, px, pixels, titulo, hash } ou nil, motivo.
function A.validate(t)
    if type(t) ~= "table" then return nil, "tipo" end
    local w, h, pal = tonumber(t.w), tonumber(t.h), tonumber(t.pal)
    if not w or not h or not A.sizeAllowed(w, h) then return nil, "tamanho" end
    local palette = pal and A.PALETTES[pal]
    if not palette then return nil, "paleta" end
    local pixels, err = A.decode(t.px, w * h, #palette.colors)
    if not pixels then return nil, err end
    local px = A.encode(pixels)                 -- forma canonica (junta trechos partidos)
    return {
        w = w, h = h, pal = pal, px = px, pixels = pixels,
        titulo = A.cleanTitle(t.titulo),
        hash = A.hash(w, h, pal, px),
    }
end

return A
