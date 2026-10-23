if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._pvpEngineLoaded then return end
ZRZ._pvpEngineLoaded=true
local S = ZRZ.Server
local PREFIX = "ZRZ_PVP_"
local dirty = true

local function clearOwned()
    if not (NonPvpZone and NonPvpZone.getAllZones and NonPvpZone.removeNonPvpZone) then return end
    local names = {}
    local all = NonPvpZone.getAllZones()
    for i = 0, all:size() - 1 do
        local zone = all:get(i)
        local title = zone:getTitle()
        if string.sub(title, 1, #PREFIX) == PREFIX then names[#names + 1] = title end
    end
    for _, title in ipairs(names) do pcall(function() NonPvpZone.removeNonPvpZone(title) end) end
end

local function reconcile()
    dirty = false
    -- PvP islands are controlled through the vanilla Safety system on each
    -- client. Native Non-PVP zones are intentionally not generated because
    -- they pollute the admin zone list and fragment the whole map into pieces.
    clearOwned()
end

function ZRZ.MarkPvPDirty() dirty = true end
local ticks = 0
Events.OnTick.Add(function()
    ticks = ticks + 1
    if ticks < 60 then return end
    ticks = 0
    if dirty then reconcile() end
end)
