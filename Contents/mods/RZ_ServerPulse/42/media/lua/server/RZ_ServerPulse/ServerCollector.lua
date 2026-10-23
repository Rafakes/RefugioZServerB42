if not isServer() then
    return
end

require "RZ_ServerPulse/Net"

if _G.__RZ_ServerPulse_ServerLoaded then
    return
end
_G.__RZ_ServerPulse_ServerLoaded = true

local Pulse = RZ_ServerPulse
local Net = Pulse.Net
local Const = Pulse.Const

local State = {
    tickBuckets = {},
    commandBuckets = {},
    outboundBuckets = {},
    minuteBuckets = {},
    alerts = {},
    incidents = {},
    alertGate = {},
    requestGate = {},
    lastTickMs = 0,
    lastOnlineSec = -1,
    lastOnlineCount = 0,
    payloadWeightSamples = {},
    pendingAlertLogs = {},
    profiler = {
        installed = false,
        hookedEvents = 0,
        callbacks = {},
        wrapperByOriginal = setmetatable({}, { __mode = "k" }),
        originalByWrapper = setmetatable({}, { __mode = "k" }),
        logGate = {},
        pendingLogs = {},
    },
}

local captureIncident

local function nowMs()
    if getTimestampMs then
        local ok, value = pcall(getTimestampMs)
        if ok and type(value) == "number" then
            return math.floor(value)
        end
    end
    return math.floor(((os.time and os.time()) or 0) * 1000)
end

local function nowSec()
    return math.floor(nowMs() / 1000)
end

local function nowMinute(sec)
    return math.floor((sec or nowSec()) / 60)
end

local function clampCount(value)
    return math.max(0, math.floor(tonumber(value) or 0))
end

local function cleanText(value, maxLen)
    local text = tostring(value or "")
    text = text:gsub("[\r\n\t]", " ")
    if maxLen and #text > maxLen then
        return text:sub(1, maxLen - 3) .. "..."
    end
    return text
end

local pushAlert

local function deriveModFromSource(source)
    local mod = source:match("/mods/([^/]+)/") or source:match("mods/([^/]+)/")
    if not mod then
        mod = source:match("media/lua/[^/]+/([^/]+)/") or "Unknown"
    end
    return mod
end

-- Best-effort fallback when a callback's own definition site can't be
-- introspected (see profilerSource below): walk the live call stack looking
-- for the first frame that isn't ours. Kahlua resolves an active stack frame
-- far more reliably than it resolves an arbitrary function value, so this
-- usually lands on the mod file that actually called Events.<x>.Add(...).
local function callSiteSource()
    if not (debug and debug.getinfo) then return nil, nil end
    for level = 2, 8 do
        local ok, info = pcall(debug.getinfo, level, "Sl")
        if not ok or not info then break end
        local src = tostring(info.short_src or info.source or ""):gsub("^@", ""):gsub("\\", "/")
        if src ~= "" and src ~= "[C]" and not src:find("RZ_ServerPulse", 1, true) then
            return src, tonumber(info.currentline) or 0
        end
    end
    return nil, nil
end

local function profilerSource(callback)
    local source, line = "unknown", 0
    if debug and debug.getinfo then
        local ok, info = pcall(debug.getinfo, callback, "S")
        if ok and info then
            source = tostring(info.short_src or info.source or source):gsub("^@", ""):gsub("\\", "/")
            line = tonumber(info.linedefined) or 0
        end
    end
    if source == "unknown" then
        local callSrc, callLine = callSiteSource()
        if callSrc then
            source, line = callSrc, callLine
        end
    end
    local mod = deriveModFromSource(source)
    if source == "unknown" then
        -- Still nothing usable from either the function value or the call
        -- stack. Tag it with its function identity so distinct anonymous
        -- callbacks stay in separate rows instead of collapsing into one bucket.
        source = "unknown@" .. tostring(callback):gsub("^function: ", "")
    end
    return cleanText(source, 180), cleanText(mod, 48), line
end

local function profilerLog(row, elapsed, sec)
    local last = State.profiler.logGate[row.key] or 0
    if (sec - last) < (Const.ProfilerLogCooldownSeconds or 10) then return end
    State.profiler.logGate[row.key] = sec
    local queue = State.profiler.pendingLogs
    if #queue >= 100 then table.remove(queue, 1) end
    queue[#queue + 1] = string.format("[%d] event=%s mod=%s elapsed=%dms source=%s:%d\n",
        sec, row.event, row.mod, elapsed, row.source, row.line)
end

local function flushProfilerLogs()
    local queue = State.profiler.pendingLogs
    if #queue == 0 then return end
    local writer = getFileWriter and getFileWriter("RZ_ServerPulse_Profiler.log", true, true) or nil
    if writer then
        writer:write(table.concat(queue))
        writer:close()
        State.profiler.pendingLogs = {}
    end
end

local function queueAlertLog(sec, kind, severity, message)
    local queue = State.pendingAlertLogs
    if #queue >= 200 then table.remove(queue, 1) end
    queue[#queue + 1] = string.format("[%d] kind=%s severity=%s %s\n", sec, tostring(kind), tostring(severity), tostring(message))
end

local function flushAlertLogs()
    local queue = State.pendingAlertLogs
    if #queue == 0 then return end
    local writer = getFileWriter and getFileWriter("RZ_ServerPulse_Alerts.log", true, true) or nil
    if writer then
        writer:write(table.concat(queue))
        writer:close()
        State.pendingAlertLogs = {}
    end
end

local function recordProfile(row, elapsed, endMs)
    local sec = math.floor(endMs / 1000)
    row.samples = row.samples + 1
    row.totalMs = row.totalMs + elapsed
    row.lastMs = elapsed
    row.maxMs = math.max(row.maxMs, elapsed)
    local index = (sec % Const.RingSeconds) + 1
    local bucket = row.ring[index]
    if not bucket or bucket.sec ~= sec then
        bucket = { sec = sec, calls = 0, samples = 0, totalMs = 0, maxMs = 0 }
        row.ring[index] = bucket
    end
    bucket.samples = bucket.samples + 1
    bucket.totalMs = bucket.totalMs + elapsed
    bucket.maxMs = math.max(bucket.maxMs, elapsed)
    if elapsed >= (Const.ProfilerSlowMs or 10) then
        profilerLog(row, elapsed, sec)
        if elapsed >= (Const.ProfilerBadMs or 40) then
            pushAlert("callback-slow", "bad", row.mod .. " used " .. tostring(elapsed) .. " ms in " .. row.event, {
                key = row.key, source = row.source, line = row.line, elapsed = elapsed,
            })
        end
    end
end

local function installProfilerHooks()
    if not Const.ProfilerEnabled or State.profiler.installed then return end
    State.profiler.installed = true
    for _, eventName in ipairs(Const.ProfilerEvents or {}) do
        local event = Events and Events[eventName]
        if event and event.Add and type(event) == "table" then
            local originalAdd, originalRemove = event.Add, event.Remove
            local ok = pcall(function()
                event.Add = function(callback)
                    if type(callback) ~= "function" then return originalAdd(callback) end
                    local existing = State.profiler.wrapperByOriginal[callback]
                    if existing then return originalAdd(existing) end
                    local source, mod, line = profilerSource(callback)
                    if source:find("RZ_ServerPulse", 1, true) then return originalAdd(callback) end
                    local key = eventName .. "|" .. source .. ":" .. tostring(line)
                    local row = State.profiler.callbacks[key]
                    if not row then
                        row = { key = key, event = eventName, source = source, mod = mod, line = line,
                            calls = 0, samples = 0, totalMs = 0, maxMs = 0, lastMs = 0, ring = {} }
                        State.profiler.callbacks[key] = row
                    end
                    local sampleEvery = 1
                    if not (Const.ProfilerFullSampleEvents and Const.ProfilerFullSampleEvents[eventName]) then
                        sampleEvery = math.max(1, tonumber(Const.ProfilerSampleEvery) or 5)
                    end
                    local wrapper = function(...)
                        row.calls = row.calls + 1
                        if (row.calls % sampleEvery) ~= 0 then return callback(...) end
                        local started = nowMs()
                        callback(...)
                        local finished = nowMs()
                        recordProfile(row, math.max(0, finished - started), finished)
                    end
                    State.profiler.wrapperByOriginal[callback] = wrapper
                    State.profiler.originalByWrapper[wrapper] = callback
                    return originalAdd(wrapper)
                end
                if originalRemove then
                    event.Remove = function(callback)
                        return originalRemove(State.profiler.wrapperByOriginal[callback] or callback)
                    end
                end
            end)
            if ok then State.profiler.hookedEvents = State.profiler.hookedEvents + 1 end
        end
    end
    print("[RZ_ServerPulse] Callback profiler installed: " .. tostring(State.profiler.hookedEvents) .. " events; sample 1/" .. tostring(Const.ProfilerSampleEvery or 5))
end

local function collectProfileWindow(seconds)
    local now = nowSec()
    local rows = {}
    for _, row in pairs(State.profiler.callbacks) do
        local samples, totalMs, maxMs = 0, 0, 0
        for sec = now - seconds + 1, now do
            local b = row.ring[(sec % Const.RingSeconds) + 1]
            if b and b.sec == sec then
                samples = samples + b.samples
                totalMs = totalMs + b.totalMs
                maxMs = math.max(maxMs, b.maxMs)
            end
        end
        if samples > 0 then
            local sampleEvery = 1
            if not (Const.ProfilerFullSampleEvents and Const.ProfilerFullSampleEvents[row.event]) then
                sampleEvery = math.max(1, tonumber(Const.ProfilerSampleEvery) or 5)
            end
            rows[#rows + 1] = { key = row.key, event = row.event, mod = row.mod, source = row.source,
                line = row.line, calls = samples * sampleEvery, samples = samples, totalMs = totalMs,
                estimatedMs = math.floor(totalMs * sampleEvery),
                avgMs = math.floor((totalMs / samples) * 10 + 0.5) / 10, maxMs = maxMs }
        end
    end
    table.sort(rows, function(a, b) return a.estimatedMs > b.estimatedMs end)
    local out = {}
    for i = 1, math.min(#rows, Const.TopRows) do out[i] = rows[i] end
    return out
end

pushAlert = function(kind, severity, message, data)
    local sec = nowSec()
    -- Gate by kind + the stable identity in data.key (event/module/callback),
    -- not the display message: the message embeds a live number (ms, count,
    -- weight) that differs almost every occurrence, which used to defeat
    -- AlertCooldownSeconds during the very spikes this is meant to throttle.
    local gateKey = tostring(kind) .. ":" .. tostring(data and data.key or "")
    local lastAt = State.alertGate[gateKey]
    if lastAt and (sec - lastAt) < Const.AlertCooldownSeconds then
        return
    end
    State.alertGate[gateKey] = sec

    table.insert(State.alerts, 1, {
        ts = sec,
        kind = kind,
        severity = severity or "info",
        text = cleanText(message, 120),
        data = data or {},
    })
    queueAlertLog(sec, kind, severity, message)

    if captureIncident then
        captureIncident(kind, severity, message, data)
    end

    while #State.alerts > 24 do
        table.remove(State.alerts)
    end
end

local function getPlayerName(playerObj)
    if not playerObj then
        return "Unknown"
    end
    if playerObj.getUsername then
        local ok, value = pcall(playerObj.getUsername, playerObj)
        if ok and value and value ~= "" then
            return cleanText(value, 32)
        end
    end
    if playerObj.getDisplayName then
        local ok, value = pcall(playerObj.getDisplayName, playerObj)
        if ok and value and value ~= "" then
            return cleanText(value, 32)
        end
    end
    return "Unknown"
end

local function getPlayerKey(playerObj)
    if not playerObj then
        return "unknown"
    end
    if playerObj.getUsername then
        local ok, value = pcall(playerObj.getUsername, playerObj)
        if ok and value and value ~= "" then
            return "u:" .. tostring(value)
        end
    end
    if playerObj.getOnlineID then
        local ok, value = pcall(playerObj.getOnlineID, playerObj)
        if ok and value ~= nil then
            return "id:" .. tostring(value)
        end
    end
    return "unknown"
end

local function getPlayerAccess(playerObj)
    if not playerObj or not playerObj.getAccessLevel then
        return "None"
    end
    local ok, value = pcall(playerObj.getAccessLevel, playerObj)
    if ok and value and value ~= "" then
        return tostring(value)
    end
    return "None"
end

local function isStaff(playerObj)
    local level = string.lower(getPlayerAccess(playerObj))
    return level ~= "" and level ~= "none"
end

local function getOnlinePlayerCount()
    if not getOnlinePlayers then
        return 0
    end
    local ok, players = pcall(getOnlinePlayers)
    if not ok or not players then
        return 0
    end
    return players:size()
end

local function getRingBucket(ring, sec)
    local index = (sec % Const.RingSeconds) + 1
    local bucket = ring[index]
    if not bucket or bucket.sec ~= sec then
        bucket = { sec = sec }
        ring[index] = bucket
    end
    return bucket
end

local function getTickBucket(sec)
    local bucket = getRingBucket(State.tickBuckets, sec)
    if not bucket.samples then
        bucket.samples = 0
        bucket.deltaSum = 0
        bucket.maxGap = 0
        bucket.stallWarn = 0
        bucket.stallBad = 0
    end
    return bucket
end

local function getMinuteBucket(minuteKey)
    local index = (minuteKey % Const.HistoryMinutes) + 1
    local bucket = State.minuteBuckets[index]
    if not bucket or bucket.minute ~= minuteKey then
        bucket = {
            minute = minuteKey,
            tickSamples = 0,
            deltaSum = 0,
            maxGap = 0,
            stallWarn = 0,
            stallBad = 0,
            commandsTotal = 0,
            modules = {},
            commands = {},
            outboundTotal = 0,
            outboundCopies = 0,
            outboundWeight = 0,
            outboundEvents = {},
            onlinePeak = 0,
        }
        State.minuteBuckets[index] = bucket
    end
    return bucket
end

local function sampleOnlineCount(sec)
    local secondKey = sec or nowSec()
    if State.lastOnlineSec ~= secondKey then
        State.lastOnlineSec = secondKey
        State.lastOnlineCount = getOnlinePlayerCount()
    end
    return State.lastOnlineCount
end

local function getCommandBucket(sec)
    local bucket = getRingBucket(State.commandBuckets, sec)
    if not bucket.total then
        bucket.total = 0
        bucket.commands = {}
        bucket.players = {}
    end
    return bucket
end

local function getOutboundBucket(sec)
    local bucket = getRingBucket(State.outboundBuckets, sec)
    if not bucket.total then
        bucket.total = 0
        bucket.copies = 0
        bucket.weight = 0
        bucket.events = {}
    end
    return bucket
end

local function looksLikePlayerObject(value)
    return value and type(value) == "userdata" and value.getUsername and value.getOnlineID
end

local function estimateValueWeight(value, depth, budget)
    local valueType = type(value)
    if value == nil or valueType == "nil" then
        return 0
    end
    if valueType == "boolean" then
        return 1
    end
    if valueType == "number" then
        return 8
    end
    if valueType == "string" then
        return math.min(256, #value) + 2
    end
    if valueType == "userdata" then
        return 24
    end
    if valueType ~= "table" then
        return 4
    end

    budget = budget or { seen = {}, nodes = 0, maxNodes = 160 }
    if budget.seen[value] then
        return 4
    end
    if (depth or 0) >= 4 or budget.nodes >= budget.maxNodes then
        return 16
    end

    budget.seen[value] = true
    local total = 12
    local rows = 0
    for key, entry in pairs(value) do
        rows = rows + 1
        budget.nodes = budget.nodes + 1
        if budget.nodes >= budget.maxNodes or rows > 48 then
            total = total + 16
            break
        end
        total = total
            + estimateValueWeight(key, (depth or 0) + 1, budget)
            + estimateValueWeight(entry, (depth or 0) + 1, budget)
    end
    return total
end

local function getOutboundInfo(channel, moduleName, commandName)
    if channel == "moddata" then
        local tagText = cleanText(moduleName, 48)
        local key = "ModData." .. tagText
        local info = Pulse.resolveDataTagInfo(tagText)
        return key, tagText, info
    end

    local moduleText = cleanText(moduleName, 32)
    local commandText = cleanText(commandName, 48)
    local key = moduleText .. "." .. commandText
    local info = Pulse.resolveModuleInfo(moduleText)
    return key, moduleText, info
end

local function upsertOutboundRow(targetMap, key, moduleName, info, channel)
    local row = targetMap[key]
    if not row then
        row = {
            key = key,
            module = moduleName,
            owner = info.owner,
            kind = info.kind,
            channel = channel,
            count = 0,
            copies = 0,
            weight = 0,
        }
        targetMap[key] = row
    end
    return row
end

local function recordOutbound(channel, moduleName, commandName, payload, recipientCount)
    local sec = nowSec()
    local bucket = getOutboundBucket(sec)
    local minuteBucket = getMinuteBucket(nowMinute(sec))
    local key, moduleText, info = getOutboundInfo(channel, moduleName, commandName)
    local copies = math.max(1, clampCount(recipientCount))
    local weightSample = State.payloadWeightSamples[key]
    if not weightSample then
        weightSample = { calls = 0, value = 1 }
        State.payloadWeightSamples[key] = weightSample
    end
    weightSample.calls = weightSample.calls + 1
    local weightEvery = math.max(1, tonumber(Const.PayloadWeightSampleEvery) or 10)
    if weightSample.calls == 1 or (weightSample.calls % weightEvery) == 0 then
        weightSample.value = math.max(1, estimateValueWeight(payload))
    end
    local payloadWeight = weightSample.value
    local egressWeight = payloadWeight * copies
    local previousTotalWeight = bucket.weight

    bucket.total = bucket.total + 1
    bucket.copies = bucket.copies + copies
    bucket.weight = bucket.weight + egressWeight

    minuteBucket.outboundTotal = minuteBucket.outboundTotal + 1
    minuteBucket.outboundCopies = minuteBucket.outboundCopies + copies
    minuteBucket.outboundWeight = minuteBucket.outboundWeight + egressWeight

    local bucketRow = upsertOutboundRow(bucket.events, key, moduleText, info, channel)
    local minuteRow = upsertOutboundRow(minuteBucket.outboundEvents, key, moduleText, info, channel)

    bucketRow.count = bucketRow.count + 1
    bucketRow.copies = bucketRow.copies + copies
    bucketRow.weight = bucketRow.weight + egressWeight

    minuteRow.count = minuteRow.count + 1
    minuteRow.copies = minuteRow.copies + copies
    minuteRow.weight = minuteRow.weight + egressWeight

    if channel == "moddata" then
        if bucketRow.count == Const.ModDataBurstPerSecond then
            pushAlert("out-moddata-key", "warn", key .. " synced mod data " .. tostring(bucketRow.count) .. " times in the current second.", {
                key = key,
                count = bucketRow.count,
            })
        end
    else
        if bucketRow.count == Const.OutboundBurstPerSecond then
            pushAlert("out-push-key", "warn", key .. " sent " .. tostring(bucketRow.count) .. " server pushes in the current second.", {
                key = key,
                count = bucketRow.count,
            })
        end
    end

    if bucketRow.weight >= Const.OutboundWeightPerSecond and (bucketRow.weight - egressWeight) < Const.OutboundWeightPerSecond then
        pushAlert("out-weight-key", "warn", key .. " reached estimated outbound load " .. tostring(bucketRow.weight) .. " in the current second.", {
            key = key,
            weight = bucketRow.weight,
        })
    end

    if bucket.weight >= Const.OutboundWeightTotalPerSecond and previousTotalWeight < Const.OutboundWeightTotalPerSecond then
        pushAlert("out-weight-total", "warn", "Server Lua pushes reached estimated outbound load " .. tostring(bucket.weight) .. " in the current second.", {
            weight = bucket.weight,
        })
    end
end

local function recordTickDelta(deltaMs)
    local sec = nowSec()
    local bucket = getTickBucket(sec)
    local minuteBucket = getMinuteBucket(nowMinute(sec))
    local onlineCount = sampleOnlineCount(sec)
    bucket.samples = bucket.samples + 1
    bucket.deltaSum = bucket.deltaSum + deltaMs
    if deltaMs > bucket.maxGap then
        bucket.maxGap = deltaMs
    end
    if deltaMs >= Const.StallWarnMs then
        bucket.stallWarn = bucket.stallWarn + 1
    end

    minuteBucket.tickSamples = minuteBucket.tickSamples + 1
    minuteBucket.deltaSum = minuteBucket.deltaSum + deltaMs
    if deltaMs > minuteBucket.maxGap then
        minuteBucket.maxGap = deltaMs
    end
    if onlineCount > minuteBucket.onlinePeak then
        minuteBucket.onlinePeak = onlineCount
    end
    if deltaMs >= Const.StallWarnMs then
        minuteBucket.stallWarn = minuteBucket.stallWarn + 1
    end
    if deltaMs >= Const.StallBadMs then
        bucket.stallBad = bucket.stallBad + 1
        minuteBucket.stallBad = minuteBucket.stallBad + 1
        pushAlert("tick-gap", "bad", "Tick gap reached " .. tostring(deltaMs) .. " ms.", {
            gapMs = deltaMs,
        })
    end
end

local function getCommandInfo(moduleName, commandName)
    local moduleText = cleanText(moduleName, 32)
    local commandText = cleanText(commandName, 48)
    local key = moduleText .. "." .. commandText
    local info = Pulse.resolveModuleInfo(moduleText)
    return key, moduleText, info
end

local function recordCommand(moduleName, commandName, playerObj)
    local sec = nowSec()
    local bucket = getCommandBucket(sec)
    local minuteBucket = getMinuteBucket(nowMinute(sec))
    local key, moduleText = getCommandInfo(moduleName, commandName)
    local onlineCount = sampleOnlineCount(sec)

    bucket.total = bucket.total + 1
    bucket.commands[key] = (bucket.commands[key] or 0) + 1

    minuteBucket.commandsTotal = minuteBucket.commandsTotal + 1
    minuteBucket.modules[moduleText] = (minuteBucket.modules[moduleText] or 0) + 1
    minuteBucket.commands[key] = (minuteBucket.commands[key] or 0) + 1
    if onlineCount > minuteBucket.onlinePeak then
        minuteBucket.onlinePeak = onlineCount
    end

    local playerKey = getPlayerKey(playerObj)
    local playerRow = bucket.players[playerKey]
    if not playerRow then
        playerRow = {
            label = getPlayerName(playerObj),
            access = getPlayerAccess(playerObj),
            count = 0,
            last = key,
        }
        bucket.players[playerKey] = playerRow
    end
    playerRow.count = playerRow.count + 1
    playerRow.last = key
    playerRow.label = getPlayerName(playerObj)
    playerRow.access = getPlayerAccess(playerObj)

    if bucket.commands[key] == Const.ModuleBurstPerSecond then
        pushAlert("cmd-burst-key", "warn", key .. " hit " .. tostring(bucket.commands[key]) .. " commands in the current second.", {
            key = key,
            count = bucket.commands[key],
        })
    end
    if bucket.total == Const.TotalBurstPerSecond then
        pushAlert("cmd-burst-total", "warn", "Client commands hit " .. tostring(bucket.total) .. " in the current second.", {
            count = bucket.total,
        })
    end
end

local function collectTickWindow(windowSeconds)
    local curSec = nowSec()
    local out = {
        samples = 0,
        deltaSum = 0,
        maxGap = 0,
        stallWarn = 0,
        stallBad = 0,
    }

    for sec = curSec - windowSeconds + 1, curSec do
        local bucket = State.tickBuckets[(sec % Const.RingSeconds) + 1]
        if bucket and bucket.sec == sec then
            out.samples = out.samples + clampCount(bucket.samples)
            out.deltaSum = out.deltaSum + clampCount(bucket.deltaSum)
            out.stallWarn = out.stallWarn + clampCount(bucket.stallWarn)
            out.stallBad = out.stallBad + clampCount(bucket.stallBad)
            if clampCount(bucket.maxGap) > out.maxGap then
                out.maxGap = clampCount(bucket.maxGap)
            end
        end
    end

    if out.samples > 0 then
        out.avgMs = math.floor((out.deltaSum / out.samples) + 0.5)
        if out.avgMs > 0 then
            out.tps = math.floor(((1000 / out.avgMs) * 10) + 0.5) / 10
        else
            out.tps = 0
        end
    else
        out.avgMs = 0
        out.tps = 0
    end

    return out
end

local function collectCommandWindow(windowSeconds)
    local curSec = nowSec()
    local out = {
        total = 0,
        commands = {},
        players = {},
    }

    for sec = curSec - windowSeconds + 1, curSec do
        local bucket = State.commandBuckets[(sec % Const.RingSeconds) + 1]
        if bucket and bucket.sec == sec then
            out.total = out.total + clampCount(bucket.total)
            for key, count in pairs(bucket.commands or {}) do
                out.commands[key] = (out.commands[key] or 0) + clampCount(count)
            end
            for playerKey, row in pairs(bucket.players or {}) do
                local item = out.players[playerKey]
                if not item then
                    item = {
                        label = row.label,
                        access = row.access,
                        count = 0,
                        last = row.last,
                    }
                    out.players[playerKey] = item
                end
                item.count = item.count + clampCount(row.count)
                item.last = row.last
                item.label = row.label
                item.access = row.access
            end
        end
    end

    return out
end

local function collectOutboundWindow(windowSeconds)
    local curSec = nowSec()
    local out = {
        total = 0,
        copies = 0,
        weight = 0,
        events = {},
    }

    for sec = curSec - windowSeconds + 1, curSec do
        local bucket = State.outboundBuckets[(sec % Const.RingSeconds) + 1]
        if bucket and bucket.sec == sec then
            out.total = out.total + clampCount(bucket.total)
            out.copies = out.copies + clampCount(bucket.copies)
            out.weight = out.weight + clampCount(bucket.weight)

            for key, row in pairs(bucket.events or {}) do
                local item = out.events[key]
                if not item then
                    item = {
                        key = row.key,
                        module = row.module,
                        owner = row.owner,
                        kind = row.kind,
                        channel = row.channel,
                        count = 0,
                        copies = 0,
                        weight = 0,
                    }
                    out.events[key] = item
                end
                item.count = item.count + clampCount(row.count)
                item.copies = item.copies + clampCount(row.copies)
                item.weight = item.weight + clampCount(row.weight)
            end
        end
    end

    return out
end

local function mergeCommands(win10, win60)
    local byModule = {}
    local byCommand = {}

    local function addWindow(sourceMap, targetField)
        for key, count in pairs(sourceMap) do
            local moduleName = tostring(key):match("^([^.]+)") or tostring(key)
            local info = Pulse.resolveModuleInfo(moduleName)

            local moduleRow = byModule[moduleName]
            if not moduleRow then
                moduleRow = {
                    module = moduleName,
                    owner = info.owner,
                    kind = info.kind,
                    count10 = 0,
                    count60 = 0,
                }
                byModule[moduleName] = moduleRow
            end
            moduleRow[targetField] = moduleRow[targetField] + clampCount(count)

            local commandRow = byCommand[key]
            if not commandRow then
                commandRow = {
                    key = key,
                    module = moduleName,
                    owner = info.owner,
                    kind = info.kind,
                    count10 = 0,
                    count60 = 0,
                }
                byCommand[key] = commandRow
            end
            commandRow[targetField] = commandRow[targetField] + clampCount(count)
        end
    end

    addWindow(win10.commands, "count10")
    addWindow(win60.commands, "count60")

    local modules = {}
    for _, row in pairs(byModule) do
        modules[#modules + 1] = row
    end
    table.sort(modules, function(a, b)
        if a.count10 == b.count10 then
            if a.count60 == b.count60 then
                return a.module < b.module
            end
            return a.count60 > b.count60
        end
        return a.count10 > b.count10
    end)

    local commands = {}
    for _, row in pairs(byCommand) do
        commands[#commands + 1] = row
    end
    table.sort(commands, function(a, b)
        if a.count10 == b.count10 then
            if a.count60 == b.count60 then
                return a.key < b.key
            end
            return a.count60 > b.count60
        end
        return a.count10 > b.count10
    end)

    return modules, commands
end

local function mergePlayers(win10, win60)
    local merged = {}

    local function addWindow(sourceMap, targetField)
        for playerKey, row in pairs(sourceMap) do
            local item = merged[playerKey]
            if not item then
                item = {
                    label = row.label,
                    access = row.access,
                    count10 = 0,
                    count60 = 0,
                    last = row.last,
                }
                merged[playerKey] = item
            end
            item[targetField] = item[targetField] + clampCount(row.count)
            item.last = row.last
            item.label = row.label
            item.access = row.access
        end
    end

    addWindow(win10.players, "count10")
    addWindow(win60.players, "count60")

    local rows = {}
    for _, row in pairs(merged) do
        rows[#rows + 1] = row
    end

    table.sort(rows, function(a, b)
        if a.count10 == b.count10 then
            if a.count60 == b.count60 then
                return a.label < b.label
            end
            return a.count60 > b.count60
        end
        return a.count10 > b.count10
    end)

    return rows
end

local function mergeOutbound(win10, win60, filterChannel)
    local merged = {}

    local function addWindow(sourceMap, countField, copiesField, weightField)
        for key, row in pairs(sourceMap or {}) do
            if not filterChannel or row.channel == filterChannel then
                local item = merged[key]
                if not item then
                    item = {
                        key = row.key,
                        module = row.module,
                        owner = row.owner,
                        kind = row.kind,
                        channel = row.channel,
                        count10 = 0,
                        count60 = 0,
                        copies10 = 0,
                        copies60 = 0,
                        weight10 = 0,
                        weight60 = 0,
                    }
                    merged[key] = item
                end
                item[countField] = item[countField] + clampCount(row.count)
                item[copiesField] = item[copiesField] + clampCount(row.copies)
                item[weightField] = item[weightField] + clampCount(row.weight)
            end
        end
    end

    addWindow(win10.events, "count10", "copies10", "weight10")
    addWindow(win60.events, "count60", "copies60", "weight60")

    local rows = {}
    for _, row in pairs(merged) do
        rows[#rows + 1] = row
    end

    table.sort(rows, function(a, b)
        if a.weight10 == b.weight10 then
            if a.count10 == b.count10 then
                if a.weight60 == b.weight60 then
                    return a.key < b.key
                end
                return a.weight60 > b.weight60
            end
            return a.count10 > b.count10
        end
        return a.weight10 > b.weight10
    end)

    return rows
end

local function getTopKeyCount(sourceMap)
    local topKey = nil
    local topCount = 0

    for key, value in pairs(sourceMap or {}) do
        local count = clampCount(value)
        if count > topCount or (count == topCount and topKey and tostring(key) < tostring(topKey)) then
            topKey = key
            topCount = count
        elseif count > 0 and not topKey then
            topKey = key
            topCount = count
        end
    end

    return topKey, topCount
end

local function buildTopModuleRow(sourceMap)
    local moduleName, count = getTopKeyCount(sourceMap)
    if not moduleName then
        return nil
    end
    local info = Pulse.resolveModuleInfo(moduleName)
    return {
        module = moduleName,
        owner = info.owner,
        kind = info.kind,
        count = count,
    }
end

local function buildTopCommandRow(sourceMap)
    local key, count = getTopKeyCount(sourceMap)
    if not key then
        return nil
    end
    local moduleName = tostring(key):match("^([^.]+)") or tostring(key)
    local info = Pulse.resolveModuleInfo(moduleName)
    return {
        key = key,
        module = moduleName,
        owner = info.owner,
        kind = info.kind,
        count = count,
    }
end

local function buildTopOutboundRow(sourceMap, filterChannel)
    local topRow = nil

    for _, row in pairs(sourceMap or {}) do
        if not filterChannel or row.channel == filterChannel then
            if not topRow
                or clampCount(row.weight) > clampCount(topRow.weight)
                or (clampCount(row.weight) == clampCount(topRow.weight) and clampCount(row.count) > clampCount(topRow.count))
                or (clampCount(row.weight) == clampCount(topRow.weight) and clampCount(row.count) == clampCount(topRow.count) and tostring(row.key) < tostring(topRow.key))
            then
                topRow = row
            end
        end
    end

    if not topRow then
        return nil
    end

    return {
        key = topRow.key,
        module = topRow.module,
        owner = topRow.owner,
        kind = topRow.kind,
        channel = topRow.channel,
        count = clampCount(topRow.count),
        copies = clampCount(topRow.copies),
        weight = clampCount(topRow.weight),
    }
end

local function collectMinuteWindow(windowMinutes)
    local curMinute = nowMinute()
    local out = {
        minutes = windowMinutes,
        tickSamples = 0,
        deltaSum = 0,
        maxGap = 0,
        stallWarn = 0,
        stallBad = 0,
        commandsTotal = 0,
        modules = {},
        commands = {},
        outboundTotal = 0,
        outboundCopies = 0,
        outboundWeight = 0,
        outboundEvents = {},
        onlinePeak = 0,
    }

    for minuteKey = curMinute - windowMinutes + 1, curMinute do
        local bucket = State.minuteBuckets[(minuteKey % Const.HistoryMinutes) + 1]
        if bucket and bucket.minute == minuteKey then
            out.tickSamples = out.tickSamples + clampCount(bucket.tickSamples)
            out.deltaSum = out.deltaSum + clampCount(bucket.deltaSum)
            out.stallWarn = out.stallWarn + clampCount(bucket.stallWarn)
            out.stallBad = out.stallBad + clampCount(bucket.stallBad)
            out.commandsTotal = out.commandsTotal + clampCount(bucket.commandsTotal)
            out.outboundTotal = out.outboundTotal + clampCount(bucket.outboundTotal)
            out.outboundCopies = out.outboundCopies + clampCount(bucket.outboundCopies)
            out.outboundWeight = out.outboundWeight + clampCount(bucket.outboundWeight)
            if clampCount(bucket.maxGap) > out.maxGap then
                out.maxGap = clampCount(bucket.maxGap)
            end
            if clampCount(bucket.onlinePeak) > out.onlinePeak then
                out.onlinePeak = clampCount(bucket.onlinePeak)
            end

            for moduleName, count in pairs(bucket.modules or {}) do
                out.modules[moduleName] = (out.modules[moduleName] or 0) + clampCount(count)
            end
            for key, count in pairs(bucket.commands or {}) do
                out.commands[key] = (out.commands[key] or 0) + clampCount(count)
            end
            for key, row in pairs(bucket.outboundEvents or {}) do
                local item = out.outboundEvents[key]
                if not item then
                    item = {
                        key = row.key,
                        module = row.module,
                        owner = row.owner,
                        kind = row.kind,
                        channel = row.channel,
                        count = 0,
                        copies = 0,
                        weight = 0,
                    }
                    out.outboundEvents[key] = item
                end
                item.count = item.count + clampCount(row.count)
                item.copies = item.copies + clampCount(row.copies)
                item.weight = item.weight + clampCount(row.weight)
            end
        end
    end

    if out.tickSamples > 0 then
        out.avgMs = math.floor((out.deltaSum / out.tickSamples) + 0.5)
        if out.avgMs > 0 then
            out.tps = math.floor(((1000 / out.avgMs) * 10) + 0.5) / 10
        else
            out.tps = 0
        end
    else
        out.avgMs = 0
        out.tps = 0
    end

    out.topModule = buildTopModuleRow(out.modules)
    out.topCommand = buildTopCommandRow(out.commands)
    out.topOutbound = buildTopOutboundRow(out.outboundEvents)
    out.topModData = buildTopOutboundRow(out.outboundEvents, "moddata")
    return out
end

local function trimList(rows)
    local out = {}
    local limit = math.min(#rows, Const.TopRows)
    for i = 1, limit do
        out[i] = rows[i]
    end
    return out
end

local function countKinds(rows, fieldName)
    local totals = {
        mod = 0,
        vanilla = 0,
        unknown = 0,
    }

    for _, row in ipairs(rows) do
        local key = row.kind or "unknown"
        if totals[key] == nil then
            key = "unknown"
        end
        totals[key] = totals[key] + clampCount(row[fieldName])
    end
    return totals
end

local function buildCause(tick10, cmd10, modules10, out10, outbound10, profile10)
    local topModule = modules10[1]
    local kindTotals = countKinds(modules10, "count10")
    local topOutbound = outbound10 and outbound10[1] or nil
    local topCallback = profile10 and profile10[1] or nil

    -- Only blame a callback for the tick gap if it actually accounts for a
    -- meaningful share of it. Any fixed low floor (e.g. 10ms) is almost
    -- always cleared by *some* tracked callback in a 10s window, which used
    -- to make this branch win by default and hide server_push/server_load.
    local callbackShare = 0
    if topCallback and tick10.maxGap > 0 then
        callbackShare = topCallback.maxMs / tick10.maxGap
    end
    if tick10.maxGap >= Const.StallWarnMs and topCallback and topCallback.maxMs >= (Const.ProfilerBadMs or 40)
        and callbackShare >= (Const.ProfilerCauseShareMin or 0.35) then
        return {
            code = "callback_pressure",
            owner = topCallback.mod,
            key = topCallback.event,
            source = topCallback.source,
            line = topCallback.line,
            elapsed = topCallback.maxMs,
        }
    end

    if tick10.maxGap >= Const.StallBadMs and cmd10.total <= 8 and out10 and out10.weight >= Const.OutboundWeightPerSecond then
        return {
            code = "server_push",
            owner = topOutbound and topOutbound.owner or nil,
            key = topOutbound and topOutbound.key or nil,
        }
    end

    if tick10.maxGap >= Const.StallBadMs and cmd10.total <= 8 then
        return {
            code = "server_load",
        }
    end

    if topModule and topModule.kind == "mod" and topModule.count10 >= Const.ModuleBurstPerSecond then
        return {
            code = "mod_pressure",
            owner = topModule.owner,
            module = topModule.module,
        }
    end

    if kindTotals.mod > kindTotals.vanilla and kindTotals.mod >= 12 then
        return {
            code = "mod_mixed",
        }
    end

    if tick10.maxGap >= Const.StallWarnMs then
        return {
            code = "mixed",
        }
    end

    return {
        code = "stable",
    }
end

local function buildHistoryPeriods()
    local periods = {}
    for _, minutes in ipairs(Const.HistoryPeriods or {}) do
        periods[#periods + 1] = collectMinuteWindow(minutes)
    end
    return periods
end

captureIncident = function(kind, severity, message, data)
    local tick10 = collectTickWindow(10)
    local cmd10 = collectCommandWindow(10)
    local cmd60 = collectCommandWindow(60)
    local out10 = collectOutboundWindow(10)
    local out60 = collectOutboundWindow(60)
    local modules, commands = mergeCommands(cmd10, cmd60)
    local players = mergePlayers(cmd10, cmd60)
    local outbound = mergeOutbound(out10, out60)
    local modData = mergeOutbound(out10, out60, "moddata")

    table.insert(State.incidents, 1, {
        ts = nowSec(),
        kind = kind,
        severity = severity or "info",
        text = cleanText(message, 120),
        data = data or {},
        onlinePlayers = sampleOnlineCount(),
        tick10 = {
            avgMs = tick10.avgMs,
            maxGap = tick10.maxGap,
            stallWarn = tick10.stallWarn,
            stallBad = tick10.stallBad,
            tps = tick10.tps,
        },
        commands10 = cmd10.total,
        commands60 = cmd60.total,
        outbound10 = {
            total = out10.total,
            copies = out10.copies,
            weight = out10.weight,
        },
        outbound60 = {
            total = out60.total,
            copies = out60.copies,
            weight = out60.weight,
        },
        topModule = modules[1],
        topCommand = commands[1],
        topPlayer = players[1],
        topOutbound = outbound[1],
        topModData = modData[1],
        cause = buildCause(tick10, cmd10, modules, out10, outbound, collectProfileWindow(10)),
    })

    while #State.incidents > Const.HistoryIncidentRows do
        table.remove(State.incidents)
    end
end

local function buildSnapshot()
    local tick10 = collectTickWindow(10)
    local tick60 = collectTickWindow(60)
    local cmd10 = collectCommandWindow(10)
    local cmd60 = collectCommandWindow(60)
    local out10 = collectOutboundWindow(10)
    local out60 = collectOutboundWindow(60)
    local modules, commands = mergeCommands(cmd10, cmd60)
    local players = mergePlayers(cmd10, cmd60)
    local outbound = mergeOutbound(out10, out60)
    local modData = mergeOutbound(out10, out60, "moddata")
    local profile10 = collectProfileWindow(10)
    local cause = buildCause(tick10, cmd10, modules, out10, outbound, profile10)

    local recentAlerts = {}
    local alertLimit = math.min(#State.alerts, Const.TopRows)
    for i = 1, alertLimit do
        recentAlerts[i] = State.alerts[i]
    end

    local recentIncidents = {}
    local incidentLimit = math.min(#State.incidents, Const.HistoryIncidentRows)
    for i = 1, incidentLimit do
        recentIncidents[i] = State.incidents[i]
    end

    return {
        generatedAt = nowSec(),
        onlinePlayers = getOnlinePlayerCount(),
        tick10 = tick10,
        tick60 = tick60,
        commands10 = cmd10.total,
        commands60 = cmd60.total,
        outbound10 = {
            total = out10.total,
            copies = out10.copies,
            weight = out10.weight,
        },
        outbound60 = {
            total = out60.total,
            copies = out60.copies,
            weight = out60.weight,
        },
        topModules = trimList(modules),
        topCommands = trimList(commands),
        topPlayers = trimList(players),
        topOutbound = trimList(outbound),
        topModData = trimList(modData),
        profiler = {
            enabled = Const.ProfilerEnabled == true,
            installed = State.profiler.installed,
            hookedEvents = State.profiler.hookedEvents,
            capturedCallbacks = (function() local n = 0; for _ in pairs(State.profiler.callbacks) do n = n + 1 end; return n end)(),
            sampleEvery = Const.ProfilerSampleEvery or 5,
            pendingLogLines = #State.profiler.pendingLogs,
            top10 = profile10,
            top60 = collectProfileWindow(60),
            logFile = "RZ_ServerPulse_Profiler.log",
        },
        cause = cause,
        alerts = recentAlerts,
        history = {
            periods = buildHistoryPeriods(),
            incidents = recentIncidents,
        },
    }
end

local function sendSnapshot(playerObj)
    sendServerCommand(playerObj, Net.Module, Net.Cmd.Snapshot, buildSnapshot())
end

local function installOutboundHooks()
    if not _G.__RZ_ServerPulse_ServerCommandWrapped and sendServerCommand then
        local originalSendServerCommand = sendServerCommand
        _G.__RZ_ServerPulse_ServerCommandWrapped = true
        _G.__RZ_ServerPulse_ServerCommandOriginal = originalSendServerCommand

        sendServerCommand = function(...)
            local arg1 = select(1, ...)
            local moduleName
            local commandName
            local payload
            local recipients

            if type(arg1) == "string" then
                moduleName = select(1, ...)
                commandName = select(2, ...)
                payload = select(3, ...)
                recipients = sampleOnlineCount()
            else
                moduleName = select(2, ...)
                commandName = select(3, ...)
                payload = select(4, ...)
                recipients = looksLikePlayerObject(arg1) and 1 or sampleOnlineCount()
            end

            originalSendServerCommand(...)
            if moduleName ~= Net.Module then
                recordOutbound("servercmd", moduleName, commandName, payload, recipients)
            end
        end
    end

    if not _G.__RZ_ServerPulse_ServerCommandVWrapped and sendServerCommandV then
        local originalSendServerCommandV = sendServerCommandV
        _G.__RZ_ServerPulse_ServerCommandVWrapped = true
        _G.__RZ_ServerPulse_ServerCommandVOriginal = originalSendServerCommandV

        sendServerCommandV = function(...)
            local moduleName = select(1, ...)
            local commandName = select(2, ...)
            local values = { select(3, ...) }
            originalSendServerCommandV(...)

            if moduleName ~= Net.Module then
                recordOutbound("servercmdv", moduleName, commandName, values, sampleOnlineCount())
            end
        end
    end

    if ModData and ModData.transmit and not _G.__RZ_ServerPulse_ModDataWrapped then
        local originalModDataTransmit = ModData.transmit
        _G.__RZ_ServerPulse_ModDataWrapped = true
        _G.__RZ_ServerPulse_ModDataTransmitOriginal = originalModDataTransmit

        ModData.transmit = function(tag, ...)
            originalModDataTransmit(tag, ...)
            if tag then
                local tableRef = nil
                if ModData.get then
                    local ok, value = pcall(function()
                        return ModData.get(tag)
                    end)
                    if ok then
                        tableRef = value
                    end
                end
                recordOutbound("moddata", tag, nil, tableRef, sampleOnlineCount())
            end
        end
    end

    if GlobalModData and GlobalModData ~= ModData and GlobalModData.transmit and not _G.__RZ_ServerPulse_GlobalModDataWrapped then
        local originalGlobalModDataTransmit = GlobalModData.transmit
        _G.__RZ_ServerPulse_GlobalModDataWrapped = true
        _G.__RZ_ServerPulse_GlobalModDataTransmitOriginal = originalGlobalModDataTransmit

        GlobalModData.transmit = function(tag, ...)
            originalGlobalModDataTransmit(tag, ...)
            if tag then
                local tableRef = nil
                if GlobalModData.get then
                    local ok, value = pcall(function()
                        return GlobalModData.get(tag)
                    end)
                    if ok then
                        tableRef = value
                    end
                end
                recordOutbound("moddata", tag, nil, tableRef, sampleOnlineCount())
            end
        end
    end
end

installProfilerHooks()
installOutboundHooks()

Events.EveryOneMinute.Add(flushProfilerLogs)
Events.EveryOneMinute.Add(flushAlertLogs)

Events.OnTick.Add(function()
    local currentMs = nowMs()
    if State.lastTickMs > 0 then
        local delta = currentMs - State.lastTickMs
        if delta >= 0 then
            recordTickDelta(delta)
        end
    end
    State.lastTickMs = currentMs
end)

Events.OnClientCommand.Add(function(moduleName, commandName, playerObj, args)
    if moduleName == Net.Module then
        if commandName ~= Net.Cmd.RequestSnapshot then
            return
        end
        if not isStaff(playerObj) then
            return
        end

        local playerKey = getPlayerKey(playerObj)
        local currentMs = nowMs()
        local nextAllowed = State.requestGate[playerKey] or 0
        if currentMs < nextAllowed then
            return
        end
        State.requestGate[playerKey] = currentMs + Const.SnapshotThrottleMs
        sendSnapshot(playerObj)
        return
    end

    recordCommand(moduleName, commandName, playerObj)
end)
