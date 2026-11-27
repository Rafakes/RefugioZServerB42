-- ============================================================
-- RankingZ_MapExport.lua - Periodic JSON snapshot for the website's /mapa
-- Mod: Ranking Z | Build 42
--
-- Third export file, same file-not-network approach as RankingZ_Export.lua
-- and RankingZ_WorldExport.lua: the site reads it over SFTP
-- (src/lib/server-map-status.ts in the site repo) and draws it on /mapa.
--
-- File: <Zomboid data dir>/Lua/RankingZ_Data/rankingz_map.json
--
-- Contents:
--   * online players, ROUNDED to a 50x50-square area and WITHOUT names -
--     the map must never let anyone track a specific player. Dead,
--     invisible and ghost-mode players (admins) are left out. The site
--     rounds again on read (PLAYER_POSITION_GRID in server-map-data.ts) in
--     case this file is ever written with exact squares.
--   * safehouses (position, size, title, owner, member count). The site
--     strips title/owner before sending to browsers unless the site env
--     MAP_SHOW_SAFEHOUSE_OWNERS=true.
--
-- Cadence: about once a REAL minute (EveryOneMinute is an in-game minute,
-- a few real seconds, so it is throttled by os.time()), plus once on
-- OnServerStarted. More often than the other two exports because positions
-- go stale fast; the site still only re-reads every ~5 minutes.
--
-- Cost: one pass over getOnlinePlayers() and SafeHouse.getSafehouseList()
-- per minute, no ModData writes, no network traffic.
--
-- TsT-free, NPCZ-free: only vanilla APIs.
-- ============================================================

if isClient() then return end

RankingZ = RankingZ or {}
RankingZ.MapExport = {}

RankingZ.MapExport.SCHEMA_ID = "refugioz.map.v1"
RankingZ.MapExport.PATH = "RankingZ_Data/rankingz_map.json"
RankingZ.MapExport.INTERVAL_SECONDS = 60
-- Must match PLAYER_POSITION_GRID in the site's src/lib/server-map-data.ts.
RankingZ.MapExport.GRID = 50

local jsonString = RankingZ.jsonString
local lastWriteTime = 0

-- Extra top-level arrays written by bridge files (same idea as the TsT/NPCZ
-- bridges: this file never names another mod). A section is
-- { key = "zones", build = function() return { "<json object>", ... } end }.
-- A failing or missing bridge just leaves its array out of the file.
RankingZ.MapExport.sections = RankingZ.MapExport.sections or {}

function RankingZ.MapExport.registerSection(key, build)
    if type(key) ~= "string" or type(build) ~= "function" then return false end
    for _, section in ipairs(RankingZ.MapExport.sections) do
        if section.key == key then
            section.build = build
            return true
        end
    end
    table.insert(RankingZ.MapExport.sections, { key = key, build = build })
    return true
end

local function buildSections()
    local parts = {}
    for _, section in ipairs(RankingZ.MapExport.sections) do
        local ok, entries = pcall(section.build)
        if ok and type(entries) == "table" then
            parts[#parts + 1] = ',' .. jsonString(section.key) .. ':[' .. table.concat(entries, ",") .. ']'
        elseif not ok then
            print("[RankingZ] AVISO: secao do mapa '" .. section.key .. "' falhou: " .. tostring(entries))
        end
    end
    return table.concat(parts)
end

local function addEventHandler(eventName, handler)
    local event = Events and Events[eventName] or nil
    if event and event.Add then
        event.Add(handler)
        return true
    end
    print("[RankingZ] AVISO: Events." .. eventName .. " indisponivel neste ambiente.")
    return false
end

local function stringOrNull(value)
    if type(value) ~= "string" or value == "" then return "null" end
    return jsonString(value)
end

local function int(value)
    local number = tonumber(value)
    if number == nil or number ~= number then return "null" end
    return tostring(math.floor(number + 0.5))
end

local function coarsen(value)
    local grid = RankingZ.MapExport.GRID
    return math.floor(value / grid) * grid + grid / 2
end

local function isHiddenPlayer(player)
    local hidden = false
    pcall(function() if player:isDead() then hidden = true end end)
    pcall(function() if player:isInvisible() then hidden = true end end)
    pcall(function() if player:isGhostMode() then hidden = true end end)
    return hidden
end

local function collectPlayers()
    local entries = {}
    local online = 0
    pcall(function()
        local list = getOnlinePlayers()
        if not list then return end
        for i = 0, list:size() - 1 do
            local player = list:get(i)
            if player then
                online = online + 1
                if not isHiddenPlayer(player) then
                    local okPos, x, y = pcall(function() return player:getX(), player:getY() end)
                    if okPos and x and y then
                        entries[#entries + 1] = '{"x":' .. int(coarsen(x)) .. ',"y":' .. int(coarsen(y)) .. '}'
                    end
                end
            end
        end
    end)
    return entries, online
end

local function collectSafehouses()
    local entries = {}
    pcall(function()
        local list = SafeHouse.getSafehouseList()
        if not list then return end
        for i = 0, list:size() - 1 do
            local safehouse = list:get(i)
            -- Each safehouse is pcall'd on its own: one broken entry should
            -- not hide every other base from the map.
            pcall(function()
                local members = 1
                pcall(function()
                    local players = safehouse:getPlayers()
                    if players and players:size() > 0 then members = players:size() end
                end)
                local title, owner = nil, nil
                pcall(function() title = safehouse:getTitle() end)
                pcall(function() owner = safehouse:getOwner() end)

                entries[#entries + 1] = '{"x":' .. int(safehouse:getX())
                    .. ',"y":' .. int(safehouse:getY())
                    .. ',"w":' .. int(safehouse:getW())
                    .. ',"h":' .. int(safehouse:getH())
                    .. ',"title":' .. stringOrNull(title)
                    .. ',"owner":' .. stringOrNull(owner)
                    .. ',"members":' .. int(members) .. '}'
            end)
        end
    end)
    return entries
end

local function buildMapJSON()
    local players, online = collectPlayers()
    local safehouses = collectSafehouses()

    return '{"schema":' .. jsonString(RankingZ.MapExport.SCHEMA_ID)
        .. ',"generatedAtEpoch":' .. tostring(os.time())
        .. ',"generatedAt":' .. jsonString(os.date("!%Y-%m-%dT%H:%M:%SZ"))
        .. ',"onlineNow":' .. tostring(online)
        .. ',"players":[' .. table.concat(players, ",") .. ']'
        .. ',"safehouses":[' .. table.concat(safehouses, ",") .. ']'
        .. buildSections()
        .. '}\n'
end

function RankingZ.MapExport.writeNow()
    if RankingZ.EXPORT_ENABLED ~= true then return false end

    local ok, jsonOrErr = pcall(buildMapJSON)
    if not ok then
        print("[RankingZ] ERRO ao montar export do mapa: " .. tostring(jsonOrErr))
        return false
    end

    local okWriter, writer = pcall(getFileWriter, RankingZ.MapExport.PATH, true, false)
    if not okWriter then
        print("[RankingZ] ERRO ao abrir arquivo de export do mapa (" .. tostring(RankingZ.MapExport.PATH) .. "): " .. tostring(writer))
        return false
    end
    if not writer then
        print("[RankingZ] ERRO ao abrir arquivo de export do mapa (" .. tostring(RankingZ.MapExport.PATH) .. "): getFileWriter retornou nil (permissao de disco, caminho invalido ou disco cheio - nenhuma excecao Lua foi lancada).")
        return false
    end

    local okWrite, writeErr = pcall(function() writer:write(jsonOrErr) end)
    writer:close()
    if not okWrite then
        print("[RankingZ] ERRO ao escrever export do mapa: " .. tostring(writeErr))
        return false
    end

    lastWriteTime = os.time()
    return true
end

local function onEveryOneMinute()
    if os.time() - lastWriteTime < RankingZ.MapExport.INTERVAL_SECONDS then return end
    RankingZ.MapExport.writeNow()
end

addEventHandler("EveryOneMinute", onEveryOneMinute)
addEventHandler("OnServerStarted", RankingZ.MapExport.writeNow)

print("[RankingZ] RankingZ_MapExport.lua carregado.")

-- ============================================================
-- Schema (refugioz.map.v1)
-- ============================================================
--[[
{
  "schema": "refugioz.map.v1",
  "generatedAtEpoch": 1755000000,
  "generatedAt": "2026-08-30T18:42:00Z",
  "onlineNow": 3,                      -- every online player, including hidden ones
  "players": [ {"x": 10625, "y": 9675} ],   -- centre of a 50x50 area, no names, hidden players omitted
  "safehouses": [
    {"x": 10600, "y": 9600, "w": 20, "h": 15, "title": "Base", "owner": "Fulano", "members": 3}
  ]
}
"title"/"owner" are null when the game has none. x/y are game squares
(top-left corner for safehouses), same coordinates the in-game map shows.
]]
