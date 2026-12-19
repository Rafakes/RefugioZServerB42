-- Zones Refugio Z - server-authoritative container loot refill for Zones.
-- Reads the existing zone.rules.loot schema (already shipped in ZRZ_Shared.lua
-- and editable via ZRZ_RulesEditor.lua's "Respawn" tab) and executes it:
-- scans containers inside each zone's areas, applies the configured gates and
-- rarity overrides, and refills them via the vanilla ItemPicker. The chunked,
-- persisted, resumable scan/job state machine lives in
-- ZRZ_LootEngineHelpers.lua (ported/adapted from the ZoneLootRefill workshop
-- mod); this file owns policy (gates, fill, rarity overrides) and the tick
-- driver, and is the entry point required by ZRZ_Server.lua.
if isClient() and not isServer() then return end

require "ZRZ_LootEngineHelpers"
require "Items/ItemPicker"

local ZRZ = ZonesRefugioZ
if ZRZ._lootEngineLoaded then return end
ZRZ._lootEngineLoaded = true

local S = ZRZ.Server
local H = ZRZ.Loot
local Core = ZRZ.Loot.Core

local runtime = nil
local runtimeDirty = false
local nextRuntimePruneHour = 0
local RUNTIME_PRUNE_INTERVAL_HOURS = 24
local nextScanRunMs = 0
local activeProfileToken = nil
local activeProfileOwner = nil

-- ========================================================
-- Runtime persistence (per-zone seen/respawn hours + active scan cycle)
-- ========================================================

local function loadRuntime()
    if runtime then return runtime end
    runtime = ModData.getOrCreate(ZRZ.LOOT_RUNTIME_STATE_KEY)
    runtime.zones = type(runtime.zones) == "table" and runtime.zones or {}
    return runtime
end

local function zoneRuntime(zone)
    local store = loadRuntime()
    local value = store.zones[zone.id]
    if type(value) ~= "table" then
        value = { lastSeenHour = ZRZ.getWorldAgeHours(), lastRespawnHour = 0, activeCycle = nil }
        store.zones[zone.id] = value
        runtimeDirty = true
    end
    return value
end
Core.zoneRuntime = zoneRuntime

local function pruneOrphanedZoneRuntime()
    if not S.isReady() then return end
    local now = ZRZ.getWorldAgeHours()
    if now < nextRuntimePruneHour then return end
    nextRuntimePruneHour = now + RUNTIME_PRUNE_INTERVAL_HOURS
    local store = loadRuntime()
    local liveIds = {}
    for zoneId in pairs(S.getZones() or {}) do liveIds[tostring(zoneId)] = true end
    local removed = 0
    for zoneId in pairs(store.zones or {}) do
        if not liveIds[tostring(zoneId)] then
            store.zones[zoneId] = nil
            removed = removed + 1
        end
    end
    if removed > 0 then
        runtimeDirty = true
        ZRZ.log("LOOT", "Removed orphaned persisted loot runtime for " .. tostring(removed) .. " zone(s).")
    end
end

local function saveRuntime()
    runtimeDirty = false
end

function Core.markRuntimeDirty() runtimeDirty = true end

-- ========================================================
-- Settings
-- ========================================================

local function settings()
    local vars = SandboxVars and SandboxVars.ZonesRefugioZ or {}
    return {
        scanIntervalMs = math.floor(ZRZ.clamp(vars.LootScanIntervalSeconds, 1, 3600, 15)) * 1000,
        squaresPerTick = math.floor(ZRZ.clamp(vars.LootSquaresPerTick, 50, 20000, 1000)),
        containersPerTick = math.floor(ZRZ.clamp(vars.LootContainersPerTick, 1, 50, 3)),
        defaultMaxItemsPerContainer = math.floor(ZRZ.clamp(vars.LootDefaultMaxItemsPerContainer, 0, 200, 0)),
    }
end
Core.settings = settings

-- ========================================================
-- Zone due-ness / seen-time tracking (independent of ZRZ_ZombieEngine.lua)
-- ========================================================

local function playersTable()
    local out = {}
    local online = getOnlinePlayers and getOnlinePlayers()
    if not online then return out end
    for i = 0, online:size() - 1 do
        local p = online:get(i)
        if p then out[#out + 1] = p end
    end
    return out
end

local function hasLootRules(zone)
    local rules = zone and zone.rules and zone.rules.loot
    return rules ~= nil and rules.mode == "override" and rules.enabled == true
end
Core.hasLootRules = hasLootRules

local function isZoneDue(zone, zoneRuntimeRecord, nowHours)
    local rules = zone.rules.loot
    if (rules.respawnHours or 0) <= 0 then return false end
    if (rules.unseenHours or 0) > 0 then
        local lastSeen = zoneRuntimeRecord.lastSeenHour or 0
        if (nowHours - lastSeen) < rules.unseenHours then return false end
    end
    local lastRespawn = zoneRuntimeRecord.lastRespawnHour or 0
    return (nowHours - lastRespawn) >= rules.respawnHours
end
Core.isZoneDue = isZoneDue

local function updateZoneSeenTimes(players)
    if #players == 0 then return end
    local now = ZRZ.getWorldAgeHours()
    for _, zone in pairs(S.getZones() or {}) do
        if zone.enabled ~= false and hasLootRules(zone) then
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

-- ========================================================
-- Container / square gates
-- ========================================================

local function containerKey(container)
    if not container or not container.getSourceGrid then return nil end
    local ok, src = pcall(function() return container:getSourceGrid() end)
    if not ok or not src then return nil end
    local okX, x = pcall(function() return src:getX() end)
    local okY, y = pcall(function() return src:getY() end)
    local okZ, z = pcall(function() return src:getZ() end)
    if not (okX and okY and okZ) then return nil end
    local t = "nil"
    if container.getType then
        local okT, tt = pcall(function() return container:getType() end)
        if okT and tt ~= nil then t = tt end
    end
    local id = ""
    if container.getID then
        local okI, iid = pcall(function() return container:getID() end)
        if okI and iid ~= nil then id = iid end
    end
    return tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z) .. ":" .. tostring(t) .. ":" .. tostring(id)
end

local function getContainerLootState(container)
    if not container then return false, false, nil, false end
    local explored = false
    if container.isExplored then
        local ok, v = pcall(function() return container:isExplored() end)
        if ok and v == true then explored = true end
    end
    local hasLootedFlag, looted = false, false
    if container.isHasBeenLooted then
        local ok, v = pcall(function() return container:isHasBeenLooted() end)
        if ok then hasLootedFlag = true; looted = v == true end
    end
    local itemCount = nil
    if container.getItems then
        local okItems, items = pcall(function() return container:getItems() end)
        if okItems and items and items.size then
            local okSize, size = pcall(function() return items:size() end)
            if okSize then itemCount = size end
        end
    end
    return explored, looted, itemCount, hasLootedFlag
end

local function isProbablyPlayerBuiltSquare(square)
    if not square then return false end
    if square.getZone then
        local okZone, zone = pcall(function() return square:getZone() end)
        if okZone and zone then
            if zone.haveCons then
                local okCons, hasCons = pcall(function() return zone:haveCons() end)
                if okCons and hasCons == true then return true end
            end
            local okField, hasCons = pcall(function() return zone.haveConstruction end)
            if okField and hasCons == true then return true end
        end
    end
    if square.getModData then
        local ok, md = pcall(function() return square:getModData() end)
        if ok and md and (md.playerBuilt == true or md.PlayerBuilt == true) then return true end
    end
    return false
end

local function isSquareInSafehouse(square)
    if not square or not SafeHouse or not SafeHouse.getSafeHouse then return false end
    local ok, sh = pcall(function() return SafeHouse.getSafeHouse(square) end)
    return ok and sh ~= nil
end

local function containerIsAllowed(containerType, rules)
    local t = string.lower(tostring(containerType or ""))
    if type(rules.containerDeny) == "table" then
        for _, v in ipairs(rules.containerDeny) do
            if string.lower(tostring(v)) == t then return false end
        end
    end
    if type(rules.containerAllow) == "table" and #rules.containerAllow > 0 then
        for _, v in ipairs(rules.containerAllow) do
            if string.lower(tostring(v)) == t then return true end
        end
        return false
    end
    return true
end

local function shouldConsiderContainer(job, obj, container)
    if not obj or not container then return false end
    if instanceof and instanceof(obj, "IsoDeadBody") then return false end
    if instanceof and (instanceof(obj, "IsoThumpable") or instanceof(obj, "IsoCompost")) then return false end
    if not container.getSourceGrid then return false end
    local okSrc, src = pcall(function() return container:getSourceGrid() end)
    if not okSrc or not src then return false end

    local containerType = nil
    if container.getType then
        local okT, t = pcall(function() return container:getType() end)
        if okT then containerType = t end
    end
    local tt = tostring(containerType or "")
    if tt == "inventorymale" or tt == "inventoryfemale" then return false end
    if not containerIsAllowed(containerType, job.rules) then return false end
    return true
end

local function shouldRefillContainer(rules, container)
    if rules.onlyLooted then
        local explored, looted, itemCount, hasLootedFlag = getContainerLootState(container)
        if not explored then return false end
        -- An explored, currently-empty container whose looted flag never got
        -- set (e.g. initial loot was None) is still treated as eligible.
        if hasLootedFlag and not looted and itemCount ~= 0 then return false end
    end
    if (rules.refillThreshold or 0) > 0 then
        local okItems, items = pcall(function() return container:getItems() end)
        local size = okItems and items and items.size and items:size() or 0
        if size >= rules.refillThreshold then return false end
    end
    return true
end

-- ========================================================
-- Scanning
-- ========================================================

-- Cheap first pass: list the square's containers without any gate. Almost
-- every square has none, and the gates below (safehouse lookup, player-built
-- check, zone resolve) are the expensive part, so they only run for squares
-- that actually hold a container. Runs inside the caller's pcall.
local function collectSquareContainers(square)
    local objs = square:getObjects()
    if not objs then return nil end
    local n = objs:size()
    if n <= 0 then return nil end
    local found = nil
    for i = 0, n - 1 do
        local obj = objs:get(i)
        if obj then
            local added = false
            if obj.getContainerCount and obj.getContainerByIndex then
                local count = obj:getContainerCount()
                if count and count > 0 then
                    for ci = 0, count - 1 do
                        local c = obj:getContainerByIndex(ci)
                        if c then
                            found = found or {}
                            found[#found + 1] = { obj = obj, objIndex = i, container = c, index = ci }
                            added = true
                        end
                    end
                end
            end
            if not added and obj.getContainer then
                local c = obj:getContainer()
                if c then
                    found = found or {}
                    found[#found + 1] = { obj = obj, objIndex = i, container = c, index = 0 }
                end
            end
        end
    end
    return found
end

local function scanSquareForContainers(job, square)
    if not job or not square then return end
    local okCollect, found = pcall(collectSquareContainers, square)
    if not okCollect then
        ZRZ.log("ERROR", "scanSquareForContainers failed: " .. tostring(found))
        return
    end
    if not found then return end

    local rules = job.rules
    if rules.blockSafehouses and isSquareInSafehouse(square) then return end
    if rules.blockPlayerBuilt and isProbablyPlayerBuiltSquare(square) then return end

    local x, y, z = square:getX(), square:getY(), square:getZ()
    local effectiveZone = S.resolveGroup(x, y, z, "loot")
    if effectiveZone ~= job.zoneRef then return end

    local ok, err = pcall(function()
        for _, entry in ipairs(found) do
            local c = entry.container
            if shouldConsiderContainer(job, entry.obj, c) then
                local key = containerKey(c)
                local progressKey = tostring(x) .. ":" .. tostring(y) .. ":" .. tostring(z) .. ":" .. tostring(entry.objIndex) .. ":" .. tostring(entry.index)
                local completed = job.completedContainers and job.completedContainers[progressKey] == true
                if key and not completed and not job.containerSeen[key] then
                    job.containerSeen[key] = true
                    job.containers[#job.containers + 1] = c
                    job.containerProgressKeys[#job.containers] = progressKey
                end
            end
        end
    end)
    if not ok then ZRZ.log("ERROR", "scanSquareForContainers failed: " .. tostring(err)) end
end
Core.scanSquareForContainers = scanSquareForContainers

-- ========================================================
-- Rarity override (categoryMultipliers is a multiplier on the CURRENT
-- sandbox value, 0-5, unlike ZoneLootRefill's absolute 0-3 lootOverrides)
-- ========================================================

local function getItemPicker()
    if ItemPickerJava and ItemPickerJava.fillContainer then return ItemPickerJava end
    if ItemPicker and ItemPicker.fillContainer then return ItemPicker end
    return nil
end

local function restoreLootProfileToken(token)
    if not token then return true end
    local restoreOk, restoreErr = true, nil
    for i = #token.values, 1, -1 do
        local entry = token.values[i]
        local ok, failure = pcall(function() token.options:set(entry.key, entry.value) end)
        if not ok then restoreOk = false; restoreErr = restoreErr or failure end
    end
    local okInit, initErr = pcall(function() token.picker.InitSandboxLootSettings() end)
    if not okInit then restoreOk = false; restoreErr = restoreErr or initErr end
    if restoreOk then
        activeProfileToken = nil
        activeProfileOwner = nil
    end
    return restoreOk, restoreErr
end

function Core.restoreActiveLootProfile()
    if not activeProfileToken then return end
    local restored, err = restoreLootProfileToken(activeProfileToken)
    if not restored then ZRZ.log("ERROR", "loot profile recovery failed: " .. tostring(err)) end
end

local function computeCategoryOverrideValue(option, multiplier)
    local current = tonumber(option:getValue())
    if current == nil then return nil end
    local target = current * multiplier
    if target < 0 then target = 0 end
    if target > 3 then target = 3 end
    return target
end

local function buildLootOverrideList(rules, options)
    if not options then return nil end
    local list = {}
    if type(rules.categoryMultipliers) == "table" then
        for _, def in ipairs(ZRZ.LOOT_CATEGORY_DEFS) do
            local multiplier = tonumber(rules.categoryMultipliers[def.option])
            if multiplier ~= nil and multiplier ~= 1 then
                local option = options:getOptionByName(def.option)
                if option and option.getValue then
                    local current = tonumber(option:getValue())
                    local target = computeCategoryOverrideValue(option, multiplier)
                    if target ~= nil and current ~= nil and math.abs(target - current) > 0.0001 then
                        list[#list + 1] = { key = def.option, value = target }
                    end
                end
            end
        end
    end
    if rules.amountMultiplier ~= nil and rules.amountMultiplier ~= 1 then
        list[#list + 1] = { key = "RollsMultiplier", value = rules.amountMultiplier }
    end
    if #list == 0 then return nil end
    return list
end

local function runWithLootProfile(job, fn)
    if activeProfileToken then
        local recovered = restoreLootProfileToken(activeProfileToken)
        if not recovered then return false, "could_not_recover_previous_loot_profile" end
    end

    local options = getSandboxOptions and getSandboxOptions() or nil
    local list = buildLootOverrideList(job.rules, options)
    if not list then return pcall(fn) end

    local picker = getItemPicker()
    if not picker or not picker.InitSandboxLootSettings then return false, "ItemPicker.InitSandboxLootSettings_unavailable" end
    if not options or not options.getOptionByName or not options.set then return false, "SandboxOptions_API_unavailable" end
    if activeProfileOwner and activeProfileOwner ~= job.jobKey then
        return false, "loot_profile_owned_by_" .. tostring(activeProfileOwner)
    end

    local token = { options = options, picker = picker, values = {} }
    activeProfileOwner = job.jobKey
    activeProfileToken = token

    local applied, applyErr = pcall(function()
        for _, requested in ipairs(list) do
            local option = options:getOptionByName(requested.key)
            if not option or not option.getValue then error("missing_sandbox_loot_option_" .. tostring(requested.key)) end
            token.values[#token.values + 1] = { key = requested.key, value = option:getValue() }
            options:set(requested.key, requested.value)
        end
        picker.InitSandboxLootSettings()
    end)

    if not applied then
        local restored, restoreErr = restoreLootProfileToken(token)
        if not restored then return false, tostring(applyErr) .. "; restore_also_failed: " .. tostring(restoreErr) end
        return false, applyErr
    end

    local ran, runResult = pcall(fn)
    local restored, restoreErr = restoreLootProfileToken(token)
    if not restored then return false, "loot_profile_restore_failed: " .. tostring(restoreErr) end
    if not ran then return false, runResult end
    return true, runResult
end
Core.runWithLootProfile = runWithLootProfile

-- ========================================================
-- Fill
-- ========================================================

-- Trims only items just added by this fill, never pre-existing ones, down to
-- the effective cap (maxItemsPerContainer, falling back to the sandbox global
-- default when 0; then hardItemCap as an unconditional final ceiling).
local function applyContainerCaps(container, newItems, rules, cfg)
    local cap = (rules.maxItemsPerContainer or 0) > 0 and rules.maxItemsPerContainer or cfg.defaultMaxItemsPerContainer
    if (rules.hardItemCap or 0) > 0 then
        cap = cap > 0 and math.min(cap, rules.hardItemCap) or rules.hardItemCap
    end
    if cap <= 0 then return end
    local okItems, items = pcall(function() return container:getItems() end)
    if not okItems or not items or not items.size then return end
    local overflow = items:size() - cap
    if overflow <= 0 then return end
    local toRemove = math.min(overflow, #newItems)
    for _ = 1, toRemove do
        local item = table.remove(newItems)
        if item then
            pcall(function() container:Remove(item) end)
            if type(sendRemoveItemFromContainer) == "function" then
                pcall(function() sendRemoveItemFromContainer(container, item) end)
            end
        end
    end
end

local function forceRefillContainer(container, player, job)
    local key = containerKey(container)
    if key and job.badContainers[key] then return false end

    local okSource, source = pcall(function() return container:getSourceGrid() end)
    if not okSource or not source then return false end

    local rules = job.rules
    if rules.blockSafehouses and isSquareInSafehouse(source) then return false end
    if rules.blockPlayerBuilt and isProbablyPlayerBuiltSquare(source) then return false end
    if not shouldRefillContainer(rules, container) then return false end

    local picker = getItemPicker()
    if not picker then
        job.refillErrors = (job.refillErrors or 0) + 1
        if key then job.badContainers[key] = true end
        ZRZ.log("ERROR", "loot refill failed: zone=" .. tostring(job.zoneId) .. " reason=ItemPicker_unavailable")
        return false
    end

    job.attempted = (job.attempted or 0) + 1
    local ok, result = pcall(function()
        local items = container:getItems()
        local oldItems = {}
        for i = 0, items:size() - 1 do oldItems[items:get(i)] = true end

        if not rules.preserveExisting and items:size() > 0 then
            for i = items:size() - 1, 0, -1 do
                local item = items:get(i)
                pcall(function() container:Remove(item) end)
                if type(sendRemoveItemFromContainer) == "function" then
                    pcall(function() sendRemoveItemFromContainer(container, item) end)
                end
            end
            oldItems = {}
        end

        picker.fillContainer(container, player)
        if container.setExplored then container:setExplored(true) end
        if container.setHasBeenLooted then container:setHasBeenLooted(false) end

        local newItems = {}
        items = container:getItems()
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            if not oldItems[item] then newItems[#newItems + 1] = item end
        end

        applyContainerCaps(container, newItems, rules, Core.settings())

        for _, item in ipairs(newItems) do
            if type(sendAddItemToContainer) == "function" then
                pcall(function() sendAddItemToContainer(container, item) end)
            end
        end

        return #newItems
    end)

    if not ok then
        job.refillErrors = (job.refillErrors or 0) + 1
        if key then job.badContainers[key] = true end
        ZRZ.log("ERROR", "loot refill failed: zone=" .. tostring(job.zoneId) .. " container=" .. tostring(key) .. " reason=" .. tostring(result))
        return false
    end

    job.refilled = (job.refilled or 0) + 1
    job.itemsAdded = (job.itemsAdded or 0) + (tonumber(result) or 0)
    return true
end
Core.forceRefillContainer = forceRefillContainer

-- ========================================================
-- Tick driver
-- ========================================================

Events.OnTick.Add(function()
    if not S.isReady() then return end
    pruneOrphanedZoneRuntime()
    if not ZRZ.sandboxEnabled() then return end
    local players = playersTable()
    if #players == 0 then return end

    local cfg = settings()
    local now = getTimestampMs and getTimestampMs() or 0
    if now >= nextScanRunMs then
        nextScanRunMs = now + cfg.scanIntervalMs
        updateZoneSeenTimes(players)
        local ok, err = pcall(H.runPass, players, ZRZ.getWorldAgeHours())
        if not ok then ZRZ.log("ERROR", "Loot scan engine: " .. tostring(err)) end
    else
        H.processAllJobs()
    end
end)

Events.OnInitGlobalModData.Add(loadRuntime)
Events.OnSave.Add(saveRuntime)
