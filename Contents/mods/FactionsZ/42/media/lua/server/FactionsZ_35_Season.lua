-- ============================================================
-- FactionsZ_35_Season.lua - Seasons, prizes and weekly goals (server)
-- Mod: Factions Z | Build 42
--
-- SEASONS (length in real days from the sandbox, FactionsZ.sandbox()):
--   The season ranking uses only what happened INSIDE the season: the per-member
--   counters `s` (zombies, missions, hours alive) and the faction's `sOutpost`
--   (outpost hours), scored with the very same rules as the main ranking
--   (Ranking.score). The main ranking, leagues and badges are never touched.
--   When the season ends the top factions get a trophy and every member who has
--   been in the faction for at least SeasonMinMemberDays gets the prize of that
--   place, queued in d.prizes[user] until the player claims it ("ClaimPrizes").
--   Then the season counters restart.
--
-- WEEKLY GOALS:
--   The owner or an officer sets a zombie goal (FactionsZ.GOAL_OPTIONS) that every
--   member tries to reach in 7 real days. Progress is the member counter `wk`
--   (kept by Tracker.sampleMember); the week restarts every 7 days from the moment
--   the goal was set.
--
-- Everything runs from Season.apply(), which Ranking.build() calls after scoring
-- (once per in-game hour even when nobody has the window open). No per-player,
-- per-tick or per-kill work.
-- ============================================================

if isClient() then return end

FactionsZ = FactionsZ or {}
FactionsZ.Season = FactionsZ.Season or {}
local S = FactionsZ.Season

local DAY_S = 86400

local function T() return FactionsZ.Tracker end

local function lowerName(name)
    return string.lower(tostring(name or ""))
end

-- ------------------------------------------------------------
-- Season info and standings
-- ------------------------------------------------------------

-- Public state of the season (nil when seasons are off).
function S.info()
    local opt = FactionsZ.sandbox()
    if opt.seasonDays <= 0 then return nil end
    local d = T().data()
    local now = T().now()
    local season = d.season
    local startTs = season and season.startTs or now
    local endsTs = startTs + opt.seasonDays * DAY_S
    local last = d.seasonLog and d.seasonLog[#d.seasonLog] or nil
    return {
        n = season and season.n or 1,
        leftS = math.max(0, endsTs - now),
        minDays = opt.minMemberDays,
        top = opt.topFactions,
        lastN = last and last.n or nil,
        lastWinner = last and last.winners and last.winners[1] and last.winners[1].name or nil,
    }
end

-- Scores every faction on its season counters. Returns the scored copies (sorted)
-- and a key -> copy map.
function S.standings(rows)
    local d = T().data()
    local sums = {}
    for _, m in pairs(d.members) do
        if m.s and m.fkey then
            local a = sums[m.fkey]
            if not a then a = { alive = 0, kills = 0, missions = 0 }; sums[m.fkey] = a end
            a.alive = a.alive + (m.s.h or 0)
            a.kills = a.kills + (m.s.k or 0)
            a.missions = a.missions + (m.s.m or 0)
        end
    end
    local copy = {}
    for _, row in ipairs(rows) do
        local rec = d.factions[row.key] or {}
        copy[#copy + 1] = {
            key = row.key, name = row.name, memberCount = row.memberCount,
            raw = sums[row.key] or { alive = 0, kills = 0, missions = 0 },
            outpost = {
                count = row.outpost.count, levels = row.outpost.levels, npcs = row.outpost.npcs,
                hours = tonumber(rec.sOutpost) or 0,
            },
        }
    end
    FactionsZ.Ranking.score(copy)
    local byKey = {}
    for _, c in ipairs(copy) do byKey[c.key] = c end
    return copy, byKey
end

-- ------------------------------------------------------------
-- Prizes
-- ------------------------------------------------------------

local function queuePrize(d, lower, prize)
    local list = d.prizes[lower]
    if not list then list = {}; d.prizes[lower] = list end
    list[#list + 1] = prize
    while #list > FactionsZ.PRIZES_MAX do table.remove(list, 1) end
end

function S.pendingCount(lower)
    local list = T().data().prizes[lower]
    return list and #list or 0
end

local function transmitAdd(inventory, item)
    if sendAddItemToContainer then pcall(sendAddItemToContainer, inventory, item) end
end

-- Hands every pending prize of `player` over. Returns how many prizes were claimed.
function S.claim(player)
    local lower = lowerName(player and player:getUsername())
    local d = T().data()
    local list = d.prizes[lower]
    if not list or #list == 0 then return 0 end
    local inventory = player:getInventory()
    if not inventory then return 0 end
    for _, prize in ipairs(list) do
        for _, entry in ipairs(FactionsZ.parseItems(prize.items)) do
            for _ = 1, entry.amount do
                local ok, item = pcall(function() return inventory:AddItem(entry.item) end)
                if ok and item then
                    transmitAdd(inventory, item)
                else
                    print("[FactionsZ] AVISO: item de premio invalido ou nao entregue: " .. tostring(entry.item))
                    break
                end
            end
        end
    end
    local count = #list
    d.prizes[lower] = nil
    return count
end

-- ------------------------------------------------------------
-- End of season
-- ------------------------------------------------------------

local function finalize(sorted, opt, now)
    local d = T().data()
    local season = d.season
    local roster = FactionsZ.Roster.read()
    local winners = {}

    for i = 1, math.min(opt.topFactions, #sorted) do
        local c = sorted[i]
        if (c.score or 0) > 0 then
            local entry = roster.byKey[c.key]
            local rec = T().factionRec(c.key)
            if rec then
                rec.trophies = rec.trophies or {}
                rec.trophies[#rec.trophies + 1] = { n = season.n, pos = c.pos, ts = now }
                while #rec.trophies > 20 do table.remove(rec.trophies, 1) end
            end
            winners[#winners + 1] = { key = c.key, name = c.name, pos = c.pos }
            T().addHistory(c.key, "season", season.n .. ":" .. c.pos)

            if entry then
                local items = opt.prizes[math.min(c.pos, #opt.prizes)] or ""
                for _, name in ipairs(entry.members) do
                    local lower = lowerName(name)
                    local m = d.members[lower]
                    local days = m and ((now - (m.joinedTs or now)) / DAY_S) or 0
                    if m and m.fkey == c.key and days >= opt.minMemberDays and items ~= "" then
                        queuePrize(d, lower, { n = season.n, pos = c.pos, items = items, ts = now })
                        local online = FactionsZ.Roster.findOnline(lower)
                        if online and FactionsZ.Notify then
                            FactionsZ.Notify.toPlayer(online, { kind = "prize", who = tostring(c.pos) })
                        end
                    end
                end
            end
        end
    end

    d.seasonLog = d.seasonLog or {}
    d.seasonLog[#d.seasonLog + 1] = { n = season.n, ts = now, winners = winners }
    while #d.seasonLog > 5 do table.remove(d.seasonLog, 1) end

    -- New season: counters restart, nothing else does.
    for _, m in pairs(d.members) do m.s = { k = 0, m = 0, h = 0 } end
    for _, rec in pairs(d.factions) do rec.sOutpost = 0 end
    d.season = { n = season.n + 1, startTs = now }
    print("[FactionsZ] Temporada " .. season.n .. " encerrada (" .. #winners .. " facao(oes) premiada(s)).")
end

-- ------------------------------------------------------------
-- Weekly goals
-- ------------------------------------------------------------

local function memberRecs(entry)
    local d = T().data()
    local list = {}
    for _, name in ipairs(entry and entry.members or {}) do
        local m = d.members[lowerName(name)]
        if m then list[#list + 1] = m end
    end
    return list
end

-- Sets (target > 0) or clears (target = 0) the weekly goal of `entry`.
function S.setGoal(entry, target, byName)
    local rec = T().factionRec(entry.key, entry)
    if not rec then return false end
    target = math.floor(tonumber(target) or 0)
    local now = T().now()
    if target <= 0 then
        if rec.goal then
            rec.goal = nil
            for _, m in ipairs(memberRecs(entry)) do m.wkDone = nil end
            T().addHistory(entry.key, "goal_off", byName)
        end
        return true
    end
    if not FactionsZ.isGoalOption(target) then return false end
    if not rec.goal then
        -- A fresh week for everybody.
        rec.goal = { kills = target, weekTs = now }
        for _, m in ipairs(memberRecs(entry)) do m.wk = 0; m.wkDone = nil end
    elseif rec.goal.kills ~= target then
        -- Same week, new target: progress is kept and the flags are re-judged.
        rec.goal.kills = target
        for _, m in ipairs(memberRecs(entry)) do m.wkDone = ((m.wk or 0) >= target) or nil end
    else
        return true
    end
    T().addHistory(entry.key, "goal_set", tostring(target))
    return true
end

-- A member just reached the goal (called from Tracker.sampleMember).
function S.onGoalDone(memberRec, player, goal)
    if not memberRec.fkey then return end
    T().addHistory(memberRec.fkey, "goal_done", memberRec.name)
    if FactionsZ.Notify then
        FactionsZ.Notify.toPlayer(player, { kind = "goal_self", who = tostring(goal.kills) })
    end
end

-- Closes every week that has passed: history entry with how many made it, and a
-- clean slate for the members.
local function rolloverWeeks(now)
    local d = T().data()
    local roster = FactionsZ.Roster.read()
    for key, rec in pairs(d.factions) do
        local goal = rec.goal
        if goal and now >= (goal.weekTs or now) + FactionsZ.WEEK_S then
            local done, total = 0, 0
            for _, m in ipairs(memberRecs(roster.byKey[key])) do
                total = total + 1
                if (m.wk or 0) >= goal.kills then done = done + 1 end
                m.wk = 0
                m.wkDone = nil
            end
            local weeks = math.floor((now - goal.weekTs) / FactionsZ.WEEK_S)
            goal.weekTs = goal.weekTs + weeks * FactionsZ.WEEK_S
            if total > 0 then T().addHistory(key, "week_end", done .. "/" .. total) end
        end
    end
end

-- Goal data of a faction for the detail window: target, time left, how many
-- reached it and the progress of `viewerLower` (nil if not a member).
function S.goalInfo(entry, viewerLower)
    local rec = T().factionRec(entry.key)
    local goal = rec and rec.goal
    if not goal then return nil end
    local done, total = 0, 0
    local mine = nil
    for _, name in ipairs(entry.members) do
        local lower = lowerName(name)
        local m = T().data().members[lower]
        if m then
            total = total + 1
            if (m.wk or 0) >= goal.kills then done = done + 1 end
            if lower == viewerLower then mine = m.wk or 0 end
        end
    end
    return {
        kills = goal.kills,
        leftS = math.max(0, (goal.weekTs or 0) + FactionsZ.WEEK_S - T().now()),
        done = done, total = total, mine = mine,
    }
end

-- ------------------------------------------------------------
-- Entry point (called by Ranking.build after every scoring pass)
-- ------------------------------------------------------------

function S.apply(rows)
    local now = T().now()
    rolloverWeeks(now)

    local opt = FactionsZ.sandbox()
    if opt.seasonDays <= 0 then
        for _, row in ipairs(rows) do row.seasonPos, row.seasonScore = nil, nil end
        return
    end

    local d = T().data()
    if not d.season then d.season = { n = 1, startTs = now } end

    local sorted, byKey = S.standings(rows)
    for _, row in ipairs(rows) do
        local c = byKey[row.key]
        row.seasonPos, row.seasonScore = c.pos, c.score
    end

    if now >= d.season.startTs + opt.seasonDays * DAY_S then
        finalize(sorted, opt, now)
        -- The rows in hand were scored on the old season: show the fresh start.
        for i, row in ipairs(rows) do row.seasonPos, row.seasonScore = i, 0 end
    end
end

print("[FactionsZ] FactionsZ_35_Season.lua carregado.")
