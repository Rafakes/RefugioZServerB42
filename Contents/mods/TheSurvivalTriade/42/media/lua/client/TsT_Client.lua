-- ============================================================
-- TsT_Client.lua - Client bootstrap, HUD and server snapshots
-- Mod: The Survival Triade | Build 42
-- ============================================================

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "TsT_UI_Style"

TsT = TsT or {}
TsT.Client = {}

local function halo(player, text, r, g, b)
    if player and player.HaloText then
        player:HaloText(text, r or 255, g or 255, b or 255)
    end
end

local function cloneTable(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = cloneTable(v) end
    return copy
end

local function refreshMissionMonitor()
    if TsT and TsT.MissionMonitor and TsT.MissionMonitor.refreshVisibility then
        TsT.MissionMonitor.refreshVisibility()
    end
end

local function getMissionKillProgress(player, missionData)
    if type(missionData) ~= "table" then return 0 end
    return tonumber(missionData.killsRealizados) or 0
end

local function applySnapshotToLocal(pos, args)
    pos.schema = args.schema or TsT.SCHEMA_ID
    pos.stage = args.stage or "survivor"
    pos.currentPath = args.currentPath
    pos.welcomeSeen = args.welcomeSeen == true
    if args.survivorProgress ~= nil then pos.survivorProgress = cloneTable(args.survivorProgress) end
    if args.advancedProgress ~= nil then pos.advancedProgress = cloneTable(args.advancedProgress) end
    if args.money ~= nil then pos.money = args.money end
    -- Every snapshot the server sends carries the held missions; an empty map
    -- may arrive as nil, which still means "none held".
    pos.activeMissions = cloneTable(args.activeMissions or {})
    -- Drop the old single-mission fields a pre-update local copy may still
    -- carry, so ensureReformData does not migrate a stale mission back in.
    pos.activeMission = nil
    pos.activeMissionData = nil
    if args.eventContrib ~= nil then pos.eventContrib = cloneTable(args.eventContrib) end
    if args.pendingEventRewards ~= nil then pos.pendingEventRewards = cloneTable(args.pendingEventRewards) end
    if args.lastDailyCompletionTime ~= nil then pos.lastDailyCompletionTime = args.lastDailyCompletionTime end
    if args.monitorPosition ~= nil then pos.monitorPosition = cloneTable(args.monitorPosition) end
    if args.monitorCompact ~= nil then pos.monitorCompact = args.monitorCompact == true end
    if args.iconPosition ~= nil then pos.iconPosition = cloneTable(args.iconPosition) end
    if args.recentHistory ~= nil then pos.recentHistory = cloneTable(args.recentHistory) end
    if args.adminBypassMissionObjectives ~= nil then pos.adminBypassMissionObjectives = args.adminBypassMissionObjectives == true end
    TsT.ensureReformData(pos)
end

local tickCounter = 0

local function onPlayerUpdate(player)
    if not player or not player:isLocalPlayer() then return end
    local pos = TsT.getModData(player)
    -- The held daily can be on any specialization now, so scan for it.
    local _, pathData = TsT.getActiveDailyContext(pos)
    local hasDaily = pathData and pathData.activeDailyMission
    if not TsT.hasActiveMission(pos) and not hasDaily then return end

    tickCounter = tickCounter + 1
    if tickCounter < 15 then return end
    tickCounter = 0

    for _, held in ipairs(TsT.getActiveMissionList(pos)) do
        local mission = held.mission
        if (mission.type == "KILL" or mission.type == "MIXED") and mission.objectives and mission.objectives.kills then
            local kills = getMissionKillProgress(player, held.missionData)
            if kills > 0 and kills < mission.objectives.kills then
                halo(player, mission.title .. ": " .. kills .. "/" .. mission.objectives.kills, 255, 200, 100)
            end
        end
    end
    if hasDaily then
        local dailyMission = TsT.getDailyMissionById(pathData.activeDailyMission)
        if dailyMission and (dailyMission.type == "KILL" or dailyMission.type == "MIXED") and dailyMission.objectives and dailyMission.objectives.kills then
            local data = pathData.activeDailyMissionData or {}
            local kills = getMissionKillProgress(player, data)
            if kills > 0 then
                halo(player, dailyMission.title .. ": " .. math.min(kills, dailyMission.objectives.kills) .. "/" .. dailyMission.objectives.kills, 255, 220, 120)
            end
        end
    end
end

local function routeHudOpen()
    local player = getPlayer()
    if not player then return end
    local pos = TsT.getModData(player)

    if not pos.welcomeSeen then
        if TsT_Welcome then TsT_Welcome:openPanel() end
        return
    end

    -- No forced specialization modal any more: finishing the survivor route
    -- unlocks all five, and picking a "focus" is optional (Status tab).
    TsT.Client.toggleMissionBoard()
end

local function onKeyPressed(key)
    local f9Key = (Keyboard and Keyboard.KEY_F9) or 67
    if key == f9Key then routeHudOpen() end
end

local function onServerCommand(module, command, args)
    if module ~= "TsT" then return end
    args = args or {}
    local player = getPlayer()
    if not player then return end
    local pos = TsT.getModData(player)

    if command == "SyncData" then
        applySnapshotToLocal(pos, args)
        if args.adminCatalog and TsT.AdminOverrides then
            TsT.AdminOverrides.applyRemote(args.adminCatalog)
        end
        TsT.Client.mostrarHUD()
        refreshMissionMonitor()
        if TsT_MissionBoard and TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        return
    end

    if command == "WelcomeSeen" then
        applySnapshotToLocal(pos, args)
        if TsT_Welcome and TsT_Welcome.instance then TsT_Welcome.instance:close() end
        if TsT_MissionBoard and TsT_MissionBoard.openPanel then
            TsT_MissionBoard:openPanel()
        elseif TsT_MissionBoard then
            TsT_MissionBoard:togglePanel()
        end
        return
    end

    if command == "AdvancedPathChosen" or command == "AdvancedPathChanged" then
        applySnapshotToLocal(pos, args)
        if TsT_PathSelect and TsT_PathSelect.instance then TsT_PathSelect.instance:close() end
        halo(player, "Foco de especializacao definido.", 100, 255, 100)
        if TsT_MissionBoard and TsT_MissionBoard.instance then
            TsT_MissionBoard.instance:refreshContent()
        elseif TsT_MissionBoard then
            TsT_MissionBoard:togglePanel()
        end
        return
    end

    if command == "MissionAccepted" then
        if args.snapshot then
            applySnapshotToLocal(pos, args.snapshot)
        elseif args.pathId then
            TsT.setActiveMission(pos, args.pathId, args.missionId, cloneTable(args.missionData or {}))
        end
        halo(player, "Missao aceita.", 100, 200, 255)
        refreshMissionMonitor()
        if TsT_MissionBoard then TsT_MissionBoard.irParaAtivas(args.missionId) end
        return
    end

    if command == "MissionProgressUpdated" then
        if args.snapshot then applySnapshotToLocal(pos, args.snapshot) end
        halo(player, "Itens entregues.", 100, 255, 200)
        refreshMissionMonitor()
        if TsT_MissionBoard and TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        return
    end

    if command == "MissionKillProgress" then
        if type(args.missionKills) == "table" then
            for missionId, kills in pairs(args.missionKills) do
                local _, held = TsT.findActiveMission(pos, missionId)
                if held then held.data.killsRealizados = kills end
            end
        end
        local _, pathData = TsT.getActiveDailyContext(pos)
        if pathData and args.dailyMissionId and pathData.activeDailyMission == args.dailyMissionId and args.dailyKills ~= nil then
            pathData.activeDailyMissionData = pathData.activeDailyMissionData or {}
            pathData.activeDailyMissionData.killsRealizados = args.dailyKills
        end
        refreshMissionMonitor()
        if TsT_MissionBoard and TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        return
    end

    if command == "MissionSuccess" then
        if args.snapshot then applySnapshotToLocal(pos, args.snapshot) end
        local heldPathId = TsT.findActiveMission(pos, args.missionId)
        if heldPathId then TsT.clearActiveMission(pos, heldPathId) end
        halo(player, "Missao concluida.", 100, 255, 100)
        if args.survivorComplete and args.stage == "advanced" then
            halo(player, "Todas as especializacoes foram liberadas!", 255, 220, 80)
        end
        refreshMissionMonitor()
        if TsT_MissionBoard and TsT_MissionBoard.instance then
            TsT_MissionBoard.instance:refreshContent()
        end
        return
    end

    if command == "MissionAbandoned" then
        if args.snapshot then applySnapshotToLocal(pos, args.snapshot) end
        local heldPathId = TsT.findActiveMission(pos, args.missionId)
        if heldPathId then TsT.clearActiveMission(pos, heldPathId) end
        halo(player, "Missao abandonada.", 220, 120, 80)
        refreshMissionMonitor()
        if TsT_MissionBoard and TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        return
    end

    if command == "DailyMissionAccepted" then
        if args.snapshot then applySnapshotToLocal(pos, args.snapshot) end
        local pathData = TsT.getAdvancedData(pos, args.pathId)
        if pathData then
            pathData.activeDailyMission = args.missionId
            pathData.activeDailyMissionData = cloneTable(args.missionData or {})
        end
        halo(player, "Missao diaria aceita.", 100, 200, 255)
        refreshMissionMonitor()
        if TsT_MissionBoard then TsT_MissionBoard.irParaAtivas() end
        return
    end

    if command == "DailyMissionProgressUpdated" then
        if args.snapshot then applySnapshotToLocal(pos, args.snapshot) end
        halo(player, "Itens entregues.", 100, 255, 200)
        refreshMissionMonitor()
        if TsT_MissionBoard and TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        return
    end

    if command == "DailyMissionSuccess" then
        if args.snapshot then applySnapshotToLocal(pos, args.snapshot) end
        halo(player, "Missao diaria concluida.", 100, 255, 100)
        refreshMissionMonitor()
        if TsT_MissionBoard and TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        return
    end

    if command == "DailyMissionAbandoned" then
        if args.snapshot then applySnapshotToLocal(pos, args.snapshot) end
        halo(player, "Missao diaria abandonada.", 220, 120, 80)
        refreshMissionMonitor()
        if TsT_MissionBoard and TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        return
    end

    if command == "ShopSuccess" then
        if args.novoMoney ~= nil then pos.money = args.novoMoney end
        halo(player, "Comprado: " .. tostring(args.nome or "item"), 255, 220, 80)
        if TsT_MissionBoard and TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        return
    end

    if command == "RankingData" then
        if TsT_MissionBoard and TsT_MissionBoard.onRankingData then TsT_MissionBoard.onRankingData(args) end
        return
    end

    if command == "EventSync" then
        if TsT_MissionBoard and TsT_MissionBoard.onEventSync then TsT_MissionBoard.onEventSync(args) end
        return
    end

    if command == "EventProgressUpdate" then
        if TsT_MissionBoard and TsT_MissionBoard.onEventProgressUpdate then TsT_MissionBoard.onEventProgressUpdate(args) end
        return
    end

    if command == "EventDepositOk" then
        halo(player, "Deposito confirmado.", 100, 255, 200)
        if args.progress and TsT_MissionBoard and TsT_MissionBoard.onEventProgressUpdate then
            TsT_MissionBoard.onEventProgressUpdate({ type = "items", value = args.progress.items })
        end
        return
    end

    if command == "EventCompleted" then
        -- Event fame lands on the focus specialization; tampinhas are global.
        local pathData = TsT.getAdvancedData(pos, args.pathId)
        if pathData and args.novaFama ~= nil then pathData.fame = args.novaFama end
        if args.novoMoney ~= nil then pos.money = args.novoMoney end
        if args.recentHistory ~= nil then
            pos.recentHistory = cloneTable(args.recentHistory)
        end
        if isClient() then sendClientCommand(player, "TsT", "RequestSync", {}) end
        halo(player, "Evento concluido: " .. tostring(args.title or ""), 255, 220, 80)
        if TsT_MissionBoard and TsT_MissionBoard.instance then TsT_MissionBoard.instance:refreshContent() end
        return
    end

    -- A site mission's last kill landed and its loot bag was dropped where
    -- it happened (server/TsT_SiteManager.lua).
    if command == "SiteCleared" then
        local text = "Local limpo! Uma bolsa de suprimentos caiu por perto."
        if getText then
            local value = getText("UI_TsT_Site_Cleared")
            if value and value ~= "" and value ~= "UI_TsT_Site_Cleared" then text = value end
        end
        halo(player, text, 255, 220, 80)
        return
    end

    if command == "Error" or command == "EventError" then
        halo(player, args.msg or "Erro", 255, 80, 80)
        return
    end
end

local hudIcon = nil
local ICON_SIZE = 42
local HINT_GAP = 8
local HINT_W = 150
local HINT_H = 40
local ICON_CHAT_GAP = 12
local hintDismissed = false
local TsT_HUDIcon = ISPanel:derive("TsT_HUDIcon")

-- The vanilla client renders its own "CLIENT"/"ADMIN" debug-panel toggle
-- buttons fixed in the extreme top-left corner for players with admin/mod
-- access, on top of every mod's UI and capturing every click over its own
-- area. If this icon is ever dragged (or loads from a stale saved position)
-- under that corner, it becomes completely unresponsive - not just to
-- dragging, to the open-panel click too - because the vanilla panel eats the
-- input before this icon ever sees it, and there is no way to drag it back
-- out from inside a dead zone. So this is a hard exclusion, not just a spawn
-- hint: both the default/saved position and every drag frame are kept
-- outside of it. Sized generously (6 icon-widths) since the exact vanilla
-- panel bounds are not exposed to Lua and are not worth hardcoding
-- precisely. (Ranking Z's own HUD icon hit exactly this - see RankingZ_UI_
-- Button.lua for the same fix.)
local RESERVED_CORNER_W = ICON_SIZE * 6
local RESERVED_CORNER_H = ICON_SIZE * 6

-- Pushes (x, y) out of the reserved corner along whichever axis is closer to
-- already being clear, so the icon slides along the zone's edge instead of
-- jumping across the screen when a drag or a stale save lands inside it.
local function keepOutOfReservedCorner(x, y)
    if x >= RESERVED_CORNER_W or y >= RESERVED_CORNER_H then
        return x, y
    end
    local penetrationX = RESERVED_CORNER_W - x
    local penetrationY = RESERVED_CORNER_H - y
    if penetrationX <= penetrationY then
        return RESERVED_CORNER_W, y
    end
    return x, RESERVED_CORNER_H
end

local function defaultIconPosition()
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local player = getPlayer()
    if player and TsT.getModData then
        local pos = TsT.getModData(player)
        local saved = pos and pos.iconPosition or nil
        if type(saved) == "table" and saved.x ~= nil and saved.y ~= nil then
            local x = math.max(0, math.min(sw - ICON_SIZE, tonumber(saved.x) or 0))
            local y = math.max(0, math.min(sh - ICON_SIZE, tonumber(saved.y) or 0))
            return keepOutOfReservedCorner(x, y)
        end
    end
    if ISChat and ISChat.instance then
        local chat = ISChat.instance
        local x = math.max(0, math.min(sw - ICON_SIZE, chat:getX()))
        local y = math.max(0, chat:getY() - ICON_SIZE - ICON_CHAT_GAP)
        return x, y
    end
    return 15, math.max(0, sh - 400 - ICON_SIZE - ICON_CHAT_GAP)
end

local function saveIconPosition(icon)
    local player = getPlayer()
    if not player then return end
    local pos = TsT.getModData and TsT.getModData(player) or nil
    if pos then pos.iconPosition = { x = icon:getX(), y = icon:getY() } end
    if isClient() then
        sendClientCommand(player, "TsT", "saveIconPosition", { x = icon:getX(), y = icon:getY() })
    end
end

function TsT_HUDIcon:new(x, y)
    local o = ISPanel:new(x, y, ICON_SIZE, ICON_SIZE)
    setmetatable(o, self)
    self.__index = self
    o.background = false          -- the body is drawn in render() (TsT_UI_Style)
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o._dragging = false
    o._hasMoved = false
    return o
end

function TsT_HUDIcon:clampToScreen()
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local x = math.max(0, math.min(sw - self:getWidth(), self:getX()))
    local y = math.max(0, math.min(sh - ICON_SIZE, self:getY()))
    -- Runs every frame regardless of how the position was set, which is what
    -- self-heals an icon that is already stuck under the vanilla admin
    -- corner from an earlier session (dragged there before this check
    -- existed, or loaded from a stale save) without needing the player to
    -- click it - the one thing it cannot do while trapped there.
    local keptX, keptY = keepOutOfReservedCorner(x, y)
    self:setX(keptX)
    self:setY(keptY)
end

function TsT_HUDIcon:prerender()
    self:clampToScreen()
end

function TsT_HUDIcon:render()
    local showHint = not hintDismissed
    local targetW = showHint and (ICON_SIZE + HINT_GAP + HINT_W) or ICON_SIZE
    if self:getWidth() ~= targetW then self:setWidth(targetW) end

    local hovered = self._dragging or (self.isMouseOver and self:isMouseOver() and self:getMouseX() <= ICON_SIZE)
    TsT_Style.hudBody(self, ICON_SIZE, hovered)
    -- The mod's own mission icon, as it always was (kept on purpose).
    local tex = getTexture("media/textures/UI/TsT_MissionsIcon.png")
    if tex then
        self:drawTextureScaled(tex, 2, 2, ICON_SIZE - 4, ICON_SIZE - 4, 1)
    else
        local gc = TsT_Style.c.gold
        self:drawTextCentre("TsT", ICON_SIZE / 2, ICON_SIZE / 2 - 8, gc.r, gc.g, gc.b, 1, TsT_Style.font.title)
    end

    if showHint then
        local hintX = ICON_SIZE + HINT_GAP
        local hintY = math.floor((ICON_SIZE - HINT_H) / 2)
        local hintCenterX = hintX + math.floor(HINT_W / 2)
        TsT_Style.hudHint(self, hintX, hintY, HINT_W, HINT_H)
        local gc, tc = TsT_Style.c.gold, TsT_Style.c.text
        self:drawTextCentre("Clique aqui!", hintCenterX, hintY + 4, gc.r, gc.g, gc.b, 1, TsT_Style.font.body)
        self:drawTextCentre("Missoes", hintCenterX, hintY + 20, tc.r, tc.g, tc.b, 1, TsT_Style.font.body)
    end
end

function TsT_HUDIcon:onMouseDown(x, y)
    self:bringToTop()
    self._dragging = true
    self._hasMoved = false
end

function TsT_HUDIcon:onMouseMove(dx, dy)
    if not self._dragging then return end
    if math.abs(dx) + math.abs(dy) > 0 then self._hasMoved = true end
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    self:setX(math.max(0, math.min(sw - self:getWidth(), self:getX() + dx)))
    self:setY(math.max(0, math.min(sh - ICON_SIZE, self:getY() + dy)))
end

function TsT_HUDIcon:onMouseUp(x, y)
    local moved = self._hasMoved
    self._dragging = false
    self._hasMoved = false
    if moved then
        saveIconPosition(self)
    else
        hintDismissed = true
        routeHudOpen()
    end
end

function TsT_HUDIcon:onMouseMoveOutside(dx, dy)
    if self._dragging then self:onMouseMove(dx, dy) end
end

function TsT_HUDIcon:onMouseUpOutside(x, y)
    local moved = self._hasMoved
    self._dragging = false
    self._hasMoved = false
    if moved then saveIconPosition(self) end
end

-- With the kit's HUD bar (RZUI.HudDock) the mission icon joins the shared bar; the
-- "Clique aqui!" balloon becomes a red dot on the icon until the first click.
local DOCK_ID = "tst_missions"
local docked = false

local function registerInDock()
    local dock = TsT_Style.dock and TsT_Style.dock()
    if not dock then return false end
    dock.register({
        id = DOCK_ID,
        order = 40,
        texture = "media/textures/UI/TsT_MissionsIcon.png",
        inset = 0.05,
        fallback = "TsT",
        tooltip = "Missoes (F9)",
        attention = function() return not hintDismissed end,
        onClick = function()
            hintDismissed = true
            routeHudOpen()
        end,
    })
    docked = true
    return true
end

function TsT.Client.criarHUD()
    if docked then return end
    if registerInDock() then return end
    if hudIcon and hudIcon.javaObject then return end
    local x, y = defaultIconPosition()
    hudIcon = TsT_HUDIcon:new(x, y)
    hudIcon:initialise()
    hudIcon:addToUIManager()
    hudIcon:bringToTop()
    hudIcon.tooltip = "Survival Triade"
end

function TsT.Client.mostrarHUD()
    if docked then return end
    if not hudIcon or not hudIcon.javaObject then
        TsT.Client.criarHUD()
    else
        hudIcon:bringToTop()
    end
end

-- Live position of the mission HUD icon square, so other TsT HUD widgets can
-- dock themselves to it. The icon is draggable and its width changes with the
-- "Clique aqui!" hint, so only the square (ICON_SIZE) is reported and callers
-- must re-read it every frame rather than caching a constant.
-- Returns nil while the icon does not exist.
function TsT.Client.getHUDIconRect()
    if docked then return RZUI.HudDock.getItemRect(DOCK_ID) end
    if not hudIcon or not hudIcon.javaObject then return nil end
    return hudIcon:getX(), hudIcon:getY(), ICON_SIZE, ICON_SIZE
end

function TsT.Client.toggleMissionBoard()
    if TsT_MissionBoard then TsT_MissionBoard:togglePanel() end
end

local function onCreatePlayer()
    local player = getPlayer()
    if not player then return end
    TsT.initModData(player)
    TsT.Client.criarHUD()
    refreshMissionMonitor()
    if isClient() then
        sendClientCommand(player, "TsT", "RequestSync", {})
    end
end

local function onGameStart()
    TsT.Client.criarHUD()
    refreshMissionMonitor()
end

Events.OnPlayerUpdate.Add(onPlayerUpdate)
Events.OnServerCommand.Add(onServerCommand)
Events.OnCreatePlayer.Add(onCreatePlayer)
Events.OnGameStart.Add(onGameStart)
Events.OnKeyPressed.Add(onKeyPressed)

print("[TsT] TsT_Client.lua reform carregado.")
