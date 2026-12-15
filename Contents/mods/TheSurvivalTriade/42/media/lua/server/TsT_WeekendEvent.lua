-- ============================================================
-- TsT_WeekendEvent.lua - Standalone admin-controlled global kill challenge
-- Mod: The Survival Triade | Build 42
--
-- Self-contained feature: does NOT touch TsT.ProgressionManager, TsT.EventManager
-- or any other TsT module. It registers its own event handlers, uses its own
-- ModData store ("TsT_WeekendEvent") and its own network module name
-- ("TsT_Weekend"), so deleting this file plus its client counterpart
-- (TsT_UI_WeekendEvent.lua) is a full, clean removal.
--
-- Concept: every player on the server (any stage, not just "advanced") shares
-- one zombie-kill goal. There is NO sandbox switch and NO automatic day/hour
-- check any more - name, description, prize description, prize items, kill
-- goal and an optional time limit are all edited from the admin panel
-- ("Desafio Global" tab in TsT_UI_AdminPanel.lua), and the challenge is
-- started/stopped by explicit admin action. XP is NOT touched by this mod
-- (still a manual admin call).
--
-- Reward items are NOT auto-delivered. Every contributor of a completed cycle
-- gets a pending-reward entry (keyed by username, surviving the cycle being
-- stopped/reset and the player disconnecting) that they claim manually from
-- the "Evento" tab in TsT_UI_MissionBoard.lua, right below the mission mod's
-- own community event - same manual-claim idiom TsT_EventManager.lua already
-- uses for that other event, kept here as its own independent queue since
-- this feature stays self-contained (see above).
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.WeekendEvent = {}

local STORE = "TsT_WeekendEvent"
local MODULE = "TsT_Weekend"

local DEFAULT_TITLE = "Desafio Global"
local DEFAULT_DESCRIPTION = "Evento global do servidor: todos os sobreviventes somam os zumbis que eliminam num unico placar compartilhado."
local DEFAULT_REWARD_DESCRIPTION = "Se a meta for atingida, peca ao admin para ativar o bonus combinado (ex.: XP em dobro)."
local DEFAULT_GOAL = 3000

-- Manual-claim window. A queued reward stays claimable for this long AFTER
-- the cycle it came from is CLOSED (admin "encerrar", or the time limit
-- running out) - deliberately not from the moment it was queued: a cycle can
-- sit "concluido" for days before an admin closes it, and those days must not
-- eat into anyone's window. Once the window passes, the entry (and, when
-- nothing claimable is left, the whole finished cycle's data) is deleted from
-- ModData - see purgeExpiredData.
local REWARD_CLAIM_WINDOW_HOURS = 48
local REWARD_CLAIM_WINDOW = REWARD_CLAIM_WINDOW_HOURS * 3600

-- Once the goal is met the HUD shows "Concluido!" for this long and then the
-- cycle closes on its own (onTick) - no admin click needed any more. Closing
-- is what starts the 48h claim window and frees the slot for the next
-- scheduled occurrence (TsT_ChallengeCalendar skips while one is active).
local AUTO_CLOSE_AFTER_COMPLETE = 5 * 60

-- Warns instead of failing silently: sibling modules (TsT_EventManager,
-- TsT_FactionManager) already log "Events.X indisponivel neste ambiente" for
-- events that do not exist server-side in this build, and this file was
-- swallowing the same condition - which hid the fact that OnPlayerConnect /
-- OnGameStart handlers were never registered at all.
local function addEventHandler(eventName, handler)
    local event = Events and Events[eventName] or nil
    if event and event.Add then
        event.Add(handler)
        return true
    end
    print("[TsT-Weekend] AVISO: Events." .. tostring(eventName) .. " indisponivel neste ambiente - handler NAO registrado.")
    return false
end

-- ------------------------------------------------------------
-- Small validation helpers (kept local/duplicated rather than reused from
-- TsT.AdminManager, on purpose - see file header on self-containment).
-- ------------------------------------------------------------

-- ModData serializes an array's numeric keys as doubles (confirmed by reading
-- global_mod_data.bin: rewardItems' index 1 is written with the double type
-- marker). Once rehydrated, such a table can stop behaving as a sequence -
-- '#' returns 0 and ipairs() yields nothing - even though every entry is
-- still reachable through pairs(). That is how a cycle completed with the
-- prize plainly visible in the UI while the server queued nothing: the client
-- rebuilds its copy through the network serializer (which produces a proper
-- array), while the server's own copy came straight from the save.
--
-- So: every list that may have come out of ModData is rebuilt into a real
-- 1..n sequence before anything relies on '#' or ipairs. Applied at the few
-- consumption points rather than in ensureState(), which runs on every zombie
-- death and has to stay cheap.
-- PZ's Lua (Kahlua) does NOT expose the standard `next` function - it is nil.
-- Calling it throws "Object tried to call nil", which is exactly what killed
-- every reward cycle: completeCycle() set completed/completedAt, then crashed
-- inside queuePendingRewardsForContributors before queueing anything, and
-- before the completion announce and the personalized sync that follow it.
-- pairs() is available, so emptiness is tested with it instead.
local function isEmptyTable(t)
    if type(t) ~= "table" then return true end
    for _ in pairs(t) do return false end
    return true
end

local function normalizeList(t)
    if type(t) ~= "table" then return {} end
    local indexed = {}
    for k, v in pairs(t) do
        local n = tonumber(k)
        if n then table.insert(indexed, { n = n, v = v }) end
    end
    table.sort(indexed, function(a, b) return a.n < b.n end)
    local list = {}
    for _, e in ipairs(indexed) do table.insert(list, e.v) end
    return list
end

local function sanitizeString(value, maxLen)
    value = tostring(value or ""):match("^%s*(.-)%s*$") or ""
    if maxLen and #value > maxLen then value = value:sub(1, maxLen) end
    return value
end

-- top3Only marks an item as reserved for the cycle's top 3 contributors (by
-- kills) instead of everyone who contributed - see queuePendingRewardsForContributors.
local function sanitizeRewardItems(list)
    local result = {}
    for _, it in ipairs(normalizeList(list)) do
        local itemType = sanitizeString(it.type, 120)
        local count = math.floor(tonumber(it.count) or 0)
        if itemType ~= "" and count > 0 then
            table.insert(result, { type = itemType, count = count, top3Only = it.top3Only == true })
        end
    end
    return result
end

local function defaultConfig()
    return {
        title = DEFAULT_TITLE,
        description = DEFAULT_DESCRIPTION,
        rewardDescription = DEFAULT_REWARD_DESCRIPTION,
        goal = DEFAULT_GOAL,
        timeLimitHours = 0, -- 0 = sem limite de tempo
        minKillsForReward = 0, -- 0 = sem minimo pessoal de kills
        rewardItems = {},
    }
end

local function ensureState()
    local data = ModData.getOrCreate(STORE)
    if data.cycleId == nil then
        data.active = false
        data.cycleId = 0
        data.progress = { kills = 0 }
        data.completed = false
        data.completedAt = nil
        data.startedAt = nil
        data.config = defaultConfig()
        data.contributions = {}
        data.pendingRewards = {}
    end
    data.config = data.config or defaultConfig()
    data.contributions = data.contributions or {}
    data.pendingRewards = data.pendingRewards or {}
    return data
end

-- Full state dump to the server console. Deliberately hung off paths that are
-- PROVEN to run in this environment (the admin panel's "Salvar configuracao",
-- which demonstrably reaches the server since saved config sticks) rather than
-- only OnGameStart, which does not fire here - see addEventHandler above.
local function dumpFullState(reason)
    local state = ensureState()
    local cfg = state.config or {}

    print("[TsT-Weekend] ===== DUMP (" .. tostring(reason) .. ") =====")
    print("[TsT-Weekend] active=" .. tostring(state.active) ..
        " completed=" .. tostring(state.completed) ..
        " cycleId=" .. tostring(state.cycleId) ..
        " progress=" .. tostring(state.progress and state.progress.kills) ..
        " goal=" .. tostring(cfg.goal) ..
        " minKillsForReward=" .. tostring(cfg.minKillsForReward))

    local items = cfg.rewardItems or {}
    print("[TsT-Weekend] config.rewardItems: " .. tostring(#items) .. " item(s)")
    for _, ri in ipairs(items) do
        print("[TsT-Weekend]   - type=" .. tostring(ri.type) .. " count=" .. tostring(ri.count) .. " top3Only=" .. tostring(ri.top3Only))
    end

    local contribCount = 0
    for key, entry in pairs(state.contributions or {}) do
        contribCount = contribCount + 1
        print("[TsT-Weekend]   contribuinte key=" .. tostring(key) .. " username=" .. tostring(entry.username) .. " kills=" .. tostring(entry.kills))
    end
    print("[TsT-Weekend] contributions: " .. tostring(contribCount) .. " jogador(es)" ..
        " | kills sem username neste ciclo: " .. tostring(state.uncreditedKills or 0))

    local pendingCount = 0
    for key, cycles in pairs(state.pendingRewards or {}) do
        for cycleId, reward in pairs(cycles or {}) do
            pendingCount = pendingCount + 1
            local desc = {}
            for _, ri in ipairs(reward.rewardItems or {}) do
                table.insert(desc, tostring(ri.type) .. " x" .. tostring(ri.count))
            end
            local prazo = "sem prazo (ciclo ainda aberto)"
            if reward.claimDeadline then
                prazo = "faltam " .. tostring(math.max(0, math.floor((reward.claimDeadline - TsT.getTimestamp()) / 60))) .. " min"
            end
            print("[TsT-Weekend]   pendente key=" .. tostring(key) .. " ciclo=" .. tostring(cycleId) ..
                " itens=" .. table.concat(desc, ", ") .. " | " .. prazo)
        end
    end
    print("[TsT-Weekend] pendingRewards: " .. tostring(pendingCount) .. " entrada(s)")
    print("[TsT-Weekend] ===== FIM DUMP =====")
end

-- Top-N ranking for the current cycle, sorted by kills desc (ties broken by
-- name so the order is stable frame to frame). Kept small on purpose - this
-- is a "who's carrying the event" glance, not a full leaderboard.
local TOP_CONTRIBUTORS_LIMIT = 5

-- The whole cycle's ranking, sorted. Shared basis for the top-N rows AND for
-- a player's own placement (see buildRankingPayload): both have to read the
-- same order or the position shown under the list would not match it.
local function buildSortedContributions(state)
    local list = {}
    for _, entry in pairs(state.contributions or {}) do
        table.insert(list, { username = entry.username, kills = entry.kills })
    end
    table.sort(list, function(a, b)
        if a.kills == b.kills then return string.lower(a.username) < string.lower(b.username) end
        return a.kills > b.kills
    end)
    return list
end

-- Mirrors state.active/completed outside ModData so onZombieDead can bail
-- out with a plain boolean check instead of hitting ModData on every single
-- zombie death server-wide while the challenge is off (its default state).
--
-- Tri-state on purpose: nil means "not determined yet". This used to be
-- seeded from an OnGameStart handler, but that event never fires on a
-- dedicated server (verified in DebugLog-server.txt: the handler registered
-- without warning and never ran), so a challenge left active in the save
-- counted nothing until onTick first fired. onZombieDead now resolves the
-- nil lazily on the first kill instead - one ModData lookup, once, rather
-- than one per kill or a minute of lost kills after every restart.
local cachedCounting = nil

-- Broadcast is a network command only: the client (TsT_UI_WeekendEvent.lua)
-- is the one that turns it into a HaloText, same as every other TsT command.
local function broadcastAnnounce(msg, r, g, b)
    local players = getOnlinePlayers()
    if not players then return end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then
            sendServerCommand(p, MODULE, "Announce", { msg = msg, r = r, g = g, b = b })
        end
    end
    print("[TsT-Weekend] " .. msg)
end

-- Time limit is derived live from startedAt + config.timeLimitHours rather
-- than stored, so an admin editing the time limit while a cycle is running
-- takes effect immediately instead of only on the next cycle.
local function getExpiresAt(state)
    if not state.startedAt then return nil end
    local hours = tonumber(state.config.timeLimitHours) or 0
    if hours <= 0 then return nil end
    return state.startedAt + math.floor(hours * 3600)
end

local function buildSyncPayload()
    local state = ensureState()
    local cfg = state.config
    local expiresAt = getExpiresAt(state)
    local timeRemaining = 0
    if state.active and expiresAt then
        timeRemaining = math.max(0, expiresAt - TsT.getTimestamp())
    end
    return {
        active = state.active == true,
        completed = state.completed == true,
        progress = state.progress and state.progress.kills or 0,
        goal = tonumber(cfg.goal) or DEFAULT_GOAL,
        cycleId = state.cycleId or 0,
        title = cfg.title or DEFAULT_TITLE,
        description = cfg.description or DEFAULT_DESCRIPTION,
        rewardDescription = cfg.rewardDescription or DEFAULT_REWARD_DESCRIPTION,
        rewardItems = normalizeList(cfg.rewardItems),
        timeLimitHours = tonumber(cfg.timeLimitHours) or 0,
        scheduledStart = cfg.scheduledStart,
        scheduledAt = cfg.scheduledAt,
        repeatDays = tonumber(cfg.repeatDays) or 0,
        xpBonusAdd = tonumber(cfg.xpBonusAdd) or 0,
        xpBonusHours = tonumber(cfg.xpBonusHours) or 0,
        timeRemaining = timeRemaining,
        minKillsForReward = tonumber(cfg.minKillsForReward) or 0,
        -- Sent so the UI can spell out the claim rule ("resgate na aba Evento
        -- em ate 48h") from the server's number instead of hardcoding it.
        claimWindowHours = REWARD_CLAIM_WINDOW_HOURS,
        -- topContributors is deliberately NOT included here. This payload is
        -- what rides the routine progress broadcasts (syncAllPlayers, fired
        -- roughly every few seconds by flushProgressSync while kills are
        -- coming in) - the ranking has its own on-demand "RequestRanking"
        -- command below, sent only when a player actually opens the Ranking
        -- tab, so it does not get recomputed and pushed to every online
        -- player on every kill tick.
    }
end

-- Per-player HUD icon placement, kept in this feature's own ModData store so
-- the whole feature is still removable by deleting these two files.
local function getIconPositions()
    local data = ensureState()
    data.iconPositions = data.iconPositions or {}
    return data.iconPositions
end

local function usernameOf(p)
    if not p or not p.getUsername then return nil end
    local ok, name = pcall(function() return p:getUsername() end)
    if ok then return name end
    return nil
end

-- A player can hold pending rewards from more than one completed cycle at
-- once (they might skip claiming for a while) - state.pendingRewards[usernameLower]
-- is therefore a map of cycleId -> reward snapshot, not a single slot. This
-- flattens all of it into one merged "what would I get right now" summary for
-- the UI: same item type across different cycles is combined into one row.
-- Also returns the EARLIEST claim deadline across the merged entries (nil
-- while the cycle they came from is still open, since the window only starts
-- when it closes), so the board can show how long is left. Already-expired
-- entries are skipped here as well as purged by the tick sweep - a player must
-- never see, or be able to claim, a reward past its deadline just because the
-- next sweep has not run yet.
local function buildPendingRewardSummary(state, username)
    if not username or username == "" then return false, {}, nil, nil end
    local pending = state.pendingRewards and state.pendingRewards[string.lower(username)]
    if isEmptyTable(pending) then return false, {}, nil, nil end

    local now = TsT.getTimestamp()
    local mergedCounts = {}
    local order = {}
    local title = nil
    local deadline = nil
    local any = false
    for _, reward in pairs(pending) do
        if not (reward.claimDeadline and now >= reward.claimDeadline) then
            any = true
            title = title or reward.title
            if reward.claimDeadline and (not deadline or reward.claimDeadline < deadline) then
                deadline = reward.claimDeadline
            end
            for _, ri in ipairs(normalizeList(reward.rewardItems)) do
                if not mergedCounts[ri.type] then
                    mergedCounts[ri.type] = 0
                    table.insert(order, ri.type)
                end
                mergedCounts[ri.type] = mergedCounts[ri.type] + (ri.count or 0)
            end
        end
    end
    if not any then return false, {}, nil, nil end

    local items = {}
    for _, itemType in ipairs(order) do
        table.insert(items, { type = itemType, count = mergedCounts[itemType] })
    end
    return true, items, title, deadline
end

-- The only path that carries iconPos and the personal pending-reward summary:
-- both are per-player data, so they must never ride on the shared broadcast
-- payload that syncAllPlayers reuses for everyone (that would either leak one
-- player's reward to everyone, or overwrite it with someone else's).
local function syncPlayer(p)
    if not p then return end
    local state = ensureState()
    local payload = buildSyncPayload()
    local username = usernameOf(p)
    if username then
        payload.iconPos = getIconPositions()[username]
        local hasPendingReward, pendingRewardItems, pendingRewardTitle, deadline = buildPendingRewardSummary(state, username)
        payload.hasPendingReward = hasPendingReward
        payload.pendingRewardItems = pendingRewardItems
        payload.pendingRewardTitle = pendingRewardTitle
        -- Seconds left, resolved server-side: the client only shows what it was
        -- last told, so it can never disagree with the server about whether the
        -- window is still open.
        payload.pendingRewardDeadline = deadline
        payload.pendingRewardTimeLeft = deadline and math.max(0, deadline - TsT.getTimestamp()) or nil
    end
    sendServerCommand(p, MODULE, "Sync", payload)
end

-- Same audience as syncAllPlayers, but goes through syncPlayer per recipient
-- so each of them also gets their own personal pending-reward summary. Costs
-- one buildSyncPayload per online player instead of one shared table, but
-- this is only called right when a cycle completes - a rare event, not a
-- per-kill hot path.
local function syncAllPlayersPersonalized()
    local players = getOnlinePlayers()
    if not players then return end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then syncPlayer(p) end
    end
end

-- Builds the payload ONCE and reuses it for every recipient. Building it
-- inside the loop meant one ModData lookup and one fresh table per player per
-- broadcast -- 30x that work on a 30-player server, for data that is
-- byte-identical for everyone.
local function syncAllPlayers()
    local players = getOnlinePlayers()
    if not players then return end
    local payload = buildSyncPayload()
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then sendServerCommand(p, MODULE, "Sync", payload) end
    end
end

-- Last state signature pushed to clients by onTick, so a cycle left "active"
-- in ModData by an earlier session still gets synced exactly once instead of
-- never (edge-detection alone misses it) or every tick (needless traffic).
local lastSyncedSignature = nil

-- Minimum real seconds between two progress broadcasts.
local SYNC_MIN_INTERVAL = 3

-- Rate limiter for progress broadcasts, deliberately time-based ONLY.
--
-- The previous version also fired on "10 kills accumulated", whichever came
-- first. That escape hatch defeated the time ceiling entirely once the server
-- was busy: 30 players clearing a horde produce 10 kills in a fraction of a
-- second, so the limiter degenerated into "broadcast every 10 kills". Since
-- each broadcast costs one message PER ONLINE PLAYER, traffic then grew with
-- roughly the square of the population -- more players make kills arrive
-- faster AND make every broadcast more expensive. That is the shape of a
-- server-melting feedback loop, not a rate limiter.
--
-- Now the broadcast rate is capped at one per SYNC_MIN_INTERVAL regardless of
-- how many kills happen or how many players are online. Kill counting itself
-- stays exact and live; only the screen refresh is coalesced.
local Throttle = { last = 0, dirty = false }

local function flushProgressSync()
    if not Throttle.dirty then return end
    local now = os.time()
    if now - (Throttle.last or 0) < SYNC_MIN_INTERVAL then return end
    Throttle.last = now
    Throttle.dirty = false
    syncAllPlayers()
end

local function markProgressDirty()
    Throttle.dirty = true
    flushProgressSync()
end

-- Hands one player's items straight to their inventory, falling back to a
-- ground drop if AddItem fails for some reason (inventory weight caps do not
-- block AddItem, but a missing/renamed item type would). Mirrors the same
-- AddItem-with-world-drop-fallback approach TsT_EventManager.lua uses for its
-- own bonus items, duplicated locally rather than shared (self-contained
-- feature, see file header).
local function giveItemsToPlayer(player, items)
    items = normalizeList(items)
    if #items == 0 then return end
    local inv = player:getInventory()
    local square = player:getCurrentSquare()
    for _, ri in ipairs(items) do
        for _ = 1, (ri.count or 1) do
            local ok, item = pcall(function() return inv:AddItem(ri.type) end)
            if ok and item and sendAddItemToContainer then
                sendAddItemToContainer(inv, item)
            elseif square then
                pcall(function()
                    square:AddWorldInventoryItem(ri.type, ZombRandFloat(0.1, 0.9), ZombRandFloat(0.1, 0.9), 0, true)
                end)
            end
        end
    end
end

-- Queues one pending-reward entry per eligible contributor of the cycle that
-- just completed, keyed by cycleId so an unclaimed reward from an earlier
-- cycle is never overwritten if the player contributes again later. Nothing
-- is queued when the admin configured no reward items - there is nothing to
-- claim then, so no "resgatar" button should ever appear for a text-only
-- prize.
--
-- Two admin-configured gates decide who gets what:
--   - minKillsForReward: a contributor needs at least this many personal
--     kills THIS cycle to receive ANY reward (general or top3Only). 0 means
--     no minimum. This is checked first and narrows the eligible pool that
--     everything below draws from - including who counts as "top 3".
--   - each reward item's top3Only flag: true restricts that specific item to
--     the 3 highest-kill eligible contributors (ties broken the same way as
--     the Ranking tab); false (the default) means every eligible contributor
--     gets it.
local function queuePendingRewardsForContributors(state)
    local rewardItems = normalizeList(state.config.rewardItems)
    if #rewardItems == 0 then
        print("[TsT-Weekend] Ciclo " .. tostring(state.cycleId) .. " concluido - nenhuma premiacao enfileirada: config.rewardItems esta vazio.")
        return
    end

    local minKills = tonumber(state.config.minKillsForReward) or 0
    local eligible = {}
    local ranked = {}
    for key, entry in pairs(state.contributions or {}) do
        if minKills <= 0 or (entry.kills or 0) >= minKills then
            eligible[key] = true
            table.insert(ranked, { key = key, username = entry.username, kills = entry.kills })
        end
    end
    if isEmptyTable(eligible) then
        local total = 0
        for _ in pairs(state.contributions or {}) do total = total + 1 end
        print("[TsT-Weekend] Ciclo " .. tostring(state.cycleId) .. " concluido - NINGUEM elegivel. " ..
            "contributions=" .. tostring(total) .. " jogador(es), minKillsForReward=" .. tostring(minKills) ..
            ", kills sem username neste ciclo=" .. tostring(state.uncreditedKills or 0) .. ".")
        return
    end

    table.sort(ranked, function(a, b)
        if a.kills == b.kills then return string.lower(a.username) < string.lower(b.username) end
        return a.kills > b.kills
    end)
    local top3 = {}
    for i = 1, math.min(3, #ranked) do top3[ranked[i].key] = true end

    local generalItems, top3Items = {}, {}
    for _, ri in ipairs(rewardItems) do
        local bucket = ri.top3Only and top3Items or generalItems
        table.insert(bucket, { type = ri.type, count = ri.count })
    end

    state.pendingRewards = state.pendingRewards or {}
    local queuedUsernames = {}
    for key in pairs(eligible) do
        local items = {}
        for _, ri in ipairs(generalItems) do table.insert(items, ri) end
        if top3[key] then
            for _, ri in ipairs(top3Items) do table.insert(items, ri) end
        end
        if #items > 0 then
            state.pendingRewards[key] = state.pendingRewards[key] or {}
            state.pendingRewards[key][tostring(state.cycleId)] = {
                title = state.config.title,
                rewardItems = items,
            }
            local entry = state.contributions[key]
            table.insert(queuedUsernames, entry and entry.username or key)
        end
    end

    if #queuedUsernames > 0 then
        print("[TsT-Weekend] Ciclo " .. tostring(state.cycleId) .. " concluido - premiacao enfileirada para: " .. table.concat(queuedUsernames, ", "))
    else
        print("[TsT-Weekend] Ciclo " .. tostring(state.cycleId) .. " concluido - ninguem elegivel para premiacao (minKillsForReward=" .. tostring(minKills) .. ").")
    end
end

-- Delivers every pending reward this player has (possibly spanning several
-- unclaimed cycles) in one go, then clears them. Returns false with an error
-- message if there is nothing to claim.
local function claimPendingRewardsFor(player)
    local state = ensureState()
    local username = usernameOf(player)
    if not username or username == "" then return false, "Jogador invalido." end
    local key = string.lower(username)
    local pending = state.pendingRewards and state.pendingRewards[key]
    if isEmptyTable(pending) then return false, "Nao ha premiacao pendente." end

    local now = TsT.getTimestamp()
    local claimedDesc = {}
    local expired = 0
    for _, reward in pairs(pending) do
        -- The sweep runs once a minute, so a claim can land in the gap right
        -- after a window closed. Handled here rather than trusted to timing.
        if reward.claimDeadline and now >= reward.claimDeadline then
            expired = expired + 1
        else
            giveItemsToPlayer(player, reward.rewardItems)
            for _, ri in ipairs(normalizeList(reward.rewardItems)) do
                table.insert(claimedDesc, tostring(ri.type) .. " x" .. tostring(ri.count or 1))
            end
        end
    end
    state.pendingRewards[key] = nil
    if #claimedDesc == 0 then
        print("[TsT-Weekend] " .. username .. " tentou resgatar " .. tostring(expired) .. " premiacao(oes) com prazo vencido - descartada(s).")
        return false, "O prazo de " .. tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h para resgatar esta premiacao ja terminou."
    end
    print("[TsT-Weekend] " .. username .. " resgatou premiacao: " .. table.concat(claimedDesc, ", "))
    return true, nil
end

-- Stamps the claim deadline on every pending reward that does not have one
-- yet. Called the moment a cycle stops being active - that is when the 48h
-- window starts (see REWARD_CLAIM_WINDOW above).
local function stampClaimDeadlines(state, now)
    now = now or TsT.getTimestamp()
    local stamped = 0
    for _, cycles in pairs(state.pendingRewards or {}) do
        for _, reward in pairs(cycles or {}) do
            if not reward.claimDeadline then
                reward.claimDeadline = now + REWARD_CLAIM_WINDOW
                stamped = stamped + 1
            end
        end
    end
    if stamped > 0 then
        print("[TsT-Weekend] " .. tostring(stamped) .. " premiacao(oes) pendente(s) entraram no prazo de " ..
            tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h para resgate na aba Evento.")
    end
    return stamped
end

-- The single way a cycle goes from running to closed (admin stop, or the time
-- limit running out). Records WHEN it closed, because both the claim window
-- and the ModData cleanup below are measured from that instant.
local function closeCycle(state, now)
    now = now or TsT.getTimestamp()
    state.active = false
    state.closedAt = now
    state.closedWall = os.time()
    cachedCounting = false
    stampClaimDeadlines(state, now)
end

-- Garbage collection for a finished event, in two steps:
--   1. drop every pending reward whose window has passed (the player had 48h
--      in the Evento tab and did not show up);
--   2. once the closed cycle's window is fully over and nothing is claimable
--      any more, wipe that cycle's leftovers - contributions, progress,
--      timestamps - out of ModData entirely. Only the admin config, the cycle
--      counter and the per-player icon positions survive, so a server that has
--      run dozens of events is not dragging every past contributor table
--      around in its save forever.
-- Deletions happen in a second pass (keys collected first) rather than while
-- iterating, since these tables are walked with pairs().
local function purgeExpiredData(state, now)
    now = now or TsT.getTimestamp()

    -- Safety net for entries queued before this window existed, or by a cycle
    -- that somehow ended without going through closeCycle: they start their
    -- window now instead of sitting in the save forever.
    if not state.active then stampClaimDeadlines(state, now) end

    local removed = 0
    local emptyKeys = {}
    for key, cycles in pairs(state.pendingRewards or {}) do
        local expired = {}
        for cycleId, reward in pairs(cycles or {}) do
            if reward.claimDeadline and now >= reward.claimDeadline then
                table.insert(expired, cycleId)
            end
        end
        for _, cycleId in ipairs(expired) do
            cycles[cycleId] = nil
            removed = removed + 1
            print("[TsT-Weekend] Premiacao nao resgatada em " .. tostring(REWARD_CLAIM_WINDOW_HOURS) ..
                "h removida: jogador=" .. tostring(key) .. " ciclo=" .. tostring(cycleId) .. ".")
        end
        if isEmptyTable(cycles) then table.insert(emptyKeys, key) end
    end
    for _, key in ipairs(emptyKeys) do state.pendingRewards[key] = nil end

    local wiped = false
    if not state.active and state.closedAt and now >= (state.closedAt + REWARD_CLAIM_WINDOW)
        and isEmptyTable(state.pendingRewards) then
        state.contributions = {}
        state.uncreditedKills = 0
        state.progress = { kills = 0 }
        state.completed = false
        state.completedAt = nil
        state.startedAt = nil
        state.closedAt = nil
        state.startedWall = nil
        state.closedWall = nil
        wiped = true
        print("[TsT-Weekend] Ciclo " .. tostring(state.cycleId) .. ": prazo de resgate encerrado - " ..
            "dados do ciclo (contribuicoes, progresso, premiacoes) removidos do ModData.")
    end

    -- Anyone online whose reward just vanished gets a fresh personal sync, so
    -- the Evento tab stops offering a button that would now be refused.
    if removed > 0 or wiped then syncAllPlayersPersonalized() end
    return removed, wiped
end

-- Completion leaves state.active == true for AUTO_CLOSE_AFTER_COMPLETE so the
-- HUD can show "concluido"; onTick then closes the cycle by itself (the admin
-- can still close it sooner). Reward items are queued for manual claim
-- (aba Evento, TsT_UI_MissionBoard.lua) rather than handed out immediately -
-- so a contributor who logs off before claiming still gets it later.
local function completeCycle(state)
    state.completed = true
    state.completedAt = TsT.getTimestamp()
    -- Reward: temporary server-wide XP bonus, when configured (TsT_XpBonus.lua).
    if TsT.XpBonus and TsT.XpBonus.grantFromConfig then pcall(TsT.XpBonus.grantFromConfig, state.config) end
    queuePendingRewardsForContributors(state)
    local claimHint = (#(state.config.rewardItems or {}) > 0)
        and (" Quem contribuiu e atingiu os requisitos ja pode resgatar a premiacao na aba Evento do mod de missoes" ..
             " - continua disponivel por " .. tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h depois que o evento for encerrado.")
        or ""
    broadcastAnnounce(
        (state.config.title or DEFAULT_TITLE) .. " CONCLUIDO! " .. (state.progress.kills or 0) .. "/" .. (state.config.goal or DEFAULT_GOAL) ..
        " zumbis eliminados." .. claimHint .. "",
        245, 205, 90)
    syncAllPlayersPersonalized()
end

local function startCycle()
    local state = ensureState()
    state.active = true
    state.cycleId = (state.cycleId or 0) + 1
    state.progress = { kills = 0 }
    state.completed = false
    state.completedAt = nil
    state.startedAt = TsT.getTimestamp()
    state.startedWall = os.time()
    state.closedWall = nil
    state.contributions = {}
    state.uncreditedKills = 0
    -- Any reward still pending from an earlier cycle keeps its own deadline;
    -- closedAt belongs to the cycle just replaced, so it must not linger and
    -- trigger the cleanup against this brand new one.
    state.closedAt = nil
    stampClaimDeadlines(state)
    cachedCounting = true
    broadcastAnnounce(
        (state.config.title or DEFAULT_TITLE) .. " comecou! Matem zumbis juntos - meta: " .. tostring(state.config.goal or DEFAULT_GOAL) .. ".",
        220, 180, 80)
    syncAllPlayers()
end

local function stopCycle()
    local state = ensureState()
    if not state.active then return false end
    local wasCompleted = state.completed == true
    closeCycle(state)
    if not wasCompleted then
        broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " foi encerrado pelo admin.", 200, 120, 120)
    elseif not isEmptyTable(state.pendingRewards) then
        broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " encerrado! Quem tem premiacao pendente tem " ..
            tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h para resgatar na aba Evento do mod de missoes.", 245, 205, 90)
    end
    -- Personalized: closing the cycle is exactly when each player's own
    -- deadline appears, and that only rides on a per-player Sync.
    syncAllPlayersPersonalized()
    return true
end

-- Checks the (live-derived) time limit and ends the cycle if it ran out
-- before the goal was reached. Runs every tick alongside the periodic
-- progress-sync flush, same cadence the old sandbox edge-detection used.
local function onTick()
    local state = ensureState()
    if TsT.ChallengeCalendar then TsT.ChallengeCalendar.tick("weekend", state, startCycle) end
    local now = TsT.getTimestamp()

    if state.active and not state.completed then
        local expiresAt = getExpiresAt(state)
        if expiresAt and now >= expiresAt then
            closeCycle(state, now)
            broadcastAnnounce(
                (state.config.title or DEFAULT_TITLE) .. " expirou sem atingir a meta (" .. (state.progress.kills or 0) .. "/" .. (state.config.goal or DEFAULT_GOAL) .. ").",
                200, 120, 120)
            -- Personalized: closing the cycle is what puts any still-pending
            -- reward on the clock, and the deadline is per-player data.
            syncAllPlayersPersonalized()
        end
    end

    -- Housekeeping first: expired rewards, and a closed cycle whose whole
    -- window has passed, are deleted here once a minute - so the signature
    -- check below already reflects the cleaned-up state.
    -- Goal met: keep "Concluido!" on screen briefly, then close by itself.
    -- Also rescues a cycle left stuck "concluido" by an older version.
    if state.active and state.completed then
        if not state.completedAt then state.completedAt = now end
        if now >= (tonumber(state.completedAt) or now) + AUTO_CLOSE_AFTER_COMPLETE then
            closeCycle(state, now)
            local hasPending = not isEmptyTable(state.pendingRewards)
            broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " encerrado automaticamente." ..
                (hasPending and (" Quem tem premiacao pendente tem " .. tostring(REWARD_CLAIM_WINDOW_HOURS) ..
                    "h para resgatar na aba Evento do mod de missoes.") or ""), 245, 205, 90)
            syncAllPlayersPersonalized()
        end
    end

    purgeExpiredData(state, now)

    cachedCounting = state.active == true and state.completed ~= true

    -- Structural state only -- deliberately NOT the kill count, so this does
    -- not fire (and bypass the progress rate limiter) on every single kill.
    local signature = tostring(state.active == true) .. "|" ..
        tostring(state.completed == true) .. "|" ..
        tostring(state.cycleId or 0)
    if signature ~= lastSyncedSignature then
        lastSyncedSignature = signature
        syncAllPlayers()
        Throttle.last = os.time()
        Throttle.dirty = false
    else
        -- Pushes out a progress update the limiter held back, so the last
        -- kills before a lull still reach clients instead of waiting on a
        -- next kill that may never come.
        flushProgressSync()
    end
end

-- Credits one kill to the killer's ranking entry, keyed by lowercase username
-- (display casing kept in the entry itself) so "Rafa" and "rafa" can never
-- split into two rows.
-- Returns false when the kill could not be attributed to a username. That case
-- used to be a silent no-op while onZombieDead still counted the kill toward
-- the goal - which lets a cycle reach "concluido" with an EMPTY contributions
-- table, and therefore with nobody eligible for the prize. The caller now
-- tracks and logs it instead of losing it.
local function creditContribution(state, killer)
    local username = usernameOf(killer)
    if not username or username == "" then return false end
    local key = string.lower(username)
    local entry = state.contributions[key]
    if not entry then
        entry = { username = username, kills = 0 }
        state.contributions[key] = entry
    end
    entry.kills = entry.kills + 1
    return true
end

local function onZombieDead(zombie)
    if cachedCounting == nil then
        local seed = ensureState()
        cachedCounting = seed.active == true and seed.completed ~= true
    end
    if not cachedCounting then return end
    local state = ensureState()
    if not state.active or state.completed then return end

    local killer = nil
    local isPlayer = false
    pcall(function()
        killer = zombie:getAttackedBy()
        isPlayer = killer ~= nil and instanceof(killer, "IsoPlayer")
    end)
    if not isPlayer then return end

    if not creditContribution(state, killer) then
        -- Counted toward the goal but attributable to nobody. Logged once per
        -- cycle (a kill-heavy server would otherwise flood the console) so the
        -- "meta atingida mas ninguem pode resgatar" case is never silent again.
        state.uncreditedKills = (state.uncreditedKills or 0) + 1
        if state.uncreditedKills == 1 then
            print("[TsT-Weekend] AVISO: kill contabilizada na meta mas SEM username - nao entra em contributions nem na premiacao. " ..
                "getUsername() retornou vazio/nil para o matador (ciclo " .. tostring(state.cycleId) .. ").")
        end
    end

    local goal = tonumber(state.config.goal) or DEFAULT_GOAL
    state.progress.kills = math.min(goal, (state.progress.kills or 0) + 1)
    if state.progress.kills >= goal then
        completeCycle(state)
    else
        markProgressDirty()
    end
end

-- ------------------------------------------------------------
-- Admin commands (own module, "TsT_Weekend" - kept out of TsT_AdminManager.lua
-- on purpose, so this feature stays deletable as just these two files).
-- ------------------------------------------------------------

local function isAdminPlayer(player)
    if not player then return false end
    local ok, access = pcall(function() return player:getAccessLevel() end)
    if not ok then return false end
    access = string.lower(tostring(access or ""))
    return access == "admin" or access == "moderator"
end

local function sendAdminError(player, msg)
    sendServerCommand(player, MODULE, "AdminActionError", { msg = msg or "Erro desconhecido." })
end

local function sendAdminOk(player, msg)
    sendServerCommand(player, MODULE, "AdminActionOk", { msg = msg or "ok" })
end

local function applyConfig(args)
    local state = ensureState()
    local title = sanitizeString(args.title, 80)
    if title == "" then return nil, "Titulo obrigatorio." end
    local goal = math.floor(tonumber(args.goal) or 0)
    if goal <= 0 then return nil, "Meta de mortes invalida." end
    local timeLimitHours = math.max(0, tonumber(args.timeLimitHours) or 0)
    local minKillsForReward = math.max(0, math.floor(tonumber(args.minKillsForReward) or 0))

    local scheduledAt, scheduledStart = nil, nil
    local CC = TsT.ChallengeCalendar
    if CC and args.scheduledStart ~= nil then
        local epoch, schedErr = CC.parseSchedule(args.scheduledStart)
        if schedErr then return nil, schedErr end
        scheduledAt = epoch
        scheduledStart = epoch and CC.formatSchedule(epoch) or nil
    end

    state.config = {
        title = title,
        description = sanitizeString(args.description, 400),
        rewardDescription = sanitizeString(args.rewardDescription, 400),
        goal = goal,
        timeLimitHours = timeLimitHours,
        minKillsForReward = minKillsForReward,
        rewardItems = sanitizeRewardItems(args.rewardItems),
        scheduledAt = scheduledAt,
        scheduledStart = scheduledStart,
        repeatDays = CC and CC.parseRepeatDays(args.repeatDays) or 0,
        xpBonusAdd = math.max(0, math.min(10, tonumber(args.xpBonusAdd) or 0)),
        xpBonusHours = math.max(0, math.min(720, tonumber(args.xpBonusHours) or 0)),
    }

    -- Editing the goal mid-cycle can drop it below progress already made;
    -- re-check completion right away instead of waiting on the next kill.
    if state.active and not state.completed and (state.progress.kills or 0) >= goal then
        completeCycle(state)
    elseif state.active and state.completed then
        -- Cycle already completed (goal met, admin has not clicked "Encerrar
        -- desafio" yet) - re-run the reward queue with whatever
        -- rewardItems/minKillsForReward were just saved. Without this, a
        -- prize configured or corrected AFTER the goal was already hit (e.g.
        -- the admin fixed a typo'd item, or the reward list was accidentally
        -- empty at the moment of completion) would never reach contributors
        -- until the next cycle, since completeCycle() only runs once, right
        -- when the goal is crossed.
        queuePendingRewardsForContributors(state)
        syncAllPlayersPersonalized()
    end
    return state.config, nil
end

-- Ranking reply for one player: the top-N rows plus that player's OWN
-- standing in the full list. Without the second half a player outside the top
-- N only ever saw a list they were not on, with no way to tell whether they
-- were 6th or 60th. Only the numbers travel - never the other ~50 rows.
-- selfRank is left nil when the player has no kills logged this cycle (the
-- client draws "ainda nao contribuiu" for that case).
local function buildRankingPayload(state, player)
    local list = buildSortedContributions(state)

    local top = {}
    for i = 1, math.min(TOP_CONTRIBUTORS_LIMIT, #list) do table.insert(top, list[i]) end

    local payload = { topContributors = top, totalContributors = #list }

    local username = usernameOf(player)
    if not username or username == "" then return payload end
    local key = string.lower(username)
    for i, entry in ipairs(list) do
        if string.lower(tostring(entry.username or "")) == key then
            payload.selfRank = i
            payload.selfKills = entry.kills
            break
        end
    end
    return payload
end

local function onClientCommand(module, command, player, args)
    if module ~= MODULE then return end
    args = args or {}

    if command == "RequestSync" then
        syncPlayer(player)
        return
    end

    -- Deliberately separate from RequestSync/Sync: the ranking is only ever
    -- computed and sent when a player actually looks at it (opens the info
    -- panel or switches to its Ranking tab - see TsT_UI_WeekendEvent.lua),
    -- never on the routine progress broadcasts.
    if command == "RequestRanking" then
        sendServerCommand(player, MODULE, "RankingSync", buildRankingPayload(ensureState(), player))
        return
    end

    if command == "SaveIconPos" then
        local username = usernameOf(player)
        if not username then return end
        local x = tonumber(args.x)
        local y = tonumber(args.y)
        if not x or not y then return end
        getIconPositions()[username] = { x = x, y = y }
        return
    end

    -- Any player can claim their own pending reward - not admin-gated, and
    -- deliberately independent of whether a cycle is currently active/completed
    -- (see file header: rewards outlive the cycle they were earned in).
    if command == "ClaimReward" then
        local ok, err = claimPendingRewardsFor(player)
        if not ok then
            sendServerCommand(player, MODULE, "ClaimError", { msg = err or "Nao ha premiacao pendente." })
            -- Also resync: a refusal means this player's cached reward is
            -- gone (claimed elsewhere, or the window closed), so the board
            -- must drop the button instead of offering it again.
            syncPlayer(player)
            return
        end
        sendServerCommand(player, MODULE, "ClaimOk", { msg = "Premiacao resgatada!" })
        syncPlayer(player)
        return
    end

    if not command:find("^Admin") then return end

    if not isAdminPlayer(player) then
        print("[TsT-Weekend] Acao administrativa negada para " .. tostring(player and player:getUsername()) .. " (" .. tostring(command) .. ")")
        sendAdminError(player, "Permissao negada.")
        return
    end

    if command == "AdminSetConfig" then
        dumpFullState("ANTES de aplicar AdminSetConfig")
        local cfg, err = applyConfig(args)
        if not cfg then sendAdminError(player, err) return end
        dumpFullState("DEPOIS de aplicar AdminSetConfig")
        syncAllPlayers()
        -- The personalized payload (with hasPendingReward) does NOT ride on
        -- syncAllPlayers, so a reward just queued by applyConfig's completed-
        -- cycle re-check would otherwise stay invisible until each player
        -- happened to send their own RequestSync.
        syncAllPlayersPersonalized()
        sendAdminOk(player, "Configuracao do desafio atualizada.")
        return
    end

    if command == "AdminStart" then
        startCycle()
        sendAdminOk(player, "Desafio iniciado.")
        return
    end

    if command == "AdminStop" then
        local ok = stopCycle()
        if not ok then sendAdminError(player, "O desafio ja esta encerrado.") return end
        sendAdminOk(player, "Desafio encerrado.")
        return
    end

    print("[TsT-Weekend] Comando administrativo desconhecido de " .. tostring(player and player:getUsername()) .. ": " .. tostring(command))
end

Events.OnZombieDead.Add(onZombieDead)
Events.OnClientCommand.Add(onClientCommand)

-- No OnGameStart / OnPlayerConnect handlers here, deliberately:
--
--   - OnGameStart registers fine on a dedicated server but never fires, so a
--     boot-time seed or diagnostic hung off it is dead code that merely looks
--     alive. cachedCounting is resolved lazily in onZombieDead instead, and
--     the state dump runs on the admin panel's save (a path that does fire).
--   - OnPlayerConnect does not exist in this environment at all (the server
--     log shows the same warning for TsT and RankingZ). It was only ever a
--     push that duplicated what the client already pulls: TsT_UI_WeekendEvent
--     requests a sync on OnCreatePlayer/OnGameStart, on opening the challenge
--     panel, and on opening the mission board's Evento tab. Sync stays
--     pull-only by design - no per-connect traffic, and nothing is lost.
--
-- Ticked as often as the game exposes so a time-limited challenge expires
-- promptly; the actual kill counting happens live in onZombieDead above.
if not addEventHandler("EveryOneMinute", onTick) then
    if not addEventHandler("EveryTenMinutes", onTick) then
        addEventHandler("EveryHours", onTick)
    end
end

-- Agenda tab of the admin panel (TsT_ChallengeCalendar.lua "TsT_Schedule").
if TsT.ChallengeCalendar and TsT.ChallengeCalendar.register then
    TsT.ChallengeCalendar.register("weekend", { getState = ensureState, start = startCycle, sync = syncAllPlayers })
end

print("[TsT] TsT_WeekendEvent.lua carregado.")
