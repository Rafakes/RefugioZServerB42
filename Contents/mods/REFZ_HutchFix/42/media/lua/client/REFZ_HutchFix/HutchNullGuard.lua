--[[
    REFZ_HutchFix / HutchNullGuard.lua          Refugio Z - correcao do galinheiro

    PROBLEMA (bug do jogo base no 42.21.0, nao e conflito de mod)

        java.lang.NullPointerException: Cannot invoke
            "zombie.characters.animals.IsoAnimal.removeFromUpdateLists()" because "animal" is null
            at zombie.iso.objects.IsoHutch.removeFromWorld(IsoHutch.java:1095)
                 zombie.iso.IsoChunk.removeFromWorld
                 zombie.iso.IsoChunkMap.Up / Down / Left / Right
                 zombie.iso.IsoChunkMap.ProcessChunkPos
                 zombie.gameStates.IngameState.updateInternal

        Estoura quando o chunk que contem um galinheiro e descarregado. A grade de chunks
        fica no meio da troca, o IngameState morre e o jogador cai no menu principal.
        Para os jogadores isso aparece como "passei em tal lugar e o jogo voltou pro menu".

    CAUSA

        No multiplayer o cliente deixa valores nulos em hutch:getAnimalInside() toda vez que
        uma galinha que ele esta vendo troca de slot ou entra no ninho (NetworkPlayerAI.parse
        e AnimalUpdatePacket.parse). O update normal do galinheiro ignora esses buracos; o
        laco que o 42.21 adicionou no removeFromWorld nao ignora.

    O QUE ESTE MOD FAZ

        Para cada galinheiro carregado, um containsValue(nil) por frame. Quando da positivo,
        reconstroi o mapa sem os nulos MANTENDO AS CHAVES Integer DO JAVA: o
        transformIntoKahluaTable devolve cada chave como o mesmo objeto Integer, entao elas
        voltam intactas no put/putAll e nenhuma galinha perde o slot. Se qualquer conferencia
        falhar, o mapa e deixado exatamente como estava. Nada e enviado ao servidor.

    QUANDO

        OnTickEvenPaused roda no topo do IngameState.updateInternal, DEPOIS dos pacotes de
        rede do frame (GameWindow.logic, onde os nulos entram) e ANTES do ProcessChunkPos
        (o descarregamento que estoura). O OnTick comum seria tarde demais.
        Tambem em OnObjectAboutToBeRemoved, que dispara pouco antes do removeFromWorld
        quando o servidor manda remover um galinheiro.

    ESCOPO

        Client-side. Servidor dedicado nao carrega lua/client, por isso o mod precisa estar
        no Mods= do servidor: os jogadores baixam e rodam no cliente deles.
        E mitigacao, nao cura: o null-check que falta e do jogo base.

    CREDITO

        Metodo de reconstrucao do mapa: HutchNullGuard do WorldEssentials (foxyrayne),
        via o DOTD Hutch Null Fix (DOTD Team). Reimplementado aqui para o Refugio Z.

    DEBUG

        No console de debug: REFZ_HutchFix.status()
--]]

local TAG = "[REFZ_HutchFix] "

-- Só o cliente de MP cria os nulos. Em solo/host o mapa nunca fica furado.
if not isClient() then
    return
end

if not HutchDefinitions or not HutchDefinitions.hutchs then
    print(TAG .. "HutchDefinitions ausente nesta build, nada a fazer")
    return
end

REFZ_HutchFix = { repaired = 0, failures = 0 }
local M = REFZ_HutchFix

local tracked = {}  -- "x,y,z" -> { hutch, x, y, z }
local lastFailAt    -- nil até a primeira falha

local FAIL_LOG_INTERVAL = 60000  -- no máximo um log de falha por minuto

local function squareOf(obj)
    local sq = obj:getSquare()
    if not sq then
        return nil
    end
    return sq:getX(), sq:getY(), sq:getZ()
end

-- Só o galinheiro mestre guarda animais; as peças laterais (isSlave) não têm lista.
local function track(obj)
    if not instanceof(obj, "IsoHutch") or obj:isSlave() then
        return
    end
    local x, y, z = squareOf(obj)
    if x then
        tracked[x .. "," .. y .. "," .. z] = { obj, x, y, z }
    end
end

-- Reconstrói a lista de animais sem os nulos, preservando as chaves originais.
-- Qualquer inconsistência levanta erro e o mapa vivo fica intocado.
local function repair(hutch, at)
    local map = hutch:getAnimalInside()
    if not map or not map:containsValue(nil) then
        return
    end

    local backup = map:clone()
    local clean = map:clone()
    clean:clear()

    local kept = 0
    for key, animal in pairs(transformIntoKahluaTable(backup)) do
        -- Se a chave virou um Double do Lua, ela não casa com nenhum slot: aborta.
        if backup:get(key) ~= animal then
            error("chave nao sobreviveu a conversao, mapa deixado como estava")
        end
        clean:put(key, animal)
        kept = kept + 1
    end

    if clean:containsValue(nil) or clean:size() ~= kept or kept >= backup:size() then
        error("mapa reconstruido nao fecha a conta, mapa deixado como estava")
    end

    map:clear()
    map:putAll(clean)

    M.repaired = M.repaired + 1
    print(TAG .. "limpou " .. (backup:size() - kept) .. " nulo(s) do galinheiro em " .. at
        .. ", " .. kept .. " animal(is) preservado(s) (" .. M.repaired .. " nesta sessao)")
end

-- Uma falha em um galinheiro nunca interrompe os outros.
local function safeRepair(hutch, at)
    local ok, err = pcall(repair, hutch, at)
    if ok then
        return
    end
    M.failures = M.failures + 1
    local now = getTimestampMs()
    if not lastFailAt or now - lastFailAt >= FAIL_LOG_INTERVAL then
        lastFailAt = now
        print(TAG .. "FALHOU em " .. at .. " (log no maximo 1x por minuto, os outros galinheiros"
            .. " seguem cobertos): " .. tostring(err))
    end
end

local function sweep()
    local stale
    for key, entry in pairs(tracked) do
        if getSquare(entry[2], entry[3], entry[4]) == nil then
            stale = stale or {}
            stale[#stale + 1] = key
        else
            safeRepair(entry[1], key)
        end
    end
    if stale then
        for i = 1, #stale do
            tracked[stale[i]] = nil
        end
    end
end

local function onAboutToBeRemoved(obj)
    if not instanceof(obj, "IsoHutch") or obj:isSlave() then
        return
    end
    local x, y, z = squareOf(obj)
    safeRepair(obj, x and (x .. "," .. y .. "," .. z) or "?")
end

function M.status()
    local n = 0
    for key in pairs(tracked) do
        n = n + 1
        print(TAG .. "acompanhando galinheiro em " .. key)
    end
    print(TAG .. n .. " galinheiro(s) acompanhado(s), " .. M.repaired .. " reparo(s) e "
        .. M.failures .. " falha(s) nesta sessao")
end

-- Pega os sprites de todo tipo de galinheiro definido no jogo. O Java faz o casamento de
-- sprite ao carregar o chunk, então este Lua só roda nos tiles que são galinheiro.
local sprites = {}
local function addSprite(s)
    if s then
        sprites[s] = true
    end
end

for _, def in pairs(HutchDefinitions.hutchs) do
    addSprite(def.baseSprite)
    for _, t in ipairs(def.extraSprites or {}) do
        addSprite(t.sprite)
        addSprite(t.spriteOpen)
    end
    for _, t in ipairs(def.eggHatchDoors or {}) do
        addSprite(t.sprite)
        addSprite(t.closedSprite)
    end
end

local watched = 0
for s in pairs(sprites) do
    MapObjects.OnLoadWithSprite(s, track, 1)
    watched = watched + 1
end

Events.OnObjectAdded.Add(track)
Events.OnObjectAboutToBeRemoved.Add(onAboutToBeRemoved)
Events.OnTickEvenPaused.Add(sweep)

print(TAG .. "ativo: " .. watched .. " sprite(s) de galinheiro vigiado(s)")
