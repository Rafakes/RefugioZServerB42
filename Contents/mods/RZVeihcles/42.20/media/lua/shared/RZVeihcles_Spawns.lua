require "VehicleZoneDefinition"

-- Register weights; the native world generator decides when and where to spawn.
local weights = { parkingstall = 0.4, good = 1.0, medium = 0.3,
    farm = 0.5, trailerpark = 0.2, junkyard = 0.2 }
for zoneName, weight in pairs(weights) do
    local zone = VehicleZoneDistribution[zoneName]
    if zone and zone.vehicles then
        zone.vehicles["Base.RZ_Silverado2018"] = { index = -1, spawnChance = weight }
    end
end

-- BMW M4 GT3: race car, very rare; only in nicer areas.
local gt3Weights = { parkingstall = 0.15, good = 0.3, sport = 0.5 }
for zoneName, weight in pairs(gt3Weights) do
    local zone = VehicleZoneDistribution[zoneName]
    if zone and zone.vehicles then
        zone.vehicles["Base.RZ_BMWM4GT3"] = { index = -1, spawnChance = weight }
        zone.vehicles["Base.RZ_BMWM3E92LB"] = { index = -1, spawnChance = weight * 0.15 }
        zone.vehicles["Base.RZ_BMWM4GT3Tuning"] = { index = -1, spawnChance = weight * 0.25 }
        zone.vehicles["Base.RZ_Porsche992GT3R"] = { index = -1, spawnChance = weight * 0.15 }
        zone.vehicles["Base.RZ_Porsche992GT3RSkeleton"] = { index = -1, spawnChance = weight * 0.075 }
        zone.vehicles["Base.RZ_Porsche992GT3RRoxy"] = { index = -1, spawnChance = weight * 0.075 }
        zone.vehicles["Base.RZ_VirginVR01"] = { index = -1, spawnChance = weight * 0.10 }
        zone.vehicles["Base.RZ_Ferrari312"] = { index = -1, spawnChance = weight * 0.10 }
        zone.vehicles["Base.RZ_Lotus49C"] = { index = -1, spawnChance = weight * 0.10 }
        zone.vehicles["Base.RZ_VR01RefugioZ"] = { index = -1, spawnChance = weight * 0.05 }
    end
end

-- GMC Motorhome: mostly trailer parks, rare elsewhere.
local motorhomeWeights = { trailerpark = 1.0, parkingstall = 0.15, good = 0.2, medium = 0.3, farm = 0.2 }
for zoneName, weight in pairs(motorhomeWeights) do
    local zone = VehicleZoneDistribution[zoneName]
    if zone and zone.vehicles then
        zone.vehicles["Base.RZ_GMCMotorhome"] = { index = -1, spawnChance = weight }
        zone.vehicles["Base.RZ_FordSuperVan4"] = { index = -1, spawnChance = weight * 0.15 }
        zone.vehicles["Base.RZ_Challenger2015"] = { index = -1, spawnChance = weight * 0.15 }
        zone.vehicles["Base.RZ_MAZ6440RR"] = { index = -1, spawnChance = weight * 0.15 }
    end
end
