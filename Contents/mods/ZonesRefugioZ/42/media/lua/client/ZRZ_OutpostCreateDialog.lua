if isServer() and not isClient() then return end

require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "ISUI/ISTextEntryBox"

local ZRZ = ZonesRefugioZ
if ZRZ._outpostCreateDialogLoaded then return end
ZRZ._outpostCreateDialogLoaded = true

local C = ZRZ.Outposts and ZRZ.Outposts.Client or nil
local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local UI_BORDER_SPACING = 10
local BUTTON_HGT = FONT_HGT_SMALL + 6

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
    return TYPE_LABELS[typeId] or tostring(typeId or "-")
end

ZRZ_OutpostCreateDialog = ISPanel:derive("ZRZ_OutpostCreateDialog")

function ZRZ_OutpostCreateDialog:new(x, y, w, h, square)
    local o = ISPanel.new(self, x, y, w, h)
    o.backgroundColor = { r = 0, g = 0, b = 0, a = 0.9 }
    o.borderColor = { r = 0.18, g = 0.35, b = 0.62, a = 1 }
    o.moveWithMouse = true
    o.square = square
    o.typeIndex = 1
    return o
end

function ZRZ_OutpostCreateDialog:createChildren()
    ISPanel.createChildren(self)
    local y = UI_BORDER_SPACING

    self.titleLabel = ISLabel:new(UI_BORDER_SPACING, y, 20, "Criar Posto Avancado", 1, 1, 1, 1, UIFont.Medium, true)
    self.titleLabel:initialise()
    self:addChild(self.titleLabel)
    y = self.titleLabel:getBottom() + 8

    local locationText = string.format("Local: %d, %d, %d", self.square:getX(), self.square:getY(), self.square:getZ())
    self.locationLabel = ISLabel:new(UI_BORDER_SPACING, y, 20, locationText, 0.85, 0.9, 0.82, 1, UIFont.Small, true)
    self.locationLabel:initialise()
    self:addChild(self.locationLabel)
    y = self.locationLabel:getBottom() + 14

    self.nameTitle = ISLabel:new(UI_BORDER_SPACING, y, 20, "Nome do posto", 0.92, 0.92, 0.92, 1, UIFont.Small, true)
    self.nameTitle:initialise()
    self:addChild(self.nameTitle)
    y = y + FONT_HGT_SMALL + 4
    self.nameEntry = ISTextEntryBox:new("", UI_BORDER_SPACING, y, self.width - (UI_BORDER_SPACING * 2), BUTTON_HGT)
    self.nameEntry:initialise()
    self.nameEntry:instantiate()
    self:addChild(self.nameEntry)
    self.nameEntry:focus()
    y = self.nameEntry:getBottom() + 14

    self.typeTitle = ISLabel:new(UI_BORDER_SPACING, y, 20, "Tipo", 0.92, 0.92, 0.92, 1, UIFont.Small, true)
    self.typeTitle:initialise()
    self:addChild(self.typeTitle)
    y = y + FONT_HGT_SMALL + 4
    self.typePrevButton = ISButton:new(UI_BORDER_SPACING, y, 30, BUTTON_HGT, "<", self, self.onPrevType)
    self.typePrevButton:initialise()
    self:addChild(self.typePrevButton)
    self.typeNextButton = ISButton:new(self.width - UI_BORDER_SPACING - 30, y, 30, BUTTON_HGT, ">", self, self.onNextType)
    self.typeNextButton:initialise()
    self:addChild(self.typeNextButton)
    self.typeLabel = ISLabel:new(self.typePrevButton:getRight() + 8, y + 3, 20, typeLabel(ZRZ.OUTPOST_TYPES[self.typeIndex]), 1, 1, 1, 1, UIFont.Small, true)
    self.typeLabel:initialise()
    self:addChild(self.typeLabel)
    y = self.typePrevButton:getBottom() + 14

    local fieldW = (self.width - (UI_BORDER_SPACING * 2) - 12) / 2
    self.captureRadiusTitle = ISLabel:new(UI_BORDER_SPACING, y, 20, "Raio de captura", 0.92, 0.92, 0.92, 1, UIFont.Small, true)
    self.captureRadiusTitle:initialise()
    self:addChild(self.captureRadiusTitle)
    self.generatorRadiusTitle = ISLabel:new(UI_BORDER_SPACING + fieldW + 12, y, 20, "Raio do gerador", 0.92, 0.92, 0.92, 1, UIFont.Small, true)
    self.generatorRadiusTitle:initialise()
    self:addChild(self.generatorRadiusTitle)
    y = y + FONT_HGT_SMALL + 4
    self.captureRadiusEntry = ISTextEntryBox:new("20", UI_BORDER_SPACING, y, fieldW, BUTTON_HGT)
    self.captureRadiusEntry:initialise()
    self.captureRadiusEntry:instantiate()
    self:addChild(self.captureRadiusEntry)
    self.generatorRadiusEntry = ISTextEntryBox:new("20", UI_BORDER_SPACING + fieldW + 12, y, fieldW, BUTTON_HGT)
    self.generatorRadiusEntry:initialise()
    self.generatorRadiusEntry:instantiate()
    self:addChild(self.generatorRadiusEntry)
    y = self.captureRadiusEntry:getBottom() + 18

    self.createButton = ISButton:new(UI_BORDER_SPACING, y, 120, BUTTON_HGT, "Criar", self, self.onCreate)
    self.createButton:initialise()
    self:addChild(self.createButton)
    self.cancelButton = ISButton:new(self.createButton:getRight() + 8, y, 120, BUTTON_HGT, "Cancelar", self, self.onCancel)
    self.cancelButton:initialise()
    self:addChild(self.cancelButton)
end

function ZRZ_OutpostCreateDialog:onPrevType()
    self.typeIndex = self.typeIndex - 1
    if self.typeIndex < 1 then self.typeIndex = #ZRZ.OUTPOST_TYPES end
    self.typeLabel:setName(typeLabel(ZRZ.OUTPOST_TYPES[self.typeIndex]))
end

function ZRZ_OutpostCreateDialog:onNextType()
    self.typeIndex = self.typeIndex + 1
    if self.typeIndex > #ZRZ.OUTPOST_TYPES then self.typeIndex = 1 end
    self.typeLabel:setName(typeLabel(ZRZ.OUTPOST_TYPES[self.typeIndex]))
end

function ZRZ_OutpostCreateDialog:onCreate()
    local name = ZRZ.trim(self.nameEntry:getText(), 80)
    if name == "" then
        if C and C.showHalo then C.showHalo("Informe um nome para o posto.", 255, 90, 90) end
        return
    end
    local captureRadius = math.max(1, math.floor(tonumber(self.captureRadiusEntry:getText()) or 20))
    local generatorRadius = math.max(1, math.floor(tonumber(self.generatorRadiusEntry:getText()) or 20))
    local cx, cy, cz = self.square:getX(), self.square:getY(), self.square:getZ()
    if C and C.sendRequest then
        C.sendRequest("requestAdminCreateOutpost", {
            name = name,
            type = ZRZ.OUTPOST_TYPES[self.typeIndex],
            center = { x = cx, y = cy, z = cz },
            captureRadius = captureRadius,
            generatorRadius = generatorRadius,
        })
    end
    self:onCancel()
end

function ZRZ_OutpostCreateDialog:onCancel()
    self:removeFromUIManager()
    ZRZ_OutpostCreateDialog.instance = nil
end

function ZRZ_OutpostCreateDialog.open(square)
    if not square then return end
    if ZRZ_OutpostCreateDialog.instance then
        ZRZ_OutpostCreateDialog.instance:onCancel()
    end
    local w, h = 360, 340
    local core = getCore()
    local ui = ZRZ_OutpostCreateDialog:new((core:getScreenWidth() - w) / 2, (core:getScreenHeight() - h) / 2, w, h, square)
    ui:initialise()
    ui:instantiate()
    ui:addToUIManager()
    ui:setAlwaysOnTop(true)
    ZRZ_OutpostCreateDialog.instance = ui
end
