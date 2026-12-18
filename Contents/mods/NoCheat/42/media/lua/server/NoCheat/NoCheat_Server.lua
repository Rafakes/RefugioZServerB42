if not isServer() then
    return
end

require "NoCheat/00_NoCheat_Shared"
require "NoCheat/NoCheat_Bridge"

if _G.__NoCheatServerLoaded then
    return
end
_G.__NoCheatServerLoaded = true

local NoCheatServer = {}
-- Public server-only integration surface for trusted mods.  Clients cannot
-- invoke this table; integrations must call it after their own validation and
-- authoritative mutation have completed.
_G.NoCheatServer = NoCheatServer
NoCheatServer.SkillSnapshots = {}
NoCheatServer.PositionSnapshots = {}
NoCheatServer.ClientCooldowns = {}
NoCheatServer.ClientRateLimits = {}
NoCheatServer.MovementSnapshots = {}
NoCheatServer.MovementStates = {}
NoCheatServer.CarryStates = {}
NoCheatServer.StaminaStates = {}
NoCheatServer.EffectLastLogged = {}
NoCheatServer.InsertEvents = {}
NoCheatServer.RecentSignals = {}
NoCheatServer.TeleportLastLogged = {}
NoCheatServer.PowerSnapshots = {}
NoCheatServer.PendingPowerReports = {}
NoCheatServer.PowerLastTransitions = {}
NoCheatServer.UnauthorizedPowers = {}
NoCheatServer.VehicleLastEvents = {}
NoCheatServer.ClientIntegrity = {}
NoCheatServer.SteamHints = {}
NoCheatServer.IdentityStates = {}
NoCheatServer.KickNonSteam = true
-- Exact fingerprints of the injected runtime (see NoCheat.RuntimeSignature)
-- request an automatic ban, the same way the exact menu globals do.
NoCheatServer.RuntimeAutoBan = true
-- Per-player state of the runtime behaviour checks: weightless-inventory run,
-- and tile-centre arrivals / climb-window samples.
NoCheatServer.RuntimeStates = {}
NoCheatServer.RuntimeMoveStates = {}
-- Per-player transfer bookkeeping.  TransferLedger is emptied by every flush;
-- TransferRecent holds the item ids moved into the player in the last seconds;
-- RecentCommands is a small ring of other client commands for context.
NoCheatServer.TransferLedger = {}
NoCheatServer.TransferRecent = {}
NoCheatServer.RecentCommands = {}
NoCheatServer.WoodworkXp = {}
-- Last command per player that explains a teleport, and jumps still waiting
-- for one (see inspectTeleport).
NoCheatServer.TeleportExplain = {}
NoCheatServer.TeleportPending = {}
-- Item origin (see inspectOrigin): per-player census state, ids of items
-- recently transferred in, and the last mod command that hands out items.
NoCheatServer.OriginStates = {}
NoCheatServer.TransferIds = {}
NoCheatServer.OriginExplain = {}
NoCheatServer.OriginConfig = { commands = {}, items = {}, tracked = {}, loadedAt = 0 }
NoCheatServer.MinLogRank = 2
-- Identity lookups cost a Java bridge crossing each and never change inside a
-- tick, but seven separate sweeps ask for them per player.  Cleared each tick.
NoCheatServer.TickCache = {}
-- The perk list is static for the life of the server; only the levels change.
NoCheatServer.PerkCache = nil
NoCheatServer.SweepCursors = {}

local SeverityRank = {
    info = 1,
    warn = 2,
    high = 3,
    critical = 4,
    evidence = 5
}

-- Vanilla vehicle commands that regular players demonstrably reach through
-- normal play on this server.  They stay in the log for context but must not
-- raise an alert; 18 different ordinary players triggered remove_vehicle in
-- six days, which is a game flow, not eighteen cheaters.
local LowSignalVehicleActions = {
    remove_vehicle = true
}
NoCheatServer.PendingLogLines = {}
NoCheatServer.LastLogFlushAt = 0
NoCheatServer.LastTick = {
    adminPower = 0,
    skill = 0,
    teleport = 0,
    movement = 0,
    carry = 0,
    stamina = 0,
    integrity = 0,
    identity = 0,
    transferFlush = 0,
    runtimeModData = 0,
    injectedMovement = 0,
    prune = 0
}
NoCheatServer.SuppressedLogUsernames = {
    adm = true,
    adm1 = true,
    adm2 = true,
    adm3 = true,
    adm4 = true
}

local PowerCapabilities = {
    Invisible = Capability.ToggleInvisibleHimself,
    GodMod = Capability.ToggleGodModHimself,
    NoClip = Capability.ToggleNoclipHimself,
    FastMove = Capability.UseFastMoveCheat,
    TimedActionInstant = Capability.UseTimedActionInstantCheat,
    UnlimitedCarry = Capability.ToggleUnlimitedCarry,
    UnlimitedEndurance = Capability.ToggleUnlimitedEndurance,
    UnlimitedAmmo = Capability.ToggleUnlimitedAmmo,
    KnowAllRecipes = Capability.ToggleKnowAllRecipes,
    BuildCheat = Capability.UseBuildCheat,
    FarmingCheat = Capability.UseFarmingCheat,
    FishingCheat = Capability.UseFishingCheat,
    HealthCheat = Capability.UseHealthCheat,
    MechanicsCheat = Capability.UseMechanicsCheat,
    MoveableCheat = Capability.UseMovablesCheat,
    CanSeeAll = Capability.CanSeeAll,
    CanHearAll = Capability.CanHearAll,
    ZombiesDontAttack = Capability.ManipulateZombie,
    BrushTool = Capability.UseBrushToolManager,
    LootZed = Capability.UseLootZed,
    LootLog = Capability.UseLootLog,
    AnimalCheat = Capability.AnimalCheats,
    AnimalExtraValues = Capability.AnimalCheats
}

local VehicleCommandActions = {
    repair = "repair_vehicle",
    repairPart = "repair_part",
    setPartCondition = "set_part_condition",
    setContainerContentAmount = "set_content_amount",
    setRust = "set_rust",
    remove = "remove_vehicle",
    cheatHotwire = "hotwire",
    getKey = "get_key"
}

local DangerousClientKinds = {
    ether_detected = true,
    ether_panel_open = true,
    ether_globals_detected = true,
    ether_api_detected = true,
    avoid_damage_persistent = true,
    admin_item_spawn = true,
    admin_teleport_ui = true,
    vehicle_cheat = true,
    injected_runtime_detected = true
}

local function now()
    return os.time()
end

local function timeText(timestamp)
    return os.date("%Y-%m-%d %H:%M:%S", timestamp or now())
end

local function dayText(timestamp)
    return os.date("%Y-%m-%d", timestamp or now())
end

-- Index range of the roster to visit on this run.  The cursor advances so
-- consecutive runs cover different players and a full pass completes in
-- `slices` runs.
local function sliceRange(name, total, slices)
    if total <= 0 then
        NoCheatServer.SweepCursors[name] = 0
        return 0, -1
    end

    slices = math.max(1, tonumber(slices) or 1)
    local perRun = math.ceil(total / slices)
    local cursor = NoCheatServer.SweepCursors[name] or 0
    if cursor >= total then
        cursor = 0
    end

    local last = math.min(total - 1, cursor + perRun - 1)
    if last + 1 >= total then
        NoCheatServer.SweepCursors[name] = 0
    else
        NoCheatServer.SweepCursors[name] = last + 1
    end
    return cursor, last
end

local function tickCache(playerObj)
    local slot = NoCheatServer.TickCache[playerObj]
    if not slot then
        slot = {}
        NoCheatServer.TickCache[playerObj] = slot
    end
    return slot
end

local function playerName(playerObj)
    if not playerObj then
        return "unknown"
    end
    local slot = tickCache(playerObj)
    if slot.name then
        return slot.name
    end
    local result = "unknown"
    local ok, value = pcall(function() return playerObj:getUsername() end)
    if ok and value and tostring(value) ~= "" then
        result = NoCheat.safeText(value, 80)
    end
    slot.name = result
    return result
end

local function suppressLogsForPlayer(playerObj)
    if not playerObj then
        return false
    end
    local ok, username = pcall(function() return playerObj:getUsername() end)
    if not ok or not username then
        return false
    end
    return NoCheatServer.SuppressedLogUsernames[tostring(username):lower()] == true
end

local function playerAccess(playerObj)
    if not playerObj then
        return "none"
    end
    local slot = tickCache(playerObj)
    if slot.access then
        return slot.access
    end
    local result = "none"
    local ok, value = pcall(function() return playerObj:getAccessLevel() end)
    if ok and value then
        result = NoCheat.safeText(value, 40):lower()
    end
    slot.access = result
    return result
end

local function playerSteam(playerObj)
    if not playerObj then
        return "unknown"
    end

    local function exactSteamText(value)
        if value == nil then
            return nil
        end
        local text = tostring(value)
        if text == "" or text == "0" or text:find("[eE]") or not text:match("^%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d$") then
            return nil
        end
        return NoCheat.safeText(text, 80)
    end

    if playerObj.getSteamIDString then
        local ok, value = pcall(function() return playerObj:getSteamIDString() end)
        local steam = ok and exactSteamText(value) or nil
        if steam then
            return steam
        end
    end

    local usernameOk, username = pcall(function() return playerObj:getUsername() end)
    if usernameOk and username and tostring(username) ~= "" and _G.getSteamIDFromUsername then
        local ok, value = pcall(function() return _G.getSteamIDFromUsername(username) end)
        local steam = ok and exactSteamText(value) or nil
        if steam then
            return steam
        end
    end

    if playerObj.getSteamID then
        local ok, value = pcall(function() return playerObj:getSteamID() end)
        local steam = ok and exactSteamText(value) or nil
        if steam then
            return steam
        end
    end

    return "unknown"
end

local function playerOnlineId(playerObj)
    if not playerObj or not playerObj.getOnlineID then
        return nil
    end
    local ok, value = pcall(function() return playerObj:getOnlineID() end)
    if ok and tonumber(value) then
        return tonumber(value)
    end
    return nil
end

local function playerKey(playerObj)
    if playerObj then
        local slot = tickCache(playerObj)
        if slot.key then
            return slot.key
        end
    end
    local steam = playerSteam(playerObj)
    local result = steam
    if result == "unknown" then
        result = playerName(playerObj)
    end
    if playerObj then
        tickCache(playerObj).key = result
    end
    return result
end

local function isStaff(playerObj)
    if not playerObj then
        return false
    end
    local slot = tickCache(playerObj)
    if slot.staff ~= nil then
        return slot.staff
    end
    local ok, allowed = pcall(function()
        local role = playerObj:getRole()
        return role and role:hasAdminPower()
    end)
    local result = ok and allowed == true
    slot.staff = result
    return result
end

local function hasCapability(playerObj, capability)
    if not playerObj or not capability then
        return false
    end
    local slot = tickCache(playerObj)
    slot.caps = slot.caps or {}
    local cached = slot.caps[capability]
    if cached ~= nil then
        return cached
    end
    local ok, allowed = pcall(function()
        local role = playerObj:getRole()
        return role and role:hasCapability(capability)
    end)
    local result = ok and allowed == true
    slot.caps[capability] = result
    return result
end

local function canUseTeleportPower(playerObj)
    return isStaff(playerObj)
        or hasCapability(playerObj, Capability.TeleportToCoordinates)
        or hasCapability(playerObj, Capability.TeleportToPlayer)
        or hasCapability(playerObj, Capability.TeleportPlayerToAnotherPlayer)
end

local function applySandboxConfig()
    if not SandboxVars or not SandboxVars.NoCheat then
        return
    end

    local vars = SandboxVars.NoCheat
    if vars.InsertWarnCount then
        NoCheat.Const.InsertWarnCount = tonumber(vars.InsertWarnCount) or NoCheat.Const.InsertWarnCount
    end
    if vars.TeleportWarnDistance then
        NoCheat.Const.TeleportWarnDistance = tonumber(vars.TeleportWarnDistance) or NoCheat.Const.TeleportWarnDistance
    end
    if vars.SkillHighTotalDelta then
        NoCheat.Const.SkillHighTotalDelta = tonumber(vars.SkillHighTotalDelta) or NoCheat.Const.SkillHighTotalDelta
    end
    if vars.SkillProfileMaxedCount then
        NoCheat.Const.SkillProfileMaxedCount = tonumber(vars.SkillProfileMaxedCount) or NoCheat.Const.SkillProfileMaxedCount
    end
    if vars.SkillProfileTotalLevels then
        NoCheat.Const.SkillProfileTotalLevels = tonumber(vars.SkillProfileTotalLevels) or NoCheat.Const.SkillProfileTotalLevels
    end
    if vars.SkillProfileLevelsPerHour then
        local rate = tonumber(vars.SkillProfileLevelsPerHour)
        if rate and rate > 0 then
            NoCheat.Const.SkillProfileLevelsPerHour = rate
        end
    end
    if vars.CarryAlertPercent then
        local percent = tonumber(vars.CarryAlertPercent)
        if percent and percent >= 100 then
            NoCheat.Const.CarryAlertRatio = percent / 100
        end
    end
    if vars.CarryJumpKg then
        NoCheat.Const.CarryJumpKg = tonumber(vars.CarryJumpKg) or NoCheat.Const.CarryJumpKg
    end
    if vars.OriginWeightKg then
        NoCheat.Const.OriginWeightKg = tonumber(vars.OriginWeightKg) or NoCheat.Const.OriginWeightKg
    end
    if vars.OriginUnexplainedKg then
        NoCheat.Const.OriginUnexplainedKg = tonumber(vars.OriginUnexplainedKg) or NoCheat.Const.OriginUnexplainedKg
    end
    if vars.KickNonSteam ~= nil then
        NoCheatServer.KickNonSteam = not (vars.KickNonSteam == false or tostring(vars.KickNonSteam) == "false")
    end
    if vars.ZombieBurstCount then
        local count = tonumber(vars.ZombieBurstCount)
        if count and count >= 5 then
            NoCheat.Const.ZombieBurstCount = count
        end
    end
    if vars.RuntimeAutoBan ~= nil then
        NoCheatServer.RuntimeAutoBan = not (vars.RuntimeAutoBan == false or tostring(vars.RuntimeAutoBan) == "false")
    end
    if vars.LogLevel ~= nil then
        local rank = tonumber(vars.LogLevel)
        if rank and rank >= 1 and rank <= 5 then
            NoCheatServer.MinLogRank = rank
        end
    end
end

local function writeLines(category, lines)
    category = NoCheat.categoryOrSystem(category)
    if type(lines) ~= "table" or #lines == 0 then
        return true
    end
    local path = NoCheat.Log.Root .. "/" .. dayText() .. "/" .. NoCheat.safeFilePart(category, 40) .. ".log"
    local writer, openError = NoCheat.openFileWriter(path, true)
    if not writer then
        print("[NoCheat][ERROR] Unable to open log file '" .. path .. "': " .. tostring(openError))
        return false
    end

    local okWrite, writeError = pcall(function()
        for i = 1, #lines do
            writer:write(lines[i] .. "\r\n")
        end
        writer:close()
    end)
    if not okWrite then
        pcall(function() writer:close() end)
        print("[NoCheat][ERROR] Unable to write log file '" .. path .. "': " .. tostring(writeError))
        return false
    end
    return true
end

local function flushLogQueue()
    local pending = NoCheatServer.PendingLogLines
    if #pending == 0 then
        return true
    end

    NoCheatServer.PendingLogLines = {}
    local grouped = {}
    for i = 1, #pending do
        local entry = pending[i]
        local category = NoCheat.categoryOrSystem(entry.category)
        grouped[category] = grouped[category] or {}
        grouped[category][#grouped[category] + 1] = entry.line
    end

    local maxLines = math.max(1, tonumber(NoCheat.Const.LogQueueMaxLines) or 500)
    for category, lines in pairs(grouped) do
        if not writeLines(category, lines) then
            for i = 1, #lines do
                if #NoCheatServer.PendingLogLines >= maxLines then
                    break
                end
                NoCheatServer.PendingLogLines[#NoCheatServer.PendingLogLines + 1] = {
                    category = category,
                    line = lines[i]
                }
            end
        end
    end

    return #NoCheatServer.PendingLogLines == 0
end

local function queueLine(category, line)
    NoCheatServer.PendingLogLines[#NoCheatServer.PendingLogLines + 1] = {
        category = NoCheat.categoryOrSystem(category),
        line = line
    }

    local maxLines = math.max(1, tonumber(NoCheat.Const.LogQueueMaxLines) or 500)
    if #NoCheatServer.PendingLogLines >= maxLines then
        flushLogQueue()
    end
end

local function shouldWriteAlert(category, kind, severity, fields)
    return severity == "high" or severity == "critical" or severity == "evidence" or fields.alert == true
end

local function shouldWriteField(value)
    if value == nil or value == false then
        return false
    end
    return NoCheat.safeText(value, 180) ~= ""
end

local function shouldRecord(severity, fields)
    if fields and fields.alert == true then
        return true
    end
    return (SeverityRank[severity] or 1) >= NoCheatServer.MinLogRank
end

local function emit(playerObj, category, kind, severity, detail, fields)
    if suppressLogsForPlayer(playerObj) then
        return
    end

    category = NoCheat.categoryOrSystem(category)
    severity = NoCheat.safeText(severity or "info", 24):lower()

    if not shouldRecord(severity, fields) then
        return
    end
    kind = NoCheat.safeText(kind or "event", 80)
    detail = NoCheat.safeText(detail or "", NoCheat.Const.ClientReportMaxText)
    fields = fields or {}

    local at = now()
    local actor = playerName(playerObj)
    local access = playerAccess(playerObj)
    local steam = playerSteam(playerObj)
    local pos = NoCheat.getPositionText(playerObj)

    -- Client-reported id, kept in its own field.  It is useful for a human
    -- cross-check but must never drive an automatic ban: the client that sent
    -- it is the one under suspicion.
    local steamHint = nil
    if steam == "unknown" then
        steamHint = NoCheatServer.SteamHints[actor]
    end

    local parts = {
        "[NO_CHEAT]",
        "[" .. timeText(at) .. "]",
        "[" .. severity:upper() .. "]",
        "[category=" .. category .. "]",
        "[kind=" .. kind .. "]",
        "[actor=" .. actor .. "]",
        "[access=" .. access .. "]",
        "[steam=" .. steam .. "]",
        "[pos=" .. pos .. "]"
    }

    if steamHint then
        parts[#parts + 1] = "[steamHint=" .. steamHint .. "]"
    end

    for key, value in pairs(fields) do
        if shouldWriteField(value) then
            parts[#parts + 1] = "[" .. NoCheat.safeText(key, 40) .. "=" .. NoCheat.safeText(value, 180) .. "]"
        end
    end

    if detail ~= "" then
        parts[#parts + 1] = "[detail=" .. detail .. "]"
    end

    local line = table.concat(parts, "")
    queueLine(category, line)

    local isAlert = shouldWriteAlert(category, kind, severity, fields)
    if isAlert then
        queueLine(NoCheat.Log.AlertFile, line)
    end

    if NoCheatBridge then
        NoCheatBridge.push({
            at = at,
            time = timeText(at),
            category = category,
            kind = kind,
            severity = severity,
            detail = detail,
            alert = isAlert,
            actor = actor,
            access = access,
            steam = steam,
            steamHint = steamHint,
            pos = pos,
            onlineId = playerOnlineId(playerObj),
            fields = fields
        })
    end
end

local function markSignalAndCorrelate(playerObj, category, kind, severity)
    local key = playerKey(playerObj)
    local at = now()
    NoCheatServer.RecentSignals[key] = NoCheatServer.RecentSignals[key] or {}
    local bucket = NoCheatServer.RecentSignals[key]

    if category == "insert" then
        bucket.lastInsertAt = at
        return
    end

    if category == "ether" and kind == "ether_menu_key_pressed" then
        bucket.lastEtherMenuKeyAt = at
        return
    end

    if bucket.lastInsertAt and (at - bucket.lastInsertAt) <= NoCheat.Const.InsertCorrelationSeconds then
        local correlationKey = tostring(category) .. ":" .. tostring(kind)
        local correlatedAt = tonumber(bucket[correlationKey]) or 0
        if correlatedAt < bucket.lastInsertAt then
            bucket[correlationKey] = at
            emit(playerObj, "insert", "insert_correlated_signal", "high",
                "Insert key was reported before another suspicious event.",
                {
                    correlatedCategory = category,
                    correlatedKind = kind,
                    secondsSinceInsert = at - bucket.lastInsertAt,
                    sourceSeverity = severity,
                    alert = true
                }
            )
        end
    end


    if bucket.lastEtherMenuKeyAt and (at - bucket.lastEtherMenuKeyAt) <= NoCheat.Const.InsertCorrelationSeconds then
        local correlationKey = "menu:" .. tostring(category) .. ":" .. tostring(kind)
        local correlatedAt = tonumber(bucket[correlationKey]) or 0
        if correlatedAt < bucket.lastEtherMenuKeyAt then
            bucket[correlationKey] = at
            emit(playerObj, "ether", "ether_menu_key_correlated_signal", "high",
                "F1 menu key was reported before another suspicious event.",
                {
                    correlatedCategory = category,
                    correlatedKind = kind,
                    secondsSinceMenuKey = at - bucket.lastEtherMenuKeyAt,
                    sourceSeverity = severity,
                    alert = true
                }
            )
        end
    end
end

local function effectLogReady(playerObj, kind, repeatSeconds)
    local key = playerKey(playerObj) .. ":" .. kind
    local at = now()
    local last = NoCheatServer.EffectLastLogged[key] or 0
    if (at - last) < repeatSeconds then
        return false
    end
    NoCheatServer.EffectLastLogged[key] = at
    return true
end

local function clientCooldownKey(playerObj, kind, args)
    local extra = ""
    if type(args) == "table" then
        extra = tostring(args.signature or args.power or args.action or args.item or "")
        if args.enabled ~= nil then
            extra = extra .. ":" .. tostring(args.enabled)
        end
    end
    return playerKey(playerObj) .. ":" .. tostring(kind) .. ":" .. extra
end

local function clientCooldownOk(playerObj, kind, args)
    local key = clientCooldownKey(playerObj, kind, args)
    local at = now()
    local last = NoCheatServer.ClientCooldowns[key] or 0
    if (at - last) < NoCheat.Const.ClientReportCooldownSeconds then
        return false
    end
    NoCheatServer.ClientCooldowns[key] = at
    return true
end

local function emitRateLimitSummary(playerObj, bucket)
    if not bucket or (tonumber(bucket.dropped) or 0) <= 0 then
        return
    end
    emit(playerObj, "system", "client_report_rate_limited", "warn",
        "Excess client reports were ignored to protect server performance.", {
            dropped = bucket.dropped,
            windowSeconds = NoCheat.Const.ClientReportRateWindowSeconds,
            limit = NoCheat.Const.ClientReportRateMaxCount,
            serverConfirmed = "true",
            alert = false
        })
    bucket.dropped = 0
end

local function globalClientRateOk(playerObj)
    local key = playerKey(playerObj)
    local at = now()
    local windowSeconds = math.max(1, tonumber(NoCheat.Const.ClientReportRateWindowSeconds) or 10)
    local maxCount = math.max(1, tonumber(NoCheat.Const.ClientReportRateMaxCount) or 30)
    local bucket = NoCheatServer.ClientRateLimits[key]

    if not bucket or (at - bucket.startedAt) >= windowSeconds then
        if bucket then
            emitRateLimitSummary(playerObj, bucket)
        end
        bucket = {
            startedAt = at,
            count = 0,
            dropped = 0
        }
        NoCheatServer.ClientRateLimits[key] = bucket
    end

    if bucket.count >= maxCount then
        bucket.dropped = bucket.dropped + 1
        return false
    end

    bucket.count = bucket.count + 1
    return true
end

local function getArgsText(args, key, maxLen)
    if type(args) ~= "table" then
        return ""
    end
    return NoCheat.safeText(args[key], maxLen)
end

local function getArgsBool(args, key)
    if type(args) ~= "table" then
        return false
    end
    return args[key] == true or tostring(args[key]) == "true"
end

local function powerTransitionKey(playerObj, power, enabled)
    return playerKey(playerObj) .. ":" .. tostring(power) .. ":" .. NoCheat.boolText(enabled)
end

local function readPowerState(playerObj, power)
    local spec = NoCheat.AdminPowerSpecs[power]
    local method = spec and spec.getter
    if not playerObj or not method or not playerObj[method] then
        return nil
    end
    local ok, value = pcall(function()
        return playerObj[method](playerObj)
    end)
    if not ok then
        return nil
    end
    return value == true or tostring(value) == "true"
end

local function powerAuthorized(playerObj, power)
    return hasCapability(playerObj, PowerCapabilities[power])
end

-- One unauthorized power alone stays a manual alert.  Two or more distinct
-- ones inside the window are what a cheat menu looks like, and that raises an
-- auto_ban_requested event for the external forwarder to act on.  The state
-- is kept across reconnects on purpose: relogging must not reset the count.
local function recordUnauthorizedPower(playerObj, power)
    local key = playerKey(playerObj)
    local at = now()
    local windowSeconds = NoCheat.Const.AutoBanPowerWindowSeconds
    local state = NoCheatServer.UnauthorizedPowers[key] or { powers = {}, requestedAt = 0 }
    state.lastAt = at

    local group = NoCheat.AutoBanPowerGroups[power] or power
    state.powers[group] = at

    local names = {}
    for name, seenAt in pairs(state.powers) do
        if (at - seenAt) <= windowSeconds then
            names[#names + 1] = name
        else
            state.powers[name] = nil
        end
    end
    NoCheatServer.UnauthorizedPowers[key] = state

    if #names < NoCheat.Const.AutoBanPowerMinDistinct then
        return
    end
    if (at - state.requestedAt) < NoCheat.Const.AutoBanRepeatSeconds then
        return
    end
    state.requestedAt = at
    table.sort(names)

    emit(playerObj, "admin_power", "auto_ban_requested", "evidence",
        "Multiple distinct unauthorized admin powers were enabled; automatic ban requested.",
        {
            powers = table.concat(names, ","),
            distinctPowers = #names,
            windowSeconds = windowSeconds,
            autoBan = true,
            alert = true
        }
    )
end

local function emitPowerTransition(playerObj, power, enabled, source, serverConfirmed, durationSeconds, clientSource)
    local spec = NoCheat.AdminPowerSpecs[power]
    if not spec then
        return
    end

    local authorized = powerAuthorized(playerObj, power)
    local severity = "info"
    local alert = false
    if enabled then
        if not authorized then
            severity = "critical"
            alert = true
        elseif spec.alertWhenAuthorized then
            severity = "high"
            alert = true
        else
            severity = "warn"
        end
    end

    local kind = enabled and "admin_power_enabled" or "admin_power_disabled"
    emit(playerObj, spec.category, kind, severity,
        enabled and "Admin or cheat power changed to enabled." or "Admin or cheat power changed to disabled.",
        {
            power = power,
            enabled = NoCheat.boolText(enabled),
            authorized = NoCheat.boolText(authorized),
            capability = spec.capability,
            source = source,
            clientSource = clientSource,
            serverConfirmed = NoCheat.boolText(serverConfirmed),
            durationSeconds = durationSeconds,
            alert = alert
        }
    )

    NoCheatServer.PowerLastTransitions[powerTransitionKey(playerObj, power, enabled)] = now()
    if enabled then
        markSignalAndCorrelate(playerObj, spec.category, kind, severity)
        if not authorized then
            recordUnauthorizedPower(playerObj, power)
        end
    end
end

local function inspectAdminPowers()
    if not getOnlinePlayers then
        return
    end

    local players = getOnlinePlayers()
    local at = now()
    if players then
        local first, last = sliceRange("adminPower", players:size(), NoCheat.Const.AdminPowerSlices)
        for i = first, last do
            local playerObj = players:get(i)
            if playerObj then
                local key = playerKey(playerObj)
                local snapshot = NoCheatServer.PowerSnapshots[key] or {
                    states = {},
                    enabledAt = {}
                }

                for power, _ in pairs(NoCheat.AdminPowerSpecs) do
                    local current = readPowerState(playerObj, power)
                    local previous = snapshot.states[power]
                    if current ~= nil then
                        local changed = previous ~= nil and previous ~= current
                        local initiallyEnabled = previous == nil and current == true
                        if changed or initiallyEnabled then
                            local durationSeconds = nil
                            if current then
                                snapshot.enabledAt[power] = at
                            else
                                local enabledAt = snapshot.enabledAt[power]
                                if enabledAt then
                                    durationSeconds = math.max(0, at - enabledAt)
                                end
                                snapshot.enabledAt[power] = nil
                            end

                            local transitionKey = powerTransitionKey(playerObj, power, current)
                            local pending = NoCheatServer.PendingPowerReports[transitionKey]
                            NoCheatServer.PendingPowerReports[transitionKey] = nil
                            emitPowerTransition(
                                playerObj,
                                power,
                                current,
                                initiallyEnabled and "server_initial_state" or "server_state_transition",
                                true,
                                durationSeconds,
                                pending and pending.source or nil
                            )
                        end
                        snapshot.states[power] = current
                    end
                end

                NoCheatServer.PowerSnapshots[key] = snapshot
            end
        end
    end

    local stale = {}
    for transitionKey, pending in pairs(NoCheatServer.PendingPowerReports) do
        if (at - pending.at) >= NoCheat.Const.AdminPowerClientFallbackSeconds then
            stale[#stale + 1] = transitionKey
        end
    end
    for i = 1, #stale do
        local transitionKey = stale[i]
        local pending = NoCheatServer.PendingPowerReports[transitionKey]
        NoCheatServer.PendingPowerReports[transitionKey] = nil
        if pending and pending.playerObj then
            emitPowerTransition(
                pending.playerObj,
                pending.power,
                pending.enabled,
                "client_report_fallback",
                false,
                nil,
                pending.source
            )
        end
    end
end

local function processInsert(playerObj, args)
    local key = playerKey(playerObj)
    local at = now()
    local events = NoCheatServer.InsertEvents[key] or {}
    local fresh = {}
    for i = 1, #events do
        if (at - events[i]) <= NoCheat.Const.InsertWindowSeconds then
            fresh[#fresh + 1] = events[i]
        end
    end
    fresh[#fresh + 1] = at
    NoCheatServer.InsertEvents[key] = fresh

    local severity = "info"
    local alert = false
    if #fresh >= NoCheat.Const.InsertWarnCount then
        severity = "high"
        alert = true
    end

    emit(playerObj, "insert", "insert_pressed", severity,
        "Client reported Insert key.",
        {
            countInWindow = #fresh,
            windowSeconds = NoCheat.Const.InsertWindowSeconds,
            keyCode = getArgsText(args, "keyCode", 20),
            alert = alert
        }
    )
    markSignalAndCorrelate(playerObj, "insert", "insert_pressed", severity)
end

-- Exact menu globals have no legitimate use, so they request an automatic ban.
-- The API scan stays a manual alert: its weak names can collide with other mods.
local EtherAutoBanKinds = {
    ether_detected = true,
    ether_panel_open = true,
    ether_globals_detected = true
}

local function processEther(playerObj, kind, args)
    local detail = getArgsText(args, "detail", 220)
    local signature = getArgsText(args, "signature", 120)
    emit(playerObj, "ether", kind, "evidence", detail, {
        signature = signature,
        source = getArgsText(args, "source", 80),
        autoBan = EtherAutoBanKinds[kind] or nil,
        alert = true
    })
    markSignalAndCorrelate(playerObj, "ether", kind, "evidence")
end

local function processEtherMenuKey(playerObj, args)
    emit(playerObj, "ether", "ether_menu_key_pressed", "info",
        "Client reported the default F1 key used by the referenced menu.", {
            keyCode = getArgsText(args, "keyCode", 20),
            source = getArgsText(args, "source", 80),
            alert = false
        })
    markSignalAndCorrelate(playerObj, "ether", "ether_menu_key_pressed", "info")
end

-- Sources the client names itself.  Exact injector names have no legitimate
-- owner, so they are evidence and may request a ban.  A native function in a
-- timed-action slot is also evidence but stays manual: how Kahlua prints a
-- native function has not been checked in game.  A plain Lua function that
-- differs from its load-time value is just another mod hooking late: logged.
local RuntimeStrongSources = {
    global_scan = true,
    global_prefix_scan = true,
    menu_option = true,
    function_swap_class = true
}

local function processRuntimeInjection(playerObj, args)
    if not NoCheat.isRuntimeSignaturesEnabled() then
        return
    end
    local source = getArgsText(args, "source", 80)
    local strong = RuntimeStrongSources[source] == true
    local native = source == "function_swap_native"
    local severity = (strong or native) and "evidence" or "warn"
    emit(playerObj, "injection", "injected_runtime_detected", severity,
        getArgsText(args, "detail", 220), {
            signature = getArgsText(args, "signature", 120),
            source = source,
            autoBan = (strong and NoCheatServer.RuntimeAutoBan) or nil,
            alert = strong or native
        })
    markSignalAndCorrelate(playerObj, "injection", "injected_runtime_detected", severity)
end

local function processAvoidDamage(playerObj, args)
    local authorized = hasCapability(playerObj, Capability.ToggleGodModHimself)
    local severity = authorized and "warn" or "evidence"
    emit(playerObj, "godmode", "persistent_avoid_damage", severity,
        "Client observed avoidDamage enabled across consecutive samples.", {
            samples = getArgsText(args, "samples", 20),
            sampleSeconds = getArgsText(args, "sampleSeconds", 20),
            source = getArgsText(args, "source", 80),
            authorized = NoCheat.boolText(authorized),
            serverConfirmed = "false",
            alert = not authorized
        })
    markSignalAndCorrelate(playerObj, "godmode", "persistent_avoid_damage", severity)
end

local function processClientIntegrity(playerObj, kind, args)
    local key = playerKey(playerObj)
    local at = now()
    local state = NoCheatServer.ClientIntegrity[key] or { firstSeen = at }
    state.lastSeen = at
    state.missingLoggedAt = nil
    if kind == "client_ready" and state.ready ~= true then
        state.ready = true
        emit(playerObj, "system", "client_logger_ready", "info", "Client logger reported ready.", {
            source = getArgsText(args, "source", 80)
        })
    end
    NoCheatServer.ClientIntegrity[key] = state
end

local function processAdminPower(playerObj, args)
    local power = getArgsText(args, "power", 80)
    if not NoCheat.AdminPowerSpecs[power] or args.enabled == nil then
        return
    end

    local enabled = getArgsBool(args, "enabled")
    local transitionKey = powerTransitionKey(playerObj, power, enabled)
    local lastTransition = NoCheatServer.PowerLastTransitions[transitionKey] or 0
    if (now() - lastTransition) <= NoCheat.Const.AdminPowerClientFallbackSeconds then
        return
    end
    NoCheatServer.PendingPowerReports[transitionKey] = {
        at = now(),
        playerObj = playerObj,
        power = power,
        enabled = enabled,
        source = getArgsText(args, "source", 80)
    }
end

local function processItemSpawn(playerObj, args)
    local authorized = hasCapability(playerObj, Capability.AddItem)
    local severity = authorized and "warn" or "critical"
    local alert = not authorized
    emit(playerObj, "item_spawn", "admin_item_spawn", severity,
        "Client admin item spawn hook fired.",
        {
            item = getArgsText(args, "item", 120),
            count = getArgsText(args, "count", 20),
            target = getArgsText(args, "target", 80),
            source = getArgsText(args, "source", 80),
            authorized = NoCheat.boolText(authorized),
            capability = "AddItem",
            alert = alert
        }
    )
    markSignalAndCorrelate(playerObj, "item_spawn", "admin_item_spawn", severity)
end

local function processTeleportUi(playerObj, args)
    local authorized = hasCapability(playerObj, Capability.TeleportToCoordinates)
    local severity = authorized and "warn" or "critical"
    local alert = not authorized
    emit(playerObj, "teleport", "admin_teleport_ui", severity,
        "Client teleport UI hook fired.",
        {
            fromPos = getArgsText(args, "fromPos", 80),
            toPos = getArgsText(args, "toPos", 80),
            source = getArgsText(args, "source", 80),
            authorized = NoCheat.boolText(authorized),
            capability = "TeleportToCoordinates",
            alert = alert
        }
    )
    markSignalAndCorrelate(playerObj, "teleport", "admin_teleport_ui", severity)
end

local function canonicalVehicleRef(value)
    local text = NoCheat.safeText(value, 120)
    local id = text:match("id=([%-]?%d+)")
    return id or text
end

local function vehicleActionText(action, vehicle, part)
    local vehicleText = vehicle ~= "" and ("vehicle #" .. vehicle) or "vehicle"
    if action == "repair_vehicle" then
        return "repaired " .. vehicleText
    end
    if action == "repair_part" then
        return "repaired " .. (part ~= "" and part or "part") .. " on " .. vehicleText
    end
    if action == "set_part_condition" then
        return "changed " .. (part ~= "" and part or "part") .. " condition on " .. vehicleText
    end
    if action == "set_content_amount" then
        return "changed container amount on " .. vehicleText
    end
    if action == "set_rust" then
        return "changed rust on " .. vehicleText
    end
    if action == "remove_vehicle" then
        return "removed " .. vehicleText
    end
    if action == "hotwire" then
        return "hotwired " .. vehicleText
    end
    if action == "get_key" then
        return "got key for " .. vehicleText
    end
    return action .. " on " .. vehicleText
end

local function vehicleOriginText(source, serverConfirmed)
    if serverConfirmed == true and tostring(source):find("^OnClientCommand:vehicle%.") then
        return "vanilla_server_command"
    end
    if serverConfirmed == true then
        return "server_confirmed"
    end
    return "client_report_hook"
end

-- The vanilla mechanics UI uses vehicle.setContainerContentAmount to inflate
-- tyres.  A full tyre is 35, so this command alone is not evidence of a cheat.
-- Keep the exemption deliberately narrow: other containers (fuel, water, etc.)
-- and out-of-range tyre values continue through the anti-cheat path.
local function isVanillaTyreInflation(action, part, value, serverConfirmed)
    if action ~= "set_content_amount" or serverConfirmed ~= true then
        return false
    end

    if type(part) ~= "string" or not part:match("^Tire") then
        return false
    end

    local amount = tonumber(value)
    return amount ~= nil and amount >= 0 and amount <= 35
end

local function emitVehicleAction(playerObj, action, vehicle, part, value, source, serverConfirmed)
    if not NoCheat.VehicleActions[action] then
        return
    end

    vehicle = canonicalVehicleRef(vehicle)
    part = NoCheat.safeText(part, 80)
    local eventKey = playerKey(playerObj) .. ":" .. action .. ":" .. vehicle .. ":" .. part
    local at = now()
    local last = NoCheatServer.VehicleLastEvents[eventKey] or 0
    if (at - last) < NoCheat.Const.ClientReportCooldownSeconds then
        return
    end
    NoCheatServer.VehicleLastEvents[eventKey] = at

    if isVanillaTyreInflation(action, part, value, serverConfirmed) then
        return
    end

    local authorized = hasCapability(playerObj, Capability.UseMechanicsCheat)
    local severity = authorized and "warn" or "critical"
    local alert = not authorized
    if LowSignalVehicleActions[action] then
        severity = "warn"
        alert = false
    end
    local origin = vehicleOriginText(source, serverConfirmed)
    local actionText = vehicleActionText(action, vehicle, part)
    local kind = authorized and "vehicle_admin_action" or "vehicle_cheat"
    local detail = authorized
        and ("Authorized admin " .. actionText .. " via " .. origin .. ".")
        or ("UNAUTHORIZED vehicle action: " .. actionText .. " via " .. origin .. ".")

    emit(playerObj, "vehicle_repair", kind, severity,
        detail,
        {
            action = action,
            vehicle = vehicle,
            part = part,
            value = NoCheat.safeText(value, 80),
            origin = origin,
            authorized = NoCheat.boolText(authorized),
            source = NoCheat.safeText(source, 80),
            alert = alert
        }
    )
    markSignalAndCorrelate(playerObj, "vehicle_repair", kind, severity)
end

local function processVehicleCheat(playerObj, args)
    emitVehicleAction(
        playerObj,
        getArgsText(args, "action", 80),
        getArgsText(args, "vehicle", 120),
        getArgsText(args, "part", 80),
        getArgsText(args, "value", 80),
        getArgsText(args, "source", 80),
        false
    )
end

local function processVanillaVehicleCommand(commandName, playerObj, args)
    local action = VehicleCommandActions[commandName]
    if not action or type(args) ~= "table" then
        return
    end
    local value = args.condition or args.amount or args.rust or args.hotwired or ""
    emitVehicleAction(
        playerObj,
        action,
        args.vehicle,
        args.part,
        value,
        "OnClientCommand:vehicle." .. commandName,
        true
    )
end

-- StormTransfer replaces vanilla item transfers with one client command per
-- item: { itemId, srcContainerRef, destContainerRef }.  The refs name the real
-- container - "player", "bag:<itemId>", "object:x:y:z:obj:cont",
-- "vehicle:id:part", "worlditem:x:y:z:obj", "floorItem:x:y:z:id", "floor".
-- The server's cmd log keeps only the command name, so this is the one place
-- where provenance survives.  Production peaks at ~7 transfers per second for
-- the whole server; each costs a counter bump, plus one small table when the
-- item goes into the player.  Refs are client-supplied, hence the length cap.
local function refText(value)
    return string.sub(tostring(value or "?"), 1, 60)
end

-- A bag in the player's inventory counts toward the main weight, so a move
-- between two player-side refs changes nothing and is not "inbound".
local function isPlayerSideRef(ref)
    return ref == "player" or string.sub(ref, 1, 4) == "bag:"
end

-- Detector: an item arriving while the inventory already sits above the alert
-- ratio.  The weight comes from the last carry sample (at most 5 s old), so
-- this adds no inventory read.  Whether the cap was bypassed by a cheat or by
-- a batching bug in the transfer mod, this names the transfer that got in.
local function checkOverweightTransfer(playerObj, key, src, dest, itemId)
    local carry = NoCheatServer.CarryStates[key]
    if not carry or not carry.lastWeight or not carry.lastLimit then
        return
    end
    local ratio = carry.lastWeight / carry.lastLimit
    if ratio < NoCheat.Const.CarryAlertRatio then
        return
    end
    if hasCapability(playerObj, Capability.ToggleUnlimitedCarry) then
        return
    end
    if not effectLogReady(playerObj, "transfer_into_overweight_inventory", NoCheat.Const.CarryJumpRepeatSeconds) then
        return
    end
    -- Log only: a transfer is a recorded source, so this is never the cheat
    -- itself; it stays as context next to an origin alert.
    emit(playerObj, "inventory", "transfer_into_overweight_inventory", "warn",
        "An item was transferred into an inventory already above the alert ratio.",
        {
            weight = string.format("%.1f", carry.lastWeight),
            capacity = string.format("%.1f", carry.lastLimit),
            ratio = string.format("%.2fx", ratio),
            src = NoCheat.safeText(src, 60),
            dest = NoCheat.safeText(dest, 60),
            itemId = itemId and tostring(itemId) or nil,
            weightAgeSeconds = now() - (carry.lastAt or now()),
            alert = false
        }
    )
end

local function recordTransfer(playerObj, args)
    local key = playerKey(playerObj)
    local src = refText(args.srcContainerRef)
    local dest = refText(args.destContainerRef)

    local ledger = NoCheatServer.TransferLedger[key]
    if not ledger then
        ledger = { name = playerName(playerObj), playerObj = playerObj, total = 0, pairs = {}, pairCount = 0, otherPairs = 0 }
        NoCheatServer.TransferLedger[key] = ledger
    end
    ledger.total = ledger.total + 1
    local pair = src .. ">" .. dest
    if ledger.pairs[pair] then
        ledger.pairs[pair] = ledger.pairs[pair] + 1
    elseif ledger.pairCount < 50 then
        ledger.pairs[pair] = 1
        ledger.pairCount = ledger.pairCount + 1
    else
        ledger.otherPairs = ledger.otherPairs + 1
    end

    if not isPlayerSideRef(dest) or isPlayerSideRef(src) then
        return
    end

    local at = now()
    local itemId = tonumber(args.itemId)
    local recent = NoCheatServer.TransferRecent[key]
    if not recent then
        recent = {}
        NoCheatServer.TransferRecent[key] = recent
    end
    while recent[1] and ((at - recent[1].at) > NoCheat.Const.TransferExplainSeconds
        or #recent >= NoCheat.Const.TransferRecentMax) do
        table.remove(recent, 1)
    end
    recent[#recent + 1] = { at = at, itemId = itemId, src = src }

    -- Item-level source for inspectOrigin; kept longer than TransferRecent
    -- because a 0 kg item put in a bag is only seen by the periodic census.
    if itemId then
        local ids = NoCheatServer.TransferIds[key]
        if not ids then
            ids = {}
            NoCheatServer.TransferIds[key] = ids
        end
        ids[itemId] = at
    end

    checkOverweightTransfer(playerObj, key, src, dest, itemId)
end

-- Other client commands, kept only as context for a weight jump: a mod shop
-- purchase or a furniture pickup explains weight that no transfer does.
local function recordCommand(playerObj, moduleName, commandName)
    local key = playerKey(playerObj)
    local ring = NoCheatServer.RecentCommands[key]
    if not ring then
        ring = { nextSlot = 1 }
        NoCheatServer.RecentCommands[key] = ring
    end
    local name = refText(moduleName) .. "." .. refText(commandName)
    ring[ring.nextSlot] = { at = now(), name = name }
    ring.nextSlot = (ring.nextSlot % NoCheat.Const.RecentCommandsMax) + 1

    -- Kept apart from the ring: a respawn sends a dozen commands at once and
    -- would push the explaining one out of it.
    if NoCheat.TeleportExplainCommands[name] then
        NoCheatServer.TeleportExplain[key] = { at = now(), name = name }
    end
    if NoCheatServer.OriginConfig.commands[name] then
        NoCheatServer.OriginExplain[key] = { at = now(), name = name }
    end
end

local function flushTransferLedger()
    local ledgers = NoCheatServer.TransferLedger
    NoCheatServer.TransferLedger = {}
    local stamp = timeText(now())
    local limit = NoCheat.Const.TransferSummaryPairs

    for _, ledger in pairs(ledgers) do
        if ledger.total > 0 and not NoCheatServer.SuppressedLogUsernames[tostring(ledger.name):lower()] then
            local list = {}
            for pair, count in pairs(ledger.pairs) do
                list[#list + 1] = { pair = pair, count = count }
            end
            table.sort(list, function(a, b) return a.count > b.count end)

            local top = {}
            for i = 1, math.min(#list, limit) do
                top[#top + 1] = NoCheat.safeText(list[i].pair, 130) .. "=" .. tostring(list[i].count)
            end
            local rest = math.max(0, #list - limit)
            if rest > 0 or ledger.otherPairs > 0 then
                top[#top + 1] = "outros=" .. tostring(rest + ledger.otherPairs)
            end

            queueLine("transfer", table.concat({
                "[NO_CHEAT]",
                "[" .. stamp .. "]",
                "[INFO]",
                "[category=transfer]",
                "[kind=transfer_summary]",
                "[actor=" .. tostring(ledger.name) .. "]",
                "[pos=" .. NoCheat.getPositionText(ledger.playerObj) .. "]",
                "[transfers=" .. tostring(ledger.total) .. "]",
                "[windowSeconds=" .. tostring(NoCheat.Const.TransferFlushSeconds) .. "]",
                "[pairs=" .. table.concat(top, ", ") .. "]"
            }, ""))
        end
    end
end

local function onClientCommand(moduleName, commandName, playerObj, args)
    if not NoCheat.isEnabled() then
        return
    end
    -- Bookkeeping only; it must never be able to break the dispatch below or
    -- another mod's handler, hence the pcall.
    if playerObj and moduleName ~= NoCheat.Net.Module then
        if moduleName == "StormTransfer" then
            if commandName == "transferItem" and type(args) == "table" then
                pcall(recordTransfer, playerObj, args)
            end
        else
            pcall(recordCommand, playerObj, moduleName, commandName)
        end
    end
    if moduleName == "vehicle" and playerObj and VehicleCommandActions[commandName] then
        if globalClientRateOk(playerObj) then
            processVanillaVehicleCommand(commandName, playerObj, args)
        end
    end
    if moduleName ~= NoCheat.Net.Module or commandName ~= NoCheat.Net.ReportCommand then
        return
    end
    if not playerObj or type(args) ~= "table" then
        return
    end

    local kind = getArgsText(args, "kind", 80)
    if not NoCheat.ClientKinds[kind] then
        return
    end

    local hint = getArgsText(args, "steamHint", 40)
    if hint ~= "" and hint:match("^%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d$") then
        NoCheatServer.SteamHints[playerName(playerObj)] = hint
    end
    if not globalClientRateOk(playerObj) then
        return
    end
    if not clientCooldownOk(playerObj, kind, args) then
        return
    end

    if kind == "insert_pressed" then
        processInsert(playerObj, args)
        return
    end

    if kind == "ether_detected" or kind == "ether_panel_open" or kind == "ether_globals_detected" or kind == "ether_api_detected" then
        processEther(playerObj, kind, args)
        return
    end

    if kind == "ether_menu_key_pressed" then
        processEtherMenuKey(playerObj, args)
        return
    end

    if kind == "avoid_damage_persistent" then
        processAvoidDamage(playerObj, args)
        return
    end

    if kind == "injected_runtime_detected" then
        processRuntimeInjection(playerObj, args)
        return
    end

    if kind == "client_ready" or kind == "client_heartbeat" then
        processClientIntegrity(playerObj, kind, args)
        return
    end

    if kind == "unexpected_globals" then
        local added = tonumber(getArgsText(args, "added", 20)) or 0
        local suspicious = getArgsText(args, "suspicious", 10) == "true"
        -- Only a name no mod would choose alerts.  Batch size alone did not
        -- hold up: all 12 cluster alerts of 2026-09-29..10-02 were the same
        -- few mod leaks (contextMenu/randomTrack, overlayDirtSprite...) seen
        -- on many players.  Clusters stay in the log as research material.
        local strong = suspicious
        emit(playerObj, "cheat_menu", "unexpected_globals", strong and "high" or "warn",
            "Globals appeared in the client Lua state long after load.", {
                signature = getArgsText(args, "signature", 300),
                added = added,
                suspicious = suspicious and "true" or "false",
                source = getArgsText(args, "source", 80),
                alert = strong
            })
        if strong then
            markSignalAndCorrelate(playerObj, "cheat_menu", "unexpected_globals", "high")
        end
        return
    end

    if kind == "client_hook_error" then
        emit(playerObj, "system", "client_hook_error", "warn",
            "A client detector raised an error and stopped running.", {
                hook = getArgsText(args, "hook", 80),
                error = getArgsText(args, "error", 200),
                alert = true
            })
        return
    end

    if kind == "admin_power_toggle" then
        processAdminPower(playerObj, args)
        return
    end

    if kind == "admin_item_spawn" then
        processItemSpawn(playerObj, args)
        return
    end

    if kind == "admin_teleport_ui" then
        processTeleportUi(playerObj, args)
        return
    end

    if kind == "vehicle_cheat" then
        processVehicleCheat(playerObj, args)
        return
    end

    if DangerousClientKinds[kind] then
        emit(playerObj, "system", "unhandled_client_report", "warn", "Known report kind was not handled.", {
            kind = kind
        })
    end
end

-- Resolving the perk table cost three bridge calls per perk per player per
-- sweep.  The table is identical for every player and never changes, so it is
-- built once and only the levels are read afterwards.
local function perkList()
    if NoCheatServer.PerkCache then
        return NoCheatServer.PerkCache
    end
    if not Perks or not PerkFactory then
        return nil
    end

    local okMax, maxIndex = pcall(function() return Perks.getMaxIndex() end)
    if not okMax or not maxIndex then
        return nil
    end

    local list = {}
    for i = 0, maxIndex - 1 do
        local okPerk, perkEnum, perk = pcall(function()
            local enumValue = Perks.fromIndex(i)
            return enumValue, PerkFactory.getPerk(enumValue)
        end)
        if okPerk and perkEnum and perk then
            local okName, name = pcall(function()
                if perk.getType then
                    return tostring(perk:getType())
                end
                if perk.getName then
                    return tostring(perk:getName())
                end
                return tostring(i)
            end)
            if okName and name then
                list[#list + 1] = { enum = perkEnum, name = name }
            end
        end
    end

    if #list == 0 then
        return nil
    end
    NoCheatServer.PerkCache = list
    return list
end

local function buildSkillSnapshot(playerObj)
    local snapshot = {}
    local perks = perkList()
    if not playerObj or not perks then
        return snapshot
    end

    for i = 1, #perks do
        local entry = perks[i]
        local okLevel, level = pcall(function()
            return playerObj:getPerkLevel(entry.enum)
        end)
        if okLevel and tonumber(level) then
            snapshot[entry.name] = tonumber(level)
        end
    end

    return snapshot
end

-- SurvivalJournalZ assigns a distinct characterId to every new life.  Skill
-- snapshots are keyed by Steam/user, so comparing snapshots across two lives
-- would otherwise turn a legitimate journal restoration into a rapid-XP alert.
local function survivalJournalLifeId(playerObj)
    if not playerObj then
        return ""
    end

    local ok, lifeId = pcall(function()
        local modData = playerObj:getModData()
        local journalData = modData and modData["SurvivalJournalZ"]
        return journalData and journalData.characterId or ""
    end)
    if not ok then
        return ""
    end
    return NoCheat.safeText(lifeId, 120)
end

local function updateSkillSnapshot(playerObj, key, at, levels)
    NoCheatServer.SkillSnapshots[key] = {
        at = at or now(),
        levels = levels or buildSkillSnapshot(playerObj),
        lifeId = survivalJournalLifeId(playerObj)
    }
end

-- Accept a server-authorized bulk skill mutation without creating a blind
-- grace window.  Replacing the baseline immediately means only the mutation
-- that has already been validated by the integrating server mod is ignored.
function NoCheatServer.acceptSkillBaseline(playerObj, details)
    if not playerObj then
        return false
    end

    details = type(details) == "table" and details or {}
    local key = playerKey(playerObj)
    local levels = buildSkillSnapshot(playerObj)
    updateSkillSnapshot(playerObj, key, now(), levels)

    emit(playerObj, "skill_level", "authorized_skill_recovery", "info",
        "Server-authorized skill recovery updated the anti-cheat baseline.",
        {
            source = NoCheat.safeText(details.source or "trusted_server_mod", 80),
            action = NoCheat.safeText(details.action or "skill_recovery", 80),
            recoveredXP = NoCheat.safeText(details.recoveredXP or "", 80),
            recoveredSkills = NoCheat.safeText(details.recoveredSkills or "", 80),
            journal = NoCheat.safeText(details.journalUUID or "", 120),
            authorized = "true",
            alert = false
        }
    )
    return true
end

-- The delta check below only sees levels that arrive while the player is
-- being sampled.  A character that joins already maxed produces no delta at
-- all, so the absolute profile is judged on every sample too - the first one
-- after login above all.  No legitimate character comes near the thresholds,
-- which is why this one requests a ban instead of only alerting.
local function checkSkillProfile(playerObj, levels, firstSample)
    if isStaff(playerObj) then
        return
    end

    local maxLevel = NoCheat.Const.SkillProfileMaxLevel
    local maxed = {}
    local total = 0
    local count = 0
    for perk, level in pairs(levels) do
        local value = tonumber(level) or 0
        count = count + 1
        total = total + value
        if value >= maxLevel then
            maxed[#maxed + 1] = NoCheat.safeText(perk, 30)
        end
    end

    if #maxed < NoCheat.Const.SkillProfileMaxedCount and total < NoCheat.Const.SkillProfileTotalLevels then
        return
    end
    local okHours, hours = pcall(function() return playerObj:getHoursSurvived() end)
    hours = okHours and tonumber(hours) or nil

    -- A high profile reached at a believable pace is a veteran, not a cheat.
    local rate = NoCheat.Const.SkillProfileLevelsPerHour
    local allowedTotal = (hours or 0) * rate
    if hours and total <= allowedTotal then
        if not effectLogReady(playerObj, "veteran_skill_profile", NoCheat.Const.SkillProfileVeteranRepeatSeconds) then
            return
        end
        table.sort(maxed)
        emit(playerObj, "skill_level", "veteran_skill_profile", "info",
            "High skill profile, but consistent with hours survived; no ban.",
            {
                maxedSkills = #maxed,
                totalLevels = total,
                hoursSurvived = string.format("%.1f", hours),
                levelsPerHour = string.format("%.2f", total / math.max(hours, 1)),
                rateThreshold = string.format("%.2f", rate),
                maxedList = table.concat(maxed, ",")
            }
        )
        return
    end

    if not effectLogReady(playerObj, "impossible_skill_profile", NoCheat.Const.SkillProfileRepeatSeconds) then
        return
    end

    table.sort(maxed)

    emit(playerObj, "skill_level", "impossible_skill_profile", "evidence",
        "Skill profile beyond any legitimate character; automatic ban requested.",
        {
            maxedSkills = #maxed,
            totalLevels = total,
            perkCount = count,
            maxedThreshold = NoCheat.Const.SkillProfileMaxedCount,
            totalThreshold = NoCheat.Const.SkillProfileTotalLevels,
            hoursSurvived = hours and string.format("%.1f", hours) or nil,
            levelsPerHour = hours and string.format("%.2f", total / math.max(hours, 1)) or nil,
            rateThreshold = string.format("%.2f", rate),
            firstSample = NoCheat.boolText(firstSample),
            maxedList = table.concat(maxed, ","),
            autoBan = true,
            alert = true
        }
    )
    markSignalAndCorrelate(playerObj, "skill_level", "impossible_skill_profile", "evidence")
end

-- Sawing is the legitimate source of planks and pays Woodwork XP (vanilla B42
-- SawLogs: 1 log -> 3 planks, +5 XP).  One read per player per skill sweep
-- gives a weight jump something to compare against.
local function woodworkXp(playerObj)
    if not Perks or not Perks.Woodwork then
        return nil
    end
    local ok, value = pcall(function() return playerObj:getXp():getXP(Perks.Woodwork) end)
    if ok then
        return tonumber(value)
    end
    return nil
end

local function inspectSkills()
    if not getOnlinePlayers then
        return
    end

    local players = getOnlinePlayers()
    if not players then
        return
    end

    local at = now()
    local first, last = sliceRange("skill", players:size(), NoCheat.Const.SkillSlices)
    for i = first, last do
        local playerObj = players:get(i)
        if playerObj then
            local key = playerKey(playerObj)
            local current = buildSkillSnapshot(playerObj)
            local previous = NoCheatServer.SkillSnapshots[key]
            local lifeId = survivalJournalLifeId(playerObj)
            checkSkillProfile(playerObj, current, previous == nil)
            local xp = woodworkXp(playerObj)
            if xp then
                NoCheatServer.WoodworkXp[key] = { xp = xp, at = at }
            end
            local lifeChanged = previous
                and previous.lifeId and previous.lifeId ~= ""
                and lifeId ~= "" and previous.lifeId ~= lifeId

            if lifeChanged then
                -- Baseline reset only; nothing to report.  Logging it produced
                -- 80% of the entire log volume and never contributed to a
                -- single detection.
                _ = lifeChanged
            elseif previous and previous.levels and (at - previous.at) <= NoCheat.Const.SkillMaxSampleGapSeconds then
                local changes = {}
                local totalDelta = 0
                local maxDelta = 0

                for perk, level in pairs(current) do
                    local oldLevel = previous.levels[perk]
                    if oldLevel ~= nil and tonumber(level) and tonumber(oldLevel) then
                        local delta = tonumber(level) - tonumber(oldLevel)
                        if delta > 0 then
                            totalDelta = totalDelta + delta
                            if delta > maxDelta then
                                maxDelta = delta
                            end
                            changes[#changes + 1] = NoCheat.safeText(perk, 60) .. ":" .. tostring(oldLevel) .. "->" .. tostring(level) .. "(+" .. tostring(delta) .. ")"
                        end
                    end
                end

                if maxDelta >= NoCheat.Const.SkillMinSingleDelta or totalDelta >= NoCheat.Const.SkillHighTotalDelta then
                    local severity = "warn"
                    local alert = false
                    if totalDelta >= NoCheat.Const.SkillHighTotalDelta or maxDelta >= NoCheat.Const.SkillHighSingleDelta then
                        severity = "high"
                        alert = true
                    end

                    emit(playerObj, "skill_level", "rapid_skill_level_increase", severity,
                        "Skill level increase detected between server samples.",
                        {
                            totalDelta = totalDelta,
                            maxDelta = maxDelta,
                            sampleSeconds = at - previous.at,
                            changes = table.concat(changes, ", "),
                            alert = alert
                        }
                    )
                    markSignalAndCorrelate(playerObj, "skill_level", "rapid_skill_level_increase", severity)
                end
            end

            updateSkillSnapshot(playerObj, key, at, current)
        end
    end
end

-- Name of the command that explains a jump which happened after `jumpAt`.
local function teleportExplanation(key, jumpAt)
    local last = NoCheatServer.TeleportExplain[key]
    if last and last.at >= jumpAt - NoCheat.Const.TeleportExplainSeconds then
        return last.name
    end
    return nil
end

-- An explained jump stays in teleport.log as context and never alerts.
local function emitTeleport(playerObj, key, jump, explainedBy)
    local severity, alert = jump.severity, jump.alert
    if explainedBy then
        severity, alert = "warn", false
    end

    local repeatKey = key .. ":" .. jump.kind .. (explainedBy and ":explained" or "")
    local at = now()
    local lastLogged = NoCheatServer.TeleportLastLogged[repeatKey] or 0
    if (at - lastLogged) < NoCheat.Const.TeleportRepeatSeconds then
        return
    end
    NoCheatServer.TeleportLastLogged[repeatKey] = at

    emit(playerObj, "teleport", jump.kind, severity,
        "Large position delta detected by server sampling.",
        {
            fromPos = jump.fromPos,
            toPos = jump.toPos,
            distance = jump.distance,
            sampleSeconds = jump.sampleSeconds,
            inVehicle = jump.inVehicle,
            explainedBy = explainedBy,
            alert = alert
        }
    )
    if not explainedBy then
        markSignalAndCorrelate(playerObj, "teleport", jump.kind, severity)
    end
end

local function inspectTeleport()
    if not getOnlinePlayers then
        return
    end

    local players = getOnlinePlayers()
    if not players then
        return
    end

    local at = now()
    for i = 0, players:size() - 1 do
        local playerObj = players:get(i)
        if playerObj then
            local okX, x = pcall(function() return playerObj:getX() end)
            local okY, y = pcall(function() return playerObj:getY() end)
            local okZ, z = pcall(function() return playerObj:getZ() end)
            if okX and okY and x and y then
                local key = playerKey(playerObj)

                -- A jump left unexplained by the last sweep gets its verdict now:
                -- the respawn or bus command may have arrived after that sample.
                local pending = NoCheatServer.TeleportPending[key]
                if pending then
                    NoCheatServer.TeleportPending[key] = nil
                    emitTeleport(playerObj, key, pending, teleportExplanation(key, pending.at))
                end

                local okSquare, square = pcall(function() return playerObj:getCurrentSquare() end)
                local current = {
                    at = at,
                    x = tonumber(x) or 0,
                    y = tonumber(y) or 0,
                    z = okZ and tonumber(z) or 0,
                    inVehicle = false,
                    session = playerOnlineId(playerObj),
                    -- A respawn is a new IsoPlayer in the same session.
                    body = playerObj,
                    hasSquare = okSquare and square ~= nil
                }

                local okVehicle, vehicle = pcall(function()
                    if playerObj.getVehicle then
                        return playerObj:getVehicle()
                    end
                    return nil
                end)
                current.inVehicle = okVehicle and vehicle ~= nil

                local previous = NoCheatServer.PositionSnapshots[key]

                local maxCoord = NoCheat.Const.WorldMaxCoordinate
                local function onMap(sample)
                    if not sample or sample.x <= 0 or sample.y <= 0 then
                        return false
                    end
                    if sample.x < maxCoord and sample.y < maxCoord then
                        return true
                    end
                    return sample.hasSquare == true
                end

                -- If the engine does not expose an online id, both sides are nil and
                -- the check falls back to the old behaviour rather than silently
                -- switching the whole detector off.
                local sameSession = previous ~= nil
                if sameSession then
                    if previous.session ~= nil and current.session ~= nil then
                        sameSession = previous.session == current.session
                    elseif previous.session ~= nil or current.session ~= nil then
                        sameSession = false
                    end
                end

                if previous
                    and sameSession
                    and previous.body == current.body
                    and (at - previous.at) <= NoCheat.Const.TeleportReconnectGraceSeconds
                    and previous.inVehicle ~= true
                    and current.inVehicle ~= true
                    and onMap(previous) and onMap(current) then
                    local elapsed = math.max(1, at - previous.at)
                    local distance = NoCheat.distance2d(previous.x, previous.y, current.x, current.y)
                    local staff = canUseTeleportPower(playerObj)
                    local jump = nil

                    if staff and distance >= NoCheat.Const.TeleportStaffLogDistance then
                        jump = { kind = "staff_position_jump", severity = "warn", alert = false }
                    elseif distance >= NoCheat.Const.TeleportHighDistance then
                        jump = { kind = "fast_position_jump", severity = "high", alert = true }
                    elseif distance >= NoCheat.Const.TeleportWarnDistance then
                        jump = { kind = "fast_position_jump", severity = "warn", alert = false }
                    end

                    if jump then
                        jump.at = previous.at
                        jump.fromPos = tostring(NoCheat.roundNumber(previous.x)) .. "," .. tostring(NoCheat.roundNumber(previous.y)) .. "," .. tostring(NoCheat.roundNumber(previous.z))
                        jump.toPos = tostring(NoCheat.roundNumber(current.x)) .. "," .. tostring(NoCheat.roundNumber(current.y)) .. "," .. tostring(NoCheat.roundNumber(current.z))
                        jump.distance = string.format("%.1f", distance)
                        jump.sampleSeconds = elapsed
                        jump.inVehicle = NoCheat.boolText(current.inVehicle)

                        local explainedBy = teleportExplanation(key, jump.at)
                        if explainedBy or jump.kind == "staff_position_jump" then
                            emitTeleport(playerObj, key, jump, explainedBy)
                        else
                            NoCheatServer.TeleportPending[key] = jump
                        end
                    end
                end

                NoCheatServer.PositionSnapshots[key] = current
            end
        end
    end
end

-- Detect sustained on-foot speed only. Vehicles are intentionally excluded and
-- one-off lag/teleport corrections reset the run instead of creating a flag.
local function inspectMovementSpeed()
    if not getOnlinePlayers then return end
    local players = getOnlinePlayers()
    if not players then return end

    local at = now()
    for i = 0, players:size() - 1 do
        local playerObj = players:get(i)
        if playerObj and not isStaff(playerObj) then
            local key = playerKey(playerObj)
            local okX, x = pcall(function() return playerObj:getX() end)
            local okY, y = pcall(function() return playerObj:getY() end)
            local okZ, z = pcall(function() return playerObj:getZ() end)
            local okVehicle, vehicle = pcall(function() return playerObj:getVehicle() end)
            if okX and okY and x and y then
                local current = { at = at, x = tonumber(x) or 0, y = tonumber(y) or 0, z = okZ and tonumber(z) or 0 }
                local previous = NoCheatServer.MovementSnapshots[key]
                local state = NoCheatServer.MovementStates[key] or { speedRun = 0 }

                if okVehicle and vehicle ~= nil then
                    state.speedRun = 0
                elseif previous and previous.z == current.z then
                    local elapsed = at - previous.at
                    if elapsed > 0 then
                        local speed = NoCheat.distance2d(previous.x, previous.y, current.x, current.y) / elapsed
                        if speed > NoCheat.Const.MovementSpeedMaxTilesPerSecond then
                            state.speedRun = (state.speedRun or 0) + 1
                            if state.speedRun >= NoCheat.Const.MovementSpeedConsecutiveSamples
                                and effectLogReady(playerObj, "sustained_on_foot_speed", NoCheat.Const.MovementSpeedRepeatSeconds) then
                                emit(playerObj, "movement", "sustained_on_foot_speed", "warn",
                                    "Sustained movement speed exceeded the on-foot threshold.",
                                    {
                                        speedTilesPerSecond = string.format("%.1f", speed),
                                        threshold = NoCheat.Const.MovementSpeedMaxTilesPerSecond,
                                        consecutiveSamples = state.speedRun,
                                        sampleSeconds = elapsed,
                                        alert = false
                                    }
                                )
                                state.speedRun = 0
                            end
                        else
                            state.speedRun = 0
                        end
                    end
                end

                NoCheatServer.MovementStates[key] = state
                NoCheatServer.MovementSnapshots[key] = current
            end
        end
    end
end

-- Vanilla (ISHotbar.isItemTooHeavy, ISBaseIcon) caps the main inventory at
-- getCapacityWeight() <= capacity; only UnlimitedCarry gets past it.  The
-- larger of the two capacity getters is used so a trait bonus never alerts.
local function carryHardLimit(playerObj, inventory)
    local okEffective, effective = pcall(function() return inventory:getEffectiveCapacity(playerObj) end)
    local okMax, maxWeight = pcall(function() return inventory:getMaxWeight() end)
    effective = okEffective and tonumber(effective) or 0
    maxWeight = okMax and tonumber(maxWeight) or 0
    local limit = math.max(effective, maxWeight)
    if limit <= 0 then
        return nil
    end
    return limit
end

-- Only runs when an alert is about to be written, so the item walk never
-- happens on the per-player sampling path.
local function describeCarry(playerObj, inventory)
    local heaviestType, heaviestWeight = nil, 0
    local bags = {}
    local okItems, items = pcall(function() return inventory:getItems() end)
    if not okItems or not items then
        return nil, nil
    end
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        pcall(function()
            local weight = tonumber(item:getUnequippedWeight()) or 0
            if weight > heaviestWeight then
                heaviestWeight = weight
                heaviestType = item:getFullType()
            end
            if #bags < 3 and instanceof(item, "InventoryContainer") and playerObj:isEquipped(item) then
                local bagInventory = item:getInventory()
                bags[#bags + 1] = string.format("%s:%.1f/%s", item:getFullType(),
                    tonumber(bagInventory:getCapacityWeight()) or 0,
                    tostring(bagInventory:getEffectiveCapacity(playerObj)))
            end
        end)
    end
    local heaviest = heaviestType and string.format("%s:%.1f", heaviestType, heaviestWeight) or nil
    local bagText = #bags > 0 and table.concat(bags, ",") or "none"
    return heaviest, bagText
end

-- Itemises the inventory after a jump and splits what came in through a
-- recorded transfer from what did not.  Rate-limited per player and only
-- reached from a jump, so the item walk stays off the 5 s sampling path.
-- Corpse loot, crafting and mod shops do not go through StormTransfer; the
-- recent-command list and the Woodwork XP delta are there to tell those apart
-- from items that simply appeared.
local function inspectWeightJump(playerObj, key, inventory, before, after, elapsed)
    if not effectLogReady(playerObj, "inventory_weight_jump", NoCheat.Const.CarryJumpRepeatSeconds) then
        return
    end

    local at = now()
    local window = NoCheat.Const.TransferExplainSeconds
    local movedIds = {}
    local sources = {}
    local moved = 0
    local recent = NoCheatServer.TransferRecent[key]
    if recent then
        for i = 1, #recent do
            local entry = recent[i]
            if (at - entry.at) <= window then
                moved = moved + 1
                if entry.itemId then
                    movedIds[entry.itemId] = true
                end
                sources[entry.src] = (sources[entry.src] or 0) + 1
            end
        end
    end

    local byType = {}
    local viaTransfer = 0
    local function account(item)
        local fullType = item:getFullType()
        local weight = tonumber(item:getUnequippedWeight()) or 0
        local slot = byType[fullType]
        if not slot then
            slot = { count = 0, weight = 0, moved = 0 }
            byType[fullType] = slot
        end
        slot.count = slot.count + 1
        slot.weight = slot.weight + weight
        if movedIds[item:getID()] then
            slot.moved = slot.moved + 1
            viaTransfer = viaTransfer + weight
        end
    end

    local okItems, items = pcall(function() return inventory:getItems() end)
    if okItems and items then
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            pcall(function()
                if instanceof(item, "InventoryContainer") then
                    -- The bag's own weight already includes its contents;
                    -- only the contents are itemised.
                    local inner = item:getInventory():getItems()
                    for j = 0, inner:size() - 1 do
                        account(inner:get(j))
                    end
                else
                    account(item)
                end
            end)
        end
    end

    local typeList = {}
    for fullType, slot in pairs(byType) do
        typeList[#typeList + 1] = { fullType = fullType, slot = slot }
    end
    table.sort(typeList, function(a, b) return a.slot.weight > b.slot.weight end)
    local topItems = {}
    for i = 1, math.min(#typeList, 5) do
        local entry = typeList[i]
        -- No %d: Kahlua numbers are doubles (see the bridge's jsonNumber).
        topItems[#topItems + 1] = tostring(entry.fullType) .. " x" .. tostring(NoCheat.roundNumber(entry.slot.count))
            .. string.format(" %.1fkg", entry.slot.weight)
            .. " (" .. tostring(NoCheat.roundNumber(entry.slot.moved)) .. " via transfer)"
    end

    local sourceList = {}
    for src, count in pairs(sources) do
        sourceList[#sourceList + 1] = { src = src, count = count }
    end
    table.sort(sourceList, function(a, b) return a.count > b.count end)
    local topSources = {}
    for i = 1, math.min(#sourceList, 3) do
        topSources[#topSources + 1] = NoCheat.safeText(sourceList[i].src, 60) .. "=" .. tostring(sourceList[i].count)
    end

    local commands = {}
    local seen = {}
    local ring = NoCheatServer.RecentCommands[key]
    if ring then
        for i = 1, NoCheat.Const.RecentCommandsMax do
            local entry = ring[i]
            if entry and (at - entry.at) <= window and not seen[entry.name] then
                seen[entry.name] = true
                commands[#commands + 1] = NoCheat.safeText(entry.name, 60)
            end
        end
    end

    local xpNow = woodworkXp(playerObj)
    local xpBefore = NoCheatServer.WoodworkXp[key]
    local xpDelta = nil
    local xpAge = nil
    if xpNow and xpBefore then
        xpDelta = xpNow - xpBefore.xp
        xpAge = at - xpBefore.at
    end

    local gained = after - before
    local unexplained = math.max(0, gained - viaTransfer)
    -- Log only.  Shop deliveries, harvests and furniture pickups all land here
    -- without a transfer: 115 of the 119 alerts in 2026-09-29..10-02 were
    -- ordinary play, which buried the one cheater among them.
    local verdict
    if moved == 0 then
        verdict = "no_transfer"
    elseif unexplained >= NoCheat.Const.CarryJumpKg then
        verdict = "partly_unexplained"
    else
        verdict = "transfer"
    end
    local severity, alert = "warn", false

    emit(playerObj, "inventory", "inventory_weight_jump", severity,
        "Main inventory weight jumped between two carry samples.",
        {
            gainedKg = string.format("%.1f", gained),
            beforeKg = string.format("%.1f", before),
            afterKg = string.format("%.1f", after),
            sampleSeconds = elapsed,
            transfersIn = moved,
            viaTransferKg = string.format("%.1f", viaTransfer),
            unexplainedKg = string.format("%.1f", unexplained),
            sources = #topSources > 0 and table.concat(topSources, ",") or "none",
            topItems = table.concat(topItems, "; "),
            woodworkXpDelta = xpDelta and string.format("%.1f", xpDelta) or nil,
            woodworkXpAgeSeconds = xpAge,
            recentCommands = #commands > 0 and table.concat(commands, ",") or "none",
            verdict = verdict,
            alert = alert
        }
    )
    if alert then
        markSignalAndCorrelate(playerObj, "inventory", "inventory_weight_jump", severity)
    end
end

-- --------------------------------------------------------------- origin
--
-- Every item that enters a player's inventory (bags included) must have a
-- source the server saw: a recorded transfer, a mod command that hands out
-- items, XP in a production skill, a map pickup, or a corpse next to the
-- player.  What is left is an item that appeared from nothing - the only
-- trace an item-spawning cheat leaves, whatever menu it uses and however much
-- (or little, 0 kg vouchers) it weighs.
--
-- Both lists live in Zomboid/mod_storage/nocheat/NoCheat/ (older builds:
-- Zomboid/Lua/NoCheat/, still read as a fallback) so the server owner edits them
-- without republishing the mod; they are re-read every few minutes.

local OriginFiles = {
    origins = "NoCheat/origens.txt",
    tracked = "NoCheat/itens_rastreados.txt"
}

local function readConfigLines(path)
    local reader = NoCheat.openFileReader(path)
    if not reader then
        return nil
    end
    local lines = {}
    pcall(function()
        local line = reader:readLine()
        while line ~= nil do
            lines[#lines + 1] = tostring(line)
            line = reader:readLine()
        end
    end)
    pcall(function() reader:close() end)
    return lines
end

local function writeConfigLines(path, lines)
    local writer, openError = NoCheat.openFileWriter(path, false)
    if not writer then
        print("[NoCheat][ERROR] Unable to create '" .. path .. "': " .. tostring(openError))
        return
    end
    pcall(function()
        for i = 1, #lines do
            writer:write(lines[i] .. "\r\n")
        end
    end)
    pcall(function() writer:close() end)
end

local function originTemplate()
    local lines = {
        "# NoCheat - origens validas de itens",
        "# Um item que entra no inventario sem nenhuma origem e suspeito.",
        "# Transferencias (pegar de bau, chao, carro, mochila), XP de skill de",
        "# producao, moveis e corpo ao lado ja contam sozinhos.",
        "#",
        "# comando <Modulo.comando>  = comando de mod que entrega item ao jogador",
        "#                             (loja, missao, retirada, recompensa)",
        "# item <Modulo.Item>        = item pego do mapa sem transferencia",
        "#                             (gerador, animal, cadaver)",
        "#",
        "# O arquivo e relido a cada 5 minutos; nao precisa reiniciar.",
        ""
    }
    for i = 1, #NoCheat.OriginDefaultCommands do
        lines[#lines + 1] = "comando " .. NoCheat.OriginDefaultCommands[i]
    end
    lines[#lines + 1] = ""
    for i = 1, #NoCheat.OriginDefaultItems do
        lines[#lines + 1] = "item " .. NoCheat.OriginDefaultItems[i]
    end
    return lines
end

local function trackedTemplate()
    return {
        "# NoCheat - itens rastreados",
        "# Alerta no Discord quando um destes itens entra no inventario ou numa",
        "# mochila de um jogador.",
        "#",
        "# <item> <modo> <quantidade>",
        "#   sem_origem = so alerta se o item surgiu sem compra, transferencia,",
        "#                craft ou recompensa que explique",
        "#   sempre     = alerta em qualquer aparicao (item que jogador nunca",
        "#                deveria ter)",
        "#   quantidade = a partir de quantas unidades (nos ultimos 10 min)",
        "#",
        "# Nao rastreie itens que caem de zumbi ou de NPC com modo sempre.",
        "# O arquivo e relido a cada 5 minutos; nao precisa reiniciar.",
        "",
        "Base.zPointsVoucher1000   sem_origem   1",
        "Base.zPointsVoucher500    sem_origem   1",
        "Base.PaydayMoneyPile      sem_origem   1",
        "LK.LKMagLegendary         sempre       1",
        "# Base.Money              sem_origem   500",
        "# MarzGuns.M4A1           sem_origem   1"
    }
end

local function configTokens(line)
    local text = tostring(line or ""):gsub("#.*$", "")
    local tokens = {}
    for token in text:gmatch("%S+") do
        tokens[#tokens + 1] = token
    end
    return tokens
end

local function loadOriginConfig()
    local config = { commands = {}, items = {}, tracked = {}, loadedAt = now() }

    local lines = readConfigLines(OriginFiles.origins)
    if not lines or #lines == 0 then
        lines = originTemplate()
        writeConfigLines(OriginFiles.origins, lines)
    end
    local commandCount, itemCount = 0, 0
    for i = 1, #lines do
        local tokens = configTokens(lines[i])
        if tokens[1] == "comando" and tokens[2] then
            config.commands[tokens[2]] = true
            commandCount = commandCount + 1
        elseif tokens[1] == "item" and tokens[2] then
            config.items[tokens[2]] = true
            itemCount = itemCount + 1
        end
    end

    lines = readConfigLines(OriginFiles.tracked)
    if not lines or #lines == 0 then
        lines = trackedTemplate()
        writeConfigLines(OriginFiles.tracked, lines)
    end
    local trackedCount = 0
    for i = 1, #lines do
        local tokens = configTokens(lines[i])
        if tokens[1] then
            local mode = tokens[2] == "sempre" and "sempre" or "sem_origem"
            config.tracked[tokens[1]] = {
                mode = mode,
                quantity = math.max(1, math.floor(tonumber(tokens[3]) or 1))
            }
            trackedCount = trackedCount + 1
        end
    end

    NoCheatServer.OriginConfig = config
    print("[NoCheat] origens: " .. tostring(commandCount) .. " comando(s), " .. tostring(itemCount)
        .. " item(ns) do mapa; " .. tostring(trackedCount) .. " item(ns) rastreado(s).")
end

local OriginPerkCache = nil

local function originPerks()
    if OriginPerkCache then
        return OriginPerkCache
    end
    local list = {}
    if Perks then
        for i = 1, #NoCheat.OriginXpPerks do
            local name = NoCheat.OriginXpPerks[i]
            local ok, perk = pcall(function() return Perks[name] end)
            if ok and perk then
                list[#list + 1] = { name = name, perk = perk }
            end
        end
    end
    OriginPerkCache = list
    return list
end

local function productionXp(playerObj)
    local values = {}
    local okXp, xp = pcall(function() return playerObj:getXp() end)
    if not okXp or not xp then
        return values
    end
    local perks = originPerks()
    for i = 1, #perks do
        local ok, value = pcall(xp.getXP, xp, perks[i].perk)
        if ok and tonumber(value) then
            values[perks[i].name] = tonumber(value)
        end
    end
    return values
end

local function corpseNearby(playerObj)
    local ok, found = pcall(function()
        local square = playerObj:getCurrentSquare()
        if not square then
            return false
        end
        local cell = getCell()
        local x, y, z = square:getX(), square:getY(), square:getZ()
        local radius = NoCheat.Const.OriginCorpseRadius
        for dx = -radius, radius do
            for dy = -radius, radius do
                local near = cell:getGridSquare(x + dx, y + dy, z)
                if near and near:getDeadBody() ~= nil then
                    return true
                end
            end
        end
        return false
    end)
    return ok and found == true
end

-- Every item id in the inventory tree, mapped to the item.  Called under
-- pcall: an error mid-walk skips this census instead of half-filling it.
local function censusInto(container, out, depth)
    local items = container:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        out[item:getID()] = item
        if depth < NoCheat.Const.OriginBagDepth and instanceof(item, "InventoryContainer") then
            censusInto(item:getInventory(), out, depth + 1)
        end
    end
end

-- "Base.PaydayMoneyPile x12 120.0kg; Base.Log x34 306.0kg" - heaviest first.
local function describeArrivals(entries, limit)
    local byType, order = {}, {}
    for i = 1, #entries do
        local entry = entries[i]
        local slot = byType[entry.fullType]
        if not slot then
            slot = { count = 0, kg = 0 }
            byType[entry.fullType] = slot
            order[#order + 1] = entry.fullType
        end
        slot.count = slot.count + 1
        slot.kg = slot.kg + entry.kg
    end
    table.sort(order, function(a, b)
        if byType[a].kg ~= byType[b].kg then
            return byType[a].kg > byType[b].kg
        end
        return byType[a].count > byType[b].count
    end)
    local parts = {}
    limit = limit or 4
    for i = 1, math.min(#order, limit) do
        local slot = byType[order[i]]
        parts[#parts + 1] = order[i] .. " x" .. tostring(NoCheat.roundNumber(slot.count)) .. string.format(" %.1fkg", slot.kg)
    end
    if #order > limit then
        parts[#parts + 1] = "+" .. tostring(#order - limit) .. " tipo(s)"
    end
    return table.concat(parts, "; ")
end

local function inspectOrigin(playerObj, key, inventory, weight, at)
    local config = NoCheatServer.OriginConfig
    local const = NoCheat.Const
    local state = NoCheatServer.OriginStates[key]
    local okCount, mainCount = pcall(function() return inventory:getItems():size() end)
    mainCount = okCount and tonumber(mainCount) or -1

    -- Login or respawn: whatever this body carries now is the baseline.
    if not state or state.body ~= playerObj then
        local ids = {}
        if not pcall(censusInto, inventory, ids, 0) then
            return
        end
        NoCheatServer.OriginStates[key] = {
            body = playerObj,
            ids = ids,
            mainCount = mainCount,
            weight = weight,
            censusAt = at,
            xp = productionXp(playerObj),
            window = {},
            alertAt = 0,
            trackedAlertAt = {}
        }
        return
    end

    -- The full walk only runs when something changed, plus a slow periodic
    -- pass for 0 kg items dropped straight into a bag.
    local changed = mainCount ~= state.mainCount
        or (weight == nil) ~= (state.weight == nil)
        or (weight ~= nil and math.abs(weight - state.weight) >= 0.01)
        or (at - state.censusAt) >= const.OriginCensusForceSeconds
    state.mainCount = mainCount
    state.weight = weight
    if not changed then
        return
    end

    local ids = {}
    if not pcall(censusInto, inventory, ids, 0) then
        return
    end
    local previous = state.ids
    local previousAt = state.censusAt
    state.ids = ids
    state.censusAt = at

    local xpNow = productionXp(playerObj)
    local xpPerk = nil
    for name, value in pairs(xpNow) do
        local before = state.xp and state.xp[name]
        if before and value > before then
            xpPerk = name
            break
        end
    end
    state.xp = xpNow

    local arrivals = {}
    for id, item in pairs(ids) do
        if previous[id] == nil then
            arrivals[#arrivals + 1] = { id = id, item = item }
        end
    end
    if #arrivals == 0 then
        return
    end

    local transferIds = NoCheatServer.TransferIds[key]
    if transferIds then
        for id, transferAt in pairs(transferIds) do
            if (at - transferAt) > const.OriginTransferSeconds then
                transferIds[id] = nil
            end
        end
    end
    local command = NoCheatServer.OriginExplain[key]
    local commandName = nil
    if command and command.at >= previousAt - const.OriginCommandSeconds then
        commandName = command.name
    end

    local entries = {}
    local unexplained = {}
    local unexplainedKg = 0
    for i = 1, #arrivals do
        local arrival = arrivals[i]
        local item = arrival.item
        local okInfo, fullType, kg, moveable = pcall(function()
            local isBag = instanceof(item, "InventoryContainer")
            -- A bag's own weight includes its contents, which arrive as
            -- items of their own; counting both would double the weight.
            return tostring(item:getFullType()),
                isBag and 0 or (tonumber(item:getUnequippedWeight()) or 0),
                instanceof(item, "Moveable")
        end)
        if okInfo and fullType then
            local source = nil
            if transferIds and transferIds[arrival.id] then
                source = "transfer"
            elseif moveable or config.items[fullType] then
                source = "map_pickup"
            elseif commandName then
                source = commandName
            elseif xpPerk then
                source = "xp:" .. xpPerk
            end
            local entry = { fullType = fullType, kg = kg, source = source }
            entries[#entries + 1] = entry
            if not source then
                unexplained[#unexplained + 1] = entry
                unexplainedKg = unexplainedKg + kg
            end
        end
    end

    -- A small batch next to a corpse is corpse loot.  A big one is not.
    if #unexplained > 0
        and #unexplained <= const.OriginCorpseMaxItems
        and unexplainedKg <= const.OriginCorpseMaxKg
        and corpseNearby(playerObj) then
        for i = 1, #unexplained do
            unexplained[i].source = "corpse_nearby"
        end
        unexplained = {}
        unexplainedKg = 0
    end

    -- Research trail: every sizeable unexplained batch, alert or not.
    if unexplainedKg >= const.OriginLogMinKg or #unexplained >= 20 then
        emit(playerObj, "item_spawn", "unexplained_arrival", "warn",
            "Items came into the inventory without a source the server saw.", {
                kg = string.format("%.1f", unexplainedKg),
                count = #unexplained,
                weight = weight and string.format("%.1f", weight) or nil,
                items = describeArrivals(unexplained, 4),
                alert = false
            })
    end

    -- Rolling window of unexplained arrivals.
    local window = state.window
    for i = 1, #unexplained do
        window[#window + 1] = { at = at, fullType = unexplained[i].fullType, kg = unexplained[i].kg }
    end
    local kept, windowKg = {}, 0
    local trackedCounts = {}
    for i = 1, #window do
        local entry = window[i]
        if (at - entry.at) <= const.OriginWindowSeconds then
            kept[#kept + 1] = entry
            windowKg = windowKg + entry.kg
            trackedCounts[entry.fullType] = (trackedCounts[entry.fullType] or 0) + 1
        end
    end
    state.window = kept

    -- Tracked items, "sem_origem": appeared with no source.
    for fullType, count in pairs(trackedCounts) do
        local rule = config.tracked[fullType]
        if rule and rule.mode == "sem_origem" and count >= rule.quantity
            and (at - (state.trackedAlertAt[fullType] or 0)) >= const.OriginAlertRepeatSeconds then
            state.trackedAlertAt[fullType] = at
            local list = {}
            for i = 1, #kept do
                if kept[i].fullType == fullType then
                    list[#list + 1] = kept[i]
                end
            end
            emit(playerObj, "item_spawn", "tracked_item_without_origin", "high",
                "A tracked item came into the inventory without a source the server saw.", {
                    item = fullType,
                    count = count,
                    threshold = rule.quantity,
                    windowSeconds = const.OriginWindowSeconds,
                    items = describeArrivals(list, 1),
                    weight = weight and string.format("%.1f", weight) or nil,
                    alert = true
                })
            markSignalAndCorrelate(playerObj, "item_spawn", "tracked_item_without_origin", "high")
        end
    end

    -- Tracked items, "sempre": any arrival, with whatever explained it.
    local seen = {}
    for i = 1, #entries do
        local entry = entries[i]
        local rule = config.tracked[entry.fullType]
        if rule and rule.mode == "sempre" then
            local slot = seen[entry.fullType] or { count = 0, sources = {} }
            seen[entry.fullType] = slot
            slot.count = slot.count + 1
            slot.sources[entry.source or "sem_origem"] = true
        end
    end
    for fullType, slot in pairs(seen) do
        local rule = config.tracked[fullType]
        if slot.count >= rule.quantity
            and (at - (state.trackedAlertAt[fullType] or 0)) >= const.OriginAlertRepeatSeconds then
            state.trackedAlertAt[fullType] = at
            local sources = {}
            for name, _ in pairs(slot.sources) do
                sources[#sources + 1] = name
            end
            table.sort(sources)
            emit(playerObj, "item_spawn", "tracked_item_seen", "high",
                "A tracked item came into a player inventory.", {
                    item = fullType,
                    count = slot.count,
                    threshold = rule.quantity,
                    sources = table.concat(sources, ","),
                    alert = true
                })
        end
    end

    -- Weight: heavy, and a real part of it came from nowhere.
    if weight and weight >= const.OriginWeightKg
        and windowKg >= const.OriginUnexplainedKg
        and (at - state.alertAt) >= const.OriginAlertRepeatSeconds then
        state.alertAt = at
        emit(playerObj, "item_spawn", "items_without_origin", "high",
            "Items with no source the server saw came into a heavy inventory.", {
                weight = string.format("%.1f", weight),
                unexplainedKg = string.format("%.1f", windowKg),
                weightThreshold = const.OriginWeightKg,
                windowSeconds = const.OriginWindowSeconds,
                items = describeArrivals(kept, 4),
                alert = true
            })
        markSignalAndCorrelate(playerObj, "item_spawn", "items_without_origin", "high")
        -- Each alert needs fresh evidence.
        state.window = {}
    end
end

-- Only a main inventory above the vanilla hard capacity is reported.  Being
-- over the encumbrance threshold is legal and is not logged at all.
local function inspectCarryWeight()
    if not getOnlinePlayers then return end
    local players = getOnlinePlayers()
    if not players then return end

    local at = now()
    for i = 0, players:size() - 1 do
        local playerObj = players:get(i)
        if playerObj and not isStaff(playerObj) then
            local key = playerKey(playerObj)
            local state = NoCheatServer.CarryStates[key] or {}
            local okInventory, inventory = pcall(function() return playerObj:getInventory() end)
            inventory = okInventory and inventory or nil
            local weight = nil
            if inventory then
                local okWeight, value = pcall(function() return inventory:getCapacityWeight() end)
                weight = okWeight and tonumber(value) or nil
            end

            local limit, ratio = nil, nil
            if weight and weight >= NoCheat.Const.CarryMinWeight then
                limit = carryHardLimit(playerObj, inventory)
                if limit then
                    ratio = weight / limit
                end
            end

            -- Consecutive samples only; after a gap (relog, stale state) the
            -- difference says nothing about the last five seconds.
            if weight and inventory and state.lastWeight and state.lastAt
                and (at - state.lastAt) <= NoCheat.Const.CarrySampleSeconds * 3
                and (weight - state.lastWeight) >= NoCheat.Const.CarryJumpKg then
                inspectWeightJump(playerObj, key, inventory, state.lastWeight, weight, at - state.lastAt)
            end
            state.lastWeight = weight
            state.lastLimit = limit
            state.lastAt = at

            if inventory then
                local okOrigin, originError = pcall(inspectOrigin, playerObj, key, inventory, weight, at)
                if not okOrigin and not NoCheatServer.OriginErrorLogged then
                    NoCheatServer.OriginErrorLogged = true
                    print("[NoCheat][ERROR] inspectOrigin: " .. tostring(originError))
                end
            end

            if ratio and ratio > NoCheat.Const.CarryHardLimitMargin then
                state.carryRun = (state.carryRun or 0) + 1
                if state.carryRun >= NoCheat.Const.CarryConsecutiveSamples
                    and effectLogReady(playerObj, "extreme_inventory_weight", NoCheat.Const.CarryRepeatSeconds) then
                    -- Staff already skipped above; this covers a role that was
                    -- granted the vanilla unlimited carry power without full admin.
                    local authorized = hasCapability(playerObj, Capability.ToggleUnlimitedCarry)
                    -- Log only.  Shop deliveries and harvests put honest
                    -- players far over the cap; what alerts is weight that
                    -- came in with no source (inspectOrigin).
                    local severity = "warn"
                    local heaviest, bags = describeCarry(playerObj, inventory)
                    emit(playerObj, "inventory", "extreme_inventory_weight", severity,
                        "Server observed a main inventory above the vanilla hard capacity.",
                        {
                            weight = string.format("%.1f", weight),
                            capacity = string.format("%.1f", limit),
                            ratio = string.format("%.2fx", ratio),
                            basis = "hard_capacity",
                            heaviestItem = heaviest,
                            equippedBags = bags,
                            consecutiveSamples = state.carryRun,
                            authorized = NoCheat.boolText(authorized),
                            alert = false
                        }
                    )
                    state.carryRun = 0
                end
            else
                state.carryRun = 0
            end
            NoCheatServer.CarryStates[key] = state
        end
    end
end

local function inspectStamina()
    if not getOnlinePlayers or not CharacterStat or not CharacterStat.ENDURANCE then return end
    local players = getOnlinePlayers()
    if not players then return end

    local at = now()
    for i = 0, players:size() - 1 do
        local playerObj = players:get(i)
        if playerObj and not isStaff(playerObj) then
            local key = playerKey(playerObj)
            local okSprint, sprinting = pcall(function() return playerObj:isSprinting() end)
            local okEndurance, endurance = pcall(function()
                return playerObj:getStats():get(CharacterStat.ENDURANCE)
            end)
            endurance = okEndurance and tonumber(endurance) or nil
            if okSprint and sprinting == true and endurance then
                local state = NoCheatServer.StaminaStates[key]
                if not state then
                    NoCheatServer.StaminaStates[key] = { startedAt = at, startEndurance = endurance }
                elseif (at - state.startedAt) >= NoCheat.Const.StaminaWindowSeconds then
                    if state.startEndurance >= NoCheat.Const.StaminaMinStart
                        and endurance >= state.startEndurance - NoCheat.Const.StaminaDropEpsilon
                        and effectLogReady(playerObj, "sustained_no_endurance_drain", NoCheat.Const.StaminaRepeatSeconds) then
                        emit(playerObj, "stamina", "sustained_no_endurance_drain", "warn",
                            "Server observed continuous sprinting without expected endurance drain.",
                            {
                                startEndurance = string.format("%.3f", state.startEndurance),
                                endEndurance = string.format("%.3f", endurance),
                                sampleSeconds = at - state.startedAt,
                                alert = false
                            }
                        )
                    end
                    NoCheatServer.StaminaStates[key] = { startedAt = at, startEndurance = endurance }
                end
            else
                NoCheatServer.StaminaStates[key] = nil
            end
        end
    end
end

local function inspectClientIntegrity()
    if not getOnlinePlayers then
        return
    end
    local players = getOnlinePlayers()
    if not players then
        return
    end
    local at = now()
    for i = 0, players:size() - 1 do
        local playerObj = players:get(i)
        if playerObj then
            local key = playerKey(playerObj)
            local state = NoCheatServer.ClientIntegrity[key]
            if not state then
                state = { firstSeen = at }
                NoCheatServer.ClientIntegrity[key] = state
            end
            local referenceAt = state.lastSeen or state.firstSeen
            if referenceAt and (at - referenceAt) >= NoCheat.Const.ClientHeartbeatGraceSeconds then
                local lastLogged = state.missingLoggedAt or 0
                if (at - lastLogged) >= NoCheat.Const.ClientHeartbeatRepeatSeconds then
                    state.missingLoggedAt = at
                    if state.ready == true then
                        -- Log only until the challenge/response check replaces
                        -- this: 37 different players tripped the heartbeat
                        -- checks in four days, so it tells nothing yet.
                        emit(playerObj, "system", "client_logger_heartbeat_missing", "warn",
                            "Client logger was ready but stopped sending heartbeats.", {
                                secondsSinceHeartbeat = at - referenceAt,
                                clientReadySeen = "true",
                                serverObserved = "true",
                                serverConfirmed = "false",
                                alert = false
                            })
                    elseif not state.notReadyLogged then
                        state.notReadyLogged = true
                        emit(playerObj, "system", "client_logger_not_ready", "warn",
                            "Client logger readiness or heartbeat was not observed within the grace period.", {
                                secondsSinceFirstSeen = at - referenceAt,
                                clientReadySeen = "false",
                                serverObserved = "true",
                                serverConfirmed = "false",
                                alert = false
                            })
                    end
                end
            end
        end
    end
end

-- A dedicated server in Steam mode authenticates each connection through
-- Steam and keeps that id on the player; the client cannot pick it.  A value
-- of -1/0 means the connection got in without Steam.  On 2026-09-26 the only
-- such connection was a player with every skill at 10 who came straight back
-- after a SteamID ban, because there was no SteamID to ban.  Unlike
-- playerSteam() this reads the raw number: only its sign matters here, so the
-- precision Kahlua loses on real ids is irrelevant.
local function rawSteamNumber(playerObj)
    if not playerObj or not playerObj.getSteamID then
        return nil
    end
    local ok, value = pcall(function() return playerObj:getSteamID() end)
    if not ok then
        return nil
    end
    return tonumber(value)
end

-- On a -nosteam server every connection reads -1, so the detector must not
-- run there at all.
local function steamModeEnabled()
    if NoCheatServer.SteamMode ~= nil then
        return NoCheatServer.SteamMode
    end
    local mode = true
    if SteamUtils and SteamUtils.isSteamModeEnabled then
        local ok, value = pcall(function() return SteamUtils.isSteamModeEnabled() end)
        if ok and value == false then
            mode = false
        end
    end
    NoCheatServer.SteamMode = mode
    return mode
end

local function inspectIdentity()
    if not NoCheatServer.KickNonSteam or not getOnlinePlayers or not steamModeEnabled() then
        return
    end
    local players = getOnlinePlayers()
    if not players then
        return
    end

    local at = now()
    local online = 0
    local flagged = {}
    for i = 0, players:size() - 1 do
        local playerObj = players:get(i)
        if playerObj then
            online = online + 1
            local id = rawSteamNumber(playerObj)
            if id ~= nil and id <= 0 and not isStaff(playerObj) then
                flagged[#flagged + 1] = { playerObj = playerObj, id = id }
            end
        end
    end
    if #flagged == 0 then
        return
    end

    -- When most of the roster reads as non-Steam it is the getter that broke,
    -- not the players.  Kicking everyone would be the failure; report it once
    -- an hour instead.
    if online >= 3 and (#flagged * 2) > online then
        if (at - (NoCheatServer.IdentityBulkWarnedAt or 0)) >= 3600 then
            NoCheatServer.IdentityBulkWarnedAt = at
            emit(nil, "system", "identity_check_suspended", "warn",
                "Most online players read as non-Steam; identity kicks suspended.", {
                    flagged = #flagged,
                    online = online,
                    alert = true
                })
        end
        return
    end

    for i = 1, #flagged do
        local playerObj = flagged[i].playerObj
        local key = playerKey(playerObj)
        local onlineId = playerOnlineId(playerObj)
        local state = NoCheatServer.IdentityStates[key]
        -- A new online id means a new connection even when OnDisconnect never
        -- ran to clear the old state.  The forwarder counts these sessions to
        -- escalate from kick to ban.
        if not state or state.onlineId ~= onlineId then
            state = { firstSeen = at, onlineId = onlineId, reportedAt = 0 }
            NoCheatServer.IdentityStates[key] = state
        end
        if (at - state.reportedAt) >= NoCheat.Const.IdentityRepeatSeconds then
            state.reportedAt = at
            emit(playerObj, "identity", "non_steam_client", "critical",
                "Connection has no Steam identity (server-side steam-id -1); automatic kick requested.",
                {
                    steamId = tostring(NoCheat.roundNumber(flagged[i].id)),
                    session = tostring(onlineId or "?") .. ":" .. tostring(state.firstSeen),
                    autoKick = true,
                    alert = true
                }
            )
            markSignalAndCorrelate(playerObj, "identity", "non_steam_client", "critical")
        end
    end
end

-- Every per-player table is emptied by onDisconnect, which only runs if the
-- build exposes Events.OnDisconnect.  Some B42 environments do not (the same
-- reason other mods report OnPlayerConnect/OnPlayerDisconnect as unavailable),
-- and then the state of everyone who ever connected stays in memory for the
-- life of the process.  This sweep does the same cleanup on a timer and depends
-- on no event at all.
local function pruneOfflineState()
    if not getOnlinePlayers then
        return
    end
    local players = getOnlinePlayers()
    if not players then
        return
    end

    local online = {}
    local count = 0
    for i = 0, players:size() - 1 do
        local playerObj = players:get(i)
        if playerObj then
            online[playerKey(playerObj)] = true
            -- SteamHints is keyed by name, which differs from the key once a
            -- SteamID actually resolves.
            online[playerName(playerObj)] = true
            count = count + 1
        end
    end

    -- An empty roster would wipe everything, including the snapshots of players
    -- mid-reconnect.  Nothing to reclaim then anyway.
    if count == 0 then
        return
    end

    local removed = 0

    local direct = {
        NoCheatServer.SkillSnapshots,
        NoCheatServer.PositionSnapshots,
        NoCheatServer.ClientRateLimits,
        NoCheatServer.MovementSnapshots,
        NoCheatServer.MovementStates,
        NoCheatServer.CarryStates,
        NoCheatServer.StaminaStates,
        NoCheatServer.InsertEvents,
        NoCheatServer.RecentSignals,
        NoCheatServer.PowerSnapshots,
        NoCheatServer.ClientIntegrity,
        NoCheatServer.SteamHints,
        NoCheatServer.IdentityStates,
        NoCheatServer.TransferRecent,
        NoCheatServer.RecentCommands,
        NoCheatServer.WoodworkXp,
        NoCheatServer.TeleportExplain,
        NoCheatServer.TeleportPending,
        NoCheatServer.OriginStates,
        NoCheatServer.TransferIds,
        NoCheatServer.OriginExplain
    }
    for i = 1, #direct do
        for key, _ in pairs(direct[i]) do
            if not online[key] then
                direct[i][key] = nil
                removed = removed + 1
            end
        end
    end

    -- These are keyed "<playerKey>:<something>".
    local prefixed = {
        NoCheatServer.ClientCooldowns,
        NoCheatServer.TeleportLastLogged,
        NoCheatServer.PowerLastTransitions,
        NoCheatServer.VehicleLastEvents,
        NoCheatServer.EffectLastLogged
    }
    for i = 1, #prefixed do
        for key, _ in pairs(prefixed[i]) do
            local text = tostring(key)
            local owner = false
            for onlineKey, _ in pairs(online) do
                if text:sub(1, #onlineKey + 1) == onlineKey .. ":" then
                    owner = true
                    break
                end
            end
            if not owner then
                prefixed[i][key] = nil
                removed = removed + 1
            end
        end
    end

    for transitionKey, pending in pairs(NoCheatServer.PendingPowerReports) do
        if not pending or (now() - (tonumber(pending.at) or 0)) > 120 then
            NoCheatServer.PendingPowerReports[transitionKey] = nil
            removed = removed + 1
        end
    end

    -- Expired by time instead of by presence, so a relog keeps the count.
    for key, state in pairs(NoCheatServer.UnauthorizedPowers) do
        if not state or (now() - (tonumber(state.lastAt) or 0)) > NoCheat.Const.AutoBanPowerWindowSeconds then
            NoCheatServer.UnauthorizedPowers[key] = nil
            removed = removed + 1
        end
    end

    if removed > 0 then
        print("[NoCheat] estado de jogadores offline liberado: " .. tostring(removed) .. " entrada(s).")
    end
end

-- The injector keeps helper items in the player's inventory (a cherry whose
-- hunger value cancels the carried weight, a candy package used as a transfer
-- catalyst) and tags them in modData, which it syncs to the server.  That tag
-- is the one thing about them a vanilla item never carries.  The same walk also
-- looks at what the helpers do to the weight, which survives a renamed tag.
-- Called under pcall: a bad item skips this player's pass.
local RuntimeHelperTypes = {
    ["Base.Cherry"] = true,
    ["Base.CandyPackage"] = true
}

local function isLeftoverFoodWeight(item, weight)
    if not instanceof(item, "Food") or RuntimeHelperTypes[item:getFullType()] then
        return false
    end
    local tolerance = NoCheat.Const.RuntimeNegativeFoodToleranceKg
    local okScript, scriptWeight = pcall(function() return item:getScriptItem():getActualWeight() end)
    scriptWeight = okScript and tonumber(scriptWeight) or nil
    if scriptWeight and scriptWeight > tolerance then
        tolerance = scriptWeight
    end
    return weight >= -tolerance
end

local function scanInventoryTree(container, depth, acc)
    local items = container:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        acc.count = acc.count + 1

        if acc.checkMarker and not acc.marker and item:hasModData() then
            for key, _ in pairs(item:getModData()) do
                if type(key) == "string" and key:sub(1, acc.prefixLength):lower() == acc.prefix then
                    acc.marker = key
                    acc.markerItem = item:getFullType()
                    break
                end
            end
        end

        if acc.checkWeight then
            local weight = tonumber(item:getUnequippedWeight())
            if weight then
                if weight < 0 then
                    if not acc.negative and not isLeftoverFoodWeight(item, weight) then
                        acc.negative = tostring(item:getFullType()) .. " " .. string.format("%.2fkg", weight)
                    end
                else
                    acc.weight = acc.weight + weight
                end
            end
            if not acc.helper then
                local fullType = item:getFullType()
                if RuntimeHelperTypes[fullType] then
                    local script = item:getScriptItem()
                    local actual = tonumber(item:getActualWeight())
                    local base = script and tonumber(script:getActualWeight())
                    -- A cherry only gets lighter (eaten, rotten); never heavier
                    -- than its script weight by this much.
                    if actual and base and (actual < 0 or actual > (base * 3) + 0.1) then
                        acc.helper = tostring(fullType) .. " " .. string.format("%.2fkg (script %.2fkg)", actual, base)
                    end
                end
            end
        end

        if depth < NoCheat.Const.OriginBagDepth and instanceof(item, "InventoryContainer") then
            scanInventoryTree(item:getInventory(), depth + 1, acc)
        end
    end
end

local function inspectRuntimeInventory()
    local checkMarker = NoCheat.isRuntimeSignaturesEnabled()
    local checkWeight = NoCheat.isRuntimeBehaviorEnabled()
    if not (checkMarker or checkWeight) or not getOnlinePlayers then
        return
    end
    local players = getOnlinePlayers()
    if not players then
        return
    end

    local prefix = NoCheat.RuntimeSignature.prefix
    local first, last = sliceRange("runtimeModData", players:size(), NoCheat.Const.RuntimeModDataSlices)
    for i = first, last do
        local playerObj = players:get(i)
        if playerObj and not isStaff(playerObj) then
            local key = playerKey(playerObj)
            local state = NoCheatServer.RuntimeStates[key] or { zeroRun = 0 }
            NoCheatServer.RuntimeStates[key] = state

            local acc = {
                count = 0, weight = 0,
                checkMarker = checkMarker, checkWeight = checkWeight,
                prefix = prefix, prefixLength = #prefix
            }
            local ok = pcall(function()
                local inventory = playerObj:getInventory()
                scanInventoryTree(inventory, 0, acc)
                if checkWeight then
                    acc.capacity = tonumber(inventory:getCapacityWeight())
                end
            end)

            if ok then
                if acc.marker and effectLogReady(playerObj, "runtime_moddata_marker", NoCheat.Const.RuntimeModDataRepeatSeconds) then
                    emit(playerObj, "injection", "runtime_moddata_marker", "evidence",
                        "Inventory item carries a modData tag created by the injected runtime.", {
                            marker = acc.marker,
                            item = acc.markerItem,
                            autoBan = NoCheatServer.RuntimeAutoBan or nil,
                            alert = true
                        })
                    markSignalAndCorrelate(playerObj, "injection", "runtime_moddata_marker", "evidence")
                end

                if acc.negative and effectLogReady(playerObj, "negative_item_weight", NoCheat.Const.RuntimeModDataRepeatSeconds) then
                    emit(playerObj, "injection", "negative_item_weight", "evidence",
                        "An inventory item weighs less than nothing, which no vanilla item does.", {
                            item = acc.negative,
                            alert = true
                        })
                    markSignalAndCorrelate(playerObj, "injection", "negative_item_weight", "evidence")
                end

                if acc.helper and effectLogReady(playerObj, "helper_item_weight", NoCheat.Const.RuntimeModDataRepeatSeconds) then
                    emit(playerObj, "injection", "helper_item_weight", "high",
                        "A cherry or candy package weighs far outside its script value.", {
                            item = acc.helper,
                            alert = true
                        })
                    markSignalAndCorrelate(playerObj, "injection", "helper_item_weight", "high")
                end

                if checkWeight then
                    local zero = acc.capacity ~= nil
                        and acc.count >= NoCheat.Const.RuntimeCarryZeroMinItems
                        and acc.weight >= NoCheat.Const.RuntimeCarryZeroMinKg
                        and math.abs(acc.capacity) < NoCheat.Const.RuntimeCarryZeroMaxKg
                    if zero then
                        state.zeroRun = (state.zeroRun or 0) + 1
                        if state.zeroRun >= NoCheat.Const.RuntimeCarryZeroSamples
                            and effectLogReady(playerObj, "weightless_inventory", NoCheat.Const.RuntimeModDataRepeatSeconds) then
                            emit(playerObj, "injection", "weightless_inventory", "high",
                                "Inventory holds loose weight but reports almost none.", {
                                    items = acc.count,
                                    looseKg = string.format("%.1f", acc.weight),
                                    reportedKg = string.format("%.3f", acc.capacity),
                                    alert = true
                                })
                            markSignalAndCorrelate(playerObj, "injection", "weightless_inventory", "high")
                            state.zeroRun = 0
                        end
                    else
                        state.zeroRun = 0
                    end
                end
            end
        end
    end
end

-- A window (or window frame) within the radius, or nil when the squares
-- around the player are not loaded and nothing can be said.
local function windowNearPlayer(playerObj)
    local cell = getCell()
    if not cell then
        return nil
    end
    local px = math.floor(playerObj:getX())
    local py = math.floor(playerObj:getY())
    local pz = math.floor(playerObj:getZ())
    local radius = NoCheat.Const.RuntimeWindowSearchRadius
    local seen = false
    for dx = -radius, radius do
        for dy = -radius, radius do
            local square = cell:getGridSquare(px + dx, py + dy, pz)
            if square then
                seen = true
                local objects = square:getObjects()
                for k = 0, objects:size() - 1 do
                    local object = objects:get(k)
                    if instanceof(object, "IsoWindow") or instanceof(object, "IsoWindowFrame") then
                        return true
                    end
                    if instanceof(object, "IsoThumpable") and object.isWindow and object:isWindow() then
                        return true
                    end
                end
            end
        end
    end
    if not seen then
        return nil
    end
    return false
end

local function climbWindowState(playerObj)
    local ok, text = pcall(function() return tostring(playerObj:getCurrentState()) end)
    return ok and text ~= nil and text:find("ClimbThroughWindow", 1, true) ~= nil
end

-- Two movement fingerprints of the injected tile walker / no-clip.  Sampled on
-- the same cadence as the speed check, which misses it: its speed (8-19 tiles
-- per second) is partly under that check's threshold.
local function inspectInjectedMovement()
    if not NoCheat.isRuntimeBehaviorEnabled() or not getOnlinePlayers then
        return
    end
    local players = getOnlinePlayers()
    if not players then
        return
    end

    local at = now()
    local const = NoCheat.Const
    for i = 0, players:size() - 1 do
        local playerObj = players:get(i)
        if playerObj and not isStaff(playerObj) then
            local key = playerKey(playerObj)
            local state = NoCheatServer.RuntimeMoveStates[key] or { hits = {}, windowRun = 0, emptyRun = 0 }
            NoCheatServer.RuntimeMoveStates[key] = state

            pcall(function()
                if playerObj:getVehicle() ~= nil then
                    state.last = nil
                    state.windowRun = 0
                    state.emptyRun = 0
                    return
                end

                local x = tonumber(playerObj:getX())
                local y = tonumber(playerObj:getY())
                if not x or not y then
                    return
                end

                -- Tile-centre arrivals.
                local aligned = math.abs((x - math.floor(x)) - 0.5) <= const.RuntimeAlignedTolerance
                    and math.abs((y - math.floor(y)) - 0.5) <= const.RuntimeAlignedTolerance
                local last = state.last
                -- Click-to-move ends exactly on a tile centre, so one aligned
                -- stop is normal.  The injected walker is aligned at both ends
                -- of every hop, so the previous sample must be aligned too.
                -- Walking to a square for a timed action (farming, looting)
                -- also ends on a centre, so the hop must also be faster than
                -- anyone moves on foot.
                if aligned and last and last.aligned then
                    local hop = NoCheat.distance2d(last.x, last.y, x, y)
                    local elapsed = at - (last.at or at)
                    if hop >= const.RuntimeAlignedMinMove and elapsed > 0
                        and (hop / elapsed) >= const.RuntimeAlignedMinSpeed then
                        state.hits[#state.hits + 1] = at
                    end
                end
                state.last = { x = x, y = y, aligned = aligned, at = at }

                local fresh = {}
                for h = 1, #state.hits do
                    if (at - state.hits[h]) <= const.RuntimeAlignedWindowSeconds then
                        fresh[#fresh + 1] = state.hits[h]
                    end
                end
                state.hits = fresh
                if #fresh >= const.RuntimeAlignedHits
                    and effectLogReady(playerObj, "tile_centre_travel", const.RuntimeAlignedRepeatSeconds) then
                    emit(playerObj, "injection", "tile_centre_travel", "high",
                        "Player keeps arriving exactly on tile centres after covering distance.", {
                            arrivals = #fresh,
                            windowSeconds = const.RuntimeAlignedWindowSeconds,
                            alert = true
                        })
                    markSignalAndCorrelate(playerObj, "injection", "tile_centre_travel", "high")
                    state.hits = {}
                end

                -- Climb-through-window state without a window.
                if climbWindowState(playerObj) then
                    state.windowRun = (state.windowRun or 0) + 1
                    local window = windowNearPlayer(playerObj)
                    if window == false then
                        state.emptyRun = (state.emptyRun or 0) + 1
                    elseif window == true then
                        state.emptyRun = 0
                    end
                    if state.emptyRun >= const.RuntimeWindowEmptySamples
                        and effectLogReady(playerObj, "window_state_without_window", const.RuntimeWindowRepeatSeconds) then
                        emit(playerObj, "injection", "window_state_without_window", "evidence",
                            "Player is held in the climb-through-window state with no window nearby.", {
                                samples = state.emptyRun,
                                radius = const.RuntimeWindowSearchRadius,
                                alert = true
                            })
                        markSignalAndCorrelate(playerObj, "injection", "window_state_without_window", "evidence")
                    elseif state.windowRun >= const.RuntimeWindowStuckSamples
                        and effectLogReady(playerObj, "sustained_window_state", const.RuntimeWindowRepeatSeconds) then
                        emit(playerObj, "injection", "sustained_window_state", "warn",
                            "Player stayed in the climb-through-window state across many samples.", {
                                samples = state.windowRun,
                                alert = false
                            })
                    end
                else
                    state.windowRun = 0
                    state.emptyRun = 0
                end
            end)
        end
    end
end

-- Zombie kill aura: setHealth(-1) on every zombie in range, so a whole crowd
-- dies in one tick with no hit behind it.  Weapons, vehicles and fire also
-- kill crowds, so this only counts deaths next to an on-foot, non-staff player
-- with no staff member close by, and it only alerts well above the threshold.
NoCheatServer.ZombieDeaths = {}

local function nowMilliseconds()
    if getTimestampMs then
        local value = tonumber(getTimestampMs())
        if value then
            return value
        end
    end
    return now() * 1000
end

local function recordZombieDeath(zombie)
    local attacker = zombie.getAttackedBy and zombie:getAttackedBy() or nil
    if attacker ~= nil and instanceof(attacker, "IsoPlayer") and isStaff(attacker) then
        return
    end
    if zombie.isOnFire and zombie:isOnFire() then
        return
    end

    local const = NoCheat.Const
    local t = nowMilliseconds()
    local x, y = tonumber(zombie:getX()), tonumber(zombie:getY())
    if not x or not y then
        return
    end

    local list = {}
    local cutoff = t - const.ZombieBurstWindowMs
    local old = NoCheatServer.ZombieDeaths
    local from = math.max(1, #old - const.ZombieBurstBufferMax + 1)
    for i = from, #old do
        if old[i].t >= cutoff then
            list[#list + 1] = old[i]
        end
    end
    list[#list + 1] = { t = t, x = x, y = y }
    NoCheatServer.ZombieDeaths = list

    if #list < const.ZombieBurstCount then
        return
    end
    local radiusSquared = const.ZombieBurstRadius * const.ZombieBurstRadius
    local nearby = 0
    for i = 1, #list do
        local dx, dy = list[i].x - x, list[i].y - y
        if (dx * dx) + (dy * dy) <= radiusSquared then
            nearby = nearby + 1
        end
    end
    if nearby < const.ZombieBurstCount or not getOnlinePlayers then
        return
    end

    local players = getOnlinePlayers()
    if not players then
        return
    end
    local culprit, culpritDistance = nil, nil
    local staffRadius = const.ZombieBurstStaffRadius
    for i = 0, players:size() - 1 do
        local playerObj = players:get(i)
        if playerObj then
            local distance = NoCheat.distance2d(x, y, playerObj:getX(), playerObj:getY())
            if isStaff(playerObj) then
                if distance <= staffRadius then
                    return
                end
            elseif distance <= const.ZombieBurstRadius and playerObj:getVehicle() == nil
                and (not culpritDistance or distance < culpritDistance) then
                culprit, culpritDistance = playerObj, distance
            end
        end
    end
    if not culprit or not effectLogReady(culprit, "zombie_death_burst", const.ZombieBurstRepeatSeconds) then
        return
    end

    local strong = nearby >= (const.ZombieBurstCount * const.ZombieBurstAlertFactor)
    emit(culprit, "injection", "zombie_death_burst", strong and "high" or "warn",
        "Many zombies died at once around an on-foot player.", {
            deaths = nearby,
            windowMs = const.ZombieBurstWindowMs,
            radius = const.ZombieBurstRadius,
            alert = strong
        })
    if strong then
        markSignalAndCorrelate(culprit, "injection", "zombie_death_burst", "high")
    end
    NoCheatServer.ZombieDeaths = {}
end

local function onZombieDead(zombie)
    if not zombie or not NoCheat.isRuntimeBehaviorEnabled() then
        return
    end
    local ok, err = pcall(recordZombieDeath, zombie)
    if not ok and not NoCheatServer.ZombieDeathErrorLogged then
        NoCheatServer.ZombieDeathErrorLogged = true
        print("[NoCheat][ERROR] zombie_death_burst: " .. tostring(err))
    end
end

local function onTick()
    local at = now()
    NoCheatServer.TickCache = {}
    local flushSeconds = math.max(1, tonumber(NoCheat.Const.LogFlushSeconds) or 1)
    if (at - NoCheatServer.LastLogFlushAt) >= flushSeconds then
        NoCheatServer.LastLogFlushAt = at
        flushLogQueue()
        if NoCheatBridge then
            NoCheatBridge.flush()
        end
    end

    if not NoCheat.isEnabled() then
        return
    end

    if (at - NoCheatServer.LastTick.adminPower) >= NoCheat.Const.AdminPowerSweepSeconds then
        NoCheatServer.LastTick.adminPower = at
        inspectAdminPowers()
    end

    if (at - NoCheatServer.LastTick.skill) >= NoCheat.Const.SkillSweepSeconds then
        NoCheatServer.LastTick.skill = at
        inspectSkills()
    end

    if (at - NoCheatServer.LastTick.teleport) >= NoCheat.Const.TeleportSampleSeconds then
        NoCheatServer.LastTick.teleport = at
        inspectTeleport()
    end

    if (at - NoCheatServer.LastTick.movement) >= NoCheat.Const.MovementSpeedSampleSeconds then
        NoCheatServer.LastTick.movement = at
        inspectMovementSpeed()
    end

    if (at - NoCheatServer.OriginConfig.loadedAt) >= NoCheat.Const.OriginConfigReloadSeconds then
        -- Stamped first so a failing read is retried on the period, not every tick.
        NoCheatServer.OriginConfig.loadedAt = at
        local okConfig, configError = pcall(loadOriginConfig)
        if not okConfig then
            print("[NoCheat][ERROR] origens/itens_rastreados: " .. tostring(configError))
        end
    end

    if (at - NoCheatServer.LastTick.carry) >= NoCheat.Const.CarrySampleSeconds then
        NoCheatServer.LastTick.carry = at
        inspectCarryWeight()
    end

    if (at - NoCheatServer.LastTick.stamina) >= NoCheat.Const.StaminaSampleSeconds then
        NoCheatServer.LastTick.stamina = at
        inspectStamina()
    end


    if (at - NoCheatServer.LastTick.integrity) >= 30 then
        NoCheatServer.LastTick.integrity = at
        inspectClientIntegrity()
    end

    if (at - NoCheatServer.LastTick.identity) >= NoCheat.Const.IdentitySweepSeconds then
        NoCheatServer.LastTick.identity = at
        inspectIdentity()
    end

    if (at - NoCheatServer.LastTick.runtimeModData) >= NoCheat.Const.RuntimeModDataSweepSeconds then
        NoCheatServer.LastTick.runtimeModData = at
        inspectRuntimeInventory()
    end

    if (at - NoCheatServer.LastTick.injectedMovement) >= NoCheat.Const.MovementSpeedSampleSeconds then
        NoCheatServer.LastTick.injectedMovement = at
        inspectInjectedMovement()
    end

    if (at - NoCheatServer.LastTick.transferFlush) >= NoCheat.Const.TransferFlushSeconds then
        NoCheatServer.LastTick.transferFlush = at
        flushTransferLedger()
    end

    if (at - NoCheatServer.LastTick.prune) >= NoCheat.Const.StatePruneSeconds then
        NoCheatServer.LastTick.prune = at
        pruneOfflineState()
    end
end

local function onDisconnect(playerObj)
    if not playerObj then
        return
    end
    local key = playerKey(playerObj)
    emitRateLimitSummary(playerObj, NoCheatServer.ClientRateLimits[key])
    -- Teleporting and logging out before the re-check must not erase the jump.
    local pending = NoCheatServer.TeleportPending[key]
    if pending then
        NoCheatServer.TeleportPending[key] = nil
        emitTeleport(playerObj, key, pending, teleportExplanation(key, pending.at))
    end
    NoCheatServer.TeleportExplain[key] = nil
    NoCheatServer.OriginStates[key] = nil
    NoCheatServer.TransferIds[key] = nil
    NoCheatServer.OriginExplain[key] = nil
    NoCheatServer.ClientRateLimits[key] = nil
    NoCheatServer.PositionSnapshots[key] = nil
    NoCheatServer.MovementSnapshots[key] = nil
    NoCheatServer.MovementStates[key] = nil
    NoCheatServer.CarryStates[key] = nil
    NoCheatServer.StaminaStates[key] = nil
    NoCheatServer.RuntimeStates[key] = nil
    NoCheatServer.RuntimeMoveStates[key] = nil
    NoCheatServer.SkillSnapshots[key] = nil
    NoCheatServer.PowerSnapshots[key] = nil
    NoCheatServer.InsertEvents[key] = nil
    NoCheatServer.RecentSignals[key] = nil
    NoCheatServer.ClientIntegrity[key] = nil
    NoCheatServer.IdentityStates[key] = nil
    NoCheatServer.TransferRecent[key] = nil
    NoCheatServer.RecentCommands[key] = nil
    NoCheatServer.WoodworkXp[key] = nil

    local prefix = key .. ":"
    local keyedBuckets = {
        NoCheatServer.ClientCooldowns,
        NoCheatServer.TeleportLastLogged,
        NoCheatServer.PowerLastTransitions,
        NoCheatServer.VehicleLastEvents,
        NoCheatServer.EffectLastLogged
    }
    for i = 1, #keyedBuckets do
        for bucketKey, _ in pairs(keyedBuckets[i]) do
            if tostring(bucketKey):sub(1, #prefix) == prefix then
                keyedBuckets[i][bucketKey] = nil
            end
        end
    end

    for transitionKey, pending in pairs(NoCheatServer.PendingPowerReports) do
        if pending and pending.playerObj == playerObj then
            NoCheatServer.PendingPowerReports[transitionKey] = nil
        end
    end
    flushLogQueue()
    if NoCheatBridge then
        NoCheatBridge.flush()
    end
end

Events.OnClientCommand.Add(onClientCommand)
Events.OnTick.Add(onTick)
if Events.OnZombieDead then
    Events.OnZombieDead.Add(onZombieDead)
end
if Events.OnDisconnect then
    Events.OnDisconnect.Add(onDisconnect)
    NoCheatServer.HasDisconnectEvent = true
end

-- Without this every sweep lines up on the same tick once a minute and the
-- whole per-player cost lands in one frame.  Offsetting the phases spreads it.
do
    local bootAt = now()
    NoCheatServer.LastTick.adminPower = bootAt
    NoCheatServer.LastTick.skill = bootAt - 7
    NoCheatServer.LastTick.teleport = bootAt - 3
    NoCheatServer.LastTick.movement = bootAt - 1
    NoCheatServer.LastTick.carry = bootAt - 2
    NoCheatServer.LastTick.stamina = bootAt - 4
    NoCheatServer.LastTick.integrity = bootAt - 11
    NoCheatServer.LastTick.identity = bootAt - 1
    NoCheatServer.LastTick.runtimeModData = bootAt - 3
    NoCheatServer.LastTick.injectedMovement = bootAt - 2
    NoCheatServer.LastTick.transferFlush = bootAt - 30
    NoCheatServer.LastTick.prune = bootAt
end

applySandboxConfig()
if NoCheatBridge then
    NoCheatBridge.applySandboxConfig()
end
if NoCheat.isEnabled() then
    print("[NoCheat] Server logger 1.7.1 loaded. Logs: Zomboid/Lua/" .. NoCheat.Log.Root .. "/" .. dayText())
    if NoCheatServer.HasDisconnectEvent then
        print("[NoCheat] Events.OnDisconnect disponivel; estado limpo na saida do jogador.")
    else
        print("[NoCheat] Events.OnDisconnect indisponivel neste ambiente; usando limpeza periodica a cada " .. tostring(NoCheat.Const.StatePruneSeconds) .. "s.")
    end
    if NoCheatBridge and NoCheatBridge.Enabled then
        print("[NoCheat] Discord bridge enabled. Queue: Zomboid/mod_storage/nocheat/" .. NoCheat.Log.Root .. "/" .. dayText() .. "/" .. NoCheatBridge.FileName)
    end
    emit(nil, "system", "mod_loaded", "info", "NoCheat server logger loaded.", {
        version = "1.7.1"
    })
end
