-- Registra TODOS os veículos exclusivos deste mod no sistema de armor (DAMN.Armor), que é o
-- que faz o dano de uma peça (ex.: farol, janela) ser absorvido pela proteção instalada
-- (blindagem, protetor frontal, etc.) em vez de danificar a peça direto.
--
-- Sem isso, a peça de proteção aparece instalada normalmente na janela de Mecânica, mas
-- nunca recebe dano nenhum, porque cada mod original só roda sua função de armor para os
-- IDs de veículo que ELE conhece -- e cada vehicleId exclusivo criado neste mod é um script
-- novo que não está em nenhuma dessas listas. Mesmo problema (por outro motivo) que o
-- overlay de mecânica, ver REFZ_VeiculosExclusivos_MechOverlay.lua.
--
-- Para adicionar um novo veículo exclusivo no futuro, adicione uma linha abaixo reaproveitando
-- a função de armor do mod original correspondente (a lógica de proteção já existe lá, só
-- falta ligar o ID novo a ela). Para achar a função certa, procure "DAMN.Armor:add(" dentro
-- da pasta media/lua/client do mod original -- o segundo argumento de cada chamada existente
-- é a função a reaproveitar para esse mesmo veículo base.

require "DAMN_Armor_Shared";

-- 92nissanGTR (R32.activeArmor)
DAMN.Armor:add("Base.92nissanGTRExclusive", R32.activeArmor);
DAMN.Armor:add("Base.92nissanGTRAlek", R32.activeArmor);
DAMN.Armor:add("Base.92nissanGTRMilitar", R32.activeArmor);
DAMN.Armor:add("Base.92nissanGTRExclusive1", R32.activeArmor);
DAMN.Armor:add("Base.92nissanGTRPulseGlow", R32.activeArmor);

-- 89trooper (ISZ89.activeArmor)
DAMN.Armor:add("Base.89trooperOPRefugioZ", ISZ89.activeArmor);
DAMN.Armor:add("Base.89trooperOPRefugioZMilitar", ISZ89.activeArmor);
DAMN.Armor:add("Base.89trooperOPRefugioZWorn", ISZ89.activeArmor);
DAMN.Armor:add("Base.89trooperOPRefugioZNeon", ISZ89.activeArmor);

-- KI5campers (KI5CR.activeArmor)
DAMN.Armor:add("Base.Trailer87Scamp13RefugioZ", KI5CR.activeArmor);

-- 91geoMetro (GEO91.activeArmor)
DAMN.Armor:add("Base.MetroMarquinhos", GEO91.activeArmor);
DAMN.Armor:add("Base.FutureMetro", GEO91.activeArmor);
DAMN.Armor:add("Base.ChapoMetro", GEO91.activeArmor);
DAMN.Armor:add("Base.ChapoMetroBR", GEO91.activeArmor);
DAMN.Armor:add("Base.ZebraMetroNovo", GEO91.activeArmor);
DAMN.Armor:add("Base.ZebraMetroVelho", GEO91.activeArmor);

-- 73nissanGTR (GTR73.activeArmor)
DAMN.Armor:add("Base.73nissanGTRExclusive", GTR73.activeArmor);
DAMN.Armor:add("Base.73nissanGTR_Forte", GTR73.activeArmor);
DAMN.Armor:add("Base.73nissanGTR_RosaCromado", GTR73.activeArmor);
DAMN.Armor:add("Base.73nissanGTR_COrridaFosoil", GTR73.activeArmor);

-- 84merc (W460.activeArmor)
DAMN.Armor:add("Base.84mercLWB4CacadorAlek", W460.activeArmor);
DAMN.Armor:add("Base.84mercLWB4Toxico", W460.activeArmor);

-- 70fordEscort (ESC70.activeArmor)
DAMN.Armor:add("Base.70fordEscortWagon_Vermelho", ESC70.activeArmor);
DAMN.Armor:add("Base.70fordEscortWagon_Zombie", ESC70.activeArmor);
DAMN.Armor:add("Base.70fordEscortWagon_Toxic", ESC70.activeArmor);
DAMN.Armor:add("Base.70fordEscortCoupe_Fada", ESC70.activeArmor);

-- 87fordB700 (B700.activeArmor)
DAMN.Armor:add("Base.87fordB700_Cacador", B700.activeArmor);
DAMN.Armor:add("Base.87fordB700_Toxico", B700.activeArmor);
DAMN.Armor:add("Base.87fordB700_Caravana", B700.activeArmor);
DAMN.Armor:add("Base.87fordB700_AqueleScoob", B700.activeArmor);
DAMN.Armor:add("Base.87fordB700_CaravanaVermelho", B700.activeArmor);
DAMN.Armor:add("Base.87fordB700_Forte", B700.activeArmor);
DAMN.Armor:add("Base.87fordB700_Acamp", B700.activeArmor);
DAMN.Armor:add("Base.87fordB700_MilitarBrasil", B700.activeArmor);
DAMN.Armor:add("Base.87fordB700_RosewoodHogs", B700.activeArmor);
DAMN.Armor:add("Base.87fordB700prisonLuz", B700.activeArmor);

-- 84gageV300 (V300.activeArmor)
DAMN.Armor:add("Base.84gageV300apcAniver", V300.activeArmor);
DAMN.Armor:add("Base.84gageV300apcForte", V300.activeArmor);

-- 62daimlerFerret (FER62.activeArmor)
DAMN.Armor:add("Base.62daimlerFerretMk2REF", FER62.activeArmor);

-- 88chevyS10 (CH88.activeArmor)
DAMN.Armor:add("Base.88chevyS10REF", CH88.activeArmor);

-- KI5campers Scamp16 (KI5CR.activeArmor)
DAMN.Armor:add("Base.Trailer87Scamp16RefugioZ", KI5CR.activeArmor);

-- 92amgeneralM998 (M998.activeArmor)
DAMN.Armor:add("Base.92amgeneralM998AlekMilitar", M998.activeArmor);
DAMN.Armor:add("Base.92amgeneralM998Militar", M998.activeArmor);
DAMN.Armor:add("Base.92amgeneralM998MilitarDigital", M998.activeArmor);
DAMN.Armor:add("Base.92amgeneralM998MilitarDigRed", M998.activeArmor);
DAMN.Armor:add("Base.92amgeneralM998MilitarDigBlue", M998.activeArmor);
DAMN.Armor:add("Base.92amgeneralM998Neon", M998.activeArmor);

-- 63Type2Van (VAN63.activeArmor)
DAMN.Armor:add("Base.63Type2VanApocalypseNeon", VAN63.activeArmor);
DAMN.Armor:add("Base.63Type2VanApocalypseHell", VAN63.activeArmor);
DAMN.Armor:add("Base.63Type2VanApocalypseRisperidona", VAN63.activeArmor);
DAMN.Armor:add("Base.63Type2Van_ChronuS_Reggae", VAN63.activeArmor);

-- 63beetle (BTL63.activeArmor)
DAMN.Armor:add("Base.63beetle_ChronuS_AzulCelesteBranco", BTL63.activeArmor);
DAMN.Armor:add("Base.63beetle_ChronuS_Taxi", BTL63.activeArmor);
DAMN.Armor:add("Base.63beetle_ChronuS_LaranjaFaixas", BTL63.activeArmor);
DAMN.Armor:add("Base.63beetle_ChronuS_PretoVermelho", BTL63.activeArmor);
DAMN.Armor:add("Base.63beetle_ChronuS_TurquesaFloral", BTL63.activeArmor);
DAMN.Armor:add("Base.63beetle_ChronuS_VermelhoCreme", BTL63.activeArmor);
DAMN.Armor:add("Base.63beetle_ChronuS_MilitarEnvelhecido", BTL63.activeArmor);
-- O Buggy original não usa só o activeArmor: também segura a tampa do motor em 30% no mínimo.
DAMN.Armor:add("Base.63beetleBuggyLuz", function(player, vehicle)
	BTL63.activeArmor(player, vehicle);
	local part = vehicle:getPartById("EngineDoor");
	if part and part:getCondition() < 30 then
		DAMN.Armor:setPartCondition(part, 30);
	end
end);

-- KI5campers Bambi16 (KI5CR.activeArmor)
DAMN.Armor:add("Base.Trailer61Bambi16CacadorNFAAlek", KI5CR.activeArmor);

-- 69fordMustang (MST69.activeArmor)
DAMN.Armor:add("Base.69fordMustangTBCAlek", MST69.activeArmor);
DAMN.Armor:add("Base.69fordMustangUBCAlek", MST69.activeArmor);

-- 93fordF350 (F3502.activeArmor)
DAMN.Armor:add("Base.93fordF350pdTakahashi", F3502.activeArmor);

-- KI5campers Scamp13 Takahashi (KI5CR.activeArmor)
DAMN.Armor:add("Base.Trailer87Scamp13Takahashi", KI5CR.activeArmor);

-- 96lancerEVO (EVO4.activeArmor)
DAMN.Armor:add("Base.96lancerEVOTakahashi", EVO4.activeArmor);

-- 70dodge (DG70.activeArmor)
DAMN.Armor:add("Base.70dodgePDAlek", DG70.activeArmor);

-- 69mini (MINI69.activeArmor)
DAMN.Armor:add("Base.69miniIJ_Gigi", MINI69.activeArmor);

-- 93chevySuburban (SUB93.activeArmor)
DAMN.Armor:add("Base.93chevySilveradoXClongRangerAlek", SUB93.activeArmor);

-- 97bushmaster (BUSH.activeArmor)
DAMN.Armor:add("Base.97bushmasterCyber", BUSH.activeArmor);
DAMN.Armor:add("Base.97bushmasterCyberMilitar", BUSH.activeArmor);
DAMN.Armor:add("Base.97bushmasterAlek", BUSH.activeArmor);
DAMN.Armor:add("Base.97bushmasterHell", BUSH.activeArmor);

-- 78lamboCountach (LP400.activeArmor)
DAMN.Armor:add("Base.78lamboCountachLP400SViceNeon", LP400.activeArmor);
DAMN.Armor:add("Base.78lamboCountachLP400ScbViceNeon", LP400.activeArmor);
DAMN.Armor:add("Base.78lamboCountachLP400SMiami", LP400.activeArmor);
DAMN.Armor:add("Base.78lamboCountachLP400ScbMiami", LP400.activeArmor);
DAMN.Armor:add("Base.78lamboCountachLP400SHellRiff", LP400.activeArmor);
DAMN.Armor:add("Base.78lamboCountachLP400ScbHellRiff", LP400.activeArmor);
DAMN.Armor:add("Base.78lamboCountachLP400ScbReggaeLion", LP400.activeArmor);
DAMN.Armor:add("Base.78lamboCountachLP400SMiamiGlow", LP400.activeArmor);
DAMN.Armor:add("Base.78lamboCountachLP400ScbMiamiGlow", LP400.activeArmor);
