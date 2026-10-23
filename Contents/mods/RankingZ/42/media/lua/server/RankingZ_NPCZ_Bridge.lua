-- ============================================================
-- RankingZ_NPCZ_Bridge.lua - "NPCs" tab, fed by the NPCZ mod
-- Mod: Ranking Z | Build 42
--
-- [WORKSHOP-SPLIT] This whole file depends on NPCZ (its event system). Same
-- rule as the TsT bridge: delete this file and the "npcs" tab disappears by
-- itself (its provider is never registered, so the category is not offered),
-- nothing else in Ranking Z knows NPCZ exists.
--
-- What it counts: hostile NPCs from NPCZ's NPC EVENTS each player killed -
-- the bandits and their leader. NPCZ keeps the tally itself
-- (NPCZ.Events.killTally(), saved with its events): only NPCs marked as
-- event bandits are ever counted there, so an outpost's keeper or mercenary
-- never is. The kill goes to the last player who hit the NPC. It does not
-- reset when the character dies.
--
-- Soft dependency, like TsT: no require= in mod.info. Everything is asked
-- at runtime, so the load order between the two mods does not matter.
-- ============================================================

if isClient() then return end

RankingZ = RankingZ or {}
RankingZ.NPCZBridge = {}

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

local function hasTally()
    return NPCZ ~= nil and NPCZ.Events ~= nil and type(NPCZ.Events.killTally) == "function"
end

-- The tab is offered while NPCZ's event system is on.
function RankingZ.NPCZBridge.isAvailable()
    if not hasTally() then return false end
    if type(NPCZ.Events.enabled) ~= "function" then return true end
    local ok, on = pcall(NPCZ.Events.enabled)
    return ok and on == true
end

-- The same identity key shape as every other provider ("steam:<id>", else
-- "user:<name>"), so the requesting player's own row is found.
local function keyFor(steamId, usernameLower)
    if RankingZ.StatsManager and RankingZ.StatsManager.identityKeyFor then
        return RankingZ.StatsManager.identityKeyFor({ steamId = steamId, usernameLower = usernameLower })
    end
    if steamId and steamId ~= "" then return "steam:" .. steamId end
    if usernameLower and usernameLower ~= "" then return "user:" .. usernameLower end
    return nil
end

-- Memoized with the server cache's TTL: thirty players opening the window
-- together cost one pass.
local cached, cachedAt = nil, 0

local function collect()
    if cached and nowMs() - cachedAt < (RankingZ.CACHE_TTL_MS or 10000) then return cached end
    local out = {}
    if hasTally() then
        local ok, tally = pcall(NPCZ.Events.killTally)
        if ok and type(tally) == "table" then
            for userLower, row in pairs(tally) do
                local kills = type(row) == "table" and math.floor(tonumber(row.n) or 0) or 0
                if kills > 0 then
                    local username = tostring(row.u or userLower)
                    local steamId = row.s and tostring(row.s) ~= "" and tostring(row.s) or nil
                    local key = keyFor(steamId, string.lower(username))
                    if key then
                        local entry = out[key]
                        if entry then
                            entry.value = entry.value + kills
                        else
                            out[key] = { username = username, value = kills }
                        end
                    end
                end
            end
        end
    end
    cached, cachedAt = out, nowMs()
    return out
end

RankingZ.registerProvider("npcz_event_kills", collect, RankingZ.NPCZBridge.isAvailable)

print("[RankingZ] RankingZ_NPCZ_Bridge.lua carregado (aba NPCs, eventos do NPCZ).")
