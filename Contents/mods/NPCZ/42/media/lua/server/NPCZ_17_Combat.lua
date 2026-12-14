-- NPCZ: who an NPC is after, and every shot it fires.
--
-- An NPC does not start fights. Somebody hits it, and from then on it shoots
-- that person on sight for a while (a grudge). Everything that decides is
-- here, on the server:
--
--   * a hit on one of ours is learned three ways -- the engine's OnHitZombie
--     where it fires on this machine, the attacker's own client reporting
--     the hit (hitBy), and, as a last resort, health that went missing with
--     a player as the last attacker;
--   * the client that drives the body sees the target and asks to fire
--     (fire); the server checks the grudge, the range and the pace, rolls
--     the hit, writes the wound on its own copy of the player (the one that
--     counts in B42), tells the victim's client, and tells everyone near to
--     play the shot;
--   * a player aiming at an NPC is warned (aimedAt); NPCZ only warns, the
--     owner mod decides what three warnings cost;
--   * a hurt NPC can be bandaged by a player (patch), and badly hurt uses a
--     bandage it carries on itself (selfPatch).
--
--   * walkers (per NPC by the owner mod, or for all by the sandbox):
--       - inside the NPC's defend area they are shot, and with the sandbox
--         option AttackZombies anywhere outside the area a mod spared
--         (NPCZ.shootsWalkerAt) -- the driving client
--         picks the walker and asks (fireZombie), the server rolls the hit
--         and writes the walker's new health;
--       - near an NPC that is hunted they come for it and bite -- the client
--         that drives the WALKER walks it over and asks (bite), the server
--         checks the distance and takes the health off the NPC.
--     A zombie's health is the server's in multiplayer: it is written here
--     and sent to every client near (zhealth), which is how the reference
--     mod kills walkers it shoots. A kill is health 0 with the cell's stand-in
--     zombie as the attacker, so no player gets the credit (no kill rubies).
--
-- Listener events (NPCZ.API.listen): "attacked" { user, first },
-- "alerted" { user, ally } (a squad-mate was attacked: same grudge),
-- "aimedAt" { user, count, threat = "gun"|"melee"|"none" }, "patched" { user }, "killedZombie" { kills }.

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.Combat = NPCZ.Combat or {}

local C = NPCZ.Combat
local R = NPCZ.Registry
local Server = NPCZ.Server
local Bodies = NPCZ.Bodies
local Arms = NPCZ.Arms

local hitSeen = {}      -- "id|user" -> ms of the last hit counted
local lastShotAt = {}   -- record id -> ms of the last shot
local aimTimes = {}     -- "id|user" -> { ms, ... } warnings inside the window
local patchGuard = {}   -- username -> ms before which no new patch

local function isPlayer(object)
    if object == nil then return false end
    local ok, yes = pcall(function() return instanceof(object, "IsoPlayer") end)
    return ok and yes == true
end

local function isDedicatedOrHost()
    return isServer and isServer()
end

local function playerByName(user)
    if user == nil then return nil end
    for _, player in ipairs(NPCZ.players()) do
        if NPCZ.usernameOf(player) == tostring(user) then return player end
    end
    return nil
end

local function grudgeMs()
    return math.floor(NPCZ.sandboxNumber("GrudgeMinutes", 1, 240, NPCZ.GRUDGE_MS / 60000)) * 60000
end

-- --------------------------------------------------------------- grudges

function C.isHostileTo(record, user)
    if record == nil or user == nil then return false end
    if NPCZ.Orders and NPCZ.Orders.neverFires(record) then return false end
    local untilMs = record.grudges and record.grudges[tostring(user)]
    return untilMs ~= nil and untilMs > NPCZ.msNow()
end

function C.forgive(record, user)
    if record == nil or record.grudges == nil then return false end
    local key = tostring(user or "")
    if record.grudges[key] == nil then return false end
    record.grudges[key] = nil
    Server.syncAll()
    return true
end

-- The NPC's squad: the owner mod puts the same meta.squad on people who
-- stand together (an outpost's keeper and mercenary). nil: on their own.
local function squadOf(record)
    local squad = record and record.meta and record.meta.squad
    if squad == nil or squad == "" then return nil end
    return tostring(squad)
end

-- One of them was attacked: the rest of the squad holds the same grudge,
-- for as long, and says so. Never those ordered not to fire.
function C.alertSquad(record, user, untilMs)
    local squad = squadOf(record)
    if squad == nil then return 0 end
    local count = 0
    for _, ally in pairs(R.all()) do
        if ally ~= record and squadOf(ally) == squad
            and ally.state ~= NPCZ.STATE.DEAD and ally.state ~= NPCZ.STATE.GONE
            and not (NPCZ.Orders and NPCZ.Orders.neverFires(ally)) then
            ally.grudges = ally.grudges or {}
            local had = (tonumber(ally.grudges[user]) or 0) > NPCZ.msNow()
            if (tonumber(ally.grudges[user]) or 0) < untilMs then ally.grudges[user] = untilMs end
            if not had then
                Server.say(ally, "angry")
                -- Not "attacked": nobody touched this one (an owner mod
                -- would tell its owners twice, once falsely).
                R.emit("alerted", ally, { user = user, ally = record.id })
            end
            count = count + 1
        end
    end
    return count
end

-- A player hurt this NPC. Returns true when it counted (not a duplicate of a
-- hit already learned another way).
-- A story character that is immortal (NPCZ_40_Chars: a beginners' guide, a
-- quest giver) is untouchable: a hit, a gun pointed at them or a bite is
-- not news at all -- no grudge, no words, no "attacked" for an owner mod.
local function untouchable(record)
    return record ~= nil and record.immortal == true and record.quiet == true
end
C.untouchable = untouchable

function C.noteHit(record, player, source)
    if record == nil or not isPlayer(player) then return false end
    if record.state == NPCZ.STATE.DEAD or record.state == NPCZ.STATE.GONE then return false end
    if untouchable(record) then return false end
    local user = NPCZ.usernameOf(player)
    if user == nil then return false end

    local now = NPCZ.msNow()
    -- Who hit them last, and when: the killer, should this be the end of
    -- them (NPCZ_11_Registry.markDead -> "died" { killer }). Every hit
    -- counts here, duplicates too.
    record.lastHitBy, record.lastHitAt = user, now
    -- What they hit with, for the kill log (NPCZ_16_KillLog). Bare hands: nil.
    local held = NPCZ.invoke(player, "getPrimaryHandItem")
    record.lastHitWeapon = held and NPCZ.invoke(held, "getDisplayName") or nil
    local key = record.id .. "|" .. user
    if now - (hitSeen[key] or 0) < 400 then return false end
    hitSeen[key] = now

    local first = not C.isHostileTo(record, user)
    -- Ordered never to fire: they take it, and hold no grudge.
    local untilMs = now + grudgeMs()
    if not (NPCZ.Orders and NPCZ.Orders.neverFires(record)) then
        record.grudges = record.grudges or {}
        record.grudges[user] = untilMs
    end
    -- Hit one of the post's people, and the whole post is after you.
    C.alertSquad(record, user, untilMs)

    Server.say(record, first and "angry" or "hurt", true)
    NPCZ.log(tostring(record.name) .. " (" .. record.id .. ") agredido por " .. user
        .. " [" .. tostring(source) .. "]")
    R.emit("attacked", record, { user = user, first = first, source = source })
    Server.syncAll()
    return true
end

-- The body lost health and nobody reported a hit: the engine's own "last
-- attacker" may still know who.
function C.noteHealthDrop(record, zed)
    local attacker = NPCZ.invoke(zed, "getAttackedBy")
    if isPlayer(attacker) then C.noteHit(record, attacker, "vida") end
end

-- The NPC's own health (record.hp) goes down by `amount`; at 0 the body is
-- killed, with `killer` as the one who did it.
function C.hurtNPC(record, amount, killer)
    if record == nil or (tonumber(amount) or 0) <= 0 then return end
    if record.state == NPCZ.STATE.DEAD or record.state == NPCZ.STATE.GONE then return end
    -- A story character (NPCZ_40_Chars) takes no harm, bites included.
    if record.immortal then return end
    record.hp = math.max(0, (tonumber(record.hp) or 0) - amount)
    if record.hp <= 0 then
        local zed = Bodies.of(record.id)
        if zed then
            -- The loot goes on now (with Invulnerable it was held back).
            Bodies.refreshDeathLoot(record, zed, false, true)
            C.setZombieHealth(zed, 0, killer)
        end
    end
    Server.syncAll()
end

-- The body took `lost` health (NPCZ_13_Bodies.watchHealth). A player hit
-- them: a grudge either way -- but from further off than their own weapon
-- reaches, the hit does no harm. Anything else (a fire, a fall) counts.
--
-- The invulnerable (NPCZ.Bodies.invulnerable: immortal, or covered by the
-- sandbox option) lose no health to the engine at all. A vehicle hit often
-- carries no attacker, so "only players" cannot be told apart from a fire or a
-- fall -- all of it is ignored. The grudge still counts, and a walker's bite
-- (handleBite) still hurts: it does not come through here.
function C.bodyHit(record, zed, lost)
    local attacker = NPCZ.invoke(zed, "getAttackedBy")
    if isPlayer(attacker) then
        C.noteHit(record, attacker, "vida")
    end
    if Bodies.invulnerable(record) then return end
    -- How far a hit still hurts: the record's hurtReach when set (bandits:
    -- as far as their boss shoots, NPCZ_30_Events), else their own reach.
    if isPlayer(attacker) then
        local distance = Server.distanceTo(attacker, record)
        local reach = tonumber(record.hurtReach) or (Arms.reachOf(record) + NPCZ.OUT_OF_REACH_SLACK)
        if distance > reach then
            NPCZ.dbg(tostring(record.id) .. ": tiro de " .. math.floor(distance)
                .. " tiles, fora do alcance (" .. math.floor(reach) .. "): sem dano")
            return
        end
    end
    -- Their armour, the way a player's works (below), then any flat cut an
    -- owner mod set (record.damageCut).
    if isPlayer(attacker) then lost = C.throughArmor(record, lost, attacker) end
    local cut = tonumber(record.damageCut) or 0
    if cut > 0 then lost = lost * (1 - NPCZ.clamp(cut, 0, 0.9, 0)) end
    C.hurtNPC(record, lost, attacker)
end

-- ------------------------------------------------------------ NPC armour
--
-- record.armor = { vest = fullType, helmet = fullType } (either may be nil):
-- what the NPC wears, and it protects them exactly as a player's clothing
-- protects the player (NPCZ_06_Arms.absorb, the same rule):
--   * a hit lands on the head, the torso or a limb (HIT_AREAS); only the
--     piece covering that area counts -- a vest the torso, a helmet the head;
--   * its defence is the item's own (bullet for a shot, scratch for a
--     blow: a bullet vest 100/55, an army helmet 0/80), times the condition
--     it has left;
--   * damage drops by up to 75%; with the defence as the chance the piece
--     stops it (half of the rest gets through as the blow);
--   * every hit it takes wears it one point -- the entry in their
--     inventory, so the piece that drops on the corpse is as worn as it got.
local HIT_AREAS = { { "head", 15 }, { "torso", 50 }, { "limbs", 35 } }

local function rollArea()
    local roll = NPCZ.rand(100)
    for index = 1, #HIT_AREAS do
        roll = roll - HIT_AREAS[index][2]
        if roll < 0 then return HIT_AREAS[index][1] end
    end
    return "limbs"
end

local conditionMaxCache = {}
local function conditionMax(fullType)
    local cached = conditionMaxCache[fullType]
    if cached ~= nil then return cached end
    local item = Arms.makeItem(fullType)
    cached = item and tonumber(NPCZ.invoke(item, "getConditionMax")) or 0
    conditionMaxCache[fullType] = cached
    return cached
end

local function armorEntry(record, fullType)
    local Inv = NPCZ.Inventory
    local inv = Inv and Inv.of(record)
    for _, entry in ipairs(inv and inv.list or {}) do
        if entry.t == fullType then return entry end
    end
    return nil
end

function C.throughArmor(record, lost, attacker)
    local armor = type(record.armor) == "table" and record.armor or nil
    if armor == nil or (tonumber(lost) or 0) <= 0 then return lost end
    local area = rollArea()
    local piece = (area == "head" and armor.helmet) or (area == "torso" and armor.vest) or nil
    if piece == nil then return lost end

    local melee = Arms.threatOf(attacker) ~= "gun"
    local defense = Arms.pieceDefense(piece, melee)
    local entry = armorEntry(record, piece)
    local maxCondition = conditionMax(piece)
    if entry and maxCondition > 0 then
        defense = defense * NPCZ.clamp(tonumber(entry.c) or maxCondition, 0, maxCondition, maxCondition) / maxCondition
    end
    if defense <= 0 then return lost end

    local through, stopped = Arms.absorb(lost, defense)
    if entry and maxCondition > 0 then
        entry.c = math.max(0, (tonumber(entry.c) or maxCondition) - 1)
        if NPCZ.Inventory then NPCZ.Inventory.changed(record, true) end
    end
    NPCZ.dbg(tostring(record.id) .. ": " .. area .. " (" .. piece .. ", defesa " .. math.floor(defense)
        .. ") " .. string.format("%.2f", lost) .. " -> " .. string.format("%.2f", through) .. (stopped and " parado" or ""))
    return through
end

-- Where the engine runs the hit on this machine (the server in some paths,
-- and single player always).
local function onHitZombie(zombie, wielder)
    local id = NPCZ.idOf(zombie)
    if id == nil or not isPlayer(wielder) then return end
    C.noteHit(R.get(id), wielder, "evento")
end

if Events.OnHitZombie then Events.OnHitZombie.Add(onHitZombie) end

-- --------------------------------------------------------------- shots

-- A shot costs a round from the inventory (NPCZ_19_Inventory, with the
-- sandbox option NPCsUseAmmo). The last one tells every driver, so they stop
-- aiming a gun that is empty.
function C.spendRound(record)
    local Inv = NPCZ.Inventory
    if Inv == nil then return true end
    if not Inv.spendRound(record) then
        Server.syncAll()
        return false
    end
    if Inv.outOfAmmo(record) then
        Server.say(record, "no_ammo", true)
        -- The gun is dry: a melee weapon, if they carry one, goes in the hand.
        Bodies.restamp(record)
        Server.syncAll()
    elseif Inv.usesAmmo() and not record.infiniteAmmo and Inv.rounds(record) == NPCZ.LOW_ROUNDS then
        Server.say(record, "low_ammo", true)
    end
    return true
end

-- --------------------------------------------------------------- vehicles
--
-- A shot at a player meets the vehicles on its way (sandbox
-- NPCShotsDamageVehicles, on by default):
--   * a vehicle standing between the NPC and the player is cover: it takes
--     VEHICLE_COVER of the shots, the player none of them;
--   * a player inside a vehicle is shot through the side facing the NPC
--     (facingShell): an armour plate there (a mod's "...Armor" part) stops
--     every hit while it has condition left, wearing ARMOR_WEAR of the
--     wound; a whole, shut window stops it too, and the glass takes it;
--     through a broken or open window a hit reaches them OPEN_WINDOW_REACH
--     of the time, for IN_CAR_DAMAGE of the wound. A side with neither
--     (a pickup's bed, a bike) is the old rule: IN_CAR_REACH, and the glass
--     it went through takes some too. What does not reach them, and
--     MISS_HITS_CAR of the misses, lands on the vehicle;
--   * an NPC with record.tireShot (the event boss) goes for the tyres of a
--     car that is moving (C.tireShot): the nearest tyre with air, one every
--     TIRE_GAP_MS, never more than TIRE_MAX_FLAT flat. The tyre loses its
--     air only -- a pump puts it right.
-- With the sandbox option off, the vehicle is never touched: a player
-- inside is still hit only IN_CAR_REACH of the time, for IN_CAR_DAMAGE.
-- What a bullet finds on a vehicle: glass, doors and panels, now and then a
-- tyre (it goes flat), a light or the tank. Written on the server's vehicle
-- and sent out the way the game's own repairs are (transmitPart*); a flat
-- tyre also reaches the client that drives it (shot.tire, NPCZ_23_Drive),
-- where the car's physics run.
-- Only shots at people: a guard shooting walkers next to the players'
-- parked cars at a post would otherwise wreck them all, slowly.
local VEHICLE_COVER = 0.6
local IN_CAR_REACH = 0.45
local OPEN_WINDOW_REACH = 0.8
local IN_CAR_DAMAGE = 0.7
local MISS_HITS_CAR = 0.5
local GLASS_MUL = 2          -- glass breaks faster than a door dents
local ARMOR_WEAR = 0.25      -- a plate loses this share of the wound

local TIRE_GAP_MS = 8000
local TIRE_MIN_SPEED = 1.5   -- tiles a second (~5 km/h): below it, the driver is shot
local TIRE_MAX_FLAT = 2
local TIRE_CALL_MS = 20000   -- "go for the tyres!", at most this often

local lastTireAt = {}        -- record id -> ms of the last tyre gone flat
local tireCalledAt = {}      -- record id -> ms of the last "tyres!" line
local carSeen = {}           -- username -> { x, y, ms }: where their car was

function C.vehicleShotsOn()
    return NPCZ.sandboxBool("NPCShotsDamageVehicles", true)
end

local function chance(p)
    return NPCZ.rand(1000) < p * 1000
end

-- Where on the map the centre of one of the vehicle's areas lies (the spot
-- a player stands at to use a door, a tyre, the engine).
local function areaCentre(vehicle, area)
    local centre = area and NPCZ.invoke(vehicle, "getAreaCenter", area) or nil
    if centre == nil then return nil end
    return NPCZ.invoke(centre, "getX"), NPCZ.invoke(centre, "getY")
end

local function isTire(part)
    return string.find(tostring(NPCZ.invoke(part, "getId") or ""), "^Tire") ~= nil
end

local function glassHolds(part)
    local window = NPCZ.invoke(part, "getWindow")
    return window ~= nil and NPCZ.invoke(window, "isDestroyed") ~= true
        and NPCZ.invoke(window, "isOpen") ~= true
end

-- The side of `vehicle` facing a shooter at (sx, sy): of the areas holding
-- a window or an armour plate, the one whose centre is nearest. Returns the
-- window there and the plate still holding there (either may be nil).
local function facingShell(vehicle, sx, sy)
    local count = NPCZ.invoke(vehicle, "getPartCount") or 0
    local windows, plates = {}, {}
    for index = 0, count - 1 do
        local part = NPCZ.invoke(vehicle, "getPartByIndex", index)
        local area = part and NPCZ.invoke(part, "getArea")
        if area and NPCZ.invoke(part, "getInventoryItem") ~= nil then
            area = tostring(area)
            if NPCZ.invoke(part, "getWindow") ~= nil then
                -- Two windows on one area: the whole one counts.
                if windows[area] == nil or (glassHolds(part) and not glassHolds(windows[area])) then
                    windows[area] = part
                end
            elseif string.find(tostring(NPCZ.invoke(part, "getId") or ""), "Armor")
                and (tonumber(NPCZ.invoke(part, "getCondition")) or 0) > 0 then
                plates[area] = part
            end
        end
    end
    local best, bestD = nil, nil
    local function consider(area)
        local x, y = areaCentre(vehicle, area)
        if x == nil or y == nil then return end
        local d = NPCZ.distance2(sx, sy, x, y)
        if bestD == nil or d < bestD then best, bestD = area, d end
    end
    for area in pairs(windows) do consider(area) end
    for area in pairs(plates) do
        if windows[area] == nil then consider(area) end
    end
    if best == nil then return nil, nil end
    return windows[best], plates[best]
end

-- The first vehicle on the line from (x1, y1) to (x2, y2) on floor z, other
-- than `skip` -- a tile clear of each end, so the shooter's own elbow and
-- the target's own square do not count.
function C.vehicleInLine(x1, y1, x2, y2, z, skip)
    local dx, dy = x2 - x1, y2 - y1
    local length = math.sqrt(dx * dx + dy * dy)
    if length < 2.5 then return nil end
    local steps = math.floor(length / 0.5)
    for step = 2, steps - 2 do
        local t = step / steps
        local square = NPCZ.squareAt(x1 + dx * t, y1 + dy * t, z)
        local vehicle = square and NPCZ.invoke(square, "getVehicleContainer") or nil
        if vehicle and vehicle ~= skip then return vehicle end
    end
    return nil
end

-- A part a bullet can find, weighted; `glassFirst`: shot from inside, or
-- through the glass at someone inside.
local function pickPart(vehicle, glassFirst)
    local count = NPCZ.invoke(vehicle, "getPartCount") or 0
    local parts, weights, total = {}, {}, 0
    for index = 0, count - 1 do
        local part = NPCZ.invoke(vehicle, "getPartByIndex", index)
        if part and NPCZ.invoke(part, "getInventoryItem") ~= nil then
            local id = tostring(NPCZ.invoke(part, "getId") or "")
            local window = NPCZ.invoke(part, "getWindow")
            local weight = 0
            if window then
                if NPCZ.invoke(window, "isDestroyed") ~= true then weight = glassFirst and 8 or 3 end
            elseif string.find(id, "^Tire") then
                weight = 2
            elseif string.find(id, "Door") then
                weight = glassFirst and 2 or 5
            elseif string.find(id, "light") or id == "GasTank" then
                weight = 1
            end
            if weight > 0 then
                parts[#parts + 1], weights[#weights + 1] = part, weight
                total = total + weight
            end
        end
    end
    if total <= 0 then return nil end
    local roll = NPCZ.rand(total)
    for index = 1, #parts do
        roll = roll - weights[index]
        if roll < 0 then return parts[index] end
    end
    return parts[#parts]
end

-- A tyre loses all its air, the way the game's own pump sets it
-- (VehicleCommands.setTirePressure).
local function flatten(vehicle, part)
    NPCZ.call(part, "setContainerContentAmount", 0, true, true)
    local wheel = tonumber(NPCZ.invoke(part, "getWheelIndex"))
    if wheel and wheel >= 0 then NPCZ.call(vehicle, "setTireInflation", wheel, 0) end
    NPCZ.call(vehicle, "transmitPartModData", part)
end

-- A bullet hits `part` of `vehicle` for `dmg` (a wound's damage); `wear`
-- scales what a part's condition loses (an armour plate: ARMOR_WEAR).
-- Returns the sound the clients play there, and the tyre's id when it was a
-- tyre (it went flat).
function C.shootPart(vehicle, part, dmg, wear)
    if vehicle == nil or part == nil then return nil end
    local sound, tire = "HitVehiclePartWithWeapon", nil
    local window = NPCZ.invoke(part, "getWindow")
    if window then
        NPCZ.call(window, "damage", math.floor(dmg * GLASS_MUL))
        NPCZ.call(vehicle, "transmitPartWindow", part)
        sound = "HitVehicleWindowWithWeapon"
    else
        local condition = tonumber(NPCZ.invoke(part, "getCondition")) or 0
        NPCZ.call(part, "setCondition", math.max(0, math.floor(condition - math.max(1, dmg * (wear or 1)))))
        NPCZ.call(part, "doInventoryItemStats", NPCZ.invoke(part, "getInventoryItem"),
            NPCZ.invoke(part, "getMechanicSkillInstaller") or 0)
        -- A bullet in a tyre: the air is gone.
        if isTire(part) then
            flatten(vehicle, part)
            tire = tostring(NPCZ.invoke(part, "getId"))
        end
        NPCZ.call(vehicle, "transmitPartCondition", part)
    end
    NPCZ.call(vehicle, "updatePartStats")
    NPCZ.call(vehicle, "doDamageOverlay")
    return sound, tire
end

-- A bullet hits `vehicle` somewhere (pickPart). Returns as C.shootPart, or
-- nil when nothing on it could be hit.
function C.shootVehicle(vehicle, dmg, glassFirst)
    if vehicle == nil then return nil end
    return C.shootPart(vehicle, pickPart(vehicle, glassFirst), dmg)
end

-- How fast the car `user` sits in goes, in tiles a second: the engine's
-- own speed, or how far it went since the last look (a car another client
-- drives may not carry its speed on the server).
local function carSpeed(user, vehicle, now)
    local speed = math.abs(tonumber(NPCZ.invoke(vehicle, "getCurrentSpeedKmHour")) or 0) / 3.6
    local x, y = NPCZ.invoke(vehicle, "getX"), NPCZ.invoke(vehicle, "getY")
    if x == nil or y == nil then return speed end
    local seen = carSeen[user]
    if seen and now - seen.ms < 200 then return math.max(speed, seen.speed or 0) end
    local moved = 0
    if seen and now - seen.ms < 4000 then
        moved = math.sqrt(NPCZ.distance2(x, y, seen.x, seen.y)) / ((now - seen.ms) / 1000)
    end
    carSeen[user] = { x = x, y = y, ms = now, speed = moved }
    return math.max(speed, moved)
end

-- A tireShot NPC and a player in a moving car: the tyre nearest the NPC
-- that still has air, when it is time for one. Returns the part and the
-- car's speed, or nil (shoot the people, as anyone would).
function C.tireShot(record, vehicle, user, sx, sy, now)
    if not record.tireShot or vehicle == nil then return nil end
    if now - (lastTireAt[record.id] or 0) < TIRE_GAP_MS then return nil end
    local speed = carSpeed(user, vehicle, now)
    if speed < TIRE_MIN_SPEED then return nil end
    local count = NPCZ.invoke(vehicle, "getPartCount") or 0
    local best, bestD, flat = nil, nil, 0
    for index = 0, count - 1 do
        local part = NPCZ.invoke(vehicle, "getPartByIndex", index)
        if part and isTire(part) and NPCZ.invoke(part, "getInventoryItem") ~= nil then
            if (tonumber(NPCZ.invoke(part, "getContainerContentAmount")) or 0) <= 0 then
                flat = flat + 1
            else
                local x, y = areaCentre(vehicle, NPCZ.invoke(part, "getArea"))
                local d = x and NPCZ.distance2(sx, sy, x, y) or 1e9
                if bestD == nil or d < bestD then best, bestD = part, d end
            end
        end
    end
    if best == nil or flat >= TIRE_MAX_FLAT then return nil end
    return best, speed
end

-- The victim hears when what they wear stopped the hit.
function C.tellArmor(target, wound)
    if not wound.stopped then return end
    local text = wound.melee and "Sua protecao segurou o golpe." or "Sua protecao segurou a bala!"
    Server.toast(target, text, 200, 220, 255)
end

local function handleFire(player, args)
    local record = R.get(args.id)
    if record == nil then return end
    local zed = Bodies.of(record.id)
    if zed == nil then return end

    local target = playerByName(args.user)
    if target == nil or NPCZ.invoke(target, "isAlive") == false then return end
    local user = NPCZ.usernameOf(target)
    if not C.isHostileTo(record, user) then return end

    local profile = Arms.profile(record.weapon)
    local distance, floors = Server.distanceTo(target, record)
    if floors > 0 or distance > Arms.reachOf(record) + 2 then return end

    -- The asker drives the body, so they are near it.
    local askerDistance = Server.distanceTo(player, record)
    if askerDistance > 60 then return end

    local now = NPCZ.msNow()
    if now - (lastShotAt[record.id] or 0) < profile.gapMs * 0.8 then return end
    lastShotAt[record.id] = now
    if not C.spendRound(record) then return end

    local hitChance = NPCZ.clamp(0.92 - distance * 0.035, 0.35, 0.92)
    local hit = chance(hitChance)
    local dmg = profile.dmin + NPCZ.rand(profile.dmax - profile.dmin + 1)

    -- Vehicles on the way (see above): cover between them, or the one the
    -- player sits in.
    local bx, by, bz = Server.npcPos(record)
    local shot = { id = record.id, weapon = record.weapon, user = user }
    local inCar = NPCZ.invoke(target, "getVehicle")
    if C.vehicleShotsOn() then
        local tx, ty = NPCZ.invoke(target, "getX"), NPCZ.invoke(target, "getY")
        local cover = tx and C.vehicleInLine(bx, by, tx, ty, bz, inCar) or nil
        if cover and not chance(VEHICLE_COVER) then cover = nil end
        local struck, part, wear, glass = nil, nil, nil, false
        local tire, speed = nil, 0
        if cover == nil and inCar then
            tire, speed = C.tireShot(record, inCar, user, bx, by, now)
        end
        if cover then
            struck, hit = cover, false
        elseif tire then
            -- Aimed at the tyre, not at them: harder the further off and
            -- the faster the car goes.
            hit = false
            if now - (tireCalledAt[record.id] or 0) > TIRE_CALL_MS then
                tireCalledAt[record.id] = now
                Server.say(record, "tire_shot", true)
            end
            if chance(NPCZ.clamp(0.8 - distance * 0.012 - speed * 0.03, 0.25, 0.8, 0.5)) then
                flatten(inCar, tire)
                lastTireAt[record.id] = now
                struck = inCar
                shot.vsnd, shot.tire = "HitVehiclePartWithWeapon", tostring(NPCZ.invoke(tire, "getId"))
            end
        elseif inCar then
            local window, plate = facingShell(inCar, bx, by)
            if hit and plate then
                -- An armoured side: nothing gets through while it holds.
                struck, part, wear, hit = inCar, plate, ARMOR_WEAR, false
            elseif hit and window and glassHolds(window) then
                -- A whole, shut window: the glass takes it, until it breaks.
                struck, part, hit = inCar, window, false
            elseif hit then
                if not chance(window and OPEN_WINDOW_REACH or IN_CAR_REACH) then
                    struck, hit = inCar, false
                else
                    dmg = math.max(1, math.floor(dmg * IN_CAR_DAMAGE))
                    -- No side we could tell: the glass it went through
                    -- takes some too, as before.
                    if window == nil then struck, glass = inCar, true end
                end
            elseif chance(MISS_HITS_CAR) then
                struck = inCar
            end
        end
        if struck and shot.vsnd == nil then
            local sound, flat
            if part then
                sound, flat = C.shootPart(struck, part, dmg, wear)
            else
                sound, flat = C.shootVehicle(struck, dmg, glass or inCar == struck)
            end
            shot.vsnd, shot.tire = sound, flat
        end
        if struck and shot.vsnd then
            shot.vx, shot.vy, shot.vz = NPCZ.invoke(struck, "getX"), NPCZ.invoke(struck, "getY"), bz
            if shot.tire then shot.vid = NPCZ.invoke(struck, "getId") end
        end
    elseif inCar then
        -- The option is off: the car is never touched, but it still covers.
        if hit and not chance(IN_CAR_REACH) then
            hit = false
        elseif hit then
            dmg = math.max(1, math.floor(dmg * IN_CAR_DAMAGE))
        end
    end
    shot.hit = hit
    Server.toNear(bx, by, 60, "shoot", shot)

    if not hit then return end
    local wound = {
        id = record.id,
        dmg = dmg,
        part = Arms.rollPart(),
    }
    -- The server's copy of the player is the one that counts: a change made
    -- only on the victim's client is wiped by the next player update.
    -- What they wear takes its share (vest, helmet: NPCZ_06_Arms.shield),
    -- settled here once and carried in the wound.
    Arms.shield(target, wound)
    C.tellArmor(target, wound)
    Arms.hurtPlayer(target, wound)
    if isDedicatedOrHost() then
        -- And the victim's own client, so the wound shows at once.
        Server.toPlayer(target, "hurt", wound)
    else
        Arms.hurtFx(target)
    end
end

-- --------------------------------------------------------------- reports

local function handleHitBy(player, args)
    local record = R.get(args.id)
    if record == nil or Bodies.of(record.id) == nil then return end
    -- A bullet can come from far off; nothing past this is believable.
    if Server.distanceTo(player, record) > 25 then return end
    C.noteHit(record, player, "cliente")
end

local function handleAimedAt(player, args)
    local record = R.get(args.id)
    if record == nil or Bodies.of(record.id) == nil or untouchable(record) then return end
    if Server.distanceTo(player, record) > 20 then return end
    local user = NPCZ.usernameOf(player)
    if user == nil or C.isHostileTo(record, user) then return end

    local now = NPCZ.msNow()
    local key = record.id .. "|" .. user
    local times = aimTimes[key] or {}
    if #times > 0 and now - times[#times] < NPCZ.AIM_REPORT_MS - 500 then return end
    local kept = {}
    for i = 1, #times do
        if now - times[i] <= NPCZ.AIM_WINDOW_MS then kept[#kept + 1] = times[i] end
    end
    kept[#kept + 1] = now
    aimTimes[key] = kept

    -- The words follow what is in the player's hand, as the server sees it;
    -- the client's own reading only when the server sees nothing there yet.
    local threat = Arms.threatOf(player)
    if threat == "none" and (args.threat == "gun" or args.threat == "melee") then threat = args.threat end
    local key = ({ gun = "warn_aim", melee = "warn_melee" })[threat] or "warn_stare"
    Server.say(record, #kept >= 3 and (key .. "_last") or key, true)
    R.emit("aimedAt", record, { user = user, count = #kept, threat = threat })
end

-- Bandages a player can use, and how much of the NPC's health each gives
-- back (NPCZ_07_Items).
local BANDAGES = NPCZ.Items.BANDAGES

local function takeBandage(player)
    local inventory = NPCZ.invoke(player, "getInventory")
    if inventory == nil then return nil end
    for i = 1, #BANDAGES do
        local item = NPCZ.invoke(inventory, "getFirstTypeRecurse", BANDAGES[i][1])
        if item then
            local container = NPCZ.invoke(item, "getContainer") or inventory
            -- The way the game's own server code takes an item from a player.
            if sendRemoveItemFromContainer and isDedicatedOrHost() then
                pcall(sendRemoveItemFromContainer, container, item)
            end
            NPCZ.call(container, "Remove", item)
            return BANDAGES[i][2]
        end
    end
    return nil
end

local function handlePatch(player, args)
    local record = R.get(args.id)
    local zed = record and Bodies.of(record.id)
    if zed == nil then return end
    local user = NPCZ.usernameOf(player) or "?"

    if C.isHostileTo(record, user) then
        Server.say(record, "no_patch", true)
        return
    end
    if Server.distanceTo(player, record) > 2.5 then
        return Server.toast(player, "Chegue mais perto de " .. tostring(record.name) .. ".", 255, 180, 120)
    end
    local now = NPCZ.msNow()
    if (patchGuard[user] or 0) > now then return end
    patchGuard[user] = now + 3000

    local maxHp = tonumber(record.hpMax) or 3
    local hp = tonumber(record.hp) or maxHp
    if hp >= maxHp * 0.85 then
        return Server.toast(player, tostring(record.name) .. " nao precisa de curativo.", 220, 220, 220)
    end

    local gain = takeBandage(player)
    if gain == nil then
        return Server.toast(player, "Voce precisa de uma bandagem.", 255, 180, 120)
    end

    record.hp = math.min(maxHp, hp + gain * maxHp)
    Server.say(record, "patched", true)
    R.emit("patched", record, { user = user })
    Server.toast(player, "Voce tratou os ferimentos de " .. tostring(record.name) .. ".", 150, 255, 150)
    Server.syncAll()
end

local function onClientCommand(module, command, player, args)
    if module ~= NPCZ.MODULE or not NPCZ.enabled() then return end
    args = type(args) == "table" and args or {}
    if command == "fire" then return handleFire(player, args) end
    if command == "hitBy" then return handleHitBy(player, args) end
    if command == "aimedAt" then return handleAimedAt(player, args) end
    if command == "patch" then return handlePatch(player, args) end
    if command == "fireZombie" then return C.handleFireZombie(player, args) end
    if command == "bite" then return C.handleBite(player, args) end
    if command == "swing" then return C.handleSwing(player, args) end
end

Events.OnClientCommand.Add(onClientCommand)


-- --------------------------------------------------------------- walkers

local function fakeAttacker()
    local cell = getCell and getCell()
    return cell and NPCZ.invoke(cell, "getFakeZombieForHit") or nil
end

-- A walker on this machine, from what the client saw: its network id when it
-- has one (checked against the position, ids are reused), else the nearest
-- walker to the position. Never one of ours.
-- Looked up on the squares around the position (NPCZ.eachZombieNear), never
-- over the whole zombie list: this runs for every shot, swing and bite.
function C.findWalker(args)
    local zid = tonumber(args.zid)
    local x, y = tonumber(args.x), tonumber(args.y)
    if x == nil or y == nil then return nil end
    local best, bestD2, byId = nil, 1.5 * 1.5, nil
    NPCZ.eachZombieNear(x, y, args.z, 2, function(zed)
        if NPCZ.invoke(zed, "isDead") == true or NPCZ.idOf(zed) ~= nil then return false end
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

-- Write a zombie's new health here and on every client near. At 0 it dies,
-- with `killer` (or the cell's stand-in zombie) as the one who did it.
-- `quietMs`: tell the clients at most this often (a death always goes out
-- at once); `silent`: never, the caller carries the health in its own
-- message. Returns what a message needs to carry it: { zid, x, y, z, h }.
local toldAt = {}   -- zombie -> ms of the last zhealth sent for it

function C.setZombieHealth(zed, health, killer, quietMs, silent)
    if zed == nil then return nil end
    -- The one who did it is recorded on every hit, not only the last: the
    -- health watch (NPCZ_13_Bodies) blames getAttackedBy for any drop, and a
    -- bite left unmarked was put down to whichever player hit them last.
    if killer then NPCZ.call(zed, "setAttackedBy", killer) end
    local current = NPCZ.invoke(zed, "getHealth") or health
    if health < current then NPCZ.call(zed, "setHealth", math.max(0, health)) end
    if health <= 0 then
        NPCZ.call(zed, "setAttackedBy", killer or fakeAttacker())
        NPCZ.call(zed, "setHealth", 0)
    end
    local x, y, z = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY"), NPCZ.invoke(zed, "getZ") or 0
    if x == nil then return nil end
    local news = { zid = NPCZ.onlineIdOf(zed), x = x, y = y, z = z, h = math.max(0, health) }
    if silent then return news end
    local now = NPCZ.msNow()
    if health > 0 and quietMs and now - (toldAt[zed] or 0) < quietMs then return news end
    toldAt[zed] = now
    Server.toNear(x, y, 60, "zhealth", news)
    return news
end

-- The driver saw a walker this NPC shoots (its defended area, or anywhere
-- outside a spared one with AttackZombies) and asks to fire.
function C.handleFireZombie(player, args)
    local record = R.get(args.id)
    if record == nil or not NPCZ.shootsWalkers(record) then return end
    if Bodies.of(record.id) == nil then return end
    if Server.distanceTo(player, record) > 60 then return end

    local walker = C.findWalker(args)
    if walker == nil then return end
    local wx, wy = NPCZ.invoke(walker, "getX"), NPCZ.invoke(walker, "getY")
    local wz = NPCZ.invoke(walker, "getZ") or 0
    if not NPCZ.shootsWalkerAt(record, wx, wy, wz, record.home) then return end

    local profile = Arms.profile(record.weapon)
    local bx, by, bz = Server.npcPos(record)
    local distance = math.sqrt(NPCZ.distance2(bx, by, wx, wy))
    if math.abs(bz - wz) > 0.5 or distance > Arms.reachOf(record) + 2 then return end

    local now = NPCZ.msNow()
    if now - (lastShotAt[record.id] or 0) < profile.gapMs * 0.8 then return end
    lastShotAt[record.id] = now
    if not C.spendRound(record) then return end

    local hit = chance(NPCZ.clamp(0.95 - distance * 0.03, 0.4, 0.95))
    local shot = { id = record.id, weapon = record.weapon, tx = wx, ty = wy, hit = hit }
    if hit then
        local health = (NPCZ.invoke(walker, "getHealth") or 1.8) - (profile.zdmg or 1)
        -- The walker's new health rides on the shot: one message, not two.
        local news = C.setZombieHealth(walker, health, nil, nil, true)
        if news then shot.zid, shot.zx, shot.zy, shot.zz, shot.h = news.zid, news.x, news.y, news.z, news.h end
        -- findWalker only returns the living, so this shot is the kill.
        if health <= 0 then C.countKill(record) end
    end
    Server.toNear(bx, by, 60, "shoot", shot)
end

function C.countKill(record)
    record.kills = (tonumber(record.kills) or 0) + 1
    R.emit("killedZombie", record, { kills = record.kills })
    Server.syncAll()
end

-- ------------------------------------------------------------------ melee

-- Out of rounds, with a melee weapon in the bag (NPCZ_19_Inventory): the
-- driving client swings it at someone they hold a grudge against, or at a
-- walker they fight (their area, AttackZombies, or one coming for them as
-- a hunted NPC), once it is within reach. The server checks reach and
-- pace, rolls the hit and settles it, and everyone near sees the swing.
local lastSwingAt = {}   -- record id -> ms

function C.handleSwing(player, args)
    local record = R.get(args.id)
    if record == nil or Bodies.of(record.id) == nil then return end
    local Inv = NPCZ.Inventory
    if Inv == nil then return end
    local _, melee = Inv.held(record)
    if melee == nil then return end
    if Server.distanceTo(player, record) > 60 then return end
    local now = NPCZ.msNow()
    if now - (lastSwingAt[record.id] or 0) < melee.gapMs * 0.8 then return end

    local bx, by, bz = Server.npcPos(record)
    local reach = melee.reach + 0.8
    local swing = { id = record.id, t = melee.t, clip = melee.clip }
    local hit

    if args.user then
        local target = playerByName(args.user)
        if target == nil or NPCZ.invoke(target, "isAlive") == false then return end
        if not C.isHostileTo(record, NPCZ.usernameOf(target)) then return end
        local distance, floors = Server.distanceTo(target, record)
        if floors > 0 or distance > reach then return end
        lastSwingAt[record.id] = now
        hit = NPCZ.rand(1000) < 750
        swing.user = args.user
        if hit then
            local wound = {
                id = record.id, melee = true, blade = melee.blade,
                dmg = melee.dmin + NPCZ.rand(melee.dmax - melee.dmin + 1),
                part = Arms.rollPart(),
            }
            Arms.shield(target, wound)
            C.tellArmor(target, wound)
            Arms.hurtPlayer(target, wound)
            if isDedicatedOrHost() then
                Server.toPlayer(target, "hurt", wound)
            else
                Arms.hurtFx(target)
            end
        end
    else
        if not NPCZ.shootsWalkers(record) and not record.hunted then return end
        local walker = C.findWalker(args)
        if walker == nil then return end
        local wx, wy = NPCZ.invoke(walker, "getX"), NPCZ.invoke(walker, "getY")
        local wz = NPCZ.invoke(walker, "getZ") or 0
        if wx == nil or math.abs(bz - wz) > 0.5 or NPCZ.distance2(bx, by, wx, wy) > reach * reach then return end
        lastSwingAt[record.id] = now
        hit = NPCZ.rand(1000) < 850
        swing.tx, swing.ty = wx, wy
        if hit then
            local health = (NPCZ.invoke(walker, "getHealth") or 1.8) - melee.zdmg
            local news = C.setZombieHealth(walker, health, nil, nil, true)
            if news then swing.zid, swing.zx, swing.zy, swing.zz, swing.h = news.zid, news.x, news.y, news.z, news.h end
            if health <= 0 then C.countKill(record) end
        end
    end
    swing.hit = hit
    Server.toNear(bx, by, 40, "swing", swing)
end

-- A walker the asking client drives reached a hunted NPC and bites.
local biteAt = {}        -- walker key -> ms
local npcBittenAt = {}   -- record id -> ms of the last bite taken

function C.handleBite(player, args)
    local record = R.get(args.id)
    if record == nil or record.hunted ~= true then return end
    local zed = Bodies.of(record.id)
    if zed == nil then return end

    local walker = C.findWalker(args)
    if walker == nil then return end
    local wx, wy = NPCZ.invoke(walker, "getX"), NPCZ.invoke(walker, "getY")
    local bx, by = Server.npcPos(record)
    local reach = NPCZ.BITE_RANGE + 0.8
    if wx == nil or NPCZ.distance2(wx, wy, bx, by) > reach * reach then return end

    local key = tostring(args.zid or "") .. "|" .. math.floor(wx) .. "," .. math.floor(wy)
    local now = NPCZ.msNow()
    if now - (biteAt[key] or 0) < NPCZ.BITE_EVERY_MS * 0.8 then return end
    -- However many walkers are on them, an NPC takes one bite per
    -- NPC_BITE_GAP_MS: a horde is not a flood of work and messages.
    if now - (npcBittenAt[record.id] or 0) < NPCZ.NPC_BITE_GAP_MS then return end
    biteAt[key] = now
    npcBittenAt[record.id] = now

    -- Off the NPC's own health; the clients hear of it through the sync, and
    -- of the death at once.
    if untouchable(record) then return end
    C.hurtNPC(record, NPCZ.BITE_DAMAGE, walker)
    Server.say(record, "hurt")
end

-- ------------------------------------------------------------- self-care

-- Below SELF_PATCH_BELOW of their health, an NPC with a bandage in their
-- inventory (every one starts with one, NPCZ_19_Inventory) uses it on
-- themselves: the same health back a player's patch-up gives. One every
-- SELF_PATCH_GAP_MS, and only with the body in the world, where it is seen.
local SELF_PATCH_BELOW = 0.5
local SELF_PATCH_GAP_MS = 15000
local selfPatchAt = {}   -- record id -> ms of the last bandage they used

function C.selfPatch(record, now)
    if record.state == NPCZ.STATE.DEAD or record.state == NPCZ.STATE.GONE then return false end
    local maxHp = tonumber(record.hpMax) or 3
    local hp = tonumber(record.hp) or maxHp
    if hp <= 0 or hp >= maxHp * SELF_PATCH_BELOW then return false end
    if now - (selfPatchAt[record.id] or 0) < SELF_PATCH_GAP_MS then return false end
    if Bodies.of(record.id) == nil or NPCZ.Inventory == nil then return false end
    selfPatchAt[record.id] = now
    local gain = NPCZ.Inventory.useBandage(record)
    if gain == nil then return false end
    record.hp = math.min(maxHp, hp + gain * maxHp)
    Server.say(record, "self_patch", true)
    NPCZ.dbg(tostring(record.id) .. ": usou bandagem, vida " .. string.format("%.2f", hp)
        .. " -> " .. string.format("%.2f", record.hp))
    return true
end

-- ------------------------------------------------------------------ tick

-- Grudges run out. Returns true when one did, so the clients hear it.
function C.tick(now)
    local changed = false
    for key, at in pairs(biteAt) do
        if now - at > 60000 then biteAt[key] = nil end
    end
    for id, at in pairs(npcBittenAt) do
        if now - at > 60000 then npcBittenAt[id] = nil end
    end
    for zed, at in pairs(toldAt) do
        if now - at > 60000 then toldAt[zed] = nil end
    end
    -- Per NPC-and-player bookkeeping that outlived its window.
    for key, at in pairs(hitSeen) do
        if now - at > 60000 then hitSeen[key] = nil end
    end
    for key, times in pairs(aimTimes) do
        if #times == 0 or now - times[#times] > NPCZ.AIM_WINDOW_MS then aimTimes[key] = nil end
    end
    for user, untilMs in pairs(patchGuard) do
        if untilMs < now then patchGuard[user] = nil end
    end
    for id, at in pairs(selfPatchAt) do
        if now - at > 60000 then selfPatchAt[id] = nil end
    end
    for _, record in pairs(R.all()) do
        if record.grudges then
            for user, untilMs in pairs(record.grudges) do
                if (tonumber(untilMs) or 0) <= now then
                    record.grudges[user] = nil
                    changed = true
                end
            end
        end
        if C.selfPatch(record, now) then changed = true end
    end
    return changed
end
