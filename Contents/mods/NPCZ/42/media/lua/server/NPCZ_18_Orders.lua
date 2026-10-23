-- NPCZ: what whoever is in charge of an NPC tells it to do.
--
-- Three orders, kept on the record (record.order) and sent with the summary:
--   move     "patrol"  walk about their area (the default)
--            "hold"    back to their post and stand there
--   fire     "defend"  shoot whoever attacked them (the default: grudges)
--            "never"   never shoot a person, even when attacked
--   zombies  true      shoot walkers in range (with ammo), anywhere -- the
--                      default a new hire comes with (NPCZ_11_Registry)
--            false     never shoot walkers, not even in a defended area
--            nil       what the owner mod and the sandbox say (the default)
--
-- Who may give them: the same people who may watch the NPC from anywhere
-- (staff, whoever hired them, owner-mod viewers -- NPCZ.Server.canView).
--
-- The same people may rename them (NPCZ.API.rename).
--
-- Wire, client -> server:
--   order   { id, key = "move" | "fire" | "zombies", value }
--   rename  { id, name }

if isClient() and not isServer() then return end

NPCZ = NPCZ or {}
NPCZ.Orders = NPCZ.Orders or {}

local O = NPCZ.Orders
local R = NPCZ.Registry
local Server = NPCZ.Server

O.MOVE = { patrol = true, hold = true }
O.FIRE = { defend = true, never = true }

-- The record's orders with the defaults filled in.
function O.get(record)
    local order = record and type(record.order) == "table" and record.order or {}
    return {
        move = O.MOVE[order.move] and order.move or "patrol",
        fire = O.FIRE[order.fire] and order.fire or "defend",
        zombies = (order.zombies == true or order.zombies == false) and order.zombies or nil,
    }
end

-- Change one order. Returns true when it was a valid change.
function O.set(record, key, value)
    if record == nil then return false end
    record.order = type(record.order) == "table" and record.order or {}
    if key == "move" then
        if not O.MOVE[value] then return false end
        record.order.move = value
        if value == "hold" then
            -- Back to the spot they were posted at, and stay.
            local home = record.home or { x = record.x, y = record.y, z = record.z }
            record.x, record.y, record.z = home.x, home.y, home.z or 0
            record.gseq = (tonumber(record.gseq) or 0) + 1
            if NPCZ.Bodies then NPCZ.Bodies.restamp(record) end
        end
    elseif key == "fire" then
        if not O.FIRE[value] then return false end
        record.order.fire = value
        -- A standing grudge would keep them shooting.
        if value == "never" then record.grudges = {} end
    elseif key == "zombies" then
        if value ~= true and value ~= false and value ~= "auto" then return false end
        if value == "auto" then record.order.zombies = nil else record.order.zombies = value end
    else
        return false
    end
    R.emit("order", record, { key = key, value = value })
    Server.syncAll()
    return true
end

function O.holds(record)
    return O.get(record).move == "hold"
end

function O.neverFires(record)
    return O.get(record).fire == "never"
end

local TEXT = {
    move = { patrol = "vai patrulhar a area", hold = "vai ficar parado no posto" },
    fire = { defend = "vai atirar so em quem atacar", never = "nao vai atirar em ninguem" },
    zombies = { [true] = "vai atirar em zumbis", [false] = "nao vai atirar em zumbis", auto = "segue a regra do posto para zumbis" },
}

local function rename(player, record, name)
    local old = record.name
    local kept, err = NPCZ.API.rename(record.id, name)
    if kept == nil then
        return Server.toast(player, err == "nome_invalido"
            and "Nome invalido: use letras (ate " .. tostring(NPCZ.Appearance.NAME_MAX) .. ")."
            or "Nao foi possivel renomear.", 255, 180, 120)
    end
    if kept == old then return end
    Server.toast(player, tostring(old) .. " agora se chama " .. kept .. ".", 150, 255, 150)
    NPCZ.log(tostring(NPCZ.usernameOf(player)) .. " renomeou " .. record.id .. " para " .. kept)
end

local function onClientCommand(module, command, player, args)
    if module ~= NPCZ.MODULE or (command ~= "order" and command ~= "rename") then return end
    if not NPCZ.enabled() then return end
    args = type(args) == "table" and args or {}
    local record = R.get(args.id)
    if record == nil then return end
    if command == "rename" then
        if record.state == NPCZ.STATE.DEAD or record.state == NPCZ.STATE.GONE then return end
        if not Server.canView(player, record) then
            return Server.toast(player, "Voce nao pode renomear " .. tostring(record.name) .. ".", 255, 140, 140)
        end
        return rename(player, record, args.name)
    end
    if not Server.canView(player, record) then
        return Server.toast(player, tostring(record.name) .. " nao recebe ordens suas.", 255, 140, 140)
    end
    if O.set(record, args.key, args.value) then
        local said = TEXT[args.key] and TEXT[args.key][args.value]
        Server.toast(player, tostring(record.name) .. " " .. tostring(said or "recebeu a ordem") .. ".", 150, 255, 150)
        NPCZ.log(tostring(NPCZ.usernameOf(player)) .. " ordenou " .. tostring(args.key) .. "="
            .. tostring(args.value) .. " a " .. record.id)
    end
end

Events.OnClientCommand.Add(onClientCommand)
