require "Hooks/DAMN_EnterAnimations";

-- Mesmo sentido dos bancos do APC do KI5.
DAMN.EnterAnimations:registerVehicleScript("Base.84gageV300apcForte", function(seatIndex)
    local position = "driver"
    if seatIndex ~= 0 then
        position = seatIndex % 2 == 1 and "facingRight" or "facingLeft"
    end
    return { damnPosition = position, damnRole = "" }
end);
