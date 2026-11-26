-- NPCZ: the server heartbeat and the wire.
--
-- One tick drives everything: needs, streaming, retention. Clients are told
-- only about the people near them, a few times a minute, plus whatever a
-- command asks for.
--
-- Wire, client -> server (module NPCZ):
--   requestSync  {}                        send me what is around me
--   roster       {}                        every NPC I may watch, anywhere
--   supply       { id, ids = { itemId, ... } }  hand these items over (server takes them)
--   action       { id, action, payload }   do a thing with this NPC
--   (NPCZ_17_Combat: fire, hitBy, aimedAt, patch; NPCZ_16_Admin: admin*)
--
-- Wire, server -> client:
--   sync         { npcs = { summary, ... } }
--   roster       { npcs = { summary + forecast, ... }, staff }
--   toast        { text, r, g, b }
--   actionResult { ok, action, id, code }
--   say          { id, key, i }            a line over an NPC's head
--   shoot        { id, weapon, user, hit } play a shot (NPCZ_23_Drive)
--   hurt         { dmg, part }             you were shot (NPCZ_23_Drive)
--
-- Actions are how consumer mods plug in: NPCZ.Server.onAction("shop", fn).
-- The base mod never knows what a shop is.

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.Server = NPCZ.Server or {}

local Server = NPCZ.Server
local R = NPCZ.Registry
local Needs = NPCZ.Needs
local Bodies = NPCZ.Bodies

local lastTickMs = 0
local lastSyncMs = 0
local lastSweepMs = 0
local actions = {}
local supplyGuard = {}

-- ------------------------------------------------------------- outbound

local function toPlayer(player, command, payload)
    if player == nil then return end
    if isServer and isServer() and sendServerCommand then
        sendServerCommand(player, NPCZ.MODULE, command, payload or {})
        return
    end
    -- Single player: there is no wire, so hand it to the client side directly.
    if NPCZ.Client and NPCZ.Client.receive then
        NPCZ.Client.receive(command, payload or {})
    end
end

function Server.toast(player, text, r, g, b)
    toPlayer(player, "toast", { text = tostring(text or ""), r = r, g = g, b = b })
end

Server.toPlayer = toPlayer

-- Every player within `range` tiles of (x, y). Single player: the one player.
function Server.playersNear(x, y, range)
    local out = {}
    local r2 = (range or 30) * (range or 30)
    for _, player in ipairs(NPCZ.players()) do
        local px, py = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY")
        if px and py and NPCZ.distance2(px, py, x, y) <= r2 then out[#out + 1] = player end
    end
    return out
end

function Server.toNear(x, y, range, command, payload)
    for _, player in ipairs(Server.playersNear(x, y, range)) do
        toPlayer(player, command, payload)
    end
end

-- A line in an NPC's mouth, heard by everyone near. At most one line per NPC
-- every SAY_GAP_MS, unless `force` (a reaction to being shot does not wait
-- behind a greeting). `vars` (optional): what fills the line's {name}
-- blanks (NPCZ.Lines.show) -- short text or numbers the server chose, never
-- anything a client sent.
local lastSaid = {}
function Server.say(record, key, force, vars)
    if record == nil or not NPCZ.Lines.has(key) then return false end
    if Bodies.of(record.id) == nil then return false end
    local now = NPCZ.msNow()
    if not force and (now - (lastSaid[record.id] or 0)) < NPCZ.SAY_GAP_MS then return false end
    lastSaid[record.id] = now
    Server.toNear(record.x, record.y, NPCZ.SAY_RANGE, "say", {
        id = record.id, key = key, i = NPCZ.Lines.pick(key), v = NPCZ.Lines.cleanVars(vars),
    })
    return true
end

-- Words of their own (a story character's lines, NPCZ_40_Chars): the text
-- travels as it is, cleaned by the caller. Same pacing rule as Server.say.
function Server.sayText(record, text, tone, force)
    text = tostring(text or "")
    if record == nil or text == "" then return false end
    if Bodies.of(record.id) == nil then return false end
    local now = NPCZ.msNow()
    if not force and (now - (lastSaid[record.id] or 0)) < NPCZ.SAY_GAP_MS then return false end
    lastSaid[record.id] = now
    Server.toNear(record.x, record.y, NPCZ.SAY_RANGE, "say", {
        id = record.id, t = string.sub(text, 1, 200), tone = NPCZ.Lines.TONE[tone or ""] and tone or "calm",
    })
    return true
end

-- Usernames this NPC shoots on sight right now.
function Server.hostileList(record)
    local out = {}
    if NPCZ.Orders and NPCZ.Orders.neverFires(record) then return out end
    local now = NPCZ.msNow()
    for user, untilMs in pairs(record.grudges or {}) do
        if (tonumber(untilMs) or 0) > now then out[#out + 1] = user end
    end
    return out
end

local function meleeOf(record)
    local melee = NPCZ.Inventory and NPCZ.Inventory.melee(record)
    if melee == nil then return nil end
    return { t = melee.t, clip = melee.clip, reach = melee.reach, gapMs = melee.gapMs }
end

-- What a client is allowed to know about an NPC -- and everything it needs
-- to dress the body itself, because the ModData stamped on the zombie does
-- not reliably reach clients in multiplayer.
local function summary(record)
    local ids = Bodies.netIdsOf(record.id) or {}
    return {
        id = record.id,
        oid = ids.oid,
        pid = ids.pid,
        name = record.name,
        label = record.label,
        role = record.role,
        state = record.state,
        owner = record.owner,
        meta = NPCZ.deepCopy(record.meta or {}),
        female = record.female == true,
        skin = record.skin,
        hair = record.hair,
        beard = record.beard,
        hairColor = record.hairColor,
        -- needs nothing (a story character): the panels hide food and water
        noNeeds = record.noNeeds,
        immortal = record.immortal,
        outfit = record.outfit,
        dir = record.dir,
        weapon = record.weapon,
        -- how far they shoot, when past the weapon's range (NPCZ.Arms.reachOf)
        reach = record.reach,
        -- in the hand now (the gun, or the melee weapon once it is dry), and
        -- that melee weapon as the driving client needs it (NPCZ_23_Drive)
        held = NPCZ.heldOf and NPCZ.heldOf(record) or record.weapon,
        melee = meleeOf(record),
        hostile = Server.hostileList(record),
        gseq = record.gseq or 0,
        defend = record.defend,
        spare = record.spare,
        -- where they may walk (NPCZ_18_Wander), so an owner mod can draw it
        wander = record.wander,
        -- where they chase people, when set (NPCZ_23_Drive): { x, y, radius }
        chase = record.chase,
        noammo = NPCZ.Inventory ~= nil and NPCZ.Inventory.outOfAmmo(record) or nil,
        -- rounds carried, only while the ammo rule is on (nil: unlimited)
        rounds = (NPCZ.Inventory ~= nil and NPCZ.Inventory.usesAmmo() and not record.infiniteAmmo)
            and NPCZ.Inventory.rounds(record) or nil,
        hunted = record.hunted == true,
        trust = math.floor(NPCZ.clamp(record.trust, 0, 100, 0)),
        trustSaving = math.floor(Needs.trustSaving(record) * 100 + 0.5),
        wallet = math.floor(tonumber(record.wallet) or 0),
        wage = Needs.wage(),
        unpaid = record.unpaidSinceHour ~= nil or nil,
        veteran = Needs.isVeteran(record) or nil,
        kills = math.floor(tonumber(record.kills) or 0),
        order = NPCZ.Orders and NPCZ.Orders.get(record) or nil,
        zorder = NPCZ.Orders and NPCZ.Orders.get(record).zombies or nil,
        hp = Bodies.healthPct(record),
        x = record.x, y = record.y, z = record.z,
        food = math.floor(record.food or 0),
        water = math.floor(record.water or 0),
        supplies = {
            food = math.floor((record.supplies and record.supplies.food) or 0),
            water = math.floor((record.supplies and record.supplies.water) or 0),
        },
    }
end

-- --------------------------------------------------------------- roster

-- Who may watch an NPC from anywhere on the map (the NPCs panel). Staff see
-- everybody, whoever hired an NPC sees that NPC, and owner mods add their own
-- rule (a faction, a group): viewer(player, record) -> true.
local viewers = {}

function Server.addViewer(viewer)
    if type(viewer) ~= "function" then return false end
    viewers[#viewers + 1] = viewer
    return true
end

function Server.isStaff(player)
    if player == nil then return false end
    -- Single player: the local player is the admin.
    if not (isClient and isClient()) and not (isServer and isServer()) then return true end
    if NPCZ.invoke(player, "isAccessLevel", "admin") == true then return true end
    local level = string.lower(tostring(NPCZ.invoke(player, "getAccessLevel") or ""))
    return level == "admin" or level == "gm"
end

function Server.canView(player, record, staff)
    if player == nil or record == nil then return false end
    if staff == nil then staff = Server.isStaff(player) end
    if staff then return true end
    local user = NPCZ.usernameOf(player)
    if user and record.meta and tostring(record.meta.hiredBy or "") == user then return true end
    for index = 1, #viewers do
        local ok, allowed = pcall(viewers[index], player, record)
        if not ok then NPCZ.err("viewer", allowed) end
        if ok and allowed == true then return true end
    end
    return false
end

-- One answer per player every ROSTER_GAP_MS: the panel asks every few
-- seconds while it is open, and every living record is walked for it.
local rosterAt = {}
local ROSTER_GAP_MS = 2000

function Server.rosterTo(player)
    if player == nil then return end
    local user = NPCZ.usernameOf(player) or "?"
    local now = NPCZ.msNow()
    if now - (rosterAt[user] or -1e12) < ROSTER_GAP_MS and now >= (rosterAt[user] or 0) then return end
    rosterAt[user] = now

    local staff = Server.isStaff(player)
    local payload = {}
    for _, record in pairs(R.all()) do
        if record.state ~= NPCZ.STATE.DEAD and record.state ~= NPCZ.STATE.GONE
            and Server.canView(player, record, staff) then
            local row = summary(record)
            row.forecast = Needs.forecast(record)
            row.cap = NPCZ.SUPPLY_CAP
            payload[#payload + 1] = row
        end
    end
    toPlayer(player, "roster", { npcs = payload, staff = staff })
end

-- A summary as a string, keys sorted, so two equal summaries give the same
-- text. Built once per record per pass, never per player.
local function signature(value)
    local kind = type(value)
    if kind ~= "table" then return tostring(value) end
    local keys = {}
    for key in pairs(value) do keys[#keys + 1] = tostring(key) end
    table.sort(keys)
    local parts = {}
    for index = 1, #keys do
        local key = keys[index]
        local item = value[key]
        if item == nil then item = value[tonumber(key)] end
        parts[#parts + 1] = key .. "=" .. signature(item)
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

-- What each player holds: record id -> the signature of the summary last
-- sent them (sentKeys), how many (sentCount), and when anything last went
-- out (sentAt). A pass sends each player only what changed for THEM, as a
-- delta: { delta = true, npcs = { changed summaries }, gone = { ids } }.
-- The whole list goes out only to a newcomer or on the client's own request.
-- Nothing changed: nothing is sent -- but a player with people on the list
-- gets an empty delta every SYNC_KEEPALIVE_MS, inside the client's 30 s
-- patience (NPCZ_20_Client heartbeat), so it never has to ask. A player far
-- from everybody asks for itself now and then.
local sentKeys, sentCount, sentAt = {}, {}, {}
local SYNC_KEEPALIVE_MS = 25000

-- `force`: an explicit request from the client, always answered with the
-- whole list (an empty one too), so the client knows it is up to date.
-- `cache`: record id -> { s = summary, k = signature }, shared by one pass
-- over every player.
function Server.syncTo(player, force, cache)
    if player == nil then return end
    local px = NPCZ.invoke(player, "getX")
    local py = NPCZ.invoke(player, "getY")
    if px == nil or py == nil then return end

    local range = NPCZ.sandboxNumber("SyncRange", 20, 400, 90)
    local entries = {}
    for id, record in pairs(R.all()) do
        if record.state ~= NPCZ.STATE.DEAD and record.state ~= NPCZ.STATE.GONE then
            if NPCZ.distance2(px, py, record.x, record.y) <= range * range then
                local entry = cache and cache[id]
                if entry == nil then
                    local s = summary(record)
                    entry = { id = tostring(id), s = s, k = signature(s) }
                    if cache then cache[id] = entry end
                end
                entries[#entries + 1] = entry
            end
        end
    end

    local user = NPCZ.usernameOf(player) or "?"
    local now = NPCZ.msNow()
    local held = sentKeys[user]
    local keys = {}
    for index = 1, #entries do keys[entries[index].id] = entries[index].k end

    -- The whole list: first contact, or asked for.
    if force or held == nil then
        local payload = {}
        for index = 1, #entries do payload[index] = entries[index].s end
        sentKeys[user], sentCount[user], sentAt[user] = keys, #entries, now
        toPlayer(player, "sync", { npcs = payload })
        return
    end

    -- Otherwise only what changed for this player.
    local changed, gone = {}, {}
    for index = 1, #entries do
        local entry = entries[index]
        if held[entry.id] ~= entry.k then changed[#changed + 1] = entry.s end
    end
    for id in pairs(held) do
        if keys[id] == nil then gone[#gone + 1] = id end
    end
    local quiet = #changed == 0 and #gone == 0
    if quiet then
        -- Nobody near: nothing to keep alive. Somebody near: a heartbeat.
        if #entries == 0 then return end
        if now - (sentAt[user] or 0) < SYNC_KEEPALIVE_MS and now >= (sentAt[user] or 0) then return end
    end
    sentKeys[user], sentCount[user], sentAt[user] = keys, #entries, now
    toPlayer(player, "sync", { delta = true, npcs = changed, gone = gone })
end

-- Everybody, right now. Callers ask for it through Server.syncAll, which
-- only marks the state dirty: the tick sends at most every SYNC_GAP_MS, so a
-- burst of changes (a fight: hits, grudges, lines) goes out as one sync --
-- and then only to the players whose list actually changed.
local syncDirty = false
local SYNC_GAP_MS = 500
-- A body's ids became known: until the clients hear them they draw a walker
-- where the person stands, so this goes out between beats, at most this
-- often.
local syncUrgent = false
local URGENT_GAP_MS = 150

function Server.syncAllNow()
    syncDirty = false
    syncUrgent = false
    local cache = {}
    local players = NPCZ.players()
    for index = 1, #players do Server.syncTo(players[index], false, cache) end
end

-- Players who have nobody on their list yet: just joined (their position
-- may not be loaded when their first request arrives), or far from every
-- NPC until now. Looked at every tick, so an NPC is dressed as a person the
-- moment the player can see it -- not at the next 10-second pass. Cheap: a
-- player whose empty list is still empty is sent nothing.
function Server.syncNewcomers()
    local players = NPCZ.players()
    local online = {}
    local cache = nil
    for index = 1, #players do
        local user = NPCZ.usernameOf(players[index])
        if user then
            online[user] = true
            if sentKeys[user] == nil or (sentCount[user] or 0) == 0 then
                cache = cache or {}
                Server.syncTo(players[index], false, cache)
            end
        end
    end
    -- Whoever left is forgotten: coming back, they are a newcomer again and
    -- get their whole list at once.
    for user in pairs(sentKeys) do
        if not online[user] then sentKeys[user], sentCount[user], sentAt[user] = nil, nil, nil end
    end
end

function Server.syncAll()
    syncDirty = true
end

-- --------------------------------------------------------------- actions

-- handler(player, record, payload) -> ok, code
function Server.onAction(name, handler)
    if type(name) ~= "string" or type(handler) ~= "function" then return false end
    actions[name] = handler
    return true
end

-- Where the NPC really is: the body when it has one (it may be walking to its
-- next spot), else the record's spot.
function Server.npcPos(record)
    local zed = Bodies.of(record and record.id)
    if zed then
        local x, y = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
        if x and y then return x, y, NPCZ.invoke(zed, "getZ") or record.z or 0 end
    end
    return record.x, record.y, record.z or 0
end

function Server.distanceTo(player, record)
    local px, py, pz = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY"), NPCZ.invoke(player, "getZ") or 0
    if px == nil or py == nil then return 1e6, 99 end
    local x, y, z = Server.npcPos(record)
    return math.sqrt(NPCZ.distance2(px, py, x, y)), math.abs(pz - z)
end

local function playerNear(player, record)
    local distance, floors = Server.distanceTo(player, record)
    if floors > 1 then return false end
    return distance <= NPCZ.sandboxNumber("InteractRange", 1, 20, NPCZ.INTERACT_RANGE)
end
Server.playerNear = playerNear

-- ------------------------------------------------------------- inbound

local function handleSupply(player, args)
    local record = R.get(args.id)
    if record == nil then return Server.toast(player, "NPC nao encontrado.", 255, 120, 120) end
    if not playerNear(player, record) then
        return Server.toast(player, "Chegue mais perto de " .. tostring(record.name) .. ".", 255, 180, 120)
    end

    -- The client names the items (ids); the server finds them in ITS copy of
    -- the player's inventory, works out what they are worth and takes them
    -- out there, sending the removal to the owner (NPCZ_19_Inventory). It
    -- used to be the other way round -- the client removed them and sent
    -- only the amounts -- and in B42 multiplayer the server's copy of the
    -- player is the one saved: after a restart the food was back in the
    -- player's bag and in the NPC's pantry too.
    local user = NPCZ.usernameOf(player) or "?"
    local now = NPCZ.msNow()
    if (supplyGuard[user] or 0) > now then return end
    supplyGuard[user] = now + 1000

    local Inv = NPCZ.Inventory
    local ids = type(args.ids) == "table" and args.ids or nil
    if Inv == nil or ids == nil then return end

    -- Only what fits: an item that would not go into the pantry stays with
    -- the player.
    local pantry = record.supplies or {}
    local roomFood = math.min(20, math.max(0, NPCZ.SUPPLY_CAP - (pantry.food or 0)))
    local roomWater = math.min(20, math.max(0, NPCZ.SUPPLY_CAP - (pantry.water or 0)))
    local food, water = 0, 0
    for index = 1, math.min(#ids, 60) do
        local item, container = Inv.findPlayerItem(player, tonumber(ids[index]))
        if item and NPCZ.invoke(player, "isEquipped", item) ~= true then
            local asFood = NPCZ.Items.foodUnits(item)
            local asWater = asFood == 0 and NPCZ.Items.waterUnits(item) or 0
            if asFood > 0 and food + asFood <= roomFood then
                Inv.takeFromPlayer(container, item)
                food = food + asFood
            elseif asWater > 0 and water + asWater <= roomWater then
                Inv.takeFromPlayer(container, item)
                water = water + asWater
            end
        end
    end
    if food <= 0 and water <= 0 then
        return Server.toast(player, tostring(record.name) .. " nao tem espaco na despensa, ou voce nao tem comida nem agua.", 255, 180, 120)
    end
    NPCZ.log(user .. " abasteceu " .. record.id .. ": " .. food .. " comida, " .. water .. " agua")

    local tookFood, tookWater = Needs.supply(record, food, water)
    Bodies.restamp(record)
    if tookFood + tookWater > 0 then Server.say(record, "thanks_supply", true) end

    Server.toast(player, tostring(record.name) .. " recebeu " .. tostring(tookFood)
        .. " comida e " .. tostring(tookWater) .. " agua.", 150, 255, 150)
    Server.syncTo(player)
end

local function handleAction(player, args)
    local record = R.get(args.id)
    local name = NPCZ.trim(args.action, 40)
    if record == nil then
        toPlayer(player, "actionResult", { ok = false, action = name, code = "nao_encontrado" })
        return
    end
    if not playerNear(player, record) then
        toPlayer(player, "actionResult", { ok = false, action = name, id = record.id, code = "longe_demais" })
        return
    end

    local handler = actions[name]
    if handler == nil then
        toPlayer(player, "actionResult", { ok = false, action = name, id = record.id, code = "acao_desconhecida" })
        return
    end

    local ok, result, code = pcall(handler, player, record, args.payload or {})
    if not ok then
        NPCZ.err("acao:" .. name, result)
        toPlayer(player, "actionResult", { ok = false, action = name, id = record.id, code = "erro_interno" })
        return
    end
    toPlayer(player, "actionResult", {
        ok = result ~= false,
        action = name,
        id = record.id,
        code = code,
    })
end

local function onClientCommand(module, command, player, args)
    if module ~= NPCZ.MODULE then return end
    if not NPCZ.enabled() then return end
    args = type(args) == "table" and args or {}

    if command == "requestSync" then
        Server.syncTo(player, true)
        return
    end
    if command == "roster" then
        Server.rosterTo(player)
        return
    end
    if command == "supply" then
        handleSupply(player, args)
        return
    end
    if command == "action" then
        handleAction(player, args)
        return
    end
end

-- Single player has no wire: OnClientCommand never fires there, so the
-- client side calls this instead and the same handlers run.
function Server.dispatchLocal(command, args)
    local player = getSpecificPlayer and getSpecificPlayer(0)
    if player == nil then return end
    -- Through the event, so every handler that registered for
    -- OnClientCommand (this file, the admin file, a consumer mod) sees it
    -- exactly as it would on a real server.
    if triggerEvent then
        local ok = pcall(triggerEvent, "OnClientCommand", NPCZ.MODULE, command, player, args or {})
        if ok then return end
    end
    onClientCommand(NPCZ.MODULE, command, player, args or {})
end

-- ------------------------------------------------------------------ tick

local function tick()
    if not NPCZ.enabled() then return end
    local now = NPCZ.msNow()
    -- Every tick, so the real clock only ever moves by small steps.
    NPCZ.Store.advanceClock(now)
    -- Every tick too: a body the clients cannot identify yet
    -- (NPCZ_13_Bodies reads the ids every 100 ms).
    if Bodies.consumeNetChanged() then
        syncDirty = true
        syncUrgent = true
    end
    if syncUrgent and (now - lastSyncMs) >= URGENT_GAP_MS then
        lastSyncMs = now
        Server.syncAllNow()
    end
    if now - lastTickMs < NPCZ.TICK_MS then return end
    lastTickMs = now

    local changed = false
    for _, record in pairs(R.all()) do
        if Needs.tick(record) then
            changed = true
            Bodies.restamp(record)
        end
    end

    local ok, err = pcall(Bodies.stream)
    if not ok then NPCZ.err("stream", err) end

    -- The behaviour modules, once a second, each on its own: one failing
    -- must not stop the others or the streaming above.
    local modules = { { "combat", NPCZ.Combat }, { "wander", NPCZ.Wander }, { "talk", NPCZ.Talk } }
    for index = 1, #modules do
        local module = modules[index][2]
        if module and module.tick then
            local okTick, errTick = pcall(module.tick, now)
            if not okTick then NPCZ.err(modules[index][1], errTick) end
            if okTick and errTick == true then changed = true end
        end
    end

    -- A body whose network id just became known cannot be dressed by any
    -- client until they hear it: sync now rather than at the next beat.
    if Bodies.consumeNetChanged() then changed = true end

    if changed then syncDirty = true end
    if (syncDirty and (now - lastSyncMs) >= SYNC_GAP_MS) or (now - lastSyncMs) >= NPCZ.SYNC_MS then
        lastSyncMs = now
        Server.syncAllNow()
    else
        Server.syncNewcomers()
    end

    if (now - lastSweepMs) > 600000 then
        lastSweepMs = now
        R.sweep()
    end
end

-- A record that changed outside the tick (somebody was hired, somebody was
-- dismissed) should show up immediately.
-- A hire: whoever online may watch the new NPC is told to ask for the
-- roster now. Clients with nobody to watch stop polling (NPCZ_24_Roster)
-- and rely on this.
local function pingViewers(record)
    for _, player in ipairs(NPCZ.players()) do
        if Server.canView(player, record) then toPlayer(player, "rosterPing", {}) end
    end
end

R.listen(function(event, record)
    if event == "hired" then
        Bodies.spawn(record)
        pingViewers(record)
    elseif event == "dismissed" or event == "left" or event == "died" then
        Bodies.drop(record.id, event)
    elseif event == "state" then
        Bodies.restamp(record)
    end
    Server.syncAll()
end)

Events.OnTick.Add(tick)
Events.OnClientCommand.Add(onClientCommand)

-- Bodies belong to a running world, never to a save file.
Events.OnSave.Add(function() NPCZ.Store.flush() end)

if Events.OnServerStarted then
    Events.OnServerStarted.Add(function()
        NPCZ.Store.load()
        NPCZ.log("servidor pronto, versao " .. NPCZ.VERSION)
    end)
end
