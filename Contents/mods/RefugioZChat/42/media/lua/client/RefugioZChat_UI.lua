--[[
    RefugioZChat_UI.lua

    Everything about the chat WINDOW itself: painting it in Refugio Z colours,
    a one-row strip of channel tabs, and handing each incoming message to the
    log for whichever tab(s) it belongs to. Vanilla's own ISChat keeps doing
    the actual networking (sending messages, PMs, slash commands); this file
    only changes what gets drawn and where a message ends up on screen.

    World-space stuff (speech bubbles, typing dots) lives in
    RefugioZChat_WorldChat.lua instead -- this file is strictly "the window".
--]]

require "ISUI/ISPanel"
require "RefugioZChat_Shared"
require "RefugioZChat_Log"

local M = RefugioZChat
local CHANNEL_BY_ID = {}
for _, c in ipairs(M.CHANNELS) do CHANNEL_BY_ID[c.id] = c end

local TITLE = "REFUGIO Z"
local TAB_ROW_H = 22
local TAB_PADX  = 10

-------------------------------------------------------------------------------
-- Tab strip. A tiny private widget -- five short labels never need more than
-- one row, so there's no wrap-onto-multiple-rows logic to maintain here.
-------------------------------------------------------------------------------
local TabStrip = ISPanel:derive("RZTabStrip")

function TabStrip:new(x, y, w)
    local o = ISPanel.new(self, x, y, w, TAB_ROW_H)
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor     = { r = 0, g = 0, b = 0, a = 0 }
    o.entries  = {}    -- { id, label, x, w }
    o.selected = nil
    o.unread   = {}    -- id -> true
    return o
end

function TabStrip:layout(ids)
    local font = UIFont.Small
    local tm = getTextManager()
    local x = 4
    self.entries = {}
    for _, id in ipairs(ids) do
        local c = CHANNEL_BY_ID[id]
        local w = tm:MeasureStringX(font, c.label) + TAB_PADX * 2
        self.entries[#self.entries + 1] = { id = id, label = c.label, x = x, w = w }
        x = x + w + 2
    end
end

function TabStrip:select(id)
    self.selected = id
    self.unread[id] = nil
end

function TabStrip:markUnread(id)
    if id ~= self.selected then self.unread[id] = true end
end

function TabStrip:prerender()
    ISPanel.prerender(self)
    local pulse = 0.4 + 0.16 * math.sin(getTimestampMs() / 380)
    for _, e in ipairs(self.entries) do
        local isActive = (e.id == self.selected)
        if isActive then
            local tb = M.THEME.titlebar
            self:drawRect(e.x, 0, e.w, TAB_ROW_H, 1.0, tb.r, tb.g, tb.b)
        elseif self.unread[e.id] then
            local ac = M.THEME.accent
            self:drawRect(e.x, 0, e.w, TAB_ROW_H, pulse, ac.r, ac.g, ac.b)
        end
        local c = isActive and M.THEME.cream or M.THEME.dim
        self:drawTextCentre(e.label, e.x + e.w / 2, (TAB_ROW_H - getTextManager():getFontHeight(UIFont.Small)) / 2,
            c.r, c.g, c.b, 1.0, UIFont.Small)
        if isActive then
            local a = M.THEME.accent
            self:drawRect(e.x, TAB_ROW_H - 2, e.w, 2, 1.0, a.r, a.g, a.b)
        end
    end
end

function TabStrip:onMouseDown(x, y)
    for _, e in ipairs(self.entries) do
        if x >= e.x and x < e.x + e.w then
            if self.onPick then self.onPick(e.id) end
            return true
        end
    end
    return false
end

-------------------------------------------------------------------------------
-- The chat controller: one Log per visible channel, a TabStrip to switch
-- between them, and the routing that decides which channel(s) a message
-- belongs to.
-------------------------------------------------------------------------------
local Chat = { logs = {}, order = {}, current = nil, strip = nil, ready = false, staff = false }
RefugioZChat_UI = Chat

local function win() return ISChat.instance end

local function openChannel(def)
    if Chat.logs[def.id] then return end
    local c = win()
    local log = RefugioZChat_Log:new(2, 0, c:getWidth() - 4, 100)
    log:initialise()
    log:instantiate()
    log:setVisible(false)
    log.channelLabel = def.label
    c:addChild(log)
    Chat.logs[def.id] = log
    table.insert(Chat.order, def.id)
    if not Chat.current then Chat.current = def.id end
end

function Chat:build(c)
    self.logs, self.order, self.current = {}, {}, nil
    self.staff = M.hasChatAdmin(getPlayer())

    for _, def in ipairs(M.CHANNELS) do
        if (not def.staffOnly) or self.staff then openChannel(def) end
    end

    self.strip = TabStrip:new(0, c:titleBarHeight(), c:getWidth())
    self.strip:initialise()
    self.strip:instantiate()
    self.strip:layout(self.order)
    self.strip:select(self.current)
    self.strip.onPick = function(id) Chat:pick(id) end
    c:addChild(self.strip)

    self.ready = true
end

-- Point the text entry at whatever vanilla stream this channel sends through.
local function activateStream(streamName)
    local c = win()
    local target
    for _, s in ipairs(ISChat.allChatStreams or {}) do
        if s.name == streamName then target = s; break end
    end
    if not target then return end
    c.currentTabID = target.tabID
    if c.tabs then
        for _, vtab in ipairs(c.tabs) do
            if vtab.tabID == target.tabID - 1 and vtab.chatStreams then
                for idx, s in ipairs(vtab.chatStreams) do
                    if s.name == streamName then
                        c.chatText, vtab.streamID, vtab.lastChatCommand = vtab, idx, target.command
                        break
                    end
                end
                break
            end
        end
    end
    if c.textEntry then
        local cur = c.textEntry:getText() or ""
        if cur == "" or cur:sub(1, 1) == "/" then c.textEntry:setText(target.command) end
    end
end

function Chat:pick(id)
    if not self.logs[id] then return end
    self.current = id
    if self.strip then self.strip:select(id) end
    local def = CHANNEL_BY_ID[id]
    if def and def.sendAs then activateStream(def.sendAs) end
end

function Chat:next()
    local n = #self.order
    if n == 0 then return end
    local at = 1
    for i, id in ipairs(self.order) do if id == self.current then at = i; break end end
    self:pick(self.order[(at % n) + 1])
end

local function deliver(id, message)
    local log = Chat.logs[id]
    if not log then return end
    log:addMessage(message, CHANNEL_BY_ID[id] and CHANNEL_BY_ID[id].sendAs)
    if Chat.strip then Chat.strip:markUnread(id) end
end

-- Work out which tab(s) a ChatMessage belongs on and hand it to each.
function Chat:route(message)
    if not self.ready then return end

    local speaker = nil
    if message.getAuthor then pcall(function() speaker = message:getAuthor() end) end
    if speaker and M.onMessageFrom then pcall(function() M.onMessageFrom(speaker) end) end

    local streamName
    pcall(function()
        local c = message.getChat and message:getChat()
        if c and c:getType() ~= nil then streamName = tostring(c:getType()) end
    end)

    if streamName == "server" then deliver("geral", message); return end

    local hit, keepFromGeral = {}, false
    for _, def in ipairs(M.CHANNELS) do
        if def.id ~= "geral" and def.match and streamName and def.match[streamName] then
            if def.staffOnly and not self.staff then return end
            hit[#hit + 1] = def
            if def.hideFromGeral then keepFromGeral = true end
        end
    end

    if not keepFromGeral then deliver("geral", message) end
    for _, def in ipairs(hit) do deliver(def.id, message) end
end

-- Say/yell lines get a bubble instead of the vanilla plain-text overhead.
function Chat:handleSpeech(message)
    if not M.bubblesOn() then return end
    if not message or not message.setOverHeadSpeech then return end

    local streamName, speaker, body
    pcall(function()
        local c = message.getChat and message:getChat()
        if c then streamName = tostring(c:getType()) end
        speaker = message.getAuthor and message:getAuthor()
        body    = message.getText and message:getText()
    end)
    if streamName ~= "say" and streamName ~= "shout" then return end
    if not speaker or speaker == "" or not body or body == "" then return end

    local target
    pcall(function()
        local me = getSpecificPlayer(0)
        target = (me and me:getUsername() == speaker) and me or getPlayerFromUsername(speaker)
    end)
    pcall(function() message:setOverHeadSpeech(false) end)
    if target and RefugioZChat_WorldChat then
        pcall(function() RefugioZChat_WorldChat.speak(target, body) end)
    end
end

function Chat:paint(c)
    if c.chatText then c.chatText:setVisible(false) end
    if c.panel    then c.panel:setVisible(false) end

    if RefugioZChat_WorldChat then pcall(RefugioZChat_WorldChat.tick) end
    if not self.strip then return end

    local th = c:titleBarHeight()
    self.strip:setVisible(#self.order > 1)
    self.strip:setX(0); self.strip:setY(th); self.strip:setWidth(c:getWidth())
    local barH = self.strip:isVisible() and TAB_ROW_H or 0

    local top    = th + barH
    local bottom = (c.textEntry and c.textEntry:getY()) or (c:getHeight() - 24)
    local logH   = math.max(20, bottom - top - 2)

    for _, id in ipairs(self.order) do
        local log = self.logs[id]
        local active = (id == self.current)
        log:setVisible(active)
        if active then
            log:setX(2); log:setY(top); log:setWidth(c:getWidth() - 4); log:setHeight(logH)
        end
    end
end

-------------------------------------------------------------------------------
-- ISChat hooks
-------------------------------------------------------------------------------
local origCreate = ISChat.createChildren
function ISChat:createChildren()
    origCreate(self)
    self.backgroundColor = { r = M.THEME.bg.r, g = M.THEME.bg.g, b = M.THEME.bg.b, a = M.THEME.bg.a }
    self.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    if self.widgetTextureColor then self.widgetTextureColor.a = 0 end
    if self.textEntry then
        self.textEntry.backgroundColor = { r = M.THEME.bg.r, g = M.THEME.bg.g, b = M.THEME.bg.b, a = 0.65 }
        self.textEntry.borderColor     = { r = M.THEME.accent.r, g = M.THEME.accent.g, b = M.THEME.accent.b, a = 0.55 }
    end
    Chat:build(self)
end

function ISChat:prerender()
    ISChat.instance = self
    self:setDrawFrame(true)
    if not ISChat.focused then self.fade:update() end
    self:makeFade(self.fade:fraction())

    local w, h  = self:getWidth(), self:getHeight()
    local th    = self:titleBarHeight()
    local alpha = self:calcAlpha(ISChat.minControlOpaque, ISChat.maxGeneralOpaque, self.fade:fraction())

    self:drawRect(0, th, w, h - th, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
    local tb = M.THEME.titlebar
    self:drawRect(0, 0, w, th, alpha, tb.r, tb.g, tb.b)
    self:drawRect(0, th - 1, w, 2, alpha, M.THEME.accent.r, M.THEME.accent.g, M.THEME.accent.b)
    local cr = M.THEME.cream
    self:drawTextCentre(TITLE, w / 2, 1, cr.r, cr.g, cr.b, alpha, self.titleBarFont)

    Chat:paint(self)
end

local origAddLine = ISChat.addLineInChat
ISChat.addLineInChat = function(message, tabID)
    if message and Chat.ready then
        pcall(function() Chat:route(message) end)
        pcall(function() Chat:handleSpeech(message) end)
    end
    if origAddLine then return origAddLine(message, tabID) end
end

-- Tab key cycles channels while the box is closed; vanilla keeps it while typing.
Events.OnKeyPressed.Add(function(key)
    if not Chat.ready or ISChat.focused then return end
    if ISChat.instance and getCore():isKey("Switch chat stream", key) then Chat:next() end
end)

-- Vanilla's own tab-cycle on that same key fights ours, so trim it to just the
-- chat-focus key here.
ISChat.onToggleChatBox = function(key)
    if ISChat.instance and getCore():isKey("Toggle chat", key) then ISChat.instance:focus() end
end
