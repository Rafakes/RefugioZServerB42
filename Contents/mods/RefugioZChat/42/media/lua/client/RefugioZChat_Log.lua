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
require "RefugioZChat_Style"

local M = RefugioZChat
RefugioZChat_Log = ISScrollingListBox:derive("RefugioZChat_Log")

local PAD_X, PAD_Y = 6, 3
local MAX_KEPT     = 60

-- Maps ISChat's gear-menu font choice onto the enum values it actually reads
-- from. Falls back to Medium so a bad/unset value never wedges the font.
local FONT_BY_SIZE = { small = UIFont.Small, medium = UIFont.Medium, large = UIFont.Large }

function RefugioZChat_Log:new(x, y, w, h)
    local o = ISScrollingListBox.new(self, x, y, w, h)
    o.font = UIFont.Medium
    o.drawBorder = false
    o.backgroundColor         = { r = 0, g = 0, b = 0, a = 0 }
    o.selectionColor          = { r = 0, g = 0, b = 0, a = 0 }
    o.mouseOverHighlightColor = { r = 1, g = 1, b = 1, a = 0.03 }
    o.lineHgt = getTextManager():getFontFromEnum(o.font):getLineHeight()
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
    local sig = tostring(fontKey) .. tostring(showTimestamp) .. tostring(showTitle) .. M.prefixSig()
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
-- The game's MeasureStringX ignores trailing spaces, so "[TAG] " measures as
-- "[TAG]" and the next piece would touch it. Count those spaces by hand.
local spaceW = {}
local function spaceWidth(font)
    if not spaceW[font] then
        local tm = getTextManager()
        spaceW[font] = math.max(1, tm:MeasureStringX(font, "x x") - tm:MeasureStringX(font, "xx"))
    end
    return spaceW[font]
end
local function textW(font, s)
    local tm = getTextManager()
    local body = s:gsub(" +$", "")
    local n = #s - #body
    if n == 0 then return tm:MeasureStringX(font, s) end
    return (body ~= "" and tm:MeasureStringX(font, body) or 0) + n * spaceWidth(font)
end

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

-- "[12:34][Local]Author: " -- timestamp and channel tag are opt-in via the
-- gear menu, author only shows up when the message itself carries one.
-- The prefix is a list of coloured segments: "[time]" "[tag]" in grey, the
-- server tags ("[Staff] ", "[TAG] ", "#2 ") in their colours, the author in
-- the player's colour, then ": ". Also returns where the author's name
-- starts inside the joined prefix (0 = none).
local function buildPrefix(self, rec)
    local segs = {}
    if self.showTimestamp and rec.time then segs[#segs + 1] = { "[" .. rec.time .. "]", "label" } end
    if self.showTitle and rec.label then segs[#segs + 1] = { "[" .. rec.label .. "]", "label" } end
    local author = rec.author ~= "" and rec.author or nil
    if author then
        local tags = M.tagSegments(author)
        if #tags > 0 and #segs > 0 then segs[#segs + 1] = { " ", "label" } end
        for _, t in ipairs(tags) do
            local seg = { t[1], t[2] }
            if t.rank then
                -- Trophy picture as tall as the text. The row keeps its room
                -- with placeholder "#" (never drawn; spaces would be squeezed
                -- by the word wrap) so wrapping and the name's click area work.
                local size = getTextManager():getFontHeight(self.font)
                local tex = M.rankTexture(t.rank, size)
                if tex then
                    local hashW = math.max(1, getTextManager():MeasureStringX(self.font, "#"))
                    seg.icon, seg.size = tex, size
                    seg[1] = string.rep("#", math.ceil(size / hashW)) .. " "
                end
            end
            segs[#segs + 1] = seg
        end
    end
    local prefix, authorAt = "", 0
    for _, seg in ipairs(segs) do prefix = prefix .. seg[1] end
    if author then
        authorAt = #prefix + 1
        segs[#segs + 1] = { author, "author" }
        prefix = prefix .. author
    end
    if prefix ~= "" then
        segs[#segs + 1] = { ": ", "label" }
        prefix = prefix .. ": "
    end
    return prefix, authorAt, segs
end

function RefugioZChat_Log:layoutRow(item, rec)
    local maxW = self:contentWidth()
    local prefix, authorAt, segs = buildPrefix(self, rec)
    item._prefixLen = #prefix
    item._authorAt  = authorAt
    item._segs      = segs
    item._lines      = wrapRow(self.font, prefix .. (rec.body or ""), maxW)
    item._h          = #item._lines * self.lineHgt + PAD_Y * 2
    item.height      = item._h   -- rowAt/topOfItem read this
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

    if rec.unreadFrom and M.unreadLineOn() then   -- "new from here" marker
        M.fill(self, 0, y, self.width, 1, "chip", "accent")
    end
    if rec.mention and M.mentionOn() then
        M.fill(self, 3, y, self.width - 3, h, "chip", "hover")
    end
    local spine = rec.channel and M.CHANNEL_COLOR[rec.channel]
    if spine then self:drawRect(0, y, 3, h, 0.85, spine.r, spine.g, spine.b) end

    -- Always the theme's text colour: the game's own per-channel colours
    -- (dark purple for whispers, etc.) are unreadable on this background.
    -- The channel shows in the spine and the [Channel] tag.
    local bodyColor = M.THEME.text
    local ty = y + PAD_Y
    for i, line in ipairs(item._lines) do
        if i == 1 and item._prefixLen > 0 and item._prefixLen <= #line then
            local prefixPart = line:sub(1, item._prefixLen)
            local restPart    = line:sub(item._prefixLen + 1)
            local restX = self:drawPrefix(item._segs, rec.author, ty)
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

local GLOW = {
    { -1, 0, 0.32 }, { 1, 0, 0.32 }, { 0, -1, 0.32 }, { 0, 1, 0.32 },
    { -1, -1, 0.14 }, { 1, -1, 0.14 }, { -1, 1, 0.14 }, { 1, 1, 0.14 },
}

-- Draws the prefix segments; returns the x where the message body starts.
function RefugioZChat_Log:drawPrefix(segs, author, ty)
    local x = PAD_X
    for _, seg in ipairs(segs or {}) do
        local c = seg[2]
        if c == "author" then c = M.nameColor(author)
        elseif c == "label" then c = M.THEME.label end
        if seg.icon then
            local fontH = getTextManager():getFontHeight(self.font)
            self:drawTextureScaled(seg.icon, x, ty + math.floor((fontH - seg.size) / 2), seg.size, seg.size, 1, 1, 1, 1)
        else
            if seg[2] == "author" and M.prizeColor(author) then
                -- neon: a soft halo of the same colour around a prize name
                for _, o in ipairs(GLOW) do
                    self:drawText(seg[1], x + o[1], ty + o[2], c.r, c.g, c.b, o[3], self.font)
                end
            end
            self:drawText(seg[1], x, ty, c.r, c.g, c.b, 1.0, self.font)
        end
        x = x + textW(self.font, seg[1])
    end
    return x
end

-- Called every frame by the window with whether this log is the tab on
-- screen. Leaving a tab clears its "new from here" line.
function RefugioZChat_Log:setActive(on)
    if self.active and not on and self.unreadRec then
        self.unreadRec.unreadFrom = nil
        self.unreadRec = nil
    end
    self.active = on
end

-- The author whose name is under (x, y), or nil. `nameOnly` limits the hit
-- to the name itself on the row's first line; otherwise the whole row counts.
function RefugioZChat_Log:authorAt(x, y, nameOnly)
    local row = self:rowAt(x, y)
    local item = self.items[row]
    local rec = item and item.item
    if not rec or not rec.author or not item._lines then return nil end
    if not nameOnly then return rec.author end
    local top = self:topOfItem(row) + PAD_Y
    if item._authorAt == 0 or y < top or y >= top + self.lineHgt then return nil end
    local line = item._lines[1] or ""
    if item._prefixLen > #line then return nil end
    local x0 = PAD_X + textW(self.font, line:sub(1, item._authorAt - 1))
    local x1 = x0 + textW(self.font, rec.author)
    if x >= x0 and x < x1 then return rec.author end
    return nil
end

-- Left click on a name or right click anywhere on a player's line: menu.
function RefugioZChat_Log:onMouseDown(x, y)
    local who = self:authorAt(x, y, true)
    if who and M.onNameClicked then M.onNameClicked(who) end
    return true
end

function RefugioZChat_Log:onRightMouseUp(x, y)
    local who = self:authorAt(x, y, false)
    if who and M.onNameClicked then M.onNameClicked(who) end
    return true
end

-- `channel` is the vanilla ChatType the message came from, not the tab showing it.
function RefugioZChat_Log:addMessage(msg, channel, mention)
    local author, body, showAuthor = nil, "", false
    if msg.getAuthor    then pcall(function() author = msg:getAuthor() end) end
    if msg.getText      then pcall(function() body = msg:getText() or "" end) end
    if msg.isShowAuthor then pcall(function() showAuthor = msg:isShowAuthor() and true or false end) end

    local rec = {
        author  = (showAuthor and author ~= "") and author or nil,
        body    = body:gsub("<[Ll][Ii][Nn][Ee]>", " "),
        channel = channel,
        label   = channel and M.streamLabel(channel) or nil,
        mention = mention or nil,
    }
    -- First message that lands while the tab is not on screen: the line goes above it.
    if not self.active and not self.unreadRec and #self.items > 0 then
        rec.unreadFrom = true
        self.unreadRec = rec
    end
    if msg.getDatetimeStr then pcall(function() rec.time = msg:getDatetimeStr() end) end

    local me = getSpecificPlayer(0)
    local mine = me and author and me:getUsername() == author
    local wasPinned = self:pinnedToBottom()

    self:addItem("", rec)
    while #self.items > MAX_KEPT do
        if self.items[1].item == self.unreadRec then self.unreadRec = nil end
        self:removeItemByIndex(1)
    end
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
