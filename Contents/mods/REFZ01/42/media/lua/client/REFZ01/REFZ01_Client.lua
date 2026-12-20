if isServer() and not isClient() then return end

require "ISUI/ISGeneratorInfoWindow"
require "ISUI/ISButton"
require "ISUI/ISLabel"

-- RZ_UIKit is a SOFT dependency (client only): with it the buttons and colours follow the
-- server look; without it the window stays vanilla. Ask first so a missing kit never logs a
-- failed require.
local function uiKitActive()
    if not getActivatedMods then return nil end
    local ok, result = pcall(function()
        local mods = getActivatedMods()
        for i = 0, mods:size() - 1 do
            if mods:get(i) == "RZ_UIKit" then return true end
        end
        return false
    end)
    if not ok then return nil end
    return result
end
if uiKitActive() ~= false then
    pcall(require, "RZUI/Tokens")
    pcall(require, "RZUI/SkinButton")
end

local originalCreateChildren = ISGeneratorInfoWindow.createChildren
local originalUpdate = ISGeneratorInfoWindow.update
local originalGetRichText = ISGeneratorInfoWindow.getRichText
local confirmedStates = {}
local pendingStates = {}
local stateRequestAt = {}
local PENDING_TIMEOUT_MS = 10000
local STATE_REQUEST_INTERVAL_MS = 5000
local POWERED_SCAN_INTERVAL_MS = 2000

-- "Show area" choice, kept for the next generator windows of this session.
local showAreaPref = false

-- Ground colours (world overlay, not UI chrome). Yellow = electricity, green = powered.
local FALLBACK_COLORS = {
    warn = { r = 0.95, g = 0.78, b = 0.25 }, -- rzui-lint: ok (fallback without RZ_UIKit)
    good = { r = 0.36, g = 0.78, b = 0.42 }, -- rzui-lint: ok (fallback without RZ_UIKit)
    label = { r = 0.72, g = 0.72, b = 0.75 }, -- rzui-lint: ok (fallback without RZ_UIKit)
}
local AREA_FILL_ALPHA = 0.14
local AREA_EDGE_ALPHA = 0.55

local function color(name)
    local c = RZUI and RZUI.T and RZUI.T.color and RZUI.T.color[name]
    return c or FALLBACK_COLORS[name] or FALLBACK_COLORS.label
end

local function richColor(name)
    local c = color(name)
    return string.format(" <RGB:%.2f,%.2f,%.2f> ", c.r, c.g, c.b)
end

local function nowMs()
    if getTimestampMs then return getTimestampMs() end
    return math.floor((os.time() or 0) * 1000)
end

local function notify(playerObj, key)
    local text = REFZ01.tr(key)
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

-- ---------------------------------------------------------------- area

local function playerFloor(playerObj)
    return math.floor(tonumber(playerObj and playerObj:getZ()) or 0)
end

--- Floors this generator powers, clamped like IsoGenerator.get{Min,Max}AffectedLevel.
local function affectedLevels(generator, genZ)
    local _, vertical = REFZ01.generatorRange()
    local minZ = math.max(-32, genZ - vertical)
    local maxZ = math.min(31, genZ + vertical)
    if generator and generator.getMinAffectedLevel then
        local okMin, vMin = pcall(function() return generator:getMinAffectedLevel() end)
        local okMax, vMax = pcall(function() return generator:getMaxAffectedLevel() end)
        if okMin and okMax and vMin and vMax then minZ, maxZ = vMin, vMax end
    end
    return minZ, maxZ
end

local function exteriorAllowed()
    local sv = SandboxVars or {}
    return sv.AllowExteriorGenerator ~= false
end

local function isExterior(square)
    if not square or not IsoFlagType then return false end
    if square.has then
        local ok, v = pcall(function() return square:has(IsoFlagType.exterior) end)
        if ok then return v == true end
    end
    if square.Is then
        local ok, v = pcall(function() return square:Is(IsoFlagType.exterior) end)
        if ok then return v == true end
    end
    return false
end

--- True for objects the generator would bill: same filter as IsoGenerator.setSurroundingElectricity
--- (plugged in, consumption above zero, not outside when exterior generators are off).
local function isPoweredAppliance(obj, generator)
    if not obj or obj == generator then return false end
    if not obj.getGeneratorPowerConsumption then return false end
    local ok, consumption = pcall(function() return obj:getGeneratorPowerConsumption() end)
    if not ok or not consumption or consumption <= 0 then return false end
    if obj.isUnplugged then
        local okU, unplugged = pcall(function() return obj:isUnplugged() end)
        if okU and unplugged then return false end
    end
    return true
end

local function scanPowered(window, generator, genX, genY, z)
    local found = {}
    local cell = getCell()
    if not cell then return found end
    local radius = REFZ01.generatorRange()
    local skipExterior = not exteriorAllowed()
    for dy = -radius, radius do
        local w = REFZ01.rowHalfWidth(radius, dy)
        for dx = -w, w do
            local square = cell:getGridSquare(genX + dx, genY + dy, z)
            if square and not (skipExterior and isExterior(square)) then
                local objects = square:getObjects()
                for i = 0, objects:size() - 1 do
                    local obj = objects:get(i)
                    if isPoweredAppliance(obj, generator) then
                        found[#found + 1] = obj
                    end
                end
            end
        end
    end
    return found
end

local function paintStrip(playerNum, x1, x2, y, z, c, alpha)
    if x2 < x1 then return end
    addAreaHighlightForPlayer(playerNum, x1, y, x2 + 1, y + 1, z, c.r, c.g, c.b, alpha)
end

--- Paints the powered circle on floor `z`: a light fill and a stronger border.
local function paintArea(playerNum, genX, genY, z)
    if addAreaHighlightForPlayer == nil then return end
    local radius = REFZ01.generatorRange()
    local c = color("warn")
    for dy = -radius, radius do
        local w = REFZ01.rowHalfWidth(radius, dy)
        local wn = math.min(REFZ01.rowHalfWidth(radius, dy - 1), REFZ01.rowHalfWidth(radius, dy + 1))
        local inner = math.min(wn, w - 1)
        local y = genY + dy
        if inner < 0 then
            paintStrip(playerNum, genX - w, genX + w, y, z, c, AREA_EDGE_ALPHA)
        else
            paintStrip(playerNum, genX - w, genX - inner - 1, y, z, c, AREA_EDGE_ALPHA)
            paintStrip(playerNum, genX - inner, genX + inner, y, z, c, AREA_FILL_ALPHA)
            paintStrip(playerNum, genX + inner + 1, genX + w, y, z, c, AREA_EDGE_ALPHA)
        end
    end
end

local function drawArea(window)
    if not window or not window.refz01ShowArea then return end
    local generator = window.object
    local genX, genY, genZ = REFZ01.generatorCoords(generator)
    if not genX then return end
    local playerObj = generatorWindowCharacter(window)
    if not playerObj then return end
    local playerNum = playerObj:getPlayerNum()
    local z = playerFloor(playerObj)
    local minZ, maxZ = affectedLevels(generator, genZ)
    window.refz01OutOfFloor = z < minZ or z > maxZ
    if window.refz01OutOfFloor then
        window.refz01Powered = nil
        return
    end

    paintArea(playerNum, genX, genY, z)

    local now = nowMs()
    if not window.refz01Powered or window.refz01PoweredZ ~= z
        or now - (window.refz01PoweredAt or 0) > POWERED_SCAN_INTERVAL_MS then
        window.refz01Powered = scanPowered(window, generator, genX, genY, z)
        window.refz01PoweredZ = z
        window.refz01PoweredAt = now
    end

    local c = color("good")
    local alive = 0
    for _, obj in ipairs(window.refz01Powered) do
        if obj:getObjectIndex() ~= -1 then
            alive = alive + 1
            obj:setHighlighted(playerNum, true, true)
            obj:setHighlightColor(playerNum, c.r, c.g, c.b, 1)
        end
    end
    window.refz01PoweredCount = alive
end

-- ---------------------------------------------------------------- text

local function formatHours(hours)
    if hours < 1 then return getText("UI_REFZ01_LessThanHour") end
    local total = math.floor(hours)
    local days = math.floor(total / 24)
    if days > 0 then
        return getText("UI_REFZ01_DaysHours", days, total - days * 24)
    end
    return getText("UI_REFZ01_Hours", total)
end

local function autonomyLine(generator, infinite)
    if infinite then return richColor("good") .. getText("UI_REFZ01_AutonomyInfinite") end
    local okA, active = pcall(function() return generator:isActivated() end)
    if not okA or not active then return richColor("label") .. getText("UI_REFZ01_AutonomyOff") end
    local okF, fuel = pcall(function() return generator:getFuel() end)
    local okP, perHour = pcall(function() return generator:getTotalPowerUsing() end)
    if not okF or not okP then return "" end
    local hours = REFZ01.hoursLeft(fuel, perHour)
    if not hours then return richColor("label") .. getText("UI_REFZ01_AutonomyOff") end
    local tone = hours < 24 and "warn" or "label"
    return richColor(tone) .. getText("UI_REFZ01_Autonomy", formatHours(hours))
end

local function buildText(window, isAdmin)
    local generator = window.object
    local infinite = isInfiniteGenerator(generator)
    local _, _, genZ = REFZ01.generatorCoords(generator)
    local radius = REFZ01.generatorRange()
    local text = originalGetRichText(generator, true)

    text = text .. " <LINE> " .. richColor("label")
    if genZ then
        local minZ, maxZ = affectedLevels(generator, genZ)
        text = text .. getText("UI_REFZ01_Range", radius, minZ, maxZ) .. " <LINE> "
    end
    local autonomy = autonomyLine(generator, infinite)
    if autonomy ~= "" then text = text .. autonomy .. " <LINE> " end

    if window.refz01ShowArea then
        if window.refz01OutOfFloor then
            text = text .. richColor("warn") .. getText("UI_REFZ01_OutOfFloor") .. " <LINE> "
        elseif window.refz01PoweredCount then
            text = text .. richColor("good")
                .. getText("UI_REFZ01_PoweredHere", window.refz01PoweredCount) .. " <LINE> "
        end
    end

    if not isAdmin then
        if infinite then
            text = text .. " <LINE> " .. richColor("good") .. REFZ01.tr(REFZ01.Text.Enabled)
        else
            text = text .. " <LINE> " .. richColor("warn") .. REFZ01.tr(REFZ01.Text.PlayerInfo)
        end
    end
    return text
end

-- ---------------------------------------------------------------- controls

local function reskin(button, kind, icon)
    if RZUI and RZUI.reskinButton then
        pcall(RZUI.reskinButton, button, "windows", kind, icon)
    end
end

local function labelFont()
    return RZUI and RZUI.T and RZUI.T.font and RZUI.T.font.body or UIFont.Small -- rzui-lint: ok (fallback without RZ_UIKit)
end

local function syncAreaButton(window)
    local button = window.refz01AreaButton
    if not button then return end
    local label = window.refz01ShowArea and getText("UI_REFZ01_HideArea") or getText("UI_REFZ01_ShowArea")
    if button.title ~= label then button:setTitle(label) end
    button.iconName = window.refz01ShowArea and "eye_off" or "eye"
end

local function onToggleArea(window)
    window.refz01ShowArea = not window.refz01ShowArea
    showAreaPref = window.refz01ShowArea
    window.refz01Powered = nil
    window.refz01PoweredCount = nil
    window.refz01OutOfFloor = nil
    syncAreaButton(window)
end

local function ensureRefz01Controls(window)
    if not window or window.refz01ControlsReady then return end
    window.refz01ControlsReady = true
    window.refz01ShowArea = showAreaPref

    window.refz01AreaButton = ISButton:new(0, 0, 160, 24, getText("UI_REFZ01_ShowArea"), window, onToggleArea)
    window.refz01AreaButton:initialise()
    window.refz01AreaButton.tooltip = getText("UI_REFZ01_ShowArea_Tip")
    window:addChild(window.refz01AreaButton)
    reskin(window.refz01AreaButton, "neutral", "eye")
    syncAreaButton(window)

    window.refz01SectionLabel = ISLabel:new(0, 0, 18, REFZ01.tr(REFZ01.Text.Root), 1, 1, 1, 1, labelFont(), true)
    window.refz01SectionLabel:initialise()
    window:addChild(window.refz01SectionLabel)

    window.refz01OnButton = ISButton:new(0, 0, 80, 24, "ON", window, onSetInfinite)
    window.refz01OnButton:initialise()
    window.refz01OnButton.refz01Enabled = true
    window.refz01OnButton.tooltip = REFZ01.tr(REFZ01.Text.AdminOn)
    window:addChild(window.refz01OnButton)
    reskin(window.refz01OnButton, "primary", "check")

    window.refz01OffButton = ISButton:new(0, 0, 80, 24, "OFF", window, onSetInfinite)
    window.refz01OffButton:initialise()
    window.refz01OffButton.refz01Enabled = false
    window.refz01OffButton.tooltip = REFZ01.tr(REFZ01.Text.AdminOff)
    window:addChild(window.refz01OffButton)
    reskin(window.refz01OffButton, "neutral", "close")
end

local PADDING = 10
local GAP = 8
local LABEL_HEIGHT = 18
local BUTTON_HEIGHT = 24

--- Lays out our controls under the info panel. Returns the extra height they need.
local function updateRefz01Controls(window)
    if not window or not window.panel or not window.object then return 0 end
    ensureRefz01Controls(window)

    local playerObj = generatorWindowCharacter(window)
    requestGeneratorState(playerObj, window.object)
    local isAdmin = REFZ01.isAdmin(playerObj)

    window.panel.maxLineWidth = 400
    window.panel.description = buildText(window, isAdmin)
    if window.panel.doLayout then
        window.panel:doLayout()
    end

    local panelWidth = math.max(isAdmin and 330 or 300, window.panel:getWidth() or 300)
    window.refz01DesiredWidth = panelWidth
    local innerWidth = panelWidth - (PADDING * 2)
    local y = window:titleBarHeight() + (window.panel:getHeight() or 0) + 4

    syncAreaButton(window)
    setControlVisible(window.refz01AreaButton, true)
    setControlBounds(window.refz01AreaButton, PADDING, y, innerWidth, BUTTON_HEIGHT)
    y = y + BUTTON_HEIGHT + GAP
    local extra = BUTTON_HEIGHT + GAP + 4

    setControlVisible(window.refz01SectionLabel, isAdmin)
    setControlVisible(window.refz01OnButton, isAdmin)
    setControlVisible(window.refz01OffButton, isAdmin)
    if not isAdmin then return extra end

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

    local buttonY = y + LABEL_HEIGHT + 4
    local buttonWidth = math.floor((innerWidth - GAP) / 2)
    setControlBounds(window.refz01SectionLabel, PADDING, y, innerWidth, LABEL_HEIGHT)
    setControlBounds(window.refz01OnButton, PADDING, buttonY, buttonWidth, BUTTON_HEIGHT)
    setControlBounds(window.refz01OffButton, PADDING + buttonWidth + GAP, buttonY, buttonWidth, BUTTON_HEIGHT)
    return extra + LABEL_HEIGHT + 4 + BUTTON_HEIGHT + 8
end

function ISGeneratorInfoWindow:createChildren()
    originalCreateChildren(self)
    ensureRefz01Controls(self)
end

function ISGeneratorInfoWindow:update()
    originalUpdate(self)
    -- the vanilla update may have closed the window (generator picked up)
    if not self.object or self.object:getObjectIndex() == -1 then return end
    local extraHeight = updateRefz01Controls(self)
    if extraHeight > 0 then
        local width = math.max(self:getWidth(), self.panel:getWidth(), self.refz01DesiredWidth or 0)
        self:setWidth(width)
        self:setHeight(self:titleBarHeight() + self.panel:getHeight() + extraHeight)
    end
end

-- Called through ISCollapsableWindow at call time so frame skins that wrap it keep working.
function ISGeneratorInfoWindow:prerender()
    ISCollapsableWindow.prerender(self)
    local ok, err = pcall(drawArea, self)
    if not ok then
        self.refz01ShowArea = false
        print("[REFZ01] area overlay error: " .. tostring(err))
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
