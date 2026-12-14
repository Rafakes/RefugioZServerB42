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

-- "cerca de 420 m a nordeste de voce", or that they are already inside.
local function whereFrom(playerObj, m)
    local px, py = NPCZ.invoke(playerObj, "getX"), NPCZ.invoke(playerObj, "getY")
    if px == nil or m.mx == nil then return "Veja a area marcada no mapa." end
    local dx, dy = m.mx - px, m.my - py
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance <= (tonumber(m.mr) or 0) then
        return "Voce esta DENTRO da area marcada!"
    end
    local rounded = math.floor(distance / 10 + 0.5) * 10
    return "Cerca de " .. rounded .. " m a " .. compass(dx, dy) .. " de voce."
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

local Banner = nil
local banner = nil
local BANNER_MS = 15000
local BANNER_PAD = 12
local BANNER_ICON = 16

-- A line's colour: "tier" (the event's difficulty colour, game data), or a token name.
local function lineColor(line, tier)
    if line.tone == "tier" then return tier[1], tier[2], tier[3] end
    return tok(line.tone or "text")
end

local function defineBanner()
    if Banner or ISPanel == nil then return Banner end
    Banner = ISPanel:derive("NPCZEventBanner")

    function Banner:new(lines, color)
        local height = BANNER_PAD * 2 - 3
        for index = 1, #lines do
            height = height + fontH(index == 1 and "title" or "body") + 3
        end
        local width = math.min(640, getCore():getScreenWidth() - 32)
        local x = math.floor((getCore():getScreenWidth() - width) / 2)
        local o = ISPanel:new(x, 70, width, height)
        setmetatable(o, self)
        self.__index = self
        o.lines = lines
        o.tier = color
        if kitOn() then
            o.background = false
            o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
        else
            local wr, wg, wb = tok("window")
            o.backgroundColor = { r = wr, g = wg, b = wb, a = 0.9 }
            o.borderColor = { r = color[1], g = color[2], b = color[3], a = 1 }
        end
        o.untilMs = NPCZ.msNow() + BANNER_MS
        o.moveWithMouse = false
        return o
    end

    function Banner:prerender()
        if not kitOn() then return ISPanel.prerender(self) end
        local D = RZUI.Draw
        D.fill(self, 0, 0, self.width, self.height, "window", "window")
        -- The outline is the difficulty colour: an alert, not a decoration.
        D.outline(self, 0, 0, self.width, self.height, "window",
            { r = self.tier[1], g = self.tier[2], b = self.tier[3], a = 1 })
    end

    function Banner:render()
        local y = BANNER_PAD - 3
        for index = 1, #self.lines do
            local line = self.lines[index]
            local fontName = index == 1 and "title" or "body"
            local r, g, b = lineColor(line, self.tier)
            local cx = self.width / 2
            if index == 1 and kitOn() and RZUI.Icons then
                -- The warning icon sits left of the headline: the alert is not only a colour.
                local tw = getTextManager():MeasureStringX(fontOf("title"), line.text)
                local ix = math.floor(cx - tw / 2) - BANNER_ICON - 8
                RZUI.Icons.draw(self, "warning", ix, y + math.floor((fontH("title") - BANNER_ICON) / 2), BANNER_ICON,
                    { r = r, g = g, b = b, a = 1 })
            end
            self:drawTextCentre(line.text, cx, y, r, g, b, 1, fontOf(fontName))
            y = y + fontH(fontName) + 3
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

local function showBanner(lines, color)
    if defineBanner() == nil then return end
    if banner then banner:close() end
    banner = Banner:new(lines, color)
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
    local tier = tierOf(m)
    local c = tier.color
    showBanner({
        { text = "ALERTA: NPCs hostis avistados!", tone = "tier" },
        { text = "Dificuldade: " .. tier.name .. " (" .. tier.blurb .. ") - " .. tostring(m.n or "?") .. " NPC(s)",
          tone = "text" },
        { text = whereFrom(playerObj, m), tone = "text" },
        { text = "A area esta marcada no mapa" .. (hoursLeft(m) and (" por " .. hoursLeft(m) .. " (tempo real)") or "")
            .. ". Eles perseguem quem entrar na area. Cuidado!",
          tone = "label" },
    }, c)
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
