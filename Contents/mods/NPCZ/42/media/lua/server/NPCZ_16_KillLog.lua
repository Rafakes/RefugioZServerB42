-- NPCZ: the kill log -- who killed which outpost NPC, and when.
--
-- Every "died" from the registry (NPCZ_11_Registry.markDead) of an outpost
-- NPC (event bandits are left out: killing them is the point) becomes one
-- line in its own ModData bucket, saved with the world and never sent to the
-- clients on its own. The NPCs panel asks for it (the "Log" tab).
--
-- Wire, client -> server (module NPCZ):
--   killLog       {}          the lines I may see (staff: all; otherwise the
--                             NPCs I could watch alive, NPCZ.Server.canView)
--   killLogClear  {}          staff: delete every line
--   killLogDelete { seq }     staff: delete one line
--
-- Wire, server -> client:
--   killLog       { entries = { line, ... }, now, staff }
--
-- A line: { seq, at (real ms), date (game date text), id, name, label, role,
-- owner, hiredBy, killer (nil: no player), weapon, lastHit (last player to
-- hit, even outside the kill window), reason, x, y, z }.

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.KillLog = NPCZ.KillLog or {}

local K = NPCZ.KillLog
local R = NPCZ.Registry
local Server = NPCZ.Server

K.STORE_KEY = "NPCZ_KillLog"
K.MAX_LINES = 300            -- the oldest go first past this

local bucket = nil

local function load()
    if bucket ~= nil then return bucket end
    local found = nil
    if ModData and ModData.getOrCreate then
        local ok, result = pcall(ModData.getOrCreate, K.STORE_KEY)
        if ok and type(result) == "table" then found = result end
    end
    -- No ModData: a log for this session only.
    bucket = found or {}
    if type(bucket.lines) ~= "table" then bucket.lines = {} end
    bucket.nextSeq = tonumber(bucket.nextSeq) or 1
    return bucket
end

local function isEventRecord(record)
    if record.meta and record.meta.bandit == true then return true end
    local prefix = NPCZ.Events and NPCZ.Events.OWNER_PREFIX or "npcz:event:"
    return string.sub(tostring(record.owner or ""), 1, #prefix) == prefix
end

local function gameDate()
    local ok, text = pcall(function()
        local gt = getGameTime()
        return string.format("%02d/%02d/%04d %02d:%02d", gt:getDay() + 1, gt:getMonth() + 1, gt:getYear(),
            gt:getHour(), gt:getMinutes())
    end)
    return ok and text or nil
end

function K.add(record, detail)
    if record == nil or isEventRecord(record) then return nil end
    detail = type(detail) == "table" and detail or {}
    local b = load()
    local meta = type(record.meta) == "table" and record.meta or {}
    local killer = detail.killer and tostring(detail.killer) or nil
    local line = {
        seq = b.nextSeq,
        at = NPCZ.msNow(),
        date = gameDate(),
        id = tostring(record.id),
        name = tostring(record.name or "?"),
        label = record.label and tostring(record.label) or nil,
        role = record.role and tostring(record.role) or nil,
        owner = record.owner and tostring(record.owner) or nil,
        hiredBy = meta.hiredBy and tostring(meta.hiredBy) or nil,
        killer = killer,
        weapon = killer and record.lastHitWeapon and tostring(record.lastHitWeapon) or nil,
        lastHit = record.lastHitBy and tostring(record.lastHitBy) or nil,
        reason = detail.reason and tostring(detail.reason) or nil,
        x = math.floor(tonumber(record.x) or 0),
        y = math.floor(tonumber(record.y) or 0),
        z = math.floor(tonumber(record.z) or 0),
    }
    b.nextSeq = b.nextSeq + 1
    table.insert(b.lines, line)
    while #b.lines > K.MAX_LINES do table.remove(b.lines, 1) end
    NPCZ.log("log de mortes: " .. line.name .. " (" .. line.id .. ") morto por "
        .. tostring(killer or "ninguem (sem jogador)"))
    return line
end

-- What the viewer sees of the dead NPC: the same rule as the roster, on a
-- snapshot (the record itself is swept away a while after the death).
local function mayView(player, line, staff)
    if staff then return true end
    local probe = R.get(line.id) or {
        id = line.id, owner = line.owner, label = line.label, role = line.role,
        meta = { hiredBy = line.hiredBy },
    }
    return Server.canView(player, probe, false)
end

function K.sendTo(player)
    if player == nil then return end
    local staff = Server.isStaff(player)
    local out = {}
    local lines = load().lines
    -- Newest first.
    for index = #lines, 1, -1 do
        local line = lines[index]
        if mayView(player, line, staff) then out[#out + 1] = line end
    end
    Server.toPlayer(player, "killLog", { entries = out, now = NPCZ.msNow(), staff = staff })
end

function K.clear()
    local b = load()
    local n = #b.lines
    b.lines = {}
    return n
end

function K.delete(seq)
    seq = tonumber(seq)
    if seq == nil then return false end
    local lines = load().lines
    for index = #lines, 1, -1 do
        if tonumber(lines[index].seq) == seq then
            table.remove(lines, index)
            return true
        end
    end
    return false
end

R.listen(function(event, record, detail)
    if event == "died" then K.add(record, detail) end
end)

local function onClientCommand(module, command, player, args)
    if module ~= NPCZ.MODULE then return end
    args = type(args) == "table" and args or {}

    if command == "killLog" then
        K.sendTo(player)
        return
    end

    if command == "killLogClear" then
        if not Server.isStaff(player) then return Server.toast(player, "Sem permissao.", 255, 120, 120) end
        local n = K.clear()
        NPCZ.log("log de mortes limpo por " .. tostring(NPCZ.usernameOf(player)) .. " (" .. n .. " registro(s))")
        Server.toast(player, "Log de mortes limpo (" .. n .. " registro(s)).", 160, 255, 160)
        K.sendTo(player)
        return
    end

    if command == "killLogDelete" then
        if not Server.isStaff(player) then return Server.toast(player, "Sem permissao.", 255, 120, 120) end
        if K.delete(args.seq) then
            NPCZ.log("registro " .. tostring(args.seq) .. " do log de mortes apagado por "
                .. tostring(NPCZ.usernameOf(player)))
            Server.toast(player, "Registro apagado.", 220, 220, 220)
        else
            Server.toast(player, "Registro nao encontrado.", 255, 140, 140)
        end
        K.sendTo(player)
        return
    end
end

Events.OnClientCommand.Add(onClientCommand)
Events.OnInitGlobalModData.Add(function() bucket = nil; load() end)
