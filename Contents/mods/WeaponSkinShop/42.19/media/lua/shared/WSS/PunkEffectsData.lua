local CamoFinishes = require "WSS/CamoFinishes"
local data = { finishes = { acidgrin = true, pinkriot = true, deadstatic = true },
    parts = {
        ["MarzGuns.AA12"] = {
            acidgrin = "WeaponSkinShop.PunkParts_AA12_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_AA12_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_AA12_DeadStatic",
        },
        ["MarzGuns.AK47"] = {
            acidgrin = "WeaponSkinShop.PunkParts_AK47_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_AK47_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_AK47_DeadStatic",
        },
        ["MarzGuns.AK74"] = {
            acidgrin = "WeaponSkinShop.PunkParts_AK74_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_AK74_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_AK74_DeadStatic",
        },
        ["MarzGuns.AKS74U"] = {
            acidgrin = "WeaponSkinShop.PunkParts_AKS74U_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_AKS74U_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_AKS74U_DeadStatic",
        },
        ["MarzGuns.AR15"] = {
            acidgrin = "WeaponSkinShop.PunkParts_AR15_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_AR15_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_AR15_DeadStatic",
        },
        ["MarzGuns.ASVAL"] = {
            acidgrin = "WeaponSkinShop.PunkParts_ASVAL_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_ASVAL_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_ASVAL_DeadStatic",
        },
        ["MarzGuns.BAR"] = {
            acidgrin = "WeaponSkinShop.PunkParts_BAR_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_BAR_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_BAR_DeadStatic",
        },
        ["MarzGuns.BENELLI_M4"] = {
            acidgrin = "WeaponSkinShop.PunkParts_BENELLI_M4_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_BENELLI_M4_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_BENELLI_M4_DeadStatic",
        },
        ["MarzGuns.CAMP_CARBINE"] = {
            acidgrin = "WeaponSkinShop.PunkParts_CAMP_CARBINE_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_CAMP_CARBINE_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_CAMP_CARBINE_DeadStatic",
        },
        ["MarzGuns.CAR15"] = {
            acidgrin = "WeaponSkinShop.PunkParts_CAR15_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_CAR15_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_CAR15_DeadStatic",
        },
        ["MarzGuns.COLT_SINGLE"] = {
            acidgrin = "WeaponSkinShop.PunkParts_COLT_SINGLE_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_COLT_SINGLE_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_COLT_SINGLE_DeadStatic",
        },
        ["MarzGuns.DEAGLE"] = {
            acidgrin = "WeaponSkinShop.PunkParts_DEAGLE_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_DEAGLE_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_DEAGLE_DeadStatic",
        },
        ["MarzGuns.DETECTIVE_38"] = {
            acidgrin = "WeaponSkinShop.PunkParts_DETECTIVE_38_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_DETECTIVE_38_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_DETECTIVE_38_DeadStatic",
        },
        ["MarzGuns.DOUBLEBARREL"] = {
            acidgrin = "WeaponSkinShop.PunkParts_DOUBLEBARREL_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_DOUBLEBARREL_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_DOUBLEBARREL_DeadStatic",
        },
        ["MarzGuns.FAL"] = {
            acidgrin = "WeaponSkinShop.PunkParts_FAL_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_FAL_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_FAL_DeadStatic",
        },
        ["MarzGuns.FAMAS"] = {
            acidgrin = "WeaponSkinShop.PunkParts_FAMAS_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_FAMAS_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_FAMAS_DeadStatic",
        },
        ["MarzGuns.FNC"] = {
            acidgrin = "WeaponSkinShop.PunkParts_FNC_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_FNC_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_FNC_DeadStatic",
        },
        ["MarzGuns.G3"] = {
            acidgrin = "WeaponSkinShop.PunkParts_G3_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_G3_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_G3_DeadStatic",
        },
        ["MarzGuns.G36"] = {
            acidgrin = "WeaponSkinShop.PunkParts_G36_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_G36_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_G36_DeadStatic",
        },
        ["MarzGuns.G36C"] = {
            acidgrin = "WeaponSkinShop.PunkParts_G36C_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_G36C_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_G36C_DeadStatic",
        },
        ["MarzGuns.HIPOWER"] = {
            acidgrin = "WeaponSkinShop.PunkParts_HIPOWER_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_HIPOWER_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_HIPOWER_DeadStatic",
        },
        ["MarzGuns.M14"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M14_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M14_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M14_DeadStatic",
        },
        ["MarzGuns.M16A1"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M16A1_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M16A1_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M16A1_DeadStatic",
        },
        ["MarzGuns.M16A2"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M16A2_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M16A2_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M16A2_DeadStatic",
        },
        ["MarzGuns.M16A2_M203"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M16A2_M203_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M16A2_M203_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M16A2_M203_DeadStatic",
        },
        ["MarzGuns.M16A3"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M16A3_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M16A3_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M16A3_DeadStatic",
        },
        ["MarzGuns.M1895"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M1895_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M1895_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M1895_DeadStatic",
        },
        ["MarzGuns.M1903"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M1903_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M1903_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M1903_DeadStatic",
        },
        ["MarzGuns.M1911"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M1911_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M1911_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M1911_DeadStatic",
        },
        ["MarzGuns.M1_GARAND"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M1_GARAND_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M1_GARAND_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M1_GARAND_DeadStatic",
        },
        ["MarzGuns.M203_Weapon"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M203_Weapon_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M203_Weapon_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M203_Weapon_DeadStatic",
        },
        ["MarzGuns.M24"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M24_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M24_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M24_DeadStatic",
        },
        ["MarzGuns.M4A1"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M4A1_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M4A1_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M4A1_DeadStatic",
        },
        ["MarzGuns.M60"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M60_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M60_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M60_DeadStatic",
        },
        ["MarzGuns.M79"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M79_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M79_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M79_DeadStatic",
        },
        ["MarzGuns.M92FS"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M92FS_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M92FS_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M92FS_DeadStatic",
        },
        ["MarzGuns.M93R"] = {
            acidgrin = "WeaponSkinShop.PunkParts_M93R_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_M93R_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_M93R_DeadStatic",
        },
        ["MarzGuns.MAC10"] = {
            acidgrin = "WeaponSkinShop.PunkParts_MAC10_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_MAC10_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_MAC10_DeadStatic",
        },
        ["MarzGuns.MASTERKEY_Weapon"] = {
            acidgrin = "WeaponSkinShop.PunkParts_MASTERKEY_Weapon_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_MASTERKEY_Weapon_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_MASTERKEY_Weapon_DeadStatic",
        },
        ["MarzGuns.MINI_14"] = {
            acidgrin = "WeaponSkinShop.PunkParts_MINI_14_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_MINI_14_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_MINI_14_DeadStatic",
        },
        ["MarzGuns.MODEL_70"] = {
            acidgrin = "WeaponSkinShop.PunkParts_MODEL_70_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_MODEL_70_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_MODEL_70_DeadStatic",
        },
        ["MarzGuns.MOSIN"] = {
            acidgrin = "WeaponSkinShop.PunkParts_MOSIN_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_MOSIN_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_MOSIN_DeadStatic",
        },
        ["MarzGuns.MOSSBERG_590"] = {
            acidgrin = "WeaponSkinShop.PunkParts_MOSSBERG_590_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_MOSSBERG_590_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_MOSSBERG_590_DeadStatic",
        },
        ["MarzGuns.MP412"] = {
            acidgrin = "WeaponSkinShop.PunkParts_MP412_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_MP412_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_MP412_DeadStatic",
        },
        ["MarzGuns.MP5"] = {
            acidgrin = "WeaponSkinShop.PunkParts_MP5_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_MP5_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_MP5_DeadStatic",
        },
        ["MarzGuns.MP5A2"] = {
            acidgrin = "WeaponSkinShop.PunkParts_MP5A2_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_MP5A2_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_MP5A2_DeadStatic",
        },
        ["MarzGuns.MP5K"] = {
            acidgrin = "WeaponSkinShop.PunkParts_MP5K_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_MP5K_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_MP5K_DeadStatic",
        },
        ["MarzGuns.MP5SD"] = {
            acidgrin = "WeaponSkinShop.PunkParts_MP5SD_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_MP5SD_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_MP5SD_DeadStatic",
        },
        ["MarzGuns.P226"] = {
            acidgrin = "WeaponSkinShop.PunkParts_P226_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_P226_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_P226_DeadStatic",
        },
        ["MarzGuns.PSG1"] = {
            acidgrin = "WeaponSkinShop.PunkParts_PSG1_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_PSG1_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_PSG1_DeadStatic",
        },
        ["MarzGuns.PYTHON"] = {
            acidgrin = "WeaponSkinShop.PunkParts_PYTHON_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_PYTHON_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_PYTHON_DeadStatic",
        },
        ["MarzGuns.REMINGTON_700"] = {
            acidgrin = "WeaponSkinShop.PunkParts_REMINGTON_700_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_REMINGTON_700_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_REMINGTON_700_DeadStatic",
        },
        ["MarzGuns.REMINGTON_870"] = {
            acidgrin = "WeaponSkinShop.PunkParts_REMINGTON_870_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_REMINGTON_870_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_REMINGTON_870_DeadStatic",
        },
        ["MarzGuns.RHINO"] = {
            acidgrin = "WeaponSkinShop.PunkParts_RHINO_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_RHINO_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_RHINO_DeadStatic",
        },
        ["MarzGuns.SKS"] = {
            acidgrin = "WeaponSkinShop.PunkParts_SKS_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_SKS_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_SKS_DeadStatic",
        },
        ["MarzGuns.SPAS12"] = {
            acidgrin = "WeaponSkinShop.PunkParts_SPAS12_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_SPAS12_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_SPAS12_DeadStatic",
        },
        ["MarzGuns.STEVENS_555"] = {
            acidgrin = "WeaponSkinShop.PunkParts_STEVENS_555_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_STEVENS_555_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_STEVENS_555_DeadStatic",
        },
        ["MarzGuns.SVD"] = {
            acidgrin = "WeaponSkinShop.PunkParts_SVD_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_SVD_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_SVD_DeadStatic",
        },
        ["MarzGuns.SW629"] = {
            acidgrin = "WeaponSkinShop.PunkParts_SW629_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_SW629_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_SW629_DeadStatic",
        },
        ["MarzGuns.TEC9"] = {
            acidgrin = "WeaponSkinShop.PunkParts_TEC9_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_TEC9_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_TEC9_DeadStatic",
        },
        ["MarzGuns.THOMPSON"] = {
            acidgrin = "WeaponSkinShop.PunkParts_THOMPSON_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_THOMPSON_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_THOMPSON_DeadStatic",
        },
        ["MarzGuns.TOZ34"] = {
            acidgrin = "WeaponSkinShop.PunkParts_TOZ34_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_TOZ34_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_TOZ34_DeadStatic",
        },
        ["MarzGuns.TRENCHGUN"] = {
            acidgrin = "WeaponSkinShop.PunkParts_TRENCHGUN_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_TRENCHGUN_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_TRENCHGUN_DeadStatic",
        },
        ["MarzGuns.USP"] = {
            acidgrin = "WeaponSkinShop.PunkParts_USP_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_USP_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_USP_DeadStatic",
        },
        ["MarzGuns.VP70M"] = {
            acidgrin = "WeaponSkinShop.PunkParts_VP70M_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_VP70M_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_VP70M_DeadStatic",
        },
        ["MarzGuns.W1873"] = {
            acidgrin = "WeaponSkinShop.PunkParts_W1873_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_W1873_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_W1873_DeadStatic",
        },
        ["MarzGuns.W1873_CARBINE"] = {
            acidgrin = "WeaponSkinShop.PunkParts_W1873_CARBINE_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_W1873_CARBINE_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_W1873_CARBINE_DeadStatic",
        },
        ["MarzGuns.W1887"] = {
            acidgrin = "WeaponSkinShop.PunkParts_W1887_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_W1887_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_W1887_DeadStatic",
        },
        ["MarzGuns.W1894"] = {
            acidgrin = "WeaponSkinShop.PunkParts_W1894_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_W1894_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_W1894_DeadStatic",
        },
        ["MarzGuns.XM177"] = {
            acidgrin = "WeaponSkinShop.PunkParts_XM177_AcidGrin",
            pinkriot = "WeaponSkinShop.PunkParts_XM177_PinkRiot",
            deadstatic = "WeaponSkinShop.PunkParts_XM177_DeadStatic",
        },
    }, flashes = {
        acidgrin = {
            ["muzzle_flash_handgun"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun_AcidGrin",
            ["Base.muzzle_flash_handgun"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun_AcidGrin",
            ["muzzle_flash_handgun02"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun02_AcidGrin",
            ["Base.muzzle_flash_handgun02"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun02_AcidGrin",
            ["muzzle_flash_handgun03"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun03_AcidGrin",
            ["Base.muzzle_flash_handgun03"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun03_AcidGrin",
            ["muzzle_flash_hunting_rifle"] = "WeaponSkinShop.PunkFlash_muzzle_flash_hunting_rifle_AcidGrin",
            ["Base.muzzle_flash_hunting_rifle"] = "WeaponSkinShop.PunkFlash_muzzle_flash_hunting_rifle_AcidGrin",
            ["muzzle_flash_revolver"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_AcidGrin",
            ["Base.muzzle_flash_revolver"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_AcidGrin",
            ["muzzle_flash_revolver_long"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_long_AcidGrin",
            ["Base.muzzle_flash_revolver_long"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_long_AcidGrin",
            ["muzzle_flash_revolver_short"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_short_AcidGrin",
            ["Base.muzzle_flash_revolver_short"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_short_AcidGrin",
            ["muzzle_flash_shotgun"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_AcidGrin",
            ["Base.muzzle_flash_shotgun"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_AcidGrin",
            ["muzzle_flash_shotgun_double_barrel"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_AcidGrin",
            ["Base.muzzle_flash_shotgun_double_barrel"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_AcidGrin",
            ["muzzle_flash_shotgun_double_barrel_sawed_off"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_sawed_off_AcidGrin",
            ["Base.muzzle_flash_shotgun_double_barrel_sawed_off"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_sawed_off_AcidGrin",
        },
        pinkriot = {
            ["muzzle_flash_handgun"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun_PinkRiot",
            ["Base.muzzle_flash_handgun"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun_PinkRiot",
            ["muzzle_flash_handgun02"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun02_PinkRiot",
            ["Base.muzzle_flash_handgun02"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun02_PinkRiot",
            ["muzzle_flash_handgun03"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun03_PinkRiot",
            ["Base.muzzle_flash_handgun03"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun03_PinkRiot",
            ["muzzle_flash_hunting_rifle"] = "WeaponSkinShop.PunkFlash_muzzle_flash_hunting_rifle_PinkRiot",
            ["Base.muzzle_flash_hunting_rifle"] = "WeaponSkinShop.PunkFlash_muzzle_flash_hunting_rifle_PinkRiot",
            ["muzzle_flash_revolver"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_PinkRiot",
            ["Base.muzzle_flash_revolver"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_PinkRiot",
            ["muzzle_flash_revolver_long"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_long_PinkRiot",
            ["Base.muzzle_flash_revolver_long"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_long_PinkRiot",
            ["muzzle_flash_revolver_short"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_short_PinkRiot",
            ["Base.muzzle_flash_revolver_short"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_short_PinkRiot",
            ["muzzle_flash_shotgun"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_PinkRiot",
            ["Base.muzzle_flash_shotgun"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_PinkRiot",
            ["muzzle_flash_shotgun_double_barrel"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_PinkRiot",
            ["Base.muzzle_flash_shotgun_double_barrel"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_PinkRiot",
            ["muzzle_flash_shotgun_double_barrel_sawed_off"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_sawed_off_PinkRiot",
            ["Base.muzzle_flash_shotgun_double_barrel_sawed_off"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_sawed_off_PinkRiot",
        },
        deadstatic = {
            ["muzzle_flash_handgun"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun_DeadStatic",
            ["Base.muzzle_flash_handgun"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun_DeadStatic",
            ["muzzle_flash_handgun02"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun02_DeadStatic",
            ["Base.muzzle_flash_handgun02"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun02_DeadStatic",
            ["muzzle_flash_handgun03"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun03_DeadStatic",
            ["Base.muzzle_flash_handgun03"] = "WeaponSkinShop.PunkFlash_muzzle_flash_handgun03_DeadStatic",
            ["muzzle_flash_hunting_rifle"] = "WeaponSkinShop.PunkFlash_muzzle_flash_hunting_rifle_DeadStatic",
            ["Base.muzzle_flash_hunting_rifle"] = "WeaponSkinShop.PunkFlash_muzzle_flash_hunting_rifle_DeadStatic",
            ["muzzle_flash_revolver"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_DeadStatic",
            ["Base.muzzle_flash_revolver"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_DeadStatic",
            ["muzzle_flash_revolver_long"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_long_DeadStatic",
            ["Base.muzzle_flash_revolver_long"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_long_DeadStatic",
            ["muzzle_flash_revolver_short"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_short_DeadStatic",
            ["Base.muzzle_flash_revolver_short"] = "WeaponSkinShop.PunkFlash_muzzle_flash_revolver_short_DeadStatic",
            ["muzzle_flash_shotgun"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_DeadStatic",
            ["Base.muzzle_flash_shotgun"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_DeadStatic",
            ["muzzle_flash_shotgun_double_barrel"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_DeadStatic",
            ["Base.muzzle_flash_shotgun_double_barrel"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_DeadStatic",
            ["muzzle_flash_shotgun_double_barrel_sawed_off"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_sawed_off_DeadStatic",
            ["Base.muzzle_flash_shotgun_double_barrel_sawed_off"] = "WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_sawed_off_DeadStatic",
        },
    }, reverseFlashes = {
        ["WeaponSkinShop.PunkFlash_muzzle_flash_handgun_AcidGrin"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_handgun02_AcidGrin"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_handgun03_AcidGrin"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_hunting_rifle_AcidGrin"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_revolver_AcidGrin"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_revolver_long_AcidGrin"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_revolver_short_AcidGrin"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_AcidGrin"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_AcidGrin"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_sawed_off_AcidGrin"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_handgun_PinkRiot"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_handgun02_PinkRiot"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_handgun03_PinkRiot"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_hunting_rifle_PinkRiot"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_revolver_PinkRiot"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_revolver_long_PinkRiot"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_revolver_short_PinkRiot"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_PinkRiot"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_PinkRiot"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_sawed_off_PinkRiot"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_handgun_DeadStatic"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_handgun02_DeadStatic"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_handgun03_DeadStatic"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_hunting_rifle_DeadStatic"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_revolver_DeadStatic"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_revolver_long_DeadStatic"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_revolver_short_DeadStatic"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_DeadStatic"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_DeadStatic"] = true,
        ["WeaponSkinShop.PunkFlash_muzzle_flash_shotgun_double_barrel_sawed_off_DeadStatic"] = true,
    }
}
-- Legendary skull finishes reuse the validated render/flash projection.
local legendary = { necrogold = "NecroGold", soulfrost = "SoulFrost", bloodreign = "BloodReign" }
data.legendary = {}
for id, suffix in pairs(legendary) do
    data.finishes[id] = true
    data.legendary[id] = true
    for _, parts in pairs(data.parts) do
        if parts.deadstatic then parts[id] = string.gsub(parts.deadstatic, "DeadStatic", suffix) end
    end
    data.flashes[id] = {}
    for base, model in pairs(data.flashes.deadstatic) do
        local target = string.gsub(model, "DeadStatic", suffix)
        data.flashes[id][base] = target
        data.reverseFlashes[target] = true
    end
end
-- Tactical camos recolor parts while keeping the weapon's normal muzzle flash.
for _, camo in ipairs(CamoFinishes) do
    data.finishes[camo.id] = true
    for fullType, parts in pairs(data.parts) do
        if parts.deadstatic and (not camo.fullType or camo.fullType == fullType) then
            parts[camo.id] = parts.deadstatic:gsub("DeadStatic$", camo.suffix)
        end
    end
end
return data
