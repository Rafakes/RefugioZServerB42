if isServer() and not isClient() then return end

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISModalDialog"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostUiLoaded then return end
ZRZ._outpostUiLoaded = true

local C = ZRZ.Outposts and ZRZ.Outposts.Client or nil
local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local UI_BORDER_SPACING = 10
local BUTTON_HGT = FONT_HGT_SMALL + 6
local TAB_HGT = BUTTON_HGT + 4
local TOP_BUTTON_W = 108
local TOP_BUTTON_GAP = 8
local HEADER_GAP = 8
local HEADER_TEXT_RIGHT_RESERVE = (TOP_BUTTON_W * 2) + TOP_BUTTON_GAP + 28

local function getSnapshot()
    return C and C.getSnapshot and C.getSnapshot() or {}
end

local function getPlayerObj()
    return getPlayer()
end

local function requestOutpostDetail(outpostId)
    if outpostId and C and C.requestOutpostDetail then
        C.requestOutpostDetail(outpostId)
    end
end

local function releaseOutpostDetail(outpostId)
    if outpostId and C and C.releaseOutpostDetail then
        C.releaseOutpostDetail(outpostId)
    end
end

local function isAdminBypass(playerObj)
    if not playerObj then return false end
    local ok, result = pcall(function()
        return playerObj:isAccessLevel("admin") or playerObj:isAccessLevel("gm")
    end)
    if ok and result then return true end
    local okLevel, level = pcall(function() return string.lower(tostring(playerObj:getAccessLevel() or "")) end)
    return okLevel and (level == "admin" or level == "gm")
end

local function isOwnerFaction(snapshot, runtime)
    if not snapshot or not runtime or not runtime.ownerFactionId then return false end
    return tostring(snapshot.playerFactionId or "") ~= "" and tostring(snapshot.playerFactionId) == tostring(runtime.ownerFactionId)
end

local function canOpenManager(snapshot, runtime, playerObj)
    return isAdminBypass(playerObj) or isOwnerFaction(snapshot, runtime)
end

local function isFounderPlayer(runtime)
    local playerObj = getPlayerObj()
    if not playerObj or not runtime then return false end
    local founder = tostring(runtime.founderUser or "")
    if founder == "" then return false end
    local ok, username = pcall(function() return tostring(playerObj:getUsername() or "") end)
    return ok and string.lower(username) == string.lower(founder)
end

local function trimLabel(text, maxLen)
    text = tostring(text or "")
    if #text <= maxLen then return text end
    return string.sub(text, 1, math.max(1, maxLen - 1)) .. "."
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

local function itemDisplayName(itemId)
    return ZRZ.outpostItemDisplayName(itemId)
end

local itemTextureCache = {}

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

local function aggregateInventory(runtime)
    local rows = {}
    local byItem = {}
    for _, entry in ipairs(runtime and runtime.inventory and runtime.inventory.items or {}) do
        local itemId = tostring(entry.itemId or "")
        if itemId ~= "" then
            local row = byItem[itemId]
            if not row then
                row = { itemId = itemId, displayName = itemDisplayName(itemId), texture = itemTexture(itemId), amount = 0 }
                byItem[itemId] = row
                rows[#rows + 1] = row
            end
            row.amount = row.amount + math.floor(tonumber(entry.amount) or 0)
        end
    end
    table.sort(rows, function(a, b)
        if a.displayName ~= b.displayName then return a.displayName < b.displayName end
        return a.itemId < b.itemId
    end)
    return rows
end

local function aggregateListings(runtime)
    local rows = {}
    for _, listing in ipairs(runtime and runtime.shop and runtime.shop.listings or {}) do
        if listing and listing.itemId and (tonumber(listing.amount) or 0) > 0 then
            rows[#rows + 1] = {
                listingId = tostring(listing.listingId or ""),
                itemId = tostring(listing.itemId),
                displayName = itemDisplayName(listing.itemId),
                texture = itemTexture(listing.itemId),
                amount = math.floor(tonumber(listing.amount) or 0),
                unitPrice = math.floor(tonumber(listing.unitPrice) or 0),
            }
        end
    end
    table.sort(rows, function(a, b)
        if a.displayName ~= b.displayName then return a.displayName < b.displayName end
        if a.itemId ~= b.itemId then return a.itemId < b.itemId end
        return a.listingId < b.listingId
    end)
    return rows
end

local function findShopProfile(snapshot, definition)
    local profiles = snapshot and snapshot.shopProfiles or {}
    if not definition then return nil end
    local requested = tostring(definition.shopProfileId or "")
    if requested ~= "" and profiles[requested] then
        return profiles[requested]
    end
    local typed = tostring(definition.type or "") .. "_default"
    return profiles[typed] or profiles[definition.type]
end

local function currentConfigPrice(snapshot, runtime, definition, itemId)
    if not itemId then return 0 end
    local custom = runtime and runtime.shop and runtime.shop.customPrices and runtime.shop.customPrices[itemId]
    if runtime and runtime.shop and runtime.shop.allowPlayerPricing == true and custom ~= nil then
        return math.max(0, math.floor(tonumber(custom) or 0))
    end
    local profile = findShopProfile(snapshot, definition) or {}
    local prices = profile.prices or {}
    return math.max(0, math.floor(tonumber(prices[itemId]) or 0))
end

local function contestLeaderText(runtime)
    local contest = runtime and runtime.contest or nil
    if not contest then return "-" end
    local leaderId = tostring(contest.winnerFactionId or "")
    if leaderId == "" then return "-" end
    for _, bid in ipairs(contest.bids or {}) do
        if tostring(bid.factionId or "") == leaderId then
            return tostring(bid.factionName or leaderId) .. " (" .. tostring(math.floor(tonumber(bid.ruby) or 0)) .. " OutCoin)"
        end
    end
    return leaderId .. " (" .. tostring(math.floor(tonumber(contest.winnerRuby) or 0)) .. " OutCoin)"
end

local function contestRows(runtime)
    local rows = {}
    for _, bid in ipairs(runtime and runtime.contest and runtime.contest.bids or {}) do
        rows[#rows + 1] = {
            factionId = tostring(bid.factionId or ""),
            factionName = tostring(bid.factionName or bid.factionId or "-"),
            ruby = math.floor(tonumber(bid.ruby) or 0),
            order = math.floor(tonumber(bid.order) or 0),
        }
    end
    table.sort(rows, function(a, b)
        if a.ruby ~= b.ruby then return a.ruby > b.ruby end
        return a.order < b.order
    end)
    return rows
end

local function degradationPercent(runtime)
    local current = tonumber(runtime and runtime.degradationCurrent) or 0
    local maxValue = tonumber(runtime and runtime.degradationMax) or 0
    if maxValue <= 0 then return 0 end
    return (current / maxValue) * 100
end

local function generatorIsActive(runtime)
    return tostring(runtime and runtime.lastSeenGeneratorState or "missing") == "active"
end

-- Shows the rate the server is actually burning, not the nominal base rate:
-- an unpowered outpost dies several times faster and the panel would otherwise
-- promise hours the faction does not have.
local function currentDecayRate(runtime)
    local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
    if not ZRZ.outpostDecayRate then
        return tonumber(opts.baseDecayPerRealHour) or 1.0
    end
    return ZRZ.outpostDecayRate(opts, generatorIsActive(runtime), runtime and runtime.hasZombiesNearby == true)
end

local function estimatedRealHoursLeft(runtime)
    local rate = currentDecayRate(runtime)
    if rate <= 0 then return 0 end
    return (tonumber(runtime and runtime.degradationCurrent) or 0) / rate
end

local function estimatedRealHoursMax(runtime)
    local rate = currentDecayRate(runtime)
    if rate <= 0 then return 0 end
    return (tonumber(runtime and runtime.degradationMax) or 0) / rate
end

local function generatorStateText(runtime)
    local value = tostring(runtime and runtime.lastSeenGeneratorState or runtime and runtime.generator and runtime.generator.state or "missing")
    if value == "active" then return "Gerador ativo" end
    if value == "nofuel" then return "Gerador sem combustivel" end
    if value == "inactive" then return "Gerador desligado" end
    return "Gerador ausente"
end

local function outpostSafetyState(runtime)
    local contest = runtime and runtime.contest or {}
    if contest.open then
        return "Contestavel", { r = 0.82, g = 0.22, b = 0.22, a = 1 }
    end
    local percent = degradationPercent(runtime)
    if percent <= 40 then
        return "Atencao", { r = 0.90, g = 0.68, b = 0.18, a = 1 }
    end
    return "Seguro", { r = 0.22, g = 0.72, b = 0.32, a = 1 }
end

local function hoursUntilContest(runtime)
    local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
    local threshold = tonumber(opts.contestThresholdPercent) or 20
    local currentPercent = degradationPercent(runtime)
    if currentPercent <= threshold then return 0 end
    local currentHours = estimatedRealHoursLeft(runtime)
    local maxHours = estimatedRealHoursMax(runtime)
    local thresholdHours = maxHours * (threshold / 100)
    return math.max(0, currentHours - thresholdHours)
end

local function inventoryPercent(runtime)
    local totalItems = tonumber(runtime and runtime.inventory and runtime.inventory.totalItems) or 0
    local maxItems = tonumber(runtime and runtime.inventory and runtime.inventory.maxItems) or 0
    if maxItems <= 0 then return 0 end
    return math.max(0, math.min(100, (totalItems / maxItems) * 100))
end

local function buildStatusLines(definition, runtime, snapshot)
    local lines = {}
    local contest = runtime and runtime.contest or {}
    lines[#lines + 1] = "Tipo: " .. string.upper(tostring(definition and definition.type or "desconhecido"))
    lines[#lines + 1] = "Saude do decaimento: " .. string.format("%.0f%%", degradationPercent(runtime))
    local decayLine = "Tempo de decaimento: " .. string.format("%.1fh / %.1fh", estimatedRealHoursLeft(runtime), estimatedRealHoursMax(runtime))
    if runtime and runtime.status == "owned" and not generatorIsActive(runtime) then
        local opts = ZRZ.getOutpostSandboxOptions and ZRZ.getOutpostSandboxOptions() or {}
        decayLine = decayLine .. string.format(" (%.1fx sem gerador)", tonumber(opts.noGeneratorDecayMultiplier) or 3.0)
    end
    lines[#lines + 1] = decayLine
    lines[#lines + 1] = generatorStateText(runtime)
    lines[#lines + 1] = contest.open and "Janela de disputa: aberta agora" or "Janela de disputa em: " .. string.format("%.1fh", hoursUntilContest(runtime))
    lines[#lines + 1] = "Disputa: " .. (contest.open and "ABERTA" or "fechada")
    if contest.open then
        lines[#lines + 1] = "Lider da disputa: " .. contestLeaderText(runtime)
    end
    return lines
end

local function listSelectionKey(list, field)
    local item = list and list.items and list.items[list.selected] or nil
    return item and item.item and item.item[field] or nil
end

local function restoreSelectionByKey(list, rows, field, selectedKey)
    if not list then return end
    list.selected = 0
    if not selectedKey then return end
    for index, row in ipairs(rows or {}) do
        if tostring(row[field] or "") == tostring(selectedKey) then
            list.selected = index
            return
        end
    end
end

local function setControlEnabled(control, enabled)
    if not control then return end
    enabled = enabled == true
    if control.setEnable then
        control:setEnable(enabled)
    else
        control.enable = enabled
    end
    if control.setEditable then
        pcall(function() control:setEditable(enabled) end)
    end
end

local function styleHeaderButton(button, accent)
    if not button then return end
    button.backgroundColor = accent and { r = 0.16, g = 0.35, b = 0.62, a = 0.95 } or { r = 0.08, g = 0.08, b = 0.08, a = 0.95 }
    button.backgroundColorMouseOver = accent and { r = 0.21, g = 0.42, b = 0.72, a = 1 } or { r = 0.14, g = 0.14, b = 0.14, a = 1 }
    button.borderColor = { r = 0.9, g = 0.9, b = 0.9, a = 0.9 }
    button.textColor = { r = 1, g = 1, b = 1, a = 1 }
    button.textColorMouseOver = { r = 1, g = 1, b = 1, a = 1 }
end

local function layoutBaseChrome(self)
    if not self or not self.closeButton or not self.refreshButton or not self.accessLabel then return end
    local topY = UI_BORDER_SPACING
    local closeX = self.width - UI_BORDER_SPACING - TOP_BUTTON_W
    local refreshX = closeX - TOP_BUTTON_GAP - TOP_BUTTON_W

    self.closeButton:setX(closeX)
    self.closeButton:setY(topY)
    self.closeButton:setWidth(TOP_BUTTON_W)

    self.refreshButton:setX(refreshX)
    self.refreshButton:setY(topY)
    self.refreshButton:setWidth(TOP_BUTTON_W)

    self.headerBottomY = math.max(self.accessLabel:getBottom(), self.closeButton:getBottom())
    self.tabBarY = self.headerBottomY + HEADER_GAP
    self.contentY = self.tabBarY + TAB_HGT + 8
    self.contentH = self.height - self.contentY - UI_BORDER_SPACING
end

-- The data half of these panels, shared with the manager window
-- (ZRZ_OutpostManager.lua) so both read the snapshot the same way.
ZRZ.OutpostUIData = {
    itemTexture = itemTexture,
    aggregateInventory = aggregateInventory,
    aggregateListings = aggregateListings,
    contestRows = contestRows,
    currentConfigPrice = currentConfigPrice,
    degradationPercent = degradationPercent,
    estimatedRealHoursLeft = estimatedRealHoursLeft,
    estimatedRealHoursMax = estimatedRealHoursMax,
    currentDecayRate = currentDecayRate,
    hoursUntilContest = hoursUntilContest,
    inventoryPercent = inventoryPercent,
    isAdminBypass = isAdminBypass,
    isOwnerFaction = isOwnerFaction,
    isFounderPlayer = isFounderPlayer,
    requestOutpostDetail = requestOutpostDetail,
    releaseOutpostDetail = releaseOutpostDetail,
}

ZRZ_OutpostTabPanel = ISPanel:derive("ZRZ_OutpostTabPanel")

function ZRZ_OutpostTabPanel:new(x, y, w, h)
    local o = ISPanel.new(self, x, y, w, h)
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    return o
end

ZRZ_OutpostDecayBar = ISPanel:derive("ZRZ_OutpostDecayBar")

function ZRZ_OutpostDecayBar:new(x, y, w, h)
    local o = ISPanel.new(self, x, y, w, h)
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
    o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
    o.runtime = nil
    return o
end

function ZRZ_OutpostDecayBar:setRuntime(runtime)
    self.runtime = runtime
    local currentHours = estimatedRealHoursLeft(runtime)
    local maxHours = estimatedRealHoursMax(runtime)
    local percent = degradationPercent(runtime)
    local stateText = outpostSafetyState(runtime)
    self.tooltip = string.format(
        "Estado: %s | Degradacao restante: %.1f / %.1f horas reais (%.0f%%).",
        stateText,
        currentHours,
        maxHours,
        percent
    )
end

function ZRZ_OutpostDecayBar:prerender()
    ISPanel.prerender(self)
    local runtime = self.runtime
    local percent = math.max(0, math.min(100, degradationPercent(runtime)))
    local fillRatio = percent / 100
    local fillColor = { r = 0.74, g = 0.22, b = 0.22, a = 0.95 }
    if percent > 66 then
        fillColor = { r = 0.22, g = 0.72, b = 0.32, a = 0.95 }
    elseif percent > 33 then
        fillColor = { r = 0.85, g = 0.64, b = 0.18, a = 0.95 }
    end

    self:drawText("Decaimento", 0, 0, 0.92, 0.92, 0.92, 1, UIFont.Small)
    local timerText = string.format("%.1fh restantes de %.1fh", estimatedRealHoursLeft(runtime), estimatedRealHoursMax(runtime))
    local timerTextWidth = getTextManager():MeasureStringX(UIFont.Small, timerText)
    self:drawText(timerText, math.max(0, self.width - timerTextWidth), 0, 0.75, 0.82, 0.95, 1, UIFont.Small)

    local barY = FONT_HGT_SMALL + 8
    local barH = math.max(16, self.height - barY - 2)
    self:drawRect(0, barY, self.width, barH, 0.65, 0.08, 0.08, 0.08)
    self:drawRectBorder(0, barY, self.width, barH, 0.85, 0.2, 0.38, 0.68)
    if fillRatio > 0 then
        self:drawRect(1, barY + 1, math.max(0, math.floor((self.width - 2) * fillRatio)), math.max(0, barH - 2), fillColor.a, fillColor.r, fillColor.g, fillColor.b)
    end

    local safetyState = outpostSafetyState(runtime)
    local centerLabel = string.format("%.0f%%  |  %s", percent, safetyState)
    if runtime and runtime.contest and runtime.contest.open then
        centerLabel = centerLabel .. "  |  Contestavel"
    end
    local textY = barY + math.floor((barH - FONT_HGT_SMALL) / 2) - 1
    self:drawTextCentre(centerLabel, self.width / 2, textY, 1, 1, 1, 1, UIFont.Small)
end

ZRZ_OutpostBaseWindow = ISPanel:derive("ZRZ_OutpostBaseWindow")

function ZRZ_OutpostBaseWindow:new(x, y, w, h, outpostId)
    local o = ISPanel.new(self, x, y, w, h)
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.93 }
    o.borderColor = { r = 0.18, g = 0.35, b = 0.62, a = 1 }
    o.moveWithMouse = true
    o.outpostId = outpostId
    o.lastRevision = -1
    o.activeTabId = nil
    o.tabButtons = {}
    o.tabPanels = {}
    return o
end

function ZRZ_OutpostBaseWindow:getDefinition()
    local snapshot = getSnapshot()
    return snapshot.definitions and snapshot.definitions[self.outpostId] or nil
end

function ZRZ_OutpostBaseWindow:getRuntime()
    local snapshot = getSnapshot()
    return snapshot.outposts and snapshot.outposts[self.outpostId] or nil
end

function ZRZ_OutpostBaseWindow:getSnapshot()
    return getSnapshot()
end

function ZRZ_OutpostBaseWindow:createBaseChildren(title)
    self.titleLabel = ISLabel:new(UI_BORDER_SPACING, UI_BORDER_SPACING, 20, title, 1, 1, 1, 1, UIFont.Medium, true)
    self.titleLabel:initialise()
    self:addChild(self.titleLabel)

    self.subtitleLabel = ISLabel:new(UI_BORDER_SPACING, self.titleLabel:getBottom() + 6, 20, "-", 0.82, 0.9, 0.82, 1, UIFont.Small, true)
    self.subtitleLabel:initialise()
    self:addChild(self.subtitleLabel)

    self.accessLabel = ISLabel:new(UI_BORDER_SPACING, self.subtitleLabel:getBottom() + 4, 20, "-", 0.95, 0.85, 0.72, 1, UIFont.Small, true)
    self.accessLabel:initialise()
    self:addChild(self.accessLabel)

    self.closeButton = ISButton:new(0, UI_BORDER_SPACING, TOP_BUTTON_W, BUTTON_HGT, getText("UI_Close"), self, self.onClose)
    self.closeButton:initialise()
    styleHeaderButton(self.closeButton, false)
    self:addChild(self.closeButton)

    self.refreshButton = ISButton:new(0, UI_BORDER_SPACING, TOP_BUTTON_W, BUTTON_HGT, "Atualizar", self, self.onRefresh)
    self.refreshButton:initialise()
    styleHeaderButton(self.refreshButton, true)
    self:addChild(self.refreshButton)

    layoutBaseChrome(self)
end

function ZRZ_OutpostBaseWindow:addTab(tabId, title)
    local index = #self.tabButtons + 1
    local buttonW = math.max(100, math.floor((self.width - UI_BORDER_SPACING * 2 - 6 * 3) / 4))
    local x = UI_BORDER_SPACING + ((index - 1) * (buttonW + 6))
    local button = ISButton:new(x, self.tabBarY, buttonW, TAB_HGT, title, self, self.onTabButton)
    button.internal = tabId
    button:initialise()
    self:addChild(button)
    self.tabButtons[#self.tabButtons + 1] = button

    local panel = ZRZ_OutpostTabPanel:new(UI_BORDER_SPACING, self.contentY, self.width - UI_BORDER_SPACING * 2, self.contentH)
    panel:initialise()
    panel:instantiate()
    panel:setVisible(false)
    self:addChild(panel)
    self.tabPanels[tabId] = panel
    return panel
end

function ZRZ_OutpostBaseWindow:onTabButton(button)
    self:setActiveTab(button.internal)
end

function ZRZ_OutpostBaseWindow:setActiveTab(tabId)
    self.activeTabId = tabId
    for _, button in ipairs(self.tabButtons or {}) do
        local active = button.internal == tabId
        button.backgroundColor = active and { r = 0.16, g = 0.35, b = 0.62, a = 0.9 } or { r = 0.08, g = 0.08, b = 0.08, a = 0.9 }
    end
    for id, panel in pairs(self.tabPanels or {}) do
        panel:setVisible(id == tabId)
    end
end

function ZRZ_OutpostBaseWindow:onRefresh()
    requestOutpostDetail(self.outpostId)
    self.lastRevision = -1
end

function ZRZ_OutpostBaseWindow:onClose()
    releaseOutpostDetail(self.outpostId)
    self:removeFromUIManager()
    if ZRZ_OutpostWindow.instance == self then
        ZRZ_OutpostWindow.instance = nil
    end
end

function ZRZ_OutpostBaseWindow:refreshHeader(modeText)
    local definition = self:getDefinition()
    local runtime = self:getRuntime()
    local snapshot = self:getSnapshot()
    if not definition or not runtime then
        self.subtitleLabel:setName("Dados do posto avancado indisponiveis.")
        self.accessLabel:setName("-")
        return false
    end
    self.subtitleLabel:setName(fitText(
        tostring(definition.name or self.outpostId)
        .. " | nv " .. tostring(runtime.level or 1)
        .. " | " .. outpostSafetyState(runtime)
        .. " | decaimento " .. string.format("%.0f%%", degradationPercent(runtime))
        .. " | " .. string.format("%.1fh restantes", estimatedRealHoursLeft(runtime))
        .. " | " .. tostring(runtime.status == "owned" and "ocupado" or runtime.status == "free" and "livre" or runtime.status or "-"),
        self.width - (UI_BORDER_SPACING * 2) - HEADER_TEXT_RIGHT_RESERVE,
        UIFont.Small
    ))
    local flags = {}
    flags[#flags + 1] = modeText
    flags[#flags + 1] = generatorStateText(runtime)
    flags[#flags + 1] = "Dono: " .. tostring(runtime.ownerFactionNameCached or "-")
    flags[#flags + 1] = "Tesouraria $" .. tostring(math.floor(tonumber(runtime.treasuryBalance) or 0))
    if snapshot.playerFactionState then
        flags[#flags + 1] = "OutCoin da faccao " .. tostring(math.floor(tonumber(snapshot.playerFactionState.rubyBalance) or 0))
    end
    self.accessLabel:setName(fitText(
        table.concat(flags, " | "),
        self.width - (UI_BORDER_SPACING * 2) - HEADER_TEXT_RIGHT_RESERVE,
        UIFont.Small
    ))
    return true
end

function ZRZ_OutpostBaseWindow:prerender()
    ISPanel.prerender(self)
    local dividerY = (self.tabBarY or 0) - 5
    if dividerY > 0 then
        self:drawRect(UI_BORDER_SPACING, dividerY, self.width - (UI_BORDER_SPACING * 2), 1, 0.45, 0.26, 0.26, 0.26)
    end
end

ZRZ_OutpostVisitorPanel = ZRZ_OutpostBaseWindow:derive("ZRZ_OutpostVisitorPanel")

function ZRZ_OutpostVisitorPanel:new(x, y, w, h, outpostId)
    return ZRZ_OutpostBaseWindow.new(self, x, y, w, h, outpostId)
end

function ZRZ_OutpostVisitorPanel:createChildren()
    ISPanel.createChildren(self)
    self:createBaseChildren("Posto Avancado")

    self.overviewTab = self:addTab("overview", "Visao Geral")
    self.shopTab = self:addTab("shop", "Loja")
    self.contestTab = self:addTab("contest", "Disputa")
    self:setActiveTab("overview")

    self.statusLabels = {}
    self.decayBar = ZRZ_OutpostDecayBar:new(0, 0, self.overviewTab.width, FONT_HGT_SMALL + 24)
    self.decayBar:initialise()
    self.decayBar:instantiate()
    self.overviewTab:addChild(self.decayBar)

    local y = self.decayBar:getBottom() + 8
    for index = 1, 12 do
        local label = ISLabel:new(0, y, 20, "-", 0.92, 0.92, 0.92, 1, UIFont.Small, true)
        label:initialise()
        self.overviewTab:addChild(label)
        self.statusLabels[index] = label
        y = y + FONT_HGT_SMALL + 6
    end

    self.claimButton = ISButton:new(0, self.overviewTab.height - BUTTON_HGT - 8, 150, BUTTON_HGT, "Reivindicar Posto", self, self.onClaim)
    self.claimButton:initialise()
    self.overviewTab:addChild(self.claimButton)

    self.shopList = ISScrollingListBox:new(0, 0, self.shopTab.width, self.shopTab.height - (BUTTON_HGT * 2) - 18)
    self.shopList:setFont(UIFont.Small, 2)
    self.shopList.doDrawItem = self.doDrawShopItem
    self.shopTab:addChild(self.shopList)

    local shopButtonY = self.shopList:getBottom() + 8
    self.buyOneButton = ISButton:new(0, shopButtonY, 95, BUTTON_HGT, "Comprar 1", self, self.onBuyOne)
    self.buyOneButton:initialise()
    self.shopTab:addChild(self.buyOneButton)

    self.buyStackButton = ISButton:new(self.buyOneButton:getRight() + 6, shopButtonY, 120, BUTTON_HGT, "Comprar Pilha", self, self.onBuyStack)
    self.buyStackButton:initialise()
    self.shopTab:addChild(self.buyStackButton)

    self.shopHintLabel = ISLabel:new(0, self.buyOneButton:getBottom() + 8, 20, "Compre do estoque local financiado pelo banco deste posto.", 0.75, 0.82, 0.95, 1, UIFont.Small, true)
    self.shopHintLabel:initialise()
    self.shopTab:addChild(self.shopHintLabel)

    self.contestInfoLabels = {}
    y = 0
    for index = 1, 5 do
        local label = ISLabel:new(0, y, 20, "-", 0.92, 0.92, 0.92, 1, UIFont.Small, true)
        label:initialise()
        self.contestTab:addChild(label)
        self.contestInfoLabels[index] = label
        y = y + FONT_HGT_SMALL + 6
    end

    self.contestList = ISScrollingListBox:new(0, y + 4, self.contestTab.width, self.contestTab.height - y - BUTTON_HGT - 28)
    self.contestList:setFont(UIFont.Small, 2)
    self.contestList.doDrawItem = self.doDrawContestItem
    self.contestTab:addChild(self.contestList)

    local bidY = self.contestList:getBottom() + 8
    self.bidEntry = ISTextEntryBox:new("100", 0, bidY, 80, BUTTON_HGT)
    self.bidEntry:initialise()
    self.bidEntry:instantiate()
    self.contestTab:addChild(self.bidEntry)

    self.bidButton = ISButton:new(self.bidEntry:getRight() + 6, bidY, 120, BUTTON_HGT, "Dar Lance", self, self.onBidRuby)
    self.bidButton:initialise()
    self.contestTab:addChild(self.bidButton)
end

function ZRZ_OutpostVisitorPanel:doDrawShopItem(y, item, alt)
    if self.selected == item.index then
        self:drawRect(0, y, self.width, item.height, 0.28, 0.16, 0.35, 0.62)
    elseif self.mouseoverselected == item.index then
        self:drawRect(0, y, self.width, item.height, 0.2, 1, 1, 1)
    end
    local row = item.item
    local textX = 8
    if row.texture and self.drawTextureScaled then
        self:drawTextureScaled(row.texture, 8, y + 3, 16, 16, 1, 1, 1, 1)
        textX = 28
    end
    self:drawText(fitText(tostring(row.displayName or row.itemId), self.width - 136 - textX, UIFont.Small), textX, y + 2, 1, 1, 1, 1, UIFont.Small)
    self:drawText("x" .. tostring(row.amount) .. " | $" .. tostring(row.unitPrice), self.width - 130, y + 2, 0.95, 0.85, 0.72, 1, UIFont.Small)
    return y + item.height
end

function ZRZ_OutpostVisitorPanel:doDrawContestItem(y, item, alt)
    if self.selected == item.index then
        self:drawRect(0, y, self.width, item.height, 0.28, 0.16, 0.35, 0.62)
    elseif self.mouseoverselected == item.index then
        self:drawRect(0, y, self.width, item.height, 0.2, 1, 1, 1)
    end
    local row = item.item
    self:drawText(trimLabel(row.factionName, 28), 8, y + 2, 1, 1, 1, 1, UIFont.Small)
    self:drawText(tostring(row.ruby) .. " OutCoin", self.width - 90, y + 2, 0.95, 0.85, 0.72, 1, UIFont.Small)
    return y + item.height
end

function ZRZ_OutpostVisitorPanel:getSelectedShopRow()
    local item = self.shopList.items[self.shopList.selected]
    return item and item.item or nil
end

function ZRZ_OutpostVisitorPanel:refreshView(force)
    local snapshot = self:getSnapshot()
    local runtime = self:getRuntime()
    local definition = self:getDefinition()
    if not self:refreshHeader("Visualizacao publica") then return end

    local revision = tonumber(snapshot.stateRevision) or 0
    if not force and self.lastRevision == revision then return end
    self.lastRevision = revision

    local lines = buildStatusLines(definition, runtime, snapshot)
    self.decayBar:setRuntime(runtime)
    for index, label in ipairs(self.statusLabels) do
        label:setName(lines[index] or "")
    end

    local claimAllowed = runtime and runtime.status == "free"
    setControlEnabled(self.claimButton, claimAllowed)
    self.claimButton.tooltip = claimAllowed and "Reivindicar este posto para sua faccao." or "Disponivel apenas quando o posto estiver livre."

    local selectedListingId = listSelectionKey(self.shopList, "listingId")
    local listings = aggregateListings(runtime)
    self.shopList:clear()
    for _, row in ipairs(listings) do
        local item = self.shopList:addItem(row.itemId, row)
        item.height = 24
    end
    restoreSelectionByKey(self.shopList, listings, "listingId", selectedListingId)
    local canBuy = #listings > 0
    setControlEnabled(self.buyOneButton, canBuy)
    setControlEnabled(self.buyStackButton, canBuy)
    self.buyOneButton.tooltip = canBuy and "Compra uma unidade do item selecionado." or "Selecione um item disponivel na loja."
    self.buyStackButton.tooltip = canBuy and "Compra toda a pilha do item selecionado." or "Selecione um item disponivel na loja."

    local contest = runtime and runtime.contest or {}
    local contestInfo = {
        "Estado da disputa: " .. (contest.open and "ABERTA" or "fechada"),
        "Lider atual: " .. contestLeaderText(runtime),
        "Total de lances: " .. tostring(#(contest.bids or {})),
        "OutCoin da sua faccao: " .. tostring(math.floor(tonumber(snapshot.playerFactionState and snapshot.playerFactionState.rubyBalance or 0) or 0)),
        "Lances so sao permitidos enquanto o posto estiver em disputa.",
    }
    for index, label in ipairs(self.contestInfoLabels) do
        label:setName(contestInfo[index] or "")
    end

    local bidRows = contestRows(runtime)
    self.contestList:clear()
    for _, row in ipairs(bidRows) do
        local item = self.contestList:addItem(row.factionName, row)
        item.height = 20
    end

    local allowBid = runtime and runtime.status == "owned" and contest.open == true and not isOwnerFaction(snapshot, runtime)
    setControlEnabled(self.bidButton, allowBid)
    setControlEnabled(self.bidEntry, allowBid)
    self.bidButton.tooltip = allowBid and "Enviar lance em OutCoin para disputar este posto." or "Lances so ficam disponiveis quando o posto estiver contestavel e sua faccao nao for a dona."
end

function ZRZ_OutpostVisitorPanel:onClaim()
    if C and C.sendRequest then
        C.sendRequest("requestClaimOutpost", { outpostId = self.outpostId })
    end
end

function ZRZ_OutpostVisitorPanel:onBuyOne()
    local row = self:getSelectedShopRow()
    if row and C and C.sendRequest then
        C.sendRequest("requestBuyOutpostListing", { outpostId = self.outpostId, listingId = row.listingId, amount = 1 })
    end
end

function ZRZ_OutpostVisitorPanel:onBuyStack()
    local row = self:getSelectedShopRow()
    if row and C and C.sendRequest then
        C.sendRequest("requestBuyOutpostListing", { outpostId = self.outpostId, listingId = row.listingId, amount = row.amount })
    end
end

function ZRZ_OutpostVisitorPanel:onBidRuby()
    local amount = math.floor(tonumber(self.bidEntry and self.bidEntry:getText() or "") or 0)
    if amount > 0 and C and C.sendRequest then
        C.sendRequest("requestContestBid", { outpostId = self.outpostId, amount = amount })
    end
end

function ZRZ_OutpostVisitorPanel:prerender()
    ZRZ_OutpostBaseWindow.prerender(self)
    self:refreshView(false)
end

-- The store a visitor opens at the counter lives in ZRZ_OutpostShop.lua.

ZRZ_OutpostWindow = ZRZ_OutpostWindow or {}
ZRZ_OutpostPanel = ZRZ_OutpostWindow

function ZRZ_OutpostWindow.closeOpen()
    if ZRZ_OutpostWindow.instance then
        ZRZ_OutpostWindow.instance:onClose()
    end
end

function ZRZ_OutpostWindow.openForAccess(outpostId)
    if not outpostId then return end
    ZRZ_OutpostWindow.closeOpen()
    requestOutpostDetail(outpostId)

    local snapshot = getSnapshot()
    local runtime = snapshot.outposts and snapshot.outposts[outpostId] or nil
    local playerObj = getPlayerObj()
    -- Owners (and admins) get the manager window (ZRZ_OutpostManager.lua).
    if canOpenManager(snapshot, runtime, playerObj) and ZRZ_OutpostManagerPanel and ZRZ_OutpostManagerPanel.openPanel then
        ZRZ_OutpostManagerPanel.openPanel(outpostId)
        return
    end

    local core = getCore()
    local w = 760
    local h = 500
    local x = (core:getScreenWidth() - w) / 2
    local y = (core:getScreenHeight() - h) / 2
    local ui = ZRZ_OutpostVisitorPanel:new(x, y, w, h, outpostId)
    ui:initialise()
    ui:instantiate()
    ui:addToUIManager()
    ui:setAlwaysOnTop(true)
    ui:refreshView(true)
    ZRZ_OutpostWindow.instance = ui
end

function ZRZ_OutpostWindow.open(outpostId)
    ZRZ_OutpostWindow.openForAccess(outpostId)
end

function ZRZ_OutpostWindow.openVisitorShop(outpostId)
    if not outpostId then return end
    ZRZ_OutpostWindow.closeOpen()
    if ZRZ_OutpostShopPanel and ZRZ_OutpostShopPanel.open then
        ZRZ_OutpostShopPanel.open(outpostId)
    end
end
