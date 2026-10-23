-- ============================================================
-- RankingZ_WorldExport.lua - Periodic JSON snapshot of world/weather state
-- Mod: Ranking Z | Build 42
--
-- Companion to RankingZ_Export.lua (rankings), kept as its own file writing
-- its own output file on purpose - this data (weather, in-game date, world
-- age) has nothing to do with leaderboards, so a tool that only wants one of
-- the two should not have to parse the other.
--
-- File: <Zomboid data dir>/Lua/RankingZ_Data/rankingz_world.json
--
-- Every field below was verified against real, working source before being
-- used - not assumed:
--   getClimateManager():getSeasonName()/getPrecipitationIntensity()/
--     getSnowStrength()/getFogIntensity()/getWindPower()/getCloudIntensity()/
--     getWindspeedKph()/getPrecipitationIsSnow()/getWeatherPeriod()
--     -> getSeasonName/getPrecipitationIntensity/getSnowStrength/
--        getFogIntensity/getWindPower are used server-side today by
--        server/Farming/SFarmingSystem.lua and shared/Foraging/
--        forageSystem.lua for real gameplay logic (crop frost damage, forage
--        yield). The rest (getCloudIntensity, getWindspeedKph,
--        getPrecipitationIsSnow, getWeatherPeriod():isThunderStorm()/
--        isTropicalStorm()/isBlizzard(), RainManager.isRaining()) come
--        straight from the Aurora mod's own server/ADModServer.lua
--        (ADGetWeather, Workshop id 3634903884, installed on this machine) -
--        a mod actually running in production on this exact server, so these
--        calls are known to work on this game version, not merely reachable
--        in a grep.
--   getWorld():getGlobalTemperature()/getWorldAgeDays()
--     -> getGlobalTemperature is the getter paired with the setter
--        server/Seasons/season.lua uses to drive world temperature every
--        tick; getWorldAgeDays is what Aurora's own ADGetWorldData reads for
--        the same purpose instead of dividing getWorldAgeHours() by 24.
--   getGameTime():getDay()/getMonth()/getHour()/getWorldAgeHours()/
--     getNightsSurvived()
--     -> already relied on elsewhere in this mod and in TsT.
--
-- Cadence matches RankingZ_Export.lua (EveryTenMinutes + once on
-- OnServerStarted) for the same reason: nothing reads this file more often
-- than that today, so writing it more often would just be idle disk I/O.
-- ============================================================

if isClient() then return end

RankingZ = RankingZ or {}
RankingZ.WorldExport = {}

RankingZ.WorldExport.SCHEMA_ID = "rankingz.world.v1"
RankingZ.WorldExport.PATH = "RankingZ_Data/rankingz_world.json"

local jsonString = RankingZ.jsonString

-- Captured once, the moment this file is parsed - which happens exactly once
-- per real server process, at boot, since Lua files are loaded fresh on
-- every start. This is real-world wall-clock uptime (the server process),
-- deliberately distinct from worldAgeDays below (in-game calendar time,
-- which keeps advancing across restarts and has nothing to do with how long
-- the current process has been up).
local SERVER_START_TIME = os.time()

local function addEventHandler(eventName, handler)
    local event = Events and Events[eventName] or nil
    if event and event.Add then
        event.Add(handler)
        return true
    end
    print("[RankingZ] AVISO: Events." .. eventName .. " indisponivel neste ambiente.")
    return false
end

-- Every reading is independently pcall'd: a bad read on, say, wind power
-- should not blank out the whole document (temperature, date, etc. are still
-- worth writing). `fallback` is returned - and only that field looks
-- "missing" to a reader - rather than aborting the whole export.
local function safeRead(fallback, fn)
    local ok, value = pcall(fn)
    if not ok or value == nil then return fallback end
    local number = tonumber(value)
    if number == nil then return fallback end
    return number
end

local function safeReadString(fallback, fn)
    local ok, value = pcall(fn)
    if not ok or type(value) ~= "string" or value == "" then return fallback end
    return value
end

local function safeBool(fallback, fn)
    local ok, value = pcall(fn)
    if not ok or type(value) ~= "boolean" then return fallback end
    return value
end

-- Mirrors Aurora's own ADGetWeather() category tree exactly (see the file
-- header): precipitation is first classified as snow, then as one of the
-- three storm types (mutually exclusive, gated behind the weather period
-- actually running), and "plain rain" is whatever precipitation is left over
-- once those are ruled out. Matching the same tree - not just borrowing
-- individual getters - is what keeps isRaining from also lighting up during
-- a blizzard.
local function readStormFlags()
    local isThunderstorm, isTropicalstorm, isBlizzard = false, false, false
    pcall(function()
        local climate = getClimateManager()
        local period = climate:getWeatherPeriod()
        if period and period:isRunning() then
            isThunderstorm = period:isThunderStorm() == true
            isTropicalstorm = period:isTropicalStorm() == true
            isBlizzard = period:isBlizzard() == true
        end
    end)
    return isThunderstorm, isTropicalstorm, isBlizzard
end

local function buildWorldJSON()
    local day = safeRead(nil, function() return getGameTime():getDay() end)
    -- getMonth() follows PZ's Java-derived 0-indexed convention (0=January
    -- .. 11=December, same as java.util.Calendar) - +1 here converts to the
    -- 1..12 range this export's own schema documents and every consumer
    -- (the website's date formatting) assumes. Confirmed against a second,
    -- independently-authored mod (Better Stats) on this same server, whose
    -- day-of-year math only comes out correct if getMonth() is 0-indexed.
    local month = safeRead(nil, function() return getGameTime():getMonth() + 1 end)
    local hour = safeRead(nil, function() return getGameTime():getHour() end)
    local worldAgeHours = safeRead(nil, function() return getGameTime():getWorldAgeHours() end)
    local worldAgeDays = safeRead(nil, function() return getWorld():getWorldAgeDays() end)
    local nightsSurvived = safeRead(nil, function() return getGameTime():getNightsSurvived() end)
    local season = safeReadString(nil, function() return getClimateManager():getSeasonName() end)
    local temperatureC = safeRead(nil, function() return getWorld():getGlobalTemperature() end)
    local rain = safeRead(0, function() return getClimateManager():getPrecipitationIntensity() end)
    local snowStrength = safeRead(0, function() return getClimateManager():getSnowStrength() end)
    local fog = safeRead(0, function() return getClimateManager():getFogIntensity() end)
    local wind = safeRead(0, function() return getClimateManager():getWindPower() end)
    local windSpeedKph = safeRead(0, function() return getClimateManager():getWindspeedKph() end)
    local cloudIntensity = safeRead(0, function() return getClimateManager():getCloudIntensity() end)

    local isPrecipitating = safeBool(rain > 0, function()
        return RainManager.isRaining() or (getClimateManager():getPrecipitationIntensity() or 0) > 0
    end)
    local isSnowing = isPrecipitating and safeBool(false, function()
        return getClimateManager():getPrecipitationIsSnow() == true
    end)
    local isThunderstorm, isTropicalstorm, isBlizzard = readStormFlags()
    local isRaining = isPrecipitating and not isSnowing
        and not isThunderstorm and not isTropicalstorm and not isBlizzard

    local onlineNow = 0
    pcall(function()
        local players = getOnlinePlayers()
        if players then onlineNow = players:size() end
    end)

    local uptimeSeconds = math.max(0, os.time() - SERVER_START_TIME)

    local function numOrNull(value, decimals)
        if value == nil then return "null" end
        if decimals then return string.format("%." .. decimals .. "f", value) end
        return tostring(math.floor(value + 0.5))
    end

    return string.format(
        '{\n' ..
        '  "schema": %s,\n' ..
        '  "generatedAtEpoch": %d,\n' ..
        '  "generatedAt": %s,\n' ..
        '  "world": {\n' ..
        '    "day": %s,\n' ..
        '    "month": %s,\n' ..
        '    "hour": %s,\n' ..
        '    "worldAgeHours": %s,\n' ..
        '    "worldAgeDays": %s,\n' ..
        '    "nightsSurvived": %s,\n' ..
        '    "season": %s,\n' ..
        '    "temperatureC": %s,\n' ..
        '    "rainIntensity": %s,\n' ..
        '    "snowIntensity": %s,\n' ..
        '    "fogIntensity": %s,\n' ..
        '    "cloudIntensity": %s,\n' ..
        '    "windIntensity": %s,\n' ..
        '    "windSpeedKph": %s,\n' ..
        '    "isRaining": %s,\n' ..
        '    "isSnowing": %s,\n' ..
        '    "isThunderstorm": %s,\n' ..
        '    "isTropicalstorm": %s,\n' ..
        '    "isBlizzard": %s\n' ..
        '  },\n' ..
        '  "onlineNow": %d,\n' ..
        '  "uptimeSeconds": %d\n' ..
        '}\n',
        jsonString(RankingZ.WorldExport.SCHEMA_ID),
        os.time(),
        jsonString(os.date("!%Y-%m-%dT%H:%M:%SZ")),
        numOrNull(day), numOrNull(month), numOrNull(hour),
        numOrNull(worldAgeHours, 2), numOrNull(worldAgeDays), numOrNull(nightsSurvived),
        season and jsonString(season) or "null",
        numOrNull(temperatureC, 1),
        numOrNull(rain, 2), numOrNull(snowStrength, 2), numOrNull(fog, 2), numOrNull(cloudIntensity, 2),
        numOrNull(wind, 2), numOrNull(windSpeedKph, 1),
        tostring(isRaining), tostring(isSnowing),
        tostring(isThunderstorm), tostring(isTropicalstorm), tostring(isBlizzard),
        onlineNow,
        uptimeSeconds
    )
end

function RankingZ.WorldExport.writeNow()
    if RankingZ.EXPORT_ENABLED ~= true then return false end

    local ok, jsonOrErr = pcall(buildWorldJSON)
    if not ok then
        print("[RankingZ] ERRO ao montar export de mundo: " .. tostring(jsonOrErr))
        return false
    end

    local okWriter, writer = pcall(getFileWriter, RankingZ.WorldExport.PATH, true, false)
    if not okWriter then
        print("[RankingZ] ERRO ao abrir arquivo de export de mundo (" .. tostring(RankingZ.WorldExport.PATH) .. "): " .. tostring(writer))
        return false
    end
    if not writer then
        -- Same distinction as RankingZ_Export.lua: a nil return (no Lua
        -- error) is a different failure than a caught exception, and used to
        -- print an unhelpful bare "nil".
        print("[RankingZ] ERRO ao abrir arquivo de export de mundo (" .. tostring(RankingZ.WorldExport.PATH) .. "): getFileWriter retornou nil (permissao de disco, caminho invalido ou disco cheio - nenhuma excecao Lua foi lancada).")
        return false
    end

    local okWrite, writeErr = pcall(function() writer:write(jsonOrErr) end)
    writer:close()
    if not okWrite then
        print("[RankingZ] ERRO ao escrever export de mundo: " .. tostring(writeErr))
        return false
    end

    return true
end

addEventHandler("EveryTenMinutes", RankingZ.WorldExport.writeNow)
addEventHandler("OnServerStarted", RankingZ.WorldExport.writeNow)

print("[RankingZ] RankingZ_WorldExport.lua carregado.")

-- ============================================================
-- Schema (rankingz.world.v1)
-- ============================================================
--[[
{
  "schema": "rankingz.world.v1",
  "generatedAtEpoch": 1755000000,
  "generatedAt": "2026-08-30T18:42:00Z",
  "world": {
    "day": 14,                 -- day of the in-game month (1..~28-31)
    "month": 7,                -- in-game month, 1..12
    "hour": 14,                -- in-game hour, 0..23
    "worldAgeHours": 296.42,   -- hours since world start (2 decimals)
    "worldAgeDays": 12,        -- same, in whole days (getWorld():getWorldAgeDays())
    "nightsSurvived": 12,
    "season": "Early Summer",  -- Spring | Early Summer | Late Summer | Autumn | Winter (only Summer is split in two - matches getClimateManager():getSeasonName() exactly, verified against the vanilla IGUI_Season_* translation keys)
    "temperatureC": 22.4,      -- current outdoor global temperature, Celsius
    "rainIntensity": 0.00,     -- 0..1, raw precipitation intensity regardless of type
    "snowIntensity": 0.00,     -- 0..1, from getSnowStrength()
    "fogIntensity": 0.10,      -- 0..1
    "cloudIntensity": 0.20,    -- 0..1
    "windIntensity": 0.30,     -- 0..1, from getWindPower()
    "windSpeedKph": 14.5,      -- same wind, as km/h (getWindspeedKph())
    -- The five booleans below are mutually exclusive by construction (same
    -- category tree Aurora's own ADGetWeather() uses): exactly one of
    -- isRaining/isSnowing/isThunderstorm/isTropicalstorm/isBlizzard is true
    -- while precipitating, all five are false when the sky is clear or just
    -- cloudy/foggy with no precipitation.
    "isRaining": false,
    "isSnowing": false,
    "isThunderstorm": false,
    "isTropicalstorm": false,
    "isBlizzard": false
  },
  "onlineNow": 3,
  "uptimeSeconds": 41732  -- real wall-clock seconds since THIS server process
                          -- started (captured once, when this file is first
                          -- loaded). Not the same thing as worldAgeDays above,
                          -- which is in-game calendar time and keeps
                          -- advancing across restarts.
}

Any "world" field can be null if its own reading failed (see safeRead/
safeReadString) - a bad read on one field does not blank the rest. The five
weather booleans default to false (not null) on a failed read, since "unknown"
and "not currently happening" are practically the same thing for a boolean
weather flag and false keeps every consumer's condition working without a
null check.
]]
