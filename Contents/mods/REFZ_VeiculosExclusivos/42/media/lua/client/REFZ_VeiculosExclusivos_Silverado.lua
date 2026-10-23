-- Animacao de entrada ("basic") do Silverado original, amarrada ao nome do script do veiculo.
-- (Armor e overlay de mecanica ficam nos arquivos Armor/MechOverlay deste mod.)

require "Hooks/DAMN_EnterAnimations";

DAMN = DAMN or {};

DAMN.EnterAnimations:registerVehicleScript("Base.93chevySilveradoXClongRangerAlek", "basic");
