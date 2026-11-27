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
FactionsZ.FILTER_MAX = 32            -- longest search text of the Ranking filter
FactionsZ.SEASON_TOP = 5             -- season standings sent with the ranking (Temporada tab)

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

-- ------------------------------------------------------------
-- League (ranked tiers): Brass -> Diamond
--
-- The ranking above is RELATIVE (the leader always has 1000), so it cannot give
-- a tier: a lone faction would be Diamond on day one. The league is ABSOLUTE:
-- each component is measured against a fixed GOAL and capped at 100%, then
-- weighted with the same FactionsZ.Components weights, giving "league points"
-- (LP) from 0 to 1000 that do not depend on any other faction.
--
-- Promotion is immediate when LP reaches a tier's `min`. Demotion needs LP to fall
-- DEMOTE_MARGIN below the `min` of the current tier, so a faction hovering at a
-- border does not flicker between two emblems.
--
-- HOW THE GOALS WERE SET (re-check with real faction data, see README):
--   Source: the production Ranking Z export of 2026-11-15 (854 players, world
--   age 26893 game hours) and DayLength = 4 (2 real hours per game day, so ONE
--   GAME HOUR IS ~5 REAL MINUTES and one real month is ~8640 game hours).
--   Best players of the server today: 1900-3400 alive-hours, 7k-31k zombies and
--   47-70 missions each (the median active player is far below that).
--   * Reference faction: 6 active members. A typical one does ~2400 alive-hours,
--     ~15k zombies and ~60 missions in its first month; a top one ~6600 alive-
--     hours, ~48k zombies and fills the mission pool of its members.
--   * Target pace: first week ~ Bronze, a typical month ~ Silver/Gold, Diamond
--     takes about 2-3 months of EVERYTHING at once for the best factions.
--   * Outposts: AllowMultipleOutpostsPerFaction = false, max outpost level 10,
--     up to 3 NPCs per outpost (keeper, mercenary, clerk): level/NPC goals are
--     PER OUTPOST SLOT and get doubled when the sandbox allows several outposts
--     per faction (FactionsZ_30_Ranking). 14000 outpost-hours = ~1.6 real months
--     holding one outpost.
--   * Reaching every goal at once = 1000 LP; Diamond (850) is ~85% of each.
-- ------------------------------------------------------------
FactionsZ.League = {
    demoteMargin = 25,
    tiers = {
        { id = "brass",    min = 0 },
        { id = "bronze",   min = 100 },
        { id = "silver",   min = 250 },
        { id = "gold",     min = 450 },
        { id = "platinum", min = 650 },
        { id = "diamond",  min = 850 },
    },
    -- Value that earns 100% of a component (the outpost parts are goals too).
    goals = {
        alive         = 10000,  -- game hours alive in the faction, summed over members
        missions      = 240,    -- TsT missions completed while in the faction (175 exist per player)
        kills         = 50000,  -- zombies killed while in the faction
        outpostHours  = 14000,  -- outpost-hours held (each outpost counts on its own)
        outpostLevels = 10,     -- per slot: the sandbox's MaxOutpostLevel
        outpostNpcs   = 3,      -- per slot: keeper + mercenary + clerk
    },
}

-- Highest tier index whose `min` is <= lp (1-based).
function FactionsZ.tierForPoints(lp)
    local index = 1
    for i, tier in ipairs(FactionsZ.League.tiers) do
        if (tonumber(lp) or 0) >= tier.min then index = i end
    end
    return index
end

-- Tier after applying the demotion margin to the tier a faction already held.
function FactionsZ.resolveTier(heldIndex, lp)
    local fresh = FactionsZ.tierForPoints(lp)
    heldIndex = math.max(1, math.min(#FactionsZ.League.tiers, tonumber(heldIndex) or 1))
    if fresh >= heldIndex then return fresh end
    local held = FactionsZ.League.tiers[heldIndex]
    if (tonumber(lp) or 0) >= held.min - FactionsZ.League.demoteMargin then return heldIndex end
    return fresh
end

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

FactionsZ.TEXT_MAX = { desc = 240, msg = 160, request = 200, invite = 200, seek = 160 }

-- Officers: appointed by the owner, they triage the mailbox and recruit. The
-- engine still only lets the OWNER send the official invite, so an approval by an
-- officer is carried out by the owner's client (or waits for the owner to log in).
FactionsZ.MAX_OFFICERS = 3

-- "Procuro faccao" board: players without a faction leave a short ad.
FactionsZ.SEEK_TTL_S = 7 * 24 * 3600
FactionsZ.SEEK_MAX = 40

-- ------------------------------------------------------------
-- Weekly goal: the owner or an officer sets a zombie-kill goal that EVERY member
-- tries to reach during a week (7 real days, counted from the moment it was set).
-- ------------------------------------------------------------
FactionsZ.WEEK_S = 7 * 24 * 3600
FactionsZ.GOAL_OPTIONS = { 100, 500, 1000, 5000 }

function FactionsZ.isGoalOption(n)
    n = tonumber(n)
    if not n then return false end
    for _, v in ipairs(FactionsZ.GOAL_OPTIONS) do
        if v == n then return true end
    end
    return false
end

-- ------------------------------------------------------------
-- Seasons and prizes (server sandbox, page "Factions Z").
--   SeasonDays           length of a season in REAL days; 0 turns seasons off
--   SeasonMinMemberDays  days a member must have spent in the faction (real days)
--                        to receive the prize when the season ends
--   SeasonTopFactions    how many factions get prizes (1..3)
--   SeasonPrize1..3      items for the 1st/2nd/3rd place: "Base.Money:500,Base.Bandage:5"
-- The season ranking counts only what was done INSIDE the season (zombies,
-- missions, hours alive, outpost hours), so old factions have no head start.
-- ------------------------------------------------------------
--
-- Faction vault and member slots (same sandbox page):
--   SlotLimit            false = no member limit at all (the vault only collects money)
--   BaseSlots            members every faction can hold at the start (3)
--   MaxSlots             most slots a faction can reach by buying upgrades
--   SlotUpgradeCost      price of ONE more slot, in currency units
--   SlotDoubleAfter      from this many slots on every new slot costs DOUBLE (0 = never)
--   WeeklyPrizeMax       most money one place of the weekly contribution prize may pay
--                        (owner/officer set it, it is held in the vault); 0 turns the prize off
--   CurrencyItems        what counts as money when depositing: "Base.Money=1,Base.MoneyBundle=100"
-- A faction that already has more members than BaseSlots keeps them: its capacity
-- starts at its current size (see Vault.capacity).
FactionsZ.SANDBOX_DEFAULTS = {
    SeasonDays = 30, SeasonMinMemberDays = 7, SeasonTopFactions = 3,
    SeasonPrize1 = "Base.Money:500", SeasonPrize2 = "Base.Money:300", SeasonPrize3 = "Base.Money:150",
    SlotLimit = true, BaseSlots = 3, MaxSlots = 10, SlotUpgradeCost = 1000, SlotDoubleAfter = 5, WeeklyPrizeMax = 5000,
    CurrencyItems = "Base.Money=1,Base.MoneyBundle=100",
    PrizesToBank = true,
}
FactionsZ.DEPOSIT_MAX = 1000000   -- most money moved by one deposit
FactionsZ.PRIZES_MAX = 10   -- pending prizes kept per player
FactionsZ.ITEM_PRIZE_MAX = 100        -- units of one (non-money) item in a prize
FactionsZ.MONEY_PRIZE_MAX = 1000000   -- money of one prize (it is a number, not items, so no small cap)

local function sandboxInt(vars, name, lo, hi)
    local n = tonumber(vars and vars[name])
    if n == nil then n = FactionsZ.SANDBOX_DEFAULTS[name] end
    n = math.floor(n)
    return math.max(lo, math.min(hi, n))
end

local function sandboxText(vars, name)
    local s = vars and vars[name]
    if type(s) ~= "string" then s = FactionsZ.SANDBOX_DEFAULTS[name] end
    return s
end

-- "Base.Money:500, Base.Bandage:5" -> { { item = "Base.Money", amount = 500 }, ... }
-- `maxAmount` caps each amount (default ITEM_PRIZE_MAX).
function FactionsZ.parseItems(text, maxAmount)
    maxAmount = tonumber(maxAmount) or FactionsZ.ITEM_PRIZE_MAX or 100
    local list = {}
    for part in tostring(text or ""):gmatch("[^,;]+") do
        local item, amount = part:match("^%s*([%w_%.%-]+)%s*:?%s*(%d*)%s*$")
        if item and item:find(".", 1, true) and #list < 8 then
            list[#list + 1] = { item = item, amount = math.max(1, math.min(maxAmount, tonumber(amount) or 1)) }
        end
    end
    return list
end

-- "Base.Money=1, Base.MoneyBundle=100" -> { { item, value } ... } sorted by value (smallest first).
function FactionsZ.parseCurrency(text)
    local list = {}
    for part in tostring(text or ""):gmatch("[^,;]+") do
        local item, value = part:match("^%s*([%w_%.%-]+)%s*=%s*(%d+)%s*$")
        value = tonumber(value)
        if item and item:find(".", 1, true) and value and value >= 1 and #list < 6 then
            list[#list + 1] = { item = item, value = math.floor(value) }
        end
    end
    table.sort(list, function(a, b) return a.value < b.value end)
    return list
end

function FactionsZ.sandbox()
    local vars = SandboxVars and SandboxVars.FactionsZ or nil
    local baseSlots = sandboxInt(vars, "BaseSlots", 1, 100)
    local slotLimit = vars and vars.SlotLimit
    if slotLimit == nil then slotLimit = FactionsZ.SANDBOX_DEFAULTS.SlotLimit end
    local prizesToBank = vars and vars.PrizesToBank
    if prizesToBank == nil then prizesToBank = FactionsZ.SANDBOX_DEFAULTS.PrizesToBank end
    local currency = FactionsZ.parseCurrency(sandboxText(vars, "CurrencyItems"))
    if #currency == 0 then currency = FactionsZ.parseCurrency(FactionsZ.SANDBOX_DEFAULTS.CurrencyItems) end
    return {
        seasonDays = sandboxInt(vars, "SeasonDays", 0, 365),
        minMemberDays = sandboxInt(vars, "SeasonMinMemberDays", 0, 365),
        topFactions = sandboxInt(vars, "SeasonTopFactions", 1, 3),
        prizes = {
            sandboxText(vars, "SeasonPrize1"), sandboxText(vars, "SeasonPrize2"), sandboxText(vars, "SeasonPrize3"),
        },
        slotLimit = slotLimit == true,
        prizesToBank = prizesToBank == true,
        baseSlots = baseSlots,
        maxSlots = math.max(baseSlots, sandboxInt(vars, "MaxSlots", 1, 100)),
        slotCost = sandboxInt(vars, "SlotUpgradeCost", 1, 100000000),
        slotDoubleAfter = sandboxInt(vars, "SlotDoubleAfter", 0, 100),
        weeklyPrizeMax = sandboxInt(vars, "WeeklyPrizeMax", 0, 1000000),
        currency = currency,
    }
end

-- A prize text split in MONEY and ITEMS: the currency items (sandbox CurrencyItems, e.g.
-- Base.Money=1, Base.MoneyBundle=100) become one amount of money, not capped at 100 units
-- like the items ("Base.Money:500" pays 500, "Base.MoneyBundle:3" pays 300); everything else
-- stays an item list. -> money, items
function FactionsZ.splitPrize(text, currency)
    local value = {}
    for _, c in ipairs(currency or FactionsZ.sandbox().currency) do value[c.item] = c.value end
    local money, items = 0, {}
    for _, e in ipairs(FactionsZ.parseItems(text, FactionsZ.MONEY_PRIZE_MAX)) do
        if value[e.item] then
            money = money + e.amount * value[e.item]
        else
            items[#items + 1] = { item = e.item, amount = math.min(FactionsZ.ITEM_PRIZE_MAX or 100, e.amount) }
        end
    end
    return math.min(money, FactionsZ.MONEY_PRIZE_MAX), items
end

-- Price of the NEXT slot for a faction that holds `capacity` slots now: the base
-- price, doubled once the faction has reached SlotDoubleAfter slots.
function FactionsZ.slotPrice(opt, capacity)
    if opt.slotDoubleAfter > 0 and (tonumber(capacity) or 0) >= opt.slotDoubleAfter then
        return opt.slotCost * 2
    end
    return opt.slotCost
end

-- Access level that may edit the season prizes: Admin only (not moderators / GMs),
-- because the prizes are items and money the server hands out. Case-insensitive:
-- the engine is not consistent about the capitalisation.
function FactionsZ.isAdminLevel(level)
    return level ~= nil and string.lower(tostring(level)) == "admin"
end

-- Thousands separator for money shown in the UI: 1250 -> "1.250".
function FactionsZ.formatMoney(n)
    local s = tostring(math.floor(tonumber(n) or 0))
    local out = s:reverse():gsub("(%d%d%d)", "%1."):reverse()
    if out:sub(1, 1) == "." then out = out:sub(2) end
    return out
end

-- ------------------------------------------------------------
-- Visual identity: the owner picks a crest (silhouette) and a colour.
-- media/ui/FactionsZ/crest_<n>_<16|24|48>.png are white silhouettes that the UI
-- tints with the colour (gen_crest_icons.py). A faction that never chose gets a
-- stable default derived from its key, so every card already looks distinct.
-- ------------------------------------------------------------
FactionsZ.Style = {
    emblems = 40,
    -- Free colour (the hue bar): a hue 0..359 at this saturation/brightness, picked to sit
    -- next to the palette below (neither washed out nor neon on the dark window).
    hueSat = 0.62,
    hueVal = 0.95,
    colors = {
        { id = "red",    r = 0.90, g = 0.30, b = 0.30 },
        { id = "orange", r = 0.95, g = 0.60, b = 0.25 },
        { id = "yellow", r = 0.95, g = 0.83, b = 0.30 },
        { id = "green",  r = 0.40, g = 0.80, b = 0.45 },
        { id = "teal",   r = 0.30, g = 0.78, b = 0.78 },
        { id = "blue",   r = 0.40, g = 0.60, b = 0.95 },
        { id = "purple", r = 0.68, g = 0.50, b = 0.92 },
        { id = "white",  r = 0.88, g = 0.88, b = 0.90 },
    },
}

function FactionsZ.defaultStyle(key)
    local h = 0
    key = tostring(key or "")
    for i = 1, #key do h = (h * 31 + key:byte(i)) % 1000003 end
    -- Defaults only ever pick among the first 24 crests (the original set), so adding crests
    -- later never changes the look of a faction that never chose one.
    local pool = 24
    return {
        e = h % pool + 1,
        c = math.floor(h / pool) % #FactionsZ.Style.colors + 1,
    }
end

-- Valid {e, c, h} from whatever was stored or received: e/c are indexes in range; h is the
-- optional free hue (integer 0..359) and, when present, wins over the palette colour c.
function FactionsZ.cleanStyle(style, key)
    local default = FactionsZ.defaultStyle(key)
    local e = math.floor(tonumber(style and style.e) or 0)
    local c = math.floor(tonumber(style and style.c) or 0)
    if e < 1 or e > FactionsZ.Style.emblems then e = default.e end
    if c < 1 or c > #FactionsZ.Style.colors then c = default.c end
    local h = tonumber(style and style.h)
    if h and h == h and h > -math.huge and h < math.huge then
        h = math.floor(h) % 360
    else
        h = nil
    end
    return { e = e, c = c, h = h }
end

-- HSV (h 0..360, s and v 0..1) -> r, g, b in 0..1.
function FactionsZ.hsvToRgb(h, s, v)
    h = (tonumber(h) or 0) % 360
    local c = v * s
    local x = c * (1 - math.abs((h / 60) % 2 - 1))
    local m = v - c
    local r, g, b
    if h < 60 then r, g, b = c, x, 0
    elseif h < 120 then r, g, b = x, c, 0
    elseif h < 180 then r, g, b = 0, c, x
    elseif h < 240 then r, g, b = 0, x, c
    elseif h < 300 then r, g, b = x, 0, c
    else r, g, b = c, 0, x end
    return r + m, g + m, b + m
end

-- Colour {r, g, b} of a cleaned style: the free hue when set, else the palette entry.
function FactionsZ.styleColor(style)
    if style and style.h then
        local r, g, b = FactionsZ.hsvToRgb(style.h, FactionsZ.Style.hueSat, FactionsZ.Style.hueVal)
        return { r = r, g = g, b = b }
    end
    return FactionsZ.Style.colors[style and style.c or 1] or FactionsZ.Style.colors[1]
end

-- ------------------------------------------------------------
-- Achievements (faction badges). Earned once, kept forever. `metric` is measured
-- by the server on every ranking build (FactionsZ_30_Ranking.lua); `goal` is the
-- value that earns it. Names/descriptions: UI_FactionsZ_Ach_<id> / _AchD_<id>.
-- ------------------------------------------------------------
FactionsZ.Achievements = {
    { id = "squad",       metric = "members",  goal = 5,     icon = "users"  },
    { id = "battalion",   metric = "members",  goal = 10,    icon = "users"  },
    { id = "kills1k",     metric = "kills",    goal = 1000,  icon = "wrench" },
    { id = "kills10k",    metric = "kills",    goal = 10000, icon = "wrench" },
    { id = "missions25",  metric = "missions", goal = 25,    icon = "star"   },
    { id = "missions100", metric = "missions", goal = 100,   icon = "star"   },
    { id = "survivors",   metric = "alive",    goal = 1000,  icon = "heart"  },
    { id = "outpost1",    metric = "outposts", goal = 1,     icon = "home"   },
    { id = "outpostMax",  metric = "outpostLevel", goal = 10, icon = "home"  },
    { id = "garrison",    metric = "npcs",     goal = 3,     icon = "home"   },
    { id = "gold",        metric = "tier",     goal = 4,     icon = "trophy" },
    { id = "diamond",     metric = "tier",     goal = 6,     icon = "trophy" },
    { id = "veteran",     metric = "ageDays",  goal = 30,    icon = "clock"  },
    { id = "champion",    metric = "top1",     goal = 1,     icon = "trophy" },
}

-- Portuguese fallbacks (the translation files carry the real texts).
FactionsZ.AchFallback = {
    squad       = { "Esquadrao", "5 membros ao mesmo tempo." },
    battalion   = { "Batalhao", "10 membros ao mesmo tempo." },
    kills1k     = { "Mil mortos", "1.000 zumbis mortos pela faccao." },
    kills10k    = { "Dez mil mortos", "10.000 zumbis mortos pela faccao." },
    missions25  = { "Missionarios", "25 missoes concluidas pela faccao." },
    missions100 = { "Veteranos de missao", "100 missoes concluidas pela faccao." },
    survivors   = { "Sobreviventes", "1.000 horas de vida somadas dentro da faccao." },
    outpost1    = { "Primeiro posto", "Conquistou o primeiro outpost." },
    outpostMax  = { "Posto maximo", "Levou um outpost ao nivel maximo." },
    garrison    = { "Guarnicao completa", "3 NPCs de servico em um outpost." },
    gold        = { "Liga Ouro", "Chegou a liga Ouro." },
    diamond     = { "Liga Diamante", "Chegou a liga Diamante." },
    veteran     = { "Veterana", "30 dias de existencia." },
    champion    = { "Campea", "Foi a 1a do ranking do servidor." },
}

function FactionsZ.getAchievement(id)
    for _, a in ipairs(FactionsZ.Achievements) do
        if a.id == id then return a end
    end
    return nil
end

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

-- ------------------------------------------------------------
-- Ranking filter (search box + toggles of the Ranking tab)
-- Pure: the server filters the full list with it (the client only gets MAX_ROWS cards)
-- and the client runs it again on what it holds, so an older server still filters.
-- filter = { q = "text", recruiting = true, open = true, online = true } (all optional)
-- ------------------------------------------------------------

-- UTF-8 accented latin letters (lead byte 195) -> plain letter. Upper case 128-159, lower +32.
local ACCENT_BASE = {
    [128] = "a", [129] = "a", [130] = "a", [131] = "a", [132] = "a", [133] = "a",
    [135] = "c", [136] = "e", [137] = "e", [138] = "e", [139] = "e",
    [140] = "i", [141] = "i", [142] = "i", [143] = "i", [145] = "n",
    [146] = "o", [147] = "o", [148] = "o", [149] = "o", [150] = "o",
    [153] = "u", [154] = "u", [155] = "u", [156] = "u",
}

-- Lower case, no accents ("Cães" -> "caes").
function FactionsZ.foldText(value)
    local s = tostring(value or "")
    s = s:gsub("\195([\128-\191])", function(c)
        local b = c:byte()
        local letter = ACCENT_BASE[b] or (b >= 160 and ACCENT_BASE[b - 32]) or nil
        return letter or ("\195" .. c)
    end)
    return s:lower()
end

-- Cleans what a client sent (or what the window holds) into a filter, or nil when it filters nothing.
function FactionsZ.cleanFilter(args)
    if type(args) ~= "table" then return nil end
    local q = FactionsZ.clipText(args.q, FactionsZ.FILTER_MAX or 32)
    local f = {
        q = q ~= "" and q or nil,
        recruiting = args.recruiting == true or nil,
        open = args.open == true or nil,
        online = args.online == true or nil,
    }
    if not (f.q or f.recruiting or f.open or f.online) then return nil end
    local terms = {}
    for word in FactionsZ.foldText(f.q or ""):gmatch("%S+") do terms[#terms + 1] = word end
    f.terms = terms
    return f
end

-- Does the card/row pass the filter? Every search word must appear in the name, the tag
-- or the leader's name (any order, no case, no accents).
function FactionsZ.matchFilter(card, filter)
    if not filter then return true end
    if not card then return false end
    if filter.recruiting and not card.recruiting then return false end
    if filter.open and (card.full or (card.slots ~= nil and (card.memberCount or 0) >= card.slots)) then return false end
    if filter.online and (card.onlineCount or 0) <= 0 then return false end
    local terms = filter.terms
    if terms and #terms > 0 then
        local hay = FactionsZ.foldText((card.name or "") .. " " .. (card.tag or "") .. " " .. (card.owner or ""))
        for _, t in ipairs(terms) do
            if not hay:find(t, 1, true) then return false end
        end
    end
    return true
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

-- "1 membro" / "5 membros": picks the singular key when n == 1.
function FactionsZ.plural(n, keyOne, fallbackOne, keyMany, fallbackMany)
    n = tonumber(n) or 0
    if n == 1 then return FactionsZ.txt(keyOne, fallbackOne, n) end
    return FactionsZ.txt(keyMany, fallbackMany, n)
end

function FactionsZ.membersText(n)
    return FactionsZ.plural(n, "UI_FactionsZ_Member1", "%1 membro", "UI_FactionsZ_Members", "%1 membros")
end

function FactionsZ.factionsText(n)
    return FactionsZ.plural(n, "UI_FactionsZ_Total1", "%1 faccao", "UI_FactionsZ_Total", "%1 faccoes")
end

local TIER_FALLBACK = { brass = "Latao", bronze = "Bronze", silver = "Prata", gold = "Ouro", platinum = "Platina", diamond = "Diamante" }

function FactionsZ.tierName(id)
    return FactionsZ.txt("UI_FactionsZ_Tier_" .. tostring(id), TIER_FALLBACK[id] or tostring(id))
end

function FactionsZ.achName(id)
    local fb = FactionsZ.AchFallback[id]
    return FactionsZ.txt("UI_FactionsZ_Ach_" .. tostring(id), fb and fb[1] or tostring(id))
end

function FactionsZ.achDesc(id)
    local fb = FactionsZ.AchFallback[id]
    return FactionsZ.txt("UI_FactionsZ_AchD_" .. tostring(id), fb and fb[2] or "")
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
