-- Zones Refugio Z - loot chunk/job engine: persisted, resumable container scan.
-- Split out of ZRZ_LootEngine.lua: Kahlua caps a single file's main chunk at
-- 200 top-level locals (see ZRZ_OutpostServerHelpers.lua for the precedent).
-- The scan/gate/fill primitives (policy) live in ZRZ_LootEngine.lua and are
-- called back into from here via the ZRZ.Loot.Core table; this file owns only
-- the mechanical chunk-plan/job/cycle state machine (ported and adapted from
-- the ZoneLootRefill workshop mod's chunked scan engine).
if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._lootEngineHelpersLoaded then return end
ZRZ._lootEngineHelpersLoaded = true

ZRZ.Loot = ZRZ.Loot or {}
ZRZ.Loot.Core = ZRZ.Loot.Core or {}
local H = ZRZ.Loot
local Core = ZRZ.Loot.Core
local S = ZRZ.Server

local ACTIVE_CYCLE_VERSION = 1
local PENDING_CREATE_RETRY_MS = 1000
-- Chunks are only looked for around online players (the server only keeps
-- chunks loaded near them), so the cost no longer grows with the zone's size.
local PLAYER_CHUNK_RADIUS = 12
-- Wall-clock cap for the square scan of one job in one tick, on top of
-- LootSquaresPerTick; keeps the OnTick from eating the server frame.
local SCAN_TIME_BUDGET_MS = 3
local SCAN_TIME_CHECK_EVERY = 32

local Jobs = {}
local ZoneJob = {}
local PendingZones = {}
local ZoneCreateRetryAtMs = {}

local function resolveWorldChunkSize()
    if getChunkSizeInSquares then
        local ok, value = pcall(getChunkSizeInSquares)
        value = tonumber(value)
        if ok and value and value >= 1 then return math.floor(value) end
    end
    return math.floor(ZRZ.CHUNK_SIZE or 8)
end

local WORLD_CHUNK_SIZE = resolveWorldChunkSize()

local function getAnyOnlinePlayer()
    if not getOnlinePlayers then return nil end
    local ok, players = pcall(getOnlinePlayers)
    if not ok or not players then return nil end
    local ok2, size = pcall(function() return players:size() end)
    if not ok2 or not size then return nil end
    for i = 0, size - 1 do
        local okGet, p = pcall(function() return players:get(i) end)
        if okGet and p then return p end
    end
    return nil
end
H.getAnyOnlinePlayer = getAnyOnlinePlayer

local function areasSignature(areas)
    local parts = {}
    for _, area in ipairs(areas or {}) do
        parts[#parts + 1] = table.concat({
            area.x1, area.y1, area.x2, area.y2, area.minZ, area.maxZ,
        }, ",")
    end
    return table.concat(parts, ";")
end

local function nextCycleId(zoneId)
    return tostring(zoneId) .. ":" .. tostring(getTimestampMs and getTimestampMs() or 0) .. ":" .. tostring(ZombRand(1000000))
end

local function createPersistentCycle(zone)
    return {
        version = ACTIVE_CYCLE_VERSION,
        cycleId = nextCycleId(zone.id),
        status = "ARMED",
        startedAtHours = ZRZ.getWorldAgeHours(),
        lastUpdatedHours = ZRZ.getWorldAgeHours(),
        resumeCount = 0,
        zoneRevision = zone.revision or 1,
        chunkSize = WORLD_CHUNK_SIZE,
        areasSignature = areasSignature(zone.areas),
        chunksTotal = 0,
        chunksProcessed = 0,
        processedChunks = {},
        activeChunkKey = nil,
        completedContainersByChunk = {},
    }
end

local function persistentCycleMatchesZone(zone, cycle)
    if not zone or not cycle or cycle.version ~= ACTIVE_CYCLE_VERSION then return false, "missing_or_unsupported" end
    if cycle.chunkSize ~= WORLD_CHUNK_SIZE then return false, "chunk_size_changed" end
    if cycle.zoneRevision ~= (zone.revision or 1) then return false, "zone_revision_changed" end
    if cycle.areasSignature ~= areasSignature(zone.areas) then return false, "zone_areas_changed" end
    if type(cycle.processedChunks) ~= "table" or type(cycle.completedContainersByChunk) ~= "table" then
        return false, "progress_maps_invalid"
    end
    return true
end
H.persistentCycleMatchesZone = persistentCycleMatchesZone

local function getLoadedWorldChunk(cell, chunkX, chunkY)
    if not cell then return nil end
    if cell.getChunk then
        local ok, chunk = pcall(function() return cell:getChunk(chunkX, chunkY) end)
        if ok and chunk then return chunk end
    end
    if cell.getChunkForGridSquare then
        local ok, chunk = pcall(function()
            return cell:getChunkForGridSquare(chunkX * WORLD_CHUNK_SIZE, chunkY * WORLD_CHUNK_SIZE, 0)
        end)
        if ok and chunk then return chunk end
    end
    return nil
end

local function buildZoneChunkPlan(zone)
    local chunks = {}
    for areaIndex, area in ipairs(zone.areas or {}) do
        local minChunkX = math.floor(area.x1 / WORLD_CHUNK_SIZE)
        local maxChunkX = math.floor(area.x2 / WORLD_CHUNK_SIZE)
        local minChunkY = math.floor(area.y1 / WORLD_CHUNK_SIZE)
        local maxChunkY = math.floor(area.y2 / WORLD_CHUNK_SIZE)
        for chunkY = minChunkY, maxChunkY do
            for chunkX = minChunkX, maxChunkX do
                local worldX, worldY = chunkX * WORLD_CHUNK_SIZE, chunkY * WORLD_CHUNK_SIZE
                local minX = math.max(area.x1, worldX)
                local maxX = math.min(area.x2, worldX + WORLD_CHUNK_SIZE - 1)
                local minY = math.max(area.y1, worldY)
                local maxY = math.min(area.y2, worldY + WORLD_CHUNK_SIZE - 1)
                chunks[#chunks + 1] = {
                    areaIndex = areaIndex,
                    key = tostring(areaIndex) .. ":" .. tostring(chunkX) .. ":" .. tostring(chunkY),
                    chunkX = chunkX, chunkY = chunkY,
                    minX = minX, maxX = maxX, minY = minY, maxY = maxY,
                    minZ = math.floor(area.minZ or 0), maxZ = math.floor(area.maxZ or 7),
                    status = "PENDING",
                }
            end
        end
    end
    return chunks
end

-- Calls fn(areaIndex, chunkX, chunkY) for every chunk of the zone's areas
-- that lies within PLAYER_CHUNK_RADIUS of an online player; stops and
-- returns true as soon as fn returns true.
local function forEachZoneChunkNearPlayers(areas, fn)
    if type(areas) ~= "table" or not getOnlinePlayers then return false end
    local online = getOnlinePlayers()
    if not online then return false end
    local R = PLAYER_CHUNK_RADIUS
    for i = 0, online:size() - 1 do
        local p = online:get(i)
        if p then
            local pcx = math.floor(p:getX() / WORLD_CHUNK_SIZE)
            local pcy = math.floor(p:getY() / WORLD_CHUNK_SIZE)
            for areaIndex, area in ipairs(areas) do
                local minCX = math.max(math.floor(area.x1 / WORLD_CHUNK_SIZE), pcx - R)
                local maxCX = math.min(math.floor(area.x2 / WORLD_CHUNK_SIZE), pcx + R)
                local minCY = math.max(math.floor(area.y1 / WORLD_CHUNK_SIZE), pcy - R)
                local maxCY = math.min(math.floor(area.y2 / WORLD_CHUNK_SIZE), pcy + R)
                if minCX <= maxCX and minCY <= maxCY then
                    for cy = minCY, maxCY do
                        for cx = minCX, maxCX do
                            if fn(areaIndex, cx, cy) then return true end
                        end
                    end
                end
            end
        end
    end
    return false
end

local function zoneHasLoadedSquares(zone)
    local cell = getCell()
    if not cell then return false end
    return forEachZoneChunkNearPlayers(zone.areas, function(_, cx, cy)
        return getLoadedWorldChunk(cell, cx, cy) ~= nil
    end)
end
H.zoneHasLoadedSquares = zoneHasLoadedSquares

local function setZonePending(zoneId, nowHours)
    local pending = PendingZones[zoneId]
    if pending then
        if pending.atHours == nil or pending.atHours > nowHours then pending.atHours = nowHours end
        return
    end
    PendingZones[zoneId] = { atHours = nowHours }
end

local function clearZonePending(zoneId)
    PendingZones[zoneId] = nil
    ZoneCreateRetryAtMs[zoneId] = nil
end

local function initZoneScan(job, cycle)
    job.chunks = buildZoneChunkPlan(job.zoneRef)
    local validProcessed = {}
    local processedCount = 0
    for _, chunk in ipairs(job.chunks) do
        if cycle.processedChunks[chunk.key] == true then
            chunk.status = "PROCESSED"
            validProcessed[chunk.key] = true
            processedCount = processedCount + 1
        end
    end
    job.chunkGrid = {}
    for _, chunk in ipairs(job.chunks) do
        local byArea = job.chunkGrid[chunk.areaIndex]
        if not byArea then byArea = {}; job.chunkGrid[chunk.areaIndex] = byArea end
        local row = byArea[chunk.chunkY]
        if not row then row = {}; byArea[chunk.chunkY] = row end
        row[chunk.chunkX] = chunk
    end
    cycle.processedChunks = validProcessed
    cycle.chunksProcessed = processedCount
    cycle.chunksTotal = #job.chunks
    job.chunksTotal = #job.chunks
    job.chunksProcessed = processedCount
    job.phase = "WAIT_CHUNKS"
    job.chunkWake = true
    job.nextChunkProbeMs = 0
end

local function armCycleForZone(zone, nowHours)
    local runtime = Core.zoneRuntime(zone)
    if runtime.activeCycle then return runtime.activeCycle, false end
    local cycle = createPersistentCycle(zone)
    cycle.startedAtHours = nowHours
    cycle.lastUpdatedHours = nowHours
    runtime.activeCycle = cycle
    Core.markRuntimeDirty()
    setZonePending(zone.id, nowHours)
    ZRZ.log("LOOT", "cycle armed: zone=" .. tostring(zone.name) .. " id=" .. tostring(zone.id) .. " cycleId=" .. tostring(cycle.cycleId))
    return cycle, true
end
H.armCycleForZone = armCycleForZone

local function setJobWaitingForChunks(job, reason)
    job.phase = "WAIT_CHUNKS"
    job.chunkWake = false
    job.nextChunkProbeMs = (getTimestampMs and getTimestampMs() or 0) + 1000
    setZonePending(job.zoneId, ZRZ.getWorldAgeHours())
end

local function getChunkScanZBounds(chunk, loadedChunk)
    local scanMinZ, scanMaxZ = chunk.minZ, chunk.maxZ
    if not loadedChunk then return scanMinZ, scanMaxZ end
    local okMin, chunkMinZ = pcall(function() return loadedChunk:getMinLevel() end)
    local okMax, chunkMaxZ = pcall(function() return loadedChunk:getMaxLevel() end)
    chunkMinZ, chunkMaxZ = tonumber(chunkMinZ), tonumber(chunkMaxZ)
    if not okMin or not okMax or chunkMinZ == nil or chunkMaxZ == nil or chunkMinZ > chunkMaxZ then
        return scanMinZ, scanMaxZ
    end
    return math.max(scanMinZ, math.floor(chunkMinZ)), math.min(scanMaxZ, math.floor(chunkMaxZ))
end

local function resetChunkWorkingState(job)
    job.currentChunk = nil
    job.scan = nil
    job.containers = {}
    job.containerSeen = {}
    job.containerProgressKeys = {}
    job.completedContainers = nil
    job.refillIdx = 1
end

local function findPendingLoadedChunk(job, cell)
    local grid = job.chunkGrid
    if not grid then return nil, nil end
    local hit, hitLoaded = nil, nil
    forEachZoneChunkNearPlayers(job.zoneRef and job.zoneRef.areas, function(areaIndex, cx, cy)
        local byArea = grid[areaIndex]
        local row = byArea and byArea[cy]
        local chunk = row and row[cx]
        if not chunk or chunk.status ~= "PENDING" then return false end
        local loaded = getLoadedWorldChunk(cell, cx, cy)
        if not loaded then return false end
        hit, hitLoaded = chunk, loaded
        return true
    end)
    return hit, hitLoaded
end

local function startNextLoadedChunk(job)
    local cell = getCell()
    if not cell then return false end
    local chunk, loadedChunk = findPendingLoadedChunk(job, cell)
    if chunk then
        chunk.status = "SCANNING"
        job.currentChunk = chunk
        job.containers = {}
        job.containerSeen = {}
        job.containerProgressKeys = {}
        job.refillIdx = 1

        local cycle = job.cycleRef
        cycle.completedContainersByChunk = cycle.completedContainersByChunk or {}
        cycle.completedContainersByChunk[chunk.key] = cycle.completedContainersByChunk[chunk.key] or {}
        cycle.activeChunkKey = chunk.key
        job.completedContainers = cycle.completedContainersByChunk[chunk.key]

        local scanMinZ, scanMaxZ = getChunkScanZBounds(chunk, loadedChunk)
        if scanMinZ > scanMaxZ then
            job.scan = nil
            job.phase = "REFILL_CHUNK"
            return true
        end
        job.scan = {
            x = chunk.minX, y = chunk.minY, z = scanMinZ,
            minX = chunk.minX, maxX = chunk.maxX,
            minY = chunk.minY, maxY = chunk.maxY,
            minZ = scanMinZ, maxZ = scanMaxZ,
        }
        job.phase = "SCAN_CHUNK"
        return true
    end
    return false
end

local function abandonCurrentChunk(job, reason)
    local chunk = job.currentChunk
    if chunk then chunk.status = "PENDING" end
    job.chunksRetried = (job.chunksRetried or 0) + 1
    resetChunkWorkingState(job)
    setJobWaitingForChunks(job, reason)
end

local function doZoneScanTick(job, budgetSquares)
    local cell = getCell()
    if not cell or not job.scan or not job.currentChunk then
        abandonCurrentChunk(job, "scan_state_unavailable")
        return
    end
    if not getLoadedWorldChunk(cell, job.currentChunk.chunkX, job.currentChunk.chunkY) then
        abandonCurrentChunk(job, "chunk_unloaded_during_scan")
        return
    end

    local s = job.scan
    local processed = 0
    local deadline = (getTimestampMs and getTimestampMs() or 0) + SCAN_TIME_BUDGET_MS
    while processed < budgetSquares do
        local square = cell:getGridSquare(s.x, s.y, s.z)
        if square then Core.scanSquareForContainers(job, square) end
        processed = processed + 1
        if processed % SCAN_TIME_CHECK_EVERY == 0 and getTimestampMs and getTimestampMs() >= deadline then
            budgetSquares = processed -- stop after advancing the cursor below
        end

        s.x = s.x + 1
        if s.x > s.maxX then
            s.x = s.minX
            s.y = s.y + 1
            if s.y > s.maxY then
                s.y = s.minY
                s.z = s.z + 1
                if s.z > s.maxZ then
                    job.currentChunkContainerCount = #(job.containers or {})
                    job.scannedContainers = (job.scannedContainers or 0) + job.currentChunkContainerCount
                    job.phase = "REFILL_CHUNK"
                    job.scan = nil
                    break
                end
            end
        end
    end
end

local function finishCurrentChunk(job)
    local chunk = job.currentChunk
    if not chunk then
        abandonCurrentChunk(job, "missing_current_chunk")
        return
    end
    chunk.status = "PROCESSED"
    job.chunksProcessed = (job.chunksProcessed or 0) + 1
    local cycle = job.cycleRef
    cycle.processedChunks[chunk.key] = true
    cycle.completedContainersByChunk[chunk.key] = nil
    cycle.activeChunkKey = nil
    cycle.chunksProcessed = job.chunksProcessed
    resetChunkWorkingState(job)

    if job.chunksProcessed >= (job.chunksTotal or 0) then
        H.completeLootCycle(job)
    elseif startNextLoadedChunk(job) then
        -- continued directly into the next loaded chunk
    else
        setJobWaitingForChunks(job, "no_loaded_pending_chunks")
    end
end

local function removeLootJob(job)
    ZoneJob[job.zoneId] = nil
    Jobs[job.jobKey] = nil
end

function H.completeLootCycle(job)
    local zone = S.getZones()[job.zoneId]
    local fatalFailure = (job.attempted or 0) > 0 and (job.refilled or 0) == 0 and (job.refillErrors or 0) > 0
    if zone and not fatalFailure then
        local runtime = Core.zoneRuntime(zone)
        runtime.lastRespawnHour = ZRZ.getWorldAgeHours()
        runtime.activeCycle = nil
        Core.markRuntimeDirty()
        clearZonePending(zone.id)
        ZRZ.log("LOOT", "cycle complete: zone=" .. tostring(job.zoneName) .. " id=" .. tostring(job.zoneId)
            .. " chunks=" .. tostring(job.chunksProcessed or 0) .. "/" .. tostring(job.chunksTotal or 0)
            .. " attempted=" .. tostring(job.attempted or 0) .. " refilled=" .. tostring(job.refilled or 0)
            .. " itemsAdded=" .. tostring(job.itemsAdded or 0) .. " errors=" .. tostring(job.refillErrors or 0))
    elseif fatalFailure then
        ZRZ.log("ERROR", "cycle failed without a single successful refill: zone=" .. tostring(job.zoneId)
            .. " attempted=" .. tostring(job.attempted or 0) .. " errors=" .. tostring(job.refillErrors or 0))
        if zone then
            local runtime = Core.zoneRuntime(zone)
            runtime.activeCycle = nil
            Core.markRuntimeDirty()
            setZonePending(zone.id, ZRZ.getWorldAgeHours())
        end
    end
    removeLootJob(job)
end

function H.createJobForZone(zone)
    if not zone or not zone.id then return false end

    local nowMs = getTimestampMs and getTimestampMs() or 0
    if nowMs < (ZoneCreateRetryAtMs[zone.id] or 0) then return false end
    ZoneCreateRetryAtMs[zone.id] = nowMs + PENDING_CREATE_RETRY_MS

    local player = getAnyOnlinePlayer()
    if not player then return false end

    local runtime = Core.zoneRuntime(zone)
    local nowHours = ZRZ.getWorldAgeHours()
    local cycle = runtime.activeCycle
    local resumed = false
    if cycle then
        local matches, reason = persistentCycleMatchesZone(zone, cycle)
        if not matches then
            ZRZ.log("WARN", "persistent loot cycle discarded: zone=" .. tostring(zone.id) .. " reason=" .. tostring(reason))
            runtime.activeCycle = nil
            cycle = nil
        elseif cycle.status ~= "ARMED" or (cycle.chunksProcessed or 0) > 0 or cycle.activeChunkKey ~= nil then
            resumed = true
            cycle.resumeCount = (cycle.resumeCount or 0) + 1
        end
    end
    if not cycle then
        cycle = armCycleForZone(zone, nowHours)
    end
    cycle.status = "WAIT_CHUNKS"
    cycle.lastUpdatedHours = nowHours
    Core.markRuntimeDirty()

    local jobKey = "ZONE:" .. tostring(zone.id) .. ":" .. tostring(getTimestampMs and getTimestampMs() or 0) .. ":" .. tostring(ZombRand(1000000))
    local job = {
        jobKey = jobKey,
        cycleId = cycle.cycleId,
        cycleRef = cycle,
        zoneId = zone.id,
        zoneName = zone.name,
        zoneRef = zone,
        rules = zone.rules.loot,
        containers = {}, containerSeen = {}, containerProgressKeys = {}, badContainers = {},
        refillIdx = 1,
        phase = "WAIT_CHUNKS",
        tickBudgetLeft = 60 * 60 * 3, -- matches ZoneLootRefill's runaway-job safety budget
        attempted = 0, refilled = 0, refillErrors = 0, itemsAdded = 0,
    }
    Jobs[jobKey] = job
    ZoneJob[zone.id] = jobKey
    initZoneScan(job, cycle)
    setZonePending(zone.id, nowHours)
    ZRZ.log("LOOT", "cycle " .. (resumed and "resumed" or "started") .. ": zone=" .. tostring(zone.name)
        .. " id=" .. tostring(zone.id) .. " chunksTotal=" .. tostring(job.chunksTotal) .. " chunksProcessed=" .. tostring(job.chunksProcessed))

    if job.chunksProcessed >= job.chunksTotal then
        H.completeLootCycle(job)
    else
        startNextLoadedChunk(job)
    end
    return true
end

local function processJobTick(job)
    if job.phase == "WAIT_CHUNKS" then
        local now = getTimestampMs and getTimestampMs() or 0
        if job.chunkWake or now >= (job.nextChunkProbeMs or 0) then
            job.chunkWake = false
            job.nextChunkProbeMs = now + 1000
            startNextLoadedChunk(job)
        end
        return
    end

    job.tickBudgetLeft = (job.tickBudgetLeft or 0) - 1
    if job.tickBudgetLeft <= 0 then
        ZRZ.log("ERROR", "loot job timeout: zone=" .. tostring(job.zoneId))
        Core.restoreActiveLootProfile()
        abandonCurrentChunk(job, "job_timeout")
        removeLootJob(job)
        return
    end

    local cfg = Core.settings()

    if job.phase == "SCAN_CHUNK" then
        doZoneScanTick(job, cfg.squaresPerTick)
        return
    end

    if job.phase == "REFILL_CHUNK" then
        local cell = getCell()
        local chunk = job.currentChunk
        if not cell or not chunk or not getLoadedWorldChunk(cell, chunk.chunkX, chunk.chunkY) then
            abandonCurrentChunk(job, "chunk_unloaded_during_refill")
            return
        end

        local processed = 0
        local batch = {}
        while processed < cfg.containersPerTick and job.refillIdx <= #(job.containers or {}) do
            local index = job.refillIdx
            local container = job.containers[index]
            local progressKey = job.containerProgressKeys and job.containerProgressKeys[index]
            job.refillIdx = job.refillIdx + 1
            if container then
                local okSource, source = pcall(function() return container:getSourceGrid() end)
                if okSource and source then
                    batch[#batch + 1] = { container = container, progressKey = progressKey }
                end
            end
            processed = processed + 1
        end

        if #batch > 0 then
            local refPlayer = getAnyOnlinePlayer()
            if not refPlayer then
                abandonCurrentChunk(job, "no_online_player_for_refill")
                return
            end
            local ok, err = Core.runWithLootProfile(job, function()
                for _, entry in ipairs(batch) do
                    local succeeded = Core.forceRefillContainer(entry.container, refPlayer, job)
                    if succeeded and entry.progressKey and job.completedContainers then
                        job.completedContainers[entry.progressKey] = true
                    end
                end
            end)
            if not ok then
                ZRZ.log("ERROR", "loot refill batch aborted: zone=" .. tostring(job.zoneId) .. " reason=" .. tostring(err))
                abandonCurrentChunk(job, "loot_profile_failure")
                removeLootJob(job)
                return
            end
        end

        if job.refillIdx > #(job.containers or {}) then
            finishCurrentChunk(job)
        end
    end
end
H.processJobTick = processJobTick

function H.processAllJobs()
    for jobKey, job in pairs(Jobs) do
        local ok, err = pcall(processJobTick, job)
        if not ok then
            ZRZ.log("ERROR", "unhandled loot job error: zone=" .. tostring(job.zoneId) .. " reason=" .. tostring(err))
            Core.restoreActiveLootProfile()
            if job.zoneId then setZonePending(job.zoneId, ZRZ.getWorldAgeHours()) end
            Jobs[jobKey] = nil
            if job.zoneId then ZoneJob[job.zoneId] = nil end
        end
    end
end

function H.hasActiveJob(zoneId)
    return ZoneJob[zoneId] ~= nil
end

function H.wakeJobIfWaiting(zoneId)
    local jobKey = ZoneJob[zoneId]
    local job = jobKey and Jobs[jobKey]
    if job and job.phase == "WAIT_CHUNKS" then job.chunkWake = true end
end

function H.runPass(players, nowHours)
    if not getAnyOnlinePlayer() then return end
    for _, zone in pairs(S.getZones() or {}) do
        if zone.enabled ~= false and Core.hasLootRules(zone) then
            if ZoneJob[zone.id] then
                H.wakeJobIfWaiting(zone.id)
            else
                local runtime = Core.zoneRuntime(zone)
                if runtime.activeCycle then
                    if zoneHasLoadedSquares(zone) then H.createJobForZone(zone) end
                elseif Core.isZoneDue(zone, runtime, nowHours) then
                    armCycleForZone(zone, nowHours)
                    if zoneHasLoadedSquares(zone) then H.createJobForZone(zone) end
                end
            end
        end
    end
    H.processAllJobs()
end
