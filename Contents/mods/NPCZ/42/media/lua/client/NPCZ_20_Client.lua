-- NPCZ, client: keeping the people looking like people, and knowing who
-- is standing in front of you.
--
-- Three jobs:
--   1. every body carrying our stamp is dressed as a person on THIS machine
--      (skin and hair are not replicated, so each client does it itself);
--   2. the server's snapshot of nearby NPCs is cached for the menus;
--   3. names float over their heads and the server's toasts get drawn.
--
-- In single player there is no wire, so requests are handed straight to the
-- server side, which is loaded in the same process.

if isServer() and not isClient() then return end

NPCZ = NPCZ or {}
NPCZ.Client = NPCZ.Client or {}

local C = NPCZ.Client
local Body = NPCZ.Body

-- id -> summary, as last sent by the server
local known = {}
local knownAt = 0
-- How many entries `known` has. Kept by hand: Project Zomboid's Kahlua has
-- no `next`, so "is this table empty" cannot be asked of the table itself.
local knownCount = 0
-- network id / outfit id -> summary, rebuilt with every sync. This is how a
-- multiplayer client tells which zombie is which person: the ModData the
-- server stamps on the body does not reliably arrive here.
local byOid, byPid = {}, {}
local resultHandlers = {}
local commandHandlers = {}
local toasts = {}

-- Bodies of ours on this machine, refreshed a few times a second instead of
-- once per draw call.
local bodyList, bodyListAt = {}, -1e12

-- zombie -> { at, stamp }: "is it one of ours" answered a moment ago
-- (identify, below). Dropped with every sync, so a body the server just
-- named is dressed on the next frame, not after the cache runs out.
local identity = {}
local identityResetAt = 0

-- ------------------------------------------------------------- outbound

function C.send(command, args)
    if isClient and isClient() and sendClientCommand then
        sendClientCommand(NPCZ.MODULE, command, args or {})
        return
    end
    -- Single player.
    if NPCZ.Server and NPCZ.Server.dispatchLocal then
        NPCZ.Server.dispatchLocal(command, args or {})
    end
end

function C.requestSync()
    C.send("requestSync", {})
end

-- Ask the server to do something with an NPC. `name` is an action a
-- consumer mod registered with NPCZ.API.onAction.
function C.action(id, name, payload)
    C.send("action", { id = id, action = name, payload = payload or {} })
end

-- A yes/no question before something that cannot be undone. onYes() runs
-- only on "Sim".
function C.confirm(text, onYes)
    if ISModalDialog == nil then pcall(require, "ISUI/ISModalDialog") end
    if ISModalDialog == nil then return end
    local w, h = 440, 160
    local x = math.floor((getCore():getScreenWidth() - w) / 2)
    local y = math.floor((getCore():getScreenHeight() - h) / 2)
    local modal = ISModalDialog:new(x, y, w, h, tostring(text or ""), true, nil, function(_, button)
        if button and button.internal == "YES" then
            local ok, err = pcall(onYes)
            if not ok then NPCZ.err("confirm", err) end
        end
    end)
    modal:initialise()
    modal:addToUIManager()
    modal:bringToTop()
end

-- Other client files handle their own server commands through here:
-- C.on("shoot", function(args) ... end).
function C.on(command, handler)
    if type(command) ~= "string" or type(handler) ~= "function" then return false end
    commandHandlers[command] = commandHandlers[command] or {}
    local list = commandHandlers[command]
    list[#list + 1] = handler
    return true
end

-- Consumer mods hear the answer here: fn(result) with
-- { ok, action, id, code }.
function C.onActionResult(handler)
    if type(handler) ~= "function" then return false end
    resultHandlers[#resultHandlers + 1] = handler
    return true
end

-- --------------------------------------------------------------- inbound

function C.receive(command, args)
    args = type(args) == "table" and args or {}

    if command == "sync" then
        -- The whole list replaces what we knew; a delta (NPCZ_14_Server)
        -- only brings the summaries that changed and the ids that left.
        local fresh = {}
        if args.delta then
            for id, summary in pairs(known) do fresh[id] = summary end
            for _, id in ipairs(args.gone or {}) do fresh[tostring(id)] = nil end
        end
        for _, summary in ipairs(args.npcs or {}) do
            if summary and summary.id then fresh[tostring(summary.id)] = summary end
        end
        local oids, pids, count = {}, {}, 0
        for _, summary in pairs(fresh) do
            count = count + 1
            local oid = tonumber(summary.oid)
            local pid = tonumber(summary.pid)
            if oid and oid >= 0 then oids[oid] = summary end
            if pid and pid ~= 0 then pids[pid] = summary end
        end
        known, byOid, byPid, knownCount = fresh, oids, pids, count
        knownAt = NPCZ.msNow()
        -- The list of bodies is keyed off these maps; rebuild it now instead
        -- of waiting out its cache.
        bodyListAt = -1e12
        identity = {}
        return
    end

    if command == "toast" then
        toasts[#toasts + 1] = {
            text = tostring(args.text or ""),
            r = tonumber(args.r) or 255,
            g = tonumber(args.g) or 255,
            b = tonumber(args.b) or 255,
            until_ = NPCZ.msNow() + 4000,
        }
        return
    end

    if command == "actionResult" then
        for index = 1, #resultHandlers do
            local ok, err = pcall(resultHandlers[index], args)
            if not ok then NPCZ.err("actionResult", err) end
        end
        return
    end

    if command == "say" then
        local entry = C.bodyById(args.id)
        if entry and args.t then
            NPCZ.Lines.showText(entry.zed, tostring(args.t), args.tone)
        elseif entry then
            local summary = C.get(args.id)
            local vars = NPCZ.Lines.cleanVars(args.v) or {}
            vars.weapon = summary and summary.weapon
            NPCZ.Lines.show(entry.zed, args.key, args.i, vars)
        end
        return
    end

    local list = commandHandlers[command]
    if list then
        for index = 1, #list do
            local ok, err = pcall(list[index], args)
            if not ok then NPCZ.err(command, err) end
        end
    end
end

-- ---------------------------------------------------------------- lookups

function C.all()
    return known
end

function C.get(id)
    if id == nil then return nil end
    return known[tostring(id)]
end

function C.forOwner(owner)
    local out = {}
    if owner == nil then return out end
    local key = tostring(owner)
    for id, summary in pairs(known) do
        if summary.owner == key then out[id] = summary end
    end
    return out
end

-- Who this zombie is, if it is one of ours. In order of trust:
--   1. the network id the server reported for the record's body;
--   2. the persistent outfit id (same idea, survives some id reshuffles);
--   3. the ModData stamp -- always right in single player and on the host,
--      which share the server's objects, and right on a client whenever the
--      engine did deliver it.
-- A match on the outfit id alone must be this close to the record's spot.
local OUTFIT_MATCH_RANGE = 20

local function matchStamp(zed)
    if zed == nil then return nil end

    local stamp = NPCZ.readStamp(zed)
    local pid = NPCZ.outfitIdOf(zed)

    -- The network id alone is not enough: the engine hands a freed id to the
    -- next zombie that spawns, so an ordinary walker can carry the number our
    -- NPC had a minute ago. A match needs a second key -- the outfit id, or
    -- our stamp naming the same record. Unmatched, a walker would be dressed
    -- as the person (a duplicate) and the real body left as a zombie.
    local oid = NPCZ.onlineIdOf(zed)
    local byNet = oid and byOid[oid] or nil
    if byNet then
        local wantPid = tonumber(byNet.pid)
        local pidOk = wantPid ~= nil and pid ~= nil and wantPid == pid
        local stampOk = stamp ~= nil and stamp.id == tostring(byNet.id)
        if pidOk or stampOk or wantPid == nil then
            return NPCZ.stampFromSummary(byNet)
        end
    end

    -- The outfit id on its own: two bodies in the same outfit variant can
    -- share it, so only while the network id is unknown -- here, or on the
    -- server (it reads -1 for a moment after the spawn, and that moment is a
    -- walker standing where the person should be) -- and only near the
    -- record's spot.
    local byOutfit = pid and byPid[pid] or nil
    if byOutfit and (oid == nil or tonumber(byOutfit.oid) == nil) then
        local zx, zy = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
        local rx, ry = tonumber(byOutfit.x), tonumber(byOutfit.y)
        if zx and zy and rx and ry and NPCZ.distance2(zx, zy, rx, ry) <= OUTFIT_MATCH_RANGE * OUTFIT_MATCH_RANGE then
            return NPCZ.stampFromSummary(byOutfit)
        end
    end

    if stamp == nil then return nil end
    -- A stamp that made it here is fine, but the server's summary is newer
    -- (state, label), so prefer it when there is one for the same id.
    local summary = known[stamp.id]
    if summary then return NPCZ.stampFromSummary(summary) end
    return stamp
end

function C.stampFor(zed)
    local stamp = matchStamp(zed)
    -- A dead NPC's corpse being dragged carries their stamp and outfit id:
    -- stood up and dressed as the person, it would leave the player's hands.
    -- Asked only on a match: walkers never pay for it.
    if stamp and NPCZ.isDraggedCorpse(zed) then return nil end
    return stamp
end

-- "Is this zombie one of ours, and who": asked for every zombie in view, on
-- every update and every body scan. The answer is kept per body for a short
-- while (false for a walker too). The whole table is dropped every few
-- seconds instead of trusting weak keys: whether Kahlua honours __mode is
-- not something to bet on, and without it every walker that ever came into
-- view would stay in here.
local IDENTITY_TTL_MS = 500
local IDENTITY_RESET_MS = 5000

local function identify(zed)
    local now = NPCZ.msNow()
    if now - identityResetAt > IDENTITY_RESET_MS or now < identityResetAt then
        identity = {}
        identityResetAt = now
    end
    local cached = identity[zed]
    if cached and (now - cached.at) < IDENTITY_TTL_MS then
        return cached.stamp or nil
    end
    local stamp = C.stampFor(zed)
    if cached then
        cached.at, cached.stamp = now, stamp or false
    else
        identity[zed] = { at = now, stamp = stamp or false }
    end
    return stamp
end

C.identify = identify

-- With no NPC near this client (the server says so with every sync), no
-- zombie here can be one of ours and nothing needs looking up. Single player
-- shares the server's objects and reads the stamp straight off them.
local function nobodyNear()
    return knownCount == 0 and isClient and isClient()
end

-- Our bodies on this machine, as { zed = , stamp = }. Cached for 250 ms.
function C.bodies()
    local now = NPCZ.msNow()
    if now - bodyListAt <= 250 and now >= bodyListAt then return bodyList end
    bodyListAt = now

    local out = {}
    if nobodyNear() then
        bodyList = out
        return out
    end
    local cell = getCell and getCell()
    local list = cell and NPCZ.invoke(cell, "getZombieList")
    local count = list and (NPCZ.invoke(list, "size") or 0) or 0
    for index = 0, count - 1 do
        local zed = NPCZ.invoke(list, "get", index)
        local stamp = zed and identify(zed)
        if stamp then out[#out + 1] = { zed = zed, stamp = stamp } end
    end
    bodyList = out
    return out
end

-- The body of a record on this machine, as { zed, stamp }, if it is here.
function C.bodyById(id)
    if id == nil then return nil end
    local key = tostring(id)
    local list = C.bodies()
    for index = 1, #list do
        if list[index].stamp.id == key then return list[index] end
    end
    return nil
end

-- The NPC nearest to a point, within `range` tiles. What a right-click on
-- the ground next to somebody needs.
function C.bodyNear(x, y, z, range)
    local best, bestD2 = nil, (range or 2.5) * (range or 2.5)
    for _, entry in ipairs(C.bodies()) do
        local bx = NPCZ.invoke(entry.zed, "getX")
        local by = NPCZ.invoke(entry.zed, "getY")
        local bz = NPCZ.invoke(entry.zed, "getZ") or 0
        if bx and by and math.abs(bz - (z or 0)) <= 1 then
            local d2 = NPCZ.distance2(bx, by, x, y)
            if d2 <= bestD2 then
                bestD2 = d2
                best = entry
            end
        end
    end
    return best
end

-- ------------------------------------------------------------ appearance

-- Does THIS machine drive the body? In single player, always. In
-- multiplayer the engine gives each zombie to the client whose player is
-- nearest to it, and only that client may move it: a copy moved anywhere
-- else fights the driver's updates and the body jitters between the two.
-- The answer is kept per body for 100 ms: it walks every online player.
local DRIVES_TTL_MS = 100
local drivesCache, drivesAt = {}, -1e12

local function drivesNow(zed)
    local me = getSpecificPlayer and getSpecificPlayer(0)
    if me == nil then return false end

    local zx, zy = NPCZ.invoke(zed, "getX"), NPCZ.invoke(zed, "getY")
    if zx == nil or zy == nil then return false end

    local best, bestD2 = nil, 1e12
    local players = NPCZ.players()
    for index = 1, #players do
        local player = players[index]
        local px, py = NPCZ.invoke(player, "getX"), NPCZ.invoke(player, "getY")
        if px and py then
            local d2 = NPCZ.distance2(px, py, zx, zy)
            if d2 < bestD2 then bestD2, best = d2, player end
        end
    end
    -- Nobody listed yet (a dedicated server before the roster arrives):
    -- we are the only client there is.
    if best == nil or best == me then return true end
    local mine, theirs = NPCZ.usernameOf(me), NPCZ.usernameOf(best)
    return mine ~= nil and mine == theirs
end

local function drives(zed)
    if not (isClient and isClient()) then return true end
    local now = NPCZ.msNow()
    if now - drivesAt > DRIVES_TTL_MS or now < drivesAt then
        drivesCache, drivesAt = {}, now
    end
    local answer = drivesCache[zed]
    if answer == nil then
        answer = drivesNow(zed)
        drivesCache[zed] = answer
    end
    return answer
end

C.drives = drives

-- Each body is tended once a frame. The frame number moves on every OnTick.
local frame = 0
local tendedIn = {}

-- Everything a body of ours needs on this machine, once a frame: made this
-- person (once, and again if the engine rebuilt its visual), the zombie
-- brain undone, its fight and its walk (NPCZ_23_Drive), and put back on its
-- tile if we drive it and it is not on its way somewhere.
local keepOpts = {}
local function tend(zed, stamp, driving)
    if tendedIn[zed] == frame then return end
    tendedIn[zed] = frame

    Body.apply(zed, stamp)
    local Drive = NPCZ.Drive
    if Drive and Drive.update then
        local ok, err = pcall(Drive.update, zed, stamp, driving)
        if not ok then NPCZ.err("drive", err) end
    end
    local walking = Drive and Drive.isWalking and Drive.isWalking(stamp.id) or false
    local fighting = Drive and Drive.isFighting and Drive.isFighting(stamp.id) or false
    keepOpts.driving, keepOpts.walking, keepOpts.stamp = driving, walking, stamp
    Body.keep(zed, keepOpts)
    if not walking then Body.hold(zed, stamp, driving, fighting) end
end

-- The bodies this client drives are tended from their own zombie update,
-- which runs before the engine moves them on. Everything else waits for the
-- per-tick pass below.
local function onZombieUpdate(zed)
    if not NPCZ.enabled() or nobodyNear() then return end
    local stamp = identify(zed)
    if stamp == nil then return end
    if drives(zed) then tend(zed, stamp, true) end
end

-- The per-tick pass: the copies this client holds of bodies another client
-- drives (their zombie brain gets its turn after the zombie update, and
-- without this they stay in turnalerted, in a lunge, or in their rotten
-- skin), and any body of ours the zombie update did not reach this frame.
local function tendAll()
    frame = frame + 1
    if frame % 600 == 0 then tendedIn = {} end
    if not NPCZ.enabled() then return end
    local list = C.bodies()
    for index = 1, #list do
        local entry = list[index]
        if entry.zed and tendedIn[entry.zed] ~= frame and Body.isAlive(entry.zed) then
            tend(entry.zed, entry.stamp, drives(entry.zed))
        end
    end
end

-- ------------------------------------------------------------------ draw

local function worldToScreen(zed)
    local x = NPCZ.invoke(zed, "getX")
    local y = NPCZ.invoke(zed, "getY")
    local z = NPCZ.invoke(zed, "getZ") or 0
    if x == nil or y == nil then return nil end

    local sx, sy
    if IsoUtils then
        if IsoUtils.XToScreen then
            sx = IsoUtils.XToScreen(x, y, z, 0)
            sy = IsoUtils.YToScreen(x, y, z, 0)
        elseif IsoUtils.XToScreenExact then
            sx = IsoUtils.XToScreenExact(x, y, z, 0)
            sy = IsoUtils.YToScreenExact(x, y, z, 0)
        end
    end
    if sx == nil then return nil end

    if IsoCamera then
        if IsoCamera.getOffX then sx = sx - IsoCamera.getOffX() end
        if IsoCamera.getOffY then sy = sy - IsoCamera.getOffY() end
    end

    local zoom = 1
    local core = getCore and getCore()
    if core then zoom = NPCZ.invoke(core, "getZoom", 0) or 1 end
    if zoom and zoom ~= 0 then
        sx = sx / zoom
        sy = sy / zoom
    end
    return sx, sy - 34
end

local STATE_COLOR = {
    [NPCZ.STATE.ACTIVE]   = { 210, 235, 210 },
    [NPCZ.STATE.HUNGRY]   = { 245, 215, 130 },
    [NPCZ.STATE.STARVING] = { 245, 140, 120 },
}

local function stateSuffix(state)
    if state == NPCZ.STATE.HUNGRY then return " (com fome)" end
    if state == NPCZ.STATE.STARVING then return " (faminto)" end
    return ""
end

local function drawNames()
    if not NPCZ.enabled() then return end
    if not NPCZ.sandboxBool("ShowNameTags", true) then return end

    local player = getSpecificPlayer and getSpecificPlayer(0)
    if player == nil then return end
    local px = NPCZ.invoke(player, "getX")
    local py = NPCZ.invoke(player, "getY")
    if px == nil then return end

    local range = NPCZ.sandboxNumber("NameTagRange", 2, 60, 18)
    local text = getTextManager and getTextManager()
    if text == nil then return end

    for _, entry in ipairs(C.bodies()) do
        local zx = NPCZ.invoke(entry.zed, "getX")
        local zy = NPCZ.invoke(entry.zed, "getY")
        if zx and zy and NPCZ.distance2(px, py, zx, zy) <= range * range then
            local sx, sy = worldToScreen(entry.zed)
            if sx then
                local stamp = entry.stamp
                local color = STATE_COLOR[stamp.state] or STATE_COLOR[NPCZ.STATE.ACTIVE]
                local line = tostring(stamp.name or "?") .. stateSuffix(stamp.state)
                if stamp.label and stamp.label ~= "" then
                    line = line .. " - " .. stamp.label
                end
                NPCZ.call(text, "DrawStringCentre", UIFont.Small, sx, sy, line,
                    color[1] / 255, color[2] / 255, color[3] / 255, 1)
                -- The Veteran badge, in gold, over the name: everyone sees it.
                if stamp.veteran then
                    local lineH = NPCZ.invoke(text, "getFontHeight", UIFont.Small) or 16
                    NPCZ.call(text, "DrawStringCentre", UIFont.Small, sx, sy - lineH, "Veterano",
                        0.95, 0.8, 0.3, 1)
                end
            end
        end
    end
end

local function drawToasts()
    if #toasts == 0 then return end
    local text = getTextManager and getTextManager()
    if text == nil then return end
    local now = NPCZ.msNow()
    local width = getCore and getCore():getScreenWidth() or 1280
    local line = 0

    for index = #toasts, 1, -1 do
        local toast = toasts[index]
        if now > toast.until_ then
            table.remove(toasts, index)
        else
            NPCZ.call(text, "DrawStringCentre", UIFont.Medium, width / 2, 120 + line * 20,
                toast.text, toast.r / 255, toast.g / 255, toast.b / 255, 1)
            line = line + 1
        end
    end
end

-- ------------------------------------------------------------------ wire

local function onServerCommand(module, command, args)
    if module ~= NPCZ.MODULE then return end
    C.receive(command, args)
end

-- The server sends changes as they happen and a heartbeat every 10 s; only
-- a client that heard nothing for much longer asks.
local lastAsk = 0
local function heartbeat()
    if not NPCZ.enabled() then return end
    local now = NPCZ.msNow()
    if now - lastAsk < 10000 then return end
    lastAsk = now
    if now - knownAt > 30000 then C.requestSync() end
end

-- Every hook is probed first: a build without one should cost us the
-- feature, not the whole file.
if Events.OnZombieUpdate then
    Events.OnZombieUpdate.Add(onZombieUpdate)
else
    NPCZ.log("OnZombieUpdate ausente: os corpos nao serao repintados neste cliente")
end
Events.OnServerCommand.Add(onServerCommand)
Events.OnTick.Add(tendAll)
if Events.OnPreUIDraw then
    Events.OnPreUIDraw.Add(drawNames)
    Events.OnPreUIDraw.Add(drawToasts)
end
Events.OnTick.Add(heartbeat)
Events.OnGameStart.Add(function() C.requestSync() end)
