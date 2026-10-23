require "REFZ03/Shared"

if not isClient() then return end

local lastActivityMs = REFZ03.nowMs()
local lastSentMs = 0
local lastSampleMs = 0
local lastMouseX, lastMouseY = nil, nil
local lastX, lastY, lastZ, lastDir = nil, nil, nil, nil

local function markActivity()
    lastActivityMs = REFZ03.nowMs()
end

-- Only a recent real input/state change produces a heartbeat, so simply
-- leaving the client open cannot keep the player active.
local function sendHeartbeat(force)
    local now = REFZ03.nowMs()
    if not force and now - lastSentMs < REFZ03.HEARTBEAT_INTERVAL_MS then return end
    if not force and now - lastActivityMs > REFZ03.HEARTBEAT_INTERVAL_MS then return end

    local player = getPlayer()
    if not player then return end
    sendClientCommand(player, REFZ03.MODULE, "Activity", {})
    lastSentMs = now
end

local function isDoingTimedAction(player)
    if not ISTimedActionQueue or not ISTimedActionQueue.isPlayerDoingAction then return false end
    local ok, doing = pcall(ISTimedActionQueue.isPlayerDoingAction, player)
    return ok and doing == true
end

local function sample()
    local now = REFZ03.nowMs()
    if now - lastSampleMs < REFZ03.SAMPLE_INTERVAL_MS then return end
    lastSampleMs = now

    if REFZ03.option("CountMouseMove", true) then
        local mx = getMouseX and getMouseX() or nil
        local my = getMouseY and getMouseY() or nil
        if lastMouseX ~= nil and (mx ~= lastMouseX or my ~= lastMouseY) then
            markActivity()
        end
        lastMouseX, lastMouseY = mx, my
    end

    local player = getPlayer()
    if player then
        local x, y, z = player:getX(), player:getY(), player:getZ()
        local dir = player:getDir() and tostring(player:getDir()) or ""
        if lastX ~= nil and (x ~= lastX or y ~= lastY or z ~= lastZ or dir ~= lastDir) then
            markActivity()
        end
        lastX, lastY, lastZ, lastDir = x, y, z, dir

        if isDoingTimedAction(player) then
            markActivity()
        end
    end

    sendHeartbeat(false)
end

local function showWarning(minutes)
    local message
    if minutes <= 1 then
        message = getText("IGUI_REFZ03_WarningOneMinute")
    else
        message = getText("IGUI_REFZ03_WarningMinutes", minutes)
    end

    local player = getPlayer()
    if player and HaloTextHelper then
        HaloTextHelper.addBadText(player, message)
    elseif player and player.setHaloNote then
        player:setHaloNote(message, 255, 80, 80, 500)
    end
    print("[REFZ03] " .. tostring(message))
end

local function onServerCommand(module, command, args)
    if module ~= REFZ03.MODULE then return end

    if command == "Warning" then
        showWarning(tonumber(args and args.minutes) or 1)
    elseif command == "Disconnect" then
        print("[REFZ03] Desconectado por inatividade (AFK)")
        if forceDisconnect then
            forceDisconnect()
        elseif disconnect then
            disconnect()
        else
            print("[REFZ03][ERRO] Nenhuma funcao de desconexao disponivel")
        end
    end
end

local function onCreatePlayer()
    markActivity()
    sendHeartbeat(true)
end

Events.OnTick.Add(sample)
Events.OnKeyPressed.Add(markActivity)
Events.OnMouseDown.Add(markActivity)
Events.OnMouseUp.Add(markActivity)
Events.OnRightMouseDown.Add(markActivity)
Events.OnRightMouseUp.Add(markActivity)
Events.OnMouseWheel.Add(markActivity)
Events.OnCreatePlayer.Add(onCreatePlayer)
Events.OnServerCommand.Add(onServerCommand)
