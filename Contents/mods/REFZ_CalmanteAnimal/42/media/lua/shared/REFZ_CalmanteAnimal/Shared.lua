-- REFZ Calmante Animal - dados e regras compartilhadas (cliente e servidor)

REFZCalm = REFZCalm or {}

REFZCalm.HERBAL = "REFZCalm.AnimalHerbalCalm"
REFZCalm.SEDATIVE = "REFZCalm.AnimalSedative"

-- Ordem de exibicao no menu: o mais fraco primeiro.
REFZCalm.ITEMS = { REFZCalm.HERBAL, REFZCalm.SEDATIVE }

local DEFAULTS = {
    HerbalReduction = 30,
    SedativeReduction = 70,
    MinStress = 10,
    EnableWorldLoot = true,
    LootMultiplier = 1,
}

function REFZCalm.getOption(name)
    local vars = SandboxVars and SandboxVars.REFZCalm
    local value = vars and vars[name]
    if value == nil then return DEFAULTS[name] end
    return value
end

function REFZCalm.isCalmItem(item)
    if not item then return false end
    local fullType = item:getFullType()
    return fullType == REFZCalm.HERBAL or fullType == REFZCalm.SEDATIVE
end

-- Quanto de estresse (0-100) o item remove.
function REFZCalm.getReduction(item)
    if not item then return 0 end
    if item:getFullType() == REFZCalm.SEDATIVE then
        return tonumber(REFZCalm.getOption("SedativeReduction")) or DEFAULTS.SedativeReduction
    end
    return tonumber(REFZCalm.getOption("HerbalReduction")) or DEFAULTS.HerbalReduction
end

function REFZCalm.getMinStress()
    return tonumber(REFZCalm.getOption("MinStress")) or DEFAULTS.MinStress
end

function REFZCalm.isStressed(animal)
    if not animal or not animal.getStress then return false end
    local stress = animal:getStress() or 0
    return stress > 0 and stress >= REFZCalm.getMinStress()
end

-- Aplica a reducao. Roda no servidor (MP) ou localmente (SP).
-- Usa changeStress para respeitar o jogo; se a genetica do animal
-- amortecer demais a queda, garante o valor alvo com setDebugStress.
function REFZCalm.applyToAnimal(animal, item)
    if not animal or not item then return end
    local before = animal:getStress() or 0
    local target = math.max(0, before - REFZCalm.getReduction(item))
    animal:changeStress(target - before)
    if (animal:getStress() or 0) > target + 0.5 then
        animal:setDebugStress(target)
    end
end
