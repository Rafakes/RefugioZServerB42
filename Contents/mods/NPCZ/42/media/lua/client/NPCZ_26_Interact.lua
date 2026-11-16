-- NPCZ, client: the interaction panel -- everything you do with an NPC
-- standing next to it, in one window instead of a context submenu. Which
-- window depends on who asks (the server answers it: inv.canTake):
--
--   * whoever is in charge of the NPC (staff, the one who hired them, an
--     owner mod's viewer -- the faction that owns the post) manages them:
--     health, food, water, trust, wallet; the quick actions; the standing
--     orders and a new name; both inventories side by side, moved one at a
--     time or a whole stack (double-click moves one);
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
--
-- Look: the Refugio Z kit (RZ_UIKit), through the helpers NPCZ_25 exports.
-- Without the kit (a soft dependency) this file stands down and the ground
-- menu keeps working: NPCZ.Interact stays nil, which NPCZ_21_Menu checks.

if isServer() and not isClient() then return end

local UI = NPCZ and NPCZ.RosterUI
if not (RZUI and RZUI.Window and RZUI.Button and RZUI.List and UI and UI.URGENCY) then return end

require "ISUI/ISTextBox"
require "ISUI/ISTextEntryBox"

NPCZ.Interact = NPCZ.Interact or {}

local X = NPCZ.Interact
local C = NPCZ.Client
local Roster = NPCZ.Roster
local Items = NPCZ.Items
local T = RZUI.T
local D = RZUI.Draw

-- ------------------------------------------------------------ constants

local PAD = T.padWindow
local CARD_PAD = T.pad
local GAP = T.space.md
local SMALL_GAP = T.space.xs
local ADMIN_W = 800
local VISIT_W = 560

local FH_BODY = T.fontH.body
local FH_META = T.fontH.meta
local FH_TITLE = T.fontH.title

local function up4(n) return math.ceil(n / 4) * 4 end
local function textW(font, text) return D.textW(text, font) end
local function buttonW(text, icon) return up4(textW("body", text) + 24 + (icon and 20 or 0)) end

local BTN_H = math.max(T.btnH, up4(FH_BODY + 10))
local FEATURE_H = math.max(36, up4(FH_TITLE + 16))
local CHIP_H = T.snap(FH_BODY + 4)
local ROW_H = math.max(32, up4(FH_BODY + FH_META + 8))
local ICON = 24
local BAR_H = 8
local NOTE_H = FH_META + 8
-- Admin, left: name, state chip, weapon line, wallet line. Right: four bars
-- (two by two), pantry chips.
local VITAL_H = FH_BODY + 8
local ADMIN_HEADER_H = up4(math.max(
    CARD_PAD + FH_TITLE + 4 + CHIP_H + 4 + FH_META + 4 + FH_META + CARD_PAD,
    CARD_PAD + VITAL_H * 2 + CHIP_H + CARD_PAD))
-- Visitor: name, where they work, how they seem.
local VISIT_HEADER_H = up4(CARD_PAD + FH_TITLE + 4 + FH_BODY + 4 + FH_BODY + CARD_PAD)
local ADMIN_LIST_H = ROW_H * 7
local VISIT_LIST_H = ROW_H * 5
-- Admin tabs: the bar, then a card whose height depends on the tab (the
-- window follows it). Inventory card: filter row, column titles, the NPC's
-- load bar, both lists, the note row, the buttons.
local TAB_H = T.btnH
local LOAD_BAR_H = BAR_H
local INV_CARD_H = CARD_PAD + BTN_H + GAP + FH_BODY + SMALL_GAP + LOAD_BAR_H + SMALL_GAP
    + ADMIN_LIST_H + NOTE_H + BTN_H + CARD_PAD
-- Orders card: one row per order, then the rename button.
local ORDER_ROWS = 3
local ORDERS_CARD_H = CARD_PAD + (BTN_H + GAP) * ORDER_ROWS + BTN_H + CARD_PAD
local BANNER_H = up4(FH_BODY + 12)
-- The captions in front of the button rows ("Acoes", "Ordens", "Conversa").
local CAPTION_W = up4(math.max(textW("body", "Acoes"), textW("body", "Ordens"), textW("body", "Conversa")) + 12)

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

-- The filter chips over the lists, and the category every row is filed under.
local CATS = {
    { id = "all", label = "Tudo" }, { id = "gun", label = "Armas" }, { id = "ammo", label = "Municao" },
    { id = "med", label = "Medico" }, { id = "food", label = "Comida" }, { id = "other", label = "Outros" },
}

-- `kind`: what Items.acceptance called the item (the player's side) or the
-- weapon mark the server kept (the NPC's); `entry`: the NPC's saved item.
local function catOf(kind, fullType, entry)
    if kind == "gun" or kind == "melee" then return "gun" end
    if kind == "ammo" then return "ammo" end
    if kind == "bandage" then return "med" end
    if kind == "food" or kind == "water" then return "food" end
    if kind ~= nil then return "other" end
    if Items.bandageGain(fullType) then return "med" end
    if Items.isAmmo(fullType) then return "ammo" end
    if entry and (entry.fu or entry.wu) then return "food" end
    return "other"
end

local FLUID_NAMES = { Petrol = "gasolina", Water = "agua", TaintedWater = "agua suja" }

-- How full a container is, as the player reads it: "gasolina 60%", "vazio",
-- or nil for what holds no fluid (and plain water, which "com agua" covers).
-- Second result: the percentage (0-100) when the capacity is known, for the bar.
local function fillLevel(entry)
    local amount, capacity = tonumber(entry.f), tonumber(entry.fc)
    if amount ~= nil then
        if amount <= 0 then return "vazio", 0 end
        local fluid = tostring(entry.ft or "Water")
        if fluid == "Water" then return nil end
        local label = FLUID_NAMES[fluid] or string.lower(fluid)
        if capacity and capacity > 0 then
            local pct = math.max(1, math.min(100, math.floor(amount / capacity * 100 + 0.5)))
            return string.format("%s %d%%", label, pct), pct
        end
        return string.format("%s %.1f L", label, amount)
    end
    local delta = tonumber(entry.d)
    if delta ~= nil then
        if delta <= 0.001 then return "vazio", 0 end
        local pct = math.max(1, math.floor(delta * 100 + 0.5))
        return string.format("%d%%", pct), pct
    end
    return nil
end

-- A group counts its items per level text ("gasolina 60%", "vazio"); one
-- level with a known percentage also gets a bar on the row.
local function noteLevel(group, entry, n)
    local level, pct = fillLevel(entry)
    if level == nil then return end
    group.levels = group.levels or {}
    if group.levels[level] == nil then
        group.levels[level] = 0
        group.levelOrder = group.levelOrder or {}
        group.levelOrder[#group.levelOrder + 1] = level
        group.levelPct = group.levelPct or {}
        group.levelPct[level] = pct
    end
    group.levels[level] = group.levels[level] + n
end

-- The group's level notes go into `notes`; the bar only when there is one level.
local function levelNotes(group, notes)
    for _, level in ipairs(group.levelOrder or {}) do
        local many = group.levels[level]
        notes[#notes + 1] = (many > 1 and (many .. "x ") or "") .. level
    end
    if group.levelOrder and #group.levelOrder == 1 then group.fillPct = group.levelPct[group.levelOrder[1]] end
end

-- A live item's fluid in the shape the saved entries hold it (f, ft, fc or
-- d), so the player's rows read like the NPC's. nil: nothing to show.
local function liveFluid(item)
    local container = NPCZ.invoke(item, "getFluidContainer")
    if container ~= nil then
        local fluid = NPCZ.invoke(container, "getPrimaryFluid")
        return {
            f = NPCZ.invoke(container, "getAmount") or 0,
            ft = fluid and NPCZ.invoke(fluid, "getFluidTypeString") or nil,
            fc = NPCZ.invoke(container, "getCapacity"),
        }
    end
    if type(instanceof) == "function" then
        local ok, drainable = pcall(instanceof, item, "DrainableComboItem")
        if ok and drainable == true then
            local delta = NPCZ.invoke(item, "getCurrentUsesFloat") or NPCZ.invoke(item, "getUsedDelta")
            if delta ~= nil and delta < 1 then return { d = delta } end
        end
    end
    return nil
end

-- The player's own items, one group per type: { key, name, count, ids,
-- weight, tex }. Only the main inventory, nothing in the hands or worn, and
-- only what the NPC takes from this player -- all it uses for whoever is in
-- charge, `kinds` (NPCZ.Items.VISITOR_KINDS) for anyone else. `who`: the
-- NPC's summary, for an owner mod's extra kinds (Items.addAcceptance).
local function playerGroups(playerObj, weaponType, kinds, who)
    local groups, order = {}, {}
    local inventory = NPCZ.invoke(playerObj, "getInventory")
    local items = inventory and NPCZ.invoke(inventory, "getItems")
    local count = items and (NPCZ.invoke(items, "size") or 0) or 0
    for index = 0, count - 1 do
        local item = NPCZ.invoke(items, "get", index)
        if item then
            local held = NPCZ.invoke(playerObj, "isEquipped", item) == true
                or NPCZ.invoke(playerObj, "isEquippedClothing", item) == true
            local kind = not held and Items.acceptance(item, weaponType, who) or nil
            if kind ~= nil and (kinds == nil or kinds[kind]) then
                local key = tostring(NPCZ.invoke(item, "getFullType") or "?")
                local group = groups[key]
                if group == nil then
                    group = {
                        key = key,
                        name = tostring(NPCZ.invoke(item, "getDisplayName") or key),
                        count = 0, ids = {}, weight = 0, cat = catOf(kind, key),
                        tex = NPCZ.invoke(item, "getTex"),
                    }
                    groups[key] = group
                    order[#order + 1] = group
                end
                group.count = group.count + 1
                group.ids[#group.ids + 1] = NPCZ.invoke(item, "getID")
                group.weight = group.weight + (NPCZ.invoke(item, "getActualWeight") or 0)
                local fluid = liveFluid(item)
                if fluid then noteLevel(group, fluid, 1) end
            end
        end
    end
    for _, group in ipairs(order) do
        local notes = {}
        levelNotes(group, notes)
        group.note = table.concat(notes, ", ")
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
                cat = catOf(entry.k, entry.t, entry),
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
        noteLevel(group, entry, n)
    end
    for _, group in ipairs(order) do
        local notes = {}
        levelNotes(group, notes)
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
            idx = {}, weight = 0, tex = tex, equipped = true, note = table.concat(notes, ", "), cat = "gun",
        })
    end
    -- The wallet, first, when there is a wage and cash in it: taken back as
    -- bills (one = $1) or all of it.
    local wallet = math.floor(tonumber(inv and inv.wallet) or 0)
    if (tonumber(inv and inv.wage) or 0) > 0 and wallet > 0 then
        local _, tex = Items.scriptInfo("Base.Money")
        table.insert(order, 1, {
            key = "$wallet", name = "Dinheiro na carteira", count = wallet, money = true,
            idx = {}, weight = 0, tex = tex, cat = "other",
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

-- One group per row: icon, name, "weight + note", and the count on the right.
local function drawItemRow(list, group, index, x, y, w, h, selected, hover)
    if group.tex then
        list:drawTextureScaledAspect(group.tex, x + 10, y + math.floor((h - ICON) / 2), ICON, ICON, 1, 1, 1, 1)
    end
    local tx = x + 10 + ICON + 8
    local countText = "x" .. tostring(group.count)
    local countW = textW("body", countText)
    local nameW = w - (tx - x) - countW - 16
    D.text(list, D.truncate(group.name, nameW, "body"), tx, y + 4, "text", "body")
    -- No weight for cash, nor for what the server could not weigh.
    local meta = (group.money or (tonumber(group.weight) or 0) <= 0) and "" or string.format("%.2f kg", group.weight)
    if group.note and group.note ~= "" then meta = (meta ~= "" and (meta .. "  ") or "") .. group.note end
    -- A can or bottle with a known level: a small bar before the count.
    local barW = group.fillPct ~= nil and 48 or 0
    D.text(list, D.truncate(meta, nameW - (barW > 0 and (barW + 8) or 0), "meta"), tx, y + 4 + FH_BODY, "label", "meta")
    if barW > 0 then
        D.bar(list, x + w - 8 - countW - 8 - barW, y + 4 + FH_BODY + math.floor((FH_META - 6) / 2), barW, 6,
            group.fillPct, group.fillPct <= 25 and "warn" or "info")
    end
    D.text(list, countText, x + w - 8, y + math.floor((h - FH_BODY) / 2), "text", "body", "right")
end

local function makeList(x, y, w, h, emptyText, onDouble, target)
    local list = RZUI.List:new(x, y, w, h)
    list:setBackground("content")
    list.rowH = ROW_H
    list:setRowRenderer(drawItemRow)
    list:setEmptyText(emptyText)
    list:setOnDoubleClick(target, onDouble)
    return list
end

-- Refill a list keeping the selected group selected (and the scroll where it was).
local function fill(list, groups)
    local current = list:getSelected()
    local selectedKey = current and current.key
    local keep = nil
    for index, group in ipairs(groups) do
        if group.key == selectedKey then keep = index end
    end
    list:setItems(groups, true)
    list:setSelected(keep or (#groups > 0 and 1 or nil), true)
end

local function selectedGroup(list)
    return (list:getSelected())
end

-- --------------------------------------------------------------- window

NPCZ_InteractWindow = RZUI.Window:derive("NPCZ_InteractWindow")

-- mode: "admin" (whoever is in charge of them) or "visitor" (anyone else).
function NPCZ_InteractWindow:new(x, y, playerObj, npc, mode)
    local admin = mode == "admin"
    local o = RZUI.Window.new(self, x, y, admin and ADMIN_W or VISIT_W, 100, tostring(npc.stamp.name or "NPC"))
    o.playerObj = playerObj
    o.npc = npc
    o.id = npc.stamp.id
    o.mode = admin and "admin" or "visitor"
    o.shownRev = -1
    o.playerAt = -1e12
    o.viewAt = -1e12
    o.actions = { complex = false }
    o.actionButtons = {}
    local top = o:titleBarHeight() + PAD
    if admin then
        o.tabId = X.lastTab == "orders" and "orders" or "inv"
        o.cat = X.lastCat or "all"
        o.height = top + ADMIN_HEADER_H + GAP + BANNER_H + GAP + BTN_H + GAP + TAB_H
            + (o.tabId == "orders" and ORDERS_CARD_H or INV_CARD_H) + PAD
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

local function addButton(parent, x, y, w, h, text, onClick, opts)
    local b = RZUI.Button:new(x, y, w, h, text, parent, onClick, opts)
    b:initialise()
    b:instantiate()
    parent:addChild(b)
    return b
end

function NPCZ_InteractWindow:createChildren()
    RZUI.Window.createChildren(self)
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

    -- Two tabs under them: the inventories and the standing orders.
    self.tabBar = RZUI.TabBar:new(PAD, y, self.width - PAD * 2)
    self.tabBar:setTabs({ { id = "inv", label = "Inventario" }, { id = "orders", label = "Ordens" } })
    self.tabBar:setOnChange(self, NPCZ_InteractWindow.onTab)
    self:addChild(self.tabBar)
    y = y + TAB_H
    self.cardY = y
    self:buildInventoryTab(y)
    self:buildOrders(y)
    self:setTab(self.tabId)
end

-- Inventory tab: search and category chips, then both lists side by side
-- with the buttons that act on each. Children are kept in self.invKids so
-- the tab can hide them.
function NPCZ_InteractWindow:buildInventoryTab(cardY)
    self.invKids = {}
    local function kid(el) self.invKids[#self.invKids + 1] = el return el end
    local x0 = PAD + CARD_PAD
    local right = self.width - PAD - CARD_PAD
    local rowY = cardY + CARD_PAD

    -- Category chips on the right of the row, the search takes the rest.
    self.filterButtons = {}
    local chipsW = 0
    for _, cat in ipairs(CATS) do chipsW = chipsW + buttonW(cat.label) + SMALL_GAP end
    local cx = right - chipsW + SMALL_GAP
    for _, cat in ipairs(CATS) do
        local w = buttonW(cat.label)
        local b = addButton(self, cx, rowY, w, BTN_H, cat.label, NPCZ_InteractWindow.onFilter,
            { kind = cat.id == self.cat and "primary" or "neutral" })
        b.internal = cat.id
        self.filterButtons[#self.filterButtons + 1] = kid(b)
        cx = cx + w + SMALL_GAP
    end
    local emptyW = buttonW("Vazios (99)", "chevron_left")
    local emptyX = right - chipsW - GAP - emptyW
    self.emptyBtn = kid(addButton(self, emptyX, rowY, emptyW, BTN_H, "Vazios (0)", NPCZ_InteractWindow.onTakeEmpty,
        { icon = "chevron_left" }))
    self.emptyBtn.tooltip = "Retira do NPC os galoes e as garrafas vazios: eles ocupam peso e nao servem a ele."
    self.search = ISTextEntryBox:new("", x0, rowY, math.max(96, emptyX - SMALL_GAP - x0), BTN_H)
    self.search.font = T.font.body
    self.search:initialise()
    self.search:instantiate()
    self.search:setPlaceholderText("Buscar item...")
    self.search:setClearButton(true)
    UI.styleEntry(self.search)
    self:addChild(self.search)
    kid(self.search)

    -- The two inventories, with their titles above (the NPC's load bar too).
    local colW = math.floor((self.width - PAD * 2 - CARD_PAD * 2 - GAP) / 2)
    self.colW = colW
    self.colX = x0
    local y = rowY + BTN_H + GAP
    self.listsTitleY = y
    y = y + FH_BODY + SMALL_GAP
    self.loadBarY = y
    y = y + LOAD_BAR_H + SMALL_GAP
    self.mine = kid(makeList(x0, y, colW, ADMIN_LIST_H,
        "Nada que ele aceite: comida, agua, bandagem, armas ou a municao dele.",
        NPCZ_InteractWindow.onPutOne, self))
    self:addChild(self.mine)
    self.theirs = kid(makeList(x0 + colW + GAP, y, colW, ADMIN_LIST_H, "Inventario vazio.",
        NPCZ_InteractWindow.onTheirsDouble, self))
    self:addChild(self.theirs)
    y = y + ADMIN_LIST_H
    self.noteY = y + math.floor((NOTE_H - FH_META) / 2)
    y = y + NOTE_H

    local third = math.floor((colW - SMALL_GAP * 2) / 3)
    self.putOne = kid(addButton(self, x0, y, third, BTN_H, "Guardar 1", NPCZ_InteractWindow.onPutOne,
        { icon = "chevron_right" }))
    self.putAll = kid(addButton(self, x0 + third + SMALL_GAP, y, third, BTN_H, "Guardar pilha",
        NPCZ_InteractWindow.onPutAll))
    self.putEverything = kid(addButton(self, x0 + (third + SMALL_GAP) * 2, y, colW - (third + SMALL_GAP) * 2, BTN_H,
        "Guardar tudo", NPCZ_InteractWindow.onPutEverything))
    self.putOne.tooltip = "Guarda 1 item da linha escolhida."
    self.putAll.tooltip = "Guarda todos os itens da linha escolhida."
    self.putEverything.tooltip = "Guarda tudo o que a lista mostra (respeita o filtro e a busca)."
    local rightX = x0 + colW + GAP
    self.takeOne = kid(addButton(self, rightX, y, third, BTN_H, "Retirar 1", NPCZ_InteractWindow.onTakeOne,
        { icon = "chevron_left" }))
    self.takeAll = kid(addButton(self, rightX + third + SMALL_GAP, y, third, BTN_H, "Retirar pilha",
        NPCZ_InteractWindow.onTakeAll))
    self.equip = kid(addButton(self, rightX + (third + SMALL_GAP) * 2, y, colW - (third + SMALL_GAP) * 2, BTN_H,
        "Equipar", NPCZ_InteractWindow.onEquip, { icon = "check" }))
end

-- One category chip: filters both lists (and the chip turns primary).
function NPCZ_InteractWindow:onFilter(button)
    self.cat = button.internal or "all"
    X.lastCat = self.cat
    for _, b in ipairs(self.filterButtons or {}) do
        b:setKind(b.internal == self.cat and "primary" or "neutral")
    end
    self.filterDirty = true
end

-- The tab bar: the inventories or the orders.
function NPCZ_InteractWindow:onTab(id)
    self:setTab(id)
end

-- Show one tab: its children, and a window as tall as its card.
function NPCZ_InteractWindow:setTab(id)
    self.tabId = id == "orders" and "orders" or "inv"
    X.lastTab = self.tabId
    local inv = self.tabId == "inv"
    for _, el in ipairs(self.invKids or {}) do el:setVisible(inv) end
    for _, el in ipairs(self.orderKids or {}) do el:setVisible(not inv) end
    self.cardH = inv and INV_CARD_H or ORDERS_CARD_H
    self:setHeight(self.cardY + self.cardH + PAD)
    if self.tabBar then self.tabBar:setActive(self.tabId, true) end
end

-- The lists show what the category chip and the search box let through.
function NPCZ_InteractWindow:filtered(groups)
    if self.mode ~= "admin" then return groups end
    local cat = self.cat or "all"
    -- The kit's search (no accents, several terms) when it is loaded; a plain
    -- lowercase match otherwise.
    local text = self.search and self.search:getText() or ""
    local Search = RZUI.Search
    local terms = Search and Search.parse(text) or nil
    local plain = (Search == nil and text ~= "") and string.lower(text) or nil
    if cat == "all" and terms == nil and plain == nil then return groups end
    local out = {}
    for _, group in ipairs(groups) do
        local ok = cat == "all" or group.cat == cat
        if ok and terms then ok = Search.matches(terms, group.name, "") end
        if ok and plain then ok = string.find(string.lower(group.name), plain, 1, true) ~= nil end
        if ok then out[#out + 1] = group end
    end
    return out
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
    self.mine = makeList(PAD, y, w, VISIT_LIST_H, "Voce nao tem nada que ele aceite.",
        NPCZ_InteractWindow.onPutOne, self)
    self:addChild(self.mine)
    y = y + VISIT_LIST_H + GAP

    local half = math.floor((w - SMALL_GAP) / 2)
    self.putOne = addButton(self, PAD, y, half, BTN_H, "Doar 1", NPCZ_InteractWindow.onPutOne,
        { icon = "heart", kind = "primary" })
    self.putAll = addButton(self, PAD + half + SMALL_GAP, y, w - half - SMALL_GAP, BTN_H, "Doar todos",
        NPCZ_InteractWindow.onPutAll)
    self.putOne.tooltip = "Da um item da linha escolhida para " .. tostring(self.title) .. ". (Duplo clique na linha faz o mesmo.)"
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
        specs[#specs + 1] = { name = "Conversar", icon = "chat", run = function()
            C.send("chat", { id = self.id })
        end, tooltip = "Puxar conversa com " .. tostring(self.title) .. "." }
    end
    specs[#specs + 1] = { name = "Entregar comida e agua", icon = "drop", run = function()
        NPCZ.Menu.deliver(self.playerObj, self.npc)
    end, tooltip = "Converte a comida e a agua do seu inventario em suprimentos da despensa." }
    local summary = C.get(self.id)
    local health = summary and tonumber(summary.hp) or 100
    if health < 85 then
        local has = NPCZ.Menu.hasBandage(self.playerObj)
        specs[#specs + 1] = {
            name = "Tratar ferimentos", enabled = has, icon = "heart",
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
        self:actionButton(option, PAD, self.featureY, self.width - PAD * 2, FEATURE_H)
        self.featureHint = option.hint or option.tooltip
    end
    local ordered = {}
    for _, option in ipairs(featured) do ordered[#ordered + 1] = option end
    for _, option in ipairs(specs) do ordered[#ordered + 1] = option end
    for _, option in ipairs(rest) do ordered[#ordered + 1] = option end
    if self.actions.complex then
        ordered[#ordered + 1] = { name = "Mais...", icon = "gear",
            run = function() NPCZ.Menu.popup(self.playerObj, self.npc) end }
    end

    local x = PAD + CAPTION_W
    local limit = self.width - PAD
    local moreW = buttonW("Mais...", "gear")
    for index, spec in ipairs(ordered) do
        local w = buttonW(spec.name, spec.icon)
        -- This one fits, and so does a "Mais..." after it when more follow.
        local fits = x + w <= limit and (index == #ordered or x + w + SMALL_GAP + moreW <= limit)
        if not fits then
            -- No room left on the row: the rest go in the pop-up.
            self:actionButton({ name = "Mais...", icon = "gear",
                run = function() NPCZ.Menu.popup(self.playerObj, self.npc) end },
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
    end, { kind = spec.featured and "primary" or "neutral", icon = spec.icon })
    if spec.enabled == false then b:setEnable(false) end
    b.tooltip = spec.tooltip
    self.actionButtons[#self.actionButtons + 1] = b
    return b
end

-- The standing orders, one row each with every choice in sight (the one in
-- force is the primary button). Clicking asks the server, which answers with
-- a sync (and a toast). The first choice of a row is its default.
local ORDER_ROWS_DEF = {
    { key = "move", caption = "Mover", choices = {
        { "patrol", "Patrulha", "Anda pela area do posto." },
        { "hold", "Parado", "Fica parado no posto." },
    } },
    { key = "fire", caption = "Pessoas", choices = {
        { "defend", "So revida", "Atira em quem atacar primeiro." },
        { "never", "Nunca atira", "Nunca atira em pessoas." },
    } },
    { key = "zombies", caption = "Zumbis", choices = {
        { "auto", "Padrao", "Segue o padrao do posto." },
        { true, "Ataca", "Atira em zumbis ao alcance." },
        { false, "Ignora", "Nao atira em zumbis." },
    } },
}
local ORDER_SEG_W = 148

local function currentOrder(row, key)
    local order = type(row and row.order) == "table" and row.order or {}
    if key == "zombies" then
        if order.zombies == true or order.zombies == false then return order.zombies end
        return "auto"
    end
    for _, def in ipairs(ORDER_ROWS_DEF) do
        if def.key == key then return order[key] or def.choices[1][1] end
    end
    return order[key]
end

-- "Padrao" says what the default does here: the post's own rule for zombies.
local function orderTitle(key, choice, row)
    if key == "zombies" and choice[1] == "auto" then
        local auto = NPCZ.shootsWalkers({ defend = row and row.defend })
        return "Padrao (" .. (auto and "ataca" or "ignora") .. ")"
    end
    return choice[2]
end

function NPCZ_InteractWindow:buildOrders(cardY)
    self.orderButtons = {}
    self.orderKids = {}
    local x0 = PAD + CARD_PAD
    self.orderCaptionW = up4(math.max(textW("body", "Mover"), textW("body", "Pessoas"), textW("body", "Zumbis")) + 12)
    for rowIndex, def in ipairs(ORDER_ROWS_DEF) do
        local rowY = cardY + CARD_PAD + (rowIndex - 1) * (BTN_H + GAP)
        for index, choice in ipairs(def.choices) do
            local b = addButton(self, x0 + self.orderCaptionW + (index - 1) * (ORDER_SEG_W + SMALL_GAP), rowY,
                ORDER_SEG_W, BTN_H, choice[2], function()
                    C.send("order", { id = self.id, key = def.key, value = choice[1] })
                end)
            b.orderKey, b.orderValue, b.orderChoice = def.key, choice[1], choice
            b.tooltip = choice[3]
            self.orderButtons[#self.orderButtons + 1] = b
            self.orderKids[#self.orderKids + 1] = b
        end
    end
    -- The rename button closes the card.
    local renameY = cardY + CARD_PAD + #ORDER_ROWS_DEF * (BTN_H + GAP)
    self.renameButton = addButton(self, x0, renameY, buttonW("Renomear", "edit"), BTN_H, "Renomear",
        NPCZ_InteractWindow.onRename, { icon = "edit" })
    self.orderKids[#self.orderKids + 1] = self.renameButton
end

function NPCZ_InteractWindow:paintOrders()
    local row = C.get(self.id)
    for _, b in ipairs(self.orderButtons or {}) do
        b:setTitle(orderTitle(b.orderKey, b.orderChoice, row))
        b:setKind(currentOrder(row, b.orderKey) == b.orderValue and "primary" or "neutral")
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
    fill(self.mine, self:filtered(playerGroups(self.playerObj, self:weapon(), kinds, C.get(self.id))))
end

function NPCZ_InteractWindow:weapon()
    local summary = C.get(self.id)
    return (summary and summary.weapon) or (self.npc.stamp and self.npc.stamp.weapon)
end

-- The admin banner: level (0 fine, 1 low, 2 out) and its text. At level 0
-- there is no text: the window shows what the NPC accepts as chips instead.
function NPCZ_InteractWindow:adminBanner()
    local inv = inventoryOf(self.id)
    local weapon = self:weapon()
    local ammo = ammoWhat(weapon)
    local wage = tonumber(inv and inv.wage) or 0
    -- Unpaid comes first: it is the one that makes them leave soonest.
    local summary = C.get(self.id)
    if summary and summary.unpaid then
        local leaves = summary.forecast and summary.forecast.leavesInHours
        return 2, "SEM PAGAMENTO - entregue dinheiro vivo ($" .. wage .. "/dia)"
            .. (leaves and (", vai embora em " .. Roster.hoursText(leaves)) or "") .. "."
    end
    if inv == nil or not inv.usesAmmo or ammo == nil then
        if summary and Roster.walletWarning(summary) == 1 then
            return 1, "Carteira acabando: " .. select(2, Roster.walletWarning(summary)) .. "."
        end
        return 0, ""
    end
    local level = Roster.ammoWarning({ rounds = inv.rounds, weapon = weapon })
    if level >= 2 then
        return 2, "SEM MUNICAO - falta " .. ammo .. "."
    elseif level == 1 then
        return 1, "Pouca municao (" .. tostring(inv.rounds) .. ") - falta " .. ammo .. "."
    end
    if summary and Roster.walletWarning(summary) == 1 then
        return 1, "Carteira acabando: " .. select(2, Roster.walletWarning(summary)) .. "."
    end
    return 0, ""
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

-- How they seem, to someone passing by: the text and its state colour.
local function moodOf(summary, inv)
    local hp = tonumber(summary.hp) or 100
    if summary.state == NPCZ.STATE.STARVING then return "Esta faminto, mal para de pe.", "bad" end
    if hp < 25 then return "Esta muito ferido.", "bad" end
    if hp < 50 then return "Esta ferido.", "warn" end
    if summary.state == NPCZ.STATE.HUNGRY then return "Parece estar com fome.", "warn" end
    if inv and inv.usesAmmo and inv.ammo and (tonumber(inv.rounds) or 0) <= 0 then
        return "Reclama que esta sem municao.", "warn"
    end
    if summary.unpaid then return "Resmunga sobre o pagamento atrasado.", "warn" end
    return "Parece tranquilo.", "good"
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

-- Everything the left list shows, in one request (the server takes up to 200
-- items at once and as much as the NPC can carry).
function NPCZ_InteractWindow:onPutEverything()
    local ids = {}
    for _, group in ipairs(self.mine.items or {}) do
        for _, id in ipairs(group.ids) do
            if #ids < 200 then ids[#ids + 1] = id end
        end
    end
    if #ids == 0 then return end
    C.send("invPut", { id = self.id, ids = ids })
    self.playerAt = NPCZ.msNow() - 500
end

-- Their empty cans and bottles: the index of every such item (an entry of
-- two appears twice, as in the groups), for one take.
local function emptyIndices(inv)
    local idx = {}
    for _, entry in ipairs(inv and inv.items or {}) do
        local empty = tonumber(entry.f) == 0 or (entry.d ~= nil and (tonumber(entry.d) or 1) <= 0.001)
        if empty and not entry.iss then
            for _ = 1, math.min(tonumber(entry.n) or 1, 300) do idx[#idx + 1] = entry.i end
        end
    end
    return idx
end

function NPCZ_InteractWindow:onTakeEmpty()
    local inv = inventoryOf(self.id)
    local idx = emptyIndices(inv)
    if inv == nil or #idx == 0 then return end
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

-- Why "Retirar" cannot run on this row, or nil when it can.
local function takeWhy(group)
    if group == nil then return nil end
    if group.equipped then return "A arma na mao nao sai: use Equipar para trocar." end
    if group.iss then return "Arma de servico: fica com ele." end
    return nil
end

-- Double-click on one of THEIR items: take one; a weapon that cannot be taken is equipped.
function NPCZ_InteractWindow:onTheirsDouble()
    local group = selectedGroup(self.theirs)
    local inv = inventoryOf(self.id)
    if group == nil or inv == nil then return end
    if takeWhy(group) == nil then
        self:take(false)
    elseif equipWhy(group, inv) == nil then
        self:onEquip()
    end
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
    RZUI.Window.update(self)
    local now = NPCZ.msNow()
    if now - (self.reachAt or 0) >= 500 or now < (self.reachAt or 0) then
        self.reachAt = now
        if not self:inReach() then
            UI.toast("Voce se afastou de " .. tostring(self.title) .. ".", "label")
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
    -- A new chip or search text: both lists are filled again.
    if self.search then
        local needle = self.search:getText() or ""
        if needle ~= self.shownNeedle then
            self.shownNeedle = needle
            self.filterDirty = true
        end
        if self.filterDirty then
            self.filterDirty = false
            self.shownRev = -1
            self.playerAt = -1e12
        end
    end
    self:refreshPlayer(false)

    local canPut = selectedGroup(self.mine) ~= nil
    self.putOne:setEnable(canPut)
    self.putAll:setEnable(canPut)
    if self.mode ~= "admin" then return end

    if inv and inv.rev ~= self.shownRev then
        self.shownRev = inv.rev
        fill(self.theirs, self:filtered(npcGroups(inv)))
    end
    local empties = #emptyIndices(inv)
    self.emptyBtn:setTitle("Vazios (" .. empties .. ")")
    self.emptyBtn:setEnable(empties > 0)
    self.putEverything:setEnable(#(self.mine.items or {}) > 0)
    local group = selectedGroup(self.theirs)
    local why = takeWhy(group)
    local takeOk = group ~= nil and why == nil
    self.takeOne:setEnable(takeOk)
    self.takeAll:setEnable(takeOk)
    self.takeOne.tooltip, self.takeAll.tooltip = why, why
    -- (not `inv and equipWhy(...) or "..."`: a nil reason, "can equip", would fall through to the text)
    local equipNo = "Carregando..."
    if inv then equipNo = equipWhy(group, inv) end
    self.equip:setEnable(equipNo == nil)
    self.equip.tooltip = equipNo or (group and group.kind == "melee"
        and "Ele usa esta arma quando a municao acabar." or "Ele passa a usar esta arma; a atual vai para o inventario.")
    -- The reason sits under the list, in plain sight (the tooltip repeats it).
    self.theirsNote = why
    self:paintOrders()
end

-- ---------------------------------------------------------------- render

-- A caption in front of a button row, centred on it.
function NPCZ_InteractWindow:caption(text, rowY)
    D.text(self, text, PAD, rowY + math.floor((BTN_H - FH_BODY) / 2), "label", "body")
end

-- The state strip: a quiet one when all is well, yellow/red with an icon when not.
function NPCZ_InteractWindow:banner(level, text)
    local x, w = PAD, self.width - PAD * 2
    local tone = level >= 2 and "bad" or (level == 1 and "warn" or "border")
    if level > 0 then
        D.fill(self, x, self.bannerY, w, BANNER_H, "card", tone, 0.18)
    else
        D.fill(self, x, self.bannerY, w, BANNER_H, "card", "content")
    end
    D.outline(self, x, self.bannerY, w, BANNER_H, "card", tone, level > 0 and 0.9 or 1)
    local icon = level >= 1 and "warning" or "info"
    RZUI.Icons.draw(self, icon, x + CARD_PAD, self.bannerY + math.floor((BANNER_H - 16) / 2), 16,
        level >= 1 and tone or "label")
    local tx = x + CARD_PAD + 16 + SMALL_GAP
    D.text(self, D.truncate(text, w - (tx - x) - CARD_PAD, "body"), tx,
        self.bannerY + math.floor((BANNER_H - FH_BODY) / 2), level > 0 and "text" or "label", "body")
end

function NPCZ_InteractWindow:render()
    RZUI.Window.render(self)
    if self.isCollapsed then return end
    if self.mode == "admin" then self:renderAdmin() else self:renderVisitor() end
end

-- The card behind the header and the lists' captions (drawn before the children by prerender).
function NPCZ_InteractWindow:prerender()
    RZUI.Window.prerender(self)
    if self.isCollapsed then return end
    local x, y, w = PAD, self.headerY, self.width - PAD * 2
    local h = self.mode == "admin" and ADMIN_HEADER_H or VISIT_HEADER_H
    D.fill(self, x, y, w, h, "card", "card")
    D.outline(self, x, y, w, h, "card", "border")
    -- Under the tab bar, the card the active tab sits on.
    if self.mode == "admin" and self.cardY then
        D.fill(self, x, self.cardY, w, self.cardH, "card", "card")
        D.outline(self, x, self.cardY, w, self.cardH, "card", "border")
    end
end

function NPCZ_InteractWindow:renderVisitor()
    local summary = C.get(self.id) or {}
    local inv = inventoryOf(self.id)
    local x, y, w = PAD, self.headerY, self.width - PAD * 2

    -- Who they are, where they work, how they seem.
    local tx, ty = x + CARD_PAD, y + CARD_PAD
    D.text(self, D.truncate(self.title, w - CARD_PAD * 2, "title"), tx, ty, "text", "title")
    ty = ty + FH_TITLE + 4
    local label = tostring(summary.label or "")
    D.text(self, D.truncate(label ~= "" and label or "Sobrevivente", w - CARD_PAD * 2, "body"), tx, ty, "label", "body")
    ty = ty + FH_BODY + 4
    local mood, moodColor = moodOf(summary, inv)
    D.text(self, D.truncate(mood, w - CARD_PAD * 2, "body"), tx, ty, moodColor, "body")

    -- Their main service: the big button, and one line on what it is.
    if self.featureY then
        local hint = self.featureHint or "O servico que ele oferece."
        D.text(self, D.truncate(hint, w, "meta"), x, self.featureY + FEATURE_H + SMALL_GAP, "label", "meta")
    end

    self:caption("Conversa", self.actionsY)
    self:banner(self:visitorBanner())

    -- The donation list.
    local ly = self.listsTitleY
    D.text(self, D.truncate("Doar para " .. self.title, math.floor(w * 0.5), "body"), x, ly, "text", "body")
    D.text(self, "comida, agua, bandagem e municao dele", x + w, ly + FH_BODY - FH_META, "label", "meta", "right")
end

-- The quiet strip when nothing needs doing: what the NPC takes, as chips.
function NPCZ_InteractWindow:acceptStrip(inv)
    local x, w = PAD, self.width - PAD * 2
    D.fill(self, x, self.bannerY, w, BANNER_H, "card", "content")
    D.outline(self, x, self.bannerY, w, BANNER_H, "card", "border")
    local ty = self.bannerY + math.floor((BANNER_H - FH_BODY) / 2)
    local cx = x + CARD_PAD
    D.text(self, "Aceita", cx, ty, "label", "body")
    cx = cx + textW("body", "Aceita") + T.space.sm
    local items = { "comida", "agua", "bandagem", "armas" }
    local roundName = Roster.ammoNames(self:weapon())
    if roundName then items[#items + 1] = roundName end
    if (tonumber(inv and inv.wage) or 0) > 0 then items[#items + 1] = "dinheiro vivo" end
    local limit = x + w - CARD_PAD
    for _, text in ipairs(items) do
        if cx + textW("body", text) + 2 * T.space.sm > limit then break end
        cx = cx + D.chip(self, cx, self.bannerY + math.floor((BANNER_H - CHIP_H) / 2), text, "label") + SMALL_GAP
    end
end

-- A pantry count as a chip: quiet while it lasts, yellow when low, red when out.
local function pantryChip(ui, x, y, text, have)
    local ratio = (tonumber(have) or 0) / math.max(1, NPCZ.SUPPLY_CAP)
    if ratio <= 0 then return D.chip(ui, x, y, text, "bad", "warning") end
    if ratio < 0.25 then return D.chip(ui, x, y, text, "warn", "warning") end
    return D.chip(ui, x, y, text, "label")
end

function NPCZ_InteractWindow:renderAdmin()
    local summary = C.get(self.id) or {}
    local inv = inventoryOf(self.id)
    local x, y, w = PAD, self.headerY, self.width - PAD * 2

    -- Header card, left: who, how, what they carry.
    local leftW = math.floor(w * 0.45)
    local tx, ty = x + CARD_PAD, y + CARD_PAD
    local vetW = summary.veteran and (textW("body", "Veterano") + 2 * T.space.sm + 16 + SMALL_GAP + SMALL_GAP) or 0
    local nameText = D.truncate(self.title, leftW - CARD_PAD - vetW, "title")
    D.text(self, nameText, tx, ty, "text", "title")
    if summary.veteran then
        D.chip(self, tx + textW("title", nameText) + T.space.sm, ty + math.floor((FH_TITLE - CHIP_H) / 2),
            "Veterano", UI.VETERAN, "star")
    end
    ty = ty + FH_TITLE + 4
    local urgency = UI.urgency(Roster.urgency(summary))
    local chipW = D.chip(self, tx, ty, Roster.stateText(summary), urgency.color, urgency.icon)
    local kills = math.floor(tonumber(summary.kills) or 0)
    D.text(self, D.truncate("zumbis mortos: " .. kills, leftW - CARD_PAD - chipW - T.space.sm, "body"),
        tx + chipW + T.space.sm, ty + math.floor((CHIP_H - FH_BODY) / 2), "label", "body")
    ty = ty + CHIP_H + 4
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
    local ammoColor = (inv and inv.usesAmmo and inv.ammo and (inv.rounds or 0) <= 0) and "bad" or "label"
    local where = tostring(summary.label or "")
    D.text(self, D.truncate((where ~= "" and (where .. "  |  ") or "") .. ammoText, leftW - CARD_PAD, "meta"),
        tx, ty, ammoColor, "meta")
    ty = ty + FH_META + 4
    local walletLevel, walletText = Roster.walletWarning(summary)
    if walletText then
        local c = walletLevel >= 2 and "bad" or (walletLevel == 1 and "warn" or "label")
        D.text(self, D.truncate("Carteira: " .. walletText, leftW - CARD_PAD, "meta"), tx, ty, c, "meta")
    end

    -- Right half: the four bars two by two, then the pantry as chips.
    local bx = x + leftW + GAP
    local cellW = math.floor((x + w - CARD_PAD - bx - GAP) / 2)
    local labelW = up4(math.max(textW("body", "Comida"), textW("body", "Agua"), textW("body", "Vida"),
        textW("body", "Confianca")) + 8)
    local pctW = up4(textW("body", "100%") + 8)
    local barW = cellW - labelW - pctW
    local function bar(col, row, label, value, color, marks)
        local cx = bx + (col - 1) * (cellW + GAP)
        local by = y + CARD_PAD + (row - 1) * VITAL_H
        D.text(self, label, cx, by, "label", "body")
        D.bar(self, cx + labelW, by + math.floor((FH_BODY - BAR_H) / 2), barW, BAR_H, value, color, marks)
        D.text(self, tostring(math.floor(tonumber(value) or 0)) .. "%", cx + cellW, by, "text", "body", "right")
    end
    bar(1, 1, "Vida", summary.hp, UI.hpColor(summary.hp))
    bar(2, 1, "Comida", summary.food, UI.needColor(summary.food), UI.NEED_MARKS)
    bar(1, 2, "Agua", summary.water, UI.needColor(summary.water), UI.NEED_MARKS)
    bar(2, 2, "Confianca", summary.trust, "info")
    local supplies = summary.supplies or {}
    local chipY = y + ADMIN_HEADER_H - CARD_PAD - CHIP_H
    local foodW = pantryChip(self, bx, chipY, "Despensa: comida " .. tostring(supplies.food or 0) .. "/" .. NPCZ.SUPPLY_CAP,
        supplies.food)
    pantryChip(self, bx + foodW + SMALL_GAP, chipY, "agua " .. tostring(supplies.water or 0) .. "/" .. NPCZ.SUPPLY_CAP,
        supplies.water)

    local level, text = self:adminBanner()
    if level > 0 then self:banner(level, text) else self:acceptStrip(inv) end
    self:caption("Acoes", self.actionsY)

    if self.tabId == "inv" then self:renderInventoryTab(inv) else self:renderOrdersTab(summary) end
end

-- Column titles over the two lists, the NPC's load as a bar, and under each
-- list the reason a button is off (or the double-click hint).
function NPCZ_InteractWindow:renderInventoryTab(inv)
    local ly = self.listsTitleY
    local leftX = self.colX
    local rightX = leftX + self.colW + GAP
    D.text(self, "Seu inventario", leftX, ly, "text", "body")
    D.text(self, "o que ele aceita", leftX + self.colW, ly + FH_BODY - FH_META, "dim", "meta", "right")

    local load = inv and string.format("%.1f / %.0f kg", tonumber(inv.weight) or 0, tonumber(inv.cap) or 0)
        or "carregando..."
    local full = inv and (tonumber(inv.weight) or 0) / math.max(1, tonumber(inv.cap) or 1) or 0
    local tone = full >= 0.9 and "bad" or (full >= 0.7 and "warn" or "good")
    local suffix = full >= 0.9 and "cheio" or (full >= 0.7 and "quase cheio" or nil)
    local loadText = suffix and (load .. "  " .. suffix) or load
    local loadW = textW("body", loadText) + GAP
    D.text(self, D.truncate("Inventario de " .. self.title, self.colW - loadW, "body"), rightX, ly, "text", "body")
    D.text(self, loadText, rightX + self.colW, ly, inv and (tone == "good" and "label" or tone) or "dim", "body", "right")
    if inv then D.bar(self, rightX, self.loadBarY, self.colW, LOAD_BAR_H, full * 100, tone) end

    D.text(self, "Duplo clique: guarda 1", leftX, self.noteY, "dim", "meta")
    D.text(self, D.truncate(self.theirsNote or "Duplo clique: retira 1 (arma: equipa)", self.colW, "meta"),
        rightX, self.noteY, self.theirsNote and "warn" or "dim", "meta")
end

-- Each order's caption, and what the choice in force does.
function NPCZ_InteractWindow:renderOrdersTab(summary)
    local x0 = PAD + CARD_PAD
    local right = self.width - PAD - CARD_PAD
    local descX = x0 + self.orderCaptionW + 3 * (ORDER_SEG_W + SMALL_GAP) + GAP
    for rowIndex, def in ipairs(ORDER_ROWS_DEF) do
        local rowY = self.cardY + CARD_PAD + (rowIndex - 1) * (BTN_H + GAP)
        D.text(self, def.caption, x0, rowY + math.floor((BTN_H - FH_BODY) / 2), "label", "body")
        local now = currentOrder(summary, def.key)
        for _, choice in ipairs(def.choices) do
            if choice[1] == now then
                D.text(self, D.truncate(choice[3], right - descX, "meta"), descX,
                    rowY + math.floor((BTN_H - FH_META) / 2), "label", "meta")
            end
        end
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
