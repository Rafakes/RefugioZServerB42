-- Zones Refugio Z - client snapshot and presentation.

if isServer() and not isClient() then return end

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISTextEntryBox"
require "ISUI/ISScrollingListBox"
require "ISUI/ISComboBox"
require "ISUI/ISModalDialog"
require "ISUI/Maps/ISWorldMap"

local ZRZ = ZonesRefugioZ
if ZRZ._clientLoaded then return end
ZRZ._clientLoaded = true

local MODULE = ZRZ.MODULE
local snapshot = { stateRevision = 0, enabled = false, zones = {}, templates = {}, lootPresets = {} }
local synchronized = false
local currentZone = nil
local autoSafetyChanged = false
local desiredSafety = nil
local safetyTickCounter = 0
local retryCount = 0
local retryAt = 0
local RETRY_MS = 3000
local RETRY_LIMIT = 10
local mapOverlayEntries = {}

local function sendRequest(command, args)
    args = args or {}
    if sendClientCommand then
        sendClientCommand(MODULE, command, args)
    elseif isServer() then
        triggerEvent("OnClientCommand", MODULE, command, getPlayer(), args)
    end
end

local function requestSnapshot()
    sendRequest("requestSnapshot", {})
end

ZRZ.Client = ZRZ.Client or {}
ZRZ.Client.getSnapshot = function() return snapshot end
ZRZ.Client.isSynchronized = function() return synchronized == true end
ZRZ.Client.sendRequest = sendRequest

-- Runs `onConfirm` right away when `conflicts` (from ZRZ.newZoneOverlaps) is
-- empty; otherwise asks the admin first, listing who rules each shared spot.
local OVERLAP_LIST_LIMIT = 8
ZRZ.Client.confirmOverlaps = function(zoneName, conflicts, onConfirm)
    if not conflicts or #conflicts == 0 then onConfirm(); return end
    local lines = { getText("UI_ZRZ_Overlap_Title", tostring(zoneName or "")), "" }
    for index, entry in ipairs(conflicts) do
        if index > OVERLAP_LIST_LIMIT then
            lines[#lines + 1] = getText("UI_ZRZ_Overlap_More", tostring(#conflicts - OVERLAP_LIST_LIMIT))
            break
        end
        local who = entry.candidateWins and getText("UI_ZRZ_Overlap_ThisWins") or getText("UI_ZRZ_Overlap_OtherWins")
        lines[#lines + 1] = "- " .. tostring(entry.name or entry.id) .. ": " .. who
    end
    lines[#lines + 1] = ""
    lines[#lines + 1] = getText("UI_ZRZ_Overlap_Hint")
    lines[#lines + 1] = getText("UI_ZRZ_Overlap_Confirm")
    local core = getCore()
    local w, h = 460, 200
    local modal = ISModalDialog:new((core:getScreenWidth() - w) / 2, (core:getScreenHeight() - h) / 2, w, h,
        table.concat(lines, "\n"), true, nil, function(_, button)
            if button and button.internal == "YES" then onConfirm() end
        end)
    modal:initialise()
    modal:addToUIManager()
    modal:setAlwaysOnTop(true)
end

local function halo(text, r, g, b)
    local player = getPlayer()
    if player and player.setHaloNote then
        pcall(function() player:setHaloNote(tostring(text), r or 255, g or 255, b or 255, 350) end)
    end
end

local function finiteNumber(value)
    local number = tonumber(value)
    if not number or number ~= number or number == math.huge or number == -math.huge then return nil end
    return number
end

local CLIENT_SPEED_TYPES = {
    Sprinter = 1,
    FastShambler = 2,
    Shambler = 3,
}
local clientZombieSpeedProfiles = {}
local clientZombieSpeedProfileCount = 0

local function applyDirectZombieSpeed(zed, profile)
    return pcall(function()
        if profile == "Sprinter" then zed:doSprinter()
        elseif profile == "FastShambler" then zed:doFastShambler()
        elseif profile == "Shambler" then zed:doShambler()
        else error("unknown_profile") end
    end)
end

local function applyZombieSpeedProfile(zed, id, profile)
    local expected = CLIENT_SPEED_TYPES[profile]
    if not zed or id == nil or not expected then return false end
    local remote = false
    pcall(function() remote = zed:isRemoteZombie() end)
    if remote then return false end
    local key = tostring(id)
    local current = nil
    pcall(function() current = zed:getSpeedType() end)
    local cached = clientZombieSpeedProfiles[key]
    if cached and cached.zed == zed and cached.profile == profile then return true end
    if current == expected then
        if not clientZombieSpeedProfiles[key] then
            clientZombieSpeedProfileCount = clientZombieSpeedProfileCount + 1
        end
        clientZombieSpeedProfiles[key] = { zed = zed, profile = profile }
        return true
    end

    -- Keep the client visual sync light. Forcing makeInactive(true/false) here
    -- can fight chunk reload and make zombies disappear when players return.
    local ok = applyDirectZombieSpeed(zed, profile)
    if not ok then return false end

    local applied = false
    pcall(function() applied = zed:getSpeedType() == expected end)
    if applied or ok then
        if not clientZombieSpeedProfiles[key] then
            clientZombieSpeedProfileCount = clientZombieSpeedProfileCount + 1
        end
        clientZombieSpeedProfiles[key] = { zed = zed, profile = profile }
        if clientZombieSpeedProfileCount > 5000 then
            clientZombieSpeedProfiles = {}
            clientZombieSpeedProfileCount = 0
        end
    end
    return applied
end

local function applyAccessCorrection(args)
    local player = getPlayer()
    local x = finiteNumber(args and args.x)
    local y = finiteNumber(args and args.y)
    local z = finiteNumber(args and args.z)
    if not player or not x or not y or not z then return end
    pcall(function()
        player:setX(x); player:setY(y); player:setZ(z)
        if player.setLx then
            player:setLx(x); player:setLy(y); player:setLz(z)
        end
    end)
end

local banner = nil
local BANNER_TEXTURE_PATHS = {
    low = "media/ui/ZonesRefugioZ/banner_low.png",
    medium = "media/ui/ZonesRefugioZ/banner_medium.png",
    high = "media/ui/ZonesRefugioZ/banner_high.png",
    extreme = "media/ui/ZonesRefugioZ/banner_extreme.png",
    commercial = "media/ui/ZonesRefugioZ/banner_commercial.png",
    safe = "media/ui/ZonesRefugioZ/banner_safe.png",
    camping = "media/ui/ZonesRefugioZ/banner_camping.png",
    fishing = "media/ui/ZonesRefugioZ/banner_fishing.png",
    hunting = "media/ui/ZonesRefugioZ/banner_hunting.png",
    bar = "media/ui/ZonesRefugioZ/banner_bar.png",
    radiation = "media/ui/ZonesRefugioZ/banner_radiation.png",
    event = "media/ui/ZonesRefugioZ/banner_event.png",
}

local function bannerTexture(danger)
    local path = BANNER_TEXTURE_PATHS[danger] or BANNER_TEXTURE_PATHS.low
    local ok, texture = pcall(getTexture, path)
    return ok and texture or nil
end

local function fittingFont(text, maxWidth, preferred, fallback)
    local manager = getTextManager()
    if manager and manager.MeasureStringX and manager:MeasureStringX(preferred, text) > maxWidth then
        return fallback
    end
    return preferred
end

local function showBanner(payload)
    if banner then pcall(function() banner:removeFromUIManager() end); banner = nil end
    local core = getCore()
    local width = math.min(480, math.max(340, math.floor((core:getScreenWidth() - 80) * 0.5)))
    local height = math.floor(width * 0.1875)
    local element = ISUIElement:new((core:getScreenWidth() - width) / 2, 42, width, height)
    element:initialise()
    element.started = getTimestampMs()
    element.life = 4500
    element.payload = payload
    element.danger = BANNER_TEXTURE_PATHS[payload.danger] and payload.danger or "low"
    element.texture = bannerTexture(element.danger)
    function element:prerender() end
    function element:render()
        local age = getTimestampMs() - self.started
        local alpha = 1
        if age < 250 then alpha = age / 250 elseif age > self.life - 650 then alpha = (self.life - age) / 650 end
        alpha = math.max(0, math.min(1, alpha))
        local color = self.payload.color or ZRZ.DANGER.low
        local title = self.payload.title ~= "" and self.payload.title or self.payload.name
        title = title or "Zone"

        if self.texture then
            self:drawTextureScaled(self.texture, 0, 0, self.width, self.height, alpha, 1, 1, 1)
        else
            self:drawRect(0, 0, self.width, self.height, 0.82 * alpha, 0.03, 0.04, 0.04)
            self:drawRectBorder(0, 0, self.width, self.height, alpha, color.r, color.g, color.b)
            self:drawRect(0, 0, 9, self.height, alpha, color.r, color.g, color.b)
        end

        local textX = math.floor(self.width * 0.29)
        -- Texture badge bounds: x=744..1003, y=84..163 on a 1024x192 image.
        local badgeCenterX = math.floor(self.width * (874 / 1024))
        local badgeCenterY = math.floor(self.height * (124 / 192))
        local textMaxWidth = math.floor(self.width * 0.42)
        local titleFont = fittingFont(title, textMaxWidth, UIFont.Medium, UIFont.Small)
        self:drawText(title, textX, math.floor(self.height * 0.17), 0.94, 0.94, 0.91, alpha, titleFont)

        if self.payload.subtitle and self.payload.subtitle ~= "" then
            local subtitle = self.payload.subtitle
            local subtitleFont = fittingFont(subtitle, textMaxWidth, UIFont.Small, UIFont.Small)
            self:drawText(subtitle, textX, math.floor(self.height * 0.49), color.r, color.g, color.b, alpha, subtitleFont)
        end

        local riskText = getText("UI_ZRZ_BannerRisk_" .. self.danger)
        local riskMaxWidth = math.floor(self.width * (228 / 1024))
        local riskFont = fittingFont(riskText, riskMaxWidth, UIFont.Small, UIFont.Small)
        local riskLineHeight = getTextManager():getFontHeight(UIFont.Small)
        local riskTooWide = getTextManager():MeasureStringX(UIFont.Small, riskText) > riskMaxWidth
        if (self.danger == "commercial" or riskTooWide) and string.find(riskText, "%s") then
            local firstLine, secondLine = string.match(riskText, "^(%S+)%s+(.+)$")
            firstLine, secondLine = firstLine or riskText, secondLine or ""
            local firstWidth = getTextManager():MeasureStringX(UIFont.Small, firstLine)
            local secondWidth = getTextManager():MeasureStringX(UIFont.Small, secondLine)
            local firstY = badgeCenterY - riskLineHeight - 1
            local secondY = badgeCenterY + 1
            self:drawText(firstLine, badgeCenterX - math.floor(firstWidth / 2), firstY, color.r, color.g, color.b, alpha, UIFont.Small)
            self:drawText(secondLine, badgeCenterX - math.floor(secondWidth / 2), secondY, color.r, color.g, color.b, alpha, UIFont.Small)
        else
            local riskWidth = getTextManager():MeasureStringX(riskFont, riskText)
            local riskY = badgeCenterY - math.floor(getTextManager():getFontHeight(riskFont) / 2)
            self:drawText(riskText, badgeCenterX - math.floor(riskWidth / 2), riskY, color.r, color.g, color.b, alpha, riskFont)
        end

        if age >= self.life then self:removeFromUIManager(); if banner == self then banner = nil end end
    end
    element:addToUIManager()
    banner = element
end

local function applyDesiredSafety()
    if desiredSafety == nil then return end
    local player = getPlayer()
    if not player then return end
    local safety = player:getSafety()
    if not safety then return end
    pcall(function()
        local enabled = safety:isEnabled()
        if enabled == desiredSafety then
            autoSafetyChanged = desiredSafety == false
        elseif safety:isToggleAllowed() then
            safety:toggleSafety()
            autoSafetyChanged = desiredSafety == false
        end
    end)
end

local function updateSafety(pvpState)
    local vars = SandboxVars and SandboxVars.ZonesRefugioZ
    if not vars or vars.Enabled == false or (vars.DefaultWorldPvP ~= false and vars.AutoToggleSafety ~= true) then
        desiredSafety = nil
        return
    end
    if pvpState == "active" then
        desiredSafety = false
    elseif pvpState == "optional" then
        desiredSafety = nil
    elseif vars.DefaultWorldPvP == false or autoSafetyChanged then
        desiredSafety = true
    else
        desiredSafety = nil
    end
    applyDesiredSafety()
end

local function safetyEnforcementTick()
    safetyTickCounter = safetyTickCounter + 1
    if safetyTickCounter < 15 then return end
    safetyTickCounter = 0
    applyDesiredSafety()
end

local overlayInstalled = false
local MAP_CULL_MARGIN = 32
local MAP_MIN_DRAW_SIZE = 2
local MAP_MIN_LABEL_WIDTH = 72
local MAP_MIN_LABEL_HEIGHT = 18

local function overlayEnabled()
    local vars = SandboxVars and SandboxVars.ZonesRefugioZ
    return snapshot.enabled and (not vars or vars.ShowMapOverlay ~= false)
end

local function rebuildMapOverlayEntries()
    local entries = {}
    for _, zone in pairs(snapshot.zones or {}) do
        local presentation = zone.rules and zone.rules.presentation or {}
        if zone.enabled ~= false and presentation.showOnMap ~= false and presentation.visibility ~= "hidden" then
            entries[#entries + 1] = {
                zone = zone,
                presentation = presentation,
                color = ZRZ.presentationColor(zone),
                label = tostring(presentation.title ~= "" and presentation.title or zone.name or ""),
            }
        end
    end
    mapOverlayEntries = entries
end

local function visibleWorldBounds(api, width, height)
    local x1, y1 = api:uiToWorldX(0, 0), api:uiToWorldY(0, 0)
    local x2, y2 = api:uiToWorldX(width, 0), api:uiToWorldY(width, 0)
    local x3, y3 = api:uiToWorldX(width, height), api:uiToWorldY(width, height)
    local x4, y4 = api:uiToWorldX(0, height), api:uiToWorldY(0, height)
    return math.min(x1, x2, x3, x4), math.min(y1, y2, y3, y4),
        math.max(x1, x2, x3, x4), math.max(y1, y2, y3, y4)
end

local function areaIntersectsWorldBounds(area, minX, minY, maxX, maxY)
    return area.x2 + 1 >= minX and area.x1 <= maxX
        and area.y2 + 1 >= minY and area.y1 <= maxY
end

-- Liang-Barsky clipping keeps off-screen portions from generating hundreds of
-- dashed line quads even when a large zone crosses the viewport.
local function clipBoundary(p, q, u1, u2)
    if math.abs(p) < 0.00001 then return q >= 0, u1, u2 end
    local t = q / p
    if p < 0 then
        if t > u2 then return false, u1, u2 end
        if t > u1 then u1 = t end
    else
        if t < u1 then return false, u1, u2 end
        if t < u2 then u2 = t end
    end
    return true, u1, u2
end

local function clipSegment(ax, ay, bx, by, minX, minY, maxX, maxY)
    local dx, dy = bx - ax, by - ay
    local u1, u2 = 0, 1
    local ok
    ok, u1, u2 = clipBoundary(-dx, ax - minX, u1, u2); if not ok then return nil end
    ok, u1, u2 = clipBoundary(dx, maxX - ax, u1, u2); if not ok then return nil end
    ok, u1, u2 = clipBoundary(-dy, ay - minY, u1, u2); if not ok then return nil end
    ok, u1, u2 = clipBoundary(dy, maxY - ay, u1, u2); if not ok then return nil end
    return ax + u1 * dx, ay + u1 * dy, ax + u2 * dx, ay + u2 * dy
end

-- A line is drawn as a thin quad through drawTextureAllPoint (the same path
-- as rectangles and textures). javaObject:DrawLine goes through a separate
-- line pass that ends up over everything drawn later, the hover card included.
local function drawLineQuad(map, white, ax, ay, bx, by, width, color, alpha)
    local dx, dy = bx - ax, by - ay
    local length = math.sqrt((dx * dx) + (dy * dy))
    if length <= 0.01 or not white or not map.drawTextureAllPoint then return end
    local half = width / 2
    local nx, ny = -dy / length * half, dx / length * half
    map:drawTextureAllPoint(white, ax + nx, ay + ny, bx + nx, by + ny, bx - nx, by - ny, ax - nx, ay - ny,
        color.r, color.g, color.b, alpha)
end

local function drawSolidSegment(map, white, ax, ay, bx, by, width, color, alpha, viewport)
    ax, ay, bx, by = clipSegment(ax, ay, bx, by, viewport.minX, viewport.minY, viewport.maxX, viewport.maxY)
    if not ax then return end
    drawLineQuad(map, white, ax, ay, bx, by, width, color, alpha)
end

local function drawDashedSegment(map, white, ax, ay, bx, by, width, color, alpha, viewport)
    ax, ay, bx, by = clipSegment(ax, ay, bx, by, viewport.minX, viewport.minY, viewport.maxX, viewport.maxY)
    if not ax then return end
    local dx = bx - ax
    local dy = by - ay
    local length = math.sqrt((dx * dx) + (dy * dy))
    if length <= 0.01 then return end
    local dash = 16
    local gap = 10
    local step = dash + gap
    local ux = dx / length
    local uy = dy / length
    local cursor = 0
    while cursor < length do
        local startX = ax + (ux * cursor)
        local startY = ay + (uy * cursor)
        local endCursor = math.min(cursor + dash, length)
        local endX = ax + (ux * endCursor)
        local endY = ay + (uy * endCursor)
        drawLineQuad(map, white, startX, startY, endX, endY, width, color, alpha)
        cursor = cursor + step
    end
end

local function drawZoneOutline(map, white, ax, ay, bx, by, cx, cy, dx, dy, width, color, alpha, style, viewport)
    local drawSegment = style == "solid" and drawSolidSegment or drawDashedSegment
    drawSegment(map, white, ax, ay, bx, by, width, color, alpha, viewport)
    drawSegment(map, white, bx, by, cx, cy, width, color, alpha, viewport)
    drawSegment(map, white, cx, cy, dx, dy, width, color, alpha, viewport)
    drawSegment(map, white, dx, dy, ax, ay, width, color, alpha, viewport)
end

local function mapLabelMetrics(entry, maxWidth)
    local manager = getTextManager()
    if entry.mediumTextWidth == nil then
        entry.mediumTextWidth = manager:MeasureStringX(UIFont.Medium, entry.label)
        entry.mediumTextHeight = manager:getFontHeight(UIFont.Medium)
        entry.smallTextWidth = manager:MeasureStringX(UIFont.Small, entry.label)
        entry.smallTextHeight = manager:getFontHeight(UIFont.Small)
    end
    if entry.mediumTextWidth <= maxWidth then
        return UIFont.Medium, entry.mediumTextWidth, entry.mediumTextHeight
    end
    return UIFont.Small, entry.smallTextWidth, entry.smallTextHeight
end

local function drawMapLabel(map, entry, x, y, maxWidth, color, alpha)
    local font, textWidth, textHeight = mapLabelMetrics(entry, maxWidth)
    local shadow = 0.72 * alpha
    -- Keep the label attached to the zone's world-space centre.  Using the
    -- projected bounding-box corner made labels appear to drift away at high zoom.
    x = x - (textWidth / 2)
    y = y - (textHeight / 2)
    map:drawText(entry.label, x + 1, y + 1, 0, 0, 0, shadow, font)
    map:drawText(entry.label, x, y, color.r, color.g, color.b, alpha, font)
end

local function renderOverlay(map)
    if not overlayEnabled() or not map.mapAPI then return end
    local api = map.mapAPI
    local mapWidth, mapHeight = map:getWidth(), map:getHeight()
    local worldMinX, worldMinY, worldMaxX, worldMaxY = visibleWorldBounds(api, mapWidth, mapHeight)
    local viewport = {
        minX = -MAP_CULL_MARGIN,
        minY = -MAP_CULL_MARGIN,
        maxX = mapWidth + MAP_CULL_MARGIN,
        maxY = mapHeight + MAP_CULL_MARGIN,
    }
    local white = Texture:getWhite()
    map:setStencilRect(0, 0, mapWidth, mapHeight)
    for _, entry in ipairs(mapOverlayEntries) do
        local zone = entry.zone
        local presentation = entry.presentation
        local color = entry.color
        for _, area in ipairs(zone.areas or {}) do
            if areaIntersectsWorldBounds(area, worldMinX, worldMinY, worldMaxX, worldMaxY) then
                local ax, ay = api:worldToUIX(area.x1, area.y1), api:worldToUIY(area.x1, area.y1)
                local bx, by = api:worldToUIX(area.x2 + 1, area.y1), api:worldToUIY(area.x2 + 1, area.y1)
                local cx, cy = api:worldToUIX(area.x2 + 1, area.y2 + 1), api:worldToUIY(area.x2 + 1, area.y2 + 1)
                local dx, dy = api:worldToUIX(area.x1, area.y2 + 1), api:worldToUIY(area.x1, area.y2 + 1)
                local minX = math.min(ax, bx, cx, dx)
                local minY = math.min(ay, by, cy, dy)
                local maxX = math.max(ax, bx, cx, dx)
                local maxY = math.max(ay, by, cy, dy)
                local projectedWidth, projectedHeight = maxX - minX, maxY - minY
                if projectedWidth >= MAP_MIN_DRAW_SIZE or projectedHeight >= MAP_MIN_DRAW_SIZE then
                    if presentation.showMapFill == true and map.drawTextureAllPoint and white then
                        map:drawTextureAllPoint(white, ax, ay, bx, by, cx, cy, dx, dy, color.r, color.g, color.b, color.a)
                    end
                    local borderStyle = presentation.mapBorderStyle
                    if projectedWidth < 28 or projectedHeight < 28 then borderStyle = "solid" end
                    drawZoneOutline(map, white, ax, ay, bx, by, cx, cy, dx, dy, 2, color, 0.9, borderStyle, viewport)
                end
                if presentation.showNameOnMap ~= false
                    and projectedWidth >= MAP_MIN_LABEL_WIDTH
                    and projectedHeight >= MAP_MIN_LABEL_HEIGHT then
                    local centerX = api:worldToUIX((area.x1 + area.x2 + 1) / 2, (area.y1 + area.y2 + 1) / 2)
                    local centerY = api:worldToUIY((area.x1 + area.x2 + 1) / 2, (area.y1 + area.y2 + 1) / 2)
                    if centerX >= viewport.minX and centerX <= viewport.maxX
                        and centerY >= viewport.minY and centerY <= viewport.maxY then
                        drawMapLabel(map, entry, centerX, centerY, math.max(100, projectedWidth - 16), color, 0.96)
                    end
                end
            end
        end
    end
    map:clearStencilRect()
end

local function installOverlay()
    if overlayInstalled or not ISWorldMap then return end
    overlayInstalled = true
    local originalRender = ISWorldMap.render
    function ISWorldMap:render()
        originalRender(self)
        local ok, err = pcall(renderOverlay, self)
        if not ok then
            pcall(function() self:clearStencilRect() end)
            ZRZ.debug("Map overlay error: " .. tostring(err))
        end
    end
end

-- Zones drawn on the map this frame, for the hover card (ZRZ_MapTooltip.lua).
-- nil when the zone overlay is off.
ZRZ.Client.getMapOverlayEntries = function()
    if not overlayEnabled() then return nil end
    return mapOverlayEntries
end

local function onServerCommand(module, command, args)
    if module ~= MODULE then return end
    args = args or {}
    if command == "snapshot" then
        snapshot = {
            schemaVersion = args.schemaVersion,
            stateRevision = args.stateRevision or 0,
            enabled = args.enabled ~= false,
            zones = type(args.zones) == "table" and args.zones or {},
            templates = type(args.templates) == "table" and args.templates or {},
            lootPresets = type(args.lootPresets) == "table" and args.lootPresets or {},
        }
        rebuildMapOverlayEntries()
        synchronized = true
    elseif command == "zoneUpsert" then
        if not synchronized then requestSnapshot(); return end
        local incomingRevision = tonumber(args.stateRevision)
        local currentRevision = tonumber(snapshot.stateRevision) or 0
        if not incomingRevision or incomingRevision <= currentRevision then return end
        if incomingRevision ~= currentRevision + 1 then requestSnapshot(); return end
        if not (args.zone and args.zone.id) then requestSnapshot(); return end
        snapshot.stateRevision = incomingRevision
        snapshot.enabled = args.enabled ~= false
        snapshot.zones = snapshot.zones or {}
        snapshot.zones[args.zone.id] = args.zone
        rebuildMapOverlayEntries()
    elseif command == "zoneDelete" then
        if not synchronized then requestSnapshot(); return end
        local incomingRevision = tonumber(args.stateRevision)
        local currentRevision = tonumber(snapshot.stateRevision) or 0
        if not incomingRevision or incomingRevision <= currentRevision then return end
        if incomingRevision ~= currentRevision + 1 then requestSnapshot(); return end
        if not args.zoneId then requestSnapshot(); return end
        snapshot.stateRevision = incomingRevision
        snapshot.enabled = args.enabled ~= false
        snapshot.zones = snapshot.zones or {}
        snapshot.zones[args.zoneId] = nil
        rebuildMapOverlayEntries()
    elseif command == "metadataRevision" then
        if not synchronized then requestSnapshot(); return end
        local incomingRevision = tonumber(args.stateRevision)
        local currentRevision = tonumber(snapshot.stateRevision) or 0
        if not incomingRevision or incomingRevision <= currentRevision then return end
        if incomingRevision ~= currentRevision + 1 then requestSnapshot(); return end
        snapshot.stateRevision = incomingRevision
        snapshot.enabled = args.enabled ~= false
    elseif command == "adminMetadata" then
        if not synchronized then requestSnapshot(); return end
        local incomingRevision = tonumber(args.stateRevision)
        local currentRevision = tonumber(snapshot.stateRevision) or 0
        if not incomingRevision or incomingRevision < currentRevision then return end
        if incomingRevision > currentRevision + 1 then requestSnapshot(); return end
        snapshot.stateRevision = incomingRevision
        snapshot.enabled = args.enabled ~= false
        snapshot.templates = type(args.templates) == "table" and args.templates or {}
        snapshot.lootPresets = type(args.lootPresets) == "table" and args.lootPresets or {}
    elseif command == "systemState" then
        snapshot.enabled = args.enabled == true
        if not snapshot.enabled then currentZone = nil end
    elseif command == "zombieProfiles" then
        local requested = type(args.profiles) == "table" and args.profiles or {}
        local byId = {}
        for _, profile in ipairs(requested) do
            if profile.id ~= nil then byId[tostring(profile.id)] = profile end
        end
        local player = getPlayer()
        local cell = player and player:getCell()
        local zombies = cell and cell:getZombieList()
        local applied = 0
        if zombies then
            for i = 0, zombies:size() - 1 do
                local zed = zombies:get(i)
                if zed then
                    local id
                    pcall(function()
                        if zed.getOnlineID then
                            local onlineId = zed:getOnlineID()
                            if onlineId ~= nil and tonumber(onlineId) and tonumber(onlineId) >= 0 then id = onlineId end
                        end
                        if id == nil and zed.getID then id = zed:getID() end
                    end)
                    local profile = id ~= nil and byId[tostring(id)] or nil
                    if profile and applyZombieSpeedProfile(zed, id, profile.speed) then applied = applied + 1 end
                end
            end
        end
        if applied > 0 then ZRZ.debug("Zombie speed profiles applied: " .. tostring(applied)) end
    elseif command == "moveZombies" then
        local requested = type(args.moves) == "table" and args.moves or {}
        local byId = {}
        for _, move in ipairs(requested) do
            if move.id ~= nil then byId[tostring(move.id)] = move end
        end
        local player = getPlayer()
        local cell = player and player:getCell()
        local zombies = cell and cell:getZombieList()
        local applied = 0
        if zombies then
            for i = 0, zombies:size() - 1 do
                local zed = zombies:get(i)
                if zed then
                    local id
                    pcall(function()
                        if zed.getOnlineID then
                            local onlineId = zed:getOnlineID()
                            if onlineId ~= nil and tonumber(onlineId) and tonumber(onlineId) >= 0 then id = onlineId end
                        end
                        if id == nil and zed.getID then id = zed:getID() end
                    end)
                    local move = id ~= nil and byId[tostring(id)] or nil
                    if move then
                        local x = math.floor(tonumber(move.x) or zed:getX())
                        local y = math.floor(tonumber(move.y) or zed:getY())
                        local z = math.floor(tonumber(move.z) or zed:getZ())
                        local ok = pcall(function() zed:teleportTo(x, y, z) end)
                        if not ok then
                            ok = pcall(function()
                                zed:setX(x)
                                zed:setY(y)
                                zed:setZ(z)
                                zed:ensureOnTile()
                            end)
                        end
                        if ok then applied = applied + 1 end
                    end
                end
            end
        end
        if applied > 0 then ZRZ.debug("Zombie moves applied: " .. tostring(applied)) end
    elseif command == "enteredZone" then
        currentZone = args
        updateSafety(args.pvpState or (args.pvp == true and "active" or "disabled"))
        local vars = SandboxVars and SandboxVars.ZonesRefugioZ
        if args.showBanner and (not vars or vars.ShowEnterBanner ~= false) then showBanner(args) end
    elseif command == "leftZone" then
        local old = currentZone
        currentZone = nil
        updateSafety(false)
        local vars = SandboxVars and SandboxVars.ZonesRefugioZ
        if old and old.showExit and vars and vars.ShowExitMessage == true then
            halo(getText("UI_ZRZ_LeftZone", old.name or ""), 150, 220, 170)
        end
    elseif command == "rejected" then
        halo(getText("UI_ZRZ_Rejected", tostring(args.message or args.code)), 255, 90, 90)
    elseif command == "accessCorrection" then
        applyAccessCorrection(args)
    elseif command == "accessDenied" then
        halo((args.message and args.message ~= "" and args.message) or getText("UI_ZRZ_AccessDenied", args.name or ""), 255, 100, 80)
    elseif command == "info" then
        halo(tostring(args.message or "OK"), 120, 255, 140)
    elseif command == "notReady" then
        synchronized = false
    elseif command == "editableDataReloadResult" then
        if args.ok == true then
            halo(getText(
                "UI_ZRZ_ReloadSuccess",
                tostring(args.zones or 0),
                tostring(args.templates or 0),
                tostring(args.presets or 0)
            ), 120, 255, 140)
        else
            halo(getText("UI_ZRZ_ReloadFailed", tostring(args.message or "reload_failed")), 255, 90, 90)
        end
    elseif command == "diagnostics" then
        ZRZ.debug("Diagnostics received for " .. tostring(args.x) .. "," .. tostring(args.y) .. "," .. tostring(args.z))
    end
end

local function retryTick()
    if synchronized or retryCount >= RETRY_LIMIT then
        Events.OnTick.Remove(retryTick)
        if not synchronized then halo(getText("UI_ZRZ_SyncFailed"), 255, 90, 90) end
        return
    end
    local now = getTimestampMs()
    if now < retryAt then return end
    retryAt = now + RETRY_MS
    retryCount = retryCount + 1
    requestSnapshot()
end

local function onGameStart()
    synchronized = false
    retryCount = 0
    retryAt = getTimestampMs()
    requestSnapshot()
    updateSafety("disabled")
    Events.OnTick.Add(retryTick)
    installOverlay()
    ZRZ.log("INFO", "Client module v" .. ZRZ.VERSION .. " loaded")
end

Events.OnGameStart.Add(onGameStart)
Events.OnServerCommand.Add(onServerCommand)
Events.OnTick.Add(safetyEnforcementTick)

require "ZRZ_RulesEditor"
require "ZRZ_ZoneEditor"
require "ZRZ_AdminPanel"
require "ZRZ_OutpostClient"
