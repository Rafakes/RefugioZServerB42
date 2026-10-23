require "ISUI/ISToolTipInv"
require "SurvivalJournalZ/SJZ_Shared"

SurvivalJournalZ = SurvivalJournalZ or {}

local SJZ = SurvivalJournalZ
local MIN_WIDTH = 320
local INFO = { r = 0.62, g = 0.84, b = 1.0 }
local MUTED = { r = 0.78, g = 0.78, b = 0.78 }
local WARNING = { r = 0.96, g = 0.85, b = 0.28 }
local WHITE = { r = 1.0, g = 1.0, b = 1.0 }

local baseRender = ISToolTipInv.render

local function tr(key)
    return getText and getText(key) or key
end

local function formatNumber(value)
    value = tonumber(value) or 0
    local decimals = 2
    if math.abs(value) >= 1000 then
        decimals = 0
    elseif math.abs(value) >= 100 then
        decimals = 1
    end
    return string.format("%." .. tostring(decimals) .. "f", value)
end

local function addLabelValue(layout, label, value, color)
    local row = layout:addItem()
    row:setLabel(label, WHITE.r, WHITE.g, WHITE.b, 1)
    color = color or WHITE
    row:setValue(value, color.r, color.g, color.b, 1)
end

local function addNotice(layout, text, color)
    local row = layout:addItem()
    color = color or WARNING
    row:setLabel(text, color.r, color.g, color.b, 1)
end

local function appendTooltip(tooltip, item)
    if not tooltip or not item or not SJZ.isJournal(item) then return end

    local summary = SJZ.getJournalTooltipSummary(item) or {}
    local maxUses = math.max(0, tonumber(summary.maxUses) or tonumber(SJZ.getSandbox("MaxRecoveriesPerJournal")) or 0)
    local uses = math.max(0, tonumber(summary.uses) or 0)
    local lastRecordedText = tostring(summary.lastRecordedText or "")
    if lastRecordedText == "" then
        lastRecordedText = tr("UI_SurvivalJournalZ_Never")
    end

    local layout = tooltip:beginLayout()
    if layout.setMinLabelWidth then layout:setMinLabelWidth(150) end
    if layout.setMinValueWidth then layout:setMinValueWidth(130) end

    addLabelValue(layout, tr("Tooltip_SurvivalJournalZ_SavedXP"), formatNumber(summary.recordedActualTotal), INFO)
    if type(summary.skills) == "table" and #summary.skills > 0 then
        addNotice(layout, tr("Tooltip_SurvivalJournalZ_SkillBreakdown"), WHITE)
        for _, skill in ipairs(summary.skills) do
            local perk = skill.id and SJZ.getPerkById(skill.id) or nil
            local localizedName = perk and tostring(perk:getName()) or tostring(skill.name)
            addLabelValue(layout, "  " .. localizedName, formatNumber(skill.actual) .. " XP", INFO)
        end
    end
    addLabelValue(layout, tr("Tooltip_SurvivalJournalZ_LastSaved"), lastRecordedText, MUTED)
    addNotice(layout, tr("Tooltip_SurvivalJournalZ_TraitWarning"), WARNING)

    if not SJZ.getSandbox("RecoverTVVHSXP") then
        addNotice(layout, tr("Tooltip_SurvivalJournalZ_VHSDisabled"), WARNING)
    end

    if maxUses > 0 and uses + 1 >= maxUses then
        addNotice(layout, tr("Tooltip_SurvivalJournalZ_ConsumedOnRead"), WARNING)
    end

    tooltip:setWidth(math.max(tooltip:getWidth(), MIN_WIDTH))
    local y = layout:render(5, tooltip:getHeight() + 4, tooltip)
    tooltip:setHeight(y + 6)
    tooltip:endLayout(layout)
end

local function renderJournalTooltip(self)
    local mouseX = getMouseX() + 24
    local mouseY = getMouseY() + 24
    if not self.followMouse then
        mouseX = self:getX()
        mouseY = self:getY()
        if self.anchorBottomLeft then
            mouseX = self.anchorBottomLeft.x
            mouseY = self.anchorBottomLeft.y
        end
    end

    self.tooltip:setX(mouseX)
    self.tooltip:setY(mouseY)
    self.tooltip:setWidth(50)
    self.tooltip:setMeasureOnly(true)
    self.item:DoTooltip(self.tooltip)
    appendTooltip(self.tooltip, self.item)
    self.tooltip:setMeasureOnly(false)

    local core = getCore()
    local maxX = core:getScreenWidth()
    local maxY = core:getScreenHeight()
    local tooltipW = self.tooltip:getWidth()
    local tooltipH = self.tooltip:getHeight()

    self.tooltip:setX(math.max(0, math.min(mouseX, maxX - tooltipW - 1)))
    if not self.followMouse and self.anchorBottomLeft then
        self.tooltip:setY(math.max(0, math.min(mouseY - tooltipH, maxY - tooltipH - 1)))
    else
        self.tooltip:setY(math.max(0, math.min(mouseY, maxY - tooltipH - 1)))
    end

    self:setX(self.tooltip:getX())
    self:setY(self.tooltip:getY())
    self:setWidth(tooltipW)
    self:setHeight(tooltipH)

    if self.contextMenu and self.contextMenu.joyfocus then
        local playerNum = self.contextMenu.player
        self:setX(getPlayerScreenLeft(playerNum) + 60)
        self:setY(getPlayerScreenTop(playerNum) + 60)
    elseif self.contextMenu and self.contextMenu.currentOptionRect then
        if self.contextMenu.currentOptionRect.height > 32 then
            self:setY(mouseY + self.contextMenu.currentOptionRect.height)
        end
        self:adjustPositionToAvoidOverlap(self.contextMenu.currentOptionRect)
    end

    if self.followMouse and not self.contextMenu then
        self:adjustPositionToAvoidOverlap({ x = mouseX - 48, y = mouseY - 48, width = 48, height = 48 })
    end

    self:drawRect(0, 0, self.width, self.height, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
    self:drawRectBorder(0, 0, self.width, self.height, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)
    self.item:DoTooltip(self.tooltip)
    appendTooltip(self.tooltip, self.item)
end

function ISToolTipInv:render()
    if self.item and SJZ.isJournal(self.item) then
        if ISContextMenu.instance and ISContextMenu.instance.visibleCheck then
            return
        end
        return renderJournalTooltip(self)
    end
    return baseRender(self)
end
