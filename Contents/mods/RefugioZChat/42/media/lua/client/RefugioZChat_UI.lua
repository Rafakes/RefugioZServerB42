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
require "ISUI/ISContextMenu"
require "RefugioZChat_Style"
require "RefugioZChat_Log"

local M = RefugioZChat
local CHANNEL_BY_ID = {}
for _, c in ipairs(M.CHANNELS) do CHANNEL_BY_ID[c.id] = c end

-- Row height follows the player's font size, on the kit's 4 px grid.
local FONT_H    = getTextManager():getFontHeight(UIFont.Small)
local TAB_ROW_H = math.max(24, math.ceil((FONT_H + 6) / 4) * 4)
local TAB_PADX  = 8
local TAB_GAP   = 2
local UNREAD_DOT = 5

-------------------------------------------------------------------------------
-- Tab strip. A tiny private widget: one row, and when the window is too narrow
-- for every label the tabs shrink together and the text is cut with "...".
-------------------------------------------------------------------------------
local TabStrip = ISPanel:derive("RZTabStrip")

function TabStrip:new(x, y, w)
    local o = ISPanel.new(self, x, y, w, TAB_ROW_H)
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor     = { r = 0, g = 0, b = 0, a = 0 }
    o.ids      = {}
    o.entries  = {}    -- { id, label, x, w }
    o.selected = nil
    o.unread   = {}    -- id -> true, or "mention" when a line there names you
    o.alpha    = 1     -- follows the chat window's own fade
    return o
end

function TabStrip:layout(ids)
    self.ids = ids or self.ids
    self.layoutW = self.width
    local tm = getTextManager()
    local natural, total = {}, 0
    for i, id in ipairs(self.ids) do
        local label = M.channelLabel(CHANNEL_BY_ID[id])
        natural[i] = { id = id, label = label, w = tm:MeasureStringX(UIFont.Small, label) + TAB_PADX * 2 }
        total = total + natural[i].w
    end
    local room  = self.width - 8 - TAB_GAP * (#natural - 1)
    local scale = (total > room and total > 0) and math.max(0, room / total) or 1
    local x = 4
    self.entries = {}
    for i, e in ipairs(natural) do
        if scale < 1 then
            e.w = math.floor(e.w * scale)
            e.label = M.truncate(e.label, e.w - 6)
        end
        e.x = x
        self.entries[i] = e
        x = x + e.w + TAB_GAP
    end
end

function TabStrip:select(id)
    self.selected = id
    self.unread[id] = nil
end

function TabStrip:markUnread(id, mention)
    if id == self.selected then return end
    if mention then self.unread[id] = "mention"
    elseif not self.unread[id] then self.unread[id] = true end
end

function TabStrip:prerender()
    ISPanel.prerender(self)
    if self.layoutW ~= self.width then self:layout() end
    local over = self:isMouseOver() and self:getMouseX() or -1
    for _, e in ipairs(self.entries) do
        local isActive = (e.id == self.selected)
        local unread   = self.unread[e.id]
        if isActive then
            M.fill(self, e.x, 0, e.w, TAB_ROW_H, "top8", "card", self.alpha)
            M.fill(self, e.x, TAB_ROW_H - 2, e.w, 2, "top8", "accent", self.alpha)
        elseif over >= e.x and over < e.x + e.w then
            M.fill(self, e.x, 0, e.w, TAB_ROW_H, "top8", "hover", self.alpha)
        end
        local c = (isActive or unread) and M.THEME.text or M.THEME.label
        self:drawTextCentre(e.label, e.x + e.w / 2, math.floor((TAB_ROW_H - FONT_H) / 2),
            c.r, c.g, c.b, 1.0, UIFont.Small)
        if unread and not isActive then
            local big = (unread == "mention") and 3 or 0   -- mention: bigger, brighter dot
            local d = UNREAD_DOT + big
            M.fill(self, e.x + e.w - d - 1, 3, d, d, "chip", big > 0 and "accentHot" or "accent")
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

-- Tabs the player has not hidden in the options, in order.
function Chat:visibleTabs()
    local ids = {}
    for _, id in ipairs(self.order) do
        if M.tabShown(id) then ids[#ids + 1] = id end
    end
    return ids
end

function Chat:next()
    -- With the tabs off the view stays on Geral and only the stream being
    -- typed into advances (its /command shows up in the text entry). A
    -- hidden tab is skipped either way.
    local ids = self:visibleTabs()
    local n = #ids
    if n == 0 then return end
    local from = M.tabsOn() and self.current or self.sendTab or self.current
    local at = 1
    for i, id in ipairs(ids) do if id == from then at = i; break end end
    local id = ids[(at % n) + 1]
    if M.tabsOn() then self:pick(id); return end
    self.sendTab = id
    activateStream(CHANNEL_BY_ID[id].sendAs)
end

local function deliver(id, message, streamName, mention)
    local log = Chat.logs[id]
    if not log then return end
    log:addMessage(message, streamName, mention)
    if Chat.strip then Chat.strip:markUnread(id, mention) end
end

-- Vanilla only swaps a muted player's text inside its own addLineInChat, which
-- runs after us, so the check has to be made here as well.
local function isMuted(message)
    local muted = false
    pcall(function()
        local who = message:getAuthor()
        muted = who ~= nil and win().mutedUsers[who] == true
    end)
    return muted
end

-------------------------------------------------------------------------------
-- Muted players survive a relog: one username per line in a file of this
-- mod's own (Zomboid/Lua, or mod_storage/RefugioZChat on newer builds).
-------------------------------------------------------------------------------
local MUTED_FILE = "RefugioZChat_Muted.txt"

function Chat:saveMuted()
    if not M.saveMutedOn() then return end
    local c = win()
    if not c or not c.mutedUsers then return end
    pcall(function()
        local names = {}
        for name, on in pairs(c.mutedUsers) do
            if on then names[#names + 1] = name end
        end
        table.sort(names)
        local file = getFileWriter(MUTED_FILE, true, false)
        if not file then return end
        for _, name in ipairs(names) do file:write(name .. "\n") end
        file:close()
    end)
end

function Chat:loadMuted()
    if not M.saveMutedOn() then return end
    local c = win()
    if not c then return end
    c.mutedUsers = c.mutedUsers or {}
    pcall(function()
        local file = getFileReader(MUTED_FILE, false)
        if not file then return end
        while true do
            local line = file:readLine()
            if not line then break end
            line = line:match("^%s*(.-)%s*$")
            if line ~= "" then c.mutedUsers[line] = true end
        end
        file:close()
    end)
end

-------------------------------------------------------------------------------
-- Tags: the server pushes the list when it changes; ask once on arrival.
-------------------------------------------------------------------------------
function Chat:askTags()
    if self.askedTags then return end
    local me = getSpecificPlayer(0)
    if not me then return end
    self.askedTags = true
    pcall(function() sendClientCommand(me, M.MODID, M.NET_TAGS, {}) end)
end

Events.OnServerCommand.Add(function(module, command, args)
    if module == M.MODID and command == M.NET_TAGS and args then M.setTags(args.list) end
end)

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

    local body
    pcall(function() body = message:getText() end)
    local mention = M.isMention(speaker, body, streamName)
    if mention then M.beep() end

    if streamName == "server" then deliver("geral", message, streamName, mention); return end

    local hit = {}
    for _, def in ipairs(M.CHANNELS) do
        if def.id ~= "geral" and def.match and streamName and def.match[streamName] then
            if def.staffOnly and not self.staff then return end
            hit[#hit + 1] = def
        end
    end

    -- Geral shows it unless the player took that channel out of Geral (in
    -- the options) while its own tab is still there to show it.
    local toGeral = #hit == 0
    for _, def in ipairs(hit) do
        if M.inGeral(def.id) then toGeral = true end
    end
    if toGeral then deliver("geral", message, streamName, mention) end
    for _, def in ipairs(hit) do deliver(def.id, message, streamName, mention) end
end

-- Name menu: whisper (opens the box on the Whisper channel with the name
-- filled in) and the game's own mute toggle.
local function quoted(name)
    if name:find(" ", 1, true) then return '"' .. name .. '"' end
    return name
end

function Chat:whisper(name)
    local c = win()
    if not c then return end
    c:focus()
    if M.tabsOn() and self.logs.whisper then
        self:pick("whisper")
    else
        activateStream("whisper")
    end
    if c.textEntry then c.textEntry:setText("/whisper " .. quoted(name) .. " ") end
end

-- A menu opened from the chat can end up under the chat window: the click
-- that opened it also brings the chat to the front. For a couple of frames
-- after opening, put the menu (and any open submenu) back on top.
local menuOnTop = { menu = nil, frames = 0 }

local function raiseMenu(menu, depth)
    if not menu or depth > 4 or not menu:getIsVisible() then return end
    menu:bringToTop()
    if menu.subInstance then raiseMenu(menu.subInstance, depth + 1) end
end

local function keepMenuOnTop(menu)
    menuOnTop.menu, menuOnTop.frames = menu, 3
end

Events.OnPreUIDraw.Add(function()
    if menuOnTop.frames <= 0 then return end
    menuOnTop.frames = menuOnTop.frames - 1
    pcall(raiseMenu, menuOnTop.menu, 0)
    if menuOnTop.frames <= 0 then menuOnTop.menu = nil end
end)

function M.onNameClicked(name)
    local me = getSpecificPlayer(0)
    if not name or (me and me:getUsername() == name) then return end
    local c = win()
    if not c then return end
    local menu = ISContextMenu.get(0, getMouseX(), getMouseY())
    menu:addOption(getText("UI_RZChat_Whisper", name), nil, function() Chat:whisper(name) end)
    local muted = c.mutedUsers and c.mutedUsers[name]
    menu:addOption(getText(muted and "UI_Scoreboard_Unmute" or "UI_Scoreboard_Mute"), nil, function() c:mute(name) end)
    keepMenuOnTop(menu)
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
    if not speaker or speaker == "" or not body or body == "" then return end

    -- Radio: the game already writes the line over the radio itself. Our
    -- balloon goes over the speaker when they are close enough to see, and
    -- otherwise over you (you are the one holding the receiver).
    if streamName == "radio" then
        if not M.opt("bubble_radio") or not RefugioZChat_WorldChat then return end
        local me = getSpecificPlayer(0)
        if not me or me:getUsername() == speaker then return end
        local near = getPlayerFromUsername(speaker)
        local target = (near and RefugioZChat_WorldChat.visible(near)) and near or me
        pcall(function() RefugioZChat_WorldChat.speak(target, body, "radio", speaker) end)
        return
    end
    if streamName ~= "say" and streamName ~= "shout" then return end

    local target
    pcall(function()
        local me = getSpecificPlayer(0)
        target = (me and me:getUsername() == speaker) and me or getPlayerFromUsername(speaker)
    end)
    pcall(function() message:setOverHeadSpeech(false) end)
    if target and RefugioZChat_WorldChat then
        local kind = (streamName == "shout") and "shout" or "say"
        pcall(function() RefugioZChat_WorldChat.speak(target, body, kind, speaker) end)
    end
end

function Chat:paint(c)
    if c.chatText then c.chatText:setVisible(false) end
    if c.panel    then c.panel:setVisible(false) end

    if RefugioZChat_WorldChat then pcall(RefugioZChat_WorldChat.tick) end
    self:askTags()
    if not self.strip then return end

    local tabs = M.tabsOn()
    local ids = self:visibleTabs()
    local sig = table.concat(ids, ",")
    if sig ~= self.stripSig then
        self.stripSig = sig
        self.strip:layout(ids)
    end
    if tabs then
        self.sendTab = nil
    end
    if (not tabs or not M.tabShown(self.current)) and self.current ~= "geral" then
        self.sendTab, self.current = self.current, "geral"
        self.strip:select("geral")
    end

    local th = c:titleBarHeight()
    self.strip:setVisible(tabs and #ids > 1)
    self.strip:setX(0); self.strip:setY(th); self.strip:setWidth(c:getWidth())
    local barH = self.strip:isVisible() and TAB_ROW_H or 0

    local top    = th + barH
    local bottom = (c.textEntry and c.textEntry:getY()) or (c:getHeight() - 24)
    local logH   = math.max(20, bottom - top - 2)

    for _, id in ipairs(self.order) do
        local log = self.logs[id]
        local active = (id == self.current)
        log:setVisible(active)
        log:setActive(active)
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
    local bg, field, edge = M.THEME.window, M.THEME.content, M.THEME.border
    self.backgroundColor = { r = bg.r, g = bg.g, b = bg.b, a = bg.a }
    self.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    if self.widgetTextureColor then self.widgetTextureColor.a = 0 end
    if self.textEntry then
        self.textEntry.backgroundColor = { r = field.r, g = field.g, b = field.b, a = field.a }
        self.textEntry.borderColor     = { r = edge.r, g = edge.g, b = edge.b, a = 0.9 }
    end
    Chat:build(self)
    Chat:loadMuted()
end

-- Every mute/unmute (our name menu, the scoreboard...) goes through here.
-- Gear menu: "Customize chat", the same options as the Mods tab, grouped by
-- section. A change is saved at once and works like pressing Apply there.
local function optLabel(k) return getText("UI_RZChat_Opt_" .. k) end

local function addTip(option, k)
    if not ISToolTip then return end
    local tipKey = "UI_RZChat_Opt_" .. k .. "_tip"
    local text = getText(tipKey)
    if not text or text == tipKey or text == "" then return end
    local tip = ISToolTip:new()
    tip:initialise()
    tip:setVisible(false)
    tip.description = text
    option.toolTip = tip
end

local function sliderSteps(item)
    local step = math.max(item.step, 10)
    local out, v = {}, item.min
    while v < item.max do out[#out + 1] = v; v = v + step end
    out[#out + 1] = item.max
    return out
end

local function askText(item)
    local cur = tostring(M.opt(item.k) or "")
    local w, h = 360, 180
    local box = ISTextBox:new((getCore():getScreenWidth() - w) / 2, (getCore():getScreenHeight() - h) / 2, w, h,
        optLabel(item.k), cur, nil, function(_, button)
            if button and button.internal == "OK" then M.setOpt(item.k, button.parent.entry:getText() or "") end
        end, 0)
    box:initialise()
    box:addToUIManager()
end

local function addItem(menu, item)
    local k = item.k
    if item.kind == "tick" then
        local o = menu:addOption(optLabel(k), nil, function() M.setOpt(k, not (M.opt(k) == true)) end)
        menu:setOptionChecked(o, M.opt(k) == true)
        addTip(o, k)
    elseif item.kind == "combo" or item.kind == "slider" then
        local head = menu:addOption(optLabel(k), nil)
        addTip(head, k)
        local sub = menu:getNew(menu)
        menu:addSubMenu(head, sub)
        local cur = tonumber(M.opt(k))
        if item.kind == "combo" then
            for i, name in ipairs(item.items) do
                local o = sub:addOption(getText("UI_RZChat_Opt_" .. k .. "_" .. name), nil, function() M.setOpt(k, i) end)
                sub:setOptionChecked(o, cur == i)
            end
        else
            for _, v in ipairs(sliderSteps(item)) do
                local o = sub:addOption(tostring(v) .. item.unit, nil, function() M.setOpt(k, v) end)
                sub:setOptionChecked(o, cur == v)
            end
        end
    elseif item.kind == "text" then
        local o = menu:addOption(optLabel(k) .. "...", nil, function() askText(item) end)
        addTip(o, k)
    end
end

function M.addCustomizeMenu(menu)
    if not menu or not M.LAYOUT or #M.LAYOUT == 0 then return end
    local root = menu:addOption(getText("UI_RZChat_Menu_Customize"), nil)
    local sections = menu:getNew(menu)
    menu:addSubMenu(root, sections)
    for _, sec in ipairs(M.LAYOUT) do
        local head = sections:addOption(getText("UI_RZChat_Sec_" .. sec.id), nil)
        local items = sections:getNew(sections)
        sections:addSubMenu(head, items)
        for _, item in ipairs(sec.items) do addItem(items, item) end
    end
end

local origGear = ISChat.onGearButtonClick
function ISChat:onGearButtonClick(...)
    -- Our entry is added even if the game's part fails (another mod), then
    -- that error is raised as before.
    local ok, err = pcall(origGear, self, ...)
    local menu = getPlayerContextMenu(0)
    pcall(M.addCustomizeMenu, menu)
    keepMenuOnTop(menu)
    if not ok then error(err, 0) end
end

local origMute = ISChat.mute
function ISChat:mute(username)
    origMute(self, username)
    Chat:saveMuted()
end

function ISChat:prerender()
    ISChat.instance = self
    self:setDrawFrame(true)
    if not ISChat.focused then self.fade:update() end
    self:makeFade(self.fade:fraction())

    local w, h  = self:getWidth(), self:getHeight()
    local th    = self:titleBarHeight()
    local alpha = self:calcAlpha(ISChat.minControlOpaque, ISChat.maxGeneralOpaque, self.fade:fraction())

    -- backgroundColor.a comes from makeFade: the gear menu's opacity choice.
    M.fill(self, 0, th, w, h - th, "bot8", "window", self.backgroundColor.a)
    M.fill(self, 0, 0, w, th, "top8", "title", alpha)
    M.fill(self, 0, th - 2, w, 2, "top8", "accent", alpha)
    -- Slow mode: vanilla writes the countdown into self.title; show it, in
    -- the warning colour, instead of the server name.
    local slow = self.showSlowModeFeedback and self.title
    local tx = slow and M.THEME.warn or M.THEME.text
    self:drawTextCentre(slow or getText("UI_RZChat_Title"), w / 2, 1, tx.r, tx.g, tx.b, slow and 1 or alpha, self.titleBarFont)

    if self.textEntry then   -- red edge only while typing
        local edge, line = ISChat.focused and M.THEME.accent or M.THEME.border, self.textEntry.borderColor
        line.r, line.g, line.b = edge.r, edge.g, edge.b
    end
    if Chat.strip then Chat.strip.alpha = alpha end

    Chat:paint(self)
end

local origAddLine = ISChat.addLineInChat
ISChat.addLineInChat = function(message, tabID)
    if message and Chat.ready then
        if not isMuted(message) then
            pcall(function() Chat:route(message) end)
            pcall(function() Chat:handleSpeech(message) end)
        elseif M.onMessageFrom then
            pcall(function() M.onMessageFrom(message:getAuthor()) end)
        end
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
