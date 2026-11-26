-- NPCZ Characters, client: the icons on the world map and the minimap.
--
-- A template with "Icone no mapa" (editor, tab "No mundo") shows every
-- placed copy on the map, the way the outposts do: a round plate with the
-- kit's glyph for what they are (story, shop, quest, event...), the name
-- beside it when the map is close enough, and a card with the name, the
-- title and what they are while the mouse rests on it. On the minimap: the
-- plate alone.
--
-- The list comes from the server (charMap { pins, staff }, NPCZ_40_CharServer
-- CS.mapPins): after any change to the library, and when this client asks
-- (game start, then every couple of minutes). A template the staff marked
-- "so a staff ve" reaches only staff clients -- and is drawn with a dashed
-- look so they know players do not see it.
--
-- Drawn from the map's prerender, after the game's (the way vanilla draws
-- stash maps and NPCZ draws its events), with the kit's primitives. Without
-- the RZ_UIKit this file stands down: no icons, nothing else changes.

if isServer() and not isClient() then return end

local UI = NPCZ and NPCZ.RosterUI
if not (RZUI and RZUI.Draw and RZUI.Icons and RZUI.T and UI) then return end

NPCZ.CharMap = NPCZ.CharMap or {}

local Mp = NPCZ.CharMap
local C = NPCZ.Client
local Ch = NPCZ.Chars
local T = RZUI.T
local D = RZUI.Draw

local ICON_BIG = 28
local ICON_SMALL = 20
local ICON_MINI = 16
local LABEL_SCALE = 8        -- screen px per 20 tiles from which the name shows
local TITLE_SCALE = 16       -- ... and the title under it
local ASK_EVERY_MS = 120000

Mp.pins = Mp.pins or {}
Mp.staff = Mp.staff or false
Mp.hits = {}

local askedAt = -1e12

function Mp.ask(force)
    local now = NPCZ.msNow()
    if not force and now - askedAt < ASK_EVERY_MS and now >= askedAt then return end
    askedAt = now
    C.send("charMapAsk", {})
end

C.on("charMap", function(args)
    Mp.pins = type(args) == "table" and type(args.pins) == "table" and args.pins or {}
    Mp.staff = type(args) == "table" and args.staff == true
end)

-- ------------------------------------------------------------- drawing

local function glyphOf(pin)
    local icon = Ch.mapIcon(pin.icon)
    return icon and icon.glyph or "map_pin", icon and icon.label or "Personagem"
end

-- The plate: dark disc-like badge (the kit's round corners), a red ring (a
-- detail, the kit's accent), the glyph in the middle. Staff-only pins get a
-- dim ring instead, so the staff can tell them apart.
local function drawPlate(ui, cx, cy, size, pin)
    local x, y = math.floor(cx - size / 2), math.floor(cy - size / 2)
    D.fill(ui, x, y, size, size, "btn", "window")
    D.outline(ui, x, y, size, size, "btn", pin.staffOnly and "dim" or "accent")
    if size >= 20 then D.outline(ui, x + 1, y + 1, size - 2, size - 2, "btn", pin.staffOnly and "dim" or "accent", 0.6) end
    local glyph = glyphOf(pin)
    local g = size >= 24 and 16 or math.max(10, size - 6)
    RZUI.Icons.draw(ui, glyph, math.floor(cx - g / 2), math.floor(cy - g / 2), g, "text")
end

local function shadowText(ui, text, x, y, color, font, align)
    D.text(ui, text, x + 1, y + 1, { r = 0, g = 0, b = 0, a = 0.75 }, font, align) -- rzui-lint: ok (sombra do rotulo sobre o mapa)
    D.text(ui, text, x, y, color, font, align)
end

-- The card under the mouse: name, title, what they are.
local function drawCard(ui, hit)
    local pin = hit.pin
    local _, kind = glyphOf(pin)
    local lines = { { pin.label or "?", "text", "body" } }
    if pin.title then lines[#lines + 1] = { pin.title, "label", "body" } end
    lines[#lines + 1] = { kind .. (pin.staffOnly and "  -  so a staff ve" or "  -  fale com ele"), "dim", "meta" }
    local w = 0
    for _, line in ipairs(lines) do w = math.max(w, D.textW(line[1], line[3])) end
    w = w + T.pad * 2
    local h = T.pad * 2
    for _, line in ipairs(lines) do h = h + T.fontH[line[3]] + 2 end
    local x = math.floor(hit.x + hit.size / 2 + 8)
    local y = math.floor(hit.y - h / 2)
    if x + w > ui.width - 4 then x = math.floor(hit.x - hit.size / 2 - 8 - w) end
    -- Never off the map: no room on either side, it sits under the icon.
    if x < 4 then
        x = math.max(4, math.min(math.floor(hit.x - w / 2), ui.width - w - 4))
        y = math.floor(hit.y + hit.size / 2 + 6)
    end
    y = math.max(4, math.min(y, ui.height - h - 4))
    D.panel(ui, x, y, w, h, "card", "card", "border")
    D.accentLine(ui, x + 1, y, w - 2)
    local ty = y + T.pad
    for _, line in ipairs(lines) do
        D.text(ui, line[1], x + T.pad, ty, line[2], line[3])
        ty = ty + T.fontH[line[3]] + 2
    end
end

-- Screen pixels for 20 tiles at (x, y): how close the map is.
local function scaleAt(api, x, y)
    local a = api:worldToUIX(x, y)
    local b = api:worldToUIX(x + 20, y)
    return math.abs((b or a) - a)
end

function Mp.draw(ui, small)
    Mp.hits = {}
    local api = ui.mapAPI
    if api == nil or #Mp.pins == 0 then return end
    local w, h = ui.width, ui.height
    for _, pin in ipairs(Mp.pins) do
        local wx, wy = (tonumber(pin.x) or 0) + 0.5, (tonumber(pin.y) or 0) + 0.5
        local cx, cy = api:worldToUIX(wx, wy), api:worldToUIY(wx, wy)
        if cx and cy and cx >= -40 and cy >= -40 and cx <= w + 40 and cy <= h + 40 then
            if small then
                drawPlate(ui, cx, cy, ICON_MINI, pin)
            else
                local scale = scaleAt(api, wx, wy)
                local size = scale >= 12 and ICON_BIG or ICON_SMALL
                drawPlate(ui, cx, cy, size, pin)
                Mp.hits[#Mp.hits + 1] = { x = cx, y = cy, size = size, pin = pin }
                if scale >= LABEL_SCALE then
                    local ly = math.floor(cy + size / 2 + 2)
                    shadowText(ui, tostring(pin.label or ""), cx, ly, "text", "body", "center")
                    if pin.title and scale >= TITLE_SCALE then
                        shadowText(ui, tostring(pin.title), cx, ly + T.fontH.body, "label", "meta", "center")
                    end
                end
            end
        end
    end
    if small then return end
    -- The card for the pin under the mouse (the nearest when two overlap).
    local mx, my = ui:getMouseX(), ui:getMouseY()
    local best, bestD = nil, math.huge
    for _, hit in ipairs(Mp.hits) do
        local dx, dy = mx - hit.x, my - hit.y
        local d = dx * dx + dy * dy
        local r = hit.size / 2 + 2
        if d <= r * r and d < bestD then best, bestD = hit, d end
    end
    if best then drawCard(ui, best) end
end

-- ------------------------------------------------------------- patching

local drawErrorLogged = false

local function patchMap(class, small)
    if class == nil or class._npczChars then return end
    local original = class.prerender
    if type(original) ~= "function" then return end
    class._npczChars = true
    class.prerender = function(self, ...)
        original(self, ...)
        if #Mp.pins == 0 or not NPCZ.enabled() then return end
        if small then self:setStencilRect(0, 0, self.width, self.height) end
        local ok, err = pcall(Mp.draw, self, small)
        if small then self:clearStencilRect() end
        if not ok and not drawErrorLogged then
            drawErrorLogged = true
            NPCZ.err("Chars.map", err)
        end
    end
end

function Mp.patch()
    patchMap(ISWorldMap, false)
    patchMap(ISMiniMapInner, true)
end

pcall(Mp.patch)

Events.OnGameStart.Add(function()
    pcall(Mp.patch)
    Mp.ask(true)
end)

Events.OnTick.Add(function()
    if not NPCZ.enabled() then return end
    Mp.ask(false)
end)
