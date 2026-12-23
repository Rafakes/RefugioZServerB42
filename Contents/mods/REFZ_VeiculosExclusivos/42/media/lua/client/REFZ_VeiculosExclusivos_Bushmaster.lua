require "Hooks/DAMN_EnterAnimations";

-- Usa as mesmas posições dos onze assentos do Bushmaster do KI5.
DAMN.EnterAnimations:registerVehicleScript("Base.97bushmasterHell", function(seatIndex, player)
    return DAMN.EnterAnimations.byScriptName["Base.97bushmaster"](seatIndex, player);
end);
