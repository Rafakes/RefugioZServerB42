if not isClient() then
    return
end

require "NoCheat/00_NoCheat_Shared"

if _G.__NoCheatClientLoaded then
    return
end
_G.__NoCheatClientLoaded = true

local NoCheatClient = {}
NoCheatClient.LastInsertAt = 0
NoCheatClient.LastMenuKeyAt = 0
NoCheatClient.LastHeartbeatAt = 0
NoCheatClient.ReadyReported = false
NoCheatClient.LastAvoidDamageInspectAt = 0
NoCheatClient.AvoidDamageSamples = 0
NoCheatClient.AvoidDamageReported = false
NoCheatClient.LastReportAt = {}
NoCheatClient.ReportedMenu = {}
NoCheatClient.ReportedFailures = {}
NoCheatClient.LastMenuScanAt = 0
NoCheatClient.GlobalBaseline = nil
NoCheatClient.GlobalBaselineAt = 0
NoCheatClient.LastGlobalDiffAt = 0
NoCheatClient.ReportedGlobals = {}
NoCheatClient.Hooks = {}
NoCheatClient.PowerSnapshot = nil
NoCheatClient.LastPowerInspectAt = 0
NoCheatClient.CommandContext = nil

local function now()
    return os.time()
end

local function localPlayer()
    if getPlayer then
        return getPlayer()
    end
    return nil
end

local function reportKey(kind, fields)
    fields = fields or {}
    return tostring(kind)
        .. ":" .. tostring(fields.signature or fields.power or fields.action or fields.item or "")
        .. ":" .. tostring(fields.enabled or "")
end

local function canReport(kind, fields, cooldown)
    cooldown = cooldown or NoCheat.Const.ClientReportCooldownSeconds
    local at = now()
    local key = reportKey(kind, fields)
    local last = NoCheatClient.LastReportAt[key] or 0
    if (at - last) < cooldown then
        return false
    end
    return true
end

local function currentSteamText()
    if not _G.getCurrentUserSteamID then
        return nil
    end
    local ok, value = pcall(function() return getCurrentUserSteamID() end)
    if not ok or value == nil then
        return nil
    end
    local text = tostring(value)
    if text:match("^%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d%d$") then
        return text
    end
    return nil
end

local function currentUsername()
    if _G.getOnlineUsername then
        local ok, value = pcall(function() return getOnlineUsername() end)
        if ok and value and tostring(value) ~= "" then
            return tostring(value)
        end
    end
    local playerObj = localPlayer()
    if not playerObj then
        return "unknown"
    end
    local ok, value = pcall(function() return playerObj:getUsername() end)
    if ok and value then
        return tostring(value)
    end
    return "unknown"
end

local function playerPositionText()
    return NoCheat.getPositionText(localPlayer())
end

local function sendReport(kind, fields, cooldown)
    if not NoCheat.isEnabled() then
        return false
    end
    fields = fields or {}
    local playerObj = localPlayer()
    if not playerObj or not sendClientCommand then
        return false
    end
    if not canReport(kind, fields, cooldown) then
        return false
    end
    fields.kind = kind
    fields.clientPos = playerPositionText()
    fields.steamHint = currentSteamText()
    local ok = pcall(function()
        sendClientCommand(playerObj, NoCheat.Net.Module, NoCheat.Net.ReportCommand, fields)
    end)
    if not ok then
        return false
    end
    NoCheatClient.LastReportAt[reportKey(kind, fields)] = now()
    return true
end

local function safeString(value, maxLen)
    return NoCheat.safeText(value, maxLen or NoCheat.Const.ClientReportMaxText)
end

local function boolValue(value)
    return value == true or tostring(value) == "true"
end

-- Isolates each hook so that one failing API cannot silently take the rest of
-- the client logger down with it.  The first failure of each label is reported
-- once, which is what tells the server a detector stopped working.
local function safeCall(label, fn)
    local ok, err = pcall(fn)
    if ok then
        return true
    end
    if not NoCheatClient.ReportedFailures[label] then
        NoCheatClient.ReportedFailures[label] = true
        sendReport("client_hook_error", {
            hook = safeString(label, 80),
            error = safeString(err, 180),
            source = "safeCall"
        }, 60)
    end
    return false
end

local function getAccessText()
    local playerObj = localPlayer()
    if not playerObj then
        return "none"
    end
    local ok, value = pcall(function() return playerObj:getAccessLevel() end)
    if ok and value then
        return safeString(value, 40)
    end
    return "none"
end

local function vehicleLabel(vehicle)
    if not vehicle then
        return ""
    end
    local parts = {}
    local okScript, scriptName = pcall(function()
        if vehicle.getScriptName then
            return vehicle:getScriptName()
        end
        return nil
    end)
    if okScript and scriptName then
        parts[#parts + 1] = tostring(scriptName)
    end
    local okId, id = pcall(function()
        if vehicle.getId then
            return vehicle:getId()
        end
        return nil
    end)
    if okId and id then
        parts[#parts + 1] = "id=" .. tostring(id)
    end
    return safeString(table.concat(parts, " "), 120)
end

local function partLabel(part)
    if not part then
        return ""
    end
    local okId, id = pcall(function()
        if part.getId then
            return part:getId()
        end
        return nil
    end)
    if okId and id then
        return safeString(id, 80)
    end
    return safeString(part, 80)
end

local function reportVehicle(action, source, vehicle, part, value)
    sendReport("vehicle_cheat", {
        action = action,
        source = source,
        vehicle = vehicleLabel(vehicle),
        part = partLabel(part),
        value = safeString(value, 80)
    }, 1)
end

local function onKeyPressed(key)
    if not NoCheat.isEnabled() then
        return
    end

    local at = now()
    local keyCode = tonumber(key)

    if keyCode == NoCheat.Const.InsertKeyCode
        and (at - NoCheatClient.LastInsertAt) >= NoCheat.Const.InsertCooldownSeconds then
        NoCheatClient.LastInsertAt = at
        sendReport("insert_pressed", {
            keyCode = tostring(key),
            source = "Events.OnKeyPressed"
        }, NoCheat.Const.InsertCooldownSeconds)
    end

    -- This public Build 42 menu uses F1 (59) by default.  A key press alone is
    -- only an input signal; the server correlates it with stronger evidence.
    if keyCode == NoCheat.Const.MenuHotKeyCode
        and (at - NoCheatClient.LastMenuKeyAt) >= NoCheat.Const.MenuHotKeyCooldownSeconds then
        NoCheatClient.LastMenuKeyAt = at
        sendReport("ether_menu_key_pressed", {
            keyCode = tostring(key),
            source = "Events.OnKeyPressed"
        }, NoCheat.Const.MenuHotKeyCooldownSeconds)
    end
end

-- Keep signatures split in the source.  The public menu can refuse to compile
-- mod Lua files that contain its primary global name as a contiguous string.
local function signature(parts)
    return table.concat(parts, "")
end

local MenuGlobalNameParts = {
    { "Et", "her", "Main" },
    { "Et", "her", "LuaCompiler" },
    { "Et", "her", "HackMenu" },
    { "Et", "her", "AdminMenu" },
    { "Et", "her", "DebugMenu" },
    { "Et", "her", "Panel" },
    { "Et", "her", "VehicleMenu" }
}

-- Names with no plausible use outside the menu: one hit is already evidence.
local MenuStrongApiParts = {
    { "toggle", "Anti", "Cheat", "By", "pass" },
    { "is", "Anti", "Cheat", "By", "pass" },
    { "get", "Anti", "Cheat", "12", "Status" },
    { "get", "Anti", "Cheat", "8", "Status" },
    { "toggle", "Block", "Compile", "Lua", "With", "Bad", "Words" },
    { "hack", "Admin", "Access" },
    { "safe", "Player", "Tele", "port" },
    { "is", "Sync", "Block", "er" },
    { "get", "Menu", "Key", "ID" },
    { "set", "Menu", "Key", "ID" }
}

-- Names that a permissive admin mod could plausibly also define.  These only
-- count as evidence when at least two of them appear together.
local MenuWeakApiParts = {
    { "toggle", "Enable", "God", "Mode" },
    { "is", "Enable", "God", "Mode" },
    { "toggle", "Enable", "No", "clip" },
    { "toggle", "Enable", "In", "visible" },
    { "learn", "All", "Recipes" },
    { "max", "All", "Skills" },
    { "activate", "License" },
    { "is", "Full", "Version" },
    { "require", "Extra" }
}

-- Name lists only ever catch the menu they were written for.  This check is
-- name independent: legitimate mods declare their globals while the game
-- loads, so a global that appears long after load was injected at runtime.
-- It does not prove a cheat on its own, but it names the thing that appeared,
-- which is what lets a new menu be identified at all.
-- Observed leaking from vanilla and from popular mods during normal play.
-- They never count toward a detection.
local BenignGlobalNames = {
    modal = true, player = true, window = true, option = true, campfire = true,
    description = true, descriptionBT = true, shouldBeVisible = true,
    displayCursorReminder = true, ISWorldMap_instance = true,
    doTimedAction = true, otherPlayer = true, objAdjSqr = true,
    item = true, items = true, result = true, index = true, data = true,
    text = true, name = true, value = true, list = true, count = true,
    obj = true, temp = true, self = true, instance = true, panel = true,
    button = true, entry = true, target = true, current = true, total = true
}

-- A single global carrying one of these is already worth an alert whatever the
-- batch size: no legitimate mod names things this way.
local SuspiciousGlobalTokens = {
    "cheat", "hack", "bypass", "aimbot", "wallhack", "noclip", "godmode",
    "esp_", "_esp", "antiche", "trainer", "injector"
}

local function looksSuspicious(name)
    local lowered = tostring(name):lower()
    for i = 1, #SuspiciousGlobalTokens do
        if lowered:find(SuspiciousGlobalTokens[i], 1, true) then
            return true
        end
    end
    return false
end

local function snapshotGlobalNames()
    local names = {}
    local ok = pcall(function()
        for key, _ in pairs(_G) do
            if type(key) == "string" then
                names[key] = true
            end
        end
    end)
    if not ok then
        return nil
    end
    return names
end

local function inspectNewGlobals()
    local at = now()

    if not NoCheatClient.GlobalBaseline then
        if NoCheatClient.GlobalBaselineAt == 0 then
            NoCheatClient.GlobalBaselineAt = at
            return
        end
        -- Wait out lazy mod initialisation before freezing the baseline.
        if (at - NoCheatClient.GlobalBaselineAt) < NoCheat.Const.GlobalBaselineDelaySeconds then
            return
        end
        NoCheatClient.GlobalBaseline = snapshotGlobalNames()
        return
    end

    if (at - NoCheatClient.LastGlobalDiffAt) < NoCheat.Const.GlobalDiffSeconds then
        return
    end
    NoCheatClient.LastGlobalDiffAt = at

    local current = snapshotGlobalNames()
    if not current then
        return
    end

    local added = {}
    local suspicious = false
    for key, _ in pairs(current) do
        if not NoCheatClient.GlobalBaseline[key]
            and not NoCheatClient.ReportedGlobals[key]
            and not BenignGlobalNames[key] then
            added[#added + 1] = key
            if looksSuspicious(key) then
                suspicious = true
            end
        end
    end

    -- Names are remembered either way, so the same leak is not counted twice.
    for i = 1, #added do
        NoCheatClient.ReportedGlobals[added[i]] = true
    end

    if #added == 0 then
        return
    end
    if not suspicious and #added < NoCheat.Const.GlobalMinCluster then
        return
    end

    table.sort(added)
    local capped = {}
    local limit = NoCheat.Const.GlobalReportMax
    for i = 1, math.min(#added, limit) do
        capped[#capped + 1] = added[i]
    end

    sendReport("unexpected_globals", {
        signature = safeString(table.concat(capped, ","), 300),
        added = tostring(#added),
        suspicious = suspicious and "true" or "false",
        source = "global_diff"
    }, 30)
end

local function collectApiMatches(parts)
    local found = {}
    for i = 1, #parts do
        local name = signature(parts[i])
        if type(rawget(_G, name)) == "function" then
            found[#found + 1] = name
        end
    end
    return found
end

local function reportMenuOnce(kind, signature, detail, source)
    local key = kind .. ":" .. tostring(signature)
    if NoCheatClient.ReportedMenu[key] then
        return
    end
    local sent = sendReport(kind, {
        signature = safeString(signature, 120),
        detail = safeString(detail, 220),
        source = safeString(source, 80)
    }, 1)
    if sent then
        NoCheatClient.ReportedMenu[key] = true
        pcall(function()
            local playerObj = localPlayer()
            if not playerObj or not sendClientCommand then
                return
            end
            sendClientCommand(playerObj, "ISLogSystem", "writeLog", {
                loggerName = "admin",
                logText = "[NoCheat] [" .. tostring(currentSteamText() or "unknown steam id")
                    .. "] " .. currentUsername()
                    .. " - " .. safeString(detail, 160)
                    .. " (" .. safeString(signature, 120) .. ")"
            })
        end)
    end
end

local function inspectMenu()
    for i = 1, #MenuGlobalNameParts do
        local name = signature(MenuGlobalNameParts[i])
        if rawget(_G, name) ~= nil then
            reportMenuOnce("ether_globals_detected", name, "Known menu global exists in client Lua state.", "global_scan")
        end
    end

    local mainName = signature({ "Et", "her", "Main" })
    local menuRoot = rawget(_G, mainName)
    if menuRoot ~= nil then
        reportMenuOnce("ether_detected", mainName, "Known menu table exists in client Lua state.", "global_scan")
        local okInstance, instance = pcall(function()
            if type(menuRoot) == "table" then
                return menuRoot.instance
            end
            return nil
        end)
        if okInstance and instance ~= nil then
            reportMenuOnce("ether_panel_open", mainName .. ".instance", "Known menu instance exists in client Lua state.", "global_scan")
        end
    end

    local strong = collectApiMatches(MenuStrongApiParts)
    local weak = collectApiMatches(MenuWeakApiParts)
    if #strong >= 1 or #weak >= 2 then
        local matches = {}
        for i = 1, #strong do
            matches[#matches + 1] = strong[i]
        end
        for i = 1, #weak do
            matches[#matches + 1] = weak[i]
        end
        reportMenuOnce("ether_api_detected", table.concat(matches, ","),
            "Known menu API functions exist in client Lua state.", "api_global_scan")
    end
end

local function inspectAvoidDamage(playerObj, at)
    if (at - NoCheatClient.LastAvoidDamageInspectAt) < NoCheat.Const.AvoidDamageSampleSeconds then
        return
    end
    NoCheatClient.LastAvoidDamageInspectAt = at

    local enabled = false
    local supported = false
    if playerObj and playerObj.isAvoidDamage then
        local ok, value = pcall(function() return playerObj:isAvoidDamage() end)
        supported = ok
        enabled = ok and boolValue(value)
    end
    if not supported then
        return
    end

    if enabled then
        NoCheatClient.AvoidDamageSamples = NoCheatClient.AvoidDamageSamples + 1
        if NoCheatClient.AvoidDamageSamples >= NoCheat.Const.AvoidDamageConsecutiveSamples
            and not NoCheatClient.AvoidDamageReported then
            if sendReport("avoid_damage_persistent", {
                samples = tostring(NoCheatClient.AvoidDamageSamples),
                sampleSeconds = tostring(NoCheat.Const.AvoidDamageSampleSeconds),
                source = "IsoPlayer.isAvoidDamage"
            }, 30) then
                NoCheatClient.AvoidDamageReported = true
            end
        end
    else
        NoCheatClient.AvoidDamageSamples = 0
        NoCheatClient.AvoidDamageReported = false
    end
end

local function sendHeartbeat(kind, source)
    local at = now()
    if kind == "client_ready" and NoCheatClient.ReadyReported then
        return
    end
    if kind ~= "client_ready" and (at - NoCheatClient.LastHeartbeatAt) < NoCheat.Const.ClientHeartbeatSeconds then
        return
    end
    if sendReport(kind, { source = source }, kind == "client_ready" and 10 or NoCheat.Const.ClientHeartbeatSeconds) then
        NoCheatClient.LastHeartbeatAt = at
        if kind == "client_ready" then
            NoCheatClient.ReadyReported = true
        end
    end
end

local function hookFunction(tableObj, functionName, hookName, wrapperFactory)
    if not tableObj or not functionName or NoCheatClient.Hooks[hookName] then
        return false
    end
    local original = tableObj[functionName]
    if type(original) ~= "function" then
        return false
    end
    tableObj[functionName] = wrapperFactory(original)
    NoCheatClient.Hooks[hookName] = true
    return true
end

-- Runtime injector (native DLL inside the client JVM).  It cannot be seen from
-- outside, but it has to live in the Lua environment to hook the UI and the
-- timed-action queue, and what it leaves there is name-stable:
--   * globals carrying its prefix;
--   * a context menu entry added through ISContextMenu:addOption;
--   * ISBaseTimedAction.begin / ISReloadWeaponAction.BeginAutomaticReload
--     replaced by a Java function (and put back when the feature is turned
--     off, so the comparison runs against the load-time function).
-- A report here is only a claim by the client; the server decides what it is
-- worth (see processRuntimeInjection).
NoCheatClient.FunctionBaseline = {}

local function functionText(fn)
    local ok, text = pcall(function() return tostring(fn) end)
    if ok and text then
        return text
    end
    return "?"
end

local function hasRuntimePrefix(text)
    return tostring(text):lower():find(NoCheat.RuntimeSignature.prefix, 1, true) ~= nil
end

local function inspectRuntimeFunctions()
    local specs = NoCheat.RuntimeSignature.hookedFunctions
    for i = 1, #specs do
        local holder = rawget(_G, specs[i][1])
        if type(holder) == "table" then
            local name = specs[i][1] .. "." .. specs[i][2]
            local current = rawget(holder, specs[i][2])
            if type(current) == "function" then
                local text = functionText(current)
                local baseline = NoCheatClient.FunctionBaseline[name]
                if hasRuntimePrefix(text) then
                    reportMenuOnce("injected_runtime_detected", name,
                        "Timed-action function is backed by an injector class: " .. safeString(text, 120),
                        "function_swap_class")
                elseif baseline == nil then
                    NoCheatClient.FunctionBaseline[name] = current
                elseif baseline ~= current then
                    -- A Lua closure prints as "function...".  Anything else in
                    -- this slot is native code that a mod cannot supply.
                    local native = text:sub(1, 8) ~= "function"
                    reportMenuOnce("injected_runtime_detected", name,
                        "Timed-action function differs from its load-time value: " .. safeString(text, 120),
                        native and "function_swap_native" or "function_swap")
                end
            end
        end
    end
end

local function inspectRuntimeInjection()
    if not NoCheat.isRuntimeSignaturesEnabled() then
        return
    end
    local sig = NoCheat.RuntimeSignature

    for i = 1, #sig.globals do
        if rawget(_G, sig.globals[i]) ~= nil then
            reportMenuOnce("injected_runtime_detected", sig.globals[i],
                "Known injector global exists in client Lua state.", "global_scan")
        end
    end

    local prefixLength = #sig.prefix
    local found = nil
    pcall(function()
        for key, _ in pairs(_G) do
            if type(key) == "string" and key:sub(1, prefixLength):lower() == sig.prefix then
                found = key
                break
            end
        end
    end)
    if found then
        reportMenuOnce("injected_runtime_detected", found,
            "Global carrying the injector prefix exists in client Lua state.", "global_prefix_scan")
    end

    inspectRuntimeFunctions()
end

local function hookContextMenuOption()
    if not ISContextMenu then
        return
    end
    hookFunction(ISContextMenu, "addOption", "ISContextMenu.addOption", function(original)
        return function(self, name, ...)
            if name == NoCheat.RuntimeSignature.menuOption and NoCheat.isRuntimeSignaturesEnabled() then
                -- Must never break menu construction, whatever happens here.
                pcall(reportMenuOnce, "injected_runtime_detected", "menu:" .. tostring(name),
                    "Injector context menu entry was added.", "menu_option")
            end
            return original(self, name, ...)
        end
    end)
end

local function detectPowerState(playerObj, power)
    if not playerObj then
        return false
    end
    local spec = NoCheat.AdminPowerSpecs[power]
    local method = spec and spec.getter
    if not method or not playerObj[method] then
        return false
    end
    local ok, value = pcall(function() return playerObj[method](playerObj) end)
    return ok and boolValue(value)
end

local function snapshotPowers(playerObj)
    local snapshot = {}
    for power, _ in pairs(NoCheat.AdminPowers) do
        snapshot[power] = detectPowerState(playerObj, power)
    end
    return snapshot
end

local function reportPowerChanges(before, after, source)
    for power, enabledAfter in pairs(after) do
        local enabledBefore = before and before[power] or false
        if enabledAfter ~= enabledBefore then
            sendReport("admin_power_toggle", {
                power = power,
                enabled = enabledAfter,
                access = getAccessText(),
                source = source
            }, 1)
        end
    end
end

local function inspectPowerStates(source)
    local playerObj = localPlayer()
    if not playerObj then
        return
    end

    local current = snapshotPowers(playerObj)
    if NoCheatClient.PowerSnapshot then
        reportPowerChanges(NoCheatClient.PowerSnapshot, current, source or "client_state_poll")
    else
        local inactive = {}
        reportPowerChanges(inactive, current, source or "client_state_initial")
    end
    NoCheatClient.PowerSnapshot = current
end

local function onPlayerUpdate(playerObj)
    if not NoCheat.isEnabled() or not playerObj or playerObj ~= localPlayer() then
        return
    end
    local at = now()

    if (at - NoCheatClient.LastMenuScanAt) >= NoCheat.Const.MenuScanSeconds then
        NoCheatClient.LastMenuScanAt = at
        safeCall("menuScan", inspectMenu)
        safeCall("runtimeScan", inspectRuntimeInjection)
    end

    safeCall("inspectAvoidDamage", function() inspectAvoidDamage(playerObj, at) end)
    safeCall("heartbeat", function() sendHeartbeat("client_heartbeat", "Events.OnPlayerUpdate") end)

    if (at - NoCheatClient.LastPowerInspectAt) < NoCheat.Const.AdminPowerSampleSeconds then
        return
    end
    NoCheatClient.LastPowerInspectAt = at
    safeCall("inspectPowerStates", function() inspectPowerStates("client_state_poll") end)
end

local function hookAdminPowerUi()
    if not ISAdminPowerUI then
        pcall(require, "ISUI/AdminPanel/ISAdminPowerUI")
    end
    if not ISAdminPowerUI then
        return
    end

    hookFunction(ISAdminPowerUI, "onClick", "ISAdminPowerUI.onClick", function(original)
        return function(self, button)
            local buttonName = tostring(button and button.internal or "")
            local playerObj = self and self.player or localPlayer()
            local before = nil
            if buttonName == "SAVE" then
                before = snapshotPowers(playerObj)
            end
            local result = original(self, button)
            if buttonName == "SAVE" then
                local after = snapshotPowers(playerObj)
                reportPowerChanges(before, after, "ISAdminPowerUI.onClick")
                NoCheatClient.PowerSnapshot = after
            end
            return result
        end
    end)
end

local function hookItemSpawn()
    if not ISItemsListTable then
        pcall(require, "ISUI/AdminPanel/ISItemsListTable")
    end
    if not ISItemsListTable then
        return
    end

    hookFunction(ISItemsListTable, "onAddItem", "ISItemsListTable.onAddItem", function(original)
        return function(self, button, scriptItem)
            local itemName = ""
            local count = ""
            local target = ""
            pcall(function()
                if scriptItem and scriptItem.getFullName then
                    itemName = tostring(scriptItem:getFullName())
                end
                if button and button.parent and button.parent.entry then
                    count = tostring(button.parent.entry:getText())
                end
                if self.viewer and self.viewer.playerSelect then
                    target = tostring((self.viewer.playerSelect.selected or 1) - 1)
                end
            end)
            local accepted = button and button.internal == "OK" and tonumber(count) ~= nil
            if accepted then
                NoCheatClient.CommandContext = "admin_item_spawn"
            end
            local result = original(self, button, scriptItem)
            NoCheatClient.CommandContext = nil
            if accepted then
                sendReport("admin_item_spawn", {
                    item = safeString(itemName, 120),
                    count = safeString(count, 20),
                    target = safeString(target, 80),
                    source = "ISItemsListTable.onAddItem"
                }, 1)
            end
            return result
        end
    end)

    hookFunction(ISItemsListTable, "onOptionMouseDown", "ISItemsListTable.onOptionMouseDown", function(original)
        return function(self, button, x, y)
            local internal = tostring(button and button.internal or "")
            local countByButton = {
                ADDITEM1 = 1,
                ADDITEM2 = 2,
                ADDITEM5 = 5
            }
            local count = countByButton[internal]
            if count then
                NoCheatClient.CommandContext = "admin_item_spawn"
            end
            local result = original(self, button, x, y)
            NoCheatClient.CommandContext = nil
            if count then
                local itemName = ""
                pcall(function()
                    if button.parent and button.parent.datas and button.parent.datas.selected then
                        local item = button.parent.datas.items[button.parent.datas.selected].item
                        if item and item.getFullName then
                            itemName = tostring(item:getFullName())
                        end
                    end
                end)
                sendReport("admin_item_spawn", {
                    item = safeString(itemName, 120),
                    count = tostring(count),
                    source = "ISItemsListTable.onOptionMouseDown"
                }, 1)
            end
            return result
        end
    end)
end

local function hookVehicleMechanics()
    if not ISVehicleMechanics then
        pcall(require, "Vehicles/ISUI/ISVehicleMechanics")
    end
    if ISVehicleMechanics then
        hookFunction(ISVehicleMechanics, "onCheatRepair", "ISVehicleMechanics.onCheatRepair", function(original)
            return function(playerObj, vehicle)
                local result = original(playerObj, vehicle)
                reportVehicle("repair_vehicle", "ISVehicleMechanics.onCheatRepair", vehicle, nil, "")
                return result
            end
        end)

        hookFunction(ISVehicleMechanics, "onCheatRepairPart", "ISVehicleMechanics.onCheatRepairPart", function(original)
            return function(playerObj, part)
                local vehicle = nil
                pcall(function()
                    if part and part.getVehicle then
                        vehicle = part:getVehicle()
                    end
                end)
                local result = original(playerObj, part)
                reportVehicle("repair_part", "ISVehicleMechanics.onCheatRepairPart", vehicle, part, "")
                return result
            end
        end)

        hookFunction(ISVehicleMechanics, "onCheatGetKey", "ISVehicleMechanics.onCheatGetKey", function(original)
            return function(playerObj, vehicle)
                local result = original(playerObj, vehicle)
                reportVehicle("get_key", "ISVehicleMechanics.onCheatGetKey", vehicle, nil, "")
                return result
            end
        end)

        hookFunction(ISVehicleMechanics, "onCheatHotwire", "ISVehicleMechanics.onCheatHotwire", function(original)
            return function(playerObj, vehicle, hotwired, broken)
                local result = original(playerObj, vehicle, hotwired, broken)
                reportVehicle("hotwire", "ISVehicleMechanics.onCheatHotwire", vehicle, nil, "")
                return result
            end
        end)

        hookFunction(ISVehicleMechanics, "onCheatSetConditionAux", "ISVehicleMechanics.onCheatSetConditionAux", function(original)
            return function(target, button, playerObj, part)
                local value = ""
                pcall(function()
                    if button and button.parent and button.parent.entry then
                        value = tostring(button.parent.entry:getText())
                    end
                end)
                local accepted = button and button.internal == "OK" and tonumber(value) ~= nil
                local result = original(target, button, playerObj, part)
                if not accepted then
                    return result
                end
                local vehicle = nil
                pcall(function()
                    if part and part.getVehicle then
                        vehicle = part:getVehicle()
                    end
                end)
                reportVehicle("set_part_condition", "ISVehicleMechanics.onCheatSetConditionAux", vehicle, part, value)
                return result
            end
        end)

        hookFunction(ISVehicleMechanics, "onCheatSetContentAmountAux", "ISVehicleMechanics.onCheatSetContentAmountAux", function(original)
            return function(target, button, playerObj, part)
                local value = ""
                pcall(function()
                    if button and button.parent and button.parent.entry then
                        value = tostring(button.parent.entry:getText())
                    end
                end)
                local accepted = button and button.internal == "OK" and tonumber(value) ~= nil
                local result = original(target, button, playerObj, part)
                if not accepted then
                    return result
                end
                local vehicle = nil
                pcall(function()
                    if part and part.getVehicle then
                        vehicle = part:getVehicle()
                    end
                end)
                reportVehicle("set_content_amount", "ISVehicleMechanics.onCheatSetContentAmountAux", vehicle, part, value)
                return result
            end
        end)

        hookFunction(ISVehicleMechanics, "onCheatToggle", "ISVehicleMechanics.onCheatToggle", function(original)
            return function(playerObj)
                local before = snapshotPowers(playerObj)
                local result = original(playerObj)
                local after = snapshotPowers(playerObj)
                reportPowerChanges(before, after, "ISVehicleMechanics.onCheatToggle")
                NoCheatClient.PowerSnapshot = after
                return result
            end
        end)

        hookFunction(ISVehicleMechanics, "onCheatRemoveAux", "ISVehicleMechanics.onCheatRemoveAux", function(original)
            return function(dummy, button, playerObj, vehicle)
                local accepted = button and button.internal ~= "NO"
                local result = original(dummy, button, playerObj, vehicle)
                if accepted then
                    reportVehicle("remove_vehicle", "ISVehicleMechanics.onCheatRemoveAux", vehicle, nil, "")
                end
                return result
            end
        end)
    end

    if not ISSpawnVehicleUI then
        pcall(require, "DebugUIs/ISSpawnVehicleUI")
    end
    if ISSpawnVehicleUI then
        hookFunction(ISSpawnVehicleUI, "onClick", "ISSpawnVehicleUI.onClick", function(original)
            return function(self, button)
                local internal = tostring(button and button.internal or "")
                local actionByButton = {
                    SPAWN = "spawn_vehicle",
                    GETKEY = "get_key",
                    REPAIR = "repair_vehicle"
                }
                local action = actionByButton[internal]
                local vehicle = ""
                pcall(function()
                    if action == "spawn_vehicle" and self.getVehicle then
                        vehicle = tostring(self:getVehicle())
                    elseif self.vehicle then
                        vehicle = vehicleLabel(self.vehicle)
                    end
                end)
                if action then
                    NoCheatClient.CommandContext = "vehicle_cheat"
                end
                local result = original(self, button)
                NoCheatClient.CommandContext = nil
                if action then
                    sendReport("vehicle_cheat", {
                        action = action,
                        source = "ISSpawnVehicleUI.onClick",
                        vehicle = safeString(vehicle, 120)
                    }, 1)
                end
                return result
            end
        end)
    end
end

local function hookTeleportUi()
    if not DebugContextMenu then
        pcall(require, "DebugUIs/DebugContextMenu")
    end
    if DebugContextMenu then
        hookFunction(DebugContextMenu, "onTeleportValid", "DebugContextMenu.onTeleportValid", function(original)
            return function(button, worldX, worldY, worldZ)
                sendReport("admin_teleport_ui", {
                    fromPos = playerPositionText(),
                    toPos = tostring(worldX or "") .. "," .. tostring(worldY or "") .. "," .. tostring(worldZ or ""),
                    source = "DebugContextMenu.onTeleportValid"
                }, 1)
                return original(button, worldX, worldY, worldZ)
            end
        end)
    end

    if not ISMiniMapInner then
        pcall(require, "ISUI/Maps/ISMiniMap")
    end
    if ISMiniMapInner then
        hookFunction(ISMiniMapInner, "onTeleport", "ISMiniMapInner.onTeleport", function(original)
            return function(self, worldX, worldY)
                sendReport("admin_teleport_ui", {
                    fromPos = playerPositionText(),
                    toPos = tostring(worldX or "") .. "," .. tostring(worldY or "") .. ",0",
                    source = "ISMiniMapInner.onTeleport"
                }, 1)
                return original(self, worldX, worldY)
            end
        end)
    end

    if not ISWorldMap then
        pcall(require, "ISUI/Maps/ISWorldMap")
    end
    if ISWorldMap then
        hookFunction(ISWorldMap, "onTeleport", "ISWorldMap.onTeleport", function(original)
            return function(self, worldX, worldY)
                sendReport("admin_teleport_ui", {
                    fromPos = playerPositionText(),
                    toPos = tostring(worldX or "") .. "," .. tostring(worldY or "") .. ",0",
                    source = "ISWorldMap.onTeleport"
                }, 1)
                return original(self, worldX, worldY)
            end
        end)
    end
end

local function hookSensitiveServerCommands()
    hookFunction(_G, "SendCommandToServer", "_G.SendCommandToServer", function(original)
        return function(command)
            local text = tostring(command or "")
            local result = original(command)

            local item = text:match('^/additem%s+"[^"]*"%s+"([^"]+)"')
            if item and NoCheatClient.CommandContext ~= "admin_item_spawn" then
                sendReport("admin_item_spawn", {
                    item = safeString(item, 120),
                    count = "1",
                    source = "SendCommandToServer:/additem"
                }, 1)
            end

            local destination = text:match("^/teleportto%s+(.+)$")
            if destination and NoCheatClient.CommandContext ~= "admin_teleport_ui" then
                sendReport("admin_teleport_ui", {
                    fromPos = playerPositionText(),
                    toPos = safeString(destination, 80),
                    source = "SendCommandToServer:/teleportto"
                }, 1)
            end

            local vehicleScript = text:match("^/addvehicle%s+(.+)$")
            if vehicleScript and NoCheatClient.CommandContext ~= "vehicle_cheat" then
                sendReport("vehicle_cheat", {
                    action = "spawn_vehicle",
                    vehicle = safeString(vehicleScript, 120),
                    source = "SendCommandToServer:/addvehicle"
                }, 1)
            end

            return result
        end
    end)
end

local function initHooks()
    if not NoCheat.isEnabled() then
        return
    end

    -- Readiness is reported before anything that can throw, so the server can
    -- tell "logger alive, one hook broken" apart from "logger never started".
    safeCall("clientReady", function() sendHeartbeat("client_ready", "initHooks") end)
    safeCall("inspectMenu", inspectMenu)
    safeCall("inspectRuntimeInjection", inspectRuntimeInjection)
    safeCall("hookContextMenuOption", hookContextMenuOption)
    safeCall("hookAdminPowerUi", hookAdminPowerUi)
    safeCall("hookItemSpawn", hookItemSpawn)
    safeCall("hookVehicleMechanics", hookVehicleMechanics)
    safeCall("hookTeleportUi", hookTeleportUi)
    safeCall("hookSensitiveServerCommands", hookSensitiveServerCommands)
    safeCall("inspectPowerStates", function() inspectPowerStates("client_state_initial") end)
end

-- The menu scan carries its own registrations.  Nothing else in this file can
-- prevent it from running, which is the property that matters most here.
local function menuScanTick()
    if not NoCheat.isEnabled() then
        return
    end
    safeCall("menuScan", inspectMenu)
    safeCall("runtimeScan", inspectRuntimeInjection)
    safeCall("newGlobals", inspectNewGlobals)
end

Events.OnKeyPressed.Add(onKeyPressed)
Events.OnPlayerUpdate.Add(onPlayerUpdate)
Events.OnGameStart.Add(initHooks)
Events.OnCreatePlayer.Add(function()
    initHooks()
end)
Events.EveryOneMinute.Add(initHooks)

Events.OnGameStart.Add(menuScanTick)
Events.OnCreatePlayer.Add(menuScanTick)
Events.EveryOneMinute.Add(menuScanTick)
