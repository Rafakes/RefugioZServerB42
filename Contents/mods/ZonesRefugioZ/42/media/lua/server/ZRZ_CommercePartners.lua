-- Zones Refugio Z - Comercio (Fase 3): socios do ponto.
--
-- O dono convida ate MaxPartners jogadores (precisam estar online, para nao
-- errar o nome). O socio mexe nos moveis do ponto (protecao) e, no Survivor
-- Shop, repoe o estoque e muda precos; o dinheiro das vendas continua indo
-- para o dono. Ponto fechado ou trocado de dono perde os socios.
--
--   addPartner     { stallId, username }   dono ou staff
--   removePartner  { stallId, username }   dono, staff ou o proprio socio (sair)

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._commercePartnersLoaded then return end
ZRZ._commercePartnersLoaded = true

local C = ZRZ.Commerce
local Server = C.Server
local H = Server.Handlers

local function stallFor(player, args)
    local state = Server.getState()
    local stall = state and state.stalls[tostring(args.stallId or "")] or nil
    if not stall then Server.reject(player, "stall_not_found") return nil end
    if not stall.ownerUser then Server.reject(player, "lot_vacant") return nil end
    return stall
end

function H.addPartner(player, args, settings)
    local stall = stallFor(player, args)
    if not stall then return end
    local me = Server.usernameOf(player)
    if not (C.isOwner(stall, me) or Server.isStaff(player)) then return Server.reject(player, "not_owner") end
    local wanted = ZRZ.trim(args.username, 64)
    if wanted == "" then return Server.reject(player, "partner_not_found") end
    local target = Server.findOnlinePlayer(wanted)
    if not target or not C.sameUser(Server.usernameOf(target), wanted) then
        return Server.reject(player, "partner_not_found", { messageArgs = { wanted } })
    end
    local user = Server.usernameOf(target)
    if C.isOwner(stall, user) then return Server.reject(player, "partner_is_owner") end
    if C.isPartner(stall, user) then return Server.reject(player, "partner_exists", { messageArgs = { user } }) end
    stall.partners = stall.partners or {}
    if #stall.partners >= settings.maxPartners then
        return Server.reject(player, "partner_limit", { messageArgs = { tostring(settings.maxPartners) } })
    end
    stall.partners[#stall.partners + 1] = { user = user, name = user }
    Server.commit("partner_add", me, stall.id, user)
    Server.info(player, "PartnerAdded", { user, tostring(stall.name) })
    Server.info(target, "PartnerInvited", { tostring(stall.name), tostring(stall.ownerName or stall.ownerUser) })
end

function H.removePartner(player, args)
    local stall = stallFor(player, args)
    if not stall then return end
    local me = Server.usernameOf(player)
    local wanted = ZRZ.trim(args.username, 64)
    local leaving = C.sameUser(wanted, me)
    if not (C.isOwner(stall, me) or Server.isStaff(player) or (leaving and C.isPartner(stall, me))) then
        return Server.reject(player, "not_owner")
    end
    local kept, removed = {}, nil
    for _, p in ipairs(stall.partners or {}) do
        if C.sameUser(p.user, wanted) then removed = p.user else kept[#kept + 1] = p end
    end
    if not removed then return Server.reject(player, "partner_not_found", { messageArgs = { wanted } }) end
    stall.partners = kept
    Server.commit("partner_remove", me, stall.id, removed)
    Server.info(player, leaving and "PartnerLeft" or "PartnerRemoved", { removed, tostring(stall.name) })
    local target = not leaving and Server.findOnlinePlayer(removed) or nil
    if target then Server.info(target, "PartnerDropped", { tostring(stall.name) }) end
end
