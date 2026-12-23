-- REFZ_GERAL - Manutencao do save (fase 1)
--
-- Roda sozinho quando o servidor sobe. Nao muda gameplay: so tira do save
-- dados que o jogo nunca mais le.
--
-- 1) RV interior (modPROJECTRVInterior.Players)
--    O mod de RV cria um id aleatorio por jogador a cada entrada e nunca apaga
--    a entrada velha (36 mil entradas para ~1.600 jogadores em 2026-12).
--    - Toda inicializacao: apaga entradas sem ActualRoom (jogador ja saiu do
--      RV; o mod so le essa entrada para sair, e ela nao tem mais sala).
--    - Uma vez so (rvLimpezaV1): apaga entradas "dentro da sala" que nenhum
--      personagem referencia (lista RV_MANTER tirada do players.db do backup).
--      Se alguem estiver mesmo dentro de um RV sem entrada, o proprio mod
--      recupera pela posicao ao sair (recoverPlayerFromInterior).
--
-- 2) Farming (gos_farming.bin)
--    Plantas no estado "destroyed" sao so restos. O vanilla ja as remove
--    depois de 30 dias, mas so se a area estiver carregada, entao em areas
--    que ninguem visita elas ficam para sempre (15 mil em 2026-12) e entram
--    no loop do farming a cada 10 minutos de jogo.
--    - Area carregada: remove a planta como o vanilla faz.
--    - Area nao carregada: tira do sistema de farming e guarda a posicao;
--      quando a area carregar, remove o resto do chao no tick seguinte.

if isClient() then return end

local LIMPAR_RV = true
local LIMPAR_FARMING = true

local MD_KEY = "REFZ_Manutencao"
local RV_KEY = "modPROJECTRVInterior"

-- ids de RV que algum personagem ainda tem no modData (players.db, backup 2026-12-17)
local RV_MANTER = {
    ["61245654"] = true, ["90250824"] = true, ["16401603"] = true, ["96684549"] = true,
    ["94349791"] = true, ["68915637"] = true, ["21963498"] = true, ["77047918"] = true,
    ["34822716"] = true, ["15256170"] = true, ["53898903"] = true, ["76921083"] = true,
    ["43023068"] = true, ["48074820"] = true, ["15146155"] = true, ["36541198"] = true,
    ["12110822"] = true, ["18214578"] = true, ["45002575"] = true, ["45448486"] = true,
    ["65165005"] = true, ["76323555"] = true,
}

local function log(msg)
    print("[REFZ_GERAL][Manutencao] " .. tostring(msg))
end

local function getEstado()
    local md = ModData.getOrCreate(MD_KEY)
    md.farmPendentes = md.farmPendentes or {}
    return md
end

-- ---------------------------------------------------------------- RV

local function limparRV()
    if not LIMPAR_RV then return end
    local rv = ModData.exists(RV_KEY) and ModData.get(RV_KEY) or nil
    if not rv or type(rv.Players) ~= "table" then return end

    local estado = getEstado()
    local primeiraVez = not estado.rvLimpezaV1

    local apagar, total = {}, 0
    for id, info in pairs(rv.Players) do
        total = total + 1
        local semSala = type(info) ~= "table" or info.ActualRoom == nil
        if semSala then
            apagar[#apagar + 1] = id
        elseif primeiraVez and not RV_MANTER[tostring(id)] then
            apagar[#apagar + 1] = id
        end
    end
    for i = 1, #apagar do
        rv.Players[apagar[i]] = nil
    end

    estado.rvLimpezaV1 = true
    log("RV interior: " .. #apagar .. " de " .. total .. " entradas removidas"
        .. (primeiraVez and " (limpeza inicial)" or ""))
end

Events.OnInitGlobalModData.Add(limparRV)

-- ---------------------------------------------------------------- Farming

local function chave(x, y, z)
    return ((z or 0) * 100000 + x) * 100000 + y
end

local farmingFeito = false
-- farmPendentes agrupado por chunk (nil = refazer) e quantas posicoes faltam
local indice = nil
local pendentes = 0
-- quadrados carregados com resto de planta a remover no proximo tick
local fila = {}

-- Antes do OnServerStarted a rede ainda nao existe: o removeLuaObject do jogo
-- tenta avisar os clientes e da NullPointerException (udpEngine nulo) a cada
-- planta. Sem ninguem conectado nao ha quem avisar; quem entrar depois ja
-- recebe o sistema sem a planta.
local servidorPronto = false
Events.OnServerStarted.Add(function() servidorPronto = true end)

local function tirarDoSistema(sys, obj)
    if servidorPronto then
        sys:removeLuaObject(obj)
        return
    end
    if obj.aboutToRemoveFromSystem then obj:aboutToRemoveFromSystem() end
    sys.system:removeObject(obj.globalObject)
end

local function limparFarming()
    if farmingFeito or not LIMPAR_FARMING then return end
    local sys = SFarmingSystem and SFarmingSystem.instance
    if not sys then return end
    farmingFeito = true

    local alvos = {}
    for i = 1, sys:getLuaObjectCount() do
        local obj = sys:getLuaObjectByIndex(i)
        if obj and obj.state == "destroyed" then alvos[#alvos + 1] = obj end
    end
    local total = sys:getLuaObjectCount()

    local pend = getEstado().farmPendentes
    local noChao, guardadas = 0, 0
    for i = 1, #alvos do
        local obj = alvos[i]
        local sq = obj:getSquare()
        if sq then
            obj:removeObject()
            noChao = noChao + 1
        else
            pend[chave(obj.x, obj.y, obj.z)] = true
            guardadas = guardadas + 1
        end
        -- se nao havia objeto no chao, o removeObject nao tira do sistema
        if sys:getLuaObjectAt(obj.x, obj.y, obj.z) then
            tirarDoSistema(sys, obj)
        end
    end

    indice = nil
    log("Farming: " .. #alvos .. " de " .. total .. " plantas destruidas removidas ("
        .. noChao .. " em area carregada, " .. guardadas .. " ficam para quando a area carregar)")
end

Events.OnInitGlobalModData.Add(function() indice = nil end)
Events.OnSGlobalObjectSystemInit.Add(limparFarming)
-- reserva: se o sistema de farming ainda nao existia no init
Events.EveryOneMinute.Add(limparFarming)

-- restos de plantas em areas que carregaram depois da limpeza
--
-- LoadGridsquare dispara para cada quadrado que o servidor carrega (milhares por segundo). Aqui a
-- conferencia e uma vez por chunk (LoadChunk, disparado depois de todos os quadrados dele) e as
-- posicoes pendentes ficam agrupadas por chunk.
local TAM_CHUNK = 8

local function chaveChunk(cx, cy)
    return cx * 100000 + cy
end

local function montarIndice()
    indice, pendentes = {}, 0
    for k in pairs(getEstado().farmPendentes) do
        -- desfaz chave(x, y, z)
        local zx = math.floor(k / 100000)
        local y = k - zx * 100000
        local z = math.floor(zx / 100000)
        local x = zx - z * 100000
        local ck = chaveChunk(math.floor(x / TAM_CHUNK), math.floor(y / TAM_CHUNK))
        local lista = indice[ck]
        if not lista then
            lista = {}
            indice[ck] = lista
        end
        lista[#lista + 1] = { k = k, x = x, y = y, z = z }
        pendentes = pendentes + 1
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

Events.LoadChunk.Add(function(chunk)
    if not indice then montarIndice() end
    if pendentes == 0 then return end
    local primeiro = algumQuadrado(chunk)
    if not primeiro then return end
    local cx = math.floor(primeiro:getX() / TAM_CHUNK)
    local cy = math.floor(primeiro:getY() / TAM_CHUNK)
    local ck = chaveChunk(cx, cy)
    local lista = indice[ck]
    if not lista then return end

    local pend = getEstado().farmPendentes
    local resto = {}
    for i = 1, #lista do
        local p = lista[i]
        local sq = chunk:getGridSquare(p.x - cx * TAM_CHUNK, p.y - cy * TAM_CHUNK, p.z)
        if sq then
            pend[p.k] = nil
            pendentes = pendentes - 1
            fila[#fila + 1] = sq
        else
            resto[#resto + 1] = p
        end
    end
    indice[ck] = #resto > 0 and resto or nil
end)

Events.OnTick.Add(function()
    if #fila == 0 then return end
    local lote = fila
    fila = {}
    for i = 1, #lote do
        local sq = lote[i]
        local objs = sq:getObjects()
        for j = objs:size() - 1, 0, -1 do
            local o = objs:get(j)
            if o:hasModData() then
                local md = o:getModData()
                if md.state == "destroyed" and md.nbOfGrow and md.health then
                    sq:transmitRemoveItemFromSquare(o)
                end
            end
        end
    end
end)
