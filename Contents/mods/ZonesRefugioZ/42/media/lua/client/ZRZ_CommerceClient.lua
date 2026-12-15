-- Zones Refugio Z - Comercio: estado no cliente, pedidos e mensagens.
--
-- O servidor manda o estado inteiro (pontos + zonas de comercio) a cada
-- mudanca; aqui so guardamos, respondemos as telas e mostramos avisos.
-- Nada daqui decide: toda regra e conferida de novo no servidor.

if isServer() and not isClient() then return end

require "ZRZ_CommerceShared"

local ZRZ = ZonesRefugioZ
if ZRZ._commerceClientLoaded then return end
ZRZ._commerceClientLoaded = true

local C = ZRZ.Commerce
C.Client = C.Client or {}
local Client = C.Client
local MODULE = C.MODULE

local snapshot = { revision = -1, enabled = false, stalls = {}, districts = {}, fairs = {}, serverNow = 0, bankAvailable = false }
local synchronized = false
local clockOffset = 0
local listeners = {}
local badTiles = nil
local badTilesUntil = 0
local requestedAt = 0
local BAD_TILES_MS = 6000
local RETRY_MS = 8000

local function localNow()
    return getTimestampMs and getTimestampMs() or 0
end

--- Texto traduzido com reserva em PT-BR (a chave faltando nunca aparece crua).
function Client.tr(key, fallback, ...)
    local params = { ... }
    local text = getText and getText(key, unpack(params)) or key
    if text == nil or text == key then
        text = tostring(fallback or key)
        for i, value in ipairs(params) do text = string.gsub(text, "%%" .. i, tostring(value)) end
    end
    return text
end
local tr = Client.tr

function Client.username()
    local player = getPlayer()
    local ok, name = pcall(function() return player:getUsername() end)
    return ok and name and tostring(name) or ""
end

function Client.isStaff()
    if isClient() and isServer() then return true end
    local player = getPlayer()
    if not player then return false end
    local ok, result = pcall(function() return player:isAccessLevel("admin") or player:isAccessLevel("gm") end)
    if ok and result then return true end
    local okLevel, level = pcall(function() return string.lower(tostring(player:getAccessLevel() or "")) end)
    return okLevel and (level == "admin" or level == "gm")
end

function Client.getSnapshot() return snapshot end
function Client.isSynchronized() return synchronized end
function Client.serverNow() return localNow() + clockOffset end
function Client.settings() return C.settings() end

function Client.stallAt(x, y, z) return C.stallAt(snapshot.stalls, x, y, z) end
function Client.districtAt(x, y, z) return C.districtAt(snapshot.districts, x, y, z) end

function Client.myStalls()
    local out, me = {}, Client.username()
    for _, stall in pairs(snapshot.stalls) do
        if C.isOwner(stall, me) then out[#out + 1] = stall end
    end
    table.sort(out, function(a, b) return tostring(a.id) < tostring(b.id) end)
    return out
end

--- Pontos em que o jogador e socio (nao dono).
function Client.partnerStalls()
    local out, me = {}, Client.username()
    for _, stall in pairs(snapshot.stalls) do
        if C.isPartner(stall, me) then out[#out + 1] = stall end
    end
    table.sort(out, function(a, b) return tostring(a.id) < tostring(b.id) end)
    return out
end

--- Feira ativa na zona do ponto (ou nil).
function Client.fairOfStall(stall)
    return C.fairOfStall(stall, snapshot.fairs, snapshot.districts, Client.serverNow())
end

--- Feira ativa numa zona de comercio (ou nil).
function Client.fairOfDistrict(districtId)
    local fair = snapshot.fairs and snapshot.fairs[tostring(districtId or "")] or nil
    if C.fairActive(fair, Client.serverNow()) then return fair end
    return nil
end

--- Tiles recusados pelo servidor no ultimo pedido (pintados em vermelho).
function Client.getBadTiles()
    if badTiles and localNow() > badTilesUntil then badTiles = nil end
    return badTiles
end

--- fn(snapshot) a cada estado novo.
function Client.onChange(fn)
    if type(fn) == "function" then listeners[#listeners + 1] = fn end
end

local function notify()
    for _, fn in ipairs(listeners) do pcall(fn, snapshot) end
end

function Client.send(command, args)
    args = args or {}
    if sendClientCommand then
        sendClientCommand(MODULE, command, args)
    elseif isServer() then
        triggerEvent("OnClientCommand", MODULE, command, getPlayer(), args)
    end
end

function Client.requestSnapshot()
    requestedAt = localNow()
    Client.send("requestSnapshot", {})
end

--- Aviso na tela: toast do kit quando existe, senao a nota sobre a cabeca.
function Client.notify(text, kind)
    if RZUI and RZUI.Toast and RZUI.Toast.show then
        local ok = pcall(RZUI.Toast.show, tostring(text), kind or "info")
        if ok then return end
    end
    local player = getPlayer()
    if player and player.setHaloNote then
        local c = kind == "bad" and { 255, 90, 80 } or (kind == "good" and { 120, 230, 130 } or { 255, 240, 160 })
        pcall(function() player:setHaloNote(tostring(text), c[1], c[2], c[3], 350) end)
    end
end

-- Reserva PT-BR das mensagens do servidor (as traducoes ficam em UI.json).
local MESSAGES = {
    UI_ZRZ_Commerce_Err_claims_disabled = "Os jogadores nao podem abrir pontos neste servidor.",
    UI_ZRZ_Commerce_Err_limit_reached = "Voce ja tem o maximo de pontos (%1).",
    UI_ZRZ_Commerce_Err_invalid_rect = "Area invalida.",
    UI_ZRZ_Commerce_Err_too_far = "Chegue mais perto do local.",
    UI_ZRZ_Commerce_Err_too_small = "Area menor que o tamanho minimo.",
    UI_ZRZ_Commerce_Err_too_big = "Area maior que o tamanho maximo.",
    UI_ZRZ_Commerce_Err_outside_zone = "Fora de uma Zona de Comercio.",
    UI_ZRZ_Commerce_Err_near_stall = "Muito perto de outro ponto.",
    UI_ZRZ_Commerce_Err_not_loaded = "Parte da area nao esta carregada; chegue mais perto.",
    UI_ZRZ_Commerce_Err_building = "Nao pode ser dentro de um predio.",
    UI_ZRZ_Commerce_Err_water = "Nao pode ser na agua.",
    UI_ZRZ_Commerce_Err_safehouse = "Nao pode ser dentro de uma safehouse.",
    UI_ZRZ_Commerce_Err_construction = "Tem construcao no local (parede, porta, cerca...).",
    UI_ZRZ_Commerce_Err_bank_missing = "Banco do Survivor Shop indisponivel.",
    UI_ZRZ_Commerce_Err_bank_account_missing = "Conta do banco nao encontrada.",
    UI_ZRZ_Commerce_Err_insufficient_funds = "Dinheiro insuficiente (precisa de $%1).",
    UI_ZRZ_Commerce_Err_stall_not_found = "Ponto nao encontrado.",
    UI_ZRZ_Commerce_Err_lot_taken = "Este lote ja tem dono.",
    UI_ZRZ_Commerce_Err_lot_vacant = "Este lote esta vago.",
    UI_ZRZ_Commerce_Err_not_owner = "Este ponto nao e seu.",
    UI_ZRZ_Commerce_Err_invalid_direction = "Direcao invalida.",
    UI_ZRZ_Commerce_Err_stand_inside = "Fique dentro do seu ponto para expandir.",
    UI_ZRZ_Commerce_Err_upkeep_free = "Este ponto nao tem manutencao.",
    UI_ZRZ_Commerce_Err_prepaid_full = "Ja esta pago pelo maximo de %1 dias.",
    UI_ZRZ_Commerce_Err_district_not_found = "Zona de Comercio nao encontrada.",
    UI_ZRZ_Commerce_Err_admin_required = "Somente admin.",
    UI_ZRZ_Commerce_Err_disabled = "O comercio esta desligado.",
    UI_ZRZ_Commerce_Err_not_ready = "O comercio ainda esta carregando.",
    UI_ZRZ_Commerce_Err_server_error = "Erro no servidor; avise um admin.",
    UI_ZRZ_Commerce_Err_unknown_command = "Pedido desconhecido.",
    UI_ZRZ_Commerce_Err_kit_fixed = "A banca do kit nao expande nem paga manutencao.",
    UI_ZRZ_Commerce_Err_kit_disabled = "O Kit de Banca esta desligado neste servidor.",
    UI_ZRZ_Commerce_Err_kit_one = "Voce ja tem uma banca montada.",
    UI_ZRZ_Commerce_Err_kit_missing = "Voce precisa de um Kit de Banca no inventario.",
    UI_ZRZ_Commerce_Err_kit_cooldown = "Espere %1 para montar outra banca.",
    UI_ZRZ_Commerce_Err_partner_not_found = "Jogador \"%1\" nao esta online.",
    UI_ZRZ_Commerce_Err_partner_is_owner = "O dono ja trabalha no ponto.",
    UI_ZRZ_Commerce_Err_partner_exists = "%1 ja e socio.",
    UI_ZRZ_Commerce_Err_partner_limit = "Limite de %1 socio(s) por ponto.",
    UI_ZRZ_Commerce_Err_fair_not_found = "Nao ha feira nesta zona.",
    UI_ZRZ_Commerce_Msg_Claimed = "Ponto \"%1\" aberto! Pago: $%2.",
    UI_ZRZ_Commerce_Msg_Rented = "Lote alugado: \"%1\". Pago: $%2.",
    UI_ZRZ_Commerce_Msg_Expanded = "Ponto agora com %1x%2. Pago: $%3.",
    UI_ZRZ_Commerce_Msg_Paid = "Manutencao paga: %1 dia(s), $%2.",
    UI_ZRZ_Commerce_Msg_Saved = "Ponto \"%1\" salvo.",
    UI_ZRZ_Commerce_Msg_Closed_released = "Voce abandonou o ponto \"%1\".",
    UI_ZRZ_Commerce_Msg_Closed_evicted = "Um admin fechou seu ponto \"%1\".",
    UI_ZRZ_Commerce_Msg_Closed_unpaid = "Seu ponto \"%1\" fechou: manutencao nao paga.",
    UI_ZRZ_Commerce_Msg_Closed_inactive = "Seu ponto \"%1\" fechou por inatividade.",
    UI_ZRZ_Commerce_Msg_DistrictCreated = "Zona de Comercio \"%1\" criada (%2x%3).",
    UI_ZRZ_Commerce_Msg_DistrictDeleted = "Zona de Comercio \"%1\" removida.",
    UI_ZRZ_Commerce_Msg_LotCreated = "Lote \"%1\" criado (%2x%3).",
    UI_ZRZ_Commerce_Msg_Removed = "Ponto \"%1\" removido.",
    UI_ZRZ_Commerce_Msg_Closed_expired = "Sua banca \"%1\" foi desmontada (tempo acabou).",
    UI_ZRZ_Commerce_Msg_Closed_removed = "Um admin removeu seu ponto \"%1\".",
    UI_ZRZ_Commerce_Msg_KitPlaced = "Banca \"%1\" montada! Desmonta em %2.",
    UI_ZRZ_Commerce_Msg_PartnerAdded = "%1 agora e socio de \"%2\".",
    UI_ZRZ_Commerce_Msg_PartnerInvited = "Voce virou socio de \"%1\" (dono: %2).",
    UI_ZRZ_Commerce_Msg_PartnerRemoved = "%1 saiu da sociedade de \"%2\".",
    UI_ZRZ_Commerce_Msg_PartnerLeft = "Voce saiu da sociedade de \"%2\".",
    UI_ZRZ_Commerce_Msg_PartnerDropped = "Voce nao e mais socio de \"%1\".",
    UI_ZRZ_Commerce_Msg_FairStarted = "Feira \"%1\" aberta em %2 por %3h!",
    UI_ZRZ_Commerce_Msg_FairEnded = "A feira \"%1\" acabou.",
}

local function message(args)
    local key = tostring(args.messageKey or "")
    local params = type(args.messageArgs) == "table" and args.messageArgs or {}
    return tr(key, MESSAGES[key] or key, unpack(params))
end

local function onServerCommand(module, command, args)
    if module ~= MODULE then return end
    args = type(args) == "table" and args or {}
    if command == "snapshot" then
        snapshot = {
            revision = tonumber(args.revision) or 0,
            enabled = args.enabled == true,
            serverNow = tonumber(args.serverNow) or 0,
            bankAvailable = args.bankAvailable == true,
            stalls = type(args.stalls) == "table" and args.stalls or {},
            districts = type(args.districts) == "table" and args.districts or {},
            fairs = type(args.fairs) == "table" and args.fairs or {},
            audit = type(args.audit) == "table" and args.audit or nil,
        }
        if snapshot.serverNow > 0 then clockOffset = snapshot.serverNow - localNow() end
        synchronized = true
        notify()
    elseif command == "rejected" then
        if type(args.badTiles) == "table" and #args.badTiles > 0 then
            badTiles = args.badTiles
            badTilesUntil = localNow() + BAD_TILES_MS
        end
        Client.notify(message(args), "bad")
    elseif command == "info" then
        Client.notify(message(args), "good")
    end
end

local function onTick()
    if synchronized then return end
    if localNow() - requestedAt >= RETRY_MS then Client.requestSnapshot() end
end

Events.OnServerCommand.Add(onServerCommand)
Events.OnGameStart.Add(Client.requestSnapshot)
Events.OnTick.Add(onTick)
