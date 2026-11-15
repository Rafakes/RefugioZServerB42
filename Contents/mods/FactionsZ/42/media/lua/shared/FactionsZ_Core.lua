-- ============================================================
-- FactionsZ_Core.lua - Namespace, ranking rules and shared helpers
-- Mod: Factions Z | Build 42
--
-- Shared file: loads on client AND server.
--  * The server uses the weights below to score every faction.
--  * The client only reads the component metadata (labels, kinds) to draw cards.
--
-- THE RULES OF THE FACTION RANKING live here and only here. Change a weight, the
-- server rebuilds the ranking with it; the in-game help text is generated from it.
-- ============================================================

FactionsZ = FactionsZ or {}

FactionsZ.MODULE = "FactionsZ"
FactionsZ.STORE = "FactionsZ_Data"

-- Rows sent to a client per request. The requester's own faction is always sent
-- too when it falls outside the cut.
FactionsZ.MAX_ROWS = 50

-- Server cache of the built ranking; thirty players opening the window together
-- cost ONE rebuild.
FactionsZ.CACHE_TTL_MS = 10000

-- How long the client reuses a ranking it already holds.
FactionsZ.BUNDLE_TTL_MS = 30000

-- Per (player, command) throttle on the server (and mirrored by the client).
FactionsZ.COMMAND_COOLDOWN_MS = 500

-- Score shown to players is 0..1000.
FactionsZ.SCORE_SCALE = 1000

-- ------------------------------------------------------------
-- Ranking rules
--
-- Each component is measured as a FRACTION OF THE SERVER LEADER (the faction with
-- the most of it), then weighted. Same idea as RankingZ's "Top": zero progress is
-- always zero points, and the yardstick grows with the server, so no constant ever
-- needs recalibrating. A component nobody has anything of yet is dropped and the
-- other weights are shared out, so the leader can still reach 1000.
--
--   alive    sum of "hours alive IN the faction" of the CURRENT characters of the
--            members. A member that dies starts again from zero. Members who have
--            not logged in for INACTIVE_AFTER_S stop counting (no padding the
--            faction with ghost accounts).
--   outpost  composite of the outposts the faction owns (see OutpostParts).
--   missions missions completed (The Survival Triade) WHILE a member of the faction.
--   kills    zombies killed WHILE a member of the faction. Never reset by death.
--
-- The three the server cares about most (alive, outpost, missions) weigh 30 each;
-- the raw zombie count weighs only 10 because it is the easiest one to farm.
-- ------------------------------------------------------------
FactionsZ.Components = {
    { id = "alive",    weight = 0.30, kind = "hours",   icon = "heart"  },
    { id = "outpost",  weight = 0.30, kind = "outpost", icon = "home"   },
    { id = "missions", weight = 0.30, kind = "int",     icon = "star"   },
    { id = "kills",    weight = 0.10, kind = "int",     icon = "wrench" },
}

-- The "outpost" component is itself a blend, each part measured against the best
-- faction in that part:
--   hours  accumulated game hours the faction has HELD outposts (every outpost
--          counts on its own, so two outposts accrue twice as fast);
--   level  sum of the levels of the outposts it owns right now;
--   npcs   NPCs on duty at those outposts right now (keeper / mercenary / clerk).
FactionsZ.OutpostParts = {
    { id = "hours", weight = 0.50 },
    { id = "level", weight = 0.30 },
    { id = "npcs",  weight = 0.20 },
}

-- Members offline for longer than this (real seconds) stop counting for "alive".
FactionsZ.INACTIVE_AFTER_S = 14 * 24 * 3600

-- ------------------------------------------------------------
-- Recruitment mailbox
-- ------------------------------------------------------------

-- Leaving, being removed or having the faction disbanded blocks SENDING join
-- requests / accepting recruitment invitations for this long (real seconds).
FactionsZ.REJOIN_COOLDOWN_S = 24 * 3600

FactionsZ.MAIL_MAX_PER_BOX = 30
FactionsZ.MAIL_TTL_S = 14 * 24 * 3600
FactionsZ.MAX_PENDING_REQUESTS_PER_USER = 3
FactionsZ.HISTORY_MAX = 30

FactionsZ.TEXT_MAX = { desc = 240, msg = 160, request = 200, invite = 200 }

-- ------------------------------------------------------------
-- Helpers (both sides)
-- ------------------------------------------------------------

function FactionsZ.getComponent(id)
    for _, component in ipairs(FactionsZ.Components) do
        if component.id == id then return component end
    end
    return nil
end

-- Strips control characters (newlines included) and clips to `max` characters.
-- Used on EVERY player-controlled string before it is stored or shown.
function FactionsZ.clipText(value, max)
    local s = tostring(value or "")
    s = s:gsub("[%c]", " ")
    s = s:gsub("%s+", " ")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    max = tonumber(max) or 200
    if #s > max then s = s:sub(1, max) end
    return s
end

function FactionsZ.formatHours(hours)
    hours = math.floor(tonumber(hours) or 0)
    if hours < 24 then return hours .. "h" end
    local days = math.floor(hours / 24)
    local rest = hours % 24
    if rest == 0 then return days .. "d" end
    return days .. "d " .. rest .. "h"
end

-- Translated text with a Portuguese fallback; %1, %2... take the extra arguments.
function FactionsZ.txt(key, fallback, ...)
    if getText and key then
        local value = getText(key, ...)
        if value and value ~= "" and value ~= key then return value end
    end
    local s = tostring(fallback or "")
    for i, arg in ipairs({ ... }) do
        s = s:gsub("%%" .. i, function() return tostring(arg) end)
    end
    return s
end

-- Same ordering on both sides: score, then member count, then name.
function FactionsZ.sortRows(list)
    table.sort(list, function(a, b)
        local av, bv = a.score or 0, b.score or 0
        if av ~= bv then return av > bv end
        local am, bm = a.memberCount or 0, b.memberCount or 0
        if am ~= bm then return am > bm end
        return tostring(a.name or ""):lower() < tostring(b.name or ""):lower()
    end)
    return list
end

-- Is a mod active in the CURRENT Lua environment? (A failed require() flags the
-- whole mod with [ERRORS] even inside pcall, so ask first.) true/false, or nil
-- when it cannot be determined - treat nil as "go ahead and try".
function FactionsZ.isModActive(modId)
    if not getActivatedMods then return nil end
    local ok, result = pcall(function()
        local mods = getActivatedMods()
        if not mods then return nil end
        for i = 0, mods:size() - 1 do
            if mods:get(i) == modId then return true end
        end
        return false
    end)
    if not ok then return nil end
    return result
end
