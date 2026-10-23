-- Server-side safehouse protection. Vanilla safehouse claims are received by
-- the engine, not through OnClientCommand, so new claims are audited here on
-- the authoritative server and immediately removed when they overlap a ZRZ
-- zone with protection.noSafehouse enabled.

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._safehouseProtectionLoaded then return end
ZRZ._safehouseProtectionLoaded = true

local CHECK_INTERVAL_MS = 1000
local knownSafehouses = {}
local initialized = false
local lastCheckAt = 0
local warnedUnavailable = false

local function safehouseList()
    if not SafeHouse then return nil end
    local getter = SafeHouse.getSafehouseList or SafeHouse.getSafeHouseList
    if not getter then return nil end
    local ok, list = pcall(getter)
    return ok and list or nil
end

local function eachSafehouse(list)
    if not list then return function() return nil end end
    if type(list) == "table" then return ipairs(list) end
    local ok, size = pcall(function() return list:size() end)
    if not ok or type(size) ~= "number" then return function() return nil end end
    local index = 0
    return function()
        if index >= size then return nil end
        local current = index
        index = index + 1
        local okGet, value = pcall(function() return list:get(current) end)
        if okGet then return current + 1, value end
        return nil
    end
end

local function safehouseDetails(safehouse)
    if not safehouse or not safehouse.getX or not safehouse.getY or not safehouse.getW or not safehouse.getH then return nil end
    local ok, x, y, w, h, z, owner = pcall(function()
        local level = safehouse.getZ and safehouse:getZ() or 0
        local username = safehouse.getOwner and safehouse:getOwner() or ""
        return safehouse:getX(), safehouse:getY(), safehouse:getW(), safehouse:getH(), level, username
    end)
    if not ok then return nil end
    x, y, w, h, z = tonumber(x), tonumber(y), tonumber(w), tonumber(h), tonumber(z) or 0
    if not x or not y or not w or not h or w < 1 or h < 1 then return nil end
    return {
        x = math.floor(x), y = math.floor(y), w = math.floor(w), h = math.floor(h), z = math.floor(z),
        owner = tostring(owner or ""),
    }
end

local function safehouseKey(details)
    return table.concat({ details.x, details.y, details.w, details.h, details.z }, ":")
end

local function blockedZoneForSafehouse(details)
    local server = ZRZ and ZRZ.Server
    if not server or not server.isReady or not server.isReady() or not ZRZ.sandboxEnabled() then return nil end
    -- A safehouse must not overlap even one blocked tile. Typical safehouses
    -- are small; the cap avoids a maliciously oversized rectangle stalling a tick.
    local area = details.w * details.h
    if area > 4096 then return nil end
    for x = details.x, details.x + details.w - 1 do
        for y = details.y, details.y + details.h - 1 do
            local zone, rules = server.resolveGroup(x, y, details.z, "protection")
            if zone and rules and rules.noSafehouse == true then return zone end
        end
    end
    return nil
end

local function removeBlockedSafehouse(safehouse, details, zone)
    local ok = false
    if SafeHouse and SafeHouse.removeSafeHouse then
        ok = pcall(function() SafeHouse.removeSafeHouse(safehouse) end)
    elseif safehouse.removeSafeHouse then
        ok = pcall(function() safehouse.removeSafeHouse(safehouse) end)
    end
    if ok then
        ZRZ.log("WARN", "Removed blocked safehouse claim: owner=" .. (details.owner ~= "" and details.owner or "unknown")
            .. ", zone=" .. tostring(zone.name or zone.id) .. ", bounds="
            .. details.x .. "," .. details.y .. "," .. details.w .. "x" .. details.h)
    else
        ZRZ.log("ERROR", "Could not remove blocked safehouse claim at " .. details.x .. "," .. details.y
            .. "; SafeHouse.removeSafeHouse is unavailable or failed")
    end
    return ok
end

local function scanSafehouses(markExistingOnly)
    local list = safehouseList()
    if not list then
        if not warnedUnavailable then
            warnedUnavailable = true
            ZRZ.log("WARN", "Safehouse protection unavailable: SafeHouse list API is not ready")
        end
        return false
    end
    warnedUnavailable = false
    local nextKnown = {}
    for _, safehouse in eachSafehouse(list) do
        local details = safehouseDetails(safehouse)
        if details then
            local key = safehouseKey(details)
            if knownSafehouses[key] or markExistingOnly then
                nextKnown[key] = true
            else
                local zone = blockedZoneForSafehouse(details)
                if not zone or removeBlockedSafehouse(safehouse, details, zone) then
                    nextKnown[key] = true
                end
            end
        end
    end
    knownSafehouses = nextKnown
    return true
end

local function initializeSafehouses()
    if initialized then return end
    if scanSafehouses(true) then -- Existing safehouses are deliberately left untouched.
        initialized = true
        ZRZ.log("INFO", "Safehouse protection initialized")
    end
end

local function onTick()
    if not initialized then initializeSafehouses() end
    if not initialized then return end
    local now = getTimestampMs and getTimestampMs() or (os.time() * 1000)
    if now - lastCheckAt < CHECK_INTERVAL_MS then return end
    lastCheckAt = now
    scanSafehouses(false)
end

if Events.OnServerStarted then Events.OnServerStarted.Add(initializeSafehouses) end
Events.OnTick.Add(onTick)
