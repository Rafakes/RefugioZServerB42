-- ============================================================
-- TsT_Server.lua - Client command router
-- Mod: The Survival Triade | Build 42
-- ============================================================

if isClient() then return end

local function addEventHandler(eventName, handler)
    local event = Events and Events[eventName] or nil
    if event and event.Add then
        event.Add(handler)
        return true
    end
    print("[TsT] AVISO: Events." .. eventName .. " indisponivel neste ambiente.")
    return false
end

local function sendError(player, msg)
    sendServerCommand(player, "TsT", "Error", { msg = msg or "Erro desconhecido" })
end

-- Per-player, per-command cooldown so a modified client can't spam commands
-- like RequestSync/RequestEventSync/RequestRanking, which each force a scan
-- over server-wide progression/ranking/event data.
local COMMAND_COOLDOWN_MS = 500
local lastCommandAt = {}

local function commandAllowed(player, command)
    local now = getTimestampMs and getTimestampMs() or (os.time() * 1000)
    local uname = player:getUsername()
    local perPlayer = lastCommandAt[uname]
    if not perPlayer then
        perPlayer = {}
        lastCommandAt[uname] = perPlayer
    end
    local last = perPlayer[command]
    if last and (now - last) < COMMAND_COOLDOWN_MS then return false end
    perPlayer[command] = now
    return true
end

local function onClientCommand(module, command, player, args)
    if module ~= "TsT" then return end
    if not player then return end
    if command:find("^admin") then return end -- handled by TsT_AdminManager.lua's own OnClientCommand listener
    if not commandAllowed(player, command) then return end
    args = args or {}

    if command == "RequestSync" then
        TsT.ProgressionManager.sync(player)
        return
    end

    if command == "saveMonitorPosition" then
        local x = tonumber(args.x)
        local y = tonumber(args.y)
        if not x or not y then sendError(player, "Posicao do monitor invalida."); return end
        local data = TsT.ProgressionManager.ensurePlayerData(player)
        data.monitorPosition = { x = math.floor(x), y = math.floor(y) }
        TsT.ProgressionManager.savePlayerData(player)
        return
    end

    if command == "saveMonitorCompact" then
        local data = TsT.ProgressionManager.ensurePlayerData(player)
        data.monitorCompact = args.compact == true
        TsT.ProgressionManager.savePlayerData(player)
        return
    end

    if command == "saveIconPosition" then
        local x = tonumber(args.x)
        local y = tonumber(args.y)
        if not x or not y then sendError(player, "Posicao do icone invalida."); return end
        local data = TsT.ProgressionManager.ensurePlayerData(player)
        data.iconPosition = { x = math.floor(x), y = math.floor(y) }
        TsT.ProgressionManager.savePlayerData(player)
        return
    end

    if command == "markWelcomeSeen" then
        TsT.ProgressionManager.markWelcomeSeen(player)
        return
    end

    if command == "chooseAdvancedPath" then
        local ok, msg = TsT.ProgressionManager.chooseAdvancedPath(player, args.pathId)
        if not ok then sendError(player, msg) end
        return
    end

    if command == "changeAdvancedPath" then
        local ok, msg = TsT.ProgressionManager.changeAdvancedPath(player, args.pathId)
        if not ok then sendError(player, msg) end
        return
    end

    if command == "acceptMission" then
        if not args.missionId then sendError(player, "missionId ausente"); return end
        local ok, msg = TsT.MissionManager.aceitarMissao(player, args.missionId)
        if not ok then sendError(player, msg) end
        return
    end

    if command == "abandonMission" then
        TsT.MissionManager.abandonarMissao(player, args.missionId)
        return
    end

    if command == "completeMission" then
        if not args.missionId then sendError(player, "missionId ausente"); return end
        local ok, msg = TsT.MissionManager.completarMissao(player, args.missionId)
        if not ok then sendError(player, msg) end
        return
    end

    if command == "depositMissionItems" then
        if not args.missionId then sendError(player, "missionId ausente"); return end
        local ok, msg = TsT.MissionManager.depositarItensMissao(player, args.missionId)
        if not ok then sendError(player, msg) end
        return
    end

    if command == "acceptDailyMission" then
        if not args.missionId then sendError(player, "missionId ausente"); return end
        local ok, msg = TsT.MissionManager.aceitarMissaoDiaria(player, args.missionId)
        if not ok then sendError(player, msg) end
        return
    end

    if command == "abandonDailyMission" then
        if not args.missionId then sendError(player, "missionId ausente"); return end
        TsT.MissionManager.abandonarMissaoDiaria(player, args.missionId)
        return
    end

    if command == "completeDailyMission" then
        if not args.missionId then sendError(player, "missionId ausente"); return end
        local ok, msg = TsT.MissionManager.completarMissaoDiaria(player, args.missionId)
        if not ok then sendError(player, msg) end
        return
    end

    if command == "depositDailyMissionItems" then
        if not args.missionId then sendError(player, "missionId ausente"); return end
        local ok, msg = TsT.MissionManager.depositarItensMissaoDiaria(player, args.missionId)
        if not ok then sendError(player, msg) end
        return
    end

    if command == "buyItem" then
        if not args.shopItemId then sendError(player, "shopItemId ausente"); return end
        local ok, msg = TsT.MissionManager.comprarItem(player, args.shopItemId)
        if not ok then sendError(player, msg) end
        return
    end

    -- scope "geral" ranks players by total fame across every specialization;
    -- otherwise args.pathId picks one specialization's ranking (defaulting to
    -- the player's focus).
    if command == "RequestRanking" then
        local data = TsT.ProgressionManager.ensurePlayerData(player)
        if data.stage ~= "advanced" then return end
        if args.scope == "geral" then
            sendServerCommand(player, "TsT", "RankingData", {
                scope = "geral",
                ranking = TsT.ProgressionManager.getRankingGeral(),
            })
            return
        end
        local pathId = TsT.normalizePathId(args.pathId or TsT.getFocusPath(data))
        if not TsT.isAdvancedPath(pathId) then return end
        sendServerCommand(player, "TsT", "RankingData", {
            scope = "path",
            pathId = pathId,
            ranking = TsT.ProgressionManager.getRanking(pathId),
        })
        return
    end

    if command == "RequestEventSync" then
        TsT.EventManager.syncEvento(player)
        return
    end

    if command == "depositEventItems" then
        if not args.depositos then
            sendServerCommand(player, "TsT", "EventError", { msg = "Lista de depositos ausente." })
            return
        end
        TsT.EventManager.depositarItens(player, args.depositos)
        return
    end

    if command == "claimEventReward" then
        local ok, msg = TsT.EventManager.claimEventReward(player)
        if not ok then sendServerCommand(player, "TsT", "EventError", { msg = msg }) end
        return
    end

    if command == "resetEvent" then
        local access = player:getAccessLevel()
        if access ~= "admin" and access ~= "moderator" then
            print("[TsT] resetEvent negado para " .. player:getUsername())
            return
        end
        -- Re-rolls the SAME event (advance=false) rather than skipping ahead in
        -- the rotation: this is a "wipe the current progress" button.
        TsT.EventManager.resetarEvento(false)
        TsT.EventManager.syncEventToOnlinePlayers()
        return
    end

    print("[TsT] Comando desconhecido de " .. player:getUsername() .. ": " .. tostring(command))
end

Events.OnClientCommand.Add(onClientCommand)

local function onZombieDead(zombie)
    local killer = nil
    local okGet, killerResult = pcall(function() return zombie:getAttackedBy() end)
    if okGet then killer = killerResult end
    if not killer then return end

    local isPlayer = false
    pcall(function() isPlayer = instanceof(killer, "IsoPlayer") end)
    if not isPlayer then return end

    -- Where the zombie died: missions with a kill zone only count deaths
    -- inside it (see TsT.isInsideMissionZone). The zombie's own position is
    -- used rather than the killer's, so shooting into the zone from outside
    -- counts and luring zombies out of it does not.
    local deathX, deathY, deathZ = nil, nil, nil
    pcall(function()
        deathX = zombie:getX()
        deathY = zombie:getY()
        deathZ = zombie:getZ()
    end)

    -- An NPC of the NPCZ mod is a zombie body underneath, so its death lands
    -- here as well. For missions it is not a zombie kill: NPC kills are
    -- credited by TsT_NpcBridge.lua, and only to missions that ask for NPCs
    -- (objectives.killTarget). The faction event below is left as it was.
    local isNpcBody = false
    pcall(function()
        isNpcBody = NPCZ ~= nil and NPCZ.isBody ~= nil and NPCZ.isBody(zombie) == true
    end)

    TsT.EventManager.contribuirKills(killer, 1)
    if not isNpcBody then
        TsT.MissionManager.contribuirKillMissao(killer, 1, deathX, deathY, "zombie", deathZ)
    end
end
Events.OnZombieDead.Add(onZombieDead)

-- Kill progress itself is now credited live by contribuirKillMissao above
-- (see TsT_MissionManager.lua), so this just needs to flush the current
-- session state to disk before the player goes away.
local function snapshotPlayerProgress(player)
    if not player then return end
    TsT.ProgressionManager.savePlayerData(player)
end

addEventHandler("OnPlayerDeath", snapshotPlayerProgress)
addEventHandler("OnPlayerDisconnect", snapshotPlayerProgress)
addEventHandler("OnPlayerDisconnect", function(player)
    if player then
        lastCommandAt[player:getUsername()] = nil
        TsT.MissionManager.clearKillThrottle(player:getUsername())
    end
end)

local backupCursor = 0
local BACKUP_BATCH_SIZE = 20
local function processBackupBatch()
    local players = getOnlinePlayers()
    if not players then return end
    local total = players:size()
    if total <= 0 then backupCursor = 0; return end
    local batch = {}
    local processed = 0
    while processed < math.min(BACKUP_BATCH_SIZE, total) do
        if backupCursor >= total then backupCursor = 0 end
        local p = players:get(backupCursor)
        backupCursor = backupCursor + 1
        processed = processed + 1
        if p then batch[#batch + 1] = p end
    end
    -- B42 has no OnPlayerDisconnect event: this pass is what keeps the mission
    -- kills of a player who leaves, so it must stay this frequent.
    TsT.ProgressionManager.saveChangedPlayers(batch)
end

if not addEventHandler("EveryOneMinute", processBackupBatch) then
    addEventHandler("EveryTenMinutes", processBackupBatch)
end

print("[TsT] TsT_Server.lua reform carregado.")
