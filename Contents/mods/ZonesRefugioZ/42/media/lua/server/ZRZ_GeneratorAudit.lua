if isClient() and not isServer() then return end

-- Append-only text log of everything done to generators standing inside an
-- outpost radius: who picked one up, repaired it, refuelled it, plugged it or
-- switched it on/off.  Written to <Zomboid>/Lua/ZRZ_GeneratorAudit.log and
-- mirrored to the server console with the [ZRZ_GEN] prefix.
--
-- The timed actions run complete() on the server with the acting character, so
-- wrapping complete() is what gives us the actor.  A removal that does NOT go
-- through ISTakeGenerator (another mod, a script) is still caught by the
-- OnObjectAboutToBeRemoved engine event and logged as UNATTRIBUTED together
-- with the players standing near it.

require "TimedActions/ISTakeGenerator"
require "TimedActions/ISFixGenerator"
require "TimedActions/ISAddFuel"
require "TimedActions/ISPlugGenerator"
require "TimedActions/ISActivateGenerator"

local ZRZ = ZonesRefugioZ
if not ZRZ or ZRZ._generatorAuditLoaded then return end
ZRZ._generatorAuditLoaded = true

local LOG_FILE = "ZRZ_GeneratorAudit.log"
local DEFAULT_RADIUS = 20
local SUSPECT_RADIUS = 8
local DEDUPE_MS = 3000

local ACTIONS = {
    { class = "ISTakeGenerator",     tag = "REMOVED" },
    { class = "ISFixGenerator",      tag = "REPAIRED" },
    { class = "ISAddFuel",           tag = "REFUELED" },
    { class = "ISPlugGenerator",     tag = "PLUG" },
    { class = "ISActivateGenerator", tag = "POWER" },
}

local wrapped = {}
local recentRemoval = {}

local function nowStamp()
    if os and os.date then
        local ok, text = pcall(os.date, "%Y-%m-%d %H:%M:%S")
        if ok and text then return text end
    end
    return tostring(getTimestampMs and getTimestampMs() or 0)
end

local function nowMs()
    return getTimestampMs and getTimestampMs() or 0
end

local function writeLine(line)
    print("[ZRZ_GEN] " .. line)
    local ok, writer = pcall(getFileWriter, LOG_FILE, true, true)
    if ok and writer then
        writer:write(line .. "\n")
        writer:close()
    end
end

local function isGenerator(obj)
    if not obj then return false end
    local ok, result = pcall(function() return instanceof(obj, "IsoGenerator") end)
    return ok and result == true
end

local function safe(fn, fallback)
    local ok, value = pcall(fn)
    if ok and value ~= nil then return value end
    return fallback
end

-- The outpost whose generator radius covers (x, y, z), same square-radius test
-- the outpost scan uses.  Nil when the generator is not part of any outpost.
local function outpostAt(x, y, z)
    local server = ZRZ.Outposts and ZRZ.Outposts.Server
    if not server or not server.getDefinitions then return nil, nil end
    local runtimes = server.getRuntimeStates and server.getRuntimeStates() or {}
    for id, definition in pairs(server.getDefinitions()) do
        local center = definition.center
        if center and math.floor(center.z) == math.floor(z) then
            local radius = math.floor(tonumber(definition.generatorRadius) or DEFAULT_RADIUS)
            if math.abs(math.floor(center.x) - x) <= radius and math.abs(math.floor(center.y) - y) <= radius then
                return definition, runtimes[id]
            end
        end
    end
    return nil, nil
end

local function factionNameOf(player)
    local ok, name = pcall(function()
        local faction = Faction.getPlayerFaction(player)
        return faction and faction:getName() or nil
    end)
    return ok and name or nil
end

local function describeGenerator(generator)
    local square = safe(function() return generator:getSquare() end, nil)
    if not square then return nil end
    return {
        x = square:getX(),
        y = square:getY(),
        z = square:getZ(),
        fuel = safe(function() return generator:getFuel() end, -1),
        condition = safe(function() return generator:getCondition() end, -1),
        activated = safe(function() return generator:isActivated() end, false),
        connected = safe(function() return generator:isConnected() end, false),
    }
end

local function fmt(value)
    if type(value) == "number" then return string.format("%.1f", value) end
    return tostring(value)
end

local function emit(tag, who, info, extra)
    local definition, runtime = outpostAt(info.x, info.y, info.z)
    if not definition then return end
    local owner = runtime and (runtime.ownerFactionNameCached or runtime.ownerFactionId) or "-"
    writeLine(table.concat({
        nowStamp(),
        tag,
        "outpost=" .. tostring(definition.id) .. " (" .. tostring(definition.name or "?") .. ")",
        "owner=" .. tostring(owner),
        who,
        string.format("gen=%d,%d,%d", info.x, info.y, info.z),
        "fuel=" .. fmt(info.fuel) .. " cond=" .. fmt(info.condition)
            .. " on=" .. tostring(info.activated) .. " plugged=" .. tostring(info.connected),
        extra or "",
    }, " | "))
end

local function describeActor(player)
    if not player then return "actor=?" end
    local username = safe(function() return player:getUsername() end, "?")
    local access = safe(function() return player:getAccessLevel() end, "none")
    local faction = factionNameOf(player) or "-"
    local px = math.floor(safe(function() return player:getX() end, 0))
    local py = math.floor(safe(function() return player:getY() end, 0))
    return "actor=" .. tostring(username) .. " access=" .. tostring(access)
        .. " faction=" .. tostring(faction) .. " at=" .. px .. "," .. py
end

local function removalKey(info)
    return info.x .. "," .. info.y .. "," .. info.z
end

local function wrap(entry)
    local class = _G[entry.class]
    if not class or type(class.complete) ~= "function" then return end
    local original = class.complete
    if wrapped[original] then return end

    local function audited(self, ...)
        local info = nil
        pcall(function() info = self.generator and describeGenerator(self.generator) end)
        local result = original(self, ...)
        if info and result ~= false then
            if entry.tag == "REMOVED" then recentRemoval[removalKey(info)] = nowMs() end
            local extra = ""
            if entry.tag == "POWER" then extra = "now=" .. (self.activate and "ON" or "OFF")
            elseif entry.tag == "PLUG" then extra = "now=" .. (self.plug and "PLUGGED" or "UNPLUGGED") end
            pcall(emit, entry.tag, describeActor(self.character), info, extra)
        end
        return result
    end

    wrapped[audited] = true
    class.complete = audited
end

local function wrapAll()
    for _, entry in ipairs(ACTIONS) do wrap(entry) end
end

-- Engine-level fallback: the generator vanished by some path we do not wrap.
local function onObjectAboutToBeRemoved(obj)
    if not isGenerator(obj) then return end
    local info = describeGenerator(obj)
    if not info then return end

    local last = recentRemoval[removalKey(info)]
    if last and nowMs() - last < DEDUPE_MS then return end

    local suspects = {}
    local players = getOnlinePlayers()
    if players then
        for i = 0, players:size() - 1 do
            local player = players:get(i)
            local dx = math.abs(safe(function() return player:getX() end, 0) - info.x)
            local dy = math.abs(safe(function() return player:getY() end, 0) - info.y)
            if dx <= SUSPECT_RADIUS and dy <= SUSPECT_RADIUS then
                suspects[#suspects + 1] = describeActor(player)
            end
        end
    end
    local who = "actor=UNATTRIBUTED"
    if #suspects > 0 then who = who .. " nearby=[" .. table.concat(suspects, " ; ") .. "]" end
    pcall(emit, "REMOVED", who, info, "path=not-ISTakeGenerator")
end

-- For work done on a generator without a timed action (the outpost keeper
-- refuelling or repairing it): `who` names the actor, e.g. "npc=keeper:Ana".
function ZRZ.auditGenerator(tag, who, generator, extra)
    local info = describeGenerator(generator)
    if info then pcall(emit, tag, who, info, extra) end
end

wrapAll()
-- Other mods may replace these complete() functions after we load; wrap again
-- once every mod has finished loading so the audit stays the outermost layer.
if Events then
    if Events.OnGameBoot then Events.OnGameBoot.Add(wrapAll) end
    if Events.OnServerStarted then Events.OnServerStarted.Add(wrapAll) end
    if Events.OnGameStart then Events.OnGameStart.Add(wrapAll) end
    if Events.OnObjectAboutToBeRemoved then Events.OnObjectAboutToBeRemoved.Add(onObjectAboutToBeRemoved) end
end

ZRZ.log("INFO", "Generator audit active -> Lua/" .. LOG_FILE)
