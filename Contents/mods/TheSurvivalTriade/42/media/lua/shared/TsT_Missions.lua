-- ============================================================
-- TsT_Missions.lua - Mission catalog for the reform
-- Mod: The Survival Triade | Build 42
-- ============================================================

TsT = TsT or {}
TsT.Missions = {}
TsT.DailyMissions = {}

local function addMission(mission)
    table.insert(TsT.Missions, mission)
end

local function rewardItems(...)
    local items = {}
    for _, item in ipairs({...}) do
        table.insert(items, item)
    end
    return { items = items }
end

local function advancedRewards(money, fame, ...)
    local items = {}
    for _, item in ipairs({...}) do
        table.insert(items, item)
    end
    return { money = money, fame = fame, items = items }
end

-- Survivor opening route: 10 linear tutorial missions. No fame, shop, ranking or event.
addMission({ id="surv_intro_01", pathId="survivor", order=1, type="KILL", title="Primeiro Sangue", description="Mate 2 zumbis para provar que consegue se defender no basico.", objectives={kills=2}, rewards=rewardItems({type="Base.BaseballBat", count=1},{type="Base.Money", count=10}) })
addMission({ id="surv_intro_02", pathId="survivor", order=2, type="LOOT", title="Relogios Digitais", description="Entregue 5 relogios digitais encontrados nos corpos dos infectados.", objectives={items={{name="Base.DigitalWatch", count=5, displayItemType="Base.WristWatch_Left_DigitalBlack"}}}, rewards=rewardItems({type="Base.Money", count=20},{type="Base.WaterBottle", count=1}) })
addMission({ id="surv_intro_03", pathId="survivor", order=3, type="LOOT", title="Tecido Rasgado", description="Entregue 10 pedacos de tecido rasgando roupas.", objectives={items={{name="Base.RippedSheets", count=10}}}, rewards=rewardItems({type="Base.Money", count=20},{type="Base.Bag_Schoolbag", count=1}) })
addMission({ id="surv_intro_04", pathId="survivor", order=4, type="KILL", title="Limpeza Inicial", description="Mate 20 zumbis para abrir espaco ao redor do abrigo.", objectives={kills=20}, rewards=rewardItems({type="Base.Money", count=30},{type="Base.HandAxe_Old", count=1},{type="Base.TinnedBeans", count=1}) })
addMission({ id="surv_intro_05", pathId="survivor", order=5, type="KILL", title="Pressao Controlada", description="Mate 30 zumbis e mantenha a rota inicial sob controle.", objectives={kills=30}, rewards=rewardItems({type="Base.Bandage", count=2}) })
addMission({ id="surv_intro_06", pathId="survivor", order=6, type="LOOT", title="Kit de Reparo Simples", description="Entregue 5 gravetos e 5 pedacos de tecido para montar ferramentas basicas.", objectives={items={{name="Base.Twigs", count=5},{name="Base.RippedSheets", count=5}}}, rewards=rewardItems({type="Base.Hammer", count=1}) })
addMission({ id="surv_intro_07", pathId="survivor", order=7, type="KILL", title="Rota de Combate", description="Mate 40 zumbis para consolidar uma rota segura.", objectives={kills=40}, rewards=rewardItems({type="Base.Money", count=30},{type="Base.BaseballBat_Metal", count=1}) })
addMission({ id="surv_intro_08", pathId="survivor", order=8, type="MIXED", title="Panos e Ferramenta", description="Mate 50 zumbis e entregue 15 panos limpos ou sujos.", objectives={kills=50, items={{name="Base.RippedSheets", count=15}}}, rewards=rewardItems({type="Base.Money", count=50},{type="Base.Screwdriver", count=1}) })
addMission({ id="surv_intro_09", pathId="survivor", order=9, type="LOOT", title="Bolsa de Campo", description="Entregue 5 gravetos e 10 pedacos de tecido sujo.", objectives={items={{name="Base.Twigs", count=5},{name="Base.RippedSheetsDirty", count=10}}}, rewards=rewardItems({type="Base.Bag_DuffelBag", count=1}) })
addMission({ id="surv_intro_10", pathId="survivor", order=10, type="KILL", title="Pronto Para Avancar", description="Mate 75 zumbis para concluir a introducao e liberar todas as especializacoes.", objectives={kills=75}, rewards=rewardItems({type="Base.Pistol", count=1},{type="Base.Pistol", count=2}) })

local function addAdvanced(pathId, prefix, typeName, defs)
    for i, def in ipairs(defs) do
        local tier = math.floor((i - 1) / 4) + 1
        local index = ((i - 1) % 4) + 1
        addMission({
            id = def.id or string.format("%s_t%d_%02d", prefix, tier, index),
            pathId = pathId,
            tier = def.tier or tier,
            type = def.type or typeName,
            title = def.title,
            description = def.description,
            objectives = def.objectives,
            rewards = advancedRewards(def.money, def.fame, unpack(def.items or {})),
        })
    end
end

addAdvanced("combatant", "comb", "KILL", {
    { id="comb_t1_01", tier=1, title="Batismo de Sangue", description="Mate 100 zumbis e entregue 10 meias para provar disciplina basica.", type="MIXED", objectives={kills=100, items={{name="Base.Socks_Ankle", count=10}}}, money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.Nightstick", count=1},{type="Base.Bandage", count=1}} },
    { id="comb_t1_02", tier=1, title="Controle de Rua", description="Mate 150 zumbis e entregue 10 brincos de prata encontrados no saque.", type="MIXED", objectives={kills=150, items={{name="Base.Earring_LoopSmall_Silver", count=10}}}, money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.SpearCraftedFireHardened", count=1},{type="Base.PillsBeta", count=1}} },
    { id="comb_t1_03", tier=1, title="Revista dos Corpos", description="Mate 200 zumbis e entregue 20 carteiras recuperadas.", type="MIXED", objectives={kills=200, items={{name="Base.Wallet", count=20}}}, money=30, fame=30, items={{type="Base.Money", count=30},{type="Base.Revolver", count=1},{type="Base.Revolver", count=1}} },
    { id="comb_t1_04", tier=1, title="Relogios da Horda", description="Mate 250 zumbis e entregue 20 relogios analogicos.", type="MIXED", objectives={kills=250, items={{name="Base.WristWatch_Left_ClassicBlack", count=20}}}, money=37, fame=30, items={{type="Base.Money", count=37},{type="Base.Revolver", count=2}} },
    { id="comb_t1_05", tier=1, title="Corte de Horda", description="Mate 500 zumbis e entregue 10 colares de prata.", type="MIXED", objectives={kills=500, items={{name="Base.Necklace_Silver", count=10}}}, money=50, fame=30, items={{type="Base.Money", count=50},{type="Base.Machete", count=1}} },
    { id="comb_t2_01", tier=2, title="Patrulha de Ruptura", description="Mate 600 zumbis e entregue 25 carteiras recuperadas dos corpos.", type="MIXED", objectives={kills=600, items={{name="Base.Wallet", count=25}}}, money=30, fame=50, items={{type="Base.Money", count=30},{type="Base.Pistol", count=2}} },
    { id="comb_t2_02", tier=2, title="Contencao de Bairro", description="Mate 750 zumbis e entregue 25 relogios analogicos recuperados.", type="MIXED", objectives={kills=750, items={{name="Base.WristWatch_Left_ClassicBlack", count=25}}}, money=35, fame=50, items={{type="Base.Money", count=35},{type="Base.Nightstick", count=2}} },
    { id="comb_t2_03", tier=2, title="Linha Vermelha", description="Mate 900 zumbis e entregue 20 colares ou dog tags recuperados.", type="MIXED", objectives={kills=900, items={{name="Base.Necklace_Silver", count=20}}}, money=40, fame=50, items={{type="Base.Money", count=40}} },
    { id="comb_t2_04", tier=2, title="Limpeza de Quarteirao", description="Mate 1100 zumbis e entregue 25 brincos ou joias pequenas de saque.", type="MIXED", objectives={kills=1100, items={{name="Base.Earring_LoopSmall_Silver", count=25}}}, money=45, fame=50, items={{type="Base.Money", count=45},{type="Base.Revolver", count=2}} },
    { id="comb_t2_05", tier=2, title="Operacao Sem Retorno", description="Mate 1400 zumbis e entregue 30 joias variadas recuperadas da horda.", type="MIXED", objectives={kills=1400, items={{name="Base.Necklace_Gold", count=30}}}, money=50, fame=50, items={{type="Base.Money", count=50}} },
    { id="comb_t3_01", tier=3, title="Exterminio de Elite", description="Mate 2000 zumbis e entregue 30 relogios analogicos saqueados. A horda nao tem mais onde se esconder.", type="MIXED", objectives={kills=2000, items={{name="Base.WristWatch_Left_ClassicBlack", count=30}}}, money=60, fame=80, items={{type="Base.Money", count=60},{type="Base.Machete", count=1},{type="Base.Pistol", count=1}} },
    { id="comb_t3_02", tier=3, title="Cacada Sem Quartel", description="Mate 2500 zumbis e entregue 30 colares recuperados da horda. Cada colar representa uma vitoria.", type="MIXED", objectives={kills=2500, items={{name="Base.Necklace_Silver", count=30}}}, money=65, fame=80, items={{type="Base.Money", count=65},{type="Base.Pistol", count=2}} },
    { id="comb_t3_03", tier=3, title="Batalhao de Purgacao", description="Mate 3000 zumbis e entregue 25 joias de ouro como trofeus de combate.", type="MIXED", objectives={kills=3000, items={{name="Base.Necklace_Gold", count=25}}}, money=75, fame=80, items={{type="Base.Money", count=75}} },
    { id="comb_t3_04", tier=3, title="Operacao Muro de Ferro", description="Mate 4000 zumbis e entregue 40 carteiras como prova de dominio territorial.", type="MIXED", objectives={kills=4000, items={{name="Base.Wallet", count=40}}}, money=87, fame=80, items={{type="Base.Money", count=87},{type="Base.Revolver", count=2}} },
    { id="comb_t3_05", tier=3, title="Lenda do Campo de Batalha", description="Mate 5000 zumbis, entregue 30 brincos e 30 colares de ouro. Sua reputacao supera qualquer sobrevivente.", type="MIXED", objectives={kills=5000, items={{name="Base.Earring_LoopSmall_Silver", count=30},{name="Base.Necklace_Gold", count=30}}}, money=100, fame=80, items={{type="Base.Money", count=100}} },
    { id="comb_t4_01", tier=4, title="Cerco Final", description="Mate 6000 zumbis e entregue 50 carteiras para registrar a limpeza da zona.", type="MIXED", objectives={kills=6000, items={{name="Base.Wallet", count=50}}}, money=120, fame=120, items={{type="Base.Money", count=60},{type="Base.Machete", count=1}} },
    { id="comb_t4_02", tier=4, title="Trofeus da Horda", description="Mate 6500 zumbis e entregue 40 colares de ouro recuperados da horda.", type="MIXED", objectives={kills=6500, items={{name="Base.Necklace_Gold", count=40}}}, money=135, fame=130, items={{type="Base.Money", count=70}} },
    { id="comb_t4_03", tier=4, title="Patrulha de Elite", description="Mate 5500 zumbis e entregue 50 relogios analogicos como prova de varredura.", type="MIXED", objectives={kills=5500, items={{name="Base.WristWatch_Left_ClassicBlack", count=50}}}, money=150, fame=140, items={{type="Base.Money", count=80},{type="Base.Revolver", count=2}} },
    { id="comb_t4_04", tier=4, title="Varredura Sangrenta", description="Mate 7000 zumbis e entregue 40 brincos ou joias pequenas de saque.", type="MIXED", objectives={kills=7000, items={{name="Base.Earring_LoopSmall_Silver", count=40}}}, money=165, fame=150, items={{type="Base.Money", count=90}} },
    { id="comb_t4_05", tier=4, title="Lenda Armada", description="Mate 8000 zumbis e entregue 50 colares de prata e 50 carteiras.", type="MIXED", objectives={kills=8000, items={{name="Base.Necklace_Silver", count=50},{name="Base.Wallet", count=50}}}, money=180, fame=160, items={{type="Base.Money", count=100}} },
    { id="comb_t5_01", tier=5, title="Exterminio Absoluto", description="Mate 8500 zumbis e entregue 50 carteiras recuperadas dos corpos. A zona esta praticamente limpa.", type="MIXED", objectives={kills=8500, items={{name="Base.Wallet", count=50}}}, money=190, fame=180, items={{type="Base.Money", count=105},{type="Base.Machete", count=1},{type="Base.9mmClip", count=2}} },
    { id="comb_t5_02", tier=5, title="Cacador Supremo", description="Mate 9000 zumbis e entregue 55 relogios analogicos como prova de sua cacada implacavel.", type="MIXED", objectives={kills=9000, items={{name="Base.WristWatch_Left_ClassicBlack", count=55}}}, money=210, fame=190, items={{type="Base.Money", count=115},{type="Base.Revolver", count=1},{type="Base.45Clip", count=2}} },
    { id="comb_t5_03", tier=5, title="Executor da Horda", description="Mate 9500 zumbis e entregue 55 colares de ouro recuperados da carnificina.", type="MIXED", objectives={kills=9500, items={{name="Base.Necklace_Gold", count=55}}}, money=230, fame=205, items={{type="Base.Money", count=130},{type="Base.Pistol", count=2},{type="Base.556Box", count=1}} },
    { id="comb_t5_04", tier=5, title="Muralha Viva", description="Mate 10500 zumbis e entregue 60 brincos ou joias pequenas de saque para sustentar a linha de frente.", type="MIXED", objectives={kills=10500, items={{name="Base.Earring_LoopSmall_Silver", count=60}}}, money=250, fame=215, items={{type="Base.Money", count=140},{type="Base.Sword", count=1},{type="Base.308Box", count=1}} },
    { id="comb_t5_05", tier=5, title="Lenda Definitiva", description="Mate 11500 zumbis e entregue 60 colares de prata e 40 carteiras para encerrar a saga do combatente.", type="MIXED", objectives={kills=11500, items={{name="Base.Necklace_Silver", count=60},{name="Base.Wallet", count=40}}}, money=270, fame=230, items={{type="Base.Money", count=150},{type="Base.Sword", count=1},{type="Base.Machete", count=1}} },
})

addAdvanced("fazendeiro", "farm", "LOOT", {
    { id="faz_t1_01", tier=1, title="Isca da Terra", description="Entregue 2 minhocas para provar paciencia no trabalho de campo.", type="LOOT", objectives={items={{name="Base.Worm", count=2}}}, money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.HuntingKnife", count=1}} },
    { id="faz_t1_02", tier=1, title="Coleta de Grilos", description="Entregue 5 grilos para reforcar o estoque de iscas.", type="LOOT", objectives={items={{name="Base.Cricket", count=5}}}, money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.Shovel", count=1}} },
    { id="faz_t1_03", tier=1, title="Corte de Grama", description="Entregue 50 unidades de grama para alimentar a producao rural.", type="LOOT", objectives={items={{name="Base.GrassTuft", count=50}}}, money=30, fame=30, items={{type="Base.Money", count=30},{type="Base.FishingRod", count=1}} },
    { id="faz_t1_04", tier=1, title="Reserva de Feno", description="Entregue 50 fenos para preparar suprimentos de fazenda.", type="LOOT", objectives={items={{name="Base.HayTuft", count=50}}}, money=37, fame=30, items={{type="Base.Money", count=37},{type="Base.Carrots", count=1},{type="Base.GrassTuft", count=1}} },
    { id="faz_t1_05", tier=1, title="Armadilhas do Campo", description="Entregue 10 varetas simples para montar armadilhas de sobrevivencia.", type="LOOT", objectives={items={{name="Base.Twigs", count=10}}}, money=50, fame=30, items={{type="Base.Money", count=50},{type="Base.TrapBox", count=1},{type="Base.TrapStick", count=1}} },
    { id="faz_t2_01", tier=2, title="Solo Vivo", description="Entregue 20 unidades de esterco para recuperar a fertilidade das hortas.", type="LOOT", objectives={items={{name="Base.Dung_Chicken", count=20}}}, money=30, fame=50, items={{type="Base.Money", count=30},{type="Base.Fertilizer", count=2}} },
    { id="faz_t2_02", tier=2, title="Adubo Preparado", description="Entregue 10 fertilizantes para preparar uma producao estavel.", type="LOOT", objectives={items={{name="Base.Fertilizer", count=10}}}, money=35, fame=50, items={{type="Base.Money", count=35},{type="Base.FishingLine", count=2}} },
    { id="faz_t2_03", tier=2, title="Colheita de Mercado", description="Entregue 30 tomates e/ou cenouras para abastecer a cozinha coletiva.", type="LOOT", objectives={items={{name="Base.Tomato", count=30}}}, money=40, fame=50, items={{type="Base.Money", count=40},{type="Base.Salt", count=2},{type="Base.Salt", count=1}} },
    { id="faz_t2_04", tier=2, title="Manteiga e Penas", description="Entregue 2 manteigas e 25 penas para apoiar a producao rural avancada.", type="LOOT", objectives={items={{name="Base.Butter", count=2},{name="Base.ChickenFeather", count=25}}}, money=45, fame=50, items={{type="Base.Money", count=45},{type="Base.SheepElectricShears", count=1}} },
    { id="faz_t2_05", tier=2, title="Producao Rural Completa", description="Entregue esterco, fertilizante e 40 tomates e/ou cenouras para fechar o ciclo de producao.", type="LOOT", objectives={items={{name="Base.Dung_Cow", count=10},{name="Base.Fertilizer", count=10},{name="Base.Tomato", count=40}}}, money=50, fame=50, items={{type="Base.Money", count=50},{type="Base.Butter", count=2}} },
    { id="faz_t3_01", tier=3, title="Reserva de Fertilizante", description="Entregue 15 fertilizantes para sustentar a producao intensiva das hortas.", type="LOOT", objectives={items={{name="Base.Fertilizer", count=15}}}, money=60, fame=80, items={{type="Base.Money", count=60},{type="Base.Butter", count=3}} },
    { id="faz_t3_02", tier=3, title="Producao de Laticinio", description="Entregue 5 manteigas e 10 queijos para consolidar a cadeia de producao de laticinio.", type="LOOT", objectives={items={{name="Base.Butter", count=5},{name="Base.Cheese", count=10}}}, money=65, fame=80, items={{type="Base.Money", count=65},{type="Base.Butter", count=3},{type="Base.SheepElectricShears", count=1}} },
    { id="faz_t3_03", tier=3, title="Colheita Abundante", description="Entregue 60 tomates e/ou cenouras para abastecer a comunidade por semanas.", type="LOOT", objectives={items={{name="Base.Tomato", count=60}}}, money=75, fame=80, items={{type="Base.Money", count=75},{type="Base.Fertilizer", count=5},{type="Base.Salt", count=3}} },
    { id="faz_t3_04", tier=3, title="Ciclo Completo de Criacao", description="Entregue esterco variado, penas e manteiga para fechar o ciclo completo de criacao animal.", type="LOOT", objectives={items={{name="Base.Dung_Chicken", count=30},{name="Base.ChickenFeather", count=50},{name="Base.Butter", count=3}}}, money=87, fame=80, items={{type="Base.Money", count=87},{type="Base.Butter", count=2},{type="Base.Butter", count=2}} },
    { id="faz_t3_05", tier=3, title="Fazenda Autossuficiente", description="Entregue manteiga, queijo, esterco e 40 tomates e/ou cenouras para demonstrar uma operacao rural completamente autossuficiente.", type="LOOT", objectives={items={{name="Base.Butter", count=3},{name="Base.Cheese", count=10},{name="Base.Dung_Cow", count=20},{name="Base.Tomato", count=40}}}, money=100, fame=80, items={{type="Base.Money", count=100},{type="Base.Fertilizer", count=5},{type="Base.Butter", count=3}} },
    { id="faz_t4_01", tier=4, title="Celeiro Completo", description="Entregue 80 tomates e/ou cenouras e 50 fenos para abastecer o celeiro.", type="LOOT", objectives={items={{name="Base.Tomato", count=80},{name="Base.HayTuft", count=50}}}, money=120, fame=120, items={{type="Base.Money", count=60},{type="Base.Fertilizer", count=4}} },
    { id="faz_t4_02", tier=4, title="Ciclo Animal Avancado", description="Entregue 50 estercos variados, 80 penas e 5 manteigas.", type="LOOT", objectives={items={{name="Base.Dung_Chicken", count=50},{name="Base.ChickenFeather", count=80},{name="Base.Butter", count=5}}}, money=135, fame=130, items={{type="Base.Money", count=70},{type="Base.Butter", count=2}} },
    { id="faz_t4_03", tier=4, title="Reserva de Campo", description="Entregue 80 tufos de grama, 40 minhocas e 20 fertilizantes.", type="LOOT", objectives={items={{name="Base.GrassTuft", count=80},{name="Base.Worm", count=40},{name="Base.Fertilizer", count=20}}}, money=150, fame=140, items={{type="Base.Money", count=80},{type="Base.FishingLine", count=3}} },
    { id="faz_t4_04", tier=4, title="Producao Rural Elite", description="Entregue 10 manteigas, 15 queijos e 40 estercos variados.", type="LOOT", objectives={items={{name="Base.Butter", count=10},{name="Base.Cheese", count=15},{name="Base.Dung_Cow", count=40}}}, money=165, fame=150, items={{type="Base.Money", count=90},{type="Base.Fertilizer", count=6}} },
    { id="faz_t4_05", tier=4, title="Autossuficiencia Total", description="Entregue tomates ou cenouras, fertilizante, feno, penas e manteiga para fechar a producao.", type="LOOT", objectives={items={{name="Base.Tomato", count=100},{name="Base.Fertilizer", count=25},{name="Base.HayTuft", count=70},{name="Base.ChickenFeather", count=80},{name="Base.Butter", count=10}}}, money=180, fame=160, items={{type="Base.Money", count=100},{type="Base.Fertilizer", count=8},{type="Base.Butter", count=3}} },
    { id="faz_t5_01", tier=5, title="Colheita Suprema", description="Entregue 120 tomates e/ou cenouras e 80 fenos para garantir o abastecimento definitivo.", type="LOOT", objectives={items={{name="Base.Tomato", count=120},{name="Base.HayTuft", count=80}}}, money=190, fame=180, items={{type="Base.Money", count=105},{type="Base.Fertilizer", count=6}} },
    { id="faz_t5_02", tier=5, title="Criacao Animal Definitiva", description="Entregue 65 estercos variados, 100 penas e 15 manteigas para consolidar a maior fazenda da regiao.", type="LOOT", objectives={items={{name="Base.Dung_Chicken", count=65},{name="Base.ChickenFeather", count=100},{name="Base.Butter", count=15}}}, money=210, fame=190, items={{type="Base.Money", count=115},{type="Base.Butter", count=3}} },
    { id="faz_t5_03", tier=5, title="Reserva Rural Total", description="Entregue 100 tufos de grama, 55 minhocas e 30 fertilizantes para uma reserva de campo sem precedentes.", type="LOOT", objectives={items={{name="Base.GrassTuft", count=100},{name="Base.Worm", count=55},{name="Base.Fertilizer", count=30}}}, money=230, fame=205, items={{type="Base.Money", count=130},{type="Base.FishingLine", count=4}} },
    { id="faz_t5_04", tier=5, title="Imperio dos Laticinios", description="Entregue 15 manteigas, 20 queijos e 55 estercos variados para dominar a producao de laticinios.", type="LOOT", objectives={items={{name="Base.Butter", count=15},{name="Base.Cheese", count=20},{name="Base.Dung_Cow", count=55}}}, money=250, fame=215, items={{type="Base.Money", count=140},{type="Base.SheepElectricShears", count=1}} },
    { id="faz_t5_05", tier=5, title="Fazenda Lendaria", description="Entregue tomates ou cenouras, fertilizante, feno, penas e manteiga em quantidade recorde para fechar o legado do fazendeiro.", type="LOOT", objectives={items={{name="Base.Tomato", count=140},{name="Base.Fertilizer", count=35},{name="Base.HayTuft", count=90},{name="Base.ChickenFeather", count=110},{name="Base.Butter", count=18}}}, money=270, fame=230, items={{type="Base.Money", count=150},{type="Base.Fertilizer", count=10},{type="Base.SheepElectricShears", count=1}} },
})

addAdvanced("artesao", "art", "LOOT", {
    { id="art_t1_01", tier=1, title="Lascas de Pedra", description="Entregue 10 pedras lascadas para o preparo de ferramentas brutas.", type="LOOT", objectives={items={{name="Base.SharpedStone", count=10}}}, money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.ClubHammer", count=1}} },
    { id="art_t1_02", tier=1, title="Mudas de Reflorestamento", description="Entregue 10 mudas para manter o ciclo de materia-prima da construcao.", type="LOOT", objectives={items={{name="Base.Sapling", count=10}}}, money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.Gloves_MetalScrapArmour", count=1}} },
    { id="art_t1_03", tier=1, title="Fio e Afiacao", description="Entregue 5 pedras de amolar improvisadas para manutencao de corte.", type="LOOT", objectives={items={{name="Base.Whetstone", count=5}}}, money=30, fame=30, items={{type="Base.Money", count=30},{type="Base.Apron_Leather", count=1}} },
    { id="art_t1_04", tier=1, title="Nodulos de Silex", description="Entregue 5 silex para avancar a forja de campo.", type="LOOT", objectives={items={{name="Base.FlintNodule", count=5}}}, money=37, fame=30, items={{type="Base.Money", count=37},{type="Base.PickAxe", count=1}} },
    { id="art_t1_05", tier=1, title="Combustivel de Forja", description="Entregue 20 carvoes vegetais para alimentar os trabalhos pesados.", type="LOOT", objectives={items={{name="Base.Charcoal", count=20}}}, money=50, fame=30, items={{type="Base.Money", count=50},{type="Base.Tongs", count=1}} },
    { id="art_t2_01", tier=2, title="Triagem de Metais", description="Entregue 30 sucatas de aluminio, ferro ou cobre para separar material de oficina.", type="LOOT", objectives={items={{name="Base.AluminumScrap", count=30}}}, money=30, fame=50, items={{type="Base.Money", count=30},{type="Base.WeldingMask", count=1}} },
    { id="art_t2_02", tier=2, title="Pulseiras de Ferro", description="Entregue 12 pulseiras ou bandas de ferro para reaproveitamento na forja.", type="LOOT", objectives={items={{name="Base.IronBand", count=12}}}, money=35, fame=50, items={{type="Base.Money", count=35},{type="Base.IronBar", count=1}} },
    { id="art_t2_03", tier=2, title="Fragmentos Leves", description="Entregue 30 fragmentos de aluminio para trabalhos de reparo fino.", type="LOOT", objectives={items={{name="Base.AluminumFragments", count=30}}}, money=40, fame=50, items={{type="Base.Money", count=40},{type="Base.SteelBarQuarter", count=2}} },
    { id="art_t2_04", tier=2, title="Pedacos de Aco", description="Entregue 12 pedacos de aco para preparar reforcos de equipamento.", type="LOOT", objectives={items={{name="Base.SteelPiece", count=12}}}, money=45, fame=50, items={{type="Base.Money", count=45}} },
    { id="art_t2_05", tier=2, title="Cabos de Oficina", description="Entregue 10 cabos curtos e 5 cabos longos para montar ferramentas reforcadas.", type="LOOT", objectives={items={{name="Base.Handle", count=10},{name="Base.LongHandle", count=5}}}, money=50, fame=50, items={{type="Base.Money", count=50},{type="Base.SteelBar", count=1}} },
    { id="art_t3_01", tier=3, title="Forja de Precisao", description="Entregue 20 pedacos de aco e 15 barras de ferro para producao de ferramentas de alto nivel.", type="LOOT", objectives={items={{name="Base.SteelPiece", count=20},{name="Base.IronBar", count=15}}}, money=60, fame=80, items={{type="Base.Money", count=60},{type="Base.SteelBar", count=2}} },
    { id="art_t3_02", tier=3, title="Liga de Metais Raros", description="Entregue 30 sucatas de cobre, 30 de aluminio e 5 barras de aco para ligas avancadas.", type="LOOT", objectives={items={{name="Base.CopperScrap", count=30},{name="Base.AluminumScrap", count=30},{name="Base.SteelBar", count=5}}}, money=65, fame=80, items={{type="Base.Money", count=65},{type="Base.SteelBar", count=3}} },
    { id="art_t3_03", tier=3, title="Equipamento de Protecao Total", description="Entregue 20 pedacos de aco, 15 barras de aco e 30 fitas adesivas para fabricar armaduras.", type="LOOT", objectives={items={{name="Base.SteelPiece", count=20},{name="Base.SteelBar", count=15},{name="Base.DuctTape", count=30}}}, money=75, fame=80, items={{type="Base.Money", count=75}} },
    { id="art_t3_04", tier=3, title="Mestre dos Metais", description="Entregue 20 barras de ferro, 10 barras de aco e 10 cabos longos para provar maestria da forja.", type="LOOT", objectives={items={{name="Base.IronBar", count=20},{name="Base.SteelBar", count=10},{name="Base.LongHandle", count=10}}}, money=87, fame=80, items={{type="Base.Money", count=87}} },
    { id="art_t3_05", tier=3, title="Lenda da Oficina", description="Entregue barras de aco, silex, pedras de amolar e fragmentos de aluminio numa entrega final de mestrado.", type="LOOT", objectives={items={{name="Base.SteelBar", count=15},{name="Base.FlintNodule", count=10},{name="Base.Whetstone", count=10},{name="Base.AluminumFragments", count=40}}}, money=100, fame=80, items={{type="Base.Money", count=100}} },
    { id="art_t4_01", tier=4, title="Forja Superior", description="Entregue 30 barras de aco e 30 pedacos de aco para producao superior.", type="LOOT", objectives={items={{name="Base.SteelBar", count=30},{name="Base.SteelPiece", count=30}}}, money=120, fame=120, items={{type="Base.Money", count=60}} },
    { id="art_t4_02", tier=4, title="Arsenal Reforcado", description="Entregue 20 nodulos de silex, 20 pedras de amolar e 80 carvoes vegetais.", type="LOOT", objectives={items={{name="Base.FlintNodule", count=20},{name="Base.Whetstone", count=20},{name="Base.Charcoal", count=80}}}, money=135, fame=130, items={{type="Base.Money", count=70},{type="Base.SteelBar", count=3}} },
    { id="art_t4_03", tier=4, title="Oficina Blindada", description="Entregue 40 chapas de metal, 20 macaricos e 50 fitas adesivas.", type="LOOT", objectives={items={{name="Base.SheetMetal", count=40},{name="Base.BlowTorch", count=20},{name="Base.DuctTape", count=50}}}, money=150, fame=140, items={{type="Base.Money", count=80}} },
    { id="art_t4_04", tier=4, title="Liga Industrial", description="Entregue 50 sucatas de aluminio, ferro ou cobre e 20 barras de ferro.", type="LOOT", objectives={items={{name="Base.AluminumScrap", count=50},{name="Base.IronBar", count=20}}}, money=165, fame=150, items={{type="Base.Money", count=90},{type="Base.SteelBar", count=4}} },
    { id="art_t4_05", tier=4, title="Mestre da Forja", description="Entregue barras de aco, barras de ferro, cabos longos, silex e fitas adesivas.", type="LOOT", objectives={items={{name="Base.SteelBar", count=35},{name="Base.IronBar", count=30},{name="Base.LongHandle", count=15},{name="Base.FlintNodule", count=25},{name="Base.DuctTape", count=60}}}, money=180, fame=160, items={{type="Base.Money", count=100}} },
    { id="art_t5_01", tier=5, title="Forja Lendaria", description="Entregue 45 barras de aco e 40 pedacos de aco para atingir o auge da producao metalurgica.", type="LOOT", objectives={items={{name="Base.SteelBar", count=45},{name="Base.SteelPiece", count=40}}}, money=190, fame=180, items={{type="Base.Money", count=105},{type="Base.SteelBar", count=2}} },
    { id="art_t5_02", tier=5, title="Arsenal Definitivo", description="Entregue 30 nodulos de silex, 25 pedras de amolar e 100 carvoes vegetais para um arsenal sem igual.", type="LOOT", objectives={items={{name="Base.FlintNodule", count=30},{name="Base.Whetstone", count=25},{name="Base.Charcoal", count=100}}}, money=210, fame=190, items={{type="Base.Money", count=115},{type="Base.Whetstone", count=2}} },
    { id="art_t5_03", tier=5, title="Blindagem Total", description="Entregue 55 chapas de metal, 25 macaricos e 70 fitas adesivas para blindar toda a comunidade.", type="LOOT", objectives={items={{name="Base.SheetMetal", count=55},{name="Base.BlowTorch", count=25},{name="Base.DuctTape", count=70}}}, money=230, fame=205, items={{type="Base.Money", count=130},{type="Base.IronBar", count=3}} },
    { id="art_t5_04", tier=5, title="Liga Suprema", description="Entregue 65 sucatas de aluminio, ferro ou cobre e 35 barras de ferro para a liga mais resistente ja forjada.", type="LOOT", objectives={items={{name="Base.AluminumScrap", count=65},{name="Base.IronBar", count=35}}}, money=250, fame=215, items={{type="Base.Money", count=140},{type="Base.SteelBar", count=4}} },
    { id="art_t5_05", tier=5, title="Grao-Mestre da Forja", description="Entregue barras de aco, barras de ferro, cabos longos, silex e fitas adesivas em quantidade lendaria.", type="LOOT", objectives={items={{name="Base.SteelBar", count=50},{name="Base.IronBar", count=40},{name="Base.LongHandle", count=20},{name="Base.FlintNodule", count=35},{name="Base.DuctTape", count=80}}}, money=270, fame=230, items={{type="Base.Money", count=150},{type="Base.SteelBar", count=3}} },

})

addAdvanced("construtor", "cons", "LOOT", {
    { id="cons_t1_01", tier=1, title="Madeira Bruta", description="Entregue 5 galhos grandes para iniciar os trabalhos de construcao.", type="LOOT", objectives={items={{name="Base.LargeBranch", count=5}}}, money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.Saw", count=1}} },
    { id="cons_t1_02", tier=1, title="Base de Pedra", description="Entregue 10 pedras simples para reforcar a estrutura.", type="LOOT", objectives={items={{name="Base.LargeStone", count=10}}}, money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.NailsBox", count=1}} },
    { id="cons_t1_03", tier=1, title="Carga Pesada", description="Entregue 5 troncos para manter o estoque de obra.", type="LOOT", objectives={items={{name="Base.Log", count=5}}}, money=30, fame=30, items={{type="Base.Money", count=30},{type="Base.Axe", count=1}} },
    { id="cons_t1_04", tier=1, title="Lenha de Reserva", description="Entregue 20 lenhas para producao e manutencao do canteiro.", type="LOOT", objectives={items={{name="Base.Firewood", count=20}}}, money=37, fame=30, items={{type="Base.Money", count=37},{type="Base.PipeWrench", count=1}} },
    { id="cons_t1_05", tier=1, title="Barro de Fundacao", description="Entregue 10 argilas para finalizar as bases da construcao.", type="LOOT", objectives={items={{name="Base.Clay", count=10}}}, money=50, fame=30, items={{type="Base.Money", count=50},{type="Base.Sledgehammer", count=1}} },
    { id="cons_t2_01", tier=2, title="Forno de Tijolos", description="Entregue 30 tijolos de barro para iniciar construcoes mais resistentes.", type="LOOT", objectives={items={{name="Base.ClayBrick", count=30}}}, money=30, fame=50, items={{type="Base.Money", count=30},{type="Base.MasonsChisel", count=1}} },
    { id="cons_t2_02", tier=2, title="Blocos de Alvenaria", description="Entregue 15 blocos de pedra para reforcar estruturas do abrigo.", type="LOOT", objectives={items={{name="Base.StoneBlock", count=15}}}, money=35, fame=50, items={{type="Base.Money", count=35},{type="Base.ScrewsBox", count=1}} },
    { id="cons_t2_03", tier=2, title="Telhado de Barro", description="Entregue 30 telhas de barro para ampliar a cobertura das construcoes.", type="LOOT", objectives={items={{name="Base.ClayTile", count=30}}}, money=40, fame=50, items={{type="Base.Money", count=40},{type="Base.PlasterPowder", count=2}} },
    { id="cons_t2_04", tier=2, title="Acabamento Interno", description="Entregue 5 sacos de gesso e 3 colas de papel de parede para acabamento.", type="LOOT", objectives={items={{name="Base.PlasterPowder", count=5},{name="Base.WallpaperPastePowder", count=3}}}, money=45, fame=50, items={{type="Base.Money", count=45},{type="Base.PaintWhite", count=1}} },
    { id="cons_t2_05", tier=2, title="Obra de Segunda Linha", description="Entregue tijolos, blocos de pedra e telhas para completar uma obra avancada.", type="LOOT", objectives={items={{name="Base.ClayBrick", count=20},{name="Base.StoneBlock", count=10},{name="Base.ClayTile", count=20}}}, money=50, fame=50, items={{type="Base.Money", count=50},{type="Base.ScrewsBox", count=2}} },
    { id="cons_t3_01", tier=3, title="Fundacao de Concreto", description="Entregue 20 sacos de cimento e 15 blocos de pedra para comecar estruturas permanentes.", type="LOOT", objectives={items={{name="Base.ConcretePowder", count=20},{name="Base.StoneBlock", count=15}}}, money=60, fame=80, items={{type="Base.Money", count=60},{type="Base.MasonsChisel", count=2},{type="Base.ScrewsBox", count=2}} },
    { id="cons_t3_02", tier=3, title="Revestimento Avancado", description="Entregue 20 sacos de gesso, 10 tintas brancas e 5 papeis de parede para acabamento de elite.", type="LOOT", objectives={items={{name="Base.PlasterPowder", count=20},{name="Base.PaintWhite", count=10},{name="Base.WallpaperPastePowder", count=5}}}, money=65, fame=80, items={{type="Base.Money", count=65},{type="Base.PaintWhite", count=2}} },
    { id="cons_t3_03", tier=3, title="Expansao do Acampamento", description="Entregue 40 tijolos de barro, 20 telhas e 10 sacos de cimento para ampliar o abrigo principal.", type="LOOT", objectives={items={{name="Base.ClayBrick", count=40},{name="Base.ClayTile", count=20},{name="Base.ConcretePowder", count=10}}}, money=75, fame=80, items={{type="Base.Money", count=75},{type="Base.Sledgehammer", count=1},{type="Base.ScrewsBox", count=3}} },
    { id="cons_t3_04", tier=3, title="Torre de Observacao", description="Entregue 10 troncos, 20 tabuas e 20 caixas de parafusos para construir uma torre de vigilancia.", type="LOOT", objectives={items={{name="Base.Log", count=10},{name="Base.Plank", count=20},{name="Base.ScrewsBox", count=20}}}, money=87, fame=80, items={{type="Base.Money", count=87},{type="Base.NailsBox", count=3},{type="Base.ScrewsBox", count=2}} },
    { id="cons_t3_05", tier=3, title="Fortaleza Completa", description="Entregue cimento, blocos de pedra, tijolos e troncos para completar a construcao definitiva da fortaleza.", type="LOOT", objectives={items={{name="Base.ConcretePowder", count=30},{name="Base.StoneBlock", count=20},{name="Base.ClayBrick", count=30},{name="Base.Log", count=15}}}, money=100, fame=80, items={{type="Base.Money", count=100},{type="Base.Sledgehammer", count=1},{type="Base.PipeWrench", count=1}} },
    { id="cons_t4_01", tier=4, title="Bastiao de Pedra", description="Entregue 40 blocos de pedra e 60 tijolos de barro para erguer um bastiao.", type="LOOT", objectives={items={{name="Base.StoneBlock", count=40},{name="Base.ClayBrick", count=60}}}, money=120, fame=120, items={{type="Base.Money", count=60},{type="Base.MasonsChisel", count=2}} },
    { id="cons_t4_02", tier=4, title="Muralha Reforcada", description="Entregue 80 tabuas, 30 caixas de pregos e 20 troncos para reforcar a muralha.", type="LOOT", objectives={items={{name="Base.Plank", count=80},{name="Base.NailsBox", count=30},{name="Base.Log", count=20}}}, money=135, fame=130, items={{type="Base.Money", count=70},{type="Base.ScrewsBox", count=3}} },
    { id="cons_t4_03", tier=4, title="Obra Permanente", description="Entregue 30 sacos de cimento, 30 blocos de pedra e 30 argilas.", type="LOOT", objectives={items={{name="Base.ConcretePowder", count=30},{name="Base.StoneBlock", count=30},{name="Base.Clay", count=30}}}, money=150, fame=140, items={{type="Base.Money", count=80},{type="Base.PaintWhite", count=2}} },
    { id="cons_t4_04", tier=4, title="Torre Fortificada", description="Entregue 20 troncos, 80 tabuas e 30 caixas de parafusos para uma torre fortificada.", type="LOOT", objectives={items={{name="Base.Log", count=20},{name="Base.Plank", count=80},{name="Base.ScrewsBox", count=30}}}, money=165, fame=150, items={{type="Base.Money", count=90},{type="Base.NailsBox", count=4}} },
    { id="cons_t4_05", tier=4, title="Fortaleza do Abrigo", description="Entregue cimento, tijolos, blocos de pedra, telhas e troncos para concluir a fortaleza.", type="LOOT", objectives={items={{name="Base.ConcretePowder", count=40},{name="Base.ClayBrick", count=70},{name="Base.StoneBlock", count=50},{name="Base.ClayTile", count=40},{name="Base.Log", count=25}}}, money=180, fame=160, items={{type="Base.Money", count=100},{type="Base.Sledgehammer", count=1},{type="Base.PipeWrench", count=1}} },
    { id="cons_t5_01", tier=5, title="Bastiao Supremo", description="Entregue 60 blocos de pedra e 100 tijolos de barro para erguer o maior bastiao ja construido.", type="LOOT", objectives={items={{name="Base.StoneBlock", count=60},{name="Base.ClayBrick", count=100}}}, money=190, fame=180, items={{type="Base.Money", count=105},{type="Base.MasonsChisel", count=2}} },
    { id="cons_t5_02", tier=5, title="Muralha Definitiva", description="Entregue 100 tabuas, 40 caixas de pregos e 30 troncos para completar a muralha definitiva.", type="LOOT", objectives={items={{name="Base.Plank", count=100},{name="Base.NailsBox", count=40},{name="Base.Log", count=30}}}, money=210, fame=190, items={{type="Base.Money", count=115},{type="Base.ScrewsBox", count=4}} },
    { id="cons_t5_03", tier=5, title="Obra Eterna", description="Entregue 50 sacos de cimento, 60 blocos de pedra e 40 argilas para uma construcao feita para durar geracoes.", type="LOOT", objectives={items={{name="Base.ConcretePowder", count=50},{name="Base.StoneBlock", count=60},{name="Base.Clay", count=40}}}, money=230, fame=205, items={{type="Base.Money", count=130},{type="Base.PaintWhite", count=3}} },
    { id="cons_t5_04", tier=5, title="Torre Inabalavel", description="Entregue 35 troncos, 100 tabuas e 40 caixas de parafusos para a torre mais fortificada ja erguida.", type="LOOT", objectives={items={{name="Base.Log", count=35},{name="Base.Plank", count=100},{name="Base.ScrewsBox", count=40}}}, money=250, fame=215, items={{type="Base.Money", count=140},{type="Base.NailsBox", count=5}} },
    { id="cons_t5_05", tier=5, title="Fortaleza Eterna", description="Entregue cimento, tijolos, blocos de pedra, telhas e troncos em quantidade recorde para concluir a fortaleza definitiva.", type="LOOT", objectives={items={{name="Base.ConcretePowder", count=60},{name="Base.ClayBrick", count=110},{name="Base.StoneBlock", count=80},{name="Base.ClayTile", count=60},{name="Base.Log", count=40}}}, money=270, fame=230, items={{type="Base.Money", count=150},{type="Base.Sledgehammer", count=1},{type="Base.PipeWrench", count=1}} },

})

addAdvanced("engenheiro", "eng", "LOOT", {
    { id="eng_t1_01", tier=1, title="Circuitos Quebrados", description="Entregue 10 sucatas eletronicas para triagem de componentes.", type="LOOT", objectives={items={{name="Base.ElectronicsScrap", count=10}}}, money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.Screwdriver", count=1}} },
    { id="eng_t1_02", tier=1, title="Metal de Oficina", description="Entregue 15 sucatas de metal para reaproveitamento tecnico.", type="LOOT", objectives={items={{name="Base.ScrapMetal", count=15}}}, money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.Ratchet", count=1}} },
    { id="eng_t1_03", tier=1, title="Quartos de Barra", description="Entregue 5 unidades de 1/4 de barra (ferro ou aco) para forja.", type="LOOT", objectives={items={{name="Base.IronBarQuarter;Base.SteelBarQuarter", count=5}}}, money=30, fame=30, items={{type="Base.Money", count=30},{type="Base.EngineParts", count=5}} },
    { id="eng_t1_04", tier=1, title="Fixadores de Campo", description="Entregue 20 porcas e parafusos para manutencao estrutural.", type="LOOT", objectives={items={{name="Base.NutsBolts", count=20}}}, money=37, fame=30, items={{type="Base.Money", count=37},{type="Base.TirePump", count=1}} },
    { id="eng_t1_05", tier=1, title="Tubulacao de Suporte", description="Entregue 5 canos de metal para reparos pesados.", type="LOOT", objectives={items={{name="Base.MetalPipe", count=5}}}, money=50, fame=30, items={{type="Base.Money", count=50},{type="Base.Jack", count=1}} },
    { id="eng_t2_01", tier=2, title="Componentes Condutores", description="Entregue 30 sucatas de aluminio, ferro ou cobre para trabalhos eletricos.", type="LOOT", objectives={items={{name="Base.AluminumScrap", count=30}}}, money=30, fame=50, items={{type="Base.Money", count=30},{type="Base.CarBatteryCharger", count=1}} },
    { id="eng_t2_02", tier=2, title="Borracha Recuperada", description="Entregue 25 pedacos de pneu para reparar a frota.", type="LOOT", objectives={items={{name="Base.TirePiece", count=25}}}, money=35, fame=50, items={{type="Base.Money", count=35},{type="Base.TirePiece", count=1}} },
    { id="eng_t2_03", tier=2, title="Rede Eletrica", description="Entregue 20 lampadas e 20 sucatas eletronicas para manutencao da rede.", type="LOOT", objectives={items={{name="Base.LightBulb", count=20},{name="Base.ElectronicsScrap", count=20}}}, money=40, fame=50, items={{type="Base.Money", count=40},{type="Base.BlowTorch", count=1}} },
    { id="eng_t2_04", tier=2, title="Oficina Pesada", description="Entregue 20 pecas de motor e 30 porcas e parafusos para reparos de campo.", type="LOOT", objectives={items={{name="Base.EngineParts", count=20},{name="Base.NutsBolts", count=30}}}, money=45, fame=50, items={{type="Base.Money", count=45},{type="Base.WeldingMask", count=1}} },
    { id="eng_t2_05", tier=2, title="Revisao de Frota", description="Entregue borracha, lampadas e pedacos de aco para uma revisao completa.", type="LOOT", objectives={items={{name="Base.TirePiece", count=20},{name="Base.LightBulb", count=20},{name="Base.SteelPiece", count=10}}}, money=50, fame=50, items={{type="Base.Money", count=50},{type="Base.TirePiece", count=1}} },
    { id="eng_t3_01", tier=3, title="Gerador de Campo", description="Entregue 5 latas de gasolina e 15 sucatas eletronicas para montar um gerador de emergencia.", type="LOOT", objectives={items={{name="Base.PetrolCan", count=5},{name="Base.ElectronicsScrap", count=15}}}, money=60, fame=80, items={{type="Base.Money", count=60},{type="Base.CarBatteryCharger", count=1},{type="Base.BlowTorch", count=1}} },
    { id="eng_t3_02", tier=3, title="Revisao de Frota Pesada", description="Entregue 30 pecas de motor, 50 porcas e parafusos e 10 canos de metal para revisao completa.", type="LOOT", objectives={items={{name="Base.EngineParts", count=30},{name="Base.NutsBolts", count=50},{name="Base.MetalPipe", count=10}}}, money=65, fame=80, items={{type="Base.Money", count=65},{type="Base.TirePiece", count=2},{type="Base.TirePiece", count=1}} },
    { id="eng_t3_03", tier=3, title="Infraestrutura Eletrica", description="Entregue 30 lampadas, 40 sucatas eletronicas e 15 porcas e parafusos para infraestrutura eletrica.", type="LOOT", objectives={items={{name="Base.LightBulb", count=30},{name="Base.ElectronicsScrap", count=40},{name="Base.NutsBolts", count=15}}}, money=75, fame=80, items={{type="Base.Money", count=75},{type="Base.CarBatteryCharger", count=1},{type="Base.BlowTorch", count=2}} },
    { id="eng_t3_04", tier=3, title="Armamento Mecanico", description="Entregue 20 barras de aco, 30 porcas e parafusos e 10 canos de metal para armamento e defesas mecanicas.", type="LOOT", objectives={items={{name="Base.SteelBar", count=20},{name="Base.NutsBolts", count=30},{name="Base.MetalPipe", count=10}}}, money=87, fame=80, items={{type="Base.Money", count=87}} },
    { id="eng_t3_05", tier=3, title="Engenheiro-Chefe", description="Entregue gasolina, pecas de motor, barras de aco e sucatas eletronicas para provar maestria total da engenharia.", type="LOOT", objectives={items={{name="Base.PetrolCan", count=8},{name="Base.EngineParts", count=25},{name="Base.SteelBar", count=15},{name="Base.ElectronicsScrap", count=30}}}, money=100, fame=80, items={{type="Base.Money", count=100}} },
    { id="eng_t4_01", tier=4, title="Rede de Emergencia", description="Entregue 80 lampadas e 80 sucatas eletronicas para sustentar a rede de emergencia.", type="LOOT", objectives={items={{name="Base.LightBulb", count=80},{name="Base.ElectronicsScrap", count=80}}}, money=120, fame=120, items={{type="Base.Money", count=60},{type="Base.CarBatteryCharger", count=1}} },
    { id="eng_t4_02", tier=4, title="Frota Pesada", description="Entregue 50 pecas de motor, 80 porcas e parafusos e 30 pedacos de pneu.", type="LOOT", objectives={items={{name="Base.EngineParts", count=50},{name="Base.NutsBolts", count=80},{name="Base.TirePiece", count=30}}}, money=135, fame=130, items={{type="Base.Money", count=70},{type="Base.TirePiece", count=3}} },
    { id="eng_t4_03", tier=4, title="Gerador Avancado", description="Entregue 15 latas de gasolina e 60 sucatas eletronicas para montar um gerador avancado.", type="LOOT", objectives={items={{name="Base.PetrolCan", count=15},{name="Base.ElectronicsScrap", count=60}}}, money=150, fame=140, items={{type="Base.Money", count=80},{type="Base.BlowTorch", count=2}} },
    { id="eng_t4_04", tier=4, title="Defesas Mecanicas", description="Entregue 30 barras de aco, 50 porcas e parafusos e 20 canos de metal.", type="LOOT", objectives={items={{name="Base.SteelBar", count=30},{name="Base.NutsBolts", count=50},{name="Base.MetalPipe", count=20}}}, money=165, fame=150, items={{type="Base.Money", count=90}} },
    { id="eng_t4_05", tier=4, title="Infraestrutura Final", description="Entregue gasolina, pecas de motor, sucata eletronica, lampadas e barras de aco.", type="LOOT", objectives={items={{name="Base.PetrolCan", count=20},{name="Base.EngineParts", count=60},{name="Base.ElectronicsScrap", count=90},{name="Base.LightBulb", count=80},{name="Base.SteelBar", count=35}}}, money=180, fame=160, items={{type="Base.Money", count=100}} },
    { id="eng_t5_01", tier=5, title="Rede de Emergencia Total", description="Entregue 100 lampadas e 100 sucatas eletronicas para sustentar a rede de emergencia de toda a regiao.", type="LOOT", objectives={items={{name="Base.LightBulb", count=100},{name="Base.ElectronicsScrap", count=100}}}, money=190, fame=180, items={{type="Base.Money", count=105},{type="Base.CarBatteryCharger", count=1}} },
    { id="eng_t5_02", tier=5, title="Frota Suprema", description="Entregue 70 pecas de motor, 100 porcas e parafusos e 40 pedacos de pneu para manter toda a frota operacional.", type="LOOT", objectives={items={{name="Base.EngineParts", count=70},{name="Base.NutsBolts", count=100},{name="Base.TirePiece", count=40}}}, money=210, fame=190, items={{type="Base.Money", count=115},{type="Base.TirePiece", count=4}} },
    { id="eng_t5_03", tier=5, title="Gerador Definitivo", description="Entregue 25 latas de gasolina e 80 sucatas eletronicas para montar o gerador mais potente da comunidade.", type="LOOT", objectives={items={{name="Base.PetrolCan", count=25},{name="Base.ElectronicsScrap", count=80}}}, money=230, fame=205, items={{type="Base.Money", count=130},{type="Base.BlowTorch", count=3}} },
    { id="eng_t5_04", tier=5, title="Defesas Mecanicas Totais", description="Entregue 45 barras de aco, 70 porcas e parafusos e 30 canos de metal para blindar toda a infraestrutura.", type="LOOT", objectives={items={{name="Base.SteelBar", count=45},{name="Base.NutsBolts", count=70},{name="Base.MetalPipe", count=30}}}, money=250, fame=215, items={{type="Base.Money", count=140},{type="Base.CarBatteryCharger", count=1}} },
    { id="eng_t5_05", tier=5, title="Infraestrutura Suprema", description="Entregue gasolina, pecas de motor, sucata eletronica, lampadas e barras de aco em escala industrial para completar a infraestrutura definitiva.", type="LOOT", objectives={items={{name="Base.PetrolCan", count=30},{name="Base.EngineParts", count=80},{name="Base.ElectronicsScrap", count=110},{name="Base.LightBulb", count=100},{name="Base.SteelBar", count=45}}}, money=270, fame=230, items={{type="Base.Money", count=150},{type="Base.CarBatteryCharger", count=1},{type="Base.BlowTorch", count=1}} },

})

-- Hunter route: every mission sends the player to a place on the map, which the
-- server fills while the holder is around (objectives.zone + objectives.site,
-- see the "Kill zones" and "Sites" blocks below). Five per tier - three bandit
-- hunts (NPCZ mod) and two zombie sweeps - with enough fame in each tier to
-- unlock the next one. The coordinates are building clusters of the vanilla
-- B42 map, kept well away from the outposts of ZonesRefugioZ.

-- Radius of every bandit hunt: wide enough for a group that chases its target.
local BANDIT_RADIUS = 80

-- A bandit leader drops a loot bag of its own, so these have no site bag.
local function bandits(kills, npcTier, x, y, place)
    return {
        kills = kills,
        killTarget = "npc",
        zone = { x = x, y = y, radius = BANDIT_RADIUS, name = place },
        site = { spawn = true, npcTier = npcTier, lootBag = 0 },
    }
end

local function zombies(kills, lootBag, x, y, radius, place)
    return {
        kills = kills,
        zone = { x = x, y = y, radius = radius, name = place },
        site = { spawn = true, lootBag = lootBag },
    }
end

addAdvanced("cacador", "hunt", "KILL", {
    { id="hunt_t1_01", tier=1, title="Contrato: Muldraugh", description="Um bando se instalou em uma area residencial de Muldraugh. Elimine 3 bandidos.", objectives=bandits(3, 1, 10913, 9689, "Muldraugh - casas"), money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.HuntingKnife", count=1}} },
    { id="hunt_t1_02", tier=1, title="Contrato: Fallas Lake", description="Saqueadores rondam as casas de Fallas Lake. Elimine 3 bandidos.", objectives=bandits(3, 1, 7316, 8539, "Fallas Lake - casas"), money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.Bandage", count=3}} },
    { id="hunt_t1_03", tier=1, title="Contrato: Ekron", description="Ha invasores nas casas de Ekron. Elimine 3 bandidos.", objectives=bandits(3, 1, 636, 9738, "Ekron - casas"), money=30, fame=30, items={{type="Base.Money", count=30},{type="Base.Bandage", count=3}} },
    { id="hunt_t1_04", tier=1, title="Varredura: Rosewood", description="Limpe o bairro: mate 20 zumbis na area residencial de Rosewood.", objectives=zombies(20, 1, 8246, 11671, 55, "Rosewood - bairro"), money=25, fame=30, items={{type="Base.Money", count=25},{type="Base.Bandage", count=2}} },
    { id="hunt_t1_05", tier=1, title="Varredura: Riverside", description="Abra caminho no comercio: mate 30 zumbis na area das lojas de Riverside.", objectives=zombies(30, 1, 6264, 5363, 55, "Riverside - comercio"), money=37, fame=30, items={{type="Base.Money", count=37},{type="Base.HandAxe", count=1}} },

    { id="hunt_t2_01", tier=2, title="Contrato: Echo Creek", description="Um bando tomou parte de Echo Creek. Elimine 4 bandidos.", objectives=bandits(4, 1, 3581, 11139, "Echo Creek - casas"), money=30, fame=50, items={{type="Base.Money", count=30},{type="Base.Bullets9mmBox", count=1}} },
    { id="hunt_t2_02", tier=2, title="Contrato: Brandenburg", description="Bandidos armados ocupam casas em Brandenburg. Elimine 5 deles.", objectives=bandits(5, 2, 2212, 5836, "Brandenburg - casas"), money=40, fame=50, items={{type="Base.Money", count=40},{type="Base.Pistol", count=1},{type="Base.Bullets9mmBox", count=1}} },
    { id="hunt_t2_03", tier=2, title="Contrato: Riverside", description="Um grupo armado foi visto na zona residencial de Riverside. Elimine 6 bandidos.", objectives=bandits(6, 2, 5781, 5257, "Riverside - casas"), money=45, fame=50, items={{type="Base.Money", count=45},{type="Base.ShotgunShellsBox", count=1}} },
    { id="hunt_t2_04", tier=2, title="Varredura: West Point", description="Mate 45 zumbis na area comercial de West Point.", objectives=zombies(45, 1, 11785, 6881, 55, "West Point - comercio"), money=35, fame=50, items={{type="Base.Money", count=35},{type="Base.Bandage", count=3}} },
    { id="hunt_t2_05", tier=2, title="Varredura: March Ridge", description="Mate 60 zumbis na area residencial de March Ridge.", objectives=zombies(60, 1, 10292, 12697, 55, "March Ridge - bairro"), money=50, fame=50, items={{type="Base.Money", count=50},{type="Base.PillsBeta", count=2}} },

    { id="hunt_t3_01", tier=3, title="Contrato: Galpoes de Ekron", description="Um bando armado usa os galpoes ao sul de Ekron como base. Elimine 7 bandidos.", objectives=bandits(7, 2, 891, 10463, "Ekron - galpoes"), money=65, fame=80, items={{type="Base.Money", count=65},{type="Base.Revolver", count=1},{type="Base.Bullets357Box", count=1}} },
    { id="hunt_t3_02", tier=3, title="Contrato: Patio de West Point", description="Contrabandistas ocupam a area industrial de West Point. Elimine 8 bandidos.", objectives=bandits(8, 2, 11561, 6730, "West Point - industrias"), money=75, fame=80, items={{type="Base.Money", count=75},{type="Base.Bullets9mmBox", count=2}} },
    { id="hunt_t3_03", tier=3, title="Contrato: Irvington", description="Um grupo bem armado controla os galpoes de Irvington. Elimine 8 bandidos.", objectives=bandits(8, 3, 2578, 14041, "Irvington - galpoes"), money=87, fame=80, items={{type="Base.Money", count=87},{type="Base.FirstAidKit", count=1}} },
    { id="hunt_t3_04", tier=3, title="Varredura: Muldraugh", description="Mate 75 zumbis na area industrial de Muldraugh.", objectives=zombies(75, 2, 10643, 9363, 55, "Muldraugh - industrias"), money=60, fame=80, items={{type="Base.Money", count=60},{type="Base.Machete", count=1}} },
    { id="hunt_t3_05", tier=3, title="Varredura: Fallas Lake", description="Mate 90 zumbis entre os galpoes e lojas de Fallas Lake.", objectives=zombies(90, 2, 7434, 8352, 55, "Fallas Lake - galpoes"), money=75, fame=80, items={{type="Base.Money", count=75},{type="Base.ShotgunShellsBox", count=2}} },

    { id="hunt_t4_01", tier=4, title="Alvo Dificil: Brandenburg", description="Uma quadrilha experiente dominou os galpoes de Brandenburg. Elimine 9 bandidos.", objectives=bandits(9, 3, 2401, 5970, "Brandenburg - galpoes"), money=120, fame=140, items={{type="Base.Money", count=60},{type="Base.308Box", count=1}} },
    { id="hunt_t4_02", tier=4, title="Alvo Dificil: Echo Creek", description="Bandidos fortemente armados guardam os galpoes de Echo Creek. Elimine 10 deles.", objectives=bandits(10, 3, 4031, 10771, "Echo Creek - galpoes"), money=135, fame=140, items={{type="Base.Money", count=70},{type="Base.FirstAidKit", count=1},{type="Base.Bullets9mmBox", count=2}} },
    { id="hunt_t4_03", tier=4, title="Alvo Dificil: Louisville", description="Um comboio de bandidos acampou na zona industrial de Louisville. Elimine 10 deles.", objectives=bandits(10, 3, 12803, 2386, "Louisville - industrias"), money=150, fame=140, items={{type="Base.Money", count=80},{type="Base.ShotgunShellsBox", count=2}} },
    { id="hunt_t4_04", tier=4, title="Limpeza: Predios de Rosewood", description="Mate 110 zumbis no conjunto de predios isolado a oeste de Rosewood.", objectives=zombies(110, 2, 7408, 11783, 60, "Oeste de Rosewood"), money=120, fame=140, items={{type="Base.Money", count=60},{type="Base.308Box", count=1}} },
    { id="hunt_t4_05", tier=4, title="Limpeza: Bairro de Louisville", description="Mate 130 zumbis em um bairro residencial de Louisville.", objectives=zombies(130, 3, 13582, 2642, 60, "Louisville - bairro"), money=150, fame=140, items={{type="Base.Money", count=80},{type="Base.556Box", count=1}} },

    { id="hunt_t5_01", tier=5, title="Procurados: Louisville", description="A milicia mais perigosa de Louisville se reune entre os predios publicos. Elimine 12 deles.", objectives=bandits(12, 4, 12642, 3203, "Louisville - predios publicos"), money=210, fame=190, items={{type="Base.Money", count=115},{type="Base.556Box", count=2}} },
    { id="hunt_t5_02", tier=5, title="Procurados: March Ridge", description="Uma milicia armada ate os dentes tomou o comercio de March Ridge. Elimine 12 deles.", objectives=bandits(12, 4, 10347, 12405, "March Ridge - comercio"), money=230, fame=205, items={{type="Base.Money", count=130},{type="Base.FirstAidKit", count=2}} },
    { id="hunt_t5_03", tier=5, title="Procurados: Valley Station", description="O ultimo grande bando se escondeu em Valley Station. Elimine 14 deles.", objectives=bandits(14, 4, 13351, 4973, "Valley Station - casas"), money=270, fame=230, items={{type="Base.Money", count=150},{type="Base.HuntingRifle", count=1},{type="Base.308Box", count=2}} },
    { id="hunt_t5_04", tier=5, title="Exterminio: Centro de Louisville", description="Mate 160 zumbis em uma area comercial de Louisville.", objectives=zombies(160, 3, 13556, 2144, 60, "Louisville - comercio"), money=210, fame=190, items={{type="Base.Money", count=115},{type="Base.556Box", count=2}} },
    { id="hunt_t5_05", tier=5, title="Exterminio: Valley Station", description="Mate 200 zumbis na zona industrial de Valley Station.", objectives=zombies(200, 3, 12663, 4422, 60, "Valley Station - industrias"), money=250, fame=215, items={{type="Base.Money", count=140},{type="Base.Shotgun", count=1},{type="Base.ShotgunShellsBox", count=2}} },
})

TsT.DAILY_COOLDOWN_SECONDS = 24 * 60 * 60

TsT.DailyMissions = {
    { id = "daily_comb_recruit_01", pathId = "combatant", tier = 1, type = "KILL", title = "Patrulha Recruta", description = "Mate 100 zumbis no mapa para manter a pressao diaria contra a horda.", objectives = { kills = 100 }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }) },
    { id = "daily_comb_recruit_02", pathId = "combatant", tier = 1, type = "MIXED", title = "Varredura de Rua", description = "Mate 150 zumbis e entregue 10 panos para manter o posto abastecido.", objectives = { kills = 150, items = {{ name = "Base.RippedSheets", count = 10 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.Bandage", count = 2 }) },
    { id = "daily_comb_recruit_03", pathId = "combatant", tier = 1, type = "MIXED", title = "Revista Diaria", description = "Mate 200 zumbis e entregue 5 carteiras recuperadas nos corpos.", objectives = { kills = 200, items = {{ name = "Base.Wallet", count = 5 }} }, rewards = advancedRewards(40, 0, { type = "Base.Money", count = 30 }, { type = "Base.Revolver", count = 1 }) },

    { id = "daily_farm_recruit_01", pathId = "fazendeiro", tier = 1, type = "LOOT", title = "Isca Fresca", description = "Entregue 5 minhocas para manter o ciclo diario de coleta.", objectives = { items = {{ name = "Base.Worm", count = 5 }} }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }) },
    { id = "daily_farm_recruit_02", pathId = "fazendeiro", tier = 1, type = "LOOT", title = "Coleta de Insetos", description = "Entregue 8 grilos para reforcar o estoque de iscas.", objectives = { items = {{ name = "Base.Cricket", count = 8 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.HandShovel", count = 1 }) },
    { id = "daily_farm_recruit_03", pathId = "fazendeiro", tier = 1, type = "LOOT", title = "Iscas do Dia", description = "Entregue 6 minhocas para o rancho.", objectives = { items = {{ name = "Base.Worm", count = 6 }} }, rewards = advancedRewards(40, 0, { type = "Base.Money", count = 30 }, { type = "Base.FishingLine", count = 2 }) },

    { id = "daily_build_recruit_01", pathId = "construtor", tier = 1, type = "LOOT", title = "Tabuas de Reparo", description = "Entregue 10 tabuas para pequenos reparos do abrigo.", objectives = { items = {{ name = "Base.Plank", count = 10 }} }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }, { type = "Base.NailsBox", count = 1 }) },
    { id = "daily_build_recruit_02", pathId = "construtor", tier = 1, type = "LOOT", title = "Troncos para Obra", description = "Entregue 4 troncos para manter a obra andando.", objectives = { items = {{ name = "Base.Log", count = 4 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.Saw", count = 1 }) },
    { id = "daily_build_recruit_03", pathId = "construtor", tier = 1, type = "MIXED", title = "Perimetro de Madeira", description = "Mate 50 zumbis e entregue 10 gravetos para reforcar o perimetro.", objectives = { kills = 50, items = {{ name = "Base.Twigs", count = 10 }} }, rewards = advancedRewards(40, 0, { type = "Base.Money", count = 30 }, { type = "Base.Hammer", count = 1 }) },

    { id = "daily_art_recruit_01", pathId = "artesao", tier = 1, type = "LOOT", title = "Sucata de Bancada", description = "Entregue 10 sucatas de metal para reparos leves.", objectives = { items = {{ name = "Base.ScrapMetal", count = 10 }} }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }, { type = "Base.DuctTape", count = 2 }) },
    { id = "daily_art_recruit_02", pathId = "artesao", tier = 1, type = "LOOT", title = "Chapas de Reforco", description = "Entregue 4 chapas de metal para reforcar equipamentos.", objectives = { items = {{ name = "Base.SheetMetal", count = 4 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.BlowTorch", count = 1 }) },
    { id = "daily_art_recruit_03", pathId = "artesao", tier = 1, type = "LOOT", title = "Afiacao Diaria", description = "Entregue 2 pedras de amolar para manutencao das laminas.", objectives = { items = {{ name = "Base.Whetstone", count = 2 }} }, rewards = advancedRewards(40, 0, { type = "Base.Money", count = 30 }, { type = "Base.WeldingMask", count = 1 }) },

    { id = "daily_eng_recruit_01", pathId = "engenheiro", tier = 1, type = "LOOT", title = "Triagem Eletronica", description = "Entregue 10 sucatas eletronicas para bancada tecnica.", objectives = { items = {{ name = "Base.ElectronicsScrap", count = 10 }} }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }, { type = "Base.Screwdriver", count = 1 }) },
    { id = "daily_eng_recruit_02", pathId = "engenheiro", tier = 1, type = "LOOT", title = "Pecas de Motor", description = "Entregue 10 pecas de motor para manutencao da frota.", objectives = { items = {{ name = "Base.EngineParts", count = 10 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.Wrench", count = 1 }) },
    { id = "daily_eng_recruit_03", pathId = "engenheiro", tier = 1, type = "MIXED", title = "Linha de Servico", description = "Mate 50 zumbis e entregue 3 canos de metal para reparos pesados.", objectives = { kills = 50, items = {{ name = "Base.MetalPipe", count = 3 }} }, rewards = advancedRewards(40, 0, { type = "Base.Money", count = 30 }, { type = "Base.PetrolCan", count = 1 }) },

    -- Combatant - missoes diarias extras
    { id = "daily_comb_04", pathId = "combatant", tier = 1, type = "KILL", title = "Pressao Noturna", description = "Mate 120 zumbis para manter o perimetro limpo durante a noite.", objectives = { kills = 120 }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }, { type = "Base.Pistol", count = 1 }) },
    { id = "daily_comb_05", pathId = "combatant", tier = 1, type = "MIXED", title = "Escolta de Suprimentos", description = "Mate 180 zumbis e entregue 8 brincos de prata saqueados.", objectives = { kills = 180, items = {{ name = "Base.Earring_LoopSmall_Silver", count = 8 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.Bandage", count = 3 }) },
    { id = "daily_comb_06", pathId = "combatant", tier = 1, type = "KILL", title = "Varredura de Bloco", description = "Mate 250 zumbis para garantir uma rota segura de saque.", objectives = { kills = 250 }, rewards = advancedRewards(40, 0, { type = "Base.Money", count = 30 }, { type = "Base.Revolver", count = 2 }) },
    { id = "daily_comb_07", pathId = "combatant", tier = 1, type = "MIXED", title = "Coleta de Campo", description = "Mate 150 zumbis e entregue 10 meias para o posto de triagem.", objectives = { kills = 150, items = {{ name = "Base.Socks_Ankle", count = 10 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.PillsBeta", count = 2 }) },
    { id = "daily_comb_08", pathId = "combatant", tier = 1, type = "MIXED", title = "Relogios da Patrulha", description = "Mate 200 zumbis e entregue 10 relogios analogicos como prova de abate.", objectives = { kills = 200, items = {{ name = "Base.WristWatch_Left_ClassicBlack", count = 10 }} }, rewards = advancedRewards(40, 0, { type = "Base.Money", count = 30 }, { type = "Base.Nightstick", count = 2 }) },

    -- Fazendeiro - missoes diarias extras
    { id = "daily_farm_04", pathId = "fazendeiro", tier = 1, type = "LOOT", title = "Colheita Rapida", description = "Entregue 15 tomates e/ou cenouras para o rancho.", objectives = { items = {{ name = "Base.Tomato", count = 15 }} }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }, { type = "Base.Salt", count = 1 }) },
    { id = "daily_farm_05", pathId = "fazendeiro", tier = 1, type = "LOOT", title = "Tufos do Dia", description = "Entregue 30 tufos de grama para alimentar os animais do rancho.", objectives = { items = {{ name = "Base.GrassTuft", count = 30 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.FishingLine", count = 1 }) },
    { id = "daily_farm_06", pathId = "fazendeiro", tier = 1, type = "LOOT", title = "Esterco Fresco", description = "Entregue 10 unidades de esterco para adubar as hortas do dia.", objectives = { items = {{ name = "Base.Dung_Chicken", count = 10 }} }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }, { type = "Base.Fertilizer", count = 1 }) },
    { id = "daily_farm_07", pathId = "fazendeiro", tier = 1, type = "LOOT", title = "Feno de Reserva", description = "Entregue 25 fenos para o estoque de alimentacao animal.", objectives = { items = {{ name = "Base.HayTuft", count = 25 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.HandShovel", count = 1 }) },
    { id = "daily_farm_08", pathId = "fazendeiro", tier = 1, type = "LOOT", title = "Penas e Manteiga", description = "Entregue 15 penas de galinha e 1 manteiga para o deposito rural.", objectives = { items = {{ name = "Base.ChickenFeather", count = 15 }, { name = "Base.Butter", count = 1 }} }, rewards = advancedRewards(40, 0, { type = "Base.Money", count = 30 }, { type = "Base.FishingLine", count = 2 }) },

    -- Construtor - missoes diarias extras
    { id = "daily_build_04", pathId = "construtor", tier = 1, type = "LOOT", title = "Pedras de Fundacao", description = "Entregue 8 pedras grandes para reforco das bases do abrigo.", objectives = { items = {{ name = "Base.LargeStone", count = 8 }} }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }, { type = "Base.NailsBox", count = 1 }) },
    { id = "daily_build_05", pathId = "construtor", tier = 1, type = "LOOT", title = "Lenha do Canteiro", description = "Entregue 15 lenhas para o canteiro de obras.", objectives = { items = {{ name = "Base.Firewood", count = 15 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.Saw", count = 1 }) },
    { id = "daily_build_06", pathId = "construtor", tier = 1, type = "LOOT", title = "Tijolos Urgentes", description = "Entregue 15 tijolos de barro para reparos urgentes da estrutura.", objectives = { items = {{ name = "Base.ClayBrick", count = 15 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.ScrewsBox", count = 1 }) },
    { id = "daily_build_07", pathId = "construtor", tier = 1, type = "MIXED", title = "Barricada Rapida", description = "Mate 60 zumbis e entregue 5 galhos grandes para montar barricadas.", objectives = { kills = 60, items = {{ name = "Base.LargeBranch", count = 5 }} }, rewards = advancedRewards(40, 0, { type = "Base.Money", count = 30 }, { type = "Base.Hammer", count = 1 }) },
    { id = "daily_build_08", pathId = "construtor", tier = 1, type = "LOOT", title = "Argila do Dia", description = "Entregue 8 argilas para reposicao das reservas de construcao.", objectives = { items = {{ name = "Base.Clay", count = 8 }} }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }, { type = "Base.NailsBox", count = 1 }) },

    -- Artesao - missoes diarias extras
    { id = "daily_art_04", pathId = "artesao", tier = 1, type = "LOOT", title = "Carvao de Forja", description = "Entregue 10 carvoes vegetais para manter a forja ativa.", objectives = { items = {{ name = "Base.Charcoal", count = 10 }} }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }, { type = "Base.DuctTape", count = 2 }) },
    { id = "daily_art_05", pathId = "artesao", tier = 1, type = "LOOT", title = "Pedras Lascadas", description = "Entregue 8 pedras lascadas para reposicao das ferramentas brutas.", objectives = { items = {{ name = "Base.SharpedStone", count = 8 }} }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }, { type = "Base.DuctTape", count = 1 }) },
    { id = "daily_art_06", pathId = "artesao", tier = 1, type = "LOOT", title = "Sucata Variada", description = "Entregue 15 sucatas de aluminio, ferro ou cobre para a oficina.", objectives = { items = {{ name = "Base.AluminumScrap", count = 15 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.BlowTorch", count = 1 }) },
    { id = "daily_art_07", pathId = "artesao", tier = 1, type = "LOOT", title = "Silex do Dia", description = "Entregue 3 nodulos de silex para adiantar os trabalhos de forja.", objectives = { items = {{ name = "Base.FlintNodule", count = 3 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.WeldingMask", count = 1 }) },
    { id = "daily_art_08", pathId = "artesao", tier = 1, type = "LOOT", title = "Fragmentos Finos", description = "Entregue 20 fragmentos de aluminio para reparos de precisao.", objectives = { items = {{ name = "Base.AluminumFragments", count = 20 }} }, rewards = advancedRewards(40, 0, { type = "Base.Money", count = 30 }, { type = "Base.WeldingMask", count = 1 }) },

    -- Engenheiro - missoes diarias extras
    { id = "daily_eng_04", pathId = "engenheiro", tier = 1, type = "LOOT", title = "Borracha Diaria", description = "Entregue 10 pedacos de pneu para reparos basicos da frota.", objectives = { items = {{ name = "Base.TirePiece", count = 10 }} }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }, { type = "Base.Screwdriver", count = 1 }) },
    { id = "daily_eng_05", pathId = "engenheiro", tier = 1, type = "LOOT", title = "Fixadores de Urgencia", description = "Entregue 15 porcas e parafusos para manutencao de campo.", objectives = { items = {{ name = "Base.NutsBolts", count = 15 }} }, rewards = advancedRewards(25, 0, { type = "Base.Money", count = 20 }, { type = "Base.Wrench", count = 1 }) },
    { id = "daily_eng_06", pathId = "engenheiro", tier = 1, type = "LOOT", title = "Lampadas de Reserva", description = "Entregue 10 lampadas para manter a rede eletrica do abrigo.", objectives = { items = {{ name = "Base.LightBulb", count = 10 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.Wrench", count = 1 }) },
    { id = "daily_eng_07", pathId = "engenheiro", tier = 1, type = "LOOT", title = "Sucata Tecnica", description = "Entregue 15 sucatas eletronicas e 10 sucatas de metal para a bancada.", objectives = { items = {{ name = "Base.ElectronicsScrap", count = 15 }, { name = "Base.ScrapMetal", count = 10 }} }, rewards = advancedRewards(32, 0, { type = "Base.Money", count = 25 }, { type = "Base.Ratchet", count = 1 }) },
    { id = "daily_eng_08", pathId = "engenheiro", tier = 1, type = "MIXED", title = "Reparos sob Pressao", description = "Mate 50 zumbis e entregue 15 porcas e parafusos para reparos de emergencia.", objectives = { kills = 50, items = {{ name = "Base.NutsBolts", count = 15 }} }, rewards = advancedRewards(40, 0, { type = "Base.Money", count = 30 }, { type = "Base.PetrolCan", count = 1 }) },
}

function TsT.getDailyMissionById(id)
    if not id then return nil end
    for _, mission in ipairs(TsT.DailyMissions or {}) do
        if mission.id == id then return mission end
    end
    return nil
end

function TsT.getDailyMissionsForPath(pathId)
    local result = {}
    pathId = TsT.normalizePathId(pathId)
    for _, mission in ipairs(TsT.DailyMissions or {}) do
        if mission.pathId == pathId then table.insert(result, mission) end
    end
    return result
end

-- The daily cooldown is deliberately GLOBAL (one daily per cooldown window
-- across every specialization), not per specialization. Opening all five
-- specializations at once would otherwise multiply daily rewards by five.
function TsT.getDailyCooldownRemaining(data, now)
    if not TsT.isAdvancedStage(data) then return 0 end
    now = now or TsT.getTimestamp()
    local lastCompletion = tonumber(data.lastDailyCompletionTime) or 0
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        local pathData = data.advancedProgress and data.advancedProgress[pathId]
        lastCompletion = math.max(lastCompletion, tonumber(pathData and pathData.lastDailyCompletionTime) or 0)
    end
    if lastCompletion <= 0 then return 0 end
    local elapsed = math.max(0, now - lastCompletion)
    return math.max(0, TsT.DAILY_COOLDOWN_SECONDS - elapsed)
end

-- Only one daily may be held at a time, on any specialization. Returns the
-- pathId, its progress table and the mission itself, or nil when none is held.
function TsT.getActiveDailyContext(data)
    if not TsT.isAdvancedStage(data) then return nil end
    for _, pathId in ipairs(TsT.AdvancedPathIds) do
        local pathData = data.advancedProgress and data.advancedProgress[pathId]
        if pathData and pathData.activeDailyMission then
            local mission = TsT.getDailyMissionById(pathData.activeDailyMission)
            if mission then return pathId, pathData, mission end
        end
    end
    return nil
end

function TsT.getAvailableDailyMissionForPath(data, pathId, now)
    if not TsT.isAdvancedStage(data) then return nil end
    local pathData = TsT.getAdvancedData(data, pathId)
    if not pathData then return nil end
    if TsT.getActiveDailyContext(data) then return nil end
    if TsT.getDailyCooldownRemaining(data, now) > 0 then return nil end

    local daily = TsT.getDailyMissionsForPath(pathId)
    if #daily == 0 then return nil end
    local index = tonumber(pathData.dailyMissionIndex) or 1
    index = ((index - 1) % #daily) + 1
    return daily[index]
end

function TsT.getNextDailyMissionIndex(data, pathId)
    local daily = TsT.getDailyMissionsForPath(pathId)
    if #daily == 0 then return 1 end
    local pathData = TsT.getAdvancedData(data, pathId)
    local index = tonumber(pathData and pathData.dailyMissionIndex) or 1
    return (index % #daily) + 1
end

function TsT.getMissionById(id)
    if not id then return nil end
    for _, mission in ipairs(TsT.Missions) do
        if mission.id == id then return mission end
    end
    return nil
end

local function completedCount(completed)
    local count = 0
    if completed then
        for _, done in pairs(completed) do
            if done == true then count = count + 1 end
        end
    end
    return count
end

function TsT.getSurvivorCompletedCount(data)
    data = data or {}
    local progress = data.survivorProgress or {}
    return completedCount(progress.completedMissions)
end

function TsT.isSurvivorRouteComplete(data)
    return TsT.getSurvivorCompletedCount(data) >= 10
end

function TsT.getUnlockedSurvivorOrder(data)
    return math.min(10, TsT.getSurvivorCompletedCount(data) + 1)
end

function TsT.getMissionCompletedTable(data, mission)
    if not data or not mission then return nil end
    if mission.pathId == "survivor" then
        data.survivorProgress = data.survivorProgress or { completedMissions = {} }
        data.survivorProgress.completedMissions = data.survivorProgress.completedMissions or {}
        return data.survivorProgress.completedMissions
    end
    data.advancedProgress = data.advancedProgress or {}
    data.advancedProgress[mission.pathId] = data.advancedProgress[mission.pathId] or TsT.newAdvancedPathState()
    data.advancedProgress[mission.pathId].completedMissions = data.advancedProgress[mission.pathId].completedMissions or {}
    return data.advancedProgress[mission.pathId].completedMissions
end

function TsT.isMissionCompleted(data, missionId)
    local mission = TsT.getMissionById(missionId)
    local completed = TsT.getMissionCompletedTable(data, mission)
    return completed and completed[missionId] == true
end

-- pathId is optional. When given, lists that specialization's available
-- missions (gated by ITS OWN fame tier). When omitted in the advanced stage,
-- lists every specialization's available missions at once.
function TsT.getAvailableMissions(data, pathId)
    local result = {}
    if not data then return result end

    if data.stage == "survivor" then
        local unlocked = TsT.getUnlockedSurvivorOrder(data)
        for _, mission in ipairs(TsT.Missions) do
            if mission.pathId == "survivor" and mission.order <= unlocked and not TsT.isMissionActive(data, mission.id) and not TsT.isMissionCompleted(data, mission.id) then
                table.insert(result, mission)
            end
        end
        return result
    end

    if data.stage ~= "advanced" then return result end

    local tierByPath = {}
    if pathId then
        pathId = TsT.normalizePathId(pathId)
        if not TsT.isAdvancedPath(pathId) then return result end
        tierByPath[pathId] = TsT.getTierForPath(data, pathId)
    else
        for _, advancedPathId in ipairs(TsT.AdvancedPathIds) do
            tierByPath[advancedPathId] = TsT.getTierForPath(data, advancedPathId)
        end
    end

    for _, mission in ipairs(TsT.Missions) do
        local tier = tierByPath[mission.pathId]
        if tier and (mission.tier or 1) <= tier and not TsT.isMissionActive(data, mission.id) and not TsT.isMissionCompleted(data, mission.id) then
            table.insert(result, mission)
        end
    end
    return result
end

function TsT.getMissionTitle(missionOrId)
    local mission = type(missionOrId) == "table" and missionOrId or TsT.getMissionById(missionOrId)
    if mission and mission.id and getText then
        local key = "UI_TsT_Mission_" .. mission.id .. "_Title"
        local value = getText(key)
        if value and value ~= "" and value ~= key then return value end
    end
    return mission and mission.title or "?"
end

function TsT.getMissionDescription(missionOrId)
    local mission = type(missionOrId) == "table" and missionOrId or TsT.getMissionById(missionOrId)
    if mission and mission.id and getText then
        local key = "UI_TsT_Mission_" .. mission.id .. "_Desc"
        local value = getText(key)
        if value and value ~= "" and value ~= key then return value end
    end
    return mission and mission.description or ""
end

local ITEM_ALIASES

local function trimObjectiveText(text)
    return tostring(text or ""):match("^%s*(.-)%s*$") or ""
end

local function splitObjectiveItemTypes(itemType)
    local raw = trimObjectiveText(itemType)
    if raw == "" then return {} end
    if not string.find(raw, ";", 1, true) then
        return { raw }
    end

    local result = {}
    for entry in string.gmatch(raw, "([^;]+)") do
        local cleaned = trimObjectiveText(entry)
        if cleaned ~= "" then
            table.insert(result, cleaned)
        end
    end
    if #result == 0 then result[1] = raw end
    return result
end

local function collectAcceptedItemTypes(itemType)
    local result = {}
    local seen = {}

    local function appendOne(fullType)
        if fullType and fullType ~= "" and not seen[fullType] then
            seen[fullType] = true
            table.insert(result, fullType)
        end
    end

    for _, baseType in ipairs(splitObjectiveItemTypes(itemType)) do
        appendOne(baseType)
        for _, alias in ipairs(ITEM_ALIASES and ITEM_ALIASES[baseType] or {}) do
            appendOne(alias)
        end
    end

    return result
end

local function findScriptItemForType(fullType)
    if not fullType then return nil end
    for _, acceptedType in ipairs(collectAcceptedItemTypes(fullType)) do
        local scriptItem = getScriptManager():FindItem(acceptedType)
        if scriptItem then return scriptItem end
    end
    return nil
end

function TsT.getItemDisplayName(fullType)
    if not fullType then return "?" end

    local objectiveTypes = splitObjectiveItemTypes(fullType)
    if #objectiveTypes > 1 then
        local parts = {}
        for _, candidate in ipairs(objectiveTypes) do
            local ok, name = pcall(function()
                local scriptItem = findScriptItemForType(candidate)
                if scriptItem then return scriptItem:getDisplayName() end
                return nil
            end)
            if ok and name and name ~= "" then
                table.insert(parts, name)
            else
                table.insert(parts, candidate:match("%.(.+)") or candidate)
            end
        end
        if #parts > 0 then return table.concat(parts, " / ") end
    end

    local ok, result = pcall(function()
        local scriptItem = findScriptItemForType(fullType)
        if scriptItem then return scriptItem:getDisplayName() end
        return nil
    end)
    if ok and result and result ~= "" then return result end
    return fullType:match("%.(.+)") or fullType
end

-- Windows and HUD widgets ask for the same few icons on every redraw, and each
-- lookup goes through the aliases and the script manager. Only icons that were
-- found are kept, so one that is not available yet is looked up again.
local itemIconCache = {}

function TsT.getItemIconTexture(fullType)
    if not fullType then return nil end
    local known = itemIconCache[fullType]
    if known then return known end
    local ok, tex = pcall(function()
        for _, acceptedType in ipairs(collectAcceptedItemTypes(fullType)) do
            local scriptItem = findScriptItemForType(acceptedType)
            if scriptItem then
                local t = scriptItem:getNormalTexture()
                if t then return t end
                local icon = scriptItem:getIcon()
                if icon and icon ~= "" then
                    return getTexture("media/textures/Item_" .. icon .. ".png") or getTexture("Item_" .. icon)
                end
            end
        end
        return nil
    end)
    if not ok then return nil end
    if tex then itemIconCache[fullType] = tex end
    return tex
end

ITEM_ALIASES = {
    ["Base.DigitalWatch"] = { "Base.DigitalWatch2", "Base.WristWatch_Right_DigitalDress", "Base.WristWatch_Left_DigitalDress", "Base.WristWatch_Right_DigitalRed", "Base.WristWatch_Left_DigitalRed", "Base.WristWatch_Right_DigitalBlack", "Base.WristWatch_Left_DigitalBlack" },
    ["Base.RippedSheets"] = { "Base.RippedSheetsDirty", "Base.AlcoholRippedSheets" },
    ["Base.Socks_Ankle"] = { "Base.Socks_Long" },
    ["Base.Earring_LoopSmall_Silver"] = { "Base.Earring_LoopSmall_Silver_Both", "Base.Earring_LoopSmall_Silver_Top", "Base.Earring_LoopMed_Silver", "Base.Earring_LoopLrg_Silver", "Base.Earring_Stud_Silver", "Base.Earring_LoopSmall_Gold_Both", "Base.Earring_LoopSmall_Gold_Top", "Base.Earring_LoopMed_Gold", "Base.Earring_LoopLrg_Gold", "Base.Earring_Stud_Gold", "Base.Earring_Stone_Sapphire", "Base.Earring_Stone_Emerald", "Base.Earring_Stone_Ruby", "Base.Earring_Pearl", "Base.Earring_Dangly_Sapphire", "Base.Earring_Dangly_Emerald", "Base.Earring_Dangly_Ruby", "Base.Earring_Dangly_Diamond", "Base.Earring_Dangly_Pearl" },
    ["Base.Wallet"] = { "Base.Wallet_Male", "Base.Wallet_Female", "Base.Wallet_Hide" },
    ["Base.WristWatch_Left_ClassicBlack"] = { "Base.WristWatch_Right_ClassicBlack", "Base.WristWatch_Left_ClassicBrown", "Base.WristWatch_Right_ClassicBrown" },
    ["Base.Necklace_Silver"] = { "Base.Necklace_DogTag", "Base.Necklace_Gold", "Base.Necklace_GoldRuby", "Base.Necklace_GoldDiamond", "Base.Necklace_SilverSapphire", "Base.Necklace_SilverCrucifix", "Base.Necklace_SilverDiamond", "Base.Necklace_Crucifix", "Base.Necklace_YingYang", "Base.Necklace_Pearl", "Base.NecklaceLong_Gold", "Base.NecklaceLong_GoldDiamond", "Base.NecklaceLong_Silver", "Base.NecklaceLong_SilverEmerald", "Base.NecklaceLong_SilverSapphire", "Base.NecklaceLong_SilverDiamond", "Base.NecklaceLong_Amber" },
    ["Base.WaterBottle"] = { "Base.WaterBottleFull", "Base.FullWaterBottle", "Base.WaterFull", "Base.PlasticWaterBottle" },
    ["Base.WaterBottleFull"] = { "Base.WaterBottle", "Base.FullWaterBottle", "Base.WaterFull", "Base.PlasticWaterBottle" },
    ["Base.Whetstone"] = { "Base.CrudeWhetstone" },
    ["Base.CrudeWhetstone"] = { "Base.Whetstone" },
    ["Base.Charcoal"] = { "Base.CharcoalCrafted" },
    ["Base.CharcoalCrafted"] = { "Base.Charcoal" },
    ["Base.TinnedBeans"] = { "Base.CannedBeans", "Base.CannedBeansFull" },
    ["Base.TinnedSoup"] = { "Base.CannedSoup" },
    ["Base.TomatoSeed"] = { "Base.TomatoSeeds", "Base.TomatoSeedPacket", "Base.TomatoSeedsPacket" },
    ["Base.PotatoSeed"] = { "Base.PotatoSeeds", "Base.PotatoSeedPacket", "Base.PotatoSeedsPacket" },
    ["Base.CarrotSeed"] = { "Base.CarrotSeeds", "Base.CarrotSeedPacket", "Base.CarrotSeedsPacket" },
    ["Base.CabbageSeed"] = { "Base.CabbageSeeds", "Base.CabbageSeedPacket", "Base.CabbageSeedsPacket" },
    ["Base.PetrolCan"] = { "USMIL.WaterCan0" },
    ["USMIL.WaterCan0"] = { "Base.PetrolCan" },
    ["Base.Necklace_Gold"] = { "Base.Necklace_Silver", "Base.Necklace_DogTag", "Base.Necklace_DogTag_Female", "Base.Necklace_DogTag_Male", "Base.Necklace_GoldRuby", "Base.Necklace_GoldDiamond", "Base.Necklace_SilverSapphire", "Base.Necklace_SilverCrucifix", "Base.Necklace_SilverDiamond", "Base.Necklace_Crucifix", "Base.Necklace_YingYang", "Base.Necklace_Pearl", "Base.NecklaceLong_Gold", "Base.NecklaceLong_GoldDiamond", "Base.NecklaceLong_Silver", "Base.NecklaceLong_SilverEmerald", "Base.NecklaceLong_SilverSapphire", "Base.NecklaceLong_SilverDiamond", "Base.NecklaceLong_Amber", "Base.Necklace_Choker", "Base.Necklace_Choker_Sapphire", "Base.Necklace_Choker_Amber", "Base.Necklace_Choker_Diamond", "Base.Ring_Right_MiddleFinger_Gold", "Base.Ring_Left_MiddleFinger_Gold", "Base.Ring_Right_RingFinger_Gold", "Base.Ring_Left_RingFinger_Gold", "Base.Ring_Right_MiddleFinger_Silver", "Base.Ring_Left_MiddleFinger_Silver", "Base.Ring_Right_RingFinger_Silver", "Base.Ring_Left_RingFinger_Silver", "Base.Ring_Right_MiddleFinger_SilverDiamond", "Base.Ring_Left_MiddleFinger_SilverDiamond", "Base.Ring_Right_RingFinger_SilverDiamond", "Base.Ring_Left_RingFinger_SilverDiamond", "Base.Ring_Right_MiddleFinger_GoldRuby", "Base.Ring_Left_MiddleFinger_GoldRuby", "Base.Ring_Right_RingFinger_GoldRuby", "Base.Ring_Left_RingFinger_GoldRuby", "Base.Ring_Right_MiddleFinger_GoldDiamond", "Base.Ring_Left_MiddleFinger_GoldDiamond", "Base.Ring_Right_RingFinger_GoldDiamond", "Base.Ring_Left_RingFinger_GoldDiamond", "Base.Bracelet_BangleRightGold", "Base.Bracelet_BangleLeftGold", "Base.Bracelet_ChainRightGold", "Base.Bracelet_ChainLeftGold", "Base.Bracelet_BangleRightSilver", "Base.Bracelet_BangleLeftSilver", "Base.Bracelet_ChainRightSilver", "Base.Bracelet_ChainLeftSilver", "Base.Earring_LoopSmall_Silver_Both", "Base.Earring_LoopSmall_Silver_Top", "Base.Earring_LoopMed_Silver", "Base.Earring_LoopLrg_Silver", "Base.Earring_Stud_Silver", "Base.Earring_LoopSmall_Gold_Both", "Base.Earring_LoopSmall_Gold_Top", "Base.Earring_LoopMed_Gold", "Base.Earring_LoopLrg_Gold", "Base.Earring_Stud_Gold", "Base.Earring_Stone_Sapphire", "Base.Earring_Stone_Emerald", "Base.Earring_Stone_Ruby", "Base.Earring_Pearl", "Base.Earring_Dangly_Sapphire", "Base.Earring_Dangly_Emerald", "Base.Earring_Dangly_Ruby", "Base.Earring_Dangly_Diamond", "Base.Earring_Dangly_Pearl" },
    ["Base.Bullets44Box"] = { "Base.44Box" },
    ["Base.44Box"] = { "Base.Bullets44Box" },
    ["Base.Dung_Chicken"] = { "Base.Dung_Turkey", "Base.Dung_Cow", "Base.Dung_Deer", "Base.Dung_Pig", "Base.Dung_Rabbit", "Base.Dung_Sheep" },
    ["Base.Dung_Cow"] = { "Base.Dung_Chicken", "Base.Dung_Turkey", "Base.Dung_Deer", "Base.Dung_Pig", "Base.Dung_Rabbit", "Base.Dung_Sheep" },
    ["Base.Tomato"] = { "Base.Carrots" },
    ["Base.Carrots"] = { "Base.Tomato" },
    ["Base.ChickenFeather"] = { "Base.TurkeyFeather" },
    ["Base.TurkeyFeather"] = { "Base.ChickenFeather" },
    ["Base.AluminumScrap"] = { "Base.IronScrap", "Base.CopperScrap" },
    ["Base.IronScrap"] = { "Base.AluminumScrap", "Base.CopperScrap" },
    ["Base.CopperScrap"] = { "Base.AluminumScrap", "Base.IronScrap" },
    ["Base.IronBand"] = { "Base.IronBandSmall" },
    ["Base.IronBandSmall"] = { "Base.IronBand" },
}

function TsT.getItemCount(container, itemType)
    if not container or not itemType then return 0 end

    local function countRecurse(cont, target)
        local count = 0
        local items = cont:getItems()
        for i = 0, items:size() - 1 do
            local item = items:get(i)
            if item:getFullType() == target then
                count = count + 1
            elseif item:getCategory() == "Container" then
                count = count + countRecurse(item:getInventory(), target)
            end
        end
        return count
    end

    local total = 0
    for _, acceptedType in ipairs(collectAcceptedItemTypes(itemType)) do
        total = total + countRecurse(container, acceptedType)
    end
    return total
end

function TsT.getAllItemsOfType(container, itemType, max)
    if not container or not itemType then return {} end
    local result = {}

    local function findRecurse(cont, target)
        local items = cont:getItems()
        for i = 0, items:size() - 1 do
            if max and #result >= max then return end
            local item = items:get(i)
            if item:getFullType() == target then
                table.insert(result, item)
            elseif item:getCategory() == "Container" then
                findRecurse(item:getInventory(), target)
            end
        end
    end

    for _, acceptedType in ipairs(collectAcceptedItemTypes(itemType)) do
        if max and #result >= max then break end
        findRecurse(container, acceptedType)
    end
    return result
end

function TsT.getMissionDeliveredItems(missionData)
    missionData = missionData or {}
    missionData.deliveredItems = missionData.deliveredItems or {}
    return missionData.deliveredItems
end

function TsT.getObjectiveDisplayItemType(req)
    if not req then return nil end
    return req.displayItemType or req.iconType or req.name
end

function TsT.getMissionItemObjectiveProgress(missionData, req, inventory)
    local required = math.max(0, tonumber(req and req.count) or 0)
    local deliveredItems = TsT.getMissionDeliveredItems(missionData)
    local delivered = math.max(0, tonumber(deliveredItems[req and req.name] or 0) or 0)
    if delivered > required then delivered = required end

    local available = 0
    if inventory and req and req.name then
        available = math.max(0, TsT.getItemCount(inventory, req.name))
    end

    local remaining = math.max(0, required - delivered)
    local depositable = math.min(remaining, available)

    return {
        required = required,
        delivered = delivered,
        available = available,
        remaining = remaining,
        depositable = depositable,
        complete = remaining <= 0,
    }
end

-- ============================================================
-- Kill zones. A KILL / MIXED mission may carry objectives.zone =
-- { x, y, radius, name } (world tiles, a circle). When it does, only zombies
-- that die INSIDE the circle count towards objectives.kills. A zone is an
-- extra condition on the existing kill objective, not a mission type of its
-- own, so everything that already handles KILL / MIXED keeps working.
-- ============================================================

-- The mission's zone, or nil when it has none (or a malformed one).
function TsT.getMissionZone(mission)
    local zone = mission and mission.objectives and mission.objectives.zone
    if type(zone) ~= "table" then return nil end
    local x, y, radius = tonumber(zone.x), tonumber(zone.y), tonumber(zone.radius)
    if not x or not y or not radius or radius <= 0 then return nil end
    return zone
end

-- True when (x, y) counts for this mission's kills: always for a mission
-- without a zone, otherwise only inside its circle. An unknown position never
-- counts for a zone mission.
function TsT.isInsideMissionZone(mission, x, y)
    local zone = TsT.getMissionZone(mission)
    if not zone then return true end
    x, y = tonumber(x), tonumber(y)
    if not x or not y then return false end
    local dx, dy = x - tonumber(zone.x), y - tonumber(zone.y)
    local radius = tonumber(zone.radius)
    return dx * dx + dy * dy <= radius * radius
end

-- Distance in tiles from (x, y) to the EDGE of the zone; 0 when inside it.
function TsT.getDistanceToMissionZone(mission, x, y)
    local zone = TsT.getMissionZone(mission)
    x, y = tonumber(x), tonumber(y)
    if not zone or not x or not y then return nil end
    local dx, dy = x - tonumber(zone.x), y - tonumber(zone.y)
    return math.max(0, math.sqrt(dx * dx + dy * dy) - tonumber(zone.radius))
end

function TsT.getMissionZoneName(mission)
    local zone = TsT.getMissionZone(mission)
    if not zone then return nil end
    local name = tostring(zone.name or "")
    if name == "" then return nil end
    return name
end

-- ============================================================
-- Kill targets. objectives.killTarget = "npc" turns the kill objective into a
-- hunt: objectives.kills then counts hostile NPCs (the NPCZ mod's bandits,
-- credited by server/TsT_NpcBridge.lua) instead of zombies. Like the zone, it
-- is a condition on the existing kill objective - the mission stays KILL or
-- MIXED - and it combines with a zone ("5 NPCs inside this circle").
-- ============================================================

-- "npc" or "zombie" (the default, and what every older mission is).
function TsT.getMissionKillTarget(mission)
    local target = mission and mission.objectives and mission.objectives.killTarget
    if target == "npc" then return "npc" end
    return "zombie"
end

-- Does the death of a `target` ("zombie" / "npc") at (x, y) count towards
-- this mission's kills? It must be the kind the mission asks for and, when
-- the mission has a zone, have happened inside it.
function TsT.missionCountsKill(mission, target, x, y)
    if TsT.getMissionKillTarget(mission) ~= (target or "zombie") then return false end
    return TsT.isInsideMissionZone(mission, x, y)
end

-- ============================================================
-- Sites. A zone mission may carry objectives.site =
-- { spawn = true, npcTier = 0-4, lootBag = 0-3 }. It turns the kill zone into
-- a place the SERVER prepares (see server/TsT_SiteManager.lua):
--
--   spawn    the server keeps enough targets inside the zone to finish the
--            mission while its holder is around: zombies, or - when the
--            mission hunts NPCs (objectives.killTarget) - a bandit group of
--            the NPCZ mod, of tier npcTier (0: a random one);
--   lootBag  when the last kill lands, a bag with random loot is dropped
--            where it happened (1 small, 2 medium, 3 large; 0: no bag).
--
-- Like the zone it sits on, a site is a condition on the kill objective, not
-- a mission type: it only exists alongside objectives.zone and
-- objectives.kills, and everything that handles KILL / MIXED keeps working.
-- ============================================================

TsT.SITE_MAX_NPC_TIER = 4
TsT.SITE_MAX_LOOT_BAG = 3
-- The bag of each loot tier. What goes inside is rolled by the server
-- (TsT.SiteManager.LOOT_TIERS); the client only shows the bag as a reward.
TsT.SITE_LOOT_BAGS = { "Base.Bag_Schoolbag", "Base.Bag_NormalHikingBag", "Base.Bag_BigHikingBag" }

-- The mission's site as { spawn = bool, npcTier = n, lootBag = n }, or nil
-- when it has none (no zone, no kills, or nothing switched on).
function TsT.getMissionSite(mission)
    local objectives = mission and mission.objectives
    local site = objectives and objectives.site
    if type(site) ~= "table" then return nil end
    if (tonumber(objectives.kills) or 0) <= 0 then return nil end
    if not TsT.getMissionZone(mission) then return nil end

    local lootBag = math.floor(tonumber(site.lootBag) or 0)
    if lootBag < 0 then lootBag = 0 end
    if lootBag > TsT.SITE_MAX_LOOT_BAG then lootBag = TsT.SITE_MAX_LOOT_BAG end
    local npcTier = math.floor(tonumber(site.npcTier) or 0)
    if npcTier < 0 or npcTier > TsT.SITE_MAX_NPC_TIER then npcTier = 0 end
    local spawn = site.spawn == true
    if not spawn and lootBag <= 0 then return nil end
    return { spawn = spawn, npcTier = npcTier, lootBag = lootBag }
end

-- Does the server populate this mission's zone?
function TsT.missionSpawnsTargets(mission)
    local site = TsT.getMissionSite(mission)
    return site ~= nil and site.spawn == true
end

-- Tier (1-3) of the bag dropped when the site is cleared, or 0 for none.
function TsT.getMissionLootBagTier(mission)
    local site = TsT.getMissionSite(mission)
    return site and site.lootBag or 0
end

-- Full type of that bag, or nil when the mission drops none.
function TsT.getMissionLootBagType(mission)
    return TsT.SITE_LOOT_BAGS[TsT.getMissionLootBagTier(mission)]
end
