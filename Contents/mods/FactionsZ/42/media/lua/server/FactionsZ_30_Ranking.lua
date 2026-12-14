-- ============================================================
-- FactionsZ_30_Ranking.lua - Builds the faction ranking (server)
-- Mod: Factions Z | Build 42
--
-- Rules and weights: FactionsZ.Components / FactionsZ.OutpostParts in
-- FactionsZ_Core.lua. Built only when somebody asks, cached for CACHE_TTL_MS.
-- ============================================================

if isClient() then return end

FactionsZ = FactionsZ or {}
FactionsZ.Ranking = FactionsZ.Ranking or {}
local K = FactionsZ.Ranking

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

local function onlineSet()
    local set = {}
    local players = getOnlinePlayers and getOnlinePlayers() or nil
    if not players then return set end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then set[string.lower(tostring(p:getUsername() or ""))] = true end
    end
    return set
end

-- Raw metrics of every faction.
local function collect(roster)
    local d = FactionsZ.Tracker.data()
    local stamp = FactionsZ.Tracker.now()
    local online = onlineSet()
    local outposts, outpostsKnown = FactionsZ.Tracker.outpostSnapshot(roster)

    local rows = {}
    for _, entry in ipairs(roster.list) do
        local rec = d.factions[entry.key] or {}
        local row = {
            key = entry.key,
            name = entry.name,
            tag = entry.tag,
            owner = entry.owner,
            memberCount = #entry.members,
            onlineCount = 0,
            desc = rec.desc or "",
            recruiting = rec.recruiting == true,
            msg = rec.msg or "",
            style = FactionsZ.cleanStyle(rec.style, entry.key),
            createdTs = rec.createdTs,
            slots = FactionsZ.Vault and FactionsZ.Vault.capacity(entry) or nil,
            raw = { alive = 0, kills = 0, missions = 0 },
            outpost = { count = 0, levels = 0, npcs = 0, hours = tonumber(rec.outpostHours) or 0 },
        }
        for lower in pairs(entry.memberSet) do
            local isOnline = online[lower] == true
            if isOnline then row.onlineCount = row.onlineCount + 1 end
            local m = d.members[lower]
            if m and m.fkey == entry.key then
                local active = isOnline or (stamp - (m.seenTs or 0)) <= FactionsZ.INACTIVE_AFTER_S
                if active then row.raw.alive = row.raw.alive + math.max(0, (m.hours or 0) - (m.base or 0)) end
                row.raw.kills = row.raw.kills + (m.gainK or 0)
                row.raw.missions = row.raw.missions + (m.gainM or 0)
            end
        end
        local o = outposts[entry.key]
        if o then row.outpost.count, row.outpost.levels, row.outpost.npcs = o.count, o.levels, o.npcs end
        rows[#rows + 1] = row
    end
    return rows, outpostsKnown
end

local function best(rows, getter)
    local top = 0
    for _, row in ipairs(rows) do
        local v = getter(row)
        if v > top then top = v end
    end
    return top
end

-- Scores `rows` in place (row.fracs = per component 0..1, row.score = 0..1000).
function K.score(rows)
    -- "outpost": blend of its parts, each against the best faction in that part,
    -- then re-measured against the best blend so the top owner reads 1.0.
    local partGetters = {
        hours = function(r) return r.outpost.hours end,
        level = function(r) return r.outpost.levels end,
        npcs  = function(r) return r.outpost.npcs end,
    }
    local partBest, partWeight = {}, 0
    for _, part in ipairs(FactionsZ.OutpostParts) do
        partBest[part.id] = best(rows, partGetters[part.id])
        if partBest[part.id] > 0 then partWeight = partWeight + part.weight end
    end
    local blendBest = 0
    for _, row in ipairs(rows) do
        local blend = 0
        if partWeight > 0 then
            for _, part in ipairs(FactionsZ.OutpostParts) do
                local b = partBest[part.id]
                if b > 0 then blend = blend + (part.weight / partWeight) * (partGetters[part.id](row) / b) end
            end
        end
        row.outpostBlend = blend
        if blend > blendBest then blendBest = blend end
    end

    local getters = {
        alive    = function(r) return r.raw.alive end,
        missions = function(r) return r.raw.missions end,
        kills    = function(r) return r.raw.kills end,
        outpost  = function(r) return r.outpostBlend end,
    }

    local active, totalWeight = {}, 0
    for _, component in ipairs(FactionsZ.Components) do
        local top = best(rows, getters[component.id])
        if top > 0 then
            active[#active + 1] = { component = component, top = top, get = getters[component.id] }
            totalWeight = totalWeight + component.weight
        end
    end

    for _, row in ipairs(rows) do
        row.fracs = { alive = 0, outpost = 0, missions = 0, kills = 0 }
        local score = 0
        if totalWeight > 0 then
            for _, item in ipairs(active) do
                local frac = item.get(row) / item.top
                row.fracs[item.component.id] = frac
                score = score + (item.component.weight / totalWeight) * frac
            end
        end
        row.score = math.floor(score * FactionsZ.SCORE_SCALE + 0.5)
    end

    FactionsZ.sortRows(rows)
    for i, row in ipairs(rows) do row.pos = i end
    return rows
end

-- League points (0..1000, ABSOLUTE): every component against a fixed goal, capped
-- at 100%, weighted with the same weights as the ranking. No renormalisation:
-- a component that does not exist on this server simply earns nothing, it does
-- not inflate the others.
function K.leaguePoints(row)
    local goals = FactionsZ.League.goals
    local function frac(value, goal)
        if not goal or goal <= 0 then return 0 end
        return math.max(0, math.min(1, (tonumber(value) or 0) / goal))
    end
    local outpost = 0
    -- Level and NPC goals are per outpost slot: a server that lets one faction
    -- own several outposts scales them by the cap it set (ZonesRefugioZ sandbox
    -- options), and by 2 when it set no cap at all.
    local slots = 1
    pcall(function()
        local opts = ZonesRefugioZ.getOutpostSandboxOptions()
        if opts and opts.allowMultipleOutpostsPerFaction then
            local cap = math.floor(tonumber(opts.maxOutpostsPerFaction) or 0)
            slots = cap > 0 and cap or 2
        end
    end)
    local partGoal = { hours = goals.outpostHours, level = goals.outpostLevels * slots, npcs = goals.outpostNpcs * slots }
    local partValue = { hours = row.outpost.hours, level = row.outpost.levels, npcs = row.outpost.npcs }
    for _, part in ipairs(FactionsZ.OutpostParts) do
        outpost = outpost + part.weight * frac(partValue[part.id], partGoal[part.id])
    end
    local byComponent = {
        alive = frac(row.raw.alive, goals.alive),
        missions = frac(row.raw.missions, goals.missions),
        kills = frac(row.raw.kills, goals.kills),
        outpost = outpost,
    }
    local total = 0
    for _, component in ipairs(FactionsZ.Components) do
        total = total + component.weight * (byComponent[component.id] or 0)
    end
    return math.floor(total * FactionsZ.SCORE_SCALE + 0.5), byComponent
end

-- Sets row.lp / row.tier (1-based index) and keeps the held tier in the faction
-- record, so demotion has its margin. A change of tier is written to the history.
function K.applyLeague(rows)
    for _, row in ipairs(rows) do
        local lp = K.leaguePoints(row)
        local rec = FactionsZ.Tracker.factionRec(row.key)
        local held = rec and rec.tier or nil
        local tier = FactionsZ.resolveTier(held or 1, lp)
        if rec then
            if held and tier ~= held then
                FactionsZ.Tracker.addHistory(row.key, tier > held and "promoted" or "demoted",
                    FactionsZ.League.tiers[tier].id)
            end
            rec.tier = tier
        end
        row.lp, row.tier = lp, tier
    end
end

-- Value of an achievement metric for a scored row (see FactionsZ.Achievements).
local function achievementMetric(row, metric, total, stamp)
    if metric == "members" then return row.memberCount end
    if metric == "kills" then return row.raw.kills end
    if metric == "missions" then return row.raw.missions end
    if metric == "alive" then return row.raw.alive end
    if metric == "outposts" then return row.outpost.count end
    if metric == "outpostLevel" then
        return row.outpost.count > 0 and math.floor(row.outpost.levels / row.outpost.count) or 0
    end
    if metric == "npcs" then return row.outpost.npcs end
    if metric == "tier" then return row.tier or 1 end
    if metric == "ageDays" then return (stamp - (row.createdTs or stamp)) / 86400 end
    -- Being first only means something when there is somebody to beat.
    if metric == "top1" then return (row.pos == 1 and total >= 2) and 1 or 0 end
    return 0
end

-- Awards the badges a faction has just reached (kept forever). The FIRST time a
-- faction is evaluated everything it already earned is recorded silently, so
-- installing the mod on a running server does not flood anybody with notices.
function K.applyAchievements(rows)
    local stamp = FactionsZ.Tracker.now()
    for _, row in ipairs(rows) do
        local rec = FactionsZ.Tracker.factionRec(row.key)
        if rec then
            local first = rec.achv == nil
            rec.achv = rec.achv or {}
            local fresh = {}
            for _, a in ipairs(FactionsZ.Achievements) do
                if not rec.achv[a.id] and achievementMetric(row, a.metric, #rows, stamp) >= a.goal then
                    rec.achv[a.id] = stamp
                    if not first then fresh[#fresh + 1] = a.id end
                end
            end
            for _, id in ipairs(fresh) do FactionsZ.Tracker.addHistory(row.key, "achievement", id, true) end
            if #fresh > 0 and FactionsZ.Notify then FactionsZ.Notify.achievements(row.key, fresh) end
            local count = 0
            for _ in pairs(rec.achv) do count = count + 1 end
            row.achvCount = count
        end
    end
end

-- Progress inside the current tier toward the next one, 0..100 (100 at the top).
local function tierProgress(row)
    local tiers = FactionsZ.League.tiers
    local nextTier = tiers[row.tier + 1]
    if not nextTier then return 100, nil end
    local floor = tiers[row.tier].min
    local span = nextTier.min - floor
    local pct = span > 0 and math.floor((row.lp - floor) * 100 / span) or 0
    return math.max(0, math.min(99, pct)), nextTier.min
end

local cached = { at = -1e12, rows = nil, outpostsKnown = false }

function K.build(force)
    if not force and cached.rows and (nowMs() - cached.at) < (FactionsZ.CACHE_TTL_MS or 10000) then
        return cached.rows, cached.outpostsKnown
    end
    local roster = FactionsZ.Tracker.refresh(force)
    local rows, outpostsKnown = collect(roster)
    K.score(rows)
    K.applyLeague(rows)
    K.applyAchievements(rows)
    -- Season standings, season rollover and weekly goals (FactionsZ_35_Season.lua).
    if FactionsZ.Season then
        local ok, err = pcall(FactionsZ.Season.apply, rows)
        if not ok then print("[FactionsZ] ERRO na temporada: " .. tostring(err)) end
    end
    cached = { at = nowMs(), rows = rows, outpostsKnown = outpostsKnown }
    return rows, outpostsKnown
end

function K.invalidate()
    cached.at = -1e12
end

-- League changes and badges are noticed even when nobody opens the window: once
-- per in-game hour (~5 real minutes on this server) the ranking is rebuilt. One
-- pass over the factions, no per-player work.
if Events and Events.EveryHours and Events.EveryHours.Add then
    Events.EveryHours.Add(function()
        local ok, err = pcall(K.build, true)
        if not ok then print("[FactionsZ] ERRO ao recalcular o ranking: " .. tostring(err)) end
    end)
end

-- Card the client draws (no member lists: those come with RequestFaction).
function K.card(row)
    return {
        pos = row.pos, key = row.key, name = row.name, tag = row.tag, owner = row.owner,
        memberCount = row.memberCount, onlineCount = row.onlineCount,
        score = row.score, recruiting = row.recruiting,
        tier = row.tier, lp = row.lp, tierPct = (tierProgress(row)),
        style = row.style, achvCount = row.achvCount or 0,
        slots = row.slots, full = row.slots ~= nil and row.memberCount >= row.slots,
        fracs = {
            alive = math.floor(row.fracs.alive * 100 + 0.5),
            outpost = math.floor(row.fracs.outpost * 100 + 0.5),
            missions = math.floor(row.fracs.missions * 100 + 0.5),
            kills = math.floor(row.fracs.kills * 100 + 0.5),
        },
        outposts = row.outpost.count,
        seasonPos = row.seasonPos, seasonScore = row.seasonScore,
    }
end

function K.findRow(rows, key)
    for _, row in ipairs(rows) do
        if row.key == key then return row end
    end
    return nil
end

-- Season standings for the "Temporada" tab: the first SEASON_TOP factions by season position
-- (only the fields that tab draws).
local function seasonTop(rows)
    local list = {}
    for _, row in ipairs(rows) do
        if row.seasonPos and row.seasonPos <= (FactionsZ.SEASON_TOP or 5) then
            list[#list + 1] = {
                key = row.key, name = row.name, tag = row.tag, style = row.style, tier = row.tier,
                memberCount = row.memberCount, pos = row.seasonPos, score = row.seasonScore or 0,
            }
        end
    end
    table.sort(list, function(a, b) return a.pos < b.pos end)
    return list
end

-- Payload of "RequestRanking": cards (capped), and the requester's own card.
-- `filter` (optional, from the client's search box, see FactionsZ.cleanFilter) narrows the
-- cards BEFORE the cap, so a faction far down the list can still be found by name; the
-- podium always holds the real top 3.
function K.bundle(player, filter)
    local rows, outpostsKnown = K.build(false)
    local roster = FactionsZ.Roster.read()
    local username = tostring(player and player:getUsername() or "")
    local mine = FactionsZ.Roster.userFaction(username)

    local cards, matched = {}, 0
    local cap = FactionsZ.MAX_ROWS or 50
    for _, row in ipairs(rows) do
        if FactionsZ.matchFilter(row, filter) then
            matched = matched + 1
            if #cards < cap then cards[#cards + 1] = K.card(row) end
        end
    end
    local podium = {}
    for i = 1, math.min(3, #rows) do podium[i] = (filter == nil and cards[i]) or K.card(rows[i]) end

    local myCard = nil
    if mine then
        local row = K.findRow(rows, mine.key)
        if row then myCard = K.card(row) end
    end

    local weights = {}
    for _, c in ipairs(FactionsZ.Components) do weights[#weights + 1] = { id = c.id, weight = c.weight } end

    local isOwner = mine ~= nil and FactionsZ.Roster.isOwner(username, mine) or false
    local isOfficer = mine ~= nil and FactionsZ.Roster.isOfficer(username, mine) or false

    return {
        cards = cards,
        total = #rows,
        matched = matched,
        filtered = filter ~= nil,
        podium = podium,
        seasonTop = seasonTop(rows),
        mine = myCard,
        isOwner = isOwner,
        isOfficer = isOfficer,
        canManage = isOwner or isOfficer,
        outpostsKnown = outpostsKnown,
        weights = weights,
        season = FactionsZ.Season and FactionsZ.Season.info() or nil,
        isAdmin = FactionsZ.Season and FactionsZ.Season.isAdmin(player) or false,
        prizes = FactionsZ.Season and FactionsZ.Season.pendingCount(string.lower(username)) or 0,
        -- what is waiting (money, bank or not, items) for the claim card of the Season tab
        prizeInfo = FactionsZ.Season and FactionsZ.Season.pendingSummary and FactionsZ.Season.pendingSummary(string.lower(username)) or nil,
    }
end

-- Share of each member in what the faction has done (0..100). It uses the same
-- components as the ranking (hours alive, missions, zombies) with their weights,
-- each as the member's fraction of the faction total; components the faction has
-- nothing of are left out and the weights are shared out.
local function applyContribution(members)
    local totals = { alive = 0, missions = 0, kills = 0 }
    for _, m in ipairs(members) do
        totals.alive = totals.alive + m.hours
        totals.missions = totals.missions + m.missions
        totals.kills = totals.kills + m.kills
    end
    local parts, weight = {}, 0
    for _, id in ipairs({ "alive", "missions", "kills" }) do
        local component = FactionsZ.getComponent(id)
        if component and totals[id] > 0 then
            parts[#parts + 1] = { id = id, weight = component.weight }
            weight = weight + component.weight
        end
    end
    local top, topIndex = 0, nil
    for i, m in ipairs(members) do
        local share = 0
        if weight > 0 then
            local key = { alive = m.hours, missions = m.missions, kills = m.kills }
            for _, p in ipairs(parts) do share = share + (p.weight / weight) * (key[p.id] / totals[p.id]) end
        end
        m.contrib = math.floor(share * 100 + 0.5)
        if m.contrib > top then top, topIndex = m.contrib, i end
    end
    -- The standout of the faction (only when there is somebody to stand out from).
    if topIndex and #members >= 2 then members[topIndex].top = true end
end
K.applyContribution = applyContribution

-- Payload of "RequestFaction": everything about one faction.
function K.detail(player, key)
    local rows = K.build(false)
    local row = K.findRow(rows, key)
    if not row then return nil end
    local roster = FactionsZ.Roster.read()
    local entry = roster.byKey[key]
    local d = FactionsZ.Tracker.data()
    local online = onlineSet()
    local stamp = FactionsZ.Tracker.now()

    local frec = d.factions[key] or {}
    local officers = frec.officers or {}

    local members = {}
    if entry then
        for _, name in ipairs(entry.members) do
            local lower = string.lower(name)
            local m = d.members[lower]
            members[#members + 1] = {
                name = name,
                owner = lower == entry.ownerLower,
                officer = lower ~= entry.ownerLower and officers[lower] == true,
                online = online[lower] == true,
                hours = m and math.floor(math.max(0, (m.hours or 0) - (m.base or 0))) or 0,
                kills = m and (m.gainK or 0) or 0,
                missions = m and (m.gainM or 0) or 0,
                inactive = m ~= nil and online[lower] ~= true
                    and (stamp - (m.seenTs or 0)) > FactionsZ.INACTIVE_AFTER_S or false,
                week = m and (m.wk or 0) or 0,
                weekDone = m ~= nil and m.wkDone == true or false,
                days = m and math.floor((stamp - (m.joinedTs or stamp)) / 86400) or 0,
            }
        end
        applyContribution(members)
        table.sort(members, function(a, b)
            if a.owner ~= b.owner then return a.owner end
            if a.officer ~= b.officer then return a.officer end
            if a.contrib ~= b.contrib then return a.contrib > b.contrib end
            if a.hours ~= b.hours then return a.hours > b.hours end
            return a.name:lower() < b.name:lower()
        end)
    end

    local username = tostring(player and player:getUsername() or "")
    local mine = FactionsZ.Roster.userFaction(username)
    local isMine = mine ~= nil and mine.key == key

    local history = nil
    if isMine then
        history = {}
        local list = d.history[key] or {}
        for i = #list, 1, -1 do
            history[#history + 1] = { ts = list[i].ts, kind = list[i].kind, who = list[i].who }
            if #history >= 12 then break end
        end
    end

    -- Earned badges, oldest first (the client knows the full list to show the rest dimmed).
    local achv = {}
    for _, a in ipairs(FactionsZ.Achievements) do
        local ts = frec.achv and frec.achv[a.id]
        if ts then achv[#achv + 1] = { id = a.id, ts = ts } end
    end
    table.sort(achv, function(x, y) return x.ts < y.ts end)

    -- Season standing of this faction, its trophies and its weekly goal.
    local season = FactionsZ.Season and FactionsZ.Season.info() or nil
    if season then season.pos, season.score = row.seasonPos, row.seasonScore end
    local trophies = {}
    for _, t in ipairs(frec.trophies or {}) do trophies[#trophies + 1] = { n = t.n, pos = t.pos } end
    local goal = (entry and FactionsZ.Season) and FactionsZ.Season.goalInfo(entry, string.lower(username)) or nil

    return {
        card = K.card(row),
        season = season,
        trophies = trophies,
        goal = goal,
        achv = achv,
        nextMin = select(2, tierProgress(row)),
        desc = row.desc, msg = row.msg, recruiting = row.recruiting,
        raw = {
            alive = math.floor(row.raw.alive), kills = row.raw.kills, missions = row.raw.missions,
        },
        outpost = {
            count = row.outpost.count, levels = row.outpost.levels, npcs = row.outpost.npcs,
            hours = math.floor(row.outpost.hours),
        },
        members = members,
        history = history,
        isMine = isMine,
        isOwner = isMine and FactionsZ.Roster.isOwner(username, mine) or false,
        isOfficer = isMine and FactionsZ.Roster.isOfficer(username, mine) or false,
        maxOfficers = FactionsZ.MAX_OFFICERS,
    }
end
