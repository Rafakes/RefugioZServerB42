-- Zones Refugio Z mode for the vanilla Multiplayer Zone Editor.

if isServer() and not isClient() then return end

require "ISUI/AdminPanel/ZoneEditor/MultiplayerZoneEditorMode"
require "ISUI/Maps/Editor/WorldMapEditorResizer"

local ZRZ = ZonesRefugioZ
if ZRZ._zoneEditorLoaded then return end
ZRZ._zoneEditorLoaded = true

local C = ZRZ.Client
local MODE_ID = "ZRZ"
local SPACING = 8
local FONT_HGT = getTextManager():getFontHeight(UIFont.Small)
local BUTTON_HGT = math.max(25, FONT_HGT + 6)

local function zoneNameLess(a, b)
    local an = string.lower(tostring(a and a.name or ""))
    local bn = string.lower(tostring(b and b.name or ""))
    if an ~= bn then return an < bn end
    return tostring(a and a.id or "") < tostring(b and b.id or "")
end

local function comboHasData(combo, data)
    if not combo or not combo.options then return false end
    for _, option in ipairs(combo.options) do
        if option.data == data then return true end
    end
    return false
end

local function zonesArray()
    local out = {}
    local snapshot = C.getSnapshot()
    for _, zone in pairs(snapshot.zones or {}) do out[#out + 1] = zone end
    table.sort(out, zoneNameLess)
    return out
end

local function firstArea(zone)
    return zone and zone.areas and zone.areas[1] or nil
end

local function sendCreate(name, danger, x1, y1, x2, y2)
    local snapshot = C.getSnapshot()
    local preset = "neutral"
    local rules = ZRZ.defaultRules(preset)
    rules.presentation.danger = danger
    local zone = {
        name = name,
        enabled = true,
        preset = preset,
        priority = 0,
        areas = { { x1 = x1, y1 = y1, x2 = x2, y2 = y2, minZ = 0, maxZ = 7 } },
        rules = rules,
    }
    C.confirmOverlaps(name, ZRZ.newZoneOverlaps(snapshot.zones, nil, zone), function()
        C.sendRequest("createZone", {
            expectedStateRevision = C.getSnapshot().stateRevision,
            zone = zone,
        })
    end)
end

MultiplayerZoneEditorMode_ZRZ = MultiplayerZoneEditorMode:derive("MultiplayerZoneEditorMode_ZRZ")

function MultiplayerZoneEditorMode_ZRZ:new(editor)
    local o = MultiplayerZoneEditorMode.new(self, editor)
    o.resizer = WorldMapEditorResizer:new(editor)
    o.resizer.snapMode = "square"
    o.selectedZoneId = nil
    o.listStateRevision = nil
    return o
end

function MultiplayerZoneEditorMode_ZRZ:createChildren()
    self.listbox = ISScrollingListBox:new(SPACING, self.editor.modeCombo:getBottom() + SPACING, 310, (FONT_HGT + 6) * 7)
    self.listbox:setFont(UIFont.Small, 3)
    self:addChild(self.listbox)

    local function addButton(label, y, callback)
        local button = ISButton:new(SPACING, y, 100, BUTTON_HGT, label, self, callback)
        button:setWidthToTitle()
        self:addChild(button)
        return button
    end

    self.addButton = addButton(getText("UI_ZRZ_AddZone"), self.listbox:getBottom() + SPACING, self.onAddZone)
    self.rulesButton = addButton(getText("UI_ZRZ_AdvancedRules"), self.addButton:getBottom() + SPACING, self.onEditRules)
    self.removeButton = addButton(getText("UI_ZRZ_RemoveZone"), self.rulesButton:getBottom() + SPACING, self.onRemoveZone)
    self.teleportButton = addButton(getText("UI_ZRZ_Teleport"), self.removeButton:getBottom() + SPACING, self.onTeleport)
end

function MultiplayerZoneEditorMode_ZRZ:fillList()
    local selectedId = self.selectedZoneId
    self.listbox:clear()
    for _, zone in ipairs(zonesArray()) do
        local presentation = zone.rules and zone.rules.presentation or {}
        local tag = " [" .. getText("UI_ZRZ_Danger_" .. tostring(presentation.danger or "low")) .. "]"
        if zone.enabled == false then tag = tag .. getText("UI_ZRZ_DisabledTag") end
        self.listbox:addItem(tostring(zone.name) .. tag, zone)
    end
    -- ISScrollingListBox:clear() selects row 1 automatically.  When a new
    -- zone is being drawn that implicit selection makes prerender() think an
    -- existing zone was selected and cancel the drawing mode immediately.
    self.listbox.selected = -1
    for index, item in ipairs(self.listbox.items) do
        if item.item.id == selectedId then self.listbox.selected = index; break end
    end
end

function MultiplayerZoneEditorMode_ZRZ:getSelectedZone()
    local item = self.listbox.items[self.listbox.selected]
    return item and item.item or nil
end

function MultiplayerZoneEditorMode_ZRZ:cancelResize()
    if self.mode == "DrawBounds" then
        self.resizer:endResizing()
    elseif self.mode == "Resize" then
        self.resizer:cancelResize()
    end
    if self.mode then
        self.mode = nil
        self.resizeMode = nil
        return true
    end
    return false
end

function MultiplayerZoneEditorMode_ZRZ:prerender()
    local snapshot = C.getSnapshot()
    local stateRevision = snapshot and snapshot.stateRevision or 0
    if self.listStateRevision ~= stateRevision then
        self:fillList()
        self.listStateRevision = stateRevision
    end
    local zone = self:getSelectedZone()
    local zoneId = zone and zone.id or nil
    if zoneId ~= self.selectedZoneId then
        self:cancelResize()
        self.selectedZoneId = zoneId
        local area = firstArea(zone)
        if area then
            self.resizer:setBounds(area.x1, area.y1, area.x2 + 1, area.y2 + 1)
            local player = getPlayer()
            if player then pcall(function() self.mapAPI:centerOn(player:getX(), player:getY()) end) end
        else
            self.resizer:setBounds(0, 0, 0, 0)
        end
    end
    local hasZone = zone ~= nil
    self.rulesButton:setEnable(hasZone)
    self.removeButton:setEnable(hasZone)
    self.teleportButton:setEnable(hasZone)
end

function MultiplayerZoneEditorMode_ZRZ:renderArea(area, color)
    local x1, y1 = self.mapAPI:worldToUIX(area.x1, area.y1), self.mapAPI:worldToUIY(area.x1, area.y1)
    local x2, y2 = self.mapAPI:worldToUIX(area.x2 + 1, area.y1), self.mapAPI:worldToUIY(area.x2 + 1, area.y1)
    local x3, y3 = self.mapAPI:worldToUIX(area.x2 + 1, area.y2 + 1), self.mapAPI:worldToUIY(area.x2 + 1, area.y2 + 1)
    local x4, y4 = self.mapAPI:worldToUIX(area.x1, area.y2 + 1), self.mapAPI:worldToUIY(area.x1, area.y2 + 1)
    local white = Texture:getWhite()
    if white and self.mapUI.drawTextureAllPoint then
        self.mapUI:drawTextureAllPoint(white, x1, y1, x2, y2, x3, y3, x4, y4, color.r, color.g, color.b, 0.2)
    end
    if white and self.mapUI.javaObject and self.mapUI.javaObject.DrawLine then
        self.mapUI.javaObject:DrawLine(white, x1, y1, x2, y2, 1, color.r, color.g, color.b, 0.9)
        self.mapUI.javaObject:DrawLine(white, x2, y2, x3, y3, 1, color.r, color.g, color.b, 0.9)
        self.mapUI.javaObject:DrawLine(white, x3, y3, x4, y4, 1, color.r, color.g, color.b, 0.9)
        self.mapUI.javaObject:DrawLine(white, x4, y4, x1, y1, 1, color.r, color.g, color.b, 0.9)
    end
end

function MultiplayerZoneEditorMode_ZRZ:render()
    for _, zone in ipairs(zonesArray()) do
        local color = ZRZ.presentationColor(zone)
        for _, area in ipairs(zone.areas or {}) do self:renderArea(area, color) end
        local area = firstArea(zone)
        if area then
            local x = self.mapAPI:worldToUIX(area.x1, area.y1)
            local y = self.mapAPI:worldToUIY(area.x1, area.y1)
            self:drawText(tostring(zone.name), x + 4, y + 2, color.r, color.g, color.b, 1, UIFont.Small)
        end
    end
    self.resizer:render(0, 0, 0, 1)
    if self.mode == "StartDrawingBounds" then
        local mx, my = self.mapUI:getMouseX(), self.mapUI:getMouseY()
        local wx = self.resizer:snap(self.mapAPI:uiToWorldX(mx, my))
        local wy = self.resizer:snap(self.mapAPI:uiToWorldY(mx, my))
        mx, my = self.mapAPI:worldToUIX(wx, wy), self.mapAPI:worldToUIY(wx, wy)
        self.mapUI:drawRectBorder(mx - 10, my - 10, 20, 20, 1, 0, 1, 0)
    end
end

function MultiplayerZoneEditorMode_ZRZ:onAddZone()
    if self.mode == "StartDrawingBounds" then return self:cancelResize() end
    self.mode = "StartDrawingBounds"
    self.selectedZoneId = nil
    self.listbox.selected = -1
    self.resizer:setBounds(0, 0, 0, 0)
end

function MultiplayerZoneEditorMode_ZRZ:onMouseDown(x, y)
    if self.mode == "StartDrawingBounds" then
        self.mode = "DrawBounds"
        local wx = self.resizer:snap(self.mapAPI:uiToWorldX(x, y))
        local wy = self.resizer:snap(self.mapAPI:uiToWorldY(x, y))
        self.resizer:setBounds(wx, wy, wx, wy)
        self.resizer:startResizing()
        return true
    end
    if self:getSelectedZone() then
        local hit = self.resizer:hitTest(x, y)
        if not hit then return false end
        self.resizer:startResizing()
        self.mode = "Resize"
        self.resizeMode = hit
        return true
    end
    return false
end

function MultiplayerZoneEditorMode_ZRZ:onMouseMove(dx, dy)
    if self.mode == "DrawBounds" then
        self.resizer:onMouseMove(self:getMouseX(), self:getMouseY(), "BottomRight")
        return true
    end
    if self.mode == "Resize" then
        self.resizer:onMouseMove(self:getMouseX(), self:getMouseY(), self.resizeMode)
        return true
    end
    return self.mode ~= nil
end

function MultiplayerZoneEditorMode_ZRZ:onMouseMoveOutside(dx, dy)
    return self:onMouseMove(dx, dy)
end

function MultiplayerZoneEditorMode_ZRZ:onMouseUp(x, y)
    if self.mode == "DrawBounds" then
        self.mode = nil
        self.resizer:endResizing()
        local x1, y1 = self.resizer.x1, self.resizer.y1
        local x2, y2 = self.resizer.x2 - 1, self.resizer.y2 - 1
        if x2 >= x1 and y2 >= y1 then self:createDialog(x1, y1, x2, y2) end
        return true
    end
    if self.mode == "Resize" then
        self.mode = nil
        self.resizeMode = nil
        local zone = self:getSelectedZone()
        local x1, y1 = self.resizer.x1, self.resizer.y1
        local x2, y2 = self.resizer.x2 - 1, self.resizer.y2 - 1
        if zone and x2 >= x1 and y2 >= y1 then
            local updated = ZRZ.deepCopy(zone)
            updated.areas = { { x1 = x1, y1 = y1, x2 = x2, y2 = y2, minZ = 0, maxZ = 7 } }
            local snapshot = C.getSnapshot()
            C.confirmOverlaps(zone.name, ZRZ.newZoneOverlaps(snapshot.zones, zone, updated), function()
                C.sendRequest("updateZone", { expectedStateRevision = C.getSnapshot().stateRevision, expectedZoneRevision = zone.revision, zoneId = zone.id, zone = updated })
            end)
        end
        self.resizer:endResizing()
        return true
    end
    return false
end

function MultiplayerZoneEditorMode_ZRZ:onMouseUpOutside(x, y)
    return self:onMouseUp(x, y)
end

function MultiplayerZoneEditorMode_ZRZ:onRightMouseDown(x, y)
    return self:cancelResize()
end

function MultiplayerZoneEditorMode_ZRZ:onKeyRelease(key)
    if key == Keyboard.KEY_ESCAPE then return self:cancelResize() end
    return false
end

function MultiplayerZoneEditorMode_ZRZ:createDialog(x1, y1, x2, y2)
    local width, height = 360, 185
    local panel = ISPanel:new((getCore():getScreenWidth() - width) / 2, (getCore():getScreenHeight() - height) / 2, width, height)
    panel:initialise()
    panel.backgroundColor = { r = 0, g = 0, b = 0, a = 0.92 }
    panel.moveWithMouse = true
    panel:addToUIManager()

    panel:addChild(ISLabel:new(12, 12, 20, getText("UI_ZRZ_CreateZone"), 0.92, 0.28, 0.28, 1, UIFont.Medium, true))
    panel:addChild(ISLabel:new(12, 52, 20, getText("UI_ZRZ_Name"), 1, 1, 1, 1, UIFont.Small, true))
    panel.nameEntry = ISTextEntryBox:new(getText("UI_ZRZ_NewZone"), 110, 48, 225, BUTTON_HGT)
    panel.nameEntry:initialise(); panel:addChild(panel.nameEntry)

    panel:addChild(ISLabel:new(12, 87, 20, getText("UI_ZRZ_Danger"), 1, 1, 1, 1, UIFont.Small, true))
    panel.dangerCombo = ISComboBox:new(110, 83, 225, BUTTON_HGT, nil, nil)
    panel.dangerCombo:initialise()
    for _, danger in ipairs(ZRZ.DANGER_ORDER) do panel.dangerCombo:addOptionWithData(getText("UI_ZRZ_Danger_" .. danger), danger) end
    panel.dangerCombo.selected = 1; panel:addChild(panel.dangerCombo)

    local create = ISButton:new(12, 135, 120, BUTTON_HGT, getText("UI_ZRZ_CreateZone"), panel, function(p)
        local dangerOption = p.dangerCombo.options[p.dangerCombo.selected]
        local name = ZRZ.trim(p.nameEntry:getText(), 80)
        if name == "" then name = getText("UI_ZRZ_NewZone") end
        sendCreate(name, dangerOption and dangerOption.data or "low", x1, y1, x2, y2)
        p:removeFromUIManager()
    end)
    create:initialise(); panel:addChild(create)
    local cancel = ISButton:new(width - 112, 135, 100, BUTTON_HGT, getText("UI_Cancel"), panel, function(p) p:removeFromUIManager() end)
    cancel:initialise(); panel:addChild(cancel)
end

function MultiplayerZoneEditorMode_ZRZ:onRemoveZone()
    local zone = self:getSelectedZone()
    if not zone then return end
    local modal = ISModalDialog:new(0, 0, 360, 150, getText("UI_ZRZ_ConfirmDelete", zone.name), true, self, self.onConfirmRemove)
    modal:initialise(); modal:addToUIManager()
    modal.zrzZoneId = zone.id
    modal.zrzZoneRevision = zone.revision
end

function MultiplayerZoneEditorMode_ZRZ:onConfirmRemove(button)
    if button.internal ~= "YES" then return end
    local snapshot = C.getSnapshot()
    C.sendRequest("deleteZone", { expectedStateRevision = snapshot.stateRevision, expectedZoneRevision = button.parent.zrzZoneRevision, zoneId = button.parent.zrzZoneId })
end

function MultiplayerZoneEditorMode_ZRZ:onEditRules()
    local zone = self:getSelectedZone()
    if zone and ZRZ_RulesEditor then ZRZ_RulesEditor.open(zone.id) end
end

function MultiplayerZoneEditorMode_ZRZ:onTeleport()
    local area = firstArea(self:getSelectedZone())
    local player = getPlayer()
    if not area or not player then return end
    local x, y = (area.x1 + area.x2) / 2, (area.y1 + area.y2) / 2
    pcall(function()
        player:setX(x); player:setY(y); player:setZ(0)
        if player.setLx then player:setLx(x); player:setLy(y); player:setLz(0) end
    end)
end

function MultiplayerZoneEditorMode_ZRZ:display()
    MultiplayerZoneEditorMode.display(self)
    self.listStateRevision = nil
    C.sendRequest("requestSnapshot", {})
end

function MultiplayerZoneEditorMode_ZRZ:undisplay()
    if ZRZ_RulesEditor and ZRZ_RulesEditor.instance then ZRZ_RulesEditor.instance:close() end
    self:cancelResize()
    self.selectedZoneId = nil
    MultiplayerZoneEditorMode.undisplay(self)
end

local function registerMode(editor)
    if not editor or not editor.modeCombo then return end
    editor.mode = editor.mode or {}
    if not editor.mode[MODE_ID] then
        editor.mode[MODE_ID] = MultiplayerZoneEditorMode_ZRZ:new(editor)
        editor:addChild(editor.mode[MODE_ID])
        editor.mode[MODE_ID]:setVisible(false)
    end
    if not comboHasData(editor.modeCombo, MODE_ID) then
        editor.modeCombo:addOptionWithData(getText("UI_ZRZ_ZoneEditorTitle"), MODE_ID)
    end
end

local originalCreateChildren = ISMultiplayerZoneEditor.createChildren
function ISMultiplayerZoneEditor:createChildren()
    originalCreateChildren(self)
    registerMode(self)
end

Events.OnRolesReceived.Add(function()
    registerMode(ISMultiplayerZoneEditor_instance)
end)
