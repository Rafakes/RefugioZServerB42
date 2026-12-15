-- Zones Refugio Z - Comercio (Fase 3): feiras.
--
-- Um admin abre uma feira numa Zona de Comercio por FairHours (ou o tempo
-- pedido). Enquanto ela dura: os pontos da zona nao pagam manutencao (com
-- FairFreeUpkeep), o Kit de Banca monta ali sem espera e fica ate a feira
-- acabar, todo mundo online recebe o aviso e o mapa marca a zona. O
-- Survivor Shop le a feira pela API (fairOfStall) para mostrar o selo.
--
--   adminStartFair  { districtId, name, hours }
--   adminEndFair    { districtId }

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._commerceFairsLoaded then return end
ZRZ._commerceFairsLoaded = true

local C = ZRZ.Commerce
local Server = C.Server
local A = Server.Admin
local HOUR_MS = 3600000

local function announce(key, params)
    local players = getOnlinePlayers and getOnlinePlayers() or nil
    if not players then
        if getPlayer and getPlayer() then Server.info(getPlayer(), key, params) end
        return
    end
    for i = 0, players:size() - 1 do Server.info(players:get(i), key, params) end
end

function A.adminStartFair(player, args, settings)
    local state = Server.getState()
    local district = state.districts[tostring(args.districtId or "")]
    if not district then return Server.reject(player, "district_not_found") end
    local t = Server.now()
    local hours = math.floor(ZRZ.clamp(args.hours, 1, 168, settings.fairHours))
    local name = C.normalizeName(args.name)
    if name == "" then name = "Feira de " .. tostring(district.name) end
    state.fairs[district.id] = {
        districtId = district.id, name = name, by = Server.usernameOf(player),
        startsAt = t, endsAt = t + hours * HOUR_MS,
    }
    Server.commit("fair_start", Server.usernameOf(player), nil, name .. " " .. hours .. "h")
    announce("FairStarted", { name, tostring(district.name), tostring(hours) })
end

function A.adminEndFair(player, args)
    local state = Server.getState()
    local fair = state.fairs[tostring(args.districtId or "")]
    if not fair then return Server.reject(player, "fair_not_found") end
    state.fairs[fair.districtId] = nil
    Server.commit("fair_end", Server.usernameOf(player), nil, tostring(fair.name))
    announce("FairEnded", { tostring(fair.name) })
end

--- Tira as feiras vencidas. Exposto para os testes.
function Server.expireFairs(t)
    local state = Server.getState()
    if not state then return false end
    t = t or Server.now()
    local ended = {}
    for id, fair in pairs(state.fairs) do
        if (tonumber(fair.endsAt) or 0) <= t then ended[#ended + 1] = id end
    end
    for _, id in ipairs(ended) do
        local fair = state.fairs[id]
        state.fairs[id] = nil
        announce("FairEnded", { tostring(fair.name) })
    end
    if #ended > 0 then Server.commit("fair_expire", "server", nil, tostring(#ended)) end
    return #ended > 0
end

-- Na feira, o tempo pago nao corre (a cobranca so volta quando ela acaba).
Server.upkeepHooks[#Server.upkeepHooks + 1] = function(stall, t, settings, state)
    if not settings.fairFreeUpkeep or stall.origin == "kit" then return nil end
    local fair = C.fairOfStall(stall, state.fairs, state.districts, t)
    if fair then
        -- Empurra o vencimento pelo tempo que passou desde a ultima passada
        -- (na primeira, desde o inicio da feira).
        local last = tonumber(stall.fairLastAt) or tonumber(fair.startsAt) or t
        stall.paidUntil = math.max(tonumber(stall.paidUntil) or 0, last) + math.max(0, t - last)
        stall.fairLastAt = t
    else
        stall.fairLastAt = nil
    end
    return nil
end

Events.EveryTenMinutes.Add(function()
    if not (Server.isReady and Server.isReady()) then return end
    local ok, err = pcall(Server.expireFairs)
    if not ok then ZRZ.log("ERROR", "Comercio: falha ao encerrar feiras: " .. tostring(err)) end
end)
