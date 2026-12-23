-- REFZ09_FixKI5 :: ForcedSpawns.lua
--
-- O damnlib (server/DAMN_Spawns.lua) guarda uma lista curta de posicoes com veiculo fixo e, para CADA
-- quadrado que o servidor carrega (uns 10 mil por segundo com 25+ jogadores), monta a chave "x_y" em
-- texto para ver se ha veiculo ali.
--
-- Aqui as mesmas posicoes ficam agrupadas por chunk e a conferencia e uma vez por chunk (LoadChunk,
-- disparado depois de todos os quadrados dele). Quem decide e cria o veiculo continua sendo o
-- checkSquare original, chamado so nos quadrados da lista: sorteio, listas de mapas/mods, opcao de
-- sandbox e registro no ModData nao mudam.
--
-- O evento do damnlib chama DAMN.Spawns:checkSquare(...) pela tabela global, entao basta trocar o campo;
-- nenhum arquivo do damnlib e alterado.

if isClient() then return end

require "DAMN_Spawns"

local Spawns = DAMN and DAMN.Spawns
if not Spawns or Spawns.refzPorChunk then return end
if type(Spawns.checkSquare) ~= "function" or type(Spawns.addInternal) ~= "function"
    or type(Spawns.byLocation) ~= "table" then
    print("[REFZ09_FixKI5] DAMN_Spawns mudou: veiculos fixos seguem com a rotina original do damnlib")
    return
end
Spawns.refzPorChunk = true

local TAM_CHUNK = 8
local checkSquare = Spawns.checkSquare
local addInternal = Spawns.addInternal

local indice = nil      -- chunk -> posicoes (nil = refazer)
local total = 0

local function chaveChunk(cx, cy)
    return cx * 100000 + cy
end

local function montarIndice()
    indice, total = {}, 0
    for xy in pairs(Spawns.byLocation) do
        local x, y = string.match(xy, "^(%d+)_(%d+)$")
        x, y = tonumber(x), tonumber(y)
        if x and y then
            local ck = chaveChunk(math.floor(x / TAM_CHUNK), math.floor(y / TAM_CHUNK))
            local lista = indice[ck]
            if not lista then
                lista = {}
                indice[ck] = lista
            end
            lista[#lista + 1] = { x = x, y = y }
            total = total + 1
        end
    end
end

local function algumQuadrado(chunk)
    local sq = chunk:getGridSquare(0, 0, 0)
    if sq then return sq end
    for z = chunk:getMinLevel(), chunk:getMaxLevel() do
        for x = 0, TAM_CHUNK - 1 do
            for y = 0, TAM_CHUNK - 1 do
                sq = chunk:getGridSquare(x, y, z)
                if sq then return sq end
            end
        end
    end
    return nil
end

local function onLoadChunk(chunk)
    if not indice then montarIndice() end
    if total == 0 then return end
    local primeiro = algumQuadrado(chunk)
    if not primeiro then return end
    local cx = math.floor(primeiro:getX() / TAM_CHUNK)
    local cy = math.floor(primeiro:getY() / TAM_CHUNK)
    local lista = indice[chaveChunk(cx, cy)]
    if not lista then return end
    for i = 1, #lista do
        local lx, ly = lista[i].x - cx * TAM_CHUNK, lista[i].y - cy * TAM_CHUNK
        for z = chunk:getMinLevel(), chunk:getMaxLevel() do
            local sq = chunk:getGridSquare(lx, ly, z)
            if sq then checkSquare(Spawns, sq) end
        end
    end
end

-- posicao registrada depois do primeiro chunk: refaz o indice
function Spawns:addInternal(fullScriptName, x, y, options)
    indice = nil
    return addInternal(self, fullScriptName, x, y, options)
end

-- o evento por quadrado do damnlib passa a nao fazer nada
function Spawns:checkSquare()
    return true
end

-- mesmo momento em que o damnlib liga o evento dele (precisa do ModData global)
Events.OnInitGlobalModData.Add(function()
    indice = nil
    Events.LoadChunk.Remove(onLoadChunk)
    Events.LoadChunk.Add(onLoadChunk)
end)
