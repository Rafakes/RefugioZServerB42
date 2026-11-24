-- ============================================================
-- TsT_Factions.lua - Path and progression definitions
-- Mod: The Survival Triade | Build 42
-- ============================================================

TsT = TsT or {}

TsT.SCHEMA_ID = "reform"
TsT.InitialPathId = "survivor"

TsT.PathIds = {
    survivor = "survivor",
    combatant = "combatant",
    fazendeiro = "fazendeiro",
    construtor = "construtor",
    artesao = "artesao",
    engenheiro = "engenheiro",
    cacador = "cacador",
}

TsT.PathAliases = {
    specialist_nature = "fazendeiro",
    specialist_forge = "artesao",
    build = "construtor",
    builder = "construtor",
}

TsT.FameLevels = {
    { nivel = 1, nome = "UI_TsT_Fame_Level_1", fameMin = 0 },
    { nivel = 2, nome = "UI_TsT_Fame_Level_2", fameMin = 150 },
    { nivel = 3, nome = "UI_TsT_Fame_Level_3", fameMin = 400 },
    { nivel = 4, nome = "UI_TsT_Fame_Level_4", fameMin = 800 },
    { nivel = 5, nome = "UI_TsT_Fame_Level_5", fameMin = 1500 },
}

local function translated(key, fallback)
    if getText and key then
        local txt = getText(key)
        if txt and txt ~= "" and txt ~= key then
            return txt
        end
    end
    return fallback
end

function TsT.getNomeNivel(nivel)
    local fallback = { "Recruta", "Agente", "Veterano", "Elite", "Lenda" }
    local lvl = TsT.FameLevels[nivel]
    return translated(lvl and lvl.nome, fallback[nivel] or "?")
end

TsT.Paths = {
    {
        id = "survivor",
        nome = translated("UI_TsT_Path_Survivor_Name", "Sobrevivente"),
        descricao = translated("UI_TsT_Path_Survivor_Desc", "Aprenda a se estabilizar antes de escolher uma especializacao."),
        foco = translated("UI_TsT_Path_Survivor_Focus", "Estabilizacao"),
        cor = { r = 0.18, g = 0.65, b = 0.30, a = 1.0 },
        corHex = "#2EA64D",
        initial = true,
    },
    {
        id = "combatant",
        nome = translated("UI_TsT_Path_Combatant_Name", "Combatente"),
        descricao = translated("UI_TsT_Path_Combatant_Desc", "Foco em exterminio massivo e controle de hordas. O volume de mortes equilibra a simplicidade da tarefa. Missoes mais dificeis exigem loot raro de areas militares e policiais."),
        foco = translated("UI_TsT_Path_Combatant_Focus", "Exterminio e controle de hordas"),
        cor = { r = 0.82, g = 0.16, b = 0.08, a = 1.0 },
        corHex = "#D12914",
        advanced = true,
        tipoMissao = "KILL",
    },
    {
        id = "fazendeiro",
        nome = translated("UI_TsT_Path_Farmer_Name", "Fazendeiro"),
        descricao = translated("UI_TsT_Path_Farmer_Desc", "Foco em agricultura, pecuaria, recolha e pesca. Missoes avancadas exigem combinar habilidades de coleta com pesca ativa e processamento de recursos naturais."),
        foco = translated("UI_TsT_Path_Farmer_Focus", "Agricultura, pecuaria e pesca"),
        cor = { r = 0.78, g = 0.56, b = 0.12, a = 1.0 },
        corHex = "#C78F1E",
        advanced = true,
        tipoMissao = "LOOT",
    },
    {
        id = "construtor",
        nome = translated("UI_TsT_Path_Builder_Name", "Construtor"),
        descricao = translated("UI_TsT_Path_Builder_Desc", "Foco em estruturas de madeira e alvenaria. Missoes avancadas exigem materiais de construcao processados e acesso a areas industriais para canos e cimento."),
        foco = translated("UI_TsT_Path_Builder_Focus", "Estruturas e materiais"),
        cor = { r = 0.20, g = 0.55, b = 0.82, a = 1.0 },
        corHex = "#338CD1",
        advanced = true,
        tipoMissao = "LOOT",
    },
    {
        id = "artesao",
        nome = translated("UI_TsT_Path_Artisan_Name", "Mestre Artesao"),
        descricao = translated("UI_TsT_Path_Artisan_Desc", "Foco em forja, reparo e melhoria de equipamentos. Missoes avancadas exigem materiais raros como silex, lingotes fundidos e dominio da metalurgia improvisada."),
        foco = translated("UI_TsT_Path_Artisan_Focus", "Forja e reparos"),
        cor = { r = 0.74, g = 0.38, b = 0.16, a = 1.0 },
        corHex = "#BD6129",
        advanced = true,
        tipoMissao = "LOOT",
    },
    {
        id = "engenheiro",
        nome = translated("UI_TsT_Path_Engineer_Name", "Engenheiro"),
        descricao = translated("UI_TsT_Path_Engineer_Desc", "Foco em mecanica, metalurgia e eletrica. Missoes avancadas exigem pecas raras de motores, radiadores e alternadores encontrados em areas industriais e garagens."),
        foco = translated("UI_TsT_Path_Engineer_Focus", "Mecanica e eletrica"),
        cor = { r = 0.20, g = 0.55, b = 0.82, a = 1.0 },
        corHex = "#338CD1",
        advanced = true,
        tipoMissao = "LOOT",
    },
    -- Home of the hunt and kill-zone missions (objectives.killTarget and
    -- objectives.zone, see TsT_Missions.lua). It ships with NO missions in the
    -- catalog on purpose: they are created and tuned from the admin panel,
    -- where a zone can be placed at the admin's own position. Nothing ties
    -- those two mechanics to this specialization - any other may use them.
    {
        id = "cacador",
        nome = translated("UI_TsT_Path_Hunter_Name", "Cacador"),
        descricao = translated("UI_TsT_Path_Hunter_Desc", "Foco em cacadas e limpeza de areas marcadas. As missoes mandam voce a um ponto do mapa: eliminar bandidos hostis ou varrer os zumbis de uma zona."),
        foco = translated("UI_TsT_Path_Hunter_Focus", "Cacadas e zonas de abate"),
        cor = { r = 0.70, g = 0.45, b = 0.95, a = 1.0 },
        corHex = "#B373F2",
        advanced = true,
        tipoMissao = "KILL",
    },
}

-- Order of the specializations everywhere they are listed. New ones go at the
-- end: every player's progress table gains the missing entry on its own (see
-- ensureAdvancedProgress), with no migration.
TsT.AdvancedPathIds = { "combatant", "fazendeiro", "construtor", "artesao", "engenheiro", "cacador" }

function TsT.normalizePathId(id)
    return TsT.PathAliases[id] or id
end

function TsT.getPathById(id)
    id = TsT.normalizePathId(id)
    for _, path in ipairs(TsT.Paths) do
        if path.id == id then
            return path
        end
    end
    return nil
end

function TsT.getAdvancedPathById(id)
    local path = TsT.getPathById(id)
    if path and path.advanced then
        return path
    end
    return nil
end

function TsT.isAdvancedPath(id)
    return TsT.getAdvancedPathById(id) ~= nil
end

function TsT.getNivelFama(fama)
    fama = tonumber(fama) or 0
    local nivel = 1
    local nomeNivel = TsT.getNomeNivel(1)
    for _, lvl in ipairs(TsT.FameLevels) do
        if fama >= lvl.fameMin then
            nivel = lvl.nivel
            nomeNivel = TsT.getNomeNivel(lvl.nivel)
        end
    end
    return nivel, nomeNivel
end

function TsT.getFameMinParaTier(tier)
    for _, lvl in ipairs(TsT.FameLevels) do
        if lvl.nivel == tier then
            return lvl.fameMin
        end
    end
    return 0
end

-- No `money` here: tampinhas are a single global wallet (data.money), because
-- the shop is one shared catalog. Only fame stays per specialization, since it
-- is what drives each specialization's own tier.
function TsT.newAdvancedPathState()
    return {
        fame = 0,
        completedMissions = {},
        activeDailyMission = nil,
        activeDailyMissionData = {},
        lastDailyCompletionTime = nil,
        dailyAcceptedAt = nil,
        dailyMissionIndex = 1,
    }
end

function TsT.createDefaultData()
    local advancedProgress = {}
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        advancedProgress[pathId] = TsT.newAdvancedPathState()
    end

    return {
        schema = TsT.SCHEMA_ID,
        stage = "survivor",
        currentPath = nil,
        welcomeSeen = false,
        survivorProgress = {
            completedMissions = {},
        },
        advancedProgress = advancedProgress,
        money = 0,
        -- One held mission per specialization (survivor counts as one):
        -- activeMissions[pathId] = { id = missionId, data = progress }.
        activeMissions = {},
        eventContrib = {},
        pendingEventRewards = {},
        lastDailyCompletionTime = nil,
        monitorPosition = nil,
        monitorCompact = false,
        iconPosition = nil,
        recentHistory = {},
    }
end

local function migrateAdvancedAliases(data)
    data.advancedProgress = data.advancedProgress or {}
    for alias, canonical in pairs(TsT.PathAliases or {}) do
        if data.advancedProgress[alias] and not data.advancedProgress[canonical] then
            data.advancedProgress[canonical] = data.advancedProgress[alias]
        end
    end
end

local function ensureAdvancedProgress(data)
    data.advancedProgress = data.advancedProgress or {}
    migrateAdvancedAliases(data)
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        data.advancedProgress[pathId] = data.advancedProgress[pathId] or TsT.newAdvancedPathState()
        local pathData = data.advancedProgress[pathId]
        pathData.fame = pathData.fame or 0
        pathData.completedMissions = pathData.completedMissions or {}
        pathData.activeDailyMission = pathData.activeDailyMission
        pathData.activeDailyMissionData = pathData.activeDailyMissionData or {}
        pathData.lastDailyCompletionTime = pathData.lastDailyCompletionTime
        pathData.dailyAcceptedAt = pathData.dailyAcceptedAt
        if pathData.activeDailyMission
            and tonumber(pathData.lastDailyCompletionTime)
            and tonumber(pathData.dailyAcceptedAt)
            and tonumber(pathData.lastDailyCompletionTime) >= tonumber(pathData.dailyAcceptedAt) then
            pathData.activeDailyMission = nil
            pathData.activeDailyMissionData = {}
            pathData.dailyAcceptedAt = nil
        end
        if not pathData.activeDailyMission then
            pathData.activeDailyMissionData = {}
            pathData.dailyAcceptedAt = nil
        end
        pathData.dailyMissionIndex = pathData.dailyMissionIndex or 1
    end
end

-- Folds the old per-specialization wallets into the single global one. Runs
-- once: after it, data.money is a number, so the nil check never fires again.
-- Nobody loses tampinhas - the five balances are summed, not discarded.
local function migrateGlobalMoney(data)
    if data.money ~= nil then return end
    local total = 0
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        local pathData = data.advancedProgress and data.advancedProgress[pathId]
        if pathData then
            total = total + (tonumber(pathData.money) or 0)
            pathData.money = nil
        end
    end
    data.money = total
end

local function migrateGlobalDailyCooldown(data)
    local latest = tonumber(data.lastDailyCompletionTime) or 0
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        local pathData = data.advancedProgress and data.advancedProgress[pathId]
        latest = math.max(latest, tonumber(pathData and pathData.lastDailyCompletionTime) or 0)
    end
    if latest > 0 then data.lastDailyCompletionTime = latest end
end

local function migrateMissionIdAliases(data)
    local function remapCompleted(pathId, fromId, toId)
        local pathData = data.advancedProgress and data.advancedProgress[pathId]
        local completed = pathData and pathData.completedMissions
        if completed and completed[fromId] == true then
            completed[toId] = true
            completed[fromId] = nil
        end
    end

    -- The active mission is no longer tied to a single chosen path, so remap it
    -- purely by id.
    local function remapActive(pathId, fromId, toId)
        for _, entry in pairs(data.activeMissions or {}) do
            if type(entry) == "table" and entry.id == fromId then
                entry.id = toId
            end
        end
    end

    for i = 1, 5 do
        local suffix = string.format("%02d", i)
        -- NOTE: there used to be a "cons_t1_XX" -> "art_t1_XX" remap here for
        -- a very old naming scheme where the Artesao missions were mistakenly
        -- prefixed "cons_t1_". It was removed because "cons_t1_XX" is now the
        -- CURRENT, live id space for the Construtor path's own tier-1
        -- missions (see addAdvanced("construtor", "cons", ...) in
        -- TsT_Missions.lua), so that remap was silently hijacking any player's
        -- freshly accepted/completed Construtor mission into the equivalent
        -- Artesao one on every snapshot sync. Do not reintroduce it.

        local oldGeneratedBuilderId = "build_t1_" .. suffix
        local newBuilderId = "cons_t1_" .. suffix
        remapCompleted("construtor", oldGeneratedBuilderId, newBuilderId)
        remapActive("construtor", oldGeneratedBuilderId, newBuilderId)
    end
end

-- ------------------------------------------------------------
-- Held missions: one per specialization
-- ------------------------------------------------------------
-- data.activeMissions[pathId] = { id = missionId, data = progress table }.
-- The survivor route uses the "survivor" key; it only ever unlocks one
-- mission at a time, so it holds at most one anyway. The daily is separate
-- (pathData.activeDailyMission) and stays limited to ONE across every
-- specialization, see TsT.getActiveDailyContext.

local function activeSlots(data)
    if type(data.activeMissions) ~= "table" then data.activeMissions = {} end
    return data.activeMissions
end

-- Order the held missions are listed in: survivor first, then the
-- specializations in their usual order.
local function heldOrder()
    local order = { "survivor" }
    for _, pathId in ipairs(TsT.AdvancedPathIds) do order[#order + 1] = pathId end
    return order
end

function TsT.getActiveMissionEntry(data, pathId)
    if type(data) ~= "table" or not pathId then return nil end
    local entry = activeSlots(data)[pathId]
    if type(entry) == "table" and entry.id then
        entry.data = type(entry.data) == "table" and entry.data or {}
        return entry
    end
    return nil
end

-- pathId and entry holding missionId, or nil.
function TsT.findActiveMission(data, missionId)
    if type(data) ~= "table" or not missionId then return nil end
    for pathId, entry in pairs(activeSlots(data)) do
        if type(entry) == "table" and entry.id == missionId then
            entry.data = type(entry.data) == "table" and entry.data or {}
            return pathId, entry
        end
    end
    return nil
end

function TsT.isMissionActive(data, missionId)
    return TsT.findActiveMission(data, missionId) ~= nil
end

-- Every held (non-daily) mission, as { pathId, id, mission, missionData },
-- in heldOrder. Entries whose mission no longer resolves are skipped.
function TsT.getActiveMissionList(data)
    local result = {}
    if type(data) ~= "table" then return result end
    for _, pathId in ipairs(heldOrder()) do
        local entry = TsT.getActiveMissionEntry(data, pathId)
        local mission = entry and TsT.getMissionById and TsT.getMissionById(entry.id) or nil
        if mission then
            result[#result + 1] = { pathId = pathId, id = entry.id, mission = mission, missionData = entry.data }
        end
    end
    return result
end

function TsT.hasActiveMission(data)
    if type(data) ~= "table" then return false end
    for _, entry in pairs(activeSlots(data)) do
        if type(entry) == "table" and entry.id then return true end
    end
    return false
end

function TsT.setActiveMission(data, pathId, missionId, missionData)
    activeSlots(data)[pathId] = { id = missionId, data = missionData or {} }
end

function TsT.clearActiveMission(data, pathId)
    if pathId then activeSlots(data)[pathId] = nil end
end

-- Saves from before this change held a single mission in data.activeMission /
-- data.activeMissionData. Moves it into its specialization's slot, once.
local function migrateSingleActiveMission(data)
    local slots = activeSlots(data)
    if data.activeMission then
        local mission = TsT.getMissionById and TsT.getMissionById(data.activeMission) or nil
        if mission and mission.pathId and not slots[mission.pathId] then
            slots[mission.pathId] = {
                id = data.activeMission,
                data = type(data.activeMissionData) == "table" and data.activeMissionData or {},
            }
        end
    end
    data.activeMission = nil
    data.activeMissionData = nil
end

-- Exported (not just local) so admin actions that remove a mission/daily
-- mission (see TsT_AdminManager.lua) can immediately un-stick any online
-- player currently holding it, instead of waiting for their next relog.
function TsT.clearInvalidActiveMission(data)
    local slots = activeSlots(data)
    for pathId, entry in pairs(slots) do
        local valid = type(entry) == "table" and entry.id ~= nil
        local mission = valid and TsT.getMissionById(entry.id) or nil
        -- The slot must match the mission's own specialization: that is what
        -- keeps it at one held mission per specialization.
        valid = mission ~= nil and mission.pathId == pathId
        if valid and mission.pathId == "survivor" then
            valid = data.stage == "survivor"
        elseif valid then
            valid = data.stage == "advanced"
        end
        if valid and TsT.isMissionCompleted and TsT.isMissionCompleted(data, entry.id) then
            valid = false
        end
        if not valid then
            slots[pathId] = nil
        elseif type(entry.data) ~= "table" then
            entry.data = {}
        end
    end
end

-- Scans every specialization, not just a single "current" one: a daily can now
-- be held on any of them.
function TsT.clearInvalidActiveDailyMission(data)
    if data.stage ~= "advanced" then return end
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        local pathData = data.advancedProgress and data.advancedProgress[pathId]
        if pathData and pathData.activeDailyMission then
            local mission = TsT.getDailyMissionById(pathData.activeDailyMission)
            if not mission or mission.pathId ~= pathId then
                pathData.activeDailyMission = nil
                pathData.activeDailyMissionData = {}
                pathData.dailyAcceptedAt = nil
            end
        end
    end
end

function TsT.ensureReformData(data)
    if type(data) ~= "table" or data.schema ~= TsT.SCHEMA_ID then
        return TsT.createDefaultData()
    end

    data.stage = data.stage or "survivor"
    if data.stage ~= "survivor" and data.stage ~= "advanced" then
        data.stage = "survivor"
        data.currentPath = nil
    end
    if data.currentPath then
        data.currentPath = TsT.normalizePathId(data.currentPath)
    end
    -- An unknown focus specialization only clears the focus. It must never
    -- demote the player back to the survivor stage: advanced access is earned
    -- by finishing the survivor route, not by holding a valid focus.
    if data.currentPath and not TsT.isAdvancedPath(data.currentPath) then
        data.currentPath = nil
    end
    data.welcomeSeen = data.welcomeSeen == true
    data.survivorProgress = data.survivorProgress or {}
    data.survivorProgress.completedMissions = data.survivorProgress.completedMissions or {}
    ensureAdvancedProgress(data)
    -- Finishing the survivor route unlocks every specialization automatically.
    -- Also migrates saves made before the reform, where a player could sit at
    -- stage "survivor" with the route already complete waiting to pick a path.
    if data.stage == "survivor" and TsT.isSurvivorRouteComplete and TsT.isSurvivorRouteComplete(data) then
        data.stage = "advanced"
    end
    migrateGlobalMoney(data)
    migrateGlobalDailyCooldown(data)
    migrateSingleActiveMission(data)
    migrateMissionIdAliases(data)
    TsT.clearInvalidActiveMission(data)
    TsT.clearInvalidActiveDailyMission(data)
    data.eventContrib = data.eventContrib or {}
    data.pendingEventRewards = data.pendingEventRewards or {}
    data.lastDailyCompletionTime = data.lastDailyCompletionTime
    if type(data.monitorPosition) ~= "table" or data.monitorPosition.x == nil or data.monitorPosition.y == nil then
        data.monitorPosition = nil
    end
    data.monitorCompact = data.monitorCompact == true
    if type(data.iconPosition) ~= "table" or data.iconPosition.x == nil or data.iconPosition.y == nil then
        data.iconPosition = nil
    end
    data.recentHistory = data.recentHistory or {}
    return data
end

function TsT.initModData(player)
    local md = player:getModData()
    md.TsT = TsT.ensureReformData(md.TsT)
    return md.TsT
end

function TsT.getModData(player)
    return TsT.initModData(player)
end

-- The player's "focus" specialization. Since the reform that unlocked every
-- specialization at once, this NO LONGER gates anything: it only decides which
-- specialization the UI pre-selects (mission board tab, shop wallet) and is
-- freely changeable. Kept under the old `currentPath` field name so existing
-- saves, admin snapshots and the admin panel keep working untouched.
function TsT.getFocusPath(data)
    if not data then return TsT.AdvancedPathIds[1] end
    local focus = data.currentPath and TsT.normalizePathId(data.currentPath) or nil
    if focus and TsT.isAdvancedPath(focus) then return focus end
    return TsT.AdvancedPathIds[1]
end

-- Per-specialization progress accessor. Every advanced specialization is always
-- available once the survivor route is done, so callers must say WHICH one they
-- mean instead of relying on a single locked path.
function TsT.getAdvancedData(data, pathId)
    if not data then return nil end
    pathId = TsT.normalizePathId(pathId)
    if not TsT.isAdvancedPath(pathId) then return nil end
    ensureAdvancedProgress(data)
    return data.advancedProgress[pathId]
end

function TsT.isAdvancedStage(data)
    return data ~= nil and data.stage == "advanced"
end

function TsT.getPathFame(data, pathId)
    if not data or not pathId then return 0 end
    pathId = TsT.normalizePathId(pathId)
    ensureAdvancedProgress(data)
    return (data.advancedProgress[pathId] and data.advancedProgress[pathId].fame) or 0
end

-- Tampinhas live in one global wallet shared by every specialization.
function TsT.getMoney(data)
    return tonumber(data and data.money) or 0
end

-- Tier is per specialization: each one has its own fame pool, so a player can
-- be Tier 5 as Combatente and Tier 1 as Fazendeiro at the same time.
function TsT.getTierForPath(data, pathId)
    if not TsT.isAdvancedStage(data) then return 1, TsT.getNomeNivel(1) end
    local pathData = TsT.getAdvancedData(data, pathId)
    if not pathData then return 1, TsT.getNomeNivel(1) end
    return TsT.getNivelFama(pathData.fame or 0)
end

-- The shop is one shared catalog, so its tier gate uses the player's BEST
-- specialization: proving yourself anywhere unlocks the shop tier everywhere.
function TsT.getBestTier(data)
    if not TsT.isAdvancedStage(data) then return 1, TsT.getNomeNivel(1) end
    local best = 1
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        local tier = TsT.getTierForPath(data, pathId)
        if tier > best then best = tier end
    end
    return best, TsT.getNomeNivel(best)
end

-- Total fame across every specialization. Backs the general ranking.
function TsT.getTotalFame(data)
    if not data then return 0 end
    ensureAdvancedProgress(data)
    local total = 0
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        local pathData = data.advancedProgress[pathId]
        total = total + (tonumber(pathData and pathData.fame) or 0)
    end
    return total
end

function TsT.getTimestamp()
    local ok, result = pcall(function() return getTimestamp() end)
    if ok and result then return result end

    local gt = getGameTime and getGameTime() or nil
    if gt and gt.getWorldAgeHours then
        return math.floor(gt:getWorldAgeHours() * 3600)
    end
    return 0
end
