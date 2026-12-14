if isServer() and not isClient() then return end

require "ISUI/AdminPanel/ISAdminPanelUI"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISModalDialog"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostAdminPanelLoaded then return end
ZRZ._outpostAdminPanelLoaded = true

local C = ZRZ.Outposts and ZRZ.Outposts.Client or nil
-- Layout constants.  Every coordinate in this panel derives from these so the
-- grid stays on 4px multiples and the columns keep lining up when a label or a
-- button caption grows.  Change spacing here, never inline.
local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local FONT_HGT_MEDIUM = getTextManager():getFontHeight(UIFont.Medium)
local UI_BORDER_SPACING = 12
local BUTTON_HGT = 24
local ROW_HGT = 24
local HEADER_HGT = 28
local SPACER_HGT = 8
local FIELD_GAP = 12
local SECTION_GAP = 16
local LEFT_COL_W = 360
local FIELD_COL_W = 152
local ITEM_COL_W = 88

local TYPE_ORDER = {
    ammo = 1,
    food = 2,
    fuel = 3,
    medical = 4,
    fishing = 5,
    agriculture = 6,
    materials = 7,
    tools = 8,
    workshop = 9,
}

local TYPE_LABELS = {
    ammo = "Municao",
    food = "Comida",
    fuel = "Combustivel",
    medical = "Medico",
    fishing = "Pesca",
    agriculture = "Agricultura",
    materials = "Materiais",
    tools = "Ferramentas",
    workshop = "Oficina",
}

local function typeLabel(typeId)
    local normalized = tostring(typeId or ""):lower()
    return TYPE_LABELS[normalized] or string.upper(normalized ~= "" and normalized or "desconhecido")
end

local function locationLabel(definition, id)
    local name = tostring(definition and definition.name or "")
    local typeId = tostring(definition and definition.type or "")
    local suffix = " " .. string.upper(string.sub(typeId, 1, 1)) .. string.lower(string.sub(typeId, 2)) .. " Outpost"
    if typeId ~= "" and name:sub(-#suffix) == suffix then
        return ZRZ.trim(name:sub(1, #name - #suffix), 80)
    end
    local fromName = name:match("^(.-)%s+Outpost$")
    if fromName and fromName ~= "" then
        return ZRZ.trim(fromName, 80)
    end
    return ZRZ.trim(name ~= "" and name or id, 80)
end

local function outpostsArray()
    local out = {}
    local snapshot = C and C.getSnapshot and C.getSnapshot() or {}
    local definitions = snapshot.definitions or {}
    local runtimes = snapshot.outposts or {}
    for id, definition in pairs(definitions) do
        out[#out + 1] = {
            id = id,
            definition = definition,
            runtime = runtimes[id],
            typeLabel = typeLabel(definition and definition.type),
            locationLabel = locationLabel(definition, id),
        }
    end
    table.sort(out, function(a, b)
        local aType = tostring(a.definition and a.definition.type or "")
        local bType = tostring(b.definition and b.definition.type or "")
        local aOrder = TYPE_ORDER[aType] or 999
        local bOrder = TYPE_ORDER[bType] or 999
        if aOrder ~= bOrder then return aOrder < bOrder end
        if tostring(a.locationLabel or "") ~= tostring(b.locationLabel or "") then
            return tostring(a.locationLabel or "") < tostring(b.locationLabel or "")
        end
        return tostring(a.definition.name or a.id) < tostring(b.definition.name or b.id)
    end)
    return out
end

local function fitText(text, maxWidth, font)
    text = tostring(text or "")
    font = font or UIFont.Small
    if not getTextManager or not maxWidth or maxWidth <= 0 then
        return text
    end
    local textManager = getTextManager()
    if textManager:MeasureStringX(font, text) <= maxWidth then
        return text
    end
    local ellipsis = "..."
    local ellipsisWidth = textManager:MeasureStringX(font, ellipsis)
    if ellipsisWidth >= maxWidth then
        return ellipsis
    end
    local out = text
    while #out > 1 and textManager:MeasureStringX(font, out) + ellipsisWidth > maxWidth do
        out = out:sub(1, #out - 1)
    end
    return out .. ellipsis
end

local function runtimeOwnerLabel(runtime)
    local owner = tostring(runtime and runtime.ownerFactionNameCached or "")
    if owner ~= "" and owner ~= "-" then
        return owner
    end
    return "livre"
end

local function runtimeStatusLabel(runtime)
    local status = tostring(runtime and runtime.status or "")
    if status == "owned" then return "ocupado" end
    if status == "free" then return "livre" end
    return status ~= "" and status or "-"
end

local function adminRowMeta(runtime)
    local level = tostring(runtime and runtime.level or 1)
    local status = runtimeStatusLabel(runtime)
    return "Nv" .. level .. " | " .. status
end

local itemTextureCache = {}

local function itemDisplayName(itemId)
    return ZRZ.outpostItemDisplayName(itemId)
end

local function itemTexture(itemId)
    itemId = tostring(itemId or "")
    if itemId == "" then return nil end
    if itemTextureCache[itemId] ~= nil then
        return itemTextureCache[itemId] or nil
    end
    local texture = nil
    local okItem, item = pcall(function()
        return InventoryItemFactory and InventoryItemFactory.CreateItem and InventoryItemFactory.CreateItem(itemId) or nil
    end)
    if okItem and item then
        local okTex, tex = pcall(function()
            if item.getTex then return item:getTex() end
            if item.getTexture then return item:getTexture() end
            return nil
        end)
        if okTex and tex then
            texture = tex
        end
    end
    if not texture then
        local okScript, scriptItem = pcall(function()
            return ScriptManager.instance and ScriptManager.instance:FindItem(itemId) or nil
        end)
        if okScript and scriptItem then
            local okTex2, tex2 = pcall(function()
                if scriptItem.getNormalTexture then return scriptItem:getNormalTexture() end
                return nil
            end)
            if okTex2 and tex2 then
                texture = tex2
            end
        end
    end
    itemTextureCache[itemId] = texture or false
    return texture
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

local function editorRows(snapshot, definition)
    local lootProfile = resolveLootProfile(snapshot, definition) or {}
    local shopProfile = resolveShopProfile(snapshot, definition) or {}
    local prices = shopProfile.prices or {}
    local rows = {}
    for _, entry in ipairs(lootProfile.items or {}) do
        local itemId = ZRZ.trim(entry and entry.itemId, 128)
        if itemId ~= "" and entry.enabled ~= false then
            rows[#rows + 1] = {
                itemId = itemId,
                displayName = itemDisplayName(itemId),
                texture = itemTexture(itemId),
                chance = tonumber(entry.chance or entry.chancePercent) or 100,
                baseAmount = math.max(1, math.floor(tonumber(entry.minAmount or entry.baseAmount) or 1)),
                extraPerLevel = math.max(0, math.floor(tonumber(entry.extraPerLevel) or 0)),
                minLevel = math.max(1, math.floor(tonumber(entry.minLevel) or 1)),
                price = math.max(0, math.floor(tonumber(prices[itemId]) or 0)),
            }
        end
    end
    table.sort(rows, function(a, b) return a.itemId < b.itemId end)
    return rows
end

ZRZ_OutpostAdminPicker = ISPanel:derive("ZRZ_OutpostAdminPicker")

function ZRZ_OutpostAdminPicker:new(x, y, w, h)
    local o = ISPanel.new(self, x, y, w, h)
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.9 }
    o.borderColor = { r = 0.18, g = 0.35, b = 0.62, a = 1 }
    o.moveWithMouse = true
    o.lastRevision = -1
    o.lastSnapshotGeneration = -1
    o.lastSelectedOutpostId = nil
    o.lastSelectedTemplateType = nil
    o.activeTab = "outposts"
    o.allowPlayerPricing = false
    o.editorItems = {}
    o.collapsedCategories = {}
    o.lastHeaderToggleKey = nil
    o.factionRows = {}
    o.factionLedgerGeneration = 0
    o.lastFactionLedgerGeneration = -1
    o.lastSelectedFactionId = nil
    return o
end

function ZRZ_OutpostAdminPicker:createChildren()
    ISPanel.createChildren(self)

    self.titleLabel = ISLabel:new(UI_BORDER_SPACING, UI_BORDER_SPACING, FONT_HGT_MEDIUM, "Admin de Postos Avancados", 1, 1, 1, 1, UIFont.Medium, true)
    self.titleLabel:initialise()
    self:addChild(self.titleLabel)

    self.hintLabel = ISLabel:new(UI_BORDER_SPACING, self.titleLabel:getBottom() + 4, FONT_HGT_SMALL, fitText("Edite configuracoes, liberte um posto ocupado ou ajuste o OutCoin de uma faccao.", self.width - (UI_BORDER_SPACING * 2), UIFont.Small), 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.hintLabel:initialise()
    self:addChild(self.hintLabel)

    self.summaryLabel = ISLabel:new(UI_BORDER_SPACING, self.hintLabel:getBottom() + 4, FONT_HGT_SMALL, "-", 0.95, 0.5, 0.1, 1, UIFont.Small, true)
    self.summaryLabel:initialise()
    self:addChild(self.summaryLabel)

    local tabY = self.summaryLabel:getBottom() + FIELD_GAP
    self.outpostsTabButton = ISButton:new(UI_BORDER_SPACING, tabY, 152, BUTTON_HGT, "Postos individuais", self, self.onShowOutpostsTab)
    self.outpostsTabButton:initialise()
    self:addChild(self.outpostsTabButton)
    self.templatesTabButton = ISButton:new(self.outpostsTabButton:getRight() + 4, tabY, 176, BUTTON_HGT, "Templates por categoria", self, self.onShowTemplatesTab)
    self.templatesTabButton:initialise()
    self:addChild(self.templatesTabButton)
    self.factionsTabButton = ISButton:new(self.templatesTabButton:getRight() + 4, tabY, 152, BUTTON_HGT, "Faccoes e OutCoin", self, self.onShowFactionsTab)
    self.factionsTabButton:initialise()
    self.factionsTabButton.tooltip = "Lista as faccoes do servidor com o saldo de OutCoin e permite creditar ou debitar."
    self:addChild(self.factionsTabButton)

    local topY = self.outpostsTabButton:getBottom() + SECTION_GAP
    local rightX = UI_BORDER_SPACING + LEFT_COL_W + SECTION_GAP
    local rightW = self.width - rightX - UI_BORDER_SPACING

    self.leftTitle = ISLabel:new(UI_BORDER_SPACING, topY, FONT_HGT_SMALL, "Categorias e localidades", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.leftTitle:initialise()
    self:addChild(self.leftTitle)

    -- Height is set once the right column's real bottom (which drives bottomY)
    -- is known below, so the list always ends flush with the action bar
    -- regardless of the active font metrics.
    self.listbox = ISScrollingListBox:new(UI_BORDER_SPACING, self.leftTitle:getBottom() + SPACER_HGT, LEFT_COL_W, 100)
    self.listbox:setFont(UIFont.Small, 2)
    self.listbox.doDrawItem = self.doDrawOutpostItem
    self:addChild(self.listbox)

    self.editorTitle = ISLabel:new(rightX, topY, FONT_HGT_SMALL, "Configuracao", 1, 1, 1, 1, UIFont.Small, true)
    self.editorTitle:initialise()
    self:addChild(self.editorTitle)

    -- ---- Loot / shop editor ------------------------------------------------
    -- Three equal columns of FIELD_COL_W keep the captions from colliding when
    -- one of them is as long as "Preco combustivel ($/L)".
    local y = self.editorTitle:getBottom() + SPACER_HGT
    self.cycleTitle = ISLabel:new(rightX, y, FONT_HGT_SMALL, "Respawn (horas)", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.cycleTitle:initialise()
    self:addChild(self.cycleTitle)
    self.itemsPerCycleTitle = ISLabel:new(rightX + FIELD_COL_W, y, FONT_HGT_SMALL, "Itens por ciclo", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.itemsPerCycleTitle:initialise()
    self:addChild(self.itemsPerCycleTitle)
    self.fuelTitle = ISLabel:new(rightX + FIELD_COL_W * 2, y, FONT_HGT_SMALL, "Preco combustivel ($/L)", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.fuelTitle:initialise()
    self:addChild(self.fuelTitle)

    y = y + FONT_HGT_SMALL + 4
    self.cycleEntry = ISTextEntryBox:new("12", rightX, y, 88, BUTTON_HGT)
    self.cycleEntry:initialise()
    self.cycleEntry:instantiate()
    self:addChild(self.cycleEntry)

    self.itemsPerCycleEntry = ISTextEntryBox:new("1", rightX + FIELD_COL_W, y, 88, BUTTON_HGT)
    self.itemsPerCycleEntry:initialise()
    self.itemsPerCycleEntry:instantiate()
    self:addChild(self.itemsPerCycleEntry)

    self.fuelPriceEntry = ISTextEntryBox:new("0", rightX + FIELD_COL_W * 2, y, 88, BUTTON_HGT)
    self.fuelPriceEntry:initialise()
    self.fuelPriceEntry:instantiate()
    self:addChild(self.fuelPriceEntry)

    self.togglePricingButton = ISButton:new(rightX + FIELD_COL_W * 3, y, 176, BUTTON_HGT, "Preco da faccao: OFF", self, self.onTogglePricing)
    self.togglePricingButton:initialise()
    self:addChild(self.togglePricingButton)

    y = y + BUTTON_HGT + SECTION_GAP
    self.itemsLabel = ISLabel:new(rightX, y, FONT_HGT_SMALL, "Itens do posto", 1, 1, 1, 1, UIFont.Small, true)
    self.itemsLabel:initialise()
    self:addChild(self.itemsLabel)

    y = y + FONT_HGT_SMALL + 4
    self.itemList = ISScrollingListBox:new(rightX, y, rightW, 176)
    self.itemList:setFont(UIFont.Small, 2)
    self.itemList.doDrawItem = self.doDrawLootItem
    self:addChild(self.itemList)

    y = self.itemList:getBottom() + FIELD_GAP
    self.itemIdTitle = ISLabel:new(rightX, y, FONT_HGT_SMALL, "ID do item", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.itemIdTitle:initialise()
    self:addChild(self.itemIdTitle)

    y = y + FONT_HGT_SMALL + 4
    self.itemIdEntry = ISTextEntryBox:new("", rightX, y, 224, BUTTON_HGT)
    self.itemIdEntry:initialise()
    self.itemIdEntry:instantiate()
    self:addChild(self.itemIdEntry)

    -- Five uniform ITEM_COL_W columns; label and entry share the same x so the
    -- caption always sits directly above the field it names.
    y = y + BUTTON_HGT + FIELD_GAP
    self.chanceTitle = ISLabel:new(rightX, y, FONT_HGT_SMALL, "Peso", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.chanceTitle:initialise()
    self:addChild(self.chanceTitle)
    self.baseAmountTitle = ISLabel:new(rightX + ITEM_COL_W, y, FONT_HGT_SMALL, "Qtd base", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.baseAmountTitle:initialise()
    self:addChild(self.baseAmountTitle)
    self.extraPerLevelTitle = ISLabel:new(rightX + ITEM_COL_W * 2, y, FONT_HGT_SMALL, "+ por nivel", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.extraPerLevelTitle:initialise()
    self:addChild(self.extraPerLevelTitle)
    self.minLevelTitle = ISLabel:new(rightX + ITEM_COL_W * 3, y, FONT_HGT_SMALL, "Nivel min", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.minLevelTitle:initialise()
    self:addChild(self.minLevelTitle)
    self.priceTitle = ISLabel:new(rightX + ITEM_COL_W * 4, y, FONT_HGT_SMALL, "Preco", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.priceTitle:initialise()
    self:addChild(self.priceTitle)

    y = y + FONT_HGT_SMALL + 4
    self.chanceEntry = ISTextEntryBox:new("100", rightX, y, 76, BUTTON_HGT)
    self.chanceEntry:initialise()
    self.chanceEntry:instantiate()
    self:addChild(self.chanceEntry)
    self.baseAmountEntry = ISTextEntryBox:new("1", rightX + ITEM_COL_W, y, 76, BUTTON_HGT)
    self.baseAmountEntry:initialise()
    self.baseAmountEntry:instantiate()
    self:addChild(self.baseAmountEntry)
    self.extraPerLevelEntry = ISTextEntryBox:new("0", rightX + ITEM_COL_W * 2, y, 76, BUTTON_HGT)
    self.extraPerLevelEntry:initialise()
    self.extraPerLevelEntry:instantiate()
    self:addChild(self.extraPerLevelEntry)
    self.minLevelEntry = ISTextEntryBox:new("1", rightX + ITEM_COL_W * 3, y, 76, BUTTON_HGT)
    self.minLevelEntry:initialise()
    self.minLevelEntry:instantiate()
    self:addChild(self.minLevelEntry)
    self.priceEntry = ISTextEntryBox:new("0", rightX + ITEM_COL_W * 4, y, 76, BUTTON_HGT)
    self.priceEntry:initialise()
    self.priceEntry:instantiate()
    self:addChild(self.priceEntry)

    y = y + BUTTON_HGT + FIELD_GAP
    self.addUpdateButton = ISButton:new(rightX, y, 152, BUTTON_HGT, "Adicionar/Atualizar", self, self.onAddOrUpdateItem)
    self.addUpdateButton:initialise()
    self:addChild(self.addUpdateButton)

    self.removeItemButton = ISButton:new(self.addUpdateButton:getRight() + 4, y, 120, BUTTON_HGT, "Remover Item", self, self.onRemoveItem)
    self.removeItemButton:initialise()
    self:addChild(self.removeItemButton)

    -- Toggled as one block whenever the ledger tab takes over the right pane.
    self.lootEditorWidgets = {
        self.cycleTitle, self.itemsPerCycleTitle, self.fuelTitle,
        self.cycleEntry, self.itemsPerCycleEntry, self.fuelPriceEntry, self.togglePricingButton,
        self.itemsLabel, self.itemList,
        self.itemIdTitle, self.itemIdEntry,
        self.chanceTitle, self.baseAmountTitle, self.extraPerLevelTitle, self.minLevelTitle, self.priceTitle,
        self.chanceEntry, self.baseAmountEntry, self.extraPerLevelEntry, self.minLevelEntry, self.priceEntry,
        self.addUpdateButton, self.removeItemButton,
    }

    self:createFactionChildren(rightX, self.editorTitle:getBottom() + SPACER_HGT, rightW)

    -- ---- Action bar --------------------------------------------------------
    -- bottomY is derived from the real bottom of the two right-column tabs
    -- (loot editor vs. faction ledger) instead of a fixed offset from
    -- self.height, so the bar never overlaps the content above it even when
    -- the player's UI text scale makes labels taller than expected. The panel
    -- grows to fit if the requested height was too short.
    local contentBottom = math.max(
        self.addUpdateButton and self.addUpdateButton:getBottom() or 0,
        self.removeItemButton and self.removeItemButton:getBottom() or 0,
        self.setRubyButton and self.setRubyButton:getBottom() or 0
    )
    local bottomY = contentBottom + SECTION_GAP
    local requiredHeight = bottomY + BUTTON_HGT + UI_BORDER_SPACING
    if requiredHeight > self.height then
        self:setHeight(requiredHeight)
    end
    self.listbox:setHeight(bottomY - self.listbox:getY() - SECTION_GAP)

    -- Laid out from the right edge so a longer caption never overlaps its
    -- neighbour: close | save | mid slot | far slot.
    self.closeButton = ISButton:new(self.width - UI_BORDER_SPACING - 100, bottomY, 100, BUTTON_HGT, getText("UI_Close"), self, self.onClose)
    self.closeButton:initialise()
    self:addChild(self.closeButton)

    self.saveButton = ISButton:new(self.closeButton:getX() - FIELD_GAP - 130, bottomY, 130, BUTTON_HGT, "Salvar", self, self.onSave)
    self.saveButton:initialise()
    self:addChild(self.saveButton)

    local midX = self.saveButton:getX() - FIELD_GAP - 152
    local farX = midX - FIELD_GAP - 152

    self.applyTemplateButton = ISButton:new(midX, bottomY, 152, BUTTON_HGT, "Salvar e aplicar", self, self.onApplyTemplate)
    self.applyTemplateButton:initialise()
    self:addChild(self.applyTemplateButton)
    self.applyTemplateButton:setVisible(false)

    self.resetTemplateButton = ISButton:new(midX, bottomY, 152, BUTTON_HGT, "Restaurar template", self, self.onResetOutpostTemplate)
    self.resetTemplateButton:initialise()
    self:addChild(self.resetTemplateButton)

    self.restoreBundledTemplateButton = ISButton:new(farX, bottomY, 152, BUTTON_HGT, "Padrao + aplicar", self, self.onRestoreBundledTemplate)
    self.restoreBundledTemplateButton:initialise()
    self:addChild(self.restoreBundledTemplateButton)
    self.restoreBundledTemplateButton:setVisible(false)

    self.releaseOutpostButton = ISButton:new(farX, bottomY, 152, BUTTON_HGT, "Libertar posto", self, self.onReleaseOutpost)
    self.releaseOutpostButton:initialise()
    self.releaseOutpostButton.tooltip = "Remove a posse da faccao selecionada e devolve o posto ao estado livre."
    self:addChild(self.releaseOutpostButton)

    self.refreshButton = ISButton:new(UI_BORDER_SPACING, bottomY, 100, BUTTON_HGT, getText("UI_servers_refresh"), self, self.onRefresh)
    self.refreshButton:initialise()
    self:addChild(self.refreshButton)

    self.reloadButton = ISButton:new(self.refreshButton:getRight() + FIELD_GAP, bottomY, 152, BUTTON_HGT, "Recarregar Arquivos", self, self.onReloadFiles)
    self.reloadButton:initialise()
    self:addChild(self.reloadButton)

    self.deleteOutpostButton = ISButton:new(self.reloadButton:getRight() + FIELD_GAP, bottomY, 130, BUTTON_HGT, "Excluir Posto", self, self.onDeleteOutpost)
    self.deleteOutpostButton:initialise()
    self.deleteOutpostButton.tooltip = "Remove definitivamente este posto avancado. O posto precisa estar livre (sem faccao dona)."
    self:addChild(self.deleteOutpostButton)
end

-- Right pane of the "Faccoes e OutCoin" tab.  Built once, hidden until the tab is
-- selected, and refreshed from the ledger the server pushes back.
function ZRZ_OutpostAdminPicker:createFactionChildren(x, y, w)
    self.factionHeaderLabel = ISLabel:new(x, y, FONT_HGT_MEDIUM, "-", 1, 1, 1, 1, UIFont.Medium, true)
    self.factionHeaderLabel:initialise()
    self:addChild(self.factionHeaderLabel)

    y = y + FONT_HGT_MEDIUM + 4
    self.factionMetaLabel = ISLabel:new(x, y, FONT_HGT_SMALL, "-", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.factionMetaLabel:initialise()
    self:addChild(self.factionMetaLabel)

    y = y + FONT_HGT_SMALL + SECTION_GAP
    self.factionBalanceLabel = ISLabel:new(x, y, FONT_HGT_MEDIUM, "Saldo: 0 OutCoin", 0.95, 0.5, 0.1, 1, UIFont.Medium, true)
    self.factionBalanceLabel:initialise()
    self:addChild(self.factionBalanceLabel)

    y = y + FONT_HGT_MEDIUM + SPACER_HGT
    self.factionEarnedLabel = ISLabel:new(x, y, FONT_HGT_SMALL, "-", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.factionEarnedLabel:initialise()
    self:addChild(self.factionEarnedLabel)

    y = y + FONT_HGT_SMALL + 4
    self.factionSpentLabel = ISLabel:new(x, y, FONT_HGT_SMALL, "-", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.factionSpentLabel:initialise()
    self:addChild(self.factionSpentLabel)

    y = y + FONT_HGT_SMALL + 4
    self.factionWarningLabel = ISLabel:new(x, y, FONT_HGT_SMALL, "", 0.9, 0.2, 0.2, 1, UIFont.Small, true)
    self.factionWarningLabel:initialise()
    self:addChild(self.factionWarningLabel)

    y = y + FONT_HGT_SMALL + SECTION_GAP
    self.rubyAmountTitle = ISLabel:new(x, y, FONT_HGT_SMALL, "Quantidade de OutCoin", 0.7, 0.7, 0.7, 1, UIFont.Small, true)
    self.rubyAmountTitle:initialise()
    self:addChild(self.rubyAmountTitle)

    y = y + FONT_HGT_SMALL + 4
    self.rubyAmountEntry = ISTextEntryBox:new("100", x, y, 120, BUTTON_HGT)
    self.rubyAmountEntry:initialise()
    self.rubyAmountEntry:instantiate()
    self.rubyAmountEntry:setOnlyNumbers(true)
    self:addChild(self.rubyAmountEntry)

    self.addRubyButton = ISButton:new(x + 120 + FIELD_GAP, y, 120, BUTTON_HGT, "Adicionar", self, self.onAddRuby)
    self.addRubyButton:initialise()
    self.addRubyButton.tooltip = "Credita a quantidade informada no saldo da faccao selecionada."
    self:addChild(self.addRubyButton)

    self.removeRubyButton = ISButton:new(self.addRubyButton:getRight() + 4, y, 120, BUTTON_HGT, "Remover", self, self.onRemoveRuby)
    self.removeRubyButton:initialise()
    self.removeRubyButton.tooltip = "Debita a quantidade informada. O saldo nunca fica negativo."
    self:addChild(self.removeRubyButton)

    self.setRubyButton = ISButton:new(self.removeRubyButton:getRight() + 4, y, 120, BUTTON_HGT, "Definir saldo", self, self.onSetRuby)
    self.setRubyButton:initialise()
    self.setRubyButton.tooltip = "Substitui o saldo da faccao pela quantidade informada."
    self:addChild(self.setRubyButton)

    self.factionWidgets = {
        self.factionHeaderLabel, self.factionMetaLabel, self.factionBalanceLabel,
        self.factionEarnedLabel, self.factionSpentLabel, self.factionWarningLabel,
        self.rubyAmountTitle, self.rubyAmountEntry,
        self.addRubyButton, self.removeRubyButton, self.setRubyButton,
    }
    for _, widget in ipairs(self.factionWidgets) do widget:setVisible(false) end
end

function ZRZ_OutpostAdminPicker:doDrawOutpostItem(y, item, alt)
    local row = item.item or {}
    if row.isSpacer then
        return y + item.height
    end

    local innerX = 4
    local innerY = y + 2
    local innerW = self.width - 8
    local innerH = math.max(0, item.height - 4)

    if row.isHeader then
        self:drawRect(innerX, innerY, innerW, innerH, 0.55, 0.08, 0.08, 0.08)
        self:drawRectBorder(innerX, innerY, innerW, innerH, 0.75, 0.22, 0.28, 0.38)
        local prefix = row.collapsed and "[+]" or "[-]"
        local textY = innerY + math.floor((innerH - FONT_HGT_SMALL) / 2) - 1
        self:drawText(prefix .. " " .. tostring(row.title or "-"), innerX + 8, textY, 0.95, 0.85, 0.72, 1, UIFont.Small)
        return y + item.height
    end

    if row.isTemplate then
        if self.selected == item.index then
            self:drawRect(innerX, innerY, innerW, innerH, 0.42, 0.16, 0.35, 0.62)
        elseif self.mouseoverselected == item.index then
            self:drawRect(innerX, innerY, innerW, innerH, 0.16, 1, 1, 1)
        else
            self:drawRect(innerX, innerY, innerW, innerH, 0.28, 0.04, 0.04, 0.04)
        end
        self:drawRectBorder(innerX, innerY, innerW, innerH, 0.32, 0.18, 0.22, 0.30)
        self:drawText("Template: " .. tostring(row.title or "-"), innerX + 8, innerY + math.floor((innerH - FONT_HGT_SMALL) / 2) - 1, 1, 1, 1, 1, UIFont.Small)
        return y + item.height
    end

    local definition = row.definition or {}
    local runtime = row.runtime or {}
    if self.selected == item.index then
        self:drawRect(innerX, innerY, innerW, innerH, 0.42, 0.16, 0.35, 0.62)
    elseif self.mouseoverselected == item.index then
        self:drawRect(innerX, innerY, innerW, innerH, 0.16, 1, 1, 1)
    else
        self:drawRect(innerX, innerY, innerW, innerH, 0.28, 0.04, 0.04, 0.04)
    end
    self:drawRectBorder(innerX, innerY, innerW, innerH, 0.32, 0.18, 0.22, 0.30)
    local meta = adminRowMeta(runtime)
    local metaW = getTextManager():MeasureStringX(UIFont.Small, meta)
    local owner = runtimeOwnerLabel(runtime)
    local ownerText = owner ~= "livre" and fitText("dono: " .. owner, 92, UIFont.Small) or ""
    local ownerW = ownerText ~= "" and getTextManager():MeasureStringX(UIFont.Small, ownerText) or 0
    local rightPad = 10
    local ownerX = innerX + innerW - ownerW - rightPad
    local metaX = ownerText ~= "" and (ownerX - metaW - 12) or (innerX + innerW - metaW - rightPad)
    local nameW = math.max(80, metaX - (innerX + 10) - 6)
    local location = fitText(tostring(row.locationLabel or definition.name or row.id), nameW, UIFont.Small)
    local textY = innerY + math.floor((innerH - FONT_HGT_SMALL) / 2) - 1
    self:drawText(location, innerX + 8, textY, 1, 1, 1, 1, UIFont.Small)
    self:drawText(meta, metaX, textY, 0.75, 0.82, 0.95, 1, UIFont.Small)
    if ownerText ~= "" then
        self:drawText(ownerText, ownerX, textY, 0.86, 0.86, 0.86, 1, UIFont.Small)
    end
    return y + item.height
end

function ZRZ_OutpostAdminPicker:doDrawFactionItem(y, item, alt)
    local row = item.item or {}
    local innerX = 4
    local innerY = y + 2
    local innerW = self.width - 8
    local innerH = math.max(0, item.height - 4)

    if self.selected == item.index then
        self:drawRect(innerX, innerY, innerW, innerH, 0.42, 0.16, 0.35, 0.62)
    elseif self.mouseoverselected == item.index then
        self:drawRect(innerX, innerY, innerW, innerH, 0.16, 1, 1, 1)
    else
        self:drawRect(innerX, innerY, innerW, innerH, 0.28, 0.04, 0.04, 0.04)
    end
    self:drawRectBorder(innerX, innerY, innerW, innerH, 0.32, 0.18, 0.22, 0.30)

    local textY = innerY + math.floor((innerH - FONT_HGT_SMALL) / 2) - 1
    local ruby = tostring(math.floor(tonumber(row.rubyBalance) or 0)) .. " OutCoin"
    local rubyW = getTextManager():MeasureStringX(UIFont.Small, ruby)
    local rubyX = innerX + innerW - rubyW - 8
    local meta = tostring(math.floor(tonumber(row.outpostCount) or 0)) .. "p"
    local metaW = getTextManager():MeasureStringX(UIFont.Small, meta)
    local metaX = rubyX - metaW - FIELD_GAP
    local nameW = math.max(80, metaX - (innerX + 8) - 6)
    local name = tostring(row.name or row.id or "-")
    if row.tag and tostring(row.tag) ~= "" then
        name = "[" .. tostring(row.tag) .. "] " .. name
    end

    self:drawText(fitText(name, nameW, UIFont.Small), innerX + 8, textY, 1, 1, 1, 1, UIFont.Small)
    self:drawText(meta, metaX, textY, 0.7, 0.7, 0.7, 1, UIFont.Small)
    if row.resolved == false then
        self:drawText(ruby, rubyX, textY, 0.9, 0.2, 0.2, 1, UIFont.Small)
    else
        self:drawText(ruby, rubyX, textY, 0.95, 0.5, 0.1, 1, UIFont.Small)
    end
    return y + item.height
end

function ZRZ_OutpostAdminPicker:doDrawLootItem(y, item, alt)
    local row = item.item or {}
    if self.selected == item.index then
        self:drawRect(0, y, self.width, item.height, 0.28, 0.16, 0.35, 0.62)
    elseif self.mouseoverselected == item.index then
        self:drawRect(0, y, self.width, item.height, 0.2, 1, 1, 1)
    end
    local textX = 8
    if row.texture and self.drawTextureScaled then
        self:drawTextureScaled(row.texture, 8, y + 1, 16, 16, 1, 1, 1, 1)
        textX = 28
    end
    local left = fitText(tostring(row.displayName or row.itemId or ""), 234 - textX, UIFont.Small)
    local right = string.format("peso %d | %d | +%d/lv | lv%d | $%d", math.floor(tonumber(row.chance) or 0), math.floor(tonumber(row.baseAmount) or 0), math.floor(tonumber(row.extraPerLevel) or 0), math.floor(tonumber(row.minLevel) or 1), math.floor(tonumber(row.price) or 0))
    self:drawText(left, textX, y + 2, 1, 1, 1, 1, UIFont.Small)
    self:drawText(right, 240, y + 2, 0.95, 0.85, 0.72, 1, UIFont.Small)
    return y + item.height
end

function ZRZ_OutpostAdminPicker:populateList()
    if self.activeTab == "factions" then
        local selectedId = self.lastSelectedFactionId
        if not selectedId then
            local current = self:getSelectedFactionData()
            selectedId = current and current.id or nil
        end
        self.listbox:clear()
        -- The server answers "cannot query" while the engine has not read the
        -- faction list yet, so say that instead of showing an empty list.
        self.leftTitle:setName(self.factionLedgerCanQuery == false
            and "Faccoes (lista do servidor indisponivel)"
            or "Faccoes do servidor")
        for _, row in ipairs(self.factionRows or {}) do
            local item = self.listbox:addItem(tostring(row.name or row.id), row)
            item.height = ROW_HGT
            if selectedId and tostring(row.id) == tostring(selectedId) then
                self.listbox.selected = #self.listbox.items
            end
        end
        if self.listbox.selected <= 0 and #self.listbox.items > 0 then self.listbox.selected = 1 end
        return
    end

    if self.activeTab == "templates" then
        local selectedType = self.lastSelectedTemplateType
        self.listbox:clear()
        self.leftTitle:setName("Templates por categoria")
        local typeIds = {}
        for typeId in pairs(TYPE_ORDER) do typeIds[#typeIds + 1] = typeId end
        table.sort(typeIds, function(a, b) return (TYPE_ORDER[a] or 999) < (TYPE_ORDER[b] or 999) end)
        for _, typeId in ipairs(typeIds) do
            local row = self.listbox:addItem(typeLabel(typeId), { isTemplate = true, typeId = typeId, title = typeLabel(typeId) })
            row.height = ROW_HGT
            if selectedType and selectedType == typeId then
                self.listbox.selected = #self.listbox.items
            end
        end
        if self.listbox.selected <= 0 and #self.listbox.items > 0 then self.listbox.selected = 1 end
        return
    end

    self.leftTitle:setName("Categorias e localidades")
    local selectedId = self.lastSelectedOutpostId
    if not selectedId then
        local current = self:getSelectedOutpostData()
        selectedId = current and current.id or nil
    end
    self.listbox:clear()
    local rows = outpostsArray()
    local currentCategory = nil
    local firstSelectable = nil
    for _, data in ipairs(rows) do
        local category = tostring(data.typeLabel or "-")
        if category ~= currentCategory then
            if currentCategory ~= nil then
                local spacer = self.listbox:addItem("spacer_" .. tostring(category), { isSpacer = true })
                spacer.height = SPACER_HGT
            end
            currentCategory = category
            local header = self.listbox:addItem("header_" .. tostring(category), {
                isHeader = true,
                title = category,
                collapsed = self.collapsedCategories[category] == true,
            })
            header.height = HEADER_HGT
        end
        if self.collapsedCategories[category] ~= true then
            local row = self.listbox:addItem(tostring(data.locationLabel or data.definition.name or data.id), data)
            row.height = ROW_HGT
            if not firstSelectable then
                firstSelectable = #self.listbox.items
            end
            if selectedId and tostring(data.id) == tostring(selectedId) then
                self.listbox.selected = #self.listbox.items
            end
        end
    end
    if #self.listbox.items > 0 and self.listbox.selected <= 0 and firstSelectable then
        self.listbox.selected = firstSelectable
    end
end

function ZRZ_OutpostAdminPicker:getSelectedOutpostData()
    local item = self.listbox.items[self.listbox.selected]
    if not item or not item.item or item.item.isHeader or item.item.isSpacer then return nil end
    return item.item
end

function ZRZ_OutpostAdminPicker:getSelectedFactionData()
    local item = self.listbox.items[self.listbox.selected]
    local row = item and item.item or nil
    -- Only ledger rows carry a balance, so this never picks up an outpost row
    -- left in the listbox from a previous tab.
    return row and row.rubyBalance ~= nil and row or nil
end

function ZRZ_OutpostAdminPicker:getSelectedTemplateData()
    local item = self.listbox.items[self.listbox.selected]
    return item and item.item and item.item.isTemplate and item.item or nil
end

function ZRZ_OutpostAdminPicker:getSelectedEditorItem()
    local item = self.itemList.items[self.itemList.selected]
    return item and item.item or nil
end

function ZRZ_OutpostAdminPicker:refreshEditorList()
    self.itemList:clear()
    table.sort(self.editorItems, function(a, b) return tostring(a.itemId) < tostring(b.itemId) end)
    for _, row in ipairs(self.editorItems) do
        local item = self.itemList:addItem(tostring(row.itemId), row)
        item.height = ROW_HGT
    end
end

function ZRZ_OutpostAdminPicker:loadSelectedOutpost()
    local selected = self:getSelectedOutpostData()
    if not selected then return end
    local snapshot = C and C.getSnapshot and C.getSnapshot() or {}
    local definition = selected.definition or {}
    local runtime = selected.runtime or {}
    local typeProfile = resolveTypeProfile(snapshot, definition) or {}
    local shopProfile = resolveShopProfile(snapshot, definition) or {}

    self.editorItems = editorRows(snapshot, definition)
    self.allowPlayerPricing = shopProfile.allowPlayerPricing == true
    self.cycleEntry:setText(tostring(math.max(1, tonumber(typeProfile.lootCycleHoursOverride) or tonumber(typeProfile.lootCycleHours) or 12)))
    self.itemsPerCycleEntry:setText(tostring(math.max(1, math.floor(tonumber(typeProfile.baseItemsPerCycle) or 1))))
    self.fuelPriceEntry:setText(tostring(math.max(0, tonumber(typeProfile.fuelPricePerLiter) or 0)))
    self.togglePricingButton:setTitle(self.allowPlayerPricing and "Preco da faccao: ON" or "Preco da faccao: OFF")
    self.summaryLabel:setName(fitText("Selecionado: " .. tostring(selected.id) .. " | dono " .. tostring(runtime.ownerFactionNameCached or "-") .. " | loot " .. tostring(#self.editorItems) .. " itens", self.width - (UI_BORDER_SPACING * 2), UIFont.Small))
    self.editorTitle:setName("Configuracao: " .. tostring(definition.name or selected.id))
    self:refreshEditorList()
    self:clearItemFields()
end

function ZRZ_OutpostAdminPicker:loadSelectedTemplate()
    local selected = self:getSelectedTemplateData()
    if not selected then return end
    local snapshot = C and C.getSnapshot and C.getSnapshot() or {}
    local definition = { type = selected.typeId, lootProfileId = selected.typeId .. "_default", shopProfileId = selected.typeId .. "_default" }
    local typeProfile = resolveTypeProfile(snapshot, definition) or {}
    local shopProfile = resolveShopProfile(snapshot, definition) or {}

    self.editorItems = editorRows(snapshot, definition)
    self.allowPlayerPricing = shopProfile.allowPlayerPricing == true
    self.cycleEntry:setText(tostring(math.max(1, tonumber(typeProfile.lootCycleHoursOverride) or tonumber(typeProfile.lootCycleHours) or 12)))
    self.itemsPerCycleEntry:setText(tostring(math.max(1, math.floor(tonumber(typeProfile.baseItemsPerCycle) or 1))))
    self.fuelPriceEntry:setText(tostring(math.max(0, tonumber(typeProfile.fuelPricePerLiter) or 0)))
    self.togglePricingButton:setTitle(self.allowPlayerPricing and "Preco da faccao: ON" or "Preco da faccao: OFF")
    self.summaryLabel:setName(fitText("Template da categoria " .. typeLabel(selected.typeId) .. " | " .. tostring(#self.editorItems) .. " itens", self.width - (UI_BORDER_SPACING * 2), UIFont.Small))
    self.editorTitle:setName("Template: " .. typeLabel(selected.typeId))
    self:refreshEditorList()
    self:clearItemFields()
end

function ZRZ_OutpostAdminPicker:setActiveTab(tab)
    if self.activeTab == tab then return end
    self.activeTab = tab
    self.lastSelectedOutpostId = nil
    self.lastSelectedTemplateType = nil
    self.lastSelectedFactionId = nil
    self.lastSelectedItemId = nil
    self.editorItems = {}
    self:clearItemFields()
    self.listbox.selected = 0
    self.listbox.doDrawItem = tab == "factions" and self.doDrawFactionItem or self.doDrawOutpostItem

    local factions = tab == "factions"
    for _, widget in ipairs(self.lootEditorWidgets or {}) do widget:setVisible(not factions) end
    for _, widget in ipairs(self.factionWidgets or {}) do widget:setVisible(factions) end
    self.editorTitle:setName(factions and "Ledger de OutCoin da faccao" or "Configuracao")

    self.saveButton:setVisible(not factions)
    self.saveButton:setTitle(tab == "templates" and "Salvar template" or "Salvar")
    self.applyTemplateButton:setVisible(tab == "templates")
    self.restoreBundledTemplateButton:setVisible(tab == "templates")
    self.resetTemplateButton:setVisible(tab == "outposts")
    self.releaseOutpostButton:setVisible(tab == "outposts")
    self.deleteOutpostButton:setVisible(tab == "outposts")
    self.reloadButton:setVisible(not factions)

    if factions then
        self.summaryLabel:setName("-")
        self:requestFactionLedger()
    end
    self:populateList()
end

function ZRZ_OutpostAdminPicker:onShowOutpostsTab()
    self:setActiveTab("outposts")
end

function ZRZ_OutpostAdminPicker:onShowTemplatesTab()
    self:setActiveTab("templates")
end

function ZRZ_OutpostAdminPicker:onShowFactionsTab()
    self:setActiveTab("factions")
end

function ZRZ_OutpostAdminPicker:requestFactionLedger()
    if C and C.sendRequest then
        C.sendRequest("requestAdminFactionLedger", {})
    end
end

function ZRZ_OutpostAdminPicker:loadSelectedFaction()
    local selected = self:getSelectedFactionData()
    local maxW = self.width - (UI_BORDER_SPACING + LEFT_COL_W + SECTION_GAP) - UI_BORDER_SPACING
    if not selected then
        self.factionHeaderLabel:setName("Selecione uma faccao")
        self.factionMetaLabel:setName("-")
        self.factionBalanceLabel:setName("Saldo: - OutCoin")
        self.factionEarnedLabel:setName("-")
        self.factionSpentLabel:setName("-")
        self.factionWarningLabel:setName("")
        self.summaryLabel:setName(tostring(#(self.factionRows or {})) .. " faccoes no ledger")
        return
    end

    local header = tostring(selected.name or selected.id)
    if selected.tag and tostring(selected.tag) ~= "" then
        header = "[" .. tostring(selected.tag) .. "] " .. header
    end
    self.factionHeaderLabel:setName(fitText(header, maxW, UIFont.Medium))
    self.factionMetaLabel:setName(fitText(
        "Fundador: " .. tostring(selected.founder or "-")
            .. " | Membros: " .. tostring(math.floor(tonumber(selected.memberCount) or 0))
            .. " | Online: " .. tostring(math.floor(tonumber(selected.onlineCount) or 0))
            .. " | Postos: " .. tostring(math.floor(tonumber(selected.outpostCount) or 0)),
        maxW, UIFont.Small))
    self.factionBalanceLabel:setName("Saldo: " .. tostring(math.floor(tonumber(selected.rubyBalance) or 0)) .. " OutCoin")

    local stats = type(selected.stats) == "table" and selected.stats or {}
    self.factionEarnedLabel:setName(fitText(
        "Ganhos: " .. tostring(math.floor(tonumber(stats.kills) or 0)) .. " por abates | "
            .. tostring(math.floor(tonumber(stats.onlineRubyGranted) or 0)) .. " por tempo online",
        maxW, UIFont.Small))
    self.factionSpentLabel:setName(fitText(
        "Gastos: " .. tostring(math.floor(tonumber(stats.spentOnMaintenance) or 0)) .. " manutencao | "
            .. tostring(math.floor(tonumber(stats.spentOnLevels) or 0)) .. " niveis | "
            .. tostring(math.floor(tonumber(stats.spentOnBids) or 0)) .. " lances",
        maxW, UIFont.Small))
    self.factionWarningLabel:setName(selected.resolved == false
        and fitText("Faccao nao encontrada no servidor. O saldo fica guardado por 7 dias.", maxW, UIFont.Small)
        or "")
    self.summaryLabel:setName(fitText(
        "Selecionado: " .. tostring(selected.name or selected.id)
            .. " | " .. tostring(math.floor(tonumber(selected.rubyBalance) or 0)) .. " OutCoin"
            .. " | " .. tostring(#(self.factionRows or {})) .. " faccoes no ledger",
        self.width - (UI_BORDER_SPACING * 2), UIFont.Small))
end

function ZRZ_OutpostAdminPicker:sendRubyAdjustment(mode)
    local selected = self:getSelectedFactionData()
    if not selected or not C or not C.sendRequest then return end
    local amount = math.floor(tonumber(self.rubyAmountEntry:getText()) or 0)
    if amount < 0 or (mode ~= "set" and amount <= 0) then
        if C.showHalo then C.showHalo("Informe uma quantidade valida de OutCoin.", 255, 140, 90) end
        return
    end
    C.sendRequest("requestAdminAdjustFactionRuby", {
        factionId = selected.id,
        factionName = selected.name,
        mode = mode,
        amount = amount,
    })
end

function ZRZ_OutpostAdminPicker:onAddRuby()
    self:sendRubyAdjustment("add")
end

function ZRZ_OutpostAdminPicker:onRemoveRuby()
    self:sendRubyAdjustment("remove")
end

function ZRZ_OutpostAdminPicker:onSetRuby()
    self:sendRubyAdjustment("set")
end

function ZRZ_OutpostAdminPicker:clearItemFields()
    self.itemIdEntry:setText("")
    self.chanceEntry:setText("100")
    self.baseAmountEntry:setText("1")
    self.extraPerLevelEntry:setText("0")
    self.minLevelEntry:setText("1")
    self.priceEntry:setText("0")
end

function ZRZ_OutpostAdminPicker:fillItemFields(row)
    if not row then return end
    self.itemIdEntry:setText(tostring(row.itemId or ""))
    self.chanceEntry:setText(tostring(math.floor(tonumber(row.chance) or 100)))
    self.baseAmountEntry:setText(tostring(math.floor(tonumber(row.baseAmount) or 1)))
    self.extraPerLevelEntry:setText(tostring(math.floor(tonumber(row.extraPerLevel) or 0)))
    self.minLevelEntry:setText(tostring(math.floor(tonumber(row.minLevel) or 1)))
    self.priceEntry:setText(tostring(math.floor(tonumber(row.price) or 0)))
end

function ZRZ_OutpostAdminPicker:prerender()
    ISPanel.prerender(self)
    self:drawRectBorder(UI_BORDER_SPACING - 1, self.leftTitle:getY() - 4, self.listbox.width + 2, self.listbox.height + (self.leftTitle:getHeight() + 12), 0.55, 0.18, 0.24, 0.34)

    if self.activeTab == "factions" then
        local generation = tonumber(self.factionLedgerGeneration) or 0
        if generation ~= self.lastFactionLedgerGeneration then
            self.lastFactionLedgerGeneration = generation
            self:populateList()
            self.lastSelectedFactionId = nil
        end
        local selected = self:getSelectedFactionData()
        local selectedId = selected and selected.id or nil
        if selectedId ~= self.lastSelectedFactionId then
            self.lastSelectedFactionId = selectedId
            self:loadSelectedFaction()
        end
        return
    end

    local snapshot = C and C.getSnapshot and C.getSnapshot() or {}
    local revision = tonumber(snapshot.stateRevision) or 0
    local snapshotGeneration = tonumber(snapshot.snapshotGeneration) or 0
    if revision ~= self.lastRevision or snapshotGeneration ~= self.lastSnapshotGeneration then
        local selectedOutpost = self:getSelectedOutpostData()
        local selectedTemplate = self:getSelectedTemplateData()
        local selectedOutpostId = selectedOutpost and selectedOutpost.id or self.lastSelectedOutpostId
        local selectedTemplateType = selectedTemplate and selectedTemplate.typeId or self.lastSelectedTemplateType
        self.lastRevision = revision
        self.lastSnapshotGeneration = snapshotGeneration
        self.lastSelectedOutpostId = selectedOutpostId
        self.lastSelectedTemplateType = selectedTemplateType
        self:populateList()
        -- Keep the same row selected while forcing the editor to reload the
        -- authoritative values received in the new snapshot.
        self.lastSelectedOutpostId = nil
        self.lastSelectedTemplateType = nil
    end
    local selectedItem = self.listbox.items[self.listbox.selected]
    if selectedItem and selectedItem.item and selectedItem.item.isHeader then
        local headerKey = tostring(selectedItem.item.title or "")
        if headerKey ~= "" and self.lastHeaderToggleKey ~= headerKey then
            self.lastHeaderToggleKey = headerKey
            self.collapsedCategories[headerKey] = not (self.collapsedCategories[headerKey] == true)
            self.listbox.selected = 0
            self.lastSelectedOutpostId = nil
            self:populateList()
        end
    else
        self.lastHeaderToggleKey = nil
    end
    if self.activeTab == "templates" then
        local selected = self:getSelectedTemplateData()
        local selectedType = selected and selected.typeId or nil
        if selectedType ~= self.lastSelectedTemplateType then
            self.lastSelectedTemplateType = selectedType
            self:loadSelectedTemplate()
        end
    else
        local selected = self:getSelectedOutpostData()
        local selectedId = selected and selected.id or nil
        if selectedId ~= self.lastSelectedOutpostId then
            self.lastSelectedOutpostId = selectedId
            self:loadSelectedOutpost()
        end
    end
    local selectedItem = self:getSelectedEditorItem()
    if selectedItem and self.lastSelectedItemId ~= selectedItem.itemId then
        self.lastSelectedItemId = selectedItem.itemId
        self:fillItemFields(selectedItem)
    elseif not selectedItem then
        self.lastSelectedItemId = nil
    end
end

function ZRZ_OutpostAdminPicker:onTogglePricing()
    self.allowPlayerPricing = not self.allowPlayerPricing
    self.togglePricingButton:setTitle(self.allowPlayerPricing and "Preco da faccao: ON" or "Preco da faccao: OFF")
end

function ZRZ_OutpostAdminPicker:onAddOrUpdateItem()
    local itemId = ZRZ.trim(self.itemIdEntry:getText(), 128)
    if itemId == "" then return end
    local row = {
        itemId = itemId,
        chance = math.max(0, math.min(100, tonumber(self.chanceEntry:getText()) or 100)),
        baseAmount = math.max(1, math.floor(tonumber(self.baseAmountEntry:getText()) or 1)),
        extraPerLevel = math.max(0, math.floor(tonumber(self.extraPerLevelEntry:getText()) or 0)),
        minLevel = math.max(1, math.floor(tonumber(self.minLevelEntry:getText()) or 1)),
        price = math.max(0, math.floor(tonumber(self.priceEntry:getText()) or 0)),
    }
    local updated = false
    for index, existing in ipairs(self.editorItems) do
        if tostring(existing.itemId) == itemId then
            self.editorItems[index] = row
            updated = true
            break
        end
    end
    if not updated then
        self.editorItems[#self.editorItems + 1] = row
    end
    self:refreshEditorList()
end

function ZRZ_OutpostAdminPicker:onRemoveItem()
    local selected = self:getSelectedEditorItem()
    if not selected then return end
    for index = #self.editorItems, 1, -1 do
        if tostring(self.editorItems[index].itemId) == tostring(selected.itemId) then
            table.remove(self.editorItems, index)
        end
    end
    self.itemList.selected = 0
    self.lastSelectedItemId = nil
    self:refreshEditorList()
    self:clearItemFields()
end

function ZRZ_OutpostAdminPicker:onRefresh()
    if not C or not C.sendRequest then return end
    if self.activeTab == "factions" then
        self:requestFactionLedger()
        return
    end
    C.sendRequest("requestAdminSnapshot", {})
end

function ZRZ_OutpostAdminPicker:onReloadFiles()
    if C and C.sendRequest then
        C.sendRequest("reloadEditableOutpostData", {})
    end
end

function ZRZ_OutpostAdminPicker:onSave()
    if self.activeTab == "templates" then
        local selected = self:getSelectedTemplateData()
        if selected and C and C.sendRequest then
            C.sendRequest("saveCategoryLootTemplate", self:buildTemplatePayload(selected.typeId))
        end
        return
    end
    local selected = self:getSelectedOutpostData()
    if not selected or not C or not C.sendRequest then return end
    C.sendRequest("saveAdminOutpostConfig", {
        outpostId = selected.id,
        lootCycleHours = tonumber(self.cycleEntry:getText()) or 12,
        baseItemsPerCycle = tonumber(self.itemsPerCycleEntry:getText()) or 1,
        fuelPricePerLiter = tonumber(self.fuelPriceEntry:getText()) or 0,
        allowPlayerPricing = self.allowPlayerPricing == true,
        items = self.editorItems,
    })
end

function ZRZ_OutpostAdminPicker:buildTemplatePayload(typeId)
    return {
        typeId = typeId,
        lootCycleHours = tonumber(self.cycleEntry:getText()) or 12,
        baseItemsPerCycle = tonumber(self.itemsPerCycleEntry:getText()) or 1,
        fuelPricePerLiter = tonumber(self.fuelPriceEntry:getText()) or 0,
        allowPlayerPricing = self.allowPlayerPricing == true,
        items = self.editorItems,
    }
end

function ZRZ_OutpostAdminPicker:onApplyTemplate()
    local selected = self:getSelectedTemplateData()
    if selected and C and C.sendRequest then
        C.sendRequest("applyCategoryLootTemplate", self:buildTemplatePayload(selected.typeId))
    end
end

function ZRZ_OutpostAdminPicker:onRestoreBundledTemplate()
    local selected = self:getSelectedTemplateData()
    if selected and C and C.sendRequest then
        C.sendRequest("restoreBundledCategoryLootTemplate", { typeId = selected.typeId, applyToOutposts = true })
    end
end

function ZRZ_OutpostAdminPicker:onResetOutpostTemplate()
    local selected = self:getSelectedOutpostData()
    if selected and C and C.sendRequest then
        C.sendRequest("resetOutpostToCategoryTemplate", { outpostId = selected.id })
    end
end

local function onReleaseOutpostModalResponse(target, button, internal)
    local chosen = internal
    if chosen == nil and button and type(button) == "table" then chosen = button.internal end
    if chosen ~= "YES" then return end
    local outpostId = target and target.zrzOutpostId or nil
    if outpostId and C and C.sendRequest then
        C.sendRequest("requestAdminReleaseOutpost", { outpostId = outpostId })
    end
end

function ZRZ_OutpostAdminPicker:onReleaseOutpost()
    local selected = self:getSelectedOutpostData()
    local runtime = selected and selected.runtime or nil
    if not selected or not runtime or runtime.status ~= "owned" then return end
    local modal = ISModalDialog:new(0, 0, 440, 180,
        "Libertar este posto de " .. tostring(runtime.ownerFactionNameCached or "a faccao")
            .. "?\n\nA posse e os dados operacionais do posto serao limpos.",
        true, self, onReleaseOutpostModalResponse)
    self.zrzOutpostId = selected.id
    modal:initialise()
    modal:addToUIManager()
end

local function onDeleteOutpostModalResponse(target, button, internal)
    local chosen = internal
    if chosen == nil and button and type(button) == "table" then chosen = button.internal end
    if chosen ~= "YES" then return end
    local outpostId = target and target.zrzDeleteOutpostId or nil
    if outpostId and C and C.sendRequest then
        C.sendRequest("requestAdminDeleteOutpost", { outpostId = outpostId })
    end
end

function ZRZ_OutpostAdminPicker:onDeleteOutpost()
    local selected = self:getSelectedOutpostData()
    if not selected then return end
    local runtime = selected.runtime or {}
    if runtime.status == "owned" and runtime.ownerFactionId then
        if C and C.showHalo then C.showHalo("Liberte o posto antes de exclui-lo.", 255, 140, 90) end
        return
    end
    local modal = ISModalDialog:new(0, 0, 440, 180,
        "Excluir definitivamente o posto avancado \"" .. tostring(selected.definition and selected.definition.name or selected.id)
            .. "\"?\n\nEsta acao remove a configuracao do posto e nao pode ser desfeita.",
        true, self, onDeleteOutpostModalResponse)
    self.zrzDeleteOutpostId = selected.id
    modal:initialise()
    modal:addToUIManager()
end

function ZRZ_OutpostAdminPicker:onClose()
    self:removeFromUIManager()
    ZRZ_OutpostAdminPicker.instance = nil
end

-- The ledger arrives as its own server push instead of riding the outpost
-- snapshot, so it stays out of the payload every player receives.
if C and C.registerServerHandler then
    C.registerServerHandler("adminFactionLedger", function(args)
        local ui = ZRZ_OutpostAdminPicker.instance
        if not ui then return end
        ui.factionRows = type(args.factions) == "table" and args.factions or {}
        ui.factionLedgerCanQuery = args.canQuery == true
        ui.factionLedgerGeneration = (tonumber(ui.factionLedgerGeneration) or 0) + 1
    end)
end

function ZRZ_OutpostAdminPicker.open()
    if C and C.sendRequest then
        C.sendRequest("requestAdminSnapshot", {})
    end
    if ZRZ_OutpostAdminPicker.instance then
        ZRZ_OutpostAdminPicker.instance:onClose()
    end
    local w, h = 1040, 700
    local core = getCore()
    local ui = ZRZ_OutpostAdminPicker:new((core:getScreenWidth() - w) / 2, (core:getScreenHeight() - h) / 2, w, h)
    ui:initialise()
    ui:instantiate()
    ui:addToUIManager()
    ui:setAlwaysOnTop(true)
    ZRZ_OutpostAdminPicker.instance = ui
end

local originalCreate = ISAdminPanelUI.create
function ISAdminPanelUI:create()
    originalCreate(self)
    if self.zrzOutpostAdminButton then return end

    local anchorY = self.cancel:getY()
    self.zrzOutpostAdminButton = ISButton:new(self.cancel:getX(), anchorY, self.cancel:getWidth(), self.cancel:getHeight(), "Admin Postos", self, ISAdminPanelUI.onOptionMouseDown)
    self.zrzOutpostAdminButton.internal = "ZRZ_OUTPOST_ADMIN"
    self.zrzOutpostAdminButton:initialise()
    self.zrzOutpostAdminButton:instantiate()
    self.zrzOutpostAdminButton.borderColor = self.buttonBorderColor
    self.zrzOutpostAdminButton.tooltip = "Abre o painel administrativo dos postos avancados do Refugio Z."
    self:addChild(self.zrzOutpostAdminButton)

    self.cancel:setY(anchorY + self.zrzOutpostAdminButton:getHeight() + UI_BORDER_SPACING)
    self:setHeight(self.cancel:getBottom() + UI_BORDER_SPACING + 1)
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
        ZRZ_OutpostAdminPicker.open()
        self:updateButtons()
        return
    end
    return originalMouseDown(self, button, x, y)
end
