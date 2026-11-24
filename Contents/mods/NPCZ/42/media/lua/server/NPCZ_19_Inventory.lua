-- NPCZ: what an NPC carries.
--
-- The inventory is a list of item snapshots on the RECORD (NPCZ.Items), so
-- it survives the body coming and going. The server is the only one that
-- moves items: a deposit names item ids, the server finds them in its own
-- copy of the player's inventory, takes them (sendRemoveItemFromContainer)
-- and writes them down; a withdrawal takes the entry off the record first and
-- then makes the item in the player's inventory (sendAddItemToContainer).
-- Nothing the client claims creates an item.
--
-- Only what the NPC uses goes in: food, water, weapons, bandages, and the
-- rounds (or boxes) of its own weapon's calibre (NPCZ.Items.acceptance).
-- Every NPC starts with one bandage. A firearm
-- handed over goes straight into the hand, the one held before into the
-- bag; a melee weapon is what they fight with once the rounds run out. Cash (with the sandbox
-- DailyWage on) goes to the wallet instead, and comes back as bills and
-- bundles (invTake { id, money = dollars }). Whatever is already in
-- there from before can still be taken out.
--
-- What the NPC does with it:
--   * food and water in it are eaten when the pantry runs dry (unpacked into
--     the pantry; a water bottle stays behind, empty);
--   * a bandage in it is used when they are badly hurt (NPCZ_17_Combat
--     .selfPatch);
--   * with the sandbox option NPCsUseAmmo, every shot costs a round of the
--     weapon's ammo, boxes are opened as needed, and with none left they do
--     not shoot;
--   * on death everything goes to the corpse; walking off or being dismissed
--     drops it where they stand (when that ground is loaded).
--
-- Wire, client -> server:
--   invView     { id }                        send me this NPC's inventory
--   invPut      { id, ids = { itemId, ... } } hand these items over
--   invTake     { id, rev, idx = { i, ... } } give me these entries back
--   invEquip    { id, rev, idx }              use this weapon (a gun goes in
--                                             the hand; a melee weapon is the
--                                             one for when the rounds run out)
-- Wire, server -> client:
--   inv         { id, rev, items, weight, cap, rounds, ammo, canTake }

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.Inventory = NPCZ.Inventory or {}

local Inv = NPCZ.Inventory
local R = NPCZ.Registry
local Server = NPCZ.Server
local Items = NPCZ.Items
local Arms = NPCZ.Arms

local MAX_ENTRIES = 200
local MAX_PER_REQUEST = 200    -- items handed over per request
local MAX_TAKE = 300           -- items taken back per request
local STARTER_BANDAGE = "Base.Bandage"

-- ---------------------------------------------------------------- options

function Inv.usesAmmo()
    return NPCZ.sandboxBool("NPCsUseAmmo", true)
end

function Inv.capacity()
    return NPCZ.sandboxNumber("InventoryWeight", 5, 200, 25)
end

-- ------------------------------------------------------------------ state

-- The record's inventory, created on first use. A record that never had one
-- (hired before inventories existed, or just now) gets its starter rounds
-- once, so turning the ammo rule on does not disarm every NPC at once.
function Inv.of(record)
    if record == nil then return nil end
    if type(record.inv) ~= "table" then record.inv = { list = {}, rev = 0 } end
    local inv = record.inv
    if type(inv.list) ~= "table" then inv.list = {} end
    inv.rev = tonumber(inv.rev) or 0
    if inv.started ~= true then
        inv.started = true
        local profile = Arms.profile(record.weapon)
        local rounds = math.floor(NPCZ.sandboxNumber("StarterAmmo", 0, 500, 30))
        if profile.ammo and rounds > 0 and not record.meleeOnly then
            local fresh = Arms.makeItem(profile.ammo)
            local weight = fresh and (NPCZ.invoke(fresh, "getActualWeight") or 0.01) or 0.01
            local name = fresh and NPCZ.invoke(fresh, "getDisplayName") or profile.ammo
            inv.list[#inv.list + 1] = { t = profile.ammo, n = rounds, w = weight, nm = tostring(name) }
        end
    end
    -- And a bandage, once (NPCs hired before this get theirs now).
    if inv.medStarted ~= true then
        inv.medStarted = true
        local fresh = Arms.makeItem(STARTER_BANDAGE)
        if fresh then
            inv.list[#inv.list + 1] = {
                t = STARTER_BANDAGE, n = 1,
                w = tonumber(NPCZ.invoke(fresh, "getActualWeight")) or 0.1,
                nm = tostring(NPCZ.invoke(fresh, "getDisplayName") or STARTER_BANDAGE),
            }
        end
    end
    return inv
end

-- The corpse's loot list is rebuilt from the inventory. A hand-over rebuilds
-- it at once; a shot (`lazy`) only marks it, and the tick below rebuilds it
-- every few seconds -- a firefight would otherwise remake every carried item
-- on each shot.
local lootDirty = {}    -- record id -> true
-- Whether lootDirty has anything in it. Kept by hand: Kahlua has no `next`
-- (calling it threw on every server tick).
local anyDirty = false

-- A hand-over can change what is in their hand too (rounds for a dry gun, a
-- new gun, the last rounds taken back): the body is re-stamped -- which
-- also rewrites the loot list -- and everybody near hears it.
local function changed(record, lazy)
    local inv = Inv.of(record)
    inv.rev = inv.rev + 1
    if lazy then
        lootDirty[record.id] = true
        anyDirty = true
    elseif NPCZ.Bodies and NPCZ.Bodies.refreshDeathLoot then
        lootDirty[record.id] = nil
        if not NPCZ.Bodies.restamp(record) then NPCZ.Bodies.refreshDeathLoot(record) end
        Server.syncAll()
    end
end
Inv.changed = changed

local lootAt = 0
Events.OnTick.Add(function()
    if not anyDirty then return end
    local now = NPCZ.msNow()
    if now - lootAt < 3000 and now >= lootAt then return end
    lootAt = now
    anyDirty = false
    for id in pairs(lootDirty) do
        lootDirty[id] = nil
        local record = R.get(id)
        if record and NPCZ.Bodies then NPCZ.Bodies.refreshDeathLoot(record) end
    end
end)

function Inv.weight(record)
    local total = 0
    for _, entry in ipairs(Inv.of(record).list) do
        total = total + (tonumber(entry.w) or 0) * (tonumber(entry.n) or 1)
    end
    return total
end

-- Put an entry in, stacking it on a plain one of the same type.
local function add(inv, entry)
    for _, other in ipairs(inv.list) do
        if Items.sameState(other, entry) then
            other.n = (tonumber(other.n) or 1) + (tonumber(entry.n) or 1)
            return true
        end
    end
    if #inv.list >= MAX_ENTRIES then return false end
    inv.list[#inv.list + 1] = entry
    return true
end

-- Take one item's worth off entry `index`; the entry goes when it is empty.
local function takeOne(inv, index)
    local entry = inv.list[index]
    if entry == nil then return nil end
    local one = NPCZ.deepCopy(entry)
    one.n = 1
    entry.n = (tonumber(entry.n) or 1) - 1
    if entry.n <= 0 then table.remove(inv.list, index) end
    return one
end

-- ------------------------------------------------------------------ ammo

-- Rounds of the NPC's own weapon it carries, boxes counted by what they hold.
function Inv.rounds(record)
    local profile = Arms.profile(record and record.weapon)
    if profile.ammo == nil then return 0 end
    local total = 0
    for _, entry in ipairs(Inv.of(record).list) do
        local per = Arms.roundsFor(entry.t, profile.ammo)
        if per then total = total + per * (tonumber(entry.n) or 1) end
    end
    return total
end

-- Spend one round. False: nothing to shoot with. Always true with the ammo
-- rule off.
function Inv.spendRound(record)
    if record.meleeOnly then return false end
    -- Never runs dry (a boss): shoots without touching what they carry.
    if record.infiniteAmmo then return true end
    if not Inv.usesAmmo() then return true end
    local profile = Arms.profile(record.weapon)
    if profile.ammo == nil then return true end
    local inv = Inv.of(record)
    for index, entry in ipairs(inv.list) do
        if Arms.boxOf(entry.t) == nil and Arms.roundsFor(entry.t, profile.ammo) then
            takeOne(inv, index)
            changed(record, true)
            return true
        end
    end
    -- No loose rounds: open a box (all but the one fired go in loose).
    for index, entry in ipairs(inv.list) do
        local box = Arms.boxOf(entry.t)
        if box and Arms.roundsFor(entry.t, profile.ammo) then
            takeOne(inv, index)
            local fresh = Arms.makeItem(box.round)
            add(inv, {
                t = box.round, n = box.n - 1,
                w = fresh and (NPCZ.invoke(fresh, "getActualWeight") or 0.01) or 0.01,
                nm = tostring(fresh and NPCZ.invoke(fresh, "getDisplayName") or box.round),
            })
            changed(record, true)
            return true
        end
    end
    return false
end

-- Out of rounds for the weapon, with the ammo rule on (the drivers skip the
-- fight entirely then, see the summary's noammo). A melee-only NPC always is:
-- the melee weapon is what goes in their hand, whatever the ammo rule says.
function Inv.outOfAmmo(record)
    if record and record.meleeOnly then return true end
    if record and record.infiniteAmmo then return false end
    if not Inv.usesAmmo() then return false end
    if Arms.profile(record.weapon).ammo == nil then return false end
    return Inv.rounds(record) <= 0
end

-- -------------------------------------------------------------- bandages

-- Use the best bandage they carry (NPCZ.Items.BANDAGES). Returns the share
-- of their health it gives back, or nil when they have none.
function Inv.useBandage(record)
    local inv = Inv.of(record)
    for rank = 1, #Items.BANDAGES do
        local fullType = Items.BANDAGES[rank][1]
        for index, entry in ipairs(inv.list) do
            if entry.t == fullType then
                takeOne(inv, index)
                changed(record, true)
                return Items.BANDAGES[rank][2]
            end
        end
    end
    return nil
end

-- --------------------------------------------------------------- weapons

-- One fresh item's entry: `n` of `fullType`.
local function freshEntry(fullType, n)
    local fresh = Arms.makeItem(fullType)
    return {
        t = fullType, n = n or 1,
        w = fresh and (tonumber(NPCZ.invoke(fresh, "getActualWeight")) or 0.1) or 0.1,
        nm = tostring(fresh and NPCZ.invoke(fresh, "getDisplayName") or fullType),
    }
end

-- The melee weapon they reach for when the gun is dry: the one the owner
-- picked (Equipar) while they still carry it, else the hardest hitter.
function Inv.melee(record)
    if record == nil then return nil end
    local best, bestRank = nil, -1
    for _, entry in ipairs(Inv.of(record).list) do
        if entry.k == "melee" then
            local profile = Arms.melee(entry.t)
            if profile then
                if entry.t == record.melee then return profile end
                if profile.rank > bestRank then best, bestRank = profile, profile.rank end
            end
        end
    end
    return best
end

-- What is in their hand: the gun, or the melee weapon once the gun is dry
-- (NPCsUseAmmo). Returns the type and, for a melee weapon, its profile.
function Inv.held(record)
    if Inv.outOfAmmo(record) then
        local melee = Inv.melee(record)
        if melee then return melee.t, melee end
    end
    return record.weapon, nil
end

-- For the body's stamp (NPCZ_04_Body), which is shared code.
function NPCZ.heldOf(record)
    return (Inv.held(record))
end

-- Put a gun in their hand (an entry already off the list). The one they
-- held goes into the inventory: the real item a player gave, or the
-- service weapon they were hired with (iss), which stays with the NPC and
-- is never handed out -- a hire is not a way to get a rifle. Rounds loaded
-- in the new gun join the loose rounds.
local function equipGun(record, one)
    local inv = Inv.of(record)
    local old = record.gunEntry or freshEntry(record.weapon, 1)
    old.n = 1
    old.k = "gun"
    if record.gunEntry == nil then old.iss = true end
    if not add(inv, old) then inv.list[#inv.list + 1] = old end

    -- (the chambered round too: left on the entry it came back as a free one)
    local loaded = math.floor(tonumber(one.ca) or 0) + (one.rc and 1 or 0)
    one.ca, one.rc = nil, nil
    one.n = 1
    record.weapon = one.t
    record.gunEntry = (not one.iss) and one or nil
    if record.gunEntry then record.gunEntry.iss = nil end

    local ammo = Arms.profile(one.t).ammo
    if ammo and loaded > 0 then add(inv, freshEntry(ammo, loaded)) end
end

-- "Equipar" on entry `index`: a gun goes in the hand, a melee weapon becomes
-- the one they reach for. Returns true, or nil and why.
function Inv.equip(record, index)
    local inv = Inv.of(record)
    local entry = inv.list[index]
    if entry == nil then return nil, "sem_item" end
    if entry.k == "melee" then
        record.melee = entry.t
        changed(record)
        return true
    end
    if entry.k ~= "gun" or not Arms.known(entry.t) then return nil, "arma_desconhecida" end
    equipGun(record, takeOne(inv, index))
    changed(record)
    return true
end

-- ------------------------------------------------------------- food, water

-- Units of food and water the inventory still holds (what the forecast adds
-- to the pantry).
function Inv.units(record)
    local food, water = 0, 0
    for _, entry in ipairs(Inv.of(record).list) do
        local n = tonumber(entry.n) or 1
        food = food + (tonumber(entry.fu) or 0) * n
        water = water + (tonumber(entry.wu) or 0) * n
    end
    return food, water
end

-- The pantry ran dry: move one item's worth of food ("food") or water
-- ("water") into it. Returns the units moved (0: nothing left to unpack).
function Inv.unpack(record, kind)
    local inv = Inv.of(record)
    local field = kind == "water" and "wu" or "fu"
    for index, entry in ipairs(inv.list) do
        local units = tonumber(entry[field]) or 0
        if units > 0 then
            if field == "fu" then
                takeOne(inv, index)
            else
                -- The water is drunk; the bottle stays, empty and lighter.
                local one = takeOne(inv, index)
                one.f, one.wu, one.ft = 0, nil, nil
                local fresh = Arms.makeItem(one.t)
                local container = fresh and NPCZ.invoke(fresh, "getFluidContainer")
                if container then NPCZ.call(container, "Empty") end
                if fresh then one.w = tonumber(NPCZ.invoke(fresh, "getActualWeight")) or one.w end
                add(inv, one)
            end
            changed(record)
            return units
        end
    end
    return 0
end

-- ------------------------------------------------------------------ death

-- `dollars` as cash: bundles of 100 first, then single bills.
function Inv.cashItems(dollars)
    local out = {}
    dollars = math.floor(tonumber(dollars) or 0)
    local bundles = math.floor(dollars / 100)
    for _ = 1, bundles do
        local item = Arms.makeItem("Base.MoneyBundle")
        if item then out[#out + 1] = item end
    end
    for _ = 1, dollars - bundles * 100 do
        local item = Arms.makeItem("Base.Money")
        if item then out[#out + 1] = item end
    end
    return out
end

-- Every carried item, made again, for the corpse's loot list -- and the
-- wallet's cash. `leaving`: they walk off alive, and the service weapon
-- goes back with them (it is only ever found on a corpse).
function Inv.deathItems(record, leaving)
    local out = {}
    if record == nil then return out end
    for _, item in ipairs(Inv.cashItems(record.wallet)) do out[#out + 1] = item end
    if type(record.inv) ~= "table" then return out end
    for _, entry in ipairs(record.inv.list or {}) do
        if not (leaving and entry.iss) then
            for _ = 1, math.min(500, tonumber(entry.n) or 1) do
                local item = Items.restore(entry)
                if item then out[#out + 1] = item end
            end
        end
    end
    -- Walking off, they also leave the gun a player gave them.
    if leaving and record.gunEntry then
        local item = Items.restore(record.gunEntry)
        if item then out[#out + 1] = item end
    end
    return out
end

function Inv.signature(record)
    local inv = record and type(record.inv) == "table" and record.inv or nil
    local cash = math.floor(tonumber(record and record.wallet) or 0)
    return (inv and tostring(inv.rev or 0) or "0") .. "$" .. cash
end

local function squareOf(record)
    local zed = NPCZ.Bodies and NPCZ.Bodies.of(record.id)
    local square = zed and NPCZ.invoke(zed, "getCurrentSquare")
    if square then return square end
    local cell = getCell and getCell()
    return cell and NPCZ.invoke(cell, "getGridSquare", record.x, record.y, record.z or 0)
end

-- Leaving or dismissed: drop everything on the ground where they stand.
-- Ground nobody has loaded cannot take items; then they are lost (logged).
function Inv.spill(record, why)
    if record == nil then return end
    local hasItems = (type(record.inv) == "table" and #(record.inv.list or {}) > 0) or record.gunEntry ~= nil
    if not hasItems and math.floor(tonumber(record.wallet) or 0) <= 0 then return end
    if type(record.inv) ~= "table" then record.inv = { list = {}, rev = 0, started = true, medStarted = true } end
    local square = squareOf(record)
    if square == nil then
        NPCZ.log("inventario de " .. tostring(record.id) .. " perdido (" .. tostring(why) .. "): chao nao carregado")
        record.inv.list = {}
        record.wallet = 0
        return
    end
    for _, item in ipairs(Inv.deathItems(record, true)) do
        local rx = 0.1 + NPCZ.rand(80) / 100
        local ry = 0.1 + NPCZ.rand(80) / 100
        if not NPCZ.call(square, "AddWorldInventoryItem", item, rx, ry, 0) then
            NPCZ.err("Inventory.spill", "item nao colocado: " .. tostring(item))
        end
    end
    record.inv.list = {}
    record.wallet = 0
    record.gunEntry = nil
    record.inv.rev = (tonumber(record.inv.rev) or 0) + 1
end

R.listen(function(event, record)
    if record == nil then return end
    if event == "died" then
        -- The corpse got it all through the loot list.
        if type(record.inv) == "table" then record.inv.list = {} end
        record.wallet = 0
        record.gunEntry = nil
    elseif event == "left" or event == "dismissed" then
        Inv.spill(record, event)
    end
end)

-- ------------------------------------------------------------------- wire

-- Who looked at which inventory lately: they hear about every change.
local watchers = {}     -- id -> username -> ms
local WATCH_MS = 60000

-- Someone outside their faction (canTake false) sees none of what they
-- carry: no items, no gun, no wallet -- only what the visitor window needs
-- to say what they are short of (rounds, ammo).
local function payload(record, player)
    local inv = Inv.of(record)
    local canTake = Server.canView(player, record)
    if not canTake then
        local profile = Arms.profile(record.weapon)
        return {
            id = record.id, rev = inv.rev, items = {},
            rounds = Inv.rounds(record), ammo = profile.ammo, usesAmmo = Inv.usesAmmo(),
            canTake = false,
        }
    end
    local items = {}
    for index, entry in ipairs(inv.list) do
        items[#items + 1] = {
            i = index, t = entry.t, n = entry.n, w = entry.w, nm = entry.nm,
            c = entry.c, a = entry.a, f = entry.f, ft = entry.ft, fc = entry.fc, d = entry.d, fu = entry.fu, wu = entry.wu, ca = entry.ca,
            k = entry.k, iss = entry.iss,
        }
    end
    local profile = Arms.profile(record.weapon)
    local melee = Inv.melee(record)
    local heldType = Inv.held(record)
    local gunName = record.gunEntry and record.gunEntry.nm or Items.scriptInfo(record.weapon)
    return {
        id = record.id,
        rev = inv.rev,
        items = items,
        -- what they hold and fall back on, shown above the list
        gun = { t = record.weapon, nm = gunName, c = record.gunEntry and record.gunEntry.c or nil,
            iss = record.gunEntry == nil or nil },
        melee = melee and melee.t or nil,
        held = heldType,
        weight = math.floor(Inv.weight(record) * 100 + 0.5) / 100,
        cap = Inv.capacity(),
        rounds = Inv.rounds(record),
        ammo = profile.ammo,
        usesAmmo = Inv.usesAmmo(),
        canTake = true,
        wallet = math.floor(tonumber(record.wallet) or 0),
        wage = NPCZ.Needs.wage(),
    }
end

local function tell(record)
    local list = watchers[record.id]
    if list == nil then return end
    local now = NPCZ.msNow()
    for _, player in ipairs(NPCZ.players()) do
        local user = NPCZ.usernameOf(player)
        local at = user and list[user]
        if at and now - at <= WATCH_MS then
            Server.toPlayer(player, "inv", payload(record, player))
        elseif user then
            list[user] = nil
        end
    end
end
Inv.tell = tell

-- ------------------------------------------------------ owner mods' jobs
--
-- An owner mod that lets an NPC carry more (NPCZ.Items.addAcceptance) uses
-- it through these (NPCZ.API.fluidCarried / drawFluid / countCarried /
-- useCarried).

-- Litres of `fluid` (a fluid type name: "Petrol") in what they carry.
function Inv.fluidAmount(record, fluid)
    local total = 0
    for _, entry in ipairs(Inv.of(record).list) do
        if entry.ft == fluid then
            total = total + (tonumber(entry.f) or 0) * (tonumber(entry.n) or 1)
        end
    end
    return total
end

-- Pour up to `litres` of `fluid` out of what they carry. Containers stay in
-- the bag, emptier and lighter. Returns the litres poured.
function Inv.drawFluid(record, fluid, litres)
    local inv = Inv.of(record)
    local wanted = tonumber(litres) or 0
    local poured = 0
    while wanted - poured > 0.0005 do
        local index = nil
        for at, entry in ipairs(inv.list) do
            if entry.ft == fluid and (tonumber(entry.f) or 0) > 0 then
                index = at
                break
            end
        end
        if index == nil then break end
        local one = takeOne(inv, index)
        local pour = math.min(tonumber(one.f) or 0, wanted - poured)
        one.f = (tonumber(one.f) or 0) - pour
        poured = poured + pour
        if one.f <= 0.0005 then one.f, one.ft = 0, nil end
        local fresh = Items.restore(one)
        if fresh then one.w = tonumber(NPCZ.invoke(fresh, "getActualWeight")) or one.w end
        -- A full list cannot lose the container: it goes on the end anyway.
        if not add(inv, one) then inv.list[#inv.list + 1] = one end
    end
    if poured > 0 then
        changed(record)
        tell(record)
    end
    return poured
end

-- How many items of `fullType` they carry.
function Inv.count(record, fullType)
    local total = 0
    for _, entry in ipairs(Inv.of(record).list) do
        if entry.t == fullType then total = total + (tonumber(entry.n) or 1) end
    end
    return total
end

-- Use up one item of `fullType`. True when there was one.
function Inv.useOne(record, fullType)
    local inv = Inv.of(record)
    for index, entry in ipairs(inv.list) do
        if entry.t == fullType then
            takeOne(inv, index)
            changed(record)
            tell(record)
            return true
        end
    end
    return false
end

local function watch(record, player)
    local user = NPCZ.usernameOf(player)
    if user == nil then return end
    watchers[record.id] = watchers[record.id] or {}
    watchers[record.id][user] = NPCZ.msNow()
end

local guard = {}        -- username -> ms; one move at a time per player

local function busy(player)
    local user = NPCZ.usernameOf(player) or "?"
    local now = NPCZ.msNow()
    if (guard[user] or 0) > now then return true end
    guard[user] = now + 400
    return false
end

local function transmitRemove(container, item)
    if sendRemoveItemFromContainer then pcall(sendRemoveItemFromContainer, container, item) end
end

local function transmitAdd(container, item)
    if sendAddItemToContainer then pcall(sendAddItemToContainer, container, item) end
end

local function findPlayerItem(player, id)
    local inventory = NPCZ.invoke(player, "getInventory")
    if inventory == nil then return nil, nil end
    local item = NPCZ.invoke(inventory, "getItemWithIDRecursiv", id) or NPCZ.invoke(inventory, "getItemWithID", id)
    if item == nil then return nil, nil end
    return item, NPCZ.invoke(item, "getContainer") or inventory
end

-- For the supply hand-over (NPCZ_14_Server): the item by id in the server's
-- copy of the player's inventory, and taking it out the way that sticks --
-- removed here AND sent to the owner. Removing it only on the player's
-- client (as that hand-over once did) is undone when the server's copy of
-- the player is the one loaded again: after a restart the items were back.
Inv.findPlayerItem = findPlayerItem

function Inv.takeFromPlayer(container, item)
    NPCZ.call(container, "Remove", item)
    transmitRemove(container, item)
end

local function handleView(player, args)
    local record = R.get(args.id)
    if record == nil or not Server.playerNear(player, record) then return end
    watch(record, player)
    Server.toPlayer(player, "inv", payload(record, player))
end

local function handlePut(player, args)
    local record = R.get(args.id)
    if record == nil then return end
    if not Server.playerNear(player, record) then
        return Server.toast(player, "Chegue mais perto de " .. tostring(record.name) .. ".", 255, 180, 120)
    end
    if busy(player) then return end
    watch(record, player)

    local inv = Inv.of(record)
    local weight, cap = Inv.weight(record), Inv.capacity()
    local stored, refused, full, paid = 0, nil, false, 0
    -- Someone outside their faction donates: only Items.VISITOR_KINDS.
    local visitor = not Server.canView(player, record)
    local armed = nil       -- the name of a gun just put in their hand
    local ids = type(args.ids) == "table" and args.ids or {}
    for index = 1, math.min(#ids, MAX_PER_REQUEST) do
        local item, container = findPlayerItem(player, tonumber(ids[index]))
        if item then
            local equipped = Items.isHeld(player, item)
            local kind, notTaken = Items.acceptance(item, record.weapon, record)
            if equipped then
                refused = refused or "tire o item da mao, do corpo, da bandoleira ou do coldre antes"
            elseif kind == nil then
                refused = refused or Items.REFUSAL_TEXT[notTaken] or notTaken
            elseif visitor and not Items.VISITOR_KINDS[kind] then
                refused = refused or Items.REFUSAL_TEXT.visitante
            elseif kind == "money" then
                -- Cash is not carried, it is paid: straight into the wallet.
                local dollars = Items.MONEY[tostring(NPCZ.invoke(item, "getFullType"))] or 0
                NPCZ.call(container, "Remove", item)
                transmitRemove(container, item)
                NPCZ.Needs.pay(record, dollars)
                paid = paid + dollars
            elseif kind == "gun" then
                -- Straight into their hand; the one they held goes in the bag.
                local entry, why = Items.snapshot(item)
                if entry == nil then
                    refused = refused or Items.REFUSAL_TEXT[why] or why
                else
                    NPCZ.call(container, "Remove", item)
                    transmitRemove(container, item)
                    equipGun(record, entry)
                    stored = stored + 1
                    armed = entry.nm
                end
            else
                local entry, why = Items.snapshot(item, kind)
                if entry == nil then
                    refused = refused or Items.REFUSAL_TEXT[why] or why
                elseif weight + entry.w > cap then
                    full = true
                elseif add(inv, entry) then
                    NPCZ.call(container, "Remove", item)
                    transmitRemove(container, item)
                    weight = weight + entry.w
                    stored = stored + 1
                else
                    full = true
                end
            end
        end
    end

    if stored > 0 then
        changed(record)
        NPCZ.log(tostring(NPCZ.usernameOf(player)) .. (visitor and " doou " or " guardou ") .. stored
            .. " item(ns) a " .. record.id)
        if visitor then
            -- A gift from outside: they thank for it, and an owner mod can
            -- count it (listener event "donated" { user, count }).
            Server.toast(player, tostring(record.name) .. " aceitou sua doacao.", 150, 255, 150)
            Server.say(record, "thanks_gift", true)
            R.emit("donated", record, { user = NPCZ.usernameOf(player), count = stored })
        end
    end
    if paid > 0 then
        changed(record)
        local days = NPCZ.Needs.walletDays(record)
        Server.toast(player, tostring(record.name) .. " recebeu $" .. paid
            .. (days and string.format(" (carteira para %.1f dia(s))", days) or "") .. ".", 150, 255, 150)
        Server.say(record, "thanks_pay", true)
        NPCZ.log(tostring(NPCZ.usernameOf(player)) .. " pagou $" .. paid .. " a " .. record.id)
        Server.syncAll()
    end
    if armed then
        Server.toast(player, tostring(record.name) .. " agora usa " .. tostring(armed) .. ".", 150, 255, 150)
    end
    if full then Server.toast(player, tostring(record.name) .. " nao aguenta mais peso.", 255, 180, 120) end
    if refused then Server.toast(player, "Nao guardado: " .. tostring(refused) .. ".", 255, 180, 120) end
    tell(record)
    Server.syncTo(player)
end

local function handleEquip(player, args)
    local record = R.get(args.id)
    if record == nil then return end
    if not Server.playerNear(player, record) then
        return Server.toast(player, "Chegue mais perto de " .. tostring(record.name) .. ".", 255, 180, 120)
    end
    if not Server.canView(player, record) then
        return Server.toast(player, tostring(record.name) .. " nao aceita ordens suas.", 255, 140, 140)
    end
    if busy(player) then return end
    watch(record, player)
    local inv = Inv.of(record)
    if tonumber(args.rev) ~= inv.rev then
        Server.toPlayer(player, "inv", payload(record, player))
        return
    end
    local index = math.floor(tonumber(args.idx) or 0)
    local name = inv.list[index] and inv.list[index].nm
    local ok, why = Inv.equip(record, index)
    if ok then
        Server.toast(player, tostring(record.name) .. " vai usar " .. tostring(name) .. ".", 150, 255, 150)
    else
        Server.toast(player, "Nao equipado: " .. tostring(Items.REFUSAL_TEXT[why] or why) .. ".", 255, 180, 120)
    end
    tell(record)
end

local function handleTake(player, args)
    local record = R.get(args.id)
    if record == nil then return end
    if not Server.playerNear(player, record) then
        return Server.toast(player, "Chegue mais perto de " .. tostring(record.name) .. ".", 255, 180, 120)
    end
    if not Server.canView(player, record) then
        return Server.toast(player, tostring(record.name) .. " nao entrega nada para voce.", 255, 140, 140)
    end
    if busy(player) then return end
    watch(record, player)

    local inv = Inv.of(record)
    -- Cash back out of the wallet: no indices, just an amount.
    if args.money ~= nil then
        local inventory = NPCZ.invoke(player, "getInventory")
        local amount = math.min(math.floor(NPCZ.clamp(args.money, 0, 1e7, 0)), math.floor(tonumber(record.wallet) or 0))
        if inventory == nil or amount <= 0 then return end
        local given = 0
        for _, item in ipairs(Inv.cashItems(amount)) do
            local added = NPCZ.invoke(inventory, "AddItem", item)
            if added then
                transmitAdd(inventory, added)
                given = given + (Items.MONEY[tostring(NPCZ.invoke(item, "getFullType"))] or 0)
            end
        end
        record.wallet = math.max(0, (tonumber(record.wallet) or 0) - given)
        changed(record)
        NPCZ.log(tostring(NPCZ.usernameOf(player)) .. " retirou $" .. given .. " de " .. record.id)
        tell(record)
        Server.syncAll()
        return
    end
    -- Indices are only meaningful against the list the player was looking
    -- at: anything moved since, and the request is answered with the new
    -- list instead.
    if tonumber(args.rev) ~= inv.rev then
        Server.toPlayer(player, "inv", payload(record, player))
        return
    end
    local inventory = NPCZ.invoke(player, "getInventory")
    if inventory == nil then return end

    -- How many items off each entry, capped at what the entry holds; then
    -- highest index first, so removing an emptied entry does not shift the
    -- ones still to be taken from.
    local counts, total = {}, 0
    for _, value in ipairs(type(args.idx) == "table" and args.idx or {}) do
        local index = math.floor(tonumber(value) or 0)
        local entry = inv.list[index]
        if entry and total < MAX_TAKE and (counts[index] or 0) < (tonumber(entry.n) or 1) then
            counts[index] = (counts[index] or 0) + 1
            total = total + 1
        end
    end
    local order = {}
    -- The service weapon stays with the NPC.
    local kept = false
    for index in pairs(counts) do
        if inv.list[index] and inv.list[index].iss then
            counts[index] = nil
            kept = true
        end
    end
    if kept then
        Server.toast(player, "Nao retirado: " .. Items.REFUSAL_TEXT.arma_do_posto .. ".", 255, 180, 120)
    end
    for index in pairs(counts) do order[#order + 1] = index end
    table.sort(order, function(a, b) return a > b end)

    local given = 0
    for _, index in ipairs(order) do
        for _ = 1, counts[index] do
            local one = takeOne(inv, index)
            if one == nil then break end
            local item = Items.restore(one)
            local added = item and NPCZ.invoke(inventory, "AddItem", item)
            if added then
                transmitAdd(inventory, added)
                given = given + 1
            else
                add(inv, one)       -- could not be made: it stays with the NPC
                break
            end
        end
    end
    if given > 0 then
        changed(record)
        NPCZ.log(tostring(NPCZ.usernameOf(player)) .. " retirou " .. given .. " item(ns) de " .. record.id)
    end
    tell(record)
    Server.syncTo(player)
end

local function onClientCommand(module, command, player, args)
    if module ~= NPCZ.MODULE then return end
    if not NPCZ.enabled() then return end
    args = type(args) == "table" and args or {}
    if command == "invView" then return handleView(player, args) end
    if command == "invPut" then return handlePut(player, args) end
    if command == "invTake" then return handleTake(player, args) end
    if command == "invEquip" then return handleEquip(player, args) end
end

Events.OnClientCommand.Add(onClientCommand)
