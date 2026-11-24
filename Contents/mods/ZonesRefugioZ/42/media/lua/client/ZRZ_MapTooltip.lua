-- Zones Refugio Z - world map tooltip.
--
-- Resting the mouse on a zone drawn on the world map opens a small card that
-- says what the zone means: risk, PvP, zombies, loot, forbidden actions and
-- who may enter. Client only and read only: everything comes from the zone
-- snapshot the client already holds (ZRZ_Client.lua), nothing is requested.
--
-- Two halves:
--   * describe()  PURE. Zones under a world point -> { title, lines }. With
--                 overlapping zones each rule group is taken from the zone
--                 that really wins there (same order as ZRZ.resolveGroup).
--   * render()    draws the card over ISWorldMap. Called from the render wrap
--                 in ZRZ_OutpostMap.lua, after zone outlines and outpost icons.
--                 Outpost icons hand in their own model (see ZRZ_OutpostMap.lua).
--
-- Look: the Refugio Z kit (RZ_UIKit) when it is active - tokens, rounded card,
-- icons. Soft dependency: without the kit the same card is drawn with plain
-- rectangles and no icons.

if isServer() and not isClient() then return end

local ZRZ = ZonesRefugioZ
if ZRZ._mapTooltipLoaded then return end
ZRZ._mapTooltipLoaded = true

ZRZ.MapTooltip = ZRZ.MapTooltip or {}
local Tip = ZRZ.MapTooltip

-- ------------------------------------------------------------------ kit (soft)

local UIKIT_ID = "RZ_UIKit"

-- A failed require() flags the whole mod with [ERRORS] even inside pcall, so
-- ask first. nil = cannot tell, go ahead and try.
local function kitActive()
    if not getActivatedMods then return nil end
    local ok, result = pcall(function()
        local mods = getActivatedMods()
        if not mods then return nil end
        for i = 0, mods:size() - 1 do
            if mods:get(i) == UIKIT_ID then return true end
        end
        return false
    end)
    if not ok then return nil end
    return result
end

if kitActive() ~= false then
    pcall(require, "RZUI/Draw")
    pcall(require, "RZUI/Icons")
end

local function kit()
    if RZUI and RZUI.T and RZUI.Draw then return RZUI end
    return nil
end

-- Used only when the kit is absent; same values as RZUI/Tokens.lua.
local FALLBACK_COLOR = {
    card = { r = 0.13, g = 0.13, b = 0.15, a = 0.96 }, -- rzui-lint: ok (fallback sem o kit)
    border = { r = 0.28, g = 0.28, b = 0.31, a = 1 }, -- rzui-lint: ok (fallback sem o kit)
    text = { r = 0.94, g = 0.94, b = 0.94, a = 1 }, -- rzui-lint: ok (fallback sem o kit)
    label = { r = 0.72, g = 0.72, b = 0.72, a = 1 }, -- rzui-lint: ok (fallback sem o kit)
    dim = { r = 0.50, g = 0.50, b = 0.50, a = 1 }, -- rzui-lint: ok (fallback sem o kit)
    good = { r = 0.36, g = 0.78, b = 0.42, a = 1 }, -- rzui-lint: ok (fallback sem o kit)
    warn = { r = 0.95, g = 0.78, b = 0.25, a = 1 }, -- rzui-lint: ok (fallback sem o kit)
    bad = { r = 0.95, g = 0.28, b = 0.26, a = 1 }, -- rzui-lint: ok (fallback sem o kit)
}

local function colorOf(name)
    if type(name) == "table" then return name end
    local k = kit()
    local c = k and k.T.color[name]
    return c or FALLBACK_COLOR[name] or FALLBACK_COLOR.text
end

local function fontOf(name)
    local k = kit()
    local f = k and k.T.font and k.T.font[name]
    if f then return f end
    if name == "section" then return UIFont.Medium end -- rzui-lint: ok (fallback sem o kit)
    if name == "meta" then return UIFont.NewSmall end -- rzui-lint: ok (fallback sem o kit)
    return UIFont.Small -- rzui-lint: ok (fallback sem o kit)
end

local function textWidth(str, fontName)
    return getTextManager():MeasureStringX(fontOf(fontName), str)
end

local function fontHeight(fontName)
    return getTextManager():getFontHeight(fontOf(fontName))
end

-- ------------------------------------------------------------------------ text

-- getText() with %1..%n expanded in Lua (B42 Java formatting rejects the
-- legacy placeholders), and a readable fallback when the key is missing.
local function tr(key, fallback, ...)
    local template = nil
    if getText then
        local ok, value = pcall(getText, key)
        if ok and type(value) == "string" and value ~= "" and value ~= key then template = value end
    end
    template = template or fallback or key
    local count = select("#", ...)
    for index = count, 1, -1 do
        local replacement = tostring(select(index, ...) or "")
        local fill = function() return replacement end
        -- The game hands the template back with %1 already rewritten to the
        -- Java form %1$s, so that form goes first or a "$s" is left behind.
        template = string.gsub(template, "%%" .. tostring(index) .. "%$s", fill)
        template = string.gsub(template, "%%" .. tostring(index), fill)
    end
    return template
end

Tip.text = tr

local function gameSpan(hours)
    hours = tonumber(hours) or 0
    if hours < 48 then
        return tr("UI_ZRZ_MapTip_Hours", "%1 h de jogo", tostring(math.floor(hours + 0.5)))
    end
    return tr("UI_ZRZ_MapTip_Days", "%1 dias de jogo", tostring(math.floor(hours / 24 + 0.5)))
end

-- ----------------------------------------------------------------- pure model

-- Colour says what the player MAY do here, not how safe the place is:
--   bad (red)    = not allowed      good (green) = allowed
--   warn (yellow) = allowed with a condition, or a danger to watch for
--   label (grey) = plain information
local PVP_TONE = { disabled = "bad", optional = "warn", active = "good" }
local PVP_ICON = { disabled = "close", optional = "warning", active = "check" }
local PVP_FALLBACK = {
    disabled = "PvP desativado",
    optional = "PvP opcional",
    active = "PvP ativo",
}

local FORBIDDEN = {
    { key = "noBuilding", fallback = "construir" },
    { key = "noPlacing", fallback = "colocar moveis" },
    { key = "noPickup", fallback = "pegar moveis" },
    { key = "noScrap", fallback = "desmontar" },
    { key = "noDestruction", fallback = "destruir" },
    { key = "noSafehouse", fallback = "criar safehouse" },
    { key = "noFireStart", fallback = "atear fogo" },
}

local MAX_OTHER_NAMES = 3

local function zoneTitle(zone)
    local p = zone.rules and zone.rules.presentation or {}
    if type(p.title) == "string" and p.title ~= "" then return p.title end
    return tostring(zone.name or "")
end

-- The map is flat: a zone is under the cursor when any of its areas covers the
-- tile, whatever the floor range of that area.
local function zoneCoversPoint(zone, x, y)
    for _, area in ipairs(zone.areas or {}) do
        if x >= area.x1 and x < area.x2 + 1 and y >= area.y1 and y < area.y2 + 1 then return true end
    end
    return false
end

--- Zones (already filtered to the ones shown on the map) under a world point,
--- winner first.
function Tip.zonesAt(zones, x, y)
    local hits = {}
    for _, zone in pairs(zones or {}) do
        if zone and zone.enabled ~= false and zoneCoversPoint(zone, x, y) then hits[#hits + 1] = zone end
    end
    table.sort(hits, ZRZ.compareZones)
    return hits
end

local function winning(hits, group)
    for _, zone in ipairs(hits) do
        local rules = zone.rules and zone.rules[group]
        if rules and rules.mode ~= "inherit" then return rules, zone end
    end
    return nil, nil
end

local function add(lines, icon, tone, text)
    lines[#lines + 1] = { icon = icon, tone = tone, text = text }
end

local function describeZombies(lines, rules)
    if not rules or rules.mode ~= "override" then return end
    if rules.populationControl == true and (tonumber(rules.target) or 0) <= 0 and rules.spawnEnabled ~= true then
        add(lines, "check", "good", tr("UI_ZRZ_MapTip_ZedClear", "Area limpa: zumbis sao removidos"))
        return true
    end
    local sprinters = tonumber(rules.sprinterChance) or 0
    if sprinters > 0 then
        add(lines, "warning", "warn", tr("UI_ZRZ_MapTip_ZedSprinters", "Corredores: %1% dos zumbis",
            tostring(math.floor(sprinters + 0.5))))
    end
    if rules.injectionMode and rules.injectionMode ~= "disabled" and (tonumber(rules.injectionAmount) or 0) > 0 then
        add(lines, "warning", "warn", tr("UI_ZRZ_MapTip_ZedWaves", "Reforcos de zumbis nesta area"))
    end
    if rules.respawnEnabled == true and (tonumber(rules.respawnHours) or 0) > 0 then
        add(lines, "refresh", "warn", tr("UI_ZRZ_MapTip_ZedRespawn", "Zumbis voltam a cada %1",
            gameSpan(rules.respawnHours)))
    end
end

-- `noZombies`: the area is kept clear, so a drop table inherited from the zone
-- underneath means nothing to the player here.
local function describeLoot(lines, rules, noZombies)
    if not rules or rules.mode ~= "override" then return end
    if rules.enabled == true and (tonumber(rules.respawnHours) or 0) > 0 then
        add(lines, "refresh", "label", tr("UI_ZRZ_MapTip_LootRespawn", "Loot reabastece a cada %1",
            gameSpan(rules.respawnHours)))
    end
    if rules.zombieDropsEnabled == true and not noZombies then
        for _, entry in ipairs(rules.zombieDrops or {}) do
            if type(entry) == "table" and entry.enabled ~= false then
                add(lines, "star", "label", tr("UI_ZRZ_MapTip_ZedDrops", "Zumbis daqui soltam itens especiais"))
                break
            end
        end
    end
end

local function describeProtection(lines, rules)
    if not rules or rules.mode ~= "override" then return end
    local names = {}
    for _, def in ipairs(FORBIDDEN) do
        if rules[def.key] == true then
            names[#names + 1] = tr("UI_ZRZ_MapTip_No_" .. def.key, def.fallback)
        end
    end
    if #names == 0 then return end
    add(lines, "lock", "bad", tr("UI_ZRZ_MapTip_Forbidden", "Proibido: %1", table.concat(names, ", ")))
end

local function describeRadiation(lines, rules)
    if not rules or rules.mode ~= "override" then return end
    if (tonumber(rules.damagePerMinute) or 0) <= 0 then
        add(lines, "warning", "warn", tr("UI_ZRZ_MapTip_RadiationVisual", "Area radioativa"))
        return
    end
    local gear = {}
    if rules.maskProtects ~= false then gear[#gear + 1] = tr("UI_ZRZ_MapTip_RadiationMask", "mascara com filtro") end
    if rules.suitProtects ~= false then gear[#gear + 1] = tr("UI_ZRZ_MapTip_RadiationSuit", "traje Hazmat") end
    if #gear == 0 then
        add(lines, "warning", "bad", tr("UI_ZRZ_MapTip_RadiationNoGear", "Radiacao: perde vida aqui, nada protege"))
    else
        add(lines, "warning", "bad", tr("UI_ZRZ_MapTip_Radiation", "Radiacao: perde vida aqui sem %1",
            table.concat(gear, tr("UI_ZRZ_MapTip_Or", " ou "))))
    end
end

local function describeHunting(lines, rules)
    if not rules or rules.mode ~= "override" then return end
    if rules.spawnEnabled ~= false and type(rules.species) == "table" and #rules.species > 0
        and (tonumber(rules.maxAnimals) or 0) > 0 then
        local names = {}
        for _, id in ipairs(rules.species) do
            names[#names + 1] = tr("UI_ZRZ_HuntingSpecies_" .. tostring(id), tostring(id))
        end
        add(lines, "star", "good", tr("UI_ZRZ_MapTip_Hunting", "Zona de caca: %1", table.concat(names, ", ")))
    end
    local bonus = tonumber(rules.bonusPercent) or 0
    if bonus > 0 then
        add(lines, "check", "good", tr("UI_ZRZ_MapTip_HuntingBonus", "Armadilhas e coleta de animais: +%1%",
            tostring(math.floor(bonus + 0.5))))
    end
end

local function describeAccess(lines, rules)
    if not rules or rules.mode ~= "override" then return end
    local policy = rules.policy
    if not policy or policy == "everyone" then return end
    add(lines, "users", "bad", tr("UI_ZRZ_MapTip_Access", "Acesso: %1",
        tr("UI_ZRZ_PolicyValue_" .. tostring(policy), tostring(policy))))
end

--- PURE: what the card says for the world point (x, y). nil when no zone is
--- there. `zones` is any table of zone snapshots shown on the map.
function Tip.describe(zones, x, y)
    local hits = Tip.zonesAt(zones, x, y)
    local top = hits[1]
    if not top then return nil end

    local presentation = top.rules and top.rules.presentation or {}
    local danger = ZRZ.DANGER[presentation.danger] and presentation.danger or "low"
    local model = {
        key = "zone:" .. tostring(top.id),
        zoneId = top.id,
        title = zoneTitle(top),
        subtitle = type(presentation.subtitle) == "string" and presentation.subtitle or "",
        danger = danger,
        color = ZRZ.presentationColor(top),
        risk = tr("UI_ZRZ_MapTip_Risk", "Risco: %1", tr("UI_ZRZ_Danger_" .. danger, danger)),
        lines = {},
        others = "",
    }

    local pvp = winning(hits, "pvp")
    local state = pvp and pvp.state or "disabled"
    if not PVP_TONE[state] then state = "disabled" end
    add(model.lines, PVP_ICON[state], PVP_TONE[state], tr("UI_ZRZ_MapTip_PvP_" .. state, PVP_FALLBACK[state]))

    describeRadiation(model.lines, (winning(hits, "radiation")))
    local noZombies = describeZombies(model.lines, (winning(hits, "zombies")))
    describeHunting(model.lines, (winning(hits, "hunting")))
    describeLoot(model.lines, (winning(hits, "loot")), noZombies == true)
    describeProtection(model.lines, (winning(hits, "protection")))
    describeAccess(model.lines, (winning(hits, "access")))

    if #hits > 1 then
        local names = {}
        for index = 2, #hits do
            if #names >= MAX_OTHER_NAMES then break end
            names[#names + 1] = zoneTitle(hits[index])
        end
        local extra = (#hits - 1) - #names
        local joined = table.concat(names, ", ")
        if extra > 0 then joined = joined .. " +" .. tostring(extra) end
        model.others = tr("UI_ZRZ_MapTip_AlsoHere", "Tambem aqui: %1", joined)
    end

    local signature = {}
    for index, zone in ipairs(hits) do
        signature[index] = tostring(zone.id) .. "@" .. tostring(zone.revision or 0)
    end
    model.signature = table.concat(signature, "|")
    return model
end

-- ---------------------------------------------------------------------- layout

local PAD = 12
local GAP = 4
local ICON = 16
local ICON_GAP = 8
local BAR_W = 3
local MIN_W = 220
local MAX_W = 340
local CURSOR_OFFSET = 18
local HOVER_DELAY_MS = 200
local MAX_FAILURES = 3

-- Greedy word wrap; a single word wider than the column stays on its own line.
local function wrap(str, maxWidth, fontName)
    local out = {}
    local current = ""
    for word in string.gmatch(tostring(str or ""), "%S+") do
        local candidate = current == "" and word or (current .. " " .. word)
        if current ~= "" and textWidth(candidate, fontName) > maxWidth then
            out[#out + 1] = current
            current = word
        else
            current = candidate
        end
    end
    if current ~= "" then out[#out + 1] = current end
    return out
end

--- Model -> boxes with sizes (no drawing). Exposed for the offline test.
function Tip.layout(model)
    local hasIcons = kit() ~= nil and RZUI.Icons ~= nil
    local indent = hasIcons and (ICON + ICON_GAP) or 0
    local inner = MAX_W - PAD * 2 - BAR_W
    local rows = {}
    local widest = 0
    local y = PAD

    local function push(text, fontName, tone, icon, x)
        local w = textWidth(text, fontName)
        if x + w > widest then widest = x + w end
        rows[#rows + 1] = { text = text, font = fontName, tone = tone, icon = icon, x = x, y = y }
    end

    local function block(text, fontName, tone, icon, x, lineGap)
        local pieces = wrap(text, inner - x, fontName)
        local h = fontHeight(fontName)
        for index, piece in ipairs(pieces) do
            push(piece, fontName, tone, index == 1 and icon or nil, x)
            y = y + math.max(h, (icon and index == 1) and ICON or 0)
        end
        y = y + lineGap
    end

    block(model.title, "section", "text", nil, 0, 0)
    if model.subtitle and model.subtitle ~= "" then block(model.subtitle, "body", "label", nil, 0, 0) end
    if model.risk and model.risk ~= "" then block(model.risk, "body", model.color, nil, 0, 0) end
    y = y + GAP * 2
    local dividerY = y - GAP
    for _, line in ipairs(model.lines) do
        block(line.text, "body", line.tone, hasIcons and line.icon or nil, indent, GAP)
    end
    if model.others and model.others ~= "" then
        y = y + GAP
        block(model.others, "meta", "dim", nil, 0, GAP)
    end

    local width = math.max(MIN_W, math.min(MAX_W, widest + PAD * 2 + BAR_W))
    return { rows = rows, width = width, height = y - GAP + PAD, dividerY = dividerY }
end

-- ------------------------------------------------------------------------ draw

local function drawCard(map, x, y, box, model)
    local k = kit()
    local w, h = box.width, box.height
    if k then
        k.Draw.panel(map, x, y, w, h, "card", "card", "border")
    else
        local c, b = colorOf("card"), colorOf("border")
        map:drawRect(x, y, w, h, c.a, c.r, c.g, c.b)
        map:drawRectBorder(x, y, w, h, b.a, b.r, b.g, b.b)
    end
    -- Zone colour as a detail: the same colour the outline has on the map.
    local zc = colorOf(model.color)
    map:drawRect(x + 1, y + 6, BAR_W, h - 12, 1, zc.r, zc.g, zc.b)
    local div = colorOf("border")
    map:drawRect(x + BAR_W + PAD, y + box.dividerY, w - BAR_W - PAD * 2, 1, div.a, div.r, div.g, div.b)

    local left = x + BAR_W + PAD
    for _, row in ipairs(box.rows) do
        local c = colorOf(row.tone)
        if row.icon and k and k.Icons then
            k.Icons.draw(map, row.icon, left, y + row.y, ICON, row.tone)
        end
        map:drawText(row.text, left + row.x, y + row.y, c.r, c.g, c.b, 1, fontOf(row.font))
    end
end

local hover = { key = nil, since = 0 }
local cache = { signature = nil, model = nil, box = nil }
local zonesCache = { entries = nil, zones = nil }
local failures = 0

local function zonesOf(entries)
    if zonesCache.entries ~= entries then
        local zones = {}
        for index, entry in ipairs(entries or {}) do zones[index] = entry.zone end
        zonesCache.entries, zonesCache.zones = entries, zones
    end
    return zonesCache.zones
end

local function mouseFree(map)
    if map.dragging then return false end
    if map.symbolsUI and map.symbolsUI.currentTool then return false end
    if not map:isMouseOver() then return false end
    if map.isMouseOverChild and map:isMouseOverChild() then return false end
    return true
end

-- `pick(mx, my)` (optional) returns the model of a map icon under the mouse;
-- an icon wins over the zone it sits on.
local function renderTooltip(map, entries, pick)
    if not map.mapAPI or not mouseFree(map) then hover.key = nil; return end
    local mx, my = map:getMouseX(), map:getMouseY()
    local model = pick and pick(mx, my) or nil
    if not model and entries then
        model = Tip.describe(zonesOf(entries), map.mapAPI:uiToWorldX(mx, my), map.mapAPI:uiToWorldY(mx, my))
    end
    if not model then hover.key = nil; return end

    local now = getTimestampMs()
    if hover.key ~= model.key then
        hover.key = model.key
        hover.since = now
    end
    if now - hover.since < HOVER_DELAY_MS then return end

    local signature = tostring(model.key) .. "#" .. tostring(model.signature)
    if cache.signature ~= signature then
        cache.signature, cache.model, cache.box = signature, model, Tip.layout(model)
    end
    local box = cache.box
    local width, height = map:getWidth(), map:getHeight()
    local x = mx + CURSOR_OFFSET
    local y = my + CURSOR_OFFSET
    if x + box.width > width - 4 then x = mx - CURSOR_OFFSET - box.width end
    if y + box.height > height - 4 then y = my - CURSOR_OFFSET - box.height end
    x = math.floor(math.max(4, math.min(x, width - box.width - 4)))
    y = math.floor(math.max(4, math.min(y, height - box.height - 4)))
    drawCard(map, x, y, box, cache.model)
end

--- Called once per frame by the outermost ISWorldMap render wrap of this mod
--- (ZRZ_OutpostMap.lua), so the card is drawn over zones AND outpost icons.
--- `entries`: zones shown on the map (nil = zone overlay off).
--- Three errors in a row switch the tooltip off; the map itself is untouched.
function Tip.render(map, entries, pick)
    if failures >= MAX_FAILURES then return end
    local ok, err = pcall(renderTooltip, map, entries, pick)
    if ok then
        failures = 0
        return
    end
    failures = failures + 1
    ZRZ.debug("Map tooltip error: " .. tostring(err))
    if failures >= MAX_FAILURES then
        ZRZ.log("WARN", "Map tooltip disabled after repeated errors: " .. tostring(err))
    end
end
