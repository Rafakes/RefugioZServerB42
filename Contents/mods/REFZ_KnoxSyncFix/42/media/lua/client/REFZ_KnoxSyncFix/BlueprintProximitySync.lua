-- REFZ_KnoxSyncFix: blueprint proximity re-sync (MP client only).
--
-- Knox Buildworks only ships a non-owner's blueprints while the player stands
-- inside the blueprint radius (Blueprints.shouldSync), and it decides that at
-- exactly two moments: when the player connects ("Hello") and when the client
-- sends "BPRequest". The stock client never sends BPRequest, so a player who
-- logs in outside the radius never receives a shared blueprint when walking or
-- driving into it, and the deltas other players broadcast are dropped because
-- the blueprint is unknown to that cache. The reverse also holds: a stale copy
-- stays forever after leaving the radius.
--
-- The server already handles BPRequest (integrity check, planning-enabled
-- check, 10 s rate limit, replies with BPSyncAll). This only asks for it once
-- the player has moved far enough for the answer to have changed.
if not isClient() then return end

local KBW = require("KnoxBuildworks/Core")

local MIN_INTERVAL_MS = 15000 -- server rate limit is 10 s; stay clear of it
local MIN_MOVE_TILES = 25

local lastX, lastY, lastSentAt = nil, nil, 0

local function planningEnabled()
    return KBW.sandboxValue("KnoxBuildworks.EnablePlanningMode", true) == true
end

local function onPlayerUpdate(player)
    if not player or not player:isLocalPlayer() then return end
    if KBW.Runtime.integrity ~= "ok" or not planningEnabled() then return end

    local x, y = player:getX(), player:getY()
    local now = getTimestampMs()
    if not lastX then
        -- The Hello handshake already synced everything visible from here.
        lastX, lastY, lastSentAt = x, y, now
        return
    end
    if now - lastSentAt < MIN_INTERVAL_MS then return end
    if math.max(math.abs(x - lastX), math.abs(y - lastY)) < MIN_MOVE_TILES then return end

    lastX, lastY, lastSentAt = x, y, now
    sendClientCommand(player, KBW.NETWORK_MODULE, "BPRequest", {})
end

-- Respawn / reconnect repeats the Hello handshake, which resyncs on its own.
local function onCreatePlayer()
    lastX, lastY, lastSentAt = nil, nil, 0
end

Events.OnCreatePlayer.Add(onCreatePlayer)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
