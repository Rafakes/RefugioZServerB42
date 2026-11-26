-- NPCZ: greeting whoever walks up.
--
-- A player who comes within GREET_RANGE gets a line, at most once every few
-- minutes per NPC. What is said is up to the owner mod first -- a greeter
-- returns a line key for this NPC and this player, or nil to pass, and may
-- return the line's blanks too (NPCZ.Server.say vars) -- and falls back to
-- NPCZ's own: hungry, starving, or a plain hello.
--
--   NPCZ.Talk.addGreeter(function(record, player) return "my_key", { item = "Base.Axe" } end)

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.Talk = NPCZ.Talk or {}

local T = NPCZ.Talk
local R = NPCZ.Registry
local Server = NPCZ.Server
local Bodies = NPCZ.Bodies

local greeted = {}    -- "id|user" -> ms
local greeters = {}

function T.addGreeter(greeter)
    if type(greeter) ~= "function" then return false end
    greeters[#greeters + 1] = greeter
    return true
end

local function lineFor(record, player)
    for index = 1, #greeters do
        local ok, key, vars = pcall(greeters[index], record, player)
        if ok and key and NPCZ.Lines.has(key) then return key, vars end
        if not ok then NPCZ.err("greeter", key) end
    end
    if record.state == NPCZ.STATE.STARVING then return "starving" end
    if record.unpaidSinceHour then return "unpaid" end
    if record.state == NPCZ.STATE.HUNGRY then return "greet_hungry" end
    return "greet"
end

-- ------------------------------------------------------------------ chat
--
-- "Conversar" in the interaction window (wire: chat { id }). A hostile NPC
-- turns the player away; a hurt one, or one out of rounds, says so (a hint
-- at what to give); otherwise the owner mod's greeting or small talk.
-- One line per player every CHAT_GAP_MS.
local CHAT_GAP_MS = 2500
local chatAt = {}     -- username -> ms

local function chatLine(record, player, user)
    if NPCZ.Combat and NPCZ.Combat.isHostileTo(record, user) then return "no_patch" end
    local hpMax = tonumber(record.hpMax) or 3
    if (tonumber(record.hp) or hpMax) < hpMax * 0.5 then return "chat_hurt" end
    if NPCZ.Inventory and NPCZ.Inventory.outOfAmmo(record) and not record.meleeOnly then return "chat_no_ammo" end
    local key, vars = lineFor(record, player)
    -- The plain hello is for walking up; a conversation gets small talk.
    if key == "greet" and NPCZ.rand(3) > 0 then return "chat" end
    return key, vars
end

function T.chat(player, args)
    local record = R.get(args.id)
    if record == nil or Bodies.of(record.id) == nil then return end
    if not Server.playerNear(player, record) then return end
    local user = NPCZ.usernameOf(player)
    if user == nil then return end
    local now = NPCZ.msNow()
    if now - (chatAt[user] or 0) < CHAT_GAP_MS and now >= (chatAt[user] or 0) then return end
    chatAt[user] = now
    greeted[record.id .. "|" .. user] = now
    local key, vars = chatLine(record, player, user)
    Server.say(record, key, true, vars)
end

local function onClientCommand(module, command, player, args)
    if module ~= NPCZ.MODULE or not NPCZ.enabled() then return end
    if command == "chat" then T.chat(player, type(args) == "table" and args or {}) end
end

Events.OnClientCommand.Add(onClientCommand)

local cleanedAt = 0

function T.tick(now)
    -- One key per NPC and player ever greeted: the stale ones go, or the
    -- table grows with every player who ever walked past.
    if now - cleanedAt > 60000 then
        cleanedAt = now
        for key, at in pairs(greeted) do
            if now - at >= NPCZ.GREET_GAP_MS then greeted[key] = nil end
        end
        for user, at in pairs(chatAt) do
            if now - at >= 60000 then chatAt[user] = nil end
        end
    end
    for id, record in pairs(R.all()) do
        if Bodies.of(id) and not record.quiet and record.state ~= NPCZ.STATE.DEAD and record.state ~= NPCZ.STATE.GONE then
            local x, y, z = Server.npcPos(record)
            for _, player in ipairs(Server.playersNear(x, y, NPCZ.GREET_RANGE)) do
                local user = NPCZ.usernameOf(player)
                local pz = NPCZ.invoke(player, "getZ") or 0
                local hostile = NPCZ.Combat and NPCZ.Combat.isHostileTo(record, user)
                local key = id .. "|" .. tostring(user)
                if user and not hostile and math.abs(pz - z) <= 1
                    and now - (greeted[key] or 0) >= NPCZ.GREET_GAP_MS then
                    greeted[key] = now
                    local line, vars = lineFor(record, player)
                    Server.say(record, line, false, vars)
                    break -- one line per NPC per pass
                end
            end
        end
    end
    return false
end
