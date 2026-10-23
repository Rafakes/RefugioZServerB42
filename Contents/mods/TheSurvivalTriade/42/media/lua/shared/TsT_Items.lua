-- ============================================================
-- TsT_Items.lua - Unified advanced-path shop catalog
-- Mod: The Survival Triade | Build 42
-- ============================================================

TsT = TsT or {}

-- Every advanced specialization uses this same catalog. Progression, caps and
-- tier unlocks remain tied to the player's currently selected specialization.
TsT.ShopItems = {
    -- Tier 1
    { id="shop_t1_sugar", tierMin=1, itemType="Base.Sugar", nome="Acucar", preco=20, count=1 },
    { id="shop_t1_salt", tierMin=1, itemType="Base.Salt", nome="Sal", preco=20, count=1 },
    { id="shop_t1_twine", tierMin=1, itemType="Base.Twine", nome="Barbante", preco=25, count=1 },
    { id="shop_t1_thread", tierMin=1, itemType="Base.Thread", nome="Linha", preco=30, count=1 },
    { id="shop_t1_vinegar", tierMin=1, itemType="Base.Vinegar2", nome="Vinagre", preco=30, count=1 },
    { id="shop_t1_fishing_hook", tierMin=1, itemType="Base.FishingHook", nome="Anzol", preco=30, count=1 },
    { id="shop_t1_worm", tierMin=1, itemType="Base.Worm", nome="Minhoca", preco=35, count=1 },
    { id="shop_t1_charcoal", tierMin=1, itemType="Base.Charcoal", nome="Carvao", preco=35, count=1 },
    { id="shop_t1_milk_bottle", tierMin=1, itemType="Base.MilkBottle", nome="Mamadeira", preco=40, count=1 },
    { id="shop_t1_milk_powder", tierMin=1, itemType="Base.AnimalMilkPowder", nome="Leite em Po", preco=40, count=1 },
    { id="shop_t1_cigarettes", tierMin=1, itemType="Base.CigarettePack", nome="Cigarro (maco)", preco=45, count=1 },
    { id="shop_t1_animal_feed", tierMin=1, itemType="Base.AnimalFeedBag", nome="Racao Animal", preco=50, count=1 },
    { id="shop_t1_nightstick", tierMin=1, itemType="Base.Nightstick", nome="Cassetete", preco=55, count=1 },
    { id="shop_t1_baseball_bat", tierMin=1, itemType="Base.BaseballBat", nome="Bastao de Baseball", preco=60, count=1 },
    { id="shop_t1_short_sword", tierMin=1, itemType="Base.ShortSword", nome="Espada Curta", preco=65, count=1 },
    { id="shop_t1_hunting_knife", tierMin=1, itemType="Base.HuntingKnife", nome="Faca de Caca", preco=70, count=1 },

    -- Tier 2
    { id="shop_t2_glue", tierMin=2, itemType="Base.Glue", nome="Cola Branca", preco=70, count=1 },
    { id="shop_t2_wood_glue", tierMin=2, itemType="Base.Woodglue", nome="Cola de Madeira", preco=70, count=1 },
    { id="shop_t2_wallpaper_paste", tierMin=2, itemType="Base.WallpaperPastePowder", nome="Cola de Papel de Parede", preco=70, count=1 },
    { id="shop_t2_whetstone", tierMin=2, itemType="Base.Whetstone", nome="Pedra de Amolar", preco=75, count=1 },
    { id="shop_t2_tweezers", tierMin=2, itemType="Base.Tweezers", nome="Pinca", preco=80, count=1 },
    { id="shop_t2_wire", tierMin=2, itemType="Base.Wire", nome="Arame", preco=80, count=1 },
    { id="shop_t2_alcohol_bandage", tierMin=2, itemType="Base.AlcoholBandage", nome="Lenco Esterilizado", preco=80, count=1 },
    { id="shop_t2_suture_needle", tierMin=2, itemType="Base.SutureNeedle", nome="Agulha de Sutura", preco=80, count=1 },
    { id="shop_t2_battery", tierMin=2, itemType="Base.Battery", nome="Pilha", preco=90, count=1 },
    { id="shop_t2_empty_jar", tierMin=2, itemType="Base.EmptyJar", nome="Pote de Conserva", preco=90, count=1 },
    { id="shop_t2_fishing_line", tierMin=2, itemType="Base.FishingLine", nome="Linha de Pesca", preco=90, count=1 },
    { id="shop_t2_fertilizer", tierMin=2, itemType="Base.Fertilizer", nome="Fertilizante", preco=100, count=1 },
    { id="shop_t2_leather_gloves", tierMin=2, itemType="Base.Gloves_LeatherGloves", nome="Luva de Couro", preco=100, count=1 },
    { id="shop_t2_wallpaper_beige_stripe", tierMin=2, itemType="Base.Wallpaper_BeigeStripe", nome="Papel de Parede Bege Listrado", preco=110, count=1 },
    { id="shop_t2_wallpaper_black_floral", tierMin=2, itemType="Base.Wallpaper_BlackFloral", nome="Papel de Parede Floral Preto", preco=110, count=1 },
    { id="shop_t2_wallpaper_blue_stripe", tierMin=2, itemType="Base.Wallpaper_BlueStripe", nome="Papel de Parede Azul Listrado", preco=110, count=1 },
    { id="shop_t2_wallpaper_green_diamond", tierMin=2, itemType="Base.Wallpaper_GreenDiamond", nome="Papel de Parede Verde Diamante", preco=110, count=1 },
    { id="shop_t2_wallpaper_green_floral", tierMin=2, itemType="Base.Wallpaper_GreenFloral", nome="Papel de Parede Floral Verde", preco=110, count=1 },
    { id="shop_t2_wallpaper_pink_chevron", tierMin=2, itemType="Base.Wallpaper_PinkChevron", nome="Papel de Parede Rosa Chevron", preco=110, count=1 },
    { id="shop_t2_wallpaper_pink_floral", tierMin=2, itemType="Base.Wallpaper_PinkFloral", nome="Papel de Parede Floral Rosa", preco=110, count=1 },
    { id="shop_t2_plaster_powder", tierMin=2, itemType="Base.PlasterPowder", nome="Gesso", preco=110, count=1 },
    { id="shop_t2_paint_black", tierMin=2, itemType="Base.PaintBlack", nome="Tinta Preta", preco=110, count=1 },
    { id="shop_t2_paint_blue", tierMin=2, itemType="Base.PaintBlue", nome="Tinta Azul", preco=110, count=1 },
    { id="shop_t2_paint_brown", tierMin=2, itemType="Base.PaintBrown", nome="Tinta Castanha", preco=110, count=1 },
    { id="shop_t2_paint_cyan", tierMin=2, itemType="Base.PaintCyan", nome="Tinta Ciano", preco=110, count=1 },
    { id="shop_t2_paint_green", tierMin=2, itemType="Base.PaintGreen", nome="Tinta Verde", preco=110, count=1 },
    { id="shop_t2_paint_grey", tierMin=2, itemType="Base.PaintGrey", nome="Tinta Cinzenta", preco=110, count=1 },
    { id="shop_t2_paint_light_blue", tierMin=2, itemType="Base.PaintLightBlue", nome="Tinta Azul Clara", preco=110, count=1 },
    { id="shop_t2_paint_light_brown", tierMin=2, itemType="Base.PaintLightBrown", nome="Tinta Castanha Clara", preco=110, count=1 },
    { id="shop_t2_paint_orange", tierMin=2, itemType="Base.PaintOrange", nome="Tinta Laranja", preco=110, count=1 },
    { id="shop_t2_paint_pink", tierMin=2, itemType="Base.PaintPink", nome="Tinta Rosa", preco=110, count=1 },
    { id="shop_t2_paint_purple", tierMin=2, itemType="Base.PaintPurple", nome="Tinta Roxa", preco=110, count=1 },
    { id="shop_t2_paint_red", tierMin=2, itemType="Base.PaintRed", nome="Tinta Vermelha", preco=110, count=1 },
    { id="shop_t2_paint_turquoise", tierMin=2, itemType="Base.PaintTurquoise", nome="Tinta Turquesa", preco=110, count=1 },
    { id="shop_t2_paint_white", tierMin=2, itemType="Base.PaintWhite", nome="Tinta Branca", preco=110, count=1 },
    { id="shop_t2_paint_yellow", tierMin=2, itemType="Base.PaintYellow", nome="Tinta Amarela", preco=110, count=1 },
    { id="shop_t2_bullets_9mm", tierMin=2, itemType="Base.Bullets9mmBox", nome="Caixa 9mm", preco=120, count=1 },
    { id="shop_t2_duct_tape", tierMin=2, itemType="Base.DuctTape", nome="Silver Tape", preco=140, count=1 },

    -- Tier 3
    { id="shop_t3_button", tierMin=3, itemType="Base.Button", nome="Botao", preco=140, count=1 },
    { id="shop_t3_buckle", tierMin=3, itemType="Base.Buckle", nome="Fivela", preco=140, count=1 },
    { id="shop_t3_clay", tierMin=3, itemType="Base.Clay", nome="Argila", preco=150, count=1 },
    { id="shop_t3_empty_sandbag", tierMin=3, itemType="Base.EmptySandbag", nome="Saco Vazio", preco=150, count=1 },
    { id="shop_t3_plank", tierMin=3, itemType="Base.Plank", nome="Tabuas", preco=160, count=1 },
    { id="shop_t3_rope", tierMin=3, itemType="Base.Rope", nome="Corda", preco=170, count=1 },
    { id="shop_t3_brain_tan", tierMin=3, itemType="Base.BrainTan", nome="Tigela com Tanino", preco=180, count=1 },
    { id="shop_t3_paintbrush", tierMin=3, itemType="Base.Paintbrush", nome="Pincel de Arte", preco=180, count=1 },
    { id="shop_t3_art_palette", tierMin=3, itemType="Lifestyle.paintPalette", nome="Paleta de Artista", preco=180, count=1 },
    { id="shop_t3_magazine", tierMin=3, itemType="Base.Magazine", nome="Revista Lifestyle", preco=200, count=1 },
    -- Vehicle-specific service manuals (KI5)
    { id="shop_t3_manual_vw_touran", tierMin=3, itemType="Base.04vwTouranMagazine", nome="Manual: Volkswagen Touran 04", preco=200, count=1 },
    { id="shop_t3_manual_geo_metro", tierMin=3, itemType="Base.91geoMetroMagazine", nome="Manual: Geo Metro 91", preco=200, count=1 },
    { id="shop_t3_manual_ford_taurus", tierMin=3, itemType="Base.93fordTaurusMagazine", nome="Manual: Ford Taurus 93", preco=200, count=1 },
    { id="shop_t3_manual_saturn_s", tierMin=3, itemType="Base.96saturnSseriesMagazine", nome="Manual: Saturn S-Series 96", preco=200, count=1 },
    { id="shop_t3_manual_nissan_gtr_73", tierMin=3, itemType="Base.73nissanGTRMagazine", nome="Manual: Nissan Skyline GT-R 73", preco=200, count=1 },
    { id="shop_t3_doorknob", tierMin=3, itemType="Base.Doorknob", nome="Macaneta", preco=200, count=1 },
    { id="shop_t3_hinge", tierMin=3, itemType="Base.Hinge", nome="Dobradiça", preco=200, count=1 },
    { id="shop_t3_nuts_bolts", tierMin=3, itemType="Base.NutsBolts", nome="Porcas e Parafusos", preco=200, count=1 },
    { id="shop_t3_torch", tierMin=3, itemType="Base.Torch", nome="Lanterna Grande", preco=220, count=1 },
    { id="shop_t3_angle_head_torch", tierMin=3, itemType="Base.FlashLight_AngleHead", nome="Lanterna Angular", preco=220, count=1 },
    { id="shop_t3_respirator_filters", tierMin=3, itemType="Base.RespiratorFilters", nome="Filtro Respirador", preco=240, count=1 },
    { id="shop_t3_gasmask_filter", tierMin=3, itemType="Base.GasmaskFilter", nome="Filtro Mascara de Gas", preco=240, count=1 },
    { id="shop_t3_crowbar", tierMin=3, itemType="Base.Crowbar", nome="Pe de Cabra", preco=250, count=1 },
    { id="shop_t3_metal_bar", tierMin=3, itemType="Base.MetalBar", nome="Bastao de Metal", preco=260, count=1 },
    { id="shop_t3_machete", tierMin=3, itemType="Base.Machete", nome="Machete", preco=280, count=1 },
    { id="shop_t3_generator", tierMin=3, itemType="Base.Generator", nome="Gerador", preco=280, count=1 },

    -- Tier 4
    { id="shop_t4_concrete_powder", tierMin=4, itemType="Base.ConcretePowder", nome="Saco de Cimento", preco=280, count=1 },
    { id="shop_t4_welding_rods", tierMin=4, itemType="Base.WeldingRods", nome="Vareta de Solda", preco=300, count=1 },
    { id="shop_t4_tire_pump", tierMin=4, itemType="Base.TirePump", nome="Spray para Pneu", preco=300, count=1 },
    { id="shop_t4_tire_piece", tierMin=4, itemType="Base.TirePiece", nome="Pedacos de Pneu", preco=300, count=1 },
    { id="shop_t4_tire_repair_kit", tierMin=4, itemType="damnCraft.TireRepairKit", nome="Tire Repair Kit", preco=330, count=1 },
    { id="shop_t4_plastic_welding_kit", tierMin=4, itemType="damnCraft.PlasticWeldingKit", nome="Plastic Welding Kit", preco=380, count=1 },
    -- Vehicle service manuals (KI5 / damnlib)
    { id="shop_t4_manual_emergency", tierMin=4, itemType="damnCraft.magEmergencyVehiclesMagazine", nome="Manual: Veiculos de Emergencia", preco=200, count=1 },
    { id="shop_t4_manual_military", tierMin=4, itemType="damnCraft.magMilitaryVehiclesMagazine", nome="Manual: Veiculos Militares", preco=200, count=1 },
    { id="shop_t4_manual_passenger_classic", tierMin=4, itemType="damnCraft.magPassengerClassicVehiclesMagazine", nome="Manual: Passageiros Classicos", preco=200, count=1 },
    { id="shop_t4_manual_passenger_mid", tierMin=4, itemType="damnCraft.magPassengerMidVehiclesMagazine", nome="Manual: Passageiros Era Media", preco=200, count=1 },
    { id="shop_t4_manual_passenger_modern", tierMin=4, itemType="damnCraft.magPassengerModernVehiclesMagazine", nome="Manual: Passageiros Modernos", preco=200, count=1 },
    { id="shop_t4_manual_performance", tierMin=4, itemType="damnCraft.magPerformanceVehiclesMagazine", nome="Manual: Carros de Performance", preco=200, count=1 },
    { id="shop_t4_manual_muscle", tierMin=4, itemType="damnCraft.magMuscleVehiclesMagazine", nome="Manual: Muscle Cars", preco=200, count=1 },
    { id="shop_t4_manual_suv", tierMin=4, itemType="damnCraft.magSportUtilityVehiclesMagazine", nome="Manual: SUVs", preco=200, count=1 },
    { id="shop_t4_manual_utility", tierMin=4, itemType="damnCraft.magUtilityVehiclesMagazine", nome="Manual: Veiculos Utilitarios", preco=200, count=1 },
    { id="shop_t4_manual_jdm", tierMin=4, itemType="damnCraft.magJdmVehiclesMagazine", nome="Manual: Carros Japoneses", preco=200, count=1 },
    { id="shop_t4_car_battery_1", tierMin=4, itemType="Base.CarBattery1", nome="Bateria Popular", preco=400, count=1 },
    { id="shop_t4_car_battery_charger", tierMin=4, itemType="Base.CarBatteryCharger", nome="Carregador de Baterias", preco=420, count=1 },
    { id="shop_t4_shotgun_shells", tierMin=4, itemType="Base.ShotgunShellsBox", nome="Caixa Shotgun", preco=450, count=1 },
    { id="shop_t4_bullets_45", tierMin=4, itemType="Base.Bullets45Box", nome="Caixa .45", preco=470, count=1 },

    -- Tier 5
    { id="shop_t5_axe", tierMin=5, itemType="Base.Axe", nome="Machado de Lenhador", preco=550, count=1 },
    { id="shop_t5_carpentry_chisel", tierMin=5, itemType="Base.CarpentryChisel", nome="Cinzel de Carpinteiro", preco=550, count=1 },
    { id="shop_t5_masons_chisel", tierMin=5, itemType="Base.MasonsChisel", nome="Cinzel de Pedreiro", preco=550, count=1 },
    { id="shop_t5_iron_bar", tierMin=5, itemType="Base.IronBar", nome="Barra de Ferro", preco=600, count=1 },
    { id="shop_t5_clip_9mm", tierMin=5, itemType="Base.9mmClip", nome="Carregador 9mm", preco=650, count=1 },
    { id="shop_t5_clip_45", tierMin=5, itemType="Base.45Clip", nome="Carregador .45", preco=700, count=1 },
    { id="shop_t5_clip_44", tierMin=5, itemType="Base.44Clip", nome="Carregador .44", preco=750, count=1 },
    { id="shop_t5_ammo_straps", tierMin=5, itemType="Base.AmmoStraps", nome="Bandoleira de Municao", preco=800, count=1 },
    { id="shop_t5_whetstone", tierMin=5, itemType="Base.Whetstone", nome="Afiador de Laminas", preco=850, count=1 },
    { id="shop_t5_steel_bar", tierMin=5, itemType="Base.SteelBar", nome="Barra de Aco", preco=900, count=1 },
    { id="shop_t5_old_tire", tierMin=5, itemType="Base.OldTire1", nome="Pneu Velho Standard", preco=900, count=1 },
    { id="shop_t5_normal_tire", tierMin=5, itemType="Base.NormalTire1", nome="Pneu Normal Standard", preco=950, count=1 },
    { id="shop_t5_normal_brake", tierMin=5, itemType="Base.NormalBrake1", nome="Freio Normal Standard", preco=950, count=1 },
    { id="shop_t5_normal_suspension", tierMin=5, itemType="Base.NormalSuspension1", nome="Suspensao Normal Standard", preco=950, count=1 },
    { id="shop_t5_car_battery_2", tierMin=5, itemType="Base.CarBattery2", nome="Bateria de Carro Esportiva", preco=1000, count=1 },
    { id="shop_t5_car_battery_3", tierMin=5, itemType="Base.CarBattery3", nome="Bateria de Carro Pesada", preco=1050, count=1 },
    { id="shop_t5_steel_block", tierMin=5, itemType="Base.SteelBlock", nome="Bloco de Aco", preco=1100, count=1 },
    { id="shop_t5_bullets_556", tierMin=5, itemType="Base.556Box", nome="Caixa 5.56", preco=1100, count=1 },
    { id="shop_t5_bullets_308", tierMin=5, itemType="Base.308Box", nome="Caixa .308", preco=1150, count=1 },
    { id="shop_t5_shears", tierMin=5, itemType="Base.SheepElectricShears", nome="Tosquiadeira Eletrica", preco=1150, count=1 },
    { id="shop_t5_engine_parts", tierMin=5, itemType="Base.EngineParts", nome="Peca de Reposicao de Motor", preco=1150, count=1 },
    { id="shop_t5_ghillie_top", tierMin=5, itemType="Base.Ghillie_Top", nome="Ghillie Top", preco=1180, count=1 },
    { id="shop_t5_ghillie_trousers", tierMin=5, itemType="Base.Ghillie_Trousers", nome="Ghillie Pants", preco=1180, count=1 },
    { id="shop_t5_sword", tierMin=5, itemType="Base.Sword", nome="Espada", preco=1190, count=1 },
    { id="shop_t5_money_bundle", tierMin=5, itemType="Base.MoneyBundle", nome="Maco de Dinheiro ($100)", preco=1200, count=1 },
}

function TsT.getShopItemById(id)
    for _, item in ipairs(TsT.ShopItems) do
        if item.id == id then return item end
    end
    return nil
end

-- One shared catalog for every specialization: the only gate is the tier,
-- which comes from the player's best specialization (TsT.getBestTier).
-- Accepts either the player's data table or a raw tier number.
function TsT.getItensLoja(dataOrTier, includeLocked)
    local tier
    if type(dataOrTier) == "table" then
        tier = TsT.getBestTier(dataOrTier)
    else
        tier = tonumber(dataOrTier) or 1
    end

    local result = {}
    for _, item in ipairs(TsT.ShopItems) do
        if includeLocked or item.tierMin <= tier then
            local copy = {}
            for k, v in pairs(item) do copy[k] = v end
            copy.locked = (item.tierMin or 1) > tier
            table.insert(result, copy)
        end
    end
    return result
end
