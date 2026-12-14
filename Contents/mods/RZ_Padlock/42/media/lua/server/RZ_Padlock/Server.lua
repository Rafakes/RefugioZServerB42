--[[ RZ_Padlock/Server.lua ----------------------------------------------------------------------

    Autoridade do cadeado: servidor no MP, o proprio jogo no singleplayer.

    Registro (senha, dono, quem ja acertou a senha) fica num ARQUIVO do servidor
    (Zomboid/Lua/RZPadlock_<mundo>.txt), nao em ModData global: ModData global pode ser pedido
    por qualquer cliente (ModData.request), e a senha nao pode sair do servidor.

    Comandos do cliente (todos com a porta em {x,y,z,n}):
        install{code}  probe{purpose}  auth{code,purpose}  unlock  lock  change{code}  remove
    Respostas: "done"{action,ok,err,...}  "probe"{ok,purpose,...}  "auth"{ok,purpose,left,wait}
               "hide"{x,y,z,n} (para todos: esconder o sprite da barricada)
]]

if isClient() and not isServer() then return end

require "RZ_Padlock/Core"

local P = RZPadlock
local M = P.MODULE

local locks = nil        -- [key] = { x,y,z,n, state, code, owner, auth = { [user] = true | expira } }
local fails = {}         -- [key] = { [user] = { n = erros, till = fim do bloqueio } }  (so memoria)

-- Persistencia -----------------------------------------------------------------------------------

local function fileName()
    local name = "world"
    pcall(function()
        local w = getWorld():getWorld()
        if w and w ~= "" then name = tostring(w) end
    end)
    return "RZPadlock_" .. string.gsub(name, "[^%w_%-]", "_") .. ".txt"
end

local function load()
    locks = {}
    local reader = getFileReader(fileName(), false)
    if not reader then return end
    local line = reader:readLine()
    while line do
        local key, x, y, z, n, state, code, owner =
            string.match(line, "^L|([^|]*)|(-?%d+)|(-?%d+)|(-?%d+)|([NW])|(%a+)|(%d+)|(.*)$")
        if key then
            locks[key] = { x = tonumber(x), y = tonumber(y), z = tonumber(z), n = (n == "N"),
                           state = (state == "open") and "open" or "locked",
                           code = code, owner = owner, auth = {} }
        else
            local akey, user = string.match(line, "^A|([^|]*)|(.*)$")
            if akey and locks[akey] and user ~= "" then locks[akey].auth[user] = true end
        end
        line = reader:readLine()
    end
    reader:close()
end

local function save()
    local writer = getFileWriter(fileName(), true, false)
    if not writer then
        print("[RZ_Padlock] ERRO: nao foi possivel gravar " .. fileName())
        return
    end
    for key, r in pairs(locks) do
        writer:write("L|" .. key .. "|" .. r.x .. "|" .. r.y .. "|" .. r.z .. "|" .. (r.n and "N" or "W")
            .. "|" .. r.state .. "|" .. r.code .. "|" .. tostring(r.owner or "") .. "\n")
        for user, v in pairs(r.auth) do
            if v == true then writer:write("A|" .. key .. "|" .. user .. "\n") end
        end
    end
    writer:close()
end

local function registry()
    if not locks then load() end
    return locks
end

-- Utilitarios ------------------------------------------------------------------------------------

local function reply(player, cmd, args)
    if isServer() then
        sendServerCommand(player, M, cmd, args)
    else
        triggerEvent("OnServerCommand", M, cmd, args)
    end
end

local function broadcast(cmd, args)
    if isServer() then
        sendServerCommand(M, cmd, args)
    else
        triggerEvent("OnServerCommand", M, cmd, args)
    end
end

local function doorRef(a)
    return { x = a.x, y = a.y, z = a.z, n = a.n and true or false }
end

local function done(player, a, action, ok, err, extra)
    local r = doorRef(a)
    r.action = action
    r.ok = ok and true or false
    r.err = err
    if extra then for k, v in pairs(extra) do r[k] = v end end
    reply(player, "done", r)
end

local function near(player, door)
    local sq = door:getSquare()
    if not sq then return false end
    return math.abs(player:getX() - (sq:getX() + 0.5)) <= P.REACH
       and math.abs(player:getY() - (sq:getY() + 0.5)) <= P.REACH
       and math.abs(player:getZ() - sq:getZ()) < 1
end

local function setDoorState(door, state, owner)
    local md = door:getModData()
    md.RZPL_State = state
    md.RZPL_Owner = state and owner or nil
    door:transmitModData()
end

local function authorized(rec, player)
    local user = player:getUsername()
    if rec.owner == user then return true end
    local v = rec.auth[user]
    if v == true then return true end
    if type(v) == "number" and v > getTimestamp() then return true end
    if P.opt("AdminBypass") and P.isAdmin(player) then return true end
    return false
end

--- Regras de onde pode instalar (admin com AdminBypass passa por todas): safehouse dos dois lados
--- da porta (quem nao e membro nao instala na casa dos outros), local comercial (liberado dentro
--- da propria safehouse) e limite.
local function placementError(player, door)
    if P.opt("AdminBypass") and P.isAdmin(player) then return nil end
    local sh = P.doorSafehouse(door)
    if sh then
        if not P.isMemberOf(sh, player) then return "safehouse" end
    elseif P.opt("SafehouseOnly") then
        return "onlysafe"
    end
    if P.commercialBlocks(door, player) then return "commercial" end
    local max = P.opt("MaxPerPlayer") or 0
    if max > 0 then
        local user, count = player:getUsername(), 0
        for _, r in pairs(registry()) do
            if r.owner == user then count = count + 1 end
        end
        if count >= max then return "limit" end
    end
    return nil
end

--- Limpa uma porta que diz ter cadeado mas nao tem registro (arquivo perdido/restaurado).
local function cleanupOrphan(door)
    P.setBarricade(door, false)
    setDoorState(door, nil)
end

--- Passos comuns: porta existe, esta perto, tem registro. Devolve door, key, rec ou nil + erro.
local function resolve(player, a, action)
    local door = P.doorAt(a)
    if not door then return nil, nil, nil, "nodoor" end
    if not near(player, door) then return nil, nil, nil, "far" end
    local key = P.keyOf(doorRef(a))
    local rec = registry()[key]
    if not rec and action ~= "install" then
        if P.hasPadlock(door) then cleanupOrphan(door) end
        return nil, nil, nil, "gone"
    end
    return door, key, rec, nil
end

-- Comandos ---------------------------------------------------------------------------------------

local Cmd = {}

function Cmd.install(player, a)
    local door, key, rec, err = resolve(player, a, "install")
    if not door then return done(player, a, "install", false, err) end
    if rec or P.hasPadlock(door) then return done(player, a, "install", false, "has") end
    if door:isBarricaded() then return done(player, a, "install", false, "barricaded") end
    local code = P.cleanCode(a.code)
    if not code then return done(player, a, "install", false, "code") end
    err = placementError(player, door)
    if err then return done(player, a, "install", false, err) end

    local item = player:getInventory():getFirstTypeRecurse(P.ITEM)
    if not item then return done(player, a, "install", false, "noitem") end
    if not P.setBarricade(door, true, player) then return done(player, a, "install", false, "cant") end

    local container = item:getContainer() or player:getInventory()
    container:Remove(item)
    sendRemoveItemFromContainer(container, item)

    local ref = doorRef(a)
    registry()[key] = { x = ref.x, y = ref.y, z = ref.z, n = ref.n, state = "locked",
                        code = code, owner = player:getUsername(), auth = {} }
    save()
    setDoorState(door, "locked", player:getUsername())
    broadcast("hide", ref)
    done(player, a, "install", true)
end

function Cmd.probe(player, a)
    local door, _, rec, err = resolve(player, a, "probe")
    local r = doorRef(a)
    r.purpose = a.purpose
    if not door then
        r.ok = false
        r.err = err
    else
        r.ok = authorized(rec, player)
    end
    reply(player, "probe", r)
end

function Cmd.auth(player, a)
    local door, key, rec, err = resolve(player, a, "auth")
    local r = doorRef(a)
    r.purpose = a.purpose
    r.ok = false
    if not door then
        r.err = err
        return reply(player, "auth", r)
    end

    local user, now = player:getUsername(), getTimestamp()
    fails[key] = fails[key] or {}
    local f = fails[key][user] or { n = 0, till = 0 }
    fails[key][user] = f
    if f.till > now then
        r.wait = f.till - now
        return reply(player, "auth", r)
    end

    if tostring(a.code or "") == rec.code then
        fails[key][user] = nil
        if P.opt("RememberCode") then
            rec.auth[user] = true
            save()
        else
            rec.auth[user] = now + 60     -- vale so para a acao que vem em seguida
        end
        r.ok = true
    else
        f.n = f.n + 1
        local max = P.opt("MaxAttempts")
        if f.n >= max then
            f.n = 0
            f.till = now + P.opt("LockoutSeconds")
            r.wait = f.till - now
        else
            r.left = max - f.n
        end
    end
    reply(player, "auth", r)
end

function Cmd.unlock(player, a)
    local door, _, rec, err = resolve(player, a, "unlock")
    if not door then return done(player, a, "unlock", false, err) end
    if not authorized(rec, player) then return done(player, a, "unlock", false, "denied") end
    P.setBarricade(door, false)
    rec.state = "open"
    save()
    setDoorState(door, "open", rec.owner)
    done(player, a, "unlock", true)
end

function Cmd.lock(player, a)
    local door, _, rec, err = resolve(player, a, "lock")
    if not door then return done(player, a, "lock", false, err) end
    if rec.state ~= "locked" then
        if not P.setBarricade(door, true, player) then return done(player, a, "lock", false, "cant") end
        rec.state = "locked"
        save()
        setDoorState(door, "locked", rec.owner)
        broadcast("hide", doorRef(a))
    end
    done(player, a, "lock", true)
end

function Cmd.change(player, a)
    local door, _, rec, err = resolve(player, a, "change")
    if not door then return done(player, a, "change", false, err) end
    if not authorized(rec, player) then return done(player, a, "change", false, "denied") end
    local code = P.cleanCode(a.code)
    if not code then return done(player, a, "change", false, "code") end
    rec.code = code
    rec.auth = {}                              -- todo mundo precisa da senha nova
    if P.opt("RememberCode") and rec.owner ~= player:getUsername() then
        rec.auth[player:getUsername()] = true
    end
    save()
    done(player, a, "change", true)
end

function Cmd.remove(player, a)
    local door, key, rec, err = resolve(player, a, "remove")
    if not door then return done(player, a, "remove", false, err) end
    if not authorized(rec, player) then return done(player, a, "remove", false, "denied") end
    P.setBarricade(door, false)
    setDoorState(door, nil)
    registry()[key] = nil
    fails[key] = nil
    save()
    local inv = player:getInventory()
    local item = inv:AddItem(P.ITEM)
    if item then sendAddItemToContainer(inv, item) end
    done(player, a, "remove", true)
end

local function onClientCommand(module, command, player, args)
    if module ~= M or not player or type(args) ~= "table" then return end
    local fn = Cmd[command]
    if not fn then return end
    local ok, e = pcall(fn, player, args)
    if not ok then print("[RZ_Padlock] erro em '" .. tostring(command) .. "': " .. tostring(e)) end
end
Events.OnClientCommand.Add(onClientCommand)

-- Vigilancia -------------------------------------------------------------------------------------
-- A cada poucos segundos passa pelos cadeados cujo quadrado esta carregado: repoe o estado
-- publico da porta, mantem a protecao (ela nao persiste) e trata barricada/porta que sumiu.

local CHECK_SECONDS = 3
local MISS_LIMIT = 3
local nextCheck = 0

local function restoreHealth(o)
    if o and o.getMaxHealth and o.setHealth then
        pcall(function() o:setHealth(o:getMaxHealth()) end)
    end
end

local function enforce()
    local now = getTimestamp()
    if now < nextCheck then return end
    nextCheck = now + CHECK_SECONDS
    local cell = getCell()
    if not cell then return end

    local indestructible = P.opt("Indestructible")
    local drop = nil
    for key, rec in pairs(registry()) do
        if cell:getGridSquare(rec.x, rec.y, rec.z) then
            local door = P.doorAt(rec)
            if not door then
                -- porta destruida ou desmontada: o cadeado vai junto (com folga contra falso alarme)
                rec.miss = (rec.miss or 0) + 1
                if rec.miss >= MISS_LIMIT then drop = drop or {}; drop[#drop + 1] = key end
            else
                rec.miss = nil
                if P.getState(door) ~= rec.state then setDoorState(door, rec.state, rec.owner) end
                if rec.state == "locked" then
                    if not door:isBarricaded() then
                        if indestructible then
                            P.setBarricade(door, true)
                            broadcast("hide", doorRef(rec))
                        else
                            -- arrombaram a barricada: cadeado quebrado
                            setDoorState(door, nil)
                            drop = drop or {}; drop[#drop + 1] = key
                        end
                    else
                        -- o sprite invisivel nao sobrevive ao recarregar o chunk: reaplicar
                        P.hideBarricadesFor(door)
                        if indestructible then
                            restoreHealth(door)
                            restoreHealth(door:getBarricadeOnSameSquare())
                            restoreHealth(door:getBarricadeOnOppositeSquare())
                            P.setProtected(door, true)
                        end
                    end
                elseif door:isBarricaded() then
                    -- cadeado aberto com a barricada dele ainda na porta (bug da 1.0.0): tirar
                    P.setBarricade(door, false)
                end
            end
        end
    end
    if drop then
        for _, key in ipairs(drop) do
            locks[key] = nil
            fails[key] = nil
        end
        save()
    end
end
Events.OnTick.Add(enforce)
