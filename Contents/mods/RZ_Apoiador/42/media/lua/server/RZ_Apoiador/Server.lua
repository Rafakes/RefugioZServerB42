-- ============================================================
-- RZ_Apoiador/Server.lua - Passe da Temporada (servidor autoritativo)
--
-- * Acesso a trilha do passe: cargo do jogo (RZ_APOIADOR.PassRoleNames) OU
--   liberacao manual do admin pelo nick (store.grants).
-- * Resgate: valida temporada ativa, dia liberado, trilha, nao resgatado antes.
-- * Nao mexe em safehouse, vagas de veiculo nem no cargo de Apoiador.
-- ============================================================

if isClient() then return end

require "RZ_Apoiador/Config"

local M = RZ_APOIADOR
local STORE = "RZ_Apoiador"

local function nowSeconds() return os.time() end

local function store()
    local data = ModData.getOrCreate(STORE)
    data.claims = data.claims or {}   -- [userLower] = { seasonId, free = {[day]=true}, pass = {[day]=true} }
    data.grants = data.grants or {}   -- [userLower] = { username, expiresAt, grantedBy, grantedAt }
    return data
end

local function send(player, command, args)
    sendServerCommand(player, M.MOD_ID, command, args or {})
end

local function notice(player, ok, message)
    send(player, M.Commands.Notice, { ok = ok == true, message = message })
end

local function isAdmin(player)
    return (player and player.isAccessLevel and player:isAccessLevel("Admin")) and true or false
end

local function usernameOf(player)
    local ok, name = pcall(function() return player:getUsername() end)
    if ok and name and name ~= "" then return name end
    return nil
end

-- ------------------------------------------------------------ temporada

local function seasonInfo(now)
    local s = M.Season
    local startEpoch = M.parseIso(s.startsAt)
    local endEpoch = M.parseIso(s.endsAt)
    if not startEpoch or not endEpoch then return { valid = false } end
    local info = { valid = true, id = s.id, name = s.name, startEpoch = startEpoch, endEpoch = endEpoch }
    info.started = now >= startEpoch
    info.ended = now > endEpoch
    info.active = info.started and not info.ended
    info.day = info.started and (math.floor((now - startEpoch) / 86400) + 1) or 0
    info.length = math.floor((endEpoch - startEpoch) / 86400) + 1
    return info
end

-- ------------------------------------------------------------ acesso ao passe

local function roleNameOf(player)
    local ok, role = pcall(function() return player:getRole() end)
    if not ok or not role then return nil end
    local okName, name = pcall(function() return role:getName() end)
    if okName and name and tostring(name) ~= "" then return tostring(name) end
    return nil
end

local function hasRolePass(player)
    local name = roleNameOf(player)
    if not name then return false end
    name = string.lower(name)
    for _, allowed in ipairs(M.PassRoleNames or {}) do
        if string.lower(tostring(allowed)) == name then return true end
    end
    return false
end

local function manualGrantFor(username, now)
    if not username then return nil end
    local grant = store().grants[string.lower(username)]
    if not grant then return nil end
    if grant.expiresAt and now > grant.expiresAt then return nil end
    return grant
end

--- "role" | "manual" | nil
local function passSource(player, now)
    if hasRolePass(player) then return "role" end
    if manualGrantFor(usernameOf(player), now) then return "manual" end
    return nil
end

-- ------------------------------------------------------------ progresso

local function claimsFor(username, seasonId)
    local data = store()
    local key = string.lower(username)
    local entry = data.claims[key]
    if not entry or entry.seasonId ~= seasonId then
        entry = { seasonId = seasonId, free = {}, pass = {} }
        data.claims[key] = entry
    end
    entry.free = entry.free or {}
    entry.pass = entry.pass or {}
    return entry
end

local function claimedList(tbl)
    local list = {}
    for day, v in pairs(tbl or {}) do
        if v then list[#list + 1] = tonumber(day) end
    end
    table.sort(list)
    return list
end

local function snapshot(player)
    local now = nowSeconds()
    local username = usernameOf(player)
    local season = seasonInfo(now)
    local claims = (username and season.valid) and claimsFor(username, season.id) or { free = {}, pass = {} }
    local source = passSource(player, now)
    local grant = (source == "manual") and manualGrantFor(username, now) or nil
    return {
        season = {
            valid = season.valid, id = season.id, name = season.name,
            active = season.active, started = season.started, ended = season.ended,
            day = season.day, length = season.length,
            startEpoch = season.startEpoch, endEpoch = season.endEpoch,
        },
        hasPass = source ~= nil,
        passSource = source,
        passExpiresAt = grant and grant.expiresAt or nil,
        claimedFree = claimedList(claims.free),
        claimedPass = claimedList(claims.pass),
        isAdmin = isAdmin(player),
        serverTime = now,
    }
end

local function pushState(player)
    send(player, M.Commands.State, snapshot(player))
end

-- ------------------------------------------------------------ entrega

local function transmitAdd(inventory, item)
    if sendAddItemToContainer then pcall(sendAddItemToContainer, inventory, item) end
end

local function transmitRemove(inventory, item)
    if sendRemoveItemFromContainer then pcall(sendRemoveItemFromContainer, inventory, item) end
end

local function grantItems(player, reward)
    local inventory = player and player:getInventory()
    if not inventory then return false, "Inventario indisponivel." end
    local entries = reward.items or { { item = reward.item, amount = reward.amount } }
    local granted = {}
    local function rollback()
        for _, item in ipairs(granted) do
            inventory:Remove(item)
            transmitRemove(inventory, item)
        end
    end
    for _, entry in ipairs(entries) do
        if type(entry.item) ~= "string" or entry.item == "" then
            rollback()
            return false, "Configuracao de item invalida."
        end
        for _ = 1, math.max(1, tonumber(entry.amount) or 1) do
            local ok, created = pcall(function() return inventory:AddItem(entry.item) end)
            if not ok or not created then
                rollback()
                return false, "Nao foi possivel entregar o item (" .. tostring(entry.item) .. ")."
            end
            granted[#granted + 1] = created
            transmitAdd(inventory, created)
        end
    end
    return true
end

-- Mesmo voucher do Server Shop (ver REFZ07_EVE/grantVoucher).
local function grantVoucher(player, reward)
    local inventory = player and player:getInventory()
    if not inventory then return false, "Inventario indisponivel." end
    local points = tonumber(reward.zPoints) or 0
    if points <= 0 then return false, "Valor do voucher invalido." end
    local ok, item = pcall(function() return inventory:AddItem(reward.item or "Base.zPointsVoucher") end)
    if not ok or not item then return false, "Nao foi possivel criar o voucher (o mod Server Shop esta instalado?)." end
    item:getModData().zPoints = points
    local pointsName = (SandboxVars and SandboxVars.ServerShop and SandboxVars.ServerShop.zPointsName) or "zPoints"
    item:setName(tostring(points) .. " " .. tostring(pointsName))
    if item.setCustomName then pcall(item.setCustomName, item, true) end
    transmitAdd(inventory, item)
    return true
end

local function grantReward(player, reward)
    if reward.kind == "voucher" then return grantVoucher(player, reward) end
    return grantItems(player, reward)
end

local function findReward(track, day)
    for _, reward in ipairs(track == "pass" and M.PassTrack or M.FreeTrack) do
        if reward.day == day then return reward end
    end
    return nil
end

local function claim(player, args)
    local now = nowSeconds()
    local username = usernameOf(player)
    if not username then return notice(player, false, "Jogador invalido.") end
    local track = tostring(args and args.track or "")
    local day = math.floor(tonumber(args and args.day) or 0)
    if track ~= "free" and track ~= "pass" then return end

    local season = seasonInfo(now)
    if not season.valid or not season.active then
        return notice(player, false, "Nao ha temporada ativa agora.")
    end
    local reward = findReward(track, day)
    if not reward then return end
    if day > season.day then return notice(player, false, "Essa recompensa ainda nao foi liberada.") end
    if track == "pass" and not passSource(player, now) then
        return notice(player, false, "A trilha do passe exige o Passe da Temporada.")
    end

    local claims = claimsFor(username, season.id)
    local bucket = track == "pass" and claims.pass or claims.free
    if bucket[day] or bucket[tostring(day)] then
        return notice(player, false, "Voce ja resgatou essa recompensa.")
    end

    local ok, err = grantReward(player, reward)
    if not ok then return notice(player, false, err or "Falha ao entregar a recompensa.") end
    bucket[day] = true
    print(string.format("[RZ_Apoiador] %s resgatou %s dia %d (%s)", username, track, day, tostring(reward.label)))
    notice(player, true, "Recompensa resgatada: " .. tostring(reward.label or ("dia " .. day)))
    pushState(player)
end

-- ------------------------------------------------------------ admin

local function onlinePlayers()
    local list = {}
    local ok, players = pcall(getOnlinePlayers)
    if ok and players and players.size then
        for i = 0, players:size() - 1 do
            local p = players:get(i)
            if p then list[#list + 1] = p end
        end
    end
    return list
end

local function findOnline(username)
    local lower = string.lower(tostring(username or ""))
    for _, p in ipairs(onlinePlayers()) do
        local name = usernameOf(p)
        if name and string.lower(name) == lower then return p end
    end
    return nil
end

local function grantList(now)
    local list = {}
    for _, grant in pairs(store().grants) do
        if not (grant.expiresAt and now > grant.expiresAt) then
            list[#list + 1] = { username = grant.username, expiresAt = grant.expiresAt, grantedBy = grant.grantedBy }
        end
    end
    table.sort(list, function(a, b) return string.lower(a.username) < string.lower(b.username) end)
    return list
end

local function sendAdminSnapshot(player, extra)
    local payload = extra or {}
    payload.grants = grantList(nowSeconds())
    send(player, M.Commands.SearchResults, payload)
end

-- Online + contas que ja apareceram neste mod (liberacoes). A janela tambem
-- consulta a busca do Server Shop quando ele esta instalado.
local function searchPlayers(player, args)
    if not isAdmin(player) then return end
    local query = string.lower(tostring(args and args.query or ""))
    local seen, matches = {}, {}
    local function add(name, online)
        if not name or name == "" or seen[string.lower(name)] then return end
        if query ~= "" and not string.find(string.lower(name), query, 1, true) then return end
        seen[string.lower(name)] = true
        matches[#matches + 1] = { username = name, online = online == true }
    end
    for _, p in ipairs(onlinePlayers()) do add(usernameOf(p), true) end
    for _, grant in pairs(store().grants) do add(grant.username, false) end
    table.sort(matches, function(a, b) return string.lower(a.username) < string.lower(b.username) end)
    while #matches > 20 do table.remove(matches) end
    sendAdminSnapshot(player, { matches = matches })
end

local function grantPass(player, args)
    if not isAdmin(player) then return notice(player, false, "Apenas administradores.") end
    local username = tostring(args and args.username or "")
    username = username:match("^%s*(.-)%s*$") or ""
    if username == "" then return notice(player, false, "Escolha um jogador.") end
    local now = nowSeconds()
    local days = math.floor(tonumber(args and args.days) or 0)
    local expiresAt
    if days > 0 then
        expiresAt = now + days * 86400
    else
        local season = seasonInfo(now)
        expiresAt = season.valid and season.endEpoch or nil
    end
    -- Mantem a grafia real do nick quando o jogador esta online.
    local online = findOnline(username)
    if online then username = usernameOf(online) or username end
    store().grants[string.lower(username)] = {
        username = username, expiresAt = expiresAt, grantedBy = usernameOf(player) or "admin", grantedAt = now,
    }
    print(string.format("[RZ_Apoiador] %s liberou o passe de %s (expira em %s)", usernameOf(player) or "admin", username, tostring(expiresAt)))
    if online then
        notice(online, true, "Seu Passe da Temporada foi ativado!")
        pushState(online)
    end
    notice(player, true, "Passe liberado para " .. username .. ".")
    sendAdminSnapshot(player)
end

local function revokePass(player, args)
    if not isAdmin(player) then return notice(player, false, "Apenas administradores.") end
    local key = string.lower(tostring(args and args.username or ""))
    local data = store()
    if not data.grants[key] then return notice(player, false, "Esse jogador nao tem liberacao manual.") end
    local name = data.grants[key].username
    data.grants[key] = nil
    print(string.format("[RZ_Apoiador] %s revogou o passe manual de %s", usernameOf(player) or "admin", tostring(name)))
    local online = findOnline(name)
    if online then pushState(online) end
    notice(player, true, "Liberacao removida de " .. tostring(name) .. ". (Quem tem o cargo do passe continua com acesso.)")
    sendAdminSnapshot(player)
end

-- ------------------------------------------------------------ rede

local lastCommandAt = {}

local function onClientCommand(module, command, player, args)
    if module ~= M.MOD_ID then return end
    local key = usernameOf(player) or "?"
    local nowMs = getTimestampMs and getTimestampMs() or (os.time() * 1000)
    if lastCommandAt[key] and nowMs - lastCommandAt[key] < 300 then return end
    lastCommandAt[key] = nowMs

    if command == M.Commands.RequestState then
        pushState(player)
    elseif command == M.Commands.Claim then
        claim(player, args)
    elseif command == M.Commands.SearchPlayers then
        searchPlayers(player, args)
    elseif command == M.Commands.GrantPass then
        grantPass(player, args)
    elseif command == M.Commands.RevokePass then
        revokePass(player, args)
    end
end

Events.OnInitGlobalModData.Add(store)
Events.OnClientCommand.Add(onClientCommand)
Events.OnDisconnect.Add(function(player)
    local name = player and usernameOf(player)
    if name then lastCommandAt[name] = nil end
end)

print("[RZ_Apoiador] servidor carregado.")
