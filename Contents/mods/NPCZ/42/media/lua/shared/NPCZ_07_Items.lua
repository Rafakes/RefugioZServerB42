-- NPCZ: items as plain data.
--
-- An NPC's inventory lives on its RECORD (NPCZ_19_Inventory), never in a
-- body's container: the body is destroyed every time the last player walks
-- away. So an item handed to an NPC is written down as a small table -- its
-- type and whatever state would be lost by making a fresh one (condition,
-- age, how much water is in it, rounds in the gun) -- and made again, with
-- that state, when it is taken back or dropped on death.
--
--   NPCZ.Items.snapshot(item)   -> entry | nil, reason
--   NPCZ.Items.restore(entry)   -> item | nil
--   NPCZ.Items.foodUnits(item)  meals an item is worth (0..4)
--   NPCZ.Items.waterUnits(item) drinks an item holds (0..4)
--   NPCZ.Items.addAcceptance(rule)  an owner mod's extra kind (see below)
--
-- Items that carry more than this can hold are refused rather than stored
-- badly: bags with something inside, keys, fluids other than water (unless
-- an owner mod's kind lets a fluid in). An
-- item's own ModData (other mods' tags) travels with it as plain data
-- (entry.md); what is not plain -- engine objects -- is left behind.

NPCZ = NPCZ or {}
NPCZ.Items = NPCZ.Items or {}

local I = NPCZ.Items

-- ------------------------------------------------------------ need units

-- How many "units" of food an item is worth. A unit is one meal; a tin of
-- beans is worth more than a lone crisp.
function I.foodUnits(item)
    if item == nil then return 0 end
    local isFood = false
    pcall(function() isFood = instanceof(item, "Food") end)
    if not isFood then return 0 end
    if NPCZ.invoke(item, "isRotten") == true then return 0 end
    if NPCZ.invoke(item, "isFrozen") == true then return 0 end

    local hunger = NPCZ.invoke(item, "getHungChange") or 0
    if hunger >= 0 then return 0 end
    local units = math.floor((math.abs(hunger) / 0.2) + 0.5)
    if units < 1 then units = 1 end
    if units > 4 then units = 4 end
    return units
end

-- Engine calls go through NPCZ.invoke: Kahlua's pcall does not catch a call
-- to a Java method that is not there (see NPCZ_01_Core).
local function fluidName(container)
    local fluid = NPCZ.invoke(container, "getPrimaryFluid")
    local name = fluid and NPCZ.invoke(fluid, "getFluidTypeString")
    return name and tostring(name) or nil
end

-- A container with water in it. The NPC keeps the whole container, so we
-- never have to touch the engine's fluid plumbing.
function I.waterUnits(item)
    if item == nil then return 0 end

    local container = NPCZ.invoke(item, "getFluidContainer")
    if container ~= nil then
        local amount = NPCZ.invoke(container, "getAmount") or 0
        if amount > 0 then
            local name = fluidName(container)
            if name ~= nil and name ~= "Water" then return 0 end
            local units = math.floor(amount * 4 + 0.5)
            if units < 1 then units = 1 end
            if units > 4 then units = 4 end
            return units
        end
        return 0
    end

    -- Older drainable water bottles.
    if NPCZ.invoke(item, "canStoreWater") == true then
        local delta = NPCZ.invoke(item, "getUsedDelta") or 0
        if delta > 0 then
            local units = math.floor(delta * 4 + 0.5)
            if units < 1 then units = 1 end
            if units > 4 then units = 4 end
            return units
        end
    end
    return 0
end

-- ---------------------------------------------------------------- snapshot

local function isA(item, class)
    local ok, result = pcall(function() return instanceof(item, class) end)
    return ok and result == true
end

-- A copy of a table holding only what a save can hold: string or number
-- keys, string / number / boolean values, nested a few levels, and not too
-- much of it. Anything else (engine objects, functions) is left out. nil
-- when nothing is left.
local PLAIN_MAX = 64

local function plainCopy(data, depth, budget)
    if type(data) ~= "table" or depth > 3 then return nil end
    local out, any = {}, false
    for key, value in pairs(data) do
        if budget.left <= 0 then break end
        local keyType = type(key)
        if keyType == "string" or keyType == "number" then
            local valueType = type(value)
            local kept = nil
            if valueType == "string" then
                kept = string.sub(value, 1, 256)
            elseif valueType == "number" or valueType == "boolean" then
                kept = value
            elseif valueType == "table" then
                kept = plainCopy(value, depth + 1, budget)
            end
            if kept ~= nil then
                out[key] = kept
                any = true
                budget.left = budget.left - 1
            end
        end
    end
    return any and out or nil
end

function I.plainData(data)
    return plainCopy(data, 1, { left = PLAIN_MAX })
end

-- The item's own ModData (other mods' tags, the game's own), as plain data.
local function modDataOf(item)
    local data = NPCZ.invoke(item, "getModData")
    if data == nil then return nil end
    local ok, copy = pcall(I.plainData, data)
    return ok and copy or nil
end

local function round(value, step)
    return math.floor((tonumber(value) or 0) / step + 0.5) * step
end

-- ----------------------------------------------------------- extra kinds

-- An owner mod can teach some of its NPCs to take more than the usual, for
-- a job it gives them with it:
--
--   NPCZ.Items.addAcceptance{
--       kind = "fuel",       -- the kind acceptance() answers
--       fluids = true,       -- a container of any fluid may go in
--       test = function(item, fullType, who) return ... end,
--   }
--
-- `who` is the record on the server and its summary on the client (both
-- carry owner and meta), so the rule can pick which NPCs it is for. Call it
-- from shared code: the panel (client) and the hand-over (server) must
-- agree. A rule with a kind already registered replaces it.
I.EXTRA = I.EXTRA or {}

function I.addAcceptance(rule)
    if type(rule) ~= "table" or rule.kind == nil or type(rule.test) ~= "function" then return false end
    for index, other in ipairs(I.EXTRA) do
        if other.kind == rule.kind then
            I.EXTRA[index] = rule
            return true
        end
    end
    I.EXTRA[#I.EXTRA + 1] = rule
    return true
end

local function extraRuleFor(kind)
    if kind == nil then return nil end
    for _, rule in ipairs(I.EXTRA) do
        if rule.kind == kind then return rule end
    end
    return nil
end

local function extraKind(item, who)
    if who == nil or #I.EXTRA == 0 then return nil end
    local fullType = tostring(NPCZ.invoke(item, "getFullType") or "")
    for _, rule in ipairs(I.EXTRA) do
        local ok, yes = pcall(rule.test, item, fullType, who)
        if ok and yes then return rule.kind end
    end
    return nil
end

-- Why an item cannot go into an NPC's inventory, or nil when it can. `kind`:
-- what acceptance() called it, so an owner mod's fluid kind gets through.
function I.refusal(item, kind)
    if item == nil then return "sem_item" end
    if isA(item, "Key") then return "chave" end
    if isA(item, "InventoryContainer") then
        local inner = NPCZ.invoke(item, "getInventory")
        local items = inner and NPCZ.invoke(inner, "getItems")
        if items and (NPCZ.invoke(items, "size") or 0) > 0 then return "bolsa_cheia" end
    end
    local container = NPCZ.invoke(item, "getFluidContainer")
    if container ~= nil and (NPCZ.invoke(container, "getAmount") or 0) > 0 then
        local name = fluidName(container)
        local rule = extraRuleFor(kind)
        if name ~= "Water" and name ~= "TaintedWater" and not (rule and rule.fluids) then return "fluido" end
    end
    return nil
end

I.REFUSAL_TEXT = {
    chave = "chaves nao podem ser guardadas",
    bolsa_cheia = "esvazie a bolsa antes",
    fluido = "so recipientes com agua",
    sem_item = "item nao encontrado",
    calibre_errado = "municao de outro calibre",
    estragada = "comida estragada ou congelada",
    nao_aceita = "o NPC so aceita comida, agua, bandagens, armas, a municao da arma dele e dinheiro vivo",
    visitante = "de quem e de fora ele so aceita comida, agua, bandagem e municao",
    arma_desconhecida = "ele nao sabe usar esta arma",
    arma_do_posto = "arma de servico: nao pode ser retirada",
    sem_salario = "este NPC nao cobra salario",
}

-- Cash, the only payment an NPC takes: item type -> dollars.
I.MONEY = {
    ["Base.Money"] = 1,
    ["Base.MoneyBundle"] = 100,
}

-- Is there a wage to pay at all (sandbox DailyWage)? Money is refused
-- without one.
function I.wageOn()
    return math.floor(NPCZ.sandboxNumber("DailyWage", 0, 10000, 0)) > 0
end

-- ------------------------------------------------------------- acceptance

-- The rounds an NPC with this weapon uses, and the box they come in:
-- roundType, boxType (either may be nil: a weapon with no ammo).
function I.ammoFor(weaponType)
    local round = NPCZ.Arms.profile(weaponType).ammo
    if round == nil then return nil, nil end
    for boxType, box in pairs(NPCZ.Arms.AMMO_BOXES) do
        if box.round == round then return round, boxType end
    end
    return round, nil
end

local function isAnyAmmo(fullType)
    if NPCZ.Arms.AMMO_BOXES[fullType] then return true end
    for _, profile in pairs(NPCZ.Arms.PROFILES) do
        if profile.ammo == fullType then return true end
    end
    local manager = getScriptManager and getScriptManager()
    local script = manager and NPCZ.invoke(manager, "FindItem", fullType)
    local category = script and NPCZ.invoke(script, "getDisplayCategory")
    return tostring(category or "") == "Ammo"
end

-- Is this a round or a box of rounds (any calibre)? The panel files it under "Municao".
function I.isAmmo(fullType)
    return isAnyAmmo(tostring(fullType or ""))
end

-- Bandages, best first, and the share of the NPC's health each gives back:
-- a player patching them up (NPCZ_17_Combat.handlePatch) or the NPC using
-- one it carries (NPCZ_17_Combat.selfPatch).
I.BANDAGES = {
    { "Base.AlcoholBandage", 0.5 },
    { "Base.Bandage", 0.4 },
    { "Base.RippedSheets", 0.25 },
}

function I.bandageGain(fullType)
    for index = 1, #I.BANDAGES do
        if I.BANDAGES[index][1] == fullType then return I.BANDAGES[index][2] end
    end
    return nil
end

-- What someone outside the NPC's faction may hand over (a donation): the
-- rest -- weapons, cash -- only whoever is in charge of them
-- (NPCZ_19_Inventory.handlePut, NPCZ_26_Interact).
I.VISITOR_KINDS = { food = true, water = true, bandage = true, ammo = true }

-- What an NPC carrying `weaponType` takes from a player: "money" (into the
-- wallet, with a wage on), "food", "water", "ammo", "bandage", an owner
-- mod's kind for `who` (the record or its summary; see addAcceptance) -- or
-- nil and why not.
function I.acceptance(item, weaponType, who)
    if item == nil then return nil, "sem_item" end
    local extra = extraKind(item, who)
    if extra then return extra, nil end
    local fullType = tostring(NPCZ.invoke(item, "getFullType") or "")
    if I.MONEY[fullType] then
        if I.wageOn() then return "money", nil end
        return nil, "sem_salario"
    end
    if I.bandageGain(fullType) then return "bandage", nil end
    -- Weapons: a firearm they can use is equipped when handed over; a melee
    -- weapon is kept for when the rounds run out (NPCZ_19_Inventory).
    if isA(item, "HandWeapon") then
        if NPCZ.Arms.melee(fullType) then return "melee", nil end
        if NPCZ.Arms.known(fullType) then return "gun", nil end
        if NPCZ.invoke(item, "isRanged") == true then return nil, "arma_desconhecida" end
    end
    -- Any round or box of the weapon's calibre, whatever mod it comes from.
    local round = NPCZ.Arms.profile(weaponType).ammo
    if NPCZ.Arms.roundsFor(fullType, round) then return "ammo", nil end
    if isAnyAmmo(fullType) then return nil, "calibre_errado" end
    if I.foodUnits(item) > 0 then return "food", nil end
    if isA(item, "Food") and (NPCZ.invoke(item, "getHungChange") or 0) < 0 then return nil, "estragada" end
    if I.waterUnits(item) > 0 then return "water", nil end
    return nil, "nao_aceita"
end

-- The item as a table. Only what differs from a fresh item of the type is
-- written, so plain items (rounds, nails, an empty bag) stack by type.
-- `kind`: what acceptance() called it (passed on to refusal()).
function I.snapshot(item, kind)
    local why = I.refusal(item, kind)
    if why then return nil, why end
    local fullType = NPCZ.invoke(item, "getFullType")
    if fullType == nil then return nil, "sem_item" end

    local entry = {
        t = tostring(fullType),
        n = 1,
        w = round(NPCZ.invoke(item, "getActualWeight") or NPCZ.invoke(item, "getWeight") or 0.1, 0.01),
        nm = tostring(NPCZ.invoke(item, "getDisplayName") or fullType),
    }

    local condMax = NPCZ.invoke(item, "getConditionMax") or 0
    local cond = NPCZ.invoke(item, "getCondition")
    if condMax > 0 and cond ~= nil and cond < condMax then entry.c = cond end

    if isA(item, "Food") then
        local age = NPCZ.invoke(item, "getAge") or 0
        if age > 0 then entry.a = round(age, 0.01) end
        entry.h = NPCZ.invoke(item, "getHungChange")
        local units = I.foodUnits(item)
        if units > 0 then entry.fu = units end
    end

    local container = NPCZ.invoke(item, "getFluidContainer")
    if container ~= nil then
        local amount = NPCZ.invoke(container, "getAmount") or 0
        if amount > 0 then
            entry.f = round(amount, 0.001)
            entry.ft = fluidName(container) or "Water"
        else
            entry.f = 0
        end
        -- How much it holds when full, so the panel can say "gasolina 60%".
        local capacity = NPCZ.invoke(container, "getCapacity") or 0
        if capacity > 0 then entry.fc = round(capacity, 0.001) end
    elseif isA(item, "DrainableComboItem") then
        local delta = NPCZ.invoke(item, "getCurrentUsesFloat") or NPCZ.invoke(item, "getUsedDelta")
        if delta ~= nil and delta < 1 then entry.d = round(delta, 0.001) end
    end
    local units = I.waterUnits(item)
    if units > 0 then entry.wu = units end

    if isA(item, "HandWeapon") then
        local rounds = NPCZ.invoke(item, "getCurrentAmmoCount") or 0
        if rounds > 0 then entry.ca = rounds end
        if NPCZ.invoke(item, "isContainsClip") == true then entry.cl = true end
    end
    -- Kept and put back on restore, so a tag another mod wrote survives
    -- the trip through the NPC.
    entry.md = modDataOf(item)
    -- What kind of weapon, if any: the panel offers "Equipar" for these.
    if NPCZ.Arms.melee(entry.t) then
        entry.k = "melee"
    elseif isA(item, "HandWeapon") and NPCZ.Arms.known(entry.t) then
        entry.k = "gun"
    end
    return entry, nil
end

-- Plain entries (nothing but type, count, weight, name) stack.
function I.isPlain(entry)
    return entry.c == nil and entry.a == nil and entry.h == nil and entry.f == nil
        and entry.d == nil and entry.ca == nil and entry.cl == nil
        and entry.fu == nil and entry.wu == nil and entry.md == nil
end

local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for key, value in pairs(a) do
        if not same(value, b[key]) then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

local STATE_FIELDS = { "c", "a", "h", "f", "ft", "d", "ca", "cl", "fu", "wu", "md", "iss" }

-- Two entries of one type in the same state stack: plain rounds, and also
-- rounds that all carry the same tag from another mod.
function I.sameState(a, b)
    if a == nil or b == nil or a.t ~= b.t then return false end
    for _, field in ipairs(STATE_FIELDS) do
        if not same(a[field], b[field]) then return false end
    end
    return true
end

local function setFluid(container, name, amount)
    NPCZ.call(container, "Empty")
    if amount == nil or amount <= 0 then return end
    local fluidType = FluidType and FluidType[name] or nil
    if fluidType == nil or not NPCZ.call(container, "addFluid", fluidType, amount) then
        NPCZ.call(container, "addFluid", name, amount)
    end
end

-- One fresh item of the entry's type with the entry's state put back.
function I.restore(entry)
    if type(entry) ~= "table" or entry.t == nil then return nil end
    local item = NPCZ.Arms.makeItem(entry.t)
    if item == nil then return nil end
    if entry.c then NPCZ.call(item, "setCondition", math.floor(entry.c)) end
    if entry.a then NPCZ.call(item, "setAge", entry.a) end
    if entry.h then NPCZ.call(item, "setHungChange", entry.h) end
    if entry.f ~= nil then
        local container = NPCZ.invoke(item, "getFluidContainer")
        if container then setFluid(container, entry.ft or "Water", entry.f) end
    end
    if entry.d then
        if not NPCZ.call(item, "setCurrentUsesFloat", entry.d) then NPCZ.call(item, "setUsedDelta", entry.d) end
    end
    if entry.ca then NPCZ.call(item, "setCurrentAmmoCount", math.floor(entry.ca)) end
    if entry.cl then NPCZ.call(item, "setContainsClip", true) end
    if type(entry.md) == "table" then
        local data = NPCZ.invoke(item, "getModData")
        if data then
            for key, value in pairs(entry.md) do data[key] = NPCZ.deepCopy(value) end
        end
    end
    return item
end

-- Display name and icon texture of a type, for the panel.
function I.scriptInfo(fullType)
    local name, texture = tostring(fullType), nil
    local manager = getScriptManager and getScriptManager()
    local script = manager and NPCZ.invoke(manager, "FindItem", fullType)
    if script then
        name = tostring(NPCZ.invoke(script, "getDisplayName") or name)
        local icon = NPCZ.invoke(script, "getIcon")
        if icon and getTexture then texture = getTexture("Item_" .. tostring(icon)) end
    end
    return name, texture
end
