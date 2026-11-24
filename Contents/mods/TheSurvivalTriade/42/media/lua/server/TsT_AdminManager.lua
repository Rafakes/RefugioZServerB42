-- ============================================================
-- TsT_AdminManager.lua - Admin panel backend (server)
--
-- File I/O for the admin-editable catalog overlay (missions, daily
-- missions, shop items, faction events), permission-gated command
-- routing for the admin UI (TsT_UI_AdminPanel.lua), and player currency
-- (tampinhas) admin operations. Overlay files live under
-- Zomboid/Lua/TheSurvivalTriade/ as Lua tables serialized to .txt,
-- following the same pattern used by ZonesRefugioZ's editable data.
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.AdminManager = TsT.AdminManager or {}

local FILE_MISSIONS = "TheSurvivalTriade/tst_missions.txt"
local FILE_DAILY = "TheSurvivalTriade/tst_daily_missions.txt"
local FILE_SHOP = "TheSurvivalTriade/tst_shop_items.txt"
local FILE_EVENTS = "TheSurvivalTriade/tst_events.txt"
local FILE_BY_KIND = { missions = FILE_MISSIONS, dailyMissions = FILE_DAILY, shopItems = FILE_SHOP }

-- ------------------------------------------------------------
-- File I/O helpers (Lua-table-as-.txt, in the spirit of ZonesRefugioZ's
-- ZRZ_DataFiles.lua, but hand-parsed below since Kahlua has no loadstring)
-- ------------------------------------------------------------

local function logWarn(msg)
    print("[TsT] AVISO (AdminManager): " .. tostring(msg))
end

-- Kahlua (PZ's Lua sandbox) does not expose loadstring/load, so saved text
-- can never be executed as code - serialize()/parseSerializedContent() below
-- are a matched pair, a narrow hand-rolled literal format instead of real Lua.
local function escapeString(value)
    value = tostring(value)
    value = value:gsub("\\", "\\\\")
    value = value:gsub('"', '\\"')
    value = value:gsub("\n", "\\n")
    value = value:gsub("\r", "\\r")
    value = value:gsub("\t", "\\t")
    return '"' .. value .. '"'
end

local function serialize(value, indent)
    indent = indent or ""
    local valueType = type(value)
    if valueType == "nil" then return "nil" end
    if valueType == "number" or valueType == "boolean" then return tostring(value) end
    if valueType == "string" then return escapeString(value) end
    if valueType ~= "table" then return "nil" end

    local parts = { "{\n" }
    local nextIndent = indent .. "    "
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, key in ipairs(keys) do
        local prefix
        if type(key) == "number" then
            prefix = "[" .. tostring(key) .. "]"
        else
            prefix = "[" .. escapeString(tostring(key)) .. "]"
        end
        parts[#parts + 1] = nextIndent .. prefix .. " = " .. serialize(value[key], nextIndent) .. ",\n"
    end
    parts[#parts + 1] = indent .. "}"
    return table.concat(parts)
end

-- Parses exactly what serialize() above produces: "-- <comment>\nreturn {...}\n"
-- where {...} is a table literal of nested tables / nil / number / boolean /
-- escapeString()-quoted strings. Intentionally not a general Lua parser.
local function skipSpace(s, pos)
    local _, e = s:find("^%s*", pos)
    return e + 1
end

local function unescapeString(s)
    return (s:gsub("\\(.)", function(c)
        if c == "n" then return "\n" end
        if c == "t" then return "\t" end
        if c == "r" then return "\r" end
        return c
    end))
end

local function parseQuotedString(s, pos)
    local i = pos + 1
    local out = {}
    while true do
        local c = s:sub(i, i)
        if c == "" then error("unterminated string at position " .. pos) end
        if c == "\\" then
            out[#out + 1] = s:sub(i, i + 1)
            i = i + 2
        elseif c == '"' then
            i = i + 1
            break
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
    return unescapeString(table.concat(out)), i
end

local parseValue, parseTableLiteral

parseValue = function(s, pos)
    pos = skipSpace(s, pos)
    local c = s:sub(pos, pos)
    if c == "{" then
        return parseTableLiteral(s, pos)
    elseif c == '"' then
        return parseQuotedString(s, pos)
    elseif s:sub(pos, pos + 2) == "nil" then
        return nil, pos + 3
    elseif s:sub(pos, pos + 3) == "true" then
        return true, pos + 4
    elseif s:sub(pos, pos + 4) == "false" then
        return false, pos + 5
    else
        local numStr, e = s:match("^(%-?%d+%.?%d*[eE]?[%+%-]?%d*)()", pos)
        if not numStr then error("expected value at position " .. pos .. ": " .. s:sub(pos, pos + 20)) end
        return tonumber(numStr), e
    end
end

parseTableLiteral = function(s, pos)
    local result = {}
    pos = skipSpace(s, pos + 1)
    while s:sub(pos, pos) ~= "}" do
        if s:sub(pos, pos) ~= "[" then error("expected '[' at position " .. pos) end
        pos = skipSpace(s, pos + 1)
        local key, afterKey = parseValue(s, pos)
        pos = skipSpace(s, afterKey)
        if s:sub(pos, pos) ~= "]" then error("expected ']' at position " .. pos) end
        pos = skipSpace(s, pos + 1)
        if s:sub(pos, pos) ~= "=" then error("expected '=' at position " .. pos) end
        pos = skipSpace(s, pos + 1)
        local value, afterValue = parseValue(s, pos)
        result[key] = value
        pos = skipSpace(s, afterValue)
        if s:sub(pos, pos) == "," then pos = skipSpace(s, pos + 1) end
    end
    return result, pos + 1
end

local function parseSerializedContent(content)
    local pos = 1
    if content:sub(1, 2) == "--" then
        local nl = content:find("\n", 1, true)
        pos = nl and (nl + 1) or (#content + 1)
    end
    pos = skipSpace(content, pos)
    if content:sub(pos, pos + 5) ~= "return" then error("expected 'return' at position " .. pos) end
    return (parseValue(content, pos + 6))
end

local function readAll(reader)
    local lines = {}
    local line = reader:readLine()
    while line do
        lines[#lines + 1] = line
        line = reader:readLine()
    end
    return table.concat(lines, "\n")
end

local function readFileTable(path)
    local okReader, reader = pcall(getFileReader, path, false)
    if not okReader or not reader then
        return nil, okReader and "file_not_found" or ("reader_error: " .. tostring(reader))
    end
    local okRead, content = pcall(readAll, reader)
    pcall(function() reader:close() end)
    if not okRead then return nil, "read_error: " .. tostring(content) end
    if content:match("^%s*$") then return nil, "file_empty" end
    local ok, result = pcall(parseSerializedContent, content)
    if not ok then return nil, "parse_failed: " .. tostring(result) end
    if type(result) ~= "table" then return nil, "expected_table" end
    return result, nil
end

local function loadFileTable(path)
    local result, err = readFileTable(path)
    if result ~= nil then return result end
    if err ~= "file_not_found" then logWarn("Falha ao carregar " .. tostring(path) .. ": " .. tostring(err)) end
    return nil
end

local function saveFileTable(path, header, data)
    local okWriter, writer = pcall(getFileWriter, path, true, false)
    if not okWriter or not writer then
        logWarn("Falha ao salvar " .. tostring(path) .. (okWriter and "" or (": " .. tostring(writer))))
        return false
    end
    local okWrite, writeErr = pcall(function()
        writer:write("-- " .. header .. "\n")
        writer:write("return " .. serialize(data) .. "\n")
        writer:close()
    end)
    if not okWrite then
        logWarn("Falha ao escrever " .. tostring(path) .. ": " .. tostring(writeErr))
        return false
    end
    return true
end

local function persistBucket(kind)
    return saveFileTable(FILE_BY_KIND[kind], "TsT admin overlay: " .. kind, TsT.AdminOverrides.getBucket(kind))
end

local function loadCatalogOverridesFromDisk()
    for kind, path in pairs(FILE_BY_KIND) do
        local loaded = loadFileTable(path)
        if loaded then TsT.AdminOverrides.setBucket(kind, loaded) end
    end
    TsT.AdminOverrides.rebuildAll()
end

-- Protected: this must never abort the rest of the file's execution (in
-- particular Events.OnClientCommand.Add(onClientCommand) at the bottom) -
-- an I/O hiccup here should degrade to an empty overlay, not silently take
-- the whole admin command router down with it.
local okBoot, bootErr = pcall(loadCatalogOverridesFromDisk)
if not okBoot then
    print("[TsT] ERRO ao carregar overlays do disco (AdminManager): " .. tostring(bootErr))
end

-- ------------------------------------------------------------
-- Faction event overlay (server-only: TsT.EventDefinitions never exists
-- on the client, so there is nothing to replicate here - the client only
-- ever sees whichever event the server currently reports via EventSync).
-- ------------------------------------------------------------

-- Which event is running lives in the event state (TsT_EventManager), not
-- here: this overlay only tracks admin-authored additions/removals/reward
-- edits to the pool itself.
local eventOverrides = { added = {}, removedIds = {}, rewardOverrides = {} }
local eventOverridesLoaded = false

local function persistEvents()
    saveFileTable(FILE_EVENTS, "TsT admin overlay: events", eventOverrides)
end

local function isEventIdRemoved(id)
    for _, removedId in ipairs(eventOverrides.removedIds) do
        if removedId == id then return true end
    end
    return false
end

-- Deferred: TsT.EventDefinitions is built by TsT_EventManager.lua, which may load
-- before or after this file (both are server files). Every public event function
-- below calls this first, so the overlay is applied exactly once, whenever the
-- catalog first becomes available - regardless of file load order.
local function ensureEventOverridesLoaded()
    if eventOverridesLoaded then return end
    if type(TsT.EventDefinitions) ~= "table" then return end
    eventOverridesLoaded = true

    local loaded = loadFileTable(FILE_EVENTS)
    if type(loaded) == "table" then
        eventOverrides.added = type(loaded.added) == "table" and loaded.added or {}
        eventOverrides.removedIds = type(loaded.removedIds) == "table" and loaded.removedIds or {}
        eventOverrides.rewardOverrides = type(loaded.rewardOverrides) == "table" and loaded.rewardOverrides or {}
        -- loaded.activeIdByPath (the retired per-path pin) is deliberately
        -- dropped: which event runs now lives in the event state instead.
    end

    for i = #TsT.EventDefinitions, 1, -1 do
        if isEventIdRemoved(TsT.EventDefinitions[i].id) then table.remove(TsT.EventDefinitions, i) end
    end
    for _, def in ipairs(eventOverrides.added) do
        if not isEventIdRemoved(def.id) then table.insert(TsT.EventDefinitions, def) end
    end
    for id, rewards in pairs(eventOverrides.rewardOverrides) do
        for _, def in ipairs(TsT.EventDefinitions) do
            if def.id == id then def.rewards = rewards end
        end
    end
end

-- Lists the whole pool: events are no longer split per specialization. The
-- running event comes straight from the event state, so there is no separate
-- "pin" that could disagree with what is actually running.
function TsT.AdminManager.listEvents()
    ensureEventOverridesLoaded()
    local running = TsT.EventManager and TsT.EventManager.getEventDef and TsT.EventManager.getEventDef() or nil
    local activeId = running and running.id or nil
    local list = {}
    for _, def in ipairs(TsT.EventDefinitions) do
        table.insert(list, {
            id = def.id, title = def.title, description = def.description, type = def.type,
            pathId = def.pathId, goal = def.goal, rewards = def.rewards,
            custom = def.custom == true, active = (def.id == activeId),
        })
    end
    return list
end

function TsT.AdminManager.addEvent(def)
    ensureEventOverridesLoaded()
    table.insert(eventOverrides.added, def)
    table.insert(TsT.EventDefinitions, def)
    persistEvents()
    TsT.EventManager.syncEventToOnlinePlayers()
end

function TsT.AdminManager.removeEvent(id)
    ensureEventOverridesLoaded()
    local def = nil
    for _, d in ipairs(TsT.EventDefinitions) do
        if d.id == id then def = d break end
    end
    if not def then return false end

    for i, d in ipairs(eventOverrides.added) do
        if d.id == id then table.remove(eventOverrides.added, i) break end
    end
    if not isEventIdRemoved(id) then table.insert(eventOverrides.removedIds, id) end
    eventOverrides.rewardOverrides[id] = nil

    for i, d in ipairs(TsT.EventDefinitions) do
        if d.id == id then table.remove(TsT.EventDefinitions, i) break end
    end

    -- Removing the event that is currently running would leave the state
    -- anchored to a def that no longer exists, so roll the rotation forward.
    TsT.EventManager.ensureRunningEventValid()

    persistEvents()
    TsT.EventManager.syncEventToOnlinePlayers()
    return true
end

-- Jumps the rotation straight to this event, starting a fresh cycle on it.
-- The rotation then carries on from there.
function TsT.AdminManager.setActiveEvent(id)
    ensureEventOverridesLoaded()
    local index = nil
    for i, d in ipairs(TsT.EventDefinitions) do
        if d.id == id then index = i break end
    end
    if not index then return false end
    TsT.EventManager.resetarEvento(index)
    TsT.EventManager.syncEventToOnlinePlayers()
    return true
end

function TsT.AdminManager.setEventReward(id, rewards)
    ensureEventOverridesLoaded()
    local def = nil
    for _, d in ipairs(TsT.EventDefinitions) do
        if d.id == id then def = d break end
    end
    if not def then return false end
    def.rewards = rewards
    eventOverrides.rewardOverrides[id] = rewards
    persistEvents()
    TsT.EventManager.syncEventToOnlinePlayers()
    return true
end

-- ------------------------------------------------------------
-- Payload validation / definition builders
-- ------------------------------------------------------------

local function sanitizeString(value, maxLen)
    value = tostring(value or ""):match("^%s*(.-)%s*$") or ""
    if maxLen and #value > maxLen then value = value:sub(1, maxLen) end
    return value
end

local function validatePathId(pathId)
    if pathId == "survivor" then return true end
    return TsT.isAdvancedPath(pathId)
end

local function generateId(prefix)
    return tostring(prefix) .. "_" .. tostring(TsT.getTimestamp()) .. "_" .. tostring(ZombRand(100000))
end

local function buildObjectives(payload)
    local objectives = {}
    local kills = tonumber(payload.kills)
    if kills and kills > 0 then objectives.kills = math.floor(kills) end
    local items = {}
    for _, it in ipairs(payload.items or {}) do
        local name = sanitizeString(it.name, 120)
        local count = math.floor(tonumber(it.count) or 0)
        if name ~= "" and count > 0 then table.insert(items, { name = name, count = count }) end
    end
    if #items > 0 then objectives.items = items end

    -- What the kills count (see TsT.getMissionKillTarget): zombies unless the
    -- form asked for NPCs. Only "npc" is stored; anything else is the default.
    if objectives.kills and payload.killTarget == "npc" then
        objectives.killTarget = "npc"
    end

    -- Optional kill zone (see TsT.getMissionZone): only kept alongside a kill
    -- objective, since it is a condition on those kills. Rebuilt from the
    -- payload every time, so saving an edit with the fields empty removes it.
    local zone = payload.zone
    if objectives.kills and type(zone) == "table" then
        local zx, zy, zr = tonumber(zone.x), tonumber(zone.y), tonumber(zone.radius)
        if zx and zy and zr and zr > 0 then
            objectives.zone = {
                x = math.floor(zx),
                y = math.floor(zy),
                radius = math.max(5, math.min(500, math.floor(zr))),
                name = sanitizeString(zone.name, 60),
            }
        end
    end

    -- Optional site (see TsT.getMissionSite): what the server prepares in the
    -- zone. Only kept alongside a zone, and only when something is switched
    -- on - so saving an edit with it all off removes the site.
    local site = payload.site
    if objectives.zone and type(site) == "table" then
        local spawn = site.spawn == true
        local lootBag = math.max(0, math.min(TsT.SITE_MAX_LOOT_BAG or 3, math.floor(tonumber(site.lootBag) or 0)))
        local npcTier = math.max(0, math.min(TsT.SITE_MAX_NPC_TIER or 4, math.floor(tonumber(site.npcTier) or 0)))
        if spawn or lootBag > 0 then
            objectives.site = { spawn = spawn, lootBag = lootBag }
            if spawn and objectives.killTarget == "npc" and npcTier > 0 then objectives.site.npcTier = npcTier end
        end
    end
    return objectives
end

local function validateObjectivesForType(missionType, objectives)
    if missionType == "KILL" and not objectives.kills then return "Precisa de uma quantidade de mortes." end
    if missionType == "LOOT" and not (objectives.items and #objectives.items > 0) then return "Precisa de ao menos um item de entrega." end
    if missionType == "MIXED" and not objectives.kills and not (objectives.items and #objectives.items > 0) then return "Precisa de mortes ou itens de entrega." end
    return nil
end

local function buildRewardItems(payload)
    local rewardItems = {}
    for _, ri in ipairs(payload.rewardItems or {}) do
        local rtype = sanitizeString(ri.type, 120)
        local rcount = math.floor(tonumber(ri.count) or 0)
        if rtype ~= "" and rcount > 0 then table.insert(rewardItems, { type = rtype, count = rcount }) end
    end
    return rewardItems
end

local function buildAdvancedRewardsTable(payload)
    return {
        money = math.max(0, math.floor(tonumber(payload.money) or 0)),
        fame = math.max(0, math.floor(tonumber(payload.fame) or 0)),
        items = buildRewardItems(payload),
    }
end

function TsT.AdminManager.buildRewardPayload(payload)
    return buildAdvancedRewardsTable(payload or {})
end

function TsT.AdminManager.buildMissionDef(payload, forcedId)
    payload = payload or {}
    local pathId = TsT.normalizePathId(payload.pathId)
    if not validatePathId(pathId) then return nil, "Caminho invalido." end
    local title = sanitizeString(payload.title, 80)
    if title == "" then return nil, "Titulo obrigatorio." end
    local missionType = payload.type
    if missionType ~= "KILL" and missionType ~= "LOOT" and missionType ~= "MIXED" then return nil, "Tipo de missao invalido." end

    local objectives = buildObjectives(payload)
    local objErr = validateObjectivesForType(missionType, objectives)
    if objErr then return nil, objErr end

    local def = {
        id = forcedId or generateId(pathId == "survivor" and "surv_adm" or (pathId .. "_adm")),
        pathId = pathId,
        title = title,
        description = sanitizeString(payload.description, 400),
        type = missionType,
        objectives = objectives,
        custom = true,
    }

    if pathId == "survivor" then
        local order = tonumber(payload.order)
        if not order then
            local maxOrder = 0
            for _, mission in ipairs(TsT.Missions) do
                if mission.pathId == "survivor" then maxOrder = math.max(maxOrder, tonumber(mission.order) or 0) end
            end
            order = maxOrder + 1
        end
        def.order = math.floor(order)
        def.rewards = { items = buildRewardItems(payload) }
    else
        def.tier = math.max(1, math.floor(tonumber(payload.tier) or 1))
        def.rewards = buildAdvancedRewardsTable(payload)
    end

    return def, nil
end

function TsT.AdminManager.buildDailyMissionDef(payload, forcedId)
    payload = payload or {}
    local pathId = TsT.normalizePathId(payload.pathId)
    if not TsT.isAdvancedPath(pathId) then return nil, "Caminho invalido." end
    local title = sanitizeString(payload.title, 80)
    if title == "" then return nil, "Titulo obrigatorio." end
    local missionType = payload.type
    if missionType ~= "KILL" and missionType ~= "LOOT" and missionType ~= "MIXED" then return nil, "Tipo de missao invalido." end

    local objectives = buildObjectives(payload)
    local objErr = validateObjectivesForType(missionType, objectives)
    if objErr then return nil, objErr end

    return {
        id = forcedId or generateId(pathId .. "_daily_adm"),
        pathId = pathId,
        tier = math.max(1, math.floor(tonumber(payload.tier) or 1)),
        title = title,
        description = sanitizeString(payload.description, 400),
        type = missionType,
        objectives = objectives,
        rewards = buildAdvancedRewardsTable(payload),
        custom = true,
    }, nil
end

function TsT.AdminManager.buildShopItemDef(payload)
    payload = payload or {}
    local itemType = sanitizeString(payload.itemType, 120)
    if itemType == "" then return nil, "Tipo de item (itemType) obrigatorio." end
    local nome = sanitizeString(payload.nome, 80)
    if nome == "" then nome = itemType end

    return {
        id = generateId("shop_adm"),
        tierMin = math.max(1, math.floor(tonumber(payload.tierMin) or 1)),
        itemType = itemType,
        nome = nome,
        preco = math.max(0, math.floor(tonumber(payload.preco) or 0)),
        count = math.max(1, math.floor(tonumber(payload.count) or 1)),
        custom = true,
    }, nil
end

function TsT.AdminManager.buildEventDef(payload)
    payload = payload or {}
    local pathId = TsT.normalizePathId(payload.pathId)
    if not TsT.isAdvancedPath(pathId) then return nil, "Caminho invalido." end
    local title = sanitizeString(payload.title, 80)
    if title == "" then return nil, "Titulo obrigatorio." end
    local eventType = payload.type
    if eventType ~= "KILL" and eventType ~= "LOOT" and eventType ~= "MIXED" then return nil, "Tipo de evento invalido." end

    local goal = buildObjectives(payload)
    local objErr = validateObjectivesForType(eventType, goal)
    if objErr then return nil, objErr end

    return {
        id = generateId(pathId .. "_evt_adm"),
        pathId = pathId,
        type = eventType,
        title = title,
        description = sanitizeString(payload.description, 400),
        goal = goal,
        rewards = {
            money = math.max(0, math.floor(tonumber(payload.money) or 0)),
            fame = math.max(0, math.floor(tonumber(payload.fame) or 0)),
        },
        custom = true,
    }, nil
end

-- ------------------------------------------------------------
-- Player currency (tampinhas) admin operations - online and offline
-- ------------------------------------------------------------

local function findOnlinePlayerByUsername(username)
    local lower = string.lower(tostring(username or ""))
    if lower == "" then return nil end
    local players = getOnlinePlayers()
    if not players then return nil end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p and string.lower(tostring(p:getUsername() or "")) == lower then return p end
    end
    return nil
end

local function buildPlayerSummary(username, data, online)
    -- Fame stays per specialization; tampinhas are one global wallet.
    local paths = {}
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        local pathData = data.advancedProgress and data.advancedProgress[pathId]
        if pathData then
            table.insert(paths, { pathId = pathId, fame = tonumber(pathData.fame) or 0 })
        end
    end
    return {
        username = username,
        online = online == true,
        stage = data.stage,
        currentPath = data.currentPath,
        money = tonumber(data.money) or 0,
        paths = paths,
    }
end

function TsT.AdminManager.listOnlinePlayers()
    local list = {}
    local players = getOnlinePlayers()
    if players then
        for i = 0, players:size() - 1 do
            local p = players:get(i)
            if p then
                local data = TsT.ProgressionManager.ensurePlayerData(p)
                table.insert(list, buildPlayerSummary(tostring(p:getUsername() or "?"), data, true))
            end
        end
    end
    return list
end

function TsT.AdminManager.searchPlayers(query)
    query = string.lower(sanitizeString(query, 60))
    local results = {}
    local seen = {}

    local players = getOnlinePlayers()
    if players then
        for i = 0, players:size() - 1 do
            local p = players:get(i)
            if p then
                local uname = tostring(p:getUsername() or "")
                if uname ~= "" and string.find(string.lower(uname), query, 1, true) then
                    local data = TsT.ProgressionManager.ensurePlayerData(p)
                    table.insert(results, buildPlayerSummary(uname, data, true))
                    seen[string.lower(uname)] = true
                end
            end
        end
    end

    local store = TsT.ProgressionManager.getPlayerStore()
    for _, snapshot in pairs(store) do
        if type(snapshot) == "table" and snapshot.schema == TsT.SCHEMA_ID then
            local uname = tostring(snapshot.username or snapshot.usernameLower or "")
            if uname ~= "" and not seen[string.lower(uname)] and string.find(string.lower(uname), query, 1, true) then
                table.insert(results, buildPlayerSummary(uname, snapshot, false))
                seen[string.lower(uname)] = true
            end
        end
    end

    table.sort(results, function(a, b) return string.lower(a.username) < string.lower(b.username) end)
    return results
end

local function applyMoneyMode(current, amount, mode)
    local delta = tonumber(amount) or 0
    if mode == "add" then return math.max(0, math.floor(current + delta)) end
    if mode == "remove" then return math.max(0, math.floor(current - delta)) end
    return math.max(0, math.floor(delta))
end

-- Online players go through ProgressionManager (keeps the in-memory session cache,
-- rankings and mod data all consistent). Offline players are edited directly on
-- their stored snapshot, the same store TsT.ProgressionManager itself reads/writes.
-- Tampinhas are a single global wallet now, so there is no path to target.
function TsT.AdminManager.setPlayerMoney(username, amount, mode)
    local onlinePlayer = findOnlinePlayerByUsername(username)
    if onlinePlayer then
        local newValue = TsT.ProgressionManager.adminSetMoney(onlinePlayer, amount, mode)
        TsT.ProgressionManager.sendSync(onlinePlayer, false)
        return newValue, nil
    end

    local lower = string.lower(sanitizeString(username, 60))
    if lower == "" then return nil, "Nome de jogador invalido." end
    local store = TsT.ProgressionManager.getPlayerStore()
    local found = nil
    for _, snapshot in pairs(store) do
        if type(snapshot) == "table" and snapshot.schema == TsT.SCHEMA_ID then
            local uname = string.lower(tostring(snapshot.username or snapshot.usernameLower or ""))
            if uname == lower then found = snapshot break end
        end
    end
    if not found then return nil, "Jogador nao encontrado (online ou offline)." end

    found.money = applyMoneyMode(tonumber(found.money) or 0, amount, mode)
    TsT.ProgressionManager.saveSnapshotForStoreEntry(found)
    return found.money, nil
end

-- Sets a player's FOCUS specialization, online or offline. Since the reform
-- that unlocked every specialization at once, this is non-destructive: fame,
-- tampinhas and completed missions of all five are preserved, and the active
-- mission keeps running even if it belongs to another specialization.
function TsT.AdminManager.setPlayerPath(username, pathId)
    pathId = TsT.normalizePathId(pathId)
    if not TsT.isAdvancedPath(pathId) then return false, "Caminho invalido." end

    local onlinePlayer = findOnlinePlayerByUsername(username)
    if onlinePlayer then
        return TsT.ProgressionManager.adminChangePlayerPath(onlinePlayer, pathId)
    end

    local lower = string.lower(sanitizeString(username, 60))
    if lower == "" then return false, "Nome de jogador invalido." end
    local store = TsT.ProgressionManager.getPlayerStore()
    local found = nil
    for _, snapshot in pairs(store) do
        if type(snapshot) == "table" and snapshot.schema == TsT.SCHEMA_ID then
            local uname = string.lower(tostring(snapshot.username or snapshot.usernameLower or ""))
            if uname == lower then found = snapshot break end
        end
    end
    if not found then return false, "Jogador nao encontrado (online ou offline)." end
    if found.stage ~= "advanced" then
        return false, "Jogador ainda nao concluiu o trajeto de Sobrevivente."
    end
    if found.currentPath == pathId then
        return false, "Jogador ja esta com esse foco."
    end

    found.advancedProgress = found.advancedProgress or {}
    found.advancedProgress[pathId] = found.advancedProgress[pathId] or TsT.newAdvancedPathState()
    found.currentPath = pathId

    TsT.ProgressionManager.saveSnapshotForStoreEntry(found)
    return true, nil
end

-- ------------------------------------------------------------
-- Command routing
-- ------------------------------------------------------------

local function isAdminPlayer(player)
    if not player then return false end
    local ok, access = pcall(function() return player:getAccessLevel() end)
    if not ok then return false end
    access = string.lower(tostring(access or ""))
    return access == "admin" or access == "moderator"
end

local function sendAdminError(player, msg)
    sendServerCommand(player, "TsT", "AdminActionError", { msg = msg or "Erro desconhecido." })
end

local function sendAdminOk(player, msg, extra)
    local payload = { msg = msg or "ok" }
    if type(extra) == "table" then
        for k, v in pairs(extra) do payload[k] = v end
    end
    sendServerCommand(player, "TsT", "AdminActionOk", payload)
end

local function broadcastCatalogToAll()
    local players = getOnlinePlayers()
    if not players then return end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then TsT.ProgressionManager.sendSync(p, false) end
    end
end

-- Removing a mission/daily mission that a player currently has active would
-- otherwise soft-lock them (server keeps a held mission set to an id that no
-- longer resolves, blocking a new accept) until their next relog. Run the
-- same validity check ensureReformData already does on load, right now, for
-- everyone online, so nobody has to relog just because an admin cleaned up
-- the catalog.
local function unstickOnlinePlayersFromRemovedMissions()
    local players = getOnlinePlayers()
    if not players then return end
    for i = 0, players:size() - 1 do
        local p = players:get(i)
        if p then
            local data = TsT.ProgressionManager.ensurePlayerData(p)
            TsT.clearInvalidActiveMission(data)
            TsT.clearInvalidActiveDailyMission(data)
        end
    end
end

local function onClientCommand(module, command, player, args)
    if module ~= "TsT" then return end
    if not player then return end
    if not command:find("^admin") then return end
    args = args or {}

    if not isAdminPlayer(player) then
        print("[TsT] Acao administrativa negada para " .. tostring(player:getUsername()) .. " (" .. tostring(command) .. ")")
        sendAdminError(player, "Permissao negada.")
        return
    end

    if command == "adminAddMission" then
        local def, err = TsT.AdminManager.buildMissionDef(args)
        if not def then sendAdminError(player, err) return end
        TsT.AdminOverrides.addEntry("missions", def)
        persistBucket("missions")
        TsT.AdminOverrides.rebuildMissions()
        broadcastCatalogToAll()
        sendAdminOk(player, "Missao criada: " .. def.title)
        return
    end

    if command == "adminRemoveMission" then
        if not args.id or not TsT.getMissionById(args.id) then sendAdminError(player, "Missao nao encontrada.") return end
        TsT.AdminOverrides.removeEntry("missions", args.id)
        persistBucket("missions")
        TsT.AdminOverrides.rebuildMissions()
        unstickOnlinePlayersFromRemovedMissions()
        broadcastCatalogToAll()
        sendAdminOk(player, "Missao removida.")
        return
    end

    if command == "adminSetMissionReward" then
        if not args.id or not TsT.getMissionById(args.id) then sendAdminError(player, "Missao nao encontrada.") return end
        local rewards = TsT.AdminManager.buildRewardPayload(args)
        TsT.AdminOverrides.setRewardOverride("missions", args.id, rewards)
        persistBucket("missions")
        TsT.AdminOverrides.rebuildMissions()
        broadcastCatalogToAll()
        sendAdminOk(player, "Recompensa atualizada.")
        return
    end

    if command == "adminEditMission" then
        if not args.id or not TsT.getMissionById(args.id) then sendAdminError(player, "Missao nao encontrada.") return end
        local def, err = TsT.AdminManager.buildMissionDef(args, args.id)
        if not def then sendAdminError(player, err) return end
        TsT.AdminOverrides.editEntry("missions", args.id, def)
        persistBucket("missions")
        TsT.AdminOverrides.rebuildMissions()
        broadcastCatalogToAll()
        sendAdminOk(player, "Missao atualizada: " .. def.title)
        return
    end

    if command == "adminAddDailyMission" then
        local def, err = TsT.AdminManager.buildDailyMissionDef(args)
        if not def then sendAdminError(player, err) return end
        TsT.AdminOverrides.addEntry("dailyMissions", def)
        persistBucket("dailyMissions")
        TsT.AdminOverrides.rebuildDailyMissions()
        broadcastCatalogToAll()
        sendAdminOk(player, "Missao diaria criada: " .. def.title)
        return
    end

    if command == "adminRemoveDailyMission" then
        if not args.id or not TsT.getDailyMissionById(args.id) then sendAdminError(player, "Missao diaria nao encontrada.") return end
        TsT.AdminOverrides.removeEntry("dailyMissions", args.id)
        persistBucket("dailyMissions")
        TsT.AdminOverrides.rebuildDailyMissions()
        unstickOnlinePlayersFromRemovedMissions()
        broadcastCatalogToAll()
        sendAdminOk(player, "Missao diaria removida.")
        return
    end

    if command == "adminSetDailyMissionReward" then
        if not args.id or not TsT.getDailyMissionById(args.id) then sendAdminError(player, "Missao diaria nao encontrada.") return end
        local rewards = TsT.AdminManager.buildRewardPayload(args)
        TsT.AdminOverrides.setRewardOverride("dailyMissions", args.id, rewards)
        persistBucket("dailyMissions")
        TsT.AdminOverrides.rebuildDailyMissions()
        broadcastCatalogToAll()
        sendAdminOk(player, "Recompensa atualizada.")
        return
    end

    if command == "adminEditDailyMission" then
        if not args.id or not TsT.getDailyMissionById(args.id) then sendAdminError(player, "Missao diaria nao encontrada.") return end
        local def, err = TsT.AdminManager.buildDailyMissionDef(args, args.id)
        if not def then sendAdminError(player, err) return end
        TsT.AdminOverrides.editEntry("dailyMissions", args.id, def)
        persistBucket("dailyMissions")
        TsT.AdminOverrides.rebuildDailyMissions()
        broadcastCatalogToAll()
        sendAdminOk(player, "Missao diaria atualizada: " .. def.title)
        return
    end

    if command == "adminAddShopItem" then
        local def, err = TsT.AdminManager.buildShopItemDef(args)
        if not def then sendAdminError(player, err) return end
        TsT.AdminOverrides.addEntry("shopItems", def)
        persistBucket("shopItems")
        TsT.AdminOverrides.rebuildShopItems()
        broadcastCatalogToAll()
        sendAdminOk(player, "Item de loja criado: " .. def.nome)
        return
    end

    if command == "adminRemoveShopItem" then
        if not args.id or not TsT.getShopItemById(args.id) then sendAdminError(player, "Item de loja nao encontrado.") return end
        TsT.AdminOverrides.removeEntry("shopItems", args.id)
        persistBucket("shopItems")
        TsT.AdminOverrides.rebuildShopItems()
        broadcastCatalogToAll()
        sendAdminOk(player, "Item de loja removido.")
        return
    end

    if command == "adminRequestEvents" then
        sendServerCommand(player, "TsT", "AdminEventsList", { events = TsT.AdminManager.listEvents() })
        return
    end

    if command == "adminAddEvent" then
        local def, err = TsT.AdminManager.buildEventDef(args)
        if not def then sendAdminError(player, err) return end
        TsT.AdminManager.addEvent(def)
        sendAdminOk(player, "Evento global criado: " .. def.title)
        return
    end

    if command == "adminRemoveEvent" then
        if not args.id then sendAdminError(player, "Id do evento ausente.") return end
        local ok = TsT.AdminManager.removeEvent(args.id)
        if not ok then sendAdminError(player, "Evento nao encontrado.") return end
        sendAdminOk(player, "Evento global removido.")
        return
    end

    if command == "adminSetActiveEvent" then
        if not args.id then sendAdminError(player, "Id do evento ausente.") return end
        local ok = TsT.AdminManager.setActiveEvent(args.id)
        if not ok then sendAdminError(player, "Evento nao encontrado.") return end
        sendAdminOk(player, "Evento ativo definido.")
        return
    end

    if command == "adminSetEventReward" then
        if not args.id then sendAdminError(player, "Id do evento ausente.") return end
        local rewards = { money = math.max(0, math.floor(tonumber(args.money) or 0)), fame = math.max(0, math.floor(tonumber(args.fame) or 0)) }
        local ok = TsT.AdminManager.setEventReward(args.id, rewards)
        if not ok then sendAdminError(player, "Evento nao encontrado.") return end
        sendAdminOk(player, "Recompensa do evento atualizada.")
        return
    end

    if command == "adminListOnlinePlayers" then
        sendServerCommand(player, "TsT", "AdminPlayersResult", { players = TsT.AdminManager.listOnlinePlayers() })
        return
    end

    if command == "adminSearchPlayers" then
        local query = sanitizeString(args.query, 60)
        if #query < 2 then sendAdminError(player, "Digite ao menos 2 caracteres.") return end
        sendServerCommand(player, "TsT", "AdminPlayersResult", { players = TsT.AdminManager.searchPlayers(query) })
        return
    end

    if command == "adminSetPlayerMoney" then
        local newValue, err = TsT.AdminManager.setPlayerMoney(args.username, args.amount, args.mode)
        if not newValue then sendAdminError(player, err or "Falha ao ajustar tampinhas.") return end
        sendAdminOk(player, "Tampinhas atualizadas: " .. tostring(newValue), { username = args.username, money = newValue })
        return
    end

    if command == "adminSetPlayerPath" then
        local ok, err = TsT.AdminManager.setPlayerPath(args.username, args.pathId)
        if not ok then sendAdminError(player, err or "Falha ao definir foco.") return end
        sendAdminOk(player, "Foco definido para: " .. tostring(args.pathId), { username = args.username })
        return
    end

    print("[TsT] Comando administrativo desconhecido de " .. player:getUsername() .. ": " .. tostring(command))
end

Events.OnClientCommand.Add(onClientCommand)

print("[TsT] TsT_AdminManager.lua carregado.")
