if not isClient() then
    return
end

require "RZ_ServerPulse/ClientPanel"

local ok, err = pcall(require, "ISUI/AdminPanel/ISAdminPanelUI")
if not ok or not ISAdminPanelUI then
    print("[RZ_ServerPulse] ISAdminPanelUI not found: " .. tostring(err))
    return
end

if ISAdminPanelUI._rzServerPulseHooked then
    return
end
ISAdminPanelUI._rzServerPulseHooked = true

local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local FONT_HGT_MEDIUM = getTextManager():getFontHeight(UIFont.Medium)
local UI_BORDER_SPACING = 10
local BUTTON_HGT = FONT_HGT_SMALL + 6
local COLUMN_COUNT = 2

local function buttonTitle()
    local key = getText("UI_RZSP_AdminButton")
    if key == "UI_RZSP_AdminButton" then
        return "Server Pulse"
    end
    return key
end

local function buttonTooltip()
    local key = getText("UI_RZSP_AdminButtonTooltip")
    if key == "UI_RZSP_AdminButtonTooltip" then
        return "Open the live server lag monitor."
    end
    return key
end

local function relayoutButtons(self)
    if not self.cancel then
        return
    end

    local x = UI_BORDER_SPACING + 1
    local y = FONT_HGT_MEDIUM + UI_BORDER_SPACING * 2 + 1
    local width = self.cancel:getWidth()
    local bottom = 0
    local buttons = {}
    local buttonValue = 0

    for _, child in pairs(self:getChildren()) do
        if child ~= self.cancel and child.internal and child.title ~= nil then
            width = math.max(width, child:getWidth())
            table.insert(buttons, child)
        end
    end

    table.sort(buttons, function(a, b)
        return string.sort(tostring(b.title or ""), tostring(a.title or ""))
    end)

    for _, child in ipairs(buttons) do
        child:setWidth(width)
        child:setX(x + math.fmod(buttonValue, COLUMN_COUNT) * (width + UI_BORDER_SPACING))
        child:setY(y + math.floor(buttonValue / COLUMN_COUNT) * (BUTTON_HGT + UI_BORDER_SPACING))
        bottom = math.max(bottom, child:getBottom())
        buttonValue = buttonValue + 1
    end

    self:setWidth(x * 2 + width * COLUMN_COUNT + UI_BORDER_SPACING * (COLUMN_COUNT - 1))
    self.cancel:setX((self:getWidth() - self.cancel:getWidth()) / 2)
    self.cancel:setY(bottom + UI_BORDER_SPACING)
    self:setHeight(self.cancel:getBottom() + UI_BORDER_SPACING + 1)
end

local originalCreate = ISAdminPanelUI.create
ISAdminPanelUI.create = function(self, ...)
    originalCreate(self, ...)

    if self.serverPulseBtn then
        return
    end

    local btn = ISButton:new(self.cancel:getX(), self.cancel:getY(), self.cancel:getWidth(), BUTTON_HGT, buttonTitle(), self, ISAdminPanelUI.onOptionMouseDown)
    btn.internal = "SERVERPULSE"
    btn:initialise()
    btn:instantiate()
    btn.borderColor = self.buttonBorderColor
    btn.tooltip = buttonTooltip()
    self:addChild(btn)

    self.serverPulseBtn = btn
    relayoutButtons(self)
end

local originalUpdateButtons = ISAdminPanelUI.updateButtons
ISAdminPanelUI.updateButtons = function(self, ...)
    local result = originalUpdateButtons(self, ...)
    if self.serverPulseBtn then
        self.serverPulseBtn.enable = true
        relayoutButtons(self)
    end
    return result
end

local originalOnOptionMouseDown = ISAdminPanelUI.onOptionMouseDown
ISAdminPanelUI.onOptionMouseDown = function(self, button, x, y, ...)
    if button and button.internal == "SERVERPULSE" then
        if RZ_ServerPulse and RZ_ServerPulse.Client and RZ_ServerPulse.Client.OpenPanel then
            RZ_ServerPulse.Client.OpenPanel()
        end
    end
    return originalOnOptionMouseDown(self, button, x, y, ...)
end
