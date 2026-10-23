-- ============================================================
-- RankingZ_Server.lua - Ranking builder and client command router
-- Mod: Ranking Z | Build 42
--
-- Performance contract for a 30+ player server:
--   * Rankings are built ONLY when a client asks (opening the window / switching
--     tab / pressing refresh). Nothing is computed on a tick and nothing is ever
--     broadcast to players who did not ask for it.
--   * Provider output is cached for RankingZ.CACHE_TTL_MS, so a crowd opening
--     the window at the same moment costs one rebuild, not one per player.
--   * Only RankingZ.MAX_ROWS rows travel over the wire, plus the requesting
--     player's own row when they placed outside that cut.
--   * A per (player, command) cooldown blocks a modified client from spamming
--     requests.
--
-- This file is TsT-free: it only ever talks to the provider registry.
-- ============================================================

if isClient() then return end

RankingZ = RankingZ or {}
RankingZ.Server = {}

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

-- ------------------------------------------------------------
-- Provider cache
-- ------------------------------------------------------------

local providerCache = {}

local function getProviderMap(providerId)
    local cached = providerCache[providerId]
    if cached and (nowMs() - cached.at) < (RankingZ.CACHE_TTL_MS or 10000) then
        return cached.map
    end
    local map = RankingZ.callProvider(providerId)
    providerCache[providerId] = { map = map, at = nowMs() }
    return map
end

-- ------------------------------------------------------------
-- Category availability
--
-- A category is offered to the client only when the provider behind it is
-- registered AND reports itself as usable. This is the mechanism that makes the
-- TsT tabs vanish on their own in a build without the bridge.
-- ------------------------------------------------------------

local function isCategoryAvailable(category)
    if category.composite then
        -- The composite survives as long as at least one of its parts is there.
        for _, part in ipairs(RankingZ.CompositeParts) do
            if RankingZ.isProviderAvailable(part.providerId) then return true end
        end
        return false
    end
    return RankingZ.isProviderAvailable(category.requires)
end

local function getAvailableCategoryIds()
    local ids = {}
    for _, category in ipairs(RankingZ.Categories) do
        if isCategoryAvailable(category) then table.insert(ids, category.id) end
    end
    return ids
end

-- ------------------------------------------------------------
-- Ranking assembly
-- ------------------------------------------------------------

-- Turns a provider map into a list ordered highest-first. `universe` (optional)
-- forces every identity in it to appear, defaulting to 0, which is what lets the
-- composite compare the same population across each of its parts.
local function toSortedList(map, universe, usernames)
    local list = {}
    if universe then
        for identity in pairs(universe) do
            local entry = map[identity]
            table.insert(list, {
                identity = identity,
                username = (entry and entry.username) or usernames[identity] or identity,
                value = (entry and tonumber(entry.value)) or 0,
            })
        end
    else
        for identity, entry in pairs(map) do
            table.insert(list, {
                identity = identity,
                username = entry.username or usernames[identity] or identity,
                value = tonumber(entry.value) or 0,
            })
        end
    end
    return RankingZ.sortEntries(list)
end

local function buildSimpleRanking(category)
    local map = getProviderMap(category.requires)
    local usernames = {}
    for identity, entry in pairs(map) do usernames[identity] = entry.username end
    return toSortedList(map, nil, usernames)
end

-- Top Jogadores: each component is scored as a FRACTION OF THE SERVER LEADER,
-- then weighted. See the note on RankingZ.CompositeParts in RankingZ_Core.lua.
--
-- Not a percentile (which is what this used to be): a percentile only knows your
-- POSITION, so the only player on a fresh server scored full marks with zero
-- fame and zero hours - correct as maths, nonsense as a score. Measuring against
-- the leader keeps zero progress at zero while still needing no hand-tuned
-- constants, because the yardstick is whatever the best player currently has.
local function buildCompositeRanking()
    local parts = {}
    for _, part in ipairs(RankingZ.CompositeParts) do
        if RankingZ.isProviderAvailable(part.providerId) then
            table.insert(parts, { part = part, map = getProviderMap(part.providerId) })
        end
    end
    if #parts == 0 then return {} end

    -- Union of every identity any surviving part knows about, so a player who
    -- shows up in only one of them still gets ranked (missing side counts as 0).
    local universe, usernames = {}, {}
    for _, entry in ipairs(parts) do
        for identity, row in pairs(entry.map) do
            universe[identity] = true
            if row.username and not usernames[identity] then usernames[identity] = row.username end
        end
    end

    -- Resolve each component's yardstick - the server's current best - and drop
    -- the components nobody has any of yet. The weights are then shared only
    -- between components that can actually be scored, so the leader always
    -- reaches 1000. Without dropping them, a server where TsT is on but nobody
    -- has earned fame yet would cap even its best player at 300 of 1000.
    local active = {}
    local totalWeight = 0
    for _, entry in ipairs(parts) do
        local best = 0
        for identity in pairs(universe) do
            local row = entry.map[identity]
            local value = (row and tonumber(row.value)) or 0
            if value > best then best = value end
        end
        if best > 0 then
            table.insert(active, { part = entry.part, map = entry.map, best = best })
            totalWeight = totalWeight + (entry.part.weight or 0)
        end
    end

    local scores = {}
    -- totalWeight == 0 means nobody has anything at all: every score stays 0,
    -- which is the honest answer on a fresh server.
    if totalWeight > 0 then
        for _, entry in ipairs(active) do
            local weight = (entry.part.weight or 0) / totalWeight
            for identity in pairs(universe) do
                local row = entry.map[identity]
                local value = (row and tonumber(row.value)) or 0
                scores[identity] = (scores[identity] or 0) + ((value / entry.best) * weight)
            end
        end
    end

    local list = {}
    for identity in pairs(universe) do
        table.insert(list, {
            identity = identity,
            username = usernames[identity] or identity,
            value = scores[identity] or 0,
        })
    end
    return RankingZ.sortEntries(list)
end

-- Exposed (not just local) so RankingZ_Export.lua can reuse the exact same
-- server-authoritative ordering for the file export instead of recomputing its
-- own version of this logic - one source of truth for "who is ranked how".
function RankingZ.Server.buildRanking(category)
    if category.composite then return buildCompositeRanking() end
    return buildSimpleRanking(category)
end

function RankingZ.Server.getAvailableCategoryIds()
    return getAvailableCategoryIds()
end

-- The composite's raw value is a 0..1 blend; it is exposed as a 0-1000 integer
-- rating everywhere outside this file (in-game UI, file export) so nothing
-- downstream carries a float or recomputes the scaling itself.
function RankingZ.Server.scoreValue(category, rawValue)
    if category.composite then
        return math.floor((tonumber(rawValue) or 0) * (RankingZ.SCORE_SCALE or 1000) + 0.5)
    end
    return tonumber(rawValue) or 0
end

local function makeRow(entry, pos, category)
    return { pos = pos, name = entry.username, value = RankingZ.Server.scoreValue(category, entry.value) }
end

-- Trims to MAX_ROWS and, separately, always resolves the requesting player's own
-- line with its TRUE position - even when that position is 800th.
--
-- The own line is returned apart from the list rather than appended to it: the
-- client pins it where it is always visible, so a player outside the cut does
-- not have to scroll fifty rows to find out where they stand. A leaderboard that
-- cannot answer "where am I" is useless to everyone below the top.
local function packRows(sorted, selfIdentity, category)
    local rows = {}
    local limit = math.min(#sorted, RankingZ.MAX_ROWS or 50)
    local selfRow = nil

    for i = 1, limit do
        local entry = sorted[i]
        local row = makeRow(entry, i, category)
        if selfIdentity and entry.identity == selfIdentity then
            row.me = true
            -- Same line object: the pinned strip and the highlighted list row
            -- can never disagree.
            selfRow = row
        end
        table.insert(rows, row)
    end

    if selfIdentity and not selfRow then
        for i = limit + 1, #sorted do
            local entry = sorted[i]
            if entry.identity == selfIdentity then
                selfRow = makeRow(entry, i, category)
                selfRow.me = true
                selfRow.outside = true
                break
            end
        end
    end

    return rows, #sorted, selfRow
end

-- Builds EVERY available ranking in one go.
--
-- Bundling is deliberate: the costly half of the work is collecting provider
-- data, and that is shared across all the tabs (and cached on top of it), so
-- producing five rankings instead of one only adds a few sorts over a list of
-- however many players the server has. In exchange the client stops sending a
-- command every time somebody clicks a tab, which is the traffic that actually
-- scales with player count.
function RankingZ.Server.buildBundle(player)
    local available = getAvailableCategoryIds()
    if #available == 0 then return nil end

    local identity = RankingZ.StatsManager.getIdentityFor(player)
    local selfIdentity = RankingZ.StatsManager.identityKeyFor(identity)

    local rankings = {}
    for _, id in ipairs(available) do
        local category = RankingZ.getCategoryById(id)
        if category then
            local sorted = RankingZ.Server.buildRanking(category)
            local rows, total, selfRow = packRows(sorted, selfIdentity, category)
            rankings[id] = { ranking = rows, total = total, selfRow = selfRow }
        end
    end

    return {
        categories = available,
        rankings = rankings,
    }
end

-- ------------------------------------------------------------
-- Admin stat editor
--
-- Server-authoritative gate for "RequestAdminStats"/"AdminSetStats": the
-- client-side isAdmin() check in RankingZ_UI_AdminWindow.lua only decides
-- whether the button is drawn, it grants nothing by itself. A modified client
-- sending either command straight over the wire still has to pass this same
-- check.
-- ------------------------------------------------------------

local function isPlayerAdmin(player)
    if not player then return false end
    local ok, level = pcall(function() return player:getAccessLevel() end)
    if not ok or not level then return false end
    return RankingZ.isAdminAccessLevel(level)
end

-- ------------------------------------------------------------
-- Command router
-- ------------------------------------------------------------

local lastCommandAt = {}
local lastCommandUsers = 0

-- Build 42 has no OnPlayerDisconnect Lua event, so this table cannot be wiped
-- per player when someone leaves. It is pruned by age instead, which is
-- equivalent: an entry only means anything for COMMAND_COOLDOWN_MS, so once a
-- username's newest timestamp is older than that, the whole username can go -
-- whether that player left the server or is simply idle.
--
-- The sweep only runs when a NEW username arrives and the table is already
-- past PRUNE_AT_USERS, so the common path (a returning player, or any player
-- already in the table) stays a plain hash lookup.
local PRUNE_AT_USERS = 64

local function pruneLastCommandAt(now, cooldown)
    local kept = 0
    for username, perPlayer in pairs(lastCommandAt) do
        local newest = 0
        for _, at in pairs(perPlayer) do
            if at > newest then newest = at end
        end
        if (now - newest) >= cooldown then
            lastCommandAt[username] = nil
        else
            kept = kept + 1
        end
    end
    lastCommandUsers = kept
end

local function commandAllowed(player, command)
    local username = player:getUsername()
    local now = nowMs()
    local cooldown = RankingZ.COMMAND_COOLDOWN_MS or 500
    local perPlayer = lastCommandAt[username]
    if not perPlayer then
        if lastCommandUsers >= PRUNE_AT_USERS then pruneLastCommandAt(now, cooldown) end
        perPlayer = {}
        lastCommandAt[username] = perPlayer
        lastCommandUsers = lastCommandUsers + 1
    end
    local last = perPlayer[command]
    if last and (now - last) < cooldown then return false end
    perPlayer[command] = now
    return true
end

local KNOWN_COMMANDS = { RequestRanking = true, RequestAdminStats = true, AdminSetStats = true }
local UNKNOWN_COMMAND_LOG_MAX_CHARS = 80

local function onClientCommand(module, command, player, args)
    if module ~= RankingZ.MODULE then return end
    if not player then return end

    -- Only recognized commands are throttled under their own name. Anything
    -- else shares one fixed cooldown key instead of the raw command string:
    -- keying the cooldown table by attacker-controlled text would let a
    -- client that sends a different garbage string every call both dodge the
    -- cooldown outright (a new key never collides with the previous one) and
    -- grow lastCommandAt[username] by one entry per distinct string forever.
    local cooldownKey = KNOWN_COMMANDS[command] and command or "__unknown__"
    if not commandAllowed(player, cooldownKey) then return end

    args = args or {}

    if command == "RequestRanking" then
        -- Refresh just this player's own counters before answering. One player's
        -- worth of work, and it keeps "I killed 20 zombies and pressed refresh"
        -- honest instead of waiting for the next minute batch.
        RankingZ.StatsManager.snapshotPlayer(player)

        local payload = RankingZ.Server.buildBundle(player)
        if not payload then return end
        sendServerCommand(player, RankingZ.MODULE, "RankingData", payload)
        return
    end

    if command == "RequestAdminStats" then
        if not isPlayerAdmin(player) then return end
        local list = RankingZ.StatsManager.getAllStats()
        sendServerCommand(player, RankingZ.MODULE, "AdminStatsData", { list = list })
        return
    end

    if command == "AdminSetStats" then
        if not isPlayerAdmin(player) then return end
        local key = args.key
        local entry, err = RankingZ.StatsManager.adminSetStats(key, args.kills, args.hours)
        if not entry then
            sendServerCommand(player, RankingZ.MODULE, "AdminStatsResult",
                { ok = false, key = key, error = err or "erro desconhecido" })
            return
        end

        print("[RankingZ] ADMIN " .. tostring(player:getUsername()) .. " definiu stats de '" ..
            tostring(entry.username) .. "': kills=" .. tostring(entry.kills) ..
            " horas=" .. tostring(entry.hours))

        sendServerCommand(player, RankingZ.MODULE, "AdminStatsResult", {
            ok = true, key = key, username = entry.username, kills = entry.kills, hours = entry.hours,
        })
        return
    end

    -- Capped: `command` is unvalidated client input, and the fixed cooldown
    -- key above already prevents rate abuse, but a single huge string could
    -- still bloat one log line.
    print("[RankingZ] Comando desconhecido de " .. player:getUsername() .. ": " ..
        tostring(command):sub(1, UNKNOWN_COMMAND_LOG_MAX_CHARS))
end

Events.OnClientCommand.Add(onClientCommand)

print("[RankingZ] RankingZ_Server.lua carregado.")
