-- NPCZ: weapons -- what an NPC carries, how it holds it, and what a shot does.
--
-- Nothing here decides WHEN to shoot. The client that drives the body asks
-- (NPCZ_23_Drive), the server checks and settles it (NPCZ_17_Combat), and
-- every machine near plays the shot (sound, flash, the aim pose). This file
-- only knows weapons:
--
--   NPCZ.Arms.profile(type)          range, pace, damage, hands, ammo, sound
--   NPCZ.Arms.forRole(role)          the default weapon of a role
--   NPCZ.Arms.equip(zed, type)       the weapon in the body's hand, on this machine
--   NPCZ.Arms.playShot(zed, type)    sound + muzzle flash where the body stands
--   NPCZ.Arms.hurtPlayer(p, hit)     a settled hit, written on a player
--
-- Two engine traps live here too:
--   * setPrimaryHandItem on a zombie fires OnEquipPrimary, and vanilla's
--     fishing handler assumes the character is a player and throws. It is
--     wrapped to ignore anything that is not a player.
--   * other mods' OnEquipPrimary handlers can make the same assumption, so
--     handlers added after this file are skipped while we equip a body.

NPCZ = NPCZ or {}
NPCZ.Arms = NPCZ.Arms or {}

local A = NPCZ.Arms

-- ---------------------------------------------------------------- profiles

-- Damage is what a hit takes off a player's overall health (0-100). The
-- spread keeps any single shot well under a third of a healthy player.
-- zdmg is what a hit takes off a walker's health (a walker has about 1.8):
-- a pistol needs two hits, a hunting rifle or a shotgun one.
-- Sounds and ammo are the weapons' own, read out of the installed game's
-- media/scripts/generated/items (SwingSound, AmmoType).
A.PROFILES = {
    ["Base.Pistol"] = {
        hands = "handgun", range = 12, gapMs = 1100, dmin = 8, dmax = 16, zdmg = 0.9,
        ammo = "Base.Bullets9mm", sound = "M9Shoot",
    },
    ["Base.Revolver"] = {
        hands = "handgun", range = 12, gapMs = 1300, dmin = 10, dmax = 18, zdmg = 1.2,
        ammo = "Base.Bullets357", sound = "M625Shoot",
    },
    ["Base.AssaultRifle"] = {
        hands = "rifle", range = 18, gapMs = 900, dmin = 12, dmax = 22, zdmg = 1.1,
        ammo = "Base.556Bullets", sound = "M16Shoot",
    },
    ["Base.HuntingRifle"] = {
        hands = "rifle", range = 20, gapMs = 1800, dmin = 16, dmax = 26, zdmg = 2.2,
        ammo = "Base.308Bullets", sound = "MSR788Shoot",
    },
    ["Base.Shotgun"] = {
        hands = "rifle", range = 8, gapMs = 1700, dmin = 14, dmax = 28, zdmg = 2.0,
        ammo = "Base.ShotgunShells", sound = "JS2000ShotgunShoot",
    },
}

-- Boxes an NPC opens when its loose rounds run out: box -> the round and how
-- many it holds (the game's own OpenBoxOf* recipes).
A.AMMO_BOXES = {
    ["Base.Bullets9mmBox"] = { round = "Base.Bullets9mm", n = 50 },
    ["Base.Bullets357Box"] = { round = "Base.Bullets357", n = 50 },
    ["Base.556Box"] = { round = "Base.556Bullets", n = 20 },
    ["Base.308Box"] = { round = "Base.308Bullets", n = 20 },
    ["Base.ShotgunShellsBox"] = { round = "Base.ShotgunShells", n = 25 },
    ["Base.Bullets45Box"] = { round = "Base.Bullets45", n = 50 },
    ["Base.Bullets38Box"] = { round = "Base.Bullets38", n = 50 },
    ["Base.Bullets44Box"] = { round = "Base.Bullets44", n = 20 },
    ["Base.3030Box"] = { round = "Base.3030Bullets", n = 20 },
}

-- ----------------------------------------------------------------- calibre
--
-- A gun takes the rounds of its CALIBRE, not one item: the game's own rounds
-- and the ones other weapon mods add (Guns of Marz: MarzGuns.12Gauge_Shell_*,
-- 9x19_Bullet, 556x45_Bullet_HollowPoint ...) are the same ammunition to a
-- person holding the gun. The calibre is read off the item's name, so every
-- variant of a calibre counts without listing it.

-- Game items by name (module Base) -> calibre. The .38 and the .357 share a
-- calibre, as they do in the weapon mods' own ammo families.
local CALIBRE = {
    Bullets9mm = "9x19", Bullets9mmBox = "9x19",
    Bullets45 = "45", Bullets45Box = "45",
    Bullets38 = "38357", Bullets38Box = "38357",
    Bullets357 = "38357", Bullets357Box = "38357",
    Bullets44 = "44", Bullets44Box = "44",
    ["556Bullets"] = "556", ["556Box"] = "556",
    ["308Bullets"] = "308", ["308Box"] = "308",
    ["3030Bullets"] = "3030", ["3030Box"] = "3030",
    ShotgunShells = "12g", ShotgunShellsBox = "12g",
}

-- Weapon-mod items are named <calibre>_<Bullet|Shell|Round|Box>[_Variant].
-- The names that stand for the same calibre as a game round.
local MOD_MODULES = { MarzGuns = true, SWMG = true }
local MOD_CALIBRE = {
    ["556x45"] = "556", ["223"] = "556",
    ["762x51"] = "308", ["308"] = "308",
    ["38"] = "38357", ["357"] = "38357",
    ["12Gauge"] = "12g",
}
-- What a loose round of the calibre is called, when it is not "Bullet".
local MOD_ROUND_KIND = { ["12Gauge"] = "Shell", ["40mm"] = "Round" }
-- Rounds in a box of the calibre (the mod's OpenBoxOf*Bullets recipes).
local MOD_BOX_COUNT = {
    ["9x19"] = 50, ["45"] = 50, ["38"] = 50, ["357"] = 50,
    ["12Gauge"] = 25, ["44"] = 25, ["50"] = 25, ["40mm"] = 10,
}
local MOD_KINDS = { Bullet = true, Shell = true, Round = true, Box = true }

local function splitType(fullType)
    return string.match(tostring(fullType or ""), "^([^.]+)%.(.+)$")
end

-- The calibre a round or a box belongs to, or nil for anything else (a
-- casing, a magazine, a carton are not ammunition an NPC loads).
function A.calibreOf(fullType)
    local module, name = splitType(fullType)
    if name == nil then return nil end
    if module == "Base" then return CALIBRE[name] end
    if not MOD_MODULES[module] then return nil end
    local prefix, kind = string.match(name, "^([^_]+)_(%a+)")
    if prefix == nil or not MOD_KINDS[kind] then return nil end
    return MOD_CALIBRE[prefix] or prefix
end

local modBoxes = {}   -- type -> { round, n } | false

-- What a box holds: { round, n }, or nil when `fullType` is not a box. A
-- weapon-mod box is worked out from its name and kept only if the round it
-- opens into exists.
function A.boxOf(fullType)
    local known = A.AMMO_BOXES[fullType]
    if known then return known end
    local cached = modBoxes[fullType]
    if cached ~= nil then return cached or nil end
    modBoxes[fullType] = false
    local module, name = splitType(fullType)
    if not MOD_MODULES[module or ""] then return nil end
    local prefix, variant = string.match(name, "^([^_]+)_Box(.*)$")
    if prefix == nil then return nil end
    local round = module .. "." .. prefix .. "_" .. (MOD_ROUND_KIND[prefix] or "Bullet") .. variant
    local manager = getScriptManager and getScriptManager()
    if manager == nil or NPCZ.invoke(manager, "FindItem", round) == nil then return nil end
    modBoxes[fullType] = { round = round, n = MOD_BOX_COUNT[prefix] or 20 }
    return modBoxes[fullType]
end

-- How many rounds one `fullType` gives a gun that fires `ammo`: 1 for a loose
-- round of its calibre, the box's count for a box of it, nil for the rest.
function A.roundsFor(fullType, ammo)
    if ammo == nil or fullType == nil then return nil end
    if fullType == ammo then return 1 end
    local calibre = A.calibreOf(ammo)
    if calibre == nil or A.calibreOf(fullType) ~= calibre then return nil end
    local box = A.boxOf(fullType)
    -- A box whose round could not be resolved is not counted as one round.
    if box == nil and string.find(fullType, "Box", 1, true) then return nil end
    return box and box.n or 1
end

A.DEFAULT = "Base.Pistol"

A.ROLE_WEAPON = {
    guard = "Base.AssaultRifle",
    trader = "Base.Pistol",
    medic = "Base.Pistol",
    mechanic = "Base.Shotgun",
    farmer = "Base.HuntingRifle",
    ranger = "Base.HuntingRifle",
}

-- Any other firearm is read off its own item script, once per type: the
-- round it takes, its sound, reach and damage. So a gun a player hands over
-- works whether or not it is in the table above.
local derived = {}      -- type -> profile | false

local function isRangedItem(item)
    return NPCZ.invoke(item, "isRanged") == true or NPCZ.invoke(item, "isAimedFirearm") == true
end

local function ammoKeyOf(item)
    local ammo = NPCZ.invoke(item, "getAmmoType")
    if ammo == nil then return nil end
    if type(ammo) == "string" then return ammo ~= "" and ammo or nil end
    local key = NPCZ.invoke(ammo, "getItemKey")
    return key and tostring(key) or nil
end

local function deriveGun(weaponType)
    local cached = derived[weaponType]
    if cached ~= nil then return cached or nil end
    derived[weaponType] = false
    local item = A.makeItem and A.makeItem(weaponType)
    if item == nil or not isRangedItem(item) then return nil end
    local ammo = ammoKeyOf(item)
    if ammo == nil then return nil end
    local twoHands = NPCZ.invoke(item, "isTwoHandWeapon") == true
    local minDamage = tonumber(NPCZ.invoke(item, "getMinDamage")) or 1
    local maxDamage = tonumber(NPCZ.invoke(item, "getMaxDamage")) or 1.5
    local shells = string.find(string.lower(ammo), "shell") ~= nil
    local profile = {
        hands = twoHands and "rifle" or "handgun",
        range = math.floor(NPCZ.clamp(NPCZ.invoke(item, "getMaxRange"), 6, 20, 12)),
        gapMs = shells and 1700 or (twoHands and 1500 or 1100),
        dmin = math.floor(NPCZ.clamp(6 + minDamage * 4, 6, 18, 8)),
        dmax = math.floor(NPCZ.clamp(12 + maxDamage * 6, 12, 30, 16)),
        zdmg = NPCZ.clamp((minDamage + maxDamage) / 2 * 1.2, 0.8, 2.4, 1),
        ammo = ammo,
        sound = tostring(NPCZ.invoke(item, "getSwingSound") or "M9Shoot"),
        derived = true,
    }
    derived[weaponType] = profile
    return profile
end

function A.profile(weaponType)
    local key = tostring(weaponType or "")
    return A.PROFILES[key] or deriveGun(key) or A.PROFILES[A.DEFAULT]
end

-- How far this NPC shoots (a record, or a stamp on the client): its own
-- `reach` when it has one (a boss with a scope), else its weapon's range.
function A.reachOf(holder)
    local reach = tonumber(holder and holder.reach)
    if reach and reach > 0 then return reach end
    return A.profile(holder and holder.weapon).range
end

-- A firearm NPCZ can use: in the table, or read off its script.
function A.known(weaponType)
    local key = tostring(weaponType or "")
    return A.PROFILES[key] ~= nil or deriveGun(key) ~= nil
end

-- ------------------------------------------------------------------ melee

-- A melee weapon, read off its item script once per type: which swing to
-- play (a node in AnimSets/zombie/bumped/npcz_swing_*.xml), how far it
-- reaches, how often it swings and what a hit does. nil: not a melee
-- weapon.
local meleeCache = {}   -- type -> profile | false

local SWING_CLIP = {
    Stab = "NPCZSwingKnife",
    Spear = "NPCZSwingSpear",
    Heavy = "NPCZSwingHeavy",
}

local function hasBlade(item)
    local list = NPCZ.invoke(item, "getCategories")
    local count = list and (NPCZ.invoke(list, "size") or 0) or 0
    for index = 0, count - 1 do
        local name = string.lower(tostring(NPCZ.invoke(list, "get", index) or ""))
        if string.find(name, "blade") or string.find(name, "axe") then return true end
    end
    return false
end

function A.melee(weaponType)
    local key = tostring(weaponType or "")
    if key == "" then return nil end
    local cached = meleeCache[key]
    if cached ~= nil then return cached or nil end
    meleeCache[key] = false
    local item = A.makeItem and A.makeItem(key)
    if item == nil or isRangedItem(item) then return nil end
    local ok, weapon = pcall(function() return instanceof(item, "HandWeapon") end)
    if not (ok and weapon == true) then return nil end

    local swing = tostring(NPCZ.invoke(item, "getSwingAnim") or "")
    local twoHands = NPCZ.invoke(item, "isTwoHandWeapon") == true
    local clip = SWING_CLIP[swing] or (twoHands and "NPCZSwing2H" or "NPCZSwing1H")
    -- How it is carried standing and walking, the way the game carries it
    -- for a player (AnimSets/player idle and walk: Weapon heavy / 2handed /
    -- spear): a heavy weapon on its own clips, a bat or a spear in both
    -- hands, anything one-handed the barehand way. A bat held on the
    -- barehand clips points ahead like a gun.
    local hands = "barehand"
    if swing == "Heavy" then
        hands = "heavy"
    elseif twoHands or swing == "Spear" then
        hands = "bat"
    end
    local minDamage = tonumber(NPCZ.invoke(item, "getMinDamage")) or 0.5
    local maxDamage = tonumber(NPCZ.invoke(item, "getMaxDamage")) or 1
    local profile = {
        t = key,
        clip = clip,
        hands = hands,
        reach = NPCZ.clamp(NPCZ.invoke(item, "getMaxRange"), 0.9, 2.2, 1.2),
        gapMs = clip == "NPCZSwingHeavy" and 1900 or (clip == "NPCZSwingKnife" and 1000 or 1400),
        -- off a player's overall health (0-100), like a shot but smaller
        dmin = math.floor(NPCZ.clamp(4 + minDamage * 5, 4, 14, 6)),
        dmax = math.floor(NPCZ.clamp(8 + maxDamage * 7, 8, 24, 12)),
        -- off a walker's health (about 1.8)
        zdmg = NPCZ.clamp((minDamage + maxDamage) / 2 * 1.1, 0.4, 2.4, 0.8),
        blade = hasBlade(item) or swing == "Stab",
        sound = tostring(NPCZ.invoke(item, "getSwingSound") or ""),
        rank = maxDamage + minDamage,
    }
    meleeCache[key] = profile
    return profile
end

function A.forRole(role)
    return A.ROLE_WEAPON[tostring(role or "")] or A.DEFAULT
end

-- What a player aiming at someone has in hand: "gun", "melee" or "none"
-- (empty hands, or an item that is no weapon). Aiming in B42 is the stance,
-- not the weapon, so it happens bare-handed too.
function A.threatOf(player)
    local item = NPCZ.invoke(player, "getPrimaryHandItem")
    if item == nil then return "none" end
    local ok, weapon = pcall(function() return instanceof(item, "HandWeapon") end)
    if not (ok and weapon == true) then return "none" end
    if NPCZ.invoke(item, "isRanged") == true or NPCZ.invoke(item, "isAimedFirearm") == true then
        return "gun"
    end
    return "melee"
end

-- A consumer mod can add a weapon; it must say how to hold and fire it.
function A.define(weaponType, profile)
    if type(weaponType) ~= "string" or type(profile) ~= "table" then return false end
    if profile.hands ~= "rifle" and profile.hands ~= "handgun" then return false end
    A.PROFILES[weaponType] = profile
    return true
end

-- ------------------------------------------------------------------ compat

local equipping = false

local function patchFishing()
    if not (Fishing and Fishing.Handler) or Fishing.Handler._npczSafe then return end
    local original = Fishing.Handler.handleFishing
    if type(original) ~= "function" then return end
    Fishing.Handler._npczSafe = true
    Fishing.Handler.handleFishing = function(character, item)
        if character == nil then return end
        local isPlayer = false
        pcall(function() isPlayer = instanceof(character, "IsoPlayer") end)
        if not isPlayer then return end
        return original(character, item)
    end
end

-- Handlers registered from now on are not called while a body of ours is
-- being armed. Handlers registered before this file loaded cannot be
-- reached this way; the fishing one is handled above.
local function shieldEquipEvent()
    local event = Events and Events.OnEquipPrimary
    if type(event) ~= "table" or event._npczShield or type(event.Add) ~= "function" then return end
    event._npczShield = true
    local add = event.Add
    event.Add = function(handler)
        if type(handler) ~= "function" then return add(handler) end
        return add(function(...)
            if equipping then return end
            return handler(...)
        end)
    end
end

pcall(patchFishing)
pcall(shieldEquipEvent)
Events.OnGameBoot.Add(function() pcall(patchFishing) end)
Events.OnGameStart.Add(function() pcall(patchFishing) end)

-- ------------------------------------------------------------------- equip

local function makeItem(fullType)
    local item = nil
    if instanceItem then
        local ok, made = pcall(instanceItem, fullType)
        if ok then item = made end
    end
    if item == nil and InventoryItemFactory and InventoryItemFactory.CreateItem then
        local ok, made = pcall(InventoryItemFactory.CreateItem, fullType)
        if ok then item = made end
    end
    return item
end
A.makeItem = makeItem

local function typeOf(item)
    if item == nil then return nil end
    return NPCZ.invoke(item, "getFullType")
end

-- Items made per body on this machine, so a hand that keeps being emptied
-- does not get a brand new item every time.
local madeFor = {}

-- Types no item can be made from (the unarmed marker NPCZ.Unarmed, a weapon
-- from a mod that is gone). The engine logs "Couldn't find item" on every
-- try, and equip runs on every body refresh, so such a type is tried once.
local unmakeable = {}

-- The weapon in the body's hand, and the variables our AnimSet nodes read
-- to hold it. Runs on every machine: the hand of a zombie is drawn from
-- what each machine puts there.
function A.equip(zed, weaponType, bodyKey)
    if zed == nil then return false end
    weaponType = tostring(weaponType or A.DEFAULT)
    -- A melee weapon is carried the way its profile says (barehand, bat or
    -- heavy: AnimSets idle and walk nodes, NPCZHands); a gun by its hands.
    local profile = A.melee(weaponType) or A.profile(weaponType)

    local held = NPCZ.invoke(zed, "getPrimaryHandItem")
    if held ~= nil and typeOf(held) == weaponType then
        NPCZ.call(zed, "setVariable", NPCZ.VAR_HANDS, profile.hands)
        return true
    end

    -- Whatever the outfit strapped on (a bat on the back) goes first.
    NPCZ.call(zed, "clearAttachedItems")

    local key = tostring(bodyKey or "")
    local item = madeFor[key]
    if item == nil or typeOf(item) ~= weaponType then
        item = nil
        if not unmakeable[weaponType] then
            item = makeItem(weaponType)
            if item == nil then unmakeable[weaponType] = true end
        end
        madeFor[key] = item
    end
    if item == nil then
        NPCZ.call(zed, "setVariable", NPCZ.VAR_HANDS, "barehand")
        return false
    end

    equipping = true
    local ok = pcall(function() zed:setPrimaryHandItem(item) end)
    equipping = false

    NPCZ.call(zed, "resetEquippedHandsModels")
    NPCZ.call(zed, "setVariable", NPCZ.VAR_HANDS, ok and profile.hands or "barehand")
    return ok
end

function A.forget(bodyKey)
    madeFor[tostring(bodyKey or "")] = nil
end

-- --------------------------------------------------------------------- fx

-- The shot, where the body stands. Played from the square's own world
-- emitter: a character's emitter left NPC gunshots silent for some players.
function A.playShot(zed, weaponType)
    if zed == nil then return end
    local profile = A.profile(weaponType)
    local square = NPCZ.invoke(zed, "getCurrentSquare")
    if square then
        if not NPCZ.call(square, "playSound", profile.sound) then
            NPCZ.call(square, "playSound", "M9Shoot")
        end
    end

    -- A muzzle flash: a short-lived light. The engine's own startMuzzleFlash
    -- throws on a zombie in B42.
    if square and IsoLightSource and IsoLightSource.new then
        pcall(function()
            local light = IsoLightSource.new(square:getX(), square:getY(), square:getZ(),
                0.9, 0.8, 0.6, 16, 1)
            local cell = getCell and getCell()
            if cell and cell.addLamppost then cell:addLamppost(light) end
        end)
    end
end

-- The noise that brings walkers, from the machine that drives the body
-- (the world sound manager forwards it to the server).
function A.makeNoise(zed, weaponType)
    if zed == nil or not addSound then return end
    local radius = weaponType == "Base.Pistol" and 40 or 60
    pcall(function()
        addSound(zed, math.floor(zed:getX()), math.floor(zed:getY()),
            math.floor(zed:getZ() or 0), radius, radius)
    end)
end

-- ------------------------------------------------------------------ damage

-- Where a shot lands on a player, weighted: mostly torso and arms.
local PARTS = {
    { "Torso_Upper", 24 }, { "Torso_Lower", 18 }, { "UpperArm_L", 8 }, { "UpperArm_R", 8 },
    { "ForeArm_L", 7 }, { "ForeArm_R", 7 }, { "Head", 8 }, { "Neck", 3 },
    { "UpperLeg_L", 6 }, { "UpperLeg_R", 6 }, { "Groin", 5 },
}

function A.rollPart()
    local total = 0
    for i = 1, #PARTS do total = total + PARTS[i][2] end
    local roll = NPCZ.rand(total)
    for i = 1, #PARTS do
        roll = roll - PARTS[i][2]
        if roll < 0 then return PARTS[i][1] end
    end
    return "Torso_Upper"
end

-- ------------------------------------------------------------------ armour
--
-- What the player wears counts, the way the game counts it: the clothing
-- defence of the body part hit (getBodyPartClothingDefense -- the same
-- numbers the character's protection screen shows), bullet defence for a
-- shot, scratch/cut defence for a melee hit. Settled ONCE, on the server
-- (A.shield, NPCZ_17_Combat), and written into the wound, so the server and
-- the victim's client apply the very same outcome:
--   * the damage drops by up to ARMOUR_MAX_CUT at full defence;
--   * with the part's defence as the chance, the bullet does not go through
--     (no bullet lodged, no hole in the skin) -- a blade does not cut;
--   * the piece that took it (the best defence covering that part) loses a
--     little condition, as armour does.
local ARMOUR_MAX_CUT = 0.75
local STOPPED_MUL = 0.5     -- what still gets through a stopped bullet: the blow

local function bloodPartOf(partName)
    local partType = BodyPartType and partName and BodyPartType[partName] or nil
    if partType == nil or not (BodyPartType.ToIndex and BloodBodyPartType and BloodBodyPartType.FromIndex) then
        return nil, nil
    end
    local index, blood = nil, nil
    pcall(function() index = BodyPartType.ToIndex(partType) end)
    if index then pcall(function() blood = BloodBodyPartType.FromIndex(index) end) end
    return index, blood
end

local function covers(item, blood)
    local parts = NPCZ.invoke(item, "getCoveredParts")
    local count = parts and (NPCZ.invoke(parts, "size") or 0) or 0
    for index = 0, count - 1 do
        if NPCZ.invoke(parts, "get", index) == blood then return true end
    end
    return false
end

-- The worn piece protecting `partName` best against this kind of hit.
local function bestCover(player, blood, melee)
    local worn = NPCZ.invoke(player, "getWornItems")
    local count = worn and (NPCZ.invoke(worn, "size") or 0) or 0
    local best, bestDefense = nil, 0
    for index = 0, count - 1 do
        local item = NPCZ.invoke(worn, "getItemByIndex", index)
        if item and covers(item, blood) then
            local defense = tonumber(NPCZ.invoke(item, melee and "getScratchDefense" or "getBulletDefense")) or 0
            if defense > bestDefense then best, bestDefense = item, defense end
        end
    end
    return best
end

-- The one rule for armour, players' and NPCs' alike: `dmg` through a
-- defence of 0-100. Returns what gets through, and whether the piece
-- stopped it (the defence is the chance; stopped, half of the rest is the
-- blow).
function A.absorb(dmg, defense)
    defense = NPCZ.clamp(defense, 0, 100, 0)
    if defense <= 0 then return dmg, false end
    dmg = dmg * (1 - defense / 100 * ARMOUR_MAX_CUT)
    if NPCZ.rand(100) < defense then return dmg * STOPPED_MUL, true end
    return dmg, false
end

-- A piece's own defence (0-100), off its item script: bullet for a shot,
-- scratch for a blow. Read once per type.
local defenseCache = {}
function A.pieceDefense(fullType, melee)
    local key = tostring(fullType) .. (melee and "|m" or "|b")
    local cached = defenseCache[key]
    if cached ~= nil then return cached end
    local item = A.makeItem and A.makeItem(fullType)
    local value = item and tonumber(NPCZ.invoke(item, melee and "getScratchDefense" or "getBulletDefense")) or 0
    defenseCache[key] = NPCZ.clamp(value, 0, 100, 0)
    return defenseCache[key]
end

-- Server: settle what the player's clothing does to `hit` (dmg, part, melee,
-- blade), in place. Adds def (0-100), stopped, and armor / wear when a piece
-- took it.
function A.shield(player, hit)
    if player == nil or type(hit) ~= "table" then return hit end
    local index, blood = bloodPartOf(hit.part)
    if index == nil then return hit end
    -- bite = false; bullet = true for a shot (scratch defence for a blade).
    local defense = tonumber(NPCZ.invoke(player, "getBodyPartClothingDefense", index, false, hit.melee ~= true)) or 0
    defense = NPCZ.clamp(defense, 0, 100, 0)
    hit.def = math.floor(defense)
    if defense <= 0 then return hit end
    local dmg, stopped = A.absorb(tonumber(hit.dmg) or 0, defense)
    hit.stopped = stopped or nil
    hit.dmg = math.max(1, math.floor(dmg + 0.5))
    local piece = blood and bestCover(player, blood, hit.melee == true)
    if piece then
        hit.armor = tostring(NPCZ.invoke(piece, "getFullType") or "")
        hit.wear = 1 + NPCZ.rand(hit.melee and 2 or 3)
    end
    return hit
end

-- The piece that took the hit loses condition (on every machine that applies
-- the wound: the same number from the same state).
local function wearArmor(player, hit)
    if hit.armor == nil or hit.armor == "" or (tonumber(hit.wear) or 0) <= 0 then return end
    local _, blood = bloodPartOf(hit.part)
    local worn = NPCZ.invoke(player, "getWornItems")
    local count = worn and (NPCZ.invoke(worn, "size") or 0) or 0
    for index = 0, count - 1 do
        local item = NPCZ.invoke(worn, "getItemByIndex", index)
        if item and tostring(NPCZ.invoke(item, "getFullType") or "") == hit.armor and (blood == nil or covers(item, blood)) then
            local condition = tonumber(NPCZ.invoke(item, "getCondition")) or 0
            NPCZ.call(item, "setCondition", math.max(0, condition - math.floor(hit.wear)))
            -- The owner's client tells the server about its own item.
            if isClient and isClient() then NPCZ.call(item, "syncItemFields") end
            return
        end
    end
end

-- Write a settled hit on a player: overall health, pain, and a bullet in the
-- body part. Called by the server on its own copy of the player (the one
-- that counts in B42 -- a client-only change is wiped by the next player
-- update) and by the victim's client, for the wound to show at once.
function A.hurtPlayer(player, hit)
    if player == nil or type(hit) ~= "table" then return false end
    if NPCZ.invoke(player, "isAlive") == false then return false end
    local bodyDamage = NPCZ.invoke(player, "getBodyDamage")
    if bodyDamage == nil then return false end

    local drop = NPCZ.clamp(hit.dmg, 0, 30, 0)
    if drop > 0 then
        NPCZ.call(bodyDamage, "ReduceGeneralHealth", drop)
        local stats = NPCZ.invoke(player, "getStats")
        local pain = stats and NPCZ.invoke(stats, "getPain")
        if stats and type(pain) == "number" then
            NPCZ.call(stats, "setPain", math.min(100, pain + math.min(40, drop * 1.5)))
        end
    end

    -- The armour's share (A.shield, settled on the server): the piece that
    -- took it wears.
    wearArmor(player, hit)

    local partType = BodyPartType and hit.part and BodyPartType[hit.part] or nil
    local part = partType and NPCZ.invoke(bodyDamage, "getBodyPart", partType) or nil
    -- Stopped by what they wear: a bruise, no wound (health and pain above).
    if hit.stopped then return true end
    if part then
        if hit.melee then
            -- A blade cuts; a club only bruises (the health above).
            if hit.blade then NPCZ.call(part, "setCut", true) end
        else
            NPCZ.call(part, "setHaveBullet", true, 1)
        end
    end

    local bloodIndex = nil
    if BodyPartType and BodyPartType.ToIndex and partType then
        pcall(function() bloodIndex = BodyPartType.ToIndex(partType) end)
    end
    if bloodIndex and BloodBodyPartType and BloodBodyPartType.FromIndex then
        local blood = nil
        pcall(function() blood = BloodBodyPartType.FromIndex(bloodIndex) end)
        if blood then
            NPCZ.call(player, "addBlood", blood, false, true, false)
            if not hit.melee or hit.blade then NPCZ.call(player, "addHole", blood, false) end
        end
    end
    return true
end

-- A swing, where the body stands: the weapon's own swing sound.
function A.playSwing(zed, meleeType)
    local profile = A.melee(meleeType)
    local square = zed and NPCZ.invoke(zed, "getCurrentSquare")
    if square and profile and profile.sound ~= "" then NPCZ.call(square, "playSound", profile.sound) end
end

-- What the victim feels, on their own screen.
function A.hurtFx(player)
    if player == nil then return end
    NPCZ.call(player, "playHurtSound")
    NPCZ.call(player, "splatBloodFloorBig")
end
