-- NPCZ, client: driving a body -- its fight and its walk -- and the things
-- only a client can see.
--
-- In B42 multiplayer the server never drives a zombie; the client whose
-- player is nearest does (NPCZ.Client.drives). That client:
--   * looks for anyone the NPC holds a grudge against, turns, raises the
--     weapon and ASKS the server to fire (the server checks, rolls and
--     settles the shot, NPCZ_17_Combat);
--   * walks the body to the spot the server picked (NPCZ_18_Wander) and
--     back to it after a fight.
-- Every client also:
--   * plays each shot it is told about -- sound, flash, and the aim pose on
--     its own copy of the body;
--   * writes a wound on its own player when the server says it was hit;
--   * tells the server when its player aims at one of ours, or hits one.

if isServer() and not isClient() then return end

NPCZ = NPCZ or {}
NPCZ.Drive = NPCZ.Drive or {}

local D = NPCZ.Drive
local C = NPCZ.Client
local Body = NPCZ.Body
local Arms = NPCZ.Arms

-- record id -> per-body driving state (this machine only)
local state = {}

local COMBAT_EVERY_MS = 200
local AIM_HOLD_MS = 1500
local SHOT_POSE_MS = 1200
local ARRIVE_D2 = 0.8 * 0.8
local FAR_D2 = 1.5 * 1.5
local MAX_FAILED_WALKS = 2

local function stateOf(id)
    local st = state[id]
    if st == nil then
        st = { seq = nil, walking = false, failed = 0 }
        state[id] = st
    end
    return st
end

function D.isWalking(id)
    local st = state[tostring(id or "")]
    return st ~= nil and st.walking == true
end

-- Aiming at somebody (or just done): the post's facing must leave it alone.
function D.isFighting(id)
    local st = state[tostring(id or "")]
    if st == nil then return false end
    if st.down or st.target ~= nil or st.walker ~= nil or st.chasing == true then return true end
    return st.aimUntil ~= nil and NPCZ.msNow() < st.aimUntil
end

local function me()
    return getSpecificPlayer and getSpecificPlayer(0) or nil
end

local function playerNamed(user)
    for _, player in ipairs(NPCZ.players()) do
        if NPCZ.usernameOf(player) == user then return player end
    end
    return nil
end

-- ---------------------------------------------------------------- walkers

-- Every walker on this machine that is not a person, with where it stands,
-- taken a few times a second and only while some body of ours here shoots
-- walkers (a defended area, or AttackZombies) or is hunted. Both the fight and the hunt read this one list.
local walkers, walkersAt = {}, -1e12
local WALKERS_TTL_MS = 350
local MAX_SIGHT_CHECKS = 6

-- Only a body THIS client drives fights walkers from here (its copies are
-- played from the server's messages), so only those count -- with "Zumbis:
-- atacar" the default, counting every copy would have every client near an
-- NPC walking its whole zombie list three times a second for nothing. A
-- hunted NPC counts wherever it is driven: the walkers sent at it are the
-- ones this client drives.
local function anyBodyCares()
    local list = C.bodies()
    for index = 1, #list do
        local entry = list[index]
        local stamp = entry.stamp
        if stamp.hunted then return true end
        if NPCZ.shootsWalkers(stamp) and C.drives(entry.zed) then return true end
    end
    return false
end

local function walkerList()
    local now = NPCZ.msNow()
    if now - walkersAt < WALKERS_TTL_MS and now >= walkersAt then return walkers end
    walkersAt = now
    local out = {}
    if anyBodyCares() then
        local cell = getCell and getCell()
        local list = cell and NPCZ.invoke(cell, "getZombieList")
        local count = list and (NPCZ.invoke(list, "size") or 0) or 0
        for index = 0, count - 1 do
            local zed = NPCZ.invoke(list, "get", index)
            if zed and NPCZ.invoke(zed, "isDead") ~= true and C.identify(zed) == nil
                and not NPCZ.isPerson(zed) then
                local x, y = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
                if x then
                    out[#out + 1] = { zed = zed, x = x, y = y, z = NPCZ.invoke(zed, "getZ") or 0 }
                end
            end
        end
    end
    walkers = out
    return out
end

-- The nearest walker they would shoot (NPCZ.shootsWalkerAt), in range and
-- in sight.
local function findWalkerTarget(zed, stamp)
    if stamp.noammo or not NPCZ.shootsWalkers(stamp) then return nil end
    local profile = Arms.profile(stamp.weapon)
    local zx, zy, zz = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY"), NPCZ.invoke(zed, "getZ") or 0
    if zx == nil then return nil end
    local home = { x = stamp.ax, y = stamp.ay }
    local reach = Arms.reachOf(stamp)
    local range2 = reach * reach
    -- Candidates in range first (cheap arithmetic), then the sight check --
    -- a ray cast -- nearest first, stopping at the first one seen and after
    -- MAX_SIGHT_CHECKS: a horde in range is not fifty ray casts a scan.
    local candidates = {}
    local list = walkerList()
    for index = 1, #list do
        local w = list[index]
        if math.abs(w.z - zz) < 0.5 then
            local d2 = NPCZ.distance2(w.x, w.y, zx, zy)
            if d2 <= range2 and NPCZ.shootsWalkerAt(stamp, w.x, w.y, w.z, home) then
                w.d2 = d2
                candidates[#candidates + 1] = w
            end
        end
    end
    if #candidates == 0 then return nil end
    table.sort(candidates, function(a, b) return a.d2 < b.d2 end)
    for index = 1, math.min(#candidates, MAX_SIGHT_CHECKS) do
        local w = candidates[index]
        if NPCZ.invoke(zed, "CanSee", w.zed) ~= false then return w end
    end
    return nil
end

-- ------------------------------------------------------------------ fight

-- The nearest player this NPC is after, in range and in sight. `range`:
-- other than the gun's (the melee watch); it also looks with a dry gun.
local function findTarget(zed, stamp, range)
    if stamp.noammo and range == nil then return nil end
    if type(stamp.hostile) ~= "table" or #stamp.hostile == 0 then return nil end
    range = range or Arms.reachOf(stamp)
    local zx, zy, zz = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY"), NPCZ.invoke(zed, "getZ") or 0
    if zx == nil then return nil end

    local best, bestD2 = nil, range * range
    for index = 1, #stamp.hostile do
        local player = playerNamed(stamp.hostile[index])
        if player and NPCZ.invoke(player, "isAlive") ~= false then
            local px, py = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY")
            local pz = NPCZ.invoke(player, "getZ") or 0
            if px and math.abs(pz - zz) < 0.5 then
                local d2 = NPCZ.distance2(px, py, zx, zy)
                -- No shots through walls: the engine's own sight check.
                if d2 <= bestD2 and NPCZ.invoke(zed, "CanSee", player) ~= false then
                    best, bestD2 = player, d2
                end
            end
        end
    end
    return best
end

-- ------------------------------------------------------------------ chase

-- Somebody they hold a grudge against, out of their weapon's range or out
-- of sight: they go after them -- but only inside their own area (the
-- wander rects; without rects, CHASE_LEASH tiles from their spot). At the
-- edge they stop and face them. "Hold" orders: no chase at all.
local CHASE_REPATH_MS = 1500

-- The nearest player they are after within CHASE_RANGE, on their floor,
-- seen or not. With a chase area (stamp.chase), anyone they are after inside
-- that circle instead, however far from them.
local function findPrey(zed, stamp)
    if stamp.move == "hold" then return nil end
    if type(stamp.hostile) ~= "table" or #stamp.hostile == 0 then return nil end
    local zx, zy, zz = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY"), NPCZ.invoke(zed, "getZ") or 0
    if zx == nil then return nil end
    local area = stamp.chase
    local area2 = area and area.radius * area.radius or nil
    local best, bestD2 = nil, area and 1e12 or NPCZ.CHASE_RANGE * NPCZ.CHASE_RANGE
    for index = 1, #stamp.hostile do
        local player = playerNamed(stamp.hostile[index])
        if player and NPCZ.invoke(player, "isAlive") ~= false then
            local px, py = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY")
            local pz = NPCZ.invoke(player, "getZ") or 0
            if px and math.abs(pz - zz) < 0.5
                and (area == nil or NPCZ.distance2(px, py, area.x + 0.5, area.y + 0.5) <= area2) then
                local d2 = NPCZ.distance2(px, py, zx, zy)
                if d2 <= bestD2 then best, bestD2 = player, d2 end
            end
        end
    end
    return best
end

local function clampNumber(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

-- The point nearest (x, y) they may stand on: inside their chase area when
-- they have one, else inside the rect they are in (or their spot's), else
-- within the leash of their spot.
local function clampToArea(stamp, x, y, fromX, fromY)
    local area = stamp.chase
    if area then
        local cx, cy = area.x + 0.5, area.y + 0.5
        local dx, dy = x - cx, y - cy
        local d = math.sqrt(dx * dx + dy * dy)
        if d > area.radius and d > 0 then dx, dy = dx * area.radius / d, dy * area.radius / d end
        return cx + dx, cy + dy
    end
    local wander = type(stamp.wander) == "table" and stamp.wander or nil
    local rects = wander and type(wander.rects) == "table" and wander.rects or nil
    if rects and #rects > 0 then
        local rect = nil
        for _, r in ipairs(rects) do
            local x1, x2 = math.min(r.x1, r.x2), math.max(r.x1, r.x2)
            local y1, y2 = math.min(r.y1, r.y2), math.max(r.y1, r.y2)
            if fromX >= x1 and fromX < x2 + 1 and fromY >= y1 and fromY < y2 + 1 then rect = r break end
        end
        rect = rect or rects[1]
        local x1, x2 = math.min(rect.x1, rect.x2), math.max(rect.x1, rect.x2)
        local y1, y2 = math.min(rect.y1, rect.y2), math.max(rect.y1, rect.y2)
        return clampNumber(math.floor(x), x1, x2) + 0.5, clampNumber(math.floor(y), y1, y2) + 0.5
    end
    local ax, ay = tonumber(stamp.ax) or fromX, tonumber(stamp.ay) or fromY
    local leash = (wander and tonumber(wander.radius)) or NPCZ.CHASE_LEASH
    local dx, dy = x - ax, y - ay
    local d = math.sqrt(dx * dx + dy * dy)
    if d > leash and d > 0 then dx, dy = dx * leash / d, dy * leash / d end
    return ax + dx, ay + dy
end

-- Walk or run. They run while someone they hunt (stamp.hostile) is alive
-- and within RUN_NEAR of them -- the chase, and the way back to their spot
-- in the middle of a fight. Decided the same way on every machine from the
-- same summary, so a copy runs when its driver does, with no message of its
-- own. Looked at every RUN_CHECK_MS per body.
local RUN_NEAR = 40
local RUN_CHECK_MS = 250

local function gaitFor(zed, stamp, st, now)
    if st.gaitAt and now - st.gaitAt < RUN_CHECK_MS and now >= st.gaitAt then return st.gait end
    st.gaitAt = now
    local gait = "Walk"
    if type(stamp.hostile) == "table" and #stamp.hostile > 0 then
        local zx, zy = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
        for index = 1, #stamp.hostile do
            local player = zx and playerNamed(stamp.hostile[index])
            if player and NPCZ.invoke(player, "isAlive") ~= false then
                local px, py = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY")
                if px and NPCZ.distance2(px, py, zx, zy) <= RUN_NEAR * RUN_NEAR then
                    gait = "Run"
                    break
                end
            end
        end
    end
    st.gait = gait
    return gait
end

-- A step of the chase: run to the nearest point of the area to the prey.
-- The path is re-issued only when that point moved (re-issuing mid-walk
-- makes other clients see the body snap). The walk flag stays up the whole
-- chase, so the post's hold does not pull the body back meanwhile.
local function chase(zed, stamp, st, now, prey)
    local zx, zy = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
    local px, py = NPCZ.invoke(prey, "getX"), NPCZ.invoke(prey, "getY")
    if zx == nil or px == nil then return false end
    local cx, cy = clampToArea(stamp, px, py, zx, zy)
    local moved = st.chaseX == nil or NPCZ.distance2(cx, cy, st.chaseX, st.chaseY) > 0.7 * 0.7
    -- Standing idle short of the point: something ended the run (keep takes
    -- the body out of a zombie bite into idle), so it is run again.
    local stalled = NPCZ.invoke(zed, "getActionStateName") == "idle" and NPCZ.distance2(zx, zy, cx, cy) > 1.0
    if not st.chasing or ((moved or stalled) and now - (st.chaseAt or 0) >= CHASE_REPATH_MS) then
        st.chaseAt = now
        st.chaseX, st.chaseY = cx, cy
        Body.walkTo(zed, cx, cy, NPCZ.invoke(zed, "getZ") or 0, "Run")
    end
    st.chasing = true
    st.walking = true
    st.target, st.walker = nil, nil
    -- At the edge of their area: stand there and face them.
    if NPCZ.distance2(zx, zy, cx, cy) <= 1.0 then Body.faceObject(zed, prey) end
    return true
end

local function endChase(zed, st)
    if not st.chasing then return end
    st.chasing = false
    st.chaseX, st.chaseY = nil, nil
    Body.stopWalk(zed)
    st.walking = false
    st.failed = 0
end

-- ------------------------------------------------------------ melee fight

-- Out of rounds with a melee weapon (stamp.melee): they stand their ground.
-- Whoever they are after within MELEE_WATCH is faced; once within reach, hit.
-- They never chase -- a worker stays at the post -- and a walker counts only
-- if they fight walkers (their area, AttackZombies) or walkers come for them
-- (hunted: then any walker close enough).
local MELEE_WATCH = 6
local SWING_POSE_MS = 900

local function findMeleeWalker(zed, stamp)
    local anyWalker = stamp.hunted == true
    if not anyWalker and not NPCZ.shootsWalkers(stamp) then return nil end
    local zx, zy, zz = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY"), NPCZ.invoke(zed, "getZ") or 0
    if zx == nil then return nil end
    local home = { x = stamp.ax, y = stamp.ay }
    local best, bestD2 = nil, MELEE_WATCH * MELEE_WATCH
    local list = walkerList()
    for index = 1, #list do
        local w = list[index]
        if math.abs(w.z - zz) < 0.5 and (anyWalker or NPCZ.shootsWalkerAt(stamp, w.x, w.y, w.z, home)) then
            local d2 = NPCZ.distance2(w.x, w.y, zx, zy)
            if d2 <= bestD2 then best, bestD2 = w, d2 end
        end
    end
    return best
end

local function meleeFight(zed, stamp, st, now, melee)
    local reach = tonumber(melee.reach) or 1.2
    -- Someone they are after, anywhere in chase range: out of reach, they
    -- go after them (inside their area); within reach, they swing.
    local prey = findPrey(zed, stamp)
    if prey then
        local zx, zy = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
        local px, py = NPCZ.invoke(prey, "getX"), NPCZ.invoke(prey, "getY")
        if zx and px and NPCZ.distance2(zx, zy, px, py) > reach * reach then
            return chase(zed, stamp, st, now, prey)
        end
    end
    endChase(zed, st)

    local target = prey and findTarget(zed, stamp, MELEE_WATCH) or nil
    local walker = target == nil and findMeleeWalker(zed, stamp) or nil
    st.target, st.walker = target, walker
    if target == nil and walker == nil then
        if st.swingUntil and now > st.swingUntil then
            Body.endClip(zed)
            st.swingUntil = nil
        end
        return false
    end
    if st.walking then
        Body.stopWalk(zed)
        st.walking = false
    end

    local tx, ty
    if target then
        Body.faceObject(zed, target)
        tx, ty = NPCZ.invoke(target, "getX"), NPCZ.invoke(target, "getY")
    else
        tx = NPCZ.invoke(walker.zed, "getX") or walker.x
        ty = NPCZ.invoke(walker.zed, "getY") or walker.y
        Body.facePoint(zed, tx, ty)
    end
    local zx, zy = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
    local reach = tonumber(melee.reach) or 1.2
    if zx and tx and NPCZ.distance2(zx, zy, tx, ty) <= reach * reach and now >= (st.nextShotAt or 0) then
        st.nextShotAt = now + (tonumber(melee.gapMs) or 1400)
        Body.plantClip(zed, melee.clip)
        st.swingUntil = now + SWING_POSE_MS
        st.aimUntil = st.swingUntil
        if target then
            C.send("swing", { id = stamp.id, user = NPCZ.usernameOf(target) })
        else
            C.send("swing", {
                id = stamp.id, zid = NPCZ.onlineIdOf(walker.zed),
                x = tx, y = ty, z = NPCZ.invoke(walker.zed, "getZ") or walker.z,
            })
        end
    elseif st.swingUntil and now > st.swingUntil then
        Body.endClip(zed)
        st.swingUntil = nil
    end
    return true
end

local function fight(zed, stamp, st, now)
    if now - (st.combatAt or 0) < COMBAT_EVERY_MS then
        -- Between target checks the body keeps turning with the target: a
        -- player on the move is somewhere else a fifth of a second later.
        if st.target ~= nil then
            Body.faceObject(zed, st.target)
        elseif st.walker ~= nil then
            Body.faceObject(zed, st.walker.zed)
        end
        -- A chase is a fight too: the walk back to the spot must wait.
        return st.target ~= nil or st.walker ~= nil or st.chasing == true
    end
    st.combatAt = now

    -- A dry gun and a melee weapon in the bag: the melee fight instead.
    if stamp.noammo and type(stamp.melee) == "table" then
        return meleeFight(zed, stamp, st, now, stamp.melee)
    end

    local target = findTarget(zed, stamp)
    st.target = target
    if target ~= nil then
        -- In sight and in range: stop where they are and shoot.
        endChase(zed, st)
    elseif not stamp.noammo then
        -- Out of range or out of sight: after them, inside the area. People
        -- come before walkers.
        local prey = findPrey(zed, stamp)
        if prey then return chase(zed, stamp, st, now, prey) end
    end
    endChase(zed, st)

    -- No person to shoot: a walker inside the post, if they defend it.
    -- People always come first.
    if target == nil then
        local walker = st.walker
        if now - (st.defendAt or 0) >= NPCZ.DEFEND_SCAN_MS then
            st.defendAt = now
            walker = findWalkerTarget(zed, stamp)
            st.walker = walker
        end
        if walker and NPCZ.invoke(walker.zed, "isDead") ~= true then
            if st.walking then
                Body.stopWalk(zed)
                st.walking = false
            end
            local wx, wy = NPCZ.invoke(walker.zed, "getX") or walker.x, NPCZ.invoke(walker.zed, "getY") or walker.y
            Body.facePoint(zed, wx, wy)
            Body.plantClip(zed, Body.aimClipFor(stamp.weapon))
            st.aimUntil = now + AIM_HOLD_MS
            local profile = Arms.profile(stamp.weapon)
            if now >= (st.nextShotAt or 0) then
                st.nextShotAt = now + profile.gapMs
                C.send("fireZombie", {
                    id = stamp.id, zid = NPCZ.onlineIdOf(walker.zed),
                    x = wx, y = wy, z = NPCZ.invoke(walker.zed, "getZ") or walker.z,
                })
            end
            return true
        end
        st.walker = nil
        if st.aimUntil and now > st.aimUntil then
            Body.endClip(zed)
            st.aimUntil = nil
        end
        return false
    end

    -- A fight stops a walk; they go back to their spot once it is over.
    if st.walking then
        Body.stopWalk(zed)
        st.walking = false
    end

    Body.faceObject(zed, target)
    Body.plantClip(zed, Body.aimClipFor(stamp.weapon))
    st.aimUntil = now + AIM_HOLD_MS

    local profile = Arms.profile(stamp.weapon)
    if now >= (st.nextShotAt or 0) then
        st.nextShotAt = now + profile.gapMs
        C.send("fire", { id = stamp.id, user = NPCZ.usernameOf(target) })
    end
    return true
end

-- ------------------------------------------------------------------- walk

-- A walk gets WALK_TIMEOUT_MS, or more for a long way (back from a chase):
-- about 1.5 s a tile. Given up too early, a long walk home ended in the
-- hold's snap -- a teleport.
local function startWalk(st, now, d2)
    st.walking = true
    st.walkStart = now
    st.issuedAt = nil
    st.walkBudget = math.max(NPCZ.WALK_TIMEOUT_MS, math.sqrt(d2 or 0) * 1500)
end

local function walk(zed, stamp, st, now)
    if stamp.ax == nil or stamp.ay == nil then return end
    local tx, ty, tz = math.floor(stamp.ax) + 0.5, math.floor(stamp.ay) + 0.5, stamp.az or 0
    local x, y = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
    if x == nil then return end
    local d2 = NPCZ.distance2(x, y, tx, ty)

    -- A new spot from the server is a new walk. The first time a body is
    -- seen, its spot is where it already stands: no walk.
    if st.seq == nil then
        st.seq = stamp.gseq
    elseif stamp.gseq ~= st.seq then
        st.seq = stamp.gseq
        st.failed = 0
        startWalk(st, now, d2)
    end

    -- Off its spot and not on the way (a fight pulled it off, a walk failed):
    -- walk back, a couple of times at most, before the hold puts it there.
    if not st.walking and d2 > FAR_D2 and (st.failed or 0) < MAX_FAILED_WALKS then
        startWalk(st, now, d2)
    end
    if not st.walking then return end

    if d2 <= ARRIVE_D2 then
        Body.stopWalk(zed)
        st.walking = false
        st.failed = 0
        return
    end

    if now - (st.walkStart or now) > (st.walkBudget or NPCZ.WALK_TIMEOUT_MS) then
        Body.stopWalk(zed)
        st.walking = false
        st.failed = (st.failed or 0) + 1
        return
    end

    -- Path once, then again only if the body ended up standing idle (a path
    -- that never started). Re-issuing a path mid-walk makes other clients
    -- see the body snap.
    local action = NPCZ.invoke(zed, "getActionStateName") or ""
    if st.issuedAt == nil or (action == "idle" and now - st.issuedAt > 2000) then
        Body.walkTo(zed, tx, ty, tz, gaitFor(zed, stamp, st, now))
        st.issuedAt = now
    end
end

-- ---------------------------------------------------------------- update

-- Called for every body of ours on this machine, several times a frame
-- (per-zombie update and the per-tick pass); cheap when nothing changed.
function D.update(zed, stamp, driving)
    local st = stateOf(stamp.id)
    local now = NPCZ.msNow()

    -- Every machine: the driver so the body moves at that pace (root motion),
    -- a copy so it shows the run the driver is doing.
    Body.setGait(zed, gaitFor(zed, stamp, st, now))

    if not driving then
        -- A copy: the driver walks it and aims it. Only the pose of a shot we
        -- were told about is ours to end.
        st.walking = false
        st.seq = stamp.gseq
        if st.poseUntil and now > st.poseUntil then
            Body.endClip(zed)
            st.poseUntil = nil
        end
        return
    end

    -- On the floor (a knockdown, a ragdoll fall) or staggering: no aim, no
    -- shot, no swing until keep (NPCZ_04_Body) has them up again. The pose
    -- is dropped so the aim is planted afresh once they stand; `down` keeps
    -- the post's snap off a body lying there (D.isFighting).
    if Body.isDown(zed) then
        st.down = true
        Body.endClip(zed)
        return
    end
    st.down = nil

    if fight(zed, stamp, st, now) then return end
    walk(zed, stamp, st, now)
end

-- -------------------------------------------------------------- the wire

-- A zombie's health, as the server now has it (a walker shot by an NPC, an
-- NPC bitten by a walker). At 0 it dies here too.
local function findZombieNear(zid, x, y, z)
    -- The squares around the point, not this client's whole zombie list:
    -- this runs for every shot and swing it hears about.
    local best, bestD2, byId = nil, 1.5 * 1.5, nil
    NPCZ.eachZombieNear(x, y, z, 2, function(zed)
        local zx, zy = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
        if zx == nil then return false end
        local d2 = NPCZ.distance2(zx, zy, x, y)
        if zid and zid >= 0 and NPCZ.onlineIdOf(zed) == zid and d2 <= 9 then
            byId = zed
            return true
        end
        if d2 < bestD2 then best, bestD2 = zed, d2 end
        return false
    end)
    return byId or best
end

-- A walker an NPC hit and did not kill flinches: the game's own hit
-- reactions (AnimSets/zombie/bumped/npcz_hit_*.xml), shot or struck. The
-- pose is ended by a timer (reactions, below) in case the clip's own end
-- event does not get the walker out of it.
local REACT_MS = 1100
local reacting = {}      -- walker -> ms at which its pose is ended
local REACTIONS = {
    shot = { "NPCZHitShotL", "NPCZHitShotR", "NPCZHitShotBelly" },
    melee = { "NPCZHitHeadL", "NPCZHitHeadR", "NPCZHitHeadTop" },
}

local function react(zed, kind)
    local list = REACTIONS[kind]
    if zed == nil or list == nil or NPCZ.isPerson(zed) then return end
    if NPCZ.invoke(zed, "isDead") == true then return end
    local now = NPCZ.msNow()
    if (reacting[zed] or 0) > now then return end
    reacting[zed] = now + REACT_MS
    Body.plantClip(zed, list[1 + NPCZ.rand(#list)])
end

local function endReactions(now)
    for zed, untilMs in pairs(reacting) do
        if now > untilMs then
            reacting[zed] = nil
            Body.endClip(zed)
        end
    end
end

-- The new health on this machine's copy. `kind` ("shot" / "melee"): an NPC
-- hit it, and it flinches when it lives.
local function applyHealth(zid, x, y, h, kind, z)
    x, y, h = tonumber(x), tonumber(y), tonumber(h)
    if x == nil or y == nil or h == nil then return end
    local zed = findZombieNear(tonumber(zid), x, y, z)
    if zed == nil then return end
    local current = NPCZ.invoke(zed, "getHealth") or h
    if h < current then NPCZ.call(zed, "setHealth", h) end
    if h <= 0 then
        NPCZ.call(zed, "setHealth", 0)
    elseif kind then
        react(zed, kind)
    end
end

C.on("zhealth", function(args)
    applyHealth(args.zid, args.x, args.y, args.h, nil, args.z)
end)

-- A bullet that landed on a vehicle (NPCZ_17_Combat): the game's own impact
-- sound, where the vehicle stands. Only these names are played.
local VEHICLE_SOUNDS = { HitVehiclePartWithWeapon = true, HitVehicleWindowWithWeapon = true }

-- A tyre the server let the air out of (vid, tire), on the car this client
-- sits in: the car's physics run on the client that drives it, and the
-- server's part data alone does not reach them -- the wheel goes flat here.
local function flatTire(args)
    local me = getPlayer and getPlayer()
    local car = me and NPCZ.invoke(me, "getVehicle")
    if car == nil or tostring(NPCZ.invoke(car, "getId")) ~= tostring(args.vid) then return end
    local part = NPCZ.invoke(car, "getPartById", tostring(args.tire))
    if part == nil then return end
    NPCZ.call(part, "setContainerContentAmount", 0)
    local wheel = tonumber(NPCZ.invoke(part, "getWheelIndex"))
    if wheel and wheel >= 0 then NPCZ.call(car, "setTireInflation", wheel, 0) end
end

-- A shot, as settled by the server: every client plays it on its copy. A
-- hit on a walker carries the walker's new health (zid, zx, zy, h); one on a
-- vehicle, where and how it sounds (vx, vy, vz, vsnd), and the tyre it
-- flattened (vid, tire).
C.on("shoot", function(args)
    if args.h ~= nil then applyHealth(args.zid, args.zx, args.zy, args.h, "shot", args.zz) end
    if args.vsnd and VEHICLE_SOUNDS[args.vsnd] and tonumber(args.vx) and tonumber(args.vy) then
        local square = NPCZ.squareAt(tonumber(args.vx), tonumber(args.vy), tonumber(args.vz) or 0)
        if square then NPCZ.call(square, "playSound", args.vsnd) end
    end
    if args.tire and args.vid then flatTire(args) end
    local entry = C.bodyById(args.id)
    if entry == nil then return end
    local zed = entry.zed
    Arms.playShot(zed, args.weapon)

    local driving = C.drives(zed)
    if driving then
        Arms.makeNoise(zed, args.weapon)
        return
    end
    -- A copy shows the aim for a moment, turned to whoever was shot at --
    -- unless this copy lies on the floor (the sound alone, then).
    if Body.isDown(zed) then return end
    local target = args.user and playerNamed(args.user) or nil
    if target then
        Body.faceObject(zed, target)
    elseif args.tx and args.ty then
        Body.facePoint(zed, args.tx, args.ty)
    end
    Body.plantClip(zed, Body.aimClipFor(args.weapon))
    stateOf(entry.stamp.id).poseUntil = NPCZ.msNow() + SHOT_POSE_MS
end)

-- A melee swing, as settled by the server: the sound everywhere, the swing
-- on every copy (the driver already plays it), and a walker's new health
-- when it landed on one.
C.on("swing", function(args)
    if args.h ~= nil then applyHealth(args.zid, args.zx, args.zy, args.h, "melee", args.zz) end
    local entry = C.bodyById(args.id)
    if entry == nil then return end
    local zed = entry.zed
    Arms.playSwing(zed, args.t)
    if C.drives(zed) or args.clip == nil or Body.isDown(zed) then return end
    local target = args.user and playerNamed(args.user) or nil
    if target then
        Body.faceObject(zed, target)
    elseif args.tx and args.ty then
        Body.facePoint(zed, args.tx, args.ty)
    end
    Body.plantClip(zed, args.clip)
    stateOf(entry.stamp.id).poseUntil = NPCZ.msNow() + SWING_POSE_MS
end)

-- -------------------------------------------------------------------- hunt

-- Walkers do not go for our people by themselves: to the engine the body is
-- one of theirs. For every hunted NPC here, the walkers THIS client drives
-- (nearest player rule, the same as for our bodies) are walked over to it and,
-- once there, bite -- the server checks and takes the health off. A walker
-- with a player right next to it is left to go after the player.
local hunters = {}          -- walker -> { pathAt, biteAt, clipUntil }
local huntersResetAt = 0
local huntAt = 0

-- Is this walker busy with a player? One right next to it, or the player it
-- is already after being nearer than the NPC (the nearer prey wins, so a
-- walker does not turn away from someone it is about to reach).
-- A player a walker would really go for: alive, and not someone the game
-- itself keeps walkers off (invisible, god mode, ghost -- an admin at work).
local function isPrey(player)
    if player == nil or NPCZ.invoke(player, "isAlive") == false then return false end
    if NPCZ.invoke(player, "isInvisible") == true then return false end
    if NPCZ.invoke(player, "isGodMod") == true then return false end
    if NPCZ.invoke(player, "isGhostMode") == true then return false end
    return true
end

-- Is this walker busy with a player instead? Only a real prey counts, and
-- only one nearer to the walker than the NPC: right next to it (within
-- HUNT_PLAYER_NEAR), or the one it is already after. A player standing by
-- the NPC does not make the walkers around them forget the NPC.
local function busyWithPlayer(w, npcD2)
    local players = NPCZ.players()
    local r2 = NPCZ.HUNT_PLAYER_NEAR * NPCZ.HUNT_PLAYER_NEAR
    for index = 1, #players do
        local player = players[index]
        local px, py = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY")
        if px then
            local d2 = NPCZ.distance2(px, py, w.x, w.y)
            if d2 <= r2 and d2 < npcD2 and isPrey(player) then return true end
        end
    end
    local target = NPCZ.invoke(w.zed, "getTarget")
    if target ~= nil then
        local isPlayer = false
        pcall(function() isPlayer = instanceof(target, "IsoPlayer") end)
        if isPlayer and isPrey(target) then
            local tx, ty = NPCZ.invoke(target, "getX"), NPCZ.invoke(target, "getY")
            if tx and NPCZ.distance2(tx, ty, w.x, w.y) < npcD2 then return true end
        end
    end
    return false
end

local function hunt()
    local now = NPCZ.msNow()
    if now - huntersResetAt > 10000 or now < huntersResetAt then
        -- A walker still in its bite pose is let out of it before its state
        -- is forgotten, or it would stand frozen mid-bite.
        for walker, ws in pairs(hunters) do
            if ws.clipUntil then Body.endClip(walker) end
        end
        hunters, huntersResetAt = {}, now
    end
    -- hit reactions that ran their course, and bite poses, end here
    endReactions(now)
    for walker, ws in pairs(hunters) do
        if ws.clipUntil and now > ws.clipUntil then
            Body.endClip(walker)
            ws.clipUntil = nil
        end
    end
    if now - huntAt < NPCZ.HUNT_SCAN_MS then return end
    huntAt = now

    local bodies = C.bodies()
    local list = nil
    for b = 1, #bodies do
        local entry = bodies[b]
        if entry.stamp.hunted then
            list = list or walkerList()
            local nx, ny = NPCZ.invoke(entry.zed, "getX"), NPCZ.invoke(entry.zed, "getY")
            local nz = NPCZ.invoke(entry.zed, "getZ") or 0
            if nx then
                local range2 = NPCZ.HUNT_RANGE * NPCZ.HUNT_RANGE
                for index = 1, #list do
                    local w = list[index]
                    local d2 = NPCZ.distance2(w.x, w.y, nx, ny)
                    if d2 <= range2 and math.abs(w.z - nz) < 0.5 and C.drives(w.zed)
                        and not busyWithPlayer(w, d2) then
                        local ws = hunters[w.zed]
                        if ws == nil then
                            ws = {}
                            hunters[w.zed] = ws
                        end
                        if d2 > NPCZ.BITE_RANGE * NPCZ.BITE_RANGE then
                            if now - (ws.pathAt or 0) >= NPCZ.HUNT_REPATH_MS then
                                ws.pathAt = now
                                NPCZ.call(w.zed, "pathToLocationF", nx, ny, nz)
                            end
                        elseif now - (ws.biteAt or 0) >= NPCZ.BITE_EVERY_MS then
                            ws.biteAt = now
                            Body.facePoint(w.zed, nx, ny)
                            Body.plantClip(w.zed, "NPCZBite")
                            ws.clipUntil = now + 900
                            C.send("bite", {
                                id = entry.stamp.id, zid = NPCZ.onlineIdOf(w.zed),
                                x = w.x, y = w.y, z = w.z,
                            })
                        end
                    end
                end
            end
        end
    end
end

Events.OnTick.Add(function()
    if not NPCZ.enabled() then return end
    local ok, err = pcall(hunt)
    if not ok then NPCZ.err("hunt", err) end
end)

-- We were hit: the wound shows here at once (the server wrote it on its
-- own copy of us too, which is the one that lasts).
C.on("hurt", function(args)
    local player = me()
    if player == nil then return end
    Arms.hurtPlayer(player, args)
    Arms.hurtFx(player)
end)

-- ---------------------------------------------------- what our player does

-- Our player hit one of ours: tell the server who did it. In single player
-- the server half hears the same event directly.
local function onHitZombie(zombie, wielder)
    if not (isClient and isClient()) then return end
    local player = me()
    if player == nil or wielder ~= player then return end
    local stamp = C.stampFor(zombie)
    if stamp then C.send("hitBy", { id = stamp.id }) end
end

if Events.OnHitZombie then Events.OnHitZombie.Add(onHitZombie) end

-- Our player aiming at one of ours: they warn, and the owner mod may decide
-- that three warnings are enough.
local AIM_RANGE = 12
local AIM_DOT = 0.93
local aimReportedAt = {}
local aimCheckAt = 0

local function checkAim()
    local now = NPCZ.msNow()
    if now - aimCheckAt < 250 then return end
    aimCheckAt = now

    local player = me()
    if player == nil or NPCZ.invoke(player, "isAiming") ~= true then return end
    local px, py, pz = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY"), NPCZ.invoke(player, "getZ") or 0
    local forward = NPCZ.invoke(player, "getForwardDirection")
    local fx, fy = forward and NPCZ.invoke(forward, "getX"), forward and NPCZ.invoke(forward, "getY")
    if px == nil or fx == nil or fy == nil then return end
    local flen = math.sqrt(fx * fx + fy * fy)
    if flen < 0.01 then return end
    fx, fy = fx / flen, fy / flen

    local list = C.bodies()
    for index = 1, #list do
        local entry = list[index]
        local zx, zy = NPCZ.invoke(entry.zed, "getX"), NPCZ.invoke(entry.zed, "getY")
        local zz = NPCZ.invoke(entry.zed, "getZ") or 0
        if zx and math.abs(zz - pz) < 0.5 then
            local dx, dy = zx - px, zy - py
            local d = math.sqrt(dx * dx + dy * dy)
            if d > 0.5 and d <= AIM_RANGE and (dx * fx + dy * fy) / d >= AIM_DOT then
                local id = entry.stamp.id
                if now - (aimReportedAt[id] or 0) >= NPCZ.AIM_REPORT_MS then
                    aimReportedAt[id] = now
                    C.send("aimedAt", { id = id, threat = NPCZ.Arms.threatOf(player) })
                end
            end
        end
    end
end

Events.OnTick.Add(function()
    if not NPCZ.enabled() then return end
    local ok, err = pcall(checkAim)
    if not ok then NPCZ.err("aim", err) end
end)
