-- ============================================================
-- TsT_XpBonus.lua - temporary server-wide XP bonus, granted as a global
-- challenge reward ("se a meta for atingida, +0.2 de XP por 48h")
-- Mod: The Survival Triade | Build 42
--
-- How the bonus is applied (and why this way):
--   The server config (SandboxVars.MultiplierConfig) is NEVER touched. Every
--   minute, for each ONLINE player only, the XP of every skill is read and
--   compared with the previous reading. Whatever was gained in between is the
--   real XP the game granted - already multiplied by that skill's own
--   multiplier (individual or global) and by books/traits. The bonus is then
--   that gain x (bonusAdd / skillMultiplier): with a skill at 0.8 and +0.2,
--   the player ends up earning as if it were 1.0; a skill at 1.5 behaves as
--   1.7. The extra goes in one addXpNoMultiplier call per skill that grew,
--   once a minute - never one per hit/action - so 30 players cost a few
--   hundred cheap reads a minute and only the network updates the game would
--   send for those skills anyway.
--   Nothing runs while no bonus is active (the tick returns at once), and the
--   bonus ends by itself when its time is up, even across a server restart
--   (the end time is saved in ModData).
-- ============================================================

if isClient() then return end

TsT = TsT or {}
TsT.XpBonus = TsT.XpBonus or {}
local XB = TsT.XpBonus

local STORE = "TsT_XpBonus"
local MODULE = "TsT_XpBonus"

-- XP readings per player: [usernameLower] = { [perkId] = xp }. In memory
-- only: after a restart the first pass just takes a fresh reading.
local snapshots = {}

local function store()
    local data = ModData.getOrCreate(STORE)
    return data
end

local function onlinePlayers()
    local list = {}
    local players = getOnlinePlayers()
    if players then
        for i = 0, players:size() - 1 do
            local p = players:get(i)
            if p then list[#list + 1] = p end
        end
    end
    return list
end

local function usernameOf(p)
    local ok, name = pcall(function() return p:getUsername() end)
    if ok and name and name ~= "" then return name end
    return nil
end

local function broadcast(msg, r, g, b)
    for _, p in ipairs(onlinePlayers()) do
        sendServerCommand(p, MODULE, "Announce", { msg = msg, r = r, g = g, b = b })
    end
    print("[TsT-XpBonus] " .. msg)
end

local function formatAdd(add)
    return string.format("%.2f", tonumber(add) or 0):gsub("0+$", ""):gsub("%.$", "")
end

--- Active bonus { add, endsAt, source } or nil.
function XB.active()
    local data = store()
    if not data.add or not data.endsAt then return nil end
    if os.time() >= data.endsAt then return nil end
    return { add = data.add, endsAt = data.endsAt, source = data.source }
end

local function statusPayload()
    local b = XB.active()
    if not b then return { active = false } end
    return { active = true, add = b.add, endsAt = b.endsAt, remaining = math.max(0, b.endsAt - os.time()), source = b.source }
end

local function syncAll()
    local payload = statusPayload()
    for _, p in ipairs(onlinePlayers()) do sendServerCommand(p, MODULE, "Status", payload) end
end

--- Start (or reinforce) the bonus. A second reward while one is active keeps
--- the larger add and the later end time - never stacks the adds.
function XB.grant(add, hours, source)
    add = tonumber(add) or 0
    hours = tonumber(hours) or 0
    if add <= 0 or hours <= 0 then return false end
    local data = store()
    local now = os.time()
    local current = XB.active()
    local endsAt = now + math.floor(hours * 3600)
    if current then
        add = math.max(add, tonumber(current.add) or 0)
        endsAt = math.max(endsAt, tonumber(current.endsAt) or 0)
    else
        snapshots = {}
    end
    data.add = add
    data.endsAt = endsAt
    data.source = tostring(source or "Evento global")
    broadcast("BONUS DE XP ATIVO: +" .. formatAdd(add) .. " em todas as habilidades por " ..
        tostring(math.floor((endsAt - now) / 3600 + 0.5)) .. "h (" .. data.source .. ")!", 120, 220, 255)
    syncAll()
    return true
end

--- Reward hook for the challenges: reads xpBonusAdd / xpBonusHours from the
--- challenge's own config.
function XB.grantFromConfig(cfg)
    if type(cfg) ~= "table" then return false end
    return XB.grant(cfg.xpBonusAdd, cfg.xpBonusHours, cfg.title)
end

function XB.stop(reason)
    local data = store()
    local had = XB.active() ~= nil
    data.add, data.endsAt, data.source = nil, nil, nil
    snapshots = {}
    if had then broadcast("O bonus de XP terminou" .. (reason and (" (" .. reason .. ")") or "") .. ".", 200, 200, 210) end
    syncAll()
    return had
end

-- ------------------------------------------------------------ aplicacao

-- That skill's current multiplier, the same one the game applies.
local function skillMultiplier(perkId)
    local cfg = SandboxVars and SandboxVars.MultiplierConfig
    if type(cfg) ~= "table" then return 1 end
    local value
    if cfg.GlobalToggle == true then value = cfg.Global else value = cfg[perkId] end
    value = tonumber(value) or 1
    if value <= 0 then return nil end   -- skill disabled: no bonus either
    return value
end

local perkList = nil
local function perks()
    if perkList then return perkList end
    perkList = {}
    local ok = pcall(function()
        for i = 0, Perks.getMaxIndex() - 1 do
            local perk = Perks.fromIndex(i)
            local info = perk and PerkFactory.getPerk(perk)
            if info then
                local id = tostring(info:getId())
                if id ~= "" and id ~= "None" and id ~= "MAX" then perkList[#perkList + 1] = { perk = perk, id = id } end
            end
        end
    end)
    if not ok then perkList = {} end
    return perkList
end

local function applyTo(player, bonus)
    local name = usernameOf(player)
    if not name then return end
    local key = string.lower(name)
    local xp = player:getXp()
    if not xp then return end
    local snap = snapshots[key]
    local first = snap == nil
    if first then
        snap = {}
        snapshots[key] = snap
    end
    for _, p in ipairs(perks()) do
        local okRead, value = pcall(function() return xp:getXP(p.perk) end)
        if okRead and value then
            local last = snap[p.id]
            if not first and last and value > last then
                local mult = skillMultiplier(p.id)
                if mult then
                    local extra = (value - last) * bonus.add / mult
                    if extra >= 0.01 then
                        pcall(addXpNoMultiplier, player, p.perk, extra)
                        local okAfter, after = pcall(function() return xp:getXP(p.perk) end)
                        value = (okAfter and after) or (value + extra)
                    end
                end
            end
            snap[p.id] = value
        end
    end
end

-- EveryOneMinute is a GAME minute (a couple of real seconds); the bonus is
-- handed out at most once every APPLY_INTERVAL real seconds.
local APPLY_INTERVAL = 20
local lastApply = 0

local function onTick()
    local data = store()
    if not data.endsAt then return end
    local now = os.time()
    if now - lastApply < APPLY_INTERVAL then return end
    lastApply = now
    local bonus = XB.active()
    if not bonus then
        XB.stop("tempo esgotado")
        return
    end
    for _, player in ipairs(onlinePlayers()) do
        local ok, err = pcall(applyTo, player, bonus)
        if not ok then print("[TsT-XpBonus] ERRO ao aplicar bonus: " .. tostring(err)) end
    end
end

local function onClientCommand(module, command, player, args)
    if module ~= MODULE then return end
    if command == "RequestStatus" then
        sendServerCommand(player, MODULE, "Status", statusPayload())
        return
    end
    if command == "AdminStop" then
        local ok, access = pcall(function() return string.lower(tostring(player:getAccessLevel() or "")) end)
        if not (ok and (access == "admin" or access == "moderator")) then return end
        XB.stop("encerrado pelo admin")
    end
end

Events.OnClientCommand.Add(onClientCommand)
if Events.EveryOneMinute then
    Events.EveryOneMinute.Add(onTick)
elseif Events.EveryTenMinutes then
    Events.EveryTenMinutes.Add(onTick)
end

print("[TsT] TsT_XpBonus.lua carregado.")
