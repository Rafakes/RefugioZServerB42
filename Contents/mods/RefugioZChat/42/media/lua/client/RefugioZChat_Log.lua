--[[
    RefugioZChat_Log.lua

    A scrolling list of chat lines for one channel tab. Built on
    ISScrollingListBox so scrolling/clipping/the scrollbar are the engine's
    problem, not ours; we only supply row height and row drawing.

    Each row wraps to plain text lines ("[time][Title]Author: message body...");
    only that prefix on the first line gets a different colour, so there's no
    need to track colour per word -- just where the prefix ends.
--]]

require "ISUI/ISScrollingListBox"
require "RefugioZChat_Shared"

local M = RefugioZChat
RefugioZChat_Log = ISScrollingListBox:derive("RefugioZChat_Log")

local PAD_X, PAD_Y = 6, 3
local MAX_KEPT     = 60

-- Maps ISChat's gear-menu font choice onto the enum values it actually reads
-- from. Falls back to Medium so a bad/unset value never wedges the font.
local FONT_BY_SIZE = { small = UIFont.Small, medium = UIFont.Medium, large = UIFont.Large }

local SPINE_COLOR = {
    say = { r = 0.90, g = 0.87, b = 0.80 },  shout     = M.THEME.blood,
    radio = { r = 0.45, g = 0.65, b = 0.55 }, general   = M.THEME.accent,
    faction = { r = 0.72, g = 0.60, b = 0.30 }, safehouse = { r = 0.55, g = 0.65, b = 0.85 },
    admin = M.THEME.blood,
    whisper = { r = 0.65, g = 0.50, b = 0.75 },
}

function RefugioZChat_Log:new(x, y, w, h)
    local o = ISScrollingListBox.new(self, x, y, w, h)
    o.font = UIFont.Medium
    o.drawBorder = false
    o.backgroundColor         = { r = 0, g = 0, b = 0, a = 0 }
    o.selectionColor          = { r = 0, g = 0, b = 0, a = 0 }
    o.mouseOverHighlightColor = { r = 1, g = 1, b = 1, a = 0.03 }
    o.lineHgt = getTextManager():getFontFromEnum(o.font):getLineHeight()
    o.channelLabel = nil   -- set by the caller right after :new(); used for the [Title] tag
    o._sig = nil           -- last-seen (font, timestamp, title) signature from ISChat.instance
    o._layoutGen = 0       -- bumped whenever that signature changes, forcing every row to re-wrap
    return o
end

-- Pulls the gear-menu's current font/timestamp/title choices from the vanilla
-- chat window. RefugioZChat draws its own rows instead of ISChat's, so those
-- options do nothing unless we read them here ourselves and react to changes.
function RefugioZChat_Log:syncDisplaySettings()
    local c = ISChat.instance
    local fontKey = (c and c.chatFont) or "medium"
    local showTimestamp = c and c.showTimestamp or false
    local showTitle = c and c.showTitle or false
    local sig = tostring(fontKey) .. tostring(showTimestamp) .. tostring(showTitle)
    if sig == self._sig then return end
    self._sig = sig
    self.showTimestamp, self.showTitle = showTimestamp, showTitle
    local font = FONT_BY_SIZE[fontKey] or UIFont.Medium
    if font ~= self.font then
        self.font = font
        self.lineHgt = getTextManager():getFontFromEnum(self.font):getLineHeight()
    end
    self._layoutGen = self._layoutGen + 1
end

function RefugioZChat_Log:contentWidth()
    local sb = (self.vscroll and self:isVScrollBarVisible()) and self.vscroll:getWidth() or 0
    return math.max(20, self.width - PAD_X * 2 - sb)
end

-- Greedy word-wrap of "Author: body" into plain lines. Returns the lines and
-- how many characters of line 1 are the author prefix (drawn in a different
-- colour by doDrawItem).
local function wrapRow(font, fullText, maxW)
    local tm = getTextManager()
    local lines, cur = {}, ""
    for word in fullText:gmatch("%S+") do
        local candidate = (cur == "") and word or (cur .. " " .. word)
        if cur ~= "" and tm:MeasureStringX(font, candidate) > maxW then
            lines[#lines + 1] = cur
            cur = word
        else
            cur = candidate
        end
    end
    lines[#lines + 1] = (cur ~= "" and cur) or " "
    return lines
end

-- "[12:34][Geral]Author: " -- timestamp and channel tag are opt-in via the
-- gear menu, author only shows up when the message itself carries one.
local function buildPrefix(self, rec)
    local prefix = ""
    if self.showTimestamp and rec.time then prefix = prefix .. "[" .. rec.time .. "]" end
    if self.showTitle and self.channelLabel then prefix = prefix .. "[" .. self.channelLabel .. "]" end
    if rec.author and rec.author ~= "" then prefix = prefix .. rec.author end
    if prefix ~= "" then prefix = prefix .. ": " end
    return prefix
end

function RefugioZChat_Log:layoutRow(item, rec)
    local maxW = self:contentWidth()
    local prefix = buildPrefix(self, rec)
    item._prefixLen = #prefix
    item._lines      = wrapRow(self.font, prefix .. (rec.body or ""), maxW)
    item._h          = #item._lines * self.lineHgt + PAD_Y * 2
    item._layoutW    = maxW
    item._layoutGen  = self._layoutGen
end

function RefugioZChat_Log:doDrawItem(y, item, alt)
    local rec = item.item
    if not item._lines or item._layoutW ~= self:contentWidth() or item._layoutGen ~= self._layoutGen then
        self:layoutRow(item, rec)
    end
    local h  = item._h
    local vy = y + self:getYScroll()
    if vy + h < 0 or vy >= self.height then return y + h end

    local spine = rec.channel and SPINE_COLOR[rec.channel]
    if spine then self:drawRect(0, y, 3, h, 0.85, spine.r, spine.g, spine.b) end

    local bodyColor = rec.color or M.THEME.text
    local ty = y + PAD_Y
    for i, line in ipairs(item._lines) do
        if i == 1 and item._prefixLen > 0 and item._prefixLen <= #line then
            local prefixPart = line:sub(1, item._prefixLen)
            local restPart    = line:sub(item._prefixLen + 1)
            self:drawText(prefixPart, PAD_X, ty, M.THEME.accent.r, M.THEME.accent.g, M.THEME.accent.b, 1.0, self.font)
            local restX = PAD_X + getTextManager():MeasureStringX(self.font, prefixPart)
            self:drawText(restPart, restX, ty, bodyColor.r, bodyColor.g, bodyColor.b, 1.0, self.font)
        else
            self:drawText(line, PAD_X, ty, bodyColor.r, bodyColor.g, bodyColor.b, 1.0, self.font)
        end
        ty = ty + self.lineHgt
    end
    return y + h
end

local FOLLOW_SLACK = 8
function RefugioZChat_Log:pinnedToBottom()
    if self.height <= 0 then return true end
    local overflow = self:getScrollHeight() - self.height
    if overflow <= 0 then return true end
    return (-self:getYScroll()) >= (overflow - FOLLOW_SLACK)
end

function RefugioZChat_Log:addMessage(msg, channel)
    local author, body, showAuthor = nil, "", false
    if msg.getAuthor    then pcall(function() author = msg:getAuthor() end) end
    if msg.getText      then pcall(function() body = msg:getText() or "" end) end
    if msg.isShowAuthor then pcall(function() showAuthor = msg:isShowAuthor() and true or false end) end

    local rec = {
        author  = (showAuthor and author ~= "") and author or nil,
        body    = body:gsub("<[Ll][Ii][Nn][Ee]>", " "),
        channel = channel,
    }
    if msg.getDatetimeStr then pcall(function() rec.time = msg:getDatetimeStr() end) end
    if msg.getTextColor then
        pcall(function()
            local col = msg:getTextColor()
            if col then rec.color = { r = col:getR(), g = col:getG(), b = col:getB() } end
        end)
    end

    local me = getSpecificPlayer(0)
    local mine = me and author and me:getUsername() == author
    local wasPinned = self:pinnedToBottom()

    self:addItem("", rec)
    while #self.items > MAX_KEPT do self:removeItemByIndex(1) end
    if mine or wasPinned then self._pinToBottom = true end
end

function RefugioZChat_Log:prerender()
    self:syncDisplaySettings()
    ISScrollingListBox.prerender(self)
    if self._pinToBottom then
        self:setYScroll(-math.max(0, self:getScrollHeight() - self.height))
        self._pinToBottom = false
    end
end

return RefugioZChat_Log
