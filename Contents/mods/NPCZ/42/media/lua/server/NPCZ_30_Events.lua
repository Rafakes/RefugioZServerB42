-- NPCZ Events, server: starting, running and ending bandit events.
--
-- What lives here (and nowhere in the NPC core):
--   * the events themselves, in a ModData bucket of their own (NPCZ_Events),
--     so a restart keeps them: where, which tier, who is in the group, the
--     leader's bag and when it ends;
--   * the group's hostility: every second, each of them goes after the
--     players within the tier's aggro range (NPCZ.API.setHostile); the
--     squad (meta.squad) makes the core alert the rest when one is hit.
--     Whoever they are after is chased anywhere inside the event's chase
--     area (NPCZ.API.setChase: EventChaseRadius around the spot) and kept
--     hunted while inside it; getting out of it is the only way to shake
--     them off;
--   * how long it lasts: EventDurationHours of REAL time (the NPCZ clock:
--     hours the server has been up -- a night it was down costs nothing);
--   * where events happen by themselves: the spots an admin marked, and the
--     scheduler that opens an event (random tier, random free spot) whenever
--     there is room under EventMaxActive and the cooldown is over. Every
--     event that starts or ends restarts the cooldown (EventCooldownMinutes,
--     real minutes);
--   * the leader's hiking bag, put on the corpse through NPCZ.API.addDeathLoot;
--   * the alert and the map marker, sent to every player.
--
-- Wire, client -> server (module NPCZ):
--   evStart  { x, y, z, tier }   an admin starts an event here (tier 0: random)
--   evStop   { id }              an admin ends an event
--   evList   {}                  send me the events going on
--   evAdmin  {}                  staff: spots, events and scheduler state
--   evSpotAdd    { x, y, z, name }  mark an event spot here (staff)
--   evSpotDel    { id }             forget a spot
--   evSpotRename { id, name }
--   evSpotTier   { id, tier }       the tier events there always are (0: random)
--   evSpotStart  { id }             an event at this spot now (random tier)
--   evAutoPause  { paused }         hold / resume the scheduler
--   evAutoNow    {}                 the next event now (the cooldown is skipped)
-- Wire, server -> client:
--   evList   { events = { marker, ... } }
--   evStart  { event = marker }  a new event: alert and mark it
--   evEnd    { id, reason }      "cleared" | "expired" | "admin" | "disabled"
--   evAdmin  { spots, events, status }  (staff only)
--   (a marker: { id, tier, n, mx, my, mr, left } -- plus x, y for staff;
--    left: real hours to go when sent)

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.Events = NPCZ.Events or {}

local E = NPCZ.Events
local R = NPCZ.Registry
local Server = NPCZ.Server
local Bodies = NPCZ.Bodies
local API = NPCZ.API

local BUCKET_KEY = "NPCZ_Events"
local TICK_MS = 1000
-- A grudge set by the aura lasts this long past the last time it was
-- renewed: every tick while the player is in sight or inside the chase area.
local AGGRO_GRUDGE_MS = 45000
-- Time up, but somebody is still near the group: they stay (a fight is not
-- cut short) -- for at most this much longer (NPCZ clock: REAL hours, so a
-- short server day does not cut it to minutes).
local OVERTIME_HOURS = 1

-- ------------------------------------------------------------------ state

local state = nil

local function bucket()
    if state ~= nil then return state end
    local data = nil
    if ModData and ModData.getOrCreate then
        local ok, result = pcall(ModData.getOrCreate, BUCKET_KEY)
        if ok then data = result end
    end
    if type(data) ~= "table" then
        NPCZ.err("Events", "ModData indisponivel; os eventos nao serao salvos nesta sessao")
        data = {}
    end
    if type(data.list) ~= "table" then data.list = {} end
    data.nextId = math.floor(tonumber(data.nextId) or 1)
    state = data
    return state
end

-- Loaded again once the world's ModData is in (a table asked for earlier is
-- not the saved one).
Events.OnInitGlobalModData.Add(function()
    state = nil
    bucket()
end)

local function events()
    return bucket().list
end

function E.get(id)
    if id == nil then return nil end
    return events()[tostring(id)]
end

function E.activeCount()
    local n = 0
    for _ in pairs(events()) do n = n + 1 end
    return n
end

local function isAlive(record)
    return record ~= nil and record.state ~= NPCZ.STATE.DEAD and record.state ~= NPCZ.STATE.GONE
end

local function aliveCount(ev)
    local n = 0
    for _, id in ipairs(ev.npcs or {}) do
        if isAlive(R.get(id)) then n = n + 1 end
    end
    return n
end

-- ------------------------------------------------------------------ helpers

local function between(range)
    local low = math.floor(tonumber(range and range[1]) or 0)
    local high = math.floor(tonumber(range and range[2]) or low)
    if high < low then high = low end
    return low + NPCZ.rand(high - low + 1)
end

-- A weighted pick from a pool: { fullType, weight, min, max }.
local function weighted(pool)
    local total = 0
    for index = 1, #pool do total = total + (pool[index][2] or 1) end
    local roll = NPCZ.rand(math.max(1, total))
    for index = 1, #pool do
        roll = roll - (pool[index][2] or 1)
        if roll < 0 then return pool[index] end
    end
    return pool[#pool]
end

-- A tile a person can stand on (as NPCZ_18_Wander decides it).
local function standable(x, y, z)
    local square = NPCZ.squareAt(x, y, z)
    if square == nil then return false end
    if NPCZ.invoke(square, "isSolid") == true then return false end
    if NPCZ.invoke(square, "isSolidTrans") == true then return false end
    if NPCZ.invoke(square, "isWater") == true then return false end
    if NPCZ.invoke(square, "isFree", false) == false then return false end
    return true
end

-- `count` distinct standing spots within `radius` of (x, y): the first is
-- the spot itself when it can be stood on. Short of room, spots repeat.
local function spotsAround(x, y, z, radius, count)
    local out, used = {}, {}
    local function take(sx, sy)
        local key = sx .. "," .. sy
        if used[key] then return false end
        used[key] = true
        out[#out + 1] = { x = sx, y = sy }
        return true
    end
    if standable(x, y, z) then take(x, y) end
    local tries = 0
    while #out < count and tries < count * 30 do
        tries = tries + 1
        local sx = x + NPCZ.rand(radius * 2 + 1) - radius
        local sy = y + NPCZ.rand(radius * 2 + 1) - radius
        if NPCZ.distance2(sx, sy, x, y) <= radius * radius and standable(sx, sy, z) then take(sx, sy) end
    end
    if #out == 0 then out[1] = { x = x, y = y } end
    local index = 1
    while #out < count do
        out[#out + 1] = out[index]
        index = index + 1
    end
    return out
end

-- The ground a group stands on, plus this many tiles, must be clear of
-- safehouses for an event to open.
local SAFEHOUSE_MARGIN = 2
local SAFEHOUSE_WHY = "safehouse no local ou muito perto"

local DIRS = { "N", "S", "E", "W", "NE", "NW", "SE", "SW" }

-- One inventory entry for a fresh item (NPCZ_07_Items snapshot: the melee
-- flag, food units and so on come with it).
local function entryFor(fullType, count)
    local item = NPCZ.Arms.makeItem(fullType)
    if item == nil then return nil end
    local entry = NPCZ.Items.snapshot(item)
    if entry == nil then return nil end
    entry.n = math.max(1, math.floor(count or 1))
    return entry
end

-- A piece of armour they wore, as it drops: worn to E.ARMOR_WEAR of new.
local function wornEntry(fullType)
    local item = NPCZ.Arms.makeItem(fullType)
    if item == nil then return nil end
    local entry = NPCZ.Items.snapshot(item)
    if entry == nil then return nil end
    local maxCondition = tonumber(NPCZ.invoke(item, "getConditionMax")) or 0
    if maxCondition > 0 then
        local wear = E.ARMOR_WEAR or { 35, 85 }
        local pct = wear[1] + NPCZ.rand(math.max(1, wear[2] - wear[1] + 1))
        entry.c = math.max(1, math.floor(maxCondition * pct / 100))
    end
    return entry
end

-- ------------------------------------------------------------------- loot

-- The leader's bag, rolled once when the event starts and kept with the
-- event: { bag = fullType, items = { { t, n }, ... } }. Plain data only, so
-- it is saved with the world and packed the same way every time the
-- corpse's list is rewritten.
local function rollLoot(tier)
    local mul = E.lootMultiplier()
    local items = {}
    local function put(fullType, n)
        if n <= 0 then return end
        for index = 1, #items do
            if items[index].t == fullType then
                items[index].n = items[index].n + n
                return
            end
        end
        items[#items + 1] = { t = fullType, n = n }
    end
    for _, rule in ipairs(tier.loot or {}) do
        local pool = E.LOOT[rule[1]]
        local chance = tonumber(rule[4]) or 100
        if pool and #pool > 0 and NPCZ.rand(100) < chance then
            local rolls = math.floor(between({ rule[2], rule[3] }) * mul + 0.5)
            if chance < 100 then rolls = math.max(1, rolls) end
            for _ = 1, rolls do
                local pick = weighted(pool)
                put(pick[1], between({ pick[3], pick[4] }))
            end
        end
    end
    -- Cash: loose bills always (scaled by the multiplier); a $100 bundle only
    -- on the tier's chance, and never multiplied -- it stays a rare prize.
    local cash = tier.cash or { { 0, 0 }, { 0, 0 }, 0 }
    put("Base.Money", math.min(200, math.floor(between(cash[1]) * mul + 0.5)))
    if NPCZ.rand(100) < (tonumber(cash[3]) or 0) then
        put("Base.MoneyBundle", between(cash[2]))
    end
    return { bag = tier.bag or "Base.Bag_NormalHikingBag", items = items }
end

local function fillWater(item)
    local container = NPCZ.invoke(item, "getFluidContainer")
    if container == nil then return end
    local capacity = tonumber(NPCZ.invoke(container, "getCapacity")) or 1
    NPCZ.call(container, "Empty")
    local water = FluidType and FluidType.Water or nil
    if water == nil or not NPCZ.call(container, "addFluid", water, capacity) then
        NPCZ.call(container, "addFluid", "Water", capacity)
    end
end

-- The bag, packed. What does not fit goes on the corpse loose.
local MAX_ITEMS = 400

local function packLoot(loot, give)
    local bag = NPCZ.Arms.makeItem(loot.bag)
    local inner = bag and NPCZ.invoke(bag, "getInventory") or nil
    local capacity = inner and tonumber(NPCZ.invoke(inner, "getCapacity")) or nil
    local packed = 0
    local made = 0
    for _, entry in ipairs(loot.items or {}) do
        for _ = 1, math.min(tonumber(entry.n) or 1, 200) do
            if made >= MAX_ITEMS then break end
            local item = NPCZ.Arms.makeItem(entry.t)
            if item then
                made = made + 1
                if entry.t == "Base.WaterBottle" then fillWater(item) end
                local weight = tonumber(NPCZ.invoke(item, "getActualWeight")) or 0
                local fits = inner ~= nil and (capacity == nil or packed + weight <= capacity)
                if fits and NPCZ.invoke(inner, "AddItem", item) then
                    packed = packed + weight
                else
                    give(item)
                end
            end
        end
    end
    if bag then give(bag) end
end

API.addDeathLoot(function(record, give)
    local meta = record and record.meta
    local ev = meta and E.get(meta.event)
    local loot = ev and ev.loot and ev.loot[record.id]
    if loot then packLoot(loot, give) end
end)

-- ---------------------------------------------------------------- markers

-- What a client may know about an event: the circle on the map (not centred
-- on the camp) and how bad it is. Staff also get the real spot.
local function marker(ev, staff)
    local out = {
        id = ev.id, tier = ev.tier, n = aliveCount(ev),
        mx = ev.mx, my = ev.my, mr = ev.mr,
        left = tonumber(ev.endH) and math.max(0, ev.endH - NPCZ.clockHours()) or nil,
    }
    if staff then out.x, out.y, out.z = ev.x, ev.y, ev.z end
    return out
end

local function markersFor(player)
    local staff = Server.isStaff(player)
    local out = {}
    if E.enabled() then
        for _, ev in pairs(events()) do out[#out + 1] = marker(ev, staff) end
    end
    return out
end

local function toEveryone(command, build)
    for _, player in ipairs(NPCZ.listPlayers()) do
        Server.toPlayer(player, command, build(player))
    end
end

local function broadcastList()
    toEveryone("evList", function(player) return { events = markersFor(player) } end)
end

-- ----------------------------------------------------------------- ending

local END_LOG = {
    cleared = "grupo eliminado", expired = "tempo esgotado",
    admin = "encerrado por admin", disabled = "sistema desligado",
}

-- An event NPC leaves for good. They walk off with what they carry: nothing
-- is dropped where they stood (a dismissal spills the inventory otherwise).
local function sendAway(record, reason)
    if type(record.inv) == "table" then record.inv.list = {} end
    record.wallet = 0
    record.gunEntry = nil
    API.dismiss(record.id, "evento_" .. tostring(reason))
end

function E.finish(ev, reason)
    if ev == nil then return false end
    for _, id in ipairs(ev.npcs or {}) do
        local record = R.get(id)
        if isAlive(record) then sendAway(record, reason) end
    end
    events()[ev.id] = nil
    -- One ended, for whatever reason: the next one waits a cooldown.
    E.restartCooldown()
    NPCZ.log("evento " .. tostring(ev.id) .. " encerrado: " .. tostring(END_LOG[reason] or reason))
    toEveryone("evEnd", function() return { id = ev.id, reason = reason } end)
    Server.syncAll()
    return true
end

-- The admin's broom, for anything stuck: every event is dropped, and every
-- event NPC still on record -- in an event or orphaned (its event lost,
-- a restart mid-way, anything) -- goes away, the dead ones' records too.
-- Everybody's map is cleared. Returns events dropped, NPCs removed.
local function isEventRecord(record)
    if record == nil then return false end
    -- Only our own marks: meta.bandit and the owner key (another mod may
    -- well keep a meta.event of its own).
    if record.meta and record.meta.bandit == true then return true end
    local owner = tostring(record.owner or "")
    return string.sub(owner, 1, #E.OWNER_PREFIX) == E.OWNER_PREFIX
end

function E.clearAll(by)
    local dropped = 0
    for _ in pairs(events()) do dropped = dropped + 1 end
    bucket().list = {}
    E.restartCooldown()

    -- Ids first, then the removals: the records table must not change
    -- while it is being walked.
    local doomed = {}
    for id, record in pairs(R.all()) do
        if isEventRecord(record) then doomed[#doomed + 1] = id end
    end
    local removed = 0
    for _, id in ipairs(doomed) do
        local record = R.get(id)
        if record then
            if isAlive(record) then sendAway(record, "limpeza") else API.dismiss(id, "evento_limpeza") end
            removed = removed + 1
        end
    end

    NPCZ.log("eventos limpos por " .. tostring(by or "?") .. ": " .. dropped .. " evento(s), "
        .. removed .. " registro(s) de NPC removido(s)")
    broadcastList()
    Server.syncAll()
    return dropped, removed
end

-- --------------------------------------------------------------- starting

-- Hire the group around (x, y, z). Returns the event, or nil and why.
-- opts (optional): positions = { { x, y }, ... } where the group may stand
-- (a marked spot's, checked when it was marked: the ground need not be
-- loaded now), spotId = the spot it is at.
function E.start(x, y, z, tierIndex, by, opts)
    opts = type(opts) == "table" and opts or {}
    if not E.enabled() then return nil, "sistema de eventos desligado" end
    if E.activeCount() >= E.maxActive() then
        return nil, "limite de eventos ativos (" .. E.maxActive() .. ")"
    end
    x, y, z = math.floor(tonumber(x) or 0), math.floor(tonumber(y) or 0), math.floor(tonumber(z) or 0)
    local positions = type(opts.positions) == "table" and #opts.positions > 0 and opts.positions or nil
    if positions == nil and NPCZ.squareAt(x, y, z) == nil then return nil, "chao nao carregado" end

    tierIndex = math.floor(tonumber(tierIndex) or 0)
    if E.tier(tierIndex) == nil then tierIndex = E.randomTier() end
    local tier = E.tier(tierIndex)
    -- A marked spot's positions reach as far as its own radius.
    local reach = math.max(tier.camp or 6, positions and E.SPOT_RADIUS or 0)
    if NPCZ.safehouseNear(x, y, reach + SAFEHOUSE_MARGIN) then return nil, SAFEHOUSE_WHY end

    local data = bucket()
    local id = "ev" .. tostring(data.nextId)
    data.nextId = data.nextId + 1

    -- The circle on the map holds the camp, but is not centred on it.
    local mr = E.mapRadius()
    local angle = NPCZ.rand(360) * math.pi / 180
    local off = mr * (0.15 + NPCZ.rand(30) / 100)
    -- Real hours: the NPCZ clock (server uptime).
    local now = NPCZ.clockHours()
    local ev = {
        id = id, tier = tierIndex, by = tostring(by or "?"),
        x = x, y = y, z = z,
        mx = math.floor(x + math.cos(angle) * off), my = math.floor(y + math.sin(angle) * off), mr = mr,
        startH = now, endH = now + E.durationHours(),
        spotId = opts.spotId,
        npcs = {}, loot = {},
        -- The boss rules (health) are already in: nothing to bring up to date.
        bossV = 3,
    }
    local chase = { x = x, y = y, radius = E.chaseRadius() }
    -- In the bucket before anyone is hired: the leader's corpse list is
    -- written as soon as they have a body, and it asks for the bag.
    data.list[id] = ev

    local count = between(tier.count)
    local guns = math.min(count, between(tier.guns))
    local spots = positions and E.pickPositions(positions, count) or spotsAround(x, y, z, tier.camp or 6, count)
    local baseHp = NPCZ.sandboxNumber("NPCHealth", 1, 50, 3)
    local lastErr = nil

    for index = 1, count do
        local leader = index == 1
        -- The boss always has his rifle, even in a melee-only tier.
        local gunner = leader or index <= guns
        local gun = leader and E.BOSS_GUN or (gunner and NPCZ.pick(tier.gunTypes)) or nil
        local melee = NPCZ.pick(tier.melee) or "Base.BaseballBat"
        local spot = spots[index]
        -- Armour: the tier's chances; the boss of the higher tiers wears both.
        local armor = tier.armor or {}
        local boss = leader and tierIndex >= (E.BOSS_ARMOR_TIER or 99)
        local vest = (boss or NPCZ.rand(100) < (tonumber(armor.vest) or 0)) and NPCZ.pick(E.ARMOR.vest.types) or nil
        local helmet = (boss or NPCZ.rand(100) < (tonumber(armor.helmet) or 0)) and NPCZ.pick(E.ARMOR.helmet.types) or nil
        local outfit = NPCZ.pick(leader and tier.leaderOutfits or tier.outfits)
        -- Seen wearing it: an outfit that carries a vest and a helmet.
        if vest then outfit = NPCZ.pick(E.ARMOR_OUTFITS) or outfit end
        local record, err = API.hire({
            x = spot.x, y = spot.y, z = z,
            dir = DIRS[1 + NPCZ.rand(#DIRS)],
            role = E.ROLE,
            owner = E.OWNER_PREFIX .. id,
            label = leader and "Lider do bando" or "Bandido",
            outfit = outfit,
            -- It protects them as a player's clothing does (by body area).
            armor = (vest or helmet) and { vest = vest, helmet = helmet } or nil,
            meta = { event = id, squad = "npcz_" .. id, bandit = true, leader = leader or nil },
            -- A melee-only NPC still has a type on record (the core wants
            -- one); it is never shown, fired or dropped.
            weapon = gun or "Base.Pistol",
            meleeOnly = not gunner,
            -- The leader is the boss: a gun that never runs dry.
            infiniteAmmo = leader or nil,
            -- He shoots from further than his rifle's own range.
            reach = leader and E.BOSS_REACH or nil,
            -- A player fleeing by car: he goes for the tyres first.
            tireShot = leader or nil,
            -- ...and twice as hard to put down.
            hp = baseHp * (tier.hpMul or 1) * (leader and E.BOSS_HP_MUL or 1),
            -- Shots hurt them only from as far as the boss answers.
            hurtReach = E.HURT_REACH,
            -- Gunners keep their rounds for people; the others whack the
            -- walkers that come near.
            order = { move = "patrol", fire = "defend", zombies = not gunner },
            -- Their patrol: a little past the camp.
            wander = { radius = (tier.camp or 6) + 4 },
            -- Their hunt: anyone they are after, anywhere around the event.
            chase = chase,
            food = 4, water = 4,
        })
        if record == nil then
            lastErr = err
            break
        end
        ev.npcs[#ev.npcs + 1] = record.id
        if leader then
            ev.leader = record.id
            ev.loot[record.id] = rollLoot(tier)
        end

        -- What they carry: the melee weapon (what they fight with, or fall
        -- back on), their rounds, a bite to eat. Replaces the core's starter
        -- rounds, so the tier decides.
        local inv = NPCZ.Inventory.of(record)
        inv.list = {}
        local weaponEntry = entryFor(melee, 1)
        if weaponEntry then inv.list[#inv.list + 1] = weaponEntry end
        record.melee = melee
        local ammo = gun and NPCZ.Arms.profile(gun).ammo or nil
        -- The boss never runs dry; his rounds are loot (at least a few,
        -- even in a tier whose others carry none).
        local rounds = between(tier.rounds)
        if leader then rounds = math.max(20, rounds) end
        if ammo and rounds > 0 then
            local ammoEntry = entryFor(ammo, rounds)
            if ammoEntry then inv.list[#inv.list + 1] = ammoEntry end
        end
        local snack = weighted(E.LOOT.food)
        local snackEntry = snack and entryFor(snack[1], 1)
        if snackEntry then inv.list[#inv.list + 1] = snackEntry end
        -- The armour they wear drops on the corpse, worn.
        for _, piece in ipairs({ vest or false, helmet or false }) do
            local pieceEntry = piece and wornEntry(piece) or nil
            if pieceEntry then inv.list[#inv.list + 1] = pieceEntry end
        end
        -- Now and then a roll or two of yarn (E.CARRY_YARN_CHANCE).
        if NPCZ.rand(100) < (E.CARRY_YARN_CHANCE or 0) then
            local yarnEntry = entryFor("Base.Yarn", 1 + NPCZ.rand(2))
            if yarnEntry then inv.list[#inv.list + 1] = yarnEntry end
        end
        -- Re-stamps the body and rewrites the corpse's list (with the bag).
        NPCZ.Inventory.changed(record)
    end

    if #ev.npcs == 0 then
        data.list[id] = nil
        return nil, "nenhum NPC criado (" .. tostring(lastErr) .. ")"
    end

    -- One started: the next one waits a cooldown.
    E.restartCooldown()
    NPCZ.log("evento " .. id .. " iniciado por " .. ev.by .. ": " .. tier.name .. ", "
        .. #ev.npcs .. " NPC(s) em " .. x .. "," .. y .. "," .. z)
    toEveryone("evStart", function(player) return { event = marker(ev, Server.isStaff(player)) } end)
    Server.syncAll()
    return ev, (#ev.npcs < count) and ("so " .. #ev.npcs .. " de " .. count .. " (" .. tostring(lastErr) .. ")") or nil
end

-- ------------------------------------------------------- spots, schedule
--
-- Spots an admin marked (evSpotAdd), kept with the events:
--   bucket.spots = { [id] = { id, name, x, y, z, pos = { { x, y }, ... }, by, at, tier } }
-- `tier`: the tier an event there always is (1-4), or nil/0 for a random one
-- (the default) -- a prison that should always hold the hardest group.
-- `pos` are tiles a person can stand on around the spot, checked when it was
-- marked (the admin stands there, the ground is loaded). So an event can open
-- there later with nobody near: its NPCs are records until someone comes,
-- and their bodies stream in then (NPCZ_13_Bodies).
--
-- The scheduler (E.schedule, every second): automatic events on
-- (EventAutoEnabled, not paused by an admin), fewer events than
-- EventMaxActive, a spot free of an event AND of players (nobody alive within
-- AUTO_CLEAR_TILES: a group never pops up in plain sight, nor on the admin
-- who just marked the spot), the cooldown over -> an event at a random such
-- spot with no safehouse on it, of the spot's tier (random unless the admin fixed one). Every start
-- and every end restarts the cooldown (bucket.nextAutoH, NPCZ real clock).

local SPOT_RADIUS = 8
E.SPOT_RADIUS = SPOT_RADIUS
local SPOT_POSITIONS = 16
local SPOT_MIN_POSITIONS = 3
local RETRY_HOURS = 1 / 60      -- a start that failed is tried again in a minute
-- An automatic event only opens where no living player is this close: past
-- where bodies stream in (SpawnRange/DespawnRange), so nobody watches the
-- group appear.
local AUTO_CLEAR_TILES = 60

local function spotClear(spot)
    return NPCZ.nearestPlayerDistance(spot.x, spot.y, spot.z) > AUTO_CLEAR_TILES
end

-- A safehouse claimed (or resized) over a spot after it was marked.
-- Measured for the widest camp an automatic event can have.
local function spotInSafehouse(spot)
    return NPCZ.safehouseNear(spot.x, spot.y, SPOT_RADIUS + SAFEHOUSE_MARGIN)
end

local function spots()
    local data = bucket()
    if type(data.spots) ~= "table" then data.spots = {} end
    data.nextSpotId = math.floor(tonumber(data.nextSpotId) or 1)
    return data.spots
end

function E.getSpot(id)
    if id == nil then return nil end
    return spots()[tostring(id)]
end

function E.cooldownHours()
    return E.cooldownMinutes() / 60
end

-- An event started or ended: the next automatic one waits a full cooldown
-- from now (a later deadline already set is kept).
function E.restartCooldown()
    local data = bucket()
    local at = NPCZ.clockHours() + E.cooldownHours()
    if (tonumber(data.nextAutoH) or 0) < at then data.nextAutoH = at end
end

function E.autoOn()
    return E.enabled() and E.autoEnabled() and bucket().autoPaused ~= true
end

local function shuffled(list)
    local out = {}
    for index = 1, #list do out[index] = list[index] end
    for index = #out, 2, -1 do
        local other = 1 + NPCZ.rand(index)
        out[index], out[other] = out[other], out[index]
    end
    return out
end

-- `count` standing positions out of a spot's (repeated when it has fewer).
function E.pickPositions(positions, count)
    local mixed = shuffled(positions)
    local out = {}
    for index = 1, count do
        local pos = mixed[((index - 1) % #mixed) + 1]
        out[index] = { x = math.floor(tonumber(pos.x) or 0), y = math.floor(tonumber(pos.y) or 0) }
    end
    return out
end

-- Mark a spot here. Returns the spot, or nil and why.
function E.addSpot(x, y, z, name, by)
    x, y, z = math.floor(tonumber(x) or 0), math.floor(tonumber(y) or 0), math.floor(tonumber(z) or 0)
    if NPCZ.squareAt(x, y, z) == nil then return nil, "chao nao carregado" end
    if NPCZ.safehouseNear(x, y, SPOT_RADIUS + SAFEHOUSE_MARGIN) then return nil, SAFEHOUSE_WHY end
    local found = {}
    for dx = -SPOT_RADIUS, SPOT_RADIUS do
        for dy = -SPOT_RADIUS, SPOT_RADIUS do
            if dx * dx + dy * dy <= SPOT_RADIUS * SPOT_RADIUS and standable(x + dx, y + dy, z) then
                found[#found + 1] = { x = x + dx, y = y + dy }
            end
        end
    end
    if #found < SPOT_MIN_POSITIONS then
        return nil, "pouco espaco livre em volta (" .. #found .. " tiles)"
    end
    found = shuffled(found)
    local pos = {}
    for index = 1, math.min(SPOT_POSITIONS, #found) do pos[index] = found[index] end

    spots()
    local data = bucket()
    local id = "sp" .. tostring(data.nextSpotId)
    data.nextSpotId = data.nextSpotId + 1
    local label = NPCZ.trim(name, 40)
    if label == "" then label = "Local " .. string.sub(id, 3) end
    local spot = { id = id, name = label, x = x, y = y, z = z, pos = pos, by = tostring(by or "?"), at = NPCZ.clockHours() }
    data.spots[id] = spot
    NPCZ.log("local de evento " .. id .. " (" .. label .. ") marcado por " .. spot.by .. " em " .. x .. "," .. y .. "," .. z)
    return spot
end

function E.removeSpot(id)
    local spot = E.getSpot(id)
    if spot == nil then return false end
    spots()[spot.id] = nil
    NPCZ.log("local de evento " .. spot.id .. " (" .. spot.name .. ") removido")
    return true
end

-- The tier events at this spot always are: 1-4, or 0 for random.
function E.setSpotTier(id, tier)
    local spot = E.getSpot(id)
    if spot == nil then return false end
    tier = math.floor(tonumber(tier) or 0)
    -- The mega tier is manual only: a spot can never be fixed to it.
    spot.tier = E.autoTier(tier) and tier or nil
    NPCZ.log("local de evento " .. spot.id .. " (" .. spot.name .. "): dificuldade "
        .. (spot.tier and E.tier(spot.tier).name or "aleatoria"))
    return true
end

function E.renameSpot(id, name)
    local spot = E.getSpot(id)
    local label = NPCZ.trim(name, 40)
    if spot == nil or label == "" then return false end
    spot.name = label
    return true
end

-- The event going on at this spot, if any.
local function eventAt(spotId)
    for _, ev in pairs(events()) do
        if ev.spotId == spotId then return ev end
    end
    return nil
end

function E.startAtSpot(spot, by)
    if spot == nil then return nil, "local nao encontrado" end
    if eventAt(spot.id) then return nil, "ja ha um evento neste local" end
    -- The spot's own tier when it has one; otherwise a random one.
    local tier = tonumber(spot.tier) or 0
    if not E.autoTier(tier) then tier = 0 end
    return E.start(spot.x, spot.y, spot.z, tier, by, { positions = spot.pos, spotId = spot.id })
end

function E.schedule(now)
    if not E.autoOn() then return end
    if E.activeCount() >= E.maxActive() then return end
    local data = bucket()
    if now < (tonumber(data.nextAutoH) or 0) then return end
    local free = {}
    for id, spot in pairs(spots()) do
        if eventAt(id) == nil and spotClear(spot) and not spotInSafehouse(spot) then free[#free + 1] = spot end
    end
    if #free == 0 then return end
    local spot = free[1 + NPCZ.rand(#free)]
    local ev, note = E.startAtSpot(spot, "auto")
    if ev == nil then
        data.nextAutoH = now + RETRY_HOURS
        NPCZ.log("evento automatico em " .. spot.name .. " nao iniciado: " .. tostring(note))
    end
end

-- Everything the admin window shows (staff only).
function E.adminState()
    local data = bucket()
    local now = NPCZ.clockHours()
    local spotRows, free, ready = {}, 0, 0
    for id, spot in pairs(spots()) do
        local ev = eventAt(id)
        local safehouse = spotInSafehouse(spot)
        if ev == nil then
            free = free + 1
            if not safehouse and spotClear(spot) then ready = ready + 1 end
        end
        spotRows[#spotRows + 1] = {
            id = id, name = spot.name, x = spot.x, y = spot.y, z = spot.z,
            n = #(spot.pos or {}), event = ev and ev.id or nil, by = spot.by,
            tier = tonumber(spot.tier) or 0, safehouse = safehouse or nil,
        }
    end
    table.sort(spotRows, function(a, b) return string.lower(a.name) < string.lower(b.name) end)
    local eventRows = {}
    for _, ev in pairs(events()) do
        local spot = ev.spotId and spots()[ev.spotId] or nil
        eventRows[#eventRows + 1] = {
            id = ev.id, tier = ev.tier, n = aliveCount(ev), total = #(ev.npcs or {}),
            x = ev.x, y = ev.y, spot = spot and spot.name or nil, by = ev.by,
            left = math.max(0, (tonumber(ev.endH) or 0) - now),
        }
    end
    table.sort(eventRows, function(a, b) return tostring(a.id) < tostring(b.id) end)
    local nextIn = math.max(0, (tonumber(data.nextAutoH) or 0) - now) * 60
    return {
        spots = spotRows,
        events = eventRows,
        status = {
            enabled = E.enabled(), auto = E.autoEnabled(), paused = data.autoPaused == true,
            active = E.activeCount(), max = E.maxActive(), freeSpots = free, readySpots = ready,
            cooldown = E.cooldownMinutes(), duration = E.durationHours(),
            nextIn = math.ceil(nextIn),
        },
    }
end

-- ---------------------------------------------------------------- the aura

-- A player they go after: alive, a real target (not an invisible or god-mode
-- admin), on their floor.
local function targetable(player, z)
    if NPCZ.invoke(player, "isAlive") == false then return false end
    if NPCZ.invoke(player, "isInvisible") == true then return false end
    if NPCZ.invoke(player, "isGodMod") == true then return false end
    local pz = NPCZ.invoke(player, "getZ") or 0
    return math.abs(pz - (z or 0)) < 1
end

-- Every living member with a body looks around. A player close enough (half
-- the range) or in sight (the whole range) is hunted by the whole group. The
-- boss, with his scope, sees as far as he shoots.
local function aggro(ev, tier)
    local range = tonumber(tier.aggro) or 15
    local near2 = (range / 2) * (range / 2)
    local spotted = nil
    for _, id in ipairs(ev.npcs) do
        local record = R.get(id)
        local zed = isAlive(record) and Bodies.of(id) or nil
        if zed then
            local bx, by, bz = Server.npcPos(record)
            local looks = id == ev.leader and math.max(range, NPCZ.Arms.reachOf(record)) or range
            for _, player in ipairs(Server.playersNear(bx, by, looks)) do
                local user = NPCZ.usernameOf(player)
                if user and targetable(player, bz) then
                    local px, py = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY")
                    local close = px and NPCZ.distance2(px, py, bx, by) <= near2
                    if close or NPCZ.invoke(zed, "CanSee", player) == true then
                        local ok, first = API.setHostile(id, user, AGGRO_GRUDGE_MS)
                        if ok and first then API.say(id, id == ev.leader and "ev_boss_spot" or "ev_spot", true) end
                        spotted = spotted or {}
                        spotted[user] = true
                    end
                end
            end
        end
    end
    -- Whoever the group is already after stays hunted while inside the
    -- chase area, seen or not: running off a few tiles or ducking behind a
    -- wall does not shake them -- only getting out of the area does.
    local area = E.chaseRadius()
    local area2 = area * area
    local now = NPCZ.msNow()
    for _, id in ipairs(ev.npcs) do
        local record = R.get(id)
        if isAlive(record) and record.grudges then
            for user, untilMs in pairs(record.grudges) do
                if (tonumber(untilMs) or 0) > now and not (spotted and spotted[user]) then
                    for _, player in ipairs(NPCZ.players()) do
                        if NPCZ.usernameOf(player) == user then
                            local px, py = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY")
                            if px and targetable(player, ev.z)
                                and NPCZ.distance2(px, py, ev.x + 0.5, ev.y + 0.5) <= area2 then
                                spotted = spotted or {}
                                spotted[user] = true
                            end
                            break
                        end
                    end
                end
            end
        end
    end
    -- One of them saw you (or you are still around): they all know. The
    -- boss, hearing of it first from the others, says his piece too.
    if spotted then
        for _, id in ipairs(ev.npcs) do
            for user in pairs(spotted) do
                local ok, first = API.setHostile(id, user, AGGRO_GRUDGE_MS)
                if ok and first and id == ev.leader then API.say(id, "ev_boss_spot", true) end
            end
        end
    end
end

-- Records hired before the chase area (or the boss's endless rounds)
-- existed, or with another radius in the sandbox: put right once a second,
-- cheap.
local function keepChase(ev)
    local want = E.chaseRadius()
    for _, id in ipairs(ev.npcs) do
        local record = R.get(id)
        if isAlive(record) then
            if record.chase == nil or record.chase.radius ~= want then
                API.setChase(id, { x = ev.x, y = ev.y, radius = want })
            end
            -- Shots hurt them only from as far as the boss answers (it was
            -- any range, hurtFromAfar, for a while).
            if record.hurtReach ~= E.HURT_REACH then
                record.hurtReach = E.HURT_REACH
                record.hurtFromAfar = nil
            end
            -- An event started before the boss rules: his health, once.
            if (tonumber(ev.bossV) or 0) < 1 and id == ev.leader then
                local mul = E.BOSS_HP_MUL
                record.hpMax = NPCZ.clamp((tonumber(record.hpMax) or 3) * mul, 0.5, 100, 6)
                record.hp = NPCZ.clamp((tonumber(record.hp) or 3) * mul, 0.5, record.hpMax, record.hpMax)
                Server.syncAll()
            end
            -- ...and his rifle: whatever he had (a bat in a melee-only
            -- tier), he now has the scoped rifle, endless rounds and reach.
            if (tonumber(ev.bossV) or 0) < 2 and id == ev.leader then
                record.weapon = E.BOSS_GUN
                record.gunEntry = nil
                record.meleeOnly = nil
                record.infiniteAmmo = true
                record.reach = E.BOSS_REACH
                record.order = type(record.order) == "table" and record.order or {}
                record.order.zombies = false
                Bodies.restamp(record)
                Server.syncAll()
            end
            -- ...and his eye for tyres.
            if (tonumber(ev.bossV) or 0) < 3 and id == ev.leader then
                record.tireShot = true
            end
        end
    end
    ev.bossV = 3
end

-- A body near any player: somebody is still around the group.
local function anyBody(ev)
    for _, id in ipairs(ev.npcs) do
        if Bodies.of(id) then return true end
    end
    return false
end

local tickAt = 0
local wasEnabled = true

local function tick()
    local now = NPCZ.msNow()
    if now - tickAt < TICK_MS and now >= tickAt then return end
    tickAt = now
    if not NPCZ.enabled() then return end

    -- Switched off with events still going: they end, the NPCs leave.
    if not E.enabled() then
        if wasEnabled then
            wasEnabled = false
            local list = {}
            for _, ev in pairs(events()) do list[#list + 1] = ev end
            for _, ev in ipairs(list) do E.finish(ev, "disabled") end
        end
        return
    end
    wasEnabled = true

    local realHours = NPCZ.clockHours()
    local ended = nil
    for _, ev in pairs(events()) do
        local tier = E.tier(ev.tier) or E.TIERS[1]
        -- An event from when time was counted otherwise (game hours): its
        -- time starts now, on the real clock.
        if tonumber(ev.endH) == nil then
            ev.startH = realHours
            ev.endH = realHours + E.durationHours()
            ev.startG, ev.endG = nil, nil
        end
        local expired = realHours >= ev.endH
        -- Time up with people around them: overtime, on the real clock.
        if expired and ev.overSince == nil then ev.overSince = realHours end
        if not expired then ev.overSince = nil end
        if aliveCount(ev) == 0 then
            ended = ended or {}
            ended[#ended + 1] = { ev, "cleared" }
        elseif expired and (not anyBody(ev) or realHours >= ev.overSince + OVERTIME_HOURS) then
            ended = ended or {}
            ended[#ended + 1] = { ev, "expired" }
        else
            keepChase(ev)
            local ok, err = pcall(aggro, ev, tier)
            if not ok then NPCZ.err("Events.aggro", err) end
        end
    end
    -- Ended after the walk: finishing takes the event out of the list.
    for _, pair in ipairs(ended or {}) do E.finish(pair[1], pair[2]) end

    -- Events by themselves, at the marked spots.
    local ok, err = pcall(E.schedule, realHours)
    if not ok then NPCZ.err("Events.schedule", err) end
end

Events.OnTick.Add(function()
    local ok, err = pcall(tick)
    if not ok then NPCZ.err("Events.tick", err) end
end)

-- ------------------------------------------------------------ core events

-- ------------------------------------------------------------ kill board
--
-- Bandits each player has killed, over their whole time on the server (it
-- does not reset with the character): saved with the events, in
-- NPCZ_Events.kills = { [username lower] = { u = username, s = steam id or
-- nil, n = kills, at = ms of the last } }. Only event NPCs (meta.bandit):
-- an outpost's keeper or mercenary never counts. The kill goes to whoever
-- hit them last (the core's "died" { killer }).
--
-- Other mods read it (Ranking Z's NPCZ bridge): NPCZ.Events.killTally()
-- hands the table itself -- read it, never write to it.

local function killTally()
    local data = bucket()
    if type(data.kills) ~= "table" then data.kills = {} end
    return data.kills
end

function E.killTally()
    return killTally()
end

local function creditKill(user, record)
    local tally = killTally()
    local key = string.lower(tostring(user))
    local row = tally[key]
    if type(row) ~= "table" then
        row = { n = 0 }
        tally[key] = row
    end
    row.u = tostring(user)
    row.n = (tonumber(row.n) or 0) + 1
    row.at = NPCZ.msNow()
    for _, player in ipairs(NPCZ.players()) do
        if NPCZ.usernameOf(player) == row.u then
            -- The same Steam id reading Ranking Z makes, so the rows meet.
            local steamId = NPCZ.invoke(player, "getSteamID")
            if tonumber(steamId) and tonumber(steamId) ~= 0 then
                row.s = tostring(steamId)
                -- RZ_AccountLookup (Storm, servidor): a mesma chave de hoje, ou o SteamID exato quando essa chave ja pertence a outro SteamID (getSteamID() perde digitos no Lua).
                if RZ_SteamIdForKey then
                    local okKey, part = pcall(RZ_SteamIdForKey, player)
                    if okKey and part then row.s = tostring(part) end
                end
            end
            local what = record.meta and record.meta.leader and "Lider do bando eliminado" or "Bandido eliminado"
            Server.toast(player, what .. " (total: " .. row.n .. ").", 200, 230, 255)
            break
        end
    end
    NPCZ.log(row.u .. " eliminou " .. tostring(record.name) .. " (" .. tostring(record.id) .. "), total " .. row.n)
end

R.listen(function(event, record, detail)
    if event ~= "died" or record == nil or record.meta == nil then return end
    if record.meta.bandit == true and type(detail) == "table" and detail.killer then
        creditKill(detail.killer, record)
    end
    local ev = E.get(record.meta.event)
    if ev == nil then return end
    -- One fewer on the map's count. The last one ends the event on the
    -- next tick (with its own message), so not for that one.
    if aliveCount(ev) > 0 then broadcastList() end
    -- The leader fell: the rest are furious, and whoever is near hears it.
    if ev.leader == record.id then
        local x, y = record.x, record.y
        for _, id in ipairs(ev.npcs) do
            if id ~= record.id and isAlive(R.get(id)) then API.say(id, "ev_leader_down", true) end
        end
        for _, player in ipairs(Server.playersNear(x, y, 40)) do
            Server.toast(player, "O lider do bando caiu! A mochila dele esta no corpo.", 255, 210, 120)
        end
    end
end)

-- Somebody who walks up without being hunted (an invisible admin) is warned
-- off rather than greeted.
API.addGreeter(function(record)
    if record.meta and record.meta.bandit then return "ev_warn" end
    return nil
end)

-- ------------------------------------------------------------------- wire

local COMMANDS = {
    evStart = true, evStop = true, evList = true, evClear = true, evAdmin = true,
    evSpotAdd = true, evSpotDel = true, evSpotRename = true, evSpotStart = true, evSpotTier = true,
    evAutoPause = true, evAutoNow = true,
}

-- Staff commands answer with the whole admin state, so an open window is
-- always up to date after whatever was just done.
local function sendAdminState(player)
    Server.toPlayer(player, "evAdmin", E.adminState())
end

local function startedToast(player, ev, note)
    local tier = E.tier(ev.tier)
    Server.toast(player, "Evento " .. ev.id .. " (" .. tier.name .. ") iniciado com "
        .. #ev.npcs .. " NPC(s)" .. (note and (" - " .. note) or "") .. ".", 160, 255, 160)
end

local function onClientCommand(module, command, player, args)
    if module ~= NPCZ.MODULE or not COMMANDS[command] then return end
    args = type(args) == "table" and args or {}

    if command == "evList" then
        Server.toPlayer(player, "evList", { events = markersFor(player) })
        return
    end

    if not Server.isStaff(player) then
        return Server.toast(player, "Sem permissao.", 255, 120, 120)
    end
    local by = NPCZ.usernameOf(player)

    -- These work with the event system switched off too: the window shows
    -- why nothing runs, and leftovers are most likely right after it was
    -- switched off.
    if command == "evAdmin" then return sendAdminState(player) end
    if command == "evClear" then
        local dropped, removed = E.clearAll(by)
        Server.toast(player, "Eventos limpos: " .. dropped .. " evento(s), "
            .. removed .. " NPC(s) de evento removido(s).", 160, 255, 160)
        return sendAdminState(player)
    end
    if command == "evSpotDel" then
        if E.removeSpot(args.id) then
            Server.toast(player, "Local removido.", 220, 220, 220)
        else
            Server.toast(player, "Local nao encontrado.", 255, 140, 140)
        end
        return sendAdminState(player)
    end
    if command == "evSpotRename" then
        if not E.renameSpot(args.id, args.name) then
            Server.toast(player, "Nome invalido ou local nao encontrado.", 255, 140, 140)
        end
        return sendAdminState(player)
    end
    if command == "evSpotTier" then
        if E.setSpotTier(args.id, args.tier) then
            local tier = E.tier(tonumber(args.tier) or 0)
            Server.toast(player, "Dificuldade do local: " .. (tier and tier.name or "aleatoria") .. ".", 220, 220, 220)
        else
            Server.toast(player, "Local nao encontrado.", 255, 140, 140)
        end
        return sendAdminState(player)
    end
    if command == "evAutoPause" then
        bucket().autoPaused = args.paused == true
        Server.toast(player, args.paused == true and "Eventos automaticos pausados." or "Eventos automaticos retomados.",
            220, 220, 220)
        NPCZ.log("eventos automaticos " .. (args.paused == true and "pausados" or "retomados") .. " por " .. tostring(by))
        return sendAdminState(player)
    end

    if not E.enabled() then
        Server.toast(player, "Eventos de NPC estao desligados no sandbox.", 255, 140, 140)
        return sendAdminState(player)
    end

    if command == "evSpotAdd" then
        local spot, why = E.addSpot(args.x, args.y, args.z, args.name, by)
        if spot == nil then
            Server.toast(player, "Local nao marcado: " .. tostring(why), 255, 140, 140)
        else
            Server.toast(player, "Local de evento \"" .. spot.name .. "\" marcado (" .. #spot.pos .. " posicoes).", 160, 255, 160)
        end
        return sendAdminState(player)
    end
    if command == "evSpotStart" then
        local ev, note = E.startAtSpot(E.getSpot(args.id), by)
        if ev == nil then
            Server.toast(player, "Evento nao iniciado: " .. tostring(note), 255, 140, 140)
        else
            startedToast(player, ev, note)
        end
        return sendAdminState(player)
    end
    if command == "evAutoNow" then
        -- The cooldown is skipped; the limit and a free spot still count.
        bucket().nextAutoH = 0
        Server.toast(player, "Proximo evento automatico liberado agora.", 220, 220, 220)
        return sendAdminState(player)
    end

    if command == "evStart" then
        local ev, note = E.start(args.x, args.y, args.z, args.tier, by)
        if ev == nil then
            return Server.toast(player, "Evento nao iniciado: " .. tostring(note), 255, 140, 140)
        end
        return startedToast(player, ev, note)
    end

    if command == "evStop" then
        local ev = E.get(args.id)
        if ev == nil then
            broadcastList()
            Server.toast(player, "Evento nao encontrado.", 255, 140, 140)
            return sendAdminState(player)
        end
        E.finish(ev, "admin")
        Server.toast(player, "Evento " .. ev.id .. " encerrado.", 220, 220, 220)
        return sendAdminState(player)
    end
end

Events.OnClientCommand.Add(onClientCommand)
