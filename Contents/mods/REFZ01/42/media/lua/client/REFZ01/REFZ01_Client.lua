if isServer() and not isClient() then return end

require "ISUI/ISGeneratorInfoWindow"
require "ISUI/ISButton"
require "ISUI/ISLabel"

local originalCreateChildren = ISGeneratorInfoWindow.createChildren
local originalUpdate = ISGeneratorInfoWindow.update
local originalGetRichText = ISGeneratorInfoWindow.getRichText
local confirmedStates = {}
local pendingStates = {}
local stateRequestAt = {}
local PENDING_TIMEOUT_MS = 10000
local STATE_REQUEST_INTERVAL_MS = 5000

local function nowMs()
    if getTimestampMs then return getTimestampMs() end
    return math.floor((os.time() or 0) * 1000)
end

local function notify(playerObj, text)
    if not text or text == "" then return end
    if HaloTextHelper and playerObj then
        local ok = false
        if HaloTextHelper.addText then
            ok = pcall(HaloTextHelper.addText, playerObj, text)
        end
        if not ok and HaloTextHelper.addGoodText then
            ok = pcall(HaloTextHelper.addGoodText, playerObj, text)
        end
        if ok then return end
    end
    if playerObj and playerObj.Say then
        pcall(function() playerObj:Say(text) end)
    end
end

local function setControlVisible(control, visible)
    if control and control.setVisible then
        control:setVisible(visible == true)
    end
end

local function setControlBounds(control, x, y, width, height)
    if not control then return end
    if control.setX then control:setX(x) else control.x = x end
    if control.setY then control:setY(y) else control.y = y end
    if control.setWidth then control:setWidth(width) else control.width = width end
    if height then
        if control.setHeight then control:setHeight(height) else control.height = height end
    end
end

local function generatorWindowCharacter(window)
    return window and window.character or getPlayer()
end

local function requestGeneratorState(playerObj, generator)
    local x, y, z = REFZ01.generatorCoords(generator)
    local key = REFZ01.keyFromCoords(x, y, z)
    if not key then return end

    local now = nowMs()
    local previous = stateRequestAt[key]
    if previous and now - previous < STATE_REQUEST_INTERVAL_MS then return end
    stateRequestAt[key] = now

    sendClientCommand(playerObj, REFZ01.MODULE, REFZ01.Command.RequestState, {
        x = x,
        y = y,
        z = z,
    })
end

local function clearExpiredPending(key)
    local pending = key and pendingStates[key] or nil
    if pending and pending.at and nowMs() - pending.at > PENDING_TIMEOUT_MS then
        pendingStates[key] = nil
        return nil
    end
    return pending
end

local function isInfiniteGenerator(generator)
    local x, y, z = REFZ01.generatorCoords(generator)
    local key = REFZ01.keyFromCoords(x, y, z)
    if key and confirmedStates[key] ~= nil then
        return confirmedStates[key] == true
    end
    if not generator or not generator.getModData then return false end
    local ok, modData = pcall(function() return generator:getModData() end)
    return ok and modData and modData[REFZ01.FLAG_KEY] == true
end

local function sendSetInfinite(playerObj, generator, enabled)
    local x, y, z = REFZ01.generatorCoords(generator)
    if not x then
        notify(playerObj, REFZ01.Text.GeneratorMissing)
        return
    end
    sendClientCommand(playerObj, REFZ01.MODULE, REFZ01.Command.SetInfinite, {
        x = x,
        y = y,
        z = z,
        enabled = enabled == true,
    })
end

local function onSetInfinite(window, button)
    local playerObj = generatorWindowCharacter(window)
    local generator = window and window.object
    local x, y, z = REFZ01.generatorCoords(generator)
    local key = REFZ01.keyFromCoords(x, y, z)
    local enabled = button and button.refz01Enabled == true
    if key then pendingStates[key] = { enabled = enabled, at = nowMs() } end
    sendSetInfinite(playerObj, generator, enabled)
end

local function ensureRefz01Controls(window)
    if not window or window.refz01ControlsReady then return end
    window.refz01ControlsReady = true

    window.refz01SectionLabel = ISLabel:new(0, 0, 18, REFZ01.Text.Root, 1, 1, 1, 1, UIFont.Small, true)
    window.refz01SectionLabel:initialise()
    window:addChild(window.refz01SectionLabel)

    window.refz01OnButton = ISButton:new(0, 0, 80, 24, "ON", window, onSetInfinite)
    window.refz01OnButton:initialise()
    window.refz01OnButton.refz01Enabled = true
    window.refz01OnButton.tooltip = REFZ01.Text.AdminOn
    window:addChild(window.refz01OnButton)

    window.refz01OffButton = ISButton:new(0, 0, 80, 24, "OFF", window, onSetInfinite)
    window.refz01OffButton:initialise()
    window.refz01OffButton.refz01Enabled = false
    window.refz01OffButton.tooltip = REFZ01.Text.AdminOff
    window:addChild(window.refz01OffButton)

end

local function updateRefz01Controls(window)
    if not window or not window.panel then return 0 end
    ensureRefz01Controls(window)

    local playerObj = generatorWindowCharacter(window)
    requestGeneratorState(playerObj, window.object)
    local isAdmin = REFZ01.isAdmin(playerObj)

    if not isAdmin then
        setControlVisible(window.refz01SectionLabel, false)
        setControlVisible(window.refz01OnButton, false)
        setControlVisible(window.refz01OffButton, false)

        local text = originalGetRichText(window.object, true)
        if isInfiniteGenerator(window.object) then
            text = text .. " <LINE> <LINE> <RGB:0.35,1,0.35> " .. REFZ01.Text.Enabled
        else
            text = text .. " <LINE> <LINE> <RGB:1,0.86,0.25> " .. REFZ01.Text.PlayerInfo
        end
        window.panel.maxLineWidth = 400
        window.panel.description = text
        if window.panel.doLayout then
            window.panel:doLayout()
        end
        window.refz01DesiredWidth = window.panel:getWidth()
        window:setWidth(window.panel:getWidth())
        window:setHeight(window:titleBarHeight() + window.panel:getHeight())
        return 0
    end

    local padding = 10
    local gap = 8
    local labelHeight = 18
    local buttonHeight = 24
    local panelWidth = math.max(330, window.panel:getWidth() or 300)
    window.refz01DesiredWidth = panelWidth
    local y = window:titleBarHeight() + (window.panel:getHeight() or 0) + 8

    setControlVisible(window.refz01SectionLabel, true)
    setControlVisible(window.refz01OnButton, true)
    setControlVisible(window.refz01OffButton, true)

    local genX, genY, genZ = REFZ01.generatorCoords(window.object)
    local key = REFZ01.keyFromCoords(genX, genY, genZ)
    local pending = clearExpiredPending(key)
    local active = isInfiniteGenerator(window.object)
    if window.refz01OnButton.setEnable then
        window.refz01OnButton:setEnable(not pending and not active)
    end
    if window.refz01OffButton.setEnable then
        window.refz01OffButton:setEnable(not pending and active)
    end

    local buttonY = y + labelHeight + 4
    local buttonWidth = math.floor((panelWidth - (padding * 2) - gap) / 2)
    setControlBounds(window.refz01SectionLabel, padding, y, panelWidth - (padding * 2), labelHeight)
    setControlBounds(window.refz01OnButton, padding, buttonY, buttonWidth, buttonHeight)
    setControlBounds(window.refz01OffButton, padding + buttonWidth + gap, buttonY, buttonWidth, buttonHeight)
    return labelHeight + 4 + buttonHeight + 12
end

function ISGeneratorInfoWindow:createChildren()
    originalCreateChildren(self)
    ensureRefz01Controls(self)
end

function ISGeneratorInfoWindow:update()
    originalUpdate(self)
    local extraHeight = updateRefz01Controls(self)
    if extraHeight > 0 then
        local width = math.max(self:getWidth(), self.panel:getWidth(), self.refz01DesiredWidth or 0)
        self:setWidth(width)
        self:setHeight(self:titleBarHeight() + self.panel:getHeight() + extraHeight)
    end
end

local function onServerCommand(module, command, args)
    if module ~= REFZ01.MODULE then return end
    if command == REFZ01.Command.Notice then
        pendingStates = {}
        notify(getPlayer(), args and args.message or "")
    elseif command == REFZ01.Command.State then
        local key = REFZ01.keyFromCoords(args and args.x, args and args.y, args and args.z)
        if key then
            confirmedStates[key] = args and args.enabled == true
            pendingStates[key] = nil
        end
    end
end

Events.OnServerCommand.Add(onServerCommand)