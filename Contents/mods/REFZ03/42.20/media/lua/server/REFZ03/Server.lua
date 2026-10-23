require "REFZ03/Shared"

-- B42 clients may load server Lua while joining a multiplayer game.
if not isServer() then return end

local LOG_FILE = "RefugioZ/REFZ03_afk.log"
local CHECK_INTERVAL_SECONDS = 5
local WARNING_REPEAT_SECONDS = 60
-- If the client is still online this long after the kick order, it ignored it.
local KICK_CONFIRM_SECONDS = 60

local states = {}
local lastCheckAt = 0

local function safeCall(fn)
    local ok, value = pcall(fn)
    if ok then return value end
    return nil
end

local function playerName(player)
    return tostring(safeCall(function() return player:getUsername() end) or "?")
end

local function playerKey(player)
    return string.lower(playerName(player))
end

local function playerSteam(player)
    local function valid(value)
        local text = value ~= nil and tostring(value) or ""
        if text:match("^%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d$") then return text end
        return nil
    end
    if player.getSteamIDString then
        local steam = valid(safeCall(function() return player:getSteamIDString() end))
        if steam then return steam end
    end
    if getSteamIDFromUsername then
        local steam = valid(safeCall(function() return getSteamIDFromUsername(player:getUsername()) end))
        if steam then return steam end
    end
    return "unknown"
end

local function isAdmin(player)
    return safeCall(function()
        local role = player:getRole()
        return role and role:hasAdminPower()
    end) == true
end

local function exemptUsers()
    local list = {}
    for name in tostring(REFZ03.option("ExemptUsers", "")):gmatch("[^,;%s]+") do
        list[string.lower(name)] = true
    end
    return list
end

local function isAsleep(player)
    return safeCall(function() return player:isAsleep() end) == true
end

local function writeLog(event, player, extra)
    local line = string.format("[%s] %s user=%s steam=%s%s",
        os.date("%Y-%m-%d %H:%M:%S"), event, playerName(player), playerSteam(player),
        extra and (" " .. extra) or "")
    print("[REFZ03] " .. line)

    if not REFZ03.option("LogToFile", true) then return end
    local ok, writer = pcall(getFileWriter, LOG_FILE, true, true)
    if ok and writer then
        writer:write(line .. "\n")
        writer:close()
    end
end

local function newState(now)
    return { lastActivity = now, lastWarning = nil, kickSentAt = nil, ignoredLogged = false }
end

local function touch(player, now)
    local key = playerKey(player)
    local state = states[key]
    if not state then
        states[key] = newState(now)
        return
    end
    state.lastActivity = now
    state.lastWarning = nil
    -- A kicked player keeps the state until the connection drops, so a
    -- heartbeat sent before the disconnect must not cancel the kick check.
end

local function onClientCommand(module, command, player)
    if module ~= REFZ03.MODULE or command ~= "Activity" or not player then return end
    touch(player, os.time())
end

local function checkPlayer(player, now, cfg)
    local key = playerKey(player)
    local state = states[key]
    if not state then
        state = newState(now)
        states[key] = state
    end

    -- Server-side observation: movement and sleeping count as activity even
    -- if a client heartbeat got lost.
    local x = safeCall(function() return player:getX() end)
    local y = safeCall(function() return player:getY() end)
    local z = safeCall(function() return player:getZ() end)
    if state.x ~= nil and (x ~= state.x or y ~= state.y or z ~= state.z) then
        touch(player, now)
    end
    state.x, state.y, state.z = x, y, z

    local exempt = (cfg.exemptAdmins and isAdmin(player))
        or cfg.exemptUsers[key]
        or (cfg.sleepCounts and isAsleep(player))
    if exempt then
        touch(player, now)
        return
    end

    if state.kickSentAt then
        if not state.ignoredLogged and now - state.kickSentAt >= KICK_CONFIRM_SECONDS then
            writeLog("KICK_IGNORADO", player, "(cliente nao desconectou; ordem reenviada)")
            state.ignoredLogged = true
            sendServerCommand(player, REFZ03.MODULE, "Disconnect", {})
        end
        return
    end

    local idle = now - state.lastActivity
    local remaining = cfg.timeout - idle

    if idle >= cfg.timeout then
        sendServerCommand(player, REFZ03.MODULE, "Disconnect", {})
        state.kickSentAt = now
        writeLog("KICK", player, string.format("parado=%dmin", math.floor(idle / 60)))
    elseif cfg.warning > 0 and remaining <= cfg.warning then
        if not state.lastWarning or now - state.lastWarning >= WARNING_REPEAT_SECONDS then
            local minutes = math.max(1, math.ceil(remaining / 60))
            sendServerCommand(player, REFZ03.MODULE, "Warning", { minutes = minutes })
            if not state.lastWarning then
                writeLog("AVISO", player, string.format("kick_em=%dmin", minutes))
            end
            state.lastWarning = now
        end
    end
end

local function checkPlayers()
    local now = os.time()
    if now - lastCheckAt < CHECK_INTERVAL_SECONDS then return end
    lastCheckAt = now

    if not REFZ03.option("Enabled", true) then return end

    local timeout = math.max(5, tonumber(REFZ03.option("TimeoutMinutes", REFZ03.DEFAULT_TIMEOUT_MINUTES))
        or REFZ03.DEFAULT_TIMEOUT_MINUTES) * 60
    local warning = math.max(0, tonumber(REFZ03.option("WarningMinutes", REFZ03.DEFAULT_WARNING_MINUTES))
        or REFZ03.DEFAULT_WARNING_MINUTES) * 60
    if warning >= timeout then
        warning = math.max(0, timeout - 60)
    end

    local cfg = {
        timeout = timeout,
        warning = warning,
        exemptAdmins = REFZ03.option("ExemptAdmins", true),
        exemptUsers = exemptUsers(),
        sleepCounts = REFZ03.option("SleepingCountsAsActive", true),
    }

    local online = getOnlinePlayers()
    local connected = {}
    if online then
        for i = 0, online:size() - 1 do
            local player = online:get(i)
            if player then
                connected[playerKey(player)] = true
                checkPlayer(player, now, cfg)
            end
        end
    end

    for key in pairs(states) do
        if not connected[key] then
            states[key] = nil
        end
    end
end

Events.OnClientCommand.Add(onClientCommand)
Events.OnTick.Add(checkPlayers)
Events.OnServerStarted.Add(function()
    print("[REFZ03] AFK Kick v" .. REFZ03.VERSION .. " iniciado")
end)
