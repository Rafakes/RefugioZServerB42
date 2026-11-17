-- ============================================================
-- FactionsZ_38_Vault.lua - Faction vault and member slots (server)
-- Mod: Factions Z | Build 42
--
-- VAULT: any member deposits physical cash from their inventory (the items and
--   their values come from the sandbox, FactionsZ.sandbox().currency, e.g.
--   Base.Money = 1 and Base.MoneyBundle = 100). The money belongs to the faction
--   (rec.vault) and has ONE use: buying member slots. Nothing can be withdrawn.
--
-- SLOTS: a faction holds BaseSlots members at the start (3). Each upgrade costs
--   SlotUpgradeCost and adds one slot, up to MaxSlots. A faction that already had
--   more members than BaseSlots when the mod arrived keeps them (Tracker.reconcile
--   starts its capacity at its size). From SlotDoubleAfter slots on, each new slot
--   costs double (FactionsZ.slotPrice). SlotLimit = false turns the limit off.
--
-- The limit is enforced in every recruitment path of this mod (join request, mail
-- invite, approval, the owner's native invite). The engine's own faction screen
-- cannot be intercepted from Lua on the server, so the client also guards
-- sendFactionInvite (see FactionsZ_Client.lua).
-- ============================================================

if isClient() then return end

FactionsZ = FactionsZ or {}
FactionsZ.Vault = FactionsZ.Vault or {}
local V = FactionsZ.Vault

local function T() return FactionsZ.Tracker end

local function lowerName(name)
    return string.lower(tostring(name or ""))
end

-- ------------------------------------------------------------
-- Capacity
-- ------------------------------------------------------------

-- Members `entry` can hold right now; nil when the limit is off.
function V.capacity(entry)
    local opt = FactionsZ.sandbox()
    if not opt.slotLimit then return nil end
    local rec = entry and T().factionRec(entry.key) or nil
    local cap = (rec and rec.slots) or math.max(opt.baseSlots, entry and #entry.members or 0)
    return math.max(cap, opt.baseSlots)
end

function V.hasRoom(entry)
    local cap = V.capacity(entry)
    return cap == nil or #entry.members < cap
end

-- ------------------------------------------------------------
-- Cash in the inventory
-- ------------------------------------------------------------

local function itemsOf(inventory, fullType)
    local ok, list = pcall(function() return inventory:getAllTypeRecurse(fullType) end)
    local out = {}
    if ok and list then
        for i = 0, list:size() - 1 do out[#out + 1] = list:get(i) end
    end
    return out
end

-- Pools of currency items, smallest value first, and the total they are worth.
local function pools(player, opt)
    local inventory = player and player:getInventory()
    local list, total = {}, 0
    if not inventory then return list, 0, nil end
    for _, c in ipairs(opt.currency) do
        local items = itemsOf(inventory, c.item)
        list[#list + 1] = { c = c, items = items }
        total = total + #items * c.value
    end
    return list, total, inventory
end

-- Money the player carries (server-side count; it is what a deposit can use).
function V.cash(player)
    local _, total = pools(player, FactionsZ.sandbox())
    return total
end

local function removeItem(inventory, item)
    local ok = pcall(function()
        local container = item:getContainer() or inventory
        container:Remove(item)
        if sendRemoveItemFromContainer then sendRemoveItemFromContainer(container, item) end
    end)
    return ok
end

-- Takes `amount` from the player: smallest notes first, then larger ones, giving the
-- change back in the smallest denomination. Returns the value the vault receives.
local function takeCash(player, amount, opt)
    local list, total, inventory = pools(player, opt)
    if not inventory or total < amount then return nil end

    local taken = 0
    for _, pool in ipairs(list) do
        local need = amount - taken
        if need <= 0 then break end
        local use = math.min(#pool.items, math.ceil(need / pool.c.value))
        for i = 1, use do
            if removeItem(inventory, pool.items[i]) then taken = taken + pool.c.value end
        end
    end
    if taken <= 0 then return nil end

    -- Change for the overshoot (a bundle paid a smaller deposit).
    local smallest = opt.currency[1]
    local change = math.floor(math.max(0, taken - amount) / smallest.value)
    local given = 0
    for _ = 1, change do
        local ok, item = pcall(function() return inventory:AddItem(smallest.item) end)
        if ok and item then
            if sendAddItemToContainer then pcall(sendAddItemToContainer, inventory, item) end
            given = given + 1
        else
            break
        end
    end
    return taken - given * smallest.value
end

-- ------------------------------------------------------------
-- Actions
-- ------------------------------------------------------------

local function factionOf(player)
    return FactionsZ.Roster.userFaction(tostring(player and player:getUsername() or ""))
end

-- A member puts money into the vault. -> ok, code, extra
function V.deposit(player, amount)
    local entry = factionOf(player)
    if not entry then return false, "no_faction" end
    amount = math.floor(tonumber(amount) or 0)
    if amount < 1 or amount > FactionsZ.DEPOSIT_MAX then return false, "bad_amount" end

    local opt = FactionsZ.sandbox()
    local credited = takeCash(player, amount, opt)
    if not credited then return false, "not_enough_money" end

    local rec = T().factionRec(entry.key, entry)
    rec.vault = (rec.vault or 0) + credited
    rec.donors = rec.donors or {}
    local name = tostring(player:getUsername() or "")
    local lower = lowerName(name)
    local donor = rec.donors[lower]
    if not donor then donor = { n = name, t = 0 }; rec.donors[lower] = donor end
    donor.t = donor.t + credited
    T().addHistory(entry.key, "deposit", name .. ":" .. credited)
    return true, "deposited", { who = credited }
end

-- A member buys one more slot with the vault's money. -> ok, code, extra
function V.buySlot(player)
    local entry = factionOf(player)
    if not entry then return false, "no_faction" end
    local opt = FactionsZ.sandbox()
    if not opt.slotLimit then return false, "slots_off" end
    local rec = T().factionRec(entry.key, entry)
    local cap = V.capacity(entry)
    if cap >= opt.maxSlots then return false, "slots_max", { who = cap } end
    local balance = rec.vault or 0
    local price = FactionsZ.slotPrice(opt, cap)
    if balance < price then
        return false, "not_enough_funds", { who = FactionsZ.formatMoney(price - balance) }
    end
    rec.vault = balance - price
    rec.slots = cap + 1
    T().addHistory(entry.key, "slot", tostring(rec.slots))
    return true, "slot_bought", { who = rec.slots }
end

-- ------------------------------------------------------------
-- Weekly contribution prize
--   The owner or an officer sets money for the 1st place (mode 1) or for the top 3
--   (mode 3) of the faction's WEEKLY CONTRIBUTION (hours alive, missions and zombies
--   of each member during the week, same weights as the contribution %).
--   The money is TAKEN OUT of the vault when the prize is set (held in prize.reserved),
--   so it can neither be spent on slots nor promised twice, and the prize cannot be
--   set without the funds. When the 7-day week closes the winners get their money
--   (claimed with the "Premios" button, like the season prizes), places nobody won go
--   back to the vault, and the same prize is held again for the next week if the vault
--   can afford it - otherwise it ends.
-- ------------------------------------------------------------

-- Pays `amount` as currency items, largest denomination first.
function V.giveCash(player, amount)
    local opt = FactionsZ.sandbox()
    local inventory = player and player:getInventory()
    if not inventory then return false end
    local rest = math.floor(tonumber(amount) or 0)
    for i = #opt.currency, 1, -1 do
        local c = opt.currency[i]
        local n = math.floor(rest / c.value)
        for _ = 1, n do
            local ok, item = pcall(function() return inventory:AddItem(c.item) end)
            if ok and item then
                if sendAddItemToContainer then pcall(sendAddItemToContainer, inventory, item) end
            else
                print("[FactionsZ] AVISO: dinheiro do premio nao entregue (" .. tostring(c.item) .. ")")
                return false
            end
        end
        rest = rest - n * c.value
    end
    return true
end

-- Members of `entry` ranked by what they did THIS WEEK (m.pw counters).
function V.weeklyRanking(entry)
    local d = T().data()
    local list = {}
    for _, name in ipairs(entry.members) do
        local m = d.members[lowerName(name)]
        local pw = m and m.pw or { k = 0, m = 0, h = 0 }
        list[#list + 1] = { name = name, hours = pw.h or 0, missions = pw.m or 0, kills = pw.k or 0 }
    end
    FactionsZ.Ranking.applyContribution(list)
    table.sort(list, function(a, b)
        if a.contrib ~= b.contrib then return a.contrib > b.contrib end
        if a.kills ~= b.kills then return a.kills > b.kills end
        return a.name:lower() < b.name:lower()
    end)
    return list
end

local function resetWeek(entry)
    local d = T().data()
    for _, name in ipairs(entry.members) do
        local m = d.members[lowerName(name)]
        if m then m.pw = { k = 0, m = 0, h = 0 } end
    end
end

local function sum(list)
    local total = 0
    for _, a in ipairs(list) do total = total + a end
    return total
end

-- Sets (mode 1 or 3), changes or removes (mode 0) the weekly prize. The money
-- comes out of the vault right now. -> ok, code, extra
function V.setPrize(entry, args, byName)
    local opt = FactionsZ.sandbox()
    if opt.weeklyPrizeMax <= 0 then return false, "prize_disabled" end
    local rec = T().factionRec(entry.key, entry)
    local old = rec.prize
    local oldReserved = old and old.reserved or 0
    local mode = math.floor(tonumber(args.mode) or 0)

    if mode == 0 then
        if old then
            rec.vault = (rec.vault or 0) + oldReserved       -- the held money comes back
            rec.prize = nil
            T().addHistory(entry.key, "prize_off", tostring(byName or ""))
        end
        return true, "prize_off"
    end
    if mode ~= 1 and mode ~= 3 then return false, "bad_amount" end

    local amounts = {}
    for place = 1, mode do
        local a = math.floor(tonumber(args["a" .. place]) or 0)
        if a < 1 then return false, "bad_amount" end
        if a > opt.weeklyPrizeMax then
            return false, "prize_max", { who = FactionsZ.formatMoney(opt.weeklyPrizeMax) }
        end
        amounts[place] = a
    end
    local total = sum(amounts)

    -- The vault (plus what this very prize already holds) has to cover it.
    local available = (rec.vault or 0) + oldReserved
    if available < total then
        return false, "prize_funds", { who = FactionsZ.formatMoney(total - available) }
    end
    rec.vault = available - total
    rec.prize = { mode = mode, amounts = amounts, reserved = total, weekTs = old and old.weekTs or T().now() }
    if not old then resetWeek(entry) end       -- a new prize starts a fresh week for everybody
    T().addHistory(entry.key, "prize_set", tostring(total))
    return true, "prize_set", { who = FactionsZ.formatMoney(total) }
end

local function queueCash(d, lower, prize)
    local list = d.prizes[lower]
    if not list then list = {}; d.prizes[lower] = list end
    list[#list + 1] = prize
    while #list > FactionsZ.PRIZES_MAX do table.remove(list, 1) end
end

-- Closes the week of one faction: pays, returns what nobody won, renews or ends.
local function settle(d, entry, rec, prize, now)
    local ranking = V.weeklyRanking(entry)
    local paid, first = 0, nil
    for place = 1, prize.mode do
        local winner = ranking[place]
        local amount = prize.amounts[place]
        if winner and (winner.contrib or 0) > 0 then
            local lower = lowerName(winner.name)
            queueCash(d, lower, { kind = "weekly", pos = place, cash = amount, ts = now, fname = entry.name })
            paid = paid + amount
            if place == 1 then first = winner.name end
            local online = FactionsZ.Roster.findOnline(lower)
            if online and FactionsZ.Notify then
                FactionsZ.Notify.toPlayer(online, { kind = "wprize", who = place .. ":" .. amount })
            end
        end
    end
    rec.vault = (rec.vault or 0) + math.max(0, prize.reserved - paid)   -- unclaimed places
    resetWeek(entry)
    T().addHistory(entry.key, "weekly_prize", first or "-")

    -- Same prize again next week, if the vault can hold it.
    local total = sum(prize.amounts)
    if (rec.vault or 0) >= total then
        rec.vault = rec.vault - total
        prize.reserved = total
        local weeks = math.max(1, math.floor((now - (prize.weekTs or now)) / FactionsZ.WEEK_S))
        prize.weekTs = (prize.weekTs or now) + weeks * FactionsZ.WEEK_S
    else
        rec.prize = nil
        T().addHistory(entry.key, "prize_end", tostring(total))
    end
end

-- Called from Season.apply on every ranking rebuild.
function V.settleDue(now)
    local d = T().data()
    local roster = FactionsZ.Roster.read()
    for key, rec in pairs(d.factions) do
        local prize = rec.prize
        if prize and now >= (prize.weekTs or now) + FactionsZ.WEEK_S then
            local entry = roster.byKey[key]
            if entry then settle(d, entry, rec, prize, now) end
        end
    end
end

-- ------------------------------------------------------------
-- Window payload
-- ------------------------------------------------------------

function V.info(player, entry)
    local opt = FactionsZ.sandbox()
    local rec = T().factionRec(entry.key) or {}
    local lower = lowerName(player and player:getUsername())
    local cap = V.capacity(entry)

    local donors = {}
    for _, donor in pairs(rec.donors or {}) do donors[#donors + 1] = { name = donor.n, total = donor.t } end
    table.sort(donors, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.name:lower() < b.name:lower()
    end)
    while #donors > 3 do table.remove(donors) end

    -- Weekly contribution prize: what is set and who leads this week.
    local prize = rec.prize
    local weekly = {}
    for place, row in ipairs(V.weeklyRanking(entry)) do
        if place > 3 then break end
        weekly[#weekly + 1] = {
            name = row.name, pct = row.contrib or 0,
            prize = (prize and place <= prize.mode) and prize.amounts[place] or nil,
        }
    end
    local manager = FactionsZ.Roster.managerOf(tostring(player and player:getUsername() or ""))

    return {
        key = entry.key,
        balance = rec.vault or 0,
        limit = opt.slotLimit,
        slots = cap,
        members = #entry.members,
        max = opt.maxSlots,
        cost = FactionsZ.slotPrice(opt, cap or 0),     -- price of the NEXT slot
        canBuy = opt.slotLimit and cap < opt.maxSlots,
        mine = rec.donors and rec.donors[lower] and rec.donors[lower].t or 0,
        donors = donors,
        cash = V.cash(player),
        prize = prize and {
            mode = prize.mode, amounts = prize.amounts, reserved = prize.reserved,
            leftS = math.max(0, (prize.weekTs or 0) + FactionsZ.WEEK_S - T().now()),
        } or nil,
        weekly = weekly,
        prizeMax = opt.weeklyPrizeMax,
        canPrize = opt.weeklyPrizeMax > 0 and manager ~= nil and manager.key == entry.key,
    }
end

print("[FactionsZ] FactionsZ_38_Vault.lua carregado.")
