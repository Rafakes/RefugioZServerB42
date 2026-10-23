if isServer() and not isClient() then
    return
end

require "BetterSafehouse/BetterSafehouse_Expansion_Shared"
require "ISUI/ISLabel"

REFZ02 = REFZ02 or {}
REFZ02.BetterSafehousePatch = REFZ02.BetterSafehousePatch or {}

local Patch = REFZ02.BetterSafehousePatch
local MESSAGE_KEY = "IGUI_REFZ02_BetterSafehouse_UserSupporterPrompt"
local FALLBACK_MESSAGE = "Quer ampliar mais sua base? Seja apoiador"
local SIDE_PANEL_MIN_WIDTH = 370
local SIDE_PANEL_PAD = 10
local PROMPT_TOP_MARGIN = 8
local PROMPT_BOTTOM_MARGIN = 10

local function text(key, fallback)
    if getTextOrNull and getText then
        local okRaw, raw = pcall(function()
            return getTextOrNull(key)
        end)
        if okRaw and raw and raw ~= "" and raw ~= key then
            local okText, value = pcall(function()
                return getText(key)
            end)
            if okText and value and value ~= "" and value ~= key then
                return value
            end
            return raw
        end
    end
    return fallback or key
end

local function setVisible(control, visible)
    if not control then return end
    if control.setVisible then
        pcall(function()
            control:setVisible(visible == true)
        end)
    else
        control.visible = visible == true
    end
end

local function getLocalPlayer(panelOrWindow)
    if panelOrWindow and panelOrWindow.player then
        return panelOrWindow.player
    end
    if panelOrWindow and panelOrWindow.parentUI and panelOrWindow.parentUI.player then
        return panelOrWindow.parentUI.player
    end
    return getPlayer and getPlayer() or nil
end

local function isUserExpansionActive(panelOrWindow)
    local RSE = BetterSafehouse and BetterSafehouse.Expansion or nil
    if not RSE then return false end
    if RSE.isEnabled and not RSE.isEnabled() then return false end
    if RSE.isUserBorderExpansionEnabled and not RSE.isUserBorderExpansionEnabled() then return false end

    local playerObj = getLocalPlayer(panelOrWindow)
    local safehouse = panelOrWindow and (panelOrWindow.safehouse or (panelOrWindow.parentUI and panelOrWindow.parentUI.safehouse)) or nil

    if RSE.isPlayerUserBorderExpansionActiveForSafehouse and playerObj and safehouse then
        return RSE.isPlayerUserBorderExpansionActiveForSafehouse(playerObj, safehouse) == true
    end

    return RSE.isPlayerUserBorderExpansionActive and playerObj
        and RSE.isPlayerUserBorderExpansionActive(playerObj) == true
end

local function createPromptLabel(parent, x, y, width)
    if not parent or parent.REFZ02_supporterPromptLabel then
        return parent and parent.REFZ02_supporterPromptLabel or nil
    end

    local fontH = 14
    if getTextManager and getTextManager() and getTextManager().getFontHeight then
        local ok, value = pcall(function()
            return getTextManager():getFontHeight(UIFont.Small)
        end)
        if ok and type(value) == "number" and value > 0 then
            fontH = value
        end
    end

    local label = ISLabel:new(x, y, fontH, text(MESSAGE_KEY, FALLBACK_MESSAGE), 1.0, 0.82, 0.30, 1.0, UIFont.Small, true)
    label:initialise()
    if width then
        label.width = width
    end
    parent:addChild(label)
    parent.REFZ02_supporterPromptLabel = label
    return label
end

local function getPromptFontHeight()
    if getTextManager and getTextManager() and getTextManager().getFontHeight then
        local ok, value = pcall(function()
            return getTextManager():getFontHeight(UIFont.Small)
        end)
        if ok and type(value) == "number" and value > 0 then
            return value
        end
    end
    return 14
end

local function getSidePanelWidth()
    local requiredWidth = SIDE_PANEL_MIN_WIDTH
    if getTextManager and getTextManager() and getTextManager().MeasureStringX then
        local ok, textWidth = pcall(function()
            return getTextManager():MeasureStringX(UIFont.Small, text(MESSAGE_KEY, FALLBACK_MESSAGE))
        end)
        if ok and type(textWidth) == "number" then
            requiredWidth = math.max(requiredWidth, math.ceil(textWidth) + SIDE_PANEL_PAD * 2)
        end
    end
    return requiredWidth
end

local function refreshPrompt(parent)
    if not parent or not parent.REFZ02_supporterPromptLabel then return end
    local label = parent.REFZ02_supporterPromptLabel
    if label.setName then
        pcall(function()
            label:setName(text(MESSAGE_KEY, FALLBACK_MESSAGE))
        end)
    else
        label.name = text(MESSAGE_KEY, FALLBACK_MESSAGE)
    end
    setVisible(label, isUserExpansionActive(parent))
end

local function patchSidePanel()
    if not BSBetterSafehousePanel or BSBetterSafehousePanel._REFZ02SupporterPromptPatched then
        return
    end
    BSBetterSafehousePanel._REFZ02SupporterPromptPatched = true

    local oldInitialise = BSBetterSafehousePanel.initialise
    if oldInitialise then
        BSBetterSafehousePanel.initialise = function(self, ...)
            self:setWidth(math.max(self.width or 0, getSidePanelWidth()))
            local result = oldInitialise(self, ...)
            local contentHeight = self.height or 230
            local promptY = contentHeight + PROMPT_TOP_MARGIN
            createPromptLabel(
                self,
                SIDE_PANEL_PAD,
                promptY,
                math.max(120, (self.width or SIDE_PANEL_MIN_WIDTH) - SIDE_PANEL_PAD * 2)
            )
            self.REFZ02_supporterPromptPanelHeight = promptY + getPromptFontHeight() + PROMPT_BOTTOM_MARGIN
            self:setHeight(self.REFZ02_supporterPromptPanelHeight)
            refreshPrompt(self)
            if self.syncPosition then
                self:syncPosition()
            end
            return result
        end
    end

    local oldRefresh = BSBetterSafehousePanel.refresh
    if oldRefresh then
        BSBetterSafehousePanel.refresh = function(self, ...)
            local result = oldRefresh(self, ...)
            refreshPrompt(self)
            return result
        end
    end

    local oldSyncPosition = BSBetterSafehousePanel.syncPosition
    if oldSyncPosition then
        BSBetterSafehousePanel.syncPosition = function(self, ...)
            local desiredHeight = self.REFZ02_supporterPromptPanelHeight
            if desiredHeight then
                self:setHeight(desiredHeight)
            end
            local result = oldSyncPosition(self, ...)
            if desiredHeight and self.height ~= desiredHeight then
                self:setHeight(desiredHeight)
            end
            return result
        end
    end
end

local function patchExpansionWindow()
    if not BSExpansionSafehouseWindow or BSExpansionSafehouseWindow._REFZ02SupporterPromptPatched then
        return
    end
    BSExpansionSafehouseWindow._REFZ02SupporterPromptPatched = true

    local oldCreateChildren = BSExpansionSafehouseWindow.createChildren
    if oldCreateChildren then
        BSExpansionSafehouseWindow.createChildren = function(self, ...)
            local result = oldCreateChildren(self, ...)
            createPromptLabel(self, 18, 122, math.max(120, (self.width or 430) - 36))
            refreshPrompt(self)
            return result
        end
    end

    local oldUpdatePreview = BSExpansionSafehouseWindow.updatePreview
    if oldUpdatePreview then
        BSExpansionSafehouseWindow.updatePreview = function(self, ...)
            local result = oldUpdatePreview(self, ...)
            refreshPrompt(self)
            return result
        end
    end
end

function Patch.install()
    patchSidePanel()
    patchExpansionWindow()
end

local function onTickInstall()
    Patch.install()
    if (BSBetterSafehousePanel and BSBetterSafehousePanel._REFZ02SupporterPromptPatched)
        and (BSExpansionSafehouseWindow and BSExpansionSafehouseWindow._REFZ02SupporterPromptPatched) then
        Events.OnTick.Remove(onTickInstall)
    end
end

Events.OnGameStart.Add(Patch.install)
Events.OnCreatePlayer.Add(Patch.install)
Events.OnTick.Add(onTickInstall)
pcall(Patch.install)
