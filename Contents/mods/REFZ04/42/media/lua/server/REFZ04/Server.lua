require "REFZ04/Shared"
require "REFZ04/License"

if isClient() then return end

local NOT_INITIALIZED_MESSAGE = "Modulo nao inicializado no servidor"
local notifiedUsers = {}

local function notifyNotInitialized(player)
    if not player then return end
    local key = tostring(player:getUsername() or "")
    if key == "" then return end
    if notifiedUsers[key] then return end
    notifiedUsers[key] = true
    sendServerCommand(player, REFZ04.MODULE, "Notice", {
        message = NOT_INITIALIZED_MESSAGE,
    })
end

local function reject(player, command, reason)
    if reason == "license denied" then
        notifyNotInitialized(player)
    end
end

local function resolveDriverPart(player, args, command)
    if not player then
        reject(player, command, "missing player")
        return nil, nil
    end

    local vehicle = player:getVehicle()
    if not vehicle or not vehicle:isDriver(player) then
        reject(player, command, "player is not the driver")
        return nil, nil
    end

    local requestedId = args and tonumber(args.vehicleId)
    if not requestedId or requestedId ~= vehicle:getId() then
        reject(player, command, "vehicle id mismatch")
        return nil, nil
    end

    local part = REFZ04.getInstalledPart(vehicle)
    if not part then
        reject(player, command, "underglow kit is not installed")
        return nil, nil
    end

    REFZ04.migrateInstalledKit(vehicle, part)

    return vehicle, part
end

local Commands = {}

local function broadcastState(vehicle, state)
    if not isServer() then return end
    sendServerCommand(REFZ04.MODULE, "State", {
        vehicleId = vehicle:getId(),
        enabled = state.enabled == true,
        color = REFZ04.normalizedColorIndex(state.color),
    })
end

local function syncState(vehicle, part, state)
    vehicle:transmitPartModData(part)
    broadcastState(vehicle, state)
end

function Commands.Toggle(player, args)
    local vehicle, part = resolveDriverPart(player, args, "Toggle")
    if not vehicle then return end

    local state = REFZ04.ensureState(part)
    state.enabled = not state.enabled
    syncState(vehicle, part, state)
end

function Commands.CycleColor(player, args)
    local vehicle, part = resolveDriverPart(player, args, "CycleColor")
    if not vehicle then return end

    local direction = tonumber(args and args.direction) or 1
    direction = direction < 0 and -1 or 1

    local state = REFZ04.ensureState(part)
    local nextColor = state.color + direction
    if nextColor > #REFZ04.Colors then nextColor = 1 end
    if nextColor < 1 then nextColor = #REFZ04.Colors end
    state.color = nextColor
    syncState(vehicle, part, state)
end

function Commands.SetColor(player, args)
    local vehicle, part = resolveDriverPart(player, args, "SetColor")
    if not vehicle then return end

    local requested = tonumber(args and args.color)
    if not requested or requested ~= math.floor(requested)
            or requested < 1 or requested > #REFZ04.Colors then
        reject(player, "SetColor", "invalid color index")
        return
    end

    local state = REFZ04.ensureState(part)
    state.color = requested
    syncState(vehicle, part, state)
end

local function onClientCommand(module, command, player, args)
    if module ~= REFZ04.MODULE then return end
    if not REFZ04.License.isAuthorized() then
        reject(player, command, "license denied")
        return
    end

    local handler = Commands[command]
    if not handler then
        reject(player, command, "unknown command")
        return
    end

    handler(player, type(args) == "table" and args or {})
end

Events.OnClientCommand.Add(onClientCommand)
Events.OnPlayerDeath.Add(function(player)
    if not player then return end
    notifiedUsers[tostring(player:getUsername() or "")] = nil
end)
Events.OnDisconnect.Add(function()
    notifiedUsers = {}
end)
