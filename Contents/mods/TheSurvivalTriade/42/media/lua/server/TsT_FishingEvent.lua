-- ============================================================
-- TsT_FishingEvent.lua - Standalone admin-controlled global fishing challenge
-- Mod: The Survival Triade | Build 42
--
-- Self-contained feature, same idiom as TsT_WeekendEvent.lua: does NOT touch
-- TsT.ProgressionManager, TsT.EventManager or any other TsT module. Own
-- ModData store ("TsT_FishingEvent"), own network module ("TsT_Fishing"), own
-- admin tab ("Pesca Global" in TsT_UI_AdminPanel.lua). Deleting this file plus
-- its client counterpart (TsT_UI_FishingEvent.lua) and TsT_FishingIcon.png is
-- a full, clean removal.
--
-- Concept: every player on the server shares one goal - total KG of fish
-- actually CAUGHT (rod + reel minigame), not found in containers or the
-- world. Name, description, prize, weight goal and an optional time limit are
-- admin-panel-driven; start/stop is explicit admin action, same as the kill
-- challenge.
--
-- Catch vs. found: the vanilla fishing minigame stamps modData
-- "fishing_FishHandItem" (and "fishing_FishSize", the length in cm) on the
-- item ONLY inside Fishing.Fish:createFish (media/lua/shared/Fishing/Fish.lua)
-- - loot distributions never set that modData on a fish item. So checking it
-- on the exact item instance that just entered the player's inventory is a
-- reliable, server-side signal that this specific fish was really fished,
-- never a false positive from a fish found in a crate/fridge/corpse.
--
-- There is no vanilla "OnFishCaught" event, so this hooks the one point that
-- IS server-authoritative for every real catch: ISPickupFishAction:serverStart
-- (media/lua/shared/TimedActions/Fishing/TimedActions/ISPickupFishAction.lua).
-- That function's emulateAnimEvent(...,100,...) call resolves synchronously
-- to 100% progress, which is what actually runs self.character:getInventory()
-- :AddItem(self.item) inside PickupFishUpdate - so by the time the original
-- serverStart returns, self.item is the real, fully-populated fish item
-- (custom weight already set) sitting in the angler's inventory. Standard
-- monkey-patch technique (save the original, wrap it), same approach
-- TsT_UI_AdminPanel.lua already uses on ISAdminPanelUI.create/updateButtons/
-- onOptionMouseDown - proven to coexist with other mods patching the same
-- vanilla functions, as long as everyone chains through the saved original
-- instead of clobbering it.
--
-- Trust note: fish weight/species are rolled CLIENT-SIDE (Bobber:update ->
-- Fishing.Fish:new) and only replicated to the server via
-- Events.OnFishingActionMPUpdate, which the server accepts without
-- revalidating the roll. That is the exact same trust boundary vanilla
-- already uses for this catch's own Fishing XP (serverStart's addXp call
-- reads that same client-supplied fishing_FishSize) - this event does not
-- introduce a new exploit surface, just inherits the existing one.
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.FishingEvent = {}

local STORE = "TsT_FishingEvent"
local MODULE = "TsT_Fishing"

local DEFAULT_TITLE = "Torneio de Pesca"
local DEFAULT_DESCRIPTION = "Evento global do servidor: todo peixe pescado de verdade (vara + carretel, nao encontrado por ai) soma seu peso para uma meta compartilhada."
local DEFAULT_REWARD_DESCRIPTION = "Se a meta for atingida, peca ao admin para ativar o bonus combinado (ex.: XP em dobro)."
-- ~40-100 capturas de um grupo de 5-8 jogadores ativos, assumindo peixes
-- pequenos/medios (a maioria dos peixes fica bem abaixo do teto de 20.45kg
-- do jogo) - mesma logica de "meta calibrada pro grupo" do Desafio Global.
local DEFAULT_GOAL = 60

-- Same manual-claim window/idiom as TsT_WeekendEvent.lua - see that file for
-- the full reasoning (measured from cycle CLOSE, not from when queued).
local REWARD_CLAIM_WINDOW_HOURS = 48
local REWARD_CLAIM_WINDOW = REWARD_CLAIM_WINDOW_HOURS * 3600

-- Once the goal is met the HUD shows "Concluido!" for this long and then the
-- cycle closes on its own (onTick) - no admin click needed any more. Closing
-- is what starts the 48h claim window and frees the slot for the next
-- scheduled occurrence (TsT_ChallengeCalendar skips while one is active).
local AUTO_CLOSE_AFTER_COMPLETE = 5 * 60

local function addEventHandler(eventName, handler)
    local event = Events and Events[eventName] or nil
    if event and event.Add then
        event.Add(handler)
        return true
    end
    print("[TsT-Fishing] AVISO: Events." .. tostring(eventName) .. " indisponivel neste ambiente - handler NAO registrado.")
    return false
end

-- ------------------------------------------------------------
-- Small validation helpers (duplicated from TsT_WeekendEvent.lua rather than
-- shared - on purpose, see file header on self-containment).
-- ------------------------------------------------------------

-- Same ModData-array-becomes-non-sequence caveat as TsT_WeekendEvent.lua's
-- normalizeList - see that file's comment for the full explanation (Kahlua
-- has no `next`, and rehydrated numeric-keyed tables can fail ipairs/#).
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

local function roundKg(value)
    value = tonumber(value) or 0
    return math.floor(value * 100 + 0.5) / 100
end

local function formatKg(value)
    return string.format("%.2f", roundKg(value))
end

-- top3Only marks an item as reserved for the cycle's top 3 contributors (by
-- total kg) instead of everyone who contributed - see queuePendingRewardsForContributors.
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
        minWeightForReward = 0, -- 0 = sem minimo pessoal (kg)
        rewardItems = {},
    }
end

local function ensureState()
    local data = ModData.getOrCreate(STORE)
    if data.cycleId == nil then
        data.active = false
        data.cycleId = 0
        data.progress = { weightKg = 0 }
        data.completed = false
        data.completedAt = nil
        data.startedAt = nil
        data.config = defaultConfig()
        data.contributions = {}
        data.pendingRewards = {}
        -- Whether this cycle's rewards were already queued - see closeCycle
        -- and completeCycle. Needed because a goal<=0 ("sem meta") cycle has
        -- no "meta atingida" moment to hang queuePendingRewardsForContributors
        -- off of; it queues on close instead, and this flag stops that from
        -- happening twice (e.g. if the tick that expires it and a manual
        -- admin stop somehow raced).
        data.rewardsQueued = false
    end
    data.config = data.config or defaultConfig()
    data.contributions = data.contributions or {}
    data.pendingRewards = data.pendingRewards or {}
    return data
end

-- Top-N ranking for the current cycle, sorted by total kg contributed desc
-- (ties broken by name). Same "who's carrying the event" glance as the kill
-- challenge's ranking, just weighed in kg instead of counted in kills.
local TOP_CONTRIBUTORS_LIMIT = 5

local function buildSortedContributions(state)
    local list = {}
    for _, entry in pairs(state.contributions or {}) do
        table.insert(list, { username = entry.username, weightKg = entry.weightKg, catches = entry.catches })
    end
    table.sort(list, function(a, b)
        if a.weightKg == b.weightKg then return string.lower(a.username) < string.lower(b.username) end
        return a.weightKg > b.weightKg
    end)
    return list
end

-- Tri-state cached flag, same lazy-resolve idiom as TsT_WeekendEvent.lua's
-- cachedCounting: OnGameStart does not fire on a dedicated server, so this
-- resolves itself on the hook's first real call instead of staying nil (and
-- therefore never counting) until some event that never comes.
local cachedCounting = nil

local function broadcastAnnounce(msg, r, g, b)
    local players = getOnlinePlayers()
    if not players then return end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then
            sendServerCommand(p, MODULE, "Announce", { msg = msg, r = r, g = g, b = b })
        end
    end
    print("[TsT-Fishing] " .. msg)
end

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
        progress = roundKg(state.progress and state.progress.weightKg or 0),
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
        minWeightForReward = tonumber(cfg.minWeightForReward) or 0,
        claimWindowHours = REWARD_CLAIM_WINDOW_HOURS,
        -- Biggest single fish of the WHOLE cycle so far (across every
        -- contributor), one per metric - a flavour highlight, not tied to
        -- the ranking. Both nil until someone lands the first real catch of
        -- the cycle.
        cycleRecordWeight = state.cycleRecordWeight,
        cycleRecordLength = state.cycleRecordLength,
        -- topContributors deliberately NOT included - see RequestRanking
        -- below, same reasoning as TsT_WeekendEvent.lua's buildSyncPayload.
    }
end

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

-- Same merged-across-cycles pending-reward summary as TsT_WeekendEvent.lua's
-- buildPendingRewardSummary - see that file for the full reasoning.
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
        payload.pendingRewardDeadline = deadline
        payload.pendingRewardTimeLeft = deadline and math.max(0, deadline - TsT.getTimestamp()) or nil
    end
    sendServerCommand(p, MODULE, "Sync", payload)
end

local function syncAllPlayersPersonalized()
    local players = getOnlinePlayers()
    if not players then return end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then syncPlayer(p) end
    end
end

local function syncAllPlayers()
    local players = getOnlinePlayers()
    if not players then return end
    local payload = buildSyncPayload()
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then sendServerCommand(p, MODULE, "Sync", payload) end
    end
end

local lastSyncedSignature = nil
local SYNC_MIN_INTERVAL = 3

-- Same time-based-only rate limiter as TsT_WeekendEvent.lua's Throttle - see
-- that file's comment for why a "N accumulated" escape hatch is a trap. Fish
-- catches are far rarer than zombie kills (each one takes several real
-- seconds of minigame), so this limiter is mostly headroom here, but the
-- shape is kept identical for consistency and because it costs nothing idle.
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

-- Same two admin-configured gates as TsT_WeekendEvent.lua's
-- queuePendingRewardsForContributors, just in kg instead of kills:
--   - minWeightForReward: a contributor needs at least this many personal kg
--     THIS cycle to receive ANY reward. 0 means no minimum.
--   - each reward item's top3Only flag: true restricts that item to the 3
--     contributors with the most kg this cycle.
local function queuePendingRewardsForContributors(state)
    local rewardItems = normalizeList(state.config.rewardItems)
    if #rewardItems == 0 then
        print("[TsT-Fishing] Ciclo " .. tostring(state.cycleId) .. " concluido - nenhuma premiacao enfileirada: config.rewardItems esta vazio.")
        return
    end

    local minWeight = tonumber(state.config.minWeightForReward) or 0
    local eligible = {}
    local ranked = {}
    for key, entry in pairs(state.contributions or {}) do
        if minWeight <= 0 or (entry.weightKg or 0) >= minWeight then
            eligible[key] = true
            table.insert(ranked, { key = key, username = entry.username, weightKg = entry.weightKg })
        end
    end
    if isEmptyTable(eligible) then
        local total = 0
        for _ in pairs(state.contributions or {}) do total = total + 1 end
        print("[TsT-Fishing] Ciclo " .. tostring(state.cycleId) .. " concluido - NINGUEM elegivel. " ..
            "contributions=" .. tostring(total) .. " jogador(es), minWeightForReward=" .. tostring(minWeight) ..
            "kg, capturas sem username neste ciclo=" .. tostring(state.uncreditedCatches or 0) .. ".")
        return
    end

    table.sort(ranked, function(a, b)
        if a.weightKg == b.weightKg then return string.lower(a.username) < string.lower(b.username) end
        return a.weightKg > b.weightKg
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
        print("[TsT-Fishing] Ciclo " .. tostring(state.cycleId) .. " concluido - premiacao enfileirada para: " .. table.concat(queuedUsernames, ", "))
    else
        print("[TsT-Fishing] Ciclo " .. tostring(state.cycleId) .. " concluido - ninguem elegivel para premiacao (minWeightForReward=" .. tostring(minWeight) .. "kg).")
    end
end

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
        print("[TsT-Fishing] " .. username .. " tentou resgatar " .. tostring(expired) .. " premiacao(oes) com prazo vencido - descartada(s).")
        return false, "O prazo de " .. tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h para resgatar esta premiacao ja terminou."
    end
    print("[TsT-Fishing] " .. username .. " resgatou premiacao: " .. table.concat(claimedDesc, ", "))
    return true, nil
end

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
        print("[TsT-Fishing] " .. tostring(stamped) .. " premiacao(oes) pendente(s) entraram no prazo de " ..
            tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h para resgate na aba Evento.")
    end
    return stamped
end

local function closeCycle(state, now)
    now = now or TsT.getTimestamp()
    state.active = false
    state.closedAt = now
    state.closedWall = os.time()
    cachedCounting = false
    -- A "sem meta" cycle (goal <= 0) never passes through completeCycle - it
    -- has no weight target to reach, so closing it (time limit or admin
    -- stop) IS its completion moment, and rewards are queued right here
    -- instead. rewardsQueued guards against double-queueing a cycle that
    -- already got its rewards from completeCycle (goal > 0, reached earlier).
    local goal = tonumber(state.config.goal) or 0
    if goal <= 0 and not state.rewardsQueued then
        state.rewardsQueued = true
        queuePendingRewardsForContributors(state)
    end
    stampClaimDeadlines(state, now)
end

local function purgeExpiredData(state, now)
    now = now or TsT.getTimestamp()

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
            print("[TsT-Fishing] Premiacao nao resgatada em " .. tostring(REWARD_CLAIM_WINDOW_HOURS) ..
                "h removida: jogador=" .. tostring(key) .. " ciclo=" .. tostring(cycleId) .. ".")
        end
        if isEmptyTable(cycles) then table.insert(emptyKeys, key) end
    end
    for _, key in ipairs(emptyKeys) do state.pendingRewards[key] = nil end

    local wiped = false
    if not state.active and state.closedAt and now >= (state.closedAt + REWARD_CLAIM_WINDOW)
        and isEmptyTable(state.pendingRewards) then
        state.contributions = {}
        state.uncreditedCatches = 0
        state.progress = { weightKg = 0 }
        state.completed = false
        state.completedAt = nil
        state.startedAt = nil
        state.closedAt = nil
        state.startedWall = nil
        state.closedWall = nil
        state.cycleRecordWeight = nil
        state.cycleRecordLength = nil
        wiped = true
        print("[TsT-Fishing] Ciclo " .. tostring(state.cycleId) .. ": prazo de resgate encerrado - " ..
            "dados do ciclo (contribuicoes, progresso, premiacoes) removidos do ModData.")
    end

    if removed > 0 or wiped then syncAllPlayersPersonalized() end
    return removed, wiped
end

-- Only reached for a goal > 0 cycle whose progress just hit that goal (see
-- registrarCaptura/applyConfig) - a "sem meta" cycle never calls this, its
-- rewards queue from closeCycle instead (see that function's comment).
local function completeCycle(state)
    state.completed = true
    state.completedAt = TsT.getTimestamp()
    -- Reward: temporary server-wide XP bonus, when configured (TsT_XpBonus.lua).
    if TsT.XpBonus and TsT.XpBonus.grantFromConfig then pcall(TsT.XpBonus.grantFromConfig, state.config) end
    if not state.rewardsQueued then
        state.rewardsQueued = true
        queuePendingRewardsForContributors(state)
    end
    local claimHint = (#(state.config.rewardItems or {}) > 0)
        and (" Quem contribuiu e atingiu os requisitos ja pode resgatar a premiacao na aba Evento do mod de missoes" ..
             " - continua disponivel por " .. tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h depois que o evento for encerrado.")
        or ""
    broadcastAnnounce(
        (state.config.title or DEFAULT_TITLE) .. " CONCLUIDO! " .. formatKg(state.progress.weightKg or 0) .. "kg / " .. tostring(state.config.goal or DEFAULT_GOAL) ..
        "kg de peixe pescado." .. claimHint .. "",
        245, 205, 90)
    syncAllPlayersPersonalized()
end

local function startCycle()
    local state = ensureState()
    state.active = true
    state.cycleId = (state.cycleId or 0) + 1
    state.progress = { weightKg = 0 }
    state.completed = false
    state.completedAt = nil
    state.startedAt = TsT.getTimestamp()
    state.startedWall = os.time()
    state.closedWall = nil
    state.contributions = {}
    state.uncreditedCatches = 0
    state.cycleRecordWeight = nil
    state.cycleRecordLength = nil
    state.closedAt = nil
    state.rewardsQueued = false
    stampClaimDeadlines(state)
    cachedCounting = true
    local goal = tonumber(state.config.goal) or 0
    local goalTxt = goal > 0 and (" - meta: " .. tostring(goal) .. "kg de peixe.") or " - sem meta de peso, valendo pelo ranking ate o admin encerrar."
    broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " comecou! Pesquem juntos" .. goalTxt, 220, 180, 80)
    syncAllPlayers()
end

local function stopCycle()
    local state = ensureState()
    if not state.active then return false end
    closeCycle(state)
    -- Whether a reward is waiting is what actually matters here, not the
    -- "meta atingida" flag - a "sem meta" cycle just queued its rewards
    -- inside closeCycle above and never sets state.completed at all.
    if isEmptyTable(state.pendingRewards) then
        broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " foi encerrado pelo admin.", 200, 120, 120)
    else
        broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " encerrado! Quem tem premiacao pendente tem " ..
            tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h para resgatar na aba Evento do mod de missoes.", 245, 205, 90)
    end
    syncAllPlayersPersonalized()
    return true
end

local function onTick()
    local state = ensureState()
    if TsT.ChallengeCalendar then TsT.ChallengeCalendar.tick("fishing", state, startCycle) end
    local now = TsT.getTimestamp()

    if state.active and not state.completed then
        local expiresAt = getExpiresAt(state)
        if expiresAt and now >= expiresAt then
            closeCycle(state, now)
            local goal = tonumber(state.config.goal) or 0
            if goal > 0 then
                broadcastAnnounce(
                    (state.config.title or DEFAULT_TITLE) .. " expirou sem atingir a meta (" .. formatKg(state.progress.weightKg or 0) .. "kg / " .. tostring(goal) .. "kg).",
                    200, 120, 120)
            else
                broadcastAnnounce(
                    (state.config.title or DEFAULT_TITLE) .. " - tempo esgotado! Total pescado: " .. formatKg(state.progress.weightKg or 0) ..
                    "kg. Confira o Ranking - quem tem premiacao pendente tem " .. tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h para resgatar na aba Evento.",
                    245, 205, 90)
            end
            syncAllPlayersPersonalized()
        end
    end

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

    local signature = tostring(state.active == true) .. "|" ..
        tostring(state.completed == true) .. "|" ..
        tostring(state.cycleId or 0)
    if signature ~= lastSyncedSignature then
        lastSyncedSignature = signature
        syncAllPlayers()
        Throttle.last = os.time()
        Throttle.dirty = false
    else
        flushProgressSync()
    end
end

-- Credits one catch to the angler's contribution entry, keyed by lowercase
-- username (display casing kept in the entry itself). Returns false when the
-- catch could not be attributed to a username - still counted toward the
-- shared goal by the caller, same policy as TsT_WeekendEvent.lua's
-- creditContribution/uncreditedKills, just logged under its own counter here.
local function creditContribution(state, username, weightKg)
    local key = string.lower(username)
    local entry = state.contributions[key]
    if not entry then
        entry = { username = username, weightKg = 0, catches = 0 }
        state.contributions[key] = entry
    end
    entry.weightKg = entry.weightKg + weightKg
    entry.catches = entry.catches + 1
end

-- Species label for logs/records: prefers the item's own display name (which
-- the vanilla fishing script already dresses up with size + length for
-- variable-size species, e.g. "Robalo Grande - 32cm"), falls back to the raw
-- item type if that ever throws.
local function fishLabel(item)
    local ok, name = pcall(function() return item:getDisplayName() end)
    if ok and name and name ~= "" then return name end
    local ok2, fullType = pcall(function() return item:getFullType() end)
    if ok2 and fullType then return fullType end
    return "Peixe"
end

-- The actual hook target: called from the ISPickupFishAction:serverStart
-- patch below with the angler and the exact fish item that just landed in
-- their inventory. Guarded against the challenge being off/completed the
-- same way onZombieDead is in TsT_WeekendEvent.lua.
local function registrarCaptura(character, item)
    if cachedCounting == nil then
        local seed = ensureState()
        cachedCounting = seed.active == true and seed.completed ~= true
    end
    if not cachedCounting then return end
    local state = ensureState()
    if not state.active or state.completed then return end

    local weightLb = 0
    local ok = pcall(function() weightLb = item:getActualWeight() end)
    if not ok or not weightLb or weightLb <= 0 then return end
    -- Game stores fish weight as kg*2.2 (setActualWeight in Fish.lua) - undo
    -- that to report the same kg figure the fishing script rolled. Soft
    -- dependency on the separate "Improved Fishing" mod: when its
    -- ShowWeightInKg sandbox option is on, that mod already converts the
    -- item's weight to real KG at catch time (Fishing.Fish:createFish,
    -- before this item is ever replicated to the server) - dividing by 2.2
    -- again here would silently corrupt every weight in the tournament. No
    -- error if that mod isn't installed (SandboxVars.ImprovedFishing is nil).
    local okImproved, improvedFishingKg = pcall(function()
        return SandboxVars.ImprovedFishing and SandboxVars.ImprovedFishing.ShowWeightInKg
    end)
    local weightKg = (okImproved and improvedFishingKg) and roundKg(weightLb) or roundKg(weightLb / 2.2)
    if weightKg <= 0 then return end

    local label = fishLabel(item)
    local lengthCm = tonumber(item:getModData() and item:getModData().fishing_FishSize) or nil

    local username = usernameOf(character)
    if username and username ~= "" then
        creditContribution(state, username, weightKg)
    else
        state.uncreditedCatches = (state.uncreditedCatches or 0) + 1
        if state.uncreditedCatches == 1 then
            print("[TsT-Fishing] AVISO: captura contabilizada na meta mas SEM username - nao entra em contributions nem na premiacao. " ..
                "getUsername() retornou vazio/nil para o pescador (ciclo " .. tostring(state.cycleId) .. ").")
        end
    end

    -- Cycle records: biggest single fish landed this cycle, regardless of who
    -- caught it. Tracked separately by weight and by length, since a longer
    -- fish is not necessarily the heaviest one (and vice versa) - showing
    -- only one metric made the other look "wrong" to players comparing by
    -- the cm figure. Purely a flavour highlight (not used for ranking or
    -- reward gating), broadcast once per metric when beaten so it doesn't
    -- spam every catch.
    if not state.cycleRecordWeight or weightKg > (state.cycleRecordWeight.weightKg or 0) then
        state.cycleRecordWeight = { username = username or "?", species = label, weightKg = weightKg, lengthCm = lengthCm }
        if username and username ~= "" then
            broadcastAnnounce(username .. " fisgou o peixe mais pesado do ciclo: " .. label .. " (" .. formatKg(weightKg) .. "kg)!", 120, 200, 255)
        end
    end
    if lengthCm and (not state.cycleRecordLength or lengthCm > (state.cycleRecordLength.lengthCm or 0)) then
        state.cycleRecordLength = { username = username or "?", species = label, weightKg = weightKg, lengthCm = lengthCm }
        if username and username ~= "" then
            broadcastAnnounce(username .. " fisgou o peixe mais comprido do ciclo: " .. label .. " (" .. tostring(lengthCm) .. "cm)!", 120, 200, 255)
        end
    end

    -- goal <= 0 means "sem meta" (torneio guiado so por tempo/admin, see
    -- applyConfig) - progress still accumulates, uncapped, purely for display
    -- and ranking, but never triggers completeCycle on its own.
    local goal = tonumber(state.config.goal) or 0
    if goal > 0 then
        state.progress.weightKg = math.min(goal, (state.progress.weightKg or 0) + weightKg)
        if state.progress.weightKg >= goal then
            completeCycle(state)
            return
        end
    else
        state.progress.weightKg = (state.progress.weightKg or 0) + weightKg
    end
    markProgressDirty()
end

-- ------------------------------------------------------------
-- Admin commands (own module, "TsT_Fishing" - kept out of TsT_AdminManager.lua
-- on purpose, so this feature stays deletable as just its own files).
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
    -- 0 = "sem meta" (torneio guiado so por tempo/admin - see registrarCaptura
    -- and closeCycle) - unlike title, a missing/zero goal is a valid choice,
    -- not an error. Only guards against a negative value slipping through.
    local goal = math.max(0, roundKg(args.goal))
    local timeLimitHours = math.max(0, tonumber(args.timeLimitHours) or 0)
    local minWeightForReward = math.max(0, roundKg(args.minWeightForReward))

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
        minWeightForReward = minWeightForReward,
        rewardItems = sanitizeRewardItems(args.rewardItems),
        scheduledAt = scheduledAt,
        scheduledStart = scheduledStart,
        repeatDays = CC and CC.parseRepeatDays(args.repeatDays) or 0,
        xpBonusAdd = math.max(0, math.min(10, tonumber(args.xpBonusAdd) or 0)),
        xpBonusHours = math.max(0, math.min(720, tonumber(args.xpBonusHours) or 0)),
    }

    -- Editing the goal mid-cycle can drop it below progress already made;
    -- re-check completion right away instead of waiting on the next catch.
    -- Guarded to goal > 0 - a "sem meta" cycle has nothing to reach, so this
    -- must never fire just because progress (>= 0) is naturally >= a goal of 0.
    if state.active and not state.completed and goal > 0 and (state.progress.weightKg or 0) >= goal then
        completeCycle(state)
    elseif state.active and state.completed then
        queuePendingRewardsForContributors(state)
        syncAllPlayersPersonalized()
    end
    return state.config, nil
end

-- Same top-N + self-placement shape as TsT_WeekendEvent.lua's
-- buildRankingPayload - see that file for the reasoning.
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
            payload.selfWeightKg = entry.weightKg
            payload.selfCatches = entry.catches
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

    if command == "ClaimReward" then
        local ok, err = claimPendingRewardsFor(player)
        if not ok then
            sendServerCommand(player, MODULE, "ClaimError", { msg = err or "Nao ha premiacao pendente." })
            syncPlayer(player)
            return
        end
        sendServerCommand(player, MODULE, "ClaimOk", { msg = "Premiacao resgatada!" })
        syncPlayer(player)
        return
    end

    if not command:find("^Admin") then return end

    if not isAdminPlayer(player) then
        print("[TsT-Fishing] Acao administrativa negada para " .. tostring(player and player:getUsername()) .. " (" .. tostring(command) .. ")")
        sendAdminError(player, "Permissao negada.")
        return
    end

    if command == "AdminSetConfig" then
        local cfg, err = applyConfig(args)
        if not cfg then sendAdminError(player, err) return end
        syncAllPlayers()
        syncAllPlayersPersonalized()
        sendAdminOk(player, "Configuracao do torneio atualizada.")
        return
    end

    if command == "AdminStart" then
        startCycle()
        sendAdminOk(player, "Torneio iniciado.")
        return
    end

    if command == "AdminStop" then
        local ok = stopCycle()
        if not ok then sendAdminError(player, "O torneio ja esta encerrado.") return end
        sendAdminOk(player, "Torneio encerrado.")
        return
    end

    print("[TsT-Fishing] Comando administrativo desconhecido de " .. tostring(player and player:getUsername()) .. ": " .. tostring(command))
end

Events.OnClientCommand.Add(onClientCommand)

if not addEventHandler("EveryOneMinute", onTick) then
    if not addEventHandler("EveryTenMinutes", onTick) then
        addEventHandler("EveryHours", onTick)
    end
end

-- ------------------------------------------------------------
-- Fishing catch hook: monkey-patch ISPickupFishAction:serverStart (see file
-- header for why this is the point that is both server-authoritative and
-- carries the fully-populated fish item). Guarded so a load-order surprise
-- prints a warning instead of throwing - same defensive style as
-- addEventHandler above.
-- ------------------------------------------------------------

if not ISPickupFishAction then
    print("[TsT-Fishing] AVISO: ISPickupFishAction indisponivel neste ambiente - hook de captura de peixe NAO instalado.")
else
    local originalServerStart = ISPickupFishAction.serverStart
    function ISPickupFishAction:serverStart()
        originalServerStart(self)
        local ok, err = pcall(function()
            -- self.isFish distinguishes a real fish from "lixo de pesca"
            -- (old boots etc.) - only real fish count toward the tournament.
            if self.isFish and self.item and self.character then
                registrarCaptura(self.character, self.item)
            end
        end)
        if not ok then
            print("[TsT-Fishing] ERRO no hook de captura de peixe: " .. tostring(err))
        end
    end
end

-- Agenda tab of the admin panel (TsT_ChallengeCalendar.lua "TsT_Schedule").
if TsT.ChallengeCalendar and TsT.ChallengeCalendar.register then
    TsT.ChallengeCalendar.register("fishing", { getState = ensureState, start = startCycle, sync = syncAllPlayers })
end

print("[TsT] TsT_FishingEvent.lua carregado.")
