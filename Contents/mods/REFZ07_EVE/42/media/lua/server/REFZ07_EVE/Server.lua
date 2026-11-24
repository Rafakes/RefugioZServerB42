require "REFZ07_EVE/Shared"

local M = REFZ07_EVE
local CONFIG_FILE = "REFZ07_EVE.ini"

local function readAll(reader)
    local lines, line = {}, reader:readLine()
    while line do lines[#lines + 1] = line; line = reader:readLine() end
    reader:close()
    return table.concat(lines, "\n")
end

-- loadstring/load were removed from the game's Lua sandbox in a recent
-- update, so the .ini can no longer be executed as code. This is a small
-- hand-rolled tokenizer/parser for the subset of Lua table-literal syntax
-- the config actually uses (nested tables, strings, numbers, booleans, "--"
-- line/block comments) - it only ever builds a plain table, never runs code.
local function tokenizeLuaTable(raw)
    local tokens = {}
    local pos, len = 1, #raw
    local function fail(msg) error(msg .. " (posicao " .. pos .. ")") end

    local function skipTrivia()
        while pos <= len do
            local c = raw:sub(pos, pos)
            if c == " " or c == "\t" or c == "\r" or c == "\n" then
                pos = pos + 1
            elseif raw:sub(pos, pos + 1) == "--" then
                if raw:sub(pos, pos + 3) == "--[[" then
                    local closeAt = raw:find("]]", pos + 4, true)
                    pos = closeAt and (closeAt + 2) or (len + 1)
                else
                    local nl = raw:find("\n", pos, true)
                    pos = nl and (nl + 1) or (len + 1)
                end
            else
                break
            end
        end
    end

    local function readString(quote)
        pos = pos + 1
        local parts = {}
        while true do
            if pos > len then fail("string nao terminada") end
            local c = raw:sub(pos, pos)
            if c == quote then
                pos = pos + 1
                break
            elseif c == "\\" then
                local n = raw:sub(pos + 1, pos + 1)
                local map = { n = "\n", t = "\t", r = "\r", ["\\"] = "\\", ["\""] = "\"", ["'"] = "'" }
                parts[#parts + 1] = map[n] or n
                pos = pos + 2
            else
                parts[#parts + 1] = c
                pos = pos + 1
            end
        end
        return table.concat(parts)
    end

    while true do
        skipTrivia()
        if pos > len then break end
        local c = raw:sub(pos, pos)
        if c == "\"" or c == "'" then
            tokens[#tokens + 1] = { type = "string", value = readString(c) }
        elseif c:match("[%a_]") then
            local s = pos
            while pos <= len and raw:sub(pos, pos):match("[%w_]") do pos = pos + 1 end
            tokens[#tokens + 1] = { type = "ident", value = raw:sub(s, pos - 1) }
        elseif c:match("%d") or (c == "-" and raw:sub(pos + 1, pos + 1):match("%d")) then
            local s = pos
            if c == "-" then pos = pos + 1 end
            while pos <= len do
                local nc = raw:sub(pos, pos)
                if nc:match("[%d%.]") then
                    pos = pos + 1
                elseif (nc == "e" or nc == "E") and raw:sub(pos + 1, pos + 1):match("[%d+-]") then
                    pos = pos + 2
                else
                    break
                end
            end
            tokens[#tokens + 1] = { type = "number", value = tonumber(raw:sub(s, pos - 1)) }
        elseif c == "{" or c == "}" or c == "[" or c == "]" or c == "=" or c == "," or c == ";" then
            tokens[#tokens + 1] = { type = c }
            pos = pos + 1
        else
            fail("caractere inesperado '" .. c .. "'")
        end
    end
    return tokens
end

local function parseLuaTableTokens(tokens)
    local i = 1
    local function cur() return tokens[i] end
    local function advance() i = i + 1 end
    local function expect(ttype)
        local t = cur()
        if not t or t.type ~= ttype then
            error("esperado '" .. ttype .. "' mas encontrou " .. tostring(t and t.type or "fim do arquivo"))
        end
        advance()
        return t
    end

    local parseValue

    local function parseTableValue()
        expect("{")
        local result, arrayIndex = {}, 1
        while cur() and cur().type ~= "}" do
            local t = cur()
            if t.type == "[" then
                advance()
                local key = parseValue()
                expect("]")
                expect("=")
                result[key] = parseValue()
            elseif t.type == "ident" and tokens[i + 1] and tokens[i + 1].type == "=" then
                local key = t.value
                advance(); advance()
                result[key] = parseValue()
            else
                result[arrayIndex] = parseValue()
                arrayIndex = arrayIndex + 1
            end
            if cur() and (cur().type == "," or cur().type == ";") then advance() end
        end
        expect("}")
        return result
    end

    parseValue = function()
        local t = cur()
        if not t then error("valor esperado, fim do arquivo") end
        if t.type == "string" or t.type == "number" then
            advance(); return t.value
        elseif t.type == "ident" and t.value == "true" then
            advance(); return true
        elseif t.type == "ident" and t.value == "false" then
            advance(); return false
        elseif t.type == "ident" and t.value == "nil" then
            advance(); return nil
        elseif t.type == "{" then
            return parseTableValue()
        else
            error("valor inesperado: " .. tostring(t.type))
        end
    end

    if cur() and cur().type == "ident" and cur().value == "return" then advance() end
    return parseValue()
end

local function parseConfigLua(raw)
    local ok, result = pcall(function() return parseLuaTableTokens(tokenizeLuaTable(raw)) end)
    if not ok then return nil, tostring(result) end
    return result
end

local function readConfigFile()
    local attempts = {
        function() return getFileReader(CONFIG_FILE, false) end,
        function() return getFileReader("Lua/" .. CONFIG_FILE, false) end,
        function() return getModFileReader and getModFileReader(M.MOD_ID, CONFIG_FILE, false) end,
        function() return getModFileReader and getModFileReader(M.MOD_ID, "42/" .. CONFIG_FILE, false) end,
        function() return getModFileReader and getModFileReader(M.MOD_ID, "42.19/" .. CONFIG_FILE, false) end,
    }
    for _, open in ipairs(attempts) do
        local ok, reader = pcall(open)
        if ok and reader then
            local config, err = parseConfigLua(readAll(reader))
            if not config then return nil, "erro de sintaxe: " .. tostring(err) end
            if type(config) ~= "table" then return nil, "o arquivo deve retornar uma tabela" end
            return config
        end
    end
    return nil, "arquivo nao encontrado"
end

-- Which lifecycle hook actually fires depends on how the server was started
-- (dedicated, hosted co-op, singleplayer), so loadConfig is wired to several
-- and this flag keeps the extra calls from re-reading the file needlessly.
local configLoaded = false

local function loadConfig()
    configLoaded = true
    local config, err = readConfigFile()
    if not config then print("[REFZ07_EVE] Usando configuracao interna: " .. tostring(err)); return end
    if type(config.DailyRewards) == "table" and #config.DailyRewards > 0 then M.DailyRewards = config.DailyRewards end
    -- An empty MonthlyRewards = {} is honoured: it is how a server turns the 30-day track off.
    if type(config.MonthlyRewards) == "table" then M.MonthlyRewards = config.MonthlyRewards end
    if type(config.Events) == "table" then M.Events = config.Events end
    if type(config.Updates) == "table" then M.Updates = config.Updates end
    if tonumber(config.cooldownSeconds) and tonumber(config.cooldownSeconds) >= 60 then M.COOLDOWN_SECONDS = tonumber(config.cooldownSeconds) end
    if tonumber(config.loginNoticeDelaySeconds) and tonumber(config.loginNoticeDelaySeconds) >= 0 then
        M.LOGIN_NOTICE_DELAY_SECONDS = tonumber(config.loginNoticeDelaySeconds)
    end
    if type(config.loginNoticeMessage) == "string" and config.loginNoticeMessage ~= "" then
        M.LOGIN_NOTICE_MESSAGE = config.loginNoticeMessage
    end
    if tonumber(config.eventNoticeSeconds) and tonumber(config.eventNoticeSeconds) >= 0 then
        M.EVENT_NOTICE_SECONDS = tonumber(config.eventNoticeSeconds)
    end
    print(string.format("[REFZ07_EVE] Configuracao carregada: %d recompensas, %d de 30 dias, %d eventos, %d atualizacoes", #M.DailyRewards, M.getMonthlyLength(), #M.Events, #M.Updates))
end

local function nowSeconds()
    return os.time()
end

-- Events other mods publish at runtime (e.g. TheSurvivalTriade's global
-- challenges, see M.setExternalEvent below). Kept apart from M.Events so a
-- config reload (which replaces M.Events from the .ini) never drops them.
M.ExternalEvents = M.ExternalEvents or {}

-- The calendar's full list: .ini events plus the externally published ones.
local function allEvents()
    local list = {}
    for _, event in ipairs(M.Events or {}) do list[#list + 1] = event end
    for _, event in pairs(M.ExternalEvents) do list[#list + 1] = event end
    return list
end

local function playerKey(player)
    -- Username is unique per account on the server and never gets recycled.
    -- getOnlineID() is a connection-slot index that the server reassigns to a
    -- different account once the previous holder disconnects, so keying
    -- progress on it let one player's claimed days silently show up as
    -- already-received for whoever later reused that slot. Only fall back to
    -- it when a username genuinely isn't available.
    local username = player and player.getUsername and player:getUsername()
    if username and username ~= "" then
        return "user:" .. tostring(username)
    end
    local onlineID = player and player.getOnlineID and player:getOnlineID() or nil
    if onlineID and tonumber(onlineID) and tonumber(onlineID) >= 0 then
        return "online:" .. tostring(onlineID)
    end
    return "user:unknown"
end

local function store()
    return ModData.getOrCreate(M.STATE_KEY)
end

local function stateFor(player)
    local all = store()
    all.players = all.players or {}
    local key = playerKey(player)
    local state = all.players[key]
    if not state then
        state = { nextDay = 1, lastClaimAt = 0, campaign = 1 }
        all.players[key] = state
    end
    -- Backfills fields added after a player's save was first created, so
    -- existing progress (nextDay/lastClaimAt/campaign) is never touched.
    state.preferences = state.preferences or {}
    for prefKey, defaultValue in pairs(M.PreferenceDefaults) do
        if state.preferences[prefKey] == nil then state.preferences[prefKey] = defaultValue end
    end
    state.mutedEvents = state.mutedEvents or {}
    state.notifiedEvents = state.notifiedEvents or {}
    if state.completed == nil then state.completed = false end
    -- 30-day track. Unlocks once the 7-day track above is completed; existing
    -- players who already finished it can start this one straight away.
    state.monthly = state.monthly or {}
    state.monthly.nextDay = tonumber(state.monthly.nextDay) or 1
    if state.monthly.completed == nil then state.monthly.completed = false end
    return state
end

local function send(player, command, args)
    args = args or {}
    sendServerCommand(player, M.MOD_ID, command, args)
end

local function isAdmin(player)
    return player and player.isAccessLevel and player:isAccessLevel("Admin")
end

-- Works for both dedicated MP (every connected player) and singleplayer
-- (falls back to the local player) so the same code path can broadcast.
local function eachOnlinePlayer()
    local list = {}
    local ok, players = pcall(getOnlinePlayers)
    if ok and players and players.size then
        for i = 0, players:size() - 1 do
            local p = players:get(i)
            if p then list[#list + 1] = p end
        end
    end
    if #list == 0 then
        local p = getPlayer()
        if p then list[#list + 1] = p end
    end
    return list
end

-- Which track the next claim comes from: "daily" until the 7 days are done,
-- then "monthly" until its 30 days are done, then nil (nothing left).
local function currentTrack(state)
    if not state.completed then return "daily" end
    if M.getMonthlyLength() > 0 and not state.monthly.completed then return "monthly" end
    return nil
end

local function snapshot(player)
    local state = stateFor(player)
    local now = nowSeconds()
    local remaining = math.max(0, M.COOLDOWN_SECONDS - (now - (tonumber(state.lastClaimAt) or 0)))
    if state.lastClaimAt == 0 then remaining = 0 end
    -- With nothing left to claim (both tracks done) there is no countdown at
    -- all, rather than a timer that would expire into nothing.
    local completed = state.completed == true
    local track = currentTrack(state)
    if not track then remaining = 0 end
    return {
        nextDay = state.nextDay,
        campaign = state.campaign,
        completed = completed,
        track = track,
        allCompleted = track == nil,
        monthly = {
            nextDay = state.monthly.nextDay,
            completed = state.monthly.completed == true,
            length = M.getMonthlyLength(),
        },
        monthlyRewards = M.MonthlyRewards or {},
        remaining = remaining,
        campaignLength = M.getCampaignLength(),
        adminBypass = isAdmin(player),
        dailyRewards = M.DailyRewards,
        events = allEvents(),
        updates = M.Updates,
        preferences = state.preferences,
        mutedEvents = state.mutedEvents,
        serverTime = now,
        eventNoticeSeconds = M.EVENT_NOTICE_SECONDS,
    }
end

-- Public API for other mods: put an event on the calendar (and in the
-- pre-event chat notice) without touching REFZ07_EVE.ini. `event` has the same
-- fields as an ini entry (id, kind, title, description, startsAt, endsAt,
-- location); startsAt/endsAt are "YYYY-MM-DDTHH:MM:SS" in the server clock.
-- Publishing the same id again replaces it. Online players are refreshed.
local function pushStateToEveryone()
    for _, target in ipairs(eachOnlinePlayer()) do
        send(target, M.Commands.State, snapshot(target))
    end
end

function M.setExternalEvent(event)
    if type(event) ~= "table" or not event.id or not M.parseIso8601(event.startsAt) then return false end
    M.ExternalEvents[tostring(event.id)] = event
    pushStateToEveryone()
    return true
end

-- Replaces every event a mod published under `owner` with `events`, with a
-- single refresh to the players (a recurring event publishes several at once).
function M.replaceExternalEvents(owner, events)
    owner = tostring(owner or "")
    if owner == "" then return false end
    for id, event in pairs(M.ExternalEvents) do
        if event.owner == owner then M.ExternalEvents[id] = nil end
    end
    for _, event in ipairs(events or {}) do
        if type(event) == "table" and event.id and M.parseIso8601(event.startsAt) then
            event.owner = owner
            M.ExternalEvents[tostring(event.id)] = event
        end
    end
    pushStateToEveryone()
    return true
end

function M.clearExternalEvent(id)
    if id == nil or M.ExternalEvents[tostring(id)] == nil then return false end
    M.ExternalEvents[tostring(id)] = nil
    pushStateToEveryone()
    return true
end

-- On a dedicated server an item created here only exists in the server's copy
-- of the inventory: the client is never told about it, so the player sees
-- nothing. Every server-side grant has to be transmitted, the same way vanilla
-- does it in ClientCommands.lua (AddItem followed by sendAddItemToContainer).
local function transmitAdd(inventory, item)
    if sendAddItemToContainer then pcall(sendAddItemToContainer, inventory, item) end
end

local function transmitRemove(inventory, item)
    if sendRemoveItemFromContainer then pcall(sendRemoveItemFromContainer, inventory, item) end
end

local function grantItems(player, reward)
    local inventory = player and player:getInventory()
    if not inventory then return false, "Inventario indisponivel." end
    local items = reward.items or { { item = reward.item, amount = reward.amount, fluid = reward.fluid } }
    -- Track what we've already added so a failure partway through a
    -- multi-item bundle doesn't leave the player with a partial, silently
    -- duplicated grant on retry (e.g. bandages before a bad water bottle id).
    local granted = {}
    local function rollback()
        for _, item in ipairs(granted) do
            inventory:Remove(item)
            transmitRemove(inventory, item)
        end
    end
    for _, entry in ipairs(items) do
        if type(entry.item) ~= "string" or entry.item == "" then
            rollback()
            return false, "Configuracao de item invalida."
        end
        for _ = 1, math.max(1, tonumber(entry.amount) or 1) do
            local created = inventory:AddItem(entry.item)
            if not created then
                rollback()
                return false, "Nao foi possivel entregar o item no inventario."
            end
            granted[#granted + 1] = created
            -- Fill before transmitting, so the copy the client receives is
            -- already full instead of arriving empty and needing a second sync.
            if entry.fluid then
                local ok, container = pcall(function() return created:getFluidContainer() end)
                if ok and container then
                    local fluidType = FluidType[entry.fluid] or FluidType.Water
                    pcall(function() container:addFluid(fluidType, container:getCapacity()) end)
                end
            end
            transmitAdd(inventory, created)
        end
    end
    return true
end

local function safeSpawnSquare(player)
    local cell = getCell()
    if not cell or not player then return nil end
    local px, py, pz = math.floor(player:getX()), math.floor(player:getY()), math.floor(player:getZ())
    local candidates = { {4,0}, {-4,0}, {0,4}, {0,-4}, {6,3}, {-6,3}, {3,-6}, {-3,-6} }
    for _, offset in ipairs(candidates) do
        local square = cell:getGridSquare(px + offset[1], py + offset[2], pz)
        if square and not square:isSolid() and not square:isSolidTrans() and not square:isWater() then
            return square
        end
    end
    return nil
end

local function grantVehicle(player, reward)
    local square = safeSpawnSquare(player)
    if not square then return false, "Nenhum local seguro para gerar o veiculo." end
    local ok, vehicle = pcall(function()
        return addVehicleDebug(reward.script, 0, nil, square)
    end)
    if not ok or not vehicle then return false, "Falha ao gerar o veiculo." end
    if vehicle.createVehicleKey then
        local key = vehicle:createVehicleKey()
        if key then
            local inventory = player:getInventory()
            inventory:AddItem(key)
            transmitAdd(inventory, key)
        end
    end
    return true
end

-- Mints a custom-value "Base.zPointsVoucher" the same way the Server Shop mod
-- mints its own (see ServerShopServer.lua's createVoucherForPlayer): stamp
-- item:getModData().zPoints, which ServerShop's own redeem logic already
-- reads. Requires the Server Shop mod to be installed for the item to exist
-- and for the right-click "Redeem" option to do anything with it.
local function grantVoucher(player, reward)
    local inventory = player and player:getInventory()
    if not inventory then return false, "Inventario indisponivel." end
    local points = tonumber(reward.zPoints) or 0
    if points <= 0 then return false, "Valor do voucher invalido na configuracao." end

    local itemType = reward.item or "Base.zPointsVoucher"
    local item = inventory:AddItem(itemType)
    if not item then return false, "Nao foi possivel criar o voucher (o mod Server Shop esta instalado?)." end

    local md = item:getModData()
    md.zPoints = points

    local pointsName = (SandboxVars and SandboxVars.ServerShop and SandboxVars.ServerShop.zPointsName) or "zPoints"
    item:setName(tostring(points) .. " " .. tostring(pointsName))
    if item.setCustomName then pcall(item.setCustomName, item, true) end
    if item.transmitModData then pcall(item.transmitModData, item) end
    transmitAdd(inventory, item)
    return true
end

-- Public Steam64 ID (resolvable at steamcommunity.com/profiles/<id>) - not
-- getOnlineID(), which is just a recycled connection-slot index (see
-- playerKey above) and useless for identifying who actually claimed what.
local function publicSteamId(player)
    local ok, id = pcall(function() return player:getSteamID() end)
    if ok and id and tonumber(id) and tonumber(id) ~= 0 then
        return tostring(id)
    end
    return "N/A"
end

-- Appends one line per successful claim to Zomboid/Lua/Recompensas/resgates.log
-- (getFileWriter resolves relative to the server's own Lua/ folder, same
-- convention already used by RankingZ/RZ_ServerPulse on this server). Never
-- allowed to fail the claim itself - a logging problem shouldn't cost the
-- player their reward.
local function logClaim(player, reward)
    local line = string.format("%s | %s | %s | %s\n",
        os.date("%Y-%m-%d %H:%M:%S"),
        tostring(player:getUsername()),
        publicSteamId(player),
        tostring(reward.label or reward.id))
    local ok, writer = pcall(getFileWriter, "Recompensas/resgates.log", true, true)
    if not ok or not writer then
        print("[REFZ07_EVE] ERRO ao abrir log de resgates: " .. tostring(writer))
        return
    end
    writer:write(line)
    writer:close()
end

local function grantReward(player, reward)
    if reward.kind == "vehicle" then return grantVehicle(player, reward) end
    if reward.kind == "voucher" then return grantVoucher(player, reward) end
    return grantItems(player, reward)
end

-- The 30-day track: one claim per cooldown, shared with the 7-day track (a
-- player never gets two rewards in the same day by switching tracks).
local function claimMonthly(player, state, now)
    local monthly = state.monthly
    local reward = M.getMonthlyReward(monthly.nextDay)
    if not reward then
        monthly.completed = true
        send(player, M.Commands.Notice, { ok = false, message = "Voce ja resgatou todas as recompensas de 30 dias." })
        send(player, M.Commands.State, snapshot(player))
        return
    end
    local ok, reason = grantReward(player, reward)
    if not ok then
        print(string.format("[REFZ07_EVE] monthly claim failed player=%s reason=%s", tostring(player:getUsername()), tostring(reason)))
        send(player, M.Commands.Notice, { ok = false, message = reason or "Falha ao entregar recompensa." })
        send(player, M.Commands.State, snapshot(player))
        return
    end
    logClaim(player, reward)
    state.lastClaimAt = now
    monthly.nextDay = monthly.nextDay + 1
    if monthly.nextDay > M.getMonthlyLength() then monthly.completed = true end
    print(string.format("[REFZ07_EVE] monthly claim delivered player=%s reward=%s", tostring(player:getUsername()), tostring(reward.id)))
    send(player, M.Commands.Notice, { ok = true, message = "Recompensa recebida: " .. tostring(reward.label) })
    send(player, M.Commands.State, snapshot(player))
end

local function claim(player, args)
    local state = stateFor(player)
    local track = currentTrack(state)
    print(string.format("[REFZ07_EVE] claim request player=%s track=%s day=%s", tostring(player:getUsername()), tostring(track),
        tostring(track == "monthly" and state.monthly.nextDay or state.nextDay)))
    local now = nowSeconds()
    local adminBypass = isAdmin(player)
    if not track then
        send(player, M.Commands.Notice, { ok = false, message = "Voce ja resgatou todas as recompensas." })
        send(player, M.Commands.State, snapshot(player))
        return
    end
    -- The server decides the track. A client that asked for the other one has
    -- a stale panel: refuse and resync instead of delivering a surprise.
    local asked = type(args) == "table" and args.track or nil
    if asked ~= nil and asked ~= track then
        send(player, M.Commands.Notice, { ok = false, message = "O painel estava desatualizado. Tente de novo." })
        send(player, M.Commands.State, snapshot(player))
        return
    end
    if state.lastClaimAt and state.lastClaimAt > 0 and now - state.lastClaimAt < M.COOLDOWN_SECONDS and not adminBypass then
        send(player, M.Commands.Notice, { ok = false, message = "O proximo resgate ainda nao esta disponivel." })
        send(player, M.Commands.State, snapshot(player))
        return
    end
    if adminBypass then print(string.format("[REFZ07_EVE] admin cooldown bypass player=%s", tostring(player:getUsername()))) end
    if track == "monthly" then return claimMonthly(player, state, now) end

    local reward = M.getReward(state.nextDay)
    if not reward then
        -- Past the last day: the campaign is over and does not start again on
        -- its own. An admin reset is what puts a player back on day 1.
        state.completed = true
        send(player, M.Commands.Notice, { ok = false, message = "Voce ja resgatou todas as recompensas do ciclo." })
        send(player, M.Commands.State, snapshot(player))
        return
    end
    local ok, reason = grantReward(player, reward)
    if not ok then
        print(string.format("[REFZ07_EVE] claim failed player=%s reason=%s", tostring(player:getUsername()), tostring(reason)))
        send(player, M.Commands.Notice, { ok = false, message = reason or "Falha ao entregar recompensa." })
        send(player, M.Commands.State, snapshot(player))
        return
    end

    -- Persist only after a successful authoritative delivery.
    logClaim(player, reward)
    state.lastClaimAt = now
    state.nextDay = state.nextDay + 1
    if state.nextDay > M.getCampaignLength() then
        -- Stop here: nextDay stays one past the last reward, which is what
        -- makes the panel show every day as received and nothing claimable.
        state.completed = true
    end
    print(string.format("[REFZ07_EVE] claim delivered player=%s reward=%s", tostring(player:getUsername()), tostring(reward.id)))
    local message = "Recompensa recebida: " .. tostring(reward.label)
    if state.completed and M.getMonthlyLength() > 0 and not state.monthly.completed then
        message = message .. ". Resgate de 30 dias liberado: o dia 1 sai no proximo resgate."
    end
    send(player, M.Commands.Notice, { ok = true, message = message })
    send(player, M.Commands.State, snapshot(player))
end

local function setPreference(player, args)
    local key = tostring(args and args.key or "")
    if M.PreferenceDefaults[key] == nil then return end
    local state = stateFor(player)
    state.preferences[key] = args.value and true or false
    send(player, M.Commands.State, snapshot(player))
end

local function isKnownEventId(id)
    for _, event in ipairs(allEvents()) do
        if event.id == id then return true end
    end
    return false
end

local function toggleEventMute(player, args)
    local id = tostring(args and args.eventId or "")
    if id == "" or not isKnownEventId(id) then return end
    local state = stateFor(player)
    state.mutedEvents[id] = not state.mutedEvents[id] or nil
    send(player, M.Commands.State, snapshot(player))
end

-- Admin testing aid: resets the caller's own daily-reward progress (day 1,
-- cooldown cleared) so the whole cycle can be claimed again. Preferences and
-- event mutes are untouched.
local function resetRewards(player)
    if not isAdmin(player) then
        send(player, M.Commands.Notice, { ok = false, message = "Apenas administradores podem resetar o progresso." })
        return
    end
    local state = stateFor(player)
    state.nextDay = 1
    state.lastClaimAt = 0
    state.campaign = 1
    state.completed = false
    state.monthly = { nextDay = 1, completed = false }
    print(string.format("[REFZ07_EVE] admin reset rewards player=%s", tostring(player:getUsername())))
    send(player, M.Commands.Notice, { ok = true, message = "Progresso de resgates diarios resetado." })
    send(player, M.Commands.State, snapshot(player))
end

-- Admin testing aid: grants every reward of both tracks (7 days + 30 days) in
-- one shot, ignoring the cooldown and the one-day-at-a-time sequence, and
-- leaves both tracks marked as completed (use reset to replay).
local function claimAllRewards(player)
    if not isAdmin(player) then
        send(player, M.Commands.Notice, { ok = false, message = "Apenas administradores podem resgatar tudo de uma vez." })
        return
    end
    local now = nowSeconds()
    local granted, failed = 0, {}
    local all = {}
    for _, reward in ipairs(M.DailyRewards or {}) do all[#all + 1] = reward end
    for _, reward in ipairs(M.MonthlyRewards or {}) do all[#all + 1] = reward end
    local total = #all
    for _, reward in ipairs(all) do
        local ok, reason = grantReward(player, reward)
        if ok then
            granted = granted + 1
        else
            failed[#failed + 1] = string.format("%s (%s)", tostring(reward.label or reward.id), tostring(reason))
        end
    end

    local state = stateFor(player)
    state.nextDay = M.getCampaignLength() + 1
    state.lastClaimAt = now
    state.completed = true
    state.monthly = { nextDay = M.getMonthlyLength() + 1, completed = true }

    print(string.format("[REFZ07_EVE] admin claimed all rewards player=%s granted=%d/%d failed=%d",
        tostring(player:getUsername()), granted, total, #failed))
    local message = string.format("Resgatadas %d/%d recompensas.", granted, total)
    if #failed > 0 then message = message .. " Falhas: " .. table.concat(failed, "; ") end
    send(player, M.Commands.Notice, { ok = #failed == 0, message = message })
    send(player, M.Commands.State, snapshot(player))
end

local function reloadConfig(player)
    if not isAdmin(player) then
        send(player, M.Commands.Notice, { ok = false, message = "Apenas administradores podem recarregar a configuracao." })
        return
    end
    loadConfig()
    for _, target in ipairs(eachOnlinePlayer()) do
        send(target, M.Commands.State, snapshot(target))
    end
    send(player, M.Commands.Notice, {
        ok = true,
        message = string.format("Configuracao recarregada: %d recompensas, %d eventos, %d atualizacoes.", #M.DailyRewards, #M.Events, #M.Updates),
    })
end

-- Per-player, per-command cooldown so a modified client can't spam commands
-- that rebuild/send the full state snapshot (RequestState, SetPreference,
-- ToggleEventMute) or hammer other handlers.
local COMMAND_COOLDOWN_MS = 400
local lastCommandAt = {}

local function commandAllowed(player, command)
    local now = getTimestampMs and getTimestampMs() or (os.time() * 1000)
    local key = playerKey(player)
    local perPlayer = lastCommandAt[key]
    if not perPlayer then
        perPlayer = {}
        lastCommandAt[key] = perPlayer
    end
    local last = perPlayer[command]
    if last and (now - last) < COMMAND_COOLDOWN_MS then return false end
    perPlayer[command] = now
    return true
end

local function ensureConfig()
    if not configLoaded then loadConfig() end
end

local function onClientCommand(module, command, player, args)
    if module ~= M.MOD_ID or not player then return end
    ensureConfig()
    if not commandAllowed(player, command) then return end
    print(string.format("[REFZ07_EVE] command=%s player=%s", tostring(command), tostring(player:getUsername())))
    if command == M.Commands.RequestState then
        send(player, M.Commands.State, snapshot(player))
    elseif command == M.Commands.ClaimDaily then
        claim(player, args)
    elseif command == M.Commands.SetPreference then
        setPreference(player, args)
    elseif command == M.Commands.ToggleEventMute then
        toggleEventMute(player, args)
    elseif command == M.Commands.ReloadConfig then
        reloadConfig(player)
    elseif command == M.Commands.ResetRewards then
        resetRewards(player)
    elseif command == M.Commands.ClaimAllRewards then
        claimAllRewards(player)
    end
end

-- The server owns this decision so each player receives the message only when
-- their own 24-hour timer has completed. OnCreatePlayer also runs on MP joins.
local pendingLoginNotices = {}

local function onCreatePlayer(_, player)
    if not player then return end
    pendingLoginNotices[playerKey(player)] = {
        player = player,
        notifyAt = nowSeconds() + M.LOGIN_NOTICE_DELAY_SECONDS,
    }
end

-- notifyAt has 1-second granularity, so there's nothing to gain from running
-- this on every single OnTick call (unlike processEventNotices below, this
-- had no gate at all — see mod audit). Throttling to wall-clock seconds cuts
-- the per-tick cost to a no-op check on every OnTick that isn't a new second.
-- (`next` isn't exposed as a global in PZ's Kahlua sandbox, so don't use it to
-- short-circuit an empty table — pairs() over an empty table is already free.)
local lastLoginCheckAt = 0

local function processLoginNotices()
    local now = nowSeconds()
    if now == lastLoginCheckAt then return end
    lastLoginCheckAt = now
    for key, pending in pairs(pendingLoginNotices) do
        if now >= pending.notifyAt then
            pendingLoginNotices[key] = nil
            local player = pending.player
            -- With both tracks done remaining = 0 forever, so the
            -- allCompleted check is what stops the login notice from repeating
            -- for players who have nothing left to claim.
            local snap = player and snapshot(player)
            if player and stateFor(player).preferences.loginNotice ~= false
                and snap and not snap.allCompleted and snap.remaining <= 0 then
                send(player, M.Commands.Notice, { ok = true, message = M.LOGIN_NOTICE_MESSAGE })
            end
        end
    end
end

-- Real-time, so we throttle by wall-clock seconds instead of running the
-- full player x event scan on every single OnTick call.
local lastEventCheckAt = 0

local function processEventNotices()
    local now = nowSeconds()
    if now - lastEventCheckAt < 30 then return end
    lastEventCheckAt = now
    local events = allEvents()
    if #events == 0 then return end
    for _, player in ipairs(eachOnlinePlayer()) do
        local state = stateFor(player)
        if state.preferences.eventNotice ~= false then
            for _, event in ipairs(events) do
                if event.id and not state.mutedEvents[event.id] and not state.notifiedEvents[event.id] then
                    local startsAt = M.parseIso8601(event.startsAt)
                    if startsAt then
                        local secondsUntil = startsAt - now
                        if secondsUntil > 0 and secondsUntil <= M.EVENT_NOTICE_SECONDS then
                            state.notifiedEvents[event.id] = true
                            send(player, M.Commands.Notice, {
                                ok = true,
                                message = "Evento em breve: " .. tostring(event.title) .. " (" .. M.formatDuration(secondsUntil) .. ")",
                            })
                        end
                    end
                end
            end
        end
    end
end

local function onDisconnect(player)
    if not player then return end
    lastCommandAt[playerKey(player)] = nil
end

Events.OnInitGlobalModData.Add(store)
Events.OnInitGlobalModData.Add(ensureConfig)
Events.OnGameStart.Add(ensureConfig)
if Events.OnServerStarted then Events.OnServerStarted.Add(ensureConfig) end
Events.OnClientCommand.Add(onClientCommand)
Events.OnCreatePlayer.Add(onCreatePlayer)
Events.OnDisconnect.Add(onDisconnect)
Events.OnTick.Add(processLoginNotices)
Events.OnTick.Add(processEventNotices)
