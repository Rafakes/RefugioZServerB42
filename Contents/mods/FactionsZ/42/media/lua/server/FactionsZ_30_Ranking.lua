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

local cached = { at = -1e12, rows = nil, outpostsKnown = false }

function K.build(force)
    if not force and cached.rows and (nowMs() - cached.at) < (FactionsZ.CACHE_TTL_MS or 10000) then
        return cached.rows, cached.outpostsKnown
    end
    local roster = FactionsZ.Tracker.refresh(force)
    local rows, outpostsKnown = collect(roster)
    K.score(rows)
    cached = { at = nowMs(), rows = rows, outpostsKnown = outpostsKnown }
    return rows, outpostsKnown
end

function K.invalidate()
    cached.at = -1e12
end

-- Card the client draws (no member lists: those come with RequestFaction).
function K.card(row)
    return {
        pos = row.pos, key = row.key, name = row.name, tag = row.tag, owner = row.owner,
        memberCount = row.memberCount, onlineCount = row.onlineCount,
        score = row.score, recruiting = row.recruiting,
        fracs = {
            alive = math.floor(row.fracs.alive * 100 + 0.5),
            outpost = math.floor(row.fracs.outpost * 100 + 0.5),
            missions = math.floor(row.fracs.missions * 100 + 0.5),
            kills = math.floor(row.fracs.kills * 100 + 0.5),
        },
        outposts = row.outpost.count,
    }
end

function K.findRow(rows, key)
    for _, row in ipairs(rows) do
        if row.key == key then return row end
    end
    return nil
end

-- Payload of "RequestRanking": cards (capped), and the requester's own card.
function K.bundle(player)
    local rows, outpostsKnown = K.build(false)
    local roster = FactionsZ.Roster.read()
    local username = tostring(player and player:getUsername() or "")
    local mine = FactionsZ.Roster.userFaction(username)

    local cards = {}
    local limit = math.min(#rows, FactionsZ.MAX_ROWS or 50)
    for i = 1, limit do cards[i] = K.card(rows[i]) end

    local myCard = nil
    if mine then
        local row = K.findRow(rows, mine.key)
        if row then myCard = K.card(row) end
    end

    local weights = {}
    for _, c in ipairs(FactionsZ.Components) do weights[#weights + 1] = { id = c.id, weight = c.weight } end

    return {
        cards = cards,
        total = #rows,
        mine = myCard,
        isOwner = mine ~= nil and FactionsZ.Roster.isOwner(username, mine) or false,
        outpostsKnown = outpostsKnown,
        weights = weights,
    }
end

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

    local members = {}
    if entry then
        for _, name in ipairs(entry.members) do
            local lower = string.lower(name)
            local m = d.members[lower]
            members[#members + 1] = {
                name = name,
                owner = lower == entry.ownerLower,
                online = online[lower] == true,
                hours = m and math.floor(math.max(0, (m.hours or 0) - (m.base or 0))) or 0,
                kills = m and (m.gainK or 0) or 0,
                missions = m and (m.gainM or 0) or 0,
                inactive = m ~= nil and online[lower] ~= true
                    and (stamp - (m.seenTs or 0)) > FactionsZ.INACTIVE_AFTER_S or false,
            }
        end
        table.sort(members, function(a, b)
            if a.owner ~= b.owner then return a.owner end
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

    return {
        card = K.card(row),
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
    }
end
