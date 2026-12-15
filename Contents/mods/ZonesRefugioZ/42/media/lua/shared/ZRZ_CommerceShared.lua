-- Zones Refugio Z - Comercio do jogador (Fase 1): constantes e regras puras.
--
-- Um PONTO COMERCIAL e um retangulo de chao (um andar) com dono. Comeca no
-- tamanho base (4x4 por padrao) e cresce pelo Gerenciador do Comercio,
-- pagando com o dinheiro do banco do Survivor Shop. Uma ZONA DE COMERCIO e
-- uma area desenhada pelo admin; com CommerceOnlyInsideZone ligada, os pontos
-- dos jogadores so podem ficar dentro de uma delas. O admin tambem cria
-- LOTES (pontos sem dono, de qualquer tamanho) que um jogador aluga.
--
-- Este arquivo nao muda estado nenhum: e usado pelo servidor (que decide) e
-- pelo cliente (que so mostra a previa em verde/vermelho).
--
-- Retangulo: { x1, y1, x2, y2, z }, tiles inclusivos, como as areas do ZRZ.

require "ZRZ_Shared"

local ZRZ = ZonesRefugioZ
if ZRZ._commerceSharedLoaded then return end
ZRZ._commerceSharedLoaded = true

ZRZ.Commerce = ZRZ.Commerce or {}
local C = ZRZ.Commerce

C.MODULE = "ZonesRefugioZCommerce"
C.STORE_KEY = "ZonesRefugioZ_Commerce_State"
C.SCHEMA_VERSION = 1
C.SANDBOX = "ZonesRefugioZCommerce"
C.ZONE_SOURCE_STALL = "commerce"
C.ZONE_SOURCE_DISTRICT = "commerce_district"
C.ZONE_PREFIX_STALL = "rzc_stall_"
C.ZONE_PREFIX_DISTRICT = "rzc_district_"
C.ZONE_PRIORITY_STALL = 500
C.ZONE_PRIORITY_DISTRICT = 400
C.DAY_MS = 86400000
C.NAME_MAX = 40
C.MAX_BAD_TILES = 64
C.MAX_ADMIN_SIDE = 64

-- Tipos de ponto. Na Fase 1 so mudam o icone e o texto; as regras proprias
-- (servico, escambo, bonus de comida) chegam nas fases seguintes.
C.KINDS = { "shop", "service", "trade", "food" }
C.KIND_SET = { shop = true, service = true, trade = true, food = true }
C.DIRECTIONS = { "north", "south", "west", "east" }
C.DIRECTION_SET = { north = true, south = true, west = true, east = true }

-- Padroes das opcoes de sandbox (ZonesRefugioZCommerce.*). Iguais aos de
-- media/sandbox-options.txt; usados quando a opcao nao existe.
C.DEFAULTS = {
    Enabled = true,
    AllowPlayerClaims = true,
    OnlyInsideZone = true,
    BaseSize = 4,
    MaxSize = 12,
    MaxStallsPerPlayer = 1,
    MinGapTiles = 1,
    ClaimCost = 500,
    ExpandCostPerTile = 50,
    UpkeepPerTilePerDay = 2,
    PrepaidDaysOnClaim = 3,
    MaxPrepaidDays = 30,
    GraceDays = 2,
    InactiveDays = 14,
    -- Fase 3
    MaxPartners = 3,
    KitEnabled = true,
    KitHours = 24,
    KitCooldownHours = 12,
    KitAnywhere = true,
    FairHours = 2,
    FairFreeUpkeep = true,
    OwnerCanBuild = true,
}

-- Kit de Banca: item que monta um ponto temporario (origin = "kit").
C.KIT_ITEM = "ZonesRefugioZ.StallKit"
C.MAX_PARTNERS_CAP = 10

local function sandboxValue(name)
    -- Sem "a and b or nil": uma opcao false viraria nil e cairia no padrao.
    local value = nil
    if ZRZ.getSandboxOption then value = ZRZ.getSandboxOption(C.SANDBOX, name) end
    if value == nil then return C.DEFAULTS[name] end
    return value
end

local function intOption(name, minimum, maximum)
    local fallback = C.DEFAULTS[name]
    return math.floor(ZRZ.clamp(sandboxValue(name), minimum, maximum, fallback))
end

local function boolOption(name)
    local value = sandboxValue(name)
    if type(value) == "boolean" then return value end
    return C.DEFAULTS[name] == true
end

--- Todas as opcoes lidas uma vez, ja limitadas.
function C.settings()
    local base = intOption("BaseSize", 2, 16)
    local maxSize = math.max(base, intOption("MaxSize", 2, C.MAX_ADMIN_SIDE))
    return {
        enabled = boolOption("Enabled") and ZRZ.sandboxEnabled(),
        allowPlayerClaims = boolOption("AllowPlayerClaims"),
        onlyInsideZone = boolOption("OnlyInsideZone"),
        baseSize = base,
        maxSize = maxSize,
        maxStallsPerPlayer = intOption("MaxStallsPerPlayer", 0, 20),
        minGapTiles = intOption("MinGapTiles", 0, 10),
        claimCost = intOption("ClaimCost", 0, 100000000),
        expandCostPerTile = intOption("ExpandCostPerTile", 0, 100000000),
        upkeepPerTilePerDay = intOption("UpkeepPerTilePerDay", 0, 100000000),
        prepaidDaysOnClaim = intOption("PrepaidDaysOnClaim", 0, 365),
        maxPrepaidDays = math.max(1, intOption("MaxPrepaidDays", 1, 365)),
        graceDays = intOption("GraceDays", 0, 60),
        inactiveDays = intOption("InactiveDays", 0, 365),
        maxPartners = intOption("MaxPartners", 0, C.MAX_PARTNERS_CAP),
        kitEnabled = boolOption("KitEnabled"),
        kitHours = math.max(1, intOption("KitHours", 1, 720)),
        kitCooldownHours = intOption("KitCooldownHours", 0, 720),
        kitAnywhere = boolOption("KitAnywhere"),
        fairHours = math.max(1, intOption("FairHours", 1, 168)),
        fairFreeUpkeep = boolOption("FairFreeUpkeep"),
        ownerCanBuild = boolOption("OwnerCanBuild"),
    }
end

-- ----------------------------------------------------------------- textos

function C.normalizeName(value)
    local name = ZRZ.trim(value, C.NAME_MAX)
    name = string.gsub(name, "[%c]", "")
    return name
end

function C.normalizeKind(value)
    value = tostring(value or "")
    if C.KIND_SET[value] then return value end
    return "shop"
end

function C.sameUser(a, b)
    a = string.lower(tostring(a or ""))
    return a ~= "" and a == string.lower(tostring(b or ""))
end

-- -------------------------------------------------------------- retangulos

function C.normalizeRect(rect)
    if type(rect) ~= "table" then return nil end
    local x1, y1 = tonumber(rect.x1), tonumber(rect.y1)
    local x2, y2 = tonumber(rect.x2), tonumber(rect.y2)
    if not x1 or not y1 or not x2 or not y2 then return nil end
    x1, y1, x2, y2 = math.floor(x1), math.floor(y1), math.floor(x2), math.floor(y2)
    if x1 > x2 then x1, x2 = x2, x1 end
    if y1 > y2 then y1, y2 = y2, y1 end
    local z = math.floor(ZRZ.clamp(rect.z, -32, 32, 0))
    return { x1 = x1, y1 = y1, x2 = x2, y2 = y2, z = z }
end

function C.copyRect(rect)
    return { x1 = rect.x1, y1 = rect.y1, x2 = rect.x2, y2 = rect.y2, z = rect.z or 0 }
end

function C.rectSize(rect)
    return rect.x2 - rect.x1 + 1, rect.y2 - rect.y1 + 1
end

function C.rectTiles(rect)
    local w, h = C.rectSize(rect)
    return w * h
end

function C.rectCenter(rect)
    return (rect.x1 + rect.x2 + 1) / 2, (rect.y1 + rect.y2 + 1) / 2
end

function C.rectContains(rect, x, y, z)
    if not rect then return false end
    x, y = math.floor(tonumber(x) or 0), math.floor(tonumber(y) or 0)
    if z ~= nil and math.floor(tonumber(z) or 0) ~= (rect.z or 0) then return false end
    return x >= rect.x1 and x <= rect.x2 and y >= rect.y1 and y <= rect.y2
end

function C.rectInside(inner, outer)
    return inner.x1 >= outer.x1 and inner.x2 <= outer.x2
        and inner.y1 >= outer.y1 and inner.y2 <= outer.y2
        and (inner.z or 0) == (outer.z or 0)
end

--- Dois retangulos se tocam a menos de `gap` tiles (mesmo andar).
function C.rectsNear(a, b, gap)
    if (a.z or 0) ~= (b.z or 0) then return false end
    gap = math.max(0, math.floor(tonumber(gap) or 0))
    return a.x1 <= b.x2 + gap and b.x1 <= a.x2 + gap
        and a.y1 <= b.y2 + gap and b.y1 <= a.y2 + gap
end

--- O ponto base (size x size) com o tile (x, y) no meio.
function C.baseRect(x, y, z, size)
    size = math.max(1, math.floor(tonumber(size) or 4))
    local x1 = math.floor(x) - math.floor((size - 1) / 2)
    local y1 = math.floor(y) - math.floor((size - 1) / 2)
    return { x1 = x1, y1 = y1, x2 = x1 + size - 1, y2 = y1 + size - 1, z = math.floor(tonumber(z) or 0) }
end

--- Novo retangulo crescido `amount` tiles para um lado, e so a faixa nova.
function C.expandRect(rect, direction, amount)
    amount = math.max(1, math.floor(tonumber(amount) or 1))
    local out = C.copyRect(rect)
    local strip = C.copyRect(rect)
    if direction == "north" then
        out.y1 = rect.y1 - amount; strip.y1 = out.y1; strip.y2 = rect.y1 - 1
    elseif direction == "south" then
        out.y2 = rect.y2 + amount; strip.y1 = rect.y2 + 1; strip.y2 = out.y2
    elseif direction == "west" then
        out.x1 = rect.x1 - amount; strip.x1 = out.x1; strip.x2 = rect.x1 - 1
    elseif direction == "east" then
        out.x2 = rect.x2 + amount; strip.x1 = rect.x2 + 1; strip.x2 = out.x2
    else
        return nil, nil
    end
    return out, strip
end

-- ------------------------------------------------------------- custos

function C.upkeepPerDay(rect, settings)
    settings = settings or C.settings()
    return C.rectTiles(rect) * settings.upkeepPerTilePerDay
end

function C.expandCost(rect, direction, settings)
    settings = settings or C.settings()
    local _, strip = C.expandRect(rect, direction, 1)
    if not strip then return 0 end
    return C.rectTiles(strip) * settings.expandCostPerTile
end

-- ------------------------------------------------------------- consultas

function C.stallAt(stalls, x, y, z)
    for _, stall in pairs(stalls or {}) do
        if C.rectContains(stall.rect, x, y, z) then return stall end
    end
    return nil
end

function C.districtFor(rect, districts)
    for _, district in pairs(districts or {}) do
        if district.rect and C.rectInside(rect, district.rect) then return district end
    end
    return nil
end

function C.districtAt(districts, x, y, z)
    for _, district in pairs(districts or {}) do
        if C.rectContains(district.rect, x, y, z) then return district end
    end
    return nil
end

function C.countOwnedBy(stalls, username)
    local count = 0
    for _, stall in pairs(stalls or {}) do
        if stall.origin == "player" and C.sameUser(stall.ownerUser, username) then count = count + 1 end
    end
    return count
end

--- Bancas (kit) ativas do jogador.
function C.countKitsOf(stalls, username)
    local count = 0
    for _, stall in pairs(stalls or {}) do
        if stall.origin == "kit" and C.sameUser(stall.ownerUser, username) then count = count + 1 end
    end
    return count
end

function C.isOwner(stall, username)
    return stall ~= nil and C.sameUser(stall.ownerUser, username)
end

-- ------------------------------------------------------------- socios
-- stall.partners = { { user = "nome", name = "Nome" }, ... }. Socio repoe o
-- estoque, muda precos e mexe nos moveis do ponto; nao expande, nao paga,
-- nao abandona e nao recebe o dinheiro das vendas (vai para o dono).

function C.isPartner(stall, username)
    if not stall or type(stall.partners) ~= "table" then return false end
    for _, p in ipairs(stall.partners) do
        if C.sameUser(p.user, username) then return true end
    end
    return false
end

--- Dono ou socio: quem trabalha no ponto.
function C.canWork(stall, username)
    return C.isOwner(stall, username) or C.isPartner(stall, username)
end

-- -------------------------------------------------------------- feiras
-- fairs[districtId] = { districtId, name, startsAt, endsAt, by }

function C.fairActive(fair, t)
    return type(fair) == "table" and (tonumber(fair.endsAt) or 0) > (t or 0)
        and (tonumber(fair.startsAt) or 0) <= (t or 0)
end

--- Feira ativa na zona de comercio do ponto (ou nil).
function C.fairOfStall(stall, fairs, districts, t)
    if not stall or type(fairs) ~= "table" then return nil end
    local districtId = stall.districtId
    if not districtId and districts then
        local d = C.districtFor(stall.rect, districts)
        districtId = d and d.id or nil
    end
    local fair = districtId and fairs[tostring(districtId)] or nil
    if C.fairActive(fair, t) then return fair end
    return nil
end

-- ------------------------------------------------------------- terreno

local function safeCall(fn)
    local ok, result = pcall(fn)
    if ok then return result end
    return nil
end

local WALL_FLAGS = { "WallN", "WallW", "WallNW", "WallSE", "DoorWallN", "DoorWallW", "WindowN", "WindowW" }
local BUILT_CLASSES = { "IsoThumpable", "IsoDoor", "IsoWindow", "IsoBarricade", "IsoGenerator", "IsoCurtain" }

local function objectIsConstruction(obj)
    if not obj or not instanceof then return false end
    for _, class in ipairs(BUILT_CLASSES) do
        if instanceof(obj, class) then return true end
    end
    local props = safeCall(function() return obj:getProperties() end)
    if props and IsoFlagType then
        for _, flagName in ipairs(WALL_FLAGS) do
            local flag = IsoFlagType[flagName]
            if flag and safeCall(function() return props:Has(flag) end) then return true end
            if flag and safeCall(function() return props:Is(flag) end) then return true end
        end
    end
    return false
end

--- PURO sobre o tile: o que impede um ponto aqui, ou nil.
---   not_loaded  tile fora da memoria (longe de qualquer jogador)
---   building    dentro de um predio do mapa
---   water       agua
---   safehouse   dentro de uma safehouse
---   construction parede, porta, janela, barricada ou construcao de jogador
function C.squareProblem(square)
    if not square then return "not_loaded" end
    if safeCall(function() return square:getBuilding() end) then return "building" end
    if safeCall(function() return square:getRoom() end) then return "building" end
    if IsoFlagType and IsoFlagType.water and safeCall(function() return square:Is(IsoFlagType.water) end) then
        return "water"
    end
    if SafeHouse and SafeHouse.getSafeHouse and safeCall(function() return SafeHouse.getSafeHouse(square) end) then
        return "safehouse"
    end
    local objects = safeCall(function() return square:getObjects() end)
    local count = objects and safeCall(function() return objects:size() end) or 0
    for i = 0, (count or 0) - 1 do
        local obj = safeCall(function() return objects:get(i) end)
        if objectIsConstruction(obj) then return "construction" end
    end
    return nil
end

--- Lê o tile do mundo (cliente ou servidor).
function C.worldSquare(x, y, z)
    local cell = getCell and getCell() or nil
    if not cell then return nil end
    return safeCall(function() return cell:getGridSquare(x, y, z) end)
end

--- Valida um retangulo para um ponto.
--- ctx:
---   stalls, districts   estado atual
---   settings            C.settings()
---   ignoreStallId       o proprio ponto (expansao)
---   admin               admin: sem limite de tamanho, zona ou terreno
---   skipDistrict        nao exige zona de comercio (lote do admin crescendo)
---   kit                 banca do kit (com KitAnywhere, vale fora de zona)
---   checkRect           so estes tiles passam pelo terreno (faixa nova)
---   squareProblem(x,y,z) tile -> codigo ou nil (padrao: C.squareProblem)
--- -> ok, codigo, badTiles { {x,y,code}, ... }, district
function C.validateRect(rect, ctx)
    ctx = ctx or {}
    local settings = ctx.settings or C.settings()
    rect = C.normalizeRect(rect)
    if not rect then return false, "invalid_rect", {} end
    local w, h = C.rectSize(rect)
    if ctx.admin then
        if w > C.MAX_ADMIN_SIDE or h > C.MAX_ADMIN_SIDE then return false, "too_big", {} end
    else
        if w < settings.baseSize or h < settings.baseSize then return false, "too_small", {} end
        if w > settings.maxSize or h > settings.maxSize then return false, "too_big", {} end
    end

    local district = C.districtFor(rect, ctx.districts)
    local needDistrict = settings.onlyInsideZone and not (ctx.kit and settings.kitAnywhere)
    if not ctx.admin and not ctx.skipDistrict and needDistrict and not district then
        return false, "outside_zone", {}
    end

    for id, other in pairs(ctx.stalls or {}) do
        if tostring(id) ~= tostring(ctx.ignoreStallId or "") and other.rect then
            if C.rectsNear(rect, other.rect, ctx.admin and 0 or settings.minGapTiles) then
                return false, "near_stall", {}
            end
        end
    end

    if ctx.admin then return true, nil, {}, district end

    local probe = ctx.squareProblem or function(x, y, z) return C.squareProblem(C.worldSquare(x, y, z)) end
    local area = ctx.checkRect or rect
    local bad, firstCode = {}, nil
    for x = area.x1, area.x2 do
        for y = area.y1, area.y2 do
            local code = probe(x, y, rect.z)
            if code then
                firstCode = firstCode or code
                if #bad < C.MAX_BAD_TILES then bad[#bad + 1] = { x = x, y = y, code = code } end
            end
        end
    end
    if firstCode then return false, firstCode, bad, district end
    return true, nil, bad, district
end
