-- Zones Refugio Z - Comercio: API do servidor para outros mods.
--
-- O Survivor Shop (janela Comercio Local, Fase 2) usa isto para saber onde
-- fica cada loja e se o comprador esta dentro dela (compra sem taxa). Tudo
-- devolve copias: quem chama nunca muda o estado do comercio por aqui.
--
--   ZonesRefugioZ.Commerce.API.isReady()
--   ZonesRefugioZ.Commerce.API.getStall(stallId)          -> ponto | nil
--   ZonesRefugioZ.Commerce.API.getStallAt(x, y, z)        -> ponto | nil
--   ZonesRefugioZ.Commerce.API.listStalls()               -> { ponto, ... }
--   ZonesRefugioZ.Commerce.API.listStallsOf(username)     -> { ponto, ... }
--   ZonesRefugioZ.Commerce.API.isInsideStall(player, id)  -> boolean
--   ZonesRefugioZ.Commerce.API.ownerOf(stallId)           -> username | nil
--   ZonesRefugioZ.Commerce.API.onStallClosed(fn)          fn(stallCopy, reason)
--   ZonesRefugioZ.Commerce.API.canWork(stallId, username) -> dono ou socio
--   ZonesRefugioZ.Commerce.API.isPartner(stallId, username)
--   ZonesRefugioZ.Commerce.API.fairOfStall(stallId)       -> feira ativa | nil
--   ZonesRefugioZ.Commerce.API.listFairs()                -> { feira, ... }
--
-- Ponto: { id, name, kind, origin, ownerUser, ownerName, ownerKey, rect, districtId,
--          partners = { {user, name} }, expiresAt (banca do kit) }
-- Feira: { districtId, name, startsAt, endsAt }

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._commerceApiLoaded then return end
ZRZ._commerceApiLoaded = true

local C = ZRZ.Commerce
C.API = C.API or {}
local API = C.API

local function stalls()
    local state = C.Server and C.Server.getState and C.Server.getState() or nil
    return state and state.stalls or {}
end

local function copy(stall)
    if not stall then return nil end
    return {
        id = stall.id, name = stall.name, kind = stall.kind, origin = stall.origin,
        ownerUser = stall.ownerUser, ownerName = stall.ownerName, ownerKey = stall.ownerKey,
        rect = C.copyRect(stall.rect), districtId = stall.districtId,
        partners = ZRZ.deepCopy(stall.partners or {}), expiresAt = stall.expiresAt,
    }
end

local function state()
    return C.Server and C.Server.getState and C.Server.getState() or nil
end

function API.isReady()
    return C.Server ~= nil and C.Server.isReady ~= nil and C.Server.isReady() == true
end

function API.getStall(stallId)
    return copy(stalls()[tostring(stallId or "")])
end

function API.getStallAt(x, y, z)
    return copy(C.stallAt(stalls(), x, y, z))
end

function API.listStalls()
    local out = {}
    for _, stall in pairs(stalls()) do out[#out + 1] = copy(stall) end
    return out
end

function API.listStallsOf(username)
    local out = {}
    for _, stall in pairs(stalls()) do
        if C.isOwner(stall, username) then out[#out + 1] = copy(stall) end
    end
    return out
end

function API.isInsideStall(player, stallId)
    local stall = stalls()[tostring(stallId or "")]
    if not stall or not player then return false end
    return C.rectContains(stall.rect, player:getX(), player:getY(), player:getZ())
end

function API.ownerOf(stallId)
    local stall = stalls()[tostring(stallId or "")]
    return stall and stall.ownerUser or nil
end

local closedListeners = {}

function API.onStallClosed(fn)
    if type(fn) == "function" then closedListeners[#closedListeners + 1] = fn end
end

--- Chamado pelo servidor do comercio quando um ponto perde o dono.
function API.notifyStallClosed(stall, reason)
    local snapshot = copy(stall)
    for _, fn in ipairs(closedListeners) do
        local ok, err = pcall(fn, snapshot, reason)
        if not ok then ZRZ.log("WARN", "Comercio: ouvinte de ponto fechado falhou: " .. tostring(err)) end
    end
end

function API.canWork(stallId, username)
    return C.canWork(stalls()[tostring(stallId or "")], username)
end

function API.isPartner(stallId, username)
    return C.isPartner(stalls()[tostring(stallId or "")], username)
end

local function copyFair(fair)
    if not fair then return nil end
    return { districtId = fair.districtId, name = fair.name, startsAt = fair.startsAt, endsAt = fair.endsAt }
end

function API.fairOfStall(stallId)
    local st = state()
    local stall = stalls()[tostring(stallId or "")]
    if not st or not stall then return nil end
    local t = getTimestampMs and getTimestampMs() or 0
    return copyFair(C.fairOfStall(stall, st.fairs, st.districts, t))
end

function API.listFairs()
    local st = state()
    local out = {}
    local t = getTimestampMs and getTimestampMs() or 0
    for _, fair in pairs(st and st.fairs or {}) do
        if C.fairActive(fair, t) then out[#out + 1] = copyFair(fair) end
    end
    return out
end
