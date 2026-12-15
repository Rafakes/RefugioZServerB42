-- Zones Refugio Z - server-authoritative zombie population and boundary runtime.
if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._zombieEngineLoaded then return end
ZRZ._zombieEngineLoaded = true

local S = ZRZ.Server
local nextBoundaryRun = 0
local nextPopulationRun = 0
local nextInjectionRun = 0
local lastPositions = {}
local profileCursor = 0
-- Zombies removed by boundaryPass during the CURRENT OnTick invocation. When
-- boundaryMs/injectionTickMs/populationMs line up on the same tick, all three
-- passes iterate the same cell:getZombieList() snapshot. If injectionPass or
-- populationPass still calls applyProfile() (which writes ModData / flips
-- walk type via doSprinter/doFastShambler/doShambler) on a zed that
-- boundaryPass already removeFromWorld()'d earlier in that same tick, the
-- engine ends up broadcasting an ObjectModData packet for a MovingObject
-- that no longer resolves on the client -> the
-- "ObjectModDataPacket.parse: object is null (objectId -1)" /
-- "packet ObjectModData is not consistent" warnings. Cleared at the top of
-- every OnTick so it only ever guards within a single tick.
local removedThisTick = {}
local removedThisTickCount = 0
local runtime = nil
local runtimeDirty = false
local injectionTokens = 0
local lastInjectionBudgetMs = 0
local nextRuntimePruneHour = 0
local RUNTIME_PRUNE_INTERVAL_HOURS = 24

local WALK = {
    Sprinter = { id = "Sprinter", speedType = 1, names = { "sprint1", "sprint2", "sprint3" } },
    FastShambler = { id = "FastShambler", speedType = 2, names = { "1", "2", "3" } },
    Shambler = { id = "Shambler", speedType = 3, names = { "slow1", "slow2", "slow3" } },
}

local WALK_BY_SPEED_TYPE = {
    [1] = WALK.Sprinter,
    [2] = WALK.FastShambler,
    [3] = WALK.Shambler,
}

local function worldHours()
    return ZRZ.getWorldAgeHours and ZRZ.getWorldAgeHours() or 0
end

local function settings()
    local vars = SandboxVars and SandboxVars.ZonesRefugioZ or {}
    return {
        boundaryMs = ZRZ.clamp(vars.ZombieBoundaryIntervalMs, 500, 60000, 5000),
        populationMs = ZRZ.clamp(vars.ZombiePopulationIntervalMs, 5000, 300000, 45000),
        injectionTickMs = 1000,
        maxInjectionPerSecond = math.floor(ZRZ.clamp(vars.ZombieMaxInjectionPerSecond, 1, 500, 50)),
        maxSpawn = math.floor(ZRZ.clamp(vars.ZombieMaxSpawnPerCycle, 1, 100, 10)),
        maxRemove = math.floor(ZRZ.clamp(vars.ZombieMaxRemovePerCycle, 1, 200, 12)),
        maxMove = math.floor(ZRZ.clamp(vars.ZombieMaxMovePerCycle, 1, 200, 12)),
        activeMargin = math.floor(ZRZ.clamp(vars.ZombieActiveMargin, 20, 500, 120)),
        logMode = math.floor(ZRZ.clamp(vars.ZombieLogMode, 1, 3, 2)),
    }
end

local function log(level, message)
    local cfg = settings()
    if cfg.logMode >= level then ZRZ.log("ZOMBIES", message) end
end

local function loadRuntime()
    if runtime then return runtime end
    runtime = ModData.getOrCreate(ZRZ.ZOMBIE_RUNTIME_STATE_KEY)
    runtime.zones = type(runtime.zones) == "table" and runtime.zones or {}
    return runtime
end

local function pruneOrphanedZoneRuntime()
    if not S.isReady() then return 0 end
    local now = worldHours()
    if now < nextRuntimePruneHour then return 0 end
    nextRuntimePruneHour = now + RUNTIME_PRUNE_INTERVAL_HOURS
    local store = loadRuntime()
    local liveZoneIds = {}
    for zoneId in pairs(S.getZones() or {}) do liveZoneIds[tostring(zoneId)] = true end
    local removed = 0
    for zoneId in pairs(store.zones or {}) do
        if not liveZoneIds[tostring(zoneId)] then
            store.zones[zoneId] = nil
            removed = removed + 1
        end
    end
    if removed > 0 then
        runtimeDirty = true
        ZRZ.log("ZOMBIES", "Removed orphaned persisted runtime for " .. tostring(removed) .. " deleted zone(s).")
    end
    return removed
end

local function zoneRuntime(zone)
    local store = loadRuntime()
    local value = store.zones[zone.id]
    if type(value) ~= "table" then
        value = { lastSeenHour = worldHours(), nextRespawnHour = 0, nextRefillBatchMs = 0, nextInjectionBatchMs = 0, injectedTotal = 0 }
        store.zones[zone.id] = value
        runtimeDirty = true
    end
    return value
end

local function saveRuntime()
    -- Global ModData is persisted by the server. Runtime counters are not
    -- transmitted because clients never own or render this state.
    runtimeDirty = false
end

local function readZombieId(zed)
    if zed.getOnlineID then
        local onlineId = zed:getOnlineID()
        if onlineId ~= nil and tonumber(onlineId) and tonumber(onlineId) >= 0 then return onlineId end
    end
    if zed.getID then return zed:getID() end
end

-- Called for every loaded zombie on every pass: no closure per call.
local function zombieId(zed)
    local ok, value = pcall(readZombieId, zed)
    return ok and value ~= nil and tostring(value) or tostring(zed)
end

-- True when boundaryPass/trim already removed this zombie during the current
-- OnTick.  Nothing removed (the usual case) answers without building the id.
local function wasRemovedThisTick(zed)
    if removedThisTickCount == 0 then return false end
    return removedThisTick[zombieId(zed)] == true
end

-- Every modded NPC in Build 42 is an IsoZombie wearing a human face, so it
-- turns up in cell:getZombieList() like any walker. None of the passes below
-- may touch one: removing it deletes somebody's shopkeeper, and applying a
-- profile to it rewrites its speed and health. The check covers our own
-- people (NPCZ) and the other NPC mods' (ZRZ_OutpostNPCShared).
local function isBandit(zed)
    if ZRZ.isNPCBody then
        local ok, result = pcall(ZRZ.isNPCBody, zed)
        if ok then return result == true end
    end
    local result = false
    pcall(function() result = zed:getModData().brain ~= nil end)
    return result
end

local function playersTable()
    local out = {}
    local online = getOnlinePlayers()
    if not online then return out end
    for i = 0, online:size() - 1 do
        local player = online:get(i)
        if player then out[#out + 1] = player end
    end
    return out
end

local function distanceToRect(x, y, area)
    local dx = x < area.x1 and area.x1 - x or (x > area.x2 and x - area.x2 or 0)
    local dy = y < area.y1 and area.y1 - y or (y > area.y2 and y - area.y2 or 0)
    return math.sqrt(dx * dx + dy * dy)
end

local function zoneNearPlayers(zone, players, margin)
    for _, player in ipairs(players) do
        local x, y = player:getX(), player:getY()
        for _, area in ipairs(zone.areas or {}) do
            if distanceToRect(x, y, area) <= margin then return true end
        end
    end
    return false
end

local function candidateZonesNearPlayers(players, margin)
    local found = {}
    local step = 250
    local offsets = { -margin }
    local offset = -margin + step
    while offset < margin do offsets[#offsets + 1] = offset; offset = offset + step end
    offsets[#offsets + 1] = 0
    offsets[#offsets + 1] = margin
    for _, player in ipairs(players) do
        local px, py = player:getX(), player:getY()
        for _, dx in ipairs(offsets) do
            for _, dy in ipairs(offsets) do
                for id, zone in pairs(S.getCandidatesAt(px + dx, py + dy) or {}) do found[id] = zone end
            end
        end
        for id, zone in pairs(S.getCandidatesAt(px, py) or {}) do found[id] = zone end
    end
    return found
end

local function hasBoundaryRules(rules)
    return rules
        and rules.mode == "override"
        and (rules.existingAction ~= "Leave" or rules.blockEntry or rules.blockExit)
end

local function hasProfileRules(rules)
    return rules
        and rules.mode == "override"
        and ((rules.baseSpeed or "Default") ~= "Default" or (rules.sprinterChance or 0) > 0)
end

local function configuredInjectionMaximum(rules)
    if not rules then return 0 end
    local configured = rules.injectionMaximumPopulation or 0
    if configured <= 0 then configured = rules.injectionAmount or 0 end
    return math.max(0, math.floor(configured))
end

local function hasPopulationRules(rules)
    if not rules or rules.mode ~= "override" then return false end
    if hasProfileRules(rules) then return true end
    if rules.populationControl and rules.trimPopulationExcess then return true end
    if rules.injectionMode ~= "disabled" and rules.trimInjectionExcess and configuredInjectionMaximum(rules) > 0 then return true end
    return rules.populationControl and rules.respawnEnabled and rules.spawnEnabled ~= false
end

local function hasSeenTimerRules(rules)
    return rules
        and rules.mode == "override"
        and rules.populationControl
        and rules.respawnEnabled
        and rules.spawnEnabled ~= false
end

local function hasInjectionRules(rules)
    return rules
        and rules.mode == "override"
        and rules.spawnEnabled ~= false
        and rules.injectionMode ~= "disabled"
        and (rules.injectionAmount or 0) > 0
end

local function activeZones(players, requireBoundary)
    local cfg = settings()
    local out = {}
    for _, zone in pairs(candidateZonesNearPlayers(players, cfg.activeMargin)) do
        local rules = zone.rules and zone.rules.zombies
        local relevant = requireBoundary and hasBoundaryRules(rules) or hasPopulationRules(rules)
        if zone.enabled ~= false and relevant and zoneNearPlayers(zone, players, cfg.activeMargin) then
            out[#out + 1] = zone
        end
    end
    return out
end

local function activeInjectionZones(players)
    local cfg = settings()
    local out = {}
    for _, zone in pairs(candidateZonesNearPlayers(players, cfg.activeMargin)) do
        local rules = zone.rules and zone.rules.zombies
        local relevant = hasInjectionRules(rules)
        if zone.enabled ~= false and relevant and zoneNearPlayers(zone, players, cfg.activeMargin) then
            out[#out + 1] = zone
        end
    end
    return out
end

local function updateZoneSeenTimes(players)
    local now = worldHours()
    local cfg = settings()
    for _, zone in pairs(candidateZonesNearPlayers(players, cfg.activeMargin)) do
        local rules = zone.rules and zone.rules.zombies
        if zone.enabled ~= false and hasSeenTimerRules(rules) then
            for _, player in ipairs(players) do
                if ZRZ.zoneContains(zone, player:getX(), player:getY(), player:getZ()) then
                    zoneRuntime(zone).lastSeenHour = now
                    runtimeDirty = true
                    break
                end
            end
        end
    end
end

local function horizontalArea(zone)
    local total = 0
    for _, area in ipairs(zone.areas or {}) do
        total = total + (area.x2 - area.x1 + 1) * (area.y2 - area.y1 + 1)
    end
    return total
end

local function sandboxPopulationCurve()
    local z = SandboxVars and SandboxVars.ZombieConfig or {}
    local base = tonumber(z.PopulationMultiplier) or 1
    local start = tonumber(z.PopulationStartMultiplier) or 1
    local peak = tonumber(z.PopulationPeakMultiplier) or 1
    local peakDay = math.max(1, tonumber(z.PopulationPeakDay) or 28)
    local day = math.max(0, math.floor(worldHours() / 24))
    local progress = math.min(1, day / peakDay)
    return base * (start + (peak - start) * progress)
end

-- Sum of the map's zombie intensity over a zone's chunks.  The intensity comes
-- from the map data and never changes while the server runs, but the loop
-- calls into the engine once per 10x10 chunk -- tens of thousands of calls for
-- a big zone, on every population pass.  So the sum is kept per area layout
-- (an edited zone gets a new key) and only the sandbox curve, which moves with
-- the world day, is applied each time.  A sum read while some chunk had no map
-- data yet is not kept.
local vanillaChunkTotals = {}

local function zoneAreasKey(zone)
    local parts = {}
    for _, area in ipairs(zone.areas or {}) do
        parts[#parts + 1] = tostring(area.x1) .. "," .. tostring(area.y1) .. "," .. tostring(area.x2) .. "," .. tostring(area.y2)
    end
    return table.concat(parts, ";")
end

local function readChunkIntensity(meta)
    return math.max(0, meta:getZombieIntensity(false))
end

local function vanillaExpected(zone)
    local world = getWorld and getWorld()
    local grid = world and world:getMetaGrid()
    if not grid or not grid.getChunkDataFromTile then
        return math.floor(horizontalArea(zone) / 100 * sandboxPopulationCurve() + 0.5)
    end
    local cacheKey = zoneAreasKey(zone)
    local cachedTotal = vanillaChunkTotals[cacheKey]
    if cachedTotal then
        return math.floor(cachedTotal * sandboxPopulationCurve() + 0.5)
    end
    local complete = true
    local total = 0
    local seen = {}
    for _, area in ipairs(zone.areas or {}) do
        local cx1, cy1 = math.floor(area.x1 / 10), math.floor(area.y1 / 10)
        local cx2, cy2 = math.floor(area.x2 / 10), math.floor(area.y2 / 10)
        for cx = cx1, cx2 do
            for cy = cy1, cy2 do
                local key = tostring(cx) .. ":" .. tostring(cy)
                if not seen[key] then
                    seen[key] = true
                    local meta = grid:getChunkDataFromTile(cx * 10, cy * 10)
                    local intensity = 1
                    if meta then
                        local ok, value = pcall(readChunkIntensity, meta)
                        if ok then intensity = value else complete = false end
                    else
                        complete = false
                    end
                    local ox = math.max(0, math.min(area.x2, cx * 10 + 9) - math.max(area.x1, cx * 10) + 1)
                    local oy = math.max(0, math.min(area.y2, cy * 10 + 9) - math.max(area.y1, cy * 10) + 1)
                    total = total + intensity * (ox * oy / 100)
                end
            end
        end
    end
    if complete then vanillaChunkTotals[cacheKey] = total end
    return math.floor(total * sandboxPopulationCurve() + 0.5)
end

local function desiredTarget(zone, rules)
    -- System 1 is intentionally simple: it always scales the Vanilla/Sandbox
    -- expectation for this region. Fixed targets and density belong to injection.
    return math.floor(vanillaExpected(zone) * (rules.vanillaMultiplier or 1) + 0.5)
end

local function populationBounds(zone, rules)
    local target = math.max(0, desiredTarget(zone, rules))
    local minimum = math.floor(target * 0.90)
    local maximum = math.ceil(target * 1.10)
    return minimum, target, maximum
end

local function populationSignature(rules)
    return table.concat({
        "population-v1",
        tostring(rules.vanillaMultiplier),
        tostring(rules.populationControl),
        tostring(rules.respawnEnabled),
        tostring(rules.respawnHours),
        tostring(rules.unseenHours),
        tostring(rules.allowRespawnWhileOccupied),
        tostring(rules.trimPopulationExcess),
    }, ":")
end

-- Mirrors prepareInjectionState: editing System 1 rules (e.g. raising
-- vanillaMultiplier) must not stay silenced behind a respawn cooldown that
-- was scheduled under the old rules.
local function preparePopulationState(state, rules)
    local signature = populationSignature(rules)
    if state.populationSignature ~= signature then
        state.populationSignature = signature
        state.nextRespawnHour = 0
        state.refillRemaining = 0
        runtimeDirty = true
    end
end

local function injectionMaximum(rules)
    if rules.injectionMode == "maintain" then
        return math.max(0, math.floor(rules.injectionAmount or 0))
    end
    local configured = rules.injectionMaximumPopulation or 0
    if configured <= 0 then configured = rules.injectionAmount or 0 end
    return math.max(0, math.floor(configured))
end

local function injectionSignature(rules)
    return table.concat({
        "controlled-v3",
        tostring(rules.injectionMode),
        tostring(rules.injectionAmount),
        tostring(rules.injectionLifetimeLimit),
        tostring(rules.injectionDurationHours),
        tostring(rules.injectionIntervalHours),
        tostring(rules.spawnBatchSize),
        tostring(rules.spawnBatchIntervalSeconds),
    }, ":")
end

local function resetInjectionState(state)
    state.injectionSignature = nil
    state.injectionStartedHour = 0
    state.injectionRemaining = 0
    state.nextInjectionHour = 0
    state.nextInjectionBatchMs = 0
    state.injectedTotal = 0
end

local function prepareInjectionState(state, rules, nowHour)
    if rules.injectionMode == "disabled" or (rules.injectionAmount or 0) <= 0 then
        if state.injectionSignature ~= nil or (state.injectionRemaining or 0) ~= 0 or (state.injectedTotal or 0) ~= 0 then
            resetInjectionState(state)
            runtimeDirty = true
        end
        return false
    end
    local signature = injectionSignature(rules)
    if state.injectionSignature ~= signature then
        state.injectionSignature = signature
        state.injectionStartedHour = nowHour
        state.injectionRemaining = rules.injectionAmount
        state.nextInjectionHour = 0
        state.nextInjectionBatchMs = 0
        state.injectedTotal = 0
        runtimeDirty = true
    end
    return true
end

local function computeInjectionQueue(state, rules, current, nowHour)
    local durationOk = rules.injectionDurationHours <= 0
        or nowHour - (state.injectionStartedHour or nowHour) <= rules.injectionDurationHours
    local lifetimeOk = rules.injectionLifetimeLimit <= 0
        or (state.injectedTotal or 0) < rules.injectionLifetimeLimit
    if not durationOk or not lifetimeOk then return 0 end

    local injectionQueue = 0
    if rules.injectionMode == "maintain" then
        injectionQueue = math.max(0, (rules.injectionAmount or 0) - current)
    elseif rules.injectionMode == "once" then
        injectionQueue = math.max(0, state.injectionRemaining or 0)
    elseif rules.injectionMode == "wave" then
        if nowHour >= (state.nextInjectionHour or 0) and math.max(0, state.injectionRemaining or 0) <= 0 then
            state.injectionRemaining = rules.injectionAmount
            state.nextInjectionHour = nowHour + math.max(0.1, rules.injectionIntervalHours or 24)
            runtimeDirty = true
        end
        injectionQueue = math.max(0, state.injectionRemaining or 0)
    else
        injectionQueue = math.max(0, state.injectionRemaining or 0)
    end

    if rules.injectionLifetimeLimit > 0 then
        injectionQueue = math.min(injectionQueue, math.max(0, rules.injectionLifetimeLimit - (state.injectedTotal or 0)))
    end
    local advancedMaximum = injectionMaximum(rules)
    if advancedMaximum > 0 then
        injectionQueue = math.min(injectionQueue, math.max(0, advancedMaximum - current))
    end
    return injectionQueue
end

local function refillSpawnRules(rules)
    return {
        maxSpawnAttempts = rules.maxSpawnAttempts or 12,
        minimumPlayerDistance = rules.minimumPlayerDistance or 35,
        maximumPlayerDistance = rules.maximumPlayerDistance or 90,
        avoidPlayerSight = rules.avoidPlayerSight ~= false,
        blockSafehouses = rules.blockSafehouses ~= false,
        baseSpeed = rules.baseSpeed or "Default",
        toughness = rules.toughness or "Default",
        sprinterChance = rules.sprinterChance or 0,
    }
end

local function setWalkSpec(zed, spec)
    if not spec then return end
    local current = nil
    local appliedProfile = nil
    pcall(function() current = zed:getSpeedType() end)
    pcall(function() appliedProfile = zed:getModData().ZRZAppliedSpeedProfile end)
    if appliedProfile == spec.id or current == spec.speedType then return end

    -- Do not force makeInactive(true/false) here. Rebuilding zombies through
    -- the inactive lifecycle while chunks unload can make the server lose the
    -- loaded instance before it is saved back into the chunk population.
    local changed = false
    local ok = pcall(function()
        if spec.id == "Sprinter" then zed:doSprinter()
        elseif spec.id == "FastShambler" then zed:doFastShambler()
        elseif spec.id == "Shambler" then zed:doShambler() end
        changed = true
    end)

    local applied = false
    pcall(function() applied = zed:getSpeedType() == spec.speedType end)
    if ok and (applied or changed) then
        pcall(function() zed:getModData().ZRZAppliedSpeedProfile = spec.id end)
    end
end

local function sprinterSelected(zed, chance)
    local crawling = false
    pcall(function() crawling = zed:isCrawling() end)
    if crawling then return false end
    chance = ZRZ.clamp(chance, 0, 100, 0)
    if chance <= 0 then return false end
    if chance >= 100 then return true end
    local selected = false
    pcall(function()
        local md = zed:getModData()
        -- One persistent percentile per zombie prevents a new roll on every
        -- population pass while still allowing live percentage changes.
        local roll = tonumber(md.ZRZSprinterRoll)
        if roll == nil or roll < 0 or roll >= 10000 then
            roll = ZombRand(10000)
            md.ZRZSprinterRoll = roll
        end
        selected = roll < chance * 100
    end)
    return selected
end

local function restoreChanceOverride(zed)
    local restoredProfile = nil
    pcall(function()
        local md = zed:getModData()
        if md.ZRZSprinterForced ~= true then return end
        local original = WALK_BY_SPEED_TYPE[tonumber(md.ZRZSprinterOriginalSpeedType)]
        setWalkSpec(zed, original)
        restoredProfile = original and original.id or nil
        md.ZRZSprinterForced = nil
        md.ZRZSprinterOriginalSpeedType = nil
    end)
    return restoredProfile
end

local function applyProfile(zed, rules, spawned)
    local speed = rules.baseSpeed or "Default"
    local chanceForcesSprinter = speed ~= "Sprinter" and sprinterSelected(zed, rules.sprinterChance)
    if chanceForcesSprinter then
        pcall(function()
            local md = zed:getModData()
            if md.ZRZSprinterForced ~= true then
                local original = nil
                pcall(function() original = zed:getSpeedType() end)
                md.ZRZSprinterOriginalSpeedType = tonumber(original)
                md.ZRZSprinterForced = true
            end
        end)
        speed = "Sprinter"
    else
        local restoredProfile = restoreChanceOverride(zed)
        if spawned and speed == "Random" then
            if ZombRand(2) == 0 then speed = "FastShambler" else speed = "Shambler" end
        end
        if speed == "Default" and restoredProfile then speed = restoredProfile end
    end
    if speed == "Crawler" then pcall(function() zed:setCrawler(true) end) end
    local spec = WALK[speed]
    setWalkSpec(zed, spec)
    if spawned then
        if rules.toughness == "Tough" then zed:setHealth(3.5 + ZombRand(4) / 10)
        elseif rules.toughness == "Normal" then zed:setHealth(1.8 + ZombRand(4) / 10)
        elseif rules.toughness == "Fragile" then zed:setHealth(0.5 + ZombRand(4) / 10) end
    end

    -- IsoZombie does not expose setSight/setHearing/setStrength/setMemory/
    -- setCognition to Lua, and Kahlua cannot assign arbitrary fields on an
    -- exposed Java object (only KahluaTable targets, e.g. zed:getModData()).
    -- zed.sight = value therefore always throws "attempted index of
    -- non-table" server-side; it was previously attempted here (wrapped in
    -- pcall so it didn't crash) but spammed the log on every zombie tick.
    -- These per-zone overrides cannot be applied from Lua in this build.

    return spec and spec.id or nil
end

local function safeSquare(square, x, y, z, zone, rules, players)
    if not square or not ZRZ.zoneContains(zone, x, y, z) then return false end
    if square:isSolid() or square:isSolidTrans() or square:isWaterSquare() then return false end
    local safe = true
    pcall(function() safe = square:isSafeToSpawn() end)
    if not safe then return false end
    if rules.blockSafehouses and SafeHouse and SafeHouse.getSafeHouse and SafeHouse.getSafeHouse(square) then return false end
    local nearest = 1000000
    for _, player in ipairs(players) do
        local dx, dy = x - player:getX(), y - player:getY()
        local distance = math.sqrt(dx * dx + dy * dy)
        if distance < (rules.minimumPlayerDistance or 35) then return false end
        if distance < nearest then nearest = distance end
        if rules.avoidPlayerSight then
            local visible = false
            pcall(function()
                local num = player:getPlayerNum()
                if num and num >= 0 then visible = square:isCanSee(num) end
            end)
            if visible then return false end
        end
    end
    return nearest <= (rules.maximumPlayerDistance or 90)
end

local function spawnOne(zone, rules, cell, players)
    local areas = zone.areas or {}
    if #areas == 0 then return false end
    for _ = 1, rules.maxSpawnAttempts or 12 do
        local area = areas[ZombRand(#areas) + 1]
        local x, y
        if #players > 0 then
            local anchor = players[ZombRand(#players) + 1]
            local radius = rules.maximumPlayerDistance or 90
            x = math.floor(anchor:getX()) + ZombRand(-radius, radius + 1)
            y = math.floor(anchor:getY()) + ZombRand(-radius, radius + 1)
        else
            x = area.x1 + ZombRand(area.x2 - area.x1 + 1)
            y = area.y1 + ZombRand(area.y2 - area.y1 + 1)
        end
        local z = math.max(0, area.minZ or 0)
        local square = cell:getGridSquare(x, y, z)
        local effective = S.resolveGroup(x, y, z, "zombies")
        if effective == zone and safeSquare(square, x, y, z, zone, rules, players) then
            local zed = createZombie(x, y, z, nil, 0, IsoDirections.S)
            if zed then
                pcall(applyProfile, zed, rules, true)
                local md = zed:getModData()
                md.ZRZSpawned = true
                md.ZRZZoneId = zone.id
                return true
            end
        end
    end
    return false
end

local function removeZombie(zed)
    -- A person is never removed, whatever a zone's rules say for zombies or
    -- for bandits. Deleting one would silently destroy a hired outpost
    -- keeper (and somebody else's NPC) with no way to get them back.
    if ZRZ.isNPCBody then
        local ok, person = pcall(ZRZ.isNPCBody, zed)
        if ok and person then return end
    end
    local removedId = zombieId(zed)
    if not removedThisTick[removedId] then removedThisTickCount = removedThisTickCount + 1 end
    removedThisTick[removedId] = true
    pcall(function() zed:removeFromWorld() end)
    pcall(function() zed:removeFromSquare() end)
end

local function validOutsideSquare(cell, zone, x, y, z)
    local square = cell:getGridSquare(x, y, z)
    if not square or ZRZ.zoneContains(zone, x, y, z) then return nil end
    if square:isSolid() or square:isSolidTrans() or square:isWaterSquare() then return nil end
    return square
end

local function teleportZombie(zed, target)
    local x = math.floor(tonumber(target.x) or zed:getX())
    local y = math.floor(tonumber(target.y) or zed:getY())
    local z = math.floor(tonumber(target.z) or zed:getZ())
    local ok = pcall(function() zed:teleportTo(x, y, z) end)
    if not ok then
        ok = pcall(function()
            zed:setX(x)
            zed:setY(y)
            zed:setZ(z)
            zed:ensureOnTile()
        end)
    end
    if not ok then return false end

    local currentSquare = nil
    pcall(function() currentSquare = zed:getCurrentSquare() end)
    return currentSquare ~= nil
end

local function outsideTarget(zed, zone, cell, reservedTargets)
    local x, y, z = math.floor(zed:getX()), math.floor(zed:getY()), math.floor(zed:getZ())
    for _, area in ipairs(zone.areas or {}) do
        if ZRZ.rectContains(area, x, y, z) then
            local options = {}
            -- Try the closest edge first, then fan out along every edge. This
            -- avoids failing whenever the single square directly outside is
            -- blocked by a wall, water or an overlapping zone rectangle.
            for offset = 0, 12 do
                local offsets = offset == 0 and { 0 } or { offset, -offset }
                for _, delta in ipairs(offsets) do
                    for depth = 1, 4 do
                        options[#options + 1] = { x = area.x1 - depth, y = y + delta }
                        options[#options + 1] = { x = area.x2 + depth, y = y + delta }
                        options[#options + 1] = { x = x + delta, y = area.y1 - depth }
                        options[#options + 1] = { x = x + delta, y = area.y2 + depth }
                    end
                end
            end
            table.sort(options, function(a, b)
                local da = math.abs(a.x - x) + math.abs(a.y - y)
                local db = math.abs(b.x - x) + math.abs(b.y - y)
                return da < db
            end)
            for _, pos in ipairs(options) do
                local key = tostring(pos.x) .. ":" .. tostring(pos.y) .. ":" .. tostring(z)
                if not reservedTargets[key] and validOutsideSquare(cell, zone, pos.x, pos.y, z) then
                    reservedTargets[key] = true
                    return { x = pos.x, y = pos.y, z = z }
                end
            end
        end
    end
    return nil
end

local function sendZombieMoves(players, payload)
    if #payload == 0 then return end
    local cfg = settings()
    local radius = cfg.activeMargin + 80
    local radiusSquared = radius * radius
    for _, player in ipairs(players) do
        local px, py = player:getX(), player:getY()
        local relevant = false
        for _, move in ipairs(payload) do
            local dx, dy = px - move.x, py - move.y
            if dx * dx + dy * dy <= radiusSquared then relevant = true; break end
        end
        if relevant then S.sendOne(player, "moveZombies", { moves = payload }) end
    end
end

local function sendZombieProfiles(players, payload)
    if #payload == 0 then return end
    local cfg = settings()
    local radius = cfg.activeMargin + 80
    local radiusSquared = radius * radius
    for _, player in ipairs(players) do
        local px, py = player:getX(), player:getY()
        local relevant = false
        for _, profile in ipairs(payload) do
            local dx, dy = px - profile.x, py - profile.y
            if dx * dx + dy * dy <= radiusSquared then relevant = true; break end
        end
        if relevant then S.sendOne(player, "zombieProfiles", { profiles = payload }) end
    end
end

function S.refreshZombieProfiles(zoneId)
    if not S.isReady() or not ZRZ.sandboxEnabled() then return 0 end
    local players = playersTable()
    if #players == 0 then return 0 end
    local cell = players[1] and players[1]:getCell()
    local list = cell and cell:getZombieList()
    if not list then return 0 end

    local wantedZoneId = zoneId and tostring(zoneId) or nil
    local payload = {}
    for i = 0, list:size() - 1 do
        local zed = list:get(i)
        if zed and not isBandit(zed) then
            local zone, rules = S.resolveGroup(zed:getX(), zed:getY(), zed:getZ(), "zombies")
            if zone and rules and rules.mode == "override" and (not wantedZoneId or tostring(zone.id) == wantedZoneId) then
                local ok, speedProfile = pcall(applyProfile, zed, rules, false)
                if ok and speedProfile then
                    payload[#payload + 1] = {
                        id = zombieId(zed),
                        speed = speedProfile,
                        x = zed:getX(),
                        y = zed:getY(),
                    }
                end
            end
        end
    end
    sendZombieProfiles(players, payload)
    return #payload
end

local function boundaryPass(players)
    local zones = activeZones(players, true)
    if #zones == 0 then lastPositions = {}; return end
    local active = {}
    for _, zone in ipairs(zones) do active[zone.id] = true end
    local cell = players[1] and players[1]:getCell()
    local list = cell and cell:getZombieList()
    if not list then return end
    local cfg = settings()
    local removals, moves, seenIds = {}, {}, {}
    for i = 0, list:size() - 1 do
        local zed = list:get(i)
        if zed then
            local id = zombieId(zed)
            seenIds[id] = true
            local x, y, z = zed:getX(), zed:getY(), zed:getZ()
            local previous = lastPositions[id]
            local zone, rules = S.resolveGroup(x, y, z, "zombies")
            local relevantNow = zone and active[zone.id] == true
            local relevantBefore = previous and previous.zoneId and active[previous.zoneId] == true
            if relevantNow or relevantBefore then
                local exitBlocked = false
                if previous and previous.zoneId and (not zone or previous.zoneId ~= zone.id) then
                    local old = S.getZones()[previous.zoneId]
                    local oldRules = old and old.rules and old.rules.zombies
                    if old and oldRules and oldRules.blockExit and not isBandit(zed) and #moves < cfg.maxMove then
                        moves[#moves + 1] = { zed = zed, zone = old, restore = previous }
                        exitBlocked = true
                    end
                end
                if exitBlocked then
                    -- Preserve the last accepted position until the move is applied.
                elseif relevantNow and rules and rules.mode == "override" then
                    local bandit = isBandit(zed)
                    local action = bandit and rules.banditAction or rules.existingAction
                    local crossedIn = not previous or previous.zoneId ~= zone.id
                    if action == "Remove" then
                        if #removals < cfg.maxRemove then removals[#removals + 1] = zed end
                    elseif action == "MoveOut" or (not bandit and rules.blockEntry and crossedIn) then
                        if #moves < cfg.maxMove then
                            moves[#moves + 1] = { zed = zed, zone = zone }
                            pcall(restoreChanceOverride, zed)
                        end
                    end
                    lastPositions[id] = { x = x, y = y, z = z, zoneId = zone.id }
                else
                    pcall(restoreChanceOverride, zed)
                    lastPositions[id] = nil
                end
            else
                lastPositions[id] = nil
            end
        end
    end
    for _, zed in ipairs(removals) do removeZombie(zed) end
    local movePayload, failedMoves = {}, 0
    local reservedTargets = {}
    for _, item in ipairs(moves) do
        local target
        if item.restore then
            target = { x = item.restore.x, y = item.restore.y, z = item.restore.z }
        else
            target = outsideTarget(item.zed, item.zone, cell, reservedTargets)
        end
        if target and teleportZombie(item.zed, target) then
            local id = zombieId(item.zed)
            local movedX = math.floor(target.x)
            local movedY = math.floor(target.y)
            local movedZ = math.floor(target.z)
            movePayload[#movePayload + 1] = { id = id, x = movedX, y = movedY, z = movedZ }
            lastPositions[id] = {
                x = movedX, y = movedY, z = movedZ,
                zoneId = item.restore and item.restore.zoneId or nil,
            }
        else
            failedMoves = failedMoves + 1
        end
    end
    sendZombieMoves(players, movePayload)
    if #movePayload > 0 or failedMoves > 0 then
        log(2, "Boundary pass: removed=" .. tostring(#removals)
            .. " moved=" .. tostring(#movePayload) .. " failed=" .. tostring(failedMoves))
    end
    for id in pairs(lastPositions) do
        if not seenIds[id] then lastPositions[id] = nil end
    end
end

local function populationPass(players)
    local zones = activeZones(players, false)
    if #zones == 0 then return end
    local active = {}
    local counts = {}
    for _, zone in ipairs(zones) do active[zone.id] = zone; counts[zone.id] = 0 end
    local cell = players[1] and players[1]:getCell()
    local list = cell and cell:getZombieList()
    if not list then return end
    -- Zombies do not move while this Lua pass runs, so each one's zone is
    -- resolved once and reused by the counting, profile and trim loops (the
    -- trim loop used to resolve the whole list again for every zone).
    local resolvedZone, resolvedRules = {}, {}
    local function zoneOf(zed)
        local zone = resolvedZone[zed]
        if zone == nil then
            local rules
            zone, rules = S.resolveGroup(zed:getX(), zed:getY(), zed:getZ(), "zombies")
            resolvedZone[zed] = zone or false
            resolvedRules[zed] = rules or false
            return zone, rules
        end
        if zone == false then return nil, nil end
        return zone, resolvedRules[zed] or nil
    end
    for i = 0, list:size() - 1 do
        local zed = list:get(i)
        if zed then
            local zone, rules = zoneOf(zed)
            if zone and active[zone.id] and not isBandit(zed) then
                counts[zone.id] = (counts[zone.id] or 0) + 1
            end
        end
    end
    local listSize = list:size()
    local profileBudget = 40
    local profilePayload = {}
    local visited = 0
    -- Rotate through the loaded list so populations larger than the per-pass
    -- budget are eventually profiled, including zombies created elsewhere.
    local index = listSize > 0 and (profileCursor % listSize) or 0
    while visited < listSize and profileBudget > 0 do
        local zed = list:get(index)
        if zed and not wasRemovedThisTick(zed) then
            local zone, rules = zoneOf(zed)
            if zone and active[zone.id] and not isBandit(zed) then
                local ok, speedProfile = pcall(applyProfile, zed, rules, false)
                if ok and speedProfile then
                    profilePayload[#profilePayload + 1] = {
                        id = zombieId(zed),
                        speed = speedProfile,
                        x = zed:getX(),
                        y = zed:getY(),
                    }
                end
                profileBudget = profileBudget - 1
            end
        end
        index = (index + 1) % listSize
        visited = visited + 1
    end
    profileCursor = index
    sendZombieProfiles(players, profilePayload)
    local cfg = settings()
    local spawnBudget, removeBudget = cfg.maxSpawn, cfg.maxRemove
    local nowHour, nowMs = worldHours(), getTimestampMs()
    for _, zone in ipairs(zones) do
        local rules = zone.rules.zombies
        local state = zoneRuntime(zone)
        local occupied = ZRZ.zoneContains(zone, players[1]:getX(), players[1]:getY(), players[1]:getZ())
        if not occupied then
            for _, player in ipairs(players) do
                if ZRZ.zoneContains(zone, player:getX(), player:getY(), player:getZ()) then occupied = true; break end
            end
        end
        if occupied then state.lastSeenHour = nowHour; runtimeDirty = true end
        local minimum, target, maximum = populationBounds(zone, rules)
        local current = counts[zone.id] or 0

        local advancedMaximum = injectionMaximum(rules)
        local trimMaximum = nil
        if rules.populationControl and rules.trimPopulationExcess then
            trimMaximum = maximum
        end
        if rules.injectionMode ~= "disabled" and rules.trimInjectionExcess and advancedMaximum > 0 then
            trimMaximum = math.max(trimMaximum or 0, advancedMaximum)
        end
        if trimMaximum and current > trimMaximum and removeBudget > 0 then
            local needed = math.min(current - trimMaximum, removeBudget)
            local toRemove = {}
            for i = list:size() - 1, 0, -1 do
                if #toRemove >= needed then break end
                local zed = list:get(i)
                if zed then
                    local effective = zoneOf(zed)
                    if effective == zone and not isBandit(zed) then toRemove[#toRemove + 1] = zed end
                end
            end
            for _, zed in ipairs(toRemove) do removeZombie(zed) end
            local removed = #toRemove
            current = current - removed
            removeBudget = removeBudget - removed
        end

        preparePopulationState(state, rules)
        prepareInjectionState(state, rules, nowHour)
        local unseenOk = nowHour - (state.lastSeenHour or 0) >= rules.unseenHours
        local occupiedOk = rules.allowRespawnWhileOccupied or not occupied
        local respawnOk = rules.respawnEnabled and nowHour >= (state.nextRespawnHour or 0) and unseenOk and occupiedOk
        if current >= target then state.refillRemaining = 0 end
        if rules.populationControl and current < minimum and respawnOk and (state.refillRemaining or 0) <= 0 then
            state.refillRemaining = math.max(0, target - current)
            state.nextRespawnHour = nowHour + rules.respawnHours
            runtimeDirty = true
        end
        local refillQueue = math.max(0, state.refillRemaining or 0)

        if advancedMaximum > 0 then
            state.injectionRemaining = math.min(math.max(0, state.injectionRemaining or 0), math.max(0, advancedMaximum - current))
        end

        if not occupiedOk then refillQueue = 0 end
        if maximum > 0 then refillQueue = math.min(refillQueue, math.max(0, maximum - current)) end
        if refillQueue > 0 and spawnBudget > 0 and nowMs >= (state.nextRefillBatchMs or 0) then
            local amount = math.min(refillQueue, 3, spawnBudget)
            local made = 0
            local simpleRules = refillSpawnRules(rules)
            for _ = 1, amount do if spawnOne(zone, simpleRules, cell, players) then made = made + 1 end end
            spawnBudget = spawnBudget - made
            current = current + made
            state.nextRefillBatchMs = nowMs + 10000
            state.refillRemaining = math.max(0, (state.refillRemaining or 0) - made)
            runtimeDirty = true
            if made > 0 then log(2, zone.name .. ": source=sandbox current=" .. current .. " target=" .. target .. " spawned=" .. made) end
        elseif rules.populationControl and current < minimum then
            local reason
            if target == 0 then
                reason = "vanillaExpected=0 nesta area, vanillaMultiplier sem efeito"
            elseif not rules.respawnEnabled then
                reason = "respawnEnabled=false"
            elseif not occupiedOk then
                reason = "zona ocupada e allowRespawnWhileOccupied=false"
            elseif not unseenOk then
                reason = "aguardando unseenHours"
            elseif nowHour < (state.nextRespawnHour or 0) then
                reason = string.format("cooldown de respawn ativo, %.1fh restantes", (state.nextRespawnHour or 0) - nowHour)
            elseif refillQueue <= 0 then
                reason = "aguardando proximo ciclo de respawn (respawnOk mas refillQueue ainda nao calculado)"
            elseif spawnBudget <= 0 then
                reason = "orcamento ZombieMaxSpawnPerCycle esgotado neste ciclo"
            else
                reason = "aguardando proximo lote (nextRefillBatchMs)"
            end
            log(3, zone.name .. ": source=sandbox blocked current=" .. current .. " target=" .. target .. " reason=" .. reason)
        end
    end
    saveRuntime()
end

local function injectionPass(players)
    local zones = activeInjectionZones(players)
    if #zones == 0 then return end
    local cell = players[1] and players[1]:getCell()
    local list = cell and cell:getZombieList()
    if not list then return end

    local cfg = settings()
    local nowMs, nowHour = getTimestampMs(), worldHours()
    if lastInjectionBudgetMs <= 0 then
        lastInjectionBudgetMs = nowMs
        injectionTokens = math.max(injectionTokens, cfg.maxInjectionPerSecond)
    end
    local elapsedMs = math.max(0, nowMs - lastInjectionBudgetMs)
    lastInjectionBudgetMs = nowMs
    local tokenCap = math.max(cfg.maxInjectionPerSecond, cfg.maxInjectionPerSecond * 2)
    injectionTokens = math.min(tokenCap, injectionTokens + (cfg.maxInjectionPerSecond * elapsedMs / 1000))
    if injectionTokens < 1 then return end

    local dueZones, active, counts = {}, {}, {}
    for _, zone in ipairs(zones) do
        local rules = zone.rules.zombies
        local state = zoneRuntime(zone)
        if prepareInjectionState(state, rules, nowHour) and nowMs >= (state.nextInjectionBatchMs or 0) then
            dueZones[#dueZones + 1] = zone
            active[zone.id] = zone
            counts[zone.id] = 0
        end
    end
    if #dueZones == 0 then
        saveRuntime()
        return
    end

    table.sort(dueZones, function(a, b)
        local sa = zoneRuntime(a).nextInjectionBatchMs or 0
        local sb = zoneRuntime(b).nextInjectionBatchMs or 0
        if sa == sb then return tostring(a.id) < tostring(b.id) end
        return sa < sb
    end)

    local profileBudget = 20
    for i = 0, list:size() - 1 do
        local zed = list:get(i)
        if zed and not wasRemovedThisTick(zed) then
            local zone, rules = S.resolveGroup(zed:getX(), zed:getY(), zed:getZ(), "zombies")
            if zone and active[zone.id] and not isBandit(zed) then
                counts[zone.id] = (counts[zone.id] or 0) + 1
                if profileBudget > 0 then
                    pcall(applyProfile, zed, rules, false)
                    profileBudget = profileBudget - 1
                end
            end
        end
    end

    for _, zone in ipairs(dueZones) do
        if injectionTokens < 1 then
            log(3, "injection: token budget (ZombieMaxInjectionPerSecond) esgotado, zonas restantes aguardam proximo tick")
            break
        end
        local rules = zone.rules.zombies
        local state = zoneRuntime(zone)
        local current = counts[zone.id] or 0
        local injectionQueue = computeInjectionQueue(state, rules, current, nowHour)

        if injectionQueue > 0 then
            local amount = math.min(injectionQueue, rules.spawnBatchSize, math.floor(injectionTokens))
            local made = 0
            for _ = 1, amount do
                if spawnOne(zone, rules, cell, players) then made = made + 1 end
            end
            injectionTokens = math.max(0, injectionTokens - made)
            counts[zone.id] = current + made
            state.nextInjectionBatchMs = nowMs + rules.spawnBatchIntervalSeconds * 1000
            state.injectedTotal = (state.injectedTotal or 0) + made
            if state.injectionRemaining ~= nil then
                state.injectionRemaining = math.max(0, state.injectionRemaining - made)
            end
            runtimeDirty = true
            if made > 0 then
                log(2, zone.name .. ": source=injection current=" .. tostring(counts[zone.id])
                    .. " spawned=" .. tostring(made)
                    .. " tokens=" .. tostring(math.floor(injectionTokens)))
            end
        else
            state.nextInjectionBatchMs = nowMs + math.max(1000, rules.spawnBatchIntervalSeconds * 1000)
            runtimeDirty = true
            local durationOk = rules.injectionDurationHours <= 0
                or nowHour - (state.injectionStartedHour or nowHour) <= rules.injectionDurationHours
            local lifetimeOk = rules.injectionLifetimeLimit <= 0
                or (state.injectedTotal or 0) < rules.injectionLifetimeLimit
            local advancedMaximum = injectionMaximum(rules)
            local reason
            if not durationOk then
                reason = "injectionDurationHours expirado"
            elseif not lifetimeOk then
                reason = "injectionLifetimeLimit atingido (" .. tostring(state.injectedTotal or 0) .. ")"
            elseif advancedMaximum > 0 and current >= advancedMaximum then
                reason = "populacao atual >= injectionMaximumPopulation/injectionAmount"
            else
                reason = "sem deficit para o injectionMode atual (" .. tostring(rules.injectionMode) .. ")"
            end
            log(3, zone.name .. ": source=injection blocked current=" .. tostring(current) .. " reason=" .. reason)
        end
    end
    saveRuntime()
end

-- A pass that takes long enough to be felt as a server hitch is logged with
-- its duration and the loaded zombie count (at most once every few minutes
-- per pass), so a slow one can be traced from the server log.
local SLOW_PASS_LOG_MS = 100
local SLOW_PASS_LOG_INTERVAL_MS = 5 * 60 * 1000
local slowPassLoggedAt = {}

local function runPass(name, pass, players, now)
    local startedAt = getTimestampMs()
    local ok, err = pcall(pass, players)
    if not ok then ZRZ.log("ERROR", "Zombie " .. name .. " engine: " .. tostring(err)) end
    local elapsed = getTimestampMs() - startedAt
    if elapsed >= SLOW_PASS_LOG_MS and now - (slowPassLoggedAt[name] or 0) >= SLOW_PASS_LOG_INTERVAL_MS then
        slowPassLoggedAt[name] = now
        local cell = players[1] and players[1]:getCell()
        local list = cell and cell:getZombieList()
        ZRZ.log("WARN", "Slow zombie " .. name .. " pass: " .. tostring(elapsed) .. "ms zombies="
            .. tostring(list and list:size() or 0) .. " players=" .. tostring(#players))
    end
end

-- At most ONE pass per tick.  They used to line up (the 1 s injection pass
-- falls on the 5 s boundary tick, and every 45 s on the population tick too),
-- and each sweeps the whole loaded zombie list, so the sweeps piled up into a
-- single long tick.  A pass that is due while another one ran simply runs on
-- the next tick (one server tick later); its own schedule is unchanged.
Events.OnTick.Add(function()
    if not S.isReady() then return end
    pruneOrphanedZoneRuntime()
    if not ZRZ.sandboxEnabled() then return end
    local players = playersTable()
    if #players == 0 then return end
    local now = getTimestampMs()
    local cfg = settings()
    if removedThisTickCount > 0 then
        for k in pairs(removedThisTick) do removedThisTick[k] = nil end
        removedThisTickCount = 0
    end
    if now >= nextBoundaryRun then
        nextBoundaryRun = now + cfg.boundaryMs
        updateZoneSeenTimes(players)
        runPass("boundary", boundaryPass, players, now)
    elseif now >= nextInjectionRun then
        nextInjectionRun = now + cfg.injectionTickMs
        runPass("injection", injectionPass, players, now)
    elseif now >= nextPopulationRun then
        nextPopulationRun = now + cfg.populationMs
        runPass("population", populationPass, players, now)
    end
end)

Events.OnInitGlobalModData.Add(loadRuntime)
Events.OnSave.Add(saveRuntime)
