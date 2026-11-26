-- NPCZ: hunger and thirst.
--
-- Needs burn against the NPCZ clock (NPCZ_10_Store): REAL hours the server
-- has been up. A real day is a day of food, water and wages whatever the
-- server's day length, and a night the server was down costs nothing. Every
-- "hour" below is one of those. An NPC eats
-- out of its own stores; when the stores run out it gets hungry, then
-- refuses to work, then leaves. Keeping somebody fed is the standing cost of
-- having them.
--
-- The pantry is on the RECORD, never in the body's inventory: the body is
-- destroyed every time the last player walks away, and with it anything it
-- was carrying.

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.Needs = NPCZ.Needs or {}

local N = NPCZ.Needs
local R = NPCZ.Registry

-- ------------------------------------------------------------------ trust

-- Trust (0-100) grows while an NPC serves the same faction fed and paid,
-- and makes them need less: at full trust they eat and drink TrustMaxSaving
-- percent less. Hungry is fine; starving or unpaid wears it down twice as
-- fast as it grew. A new faction (the outpost changed hands) starts over.
function N.trustSaving(record)
    local trust = NPCZ.clamp(record and record.trust, 0, 100, 0)
    local most = NPCZ.sandboxNumber("TrustMaxSaving", 0, 90, 50)
    return trust / 100 * most / 100
end

-- Trust also buys patience: at full trust they hold out TrustGraceBonus
-- percent longer starving or unpaid before leaving (scaled in between).
function N.trustGrace(record)
    local trust = NPCZ.clamp(record and record.trust, 0, 100, 0)
    local bonus = NPCZ.sandboxNumber("TrustGraceBonus", 0, 400, 100)
    return 1 + trust / 100 * bonus / 100
end

-- A veteran: trust at or past TrustVeteranAt. Shown to everyone (name tag,
-- panels).
function N.isVeteran(record)
    local trust = NPCZ.clamp(record and record.trust, 0, 100, 0)
    return trust >= NPCZ.sandboxNumber("TrustVeteranAt", 1, 100, 75)
end

local function starvingGrace(record)
    return NPCZ.sandboxNumber("StarvingGraceRealHours", 1, 720, NPCZ.STARVING_GRACE_HOURS) * N.trustGrace(record)
end

local function unpaidGrace(record)
    return NPCZ.sandboxNumber("UnpaidGraceRealHours", 1, 720, 24) * N.trustGrace(record)
end

local function growTrust(record, elapsed, hours)
    local faction = record.meta and record.meta.factionId
    if faction ~= nil then
        faction = tostring(faction)
        if record.trustFaction ~= nil and record.trustFaction ~= faction then record.trust = 0 end
        record.trustFaction = faction
    end
    local days = NPCZ.sandboxNumber("TrustRealDaysToMax", 1, 365, 10)
    local step = elapsed / (days * 24) * 100
    local trust = NPCZ.clamp(record.trust, 0, 100, 0)
    if record.state == NPCZ.STATE.STARVING or record.unpaidSinceHour then
        trust = trust - step * 2
    else
        trust = trust + step
    end
    record.trust = NPCZ.clamp(trust, 0, 100, 0)
end

-- ------------------------------------------------------------------ wages

-- Dollars a day an NPC costs (sandbox DailyWage; 0 = they work for food).
-- Paid out of the wallet, cash handed over in the interaction panel, a
-- little every hour. With the wallet empty they stop working and, after
-- UnpaidGraceRealHours, leave.
function N.wage()
    return math.floor(NPCZ.sandboxNumber("DailyWage", 0, 10000, 0))
end

-- Real days the wallet still pays for; nil with no wage.
function N.walletDays(record)
    local wage = N.wage()
    if wage <= 0 then return nil end
    return (tonumber(record and record.wallet) or 0) / wage
end

-- Pay `elapsed` hours. Returns true when they just walked off unpaid.
local function payWage(record, elapsed, hours)
    local wage = N.wage()
    if wage <= 0 then
        record.unpaidSinceHour = nil
        return false
    end
    local cost = elapsed * wage / 24
    local wallet = tonumber(record.wallet) or 0
    if wallet >= cost then
        record.wallet = wallet - cost
        record.unpaidSinceHour = nil
        return false
    end
    record.wallet = 0
    record.unpaidSinceHour = record.unpaidSinceHour or hours
    if (hours - record.unpaidSinceHour) >= unpaidGrace(record) then
        R.markGone(record, "sem pagamento")
        return true
    end
    return false
end

-- Cash into the wallet (dollars). Being paid again ends the unpaid clock.
function N.pay(record, dollars)
    if record == nil then return 0 end
    local amount = math.floor(NPCZ.clamp(dollars, 0, 1e7, 0))
    record.wallet = (tonumber(record.wallet) or 0) + amount
    if amount > 0 then record.unpaidSinceHour = nil end
    return amount
end

-- ------------------------------------------------------------------ rates

-- Points an hour, after trust: rates(record).
local function rates(record)
    local keep = 1 - (record and N.trustSaving(record) or 0)
    return
        NPCZ.sandboxNumber("HungerPerRealHour", 0, 50, 3.0) * keep,
        NPCZ.sandboxNumber("ThirstPerRealHour", 0, 50, 4.0) * keep
end

-- Eat or drink from the pantry, one unit at a time, only while the need is
-- actually low. A full NPC does not touch the stores.
-- The pantry is dry but the inventory has food or water in it
-- (NPCZ_19_Inventory): one item's worth goes into the pantry.
local function refill(record, kind)
    local Inv = NPCZ.Inventory
    if Inv == nil then return false end
    local units = Inv.unpack(record, kind)
    if units <= 0 then return false end
    local pantry = record.supplies
    pantry[kind] = math.min(NPCZ.SUPPLY_CAP, (pantry[kind] or 0) + units)
    return true
end

local function consume(record)
    local usedFood, usedWater = 0, 0
    local pantry = record.supplies
    if record.food <= (NPCZ.NEED_MAX - NPCZ.FOOD_UNIT_VALUE) and (pantry.food or 0) <= 0 then
        refill(record, "food")
    end
    if record.water <= (NPCZ.NEED_MAX - NPCZ.WATER_UNIT_VALUE) and (pantry.water or 0) <= 0 then
        refill(record, "water")
    end

    while record.food <= (NPCZ.NEED_MAX - NPCZ.FOOD_UNIT_VALUE) and (pantry.food or 0) > 0 do
        pantry.food = pantry.food - 1
        record.food = math.min(NPCZ.NEED_MAX, record.food + NPCZ.FOOD_UNIT_VALUE)
        usedFood = usedFood + 1
    end

    while record.water <= (NPCZ.NEED_MAX - NPCZ.WATER_UNIT_VALUE) and (pantry.water or 0) > 0 do
        pantry.water = pantry.water - 1
        record.water = math.min(NPCZ.NEED_MAX, record.water + NPCZ.WATER_UNIT_VALUE)
        usedWater = usedWater + 1
    end

    return usedFood, usedWater
end

function N.worst(record)
    return math.min(tonumber(record.food) or 0, tonumber(record.water) or 0)
end

-- What the record's state should be, from its needs alone.
local function stateFor(record)
    local worst = N.worst(record)
    if worst <= NPCZ.NEED_STARVING_AT then return NPCZ.STATE.STARVING end
    if worst <= NPCZ.NEED_HUNGRY_AT then return NPCZ.STATE.HUNGRY end
    return NPCZ.STATE.ACTIVE
end

-- Advance one record. Returns true when something worth syncing changed.
function N.tick(record)
    if record == nil then return false end
    if record.state == NPCZ.STATE.DEAD or record.state == NPCZ.STATE.GONE then return false end

    -- A story character (NPCZ_40_Chars) never gets hungry, thirsty or unpaid.
    if record.noNeeds then
        record.food, record.water = NPCZ.NEED_MAX, NPCZ.NEED_MAX
        record.lastNeedsHour = NPCZ.clockHours()
        record.starvingSinceHour, record.unpaidSinceHour = nil, nil
        local before = record.state
        R.setState(record, NPCZ.STATE.ACTIVE, "personagem")
        return record.state ~= before
    end

    local hours = NPCZ.clockHours()
    local last = tonumber(record.lastNeedsHour) or hours
    local elapsed = hours - last
    -- A new world, or a save loaded backwards: re-anchor instead of
    -- burning (or refunding) a month of food in one tick.
    if elapsed <= 0 or elapsed > 720 then
        record.lastNeedsHour = hours
        return false
    end

    local hungerRate, thirstRate = rates(record)
    local beforeState = record.state
    local beforeFood = record.food
    local wasUnpaid = record.unpaidSinceHour ~= nil

    growTrust(record, elapsed, hours)
    if payWage(record, elapsed, hours) then return true end

    record.food = NPCZ.clamp(record.food - elapsed * hungerRate, 0, NPCZ.NEED_MAX, 0)
    record.water = NPCZ.clamp(record.water - elapsed * thirstRate, 0, NPCZ.NEED_MAX, 0)
    record.lastNeedsHour = hours

    consume(record)

    local wanted = stateFor(record)
    if wanted == NPCZ.STATE.STARVING then
        record.starvingSinceHour = record.starvingSinceHour or hours
        if (hours - record.starvingSinceHour) >= starvingGrace(record) then
            R.markGone(record, "fome")
            return true
        end
    else
        record.starvingSinceHour = nil
    end

    R.setState(record, wanted, "necessidades")

    -- A fed NPC heals slowly: 3% of their health an hour, never while
    -- starving. record.hp is the NPC's health; the body's is only a buffer
    -- (NPCZ_13_Bodies.watchHealth).
    local maxHp = tonumber(record.hpMax) or 3
    if wanted ~= NPCZ.STATE.STARVING and (tonumber(record.hp) or maxHp) < maxHp then
        record.hp = math.min(maxHp, (tonumber(record.hp) or maxHp) + maxHp * 0.03 * elapsed)
    end

    -- Only a new state is news worth a sync; the numbers ride the heartbeat.
    return record.state ~= beforeState or wasUnpaid ~= (record.unpaidSinceHour ~= nil)
end

-- Put supplies in the pantry. Returns what was actually accepted, which is
-- less than asked for when the pantry is full.
function N.supply(record, food, water)
    if record == nil then return 0, 0 end
    local pantry = record.supplies
    local wantFood = math.floor(NPCZ.clamp(food, 0, 10000, 0))
    local wantWater = math.floor(NPCZ.clamp(water, 0, 10000, 0))

    local roomFood = math.max(0, NPCZ.SUPPLY_CAP - (pantry.food or 0))
    local roomWater = math.max(0, NPCZ.SUPPLY_CAP - (pantry.water or 0))

    local tookFood = math.min(wantFood, roomFood)
    local tookWater = math.min(wantWater, roomWater)

    pantry.food = (pantry.food or 0) + tookFood
    pantry.water = (pantry.water or 0) + tookWater

    consume(record)

    if record.state ~= NPCZ.STATE.DEAD and record.state ~= NPCZ.STATE.GONE then
        local wanted = stateFor(record)
        if wanted ~= NPCZ.STATE.STARVING then record.starvingSinceHour = nil end
        R.setState(record, wanted, "abastecido")
    end

    return tookFood, tookWater
end

-- How long, in real hours, before this NPC gets hungry and before they walk
-- off, counting what is in the pantry (they eat it unit by unit as the need
-- drops). nil means "never" (a rate of 0) or "not applicable" (dead, gone).
--   { foodHours, waterHours, hungryInHours, leavesInHours }
-- foodHours / waterHours: until that need alone reaches NEED_HUNGRY_AT.
function N.forecast(record)
    if record == nil then return nil end
    if record.state == NPCZ.STATE.DEAD or record.state == NPCZ.STATE.GONE then return nil end
    local hungerRate, thirstRate = rates(record)
    local pantry = { food = (record.supplies or {}).food or 0, water = (record.supplies or {}).water or 0 }
    -- What they carry is eaten too, once the pantry is empty.
    if NPCZ.Inventory then
        local food, water = NPCZ.Inventory.units(record)
        pantry.food, pantry.water = pantry.food + food, pantry.water + water
    end

    local function hoursTo(level, current, units, unitValue, rate)
        if rate <= 0 then return nil end
        local points = (tonumber(current) or 0) + (tonumber(units) or 0) * unitValue
        return math.max(0, (points - level) / rate)
    end

    local foodHours = hoursTo(NPCZ.NEED_HUNGRY_AT, record.food, pantry.food, NPCZ.FOOD_UNIT_VALUE, hungerRate)
    local waterHours = hoursTo(NPCZ.NEED_HUNGRY_AT, record.water, pantry.water, NPCZ.WATER_UNIT_VALUE, thirstRate)
    local hungryIn = foodHours
    if waterHours and (hungryIn == nil or waterHours < hungryIn) then hungryIn = waterHours end

    local grace = starvingGrace(record)
    local leavesIn = nil
    if record.state == NPCZ.STATE.STARVING and record.starvingSinceHour then
        leavesIn = math.max(0, grace - (NPCZ.clockHours() - record.starvingSinceHour))
    else
        local foodStarve = hoursTo(NPCZ.NEED_STARVING_AT, record.food, pantry.food, NPCZ.FOOD_UNIT_VALUE, hungerRate)
        local waterStarve = hoursTo(NPCZ.NEED_STARVING_AT, record.water, pantry.water, NPCZ.WATER_UNIT_VALUE, thirstRate)
        local starveIn = foodStarve
        if waterStarve and (starveIn == nil or waterStarve < starveIn) then starveIn = waterStarve end
        if starveIn then leavesIn = starveIn + grace end
    end

    -- Unpaid: they leave when the grace runs out, if hunger does not
    -- send them first.
    if record.unpaidSinceHour then
        local unpaidLeaves = math.max(0, unpaidGrace(record) - (NPCZ.clockHours() - record.unpaidSinceHour))
        if leavesIn == nil or unpaidLeaves < leavesIn then leavesIn = unpaidLeaves end
    end

    local walletDays = N.walletDays(record)
    return {
        foodHours = foodHours,
        waterHours = waterHours,
        hungryInHours = hungryIn,
        leavesInHours = leavesIn,
        walletDays = walletDays,
    }
end

-- Can this NPC do its job right now? The one question consumer mods ask.
function N.canWork(record)
    if record == nil then return false, "sem_npc" end
    if record.state == NPCZ.STATE.DEAD then return false, "morto" end
    if record.state == NPCZ.STATE.GONE then return false, "abandonou" end
    if record.state == NPCZ.STATE.STARVING then return false, "faminto" end
    if record.unpaidSinceHour then return false, "sem_pagamento" end
    return true, record.state
end
