--[[ RZAgenda/Server.lua -------------------------------------------------------------------------

    O servidor decide tudo: cria, cancela, confirma presenca, marca Oficial, apaga, avisa e limpa.
    O cliente so pede (sendClientCommand) e mostra o que recebe (Snapshot).

    Dados: ModData global "RZAgenda" (salvo junto com o mundo; um wipe zera a agenda).
      { nextId = n, events = { [id] = evento }, lastCreate = { [usuario] = epoch } }
    Evento: id, title, place, desc, type, start, dur, x, y, z, vis, faction, slots, owner, official,
            created, going = { [usuario] = true }, maybe = { [usuario] = true },
            reminded = { ["1800"] = true, ... }, startedSent

    Snapshot por jogador (filtra eventos de faccao) a cada mudanca: a agenda e pequena (dezenas de
    eventos), entao mandar a lista inteira e mais simples e mais seguro que mandar diferencas.
]]

if isClient() and not isServer() then return end

require "RZAgenda/Shared"

local A = RZAgenda
local C = A.Commands
local Server = {}
A.Server = Server

local data = nil

local function log(msg) print("[RZ_Agenda] " .. tostring(msg)) end

local function store()
    if data then return data end
    data = ModData.getOrCreate("RZAgenda")
    data.nextId = tonumber(data.nextId) or 1
    if type(data.events) ~= "table" then data.events = {} end
    if type(data.lastCreate) ~= "table" then data.lastCreate = {} end
    return data
end
Server.store = store

local function now() return os.time() end

-- Jogadores -----------------------------------------------------------------------------------

local function isAdmin(player)
    return player ~= nil and player.isAccessLevel ~= nil and player:isAccessLevel("Admin") == true
end

local function factionOf(player)
    if not Faction or not player then return nil end
    local ok, f = pcall(function() return Faction.getPlayerFaction(player) end)
    if not ok or not f then
        ok, f = pcall(function() return Faction.getPlayerFaction(player:getUsername()) end)
    end
    if ok and f then
        local okName, name = pcall(function() return f:getName() end)
        if okName and name then return tostring(name) end
    end
    return nil
end

local function viewerOf(player)
    return { username = player:getUsername(), faction = factionOf(player), admin = isAdmin(player) }
end

local function onlinePlayers()
    local out = {}
    if isServer() then
        local list = getOnlinePlayers()
        if list then
            for i = 0, list:size() - 1 do out[#out + 1] = list:get(i) end
        end
    else
        local p = getPlayer()
        if p then out[1] = p end
    end
    return out
end

local function send(player, command, args)
    if isServer() then
        sendServerCommand(player, A.MOD, command, args or {})
    else
        triggerEvent("OnServerCommand", A.MOD, command, args or {})
    end
end

local function result(player, ok, key, ...)
    send(player, C.Result, { ok = ok, key = key, args = { ... } })
end

-- Snapshot ------------------------------------------------------------------------------------

local function activeOwnedBy(username, t)
    local n = 0
    for _, e in pairs(store().events) do
        if e.owner == username and t < A.eventEnd(e) then n = n + 1 end
    end
    return n
end

local function publicEvent(e)
    return {
        id = e.id, title = e.title, place = e.place, desc = e.desc, type = e.type,
        start = e.start, dur = e.dur, x = e.x, y = e.y, z = e.z, vis = e.vis, slots = e.slots,
        owner = e.owner, official = e.official == true,
        going = A.sortedNames(e.going), maybe = A.sortedNames(e.maybe),
    }
end

function Server.snapshotFor(player)
    local viewer = viewerOf(player)
    local t = now()
    local cfg = A.config()
    local list = {}
    for _, e in pairs(store().events) do
        if A.canSee(e, viewer) then list[#list + 1] = publicEvent(e) end
    end
    table.sort(list, function(a, b) return (a.start or 0) < (b.start or 0) end)
    local last = tonumber(store().lastCreate[viewer.username]) or 0
    return {
        now = t,
        events = list,
        me = {
            username = viewer.username,
            admin = viewer.admin,
            hasFaction = viewer.faction ~= nil,
            active = activeOwnedBy(viewer.username, t),
            maxActive = cfg.maxActive,
            maxDays = cfg.maxDays,
            cooldownLeft = viewer.admin and 0 or math.max(0, last + cfg.cooldown - t),
        },
    }
end

local function sendSnapshot(player)
    send(player, C.Snapshot, Server.snapshotFor(player))
end

local function broadcast()
    for _, p in ipairs(onlinePlayers()) do sendSnapshot(p) end
end
Server.broadcast = broadcast

-- Comandos ------------------------------------------------------------------------------------

local handlers = {}

handlers[C.Sync] = function(player)
    sendSnapshot(player)
end

handlers[C.Create] = function(player, args)
    local t = now()
    local cfg = A.config()
    local viewer = viewerOf(player)
    local clean, err = A.validate(args, t, cfg)
    if not clean then return result(player, false, err) end
    if not viewer.admin then
        if activeOwnedBy(viewer.username, t) >= cfg.maxActive then
            return result(player, false, "Err_MaxActive", tostring(cfg.maxActive))
        end
        local last = tonumber(store().lastCreate[viewer.username]) or 0
        if last + cfg.cooldown > t then
            return result(player, false, "Err_Cooldown", A.formatDuration(last + cfg.cooldown - t))
        end
    end
    if clean.vis == "faction" then
        if not viewer.faction then return result(player, false, "Err_NoFaction") end
        clean.faction = viewer.faction
    end
    local d = store()
    clean.id = "e" .. tostring(d.nextId)
    d.nextId = d.nextId + 1
    clean.owner = viewer.username
    clean.official = false
    clean.created = t
    clean.going = { [viewer.username] = true }
    clean.maybe = {}
    clean.reminded = {}
    d.events[clean.id] = clean
    d.lastCreate[viewer.username] = t
    log(string.format("%s criou %s '%s' em %d,%d para %s", viewer.username, clean.id, clean.title,
        clean.x, clean.y, os.date("%Y-%m-%d %H:%M", clean.start)))
    result(player, true, "Ok_Created", clean.title)
    broadcast()
end

local function removeEvent(player, args, needAdmin)
    local d = store()
    local e = args and d.events[tostring(args.id or "")]
    if not e then return result(player, false, "Err_NotFound") end
    local viewer = viewerOf(player)
    if needAdmin and not viewer.admin then return result(player, false, "Err_NoPermission") end
    if not viewer.admin and e.owner ~= viewer.username then return result(player, false, "Err_NoPermission") end
    d.events[e.id] = nil
    log(string.format("%s removeu %s '%s'", viewer.username, e.id, tostring(e.title)))
    result(player, true, "Ok_Cancelled", e.title)
    -- Quem ia fica sabendo (se estiver online e nao for quem cancelou).
    if A.eventEnd(e) > now() then
        for _, p in ipairs(onlinePlayers()) do
            local name = p:getUsername()
            if name ~= viewer.username and ((e.going and e.going[name]) or (e.maybe and e.maybe[name])) then
                result(p, false, "Info_CancelledFor", e.title)
            end
        end
    end
    broadcast()
end

handlers[C.Cancel] = function(player, args) removeEvent(player, args, false) end
handlers[C.Delete] = function(player, args) removeEvent(player, args, true) end

handlers[C.Rsvp] = function(player, args)
    local e = args and store().events[tostring(args.id or "")]
    local viewer = viewerOf(player)
    if not e or not A.canSee(e, viewer) then return result(player, false, "Err_NotFound") end
    if now() >= A.eventEnd(e) then return result(player, false, "Err_Ended") end
    local status = tostring(args.status or "none")
    local name = viewer.username
    e.going = e.going or {}
    e.maybe = e.maybe or {}
    if e.owner == name and status ~= "going" then return result(player, false, "Err_OwnerStays") end
    if status == "going" then
        if not e.going[name] and A.isFull(e) then return result(player, false, "Err_Full") end
        e.going[name] = true
        e.maybe[name] = nil
    elseif status == "maybe" then
        e.going[name] = nil
        e.maybe[name] = true
    else
        e.going[name] = nil
        e.maybe[name] = nil
    end
    broadcast()
end

handlers[C.SetOfficial] = function(player, args)
    if not isAdmin(player) then return result(player, false, "Err_NoPermission") end
    local e = args and store().events[tostring(args.id or "")]
    if not e then return result(player, false, "Err_NotFound") end
    e.official = args.on == true
    log(string.format("%s marcou %s como oficial=%s", player:getUsername(), e.id, tostring(e.official)))
    broadcast()
end

local function onClientCommand(module, command, player, args)
    if module ~= A.MOD or not player then return end
    local h = handlers[command]
    if not h then return end
    local ok, err = pcall(h, player, type(args) == "table" and args or {})
    if not ok then
        log("erro no comando " .. tostring(command) .. ": " .. tostring(err))
        pcall(result, player, false, "Err_Invalid")
    end
end

-- Avisos e limpeza (relogio real, a cada ~20 s) -------------------------------------------------

local lastTick = 0

function Server.tick(t)
    t = t or now()
    local d = store()
    local cfg = A.config()
    local removed = false
    local online = nil
    local function players()
        online = online or onlinePlayers()
        return online
    end
    for id, e in pairs(d.events) do
        local start = tonumber(e.start) or 0
        if t > A.eventEnd(e) + cfg.keepEnded then
            d.events[id] = nil
            removed = true
        else
            e.reminded = e.reminded or {}
            if t < start then
                for _, lead in ipairs(A.REMINDERS) do
                    local key = tostring(lead)
                    if not e.reminded[key] and start - t <= lead then
                        e.reminded[key] = true
                        for _, p in ipairs(players()) do
                            local name = p:getUsername()
                            if (e.going and e.going[name]) or (e.maybe and e.maybe[name]) then
                                send(p, C.Remind, { id = e.id, title = e.title, left = start - t })
                            end
                        end
                    end
                end
            elseif not e.startedSent and t < A.eventEnd(e) then
                e.startedSent = true
                for _, p in ipairs(players()) do
                    local name = p:getUsername()
                    local mine = (e.going and e.going[name]) or (e.maybe and e.maybe[name])
                    if mine or (cfg.announce and A.canSee(e, viewerOf(p))) then
                        send(p, C.Started, { id = e.id, title = e.title, mine = mine == true, official = e.official == true })
                    end
                end
            elseif not e.startedSent then
                e.startedSent = true   -- terminou com o servidor desligado: sem aviso atrasado
            end
        end
    end
    if removed then broadcast() end
end

local function onTick()
    local t = now()
    if t - lastTick < 20 then return end
    lastTick = t
    local ok, err = pcall(Server.tick, t)
    if not ok then log("erro no tick: " .. tostring(err)) end
end

Events.OnClientCommand.Add(onClientCommand)
Events.OnTick.Add(onTick)
if Events.OnInitGlobalModData then Events.OnInitGlobalModData.Add(function() data = nil; store() end) end
