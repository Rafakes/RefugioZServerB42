if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._accessEngineLoaded then return end
ZRZ._accessEngineLoaded=true
local S = ZRZ.Server
local lastValid = {}
local cooldown = {}
local ticks = 0

local function lower(v) return string.lower(ZRZ.trim(v, 64)) end
local function listed(list, wanted)
    wanted = lower(wanted)
    for _, value in ipairs(type(list) == "table" and list or {}) do
        if lower(value) == wanted then return true end
    end
    return false
end

local function factionName(player)
    local name = nil
    pcall(function()
        local faction = Faction and Faction.getPlayerFaction and Faction.getPlayerFaction(player)
        if faction then name = faction:getName() end
    end)
    return name
end

function ZRZ.AccessAllowed(player, rules)
    if not rules or rules.mode == "disabled" or rules.policy == "everyone" then return true end
    if rules.staffBypass ~= false and S.isStaff(player) then return true end
    local user = S.usernameOf(player)
    if listed(rules.denyUsers, user) then return false end
    if rules.policy == "staff" then return S.isStaff(player) end
    if rules.policy == "allowlist" then return listed(rules.allowUsers, user) end
    if rules.policy == "denylist" then return not listed(rules.denyUsers, user) end
    if rules.policy == "faction" then return listed(rules.allowFactions, factionName(player)) end
    if rules.policy == "safehouse" then
        local allowed = false
        pcall(function()
            local sh = SafeHouse and SafeHouse.hasSafehouse and SafeHouse.hasSafehouse(player)
            allowed = sh ~= nil
        end)
        return allowed
    end
    return false
end

local function allowedAt(player, x, y, z)
    local zone, rules = S.resolveGroup(x, y, z, "access")
    return not zone or ZRZ.AccessAllowed(player, rules)
end

local function nearestAllowedPosition(player, zone, x, y, z)
    local best = nil
    local bestDistance = math.huge
    for _, area in ipairs(zone and zone.areas or {}) do
        if ZRZ.rectContains(area, x, y, z) then
            local candidates = {
                { x = area.x1 - 0.5, y = y, z = z },
                { x = area.x2 + 0.5, y = y, z = z },
                { x = x, y = area.y1 - 0.5, z = z },
                { x = x, y = area.y2 + 0.5, z = z },
            }
            for _, candidate in ipairs(candidates) do
                local dx, dy = candidate.x - x, candidate.y - y
                local distance = dx * dx + dy * dy
                if distance < bestDistance and allowedAt(player, candidate.x, candidate.y, candidate.z) then
                    best = candidate
                    bestDistance = distance
                end
            end
        end
    end
    return best
end

local function movePlayer(player, position)
    return pcall(function()
        player:setX(position.x); player:setY(position.y); player:setZ(position.z)
        if player.setLx then
            player:setLx(position.x); player:setLy(position.y); player:setLz(position.z)
        end
    end)
end

local function enforce(player)
    local user = S.usernameOf(player)
    local x, y, z = player:getX(), player:getY(), player:getZ()
    local zone, rules = S.resolveGroup(x, y, z, "access")
    if not zone or ZRZ.AccessAllowed(player, rules) then
        lastValid[user] = { x = x, y = y, z = z }
        return
    end
    local safe = lastValid[user]
    if safe and not allowedAt(player, safe.x, safe.y, safe.z) then safe = nil end
    if not safe then
        safe = nearestAllowedPosition(player, zone, x, y, z)
        if safe then lastValid[user] = safe end
    end
    if safe then
        movePlayer(player, safe)
        -- Remote clients own their local movement state. Mirror the authoritative
        -- correction so their next movement packet cannot immediately undo it.
        S.sendOne(player, "accessCorrection", { x = safe.x, y = safe.y, z = safe.z })
    end
    local now = getTimestampMs()
    if not cooldown[user] or now - cooldown[user] > 3000 then
        cooldown[user] = now
        S.sendOne(player, "accessDenied", { zoneId = zone.id, name = zone.name, message = rules.message })
    end
end

local function onDisconnect(player)
    if not player then return end
    local user = S.usernameOf(player)
    lastValid[user] = nil
    cooldown[user] = nil
end

local function onTick()
    if not S.isReady() or not ZRZ.sandboxEnabled() then return end
    ticks = ticks + 1
    if ticks < 30 then return end
    ticks = 0
    local players = getOnlinePlayers()
    if players then for i = 0, players:size() - 1 do enforce(players:get(i)) end end
end

Events.OnTick.Add(onTick)
if Events.OnDisconnect then Events.OnDisconnect.Add(onDisconnect) end
