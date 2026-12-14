-- ============================================================
-- TsT_ZoneMarker.lua - Shows kill zones to the player
-- Mod: The Survival Triade | Build 42
--
-- A KILL / MIXED mission may carry objectives.zone (see the "Kill zones"
-- block in TsT_Missions.lua): only zombies that die inside that circle count.
-- The server enforces that. This file only makes the zone findable:
--
--   * on the world map, the zone of every held mission is drawn as a circle
--     with its name (drawn on top of the map each frame, NOT saved as a map
--     symbol - nothing is left behind in the player's map annotations);
--   * in the world, an arrow around the player points at the zone of a held
--     mission until they are inside it or its kills are done;
--   * "VER NO MAPA" on the mission board opens the map centered on a zone,
--     including the zone of a mission that was not accepted yet.
--
-- Client only, display only: deleting this file removes the markers and
-- leaves the missions themselves working.
-- ============================================================

require "ISUI/Maps/ISWorldMap"

TsT = TsT or {}
TsT.ZoneMarker = TsT.ZoneMarker or {}
local ZM = TsT.ZoneMarker

local ZONE_COLOR = { r = 0.92, g = 0.28, b = 0.22 }
local CIRCLE_SEGMENTS = 40
local UPDATE_TICKS = 30
local MAP_ZOOM = 17.0

-- A mission whose zone the player asked to see without holding it. Only shown
-- while the map opened by showOnMap stays open.
local previewMission = nil
-- The in-world arrow currently pointing at a zone, and what it points at.
local homingMarker = nil
local homingKey = nil
local homingPlayer = nil
-- Set after the map overlay throws once, so a bug here cannot break the map.
local overlayBroken = false
local tickCounter = 0

local function halo(player, text, r, g, b)
    if player and player.HaloText then player:HaloText(text, r or 255, g or 255, b or 255) end
end

local function txt(key, fallback)
    if getText and key then
        local value = getText(key)
        if value and value ~= "" and value ~= key then return value end
    end
    return fallback
end

local function killsDone(mission, missionData)
    local goal = tonumber(mission.objectives and mission.objectives.kills) or 0
    local kills = tonumber(type(missionData) == "table" and missionData.killsRealizados) or 0
    return goal > 0 and kills >= goal
end

-- Missions with a kill zone the player is holding: every held one (one per
-- specialization) and the daily one, each as { mission = , missionData = }.
function ZM.getHeldZoneMissions(player)
    local result = {}
    if not player or not TsT.getModData or not TsT.getMissionZone then return result end
    local pos = TsT.getModData(player)
    if not pos then return result end

    for _, held in ipairs(TsT.getActiveMissionList(pos)) do
        if TsT.getMissionZone(held.mission) then
            table.insert(result, { mission = held.mission, missionData = held.missionData })
        end
    end
    local _, pathData, daily = TsT.getActiveDailyContext(pos)
    if daily and TsT.getMissionZone(daily) then
        table.insert(result, { mission = daily, missionData = pathData.activeDailyMissionData or {} })
    end
    return result
end

-- "na zona" / "a 140 m" for the local player (a tile is roughly a metre).
function ZM.getDistanceText(mission)
    local player = getPlayer()
    if not player then return "" end
    local distance = TsT.getDistanceToMissionZone(mission, player:getX(), player:getY())
    if not distance then return "" end
    if distance <= 0 then return txt("UI_TsT_Zone_Inside", "voce esta na zona") end
    return txt("UI_TsT_Zone_DistancePrefix", "a") .. " " .. tostring(math.floor(distance + 0.5)) .. " m"
end

-- ------------------------------------------------------------
-- World map overlay
-- ------------------------------------------------------------

local function drawZone(map, mission, alpha)
    local zone = TsT.getMissionZone(mission)
    if not zone then return end
    local api = map.mapAPI
    local zx, zy, radius = tonumber(zone.x), tonumber(zone.y), tonumber(zone.radius)
    local c = ZONE_COLOR

    -- The circle is walked in world space and projected point by point, so it
    -- follows the map's zoom and its isometric view.
    local prevX, prevY, topY = nil, nil, nil
    for i = 0, CIRCLE_SEGMENTS do
        local angle = (i / CIRCLE_SEGMENTS) * math.pi * 2
        local wx = zx + radius * math.cos(angle)
        local wy = zy + radius * math.sin(angle)
        local ux, uy = api:worldToUIX(wx, wy), api:worldToUIY(wx, wy)
        if prevX then
            map.javaObject:DrawLine(nil, prevX, prevY, ux, uy, 2, c.r, c.g, c.b, alpha)
        end
        if not topY or uy < topY then topY = uy end
        prevX, prevY = ux, uy
    end

    -- A fixed-size pin at the center keeps the zone visible when the map is
    -- zoomed so far out that the circle is only a few pixels wide.
    local cx, cy = api:worldToUIX(zx, zy), api:worldToUIY(zx, zy)
    map:drawRect(cx - 4, cy - 4, 8, 8, alpha, c.r, c.g, c.b)
    map:drawRectBorder(cx - 5, cy - 5, 10, 10, alpha, 1, 1, 1)

    local label = TsT.getMissionTitle(mission)
    local zoneName = TsT.getMissionZoneName(mission)
    if zoneName then label = zoneName .. " - " .. label end
    local tm = getTextManager()
    local fontH = tm:getFontHeight(UIFont.Small)
    local labelW = tm:MeasureStringX(UIFont.Small, label)
    local labelY = math.min(topY or cy, cy - 5) - fontH - 6
    map:drawRect(cx - labelW / 2 - 6, labelY - 2, labelW + 12, fontH + 4, 0.75 * alpha, 0.05, 0.05, 0.07)
    map:drawTextCentre(label, cx, labelY, 1, 1, 1, alpha, UIFont.Small)
end

function ZM.drawOnWorldMap(map)
    if not map or not map.mapAPI or not map.javaObject then return end
    local player = map.character or getPlayer()
    local previewHeld = false
    for _, held in ipairs(ZM.getHeldZoneMissions(player)) do
        drawZone(map, held.mission, 1)
        if previewMission and held.mission.id == previewMission.id then previewHeld = true end
    end
    if previewMission and not previewHeld then drawZone(map, previewMission, 0.85) end
end

-- The vanilla render is wrapped once; the wrapper looks ZM.drawOnWorldMap up
-- at call time, so reloading this file updates the drawing without stacking
-- a second wrapper on top of the first.
if ISWorldMap and not ISWorldMap.TsT_zoneBaseRender then
    ISWorldMap.TsT_zoneBaseRender = ISWorldMap.render
    function ISWorldMap:render()
        ISWorldMap.TsT_zoneBaseRender(self)
        if overlayBroken then return end
        local ok, err = pcall(TsT.ZoneMarker.drawOnWorldMap, self)
        if not ok then
            overlayBroken = true
            print("[TsT-Zone] marcador do mapa desativado apos erro: " .. tostring(err))
        end
    end
end

-- Opens the world map centered on the mission's zone. Works for any mission
-- with a zone, held or not; the same rules as the map key apply (map allowed
-- by the sandbox, and enough light to read it when the server asks for it).
function ZM.showOnMap(mission)
    local player = getPlayer()
    local zone = TsT.getMissionZone(mission)
    if not player or not zone then return false end

    if not (ISWorldMap and ISWorldMap.IsAllowed and ISWorldMap.IsAllowed()) then
        halo(player, txt("UI_TsT_Zone_MapDisabled", "O mapa esta desativado neste servidor."), 255, 150, 50)
        return false
    end
    if ISWorldMap.NeedsLight and ISWorldMap.NeedsLight() and not isAdmin() and not getCore():getDebug() then
        local tooDark = false
        pcall(function()
            tooDark = player:tooDarkToRead()
            if tooDark and player:getTorchStrength() > 0 then tooDark = false end
        end)
        if tooDark then
            halo(player, getText("ContextMenu_TooDark"), 255, 150, 50)
            return false
        end
    end

    previewMission = mission
    ISWorldMap.ShowWorldMap(player:getPlayerNum(), tonumber(zone.x), tonumber(zone.y), MAP_ZOOM)
    return true
end

-- ------------------------------------------------------------
-- In-world arrow
-- ------------------------------------------------------------

local function removeHoming()
    if homingMarker then
        pcall(function() homingMarker:remove() end)
    end
    homingMarker = nil
    homingKey = nil
    homingPlayer = nil
end

local function updateHoming(player)
    -- Point at the first held zone the player still has to go to: outside it,
    -- with kills left to make. Once inside (or done) the arrow goes away.
    local target = nil
    for _, held in ipairs(ZM.getHeldZoneMissions(player)) do
        if not target
            and not killsDone(held.mission, held.missionData)
            and not TsT.isInsideMissionZone(held.mission, player:getX(), player:getY()) then
            target = held.mission
        end
    end
    if not target then
        removeHoming()
        return
    end

    local zone = TsT.getMissionZone(target)
    local key = tostring(target.id) .. ":" .. tostring(zone.x) .. ":" .. tostring(zone.y)
    if homingMarker and homingKey == key and homingPlayer == player then return end

    removeHoming()
    local c = ZONE_COLOR
    local ok, marker = pcall(function()
        return getWorldMarkers():addPlayerHomingPoint(player, tonumber(zone.x), tonumber(zone.y), c.r, c.g, c.b, 1)
    end)
    if ok and marker then
        homingMarker = marker
        homingKey = key
        homingPlayer = player
    end
end

local function onTick()
    tickCounter = tickCounter + 1
    if tickCounter < UPDATE_TICKS then return end
    tickCounter = 0

    -- A previewed zone only lasts while the map it was opened on is showing.
    if previewMission and not (ISWorldMap_instance and ISWorldMap_instance:isVisible()) then
        previewMission = nil
    end

    local player = getPlayer()
    if not player or player:isDead() then
        removeHoming()
        return
    end
    updateHoming(player)
end

Events.OnTick.Add(onTick)
Events.OnPlayerDeath.Add(removeHoming)
