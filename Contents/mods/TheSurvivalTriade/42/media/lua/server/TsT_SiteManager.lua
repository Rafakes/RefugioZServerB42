-- ============================================================
-- TsT_SiteManager.lua - Prepares mission sites and drops their loot bag
-- Mod: The Survival Triade | Build 42
--
-- A zone mission may carry objectives.site (see the "Sites" block in
-- shared/TsT_Missions.lua). This file is what makes that site real:
--
--   * spawn: while a holder of the mission is around the zone, the server
--     keeps enough targets inside it to finish the mission. For zombies it
--     tops the zone up to the kills still missing; for NPC hunts it starts a
--     bandit group of the NPCZ mod there, and another once that one is gone.
--     Nothing is created while nobody who needs it is near, so a site costs
--     nothing until someone goes there.
--   * lootBag: when the last kill lands, a bag with random loot is dropped
--     where it happened. One bag per mission taken: abandoning and taking the
--     mission again does not drop a second one.
--
-- Kill counting itself is untouched (TsT_MissionManager.lua): a site only
-- adds targets to the zone and a prize at the end. Without this file, site
-- missions behave like plain zone missions.
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.SiteManager = TsT.SiteManager or {}
local Site = TsT.SiteManager

-- ------------------------------------------------------------
-- Tuning
-- ------------------------------------------------------------

Site.CHECK_MS = 4000          -- how often the sites are looked at
Site.ACTIVATE_RANGE = 45      -- tiles from the zone's EDGE at which a holder wakes it
Site.MIN_PLAYER_DIST = 12     -- no zombie appears closer than this to any player
Site.EDGE_MARGIN = 2          -- zombies appear this far inside the zone's edge
Site.BATCH_MAX = 20           -- zombies created per look, per zone
Site.MAX_ALIVE = 80           -- zombies kept in one zone at most
Site.SPAWN_BUDGET_MUL = 3     -- zombies created per mission taken: kills x this
Site.NPC_RETRY_MS = 120000    -- wait between one bandit group and the next
Site.NPC_GROUPS_EXTRA = 2     -- groups per mission taken: kills / 3, plus this
Site.STORE = "TsT_Sites"      -- world ModData: which bandit group belongs to which zone

-- ------------------------------------------------------------
-- Loot bags. tiers[n] = { bag, rolls = { { pool, min, max [, chance] } } };
-- pools[name] = { { fullType, weight, min, max }, ... }. A type the installed
-- game does not know costs one roll and nothing else (makeItem gives nil).
-- ------------------------------------------------------------

Site.LOOT_POOLS = {
    food = {
        { "Base.TinnedBeans", 10, 1, 2 }, { "Base.CannedChili", 8, 1, 2 }, { "Base.CannedCorn", 8, 1, 2 },
        { "Base.TinnedSoup", 8, 1, 2 }, { "Base.TunaTin", 8, 1, 2 }, { "Base.CannedCornedBeef", 6, 1, 2 },
        { "Base.BeefJerky", 6, 1, 2 }, { "Base.GranolaBar", 6, 1, 3 }, { "Base.Chocolate", 5, 1, 2 },
        { "Base.PeanutButter", 4, 1, 1 }, { "Base.Crackers", 6, 1, 1 }, { "Base.Pop", 5, 1, 2 },
    },
    medical = {
        { "Base.Bandage", 10, 1, 3 }, { "Base.AlcoholBandage", 6, 1, 2 }, { "Base.Pills", 6, 1, 1 },
        { "Base.Disinfectant", 5, 1, 1 }, { "Base.SutureNeedle", 4, 1, 2 }, { "Base.Antibiotics", 3, 1, 1 },
        { "Base.PillsBeta", 3, 1, 1 }, { "Base.FirstAidKit", 2, 1, 1 },
    },
    tools = {
        { "Base.Lighter", 8, 1, 1 }, { "Base.HandTorch", 6, 1, 1 }, { "Base.Battery", 8, 1, 3 },
        { "Base.DuctTape", 6, 1, 1 }, { "Base.Glue", 4, 1, 1 }, { "Base.Screwdriver", 5, 1, 1 },
        { "Base.Rope", 4, 1, 1 }, { "Base.Nails", 3, 5, 15 }, { "Base.Hammer", 3, 1, 1 },
        { "Base.Saw", 2, 1, 1 }, { "Base.Wrench", 2, 1, 1 },
    },
    ammo = {
        { "Base.Bullets9mmBox", 8, 1, 1 }, { "Base.ShotgunShellsBox", 6, 1, 1 },
        { "Base.Bullets357Box", 4, 1, 1 }, { "Base.308Box", 3, 1, 1 }, { "Base.556Box", 2, 1, 1 },
        { "Base.Bullets9mm", 6, 10, 30 }, { "Base.ShotgunShells", 5, 6, 18 },
    },
    weapons = {
        { "Base.Pistol", 6, 1, 1 }, { "Base.Revolver", 5, 1, 1 }, { "Base.Shotgun", 3, 1, 1 },
        { "Base.HuntingRifle", 2, 1, 1 }, { "Base.Machete", 5, 1, 1 }, { "Base.HandAxe", 5, 1, 1 },
        { "Base.Axe", 3, 1, 1 }, { "Base.BaseballBat_Nails", 4, 1, 1 }, { "Base.Crowbar", 4, 1, 1 },
    },
    valuables = {
        { "Base.Necklace_Gold", 4, 1, 1 }, { "Base.Ring_Right_RingFinger_Gold", 4, 1, 2 },
        { "Base.x2Scope", 3, 1, 1 }, { "Base.9mmClip", 3, 1, 1 }, { "Base.Money", 8, 10, 40 },
        { "Base.GoldBar", 1, 1, 1 },
    },
}

Site.LOOT_TIERS = {
    {
        bag = TsT.SITE_LOOT_BAGS and TsT.SITE_LOOT_BAGS[1] or "Base.Bag_Schoolbag",
        rolls = {
            { "food", 3, 5 }, { "medical", 1, 2 }, { "tools", 1, 2 },
            { "ammo", 1, 1, 40 }, { "weapons", 1, 1, 10 },
        },
    },
    {
        bag = TsT.SITE_LOOT_BAGS and TsT.SITE_LOOT_BAGS[2] or "Base.Bag_NormalHikingBag",
        rolls = {
            { "food", 5, 7 }, { "medical", 2, 3 }, { "tools", 2, 3 }, { "ammo", 1, 2 },
            { "valuables", 1, 1, 60 }, { "weapons", 1, 1, 35 },
        },
    },
    {
        bag = TsT.SITE_LOOT_BAGS and TsT.SITE_LOOT_BAGS[3] or "Base.Bag_BigHikingBag",
        rolls = {
            { "food", 7, 10 }, { "medical", 3, 5 }, { "tools", 3, 4 }, { "ammo", 2, 4 },
            { "valuables", 1, 3 }, { "weapons", 1, 2 },
        },
    },
}

-- ------------------------------------------------------------
-- Small helpers
-- ------------------------------------------------------------

local unpack = unpack or table.unpack

local function nowMs()
    if getTimestampMs then return getTimestampMs() end
    return os.time() * 1000
end

local function rand(n)
    n = math.floor(tonumber(n) or 0)
    if n <= 0 then return 0 end
    return ZombRand(n)
end

local function between(low, high)
    low = math.floor(tonumber(low) or 0)
    high = math.floor(tonumber(high) or low)
    if high < low then high = low end
    return low + rand(high - low + 1)
end

local function weighted(pool)
    local total = 0
    for i = 1, #pool do total = total + (pool[i][2] or 1) end
    local roll = rand(math.max(1, total))
    for i = 1, #pool do
        roll = roll - (pool[i][2] or 1)
        if roll < 0 then return pool[i] end
    end
    return pool[#pool]
end

local function squareAt(x, y, z)
    local square = nil
    pcall(function()
        local cell = getCell()
        if cell then square = cell:getGridSquare(math.floor(x), math.floor(y), math.floor(z or 0)) end
    end)
    return square
end

local function onlinePlayers()
    local result = {}
    pcall(function()
        local list = getOnlinePlayers and getOnlinePlayers() or nil
        if list then
            for i = 0, list:size() - 1 do
                local player = list:get(i)
                if player then result[#result + 1] = player end
            end
        end
    end)
    if #result == 0 then
        -- Singleplayer has no online list.
        pcall(function()
            local player = getSpecificPlayer and getSpecificPlayer(0) or nil
            if player then result[1] = player end
        end)
    end
    return result
end

local function positionOf(character)
    local x, y, z = nil, nil, 0
    pcall(function()
        x, y, z = character:getX(), character:getY(), character:getZ()
    end)
    return tonumber(x), tonumber(y), math.floor(tonumber(z) or 0)
end

local function zoneKey(zone)
    return tostring(math.floor(tonumber(zone.x))) .. ":" .. tostring(math.floor(tonumber(zone.y)))
        .. ":" .. tostring(math.floor(tonumber(zone.radius)))
end

local function makeItem(fullType)
    local item = nil
    if instanceItem then
        local ok, made = pcall(instanceItem, fullType)
        if ok then item = made end
    end
    if item == nil and InventoryItemFactory and InventoryItemFactory.CreateItem then
        local ok, made = pcall(InventoryItemFactory.CreateItem, fullType)
        if ok then item = made end
    end
    return item
end

-- ------------------------------------------------------------
-- Held site missions
-- ------------------------------------------------------------

-- Site missions this player holds, each as { mission, missionData, site,
-- zone, remaining }: the regular mission and the daily one.
local function heldSites(data)
    local result = {}
    local function consider(mission, missionData)
        local site = mission and TsT.getMissionSite(mission) or nil
        if not site then return end
        local goal = tonumber(mission.objectives.kills) or 0
        local kills = tonumber(type(missionData) == "table" and missionData.killsRealizados) or 0
        result[#result + 1] = {
            mission = mission,
            missionData = missionData,
            site = site,
            zone = TsT.getMissionZone(mission),
            remaining = math.max(0, goal - kills),
        }
    end

    if data.activeMission then
        data.activeMissionData = data.activeMissionData or {}
        consider(TsT.getMissionById(data.activeMission), data.activeMissionData)
    end
    local _, pathData, daily = TsT.getActiveDailyContext(data)
    if pathData and daily then
        pathData.activeDailyMissionData = pathData.activeDailyMissionData or {}
        consider(daily, pathData.activeDailyMissionData)
    end
    return result
end

-- ------------------------------------------------------------
-- Zombies
-- ------------------------------------------------------------

local function isNpcBody(zombie)
    local npc = false
    pcall(function()
        npc = NPCZ ~= nil and NPCZ.isBody ~= nil and NPCZ.isBody(zombie) == true
    end)
    return npc
end

-- Living zombies inside each zone, by zone key. One walk of the loaded
-- zombies serves every zone looked at in this pass.
local function countZombies(zones)
    local counts = {}
    for key in pairs(zones) do counts[key] = 0 end
    pcall(function()
        local list = getCell():getZombieList()
        for i = 0, list:size() - 1 do
            local zombie = list:get(i)
            if zombie and not zombie:isDead() and not isNpcBody(zombie) then
                local zx, zy = zombie:getX(), zombie:getY()
                for key, entry in pairs(zones) do
                    local dx, dy = zx - entry.x, zy - entry.y
                    if dx * dx + dy * dy <= entry.radius * entry.radius then
                        counts[key] = counts[key] + 1
                    end
                end
            end
        end
    end)
    return counts
end

-- One yes/no question to a tile. A method this build does not have answers
-- nil ("unknown") instead of breaking the whole check.
local function probe(square, method, ...)
    -- Checked before the call: PZ logs every exception caught by pcall.
    local fn = square[method]
    if not fn then return nil end
    local args = { ... }
    local ok, answer = pcall(function() return fn(square, unpack(args)) end)
    if ok then return answer end
    return nil
end

local function standable(square)
    if not square then return false end
    if probe(square, "isSolid") == true then return false end
    if probe(square, "isSolidTrans") == true then return false end
    if probe(square, "isWater") == true then return false end
    if probe(square, "isFree", false) == false then return false end
    return true
end

local function farFromPlayers(x, y, players)
    local minDist = Site.MIN_PLAYER_DIST
    for _, pos in ipairs(players) do
        local dx, dy = x - pos.x, y - pos.y
        if dx * dx + dy * dy < minDist * minDist then return false end
    end
    return true
end

-- The engine's spawn takes a long argument list in B42 and a shorter one in
-- some builds: the long form is tried first, then the short ones (the same
-- order the NPCZ mod uses for its bodies). Health 1 is an ordinary zombie.
local function spawnZombie(x, y)
    if not addZombiesInOutfit then return false end
    local attempts = {
        function() return addZombiesInOutfit(x, y, 0, 1, nil, 50, false, false, false, false, false, false, 1.0) end,
        function() return addZombiesInOutfit(x, y, 0, 1, nil, 50) end,
        function() return addZombiesInOutfit(x, y, 0, 1, nil) end,
    }
    for index = 1, #attempts do
        local ok, made = pcall(attempts[index])
        if ok and made ~= nil then
            local size = nil
            pcall(function() size = made:size() end)
            return size == nil or size > 0
        end
    end
    return false
end

-- Up to `count` zombies on ground-floor tiles of the zone that are loaded,
-- free and away from every player. Returns how many were created; fewer than
-- asked (or none) when the zone has no such tile right now.
local function spawnZombies(zone, count, players)
    local created = 0
    local zx, zy = tonumber(zone.x), tonumber(zone.y)
    -- A little inside the edge: a zombie standing on the rim's tiles is, by
    -- its exact position, as often outside the circle as in it - and outside
    -- it neither counts as a kill nor as one of the zone's zombies.
    local radius = math.max(1, tonumber(zone.radius) - Site.EDGE_MARGIN)
    local tries = count * 12
    while created < count and tries > 0 do
        tries = tries - 1
        local sx = math.floor(zx + rand(radius * 2 + 1) - radius)
        local sy = math.floor(zy + rand(radius * 2 + 1) - radius)
        local dx, dy = sx - zx, sy - zy
        if dx * dx + dy * dy <= radius * radius
            and farFromPlayers(sx, sy, players)
            and standable(squareAt(sx, sy, 0))
            and spawnZombie(sx, sy) then
            created = created + 1
        end
    end
    return created
end

-- ------------------------------------------------------------
-- NPC groups (NPCZ mod)
-- ------------------------------------------------------------

local function npcEvents()
    local events = NPCZ and NPCZ.Events or nil
    if not (events and events.start and events.get and events.enabled) then return nil end
    local ok, on = pcall(events.enabled)
    if not ok or on ~= true then return nil end
    return events
end

local function siteStore()
    local store = ModData.getOrCreate(Site.STORE)
    store.groups = store.groups or {}
    return store
end

-- Starts a bandit group in the zone unless the one started for it earlier is
-- still there. `holders` are the site missions that asked for it; each pays
-- for the group out of its own budget, so a mission taken once cannot be used
-- to call groups forever.
local function ensureNpcGroup(zone, holders, now)
    local events = npcEvents()
    if not events then return false end

    local groups = siteStore().groups
    local key = zoneKey(zone)
    local entry = groups[key]
    if entry and entry.id then
        local ok, running = pcall(events.get, entry.id)
        if ok and running then return false end
    end
    if entry and (now - (tonumber(entry.at) or 0)) < Site.NPC_RETRY_MS and now >= (tonumber(entry.at) or 0) then
        return false
    end

    local payer = nil
    for _, held in ipairs(holders) do
        local goal = tonumber(held.mission.objectives.kills) or 0
        local limit = math.ceil(goal / 3) + Site.NPC_GROUPS_EXTRA
        if (tonumber(held.missionData.siteGroups) or 0) < limit then
            payer = held
            break
        end
    end
    if not payer then return false end

    local tier = payer.site.npcTier
    local ok, ev, err = pcall(events.start, math.floor(tonumber(zone.x)), math.floor(tonumber(zone.y)), 0,
        tier > 0 and tier or nil, "TsT")
    if not ok or type(ev) ~= "table" then
        -- Ground not loaded yet, or NPCZ's own limit of running events: asked
        -- again on the next look, without spending the wait.
        if ok and err then Site.lastNpcError = tostring(err) end
        return false
    end

    groups[key] = { id = ev.id, at = now }
    payer.missionData.siteGroups = (tonumber(payer.missionData.siteGroups) or 0) + 1
    print("[TsT] Local " .. key .. ": grupo de bandidos " .. tostring(ev.id) .. " iniciado.")
    return true
end

-- ------------------------------------------------------------
-- The pass: wake the sites that have a holder nearby
-- ------------------------------------------------------------

-- next() is nil on the B42 server, so emptiness is checked with pairs().
local function hasEntries(tbl)
    for _ in pairs(tbl) do
        return true
    end
    return false
end

function Site.update(now)
    now = now or nowMs()
    local players = onlinePlayers()
    if #players == 0 then return end

    local positions = {}
    local zombieZones, npcZones = {}, {}
    for _, player in ipairs(players) do
        local px, py = positionOf(player)
        if px and py then
            positions[#positions + 1] = { x = px, y = py }
            local okData, data = pcall(TsT.ProgressionManager.ensurePlayerData, player)
            if okData and type(data) == "table" then
                for _, held in ipairs(heldSites(data)) do
                    local distance = TsT.getDistanceToMissionZone(held.mission, px, py)
                    if held.site.spawn and held.remaining > 0 and distance and distance <= Site.ACTIVATE_RANGE then
                        local zone = held.zone
                        local bucket = TsT.getMissionKillTarget(held.mission) == "npc" and npcZones or zombieZones
                        local key = zoneKey(zone)
                        bucket[key] = bucket[key] or {
                            zone = zone, holders = {},
                            x = tonumber(zone.x), y = tonumber(zone.y), radius = tonumber(zone.radius),
                        }
                        table.insert(bucket[key].holders, held)
                    end
                end
            end
        end
    end

    if hasEntries(zombieZones) then
        local alive = countZombies(zombieZones)
        for key, entry in pairs(zombieZones) do
            -- Each holder may still be owed zombies: the kills missing, within
            -- what is left of the budget of the mission as taken.
            local wanted = 0
            for _, held in ipairs(entry.holders) do
                local goal = tonumber(held.mission.objectives.kills) or 0
                local budget = goal * Site.SPAWN_BUDGET_MUL - (tonumber(held.missionData.siteSpawned) or 0)
                held.owed = math.max(0, math.min(held.remaining, budget))
                wanted = wanted + held.owed
            end
            local missing = math.min(wanted, Site.MAX_ALIVE) - (alive[key] or 0)
            if missing > 0 then
                local created = spawnZombies(entry.zone, math.min(missing, Site.BATCH_MAX), positions)
                -- Charged to the holders one zombie at a time, in turns, each
                -- up to what it is owed: two players at one site share the
                -- cost instead of the first one paying for both.
                local left = created
                while left > 0 do
                    local charged = false
                    for _, held in ipairs(entry.holders) do
                        if left > 0 and held.owed > 0 then
                            held.owed = held.owed - 1
                            held.missionData.siteSpawned = (tonumber(held.missionData.siteSpawned) or 0) + 1
                            left = left - 1
                            charged = true
                        end
                    end
                    if not charged then break end
                end
            end
        end
    end

    for _, entry in pairs(npcZones) do
        ensureNpcGroup(entry.zone, entry.holders, now)
    end
end

-- ------------------------------------------------------------
-- The bag
-- ------------------------------------------------------------

-- What goes in a bag of this tier: { bag = fullType, items = { { t, n } } }.
function Site.rollLoot(tierIndex)
    local tier = Site.LOOT_TIERS[tierIndex]
    if not tier then return nil end
    local items = {}
    for _, rule in ipairs(tier.rolls) do
        local pool = Site.LOOT_POOLS[rule[1]]
        local chance = tonumber(rule[4]) or 100
        if pool and #pool > 0 and rand(100) < chance then
            for _ = 1, math.max(1, between(rule[2], rule[3])) do
                local pick = weighted(pool)
                items[#items + 1] = { t = pick[1], n = between(pick[3], pick[4]) }
            end
        end
    end
    return { bag = tier.bag, items = items }
end

-- Drops the bag on `square`, packed. What does not fit in it lands beside it.
-- Returns true when the bag itself is on the ground.
function Site.dropBag(square, loot)
    if not square or not loot then return false end
    local function place(item)
        local ok = pcall(function()
            square:AddWorldInventoryItem(item, 0.2 + rand(60) / 100, 0.2 + rand(60) / 100, 0)
        end)
        return ok
    end

    local bag = makeItem(loot.bag)
    local inner, capacity = nil, nil
    if bag then
        pcall(function()
            inner = bag:getInventory()
            capacity = tonumber(inner:getCapacity())
        end)
    end

    local packed = 0
    for _, entry in ipairs(loot.items or {}) do
        for _ = 1, math.min(tonumber(entry.n) or 1, 60) do
            local item = makeItem(entry.t)
            if item then
                local weight = 0
                pcall(function() weight = tonumber(item:getActualWeight()) or 0 end)
                local fits = inner ~= nil and (capacity == nil or packed + weight <= capacity)
                local stored = false
                if fits then
                    stored = pcall(function() inner:AddItem(item) end)
                end
                if stored then packed = packed + weight else place(item) end
            end
        end
    end
    return bag ~= nil and place(bag)
end

-- Called by TsT.MissionManager.contribuirKillMissao the moment a mission's
-- kills reach its goal. Drops the site's bag where the last kill happened (or
-- at the player's feet when that tile is not there) and tells the player.
function Site.onKillsComplete(player, data, mission, deathX, deathY, deathZ)
    local tier = TsT.getMissionLootBagTier(mission)
    if tier <= 0 or not player or type(data) ~= "table" then return false end

    -- One bag per mission taken. The mark is cleared when the mission is
    -- handed in (Site.onMissionFinished), so a daily drops again next time.
    data.siteBags = type(data.siteBags) == "table" and data.siteBags or {}
    if data.siteBags[mission.id] then return false end

    local px, py, pz = positionOf(player)
    local square = nil
    if tonumber(deathX) and tonumber(deathY) then
        square = squareAt(deathX, deathY, tonumber(deathZ) or pz or 0)
    end
    if not square and px and py then square = squareAt(px, py, pz) end
    if not square then
        pcall(function() square = player:getCurrentSquare() end)
    end
    if not square then return false end

    local dropped = Site.dropBag(square, Site.rollLoot(tier))
    if not dropped then
        print("[TsT] ERRO: bolsa do local nao pode ser criada para " .. tostring(player:getUsername()))
        return false
    end

    data.siteBags[mission.id] = true
    TsT.ProgressionManager.savePlayerData(player)
    local sx, sy = nil, nil
    pcall(function() sx, sy = square:getX(), square:getY() end)
    sendServerCommand(player, "TsT", "SiteCleared", {
        missionId = mission.id,
        bagTier = tier,
        x = sx, y = sy,
    })
    return true
end

-- Called when a mission is handed in: its bag may drop again the next time it
-- is taken (only a daily ever is).
function Site.onMissionFinished(data, missionId)
    if type(data) == "table" and type(data.siteBags) == "table" and missionId then
        data.siteBags[missionId] = nil
    end
end

-- ------------------------------------------------------------
-- Clock
-- ------------------------------------------------------------

local lastCheck = 0

local function onTick()
    local now = nowMs()
    if now >= lastCheck and now - lastCheck < Site.CHECK_MS then return end
    lastCheck = now
    local ok, err = pcall(Site.update, now)
    if not ok and Site.lastError ~= tostring(err) then
        Site.lastError = tostring(err)
        print("[TsT] ERRO em TsT.SiteManager.update: " .. Site.lastError)
    end
end

-- Registered once: reloading this file must not stack a second clock. The
-- handler looks Site.update up at call time, so a reload still updates it.
if not Site.clockRegistered and Events and Events.OnTick then
    Events.OnTick.Add(onTick)
    Site.clockRegistered = true
end

print("[TsT] TsT_SiteManager.lua carregado.")
