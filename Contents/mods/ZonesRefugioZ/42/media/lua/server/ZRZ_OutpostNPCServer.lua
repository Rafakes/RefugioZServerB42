-- Zones Refugio Z: the outpost keeper, server half.
--
-- A faction that owns an outpost can pay rubies to post somebody at it. That
-- person is an NPCZ record; Zones only decides who may hire, what it costs,
-- and what the keeper is for:
--
--   * they are the shop front -- a visitor buys from THEM, not from the
--     ground (sandbox NPCRequiredForShop);
--   * they eat and drink, out of a pantry players fill (NPCZ);
--   * while they are fed and at their post they hold the place together,
--     restoring a little degradation every game hour;
--   * unpaid wages, or an empty pantry, and they walk off -- the faction
--     loses the hire fee and has to hire again.
--
-- Everything here is defensive about NPCZ: if that mod is not installed,
-- every path answers "no keeper" and the outposts work exactly as before.
--
-- A second, optional hire is the mercenary (kind = "merc"): no shop, no
-- restore, just a rifle defending the outpost's area whatever the
-- NPCDefendOutpost option says. Own wage (NPCMercUpkeepRubyPerDay) and own
-- re-hire cooldown.
--
-- The third is the clerk (kind = "clerk", Atendente): runs the shop counter
-- like the keeper (the shop is open while either can work), no restore, no
-- forced defense. Own wage (NPCClerkUpkeepRubyPerDay) and own cooldown.
--
-- Whoever hires picks the person's sex and, optionally, their name; the
-- owning faction can rename them later (NPCZ's panel, API.addViewer below).
--
-- Wire (module ZonesRefugioZOutpostNPC):
--   requestHireOutpostNPC     { outpostId, kind?, female?, name? }
--   requestDismissOutpostNPC  { outpostId, kind? }
--   requestOutpostNPCStatus   { outpostId, kind? }  -> outpostNPCStatus
--   requestSetOutpostNPCWalk  { outpostId, kind?, rect? }  where they walk,
--                             inside the outpost (no rect: the whole outpost)

if isClient() and not isServer() then return end

require "ZRZ_OutpostNPCShared"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostNPCServerLoaded then return end
ZRZ._outpostNPCServerLoaded = true

local N = ZRZ.Outposts.NPC
local MODULE = ZRZ.OUTPOSTS_NPC_MODULE

local book = nil          -- per-outpost bookkeeping, our own ModData bucket
local wired = false
local tellOwners          -- defined with the listeners below

-- --------------------------------------------------------------- helpers

-- The outpost server is a separate file that loads AFTER this one, so it is
-- never captured at load time -- always fetched when it is needed.
local function server()
    return ZRZ.Outposts and ZRZ.Outposts.Server or nil
end

local function api()
    if not N.available() then return nil end
    return NPCZ.API
end

local function ledger()
    if book ~= nil then return book end
    if ModData and ModData.getOrCreate then
        local ok, bucket = pcall(ModData.getOrCreate, ZRZ.OUTPOSTS_NPC_STORE_KEY)
        if ok and type(bucket) == "table" then
            if type(bucket.posts) ~= "table" then bucket.posts = {} end
            book = bucket
            return book
        end
    end
    book = { posts = {} }
    return book
end

local function postBook(outpostId, create)
    local posts = ledger().posts
    local key = tostring(outpostId or "?")
    if posts[key] == nil then
        if not create then return nil end
        posts[key] = { lastEndedAt = 0, unpaidDays = 0, lastUpkeepHour = ZRZ.getWorldAgeHours() }
    end
    return posts[key]
end

-- The walk area the owners drew for one kind (nil: the whole outpost). Kept
-- in the book, not on the NPC, so it outlives a dismissal and the next hire
-- of that kind walks the same ground.
local function drawnWalk(outpostId, kind)
    local entry = postBook(outpostId, false)
    local walk = entry and entry.walk
    return type(walk) == "table" and walk[N.normalizeKind(kind)] or nil
end

-- One way out to a player, multiplayer or not. In single player there is no
-- wire, so the same event is raised locally and the client half of this
-- feature handles it exactly as it would a real packet.
local function sendTo(player, command, payload)
    if player == nil then return end
    if sendServerCommand and isServer and isServer() then
        sendServerCommand(player, MODULE, command, payload or {})
        return
    end
    if triggerEvent then
        pcall(triggerEvent, "OnServerCommand", MODULE, command, payload or {})
    end
end

local function toast(player, text, r, g, b)
    sendTo(player, "outpostNPCMessage", { text = tostring(text), r = r, g = g, b = b })
end

local function definitionAndRuntime(outpostId)
    local S = server()
    if S == nil or not S.isReady() then return nil, nil end
    local definition = S.getDefinitions()[tostring(outpostId or "")]
    if definition == nil then return nil, nil end
    return definition, S.getRuntimeStates()[tostring(outpostId)]
end

local function factionOf(player)
    local faction = ZRZ.Outposts and ZRZ.Outposts.Faction or nil
    if faction == nil or faction.resolvePlayerFaction == nil then return nil end
    return faction.resolvePlayerFaction(player)
end

local function isStaff(player)
    if player == nil then return false end
    local ok, result = pcall(function()
        return player:isAccessLevel("admin") or player:isAccessLevel("gm")
    end)
    return ok and result == true
end

-- The sandbox option NPCDefendOutpost, on one keeper: the outpost's area
-- becomes the area they defend (walkers inside it are shot) and walkers
-- come for them. Off, both are cleared -- the option can be turned off and
-- the next start takes it back. Off, the outpost's area is also spared: with
-- NPCZ's own AttackZombies on, the keeper still leaves its walkers alone
-- (an older NPCZ without setSpared: skipped).
-- A mercenary always defends: that is the whole job.
function N.applyDefense(record, definition)
    local API = api()
    if API == nil or record == nil or definition == nil then return end
    if N.kindOf(record) == N.KIND_MERC or ZRZ.getOutpostNPCOptions().defendOutpost then
        API.setDefense(record.id, N.wanderFor(definition))
        API.setHunted(record.id, true)
        if API.setSpared then API.setSpared(record.id, nil) end
    else
        API.setDefense(record.id, nil)
        API.setHunted(record.id, false)
        if API.setSpared then API.setSpared(record.id, N.wanderFor(definition)) end
    end
end

function N.keeperOf(outpostId)
    local API = api()
    if API == nil then return nil end
    return API.firstForOwner(N.ownerKey(outpostId))
end

function N.mercOf(outpostId)
    local API = api()
    if API == nil then return nil end
    return API.firstForOwner(N.mercKey(outpostId))
end

function N.clerkOf(outpostId)
    local API = api()
    if API == nil then return nil end
    return API.firstForOwner(N.clerkKey(outpostId))
end

function N.hiredOf(outpostId, kind)
    if kind == N.KIND_MERC then return N.mercOf(outpostId) end
    if kind == N.KIND_CLERK then return N.clerkOf(outpostId) end
    return N.keeperOf(outpostId)
end

-- What each kind is called in messages, and the prefix of its audit lines.
local KIND_TEXT = {
    keeper = { who = "O encarregado", taken = "ja_contratado", none = "sem_npc", audit = "outpost_npc_",
        verb = " assumiu o posto " },
    merc = { who = "O mercenario", taken = "ja_tem_mercenario", none = "sem_mercenario", audit = "outpost_merc_",
        verb = " esta guardando o posto " },
    clerk = { who = "O atendente", taken = "ja_tem_atendente", none = "sem_atendente", audit = "outpost_clerk_",
        verb = " esta atendendo no posto " },
}

local function kindText(kind)
    return KIND_TEXT[N.normalizeKind(kind)]
end

-- The outpost's areas changed (an admin resized them): its people walk and
-- defend the new ground. A drawn walk area that no longer fits falls back to
-- the whole outpost (N.walkFor).
function N.refreshWalk(outpostId)
    local API = api()
    local S = server()
    if API == nil or S == nil or not S.isReady() then return end
    local definition = S.getDefinitions()[tostring(outpostId)]
    if definition == nil then return end
    for _, kind in ipairs(N.KINDS) do
        local record = N.hiredOf(outpostId, kind)
        if record then
            API.setWander(record.id, N.walkFor(definition, drawnWalk(outpostId, kind)))
            N.applyDefense(record, definition)
        end
    end
end

-- The book keeps one "last ended" stamp per kind, so losing the keeper does
-- not lock the mercenary slot and the other way around.
local function endedField(kind)
    if kind == N.KIND_MERC then return "mercEndedAt" end
    if kind == N.KIND_CLERK then return "clerkEndedAt" end
    return "lastEndedAt"
end

-- Can this outpost serve a customer through its keeper or its clerk right
-- now? Returns ok, code (the keeper's reason first). With NPCZ absent, or
-- the keeper feature switched off, this answers true: the outpost behaves
-- the way it always did.
function N.canServe(outpostId)
    local options = ZRZ.getOutpostNPCOptions()
    if not options.requiredForShop then return true, "nao_exigido" end
    local API = api()
    if API == nil then return true, "npcz_ausente" end
    local keeper = N.keeperOf(outpostId)
    local clerk = N.clerkOf(outpostId)
    if keeper == nil and clerk == nil then return false, "sem_npc" end
    local firstCode = nil
    for _, record in ipairs({ keeper or false, clerk or false }) do
        if record then
            local ok, code = API.canWork(record)
            if ok then return true, code end
            firstCode = firstCode or code
        end
    end
    return false, firstCode
end

-- The three-line hook the outpost server calls before it runs a command.
-- True means "swallow this one": the keeper cannot serve, and the player
-- has been told why. "counter" needs a keeper or clerk serving; the pump is
-- self-service and only refuses whoever is banned here.
local GATED_COMMANDS = {
    requestBuyOutpostListing = "counter",
    requestFuelPurchaseStart = "ban",
}

-- ------------------------------------------------------------------ bans

-- Two kinds of "not served here", per outpost and per player:
--   * hurting the keeper: banned for a number of GAME hours (saved);
--   * aiming at the keeper after two warnings: a short cool-off in REAL
--     minutes (not saved -- it is about the moment).
local aimBans = {}   -- "outpostId|user" -> real ms

local function bansOf(outpostId)
    local entry = postBook(outpostId, true)
    if type(entry.bans) ~= "table" then entry.bans = {} end
    return entry.bans
end

function N.ban(outpostId, user, gameHours, why)
    if outpostId == nil or user == nil or (tonumber(gameHours) or 0) <= 0 then return false end
    bansOf(outpostId)[tostring(user)] = ZRZ.getWorldAgeHours() + gameHours
    local S = server()
    if S and S.commit then
        S.commit("outpost_npc_ban", nil, tostring(outpostId), tostring(user) .. ":" .. tostring(why or ""))
    end
    return true
end

function N.unban(outpostId, user)
    bansOf(outpostId)[tostring(user or "")] = nil
    aimBans[tostring(outpostId) .. "|" .. tostring(user or "")] = nil
end

function N.isBanned(outpostId, user)
    if outpostId == nil or user == nil then return false end
    local bans = bansOf(outpostId)
    local untilHour = bans[tostring(user)]
    if untilHour ~= nil then
        if ZRZ.getWorldAgeHours() < untilHour then return true end
        bans[tostring(user)] = nil
    end
    local key = tostring(outpostId) .. "|" .. tostring(user)
    local untilMs = aimBans[key]
    if untilMs ~= nil then
        if (getTimestampMs and getTimestampMs() or 0) < untilMs then return true end
        aimBans[key] = nil
    end
    return false
end

local function usernameOf(player)
    if player == nil then return nil end
    local ok, name = pcall(function() return player:getUsername() end)
    if ok and name then return tostring(name) end
    return nil
end

local function onlinePlayerNamed(user)
    local players = getOnlinePlayers and getOnlinePlayers()
    if players == nil then return nil end
    for index = 0, players:size() - 1 do
        local player = players:get(index)
        if usernameOf(player) == user then return player end
    end
    return nil
end

function N.blocksCommand(player, command, args)
    local gate = GATED_COMMANDS[tostring(command or "")]
    if not gate then return false end
    local outpostId = args and args.outpostId
    if outpostId == nil then return false end

    -- Whoever hurt the keeper does not buy here, owner faction or not.
    if not isStaff(player) and N.isBanned(outpostId, usernameOf(player)) then
        toast(player, N.reasonText("banido"), 255, 140, 140)
        return true
    end
    if gate ~= "counter" then return false end

    -- The owning faction runs its own shop with or without a keeper; the
    -- gate is about visitors buying over the counter.
    local definition, runtime = definitionAndRuntime(outpostId)
    if definition == nil or runtime == nil then return false end
    local info = factionOf(player)
    if info and runtime.ownerFactionId and tostring(info.id) == tostring(runtime.ownerFactionId) then
        return false
    end
    if isStaff(player) then return false end

    local ok, code = N.canServe(outpostId)
    if ok then return false end
    toast(player, N.reasonText(code), 255, 180, 120)
    return true
end

-- ------------------------------------------------------------------ hire

local function hire(player, args)
    local API = api()
    if API == nil then return toast(player, N.reasonText("npcz_ausente"), 255, 140, 140) end

    local S = server()
    if S == nil or not S.isReady() then return end

    local kind = N.normalizeKind(args.kind)
    local isMerc = kind == N.KIND_MERC
    local isClerk = kind == N.KIND_CLERK
    local text = kindText(kind)
    local outpostId = tostring(args.outpostId or "")
    local definition, runtime = definitionAndRuntime(outpostId)
    if definition == nil or runtime == nil then
        return toast(player, "Posto nao encontrado.", 255, 140, 140)
    end

    -- The sex and the name the player picked (nil: rolled by NPCZ). A name
    -- that cleans down to nothing is refused before any ruby is spent.
    local female = nil
    if args.female == true or args.female == false then female = args.female end
    local name = nil
    if args.name ~= nil and tostring(args.name) ~= "" then
        name = NPCZ.Appearance and NPCZ.Appearance.cleanName(args.name) or ""
        if name == "" then return toast(player, "Nome invalido: use letras.", 255, 180, 120) end
    end

    local info = factionOf(player)
    local staff = isStaff(player)
    if info == nil and not staff then return toast(player, N.reasonText("sem_faccao"), 255, 180, 120) end
    if runtime.status ~= "owned" or runtime.ownerFactionId == nil then
        return toast(player, N.reasonText("posto_livre"), 255, 180, 120)
    end
    if not staff and tostring(info.id) ~= tostring(runtime.ownerFactionId) then
        return toast(player, N.reasonText("nao_e_dono"), 255, 180, 120)
    end
    if N.hiredOf(outpostId, kind) ~= nil then
        return toast(player, N.reasonText(text.taken), 255, 180, 120)
    end

    local options = ZRZ.getOutpostNPCOptions()
    local entry = postBook(outpostId, true)
    local cooldownMs = options.rehireCooldownRealHours * 3600000
    local now = getTimestampMs and getTimestampMs() or 0
    if not staff and (now - (tonumber(entry[endedField(kind)]) or 0)) < cooldownMs then
        return toast(player, N.reasonText("em_espera"), 255, 180, 120)
    end

    -- The keeper stands where the player is standing, which has to be
    -- inside this outpost.
    local x = math.floor(player:getX())
    local y = math.floor(player:getY())
    local z = math.floor(player:getZ())
    local here = ZRZ.findOutpostDefinitionAt(S.getDefinitions(), x, y, z)
    if here == nil or tostring(here.id) ~= outpostId then
        return toast(player, "Fique dentro do posto, onde a pessoa deve ficar.", 255, 180, 120)
    end

    local cost = N.costsOf(options, kind)
    local charged = 0
    if cost > 0 and not staff then
        local spent = S.spendFactionRuby and S.spendFactionRuby(runtime.ownerFactionId, cost, "npcHires")
        if not spent then return toast(player, N.reasonText("sem_ruby"), 255, 180, 120) end
        charged = cost
    end

    local role, weapon, label
    if isMerc then
        role, weapon = N.MERC_ROLE, N.MERC_WEAPON
        label = "Mercenario - " .. tostring(definition.name or "Posto")
    elseif isClerk then
        role, weapon = N.CLERK_ROLE, N.CLERK_WEAPON
        label = "Atendente - " .. tostring(definition.name or "Posto")
    else
        role, weapon = N.roleForType(definition.type), N.weaponForType(definition.type)
        label = tostring(definition.name or "Posto")
    end

    local record, err = API.hire({
        x = x, y = y, z = z,
        dir = "S",
        role = role,
        weapon = weapon,
        female = female,
        name = name,
        wander = N.walkFor(definition, drawnWalk(outpostId, kind)),
        owner = N.keyFor(outpostId, kind),
        label = label,
        meta = {
            outpostId = outpostId,
            kind = kind,
            squad = N.squadKey(outpostId),
            factionId = runtime.ownerFactionId,
            hiredBy = tostring(player:getUsername() or ""),
            -- the wage day runs on NPCZ's real clock (payWages)
            lastUpkeepClock = API.clockHours and API.clockHours() or ZRZ.getWorldAgeHours(),
            unpaidDays = 0,
        },
        -- A few days of supplies come with the hire, so nobody starves on
        -- the first night.
        food = 8,
        water = 8,
    })
    if record == nil then
        -- Nobody showed up, so nobody gets paid.
        if charged > 0 and S.awardFactionRuby then
            S.awardFactionRuby(runtime.ownerFactionId, charged)
            if S.broadcastFactionUpdate then S.broadcastFactionUpdate(runtime.ownerFactionId) end
        end
        return toast(player, "Nao foi possivel contratar: " .. tostring(err), 255, 140, 140)
    end

    entry.unpaidDays = 0
    entry.lastUpkeepHour = ZRZ.getWorldAgeHours()
    N.applyDefense(record, definition)

    if S.commit then
        S.commit(text.audit .. "hired", player, outpostId, record.name .. ":" .. tostring(charged))
    end
    if S.broadcastFactionUpdate and runtime.ownerFactionId then
        S.broadcastFactionUpdate(runtime.ownerFactionId)
    end
    toast(player, record.name .. text.verb .. tostring(definition.name) .. ".", 150, 255, 150)
end

local function dismiss(player, args)
    local API = api()
    if API == nil then return end
    local kind = N.normalizeKind(args.kind)
    local outpostId = tostring(args.outpostId or "")
    local _, runtime = definitionAndRuntime(outpostId)
    if runtime == nil then return end

    local info = factionOf(player)
    local staff = isStaff(player)
    if not staff then
        if info == nil then return toast(player, N.reasonText("sem_faccao"), 255, 180, 120) end
        if tostring(info.id) ~= tostring(runtime.ownerFactionId or "") then
            return toast(player, N.reasonText("nao_e_dono"), 255, 180, 120)
        end
    end

    local record = N.hiredOf(outpostId, kind)
    if record == nil then
        return toast(player, N.reasonText(kindText(kind).none), 255, 180, 120)
    end

    local name = record.name
    API.dismiss(record.id, "dispensado pela faccao")

    local S = server()
    if S and S.commit then
        S.commit(kindText(kind).audit .. "dismissed", player, outpostId, tostring(name))
    end
    toast(player, name .. " deixou o posto.", 220, 220, 220)
end

-- The owners draw where one of their people may walk, inside the outpost.
-- rect = nil gives them the whole outpost back.
local function setWalk(player, args)
    local API = api()
    if API == nil then return toast(player, N.reasonText("npcz_ausente"), 255, 140, 140) end
    local kind = N.normalizeKind(args.kind)
    local outpostId = tostring(args.outpostId or "")
    local definition, runtime = definitionAndRuntime(outpostId)
    if definition == nil or runtime == nil then return end

    if not isStaff(player) then
        local info = factionOf(player)
        if info == nil then return toast(player, N.reasonText("sem_faccao"), 255, 180, 120) end
        if tostring(info.id) ~= tostring(runtime.ownerFactionId or "") then
            return toast(player, N.reasonText("nao_e_dono"), 255, 180, 120)
        end
    end

    local rect = nil
    if args.rect ~= nil then
        local why
        rect, why = N.fitWalk(definition, args.rect)
        if rect == nil then return toast(player, N.reasonText(why), 255, 180, 120) end
    end

    local entry = postBook(outpostId, true)
    if type(entry.walk) ~= "table" then entry.walk = {} end
    entry.walk[kind] = rect

    local record = N.hiredOf(outpostId, kind)
    if record then API.setWander(record.id, N.walkFor(definition, rect)) end

    local S = server()
    if S and S.commit then
        S.commit("outpost_npc_walk", player, outpostId, kind .. ":" .. (rect
            and (rect.x1 .. "," .. rect.y1 .. "-" .. rect.x2 .. "," .. rect.y2) or "posto inteiro"))
    end
    local who = record and record.name or kindText(kind).who
    if rect then
        toast(player, who .. " vai andar numa area de " .. (rect.x2 - rect.x1 + 1) .. " x "
            .. (rect.y2 - rect.y1 + 1) .. ".", 150, 255, 150)
    else
        toast(player, who .. " volta a andar pelo posto inteiro.", 150, 255, 150)
    end
end

local function status(player, args)
    local outpostId = tostring(args.outpostId or "")
    local kind = N.normalizeKind(args.kind)
    local record = N.hiredOf(outpostId, kind)
    local payload = { outpostId = outpostId, kind = kind, hasKeeper = record ~= nil }
    if record ~= nil then
        local ok, code = NPCZ.API.canWork(record)
        payload.keeper = {
            id = record.id,
            name = record.name,
            state = record.state,
            food = math.floor(record.food or 0),
            water = math.floor(record.water or 0),
            supplies = {
                food = math.floor((record.supplies and record.supplies.food) or 0),
                water = math.floor((record.supplies and record.supplies.water) or 0),
            },
            canWork = ok == true,
            reason = code,
            unpaidDays = math.floor(tonumber(record.meta and record.meta.unpaidDays) or 0),
        }
    end
    sendTo(player, "outpostNPCStatus", payload)
end

-- ------------------------------------------------------------ the upkeep

local function quit(S, API, outpostId, record, kind, why)
    local name = record.name
    API.dismiss(record.id, why)
    local entry = postBook(outpostId, true)
    entry[endedField(kind)] = getTimestampMs and getTimestampMs() or 0
    if S.commit then
        S.commit(kindText(kind).audit .. "quit", nil, outpostId, tostring(name) .. ":" .. tostring(why))
    end
end

-- One day's pay per 24 REAL hours the server is up (NPCZ's clock, the one
-- their food runs on), out of the owner's ruby purse. Two days unpaid and
-- they walk. Somebody hired by a faction that no longer owns the outpost (it
-- was lost, abandoned or taken) walks at once: the new owner never agreed
-- to pay them. Returns true while the person is still here.
-- The day is kept in meta.lastUpkeepClock; a record from the game-clock
-- days (lastUpkeepHour only) starts its first real day now.
local function payWages(S, API, perDay, clock, outpostId, runtime, record, kind)
    record.meta = record.meta or {}
    local hiredFor = record.meta.factionId
    if runtime.ownerFactionId == nil
        or (hiredFor ~= nil and tostring(hiredFor) ~= tostring(runtime.ownerFactionId)) then
        quit(S, API, outpostId, record, kind, "posto perdido")
        return false
    end

    local last = tonumber(record.meta.lastUpkeepClock)
    if last == nil then
        record.meta.lastUpkeepClock = clock
        return true
    end
    local elapsed = clock - last
    -- A clock that went backwards (a restored save) would otherwise park the
    -- wage date in the future and nobody would ever be paid again.
    if elapsed < 0 then
        record.meta.lastUpkeepClock = clock
        elapsed = 0
    end
    if elapsed < 24 then return true end

    local days = math.floor(elapsed / 24)
    record.meta.lastUpkeepClock = last + days * 24
    local owed = perDay * days
    if owed <= 0 then return true end

    local paid = S.spendFactionRuby and S.spendFactionRuby(runtime.ownerFactionId, owed, "npcUpkeep")
    if paid then
        record.meta.unpaidDays = 0
        if S.broadcastFactionUpdate then S.broadcastFactionUpdate(runtime.ownerFactionId) end
        return true
    end
    record.meta.unpaidDays = (tonumber(record.meta.unpaidDays) or 0) + days
    if record.meta.unpaidDays >= 2 then
        quit(S, API, outpostId, record, kind, "salario")
        return false
    end
    return true
end

-- How often the keeper complains about running out of petrol or scrap.
local GEN_WARN_EVERY_HOURS = 6

-- Out of what the generator needs: say so, and tell the owners, at most once
-- every GEN_WARN_EVERY_HOURS game hours (kept in meta[field]).
local function warnShort(API, runtime, record, field, hours, lineKey, text)
    local last = tonumber(record.meta[field])
    if last ~= nil and hours >= last and hours - last < GEN_WARN_EVERY_HOURS then return end
    record.meta[field] = hours
    API.say(record.id, lineKey, true)
    tellOwners(runtime, text)
end

local function auditGenerator(tag, record, generator, extra)
    if ZRZ.auditGenerator then
        ZRZ.auditGenerator(tag, "npc=keeper:" .. tostring(record.name or record.id), generator, extra)
    end
end

-- The keeper looks after the linked generator with what the owners left in
-- the outpost depot (ZRZ_OutpostDepot.lua) first, then with what they handed
-- them (NPCZ inventory, the kinds ZRZ_OutpostNPCShared registers): below
-- NPCKeeperRefuelBelowPercent of fuel they fill it from the petrol they
-- carry, below NPCKeeperRepairBelowPercent of condition they put electronics
-- scrap into it (NPCKeeperRepairPerScrap each) until it is whole. Only while
-- the generator's ground is loaded -- nobody can touch it otherwise; one that
-- went dry is switched back on by the outpost tick (reconcile).
local function tendGenerator(S, API, outpostId, runtime, record, options, hours)
    if S.findLinkedGenerator == nil or API.drawFluid == nil then return end
    local generator, observed = S.findLinkedGenerator(runtime)
    if not observed or generator == nil then return end
    local name = tostring(record.name or "O encarregado")

    local okFuel, fuel = pcall(function() return generator:getFuel() end)
    local okMax, maxFuel = pcall(function() return generator:getMaxFuel() end)
    fuel, maxFuel = tonumber(fuel) or 0, tonumber(maxFuel) or 0
    if okFuel and okMax and maxFuel > 0 and fuel < maxFuel * options.refuelBelowPercent / 100 then
        local Depot = ZRZ.Outposts.Depot
        local fromDepot = Depot and Depot.drawFuel(runtime, maxFuel - fuel) or 0
        local poured = fromDepot
        if maxFuel - fuel - poured > 0.001 then
            poured = poured + (tonumber(API.drawFluid(record.id, N.GENERATOR_FLUID, maxFuel - fuel - poured)) or 0)
        end
        if fromDepot > 0 then S.commit("depot_npc_fuel", nil, tostring(outpostId), string.format("%.2f", fromDepot)) end
        if poured > 0 then
            pcall(function()
                generator:setFuel(fuel + poured)
                generator:sync()
            end)
            record.meta.genFuelWarnHour = nil
            API.say(record.id, "gen_refuel", true)
            tellOwners(runtime, name .. " abasteceu o gerador do posto (+" .. string.format("%.1f", poured) .. " L).")
            auditGenerator("NPC_REFUELED", record, generator, "litres=" .. string.format("%.2f", poured))
        else
            warnShort(API, runtime, record, "genFuelWarnHour", hours, "gen_no_fuel",
                name .. " esta sem gasolina para o gerador do posto ("
                    .. math.floor(fuel / maxFuel * 100) .. "% de combustivel).")
        end
    end

    local okCond, condition = pcall(function() return generator:getCondition() end)
    condition = tonumber(condition) or 0
    if okCond and condition < options.repairBelowPercent then
        local before, used, fromDepot = condition, 0, 0
        local Depot = ZRZ.Outposts.Depot
        while condition < 100 do
            if Depot and Depot.usePart(runtime) then
                fromDepot = fromDepot + 1
            elseif not API.useCarried(record.id, N.GENERATOR_PART) then
                break
            end
            condition = math.min(100, condition + options.repairPerScrap)
            used = used + 1
        end
        if fromDepot > 0 then S.commit("depot_npc_parts", nil, tostring(outpostId), tostring(fromDepot)) end
        if used > 0 then
            pcall(function()
                generator:setCondition(math.floor(condition))
                generator:sync()
            end)
            record.meta.genPartsWarnHour = nil
            API.say(record.id, "gen_repair", true)
            tellOwners(runtime, name .. " consertou o gerador do posto (" .. math.floor(before) .. "% -> "
                .. math.floor(condition) .. "%, " .. used .. " sucata(s) eletronica(s)).")
            auditGenerator("NPC_REPAIRED", record, generator, "scrap=" .. used)
        else
            warnShort(API, runtime, record, "genPartsWarnHour", hours, "gen_no_parts",
                name .. " precisa de sucata eletronica para consertar o gerador do posto ("
                    .. math.floor(condition) .. "% de condicao).")
        end
    end
end

-- Wages per real day (NPCZ clock), and the keeper's steadying hand per game
-- hour.
local function upkeepTick()
    local API = api()
    if API == nil then return end
    local S = server()
    if S == nil or not S.isReady() then return end

    local options = ZRZ.getOutpostNPCOptions()
    local hours = ZRZ.getWorldAgeHours()
    -- An NPCZ without the clock: wages stay on game days, as before.
    local clock = API.clockHours and API.clockHours() or hours
    local runtimes = S.getRuntimeStates()

    for outpostId, runtime in pairs(runtimes) do
        -- The mercenary: wages only.
        local merc = N.mercOf(outpostId)
        if merc ~= nil then
            payWages(S, API, options.mercUpkeepRubyPerDay, clock, outpostId, runtime, merc, N.KIND_MERC)
        end
        -- The clerk: wages only too.
        local clerk = N.clerkOf(outpostId)
        if clerk ~= nil then
            payWages(S, API, options.clerkUpkeepRubyPerDay, clock, outpostId, runtime, clerk, N.KIND_CLERK)
        end

        local record = N.keeperOf(outpostId)
        if record ~= nil and payWages(S, API, options.upkeepRubyPerDay, clock, outpostId, runtime, record, N.KIND_KEEPER) then
            -- A keeper at their post holds the place together. This is a
            -- restore, not a change to the decay rate: the outpost tick
            -- keeps owning the rate, and this puts a little back.
            --
            -- It runs on its OWN clock (lastRestoreHour), not on the wage
            -- clock: the wage clock only moves once every 24 game hours, so
            -- reading it here would have handed out the same restore again
            -- every minute until it rolled over.
            if options.guardsAgainstDecay and runtime.degradationMax and API.canWork(record) then
                local lastRestore = tonumber(record.meta.lastRestoreHour) or hours
                local sinceRestore = hours - lastRestore
                -- A save loaded backwards, or a long gap with nobody
                -- online: re-anchor instead of refilling the whole bar.
                if sinceRestore < 0 or sinceRestore > 24 then sinceRestore = 0 end
                if sinceRestore > 0 then
                    local restore = tonumber(ZRZ.getSandboxOption("ZonesRefugioZOutposts", "NPCKeeperRestorePerGameHour"))
                    restore = tonumber(ZRZ.clamp(restore, 0, 100, 0.5)) or 0.5
                    local gained = restore * sinceRestore
                    if gained > 0 then
                        runtime.degradationCurrent = math.min(runtime.degradationMax,
                            (tonumber(runtime.degradationCurrent) or 0) + gained)
                    end
                end
                record.meta.lastRestoreHour = hours
            else
                record.meta.lastRestoreHour = hours
            end
            if options.generatorService and API.canWork(record) then
                tendGenerator(S, API, outpostId, runtime, record, options, hours)
            end
        end
    end
end

-- ------------------------------------------------------------- listeners

-- Tell the owning faction's members who are online.
function tellOwners(runtime, text)
    if runtime == nil or runtime.ownerFactionId == nil then return end
    local players = getOnlinePlayers and getOnlinePlayers()
    if players == nil then return end
    for index = 0, players:size() - 1 do
        local player = players:get(index)
        local info = factionOf(player)
        if info and tostring(info.id) == tostring(runtime.ownerFactionId) then
            toast(player, text, 255, 170, 120)
        end
    end
end

local function onNPCEvent(event, record, detail)
    if record == nil or record.owner == nil then return end
    if string.find(tostring(record.owner), "^zrz:outpost:") == nil then return end
    local outpostId = record.meta and record.meta.outpostId
    if outpostId == nil then return end
    detail = type(detail) == "table" and detail or {}

    -- The keeper was hurt: whoever did it is banned from this outpost's
    -- shop, and the faction that owns it hears about it.
    if event == "attacked" and detail.user then
        if detail.first then
            local options = ZRZ.getOutpostNPCOptions()
            local definition, runtime = definitionAndRuntime(outpostId)
            N.ban(outpostId, detail.user, options.aggressorBanGameHours, "agrediu " .. tostring(record.name))
            tellOwners(runtime, tostring(detail.user) .. " atacou " .. tostring(record.name)
                .. " no posto " .. tostring(definition and definition.name or outpostId) .. ".")
        end
        return
    end

    -- Three warnings for aiming at the keeper: the shop closes to that
    -- player for a few minutes.
    if event == "aimedAt" and detail.user and (tonumber(detail.count) or 0) >= 3 then
        local options = ZRZ.getOutpostNPCOptions()
        if options.aimBanMinutes > 0 then
            local key = tostring(outpostId) .. "|" .. tostring(detail.user)
            local now = getTimestampMs and getTimestampMs() or 0
            if (aimBans[key] or 0) < now then
                aimBans[key] = now + options.aimBanMinutes * 60000
                local target = onlinePlayerNamed(detail.user)
                if target then
                    toast(target, "A loja deste posto fechou para voce por "
                        .. tostring(options.aimBanMinutes) .. " minutos.", 255, 140, 140)
                end
            end
        end
        return
    end

    if event == "died" or event == "left" or event == "dismissed" then
        local kind = N.kindOf(record)
        local entry = postBook(outpostId, true)
        entry[endedField(kind)] = getTimestampMs and getTimestampMs() or 0
        local S = server()
        if S and S.commit then
            S.commit(kindText(kind).audit .. tostring(event), nil, tostring(outpostId), tostring(record.name))
        end
        if event == "died" then
            local definition, runtime = definitionAndRuntime(outpostId)
            tellOwners(runtime, tostring(record.name) .. " morreu no posto "
                .. tostring(definition and definition.name or outpostId) .. ".")
        end
    end
end

-- ------------------------------------------------------------- status talk

-- Every couple of minutes, with somebody close enough to hear, the keeper
-- says what is wrong with the post: the generator, walkers about, or the
-- place falling apart. Nothing is said when all is well.
local STATUS_EVERY_MS = 120000
local STATUS_HEAR_RANGE = 10
local lastStatusAt = {}

local function someoneNear(x, y, range)
    range = range or STATUS_HEAR_RANGE
    local players = getOnlinePlayers and getOnlinePlayers()
    if players == nil then return false end
    for index = 0, players:size() - 1 do
        local player = players:get(index)
        local ok, px, py = pcall(function() return player:getX(), player:getY() end)
        if ok and px then
            local dx, dy = px - x, py - y
            if dx * dx + dy * dy <= range * range then return true end
        end
    end
    return false
end

local function statusLineFor(runtime)
    if runtime.lastSeenGeneratorState and runtime.lastSeenGeneratorState ~= "active" then
        return "post_generator"
    end
    if runtime.hasZombiesNearby == true then return "post_zombies" end
    local maxDecay = tonumber(runtime.degradationMax) or 0
    if maxDecay > 0 and (tonumber(runtime.degradationCurrent) or 0) / maxDecay < 0.3 then
        return "post_repair"
    end
    return nil
end

-- ------------------------------------------------------------- shop talk
--
-- The counter sells out loud: whoever serves it (the clerk first, else the
-- keeper) now and then calls out one of the shop's real offers -- the item
-- and its price, straight off the listings -- or, with nothing listed,
-- invites people in. The same lines greet visitors who walk up or strike
-- up a conversation, and a sale gets a thank-you.
local ADVERT_EVERY_MS = 90000
local ADVERT_HEAR_RANGE = 14
local lastAdvertAt = {}

-- One offer on the shelf, picked at random: { item = full type, price }.
local function dealFor(outpostId)
    local S = server()
    local runtime = S and S.isReady() and S.getRuntimeStates()[tostring(outpostId)] or nil
    local listings = runtime and runtime.shop and runtime.shop.listings
    if type(listings) ~= "table" then return nil end
    local offers = {}
    for _, listing in ipairs(listings) do
        local amount = math.floor(tonumber(listing.amount) or 0)
        local price = math.floor(tonumber(listing.unitPrice) or 0)
        if amount > 0 and price > 0 and listing.itemId then
            offers[#offers + 1] = { item = tostring(listing.itemId), price = price }
        end
    end
    if #offers == 0 then return nil end
    return offers[ZombRand(#offers) + 1]
end

-- Who serves the counter right now: the clerk, else the keeper, able to work.
local function counterOf(outpostId)
    local API = api()
    if API == nil then return nil end
    for _, record in ipairs({ N.clerkOf(outpostId) or false, N.keeperOf(outpostId) or false }) do
        if record and API.bodyOf(record.id) and API.canWork(record) then return record end
    end
    return nil
end

-- The sales pitch: an offer when there is one, an invitation otherwise.
-- The clerk has lines of their own; the keeper keeps it shorter.
local function pitchFor(record, outpostId)
    local clerk = N.kindOf(record) == N.KIND_CLERK
    local deal = dealFor(outpostId)
    if deal then return clerk and "clerk_deal" or "post_deal", deal end
    return clerk and "clerk_pitch" or "post_open", nil
end

function N.onPurchase(player, outpostId)
    local API = api()
    local record = API and counterOf(outpostId)
    if record == nil then return end
    API.say(record.id, N.kindOf(record) == N.KIND_CLERK and "clerk_thanks" or "post_thanks", true)
end

local function statusTalk()
    local API = api()
    local S = server()
    if API == nil or S == nil or not S.isReady() then return end
    local now = getTimestampMs and getTimestampMs() or 0
    for outpostId, runtime in pairs(S.getRuntimeStates()) do
        -- The keeper speaks for the post; with none, the clerk does.
        local record = N.keeperOf(outpostId) or N.clerkOf(outpostId)
        local key = nil
        if record and API.bodyOf(record.id) and now - (lastStatusAt[outpostId] or 0) >= STATUS_EVERY_MS then
            local x, y = API.position(record.id)
            key = x and someoneNear(x, y) and statusLineFor(runtime) or nil
            if key then
                lastStatusAt[outpostId] = now
                API.say(record.id, key)
            end
        end
        -- All well: the counter calls out its offers to whoever is around.
        local seller = key == nil and now - (lastAdvertAt[outpostId] or 0) >= ADVERT_EVERY_MS
            and counterOf(outpostId) or nil
        if seller then
            local x, y = API.position(seller.id)
            if x and someoneNear(x, y, ADVERT_HEAR_RANGE) then
                lastAdvertAt[outpostId] = now
                local line, vars = pitchFor(seller, outpostId)
                API.say(seller.id, line, false, vars)
            end
        end
    end
end

-- --------------------------------------------------------------- wiring

local function onClientCommand(module, command, player, args)
    if module ~= MODULE then return end
    args = type(args) == "table" and args or {}

    if command == "requestHireOutpostNPC" then
        local ok, err = pcall(hire, player, args)
        if not ok then ZRZ.log("ERROR", "outpost NPC hire: " .. tostring(err)) end
        return
    end
    if command == "requestDismissOutpostNPC" then
        local ok, err = pcall(dismiss, player, args)
        if not ok then ZRZ.log("ERROR", "outpost NPC dismiss: " .. tostring(err)) end
        return
    end
    if command == "requestOutpostNPCStatus" then
        pcall(status, player, args)
        return
    end
    if command == "requestSetOutpostNPCWalk" then
        local ok, err = pcall(setWalk, player, args)
        if not ok then ZRZ.log("ERROR", "outpost NPC walk: " .. tostring(err)) end
        return
    end
end

-- NPCZ may load after Zones, so everything that talks to it is wired once
-- the world is up rather than at file load.
local function wire()
    if wired then return end
    local API = api()
    if API == nil then return end
    wired = true

    ledger()

    -- The shop action: the client asks the keeper to open the store, the
    -- server says whether they will.
    N.defineLines()

    API.onAction("outpostShop", function(player, record)
        local outpostId = record.meta and record.meta.outpostId
        if outpostId == nil then return false, "sem_posto" end
        if N.kindOf(record) == N.KIND_MERC then return false, "mercenario" end
        if not isStaff(player) and N.isBanned(outpostId, usernameOf(player)) then
            API.say(record.id, "post_banned", true)
            return false, "banido"
        end
        local ok, code = API.canWork(record)
        if not ok then
            API.say(record.id, "post_closed", true)
            return false, code
        end
        return true, tostring(outpostId)
    end)

    -- What the outpost's people say to whoever walks up or talks to them:
    -- banned, closed, or open for business -- the clerk nearly always with
    -- a pitch or one of the shop's real offers, the keeper now and then
    -- (NPCZ's own hello and small talk the rest of the time).
    API.addGreeter(function(record, player)
        if record.owner == nil or string.find(tostring(record.owner), "^zrz:outpost:") == nil then return nil end
        local outpostId = record.meta and record.meta.outpostId
        local kind = N.kindOf(record)
        if kind == N.KIND_MERC then
            if not API.canWork(record) then return "merc_hungry" end
            if ZombRand(2) == 0 then return "merc_greet" end
            return nil
        end
        if N.isBanned(outpostId, usernameOf(player)) then return "post_banned" end
        if not API.canWork(record) then return "post_closed" end
        if kind == N.KIND_CLERK then
            local roll = ZombRand(4)
            if roll == 0 then return "clerk_greet" end
            if roll <= 2 then return pitchFor(record, outpostId) end
            return nil
        end
        local roll = ZombRand(4)
        if roll == 0 then return "post_open" end
        if roll == 1 then return pitchFor(record, outpostId) end
        return nil
    end)

    API.listen(onNPCEvent)

    -- The NPCs panel: members of the faction that holds the outpost watch
    -- its keeper and mercenary from anywhere (older NPCZ without the panel:
    -- skipped).
    if API.addViewer then
        API.addViewer(function(player, record)
            local meta = record and record.meta
            if meta == nil or meta.outpostId == nil then return false end
            local info = factionOf(player)
            if info == nil or info.id == nil then return false end
            local S = server()
            local runtime = S and S.isReady() and S.getRuntimeStates()[tostring(meta.outpostId)] or nil
            local holder = runtime and runtime.ownerFactionId or meta.factionId
            return holder ~= nil and tostring(holder) == tostring(info.id)
        end)
    end

    -- Keepers hired before weapons and walking existed get both now.
    local S = server()
    local runtimes = S and S.isReady() and S.getRuntimeStates() or {}
    for outpostId, _ in pairs(runtimes) do
        local record = N.keeperOf(outpostId)
        local definition = S.getDefinitions()[tostring(outpostId)]
        -- People hired before squads existed join their outpost's.
        -- (Two plain checks: a list with a nil keeper would stop ipairs
        -- before the mercenary.)
        local function joinSquad(person)
            if person and (person.meta == nil or person.meta.squad == nil) and API.setMeta then
                API.setMeta(person.id, { squad = N.squadKey(outpostId) })
            end
        end
        joinSquad(record)
        joinSquad(N.mercOf(outpostId))
        joinSquad(N.clerkOf(outpostId))
        if record and definition then
            API.setWander(record.id, N.walkFor(definition, drawnWalk(outpostId, N.KIND_KEEPER)))
            -- Only the service weapon follows the outpost type: a gun the
            -- owners handed over (NPCZ inventory) stays in the hand.
            local wanted = N.weaponForType(definition.type)
            local given = API.hasGivenGun and API.hasGivenGun(record.id)
            if record.weapon ~= wanted and not given then API.setWeapon(record.id, wanted) end
            N.applyDefense(record, definition)
        end
        for _, kind in ipairs({ N.KIND_MERC, N.KIND_CLERK }) do
            local other = N.hiredOf(outpostId, kind)
            if other and definition then
                API.setWander(other.id, N.walkFor(definition, drawnWalk(outpostId, kind)))
                N.applyDefense(other, definition)
            end
        end
    end
    ZRZ.log("INFO", "Outpost NPC: NPCZ " .. tostring(API.version()) .. " conectado.")
end

Events.OnClientCommand.Add(onClientCommand)
Events.OnInitGlobalModData.Add(function() ledger() end)
Events.EveryOneMinute.Add(function()
    wire()
    local ok, err = pcall(upkeepTick)
    if not ok then ZRZ.log("ERROR", "outpost NPC upkeep: " .. tostring(err)) end
    local okTalk, errTalk = pcall(statusTalk)
    if not okTalk then ZRZ.log("ERROR", "outpost NPC status: " .. tostring(errTalk)) end
end)
if Events.OnServerStarted then Events.OnServerStarted.Add(wire) end
Events.OnGameStart.Add(wire)
