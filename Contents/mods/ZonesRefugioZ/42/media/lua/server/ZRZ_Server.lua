-- Zones Refugio Z - authoritative world store, CRUD and player tracking.

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._serverLoaded then return end
ZRZ._serverLoaded = true
local MODULE = ZRZ.MODULE
local singlePlayer = isClient() and isServer()

local state = nil
local ready = false
local playerPresentation = {}
local tickCounter = 0
local lastEnabled = nil
local spatial = { buckets = {}, global = {}, zoneBuckets = {}, sortedCache = {}, cacheCount = 0 }
local BUCKET_SIZE = 300
local MAX_BUCKETS_PER_ZONE = 1024
local MAX_SORTED_CACHE_KEYS = 2048
local EMPTY_CANDIDATES = {}

local function normalizeTemplatePayload(payload)
    local source = type(payload) == "table" and payload or {}
    local rawRules = source.rules
    if type(rawRules) ~= "table" then rawRules = source end
    local preset = ZRZ.arrayContains(ZRZ.PRESETS, source.preset) and source.preset or "neutral"
    return {
        enabled = source.enabled ~= false,
        preset = preset,
        priority = math.floor(ZRZ.clamp(source.priority, -1000000, 1000000, 0)),
        rules = ZRZ.normalizeRules(ZRZ.deepCopy(rawRules), preset),
    }
end

local function applyTemplateToZone(zone, template)
    local normalized = normalizeTemplatePayload(template)
    zone.enabled = normalized.enabled
    zone.preset = normalized.preset
    zone.priority = normalized.priority
    zone.rules = ZRZ.normalizeRules(ZRZ.deepCopy(normalized.rules), zone.preset)
end

local function tableHasEntries(value)
    for _ in pairs(value or {}) do return true end
    return false
end

local function sendOne(player, command, args)
    if singlePlayer then
        triggerEvent("OnServerCommand", MODULE, command, args or {})
    elseif player then
        sendServerCommand(player, MODULE, command, args or {})
    end
end

local function sendAll(command, args)
    if singlePlayer then
        triggerEvent("OnServerCommand", MODULE, command, args or {})
    else
        sendServerCommand(MODULE, command, args or {})
    end
end

local function isStaff(player)
    if singlePlayer then return true end
    if not player then return false end
    local ok, result = pcall(function()
        return player:isAccessLevel("admin") or player:isAccessLevel("gm")
    end)
    if ok and result then return true end
    local okLevel, level = pcall(function() return string.lower(tostring(player:getAccessLevel() or "")) end)
    return okLevel and (level == "admin" or level == "gm")
end

local function usernameOf(player)
    if not player then return "unknown" end
    local ok, value = pcall(function() return player:getUsername() end)
    if ok and value then return ZRZ.trim(value, 64) end
    return "unknown"
end

local function rootDefaults()
    return {
        schemaVersion = ZRZ.SCHEMA_VERSION,
        stateRevision = 0,
        zones = {},
        templates = {},
        lootPresets = ZRZ.defaultLootPresets(),
        audit = {},
    }
end

local function bucketKey(bx, by)
    return tostring(bx) .. ":" .. tostring(by)
end

local function invalidateSortedCache(keys)
    if not keys then
        spatial.sortedCache = {}
        spatial.cacheCount = 0
        return
    end
    for key in pairs(keys) do
        if spatial.sortedCache[key] ~= nil then
            spatial.sortedCache[key] = nil
            spatial.cacheCount = math.max(0, (spatial.cacheCount or 0) - 1)
        end
    end
end

local function removeZoneFromSpatial(id)
    local entry = spatial.zoneBuckets[id]
    if not entry then return end
    if entry.global then
        spatial.global[id] = nil
        invalidateSortedCache()
    else
        for key in pairs(entry.keys or {}) do
            local bucket = spatial.buckets[key]
            if bucket then
                bucket[id] = nil
                if not tableHasEntries(bucket) then spatial.buckets[key] = nil end
            end
        end
        invalidateSortedCache(entry.keys)
    end
    spatial.zoneBuckets[id] = nil
end

local function addZoneToSpatial(zone)
    local id = zone and zone.id
    if not id then return end
    local touched = {}
    local count = 0
    for _, area in ipairs(zone.areas or {}) do
        local bx1 = math.floor(area.x1 / BUCKET_SIZE)
        local by1 = math.floor(area.y1 / BUCKET_SIZE)
        local bx2 = math.floor(area.x2 / BUCKET_SIZE)
        local by2 = math.floor(area.y2 / BUCKET_SIZE)
        count = count + (bx2 - bx1 + 1) * (by2 - by1 + 1)
        if count > MAX_BUCKETS_PER_ZONE then break end
        for bx = bx1, bx2 do
            for by = by1, by2 do touched[bucketKey(bx, by)] = true end
        end
    end
    if count > MAX_BUCKETS_PER_ZONE then
        spatial.global[id] = zone
        spatial.zoneBuckets[id] = { global = true }
        invalidateSortedCache()
    else
        for key in pairs(touched) do
            spatial.buckets[key] = spatial.buckets[key] or {}
            spatial.buckets[key][id] = zone
        end
        spatial.zoneBuckets[id] = { global = false, keys = touched }
        invalidateSortedCache(touched)
    end
end

local function updateZoneInSpatial(zone)
    if not zone or not zone.id then return end
    removeZoneFromSpatial(zone.id)
    addZoneToSpatial(zone)
end

local function rebuildSpatialIndex()
    spatial = { buckets = {}, global = {}, zoneBuckets = {}, sortedCache = {}, cacheCount = 0 }
    for _, zone in pairs(state and state.zones or {}) do addZoneToSpatial(zone) end
end

local function candidatesAtMap(x, y)
    local out = {}
    for id, zone in pairs(spatial.global) do out[id] = zone end
    local key = bucketKey(math.floor(x / BUCKET_SIZE), math.floor(y / BUCKET_SIZE))
    for id, zone in pairs(spatial.buckets[key] or {}) do out[id] = zone end
    return out
end

local function candidatesAtSorted(x, y)
    local key = bucketKey(math.floor(x / BUCKET_SIZE), math.floor(y / BUCKET_SIZE))
    local cached = spatial.sortedCache[key]
    if cached then return cached end
    local bucket = spatial.buckets[key]
    if not bucket and not tableHasEntries(spatial.global) then return EMPTY_CANDIDATES end
    local out = {}
    for _, zone in pairs(spatial.global) do out[#out + 1] = zone end
    for _, zone in pairs(bucket or {}) do out[#out + 1] = zone end
    table.sort(out, ZRZ.compareZones)
    if (spatial.cacheCount or 0) >= MAX_SORTED_CACHE_KEYS then invalidateSortedCache() end
    spatial.sortedCache[key] = out
    spatial.cacheCount = (spatial.cacheCount or 0) + 1
    return out
end

local function getZonesAtSorted(candidates, x, y, z)
    local result = {}
    for _, zone in ipairs(candidates or {}) do
        if ZRZ.zoneContains(zone, x, y, z) then result[#result + 1] = zone end
    end
    return result
end

local function resolveGroupSorted(candidates, x, y, z, group)
    for _, zone in ipairs(candidates or {}) do
        if ZRZ.zoneContains(zone, x, y, z) and ZRZ.groupApplies(zone, group) then
            return zone, zone.rules[group]
        end
    end
    return nil, nil
end

local function appendAudit(action, player, zoneId, detail)
    state.audit = state.audit or {}
    state.audit[#state.audit + 1] = {
        at = getTimestampMs and getTimestampMs() or 0,
        action = ZRZ.trim(action, 40),
        actor = usernameOf(player),
        zoneId = zoneId,
        detail = ZRZ.trim(detail, 160),
    }
    while #state.audit > 100 do table.remove(state.audit, 1) end
end

local function persist()
    if not ready or not state then return end
    local store = ModData.getOrCreate(ZRZ.STORE_KEY)
    store.schemaVersion = state.schemaVersion
    store.stateRevision = state.stateRevision
    store.audit = ZRZ.deepCopy(state.audit)
    store.templates = ZRZ.deepCopy(state.templates)
    store.lootPresets = ZRZ.deepCopy(state.lootPresets)
    store.zones = ZRZ.deepCopy(state.zones)
end

local function persistMeta(store)
    if not store or not state then return end
    store.schemaVersion = state.schemaVersion
    store.stateRevision = state.stateRevision
    store.audit = ZRZ.deepCopy(state.audit)
end

local function persistZone(zone)
    if not ready or not state or not zone or not zone.id then return end
    local store = ModData.getOrCreate(ZRZ.STORE_KEY)
    persistMeta(store)
    store.zones = store.zones or {}
    store.zones[zone.id] = ZRZ.deepCopy(zone)
    if ZRZ.SaveEditableZones then ZRZ.SaveEditableZones(state) end
end

local function persistZoneDelete(zoneId)
    if not ready or not state or not zoneId then return end
    local store = ModData.getOrCreate(ZRZ.STORE_KEY)
    persistMeta(store)
    store.zones = store.zones or {}
    store.zones[zoneId] = nil
    if ZRZ.SaveEditableZones then ZRZ.SaveEditableZones(state) end
end

local function persistMetadata(kind)
    if not ready or not state then return end
    local store = ModData.getOrCreate(ZRZ.STORE_KEY)
    persistMeta(store)
    if kind == "templates" then
        store.templates = ZRZ.deepCopy(state.templates)
    elseif kind == "lootPresets" then
        store.lootPresets = ZRZ.deepCopy(state.lootPresets)
    end
end

local function loadState()
    local stored = ModData.getOrCreate(ZRZ.STORE_KEY)
    local loaded = rootDefaults()
    loaded.stateRevision = math.floor(ZRZ.clamp(stored.stateRevision, 0, 2147483647, 0))
    if type(stored.zones) == "table" then
        for id, raw in pairs(stored.zones) do
            local zone, err = ZRZ.normalizeZone(raw, tostring(id))
            if zone then
                zone.revision = math.floor(ZRZ.clamp(raw.revision, 0, 2147483647, 0))
                loaded.zones[zone.id] = zone
            else
                ZRZ.log("WARN", "Ignored invalid saved zone " .. tostring(id) .. ": " .. tostring(err))
            end
        end
    end
    if type(stored.templates) == "table" then loaded.templates = ZRZ.deepCopy(stored.templates) end
    if type(stored.lootPresets) == "table" then loaded.lootPresets = ZRZ.deepCopy(stored.lootPresets) end
    -- ModData is the authoritative store. Editable files are import sources
    -- only: re-merging one on every restart can resurrect a zone that was
    -- deleted in-game when its previous file write failed.
    local hasPersistedState = type(stored.zones) == "table"
        or type(stored.templates) == "table"
        or type(stored.lootPresets) == "table"
    if not hasPersistedState and ZRZ.LoadEditableData then
        ZRZ.LoadEditableData(loaded, false, true)
    end
    if type(stored.audit) == "table" then loaded.audit = ZRZ.deepCopy(stored.audit) end
    state = loaded
    ready = true
    rebuildSpatialIndex()
    persist()
    -- Force the editable file back in sync with the authoritative ModData
    -- state on every boot. This heals any drift left over from before zone
    -- writes/deletes started persisting to the file directly (or from a
    -- manual edit of ModData), so a later "reloadEditableData" click can
    -- never resurrect a zone that no longer exists in ModData.
    if hasPersistedState and ZRZ.SaveEditableZones then
        ZRZ.SaveEditableZones(state)
    end
    local count = 0
    for _ in pairs(state.zones) do count = count + 1 end
    ZRZ.log("INFO", "Loaded " .. tostring(count) .. " zones at revision " .. tostring(state.stateRevision))
end

local function publicSnapshot(includeAdminData)
    local payload = {
        schemaVersion = state.schemaVersion,
        stateRevision = state.stateRevision,
        enabled = ZRZ.sandboxEnabled(),
        zones = ZRZ.deepCopy(state.zones),
    }
    if includeAdminData == true then
        payload.templates = ZRZ.deepCopy(state.templates)
        payload.lootPresets = ZRZ.deepCopy(state.lootPresets)
    end
    return payload
end

local function publicZoneSnapshot(zone)
    return {
        stateRevision = state.stateRevision,
        enabled = ZRZ.sandboxEnabled(),
        zone = ZRZ.deepCopy(zone),
    }
end

local function sendSnapshot(player)
    if not ready then
        sendOne(player, "notReady", { reason = "state_not_ready" })
        return
    end
    sendOne(player, "snapshot", publicSnapshot(singlePlayer or isStaff(player)))
end

local function broadcastSnapshot()
    if not ready then return end
    if singlePlayer then
        sendAll("snapshot", publicSnapshot(true))
        return
    end
    local players = getOnlinePlayers()
    if players then
        local publicPayload = publicSnapshot(false)
        local adminPayload = nil
        for i = 0, players:size() - 1 do
            local onlinePlayer = players:get(i)
            if isStaff(onlinePlayer) then
                adminPayload = adminPayload or publicSnapshot(true)
                sendOne(onlinePlayer, "snapshot", adminPayload)
            else
                sendOne(onlinePlayer, "snapshot", publicPayload)
            end
        end
    end
end

local function broadcastMetadata()
    local revisionPayload = {
        stateRevision = state.stateRevision,
        enabled = ZRZ.sandboxEnabled(),
    }
    sendAll("metadataRevision", revisionPayload)
    if singlePlayer then
        sendAll("adminMetadata", {
            stateRevision = state.stateRevision,
            enabled = ZRZ.sandboxEnabled(),
            templates = ZRZ.deepCopy(state.templates),
            lootPresets = ZRZ.deepCopy(state.lootPresets),
        })
        return
    end
    local players = getOnlinePlayers()
    if players then
        local adminPayload = nil
        for i = 0, players:size() - 1 do
            local onlinePlayer = players:get(i)
            if isStaff(onlinePlayer) then
                adminPayload = adminPayload or {
                    stateRevision = state.stateRevision,
                    enabled = ZRZ.sandboxEnabled(),
                    templates = ZRZ.deepCopy(state.templates),
                    lootPresets = ZRZ.deepCopy(state.lootPresets),
                }
                sendOne(onlinePlayer, "adminMetadata", adminPayload)
            end
        end
    end
end

local function broadcastZoneUpsert(zone)
    if ready and zone then sendAll("zoneUpsert", publicZoneSnapshot(zone)) end
end

local function broadcastZoneDelete(zoneId)
    if ready and zoneId then
        sendAll("zoneDelete", {
            stateRevision = state.stateRevision,
            enabled = ZRZ.sandboxEnabled(),
            zoneId = zoneId,
        })
    end
end

local function reject(player, code, message)
    ZRZ.log("WARN", "Rejected " .. tostring(code) .. " from " .. usernameOf(player))
    sendOne(player, "rejected", { code = code, message = message or code, stateRevision = state and state.stateRevision or 0 })
end

local function commit(action, player, zoneId, detail)
    state.stateRevision = state.stateRevision + 1
    appendAudit(action, player, zoneId, detail)
    rebuildSpatialIndex()
    persist()
    if ZRZ.MarkPvPDirty then ZRZ.MarkPvPDirty() end
    broadcastSnapshot()
end

local function commitMetadata(action, player, detail, kind)
    state.stateRevision = state.stateRevision + 1
    appendAudit(action, player, nil, detail)
    persistMetadata(kind)
    broadcastMetadata()
end

local function commitZoneUpsert(action, player, zone)
    state.stateRevision = state.stateRevision + 1
    appendAudit(action, player, zone and zone.id or nil, zone and zone.name or "")
    updateZoneInSpatial(zone)
    persistZone(zone)
    if ZRZ.MarkPvPDirty then ZRZ.MarkPvPDirty() end
    broadcastZoneUpsert(zone)
    if ZRZ.Server and ZRZ.Server.refreshZombieProfiles then
        pcall(ZRZ.Server.refreshZombieProfiles, zone and zone.id or nil)
    end
end

local function applyTemplateToDanger(player, args)
    local name = ZRZ.trim(args.name, 64)
    local danger = ZRZ.trim(args.danger, 32)
    local template = state.templates[name]
    if not template then reject(player, "template_not_found"); return end
    if not ZRZ.DANGER[danger] then reject(player, "invalid_danger"); return end

    local applied = 0
    for _, zone in pairs(state.zones or {}) do
        local presentation = zone and zone.rules and zone.rules.presentation or {}
        if presentation.danger == danger then
            applyTemplateToZone(zone, template)
            zone.revision = (tonumber(zone.revision) or 0) + 1
            applied = applied + 1
        end
    end

    if applied <= 0 then
        sendOne(player, "info", { message = "Nenhuma zona encontrada para este perigo." })
        return
    end

    commit("template_apply_danger", player, nil, name .. ":" .. danger .. ":" .. tostring(applied))
    if ZRZ.Server and ZRZ.Server.refreshZombieProfiles then
        pcall(ZRZ.Server.refreshZombieProfiles, nil)
    end
    sendOne(player, "info", { message = "Template aplicado em " .. tostring(applied) .. " zona(s)." })
end

local function commitZoneDelete(action, player, zoneId, detail)
    state.stateRevision = state.stateRevision + 1
    appendAudit(action, player, zoneId, detail)
    removeZoneFromSpatial(zoneId)
    persistZoneDelete(zoneId)
    if ZRZ.MarkPvPDirty then ZRZ.MarkPvPDirty() end
    broadcastZoneDelete(zoneId)
end

local function revisionMatches(args, player)
    local expected = tonumber(args and args.expectedStateRevision)
    if expected == nil or expected ~= state.stateRevision then
        reject(player, "stale_revision", "State changed; refresh and try again")
        sendSnapshot(player)
        return false
    end
    return true
end

local function createZone(player, args)
    if not revisionMatches(args, player) then return end
    local raw = ZRZ.deepCopy(args.zone)
    if type(raw) ~= "table" then reject(player, "invalid_zone"); return end
    raw.id = nil
    raw.revision = 0
    raw.ownership = { source = "admin", createdBy = usernameOf(player) }
    local zone, err = ZRZ.normalizeZone(raw)
    if not zone then reject(player, err); return end
    zone.revision = 1
    state.zones[zone.id] = zone
    commitZoneUpsert("create", player, zone)
end

local function updateZone(player, args)
    if not revisionMatches(args, player) then return end
    local id = ZRZ.trim(args.zoneId, 96)
    local existing = state.zones[id]
    if not existing then reject(player, "zone_not_found"); return end
    local expectedZone = tonumber(args.expectedZoneRevision)
    if expectedZone == nil or expectedZone ~= existing.revision then
        reject(player, "stale_zone_revision"); sendSnapshot(player); return
    end
    local raw = ZRZ.deepCopy(args.zone)
    if type(raw) ~= "table" then reject(player, "invalid_zone"); return end
    raw.ownership = ZRZ.deepCopy(existing.ownership)
    raw.lifecycle = ZRZ.deepCopy(existing.lifecycle)
    local zone, err = ZRZ.normalizeZone(raw, id)
    if not zone then reject(player, err); return end
    zone.revision = existing.revision + 1
    state.zones[id] = zone
    commitZoneUpsert("update", player, zone)
end

local function deleteZone(player, args)
    if not revisionMatches(args, player) then return end
    local id = ZRZ.trim(args.zoneId, 96)
    local existing = state.zones[id]
    if not existing then reject(player, "zone_not_found"); return end
    local expectedZone = tonumber(args.expectedZoneRevision)
    if expectedZone == nil or expectedZone ~= existing.revision then
        reject(player, "stale_zone_revision"); sendSnapshot(player); return
    end
    state.zones[id] = nil
    commitZoneDelete("delete", player, id, existing.name)
end

local function setZoneEnabled(player, args)
    if not revisionMatches(args, player) then return end
    local id = ZRZ.trim(args.zoneId, 96)
    local existing = state.zones[id]
    if not existing then reject(player, "zone_not_found"); return end
    local expectedZone = tonumber(args.expectedZoneRevision)
    if expectedZone == nil or expectedZone ~= existing.revision then
        reject(player, "stale_zone_revision"); sendSnapshot(player); return
    end
    existing.enabled = args.enabled == true
    existing.revision = existing.revision + 1
    commitZoneUpsert(existing.enabled and "enable" or "disable", player, existing)
end

local function expireZones()
    local now = getTimestampMs and getTimestampMs() or 0
    local expired = {}
    for id, zone in pairs(state.zones) do
        local life = zone.lifecycle
        if life and life.persistent == false and life.expiresAt and now >= life.expiresAt then
            expired[#expired + 1] = id
        end
    end
    if #expired == 0 then return end
    state.stateRevision = state.stateRevision + 1
    for _, id in ipairs(expired) do
        local zone = state.zones[id]
        state.zones[id] = nil
        appendAudit("expire", nil, id, zone and zone.name or "")
        removeZoneFromSpatial(id)
        persistZoneDelete(id)
    end
    broadcastSnapshot()
end

local function enterPayload(zone, pvpZone, pvpRules)
    local p = zone and zone.rules and zone.rules.presentation or {}
    return {
        id = zone.id,
        name = zone.name,
        revision = zone.revision,
        title = p.title,
        subtitle = p.subtitle,
        danger = p.danger,
        color = ZRZ.presentationColor(zone),
        showBanner = p.showBanner ~= false,
        showExit = p.showExit == true,
        pvp = pvpRules and pvpRules.mode == "override" and pvpRules.allowed == true or false,
        pvpState = pvpRules and pvpRules.state or "disabled",
        pvpZoneId = pvpZone and pvpZone.id or nil,
    }
end

local function trackPlayer(player)
    if not player then return end
    local user = usernameOf(player)
    local x = math.floor(player:getX())
    local y = math.floor(player:getY())
    local z = math.floor(player:getZ())
    local nearby = nil
    local zone, pvpZone, pvpRules = nil, nil, nil
    if ZRZ.sandboxEnabled() then
        nearby = candidatesAtSorted(x, y)
        zone = resolveGroupSorted(nearby, x, y, z, "presentation")
        pvpZone, pvpRules = resolveGroupSorted(nearby, x, y, z, "pvp")
        if not zone then zone = pvpZone end
    end
    local id = zone and zone.id or nil
    local revision = zone and table.concat({
        tostring(zone.revision),
        tostring(pvpZone and pvpZone.id or ""),
        tostring(pvpZone and pvpZone.revision or 0),
        tostring(pvpRules and pvpRules.state or "disabled"),
    }, ":") or nil
    local old = playerPresentation[user]
    if old and old.id == id and old.revision == revision then return end
    playerPresentation[user] = id and { id = id, revision = revision } or nil
    if old then sendOne(player, "leftZone", { id = old.id }) end
    if zone then sendOne(player, "enteredZone", enterPayload(zone,pvpZone,pvpRules)) end
end

local function clearTrackedPlayers()
    local players = getOnlinePlayers()
    if players then
        for i = 0, players:size() - 1 do
            local player = players:get(i)
            local user = usernameOf(player)
            if playerPresentation[user] then sendOne(player, "leftZone", { id = playerPresentation[user].id }) end
        end
    end
    playerPresentation = {}
end

local function onClientCommand(module, command, player, args)
    if module ~= MODULE then return end
    args = args or {}
    if command == "requestSnapshot" then sendSnapshot(player); return end
    if not ready then reject(player, "state_not_ready"); return end
    if not ZRZ.sandboxEnabled() then reject(player, "system_disabled"); return end
    if not isStaff(player) then reject(player, "admin_required"); return end
    if command == "createZone" then
        createZone(player, args)
    elseif command == "updateZone" then
        updateZone(player, args)
    elseif command == "deleteZone" then
        deleteZone(player, args)
    elseif command == "setZoneEnabled" then
        setZoneEnabled(player, args)
    elseif command == "saveTemplate" then
        if not revisionMatches(args,player) then return end
        local name=ZRZ.trim(args.name,64); if name=="" then reject(player,"template_name_required"); return end
        state.templates[name]=normalizeTemplatePayload(args.template or args.rules)
        commitMetadata("template_save", player, name, "templates")
    elseif command == "deleteTemplate" then
        if not revisionMatches(args,player) then return end
        local name=ZRZ.trim(args.name,64); if not state.templates[name] then reject(player,"template_not_found"); return end
        state.templates[name]=nil; commitMetadata("template_delete", player, name, "templates")
    elseif command == "saveLootPreset" then
        if not revisionMatches(args,player) then return end
        local name = ZRZ.trim(args.name, 64); if name == "" then reject(player, "preset_name_required"); return end
        state.lootPresets[name] = ZRZ.normalizeRules({ loot = ZRZ.deepCopy(args.loot or {}) }, "neutral").loot
        commitMetadata("loot_preset_save", player, name, "lootPresets")
    elseif command == "deleteLootPreset" then
        if not revisionMatches(args,player) then return end
        local name = ZRZ.trim(args.name, 64); if not state.lootPresets[name] then reject(player, "preset_not_found"); return end
        state.lootPresets[name] = nil; commitMetadata("loot_preset_delete", player, name, "lootPresets")
    elseif command == "applyLootPreset" then
        if not revisionMatches(args,player) then return end
        local zone=state.zones[ZRZ.trim(args.zoneId,96)]; local preset=state.lootPresets[ZRZ.trim(args.name,64)]
        if not zone then reject(player,"zone_not_found"); return end
        if not preset then reject(player,"preset_not_found"); return end
        zone.rules.loot = ZRZ.deepCopy(preset)
        zone.rules = ZRZ.normalizeRules(zone.rules, zone.preset)
        zone.revision = zone.revision + 1
        commitZoneUpsert("loot_preset_apply", player, zone)
    elseif command == "reloadEditableData" then
        if ZRZ.ReloadEditableData then
            local callOk, reloadOk, result = pcall(ZRZ.ReloadEditableData, state)
            if not callOk then
                result = "runtime_error: " .. tostring(reloadOk)
                reloadOk = false
            end
            if not reloadOk then
                local message = tostring(result or "reload_failed")
                ZRZ.log("WARN", "Editable data reload rejected for " .. usernameOf(player) .. ": " .. message)
                sendOne(player, "editableDataReloadResult", {
                    ok = false,
                    message = message,
                    stateRevision = state.stateRevision,
                })
                return
            end
            commit("reload_data", player, nil, "editable_files")
            sendOne(player, "editableDataReloadResult", {
                ok = true,
                zones = result.zones or 0,
                presets = result.presets or 0,
                templates = result.templates or 0,
                stateRevision = state.stateRevision,
            })
            ZRZ.log(
                "INFO",
                "Editable data reloaded by " .. usernameOf(player)
                    .. ": zones=" .. tostring(result.zones or 0)
                    .. " templates=" .. tostring(result.templates or 0)
                    .. " presets=" .. tostring(result.presets or 0)
            )
        else
            reject(player, "editable_loader_missing")
        end
    elseif command == "applyTemplate" then
        if not revisionMatches(args,player) then return end
        local zone=state.zones[ZRZ.trim(args.zoneId,96)]; local template=state.templates[ZRZ.trim(args.name,64)]
        if not zone then reject(player,"zone_not_found"); return end
        if not template then reject(player,"template_not_found"); return end
        applyTemplateToZone(zone, template); zone.revision=zone.revision+1
        commitZoneUpsert("template_apply",player,zone)
    elseif command == "applyTemplateToDanger" then
        if not revisionMatches(args,player) then return end
        applyTemplateToDanger(player, args)
    elseif command == "exportConfig" then
        local ok,info=ZRZ.ExportConfig(); sendOne(player,ok and "info" or "rejected",{message=tostring(info)})
    elseif command == "importConfig" then
        if not revisionMatches(args,player) then return end
        local ok,info=ZRZ.ImportConfig(args.replace==true); if not ok then reject(player,"import_failed",info) end
    elseif command == "requestDiagnostics" then
        local x = math.floor(ZRZ.clamp(args.x, -10000000, 10000000, 0))
        local y = math.floor(ZRZ.clamp(args.y, -10000000, 10000000, 0))
        local z = math.floor(ZRZ.clamp(args.z, -32, 32, 0))
        local zones = getZonesAtSorted(candidatesAtSorted(x, y), x, y, z)
        local rows = {}
        for _, zone in ipairs(zones) do
            rows[#rows + 1] = { id = zone.id, name = zone.name, priority = zone.priority, revision = zone.revision }
        end
        sendOne(player, "diagnostics", { x = x, y = y, z = z, zones = rows, stateRevision = state.stateRevision })
    else
        reject(player, "unknown_command")
    end
end

local function onInitGlobalModData()
    loadState()
    lastEnabled = ZRZ.sandboxEnabled()
end

local function onTick()
    if not ready then return end
    local enabled = ZRZ.sandboxEnabled()
    if enabled ~= lastEnabled then
        lastEnabled = enabled
        if not enabled then clearTrackedPlayers() end
        sendAll("systemState", { enabled = enabled, stateRevision = state.stateRevision })
        if enabled then broadcastSnapshot() end
    end
    if not enabled then return end
    tickCounter = tickCounter + 1
    local vars = SandboxVars and SandboxVars.ZonesRefugioZ
    local interval = math.floor(ZRZ.clamp(vars and vars.TrackingIntervalTicks, 5, 300, 30))
    if tickCounter < interval then return end
    tickCounter = 0
    expireZones()
    local players = getOnlinePlayers()
    if players then
        for i = 0, players:size() - 1 do trackPlayer(players:get(i)) end
    end
end

local function onDisconnect(player)
    if player then playerPresentation[usernameOf(player)] = nil end
end

-- Internal server context used by isolated engines. Clients never receive this table.
ZRZ.Server = ZRZ.Server or {}
ZRZ.Server.isReady = function() return ready end
ZRZ.Server.getState = function() return state end
ZRZ.Server.getZones = function() return state and state.zones or {} end
ZRZ.Server.getTemplates = function() return state and state.templates or {} end
ZRZ.Server.getLootPresets = function() return state and state.lootPresets or {} end
ZRZ.Server.getCandidatesAt = candidatesAtMap
ZRZ.Server.getZonesAt = function(x, y, z) return getZonesAtSorted(candidatesAtSorted(x, y), x, y, z) end
ZRZ.Server.resolveGroup = function(x, y, z, group) return resolveGroupSorted(candidatesAtSorted(x, y), x, y, z, group) end
ZRZ.Server.resolveLootRulesAt = function(x, y, z)
    if not ready or not ZRZ.sandboxEnabled() then return { mode = "inherit" } end
    local wx = tonumber(x)
    local wy = tonumber(y)
    local wz = tonumber(z) or 0
    if not wx or not wy then return { mode = "inherit" } end
    local zone, rules = resolveGroupSorted(candidatesAtSorted(wx, wy), wx, wy, wz, "loot")
    if not zone or not rules then return { mode = "inherit" } end
    return {
        mode = rules.mode or "inherit",
        zone = zone,
        rules = rules,
    }
end
ZRZ.Server.sendOne = sendOne
ZRZ.Server.sendAll = sendAll
ZRZ.Server.isStaff = isStaff
ZRZ.Server.usernameOf = usernameOf
ZRZ.Server.persistAndSync = function(action, zoneId, detail)
    commit(action or "api", nil, zoneId, detail or "")
end

require "ZRZ_AccessEngine"
require "ZRZ_PvPEngine"
require "ZRZ_ZombieEngine"
require "ZRZ_LootEngine"
require "ZRZ_EnvironmentEngine"
require "ZRZ_DataFiles"
require "ZRZ_ConfigIO"
require "ZRZ_API"
require "ZRZ_OutpostDataFiles"
require "ZRZ_OutpostFaction"
require "ZRZ_OutpostServer"

Events.OnInitGlobalModData.Add(onInitGlobalModData)
Events.OnClientCommand.Add(onClientCommand)
Events.OnTick.Add(onTick)
if Events.OnDisconnect then Events.OnDisconnect.Add(onDisconnect) end

ZRZ.log("INFO", "Server module v" .. ZRZ.VERSION .. " loaded")

-- Player commerce (individual files). Required after the events above so
-- the zone store is loaded before commerce mirrors its stalls into it.
require "ZRZ_CommerceServer"
