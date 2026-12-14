-- ============================================================
-- RankingZ_ZRZ_MapBridge.lua - Zones Refugio Z on the website's /mapa
-- Mod: Ranking Z | Build 42
--
-- Adds two arrays to rankingz_map.json (RankingZ_MapExport.lua):
--   "zones"    - the zones players see on the in-game world map
--   "outposts" - every enabled outpost, its type and who holds it
--
-- Same rule as the in-game map: only zones with enabled ~= false,
-- presentation.showOnMap ~= false and presentation.visibility ~= "hidden",
-- and only the outpost fields the server already sends to every client in
-- its public map snapshot (ZRZ_OutpostServer.lua publicMapDefinition /
-- publicMapRuntime). Nothing here is admin-only data.
--
-- Rules are exported as codes (pvp "active", forbidden "noBuilding", ...)
-- and turned into Portuguese text on the site, so no accented text has to
-- survive the server's file encoding.
--
-- Soft dependency, like the TsT/NPCZ bridges: reads ZonesRefugioZ through
-- its own server API (ZonesRefugioZ.Server / ZonesRefugioZ.Outposts.Server)
-- at write time. Without that mod both arrays are simply empty.
-- ============================================================

if isClient() then return end

RankingZ = RankingZ or {}
if not RankingZ.MapExport or not RankingZ.MapExport.registerSection then
    print("[RankingZ] AVISO: RankingZ_MapExport.lua nao carregado; ponte ZRZ do mapa desligada.")
    return
end

local jsonString = RankingZ.jsonString

local DANGER = { low = true, medium = true, high = true, extreme = true, commercial = true }
local PVP = { disabled = true, optional = true, active = true }
local FORBIDDEN = { "noBuilding", "noPlacing", "noPickup", "noScrap", "noDestruction", "noSafehouse", "noFireStart" }
local OUTPOST_TYPES = {
    fuel = true, food = true, medical = true, ammo = true, workshop = true,
    agriculture = true, materials = true, tools = true, fishing = true,
}

local function str(value, maxLength)
    if type(value) ~= "string" or value == "" then return "null" end
    return jsonString(string.sub(value, 1, maxLength or 80))
end

local function int(value)
    local number = tonumber(value)
    if number == nil or number ~= number then return "null" end
    return tostring(math.floor(number + 0.5))
end

local function bool(value)
    return value == true and "true" or "false"
end

local function override(rules, group)
    local entry = rules and rules[group]
    if type(entry) == "table" and entry.mode == "override" then return entry end
    return nil
end

local function hexColor(color)
    if type(color) ~= "table" then return "null" end
    local function channel(v)
        local n = math.floor(math.max(0, math.min(1, tonumber(v) or 1)) * 255 + 0.5)
        return string.format("%02x", n)
    end
    return jsonString("#" .. channel(color.r) .. channel(color.g) .. channel(color.b))
end

local function zoneRulesJSON(rules)
    local parts = {}

    local pvp = override(rules, "pvp")
    parts[#parts + 1] = '"pvp":' .. ((pvp and PVP[pvp.state]) and jsonString(pvp.state) or "null")

    local radiation = override(rules, "radiation")
    if radiation then
        parts[#parts + 1] = '"radiation":{"damage":' .. bool((tonumber(radiation.damagePerMinute) or 0) > 0)
            .. ',"mask":' .. bool(radiation.maskProtects ~= false)
            .. ',"suit":' .. bool(radiation.suitProtects ~= false) .. '}'
    else
        parts[#parts + 1] = '"radiation":null'
    end

    local zombies = override(rules, "zombies")
    if zombies then
        local clear = zombies.populationControl == true and (tonumber(zombies.target) or 0) <= 0 and zombies.spawnEnabled ~= true
        local waves = zombies.injectionMode ~= nil and zombies.injectionMode ~= "disabled" and (tonumber(zombies.injectionAmount) or 0) > 0
        local respawn = zombies.respawnEnabled == true and (tonumber(zombies.respawnHours) or 0) > 0
        parts[#parts + 1] = '"zombies":{"clear":' .. bool(clear)
            .. ',"sprinters":' .. int(clear and 0 or zombies.sprinterChance)
            .. ',"waves":' .. bool(not clear and waves)
            .. ',"respawnHours":' .. ((not clear and respawn) and int(zombies.respawnHours) or "null") .. '}'
    else
        parts[#parts + 1] = '"zombies":null'
    end

    local loot = override(rules, "loot")
    local lootRespawn = loot and loot.enabled == true and (tonumber(loot.respawnHours) or 0) > 0
    local drops = false
    if loot and loot.zombieDropsEnabled == true and type(loot.zombieDrops) == "table" then
        for _, entry in ipairs(loot.zombieDrops) do
            if type(entry) == "table" and entry.enabled ~= false then drops = true break end
        end
    end
    parts[#parts + 1] = '"lootRespawnHours":' .. (lootRespawn and int(loot.respawnHours) or "null")
    parts[#parts + 1] = '"zombieDrops":' .. bool(drops)

    local forbidden = {}
    local protection = override(rules, "protection")
    if protection then
        for _, key in ipairs(FORBIDDEN) do
            if protection[key] == true then forbidden[#forbidden + 1] = jsonString(key) end
        end
    end
    parts[#parts + 1] = '"forbidden":[' .. table.concat(forbidden, ",") .. ']'

    local hunting = override(rules, "hunting")
    if hunting then
        local species = {}
        if hunting.spawnEnabled ~= false and type(hunting.species) == "table" and (tonumber(hunting.maxAnimals) or 0) > 0 then
            for _, id in ipairs(hunting.species) do species[#species + 1] = str(tostring(id), 24) end
        end
        parts[#parts + 1] = '"hunting":{"species":[' .. table.concat(species, ",") .. '],"bonus":' .. int(hunting.bonusPercent) .. '}'
    else
        parts[#parts + 1] = '"hunting":null'
    end

    local access = override(rules, "access")
    local policy = access and access.policy
    parts[#parts + 1] = '"access":' .. ((type(policy) == "string" and policy ~= "everyone") and str(policy, 24) or "null")

    return table.concat(parts, ",")
end

local function buildZones()
    local ZRZ = ZonesRefugioZ
    if not (ZRZ and ZRZ.Server and ZRZ.Server.isReady and ZRZ.Server.isReady()) then return {} end
    local entries = {}
    for id, zone in pairs(ZRZ.Server.getZones() or {}) do
        -- One bad zone must not hide the others.
        pcall(function()
            local rules = zone.rules or {}
            local p = rules.presentation or {}
            if zone.enabled == false or p.showOnMap == false or p.visibility == "hidden" then return end
            local areas = {}
            for index, area in ipairs(zone.areas or {}) do
                if index > 64 then break end
                areas[#areas + 1] = '[' .. int(area.x1) .. ',' .. int(area.y1) .. ',' .. int(area.x2) .. ',' .. int(area.y2) .. ']'
            end
            if #areas == 0 then return end
            local color = ZRZ.presentationColor and ZRZ.presentationColor(zone) or nil
            local title = (type(p.title) == "string" and p.title ~= "") and p.title or zone.name
            entries[#entries + 1] = '{"id":' .. str(tostring(zone.id or id), 96)
                .. ',"name":' .. str(title, 80)
                .. ',"subtitle":' .. str(p.subtitle, 160)
                .. ',"danger":' .. jsonString(DANGER[p.danger] and p.danger or "low")
                .. ',"color":' .. hexColor(color)
                .. ',"opacity":' .. string.format("%.2f", tonumber(color and color.a) or 0.18)
                .. ',"fill":' .. bool(p.showMapFill == true)
                .. ',"border":' .. jsonString(p.mapBorderStyle == "solid" and "solid" or "dashed")
                .. ',"showName":' .. bool(p.showNameOnMap ~= false)
                .. ',"priority":' .. int(zone.priority)
                .. ',"areas":[' .. table.concat(areas, ",") .. ']'
                .. ',' .. zoneRulesJSON(rules) .. '}'
        end)
    end
    return entries
end

local function buildOutposts()
    local ZRZ = ZonesRefugioZ
    local server = ZRZ and ZRZ.Outposts and ZRZ.Outposts.Server
    if not (server and server.isReady and server.isReady()) then return {} end
    local runtimes = server.getRuntimeStates() or {}
    local entries = {}
    for id, definition in pairs(server.getDefinitions() or {}) do
        pcall(function()
            if definition.enabled == false or type(definition.center) ~= "table" then return end
            local runtime = runtimes[id] or {}
            local owned = runtime.status == "owned" and runtime.ownerFactionId ~= nil
            local state = "free"
            if owned and runtime.contest and runtime.contest.open == true then
                state = "contest"
            elseif owned then
                state = "owned"
            end
            local typeId = OUTPOST_TYPES[tostring(definition.type)] and tostring(definition.type) or nil
            entries[#entries + 1] = '{"id":' .. str(tostring(definition.id or id), 96)
                .. ',"name":' .. str(definition.name ~= "" and definition.name or tostring(id), 80)
                .. ',"type":' .. (typeId and jsonString(typeId) or "null")
                .. ',"x":' .. int(definition.center.x)
                .. ',"y":' .. int(definition.center.y)
                .. ',"state":' .. jsonString(state)
                .. ',"owner":' .. (owned and str(runtime.ownerFactionNameCached, 60) or "null")
                .. ',"zombies":' .. bool(runtime.hasZombiesNearby == true) .. '}'
        end)
    end
    return entries
end

RankingZ.MapExport.registerSection("zones", buildZones)
RankingZ.MapExport.registerSection("outposts", buildOutposts)

print("[RankingZ] RankingZ_ZRZ_MapBridge.lua carregado.")
