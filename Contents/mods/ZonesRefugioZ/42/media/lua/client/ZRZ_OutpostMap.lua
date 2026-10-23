if isServer() and not isClient() then return end

require "ISUI/Maps/ISWorldMap"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostMapLoaded then return end
ZRZ._outpostMapLoaded = true

local ICON_TEXTURE_PATHS = {
    fuel = "media/ui/ZonesRefugioZ/Outposts/fuel_%s.png",
    food = "media/ui/ZonesRefugioZ/Outposts/food_%s.png",
    medical = "media/ui/ZonesRefugioZ/Outposts/medical_%s.png",
    ammo = "media/ui/ZonesRefugioZ/Outposts/ammo_%s.png",
    workshop = "media/ui/ZonesRefugioZ/Outposts/workshop_%s.png",
    agriculture = "media/ui/ZonesRefugioZ/Outposts/agriculture_%s.png",
    materials = "media/ui/ZonesRefugioZ/Outposts/materials_%s.png",
    tools = "media/ui/ZonesRefugioZ/Outposts/tools_%s.png",
    fishing = "media/ui/ZonesRefugioZ/Outposts/fishing_%s.png",
}
local BASE_TEXTURE_PATHS = {
    owned_danger = "media/ui/ZonesRefugioZ/Outposts/base_owned_danger.png",
}

local ICON_COLORS = {
    free = { r = 0.98, g = 0.98, b = 0.98 },
    active = { r = 0.22, g = 0.86, b = 0.36 },
    danger = { r = 0.93, g = 0.22, b = 0.18 },
    owned_danger = { r = 0.93, g = 0.22, b = 0.18 },
}
local MAP_ICON_SCREEN_SIZE = 40

local overlayInstalled = false
local textureCache = {}
local hasZombieThreat
local mapEntries = {}
local mapEntriesRevision = -1
local MAP_ICON_CULL_MARGIN = MAP_ICON_SCREEN_SIZE

local function getSnapshot()
    return ZRZ.Outposts and ZRZ.Outposts.Client and ZRZ.Outposts.Client.getMapSnapshot and ZRZ.Outposts.Client.getMapSnapshot() or nil
end

local function trimLabel(text, maxLen)
    text = tostring(text or "")
    if #text <= maxLen then return text end
    return string.sub(text, 1, math.max(1, maxLen - 1)) .. "."
end

local function rebuildMapEntries(snapshot)
    local entries = {}
    for id, definition in pairs(snapshot.definitions or {}) do
        if definition and definition.enabled ~= false and definition.center then
            entries[#entries + 1] = {
                id = id,
                definition = definition,
                label = trimLabel(definition.name ~= "" and definition.name or tostring(id), 26),
            }
        end
    end
    mapEntries = entries
    mapEntriesRevision = tonumber(snapshot.mapRevision) or 0
end

local function visibleWorldBounds(api, width, height)
    local x1, y1 = api:uiToWorldX(0, 0), api:uiToWorldY(0, 0)
    local x2, y2 = api:uiToWorldX(width, 0), api:uiToWorldY(width, 0)
    local x3, y3 = api:uiToWorldX(width, height), api:uiToWorldY(width, height)
    local x4, y4 = api:uiToWorldX(0, height), api:uiToWorldY(0, height)
    return math.min(x1, x2, x3, x4), math.min(y1, y2, y3, y4),
        math.max(x1, x2, x3, x4), math.max(y1, y2, y3, y4)
end

local function getVisualState(runtime)
    local owned = runtime and runtime.status == "owned" and runtime.ownerFactionId
    if hasZombieThreat(runtime) then
        if owned then
            return "owned_danger", ICON_COLORS.owned_danger
        end
        return "danger", ICON_COLORS.danger
    end
    if not owned then
        return "free", ICON_COLORS.free
    end
    return "active", ICON_COLORS.active
end

local function getTypeTexture(typeId, visualState)
    if visualState == "owned_danger" then
        local basePath = BASE_TEXTURE_PATHS[visualState]
        if basePath then
            if textureCache[basePath] ~= nil then
                return textureCache[basePath] or nil
            end
            local ok, baseTexture = pcall(getTexture, basePath)
            textureCache[basePath] = ok and baseTexture or false
            if textureCache[basePath] then
                return textureCache[basePath]
            end
        end
    end
    local pattern = ICON_TEXTURE_PATHS[tostring(typeId or "")] or ICON_TEXTURE_PATHS.food
    local stateId = tostring(visualState or "free")
    local path = string.format(pattern, stateId)
    if textureCache[path] ~= nil then
        return textureCache[path]
    end
    local ok, texture = pcall(getTexture, path)
    textureCache[path] = ok and texture or false
    return textureCache[path] or nil
end

hasZombieThreat = function(runtime)
    if not runtime then return false end
    if runtime.hasZombiesNearby == true then
        return true
    end
    return (tonumber(runtime.lastZombieCount) or 0) > 0
end

local function iconMetrics(map, api, center)
    local uiX = api:worldToUIX(center.x, center.y)
    local uiY = api:worldToUIY(center.x, center.y)
    local probeX = api:worldToUIX(center.x + 20, center.y)
    local scale = math.abs((probeX or uiX) - uiX)
    local showIcon = scale >= 4
    local iconSize = scale >= 12 and MAP_ICON_SCREEN_SIZE or 28
    local showLabel = scale >= 16
    local labelWidth = math.max(120, math.min(220, math.floor(scale * 5)))
    return uiX, uiY, iconSize, showIcon, showLabel, labelWidth
end

local function drawIcon(map, x, y, size, color, typeId, visualState)
    local left = math.floor(x - (size / 2))
    local top = math.floor(y - (size / 2))
    local texture = getTypeTexture(typeId, visualState)
    if texture and map.drawTextureScaled then
        map:drawTextureScaled(texture, left, top, size, size, 0.98, 1, 1, 1)
    else
        map:drawRect(left, top, size, size, 0.88, color.r, color.g, color.b)
    end
end

local function drawLabel(map, x, y, width, color, text)
    local font = width >= 170 and UIFont.Medium or UIFont.Small
    map:drawText(text, x + 1, y + 1, 0, 0, 0, 0.72, font)
    map:drawText(text, x, y, color.r, color.g, color.b, 0.98, font)
end

local function renderOutpostIcons(map)
    local snapshot = getSnapshot()
    if not snapshot or snapshot.enabled == false or not map.mapAPI then return end

    local revision = tonumber(snapshot.mapRevision) or 0
    if mapEntriesRevision ~= revision then rebuildMapEntries(snapshot) end
    local runtimes = snapshot.outposts or {}
    local mapWidth, mapHeight = map:getWidth(), map:getHeight()
    local worldMinX, worldMinY, worldMaxX, worldMaxY = visibleWorldBounds(map.mapAPI, mapWidth, mapHeight)
    map:setStencilRect(0, 0, mapWidth, mapHeight)
    for _, entry in ipairs(mapEntries) do
        local id, definition = entry.id, entry.definition
        local center = definition.center
        if center.x >= worldMinX and center.x <= worldMaxX
            and center.y >= worldMinY and center.y <= worldMaxY then
            local runtime = runtimes[id] or {}
            local visualState, color = getVisualState(runtime)
            local uiX, uiY, iconSize, showIcon, showLabel, labelWidth = iconMetrics(map, map.mapAPI, center)
            if showIcon
                and uiX >= -MAP_ICON_CULL_MARGIN and uiX <= mapWidth + MAP_ICON_CULL_MARGIN
                and uiY >= -MAP_ICON_CULL_MARGIN and uiY <= mapHeight + MAP_ICON_CULL_MARGIN then
                drawIcon(map, uiX, uiY, iconSize, color, definition.type, visualState)
                if showLabel then
                    drawLabel(map, math.floor(uiX + iconSize * 0.65), math.floor(uiY - iconSize * 0.65), labelWidth, color, entry.label)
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
        if ZRZ.Outposts and ZRZ.Outposts.Client and ZRZ.Outposts.Client.markMapRendered then
            ZRZ.Outposts.Client.markMapRendered()
        end
        local ok, err = pcall(renderOutpostIcons, self)
        if not ok then
            pcall(function() self:clearStencilRect() end)
            ZRZ.debug("Outpost map overlay error: " .. tostring(err))
        end
    end
end

installOverlay()

