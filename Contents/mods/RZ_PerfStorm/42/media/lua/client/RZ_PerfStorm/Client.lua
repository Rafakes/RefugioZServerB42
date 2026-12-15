--[[ RZ_PerfStorm/Client.lua ----------------------------------------------------------------------

    Rede do painel de desempenho. O servidor (mod Java Storm RZ_PerfStorm.jar) responde:
        cliente: sendClientCommand("RZPerfStorm", "req", { tab, sort, win, top, reset })
        servidor: sendServerCommand(player, "RZPerfStorm", "res", { tab, rows, hist, ... })

    A permissao de verdade e checada no servidor (Capability.GetStatistic). Aqui so decidimos se
    mostramos o botao. Sem Storm/jar no servidor ninguem responde: a janela avisa depois de NO_ANSWER_MS.
]]

if not isClient() then
    return
end

RZPerfStorm = RZPerfStorm or {}
local P = RZPerfStorm

P.MODULE = "RZPerfStorm"
P.POLL_MS = 1000
P.NO_ANSWER_MS = 4000
P.TOP = 25

P.data = P.data or {}          -- ultima resposta por aba
P.firstReqAt = nil             -- primeiro pedido ainda sem resposta (para o aviso de "sem servidor")
P.lastReqAt = 0
P.lastResAt = 0

function P.now()
    return getTimestampMs()
end

--- Mostra o botao/abre a janela? (o servidor confere de novo)
function P.canUse()
    local pl = getPlayer()
    if not pl then
        return false
    end
    if Capability and Capability.GetStatistic then
        local ok, role = pcall(pl.getRole, pl)
        if ok and role then
            local ok2, has = pcall(role.hasCapability, role, Capability.GetStatistic)
            if ok2 then
                return has == true
            end
        end
    end
    local ok3, lvl = pcall(pl.getAccessLevel, pl)
    if ok3 and lvl and lvl ~= "" then
        return string.lower(tostring(lvl)) ~= "none"
    end
    return false
end

function P.request(tab, sort, win, reset)
    local args = { tab = tab, sort = sort, win = win, top = P.TOP }
    if reset then
        args.reset = true
    end
    sendClientCommand(P.MODULE, "req", args)
    local now = P.now()
    P.lastReqAt = now
    if not P.firstReqAt then
        P.firstReqAt = now
    end
end

--- Estado da conexao com o lado Java: "ok", "waiting" ou "noserver".
function P.linkState()
    if P.lastResAt > 0 and P.now() - P.lastResAt < P.NO_ANSWER_MS then
        return "ok"
    end
    if P.firstReqAt and P.now() - P.firstReqAt >= P.NO_ANSWER_MS then
        return "noserver"
    end
    return "waiting"
end

--- Tabela vinda da rede -> lista Lua 1..n (as chaves chegam como numeros).
function P.seq(t)
    local out = {}
    if type(t) ~= "table" then
        return out
    end
    local i = 1
    while t[i] ~= nil do
        out[i] = t[i]
        i = i + 1
    end
    return out
end

local function onServerCommand(module, command, args)
    if module ~= P.MODULE or command ~= "res" or type(args) ~= "table" then
        return
    end
    local tab = args.tab or "lua"
    P.data[tab] = args
    P.lastResAt = P.now()
    P.firstReqAt = nil
    if RZPerfStorm_Window and RZPerfStorm_Window.instance then
        RZPerfStorm_Window.instance:onData(tab, args)
    end
end

Events.OnServerCommand.Add(onServerCommand)

function P.open()
    if not P.canUse() then
        if RZUI and RZUI.Toast then
            RZUI.Toast.show(getText("UI_RZPS_NoPermission"), "bad")
        end
        return
    end
    if RZPerfStorm_Window then
        RZPerfStorm_Window.toggle(true)
    end
end
