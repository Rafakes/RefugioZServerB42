-- ============================================================
-- FactionsZ_45_Seek.lua - "Procuro faccao" board (server)
-- Mod: Factions Z | Build 42
--
-- Players WITHOUT a faction leave one short ad; factions that recruit read the
-- board and invite by name (the invite itself is the mailbox invite, see
-- FactionsZ_50_Server.lua). Stored in ModData "FactionsZ_Data" (d.seekers):
--   seekers[userLower] = { name, ts, text, hours, kills, missions }
-- The numbers are a snapshot taken when the ad is posted and are refreshed
-- from the live player whenever the poster is online while the board is read.
--
-- Bounded: one ad per player, SEEK_TTL_S lifetime, SEEK_MAX ads in total (the
-- oldest goes first). An ad disappears the moment its author joins a faction.
-- ============================================================

if isClient() then return end

FactionsZ = FactionsZ or {}
FactionsZ.Seek = FactionsZ.Seek or {}
local S = FactionsZ.Seek

local function store()
    return FactionsZ.Tracker.data().seekers
end

local function snapshot(player)
    local kills, hours, missions = 0, 0, nil
    if player then kills, hours, missions = FactionsZ.Tracker.readStats(player) end
    return math.floor(hours or 0), kills or 0, missions
end

function S.has(lower)
    return store()[lower] ~= nil
end

-- Publishes (or replaces) the ad of `player`.
function S.post(player, text)
    local lower = string.lower(tostring(player:getUsername() or ""))
    local seekers = store()
    local hours, kills, missions = snapshot(player)
    seekers[lower] = {
        name = tostring(player:getUsername() or ""),
        ts = FactionsZ.Tracker.now(),
        text = FactionsZ.clipText(text, FactionsZ.TEXT_MAX.seek),
        hours = hours, kills = kills, missions = missions or 0,
    }
    -- Over the cap: drop the oldest ads (never the one just posted).
    local count = 0
    for _ in pairs(seekers) do count = count + 1 end
    while count > FactionsZ.SEEK_MAX do
        local oldestKey, oldestTs = nil, nil
        for key, ad in pairs(seekers) do
            if key ~= lower and (oldestTs == nil or (ad.ts or 0) < oldestTs) then oldestKey, oldestTs = key, ad.ts or 0 end
        end
        if not oldestKey then break end
        seekers[oldestKey] = nil
        count = count - 1
    end
end

function S.remove(lower)
    local seekers = store()
    local had = seekers[lower] ~= nil
    seekers[lower] = nil
    return had
end

-- Ads for the client, newest first. Expired ads and ads of players who now have
-- a faction are dropped here too (the roster must be trusted to judge that).
function S.list()
    local seekers = store()
    local roster = FactionsZ.Roster.read()
    local stamp = FactionsZ.Tracker.now()
    local items = {}
    for lower, ad in pairs(seekers) do
        if (stamp - (ad.ts or 0)) > FactionsZ.SEEK_TTL_S or (roster.trusted and roster.byUser[lower]) then
            seekers[lower] = nil
        else
            local online = FactionsZ.Roster.findOnline(lower)
            local hours, kills, missions = ad.hours or 0, ad.kills or 0, ad.missions or 0
            if online then
                local h, k, m = snapshot(online)
                hours, kills = h, k
                if m ~= nil then missions = m end
            end
            items[#items + 1] = {
                name = ad.name, text = ad.text or "", ts = ad.ts,
                hours = hours, kills = kills, missions = missions, online = online ~= nil,
            }
        end
    end
    table.sort(items, function(a, b) return (a.ts or 0) > (b.ts or 0) end)
    return items
end

print("[FactionsZ] FactionsZ_45_Seek.lua carregado.")
