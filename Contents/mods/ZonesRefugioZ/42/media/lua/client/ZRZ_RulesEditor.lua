if isServer() and not isClient() then return end

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISTextEntryBox"
require "ISUI/ISComboBox"
require "ISUI/ISTickBox"
require "ISUI/ISScrollingListBox"

local ZRZ = ZonesRefugioZ
if ZRZ._rulesEditorLoaded then return end
ZRZ._rulesEditorLoaded = true
local C = ZRZ.Client

local UI_BORDER_SPACING = 12
local TAB_H = 28
local ROW_H = 30
local LABEL_W = 210
local FIELD_W = 220
local PAGE_PAD = 14
local ZOMBIE_DROP_ROW_H = 28
local ZOMBIE_DROP_ROW_PAD_Y = 4

ZRZ_RulesEditor = ISPanel:derive("ZRZ_RulesEditor")

local function csv(text)
    local out = {}
    for value in string.gmatch(tostring(text or ""), "[^,]+") do
        value = ZRZ.trim(value, 64)
        if value ~= "" then out[#out + 1] = value end
    end
    return out
end

local function join(list)
    return table.concat(type(list) == "table" and list or {}, ",")
end

local function selected(combo)
    local opt = combo and combo.options and combo.options[combo.selected]
    return opt and opt.data or nil
end

local function selectComboByData(combo, value)
    if not combo or not combo.options then return end
    for i, opt in ipairs(combo.options) do
        if opt.data == value then
            combo.selected = i
            return
        end
    end
end

local function sortedTableKeys(value)
    local keys = {}
    for key in pairs(type(value) == "table" and value or {}) do
        keys[#keys + 1] = tostring(key)
    end
    table.sort(keys, function(a, b)
        local lowerA, lowerB = string.lower(a), string.lower(b)
        if lowerA == lowerB then return a < b end
        return lowerA < lowerB
    end)
    return keys
end

local function newPage(parent)
    local page = ISPanel:new(UI_BORDER_SPACING, 74, parent.width - UI_BORDER_SPACING * 2, parent.height - 74 - 56)
    page:initialise()
    page.backgroundColor = { r = 0, g = 0, b = 0, a = 0.15 }
    page.borderColor = { r = 0.3, g = 0.3, b = 0.3, a = 0.8 }
    parent:addChild(page)
    return page
end

local function rowLabel(panel, text, x, y)
    local label = ISLabel:new(x, y + 4, 20, text, 1, 1, 1, 1, UIFont.Small, true)
    label:initialise()
    panel:addChild(label)
    return label
end

local function rowEntry(panel, text, x, y, w, numeric)
    local entry = ISTextEntryBox:new(tostring(text or ""), x, y, w, 24)
    entry:initialise()
    panel:addChild(entry)
    if numeric == true or numeric == "int" then entry:setOnlyNumbers(true) end
    return entry
end

local function setTooltip(control, text)
    if control and text and text ~= "" then control.tooltip = text end
    return control
end

local function rowCombo(panel, options, value, x, y, w, labelFn, target, onChange)
    local combo = ISComboBox:new(x, y, w, 24, target, onChange)
    combo:initialise()
    for _, opt in ipairs(options) do
        local text = labelFn and labelFn(opt) or tostring(opt)
        combo:addOptionWithData(text, opt)
    end
    for i, opt in ipairs(combo.options) do
        if opt.data == value then
            combo.selected = i
            break
        end
    end
    if combo.selected == 0 and #combo.options > 0 then combo.selected = 1 end
    panel:addChild(combo)
    return combo
end

local function rowTick(panel, text, value, x, y, w)
    local tick = ISTickBox:new(x, y, w or 300, 24, "", nil, nil)
    tick:initialise()
    tick:addOption(text)
    tick:setSelected(1, value == true)
    panel:addChild(tick)
    return tick
end

local function tabTitle(tabId)
    local keys = {
        zone = "UI_ZRZ_TabZone",
        access = "UI_ZRZ_TabAccess",
        pvp = "UI_ZRZ_TabPvP",
        loot = "UI_ZRZ_TabLoot",
        protection = "UI_ZRZ_TabProtection",
        zombies = "UI_ZRZ_TabZombies",
        environment = "UI_ZRZ_TabEnvironment",
        templates = "UI_ZRZ_TabTemplates",
    }
    return getText(keys[tabId] or "")
end

local function modeLabel(value)
    return getText("UI_ZRZ_ModeValue_" .. tostring(value))
end

local function dangerLabel(value)
    return getText("UI_ZRZ_Danger_" .. tostring(value))
end

local function policyLabel(value)
    return getText("UI_ZRZ_PolicyValue_" .. tostring(value))
end

local function pvpStateLabel(value)
    return getText("UI_ZRZ_PvPStateValue_" .. tostring(value))
end

local function popModeLabel(value)
    return getText("UI_ZRZ_PopModeValue_" .. tostring(value))
end

local function systemOneModeLabel(value)
    return getText("UI_ZRZ_SystemOneModeValue_" .. tostring(value))
end

local function existingActionLabel(value)
    return getText("UI_ZRZ_ExistingActionValue_" .. tostring(value))
end

local function injectionModeLabel(value)
    return getText("UI_ZRZ_InjectionModeValue_" .. tostring(value))
end

local function speedLabel(value)
    return getText("UI_ZRZ_BaseSpeedValue_" .. tostring(value))
end

local function toughnessLabel(value)
    return getText("UI_ZRZ_ToughnessValue_" .. tostring(value))
end

local function lootModeLabel(value)
    local labels = {
        inherit = "UI_ZRZ_LootMode_Global",
        override = "UI_ZRZ_LootMode_Override",
        disabled = "UI_ZRZ_LootMode_Disabled",
    }
    return getText(labels[value] or "")
end

local function formatChancePercent(value)
    local numeric = tonumber(value) or 0
    if math.abs(numeric - math.floor(numeric)) < 0.0001 then
        return tostring(math.floor(numeric))
    end
    local formatted = string.format("%.4f", numeric)
    formatted = string.gsub(formatted, "0+$", "")
    formatted = string.gsub(formatted, "%.$", "")
    return formatted
end

local function looseNumber(text, fallback)
    local normalized = tostring(text or "")
    normalized = string.gsub(normalized, ",", ".")
    local numeric = tonumber(normalized)
    if numeric == nil then return fallback end
    return numeric
end

local function lootDropLine(entry)
    local itemId = ZRZ.trim(entry and entry.itemId or "", 128)
    local minimum = tonumber(entry and entry.minAmount) or 1
    local maximum = tonumber(entry and entry.maxAmount) or minimum
    local chance = formatChancePercent(entry and entry.chancePercent)
    local state = (entry and entry.enabled ~= false) and "ON" or "OFF"
    return itemId .. " | " .. tostring(minimum) .. "-" .. tostring(maximum) .. " | " .. chance .. "% | " .. state
end

function ZRZ_RulesEditor:new(x, y, w, h, zone)
    local o = ISPanel.new(self, x, y, w, h)
    o.zoneId = zone.id
    o.zoneRevision = zone.revision
    o.zoneData = ZRZ.deepCopy(zone)
    o.rules = o.zoneData.rules
    o.moveWithMouse = true
    o.backgroundColor = { r = 0.03, g = 0.04, b = 0.04, a = 0.97 }
    o.borderColor = { r = 0.70, g = 0.20, b = 0.20, a = 1 }
    o.pages = {}
    o.tabButtons = {}
    o.activeTab = "zone"
    return o
end

function ZRZ_RulesEditor:createChildren()
    ISPanel.createChildren(self)

    self.titleLabel = ISLabel:new(UI_BORDER_SPACING, UI_BORDER_SPACING, 20, getText("UI_ZRZ_AdvancedRulesTitle"), 0.92, 0.28, 0.28, 1, UIFont.Medium, true)
    self.titleLabel:initialise()
    self:addChild(self.titleLabel)

    local tabs = { "zone", "access", "pvp", "loot", "protection", "zombies", "environment", "templates" }
    local tabX = UI_BORDER_SPACING
    for _, tabId in ipairs(tabs) do
        local button = ISButton:new(tabX, 38, 90, TAB_H, tabTitle(tabId), self, function(panel) panel:showTab(tabId) end)
        button:initialise()
        button:setWidthToTitle()
        button:setWidth(math.max(84, button:getWidth() + 16))
        self:addChild(button)
        self.tabButtons[tabId] = button
        tabX = button:getRight() + 6
    end

    self:createZonePage()
    self:createAccessPage()
    self:createPvPPage()
    self:createLootPage()
    self:createProtectionPage()
    self:createZombiesPage()
    self:createEnvironmentPage()
    self:createTemplatesPage()

    self.saveButton = ISButton:new(UI_BORDER_SPACING, self.height - 40, 130, 28, getText("UI_ZRZ_SaveRules"), self, self.onSave)
    self.saveButton:initialise()
    self:addChild(self.saveButton)

    self.closeButton = ISButton:new(self.width - 102, self.height - 40, 84, 28, getText("UI_Close"), self, self.onClose)
    self.closeButton:initialise()
    self:addChild(self.closeButton)

    self:showTab(self.activeTab)
end

function ZRZ_RulesEditor:createZonePage()
    local page = newPage(self)
    self.pages.zone = page
    local zone = self.zoneData
    local p = self.rules.presentation or {}
    local x1 = PAGE_PAD
    local x2 = x1 + LABEL_W
    local y = PAGE_PAD

    rowLabel(page, getText("UI_ZRZ_ZoneName"), x1, y)
    self.zoneName = rowEntry(page, zone.name, x2, y, FIELD_W, false)
    y = y + ROW_H

    rowLabel(page, getText("UI_ZRZ_Priority"), x1, y)
    self.zonePriority = rowEntry(page, zone.priority or 0, x2, y, FIELD_W, true)
    y = y + ROW_H

    rowLabel(page, getText("UI_ZRZ_BannerTitle"), x1, y)
    self.bannerTitle = rowEntry(page, p.title, x2, y, FIELD_W, false)
    y = y + ROW_H

    rowLabel(page, getText("UI_ZRZ_BannerSubtitle"), x1, y)
    self.bannerSubtitle = rowEntry(page, p.subtitle, x2, y, FIELD_W, false)
    y = y + ROW_H

    rowLabel(page, getText("UI_ZRZ_Danger"), x1, y)
    self.zoneDanger = rowCombo(page, ZRZ.DANGER_ORDER, p.danger, x2, y, FIELD_W, dangerLabel)
    y = y + ROW_H + 4

    self.showBanner = rowTick(page, getText("UI_ZRZ_ShowEnterBanner"), p.showBanner ~= false, x2, y, 260)
    y = y + ROW_H
    self.showExit = rowTick(page, getText("UI_ZRZ_ShowExitMessage"), p.showExit == true, x2, y, 260)
    y = y + ROW_H
    self.showOnMap = rowTick(page, getText("UI_ZRZ_ShowOnMap"), p.showOnMap ~= false, x2, y, 260)
    y = y + ROW_H
    self.showNameOnMap = rowTick(page, getText("UI_ZRZ_ShowNameOnMap"), p.showNameOnMap ~= false, x2, y, 260)
    y = y + ROW_H
    self.showMapFill = rowTick(page, getText("UI_ZRZ_ShowMapFill"), p.showMapFill == true, x2, y, 260)
    y = y + ROW_H

    rowLabel(page, getText("UI_ZRZ_MapBorderStyle"), x1, y)
    self.mapBorderStyle = rowCombo(page, { "dashed", "solid" }, p.mapBorderStyle or "dashed", x2, y, FIELD_W, function(v)
        return getText("UI_ZRZ_MapBorderStyle_" .. v)
    end)
end

function ZRZ_RulesEditor:createAccessPage()
    local page = newPage(self)
    self.pages.access = page
    local r = self.rules.access
    local x1 = PAGE_PAD
    local x2 = x1 + LABEL_W
    local y = PAGE_PAD

    rowLabel(page, getText("UI_ZRZ_Mode"), x1, y)
    self.accessMode = rowCombo(page, { "inherit", "override", "disabled" }, r.mode, x2, y, FIELD_W, modeLabel)
    y = y + ROW_H

    rowLabel(page, getText("UI_ZRZ_AccessPolicy"), x1, y)
    self.accessPolicy = rowCombo(page, { "everyone", "allowlist", "denylist", "faction", "safehouse", "staff" }, r.policy, x2, y, FIELD_W, policyLabel)
    y = y + ROW_H

    rowLabel(page, getText("UI_ZRZ_AllowUsers"), x1, y)
    self.allowUsers = rowEntry(page, join(r.allowUsers), x2, y, FIELD_W, false)
    y = y + ROW_H

    rowLabel(page, getText("UI_ZRZ_DenyUsers"), x1, y)
    self.denyUsers = rowEntry(page, join(r.denyUsers), x2, y, FIELD_W, false)
    y = y + ROW_H

    rowLabel(page, getText("UI_ZRZ_AllowFactions"), x1, y)
    self.allowFactions = rowEntry(page, join(r.allowFactions), x2, y, FIELD_W, false)
    y = y + ROW_H + 4

    self.staffBypass = rowTick(page, getText("UI_ZRZ_StaffBypass"), r.staffBypass, x2, y, 260)
end

function ZRZ_RulesEditor:createPvPPage()
    local page = newPage(self)
    self.pages.pvp = page
    local r = self.rules.pvp
    local x1 = PAGE_PAD
    local x2 = x1 + LABEL_W
    local y = PAGE_PAD

    rowLabel(page, getText("UI_ZRZ_PvPState"), x1, y)
    self.pvpState = rowCombo(page, { "disabled", "active", "optional" }, r.state or "disabled", x2, y, FIELD_W, pvpStateLabel)
    y = y + ROW_H + 10

    self.pvpHelp1 = ISLabel:new(x1, y, 20, getText("UI_ZRZ_PvPHelp1"), 0.8, 0.85, 0.8, 1, UIFont.Small, true)
    self.pvpHelp1:initialise()
    page:addChild(self.pvpHelp1)
    y = y + 22
    self.pvpHelp2 = ISLabel:new(x1, y, 20, getText("UI_ZRZ_PvPHelp2"), 0.8, 0.85, 0.8, 1, UIFont.Small, true)
    self.pvpHelp2:initialise()
    page:addChild(self.pvpHelp2)
end

function ZRZ_RulesEditor:createProtectionPage()
    local page = newPage(self)
    self.pages.protection = page
    local r = self.rules.protection or {}
    local x1 = PAGE_PAD
    local x2 = x1 + LABEL_W
    local y = PAGE_PAD

    rowLabel(page, getText("UI_ZRZ_Mode"), x1, y)
    self.protectionMode = rowCombo(page, { "inherit", "override", "disabled" }, r.mode, x2, y, FIELD_W, modeLabel)
    setTooltip(self.protectionMode, getText("UI_ZRZ_ProtectionModeTooltip"))
    y = y + ROW_H + 8

    self.noSafehouse = rowTick(page, getText("UI_ZRZ_ProtectionNoSafehouse"), r.noSafehouse == true, x2, y, 360)
    setTooltip(self.noSafehouse, getText("UI_ZRZ_ProtectionNoSafehouseTooltip"))
    y = y + ROW_H
    self.noBuilding = rowTick(page, getText("UI_ZRZ_ProtectionNoBuilding"), r.noBuilding == true, x2, y, 360)
    setTooltip(self.noBuilding, getText("UI_ZRZ_ProtectionNoBuildingTooltip"))
    y = y + ROW_H
    self.noPlacing = rowTick(page, getText("UI_ZRZ_ProtectionNoPlacing"), r.noPlacing == true, x2, y, 360)
    setTooltip(self.noPlacing, getText("UI_ZRZ_ProtectionNoPlacingTooltip"))
    y = y + ROW_H
    self.noPickup = rowTick(page, getText("UI_ZRZ_ProtectionNoPickup"), r.noPickup == true, x2, y, 360)
    setTooltip(self.noPickup, getText("UI_ZRZ_ProtectionNoPickupTooltip"))
    y = y + ROW_H
    self.noScrap = rowTick(page, getText("UI_ZRZ_ProtectionNoScrap"), r.noScrap == true, x2, y, 360)
    setTooltip(self.noScrap, getText("UI_ZRZ_ProtectionNoScrapTooltip"))
    y = y + ROW_H
    self.noDestruction = rowTick(page, getText("UI_ZRZ_ProtectionNoDestruction"), r.noDestruction == true, x2, y, 360)
    setTooltip(self.noDestruction, getText("UI_ZRZ_ProtectionNoDestructionTooltip"))
    y = y + ROW_H
    self.noFire = rowTick(page, getText("UI_ZRZ_ProtectionNoFire"), r.noFireStart == true or r.noFireSpread == true, x2, y, 360)
    setTooltip(self.noFire, getText("UI_ZRZ_ProtectionNoFireTooltip"))
    y = y + ROW_H + 8

    self.noLiteratureRemoval = rowTick(page, getText("UI_ZRZ_ProtectionNoLiteratureRemoval"), r.noLiteratureRemoval == true, x2, y, 420)
    setTooltip(self.noLiteratureRemoval, getText("UI_ZRZ_ProtectionNoLiteratureRemovalTooltip"))
    y = y + ROW_H

    rowLabel(page, getText("UI_ZRZ_ProtectionLiteratureAllowUsers"), x1, y)
    self.literatureAllowUsers = rowEntry(page, join(r.allowLiteratureRemovalUsers), x2, y, 420, false)
    setTooltip(self.literatureAllowUsers, getText("UI_ZRZ_ProtectionLiteratureAllowUsersTooltip"))
end

local function sectionLabel(panel, text, x, y)
    local label = ISLabel:new(x, y, 20, text, 0.92, 0.28, 0.28, 1, UIFont.Medium, true)
    label:initialise()
    panel:addChild(label)
    return label
end

function ZRZ_RulesEditor:createEnvironmentPage()
    local page = newPage(self)
    self.pages.environment = page
    local rad = self.rules.radiation or {}
    local hunt = self.rules.hunting or {}
    local x1 = PAGE_PAD
    local x2 = x1 + LABEL_W
    local y = PAGE_PAD

    sectionLabel(page, getText("UI_ZRZ_EnvRadiationSection"), x1, y)
    y = y + ROW_H
    rowLabel(page, getText("UI_ZRZ_Mode"), x1, y)
    self.radiationMode = rowCombo(page, { "inherit", "override", "disabled" }, rad.mode or "inherit", x2, y, FIELD_W, modeLabel)
    setTooltip(self.radiationMode, getText("UI_ZRZ_EnvRadiationModeTooltip"))
    y = y + ROW_H
    rowLabel(page, getText("UI_ZRZ_EnvRadiationDamage"), x1, y)
    self.radiationDamage = rowEntry(page, formatChancePercent(rad.damagePerMinute or 2), x2, y, 80, false)
    setTooltip(self.radiationDamage, getText("UI_ZRZ_EnvRadiationDamageTooltip"))
    y = y + ROW_H
    self.radiationMask = rowTick(page, getText("UI_ZRZ_EnvRadiationMask"), rad.maskProtects ~= false, x2, y, 360)
    y = y + ROW_H
    self.radiationSuit = rowTick(page, getText("UI_ZRZ_EnvRadiationSuit"), rad.suitProtects ~= false, x2, y, 360)
    y = y + ROW_H
    self.radiationFog = rowTick(page, getText("UI_ZRZ_EnvRadiationFog"), rad.showFog ~= false, x2, y, 360)
    y = y + ROW_H
    rowLabel(page, getText("UI_ZRZ_EnvRadiationFogStrength"), x1, y)
    self.radiationFogStrength = rowEntry(page, formatChancePercent(rad.fogStrength or 0.35), x2, y, 80, false)
    setTooltip(self.radiationFogStrength, getText("UI_ZRZ_EnvRadiationFogStrengthTooltip"))
    y = y + ROW_H + 14

    sectionLabel(page, getText("UI_ZRZ_EnvHuntingSection"), x1, y)
    y = y + ROW_H
    rowLabel(page, getText("UI_ZRZ_Mode"), x1, y)
    self.huntingMode = rowCombo(page, { "inherit", "override", "disabled" }, hunt.mode or "inherit", x2, y, FIELD_W, modeLabel)
    setTooltip(self.huntingMode, getText("UI_ZRZ_EnvHuntingModeTooltip"))
    y = y + ROW_H
    self.huntingSpawn = rowTick(page, getText("UI_ZRZ_EnvHuntingSpawn"), hunt.spawnEnabled ~= false, x2, y, 360)
    y = y + ROW_H
    rowLabel(page, getText("UI_ZRZ_EnvHuntingSpecies"), x1, y)
    self.huntingSpecies = ISTickBox:new(x2, y, 360, 24, "", nil, nil)
    self.huntingSpecies:initialise()
    self.huntingSpeciesIds = {}
    for index, def in ipairs(ZRZ.HUNTING_SPECIES) do
        self.huntingSpecies:addOption(getText("UI_ZRZ_HuntingSpecies_" .. def.id))
        self.huntingSpeciesIds[index] = def.id
        self.huntingSpecies:setSelected(index, ZRZ.arrayContains(hunt.species, def.id))
    end
    page:addChild(self.huntingSpecies)
    y = y + math.max(ROW_H, self.huntingSpecies:getHeight() + 6)
    local x3 = x2 + 80 + 24
    rowLabel(page, getText("UI_ZRZ_EnvHuntingMax"), x1, y)
    self.huntingMax = rowEntry(page, hunt.maxAnimals or 6, x2, y, 80, true)
    setTooltip(self.huntingMax, getText("UI_ZRZ_EnvHuntingMaxTooltip"))
    rowLabel(page, getText("UI_ZRZ_EnvHuntingGroup"), x3, y)
    self.huntingGroup = rowEntry(page, hunt.groupSize or 2, x3 + 150, y, 60, true)
    y = y + ROW_H
    rowLabel(page, getText("UI_ZRZ_EnvHuntingInterval"), x1, y)
    self.huntingInterval = rowEntry(page, formatChancePercent(hunt.spawnIntervalHours or 6), x2, y, 80, false)
    rowLabel(page, getText("UI_ZRZ_EnvHuntingBonus"), x3, y)
    self.huntingBonus = rowEntry(page, hunt.bonusPercent or 50, x3 + 150, y, 60, true)
    setTooltip(self.huntingBonus, getText("UI_ZRZ_EnvHuntingBonusTooltip"))
end

function ZRZ_RulesEditor:createLootPage()
    local page = newPage(self)
    self.pages.loot = page
    local r = self.rules.loot
    self.lootSubTabButtons = {}
    self.lootSubPages = {}
    self.lootDropRows = ZRZ.deepCopy(type(r.zombieDrops) == "table" and r.zombieDrops or {})

    local buttonY, buttonH = 8, 26
    local respawnButton = ISButton:new(PAGE_PAD, buttonY, 170, buttonH, getText("UI_ZRZ_LootSubTabRespawn"), self, function(owner) owner:setLootSubTab("respawn") end)
    respawnButton:initialise(); page:addChild(respawnButton)
    self.lootSubTabButtons.respawn = respawnButton
    local zombieDropsButton = ISButton:new(respawnButton:getRight() + 8, buttonY, 190, buttonH, getText("UI_ZRZ_LootSubTabZombieDrops"), self, function(owner) owner:setLootSubTab("zombieDrops") end)
    zombieDropsButton:initialise(); page:addChild(zombieDropsButton)
    self.lootSubTabButtons.zombieDrops = zombieDropsButton

    local function subPage()
        local panel = ISPanel:new(PAGE_PAD, buttonY + buttonH + 8, page.width - PAGE_PAD * 2, page.height - buttonY - buttonH - 16)
        panel:initialise()
        panel.backgroundColor = { r = 0, g = 0, b = 0, a = 0.12 }
        panel.borderColor = { r = 0.22, g = 0.22, b = 0.22, a = 0.8 }
        page:addChild(panel)
        return panel
    end

    local respawn = subPage()
    local zombieDrops = subPage()
    self.lootSubPages.respawn = respawn
    self.lootSubPages.zombieDrops = zombieDrops

    local x1 = PAGE_PAD
    local lootLabelW = 270
    local x2 = x1 + lootLabelW
    local y = PAGE_PAD
    local fieldW = 170
    local pageInnerW = respawn.width - PAGE_PAD * 2
    local categoryStartX = x2 + fieldW + 34
    local categoryAreaW = pageInnerW - (categoryStartX - PAGE_PAD)
    local categoryCols = 2
    local categoryColW = math.max(210, math.floor(categoryAreaW / categoryCols))
    local categoryValueW = 54
    local categoryRowH = 34

    rowLabel(respawn, getText("UI_ZRZ_Mode"), x1, y)
    self.lootMode = rowCombo(respawn, { "inherit", "override", "disabled" }, r.mode, x2, y, fieldW, lootModeLabel)
    setTooltip(self.lootMode, getText("UI_ZRZ_LootModeTooltip"))
    y = y + ROW_H + 4

    self.lootEnabled = rowTick(respawn, getText("UI_ZRZ_LootEnabled"), r.enabled, x2, y, fieldW + 130)
    setTooltip(self.lootEnabled, getText("UI_ZRZ_LootEnabledTooltip"))
    y = y + ROW_H

    rowLabel(respawn, getText("UI_ZRZ_RespawnHours"), x1, y)
    self.respawn = rowEntry(respawn, r.respawnHours, x2, y, fieldW, "int")
    setTooltip(self.respawn, getText("UI_ZRZ_RespawnHoursTooltip"))
    y = y + ROW_H

    rowLabel(respawn, getText("UI_ZRZ_UnseenHours"), x1, y)
    self.unseen = rowEntry(respawn, r.unseenHours, x2, y, fieldW, "int")
    setTooltip(self.unseen, getText("UI_ZRZ_UnseenHoursTooltip"))
    y = y + ROW_H

    rowLabel(respawn, getText("UI_ZRZ_AmountMultiplier"), x1, y)
    self.amount = rowEntry(respawn, r.amountMultiplier, x2, y, fieldW, false)
    setTooltip(self.amount, getText("UI_ZRZ_AmountMultiplierTooltip"))
    y = y + ROW_H

    rowLabel(respawn, getText("UI_ZRZ_MaxItemsPerContainer"), x1, y)
    self.maxItemsPerContainer = rowEntry(respawn, r.maxItemsPerContainer or 0, x2, y, fieldW, "int")
    setTooltip(self.maxItemsPerContainer, getText("UI_ZRZ_MaxItemsPerContainerTooltip"))
    y = y + ROW_H

    rowLabel(respawn, getText("UI_ZRZ_RefillThreshold"), x1, y)
    self.threshold = rowEntry(respawn, r.refillThreshold, x2, y, fieldW, "int")
    setTooltip(self.threshold, getText("UI_ZRZ_RefillThresholdTooltip"))
    y = y + ROW_H

    rowLabel(respawn, getText("UI_ZRZ_HardCap"), x1, y)
    self.hardCap = rowEntry(respawn, r.hardItemCap, x2, y, fieldW, "int")
    setTooltip(self.hardCap, getText("UI_ZRZ_HardCapTooltip"))
    y = y + ROW_H + 4

    local categories = ZRZ.LOOT_CATEGORY_DEFS or {}
    self.lootCategoryFields = {}
    local startY = PAGE_PAD + 2
    for index, def in ipairs(categories) do
        local col = (index - 1) % categoryCols
        local row = math.floor((index - 1) / categoryCols)
        local colX = categoryStartX + (col * categoryColW)
        local colY = startY + (row * categoryRowH)
        local label = rowLabel(respawn, getText(def.label), colX, colY)
        local existing = r.categoryMultipliers and r.categoryMultipliers[def.option] or 1
        local entryX = math.min(colX + categoryColW - categoryValueW - 6, respawn.width - PAGE_PAD - categoryValueW)
        self.lootCategoryFields[def.option] = rowEntry(respawn, existing, entryX, colY, categoryValueW, false)
        local tooltip = getText("UI_ZRZ_LootCategoryMultiplierTooltip", getText(def.label))
        setTooltip(label, tooltip)
        setTooltip(self.lootCategoryFields[def.option], tooltip)
    end

    local categoryRows = math.ceil(#categories / categoryCols)
    local checkboxY = math.max(y, startY + (categoryRows * categoryRowH) + 8)

    self.onlyLooted = rowTick(respawn, getText("UI_ZRZ_OnlyLooted"), r.onlyLooted, x2, checkboxY, 360)
    setTooltip(self.onlyLooted, getText("UI_ZRZ_OnlyLootedTooltip"))
    checkboxY = checkboxY + ROW_H
    self.blockSafe = rowTick(respawn, getText("UI_ZRZ_BlockSafehouse"), r.blockSafehouses, x2, checkboxY, 360)
    setTooltip(self.blockSafe, getText("UI_ZRZ_BlockSafehouseTooltip"))
    checkboxY = checkboxY + ROW_H
    self.blockBuilt = rowTick(respawn, getText("UI_ZRZ_BlockPlayerBuilt"), r.blockPlayerBuilt, x2, checkboxY, 360)
    setTooltip(self.blockBuilt, getText("UI_ZRZ_BlockPlayerBuiltTooltip"))

    local dy = PAGE_PAD
    self.zombieDropEnabled = rowTick(zombieDrops, getText("UI_ZRZ_ZombieDropsEnabled"), r.zombieDropsEnabled == true, x1, dy, 360)
    setTooltip(self.zombieDropEnabled, getText("UI_ZRZ_ZombieDropsEnabledTooltip"))
    dy = dy + ROW_H + 4

    self.zombieDropList = ISScrollingListBox:new(x1, dy, zombieDrops.width - PAGE_PAD * 2, 180)
    self.zombieDropList:initialise()
    self.zombieDropList:instantiate()
    self.zombieDropList:setFont(UIFont.Small, ZOMBIE_DROP_ROW_PAD_Y)
    self.zombieDropList.itemheight = math.max(ZOMBIE_DROP_ROW_H, self.zombieDropList.itemheight)
    zombieDrops:addChild(self.zombieDropList)
    dy = dy + 188

    rowLabel(zombieDrops, getText("UI_ZRZ_ZombieDropItemId"), x1, dy)
    self.zombieDropItemId = rowEntry(zombieDrops, "", x1 + 120, dy, 320, false)
    setTooltip(self.zombieDropItemId, getText("UI_ZRZ_ZombieDropItemIdTooltip"))
    rowLabel(zombieDrops, getText("UI_ZRZ_ZombieDropChance"), 470, dy)
    self.zombieDropChance = rowEntry(zombieDrops, "1", 585, dy, 90, false)
    setTooltip(self.zombieDropChance, getText("UI_ZRZ_ZombieDropChanceTooltip"))
    dy = dy + ROW_H

    rowLabel(zombieDrops, getText("UI_ZRZ_ZombieDropMin"), x1, dy)
    self.zombieDropMin = rowEntry(zombieDrops, "1", x1 + 120, dy, 90, "int")
    setTooltip(self.zombieDropMin, getText("UI_ZRZ_ZombieDropMinTooltip"))
    rowLabel(zombieDrops, getText("UI_ZRZ_ZombieDropMax"), 260, dy)
    self.zombieDropMax = rowEntry(zombieDrops, "1", 380, dy, 90, "int")
    setTooltip(self.zombieDropMax, getText("UI_ZRZ_ZombieDropMaxTooltip"))
    self.zombieDropRowEnabled = rowTick(zombieDrops, getText("UI_ZRZ_ZombieDropActive"), true, 500, dy - 2, 140)
    setTooltip(self.zombieDropRowEnabled, getText("UI_ZRZ_ZombieDropActiveTooltip"))
    dy = dy + ROW_H + 4

    self.zombieDropAddButton = ISButton:new(x1, dy, 110, 26, getText("UI_ZRZ_ZombieDropAdd"), self, self.onZombieDropAddOrUpdate)
    self.zombieDropAddButton:initialise(); zombieDrops:addChild(self.zombieDropAddButton)
    self.zombieDropLoadButton = ISButton:new(x1 + 118, dy, 120, 26, getText("UI_ZRZ_ZombieDropLoad"), self, self.onZombieDropSelected)
    self.zombieDropLoadButton:initialise(); zombieDrops:addChild(self.zombieDropLoadButton)
    self.zombieDropRemoveButton = ISButton:new(x1 + 246, dy, 120, 26, getText("UI_ZRZ_ZombieDropRemove"), self, self.onZombieDropRemove)
    self.zombieDropRemoveButton:initialise(); zombieDrops:addChild(self.zombieDropRemoveButton)
    self.zombieDropClearButton = ISButton:new(x1 + 374, dy, 110, 26, getText("UI_ZRZ_ZombieDropClear"), self, self.onZombieDropClear)
    self.zombieDropClearButton:initialise(); zombieDrops:addChild(self.zombieDropClearButton)
    dy = dy + 32

    local help = ISLabel:new(x1, dy, 20, getText("UI_ZRZ_ZombieDropHelp"), 0.72, 0.88, 1, 1, UIFont.Small, true)
    help:initialise(); zombieDrops:addChild(help)

    self:refreshZombieDropList()
    self:setLootSubTab("respawn")
end

function ZRZ_RulesEditor:applyLootRulesToControls(loot)
    if type(loot) ~= "table" then return end
    selectComboByData(self.lootMode, loot.mode or "override")
    if self.lootEnabled then self.lootEnabled:setSelected(1, loot.enabled == true) end
    if self.respawn then self.respawn:setText(tostring(loot.respawnHours or 0)) end
    if self.unseen then self.unseen:setText(tostring(loot.unseenHours or 0)) end
    if self.amount then self.amount:setText(tostring(loot.amountMultiplier or 1)) end
    if self.maxItemsPerContainer then self.maxItemsPerContainer:setText(tostring(loot.maxItemsPerContainer or 0)) end
    if self.threshold then self.threshold:setText(tostring(loot.refillThreshold or 1)) end
    if self.hardCap then self.hardCap:setText(tostring(loot.hardItemCap or 0)) end
    if self.onlyLooted then self.onlyLooted:setSelected(1, loot.onlyLooted ~= false) end
    if self.blockSafe then self.blockSafe:setSelected(1, loot.blockSafehouses == true) end
    if self.blockBuilt then self.blockBuilt:setSelected(1, loot.blockPlayerBuilt == true) end
    for _, def in ipairs(ZRZ.LOOT_CATEGORY_DEFS or {}) do
        local field = self.lootCategoryFields and self.lootCategoryFields[def.option]
        if field then
            local value = 1
            if type(loot.categoryMultipliers) == "table" and loot.categoryMultipliers[def.option] ~= nil then
                value = loot.categoryMultipliers[def.option]
            end
            field:setText(tostring(value))
        end
    end
    if self.zombieDropEnabled then self.zombieDropEnabled:setSelected(1, loot.zombieDropsEnabled == true) end
    self.lootDropRows = ZRZ.deepCopy(type(loot.zombieDrops) == "table" and loot.zombieDrops or {})
    if self.refreshZombieDropList then self:refreshZombieDropList() end
end

function ZRZ_RulesEditor:setZombieDropEditIndex(index)
    if index and index > 0 and self.lootDropRows and self.lootDropRows[index] then
        self.zombieDropEditIndex = index
        if self.zombieDropAddButton then
            self.zombieDropAddButton:setTitle(getText("UI_ZRZ_ZombieDropUpdate"))
        end
        return
    end
    self.zombieDropEditIndex = nil
    if self.zombieDropAddButton then
        self.zombieDropAddButton:setTitle(getText("UI_ZRZ_ZombieDropAdd"))
    end
end

function ZRZ_RulesEditor:setLootSubTab(tabId)
    self.activeLootSubTab = tabId
    for id, panel in pairs(self.lootSubPages or {}) do panel:setVisible(id == tabId) end
    for id, button in pairs(self.lootSubTabButtons or {}) do
        local active = id == tabId
        button.backgroundColor = active and { r = 0.34, g = 0.15, b = 0.15, a = 0.95 } or { r = 0.04, g = 0.04, b = 0.04, a = 0.85 }
        button.borderColor = active and { r = 0.88, g = 0.88, b = 0.88, a = 1 } or { r = 0.55, g = 0.55, b = 0.55, a = 0.9 }
    end
end

function ZRZ_RulesEditor:refreshZombieDropList(selectedIndex)
    if not self.zombieDropList then return end
    self.zombieDropList:clear()
    self.zombieDropList:setScrollHeight(0)
    self.zombieDropList.itemheight = math.max(ZOMBIE_DROP_ROW_H, self.zombieDropList.itemheight or 0)
    for index, entry in ipairs(self.lootDropRows or {}) do
        self.zombieDropList:addItem(lootDropLine(entry), { index = index, entry = entry })
    end
    local count = #(self.zombieDropList.items or {})
    if count > 0 then
        self.zombieDropList.selected = math.max(1, math.min(selectedIndex or self.zombieDropList.selected or 1, count))
    else
        self.zombieDropList.selected = 0
    end
end

function ZRZ_RulesEditor:onZombieDropSelected()
    local item = self.zombieDropList and self.zombieDropList.items and self.zombieDropList.items[self.zombieDropList.selected]
    local entry = item and item.item and item.item.entry
    if not entry then return end
    self:setZombieDropEditIndex(item.item.index)
    self.zombieDropItemId:setText(tostring(entry.itemId or ""))
    self.zombieDropMin:setText(tostring(entry.minAmount or 1))
    self.zombieDropMax:setText(tostring(entry.maxAmount or 1))
    self.zombieDropChance:setText(formatChancePercent(entry.chancePercent or 0))
    self.zombieDropRowEnabled:setSelected(1, entry.enabled ~= false)
end

function ZRZ_RulesEditor:onZombieDropClear()
    if self.zombieDropItemId then self.zombieDropItemId:setText("") end
    if self.zombieDropMin then self.zombieDropMin:setText("1") end
    if self.zombieDropMax then self.zombieDropMax:setText("1") end
    if self.zombieDropChance then self.zombieDropChance:setText("1") end
    if self.zombieDropRowEnabled then self.zombieDropRowEnabled:setSelected(1, true) end
    if self.zombieDropList then self.zombieDropList.selected = 0 end
    self:setZombieDropEditIndex(nil)
end

function ZRZ_RulesEditor:onZombieDropAddOrUpdate()
    self.lootDropRows = self.lootDropRows or {}
    if #self.lootDropRows >= 20 and not self.zombieDropEditIndex then return end
    local entry = {
        itemId = ZRZ.trim(self.zombieDropItemId and self.zombieDropItemId:getText() or "", 128),
        minAmount = looseNumber(self.zombieDropMin and self.zombieDropMin:getText(), 1) or 1,
        maxAmount = looseNumber(self.zombieDropMax and self.zombieDropMax:getText(), 1) or 1,
        chancePercent = looseNumber(self.zombieDropChance and self.zombieDropChance:getText(), 0) or 0,
        enabled = self.zombieDropRowEnabled and self.zombieDropRowEnabled:isSelected(1) or true,
    }
    if entry.itemId == "" then return end
    local selectedIndex = self.zombieDropEditIndex
    if selectedIndex and selectedIndex > 0 and self.lootDropRows[selectedIndex] then
        self.lootDropRows[selectedIndex] = entry
    else
        self.lootDropRows[#self.lootDropRows + 1] = entry
        selectedIndex = #self.lootDropRows
    end
    self:refreshZombieDropList(selectedIndex)
    self:onZombieDropClear()
end

function ZRZ_RulesEditor:onZombieDropRemove()
    local selectedIndex = self.zombieDropList and self.zombieDropList.selected or 0
    if not selectedIndex or selectedIndex <= 0 or not self.lootDropRows or not self.lootDropRows[selectedIndex] then return end
    table.remove(self.lootDropRows, selectedIndex)
    self:refreshZombieDropList(math.max(1, selectedIndex - 1))
    self:onZombieDropClear()
end

function ZRZ_RulesEditor:createZombiesPage()
    local page = newPage(self)
    self.pages.zombies = page
    local r = self.rules.zombies
    local buttonY, buttonH = 8, 26
    self.zombieSubTabButtons = {}
    self.zombieSubPages = {}

    local generalButton = ISButton:new(PAGE_PAD, buttonY, 160, buttonH, getText("UI_ZRZ_ZombieSubTabGeneral"), self, function(owner) owner:setZombieSubTab("general") end)
    generalButton:initialise(); page:addChild(generalButton)
    self.zombieSubTabButtons.general = generalButton
    local regionalButton = ISButton:new(generalButton:getRight() + 8, buttonY, 220, buttonH, getText("UI_ZRZ_ZombieSubTabRegional"), self, function(owner) owner:setZombieSubTab("regional") end)
    regionalButton:initialise(); page:addChild(regionalButton)
    self.zombieSubTabButtons.regional = regionalButton
    local injectionButton = ISButton:new(regionalButton:getRight() + 8, buttonY, 250, buttonH, getText("UI_ZRZ_ZombieSubTabInjection"), self, function(owner) owner:setZombieSubTab("injection") end)
    injectionButton:initialise(); page:addChild(injectionButton)
    self.zombieSubTabButtons.injection = injectionButton

    local function subPage()
        local panel = ISPanel:new(PAGE_PAD, buttonY + buttonH + 8, page.width - PAGE_PAD * 2, page.height - buttonY - buttonH - 16)
        panel:initialise()
        panel.backgroundColor = { r = 0, g = 0, b = 0, a = 0.12 }
        panel.borderColor = { r = 0.22, g = 0.22, b = 0.22, a = 0.8 }
        page:addChild(panel)
        return panel
    end
    local general = subPage()
    local regional = subPage()
    local injection = subPage()
    self.zombieSubPages.general = general
    self.zombieSubPages.regional = regional
    self.zombieSubPages.injection = injection

    local x1, x2, fieldW = PAGE_PAD, 250, 145
    local x3, x4 = 455, 700
    local function help(control, key)
        return setTooltip(control, getText(key))
    end
    local function label(panel, textKey, x, y, tooltipKey)
        return help(rowLabel(panel, getText(textKey), x, y), tooltipKey)
    end

    local y = PAGE_PAD
    label(general, "UI_ZRZ_Mode", x1, y, "UI_ZRZ_ZedTip_Mode")
    self.zedMode = help(rowCombo(general, { "inherit", "override", "disabled" }, r.mode, x2, y, fieldW, modeLabel, self, ZRZ_RulesEditor.onZombieModeChanged), "UI_ZRZ_ZedTip_Mode")
    y = y + ROW_H

    self.zombieModeControls = {}
    local function modeControlled(control)
        if control then self.zombieModeControls[#self.zombieModeControls + 1] = control end
        return control
    end

    self.existingActionLabel = modeControlled(label(general, "UI_ZRZ_ExistingAction", x1, y, "UI_ZRZ_ZedTip_ExistingAction"))
    self.existingAction = help(rowCombo(general, { "Leave", "MoveOut", "Remove" }, r.existingAction, x2, y, fieldW, existingActionLabel), "UI_ZRZ_ZedTip_ExistingAction")
    modeControlled(self.existingAction)
    y = y + ROW_H

    self.blockEntry = help(rowTick(general, getText("UI_ZRZ_BlockZombieEntry"), r.blockEntry, x2, y, 260), "UI_ZRZ_ZedTip_BlockEntry")
    self.blockExit = help(rowTick(general, getText("UI_ZRZ_BlockZombieExit"), r.blockExit, x4, y, 240), "UI_ZRZ_ZedTip_BlockExit")
    modeControlled(self.blockEntry); modeControlled(self.blockExit)
    y = y + ROW_H

    self.baseSpeedLabel = modeControlled(label(general, "UI_ZRZ_BaseSpeed", x1, y, "UI_ZRZ_ZedTip_BaseSpeed"))
    self.baseSpeed = help(rowCombo(general, { "Default", "Random", "Sprinter", "FastShambler", "Shambler", "Crawler" }, r.baseSpeed, x2, y, fieldW, speedLabel), "UI_ZRZ_ZedTip_BaseSpeed")
    modeControlled(self.baseSpeed)
    self.sprinterChanceLabel = modeControlled(label(general, "UI_ZRZ_SprinterChance", x3, y, "UI_ZRZ_ZedTip_SprinterChance"))
    self.sprinterChance = help(rowEntry(general, formatChancePercent(r.sprinterChance), x4, y, fieldW, false), "UI_ZRZ_ZedTip_SprinterChance")
    modeControlled(self.sprinterChance)
    y = y + ROW_H

    self.toughnessLabel = modeControlled(label(general, "UI_ZRZ_Toughness", x1, y, "UI_ZRZ_ZedTip_Toughness"))
    self.toughness = help(rowCombo(general, { "Default", "Fragile", "Normal", "Tough" }, r.toughness, x2, y, fieldW, toughnessLabel), "UI_ZRZ_ZedTip_Toughness")
    modeControlled(self.toughness)
    y = y + ROW_H

    self.minimumPlayerDistanceLabel = modeControlled(label(general, "UI_ZRZ_MinPlayerDistance", x1, y, "UI_ZRZ_ZedTip_MinDistance"))
    self.minimumPlayerDistance = help(rowEntry(general, r.minimumPlayerDistance, x2, y, fieldW, true), "UI_ZRZ_ZedTip_MinDistance")
    modeControlled(self.minimumPlayerDistance)
    self.maximumPlayerDistanceLabel = modeControlled(label(general, "UI_ZRZ_MaxPlayerDistance", x3, y, "UI_ZRZ_ZedTip_MaxDistance"))
    self.maximumPlayerDistance = help(rowEntry(general, r.maximumPlayerDistance, x4, y, fieldW, true), "UI_ZRZ_ZedTip_MaxDistance")
    modeControlled(self.maximumPlayerDistance)
    y = y + ROW_H

    self.avoidPlayerSight = help(rowTick(general, getText("UI_ZRZ_AvoidPlayerSight"), r.avoidPlayerSight, x2, y, 260), "UI_ZRZ_ZedTip_AvoidSight")
    self.zedBlockSafehouses = help(rowTick(general, getText("UI_ZRZ_ZedBlockSafehouses"), r.blockSafehouses, x4, y, 240), "UI_ZRZ_ZedTip_BlockSafehouses")
    modeControlled(self.avoidPlayerSight); modeControlled(self.zedBlockSafehouses)
    y = y + ROW_H

    y = PAGE_PAD
    label(regional, "UI_ZRZ_SystemOneMode", x1, y, "UI_ZRZ_ZedTip_SystemOneMode")
    self.systemOneMode = help(rowCombo(regional, { "disabled", "vanilla" }, r.populationControl and "vanilla" or "disabled", x2, y, fieldW, systemOneModeLabel, self, ZRZ_RulesEditor.onSystemOneModeChanged), "UI_ZRZ_ZedTip_SystemOneMode")
    y = y + ROW_H

    self.vanillaMultiplierLabel = label(regional, "UI_ZRZ_VanillaMultiplier", x1, y, "UI_ZRZ_ZedTip_VanillaMultiplier")
    self.vanillaMultiplier = help(rowEntry(regional, r.vanillaMultiplier, x2, y, fieldW, false), "UI_ZRZ_ZedTip_VanillaMultiplier")
    y = y + ROW_H

    self.zedRespawnEnabled = help(rowTick(regional, getText("UI_ZRZ_ZedRespawnEnabled"), r.respawnEnabled, x1, y, 280), "UI_ZRZ_ZedTip_RespawnEnabled")
    self.zedRespawnHoursLabel = label(regional, "UI_ZRZ_ZedRespawnHours", x3, y, "UI_ZRZ_ZedTip_RespawnHours")
    self.zedRespawnHours = help(rowEntry(regional, r.respawnHours, x4, y, fieldW, false), "UI_ZRZ_ZedTip_RespawnHours")
    y = y + ROW_H

    self.zedUnseenHoursLabel = label(regional, "UI_ZRZ_ZedUnseenHours", x1, y, "UI_ZRZ_ZedTip_UnseenHours")
    self.zedUnseenHours = help(rowEntry(regional, r.unseenHours, x2, y, fieldW, false), "UI_ZRZ_ZedTip_UnseenHours")
    self.allowRespawnOccupied = help(rowTick(regional, getText("UI_ZRZ_AllowRespawnOccupied"), r.allowRespawnWhileOccupied, x3, y, 330), "UI_ZRZ_ZedTip_RespawnOccupied")
    y = y + ROW_H

    self.trimPopulationExcess = help(rowTick(regional, getText("UI_ZRZ_TrimPopulationExcess"), r.trimPopulationExcess, x1, y, 360), "UI_ZRZ_ZedTip_TrimPopulationExcess")

    local ix1, ix2, ix3, ix4, injectionFieldW = PAGE_PAD, 300, 465, 790, 130
    y = PAGE_PAD
    label(injection, "UI_ZRZ_InjectionMode", ix1, y, "UI_ZRZ_ZedTip_InjectionMode")
    self.injectionMode = help(rowCombo(injection, { "disabled", "once", "wave", "maintain" }, r.injectionMode, ix2, y, injectionFieldW, injectionModeLabel, self, ZRZ_RulesEditor.onInjectionModeChanged), "UI_ZRZ_ZedTip_InjectionMode")
    y = y + ROW_H

    self.injectionAmountLabel = label(injection, "UI_ZRZ_ZombiesToCreate", ix1, y, "UI_ZRZ_ZedTip_InjectionAmount")
    self.injectionAmount = help(rowEntry(injection, r.injectionAmount, ix2, y, injectionFieldW, true), "UI_ZRZ_ZedTip_InjectionAmount")
    self.injectionMaximumLabel = label(injection, "UI_ZRZ_MaxZombiesInZone", ix3, y, "UI_ZRZ_ZedTip_InjectionMaximum")
    self.injectionMaximumPopulation = help(rowEntry(injection, r.injectionMaximumPopulation, ix4, y, injectionFieldW, true), "UI_ZRZ_ZedTip_InjectionMaximum")
    y = y + ROW_H

    self.trimInjectionExcess = help(rowTick(injection, getText("UI_ZRZ_TrimInjectionExcess"), r.trimInjectionExcess, ix1, y, 420), "UI_ZRZ_ZedTip_TrimInjectionExcess")
    y = y + ROW_H

    self.injectionIntervalLabel = label(injection, "UI_ZRZ_ReinforcementInterval", ix1, y, "UI_ZRZ_ZedTip_InjectionInterval")
    self.injectionInterval = help(rowEntry(injection, r.injectionIntervalHours or 24, ix2, y, injectionFieldW, false), "UI_ZRZ_ZedTip_InjectionInterval")
    self.injectionDurationLabel = label(injection, "UI_ZRZ_EventDuration", ix3, y, "UI_ZRZ_ZedTip_InjectionDuration")
    self.injectionDuration = help(rowEntry(injection, r.injectionDurationHours, ix4, y, injectionFieldW, false), "UI_ZRZ_ZedTip_InjectionDuration")
    y = y + ROW_H

    self.injectionLifetimeLabel = label(injection, "UI_ZRZ_MaxCreatedDuringEvent", ix1, y, "UI_ZRZ_ZedTip_InjectionLimit")
    self.injectionLifetimeLimit = help(rowEntry(injection, r.injectionLifetimeLimit, ix2, y, injectionFieldW, true), "UI_ZRZ_ZedTip_InjectionLimit")
    y = y + ROW_H + 6

    self.injectionPerformanceLabel = label(injection, "UI_ZRZ_PerformanceSection", ix1, y, "UI_ZRZ_ZedTip_PerformanceSection")
    y = y + ROW_H
    self.spawnBatchLabel = label(injection, "UI_ZRZ_ZombiesPerStep", ix1, y, "UI_ZRZ_ZedTip_BatchSize")
    self.spawnBatchSize = help(rowEntry(injection, r.spawnBatchSize, ix2, y, injectionFieldW, true), "UI_ZRZ_ZedTip_BatchSize")
    self.spawnBatchIntervalLabel = label(injection, "UI_ZRZ_PauseBetweenSteps", ix3, y, "UI_ZRZ_ZedTip_BatchInterval")
    self.spawnBatchInterval = help(rowEntry(injection, r.spawnBatchIntervalSeconds, ix4, y, injectionFieldW, true), "UI_ZRZ_ZedTip_BatchInterval")
    y = y + ROW_H + 10

    self.injectionSummary = ISLabel:new(ix1, y, 20, "", 0.65, 0.88, 1, 1, UIFont.Small, true)
    self.injectionSummary:initialise(); injection:addChild(self.injectionSummary)
    self.injectionWarning = ISLabel:new(ix1, y + 24, 20, "", 1, 0.55, 0.25, 1, UIFont.Small, true)
    self.injectionWarning:initialise(); injection:addChild(self.injectionWarning)

    self:setZombieSubTab("general")
    self:updateZombieModeUI()
    self:updateSystemOneModeUI()
end

function ZRZ_RulesEditor:onZombieModeChanged()
    self:updateZombieModeUI()
end

function ZRZ_RulesEditor:onSystemOneModeChanged()
    self:updateSystemOneModeUI()
end

function ZRZ_RulesEditor:onInjectionModeChanged()
    self:updateInjectionModeUI()
end

local function setControlsVisible(visible, ...)
    for _, control in ipairs({ ... }) do if control then control:setVisible(visible) end end
end

function ZRZ_RulesEditor:updateZombieModeUI()
    if not self.zedMode then return end
    local override = selected(self.zedMode) == "override"
    setControlsVisible(override, unpack(self.zombieModeControls or {}))
    if self.zombieSubTabButtons then
        if self.zombieSubTabButtons.regional then self.zombieSubTabButtons.regional:setVisible(override) end
        if self.zombieSubTabButtons.injection then self.zombieSubTabButtons.injection:setVisible(override) end
    end
    if not override and self.activeZombieSubTab ~= "general" then
        self:setZombieSubTab("general")
    end
    if self.zombieSubPages then
        if self.zombieSubPages.regional then self.zombieSubPages.regional:setVisible(override and self.activeZombieSubTab == "regional") end
        if self.zombieSubPages.injection then self.zombieSubPages.injection:setVisible(override and self.activeZombieSubTab == "injection") end
    end
end

function ZRZ_RulesEditor:updateSystemOneModeUI()
    if not self.systemOneMode then return end
    local enabled = selected(self.systemOneMode) == "vanilla"
    setControlsVisible(enabled,
        self.vanillaMultiplierLabel, self.vanillaMultiplier,
        self.zedRespawnEnabled, self.zedRespawnHoursLabel, self.zedRespawnHours,
        self.zedUnseenHoursLabel, self.zedUnseenHours, self.allowRespawnOccupied,
        self.trimPopulationExcess)
end

function ZRZ_RulesEditor:updateInjectionModeUI()
    if not self.injectionMode then return end
    local mode = selected(self.injectionMode) or "disabled"
    local enabled = mode ~= "disabled"
    local wave = mode == "wave"
    local maintain = mode == "maintain"

    setControlsVisible(enabled, self.injectionAmountLabel, self.injectionAmount,
        self.injectionPerformanceLabel, self.spawnBatchLabel, self.spawnBatchSize,
        self.spawnBatchIntervalLabel, self.spawnBatchInterval,
        self.trimInjectionExcess)
    setControlsVisible(enabled and not maintain, self.injectionMaximumLabel, self.injectionMaximumPopulation)
    setControlsVisible(wave, self.injectionIntervalLabel, self.injectionInterval)
    setControlsVisible(wave or maintain, self.injectionDurationLabel, self.injectionDuration,
        self.injectionLifetimeLabel, self.injectionLifetimeLimit)

    if mode == "once" then
        self.injectionAmountLabel:setName(getText("UI_ZRZ_ZombiesToCreate"))
    elseif mode == "wave" then
        self.injectionAmountLabel:setName(getText("UI_ZRZ_ZombiesPerReinforcement"))
    elseif mode == "maintain" then
        self.injectionAmountLabel:setName(getText("UI_ZRZ_DesiredZombiesInZone"))
        self.injectionDurationLabel:setName(getText("UI_ZRZ_MaintainForHours"))
        self.injectionLifetimeLabel:setName(getText("UI_ZRZ_MaxReplacements"))
    end
    if not maintain then
        self.injectionDurationLabel:setName(getText("UI_ZRZ_EventDuration"))
        self.injectionLifetimeLabel:setName(getText("UI_ZRZ_MaxCreatedDuringEvent"))
    end

    local amount = math.max(0, tonumber(self.injectionAmount and self.injectionAmount:getText()) or 0)
    local maximum = math.max(0, tonumber(self.injectionMaximumPopulation and self.injectionMaximumPopulation:getText()) or 0)
    local effectiveMaximum = maximum > 0 and maximum or amount
    local perStep = math.max(1, tonumber(self.spawnBatchSize and self.spawnBatchSize:getText()) or 1)
    local stepSeconds = math.max(1, tonumber(self.spawnBatchInterval and self.spawnBatchInterval:getText()) or 1)
    local steps = math.ceil(amount / perStep)
    local estimatedMinutes = math.ceil(steps * stepSeconds / 60)

    local summary = getText("UI_ZRZ_ControlledSpawnDisabled")
    if mode == "once" then
        summary = getText("UI_ZRZ_SummaryOnce", tostring(amount), tostring(perStep), tostring(estimatedMinutes))
    elseif mode == "wave" then
        local interval = tonumber(self.injectionInterval and self.injectionInterval:getText()) or 24
        summary = getText("UI_ZRZ_SummaryWave", tostring(amount), tostring(interval), tostring(effectiveMaximum))
    elseif mode == "maintain" then
        summary = getText("UI_ZRZ_SummaryMaintain", tostring(amount), tostring(perStep))
    end
    self.injectionSummary:setName(summary)

    local warning = ""
    if enabled and amount <= 0 then
        warning = getText("UI_ZRZ_WarnZeroAmount")
    elseif enabled and selected(self.existingAction) == "Remove" then
        warning = getText("UI_ZRZ_WarnExistingRemove")
    elseif enabled and selected(self.existingAction) == "MoveOut" then
        warning = getText("UI_ZRZ_WarnExistingMoveOut")
    elseif enabled and self.blockEntry and self.blockEntry:isSelected(1) then
        warning = getText("UI_ZRZ_WarnBlockEntry")
    elseif (mode == "once" or mode == "wave") and maximum > 0 and maximum < amount then
        warning = getText("UI_ZRZ_WarnMaximumBelowAmount")
    end
    self.injectionWarning:setName(warning)
end

function ZRZ_RulesEditor:setZombieSubTab(tabId)
    self.activeZombieSubTab = tabId
    for id, panel in pairs(self.zombieSubPages or {}) do panel:setVisible(id == tabId) end
    for id, button in pairs(self.zombieSubTabButtons or {}) do
        if id == tabId then
            button.backgroundColor = { r = 0.24, g = 0.07, b = 0.07, a = 1 }
            button.textColor = { r = 1, g = 0.88, b = 0.88, a = 1 }
        else
            button.backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 }
            button.textColor = { r = 1, g = 1, b = 1, a = 1 }
        end
    end
    self:updateInjectionModeUI()
    self:updateZombieModeUI()
end

function ZRZ_RulesEditor:prerender()
    ISPanel.prerender(self)
    self:updateInjectionModeUI()
    self:refreshTemplateOptions(false)
end

function ZRZ_RulesEditor:createTemplatesPage()
    local page = newPage(self)
    self.pages.templates = page
    local x1 = PAGE_PAD
    local x2 = x1 + LABEL_W
    local y = PAGE_PAD

    rowLabel(page, getText("UI_ZRZ_Template"), x1, y)
    self.templateCombo = ISComboBox:new(x2, y, FIELD_W, 24, self, self.onTemplateSelectionChanged)
    self.templateCombo:initialise()
    self.templateCombo.noSelectionText = getText("UI_ZRZ_SelectTemplate")
    page:addChild(self.templateCombo)
    y = y + ROW_H + 6

    self.applyTemplateButton = ISButton:new(x2, y, FIELD_W, 26, getText("UI_ZRZ_ApplyTemplate"), self, self.onApplyTemplate)
    self.applyTemplateButton:initialise()
    page:addChild(self.applyTemplateButton)
    self.applyTemplateButton:setEnable(false)
    y = y + ROW_H + 6

    self.deleteTemplateButton = ISButton:new(x2, y, FIELD_W, 26, getText("UI_ZRZ_DeleteTemplate"), self, self.onDeleteTemplate)
    self.deleteTemplateButton:initialise()
    page:addChild(self.deleteTemplateButton)
    self.deleteTemplateButton:setEnable(false)
    y = y + ROW_H + 10

    rowLabel(page, getText("UI_ZRZ_ApplyTemplateDanger"), x1, y)
    self.templateDangerCombo = rowCombo(page, ZRZ.DANGER_ORDER, (self.rules.presentation or {}).danger or "low", x2, y, FIELD_W, dangerLabel)
    y = y + ROW_H + 6

    self.applyTemplateDangerButton = ISButton:new(x2, y, FIELD_W, 26, getText("UI_ZRZ_ApplyTemplateDangerButton"), self, self.onApplyTemplateToDanger)
    self.applyTemplateDangerButton:initialise()
    page:addChild(self.applyTemplateDangerButton)
    self.applyTemplateDangerButton:setEnable(false)
    y = y + ROW_H + 10

    rowLabel(page, getText("UI_ZRZ_SaveTemplate"), x1, y)
    self.templateName = rowEntry(page, "", x2, y, FIELD_W, false)
    y = y + ROW_H + 6

    self.saveTemplateButton = ISButton:new(x2, y, FIELD_W, 26, getText("UI_ZRZ_SaveTemplateButton"), self, self.onSaveTemplate)
    self.saveTemplateButton:initialise()
    page:addChild(self.saveTemplateButton)
    y = y + ROW_H + 10

    rowLabel(page, getText("UI_ZRZ_LootPreset"), x1, y)
    self.lootPresetCombo = ISComboBox:new(x2, y, FIELD_W, 24, nil, nil)
    self.lootPresetCombo:initialise()
    for name in pairs(C.getSnapshot().lootPresets or {}) do
        self.lootPresetCombo:addOptionWithData(name, name)
    end
    page:addChild(self.lootPresetCombo)
    y = y + ROW_H + 6

    self.applyLootPresetButton = ISButton:new(x2, y, FIELD_W, 26, getText("UI_ZRZ_ApplyLootPreset"), self, self.onApplyLootPreset)
    self.applyLootPresetButton:initialise()
    page:addChild(self.applyLootPresetButton)
    y = y + ROW_H + 6

    rowLabel(page, getText("UI_ZRZ_SaveLootPreset"), x1, y)
    self.lootPresetName = rowEntry(page, "", x2, y, FIELD_W, false)
    y = y + ROW_H + 6

    self.saveLootPresetButton = ISButton:new(x2, y, FIELD_W, 26, getText("UI_ZRZ_SaveLootPresetButton"), self, self.onSaveLootPreset)
    self.saveLootPresetButton:initialise()
    page:addChild(self.saveLootPresetButton)

    self:refreshTemplateOptions(true)
end

function ZRZ_RulesEditor:onTemplateSelectionChanged()
    local selectedName = self.templateCombo and self.templateCombo:getOptionData(self.templateCombo.selected)
    if self.applyTemplateButton then self.applyTemplateButton:setEnable(selectedName ~= nil) end
    if self.applyTemplateDangerButton then self.applyTemplateDangerButton:setEnable(selectedName ~= nil) end
    if self.deleteTemplateButton then self.deleteTemplateButton:setEnable(selectedName ~= nil) end
end

function ZRZ_RulesEditor:refreshTemplateOptions(force)
    if not self.templateCombo then return end
    local snap = C.getSnapshot()
    local revision = tonumber(snap.stateRevision) or 0
    local names = sortedTableKeys(snap.templates)
    -- metadataRevision and adminMetadata are separate packets in MP. Include
    -- the names in the cache key so the second packet still refreshes the UI
    -- when both packets carry the same state revision.
    local signature = tostring(revision) .. "\0" .. table.concat(names, "\0")
    if not force and self.templateOptionsSignature == signature then return end

    local selectedName = self.pendingTemplateName
        or self.templateCombo:getOptionData(self.templateCombo.selected)
    self.templateCombo:clear()
    for _, name in ipairs(names) do
        self.templateCombo:addOptionWithData(name, name)
    end

    -- ISComboBox automatically selects the first inserted option. Templates
    -- must be chosen explicitly so an arbitrary table order cannot apply the
    -- wrong configuration.
    self.templateCombo.selected = 0
    if selectedName and type(snap.templates) == "table" and snap.templates[selectedName] then
        self.templateCombo:selectData(selectedName)
        if self.pendingTemplateName == selectedName then self.pendingTemplateName = nil end
    end
    self.templateOptionsSignature = signature
    self:onTemplateSelectionChanged()
end

function ZRZ_RulesEditor:showTab(tabId)
    self.activeTab = tabId
    for id, page in pairs(self.pages) do
        page:setVisible(id == tabId)
    end
    for id, button in pairs(self.tabButtons) do
        if id == tabId then
            button.backgroundColor = { r = 0.24, g = 0.07, b = 0.07, a = 1 }
            button.textColor = { r = 1, g = 0.88, b = 0.88, a = 1 }
        else
            button.backgroundColor = { r = 0, g = 0, b = 0, a = 0.8 }
            button.textColor = { r = 1, g = 1, b = 1, a = 1 }
        end
    end
    self:updateZombieModeUI()
end

function ZRZ_RulesEditor:collectZone()
    local updated = ZRZ.deepCopy(self.zoneData)
    local r = updated.rules

    updated.name = ZRZ.trim(self.zoneName:getText(), 80)
    if updated.name == "" then updated.name = getText("UI_ZRZ_NewZone") end
    updated.priority = tonumber(self.zonePriority:getText()) or 0

    r.presentation.title = ZRZ.trim(self.bannerTitle:getText(), 80)
    r.presentation.subtitle = ZRZ.trim(self.bannerSubtitle:getText(), 160)
    r.presentation.danger = selected(self.zoneDanger) or "low"
    r.presentation.showBanner = self.showBanner:isSelected(1)
    r.presentation.showExit = self.showExit:isSelected(1)
    r.presentation.showOnMap = self.showOnMap:isSelected(1)
    r.presentation.showNameOnMap = self.showNameOnMap:isSelected(1)
    r.presentation.showMapFill = self.showMapFill:isSelected(1)
    r.presentation.mapBorderStyle = selected(self.mapBorderStyle) or "dashed"

    r.access.mode = selected(self.accessMode)
    r.access.policy = selected(self.accessPolicy)
    r.access.allowUsers = csv(self.allowUsers:getText())
    r.access.denyUsers = csv(self.denyUsers:getText())
    r.access.allowFactions = csv(self.allowFactions:getText())
    r.access.staffBypass = self.staffBypass:isSelected(1)

    r.pvp.state = selected(self.pvpState) or "disabled"
    if r.pvp.state == "disabled" then
        r.pvp.mode = "override"
        r.pvp.allowed = false
    else
        r.pvp.mode = "override"
        r.pvp.allowed = true
    end

    r.loot.mode = selected(self.lootMode)
    r.loot.enabled = self.lootEnabled:isSelected(1)
    r.loot.respawnHours = tonumber(self.respawn:getText()) or 0
    r.loot.unseenHours = tonumber(self.unseen:getText()) or 0
    r.loot.amountMultiplier = tonumber(self.amount:getText()) or 1
    r.loot.maxItemsPerContainer = tonumber(self.maxItemsPerContainer:getText()) or 0
    r.loot.refillThreshold = tonumber(self.threshold:getText()) or 1
    r.loot.hardItemCap = tonumber(self.hardCap:getText()) or 0
    r.loot.onlyLooted = self.onlyLooted:isSelected(1)
    r.loot.blockSafehouses = self.blockSafe:isSelected(1)
    r.loot.blockPlayerBuilt = self.blockBuilt:isSelected(1)
    r.loot.zombieDropsEnabled = self.zombieDropEnabled and self.zombieDropEnabled:isSelected(1) or false
    r.loot.zombieDrops = ZRZ.deepCopy(self.lootDropRows or {})
    r.loot.categoryMultipliers = {}
    for _, def in ipairs(ZRZ.LOOT_CATEGORY_DEFS or {}) do
        local field = self.lootCategoryFields and self.lootCategoryFields[def.option]
        if field then
            local value = tonumber(field:getText())
            if value and value ~= 1 then
                r.loot.categoryMultipliers[def.option] = value
            end
        end
    end

    r.protection.mode = selected(self.protectionMode) or "inherit"
    r.protection.noBuilding = self.noBuilding:isSelected(1)
    r.protection.noPlacing = self.noPlacing:isSelected(1)
    r.protection.noPickup = self.noPickup:isSelected(1)
    r.protection.noScrap = self.noScrap:isSelected(1)
    r.protection.noDestruction = self.noDestruction:isSelected(1)
    r.protection.noSafehouse = self.noSafehouse:isSelected(1)
    r.protection.noFireStart = self.noFire:isSelected(1)
    r.protection.noFireSpread = self.noFire:isSelected(1)
    r.protection.noLiteratureRemoval = self.noLiteratureRemoval:isSelected(1)
    r.protection.allowLiteratureRemovalUsers = csv(self.literatureAllowUsers:getText())
    if r.protection.mode == "inherit" and (
        r.protection.noBuilding or r.protection.noPlacing or r.protection.noPickup or
        r.protection.noScrap or r.protection.noDestruction or r.protection.noSafehouse or
        r.protection.noFireStart or r.protection.noFireSpread or
        r.protection.noLiteratureRemoval or #r.protection.allowLiteratureRemovalUsers > 0
    ) then
        r.protection.mode = "override"
    end

    r.zombies.mode = selected(self.zedMode)
    r.zombies.populationControl = selected(self.systemOneMode) == "vanilla"
    r.zombies.populationMode = "VanillaMultiplier"
    r.zombies.vanillaMultiplier = tonumber(self.vanillaMultiplier:getText()) or 1
    r.zombies.respawnEnabled = self.zedRespawnEnabled:isSelected(1)
    r.zombies.respawnHours = tonumber(self.zedRespawnHours:getText()) or 24
    r.zombies.unseenHours = tonumber(self.zedUnseenHours:getText()) or 0
    r.zombies.allowRespawnWhileOccupied = self.allowRespawnOccupied:isSelected(1)
    r.zombies.spawnBatchSize = tonumber(self.spawnBatchSize:getText()) or 3
    r.zombies.spawnBatchIntervalSeconds = tonumber(self.spawnBatchInterval:getText()) or 10
    r.zombies.minimumPlayerDistance = tonumber(self.minimumPlayerDistance:getText()) or 35
    r.zombies.maximumPlayerDistance = tonumber(self.maximumPlayerDistance:getText()) or 90
    r.zombies.injectionMode = selected(self.injectionMode) or "disabled"
    r.zombies.injectionAmount = tonumber(self.injectionAmount:getText()) or 0
    r.zombies.injectionMaximumPopulation = tonumber(self.injectionMaximumPopulation:getText()) or 0
    r.zombies.injectionLifetimeLimit = tonumber(self.injectionLifetimeLimit:getText()) or 0
    r.zombies.injectionIntervalHours = tonumber(self.injectionInterval:getText()) or 24
    r.zombies.injectionDurationHours = tonumber(self.injectionDuration:getText()) or 0
    if r.zombies.injectionMode == "once" then
        r.zombies.injectionLifetimeLimit = 0
        r.zombies.injectionDurationHours = 0
    elseif r.zombies.injectionMode == "maintain" then
        r.zombies.injectionMaximumPopulation = r.zombies.injectionAmount
    elseif r.zombies.injectionMode == "disabled" then
        r.zombies.injectionAmount = 0
        r.zombies.injectionMaximumPopulation = 0
        r.zombies.injectionLifetimeLimit = 0
        r.zombies.injectionDurationHours = 0
    end
    r.zombies.existingAction = selected(self.existingAction)
    r.zombies.baseSpeed = selected(self.baseSpeed)
    r.zombies.sprinterChance = looseNumber(self.sprinterChance and self.sprinterChance:getText(), 0) or 0
    r.zombies.toughness = selected(self.toughness)
    r.zombies.trimPopulationExcess = r.zombies.populationControl and self.trimPopulationExcess and self.trimPopulationExcess:isSelected(1) or false
    r.zombies.trimInjectionExcess = r.zombies.injectionMode ~= "disabled" and self.trimInjectionExcess and self.trimInjectionExcess:isSelected(1) or false
    r.zombies.trimExcess = r.zombies.trimPopulationExcess or r.zombies.trimInjectionExcess
    r.zombies.blockEntry = self.blockEntry:isSelected(1)
    r.zombies.blockExit = self.blockExit:isSelected(1)
    r.zombies.avoidPlayerSight = self.avoidPlayerSight:isSelected(1)
    r.zombies.blockSafehouses = self.zedBlockSafehouses:isSelected(1)

    r.radiation = r.radiation or {}
    r.radiation.mode = selected(self.radiationMode) or "inherit"
    r.radiation.damagePerMinute = looseNumber(self.radiationDamage:getText(), 2)
    r.radiation.maskProtects = self.radiationMask:isSelected(1)
    r.radiation.suitProtects = self.radiationSuit:isSelected(1)
    r.radiation.showFog = self.radiationFog:isSelected(1)
    r.radiation.fogStrength = looseNumber(self.radiationFogStrength:getText(), 0.35)

    r.hunting = r.hunting or {}
    r.hunting.mode = selected(self.huntingMode) or "inherit"
    r.hunting.spawnEnabled = self.huntingSpawn:isSelected(1)
    r.hunting.species = {}
    for index, id in ipairs(self.huntingSpeciesIds or {}) do
        if self.huntingSpecies:isSelected(index) then r.hunting.species[#r.hunting.species + 1] = id end
    end
    r.hunting.maxAnimals = tonumber(self.huntingMax:getText()) or 6
    r.hunting.groupSize = tonumber(self.huntingGroup:getText()) or 2
    r.hunting.spawnIntervalHours = looseNumber(self.huntingInterval:getText(), 6)
    r.hunting.bonusPercent = tonumber(self.huntingBonus:getText()) or 50

    return updated
end

function ZRZ_RulesEditor:onSave()
    local snapshot = C.getSnapshot()
    local zone = snapshot.zones[self.zoneId]
    if not zone then return end
    local updated = self:collectZone()
    -- Priority or on/off changes decide who rules shared spots.
    C.confirmOverlaps(updated.name or zone.name, ZRZ.newZoneOverlaps(snapshot.zones, zone, updated), function()
        C.sendRequest("updateZone", {
            expectedStateRevision = C.getSnapshot().stateRevision,
            expectedZoneRevision = zone.revision,
            zoneId = zone.id,
            zone = updated
        })
        if ZRZ_RulesEditor.instance == self then self:onClose() end
    end)
end

function ZRZ_RulesEditor:onClose()
    self:removeFromUIManager()
    ZRZ_RulesEditor.instance = nil
end

function ZRZ_RulesEditor:close()
    self:onClose()
end

function ZRZ_RulesEditor:onSaveTemplate()
    local snap = C.getSnapshot()
    local name = ZRZ.trim(self.templateName:getText(), 64)
    if name == "" then return end
    local updated = self:collectZone()
    self.pendingTemplateName = name
    C.sendRequest("saveTemplate", {
        expectedStateRevision = snap.stateRevision,
        name = name,
        template = {
            enabled = updated.enabled ~= false,
            preset = updated.preset,
            priority = updated.priority,
            -- Persist every rule group, including the complete zombie profile
            -- and the zombie-drop configuration.
            rules = ZRZ.deepCopy(updated.rules),
        },
    })
end

function ZRZ_RulesEditor:onDeleteTemplate()
    local snap = C.getSnapshot()
    local templateName = self.templateCombo and self.templateCombo:getOptionData(self.templateCombo.selected)
    if templateName and snap.templates and snap.templates[templateName] then
        C.sendRequest("deleteTemplate", {
            expectedStateRevision = snap.stateRevision,
            name = templateName,
        })
        self.pendingTemplateName = nil
        self:refreshTemplateOptions(true)
    end
end

function ZRZ_RulesEditor:onApplyTemplate()
    local snap = C.getSnapshot()
    local zone = snap.zones[self.zoneId]
    local templateName = self.templateCombo and self.templateCombo:getOptionData(self.templateCombo.selected)
    if zone and templateName and snap.templates and snap.templates[templateName] then
        C.sendRequest("applyTemplate", {
            expectedStateRevision = snap.stateRevision,
            zoneId = zone.id,
            name = templateName
        })
        self:onClose()
    end
end

function ZRZ_RulesEditor:onApplyTemplateToDanger()
    local snap = C.getSnapshot()
    local templateName = self.templateCombo and self.templateCombo:getOptionData(self.templateCombo.selected)
    local danger = self.templateDangerCombo and self.templateDangerCombo:getOptionData(self.templateDangerCombo.selected)
    if templateName and danger and snap.templates and snap.templates[templateName] then
        C.sendRequest("applyTemplateToDanger", {
            expectedStateRevision = snap.stateRevision,
            name = templateName,
            danger = danger,
        })
        self:onClose()
    end
end

function ZRZ_RulesEditor:onSaveLootPreset()
    local snap = C.getSnapshot()
    local name = ZRZ.trim(self.lootPresetName:getText(), 64)
    if name == "" then return end
    local updated = self:collectZone()
    C.sendRequest("saveLootPreset", {
        expectedStateRevision = snap.stateRevision,
        name = name,
        loot = updated.rules.loot
    })
end

function ZRZ_RulesEditor:onApplyLootPreset()
    local snap = C.getSnapshot()
    local opt = self.lootPresetCombo.options[self.lootPresetCombo.selected]
    if opt and type(snap.lootPresets) == "table" then
        local preset = snap.lootPresets[opt.data]
        if preset then
            self:applyLootRulesToControls(preset)
            self:showTab("loot")
        end
    end
end

function ZRZ_RulesEditor.open(zoneId)
    local zone = C.getSnapshot().zones[zoneId]
    if not zone then return end
    if ZRZ_RulesEditor.instance then ZRZ_RulesEditor.instance:onClose() end
    local w, h = 980, 620
    local core = getCore()
    local panel = ZRZ_RulesEditor:new((core:getScreenWidth() - w) / 2, (core:getScreenHeight() - h) / 2, w, h, zone)
    panel:initialise()
    panel:instantiate()
    panel:addToUIManager()
    panel:setAlwaysOnTop(true)
    ZRZ_RulesEditor.instance = panel
end
