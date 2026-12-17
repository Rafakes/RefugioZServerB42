require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISTickBox"
require "ISUI/ISButton"
require "ISUI/ISModalDialog"
require "ISUI/ISTextBox"

-- Lists every whitelist account (NetworkUser) grouped by SteamID.
-- Uses only vanilla network calls (requestUsers / getUsers / networkUserAction),
-- so the server still enforces ModifyNetworkUsers on every delete / password change.

RZ_AccountLookup = RZ_AccountLookup or {}

local Panel = ISCollapsableWindow:derive("RZ_AccountLookupPanel")
RZ_AccountLookup.Panel = Panel

local TM = getTextManager()
local FONT_HGT_SMALL = TM:getFontHeight(UIFont.Small)
local FONT_HGT_NEWSMALL = TM:getFontHeight(UIFont.NewSmall)

local function snap4(v)
    return math.ceil(v / 4) * 4
end

-- LAYOUT CONSTANTS -- change here and only here
Panel.PAD        = 16
Panel.GAP        = 8
Panel.BTN_H      = snap4(math.max(24, FONT_HGT_SMALL + 8))
Panel.ROW_H      = snap4(FONT_HGT_SMALL + 12)
Panel.CHECK      = 12
Panel.SCROLL_W   = 16
Panel.REFRESH_MS = 1500
Panel.STATUS_MS  = 8000
Panel.MAX_PREVIEW_NAMES = 12

Panel.COL_TEXT   = {r=1,    g=1,    b=1,    a=1}
Panel.COL_LABEL  = {r=0.7,  g=0.7,  b=0.7,  a=1}
Panel.COL_DIM    = {r=0.5,  g=0.5,  b=0.5,  a=1}
Panel.COL_BORDER = {r=0.4,  g=0.4,  b=0.4,  a=1}
Panel.COL_ACCENT = {r=0.95, g=0.5,  b=0.1,  a=1}
Panel.COL_DANGER = {r=0.9,  g=0.2,  b=0.2,  a=1}

local GHC = getCore():getGoodHighlitedColor()
Panel.COL_ONLINE = {r=GHC:getR(), g=GHC:getG(), b=GHC:getB(), a=1}

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

local function trim(s)
    s = tostring(s or "")
    s = s:gsub("^%s+", "")
    s = s:gsub("%s+$", "")
    return s
end

local function lower(s)
    return string.lower(tostring(s or ""))
end

local function isValidSteamId(id)
    return id ~= nil and id ~= "" and id ~= "0"
end

local function fit(text, maxW, font)
    text = tostring(text or "")
    if maxW <= 0 then
        return ""
    end
    if TM:MeasureStringX(font, text) <= maxW then
        return text
    end
    local ell = "..."
    while #text > 0 and TM:MeasureStringX(font, text .. ell) > maxW do
        text = text:sub(1, -2)
    end
    return text .. ell
end

local function myRole()
    local p = getPlayer()
    return p and p:getRole() or nil
end

local function hasCap(cap)
    local r = myRole()
    return r ~= nil and r:hasCapability(cap)
end

function RZ_AccountLookup.CanOpen()
    return hasCap(Capability.SeeNetworkUsers)
end

local function canModify()
    return hasCap(Capability.ModifyNetworkUsers)
end

-- ---------------------------------------------------------------------------
-- Data
-- ---------------------------------------------------------------------------

local function nonEmpty(v)
    return v ~= nil and tostring(v) ~= ""
end

local function readUser(u)
    local role = u:getRole()
    local sid = u:getSteamid()
    local e = {
        -- Filled by the server from the bannedid / bannedip tables (same fields vanilla ISUsersList checks).
        steamBanned = nonEmpty(u:getSteamIdBanned()),
        ipBanned = nonEmpty(u:getIpBanned()),
        username = tostring(u:getUsername() or ""),
        displayName = tostring(u:getDisplayName() or ""),
        steamid = sid and tostring(sid) or "",
        lastConnection = u:getLastConnection() and tostring(u:getLastConnection()) or "",
        online = u:isOnline() == true,
        inWhitelist = u:isInWhitelist() == true,
        roleName = role and tostring(role:getName()) or "-",
        rolePos = role and role:getPosition() or nil,
        roleColor = Panel.COL_LABEL,
    }
    if role and role:getColor() then
        local c = role:getColor()
        e.roleColor = {r=c:getR(), g=c:getG(), b=c:getB(), a=1}
    end
    return e
end

-- Why an account can't be deleted from here (nil = it can).
local function blockReason(e)
    if not canModify() then
        return "perm"
    end
    local me = getPlayer()
    if me and e.username == me:getUsername() then
        return "self"
    end
    if e.online then
        return "online"
    end
    if not e.inWhitelist then
        return "nowhitelist"
    end
    local r = myRole()
    if e.rolePos ~= nil and r and r:getPosition() < e.rolePos then
        return "role"
    end
    return nil
end

local function canSetPassword(e)
    if not e or not canModify() or not e.inWhitelist then
        return false
    end
    local r = myRole()
    return not (e.rolePos ~= nil and r and r:getPosition() < e.rolePos)
end

local BLOCK_TEXT = {
    self = "UI_RZAL_BlockSelf",
    online = "UI_RZAL_BlockOnline",
    role = "UI_RZAL_BlockRole",
    nowhitelist = "UI_RZAL_BlockNoWhitelist",
}

-- ---------------------------------------------------------------------------
-- Window
-- ---------------------------------------------------------------------------

function Panel:new(x, y, w, h)
    local o = ISCollapsableWindow:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self
    o.title = getText("UI_RZAL_Title")
    o.resizable = false
    o.drawFrame = true
    o.marked = {}
    o.entriesByName = {}
    o.multiOnly = false
    o.summary = ""
    o.statusMsg = nil
    o.statusUntil = 0
    o.refreshAt = nil
    -- Filled by the Storm side (RZ_AccountLookup.jar) on the server: { [steamid] = player accounts allowed }.
    -- guardOnline stays false when the server runs without Storm / the jar.
    o.limits = {}
    o.guardOnline = false
    Panel.instance = o
    return o
end

function Panel:createChildren()
    ISCollapsableWindow.createChildren(self)

    local pad, gap, btnH = self.PAD, self.GAP, self.BTN_H
    local innerW = self.width - pad * 2
    local y = self:titleBarHeight() + pad

    -- Search row --------------------------------------------------------------
    local searchLabel = getText("UI_RZAL_Search")
    self.searchLabelX = pad
    self.searchLabelY = y + (btnH - FONT_HGT_SMALL) / 2
    local entryX = snap4(pad + TM:MeasureStringX(UIFont.Small, searchLabel) + gap)

    self.searchEntry = ISTextEntryBox:new("", entryX, y, 320, btnH)
    self.searchEntry.font = UIFont.Small
    self.searchEntry:initialise()
    self.searchEntry:instantiate()
    self.searchEntry:setTooltip(getText("UI_RZAL_SearchTooltip"))
    self.searchEntry.onTextChange = function()
        self:rebuild()
    end
    self:addChild(self.searchEntry)

    local refreshTitle = getText("UI_RZAL_Refresh")
    local refreshW = snap4(TM:MeasureStringX(UIFont.Small, refreshTitle) + pad * 2)
    self.refreshBtn = ISButton:new(self.width - pad - refreshW, y, refreshW, btnH, refreshTitle, self, Panel.onRefresh)
    self.refreshBtn:initialise()
    self.refreshBtn:instantiate()
    self.refreshBtn.borderColor = self.COL_BORDER
    self:addChild(self.refreshBtn)

    local tickText = getText("UI_RZAL_MultiOnly")
    local tickX = self.searchEntry:getRight() + gap * 2
    self.multiTick = ISTickBox:new(tickX, y, btnH + TM:MeasureStringX(UIFont.Small, tickText), btnH, "multiOnly", self, Panel.onToggleMultiOnly)
    self.multiTick:initialise()
    self.multiTick:addOption(tickText)
    self.multiTick:setSelected(1, self.multiOnly)
    self.multiTick.choicesColor = self.COL_TEXT
    self:addChild(self.multiTick)

    y = y + btnH + gap

    -- Hint line ---------------------------------------------------------------
    self.hintY = y
    self.hintText = fit(getText("UI_RZAL_Hint"), innerW, UIFont.NewSmall)
    y = y + snap4(FONT_HGT_NEWSMALL) + gap

    -- Column header + list ----------------------------------------------------
    self.headerY = y
    y = y + self.ROW_H

    local footerY = self.height - pad - btnH
    local listH = footerY - gap - y

    self.list = ISScrollingListBox:new(pad, y, innerW, listH)
    self.list:initialise()
    self.list:instantiate()
    self.list.itemheight = self.ROW_H
    self.list.selected = 0
    self.list.font = UIFont.Small
    self.list.drawBorder = true
    self.list.borderColor = self.COL_BORDER
    self.list.backgroundColor = {r=0, g=0, b=0, a=0.4}
    self.list.parentPanel = self
    self.list.doDrawItem = Panel.drawRow
    self.list.onMouseDown = Panel.onListMouseDown
    self.list.onRightMouseUp = Panel.onListRightMouseUp
    self.list.prerender = Panel.listPrerender
    self:addChild(self.list)

    self:computeColumns()

    -- Footer buttons (right-aligned) -----------------------------------------
    self.footerY = footerY
    local x = self.width - pad
    local function addFooterButton(title, onclick, widthTitle)
        local w = snap4(TM:MeasureStringX(UIFont.Small, widthTitle or title) + pad * 2)
        x = x - w
        local b = ISButton:new(x, footerY, w, btnH, title, self, onclick)
        b:initialise()
        b:instantiate()
        b.borderColor = self.COL_BORDER
        self:addChild(b)
        x = x - gap
        return b
    end

    self.deleteBtn = addFooterButton(getText("UI_RZAL_DeleteMarked", 0), Panel.onDeleteMarked, getText("UI_RZAL_DeleteMarked", 999))
    self.deleteBtn.backgroundColor = {r=0.5, g=0.1, b=0.1, a=0.6}
    self.deleteBtn.backgroundColorMouseOver = {r=0.7, g=0.15, b=0.15, a=0.8}
    self.passwordBtn = addFooterButton(getText("UI_RZAL_SetPassword"), Panel.onSetPasswordSelected)
    self.clearBtn = addFooterButton(getText("UI_RZAL_ClearMarks"), Panel.onClearMarks)
    self.markAllBtn = addFooterButton(getText("UI_RZAL_MarkAll"), Panel.onMarkAll)
    self.footerTextMaxW = x - pad

    self:rebuild()
end

function Panel:computeColumns()
    local listW = self.list:getWidth() - self.SCROLL_W
    local gap = self.GAP
    local cols = {}
    local x = gap
    cols.check = x
    x = x + self.CHECK + gap * 2
    cols.user = x

    local steamW = snap4(TM:MeasureStringX(UIFont.Small, "76561198000000000 (99)") + gap * 2)
    local lastW = snap4(TM:MeasureStringX(UIFont.Small, "0000-00-00 00:00:00") + gap * 2)
    local roleW = 112
    local statusW = TM:MeasureStringX(UIFont.Small, getText("UI_RZAL_ColStatus"))
    for _, key in pairs(BLOCK_TEXT) do
        statusW = math.max(statusW, TM:MeasureStringX(UIFont.Small, getText(key)))
    end
    statusW = math.max(statusW, TM:MeasureStringX(UIFont.Small, getText("UI_RZAL_SteamBanned")))
    statusW = math.max(statusW, TM:MeasureStringX(UIFont.Small, getText("UI_RZAL_IpBanned")))
    statusW = math.max(statusW, TM:MeasureStringX(UIFont.Small, getText("UI_RZAL_Allowed", 8)))
    statusW = snap4(statusW + gap * 2)

    local rest = math.max(160, listW - x - steamW - lastW - roleW - statusW)
    local userW = snap4(rest * 0.5)
    local displayW = rest - userW

    cols.userW = userW - gap
    cols.display = cols.user + userW
    cols.displayW = displayW - gap
    cols.steam = cols.display + displayW
    cols.steamW = steamW - gap
    cols.role = cols.steam + steamW
    cols.roleW = roleW - gap
    cols.last = cols.role + roleW
    cols.lastW = lastW - gap
    cols.status = cols.last + lastW
    cols.statusW = listW - cols.status - gap
    self.cols = cols
end

-- ---------------------------------------------------------------------------
-- Filtering
-- ---------------------------------------------------------------------------

function Panel:collectUsers()
    local all = {}
    local users = getUsers()
    if not users then
        return all
    end
    for i = 0, users:size() - 1 do
        local u = users:get(i)
        if u then
            all[#all + 1] = readUser(u)
        end
    end
    return all
end

-- Returns groups: { steamid = "...", entries = { e, ... } }
function Panel:findGroups(all, query, multiOnly)
    local bySteam = {}
    for _, e in ipairs(all) do
        if isValidSteamId(e.steamid) then
            bySteam[e.steamid] = bySteam[e.steamid] or {}
            table.insert(bySteam[e.steamid], e)
        end
    end

    local q = lower(query)
    local pickedSteam = {}
    local loose = {}

    if q == "" then
        if multiOnly then
            for sid, g in pairs(bySteam) do
                if #g >= 2 then
                    pickedSteam[sid] = true
                end
            end
        end
    elseif q:match("^%d+$") then
        for sid in pairs(bySteam) do
            if string.find(sid, q, 1, true) then
                pickedSteam[sid] = true
            end
        end
    else
        -- Username / display name search, expanded to every account on the same SteamID.
        for _, e in ipairs(all) do
            if string.find(lower(e.username), q, 1, true) or string.find(lower(e.displayName), q, 1, true) then
                if isValidSteamId(e.steamid) then
                    pickedSteam[e.steamid] = true
                else
                    loose[#loose + 1] = e
                end
            end
        end
    end

    local groups = {}
    for sid in pairs(pickedSteam) do
        local g = bySteam[sid]
        if not multiOnly or #g >= 2 then
            groups[#groups + 1] = { steamid = sid, entries = g }
        end
    end
    if not multiOnly then
        for _, e in ipairs(loose) do
            groups[#groups + 1] = { steamid = "", entries = { e } }
        end
    end

    for _, g in ipairs(groups) do
        table.sort(g.entries, function(a, b)
            if a.lastConnection ~= b.lastConnection then
                return a.lastConnection > b.lastConnection
            end
            return lower(a.username) < lower(b.username)
        end)
    end
    table.sort(groups, function(a, b)
        if #a.entries ~= #b.entries then
            return #a.entries > #b.entries
        end
        if a.steamid ~= b.steamid then
            return a.steamid < b.steamid
        end
        return lower(a.entries[1].username) < lower(b.entries[1].username)
    end)
    return groups
end

function Panel:rebuild()
    if not self.list then
        return
    end
    local query = trim(self.searchEntry:getInternalText())
    self.query = query
    local groups = self:findGroups(self:collectUsers(), query, self.multiOnly)

    local cols = self.cols
    local font = UIFont.Small
    local prevSelected = self.list.items[self.list.selected]
    local prevName = prevSelected and prevSelected.item.username or nil

    self.list:clear()
    self.entriesByName = {}
    local accounts, steamGroups, bannedGroups = 0, 0, 0
    local newSelected = 0

    for gi, g in ipairs(groups) do
        if isValidSteamId(g.steamid) then
            steamGroups = steamGroups + 1
            if g.entries[1].steamBanned then
                bannedGroups = bannedGroups + 1
            end
        end
        for idx, e in ipairs(g.entries) do
            e.group = gi
            e.groupCount = #g.entries
            e.firstInGroup = idx == 1
            e.block = blockReason(e)
            e.limit = isValidSteamId(e.steamid) and self.limits[e.steamid] or nil

            local steamText = isValidSteamId(e.steamid) and e.steamid or getText("UI_RZAL_NoSteamId")
            if e.limit then
                steamText = steamText .. " (" .. e.groupCount .. "/" .. e.limit .. ")"
            elseif e.groupCount >= 2 then
                steamText = steamText .. " (" .. e.groupCount .. ")"
            end
            local statusText = ""
            if e.steamBanned then
                statusText = getText("UI_RZAL_SteamBanned")
            elseif e.ipBanned then
                statusText = getText("UI_RZAL_IpBanned")
            elseif e.block and BLOCK_TEXT[e.block] then
                statusText = getText(BLOCK_TEXT[e.block])
            elseif e.online then
                statusText = getText("UI_RZAL_Online")
            elseif e.limit then
                statusText = getText("UI_RZAL_Allowed", e.limit)
            end
            e.cell = {
                user = fit(e.username, cols.userW, font),
                display = fit(e.displayName ~= "" and e.displayName or "-", cols.displayW, font),
                steam = fit(steamText, cols.steamW, font),
                role = fit(e.roleName, cols.roleW, font),
                last = fit(e.lastConnection ~= "" and e.lastConnection or "-", cols.lastW, font),
                status = fit(statusText, cols.statusW, font),
            }

            self.list:addItem(e.username, e)
            self.entriesByName[e.username] = e
            accounts = accounts + 1
            if e.username == prevName then
                newSelected = #self.list.items
            end
        end
    end
    self.list.selected = newSelected

    -- Drop marks for accounts that vanished or can no longer be deleted.
    for name in pairs(self.marked) do
        local e = self.entriesByName[name]
        if not e or e.block then
            self.marked[name] = nil
        end
    end

    self.summary = getText("UI_RZAL_Summary", accounts, steamGroups)
    if bannedGroups > 0 then
        self.summary = self.summary .. "  -  " .. getText("UI_RZAL_SummaryBanned", bannedGroups)
    end
    self:updateButtons()
end

-- ---------------------------------------------------------------------------
-- Marks / selection
-- ---------------------------------------------------------------------------

function Panel:getMarkedNames()
    local names = {}
    for _, item in ipairs(self.list.items) do
        if self.marked[item.item.username] then
            names[#names + 1] = item.item.username
        end
    end
    return names
end

function Panel:toggleMark(e)
    if not e or e.block then
        return
    end
    if self.marked[e.username] then
        self.marked[e.username] = nil
    else
        self.marked[e.username] = true
    end
    self:updateButtons()
end

function Panel:getSelectedEntry()
    local item = self.list.items[self.list.selected]
    return item and item.item or nil
end

function Panel:updateButtons()
    if not self.deleteBtn then
        return
    end
    local count = #self:getMarkedNames()
    self.deleteBtn:setTitle(getText("UI_RZAL_DeleteMarked", count))
    self.deleteBtn.enable = count > 0
    self.clearBtn.enable = count > 0
    self.markAllBtn.enable = canModify() and #self.list.items > 0
    self.passwordBtn.enable = canSetPassword(self:getSelectedEntry())
end

function Panel:setStatus(text)
    self.statusMsg = text
    self.statusUntil = getTimestampMs() + self.STATUS_MS
end

function Panel:scheduleRefresh()
    requestUsers()
    self.refreshAt = getTimestampMs() + self.REFRESH_MS
end

-- ---------------------------------------------------------------------------
-- List callbacks (self = the ISScrollingListBox)
-- ---------------------------------------------------------------------------

function Panel.onListMouseDown(list, x, y)
    local panel = list.parentPanel
    local row = list:rowAt(x, y)
    if row < 1 or row > #list.items then
        return
    end
    getSoundManager():playUISound("UISelectListItem")
    list.selected = row
    if x < panel.cols.user then
        panel:toggleMark(list.items[row].item)
    end
    panel:updateButtons()
end

function Panel.onListRightMouseUp(list, x, y)
    local panel = list.parentPanel
    local row = list:rowAt(x, y)
    if row < 1 or row > #list.items then
        return
    end
    list.selected = row
    panel:updateButtons()
    panel:openContextMenu(list.items[row].item)
end

function Panel.listPrerender(list)
    ISScrollingListBox.prerender(list)
    if #list.items > 0 then
        return
    end
    local panel = list.parentPanel
    local key = (panel.query == nil or panel.query == "") and not panel.multiOnly and "UI_RZAL_EmptyPrompt" or "UI_RZAL_EmptyNone"
    local c = Panel.COL_LABEL
    list:drawTextCentre(getText(key), list:getWidth() / 2, (list:getHeight() - FONT_HGT_SMALL) / 2, c.r, c.g, c.b, c.a, UIFont.Small)
end

function Panel.drawRow(list, y, item, alt)
    local h = list.itemheight
    local scrollY = list:getYScroll()
    if y + scrollY + h < 0 or y + scrollY >= list.height then
        return y + h
    end

    local panel = list.parentPanel
    local cols = panel.cols
    local e = item.item
    local w = list:getWidth()
    local marked = panel.marked[e.username] == true

    if e.group % 2 == 0 then
        list:drawRect(0, y, w, h, 0.05, 1, 1, 1)
    end
    if marked then
        local a = Panel.COL_DANGER
        list:drawRect(0, y, w, h, 0.22, a.r, a.g, a.b)
    end
    if list.selected == item.index then
        local a = Panel.COL_ACCENT
        list:drawRect(0, y, w, h, 0.18, a.r, a.g, a.b)
    elseif list.mouseoverselected == item.index then
        list:drawRect(0, y, w, h, 0.06, 1, 1, 1)
    end
    if e.firstInGroup and e.group > 1 then
        local b = Panel.COL_BORDER
        list:drawRect(0, y, w, 1, b.a, b.r, b.g, b.b)
    end

    -- Checkbox
    local cs = Panel.CHECK
    local cy = y + (h - cs) / 2
    local box = e.block and Panel.COL_DIM or Panel.COL_TEXT
    list:drawRectBorder(cols.check, cy, cs, cs, box.a, box.r, box.g, box.b)
    if marked then
        local d = Panel.COL_DANGER
        list:drawRect(cols.check + 2, cy + 2, cs - 4, cs - 4, 1, d.r, d.g, d.b)
    end

    local ty = y + (h - FONT_HGT_SMALL) / 2
    local font = UIFont.Small
    local t, l = Panel.COL_TEXT, Panel.COL_LABEL
    local cell = e.cell

    list:drawText(cell.user, cols.user, ty, t.r, t.g, t.b, t.a, font)
    list:drawText(cell.display, cols.display, ty, l.r, l.g, l.b, l.a, font)

    local sc
    if e.steamBanned then
        sc = Panel.COL_DANGER
    elseif e.limit and e.groupCount <= e.limit then
        sc = Panel.COL_ONLINE
    elseif e.groupCount >= 2 then
        sc = Panel.COL_ACCENT
    elseif isValidSteamId(e.steamid) then
        sc = l
    else
        sc = Panel.COL_DIM
    end
    list:drawText(cell.steam, cols.steam, ty, sc.r, sc.g, sc.b, sc.a, font)

    local rc = e.roleColor
    list:drawText(cell.role, cols.role, ty, rc.r, rc.g, rc.b, 1, font)
    list:drawText(cell.last, cols.last, ty, l.r, l.g, l.b, l.a, font)

    local stc
    if e.steamBanned or e.ipBanned then
        stc = Panel.COL_DANGER
    elseif e.online or e.limit then
        stc = Panel.COL_ONLINE
    else
        stc = Panel.COL_DIM
    end
    list:drawText(cell.status, cols.status, ty, stc.r, stc.g, stc.b, stc.a, font)

    return y + h
end

-- ---------------------------------------------------------------------------
-- Context menu
-- ---------------------------------------------------------------------------

function Panel:openContextMenu(e)
    local context = ISContextMenu.get(0, getMouseX(), getMouseY())
    if isValidSteamId(e.steamid) then
        context:addOption(getText("UI_RZAL_CtxShowSteam"), self, Panel.onCtxShowSteam, e)
        context:addOption(getText("UI_RZAL_CtxCopySteam"), self, Panel.onCtxCopy, e.steamid)
    end
    context:addOption(getText("UI_RZAL_CtxCopyUser"), self, Panel.onCtxCopy, e.username)
    if isValidSteamId(e.steamid) and canModify() and self.guardOnline then
        context:addOption(getText("UI_RZAL_CtxAllowExtra"), self, Panel.onCtxAllowExtra, e)
    end
    if canSetPassword(e) then
        context:addOption(getText("UI_RZAL_SetPassword"), self, Panel.onCtxSetPassword, e)
    end
    local del = context:addOption(getText("UI_RZAL_CtxDelete"), self, Panel.onCtxDelete, e)
    if e.block then
        del.notAvailable = true
        if BLOCK_TEXT[e.block] then
            local tooltip = ISWorldObjectContextMenu.addToolTip()
            tooltip.description = getText(BLOCK_TEXT[e.block])
            del.toolTip = tooltip
        end
    end
end

function Panel:onCtxShowSteam(e)
    self.searchEntry:setText(e.steamid)
    self:rebuild()
end

function Panel:onCtxCopy(text)
    Clipboard.setClipboard(tostring(text or ""))
end

function Panel:onCtxSetPassword(e)
    self:askPassword(e.username)
end

function Panel:onCtxAllowExtra(e)
    local current = self.limits[e.steamid] or 1
    local modal = ISTextBox:new(0, 0, 320, 180, getText("UI_RZAL_AllowExtraFor", e.steamid), tostring(current), self, Panel.onAllowExtraEntered, nil, e.steamid)
    modal:initialise()
    modal:addToUIManager()
    modal.entry:setOnlyNumbers(true)
end

function Panel:onAllowExtraEntered(button, steamid)
    if button.internal ~= "OK" then
        return
    end
    local n = tonumber(button.parent.entry:getInternalText())
    if not n then
        return
    end
    n = math.floor(n)
    sendClientCommand(RZ_AccountLookup.GUARD_MODULE, "set", { steamid = steamid, limit = n })
    self:setStatus(n <= 1 and getText("UI_RZAL_AllowRemoved", steamid) or getText("UI_RZAL_AllowSet", steamid, n))
end

function Panel:onCtxDelete(e)
    if e.block then
        return
    end
    self:confirmDelete({ e.username })
end

-- ---------------------------------------------------------------------------
-- Actions
-- ---------------------------------------------------------------------------

function Panel:onRefresh()
    requestUsers()
    sendClientCommand(RZ_AccountLookup.GUARD_MODULE, "get", {})
    self:rebuild()
end

function Panel:onToggleMultiOnly(index, selected)
    self.multiOnly = selected == true
    self:rebuild()
end

function Panel:onMarkAll()
    for _, item in ipairs(self.list.items) do
        if not item.item.block then
            self.marked[item.item.username] = true
        end
    end
    self:updateButtons()
end

function Panel:onClearMarks()
    self.marked = {}
    self:updateButtons()
end

function Panel:onDeleteMarked()
    local names = self:getMarkedNames()
    if #names > 0 then
        self:confirmDelete(names)
    end
end

function Panel:confirmDelete(names)
    local lines = {}
    local shown = math.min(#names, self.MAX_PREVIEW_NAMES)
    local line = {}
    for i = 1, shown do
        line[#line + 1] = names[i]
        if #line == 4 or i == shown then
            lines[#lines + 1] = table.concat(line, ", ")
            line = {}
        end
    end
    local text = getText("UI_RZAL_ConfirmDelete", #names) .. "\n\n" .. table.concat(lines, "\n")
    if #names > shown then
        text = text .. "\n" .. getText("UI_RZAL_AndMore", #names - shown)
    end
    text = text .. "\n\n" .. getText("UI_RZAL_ConfirmDeleteNote")

    local modal = ISModalDialog:new(0, 0, 360, 160, text, true, self, Panel.onConfirmDelete, nil, names)
    modal:initialise()
    modal:addToUIManager()
end

function Panel:onConfirmDelete(button, names)
    if button.internal ~= "YES" then
        return
    end
    local sent = 0
    for _, name in ipairs(names) do
        local e = self.entriesByName[name]
        -- Re-check: the account may have come online since the dialog opened.
        if e and not blockReason(e) then
            networkUserAction("Delete", name, "")
            self.marked[name] = nil
            sent = sent + 1
        end
    end
    self:setStatus(getText("UI_RZAL_Deleted", sent))
    self:scheduleRefresh()
    self:updateButtons()
end

function Panel:onSetPasswordSelected()
    local e = self:getSelectedEntry()
    if canSetPassword(e) then
        self:askPassword(e.username)
    end
end

function Panel:askPassword(username)
    local modal = ISTextBox:new(0, 0, 280, 180, getText("UI_RZAL_SetPasswordFor", username), "", self, Panel.onPasswordEntered, nil, username)
    modal:initialise()
    modal:addToUIManager()
end

function Panel:onPasswordEntered(button, username)
    if button.internal ~= "OK" then
        return
    end
    local pw = button.parent.entry:getInternalText()
    if not pw or pw == "" then
        return
    end
    networkUserAction("SetPassword", username, pw)
    self:setStatus(getText("UI_RZAL_PasswordSet", username))
end

-- ---------------------------------------------------------------------------
-- Frame
-- ---------------------------------------------------------------------------

function Panel:update()
    ISCollapsableWindow.update(self)
    if self.refreshAt and getTimestampMs() >= self.refreshAt then
        self.refreshAt = nil
        requestUsers()
    end
end

function Panel:prerender()
    ISCollapsableWindow.prerender(self)
    if self.isCollapsed or not self.cols then
        return
    end

    local t, l, b = self.COL_TEXT, self.COL_LABEL, self.COL_BORDER
    self:drawText(getText("UI_RZAL_Search"), self.searchLabelX, self.searchLabelY, t.r, t.g, t.b, t.a, UIFont.Small)
    self:drawText(self.hintText, self.PAD, self.hintY, l.r, l.g, l.b, l.a, UIFont.NewSmall)

    -- Column header, aligned with the list below it.
    local lx = self.list:getX()
    local hy = self.headerY
    local hh = self.ROW_H
    self:drawRect(lx, hy, self.list:getWidth(), hh, 0.5, 0.15, 0.15, 0.15)
    self:drawRectBorder(lx, hy, self.list:getWidth(), hh, b.a, b.r, b.g, b.b)
    local ty = hy + (hh - FONT_HGT_SMALL) / 2
    local cols = self.cols
    local headers = {
        { cols.user,    cols.userW,    "UI_RZAL_ColUser" },
        { cols.display, cols.displayW, "UI_RZAL_ColDisplay" },
        { cols.steam,   cols.steamW,   "UI_RZAL_ColSteam" },
        { cols.role,    cols.roleW,    "UI_RZAL_ColRole" },
        { cols.last,    cols.lastW,    "UI_RZAL_ColLast" },
        { cols.status,  cols.statusW,  "UI_RZAL_ColStatus" },
    }
    for _, h in ipairs(headers) do
        self:drawText(fit(getText(h[3]), h[2], UIFont.Small), lx + h[1], ty, l.r, l.g, l.b, l.a, UIFont.Small)
    end

    -- Footer: summary + transient status.
    local fy = self.footerY + (self.BTN_H - FONT_HGT_SMALL) / 2
    local footer = self.summary or ""
    local fc = l
    if self.statusMsg and getTimestampMs() < self.statusUntil then
        footer = footer .. "  -  " .. self.statusMsg
        fc = self.COL_ACCENT
    end
    self:drawText(fit(footer, self.footerTextMaxW, UIFont.Small), self.PAD, fy, fc.r, fc.g, fc.b, fc.a, UIFont.Small)
end

function Panel:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if Panel.instance == self then
        Panel.instance = nil
    end
end

-- ---------------------------------------------------------------------------
-- Entry points
-- ---------------------------------------------------------------------------

function RZ_AccountLookup.OpenPanel(query)
    if not RZ_AccountLookup.CanOpen() then
        return
    end
    if Panel.instance then
        Panel.instance:close()
    end
    local fontSize = getCore():getOptionFontSizeReal()
    local w = snap4(math.min(getCore():getScreenWidth() - 32, 960 + fontSize * 80))
    local h = snap4(math.min(getCore():getScreenHeight() - 32, 600 + fontSize * 40))
    local x = (getCore():getScreenWidth() - w) / 2
    local y = (getCore():getScreenHeight() - h) / 2
    local ui = Panel:new(x, y, w, h)
    ui:initialise()
    ui:addToUIManager()
    if query and query ~= "" then
        ui.searchEntry:setText(tostring(query))
    end
    requestUsers()
    sendClientCommand(RZ_AccountLookup.GUARD_MODULE, "get", {})
    ui:rebuild()
    return ui
end

local function onNetworkUsersReceived()
    if Panel.instance then
        Panel.instance:rebuild()
    end
end

Events.OnNetworkUsersReceived.Add(onNetworkUsersReceived)

-- Storm side (rz.accountguard.Handlers): answers "get" / "set" with the allowed-SteamID table.
RZ_AccountLookup.GUARD_MODULE = "RZAccountGuard"

local function onServerCommand(module, command, args)
    if module ~= RZ_AccountLookup.GUARD_MODULE or command ~= "limits" or type(args) ~= "table" then
        return
    end
    local panel = Panel.instance
    if not panel then
        return
    end
    panel.guardOnline = true
    panel.limits = {}
    if type(args.limits) == "table" then
        for sid, n in pairs(args.limits) do
            panel.limits[tostring(sid)] = tonumber(n)
        end
    end
    if args.status == "invalid" then
        panel:setStatus(getText("UI_RZAL_AllowInvalid"))
    end
    panel:rebuild()
end

Events.OnServerCommand.Add(onServerCommand)
