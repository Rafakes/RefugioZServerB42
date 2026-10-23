-- Animacao de entrada ("low") do Mustang original, amarrada ao nome do script do veiculo.
-- (Armor e overlay de mecanica ficam nos arquivos Armor/MechOverlay deste mod.)

require "Hooks/DAMN_EnterAnimations";

DAMN = DAMN or {};

DAMN.EnterAnimations:registerVehicleScript("Base.69fordMustangTBCAlek", "low");
DAMN.EnterAnimations:registerVehicleScript("Base.69fordMustangUBCAlek", "low");
