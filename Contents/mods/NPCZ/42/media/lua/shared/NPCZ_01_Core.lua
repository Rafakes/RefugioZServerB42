-- NPCZ: the small helpers everything else stands on.
--
-- The one rule that matters here: Kahlua's pcall does NOT catch a call to a
-- Java method that does not exist, or a call made with the wrong number of
-- arguments -- the VM dies with a hard error the game prints fullscreen.
-- So every engine call outside vanilla's guaranteed surface goes through
-- NPCZ.invoke, which probes the member first and only then calls it.

NPCZ = NPCZ or {}

local DEBUG = false

function NPCZ.setDebug(on)
    DEBUG = on == true
end

function NPCZ.log(msg)
    print("[NPCZ] " .. tostring(msg))
end

function NPCZ.dbg(msg)
    if DEBUG then print("[NPCZ][dbg] " .. tostring(msg)) end
end

function NPCZ.err(where, msg)
    print("[NPCZ][erro] " .. tostring(where) .. ": " .. tostring(msg))
end

-- Call obj:name(...) only if the member is really there. Returns nil when
-- it is not, or when the call itself threw.
--
-- These two run thousands of times a second, so they allocate NOTHING: the
-- member is read straight off the object (reading a member a Java object
-- does not have gives nil in Kahlua, it does not throw) and handed to pcall
-- with the arguments as they came. Passing `...` straight on keeps the
-- argument count exact, nils included -- setTarget(nil) stays a one-argument
-- call (a wrong-arity Java call is one of the errors pcall does not catch).
local PLAIN = { number = true, boolean = true }

function NPCZ.invoke(obj, name, ...)
    if obj == nil or name == nil or PLAIN[type(obj)] then return nil end
    local method = obj[name]
    if method == nil then return nil end
    local ok, result = pcall(method, obj, ...)
    if not ok then return nil end
    return result
end

-- Same, for calls whose return value nobody reads. Returns true when the
-- call actually happened.
function NPCZ.call(obj, name, ...)
    if obj == nil or name == nil or PLAIN[type(obj)] then return false end
    local method = obj[name]
    if method == nil then return false end
    return pcall(method, obj, ...) == true
end

-- The zombies standing within `radius` tiles of (x, y) on floor z, read off
-- the squares around the point: not the cell's zombie list, which on a
-- dedicated server holds every loaded walker (thousands) and would be
-- walked in full for one lookup. fn(zed) for each; a true return stops.
function NPCZ.eachZombieNear(x, y, z, radius, fn)
    local cell = getCell and getCell()
    if cell == nil or x == nil or y == nil then return end
    local r = math.ceil(radius or 2)
    local fx, fy, fz = math.floor(x), math.floor(y), math.floor(tonumber(z) or 0)
    for dx = -r, r do
        for dy = -r, r do
            local square = NPCZ.invoke(cell, "getGridSquare", fx + dx, fy + dy, fz)
            local objects = square and NPCZ.invoke(square, "getMovingObjects")
            local count = objects and (NPCZ.invoke(objects, "size") or 0) or 0
            for index = 0, count - 1 do
                local object = NPCZ.invoke(objects, "get", index)
                if object and NPCZ.invoke(object, "isZombie") == true then
                    if fn(object) then return end
                end
            end
        end
    end
end

function NPCZ.msNow()
    if getTimestampMs then
        local ok, value = pcall(getTimestampMs)
        if ok and value then return value end
    end
    return math.floor((os.time and os.time() or 0) * 1000)
end

-- Game hours since the world began. Needs are burned against this, so a
-- night of sleep or a week offline moves an NPC's pantry along too.
function NPCZ.worldHours()
    local world = getGameTime and getGameTime()
    if not world then return 0 end
    local days = NPCZ.invoke(world, "getWorldAgeHours")
    if type(days) == "number" then return days end
    local nights = NPCZ.invoke(world, "getNightsSurvived") or 0
    local hour = NPCZ.invoke(world, "getTimeOfDay") or 0
    return nights * 24 + hour
end

function NPCZ.clamp(value, low, high, fallback)
    local n = tonumber(value)
    if n == nil then return fallback end
    if n < low then return low end
    if n > high then return high end
    return n
end

function NPCZ.trim(value, maxLength)
    local text = tostring(value or "")
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if maxLength and #text > maxLength then text = text:sub(1, maxLength) end
    return text
end

function NPCZ.rand(n)
    if n == nil or n < 1 then return 0 end
    if ZombRand then return ZombRand(n) end
    return 0
end

function NPCZ.pick(list)
    if type(list) ~= "table" or #list == 0 then return nil end
    return list[1 + NPCZ.rand(#list)]
end

function NPCZ.deepCopy(value, depth)
    depth = (depth or 0) + 1
    if depth > 12 or type(value) ~= "table" then return value end
    local out = {}
    for key, item in pairs(value) do out[key] = NPCZ.deepCopy(item, depth) end
    return out
end

function NPCZ.distance2(x1, y1, x2, y2)
    local dx, dy = x1 - x2, y1 - y2
    return dx * dx + dy * dy
end

-- True on a dedicated server or on the host process of a co-op game: the
-- machine that owns the records.
function NPCZ.isAuthority()
    if isServer and isServer() then return true end
    if isClient and isClient() then return false end
    return true -- single player: one process owns everything
end

function NPCZ.isDedicatedClient()
    if not (isClient and isClient()) then return false end
    if isServer and isServer() then return false end
    return true
end

function NPCZ.squareAt(x, y, z)
    local cell = getCell and getCell()
    if not cell then return nil end
    return NPCZ.invoke(cell, "getGridSquare", math.floor(x), math.floor(y), math.floor(z or 0))
end

-- Every online player, as a plain Lua list. Single player answers with the
-- local player, which is what every caller here actually wants.
--
-- Asked many times a second (distance per NPC, per greeting, per shot), so
-- the list is built at most every PLAYERS_TTL_MS and shared. Callers must
-- not change it.
local PLAYERS_TTL_MS = 200
local playersCache, playersAt = {}, -1e12

function NPCZ.players()
    local now = NPCZ.msNow()
    if now - playersAt < PLAYERS_TTL_MS and now >= playersAt then return playersCache end
    playersAt = now
    playersCache = NPCZ.listPlayers()
    return playersCache
end

function NPCZ.listPlayers()
    local out = {}
    local list = getOnlinePlayers and getOnlinePlayers()
    if list then
        local n = NPCZ.invoke(list, "size") or 0
        for i = 0, n - 1 do
            local player = NPCZ.invoke(list, "get", i)
            if player then out[#out + 1] = player end
        end
    end
    if #out == 0 then
        local me = getSpecificPlayer and getSpecificPlayer(0)
        if me then out[1] = me end
    end
    return out
end

function NPCZ.usernameOf(player)
    if not player then return nil end
    local user = NPCZ.invoke(player, "getUsername")
    if user and tostring(user) ~= "" then return tostring(user) end
    return nil
end

-- Distance from the nearest living player to a point, in tiles. Large when
-- there is nobody at all. What streaming decides by (NPCZ_13_Bodies).
--
-- A dead player does not count: the corpse stays on the online list until
-- they respawn, and respawning somewhere else unloads that ground at once --
-- with our bodies still standing in it, saved with the chunk, back later as
-- zombies. Not counting the dead lets the bodies go while the ground is
-- still loaded.
--
-- Asked for every body several times a second and for every event spot:
-- reading each player's position through Java for each of them was bodies x
-- players x 4 engine calls (tens of thousands a second on a full server).
-- The living players' positions are read once per PLAYERS_TTL_MS instead
-- (NPCZ.playerPositions) and the distances are plain Lua.
local positionsCache, positionsAt = {}, -1e12

function NPCZ.playerPositions()
    local now = NPCZ.msNow()
    if now - positionsAt < PLAYERS_TTL_MS and now >= positionsAt then return positionsCache end
    positionsAt = now
    local out = {}
    local players = NPCZ.players()
    for index = 1, #players do
        local player = players[index]
        local px, py = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY")
        if px and py and NPCZ.invoke(player, "isDead") ~= true then
            out[#out + 1] = { x = px, y = py, z = NPCZ.invoke(player, "getZ") or 0 }
        end
    end
    positionsCache = out
    return out
end

function NPCZ.nearestPlayerDistance(x, y, z)
    local best = 1e12
    local list = NPCZ.playerPositions()
    z = z or 0
    for index = 1, #list do
        local p = list[index]
        if math.abs(p.z - z) <= 2 then
            local dx, dy = p.x - x, p.y - y
            local d2 = dx * dx + dy * dy
            if d2 < best then best = d2 end
        end
    end
    if best >= 1e12 then return 1e6 end
    return math.sqrt(best)
end

-- Every safehouse on the server as plain { x1, y1, x2, y2 } (inclusive
-- tiles, all floors), read at most every SAFEHOUSES_TTL_MS. It comes from the
-- safehouse list, not the ground, so it answers for unloaded places too.
local SAFEHOUSES_TTL_MS = 2000
local safehousesCache, safehousesAt = {}, -1e12

local function safehouseRects()
    local now = NPCZ.msNow()
    if now - safehousesAt < SAFEHOUSES_TTL_MS and now >= safehousesAt then return safehousesCache end
    safehousesAt = now
    local out = {}
    local getter = SafeHouse and (SafeHouse.getSafehouseList or SafeHouse.getSafeHouseList)
    local ok, list = false, nil
    if getter then ok, list = pcall(getter) end
    if ok and list then
        for index = 0, (NPCZ.invoke(list, "size") or 0) - 1 do
            local house = NPCZ.invoke(list, "get", index)
            local x, y = tonumber(NPCZ.invoke(house, "getX")), tonumber(NPCZ.invoke(house, "getY"))
            local w, h = tonumber(NPCZ.invoke(house, "getW")), tonumber(NPCZ.invoke(house, "getH"))
            if x and y and w and h then
                out[#out + 1] = { x1 = x, y1 = y, x2 = x + w - 1, y2 = y + h - 1 }
            end
        end
    end
    safehousesCache = out
    return out
end

-- Is any safehouse within `radius` tiles of (x, y)? 0: is the tile in one.
function NPCZ.safehouseNear(x, y, radius)
    radius = radius or 0
    local list = safehouseRects()
    for index = 1, #list do
        local rect = list[index]
        local dx = math.max(rect.x1 - x, 0, x - rect.x2)
        local dy = math.max(rect.y1 - y, 0, y - rect.y2)
        if dx * dx + dy * dy <= radius * radius then return true end
    end
    return false
end

function NPCZ.sandbox(name, fallback)
    local vars = SandboxVars and SandboxVars.NPCZ
    if not vars then return fallback end
    local value = vars[name]
    if value == nil then return fallback end
    return value
end

function NPCZ.sandboxNumber(name, low, high, fallback)
    return NPCZ.clamp(NPCZ.sandbox(name, fallback), low, high, fallback)
end

function NPCZ.sandboxBool(name, fallback)
    local value = NPCZ.sandbox(name, fallback)
    if value == nil then return fallback end
    return value == true or value == 1 or value == "true"
end

function NPCZ.enabled()
    return NPCZ.sandboxBool("Enabled", true)
end

-- Is (x, y, z) inside an area? An area is { rects = { {x1,y1,x2,y2,minZ,maxZ},
-- ... } } (tile rectangles, inclusive) or { radius = n } around `home`.
function NPCZ.inArea(area, x, y, z, home)
    if type(area) ~= "table" or x == nil or y == nil then return false end
    z = z or 0
    if type(area.rects) == "table" then
        for index = 1, #area.rects do
            local rect = area.rects[index]
            local minZ = tonumber(rect.minZ) or 0
            local maxZ = tonumber(rect.maxZ) or minZ
            if z >= minZ - 0.5 and z <= maxZ + 0.5
                and x >= math.min(rect.x1, rect.x2) and x < math.max(rect.x1, rect.x2) + 1
                and y >= math.min(rect.y1, rect.y2) and y < math.max(rect.y1, rect.y2) + 1 then
                return true
            end
        end
        return false
    end
    local radius = tonumber(area.radius)
    if radius and home and home.x and home.y then
        return NPCZ.distance2(x, y, home.x + 0.5, home.y + 0.5) <= radius * radius
    end
    return false
end

-- An NPC's armour, checked: { vest = fullType, helmet = fullType }, either
-- one optional; nil when there is none.
function NPCZ.armorOf(value)
    if type(value) ~= "table" then return nil end
    local vest = type(value.vest) == "string" and value.vest ~= "" and NPCZ.trim(value.vest, 64) or nil
    local helmet = type(value.helmet) == "string" and value.helmet ~= "" and NPCZ.trim(value.helmet, 64) or nil
    if vest == nil and helmet == nil then return nil end
    return { vest = vest, helmet = helmet }
end

-- A chase area, checked: { x, y, radius } in tiles, or nil. With one, an NPC
-- goes after anyone it holds a grudge against who is inside the circle, and
-- may follow them anywhere in it (NPCZ_23_Drive) -- instead of the default:
-- CHASE_RANGE from the NPC, leashed to its wander area.
function NPCZ.chaseArea(area)
    if type(area) ~= "table" then return nil end
    local x, y = tonumber(area.x), tonumber(area.y)
    local radius = tonumber(area.radius)
    if x == nil or y == nil or radius == nil or radius <= 0 then return nil end
    return {
        x = math.floor(x), y = math.floor(y),
        radius = math.floor(NPCZ.clamp(radius, 1, 300, 25)),
    }
end

-- Does an NPC (a record or a stamp: .defend, .spare) shoot a walker standing
-- at (x, y, z)? Inside the area they defend, always. Elsewhere only with the
-- sandbox option AttackZombies, and never inside the area a mod spared.
-- The zombie order (holder.zorder, NPCZ_18_Orders) comes first: false never,
-- true anywhere -- an order is the owner's own word, and outranks an area a
-- mod spared (which only holds back the sandbox's AttackZombies).
function NPCZ.shootsWalkerAt(holder, x, y, z, home)
    if type(holder) ~= "table" then return false end
    local order = NPCZ.zombieOrder(holder)
    if order == false then return false end
    if order == true then return true end
    if NPCZ.inArea(holder.defend, x, y, z, home) then return true end
    if not NPCZ.sandboxBool("AttackZombies", false) then return false end
    return not NPCZ.inArea(holder.spare, x, y, z, home)
end

-- Could this NPC shoot a walker anywhere at all? Saves the walker scan.
function NPCZ.shootsWalkers(holder)
    if type(holder) ~= "table" then return false end
    local order = NPCZ.zombieOrder(holder)
    if order ~= nil then return order end
    return type(holder.defend) == "table" or NPCZ.sandboxBool("AttackZombies", false)
end

-- The zombie order of a record (record.order.zombies) or a stamp (zorder):
-- true, false, or nil for "whatever the rules say".
function NPCZ.zombieOrder(holder)
    if holder.zorder == true or holder.zorder == false then return holder.zorder end
    local order = type(holder.order) == "table" and holder.order.zombies
    if order == true or order == false then return order end
    return nil
end
