-- ============================================================
-- RankingZ_Local_Bridge.lua - "Comercio" tab, fed by Survivor Shop
-- Mod: Ranking Z | Build 42
--
-- [WORKSHOP-SPLIT] This whole file depends on Survivor Shop. Same rule as the
-- TsT and NPCZ bridges: delete this file and the "comercio" tab disappears by
-- itself.
--
-- What it counts: money each seller received (without the shop's fee), from
-- two Survivor Shop sources added together:
--  * the main market (listings, filled orders, vehicles, animals...): the
--    per-player "soldNet" kept by SurvivorShopStatsServer in the
--    "SurvivorShop_Stats" ModData;
--  * the player shops of the "Comercio Local":
--    SurvivorShopLocalServer.statsTable() revenue (those sales do not go
--    through SurvivorShopStats, so there is no double count).
-- Never resets.
--
-- Soft dependency: no require= in mod.info; everything is asked at runtime.
-- ============================================================

if isClient() then return end

RankingZ = RankingZ or {}
RankingZ.LocalBridge = {}

local STATS_MODDATA = "SurvivorShop_Stats"

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

local function localServer()
    local S = SurvivorShopLocalServer
    if S and type(S.statsTable) == "function" then return S end
    return nil
end

local function localEnabled()
    if not localServer() then return false end
    local Loc = SurvivorShopLocal
    if Loc and type(Loc.enabled) == "function" then
        local ok, on = pcall(Loc.enabled)
        return ok and on == true
    end
    return true
end

local function marketLoaded()
    return type(SurvivorShop) == "table" and type(SurvivorShop.Stats) == "table"
end

-- Read-only: never creates the ModData (that is Survivor Shop's job).
local function marketPlayers()
    if not marketLoaded() or not ModData then return nil end
    local key = SurvivorShop.MODDATA_STATS or STATS_MODDATA
    if ModData.exists and not ModData.exists(key) then return nil end
    local ok, s = pcall(ModData.get, key)
    if ok and type(s) == "table" and type(s.players) == "table" then return s.players end
    return nil
end

function RankingZ.LocalBridge.isAvailable()
    return marketLoaded() or localEnabled()
end

-- Survivor Shop bank keys are "steam:<id>" or "user:<Name>"; RankingZ keys
-- the fallback by the lowercase name.
local function rankKey(bankKey)
    bankKey = tostring(bankKey or "")
    if bankKey:sub(1, 5) == "user:" then return "user:" .. string.lower(bankKey:sub(6)) end
    if bankKey:sub(1, 6) == "steam:" then return bankKey end
    return nil
end

local function add(out, bankKey, name, value)
    value = math.floor(tonumber(value) or 0)
    local key = rankKey(bankKey)
    if not key or value <= 0 then return end
    local entry = out[key]
    if entry then
        entry.value = entry.value + value
        if (entry.username == "?" or entry.username == bankKey) and name then entry.username = tostring(name) end
    else
        out[key] = { username = tostring(name or "?"), value = value }
    end
end

local cached, cachedAt = nil, 0

local function collect()
    if cached and nowMs() - cachedAt < (RankingZ.CACHE_TTL_MS or 10000) then return cached end
    local out = {}

    local players = marketPlayers()
    if players then
        for bankKey, row in pairs(players) do
            if type(row) == "table" then add(out, bankKey, row.name, row.soldNet) end
        end
    end

    if localEnabled() then
        local ok, stats = pcall(localServer().statsTable)
        if ok and type(stats) == "table" then
            for bankKey, row in pairs(stats) do
                if type(row) == "table" then add(out, bankKey, row.name, row.revenue) end
            end
        end
    end

    cached, cachedAt = out, nowMs()
    return out
end
RankingZ.LocalBridge.collect = collect

RankingZ.registerProvider("comercio_vendas", collect, RankingZ.LocalBridge.isAvailable)

print("[RankingZ] RankingZ_Local_Bridge.lua carregado (aba Comercio: mercado + lojas do Survivor Shop).")
