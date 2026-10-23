-- RZ Safe Login (client only)
--
-- A freshly logged-in local player is protected from zombies until they act
-- (move, attack or drive) and a short grace timer runs out. Protection works
-- by freezing ("useless") the zombies that are attacking the player; it never
-- touches god mode / invincible flags, so server anti-cheat stays quiet.
--
-- Zombies attack a player on foot with the "bAttack" variable, but they hit a
-- player sitting in a vehicle through AttackVehicleState ("bAttackVehicle").
-- Both are handled below.

RZSafeLogin = RZSafeLogin or {}

local sessions = {}        -- [IsoPlayer] = session
local activeCount = 0
local hooked = false

local DEFAULT_GRACE_SECONDS = 5
local VEHICLE_ATTACK_RADIUS = 4.0   -- tiles; zombies this close that hit a vehicle are treated as hitting us
local MOVING_SPEED_KMH = 3.0        -- vehicle speed that counts as "the player drove"
local PRUNE_INTERVAL_MS = 2000

-------------------------------------------------------------------------
-- helpers

local function opt(name, default)
    local vars = SandboxVars and SandboxVars.RZSafeLogin
    if vars and vars[name] ~= nil then
        return vars[name]
    end
    return default
end

local function now()
    return getTimestampMs()
end

-- Diagnostic log (console.txt on the client). Used to tell apart "attack not
-- detected" from "zombie owned by another player's client".
local function dbg(msg)
    if opt("DebugLog", true) then
        print("RZ_SafeLogin[dbg]: " .. msg)
    end
end

local function remoteFlag(zombie)
    local ok, remote = pcall(function() return zombie:isRemoteZombie() end)
    if not ok then return "?" end
    return tostring(remote)
end

local function releaseZombie(zombie)
    pcall(function() zombie:setUseless(false) end)
end

local function releaseAll(session)
    for zombie, _ in pairs(session.frozen) do
        releaseZombie(zombie)
    end
    session.frozen = {}
end

local function halo(player, key, good)
    local text = getText(key)
    local ok = pcall(function()
        if good then
            HaloTextHelper.addGoodText(player, text)
        else
            HaloTextHelper.addBadText(player, text)
        end
    end)
    if not ok then
        pcall(function() HaloTextHelper.addText(player, text) end)
    end
end

-- Returns why this zombie counts as attacking the protected player (nil if it does not).
local function isAttackingPlayer(zombie, player)
    local target = zombie:getTarget()

    if target == player and (zombie:getVariableBoolean("bAttack") or zombie:isAttacking()) then
        return "foot"
    end

    if opt("VehicleProtection", true) and player:getVehicle() ~= nil
            and zombie:getVariableBoolean("bAttackVehicle") then
        if target == player then
            return "vehicle-target"
        end
        -- the zombie may be targeting another occupant (or just the car)
        if zombie:DistTo(player) <= VEHICLE_ATTACK_RADIUS then
            return "vehicle-near"
        end
    end

    return false
end

-- Did the player do something that starts the grace timer?
local function playerActed(player)
    if player:isAttackStarted() or player:isPlayerMoving() then
        return true
    end
    local vehicle = player:getVehicle()
    if vehicle and math.abs(vehicle:getCurrentSpeedKmHour()) >= MOVING_SPEED_KMH then
        return true
    end
    return false
end

-------------------------------------------------------------------------
-- shield icon above the player's head

local ICON_SIZE = 32
local ICON_HEAD_OFFSET = 130   -- screen px above the feet at zoom 1 (scaled by 1/zoom, like the game's own icons)

local ShieldIcon = ISUIElement:derive("RZSLShieldIcon")

function ShieldIcon:prerender()
    local n = self.playerNum
    local p = self.player
    local x, y, z = p:getX(), p:getY(), p:getZ()
    local zoom = getCore():getZoom(n)
    local bob = math.sin(getTimestampMs() / 250) * 3
    self:setX(isoToScreenX(n, x, y, z) - getPlayerScreenLeft(n) - ICON_SIZE / 2)
    self:setY(isoToScreenY(n, x, y, z) - getPlayerScreenTop(n) - ICON_HEAD_OFFSET / zoom - ICON_SIZE + bob)
end

function ShieldIcon:render()
    self:drawTextureScaled(self.tex, 0, 0, ICON_SIZE, ICON_SIZE, 1, 1, 1, 1)
end

local function createShield(playerNum, player)
    local tex = getTexture("media/ui/RZSL_Shield.png")
    if not tex then return nil end
    local icon = ISUIElement:new(0, 0, ICON_SIZE, ICON_SIZE)
    setmetatable(icon, ShieldIcon)
    ShieldIcon.__index = ShieldIcon
    icon.player = player
    icon.playerNum = playerNum
    icon.tex = tex
    icon:initialise()
    icon:instantiate()
    icon.javaObject:setConsumeMouseEvents(false)
    icon:addToUIManager()
    return icon
end

local function removeShield(session)
    if session.shield then
        pcall(function() session.shield:removeFromUIManager() end)
        session.shield = nil
    end
end

-------------------------------------------------------------------------
-- session lifecycle

local onTick, onZombieUpdate, onPostUIDraw

local function unhook()
    if not hooked then return end
    hooked = false
    Events.OnTick.Remove(onTick)
    Events.OnZombieUpdate.Remove(onZombieUpdate)
    Events.OnPostUIDraw.Remove(onPostUIDraw)
end

local function hook()
    if hooked then return end
    hooked = true
    Events.OnTick.Add(onTick)
    Events.OnZombieUpdate.Add(onZombieUpdate)
    Events.OnPostUIDraw.Add(onPostUIDraw)
end

local function endSession(player, silent)
    local session = sessions[player]
    if not session then return end

    sessions[player] = nil
    activeCount = activeCount - 1

    releaseAll(session)
    removeShield(session)
    pcall(function() player:setOutlineHighlight(false) end)

    if not silent then
        halo(player, "UI_RZSL_Off", false)
    end
    print("RZ_SafeLogin: protection ended")

    if activeCount <= 0 then
        activeCount = 0
        unhook()
    end
end

local function startSession(playerNum, player)
    if sessions[player] then
        endSession(player, true)
    end

    sessions[player] = {
        player = player,
        playerNum = playerNum,
        createdAt = now(),
        startedAt = nil,
        lastPrune = now(),
        frozen = {},         -- [IsoZombie] = true
    }
    activeCount = activeCount + 1
    hook()

    if opt("ShowShield", true) then
        local ok, shield = pcall(createShield, playerNum, player)
        if ok then
            sessions[player].shield = shield
        else
            dbg("shield icon failed: " .. tostring(shield))
        end
    end

    halo(player, "UI_RZSL_On", true)
    print("RZ_SafeLogin: protection enabled")
end

-------------------------------------------------------------------------
-- events

onZombieUpdate = function(zombie)
    if activeCount <= 0 or not zombie then return end

    for _, session in pairs(sessions) do
        local reason = isAttackingPlayer(zombie, session.player)
        if reason then
            if not session.frozen[zombie] then
                dbg("froze zombie reason=" .. reason .. " inVehicle=" .. tostring(session.player:getVehicle() ~= nil)
                    .. " remote=" .. remoteFlag(zombie) .. " started=" .. tostring(session.startedAt ~= nil))
            end
            session.frozen[zombie] = true
            zombie:setUseless(true)
        elseif session.frozen[zombie] then
            session.frozen[zombie] = nil
            zombie:setUseless(false)
        end
    end
end

onTick = function()
    if activeCount <= 0 then return end

    local t = now()
    local graceMs = opt("GraceSeconds", DEFAULT_GRACE_SECONDS) * 1000
    local maxSeconds = opt("MaxSeconds", 0)
    local expired = nil

    for player, session in pairs(sessions) do
        player:setOutlineHighlight(true)
        player:setOutlineHighlightCol(1, 1, 1, 0.25)

        if not session.startedAt and playerActed(player) then
            session.startedAt = t
        end

        -- Any timed action (pick up a generator, loot, repair, refuel...) ends
        -- the protection at once: it is a login shield, not cover for working
        -- on world objects while zombies cannot touch the player.
        local done = false
        if player:hasTimedActions() then
            done = true
        elseif session.startedAt and (t - session.startedAt) >= graceMs then
            done = true
        elseif maxSeconds > 0 and (t - session.createdAt) >= maxSeconds * 1000 then
            done = true
        end

        if done then
            expired = expired or {}
            expired[#expired + 1] = player
        elseif (t - session.lastPrune) >= PRUNE_INTERVAL_MS then
            session.lastPrune = t
            for zombie, _ in pairs(session.frozen) do
                local ok, dead = pcall(function() return zombie:isDead() end)
                if not ok or dead then
                    session.frozen[zombie] = nil
                end
            end
        end
    end

    if expired then
        for _, player in ipairs(expired) do
            endSession(player, false)
        end
    end
end

onPostUIDraw = function()
    if activeCount <= 0 then return end

    local t = now()
    local graceMs = opt("GraceSeconds", DEFAULT_GRACE_SECONDS) * 1000
    local textManager = getTextManager()

    for _, session in pairs(sessions) do
        local text
        if session.startedAt then
            local left = math.max(0, math.ceil((graceMs - (t - session.startedAt)) / 1000))
            text = getText("UI_RZSL_Countdown", left)
        else
            text = getText("UI_RZSL_Waiting")
        end

        local n = session.playerNum
        local x = getPlayerScreenLeft(n) + getPlayerScreenWidth(n) / 2
        local y = getPlayerScreenTop(n) + 90
        textManager:DrawStringCentre(UIFont.Medium, x + 1, y + 1, text, 0, 0, 0, 1)
        textManager:DrawStringCentre(UIFont.Medium, x, y, text, 0.5, 1.0, 0.5, 1)
    end
end

-- Damage taken while protected means a zombie got through: log what we knew.
local function onPlayerGetDamage(player, damageType, damage)
    local session = sessions[player]
    if not session then return end
    local frozen = 0
    for _ in pairs(session.frozen) do frozen = frozen + 1 end
    dbg("DAMAGE while protected type=" .. tostring(damageType) .. " amount=" .. tostring(damage)
        .. " inVehicle=" .. tostring(player:getVehicle() ~= nil)
        .. " frozenZombies=" .. frozen .. " started=" .. tostring(session.startedAt ~= nil))
end

local function onPlayerDeath(player)
    endSession(player, true)
end

local function onCreatePlayer(playerNum, player)
    if not player then return end
    startSession(playerNum, player)
end

Events.OnCreatePlayer.Add(onCreatePlayer)
Events.OnPlayerDeath.Add(onPlayerDeath)
if Events.OnPlayerGetDamage then
    Events.OnPlayerGetDamage.Add(onPlayerGetDamage)
end
