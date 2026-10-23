-- NPCZ, client: the interaction panel -- everything you do with an NPC
-- standing next to it, in one window instead of a context submenu. Which
-- window depends on who asks (the server answers it: inv.canTake):
--
--   * whoever is in charge of the NPC (staff, the one who hired them, an
--     owner mod's viewer -- the faction that owns the post) manages them:
--     health, food, water, trust, wallet; the quick actions; the standing
--     orders and a new name; both inventories side by side, moved one at a
--     time or a whole stack;
--   * anyone else pays a visit: who they are and how they seem, their main
--     service up front (a store: a consumer option marked npczFeatured,
--     NPCZ_21_Menu), a chat, a patch-up, what they are short of, and a
--     donation of food, water, bandages or rounds (NPCZ.Items.VISITOR_KINDS;
--     the server holds to the same list). What they carry is not shown, and
--     nothing is taken back.
--
-- The server moves the items (NPCZ_19_Inventory); this window only asks and
-- shows. It opens once the server has said who is asking, and closes by
-- itself when you walk off or the body goes away.

if isServer() and not isClient() then return end

require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextBox"

NPCZ = NPCZ or {}
NPCZ.Interact = NPCZ.Interact or {}

local X = NPCZ.Interact
local C = NPCZ.Client
local UI = NPCZ.RosterUI
local Roster = NPCZ.Roster
local Items = NPCZ.Items

-- ------------------------------------------------------------ constants

local PAD = 16
local GAP = 12
local SMALL_GAP = 4
local ADMIN_W = 800
local VISIT_W = 560

local FONT_TITLE = UIFont.Medium
local FONT_BODY = UIFont.Small
local FONT_META = UIFont.NewSmall
local FH_BODY = getTextManager():getFontHeight(FONT_BODY)
local FH_META = getTextManager():getFontHeight(FONT_META)
local FH_TITLE = getTextManager():getFontHeight(FONT_TITLE)

local function up4(n) return math.ceil(n / 4) * 4 end
local function textW(font, text) return getTextManager():MeasureStringX(font, text) end
local function buttonW(text) return up4(textW(FONT_BODY, text) + 24) end

local BTN_H = math.max(24, up4(FH_BODY + 8))
local FEATURE_H = math.max(36, up4(FH_TITLE + 16))
local ROW_H = math.max(32, up4(FH_BODY + FH_META + 8))
local ICON = 24
local BAR_H = 8
-- Admin, left: name, state, weapon line, wallet line. Right: four bars, pantry.
local ADMIN_HEADER_H = up4(math.max(
    PAD + FH_TITLE + 4 + FH_BODY + 4 + FH_META + 4 + FH_META + PAD,
    PAD + (FH_BODY + 4) * 4 + FH_META + 4 + PAD))
-- Visitor: name, where they work, how they seem.
local VISIT_HEADER_H = up4(PAD + FH_TITLE + 4 + FH_BODY + 4 + FH_BODY + PAD)
local ADMIN_LIST_H = ROW_H * 8
local VISIT_LIST_H = ROW_H * 5
local BANNER_H = up4(FH_BODY + 12)
-- The captions in front of the button rows ("Acoes", "Ordens", "Conversa").
local CAPTION_W = up4(math.max(textW(FONT_BODY, "Acoes"), textW(FONT_BODY, "Ordens"),
    textW(FONT_BODY, "Conversa")) + 12)

local COL = UI.COL

-- How long X.open waits for the server to say who is asking before it
-- opens the visitor window anyway.
local OPEN_WAIT_MS = 1500

-- ------------------------------------------------------------------ data

-- The last inventory the server sent, per NPC.
local inventories = {}

local function inventoryOf(id)
    return inventories[tostring(id)]
end

-- A name that is really an item type ("MarzGuns.AR15"): a mod item the
-- server could not name. The client asks the item scripts, and falls back
-- to the type without its module.
local function looksLikeType(text)
    text = tostring(text or "")
    return text == "" or (string.find(text, " ", 1, true) == nil and string.find(text, ".", 1, true) ~= nil)
end

local function itemName(fullType, given)
    if given ~= nil and not looksLikeType(given) then return tostring(given) end
    local name = Items.scriptInfo(fullType)
    if looksLikeType(name) then
        name = (string.gsub(string.gsub(tostring(fullType), "^.-%.", ""), "_", " "))
    end
    return name
end

-- The player's own items, one group per type: { key, name, count, ids,
-- weight, tex }. Only the main inventory, nothing in the hands or worn, and
-- only what the NPC takes from this player -- all it uses for whoever is in
-- charge, `kinds` (NPCZ.Items.VISITOR_KINDS) for anyone else.
local function playerGroups(playerObj, weaponType, kinds)
    local groups, order = {}, {}
    local inventory = NPCZ.invoke(playerObj, "getInventory")
    local items = inventory and NPCZ.invoke(inventory, "getItems")
    local count = items and (NPCZ.invoke(items, "size") or 0) or 0
    for index = 0, count - 1 do
        local item = NPCZ.invoke(items, "get", index)
        if item then
            local held = NPCZ.invoke(playerObj, "isEquipped", item) == true
                or NPCZ.invoke(playerObj, "isEquippedClothing", item) == true
            local kind = not held and Items.acceptance(item, weaponType) or nil
            if kind ~= nil and (kinds == nil or kinds[kind]) then
                local key = tostring(NPCZ.invoke(item, "getFullType") or "?")
                local group = groups[key]
                if group == nil then
                    group = {
                        key = key,
                        name = tostring(NPCZ.invoke(item, "getDisplayName") or key),
                        count = 0, ids = {}, weight = 0,
                        tex = NPCZ.invoke(item, "getTex"),
                    }
                    groups[key] = group
                    order[#order + 1] = group
                end
                group.count = group.count + 1
                group.ids[#group.ids + 1] = NPCZ.invoke(item, "getID")
                group.weight = group.weight + (NPCZ.invoke(item, "getActualWeight") or 0)
            end
        end
    end
    table.sort(order, function(a, b) return a.name < b.name end)
    return order
end

-- The NPC's items, one group per type: { key, name, count, idx, weight,
-- tex, note }. `idx` lists entry indices, one per item (an entry of 30
-- rounds appears 30 times), so "take one" and "take all" are the same call.
local function npcGroups(inv)
    local groups, order = {}, {}
    for _, entry in ipairs(inv and inv.items or {}) do
        -- The service weapon is its own row: it can be equipped, never taken.
        local key = tostring(entry.t) .. (entry.iss and "#servico" or "")
        local group = groups[key]
        if group == nil then
            local _, tex = Items.scriptInfo(entry.t)
            group = {
                key = key, t = entry.t, name = itemName(entry.t, entry.nm), count = 0, idx = {}, weight = 0,
                tex = tex, worn = 0, water = 0, kind = entry.k, iss = entry.iss == true,
            }
            groups[key] = group
            order[#order + 1] = group
        end
        local n = tonumber(entry.n) or 1
        group.count = group.count + n
        group.weight = group.weight + (tonumber(entry.w) or 0) * n
        for _ = 1, math.min(n, 300) do group.idx[#group.idx + 1] = entry.i end
        if entry.c then group.worn = group.worn + n end
        if entry.wu then group.water = group.water + n end
    end
    for _, group in ipairs(order) do
        local notes = {}
        if group.iss then notes[#notes + 1] = "arma de servico" end
        if inv and inv.melee and group.t == inv.melee and group.kind == "melee" then
            notes[#notes + 1] = inv.held == inv.melee and "EM USO (sem municao)" or "usa se faltar municao"
        end
        if group.worn > 0 then notes[#notes + 1] = group.worn .. " desgastado(s)" end
        if group.water > 0 then notes[#notes + 1] = group.water .. " com agua" end
        group.note = table.concat(notes, ", ")
    end
    table.sort(order, function(a, b) return a.name < b.name end)
    -- The gun in their hand, first: shown, not taken (Equipar swaps it).
    local gun = inv and inv.gun
    if type(gun) == "table" and gun.t then
        local _, tex = Items.scriptInfo(gun.t)
        local notes = { inv.held == gun.t and "na mao" or "sem municao" }
        if gun.iss then notes[#notes + 1] = "arma de servico" end
        if gun.c then notes[#notes + 1] = "desgastada" end
        table.insert(order, 1, {
            key = "$gun", t = gun.t, name = "Em uso: " .. itemName(gun.t, gun.nm), count = 1,
            idx = {}, weight = 0, tex = tex, equipped = true, note = table.concat(notes, ", "),
        })
    end
    -- The wallet, first, when there is a wage and cash in it: taken back as
    -- bills (one = $1) or all of it.
    local wallet = math.floor(tonumber(inv and inv.wallet) or 0)
    if (tonumber(inv and inv.wage) or 0) > 0 and wallet > 0 then
        local _, tex = Items.scriptInfo("Base.Money")
        table.insert(order, 1, {
            key = "$wallet", name = "Dinheiro na carteira", count = wallet, money = true,
            idx = {}, weight = 0, tex = tex,
            note = string.format("paga %.1f dia(s)", wallet / inv.wage),
        })
    end
    return order
end

-- The rounds this NPC's weapon takes, as the player reads them.
local function ammoWhat(weapon)
    local roundName, boxName = Roster.ammoNames(weapon)
    if roundName == nil then return nil end
    return boxName and (roundName .. " / " .. boxName) or roundName
end

-- ---------------------------------------------------------------- lists

local function drawItemRow(list, y, item, alt)
    local group = item.item
    local w, h = list:getWidth(), list.itemheight
    if list.items[list.selected] == item then
        list:drawRect(0, y, w, h, 0.3, COL.accent.r, COL.accent.g, COL.accent.b)
    elseif alt then
        list:drawRect(0, y, w, h, 0.15, 0.3, 0.3, 0.3)
    end
    list:drawRect(0, y + h - 1, w, 1, 0.4, COL.border.r, COL.border.g, COL.border.b)

    local x = 8
    if group.tex then
        list:drawTextureScaledAspect(group.tex, x, y + math.floor((h - ICON) / 2), ICON, ICON, 1, 1, 1, 1)
    end
    x = x + ICON + 8
    local countText = "x" .. tostring(group.count)
    local countW = textW(FONT_BODY, countText)
    local nameW = w - x - countW - 16
    list:drawText(UI.truncate(group.name, nameW, FONT_BODY), x, y + 4,
        COL.text.r, COL.text.g, COL.text.b, 1, FONT_BODY)
    -- No weight for cash, nor for what the server could not weigh.
    local meta = (group.money or (tonumber(group.weight) or 0) <= 0) and "" or string.format("%.2f kg", group.weight)
    if group.note and group.note ~= "" then meta = (meta ~= "" and (meta .. "  ") or "") .. group.note end
    list:drawText(UI.truncate(meta, nameW, FONT_META), x, y + 4 + FH_BODY,
        COL.label.r, COL.label.g, COL.label.b, 1, FONT_META)
    list:drawTextRight(countText, w - 8, y + math.floor((h - FH_BODY) / 2),
        COL.text.r, COL.text.g, COL.text.b, 1, FONT_BODY)
    return y + h
end

-- An empty list says why it is empty (`emptyText`) instead of staying blank.
local function renderList(list)
    ISScrollingListBox.render(list)
    if #list.items == 0 and list.emptyText then
        local text = UI.truncate(list.emptyText, list:getWidth() - PAD * 2, FONT_BODY)
        list:drawTextCentre(text, list:getWidth() / 2, math.floor(list:getHeight() / 2 - FH_BODY / 2),
            COL.dim.r, COL.dim.g, COL.dim.b, 1, FONT_BODY)
    end
end

local function makeList(x, y, w, h, emptyText)
    local list = ISScrollingListBox:new(x, y, w, h)
    list:initialise()
    list:instantiate()
    list.itemheight = ROW_H
    list.font = FONT_BODY
    list.drawBorder = true
    list.doDrawItem = drawItemRow
    list.emptyText = emptyText
    list.render = renderList
    return list
end

-- Refill a list keeping the selected group selected.
local function fill(list, groups)
    local selectedKey = list.items[list.selected] and list.items[list.selected].item.key
    list:clear()
    local keep = nil
    for _, group in ipairs(groups) do
        list:addItem(group.name, group)
        if group.key == selectedKey then keep = #list.items end
    end
    list.selected = keep or (#list.items > 0 and 1 or 0)
end

local function selectedGroup(list)
    local item = list.items[list.selected]
    return item and item.item or nil
end

-- The accent look, for the NPC's main service.
local function styleFeatured(b)
    local a = COL.accent
    b.backgroundColor = { r = a.r * 0.45, g = a.g * 0.45, b = a.b * 0.45, a = 0.9 }
    b.backgroundColorMouseOver = { r = a.r * 0.7, g = a.g * 0.7, b = a.b * 0.7, a = 1 }
    b.borderColor = { r = a.r, g = a.g, b = a.b, a = 1 }
end

-- --------------------------------------------------------------- window

NPCZ_InteractWindow = ISCollapsableWindow:derive("NPCZ_InteractWindow")

-- mode: "admin" (whoever is in charge of them) or "visitor" (anyone else).
function NPCZ_InteractWindow:new(x, y, playerObj, npc, mode)
    local admin = mode == "admin"
    local o = ISCollapsableWindow:new(x, y, admin and ADMIN_W or VISIT_W, 100)
    setmetatable(o, self)
    self.__index = self
    o.playerObj = playerObj
    o.npc = npc
    o.id = npc.stamp.id
    o.mode = admin and "admin" or "visitor"
    o.title = tostring(npc.stamp.name or "NPC")
    o.resizable = false
    o.shownRev = -1
    o.playerAt = -1e12
    o.viewAt = -1e12
    o.actions = { complex = false }
    o.actionButtons = {}
    local top = o:titleBarHeight() + PAD
    if admin then
        o.height = top + ADMIN_HEADER_H + GAP + BANNER_H + GAP + (BTN_H + GAP) * 2
            + FH_BODY + SMALL_GAP + ADMIN_LIST_H + GAP + BTN_H + PAD
    else
        -- The big button only when they have a main service to offer.
        o.hasFeature = false
        for _, option in ipairs(NPCZ.Menu.actionsFor(playerObj, npc)) do
            if option.featured then o.hasFeature = true end
        end
        o.height = top + VISIT_HEADER_H + GAP
            + (o.hasFeature and (FEATURE_H + SMALL_GAP + FH_META + GAP) or 0)
            + BTN_H + GAP + BANNER_H + GAP
            + FH_BODY + SMALL_GAP + VISIT_LIST_H + GAP + BTN_H + PAD
    end
    return o
end

local function addButton(parent, x, y, w, h, text, onClick)
    local b = ISButton:new(x, y, w, h, text, parent, onClick)
    b:initialise()
    b:instantiate()
    parent:addChild(b)
    return b
end

function NPCZ_InteractWindow:createChildren()
    ISCollapsableWindow.createChildren(self)
    if self.mode == "admin" then self:createAdmin() else self:createVisitor() end
    self:refreshPlayer(true)
    self:askInventory()
end

-- Management: header, banner, actions, orders, both inventories.
function NPCZ_InteractWindow:createAdmin()
    local y = self:titleBarHeight() + PAD
    self.headerY = y
    y = y + ADMIN_HEADER_H + GAP
    self.bannerY = y
    y = y + BANNER_H + GAP

    -- Quick actions: ours first, then whatever consumer mods add.
    self.actionsY = y
    self:buildActions()
    y = y + BTN_H + GAP

    -- Standing orders, one button each; a click moves to the next choice.
    self.ordersY = y
    self:buildOrders()
    y = y + BTN_H + GAP

    -- The two inventories.
    local colW = math.floor((self.width - PAD * 2 - GAP) / 2)
    self.colW = colW
    self.listsTitleY = y
    y = y + FH_BODY + SMALL_GAP
    self.mine = makeList(PAD, y, colW, ADMIN_LIST_H,
        "Nada que ele aceite: comida, agua, bandagem, armas ou a municao dele.")
    self:addChild(self.mine)
    self.theirs = makeList(PAD + colW + GAP, y, colW, ADMIN_LIST_H, "Inventario vazio.")
    self:addChild(self.theirs)
    y = y + ADMIN_LIST_H + GAP

    local half = math.floor((colW - SMALL_GAP) / 2)
    self.putOne = addButton(self, PAD, y, half, BTN_H, "Guardar 1", NPCZ_InteractWindow.onPutOne)
    self.putAll = addButton(self, PAD + half + SMALL_GAP, y, colW - half - SMALL_GAP, BTN_H, "Guardar todos",
        NPCZ_InteractWindow.onPutAll)
    local rightX = PAD + colW + GAP
    local third = math.floor((colW - SMALL_GAP * 2) / 3)
    self.takeOne = addButton(self, rightX, y, third, BTN_H, "Retirar 1", NPCZ_InteractWindow.onTakeOne)
    self.takeAll = addButton(self, rightX + third + SMALL_GAP, y, third, BTN_H, "Retirar todos",
        NPCZ_InteractWindow.onTakeAll)
    self.equip = addButton(self, rightX + (third + SMALL_GAP) * 2, y, colW - (third + SMALL_GAP) * 2, BTN_H,
        "Equipar", NPCZ_InteractWindow.onEquip)
end

-- A visit: header, their main service, a chat, what they need, a donation.
function NPCZ_InteractWindow:createVisitor()
    local y = self:titleBarHeight() + PAD
    self.headerY = y
    y = y + VISIT_HEADER_H + GAP
    if self.hasFeature then
        self.featureY = y
        y = y + FEATURE_H + SMALL_GAP + FH_META + GAP
    end
    self.actionsY = y
    self:buildActions()
    y = y + BTN_H + GAP
    self.bannerY = y
    y = y + BANNER_H + GAP

    local w = self.width - PAD * 2
    self.listsTitleY = y
    y = y + FH_BODY + SMALL_GAP
    self.mine = makeList(PAD, y, w, VISIT_LIST_H, "Voce nao tem nada que ele aceite.")
    self:addChild(self.mine)
    y = y + VISIT_LIST_H + GAP

    local half = math.floor((w - SMALL_GAP) / 2)
    self.putOne = addButton(self, PAD, y, half, BTN_H, "Doar 1", NPCZ_InteractWindow.onPutOne)
    self.putAll = addButton(self, PAD + half + SMALL_GAP, y, w - half - SMALL_GAP, BTN_H, "Doar todos",
        NPCZ_InteractWindow.onPutAll)
    self.putOne.tooltip = "Da um item da linha escolhida para " .. tostring(self.title) .. "."
    self.putAll.tooltip = "Da todos os itens da linha escolhida para " .. tostring(self.title) .. "."
end

-- The action row (and, for a visitor, the big button above it). Rebuilt
-- when it opens and every few seconds: consumer options can depend on state
-- the server sends later.
function NPCZ_InteractWindow:buildActions()
    for _, b in ipairs(self.actionButtons) do self:removeChild(b) end
    self.actionButtons = {}
    local visitor = self.mode == "visitor"

    local specs = {}
    if visitor then
        specs[#specs + 1] = { name = "Conversar", run = function()
            C.send("chat", { id = self.id })
        end, tooltip = "Puxar conversa com " .. tostring(self.title) .. "." }
    end
    specs[#specs + 1] = { name = "Entregar comida e agua", run = function()
        NPCZ.Menu.deliver(self.playerObj, self.npc)
    end, tooltip = "Converte a comida e a agua do seu inventario em suprimentos da despensa." }
    local summary = C.get(self.id)
    local health = summary and tonumber(summary.hp) or 100
    if health < 85 then
        local has = NPCZ.Menu.hasBandage(self.playerObj)
        specs[#specs + 1] = {
            name = "Tratar ferimentos", enabled = has,
            tooltip = has and "Usa uma bandagem." or "Voce precisa de uma bandagem.",
            run = function() NPCZ.Menu.patch(self.playerObj, self.npc) end,
        }
    end

    -- Consumer options: the main service first. A visitor's goes in the big
    -- button, when the window has room for one.
    self.actions = NPCZ.Menu.actionsFor(self.playerObj, self.npc)
    local featured, rest = {}, {}
    for _, option in ipairs(self.actions) do
        if option.featured then featured[#featured + 1] = option else rest[#rest + 1] = option end
    end
    self.featureHint = nil
    if visitor and self.featureY and featured[1] then
        local option = table.remove(featured, 1)
        local b = self:actionButton(option, PAD, self.featureY, self.width - PAD * 2, FEATURE_H)
        b.font = FONT_TITLE
        self.featureHint = option.hint or option.tooltip
    end
    local ordered = {}
    for _, option in ipairs(featured) do ordered[#ordered + 1] = option end
    for _, option in ipairs(specs) do ordered[#ordered + 1] = option end
    for _, option in ipairs(rest) do ordered[#ordered + 1] = option end
    if self.actions.complex then
        ordered[#ordered + 1] = { name = "Mais...", run = function() NPCZ.Menu.popup(self.playerObj, self.npc) end }
    end

    local x = PAD + CAPTION_W
    local limit = self.width - PAD
    local moreW = buttonW("Mais...")
    for index, spec in ipairs(ordered) do
        local w = buttonW(spec.name)
        -- This one fits, and so does a "Mais..." after it when more follow.
        local fits = x + w <= limit and (index == #ordered or x + w + SMALL_GAP + moreW <= limit)
        if not fits then
            -- No room left on the row: the rest go in the pop-up.
            self:actionButton({ name = "Mais...", run = function() NPCZ.Menu.popup(self.playerObj, self.npc) end },
                x, self.actionsY, math.min(moreW, limit - x), BTN_H)
            break
        end
        self:actionButton(spec, x, self.actionsY, w, BTN_H)
        x = x + w + SMALL_GAP
    end
    self.actionsAt = NPCZ.msNow()
end

function NPCZ_InteractWindow:actionButton(spec, x, y, w, h)
    local b = addButton(self, x, y, w, h, spec.name, function()
        local ok, err = pcall(spec.run)
        if not ok then NPCZ.err("interact", err) end
        self.viewAt = -1e12      -- ask for fresh numbers after an action
    end)
    if spec.enabled == false then b:setEnable(false) end
    b.tooltip = spec.tooltip
    if spec.featured then styleFeatured(b) end
    self.actionButtons[#self.actionButtons + 1] = b
    return b
end

-- The order buttons. Their labels follow the NPC's summary; clicking asks
-- the server, which answers with a sync (and a toast).
local ORDER_CYCLE = {
    move = { "patrol", "hold" },
    fire = { "defend", "never" },
    zombies = { "auto", true, false },
}

local ORDER_TIPS = {
    move = "Patrulhar a area do posto, ou ficar parado nele.",
    fire = "Atirar em quem atacar primeiro, ou nunca atirar em pessoas.",
    zombies = "Atirar em zumbis ao alcance, ignorar, ou o padrao do posto.",
}

local function orderLabel(key, value, row)
    if key == "move" then
        return value == "hold" and "Mover: parado" or "Mover: patrulha"
    elseif key == "fire" then
        return value == "never" and "Pessoas: nunca atira" or "Pessoas: so revida"
    end
    if value == true then return "Zumbis: ataca" end
    if value == false then return "Zumbis: ignora" end
    local auto = NPCZ.shootsWalkers({ defend = row and row.defend })
    return "Zumbis: padrao (" .. (auto and "ataca" or "ignora") .. ")"
end

local function currentOrder(row, key)
    local order = type(row and row.order) == "table" and row.order or {}
    if key == "zombies" then
        if order.zombies == true or order.zombies == false then return order.zombies end
        return "auto"
    end
    return order[key] or ORDER_CYCLE[key][1]
end

function NPCZ_InteractWindow:buildOrders()
    self.orderButtons = {}
    local keys = { "move", "fire", "zombies" }
    -- The rename button closes the row, the orders share the rest.
    local renameW = buttonW("Renomear")
    local x0 = PAD + CAPTION_W
    local colW = math.floor((self.width - PAD - x0 - renameW - SMALL_GAP * #keys) / #keys)
    self.renameButton = addButton(self, self.width - PAD - renameW, self.ordersY, renameW, BTN_H, "Renomear",
        NPCZ_InteractWindow.onRename)
    for index, key in ipairs(keys) do
        local b = addButton(self, x0 + (index - 1) * (colW + SMALL_GAP), self.ordersY, colW, BTN_H, "", function()
            self:nextOrder(key)
        end)
        b.orderKey = key
        self.orderButtons[#self.orderButtons + 1] = b
    end
end

function NPCZ_InteractWindow:nextOrder(key)
    local row = C.get(self.id)
    local cycle = ORDER_CYCLE[key]
    local now = currentOrder(row, key)
    local nextValue = cycle[1]
    for index = 1, #cycle do
        if cycle[index] == now then nextValue = cycle[index % #cycle + 1] break end
    end
    C.send("order", { id = self.id, key = key, value = nextValue })
end

function NPCZ_InteractWindow:paintOrders()
    local row = C.get(self.id)
    for _, b in ipairs(self.orderButtons or {}) do
        b:setTitle(UI.truncate(orderLabel(b.orderKey, currentOrder(row, b.orderKey), row), b.width - 12, FONT_BODY))
        b.tooltip = ORDER_TIPS[b.orderKey] .. " Clique para trocar."
    end
    if self.renameButton then self.renameButton.tooltip = "Dar outro nome a este NPC." end
end

-- Asks for the new name; the server checks who may and cleans it
-- (NPCZ.Appearance.cleanName), and the title follows the next sync.
function NPCZ_InteractWindow:onRename()
    local id = self.id
    local w, h = 320, 160
    local modal = ISTextBox:new(self:getX() + (self.width - w) / 2, self:getY() + (self.height - h) / 2, w, h,
        "Novo nome para " .. tostring(self.title) .. ":", tostring(self.title or ""), nil,
        function(_, button)
            if button == nil or button.internal ~= "OK" then return end
            local entry = button.parent and button.parent.entry
            local name = NPCZ.trim(entry and entry:getText() or "", 60)
            if name ~= "" then C.send("rename", { id = id, name = name }) end
        end, 0)
    modal:initialise()
    modal:addToUIManager()
    modal:setAlwaysOnTop(true)
    if modal.entry and modal.entry.setMaxTextLength then
        pcall(modal.entry.setMaxTextLength, modal.entry, NPCZ.Appearance.NAME_MAX)
    end
end

function NPCZ_InteractWindow:askInventory()
    self.viewAt = NPCZ.msNow()
    C.send("invView", { id = self.id })
end

function NPCZ_InteractWindow:refreshPlayer(force)
    local now = NPCZ.msNow()
    if not force and now - self.playerAt < 750 and now >= self.playerAt then return end
    self.playerAt = now
    local kinds = self.mode == "visitor" and Items.VISITOR_KINDS or nil
    fill(self.mine, playerGroups(self.playerObj, self:weapon(), kinds))
end

function NPCZ_InteractWindow:weapon()
    local summary = C.get(self.id)
    return (summary and summary.weapon) or (self.npc.stamp and self.npc.stamp.weapon)
end

-- The admin banner: level (0 fine, 1 low, 2 out) and its text. Always says
-- what can be handed over, because that is all the left list will ever show.
function NPCZ_InteractWindow:adminBanner()
    local inv = inventoryOf(self.id)
    local weapon = self:weapon()
    local ammo = ammoWhat(weapon)
    local wage = tonumber(inv and inv.wage) or 0
    local accepts = "Aceita: comida, agua, bandagem, armas" .. (ammo and (", " .. ammo) or "")
        .. (wage > 0 and " e dinheiro vivo" or "") .. "."
    -- Unpaid comes first: it is the one that makes them leave soonest.
    local summary = C.get(self.id)
    if summary and summary.unpaid then
        local leaves = summary.forecast and summary.forecast.leavesInHours
        return 2, "SEM PAGAMENTO - entregue dinheiro vivo ($" .. wage .. "/dia)"
            .. (leaves and (", vai embora em " .. Roster.hoursText(leaves)) or "") .. ". " .. accepts
    end
    if inv == nil or not inv.usesAmmo or ammo == nil then
        if summary and Roster.walletWarning(summary) == 1 then
            return 1, "Carteira acabando: " .. select(2, Roster.walletWarning(summary)) .. ". " .. accepts
        end
        return 0, accepts
    end
    local level = Roster.ammoWarning({ rounds = inv.rounds, weapon = weapon })
    if level >= 2 then
        return 2, "SEM MUNICAO - falta " .. ammo .. ". " .. accepts
    elseif level == 1 then
        return 1, "Pouca municao (" .. tostring(inv.rounds) .. ") - falta " .. ammo .. ". " .. accepts
    end
    if summary and Roster.walletWarning(summary) == 1 then
        return 1, "Carteira acabando: " .. select(2, Roster.walletWarning(summary)) .. ". " .. accepts
    end
    return 0, accepts
end

-- The visitor banner: what they are short of, as a hint of what to give;
-- nothing short, what a visitor may give.
function NPCZ_InteractWindow:visitorBanner()
    local summary = C.get(self.id) or {}
    local inv = inventoryOf(self.id)
    local ammo = ammoWhat(self:weapon())
    local needs = {}
    if summary.state == NPCZ.STATE.STARVING or summary.state == NPCZ.STATE.HUNGRY then
        needs[#needs + 1] = "comida"
    end
    if (tonumber(summary.hp) or 100) < 85 then needs[#needs + 1] = "bandagem" end
    local out = inv and inv.usesAmmo and ammo
        and Roster.ammoWarning({ rounds = inv.rounds, weapon = self:weapon() }) >= 1
    if out then needs[#needs + 1] = ammo end
    if #needs > 0 then
        return 1, "Esta precisando de: " .. table.concat(needs, ", ") .. "."
    end
    return 0, "Aceita doacoes de comida, agua, bandagem" .. (ammo and (" e " .. ammo) or "") .. "."
end

-- How they seem, to someone passing by: the text and its colour.
local function moodOf(summary, inv)
    local hp = tonumber(summary.hp) or 100
    if summary.state == NPCZ.STATE.STARVING then return "Esta faminto, mal para de pe.", COL.bad end
    if hp < 25 then return "Esta muito ferido.", COL.bad end
    if hp < 50 then return "Esta ferido.", COL.warn end
    if summary.state == NPCZ.STATE.HUNGRY then return "Parece estar com fome.", COL.warn end
    if inv and inv.usesAmmo and inv.ammo and (tonumber(inv.rounds) or 0) <= 0 then
        return "Reclama que esta sem municao.", COL.warn
    end
    if summary.unpaid then return "Resmunga sobre o pagamento atrasado.", COL.warn end
    return "Parece tranquilo.", COL.good
end

-- ------------------------------------------------------------- transfers

function NPCZ_InteractWindow:put(all)
    local group = selectedGroup(self.mine)
    if group == nil then return end
    local ids = {}
    for index = 1, all and #group.ids or 1 do ids[#ids + 1] = group.ids[index] end
    C.send("invPut", { id = self.id, ids = ids })
    self.playerAt = NPCZ.msNow() - 500     -- look at the inventory again soon
end

function NPCZ_InteractWindow:take(all)
    local group = selectedGroup(self.theirs)
    local inv = inventoryOf(self.id)
    if group == nil or inv == nil then return end
    if group.money then
        C.send("invTake", { id = self.id, money = all and group.count or 1 })
        self.playerAt = NPCZ.msNow() - 500
        return
    end
    local idx = {}
    for index = 1, all and #group.idx or 1 do idx[#idx + 1] = group.idx[index] end
    C.send("invTake", { id = self.id, rev = inv.rev, idx = idx })
    self.playerAt = NPCZ.msNow() - 500
end

function NPCZ_InteractWindow:onPutOne() self:put(false) end
function NPCZ_InteractWindow:onPutAll() self:put(true) end
function NPCZ_InteractWindow:onTakeOne() self:take(false) end
function NPCZ_InteractWindow:onTakeAll() self:take(true) end

-- A gun from their bag into their hand, or the melee weapon they fall back
-- on. The server swaps and answers with the new inventory.
function NPCZ_InteractWindow:onEquip()
    local group = selectedGroup(self.theirs)
    local inv = inventoryOf(self.id)
    if group == nil or inv == nil or group.idx[1] == nil then return end
    C.send("invEquip", { id = self.id, rev = inv.rev, idx = group.idx[1] })
end

-- Why "Equipar" cannot run on this row, or nil when it can.
local function equipWhy(group, inv)
    if group == nil then return "Selecione uma arma." end
    if group.equipped then return "Ja esta na mao." end
    if group.kind ~= "gun" and group.kind ~= "melee" then return "Nao e uma arma." end
    if group.kind == "melee" and inv.melee == group.t then return "Ja e a arma corpo a corpo dele." end
    return nil
end

-- --------------------------------------------------------------- update

-- Still standing next to them?
function NPCZ_InteractWindow:inReach()
    local entry = C.bodyById(self.id)
    if entry == nil then return false end
    self.npc.zed, self.npc.stamp = entry.zed, entry.stamp
    local px, py = NPCZ.invoke(self.playerObj, "getX"), NPCZ.invoke(self.playerObj, "getY")
    local bx, by = NPCZ.invoke(entry.zed, "getX"), NPCZ.invoke(entry.zed, "getY")
    if px == nil or bx == nil then return false end
    local range = NPCZ.sandboxNumber("InteractRange", 1, 20, NPCZ.INTERACT_RANGE) + 2
    return NPCZ.distance2(px, py, bx, by) <= range * range
end

function NPCZ_InteractWindow:update()
    ISCollapsableWindow.update(self)
    local now = NPCZ.msNow()
    if now - (self.reachAt or 0) >= 500 or now < (self.reachAt or 0) then
        self.reachAt = now
        if not self:inReach() then
            C.receive("toast", { text = "Voce se afastou de " .. tostring(self.title) .. ".", r = 220, g = 220, b = 220 })
            self:close()
            return
        end
    end
    -- Who is in charge changed (a post changed hands): the other window.
    local inv = inventoryOf(self.id)
    if inv and (inv.canTake == true) ~= (self.mode == "admin") then
        local playerObj, npc = self.playerObj, self.npc
        self:close()
        X.openAs(playerObj, npc, inv.canTake == true and "admin" or "visitor")
        return
    end
    -- A new name arrives with the sync.
    local synced = C.get(self.id)
    if synced and synced.name and synced.name ~= self.title then self.title = tostring(synced.name) end
    if now - self.viewAt >= 5000 or now < self.viewAt then self:askInventory() end
    if now - (self.actionsAt or 0) >= 5000 or now < (self.actionsAt or 0) then self:buildActions() end
    self:refreshPlayer(false)

    local canPut = selectedGroup(self.mine) ~= nil
    self.putOne:setEnable(canPut)
    self.putAll:setEnable(canPut)
    if self.mode ~= "admin" then return end

    if inv and inv.rev ~= self.shownRev then
        self.shownRev = inv.rev
        fill(self.theirs, npcGroups(inv))
    end
    local group = selectedGroup(self.theirs)
    local why = nil
    if group and group.equipped then why = "A arma na mao nao sai: use Equipar para trocar." end
    if why == nil and group and group.iss then why = "Arma de servico: fica com ele." end
    local takeOk = group ~= nil and not group.equipped and not group.iss
    self.takeOne:setEnable(takeOk)
    self.takeAll:setEnable(takeOk)
    self.takeOne.tooltip, self.takeAll.tooltip = why, why
    local equipNo = inv and equipWhy(group, inv) or "Carregando..."
    self.equip:setEnable(equipNo == nil)
    self.equip.tooltip = equipNo or (group and group.kind == "melee"
        and "Ele usa esta arma quando a municao acabar." or "Ele passa a usar esta arma; a atual vai para o inventario.")
    self:paintOrders()
end

-- ---------------------------------------------------------------- render

-- A caption in front of a button row, centred on it.
function NPCZ_InteractWindow:caption(text, rowY)
    self:drawText(text, PAD, rowY + math.floor((BTN_H - FH_BODY) / 2), COL.label.r, COL.label.g, COL.label.b, 1,
        FONT_BODY)
end

function NPCZ_InteractWindow:banner(level, text)
    local x, w = PAD, self.width - PAD * 2
    local tone = level >= 2 and COL.bad or (level == 1 and COL.warn or COL.border)
    self:drawRect(x, self.bannerY, w, BANNER_H, level > 0 and 0.35 or 0.25, tone.r, tone.g, tone.b)
    self:drawRectBorder(x, self.bannerY, w, BANNER_H, 1, tone.r, tone.g, tone.b)
    local textColor = level >= 2 and COL.text or (level == 1 and COL.warn or COL.label)
    self:drawText(UI.truncate(text, w - PAD * 2, FONT_BODY), x + PAD,
        self.bannerY + math.floor((BANNER_H - FH_BODY) / 2), textColor.r, textColor.g, textColor.b, 1, FONT_BODY)
end

function NPCZ_InteractWindow:render()
    ISCollapsableWindow.render(self)
    if self.mode == "admin" then self:renderAdmin() else self:renderVisitor() end
end

function NPCZ_InteractWindow:renderVisitor()
    local summary = C.get(self.id) or {}
    local inv = inventoryOf(self.id)
    local x, y, w = PAD, self.headerY, self.width - PAD * 2

    -- Who they are, where they work, how they seem.
    self:drawRect(x, y, w, VISIT_HEADER_H, 0.4, 0, 0, 0)
    self:drawRectBorder(x, y, w, VISIT_HEADER_H, 1, COL.border.r, COL.border.g, COL.border.b)
    local tx, ty = x + PAD, y + PAD
    self:drawText(UI.truncate(self.title, w - PAD * 2, FONT_TITLE), tx, ty, COL.text.r, COL.text.g, COL.text.b, 1,
        FONT_TITLE)
    ty = ty + FH_TITLE + 4
    local label = tostring(summary.label or "")
    self:drawText(UI.truncate(label ~= "" and label or "Sobrevivente", w - PAD * 2, FONT_BODY), tx, ty,
        COL.label.r, COL.label.g, COL.label.b, 1, FONT_BODY)
    ty = ty + FH_BODY + 4
    local mood, moodCol = moodOf(summary, inv)
    self:drawText(UI.truncate(mood, w - PAD * 2, FONT_BODY), tx, ty, moodCol.r, moodCol.g, moodCol.b, 1, FONT_BODY)

    -- Their main service: the big button, and one line on what it is.
    if self.featureY then
        local hint = self.featureHint or "O servico que ele oferece."
        self:drawText(UI.truncate(hint, w, FONT_META), x, self.featureY + FEATURE_H + SMALL_GAP,
            COL.label.r, COL.label.g, COL.label.b, 1, FONT_META)
    end

    self:caption("Conversa", self.actionsY)
    self:banner(self:visitorBanner())

    -- The donation list.
    local ly = self.listsTitleY
    self:drawText(UI.truncate("Doar para " .. self.title, math.floor(w * 0.5), FONT_BODY), x, ly,
        COL.text.r, COL.text.g, COL.text.b, 1, FONT_BODY)
    self:drawTextRight("comida, agua, bandagem e municao dele", x + w, ly + FH_BODY - FH_META,
        COL.label.r, COL.label.g, COL.label.b, 1, FONT_META)
end

function NPCZ_InteractWindow:renderAdmin()
    local summary = C.get(self.id) or {}
    local inv = inventoryOf(self.id)
    local x, y, w = PAD, self.headerY, self.width - PAD * 2

    -- Header strip: who, how, what they carry.
    self:drawRect(x, y, w, ADMIN_HEADER_H, 0.4, 0, 0, 0)
    self:drawRectBorder(x, y, w, ADMIN_HEADER_H, 1, COL.border.r, COL.border.g, COL.border.b)

    local leftW = math.floor(w * 0.45)
    local tx, ty = x + PAD, y + PAD
    local badge = summary.veteran and "  Veterano" or ""
    local badgeW = badge ~= "" and textW(FONT_BODY, badge) or 0
    local nameText = UI.truncate(self.title, leftW - PAD - badgeW, FONT_TITLE)
    self:drawText(nameText, tx, ty, COL.text.r, COL.text.g, COL.text.b, 1, FONT_TITLE)
    if badge ~= "" then
        local vc = Roster.VETERAN_COL
        self:drawText(badge, tx + textW(FONT_TITLE, nameText), ty + FH_TITLE - FH_BODY, vc.r, vc.g, vc.b, 1, FONT_BODY)
    end
    ty = ty + FH_TITLE + 4
    local urgency = UI.URGENCY_COL[Roster.urgency(summary)] or COL.good
    local stateText = Roster.stateText(summary)
    self:drawText(stateText, tx, ty, urgency.r, urgency.g, urgency.b, 1, FONT_BODY)
    local kills = math.floor(tonumber(summary.kills) or 0)
    self:drawText(UI.truncate("  |  zumbis mortos: " .. kills, leftW - PAD - textW(FONT_BODY, stateText), FONT_BODY),
        tx + textW(FONT_BODY, stateText), ty, COL.label.r, COL.label.g, COL.label.b, 1, FONT_BODY)
    ty = ty + FH_BODY + 4
    local weapon = summary.weapon and itemName(summary.weapon) or "-"
    local ammoText = weapon
    local roundName = Roster.ammoNames(summary.weapon)
    if inv and roundName then
        if inv.usesAmmo then
            ammoText = weapon .. "  |  " .. roundName .. ": " .. tostring(inv.rounds or 0)
        else
            ammoText = weapon .. "  |  " .. roundName .. " (infinita)"
        end
    end
    local ammoColor = (inv and inv.usesAmmo and inv.ammo and (inv.rounds or 0) <= 0) and COL.bad or COL.label
    local where = tostring(summary.label or "")
    self:drawText(UI.truncate((where ~= "" and (where .. "  |  ") or "") .. ammoText, leftW - PAD, FONT_META),
        tx, ty, ammoColor.r, ammoColor.g, ammoColor.b, 1, FONT_META)
    ty = ty + FH_META + 4
    local walletLevel, walletText = Roster.walletWarning(summary)
    if walletText then
        local c = walletLevel >= 2 and COL.bad or (walletLevel == 1 and COL.warn or COL.label)
        self:drawText(UI.truncate("Carteira: " .. walletText, leftW - PAD, FONT_META), tx, ty, c.r, c.g, c.b, 1, FONT_META)
    end

    -- Right half: the four bars and the pantry.
    local bx = x + leftW + GAP
    local labelW = up4(math.max(textW(FONT_BODY, "Comida"), textW(FONT_BODY, "Agua"), textW(FONT_BODY, "Vida"),
        textW(FONT_BODY, "Confianca")) + 8)
    local pctW = up4(textW(FONT_BODY, "100%") + 8)
    local barW = x + w - PAD - bx - labelW - pctW
    local by = y + PAD
    local lineH = math.floor((ADMIN_HEADER_H - PAD * 2 - FH_META - 4) / 4)
    local function bar(label, value, c, marks)
        self:drawText(label, bx, by, COL.label.r, COL.label.g, COL.label.b, 1, FONT_BODY)
        UI.drawBar(self, bx + labelW, by + math.floor((FH_BODY - BAR_H) / 2), barW, BAR_H, value, c, marks)
        self:drawTextRight(tostring(math.floor(tonumber(value) or 0)) .. "%", x + w - PAD, by,
            COL.text.r, COL.text.g, COL.text.b, 1, FONT_BODY)
        by = by + lineH
    end
    bar("Vida", summary.hp, UI.hpColor(summary.hp))
    bar("Comida", summary.food, UI.needColor(summary.food), UI.NEED_MARKS)
    bar("Agua", summary.water, UI.needColor(summary.water), UI.NEED_MARKS)
    bar("Confianca", summary.trust, COL.trust)
    local supplies = summary.supplies or {}
    self:drawText("Despensa: comida " .. tostring(supplies.food or 0) .. "/" .. NPCZ.SUPPLY_CAP
        .. "   agua " .. tostring(supplies.water or 0) .. "/" .. NPCZ.SUPPLY_CAP,
        bx, y + ADMIN_HEADER_H - PAD - FH_META, COL.label.r, COL.label.g, COL.label.b, 1, FONT_META)

    self:banner(self:adminBanner())
    self:caption("Acoes", self.actionsY)
    self:caption("Ordens", self.ordersY)

    -- Column titles over the two lists, with the NPC's load.
    local ly = self.listsTitleY
    self:drawText("Seu inventario (o que ele aceita)", PAD, ly, COL.text.r, COL.text.g, COL.text.b, 1, FONT_BODY)
    local rightX = PAD + self.colW + GAP
    local load = inv and string.format("%.1f / %.0f kg", tonumber(inv.weight) or 0, tonumber(inv.cap) or 0)
        or "carregando..."
    local loadW = textW(FONT_BODY, load) + GAP
    self:drawText(UI.truncate("Inventario de " .. self.title, self.colW - loadW, FONT_BODY), rightX, ly,
        COL.text.r, COL.text.g, COL.text.b, 1, FONT_BODY)
    if inv then
        local full = (tonumber(inv.weight) or 0) / math.max(1, tonumber(inv.cap) or 1)
        local c = full >= 0.9 and COL.bad or (full >= 0.7 and COL.warn or COL.label)
        self:drawTextRight(load, rightX + self.colW, ly, c.r, c.g, c.b, 1, FONT_BODY)
    else
        self:drawTextRight(load, rightX + self.colW, ly, COL.dim.r, COL.dim.g, COL.dim.b, 1, FONT_BODY)
    end
end

function NPCZ_InteractWindow:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    if X.window == self then X.window = nil end
end

-- ------------------------------------------------------------------ api

-- The window for `mode` ("admin" or "visitor"), right away.
function X.openAs(playerObj, npc, mode)
    if X.window then X.window:close() end
    local sw, sh = getCore():getScreenWidth(), getCore():getScreenHeight()
    local width = mode == "admin" and ADMIN_W or VISIT_W
    local window = NPCZ_InteractWindow:new(math.floor((sw - width) / 2), 0, playerObj, npc, mode)
    window:setY(math.max(16, math.floor((sh - window.height) / 2)))
    window:initialise()
    window:addToUIManager()
    window:bringToTop()
    X.window = window
end

-- Waiting for the server to say who is asking (X.open).
local pending = nil

C.on("inv", function(args)
    if type(args) ~= "table" or args.id == nil then return end
    inventories[tostring(args.id)] = args
    if pending and tostring(pending.npc.stamp.id) == tostring(args.id) then
        local ask = pending
        pending = nil
        X.openAs(ask.playerObj, ask.npc, args.canTake == true and "admin" or "visitor")
    end
end)

-- No answer (a server that does not know the command, a lost packet): the
-- visitor window, which asks nothing it is not allowed.
Events.OnTick.Add(function()
    if pending == nil then return end
    local now = NPCZ.msNow()
    if now - pending.at < OPEN_WAIT_MS and now >= pending.at then return end
    local ask = pending
    pending = nil
    X.openAs(ask.playerObj, ask.npc, "visitor")
end)

-- npc = { zed, stamp, summary }, the same table the context menu builds.
-- The window opens once the server says whether this player is in charge
-- of the NPC (the inventory answer, canTake).
function X.open(playerObj, npc)
    if playerObj == nil or npc == nil or npc.stamp == nil then return end
    if X.window then X.window:close() end
    pending = { playerObj = playerObj, npc = npc, at = NPCZ.msNow() }
    C.send("invView", { id = npc.stamp.id })
end

function X.isOpen()
    return X.window ~= nil
end
