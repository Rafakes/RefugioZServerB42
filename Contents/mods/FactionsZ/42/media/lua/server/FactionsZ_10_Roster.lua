-- ============================================================
-- FactionsZ_10_Roster.lua - Reads the engine's own factions (server)
-- Mod: Factions Z | Build 42
--
-- The game owns factions: creation, ownership, members, tag. Factions Z never
-- replaces any of it, it only READS it and adds a ranking and a recruitment
-- mailbox on top. This file is the single place that touches the native
-- Faction API, always through pcall.
--
-- Identity of a faction: the stable id ZonesRefugioZ already maintains (it
-- survives a rename), when that mod is present; "name:<lowercase name>"
-- otherwise.
-- ============================================================

if isClient() then return end

FactionsZ = FactionsZ or {}
FactionsZ.Roster = FactionsZ.Roster or {}
local R = FactionsZ.Roster

local ROSTER_TTL_MS = 5000
local cache = { at = -1e12, roster = nil }

local function nowMs()
    return getTimestampMs and getTimestampMs() or (os.time() * 1000)
end

local function safeCall(obj, name)
    if not obj or not obj[name] then return nil end
    local ok, value = pcall(obj[name], obj)
    if ok then return value end
    return nil
end

-- Java list or Lua table -> Lua array.
local function toArray(list)
    local out = {}
    if not list then return out end
    if type(list) == "table" and type(list.size) ~= "function" then
        for _, v in ipairs(list) do out[#out + 1] = v end
        return out
    end
    local okSize, size = pcall(list.size, list)
    if okSize and size then
        for i = 0, size - 1 do out[#out + 1] = list:get(i) end
    end
    return out
end

-- nameLower -> ZonesRefugioZ stable id (empty when that mod is not loaded).
local function zrzIdsByName()
    local map = {}
    local ZRZ = ZonesRefugioZ
    local F = ZRZ and ZRZ.Outposts and ZRZ.Outposts.Faction
    if not (F and F.listAll) then return map end
    local ok, list = pcall(F.listAll)
    if not ok or type(list) ~= "table" then return map end
    for _, item in ipairs(list) do
        if item and item.name and item.id then
            map[string.lower(tostring(item.name))] = item.id
        end
    end
    return map
end

local bootTs = (getTimestamp and getTimestamp()) or os.time()

-- Reads every native faction. Result:
--   list    array of { key, name, tag, owner, ownerLower, members = {names}, memberSet, zrzId }
--   byKey   key  -> entry
--   byUser  lowercase username -> entry
--   byZrz   ZonesRefugioZ id -> entry
--   trusted false while the engine's faction list cannot be believed yet (an empty
--           list right after boot only means "not loaded"). Never delete data
--           because of an untrusted roster.
function R.read(force)
    local now = nowMs()
    if not force and cache.roster and (now - cache.at) < ROSTER_TTL_MS then
        return cache.roster
    end

    local roster = { list = {}, byKey = {}, byUser = {}, byZrz = {}, trusted = false }

    local okList, raw = pcall(function()
        if Faction and Faction.getFactions then return Faction.getFactions() end
        return nil
    end)
    local factions = okList and toArray(raw) or {}
    local zrzIds = zrzIdsByName()

    for _, faction in ipairs(factions) do
        local name = safeCall(faction, "getName")
        name = name and tostring(name) or ""
        if name ~= "" then
            local owner = tostring(safeCall(faction, "getOwner") or "")
            local tag = safeCall(faction, "getTag")
            local entry = {
                name = name,
                tag = (tag and tostring(tag) ~= "") and tostring(tag) or nil,
                owner = owner,
                ownerLower = string.lower(owner),
                members = {},
                memberSet = {},
                zrzId = zrzIds[string.lower(name)],
            }
            entry.key = entry.zrzId or ("name:" .. string.lower(name))

            local function add(member)
                member = tostring(member or "")
                local lower = string.lower(member)
                if member ~= "" and not entry.memberSet[lower] then
                    entry.memberSet[lower] = true
                    entry.members[#entry.members + 1] = member
                end
            end
            add(owner)
            for _, member in ipairs(toArray(safeCall(faction, "getPlayers"))) do add(member) end

            roster.list[#roster.list + 1] = entry
            roster.byKey[entry.key] = entry
            if entry.zrzId then roster.byZrz[entry.zrzId] = entry end
            for lower in pairs(entry.memberSet) do roster.byUser[lower] = entry end
        end
    end

    local uptime = ((getTimestamp and getTimestamp()) or os.time()) - bootTs
    roster.trusted = (#roster.list > 0) or uptime > 300

    cache.at, cache.roster = now, roster
    return roster
end

function R.invalidate()
    cache.at = -1e12
end

-- The faction object itself (needed by nothing on the server today, kept for
-- the day an admin tool wants it).
function R.userFaction(username)
    local roster = R.read()
    return roster.byUser[string.lower(tostring(username or ""))]
end

function R.isOwner(username, entry)
    if not entry then return false end
    return string.lower(tostring(username or "")) == entry.ownerLower and entry.ownerLower ~= ""
end

-- Is `lower` an officer of faction `entry`? Stored by FactionsZ_20_Tracker; an
-- officer must still be a member and is never the owner.
function R.isOfficer(username, entry)
    if not entry then return false end
    local lower = string.lower(tostring(username or ""))
    if lower == "" or lower == entry.ownerLower or not entry.memberSet[lower] then return false end
    local rec = FactionsZ.Tracker and FactionsZ.Tracker.factionRec(entry.key) or nil
    return rec ~= nil and rec.officers ~= nil and rec.officers[lower] == true
end

-- The faction the user can MANAGE and in which role: entry, "owner" | "officer",
-- or nil when they are a plain member / in no faction.
function R.managerOf(username)
    local entry = R.userFaction(username)
    if not entry then return nil, nil end
    if R.isOwner(username, entry) then return entry, "owner" end
    if R.isOfficer(username, entry) then return entry, "officer" end
    return nil, nil
end

-- Online player by (case-insensitive) username, or nil.
function R.findOnline(username)
    local wanted = string.lower(tostring(username or ""))
    if wanted == "" then return nil end
    local players = getOnlinePlayers and getOnlinePlayers() or nil
    if not players then return nil end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p and string.lower(tostring(p:getUsername() or "")) == wanted then return p end
    end
    return nil
end
