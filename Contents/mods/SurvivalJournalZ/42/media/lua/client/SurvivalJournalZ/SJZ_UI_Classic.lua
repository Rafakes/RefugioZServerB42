require "ISUI/ISPanelJoypad"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"
require "ISUI/ISTextEntryBox"
require "ISUI/ISComboBox"
require "ISUI/ISModalDialog"
require "ISUI/ISResizeWidget"
require "SurvivalJournalZ/SJZ_Shared"
require "SurvivalJournalZ/SJZ_Client"
require "SurvivalJournalZ/SJZ_UIText"

-- Janela classica de RESERVA: so existe quando o RZ_UIKit nao esta ativo.
-- Com o kit, a janela do diario e a de SJZ_UI.lua.
if SurvivalJournalZ.UIText.hasKit() then return end

SurvivalJournalZ.UI = SurvivalJournalZ.UI or {}
local UI = SurvivalJournalZ.UI
local SJZ = SurvivalJournalZ

local TITLE_H = 42
local TAB_H = 30
local BUTTON_H = 28
local MARGIN = 12
local MIN_WINDOW_W = 820
local MIN_WINDOW_H = 500
local DEFAULT_WINDOW_W = 900
local DEFAULT_WINDOW_H = 640
local SKILLS_SUMMARY_H = 48
local SKILL_ROW_H = 36
local SKILL_TOOLTIP_W = 380
local RED = { r = 0.42, g = 0.05, b = 0.05, a = 0.95 }
local RED_HOVER = { r = 0.66, g = 0.09, b = 0.09, a = 0.98 }
local DISABLED = { r = 0.18, g = 0.18, b = 0.18, a = 0.85 }
local JOURNAL_TITLE_KEYS = {
    Basic = "UI_SurvivalJournalZ_Journal_Basic",
    Advanced = "UI_SurvivalJournalZ_Journal_Advanced",
    Expert = "UI_SurvivalJournalZ_Journal_Expert",
}

SJZJournalWindow = ISPanelJoypad:derive("SJZJournalWindow")

local function shortText(value, length)
    value = tostring(value or "")
    local characters = {}
    for character in string.gmatch(value, "[%z\1-\127\194-\244][\128-\191]*") do
        characters[#characters + 1] = character
    end
    if #characters <= length then return value end
    local visible = {}
    for index = 1, math.max(1, length - 3) do visible[#visible + 1] = characters[index] end
    return table.concat(visible) .. "..."
end

local function formatNumber(value)
    value = tonumber(value) or 0
    if value >= 100000 then return string.format("%.0fk", value / 1000) end
    if value >= 1000 then return string.format("%.1fk", value / 1000) end
    return string.format("%.1f", value)
end

local function measureText(font, value)
    return getTextManager():MeasureStringX(font, tostring(value or ""))
end

local function fitText(font, value, maxWidth)
    value = tostring(value or "")
    if value == "" or maxWidth <= 0 then return "" end
    if measureText(font, value) <= maxWidth then return value end

    local characters = {}
    for character in string.gmatch(value, "[%z\1-\127\194-\244][\128-\191]*") do
        characters[#characters + 1] = character
    end

    local ellipsis = "..."
    local ellipsisWidth = measureText(font, ellipsis)
    if ellipsisWidth >= maxWidth then return ellipsis end

    local visible = {}
    for index = 1, #characters do
        visible[#visible + 1] = characters[index]
        if measureText(font, table.concat(visible)) + ellipsisWidth > maxWidth then
            visible[#visible] = nil
            break
        end
    end

    if #visible == 0 then return ellipsis end
    return table.concat(visible) .. ellipsis
end

local function wrapText(font, value, maxWidth)
    value = tostring(value or "")
    local lines = {}
    if value == "" then return lines end

    for paragraph in string.gmatch(value, "([^\n]*)\n?") do
        if paragraph == "" then
            if #lines == 0 or lines[#lines] ~= "" then lines[#lines + 1] = "" end
        else
            local current = ""
            for word in string.gmatch(paragraph, "%S+") do
                local candidate = current == "" and word or (current .. " " .. word)
                if current == "" or measureText(font, candidate) <= maxWidth then
                    current = candidate
                else
                    lines[#lines + 1] = current
                    current = word
                end
            end
            if current ~= "" then lines[#lines + 1] = current end
        end
    end

    return lines
end

local function drawWrappedText(window, font, value, x, y, maxWidth, color, lineHeight)
    local lines = wrapText(font, value, maxWidth)
    local r, g, b = color[1], color[2], color[3]
    lineHeight = lineHeight or 16
    for index, line in ipairs(lines) do
        window:drawText(line, x, y + (index - 1) * lineHeight, r, g, b, 1, font)
    end
    return #lines * lineHeight
end

local function formatHoursSurvived(hours)
    hours = math.max(0, tonumber(hours) or 0)
    local wholeHours = math.floor(hours)
    local minutes = math.floor((hours - wholeHours) * 60 + 0.5)
    if minutes >= 60 then
        wholeHours = wholeHours + 1
        minutes = minutes - 60
    end
    return string.format(getText("UI_SurvivalJournalZ_HoursMinutes"), wholeHours, minutes)
end

local function localizeText(key)
    if not key or key == "" then return nil end
    local localized = getText(key)
    if localized and localized ~= "" and localized ~= key then return localized end
    return nil
end

local function resolveJournalTitle(state)
    if not state then return getText("UI_SurvivalJournalZ_Title") end

    local tierKey = JOURNAL_TITLE_KEYS[state.tier]
    local localized = localizeText(tierKey)
    if localized then return localized end

    local rawName = tostring(state.itemName or "")
    if rawName ~= "" and not string.find(rawName, "SurvivalJournalZ%.", 1, true) then
        return rawName
    end

    return getText("UI_SurvivalJournalZ_Title")
end

local function getIntegrityText(state)
    if not state then return "" end
    return getText("UI_SurvivalJournalZ_Integrity") .. ": " .. tostring(state.integrity) .. "%"
end

local function styleButton(button)
    button.backgroundColor = { r = RED.r, g = RED.g, b = RED.b, a = RED.a }
    button.backgroundColorMouseOver = { r = RED_HOVER.r, g = RED_HOVER.g, b = RED_HOVER.b, a = RED_HOVER.a }
    button.borderColor = { r = 0.62, g = 0.18, b = 0.18, a = 0.8 }
    button.textColor = { r = 0.95, g = 0.95, b = 0.95, a = 1 }
end

local function setButtonEnabled(button, enabled)
    button.enable = enabled == true
    if button.enable then
        button.backgroundColor = { r = RED.r, g = RED.g, b = RED.b, a = RED.a }
    else
        button.backgroundColor = { r = DISABLED.r, g = DISABLED.g, b = DISABLED.b, a = DISABLED.a }
    end
end

local function addIcon(button, texturePath)
    local texture = getTexture(texturePath)
    if texture then
        button:setImage(texture)
        button:forceImageSize(16, 16)
    end
end

local getSkillBreakdown = SJZ.UIText.skillBreakdown
local labelled = SJZ.UIText.labelled

local function buildSkillTooltip(state, row)
    local info = getSkillBreakdown(state, row)
    local lines = {}
    local function add(text) lines[#lines + 1] = text end
    local function addWrapped(text)
        for _, line in ipairs(wrapText(UIFont.Small, text, SKILL_TOOLTIP_W)) do add(line) end
    end

    add(tostring(row.name))
    add(labelled("UI_SurvivalJournalZ_Tip_Saved", formatNumber(info.saved)))
    local recoverText = formatNumber(info.recover)
    if info.covered == 0 then recoverText = recoverText .. " (" .. tostring(info.percent) .. "%)" end
    add(labelled("UI_SurvivalJournalZ_Tip_YouRecover", recoverText))
    if info.covered > 0 then
        add(labelled("UI_SurvivalJournalZ_Tip_AlreadyCovered", formatNumber(info.covered)))
    end
    if info.lost > 0 then
        add(labelled("UI_SurvivalJournalZ_Tip_LeftOut", formatNumber(info.lost)))
    end

    add(" ")
    add(labelled("UI_SurvivalJournalZ_Tip_WriterBonus", "x" .. tostring(row.recordMultiplier)))
    add(labelled("UI_SurvivalJournalZ_Tip_YourBonus", "x" .. tostring(row.currentMultiplier)))

    if info.bonusLoss > 0 then
        add(" ")
        add(labelled("UI_SurvivalJournalZ_Tip_LostByBonus", formatNumber(info.bonusLoss)))
        addWrapped(getText("UI_SurvivalJournalZ_Tip_BonusWarning"))
    end
    if info.journalLoss > 0 then
        add(" ")
        add(labelled("UI_SurvivalJournalZ_Tip_LostByJournal", formatNumber(info.journalLoss)))
        addWrapped(labelled("UI_SurvivalJournalZ_Tip_JournalWarning", tostring(info.journalPercent) .. "%"))
    end
    if info.lost == 0 then
        add(" ")
        add(getText("UI_SurvivalJournalZ_Tip_NothingLost"))
    end

    return table.concat(lines, "\n")
end

local function getSkillStatusKey(window, row)
    local state = window and window.state or nil
    if row and (tonumber(row.currentXP) or 0) > ((tonumber(row.recordedActual) or 0) + 0.05) then
        return "UI_SurvivalJournalZ_StatusUpdate"
    end
    if state and state.claimed then return "UI_SurvivalJournalZ_StatusRecovered" end
    return "UI_SurvivalJournalZ_StatusSaved"
end

local function getSkillStatusColor(window, row)
    local key = getSkillStatusKey(window, row)
    if key == "UI_SurvivalJournalZ_StatusRecovered" then
        return { 0.90, 0.36, 0.36 }
    elseif key == "UI_SurvivalJournalZ_StatusUpdate" then
        return { 0.92, 0.80, 0.36 }
    end
    return { 0.35, 0.90, 0.42 }
end

local function getSkillStatusSummaryText(window, row)
    local key = getSkillStatusKey(window, row)
    if key == "UI_SurvivalJournalZ_StatusUpdate" then
        return getText("UI_SurvivalJournalZ_StatusUpdateDetail")
    end
    return getText(key)
end

local function getSkillColumnWidths(totalWidth)
    totalWidth = math.max(0, math.floor(tonumber(totalWidth) or 0))
    local nameW = math.floor(totalWidth * 0.34)
    local levelW = math.floor(totalWidth * 0.08)
    local currentW = math.floor(totalWidth * 0.15)
    local savedW = math.floor(totalWidth * 0.15)
    local recoverW = math.floor(totalWidth * 0.14)
    local used = nameW + levelW + currentW + savedW + recoverW
    local stateW = math.max(0, totalWidth - used)
    return nameW, levelW, currentW, savedW, recoverW, stateW
end

function SJZJournalWindow:createChildren()
    ISPanelJoypad.createChildren(self)

    self.minimizeButton = ISButton:new(0, 8, 26, 26, "", self, SJZJournalWindow.onMinimize)
    self.minimizeButton:initialise()
    self.minimizeButton.borderColor.a = 0
    addIcon(self.minimizeButton, "media/ui/SurvivalJournalZ/minimize.png")
    self.minimizeButton:setTooltip(getText("UI_SurvivalJournalZ_MinimizeHint"))
    self:addChild(self.minimizeButton)

    self.closeButton = ISButton:new(0, 8, 26, 26, "", self, SJZJournalWindow.onClose)
    self.closeButton:initialise()
    self.closeButton.borderColor.a = 0
    addIcon(self.closeButton, "media/ui/SurvivalJournalZ/close.png")
    self:addChild(self.closeButton)

    self.tabs = {}
    local tabNames = {
        { id = "overview", text = getText("UI_SurvivalJournalZ_Overview") },
        { id = "skills", text = getText("UI_SurvivalJournalZ_Skills") },
        { id = "recipes", text = getText("UI_SurvivalJournalZ_Recipes") },
        { id = "help", text = getText("UI_SurvivalJournalZ_Help") },
    }
    for _, tab in ipairs(tabNames) do
        local button = ISButton:new(0, TITLE_H + 6, 130, TAB_H, tab.text, self, SJZJournalWindow.onTab)
        button:initialise()
        button.internal = tab.id
        styleButton(button)
        self:addChild(button)
        table.insert(self.tabs, button)
    end

    self.searchIcon = ISButton:new(MARGIN, TITLE_H + TAB_H + 14, 28, 26, "", self, SJZJournalWindow.onSearch)
    self.searchIcon:initialise()
    styleButton(self.searchIcon)
    addIcon(self.searchIcon, "media/ui/SurvivalJournalZ/search.png")
    self:addChild(self.searchIcon)

    self.searchEntry = ISTextEntryBox:new("", MARGIN + 32, TITLE_H + TAB_H + 14, 230, 26)
    self.searchEntry:initialise()
    self.searchEntry:instantiate()
    self.searchEntry.backgroundColor = { r = 0.04, g = 0.04, b = 0.04, a = 0.9 }
    self.searchEntry.borderColor = { r = 0.3, g = 0.3, b = 0.3, a = 0.8 }
    self.searchEntry.onTextChange = function() self:populateSkills() end
    self:addChild(self.searchEntry)

    self.categoryFilter = ISComboBox:new(0, TITLE_H + TAB_H + 14, 170, 26, self, SJZJournalWindow.onFilterChanged)
    self.categoryFilter:initialise()
    self.categoryFilter:addOptionWithData(getText("UI_SurvivalJournalZ_FilterAll"), "All")
    for _, category in ipairs({ "Combat", "Firearm", "Crafting", "Survivalist", "Agility", "Passive", "Other" }) do
        self.categoryFilter:addOptionWithData(getText("UI_SurvivalJournalZ_Category_" .. category), category)
    end
    self:addChild(self.categoryFilter)

    self.skillsList = ISScrollingListBox:new(MARGIN, TITLE_H + TAB_H + 126, self.width - MARGIN * 2, 300)
    self.skillsList:initialise()
    self.skillsList:instantiate()
    self.skillsList.itemheight = SKILL_ROW_H
    self.skillsList.backgroundColor = { r = 0.03, g = 0.03, b = 0.03, a = 0.74 }
    self.skillsList.borderColor = { r = 0.26, g = 0.26, b = 0.26, a = 0.7 }
    self.skillsList.doDrawItem = SJZJournalWindow.drawSkillItem
    self:addChild(self.skillsList)

    self.recipesList = ISScrollingListBox:new(MARGIN, TITLE_H + TAB_H + 28, self.width - MARGIN * 2, 300)
    self.recipesList:initialise()
    self.recipesList:instantiate()
    self.recipesList.itemheight = 30
    self.recipesList.backgroundColor = { r = 0.03, g = 0.03, b = 0.03, a = 0.74 }
    self.recipesList.borderColor = { r = 0.26, g = 0.26, b = 0.26, a = 0.7 }
    self.recipesList.doDrawItem = SJZJournalWindow.drawRecipeItem
    self:addChild(self.recipesList)

    self.recordButton = ISButton:new(MARGIN, self.height - BUTTON_H - MARGIN, 130, BUTTON_H, getText("UI_SurvivalJournalZ_RecordAll"), self, SJZJournalWindow.onRecord)
    self.recordButton:initialise(); styleButton(self.recordButton); self:addChild(self.recordButton)

    self.recoverButton = ISButton:new(0, self.height - BUTTON_H - MARGIN, 130, BUTTON_H, getText("UI_SurvivalJournalZ_RecoverAll"), self, SJZJournalWindow.onRecover)
    self.recoverButton:initialise(); styleButton(self.recoverButton); self:addChild(self.recoverButton)

    self.refreshButton = ISButton:new(0, self.height - BUTTON_H - MARGIN, 100, BUTTON_H, getText("UI_SurvivalJournalZ_Refresh"), self, SJZJournalWindow.onRefresh)
    self.refreshButton:initialise(); styleButton(self.refreshButton); self:addChild(self.refreshButton)

    self.footerCloseButton = ISButton:new(0, self.height - BUTTON_H - MARGIN, 90, BUTTON_H, getText("UI_SurvivalJournalZ_Close"), self, SJZJournalWindow.onClose)
    self.footerCloseButton:initialise(); styleButton(self.footerCloseButton); self:addChild(self.footerCloseButton)

    local resizeSize = 14
    self.resizeWidget = ISResizeWidget:new(self.width - resizeSize, self.height - resizeSize, resizeSize, resizeSize, self)
    self.resizeWidget:initialise()
    self.resizeWidget.resizeFunction = SJZJournalWindow.onResize
    self:addChild(self.resizeWidget)

    self.joypadButtonsY = {}
    self:insertNewLineOfButtons(self.tabs[1], self.tabs[2], self.tabs[3], self.tabs[4])
    self:insertNewLineOfButtons(self.searchEntry, self.categoryFilter)
    self:insertNewLineOfButtons(self.skillsList, self.recipesList)
    self:insertNewLineOfButtons(self.recordButton, self.recoverButton, self.refreshButton, self.footerCloseButton)
    self.joypadIndexY = 1
    self.joypadIndex = 1
    self.joypadButtons = self.joypadButtonsY[1]

    self:updateLayout(true)
    self:setActiveTab("overview")
end

function SJZJournalWindow.onResize(target, width, height)
    target:setWidth(math.max(target.minimumWidth or MIN_WINDOW_W, width))
    target:setHeight(math.max(target.minimumHeight or MIN_WINDOW_H, height))
    if not target.minimized then
        target.expandedWidth = target.width
        target.expandedHeight = target.height
    end
    target:updateLayout(true)
end

function SJZJournalWindow:setResizable(resizable)
    self.resizable = resizable == true
    if self.resizeWidget then
        self.resizeWidget:setVisible(self.resizable)
    end
end

function SJZJournalWindow:updateLayout(force)
    if not force and self.lastLayoutWidth == self.width and self.lastLayoutHeight == self.height then return end
    self.lastLayoutWidth = self.width
    self.lastLayoutHeight = self.height
    local buttonY = math.floor((TITLE_H - self.minimizeButton.height) / 2)
    self.minimizeButton:setY(buttonY)
    self.closeButton:setY(buttonY)
    self.minimizeButton:setX(self.width - 60)
    self.closeButton:setX(self.width - 30)

    local tabCount = math.max(1, #self.tabs)
    local tabWidth = math.floor((self.width - MARGIN * 2) / tabCount)
    for i, button in ipairs(self.tabs) do
        button:setX(MARGIN + (i - 1) * tabWidth)
        button:setWidth(i == tabCount and self.width - MARGIN - button.x or tabWidth)
    end

    self.categoryFilter:setX(self.width - MARGIN - self.categoryFilter.width)
    self.searchEntry:setWidth(math.max(150, self.categoryFilter.x - self.searchEntry.x - 10))

    self.skillsSummaryY = self.searchEntry.y + self.searchEntry.height + 10
    self.skillsHeaderY = self.skillsSummaryY + SKILLS_SUMMARY_H + 10
    self.skillsList:setY(self.skillsHeaderY + 22)

    local footerY = self.height - BUTTON_H - MARGIN
    self.recordButton:setY(footerY)
    self.recoverButton:setY(footerY)
    self.refreshButton:setY(footerY)
    self.footerCloseButton:setY(footerY)
    self.recoverButton:setX(self.recordButton:getRight() + 8)
    self.footerCloseButton:setX(self.width - MARGIN - self.footerCloseButton.width)
    self.refreshButton:setX(self.footerCloseButton.x - 8 - self.refreshButton.width)

    local listBottom = footerY - 30
    self.skillsList:setWidth(self.width - MARGIN * 2)
    self.skillsList:setHeight(math.max(120, listBottom - self.skillsList.y))
    self.recipesList:setWidth(self.width - MARGIN * 2)
    self.recipesList:setHeight(math.max(120, listBottom - self.recipesList.y))
end

function SJZJournalWindow:setActiveTab(tabId)
    self.activeTab = tabId
    for _, button in ipairs(self.tabs) do
        local active = button.internal == tabId
        button.backgroundColor = active and { r = 0.68, g = 0.08, b = 0.08, a = 0.98 } or { r = RED.r, g = RED.g, b = RED.b, a = RED.a }
    end
    local skills = tabId == "skills"
    self.searchIcon:setVisible(skills)
    self.searchEntry:setVisible(skills)
    self.categoryFilter:setVisible(skills)
    self.skillsList:setVisible(skills)
    self.recipesList:setVisible(tabId == "recipes")
end

function SJZJournalWindow:onTab(button)
    self:setActiveTab(button.internal)
end

function SJZJournalWindow:onSearch()
    self:populateSkills()
end

function SJZJournalWindow:onFilterChanged()
    self:populateSkills()
end

function SJZJournalWindow:getSelectedSkillRow()
    if not self.skillsList or not self.skillsList.items then return nil end
    local selected = tonumber(self.skillsList.selected) or 0
    local entry = selected > 0 and self.skillsList.items[selected] or nil
    if entry and entry.item then return entry.item end
    local first = self.skillsList.items[1]
    return first and first.item or nil
end

function SJZJournalWindow:populateSkills()
    if not self.skillsList then return end
    local previousId = nil
    local selected = tonumber(self.skillsList.selected) or 0
    local previousEntry = selected > 0 and self.skillsList.items and self.skillsList.items[selected] or nil
    if previousEntry and previousEntry.item then previousId = previousEntry.item.id end
    self.skillsList:clear()
    local state = self.state
    if not state or not state.skills then return end
    local search = string.lower(self.searchEntry and self.searchEntry:getText() or "")
    local filter = self.categoryFilter and self.categoryFilter:getOptionData(self.categoryFilter.selected) or "All"
    local selectedIndex = nil
    for _, row in ipairs(state.skills) do
        local localPerk = SJZ.getPerkById(row.id)
        if localPerk then row.name = tostring(localPerk:getName()) end
        if (search == "" or string.find(string.lower(row.name), search, 1, true)) and (filter == "All" or row.category == filter) then
            row.journalStatusKey = getSkillStatusKey(self, row)
            row.journalStatus = getText(row.journalStatusKey)
            self.skillsList:addItem(row.name, row, buildSkillTooltip(state, row))
            local addedIndex = #self.skillsList.items
            if row.id == previousId then selectedIndex = addedIndex end
        end
    end
    if #self.skillsList.items > 0 then
        self.skillsList.selected = selectedIndex or 1
    else
        self.skillsList.selected = 0
    end
end

function SJZJournalWindow:populateRecipes()
    self.recipesList:clear()
    if not self.state or not self.state.recipes then return end
    for _, row in ipairs(self.state.recipes) do
        if getRecipeDisplayName then
            local localName = getRecipeDisplayName(row.id)
            if localName and localName ~= "" then row.name = tostring(localName) end
        end
        self.recipesList:addItem(row.name, row, row.id)
    end
end

function SJZJournalWindow.drawSkillItem(list, y, item, alt)
    local row = item.item
    local width = list:getWidth() - 16
    local nameW, levelW, currentW, savedW, recoverW, stateW = getSkillColumnWidths(width - 8)
    local window = list.parent
    local selected = list.selected == item.itemindex
    if selected then
        list:drawRect(0, y, width, item.height, 0.35, 0.55, 0.06, 0.06)
    elseif alt then
        list:drawRect(0, y, width, item.height, 0.26, 0.09, 0.09, 0.09)
    end
    list:drawRectBorder(0, y, width, item.height, 0.22, 0.32, 0.32, 0.32)

    local x = 7
    local textY = y + math.max(7, math.floor((item.height - getTextManager():getFontHeight(UIFont.Small)) / 2) - 1)
    local color = row.eligible == false and 0.45 or 0.88
    local statusColor = getSkillStatusColor(window, row)
    list:drawText(fitText(UIFont.Small, row.name, nameW - 10), x, textY, color, color, color, 1, UIFont.Small); x = x + nameW
    list:drawText(fitText(UIFont.Small, tostring(row.currentLevel), levelW - 8), x, textY, 0.85, 0.85, 0.85, 1, UIFont.Small); x = x + levelW
    list:drawText(fitText(UIFont.Small, formatNumber(row.currentXP), currentW - 8), x, textY, 0.78, 0.78, 0.78, 1, UIFont.Small); x = x + currentW
    list:drawText(fitText(UIFont.Small, formatNumber(row.recordedActual), savedW - 8), x, textY, 0.82, 0.82, 0.82, 1, UIFont.Small); x = x + savedW
    local recoverColor = row.recoverableXP > 0 and { 0.30, 0.85, 0.38 } or { 0.65, 0.25, 0.25 }
    list:drawText(fitText(UIFont.Small, formatNumber(row.recoverableXP), recoverW - 8), x, textY, recoverColor[1], recoverColor[2], recoverColor[3], 1, UIFont.Small); x = x + recoverW
    list:drawText(fitText(UIFont.Small, row.journalStatus or getText(getSkillStatusKey(window, row)), stateW - 8), x, textY, statusColor[1], statusColor[2], statusColor[3], 1, UIFont.Small)
    if getSkillBreakdown(window and window.state, row).lost > 0 then
        list:drawRect(1, y + 1, 3, item.height - 2, 0.9, 0.75, 0.05, 0.05)
    end
    return y + item.height
end

function SJZJournalWindow.drawRecipeItem(list, y, item, alt)
    local row = item.item
    local width = list:getWidth() - 16
    if alt then list:drawRect(0, y, width, item.height, 0.24, 0.09, 0.09, 0.09) end
    list:drawRectBorder(0, y, width, item.height, 0.22, 0.32, 0.32, 0.32)
    local color = row.known and 0.42 or 0.86
    list:drawText(shortText(row.name, 52), 8, y + 7, color, color, color, 1, UIFont.Small)
    local x = width * 0.62
    list:drawText(row.recorded and getText("UI_SurvivalJournalZ_Yes") or getText("UI_SurvivalJournalZ_No"), x, y + 7, 0.75, 0.75, 0.75, 1, UIFont.Small)
    x = width * 0.76
    list:drawText(row.known and getText("UI_SurvivalJournalZ_Yes") or getText("UI_SurvivalJournalZ_No"), x, y + 7, color, color, color, 1, UIFont.Small)
    x = width * 0.89
    local r, g, b = 0.65, 0.25, 0.25
    if row.recoverable then r, g, b = 0.30, 0.85, 0.38 end
    list:drawText(row.recoverable and getText("UI_SurvivalJournalZ_Yes") or getText("UI_SurvivalJournalZ_No"), x, y + 7, r, g, b, 1, UIFont.Small)
    return y + item.height
end

function SJZJournalWindow:applyState(state)
    if not state.valid then
        setButtonEnabled(self.recordButton, false)
        setButtonEnabled(self.recoverButton, false)
        self:setStatus(SJZ.Client.getErrorText(state.reason, state.duplicateOwner), true)
        return
    end
    if state.itemId ~= self.itemId then return end
    self.state = state
    self:populateSkills()
    self:populateRecipes()
    setButtonEnabled(self.recordButton, state.canRecord)
    setButtonEnabled(self.recoverButton, state.canRecover)
    self:setStatus("", false)
end

function SJZJournalWindow:restoreButtonState()
    if not self.state then return end
    setButtonEnabled(self.recordButton, self.state.canRecord)
    setButtonEnabled(self.recoverButton, self.state.canRecover)
end

function SJZJournalWindow:setStatus(text, isError)
    self.statusText = tostring(text or "")
    self.statusError = isError == true
end

function SJZJournalWindow:onRecord()
    if self.state and self.state.canRecord then
        setButtonEnabled(self.recordButton, false)
        self:setStatus(getText("UI_SurvivalJournalZ_Writing"), false)
        SJZ.Client.beginRecord(self.itemId)
    end
end

function SJZJournalWindow:onRecover()
    if not self.state or not self.state.canRecover then return end
    local state = self.state
    local lines = {
        getText("UI_SurvivalJournalZ_ConfirmRecovery"),
        "",
        getText("UI_SurvivalJournalZ_EstimatedXP") .. ": " .. formatNumber(state.recoverableXP),
        getText("UI_SurvivalJournalZ_Skills") .. ": " .. tostring(state.recoverableSkillCount),
        getText("UI_SurvivalJournalZ_Recipes") .. ": " .. tostring(state.recoverableRecipeCount),
        getText("UI_SurvivalJournalZ_WearPenalty") .. ": " .. tostring(state.wearPenalty) .. "%",
        getText("UI_SurvivalJournalZ_UseConsumed") .. ": " .. ((tonumber(state.maxUses) or 0) == 0 and getText("UI_SurvivalJournalZ_Unlimited") or "1"),
        getText("UI_SurvivalJournalZ_WillDestroy") .. ": " .. (state.willDestroy and getText("UI_SurvivalJournalZ_Yes") or getText("UI_SurvivalJournalZ_No")),
    }
    local modal = ISModalDialog:new(0, 0, 440, 300, table.concat(lines, "\n"), true, self, SJZJournalWindow.onConfirmRecover, self.playerNum)
    modal:initialise()
    modal:addToUIManager()
    if self.joyfocus then
        modal.prevFocus = self
        setJoypadFocus(self.playerNum, modal)
    end
end

function SJZJournalWindow.onConfirmRecover(target, button)
    if button.internal == "YES" then
        setButtonEnabled(target.recoverButton, false)
        target:setStatus(getText("UI_SurvivalJournalZ_ReadingPrevious"), false)
        SJZ.Client.beginRecover(target.itemId)
    end
end

function SJZJournalWindow:onRefresh()
    SJZ.Client.requestState(self.itemId)
end

function SJZJournalWindow:onClose()
    self:close()
end

function SJZJournalWindow:onMinimize()
    -- Clicking the button while the window is only expanded by hover pins it
    -- open instead of immediately minimizing it again.
    if self.hoverExpanded and not self.minimized then
        self.hoverExpanded = false
        self.autoMinimized = false
        addIcon(self.minimizeButton, "media/ui/SurvivalJournalZ/minimize.png")
        self.minimizeButton:setTooltip(getText("UI_SurvivalJournalZ_MinimizeHint"))
        self:saveGeometry()
        return
    end
    self.hoverExpanded = false
    if self.minimized then
        self.minimized = false
        self.minimumWidth = MIN_WINDOW_W
        self.minimumHeight = MIN_WINDOW_H
        self:setHeight(math.max(MIN_WINDOW_H, self.expandedHeight or DEFAULT_WINDOW_H))
        self:setWidth(math.max(MIN_WINDOW_W, self.expandedWidth or DEFAULT_WINDOW_W))
        self:setResizable(true)
        addIcon(self.minimizeButton, "media/ui/SurvivalJournalZ/minimize.png")
        self.minimizeButton:setTooltip(getText("UI_SurvivalJournalZ_MinimizeHint"))
        for _, control in ipairs(self.fullControls) do control:setVisible(true) end
        self:setActiveTab(self.activeTab or "overview")
    else
        self.minimized = true
        self.expandedHeight = self.height
        self.expandedWidth = self.width
        self.minimumWidth = 420
        self.minimumHeight = TITLE_H
        self:setResizable(false)
        for _, control in ipairs(self.fullControls) do control:setVisible(false) end
        local compactWidth = math.min(math.max(self.expandedWidth or DEFAULT_WINDOW_W, 520), math.max(420, getCore():getScreenWidth() - 20))
        self:setWidth(compactWidth)
        self:setHeight(TITLE_H)
        addIcon(self.minimizeButton, "media/ui/SurvivalJournalZ/restore.png")
        self.minimizeButton:setTooltip(getText("UI_SurvivalJournalZ_RestoreHint"))
    end
    self:saveGeometry()
end

function SJZJournalWindow:saveGeometry()
    local player = self.character
    if not player then return end
    local data = player:getModData()
    data.SurvivalJournalZ_UI = {
        x = self.x, y = self.y,
        width = self.minimized and (self.expandedWidth or DEFAULT_WINDOW_W) or self.width,
        height = self.minimized and (self.expandedHeight or DEFAULT_WINDOW_H) or self.height,
        minimized = self.minimized == true,
    }
end

function SJZJournalWindow:close()
    self:saveGeometry()
    self:setVisible(false)
    self:removeFromUIManager()
    if JoypadState and JoypadState.players[self.playerNum + 1] then
        setJoypadFocus(self.playerNum, self.prevFocus)
    end
    if UI.instance == self then UI.instance = nil end
end

function SJZJournalWindow:onMouseDown(x, y)
    if y <= TITLE_H then
        self.moving = true
        self:bringToTop()
        return true
    end
    return ISPanelJoypad.onMouseDown(self, x, y)
end

function SJZJournalWindow:onMouseMove(dx, dy)
    if self.minimized and not self.moving then
        self:onMinimize()
        self.hoverExpanded = true
        addIcon(self.minimizeButton, "media/ui/SurvivalJournalZ/restore.png")
        self.minimizeButton:setTooltip(getText("UI_SurvivalJournalZ_PinOpenHint"))
        return true
    end
    if self.moving then
        self:setX(self.x + dx)
        self:setY(self.y + dy)
        return true
    end
    return ISPanelJoypad.onMouseMove(self, dx, dy)
end

function SJZJournalWindow:onMouseUp(x, y)
    self.moving = false
    self:saveGeometry()
    return ISPanelJoypad.onMouseUp(self, x, y)
end

function SJZJournalWindow:onMouseUpOutside(x, y)
    self.moving = false
    self:saveGeometry()
end

function SJZJournalWindow:prerender()
    if self.hoverExpanded and not self.minimized and not self.moving then
        local mouseX, mouseY = getMouseX(), getMouseY()
        local left = self.getAbsoluteX and self:getAbsoluteX() or self.x
        local top = self.getAbsoluteY and self:getAbsoluteY() or self.y
        if mouseX < left or mouseX >= left + self.width or mouseY < top or mouseY >= top + self.height then
            self.hoverExpanded = false
            self:onMinimize()
        end
    end
    self:updateLayout(false)
    ISPanelJoypad.prerender(self)
    self:drawRect(0, 0, self.width, self.height, 0.88, 0.02, 0.02, 0.02)
    self:drawRectBorder(0, 0, self.width, self.height, 0.78, 0.26, 0.26, 0.26)
    self:drawRect(0, 0, self.width, TITLE_H, 0.96, 0.015, 0.015, 0.015)
    self:drawRect(0, TITLE_H - 2, self.width, 2, 0.9, 0.48, 0.04, 0.04)

    local state = self.state
    local title = resolveJournalTitle(state)
    local actionTitle = self.minimized and self.activeActionKind and self.statusText ~= "" and self.statusText or nil
    if actionTitle then title = actionTitle end
    if state then
        local integrity = getIntegrityText(state)
        local integrityRight = self.width - 72
        local integrityWidth = measureText(UIFont.Small, integrity)
        local titleWidth = math.max(120, integrityRight - integrityWidth - 20)
        local clippedTitle = fitText(UIFont.Medium, title, titleWidth)
        self:drawText(clippedTitle, 12, 8, actionTitle and 0.35 or 0.95, actionTitle and 0.90 or 0.95, actionTitle and 0.42 or 0.95, 1, UIFont.Medium)
        self:drawTextRight(integrity, integrityRight, 14, state.integrity < 50 and 0.9 or 0.75, state.integrity < 50 and 0.18 or 0.75, state.integrity < 50 and 0.18 or 0.75, 1, UIFont.Small)
    else
        self:drawText(title, 12, 8, 0.95, 0.95, 0.95, 1, UIFont.Medium)
    end
end

local function drawPair(window, label, value, labelX, valueRight, y, valueColor)
    window:drawText(label, labelX, y, 0.62, 0.62, 0.62, 1, UIFont.Small)
    local color = valueColor or { 0.92, 0.92, 0.92 }
    window:drawTextRight(tostring(value), valueRight, y, color[1], color[2], color[3], 1, UIFont.Small)
end

function SJZJournalWindow:render()
    ISPanelJoypad.render(self)
    if self.minimized then return end
    local state = self.state
    if self.activeTab == "overview" then
        local panelX = MARGIN
        local panelY = TITLE_H + TAB_H + 18
        local panelW = self.width - MARGIN * 2
        local panelH = self.height - TITLE_H - TAB_H - BUTTON_H - 60
        self:drawRect(panelX, panelY, panelW, panelH, 0.72, 0.055, 0.055, 0.055)
        self:drawRectBorder(panelX, panelY, panelW, panelH, 0.55, 0.22, 0.22, 0.22)
        if state then
            local innerX = panelX + 14
            local innerY = panelY + 14
            local innerW = panelW - 28
            local topH = 208
            local bottomGap = 12
            local gutter = 12
            local columnW = math.floor((innerW - gutter) / 2)
            local leftX = innerX
            local rightX = innerX + columnW + gutter
            local bottomY = innerY + topH + bottomGap
            local bottomH = panelH - (bottomY - panelY) - 14

            self:drawRect(leftX, innerY, columnW, topH, 0.56, 0.04, 0.04, 0.04)
            self:drawRectBorder(leftX, innerY, columnW, topH, 0.45, 0.22, 0.22, 0.22)
            self:drawRect(rightX, innerY, columnW, topH, 0.56, 0.04, 0.04, 0.04)
            self:drawRectBorder(rightX, innerY, columnW, topH, 0.45, 0.22, 0.22, 0.22)
            self:drawRect(innerX, bottomY, innerW, bottomH, 0.56, 0.04, 0.04, 0.04)
            self:drawRectBorder(innerX, bottomY, innerW, bottomH, 0.45, 0.22, 0.22, 0.22)

            local titleColor = { 0.90, 0.90, 0.90 }
            self:drawText(getText("UI_SurvivalJournalZ_SectionJournal"), leftX + 10, innerY + 8, titleColor[1], titleColor[2], titleColor[3], 1, UIFont.Medium)
            self:drawText(getText("UI_SurvivalJournalZ_SectionCharacter"), rightX + 10, innerY + 8, titleColor[1], titleColor[2], titleColor[3], 1, UIFont.Medium)
            self:drawText(getText("UI_SurvivalJournalZ_SectionTraits"), innerX + 10, bottomY + 8, titleColor[1], titleColor[2], titleColor[3], 1, UIFont.Medium)

            local leftLabelX = leftX + 10
            local leftValueRight = leftX + columnW - 10
            local rightLabelX = rightX + 10
            local rightValueRight = rightX + columnW - 10
            local rowY = innerY + 34
            local gap = 26

            drawPair(self, getText("UI_SurvivalJournalZ_Owner"), fitText(UIFont.Small, state.owner ~= "" and state.owner or getText("UI_SurvivalJournalZ_Unassigned"), 150), leftLabelX, leftValueRight, rowY)
            drawPair(self, getText("UI_SurvivalJournalZ_TierRecovery"), tostring(state.tierPercent) .. "%", leftLabelX, leftValueRight, rowY + gap)
            drawPair(self, getText("UI_SurvivalJournalZ_WearPenalty"), tostring(state.wearPenalty) .. "%", leftLabelX, leftValueRight, rowY + gap * 2, state.wearPenalty > 0 and { 0.9, 0.25, 0.25 } or nil)
            drawPair(self, getText("UI_SurvivalJournalZ_NextRecovery"), tostring(state.effectivePercent) .. "%", leftLabelX, leftValueRight, rowY + gap * 3, { 0.35, 0.9, 0.42 })
            drawPair(self, getText("UI_SurvivalJournalZ_TotalXPLoss"), tostring(state.totalLossPercent) .. "%", leftLabelX, leftValueRight, rowY + gap * 4, state.totalLossPercent > 0 and { 0.9, 0.25, 0.25 } or { 0.35, 0.9, 0.42 })
            local usesText = (tonumber(state.maxUses) or 0) == 0 and getText("UI_SurvivalJournalZ_Unlimited")
                or (tostring(state.uses) .. " / " .. tostring(state.maxUses))
            drawPair(self, getText("UI_SurvivalJournalZ_Uses"), usesText, leftLabelX, leftValueRight, rowY + gap * 5)

            local recordedDate = state.lastRecordedText and state.lastRecordedText ~= "" and state.lastRecordedText
                or (state.lastRecordedAt > 0 and string.format(getText("UI_SurvivalJournalZ_DayFormat"), state.lastRecordedAt / 24) or getText("UI_SurvivalJournalZ_Never"))
            drawPair(self, getText("UI_SurvivalJournalZ_CharacterName"), fitText(UIFont.Small, state.characterName or "", 145), rightLabelX, rightValueRight, rowY)
            drawPair(self, getText("UI_SurvivalJournalZ_HoursSurvived"), formatHoursSurvived(state.survivedHours), rightLabelX, rightValueRight, rowY + gap)
            drawPair(self, getText("UI_SurvivalJournalZ_ZombieKills"), tostring(state.zombieKills or 0), rightLabelX, rightValueRight, rowY + gap * 2)
            drawPair(self, getText("UI_SurvivalJournalZ_JournalIntegrity"), tostring(state.integrity) .. "%", rightLabelX, rightValueRight, rowY + gap * 3)
            drawPair(self, getText("UI_SurvivalJournalZ_RecordedSkills"), state.recordedSkillCount, rightLabelX, rightValueRight, rowY + gap * 4)
            drawPair(self, getText("UI_SurvivalJournalZ_RecordedRecipes"), state.recordedRecipeCount, rightLabelX, rightValueRight, rowY + gap * 5)
            drawPair(self, getText("UI_SurvivalJournalZ_LastRecordedDate"), fitText(UIFont.Small, recordedDate, 150), rightLabelX, rightValueRight, rowY + gap * 6)

            local traits = state.traits and #state.traits > 0 and table.concat(state.traits, ", ") or getText("UI_SurvivalJournalZ_NoTraits")
            drawWrappedText(self, UIFont.Small, traits, innerX + 10, bottomY + 32, innerW - 20, { 0.82, 0.82, 0.82 }, 16)
        else
            self:drawTextCentre(getText("UI_SurvivalJournalZ_Loading"), self.width / 2, self.height / 2, 0.75, 0.75, 0.75, 1, UIFont.Medium)
        end
    elseif self.activeTab == "skills" then
        local summaryX = self.skillsList.x
        local summaryY = self.skillsSummaryY or (self.searchEntry.y + self.searchEntry.height + 8)
        local summaryW = self.skillsList.width
        local row = self:getSelectedSkillRow()
        self:drawRect(summaryX, summaryY, summaryW, SKILLS_SUMMARY_H, 0.74, 0.05, 0.05, 0.05)
        self:drawRectBorder(summaryX, summaryY, summaryW, SKILLS_SUMMARY_H, 0.48, 0.24, 0.24, 0.24)

        if row then
            local statusColor = getSkillStatusColor(self, row)
            local primary = row.name .. ": " .. getSkillStatusSummaryText(self, row)
            local secondary = labelled("UI_SurvivalJournalZ_Tip_Saved", formatNumber(row.recordedActual))
                .. "  |  " .. labelled("UI_SurvivalJournalZ_Tip_YouRecover", formatNumber(row.recoverableXP))
                .. "  |  " .. labelled("UI_SurvivalJournalZ_Tip_WriterBonus", "x" .. tostring(row.recordMultiplier))
                .. "  |  " .. labelled("UI_SurvivalJournalZ_Tip_YourBonus", "x" .. tostring(row.currentMultiplier))
            self:drawText(fitText(UIFont.Small, primary, summaryW - 16), summaryX + 8, summaryY + 5, statusColor[1], statusColor[2], statusColor[3], 1, UIFont.Small)
            self:drawText(fitText(UIFont.Small, secondary, summaryW - 16), summaryX + 8, summaryY + 22, 0.72, 0.72, 0.72, 1, UIFont.Small)
        elseif state and state.alreadyKnown then
            self:drawText(getText("UI_SurvivalJournalZ_StatusRecovered"), summaryX + 8, summaryY + 13, 0.90, 0.36, 0.36, 1, UIFont.Small)
        else
            self:drawText(getText("UI_SurvivalJournalZ_SkillsHint"), summaryX + 8, summaryY + 13, 0.72, 0.72, 0.72, 1, UIFont.Small)
        end

        local y = (self.skillsHeaderY or (self.skillsList.y - 18))
        local width = self.skillsList.width - 16
        local nameW, levelW, currentW, savedW, recoverW, stateW = getSkillColumnWidths(width - 8)
        local x = self.skillsList.x + 7
        self:drawText(fitText(UIFont.Small, getText("UI_SurvivalJournalZ_ColSkill"), nameW - 10), x, y, 0.7, 0.7, 0.7, 1, UIFont.Small); x = x + nameW
        self:drawText(fitText(UIFont.Small, getText("UI_SurvivalJournalZ_ColLevel"), levelW - 8), x, y, 0.7, 0.7, 0.7, 1, UIFont.Small); x = x + levelW
        self:drawText(fitText(UIFont.Small, getText("UI_SurvivalJournalZ_ColCurrentXP"), currentW - 8), x, y, 0.7, 0.7, 0.7, 1, UIFont.Small); x = x + currentW
        self:drawText(fitText(UIFont.Small, getText("UI_SurvivalJournalZ_ColSavedXP"), savedW - 8), x, y, 0.7, 0.7, 0.7, 1, UIFont.Small); x = x + savedW
        self:drawText(fitText(UIFont.Small, getText("UI_SurvivalJournalZ_ColRecover"), recoverW - 8), x, y, 0.7, 0.7, 0.7, 1, UIFont.Small); x = x + recoverW
        self:drawText(fitText(UIFont.Small, getText("UI_SurvivalJournalZ_ColState"), stateW - 8), x, y, 0.7, 0.7, 0.7, 1, UIFont.Small)
    elseif self.activeTab == "recipes" then
        local y = self.recipesList.y - 19
        local width = self.recipesList.width - 16
        self:drawText(getText("UI_SurvivalJournalZ_ColRecipe"), self.recipesList.x + 8, y, 0.7, 0.7, 0.7, 1, UIFont.Small)
        self:drawText(getText("UI_SurvivalJournalZ_ColRecorded"), self.recipesList.x + width * 0.62, y, 0.7, 0.7, 0.7, 1, UIFont.Small)
        self:drawText(getText("UI_SurvivalJournalZ_ColKnown"), self.recipesList.x + width * 0.76, y, 0.7, 0.7, 0.7, 1, UIFont.Small)
        self:drawText(getText("UI_SurvivalJournalZ_ColRecoverable"), self.recipesList.x + width * 0.89, y, 0.7, 0.7, 0.7, 1, UIFont.Small)
    elseif self.activeTab == "help" then
        local panelX = MARGIN
        local panelY = TITLE_H + TAB_H + 18
        local panelW = self.width - MARGIN * 2
        local panelH = self.height - TITLE_H - TAB_H - BUTTON_H - 60
        local textX = panelX + 16
        local textY = panelY + 18
        local textW = panelW - 32
        self:drawRect(panelX, panelY, panelW, panelH, 0.72, 0.055, 0.055, 0.055)
        self:drawRectBorder(panelX, panelY, panelW, panelH, 0.55, 0.22, 0.22, 0.22)

        self:drawText(getText("UI_SurvivalJournalZ_HelpTitle"), textX, textY, 0.94, 0.94, 0.94, 1, UIFont.Medium)
        textY = textY + 28
        textY = textY + drawWrappedText(self, UIFont.Small, getText("UI_SurvivalJournalZ_HelpLine1"), textX, textY, textW, { 0.82, 0.82, 0.82 }, 18)
        textY = textY + 8
        textY = textY + drawWrappedText(self, UIFont.Small, getText("UI_SurvivalJournalZ_HelpLine2"), textX, textY, textW, { 0.82, 0.82, 0.82 }, 18)
        textY = textY + 14
        self:drawText(getText("UI_SurvivalJournalZ_HelpImportant"), textX, textY, 0.95, 0.38, 0.38, 1, UIFont.Medium)
        textY = textY + 24
        textY = textY + drawWrappedText(self, UIFont.Small, getText("UI_SurvivalJournalZ_HelpImportantLine1"), textX, textY, textW, { 0.95, 0.38, 0.38 }, 18)
        textY = textY + 8
        textY = textY + drawWrappedText(self, UIFont.Small, getText("UI_SurvivalJournalZ_HelpImportantLine2"), textX, textY, textW, { 0.95, 0.38, 0.38 }, 18)
        textY = textY + 14
        drawWrappedText(self, UIFont.Small, getText("UI_SurvivalJournalZ_HelpLine3"), textX, textY, textW, { 0.82, 0.82, 0.82 }, 18)
    end

    if self.statusText and self.statusText ~= "" then
        local r, g, b = 0.35, 0.85, 0.42
        if self.statusError then r, g, b = 0.9, 0.22, 0.22 end
        local statusY = self.height - BUTTON_H - MARGIN - 28
        self:drawRect(MARGIN, statusY, self.width - MARGIN * 2, 23, 0.92, 0.08, 0.08, 0.08)
        self:drawRectBorder(MARGIN, statusY, self.width - MARGIN * 2, 23, 0.75, r, g, b)
        self:drawText(self.statusText, MARGIN + 8, statusY + 4, r, g, b, 1, UIFont.Medium)
    end
end

function SJZJournalWindow:onGainJoypadFocus(joypadData)
    ISPanelJoypad.onGainJoypadFocus(self, joypadData)
    local row = self:getMinVisibleRow()
    if row <= 0 then return end
    self.joypadIndexY = row
    self.joypadButtons = self.joypadButtonsY[row]
    local visible = self:getVisibleChildren(row)
    self.joypadIndex = math.min(math.max(self.joypadIndex or 1, 1), #visible)
    local child = visible[self.joypadIndex]
    if child then child:setJoypadFocused(true, joypadData) end
end

function SJZJournalWindow:onJoypadDown(button, joypadData)
    if button == Joypad.BButton then self:close(); return end
    if self.minimized then
        if button == Joypad.AButton then self:onMinimize() end
        return
    end
    ISPanelJoypad.onJoypadDown(self, button, joypadData)
end

function SJZJournalWindow:new(character, item, x, y, width, height)
    local o = ISPanelJoypad.new(self, x, y, width, height)
    o.character = character
    o.playerNum = character:getPlayerNum()
    o.itemId = item:getID()
    o.minimumWidth = MIN_WINDOW_W
    o.minimumHeight = MIN_WINDOW_H
    o.backgroundColor = { r = 0.02, g = 0.02, b = 0.02, a = 0.88 }
    o.borderColor = { r = 0.28, g = 0.28, b = 0.28, a = 0.8 }
    o.moveWithMouse = true
    o.resizable = true
    o.statusText = ""
    o.activeTab = "overview"
    o.minimized = false
    o.hoverExpanded = false
    o.autoMinimized = false
    return o
end

function UI.open(character, item)
    if not character or not item then return end
    if UI.instance then UI.instance:close() end
    SJZ.Client.activePlayerNum = character:getPlayerNum()
    local screenW = getCore():getScreenWidth()
    local screenH = getCore():getScreenHeight()
    local saved = character:getModData().SurvivalJournalZ_UI or {}
    local minWidth = math.min(MIN_WINDOW_W, math.max(420, screenW - 20))
    local minHeight = math.min(MIN_WINDOW_H, math.max(TITLE_H, screenH - 20))
    local width = math.max(minWidth, math.min(tonumber(saved.width) or DEFAULT_WINDOW_W, screenW - 20))
    local height = math.max(minHeight, math.min(tonumber(saved.height) or DEFAULT_WINDOW_H, screenH - 20))
    local x = math.max(0, math.min(tonumber(saved.x) or math.floor((screenW - width) / 2), screenW - width))
    local y = math.max(0, math.min(tonumber(saved.y) or math.floor((screenH - height) / 2), screenH - height))
    local window = SJZJournalWindow:new(character, item, x, y, width, height)
    window:initialise()
    window:instantiate()
    window:setResizable(true)
    window:addToUIManager()
    if JoypadState and JoypadState.players[window.playerNum + 1] then
        window.prevFocus = JoypadState.players[window.playerNum + 1].focus
        setJoypadFocus(window.playerNum, window)
    end
    UI.instance = window
    window.fullControls = {
        window.tabs[1], window.tabs[2], window.tabs[3], window.tabs[4], window.searchIcon, window.searchEntry,
        window.categoryFilter, window.skillsList, window.recipesList, window.recordButton,
        window.recoverButton, window.refreshButton, window.footerCloseButton,
    }
    if saved.minimized then window:onMinimize() end
    SJZ.Client.requestState(item:getID())
end

return UI
