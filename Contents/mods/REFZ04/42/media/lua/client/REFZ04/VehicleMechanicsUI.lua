require "REFZ04/Shared"
require "Vehicles/ISUI/ISVehicleMechanics"

local originalDoMenuTooltip = ISVehicleMechanics.doMenuTooltip

local function appendLootDisabledNotice(self, option, lua)
    if lua ~= "install" or not option or not option.notAvailable or not option.toolTip then
        return
    end

    if not REFZ04.shouldShowLootDisabledMessage(self and self.chr) then
        return
    end

    option.toolTip.description = option.toolTip.description
        .. " <LINE> <RGB:1,1,0.2> "
        .. getText("IGUI_REFZ04_LootDisabledNotice")
end

function ISVehicleMechanics:doMenuTooltip(part, option, lua, name)
    originalDoMenuTooltip(self, part, option, lua, name)
    appendLootDisabledNotice(self, option, lua)
end
