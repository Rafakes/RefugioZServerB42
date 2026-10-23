-- Liga o trailer Bambi exclusivo (Base.Trailer61Bambi16CacadorNFAAlek) aos hooks do KI5campers que sao
-- amarrados ao NOME DO SCRIPT do veiculo original (Base.Trailer61Bambi16): animacao de entrada
-- por assento, posicao do diagrama de assentos e o toggle do toldo (awning).
-- Sem isso o clone funciona, mas usa a animacao padrao e nao mostra "abrir/fechar toldo".

require "Hooks/DAMN_EnterAnimations";
require "Hooks/DAMN_VehicleMenu";
require "Vehicles/ISUI/ISVehicleSeatUI";

DAMN = DAMN or {};

local SCRIPT = "Base.Trailer61Bambi16CacadorNFAAlek";

DAMN.EnterAnimations:registerVehicleScript(SCRIPT, function(seatIndex, player)
    if seatIndex == 0 then
        return { ["damnPosition"] = "passenger", ["damnRole"] = "" };
    elseif seatIndex == 1 then
        return { ["damnPosition"] = "lyingSide", ["damnRole"] = "" };
    elseif seatIndex == 2 then
        return { ["damnPosition"] = "lyingSide90", ["damnRole"] = "" };
    elseif seatIndex == 3 then
        return { ["damnPosition"] = "facingRight", ["damnRole"] = "" };
    else
        return { ["damnPosition"] = "facingLeft", ["damnRole"] = "" };
    end
end);

-- Mesmo imgPrefix do original ("Trailer61Bambi16_", escala 0.9 ja definida pelo KI5campers)
SeatOffsetX[SCRIPT] = 0;
SeatOffsetY[SCRIPT] = 50;

DAMN.VehicleMenu:registerConditionalSlice(function(radialMenu, playerObj, vehicle, vehicleScriptName)
    if vehicleScriptName == SCRIPT then
        local part = vehicle:getPartById("DAMNTrailerAwning");

        if part and DAMN.Parts:partIsInstalled(part) then
            local door = part:getDoor();

            if door:isOpen() then
                radialMenu:addSlice(getText("IGUI_DAMN_CLOSE_AWNING"), getTexture("media/textures/Slice_KI5CR_awning.png"), function()
                    vehicle:playPartAnim(part, "Close");
                    door:setOpen(false);
                end);
            else
                radialMenu:addSlice(getText("IGUI_DAMN_OPEN_AWNING"), getTexture("media/textures/Slice_KI5CR_awning.png"), function()
                    vehicle:playPartAnim(part, "Open");
                    door:setOpen(true);
                end);
            end
        end
    end
end, "toggle_DAMNTrailerAwning");
