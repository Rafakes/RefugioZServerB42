-- BMW M4 GT3 Forte (um veiculo, duas skins: azul = 0, vermelha = 1), derivado do Base.RZ_BMWM4GT3
-- do RZVehicles. Repete para o ID novo os registros que o RZVehicles faz para o original:
-- animacao de entrada e profundidade do ocupante sentado.
-- (Overlay de mecanica fica no arquivo MechOverlay deste mod.)

require "Hooks/DAMN_EnterAnimations";

DAMN = DAMN or {};

DAMN.EnterAnimations:registerVehicleScript("Base.RZ_BMWM4GT3Forte", "basic");

local function configureSeatDepth()
    local sorting = DAMN.DepthSorting;
    if sorting and sorting.GlassOffsets then
        sorting.GlassOffsets["Base.RZ_BMWM4GT3Forte"] = 0.0;
    end
end

Events.OnGameStart.Add(configureSeatDepth);
