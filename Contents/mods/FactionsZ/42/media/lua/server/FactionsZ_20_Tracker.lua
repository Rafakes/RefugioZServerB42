-- ============================================================
-- FactionsZ_20_Tracker.lua - What each member and faction has done (server)
-- Mod: Factions Z | Build 42
--
-- Persistent store (ModData "FactionsZ_Data"):
--   members[userLower]  per-member counters, only while the member is in a faction
--   factions[key]       profile (description, recruiting flag, style = crest/colour,
--                       officers = { lower = true }, achv = { id = timestamp }) + outpost hours
--                       goal = { kills, weekTs } weekly zombie goal, trophies = { {n, pos, ts} },
--                       sOutpost = outpost hours earned in the current season,
--                       vault = money in the faction vault, slots = member capacity bought so far,
--                       donors = { lower = { n = name, t = total deposited } },
--                       prize = { mode = 1|3, amounts = {a1,a2,a3}, reserved, weekTs } weekly prize
--   season              { n, startTs } current season (see FactionsZ_35_Season.lua)
--   prizes[userLower]   season prizes waiting to be claimed
--   seekers[userLower]  "Procuro faccao" ad (see FactionsZ_45_Seek.lua)
--   mail[boxKey]        recruitment mailbox (see FactionsZ_40_Mail.lua)
--   cooldown[userLower] real timestamp until which the user cannot recruit/join
--   history[key]        last events of each faction (joined / left)
--
-- Counters are DELTAS since the member entered the faction, which is what makes
-- the ranking about the faction and not about who it recruited:
--   hours    live hours survived by the current character (engine counter)
--   base     the value of `hours` when the member joined, or 0 after a death.
--            Alive-in-faction = hours - base.
--   gainK    zombies killed while in the faction (death-proof)
--   gainM    TsT missions completed while in the faction
--   s        the same three (k, m, h = hours alive) but ONLY since the season began
--   wk       zombies killed this week (weekly goal), wkDone = goal reached this week
--   pw       the same three counters (k, m, h) for the WEEKLY CONTRIBUTION PRIZE week
-- Nothing here runs per kill: members are sampled in a batch every in-game ten
-- minutes and on demand (cached) when somebody asks for the ranking.
-- ============================================================

if isClient() then return end

FactionsZ = FactionsZ or {}
FactionsZ.Tracker = FactionsZ.Tracker or {}
local T = FactionsZ.Tracker

local function now()
    return (getTimestamp and getTimestamp()) or os.time()
end
T.now = now

-- ------------------------------------------------------------
-- Store
-- ------------------------------------------------------------

function T.data()
    local d = ModData.getOrCreate(FactionsZ.STORE)
    d.members = d.members or {}
    d.factions = d.factions or {}
    d.mail = d.mail or {}
    d.cooldown = d.cooldown or {}
    d.history = d.history or {}
    d.seekers = d.seekers or {}
    d.prizes = d.prizes or {}
    d.nextMailId = d.nextMailId or 1
    return d
end

function T.factionRec(key, createWith)
    local d = T.data()
    local rec = d.factions[key]
    if not rec and createWith then
        rec = { createdTs = now(), outpostHours = 0, desc = "", msg = "", recruiting = false }
        d.factions[key] = rec
    end
    if rec and createWith then
        rec.name = createWith.name
        rec.tag = createWith.tag
    end
    return rec
end

-- `silent` writes the history without pushing a notice to the members.
function T.addHistory(key, kind, who, silent)
    local d = T.data()
    local list = d.history[key]
    if not list then list = {}; d.history[key] = list end
    list[#list + 1] = { ts = now(), kind = kind, who = tostring(who or "") }
    while #list > FactionsZ.HISTORY_MAX do table.remove(list, 1) end
    if not silent and FactionsZ.Notify then
        local ok, err = pcall(FactionsZ.Notify.event, key, kind, who)
        if not ok then print("[FactionsZ] ERRO ao avisar membros: " .. tostring(err)) end
    end
end

-- Live numbers of an ONLINE player: kills, hours alive (current character) and
-- TsT missions (nil when TsT is not there). Used by the "Procuro faccao" board.
function T.readStats(player)
    local kills, hours = T.readLive(player)
    return kills, hours, T.readMissions(player)
end

-- ------------------------------------------------------------
-- Player readings (each one pcall'd: a missing mod just reads as nil)
-- ------------------------------------------------------------

local function countCompleted(map)
    if type(map) ~= "table" then return 0 end
    local total = 0
    for _, done in pairs(map) do
        if done == true then total = total + 1 end
    end
    return total
end

local function countMissionsIn(data)
    if type(data) ~= "table" then return nil end
    local total = countCompleted(data.survivorProgress and data.survivorProgress.completedMissions or nil)
    if type(data.advancedProgress) == "table" then
        for _, path in pairs(data.advancedProgress) do
            if type(path) == "table" then total = total + countCompleted(path.completedMissions) end
        end
    end
    return total
end

-- Missions completed (lifetime) of an ONLINE player, from The Survival Triade's
-- live session data. nil when TsT is not there.
local function readMissions(player)
    local ok, value = pcall(function()
        if TsT and TsT.ProgressionManager and TsT.ProgressionManager.ensurePlayerData then
            local data = TsT.ProgressionManager.ensurePlayerData(player)
            local n = countMissionsIn(data)
            if n then return n end
        end
        return countMissionsIn(player:getModData().TsT)
    end)
    if ok then return value end
    return nil
end

local function readLive(player)
    local kills, hours = 0, 0
    pcall(function() kills = tonumber(player:getZombieKills()) or 0 end)
    pcall(function() hours = tonumber(player:getHoursSurvived()) or 0 end)
    return math.max(0, math.floor(kills)), math.max(0, hours)
end

T.readLive = readLive
T.readMissions = readMissions

-- ------------------------------------------------------------
-- Member sampling
-- ------------------------------------------------------------

local function newMember(name, factionKey, firstScan)
    return {
        name = name,
        fkey = factionKey,
        base = 0, hours = 0,
        lastKills = nil, gainK = 0,
        lastMissions = nil, gainM = 0,
        s = { k = 0, m = 0, h = 0 }, wk = 0, pw = { k = 0, m = 0, h = 0 },
        joinedTs = now(),
        seenTs = 0,
        -- Existing members when the mod is first installed keep the whole life
        -- they already lived in the faction; later joiners start counting at 0
        -- from their first sample (base is set to their hours then).
        needsBase = not firstScan,
    }
end

function T.sampleMember(rec, player)
    local kills, hours = readLive(player)
    -- Records written before seasons / weekly goals existed get their counters here.
    rec.s = rec.s or { k = 0, m = 0, h = 0 }
    rec.wk = rec.wk or 0
    rec.pw = rec.pw or { k = 0, m = 0, h = 0 }

    if rec.needsBase then
        rec.base = hours
        rec.needsBase = nil
        rec.hours = hours           -- not "alive time gained": the baseline itself
    end
    -- Hours gained since the last sample (a new character starts counting from 0;
    -- the very first reading only sets the baseline).
    local prevHours = rec.hours or 0
    local dh = 0
    if prevHours > 0 then
        dh = (hours + 0.01 < prevHours) and hours or (hours - prevHours)
    end
    -- A new character (death, or admin reset) makes the engine counter fall.
    if hours + 0.01 < prevHours then rec.base = 0 end
    rec.hours = hours
    rec.s.h = rec.s.h + math.max(0, dh)
    rec.pw.h = rec.pw.h + math.max(0, dh)

    local dk = 0
    if rec.lastKills == nil then
        rec.lastKills = kills
    else
        if kills >= rec.lastKills then
            dk = kills - rec.lastKills
        else
            dk = kills -- fresh character: its kills are all new
        end
        rec.lastKills = kills
    end
    if dk > 0 then
        rec.gainK = rec.gainK + dk
        rec.s.k = rec.s.k + dk
        rec.pw.k = rec.pw.k + dk
        rec.wk = rec.wk + dk
    end

    local missions = readMissions(player)
    if missions ~= nil then
        if rec.lastMissions == nil or missions < rec.lastMissions then
            rec.lastMissions = missions -- first reading / admin reset: rebase
        else
            local dm = missions - rec.lastMissions
            rec.gainM = rec.gainM + dm
            rec.s.m = rec.s.m + dm
            rec.pw.m = rec.pw.m + dm
            rec.lastMissions = missions
        end
    end

    rec.seenTs = now()

    -- Weekly goal: noticed the moment a sample pushes the member over the line.
    local frec = rec.fkey and T.data().factions[rec.fkey] or nil
    local goal = frec and frec.goal
    if goal and not rec.wkDone and rec.wk >= goal.kills then
        rec.wkDone = true
        if FactionsZ.Season and FactionsZ.Season.onGoalDone then
            local ok, err = pcall(FactionsZ.Season.onGoalDone, rec, player, goal)
            if not ok then print("[FactionsZ] ERRO ao avisar meta cumprida: " .. tostring(err)) end
        end
    end
end

-- The engine reports the death before it hands over the new character; reset
-- right away so a death never leaves stale alive-time behind for offline members.
function T.onPlayerDeath(player)
    if not player then return end
    local lower = string.lower(tostring(player:getUsername() or ""))
    local rec = T.data().members[lower]
    if not rec then return end
    rec.base = 0
    rec.hours = 0
    rec.lastKills = 0
    rec.deaths = (rec.deaths or 0) + 1
end

-- Drops every pending join request of `lower` (they joined a faction).
local function clearRequestsFrom(d, lower)
    for boxKey, box in pairs(d.mail) do
        if string.sub(boxKey, 1, 2) == "f:" then
            for i = #box, 1, -1 do
                local m = box[i]
                if m.kind == "request" and string.lower(tostring(m.from or "")) == lower then
                    table.remove(box, i)
                end
            end
        end
    end
end

-- Aligns our records with the engine's roster: new members get a record, members
-- who left (or whose faction was disbanded) lose it and get the rejoin cooldown.
function T.reconcile(roster)
    if not roster or not roster.trusted then return end
    local d = T.data()
    local firstScan = d.initialized ~= true
    local stamp = now()

    for lower, rec in pairs(d.members) do
        local entry = roster.byUser[lower]
        if not entry or entry.key ~= rec.fkey then
            if rec.fkey then
                T.addHistory(rec.fkey, "left", rec.name)
                local old = d.factions[rec.fkey]
                if old and old.officers then old.officers[lower] = nil end
            end
            if not entry then d.cooldown[lower] = stamp + FactionsZ.REJOIN_COOLDOWN_S end
            d.members[lower] = nil
        end
    end

    local known = {}
    local baseSlots = FactionsZ.sandbox().baseSlots
    for _, entry in ipairs(roster.list) do
        known[entry.key] = true
        local frec = T.factionRec(entry.key, entry)
        -- Slots: a faction that already has more members than the base keeps them all
        -- (its capacity starts at its current size); a new one starts at the base.
        if frec and frec.slots == nil then frec.slots = math.max(baseSlots, #entry.members) end
        -- Officers stay officers only while they are members and not the owner.
        if frec and frec.officers then
            for lower in pairs(frec.officers) do
                if not entry.memberSet[lower] or lower == entry.ownerLower then frec.officers[lower] = nil end
            end
        end
        for _, name in ipairs(entry.members) do
            local lower = string.lower(name)
            local rec = d.members[lower]
            if not rec then
                d.members[lower] = newMember(name, entry.key, firstScan)
                if not firstScan then
                    T.addHistory(entry.key, "joined", name)
                    clearRequestsFrom(d, lower)
                end
            else
                rec.name = name
            end
            -- Somebody who is in a faction no longer looks for one.
            d.seekers[lower] = nil
        end
    end

    -- Disbanded factions: drop profile, mailbox and history with them.
    for key in pairs(d.factions) do
        if not known[key] then
            d.factions[key] = nil
            d.mail["f:" .. key] = nil
            d.history[key] = nil
        end
    end

    d.initialized = true
end

-- Samples every online member of a faction.
function T.sampleOnline(roster)
    local players = getOnlinePlayers and getOnlinePlayers() or nil
    if not players then return end
    local d = T.data()
    for i = 0, players:size() - 1 do
        local player = players:get(i)
        if player then
            local lower = string.lower(tostring(player:getUsername() or ""))
            local rec = d.members[lower]
            if rec then
                local ok, err = pcall(T.sampleMember, rec, player)
                if not ok then print("[FactionsZ] ERRO ao amostrar " .. lower .. ": " .. tostring(err)) end
            end
        end
    end
end

-- ------------------------------------------------------------
-- Outposts (ZonesRefugioZ, optional)
-- ------------------------------------------------------------

local function outpostServer()
    local ZRZ = ZonesRefugioZ
    local S = ZRZ and ZRZ.Outposts and ZRZ.Outposts.Server
    if S and S.getRuntimeStates then return S, ZRZ end
    return nil, nil
end

local function npcCount(ZRZ, outpostId)
    local N = ZRZ and ZRZ.Outposts and ZRZ.Outposts.NPC
    if not N then return 0 end
    local total = 0
    for _, fn in ipairs({ "keeperOf", "mercOf", "clerkOf" }) do
        if N[fn] then
            local ok, record = pcall(N[fn], outpostId)
            if ok and record ~= nil then total = total + 1 end
        end
    end
    return total
end

-- What each faction owns RIGHT NOW: key -> { count, levels, npcs }.
function T.outpostSnapshot(roster)
    local out = {}
    local S, ZRZ = outpostServer()
    if not S then return out, false end
    local ok, runtimes = pcall(S.getRuntimeStates)
    if not ok or type(runtimes) ~= "table" then return out, false end
    for outpostId, runtime in pairs(runtimes) do
        if type(runtime) == "table" and runtime.status == "owned" and runtime.ownerFactionId then
            local entry = roster.byZrz[runtime.ownerFactionId]
            if entry then
                local row = out[entry.key]
                if not row then row = { count = 0, levels = 0, npcs = 0 }; out[entry.key] = row end
                row.count = row.count + 1
                row.levels = row.levels + math.max(1, math.floor(tonumber(runtime.level) or 1))
                row.npcs = row.npcs + npcCount(ZRZ, outpostId)
            end
        end
    end
    return out, true
end

-- Accrues hours-with-outposts since the last call. Each owned outpost counts on
-- its own. Gaps (server asleep, clock jump) are capped instead of paid out.
function T.accrueOutposts(roster)
    local S, ZRZ = outpostServer()
    if not S then return end
    local d = T.data()
    local nowHours = nil
    pcall(function() nowHours = getGameTime():getWorldAgeHours() end)
    if not nowHours then return end

    local last = d.lastOutpostHour
    d.lastOutpostHour = nowHours
    local delta = last and (nowHours - last) or 0
    if delta <= 0 or delta > 12 then return end

    local snapshot = T.outpostSnapshot(roster)
    for key, row in pairs(snapshot) do
        local rec = T.factionRec(key)
        if rec then
            rec.outpostHours = (rec.outpostHours or 0) + delta * row.count
            rec.sOutpost = (rec.sOutpost or 0) + delta * row.count
        end
    end
end

-- ------------------------------------------------------------
-- One full pass (batch tick and on-demand refresh share it)
-- ------------------------------------------------------------

local lastPassMs = -1e12

function T.refresh(force)
    local ms = getTimestampMs and getTimestampMs() or (os.time() * 1000)
    if not force and (ms - lastPassMs) < 5000 then return FactionsZ.Roster.read() end
    lastPassMs = ms

    local roster = FactionsZ.Roster.read(force)
    T.reconcile(roster)
    T.sampleOnline(roster)
    T.accrueOutposts(roster)
    return roster
end

local function addEventHandler(eventName, handler)
    local event = Events and Events[eventName] or nil
    if event and event.Add then event.Add(handler); return true end
    print("[FactionsZ] AVISO: Events." .. eventName .. " indisponivel neste ambiente.")
    return false
end

addEventHandler("EveryTenMinutes", function() T.refresh(true) end)
addEventHandler("OnPlayerDeath", T.onPlayerDeath)
addEventHandler("OnServerStarted", function() T.refresh(true) end)
