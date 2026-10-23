--[[
    RefugioZChat_Server.lua

    The one thing this mod needs the server for: relaying a "typing" ping to
    whoever is close enough to see it. A client can only see its own text
    entry, so this hop is unavoidable.
--]]

require "RefugioZChat_Shared"
local M = RefugioZChat

-- Server-side floor under the client's own TYPING_PING_EVERY throttle, so a
-- modified client can't spam relayTyping's O(online players) broadcast.
local TYPING_SERVER_COOLDOWN_MS = M.TYPING_PING_EVERY - 250
local lastTypingAt = {}

local function relayTyping(sender)
    local uname = sender:getUsername()
    if not uname then return end

    local now = getTimestampMs and getTimestampMs() or (os.time() * 1000)
    local last = lastTypingAt[uname]
    if last and (now - last) < TYPING_SERVER_COOLDOWN_MS then return end
    lastTypingAt[uname] = now

    local list = getOnlinePlayers()
    if not list then return end

    local sx, sy, sz = sender:getX(), sender:getY(), sender:getZ()
    local r2 = M.TYPING_NET_RANGE * M.TYPING_NET_RANGE

    for i = 0, list:size() - 1 do
        local other = list:get(i)
        if other and other ~= sender and math.abs(other:getZ() - sz) < 1 then
            local dx, dy = other:getX() - sx, other:getY() - sy
            if (dx * dx + dy * dy) <= r2 then
                sendServerCommand(other, M.MODID, M.NET_TYPING, { u = uname })
            end
        end
    end
end

Events.OnClientCommand.Add(function(module, command, player, args)
    if module == M.MODID and command == M.NET_TYPING then
        relayTyping(player)
    end
end)

Events.OnDisconnect.Add(function(player)
    local uname = player and player.getUsername and player:getUsername()
    if uname then lastTypingAt[uname] = nil end
end)
