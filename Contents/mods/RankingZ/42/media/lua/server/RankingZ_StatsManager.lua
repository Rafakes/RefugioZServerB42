-- ============================================================
-- RankingZ_StatsManager.lua - Native per-character stats snapshot
-- Mod: Ranking Z | Build 42
--
-- Owns the "kills_run" and "horas_run" providers, which come straight from the
-- engine's own per-character counters:
--
--   player:getZombieKills()   -> zombies killed by the CURRENT character
--   player:getHoursSurvived() -> hours survived by the CURRENT character
--
-- Both are per-character, so they reset by themselves when the player dies and
-- rolls a new survivor - there is no "reset the ranking on death" logic to
-- write, only the stale-snapshot cleanup in onPlayerDeath below.
--
-- Deliberately NO OnZombieDead listener: the engine already maintains the kill
-- counter, so counting kills ourselves would add per-kill work during every
-- horde fight for data we can simply read.
--
-- This file is TsT-free and ships in every build of the mod.
-- ============================================================

if isClient() then return end

RankingZ = RankingZ or {}
RankingZ.StatsManager = {}

local STATS_STORE = "RankingZ_PlayerStats"

-- Same cadence and batch size as TheSurvivalTriade's own backup batch: at most
-- 20 players are touched per minute, so a full server costs a trickle of work
-- instead of a spike.
local BATCH_SIZE = 20

local function addEventHandler(eventName, handler)
    local event = Events and Events[eventName] or nil
    if event and event.Add then
        event.Add(handler)
        return true
    end
    print("[RankingZ] AVISO: Events." .. eventName .. " indisponivel neste ambiente.")
    return false
end

-- Identity resolution mirrors TheSurvivalTriade: Steam id when the server has
-- one, username otherwise. Keeping the exact same key shape is what lets rows
-- from this store merge with rows coming from other providers.
local function getIdentity(player)
    local username = tostring(player:getUsername() or "")
    local usernameLower = string.lower(username)
    local steamId = nil
    local ok, rawSteamId = pcall(function() return player:getSteamID() end)
    if ok and rawSteamId and tonumber(rawSteamId) and tonumber(rawSteamId) ~= 0 then
        steamId = tostring(rawSteamId)
        -- RZ_AccountLookup (Storm, servidor): a mesma chave de hoje, ou o SteamID exato quando essa chave ja pertence a outro SteamID (getSteamID() perde digitos no Lua).
        if RZ_SteamIdForKey then
            local okKey, part = pcall(RZ_SteamIdForKey, player)
            if okKey and part then steamId = tostring(part) end
        end
    end
    return { username = username, usernameLower = usernameLower, steamId = steamId }
end

function RankingZ.StatsManager.identityKeyFor(identity)
    if not identity then return nil end
    if identity.steamId and identity.steamId ~= "" then return "steam:" .. identity.steamId end
    if identity.usernameLower and identity.usernameLower ~= "" then return "user:" .. identity.usernameLower end
    return nil
end

function RankingZ.StatsManager.getIdentityFor(player)
    if not player then return nil end
    local ok, identity = pcall(getIdentity, player)
    if not ok then return nil end
    return identity
end

function RankingZ.StatsManager.getStore()
    return ModData.getOrCreate(STATS_STORE)
end

local function readLiveStats(player)
    local kills, hours = 0, 0
    pcall(function() kills = tonumber(player:getZombieKills()) or 0 end)
    pcall(function() hours = tonumber(player:getHoursSurvived()) or 0 end)
    return math.max(0, math.floor(kills)), math.max(0, math.floor(hours))
end

-- Shared by snapshotPlayer and onPlayerDeath so identity resolution is not
-- duplicated between them - and, critically, so a failure to resolve an
-- identity is logged from exactly one place instead of two, which is what
-- makes it easy to be sure it is logged at all.
--
-- Logged once per distinct username rather than every call: this runs from a
-- once-a-minute batch over every online player, so an unresolvable identity
-- would otherwise reprint every single pass forever. Silence was the actual
-- bug being fixed here - a player who can never be identified used to vanish
-- from every ranking with NO trace in the log to point at why.
local identityFailureLogged = {}

local function resolveIdentity(player)
    if not player then return nil, nil end
    local identity = RankingZ.StatsManager.getIdentityFor(player)
    local key = RankingZ.StatsManager.identityKeyFor(identity)
    if key then return key, identity end

    local okName, username = pcall(function() return player:getUsername() end)
    local logKey = (okName and username) or tostring(player)
    if not identityFailureLogged[logKey] then
        identityFailureLogged[logKey] = true
        print("[RankingZ] AVISO: nao foi possivel resolver identidade para '" .. tostring(logKey) ..
            "' (sem steamId nem username utilizavel) - este jogador nao vai aparecer em nenhum ranking.")
    end
    return nil, nil
end

-- Writes one player's current-life counters into our own ModData store, which
-- is kept separate from TheSurvivalTriade's store on purpose: reading the
-- leaderboard must not depend on how large that mod's save data grows.
--
-- The stored kills/hours are LIVE + OFFSET, not the raw engine counters. The
-- offset (0 for almost everyone) is how the admin stat editor "continues" a
-- player from a value it was given rather than from zero - see
-- RankingZ.StatsManager.adminSetStats below. It is carried forward from
-- whatever was already in the store, so a normal minute-batch snapshot never
-- erases it.
function RankingZ.StatsManager.snapshotPlayer(player)
    local key, identity = resolveIdentity(player)
    if not key then return false end

    local kills, hours = readLiveStats(player)
    local store = RankingZ.StatsManager.getStore()
    local existing = store[key]
    local killsOffset = (type(existing) == "table" and tonumber(existing.killsOffset)) or 0
    local hoursOffset = (type(existing) == "table" and tonumber(existing.hoursOffset)) or 0

    store[key] = {
        schema = RankingZ.SCHEMA_ID,
        username = identity.username,
        usernameLower = identity.usernameLower,
        steamId = identity.steamId,
        kills = math.max(0, kills + killsOffset),
        hours = math.max(0, hours + hoursOffset),
        killsOffset = killsOffset,
        hoursOffset = hoursOffset,
        updatedAt = getTimestamp and getTimestamp() or 0,
    }
    return true
end

-- On death the engine hands the next character a fresh counter, so the stored
-- snapshot is instantly stale. Zeroing it here matters for players who die and
-- then stay offline: without this their dead character would keep sitting at
-- the top of a "current life" ranking forever.
--
-- The offset is zeroed too, on purpose: any bonus an admin granted belonged to
-- the life that just ended. A real death still resets everything, exactly
-- like it always has - the admin editor only ever fixes the life that is
-- currently running.
local function onPlayerDeath(player)
    local key = resolveIdentity(player)
    if not key then return end

    local store = RankingZ.StatsManager.getStore()
    local entry = store[key]
    if type(entry) ~= "table" then return end
    entry.kills = 0
    entry.hours = 0
    entry.killsOffset = 0
    entry.hoursOffset = 0
    entry.updatedAt = getTimestamp and getTimestamp() or 0
end

-- Finds the online IsoPlayer behind an identity key, if any. Used only by
-- adminSetStats to refresh a live snapshot before computing the new offset -
-- not worth a full index, this only ever iterates however many players are
-- currently connected.
local function findOnlinePlayerByKey(key)
    local players = getOnlinePlayers()
    if not players then return nil end
    for i = 0, players:size() - 1 do
        local candidate = players:get(i)
        if candidate then
            local candidateKey = RankingZ.StatsManager.identityKeyFor(
                RankingZ.StatsManager.getIdentityFor(candidate))
            if candidateKey == key then return candidate end
        end
    end
    return nil
end

-- Admin stat editor entry point. Sets the displayed kills/hours for `key` to
-- exactly `desiredKills`/`desiredHours` right now, AND keeps them growing from
-- there as the player's current life continues - it does this by solving for
-- the offset that would have produced the desired total from whatever the
-- live character is already sitting at, rather than overwriting the raw
-- counters (which snapshotPlayer would just stomp again on the next batch).
--
-- Works the same whether the target is online or offline: "the live value
-- last known" is recovered from the store itself (kills - killsOffset), so no
-- IsoPlayer reference is required. When the target IS online, the live
-- snapshot is refreshed first so that recovered baseline is as fresh as
-- possible instead of up to a minute stale.
function RankingZ.StatsManager.adminSetStats(key, desiredKills, desiredHours)
    if type(key) ~= "string" or key == "" then return nil, "chave invalida" end

    local maxStat = RankingZ.ADMIN_STAT_MAX or 100000
    desiredKills = math.max(0, math.min(maxStat, math.floor(tonumber(desiredKills) or 0)))
    desiredHours = math.max(0, math.min(maxStat, math.floor(tonumber(desiredHours) or 0)))

    local store = RankingZ.StatsManager.getStore()
    if type(store[key]) ~= "table" then return nil, "jogador nao encontrado" end

    local onlinePlayer = findOnlinePlayerByKey(key)
    if onlinePlayer then RankingZ.StatsManager.snapshotPlayer(onlinePlayer) end

    local entry = store[key]
    local lastKnownLiveKills = (tonumber(entry.kills) or 0) - (tonumber(entry.killsOffset) or 0)
    local lastKnownLiveHours = (tonumber(entry.hours) or 0) - (tonumber(entry.hoursOffset) or 0)

    entry.killsOffset = desiredKills - lastKnownLiveKills
    entry.hoursOffset = desiredHours - lastKnownLiveHours
    entry.kills = desiredKills
    entry.hours = desiredHours
    entry.updatedAt = getTimestamp and getTimestamp() or 0

    return entry
end

-- Full listing for the admin editor - every player RankingZ has ever
-- snapshotted, online or not, sorted by name. Small (bounded by the server's
-- total player count, not by any per-tick cost), so no caching needed.
function RankingZ.StatsManager.getAllStats()
    local list = {}
    local store = RankingZ.StatsManager.getStore()
    for key, entry in pairs(store) do
        if type(entry) == "table" and entry.schema == RankingZ.SCHEMA_ID then
            table.insert(list, {
                key = key,
                username = entry.username or entry.usernameLower or tostring(key),
                kills = tonumber(entry.kills) or 0,
                hours = tonumber(entry.hours) or 0,
            })
        end
    end
    table.sort(list, function(a, b) return tostring(a.username):lower() < tostring(b.username):lower() end)
    return list
end

local batchCursor = 0

local function processStatsBatch()
    local players = getOnlinePlayers()
    if not players then return end
    local total = players:size()
    if total <= 0 then batchCursor = 0; return end

    local processed = 0
    while processed < math.min(BATCH_SIZE, total) do
        if batchCursor >= total then batchCursor = 0 end
        local player = players:get(batchCursor)
        batchCursor = batchCursor + 1
        processed = processed + 1
        if player then RankingZ.StatsManager.snapshotPlayer(player) end
    end
end

if not addEventHandler("EveryOneMinute", processStatsBatch) then
    addEventHandler("EveryTenMinutes", processStatsBatch)
end

addEventHandler("OnPlayerDeath", onPlayerDeath)

-- No connect/disconnect hooks on purpose: Build 42 exposes no such Lua events
-- (LuaEventManager has OnConnected/OnDisconnect for the CLIENT only), so the
-- old OnPlayerConnect/OnPlayerDisconnect registrations only ever printed a
-- warning on boot and never ran.
--
-- Nothing is lost by dropping them. EveryOneMinute is an IN-GAME minute -
-- roughly 2.5 real seconds at the default day length - so processStatsBatch
-- already re-snapshots every online player within seconds. A player who quits
-- loses at most that handful of seconds of kills/hours, and a player who
-- connects is picked up by the very next pass.

-- ============================================================
-- Providers
-- ============================================================

local function buildStatProvider(field)
    return function()
        local result = {}
        local store = RankingZ.StatsManager.getStore()
        for key, entry in pairs(store) do
            if type(entry) == "table" and entry.schema == RankingZ.SCHEMA_ID then
                result[key] = {
                    username = entry.username or entry.usernameLower or tostring(key),
                    value = tonumber(entry[field]) or 0,
                }
            end
        end
        return result
    end
end

RankingZ.registerProvider("kills_run", buildStatProvider("kills"))
RankingZ.registerProvider("horas_run", buildStatProvider("hours"))

print("[RankingZ] RankingZ_StatsManager.lua carregado.")
