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
local WINDOW_PAD = 16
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

-- Aparece para todo jogador com cargo user, mesmo com a ampliacao de user
-- desligada no sandbox. Apoiador, staff e admin nao veem.
local function shouldShowPrompt(panelOrWindow)
    local RSE = BetterSafehouse and BetterSafehouse.Expansion or nil
    if not RSE or not RSE.getPlayerRoleName or not RSE.isUserRoleName then return false end
    if RSE.isEnabled and not RSE.isEnabled() then return false end

    local playerObj = getLocalPlayer(panelOrWindow)
    if not playerObj then return false end
    if RSE.isStrictAdmin and RSE.isStrictAdmin(playerObj) then return false end

    return RSE.isUserRoleName(RSE.getPlayerRoleName(playerObj)) == true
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

local function getWidthForPrompt(minWidth, pad)
    local requiredWidth = minWidth
    if getTextManager and getTextManager() and getTextManager().MeasureStringX then
        local ok, textWidth = pcall(function()
            return getTextManager():MeasureStringX(UIFont.Small, text(MESSAGE_KEY, FALLBACK_MESSAGE))
        end)
        if ok and type(textWidth) == "number" then
            requiredWidth = math.max(requiredWidth, math.ceil(textWidth) + pad * 2)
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
    setVisible(label, shouldShowPrompt(parent))
end

local function patchSidePanel()
    if not BSBetterSafehousePanel or BSBetterSafehousePanel._REFZ02SupporterPromptPatched then
        return
    end
    BSBetterSafehousePanel._REFZ02SupporterPromptPatched = true

    local oldInitialise = BSBetterSafehousePanel.initialise
    if oldInitialise then
        BSBetterSafehousePanel.initialise = function(self, ...)
            self:setWidth(getWidthForPrompt(math.max(self.width or 0, SIDE_PANEL_MIN_WIDTH), SIDE_PANEL_PAD))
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
            if not shouldShowPrompt(self) then
                return oldCreateChildren(self, ...)
            end

            -- O layout original usa a largura: alarga antes de criar os filhos.
            self:setWidth(getWidthForPrompt(self.width or 430, WINDOW_PAD))
            local result = oldCreateChildren(self, ...)

            -- Linha propria abaixo dos botoes, sem depender do layout do mod.
            local promptY = self.height
            createPromptLabel(self, WINDOW_PAD, promptY, self.width - WINDOW_PAD * 2)
            self:setHeight(promptY + getPromptFontHeight() + PROMPT_BOTTOM_MARGIN)
            if getCore then
                self:setX(math.max(0, math.min(self.x, getCore():getScreenWidth() - self.width)))
                self:setY(math.max(0, math.min(self.y, getCore():getScreenHeight() - self.height)))
            end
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
