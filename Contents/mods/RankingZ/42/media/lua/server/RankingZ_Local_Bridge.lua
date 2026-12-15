-- ============================================================
-- RankingZ_Local_Bridge.lua - "Comercio" tab, fed by Survivor Shop
-- Mod: Ranking Z | Build 42
--
-- [WORKSHOP-SPLIT] This whole file depends on the Survivor Shop "Comercio
-- Local" (player shops). Same rule as the TsT and NPCZ bridges: delete this
-- file and the "comercio" tab disappears by itself.
--
-- What it counts: money each owner received from sales in their shops
-- (SurvivorShopLocalServer.statsTable(), the subtotal credited to the owner,
-- without the buyer's fee). Partners do not get the owner's sales. Never
-- resets.
--
-- Soft dependency: no require= in mod.info; everything is asked at runtime.
-- ============================================================

if isClient() then return end

RankingZ = RankingZ or {}
RankingZ.LocalBridge = {}

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

local function server()
    local S = SurvivorShopLocalServer
    if S and type(S.statsTable) == "function" then return S end
    return nil
end

function RankingZ.LocalBridge.isAvailable()
    if not server() then return false end
    local Loc = SurvivorShopLocal
    if Loc and type(Loc.enabled) == "function" then
        local ok, on = pcall(Loc.enabled)
        return ok and on == true
    end
    return true
end

-- Survivor Shop bank keys are "steam:<id>" or "user:<Name>"; RankingZ keys
-- the fallback by the lowercase name.
local function rankKey(bankKey)
    bankKey = tostring(bankKey or "")
    if bankKey:sub(1, 5) == "user:" then return "user:" .. string.lower(bankKey:sub(6)) end
    if bankKey:sub(1, 6) == "steam:" then return bankKey end
    return nil
end

local cached, cachedAt = nil, 0

local function collect()
    if cached and nowMs() - cachedAt < (RankingZ.CACHE_TTL_MS or 10000) then return cached end
    local out = {}
    local S = server()
    if S then
        local ok, stats = pcall(S.statsTable)
        if ok and type(stats) == "table" then
            for bankKey, row in pairs(stats) do
                local value = type(row) == "table" and math.floor(tonumber(row.revenue) or 0) or 0
                local key = rankKey(bankKey)
                if key and value > 0 then
                    local entry = out[key]
                    if entry then
                        entry.value = entry.value + value
                    else
                        out[key] = { username = tostring(row.name or "?"), value = value }
                    end
                end
            end
        end
    end
    cached, cachedAt = out, nowMs()
    return out
end
RankingZ.LocalBridge.collect = collect

RankingZ.registerProvider("comercio_vendas", collect, RankingZ.LocalBridge.isAvailable)

print("[RankingZ] RankingZ_Local_Bridge.lua carregado (aba Comercio, lojas do Survivor Shop).")
