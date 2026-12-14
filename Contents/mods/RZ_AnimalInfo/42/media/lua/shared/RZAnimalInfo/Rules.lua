--[[ RZAnimalInfo/Rules.lua -----------------------------------------------------------------------

    PURO (sem chamadas ao jogo): regras de reproducao e tempo dos animais, iguais as do Java do B42,
    aplicadas sobre um "retrato" (tabela simples montada por client/RZAnimalInfo/Snapshot.lua).
    Assim tudo aqui e testavel offline (lupa) e a janela nunca chama Java ao desenhar.

    Fontes (projectzomboid.jar 42.13):
      AnimalData.canBePregnant / findFemaleToInseminate / checkPregnancy / growUp / getPregnantPeriod
      IsoAnimal.fertilize / isInMatingSeason / getMinAgeForBaby / isGeriatric
      DesignationZone.loading -> DesignationZoneAnimal.doMeta -> IsoAnimal.updateStatsAway

    Campos do retrato `s` usados aqui (todos opcionais; ausente = desconhecido):
      female, baby, wild, held, inHutch, inVehicle, inZone, geriatric, geriatricPct (0-1)
      days, minAgeForBaby, babyType, eggsPerDay
      pregnant, pregnancyTime, pregnantPeriod, fertilized, fertilizedTime, fertilizedTimeMax
      haveMatingSeason, inMatingSeason, matingStart, matingEnd, month (1-12)
      cooldownDays (nil = desconhecido, 0 = livre), impregnateHours (-1 jovem, 0 pronto, >0 horas)
      stress (0-100), health (0-1), fertility (gene 0-1), disorders (lista)
      partners = nil (sem zona / desconhecido) ou lista de { adult, ready, fertility, disorders, geriatricPct }
]]

RZAnimalInfo = RZAnimalInfo or {}

local R = {}
RZAnimalInfo.Rules = R

local floor, max, min = math.floor, math.max, math.min

R.STRESS_LOSE_BABY = 80      -- checkPregnancy: estresse > 80 -> 2% por atualizacao de perder a cria
R.HEALTH_FEWER_BABIES = 0.5  -- checkPregnancy: saude < 50% -> menos filhotes
R.MALE_REST_HOURS = 24       -- fertilize: macho fica 24 h sem tentar de novo

local function has(list, id)
    for i = 1, #(list or {}) do
        if string.lower(tostring(list[i])) == id then return true end
    end
    return false
end

--- Fertilidade efetiva usada em IsoAnimal.fertilize: gene "fertility" com as doencas por cima e
--- reduzida pela velhice. Devolve 0-1 (fertile = 100, como no Java, vira 1 depois do clamp final).
function R.effectiveFertility(gene, disorders, geriatricPct)
    local f = tonumber(gene) or 1
    -- Java 42.13 usa 1.0 para poorFertility, que e MAIOR que o gene normal (0.75-0.95): na pratica a
    -- doenca nao reduz nada (bug do jogo). Espelhamos o Java para a chance mostrada ser a real.
    if has(disorders, "poorfertility") then f = 1 end
    if has(disorders, "fertile") then f = 100 end
    if has(disorders, "sterile") then f = 0 end
    return f * (1 - (tonumber(geriatricPct) or 0))
end

--- Chance (0-100) de uma tentativa de cruzamento dar certo: fM * fF * 100 (IsoAnimal.fertilize).
function R.chance(maleF, femaleF)
    local c = (tonumber(maleF) or 0) * (tonumber(femaleF) or 0) * 100
    if c < 0 then c = 0 elseif c > 100 then c = 100 end
    return c
end

--- Faixa qualitativa da chance (para quem nao ve numero exato).
function R.chanceBand(pct)
    pct = tonumber(pct) or 0
    if pct <= 0 then return "None" end
    if pct < 10 then return "VeryLow" end
    if pct < 35 then return "Low" end
    if pct < 70 then return "Medium" end
    return "High"
end

--- Meses (0-11) ate o mes `target` a partir de `month` (1-12).
function R.monthsUntil(month, target)
    month, target = tonumber(month) or 1, tonumber(target) or 1
    return (target - month) % 12
end

--- Estacao de acasalamento (IsoAnimal.isInMatingSeason): fim exclusivo, pode virar o ano.
function R.inSeason(month, start, finish)
    if not start or not finish or start == 0 or finish == 0 then return true end
    if start < finish then return month >= start and month < finish end
    return month < finish or month >= start
end

--- Pode ter filhote? (especie com babyType)
function R.canBreedSpecies(s)
    return s.babyType ~= nil and s.babyType ~= ""
end

function R.isEggLayer(s)
    return (tonumber(s.eggsPerDay) or 0) > 0
end

function R.isAdultForBaby(s)
    return (tonumber(s.days) or 0) >= (tonumber(s.minAgeForBaby) or 0)
end

function R.daysToAdult(s)
    return max(0, (tonumber(s.minAgeForBaby) or 0) - (tonumber(s.days) or 0))
end

--- Progresso da gestacao: dia atual, total, dias que faltam, 0-100 e riscos ativos.
function R.pregnancy(s)
    local total = max(1, tonumber(s.pregnantPeriod) or 1)
    local day = max(0, tonumber(s.pregnancyTime) or 0)
    local p = {
        day = day, total = total,
        left = max(0, total - day),
        pct = min(100, floor(day * 100 / total)),
        risks = {},
    }
    if (tonumber(s.stress) or 0) > R.STRESS_LOSE_BABY then p.risks[#p.risks + 1] = "Stress" end
    if (tonumber(s.health) or 1) < R.HEALTH_FEWER_BABIES then p.risks[#p.risks + 1] = "Health" end
    return p
end

--- Ovos fertilizados (aves): horas que ainda restam da janela de fertilizacao.
function R.fertilizedWindow(s)
    local maxH = tonumber(s.fertilizedTimeMax) or 0
    local t = tonumber(s.fertilizedTime) or 0
    return { hoursLeft = max(0, maxH - t), total = maxH }
end

-- Item do checklist: state = "ok" | "fail" | "unknown"; key = sufixo de traducao (UI_RZAI_Chk_<key>)
local function item(list, id, state, key, args)
    list[#list + 1] = { id = id, state = state, key = key, args = args or {} }
end

--- Melhor parceiro (maior fertilidade efetiva) entre os aptos.
local function bestPartner(partners, needReady)
    local best, adults, ready = nil, 0, 0
    for i = 1, #(partners or {}) do
        local p = partners[i]
        if p.adult then
            adults = adults + 1
            if p.ready or not needReady then
                ready = ready + 1
                local f = R.effectiveFertility(p.fertility, p.disorders, p.geriatricPct)
                if not best or f > best then best = f end
            end
        end
    end
    return best, adults, ready
end

--- Checklist da FEMEA (AnimalData.canBePregnant + findFemaleToInseminate do macho).
--- Devolve { items = {...}, ready = bool|nil, chance = 0-100|nil }.
function R.femaleChecklist(s)
    local out = { items = {} }
    local L = out.items
    local egg = R.isEggLayer(s)

    if not R.canBreedSpecies(s) then
        item(L, "species", "fail", "NoBabies")
        out.ready = false
        return out
    end

    if s.wild then item(L, "wild", "fail", "Wild") end

    if R.isAdultForBaby(s) then
        item(L, "adult", "ok", "Adult")
    else
        item(L, "adult", "fail", "TooYoung", { R.daysToAdult(s) })
    end

    if s.geriatric then item(L, "old", "fail", "TooOld") end

    if egg then
        if s.fertilized then item(L, "busy", "ok", "AlreadyFertilized") end
    elseif s.pregnant then
        item(L, "busy", "ok", "AlreadyPregnant")
    end

    if not egg then
        if s.cooldownDays == nil then
            item(L, "cooldown", "unknown", "CooldownUnknown")
        elseif s.cooldownDays > 0 then
            item(L, "cooldown", "fail", "Cooldown", { s.cooldownDays })
        else
            item(L, "cooldown", "ok", "NoCooldown")
        end
    end

    if s.haveMatingSeason then
        if s.inMatingSeason then
            item(L, "season", "ok", "InSeason")
        else
            item(L, "season", "fail", "OutOfSeason", { s.matingStart, R.monthsUntil(s.month, s.matingStart) })
        end
    end

    if s.held or s.inVehicle or s.inHutch then
        item(L, "zone", "fail", "NotOnGround")
    elseif not s.inZone then
        item(L, "zone", "fail", "NoZone")
    else
        item(L, "zone", "ok", "InZone")
    end

    local best, adults = bestPartner(s.partners, false)
    if s.partners == nil then
        item(L, "male", s.inZone and "unknown" or "fail", "MaleUnknown")
    elseif adults == 0 then
        item(L, "male", "fail", "NoMale")
    else
        item(L, "male", "ok", "MaleFound", { adults })
    end

    local own = R.effectiveFertility(s.fertility, s.disorders, s.geriatricPct)
    if has(s.disorders, "sterile") then
        item(L, "fertility", "fail", "Sterile")
    else
        if best then out.chance = R.chance(best, own) end
        item(L, "fertility", "ok", "Fertility")
    end

    -- "ready" = nada falhou; "unknown" nao bloqueia (so avisa)
    local ready = true
    for i = 1, #L do
        if L[i].state == "fail" then ready = false end
        if L[i].id == "busy" then ready = false end
    end
    out.ready = ready
    return out
end

--- Checklist do MACHO (AnimalData.findFemaleToInseminate).
function R.maleChecklist(s)
    local out = { items = {} }
    local L = out.items
    if not R.canBreedSpecies(s) or not s.mate then
        item(L, "species", "fail", "NoBabies")
        out.ready = false
        return out
    end

    if R.isAdultForBaby(s) then
        item(L, "adult", "ok", "Adult")
    else
        item(L, "adult", "fail", "TooYoung", { R.daysToAdult(s) })
    end
    if s.geriatric then item(L, "old", "warn", "OldMale") end

    local h = tonumber(s.impregnateHours) or 0
    if h > 0 then
        item(L, "rest", "fail", "Resting", { h })
    elseif h == 0 then
        item(L, "rest", "ok", "Rested")
    end

    if s.haveMatingSeason then
        if s.inMatingSeason then
            item(L, "season", "ok", "InSeason")
        else
            item(L, "season", "fail", "OutOfSeason", { s.matingStart, R.monthsUntil(s.month, s.matingStart) })
        end
    end

    if s.held or s.inVehicle or s.inHutch then
        item(L, "zone", "fail", "NotOnGround")
    elseif not s.inZone then
        item(L, "zone", "fail", "NoZone")
    else
        item(L, "zone", "ok", "InZone")
    end

    local best, _, ready = bestPartner(s.partners, true)
    if s.partners == nil then
        item(L, "female", s.inZone and "unknown" or "fail", "FemaleUnknown")
    elseif ready == 0 then
        item(L, "female", "fail", "NoFemale")
    else
        item(L, "female", "ok", "FemaleFound", { ready })
    end

    local own = R.effectiveFertility(s.fertility, s.disorders, s.geriatricPct)
    if has(s.disorders, "sterile") then
        item(L, "fertility", "fail", "Sterile")
    else
        if best then out.chance = R.chance(own, best) end
        item(L, "fertility", "ok", "Fertility")
    end

    local ok = true
    for i = 1, #L do if L[i].state == "fail" then ok = false end end
    out.ready = ok
    return out
end

--- Como o tempo passa para ESTE animal quando nenhum jogador esta perto (Modo A: so informa).
---   "held"     : esta no colo/inventario de alguem -> anda com o jogador
---   "recovers" : em Zona de Animais, nao selvagem -> ao recarregar, o jogo recupera o tempo perdido
---   "frozen"   : selvagem, fora de zona, na casinha ou no trailer -> o tempo fica parado
function R.timeMode(s)
    if s.held then return "held" end
    if s.wild then return "frozen" end
    if s.inHutch or s.inVehicle then return "frozen" end
    if s.inZone then return "recovers" end
    return "frozen"
end

--- Tom (estado) de um valor 0-1: `higherIsBetter` true para saude; false para fome/sede/estresse.
function R.tone(v, higherIsBetter)
    v = tonumber(v) or 0
    if not higherIsBetter then v = 1 - v end
    if v >= 0.6 then return "good" end
    if v >= 0.3 then return "warn" end
    return "bad"
end

--- Fase de vida para o chip do cabecalho.
function R.lifeStage(s)
    if s.baby then return "Baby" end
    if s.geriatric then return "Old" end
    if not R.isAdultForBaby(s) then return "Young" end
    return "Adult"
end

-- Niveis de Pecuaria (Perks.Husbandry) -------------------------------------------------------
-- Modo "igual ao vanilla" (sandbox RZAnimalInfo.VanillaSkill). Os niveis abaixo sao os do jogo:
--   ISAnimalUI.lua: skillLvl > 2 gestacao/ovo fertilizado; > 3 macho pronto para cruzar;
--                   > 4 peso, estacao de acasalamento, "jovem demais", gestacao detectada mais cedo
--   IsoAnimal.getAgeText < 4 so "Adulto"; getStressTxt < 4 so Calmo/Estressado;
--   getHealthText < 5 so Saudavel/Doente.
-- "extra" = o que o vanilla NUNCA mostra a jogador (numeros exatos, dias/horas, doencas, genes):
-- nivel proprio do mod (sandbox RZAnimalInfo.ExtraSkill).
R.GATES = {
    breedingStatus = 3,     -- gravida? ovo fertilizado?
    ageStage = 4,           -- fase de vida exata
    stressDetail = 4,       -- estresse detalhado
    maleReady = 4,          -- checklist do macho (pronto para cruzar / descansando)
    healthDetail = 5,       -- saude detalhada
    weight = 5,             -- peso
    pregnancyPrecise = 5,   -- gestacao percebida mais cedo e com mais precisao
    checklist = 5,          -- checklist da femea (estacao, idade, intervalo)
}

--- Configuracao de nivel: on = modo vanilla ligado; skill = nivel do jogador; extra = nivel "extra".
--- genes = nivel para ver os genes (sandbox RZAnimalInfo.GenesSkill; vale com ou sem o modo vanilla).
function R.levelCfg(on, skill, extra, genes)
    return { on = on == true, skill = tonumber(skill) or 0, extra = tonumber(extra) or 7, genes = tonumber(genes) or 0 }
end

--- Nivel exigido para `key` (0 = livre). Modo desligado: tudo livre, menos os genes (opcao propria).
function R.need(cfg, key)
    if not cfg then return 0 end
    if key == "genes" then return cfg.genes or 0 end
    if not cfg.on then return 0 end
    if key == "extra" then return cfg.extra end
    return R.GATES[key] or 0
end

function R.can(cfg, key)
    return (cfg and cfg.skill or 0) >= R.need(cfg, key)
end

--- Texto da gestacao como o vanilla (ISAnimalUI:getPregnantText): "No" | "Begin" | "Gestating" |
--- "Almost" | "Ready". Abaixo do nivel 5 a gestacao so e percebida a partir de 20%.
function R.pregnancyStageVanilla(fraction, skill)
    local f = tonumber(fraction) or 0
    if (tonumber(skill) or 0) > 4 then
        if f < 0.08 then return "No" end
        if f < 0.3 then return "Begin" end
        if f < 0.65 then return "Gestating" end
        if f < 0.85 then return "Almost" end
        return "Ready"
    end
    if f < 0.2 then return "No" end
    if f < 0.4 then return "Begin" end
    if f < 0.8 then return "Gestating" end
    if f < 0.95 then return "Almost" end
    return "Ready"
end

return R
