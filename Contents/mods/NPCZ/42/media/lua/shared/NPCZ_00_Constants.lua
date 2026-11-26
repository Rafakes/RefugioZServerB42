-- NPCZ: names, keys and enumerations every side of the mod agrees on.
--
-- The five shared files load in path order and build on each other:
--   NPCZ_00_Constants   this file: keys, states, tunables
--   NPCZ_01_Core        safe Java calls, logging, small helpers
--   NPCZ_02_Identity    what makes a body one of ours (and one of theirs)
--   NPCZ_03_Appearance  names, skin, hair and outfits
--   NPCZ_04_Body        turning a zombie body into a standing person

NPCZ = NPCZ or {}

NPCZ.VERSION = "1.4.0"

-- Client <-> server command module (sendClientCommand / sendServerCommand).
NPCZ.MODULE = "NPCZ"

-- IMPORTANT, multiplayer: ModData written on a zombie by the server does NOT
-- reliably reach the clients in B42. The stamp below is kept (it is what
-- single player and the server read), but a client identifies our bodies by
-- the zombie's network id (getOnlineID), which the server sends in every
-- sync, with the persistent outfit id as a fallback. See NPCZ_20_Client.

-- Global ModData bucket holding every record. The body in the world is
-- disposable; THIS is the NPC.
NPCZ.STORE_KEY = "NPCZ_Records"
NPCZ.SCHEMA_VERSION = 1

-- What the server stamps on a body so any client can rebuild the person
-- from the body alone. ModData on an IsoZombie is replicated by the engine,
-- so these are the only channel that survives a late join.
NPCZ.MD = {
    id      = "NPCZid",
    name    = "NPCZname",
    female  = "NPCZfemale",
    skin    = "NPCZskin",
    hair    = "NPCZhair",
    -- a custom look (NPCZ_40_Chars): beard model and hair colour index
    beard   = "NPCZbeard",
    hcolor  = "NPCZhcolor",
    role    = "NPCZrole",
    state   = "NPCZstate",
    owner   = "NPCZowner",
    label   = "NPCZlabel",
    outfit  = "NPCZoutfit",
    weapon  = "NPCZweapon",
    -- what is in the hand: the gun, or the melee weapon once it is dry
    held    = "NPCZheld",
    -- Where the body belongs. Whoever ends up driving this zombie (in
    -- multiplayer that is the client nearest to it) snaps it back here.
    ax      = "NPCZax",
    ay      = "NPCZay",
    az      = "NPCZaz",
    dir     = "NPCZdir",
}

-- A body that drifts further than this from its anchor is put back (tiles).
-- Loose on purpose: a shove moves a body a little, and correcting every
-- small nudge reads as jitter. It must stay above the distance at which the
-- driver walks the body back (NPCZ_23_Drive, 1.5): walking back comes
-- first, and this teleport is only for a body that could not walk there.
NPCZ.ANCHOR_SLACK = 2.0

-- Engine animation variable, set on every body we own. Cheap to read from
-- Lua and visible to other mods that want to leave our people alone.
NPCZ.BODY_VAR = "NPCZBody"

-- The other animation variables our AnimSet nodes read (media/AnimSets).
-- Animation variables are per machine: every machine sets them itself.
NPCZ.VAR_HANDS = "NPCZHands"   -- barehand | rifle | handgun | bat | heavy (melee)
NPCZ.VAR_GAIT = "NPCZGait"     -- Walk | Run (after someone they are hunting)
NPCZ.VAR_CLIP = "NPCZClip"     -- NPCZAimRifle | NPCZAimHandgun | NPCZBite | NPCZSwing* | ""

-- The zombie walk type our walk nodes need. Vanilla's walk nodes all key on
-- walk types "1".."5" / sprint / slow; with this one none of them match, and
-- only ours (which also need NPCZBody) are left.
NPCZ.WALK_TYPE = "Walk"

-- ------------------------------------------------------------- combat

-- How long an NPC stays after somebody who hurt it (real ms), refreshed by
-- every new hit.
NPCZ.GRUDGE_MS = 10 * 60 * 1000

-- Aim warnings: this many within the window and the NPC's owner mod is told
-- the player would not stop (NPCZ itself only warns).
NPCZ.AIM_WINDOW_MS = 60 * 1000
NPCZ.AIM_REPORT_MS = 4000

-- ------------------------------------------------------------- walkers

-- Defending an area: walkers inside it are shot. Looked for this often, by
-- the client that drives the body (ms).
NPCZ.DEFEND_SCAN_MS = 400
-- Walkers hunting an NPC: how often each walker is pointed at it again (ms),
-- how close it must be to bite (tiles), how often it bites (ms), and what a
-- bite takes off the NPC (health; a fresh NPC has NPCHealth, 3 by default).
NPCZ.HUNT_SCAN_MS = 500
NPCZ.HUNT_RANGE = 12
NPCZ.HUNT_REPATH_MS = 2000
NPCZ.BITE_RANGE = 1.1
NPCZ.BITE_EVERY_MS = 1500
NPCZ.BITE_DAMAGE = 0.2
-- One NPC takes at most one bite this often, however many walkers are on it.
NPCZ.NPC_BITE_GAP_MS = 300

-- An NPC's health is NPCZ's (record.hp), not the engine's. The body is kept
-- at BODY_HP, so no hit kills it on its own; every drop is read back, and
-- counted against record.hp -- unless it came from a player further off than
-- the NPC's own weapon reaches (+ OUT_OF_REACH_SLACK tiles): a shot the NPC
-- could never answer does no harm. At record.hp 0 the body is killed.
NPCZ.BODY_HP = 1000
NPCZ.OUT_OF_REACH_SLACK = 2
-- A walker with a player this close is left to go after the player.
NPCZ.HUNT_PLAYER_NEAR = 3

-- Rounds left at which an NPC is "running low" on ammo: the panels warn
-- below it, and the NPC says so when it gets down to it.
NPCZ.LOW_ROUNDS = 10

-- ------------------------------------------------------------- wander

-- Between two moves an NPC stands this long (real ms).
NPCZ.WANDER_MIN_MS = 25000
NPCZ.WANDER_MAX_MS = 60000
-- A move is at least this far and at most this far (tiles).
NPCZ.WANDER_MIN_STEP = 3
NPCZ.WANDER_MAX_STEP = 12
-- Nobody starts a walk with a player this close: they stay and serve.
-- Right next to them only -- a player merely around the post must not
-- freeze the patrol.
NPCZ.WANDER_PLAYER_CLEAR = 2
-- Chasing whoever they hold a grudge against: seen from this far (tiles),
-- and never out of their own area (their wander rects; without rects, this
-- far from their spot).
NPCZ.CHASE_RANGE = 25
NPCZ.CHASE_LEASH = 10
-- A walk that has not arrived after this long is given up (real ms).
NPCZ.WALK_TIMEOUT_MS = 25000

-- ------------------------------------------------------------- talk

-- At most one line per NPC this often (real ms), and a greeting per player
-- per NPC at most this often.
NPCZ.SAY_GAP_MS = 7000
NPCZ.GREET_GAP_MS = 3 * 60 * 1000
NPCZ.GREET_RANGE = 6
NPCZ.SAY_RANGE = 25

-- Record states. Only "active" and "hungry" serve a player; the rest are
-- degrees of not being there.
NPCZ.STATE = {
    ACTIVE   = "active",    -- fed, watered, working
    HUNGRY   = "hungry",    -- running low, still working, complains
    STARVING = "starving",  -- refuses to work until supplied
    GONE     = "gone",      -- abandoned the post (starved out)
    DEAD     = "dead",      -- killed
}

-- Needs, in points. One point is one game hour of the matching rate.
-- Which clock a record's timers are on: 2 = the NPCZ real clock
-- (NPCZ_10_Store). Older records are moved over on load.
NPCZ.CLOCK_VERSION = 2

NPCZ.NEED_MAX = 100
NPCZ.NEED_HUNGRY_AT = 45
NPCZ.NEED_STARVING_AT = 12

-- How many game hours a starving NPC holds out before walking off the job.
NPCZ.STARVING_GRACE_HOURS = 24

-- Streaming distances, in tiles. A body exists only while somebody could
-- see it; the record never stops existing.
NPCZ.SPAWN_RANGE = 26
NPCZ.DESPAWN_RANGE = 40

-- Server loop pacing (ms). Changes are sent as they happen (grouped every
-- half second); SYNC_MS is only the heartbeat that refreshes the numbers
-- nobody waits for (food, health healing back).
NPCZ.TICK_MS = 1000
NPCZ.SYNC_MS = 10000

-- A body that failed to spawn is not retried before this (ms).
NPCZ.SPAWN_RETRY_MS = 15000

-- How far a player can be and still talk to an NPC (tiles).
NPCZ.INTERACT_RANGE = 3.0

-- Supplies: one unit of food or water restores this many need points.
NPCZ.FOOD_UNIT_VALUE = 25
NPCZ.WATER_UNIT_VALUE = 25

-- How many units of each an NPC can hold in its pantry.
NPCZ.SUPPLY_CAP = 40
