-- Zones Refugio Z - Comercio (Fase 3): Kit de Banca.
--
-- O item ZonesRefugioZ.StallKit monta um ponto temporario (origin = "kit")
-- no tamanho base, sem custo de claim e sem manutencao, que desmonta sozinho
-- depois de KitHours. Nao expande e nao conta no limite de pontos fixos; cada
-- jogador tem uma banca por vez e espera KitCooldownHours entre uma e outra
-- (durante uma feira na zona, sem espera). Com KitAnywhere, vale fora das
-- Zonas de Comercio. Desmontar pelo dono devolve o kit; vencer, nao.
--
--   placeKit  { x, y, itemId }

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._commerceKitLoaded then return end
ZRZ._commerceKitLoaded = true

local C = ZRZ.Commerce
local Server = C.Server
local H = Server.Handlers
local NEAR_TILES = 6
local HOUR_MS = 3600000

local Kit = {}
C.Kit = Kit

--- Acha o kit no inventario principal do jogador (pelo id, senao o primeiro).
function Kit.findItem(player, itemId)
    local inv = player and player.getInventory and player:getInventory() or nil
    if not inv then return nil end
    local items = inv:getItems()
    local first = nil
    for i = 0, items:size() - 1 do
        local it = items:get(i)
        local okType, ft = pcall(function() return it:getFullType() end)
        if okType and ft == C.KIT_ITEM then
            first = first or it
            local okId, id = pcall(function() return it:getID() end)
            if okId and itemId ~= nil and tonumber(id) == tonumber(itemId) then return it end
        end
    end
    return first
end

local function removeItem(player, item)
    local inv = player:getInventory()
    local ok = pcall(function()
        if sendRemoveItemFromContainer then sendRemoveItemFromContainer(inv, item) end
        inv:Remove(item)
    end)
    return ok
end

local function giveKit(player)
    pcall(function()
        local item = player:getInventory():AddItem(C.KIT_ITEM)
        if item and sendAddItemToContainer then sendAddItemToContainer(player:getInventory(), item) end
    end)
end

function H.placeKit(player, args, settings)
    if not settings.kitEnabled then return Server.reject(player, "kit_disabled") end
    local state = Server.getState()
    local user = Server.usernameOf(player)
    if C.countKitsOf(state.stalls, user) >= 1 then return Server.reject(player, "kit_one") end
    local item = Kit.findItem(player, args.itemId)
    if not item then return Server.reject(player, "kit_missing") end
    local x, y = tonumber(args.x), tonumber(args.y)
    if not x or not y then return Server.reject(player, "invalid_rect") end
    local t = Server.now()
    local rect = C.baseRect(x, y, math.floor(player:getZ()), settings.baseSize)
    if not Server.playerNearRect(player, rect, NEAR_TILES) then return Server.reject(player, "too_far") end
    local ok, code, bad, district = C.validateRect(rect, {
        stalls = state.stalls, districts = state.districts, settings = settings, kit = true,
    })
    if not ok then return Server.reject(player, code, { badTiles = bad }) end
    local fair = district and C.fairActive(state.fairs[district.id], t) and state.fairs[district.id] or nil
    local waitUntil = state.kitCooldown[string.lower(user)] or 0
    if not fair and waitUntil > t then
        return Server.reject(player, "kit_cooldown", { messageArgs = { C.Kit.hoursText(waitUntil - t) } })
    end
    if not removeItem(player, item) then return Server.reject(player, "kit_missing") end

    local expiresAt = t + settings.kitHours * HOUR_MS
    -- Na feira, a banca fica pelo menos ate a feira acabar.
    if fair then expiresAt = math.max(expiresAt, tonumber(fair.endsAt) or 0) end
    local stall = {
        id = Server.newId("k"), origin = "kit", rect = rect, createdAt = t,
        districtId = district and district.id or nil,
        name = C.normalizeName(args.name) ~= "" and C.normalizeName(args.name) or ("Banca de " .. user),
        kind = C.normalizeKind(args.kind), ownerUser = user, ownerName = user,
        ownerKey = C.Bank and C.Bank.accountKey and C.Bank.accountKey(player) or nil,
        claimedAt = t, lastSeenAt = t, paidUntil = expiresAt, expiresAt = expiresAt, autopay = false, partners = {},
    }
    state.stalls[stall.id] = stall
    Server.commit("kit_place", user, stall.id, stall.name)
    Server.info(player, "KitPlaced", { stall.name, C.Kit.hoursText(expiresAt - t) })
end

function Kit.hoursText(ms)
    local hours = math.max(0, math.ceil((tonumber(ms) or 0) / HOUR_MS))
    return tostring(hours) .. "h"
end

--- Dono desmontou: o kit volta para o inventario.
function Server.onKitPacked(player, stall)
    giveKit(player)
end

-- A banca nao paga manutencao e fecha na hora marcada.
Server.upkeepHooks[#Server.upkeepHooks + 1] = function(stall, t)
    if stall.origin ~= "kit" then return nil end
    if t >= (tonumber(stall.expiresAt) or 0) then return "expired" end
    stall.paidUntil = stall.expiresAt
    return "skip"
end

-- Espera ate a proxima banca comeca quando a banca fecha (vencida ou desmontada).
if C.API and C.API.onStallClosed then
    C.API.onStallClosed(function(stall)
        if not stall or stall.origin ~= "kit" or not stall.ownerUser then return end
        local state = Server.getState()
        local settings = C.settings()
        if state and settings.kitCooldownHours > 0 then
            state.kitCooldown[string.lower(stall.ownerUser)] = Server.now() + settings.kitCooldownHours * HOUR_MS
        end
    end)
end
