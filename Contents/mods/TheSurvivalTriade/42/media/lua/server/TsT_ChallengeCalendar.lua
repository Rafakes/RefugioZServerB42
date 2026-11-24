-- ============================================================
-- TsT_ChallengeCalendar.lua - schedule + calendar bridge for the global
-- challenges (Desafio Global / Pesca Global / Entrega Global)
-- Mod: The Survival Triade | Build 42
--
-- Shared by the three standalone challenge modules, which call into it from
-- their own once-a-minute tick:
--   * SCHEDULE: each challenge can carry a start date/time ("AAAA-MM-DD HH:MM",
--     server clock). When it arrives the challenge starts by itself.
--   * CALENDAR: every challenge that is scheduled, running or recently closed
--     is published to the REFZ07_EVE calendar through
--     REFZ07_EVE.setExternalEvent (soft dependency: without that mod this file
--     only does the scheduling). The calendar entry spans start..start+limit
--     when the challenge has a time limit.
-- Times use os.time()/os.date() (the machine clock), the same clock the
-- REFZ07_EVE calendar reads its dates with.
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.ChallengeCalendar = TsT.ChallengeCalendar or {}
local CC = TsT.ChallengeCalendar

local published = {}   -- typeId -> { [calendar id] = signature }

local CALENDAR_LOCATION = "TODO O MAPA"

-- Category the REFZ07_EVE calendar uses to pick the event's banner art.
local CALENDAR_CATEGORY = { weekend = "zumbis", fishing = "pesca", delivery = "entrega", npchunt = "npc" }

--- "AAAA-MM-DD HH:MM" (or with "T") -> epoch. Empty text -> nil, nil (no schedule).
--- Bad or past input -> nil, error message.
function CC.parseSchedule(text)
    text = tostring(text or ""):match("^%s*(.-)%s*$") or ""
    if text == "" then return nil, nil end
    local y, mo, d, h, mi = text:match("^(%d%d%d%d)-(%d%d)-(%d%d)[ T](%d%d):(%d%d)$")
    if not y then
        return nil, "Data invalida. Use AAAA-MM-DD HH:MM (ex.: 2026-12-05 18:00)."
    end
    mo, d, h, mi = tonumber(mo), tonumber(d), tonumber(h), tonumber(mi)
    if mo < 1 or mo > 12 or d < 1 or d > 31 or h > 23 or mi > 59 then
        return nil, "Data invalida. Use AAAA-MM-DD HH:MM (ex.: 2026-12-05 18:00)."
    end
    local ok, epoch = pcall(os.time, { year = tonumber(y), month = mo, day = d, hour = h, min = mi, sec = 0 })
    if not ok or not epoch then return nil, "Data invalida." end
    if epoch <= os.time() then return nil, "A data programada ja passou." end
    return epoch, nil
end

function CC.formatSchedule(epoch)
    epoch = tonumber(epoch)
    if not epoch then return "" end
    local ok, text = pcall(os.date, "%Y-%m-%d %H:%M", epoch)
    return ok and text or ""
end

local function isoOf(epoch)
    local ok, text = pcall(os.date, "%Y-%m-%dT%H:%M:%S", epoch)
    return ok and text or nil
end

-- How far ahead a recurring challenge is listed on the calendar.
local RECURRENCE_HORIZON_DAYS = 35
local RECURRENCE_MAX_ENTRIES = 6

local function repeatSeconds(cfg)
    local days = math.floor(tonumber(cfg and cfg.repeatDays) or 0)
    if days <= 0 then return nil end
    return days * 86400
end

local function calendarEntry(typeId, cfg, startEpoch, endEpoch)
    local startIso = isoOf(startEpoch)
    if not startIso then return nil end
    return {
        id = "tst_" .. typeId .. "_" .. tostring(startEpoch),
        kind = "evento",
        title = tostring(cfg.title or "Desafio Global"),
        description = tostring(cfg.description or ""),
        startsAt = startIso,
        endsAt = endEpoch and isoOf(endEpoch) or nil,
        location = CALENDAR_LOCATION,
        category = CALENDAR_CATEGORY[typeId] or "evento",
    }
end

-- Everything the calendar should show for this challenge right now: the cycle
-- that is running (or just closed) plus every upcoming scheduled occurrence -
-- one for a one-off schedule, several for a recurring one.
local function buildCalendarEvents(typeId, state)
    local cfg = state.config or {}
    local hours = tonumber(cfg.timeLimitHours) or 0
    local duration = hours > 0 and math.floor(hours * 3600) or nil
    local list = {}

    if state.active and state.startedWall then
        list[#list + 1] = calendarEntry(typeId, cfg, state.startedWall, duration and (state.startedWall + duration) or nil)
    elseif state.startedWall and state.closedWall then
        list[#list + 1] = calendarEntry(typeId, cfg, state.startedWall, state.closedWall)
    end

    local at = tonumber(cfg.scheduledAt)
    if at then
        local step = repeatSeconds(cfg)
        local horizon = os.time() + RECURRENCE_HORIZON_DAYS * 86400
        local nextAt = at
        repeat
            list[#list + 1] = calendarEntry(typeId, cfg, nextAt, duration and (nextAt + duration) or nil)
            if not step then break end
            nextAt = nextAt + step
        until nextAt > horizon or #list >= RECURRENCE_MAX_ENTRIES
    end
    return list
end

local function signatureOf(event)
    return table.concat({ event.id, event.title, event.description, event.startsAt, tostring(event.endsAt) }, "|")
end

local function publish(typeId, state)
    local api = REFZ07_EVE
    if not (api and api.setExternalEvent and api.clearExternalEvent) then return end

    local wanted = {}
    for _, event in ipairs(buildCalendarEvents(typeId, state)) do
        if event then wanted[event.id] = { event = event, sig = signatureOf(event) } end
    end
    local last = published[typeId] or {}

    local changed = false
    for id, sig in pairs(last) do
        if not wanted[id] or wanted[id].sig ~= sig then changed = true break end
    end
    if not changed then
        for id in pairs(wanted) do
            if not last[id] then changed = true break end
        end
    end
    if not changed then return end

    -- One push to the players when the newer API exists; otherwise one per entry.
    if api.replaceExternalEvents then
        local events = {}
        for _, w in pairs(wanted) do events[#events + 1] = w.event end
        api.replaceExternalEvents("tst_" .. typeId, events)
    else
        for id in pairs(last) do
            if not wanted[id] then api.clearExternalEvent(id) end
        end
        for id, w in pairs(wanted) do
            if not last[id] or last[id] ~= w.sig then api.setExternalEvent(w.event) end
        end
    end
    local now = {}
    for id, w in pairs(wanted) do now[id] = w.sig end
    published[typeId] = now
end

--- Called from each challenge's minute tick. Starts the challenge when its
--- scheduled time arrives (and, for a recurring one, moves the schedule to the
--- next occurrence), then keeps the calendar in sync.
--- startFn is the challenge's own startCycle.
function CC.tick(typeId, state, startFn)
    local cfg = state.config
    local at = cfg and tonumber(cfg.scheduledAt)
    local now = os.time()
    if at and now >= at then
        local step = repeatSeconds(cfg)
        if step then
            local nextAt = at
            while nextAt <= now do nextAt = nextAt + step end
            cfg.scheduledAt = nextAt
            cfg.scheduledStart = CC.formatSchedule(nextAt)
        else
            cfg.scheduledAt = nil
            cfg.scheduledStart = nil
        end
        if state.active then
            print("[TsT-Calendar] " .. typeId .. ": horario programado chegou, mas o evento ja esta em andamento - ocorrencia pulada.")
        else
            print("[TsT-Calendar] " .. typeId .. ": iniciando evento programado" .. (step and (" (proxima: " .. tostring(cfg.scheduledStart) .. ")") or "") .. ".")
            startFn()
        end
    end
    local ok, err = pcall(publish, typeId, state)
    if not ok then print("[TsT-Calendar] ERRO ao publicar " .. typeId .. " no calendario: " .. tostring(err)) end
end

--- Sanitized "repetir a cada N dias" (0 = nao repete, max. 60).
function CC.parseRepeatDays(value)
    local days = math.floor(tonumber(value) or 0)
    if days < 0 then days = 0 end
    if days > 60 then days = 60 end
    return days
end

print("[TsT] TsT_ChallengeCalendar.lua carregado.")
