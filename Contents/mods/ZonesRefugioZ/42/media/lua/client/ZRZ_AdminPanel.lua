if isServer() and not isClient() then return end

require "ISUI/AdminPanel/ISAdminPanelUI"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISComboBox"
require "ISUI/ISTickBox"
require "ISUI/ISModalDialog"

local ZRZ = ZonesRefugioZ
if ZRZ._adminPanelLoaded then return end
ZRZ._adminPanelLoaded = true

local C = ZRZ.Client
local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local UI_BORDER_SPACING = 10
local BUTTON_HGT = FONT_HGT_SMALL + 6

local LINE_HGT = FONT_HGT_SMALL + 4
local TAB_ZONES, TAB_HISTORY, TAB_BACKUPS = "zones", "history", "backups"
-- History actions that systems (commerce, other mods, expiry) log on their own.
local AUTOMATIC_ACTIONS = { commerce_sync = true, api = true, api_create = true, api_remove = true, expire = true }

local function zoneNameLess(a, b)
    local an = string.lower(tostring(a and a.name or ""))
    local bn = string.lower(tostring(b and b.name or ""))
    if an ~= bn then return an < bn end
    return tostring(a and a.id or "") < tostring(b and b.id or "")
end

local function zonesArray()
    local out = {}
    local snapshot = C.getSnapshot()
    for _, zone in pairs(snapshot.zones or {}) do
        out[#out + 1] = zone
    end
    table.sort(out, zoneNameLess)
    return out
end

-- getText with a fallback when the key has no translation.
local function textOr(key, fallback, ...)
    local value = getText(key, ...)
    if value == nil or value == key then return fallback end
    return value
end

local function contains(haystack, needle)
    if needle == "" then return true end
    return string.find(string.lower(tostring(haystack or "")), needle, 1, true) ~= nil
end

local function ageText(ms)
    local seconds = math.max(0, math.floor((tonumber(ms) or 0) / 1000))
    if seconds < 60 then return getText("UI_ZRZ_Age_Now") end
    local minutes = math.floor(seconds / 60)
    if minutes < 60 then return getText("UI_ZRZ_Age_Minutes", tostring(minutes)) end
    local hours = math.floor(minutes / 60)
    if hours < 48 then return getText("UI_ZRZ_Age_Hours", tostring(hours)) end
    return getText("UI_ZRZ_Age_Days", tostring(math.floor(hours / 24)))
end

local function addButton(parent, x, y, textKey, onClick, minWidth)
    local text = getText(textKey)
    local w = math.max(minWidth or 90, getTextManager():MeasureStringX(UIFont.Small, text) + 20)
    local button = ISButton:new(x, y, w, BUTTON_HGT, text, parent, onClick)
    button:initialise()
    button:instantiate()
    parent:addChild(button)
    return button
end

local function addLabel(parent, x, y, text, r, g, b)
    local label = ISLabel:new(x, y, FONT_HGT_SMALL, text, r or 0.8, g or 0.85, b or 0.8, 1, UIFont.Small, true)
    label:initialise()
    parent:addChild(label)
    return label
end

ZRZ_AdminZonePicker = ISPanel:derive("ZRZ_AdminZonePicker")

function ZRZ_AdminZonePicker:new(x, y, w, h)
    local o = ISPanel.new(self, x, y, w, h)
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.9 }
    o.borderColor = { r = 0.60, g = 0.18, b = 0.18, a = 1 }
    o.moveWithMouse = true
    o.tab = TAB_ZONES
    o.tabWidgets = { [TAB_ZONES] = {}, [TAB_HISTORY] = {}, [TAB_BACKUPS] = {} }
    o.zonesKey = nil
    o.historyKey = nil
    o.backupsKey = nil
    return o
end

function ZRZ_AdminZonePicker:own(tab, widget)
    local list = self.tabWidgets[tab]
    list[#list + 1] = widget
    return widget
end

function ZRZ_AdminZonePicker:createChildren()
    ISPanel.createChildren(self)
    local pad = UI_BORDER_SPACING

    self.titleLabel = ISLabel:new(pad, pad, 20, getText("UI_ZRZ_AdminPickerTitle"), 1, 1, 1, 1, UIFont.Medium, true)
    self.titleLabel:initialise()
    self:addChild(self.titleLabel)

    -- Tabs
    local tabY = self.titleLabel:getBottom() + 8
    self.tabButtons = {}
    local x = pad
    for _, def in ipairs({
        { id = TAB_ZONES, key = "UI_ZRZ_AdminTab_Zones" },
        { id = TAB_HISTORY, key = "UI_ZRZ_AdminTab_History" },
        { id = TAB_BACKUPS, key = "UI_ZRZ_AdminTab_Backups" },
    }) do
        local button = addButton(self, x, tabY, def.key, self.onTab, 110)
        button.internal = def.id
        self.tabButtons[def.id] = button
        x = button:getRight() + 4
    end

    local contentY = tabY + BUTTON_HGT + pad
    local bottomY = self.height - pad - BUTTON_HGT
    self.closeButton = addButton(self, 0, bottomY, "UI_Close", self.onClose, 100)
    self.closeButton:setX(self.width - pad - self.closeButton:getWidth())

    self:createZonesTab(contentY, bottomY)
    self:createHistoryTab(contentY, bottomY)
    self:createBackupsTab(contentY, bottomY)
    self:setTab(TAB_ZONES)
end

-- Zones tab -----------------------------------------------------------------

function ZRZ_AdminZonePicker:createZonesTab(y, bottomY)
    local pad = UI_BORDER_SPACING
    local T = TAB_ZONES

    self.searchLabel = self:own(T, addLabel(self, pad, y + 3, getText("UI_ZRZ_AdminSearch")))
    local entryX = self.searchLabel:getRight() + 6
    self.searchEntry = ISTextEntryBox:new("", entryX, y, 200, BUTTON_HGT)
    self.searchEntry:initialise()
    self.searchEntry:instantiate()
    self:addChild(self.searchEntry)
    self:own(T, self.searchEntry)

    self.dangerFilter = ISComboBox:new(self.searchEntry:getRight() + 8, y, 160, BUTTON_HGT)
    self.dangerFilter:initialise()
    self.dangerFilter:addOptionWithData(getText("UI_ZRZ_AdminFilter_AllDangers"), "")
    for _, danger in ipairs(ZRZ.DANGER_ORDER) do
        self.dangerFilter:addOptionWithData(getText("UI_ZRZ_Danger_" .. danger), danger)
    end
    self.dangerFilter.selected = 1
    self:addChild(self.dangerFilter)
    self:own(T, self.dangerFilter)

    self.stateFilter = ISComboBox:new(self.dangerFilter:getRight() + 8, y, 130, BUTTON_HGT)
    self.stateFilter:initialise()
    self.stateFilter:addOptionWithData(getText("UI_ZRZ_AdminFilter_AllStates"), "")
    self.stateFilter:addOptionWithData(getText("UI_ZRZ_AdminFilter_Enabled"), "on")
    self.stateFilter:addOptionWithData(getText("UI_ZRZ_AdminFilter_Disabled"), "off")
    self.stateFilter.selected = 1
    self:addChild(self.stateFilter)
    self:own(T, self.stateFilter)

    local hintY = y + BUTTON_HGT + 6
    self:own(T, addLabel(self, pad, hintY, getText("UI_ZRZ_AdminPickerHint")))
    self.countLabel = self:own(T, addLabel(self, pad, hintY, ""))

    local listY = hintY + FONT_HGT_SMALL + 6
    local buttonY = bottomY - BUTTON_HGT - pad
    self.listbox = ISScrollingListBox:new(pad, listY, self.width - pad * 2, buttonY - pad - listY)
    self.listbox:setFont(UIFont.Small, 2)
    self.listbox.doDrawItem = self.doDrawZone
    self.listbox.onMouseDoubleClick = function(list)
        if list.items[list.selected] then self:onEditRules() end
    end
    self:addChild(self.listbox)
    self:own(T, self.listbox)

    self.editButton = self:own(T, addButton(self, pad, buttonY, "UI_ZRZ_AdminEditRules", self.onEditRules, 120))
    self.gotoButton = self:own(T, addButton(self, self.editButton:getRight() + pad, buttonY, "UI_ZRZ_AdminGoTo", self.onGoTo, 100))
    self.duplicateButton = self:own(T, addButton(self, self.gotoButton:getRight() + pad, buttonY, "UI_ZRZ_Duplicate", self.onDuplicate, 100))
    if self.duplicateButton.setTooltip then
        self.duplicateButton:setTooltip(getText("UI_ZRZ_Duplicate_Tip"))
    end
    self.refreshButton = self:own(T, addButton(self, self.duplicateButton:getRight() + pad, buttonY, "UI_servers_refresh", self.onRefresh, 100))
    if self.refreshButton.setTooltip then
        self.refreshButton:setTooltip(getText("UI_ZRZ_AdminReloadTooltip"))
    end
end

function ZRZ_AdminZonePicker:doDrawZone(y, item, alt)
    local zone = item.item
    if self.selected == item.index then
        self:drawRect(0, y, self.width, item.height, 0.3, 0.55, 0.16, 0.16)
    elseif self.mouseoverselected == item.index then
        self:drawRect(0, y, self.width, item.height, 0.2, 1, 1, 1)
    end
    local color = ZRZ.presentationColor(zone)
    local swatch = FONT_HGT_SMALL - 4
    self:drawRect(8, y + 4, swatch, swatch, 1, color.r, color.g, color.b)
    local presentation = zone.rules and zone.rules.presentation or {}
    local text = tostring(zone.name or "") .. " [" .. getText("UI_ZRZ_Danger_" .. tostring(presentation.danger or "low")) .. "]"
    local alpha = 1
    if zone.enabled == false then
        text = text .. getText("UI_ZRZ_DisabledTag")
        alpha = 0.55
    end
    self:drawText(text, 14 + swatch, y + 2, 1, 1, 1, alpha, UIFont.Small)
    return y + item.height
end

function ZRZ_AdminZonePicker:getSelectedZone()
    local item = self.listbox.items[self.listbox.selected]
    return item and item.item or nil
end

local function comboData(combo)
    local option = combo and combo.options and combo.options[combo.selected]
    return option and option.data or ""
end

function ZRZ_AdminZonePicker:populateZones()
    local snapshot = C.getSnapshot()
    local search = string.lower(ZRZ.trim(self.searchEntry:getText() or "", 80))
    local danger = comboData(self.dangerFilter)
    local stateFilter = comboData(self.stateFilter)
    local key = tostring(snapshot.stateRevision) .. "|" .. search .. "|" .. danger .. "|" .. stateFilter
    if key == self.zonesKey then return end
    self.zonesKey = key

    local selectedId = self:getSelectedZone() and self:getSelectedZone().id or nil
    self.listbox:clear()
    local all = zonesArray()
    for _, zone in ipairs(all) do
        local presentation = zone.rules and zone.rules.presentation or {}
        local zoneDanger = presentation.danger or "low"
        local ok = (contains(zone.name, search) or contains(zone.id, search))
            and (danger == "" or zoneDanger == danger)
            and (stateFilter == "" or (stateFilter == "on") == (zone.enabled ~= false))
        if ok then self.listbox:addItem(tostring(zone.name or ""), zone) end
    end
    self.listbox.selected = #self.listbox.items > 0 and 1 or -1
    if selectedId then
        for i, item in ipairs(self.listbox.items) do
            if item.item.id == selectedId then self.listbox.selected = i; break end
        end
    end
    self.countLabel:setName(getText("UI_ZRZ_AdminCount", tostring(#self.listbox.items), tostring(#all)))
    self.countLabel:setX(self.width - UI_BORDER_SPACING - getTextManager():MeasureStringX(UIFont.Small, self.countLabel.name))
end

function ZRZ_AdminZonePicker:onEditRules()
    local zone = self:getSelectedZone()
    if zone and ZRZ_RulesEditor then
        ZRZ_RulesEditor.open(zone.id)
    end
end

function ZRZ_AdminZonePicker:onGoTo()
    local zone = self:getSelectedZone()
    local area = zone and zone.areas and zone.areas[1] or nil
    local player = getPlayer()
    if not area or not player then return end
    local x = math.floor((area.x1 + area.x2) / 2) + 0.5
    local y = math.floor((area.y1 + area.y2) / 2) + 0.5
    local z = tonumber(area.minZ) or 0
    pcall(function()
        player:setX(x); player:setY(y); player:setZ(z)
        if player.setLx then player:setLx(x); player:setLy(y); player:setLz(z) end
    end)
end

-- Only staff-made zones: commerce and other mods rebuild their own zones.
local function canDuplicate(zone)
    local source = zone and zone.ownership and zone.ownership.source or "admin"
    return zone ~= nil and (source == "admin" or source == "")
end

-- The copy starts disabled on the same area, so it never fights the original
-- until it is moved in the zone editor and switched on.
function ZRZ_AdminZonePicker:onDuplicate()
    local zone = self:getSelectedZone()
    if not canDuplicate(zone) then return end
    local width, height = 420, 170
    local core = getCore()
    local dialog = ISPanel:new((core:getScreenWidth() - width) / 2, (core:getScreenHeight() - height) / 2, width, height)
    dialog:initialise()
    dialog.backgroundColor = { r = 0, g = 0, b = 0, a = 0.95 }
    dialog.borderColor = { r = 0.60, g = 0.18, b = 0.18, a = 1 }
    dialog.moveWithMouse = true
    dialog:addToUIManager()
    dialog:setAlwaysOnTop(true)

    local pad = UI_BORDER_SPACING
    local title = ISLabel:new(pad, pad, 20, getText("UI_ZRZ_Duplicate_Title", tostring(zone.name or "")), 1, 1, 1, 1, UIFont.Medium, true)
    title:initialise()
    dialog:addChild(title)
    local nameLabel = addLabel(dialog, pad, title:getBottom() + 14, getText("UI_ZRZ_Name"), 1, 1, 1)
    local entry = ISTextEntryBox:new(getText("UI_ZRZ_Duplicate_DefaultName", tostring(zone.name or "")),
        nameLabel:getRight() + 8, title:getBottom() + 10, width - nameLabel:getRight() - 8 - pad, BUTTON_HGT)
    entry:initialise()
    entry:instantiate()
    dialog:addChild(entry)
    addLabel(dialog, pad, entry:getBottom() + 10, getText("UI_ZRZ_Duplicate_Note1"), 0.8, 0.85, 0.8)
    addLabel(dialog, pad, entry:getBottom() + 12 + FONT_HGT_SMALL, getText("UI_ZRZ_Duplicate_Note2"), 0.8, 0.85, 0.8)

    local buttonY = height - pad - BUTTON_HGT
    local create = addButton(dialog, pad, buttonY, "UI_ZRZ_Duplicate", function()
        local name = ZRZ.trim(entry:getText() or "", 80)
        if name == "" then name = getText("UI_ZRZ_Duplicate_DefaultName", tostring(zone.name or "")) end
        local copy = ZRZ.deepCopy(zone)
        copy.id = nil
        copy.revision = nil
        copy.lifecycle = nil
        copy.ownership = nil
        copy.enabled = false
        copy.name = name
        C.sendRequest("createZone", { expectedStateRevision = C.getSnapshot().stateRevision, zone = copy })
        dialog:removeFromUIManager()
    end, 110)
    local cancel = addButton(dialog, 0, buttonY, "UI_Cancel", function() dialog:removeFromUIManager() end, 100)
    cancel:setX(width - pad - cancel:getWidth())
end

function ZRZ_AdminZonePicker:onRefresh()
    C.sendRequest("reloadEditableData", {})
end

-- History tab ---------------------------------------------------------------

function ZRZ_AdminZonePicker:createHistoryTab(y, bottomY)
    local pad = UI_BORDER_SPACING
    local T = TAB_HISTORY

    local label = self:own(T, addLabel(self, pad, y + 3, getText("UI_ZRZ_AdminSearch")))
    self.historySearch = ISTextEntryBox:new("", label:getRight() + 6, y, 200, BUTTON_HGT)
    self.historySearch:initialise()
    self.historySearch:instantiate()
    self:addChild(self.historySearch)
    self:own(T, self.historySearch)

    self.historyAutoTick = ISTickBox:new(self.historySearch:getRight() + 12, y, 220, BUTTON_HGT, "", nil, nil)
    self.historyAutoTick:initialise()
    self.historyAutoTick:addOption(getText("UI_ZRZ_History_ShowAutomatic"))
    self.historyAutoTick:setSelected(1, false)
    self:addChild(self.historyAutoTick)
    self:own(T, self.historyAutoTick)

    local listY = y + BUTTON_HGT + 8
    local buttonY = bottomY - BUTTON_HGT - pad
    self.historyList = ISScrollingListBox:new(pad, listY, self.width - pad * 2, buttonY - pad - listY)
    self.historyList:setFont(UIFont.Small, 2)
    self.historyList.itemheight = LINE_HGT * 2 + 4
    self.historyList.doDrawItem = self.doDrawHistory
    self:addChild(self.historyList)
    self:own(T, self.historyList)

    self:own(T, addButton(self, pad, buttonY, "UI_servers_refresh", self.onRequestHistory, 100))
end

local function actionLabel(action)
    return textOr("UI_ZRZ_Audit_" .. tostring(action), tostring(action))
end

function ZRZ_AdminZonePicker:doDrawHistory(y, item, alt)
    local row = item.item
    if self.selected == item.index then
        self:drawRect(0, y, self.width, item.height, 0.3, 0.55, 0.16, 0.16)
    elseif alt then
        self:drawRect(0, y, self.width, item.height, 0.08, 1, 1, 1)
    end
    local head = row.age .. "  -  " .. tostring(row.actor or "?") .. "  -  " .. actionLabel(row.action)
    self:drawText(head, 8, y + 2, 0.95, 0.85, 0.55, 1, UIFont.Small)
    local detail = tostring(row.detail or "")
    if detail == "" then detail = tostring(row.zoneId or "") end
    self:drawText(detail, 16, y + 2 + LINE_HGT, 0.85, 0.85, 0.85, 1, UIFont.Small)
    return y + item.height
end

function ZRZ_AdminZonePicker:populateHistory()
    local data = ZRZ_AdminZonePicker.historyData
    local search = string.lower(ZRZ.trim(self.historySearch:getText() or "", 80))
    local showAuto = self.historyAutoTick:isSelected(1)
    local key = tostring(data and data.receivedAt) .. "|" .. search .. "|" .. tostring(showAuto) .. "|" .. tostring(math.floor(getTimestampMs() / 30000))
    if key == self.historyKey then return end
    self.historyKey = key
    self.historyList:clear()
    if not data then return end
    local elapsed = getTimestampMs() - data.receivedAt
    for i = #data.audit, 1, -1 do
        local entry = data.audit[i]
        local automatic = AUTOMATIC_ACTIONS[entry.action] == true or entry.actor == "unknown"
        if (showAuto or not automatic)
            and (contains(entry.actor, search) or contains(entry.detail, search)
                or contains(entry.zoneId, search) or contains(actionLabel(entry.action), search)) then
            local row = ZRZ.deepCopy(entry)
            row.age = ageText((tonumber(data.now) or 0) - (tonumber(entry.at) or 0) + elapsed)
            self.historyList:addItem(tostring(entry.action), row)
        end
    end
end

function ZRZ_AdminZonePicker:onRequestHistory()
    C.sendRequest("requestHistory", {})
end

-- Backups tab ---------------------------------------------------------------

function ZRZ_AdminZonePicker:createBackupsTab(y, bottomY)
    local pad = UI_BORDER_SPACING
    local T = TAB_BACKUPS

    local label1 = self:own(T, addLabel(self, pad, y, getText("UI_ZRZ_Backup_Info1")))
    local label2 = self:own(T, addLabel(self, pad, label1:getBottom() + 2, getText("UI_ZRZ_Backup_Info2")))

    local listY = label2:getBottom() + 8
    local buttonY = bottomY - BUTTON_HGT - pad
    self.backupList = ISScrollingListBox:new(pad, listY, self.width - pad * 2, buttonY - pad - listY)
    self.backupList:setFont(UIFont.Small, 2)
    self.backupList.itemheight = LINE_HGT * 2 + 4
    self.backupList.doDrawItem = self.doDrawBackup
    self:addChild(self.backupList)
    self:own(T, self.backupList)

    local create = self:own(T, addButton(self, pad, buttonY, "UI_ZRZ_Backup_Create", self.onCreateBackup, 140))
    self.restoreButton = self:own(T, addButton(self, create:getRight() + pad, buttonY, "UI_ZRZ_Backup_Restore", self.onRestoreBackup, 140))
    self:own(T, addButton(self, self.restoreButton:getRight() + pad, buttonY, "UI_servers_refresh", self.onRequestHistory, 100))
end

local function reasonLabel(reason)
    return textOr("UI_ZRZ_BackupReason_" .. tostring(reason), tostring(reason))
end

function ZRZ_AdminZonePicker:doDrawBackup(y, item, alt)
    local row = item.item
    if self.selected == item.index then
        self:drawRect(0, y, self.width, item.height, 0.3, 0.55, 0.16, 0.16)
    elseif alt then
        self:drawRect(0, y, self.width, item.height, 0.08, 1, 1, 1)
    end
    local head = "#" .. tostring(row.id) .. "  -  " .. row.age .. "  -  " .. reasonLabel(row.reason)
    self:drawText(head, 8, y + 2, 0.55, 0.85, 1, 1, UIFont.Small)
    local detail = getText("UI_ZRZ_Backup_Detail", tostring(row.actor or "?"), tostring(row.zones or 0),
        tostring(row.templates or 0), tostring(row.presets or 0))
    self:drawText(detail, 16, y + 2 + LINE_HGT, 0.85, 0.85, 0.85, 1, UIFont.Small)
    return y + item.height
end

function ZRZ_AdminZonePicker:populateBackups()
    local data = ZRZ_AdminZonePicker.historyData
    local key = tostring(data and data.receivedAt) .. "|" .. tostring(math.floor(getTimestampMs() / 30000))
    if key == self.backupsKey then return end
    self.backupsKey = key
    local selected = self.backupList.items[self.backupList.selected]
    local selectedId = selected and selected.item.id or nil
    self.backupList:clear()
    if not data then return end
    local elapsed = getTimestampMs() - data.receivedAt
    for i = #data.backups, 1, -1 do
        local row = ZRZ.deepCopy(data.backups[i])
        row.age = ageText((tonumber(data.now) or 0) - (tonumber(row.at) or 0) + elapsed)
        self.backupList:addItem("#" .. tostring(row.id), row)
    end
    self.backupList.selected = #self.backupList.items > 0 and 1 or -1
    for i, item in ipairs(self.backupList.items) do
        if item.item.id == selectedId then self.backupList.selected = i end
    end
end

function ZRZ_AdminZonePicker:onCreateBackup()
    C.sendRequest("createBackup", {})
end

function ZRZ_AdminZonePicker:onRestoreBackup()
    local item = self.backupList.items[self.backupList.selected]
    if not item then return end
    local row = item.item
    local text = getText("UI_ZRZ_Backup_Confirm", "#" .. tostring(row.id), row.age, tostring(row.zones or 0))
    local w, h = 460, 170
    local core = getCore()
    local modal = ISModalDialog:new((core:getScreenWidth() - w) / 2, (core:getScreenHeight() - h) / 2, w, h,
        text, true, nil, function(_, button)
            if button and button.internal == "YES" then
                C.sendRequest("restoreBackup", {
                    backupId = row.id,
                    expectedStateRevision = C.getSnapshot().stateRevision,
                })
            end
        end)
    modal:initialise()
    modal:addToUIManager()
    modal:setAlwaysOnTop(true)
end

-- Window --------------------------------------------------------------------

function ZRZ_AdminZonePicker:setTab(tab)
    self.tab = tab
    for id, widgets in pairs(self.tabWidgets) do
        for _, widget in ipairs(widgets) do widget:setVisible(id == tab) end
    end
    for id, button in pairs(self.tabButtons) do
        if id == tab then
            button.backgroundColor = { r = 0.55, g = 0.16, b = 0.16, a = 0.9 }
        else
            button.backgroundColor = { r = 0, g = 0, b = 0, a = 1 }
        end
    end
    if tab ~= TAB_ZONES then self:onRequestHistory() end
end

function ZRZ_AdminZonePicker:onTab(button)
    self:setTab(button.internal)
end

function ZRZ_AdminZonePicker:prerender()
    ISPanel.prerender(self)
    if self.tab == TAB_ZONES then
        self:populateZones()
        local zone = self:getSelectedZone()
        self.editButton:setEnable(zone ~= nil)
        self.gotoButton:setEnable(zone ~= nil)
        self.duplicateButton:setEnable(canDuplicate(zone))
        if #self.listbox.items == 0 then
            self:drawTextCentre(getText("UI_ZRZ_AdminNoZones"), self.width / 2, self.listbox.y + 12, 0.8, 0.85, 0.8, 1, UIFont.Small)
        end
    elseif self.tab == TAB_HISTORY then
        self:populateHistory()
        if #self.historyList.items == 0 then
            self:drawTextCentre(getText("UI_ZRZ_History_Empty"), self.width / 2, self.historyList.y + 12, 0.8, 0.85, 0.8, 1, UIFont.Small)
        end
    else
        self:populateBackups()
        self.restoreButton:setEnable(self.backupList.items[self.backupList.selected] ~= nil)
        if #self.backupList.items == 0 then
            self:drawTextCentre(getText("UI_ZRZ_Backup_Empty"), self.width / 2, self.backupList.y + 12, 0.8, 0.85, 0.8, 1, UIFont.Small)
        end
    end
end

function ZRZ_AdminZonePicker:onClose()
    self:removeFromUIManager()
    ZRZ_AdminZonePicker.instance = nil
end

function ZRZ_AdminZonePicker.open()
    C.sendRequest("requestSnapshot", {})
    if ZRZ_AdminZonePicker.instance then
        ZRZ_AdminZonePicker.instance:onClose()
    end
    local w, h = 660, 540
    local core = getCore()
    local ui = ZRZ_AdminZonePicker:new((core:getScreenWidth() - w) / 2, (core:getScreenHeight() - h) / 2, w, h)
    ui:initialise()
    ui:instantiate()
    ui:addToUIManager()
    ui:setAlwaysOnTop(true)
    ZRZ_AdminZonePicker.instance = ui
end

local function onHistoryCommand(module, command, args)
    if module ~= ZRZ.MODULE or command ~= "history" then return end
    args = args or {}
    ZRZ_AdminZonePicker.historyData = {
        receivedAt = getTimestampMs(),
        now = tonumber(args.now) or 0,
        audit = type(args.audit) == "table" and args.audit or {},
        backups = type(args.backups) == "table" and args.backups or {},
    }
end
Events.OnServerCommand.Add(onHistoryCommand)

local originalCreate = ISAdminPanelUI.create
function ISAdminPanelUI:create()
    originalCreate(self)
    if self.zrzAdminButton then return end

    local oldCancelY = self.cancel:getY()
    self.zrzAdminButton = ISButton:new(self.cancel:getX(), oldCancelY, self.cancel:getWidth(), self.cancel:getHeight(), getText("UI_ZRZ_AdminPanelButton"), self, ISAdminPanelUI.onOptionMouseDown)
    self.zrzAdminButton.internal = "ZRZ_ADMIN"
    self.zrzAdminButton:initialise()
    self.zrzAdminButton:instantiate()
    self.zrzAdminButton.borderColor = self.buttonBorderColor
    self.zrzAdminButton.tooltip = getText("UI_ZRZ_AdminPanelTooltip")
    self:addChild(self.zrzAdminButton)

    self.cancel:setY(oldCancelY + self.zrzAdminButton:getHeight() + UI_BORDER_SPACING)
    self:setHeight(self.cancel:getBottom() + UI_BORDER_SPACING + 1)
end

local originalUpdateButtons = ISAdminPanelUI.updateButtons
function ISAdminPanelUI:updateButtons()
    originalUpdateButtons(self)
    if self.zrzAdminButton then
        self.zrzAdminButton.enable = getPlayer() and getPlayer():getRole() and (
            getPlayer():getRole():hasCapability(Capability.CanSetupSafehouses) or
            getPlayer():getRole():hasCapability(Capability.CanSetupNonPVPZone)
        ) or false
    end
end

local originalMouseDown = ISAdminPanelUI.onOptionMouseDown
function ISAdminPanelUI:onOptionMouseDown(button, x, y)
    if button.internal == "ZRZ_ADMIN" then
        ZRZ_AdminZonePicker.open()
        self:updateButtons()
        return
    end
    return originalMouseDown(self, button, x, y)
end
