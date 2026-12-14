-- NPCZ: where the people are kept.
--
-- One global ModData bucket, owned by the server (or by the single-player
-- process, which is the same thing here). Bodies come and go with the
-- players; this table is what survives a restart.
--
--   { schemaVersion, nextId, records = { [id] = record } }
--
-- Nothing in this file touches the world.

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.Store = NPCZ.Store or {}

local S = NPCZ.Store
local state = nil

local function blank()
    return { schemaVersion = NPCZ.SCHEMA_VERSION, nextId = 1, records = {} }
end

-- A record read back from a save is data, not code: every field is clamped
-- back into range before anything uses it.
-- The inventory (NPCZ_19_Inventory): item snapshots, each field checked
-- for type and range, so a hand-edited or damaged save cannot carry
-- anything but numbers and short strings.
local function num(value, low, high)
    if value == nil then return nil end
    return NPCZ.clamp(value, low, high, nil)
end

-- A weapon's parts: { { t, c }, ... }, or nil.
local function sanitizeParts(parts)
    if type(parts) ~= "table" then return nil end
    local out = {}
    for _, one in ipairs(parts) do
        if #out >= 8 then break end
        if type(one) == "table" and type(one.t) == "string" and one.t ~= "" then
            out[#out + 1] = { t = NPCZ.trim(one.t, 96), c = num(one.c, 0, 1000) }
        end
    end
    return #out > 0 and out or nil
end

-- One item snapshot (NPCZ_07_Items), or nil.
local function sanitizeEntry(entry)
    if type(entry) ~= "table" or type(entry.t) ~= "string" or entry.t == "" then return nil end
    return {
        t = NPCZ.trim(entry.t, 96),
        n = math.floor(NPCZ.clamp(entry.n, 1, 10000, 1)),
        w = NPCZ.clamp(entry.w, 0, 100, 0.1),
        nm = NPCZ.trim(entry.nm or entry.t, 80),
        c = num(entry.c, 0, 1000),
        a = num(entry.a, 0, 1e6),
        h = num(entry.h, -10, 10),
        f = num(entry.f, 0, 100),
        ft = entry.ft and NPCZ.trim(entry.ft, 40) or nil,
        fc = num(entry.fc, 0, 1000),
        d = num(entry.d, 0, 1),
        ca = entry.ca and math.floor(NPCZ.clamp(entry.ca, 0, 1000, 0)) or nil,
        cl = entry.cl == true or nil,
        fu = entry.fu and math.floor(NPCZ.clamp(entry.fu, 0, 4, 0)) or nil,
        wu = entry.wu and math.floor(NPCZ.clamp(entry.wu, 0, 4, 0)) or nil,
        -- the item's own ModData, plain values only (NPCZ_07_Items)
        md = type(entry.md) == "table" and NPCZ.Items.plainData(entry.md) or nil,
        -- repairs, head and edge wear, chamber, jam, fire mode, and the
        -- weapon's parts with their wear (NPCZ_07_Items)
        r = entry.r and math.floor(NPCZ.clamp(entry.r, 0, 1000, 0)) or nil,
        hr = entry.hr and math.floor(NPCZ.clamp(entry.hr, 0, 1000, 0)) or nil,
        hc = num(entry.hc, 0, 1000),
        sh = num(entry.sh, 0, 100),
        rc = entry.rc == true or nil,
        jm = entry.jm == true or nil,
        fm = entry.fm and NPCZ.trim(entry.fm, 32) or nil,
        wp = sanitizeParts(entry.wp),
        -- a weapon: "gun" or "melee"; and a service weapon (issued at hire,
        -- never handed out -- NPCZ_19_Inventory)
        k = (entry.k == "gun" or entry.k == "melee") and entry.k or nil,
        iss = entry.iss == true or nil,
    }
end

local function sanitizeInv(inv)
    if type(inv) ~= "table" then return nil end
    local list = {}
    for _, entry in ipairs(type(inv.list) == "table" and inv.list or {}) do
        local clean = #list < 200 and sanitizeEntry(entry) or nil
        if clean then list[#list + 1] = clean end
    end
    return { list = list, rev = math.floor(NPCZ.clamp(inv.rev, 0, 1e9, 0)), started = inv.started == true,
        medStarted = inv.medStarted == true }
end

-- The engine's persistent outfit id is a signed int, and its sign bit is the
-- "female" flag: every woman's id is NEGATIVE. Clamping it to 1.. turned it
-- into 1 on the next load, so after a restart the clerk was dressed in a
-- different outfit than the saved body waiting in the ground. 1 is also what
-- earlier builds wrote over every negative id: that value is a corruption,
-- not a look, so it is dropped and the next spawn rolls and keeps a real one.
local function outfitPidOf(value)
    local n = tonumber(value)
    if n == nil then return nil end
    n = math.floor(n)
    if n == 0 or n == 1 or n < -2147483648 or n > 2147483647 then return nil end
    return n
end

local function sanitize(record)
    if type(record) ~= "table" then return nil end
    local id = NPCZ.trim(record.id, 64)
    if id == "" then return nil end

    local clean = {
        id = id,
        name = NPCZ.trim(record.name, 40),
        female = record.female == true,
        skin = math.floor(NPCZ.clamp(record.skin, 1, 5, 1)),
        hair = NPCZ.trim(record.hair, 40),
        -- a custom look (NPCZ_40_Chars): beard model, hair colour index
        beard = record.beard and NPCZ.trim(record.beard, 40) or nil,
        hairColor = tonumber(record.hairColor) and math.floor(NPCZ.clamp(record.hairColor, 1, 32, 1)) or nil,
        -- a story character (NPCZ_40_Chars): no greetings of the core (they
        -- speak their own lines), no hunger or wage, no harm taken
        quiet = record.quiet == true or nil,
        noNeeds = record.noNeeds == true or nil,
        immortal = record.immortal == true or nil,
        outfit = NPCZ.trim(record.outfit, 40),
        -- the clothes the first body rolled inside that outfit (NPCZ_13_Bodies)
        outfitPid = outfitPidOf(record.outfitPid),
        role = NPCZ.trim(record.role, 40),
        label = NPCZ.trim(record.label, 60),
        owner = NPCZ.trim(record.owner, 96),
        meta = type(record.meta) == "table" and NPCZ.deepCopy(record.meta) or {},

        x = math.floor(NPCZ.clamp(record.x, -10000000, 10000000, 0)),
        y = math.floor(NPCZ.clamp(record.y, -10000000, 10000000, 0)),
        z = math.floor(NPCZ.clamp(record.z, 0, 32, 0)),
        dir = NPCZ.trim(record.dir, 2),

        hp = NPCZ.clamp(record.hp, 0.5, 100, 2.5),
        state = NPCZ.trim(record.state, 16),

        food = NPCZ.clamp(record.food, 0, NPCZ.NEED_MAX, NPCZ.NEED_MAX),
        water = NPCZ.clamp(record.water, 0, NPCZ.NEED_MAX, NPCZ.NEED_MAX),
        supplies = {
            food = math.floor(NPCZ.clamp(record.supplies and record.supplies.food, 0, NPCZ.SUPPLY_CAP, 0)),
            water = math.floor(NPCZ.clamp(record.supplies and record.supplies.water, 0, NPCZ.SUPPLY_CAP, 0)),
        },

        -- NPCZ clock hours (S.clockHours); before clock 2 these were game
        -- hours, and are dropped below so every timer starts over.
        clockV = record.clockV,
        lastNeedsHour = NPCZ.clamp(record.lastNeedsHour, 0, 1e9, 0),
        starvingSinceHour = tonumber(record.starvingSinceHour) or nil,
        -- trust (0-100) and the faction it was earned with; the wallet in
        -- dollars and since when it has been empty (NPCZ_12_Needs)
        trust = NPCZ.clamp(record.trust, 0, 100, 0),
        trustFaction = record.trustFaction and NPCZ.trim(record.trustFaction, 64) or nil,
        wallet = NPCZ.clamp(record.wallet, 0, 1e7, 0),
        unpaidSinceHour = tonumber(record.unpaidSinceHour) or nil,
        -- standing orders (NPCZ_18_Orders)
        order = type(record.order) == "table" and {
            move = NPCZ.trim(record.order.move, 16) ~= "" and NPCZ.trim(record.order.move, 16) or nil,
            fire = NPCZ.trim(record.order.fire, 16) ~= "" and NPCZ.trim(record.order.fire, 16) or nil,
            zombies = (record.order.zombies == true or record.order.zombies == false) and record.order.zombies or nil,
        } or nil,
        createdAt = NPCZ.clamp(record.createdAt, 0, 1e15, 0),
        diedAt = tonumber(record.diedAt) or nil,

        weapon = NPCZ.trim(record.weapon, 64),
        -- the gun in hand when a player gave it (its state; nil: the service
        -- weapon they were hired with), and the melee weapon they reach for
        -- when the rounds run out (NPCZ_19_Inventory)
        gunEntry = sanitizeEntry(record.gunEntry),
        melee = record.melee and NPCZ.trim(record.melee, 96) or nil,
        meleeOnly = record.meleeOnly == true or nil,
        infiniteAmmo = record.infiniteAmmo == true or nil,
        reach = tonumber(record.reach) and math.floor(NPCZ.clamp(record.reach, 1, 80, 20)) or nil,
        tireShot = record.tireShot == true or nil,
        hurtReach = tonumber(record.hurtReach) and math.floor(NPCZ.clamp(record.hurtReach, 1, 200, 30)) or nil,
        damageCut = tonumber(record.damageCut) and NPCZ.clamp(record.damageCut, 0, 0.9, 0) or nil,
        armor = NPCZ.armorOf(record.armor),
        hpMax = NPCZ.clamp(record.hpMax, 0.5, 100, 0),
        -- username -> real ms until which they are shot on sight. Grudges
        -- are about the moment; a restart forgets them on purpose.
        grudges = {},
        -- where they were posted; wander areas are measured around it
        home = type(record.home) == "table" and {
            x = math.floor(NPCZ.clamp(record.home.x, -10000000, 10000000, 0)),
            y = math.floor(NPCZ.clamp(record.home.y, -10000000, 10000000, 0)),
            z = math.floor(NPCZ.clamp(record.home.z, 0, 32, 0)),
        } or nil,
        wander = type(record.wander) == "table" and NPCZ.deepCopy(record.wander) or nil,
        chase = NPCZ.chaseArea(record.chase),
        gseq = math.floor(NPCZ.clamp(record.gseq, 0, 1e9, 0)),
        defend = type(record.defend) == "table" and NPCZ.deepCopy(record.defend) or nil,
        spare = type(record.spare) == "table" and NPCZ.deepCopy(record.spare) or nil,
        inv = sanitizeInv(record.inv),
        hunted = record.hunted == true,
        -- walkers this NPC shot dead (NPCZ_17_Combat)
        kills = math.floor(NPCZ.clamp(record.kills, 0, 1e9, 0)),
    }

    if clean.name == "" then clean.name = NPCZ.Appearance.randomName(clean.female) end
    if clean.role == "" then clean.role = "guard" end
    if clean.dir == "" then clean.dir = "S" end
    if clean.state == "" then clean.state = NPCZ.STATE.ACTIVE end
    -- Records from before weapons, health caps and homes existed.
    if clean.weapon == "" then clean.weapon = NPCZ.Arms.forRole(clean.role) end
    if clean.hpMax <= 0 then clean.hpMax = NPCZ.sandboxNumber("NPCHealth", 1, 50, 3) end
    if clean.hp > clean.hpMax then clean.hp = clean.hpMax end
    if clean.home == nil then clean.home = { x = clean.x, y = clean.y, z = clean.z } end
    -- Timers from the game clock mean nothing on the real one: anchored
    -- again (the next needs tick), a starving or unpaid spell starts over.
    if clean.clockV ~= NPCZ.CLOCK_VERSION then
        clean.lastNeedsHour = nil
        clean.starvingSinceHour = nil
        clean.unpaidSinceHour = nil
        clean.clockV = NPCZ.CLOCK_VERSION
    end
    return clean
end

function S.load()
    if state ~= nil then return state end
    local bucket = nil
    if ModData and ModData.getOrCreate then
        local ok, result = pcall(ModData.getOrCreate, NPCZ.STORE_KEY)
        if ok then bucket = result end
    end
    if type(bucket) ~= "table" then
        NPCZ.err("Store.load", "ModData indisponivel; os NPCs nao serao salvos nesta sessao")
        state = blank()
        return state
    end

    if type(bucket.records) ~= "table" then
        bucket.schemaVersion = NPCZ.SCHEMA_VERSION
        bucket.nextId = tonumber(bucket.nextId) or 1
        bucket.records = {}
    end

    local kept = {}
    local highest = 0
    for id, record in pairs(bucket.records) do
        local clean = sanitize(record)
        if clean then
            kept[clean.id] = clean
            local numeric = tonumber(tostring(clean.id):match("(%d+)$") or "")
            if numeric and numeric > highest then highest = numeric end
        else
            NPCZ.log("registro descartado na carga: " .. tostring(id))
        end
    end
    bucket.records = kept
    bucket.nextId = math.max(tonumber(bucket.nextId) or 1, highest + 1)
    bucket.schemaVersion = NPCZ.SCHEMA_VERSION

    state = bucket
    NPCZ.log("estado carregado: " .. tostring(S.count()) .. " NPC(s)")
    return state
end

function S.get()
    return S.load()
end

function S.records()
    return S.load().records
end

function S.count()
    local n = 0
    for _ in pairs(S.load().records) do n = n + 1 end
    return n
end

function S.nextId()
    local bucket = S.load()
    local id
    repeat
        id = "npcz_" .. tostring(bucket.nextId or 1)
        bucket.nextId = (tonumber(bucket.nextId) or 1) + 1
    until bucket.records[id] == nil
    return id
end

-- ------------------------------------------------------------------ clock

-- The NPCZ clock: REAL hours this world's server has been running. Needs,
-- wages and their graces run on it (NPCZ_12_Needs): a real day of play is a
-- day of food and a day's wage, whatever the server's day length -- and a
-- night the server was down costs nothing, because the clock only moves
-- while it runs. Kept in the bucket, so it is saved with the world.
-- A long hitch (a save, a stall) counts for at most MAX_STEP_MS.
local MAX_STEP_MS = 5000
local lastClockMs = nil

function S.clockHours()
    return tonumber(S.load().clockHours) or 0
end

function S.advanceClock(nowMs)
    local bucket = S.load()
    if lastClockMs ~= nil and nowMs > lastClockMs then
        local step = math.min(nowMs - lastClockMs, MAX_STEP_MS)
        bucket.clockHours = (tonumber(bucket.clockHours) or 0) + step / 3600000
    end
    lastClockMs = nowMs
end

function NPCZ.clockHours()
    return S.clockHours()
end

-- The bucket is written with the world save, so there is nothing to push.
-- It is deliberately NOT transmitted to clients: a client is told about the
-- NPCs near it and nothing else (NPCZ_14_Server sync).
function S.flush()
    return true
end

Events.OnInitGlobalModData.Add(function() S.load() end)
