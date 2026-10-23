-- Animacao de entrada ("basic") da F-350 original, amarrada ao nome do script do veiculo.
-- (Armor e overlay de mecanica ficam nos arquivos Armor/MechOverlay deste mod.)

require "Hooks/DAMN_EnterAnimations";

DAMN = DAMN or {};

DAMN.EnterAnimations:registerVehicleScript("Base.93fordF350pdTakahashi", "basic");
