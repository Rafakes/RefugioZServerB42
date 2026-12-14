-- NPCZ: bodies in and out of the world.
--
-- A record only wears a body while somebody is close enough to see it. The
-- server creates the body (so every client gets the same one), stamps it,
-- and takes it away again when the last player walks off. Nothing of value
-- lives on the body -- if the engine eats it, the next pass makes another.
--
--   NPCZ.Bodies.stream()   one pass: spawn what should exist, drop what should not
--   NPCZ.Bodies.of(id)     the live body for a record, if there is one
--   NPCZ.Bodies.drop(id)   take a body away now

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.Bodies = NPCZ.Bodies or {}

local Bodies = NPCZ.Bodies
local R = NPCZ.Registry
local Body = NPCZ.Body

-- record id -> IsoZombie
local live = {}
-- record id -> ms before which we do not try to spawn again
local retryAfter = {}
-- record id -> { oid = network id, pid = persistent outfit id }
local netIds = {}
-- Set when a body's ids became known or changed: the clients cannot dress
-- a body they cannot identify, so this is worth a sync right away.
local netChanged = false

function Bodies.consumeNetChanged()
    local changed = netChanged
    netChanged = false
    return changed
end

-- How a multiplayer client finds our body: the zombie's network id, which
-- the engine hands out a moment after the body is created (it reads -1 at
-- first), and the persistent outfit id as a fallback. Both go out with every
-- sync (NPCZ_14_Server summary).
local function readNetIds(zed)
    return NPCZ.onlineIdOf(zed), NPCZ.outfitIdOf(zed)
end

-- ---------------------------------------------------------------- ghosts
--
-- A body in ground that unloads (the last player died, logged off or
-- teleported away before the next streaming pass) is saved WITH the chunk,
-- as a zombie. In multiplayer our ModData stamp does not come back with it
-- when the chunk loads again: the old body walks in as a plain zombie --
-- in the NPC's clothes, with the NPC's loot list -- next to the fresh body
-- streaming made meanwhile. The sweep below cannot know it by the stamp.
--
-- What does come back is the persistent outfit id (the engine saves it to
-- rebuild the look). So every body made here is written down by that id,
-- with where it last stood, in the saved bucket: `ghosts`, outfit id ->
-- { id = record id, x, y, at = ms }. A zombie wearing one of those ids near
-- that spot, that is not a body in use, is a leftover and is taken away.
-- Two bodies of one outfit variant can share an id: at worst a stray walker
-- in the same clothes near an NPC's spot goes too.
local GHOST_KEEP_MS = 7 * 24 * 3600000    -- a copy saved in ground nobody visits
local GHOST_MAX = 600
local GHOST_NEAR = 40                     -- tiles from where the body last stood
local anyGhost = false

local function ghosts()
    local bucket = NPCZ.Store.get()
    if type(bucket.ghosts) ~= "table" then bucket.ghosts = {} end
    return bucket.ghosts
end

-- Write down (or move) a body of record `id`.
local function noteGhost(id, zed, pid)
    pid = pid or NPCZ.outfitIdOf(zed)
    if pid == nil or id == nil then return end
    local list = ghosts()
    local key = tostring(pid)
    local ghost = list[key]
    if ghost == nil then
        ghost = {}
        list[key] = ghost
    end
    ghost.id = tostring(id)
    ghost.at = NPCZ.msNow()
    ghost.corpse = nil
    local x, y = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
    if x and y then ghost.x, ghost.y = math.floor(x), math.floor(y) end
    anyGhost = true
end

-- The body died: its outfit id is a corpse's now. Anything wearing it later
-- is that corpse brought up again (dragged -- NPCZ.isDraggedCorpse -- on a
-- machine that did not pass the flag on), and it is left alone. The entry
-- outlives the corpse (GHOST_KEEP_MS against the sandbox's corpse removal).
local function noteCorpse(id, zed, pid)
    pid = pid or NPCZ.outfitIdOf(zed)
    if pid == nil then return end
    local list = ghosts()
    local key = tostring(pid)
    local ghost = list[key] or {}
    list[key] = ghost
    ghost.id = tostring(id)
    ghost.at = NPCZ.msNow()
    ghost.corpse = true
    anyGhost = true
end

local function corpsePid(zed)
    local pid = NPCZ.outfitIdOf(zed)
    local ghost = pid and ghosts()[tostring(pid)]
    return ghost ~= nil and ghost.corpse == true
end

-- Old entries go (and the oldest, past GHOST_MAX). Kahlua has no `next`:
-- anyGhost is kept by counting here.
local function pruneGhosts()
    local list = ghosts()
    local now = NPCZ.msNow()
    local kept = {}
    for key, ghost in pairs(list) do
        if type(ghost) ~= "table" or tonumber(ghost.at) == nil or now - ghost.at > GHOST_KEEP_MS then
            list[key] = nil
        else
            kept[#kept + 1] = { key = key, at = ghost.at }
        end
    end
    if #kept > GHOST_MAX then
        table.sort(kept, function(a, b) return a.at < b.at end)
        for index = 1, #kept - GHOST_MAX do list[kept[index].key] = nil end
    end
    anyGhost = #kept > 0
end

-- Read again until the network id is there, then kept current. Called for
-- every body of ours every LIVE_EVERY_MS (tendLive): the clients cannot tell
-- the person from a walker until they hear it, so it goes out at once
-- (netChanged -> NPCZ_14_Server tick).
local function refreshNetIds(id, zed)
    local oid, pid = readNetIds(zed)
    local ids = netIds[id] or {}
    if (oid and oid ~= ids.oid) or (pid and pid ~= ids.pid) then
        netChanged = true
    end
    if pid and pid ~= ids.pid then noteGhost(id, zed, pid) end
    ids.oid = oid or ids.oid
    ids.pid = pid or ids.pid
    netIds[id] = ids
end

function Bodies.netIdsOf(id)
    return netIds[tostring(id or "")]
end

function Bodies.of(id)
    if id == nil then return nil end
    local zed = live[tostring(id)]
    if zed == nil then return nil end
    if not Body.isAlive(zed) then return nil end
    return zed
end

function Bodies.count()
    local n = 0
    for _ in pairs(live) do n = n + 1 end
    return n
end

-- The engine's spawn takes a long argument list in B42 and a shorter one in
-- some builds; try the full form first and fall back rather than assuming.
local function createBody(record)
    if addZombiesInOutfit == nil then return nil, "sem_addZombiesInOutfit" end
    local x, y, z = math.floor(record.x), math.floor(record.y), math.floor(record.z or 0)
    if NPCZ.squareAt(x, y, z) == nil then return nil, "quadrado_nao_carregado" end

    local femaleChance = record.female and 100 or 0
    local outfit = record.outfit or ""
    local health = NPCZ.clamp(record.hp, 0.5, 100, 2.5)

    local attempts = {
        function()
            return addZombiesInOutfit(x, y, z, 1, outfit, femaleChance,
                false, false, false, false, false, false, health)
        end,
        function() return addZombiesInOutfit(x, y, z, 1, outfit, femaleChance) end,
        function() return addZombiesInOutfit(x, y, z, 1, outfit) end,
    }

    local produced = nil
    for index = 1, #attempts do
        local ok, result = pcall(attempts[index])
        if ok and result ~= nil then produced = result break end
    end
    if produced == nil then return nil, "spawn_recusado" end

    local zed = nil
    local size = NPCZ.invoke(produced, "size")
    if type(size) == "number" and size > 0 then
        zed = NPCZ.invoke(produced, "get", 0)
    elseif type(produced) == "table" then
        zed = produced[1]
    end
    if zed == nil then return nil, "corpo_vazio" end

    return zed
end

-- What they leave when they die: the weapon, a few rounds for it, and part
-- of the pantry as real food and water. Written into the body's
-- "spawn at death" list (the engine hands it to the corpse), so it is
-- rewritten whenever the pantry changes.
local LOOT_FOOD = "Base.TinnedBeans"
local LOOT_WATER = "Base.WaterBottle"

-- What the loot list was last written from, per record: rewriting it
-- makes new items, so it is only rewritten when this changes.
local lootSignature = {}

local function lootSignatureOf(record)
    local pantry = record.supplies or {}
    local inv = NPCZ.Inventory and NPCZ.Inventory.signature(record) or "0"
    return tostring(record.weapon) .. (record.gunEntry and "+" or "") .. "|" .. math.floor((pantry.food or 0) / 2)
        .. "|" .. math.floor((pantry.water or 0) / 2) .. "|" .. inv
end

-- Whom the sandbox option Invulnerable covers: the people at work (an
-- outpost's staff, a shopkeeper, an admin's guard, another mod's hire). Never
-- an event's bandit -- hunts and events are there to be killed -- and never a
-- story character, whose own "immortal" tick is what decides.
local function optionCovers(record)
    if record.meta and record.meta.bandit == true then return false end
    local owner = tostring(record.owner or "")
    local events = NPCZ.Events and NPCZ.Events.OWNER_PREFIX or "npcz:event:"
    local chars = NPCZ.Chars and NPCZ.Chars.OWNER_PREFIX or "npcz:char:"
    return string.sub(owner, 1, #events) ~= events and string.sub(owner, 1, #chars) ~= chars
end

-- Can players (and the engine) not harm this NPC? For one who cannot, the
-- loot list stays empty until the NPC really dies (`dying`, from
-- NPCZ.Combat.hurtNPC). A body the engine kills anyway (a stab, a run-over on
-- the ground) is not a death then (auditLive), and must not leave a copy of
-- everything they carry.
local function invulnerable(record)
    if record == nil then return false end
    if record.immortal == true then return true end
    return NPCZ.sandboxBool("Invulnerable", false) and optionCovers(record)
end
Bodies.invulnerable = invulnerable

-- Extra loot other modules put on the corpse (NPCZ.API.addDeathLoot):
-- provider(record, give) calls give(item) for every item it adds. Asked
-- every time the list is rewritten, so what it gives must come from the
-- record (or the module's own saved state), not be rolled anew each time.
local lootProviders = {}

function Bodies.addLootProvider(provider)
    if type(provider) ~= "function" then return false end
    lootProviders[#lootProviders + 1] = provider
    return true
end

function Bodies.refreshDeathLoot(record, zed, force, dying)
    zed = zed or Bodies.of(record and record.id)
    if zed == nil or record == nil then return false end
    local held = invulnerable(record) and not dying
    local signature = held and "invulneravel" or lootSignatureOf(record)
    if not force and lootSignature[record.id] == signature then return true end
    lootSignature[record.id] = signature
    if not NPCZ.call(zed, "clearItemsToSpawnAtDeath") then return false end
    if held then return true end
    local function add(fullType, count)
        for _ = 1, count do
            local item = NPCZ.Arms.makeItem(fullType)
            if item then NPCZ.call(zed, "addItemToSpawnAtDeath", item) end
        end
    end
    local profile = NPCZ.Arms.profile(record.weapon)
    -- The gun in hand: the very one a player gave (its wear, its rounds), or
    -- a fresh service weapon.
    -- A melee-only NPC never had a gun: none on the corpse either.
    local given = record.gunEntry and NPCZ.Items.restore(record.gunEntry)
    if given then
        NPCZ.call(zed, "addItemToSpawnAtDeath", given)
    elseif not record.meleeOnly then
        add(record.weapon or NPCZ.Arms.DEFAULT, 1)
    end
    -- With the ammo rule the rounds are the ones they carry (below); without
    -- it, a handful comes with the weapon as before.
    local Inv = NPCZ.Inventory
    if profile.ammo and not record.meleeOnly and not (Inv and Inv.usesAmmo()) then
        add(profile.ammo, 4 + NPCZ.rand(9))
    end
    local pantry = record.supplies or {}
    add(LOOT_FOOD, math.min(4, math.floor((pantry.food or 0) / 2)))
    add(LOOT_WATER, math.min(4, math.floor((pantry.water or 0) / 2)))
    -- Everything in the inventory, with its state.
    if Inv then
        for _, item in ipairs(Inv.deathItems(record)) do
            NPCZ.call(zed, "addItemToSpawnAtDeath", item)
        end
    end
    local function give(item)
        if item then NPCZ.call(zed, "addItemToSpawnAtDeath", item) end
    end
    for index = 1, #lootProviders do
        local ok, err = pcall(lootProviders[index], record, give)
        if not ok then NPCZ.err("lootProvider", err) end
    end
    return true
end

function Bodies.healthPct(record)
    local maxHp = tonumber(record and record.hpMax) or 3
    if maxHp <= 0 then return 100 end
    return math.floor(NPCZ.clamp((tonumber(record.hp) or maxHp) / maxHp * 100, 0, 100, 100))
end

function Bodies.spawn(record)
    if record == nil then return nil end
    if record.state == NPCZ.STATE.DEAD or record.state == NPCZ.STATE.GONE then return nil end
    if Bodies.of(record.id) ~= nil then return live[record.id] end

    local now = NPCZ.msNow()
    if (retryAfter[record.id] or 0) > now then return nil end

    local zed, why = createBody(record)
    if zed == nil then
        retryAfter[record.id] = now + NPCZ.SPAWN_RETRY_MS
        NPCZ.dbg("sem corpo para " .. record.id .. ": " .. tostring(why))
        return nil
    end

    -- The same clothes every time. An outfit name is a wardrobe, not a look:
    -- many (Trucker, AirportWorkerTarmac...) roll their pieces and colours
    -- afresh for every body, so a clerk showed up in new clothes each time
    -- the ground loaded. The first body's roll is kept as its persistent
    -- outfit id and every later body is dressed in that one (before the
    -- skin and hair: this clears them, Body.apply puts them back). The body
    -- goes to the clients after this tick, with the id they dress it from.
    local wantPid = tonumber(record.outfitPid)
    if wantPid == nil then
        record.outfitPid = NPCZ.outfitIdOf(zed)
    elseif NPCZ.outfitIdOf(zed) ~= wantPid then
        NPCZ.call(zed, "dressInPersistentOutfitID", wantPid)
    end

    Body.forget(zed)
    Body.stamp(zed, record)
    Body.apply(zed, NPCZ.readStamp(zed))
    -- The engine's health is only a buffer (see watchHealth); the NPC's own
    -- is record.hp.
    NPCZ.call(zed, "setHealth", NPCZ.BODY_HP)
    Body.keep(zed)
    Bodies.refreshDeathLoot(record, zed, true)

    live[record.id] = zed
    retryAfter[record.id] = nil
    local oid, pid = readNetIds(zed)
    netIds[record.id] = { oid = oid, pid = pid }
    noteGhost(record.id, zed, pid)
    -- The outfit id is known already, and clients can match on it alone
    -- while the network id is still missing (NPCZ.Client.stampFor).
    netChanged = true
    NPCZ.dbg("corpo online " .. record.id .. " em " .. record.x .. "," .. record.y
        .. " oid=" .. tostring(oid) .. " pid=" .. tostring(pid))
    return zed
end

function Bodies.drop(id, reason)
    local key = tostring(id or "")
    local zed = live[key]
    live[key] = nil
    netIds[key] = nil
    lootSignature[key] = nil
    if zed == nil then return false end
    -- Where it was last: if the ground unloaded first, the saved copy is here.
    noteGhost(key, zed)
    Body.forget(zed)
    -- Only a body still standing with our stamp is taken out. One the engine
    -- already removed is out of the world -- or, once the engine reused the
    -- object, somebody else's body (Body.isAlive): removing it would take a
    -- stranger, maybe another NPC, off the map.
    if Body.isAlive(zed) and NPCZ.idOf(zed) == key then
        NPCZ.call(zed, "removeFromWorld")
        NPCZ.call(zed, "removeFromSquare")
    end
    NPCZ.dbg("corpo offline " .. key .. " (" .. tostring(reason or "") .. ")")
    return true
end

function Bodies.dropAll(reason)
    for id in pairs(live) do Bodies.drop(id, reason) end
end

-- The body's health against NPCZ_00_Constants BODY_HP: whatever it lost
-- since it was last topped up is a hit (Combat.bodyHit decides whether it
-- counts), and it is topped up again. A body at 0 is one we killed.
-- A drop far bigger than any hit is a body that had not been topped up yet
-- (just spawned, the engine reset it): only topped up.
local MAX_ONE_HIT = 50

function Bodies.watchHealth(id, zed)
    local now = NPCZ.invoke(zed, "getHealth")
    if type(now) ~= "number" or now <= 0 then return end
    if now >= NPCZ.BODY_HP - 0.001 then return end
    NPCZ.call(zed, "setHealth", NPCZ.BODY_HP)
    local lost = NPCZ.BODY_HP - now
    if lost > MAX_ONE_HIT then return end
    local record = R.get(id)
    if record and NPCZ.Combat and NPCZ.Combat.bodyHit then
        local ok, err = pcall(NPCZ.Combat.bodyHit, record, zed, lost)
        if not ok then NPCZ.err("bodyHit", err) end
    end
end

-- A body we own that the engine killed is the NPC's death. This is the only
-- place that turns a corpse into a dead record, so a record cannot die twice.
local function auditLive()
    for id, zed in pairs(live) do
        local record = R.get(id)
        if record == nil then
            Bodies.drop(id, "sem registro")
        elseif not Body.isAlive(zed) then
            local dead = NPCZ.invoke(zed, "isDead") == true
            local pid = netIds[id] and netIds[id].pid
            live[id] = nil
            netIds[id] = nil
            Body.forget(zed)
            -- For the invulnerable, only NPCZ kills (record.hp at 0, from a
            -- bite): a body the engine killed with health left is not a death.
            local spared = dead and invulnerable(record) and (tonumber(record.hp) or 0) > 0
            if dead and not spared then
                noteCorpse(id, zed, pid)
                R.markDead(record, "morto no mundo")
            elseif spared then
                NPCZ.log(tostring(record.name) .. " (" .. id .. ") invulneravel morto pelo motor: corpo novo")
                retryAfter[id] = NPCZ.msNow() + 1000
            else
                -- Removed by the engine (chunk unloaded, population sweep).
                -- Not a death: the next pass will make another body. The
                -- chunk may have saved this one: it is a ghost now (above).
                noteGhost(id, zed)
                retryAfter[id] = NPCZ.msNow() + NPCZ.SPAWN_RETRY_MS
                NPCZ.log("corpo de " .. tostring(record.name) .. " (" .. id .. ") saiu do mundo pelo motor: corpo novo depois")
            end
        elseif NPCZ.idOf(zed) ~= id then
            -- The object is somebody else's now: the engine reused it for
            -- another zombie (Body.isAlive), and the stamp it carries -- none,
            -- or another record's -- says so. Kept here, two records owned
            -- one body: each restamp and each sync gave it the other's name
            -- and face, and every client saw the person change. Let go of it
            -- without touching it, and make a new body.
            live[id] = nil
            netIds[id] = nil
            lootSignature[id] = nil
            Body.forget(zed)
            retryAfter[id] = NPCZ.msNow() + NPCZ.SPAWN_RETRY_MS
            NPCZ.log("corpo de " .. tostring(record.name) .. " (" .. id .. ") foi reaproveitado pelo motor para outro zumbi: solto, corpo novo depois")
        else
            -- Where it stands, once a second: a saved copy is found near here.
            noteGhost(id, zed)
            -- Flags only. The server never moves a body: in multiplayer it
            -- does not drive zombies, and a position written here fights
            -- the client that does (NPCZ.Body.hold).
            Body.keep(zed)
            -- Health is watched every update (watchHealth, below); this is
            -- the fallback for a body the update did not reach.
            Bodies.watchHealth(id, zed)
            refreshNetIds(id, zed)
        end
    end
end

-- One streaming pass over every record. Cheap: a distance check per record
-- and, at most, one spawn or one removal each.
function Bodies.stream()
    auditLive()

    local spawnRange = NPCZ.sandboxNumber("SpawnRange", 5, 200, NPCZ.SPAWN_RANGE)
    local despawnRange = math.max(spawnRange + 4, NPCZ.sandboxNumber("DespawnRange", 6, 300, NPCZ.DESPAWN_RANGE))

    for id, record in pairs(R.all()) do
        local finished = record.state == NPCZ.STATE.DEAD or record.state == NPCZ.STATE.GONE
        local distance = NPCZ.nearestPlayerDistance(record.x, record.y, record.z)
        -- A body away from its spot (a long chase) is near whoever it went
        -- after: it is not taken away from under their nose.
        local zed = live[id]
        if zed and distance > spawnRange then
            local bx, by = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
            if bx and by then
                distance = math.min(distance, NPCZ.nearestPlayerDistance(bx, by, NPCZ.invoke(zed, "getZ") or record.z))
            end
        end
        if finished then
            if live[id] then Bodies.drop(id, "registro encerrado") end
        elseif distance <= spawnRange then
            if live[id] == nil then Bodies.spawn(record) end
        elseif distance > despawnRange then
            if live[id] then Bodies.drop(id, "ninguem por perto") end
        end
    end
end

-- Re-stamp a body after its record changed (a new state, a new label), so
-- clients repaint without waiting for a respawn.
function Bodies.restamp(record)
    local zed = Bodies.of(record and record.id)
    if zed == nil then return false end
    Body.stamp(zed, record)
    Body.apply(zed, NPCZ.readStamp(zed))
    Bodies.refreshDeathLoot(record, zed)
    return true
end

-- ------------------------------------------------------------- leftovers

-- Zombies are saved with their chunk. A body of ours that was in the world
-- when the server stopped comes back on the next start still carrying our
-- stamp -- but it is no longer the body its record uses (the live table is
-- empty after a restart, and streaming makes a fresh one). Left alone it is
-- a second copy of the same person, driven by nobody: the "survivor who
-- turned into a zombie". The one body a record owns is live[id]; any other
-- living body carrying our stamp is removed by the sweep below.
--
-- Nothing here hooks OnZombieUpdate: on a dedicated server that is one Lua
-- call per loaded zombie per frame -- thousands of walkers, tens of
-- thousands of calls a second, to find a handful of people. Our own bodies
-- are looked after from the tick instead (they are in `live`), and the
-- leftovers are swept every few seconds.
local leftoverLogged = {}

local LIVE_EVERY_MS = 100      -- our bodies: health read, flags kept
-- Leftovers. Short: a leftover walks about as a zombie carrying the NPC's
-- loot list, and whoever kills it first gets a copy of the loot.
local SWEEP_EVERY_MS = 3000
local GHOST_PRUNE_MS = 60000
local liveAt, sweepAt, pruneAt = 0, 0, 0
local stampOf, stampAt = {}, {}     -- id -> stamp read off the body, ms
local keepOpts = {}

-- Nobody near a body any more (a teleport, a log-off, a death): it goes at
-- once, not at the next streaming pass a second later -- the ground it
-- stands in may unload before that and keep it (see ghosts, above).
local AWAY_EVERY_MS = 250
local awayAt = 0

local function dropAbandoned(now)
    if now - awayAt < AWAY_EVERY_MS and now >= awayAt then return end
    awayAt = now
    local spawnRange = NPCZ.sandboxNumber("SpawnRange", 5, 200, NPCZ.SPAWN_RANGE)
    local despawnRange = math.max(spawnRange + 4, NPCZ.sandboxNumber("DespawnRange", 6, 300, NPCZ.DESPAWN_RANGE))
    local gone = nil
    for id, zed in pairs(live) do
        local record = R.get(id)
        local bx, by = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
        if record and bx and by then
            local z = NPCZ.invoke(zed, "getZ") or record.z
            if NPCZ.nearestPlayerDistance(bx, by, z) > despawnRange
                and NPCZ.nearestPlayerDistance(record.x, record.y, record.z) > despawnRange then
                gone = gone or {}
                gone[#gone + 1] = id
            end
        end
    end
    for _, id in ipairs(gone or {}) do Bodies.drop(id, "ninguem por perto") end
end

local function tendLive(now)
    dropAbandoned(now)
    for id, zed in pairs(live) do
        if Body.isAlive(zed) then
            -- Health first: a hit is read before anything tops the body up.
            Bodies.watchHealth(id, zed)
            -- Flags only: in multiplayer the server does not drive zombies.
            -- The stamp is read off the body once a second, not per pass.
            if stampOf[id] == nil or now - (stampAt[id] or 0) >= 1000 or now < (stampAt[id] or 0) then
                stampOf[id], stampAt[id] = NPCZ.readStamp(zed), now
            end
            keepOpts.stamp = stampOf[id]
            Body.keep(zed, keepOpts)
            refreshNetIds(id, zed)
        end
    end
end

local function sweepLeftovers()
    local cell = getCell and getCell()
    local list = cell and NPCZ.invoke(cell, "getZombieList")
    local count = list and (NPCZ.invoke(list, "size") or 0) or 0
    if count == 0 then return end
    -- The bodies in use, by object: nothing in here is ever a leftover.
    local inUse = {}
    for _, zed in pairs(live) do inUse[zed] = true end
    local known = anyGhost and ghosts() or nil
    local near2 = GHOST_NEAR * GHOST_NEAR
    local doomed = nil
    for index = 0, count - 1 do
        local zed = NPCZ.invoke(list, "get", index)
        if zed and not inUse[zed] then
            local id, how, ghostKey = nil, nil, nil
            -- Our stamp, when it came back (single player, a restart).
            -- Almost every walker has no ModData at all: out at once.
            local hasData = NPCZ.invoke(zed, "hasModData") ~= false
            if hasData then
                id = NPCZ.idOf(zed)
                if id then how = "marca" end
            end
            -- Otherwise the outfit id of a body we made, near where it last
            -- stood (a multiplayer chunk brings the body back unstamped).
            -- Cheapest first: one engine call per walker for the outfit id;
            -- only a walker wearing one of ours is asked more -- whether it
            -- is another mod's person (never touched; without ModData it
            -- cannot be), and where it stands.
            if id == nil and known then
                local pid = NPCZ.outfitIdOf(zed)
                local ghost = pid and known[tostring(pid)]
                if ghost and ghost.x and not (hasData and NPCZ.isPerson(zed)) then
                    local zx, zy = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
                    if zx and NPCZ.distance2(zx, zy, ghost.x, ghost.y) <= near2 then
                        id, how, ghostKey = ghost.id, "roupa", tostring(pid)
                    end
                end
            end
            -- A corpse stays a corpse -- dragged about too, when it walks the
            -- zombie list again for a while; only living leftovers go.
            if id and Body.isAlive(zed) and (NPCZ.invoke(zed, "getHealth") or 1) > 0
                and not NPCZ.isDraggedCorpse(zed) and not corpsePid(zed) then
                doomed = doomed or {}
                doomed[#doomed + 1] = { id = id, zed = zed, how = how, key = ghostKey }
            end
        end
    end
    -- Removed after the walk: taking a zombie out shifts the list.
    for _, entry in ipairs(doomed or {}) do
        local logKey = entry.id .. "|" .. entry.how
        if not leftoverLogged[logKey] then
            leftoverLogged[logKey] = true
            NPCZ.log("corpo antigo de " .. tostring(entry.id) .. " removido (sobra salva com o chao, achada pela "
                .. entry.how .. ")")
        end
        -- Its loot list goes first: if the removal does not take, killing it
        -- must not hand out a second copy of the NPC's things.
        NPCZ.call(entry.zed, "clearItemsToSpawnAtDeath")
        Body.forget(entry.zed)
        NPCZ.call(entry.zed, "removeFromWorld")
        NPCZ.call(entry.zed, "removeFromSquare")
        -- That saved copy is gone; the id is still watched while it is the
        -- body in use's.
        if entry.key and known then
            local ids = netIds[entry.id]
            if not (ids and tostring(ids.pid) == entry.key and live[entry.id]) then known[entry.key] = nil end
        end
    end
    -- Stamps of bodies that are gone.
    for id in pairs(stampOf) do
        if live[id] == nil then stampOf[id], stampAt[id] = nil, nil end
    end
end

Events.OnTick.Add(function()
    if not NPCZ.enabled() then return end
    local now = NPCZ.msNow()
    if now - liveAt >= LIVE_EVERY_MS or now < liveAt then
        liveAt = now
        local ok, err = pcall(tendLive, now)
        if not ok then NPCZ.err("tendLive", err) end
    end
    if now - sweepAt >= SWEEP_EVERY_MS or now < sweepAt then
        sweepAt = now
        local ok, err = pcall(sweepLeftovers)
        if not ok then NPCZ.err("sweepLeftovers", err) end
    end
    if now - pruneAt >= GHOST_PRUNE_MS or now < pruneAt then
        pruneAt = now
        local ok, err = pcall(pruneGhosts)
        if not ok then NPCZ.err("pruneGhosts", err) end
    end
end)
