-- NPCZ: telling a person from a walker.
--
-- Every NPC in Build 42 -- ours and everybody else's -- is an IsoZombie
-- wearing a human face, because that is the only character the engine will
-- stream, path and animate for a mod. So any system that sweeps
-- cell:getZombieList() and treats what it finds as a walker (population
-- control, zone rules, kill rewards, corpse loot) WILL hit a person unless
-- it asks first.
--
-- NPCZ.isBody(zed)     one of ours
-- NPCZ.isPerson(zed)   ours or another NPC mod's -- what a sweep should skip
-- NPCZ.idOf(zed)       our record id carried by this body, or nil
--
-- The foreign markers below are read-only: we never write them, we only
-- avoid killing somebody else's NPC. Each is the field that mod stamps on
-- its own bodies.

NPCZ = NPCZ or {}

local MD = NPCZ.MD

local FOREIGN_MARKERS = {
    "brain",              -- NPC bodies that carry a brain table
    "RNPC",               -- NPC bodies stamped with a record id
    "ProjectALifeOwned",  -- NPC bodies flagged as owned by their runtime
    "notAloneBody",       -- personal companion bodies
}

-- Asked of every zombie the server updates, so it allocates nothing and
-- never CREATES ModData: getModData() on a walker without any makes it an
-- empty table it then carries (and saves with its chunk) for good.
local function modDataOf(zed)
    if zed == nil then return nil end
    if NPCZ.invoke(zed, "hasModData") == false then return nil end
    return NPCZ.invoke(zed, "getModData")
end

-- The body's persistent outfit id, the same number on the server and on
-- every client (the engine rebuilds the clothes from it). Two adjustments:
--   * bit 0x8000 is the engine's "hat fell off" flag, set on the body when
--     its hat is knocked away -- the same person, a different number, so it
--     is stripped;
--   * 0 means "no id" (outfits without a seed give every body 0).
local HAT_BIT = 32768
function NPCZ.outfitIdOf(zed)
    local value = tonumber(NPCZ.invoke(zed, "getPersistentOutfitID"))
    if value == nil or value == 0 then return nil end
    if math.floor(value / HAT_BIT) % 2 == 1 then value = value - HAT_BIT end
    if value == 0 then return nil end
    return value
end

-- The body's network id: one body at a time, the same on every machine.
-- -1 for a body the engine has not registered yet. A freed id is handed to
-- the next zombie, so it identifies a body only together with a second key.
function NPCZ.onlineIdOf(zed)
    local value = tonumber(NPCZ.invoke(zed, "getOnlineID"))
    if value == nil or value < 0 then return nil end
    return value
end

-- A corpse being dragged. B42 grappling turns the corpse back into a zombie
-- while it is held (IsoDeadBody.reanimateZombieForGrapple), with the dead
-- body's outfit id and ModData -- ours included -- and health above 0. It is
-- a corpse, never a person nor a leftover body: the leftover sweep once took
-- a dead NPC's corpse away from the player dragging it.
function NPCZ.isDraggedCorpse(zed)
    return NPCZ.invoke(zed, "isReanimatedForGrappleOnly") == true
end

function NPCZ.idOf(zed)
    local data = modDataOf(zed)
    if not data then return nil end
    local id = data[MD.id]
    if id == nil or tostring(id) == "" then return nil end
    return tostring(id)
end

function NPCZ.isBody(zed)
    return NPCZ.idOf(zed) ~= nil
end

-- True for any modded NPC body, ours or not. This is the check a zombie
-- sweep wants.
function NPCZ.isPerson(zed)
    if zed == nil then return false end
    local data = modDataOf(zed)
    if not data then return false end
    if data[MD.id] ~= nil then return true end
    for i = 1, #FOREIGN_MARKERS do
        if data[FOREIGN_MARKERS[i]] ~= nil then return true end
    end
    -- Some bodies are marked only by an animation variable.
    local flagged = NPCZ.invoke(zed, "getVariableBoolean", NPCZ.BODY_VAR)
    if flagged == true then return true end
    return false
end

-- The whole stamp, read back off a body. Clients rebuild the person from
-- this without waiting for a snapshot, so a late joiner never sees a
-- half-zombie standing in a shop.
function NPCZ.readStamp(zed)
    local data = modDataOf(zed)
    if not data or data[MD.id] == nil then return nil end
    return {
        id = tostring(data[MD.id]),
        name = data[MD.name] and tostring(data[MD.name]) or nil,
        female = data[MD.female] == true,
        skin = tonumber(data[MD.skin]) or 1,
        hair = data[MD.hair] and tostring(data[MD.hair]) or nil,
        beard = data[MD.beard] and tostring(data[MD.beard]) or nil,
        hairColor = tonumber(data[MD.hcolor]),
        role = data[MD.role] and tostring(data[MD.role]) or nil,
        state = data[MD.state] and tostring(data[MD.state]) or NPCZ.STATE.ACTIVE,
        owner = data[MD.owner] and tostring(data[MD.owner]) or nil,
        label = data[MD.label] and tostring(data[MD.label]) or nil,
        outfit = data[MD.outfit] and tostring(data[MD.outfit]) or nil,
        weapon = data[MD.weapon] and tostring(data[MD.weapon]) or nil,
        held = data[MD.held] and tostring(data[MD.held]) or nil,
        ax = tonumber(data[MD.ax]),
        ay = tonumber(data[MD.ay]),
        az = tonumber(data[MD.az]) or 0,
        dir = data[MD.dir] and tostring(data[MD.dir]) or "S",
        -- What only the server's sync carries: who they are after, and
        -- which walk they are on. A body read on its own knows neither.
        hostile = {},
        gseq = 0,
    }
end

-- The same stamp, built from a server sync summary instead of the body.
-- This is how a multiplayer client knows who a body is.
function NPCZ.stampFromSummary(summary)
    if type(summary) ~= "table" or summary.id == nil then return nil end
    return {
        id = tostring(summary.id),
        name = summary.name,
        female = summary.female == true,
        skin = tonumber(summary.skin) or 1,
        hair = summary.hair,
        beard = summary.beard,
        hairColor = tonumber(summary.hairColor),
        outfit = summary.outfit,
        weapon = summary.weapon,
        -- how far they shoot, when past the weapon's range
        reach = tonumber(summary.reach),
        -- in the hand now, and the melee weapon they fight with once the
        -- gun is dry ({ t, clip, reach, gapMs } or nil)
        held = summary.held,
        melee = type(summary.melee) == "table" and summary.melee or nil,
        -- where they may go (a chase stays inside it) and whether they were
        -- told to hold their spot
        wander = type(summary.wander) == "table" and summary.wander or nil,
        -- a chase area of its own ({ x, y, radius }): who they go after and
        -- how far, instead of the wander area's leash
        chase = NPCZ.chaseArea(summary.chase),
        move = type(summary.order) == "table" and summary.order.move or nil,
        role = summary.role,
        state = summary.state or NPCZ.STATE.ACTIVE,
        owner = summary.owner,
        label = summary.label,
        ax = tonumber(summary.x),
        ay = tonumber(summary.y),
        az = tonumber(summary.z) or 0,
        dir = summary.dir or "S",
        -- usernames this NPC shoots on sight right now
        hostile = type(summary.hostile) == "table" and summary.hostile or {},
        -- the walk the server asked for; a new number means a new walk
        gseq = tonumber(summary.gseq) or 0,
        -- the area whose walkers they shoot ({ rects = ... } or nil), and
        -- whether walkers come for them
        defend = type(summary.defend) == "table" and summary.defend or nil,
        -- the area whose walkers they never shoot, even with AttackZombies
        spare = type(summary.spare) == "table" and summary.spare or nil,
        -- out of rounds (sandbox NPCsUseAmmo): no fight at all
        noammo = summary.noammo == true,
        -- the zombie order (true/false/nil) and the veteran badge
        zorder = (summary.zorder == true or summary.zorder == false) and summary.zorder or nil,
        veteran = summary.veteran == true,
        hunted = summary.hunted == true,
    }
end
