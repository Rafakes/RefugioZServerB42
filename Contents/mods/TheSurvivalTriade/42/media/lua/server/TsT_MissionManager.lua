-- ============================================================
-- TsT_MissionManager.lua - Mission validation and rewards
-- Mod: The Survival Triade | Build 42
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.MissionManager = {}

local function getTriadeSandboxValue(key, legacyKey)
    local sb = SandboxVars
    if not sb then return nil end
    local modSb = sb.TheSurvivalTriade
    if modSb and modSb[key] ~= nil then return modSb[key] end
    return sb[legacyKey]
end

function TsT.MissionManager.canAdminBypassMissionObjectives(player)
    if getTriadeSandboxValue("AdminBypassMissionObjectives", "TsT_AdminBypassMissionObjectives") ~= true then
        return false
    end
    local ok, access = pcall(function() return player and player:getAccessLevel() or "" end)
    if not ok then access = "" end
    access = string.lower(tostring(access or ""))
    return access == "admin" or access == "moderator"
end

local WEAPON_MAGAZINE_MAP = {
    ["Base.Pistol"] = "Base.9mmClip",
    ["Base.Pistol2"] = "Base.9mmClip",
    ["Base.Pistol3"] = "Base.44Clip",
    ["Base.AssaultRifle"] = "Base.556Clip",
    ["Base.AssaultRifle2"] = "Base.556Clip",
    ["Base.M14"] = "Base.308Clip",
    ["Base.HuntingRifle"] = nil,
    ["Base.DoubleBarrelShotgun"] = nil,
    ["Base.Shotgun"] = nil,
}

local function getMagazineTypeForWeapon(itemType)
    if WEAPON_MAGAZINE_MAP[itemType] ~= nil then return WEAPON_MAGAZINE_MAP[itemType] end
    local ok, si = pcall(function() return getScriptManager():FindItem(itemType) end)
    if ok and si then
        local clip
        pcall(function()
            if si.getClipItem then clip = si:getClipItem()
            elseif si.getMagazineType then clip = si:getMagazineType() end
        end)
        if clip and clip ~= "" then return clip end
    end
    return nil
end

local function giveItemToPlayer(player, itemType, count)
    if not player or not itemType then return end
    local inv = player:getInventory()
    local square = player:getCurrentSquare()
    local magazineType = getMagazineTypeForWeapon(itemType)

    local function addWorldItem(fullType)
        if not square or not fullType then return false end
        local ok = pcall(function()
            square:AddWorldInventoryItem(fullType, ZombRandFloat(0.1, 0.9), ZombRandFloat(0.1, 0.9), 0, true)
        end)
        return ok == true
    end

    for _ = 1, (count or 1) do
        local ok, newItem = pcall(function() return inv:AddItem(itemType) end)
        if ok and newItem then
            if sendAddItemToContainer then sendAddItemToContainer(inv, newItem) end
            pcall(function() if newItem.syncItemFields then newItem:syncItemFields() end end)
            if magazineType then
                local mok, mag = pcall(function() return inv:AddItem(magazineType) end)
                if mok and mag and sendAddItemToContainer then sendAddItemToContainer(inv, mag) end
            end
        elseif addWorldItem(itemType) then
            if magazineType then addWorldItem(magazineType) end
        else
            print("[TsT] ERRO: falha ao entregar item " .. tostring(itemType) .. " para " .. player:getUsername())
        end
    end
end

local function buildRewardHistoryText(moneyDelta, fameDelta, items)
    local parts = {}
    if (moneyDelta or 0) > 0 then table.insert(parts, tostring(moneyDelta) .. " tamp.") end
    if (fameDelta or 0) > 0 then table.insert(parts, tostring(fameDelta) .. " fama") end
    local itemCount = 0
    for _, item in ipairs(items or {}) do
        itemCount = itemCount + (tonumber(item.count) or 1)
    end
    if itemCount > 0 then table.insert(parts, tostring(itemCount) .. " item(ns)") end
    return #parts > 0 and table.concat(parts, " | ") or nil
end

local function validateMissionAccess(player, mission)
    local data = TsT.ProgressionManager.ensurePlayerData(player)
    if not mission then return false, "Missao nao encontrada" end

    if mission.pathId == "survivor" then
        if data.stage ~= "survivor" then return false, "Trajeto de Sobrevivente ja concluido." end
        if mission.order > TsT.getUnlockedSurvivorOrder(data) then return false, "Conclua a missao anterior primeiro." end
        return true, "ok"
    end

    -- Every advanced specialization is open once the survivor route is done.
    -- The only gate left is the tier, computed from THAT specialization's own
    -- fame pool - so a Tier 5 Combatente still starts Fazendeiro at Tier 1.
    if data.stage ~= "advanced" then
        return false, "Conclua o trajeto de Sobrevivente primeiro."
    end
    if not TsT.isAdvancedPath(mission.pathId) then
        return false, "Missao pertence a um caminho invalido."
    end
    local tier = TsT.getTierForPath(data, mission.pathId)
    if (mission.tier or 1) > tier then
        return false, "Fama insuficiente para este tier."
    end
    return true, "ok"
end

local buildMissionSnapshot
local hasItemObjectives
local ensureMissionProgressData
local depositMissionObjectiveItems

-- Fame lands in the mission's OWN specialization (it drives that
-- specialization's tier); tampinhas go to the single global wallet.
local function applyAdvancedRewardData(data, rewards, pathId)
    if not data or data.stage ~= "advanced" then return 0, 0 end
    local pathData = TsT.getAdvancedData(data, pathId)
    if not pathData then return 0, 0 end
    local moneyDelta = tonumber(rewards and rewards.money) or 0
    local fameDelta = tonumber(rewards and rewards.fame) or 0
    if moneyDelta > 0 then data.money = TsT.getMoney(data) + moneyDelta end
    if fameDelta > 0 then pathData.fame = (tonumber(pathData.fame) or 0) + fameDelta end
    return moneyDelta, fameDelta
end

function TsT.MissionManager.aceitarMissao(player, missionId)
    local mission = TsT.getMissionById(missionId)
    local okAccess, msgAccess = validateMissionAccess(player, mission)
    if not okAccess then return false, msgAccess end

    local data = TsT.ProgressionManager.ensurePlayerData(player)
    -- One held mission per specialization (the daily is tracked apart).
    if TsT.isMissionActive(data, missionId) then return false, "Esta missao ja esta ativa." end
    if TsT.getActiveMissionEntry(data, mission.pathId) then
        return false, "Ja existe uma missao ativa nesta especializacao."
    end
    if TsT.ProgressionManager.jaConcluiu(player, missionId) then return false, "Missao ja concluida." end

    local missionData = {
        killsRealizados = 0,
        startTime = TsT.getTimestamp(),
        progress = 0,
        deliveredItems = {},
    }
    TsT.setActiveMission(data, mission.pathId, missionId, missionData)

    TsT.ProgressionManager.savePlayerData(player)
    sendServerCommand(player, "TsT", "MissionAccepted", {
        missionId = missionId,
        pathId = mission.pathId,
        missionData = missionData,
        snapshot = buildMissionSnapshot(player, data),
    })
    return true, "ok"
end

function TsT.MissionManager.depositarItensMissao(player, missionId)
    local mission = TsT.getMissionById(missionId)
    if not mission then return false, "Missao nao encontrada." end

    local data = TsT.ProgressionManager.ensurePlayerData(player)
    local _, held = TsT.findActiveMission(data, missionId)
    if not held then return false, "Esta missao nao esta ativa." end

    local okAccess, msgAccess = validateMissionAccess(player, mission)
    if not okAccess then return false, msgAccess end
    if not hasItemObjectives(mission) then return false, "Esta missao nao requer entrega de itens." end

    held.data = ensureMissionProgressData(held.data)
    local changed, deposited = depositMissionObjectiveItems(player, mission, held.data)
    if not changed then
        local allDelivered = true
        for _, req in ipairs(mission.objectives.items or {}) do
            if not TsT.getMissionItemObjectiveProgress(held.data, req).complete then
                allDelivered = false
                break
            end
        end
        if allDelivered then return false, "Os itens desta missao ja foram entregues." end
        return false, "Voce nao tem itens suficientes para entregar agora."
    end

    TsT.ProgressionManager.savePlayerData(player)
    sendServerCommand(player, "TsT", "MissionProgressUpdated", {
        missionId = missionId,
        deposited = deposited,
        snapshot = buildMissionSnapshot(player, data),
    })
    return true, "ok"
end

function TsT.MissionManager.abandonarMissao(player, missionId)
    local data = TsT.ProgressionManager.ensurePlayerData(player)
    local heldPathId = TsT.findActiveMission(data, missionId)
    if heldPathId then
        TsT.clearActiveMission(data, heldPathId)
        TsT.ProgressionManager.savePlayerData(player, true)
    end
    sendServerCommand(player, "TsT", "MissionAbandoned", { missionId = missionId, snapshot = buildMissionSnapshot(player, data) })
end

buildMissionSnapshot = function(player, data)
    return {
        stage = data.stage,
        currentPath = data.currentPath,
        welcomeSeen = data.welcomeSeen,
        survivorProgress = data.survivorProgress,
        advancedProgress = data.advancedProgress,
        money = TsT.getMoney(data),
        activeMissions = data.activeMissions,
        eventContrib = data.eventContrib,
        lastDailyCompletionTime = data.lastDailyCompletionTime,
        monitorPosition = data.monitorPosition,
        monitorCompact = data.monitorCompact,
        iconPosition = data.iconPosition,
        recentHistory = data.recentHistory,
        adminBypassMissionObjectives = TsT.MissionManager.canAdminBypassMissionObjectives(player),
    }
end

hasItemObjectives = function(mission)
    return mission
        and (mission.type == "LOOT" or mission.type == "MIXED")
        and mission.objectives
        and mission.objectives.items
        and #mission.objectives.items > 0
end

ensureMissionProgressData = function(missionData)
    missionData = missionData or {}
    TsT.getMissionDeliveredItems(missionData)
    return missionData
end

local function removeInventoryItem(inv, itemObj)
    local container = itemObj:getContainer()
    if container then
        container:Remove(itemObj)
        sendRemoveItemFromContainer(container, itemObj)
    else
        inv:Remove(itemObj)
        sendRemoveItemFromContainer(inv, itemObj)
    end
end

depositMissionObjectiveItems = function(player, mission, missionData)
    if not player or not hasItemObjectives(mission) then return false, {} end

    missionData = ensureMissionProgressData(missionData)
    local inv = player:getInventory()
    local deliveredItems = TsT.getMissionDeliveredItems(missionData)
    local deposited = {}
    local changed = false

    for _, req in ipairs(mission.objectives.items or {}) do
        local progress = TsT.getMissionItemObjectiveProgress(missionData, req, inv)
        if progress.depositable > 0 then
            local items = TsT.getAllItemsOfType(inv, req.name, progress.depositable)
            local depositedCount = 0
            for _, itemObj in ipairs(items) do
                removeInventoryItem(inv, itemObj)
                depositedCount = depositedCount + 1
            end

            if depositedCount > 0 then
                deliveredItems[req.name] = math.min(progress.required, progress.delivered + depositedCount)
                table.insert(deposited, { name = req.name, count = depositedCount })
                changed = true
            end
        end
    end

    return changed, deposited
end

local function validateObjectives(player, mission, missionData)
    missionData = ensureMissionProgressData(missionData)

    if (mission.type == "KILL" or mission.type == "MIXED") and mission.objectives and mission.objectives.kills then
        local killsDone = tonumber(missionData.killsRealizados) or 0
        if killsDone < mission.objectives.kills then
            return false, "Kills insuficientes: " .. killsDone .. "/" .. mission.objectives.kills
        end
    end

    if hasItemObjectives(mission) then
        for _, req in ipairs(mission.objectives.items) do
            local progress = TsT.getMissionItemObjectiveProgress(missionData, req)
            if progress.delivered < progress.required then
                return false, "Item insuficiente: " .. req.name .. " (" .. progress.delivered .. "/" .. progress.required .. ")"
            end
        end
    end
    return true, "ok"
end

function TsT.MissionManager.completarMissao(player, missionId)
    local mission = TsT.getMissionById(missionId)
    if not mission then return false, "Missao nao encontrada" end

    local data = TsT.ProgressionManager.ensurePlayerData(player)
    local heldPathId, held = TsT.findActiveMission(data, missionId)
    if not held then return false, "Esta missao nao esta ativa." end
    if TsT.ProgressionManager.jaConcluiu(player, missionId) then return false, "Missao ja concluida." end

    local bypassObjectives = TsT.MissionManager.canAdminBypassMissionObjectives(player)
    local okAccess, msgAccess = validateMissionAccess(player, mission)
    if not okAccess and not bypassObjectives then return false, msgAccess end

    if not bypassObjectives then
        local okObj, msgObj = validateObjectives(player, mission, held.data)
        if not okObj then
            sendServerCommand(player, "TsT", "Error", { msg = msgObj })
            return false, msgObj
        end
    end

    local rewards = mission.rewards or {}
    local moneyDelta, fameDelta = 0, 0
    if mission.pathId ~= "survivor" then
        moneyDelta, fameDelta = applyAdvancedRewardData(data, rewards, mission.pathId)
    end
    local completed = TsT.getMissionCompletedTable(data, mission)
    if completed then completed[missionId] = true end
    TsT.clearActiveMission(data, heldPathId)
    if TsT.SiteManager and TsT.SiteManager.onMissionFinished then TsT.SiteManager.onMissionFinished(data, missionId) end
    -- Finishing the last survivor mission unlocks every specialization at once.
    -- No exclusive path choice is required any more, so promote right here
    -- instead of parking the player until they pick one.
    if mission.pathId == "survivor" and data.stage == "survivor" and TsT.isSurvivorRouteComplete(data) then
        data.stage = "advanced"
    end
    TsT.ProgressionManager.savePlayerData(player, true)

    if rewards.items then
        for _, item in ipairs(rewards.items) do
            giveItemToPlayer(player, item.type, item.count or 1)
        end
    end

    local pathData = mission.pathId ~= "survivor" and TsT.getAdvancedData(data, mission.pathId) or nil
    local novaFama = pathData and (pathData.fame or 0) or 0
    local novoMoney = TsT.getMoney(data)
    local nivel, nomeNivel = TsT.getTierForPath(data, mission.pathId)
    TsT.ProgressionManager.addRecentHistoryEntry(player, {
        kind = "mission",
        title = TsT.getMissionTitle(mission),
        pathId = mission.pathId,
        timestamp = TsT.getTimestamp(),
        rewardText = buildRewardHistoryText(moneyDelta, fameDelta, rewards.items),
    }, true)

    sendServerCommand(player, "TsT", "MissionSuccess", {
        missionId = missionId,
        pathId = mission.pathId,
        moneyDelta = moneyDelta,
        fameDelta = fameDelta,
        novaFama = novaFama,
        novoMoney = novoMoney,
        nivel = nivel,
        nomeNivel = nomeNivel,
        stage = data.stage,
        currentPath = data.currentPath,
        survivorComplete = TsT.isSurvivorRouteComplete(data),
        snapshot = buildMissionSnapshot(player, data),
    })
    return true, "ok"
end

function TsT.MissionManager.aceitarMissaoDiaria(player, missionId)
    local mission = TsT.getDailyMissionById(missionId)
    if not mission then return false, "Missao diaria nao encontrada." end

    local data = TsT.ProgressionManager.ensurePlayerData(player)
    if data.stage ~= "advanced" then
        return false, "Conclua o trajeto de Sobrevivente primeiro."
    end
    local tier = TsT.getTierForPath(data, mission.pathId)
    if (mission.tier or 1) > tier then return false, "Fama insuficiente para esta missao diaria." end

    local pathData = TsT.getAdvancedData(data, mission.pathId)
    if not pathData then return false, "Caminho avancado invalido." end
    -- Only one daily at a time across ALL specializations, matching the global
    -- daily cooldown - otherwise opening five specializations would hand out
    -- five daily rewards per cooldown window.
    if TsT.getActiveDailyContext(data) then return false, "Ja existe uma missao diaria ativa." end

    local available = TsT.getAvailableDailyMissionForPath(data, mission.pathId, TsT.getTimestamp())
    if not available or available.id ~= mission.id then
        return false, "Missao diaria em cooldown."
    end

    pathData.activeDailyMission = mission.id
    pathData.activeDailyMissionData = {
        killsRealizados = 0,
        startTime = TsT.getTimestamp(),
        progress = 0,
        deliveredItems = {},
    }
    pathData.dailyAcceptedAt = TsT.getTimestamp()

    TsT.ProgressionManager.savePlayerData(player)
    sendServerCommand(player, "TsT", "DailyMissionAccepted", {
        missionId = mission.id,
        pathId = mission.pathId,
        missionData = pathData.activeDailyMissionData,
        snapshot = buildMissionSnapshot(player, data),
    })
    return true, "ok"
end

function TsT.MissionManager.abandonarMissaoDiaria(player, missionId)
    local data = TsT.ProgressionManager.ensurePlayerData(player)
    local mission = TsT.getDailyMissionById(missionId)
    local pathData = mission and TsT.getAdvancedData(data, mission.pathId) or nil
    if pathData and pathData.activeDailyMission == missionId then
        pathData.activeDailyMission = nil
        pathData.activeDailyMissionData = {}
        pathData.dailyAcceptedAt = nil
        TsT.ProgressionManager.savePlayerData(player, true)
    end
    sendServerCommand(player, "TsT", "DailyMissionAbandoned", { missionId = missionId, snapshot = buildMissionSnapshot(player, data) })
end

function TsT.MissionManager.depositarItensMissaoDiaria(player, missionId)
    local mission = TsT.getDailyMissionById(missionId)
    if not mission then return false, "Missao diaria nao encontrada." end

    local data = TsT.ProgressionManager.ensurePlayerData(player)
    local pathData = TsT.getAdvancedData(data, mission.pathId)
    if not pathData or pathData.activeDailyMission ~= missionId then
        return false, "Esta missao diaria nao esta ativa."
    end
    if data.stage ~= "advanced" then
        return false, "Conclua o trajeto de Sobrevivente primeiro."
    end
    if not hasItemObjectives(mission) then return false, "Esta missao diaria nao requer entrega de itens." end

    pathData.activeDailyMissionData = ensureMissionProgressData(pathData.activeDailyMissionData)
    local changed, deposited = depositMissionObjectiveItems(player, mission, pathData.activeDailyMissionData)
    if not changed then
        local allDelivered = true
        for _, req in ipairs(mission.objectives.items or {}) do
            if not TsT.getMissionItemObjectiveProgress(pathData.activeDailyMissionData, req).complete then
                allDelivered = false
                break
            end
        end
        if allDelivered then return false, "Os itens desta missao diaria ja foram entregues." end
        return false, "Voce nao tem itens suficientes para entregar agora."
    end

    TsT.ProgressionManager.savePlayerData(player)
    sendServerCommand(player, "TsT", "DailyMissionProgressUpdated", {
        missionId = missionId,
        deposited = deposited,
        snapshot = buildMissionSnapshot(player, data),
    })
    return true, "ok"
end

function TsT.MissionManager.completarMissaoDiaria(player, missionId)
    local mission = TsT.getDailyMissionById(missionId)
    if not mission then return false, "Missao diaria nao encontrada." end

    local data = TsT.ProgressionManager.ensurePlayerData(player)
    local dailyPathId = mission.pathId
    local pathData = TsT.getAdvancedData(data, dailyPathId)
    if not pathData or pathData.activeDailyMission ~= missionId then
        return false, "Esta missao diaria nao esta ativa."
    end
    local bypassObjectives = TsT.MissionManager.canAdminBypassMissionObjectives(player)
    if data.stage ~= "advanced" then
        return false, "Conclua o trajeto de Sobrevivente primeiro."
    end

    if not bypassObjectives then
        local okObj, msgObj = validateObjectives(player, mission, pathData.activeDailyMissionData or {})
        if not okObj then
            sendServerCommand(player, "TsT", "Error", { msg = msgObj })
            return false, msgObj
        end
    end

    local rewards = mission.rewards or {}
    local moneyDelta = tonumber(rewards.money) or 0
    local fameDelta = tonumber(rewards.fame) or 0
    if moneyDelta > 0 then data.money = TsT.getMoney(data) + moneyDelta end
    if fameDelta > 0 then pathData.fame = (tonumber(pathData.fame) or 0) + fameDelta end
    local completionTime = TsT.getTimestamp()
    data.lastDailyCompletionTime = completionTime
    pathData.lastDailyCompletionTime = completionTime
    pathData.dailyMissionIndex = TsT.getNextDailyMissionIndex(data, dailyPathId)
    pathData.activeDailyMission = nil
    pathData.activeDailyMissionData = {}
    pathData.dailyAcceptedAt = nil
    if TsT.SiteManager and TsT.SiteManager.onMissionFinished then TsT.SiteManager.onMissionFinished(data, missionId) end

    TsT.ProgressionManager.savePlayerData(player, true)
    if rewards.items then
        for _, item in ipairs(rewards.items) do
            giveItemToPlayer(player, item.type, item.count or 1)
        end
    end
    TsT.ProgressionManager.addRecentHistoryEntry(player, {
        kind = "daily",
        title = TsT.getMissionTitle(mission),
        pathId = dailyPathId,
        timestamp = TsT.getTimestamp(),
        rewardText = buildRewardHistoryText(moneyDelta, fameDelta, rewards.items),
    }, true)
    local nivel, nomeNivel = TsT.getTierForPath(data, dailyPathId)
    sendServerCommand(player, "TsT", "DailyMissionSuccess", {
        missionId = missionId,
        pathId = dailyPathId,
        moneyDelta = moneyDelta,
        fameDelta = fameDelta,
        novaFama = pathData.fame or 0,
        novoMoney = TsT.getMoney(data),
        nivel = nivel,
        nomeNivel = nomeNivel,
        snapshot = buildMissionSnapshot(player, data),
    })
    return true, "ok"
end

-- One shared shop: a single global wallet pays, and the tier gate uses the
-- player's best specialization.
function TsT.MissionManager.comprarItem(player, shopItemId)
    local shopItem = TsT.getShopItemById(shopItemId)
    if not shopItem then return false, "Item de loja nao encontrado." end

    -- While the shop is kept by NPCs (TsT_ShopNpc.lua), a purchase is only
    -- accepted from a player standing near a shopkeeper - otherwise a client
    -- could keep buying from anywhere by sending this command itself.
    if TsT.ShopNpc and TsT.ShopNpc.canBuy then
        local okNpc, msgNpc = TsT.ShopNpc.canBuy(player)
        if not okNpc then return false, msgNpc end
    end

    local data = TsT.ProgressionManager.ensurePlayerData(player)
    if data.stage ~= "advanced" then
        return false, "Loja disponivel apenas apos o trajeto de Sobrevivente."
    end
    local tier = TsT.getBestTier(data)
    if shopItem.tierMin > tier then
        return false, "Tier insuficiente para este item."
    end
    if not TsT.ProgressionManager.removeMoney(player, shopItem.preco) then
        return false, "Tampinhas insuficientes."
    end

    giveItemToPlayer(player, shopItem.itemType, shopItem.count or 1)
    TsT.ProgressionManager.savePlayerData(player)
    sendServerCommand(player, "TsT", "ShopSuccess", {
        shopItemId = shopItemId,
        nome = shopItem.nome,
        novoMoney = TsT.getMoney(data),
    })
    return true, "ok"
end

-- ============================================================
-- Kill objective progress: credited directly by the server on confirmed
-- zombie deaths (see TsT_Server.lua's onZombieDead -> zombie:getAttackedBy()),
-- exactly like TsT.EventManager.contribuirKills does for faction events.
-- This deliberately avoids comparing two independent readings of
-- player:getZombieKills() (client vs server), which is what used to cause
-- mission kill progress to show as complete client-side while the server
-- still rejected it as short - and to visibly drop on relog once the
-- client resynced to the server's (lower) authoritative value.
-- ============================================================

local KillBroadcastThrottle = {}

local function shouldBroadcastKillProgress(username)
    local throttle = KillBroadcastThrottle[username]
    if not throttle then
        throttle = { lastBroadcast = 0, pendingKills = 0 }
        KillBroadcastThrottle[username] = throttle
    end
    local now = os.time()
    throttle.pendingKills = (throttle.pendingKills or 0) + 1
    if (now - (throttle.lastBroadcast or 0) >= 3) or throttle.pendingKills >= 5 then
        throttle.lastBroadcast = now
        throttle.pendingKills = 0
        return true
    end
    return false
end

function TsT.MissionManager.clearKillThrottle(username)
    if username then KillBroadcastThrottle[username] = nil end
end

-- deathX / deathY are where the victim died and target what it was: "zombie"
-- (the default) or "npc". A mission is credited only when the kill is the
-- kind it asks for (objectives.killTarget) and, if it has a kill zone
-- (objectives.zone), happened inside it - see TsT.missionCountsKill. Every
-- held mission and the held daily are checked independently, so one kill can
-- count for some of them and not for the others.
function TsT.MissionManager.contribuirKillMissao(player, quantidade, deathX, deathY, target, deathZ)
    if not player then return end
    local data = TsT.ProgressionManager.ensurePlayerData(player)
    quantidade = tonumber(quantidade) or 1
    local changed = false
    -- missionId -> kills, for every held mission with a kill objective.
    local missionKills = {}
    local dailyMissionId, dailyKills
    -- Missions whose kills reached the goal with THIS kill (see below).
    local justCleared = {}

    -- One held mission per specialization: the same kill counts for each of
    -- them that accepts it (target kind and zone).
    for _, held in ipairs(TsT.getActiveMissionList(data)) do
        local mission = held.mission
        if (mission.type == "KILL" or mission.type == "MIXED") and mission.objectives and mission.objectives.kills then
            local entry = TsT.getActiveMissionEntry(data, held.pathId)
            entry.data = ensureMissionProgressData(entry.data)
            local goal = mission.objectives.kills
            local current = tonumber(entry.data.killsRealizados) or 0
            if current < goal and TsT.missionCountsKill(mission, target, deathX, deathY) then
                entry.data.killsRealizados = math.min(goal, current + quantidade)
                changed = true
                if entry.data.killsRealizados >= goal then table.insert(justCleared, mission) end
            end
            missionKills[held.id] = entry.data.killsRealizados
        end
    end

    -- The held daily can live on any specialization now, so look it up by
    -- scanning instead of assuming the focus specialization holds it.
    local _, pathData, daily = TsT.getActiveDailyContext(data)
    if pathData and daily then
        if (daily.type == "KILL" or daily.type == "MIXED") and daily.objectives and daily.objectives.kills then
            pathData.activeDailyMissionData = ensureMissionProgressData(pathData.activeDailyMissionData)
            local goal = daily.objectives.kills
            local current = tonumber(pathData.activeDailyMissionData.killsRealizados) or 0
            if current < goal and TsT.missionCountsKill(daily, target, deathX, deathY) then
                pathData.activeDailyMissionData.killsRealizados = math.min(goal, current + quantidade)
                changed = true
                if pathData.activeDailyMissionData.killsRealizados >= goal then table.insert(justCleared, daily) end
            end
            dailyMissionId = pathData.activeDailyMission
            dailyKills = pathData.activeDailyMissionData.killsRealizados
        end
    end

    if not changed then return end

    -- Intentionally not calling savePlayerData here: it would deep-clone the
    -- whole player snapshot on every single kill during a horde fight. The
    -- mutation above already lives on the cached session state (same table
    -- ensurePlayerData always returns), so completarMissao sees it immediately;
    -- disk persistence still happens via the existing periodic backup batch /
    -- disconnect / death hooks in TsT_Server.lua.
    -- The last kill is always sent at once: the player is waiting for it, and
    -- a site's bag (below) should not land before the counter says "done".
    if shouldBroadcastKillProgress(player:getUsername()) or #justCleared > 0 then
        sendServerCommand(player, "TsT", "MissionKillProgress", {
            missionKills = missionKills,
            dailyMissionId = dailyMissionId,
            dailyKills = dailyKills,
        })
    end

    -- A site mission (objectives.site, see TsT_SiteManager.lua) drops its
    -- loot bag where the kill that cleared it happened.
    if TsT.SiteManager and TsT.SiteManager.onKillsComplete then
        for _, cleared in ipairs(justCleared) do
            local ok, err = pcall(TsT.SiteManager.onKillsComplete, player, data, cleared, deathX, deathY, deathZ)
            if not ok then print("[TsT] ERRO ao soltar a bolsa do local: " .. tostring(err)) end
        end
    end
end
