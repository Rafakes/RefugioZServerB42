-- REFZ_KnoxSyncFix: stop MP/SP-client from tracking drums.
--
-- FluidContainers keeps a `tracked` table of every drum object on every loaded
-- square, but its only consumer (refreshTracked, run EveryOneMinute) returns
-- immediately on a client. On a client the table therefore only grows, pinning
-- every IsoObject it ever saw in memory while LoadGridsquare / OnObjectAdded
-- keep feeding it. The server is the only side that reads it, so the client
-- simply never records anything.
if not isClient() then return end

local FluidContainers = require("KnoxBuildworks/World/FluidContainers")

local original = FluidContainers.track
if type(original) ~= "function" then return end

local function clientTrack() end

-- OnObjectAdded holds the original function by reference, so swap that
-- registration too; the LoadGridsquare path goes through the table field.
Events.OnObjectAdded.Remove(original)
FluidContainers.track = clientTrack
Events.OnObjectAdded.Add(clientTrack)
