-- NPCZ: walking about the post.
--
-- Every so often the server picks a new spot for an NPC inside its area and
-- moves the record there; the client that drives the body walks it over
-- (NPCZ_23_Drive). The server never paths -- in B42 multiplayer it has no
-- animator, and a path started there never takes a step.
--
-- The area comes from whoever owns the NPC (NPCZ.API.setWander):
--   { rects = { { x1, y1, x2, y2, minZ, maxZ }, ... } }   stay inside these
--   { radius = n }                                         around home
--   { off = true }                                         stand still
-- With nothing set, a small circle around where they were posted.
--
-- A new walk only starts when nobody is standing right next to them (they
-- stay put and serve whoever came), and never in the middle of a fight.

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.Wander = NPCZ.Wander or {}

local W = NPCZ.Wander
local R = NPCZ.Registry
local Server = NPCZ.Server
local Bodies = NPCZ.Bodies

local nextMoveAt = {}   -- record id -> ms (per session; a restart just waits a bit)

local DEFAULT_RADIUS = 5
local DIRS = { "N", "S", "E", "W", "NE", "NW", "SE", "SW" }

local function between(low, high)
    return low + NPCZ.rand(math.max(1, high - low + 1))
end

-- A tile a person can stand on: loaded, not a wall or furniture, not water.
-- Only loaded squares count here; the spot is always near a player, since
-- the body only exists near one.
local function standable(x, y, z)
    local square = NPCZ.squareAt(x, y, z)
    if square == nil then return false end
    if NPCZ.invoke(square, "isSolid") == true then return false end
    if NPCZ.invoke(square, "isSolidTrans") == true then return false end
    if NPCZ.invoke(square, "isWater") == true then return false end
    if NPCZ.invoke(square, "isFree", false) == false then return false end
    return true
end

-- Event bandits never walk into somebody's safehouse.
local function offLimits(record, x, y)
    return record.meta ~= nil and record.meta.bandit == true and NPCZ.safehouseNear(x, y, 1)
end

local function rectHolds(rect, z)
    local minZ = tonumber(rect.minZ) or 0
    local maxZ = tonumber(rect.maxZ) or minZ
    return z >= minZ and z <= maxZ
end

local function candidate(record, z)
    local config = record.wander or {}
    local rects = type(config.rects) == "table" and config.rects or nil
    if rects and #rects > 0 then
        local rect = rects[1 + NPCZ.rand(#rects)]
        if not rectHolds(rect, z) then return nil end
        local x1, x2 = math.min(rect.x1, rect.x2), math.max(rect.x1, rect.x2)
        local y1, y2 = math.min(rect.y1, rect.y2), math.max(rect.y1, rect.y2)
        return between(x1, x2), between(y1, y2)
    end
    local home = record.home or { x = record.x, y = record.y }
    local radius = math.floor(NPCZ.clamp(config.radius, 1, 40, DEFAULT_RADIUS))
    return home.x + between(-radius, radius), home.y + between(-radius, radius)
end

-- Is this tile inside the NPC's area? Only rects bound anyone: a radius or
-- nothing set lets them be anywhere.
function W.inside(record, x, y)
    local config = record and record.wander or {}
    local rects = type(config.rects) == "table" and config.rects or nil
    if rects == nil or #rects == 0 then return true end
    x, y = math.floor(x), math.floor(y)
    for _, rect in ipairs(rects) do
        if x >= math.min(rect.x1, rect.x2) and x <= math.max(rect.x1, rect.x2)
            and y >= math.min(rect.y1, rect.y2) and y <= math.max(rect.y1, rect.y2) then
            return true
        end
    end
    return false
end

-- A spot within reach of where the body stands now: far enough to be a walk,
-- close enough not to be a march across the whole post. `back`: they are
-- outside their area, and any spot inside will do, however far.
function W.pickSpot(record, fromX, fromY, back)
    local z = (record.home and record.home.z) or record.z or 0
    for _ = 1, 24 do
        local x, y = candidate(record, z)
        if x and y then
            local step = math.sqrt(NPCZ.distance2(x, y, fromX, fromY))
            local fits = back or (step >= NPCZ.WANDER_MIN_STEP and step <= NPCZ.WANDER_MAX_STEP)
            if fits and standable(x, y, z) and not offLimits(record, x, y) then
                return x, y, z
            end
        end
    end
    -- Back to an area whose tiles are not loaded here: its middle, unchecked.
    local rects = back and record.wander and record.wander.rects
    if rects and rects[1] then
        local rect = rects[1]
        return math.floor((rect.x1 + rect.x2) / 2), math.floor((rect.y1 + rect.y2) / 2), z
    end
    return nil
end

-- A fight going on here: somebody they hold a grudge against is online and
-- within FIGHT_NEAR tiles. A grudge against someone far away (it lasts
-- minutes) does not stop the patrol.
local FIGHT_NEAR = 30

local function fightingNear(record, x, y)
    local hostile = Server.hostileList(record)
    if #hostile == 0 then return false end
    local wanted = {}
    for index = 1, #hostile do wanted[hostile[index]] = true end
    for _, player in ipairs(Server.playersNear(x, y, FIGHT_NEAR)) do
        local user = NPCZ.usernameOf(player)
        if user and wanted[user] then return true end
    end
    return false
end

local function playerTooClose(x, y, z)
    local clear = NPCZ.WANDER_PLAYER_CLEAR
    for _, player in ipairs(Server.playersNear(x, y, clear)) do
        local pz = NPCZ.invoke(player, "getZ") or 0
        if math.abs(pz - z) <= 1 then return true end
    end
    return false
end

-- One pass. Returns true when a record moved, so the clients hear it now.
function W.tick(now)
    local moved = false
    for id, record in pairs(R.all()) do
        local config = record.wander
        local wanders = not (type(config) == "table" and config.off == true)
            and not (NPCZ.Orders and NPCZ.Orders.holds(record))
        local zed = wanders and Bodies.of(id) or nil
        if zed and record.state ~= NPCZ.STATE.DEAD and record.state ~= NPCZ.STATE.GONE then
            if nextMoveAt[id] == nil then
                nextMoveAt[id] = now + between(NPCZ.WANDER_MIN_MS, NPCZ.WANDER_MAX_MS)
            elseif now >= nextMoveAt[id] then
                nextMoveAt[id] = now + between(NPCZ.WANDER_MIN_MS, NPCZ.WANDER_MAX_MS)

                local bx, by, bz = Server.npcPos(record)
                local fighting = fightingNear(record, bx, by)
                -- Still on the way to the last spot: let them get there.
                local enRoute = NPCZ.distance2(bx, by, record.x + 0.5, record.y + 0.5) > 4
                -- Headed somewhere outside their area (it was just redrawn):
                -- back inside first, fight or no fight, whoever is near.
                -- (or a bandit posted where there is a safehouse: out of it).
                local back = not W.inside(record, record.x, record.y) or offLimits(record, record.x, record.y)
                if back or (not fighting and not enRoute and not playerTooClose(bx, by, bz)) then
                    local x, y, z = W.pickSpot(record, bx, by, back)
                    if x then
                        record.x, record.y, record.z = x, y, z
                        record.dir = DIRS[1 + NPCZ.rand(#DIRS)]
                        record.gseq = (tonumber(record.gseq) or 0) + 1
                        Bodies.restamp(record)
                        moved = true
                    end
                end
            end
        else
            nextMoveAt[id] = nil
        end
    end
    return moved
end

-- Stop, stay and start again from here (a fight broke out, the owner mod
-- wants them at the counter).
function W.pause(record, ms)
    if record == nil then return end
    nextMoveAt[record.id] = NPCZ.msNow() + (ms or NPCZ.WANDER_MAX_MS)
end
