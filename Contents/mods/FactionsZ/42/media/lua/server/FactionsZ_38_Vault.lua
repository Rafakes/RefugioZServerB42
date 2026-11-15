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
    while #donors > 5 do table.remove(donors) end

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
    }
end

print("[FactionsZ] FactionsZ_38_Vault.lua carregado.")
