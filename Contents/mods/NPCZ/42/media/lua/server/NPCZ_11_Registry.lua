-- NPCZ: creating, finding and retiring people.
--
-- This is the only file that writes a record's identity. Everything else
-- (bodies, needs, the API, consumer mods) goes through it, so there is one
-- place where a listener can be told that something happened to an NPC.
--
-- Listeners are how other mods stay informed without polling:
--   NPCZ.Registry.listen(function(event, record, detail) ... end)
-- with event one of: "hired", "state", "died", "left", "dismissed".

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.Registry = NPCZ.Registry or {}

local R = NPCZ.Registry
local Store = NPCZ.Store

local listeners = {}

function R.listen(callback)
    if type(callback) ~= "function" then return false end
    listeners[#listeners + 1] = callback
    return true
end

-- A listener that throws must not take the tick down with it.
function R.emit(event, record, detail)
    for index = 1, #listeners do
        local ok, err = pcall(listeners[index], event, record, detail)
        if not ok then NPCZ.err("listener:" .. tostring(event), err) end
    end
end

function R.all()
    return Store.records()
end

function R.get(id)
    if id == nil then return nil end
    return Store.records()[tostring(id)]
end

-- owner -> { id = true }. Owner mods ask "who is mine" every minute per
-- outpost; walking every record for it grows with every NPC on the server.
-- Built on first use; kept up by hire, dismiss and the sweep.
local byOwner = nil

local function ownerIndex()
    if byOwner ~= nil then return byOwner end
    byOwner = {}
    for id, record in pairs(Store.records()) do
        if record.owner and record.owner ~= "" then
            byOwner[record.owner] = byOwner[record.owner] or {}
            byOwner[record.owner][id] = true
        end
    end
    return byOwner
end

local function indexAdd(record)
    if record.owner == nil or record.owner == "" then return end
    local index = ownerIndex()
    index[record.owner] = index[record.owner] or {}
    index[record.owner][record.id] = true
end

local function indexRemove(record)
    if byOwner == nil or record.owner == nil then return end
    local set = byOwner[record.owner]
    if set then set[record.id] = nil end
end

function R.forOwner(owner)
    local out = {}
    if owner == nil then return out end
    local set = ownerIndex()[tostring(owner)]
    if set == nil then return out end
    local records = Store.records()
    for id in pairs(set) do
        local record = records[id]
        if record then out[id] = record else set[id] = nil end
    end
    return out
end

-- The first live NPC of an owner. Most callers (an outpost with one
-- shopkeeper) want exactly this.
function R.firstForOwner(owner)
    for _, record in pairs(R.forOwner(owner)) do
        if record.state ~= NPCZ.STATE.DEAD and record.state ~= NPCZ.STATE.GONE then
            return record
        end
    end
    return nil
end

function R.countLiving()
    local n = 0
    for _, record in pairs(Store.records()) do
        if record.state ~= NPCZ.STATE.DEAD and record.state ~= NPCZ.STATE.GONE then n = n + 1 end
    end
    return n
end

-- spec: { x, y, z, dir, role, owner, label, meta, name, female, outfit, hair, skin }
-- Position is required; everything else is rolled.
function R.hire(spec)
    if type(spec) ~= "table" then return nil, "spec_invalida" end
    local x = tonumber(spec.x)
    local y = tonumber(spec.y)
    if x == nil or y == nil then return nil, "posicao_invalida" end

    local cap = math.floor(NPCZ.sandboxNumber("MaxNPCs", 1, 512, 64))
    if R.countLiving() >= cap then return nil, "limite_de_npcs" end

    local look = NPCZ.Appearance.roll(spec)
    -- A rolled name nobody living already has (a name the caller chose is
    -- kept as it is).
    if NPCZ.Appearance.cleanName(spec.name) == "" then
        local taken = {}
        for _, other in pairs(Store.records()) do
            if other.state ~= NPCZ.STATE.DEAD and other.state ~= NPCZ.STATE.GONE and other.name then
                taken[other.name] = true
            end
        end
        for _ = 1, 10 do
            if not taken[look.name] then break end
            look.name = NPCZ.Appearance.randomName(look.female)
        end
    end
    local role = NPCZ.trim(spec.role, 40)
    if role == "" then role = "guard" end

    local now = NPCZ.msNow()
    local record = {
        id = Store.nextId(),
        name = look.name,
        female = look.female,
        skin = look.skin,
        hair = look.hair,
        outfit = look.outfit,
        role = role,
        label = NPCZ.trim(spec.label, 60),
        owner = NPCZ.trim(spec.owner, 96),
        meta = type(spec.meta) == "table" and NPCZ.deepCopy(spec.meta) or {},

        x = math.floor(x),
        y = math.floor(y),
        z = math.floor(NPCZ.clamp(spec.z, 0, 32, 0)),
        dir = NPCZ.trim(spec.dir, 2) ~= "" and NPCZ.trim(spec.dir, 2) or "S",

        hp = 0,
        hpMax = NPCZ.clamp(spec.hp, 0.5, 50, NPCZ.sandboxNumber("NPCHealth", 1, 50, 3)),
        state = NPCZ.STATE.ACTIVE,

        weapon = (spec.weapon and NPCZ.trim(spec.weapon, 64) ~= "") and NPCZ.trim(spec.weapon, 64)
            or NPCZ.Arms.forRole(spec.role),
        -- Fights only with the melee weapon in their bag: never a shot, no
        -- starter rounds, no gun on the corpse (NPCZ_19_Inventory).
        meleeOnly = spec.meleeOnly == true or nil,
        -- Never runs out of rounds, whatever NPCsUseAmmo says (a boss).
        infiniteAmmo = spec.infiniteAmmo == true or nil,
        -- How far they shoot, past their weapon's own range (a boss with a
        -- scope): tiles, nil for the weapon's (NPCZ.Arms.reachOf).
        reach = tonumber(spec.reach) and math.floor(NPCZ.clamp(spec.reach, 1, 80, 20)) or nil,
        -- A player driving off is stopped first: they shoot the car's tyres
        -- before the people in it (a boss; NPCZ_17_Combat.tireShot).
        tireShot = spec.tireShot == true or nil,
        -- A player's hit hurts them from up to this far (tiles); nil: their
        -- own reach + OUT_OF_REACH_SLACK (NPCZ_17_Combat.bodyHit).
        hurtReach = tonumber(spec.hurtReach) and math.floor(NPCZ.clamp(spec.hurtReach, 1, 200, 30)) or nil,
        -- What they wear takes this share of a hit (0-0.9: a vest, a helmet;
        -- NPCZ_17_Combat.bodyHit). nil: none.
        damageCut = tonumber(spec.damageCut) and NPCZ.clamp(spec.damageCut, 0, 0.9, 0) or nil,
        -- What they wear, protecting them as a player's clothing does:
        -- { vest = fullType, helmet = fullType } (NPCZ_17_Combat.throughArmor).
        armor = NPCZ.armorOf(spec.armor),
        grudges = {},
        -- Standing orders a new hire comes with: shoot whoever attacks them
        -- (the default "defend") and the walkers in reach. An owner mod
        -- passes spec.order to hire with others.
        order = type(spec.order) == "table" and NPCZ.deepCopy(spec.order) or { zombies = true },
        wander = type(spec.wander) == "table" and NPCZ.deepCopy(spec.wander) or nil,
        -- Where they chase people, when it is not their wander area:
        -- { x, y, radius } (NPCZ.API.setChase).
        chase = NPCZ.chaseArea(spec.chase),
        gseq = 0,

        food = NPCZ.NEED_MAX,
        water = NPCZ.NEED_MAX,
        supplies = {
            food = math.floor(NPCZ.clamp(spec.food, 0, NPCZ.SUPPLY_CAP, 0)),
            water = math.floor(NPCZ.clamp(spec.water, 0, NPCZ.SUPPLY_CAP, 0)),
        },

        clockV = NPCZ.CLOCK_VERSION,
        lastNeedsHour = NPCZ.clockHours(),
        createdAt = now,
    }

    if record.label == "" then
        record.label = NPCZ.Appearance.role(role).label or ""
    end
    record.hp = record.hpMax
    record.home = { x = record.x, y = record.y, z = record.z }

    Store.records()[record.id] = record
    indexAdd(record)
    NPCZ.log("contratado " .. record.id .. " (" .. record.name .. ", " .. role .. ") em "
        .. record.x .. "," .. record.y .. "," .. record.z)
    R.emit("hired", record)
    return record
end

function R.setState(record, newState, reason)
    if record == nil or newState == nil then return false end
    if record.state == newState then return false end
    local previous = record.state
    record.state = newState
    NPCZ.dbg(record.id .. ": " .. tostring(previous) .. " -> " .. tostring(newState)
        .. " (" .. tostring(reason or "") .. ")")
    R.emit("state", record, { previous = previous, reason = reason })
    return true
end

-- A player who hit them this recently is the one who killed them.
local KILL_CREDIT_MS = 30000

function R.markDead(record, reason)
    if record == nil then return false end
    if record.state == NPCZ.STATE.DEAD then return false end
    record.state = NPCZ.STATE.DEAD
    record.diedAt = NPCZ.msNow()
    -- The killer: the last player to hit them (NPCZ_17_Combat.noteHit), if
    -- that was lately -- nil for a walker's bite, a fall, a fire.
    local killer = nil
    if record.lastHitBy and record.diedAt - (tonumber(record.lastHitAt) or 0) <= KILL_CREDIT_MS then
        killer = record.lastHitBy
    end
    NPCZ.log("morto " .. tostring(record.id) .. " (" .. tostring(reason or "desconhecido")
        .. (killer and (", por " .. tostring(killer)) or "") .. ")")
    R.emit("died", record, { reason = reason, killer = killer })
    return true
end

-- The NPC walked off the job. The record stays so whoever hired them can
-- report it, and is cleaned out by the retention sweep.
function R.markGone(record, reason)
    if record == nil then return false end
    if record.state == NPCZ.STATE.GONE then return false end
    record.state = NPCZ.STATE.GONE
    -- When the record ended, dead or gone: the retention sweep counts from
    -- here (without it, from the hire -- a long-serving NPC that walked off
    -- was dropped at the next sweep instead of RecordRetentionRealHours on).
    record.diedAt = NPCZ.msNow()
    NPCZ.log("abandonou o posto " .. tostring(record.id) .. " (" .. tostring(reason or "") .. ")")
    R.emit("left", record, { reason = reason })
    return true
end

function R.dismiss(id, reason)
    local record = R.get(id)
    if record == nil then return false, "nao_encontrado" end
    Store.records()[record.id] = nil
    indexRemove(record)
    NPCZ.log("dispensado " .. record.id .. " (" .. tostring(reason or "") .. ")")
    R.emit("dismissed", record, { reason = reason })
    return true
end

-- Records of people long dead or gone are dropped after a while so a busy
-- server does not accumulate tombstones forever.
function R.sweep()
    local keepMs = math.floor(NPCZ.sandboxNumber("RecordRetentionRealHours", 1, 720, 48)) * 3600000
    local now = NPCZ.msNow()
    local removed = 0
    for id, record in pairs(Store.records()) do
        local finished = record.state == NPCZ.STATE.DEAD or record.state == NPCZ.STATE.GONE
        local since = tonumber(record.diedAt) or tonumber(record.createdAt) or now
        if finished and (now - since) > keepMs then
            Store.records()[id] = nil
            indexRemove(record)
            removed = removed + 1
        end
    end
    return removed
end
