-- NPCZ Events, client: the admin's menu, the alert and the map marker.
--
--   * staff get "NPCZ (admin) > Evento de NPCs" on the ground menu: start an event
--     here (by tier, or random) or end one that is going on;
--   * every player gets an alert when an event starts (a banner at the top
--     of the screen, with how far and which way), and a note when it ends;
--   * every active event is a circle on the world map and the minimap,
--     drawn over the map from its prerender (the way vanilla draws stash
--     and print-media overlays). The circle is only roughly where the camp
--     is: the server never tells players the real spot.
--
-- Wire: see server/NPCZ_30_Events.

if isServer() and not isClient() then return end

NPCZ = NPCZ or {}
NPCZ.Events = NPCZ.Events or {}

local E = NPCZ.Events
local C = NPCZ.Client

-- id -> marker { id, tier, n, mx, my, mr [, x, y, z for staff] }
local markers = {}
-- How many. Kept by hand: Kahlua has no `next`.
local markerCount = 0

local function setMarkers(list)
    markers, markerCount = {}, 0
    local now = NPCZ.msNow()
    for _, m in ipairs(list or {}) do
        if m and m.id then
            m.recvAt = now
            markers[tostring(m.id)] = m
            markerCount = markerCount + 1
        end
    end
end

local function addMarker(m)
    if m == nil or m.id == nil then return end
    m.recvAt = NPCZ.msNow()
    local key = tostring(m.id)
    if markers[key] == nil then markerCount = markerCount + 1 end
    markers[key] = m
end

local function removeMarker(id)
    local key = tostring(id or "")
    if markers[key] == nil then return nil end
    local m = markers[key]
    markers[key] = nil
    markerCount = markerCount - 1
    return m
end

function E.markers()
    return markers
end

local function isStaff(playerObj)
    if playerObj == nil then return false end
    if NPCZ.invoke(playerObj, "isAccessLevel", "admin") == true then return true end
    local level = string.lower(tostring(NPCZ.invoke(playerObj, "getAccessLevel") or ""))
    if level == "admin" or level == "gm" then return true end
    -- Single player is its own admin.
    return not (isClient and isClient())
end

local function tierOf(m)
    return E.tier(m and m.tier) or E.TIERS[1]
end

-- ----------------------------------------------------------------- words

-- Which way (x, y) lies from the player: north is -y, east is +x.
local function compass(dx, dy)
    local ax, ay = math.abs(dx), math.abs(dy)
    local north, east = dy < 0, dx > 0
    if ax < ay * 0.4142 then return north and "norte" or "sul" end
    if ay < ax * 0.4142 then return east and "leste" or "oeste" end
    if north then return east and "nordeste" or "noroeste" end
    return east and "sudeste" or "sudoeste"
end

-- Real time left ("12 h", "40 min"): the hours the server said were left,
-- minus what has passed here since. nil when the server did not say.
local function timeLeftText(hours)
    hours = tonumber(hours)
    if hours == nil then return nil end
    if hours < 1 then return math.max(1, math.floor(hours * 60 + 0.5)) .. " min" end
    return math.floor(hours + 0.5) .. " h"
end

local function hoursLeft(m)
    local left = tonumber(m and m.left)
    if left == nil then return nil end
    left = math.max(0, left - (NPCZ.msNow() - (m.recvAt or NPCZ.msNow())) / 3600000)
    return timeLeftText(left)
end
E.timeLeftText = timeLeftText

-- ----------------------------------------------------------------- theme

-- The look comes from the Refugio Z kit (RZ_UIKit: RZUI.T tokens, RZUI.Draw)
-- when it is active -- NPCZ_24 loads it before this file, and only if the mod
-- is active. Without it the alert and the map labels still work, in a plain
-- fallback of the same shape (the kit is a soft dependency).
local function kitOn()
    return RZUI ~= nil and RZUI.T ~= nil and RZUI.Draw ~= nil
end

local FALLBACK_COLOR = {
    text = { 0.94, 0.94, 0.95 },    -- rzui-lint: ok (fallback sem o kit)
    label = { 0.72, 0.72, 0.75 },   -- rzui-lint: ok (fallback sem o kit)
    dim = { 0.50, 0.50, 0.54 },     -- rzui-lint: ok (fallback sem o kit)
    good = { 0.36, 0.78, 0.42 },    -- rzui-lint: ok (fallback sem o kit)
    warn = { 0.95, 0.78, 0.25 },    -- rzui-lint: ok (fallback sem o kit)
    bad = { 0.95, 0.28, 0.26 },     -- rzui-lint: ok (fallback sem o kit)
    window = { 0.10, 0.10, 0.12 },  -- rzui-lint: ok (fallback sem o kit)
}

-- r, g, b of a token (or of the fallback).
local function tok(name)
    local c = kitOn() and RZUI.T.color[name]
    if c then return c.r, c.g, c.b end
    local f = FALLBACK_COLOR[name] or FALLBACK_COLOR.text
    return f[1], f[2], f[3]
end

-- "title" | "body" | "meta" -> UIFont.
local function fontOf(name)
    if kitOn() then return RZUI.T.font[name] or RZUI.T.font.body end
    if name == "title" then return UIFont.Medium end        -- rzui-lint: ok (fallback sem o kit)
    if name == "meta" then return UIFont.NewSmall end       -- rzui-lint: ok (fallback sem o kit)
    return UIFont.Small                                     -- rzui-lint: ok (fallback sem o kit)
end

local function fontH(name)
    return getTextManager():getFontHeight(fontOf(name))
end

-- ---------------------------------------------------------------- banner
--
-- A card at the top of the screen, in the kit's look:
--
--   [!]  ALERTA: NPCs hostis avistados!                    x
--        Evento de NPCs - clique para fechar
--   ------------------------------------------------------------
--   (skull)  Dificuldade   [ Extremo ]  milicia fortemente armada
--   (users)  Grupo         6 NPCs
--   (pin)    Distancia     ~2380 m ao sul        <- live, as you walk
--   (clock)  No mapa       por 12 h (tempo real)
--   (!)      Eles perseguem quem entrar na area. Cuidado!
--   ============================================ (time left to close)
--
-- The difficulty colour (game data, not a token) outlines the card and
-- tints the badge and the chip. Without the kit: the same rows, plain.

local Banner = nil
local banner = nil
local BANNER_MS = 15000
local BANNER_W = 460
local BANNER_TOP = 70

local function sp(name)
    if kitOn() and RZUI.T.space then return RZUI.T.space[name] end
    return ({ xs = 4, sm = 8, md = 12, lg = 16 })[name]   -- rzui-lint: ok (fallback sem o kit)
end

-- r, g, b of a token name or of an {r, g, b} table.
local function rgbOf(color)
    if type(color) == "table" then return color.r, color.g, color.b end
    return tok(color)
end

local function snap(n)
    return math.ceil(n / 4) * 4
end

local function rowH()
    return snap(fontH("body") + 8)
end

local function badgeSize()
    return math.max(36, snap(fontH("title") + fontH("meta") + 4))
end

-- The rows of an event (m): { icon, label, value [, tone] [, chip] }.
-- The distance one is rebuilt every frame (the player walks).
local function distanceRow(playerObj, m)
    local px, py = NPCZ.invoke(playerObj, "getX"), NPCZ.invoke(playerObj, "getY")
    if px == nil or m.mx == nil then
        return { icon = "map_pin", label = "Local", value = "veja a area marcada no mapa" }
    end
    local dx, dy = m.mx - px, m.my - py
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance <= (tonumber(m.mr) or 0) then
        return { icon = "warning", label = "Local", value = "Voce esta DENTRO da area!", tone = "bad" }
    end
    local rounded = math.floor(distance / 10 + 0.5) * 10
    return { icon = "map_pin", label = "Distancia", value = "~" .. rounded .. " m ao " .. compass(dx, dy) }
end

local function eventRows(m)
    local tier = tierOf(m)
    local n = tonumber(m.n)
    local rows = {
        { icon = "skull", label = "Dificuldade", chip = tier.name, value = tier.blurb, tone = "label" },
        { icon = "users", label = "Grupo", value = n and (n .. (n == 1 and " NPC" or " NPCs")) or "? NPCs" },
        { distance = true },
    }
    local left = hoursLeft(m)
    rows[#rows + 1] = { icon = "clock", label = "No mapa",
        value = left and ("por " .. left .. " (tempo real)") or "area marcada no mapa" }
    return rows
end

local function defineBanner()
    if Banner or ISPanel == nil then return Banner end
    Banner = ISPanel:derive("NPCZEventBanner")

    function Banner:new(m)
        local tier = tierOf(m)
        local rows = eventRows(m)
        local pad = sp("md")
        local height = pad + badgeSize() + sp("sm") + 1 + sp("sm")
            + #rows * rowH() + rowH() + pad
        local width = math.min(BANNER_W, getCore():getScreenWidth() - 32)
        local x = math.floor((getCore():getScreenWidth() - width) / 2)
        local o = ISPanel:new(x, BANNER_TOP, width, height)
        setmetatable(o, self)
        self.__index = self
        o.event = m
        o.rows = rows
        o.tierColor = { r = tier.color[1], g = tier.color[2], b = tier.color[3], a = 1 }
        o.background = false
        o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
        o.bornMs = NPCZ.msNow()
        o.untilMs = o.bornMs + BANNER_MS
        o.moveWithMouse = false
        return o
    end

    -- Fill + outline: the kit's rounded card, or plain rects without it.
    function Banner:box(x, y, w, h, shape, fill, fillAlpha, line)
        if kitOn() then
            if fill then RZUI.Draw.fill(self, x, y, w, h, shape, fill, fillAlpha) end
            if line then RZUI.Draw.outline(self, x, y, w, h, shape, line) end
            return
        end
        if fill then
            local r, g, b = rgbOf(fill)
            self:drawRect(x, y, w, h, (fillAlpha or 1) * 0.92, r, g, b)
        end
        if line then
            local r, g, b = rgbOf(line)
            self:drawRectBorder(x, y, w, h, 1, r, g, b)
        end
    end

    function Banner:icon(name, x, y, size, color)
        if kitOn() and RZUI.Icons then RZUI.Icons.draw(self, name, x, y, size, color) end
    end

    function Banner:text(str, x, y, color, fontName)
        local r, g, b = rgbOf(color or "text")
        self:drawText(str, x, y, r, g, b, 1, fontOf(fontName or "body"))
    end

    function Banner:prerender()
        self:box(0, 0, self.width, self.height, "window", "window", nil, self.tierColor)
    end

    function Banner:render()
        local pad = sp("md")
        local tm = getTextManager()
        local tc = self.tierColor
        local w = self.width

        -- Header: the badge (warning icon on the difficulty colour), title, hint, close.
        local bs = badgeSize()
        self:box(pad, pad, bs, bs, "card", tc, 0.18, tc)
        self:icon("warning", pad + math.floor((bs - 24) / 2), pad + math.floor((bs - 24) / 2), 24, tc)
        local tx = pad + bs + sp("md")
        local titleY = pad + math.floor((bs - fontH("title") - fontH("meta") - 2) / 2)
        self:text("ALERTA: NPCs hostis avistados!", tx, titleY, tc, "title")
        self:text("Evento de NPCs  -  clique para fechar", tx, titleY + fontH("title") + 2, "dim", "meta")
        self:icon("close", w - pad - 16, pad, 16, "dim")

        -- Divider: the brand's red detail.
        local y = pad + bs + sp("sm")
        if kitOn() then
            RZUI.Draw.accentLine(self, pad, y, 48)
            RZUI.Draw.rect(self, pad + 48, y, w - pad * 2 - 48, 1, "border")
        else
            local r, g, b = tok("dim")
            self:drawRect(pad, y, w - pad * 2, 1, 1, r, g, b)
        end
        y = y + 1 + sp("sm")

        -- Rows: icon, label column, value (or a chip with the difficulty).
        local rh = rowH()
        local labelX = pad + 16 + sp("sm")
        local valueX = labelX
        for _, row in ipairs(self.rows) do
            if not row.distance then
                valueX = math.max(valueX, labelX + tm:MeasureStringX(fontOf("body"), row.label) + sp("md"))
            end
        end
        valueX = math.max(valueX, labelX + tm:MeasureStringX(fontOf("body"), "Distancia") + sp("md"))
        local playerObj = getSpecificPlayer and getSpecificPlayer(0)
        for _, row in ipairs(self.rows) do
            if row.distance then row = distanceRow(playerObj, self.event) end
            local iy = y + math.floor((rh - 16) / 2)
            local ty = y + math.floor((rh - fontH("body")) / 2)
            local tone = row.tone or "text"
            self:icon(row.icon, pad, iy, 16, row.tone == "bad" and "bad" or "label")
            self:text(row.label, labelX, ty, "label")
            local vx = valueX
            if row.chip then
                if kitOn() and RZUI.Draw.chip then
                    local cw, ch = RZUI.Draw.chip(self, vx, y + math.floor((rh - snap(fontH("body") + 4)) / 2), row.chip, tc)
                    vx = vx + cw + sp("sm")
                else
                    self:text(row.chip, vx, ty, tc)
                    vx = vx + tm:MeasureStringX(fontOf("body"), row.chip) + sp("sm")
                end
            end
            local room = w - pad - vx
            local value = tostring(row.value or "")
            if kitOn() and RZUI.Draw.truncate then value = RZUI.Draw.truncate(value, room, "body") end
            self:text(value, vx, ty, tone)
            y = y + rh
        end

        -- The warning: state colour with its icon.
        local ty = y + math.floor((rh - fontH("body")) / 2)
        self:icon("warning", pad, y + math.floor((rh - 16) / 2), 16, "warn")
        self:text("Eles perseguem quem entrar na area. Cuidado!", labelX, ty, "warn")

        -- Time left before it closes: a thin bar along the bottom.
        local frac = 1 - (NPCZ.msNow() - self.bornMs) / BANNER_MS
        if frac > 0 then
            local bw = math.floor((w - pad * 2) * math.min(1, frac))
            if kitOn() then
                RZUI.Draw.rect(self, pad, self.height - 4, w - pad * 2, 2, "content")
                RZUI.Draw.rect(self, pad, self.height - 4, bw, 2, tc, 0.8)
            else
                self:drawRect(pad, self.height - 4, bw, 2, 0.8, tc.r, tc.g, tc.b)
            end
        end
    end

    function Banner:update()
        ISPanel.update(self)
        if NPCZ.msNow() > self.untilMs then self:close() end
    end

    function Banner:close()
        self:setVisible(false)
        self:removeFromUIManager()
        if banner == self then banner = nil end
    end

    -- A click puts it away.
    function Banner:onMouseUp()
        self:close()
        return true
    end

    return Banner
end

local function showBanner(m)
    if defineBanner() == nil then return end
    if banner then banner:close() end
    banner = Banner:new(m)
    banner:initialise()
    banner:addToUIManager()
    banner:setAlwaysOnTop(true)
end

local function playAlert()
    local sound = getSoundManager and getSoundManager()
    if sound then NPCZ.call(sound, "playUISound", "UIActivateMainMenuItem") end
end

-- The NPC toast (NPCZ_20, 0-255 RGB) in a token's colour.
local function toast(text, tone)
    local r, g, b = tok(tone or "label")
    C.receive("toast", { text = text, r = math.floor(r * 255), g = math.floor(g * 255), b = math.floor(b * 255) })
end

-- -------------------------------------------------------------- inbound

-- Staff: spots, events and the scheduler (answer to evAdmin and to every
-- admin command). The window (NPCZ_31_EventsAdmin) reads it from here.
E.admin = nil
E.adminAt = nil
C.on("evAdmin", function(args)
    E.admin = args
    E.adminAt = NPCZ.msNow()
    if NPCZ.EventsAdmin and NPCZ.EventsAdmin.changed then NPCZ.EventsAdmin.changed() end
end)

C.on("evList", function(args)
    setMarkers(args.events)
end)

C.on("evStart", function(args)
    local m = args.event
    if type(m) ~= "table" then return end
    addMarker(m)
    local playerObj = getSpecificPlayer and getSpecificPlayer(0)
    if playerObj == nil then return end
    showBanner(m)
    playAlert()
end)

local END_TEXT = {
    cleared = { "O grupo de NPCs hostis foi eliminado.", "good" },
    expired = { "O grupo de NPCs hostis deixou a area.", "label" },
    admin = { "O evento de NPCs foi encerrado pela administracao.", "label" },
    disabled = { "O evento de NPCs foi encerrado.", "label" },
}

C.on("evEnd", function(args)
    local m = removeMarker(args.id)
    if m == nil then return end
    local words = END_TEXT[args.reason] or END_TEXT.disabled
    toast(words[1], words[2])
end)

-- ------------------------------------------------------------------ map

local SEGMENTS = 40

local function drawMarker(ui, api, m, small, pulse)
    local tier = tierOf(m)
    local c = tier.color
    local mx, my, mr = tonumber(m.mx), tonumber(m.my), tonumber(m.mr) or 50
    if mx == nil or my == nil then return end
    local cx, cy = api:worldToUIX(mx, my), api:worldToUIY(mx, my)

    -- The circle is traced in world tiles, so it follows the map's view
    -- (an ellipse in the isometric one).
    local points = {}
    for index = 0, SEGMENTS do
        local angle = index / SEGMENTS * 2 * math.pi
        local wx, wy = mx + math.cos(angle) * mr, my + math.sin(angle) * mr
        points[index + 1] = { api:worldToUIX(wx, wy), api:worldToUIY(wx, wy) }
    end
    local fill = 0.14 + 0.10 * pulse
    local thickness = small and 1 or 2
    for index = 1, SEGMENTS do
        local a, b = points[index], points[index + 1]
        ui:drawPolygon(nil, cx, cy, a[1], a[2], b[1], b[2], b[1], b[2], c[1], c[2], c[3], fill)
        ui.javaObject:DrawLine(nil, a[1], a[2], b[1], b[2], thickness, c[1], c[2], c[3], 0.95)
    end

    local font = fontOf(small and "body" or "title")
    local lineH = getTextManager():getFontHeight(font)
    local label = "NPCs hostis - " .. tier.name
    if m.n then label = label .. " (" .. tostring(m.n) .. ")" end
    local tr, tg, tb = tok("text")
    ui:drawTextCentre(label, cx, cy - lineH, tr, tg, tb, 1, font)
    if not small then
        local left = hoursLeft(m)
        local lr, lg, lb = tok("label")
        ui:drawTextCentre("area aproximada" .. (left and (" - restam " .. left) or ""),   -- rzui-lint: ok (rotulo no mapa do jogo, nao e widget do kit)
            cx, cy, lr, lg, lb, 0.9, fontOf("body"))
    end

    -- Staff: the real spot, as a small cross.
    if m.x and m.y then
        local sx, sy = api:worldToUIX(m.x, m.y), api:worldToUIY(m.x, m.y)
        ui.javaObject:DrawLine(nil, sx - 5, sy - 5, sx + 5, sy + 5, 2, 1, 1, 1, 1)
        ui.javaObject:DrawLine(nil, sx - 5, sy + 5, sx + 5, sy - 5, 2, 1, 1, 1, 1)
    end
end

-- Staff, world map: the marked event spots (from the admin state), a small
-- square and the name -- grey when free, amber when an event is on there.
local function drawSpots(ui, api)
    local data = E.admin
    if type(data) ~= "table" or type(data.spots) ~= "table" then return end
    for _, spot in ipairs(data.spots) do
        local sx, sy = api:worldToUIX(spot.x + 0.5, spot.y + 0.5), api:worldToUIY(spot.x + 0.5, spot.y + 0.5)
        -- grey (label) when free, amber (warn) when an event is on there
        local r, g, b = tok(spot.event and "warn" or "label")
        ui:drawRect(sx - 4, sy - 4, 8, 8, 0.9, r, g, b)
        local br, bg, bb = tok("window")
        ui:drawRectBorder(sx - 4, sy - 4, 8, 8, 1, br, bg, bb)
        ui:drawTextCentre(tostring(spot.name or spot.id), sx, sy + 6, r, g, b, 1, fontOf("meta"))
    end
end

local function drawMarkers(ui, small)
    local api = ui.mapAPI
    if api == nil or ui.javaObject == nil then return end
    local pulse = 0.5 + 0.5 * math.sin(NPCZ.msNow() / 450)
    for _, m in pairs(markers) do drawMarker(ui, api, m, small, pulse) end
    if not small then drawSpots(ui, api) end
end

local drawErrorLogged = false

-- The map's own prerender, then ours on top of the map.
local function patchMap(class, small)
    if class == nil or class._npczEvents then return end
    local original = class.prerender
    if type(original) ~= "function" then return end
    class._npczEvents = true
    class.prerender = function(self, ...)
        original(self, ...)
        -- Events to draw, or (staff) spots to show.
        if (markerCount <= 0 and (small or E.admin == nil)) or not E.enabled() then return end
        -- The minimap must not draw outside its frame.
        if small then self:setStencilRect(0, 0, self.width, self.height) end
        local ok, err = pcall(drawMarkers, self, small)
        if small then self:clearStencilRect() end
        if not ok and not drawErrorLogged then
            drawErrorLogged = true
            NPCZ.err("Events.map", err)
        end
    end
end

local function patchMaps()
    patchMap(ISWorldMap, false)
    patchMap(ISMiniMapInner, true)
end

pcall(patchMaps)

-- ---------------------------------------------------------- admin menu

local function squareFrom(worldobjects)
    for _, object in ipairs(worldobjects or {}) do
        local square = nil
        pcall(function() square = object and object.getSquare and object:getSquare() end)
        if square then return square end
    end
    return nil
end

local function onStart(playerObj, square, tierIndex)
    local tier = E.tier(tierIndex)
    local name = tier and tier.name or "Aleatorio"
    local warn = (tier and tier.manual) and "\n\nMEGA EVENTO: 10 a 20 NPCs de uma vez. Pesado para o servidor." or ""
    C.confirm("Iniciar um evento de NPCs (" .. name .. ") aqui?\n\nTodos os jogadores serao alertados e a area sera marcada no mapa." .. warn, function()
        C.send("evStart", {
            x = square:getX(), y = square:getY(), z = square:getZ(), tier = tierIndex,
        })
    end)
end

local function onStop(playerObj, m)
    C.confirm("Encerrar o evento " .. tostring(m.id) .. "?\n\nOs NPCs que restam vao embora sem deixar nada.", function()
        C.send("evStop", { id = m.id })
    end)
end

-- A one-line text prompt (the game's own): onOk(text) on OK.
function E.prompt(title, default, onOk)
    if ISTextBox == nil then pcall(require, "ISUI/ISTextBox") end
    if ISTextBox == nil then return end
    local w, h = 320, 160
    local x = math.floor((getCore():getScreenWidth() - w) / 2)
    local y = math.floor((getCore():getScreenHeight() - h) / 2)
    local modal = ISTextBox:new(x, y, w, h, tostring(title or ""), tostring(default or ""), nil,
        function(_, button)
            if button and button.internal == "OK" then
                local text = button.parent and button.parent.entry and button.parent.entry:getText() or ""
                local ok, err = pcall(onOk, NPCZ.trim(text, 40))
                if not ok then NPCZ.err("prompt", err) end
            end
        end, 0)
    modal:initialise()
    modal:addToUIManager()
    modal:bringToTop()
end

-- Mark an event spot at (x, y, z), asking for its name first.
function E.markSpot(x, y, z)
    E.prompt("Nome do local de evento:", "", function(name)
        C.send("evSpotAdd", { x = math.floor(x), y = math.floor(y), z = math.floor(z or 0), name = name })
    end)
end

local function onMarkSpot(playerObj, square)
    E.markSpot(square:getX(), square:getY(), square:getZ())
end

local function onManage()
    if NPCZ.EventsAdmin and NPCZ.EventsAdmin.open then NPCZ.EventsAdmin.open() end
end

local function onClear(playerObj)
    C.confirm("Limpar TODOS os eventos de NPC?\n\nTodos os eventos terminam, todo NPC de evento some (inclusive os que ficaram sem evento) e o mapa de todos e limpo. Use quando algum evento ficar preso.", function()
        C.send("evClear", {})
    end)
end

local function stopLabel(playerObj, m)
    local tier = tierOf(m)
    local label = tostring(m.id) .. " - " .. tier.name .. " (" .. tostring(m.n or "?") .. " vivos)"
    local px, py = NPCZ.invoke(playerObj, "getX"), NPCZ.invoke(playerObj, "getY")
    local x, y = tonumber(m.x) or tonumber(m.mx), tonumber(m.y) or tonumber(m.my)
    if px and x then
        label = label .. " a " .. math.floor(math.sqrt(NPCZ.distance2(px, py, x, y))) .. " m"
    end
    local left = hoursLeft(m)
    if left then label = label .. ", restam " .. left end
    return label
end

local function onFillMenu(playerIndex, context, worldobjects, test)
    if test then return end
    if not NPCZ.enabled() then return end
    local playerObj = getSpecificPlayer(playerIndex)
    if not isStaff(playerObj) then return end
    local square = squareFrom(worldobjects)
    if square == nil then return end

    local parent = NPCZ.Menu.adminMenu(context, worldobjects)
    local root = parent:addOption("Evento de NPCs")
    local sub = ISContextMenu:getNew(parent)
    parent:addSubMenu(root, sub)
    -- Starting needs the system on; clearing works either way (leftovers
    -- are most likely right after it was switched off).
    if E.enabled() then
        for index, tier in ipairs(E.TIERS) do
            sub:addOption("Iniciar aqui: " .. tier.name .. " (" .. tier.blurb .. ")", playerObj, onStart, square, index)
        end
        sub:addOption("Iniciar aqui: Aleatorio", playerObj, onStart, square, 0)
        sub:addOption("Marcar local de evento aqui...", playerObj, onMarkSpot, square)
    end
    sub:addOption("Gerenciar eventos e locais...", playerObj, onManage)
    sub:addOption("Limpar todos os eventos (forcar)", playerObj, onClear)

    if markerCount > 0 then
        local stopRoot = sub:addOption("Encerrar evento")
        local stopSub = ISContextMenu:getNew(sub)
        sub:addSubMenu(stopRoot, stopSub)
        local list = {}
        for _, m in pairs(markers) do list[#list + 1] = m end
        table.sort(list, function(a, b) return tostring(a.id) < tostring(b.id) end)
        for _, m in ipairs(list) do
            stopSub:addOption(stopLabel(playerObj, m), playerObj, onStop, m)
        end
    end
end

Events.OnFillWorldObjectContextMenu.Add(onFillMenu)

-- ------------------------------------------------------------------ sync

-- Asked on arrival, then now and then: an end missed while away (a
-- reconnect) is put right without waiting for the next event.
local ASK_EVERY_MS = 300000
local askedAt = 0

Events.OnTick.Add(function()
    if not E.enabled() then
        if markerCount > 0 then setMarkers({}) end
        return
    end
    local now = NPCZ.msNow()
    if now - askedAt < ASK_EVERY_MS and now >= askedAt then return end
    askedAt = now
    C.send("evList", {})
end)

Events.OnGameStart.Add(function()
    pcall(patchMaps)
    askedAt = 0
end)
