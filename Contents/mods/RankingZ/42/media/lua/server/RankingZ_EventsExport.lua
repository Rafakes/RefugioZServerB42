-- ============================================================
-- RankingZ_EventsExport.lua - JSON snapshot of the REFZ07_EVE event calendar
-- Mod: Ranking Z | Build 42
--
-- The site (refugioz) already reads RankingZ_Data/ over SFTP; this puts the
-- in-game "Eventos do Refugio Z" calendar there too, so the home page can
-- show the same events the players see in game.
--
-- Source: the REFZ07_EVE global table (soft dependency, no require=):
--   REFZ07_EVE.Events          - events from REFZ07_EVE.ini
--   REFZ07_EVE.ExternalEvents  - events other mods publish at runtime
--                                (TheSurvivalTriade: Desafio/Pesca/Entrega
--                                Global), keyed by id.
-- Without REFZ07_EVE the file is still written, with an empty list, so the
-- site can tell "no events" apart from "export missing".
--
-- File: getFileWriter("RankingZ_Data/rankingz_events.json"). Since B42.23
-- that lands in Zomboid/mod_storage/rankingz/RankingZ_Data/ (before it was
-- Zomboid/Lua/RankingZ_Data/).
--
-- Cadence: the document is rebuilt every in-game minute but only written
-- when it changed (plus once on OnServerStarted and every ten minutes as a
-- heartbeat), so a TsT challenge being scheduled reaches the site quickly
-- without rewriting an identical file every minute.
-- ============================================================

if isClient() then return end

RankingZ = RankingZ or {}
RankingZ.EventsExport = {}

RankingZ.EventsExport.SCHEMA_ID = "rankingz.events.v1"
RankingZ.EventsExport.PATH = "RankingZ_Data/rankingz_events.json"

local jsonString = RankingZ.jsonString

local function addEventHandler(eventName, handler)
    local event = Events and Events[eventName] or nil
    if event and event.Add then
        event.Add(handler)
        return true
    end
    print("[RankingZ] AVISO: Events." .. eventName .. " indisponivel neste ambiente.")
    return false
end

-- Same rules as REFZ07_EVE's client (eventCategory in Client.lua), so the
-- site picks the same banner art the in-game calendar shows.
local CATEGORY_ALIASES = { kills = "zumbis", zombies = "zumbis", fishing = "pesca", delivery = "entrega", bandidos = "npc", npchunt = "npc" }

local function eventCategory(event)
    local cat = event.category and string.lower(tostring(event.category)) or nil
    if cat and cat ~= "" then return CATEGORY_ALIASES[cat] or cat end
    local text = string.upper(tostring(event.title or "") .. " " .. tostring(event.id or ""))
    if text:find("KILL") or text:find("ZUMBI") or text:find("ABATE") or text:find("HORDA") then return "zumbis" end
    if text:find("BANDID") or text:find("CACADA") or text:find("NPC") then return "npc" end
    if text:find("PESCA") then return "pesca" end
    if text:find("ENTREGA") or text:find("SUPRIMENTO") then return "entrega" end
    if text:find("XP") then return "xp" end
    return (event.kind == "aviso") and "aviso" or "evento"
end

-- REFZ07_EVE reads startsAt/endsAt as the server machine's local clock; its
-- own parser turns that into a real epoch, which is what the site should use
-- (the +HH:MM suffix in the .ini is informational only, see Shared.lua).
local function parseEpoch(value)
    local eve = REFZ07_EVE
    if eve and eve.parseIso8601 then
        local ok, epoch = pcall(eve.parseIso8601, value)
        if ok then return epoch end
    end
    return nil
end

local function strOrNull(value)
    if value == nil or value == "" then return "null" end
    return jsonString(value)
end

local function numOrNull(value)
    if type(value) ~= "number" then return "null" end
    return string.format("%d", value)
end

local function collectEvents()
    local eve = REFZ07_EVE
    local list = {}
    if type(eve) ~= "table" then return list end

    for _, event in ipairs(eve.Events or {}) do
        if type(event) == "table" then list[#list + 1] = { event = event, source = "config" } end
    end
    for _, event in pairs(eve.ExternalEvents or {}) do
        if type(event) == "table" then
            list[#list + 1] = { event = event, source = tostring(event.owner or "external") }
        end
    end

    -- pairs() order is not stable; sort so an unchanged calendar produces a
    -- byte-identical document (the change check below relies on it).
    table.sort(list, function(a, b)
        local sa = parseEpoch(a.event.startsAt) or 0
        local sb = parseEpoch(b.event.startsAt) or 0
        if sa ~= sb then return sa < sb end
        return tostring(a.event.id or "") < tostring(b.event.id or "")
    end)
    return list
end

local function buildEventsJSON()
    local items = {}
    for _, entry in ipairs(collectEvents()) do
        local event = entry.event
        local startsAtEpoch = parseEpoch(event.startsAt)
        if startsAtEpoch then
            local endsAtEpoch = parseEpoch(event.endsAt)
            items[#items + 1] = string.format(
                '    {"id": %s, "kind": %s, "category": %s, "title": %s, "description": %s, ' ..
                '"location": %s, "banner": %s, "startsAt": %s, "endsAt": %s, ' ..
                '"startsAtEpoch": %s, "endsAtEpoch": %s, "source": %s}',
                jsonString(event.id or ""),
                jsonString(event.kind == "aviso" and "aviso" or "evento"),
                jsonString(eventCategory(event)),
                jsonString(event.title or ""),
                jsonString(event.description or ""),
                strOrNull(event.location),
                strOrNull(event.banner),
                strOrNull(event.startsAt),
                strOrNull(event.endsAt),
                numOrNull(startsAtEpoch),
                numOrNull(endsAtEpoch),
                jsonString(entry.source)
            )
        end
    end

    local body = #items > 0 and ("\n" .. table.concat(items, ",\n") .. "\n  ") or ""
    return string.format(
        '{\n' ..
        '  "schema": %s,\n' ..
        '  "calendarAvailable": %s,\n' ..
        '  "events": [%s]\n' ..
        '}\n',
        jsonString(RankingZ.EventsExport.SCHEMA_ID),
        tostring(type(REFZ07_EVE) == "table"),
        body
    )
end

-- generatedAt goes in a separate header line so it does not defeat the
-- "only write when the events changed" check.
local lastWrittenBody = nil

local function writeDocument(body)
    local document = body:gsub("^{\n", string.format(
        '{\n  "generatedAtEpoch": %d,\n  "generatedAt": %s,\n',
        os.time(), jsonString(os.date("!%Y-%m-%dT%H:%M:%SZ"))
    ), 1)

    local okWriter, writer = pcall(getFileWriter, RankingZ.EventsExport.PATH, true, false)
    if not okWriter or not writer then
        print("[RankingZ] ERRO ao abrir arquivo de export de eventos (" .. tostring(RankingZ.EventsExport.PATH) .. "): " .. tostring(writer))
        return false
    end

    local okWrite, writeErr = pcall(function() writer:write(document) end)
    writer:close()
    if not okWrite then
        print("[RankingZ] ERRO ao escrever export de eventos: " .. tostring(writeErr))
        return false
    end

    lastWrittenBody = body
    return true
end

function RankingZ.EventsExport.writeNow()
    if RankingZ.EXPORT_ENABLED ~= true then return false end
    local ok, bodyOrErr = pcall(buildEventsJSON)
    if not ok then
        print("[RankingZ] ERRO ao montar export de eventos: " .. tostring(bodyOrErr))
        return false
    end
    return writeDocument(bodyOrErr)
end

local function writeIfChanged()
    if RankingZ.EXPORT_ENABLED ~= true then return end
    local ok, bodyOrErr = pcall(buildEventsJSON)
    if ok and bodyOrErr ~= lastWrittenBody then writeDocument(bodyOrErr) end
end

addEventHandler("EveryOneMinute", writeIfChanged)
addEventHandler("EveryTenMinutes", RankingZ.EventsExport.writeNow)
addEventHandler("OnServerStarted", RankingZ.EventsExport.writeNow)

print("[RankingZ] RankingZ_EventsExport.lua carregado.")

-- ============================================================
-- Schema (rankingz.events.v1)
-- ============================================================
--[[
{
  "generatedAtEpoch": 1766170000,
  "generatedAt": "2026-12-19T18:00:00Z",
  "schema": "rankingz.events.v1",
  "calendarAvailable": true,     -- false when REFZ07_EVE is not loaded
  "events": [
    {
      "id": "tst_weekend_2026-12-18",
      "kind": "evento",          -- evento | aviso
      "category": "zumbis",      -- banner art: zumbis | pesca | entrega | npc | xp | aviso | evento
      "title": "PREMIO: DESAFIO GLOBAL",
      "description": "...",
      "location": "TODO O MAPA", -- or null
      "banner": null,            -- explicit banner file from the .ini, or null
      "startsAt": "2026-12-18T00:00:00",
      "endsAt": "2026-12-20T23:59:00",       -- or null (single moment)
      "startsAtEpoch": 1766016000,           -- real epoch, server local clock applied
      "endsAtEpoch": 1766275140,             -- or null
      "source": "config"         -- config (REFZ07_EVE.ini) | owner tag of the mod that published it (tst_weekend, ...)
    }
  ]
}
]]
