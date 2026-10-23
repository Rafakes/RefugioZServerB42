if isServer() and not isClient() then return end

require "ISUI/AdminPanel/ISAdminPanelUI"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISScrollingListBox"

local ZRZ = ZonesRefugioZ
if ZRZ._adminPanelLoaded then return end
ZRZ._adminPanelLoaded = true

local C = ZRZ.Client
local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local UI_BORDER_SPACING = 10
local BUTTON_HGT = FONT_HGT_SMALL + 6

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

ZRZ_AdminZonePicker = ISPanel:derive("ZRZ_AdminZonePicker")

function ZRZ_AdminZonePicker:new(x, y, w, h)
    local o = ISPanel.new(self, x, y, w, h)
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.9 }
    o.borderColor = { r = 0.60, g = 0.18, b = 0.18, a = 1 }
    o.moveWithMouse = true
    return o
end

function ZRZ_AdminZonePicker:createChildren()
    ISPanel.createChildren(self)

    self.titleLabel = ISLabel:new(UI_BORDER_SPACING, UI_BORDER_SPACING, 20, getText("UI_ZRZ_AdminPickerTitle"), 1, 1, 1, 1, UIFont.Medium, true)
    self.titleLabel:initialise()
    self:addChild(self.titleLabel)

    self.hintLabel = ISLabel:new(UI_BORDER_SPACING, self.titleLabel:getBottom() + 6, 20, getText("UI_ZRZ_AdminPickerHint"), 0.8, 0.85, 0.8, 1, UIFont.Small, true)
    self.hintLabel:initialise()
    self:addChild(self.hintLabel)

    local listY = self.hintLabel:getBottom() + UI_BORDER_SPACING
    local listH = self.height - listY - UI_BORDER_SPACING * 3 - BUTTON_HGT
    self.listbox = ISScrollingListBox:new(UI_BORDER_SPACING, listY, self.width - UI_BORDER_SPACING * 2, listH)
    self.listbox:setFont(UIFont.Small, 2)
    self.listbox.doDrawItem = self.doDrawItem
    self.listbox.onMouseDoubleClick = function(list)
        local item = list.items[list.selected]
        if item then self:onEditRules() end
    end
    self:addChild(self.listbox)

    local buttonY = self.listbox:getBottom() + UI_BORDER_SPACING
    self.editButton = ISButton:new(UI_BORDER_SPACING, buttonY, 120, BUTTON_HGT, getText("UI_ZRZ_AdminEditRules"), self, self.onEditRules)
    self.editButton:initialise()
    self:addChild(self.editButton)

    self.refreshButton = ISButton:new(self.editButton:getRight() + UI_BORDER_SPACING, buttonY, 100, BUTTON_HGT, getText("UI_servers_refresh"), self, self.onRefresh)
    self.refreshButton:initialise()
    if self.refreshButton.setTooltip then
        self.refreshButton:setTooltip(getText("UI_ZRZ_AdminReloadTooltip"))
    end
    self:addChild(self.refreshButton)

    self.closeButton = ISButton:new(self.width - UI_BORDER_SPACING - 100, buttonY, 100, BUTTON_HGT, getText("UI_Close"), self, self.onClose)
    self.closeButton:initialise()
    self:addChild(self.closeButton)
end

function ZRZ_AdminZonePicker:doDrawItem(y, item, alt)
    local zone = item.item
    if self.selected == item.index then
        self:drawRect(0, y, self.width, item.height, 0.3, 0.55, 0.16, 0.16)
    elseif self.mouseoverselected == item.index then
        self:drawRect(0, y, self.width, item.height, 0.2, 1, 1, 1)
    end
    local text = tostring(zone.name or "")
    local presentation = zone.rules and zone.rules.presentation or {}
    text = text .. " [" .. getText("UI_ZRZ_Danger_" .. tostring(presentation.danger or "low")) .. "]"
    if zone.enabled == false then
        text = text .. getText("UI_ZRZ_DisabledTag")
    end
    self:drawText(text, 8, y + 2, 1, 1, 1, 1, UIFont.Small)
    return y + item.height
end

function ZRZ_AdminZonePicker:getSelectedZone()
    local item = self.listbox.items[self.listbox.selected]
    return item and item.item or nil
end

function ZRZ_AdminZonePicker:populateList()
    local selectedId = self:getSelectedZone() and self:getSelectedZone().id or nil
    self.listbox:clear()
    for _, zone in ipairs(zonesArray()) do
        self.listbox:addItem(tostring(zone.name or ""), zone)
    end
    if selectedId then
        for i, item in ipairs(self.listbox.items) do
            if item.item.id == selectedId then
                self.listbox.selected = i
                break
            end
        end
    elseif #self.listbox.items > 0 then
        self.listbox.selected = 1
    end
end

function ZRZ_AdminZonePicker:prerender()
    ISPanel.prerender(self)
    self:populateList()
    self.editButton:setEnable(self:getSelectedZone() ~= nil)
    if #self.listbox.items == 0 then
        self:drawTextCentre(getText("UI_ZRZ_AdminNoZones"), self.width / 2, self.listbox.y + 12, 0.8, 0.85, 0.8, 1, UIFont.Small)
    end
end

function ZRZ_AdminZonePicker:onEditRules()
    local zone = self:getSelectedZone()
    if zone and ZRZ_RulesEditor then
        ZRZ_RulesEditor.open(zone.id)
    end
end

function ZRZ_AdminZonePicker:onRefresh()
    C.sendRequest("reloadEditableData", {})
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
    local w, h = 460, 430
    local core = getCore()
    local ui = ZRZ_AdminZonePicker:new((core:getScreenWidth() - w) / 2, (core:getScreenHeight() - h) / 2, w, h)
    ui:initialise()
    ui:instantiate()
    ui:addToUIManager()
    ui:setAlwaysOnTop(true)
    ZRZ_AdminZonePicker.instance = ui
end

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
