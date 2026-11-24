-- Visual/animation registration only. Vehicle state remains native/server-owned.
require "Hooks/DAMN_EnterAnimations"
require "Vehicles/ISUI/ISCarMechanicsOverlay"

DAMN.EnterAnimations:registerVehicleScript("Base.RZ_Silverado2018", "basic")
ISCarMechanicsOverlay.CarList["Base.RZ_Silverado2018"] = {
    imgPrefix = "4door_", x = 10, y = 0
}

DAMN.EnterAnimations:registerVehicleScript("Base.RZ_BMWM4GT3", "basic")
ISCarMechanicsOverlay.CarList["Base.RZ_BMWM4GT3"] = {
    imgPrefix = "sportscar_", x = 10, y = 0
}

DAMN.EnterAnimations:registerVehicleScript("Base.RZ_GMCMotorhome", "basic")
ISCarMechanicsOverlay.CarList["Base.RZ_GMCMotorhome"] = {
    imgPrefix = "van_", x = 10, y = 0
}

DAMN.EnterAnimations:registerVehicleScript("Base.RZ_BMWM4GT3Tuning", "basic")
ISCarMechanicsOverlay.CarList["Base.RZ_BMWM4GT3Tuning"] = {
    imgPrefix = "sportscar_", x = 10, y = 0
}

ISCarMechanicsOverlay.CarList["Base.RZ_VirginVR01"] = { imgPrefix = "sportscar_", x = 10, y = 0 }

ISCarMechanicsOverlay.CarList["Base.RZ_VR01RefugioZ"] = ISCarMechanicsOverlay.CarList["Base.RZ_VirginVR01"]

DAMN.EnterAnimations:registerVehicleScript("Base.RZ_Porsche992GT3R", "basic")
DAMN.EnterAnimations:registerVehicleScript("Base.RZ_Porsche992GT3RSkeleton", "basic")
DAMN.EnterAnimations:registerVehicleScript("Base.RZ_Porsche992GT3RRoxy", "basic")
ISCarMechanicsOverlay.CarList["Base.RZ_Porsche992GT3R"] = { imgPrefix = "sportscar_", x = 10, y = 0 }

ISCarMechanicsOverlay.CarList["Base.RZ_Lotus49C"] = ISCarMechanicsOverlay.CarList["Base.RZ_VirginVR01"]

ISCarMechanicsOverlay.CarList["Base.RZ_Ferrari312"] = ISCarMechanicsOverlay.CarList["Base.RZ_VirginVR01"]

DAMN.EnterAnimations:registerVehicleScript("Base.RZ_MAZ6440RR", "basic")
ISCarMechanicsOverlay.CarList["Base.RZ_MAZ6440RR"] = { imgPrefix = "van_", x = 10, y = 0 }

DAMN.EnterAnimations:registerVehicleScript("Base.RZ_Challenger2015", "basic")
ISCarMechanicsOverlay.CarList["Base.RZ_Challenger2015"] = { imgPrefix = "sportscar_", x = 10, y = 0 }

DAMN.EnterAnimations:registerVehicleScript("Base.RZ_FordSuperVan4", "basic")
ISCarMechanicsOverlay.CarList["Base.RZ_FordSuperVan4"] = { imgPrefix = "sportscar_", x = 10, y = 0 }

DAMN.EnterAnimations:registerVehicleScript("Base.RZ_BMWM3E92LB", "basic")
ISCarMechanicsOverlay.CarList["Base.RZ_BMWM3E92LB"] = { imgPrefix = "sportscar_", x = 10, y = 0 }
