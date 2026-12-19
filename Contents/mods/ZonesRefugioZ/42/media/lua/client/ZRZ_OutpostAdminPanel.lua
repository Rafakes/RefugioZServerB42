-- Zones Refugio Z: Admin de Outposts (janela RZ_UIKit).
--
--   Outposts   lista por categoria com busca e filtro (ocupados, livres, em
--              disputa, com problema), ficha do posto (situacao, dono, nivel,
--              energia, gerador, estoque, tesouro, local), ver no mapa, ir ate
--              la, historico do posto, restaurar template, libertar, excluir e
--              o editor do loot/loja do posto.
--   Templates  o mesmo editor para o template de cada categoria (salvar,
--              salvar e aplicar, voltar ao padrao do mod).
--   Faccoes    saldo de OutCoin de cada faccao, ganhos e gastos, ajuste
--              (adicionar, remover, definir) e os outposts que ela tem.
--   Historico  o registro de auditoria do servidor, com busca.
--
-- O editor avisa quando ha alteracao nao salva, pede confirmacao antes de
-- descartar e confere se o ID do item existe. A janela so le e pede: cada
-- acao e um comando que o servidor confere (os mesmos de antes).
--
-- Precisa do RZ_UIKit. Sem o kit abre o painel classico
-- (ZRZ_OutpostAdminPanelClassic.lua), para o admin nunca ficar sem painel.

if isServer() and not isClient() then return end

require "ISUI/AdminPanel/ISAdminPanelUI"
require "ISUI/ISButton"
require "ISUI/ISTextEntryBox"
require "ISUI/ISModalDialog"
require "ZRZ_OutpostAdminPanelClassic"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostAdminPanelLoaded then return end
ZRZ._outpostAdminPanelLoaded = true

ZRZ.Outposts = ZRZ.Outposts or {}
ZRZ.Outposts.Admin = ZRZ.Outposts.Admin or {}
local A = ZRZ.Outposts.Admin

local function client() return ZRZ.Outposts and ZRZ.Outposts.Client or nil end

local function tr(key, fallback, ...)
    local params = { ... }
    local text = getText and getText(key, unpack(params)) or key
    if text == nil or text == key then
        text = tostring(fallback or key)
        for i, value in ipairs(params) do
            text = string.gsub(text, "%%" .. i, function() return tostring(value) end)
        end
    end
    return text
end
A.tr = tr

-- O require do kit vem depois de conferir que ele esta ativo: um require que
-- falha marca o mod inteiro com [ERRORS] no menu, mesmo dentro de pcall.
local function kitActive()
    local mods = getActivatedMods and getActivatedMods() or nil
    if mods and mods.contains and not mods:contains("RZ_UIKit") then return false end
    pcall(require, "RZUI/Window")
    pcall(require, "RZUI/TabBar")
    pcall(require, "RZUI/Button")
    pcall(require, "RZUI/List")
    pcall(require, "RZUI/Icons")
    pcall(require, "RZUI/Toast")
    pcall(require, "RZUI/Search")
    return RZUI ~= nil and RZUI.Window ~= nil and RZUI.TabBar ~= nil and RZUI.Button ~= nil
        and RZUI.List ~= nil and RZUI.Icons ~= nil
end
A.kitActive = kitActive

-- =========================================================== dados (PURO)

A.TYPES = { "ammo", "food", "fuel", "medical", "fishing", "agriculture", "materials", "tools", "workshop" }
local TYPE_ORDER = {}
for i, id in ipairs(A.TYPES) do TYPE_ORDER[id] = i end

local TYPE_FALLBACK = {
    ammo = "Municao", food = "Comida", fuel = "Combustivel", medical = "Medico", fishing = "Pesca",
    agriculture = "Agricultura", materials = "Materiais", tools = "Ferramentas", workshop = "Oficina",
}
local TYPE_ICON = {
    ammo = "crosshair", food = "egg", fuel = "fuel", medical = "heart", fishing = "drop",
    agriculture = "leaf", materials = "hammer", tools = "wrench", workshop = "engine",
}

function A.typeLabel(typeId)
    local id = tostring(typeId or ""):lower()
    if TYPE_FALLBACK[id] then return tr("UI_ZRZ_OAdm_Type_" .. id, TYPE_FALLBACK[id]) end
    return id ~= "" and string.upper(id) or tr("UI_ZRZ_OAdm_TypeUnknown", "Sem categoria")
end

function A.typeIcon(typeId)
    return TYPE_ICON[tostring(typeId or ""):lower()] or "map_pin"
end

--- "Rosewood" de "Rosewood Food Outpost" (o nome vem do arquivo de definicoes).
function A.locationLabel(definition, id)
    local name = tostring(definition and definition.name or "")
    local typeId = tostring(definition and definition.type or "")
    local suffix = " " .. string.upper(string.sub(typeId, 1, 1)) .. string.lower(string.sub(typeId, 2)) .. " Outpost"
    if typeId ~= "" and #name > #suffix and name:sub(-#suffix) == suffix then
        return name:sub(1, #name - #suffix)
    end
    local fromName = name:match("^(.-)%s+Outpost$")
    if fromName and fromName ~= "" then return fromName end
    return name ~= "" and name or tostring(id or "-")
end

--- "owned" | "contest" | "free"
function A.statusOf(runtime)
    runtime = runtime or {}
    local owned = tostring(runtime.status or "") == "owned"
    local contest = runtime.contest and runtime.contest.open == true or runtime.contestOpen == true
    if owned and contest then return "contest" end
    if owned then return "owned" end
    return "free"
end

function A.powerPercent(runtime)
    local current = tonumber(runtime and runtime.degradationCurrent) or 0
    local maxValue = tonumber(runtime and runtime.degradationMax) or 0
    if maxValue <= 0 then return 0 end
    return math.max(0, math.min(100, math.floor(current / maxValue * 100 + 0.5)))
end

function A.generatorActive(runtime)
    local state = runtime and (runtime.lastSeenGeneratorState or (runtime.generator and runtime.generator.state)) or nil
    return tostring(state or "missing") == "active"
end

--- Problemas que pedem olho do admin num posto OCUPADO (livre nao tem energia a perder).
function A.problems(runtime)
    local out = {}
    runtime = runtime or {}
    if runtime.hasZombiesNearby == true then out[#out + 1] = "zombies" end
    if tostring(runtime.status or "") == "owned" then
        if not A.generatorActive(runtime) then out[#out + 1] = "generator" end
        if A.powerPercent(runtime) < 25 then out[#out + 1] = "power" end
    end
    return out
end

function A.collectOutposts(snapshot)
    local out = {}
    snapshot = snapshot or {}
    local runtimes = snapshot.outposts or {}
    for id, definition in pairs(snapshot.definitions or {}) do
        local runtime = runtimes[id] or {}
        out[#out + 1] = {
            id = id,
            definition = definition,
            runtime = runtime,
            typeId = tostring(definition and definition.type or ""):lower(),
            location = A.locationLabel(definition, id),
            status = A.statusOf(runtime),
            problems = A.problems(runtime),
        }
    end
    table.sort(out, function(a, b)
        local ao, bo = TYPE_ORDER[a.typeId] or 999, TYPE_ORDER[b.typeId] or 999
        if ao ~= bo then return ao < bo end
        if a.location ~= b.location then return a.location < b.location end
        return tostring(a.id) < tostring(b.id)
    end)
    return out
end

local function normalize(text)
    if RZUI and RZUI.Search and RZUI.Search.normalize then return RZUI.Search.normalize(text) end
    return string.lower(tostring(text or ""))
end

--- Termos da busca (nil = sem busca).
function A.terms(query)
    local terms = {}
    for word in normalize(query):gmatch("%S+") do terms[#terms + 1] = word end
    return #terms > 0 and terms or nil
end

function A.matchesTerms(terms, ...)
    if not terms then return true end
    local parts = {}
    for _, value in ipairs({ ... }) do parts[#parts + 1] = normalize(value) end
    local hay = table.concat(parts, " ")
    for _, term in ipairs(terms) do
        if not hay:find(term, 1, true) then return false end
    end
    return true
end

A.FILTERS = { "all", "owned", "free", "contest", "problem" }

function A.passesFilter(row, filter)
    if filter == "owned" then return row.status ~= "free" end
    if filter == "free" then return row.status == "free" end
    if filter == "contest" then return row.status == "contest" end
    if filter == "problem" then return #row.problems > 0 end
    return true
end

function A.summary(rows)
    local s = { total = 0, owned = 0, free = 0, contest = 0, zombies = 0, power = 0 }
    for _, row in ipairs(rows or {}) do
        s.total = s.total + 1
        if row.status == "free" then s.free = s.free + 1 else s.owned = s.owned + 1 end
        if row.status == "contest" then s.contest = s.contest + 1 end
        for _, p in ipairs(row.problems) do
            if p == "zombies" then s.zombies = s.zombies + 1 end
        end
        for _, p in ipairs(row.problems) do
            if p == "generator" or p == "power" then s.power = s.power + 1 break end
        end
    end
    return s
end

--- Linhas da lista da esquerda (aba Outposts): cabecalho por categoria + postos.
function A.buildOutpostRows(all, terms, filter, collapsed)
    local rows, groups, order = {}, {}, {}
    for _, row in ipairs(all) do
        if A.passesFilter(row, filter)
            and A.matchesTerms(terms, row.location, row.definition and row.definition.name, row.id,
                A.typeLabel(row.typeId), row.runtime and row.runtime.ownerFactionNameCached) then
            local g = groups[row.typeId]
            if not g then
                g = { typeId = row.typeId, items = {}, owned = 0 }
                groups[row.typeId] = g
                order[#order + 1] = g
            end
            g.items[#g.items + 1] = row
            if row.status ~= "free" then g.owned = g.owned + 1 end
        end
    end
    for _, g in ipairs(order) do
        local closed = collapsed[g.typeId] == true and not terms
        rows[#rows + 1] = { header = true, typeId = g.typeId, count = #g.items, owned = g.owned, collapsed = closed }
        if not closed then
            for _, row in ipairs(g.items) do rows[#rows + 1] = row end
        end
    end
    return rows
end

local function resolveTypeProfile(snapshot, definition)
    local profiles = snapshot and snapshot.typeProfiles or {}
    local requested = definition and tostring(definition.typeProfileId or "") or ""
    if requested ~= "" and profiles[requested] then return profiles[requested] end
    return definition and profiles[definition.type] or nil
end

local function resolveLootProfile(snapshot, definition)
    local profiles = snapshot and snapshot.lootProfiles or {}
    local requested = definition and tostring(definition.lootProfileId or "") or ""
    return requested ~= "" and profiles[requested] or nil
end

local function resolveShopProfile(snapshot, definition)
    local profiles = snapshot and snapshot.shopProfiles or {}
    local requested = definition and tostring(definition.shopProfileId or "") or ""
    if requested ~= "" and profiles[requested] then return profiles[requested] end
    local typed = definition and (tostring(definition.type or "") .. "_default") or ""
    return profiles[typed] or (definition and profiles[definition.type] or nil)
end

function A.templateDefinition(typeId)
    return { type = typeId, lootProfileId = typeId .. "_default", shopProfileId = typeId .. "_default" }
end

--- Campos do editor (ciclo, itens, combustivel, preco livre, itens) de um posto ou template.
function A.editorState(snapshot, definition)
    local typeProfile = resolveTypeProfile(snapshot, definition) or {}
    local lootProfile = resolveLootProfile(snapshot, definition) or {}
    local shopProfile = resolveShopProfile(snapshot, definition) or {}
    local prices = shopProfile.prices or {}
    local items = {}
    for _, entry in ipairs(lootProfile.items or {}) do
        local itemId = ZRZ.trim(entry and entry.itemId, 128)
        if itemId ~= "" and entry.enabled ~= false then
            items[#items + 1] = {
                itemId = itemId,
                chance = tonumber(entry.chance or entry.chancePercent) or 100,
                baseAmount = math.max(1, math.floor(tonumber(entry.minAmount or entry.baseAmount) or 1)),
                extraPerLevel = math.max(0, math.floor(tonumber(entry.extraPerLevel) or 0)),
                minLevel = math.max(1, math.floor(tonumber(entry.minLevel) or 1)),
                price = math.max(0, math.floor(tonumber(prices[itemId]) or 0)),
            }
        end
    end
    table.sort(items, function(a, b) return a.itemId < b.itemId end)
    return {
        cycle = tostring(math.max(1, tonumber(typeProfile.lootCycleHoursOverride) or tonumber(typeProfile.lootCycleHours) or 12)),
        perCycle = tostring(math.max(1, math.floor(tonumber(typeProfile.baseItemsPerCycle) or 1))),
        fuel = tostring(math.max(0, tonumber(typeProfile.fuelPricePerLiter) or 0)),
        pricing = shopProfile.allowPlayerPricing == true,
        items = items,
    }
end

--- Assinatura do editor: muda quando qualquer campo ou item muda (alteracao nao salva).
function A.signature(cycle, perCycle, fuel, pricing, items)
    local parts = { tostring(cycle), tostring(perCycle), tostring(fuel), tostring(pricing == true) }
    for _, it in ipairs(items or {}) do
        parts[#parts + 1] = table.concat({ it.itemId, tostring(it.chance), tostring(it.baseAmount),
            tostring(it.extraPerLevel), tostring(it.minLevel), tostring(it.price) }, ",")
    end
    return table.concat(parts, "|")
end

--- Item do formulario -> linha validada. nil + motivo se faltar o ID.
function A.itemFromFields(itemId, chance, base, extra, minLevel, price)
    itemId = ZRZ.trim(itemId, 128)
    if itemId == "" then return nil, "missing_id" end
    return {
        itemId = itemId,
        chance = math.max(0, math.min(100, tonumber(chance) or 100)),
        baseAmount = math.max(1, math.floor(tonumber(base) or 1)),
        extraPerLevel = math.max(0, math.floor(tonumber(extra) or 0)),
        minLevel = math.max(1, math.floor(tonumber(minLevel) or 1)),
        price = math.max(0, math.floor(tonumber(price) or 0)),
    }
end

--- Poe (ou troca) o item na lista. Devolve true se era novo.
function A.upsertItem(items, row)
    for i, existing in ipairs(items) do
        if tostring(existing.itemId) == row.itemId then
            items[i] = row
            return false
        end
    end
    items[#items + 1] = row
    table.sort(items, function(a, b) return a.itemId < b.itemId end)
    return true
end

function A.totalWeight(items)
    local total = 0
    for _, it in ipairs(items or {}) do total = total + (tonumber(it.chance) or 0) end
    return total
end

--- "agora", "12 min", "3 h", "2 d"
function A.ago(ms, now)
    local diff = math.max(0, (tonumber(now) or 0) - (tonumber(ms) or 0))
    local minutes = math.floor(diff / 60000)
    if minutes < 1 then return tr("UI_ZRZ_OAdm_AgoNow", "agora") end
    if minutes < 60 then return tr("UI_ZRZ_OAdm_AgoMin", "%1 min", minutes) end
    local hours = math.floor(minutes / 60)
    if hours < 48 then return tr("UI_ZRZ_OAdm_AgoHours", "%1 h", hours) end
    return tr("UI_ZRZ_OAdm_AgoDays", "%1 d", math.floor(hours / 24))
end

local ACTION_FALLBACK = {
    admin_save_config = "Config. do posto salva",
    admin_reset_outpost_template = "Posto voltou ao template",
    admin_restore_bundled_category_template = "Template voltou ao padrao",
    admin_release_outpost = "Posto libertado (admin)",
    admin_delete_outpost = "Posto excluido",
    admin_create_outpost = "Posto criado",
    admin_resize_area = "Area alterada",
    admin_faction_ruby = "OutCoin ajustado (admin)",
    template_apply_danger = "Template aplicado",
    reload_data = "Arquivos recarregados",
    claim = "Posto tomado",
    abandon_outpost = "Posto abandonado",
    outpost_takeover = "Posto tomado em disputa",
    outpost_lost = "Posto perdido",
    level_up = "Nivel aumentado",
    maintenance = "Manutencao paga",
    auto_maintain = "Manutencao automatica",
    contest_bid = "Lance de disputa",
    replace_generator = "Gerador trocado",
    withdraw_item = "Item retirado",
    buy_listing = "Compra na loja",
    fuel_purchase = "Compra de combustivel",
    distribute_treasury = "Tesouro distribuido",
    faction_dissolved = "Faccao dissolvida",
    expire = "Posto expirou",
}

function A.actionLabel(action)
    action = tostring(action or "")
    if ACTION_FALLBACK[action] then return tr("UI_ZRZ_OAdm_Act_" .. action, ACTION_FALLBACK[action]) end
    local plain = action:gsub("_", " ")
    return plain ~= "" and plain or "-"
end

--- Registro de auditoria -> linhas (mais novo primeiro), filtradas pela busca.
function A.auditRows(audit, terms, definitions)
    local rows = {}
    for _, entry in ipairs(type(audit) == "table" and audit or {}) do
        local definition = definitions and entry.outpostId and definitions[entry.outpostId] or nil
        local place = definition and A.locationLabel(definition, entry.outpostId) or tostring(entry.outpostId or "")
        local label = A.actionLabel(entry.action)
        if A.matchesTerms(terms, label, entry.action, entry.actor, entry.outpostId, place, entry.detail) then
            rows[#rows + 1] = { entry = entry, label = label, place = place, at = tonumber(entry.at) or 0 }
        end
    end
    table.sort(rows, function(a, b) return a.at > b.at end)
    return rows
end

function A.factionRows(all, terms, sortBy)
    local rows = {}
    for _, row in ipairs(all or {}) do
        if A.matchesTerms(terms, row.name, row.tag, row.founder, row.id) then rows[#rows + 1] = row end
    end
    if sortBy == "name" then
        table.sort(rows, function(a, b) return normalize(a.name or a.id) < normalize(b.name or b.id) end)
    end
    return rows
end

--- "1.234.567"
function A.thousands(n)
    local s = tostring(math.floor(tonumber(n) or 0))
    local sign = ""
    if s:sub(1, 1) == "-" then sign, s = "-", s:sub(2) end
    local out = s:reverse():gsub("(%d%d%d)", "%1."):reverse()
    if out:sub(1, 1) == "." then out = out:sub(2) end
    return sign .. out
end

-- Item: existe no jogo? nome e icone (cache: o admin digita letra por letra).
local itemCache = {}
function A.itemInfo(itemId)
    itemId = tostring(itemId or "")
    if itemId == "" then return nil end
    local cached = itemCache[itemId]
    if cached then return cached end
    local info = { exists = false, name = itemId, texture = nil }
    local okScript, scriptItem = pcall(function()
        return ScriptManager and ScriptManager.instance and ScriptManager.instance:FindItem(itemId) or nil
    end)
    if okScript and scriptItem then
        info.exists = true
        local okTex, tex = pcall(function() return scriptItem:getNormalTexture() end)
        if okTex then info.texture = tex end
    end
    if ZRZ.outpostItemDisplayName then
        local okName, name = pcall(ZRZ.outpostItemDisplayName, itemId)
        if okName and name then info.name = name end
    end
    itemCache[itemId] = info
    return info
end

-- ============================================================ acoes comuns

local function notify(text, kind)
    if RZUI and RZUI.Toast and RZUI.Toast.show then
        RZUI.Toast.show(text, kind or "info")
        return
    end
    local C = client()
    if C and C.showHalo then
        if kind == "bad" then C.showHalo(text, 255, 90, 90) else C.showHalo(text, 230, 230, 230) end
    end
end
A.notify = notify

local function send(command, args)
    local C = client()
    if C and C.sendRequest then C.sendRequest(command, args or {}) end
end
A.send = send

local function confirm(text, onYes, onNo)
    local w, h = 440, 180
    local core = getCore()
    local modal = ISModalDialog:new((core:getScreenWidth() - w) / 2, (core:getScreenHeight() - h) / 2, w, h,
        text, true, nil, function(_, button)
            if button and button.internal == "YES" then
                if onYes then onYes() end
            elseif onNo then
                onNo()
            end
        end)
    modal:initialise()
    modal:addToUIManager()
    modal:setAlwaysOnTop(true)
    return modal
end
A.confirm = confirm

function A.showOnMap(center)
    if not center or not ISWorldMap or not ISWorldMap.ShowWorldMap then return end
    local player = getPlayer()
    local playerNum = player and player:getPlayerNum() or 0
    pcall(ISWorldMap.ShowWorldMap, playerNum, center.x, center.y, 19.0)
    local inst = ISWorldMap_instance
    if inst and inst.mapAPI then
        pcall(function()
            inst.mapAPI:centerOn(center.x, center.y)
            inst.mapAPI:setZoom(19.0)
        end)
    end
end

--- Teleporte de admin com o comando do proprio jogo (o servidor confere o acesso).
function A.teleport(center)
    if not center then return end
    local x, y, z = math.floor(tonumber(center.x) or 0), math.floor(tonumber(center.y) or 0), math.floor(tonumber(center.z) or 0)
    if isClient() and SendCommandToServer then
        SendCommandToServer("/teleportto " .. x .. "," .. y .. "," .. z)
    else
        local player = getPlayer()
        if player and player.teleportTo then player:teleportTo(x + 0.5, y + 0.5, z) end
    end
end

-- ================================================================== janela

local Window = nil

local function defineWindow()
    if Window then return Window end
    local T, D, I = RZUI.T, RZUI.Draw, RZUI.Icons
    local PAD = T.pad
    local GAP = T.space.sm
    local BTN = T.btnH
    local LINE = T.snap(T.fontH.body + T.space.xs)
    local SECTION = T.snap(T.fontH.section + T.space.xs)
    local CAPTION = T.snap(T.fontH.meta + T.space.xs)
    local CHIP_H = T.snap(T.fontH.body + T.space.sm)
    local LEFT_W = 380
    local LIST_ROWS_MIN = 4

    Window = RZUI.Window:derive("ZRZ_OutpostAdminWindow")

    function Window:new(x, y, w, h)
        local o = RZUI.Window.new(self, x, y, w, h, tr("UI_ZRZ_OAdm_Title", "Admin de Outposts"))
        o.titleIcon = "shield"
        o.tab = "outposts"
        o.filter = "all"
        o.factionSort = "balance"
        o.collapsed = {}
        o.selectedId = nil
        o.selectedType = A.TYPES[1]
        o.selectedFactionId = nil
        o.editorItems = {}
        o.pricing = false
        o.baseline = nil
        o.loadedKey = nil
        o.serverChanged = false
        o.factionRows = {}
        o.factionCanQuery = nil
        o.factionGeneration = 0
        o.lastFactionGeneration = -1
        o.lastRevision = -1
        o.lastGeneration = -1
        o.lastQuery = ""
        o.rows = {}
        o.all = {}
        return o
    end

    local function button(self, title, onClick, kind, icon, tip)
        local b = RZUI.Button:new(0, 0, 100, BTN, title, self, onClick, { kind = kind or "neutral", icon = icon })
        b:initialise()
        b:instantiate()
        if tip then b.tooltip = tip end
        self:addChild(b)
        return b
    end

    local function entry(self, text, numbers, placeholder)
        local e = ISTextEntryBox:new(text or "", 0, 0, 100, BTN)
        if placeholder then e.placeholderText = placeholder end
        e:initialise()
        e:instantiate()
        if numbers and e.setOnlyNumbers then e:setOnlyNumbers(true) end
        self:addChild(e)
        return e
    end

    local function place(widget, x, y, w, h)
        widget:setX(x)
        widget:setY(y)
        if w then widget:setWidth(w) end
        if h then widget:setHeight(h) end
    end

    local function setVisible(list, on)
        for _, w in ipairs(list) do w:setVisible(on and true or false) end
    end

    -- --------------------------------------------------------- desenho das linhas

    local function outpostRow(list, item, index, x, y, w, h, selected, hover)
        local ty = y + math.floor((h - T.fontH.body) / 2)
        local iy = y + math.floor((h - 16) / 2)
        local right = x + w - 16
        if item.header then
            I.draw(list, item.collapsed and "chevron_right" or "chevron_down", x + T.space.sm, iy, 16, "label")
            I.draw(list, A.typeIcon(item.typeId), x + T.space.sm + 20, iy, 16, "text")
            D.text(list, A.typeLabel(item.typeId), x + T.space.sm + 42, ty, "text", "body")
            D.text(list, tr("UI_ZRZ_OAdm_GroupCount", "%1 ocupados de %2", item.owned, item.count),
                right, y + math.floor((h - T.fontH.meta) / 2), "dim", "meta", "right")
            D.rect(list, x + T.space.sm, y + h - 1, w - T.space.sm * 2 - 12, 1, "border")
            return
        end
        local runtime = item.runtime or {}
        local tx = x + T.accentBar + 28
        -- estado: icone + texto (cor so como estado)
        local stateText, stateColor, stateIcon
        if item.status == "contest" then
            stateText, stateColor, stateIcon = tr("UI_ZRZ_OAdm_StateContest", "disputa"), "warn", "sword"
        elseif item.status == "owned" then
            stateText = tostring(runtime.ownerFactionNameCached or tr("UI_ZRZ_OAdm_StateOwned", "ocupado"))
            stateColor, stateIcon = "good", "shield"
        else
            stateText, stateColor, stateIcon = tr("UI_ZRZ_OAdm_StateFree", "livre"), "dim", nil
        end
        local level = tr("UI_ZRZ_OAdm_LevelShort", "Nv %1", math.max(1, math.floor(tonumber(runtime.level) or 1)))
        local stateW = math.min(130, D.textW(stateText, "meta"))
        local levelW = D.textW(level, "meta")
        local cursor = right
        D.text(list, D.truncate(stateText, 130, "meta"), cursor, y + math.floor((h - T.fontH.meta) / 2), stateColor, "meta", "right")
        cursor = cursor - stateW - (stateIcon and 20 or 0)
        if stateIcon then I.draw(list, stateIcon, cursor, iy, 16, stateColor) end
        cursor = cursor - GAP - levelW
        D.text(list, level, cursor, y + math.floor((h - T.fontH.meta) / 2), "dim", "meta")
        -- problemas: icone de alerta antes do nome
        local problems = item.problems or {}
        if #problems > 0 then
            local zombies = false
            for _, p in ipairs(problems) do if p == "zombies" then zombies = true end end
            I.draw(list, zombies and "skull" or "warning", x + T.accentBar + 6, iy, 16, zombies and "bad" or "warn")
        end
        local nameW = cursor - GAP - tx
        D.text(list, D.truncate(item.location, nameW, "body"), tx, ty, selected and "text" or "label", "body")
    end

    local function templateRow(list, item, index, x, y, w, h, selected, hover)
        local ty = y + math.floor((h - T.fontH.body) / 2)
        local iy = y + math.floor((h - 16) / 2)
        local tx = x + T.accentBar + T.space.sm
        I.draw(list, A.typeIcon(item.typeId), tx, iy, 16, selected and "text" or "label")
        D.text(list, A.typeLabel(item.typeId), tx + 22, ty, selected and "text" or "label", "body")
        D.text(list, tr("UI_ZRZ_OAdm_TemplateCount", "%1 outposts", item.count), x + w - 16,
            y + math.floor((h - T.fontH.meta) / 2), "dim", "meta", "right")
    end

    local function factionRow(list, item, index, x, y, w, h, selected, hover)
        local ty = y + math.floor((h - T.fontH.body) / 2)
        local my = y + math.floor((h - T.fontH.meta) / 2)
        local iy = y + math.floor((h - 16) / 2)
        local right = x + w - 16
        local balance = A.thousands(item.rubyBalance)
        local bw = D.textW(balance, "body")
        D.text(list, balance, right, ty, "text", "body", "right")
        I.draw(list, "coin", right - bw - 20, iy, 16, "gold")
        local count = tr("UI_ZRZ_OAdm_FactionOutposts", "%1 post.", math.floor(tonumber(item.outpostCount) or 0))
        local cw = D.textW(count, "meta")
        local cx = right - bw - 20 - GAP - cw
        D.text(list, count, cx, my, "dim", "meta")
        local tx = x + T.accentBar + T.space.sm
        if item.resolved == false then
            I.draw(list, "warning", tx, iy, 16, "bad")
            tx = tx + 20
        end
        local name = tostring(item.name or item.id or "-")
        if item.tag and tostring(item.tag) ~= "" then name = "[" .. tostring(item.tag) .. "] " .. name end
        D.text(list, D.truncate(name, cx - GAP - tx, "body"), tx, ty,
            item.resolved == false and "dim" or (selected and "text" or "label"), "body")
    end

    local function itemRow(list, item, index, x, y, w, h, selected, hover)
        local win = list.zrzWindow
        local info = A.itemInfo(item.itemId) or {}
        local ty = y + math.floor((h - T.fontH.body) / 2)
        local iy = y + math.floor((h - 16) / 2)
        local tx = x + T.accentBar + T.space.sm
        if info.texture then
            list:drawTextureScaledAspect(info.texture, tx, iy, 16, 16, 1, 1, 1, 1)
        elseif not info.exists then
            I.draw(list, "warning", tx, iy, 16, "bad")
        end
        tx = tx + 22
        local cols = win and win.itemCols or {}
        local firstCol = cols[1] and cols[1].x or (x + w)
        D.text(list, D.truncate(info.name or item.itemId, firstCol - GAP - tx, "body"), tx, ty,
            info.exists and (selected and "text" or "label") or "bad", "body")
        local values = {
            tostring(math.floor(tonumber(item.chance) or 0)),
            tostring(item.baseAmount),
            "+" .. tostring(item.extraPerLevel),
            tostring(item.minLevel),
            "$" .. A.thousands(item.price),
        }
        for i, col in ipairs(cols) do
            D.text(list, values[i] or "", x + col.x + col.w, ty, "text", "body", "right")
        end
    end

    local function auditRow(list, item, index, x, y, w, h, selected, hover)
        local win = list.zrzWindow
        local ty = y + math.floor((h - T.fontH.body) / 2)
        local my = y + math.floor((h - T.fontH.meta) / 2)
        local iy = y + math.floor((h - 16) / 2)
        local right = x + w - 16
        local entryData = item.entry or {}
        local meta = tostring(entryData.actor or "-") .. "  -  " .. A.ago(item.at, win and win.now or 0)
        local mw = D.textW(meta, "meta")
        D.text(list, meta, right, my, "dim", "meta", "right")
        local tx = x + T.accentBar + T.space.sm
        local admin = tostring(entryData.action or ""):find("^admin_") ~= nil
        I.draw(list, admin and "shield" or "clock", tx, iy, 16, "label")
        tx = tx + 22
        local label = item.label
        if item.place ~= "" then label = label .. "  -  " .. item.place end
        D.text(list, D.truncate(label, right - mw - GAP * 2 - tx, "body"), tx, ty, selected and "text" or "label", "body")
    end

    -- ------------------------------------------------------------------ filhos

    function Window:createChildren()
        RZUI.Window.createChildren(self)
        local cx, cy, cw = self:contentRect()
        self.tabs = RZUI.TabBar:new(cx, cy, cw)
        self.tabs:setTabs({
            { id = "outposts", label = tr("UI_ZRZ_OAdm_TabOutposts", "Outposts"), icon = "map_pin" },
            { id = "templates", label = tr("UI_ZRZ_OAdm_TabTemplates", "Templates"), icon = "gear" },
            { id = "factions", label = tr("UI_ZRZ_OAdm_TabFactions", "Faccoes e OutCoin"), icon = "coin" },
            { id = "history", label = tr("UI_ZRZ_OAdm_TabHistory", "Historico"), icon = "clock" },
        })
        self.tabs:setOnChange(self, function(win, id) win:requestTab(id) end)
        self:addChild(self.tabs)

        -- coluna da esquerda
        self.searchEntry = entry(self, "", false, tr("UI_ZRZ_OAdm_SearchHint", "Buscar..."))
        self.searchEntry.tooltip = tr("UI_ZRZ_OAdm_SearchTip", "Busca por nome, categoria, dono, ID ou jogador.")
        self.filterBtn = button(self, "", Window.onFilter, "neutral", "filter",
            tr("UI_ZRZ_OAdm_FilterTip", "Troca o filtro da lista."))
        self.list = RZUI.List:new(0, 0, 100, 100)
        self.list.zrzWindow = self
        self.list:setOnSelect(self, Window.onPick)
        self.list:setOnDoubleClick(self, Window.onPickDouble)
        self:addChild(self.list)

        -- ficha do posto
        self.mapBtn = button(self, tr("UI_ZRZ_OAdm_Map", "Mapa"), Window.onMap, "neutral", "map_pin",
            tr("UI_ZRZ_OAdm_MapTip", "Abre o mapa centrado neste outpost."))
        self.tpBtn = button(self, tr("UI_ZRZ_OAdm_Teleport", "Ir ate la"), Window.onTeleport, "neutral", "run",
            tr("UI_ZRZ_OAdm_TeleportTip", "Teleporta voce para o centro do outpost."))
        self.histBtn = button(self, tr("UI_ZRZ_OAdm_History", "Historico"), Window.onOutpostHistory, "neutral", "clock",
            tr("UI_ZRZ_OAdm_HistoryTip", "Mostra o historico so deste outpost."))
        self.resetBtn = button(self, tr("UI_ZRZ_OAdm_ResetTemplate", "Template"), Window.onResetTemplate, "neutral", "refresh",
            tr("UI_ZRZ_OAdm_ResetTemplateTip", "Volta o loot e a loja deste outpost ao template da categoria."))
        self.releaseBtn = button(self, tr("UI_ZRZ_OAdm_Release", "Libertar"), Window.onRelease, "danger", "unlink",
            tr("UI_ZRZ_OAdm_ReleaseTip", "Tira a posse da faccao e devolve o outpost ao estado livre."))
        self.deleteBtn = button(self, tr("UI_ZRZ_OAdm_Delete", "Excluir"), Window.onDelete, "danger", "trash",
            tr("UI_ZRZ_OAdm_DeleteTip", "Remove o outpost de vez. Ele precisa estar livre."))
        self.detailButtons = { self.mapBtn, self.tpBtn, self.histBtn, self.resetBtn, self.releaseBtn, self.deleteBtn }

        -- editor (outposts e templates)
        self.cycleEntry = entry(self, "12", true)
        self.perCycleEntry = entry(self, "1", true)
        self.fuelEntry = entry(self, "0", false)
        self.pricingBtn = button(self, "", Window.onTogglePricing, "neutral", "lock",
            tr("UI_ZRZ_OAdm_PricingTip", "Se ligado, a faccao dona define os precos da loja."))
        self.itemList = RZUI.List:new(0, 0, 100, 100)
        self.itemList.zrzWindow = self
        self.itemList:setRowRenderer(itemRow)
        self.itemList:setEmptyText(tr("UI_ZRZ_OAdm_ItemsEmpty", "Nenhum item. Digite um ID abaixo e clique em Adicionar."))
        self.itemList:setOnSelect(self, Window.onItemPick)
        self:addChild(self.itemList)
        self.idEntry = entry(self, "", false, tr("UI_ZRZ_OAdm_ItemIdHint", "Base.Item"))
        self.chanceEntry = entry(self, "100", true)
        self.baseEntry = entry(self, "1", true)
        self.extraEntry = entry(self, "0", true)
        self.minLevelEntry = entry(self, "1", true)
        self.priceEntry = entry(self, "0", true)
        self.itemEntries = { self.chanceEntry, self.baseEntry, self.extraEntry, self.minLevelEntry, self.priceEntry }
        self.addItemBtn = button(self, tr("UI_ZRZ_OAdm_ItemAdd", "Adicionar"), Window.onAddItem, "neutral", "plus")
        self.removeItemBtn = button(self, "", Window.onRemoveItem, "danger", "trash",
            tr("UI_ZRZ_OAdm_ItemRemoveTip", "Tira o item selecionado da lista."))
        self.clearItemBtn = button(self, "", Window.onClearItem, "ghost", "close",
            tr("UI_ZRZ_OAdm_ItemClearTip", "Limpa o formulario do item."))

        -- rodape
        self.refreshBtn = button(self, tr("UI_ZRZ_OAdm_Refresh", "Atualizar"), Window.onRefresh, "neutral", "refresh",
            tr("UI_ZRZ_OAdm_RefreshTip", "Pede os dados de novo ao servidor."))
        self.reloadBtn = button(self, tr("UI_ZRZ_OAdm_Reload", "Recarregar arquivos"), Window.onReload, "neutral", "book",
            tr("UI_ZRZ_OAdm_ReloadTip", "Le de novo os arquivos de configuracao dos outposts no servidor."))
        self.discardBtn = button(self, tr("UI_ZRZ_OAdm_Discard", "Descartar"), Window.onDiscard, "neutral", "close",
            tr("UI_ZRZ_OAdm_DiscardTip", "Volta aos valores salvos no servidor."))
        self.saveBtn = button(self, tr("UI_ZRZ_OAdm_Save", "Salvar"), Window.onSave, "primary", "check")
        self.applyBtn = button(self, tr("UI_ZRZ_OAdm_SaveApply", "Salvar e aplicar"), Window.onApplyTemplate, "neutral", "swap",
            tr("UI_ZRZ_OAdm_SaveApplyTip", "Salva o template e copia para todos os outposts desta categoria."))
        self.bundledBtn = button(self, tr("UI_ZRZ_OAdm_Bundled", "Padrao do mod"), Window.onRestoreBundled, "neutral", "refresh",
            tr("UI_ZRZ_OAdm_BundledTip", "Volta o template ao padrao do mod e aplica nos outposts da categoria."))

        -- faccoes
        self.amountEntry = entry(self, "100", true)
        self.quickBtns = {}
        for _, value in ipairs({ 10, 100, 1000, 10000 }) do
            local b = button(self, A.thousands(value), Window.onQuickAmount, "neutral", nil)
            b.amount = value
            self.quickBtns[#self.quickBtns + 1] = b
        end
        self.addRubyBtn = button(self, tr("UI_ZRZ_OAdm_RubyAdd", "Adicionar"), Window.onAddRuby, "neutral", "plus",
            tr("UI_ZRZ_OAdm_RubyAddTip", "Credita a quantidade no saldo da faccao."))
        self.removeRubyBtn = button(self, tr("UI_ZRZ_OAdm_RubyRemove", "Remover"), Window.onRemoveRuby, "danger", "minus",
            tr("UI_ZRZ_OAdm_RubyRemoveTip", "Debita a quantidade. O saldo nunca fica negativo."))
        self.setRubyBtn = button(self, tr("UI_ZRZ_OAdm_RubySet", "Definir saldo"), Window.onSetRuby, "neutral", "edit",
            tr("UI_ZRZ_OAdm_RubySetTip", "Troca o saldo da faccao pela quantidade informada."))
        self.factionOutposts = RZUI.List:new(0, 0, 100, 100)
        self.factionOutposts:setEmptyText(tr("UI_ZRZ_OAdm_FactionNoOutposts", "Esta faccao nao tem outposts."))
        self.factionOutposts:setOnDoubleClick(self, Window.onFactionOutpost)
        self:addChild(self.factionOutposts)
        self.openOutpostBtn = button(self, tr("UI_ZRZ_OAdm_OpenOutpost", "Abrir outpost"), Window.onFactionOutpost,
            "neutral", "chevron_right", tr("UI_ZRZ_OAdm_OpenOutpostTip", "Abre o outpost selecionado na aba Outposts."))

        self.outpostWidgets = self.detailButtons
        self.editorWidgets = { self.cycleEntry, self.perCycleEntry, self.fuelEntry, self.pricingBtn, self.itemList,
            self.idEntry, self.chanceEntry, self.baseEntry, self.extraEntry, self.minLevelEntry, self.priceEntry,
            self.addItemBtn, self.removeItemBtn, self.clearItemBtn }
        self.factionWidgets = { self.amountEntry, self.addRubyBtn, self.removeRubyBtn, self.setRubyBtn,
            self.factionOutposts, self.openOutpostBtn }
        for _, b in ipairs(self.quickBtns) do self.factionWidgets[#self.factionWidgets + 1] = b end

        self:layout()
        self.tabs:setActive(self.tab, true)
        self:applyTab()
    end

    -- ---------------------------------------------------------------- layout

    --- Calcula as posicoes; o texto desenhado em prerender usa os mesmos y (self.L).
    function Window:layout()
        local cx, cy, cw, ch = self:contentRect()
        local L = {}
        self.L = L
        L.cardY = cy + BTN
        L.cardH = cy + ch - L.cardY
        L.x0 = cx + PAD
        L.w0 = cw - PAD * 2
        L.chipY = L.cardY + PAD
        L.top = L.chipY + CHIP_H + PAD
        L.footY = cy + ch - PAD - BTN
        L.bottom = L.footY - PAD

        -- coluna da esquerda
        local filterW = 132
        place(self.searchEntry, L.x0 + 22, L.top, LEFT_W - filterW - GAP - 22, BTN)
        place(self.filterBtn, L.x0 + LEFT_W - filterW, L.top, filterW)
        L.listY = L.top + BTN + GAP
        place(self.list, L.x0, L.listY, LEFT_W, L.bottom - L.listY)

        -- coluna da direita
        local x1 = L.x0 + LEFT_W + PAD * 2
        local w1 = L.x0 + L.w0 - x1
        L.x1, L.w1 = x1, w1
        local y = L.top
        L.titleY = y
        y = y + SECTION + GAP
        L.infoY = y
        y = y + LINE * 4 + GAP
        local n = #self.detailButtons
        local bw = math.floor((w1 - GAP * (n - 1)) / n)
        for i, b in ipairs(self.detailButtons) do place(b, x1 + (i - 1) * (bw + GAP), y, bw) end
        L.detailBottom = y + BTN
        y = L.detailBottom + PAD * 2

        -- editor: configuracao
        L.configY = y
        y = y + SECTION
        local quarter = math.floor((w1 - GAP * 3) / 4)
        L.configCaptionY = y
        y = y + CAPTION
        place(self.cycleEntry, x1, y, quarter)
        place(self.perCycleEntry, x1 + (quarter + GAP), y, quarter)
        place(self.fuelEntry, x1 + (quarter + GAP) * 2, y, quarter)
        place(self.pricingBtn, x1 + (quarter + GAP) * 3, y, quarter)
        L.quarter = quarter
        y = y + BTN + PAD

        -- editor: itens (lista ocupa o que sobrar)
        L.itemsY = y
        y = y + SECTION
        L.itemHeadY = y
        y = y + CAPTION
        local formH = CAPTION + BTN + LINE + GAP
        local listY = y
        local listH = L.bottom - formH - GAP - listY
        local minH = self.itemList.rowH * LIST_ROWS_MIN
        L.needGrow = math.max(0, minH - listH)
        listH = math.max(minH, listH)
        place(self.itemList, x1, listY, w1, listH)
        y = listY + listH + GAP

        -- colunas numericas (mesmo x no cabecalho, nas linhas e nos campos)
        local colW = math.max(64, T.snap(D.textW(tr("UI_ZRZ_OAdm_ColMinLevel", "Nv min"), "meta") + 16),
            T.snap(D.textW("$99.999", "body") + 12))
        local captions = {
            tr("UI_ZRZ_OAdm_ColWeight", "Peso"), tr("UI_ZRZ_OAdm_ColBase", "Qtd"),
            tr("UI_ZRZ_OAdm_ColExtra", "+/nivel"), tr("UI_ZRZ_OAdm_ColMinLevel", "Nv min"),
            tr("UI_ZRZ_OAdm_ColPrice", "Preco"),
        }
        local cols = {}
        local right = w1 - 16 -- 16 = barra de rolagem da lista
        for i = #captions, 1, -1 do
            cols[i] = { x = right - colW, w = colW, caption = captions[i] }
            right = right - colW - GAP
        end
        self.itemCols = cols
        L.formCaptionY = y
        y = y + CAPTION
        L.formY = y
        local actionsW = BTN * 2 + GAP * 2
        local addW = RZUI.Button.fitWidth and RZUI.Button.fitWidth(tr("UI_ZRZ_OAdm_ItemUpdate", "Atualizar"), "plus") or 112
        addW = math.max(addW, 112)
        -- campos numericos: alinhados as colunas da lista, mas antes dos botoes de acao
        local formRight = w1 - actionsW - addW - GAP
        local fieldW = math.floor((formRight - GAP * 4) * 0.5 / 5)
        fieldW = math.max(48, math.min(colW, fieldW))
        local fx = x1 + formRight - (fieldW * 5 + GAP * 4)
        L.fieldX = {}
        for i, e in ipairs(self.itemEntries) do
            local ex = fx + (i - 1) * (fieldW + GAP)
            place(e, ex, y, fieldW)
            L.fieldX[i] = ex
        end
        L.fieldW = fieldW
        place(self.idEntry, x1, y, fx - GAP - x1)
        place(self.addItemBtn, x1 + formRight + GAP, y, addW)
        place(self.removeItemBtn, x1 + formRight + GAP + addW + GAP, y, BTN)
        place(self.clearItemBtn, x1 + formRight + GAP + addW + GAP + BTN + GAP, y, BTN)
        L.validY = y + BTN + T.space.xs

        -- rodape
        local fy = L.footY
        local function fit(b, icon) return math.max(112, RZUI.Button.fitWidth and RZUI.Button.fitWidth(b.title, icon) or 120) end
        place(self.refreshBtn, L.x0, fy, fit(self.refreshBtn, "refresh"))
        place(self.reloadBtn, self.refreshBtn.x + self.refreshBtn.width + GAP, fy, fit(self.reloadBtn, "book"))
        local rx = L.x0 + L.w0
        local function fromRight(b, icon)
            local w = fit(b, icon)
            rx = rx - w
            place(b, rx, fy, w)
            rx = rx - GAP
        end
        fromRight(self.saveBtn, "check")
        local saveX = rx
        fromRight(self.discardBtn, "close")
        L.dirtyRight = rx
        rx = saveX
        fromRight(self.applyBtn, "swap")
        fromRight(self.bundledBtn, "refresh")
        L.templateDirtyRight = rx

        -- faccoes
        y = L.top
        L.fTitleY = y
        y = y + SECTION + GAP
        L.fMetaY = y
        y = y + LINE
        L.fBalanceY = y + GAP
        y = y + GAP + T.snap(T.fontH.title + T.space.xs) + GAP
        L.fEarnY = y
        y = y + LINE
        L.fSpentY = y
        y = y + LINE
        L.fWarnY = y
        y = y + LINE + PAD
        L.fAdjustY = y
        y = y + SECTION
        place(self.amountEntry, x1, y, 140)
        local qx = x1 + 140 + GAP
        for _, b in ipairs(self.quickBtns) do
            local w = math.max(56, D.textW(b.title, "body") + 20)
            place(b, qx, y, w)
            qx = qx + w + T.space.xs
        end
        y = y + BTN + GAP
        local third = math.floor((w1 - GAP * 2) / 3)
        place(self.addRubyBtn, x1, y, third)
        place(self.removeRubyBtn, x1 + third + GAP, y, third)
        place(self.setRubyBtn, x1 + (third + GAP) * 2, y, third)
        y = y + BTN + PAD
        L.fOutpostsY = y
        y = y + SECTION
        local openW = fit(self.openOutpostBtn, "chevron_right")
        place(self.factionOutposts, x1, y, w1, math.max(BTN * 2, L.bottom - BTN - GAP - y))
        place(self.openOutpostBtn, x1 + w1 - openW, L.bottom - BTN, openW)
    end

    -- --------------------------------------------------------------- estado

    function Window:snapshot()
        local C = client()
        return C and C.getSnapshot and C.getSnapshot() or {}
    end

    function Window:query()
        return self.searchEntry and self.searchEntry:getText() or ""
    end

    function Window:currentSignature()
        return A.signature(self.cycleEntry:getText(), self.perCycleEntry:getText(), self.fuelEntry:getText(),
            self.pricing, self.editorItems)
    end

    function Window:isDirty()
        if not self.baseline or not self.cycleEntry then return false end
        if self.tab ~= "outposts" and self.tab ~= "templates" then return false end
        return self:currentSignature() ~= self.baseline
    end

    function Window:selectedOutpost()
        if not self.selectedId then return nil end
        for _, row in ipairs(self.all) do
            if tostring(row.id) == tostring(self.selectedId) then return row end
        end
        return nil
    end

    function Window:selectedFaction()
        if not self.selectedFactionId then return nil end
        for _, row in ipairs(self.factionRows) do
            if tostring(row.id) == tostring(self.selectedFactionId) then return row end
        end
        return nil
    end

    --- Carrega o editor do posto/template escolhido. Com alteracao pendente nao mexe
    --- (a nao ser `force`): a versao nova do servidor so marca serverChanged.
    function Window:loadEditor(force)
        local key, definition
        if self.tab == "outposts" then
            local row = self:selectedOutpost()
            if row then key, definition = "outposts:" .. tostring(row.id), row.definition end
        elseif self.tab == "templates" then
            if self.selectedType then
                key, definition = "templates:" .. self.selectedType, A.templateDefinition(self.selectedType)
            end
        end
        if not key then
            self.loadedKey, self.baseline, self.editorItems = nil, nil, {}
            self.itemList:setItems({})
            return
        end
        if key == self.loadedKey and not force then
            if self:isDirty() then
                self.serverChanged = true
                return
            end
        end
        local state = A.editorState(self:snapshot(), definition)
        self.cycleEntry:setText(state.cycle)
        self.perCycleEntry:setText(state.perCycle)
        self.fuelEntry:setText(state.fuel)
        self.pricing = state.pricing
        local keepItem = key == self.loadedKey and self.itemList:getSelected() or nil
        self.editorItems = state.items
        self.loadedKey = key
        self.serverChanged = false
        self.baseline = self:currentSignature()
        self:refreshItems(keepItem and keepItem.itemId or nil)
        if not keepItem then self:fillItemFields(nil) end
        self:refreshButtons()
    end

    function Window:refreshItems(selectId)
        self.itemList:setItems(self.editorItems, true)
        for i, it in ipairs(self.editorItems) do
            if selectId and it.itemId == selectId then
                self.itemList:setSelected(i, true)
                self.itemList:scrollToIndex(i)
            end
        end
    end

    function Window:fillItemFields(row)
        self.idEntry:setText(row and tostring(row.itemId) or "")
        self.chanceEntry:setText(tostring(row and math.floor(tonumber(row.chance) or 100) or 100))
        self.baseEntry:setText(tostring(row and row.baseAmount or 1))
        self.extraEntry:setText(tostring(row and row.extraPerLevel or 0))
        self.minLevelEntry:setText(tostring(row and row.minLevel or 1))
        self.priceEntry:setText(tostring(row and row.price or 0))
    end

    --- Monta a lista da esquerda para a aba atual.
    function Window:rebuildList()
        local terms = A.terms(self:query())
        local snap = self:snapshot()
        self.all = A.collectOutposts(snap)
        self.now = getTimestampMs and getTimestampMs() or 0
        local rows, selectIndex = {}, nil
        if self.tab == "outposts" then
            self.list:setRowRenderer(outpostRow)
            rows = A.buildOutpostRows(self.all, terms, self.filter, self.collapsed)
            self.list:setEmptyText(#self.all == 0
                and tr("UI_ZRZ_OAdm_NoOutposts", "Nenhum outpost recebido ainda. Clique em Atualizar.")
                or tr("UI_ZRZ_OAdm_NoMatch", "Nada encontrado com essa busca ou filtro."))
            for i, row in ipairs(rows) do
                if not row.header and tostring(row.id) == tostring(self.selectedId) then selectIndex = i end
            end
            if not selectIndex and not self.selectedId then
                for i, row in ipairs(rows) do
                    if not row.header then selectIndex = i self.selectedId = row.id break end
                end
            end
        elseif self.tab == "templates" then
            self.list:setRowRenderer(templateRow)
            local counts = {}
            for _, row in ipairs(self.all) do counts[row.typeId] = (counts[row.typeId] or 0) + 1 end
            for _, typeId in ipairs(A.TYPES) do
                if A.matchesTerms(terms, A.typeLabel(typeId), typeId) then
                    rows[#rows + 1] = { typeId = typeId, count = counts[typeId] or 0 }
                    if typeId == self.selectedType then selectIndex = #rows end
                end
            end
            self.list:setEmptyText(tr("UI_ZRZ_OAdm_NoMatch", "Nada encontrado com essa busca ou filtro."))
        elseif self.tab == "factions" then
            self.list:setRowRenderer(factionRow)
            rows = A.factionRows(self.factionRows, terms, self.factionSort)
            self.list:setEmptyText(self.factionCanQuery == false
                and tr("UI_ZRZ_OAdm_FactionsUnavailable", "A lista de faccoes do servidor ainda nao esta pronta.")
                or tr("UI_ZRZ_OAdm_FactionsEmpty", "Nenhuma faccao encontrada."))
            for i, row in ipairs(rows) do
                if tostring(row.id) == tostring(self.selectedFactionId) then selectIndex = i end
            end
            if not selectIndex and rows[1] then selectIndex = 1 self.selectedFactionId = rows[1].id end
        else
            self.list:setRowRenderer(auditRow)
            rows = A.auditRows(snap.audit, terms, snap.definitions)
            self.list:setEmptyText(snap.audit == nil
                and tr("UI_ZRZ_OAdm_AuditOff", "Sem historico: ligue \"Auditoria\" nas opcoes de sandbox dos Outposts.")
                or tr("UI_ZRZ_OAdm_NoMatch", "Nada encontrado com essa busca ou filtro."))
        end
        self.rows = rows
        self.list:setItems(rows, true)
        if selectIndex then
            self.list:setSelected(selectIndex, true)
        else
            self.list:setSelected(nil, true)
        end
        if self.tab == "factions" then self:refreshFactionOutposts() end
        self:refreshButtons()
    end

    function Window:refreshFactionOutposts()
        local faction = self:selectedFaction()
        local rows = {}
        if faction then
            for _, row in ipairs(self.all) do
                if row.status ~= "free" and tostring(row.runtime.ownerFactionId) == tostring(faction.id) then
                    rows[#rows + 1] = {
                        label = row.location .. "  (" .. A.typeLabel(row.typeId) .. ")",
                        icon = A.typeIcon(row.typeId),
                        right = tr("UI_ZRZ_OAdm_LevelShort", "Nv %1", math.max(1, math.floor(tonumber(row.runtime.level) or 1))),
                        id = row.id,
                    }
                end
            end
        end
        self.factionOutposts:setItems(rows)
    end

    function Window:refreshButtons()
        local row = self:selectedOutpost()
        local owned = row ~= nil and row.status ~= "free"
        local center = row and row.definition and row.definition.center or nil
        self.mapBtn:setEnable(center ~= nil)
        self.tpBtn:setEnable(center ~= nil)
        self.histBtn:setEnable(row ~= nil)
        self.resetBtn:setEnable(row ~= nil)
        self.releaseBtn:setEnable(owned)
        self.deleteBtn:setEnable(row ~= nil and not owned)
        self.deleteBtn.tooltip = owned
            and tr("UI_ZRZ_OAdm_DeleteOwnedTip", "Liberte o outpost antes de exclui-lo.")
            or tr("UI_ZRZ_OAdm_DeleteTip", "Remove o outpost de vez. Ele precisa estar livre.")
        self.pricingBtn:setTitle(self.pricing and tr("UI_ZRZ_OAdm_PricingOn", "Sim")
            or tr("UI_ZRZ_OAdm_PricingOff", "Nao"))
        self.pricingBtn:setIcon(self.pricing and "edit" or "lock")
        local filterLabel = {
            all = tr("UI_ZRZ_OAdm_FilterAll", "Todos"), owned = tr("UI_ZRZ_OAdm_FilterOwned", "Ocupados"),
            free = tr("UI_ZRZ_OAdm_FilterFree", "Livres"), contest = tr("UI_ZRZ_OAdm_FilterContest", "Em disputa"),
            problem = tr("UI_ZRZ_OAdm_FilterProblem", "Com problema"),
        }
        if self.tab == "factions" then
            self.filterBtn:setTitle(self.factionSort == "name" and tr("UI_ZRZ_OAdm_SortName", "Por nome")
                or tr("UI_ZRZ_OAdm_SortBalance", "Por saldo"))
            self.filterBtn:setIcon("sort")
        else
            self.filterBtn:setTitle(filterLabel[self.filter] or filterLabel.all)
            self.filterBtn:setIcon("filter")
        end
        local id = ZRZ.trim(self.idEntry:getText(), 128)
        local exists = false
        for _, it in ipairs(self.editorItems) do if it.itemId == id then exists = true end end
        self.addItemBtn:setTitle(exists and tr("UI_ZRZ_OAdm_ItemUpdate", "Atualizar") or tr("UI_ZRZ_OAdm_ItemAdd", "Adicionar"))
        self.addItemBtn:setIcon(exists and "check" or "plus")
        self.addItemBtn:setEnable(id ~= "")
        self.removeItemBtn:setEnable(self.itemList:getSelected() ~= nil)
        local faction = self:selectedFaction()
        for _, b in ipairs({ self.addRubyBtn, self.removeRubyBtn, self.setRubyBtn }) do b:setEnable(faction ~= nil) end
        self.openOutpostBtn:setEnable(self.factionOutposts:getSelected() ~= nil)
        self.saveBtn:setTitle(self.tab == "templates" and tr("UI_ZRZ_OAdm_SaveTemplate", "Salvar template")
            or tr("UI_ZRZ_OAdm_Save", "Salvar"))
    end

    --- Liga/desliga widgets conforme a aba.
    function Window:applyTab()
        local tab = self.tab
        local editor = tab == "outposts" or tab == "templates"
        local history = tab == "history"
        setVisible(self.outpostWidgets, tab == "outposts")
        setVisible(self.editorWidgets, editor)
        setVisible(self.factionWidgets, tab == "factions")
        self.filterBtn:setVisible(tab == "outposts" or tab == "factions")
        self.saveBtn:setVisible(editor)
        self.discardBtn:setVisible(editor)
        self.applyBtn:setVisible(tab == "templates")
        self.bundledBtn:setVisible(tab == "templates")
        self.reloadBtn:setVisible(editor or history)
        -- historico: a lista ocupa a largura toda
        local L = self.L
        if history then
            self.searchEntry:setWidth(L.w0 - 22)
            self.list:setWidth(L.w0)
            self.list:setHeight(L.bottom - L.listY - LINE * 2 - GAP)
        else
            local filterW = tab == "templates" and 0 or (132 + GAP)
            self.searchEntry:setWidth(LEFT_W - filterW - 22)
            self.list:setWidth(LEFT_W)
            self.list:setHeight(L.bottom - L.listY)
        end
        if editor then
            -- o salvar so do posto: o template tem os proprios botoes
            if tab == "outposts" then
                self.discardBtn:setX(self.saveBtn.x - GAP - self.discardBtn.width)
            else
                self.discardBtn:setX(self.bundledBtn.x - GAP - self.discardBtn.width)
            end
        end
        self:rebuildList()
        self:loadEditor(true)
        if tab == "factions" then self:requestLedger() end
    end

    function Window:switchTab(id)
        if id == self.tab then return end
        self.tab = id
        self.loadedKey, self.baseline = nil, nil
        self.searchEntry:setText("")
        self.lastQuery = ""
        self.tabs:setActive(id, true)
        self:applyTab()
    end

    --- Trocar de aba com alteracao pendente pergunta antes.
    function Window:requestTab(id)
        if id == self.tab then return end
        if self:isDirty() then
            local current = self.tab
            self.tabs:setActive(current, true)
            confirm(tr("UI_ZRZ_OAdm_DiscardConfirm", "Ha alteracoes nao salvas. Descartar?"), function()
                self.baseline = nil
                self:switchTab(id)
            end)
            return
        end
        self:switchTab(id)
    end

    function Window:requestLedger()
        send("requestAdminFactionLedger", {})
    end

    -- ------------------------------------------------------------- polling

    --- Chamado a cada quadro: dados novos do servidor e busca digitada.
    function Window:sync()
        local snap = self:snapshot()
        local revision = tonumber(snap.stateRevision) or 0
        local generation = tonumber(snap.snapshotGeneration) or 0
        local changed = false
        if revision ~= self.lastRevision or generation ~= self.lastGeneration then
            self.lastRevision, self.lastGeneration = revision, generation
            changed = true
        end
        if self.factionGeneration ~= self.lastFactionGeneration then
            self.lastFactionGeneration = self.factionGeneration
            changed = true
        end
        local query = self:query()
        if query ~= self.lastQuery then
            self.lastQuery = query
            changed = true
        end
        if changed then
            self:rebuildList()
            -- depois de "Template"/"Padrao do mod" a resposta do servidor substitui o editor
            local force = self.reloadOnSync == true and revision ~= self.reloadFromRevision
            self:loadEditor(force)
            if force then self.reloadOnSync = false end
        end
        local id = self.idEntry:getText()
        if id ~= self.lastIdText then
            self.lastIdText = id
            self:refreshButtons()
        end
    end

    -- ---------------------------------------------------------------- desenho

    local function chip(self, x, y, icon, text, color)
        local w = D.textW(text, "body") + (icon and 22 or 0) + T.space.md * 2
        D.panel(self, x, y, w, CHIP_H, "chip", "content", "border")
        local tx = x + T.space.md
        if icon then
            I.draw(self, icon, tx, y + math.floor((CHIP_H - 16) / 2), 16, color or "label")
            tx = tx + 22
        end
        D.text(self, text, tx, y + math.floor((CHIP_H - T.fontH.body) / 2), "text", "body")
        return x + w + GAP
    end

    local function info(self, x, y, w, icon, label, value, color)
        I.draw(self, icon, x, y + math.floor((T.fontH.body - 16) / 2), 16, "label")
        D.text(self, label, x + 22, y, "label", "body")
        local vx = x + 22 + 104
        D.text(self, D.truncate(tostring(value), w - (vx - x), "body"), vx, y, color or "text", "body")
    end

    function Window:drawSummary()
        local L = self.L
        local x, y = L.x0, L.chipY
        if self.tab == "factions" then
            local total, unresolved = 0, 0
            for _, row in ipairs(self.factionRows) do
                total = total + (tonumber(row.rubyBalance) or 0)
                if row.resolved == false then unresolved = unresolved + 1 end
            end
            x = chip(self, x, y, "users", tr("UI_ZRZ_OAdm_SumFactions", "Faccoes: %1", #self.factionRows))
            x = chip(self, x, y, "coin", tr("UI_ZRZ_OAdm_SumRuby", "OutCoin em circulacao: %1", A.thousands(total)), "gold")
            if unresolved > 0 then
                chip(self, x, y, "warning", tr("UI_ZRZ_OAdm_SumUnresolved", "Sem faccao no servidor: %1", unresolved), "bad")
            end
            return
        end
        if self.tab == "history" then
            local audit = self:snapshot().audit
            chip(self, x, y, "clock", tr("UI_ZRZ_OAdm_SumAudit", "Registros: %1 (os 100 mais novos)", type(audit) == "table" and #audit or 0))
            return
        end
        local s = A.summary(self.all)
        x = chip(self, x, y, "map_pin", tr("UI_ZRZ_OAdm_SumTotal", "Outposts: %1", s.total))
        x = chip(self, x, y, "shield", tr("UI_ZRZ_OAdm_SumOwned", "Ocupados: %1", s.owned), "good")
        x = chip(self, x, y, nil, tr("UI_ZRZ_OAdm_SumFree", "Livres: %1", s.free))
        if s.contest > 0 then x = chip(self, x, y, "sword", tr("UI_ZRZ_OAdm_SumContest", "Em disputa: %1", s.contest), "warn") end
        if s.zombies > 0 then x = chip(self, x, y, "skull", tr("UI_ZRZ_OAdm_SumZombies", "Com zumbis: %1", s.zombies), "bad") end
        if s.power > 0 then chip(self, x, y, "battery", tr("UI_ZRZ_OAdm_SumPower", "Sem energia/gerador: %1", s.power), "warn") end
    end

    function Window:drawOutpostDetail()
        local L = self.L
        local x1, w1 = L.x1, L.w1
        local row = self:selectedOutpost()
        if not row then
            D.text(self, tr("UI_ZRZ_OAdm_PickOutpost", "Escolha um outpost na lista."), x1, L.titleY, "label", "section")
            return
        end
        local runtime, definition = row.runtime or {}, row.definition or {}
        local title = row.location
        local idText = tostring(row.id)
        local idW = D.textW(idText, "meta")
        I.draw(self, A.typeIcon(row.typeId), x1, L.titleY + math.floor((T.fontH.section - 16) / 2), 16, "text")
        local tw = math.min(D.textW(title, "section"), w1 - idW - GAP - 22)
        D.text(self, D.truncate(title, w1 - idW - GAP - 22, "section"), x1 + 22, L.titleY, "text", "section")
        D.accentLine(self, x1 + 22, L.titleY + T.fontH.section + 2, tw)
        D.text(self, idText, x1 + w1, L.titleY + math.floor((T.fontH.section - T.fontH.meta) / 2), "dim", "meta", "right")

        local half = math.floor((w1 - PAD) / 2)
        local xa, xb = x1, x1 + half + PAD
        local y = L.infoY
        local statusText, statusColor
        if row.status == "contest" then
            statusText, statusColor = tr("UI_ZRZ_OAdm_StatusContest", "Ocupado, em disputa"), "warn"
        elseif row.status == "owned" then
            statusText, statusColor = tr("UI_ZRZ_OAdm_StatusOwned", "Ocupado"), "good"
        else
            statusText, statusColor = tr("UI_ZRZ_OAdm_StatusFree", "Livre"), "label"
        end
        if runtime.hasZombiesNearby == true then
            statusText = statusText .. "  -  " .. tr("UI_ZRZ_OAdm_Zombies", "zumbis perto")
            statusColor = "bad"
        end
        info(self, xa, y, half, "info", tr("UI_ZRZ_OAdm_Status", "Situacao"), statusText, statusColor)
        local power = A.powerPercent(runtime)
        local powerColor = row.status == "free" and "label" or (power >= 50 and "good" or (power >= 25 and "warn" or "bad"))
        info(self, xb, y, half, "battery", tr("UI_ZRZ_OAdm_Power", "Energia"),
            row.status == "free" and "-" or (tostring(power) .. "%"), powerColor)
        y = y + LINE
        local owner = row.status ~= "free" and tostring(runtime.ownerFactionNameCached or runtime.ownerFactionId or "-") or "-"
        if runtime.founderUser and row.status ~= "free" then
            owner = owner .. "  (" .. tostring(runtime.founderUser) .. ")"
        end
        info(self, xa, y, half, "users", tr("UI_ZRZ_OAdm_Owner", "Dono"), owner)
        local genActive = A.generatorActive(runtime)
        local genText = genActive and tr("UI_ZRZ_OAdm_GenOn", "Ligado")
            or (runtime.generator and runtime.generator.linked and tr("UI_ZRZ_OAdm_GenOff", "Desligado")
            or tr("UI_ZRZ_OAdm_GenMissing", "Sem gerador"))
        info(self, xb, y, half, "bulb", tr("UI_ZRZ_OAdm_Generator", "Gerador"), genText,
            genActive and "good" or (row.status == "free" and "label" or "warn"))
        y = y + LINE
        info(self, xa, y, half, "trophy", tr("UI_ZRZ_OAdm_Level", "Nivel"),
            tostring(math.max(1, math.floor(tonumber(runtime.level) or 1))))
        local inv = runtime.inventory or {}
        info(self, xb, y, half, "backpack", tr("UI_ZRZ_OAdm_Stock", "Estoque"),
            tostring(math.floor(tonumber(inv.totalItems) or 0)) .. " / " .. tostring(math.floor(tonumber(inv.maxItems) or 0)))
        y = y + LINE
        info(self, xa, y, half, "coin", tr("UI_ZRZ_OAdm_Treasury", "Tesouro"), "$" .. A.thousands(runtime.treasuryBalance))
        local center = definition.center
        info(self, xb, y, half, "map_pin", tr("UI_ZRZ_OAdm_Location", "Local"), center
            and (tostring(math.floor(center.x)) .. ", " .. tostring(math.floor(center.y)) .. "  (z " .. tostring(center.z or 0) .. ")")
            or "-")
    end

    function Window:drawTemplateDetail()
        local L = self.L
        local x1, w1 = L.x1, L.w1
        local typeId = self.selectedType
        if not typeId then return end
        local title = tr("UI_ZRZ_OAdm_TemplateTitle", "Template: %1", A.typeLabel(typeId))
        I.draw(self, A.typeIcon(typeId), x1, L.titleY + math.floor((T.fontH.section - 16) / 2), 16, "text")
        D.text(self, D.truncate(title, w1 - 22, "section"), x1 + 22, L.titleY, "text", "section")
        D.accentLine(self, x1 + 22, L.titleY + T.fontH.section + 2, math.min(w1 - 22, D.textW(title, "section")))
        local count, owned = 0, 0
        for _, row in ipairs(self.all) do
            if row.typeId == typeId then
                count = count + 1
                if row.status ~= "free" then owned = owned + 1 end
            end
        end
        local y = L.infoY
        info(self, x1, y, w1, "map_pin", tr("UI_ZRZ_OAdm_TemplateUsedBy", "Usado por"),
            tr("UI_ZRZ_OAdm_TemplateUsedByValue", "%1 outposts (%2 ocupados)", count, owned))
        y = y + LINE
        D.text(self, D.truncate(tr("UI_ZRZ_OAdm_TemplateHelp1",
            "Salvar template grava so o template: os outposts nao mudam."), w1, "body"), x1, y, "label", "body")
        y = y + LINE
        D.text(self, D.truncate(tr("UI_ZRZ_OAdm_TemplateHelp2",
            "Salvar e aplicar copia para todos os outposts desta categoria."), w1, "body"), x1, y, "label", "body")
        y = y + LINE
        D.text(self, D.truncate(tr("UI_ZRZ_OAdm_TemplateHelp3",
            "Padrao do mod volta ao template original e aplica nos outposts."), w1, "body"), x1, y, "label", "body")
    end

    function Window:drawEditor()
        local L = self.L
        local x1, w1 = L.x1, L.w1
        D.rect(self, x1, L.configY - PAD, w1, 1, "border")
        D.text(self, tr("UI_ZRZ_OAdm_SectionConfig", "Geracao e loja"), x1, L.configY, "text", "section")
        local captions = {
            tr("UI_ZRZ_OAdm_Cycle", "Respawn (horas)"), tr("UI_ZRZ_OAdm_PerCycle", "Itens por ciclo"),
            tr("UI_ZRZ_OAdm_Fuel", "Combustivel ($/L)"), tr("UI_ZRZ_OAdm_Pricing", "Faccao define precos"),
        }
        for i, text in ipairs(captions) do
            D.text(self, D.truncate(text, L.quarter, "meta"), x1 + (i - 1) * (L.quarter + GAP), L.configCaptionY, "label", "meta")
        end

        local count = #self.editorItems
        D.text(self, tr("UI_ZRZ_OAdm_SectionItems", "Itens que o outpost gera (%1)", count), x1, L.itemsY, "text", "section")
        local weight = A.totalWeight(self.editorItems)
        D.text(self, tr("UI_ZRZ_OAdm_TotalWeight", "Peso total: %1", math.floor(weight)), x1 + w1,
            L.itemsY + math.floor((T.fontH.section - T.fontH.meta) / 2), "dim", "meta", "right")
        D.text(self, tr("UI_ZRZ_OAdm_ColItem", "Item"), x1 + T.accentBar + T.space.sm + 22, L.itemHeadY, "label", "meta")
        for _, col in ipairs(self.itemCols or {}) do
            D.text(self, col.caption, x1 + col.x + col.w, L.itemHeadY, "label", "meta", "right")
        end

        -- formulario do item
        D.text(self, tr("UI_ZRZ_OAdm_ItemId", "ID do item"), x1, L.formCaptionY, "label", "meta")
        local fieldCaptions = {
            tr("UI_ZRZ_OAdm_ColWeight", "Peso"), tr("UI_ZRZ_OAdm_ColBase", "Qtd"),
            tr("UI_ZRZ_OAdm_ColExtra", "+/nivel"), tr("UI_ZRZ_OAdm_ColMinLevel", "Nv min"),
            tr("UI_ZRZ_OAdm_ColPrice", "Preco"),
        }
        for i, text in ipairs(fieldCaptions) do
            D.text(self, D.truncate(text, L.fieldW, "meta"), L.fieldX[i], L.formCaptionY, "label", "meta")
        end
        -- validacao do ID digitado
        local id = ZRZ.trim(self.idEntry:getText(), 128)
        local vy = L.validY
        if id ~= "" then
            local itemInfo = A.itemInfo(id)
            if itemInfo and itemInfo.exists then
                if itemInfo.texture then
                    self:drawTextureScaledAspect(itemInfo.texture, x1, vy + math.floor((T.fontH.body - 16) / 2), 16, 16, 1, 1, 1, 1)
                else
                    I.draw(self, "check", x1, vy + math.floor((T.fontH.body - 16) / 2), 16, "good")
                end
                D.text(self, D.truncate(itemInfo.name, w1 - 22, "body"), x1 + 22, vy, "label", "body")
            else
                I.draw(self, "warning", x1, vy + math.floor((T.fontH.body - 16) / 2), 16, "bad")
                D.text(self, D.truncate(tr("UI_ZRZ_OAdm_ItemUnknown", "Item nao existe no jogo: %1", id), w1 - 22, "body"),
                    x1 + 22, vy, "bad", "body")
            end
        else
            D.text(self, D.truncate(tr("UI_ZRZ_OAdm_ItemFormHelp",
                "Clique num item da lista para editar, ou digite um ID (ex.: Base.Axe) para adicionar."), w1, "body"),
                x1, vy, "dim", "body")
        end
    end

    function Window:drawFooterState()
        if self.tab ~= "outposts" and self.tab ~= "templates" then return end
        local L = self.L
        local right = self.discardBtn.x - GAP
        local y = L.footY + math.floor((BTN - T.fontH.body) / 2)
        if self:isDirty() then
            local text = self.serverChanged
                and tr("UI_ZRZ_OAdm_DirtyServer", "Nao salvo (o servidor mudou: salvar sobrescreve)")
                or tr("UI_ZRZ_OAdm_Dirty", "Alteracoes nao salvas")
            local tw = D.textW(text, "body")
            D.text(self, text, right, y, "warn", "body", "right")
            I.draw(self, "warning", right - tw - 20, L.footY + math.floor((BTN - 16) / 2), 16, "warn")
        end
    end

    function Window:drawFaction()
        local L = self.L
        local x1, w1 = L.x1, L.w1
        local f = self:selectedFaction()
        if not f then
            D.text(self, tr("UI_ZRZ_OAdm_PickFaction", "Escolha uma faccao na lista."), x1, L.fTitleY, "label", "section")
            return
        end
        local name = tostring(f.name or f.id)
        if f.tag and tostring(f.tag) ~= "" then name = "[" .. tostring(f.tag) .. "] " .. name end
        D.text(self, D.truncate(name, w1, "section"), x1, L.fTitleY, "text", "section")
        D.accentLine(self, x1, L.fTitleY + T.fontH.section + 2, math.min(w1, D.textW(name, "section")))
        D.text(self, D.truncate(tr("UI_ZRZ_OAdm_FactionMeta", "Fundador: %1   Membros: %2   Online: %3   Outposts: %4",
            tostring(f.founder or "-"), math.floor(tonumber(f.memberCount) or 0), math.floor(tonumber(f.onlineCount) or 0),
            math.floor(tonumber(f.outpostCount) or 0)), w1, "body"), x1, L.fMetaY, "label", "body")
        I.draw(self, "coin", x1, L.fBalanceY + math.floor((T.fontH.title - 24) / 2), 24, "gold")
        D.text(self, tr("UI_ZRZ_OAdm_Balance", "%1 OutCoin", A.thousands(f.rubyBalance)), x1 + 32, L.fBalanceY, "text", "title")
        local stats = type(f.stats) == "table" and f.stats or {}
        local function n(v) return A.thousands(v) end
        I.draw(self, "plus", x1, L.fEarnY + math.floor((T.fontH.body - 16) / 2), 16, "label")
        D.text(self, D.truncate(tr("UI_ZRZ_OAdm_Earned", "Ganhou: %1 por abates, %2 por tempo online",
            n(stats.kills), n(stats.onlineRubyGranted)), w1 - 22, "body"), x1 + 22, L.fEarnY, "label", "body")
        I.draw(self, "minus", x1, L.fSpentY + math.floor((T.fontH.body - 16) / 2), 16, "label")
        D.text(self, D.truncate(tr("UI_ZRZ_OAdm_Spent", "Gastou: %1 em manutencao, %2 em niveis, %3 em lances",
            n(stats.spentOnMaintenance), n(stats.spentOnLevels), n(stats.spentOnBids)), w1 - 22, "body"),
            x1 + 22, L.fSpentY, "label", "body")
        if f.resolved == false then
            I.draw(self, "warning", x1, L.fWarnY + math.floor((T.fontH.body - 16) / 2), 16, "bad")
            D.text(self, D.truncate(tr("UI_ZRZ_OAdm_FactionMissing",
                "Faccao nao existe mais no servidor. O saldo fica guardado por 7 dias."), w1 - 22, "body"),
                x1 + 22, L.fWarnY, "bad", "body")
        end
        D.rect(self, x1, L.fAdjustY - PAD, w1, 1, "border")
        D.text(self, tr("UI_ZRZ_OAdm_SectionAdjust", "Ajustar saldo"), x1, L.fAdjustY, "text", "section")
        D.text(self, tr("UI_ZRZ_OAdm_SectionFactionOutposts", "Outposts desta faccao"), x1, L.fOutpostsY, "text", "section")
    end

    function Window:drawHistoryDetail()
        local L = self.L
        local row = self.list:getSelected()
        local y = self.list.y + self.list.height + GAP
        if not row then
            D.text(self, tr("UI_ZRZ_OAdm_HistoryHelp", "Clique num registro para ver o detalhe. Clique duplo abre o outpost."), L.x0, y, "dim", "body")
            return
        end
        local e = row.entry or {}
        D.text(self, D.truncate(tr("UI_ZRZ_OAdm_HistoryDetail", "%1 por %2 em %3", row.label, tostring(e.actor or "-"),
            row.place ~= "" and row.place or "-"), L.w0, "body"), L.x0, y, "text", "body")
        D.text(self, D.truncate(tostring(e.detail or ""), L.w0, "body"), L.x0, y + LINE, "label", "body")
    end

    function Window:prerender()
        RZUI.Window.prerender(self)
        if self.isCollapsed then return end
        self:sync()
        local cx, _, cw = self:contentRect()
        local L = self.L
        D.fill(self, cx, L.cardY, cw, L.cardH, "card", "card")
        D.outline(self, cx, L.cardY, cw, L.cardH, "card", "border")
        self:drawSummary()
        I.draw(self, "search", L.x0, L.top + math.floor((BTN - 16) / 2), 16, "label")
        if self.tab == "history" then
            self:drawHistoryDetail()
            return
        end
        -- divisor vertical entre as colunas
        D.rect(self, L.x0 + LEFT_W + PAD, L.top, 1, L.bottom - L.top, "border")
        if self.tab == "outposts" then
            self:drawOutpostDetail()
            self:drawEditor()
        elseif self.tab == "templates" then
            self:drawTemplateDetail()
            self:drawEditor()
        else
            self:drawFaction()
        end
        self:drawFooterState()
    end

    -- ----------------------------------------------------------------- acoes

    --- Clique numa linha da lista da esquerda.
    function Window:onPick(row, index)
        if not row then return end
        if self.tab == "outposts" then
            if row.header then
                self.collapsed[row.typeId] = not (self.collapsed[row.typeId] == true)
                self:rebuildList()
                return
            end
            if tostring(row.id) == tostring(self.selectedId) then return end
            self:guardDirty(function()
                self.selectedId = row.id
                self:loadEditor(true)
                self:refreshButtons()
            end, function() self:rebuildList() end)
        elseif self.tab == "templates" then
            if row.typeId == self.selectedType then return end
            self:guardDirty(function()
                self.selectedType = row.typeId
                self:loadEditor(true)
            end, function() self:rebuildList() end)
        elseif self.tab == "factions" then
            self.selectedFactionId = row.id
            self:refreshFactionOutposts()
            self:refreshButtons()
        end
    end

    function Window:onPickDouble(row)
        if self.tab == "history" and row and row.entry and row.entry.outpostId then
            self:openOutpost(row.entry.outpostId)
        end
    end

    --- Roda `action` ja, ou depois de confirmar o descarte das alteracoes; `undo` se nao.
    function Window:guardDirty(action, undo)
        if not self:isDirty() then
            action()
            return
        end
        -- a lista ja marcou a linha nova: volta a marcar a atual ate o admin responder
        if undo then undo() end
        confirm(tr("UI_ZRZ_OAdm_DiscardConfirm", "Ha alteracoes nao salvas. Descartar?"), function()
            self.baseline = nil
            action()
            self:rebuildList()
        end)
    end

    function Window:openOutpost(outpostId)
        if not outpostId then return end
        self.selectedId = outpostId
        self.filter = "all"
        self.searchEntry:setText("")
        self.lastQuery = ""
        for _, row in ipairs(self.all) do
            if tostring(row.id) == tostring(outpostId) then self.collapsed[row.typeId] = nil end
        end
        if self.tab ~= "outposts" then
            self:requestTab("outposts")
        else
            self:rebuildList()
            self:loadEditor(true)
        end
        local index = nil
        for i, row in ipairs(self.rows) do
            if not row.header and tostring(row.id) == tostring(outpostId) then index = i end
        end
        if index then self.list:scrollToIndex(index) end
    end

    function Window:onFilter()
        if self.tab == "factions" then
            self.factionSort = self.factionSort == "name" and "balance" or "name"
        else
            local index = 1
            for i, f in ipairs(A.FILTERS) do if f == self.filter then index = i end end
            self.filter = A.FILTERS[(index % #A.FILTERS) + 1]
        end
        self:rebuildList()
    end

    function Window:onMap()
        local row = self:selectedOutpost()
        if row and row.definition then A.showOnMap(row.definition.center) end
    end

    function Window:onTeleport()
        local row = self:selectedOutpost()
        if row and row.definition and row.definition.center then
            A.teleport(row.definition.center)
            notify(tr("UI_ZRZ_OAdm_TeleportDone", "Indo para %1.", row.location), "info")
        end
    end

    function Window:onOutpostHistory()
        local row = self:selectedOutpost()
        if not row then return end
        self:requestTab("history")
        if self.tab == "history" then
            self.searchEntry:setText(tostring(row.id))
        end
    end

    function Window:onResetTemplate()
        local row = self:selectedOutpost()
        if not row then return end
        confirm(tr("UI_ZRZ_OAdm_ResetConfirm", "Voltar o loot e a loja de \"%1\" ao template de %2?",
            row.location, A.typeLabel(row.typeId)), function()
            self.reloadOnSync, self.reloadFromRevision = true, self.lastRevision
            send("resetOutpostToCategoryTemplate", { outpostId = row.id })
        end)
    end

    function Window:onRelease()
        local row = self:selectedOutpost()
        if not row or row.status == "free" then return end
        confirm(tr("UI_ZRZ_OAdm_ReleaseConfirm",
            "Libertar \"%1\" da faccao %2?\n\nA posse e os dados do outpost (estoque, tesouro, nivel) serao limpos.",
            row.location, tostring(row.runtime.ownerFactionNameCached or "-")), function()
            send("requestAdminReleaseOutpost", { outpostId = row.id })
        end)
    end

    function Window:onDelete()
        local row = self:selectedOutpost()
        if not row then return end
        if row.status ~= "free" then
            notify(tr("UI_ZRZ_OAdm_DeleteOwnedTip", "Liberte o outpost antes de exclui-lo."), "bad")
            return
        end
        confirm(tr("UI_ZRZ_OAdm_DeleteConfirm", "Excluir o outpost \"%1\" de vez?\n\nIsso remove a configuracao e nao tem volta.",
            tostring(row.definition and row.definition.name or row.id)), function()
            send("requestAdminDeleteOutpost", { outpostId = row.id })
            self.selectedId = nil
        end)
    end

    function Window:onTogglePricing()
        self.pricing = not self.pricing
        self:refreshButtons()
    end

    function Window:onItemPick(row)
        self:fillItemFields(row)
        self:refreshButtons()
    end

    function Window:onAddItem()
        local row, reason = A.itemFromFields(self.idEntry:getText(), self.chanceEntry:getText(), self.baseEntry:getText(),
            self.extraEntry:getText(), self.minLevelEntry:getText(), self.priceEntry:getText())
        if not row then
            if reason == "missing_id" then notify(tr("UI_ZRZ_OAdm_ItemNeedId", "Digite o ID do item."), "bad") end
            return
        end
        local itemInfo = A.itemInfo(row.itemId)
        if itemInfo and not itemInfo.exists then
            notify(tr("UI_ZRZ_OAdm_ItemUnknownAdded", "Atencao: %1 nao existe no jogo (adicionado assim mesmo).", row.itemId), "warn")
        end
        A.upsertItem(self.editorItems, row)
        self:refreshItems(row.itemId)
        self:refreshButtons()
    end

    function Window:onRemoveItem()
        local selected = self.itemList:getSelected()
        if not selected then return end
        for i = #self.editorItems, 1, -1 do
            if self.editorItems[i].itemId == selected.itemId then table.remove(self.editorItems, i) end
        end
        self.itemList:setSelected(nil, true)
        self:refreshItems(nil)
        self:fillItemFields(nil)
        self:refreshButtons()
    end

    function Window:onClearItem()
        self.itemList:setSelected(nil, true)
        self:fillItemFields(nil)
        self:refreshButtons()
    end

    function Window:payload()
        return {
            lootCycleHours = tonumber(self.cycleEntry:getText()) or 12,
            baseItemsPerCycle = tonumber(self.perCycleEntry:getText()) or 1,
            fuelPricePerLiter = tonumber(self.fuelEntry:getText()) or 0,
            allowPlayerPricing = self.pricing == true,
            items = self.editorItems,
        }
    end

    --- Depois de mandar: o que esta na tela vira a base (a volta do servidor recarrega).
    function Window:markSaved()
        self.baseline = self:currentSignature()
        self.serverChanged = false
    end

    function Window:onSave()
        if self.tab == "templates" then
            if not self.selectedType then return end
            local args = self:payload()
            args.typeId = self.selectedType
            send("saveCategoryLootTemplate", args)
            self:markSaved()
            return
        end
        local row = self:selectedOutpost()
        if not row then return end
        local args = self:payload()
        args.outpostId = row.id
        send("saveAdminOutpostConfig", args)
        self:markSaved()
    end

    function Window:onApplyTemplate()
        local typeId = self.selectedType
        if not typeId then return end
        local count = 0
        for _, row in ipairs(self.all) do if row.typeId == typeId then count = count + 1 end end
        confirm(tr("UI_ZRZ_OAdm_ApplyConfirm", "Salvar o template de %1 e aplicar em %2 outposts?", A.typeLabel(typeId), count),
            function()
                local args = self:payload()
                args.typeId = typeId
                send("applyCategoryLootTemplate", args)
                self:markSaved()
            end)
    end

    function Window:onRestoreBundled()
        local typeId = self.selectedType
        if not typeId then return end
        confirm(tr("UI_ZRZ_OAdm_BundledConfirm", "Voltar o template de %1 ao padrao do mod e aplicar nos outposts?",
            A.typeLabel(typeId)), function()
            self.reloadOnSync, self.reloadFromRevision = true, self.lastRevision
            send("restoreBundledCategoryLootTemplate", { typeId = typeId, applyToOutposts = true })
        end)
    end

    function Window:onDiscard()
        if not self:isDirty() then return end
        confirm(tr("UI_ZRZ_OAdm_DiscardConfirm", "Ha alteracoes nao salvas. Descartar?"), function()
            self.baseline = nil
            self:loadEditor(true)
        end)
    end

    function Window:onRefresh()
        send("requestAdminSnapshot", {})
        if self.tab == "factions" then self:requestLedger() end
    end

    function Window:onReload()
        confirm(tr("UI_ZRZ_OAdm_ReloadConfirm", "Ler de novo os arquivos dos outposts no servidor?\nMudancas feitas nos arquivos entram agora."),
            function() send("reloadEditableOutpostData", {}) end)
    end

    function Window:onQuickAmount(btn)
        self.amountEntry:setText(tostring(btn.amount))
    end

    function Window:adjustRuby(mode)
        local f = self:selectedFaction()
        if not f then return end
        local amount = math.floor(tonumber(self.amountEntry:getText()) or 0)
        if amount < 0 or (mode ~= "set" and amount <= 0) then
            notify(tr("UI_ZRZ_OAdm_RubyInvalid", "Informe uma quantidade valida de OutCoin."), "bad")
            return
        end
        local args = { factionId = f.id, factionName = f.name, mode = mode, amount = amount }
        if mode == "set" then
            confirm(tr("UI_ZRZ_OAdm_RubySetConfirm", "Trocar o saldo de %1 de %2 para %3 OutCoin?",
                tostring(f.name or f.id), A.thousands(f.rubyBalance), A.thousands(amount)), function()
                send("requestAdminAdjustFactionRuby", args)
            end)
            return
        end
        send("requestAdminAdjustFactionRuby", args)
    end

    function Window:onAddRuby() self:adjustRuby("add") end
    function Window:onRemoveRuby() self:adjustRuby("remove") end
    function Window:onSetRuby() self:adjustRuby("set") end

    function Window:onFactionOutpost()
        local row = self.factionOutposts:getSelected()
        if row then self:openOutpost(row.id) end
    end

    function Window:close()
        local function doClose()
            self:setVisible(false)
            self:removeFromUIManager()
            if A.instance == self then A.instance = nil end
        end
        if self:isDirty() then
            confirm(tr("UI_ZRZ_OAdm_CloseConfirm", "Fechar sem salvar as alteracoes?"), doClose)
            return
        end
        doClose()
    end

    return Window
end

-- O ledger chega como resposta propria do servidor (fora do snapshot que todo
-- jogador recebe). Serve a janela nova e a classica.
local function onLedger(args)
    args = args or {}
    local rows = type(args.factions) == "table" and args.factions or {}
    local inst = A.instance
    if inst then
        inst.factionRows = rows
        inst.factionCanQuery = args.canQuery == true
        inst.factionGeneration = (tonumber(inst.factionGeneration) or 0) + 1
    end
    local classic = ZRZ_OutpostAdminPicker and ZRZ_OutpostAdminPicker.instance or nil
    if classic then
        classic.factionRows = rows
        classic.factionLedgerCanQuery = args.canQuery == true
        classic.factionLedgerGeneration = (tonumber(classic.factionLedgerGeneration) or 0) + 1
    end
end
A.onLedger = onLedger

do
    local C = client()
    if C and C.registerServerHandler then C.registerServerHandler("adminFactionLedger", onLedger) end
end

--- Abre a janela (ou o painel classico sem o kit).
function A.open(tab)
    send("requestAdminSnapshot", {})
    if not kitActive() then
        if ZRZ_OutpostAdminPicker and ZRZ_OutpostAdminPicker.open then ZRZ_OutpostAdminPicker.open() end
        return nil
    end
    local Win = defineWindow()
    local inst = A.instance
    if not inst then
        local core = getCore()
        local w = math.min(1120, core:getScreenWidth() - 40)
        local h = math.min(760, core:getScreenHeight() - 40)
        inst = Win:new(math.floor((core:getScreenWidth() - w) / 2), math.floor((core:getScreenHeight() - h) / 2), w, h)
        inst:initialise()
        inst:addToUIManager()
        -- fonte grande: cresce ate a lista de itens ter o minimo de linhas
        if inst.L and inst.L.needGrow and inst.L.needGrow > 0 then
            inst:setHeight(inst.height + inst.L.needGrow)
            inst:layout()
            inst:applyTab()
        end
        A.instance = inst
    end
    inst:setVisible(true)
    inst:bringToTop()
    if tab and tab ~= inst.tab then inst:requestTab(tab) end
    return inst
end

-- --------------------------------------------- botao no painel de admin do jogo

local originalCreate = ISAdminPanelUI.create
function ISAdminPanelUI:create()
    originalCreate(self)
    if self.zrzOutpostAdminButton then return end

    local anchorY = self.cancel:getY()
    self.zrzOutpostAdminButton = ISButton:new(self.cancel:getX(), anchorY, self.cancel:getWidth(), self.cancel:getHeight(),
        tr("UI_ZRZ_OAdm_AdminButton", "Admin Outposts"), self, ISAdminPanelUI.onOptionMouseDown)
    self.zrzOutpostAdminButton.internal = "ZRZ_OUTPOST_ADMIN"
    self.zrzOutpostAdminButton:initialise()
    self.zrzOutpostAdminButton:instantiate()
    self.zrzOutpostAdminButton.borderColor = self.buttonBorderColor
    self.zrzOutpostAdminButton.tooltip = tr("UI_ZRZ_OAdm_AdminButtonTip", "Abre o painel administrativo dos outposts do Refugio Z.")
    self:addChild(self.zrzOutpostAdminButton)

    self.cancel:setY(anchorY + self.zrzOutpostAdminButton:getHeight() + 12)
    self:setHeight(self.cancel:getBottom() + 12 + 1)
end

local originalUpdateButtons = ISAdminPanelUI.updateButtons
function ISAdminPanelUI:updateButtons()
    originalUpdateButtons(self)
    if self.zrzOutpostAdminButton then
        self.zrzOutpostAdminButton.enable = getPlayer() and getPlayer():getRole() and (
            getPlayer():getRole():hasCapability(Capability.CanSetupSafehouses) or
            getPlayer():getRole():hasCapability(Capability.CanSetupNonPVPZone)
        ) or false
    end
end

local originalMouseDown = ISAdminPanelUI.onOptionMouseDown
function ISAdminPanelUI:onOptionMouseDown(button, x, y)
    if button.internal == "ZRZ_OUTPOST_ADMIN" then
        A.open()
        self:updateButtons()
        return
    end
    return originalMouseDown(self, button, x, y)
end
