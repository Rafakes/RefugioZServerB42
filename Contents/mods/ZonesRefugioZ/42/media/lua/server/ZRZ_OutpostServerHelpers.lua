if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._outpostServerHelpersLoaded then return end
ZRZ._outpostServerHelpersLoaded = true

-- Split out of ZRZ_OutpostServer.lua: Kahlua caps a single file's main chunk
-- at 200 top-level local variables, and that file was already at the limit.
-- Messaging/permission/rate-limit helpers, which have minimal coupling to the
-- outpost runtime state, live here instead. Each required file gets its own
-- independent 200-local budget.
ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.ServerHelpers = ZRZ.Outposts.ServerHelpers or {}
local H = ZRZ.Outposts.ServerHelpers

local MODULE = ZRZ.OUTPOSTS_MODULE
local singlePlayer = isClient() and isServer()

local snapshotRequestAt = {}
local SNAPSHOT_REQUEST_COOLDOWN_MS = 5000
local ADMIN_SNAPSHOT_REQUEST_COOLDOWN_MS = 10000
local detailRequestAt = {}
local overviewRequestAt = {}
local mapSubscriptions = {}
local mapRequestAt = {}
local DETAIL_REQUEST_COOLDOWN_MS = 1000
local OVERVIEW_REQUEST_COOLDOWN_MS = 2000
local MAP_SUBSCRIPTION_MS = 20000
local MAP_REQUEST_COOLDOWN_MS = 5000

local function hasTableEntries(target)
    for _ in pairs(target or {}) do
        return true
    end
    return false
end

local function sendOne(player, command, args)
    if singlePlayer then
        triggerEvent("OnServerCommand", MODULE, command, args or {})
    elseif player then
        sendServerCommand(player, MODULE, command, args or {})
    end
end

local function sendAll(command, args)
    if singlePlayer then
        triggerEvent("OnServerCommand", MODULE, command, args or {})
    else
        sendServerCommand(MODULE, command, args or {})
    end
end

local function isStaff(player)
    if ZRZ.Server and ZRZ.Server.isStaff then
        return ZRZ.Server.isStaff(player)
    end
    return false
end

local function usernameOf(player)
    if ZRZ.Server and ZRZ.Server.usernameOf then
        return ZRZ.Server.usernameOf(player)
    end
    return "unknown"
end

local function allowSnapshotRequest(player)
    local key = usernameOf(player)
    local now = getTimestampMs and getTimestampMs() or 0
    local previous = snapshotRequestAt[key]
    if previous and now - previous < SNAPSHOT_REQUEST_COOLDOWN_MS then return false end
    snapshotRequestAt[key] = now
    return true
end


local function allowAdminSnapshotRequest(player)
    local key = usernameOf(player) .. ":admin"
    local now = getTimestampMs and getTimestampMs() or 0
    local previous = snapshotRequestAt[key]
    if previous and now - previous < ADMIN_SNAPSHOT_REQUEST_COOLDOWN_MS then return false end
    snapshotRequestAt[key] = now
    return true
end
local function allowDetailRequest(player, outpostId)
    local key = usernameOf(player)
    local now = getTimestampMs and getTimestampMs() or 0
    local previous = detailRequestAt[key]
    if previous and previous.outpostId == tostring(outpostId or "")
        and now - previous.at < DETAIL_REQUEST_COOLDOWN_MS
    then
        return false
    end
    detailRequestAt[key] = { outpostId = tostring(outpostId or ""), at = now }
    return true
end

local function allowOverviewRequest(player)
    local key = usernameOf(player)
    local now = getTimestampMs and getTimestampMs() or 0
    local previous = overviewRequestAt[key]
    if previous and now - previous < OVERVIEW_REQUEST_COOLDOWN_MS then return false end
    overviewRequestAt[key] = now
    return true
end

local function allowMapSnapshotRequest(player)
    local key = usernameOf(player)
    local now = getTimestampMs and getTimestampMs() or 0
    local previous = mapRequestAt[key]
    if previous and now - previous < MAP_REQUEST_COOLDOWN_MS then return false end
    mapRequestAt[key] = now
    return true
end

local function subscribeMap(player)
    local key = usernameOf(player)
    if key == "" then return end
    mapSubscriptions[key] = (getTimestampMs and getTimestampMs() or 0) + MAP_SUBSCRIPTION_MS
end

H.MODULE = MODULE
H.singlePlayer = singlePlayer
H.snapshotRequestAt = snapshotRequestAt
H.SNAPSHOT_REQUEST_COOLDOWN_MS = SNAPSHOT_REQUEST_COOLDOWN_MS
H.ADMIN_SNAPSHOT_REQUEST_COOLDOWN_MS = ADMIN_SNAPSHOT_REQUEST_COOLDOWN_MS
H.detailRequestAt = detailRequestAt
H.overviewRequestAt = overviewRequestAt
H.mapSubscriptions = mapSubscriptions
H.mapRequestAt = mapRequestAt
H.DETAIL_REQUEST_COOLDOWN_MS = DETAIL_REQUEST_COOLDOWN_MS
H.OVERVIEW_REQUEST_COOLDOWN_MS = OVERVIEW_REQUEST_COOLDOWN_MS
H.MAP_SUBSCRIPTION_MS = MAP_SUBSCRIPTION_MS
H.MAP_REQUEST_COOLDOWN_MS = MAP_REQUEST_COOLDOWN_MS

H.hasTableEntries = hasTableEntries
H.sendOne = sendOne
H.sendAll = sendAll
H.isStaff = isStaff
H.usernameOf = usernameOf
H.allowSnapshotRequest = allowSnapshotRequest
H.allowAdminSnapshotRequest = allowAdminSnapshotRequest
H.allowDetailRequest = allowDetailRequest
H.allowOverviewRequest = allowOverviewRequest
H.allowMapSnapshotRequest = allowMapSnapshotRequest
H.subscribeMap = subscribeMap
