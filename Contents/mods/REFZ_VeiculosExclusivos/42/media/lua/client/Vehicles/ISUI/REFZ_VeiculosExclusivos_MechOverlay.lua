-- Registra o diagrama de mecânica (overlay do capô/peças) para os veículos exclusivos,
-- reaproveitando os ícones "92nissanGTR_" do mod original (mesma silhueta, só muda a skin).
--
-- Sem isso, a janela "Mecânica do Veículo" abre normalmente (a lista de peças em texto
-- sempre funciona), mas o diagrama verde/silhueta do carro fica em branco, porque o jogo
-- procura o overlay pelo NOME DO SCRIPT do veículo (ex.: "Base.92nissanGTRExclusive"), e
-- cada vehicleId exclusivo criado neste mod é um script novo que não existe na tabela
-- CarList do mod original.
--
-- Para adicionar um novo veículo exclusivo no futuro (depois de clonar o bloco "vehicle"
-- no REFZ_VeiculosExclusivos.txt com o novo id e a skin nova):
-- 1. Descubra o imgPrefix (e o x,y) usado pelo veículo original -- procure por
--    "ISCarMechanicsOverlay.CarList[" ou "DAMN.MechOverlay:addParts(" dentro da pasta
--    media/lua/client/Vehicles/ISUI do mod original. Mods que usam DAMN_MechOverlay
--    (ex.: KI5campers) só chamam addParts(...) como atalho -- por baixo, essa função
--    grava exatamente em ISCarMechanicsOverlay.CarList/PartList, então o resultado final
--    é o mesmo: procure a chamada addParts do veículo, pegue o imgPrefix (chave da
--    primeira tabela) e os dois últimos argumentos numéricos (mainX, mainY).
-- 2. Adicione uma linha abaixo reaproveitando esse imgPrefix -- a silhueta e a posição
--    das peças (PartList) já existem no mod original, então não precisa copiar nada além
--    disso, só quando o novo veículo tiver um layout de peças diferente do original.
--
-- Exemplo (comentado, ajuste o nome do veículo/imgPrefix antes de ativar):
-- ISCarMechanicsOverlay.CarList["Base.<NovoVeiculo>Exclusive"] = {imgPrefix = "<prefixoOriginal>_", x=10, y=30};

ISCarMechanicsOverlay.CarList["Base.92nissanGTRExclusive"] = {imgPrefix = "92nissanGTR_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.92nissanGTRAlek"] = {imgPrefix = "92nissanGTR_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.92nissanGTRExclusive1"] = {imgPrefix = "92nissanGTR_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.92nissanGTRMilitar"] = {imgPrefix = "92nissanGTR_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.92nissanGTRPulseGlow"] = {imgPrefix = "92nissanGTR_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.89trooperOPRefugioZ"] = {imgPrefix = "89trooper_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.89trooperOPRefugioZWorn"] = {imgPrefix = "89trooper_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.89trooperOPRefugioZMilitar"] = {imgPrefix = "89trooper_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.Trailer87Scamp13RefugioZ"] = {imgPrefix = "Trailer87Scamp13_", x=10, y=10};
ISCarMechanicsOverlay.CarList["Base.Trailer87Scamp13Takahashi"] = {imgPrefix = "Trailer87Scamp13_", x=10, y=10};
ISCarMechanicsOverlay.CarList["Base.84mercLWB4CacadorAlek"] = {imgPrefix = "84mercLWB4_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.84mercLWB4Toxico"] = {imgPrefix = "84mercLWB4_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.MetroMarquinhos"] = {imgPrefix = "91geoMetro_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.FutureMetro"] = {imgPrefix = "91geoMetro_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.ChapoMetro"] = {imgPrefix = "91geoMetro_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.ChapoMetroBR"] = {imgPrefix = "91geoMetro_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.ZebraMetroNovo"] = {imgPrefix = "91geoMetro_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.ZebraMetroVelho"] = {imgPrefix = "91geoMetro_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.73nissanGTRExclusive"] = {imgPrefix = "73nissanGTR_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.73nissanGTR_Forte"] = {imgPrefix = "73nissanGTR_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.73nissanGTR_RosaCromado"] = {imgPrefix = "73nissanGTR_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.73nissanGTR_COrridaFosoil"] = {imgPrefix = "73nissanGTR_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.70fordEscortWagon_Vermelho"] = {imgPrefix = "70fordEscortWagon_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.70fordEscortWagon_Zombie"] = {imgPrefix = "70fordEscortWagon_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.70fordEscortWagon_Toxic"] = {imgPrefix = "70fordEscortWagon_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.70fordEscortCoupe_Fada"] = {imgPrefix = "70fordEscortCoupe_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.87fordB700_Cacador"] = {imgPrefix = "87fordB700_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.87fordB700_Toxico"] = {imgPrefix = "87fordB700_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.87fordB700_Caravana"] = {imgPrefix = "87fordB700_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.87fordB700_AqueleScoob"] = {imgPrefix = "87fordB700_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.87fordB700_CaravanaVermelho"] = {imgPrefix = "87fordB700_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.87fordB700_Forte"] = {imgPrefix = "87fordB700_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.87fordB700_Acamp"] = {imgPrefix = "87fordB700_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.87fordB700_MilitarBrasil"] = {imgPrefix = "87fordB700_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.87fordB700_RosewoodHogs"] = {imgPrefix = "87fordB700_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.87fordB700prisonLuz"] = {imgPrefix = "87fordB700_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.84gageV300apcAniver"] = {imgPrefix = "84gageV300_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.84gageV300apcForte"] = {imgPrefix = "84gageV300_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.62daimlerFerretMk2REF"] = {imgPrefix = "62daimlerFerret_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.88chevyS10REF"] = {imgPrefix = "88chevyS10_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.Trailer87Scamp16RefugioZ"] = {imgPrefix = "Trailer87Scamp16_", x=10, y=10};
ISCarMechanicsOverlay.CarList["Base.92amgeneralM998AlekMilitar"] = {imgPrefix = "92amgeneralM998_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.92amgeneralM998Militar"] = {imgPrefix = "92amgeneralM998_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.92amgeneralM998MilitarDigital"] = {imgPrefix = "92amgeneralM998_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.92amgeneralM998MilitarDigRed"] = {imgPrefix = "92amgeneralM998_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.92amgeneralM998MilitarDigBlue"] = {imgPrefix = "92amgeneralM998_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.92amgeneralM998Neon"] = {imgPrefix = "92amgeneralM998_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.89trooperOPRefugioZNeon"] = {imgPrefix = "89trooper_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.63Type2VanApocalypseNeon"] = {imgPrefix = "63Type2Van_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.63Type2VanApocalypseHell"] = {imgPrefix = "63Type2Van_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.63Type2VanApocalypseRisperidona"] = {imgPrefix = "63Type2Van_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.63Type2Van_ChronuS_Reggae"] = {imgPrefix = "63Type2Van_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.63beetle_ChronuS_AzulCelesteBranco"] = {imgPrefix = "63beetle_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.63beetle_ChronuS_Taxi"] = {imgPrefix = "63beetle_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.63beetle_ChronuS_LaranjaFaixas"] = {imgPrefix = "63beetle_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.63beetle_ChronuS_PretoVermelho"] = {imgPrefix = "63beetle_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.63beetle_ChronuS_TurquesaFloral"] = {imgPrefix = "63beetle_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.63beetle_ChronuS_VermelhoCreme"] = {imgPrefix = "63beetle_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.63beetle_ChronuS_MilitarEnvelhecido"] = {imgPrefix = "63beetle_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.63beetleBuggyLuz"] = {imgPrefix = "63beetle_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.Trailer61Bambi16CacadorNFAAlek"] = {imgPrefix = "Trailer61Bambi16_", x=10, y=10};
ISCarMechanicsOverlay.CarList["Base.69fordMustangTBCAlek"] = {imgPrefix = "69fordMustang_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.69fordMustangUBCAlek"] = {imgPrefix = "69fordMustang_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.93fordF350pdTakahashi"] = {imgPrefix = "93fordF350_", x=10, y=10};
ISCarMechanicsOverlay.CarList["Base.RZ_BMWM4GT3Forte"] = {imgPrefix = "sportscar_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.RZ_MAZ6440RRForte"] = {imgPrefix = "van_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.RZ_SkylineR34Kitsune"] = {imgPrefix = "sportscar_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.RZ_Challenger2015Hell"] = {imgPrefix = "sportscar_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.96lancerEVOTakahashi"] = {imgPrefix = "96lancerEVO_", x=10, y=10};
ISCarMechanicsOverlay.CarList["Base.70dodgePDAlek"] = {imgPrefix = "70dodge_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.69miniIJ_Gigi"] = {imgPrefix = "69mini_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.93chevySilveradoXClongRangerAlek"] = {imgPrefix = "93chevySilveradoXClong_", x=10, y=10};
ISCarMechanicsOverlay.CarList["Base.97bushmasterCyber"] = {imgPrefix = "97bushmaster_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.97bushmasterCyberMilitar"] = {imgPrefix = "97bushmaster_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.97bushmasterAlek"] = {imgPrefix = "97bushmaster_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.97bushmasterHell"] = {imgPrefix = "97bushmaster_", x=10, y=30};
ISCarMechanicsOverlay.CarList["Base.78lamboCountachLP400SViceNeon"] = {imgPrefix = "78lamboCountach_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.78lamboCountachLP400ScbViceNeon"] = {imgPrefix = "78lamboCountach_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.78lamboCountachLP400SMiami"] = {imgPrefix = "78lamboCountach_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.78lamboCountachLP400ScbMiami"] = {imgPrefix = "78lamboCountach_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.78lamboCountachLP400SHellRiff"] = {imgPrefix = "78lamboCountach_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.78lamboCountachLP400ScbHellRiff"] = {imgPrefix = "78lamboCountach_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.78lamboCountachLP400ScbReggaeLion"] = {imgPrefix = "78lamboCountach_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.78lamboCountachLP400SMiamiGlow"] = {imgPrefix = "78lamboCountach_", x=10, y=0};
ISCarMechanicsOverlay.CarList["Base.78lamboCountachLP400ScbMiamiGlow"] = {imgPrefix = "78lamboCountach_", x=10, y=0};
