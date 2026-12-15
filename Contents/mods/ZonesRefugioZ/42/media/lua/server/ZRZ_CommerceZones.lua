-- Zones Refugio Z - Comercio: espelho dos pontos e das zonas de comercio
-- como zonas comuns do ZRZ.
--
-- Cada PONTO vira uma zona (origem "commerce") com PvP desligado, sem
-- construcao, sem destruicao, sem safehouse e sem fogo, e com a faixa de
-- entrada "Loja de Fulano". Cada ZONA DE COMERCIO vira uma zona (origem
-- "commerce_district") pintada no mapa. Assim o motor de protecao, o de PvP,
-- a faixa de entrada e o mapa do ZRZ trabalham sem nada novo.
--
-- O registro do comercio e a verdade: Zones.reconcile() recria, corrige ou
-- apaga essas zonas para bater com ele (se alguem as editar pelo editor de
-- zonas, voltam na proxima passada). Tudo numa unica gravacao/sincronizacao.

if isClient() and not isServer() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._commerceZonesLoaded then return end
ZRZ._commerceZonesLoaded = true

local C = ZRZ.Commerce
C.Zones = C.Zones or {}
local Zones = C.Zones

local KIND_LABEL = {
    shop = "Loja",
    service = "Oficina",
    trade = "Posto de troca",
    food = "Restaurante",
}

local function area(rect)
    return { x1 = rect.x1, y1 = rect.y1, x2 = rect.x2, y2 = rect.y2, minZ = rect.z or 0, maxZ = rect.z or 0 }
end

function Zones.stallZoneId(stallId) return C.ZONE_PREFIX_STALL .. tostring(stallId) end
function Zones.districtZoneId(districtId) return C.ZONE_PREFIX_DISTRICT .. tostring(districtId) end

--- PURO: a zona que espelha um ponto.
function Zones.stallSpec(stall)
    local vacant = stall.ownerUser == nil or stall.ownerUser == ""
    local title = stall.name ~= nil and stall.name ~= "" and stall.name or (vacant and "Ponto vago" or "Ponto comercial")
    local subtitle
    if vacant then
        subtitle = "Lote para alugar"
    else
        local label = stall.origin == "kit" and "Banca" or (KIND_LABEL[stall.kind] or "Loja")
        subtitle = label .. " de " .. tostring(stall.ownerName or stall.ownerUser)
    end
    return {
        id = Zones.stallZoneId(stall.id),
        name = ZRZ.trim("Comercio: " .. title, 80),
        enabled = true,
        preset = "neutral",
        priority = C.ZONE_PRIORITY_STALL,
        areas = { area(stall.rect) },
        rules = {
            protection = {
                mode = "override", noBuilding = true, noDestruction = true, noSafehouse = true,
                noFireStart = true, noFireSpread = true,
                noPlacing = false, noPickup = false, noScrap = false,
            },
            pvp = { mode = "override", state = "disabled", allowed = false },
            presentation = {
                mode = "override", title = title, subtitle = subtitle, danger = "commercial",
                showBanner = true, showExit = false, showOnMap = false, showNameOnMap = false,
                showMapFill = false, mapBorderStyle = "solid", visibility = "everyone",
            },
        },
    }
end

--- PURO: a zona que espelha uma zona de comercio (com a feira, se houver).
function Zones.districtSpec(district, fair)
    local name = district.name ~= nil and district.name ~= "" and district.name or "Zona de Comercio"
    local subtitle = "Zona de Comercio: monte seu ponto aqui"
    if fair then subtitle = "Feira acontecendo: " .. tostring(fair.name) end
    return {
        id = Zones.districtZoneId(district.id),
        name = ZRZ.trim("Zona de Comercio: " .. name, 80),
        enabled = true,
        preset = "neutral",
        priority = C.ZONE_PRIORITY_DISTRICT,
        areas = { area(district.rect) },
        rules = {
            presentation = {
                mode = "override", title = name, subtitle = subtitle,
                danger = "commercial", showBanner = true, showExit = false, showOnMap = true,
                showNameOnMap = true, showMapFill = true, mapBorderStyle = "dashed", visibility = "everyone",
            },
        },
    }
end

-- O que importa comparar entre a zona salva e a desejada.
local function signature(zone)
    local parts = { tostring(zone.name), tostring(zone.enabled ~= false), tostring(zone.priority) }
    for _, a in ipairs(zone.areas or {}) do
        parts[#parts + 1] = table.concat({ a.x1, a.y1, a.x2, a.y2, a.minZ or 0, a.maxZ or 0 }, ",")
    end
    local rules = zone.rules or {}
    local p = rules.presentation or {}
    parts[#parts + 1] = tostring(p.title) .. "|" .. tostring(p.subtitle) .. "|" .. tostring(p.showOnMap)
    local prot = rules.protection or {}
    parts[#parts + 1] = tostring(prot.mode) .. tostring(prot.noBuilding) .. tostring(prot.noDestruction)
    local pvp = rules.pvp or {}
    parts[#parts + 1] = tostring(pvp.state)
    return table.concat(parts, ";")
end

local function isCommerceZone(zone)
    local source = zone and zone.ownership and zone.ownership.source or nil
    return source == C.ZONE_SOURCE_STALL or source == C.ZONE_SOURCE_DISTRICT
end

--- Faz as zonas do ZRZ baterem com o estado do comercio.
--- `enabled` falso remove todas (comercio desligado no sandbox).
--- -> numero de zonas mudadas
function Zones.reconcile(state, enabled)
    local S = ZRZ.Server
    if not S or not S.isReady or not S.isReady() or not state then return 0 end
    local zones = S.getZones()
    local desired = {}
    if enabled then
        for _, stall in pairs(state.stalls or {}) do
            if stall.rect then
                local spec = Zones.stallSpec(stall)
                desired[spec.id] = { spec = spec, source = C.ZONE_SOURCE_STALL }
            end
        end
        for _, district in pairs(state.districts or {}) do
            if district.rect then
                local fair = state.fairs and state.fairs[district.id] or nil
                local t = getTimestampMs and getTimestampMs() or 0
                local spec = Zones.districtSpec(district, C.fairActive(fair, t) and fair or nil)
                desired[spec.id] = { spec = spec, source = C.ZONE_SOURCE_DISTRICT }
            end
        end
    end

    local changed, lastId = 0, nil
    for id, want in pairs(desired) do
        local existing = zones[id]
        local blocked = existing ~= nil and not isCommerceZone(existing)
        if blocked then
            ZRZ.log("WARN", "Comercio: a zona " .. tostring(id) .. " pertence a outro sistema; nao foi alterada")
        else
            local spec = want.spec
            spec.ownership = { source = want.source, createdBy = "commerce" }
            local zone, err = ZRZ.normalizeZone(spec, id)
            if not zone then
                ZRZ.log("WARN", "Comercio: zona invalida " .. tostring(id) .. ": " .. tostring(err))
            elseif existing == nil or signature(existing) ~= signature(zone) then
                zone.revision = existing and ((tonumber(existing.revision) or 0) + 1) or 1
                zones[id] = zone
                changed, lastId = changed + 1, id
            end
        end
    end
    local orphans = {}
    for id, zone in pairs(zones) do
        if isCommerceZone(zone) and desired[id] == nil then orphans[#orphans + 1] = id end
    end
    for _, id in ipairs(orphans) do
        zones[id] = nil
        changed, lastId = changed + 1, id
    end

    if changed > 0 then
        S.persistAndSync("commerce_sync", changed == 1 and lastId or nil, "commerce:" .. tostring(changed))
    end
    return changed
end
