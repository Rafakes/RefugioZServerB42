-- Animacao de entrada ("low") do Dodge Challenger PD original, amarrada ao nome do script do veiculo.
-- (Armor e overlay de mecanica ficam nos arquivos Armor/MechOverlay deste mod.)

require "Hooks/DAMN_EnterAnimations";

DAMN = DAMN or {};

DAMN.EnterAnimations:registerVehicleScript("Base.70dodgePDAlek", "low");
DAMN.EnterAnimations:registerVehicleScript("Base.RZ_Challenger2015Hell", "basic");
