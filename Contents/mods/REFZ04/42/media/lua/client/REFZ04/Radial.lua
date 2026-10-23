require "REFZ04/Shared"
require "Vehicles/ISUI/ISVehicleMenu"

local probeSent = false

local function icon(name)
    return getTexture("media/textures/REFZ04_Icon_" .. name .. ".png")
end

local function probeServer(player)
    if probeSent or not player then return end
    probeSent = true
    sendClientCommand(player, REFZ04.MODULE, "Probe", {})
end

local function requestToggle(player, vehicle)
    if not player or not vehicle then return end
    sendClientCommand(player, REFZ04.MODULE, "Toggle", { vehicleId = vehicle:getId() })
end

local function requestCycleColor(player, vehicle, direction)
    if not player or not vehicle then return end
    sendClientCommand(player, REFZ04.MODULE, "CycleColor", {
        vehicleId = vehicle:getId(),
        direction = direction,
    })
end

local function requestSetColor(player, vehicle, colorIndex)
    if not player or not vehicle then return end
    sendClientCommand(player, REFZ04.MODULE, "SetColor", {
        vehicleId = vehicle:getId(),
        color = colorIndex,
    })
end

-- Same display steps the vanilla radial menus use (see ISEmoteRadialMenu:display).
-- The menu is hidden by the click that selected a slice, so a submenu has to be
-- refilled and shown again from inside the slice command.
local function displayMenu(playerObj, menu)
    local playerNum = playerObj:getPlayerNum()
    menu:setX(getPlayerScreenLeft(playerNum) + getPlayerScreenWidth(playerNum) / 2 - menu:getWidth() / 2)
    menu:setY(getPlayerScreenTop(playerNum) + getPlayerScreenHeight(playerNum) / 2 - menu:getHeight() / 2)
    menu:addToUIManager()
    menu.sounds.undisplay = "UIVehicleMenuClose"

    if JoypadState.players[playerNum + 1] then
        menu:setHideWhenButtonReleased(Joypad.DPadUp)
        setJoypadFocus(playerNum, menu)
        playerObj:setJoypadIgnoreAimUntilCentered(true)
    end
end

-- Returns vehicle, part, state while the player is still the driver of a
-- vehicle with the kit installed.
local function resolveKit(playerObj)
    local vehicle = playerObj and playerObj:getVehicle()
    if not vehicle or not vehicle:isDriver(playerObj) then return nil end

    local part = REFZ04.getInstalledPart(vehicle)
    if not part then return nil end

    return vehicle, part, REFZ04.readState(part)
end

local showNeonMenu
local showColorMenu

local function colorName(colorIndex)
    return getText("IGUI_REFZ04_Color_" .. REFZ04.Colors[colorIndex].key)
end

local function showVehicleMenu(playerObj)
    ISVehicleMenu.showRadialMenu(playerObj)
end

showColorMenu = function(playerObj)
    local vehicle = resolveKit(playerObj)
    if not vehicle then return end

    local menu = getPlayerRadialMenu(playerObj:getPlayerNum())
    menu:clear()

    for index, color in ipairs(REFZ04.Colors) do
        menu:addSlice(
            getText("IGUI_REFZ04_Color_" .. color.key),
            icon("Color_" .. color.key),
            requestSetColor,
            playerObj,
            vehicle,
            index
        )
    end
    menu:addSlice(getText("IGUI_REFZ04_Back"), icon("Back"), showNeonMenu, playerObj)

    displayMenu(playerObj, menu)
end

showNeonMenu = function(playerObj)
    local vehicle, _, state = resolveKit(playerObj)
    if not vehicle then return end

    local enabled = state and state.enabled == true
    local colorIndex = REFZ04.normalizedColorIndex(state and state.color)

    local menu = getPlayerRadialMenu(playerObj:getPlayerNum())
    menu:clear()

    menu:addSlice(
        getText(enabled and "IGUI_REFZ04_TurnOff" or "IGUI_REFZ04_TurnOn"),
        icon(enabled and "NeonOff" or "Neon"),
        requestToggle,
        playerObj,
        vehicle
    )
    menu:addSlice(
        getText("IGUI_REFZ04_ChooseColor", colorName(colorIndex)),
        icon("Color_" .. REFZ04.Colors[colorIndex].key),
        showColorMenu,
        playerObj
    )
    menu:addSlice(getText("IGUI_REFZ04_PrevColor"), icon("Prev"), requestCycleColor, playerObj, vehicle, -1)
    menu:addSlice(getText("IGUI_REFZ04_NextColor"), icon("Next"), requestCycleColor, playerObj, vehicle, 1)
    menu:addSlice(getText("IGUI_REFZ04_Back"), icon("Back"), showVehicleMenu, playerObj)

    displayMenu(playerObj, menu)
end

local function addREFZ04Slices(playerObj, vehicle, menu)
    if not playerObj or not vehicle or not menu then return end
    if not resolveKit(playerObj) then return end

    menu:addSlice(getText("IGUI_REFZ04_Neon"), icon("Neon"), showNeonMenu, playerObj)
end

if not REFZ04.radialPatched then
    REFZ04.radialPatched = true
    local originalShowRadialMenu = ISVehicleMenu.showRadialMenu

    function ISVehicleMenu.showRadialMenu(playerObj)
        originalShowRadialMenu(playerObj)

        if not playerObj then return end
        probeServer(playerObj)
        local vehicle = playerObj:getVehicle()
        if not vehicle then return end

        addREFZ04Slices(playerObj, vehicle, getPlayerRadialMenu(playerObj:getPlayerNum()))
    end
end

if Events.OnCreatePlayer then
    Events.OnCreatePlayer.Add(function(_, playerObj)
        probeServer(playerObj or getPlayer())
    end)
end
