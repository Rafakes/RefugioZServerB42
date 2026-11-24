-- ============================================================
-- TsT_AdminOverrides.lua - Admin-editable catalog overlay
-- Mod: The Survival Triade | Build 42
--
-- Missions/daily missions/shop items stay hardcoded as the "base"
-- catalog (TsT.Missions / TsT.DailyMissions / TsT.ShopItems, built by
-- TsT_Missions.lua / TsT_Items.lua). This file layers admin-authored
-- additions, removals and reward overrides on top, persisted server-side
-- as .txt files under Zomboid/Lua/TheSurvivalTriade and replicated to
-- clients through the existing SyncData payload (see TsT_FactionManager
-- and TsT_Client). Nothing here touches the original .lua catalogs.
-- ============================================================

TsT = TsT or {}
TsT.AdminOverrides = TsT.AdminOverrides or {}

local AO = TsT.AdminOverrides

local function cloneTable(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do
        copy[cloneTable(k)] = cloneTable(v)
    end
    return copy
end

local function cloneArray(arr)
    local copy = {}
    for i, v in ipairs(arr or {}) do copy[i] = v end
    return copy
end

local function normalizeBucket(raw)
    raw = type(raw) == "table" and raw or {}
    return {
        added = type(raw.added) == "table" and raw.added or {},
        removedIds = type(raw.removedIds) == "table" and raw.removedIds or {},
        rewardOverrides = type(raw.rewardOverrides) == "table" and raw.rewardOverrides or {},
    }
end

AO.missions = normalizeBucket(AO.missions)
AO.dailyMissions = normalizeBucket(AO.dailyMissions)
AO.shopItems = normalizeBucket(AO.shopItems)

AO._base = AO._base or {}
AO.BUCKET_KEYS = { "missions", "dailyMissions", "shopItems" }

-- Must be called after the shared catalogs are fully populated (TsT_Missions.lua /
-- TsT_Items.lua). Never call this from this file's own top-level code: shared files
-- can load in any order relative to each other, but by the time any server/client
-- file runs, ALL shared files are guaranteed to be loaded already.
function AO.init()
    if AO._initialized then return end
    AO._initialized = true
    AO._base.missions = cloneArray(TsT.Missions)
    AO._base.dailyMissions = cloneArray(TsT.DailyMissions)
    AO._base.shopItems = cloneArray(TsT.ShopItems)
end

local function removedSet(ids)
    local set = {}
    for _, id in ipairs(ids or {}) do set[id] = true end
    return set
end

local function applyRewardOverride(entry, rewardOverrides)
    local override = entry and entry.id and rewardOverrides and rewardOverrides[entry.id]
    if not override then return entry end
    local copy = {}
    for k, v in pairs(entry) do copy[k] = v end
    copy.rewards = cloneTable(override)
    return copy
end

local function rebuildBucket(baseList, bucket)
    local removed = removedSet(bucket.removedIds)
    local list = {}
    for _, entry in ipairs(baseList or {}) do
        if not removed[entry.id] then
            table.insert(list, applyRewardOverride(entry, bucket.rewardOverrides))
        end
    end
    -- removedIds only hides BASE entries. editEntry() deliberately puts an id
    -- in both removedIds (to hide the pristine base copy) and added (the
    -- edited replacement) - so added entries are never filtered by it, or
    -- an edited base mission would vanish entirely instead of being replaced.
    for _, entry in ipairs(bucket.added or {}) do
        table.insert(list, applyRewardOverride(entry, bucket.rewardOverrides))
    end
    return list
end

function AO.rebuildMissions()
    AO.init()
    TsT.Missions = rebuildBucket(AO._base.missions, AO.missions)
end

function AO.rebuildDailyMissions()
    AO.init()
    TsT.DailyMissions = rebuildBucket(AO._base.dailyMissions, AO.dailyMissions)
end

function AO.rebuildShopItems()
    AO.init()
    TsT.ShopItems = rebuildBucket(AO._base.shopItems, AO.shopItems)
end

function AO.rebuildAll()
    AO.rebuildMissions()
    AO.rebuildDailyMissions()
    AO.rebuildShopItems()
end

function AO.addEntry(kind, entry)
    local bucket = AO[kind]
    if not bucket or type(entry) ~= "table" or not entry.id then return false end
    table.insert(bucket.added, entry)
    return true
end

-- Removes a custom (admin-added) entry outright, or hides a base entry via removedIds.
function AO.removeEntry(kind, id)
    local bucket = AO[kind]
    if not bucket or not id then return false end
    for i, entry in ipairs(bucket.added) do
        if entry.id == id then
            table.remove(bucket.added, i)
            bucket.rewardOverrides[id] = nil
            return true
        end
    end
    if not removedSet(bucket.removedIds)[id] then
        table.insert(bucket.removedIds, id)
    end
    bucket.rewardOverrides[id] = nil
    return true
end

-- Full in-place edit (title/description/type/objectives/tier/rewards - any
-- field), keeping the same id so player progress tracked against that id
-- (completedMissions, activeMissions) stays valid. If id belongs to an
-- admin-added entry, replaces it there. If it's a base (hardcoded) entry,
-- hides the base one (same mechanism as removeEntry) and re-adds the edited
-- definition as a custom entry with the same id - copy-on-write, so the
-- pristine base array is never mutated.
function AO.editEntry(kind, id, newDef)
    local bucket = AO[kind]
    if not bucket or not id or type(newDef) ~= "table" then return false end
    newDef.id = id
    newDef.custom = true
    for i, entry in ipairs(bucket.added) do
        if entry.id == id then
            bucket.added[i] = newDef
            bucket.rewardOverrides[id] = nil
            return true
        end
    end
    if not removedSet(bucket.removedIds)[id] then
        table.insert(bucket.removedIds, id)
    end
    table.insert(bucket.added, newDef)
    bucket.rewardOverrides[id] = nil
    return true
end

function AO.setRewardOverride(kind, id, rewards)
    local bucket = AO[kind]
    if not bucket or not id then return false end
    bucket.rewardOverrides[id] = cloneTable(rewards)
    return true
end

-- Server-side: raw buckets to persist to disk (see TsT_AdminManager.lua).
function AO.getBucket(kind)
    return AO[kind]
end

function AO.setBucket(kind, raw)
    if not AO[kind] then return end
    AO[kind] = normalizeBucket(raw)
end

-- Client-side: apply the overlay payload received from the server (SyncData.adminCatalog).
function AO.applyRemote(payload)
    if type(payload) ~= "table" then return end
    AO.init()
    for _, key in ipairs(AO.BUCKET_KEYS) do
        if payload[key] ~= nil then
            AO[key] = normalizeBucket(cloneTable(payload[key]))
        end
    end
    AO.rebuildAll()
end

-- Server-side: payload to embed into the SyncData snapshot sent to clients.
function AO.buildSyncPayload()
    local payload = {}
    for _, key in ipairs(AO.BUCKET_KEYS) do
        payload[key] = cloneTable(AO[key])
    end
    return payload
end

print("[TsT] TsT_AdminOverrides.lua carregado.")
