-- ============================================================
-- FactionsZ_35_Season.lua - Seasons, prizes and weekly goals (server)
-- Mod: Factions Z | Build 42
--
-- SEASONS (length in real days from the sandbox, FactionsZ.sandbox(), unless an admin
--   saved a custom setup in the "Admin" tab: d.seasonCfg overrides the sandbox, see S.options):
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

-- Season options in force: the sandbox values, overridden field by field by what an
-- admin saved in the Admin tab (d.seasonCfg = { days, minDays, top, p1, p2, p3 }).
function S.options()
    local opt = FactionsZ.sandbox()
    local cfg = T().data().seasonCfg
    if cfg then
        if cfg.days ~= nil then opt.seasonDays = cfg.days end
        if cfg.minDays ~= nil then opt.minMemberDays = cfg.minDays end
        if cfg.top ~= nil then opt.topFactions = cfg.top end
        for i = 1, 3 do
            if cfg["p" .. i] ~= nil then opt.prizes[i] = cfg["p" .. i] end
        end
    end
    return opt
end

-- Public state of the season (nil when seasons are off).
function S.info()
    local opt = S.options()
    if opt.seasonDays <= 0 then return nil end
    local d = T().data()
    local now = T().now()
    local season = d.season
    local startTs = season and season.startTs or now
    local endsTs = startTs + opt.seasonDays * DAY_S
    local last = d.seasonLog and d.seasonLog[#d.seasonLog] or nil
    -- Prize of each paid place (item text, "Modulo.Item:qtd,..."; "" = nothing in that place)
    -- and the champions of the last seasons, newest first: the "Temporada" tab shows both.
    local prizes = {}
    for i = 1, opt.topFactions do prizes[i] = opt.prizes[math.min(i, #opt.prizes)] or "" end
    local log = {}
    for i = #(d.seasonLog or {}), 1, -1 do
        local entry = d.seasonLog[i]
        local winners = {}
        for _, w in ipairs(entry.winners or {}) do winners[#winners + 1] = { name = w.name, pos = w.pos } end
        log[#log + 1] = { n = entry.n, ts = entry.ts, winners = winners }
    end
    return {
        n = season and season.n or 1,
        leftS = math.max(0, endsTs - now),
        days = opt.seasonDays,
        minDays = opt.minMemberDays,
        top = opt.topFactions,
        prizes = prizes,
        bank = S.bankOn(),          -- money of a prize goes to the bank account when claimed
        log = log,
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

-- ---- bank account (Survivor Shop) ---------------------------------------------------
-- The economy mod exposes SurvivorShop.ServerBridge (the same bridge ZonesRefugioZ uses
-- for fuel). With it and PrizesToBank on, the MONEY of a prize is credited to the
-- player's bank account (with a statement entry) instead of coming as bills.

local function bankBridge()
    local bridge = SurvivorShop and SurvivorShop.ServerBridge or nil
    if not (bridge and bridge.creditBalanceForKey and SurvivorShop.getAccountKey) then return nil end
    return bridge
end

-- Does a claim right now pay money into the bank? (Also tells the client what to show.)
function S.bankOn()
    return FactionsZ.sandbox().prizesToBank == true and bankBridge() ~= nil
end

-- Money and items of one queued prize: season prizes carry an item text, weekly
-- contribution prizes carry `cash`. -> money, items
local function prizeParts(prize)
    local money, items = FactionsZ.splitPrize(prize.items)
    return money + math.max(0, math.floor(tonumber(prize.cash) or 0)), items
end

-- Statement line of a prize in the bank (plain ASCII: the bank shows it as it is).
local function ledgerNote(prize)
    if prize.kind == "weekly" then
        return "Premio semanal da faccao " .. tostring(prize.fname or "") .. " (" .. tostring(prize.pos or 1) .. "o lugar)"
    end
    return "Premio da temporada " .. tostring(prize.n or "?") .. " (" .. tostring(prize.pos or 1) .. "o lugar)"
end

-- What `lower` has waiting, for the window: how many prizes, the money (and whether it goes
-- to the bank) and the items added up by type.
function S.pendingSummary(lower)
    local list = T().data().prizes[lower]
    if not list or #list == 0 then return nil end
    local money, byItem, items = 0, {}, {}
    for _, prize in ipairs(list) do
        local m, its = prizeParts(prize)
        money = money + m
        for _, e in ipairs(its) do
            local row = byItem[e.item]
            if not row then row = { item = e.item, amount = 0 }; byItem[e.item] = row; items[#items + 1] = row end
            row.amount = row.amount + e.amount
        end
    end
    return { count = #list, money = money, bank = S.bankOn(), items = items }
end

-- Credits `amount` to the player's bank account. true when the bank took it.
local function creditBank(player, amount, note)
    local bridge = bankBridge()
    if not bridge then return false end
    local ok, key = pcall(SurvivorShop.getAccountKey, player)
    if not ok or not key or key == "" then return false end
    if bridge.registerPlayerAccount then pcall(bridge.registerPlayerAccount, player) end
    local okCredit, result = pcall(bridge.creditBalanceForKey, key, amount)
    if not okCredit or result == nil then return false end
    if bridge.addLedgerEntryForKey then
        pcall(bridge.addLedgerEntryForKey, key, { kind = "transfer_in", amount = amount, otherName = "Faccoes", note = note })
    end
    return true, key
end

-- Hands every pending prize of `player` over: money to the bank (when on) or as bills,
-- items to the inventory. -> prizes claimed, money banked, money handed as bills
function S.claim(player)
    local lower = lowerName(player and player:getUsername())
    local d = T().data()
    local list = d.prizes[lower]
    if not list or #list == 0 then return 0, 0, 0 end
    local inventory = player:getInventory()
    if not inventory then return 0, 0, 0 end
    local toBank = S.bankOn()
    local banked, cash, bankKey = 0, 0, nil
    for _, prize in ipairs(list) do
        local money, items = prizeParts(prize)
        if money > 0 then
            local done, key = false, nil
            if toBank then done, key = creditBank(player, money, ledgerNote(prize)) end
            if done then
                banked = banked + money
                bankKey = key
            elseif FactionsZ.Vault then
                -- No bank (or it refused): the money comes as the server's bills, as before.
                FactionsZ.Vault.giveCash(player, money)
                cash = cash + money
            end
        end
        for _, entry in ipairs(items) do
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
    -- Refresh the bank window/balance of the player if it is open.
    local bridge = bankKey and bankBridge()
    if bridge and bridge.notifyBankAccount then pcall(bridge.notifyBankAccount, bankKey) end
    if banked > 0 then
        print("[FactionsZ] " .. tostring(lower) .. " resgatou " .. count .. " premio(s): " .. banked .. " na conta do banco.")
    end
    return count, banked, cash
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
-- Admin: season setup edited in the game (the "Admin" tab)
-- ------------------------------------------------------------

-- Server-side gate of every admin command: the client only decides whether the tab is
-- drawn. A modified client sending the commands anyway is stopped here.
function S.isAdmin(player)
    if not player then return false end
    local ok, level = pcall(function() return player:getAccessLevel() end)
    return ok and FactionsZ.isAdminLevel(level) or false
end

-- Does this item exist in the game? true when the script manager cannot tell.
local function itemExists(fullType)
    if not getScriptManager then return true end
    local ok, found = pcall(function() return getScriptManager():FindItem(fullType) end)
    if not ok then return true end
    return found ~= nil
end

-- "Base.Money:500,Base.Bandage:5" -> cleaned text, or nil + the reason ("format" / item name).
local function cleanPrize(text)
    text = FactionsZ.clipText(text, 200)
    if text == "" then return "" end
    local items = FactionsZ.parseItems(text)
    if #items == 0 then return nil, text end
    for _, entry in ipairs(items) do
        if not itemExists(entry.item) then return nil, entry.item end
    end
    return text
end

local function clampInt(value, lo, hi)
    local n = math.floor(tonumber(value) or lo)
    return math.max(lo, math.min(hi, n))
end

-- What the Admin tab shows: the values in force, what the sandbox says, and the season.
function S.adminInfo()
    local opt = S.options()
    local base = FactionsZ.sandbox()
    return {
        days = opt.seasonDays, minDays = opt.minMemberDays, top = opt.topFactions,
        prizes = { opt.prizes[1], opt.prizes[2], opt.prizes[3] },
        custom = T().data().seasonCfg ~= nil,
        sandbox = { days = base.seasonDays, minDays = base.minMemberDays, top = base.topFactions },
        season = S.info(),
    }
end

-- Saves the setup. -> ok, code, extra
function S.setConfig(args)
    local cfg = {
        days = clampInt(args.days, 0, 365),
        minDays = clampInt(args.minDays, 0, 365),
        top = clampInt(args.top, 1, 3),
    }
    for i = 1, 3 do
        local text, bad = cleanPrize(args["p" .. i])
        if not text then return false, "bad_prize", { who = bad, hours = i } end
        cfg["p" .. i] = text
    end
    T().data().seasonCfg = cfg
    return true, "season_cfg_saved"
end

-- Back to what the sandbox says.
function S.resetConfig()
    T().data().seasonCfg = nil
    return true, "season_cfg_reset"
end

-- Ends the running season right now (the next ranking pass pays the prizes and starts the next one).
function S.endNow()
    local opt = S.options()
    if opt.seasonDays <= 0 then return false, "season_off" end
    local d = T().data()
    local now = T().now()
    d.season = d.season or { n = 1, startTs = now }
    d.season.startTs = now - opt.seasonDays * DAY_S
    if FactionsZ.Ranking and FactionsZ.Ranking.build then FactionsZ.Ranking.build(true) end
    return true, "season_ended_now"
end

-- ------------------------------------------------------------
-- Entry point (called by Ranking.build after every scoring pass)
-- ------------------------------------------------------------

function S.apply(rows)
    local now = T().now()
    rolloverWeeks(now)
    if FactionsZ.Vault and FactionsZ.Vault.settleDue then
        local ok, err = pcall(FactionsZ.Vault.settleDue, now)
        if not ok then print("[FactionsZ] ERRO na premiacao semanal: " .. tostring(err)) end
    end

    local opt = S.options()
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
