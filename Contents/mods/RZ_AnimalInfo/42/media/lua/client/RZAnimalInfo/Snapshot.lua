--[[ RZAnimalInfo/Snapshot.lua --------------------------------------------------------------------

    Le um IsoAnimal e devolve um "retrato" (tabela simples) para Rules.lua e para a janela.
    So le dados que o proprio jogo ja sincroniza com o cliente (AnimalPacket: idade, peso, leite,
    la, estresse, saude, fome, sede, gestacao, ovo fertilizado, descanso do macho) e o genoma.
    Nenhum comando de rede. Cada leitura Java e protegida (pcall): metodo ausente = campo nil.

    O unico dado que o cliente NAO tem e o intervalo apos o parto (lastPregnancyTime). Ele vem do
    servidor sob demanda (Entry.lua -> RZAnimalInfo.requestCooldown) e fica em cache aqui.
]]

require "RZAnimalInfo/Rules"

RZAnimalInfo = RZAnimalInfo or {}
local Snap = {}
RZAnimalInfo.Snapshot = Snap

local MAX_ZONE_SCAN = 200          -- teto de animais lidos na zona por leitura
Snap.cooldownCache = {}             -- [animalID] = { days = n, at = ms }

local function call(obj, method, ...)
    if not obj then return nil end
    local f = obj[method]
    if not f then return nil end
    local ok, v = pcall(f, obj, ...)
    if ok then return v end
    return nil
end

local function listToTable(jl, cap)
    local out = {}
    if not jl then return out end
    local n = call(jl, "size") or 0
    if cap and n > cap then n = cap end
    for i = 0, n - 1 do
        local v = call(jl, "get", i)
        if v ~= nil then out[#out + 1] = v end
    end
    return out
end

local function defsOf(animalType)
    local all = AnimalDefinitions and AnimalDefinitions.animals
    return (all and animalType and all[animalType]) or {}
end
Snap.defsOf = defsOf

local function geneValue(animal, name)
    local allele = call(animal, "getUsedGene", name)
    return allele and call(allele, "getCurrentValue") or nil
end

local function days(animal)
    local data = call(animal, "getData")
    local d = tonumber(call(data, "getDaysSurvived")) or 0
    local a = tonumber(call(data, "getAge")) or 0
    if a > d then d = a end
    return d
end

local function disorders(animal)
    local out = {}
    for _, v in ipairs(listToTable(call(animal, "getGeneticDisorder"))) do
        out[#out + 1] = string.lower(tostring(v))
    end
    return out
end

-- Parceiro em potencial (outro animal da mesma zona conectada) visto pelas regras do Java.
local function partnerOf(s, other)
    if other == nil or other == s.__animal then return nil end
    local female = call(other, "isFemale")
    local otype = call(other, "getAnimalType")
    local data = call(other, "getData")
    if s.female then
        if female then return nil end
        if defsOf(otype).mate ~= s.type then return nil end
        return {
            adult = days(other) >= (tonumber(call(other, "getMinAgeForBaby")) or 0),
            ready = (tonumber(call(data, "getLastImpregnatePeriod", nil)) or -1) == 0,
            fertility = geneValue(other, "fertility"),
            disorders = disorders(other),
            geriatricPct = tonumber(call(data, "getGeriatricPercentage")) or 0,
        }
    end
    if not female or otype ~= s.mate then return nil end
    return {
        adult = days(other) >= (tonumber(call(other, "getMinAgeForBaby")) or 0),
        ready = call(data, "canBePregnant") == true,
        fertility = geneValue(other, "fertility"),
        disorders = disorders(other),
        geriatricPct = tonumber(call(data, "getGeriatricPercentage")) or 0,
    }
end

--- Retrato completo. `opts.zone` = false pula a varredura da zona (mais barato);
--- `opts.skill` = nivel de Pecuaria usado nos textos do jogo (saude, estresse, idade).
function Snap.read(animal, opts)
    opts = opts or {}
    local data = call(animal, "getData")
    local atype = call(animal, "getAnimalType")
    local def = defsOf(atype)
    local s = { __animal = animal, type = atype }

    s.id = call(animal, "getAnimalID")
    s.onlineID = call(animal, "getOnlineID")
    s.name = call(animal, "getCustomName") or call(animal, "getFullName") or tostring(atype)
    local breed = call(data, "getBreed")
    s.breed = breed and call(breed, "getName") or nil
    s.icon = call(animal, "getInventoryIconTexture")

    s.female = call(animal, "isFemale") == true
    s.baby = call(animal, "isBaby") == true
    s.wild = call(animal, "isWild") == true
    s.geriatric = call(animal, "isGeriatric") == true
    s.geriatricPct = tonumber(call(data, "getGeriatricPercentage")) or 0
    s.held = call(animal, "isHeld") == true
    s.inHutch = call(animal, "getHutch") ~= nil
    s.inVehicle = call(animal, "getVehicle") ~= nil
    local zone = call(animal, "getDZone")
    s.inZone = zone ~= nil
    s.zoneName = zone and call(zone, "getName") or nil

    -- textos do proprio jogo para o nivel do jogador (modo "igual ao vanilla")
    local lvl = tonumber(opts.skill) or 10
    s.healthText = call(animal, "getHealthText", false, lvl)
    s.stressText = call(animal, "getStressTxt", false, lvl)
    s.ageText = call(animal, "getAgeText", false, lvl)

    s.health = tonumber(call(animal, "getHealth")) or 0
    s.hunger = tonumber(call(animal, "getHunger")) or 0
    s.thirst = tonumber(call(animal, "getThirst")) or 0
    s.stress = tonumber(call(animal, "getStress")) or 0
    s.weight = tonumber(call(data, "getWeight")) or 0

    s.days = days(animal)
    s.minAgeForBaby = tonumber(call(animal, "getMinAgeForBaby")) or tonumber(def.minAgeForBaby) or 0
    s.babyType = call(animal, "getBabyType") or def.babyType
    s.mate = call(animal, "getMate") or def.mate
    s.eggsPerDay = tonumber(call(animal, "getEggsPerDay")) or tonumber(def.eggsPerDay) or 0

    s.pregnant = call(data, "isPregnant") == true
    s.pregnancyTime = tonumber(call(data, "getPregnancyTime")) or 0
    s.pregnantPeriod = tonumber(call(data, "getPregnantPeriod")) or tonumber(def.pregnantPeriod) or 0
    s.fertilized = call(data, "isFertilized") == true
    s.fertilizedTime = tonumber(call(data, "getFertilizedTime")) or 0
    s.fertilizedTimeMax = tonumber(call(animal, "getFertilizedTimeMax")) or tonumber(def.fertilizedTimeMax) or 0
    s.impregnateHours = tonumber(call(data, "getLastImpregnatePeriod", nil))
    s.minBaby, s.maxBaby = tonumber(def.minBaby), tonumber(def.maxBaby)
    s.babies = #listToTable(call(animal, "getBabies"), 50)

    local seasonOn = not (SandboxVars and SandboxVars.AnimalMatingSeason == false)
    s.haveMatingSeason = seasonOn and call(animal, "haveMatingSeason") == true
    s.inMatingSeason = call(animal, "isInMatingSeason") ~= false
    s.matingStart, s.matingEnd = tonumber(def.matingPeriodStart), tonumber(def.matingPeriodEnd)
    local gt = getGameTime and getGameTime()
    s.month = gt and ((tonumber(call(gt, "getMonth")) or 0) + 1) or 1

    s.fertility = geneValue(animal, "fertility")
    s.disorders = disorders(animal)

    -- producao
    s.milk = tonumber(call(data, "getMilkQuantity"))
    s.milkMax = tonumber(call(data, "getMaxMilkActual"))
    s.canHaveMilk = call(data, "canHaveMilk") == true
    s.hasUdder = def.udder == true
    s.wool = tonumber(call(data, "getWoolQuantity"))
    s.woolMax = tonumber(call(data, "getMaxWool"))

    -- genes (aba Genetica)
    s.genes = {}
    for _, gene in ipairs(listToTable(call(animal, "getFullGenomeList"), 40)) do
        local gname = call(gene, "getName")
        if gname then
            s.genes[#s.genes + 1] = { name = gname, value = geneValue(animal, gname) }
        end
    end
    table.sort(s.genes, function(a, b) return tostring(a.name) < tostring(b.name) end)

    -- intervalo apos o parto: so o servidor sabe (cache)
    local c = s.id and Snap.cooldownCache[s.id]
    if c then s.cooldownDays = c.days end

    -- parceiros na zona conectada (mesma regra do macho: getConnectedDZone)
    if opts.zone ~= false and zone and not s.wild then
        s.partners = {}
        for _, other in ipairs(listToTable(call(zone, "getAnimalsConnected"), MAX_ZONE_SCAN)) do
            local p = partnerOf(s, other)
            if p then s.partners[#s.partners + 1] = p end
        end
    elseif opts.keepPartners then
        s.partners = opts.keepPartners
    end
    return s
end

return Snap
