SurvivalJournalZ = SurvivalJournalZ or {}

local SJZ = SurvivalJournalZ

SJZ.VERSION = "1.0.6"
SJZ.MODULE = "SurvivalJournalZ"
SJZ.MOD_DATA_KEY = "SurvivalJournalZ"
SJZ.LEDGER_KEY = "SurvivalJournalZ_Ledger"
SJZ.SCHEMA = 3

SJZ.TIERS = {
    ["SurvivalJournalZ.BasicJournal"] = {
        id = "Basic",
        recoveryOption = "BasicRecoveryPercent",
        maxUsesOption = "BasicMaxRecoveries",
        defaultPercent = 60,
        rank = 1,
    },
    ["SurvivalJournalZ.AdvancedJournal"] = {
        id = "Advanced",
        recoveryOption = "AdvancedRecoveryPercent",
        maxUsesOption = "AdvancedMaxRecoveries",
        defaultPercent = 70,
        rank = 2,
    },
    ["SurvivalJournalZ.ExpertJournal"] = {
        id = "Expert",
        recoveryOption = "ExpertRecoveryPercent",
        maxUsesOption = "ExpertMaxRecoveries",
        defaultPercent = 80,
        rank = 3,
    },
}

SJZ.DEFAULTS = {
    EnableMod = true,
    EnableCrafting = true,
    BasicRecoveryPercent = 60,
    AdvancedRecoveryPercent = 70,
    ExpertRecoveryPercent = 80,
    MaxRecoveriesPerJournal = 0,
    BasicMaxRecoveries = 1,
    AdvancedMaxRecoveries = 2,
    ExpertMaxRecoveries = 3,
    EnableWearDecay = false,
    WearLossPercentPerUse = 20,
    NormalizeCharacterBonuses = true,
    RecoverRecipes = true,
    RecoverTVVHSXP = false,
    RecoverSurvivalTime = false,
    RecoverZombieKills = false,
    RequireWritingTool = true,
    WritingToolUses = 5,
    RequireLightForUse = true,
    BlockUseNearZombies = true,
    ZombieRadius = 10,
    RecordSpeedMultiplier = 1.0,
    ReadSecondsPerSkill = 4.0,
    RecoverCombatSkills = true,
    RecoverFirearmSkills = true,
    RecoverCraftingSkills = true,
    RecoverSurvivalistSkills = true,
    RecoverAgilitySkills = true,
    RecoverPassiveSkills = true,
    EnableAuditLog = true,
}

SJZ.CATEGORY_ORDER = {
    Combat = 1,
    Firearm = 2,
    Crafting = 3,
    Survivalist = 4,
    Agility = 5,
    Passive = 6,
    Other = 7,
}

local ROOT_PERKS = {
    None = true,
    MAX = true,
    Combat = true,
    Firearm = true,
    Crafting = true,
    Survivalist = true,
    PhysicalCategory = true,
    Agility = true,
    FarmingCategory = true,
}

local AGILITY_PERKS = {
    Lightfoot = true,
    Nimble = true,
    Sprinting = true,
    Sneak = true,
}

local SPEED_REDUCTION_EXCLUDED = {
    Sprinting = true,
    Fitness = true,
    Strength = true,
}

local SPEED_INCREASE_EXCLUDED = {
    Fitness = true,
    Strength = true,
}

SJZ._perkCache = SJZ._perkCache or nil

local function buildPerkCache()
    if not PerkFactory or not PerkFactory.PerkList then return nil end
    local perks = PerkFactory.PerkList
    local list = {}
    local byId = {}
    local category = {}
    for i = 0, perks:size() - 1 do
        local perk = perks:get(i)
        local id = tostring(perk:getId())
        list[#list + 1] = perk
        byId[id] = perk
        category[id] = false
    end
    SJZ._perkCache = {
        list = list,
        byId = byId,
        category = category,
        eligibleKey = false,
        eligibleList = false,
    }
    return SJZ._perkCache
end

local function ensurePerkCache()
    if SJZ._perkCache and SJZ._perkCache.list and SJZ._perkCache.byId then
        return SJZ._perkCache
    end
    return buildPerkCache()
end

function SJZ.getSandbox(name)
    local group = SandboxVars and SandboxVars.SurvivalJournalZ
    if group and group[name] ~= nil then
        return group[name]
    end
    return SJZ.DEFAULTS[name]
end

function SJZ.clamp(value, minimum, maximum)
    value = tonumber(value) or minimum
    if value < minimum then return minimum end
    if value > maximum then return maximum end
    return value
end

function SJZ.round(value, decimals)
    local power = 10 ^ (decimals or 0)
    return math.floor((tonumber(value) or 0) * power + 0.5) / power
end

function SJZ.getTier(itemOrType)
    local fullType = itemOrType
    if type(itemOrType) ~= "string" and itemOrType then
        fullType = itemOrType:getFullType()
    end
    return SJZ.TIERS[fullType]
end

function SJZ.isJournal(item)
    return item ~= nil and SJZ.getTier(item) ~= nil
end

function SJZ.getTierPercent(tier)
    if not tier then return 0 end
    return SJZ.clamp(SJZ.getSandbox(tier.recoveryOption) or tier.defaultPercent, 0, 100)
end

function SJZ.getWear(uses)
    uses = math.max(0, tonumber(uses) or 0)
    if not SJZ.getSandbox("EnableWearDecay") then
        return 0, 1
    end
    local penalty = SJZ.clamp(uses * (tonumber(SJZ.getSandbox("WearLossPercentPerUse")) or 0), 0, 100)
    return penalty, math.max(0, 1 - penalty / 100)
end

function SJZ.getEffectivePercent(tier, uses)
    local tierPercent = SJZ.getTierPercent(tier)
    local wearPenalty, wearStrength = SJZ.getWear(uses)
    return tierPercent * wearStrength, tierPercent, wearPenalty
end

function SJZ.getPerkId(perk)
    if not perk then return nil end
    return tostring(perk:getId())
end

function SJZ.getPerkList()
    local cache = ensurePerkCache()
    return cache and cache.list or {}
end

-- Lifestyle's "hidden skills" (Yoga, Inventing, Ping-pong) are not engine perks:
-- level and XP live in player modData, LSHiddenSkills[name] = { level, xp,
-- xpForNextLevel }, owned by the client and pushed to the server by Lifestyle's
-- own "SavePlayerData" command. Each one is wrapped in a perk-like table, so
-- journals, tooltip and windows treat it as any other skill. Its XP is
-- cumulative, like engine XP. A wrapper must NEVER be passed to the engine:
-- use SJZ.getSkillXP / getSkillLevel / setHiddenSkillXP.
local HIDDEN_KEY = "LSHiddenSkills"
local HIDDEN_PREFIX = "LSHidden_"
local HIDDEN_NAMES = { "Yoga", "Inventing", "PingPong" }
-- XP to leave each level, 0 to 9 (Lifestyle: client/Helper/HSMng.lua).
local HIDDEN_LEVEL_XP = { 100, 250, 500, 750, 1000, 1250, 1750, 3000, 4000, 9000 }

local function hiddenTotalForLevel(level)
    local total = 0
    for i = 1, math.min(level, #HIDDEN_LEVEL_XP) do total = total + HIDDEN_LEVEL_XP[i] end
    return total
end

local hiddenList, hiddenById = {}, {}
for _, name in ipairs(HIDDEN_NAMES) do
    local id = HIDDEN_PREFIX .. name
    local skill = { hiddenName = name }
    function skill:getId() return id end
    function skill:getName() return getText("UI_SurvivalJournalZ_Hidden_" .. name) end
    function skill:isPassiv() return false end
    function skill:getParent() return nil end
    function skill:getTotalXpForLevel(level) return hiddenTotalForLevel(level) end
    hiddenList[#hiddenList + 1] = skill
    hiddenById[id] = skill
end

local lifestyleActive = nil
local function isLifestyleActive()
    if lifestyleActive ~= nil then return lifestyleActive end
    if not getActivatedMods then return false end
    lifestyleActive = false
    local mods = getActivatedMods()
    for i = 0, mods:size() - 1 do
        if string.gsub(tostring(mods:get(i)), "\\", "") == "LifestyleHobbies" then lifestyleActive = true end
    end
    return lifestyleActive
end

function SJZ.isHiddenSkill(perk)
    return type(perk) == "table" and perk.hiddenName ~= nil
end

function SJZ.getHiddenSkills()
    return isLifestyleActive() and hiddenList or {}
end

local function wholeNumber(value, maximum)
    value = tonumber(value) or 0
    if not (value > 0) then return 0 end -- also NaN
    return math.floor(math.min(value, maximum))
end

local function hiddenEntry(player, perk)
    local all = player:getModData()[HIDDEN_KEY]
    local entry = type(all) == "table" and all[perk.hiddenName] or nil
    if type(entry) ~= "table" then return 0, 0 end
    local level = wholeNumber(entry[1], 10)
    if level >= 10 then return 10, 0 end
    return level, wholeNumber(entry[2], HIDDEN_LEVEL_XP[level + 1])
end

function SJZ.getSkillXP(player, perk)
    if not SJZ.isHiddenSkill(perk) then return player:getXp():getXP(perk) end
    local level, xp = hiddenEntry(player, perk)
    return hiddenTotalForLevel(level) + xp
end

function SJZ.getSkillLevel(player, perk)
    if not SJZ.isHiddenSkill(perk) then return player:getPerkLevel(perk) end
    return (hiddenEntry(player, perk))
end

-- Only ever raises the skill. Returns the XP really added.
function SJZ.setHiddenSkillXP(player, perk, totalXP)
    local before = SJZ.getSkillXP(player, perk)
    local total = wholeNumber(totalXP, hiddenTotalForLevel(10))
    if total <= before then return 0 end
    local level = SJZ.getLevelForXP(perk, total)
    local data = player:getModData()
    if type(data[HIDDEN_KEY]) ~= "table" then data[HIDDEN_KEY] = {} end
    data[HIDDEN_KEY][perk.hiddenName] = {
        level,
        total - hiddenTotalForLevel(level),
        HIDDEN_LEVEL_XP[math.min(level + 1, #HIDDEN_LEVEL_XP)],
    }
    return total - before
end

function SJZ.getPerkById(perkId)
    if perkId and hiddenById[tostring(perkId)] then
        return isLifestyleActive() and hiddenById[tostring(perkId)] or nil
    end
    local cache = ensurePerkCache()
    if not cache or not perkId then return nil end
    return cache.byId[tostring(perkId)]
end

function SJZ.getPerkCategory(perk)
    if not perk then return "Other" end
    local id = SJZ.getPerkId(perk)
    local cache = ensurePerkCache()
    if cache and cache.category and cache.category[id] then
        return cache.category[id]
    end
    if perk:isPassiv() then
        if cache and cache.category then cache.category[id] = "Passive" end
        return "Passive"
    end
    if AGILITY_PERKS[id] then
        if cache and cache.category then cache.category[id] = "Agility" end
        return "Agility"
    end

    local parent = perk:getParent()
    local parentId = SJZ.getPerkId(parent)
    local category = "Other"
    if parentId == "Combat" then
        category = "Combat"
    elseif parentId == "Firearm" then
        category = "Firearm"
    elseif parentId == "Crafting" or parentId == "FarmingCategory" then
        category = "Crafting"
    elseif parentId == "Survivalist" then
        category = "Survivalist"
    elseif parentId == "PhysicalCategory" then
        category = "Agility"
    end
    if cache and cache.category then
        cache.category[id] = category
    end
    return category
end

function SJZ.isPerkEligible(perk)
    if not perk then return false end
    local id = SJZ.getPerkId(perk)
    if ROOT_PERKS[id] then return false end
    if perk:isPassiv() and not SJZ.getSandbox("RecoverPassiveSkills") then return false end

    local category = SJZ.getPerkCategory(perk)
    if category == "Combat" then return SJZ.getSandbox("RecoverCombatSkills") end
    if category == "Firearm" then return SJZ.getSandbox("RecoverFirearmSkills") end
    if category == "Crafting" then return SJZ.getSandbox("RecoverCraftingSkills") end
    if category == "Survivalist" then return SJZ.getSandbox("RecoverSurvivalistSkills") end
    if category == "Agility" then return SJZ.getSandbox("RecoverAgilitySkills") end
    if category == "Passive" then return SJZ.getSandbox("RecoverPassiveSkills") end
    return true
end

function SJZ.getEligiblePerks()
    local cache = ensurePerkCache()
    if not cache then return {} end
    local eligibilityKey = table.concat({
        tostring(SJZ.getSandbox("RecoverCombatSkills")),
        tostring(SJZ.getSandbox("RecoverFirearmSkills")),
        tostring(SJZ.getSandbox("RecoverCraftingSkills")),
        tostring(SJZ.getSandbox("RecoverSurvivalistSkills")),
        tostring(SJZ.getSandbox("RecoverAgilitySkills")),
        tostring(SJZ.getSandbox("RecoverPassiveSkills")),
    }, "|")
    if cache.eligibleKey == eligibilityKey and cache.eligibleList then
        return cache.eligibleList
    end

    local eligible = {}
    for _, perk in ipairs(cache.list) do
        if SJZ.isPerkEligible(perk) then
            eligible[#eligible + 1] = perk
        end
    end
    cache.eligibleKey = eligibilityKey
    cache.eligibleList = eligible
    return eligible
end

local function hasTrait(character, trait)
    return trait ~= nil and character ~= nil and character:hasTrait(trait)
end

function SJZ.getCharacterMultiplier(character, perk)
    if not character or not perk or SJZ.isHiddenSkill(perk) or not SJZ.getSandbox("NormalizeCharacterBonuses") then
        return 1
    end

    local id = SJZ.getPerkId(perk)
    local boost = character:getXp():getPerkBoost(perk)
    local multiplier = 1

    if boost == 0 and not SPEED_REDUCTION_EXCLUDED[id] then
        multiplier = 0.25
    elseif boost == 1 and id == "Sprinting" then
        multiplier = 1.25
    elseif boost == 1 then
        multiplier = 1
    elseif boost == 2 and not SPEED_INCREASE_EXCLUDED[id] then
        multiplier = 1.33
    elseif boost >= 3 and not SPEED_INCREASE_EXCLUDED[id] then
        multiplier = 1.66
    end

    if CharacterTrait then
        if hasTrait(character, CharacterTrait.FAST_LEARNER) and not SPEED_INCREASE_EXCLUDED[id] then
            multiplier = multiplier * 1.3
        end
        if hasTrait(character, CharacterTrait.SLOW_LEARNER) and not SPEED_REDUCTION_EXCLUDED[id] then
            multiplier = multiplier * 0.7
        end
        if hasTrait(character, CharacterTrait.PACIFIST) then
            if id == "SmallBlade" or id == "LongBlade" or id == "SmallBlunt" or id == "Spear" or id == "Blunt" or id == "Axe" or id == "Aiming" then
                multiplier = multiplier * 0.75
            end
        end
        local parentId = SJZ.getPerkId(perk:getParent())
        if hasTrait(character, CharacterTrait.CRAFTY) and parentId == "Crafting" then
            multiplier = multiplier * 1.3
        end
    end

    return math.max(0.0001, multiplier)
end

function SJZ.getLevelForXP(perk, totalXP)
    if not perk then return 0 end
    totalXP = math.max(0, tonumber(totalXP) or 0)
    local level = 0
    for candidate = 1, 10 do
        if totalXP + 0.0001 >= perk:getTotalXpForLevel(candidate) then
            level = candidate
        else
            break
        end
    end
    return level
end

function SJZ.knownRecipesToSet(character)
    local result = {}
    if not character or not character:getKnownRecipes() then return result end
    local recipes = character:getKnownRecipes()
    for i = 0, recipes:size() - 1 do
        result[tostring(recipes:get(i))] = true
    end
    return result
end

-- Snapshot of the XP already present on a fresh character, taken at creation
-- before any gameplay. This XP can come from traits (Athletic, Strong, ...)
-- or a profession's starting bonus; either way it must be excluded from what
-- gets recorded/recovered through journals, mirroring how startingRecipes
-- excludes profession/trait-granted recipes.
function SJZ.snapshotStartingSkillXP(character)
    local result = {}
    if not character or not character.getXp then return result end
    local xp = character:getXp()
    if not xp then return result end
    for _, perk in ipairs(SJZ.getPerkList()) do
        local perkId = SJZ.getPerkId(perk)
        if perkId then
            -- Only non-zero XP is stored. Every reader goes through
            -- normalizePositive(), so a missing perk already reads as 0, and a
            -- fresh character has XP in a handful of the ~50 perks: storing the
            -- zeros made this table ~1 KB per life in the global ledger.
            local value = math.max(0, tonumber(xp:getXP(perk)) or 0)
            if value > 0 then result[perkId] = value end
        end
    end
    return result
end

function SJZ.countSet(values)
    local count = 0
    if not values then return count end
    for _, enabled in pairs(values) do
        if enabled then count = count + 1 end
    end
    return count
end

function SJZ.countPositive(values)
    local count = 0
    if not values then return count end
    for _, value in pairs(values) do
        if (tonumber(value) or 0) > 0.0001 then count = count + 1 end
    end
    return count
end

function SJZ.getJournalData(item, create)
    if not item then return nil end
    local modData = item:getModData()
    local data = modData[SJZ.MOD_DATA_KEY]
    if not data and create then
        data = { schema = SJZ.SCHEMA }
        modData[SJZ.MOD_DATA_KEY] = data
    end
    return data
end

local function copyTooltipSummary(source)
    if type(source) ~= "table" then return nil end
    local result = {
        recordedActualTotal = tonumber(source.recordedActualTotal) or 0,
        recordedSkillCount = tonumber(source.recordedSkillCount) or 0,
        recordedRecipeCount = tonumber(source.recordedRecipeCount) or 0,
        lastRecordedText = tostring(source.lastRecordedText or ""),
        uses = tonumber(source.uses) or 0,
        maxUses = tonumber(source.maxUses) or 0,
        skills = {},
    }
    for _, skill in ipairs(type(source.skills) == "table" and source.skills or {}) do
        if type(skill) == "table" and skill.name then
            result.skills[#result.skills + 1] = {
                id = tostring(skill.id or ""),
                name = tostring(skill.name),
                actual = math.max(0, tonumber(skill.actual) or 0),
            }
        end
    end
    return result
end

function SJZ.getJournalTooltipSummary(item)
    local data = SJZ.getJournalData(item, false)
    return data and copyTooltipSummary(data.tooltip) or nil
end

function SJZ.setJournalTooltipSummary(item, summary)
    local data = SJZ.getJournalData(item, true)
    data.tooltip = copyTooltipSummary(summary)
end

function SJZ.copyJournalIdentity(source, target)
    local sourceData = SJZ.getJournalData(source, false)
    if not sourceData or not sourceData.uuid then return nil end
    local targetData = SJZ.getJournalData(target, true)
    targetData.schema = SJZ.SCHEMA
    targetData.uuid = sourceData.uuid
    targetData.tooltip = copyTooltipSummary(sourceData.tooltip)
    return sourceData.uuid
end

function SJZ.getWorldHours()
    if getGameTime and getGameTime() then
        return getGameTime():getWorldAgeHours()
    end
    return 0
end

return SJZ
