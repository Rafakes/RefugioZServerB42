-- ============================================================
-- TsT_DeliveryEvent.lua - Standalone admin-controlled global DELIVERY event
-- Mod: The Survival Triade | Build 42
--
-- Same self-contained idiom as TsT_WeekendEvent.lua (kills) and
-- TsT_FishingEvent.lua (fishing): own ModData store ("TsT_DeliveryEvent"), own
-- network module ("TsT_Delivery"), own admin tab ("Entrega Global" in
-- TsT_UI_AdminPanel.lua). Deleting this file plus TsT_UI_DeliveryEvent.lua is a
-- full removal (plus the small hooks in the admin panel / mission board).
--
-- Concept: the admin configures WHICH items the community has to hand in and
-- HOW MANY of each (e.g. Base.Plank:200, Base.Nails:500). Every player on the
-- server (any stage) delivers items from their inventory through the event
-- window; the server removes them and adds them to one shared progress. When
-- every requested item reaches its quota the cycle completes and each
-- contributor gets a manual-claim reward (aba Evento do quadro de missoes),
-- same queue/claim-window rules as the other two challenges.
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.DeliveryEvent = {}

local STORE = "TsT_DeliveryEvent"
local MODULE = "TsT_Delivery"

local DEFAULT_TITLE = "Entrega Global"
local DEFAULT_DESCRIPTION = "Evento global do servidor: todos os sobreviventes entregam os itens pedidos para completar o estoque da comunidade."
local DEFAULT_REWARD_DESCRIPTION = "Quem contribuir com as entregas ganha a premiacao quando o estoque for completado."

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
    print("[TsT-Delivery] AVISO: Events." .. tostring(eventName) .. " indisponivel neste ambiente - handler NAO registrado.")
    return false
end

-- ------------------------------------------------------------
-- Helpers (duplicated on purpose, see the Weekend/Fishing headers; same
-- ModData-array and Kahlua-has-no-`next` caveats apply).
-- ------------------------------------------------------------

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

local function sanitizeItemList(list, keepTop3)
    local result = {}
    local seen = {}
    for _, it in ipairs(normalizeList(list)) do
        local itemType = sanitizeString(it.type, 120)
        local count = math.floor(tonumber(it.count) or 0)
        if itemType ~= "" and count > 0 then
            if keepTop3 then
                table.insert(result, { type = itemType, count = count, top3Only = it.top3Only == true })
            elseif not seen[itemType] then
                seen[itemType] = true
                table.insert(result, { type = itemType, count = count })
            end
        end
    end
    return result
end

local function defaultConfig()
    return {
        title = DEFAULT_TITLE,
        description = DEFAULT_DESCRIPTION,
        rewardDescription = DEFAULT_REWARD_DESCRIPTION,
        requiredItems = {},        -- { {type, count}, ... } itens a entregar
        timeLimitHours = 0,        -- 0 = sem limite de tempo
        minDeliveredForReward = 0, -- 0 = sem minimo pessoal (unidades entregues)
        rewardItems = {},
    }
end

local function ensureState()
    local data = ModData.getOrCreate(STORE)
    if data.cycleId == nil then
        data.active = false
        data.cycleId = 0
        data.progress = { items = {} }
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
    data.progress = data.progress or { items = {} }
    data.progress.items = data.progress.items or {}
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

local function broadcastAnnounce(msg, r, g, b)
    local players = getOnlinePlayers()
    if not players then return end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then
            sendServerCommand(p, MODULE, "Announce", { msg = msg, r = r, g = g, b = b })
        end
    end
    print("[TsT-Delivery] " .. msg)
end

local function getExpiresAt(state)
    if not state.startedAt then return nil end
    local hours = tonumber(state.config.timeLimitHours) or 0
    if hours <= 0 then return nil end
    return state.startedAt + math.floor(hours * 3600)
end

-- Per-item progress rows plus totals (units), for HUD and panels.
local function buildProgressRows(state)
    local rows = {}
    local totalNeeded, totalDelivered = 0, 0
    for _, req in ipairs(normalizeList(state.config.requiredItems)) do
        local needed = tonumber(req.count) or 0
        local delivered = math.min(needed, tonumber(state.progress.items[req.type]) or 0)
        table.insert(rows, { type = req.type, count = needed, delivered = delivered })
        totalNeeded = totalNeeded + needed
        totalDelivered = totalDelivered + delivered
    end
    return rows, totalNeeded, totalDelivered
end

local function buildSyncPayload()
    local state = ensureState()
    local cfg = state.config
    local expiresAt = getExpiresAt(state)
    local timeRemaining = 0
    if state.active and expiresAt then
        timeRemaining = math.max(0, expiresAt - TsT.getTimestamp())
    end
    local rows, totalNeeded, totalDelivered = buildProgressRows(state)
    return {
        active = state.active == true,
        completed = state.completed == true,
        requiredItems = rows,
        progress = totalDelivered,
        goal = totalNeeded,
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
        minDeliveredForReward = tonumber(cfg.minDeliveredForReward) or 0,
        claimWindowHours = REWARD_CLAIM_WINDOW_HOURS,
    }
end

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

-- Reward queue: minDeliveredForReward gates who gets ANY reward; each reward
-- item's top3Only flag restricts it to the 3 players who delivered the most.
local function queuePendingRewardsForContributors(state)
    local rewardItems = normalizeList(state.config.rewardItems)
    if #rewardItems == 0 then
        print("[TsT-Delivery] Ciclo " .. tostring(state.cycleId) .. " concluido - nenhuma premiacao enfileirada: rewardItems vazio.")
        return
    end

    local minDelivered = tonumber(state.config.minDeliveredForReward) or 0
    local eligible = {}
    local ranked = {}
    for key, entry in pairs(state.contributions or {}) do
        if minDelivered <= 0 or (entry.delivered or 0) >= minDelivered then
            eligible[key] = true
            table.insert(ranked, { key = key, username = entry.username, delivered = entry.delivered })
        end
    end
    if isEmptyTable(eligible) then
        print("[TsT-Delivery] Ciclo " .. tostring(state.cycleId) .. " concluido - NINGUEM elegivel (minDeliveredForReward=" .. tostring(minDelivered) .. ").")
        return
    end

    table.sort(ranked, function(a, b)
        if a.delivered == b.delivered then return string.lower(a.username) < string.lower(b.username) end
        return a.delivered > b.delivered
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
    print("[TsT-Delivery] Ciclo " .. tostring(state.cycleId) .. " concluido - premiacao enfileirada para: " .. table.concat(queuedUsernames, ", "))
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
        print("[TsT-Delivery] " .. username .. " tentou resgatar " .. tostring(expired) .. " premiacao(oes) com prazo vencido.")
        return false, "O prazo de " .. tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h para resgatar esta premiacao ja terminou."
    end
    print("[TsT-Delivery] " .. username .. " resgatou premiacao: " .. table.concat(claimedDesc, ", "))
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
    return stamped
end

local function closeCycle(state, now)
    now = now or TsT.getTimestamp()
    state.active = false
    state.closedAt = now
    state.closedWall = os.time()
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
        end
        if isEmptyTable(cycles) then table.insert(emptyKeys, key) end
    end
    for _, key in ipairs(emptyKeys) do state.pendingRewards[key] = nil end

    local wiped = false
    if not state.active and state.closedAt and now >= (state.closedAt + REWARD_CLAIM_WINDOW)
        and isEmptyTable(state.pendingRewards) then
        state.contributions = {}
        state.progress = { items = {} }
        state.completed = false
        state.completedAt = nil
        state.startedAt = nil
        state.closedAt = nil
        state.startedWall = nil
        state.closedWall = nil
        wiped = true
        print("[TsT-Delivery] Ciclo " .. tostring(state.cycleId) .. ": prazo de resgate encerrado - dados do ciclo removidos.")
    end

    if removed > 0 or wiped then syncAllPlayersPersonalized() end
end

local function completeCycle(state)
    state.completed = true
    state.completedAt = TsT.getTimestamp()
    -- Reward: temporary server-wide XP bonus, when configured (TsT_XpBonus.lua).
    if TsT.XpBonus and TsT.XpBonus.grantFromConfig then pcall(TsT.XpBonus.grantFromConfig, state.config) end
    queuePendingRewardsForContributors(state)
    local claimHint = (#normalizeList(state.config.rewardItems) > 0)
        and (" Quem contribuiu ja pode resgatar a premiacao na aba Evento do mod de missoes - disponivel por " ..
             tostring(REWARD_CLAIM_WINDOW_HOURS) .. "h depois que o evento for encerrado.")
        or ""
    broadcastAnnounce((state.config.title or DEFAULT_TITLE) .. " CONCLUIDO! Todos os itens foram entregues." .. claimHint, 245, 205, 90)
    syncAllPlayersPersonalized()
end

local function startCycle()
    local state = ensureState()
    local _, totalNeeded = buildProgressRows(state)
    state.active = true
    state.cycleId = (state.cycleId or 0) + 1
    state.progress = { items = {} }
    state.completed = false
    state.completedAt = nil
    state.startedAt = TsT.getTimestamp()
    state.startedWall = os.time()
    state.closedWall = nil
    state.contributions = {}
    state.closedAt = nil
    stampClaimDeadlines(state)
    broadcastAnnounce(
        (state.config.title or DEFAULT_TITLE) .. " comecou! Entreguem os itens pedidos - total: " .. tostring(totalNeeded) .. " unidades.",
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
    syncAllPlayersPersonalized()
    return true
end

local function onTick()
    local state = ensureState()
    if TsT.ChallengeCalendar then TsT.ChallengeCalendar.tick("delivery", state, startCycle) end
    local now = TsT.getTimestamp()

    if state.active and not state.completed then
        local expiresAt = getExpiresAt(state)
        if expiresAt and now >= expiresAt then
            closeCycle(state, now)
            local _, totalNeeded, totalDelivered = buildProgressRows(state)
            broadcastAnnounce(
                (state.config.title or DEFAULT_TITLE) .. " expirou sem completar a entrega (" .. totalDelivered .. "/" .. totalNeeded .. ").",
                200, 120, 120)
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

local function creditContribution(state, username, units)
    local key = string.lower(username)
    local entry = state.contributions[key]
    if not entry then
        entry = { username = username, delivered = 0 }
        state.contributions[key] = entry
    end
    entry.delivered = entry.delivered + units
end

-- Player hands in everything they carry that the event still needs (capped at
-- each item's remaining quota - surplus stays in the inventory).
local function deliverItems(player)
    local state = ensureState()
    if not state.active or state.completed then
        sendServerCommand(player, MODULE, "DeliverError", { msg = "Nenhuma entrega em andamento." })
        return
    end
    local username = usernameOf(player)
    if not username or username == "" then
        sendServerCommand(player, MODULE, "DeliverError", { msg = "Jogador invalido." })
        return
    end

    local inv = player:getInventory()
    local totalUnits = 0
    for _, req in ipairs(normalizeList(state.config.requiredItems)) do
        local remaining = (tonumber(req.count) or 0) - (tonumber(state.progress.items[req.type]) or 0)
        if remaining > 0 then
            local available = TsT.getItemCount(inv, req.type)
            local qty = math.min(remaining, available)
            if qty > 0 then
                local items = TsT.getAllItemsOfType(inv, req.type, qty)
                local removed = 0
                for _, obj in ipairs(items) do
                    local container = obj:getContainer()
                    if container then
                        container:Remove(obj)
                        sendRemoveItemFromContainer(container, obj)
                    else
                        inv:Remove(obj)
                        sendRemoveItemFromContainer(inv, obj)
                    end
                    removed = removed + 1
                end
                if removed > 0 then
                    state.progress.items[req.type] = (tonumber(state.progress.items[req.type]) or 0) + removed
                    totalUnits = totalUnits + removed
                end
            end
        end
    end

    if totalUnits <= 0 then
        sendServerCommand(player, MODULE, "DeliverError", { msg = "Voce nao tem itens pedidos pelo evento." })
        return
    end

    creditContribution(state, username, totalUnits)
    sendServerCommand(player, MODULE, "DeliverOk", { msg = "Entregue: " .. tostring(totalUnits) .. " item(ns)!" })

    local allDone = true
    for _, req in ipairs(normalizeList(state.config.requiredItems)) do
        if (tonumber(state.progress.items[req.type]) or 0) < (tonumber(req.count) or 0) then
            allDone = false
            break
        end
    end
    if allDone then
        completeCycle(state)
    else
        markProgressDirty()
    end
end

-- ------------------------------------------------------------
-- Admin / client commands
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
    local required = sanitizeItemList(args.requiredItems, false)
    if #required == 0 then return nil, "Informe ao menos um item a ser entregue (Tipo:Qtd)." end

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
        scheduledAt = scheduledAt,
        scheduledStart = scheduledStart,
        repeatDays = CC and CC.parseRepeatDays(args.repeatDays) or 0,
        xpBonusAdd = math.max(0, math.min(10, tonumber(args.xpBonusAdd) or 0)),
        xpBonusHours = math.max(0, math.min(720, tonumber(args.xpBonusHours) or 0)),
        requiredItems = required,
        timeLimitHours = math.max(0, tonumber(args.timeLimitHours) or 0),
        minDeliveredForReward = math.max(0, math.floor(tonumber(args.minDeliveredForReward) or 0)),
        rewardItems = sanitizeItemList(args.rewardItems, true),
    }

    if state.active and not state.completed then
        local allDone = true
        for _, req in ipairs(required) do
            if (tonumber(state.progress.items[req.type]) or 0) < req.count then allDone = false break end
        end
        if allDone then completeCycle(state) end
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
        table.insert(list, { username = entry.username, delivered = entry.delivered })
    end
    table.sort(list, function(a, b)
        if a.delivered == b.delivered then return string.lower(a.username) < string.lower(b.username) end
        return a.delivered > b.delivered
    end)

    local top = {}
    for i = 1, math.min(TOP_CONTRIBUTORS_LIMIT, #list) do table.insert(top, list[i]) end
    local payload = { topContributors = top, totalContributors = #list }

    local username = usernameOf(player)
    if not username or username == "" then return payload end
    local key = string.lower(username)
    for i, entry in ipairs(list) do
        if string.lower(tostring(entry.username or "")) == key then
            payload.selfRank = i
            payload.selfDelivered = entry.delivered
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

    if command == "Deliver" then
        deliverItems(player)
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
        print("[TsT-Delivery] Acao administrativa negada para " .. tostring(usernameOf(player)) .. " (" .. tostring(command) .. ")")
        sendAdminError(player, "Permissao negada.")
        return
    end

    if command == "AdminSetConfig" then
        local cfg, err = applyConfig(args)
        if not cfg then sendAdminError(player, err) return end
        syncAllPlayers()
        syncAllPlayersPersonalized()
        sendAdminOk(player, "Configuracao da entrega atualizada.")
        return
    end

    if command == "AdminStart" then
        local state = ensureState()
        if #normalizeList(state.config.requiredItems) == 0 then
            sendAdminError(player, "Configure os itens a entregar antes de iniciar.")
            return
        end
        startCycle()
        sendAdminOk(player, "Entrega iniciada.")
        return
    end

    if command == "AdminStop" then
        if not stopCycle() then sendAdminError(player, "A entrega ja esta encerrada.") return end
        sendAdminOk(player, "Entrega encerrada.")
        return
    end

    print("[TsT-Delivery] Comando administrativo desconhecido de " .. tostring(usernameOf(player)) .. ": " .. tostring(command))
end

Events.OnClientCommand.Add(onClientCommand)

if not addEventHandler("EveryOneMinute", onTick) then
    if not addEventHandler("EveryTenMinutes", onTick) then
        addEventHandler("EveryHours", onTick)
    end
end

-- Agenda tab of the admin panel (TsT_ChallengeCalendar.lua "TsT_Schedule").
if TsT.ChallengeCalendar and TsT.ChallengeCalendar.register then
    TsT.ChallengeCalendar.register("delivery", { getState = ensureState, start = startCycle, sync = syncAllPlayers })
end

print("[TsT] TsT_DeliveryEvent.lua carregado.")
