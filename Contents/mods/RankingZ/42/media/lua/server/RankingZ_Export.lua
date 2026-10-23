-- ============================================================
-- RankingZ_Export.lua - Periodic JSON snapshot for external tools (the website)
-- Mod: Ranking Z | Build 42
--
-- Writes every available ranking to a JSON file on disk, so a completely
-- separate system (this server's website, today reading a different mod's
-- SQLite file over SFTP) can read Ranking Z's data without the mod ever making
-- an outbound connection itself - PZ mods cannot open sockets, only files.
--
-- File: <Zomboid data dir>/Lua/RankingZ_Data/rankingz_export.json
-- (getFileWriter resolves relative to the server's Lua/ folder, matching the
-- convention already used by other mods on this server - see e.g.
-- Zomboid/Lua/Shop_Server/ - so nothing new needs configuring on the box.)
--
-- Cadence: EveryTenMinutes, plus once on server start so the file exists
-- immediately rather than only after the first ten minutes. This is
-- deliberately decoupled from the 1-minute player-stats batch in
-- RankingZ_StatsManager.lua: the site's own cache only refreshes hourly (see
-- its aurora-status.ts refresh policy), so writing this file more often than
-- every ten minutes would just be disk I/O nobody reads in time.
--
-- Schema is documented at the bottom of this file (RankingZ.Export.SCHEMA_ID).
-- This file is TsT-free: it only reads through RankingZ.Server, never TsT.
-- ============================================================

if isClient() then return end

RankingZ = RankingZ or {}
RankingZ.Export = {}

RankingZ.Export.SCHEMA_ID = "rankingz.export.v1"
RankingZ.Export.PATH = "RankingZ_Data/rankingz_export.json"

local function addEventHandler(eventName, handler)
    local event = Events and Events[eventName] or nil
    if event and event.Add then
        event.Add(handler)
        return true
    end
    print("[RankingZ] AVISO: Events." .. eventName .. " indisponivel neste ambiente.")
    return false
end

-- JSON string escaping lives in RankingZ_Core.lua (RankingZ.jsonString) so
-- this file and RankingZ_WorldExport.lua share one implementation.
local jsonString = RankingZ.jsonString

-- Identity keys are "steam:<id>" or "user:<name>" (see
-- RankingZ_StatsManager.identityKeyFor). Pulling the Steam id back out of the
-- key avoids needing a second lookup just for the export.
local function steamIdFromIdentity(identity)
    return tostring(identity or ""):match("^steam:(.+)$")
end

-- ------------------------------------------------------------
-- Server summary (safehouses, player counts)
--
-- Zero new periodic work: this runs only inside the same 10-minute export
-- cycle, and two of the three numbers are pure counts over a ModData table
-- already sitting in memory for other reasons (RankingZ_StatsManager's
-- per-player stats store). The only actual game-API call here is the
-- safehouse count.
-- ------------------------------------------------------------

local ACTIVE_WINDOW_SECONDS = 48 * 3600

-- SafeHouse is the same class the vanilla admin panel uses
-- (SafeHouse.getSafehouseList():size()); pcall'd because unlike everything
-- else in this file, it has not been exercised from a pure server tick in this
-- codebase before, only from client/admin-panel code and from server code
-- calling OTHER methods on the same class.
local function countSafehouses()
    local ok, list = pcall(function() return SafeHouse and SafeHouse.getSafehouseList() end)
    if not ok or not list then return nil end
    local okSize, size = pcall(function() return list:size() end)
    if not okSize then return nil end
    return size
end

-- "Total players" and "active in the last 48h" both come from
-- RankingZ_PlayerStats, which already holds one entry per player RankingZ has
-- ever snapshotted, timestamped with real wall-clock time on every periodic
-- batch pass - which, EveryOneMinute being an in-game minute, is every few
-- real seconds per online player. Nothing new to track - just counting.
--
-- Caveat that belongs in the number, not just a comment: "total" only counts
-- players seen since Ranking Z was installed, same honesty rule as every other
-- stat in this mod. There is no way to recover who played before that.
local function countPlayerActivity()
    local total, active = 0, 0
    local ok, store = pcall(function() return RankingZ.StatsManager.getStore() end)
    if not ok or type(store) ~= "table" then return 0, 0 end

    local now = os.time()
    for _, entry in pairs(store) do
        if type(entry) == "table" and entry.schema == RankingZ.SCHEMA_ID then
            total = total + 1
            local updatedAt = tonumber(entry.updatedAt) or 0
            if (now - updatedAt) <= ACTIVE_WINDOW_SECONDS then
                active = active + 1
            end
        end
    end
    return total, active
end

local function buildSummaryJSON()
    local totalPlayers, activeLast48h = countPlayerActivity()
    local safehouses = countSafehouses()
    local onlineNow = 0
    pcall(function()
        local players = getOnlinePlayers()
        if players then onlineNow = players:size() end
    end)

    return string.format(
        '{"safehouses":%s,"totalPlayers":%d,"activePlayersLast48h":%d,"onlineNow":%d}',
        safehouses and tostring(safehouses) or "null", totalPlayers, activeLast48h, onlineNow
    )
end

-- ------------------------------------------------------------
-- Document assembly
-- ------------------------------------------------------------

local function buildCategoryJSON(category)
    local sorted = RankingZ.Server.buildRanking(category)
    local limit = math.min(#sorted, RankingZ.EXPORT_MAX_ROWS or 200)

    local rowsJSON = {}
    for i = 1, limit do
        local entry = sorted[i]
        local value = RankingZ.Server.scoreValue(category, entry.value)
        local steamId = steamIdFromIdentity(entry.identity)
        table.insert(rowsJSON, string.format(
            '{"pos":%d,"name":%s,"steamId":%s,"value":%d}',
            i, jsonString(entry.username), steamId and jsonString(steamId) or "null", value
        ))
    end

    return string.format(
        '{"id":%s,"kind":%s,"total":%d,"rows":[%s]}',
        jsonString(category.id), jsonString(category.kind or "int"), #sorted, table.concat(rowsJSON, ",")
    )
end

local function buildDocumentJSON()
    local categoryIds = RankingZ.Server.getAvailableCategoryIds()

    local categoriesJSON = {}
    for _, id in ipairs(categoryIds) do
        local category = RankingZ.getCategoryById(id)
        if category then
            table.insert(categoriesJSON, jsonString(id) .. ":" .. buildCategoryJSON(category))
        end
    end

    return string.format(
        '{\n  "schema": %s,\n  "generatedAtEpoch": %d,\n  "generatedAt": %s,\n  "summary": %s,\n  "categories": {\n    %s\n  }\n}\n',
        jsonString(RankingZ.Export.SCHEMA_ID),
        os.time(),
        jsonString(os.date("!%Y-%m-%dT%H:%M:%SZ")),
        buildSummaryJSON(),
        table.concat(categoriesJSON, ",\n    ")
    )
end

-- ------------------------------------------------------------
-- Disk write
-- ------------------------------------------------------------

function RankingZ.Export.writeNow()
    if RankingZ.EXPORT_ENABLED ~= true then return false end
    if not RankingZ.Server or not RankingZ.Server.buildRanking then return false end

    local ok, jsonOrErr = pcall(buildDocumentJSON)
    if not ok then
        print("[RankingZ] ERRO ao montar export: " .. tostring(jsonOrErr))
        return false
    end

    local okWriter, writer = pcall(getFileWriter, RankingZ.Export.PATH, true, false)
    if not okWriter then
        -- pcall caught a real Lua error: `writer` holds the message, so this
        -- print is already informative.
        print("[RankingZ] ERRO ao abrir arquivo de export (" .. tostring(RankingZ.Export.PATH) .. "): " .. tostring(writer))
        return false
    end
    if not writer then
        -- getFileWriter ran without throwing but simply returned nil - a
        -- DIFFERENT failure mode from the one above, and one that used to log
        -- as a bare "nil" with no clue why. Naming the likely causes here
        -- matters: this file/save-path mystery is exactly what took real
        -- debugging effort earlier in this project.
        print("[RankingZ] ERRO ao abrir arquivo de export (" .. tostring(RankingZ.Export.PATH) .. "): getFileWriter retornou nil (permissao de disco, caminho invalido ou disco cheio - nenhuma excecao Lua foi lancada).")
        return false
    end

    local okWrite, writeErr = pcall(function() writer:write(jsonOrErr) end)
    writer:close()
    if not okWrite then
        print("[RankingZ] ERRO ao escrever export: " .. tostring(writeErr))
        return false
    end

    return true
end

addEventHandler("EveryTenMinutes", RankingZ.Export.writeNow)

-- Writes once on boot so the file exists (and is fresh) immediately, instead
-- of the site's first read of a session finding a file up to ten minutes old
-- or missing entirely on a brand new server.
addEventHandler("OnServerStarted", RankingZ.Export.writeNow)

print("[RankingZ] RankingZ_Export.lua carregado.")

-- ============================================================
-- Schema (rankingz.export.v1)
-- ============================================================
--[[
{
  "schema": "rankingz.export.v1",
  "generatedAtEpoch": 1755000000,          -- os.time(), UTC seconds
  "generatedAt": "2026-08-30T18:42:00Z",   -- same instant, ISO 8601
  "summary": {
    "safehouses": 14,                      -- SafeHouse.getSafehouseList():size(); null if that call failed
    "totalPlayers": 87,                    -- distinct players RankingZ has ever seen SINCE IT WAS INSTALLED (not full server history)
    "activePlayersLast48h": 12,            -- of those, how many the stats batch saw online in the last 48 real hours
    "onlineNow": 3
  },
  "categories": {
    "geral":   { "id": "geral",   "kind": "score", "total": 42, "rows": [ {"pos":1,"name":"Refugio Z","steamId":"7656119...","value":843}, ... ] },
    "fama":    { "id": "fama",    "kind": "int",   "total": 42, "rows": [ ... ] },
    "missoes": { "id": "missoes", "kind": "int",   "total": 42, "rows": [ ... ] },
    "kills":   { "id": "kills",   "kind": "int",   "total": 42, "rows": [ ... ] },
    "tempo":   { "id": "tempo",   "kind": "hours", "total": 42, "rows": [ ... ] }
  }
}

Notes for whoever writes the site-side reader:
  * "categories" only contains keys the server currently has data for. On a
    server without TheSurvivalTriade installed, "fama" and "missoes" are
    simply absent - do not assume all five keys exist.
  * "kind" tells you how to format "value" for display:
      "score" -> already a 0-1000 rating (see the in-game tooltip on the Top
                 Jogadores tab for the exact formula)
      "int"   -> a plain count (fama points, missions, zombie kills)
      "hours" -> a plain integer number of hours
  * "rows" is capped at RankingZ.EXPORT_MAX_ROWS (200 by default) per
    category, ordered highest first. "total" is the true player count in that
    category even when it exceeds the cap.
  * "steamId" is null for a player identified by username only (no Steam id
    resolved for them, e.g. a non-Steam server).
  * "summary.totalPlayers" is NOT the server's all-time player count - PZ does
    not expose an all-time account list to mods. It only counts players seen
    since this mod was installed, same limitation as every other stat here.
  * "summary.safehouses" can be null (not 0) if the SafeHouse API call failed
    for any reason - treat null as "unknown", not as "zero safehouses".
  * The file is overwritten in place every ~10 minutes. There is no
    versioning/history in the file itself - if the site wants a time series,
    it needs to snapshot each read into its own storage (this is exactly what
    the site's existing aurora_snapshots/aurora_ranking_snapshots Supabase
    tables already do for the current mod, so the same pattern applies here).
]]
