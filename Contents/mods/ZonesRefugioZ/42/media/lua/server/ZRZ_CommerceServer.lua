-- Zones Refugio Z - Comercio do jogador (Fase 1): servidor autoritativo.
--
-- Guarda as zonas de comercio e os pontos em ModData (C.STORE_KEY), atende
-- os comandos do modulo C.MODULE e cobra a manutencao diaria (tempo real).
--
--   jogador  claim, rentLot, expand, payUpkeep, update, release
--   admin    adminCreateDistrict, adminDeleteDistrict, adminCreateLot,
--            adminRemoveStall (e tudo do jogador em qualquer ponto)
--   fase 3   socios (ZRZ_CommercePartners), Kit de Banca (ZRZ_CommerceKit)
--            e feiras (ZRZ_CommerceFairs): arquivos proprios que registram
--            comandos em Server.Handlers / Server.Admin.
--
-- Manutencao: cada ponto tem `paidUntil`. Vencido, o banco do dono paga um
-- dia sozinho (se `autopay`). Sem saldo, ha `GraceDays` de tolerancia; depois
-- o ponto fecha. Dono sem entrar ha `InactiveDays` tambem perde o ponto.
-- Fechar: ponto do jogador some; lote do admin volta a ficar vago.

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._commerceServerLoaded then return end
ZRZ._commerceServerLoaded = true

require "ZRZ_CommerceShared"
require "ZRZ_CommerceBank"
require "ZRZ_CommerceZones"

local C = ZRZ.Commerce
local Bank = C.Bank
local Zones = C.Zones
local MODULE = C.MODULE
local singlePlayer = isClient() and isServer()

local state = nil
local ready = false
local lastEnabled = nil
local commandAt = {}
local COMMAND_COOLDOWN_MS = 400
local NEAR_TILES = 25
local MAX_DISTRICT_SIDE = 600
local AUDIT_MAX = 100

C.Server = C.Server or {}
local Server = C.Server
-- fn(stall, t, settings, state) -> nil (segue), "skip" (sem cobranca agora) ou motivo de fechar.
Server.upkeepHooks = Server.upkeepHooks or {}

local function now()
    return getTimestampMs and getTimestampMs() or 0
end

local function S() return ZRZ.Server end

local function usernameOf(player)
    if S() and S().usernameOf then return S().usernameOf(player) end
    local ok, value = pcall(function() return player:getUsername() end)
    return ok and value and tostring(value) or "unknown"
end

local function isStaff(player)
    return S() ~= nil and S().isStaff ~= nil and S().isStaff(player) == true
end

-- ------------------------------------------------------------------ envio

local function sendOne(player, command, args)
    if singlePlayer then
        triggerEvent("OnServerCommand", MODULE, command, args or {})
    elseif player then
        sendServerCommand(player, MODULE, command, args or {})
    end
end

local function reject(player, code, extra)
    local args = { code = tostring(code), messageKey = "UI_ZRZ_Commerce_Err_" .. tostring(code) }
    for k, v in pairs(extra or {}) do args[k] = v end
    sendOne(player, "rejected", args)
end

local function info(player, key, params)
    sendOne(player, "info", { messageKey = "UI_ZRZ_Commerce_Msg_" .. tostring(key), messageArgs = params or {} })
end

-- ----------------------------------------------------------------- estado

local function emptyState()
    return { schemaVersion = C.SCHEMA_VERSION, revision = 0, nextId = 1, districts = {}, stalls = {}, audit = {},
        fairs = {}, kitCooldown = {} }
end

local function normalizeStall(raw, id)
    if type(raw) ~= "table" then return nil end
    local rect = C.normalizeRect(raw.rect)
    if not rect then return nil end
    local owner = ZRZ.trim(raw.ownerUser, 64)
    local origin = (raw.origin == "admin" or raw.origin == "kit") and raw.origin or "player"
    if origin ~= "admin" and owner == "" then return nil end
    local partners = {}
    if owner ~= "" and type(raw.partners) == "table" then
        for _, p in ipairs(raw.partners) do
            local user = type(p) == "table" and ZRZ.trim(p.user, 64) or ""
            if user ~= "" and #partners < C.MAX_PARTNERS_CAP then
                partners[#partners + 1] = { user = user, name = ZRZ.trim(p.name or user, 64) }
            end
        end
    end
    return {
        id = tostring(id),
        name = C.normalizeName(raw.name),
        lotName = origin == "admin" and C.normalizeName(raw.lotName or raw.name) or nil,
        kind = C.normalizeKind(raw.kind),
        origin = origin,
        ownerUser = owner ~= "" and owner or nil,
        ownerName = owner ~= "" and ZRZ.trim(raw.ownerName or owner, 64) or nil,
        ownerKey = owner ~= "" and raw.ownerKey and tostring(raw.ownerKey) or nil,
        rect = rect,
        districtId = raw.districtId and tostring(raw.districtId) or nil,
        rentPrice = raw.rentPrice and math.floor(ZRZ.clamp(raw.rentPrice, 0, 100000000, 0)) or nil,
        createdAt = tonumber(raw.createdAt) or 0,
        claimedAt = tonumber(raw.claimedAt) or 0,
        paidUntil = tonumber(raw.paidUntil) or 0,
        lastSeenAt = tonumber(raw.lastSeenAt) or 0,
        autopay = raw.autopay ~= false,
        partners = partners,
        expiresAt = origin == "kit" and (tonumber(raw.expiresAt) or 0) or nil,
        fairLastAt = tonumber(raw.fairLastAt),
    }
end

local function normalizeDistrict(raw, id)
    if type(raw) ~= "table" then return nil end
    local rect = C.normalizeRect(raw.rect)
    if not rect then return nil end
    return {
        id = tostring(id),
        name = C.normalizeName(raw.name),
        rect = rect,
        createdBy = ZRZ.trim(raw.createdBy, 64),
        createdAt = tonumber(raw.createdAt) or 0,
    }
end

local function loadState()
    local stored = ModData.getOrCreate(C.STORE_KEY)
    local loaded = emptyState()
    loaded.revision = math.floor(ZRZ.clamp(stored.revision, 0, 2147483647, 0))
    loaded.nextId = math.floor(ZRZ.clamp(stored.nextId, 1, 2147483647, 1))
    for id, raw in pairs(type(stored.districts) == "table" and stored.districts or {}) do
        local district = normalizeDistrict(raw, id)
        if district then loaded.districts[district.id] = district end
    end
    for id, raw in pairs(type(stored.stalls) == "table" and stored.stalls or {}) do
        local stall = normalizeStall(raw, id)
        if stall then
            loaded.stalls[stall.id] = stall
        else
            ZRZ.log("WARN", "Comercio: ponto salvo invalido ignorado " .. tostring(id))
        end
    end
    if type(stored.audit) == "table" then loaded.audit = ZRZ.deepCopy(stored.audit) end
    for id, raw in pairs(type(stored.fairs) == "table" and stored.fairs or {}) do
        if type(raw) == "table" and loaded.districts[tostring(id)] then
            loaded.fairs[tostring(id)] = {
                districtId = tostring(id), name = C.normalizeName(raw.name), by = ZRZ.trim(raw.by, 64),
                startsAt = tonumber(raw.startsAt) or 0, endsAt = tonumber(raw.endsAt) or 0,
            }
        end
    end
    for user, untilMs in pairs(type(stored.kitCooldown) == "table" and stored.kitCooldown or {}) do
        if tonumber(untilMs) then loaded.kitCooldown[string.lower(tostring(user))] = tonumber(untilMs) end
    end
    state = loaded
    ready = true
    ZRZ.log("INFO", "Comercio: " .. tostring(ZRZ.countTableKeys(state.stalls)) .. " pontos e "
        .. tostring(ZRZ.countTableKeys(state.districts)) .. " zonas de comercio carregados")
end

local function persist()
    if not ready then return end
    local store = ModData.getOrCreate(C.STORE_KEY)
    store.schemaVersion = C.SCHEMA_VERSION
    store.revision = state.revision
    store.nextId = state.nextId
    store.districts = ZRZ.deepCopy(state.districts)
    store.stalls = ZRZ.deepCopy(state.stalls)
    store.audit = ZRZ.deepCopy(state.audit)
    store.fairs = ZRZ.deepCopy(state.fairs)
    store.kitCooldown = ZRZ.deepCopy(state.kitCooldown)
end

local function audit(action, actor, stallId, detail)
    state.audit[#state.audit + 1] = {
        at = now(), action = ZRZ.trim(action, 40), actor = ZRZ.trim(actor, 64),
        stallId = stallId, detail = ZRZ.trim(detail, 160),
    }
    while #state.audit > AUDIT_MAX do table.remove(state.audit, 1) end
end

local function newId(prefix)
    local id = prefix .. tostring(state.nextId)
    state.nextId = state.nextId + 1
    return id
end

-- ---------------------------------------------------------------- snapshot

local function stallPayload(stall, viewer, staff)
    local out = {
        id = stall.id, name = stall.name, kind = stall.kind, origin = stall.origin,
        ownerUser = stall.ownerUser, ownerName = stall.ownerName, rect = C.copyRect(stall.rect),
        districtId = stall.districtId, rentPrice = stall.rentPrice,
        partners = ZRZ.deepCopy(stall.partners or {}), expiresAt = stall.expiresAt,
    }
    if staff or C.isOwner(stall, viewer) then
        out.paidUntil = stall.paidUntil
        out.lastSeenAt = stall.lastSeenAt
        out.autopay = stall.autopay
        out.claimedAt = stall.claimedAt
    end
    return out
end

local function snapshotFor(player)
    local viewer = usernameOf(player)
    local staff = singlePlayer or isStaff(player)
    local stalls, districts = {}, {}
    for id, stall in pairs(state.stalls) do stalls[id] = stallPayload(stall, viewer, staff) end
    for id, district in pairs(state.districts) do
        districts[id] = { id = district.id, name = district.name, rect = C.copyRect(district.rect) }
    end
    return {
        revision = state.revision,
        enabled = C.settings().enabled,
        serverNow = now(),
        bankAvailable = Bank.available(),
        stalls = stalls,
        districts = districts,
        fairs = ZRZ.deepCopy(state.fairs or {}),
        audit = staff and ZRZ.deepCopy(state.audit) or nil,
    }
end

local function sendSnapshot(player)
    if not ready then sendOne(player, "notReady", {}) return end
    sendOne(player, "snapshot", snapshotFor(player))
end

local function broadcastSnapshot()
    if not ready then return end
    if singlePlayer then sendSnapshot(getPlayer()) return end
    local players = getOnlinePlayers()
    if not players then return end
    for i = 0, players:size() - 1 do sendSnapshot(players:get(i)) end
end

--- Grava, espelha nas zonas do ZRZ e avisa todo mundo.
local function commit(action, actor, stallId, detail)
    state.revision = state.revision + 1
    audit(action, actor, stallId, detail)
    persist()
    Zones.reconcile(state, C.settings().enabled)
    broadcastSnapshot()
end

-- ---------------------------------------------------------------- regras

local function rateLimited(player)
    local key = usernameOf(player)
    local t = now()
    if commandAt[key] and t - commandAt[key] < COMMAND_COOLDOWN_MS then return true end
    commandAt[key] = t
    return false
end

local function playerNearRect(player, rect, tiles)
    local px, py = player:getX(), player:getY()
    local dx = math.max(rect.x1 - px, 0, px - rect.x2 - 1)
    local dy = math.max(rect.y1 - py, 0, py - rect.y2 - 1)
    return math.floor(player:getZ()) == (rect.z or 0) and (dx * dx + dy * dy) <= tiles * tiles
end

local function canManage(player, stall)
    return isStaff(player) or C.isOwner(stall, usernameOf(player))
end

local function remainingPrepaidMs(stall, t)
    return math.max(0, (tonumber(stall.paidUntil) or 0) - t)
end

local function setOwner(stall, player, name, kind, settings)
    local t = now()
    local user = usernameOf(player)
    stall.ownerUser = user
    stall.ownerName = user
    stall.ownerKey = Bank.accountKey(player)
    stall.name = name ~= "" and name or ("Loja de " .. user)
    stall.kind = kind
    stall.claimedAt = t
    stall.lastSeenAt = t
    stall.autopay = true
    stall.paidUntil = t + settings.prepaidDaysOnClaim * C.DAY_MS
end

local function clearOwner(stall)
    stall.ownerUser, stall.ownerName, stall.ownerKey = nil, nil, nil
    stall.paidUntil, stall.lastSeenAt, stall.claimedAt = 0, 0, 0
    stall.autopay = true
    stall.partners = {}
    stall.name = stall.lotName or stall.name
end

--- Fecha um ponto: o do jogador some, o lote do admin fica vago.
local function findOnlinePlayer(username)
    if singlePlayer then return getPlayer() end
    local players = getOnlinePlayers and getOnlinePlayers() or nil
    for i = 0, (players and players:size() or 0) - 1 do
        local p = players:get(i)
        if C.sameUser(usernameOf(p), username) then return p end
    end
    return nil
end

local function closeStall(stall, reason, actor)
    local owner = stall.ownerUser
    local name = stall.name or ""
    if C.API and C.API.notifyStallClosed then C.API.notifyStallClosed(stall, reason) end
    if stall.origin == "admin" then
        clearOwner(stall)
    else
        state.stalls[stall.id] = nil
    end
    audit("close_" .. tostring(reason), actor or "server", stall.id, tostring(owner or ""))
    local target = owner and findOnlinePlayer(owner) or nil
    if target then info(target, "Closed_" .. tostring(reason), { name }) end
end

local function claimCost(stall, settings)
    local price = stall and stall.rentPrice
    if price == nil then price = settings.claimCost end
    return price
end

-- --------------------------------------------------------------- comandos

local Handlers = {}

function Handlers.requestSnapshot(player)
    sendSnapshot(player)
end

function Handlers.claim(player, args, settings)
    if not settings.allowPlayerClaims and not isStaff(player) then return reject(player, "claims_disabled") end
    local user = usernameOf(player)
    if C.countOwnedBy(state.stalls, user) >= settings.maxStallsPerPlayer then
        return reject(player, "limit_reached", { messageArgs = { tostring(settings.maxStallsPerPlayer) } })
    end
    local x, y = tonumber(args.x), tonumber(args.y)
    if not x or not y then return reject(player, "invalid_rect") end
    local rect = C.baseRect(x, y, math.floor(player:getZ()), settings.baseSize)
    if not playerNearRect(player, rect, NEAR_TILES) then return reject(player, "too_far") end
    local ok, code, bad, district = C.validateRect(rect, {
        stalls = state.stalls, districts = state.districts, settings = settings,
    })
    if not ok then return reject(player, code, { badTiles = bad }) end

    local cost = settings.claimCost + settings.prepaidDaysOnClaim * C.upkeepPerDay(rect, settings)
    if cost > 0 and not Bank.available() then return reject(player, "bank_missing") end
    local paid, payCode = Bank.charge(player, cost, "Comercio: novo ponto")
    if not paid then return reject(player, payCode, { messageArgs = { tostring(cost) } }) end

    local stall = {
        id = newId("s"), origin = "player", rect = rect, createdAt = now(),
        districtId = district and district.id or nil,
    }
    setOwner(stall, player, C.normalizeName(args.name), C.normalizeKind(args.kind), settings)
    state.stalls[stall.id] = stall
    commit("claim", user, stall.id, stall.name .. " $" .. tostring(cost))
    info(player, "Claimed", { stall.name, tostring(cost) })
end

function Handlers.rentLot(player, args, settings)
    local stall = state.stalls[tostring(args.stallId or "")]
    if not stall then return reject(player, "stall_not_found") end
    if stall.origin ~= "admin" or stall.ownerUser then return reject(player, "lot_taken") end
    local user = usernameOf(player)
    if C.countOwnedBy(state.stalls, user) >= settings.maxStallsPerPlayer then
        return reject(player, "limit_reached", { messageArgs = { tostring(settings.maxStallsPerPlayer) } })
    end
    if not playerNearRect(player, stall.rect, NEAR_TILES) then return reject(player, "too_far") end
    local cost = claimCost(stall, settings) + settings.prepaidDaysOnClaim * C.upkeepPerDay(stall.rect, settings)
    if cost > 0 and not Bank.available() then return reject(player, "bank_missing") end
    local paid, payCode = Bank.charge(player, cost, "Comercio: aluguel de lote")
    if not paid then return reject(player, payCode, { messageArgs = { tostring(cost) } }) end
    stall.lotName = stall.lotName or stall.name
    setOwner(stall, player, C.normalizeName(args.name), C.normalizeKind(args.kind), settings)
    commit("rent", user, stall.id, stall.name .. " $" .. tostring(cost))
    info(player, "Rented", { stall.name, tostring(cost) })
end

function Handlers.expand(player, args, settings)
    local stall = state.stalls[tostring(args.stallId or "")]
    if not stall then return reject(player, "stall_not_found") end
    if not canManage(player, stall) then return reject(player, "not_owner") end
    if not stall.ownerUser then return reject(player, "lot_vacant") end
    if stall.origin == "kit" then return reject(player, "kit_fixed") end
    local direction = tostring(args.direction or "")
    if not C.DIRECTION_SET[direction] then return reject(player, "invalid_direction") end
    if not playerNearRect(player, stall.rect, 3) then return reject(player, "stand_inside") end
    local rect, strip = C.expandRect(stall.rect, direction, 1)
    local ok, code, bad = C.validateRect(rect, {
        stalls = state.stalls, districts = state.districts, settings = settings,
        ignoreStallId = stall.id, checkRect = strip, skipDistrict = stall.origin == "admin",
    })
    if not ok then return reject(player, code, { badTiles = bad }) end
    local cost = C.expandCost(stall.rect, direction, settings)
    if cost > 0 and not Bank.available() then return reject(player, "bank_missing") end
    local paid, payCode = Bank.charge(player, cost, "Comercio: expansao de " .. tostring(stall.name))
    if not paid then return reject(player, payCode, { messageArgs = { tostring(cost) } }) end

    -- O tempo ja pago vale o mesmo dinheiro com a manutencao nova (maior).
    local t = now()
    local oldDaily, newDaily = C.upkeepPerDay(stall.rect, settings), C.upkeepPerDay(rect, settings)
    if oldDaily > 0 and newDaily > 0 then
        stall.paidUntil = t + math.floor(remainingPrepaidMs(stall, t) * oldDaily / newDaily)
    end
    stall.rect = rect
    local w, h = C.rectSize(rect)
    commit("expand", usernameOf(player), stall.id, direction .. " " .. w .. "x" .. h .. " $" .. tostring(cost))
    info(player, "Expanded", { tostring(w), tostring(h), tostring(cost) })
end

function Handlers.payUpkeep(player, args, settings)
    local stall = state.stalls[tostring(args.stallId or "")]
    if not stall then return reject(player, "stall_not_found") end
    if not canManage(player, stall) then return reject(player, "not_owner") end
    if not stall.ownerUser then return reject(player, "lot_vacant") end
    if stall.origin == "kit" then return reject(player, "kit_fixed") end
    local daily = C.upkeepPerDay(stall.rect, settings)
    if daily <= 0 then return reject(player, "upkeep_free") end
    local t = now()
    local start = math.max(t, stall.paidUntil or 0)
    local roomDays = math.floor((t + settings.maxPrepaidDays * C.DAY_MS - start) / C.DAY_MS)
    local days = math.floor(ZRZ.clamp(args.days, 1, settings.maxPrepaidDays, 1))
    days = math.min(days, roomDays)
    if days <= 0 then return reject(player, "prepaid_full", { messageArgs = { tostring(settings.maxPrepaidDays) } }) end
    local cost = days * daily
    if not Bank.available() then return reject(player, "bank_missing") end
    local paid, payCode = Bank.charge(player, cost, "Comercio: manutencao de " .. tostring(stall.name))
    if not paid then return reject(player, payCode, { messageArgs = { tostring(cost) } }) end
    stall.paidUntil = start + days * C.DAY_MS
    commit("pay", usernameOf(player), stall.id, tostring(days) .. "d $" .. tostring(cost))
    info(player, "Paid", { tostring(days), tostring(cost) })
end

function Handlers.update(player, args)
    local stall = state.stalls[tostring(args.stallId or "")]
    if not stall then return reject(player, "stall_not_found") end
    if not canManage(player, stall) then return reject(player, "not_owner") end
    local name = C.normalizeName(args.name)
    if name ~= "" then
        if stall.ownerUser then stall.name = name else stall.lotName, stall.name = name, name end
    end
    if args.kind ~= nil then stall.kind = C.normalizeKind(args.kind) end
    if args.autopay ~= nil then stall.autopay = args.autopay == true end
    if args.rentPrice ~= nil and isStaff(player) and stall.origin == "admin" then
        stall.rentPrice = math.floor(ZRZ.clamp(args.rentPrice, 0, 100000000, 0))
    end
    commit("update", usernameOf(player), stall.id, stall.name)
    info(player, "Saved", { stall.name })
end

function Handlers.release(player, args)
    local stall = state.stalls[tostring(args.stallId or "")]
    if not stall then return reject(player, "stall_not_found") end
    if not canManage(player, stall) then return reject(player, "not_owner") end
    if not stall.ownerUser then return reject(player, "lot_vacant") end
    local name = stall.name
    local byOwner = C.isOwner(stall, usernameOf(player))
    -- Banca desmontada pelo dono devolve o kit (ZRZ_CommerceKit).
    if stall.origin == "kit" and byOwner and Server.onKitPacked then pcall(Server.onKitPacked, player, stall) end
    closeStall(stall, isStaff(player) and not byOwner and "evicted" or "released",
        usernameOf(player))
    commit("release", usernameOf(player), stall.id, name)
end

-- -------------------------------------------------------------- admin

local Admin = {}

function Admin.adminCreateDistrict(player, args)
    local rect = C.normalizeRect(args.rect)
    if not rect then return reject(player, "invalid_rect") end
    local w, h = C.rectSize(rect)
    if w > MAX_DISTRICT_SIDE or h > MAX_DISTRICT_SIDE then return reject(player, "too_big") end
    local district = {
        id = newId("d"), name = C.normalizeName(args.name), rect = rect,
        createdBy = usernameOf(player), createdAt = now(),
    }
    if district.name == "" then district.name = "Zona de Comercio" end
    state.districts[district.id] = district
    commit("district_create", usernameOf(player), nil, district.name)
    info(player, "DistrictCreated", { district.name, tostring(w), tostring(h) })
end

function Admin.adminDeleteDistrict(player, args)
    local district = state.districts[tostring(args.districtId or "")]
    if not district then return reject(player, "district_not_found") end
    state.districts[district.id] = nil
    commit("district_delete", usernameOf(player), nil, district.name)
    info(player, "DistrictDeleted", { district.name })
end

function Admin.adminCreateLot(player, args, settings)
    local rect = C.normalizeRect(args.rect)
    if not rect then return reject(player, "invalid_rect") end
    local ok, code, _, district = C.validateRect(rect, {
        stalls = state.stalls, districts = state.districts, settings = settings, admin = true,
    })
    if not ok then return reject(player, code) end
    local name = C.normalizeName(args.name)
    if name == "" then name = "Lote comercial" end
    local stall = {
        id = newId("s"), origin = "admin", name = name, lotName = name, kind = C.normalizeKind(args.kind),
        rect = rect, createdAt = now(), districtId = district and district.id or nil,
        rentPrice = args.rentPrice ~= nil and math.floor(ZRZ.clamp(args.rentPrice, 0, 100000000, 0)) or nil,
        paidUntil = 0, lastSeenAt = 0, claimedAt = 0, autopay = true,
    }
    state.stalls[stall.id] = stall
    commit("lot_create", usernameOf(player), stall.id, name)
    local w, h = C.rectSize(rect)
    info(player, "LotCreated", { name, tostring(w), tostring(h) })
end

function Admin.adminRemoveStall(player, args)
    local stall = state.stalls[tostring(args.stallId or "")]
    if not stall then return reject(player, "stall_not_found") end
    if stall.ownerUser and C.API and C.API.notifyStallClosed then C.API.notifyStallClosed(stall, "removed") end
    state.stalls[stall.id] = nil
    commit("remove", usernameOf(player), stall.id, tostring(stall.name) .. " / " .. tostring(stall.ownerUser or "-"))
    info(player, "Removed", { tostring(stall.name) })
end

local function onClientCommand(module, command, player, args)
    if module ~= MODULE then return end
    args = type(args) == "table" and args or {}
    if command == "requestSnapshot" then return Handlers.requestSnapshot(player) end
    if not ready then return reject(player, "not_ready") end
    local settings = C.settings()
    if not settings.enabled then return reject(player, "disabled") end
    if rateLimited(player) then return end
    local handler = Handlers[command]
    if not handler and Admin[command] then
        if not isStaff(player) then return reject(player, "admin_required") end
        handler = Admin[command]
    end
    if not handler then return reject(player, "unknown_command") end
    local ok, err = pcall(handler, player, args, settings)
    if not ok then
        ZRZ.log("ERROR", "Comercio: falha em " .. tostring(command) .. ": " .. tostring(err))
        reject(player, "server_error")
    end
end

-- ------------------------------------------------------------ manutencao

local function onlineUsers()
    local out = {}
    local players = getOnlinePlayers and getOnlinePlayers() or nil
    for i = 0, (players and players:size() or 0) - 1 do
        local p = players:get(i)
        out[string.lower(usernameOf(p))] = p
    end
    if singlePlayer and getPlayer() then out[string.lower(usernameOf(getPlayer()))] = getPlayer() end
    return out
end

--- Uma passada de manutencao. Exposta para os testes.
function Server.runUpkeep(t)
    if not ready then return false end
    local settings = C.settings()
    if not settings.enabled then return false end
    t = t or now()
    local online = onlineUsers()
    local changed = false
    local ids = {}
    for id in pairs(state.stalls) do ids[#ids + 1] = id end
    for _, id in ipairs(ids) do
        local stall = state.stalls[id]
        if stall and stall.ownerUser then
            local ownerPlayer = online[string.lower(stall.ownerUser)]
            if ownerPlayer then
                stall.lastSeenAt = t
                -- A chave do banco pode ter mudado (SteamID chega depois do login).
                stall.ownerKey = Bank.accountKey(ownerPlayer) or stall.ownerKey
            end
            -- Ganchos da fase 3: a banca vence por hora marcada; a feira segura a manutencao.
            local verdict = nil
            for _, hook in ipairs(Server.upkeepHooks) do
                local okHook, result = pcall(hook, stall, t, settings, state)
                if okHook and result ~= nil then verdict = result break end
            end
            local daily = C.upkeepPerDay(stall.rect, settings)
            if verdict == "skip" then
                -- nada a cobrar agora
            elseif verdict then
                closeStall(stall, verdict)
                changed = true
            elseif settings.inactiveDays > 0 and t - (stall.lastSeenAt or 0) > settings.inactiveDays * C.DAY_MS then
                closeStall(stall, "inactive")
                changed = true
            elseif daily <= 0 then
                stall.paidUntil = math.max(stall.paidUntil or 0, t)
            elseif t >= (stall.paidUntil or 0) then
                if stall.autopay and stall.ownerKey
                    and Bank.debitKey(stall.ownerKey, daily, "Comercio: manutencao de " .. tostring(stall.name)) then
                    stall.paidUntil = (stall.paidUntil or t) + C.DAY_MS
                    audit("autopay", "server", stall.id, "$" .. tostring(daily))
                    changed = true
                elseif t >= (stall.paidUntil or 0) + settings.graceDays * C.DAY_MS then
                    closeStall(stall, "unpaid")
                    changed = true
                end
            end
        end
    end
    if changed then
        state.revision = state.revision + 1
        persist()
        Zones.reconcile(state, settings.enabled)
        broadcastSnapshot()
    else
        persist()
    end
    return changed
end

local function onEveryTenMinutes()
    if not ready then return end
    local enabled = C.settings().enabled
    if enabled ~= lastEnabled then
        lastEnabled = enabled
        Zones.reconcile(state, enabled)
        broadcastSnapshot()
    elseif enabled then
        -- Corrige zonas mexidas pelo editor de zonas.
        Zones.reconcile(state, enabled)
    end
    local ok, err = pcall(Server.runUpkeep)
    if not ok then ZRZ.log("ERROR", "Comercio: falha na manutencao: " .. tostring(err)) end
end

local function onInitGlobalModData()
    loadState()
    lastEnabled = C.settings().enabled
    Zones.reconcile(state, lastEnabled)
end

-- Leitura para os outros arquivos do servidor (API, testes, fase 3).
Server.isReady = function() return ready end
Server.getState = function() return state end
Server.commit = commit
Server.handle = onClientCommand
Server.Handlers = Handlers
Server.Admin = Admin
Server.reject = reject
Server.info = info
Server.sendOne = sendOne
Server.now = now
Server.usernameOf = usernameOf
Server.isStaff = isStaff
Server.newId = newId
Server.closeStall = closeStall
Server.playerNearRect = playerNearRect
Server.findOnlinePlayer = findOnlinePlayer
Server.broadcastSnapshot = broadcastSnapshot
Server.audit = audit

Events.OnInitGlobalModData.Add(onInitGlobalModData)
Events.OnClientCommand.Add(onClientCommand)
Events.EveryTenMinutes.Add(onEveryTenMinutes)

require "ZRZ_CommerceAPI"
require "ZRZ_CommercePartners"
require "ZRZ_CommerceKit"
require "ZRZ_CommerceFairs"
