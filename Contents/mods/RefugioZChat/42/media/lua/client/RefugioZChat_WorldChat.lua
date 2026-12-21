--[[
    RefugioZChat_WorldChat.lua

    Everything drawn over the game world instead of inside the chat window:
    the speech balloon that pops up for /say and /yell, and the "typing..."
    dots over a nearby player's head. Both need the same two things --
    somewhere to draw that isn't a UIManager element (so it can't steal a
    click meant for the world), and a way to turn a player's world position
    into a screen point -- so they share this one file instead of pulling in
    a separate generic "overlay" module.

    RefugioZChat_UI calls WorldChat.tick() once per frame from its own
    prerender; that's the only entry point this file needs from outside.
--]]

require "RefugioZChat_Style"
require "ISUI/ISRichTextPanel"

local M = RefugioZChat
RefugioZChat_WorldChat = {}
local W = RefugioZChat_WorldChat

-------------------------------------------------------------------------------
-- A borderless, never-attached ISUIElement used purely as a canvas. It must be
-- instantiate()d -- initialise() alone leaves javaObject nil and every draw
-- call becomes a quiet no-op -- and it must NEVER go through addToUIManager,
-- or it starts eating mouse clicks meant for the world underneath it.
-------------------------------------------------------------------------------
local canvas

local function getCanvas()
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    if canvas and canvas.javaObject then
        if canvas:getWidth() ~= sw or canvas:getHeight() ~= sh then
            canvas:setWidth(sw); canvas:setHeight(sh)
        end
        return canvas
    end
    canvas = ISUIElement:new(0, 0, sw, sh)
    canvas:initialise()
    canvas:instantiate()
    return canvas
end

-- Screen point for the top-centre of a `w`x`h` box floating `gap` px above a
-- player's head (pre-zoom; divided by zoom below like the world projection is).
local function screenPoint(player, w, h, gap)
    if not player then return nil end
    local zoom = getCore():getZoom(0)
    if not zoom or zoom <= 0 then zoom = 1 end
    local px, py, pz = player:getX(), player:getY(), player:getZ()
    if not px then return nil end
    local sx = IsoUtils.XToScreenExact(px, py, pz, 0)
    local sy = IsoUtils.YToScreenExact(px, py, pz, 0)
    if not sx then return nil end
    return sx / zoom - w / 2, sy / zoom - h - gap / zoom
end

local function tileDistance(a, b)
    local dx, dy = b:getX() - a:getX(), b:getY() - a:getY()
    return math.sqrt(dx * dx + dy * dy)
end

local function fadeByDistance(dist)
    if dist > M.SPEECH_RANGE_MAX then return 0 end
    if dist <= M.SPEECH_RANGE_FADE then return 1 end
    return 1 - (dist - M.SPEECH_RANGE_FADE) / (M.SPEECH_RANGE_MAX - M.SPEECH_RANGE_FADE)
end

-- Run fn(player, username, dist) for every loaded player on the local
-- player's floor, within range. `withSelf` also visits the local player.
local function eachNearbyPlayer(withSelf, fn)
    local me = getSpecificPlayer(0)
    if not me then return end
    local seenSelf = false

    local function maybeVisit(p)
        local ok = pcall(function()
            if not p:isAlive() or p:isInvisible() then return end
            if math.abs(p:getZ() - me:getZ()) >= 1 then return end
            local dist = tileDistance(me, p)
            if dist <= M.SPEECH_RANGE_MAX then fn(p, p:getUsername(), dist) end
        end)
        if not ok then return end
    end

    local online = getOnlinePlayers()   -- nil in singleplayer
    if online then
        for i = 0, online:size() - 1 do
            local p = online:get(i)
            if p == me then
                seenSelf = true
                if withSelf then maybeVisit(p) end
            elseif p then
                maybeVisit(p)
            end
        end
    end
    if withSelf and not seenSelf then maybeVisit(me) end
end

-------------------------------------------------------------------------------
-- Speech balloon.
-------------------------------------------------------------------------------
local Balloon = ISRichTextPanel:derive("RZBalloon")
local liveBalloons = {}   -- username -> Balloon
local BALLOON_MAX_W = 220

local function splitLongWord(word, cap)
    if #word <= cap then return word end
    local out, i = {}, 1
    while i <= #word do
        out[#out + 1] = word:sub(i, i + cap - 1)
        i = i + cap
    end
    return table.concat(out, " ")
end

local function balloonAbove(player, w, h)
    local zoom = getCore():getZoom(0)
    if not zoom or zoom == 0 then zoom = 1 end
    local sx = IsoUtils.XToScreenExact(player:getX(), player:getY(), player:getZ(), 0)
    local sy = IsoUtils.YToScreenExact(player:getX(), player:getY(), player:getZ(), 0)
    local bodyH = 129 / zoom
    return sx / zoom - w / 2, sy / zoom - h - bodyH - 21
end

-- kind: "say" | "shout" | "radio". `speaker` is who said it (for a radio
-- balloon drawn over you, that is someone else).
local ICON = 16

function Balloon:new(player, text, kind, speaker)
    kind = kind or "say"
    local shout = (kind == "shout") and M.opt("bubble_shout")
    if kind == "radio" then
        local tag = M.hasIcons and "" or ("[" .. getText("UI_RZChat_Tag_radio") .. "] ")
        text = tag .. (speaker or "?") .. ": " .. (text or "")
    end
    -- The balloon is a rich-text panel: escape < and > so a player can't
    -- slip in <RGB:..>, <IMAGE:..> or <SIZE:..> codes. The panel turns
    -- &lt; / &gt; back into the plain characters when drawing.
    -- (escaped after splitting, so a long word is never cut inside "&lt;")
    local wrapped = (text or ""):gsub("%S+", function(w) return splitLongWord(w, 22) end)
    wrapped = wrapped:gsub("<", "&lt;"):gsub(">", "&gt;")

    local o = ISRichTextPanel:new(0, 0, BALLOON_MAX_W + 16, 30)
    setmetatable(o, self); self.__index = self
    o.player = player
    o.kind = kind
    o.shout = shout
    o.prize = M.prizeColor(speaker)   -- exclusive border from the server, if any
    o.defaultFont = M.bubbleFont(shout)
    o.withIcon = (kind == "radio") and M.hasIcons
    o.marginLeft, o.marginRight, o.marginTop, o.marginBottom = o.withIcon and (8 + ICON + 4) or 8, 8, 5, 5
    o.autosetheight = false
    o.clip = false
    o.background = false
    o.contentTransparency = 1.0
    o.bornAt = getTimestampMs()
    o.ttl = math.min(12000, math.max(3500, #(text or "") * 90 + 2500)) * M.bubbleTime()
    o.text = wrapped

    ISUIElement.initialise(o)
    o:paginate()
    o:shrinkToFit()
    return o
end

function Balloon:shrinkToFit()
    local tm = getTextManager()
    local right, bottom = 0, 0
    if self.lines then
        for i, ln in ipairs(self.lines) do
            if ln and ln ~= "" then
                local f = (self.fonts and self.fonts[i]) or self.defaultFont
                right  = math.max(right, (self.lineX[i] or 0) + tm:MeasureStringX(f, ln))
                bottom = math.max(bottom, (self.lineY[i] or 0) + tm:getFontFromEnum(f):getLineHeight())
            end
        end
    end
    right = math.max(16, math.min(right, BALLOON_MAX_W))
    if self.withIcon then bottom = math.max(bottom, ICON) end
    self:setWidth(right + self.marginLeft + self.marginRight)
    self:setHeight(self.marginTop + bottom + self.marginBottom)
end

function Balloon:step(above)
    local p = self.player
    if not p or (p.isDead and p:isDead()) then return false end
    local age = getTimestampMs() - self.bornAt
    if age >= self.ttl then return false end

    local fade = (age > self.ttl - 800) and ((self.ttl - age) / 800) or 1.0
    self.contentTransparency = fade

    local w, h = self:getWidth(), self:getHeight()
    local x, y = balloonAbove(p, w, h)
    if above then y = math.min(y, above:getY() - h - 4) end   -- radio over a talking player: stack
    self:setX(x); self:setY(y)

    M.fill(self, 0, 0, w, h, "card", "window", M.bubbleAlpha() * fade)
    -- Border: an exclusive colour wins, then a shout (red, a detail), then the neutral edge.
    local edge = self.prize or (self.shout and "accent") or nil
    if edge then
        M.outline(self, 0, 0, w, h, "card", edge, fade)
        M.outline(self, 1, 1, w - 2, h - 2, "card", edge, fade)
    else
        M.outline(self, 0, 0, w, h, "card", "border", fade)
    end
    if self.withIcon then
        M.icon(self, "radio", 8, math.floor((h - ICON) / 2), ICON, M.CHANNEL_COLOR.radio, fade)
    end
    ISRichTextPanel.render(self)
    return true
end

--- Is `player` close enough and on screen-height to carry a balloon?
function W.visible(player)
    local me = getSpecificPlayer(0)
    if not me or not player then return false end
    if math.abs(player:getZ() - me:getZ()) >= 1 then return false end
    return tileDistance(me, player) <= M.SPEECH_RANGE_MAX
end

function W.speak(player, text, kind, speaker)
    if not player or not text or text == "" then return end
    local uname = player:getUsername()
    if not uname then return end
    local slot = (kind == "radio") and (uname .. "#radio") or uname
    liveBalloons[slot] = Balloon:new(player, text, kind, speaker or uname)
end

local function drawBalloons()
    for slot, b in pairs(liveBalloons) do
        if b.kind ~= "radio" then
            local ok, alive = pcall(function() return b:step() end)
            if not ok or not alive then liveBalloons[slot] = nil end
        end
    end
    -- Radio balloons after the others, so they can sit on top of them.
    for slot, b in pairs(liveBalloons) do
        if b.kind == "radio" then
            local under = liveBalloons[slot:gsub("#radio$", "")]
            local ok, alive = pcall(function() return b:step(under) end)
            if not ok or not alive then liveBalloons[slot] = nil end
        end
    end
end

-------------------------------------------------------------------------------
-- "Is typing..." dots. Seeing someone ELSE type needs a server hop (their key
-- presses aren't visible to us), so a client pings the server while its own
-- text entry is changing, and the server echoes that to nearby players.
-------------------------------------------------------------------------------
local typing = {
    lastText = nil, meaningfulSince = 0, wasFocused = false,
    lastPingAt = 0, selfUntil = 0, others = {},
}

local function looksLikeJustAPrefix(text)
    local trimmed = text:match("^%s*(.-)%s*$")
    if trimmed == "" then return true end
    local ct = ISChat.instance and ISChat.instance.chatText
    if ct and ct.lastChatCommand and trimmed == ct.lastChatCommand:match("^%s*(.-)%s*$") then
        return true
    end
    for _, s in ipairs(ISChat.allChatStreams or {}) do
        if s.command and trimmed == s.command:match("^%s*(.-)%s*$") then return true end
        if s.shortCommand and trimmed == s.shortCommand:match("^%s*(.-)%s*$") then return true end
    end
    return false
end

local function someoneWithinNetRange(me)
    local list = getOnlinePlayers()
    if not list then return false end
    local r2 = M.TYPING_NET_RANGE * M.TYPING_NET_RANGE
    for i = 0, list:size() - 1 do
        local p = list:get(i)
        if p and p ~= me then
            local ok, near = pcall(function()
                if math.abs(p:getZ() - me:getZ()) >= 1 then return false end
                local dx, dy = p:getX() - me:getX(), p:getY() - me:getY()
                return (dx * dx + dy * dy) <= r2
            end)
            if ok and near then return true end
        end
    end
    return false
end

local IDLE_GAP_MS = 1200

local function watchOwnTyping()
    local c = ISChat.instance
    if not c or not c.textEntry or not ISChat.focused then
        typing.lastText, typing.wasFocused = nil, false
        return
    end

    local text, now = c.textEntry:getText() or "", getTimestampMs()
    local changed = (text ~= typing.lastText)
    if not typing.wasFocused or changed then
        typing.wasFocused = true
        typing.lastText = text
        local meaningful = (text ~= "" and not looksLikeJustAPrefix(text))
        if meaningful and (changed or typing.meaningfulSince == 0) then
            typing.meaningfulSince = now
        elseif not meaningful then
            typing.meaningfulSince = 0
        end
    end

    if typing.meaningfulSince == 0 then return end
    if now - typing.meaningfulSince > IDLE_GAP_MS then return end

    typing.selfUntil = now + M.TYPING_HOLD_MS

    if now - typing.lastPingAt < M.TYPING_PING_EVERY then return end
    typing.lastPingAt = now
    local me = getSpecificPlayer(0)
    if me and someoneWithinNetRange(me) then
        pcall(function() sendClientCommand(me, M.MODID, M.NET_TYPING, {}) end)
    end
end

function M.onMessageFrom(username)
    -- Their line arriving proves Enter was pressed; drop the stale dots now
    -- rather than waiting out the timeout on top of the balloon that just appeared.
    typing.others[username] = nil
end

Events.OnServerCommand.Add(function(module, command, args)
    if module == M.MODID and command == M.NET_TYPING and args and args.u then
        typing.others[args.u] = getTimestampMs() + M.TYPING_HOLD_MS
    end
end)
Events.OnDisconnect.Add(function() typing.others = {} end)

local DOT_PILL_W, DOT_PILL_H = 26, 14
local DOT_SIZE, DOT_GAP, DOT_COUNT = 4, 7, 3

local function drawTypingDots()
    -- Two separate choices: seeing other people type, and letting them see you.
    local showOthers, includeSelf = M.typingOn(), M.typingSelfOn()
    if includeSelf then watchOwnTyping() end
    if not showOthers and not includeSelf then return end

    local now = getTimestampMs()
    local me  = getSpecificPlayer(0)

    eachNearbyPlayer(includeSelf, function(player, username, dist)
        local isSelf = (me ~= nil and player == me)
        local until_
        if isSelf then
            until_ = typing.selfUntil
        else
            if not showOthers then return end
            until_ = typing.others[username]
            if not until_ then return end
            if now >= until_ then typing.others[username] = nil; return end
        end
        if not until_ or now >= until_ then return end

        local alpha = fadeByDistance(dist)
        if alpha <= 0 then return end
        local x, y = screenPoint(player, DOT_PILL_W, DOT_PILL_H, M.TYPING_HEAD_GAP)
        if not x then return end

        -- Their still-visible speech balloon reaches down to roughly the same
        -- height the dots would spawn at; if one's up, push the dots above it
        -- instead of letting them land inside its bottom edge.
        local balloon = liveBalloons[username]
        if balloon then
            y = math.min(y, balloon:getY() - DOT_PILL_H - 6)
        end

        local canvas = getCanvas()
        M.fill(canvas, x, y, DOT_PILL_W, DOT_PILL_H, "chip", "window", 0.80 * alpha)

        local firstX = x + (DOT_PILL_W - ((DOT_COUNT - 1) * DOT_GAP + DOT_SIZE)) / 2
        local midY   = y + (DOT_PILL_H - DOT_SIZE) / 2
        local dc = M.THEME.text
        for i = 1, DOT_COUNT do
            local wave = 0.5 + 0.5 * math.sin((now / 220) - i * 0.9)
            canvas:drawRect(firstX + (i - 1) * DOT_GAP, midY - 2 * wave, DOT_SIZE, DOT_SIZE,
                (0.35 + 0.65 * wave) * alpha, dc.r, dc.g, dc.b)
        end
    end)
end

-------------------------------------------------------------------------------
-- Per-frame entry point.
-------------------------------------------------------------------------------
function W.tick()
    if not getSpecificPlayer(0) then return end
    drawBalloons()
    pcall(drawTypingDots)
end

return RefugioZChat_WorldChat
