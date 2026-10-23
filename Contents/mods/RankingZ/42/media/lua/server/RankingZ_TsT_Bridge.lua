-- ============================================================
-- [WORKSHOP-SPLIT] Este arquivo inteiro depende do mod TsT (The Survival Triade).
-- Para a build "Ranking Z Lite" (sem TsT, para a Workshop publica) este arquivo e
-- removido por completo e os providers registrados aqui somem junto - as abas
-- "Fama" e "Missoes" deixam de ser oferecidas ao cliente automaticamente, e o
-- ranking composto "Top Jogadores" renormaliza os pesos sozinho.
--
-- Para gerar a versao Lite:
--   1. apagar ESTE arquivo;
--   2. remover "TheSurvivalTriadeQuest" da linha require= dos dois mod.info.
--
-- NAO adicionar logica de TsT em nenhum outro arquivo do mod. Se precisar de um
-- novo dado vindo do TsT, registre mais um provider AQUI.
-- ============================================================

if isClient() then return end

RankingZ = RankingZ or {}

-- Desliga a integracao sem apagar arquivo nenhum - util para testar como a
-- versao Lite se comporta antes de efetivamente forkar o mod.
RankingZ.TST_INTEGRATION_ENABLED = true

RankingZ.TsTBridge = {}

local function isTsTReady()
    return RankingZ.TST_INTEGRATION_ENABLED == true
        and TsT ~= nil
        and TsT.ProgressionManager ~= nil
        and type(TsT.ProgressionManager.getPlayerStore) == "function"
        and TsT.SCHEMA_ID ~= nil
end

-- ------------------------------------------------------------
-- Coleta
--
-- Lemos o player store do TsT diretamente (getPlayerStore() e API publica dele)
-- em vez de chamar TsT.ProgressionManager.getRankingGeral(). Dois motivos:
--
--   1. getRankingGeral() devolve apenas { username, fame } - sem steamId. Nosso
--      store de stats e indexado por "steam:<id>", entao usar o retorno dele
--      faria as linhas de fama e as de kills/horas nao casarem na mesma
--      identidade, quebrando o ranking composto.
--   2. Fama e contagem de missoes saem da MESMA varredura aqui, enquanto pelo
--      caminho do TsT seriam duas passadas (e getRankingGeral ainda dispara a
--      reconstrucao do ranking store dele).
--
-- O resultado e memoizado com o mesmo TTL do cache do servidor, entao 30
-- jogadores abrindo a janela juntos custam UMA varredura.
-- ------------------------------------------------------------

local cachedFame, cachedMissions, cachedAt = nil, nil, 0

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

local function countCompletedMissions(completed)
    if type(completed) ~= "table" then return 0 end
    local total = 0
    for _, done in pairs(completed) do
        if done == true then total = total + 1 end
    end
    return total
end

local function identityKeyForSnapshot(snapshot, storeKey)
    if snapshot.steamId and tostring(snapshot.steamId) ~= "" then
        return "steam:" .. tostring(snapshot.steamId)
    end
    if snapshot.usernameLower and tostring(snapshot.usernameLower) ~= "" then
        return "user:" .. tostring(snapshot.usernameLower)
    end
    return tostring(storeKey)
end

local function collect()
    local elapsed = nowMs() - cachedAt
    if cachedFame and cachedMissions and elapsed < (RankingZ.CACHE_TTL_MS or 10000) then
        return cachedFame, cachedMissions
    end

    local fame, missions = {}, {}
    if not isTsTReady() then
        cachedFame, cachedMissions, cachedAt = fame, missions, nowMs()
        return fame, missions
    end

    local okStore, store = pcall(function() return TsT.ProgressionManager.getPlayerStore() end)
    if not okStore or type(store) ~= "table" then
        cachedFame, cachedMissions, cachedAt = fame, missions, nowMs()
        return fame, missions
    end

    -- Uma pessoa migrada de servidor sem Steam mantem DUAS entradas no store
    -- ("user:<nome>" e "steam:<id>"). Colapsamos por username, preferindo a
    -- entrada com steamId - exatamente a precedencia que o proprio TsT usa -
    -- para nao listar o jogador duas vezes nem somar a fama dele em dobro.
    local best = {}
    for storeKey, snapshot in pairs(store) do
        if type(snapshot) == "table" and snapshot.schema == TsT.SCHEMA_ID then
            local dedupeKey = snapshot.usernameLower and tostring(snapshot.usernameLower) ~= ""
                and tostring(snapshot.usernameLower)
                or tostring(storeKey)
            local hasSteam = snapshot.steamId and tostring(snapshot.steamId) ~= ""
            local current = best[dedupeKey]
            if not current or (hasSteam and not current.hasSteam) then
                best[dedupeKey] = { snapshot = snapshot, storeKey = storeKey, hasSteam = hasSteam }
            end
        end
    end

    for _, chosen in pairs(best) do
        local snapshot = chosen.snapshot
        local key = identityKeyForSnapshot(snapshot, chosen.storeKey)
        local username = snapshot.username or snapshot.usernameLower or tostring(chosen.storeKey)

        local totalFame = 0
        local totalMissions = countCompletedMissions(
            snapshot.survivorProgress and snapshot.survivorProgress.completedMissions or nil)

        if type(snapshot.advancedProgress) == "table" then
            for _, pathData in pairs(snapshot.advancedProgress) do
                if type(pathData) == "table" then
                    totalFame = totalFame + (tonumber(pathData.fame) or 0)
                    totalMissions = totalMissions + countCompletedMissions(pathData.completedMissions)
                end
            end
        end

        fame[key] = { username = username, value = math.floor(totalFame) }
        missions[key] = { username = username, value = totalMissions }
    end

    cachedFame, cachedMissions, cachedAt = fame, missions, nowMs()
    return fame, missions
end

function RankingZ.TsTBridge.isAvailable()
    return isTsTReady()
end

-- ------------------------------------------------------------
-- Registro dos providers
-- ------------------------------------------------------------

if RankingZ.TST_INTEGRATION_ENABLED then
    RankingZ.registerProvider("fama_tst", function()
        local fame = collect()
        return fame
    end, RankingZ.TsTBridge.isAvailable)

    RankingZ.registerProvider("missoes_tst", function()
        local _, missions = collect()
        return missions
    end, RankingZ.TsTBridge.isAvailable)

    print("[RankingZ] RankingZ_TsT_Bridge.lua carregado (integracao TsT ativa).")
else
    print("[RankingZ] RankingZ_TsT_Bridge.lua carregado (integracao TsT DESLIGADA).")
end
