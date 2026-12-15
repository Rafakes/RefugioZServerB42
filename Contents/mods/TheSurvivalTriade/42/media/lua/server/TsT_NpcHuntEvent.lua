-- ============================================================
-- TsT_NpcHuntEvent.lua - Standalone admin-controlled global NPC hunt
-- ("Cacada Global")
-- Mod: The Survival Triade | Build 42
--
-- Same self-contained idiom as TsT_WeekendEvent / TsT_FishingEvent /
-- TsT_DeliveryEvent: own ModData store ("TsT_NpcHuntEvent"), own network
-- module ("TsT_NpcHunt"), own admin sub-tab ("NPCs" in Desafios Globais),
-- schedule/recurrence/calendar through TsT_ChallengeCalendar.
--
-- Concept: every player shares one goal of NPCs killed. Kills come from the
-- NPCZ mod (soft dependency): NPCZ.API.listen fires "died" with the killer
-- (the last player to hit the NPC lately, see NPCZ_11_Registry.markDead).
-- ONLY bandits of the NPCZ events count (record.meta.bandit == true) - an
-- outpost keeper, attendant or mercenary never does, so the event can never
-- reward killing the server's own staff NPCs.
-- Goal 0 = "sem meta": ranking only, closed by the time limit or the admin,
-- rewards queued on close (same rule as the fishing tournament).
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.NpcHuntEvent = {}

local STORE = "TsT_NpcHuntEvent"
local MODULE = "TsT_NpcHunt"

local DEFAULT_TITLE = "Cacada Global"
local DEFAULT_DESCRIPTION = "Evento global do servidor: todo bandido abatido nos eventos de NPC soma para a meta compartilhada."
local DEFAULT_REWARD_DESCRIPTION = "Quem ajudar a limpar os bandos ganha a premiacao quando a meta for atingida."
local DEFAULT_GOAL = 50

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
    print("[TsT-NpcHunt] AVISO: Events." .. tostring(eventName) .. " indisponivel neste ambiente - handler NAO registrado.")
    return false
end

-- ------------------------------------------------------------ helpers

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
        goal = DEFAULT_GOAL,          -- 0 = sem meta (so ranking)
        timeLimitHours = 0,
        minKillsForReward = 0,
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
        data.config = defaultConfig()
        data.contributions = {}
        data.pendingRewards = {}
        data.rewardsQueued = false
    end
    data.config = data.config or defaultConfig()
    data.contributions = data.contributions or {}
    data.pendingRewards = data.pendingRewards or {}
    data.progress = data.progress or { kills = 0 }
    return data
end

local function usernameOf(p)
    if not p or not p.getUsername then return nil end
    local ok, name = pcall(function() return p:getUsername() end)
    if ok then return name end
    return nil
end

local function getIconPositions()
    local data = ensureState()
    data.iconPositions = data.iconPositions or {}
    return data.iconPositions
end

local function onlinePlayers()
    local list = {}
    local players = getOnlinePlayers()
    if players then
        for i = 0, players:size() - 1 do
            local p = players:get(i)
            if p then list[#list + 1] = p end
        end
    end
    return list
end

local function broadcastAnnounce(msg, r, g, b)
    for _, p in ipairs(onlinePlayers()) do
        sendServerCommand(p, MODULE, "Announce", { msg = msg, r = r, g = g, b = b })
    end
    print("[TsT-NpcHunt] " .. msg)
end

local function getExpiresAt(state)
    if not state.startedAt then return nil end
    local hours = tonumber(state.config.timeLimitHours) or 0
    if hours <= 0 then return nil end
    return state.startedAt + math.floor(hours * 3600)
end

local function npczAvailable()
    return NPCZ ~= nil and NPCZ.API ~= nil and NPCZ.API.listen ~= nil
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
        progress = tonumber(state.progress.kills) or 0,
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
        claimWindowHours = REWARD_CLAIM_WINDOW_HOURS,
        npczInstalled = npczAvailable(),
    }
end

local function buildPendingRewardSummary(state, username)
    if not username or username == "" then return false, {}, nil, nil end
    local pending = state.pendingRewards and state.pendingRewards[string.lower(username)]
    if isEmptyTable(pending) then return false, {}, nil, nil end

    local now = TsT.getTimestamp()
    local mergedCounts, order = {}, {}
    local title, deadline, any = nil, nil, false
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
    for _, p in ipairs(onlinePlayers()) do syncPlayer(p) end
end

local function syncAllPlayers()
    local payload = buildSyncPayload()
    for _, p in ipairs(onlinePlayers()) do sendServerCommand(p, MODULE, "Sync", payload) end
end

local lastSyncedSignature = nil
local SYNC_MIN_INTERVAL = 3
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

-- minKillsForReward gates who gets ANY reward; top3Only items go only to the
-- 3 players with the most kills this cycle.
local function queuePendingRewardsForContributors(state)
    local rewardItems = normalizeList(state.config.rewardItems)
    if #rewardItems == 0 then
        print("[TsT-NpcHunt] Ciclo " .. tostring(state.cycleId) .. " concluido - nenhuma premiacao configurada.")
        return
    end
    local minKills = tonumber(state.config.minKillsForReward) or 0
    local eligible, ranked = {}, {}
    for key, entry in pairs(state.contributions or {}) do
        if minKills <= 0 or (entry.kills or 0) >= minKills then
            eligible[key] = true
            table.insert(ranked, { key = key, username = entry.username, kills = entry.kills })
        end
    end
    if isEmptyTable(eligible) then
        print("[TsT-NpcHunt] Ciclo " .. tostring(state.cycleId) .. " concluido - NINGUEM elegivel (minKillsForReward=" .. tostring(minKills) .. ").")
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
        table.insert(ri.top3Only and top3Items or generalItems, { type = ri.type, count = ri.count })
    end

    local queued = {}
    for key in pairs(eligible) do
        local items = {}
        for _, ri in ipairs(generalItems) do table.insert(items, ri) end
        if top3[key] then
            for _, ri in ipairs(top3Items) do table.insert(items, ri) end
        end
        if #items > 0 then
            state.pendingRewards[key] = state.pendingRewards[key] or {}
            state.pendingRewards[key][tostring(state.cycleId)] = { title = state.config.title, rewardItems = items }
            local entry = state.contributions[key]
            table.insert(queued, entry and entry.username or key)
        end
    end
    print("[TsT-NpcHunt] Ciclo " .. tostring(state.cycleId) .. " - premiacao enfileirada para: " .. table.concat(queued, ", "))
end

local function claimPendingRewardsFor(player)
    local state = ensureState()
    local username = usernameOf(player)
    if not username or username == "" then return false, "Jogador invalido." end
    local key = string.lower(username)
    local pending = state.pendingRewards and state.pendingRewards[key]
    if isEmptyTable(pending) then return false, "Nao ha premiacao pendente." end

    local now = TsT.getTimestamp()
    local claimed = 0
    for _, reward in pairs(pending) do
        if not (reward.claimDeadline and now >= reward.claimDeadline) then
            giveItemsToPlayer(player, reward.rewardItems)
            claimed = claimed + 1
        end
    end
    state.pendingRewards[key] = nil
    if claimed == 0 then
        return false, "O prazo de " .. tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h para resgatar esta premiacao ja terminou."
    end
    print("[TsT-NpcHunt] " .. username .. " resgatou " .. tostring(claimed) .. " premiacao(oes).")
    return true, nil
end

local function stampClaimDeadlines(state, now)
    now = now or TsT.getTimestamp()
    for _, cycles in pairs(state.pendingRewards or {}) do
        for _, reward in pairs(cycles or {}) do
            if not reward.claimDeadline then reward.claimDeadline = now + REWARD_CLAIM_WINDOW end
        end
    end
end

local function closeCycle(state, now)
    now = now or TsT.getTimestamp()
    state.active = false
    state.closedAt = now
    state.closedWall = os.time()
    -- "Sem meta" never completes by itself: closing it is its completion.
    if (tonumber(state.config.goal) or 0) <= 0 and not state.rewardsQueued then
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
            if reward.claimDeadline and now >= reward.claimDeadline then table.insert(expired, cycleId) end
        end
        for _, cycleId in ipairs(expired) do
            cycles[cycleId] = nil
            removed = removed + 1
        end
        if isEmptyTable(cycles) then table.insert(emptyKeys, key) end
    end
    for _, key in ipairs(emptyKeys) do state.pendingRewards[key] = nil end

    local wiped = false
    if not state.active and state.closedAt and now >= (state.closedAt + REWARD_CLAIM_WINDOW)
        and isEmptyTable(state.pendingRewards) then
        state.contributions = {}
        state.progress = { kills = 0 }
        state.completed = false
        state.completedAt = nil
        state.startedAt = nil
        state.closedAt = nil
        state.startedWall = nil
        state.closedWall = nil
        wiped = true
    end
    if removed > 0 or wiped then syncAllPlayersPersonalized() end
end

local function completeCycle(state)
    state.completed = true
    state.completedAt = TsT.getTimestamp()
    -- Reward: temporary server-wide XP bonus, when configured (TsT_XpBonus.lua).
    if TsT.XpBonus and TsT.XpBonus.grantFromConfig then pcall(TsT.XpBonus.grantFromConfig, state.config) end
    if not state.rewardsQueued then
        state.rewardsQueued = true
        queuePendingRewardsForContributors(state)
    end
    local claimHint = (#normalizeList(state.config.rewardItems) > 0)
        and (" Quem contribuiu ja pode resgatar a premiacao na aba Evento do mod de missoes - disponivel por " ..
             tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h depois que o evento for encerrado.")
        or ""
    broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " - META ATINGIDA! " .. tostring(state.progress.kills or 0) ..
        " bandidos abatidos." .. claimHint, 245, 205, 90)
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
    state.closedAt = nil
    state.rewardsQueued = false
    stampClaimDeadlines(state)
    local goal = tonumber(state.config.goal) or 0
    local goalTxt = goal > 0 and (" - meta: " .. tostring(goal) .. " bandidos.") or " - sem meta, valendo pelo ranking ate o encerramento."
    broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " comecou! Cacem os bandidos" .. goalTxt, 220, 180, 80)
    if not npczAvailable() then
        print("[TsT-NpcHunt] AVISO: mod NPCZ nao encontrado - nenhuma morte de NPC sera contada.")
    end
    syncAllPlayers()
end

local function stopCycle()
    local state = ensureState()
    if not state.active then return false end
    closeCycle(state)
    if isEmptyTable(state.pendingRewards) then
        broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " foi encerrado pelo admin.", 200, 120, 120)
    else
        broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " encerrado! Quem tem premiacao pendente tem " ..
            tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h para resgatar na aba Evento do mod de missoes.", 245, 205, 90)
    end
    syncAllPlayersPersonalized()
    return true
end

-- ------------------------------------------------------------ contagem (NPCZ)

local function creditKill(killerName, record)
    local state = ensureState()
    if not state.active or state.completed then return end
    local key = string.lower(killerName)
    local entry = state.contributions[key]
    if not entry then
        entry = { username = killerName, kills = 0 }
        state.contributions[key] = entry
    end
    entry.kills = entry.kills + 1

    local goal = tonumber(state.config.goal) or 0
    if goal > 0 then
        state.progress.kills = math.min(goal, (tonumber(state.progress.kills) or 0) + 1)
        if state.progress.kills >= goal then
            completeCycle(state)
            return
        end
    else
        state.progress.kills = (tonumber(state.progress.kills) or 0) + 1
    end
    markProgressDirty()
end

local function onNpczEvent(event, record, detail)
    if event ~= "died" or type(record) ~= "table" or type(detail) ~= "table" then return end
    if not detail.killer or detail.killer == "" then return end
    -- Only the bandits of NPCZ events: never an outpost's own staff.
    if not (type(record.meta) == "table" and record.meta.bandit == true) then return end
    local ok, err = pcall(creditKill, tostring(detail.killer), record)
    if not ok then print("[TsT-NpcHunt] ERRO ao contar morte de NPC: " .. tostring(err)) end
end

-- NPCZ may load after this file, so registration is retried from the tick
-- until it succeeds (once).
local listening = false
local function ensureListening()
    if listening or not npczAvailable() then return end
    listening = NPCZ.API.listen(onNpczEvent) and true or false
    if listening then print("[TsT-NpcHunt] Conectado ao NPCZ: mortes de bandidos contam para a Cacada Global.") end
end

-- ------------------------------------------------------------ tick

local function onTick()
    local state = ensureState()
    ensureListening()
    if TsT.ChallengeCalendar then TsT.ChallengeCalendar.tick("npchunt", state, startCycle) end
    local now = TsT.getTimestamp()

    if state.active and not state.completed then
        local expiresAt = getExpiresAt(state)
        if expiresAt and now >= expiresAt then
            closeCycle(state, now)
            local goal = tonumber(state.config.goal) or 0
            if goal > 0 then
                broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " expirou sem atingir a meta (" ..
                    tostring(state.progress.kills or 0) .. "/" .. tostring(goal) .. ").", 200, 120, 120)
            else
                broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " - tempo esgotado! " .. tostring(state.progress.kills or 0) ..
                    " bandidos abatidos. Quem tem premiacao pendente tem " .. tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h para resgatar.", 245, 205, 90)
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

    local signature = tostring(state.active == true) .. "|" .. tostring(state.completed == true) .. "|" .. tostring(state.cycleId or 0)
    if signature ~= lastSyncedSignature then
        lastSyncedSignature = signature
        syncAllPlayers()
        Throttle.last = os.time()
        Throttle.dirty = false
    else
        flushProgressSync()
    end
end

-- ------------------------------------------------------------ comandos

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
    local goal = math.max(0, math.floor(tonumber(args.goal) or 0))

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
        timeLimitHours = math.max(0, tonumber(args.timeLimitHours) or 0),
        minKillsForReward = math.max(0, math.floor(tonumber(args.minKillsForReward) or 0)),
        rewardItems = sanitizeRewardItems(args.rewardItems),
        scheduledAt = scheduledAt,
        scheduledStart = scheduledStart,
        repeatDays = CC and CC.parseRepeatDays(args.repeatDays) or 0,
        xpBonusAdd = math.max(0, math.min(10, tonumber(args.xpBonusAdd) or 0)),
        xpBonusHours = math.max(0, math.min(720, tonumber(args.xpBonusHours) or 0)),
    }

    if state.active and not state.completed and goal > 0 and (tonumber(state.progress.kills) or 0) >= goal then
        completeCycle(state)
    elseif state.active and state.completed then
        queuePendingRewardsForContributors(state)
        syncAllPlayersPersonalized()
    end
    return state.config, nil
end

local TOP_CONTRIBUTORS_LIMIT = 5

local function buildRankingPayload(state, player)
    local list = {}
    for _, entry in pairs(state.contributions or {}) do
        table.insert(list, { username = entry.username, kills = entry.kills })
    end
    table.sort(list, function(a, b)
        if a.kills == b.kills then return string.lower(a.username) < string.lower(b.username) end
        return a.kills > b.kills
    end)
    local top = {}
    for i = 1, math.min(TOP_CONTRIBUTORS_LIMIT, #list) do table.insert(top, list[i]) end
    local payload = { topContributors = top, totalContributors = #list }
    local username = usernameOf(player)
    if username and username ~= "" then
        local key = string.lower(username)
        for i, entry in ipairs(list) do
            if string.lower(tostring(entry.username or "")) == key then
                payload.selfRank = i
                payload.selfKills = entry.kills
                break
            end
        end
    end
    return payload
end

local function onClientCommand(module, command, player, args)
    if module ~= MODULE then return end
    args = args or {}

    if command == "RequestSync" then syncPlayer(player) return end
    if command == "RequestRanking" then
        sendServerCommand(player, MODULE, "RankingSync", buildRankingPayload(ensureState(), player))
        return
    end
    if command == "SaveIconPos" then
        local username = usernameOf(player)
        local x, y = tonumber(args.x), tonumber(args.y)
        if username and x and y then getIconPositions()[username] = { x = x, y = y } end
        return
    end
    if command == "ClaimReward" then
        local ok, err = claimPendingRewardsFor(player)
        if not ok then
            sendServerCommand(player, MODULE, "ClaimError", { msg = err or "Nao ha premiacao pendente." })
        else
            sendServerCommand(player, MODULE, "ClaimOk", { msg = "Premiacao resgatada!" })
        end
        syncPlayer(player)
        return
    end

    if not command:find("^Admin") then return end
    if not isAdminPlayer(player) then
        sendAdminError(player, "Permissao negada.")
        return
    end

    if command == "AdminSetConfig" then
        local cfg, err = applyConfig(args)
        if not cfg then sendAdminError(player, err) return end
        syncAllPlayers()
        syncAllPlayersPersonalized()
        sendAdminOk(player, "Configuracao da cacada atualizada.")
        return
    end
    if command == "AdminStart" then
        startCycle()
        sendAdminOk(player, npczAvailable() and "Cacada iniciada." or "Cacada iniciada, mas o mod NPCZ nao foi encontrado: nenhuma morte sera contada.")
        return
    end
    if command == "AdminStop" then
        if not stopCycle() then sendAdminError(player, "A cacada ja esta encerrada.") return end
        sendAdminOk(player, "Cacada encerrada.")
        return
    end
end

Events.OnClientCommand.Add(onClientCommand)

if not addEventHandler("EveryOneMinute", onTick) then
    if not addEventHandler("EveryTenMinutes", onTick) then
        addEventHandler("EveryHours", onTick)
    end
end

ensureListening()

-- Agenda tab of the admin panel (TsT_ChallengeCalendar.lua "TsT_Schedule").
if TsT.ChallengeCalendar and TsT.ChallengeCalendar.register then
    TsT.ChallengeCalendar.register("npchunt", { getState = ensureState, start = startCycle, sync = syncAllPlayers })
end

print("[TsT] TsT_NpcHuntEvent.lua carregado.")
