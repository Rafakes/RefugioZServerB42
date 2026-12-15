-- Zones Refugio Z - outposts on the world map.
--
-- Each outpost is an icon built in layers (art from gen_outpost_icons.py), so
-- any type combines with any state:
--
--   plate   round frame, colour AND shape say who holds the outpost
--             free     grey, dashed      nobody: can be claimed
--             owned    blue, solid       another faction
--             mine     green, double     your faction (+ flag badge)
--             contest  yellow, segments  low integrity, open to bids (+ swords badge)
--   glyph   what the outpost is (fuel, food, medical, ...)
--   badge   red "!" on top of any of the above = zombies nearby
--
-- Resting the mouse on an icon opens the same card the zones use
-- (ZRZ_MapTooltip.lua) with the outpost's name, type and state.

if isServer() and not isClient() then return end

require "ISUI/Maps/ISWorldMap"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostMapLoaded then return end
ZRZ._outpostMapLoaded = true

ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.Map = ZRZ.Outposts.Map or {}
local Map = ZRZ.Outposts.Map
-- Other map layers (player commerce pins) plug in here so they draw before
-- the hover card instead of wrapping ISWorldMap.render on top of it:
--   Map.overlays  fn(map)        drawn after the outpost icons
--   Map.pickers   fn(mx, my)     -> card model | nil, tried before outposts
Map.overlays = Map.overlays or {}
Map.pickers = Map.pickers or {}

local TEXTURE_DIR = "media/ui/ZonesRefugioZ/Outposts/"
local KNOWN_TYPES = {
    fuel = true, food = true, medical = true, ammo = true, workshop = true,
    agriculture = true, materials = true, tools = true, fishing = true,
}
local FALLBACK_TYPE = "materials"

-- Same colours the plates were painted with (gen_outpost_icons.py); used for
-- the label beside the icon, the card's side bar and the no-texture fallback.
local STATE_COLORS = {
    free = { r = 0.72, g = 0.72, b = 0.74, a = 1 }, -- rzui-lint: ok (cor da arte do icone)
    owned = { r = 0.36, g = 0.62, b = 0.95, a = 1 }, -- rzui-lint: ok (cor da arte do icone)
    mine = { r = 0.36, g = 0.78, b = 0.42, a = 1 }, -- rzui-lint: ok (cor da arte do icone)
    contest = { r = 0.95, g = 0.78, b = 0.25, a = 1 }, -- rzui-lint: ok (cor da arte do icone)
}
local GLYPH_TINT = {
    free = { r = 0.72, g = 0.72, b = 0.74 }, -- rzui-lint: ok (cor da arte do icone)
}
local GLYPH_WHITE = { r = 1, g = 1, b = 1 }

local MAP_ICON_SCREEN_SIZE = 40
local MAP_ICON_SMALL_SIZE = 28
local MAP_ICON_CULL_MARGIN = MAP_ICON_SCREEN_SIZE
local GLYPH_SCALE = 0.58
local BADGE_SCALE = 0.42

local overlayInstalled = false
local textureCache = {}
local mapEntries = {}
local mapEntriesRevision = -1
local hits = {}

local function getSnapshot()
    return ZRZ.Outposts.Client and ZRZ.Outposts.Client.getMapSnapshot and ZRZ.Outposts.Client.getMapSnapshot() or nil
end

local function myFactionId()
    local client = ZRZ.Outposts.Client
    local snapshot = client and client.getSnapshot and client.getSnapshot() or nil
    return snapshot and snapshot.playerFactionId or nil
end

local function texture(name)
    local path = TEXTURE_DIR .. name .. ".png"
    if textureCache[path] == nil then
        local ok, tex = pcall(getTexture, path)
        textureCache[path] = ok and tex or false
    end
    return textureCache[path] or nil
end

local function trimLabel(text, maxLen)
    text = tostring(text or "")
    if #text <= maxLen then return text end
    return string.sub(text, 1, math.max(1, maxLen - 1)) .. "."
end

local function outpostName(id, definition)
    local name = definition and definition.name
    if type(name) == "string" and name ~= "" then return name end
    return tostring(id)
end

-- ---------------------------------------------------------------- pure state

local function hasZombieThreat(runtime)
    if not runtime then return false end
    if runtime.hasZombiesNearby == true then return true end
    return (tonumber(runtime.lastZombieCount) or 0) > 0
end

--- PURE: runtime (as the server publishes it on the map) -> visual state.
--- Returns { state = free|owned|mine|contest, mine, contest, danger }.
function Map.visualState(runtime, factionId)
    runtime = runtime or {}
    local owned = runtime.status == "owned" and runtime.ownerFactionId ~= nil
    local mine = owned and factionId ~= nil and tostring(runtime.ownerFactionId) == tostring(factionId)
    local contest = owned and runtime.contestOpen == true
    local state = "free"
    if contest then state = "contest" elseif mine then state = "mine" elseif owned then state = "owned" end
    return { state = state, owned = owned, mine = mine == true, contest = contest == true, danger = hasZombieThreat(runtime) }
end

local function tr(key, fallback, ...)
    local tip = ZRZ.MapTooltip
    if tip and tip.text then return tip.text(key, fallback, ...) end
    return fallback
end

local TYPE_FALLBACK = {
    fuel = { "Posto de combustivel", "combustivel" },
    food = { "Posto de comida", "comida" },
    medical = { "Posto medico", "itens medicos" },
    ammo = { "Posto de municao", "municao" },
    workshop = { "Oficina mecanica", "pecas de veiculo" },
    agriculture = { "Posto agricola", "sementes e itens de cultivo" },
    materials = { "Posto de materiais", "materiais de construcao" },
    tools = { "Posto de ferramentas", "ferramentas" },
    fishing = { "Posto de pesca", "itens de pesca" },
}

--- PURE: the card for one outpost (same model shape as ZRZ.MapTooltip.describe).
--- Colours follow the tooltip rule: green = you may, red = you may not,
--- yellow = condition or danger, grey = plain information.
function Map.describe(id, definition, runtime, factionId)
    runtime = runtime or {}
    local visual = Map.visualState(runtime, factionId)
    local typeId = KNOWN_TYPES[tostring(definition and definition.type)] and tostring(definition.type) or nil
    local names = typeId and TYPE_FALLBACK[typeId] or nil
    local lines = {}
    local function add(icon, tone, text) lines[#lines + 1] = { icon = icon, tone = tone, text = text } end

    if visual.mine then
        add("home", "good", tr("UI_ZRZ_MapTip_OutpostMine", "Posto da sua faccao"))
    elseif visual.owned then
        local owner = runtime.ownerFactionName
        if type(owner) == "string" and owner ~= "" then
            add("lock", "bad", tr("UI_ZRZ_MapTip_OutpostOwnedBy", "Ocupado por %1", owner))
        else
            add("lock", "bad", tr("UI_ZRZ_MapTip_OutpostOwned", "Ocupado por outra faccao"))
        end
    else
        add("check", "good", tr("UI_ZRZ_MapTip_OutpostFree", "Livre: pode ser reivindicado"))
    end
    if visual.contest then
        if visual.mine then
            add("warning", "warn", tr("UI_ZRZ_MapTip_OutpostContestMine",
                "Em disputa: integridade baixa, faca a manutencao"))
        else
            add("warning", "warn", tr("UI_ZRZ_MapTip_OutpostContest",
                "Em disputa: integridade baixa, aceita lances"))
        end
    end
    if visual.danger then
        add("warning", "warn", tr("UI_ZRZ_MapTip_OutpostZombies", "Zumbis por perto"))
    end
    if typeId then
        add("info", "label", tr("UI_ZRZ_MapTip_OutpostMakes", "Produz: %1",
            tr("UI_ZRZ_MapTip_OutpostGoods_" .. typeId, names[2])))
    end

    return {
        key = "outpost:" .. tostring(id),
        outpostId = id,
        title = outpostName(id, definition),
        subtitle = typeId and tr("UI_ZRZ_MapTip_OutpostType_" .. typeId, names[1])
            or tr("UI_ZRZ_MapTip_OutpostType_generic", "Posto"),
        color = STATE_COLORS[visual.state],
        state = visual.state,
        lines = lines,
        signature = table.concat({
            tostring(definition and definition.revision or 0), tostring(definition and definition.name or ""),
            tostring(typeId), visual.state, tostring(visual.mine), tostring(visual.danger),
            tostring(runtime.ownerFactionName or ""),
        }, "|"),
    }
end

-- ------------------------------------------------------------------- drawing

local function rebuildMapEntries(snapshot)
    local entries = {}
    for id, definition in pairs(snapshot.definitions or {}) do
        if definition and definition.enabled ~= false and definition.center then
            entries[#entries + 1] = {
                id = id,
                definition = definition,
                label = trimLabel(outpostName(id, definition), 26),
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

local function iconMetrics(api, center)
    local uiX = api:worldToUIX(center.x, center.y)
    local uiY = api:worldToUIY(center.x, center.y)
    local probeX = api:worldToUIX(center.x + 20, center.y)
    local scale = math.abs((probeX or uiX) - uiX)
    local showIcon = scale >= 4
    local iconSize = scale >= 12 and MAP_ICON_SCREEN_SIZE or MAP_ICON_SMALL_SIZE
    local showLabel = scale >= 16
    local labelWidth = math.max(120, math.min(220, math.floor(scale * 5)))
    return uiX, uiY, iconSize, showIcon, showLabel, labelWidth
end

local function drawLayer(map, tex, cx, cy, size, tint)
    if not tex then return false end
    local left = math.floor(cx - size / 2)
    local top = math.floor(cy - size / 2)
    map:drawTextureScaled(tex, left, top, size, size, 1, tint.r, tint.g, tint.b)
    return true
end

local function drawIcon(map, x, y, size, typeId, visual)
    local color = STATE_COLORS[visual.state]
    local plate = texture("plate_" .. visual.state)
    if not drawLayer(map, plate, x, y, size, GLYPH_WHITE) then
        -- Art missing: a plain square in the state colour still marks the spot.
        map:drawRect(math.floor(x - size / 2), math.floor(y - size / 2), size, size, 0.88, color.r, color.g, color.b)
        return
    end
    local glyph = texture("glyph_" .. (KNOWN_TYPES[tostring(typeId)] and tostring(typeId) or FALLBACK_TYPE))
    drawLayer(map, glyph, x, y, math.floor(size * GLYPH_SCALE), GLYPH_TINT[visual.state] or GLYPH_WHITE)

    local badge = math.floor(size * BADGE_SCALE)
    local reach = (size - badge) / 2
    if visual.mine then drawLayer(map, texture("badge_mine"), x - reach, y - reach, badge, GLYPH_WHITE) end
    if visual.contest then drawLayer(map, texture("badge_contest"), x + reach, y + reach, badge, GLYPH_WHITE) end
    if visual.danger then drawLayer(map, texture("badge_danger"), x + reach, y - reach, badge, GLYPH_WHITE) end
end

local function drawLabel(map, x, y, width, color, text)
    local font = width >= 170 and UIFont.Medium or UIFont.Small -- rzui-lint: ok (rotulo sobre o mapa, como o das zonas)
    map:drawText(text, x + 1, y + 1, 0, 0, 0, 0.72, font)
    map:drawText(text, x, y, color.r, color.g, color.b, 0.98, font)
end

local function renderOutpostIcons(map)
    hits = {}
    local snapshot = getSnapshot()
    if not snapshot or snapshot.enabled == false or not map.mapAPI then return end

    local revision = tonumber(snapshot.mapRevision) or 0
    if mapEntriesRevision ~= revision then rebuildMapEntries(snapshot) end
    local runtimes = snapshot.outposts or {}
    local factionId = myFactionId()
    local mapWidth, mapHeight = map:getWidth(), map:getHeight()
    local worldMinX, worldMinY, worldMaxX, worldMaxY = visibleWorldBounds(map.mapAPI, mapWidth, mapHeight)
    map:setStencilRect(0, 0, mapWidth, mapHeight)
    for _, entry in ipairs(mapEntries) do
        local id, definition = entry.id, entry.definition
        local center = definition.center
        if center.x >= worldMinX and center.x <= worldMaxX
            and center.y >= worldMinY and center.y <= worldMaxY then
            local runtime = runtimes[id] or {}
            local visual = Map.visualState(runtime, factionId)
            local uiX, uiY, iconSize, showIcon, showLabel, labelWidth = iconMetrics(map.mapAPI, center)
            if showIcon
                and uiX >= -MAP_ICON_CULL_MARGIN and uiX <= mapWidth + MAP_ICON_CULL_MARGIN
                and uiY >= -MAP_ICON_CULL_MARGIN and uiY <= mapHeight + MAP_ICON_CULL_MARGIN then
                drawIcon(map, uiX, uiY, iconSize, definition.type, visual)
                hits[#hits + 1] = { x = uiX, y = uiY, radius = iconSize / 2, id = id,
                    definition = definition, runtime = runtime, factionId = factionId }
                if showLabel then
                    drawLabel(map, math.floor(uiX + iconSize * 0.65), math.floor(uiY - iconSize * 0.65), labelWidth,
                        STATE_COLORS[visual.state], entry.label)
                end
            end
        end
    end
    map:clearStencilRect()
end

--- Card under the mouse from any registered layer, else from the outposts.
local function pickAny(mx, my)
    for _, picker in ipairs(Map.pickers) do
        local ok, model = pcall(picker, mx, my)
        if ok and model then return model end
    end
    return Map.pick(mx, my)
end

--- Outpost icon under a point of the map panel (the nearest when two overlap)
--- -> card model, or nil. Only icons drawn in the current frame count.
function Map.pick(mx, my)
    local best, bestDistance = nil, math.huge
    for _, hit in ipairs(hits) do
        local dx, dy = mx - hit.x, my - hit.y
        local distance = dx * dx + dy * dy
        if distance <= hit.radius * hit.radius and distance < bestDistance then
            best, bestDistance = hit, distance
        end
    end
    if not best then return nil end
    return Map.describe(best.id, best.definition, best.runtime, best.factionId)
end

local function installOverlay()
    if overlayInstalled or not ISWorldMap then return end
    overlayInstalled = true
    local originalRender = ISWorldMap.render
    function ISWorldMap:render()
        originalRender(self)
        if ZRZ.Outposts.Client and ZRZ.Outposts.Client.markMapRendered then
            ZRZ.Outposts.Client.markMapRendered()
        end
        local ok, err = pcall(renderOutpostIcons, self)
        if not ok then
            hits = {}
            pcall(function() self:clearStencilRect() end)
            ZRZ.debug("Outpost map overlay error: " .. tostring(err))
        end
        for _, overlay in ipairs(Map.overlays) do
            local okLayer, errLayer = pcall(overlay, self)
            if not okLayer then
                pcall(function() self:clearStencilRect() end)
                ZRZ.debug("Map layer error: " .. tostring(errLayer))
            end
        end
        -- Hover card, last so it sits over zones and icons. This wrap is the
        -- outermost of the mod (this file loads after ZRZ_Client.lua).
        local tip = ZRZ.MapTooltip
        if tip and tip.render then
            local entries = ZRZ.Client and ZRZ.Client.getMapOverlayEntries and ZRZ.Client.getMapOverlayEntries() or nil
            tip.render(self, entries, pickAny)
        end
    end
end

installOverlay()
