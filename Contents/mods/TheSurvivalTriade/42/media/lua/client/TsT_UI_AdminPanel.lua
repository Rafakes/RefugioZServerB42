-- ============================================================
-- TsT_UI_AdminPanel.lua - Admin panel (missions, daily missions,
-- faction global events, shop, player tampinhas)
-- Mod: The Survival Triade | Build 42
--
-- Hooks into the vanilla admin panel (ISAdminPanelUI), same technique
-- ZonesRefugioZ's ZRZ_AdminPanel.lua uses, so both mods' buttons stack
-- cleanly if installed together. Gated by access level (admin/moderator),
-- matching TsT's own existing convention (see TsT_MissionManager /
-- TsT_Server resetEvent), not ZRZ's admin/gm convention.
-- ============================================================

if isServer() and not isClient() then return end

require "ISUI/AdminPanel/ISAdminPanelUI"
require "ISUI/ISCollapsableWindow"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISComboBox"
require "ISUI/ISButton"
require "TsT_UI_Style"

local S = TsT_Style
require "ISUI/ISLabel"
require "ISUI/ISPanel"

if TsT and TsT._adminPanelUiLoaded then return end
TsT = TsT or {}
TsT._adminPanelUiLoaded = true

local PANEL_W = 940
local PANEL_H = 940

-- ============================================================
-- LAYOUT - single source of truth. Every x/y/w/h below derives from these
-- constants (all multiples of 4); no magic coordinates anywhere in the file.
-- Widths that depend on text are MEASURED, never guessed - that is what used
-- to make labels sit on top of their own fields and buttons clip their text.
-- ============================================================
local PAD        = 12   -- padding inside the content panel
local GAP        = 8    -- gap between widgets on the same row
local GAP_SM     = 4    -- tight gap (button strips)
local GAP_SEC    = 16   -- gap between sections
local ROW_H      = 28   -- one form row (label + field)
local FIELD_H    = 24   -- entry / combo height
local BTN_H      = 28
local BTN_TEXT_PAD = 20 -- horizontal breathing room around a button's caption
local LABEL_COL  = 184  -- label column in stacked forms
local LIST_ROW_H = 56
local HDR_ROW_H  = 24

-- Typographic hierarchy: exactly three roles, one font each.
local FONT_SECTION = S.font.title
local FONT_BODY    = S.font.body
local FONT_META    = S.font.meta

local C_BG = S.c.bg
local C_BORDER = S.c.border
local C_GOLD = S.c.title    -- headings (was gold)
local C_TEXT = S.c.text
local C_LABEL = S.c.muted
local C_MUTED = S.c.dim
local C_TAB_ON = { r = 0.22, g = 0.22, b = 0.30, a = 1 }
local C_TAB_OFF = { r = 0.10, g = 0.10, b = 0.13, a = 1 }
-- One accent for the whole window: selection is gold everywhere, matching the
-- active tab. (It used to be gold on tabs and green on list rows.)
local C_SELECTED_ROW = S.kit and { a = 0.55, r = S.c.border.r, g = S.c.border.g, b = S.c.border.b } or { a = 0.26, r = 0.62, g = 0.50, b = 0.12 }
local C_DIVIDER = S.c.border

local TABS = {
    { id = "missions", title = "Missoes" },
    { id = "daily", title = "Diarias" },
    { id = "events", title = "Eventos Globais" },
    { id = "challenges", title = "Desafios Globais" },
    { id = "shop", title = "Loja" },
    { id = "players", title = "Jogadores" },
}

-- ------------------------------------------------------------
-- Module state (kept across refreshContent() rebuilds, like abaAtiva in
-- TsT_UI_MissionBoard.lua)
-- ------------------------------------------------------------

local abaAtiva = "missions"
local selectedMissionPathId = "survivor"
local selectedDailyPathId = TsT.AdvancedPathIds and TsT.AdvancedPathIds[1] or "combatant"
local selectedMissionId = nil
local selectedDailyId = nil
local selectedShopId = nil
local selectedEventId = nil
-- Flat list: there is one global event pool, no longer one list per path.
local eventsCache = nil
local playersCache = {}
local selectedPlayerUsername = nil
-- "Desafio Global" tab: latest Sync payload from module "TsT_Weekend" (title,
-- description, reward, goal, time limit, active/completed/progress).
local weekendCache = nil
-- "Pesca Global" tab: same shape, from module "TsT_Fishing" (see
-- TsT_FishingEvent.lua) - goal/progress are kg instead of kill count.
local fishingCache = nil
-- "Entrega Global" tab: from module "TsT_Delivery" (TsT_DeliveryEvent.lua) -
-- admin picks the items the community has to hand in.
local deliveryCache = nil
-- "Cacada Global" (NPCs): from module "TsT_NpcHunt" (TsT_NpcHuntEvent.lua).
local npcHuntCache = nil
-- "Agenda" sub-tab: { serverNow, entries } from module "TsT_Schedule".
local scheduleCache = nil

-- Mission/daily form: "create" (blank form) or "edit" (prefilled from the
-- selected row, submit updates it in place instead of adding a new one).
local missionFormMode = "create"
local dailyFormMode = "create"
-- Overrides the KILL/LOOT/MIXED selection for the current form session; nil
-- means "derive from the mission being edited, or default to KILL". Reset
-- to nil whenever the mode/selection changes so a fresh prefill applies.
local missionFormType = nil
local dailyFormType = nil
-- Tier list-filter: nil = "Todos" (show every tier, with headers); an
-- integer restricts the list to just that tier.
local missionTierFilter = nil
local dailyTierFilter = nil

-- ------------------------------------------------------------
-- Small helpers
-- ------------------------------------------------------------

local function halo(player, text, r, g, b)
    if player and player.HaloText then player:HaloText(text, r or 255, g or 255, b or 255) end
end

local function sendAdmin(command, args)
    local player = getPlayer()
    if player and isClient() then
        sendClientCommand(player, "TsT", command, args or {})
    end
end

local function requestEvents()
    sendAdmin("adminRequestEvents", {})
end

-- The "Desafio Global" (weekend challenge) feature is self-contained and
-- talks over its own network module ("TsT_Weekend", see TsT_WeekendEvent.lua)
-- rather than "TsT", so it gets its own send/listen pair instead of reusing
-- sendAdmin()/onAdminServerCommand below.
local function sendWeekendAdmin(command, args)
    local player = getPlayer()
    if player and isClient() then
        sendClientCommand(player, "TsT_Weekend", command, args or {})
    end
end

local function requestWeekendSync()
    sendWeekendAdmin("RequestSync", {})
end

-- Same reasoning as sendWeekendAdmin/requestWeekendSync above: the "Pesca
-- Global" feature (TsT_FishingEvent.lua) is self-contained on its own
-- "TsT_Fishing" module.
local function sendFishingAdmin(command, args)
    local player = getPlayer()
    if player and isClient() then
        sendClientCommand(player, "TsT_Fishing", command, args or {})
    end
end

local function requestFishingSync()
    sendFishingAdmin("RequestSync", {})
end

-- "Entrega Global" feature (TsT_DeliveryEvent.lua), own "TsT_Delivery" module.
local function sendDeliveryAdmin(command, args)
    local player = getPlayer()
    if player and isClient() then
        sendClientCommand(player, "TsT_Delivery", command, args or {})
    end
end

local function requestDeliverySync()
    sendDeliveryAdmin("RequestSync", {})
end

local function sendNpcHuntAdmin(command, args)
    local player = getPlayer()
    if player and isClient() then
        sendClientCommand(player, "TsT_NpcHunt", command, args or {})
    end
end

local function requestNpcHuntSync()
    sendNpcHuntAdmin("RequestSync", {})
end

-- Start / stop pair shared by the three challenge forms: start is the primary
-- action, stop is the destructive one (kit kinds), and stop is greyed out
-- while nothing is running. With the kit the disabled look comes from the
-- button itself; the old literal grey is only the no-kit fallback.
local function styleChallengeButtons(startBtn, stopBtn, active)
    if S.setKind then
        S.setKind(startBtn, "primary")
        S.setKind(stopBtn, "danger")
    end
    if not active then
        stopBtn.enable = false
        if not S.kit then
            stopBtn.backgroundColor = { r = 0.11, g = 0.11, b = 0.13, a = 1 }  -- rzui-lint: ok (visual de reserva sem o kit)
        end
    end
end

-- Parses "Tipo:Qtd, Tipo2:Qtd2" into { {[keyName]=Tipo, count=Qtd}, ... }
local function parseItemList(text, keyName)
    local result = {}
    for chunk in tostring(text or ""):gmatch("[^,]+") do
        local name, count = chunk:match("^%s*([^:]+):%s*(%d+)%s*$")
        if name then
            local entry = { count = tonumber(count) }
            entry[keyName] = name:match("^%s*(.-)%s*$")
            table.insert(result, entry)
        end
    end
    return result
end

-- Reverse of parseItemList: renders { {[keyName]=Tipo, count=Qtd}, ... } back
-- into "Tipo:Qtd, Tipo2:Qtd2" so the edit fields can be pre-filled with the
-- currently selected entry's values instead of always starting blank.
local function formatItemList(items, keyName)
    local parts = {}
    for _, it in ipairs(items or {}) do
        local name = it[keyName]
        local count = it.count
        if name and count then table.insert(parts, tostring(name) .. ":" .. tostring(count)) end
    end
    return table.concat(parts, ", ")
end

local function objectivesSummaryText(objectives)
    objectives = objectives or {}
    local parts = {}
    if objectives.kills then table.insert(parts, "Mortes: " .. tostring(objectives.kills)) end
    for _, it in ipairs(objectives.items or {}) do
        local displayName = (TsT.getItemDisplayName and TsT.getItemDisplayName(it.name)) or tostring(it.name)
        table.insert(parts, displayName .. ":" .. tostring(it.count))
    end
    if #parts == 0 then return "-" end
    return table.concat(parts, ", ")
end

local function rewardSummaryText(rewards)
    rewards = rewards or {}
    local parts = {}
    if (tonumber(rewards.money) or 0) > 0 then table.insert(parts, tostring(rewards.money) .. " tamp.") end
    if (tonumber(rewards.fame) or 0) > 0 then table.insert(parts, tostring(rewards.fame) .. " fama") end
    local itemCount = 0
    for _, it in ipairs(rewards.items or {}) do itemCount = itemCount + (tonumber(it.count) or 1) end
    if itemCount > 0 then table.insert(parts, itemCount .. " item(ns)") end
    if #parts == 0 then return "-" end
    return table.concat(parts, " | ")
end

-- ------------------------------------------------------------
-- Generic widget helpers (label/button/entry + a cursor-based field row so
-- fields never overlap; see renderMissionCrudCore for the layout convention)
-- ------------------------------------------------------------

-- Measured text width. Every layout decision that depends on how long a
-- caption is goes through here instead of assuming a pixel count.
local function textW(text, font)
    local ok, w = pcall(function()
        return getTextManager():MeasureStringX(font or FONT_BODY, tostring(text or ""))
    end)
    return (ok and w) or 0
end

local function snap4(v)
    return math.ceil(v / 4) * 4
end

-- Text utilities. These MUST stay above every widget helper below: a closure
-- (e.g. a listbox's doDrawItem) created earlier in the chunk than a `local
-- function` captures the global name instead, which is nil - that is exactly
-- how the item-search results box ended up throwing on every frame.
local function ellipsizeText(text, font, maxWidth)
    text = tostring(text or "")
    font = font or FONT_BODY
    local tm = getTextManager()
    if tm:MeasureStringX(font, text) <= maxWidth then return text end
    local suffix = "..."
    while #text > 0 and tm:MeasureStringX(font, text .. suffix) > maxWidth do
        text = text:sub(1, #text - 1)
    end
    return text .. suffix
end

local function wrapText(text, maxWidth, font)
    font = font or FONT_BODY
    local tm = getTextManager()
    local lines = {}
    local line = ""
    for word in tostring(text or ""):gmatch("%S+") do
        local test = line == "" and word or (line .. " " .. word)
        if tm:MeasureStringX(font, test) <= maxWidth then
            line = test
        else
            if line ~= "" then table.insert(lines, line) end
            line = word
        end
    end
    if line ~= "" then table.insert(lines, line) end
    return lines
end

local function addLabel(panel, x, y, text, r, g, b, font)
    local lbl = ISLabel:new(x, y, 18, text, r or C_LABEL.r, g or C_LABEL.g, b or C_LABEL.b, 1, font or FONT_BODY, true)
    lbl:initialise()
    panel:addChild(lbl)
    return lbl
end

local function addButton(panel, x, y, w, h, text, onclick)
    local btn = S.button(x, y, w, h, text, panel, onclick)
    btn:initialise()
    panel:addChild(btn)
    return btn
end

-- Button sized to its own caption, so a long label can never be clipped or
-- spill over the next button. Returns the button and the x just past it.
local function addFitButton(panel, x, y, text, onclick, minW, h)
    local w = math.max(minW or 0, snap4(textW(text, FONT_BODY) + BTN_TEXT_PAD))
    local btn = addButton(panel, x, y, w, h or BTN_H, text, onclick)
    return btn, x + w + GAP
end

local function addEntry(panel, x, y, w, h, default)
    local entry = ISTextEntryBox:new(tostring(default or ""), x, y, w, h)
    entry:initialise()
    entry:instantiate()
    panel:addChild(entry)
    return entry
end

local function addDivider(panel, y)
    local line = ISPanel:new(0, y, panel:getWidth(), 1)
    line.backgroundColor = S.c.border
    line.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    line:initialise()
    panel:addChild(line)
end

-- Section header: gold caption + rule underneath. Returns the next free Y.
local function addSection(panel, y, text)
    addLabel(panel, 0, y, text, C_GOLD.r, C_GOLD.g, C_GOLD.b, FONT_SECTION)
    local h = 22
    addDivider(panel, y + h)
    return y + h + GAP + 2
end

local function addHint(panel, y, text)
    addLabel(panel, 0, y, text, C_MUTED.r, C_MUTED.g, C_MUTED.b, FONT_META)
    return y + 18
end

-- "Label: [field]" laid out left to right, with the field starting past the
-- MEASURED label. Returns the widget and the x where the next pair may start.
local function inlineLabel(panel, x, y, labelText)
    addLabel(panel, x, y + 4, labelText, C_LABEL.r, C_LABEL.g, C_LABEL.b, FONT_BODY)
    return x + textW(labelText, FONT_BODY) + GAP
end

local function inlineEntry(panel, x, y, labelText, fieldW, default)
    local fx = inlineLabel(panel, x, y, labelText)
    local entry = addEntry(panel, fx, y, fieldW, FIELD_H, default)
    return entry, fx + fieldW + GAP_SEC
end

-- cursor = { y = startY }. A label that fits the label column sits beside its
-- field; one that does not is stacked ABOVE a full-width field, which is what
-- keeps long captions like "Itens objetivo (Tipo:Qtd,...)" off their own input.
local function fieldRow(panel, cursor, labelText, default, entryW)
    local avail = panel:getWidth()
    if textW(labelText, FONT_BODY) <= LABEL_COL - GAP then
        addLabel(panel, 0, cursor.y + 4, labelText, C_LABEL.r, C_LABEL.g, C_LABEL.b, FONT_BODY)
        local entry = addEntry(panel, LABEL_COL, cursor.y, entryW or (avail - LABEL_COL), FIELD_H, default)
        cursor.y = cursor.y + ROW_H
        return entry
    end
    addLabel(panel, 0, cursor.y, labelText, C_LABEL.r, C_LABEL.g, C_LABEL.b, FONT_BODY)
    cursor.y = cursor.y + 20
    local entry = addEntry(panel, 0, cursor.y, avail, FIELD_H, default)
    cursor.y = cursor.y + ROW_H
    return entry
end

-- Dropdown of advanced profissoes (label = display name, data = pathId),
-- used anywhere a free-text pathId field would otherwise force the admin to
-- know/type the internal id (e.g. "combatente") from memory.
local function addPathCombo(panel, x, y, w, defaultPathId)
    local combo = ISComboBox:new(x, y, w, 24, nil, nil)
    combo:initialise()
    combo:instantiate()
    local selIdx = 1
    for i, pid in ipairs(TsT.AdvancedPathIds) do
        local pathDef = TsT.getPathById(pid)
        combo:addOptionWithData(pathDef and pathDef.nome or pid, pid)
        if pid == defaultPathId then selIdx = i end
    end
    combo.selected = selIdx
    panel:addChild(combo)
    return combo
end

local function getComboPathId(combo)
    return combo:getOptionData(combo.selected)
end

-- Each button is sized to its own caption and the strip wraps when it runs out
-- of width, so a long name ("Mestre Artesao") can no longer be clipped or
-- printed over its neighbour. Returns the Y just below the strip.
local function pathButtonsRow(panel, y, pathIds, selectedId, onSelect)
    local maxW = panel:getWidth()
    local x = 0
    for _, pid in ipairs(pathIds) do
        local label
        if pid == "survivor" then
            label = "Sobrevivente"
        else
            local pathDef = TsT.getPathById(pid)
            label = pathDef and pathDef.nome or pid
        end
        local w = math.max(88, snap4(textW(label, FONT_BODY) + BTN_TEXT_PAD))
        if x > 0 and (x + w) > maxW then
            x = 0
            y = y + BTN_H + GAP_SM
        end
        local btn = addButton(panel, x, y, w, BTN_H, label, function() onSelect(pid) end)
        S.tabButton(btn, S.c.brand, (pid == selectedId))
        x = x + w + GAP_SM
    end
    return y + BTN_H + GAP
end

-- ------------------------------------------------------------
-- Item search (typeahead) used by the objective/reward item fields.
-- getScriptManager():getAllItems() enumerates every known item type; the
-- index is built once and cached, since scanning it is the expensive part -
-- filtering it per keystroke against a handful of cached short strings is
-- cheap by comparison.
-- ------------------------------------------------------------

local itemSearchIndex = nil

local function buildItemSearchIndex()
    if itemSearchIndex then return end
    itemSearchIndex = {}
    pcall(function()
        local sm = getScriptManager()
        if not sm or not sm.getAllItems then return end
        local items = sm:getAllItems()
        if not items then return end
        for i = 0, items:size() - 1 do
            local it = items:get(i)
            if it then
                local fullType = (it.getFullName and it:getFullName()) or (it.getFullType and it:getFullType())
                if fullType and fullType ~= "" then
                    local displayName = tostring((it.getDisplayName and it:getDisplayName()) or fullType)
                    table.insert(itemSearchIndex, {
                        fullType = fullType,
                        name = displayName,
                        nameLower = string.lower(displayName),
                    })
                end
            end
        end
        table.sort(itemSearchIndex, function(a, b) return a.name < b.name end)
    end)
end

local function searchItems(query, maxResults)
    buildItemSearchIndex()
    query = string.lower(tostring(query or ""):match("^%s*(.-)%s*$") or "")
    local results = {}
    if query == "" then return results end
    for _, entry in ipairs(itemSearchIndex) do
        if string.find(entry.nameLower, query, 1, true) or string.find(string.lower(entry.fullType), query, 1, true) then
            table.insert(results, entry)
            if #results >= (maxResults or 12) then break end
        end
    end
    return results
end

-- Shared plumbing: a search box + live results list; onPick(entry) fires
-- when a result is clicked. searchW lets callers reserve space to the right
-- (e.g. for a quantity box). Returns the Y just below the widget.
local function addItemSearchWidget(panel, x, y, w, searchX, searchW, onPick)
    local resultsY = y + FIELD_H + GAP_SM
    local resultsH = 68
    local searchEntry = addEntry(panel, searchX, y, searchW, FIELD_H, "")

    local resultsBox = ISScrollingListBox:new(x, resultsY, w, resultsH)
    resultsBox:initialise()
    resultsBox.itemheight = 20
    resultsBox.drawBorder = true
    resultsBox.borderColor = C_BORDER
    resultsBox.backgroundColor = { r = 0, g = 0, b = 0, a = 0.55 }
    resultsBox.doDrawItem = function(this, yy, item, alt)
        local entry = item.item
        this:drawText(ellipsizeText(tostring(entry.name) .. "   " .. tostring(entry.fullType), FONT_BODY, this.width - 12),
            6, yy + 2, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
        return yy + item.height
    end
    -- Placeholder so the empty results box does not read as a broken gap.
    resultsBox.prerender = function(this)
        ISScrollingListBox.prerender(this)
        if #this.items == 0 then
            this:drawText("Digite para buscar um item...", 6, 4, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_META)
        end
    end
    resultsBox.onMouseDown = function(this, mx, my)
        local row = this:rowAt(mx, my)
        if row == -1 then return end
        local item = this.items[row]
        if not item then return end
        onPick(item.item)
        searchEntry:setText("")
        this:clear()
    end
    panel:addChild(resultsBox)

    local function refreshResults()
        local results = searchItems(searchEntry:getText(), 12)
        resultsBox:clear()
        for _, r in ipairs(results) do resultsBox:addItem(r.name, r) end
    end

    searchEntry.onTextChange = refreshResults
    local origOnOtherKey = searchEntry.onOtherKey
    searchEntry.onOtherKey = function(entry, key)
        if origOnOtherKey then origOnOtherKey(entry, key) end
        refreshResults()
    end

    return searchEntry, resultsY + resultsH
end

-- Search box + qty box + live results list; clicking a result appends
-- "FullType:Qty" (comma-separated) to targetEntry, matching the same
-- "Tipo:Qtd,..." text format parseItemList/formatItemList already use.
-- Returns the Y coordinate just below the widget, for layout chaining.
-- Layout: [Buscar item: (search)] [Qtd: (n)] and the results list underneath.
-- The captions matter: without them the search box and the value field above it
-- read as two identical inputs with no way to tell which does what.
local function addItemPicker(panel, x, y, w, targetEntry)
    local qtyW = 56
    local searchLabelW = textW("Buscar item:", FONT_BODY) + GAP
    local qtyLabelW = textW("Qtd:", FONT_BODY) + GAP
    local searchX = x + searchLabelW
    local searchW = w - searchLabelW - qtyLabelW - qtyW - GAP
    addLabel(panel, x, y + 4, "Buscar item:", C_LABEL.r, C_LABEL.g, C_LABEL.b, FONT_BODY)
    addLabel(panel, searchX + searchW + GAP, y + 4, "Qtd:", C_LABEL.r, C_LABEL.g, C_LABEL.b, FONT_BODY)
    local qtyEntry = addEntry(panel, searchX + searchW + GAP + qtyLabelW, y, qtyW, FIELD_H, "1")

    local _, bottomY = addItemSearchWidget(panel, x, y, w, searchX, searchW, function(entry)
        local qty = math.max(1, math.floor(tonumber(qtyEntry:getText()) or 1))
        local addition = tostring(entry.fullType) .. ":" .. tostring(qty)
        local current = tostring(targetEntry:getText() or "")
        if current:match("^%s*$") then
            targetEntry:setText(addition)
        else
            targetEntry:setText(current .. ", " .. addition)
        end
    end)
    return bottomY
end

-- Search box (no qty) + live results list; clicking a result sets
-- targetEntry to the item's full type outright (for single-item fields,
-- like the shop's "Tipo do item"). If nameEntry is given and currently
-- empty, it gets pre-filled with the item's display name too.
local function addItemPickerSingle(panel, x, y, w, targetEntry, nameEntry)
    local searchLabelW = textW("Buscar item:", FONT_BODY) + GAP
    addLabel(panel, x, y + 4, "Buscar item:", C_LABEL.r, C_LABEL.g, C_LABEL.b, FONT_BODY)
    local _, bottomY = addItemSearchWidget(panel, x, y, w, x + searchLabelW, w - searchLabelW, function(entry)
        targetEntry:setText(tostring(entry.fullType))
        if nameEntry and tostring(nameEntry:getText() or ""):match("^%s*$") then
            nameEntry:setText(tostring(entry.name))
        end
    end)
    return bottomY
end

-- ------------------------------------------------------------
-- Live mission-card preview. Reuses the same field-reading approach as
-- TsT_UI_MissionBoard.lua's renderMissionCard (title/description/objectives/
-- rewards), but as its own small self-contained renderer here rather than
-- exporting the original (which is local to that file). Since :render()
-- runs every frame regardless of clicks, the preview updates live as the
-- admin types - no change-event wiring needed, unlike the item pickers.
-- ------------------------------------------------------------

local function drawPreviewItemIcon(target, itemType, x, y, size)
    local tex = itemType and TsT.getItemIconTexture and TsT.getItemIconTexture(itemType)
    if tex then
        target:drawTextureScaled(tex, x, y, size, size, 1)
        return
    end
    S.quiet(target, x, y, size, size)
end

TsT_AdminPreviewCard = ISPanel:derive("TsT_AdminPreviewCard")

function TsT_AdminPreviewCard:new(x, y, w, h, fieldsGetter)
    local o = ISPanel:new(x, y, w, h)
    setmetatable(o, self)
    self.__index = self
    o.fieldsGetter = fieldsGetter
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    return o
end

function TsT_AdminPreviewCard:render()
    local ok, fields = pcall(self.fieldsGetter)
    if not ok or type(fields) ~= "table" then return end

    local w, h = self:getWidth(), self:getHeight()
    S.frame(self, 0, 0, w, h, 0.85)

    local padX = 12
    local textMaxW = w - padX * 2

    -- Empty fields are drawn muted, so a blank form reads as "nothing typed
    -- yet" rather than as a broken preview.
    local hasTitle = fields.title and fields.title ~= ""
    local title = hasTitle and fields.title or "(sem titulo)"
    local tc = hasTitle and C_GOLD or C_MUTED
    self:drawText("PREVIA DO CARD", padX, 8, C_MUTED.r, C_MUTED.g, C_MUTED.b, 1, FONT_META)
    self:drawText(ellipsizeText(title, FONT_SECTION, textMaxW), padX, 24, tc.r, tc.g, tc.b, 1, FONT_SECTION)

    local y = 48
    local descLines = wrapText(fields.description, textMaxW, FONT_BODY)
    for i = 1, math.min(#descLines, 2) do
        self:drawText(ellipsizeText(descLines[i], FONT_BODY, textMaxW), padX, y, C_LABEL.r, C_LABEL.g, C_LABEL.b, 1, FONT_BODY)
        y = y + 16
    end
    if #descLines == 0 then y = y + 16 end

    y = y + 4
    local objectives = { kills = (fields.kills or 0) > 0 and fields.kills or nil, items = fields.objectiveItems }
    local objText = objectivesSummaryText(objectives)
    local objEmpty = objText == "-"
    self:drawText(ellipsizeText("Objetivo: " .. objText, FONT_META, textMaxW), padX, y,
        objEmpty and C_MUTED.r or 0.85, objEmpty and C_MUTED.g or 0.75, objEmpty and C_MUTED.b or 0.35, 1, FONT_META)
    y = y + 18

    local rewardParts = {}
    if (tonumber(fields.money) or 0) > 0 then table.insert(rewardParts, tostring(fields.money) .. " tamp.") end
    if (tonumber(fields.fame) or 0) > 0 then table.insert(rewardParts, "+" .. tostring(fields.fame) .. " fama") end
    local itemCount = 0
    for _, it in ipairs(fields.rewardItems or {}) do itemCount = itemCount + (tonumber(it.count) or 1) end
    if itemCount > 0 then table.insert(rewardParts, itemCount .. " item(ns)") end
    local rwEmpty = #rewardParts == 0
    local rewardText = rwEmpty and "-" or table.concat(rewardParts, "  |  ")
    self:drawText(ellipsizeText("Recompensa: " .. rewardText, FONT_META, textMaxW), padX, y,
        rwEmpty and C_MUTED.r or 0.80, rwEmpty and C_MUTED.g or 0.80, rwEmpty and C_MUTED.b or 0.80, 1, FONT_META)
    y = y + 20

    local x = padX
    for _, item in ipairs(fields.rewardItems or {}) do
        if x + 22 > w - padX then break end
        drawPreviewItemIcon(self, item.type, x, y, 22)
        x = x + 26
    end
end

-- ------------------------------------------------------------
-- Missions / daily missions tab (same shape, toggled by isDaily)
-- ------------------------------------------------------------

local function collectTiers(list)
    local seen = {}
    local tiers = {}
    for _, m in ipairs(list) do
        local t = tonumber(m.tier)
        if t and not seen[t] then
            seen[t] = true
            table.insert(tiers, t)
        end
    end
    table.sort(tiers)
    return tiers
end

local function getMissionsList(pathId)
    local list = {}
    for _, m in ipairs(TsT.Missions) do
        if m.pathId == pathId then table.insert(list, m) end
    end
    table.sort(list, function(a, b)
        local oa = tonumber(a.order) or tonumber(a.tier) or 0
        local ob = tonumber(b.order) or tonumber(b.tier) or 0
        if oa == ob then return tostring(a.id) < tostring(b.id) end
        return oa < ob
    end)
    return list
end

local function getDailyList(pathId)
    local list = {}
    for _, m in ipairs(TsT.DailyMissions) do
        if m.pathId == pathId then table.insert(list, m) end
    end
    table.sort(list, function(a, b) return tostring(a.id) < tostring(b.id) end)
    return list
end

-- Groups a (already tier/order-sorted) mission list into { isHeader, tier } /
-- { mission } rows, inserting one header right before each new tier value.
-- Survivor missions have no .tier (they use a linear .order instead), so
-- this is a no-op for that path - it only groups advanced-path/daily lists.
local function buildTierGroupedRows(list)
    local rows = {}
    local lastTier = nil
    for _, m in ipairs(list) do
        local tier = tonumber(m.tier)
        if tier and tier ~= lastTier then
            table.insert(rows, { isHeader = true, tier = tier })
            lastTier = tier
        end
        table.insert(rows, { mission = m })
    end
    return rows
end

local function renderMissionCrudCore(cp, isDaily)
    local pathIds = {}
    if not isDaily then table.insert(pathIds, "survivor") end
    for _, p in ipairs(TsT.AdvancedPathIds) do table.insert(pathIds, p) end

    local selPathId = isDaily and selectedDailyPathId or selectedMissionPathId
    if not selPathId then selPathId = pathIds[1] end
    local hasTiers = selPathId ~= "survivor"

    local function selectPath(pid)
        if isDaily then
            selectedDailyPathId = pid; selectedDailyId = nil
            dailyTierFilter = nil; dailyFormMode = "create"; dailyFormType = nil
        else
            selectedMissionPathId = pid; selectedMissionId = nil
            missionTierFilter = nil; missionFormMode = "create"; missionFormType = nil
        end
        if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
    end

    local listY = pathButtonsRow(cp, 0, pathIds, selPathId, selectPath)

    local list = isDaily and getDailyList(selPathId) or getMissionsList(selPathId)
    local tiers = collectTiers(list)
    local maxTier = 0
    for _, t in ipairs(tiers) do maxTier = math.max(maxTier, t) end
    local tierFilter = isDaily and dailyTierFilter or missionTierFilter

    if hasTiers then
        local filterY = listY
        local comboX = inlineLabel(cp, 0, filterY, "Filtrar por tier:")
        local tierFilterCombo = ISComboBox:new(comboX, filterY, 140, FIELD_H, nil, nil)
        tierFilterCombo:initialise()
        tierFilterCombo:instantiate()
        tierFilterCombo:addOptionWithData("Todos", "ALL")
        for _, t in ipairs(tiers) do
            tierFilterCombo:addOptionWithData("Tier " .. t, t)
        end
        local selIdx = 1
        for i = 1, #tierFilterCombo.options do
            local data = tierFilterCombo:getOptionData(i)
            if (data == "ALL" and tierFilter == nil) or data == tierFilter then selIdx = i break end
        end
        tierFilterCombo.selected = selIdx
        tierFilterCombo.onChange = function()
            local data = tierFilterCombo:getOptionData(tierFilterCombo.selected)
            -- NOT "(data == \"ALL\") and nil or data": that idiom only works
            -- as a ternary when the "then" value is truthy. Since nil is
            -- falsy, that form always fell through to "data" - so picking
            -- "Todos" silently set the filter to the STRING "ALL" instead of
            -- nil, which later reached math.max(..., tierFilter or 0, ...)
            -- at the mission form's tier combo and crashed with "__lt not
            -- defined for operand" (comparing a string against numbers).
            local newFilter = nil
            if data ~= "ALL" then newFilter = data end
            if isDaily then dailyTierFilter = newFilter else missionTierFilter = newFilter end
            if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
        end
        cp:addChild(tierFilterCombo)

        addFitButton(cp, comboX + 140 + GAP, filterY, "+ Adicionar Tier", function()
            local newTier = maxTier + 1
            if isDaily then dailyTierFilter = newTier else missionTierFilter = newTier end
            if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
        end, nil, FIELD_H)
        listY = filterY + FIELD_H + GAP
    end

    local filteredList = list
    if tierFilter then
        filteredList = {}
        for _, m in ipairs(list) do
            if tonumber(m.tier) == tierFilter then table.insert(filteredList, m) end
        end
    end
    local rows = buildTierGroupedRows(filteredList)

    local listH = 168
    local listbox = ISScrollingListBox:new(0, listY, cp:getWidth(), listH)
    listbox:initialise()
    listbox.itemheight = LIST_ROW_H
    listbox.drawBorder = true
    listbox.borderColor = C_BORDER
    listbox.backgroundColor = { r = 0, g = 0, b = 0, a = 0.35 }
    listbox.doDrawItem = function(this, y, item, alt)
        local row = item.item
        if row.isHeader then
            S.band(this, 0, y, this.width, item.height)
            this:drawText("TIER " .. tostring(row.tier), 8, y + math.floor((item.height - 14) / 2), C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_BODY)
            return y + item.height
        end
        local m = row.mission
        if m.id == (isDaily and selectedDailyId or selectedMissionId) then
            this:drawRect(0, y, this.width, item.height, C_SELECTED_ROW.a, C_SELECTED_ROW.r, C_SELECTED_ROW.g, C_SELECTED_ROW.b)
        end
        local tag = m.custom and "[custom] " or "[base] "
        local w = this.width - 16
        this:drawText(ellipsizeText(tag .. tostring(m.title or m.id), FONT_BODY, w), 8, y + 4, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
        this:drawText(ellipsizeText(tostring(m.type or "?") .. "  |  " .. objectivesSummaryText(m.objectives), FONT_META, w), 8, y + 22, C_LABEL.r, C_LABEL.g, C_LABEL.b, 1, FONT_META)
        this:drawText(ellipsizeText("Recompensa: " .. rewardSummaryText(m.rewards), FONT_META, w), 8, y + 38, 0.80, 0.72, 0.38, 1, FONT_META)
        return y + item.height
    end
    listbox.onMouseDown = function(this, x, y)
        local row = this:rowAt(x, y)
        if row == -1 then return end
        local item = this.items[row]
        if not item or item.item.isHeader then return end
        local m = item.item.mission
        if isDaily then selectedDailyId = m.id; dailyFormType = nil else selectedMissionId = m.id; missionFormType = nil end
        if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
    end
    for _, row in ipairs(rows) do
        if row.isHeader then
            local headerItem = listbox:addItem("Tier " .. tostring(row.tier), row)
            headerItem.height = HDR_ROW_H
        else
            listbox:addItem(tostring(row.mission.title or row.mission.id), row)
        end
    end
    cp:addChild(listbox)
    if #rows == 0 then
        addLabel(cp, GAP, listY + GAP, "Nenhuma missao neste filtro.", C_MUTED.r, C_MUTED.g, C_MUTED.b, FONT_BODY)
    end

    -- Looked up from the full (unfiltered) list, so a selection survives
    -- switching the tier filter after the fact.
    local selectedId = isDaily and selectedDailyId or selectedMissionId
    local selectedMission = nil
    for _, m in ipairs(list) do
        if m.id == selectedId then selectedMission = m break end
    end

    local actionsY = listY + listH + GAP
    local ax = 0
    local removeBtn
    removeBtn, ax = addFitButton(cp, ax, actionsY, isDaily and "Remover diaria selecionada" or "Remover missao selecionada", function()
        if not selectedId then return end
        sendAdmin(isDaily and "adminRemoveDailyMission" or "adminRemoveMission", { id = selectedId })
    end)
    if not selectedId then
        removeBtn.enable = false
        removeBtn.backgroundColor = { r = 0.11, g = 0.11, b = 0.13, a = 1 }
    end
    local _, ax2 = addFitButton(cp, ax, actionsY, isDaily and "+ Nova diaria" or "+ Nova missao", function()
        if isDaily then dailyFormMode = "create"; dailyFormType = nil else missionFormMode = "create"; missionFormType = nil end
        if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
    end)
    local editBtn = addFitButton(cp, ax2, actionsY, "Editar selecionada", function()
        if not selectedId then return end
        if isDaily then dailyFormMode = "edit"; dailyFormType = nil else missionFormMode = "edit"; missionFormType = nil end
        if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
    end)
    if not selectedId then
        editBtn.enable = false
        editBtn.backgroundColor = { r = 0.11, g = 0.11, b = 0.13, a = 1 }
    end

    local formMode = isDaily and dailyFormMode or missionFormMode
    local editing = (formMode == "edit" and selectedMission) or nil
    if formMode == "edit" and not editing then formMode = "create" end

    local cursor = { y = actionsY + BTN_H + GAP_SEC, rowH = ROW_H }
    local formHeaderText
    if editing then
        formHeaderText = (isDaily and "Editar missao diaria: " or "Editar missao: ") .. tostring(editing.title or editing.id)
    else
        formHeaderText = isDaily and "Nova missao diaria" or "Nova missao"
    end
    cursor.y = addSection(cp, cursor.y, ellipsizeText(formHeaderText, FONT_SECTION, cp:getWidth()))

    local titleEntry = fieldRow(cp, cursor, "Titulo:", editing and editing.title or "")

    -- Type / kills / tier all share one row, each field placed past its own
    -- measured label so none of them can collide.
    local rowY = cursor.y
    local tx = inlineLabel(cp, 0, rowY, "Tipo:")
    local formTypeOverride = isDaily and dailyFormType or missionFormType
    local currentType = formTypeOverride or (editing and editing.type) or "KILL"
    local function setFormType(t)
        if isDaily then dailyFormType = t else missionFormType = t end
        if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
    end
    for _, t in ipairs({ "KILL", "LOOT", "MIXED" }) do
        local w = snap4(textW(t, FONT_BODY) + BTN_TEXT_PAD)
        local b = addButton(cp, tx, rowY, w, FIELD_H, t, function() setFormType(t) end)
        S.tabButton(b, S.c.brand, currentType == t)
        tx = tx + w + GAP_SM
    end

    tx = tx + GAP
    local killsDefault = (editing and editing.objectives and editing.objectives.kills) or 0
    local killsEntry
    killsEntry, tx = inlineEntry(cp, tx, rowY, "Mortes:", 64, tostring(killsDefault))

    local tierOrderWidget
    if hasTiers then
        local cx = inlineLabel(cp, tx, rowY, "Tier:")
        local tierCombo = ISComboBox:new(cx, rowY, 72, FIELD_H, nil, nil)
        tierCombo:initialise()
        tierCombo:instantiate()
        local tierCeil = math.max(maxTier + 1, (editing and tonumber(editing.tier)) or 0, tierFilter or 0, 1)
        for t = 1, tierCeil do tierCombo:addOptionWithData(tostring(t), t) end
        local defaultTier = (editing and tonumber(editing.tier)) or tierFilter or 1
        local tSelIdx = 1
        for i = 1, #tierCombo.options do
            if tierCombo:getOptionData(i) == defaultTier then tSelIdx = i break end
        end
        tierCombo.selected = tSelIdx
        cp:addChild(tierCombo)
        tierOrderWidget = tierCombo
    else
        tierOrderWidget = inlineEntry(cp, tx, rowY, "Ordem:", 64, tostring((editing and editing.order) or ""))
    end
    cursor.y = rowY + ROW_H

    local function getTierOrderValue()
        if tierOrderWidget.getOptionData then return tierOrderWidget:getOptionData(tierOrderWidget.selected) end
        return tonumber(tierOrderWidget:getText())
    end

    local descEntry = fieldRow(cp, cursor, "Descricao:", editing and editing.description or "")

    -- What "Mortes" counts (objectives.killTarget, see TsT_Missions.lua):
    -- zombies, or hostile NPCs of the NPCZ mod. The button flips in place
    -- instead of rebuilding the form, so nothing typed so far is lost.
    local killTarget = { value = (editing and TsT.getMissionKillTarget and TsT.getMissionKillTarget(editing)) or "zombie" }
    local function killTargetCaption()
        return killTarget.value == "npc" and "NPCs hostis" or "Zumbis"
    end
    local targetX = inlineLabel(cp, 0, cursor.y, "Alvo das mortes:")
    local targetBtn
    targetBtn = addButton(cp, targetX, cursor.y, 128, FIELD_H, killTargetCaption(), function()
        killTarget.value = killTarget.value == "npc" and "zombie" or "npc"
        targetBtn:setTitle(killTargetCaption())
    end)
    addLabel(cp, targetX + 128 + GAP, cursor.y + 4, "NPCs hostis exige o mod NPCZ: contam os bandidos de evento, nunca os NPCs do proprio posto.", C_MUTED.r, C_MUTED.g, C_MUTED.b, FONT_META)
    cursor.y = cursor.y + ROW_H

    -- Optional kill zone (objectives.zone, see TsT_Missions.lua): with X, Y
    -- and a radius filled in, only zombies that die inside that circle count
    -- towards "Mortes". Left empty, the mission has no zone - and saving an
    -- edit with these empty removes a zone it had.
    local editZone = editing and TsT.getMissionZone and TsT.getMissionZone(editing) or nil
    local zoneRowY = cursor.y
    local zoneXEntry, zoneYEntry, zoneRadiusEntry, zoneNameEntry, zx
    zoneXEntry, zx = inlineEntry(cp, 0, zoneRowY, "Zona X:", 72, editZone and tostring(math.floor(tonumber(editZone.x))) or "")
    zoneYEntry, zx = inlineEntry(cp, zx, zoneRowY, "Y:", 72, editZone and tostring(math.floor(tonumber(editZone.y))) or "")
    zoneRadiusEntry, zx = inlineEntry(cp, zx, zoneRowY, "Raio:", 56, editZone and tostring(math.floor(tonumber(editZone.radius))) or "")
    zoneNameEntry, zx = inlineEntry(cp, zx, zoneRowY, "Local:", 192, editZone and tostring(editZone.name or "") or "")
    addFitButton(cp, zx, zoneRowY, "Usar minha posicao", function()
        local p = getPlayer()
        if not p then return end
        zoneXEntry:setText(tostring(math.floor(p:getX())))
        zoneYEntry:setText(tostring(math.floor(p:getY())))
        if (tonumber(zoneRadiusEntry:getText()) or 0) <= 0 then zoneRadiusEntry:setText("50") end
    end, nil, FIELD_H)
    cursor.y = zoneRowY + ROW_H
    cursor.y = addHint(cp, cursor.y, "Zona de abate (opcional): com X, Y e raio, so contam as mortes dentro do circulo. Exige \"Mortes\" maior que zero.") + GAP_SM

    -- Optional site (objectives.site, see TsT_Missions.lua): what the server
    -- prepares in the zone above. The button flips in place, like the target.
    local editSite = editing and TsT.getMissionSite and TsT.getMissionSite(editing) or nil
    local siteSpawn = { value = editSite ~= nil and editSite.spawn == true }
    local function siteSpawnCaption()
        return siteSpawn.value and "Sim" or "Nao"
    end
    local siteRowY = cursor.y
    local sx = inlineLabel(cp, 0, siteRowY, "Criar alvos no local:")
    local siteSpawnBtn
    siteSpawnBtn = addButton(cp, sx, siteRowY, 64, FIELD_H, siteSpawnCaption(), function()
        siteSpawn.value = not siteSpawn.value
        siteSpawnBtn:setTitle(siteSpawnCaption())
    end)
    sx = sx + 64 + GAP_SEC
    local siteBagEntry, siteNpcTierEntry
    siteBagEntry, sx = inlineEntry(cp, sx, siteRowY, "Bolsa de loot (0-3):", 48, tostring(editSite and editSite.lootBag or 0))
    siteNpcTierEntry = inlineEntry(cp, sx, siteRowY, "Tier dos bandidos (0-4):", 48, tostring(editSite and editSite.npcTier or 0))
    cursor.y = siteRowY + ROW_H
    cursor.y = addHint(cp, cursor.y, "Local (opcional, exige a zona): \"Sim\" faz o servidor criar na zona os zumbis que faltam - ou, com alvo NPCs, um bando do NPCZ (tier 0 = aleatorio).")
    cursor.y = addHint(cp, cursor.y, "Bolsa: cai onde a ultima morte acontecer, com loot aleatorio (1 pequena, 2 media, 3 grande; 0 = sem bolsa).") + GAP_SM

    local objItemsDefault = (editing and editing.objectives and formatItemList(editing.objectives.items, "name")) or ""
    local objItemsEntry = fieldRow(cp, cursor, "Itens objetivo (Tipo:Qtd, ...)", objItemsDefault)
    cursor.y = addItemPicker(cp, 0, cursor.y, cp:getWidth(), objItemsEntry) + GAP

    local newMoneyEntry, newFameEntry
    if isDaily or selPathId ~= "survivor" then
        local rx
        newMoneyEntry, rx = inlineEntry(cp, 0, cursor.y, "Tampinhas:", 80,
            tostring((editing and editing.rewards and editing.rewards.money) or 0))
        newFameEntry = inlineEntry(cp, rx, cursor.y, "Fama:", 80,
            tostring((editing and editing.rewards and editing.rewards.fame) or 0))
        cursor.y = cursor.y + ROW_H
    end

    local rewardItemsDefault = (editing and editing.rewards and formatItemList(editing.rewards.items, "type")) or ""
    local newRewardItemsEntry = fieldRow(cp, cursor, "Itens de recompensa (Tipo:Qtd, ...)", rewardItemsDefault)
    cursor.y = addItemPicker(cp, 0, cursor.y, cp:getWidth(), newRewardItemsEntry) + GAP

    local submitLabel
    if editing then submitLabel = "Salvar Edicao"
    else submitLabel = isDaily and "Criar Missao Diaria" or "Criar Missao" end

    local function getDraftFields()
        return {
            title = titleEntry:getText(),
            description = descEntry:getText(),
            kills = tonumber(killsEntry:getText()) or 0,
            objectiveItems = parseItemList(objItemsEntry:getText(), "name"),
            money = newMoneyEntry and tonumber(newMoneyEntry:getText()) or 0,
            fame = newFameEntry and tonumber(newFameEntry:getText()) or 0,
            rewardItems = parseItemList(newRewardItemsEntry:getText(), "type"),
        }
    end

    -- Footer: preview card flush with the panel's right edge, submit button
    -- flush with the left, both sharing the same top edge so neither floats.
    local bottomRowY = cursor.y + GAP
    addDivider(cp, bottomRowY - GAP)
    local previewH = 152
    local previewW = math.floor(cp:getWidth() * 0.56 / 4) * 4
    local preview = TsT_AdminPreviewCard:new(cp:getWidth() - previewW, bottomRowY, previewW, previewH, getDraftFields)
    preview:initialise()
    cp:addChild(preview)

    addButton(cp, 0, bottomRowY + previewH - BTN_H, 208, BTN_H, submitLabel, function()
        local payload = {
            pathId = selPathId,
            title = titleEntry:getText(),
            description = descEntry:getText(),
            type = currentType,
            kills = tonumber(killsEntry:getText()) or 0,
            items = parseItemList(objItemsEntry:getText(), "name"),
            rewardItems = parseItemList(newRewardItemsEntry:getText(), "type"),
        }
        if editing then payload.id = editing.id end
        payload.killTarget = killTarget.value

        -- The server validates and clamps these (TsT_AdminManager.lua's
        -- buildObjectives); an incomplete zone is simply not sent.
        local zoneX = tonumber(zoneXEntry:getText())
        local zoneY = tonumber(zoneYEntry:getText())
        local zoneRadius = tonumber(zoneRadiusEntry:getText())
        if zoneX and zoneY and zoneRadius and zoneRadius > 0 then
            payload.zone = { x = zoneX, y = zoneY, radius = zoneRadius, name = zoneNameEntry:getText() }
            -- The site only exists on a zone; the server drops it when
            -- nothing is switched on.
            payload.site = {
                spawn = siteSpawn.value == true,
                lootBag = tonumber(siteBagEntry:getText()) or 0,
                npcTier = tonumber(siteNpcTierEntry:getText()) or 0,
            }
        end

        if isDaily then
            payload.tier = tonumber(getTierOrderValue()) or 1
            payload.money = newMoneyEntry and tonumber(newMoneyEntry:getText()) or 0
            payload.fame = newFameEntry and tonumber(newFameEntry:getText()) or 0
            sendAdmin(editing and "adminEditDailyMission" or "adminAddDailyMission", payload)
        else
            if selPathId == "survivor" then
                payload.order = tonumber(getTierOrderValue())
            else
                payload.tier = tonumber(getTierOrderValue()) or 1
                payload.money = newMoneyEntry and tonumber(newMoneyEntry:getText()) or 0
                payload.fame = newFameEntry and tonumber(newFameEntry:getText()) or 0
            end
            sendAdmin(editing and "adminEditMission" or "adminAddMission", payload)
        end
    end)

    cursor.y = bottomRowY + previewH + 8
end

-- ------------------------------------------------------------
-- Faction global events tab (server-authoritative list, fetched on demand)
-- ------------------------------------------------------------

local function renderEventsTab(cp)
    -- One global pool: the whole list is shown at once, with no path filter.
    local list = eventsCache or {}
    local listY = addSection(cp, 0, "Pool de eventos globais (" .. tostring(#list) .. ")")
    listY = addHint(cp, listY, "Um evento roda por vez para o servidor inteiro, em rotacao sequencial.") + GAP_SM

    local listH = 180
    local listbox = ISScrollingListBox:new(0, listY, cp:getWidth(), listH)
    listbox:initialise()
    listbox.itemheight = LIST_ROW_H
    listbox.drawBorder = true
    listbox.borderColor = C_BORDER
    listbox.backgroundColor = { r = 0, g = 0, b = 0, a = 0.35 }
    listbox.doDrawItem = function(this, y, item, alt)
        local e = item.item
        if e.id == selectedEventId then
            this:drawRect(0, y, this.width, item.height, C_SELECTED_ROW.a, C_SELECTED_ROW.r, C_SELECTED_ROW.g, C_SELECTED_ROW.b)
        end
        local w = this.width - 16
        local tag = (e.custom and "[custom] " or "[base] ")
        local titleText = tag .. tostring(e.title or e.id)
        if e.active then
            this:drawText("EM ANDAMENTO", 8, y + 4, C_GOLD.r, C_GOLD.g, C_GOLD.b, 1, FONT_META)
            this:drawText(ellipsizeText(titleText, FONT_BODY, w - 110), 110, y + 4, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
        else
            this:drawText(ellipsizeText(titleText, FONT_BODY, w), 8, y + 4, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
        end
        this:drawText(ellipsizeText(tostring(e.type or "?") .. "  |  Meta: " .. objectivesSummaryText(e.goal), FONT_META, w), 8, y + 22, C_LABEL.r, C_LABEL.g, C_LABEL.b, 1, FONT_META)
        this:drawText(ellipsizeText("Recompensa: " .. rewardSummaryText(e.rewards), FONT_META, w), 8, y + 38, 0.80, 0.72, 0.38, 1, FONT_META)
        return y + item.height
    end
    listbox.onMouseDown = function(this, x, y)
        local row = this:rowAt(x, y)
        if row == -1 then return end
        local item = this.items[row]
        if not item then return end
        selectedEventId = item.item.id
        if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
    end
    for _, e in ipairs(list) do listbox:addItem(tostring(e.title or e.id), e) end
    cp:addChild(listbox)

    local selectedEvent = nil
    for _, e in ipairs(list) do
        if e.id == selectedEventId then selectedEvent = e break end
    end
    local selectedEventRewards = (selectedEvent and selectedEvent.rewards) or {}

    local actionsY = listY + listH + GAP
    local ax = 0
    local removeBtn
    removeBtn, ax = addFitButton(cp, ax, actionsY, "Remover selecionado", function()
        if not selectedEventId then return end
        sendAdmin("adminRemoveEvent", { id = selectedEventId })
    end)
    local activeBtn = addFitButton(cp, ax, actionsY, "Iniciar agora este evento", function()
        if not selectedEventId then return end
        sendAdmin("adminSetActiveEvent", { id = selectedEventId })
    end)
    if not selectedEventId then
        for _, b in ipairs({ removeBtn, activeBtn }) do
            b.enable = false
            b.backgroundColor = { r = 0.11, g = 0.11, b = 0.13, a = 1 }
        end
    end

    local cursor = { y = actionsY + BTN_H + GAP_SEC, rowH = ROW_H }
    cursor.y = addSection(cp, cursor.y, "Recompensa do evento selecionado")
    cursor.y = addHint(cp, cursor.y, selectedEvent and tostring(selectedEvent.title or selectedEvent.id) or "(nenhum evento selecionado)") + GAP_SM

    local rx
    local moneyEntry, fameEntry
    moneyEntry, rx = inlineEntry(cp, 0, cursor.y, "Tampinhas:", 80, tostring(selectedEventRewards.money or 0))
    fameEntry, rx = inlineEntry(cp, rx, cursor.y, "Fama:", 80, tostring(selectedEventRewards.fame or 0))
    addFitButton(cp, rx, cursor.y, "Aplicar recompensa", function()
        if not selectedEventId then return end
        sendAdmin("adminSetEventReward", { id = selectedEventId, money = tonumber(moneyEntry:getText()) or 0, fame = tonumber(fameEntry:getText()) or 0 })
    end, nil, FIELD_H)
    cursor.y = cursor.y + ROW_H + GAP

    cursor.y = addSection(cp, cursor.y, "Novo evento global")
    cursor.y = addHint(cp, cursor.y, "Entra no pool e sera sorteado pela rotacao sequencial.") + GAP_SM

    local titleEntry = fieldRow(cp, cursor, "Titulo:", "")
    local descEntry = fieldRow(cp, cursor, "Descricao:", "")

    local rowY = cursor.y
    local tx = inlineLabel(cp, 0, rowY, "Tipo:")
    local typeState = { value = "KILL" }
    local typeBtns = {}
    for _, t in ipairs({ "KILL", "LOOT", "MIXED" }) do
        local w = snap4(textW(t, FONT_BODY) + BTN_TEXT_PAD)
        local b = addButton(cp, tx, rowY, w, FIELD_H, t, function()
            typeState.value = t
            for tt, bb in pairs(typeBtns) do
                S.tabButton(bb, S.c.brand, (tt == t))
            end
        end)
        S.tabButton(b, S.c.brand, (t == typeState.value))
        typeBtns[t] = b
        tx = tx + w + GAP_SM
    end
    local killsEntry = inlineEntry(cp, tx + GAP, rowY, "Mortes:", 64, "0")
    cursor.y = rowY + ROW_H

    local itemsEntry = fieldRow(cp, cursor, "Itens meta (Tipo:Qtd, ...)", "")
    cursor.y = addItemPicker(cp, 0, cursor.y, cp:getWidth(), itemsEntry) + GAP

    local newMoneyEntry, newFameEntry
    newMoneyEntry, rx = inlineEntry(cp, 0, cursor.y, "Tampinhas:", 80, "0")
    newFameEntry = inlineEntry(cp, rx, cursor.y, "Fama:", 80, "0")
    cursor.y = cursor.y + ROW_H + GAP_SM

    addFitButton(cp, 0, cursor.y, "Criar evento global", function()
        sendAdmin("adminAddEvent", {
            title = titleEntry:getText(),
            description = descEntry:getText(),
            type = typeState.value,
            kills = tonumber(killsEntry:getText()) or 0,
            items = parseItemList(itemsEntry:getText(), "name"),
            money = tonumber(newMoneyEntry:getText()) or 0,
            fame = tonumber(newFameEntry:getText()) or 0,
        })
    end)
end

-- ------------------------------------------------------------
-- "Desafio Global" tab (the standalone admin-controlled kill challenge from
-- TsT_WeekendEvent.lua - a single event, not a pool, so this is a status +
-- edit form rather than a list like renderEventsTab above).
-- ------------------------------------------------------------

local function formatDurationHM(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    if h > 0 then return h .. "h" .. string.format("%02d", m) .. "m" end
    return m .. "m"
end

-- Splits the server's flat rewardItems list (each entry already carrying its
-- own top3Only boolean) into the two pools the form below edits separately.
local function splitWeekendRewardItems(rewardItems)
    local general, top3Only = {}, {}
    for _, it in ipairs(rewardItems or {}) do
        table.insert(it.top3Only and top3Only or general, it)
    end
    return general, top3Only
end

-- One labeled group of reward-item rows (icon + name + qty) inside "Itens de
-- premiacao configurados". Returns the y just below what it drew, or the
-- same y unchanged if the group is empty (so an event with only top3Only
-- items does not leave a dangling empty "Geral" header, and vice versa).
local function drawWeekendRewardGroup(cp, y, heading, items, color)
    if #items == 0 then return y end
    addLabel(cp, 0, y, heading, color.r, color.g, color.b, FONT_META)
    y = y + 18
    local x = 0
    local rowTop = y
    for _, it in ipairs(items) do
        local label = ((TsT.getItemDisplayName and TsT.getItemDisplayName(it.type)) or tostring(it.type)) .. " x" .. tostring(it.count or 1)
        drawPreviewItemIcon(cp, it.type, x, rowTop, 22)
        addLabel(cp, x + 26, rowTop + 3, ellipsizeText(label, FONT_META, 170), C_LABEL.r, C_LABEL.g, C_LABEL.b, FONT_META)
        x = x + 26 + 170 + GAP
        if x + 196 > cp:getWidth() then x = 0; rowTop = rowTop + 26 end
    end
    return rowTop + 26 + GAP_SM
end

local function renderWeekendTab(cp)
    local w = weekendCache or {
        active = false, completed = false, progress = 0, goal = 3000,
        title = "Desafio Global", description = "", rewardDescription = "",
        rewardItems = {}, timeLimitHours = 0, timeRemaining = 0, minKillsForReward = 0,
    }
    local generalRewardItems, top3RewardItems = splitWeekendRewardItems(w.rewardItems)

    local y = addSection(cp, 0, "Status: " .. ellipsizeText(w.title or "Desafio Global", FONT_SECTION, cp:getWidth() - 160))
    local statusText
    if w.active and w.completed then statusText = "EM ANDAMENTO - meta atingida, aguardando o admin encerrar"
    elseif w.active then statusText = "EM ANDAMENTO"
    else statusText = "PARADO" end
    y = addHint(cp, y, statusText)
    -- stopCycle() deliberately does not clear state.progress (so an admin who
    -- stopped it early can still see how far it got) - but left unlabeled,
    -- that leftover number reads as if a fresh "Iniciar desafio" would
    -- continue from it, when startCycle() actually always resets to 0.
    if w.active then
        y = addHint(cp, y, "Progresso: " .. tostring(w.progress or 0) .. " / " .. tostring(w.goal or 0) .. " zumbis")
    else
        y = addHint(cp, y, "Progresso do ultimo ciclo: " .. tostring(w.progress or 0) .. " / " .. tostring(w.goal or 0) .. " zumbis (zera ao iniciar de novo)")
    end
    if (w.timeLimitHours or 0) > 0 then
        y = addHint(cp, y, "Tempo restante: " .. (w.active and formatDurationHM(w.timeRemaining) or "-") .. " (limite: " .. tostring(w.timeLimitHours) .. "h)")
    end
    if w.scheduledStart and w.scheduledStart ~= "" then
        local repeatTxt = ((w.repeatDays or 0) > 0) and (" - repete a cada " .. tostring(w.repeatDays) .. " dia(s)") or ""
        y = addHint(cp, y, "Inicio programado: " .. w.scheduledStart .. repeatTxt .. " (inicia sozinho e aparece no calendario do mod Eventos)")
    end
    if (w.xpBonusAdd or 0) > 0 and (w.xpBonusHours or 0) > 0 then
        y = addHint(cp, y, "Premio extra: bonus de XP +" .. tostring(w.xpBonusAdd) .. " em todas as habilidades por " .. tostring(w.xpBonusHours) .. "h quando a meta for atingida.")
    end
    if (w.minKillsForReward or 0) > 0 then
        y = addHint(cp, y, "Requisito de premiacao: minimo de " .. tostring(w.minKillsForReward) .. " kills pessoais no ciclo.")
    end
    y = y + GAP

    local ax = 0
    local startBtn
    startBtn, ax = addFitButton(cp, ax, y, w.active and "Reiniciar desafio agora" or "Iniciar desafio", function()
        sendWeekendAdmin("AdminStart", {})
    end)
    local stopBtn = addFitButton(cp, ax, y, "Encerrar desafio", function()
        sendWeekendAdmin("AdminStop", {})
    end)
    styleChallengeButtons(startBtn, stopBtn, w.active)
    y = y + BTN_H + GAP_SEC

    if #(w.rewardItems or {}) > 0 then
        y = addSection(cp, y, "Itens de premiacao configurados")
        y = drawWeekendRewardGroup(cp, y, "GERAL (todos que contribuirem):", generalRewardItems, C_LABEL)
        y = drawWeekendRewardGroup(cp, y, "TOP 3 (so os 3 maiores contribuintes):", top3RewardItems, C_GOLD)
        y = y + GAP_SM
    end

    y = addSection(cp, y, "Configurar desafio")
    y = addHint(cp, y, "Salvar aplica na hora; a meta e o tempo limite so valem para o desafio em andamento se ainda nao tiver sido concluido.") + GAP_SM

    local cursor = { y = y, rowH = ROW_H }
    local titleEntry = fieldRow(cp, cursor, "Nome:", w.title or "")
    local descEntry = fieldRow(cp, cursor, "Descricao:", w.description or "")
    local rewardDescEntry = fieldRow(cp, cursor, "Descricao da premiacao:", w.rewardDescription or "")

    local rx
    local goalEntry, timeLimitEntry
    goalEntry, rx = inlineEntry(cp, 0, cursor.y, "Meta de mortes:", 96, tostring(w.goal or 3000))
    timeLimitEntry = inlineEntry(cp, rx, cursor.y, "Tempo limite (h, 0 = sem limite):", 64, tostring(w.timeLimitHours or 0))
    cursor.y = cursor.y + ROW_H

    local minKillsEntry = inlineEntry(cp, 0, cursor.y, "Mortes minimas para premiacao (0 = sem minimo):", 64, tostring(w.minKillsForReward or 0))
    cursor.y = cursor.y + ROW_H
    local scheduleEntry = inlineEntry(cp, 0, cursor.y, "Inicio programado (AAAA-MM-DD HH:MM, horario do servidor):", 150, w.scheduledStart or "")
    cursor.y = cursor.y + ROW_H
    local repeatEntry = inlineEntry(cp, 0, cursor.y, "Repetir a cada (dias, 0 = nao repete; 7 = toda semana):", 64, tostring(w.repeatDays or 0))
    cursor.y = cursor.y + ROW_H
    local xpAddEntry, xpRx = inlineEntry(cp, 0, cursor.y, "Premio: bonus de XP se atingir a meta (+, ex. 0.2; 0 = sem):", 64, tostring(w.xpBonusAdd or 0))
    local xpHoursEntry = inlineEntry(cp, xpRx, cursor.y, "por (horas):", 64, tostring(w.xpBonusHours or 48))
    cursor.y = cursor.y + ROW_H

    -- Two independent pools instead of one field with an inline flag: picking
    -- an item always goes into whichever field's own picker was used, so
    -- there is no shared on/off toggle state to forget to flip (that mixup
    -- is exactly what silently dropped a "top 3" item into the general pool
    -- before). Both fields reuse the same Tipo:Qtd item picker every other
    -- reward-item field in this file already uses.
    cursor.y = addSection(cp, cursor.y, "Itens de premiacao - GERAL")
    cursor.y = addHint(cp, cursor.y, "Vale para todos que contribuirem no ciclo.") + GAP_SM
    local generalItemsDefault = formatItemList(generalRewardItems, "type")
    local generalItemsEntry = fieldRow(cp, cursor, "Itens (Tipo:Qtd, ...)", generalItemsDefault)
    cursor.y = addItemPicker(cp, 0, cursor.y, cp:getWidth(), generalItemsEntry) + GAP

    cursor.y = addSection(cp, cursor.y, "Itens de premiacao - TOP 3")
    cursor.y = addHint(cp, cursor.y, "Vale apenas para os 3 contribuintes com mais kills no ciclo (ver aba Ranking do desafio).") + GAP_SM
    local top3ItemsDefault = formatItemList(top3RewardItems, "type")
    local top3ItemsEntry = fieldRow(cp, cursor, "Itens (Tipo:Qtd, ...)", top3ItemsDefault)
    cursor.y = addItemPicker(cp, 0, cursor.y, cp:getWidth(), top3ItemsEntry) + GAP

    addFitButton(cp, 0, cursor.y, "Salvar configuracao", function()
        local rewardItems = {}
        for _, it in ipairs(parseItemList(generalItemsEntry:getText(), "type")) do
            table.insert(rewardItems, { type = it.type, count = it.count, top3Only = false })
        end
        for _, it in ipairs(parseItemList(top3ItemsEntry:getText(), "type")) do
            table.insert(rewardItems, { type = it.type, count = it.count, top3Only = true })
        end
        sendWeekendAdmin("AdminSetConfig", {
            title = titleEntry:getText(),
            description = descEntry:getText(),
            rewardDescription = rewardDescEntry:getText(),
            goal = tonumber(goalEntry:getText()) or 0,
            timeLimitHours = tonumber(timeLimitEntry:getText()) or 0,
            minKillsForReward = tonumber(minKillsEntry:getText()) or 0,
            scheduledStart = scheduleEntry:getText(),
            repeatDays = tonumber(repeatEntry:getText()) or 0,
            xpBonusAdd = tonumber(xpAddEntry:getText()) or 0,
            xpBonusHours = tonumber(xpHoursEntry:getText()) or 0,
            rewardItems = rewardItems,
        })
    end)
    cursor.y = cursor.y + BTN_H + GAP
end

-- ------------------------------------------------------------
-- "Pesca Global" tab (TsT_FishingEvent.lua - same standalone-challenge shape
-- as "Desafio Global" above, goal/progress in kg of fish caught instead of
-- kill count). Reuses splitWeekendRewardItems/drawWeekendRewardGroup as-is:
-- both operate on a generic {type,count,top3Only} list with no kills-specific
-- assumption baked in.
-- ------------------------------------------------------------

local function renderFishingTab(cp)
    local f = fishingCache or {
        active = false, completed = false, progress = 0, goal = 60,
        title = "Torneio de Pesca", description = "", rewardDescription = "",
        rewardItems = {}, timeLimitHours = 0, timeRemaining = 0, minWeightForReward = 0,
    }
    local generalRewardItems, top3RewardItems = splitWeekendRewardItems(f.rewardItems)

    -- goal <= 0 means "sem meta" (torneio guiado so por tempo/admin - see
    -- TsT_FishingEvent.lua's applyConfig/registrarCaptura/closeCycle).
    local hasGoal = (f.goal or 0) > 0

    local y = addSection(cp, 0, "Status: " .. ellipsizeText(f.title or "Torneio de Pesca", FONT_SECTION, cp:getWidth() - 160))
    local statusText
    if f.active and f.completed then statusText = "EM ANDAMENTO - meta atingida, aguardando o admin encerrar"
    elseif f.active then statusText = "EM ANDAMENTO"
    else statusText = "PARADO" end
    y = addHint(cp, y, statusText)
    if hasGoal then
        if f.active then
            y = addHint(cp, y, "Progresso: " .. string.format("%.2f", f.progress or 0) .. " / " .. tostring(f.goal or 0) .. " kg")
        else
            y = addHint(cp, y, "Progresso do ultimo ciclo: " .. string.format("%.2f", f.progress or 0) .. " / " .. tostring(f.goal or 0) .. " kg (zera ao iniciar de novo)")
        end
    else
        y = addHint(cp, y, "Sem meta de peso - encerra por tempo limite ou pelo admin. Total pescado" ..
            (f.active and "" or " do ultimo ciclo") .. ": " .. string.format("%.2f", f.progress or 0) .. " kg")
    end
    if (f.timeLimitHours or 0) > 0 then
        y = addHint(cp, y, "Tempo restante: " .. (f.active and formatDurationHM(f.timeRemaining) or "-") .. " (limite: " .. tostring(f.timeLimitHours) .. "h)")
    end
    if f.scheduledStart and f.scheduledStart ~= "" then
        local repeatTxt = ((f.repeatDays or 0) > 0) and (" - repete a cada " .. tostring(f.repeatDays) .. " dia(s)") or ""
        y = addHint(cp, y, "Inicio programado: " .. f.scheduledStart .. repeatTxt .. " (inicia sozinho e aparece no calendario do mod Eventos)")
    end
    if (f.xpBonusAdd or 0) > 0 and (f.xpBonusHours or 0) > 0 then
        y = addHint(cp, y, "Premio extra: bonus de XP +" .. tostring(f.xpBonusAdd) .. " em todas as habilidades por " .. tostring(f.xpBonusHours) .. "h quando a meta for atingida.")
    end
    if (f.minWeightForReward or 0) > 0 then
        y = addHint(cp, y, "Requisito de premiacao: minimo de " .. string.format("%.2f", f.minWeightForReward) .. "kg pessoais no ciclo.")
    end
    if f.cycleRecordWeight then
        local r = f.cycleRecordWeight
        y = addHint(cp, y, "Peixe mais pesado: " .. tostring(r.username or "?") .. " - " .. tostring(r.species or "Peixe") ..
            " (" .. string.format("%.2f", r.weightKg or 0) .. "kg)")
    end
    if f.cycleRecordLength then
        local r = f.cycleRecordLength
        y = addHint(cp, y, "Peixe mais comprido: " .. tostring(r.username or "?") .. " - " .. tostring(r.species or "Peixe") ..
            " (" .. tostring(r.lengthCm or 0) .. "cm)")
    end
    y = y + GAP

    local ax = 0
    local startBtn
    startBtn, ax = addFitButton(cp, ax, y, f.active and "Reiniciar torneio agora" or "Iniciar torneio", function()
        sendFishingAdmin("AdminStart", {})
    end)
    local stopBtn = addFitButton(cp, ax, y, "Encerrar torneio", function()
        sendFishingAdmin("AdminStop", {})
    end)
    styleChallengeButtons(startBtn, stopBtn, f.active)
    y = y + BTN_H + GAP_SEC

    if #(f.rewardItems or {}) > 0 then
        y = addSection(cp, y, "Itens de premiacao configurados")
        y = drawWeekendRewardGroup(cp, y, "GERAL (todos que contribuirem):", generalRewardItems, C_LABEL)
        y = drawWeekendRewardGroup(cp, y, "TOP 3 (so os 3 maiores contribuintes em kg):", top3RewardItems, C_GOLD)
        y = y + GAP_SM
    end

    y = addSection(cp, y, "Configurar torneio")
    y = addHint(cp, y, "Salvar aplica na hora; a meta e o tempo limite so valem para o torneio em andamento se ainda nao tiver sido concluido.") + GAP_SM
    y = addHint(cp, y, "Meta de peso 0 = sem meta: o torneio vira so ranking, encerrado por tempo limite ou pelo admin - a premiacao sai no encerramento.") + GAP_SM

    local cursor = { y = y, rowH = ROW_H }
    local titleEntry = fieldRow(cp, cursor, "Nome:", f.title or "")
    local descEntry = fieldRow(cp, cursor, "Descricao:", f.description or "")
    local rewardDescEntry = fieldRow(cp, cursor, "Descricao da premiacao:", f.rewardDescription or "")

    local rx
    local goalEntry, timeLimitEntry
    goalEntry, rx = inlineEntry(cp, 0, cursor.y, "Meta de peso (kg, 0 = sem meta):", 96, tostring(f.goal or 60))
    timeLimitEntry = inlineEntry(cp, rx, cursor.y, "Tempo limite (h, 0 = sem limite):", 64, tostring(f.timeLimitHours or 0))
    cursor.y = cursor.y + ROW_H

    local minWeightEntry = inlineEntry(cp, 0, cursor.y, "Peso minimo pessoal para premiacao (kg, 0 = sem minimo):", 64, tostring(f.minWeightForReward or 0))
    cursor.y = cursor.y + ROW_H
    local scheduleEntry = inlineEntry(cp, 0, cursor.y, "Inicio programado (AAAA-MM-DD HH:MM, horario do servidor):", 150, f.scheduledStart or "")
    cursor.y = cursor.y + ROW_H
    local repeatEntry = inlineEntry(cp, 0, cursor.y, "Repetir a cada (dias, 0 = nao repete; 7 = toda semana):", 64, tostring(f.repeatDays or 0))
    cursor.y = cursor.y + ROW_H
    local xpAddEntry, xpRx = inlineEntry(cp, 0, cursor.y, "Premio: bonus de XP se atingir a meta (+, ex. 0.2; 0 = sem):", 64, tostring(f.xpBonusAdd or 0))
    local xpHoursEntry = inlineEntry(cp, xpRx, cursor.y, "por (horas):", 64, tostring(f.xpBonusHours or 48))
    cursor.y = cursor.y + ROW_H

    cursor.y = addSection(cp, cursor.y, "Itens de premiacao - GERAL")
    cursor.y = addHint(cp, cursor.y, "Vale para todos que contribuirem no ciclo.") + GAP_SM
    local generalItemsDefault = formatItemList(generalRewardItems, "type")
    local generalItemsEntry = fieldRow(cp, cursor, "Itens (Tipo:Qtd, ...)", generalItemsDefault)
    cursor.y = addItemPicker(cp, 0, cursor.y, cp:getWidth(), generalItemsEntry) + GAP

    cursor.y = addSection(cp, cursor.y, "Itens de premiacao - TOP 3")
    cursor.y = addHint(cp, cursor.y, "Vale apenas para os 3 contribuintes com mais kg pescados no ciclo (ver aba Ranking do torneio).") + GAP_SM
    local top3ItemsDefault = formatItemList(top3RewardItems, "type")
    local top3ItemsEntry = fieldRow(cp, cursor, "Itens (Tipo:Qtd, ...)", top3ItemsDefault)
    cursor.y = addItemPicker(cp, 0, cursor.y, cp:getWidth(), top3ItemsEntry) + GAP

    addFitButton(cp, 0, cursor.y, "Salvar configuracao", function()
        local rewardItems = {}
        for _, it in ipairs(parseItemList(generalItemsEntry:getText(), "type")) do
            table.insert(rewardItems, { type = it.type, count = it.count, top3Only = false })
        end
        for _, it in ipairs(parseItemList(top3ItemsEntry:getText(), "type")) do
            table.insert(rewardItems, { type = it.type, count = it.count, top3Only = true })
        end
        sendFishingAdmin("AdminSetConfig", {
            title = titleEntry:getText(),
            description = descEntry:getText(),
            rewardDescription = rewardDescEntry:getText(),
            goal = tonumber(goalEntry:getText()) or 0,
            timeLimitHours = tonumber(timeLimitEntry:getText()) or 0,
            minWeightForReward = tonumber(minWeightEntry:getText()) or 0,
            scheduledStart = scheduleEntry:getText(),
            repeatDays = tonumber(repeatEntry:getText()) or 0,
            xpBonusAdd = tonumber(xpAddEntry:getText()) or 0,
            xpBonusHours = tonumber(xpHoursEntry:getText()) or 0,
            rewardItems = rewardItems,
        })
    end)
    cursor.y = cursor.y + BTN_H + GAP
end

-- ------------------------------------------------------------
-- "Entrega Global" tab (TsT_DeliveryEvent.lua): the admin configures WHICH
-- items the community must deliver (Tipo:Qtd list) plus the reward, then
-- starts/stops the event. Same status + form shape as the tabs above.
-- ------------------------------------------------------------

local function renderDeliveryTab(cp)
    local d = deliveryCache or {
        active = false, completed = false, progress = 0, goal = 0,
        title = "Entrega Global", description = "", rewardDescription = "",
        requiredItems = {}, rewardItems = {}, timeLimitHours = 0, timeRemaining = 0,
        minDeliveredForReward = 0,
    }
    local generalRewardItems, top3RewardItems = splitWeekendRewardItems(d.rewardItems)

    local y = addSection(cp, 0, "Status: " .. ellipsizeText(d.title or "Entrega Global", FONT_SECTION, cp:getWidth() - 160))
    local statusText
    if d.active and d.completed then statusText = "EM ANDAMENTO - tudo entregue, aguardando o admin encerrar"
    elseif d.active then statusText = "EM ANDAMENTO"
    else statusText = "PARADO" end
    y = addHint(cp, y, statusText)
    y = addHint(cp, y, (d.active and "Progresso: " or "Progresso do ultimo ciclo: ") ..
        tostring(d.progress or 0) .. " / " .. tostring(d.goal or 0) .. " itens" .. (d.active and "" or " (zera ao iniciar de novo)"))
    for _, row in ipairs(d.requiredItems or {}) do
        local name = (TsT.getItemDisplayName and TsT.getItemDisplayName(row.type)) or tostring(row.type)
        y = addHint(cp, y, "  " .. name .. ": " .. tostring(row.delivered or 0) .. " / " .. tostring(row.count or 0))
    end
    if (d.timeLimitHours or 0) > 0 then
        y = addHint(cp, y, "Tempo restante: " .. (d.active and formatDurationHM(d.timeRemaining) or "-") .. " (limite: " .. tostring(d.timeLimitHours) .. "h)")
    end
    if d.scheduledStart and d.scheduledStart ~= "" then
        local repeatTxt = ((d.repeatDays or 0) > 0) and (" - repete a cada " .. tostring(d.repeatDays) .. " dia(s)") or ""
        y = addHint(cp, y, "Inicio programado: " .. d.scheduledStart .. repeatTxt .. " (inicia sozinho e aparece no calendario do mod Eventos)")
    end
    if (d.xpBonusAdd or 0) > 0 and (d.xpBonusHours or 0) > 0 then
        y = addHint(cp, y, "Premio extra: bonus de XP +" .. tostring(d.xpBonusAdd) .. " em todas as habilidades por " .. tostring(d.xpBonusHours) .. "h quando a meta for atingida.")
    end
    if (d.minDeliveredForReward or 0) > 0 then
        y = addHint(cp, y, "Requisito de premiacao: minimo de " .. tostring(d.minDeliveredForReward) .. " itens entregues pessoalmente no ciclo.")
    end
    y = y + GAP

    local ax = 0
    local startBtn
    startBtn, ax = addFitButton(cp, ax, y, d.active and "Reiniciar entrega agora" or "Iniciar entrega", function()
        sendDeliveryAdmin("AdminStart", {})
    end)
    local stopBtn = addFitButton(cp, ax, y, "Encerrar entrega", function()
        sendDeliveryAdmin("AdminStop", {})
    end)
    styleChallengeButtons(startBtn, stopBtn, d.active)
    y = y + BTN_H + GAP_SEC

    if #(d.rewardItems or {}) > 0 then
        y = addSection(cp, y, "Itens de premiacao configurados")
        y = drawWeekendRewardGroup(cp, y, "GERAL (todos que contribuirem):", generalRewardItems, C_LABEL)
        y = drawWeekendRewardGroup(cp, y, "TOP 3 (so os 3 que mais entregaram):", top3RewardItems, C_GOLD)
        y = y + GAP_SM
    end

    y = addSection(cp, y, "Configurar entrega")
    y = addHint(cp, y, "Salvar aplica na hora. Mudar os itens pedidos no meio do ciclo mantem o que ja foi entregue de cada tipo.") + GAP_SM

    local cursor = { y = y, rowH = ROW_H }
    local titleEntry = fieldRow(cp, cursor, "Nome:", d.title or "")
    local descEntry = fieldRow(cp, cursor, "Descricao:", d.description or "")
    local rewardDescEntry = fieldRow(cp, cursor, "Descricao da premiacao:", d.rewardDescription or "")

    local timeLimitEntry = inlineEntry(cp, 0, cursor.y, "Tempo limite (h, 0 = sem limite):", 64, tostring(d.timeLimitHours or 0))
    cursor.y = cursor.y + ROW_H
    local minEntry = inlineEntry(cp, 0, cursor.y, "Itens minimos entregues para premiacao (0 = sem minimo):", 64, tostring(d.minDeliveredForReward or 0))
    cursor.y = cursor.y + ROW_H
    local scheduleEntry = inlineEntry(cp, 0, cursor.y, "Inicio programado (AAAA-MM-DD HH:MM, horario do servidor):", 150, d.scheduledStart or "")
    cursor.y = cursor.y + ROW_H
    local repeatEntry = inlineEntry(cp, 0, cursor.y, "Repetir a cada (dias, 0 = nao repete; 7 = toda semana):", 64, tostring(d.repeatDays or 0))
    cursor.y = cursor.y + ROW_H
    local xpAddEntry, xpRx = inlineEntry(cp, 0, cursor.y, "Premio: bonus de XP se atingir a meta (+, ex. 0.2; 0 = sem):", 64, tostring(d.xpBonusAdd or 0))
    local xpHoursEntry = inlineEntry(cp, xpRx, cursor.y, "por (horas):", 64, tostring(d.xpBonusHours or 48))
    cursor.y = cursor.y + ROW_H

    cursor.y = addSection(cp, cursor.y, "Itens a ENTREGAR")
    cursor.y = addHint(cp, cursor.y, "Escolha cada item e a quantidade total que a comunidade precisa entregar.") + GAP_SM
    local requiredDefault = formatItemList(d.requiredItems or {}, "type")
    local requiredEntry = fieldRow(cp, cursor, "Itens (Tipo:Qtd, ...)", requiredDefault)
    cursor.y = addItemPicker(cp, 0, cursor.y, cp:getWidth(), requiredEntry) + GAP

    cursor.y = addSection(cp, cursor.y, "Itens de premiacao - GERAL")
    cursor.y = addHint(cp, cursor.y, "Vale para todos que contribuirem no ciclo.") + GAP_SM
    local generalItemsEntry = fieldRow(cp, cursor, "Itens (Tipo:Qtd, ...)", formatItemList(generalRewardItems, "type"))
    cursor.y = addItemPicker(cp, 0, cursor.y, cp:getWidth(), generalItemsEntry) + GAP

    cursor.y = addSection(cp, cursor.y, "Itens de premiacao - TOP 3")
    cursor.y = addHint(cp, cursor.y, "Vale apenas para os 3 jogadores que mais entregaram itens no ciclo.") + GAP_SM
    local top3ItemsEntry = fieldRow(cp, cursor, "Itens (Tipo:Qtd, ...)", formatItemList(top3RewardItems, "type"))
    cursor.y = addItemPicker(cp, 0, cursor.y, cp:getWidth(), top3ItemsEntry) + GAP

    addFitButton(cp, 0, cursor.y, "Salvar configuracao", function()
        local rewardItems = {}
        for _, it in ipairs(parseItemList(generalItemsEntry:getText(), "type")) do
            table.insert(rewardItems, { type = it.type, count = it.count, top3Only = false })
        end
        for _, it in ipairs(parseItemList(top3ItemsEntry:getText(), "type")) do
            table.insert(rewardItems, { type = it.type, count = it.count, top3Only = true })
        end
        sendDeliveryAdmin("AdminSetConfig", {
            title = titleEntry:getText(),
            description = descEntry:getText(),
            rewardDescription = rewardDescEntry:getText(),
            requiredItems = parseItemList(requiredEntry:getText(), "type"),
            timeLimitHours = tonumber(timeLimitEntry:getText()) or 0,
            minDeliveredForReward = tonumber(minEntry:getText()) or 0,
            scheduledStart = scheduleEntry:getText(),
            repeatDays = tonumber(repeatEntry:getText()) or 0,
            xpBonusAdd = tonumber(xpAddEntry:getText()) or 0,
            xpBonusHours = tonumber(xpHoursEntry:getText()) or 0,
            rewardItems = rewardItems,
        })
    end)
    cursor.y = cursor.y + BTN_H + GAP
end

-- "Cacada Global" (TsT_NpcHuntEvent.lua): same form as Desafio Global, counting
-- NPCZ bandits killed instead of zombies.
local function renderNpcHuntTab(cp)
    local w = npcHuntCache or {
        active = false, completed = false, progress = 0, goal = 50,
        title = "Cacada Global", description = "", rewardDescription = "",
        rewardItems = {}, timeLimitHours = 0, timeRemaining = 0, minKillsForReward = 0,
    }
    local generalRewardItems, top3RewardItems = splitWeekendRewardItems(w.rewardItems)

    local y = addSection(cp, 0, "Status: " .. ellipsizeText(w.title or "Cacada Global", FONT_SECTION, cp:getWidth() - 160))
    local statusText
    if w.active and w.completed then statusText = "EM ANDAMENTO - meta atingida, aguardando o admin encerrar"
    elseif w.active then statusText = "EM ANDAMENTO"
    else statusText = "PARADO" end
    y = addHint(cp, y, statusText)
    if w.npczInstalled == false then
        y = addHint(cp, y, "ATENCAO: mod NPCZ nao encontrado no servidor - nenhuma morte de NPC sera contada.")
    end
    local goalTxt = ((w.goal or 0) > 0) and (" / " .. tostring(w.goal) .. " bandidos") or " bandidos (sem meta - so ranking)"
    if w.active then
        y = addHint(cp, y, "Progresso: " .. tostring(w.progress or 0) .. goalTxt)
    else
        y = addHint(cp, y, "Progresso do ultimo ciclo: " .. tostring(w.progress or 0) .. goalTxt .. " (zera ao iniciar de novo)")
    end
    if (w.timeLimitHours or 0) > 0 then
        y = addHint(cp, y, "Tempo restante: " .. (w.active and formatDurationHM(w.timeRemaining) or "-") .. " (limite: " .. tostring(w.timeLimitHours) .. "h)")
    end
    if w.scheduledStart and w.scheduledStart ~= "" then
        local repeatTxt = ((w.repeatDays or 0) > 0) and (" - repete a cada " .. tostring(w.repeatDays) .. " dia(s)") or ""
        y = addHint(cp, y, "Inicio programado: " .. w.scheduledStart .. repeatTxt .. " (inicia sozinho e aparece no calendario do mod Eventos)")
    end
    if (w.xpBonusAdd or 0) > 0 and (w.xpBonusHours or 0) > 0 then
        y = addHint(cp, y, "Premio extra: bonus de XP +" .. tostring(w.xpBonusAdd) .. " em todas as habilidades por " .. tostring(w.xpBonusHours) .. "h quando a meta for atingida.")
    end
    if (w.minKillsForReward or 0) > 0 then
        y = addHint(cp, y, "Requisito de premiacao: minimo de " .. tostring(w.minKillsForReward) .. " bandidos abatidos no ciclo.")
    end
    y = y + GAP

    local ax = 0
    local startBtn
    startBtn, ax = addFitButton(cp, ax, y, w.active and "Reiniciar cacada agora" or "Iniciar cacada", function()
        sendNpcHuntAdmin("AdminStart", {})
    end)
    local stopBtn = addFitButton(cp, ax, y, "Encerrar cacada", function()
        sendNpcHuntAdmin("AdminStop", {})
    end)
    styleChallengeButtons(startBtn, stopBtn, w.active)
    y = y + BTN_H + GAP_SEC

    if #(w.rewardItems or {}) > 0 then
        y = addSection(cp, y, "Itens de premiacao configurados")
        y = drawWeekendRewardGroup(cp, y, "GERAL (todos que contribuirem):", generalRewardItems, C_LABEL)
        y = drawWeekendRewardGroup(cp, y, "TOP 3 (so os 3 maiores cacadores):", top3RewardItems, C_GOLD)
        y = y + GAP_SM
    end

    y = addSection(cp, y, "Configurar cacada")
    y = addHint(cp, y, "Conta so os BANDIDOS dos eventos do NPCZ (nunca os NPCs dos postos). Meta 0 = sem meta: vira ranking e a premiacao sai no encerramento.") + GAP_SM

    local cursor = { y = y, rowH = ROW_H }
    local titleEntry = fieldRow(cp, cursor, "Nome:", w.title or "")
    local descEntry = fieldRow(cp, cursor, "Descricao:", w.description or "")
    local rewardDescEntry = fieldRow(cp, cursor, "Descricao da premiacao:", w.rewardDescription or "")

    local rx
    local goalEntry, timeLimitEntry
    goalEntry, rx = inlineEntry(cp, 0, cursor.y, "Meta de bandidos (0 = sem meta):", 96, tostring(w.goal or 50))
    timeLimitEntry = inlineEntry(cp, rx, cursor.y, "Tempo limite (h, 0 = sem limite):", 64, tostring(w.timeLimitHours or 0))
    cursor.y = cursor.y + ROW_H

    local minKillsEntry = inlineEntry(cp, 0, cursor.y, "Bandidos minimos para premiacao (0 = sem minimo):", 64, tostring(w.minKillsForReward or 0))
    cursor.y = cursor.y + ROW_H
    local scheduleEntry = inlineEntry(cp, 0, cursor.y, "Inicio programado (AAAA-MM-DD HH:MM, horario do servidor):", 150, w.scheduledStart or "")
    cursor.y = cursor.y + ROW_H
    local repeatEntry = inlineEntry(cp, 0, cursor.y, "Repetir a cada (dias, 0 = nao repete; 7 = toda semana):", 64, tostring(w.repeatDays or 0))
    cursor.y = cursor.y + ROW_H
    local xpAddEntry, xpRx = inlineEntry(cp, 0, cursor.y, "Premio: bonus de XP se atingir a meta (+, ex. 0.2; 0 = sem):", 64, tostring(w.xpBonusAdd or 0))
    local xpHoursEntry = inlineEntry(cp, xpRx, cursor.y, "por (horas):", 64, tostring(w.xpBonusHours or 48))
    cursor.y = cursor.y + ROW_H

    cursor.y = addSection(cp, cursor.y, "Itens de premiacao - GERAL")
    cursor.y = addHint(cp, cursor.y, "Vale para todos que contribuirem no ciclo.") + GAP_SM
    local generalItemsDefault = formatItemList(generalRewardItems, "type")
    local generalItemsEntry = fieldRow(cp, cursor, "Itens (Tipo:Qtd, ...)", generalItemsDefault)
    cursor.y = addItemPicker(cp, 0, cursor.y, cp:getWidth(), generalItemsEntry) + GAP

    cursor.y = addSection(cp, cursor.y, "Itens de premiacao - TOP 3")
    cursor.y = addHint(cp, cursor.y, "Vale apenas para os 3 jogadores que mais abateram bandidos no ciclo.") + GAP_SM
    local top3ItemsDefault = formatItemList(top3RewardItems, "type")
    local top3ItemsEntry = fieldRow(cp, cursor, "Itens (Tipo:Qtd, ...)", top3ItemsDefault)
    cursor.y = addItemPicker(cp, 0, cursor.y, cp:getWidth(), top3ItemsEntry) + GAP

    addFitButton(cp, 0, cursor.y, "Salvar configuracao", function()
        local rewardItems = {}
        for _, it in ipairs(parseItemList(generalItemsEntry:getText(), "type")) do
            table.insert(rewardItems, { type = it.type, count = it.count, top3Only = false })
        end
        for _, it in ipairs(parseItemList(top3ItemsEntry:getText(), "type")) do
            table.insert(rewardItems, { type = it.type, count = it.count, top3Only = true })
        end
        sendNpcHuntAdmin("AdminSetConfig", {
            title = titleEntry:getText(),
            description = descEntry:getText(),
            rewardDescription = rewardDescEntry:getText(),
            goal = tonumber(goalEntry:getText()) or 0,
            timeLimitHours = tonumber(timeLimitEntry:getText()) or 0,
            minKillsForReward = tonumber(minKillsEntry:getText()) or 0,
            scheduledStart = scheduleEntry:getText(),
            repeatDays = tonumber(repeatEntry:getText()) or 0,
            xpBonusAdd = tonumber(xpAddEntry:getText()) or 0,
            xpBonusHours = tonumber(xpHoursEntry:getText()) or 0,
            rewardItems = rewardItems,
        })
    end)
    cursor.y = cursor.y + BTN_H + GAP
end

-- ------------------------------------------------------------
-- "Desafios Globais" tab: one entry point for the three standalone challenge
-- types (kills / fishing / delivery). A type selector on top picks which
-- one's status + form is shown below; each keeps its own server module.
-- ------------------------------------------------------------

-- ------------------------------------------------------------
-- "Agenda" sub-tab: every challenge's schedule in one place, over the
-- "TsT_Schedule" module (server/TsT_ChallengeCalendar.lua). Edits only the
-- schedule (start date + repeat); the rest of each challenge stays in its own
-- sub-tab, which "Editar desafio" jumps to.
-- ------------------------------------------------------------

local challengeType = "weekend"
local MAX_TIMELINE = 8
-- Defined below CHALLENGE_TYPES; the agenda cards call requestChallengeSync.
local activeChallengeCache, requestChallengeSync

local function sendScheduleAdmin(command, args)
    local player = getPlayer()
    if player and isClient() then
        sendClientCommand(player, "TsT_Schedule", command, args or {})
    end
end

local function requestScheduleSync()
    sendScheduleAdmin("RequestSchedule", {})
end

local function scheduleSummary(e)
    if not e.scheduledStart or e.scheduledStart == "" then return "Sem inicio programado" end
    local txt = "Proximo inicio: " .. e.scheduledStart
    if (e.repeatDays or 0) > 0 then
        txt = txt .. " - repete a cada " .. tostring(e.repeatDays) .. " dia(s)"
    else
        txt = txt .. " - uma vez so"
    end
    return txt
end

local function renderScheduleCard(cp, y, e)
    y = addSection(cp, y, e.label .. " - " .. ellipsizeText(e.title ~= "" and e.title or "(sem nome)", FONT_SECTION, cp:getWidth() - 200))

    local status, color
    if e.active and e.completed then status, color = "EM ANDAMENTO - meta atingida", S.c.green
    elseif e.active then status, color = "EM ANDAMENTO", S.c.green
    else status, color = "PARADO", C_MUTED end
    addLabel(cp, 0, y, status, color.r, color.g, color.b, FONT_META)
    y = y + 18
    if e.lastStart ~= "" then
        y = addHint(cp, y, "Ultimo inicio: " .. e.lastStart)
    end

    local nextColor = (e.scheduledStart ~= "") and S.c.orange or C_MUTED
    addLabel(cp, 0, y, scheduleSummary(e), nextColor.r, nextColor.g, nextColor.b, FONT_BODY)
    y = y + 20
    if #(e.upcoming or {}) > 1 then
        y = addHint(cp, y, "Proximas datas: " .. table.concat(e.upcoming, "  |  "))
    end
    y = y + GAP_SM

    local dateEntry, rx = inlineEntry(cp, 0, y, "Inicio (AAAA-MM-DD HH:MM):", 150, e.scheduledStart or "")
    local repeatEntry, rx2 = inlineEntry(cp, rx, y, "Repetir a cada (dias):", 48, tostring(e.repeatDays or 0))
    local saveBtn = addFitButton(cp, rx2, y - 2, "Salvar agenda", function()
        sendScheduleAdmin("AdminSetSchedule", {
            typeId = e.typeId,
            scheduledStart = dateEntry:getText(),
            repeatDays = tonumber(repeatEntry:getText()) or 0,
        })
    end)
    if S.setKind then S.setKind(saveBtn, "primary") end
    y = y + ROW_H + GAP_SM

    local bx = 0
    local clearBtn, _
    -- Skipping only means something for a repeating schedule; a one-off one is
    -- just cancelled with "Cancelar agenda".
    if (e.repeatDays or 0) > 0 and e.scheduledStart ~= "" then
        _, bx = addFitButton(cp, bx, y, "Pular proxima", function()
            sendScheduleAdmin("AdminSkipNext", { typeId = e.typeId })
        end)
    end
    clearBtn, bx = addFitButton(cp, bx, y, "Cancelar agenda", function()
        sendScheduleAdmin("AdminClearSchedule", { typeId = e.typeId })
    end)
    _, bx = addFitButton(cp, bx, y, e.active and "Reiniciar agora" or "Iniciar agora", function()
        sendScheduleAdmin("AdminStartNow", { typeId = e.typeId })
    end)
    addFitButton(cp, bx, y, "Editar desafio", function()
        challengeType = e.typeId
        requestChallengeSync(e.typeId)
        if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
    end)
    if S.setKind then S.setKind(clearBtn, "danger") end
    local hasSchedule = e.scheduledStart ~= "" or (e.repeatDays or 0) > 0
    if not hasSchedule then clearBtn.enable = false end
    return y + BTN_H + GAP_SEC
end

local function renderScheduleTab(cp)
    local data = scheduleCache
    local y = addSection(cp, 0, "Agenda dos desafios")
    if not data then
        return addHint(cp, y, "Carregando agenda do servidor...")
    end
    y = addHint(cp, y, "Horario do servidor agora: " .. tostring(data.serverNow or "?") .. " - todas as datas usam o relogio do servidor.")
    y = addHint(cp, y, "O inicio e conferido a cada minuto de jogo: com o servidor pausado vazio, o desafio comeca quando alguem entrar.")
    y = addHint(cp, y, "Repetir sem data usa o horario do ultimo ciclo como base. Tudo aqui tambem vai para o calendario do mod Eventos.") + GAP

    -- Merged timeline of what is coming, across every challenge.
    local timeline = {}
    for _, e in ipairs(data.entries or {}) do
        for _, at in ipairs(e.upcoming or {}) do
            timeline[#timeline + 1] = { at = at, e = e }
        end
    end
    table.sort(timeline, function(a, b) return a.at < b.at end)
    y = addSection(cp, y, "Proximas ocorrencias")
    if #timeline == 0 then
        y = addHint(cp, y, "Nenhum desafio programado.")
    else
        for i = 1, math.min(MAX_TIMELINE, #timeline) do
            local item = timeline[i]
            addLabel(cp, 0, y, item.at, S.c.orange.r, S.c.orange.g, S.c.orange.b, FONT_BODY)
            addLabel(cp, 140, y, ellipsizeText(item.e.label .. " - " .. item.e.title, FONT_BODY, cp:getWidth() - 140), C_TEXT.r, C_TEXT.g, C_TEXT.b, FONT_BODY)
            y = y + 20
        end
    end
    y = y + GAP_SEC

    for _, e in ipairs(data.entries or {}) do
        y = renderScheduleCard(cp, y, e)
    end
    return y
end

local CHALLENGE_TYPES = {
    { id = "agenda", title = "Agenda", render = renderScheduleTab },
    { id = "weekend", title = "Zumbis", render = renderWeekendTab },
    { id = "fishing", title = "Pesca", render = renderFishingTab },
    { id = "delivery", title = "Entrega", render = renderDeliveryTab },
    { id = "npchunt", title = "NPCs", render = renderNpcHuntTab },
}

activeChallengeCache = function()
    if challengeType == "agenda" then return scheduleCache end
    if challengeType == "fishing" then return fishingCache end
    if challengeType == "delivery" then return deliveryCache end
    if challengeType == "npchunt" then return npcHuntCache end
    return weekendCache
end

requestChallengeSync = function(typeId)
    if typeId == "agenda" then requestScheduleSync()
    elseif typeId == "fishing" then requestFishingSync()
    elseif typeId == "delivery" then requestDeliverySync()
    elseif typeId == "npchunt" then requestNpcHuntSync()
    else requestWeekendSync() end
end

local function renderChallengesTab(cp)
    local selW = 120
    local selH = 28
    local x = 0
    local top0 = 0
    -- Active XP bonus (reward of a completed challenge, TsT_XpBonus.lua).
    local xb = TsT.XpBonusUI and TsT.XpBonusUI.status
    if xb and xb.active then
        local left = TsT.XpBonusUI.remaining and TsT.XpBonusUI.remaining() or (tonumber(xb.remaining) or 0)
        top0 = addHint(cp, 0, "BONUS DE XP ATIVO: +" .. tostring(xb.add) .. " em todas as habilidades - restam " ..
            formatDurationHM(left) .. " (" .. tostring(xb.source or "evento") .. ")")
        local stopXp = addFitButton(cp, 0, top0, "Encerrar bonus de XP", function()
            if TsT.XpBonusUI and TsT.XpBonusUI.stop then TsT.XpBonusUI.stop() end
        end)
        if S.setKind then S.setKind(stopXp, "danger") end
        top0 = top0 + BTN_H + GAP
    end
    for _, ct in ipairs(CHALLENGE_TYPES) do
        local btn = S.button(x, top0, selW, selH, ct.title, nil, function()
            challengeType = ct.id
            -- The agenda changes on its own (a schedule fires, another tab saves),
            -- so it is always refetched when opened.
            if ct.id == "agenda" or not activeChallengeCache() then requestChallengeSync(ct.id) end
            if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
        end)
        S.tabButton(btn, S.c.brand, ct.id == challengeType)
        btn.font = FONT_BODY
        btn:initialise()
        cp:addChild(btn)
        x = x + selW + GAP_SM
    end

    local top = top0 + selH + GAP_SEC
    local sub = ISPanel:new(0, top, cp:getWidth(), 100)
    sub.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    sub.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    sub:initialise()
    cp:addChild(sub)

    for _, ct in ipairs(CHALLENGE_TYPES) do
        if ct.id == challengeType then ct.render(sub) end
    end

    -- The sub panel must be as tall as what it holds, since the window sizes
    -- its scroll area from the bottom of cp's direct children.
    local bottom = 0
    local okKids, kids = pcall(function() return sub:getChildren() end)
    for _, child in pairs((okKids and kids) or {}) do
        local ok, b = pcall(function() return child:getY() + child:getHeight() end)
        if ok and b and b > bottom then bottom = b end
    end
    sub:setHeight(bottom + GAP)
end

-- ------------------------------------------------------------
-- Shop tab
-- ------------------------------------------------------------

local function renderShopTab(cp)
    -- Shop kept by NPCs (sandbox option, see server/TsT_ShopNpc.lua): place a
    -- shopkeeper where the admin stands, or remove the nearest one. The
    -- status line is what the server last answered (TsT_ShopNpcClient.lua);
    -- it is asked for once, the first time this tab is drawn without one -
    -- every answer redraws the tab, so asking on each draw would never stop.
    local shopNpc = TsT.ShopNpc
    local npcStatus = shopNpc and shopNpc.adminStatus or nil
    local npcY = addSection(cp, 0, "Loja por NPC")
    local npcText
    if not (shopNpc and shopNpc.adminPlace) then
        npcText = "Indisponivel: os arquivos da loja por NPC nao estao carregados."
    elseif not npcStatus then
        npcText = "Consultando o servidor..."
        shopNpc.adminRequestStatus()
    elseif not npcStatus.sandbox then
        npcText = "Desativada: ligue a opcao de sandbox \"Loja por NPC\" para a loja sair do quadro."
    elseif not npcStatus.npcz then
        npcText = "O mod NPCZ nao esta ativo: a loja continua no quadro de missoes."
    elseif npcStatus.count <= 0 then
        npcText = "Nenhum lojista colocado: a loja continua no quadro ate voce colocar um."
    else
        npcText = tostring(npcStatus.count) .. " lojista(s) ativo(s): a loja saiu do quadro e e aberta falando com um deles."
    end
    npcY = addHint(cp, npcY, npcText) + GAP_SM
    if shopNpc and shopNpc.adminPlace then
        local _, nextX = addFitButton(cp, 0, npcY, "Colocar lojista aqui", function() shopNpc.adminPlace() end)
        _, nextX = addFitButton(cp, nextX, npcY, "Remover lojista mais proximo", function() shopNpc.adminRemove() end)
        addFitButton(cp, nextX, npcY, "Atualizar", function() shopNpc.adminRequestStatus() end)
        npcY = npcY + BTN_H
    end
    npcY = npcY + GAP_SEC

    local listY = addSection(cp, npcY, "Catalogo da loja (" .. tostring(#(TsT.ShopItems or {})) .. " itens)")
    listY = addHint(cp, listY, "Catalogo unico, igual para todas as especializacoes. O tier minimo e o unico gate.") + GAP_SM

    local listH = 280
    local listbox = ISScrollingListBox:new(0, listY, cp:getWidth(), listH)
    listbox:initialise()
    listbox.itemheight = 40
    listbox.drawBorder = true
    listbox.borderColor = C_BORDER
    listbox.backgroundColor = { r = 0, g = 0, b = 0, a = 0.35 }
    listbox.doDrawItem = function(this, y, item, alt)
        local it = item.item
        if it.id == selectedShopId then
            this:drawRect(0, y, this.width, item.height, C_SELECTED_ROW.a, C_SELECTED_ROW.r, C_SELECTED_ROW.g, C_SELECTED_ROW.b)
        end
        local w = this.width - 16
        local tag = it.custom and "[custom] " or "[base] "
        this:drawText(ellipsizeText(tag .. tostring(it.nome or it.id) .. "  (" .. tostring(it.itemType) .. ")", FONT_BODY, w), 8, y + 3, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
        this:drawText(ellipsizeText("Preco: " .. tostring(it.preco or 0) .. " tamp.  |  Tier min: " .. tostring(it.tierMin or 1) .. "  |  Qtd: " .. tostring(it.count or 1), FONT_META, w), 8, y + 21, C_LABEL.r, C_LABEL.g, C_LABEL.b, 1, FONT_META)
        return y + item.height
    end
    listbox.onMouseDown = function(this, x, y)
        local row = this:rowAt(x, y)
        if row == -1 then return end
        local item = this.items[row]
        if not item then return end
        selectedShopId = item.item.id
        if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
    end
    for _, it in ipairs(TsT.ShopItems) do listbox:addItem(tostring(it.nome or it.id), it) end
    cp:addChild(listbox)

    local actionsY = listY + listH + GAP
    local removeBtn = addFitButton(cp, 0, actionsY, "Remover item selecionado", function()
        if not selectedShopId then return end
        sendAdmin("adminRemoveShopItem", { id = selectedShopId })
    end)
    if not selectedShopId then
        removeBtn.enable = false
        removeBtn.backgroundColor = { r = 0.11, g = 0.11, b = 0.13, a = 1 }
    end

    local cursor = { y = actionsY + BTN_H + GAP_SEC, rowH = ROW_H }
    cursor.y = addSection(cp, cursor.y, "Novo item da loja")
    local itemTypeEntry = fieldRow(cp, cursor, "Tipo do item:", "")
    local nomeEntry = fieldRow(cp, cursor, "Nome de exibicao:", "")
    cursor.y = addItemPickerSingle(cp, 0, cursor.y, cp:getWidth(), itemTypeEntry, nomeEntry) + GAP

    local sx
    local precoEntry, tierMinEntry, countEntry
    precoEntry, sx = inlineEntry(cp, 0, cursor.y, "Preco:", 80, "0")
    tierMinEntry, sx = inlineEntry(cp, sx, cursor.y, "Tier min:", 64, "1")
    countEntry = inlineEntry(cp, sx, cursor.y, "Qtd:", 64, "1")
    cursor.y = cursor.y + ROW_H + GAP_SM

    addFitButton(cp, 0, cursor.y, "Criar item", function()
        sendAdmin("adminAddShopItem", {
            itemType = itemTypeEntry:getText(),
            nome = nomeEntry:getText(),
            preco = tonumber(precoEntry:getText()) or 0,
            tierMin = tonumber(tierMinEntry:getText()) or 1,
            count = tonumber(countEntry:getText()) or 1,
        })
    end)
end

-- ------------------------------------------------------------
-- Players / tampinhas tab
-- ------------------------------------------------------------

local function renderPlayersTab(cp)
    local searchY = 0
    local searchEntry, sx = inlineEntry(cp, 0, searchY, "Buscar jogador:", 220, "")
    local _, bx = addFitButton(cp, sx, searchY, "Buscar", function()
        sendAdmin("adminSearchPlayers", { query = searchEntry:getText() })
    end, nil, FIELD_H)
    addFitButton(cp, bx, searchY, "Listar online", function()
        sendAdmin("adminListOnlinePlayers", {})
    end, nil, FIELD_H)
    local listY = addHint(cp, searchY + FIELD_H + GAP_SM, "Minimo de 2 caracteres.") + GAP_SM

    local listH = 220
    local listbox = ISScrollingListBox:new(0, listY, cp:getWidth(), listH)
    listbox:initialise()
    listbox.itemheight = 40
    listbox.drawBorder = true
    listbox.borderColor = C_BORDER
    listbox.backgroundColor = { r = 0, g = 0, b = 0, a = 0.35 }
    listbox.doDrawItem = function(this, y, item, alt)
        local p = item.item
        if p.username == selectedPlayerUsername then
            this:drawRect(0, y, this.width, item.height, C_SELECTED_ROW.a, C_SELECTED_ROW.r, C_SELECTED_ROW.g, C_SELECTED_ROW.b)
        end
        local w = this.width - 16
        local online = p.online == true
        this:drawText(online and "ONLINE" or "offline", 8, y + 4, online and 0.45 or 0.50, online and 0.80 or 0.50, online and 0.45 or 0.52, 1, FONT_META)
        this:drawText(ellipsizeText(tostring(p.username), FONT_BODY, w - 72), 72, y + 3, C_TEXT.r, C_TEXT.g, C_TEXT.b, 1, FONT_BODY)
        -- Tampinhas are one global wallet; fame is still per specialization.
        local parts = { tostring(p.money or 0) .. " tamp." }
        for _, pd in ipairs(p.paths or {}) do
            table.insert(parts, tostring(pd.pathId) .. ": " .. tostring(pd.fame))
        end
        this:drawText(ellipsizeText(table.concat(parts, "  |  "), FONT_META, w), 8, y + 21, C_LABEL.r, C_LABEL.g, C_LABEL.b, 1, FONT_META)
        return y + item.height
    end
    listbox.onMouseDown = function(this, x, y)
        local row = this:rowAt(x, y)
        if row == -1 then return end
        local item = this.items[row]
        if not item then return end
        selectedPlayerUsername = item.item.username
        if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
    end
    for _, p in ipairs(playersCache) do listbox:addItem(tostring(p.username), p) end
    cp:addChild(listbox)

    local editY = listY + listH + GAP_SEC
    local target = selectedPlayerUsername or "(nenhum jogador selecionado)"
    editY = addSection(cp, editY, "Jogador: " .. ellipsizeText(target, FONT_SECTION, cp:getWidth() - 90))

    -- Single global wallet, so there is no specialization to pick here.
    editY = addHint(cp, editY, "Tampinhas sao uma carteira unica, compartilhada por todas as especializacoes.") + GAP_SM
    local amountEntry, mx = inlineEntry(cp, 0, editY, "Tampinhas:", 96, "0")

    local function sendMoneyCommand(mode)
        if not selectedPlayerUsername then return end
        sendAdmin("adminSetPlayerMoney", {
            username = selectedPlayerUsername,
            amount = tonumber(amountEntry:getText()) or 0,
            mode = mode,
        })
    end

    local moneyBtns = {}
    local bx = mx
    for _, spec in ipairs({ { "+ Adicionar", "add" }, { "- Remover", "remove" }, { "Definir valor", "set" } }) do
        local b
        b, bx = addFitButton(cp, bx, editY, spec[1], function() sendMoneyCommand(spec[2]) end, nil, FIELD_H)
        table.insert(moneyBtns, b)
    end
    editY = editY + ROW_H + GAP

    local focusY = addSection(cp, editY, "Foco de especializacao")
    focusY = addHint(cp, focusY, "Apenas cosmetico: nao reseta progresso e nao libera nada (todas ja ficam liberadas).") + GAP_SM
    local comboX = inlineLabel(cp, 0, focusY, "Novo foco:")
    local newPathCombo = addPathCombo(cp, comboX, focusY, 176, TsT.AdvancedPathIds[1])
    local focusBtn = addFitButton(cp, comboX + 176 + GAP, focusY, "Definir foco", function()
        if not selectedPlayerUsername then return end
        sendAdmin("adminSetPlayerPath", { username = selectedPlayerUsername, pathId = getComboPathId(newPathCombo) })
    end, nil, FIELD_H)

    if not selectedPlayerUsername then
        table.insert(moneyBtns, focusBtn)
        for _, b in ipairs(moneyBtns) do
            b.enable = false
            b.backgroundColor = { r = 0.11, g = 0.11, b = 0.13, a = 1 }
        end
    end
end

-- ------------------------------------------------------------
-- Main window
-- ------------------------------------------------------------

TsT_AdminWindow = S.WindowBase:derive("TsT_AdminWindow")
TsT_AdminWindow.instance = nil

function TsT_AdminWindow:new(x, y, w, h)
    return S.newWindow(self, x, y, w, h, "The Survival Triade - Painel Administrativo")
end

function TsT_AdminWindow:addCloseButton()
    local btn = S.button(self:getWidth() - PAD - 104, self:getHeight() - PAD - BTN_H, 104, BTN_H, "FECHAR", self, function()
        if TsT_AdminWindow.instance then TsT_AdminWindow.instance:close() end
    end, { icon = "close" })
    btn:initialise()
    self:addChild(btn)
end

function TsT_AdminWindow:createChildren()
    -- Kit: the title-bar buttons come from the base window.
    if S.kit then S.baseCreateChildren(self) end
    self:refreshContent()
end

function TsT_AdminWindow:refreshContent()
    self:clearChildren()
    if S.kit then S.restoreTitleButtons(self) end

    local topY = self:titleBarHeight() + PAD
    local tabH = 32
    local gap = GAP_SM
    local tabW = math.floor((self:getWidth() - PAD * 2 - gap * (#TABS - 1)) / #TABS)
    for i, tab in ipairs(TABS) do
        local btnX = PAD + (i - 1) * (tabW + gap)
        local btn = S.button(btnX, topY, tabW, tabH, tab.title, self, function()
            abaAtiva = tab.id
            if tab.id == "events" and not eventsCache then
                requestEvents()
            end
            if tab.id == "challenges" and not activeChallengeCache() then
                requestChallengeSync(challengeType)
            end
            if tab.id == "challenges" and TsT.XpBonusUI and TsT.XpBonusUI.request then TsT.XpBonusUI.request() end
            if tab.id == "players" and #playersCache == 0 then
                sendAdmin("adminListOnlinePlayers", {})
            end
            if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
        end)
        S.tabButton(btn, S.c.brand, (tab.id == abaAtiva))
        btn.font = FONT_BODY
        btn:initialise()
        self:addChild(btn)
    end

    -- Scrollable content area: the mission form is taller than the window, so
    -- without this its footer (preview + submit) fell off the bottom edge.
    -- The inner panel carries the padding on all four sides.
    local viewportY = topY + tabH + GAP_SEC
    local viewportH = self:getHeight() - viewportY - PAD - BTN_H - GAP
    local viewport = ISPanel:new(PAD, viewportY, self:getWidth() - PAD * 2, viewportH)
    viewport.backgroundColor = { r = 0, g = 0, b = 0, a = 0.22 }
    viewport.borderColor = C_BORDER
    viewport:initialise()
    -- addChild is what instantiates the javaObject, and setScrollChildren /
    -- setScrollHeight both bail out silently while javaObject is nil. They MUST
    -- come after this line or scrolling never switches on.
    self:addChild(viewport)
    viewport:setScrollChildren(true)
    viewport:addScrollBars()
    -- ISPanel does not scroll on the wheel by itself (ISUIElement:onMouseWheel
    -- just returns false), so wire it up explicitly.
    viewport.onMouseWheel = function(this, del)
        this:setYScroll(this:getYScroll() - (del * 40))
        return true
    end
    -- setScrollChildren/addScrollBars only handle the scrollbar widget and the
    -- YScroll offset - they do NOT clip overflowing content to the viewport's
    -- own box. Without an explicit stencil rect, anything past the bottom edge
    -- (the mission form's preview card and submit button, on a tall tab) is
    -- still drawn at its absolute screen position instead of being cut off,
    -- which is what made them appear to float outside the panel. This mirrors
    -- the vanilla doStencilRender pattern from ISComponentsListPanel.
    viewport.prerender = function(this)
        this:setStencilRect(0, 0, this:getWidth(), this:getHeight())
        ISPanel.prerender(this)
    end
    viewport.render = function(this)
        ISPanel.render(this)
        this:clearStencilRect()
    end

    local cp = ISPanel:new(PAD, PAD, viewport:getWidth() - PAD * 2 - 16, viewportH)
    cp.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    cp.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    cp:initialise()
    viewport:addChild(cp)

    if abaAtiva == "missions" then renderMissionCrudCore(cp, false)
    elseif abaAtiva == "daily" then renderMissionCrudCore(cp, true)
    elseif abaAtiva == "events" then renderEventsTab(cp)
    elseif abaAtiva == "challenges" then renderChallengesTab(cp)
    elseif abaAtiva == "shop" then renderShopTab(cp)
    elseif abaAtiva == "players" then renderPlayersTab(cp)
    end

    -- Size the scroll area to what the tab actually rendered, so short tabs do
    -- not scroll and long ones reach their last widget.
    local contentBottom = 0
    local okKids, kids = pcall(function() return cp:getChildren() end)
    for _, child in pairs((okKids and kids) or {}) do
        local ok, bottom = pcall(function() return child:getY() + child:getHeight() end)
        if ok and bottom and bottom > contentBottom then contentBottom = bottom end
    end
    cp:setHeight(math.max(viewportH - PAD * 2, contentBottom + PAD))
    viewport:setScrollHeight(cp:getY() + cp:getHeight() + PAD)

    self:addCloseButton()
end

function TsT_AdminWindow:openPanel()
    if TsT_AdminWindow.instance and TsT_AdminWindow.instance.javaObject then
        TsT_AdminWindow.instance:setVisible(true)
        TsT_AdminWindow.instance:bringToTop()
        TsT_AdminWindow.instance:refreshContent()
        return TsT_AdminWindow.instance
    end
    TsT_AdminWindow.instance = nil
    local sw = getCore():getScreenWidth()
    local sh = getCore():getScreenHeight()
    local ui = TsT_AdminWindow:new(math.floor((sw - PANEL_W) / 2), math.floor((sh - PANEL_H) / 2), PANEL_W, PANEL_H)
    ui:initialise()
    ui:addToUIManager()
    TsT_AdminWindow.instance = ui
    sendAdmin("adminListOnlinePlayers", {})
    requestEvents()
    requestWeekendSync()
    requestFishingSync()
    requestDeliverySync()
    requestNpcHuntSync()
    requestScheduleSync()
    return ui
end

function TsT_AdminWindow:togglePanel()
    if TsT_AdminWindow.instance and TsT_AdminWindow.instance.javaObject then
        TsT_AdminWindow.instance:close()
        return
    end
    TsT_AdminWindow:openPanel()
end

function TsT_AdminWindow:close()
    ISCollapsableWindow.close(self)
    self:removeFromUIManager()
    TsT_AdminWindow.instance = nil
end

-- ------------------------------------------------------------
-- Server reply handling
-- ------------------------------------------------------------

local function onAdminServerCommand(module, command, args)
    if module ~= "TsT" then return end
    args = args or {}
    local player = getPlayer()

    if command == "AdminActionOk" then
        halo(player, tostring(args.msg or "OK"), 120, 255, 140)
        if TsT_AdminWindow.instance then TsT_AdminWindow.instance:refreshContent() end
        return
    end

    if command == "AdminActionError" then
        halo(player, tostring(args.msg or "Erro"), 255, 90, 90)
        return
    end

    if command == "AdminEventsList" then
        eventsCache = args.events or {}
        if TsT_AdminWindow.instance and abaAtiva == "events" then TsT_AdminWindow.instance:refreshContent() end
        return
    end

    if command == "AdminPlayersResult" then
        playersCache = args.players or {}
        if TsT_AdminWindow.instance and abaAtiva == "players" then TsT_AdminWindow.instance:refreshContent() end
        return
    end
end

Events.OnServerCommand.Add(onAdminServerCommand)

-- Separate listener for the "Desafio Global" feature's own network module
-- (TsT_WeekendEvent.lua talks over "TsT_Weekend", not "TsT" - see that file's
-- header on why it stays self-contained). TsT_UI_WeekendEvent.lua also
-- listens to this same module for its own HUD purposes; both listeners just
-- coexist, same as any other Events.OnServerCommand.Add caller.
local function onWeekendServerCommand(module, command, args)
    if module ~= "TsT_Weekend" then return end
    args = args or {}
    local player = getPlayer()

    if command == "Sync" then
        weekendCache = args
        if TsT_AdminWindow.instance and abaAtiva == "challenges" and challengeType == "weekend" then TsT_AdminWindow.instance:refreshContent() end
        return
    end

    if command == "AdminActionOk" then
        halo(player, tostring(args.msg or "OK"), 120, 255, 140)
        requestWeekendSync()
        return
    end

    if command == "AdminActionError" then
        halo(player, tostring(args.msg or "Erro"), 255, 90, 90)
        return
    end
end

Events.OnServerCommand.Add(onWeekendServerCommand)

-- Same idea as onWeekendServerCommand above, for the "Pesca Global" feature's
-- own module ("TsT_Fishing", see TsT_FishingEvent.lua).
local function onFishingServerCommand(module, command, args)
    if module ~= "TsT_Fishing" then return end
    args = args or {}
    local player = getPlayer()

    if command == "Sync" then
        fishingCache = args
        if TsT_AdminWindow.instance and abaAtiva == "challenges" and challengeType == "fishing" then TsT_AdminWindow.instance:refreshContent() end
        return
    end

    if command == "AdminActionOk" then
        halo(player, tostring(args.msg or "OK"), 120, 255, 140)
        requestFishingSync()
        return
    end

    if command == "AdminActionError" then
        halo(player, tostring(args.msg or "Erro"), 255, 90, 90)
        return
    end
end

Events.OnServerCommand.Add(onFishingServerCommand)

-- Same idea again for the "Entrega Global" feature ("TsT_Delivery", see
-- TsT_DeliveryEvent.lua).
local function onDeliveryServerCommand(module, command, args)
    if module ~= "TsT_Delivery" then return end
    args = args or {}
    local player = getPlayer()

    if command == "Sync" then
        deliveryCache = args
        if TsT_AdminWindow.instance and abaAtiva == "challenges" and challengeType == "delivery" then TsT_AdminWindow.instance:refreshContent() end
        return
    end

    if command == "AdminActionOk" then
        halo(player, tostring(args.msg or "OK"), 120, 255, 140)
        requestDeliverySync()
        return
    end

    if command == "AdminActionError" then
        halo(player, tostring(args.msg or "Erro"), 255, 90, 90)
        return
    end
end

Events.OnServerCommand.Add(onDeliveryServerCommand)

-- "Cacada Global" (module "TsT_NpcHunt", see TsT_NpcHuntEvent.lua).
local function onNpcHuntServerCommand(module, command, args)
    if module ~= "TsT_NpcHunt" then return end
    args = args or {}
    local player = getPlayer()
    if command == "Sync" then
        npcHuntCache = args
        if TsT_AdminWindow.instance and abaAtiva == "challenges" and challengeType == "npchunt" then TsT_AdminWindow.instance:refreshContent() end
        return
    end
    if command == "AdminActionOk" then
        halo(player, tostring(args.msg or "OK"), 120, 255, 140)
        requestNpcHuntSync()
        return
    end
    if command == "AdminActionError" then
        halo(player, tostring(args.msg or "Erro"), 255, 90, 90)
        return
    end
end

Events.OnServerCommand.Add(onNpcHuntServerCommand)

-- "Agenda" sub-tab (module "TsT_Schedule", see TsT_ChallengeCalendar.lua).
local function onScheduleServerCommand(module, command, args)
    if module ~= "TsT_Schedule" then return end
    args = args or {}
    local player = getPlayer()
    if command == "Schedule" then
        scheduleCache = args
        if TsT_AdminWindow.instance and abaAtiva == "challenges" and challengeType == "agenda" then TsT_AdminWindow.instance:refreshContent() end
        return
    end
    if command == "AdminActionOk" then
        halo(player, tostring(args.msg or "OK"), 120, 255, 140)
        return
    end
    if command == "AdminActionError" then
        halo(player, tostring(args.msg or "Erro"), 255, 90, 90)
        return
    end
end

Events.OnServerCommand.Add(onScheduleServerCommand)

-- XP bonus status (TsT_UI_XpBonus.lua loads after this file, so the table is
-- created here and that file fills in the functions).
TsT.XpBonusUI = TsT.XpBonusUI or { status = { active = false }, receivedAt = 0 }
TsT.XpBonusUI.onChange = function()
    if TsT_AdminWindow.instance and abaAtiva == "challenges" then TsT_AdminWindow.instance:refreshContent() end
end

-- ------------------------------------------------------------
-- Vanilla admin panel hook
-- ------------------------------------------------------------

local function isAdminOrModerator()
    local player = getPlayer()
    if not player then return false end
    local ok, access = pcall(function() return player:getAccessLevel() end)
    if not ok then return false end
    access = string.lower(tostring(access or ""))
    return access == "admin" or access == "moderator"
end

local originalCreate = ISAdminPanelUI.create
function ISAdminPanelUI:create()
    originalCreate(self)
    if self.tstAdminButton then return end

    local oldCancelY = self.cancel:getY()
    self.tstAdminButton = ISButton:new(self.cancel:getX(), oldCancelY, self.cancel:getWidth(), self.cancel:getHeight(), "Survival Triade Admin", self, ISAdminPanelUI.onOptionMouseDown)
    self.tstAdminButton.internal = "TST_ADMIN"
    self.tstAdminButton:initialise()
    self.tstAdminButton:instantiate()
    self.tstAdminButton.borderColor = self.buttonBorderColor
    self.tstAdminButton.tooltip = "Abre o painel administrativo do The Survival Triade"
    self:addChild(self.tstAdminButton)

    self.cancel:setY(oldCancelY + self.tstAdminButton:getHeight() + 10)
    self:setHeight(self.cancel:getBottom() + 10 + 1)
end

local originalUpdateButtons = ISAdminPanelUI.updateButtons
function ISAdminPanelUI:updateButtons()
    originalUpdateButtons(self)
    if self.tstAdminButton then
        self.tstAdminButton.enable = isAdminOrModerator()
    end
end

local originalMouseDown = ISAdminPanelUI.onOptionMouseDown
function ISAdminPanelUI:onOptionMouseDown(button, x, y)
    if button.internal == "TST_ADMIN" then
        TsT_AdminWindow:openPanel()
        self:updateButtons()
        return
    end
    return originalMouseDown(self, button, x, y)
end

print("[TsT] TsT_UI_AdminPanel.lua carregado.")
