--[[ RZ_PerfStorm/AdminButton.lua -----------------------------------------------------------------

    Botao "Desempenho (Storm)" no painel de admin do jogo (ISAdminPanelUI), so para quem tem
    GetStatistic. Com a skin do kit ligada (skin_admin) ele vai para a secao "Refugio Z"; sem ela,
    entra no fim da grade, acima do "Cancelar".
]]

if not isClient() then
    return
end

require "RZ_PerfStorm/Client"
require "RZ_PerfStorm/Window"

local ok = pcall(require, "ISUI/AdminPanel/ISAdminPanelUI")
if not ok or not ISAdminPanelUI or ISAdminPanelUI._rzPerfStormHooked then
    return
end
ISAdminPanelUI._rzPerfStormHooked = true

local INTERNAL = "RZPERFSTORM"

if RZUI and RZUI.AdminPanel and RZUI.AdminPanel.register then
    RZUI.AdminPanel.register(INTERNAL, "refugio", "chart")
end

local originalCreate = ISAdminPanelUI.create
ISAdminPanelUI.create = function(self, ...)
    originalCreate(self, ...)
    if self.rzPerfStormBtn or not self.cancel or not RZPerfStorm.canUse() then
        return
    end
    local h = self.cancel:getHeight()
    local gap = 10
    local btn = ISButton:new(self.cancel:getX(), self.cancel:getY(), self.cancel:getWidth(), h,
        getText("UI_RZPS_AdminButton"), self, ISAdminPanelUI.onOptionMouseDown)
    btn.internal = INTERNAL
    btn:initialise()
    btn:instantiate()
    btn.borderColor = self.buttonBorderColor
    btn.tooltip = getText("UI_RZPS_AdminButtonTip")
    self:addChild(btn)
    self.rzPerfStormBtn = btn

    -- sem a skin do kit: empurra o Cancelar para baixo e cresce o painel
    self.cancel:setY(btn:getY() + btn:getHeight() + gap)
    self:setHeight(self.cancel:getY() + self.cancel:getHeight() + gap + 1)
end

local originalOnOption = ISAdminPanelUI.onOptionMouseDown
ISAdminPanelUI.onOptionMouseDown = function(self, button, x, y, ...)
    if button and button.internal == INTERNAL then
        RZPerfStorm.open()
        return
    end
    return originalOnOption(self, button, x, y, ...)
end
