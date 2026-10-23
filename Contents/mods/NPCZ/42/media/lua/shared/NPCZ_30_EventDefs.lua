-- NPCZ Events: what a bandit event is made of.
--
-- The event system lives in three files of its own, apart from the NPC core:
--   shared/NPCZ_30_EventDefs     this file: tiers, loot tables, lines
--   server/NPCZ_30_Events        starting, running and ending events
--   client/NPCZ_30_EventsClient  admin menu, the alert and the map marker
-- It only talks to the core through NPCZ.API (hire, setHostile,
-- addDeathLoot, addGreeter, dismiss) and a sandbox switch of its own
-- (EventsEnabled), so it can be turned off -- or taken out -- without the
-- rest of NPCZ noticing.
--
-- An event: an admin right-clicks the ground and picks a tier. A group of
-- hostile NPCs is hired around that spot, their leader carrying a hiking
-- bag full of loot. Every player is alerted and the area is marked on the
-- world map (roughly: the circle holds the camp, not centred on it). The
-- event ends when the group is wiped out, when an admin ends it, or when its
-- time runs out with nobody near them.

NPCZ = NPCZ or {}
NPCZ.Events = NPCZ.Events or {}

local E = NPCZ.Events

-- Owner key prefix of every event NPC (NPCZ.API.forOwner finds a group).
E.OWNER_PREFIX = "npcz:event:"
E.ROLE = "bandit"

-- The leader is the boss: this many times a bandit's health (and, with a
-- gun, rounds that never run out).
E.BOSS_HP_MUL = 2

-- ------------------------------------------------------------------ armour
--
-- Bandits may wear a bullet vest and a helmet (the tier's `armor` chances,
-- 0-100; the boss wears both from BOSS_ARMOR_TIER up). It protects them the
-- way a player's clothing protects the player (the NPC core's record.armor,
-- NPCZ_17_Combat.throughArmor): the vest the torso, the helmet the head, by
-- the item's own bullet/scratch defence and condition. The pieces are in
-- their inventory, wear with every hit and drop on the corpse.
-- To be SEEN wearing it, an armoured bandit is dressed in an outfit that
-- carries it (the game's own: PrivateMilitia is 70% vest + 70% army helmet,
-- Police_SWAT always a vest) -- the outfit rolls its items, so now and then
-- the look and the armour do not match.
E.ARMOR = {
    vest = {
        types = { "Base.Vest_BulletArmy", "Base.Vest_BulletPolice", "Base.Vest_BulletCivilian", "Base.Vest_BulletOliveDrab" },
    },
    helmet = {
        types = { "Base.Hat_Army", "Base.Hat_RiotHelmet", "Base.Hat_ArmyWWII" },
    },
}
E.ARMOR_OUTFITS = { "PrivateMilitia", "PrivateMilitia", "Police_SWAT" }
E.BOSS_ARMOR_TIER = 3
-- Condition of a looted piece: this share of new (0-100).
E.ARMOR_WEAR = { 35, 85 }

-- Every bandit may carry a little yarn of their own (dropped on death):
-- this chance (0-100), 1 to 2 rolls.
E.CARRY_YARN_CHANCE = 35

-- ...and, whatever the tier, a scoped hunting rifle: he shoots (and spots
-- people in sight) from further than anyone else in the group.
E.BOSS_GUN = "Base.HuntingRifle"
E.BOSS_REACH = 35

-- A player's shot hurts a bandit only from within this far: as far as their
-- boss shoots back (+2). Anyone who can hit them can be answered -- no more
-- picking the group off from beyond their reach.
E.HURT_REACH = E.BOSS_REACH + 2

-- ---------------------------------------------------------------- sandbox

function E.enabled()
    return NPCZ.enabled() and NPCZ.sandboxBool("EventsEnabled", true)
end

-- REAL hours an event lasts, on the NPCZ clock (server uptime: a night the
-- server was down does not count). It ends early when the group is wiped out.
function E.durationHours()
    return math.floor(NPCZ.sandboxNumber("EventDurationHours", 1, 168, 12))
end

-- Automatic events at the spots an admin marked (the scheduler,
-- server/NPCZ_30_Events).
function E.autoEnabled()
    return NPCZ.sandboxBool("EventAutoEnabled", true)
end

-- Real minutes between one event starting or ending and the next automatic
-- one starting.
function E.cooldownMinutes()
    return math.floor(NPCZ.sandboxNumber("EventCooldownMinutes", 1, 10080, 60))
end

-- Tiles around the event's spot inside which the group chases anyone it is
-- after; a player who gets further away than this is let go.
function E.chaseRadius()
    return math.floor(NPCZ.sandboxNumber("EventChaseRadius", 10, 200, 50))
end

function E.maxActive()
    return math.floor(NPCZ.sandboxNumber("EventMaxActive", 1, 20, 3))
end

-- Radius of the circle drawn on the map (tiles).
function E.mapRadius()
    return math.floor(NPCZ.sandboxNumber("EventMapRadius", 20, 400, 80))
end

function E.lootMultiplier()
    return NPCZ.sandboxNumber("EventLootMultiplier", 0.25, 5, 1)
end

-- ------------------------------------------------------------------ tiers

-- count      how many NPCs, { min, max }
-- guns       how many of them carry a firearm, { min, max } (the rest fight
--            with melee weapons only: meleeOnly)
-- gunTypes   firearms they may carry (NPCZ.Arms.PROFILES)
-- rounds     rounds each gunner carries, { min, max }
-- melee      melee weapons (every NPC carries one; a gunner falls back to it)
-- hpMul      times the sandbox NPCHealth (the leader: E.BOSS_HP_MUL on top)
-- aggro      tiles at which they go after a player (half of it without
--            needing to see them)
-- camp       tiles around the spot they are spread over and walk about
-- bag        the leader's hiking bag
-- loot       rolls per pool: { pool, min, max [, chance 0-100] }
-- cash       loose dollars { min, max }, and $100 bundles { min, max } with
--            a chance (0-100) of any bundle at all -- a rare prize
-- armor      chance (0-100) of a bullet vest and of a helmet, each (E.ARMOR)
-- color      map and alert colour (0-1)
E.TIERS = {
    {
        key = "easy", armor = { vest = 0, helmet = 0 }, name = "Facil", blurb = "so armas brancas",
        color = { 0.95, 0.80, 0.25 },
        count = { 3, 4 }, guns = { 0, 0 }, gunTypes = {}, rounds = { 0, 0 },
        melee = { "Base.BaseballBat", "Base.Crowbar", "Base.KitchenKnife", "Base.LeadPipe",
                  "Base.Pipe", "Base.Hammer", "Base.Wrench", "Base.Pan" },
        hpMul = 0.7, aggro = 12, camp = 5,
        outfits = { "Thug", "Redneck", "Punk", "Bandit_Early", "Biker" },
        leaderOutfits = { "Backpacker", "Camper" },
        bag = "Base.Bag_NormalHikingBag",
        loot = {
            { "food", 6, 8 }, { "drink", 1, 2 }, { "medical", 1, 2 }, { "tools", 1, 2 },
            { "valuables", 0, 1 }, { "ammo", 0, 1, 50 }, { "weapons", 1, 1, 15 },
            { "yarn", 1, 1 },
        },
        cash = { { 20, 60 }, { 1, 1 }, 0 },
    },
    {
        key = "medium", armor = { vest = 15, helmet = 15 }, name = "Medio", blurb = "armas brancas e algumas armas de fogo",
        color = { 0.98, 0.55, 0.20 },
        count = { 4, 5 }, guns = { 1, 2 },
        gunTypes = { "Base.Pistol", "Base.Revolver", "Base.Shotgun" },
        rounds = { 12, 24 },
        melee = { "Base.BaseballBat", "Base.BaseballBat_Nails", "Base.Crowbar", "Base.HuntingKnife",
                  "Base.LeadPipe", "Base.HandAxe", "Base.MeatCleaver" },
        hpMul = 1.0, aggro = 15, camp = 6,
        outfits = { "Bandit", "Bandit_Early", "Thug", "Raider", "Biker", "Redneck" },
        leaderOutfits = { "Backpacker", "Survivalist" },
        bag = "Base.Bag_NormalHikingBag",
        loot = {
            { "food", 7, 10 }, { "drink", 1, 3 }, { "medical", 2, 3 }, { "tools", 2, 3 },
            { "valuables", 1, 2 }, { "ammo", 1, 2 }, { "weapons", 1, 1, 35 },
            { "yarn", 1, 2 },
        },
        cash = { { 30, 90 }, { 1, 1 }, 10 },
    },
    {
        key = "hard", armor = { vest = 45, helmet = 40 }, name = "Dificil", blurb = "grupo bem armado",
        color = { 0.95, 0.30, 0.22 },
        count = { 5, 6 }, guns = { 3, 4 },
        gunTypes = { "Base.Pistol", "Base.Shotgun", "Base.HuntingRifle", "Base.Revolver" },
        rounds = { 20, 40 },
        melee = { "Base.BaseballBat_Nails", "Base.Machete", "Base.HandAxe", "Base.Crowbar",
                  "Base.HuntingKnife", "Base.BaseballBat_Spiked" },
        hpMul = 1.3, aggro = 18, camp = 7,
        outfits = { "Bandit_Mid", "Bandit", "Raider", "Survivalist02_Mid", "Survivalist03_Mid", "PrivateMilitia" },
        leaderOutfits = { "Survivalist", "Survivalist_Mid", "BountyHunter" },
        bag = "Base.Bag_BigHikingBag",
        loot = {
            { "food", 8, 12 }, { "drink", 2, 3 }, { "medical", 3, 4 }, { "tools", 2, 4 },
            { "valuables", 1, 3 }, { "ammo", 2, 3 }, { "weapons", 1, 2, 70 },
            { "yarn", 1, 2 },
        },
        cash = { { 40, 99 }, { 1, 1 }, 20 },
    },
    {
        key = "extreme", armor = { vest = 80, helmet = 70 }, name = "Extremo", blurb = "milicia fortemente armada",
        color = { 0.80, 0.12, 0.30 },
        count = { 6, 8 }, guns = { 5, 7 },
        gunTypes = { "Base.AssaultRifle", "Base.HuntingRifle", "Base.Shotgun", "Base.AssaultRifle" },
        rounds = { 30, 60 },
        melee = { "Base.Machete", "Base.Axe", "Base.BaseballBat_Spiked", "Base.HuntingKnife" },
        hpMul = 1.7, aggro = 20, camp = 8,
        outfits = { "Bandit_Late", "Bandit_Mid", "PrivateMilitia", "Survivalist04_Late",
                    "Survivalist05_Late", "Veteran" },
        leaderOutfits = { "Survivalist_Late", "Survivalist02_Late", "BountyHunter" },
        bag = "Base.Bag_BigHikingBag",
        loot = {
            { "food", 8, 12 }, { "drink", 2, 4 }, { "medical", 4, 6 }, { "tools", 3, 4 },
            { "valuables", 2, 4 }, { "ammo", 3, 5 }, { "weapons", 1, 2 },
            { "yarn", 2, 3 },
        },
        cash = { { 50, 99 }, { 1, 2 }, 35 },
    },
    -- The mega event: a small army. `manual` keeps it out of every random
    -- pick and off the scheduler -- only an admin starts it, from the ground
    -- menu (E.randomTier, E.autoTier).
    {
        key = "mega", manual = true, armor = { vest = 90, helmet = 80 }, name = "Mega",
        blurb = "exercito de bandidos, so manual",
        color = { 0.70, 0.25, 0.95 },
        count = { 10, 20 }, guns = { 8, 16 },
        gunTypes = { "Base.AssaultRifle", "Base.HuntingRifle", "Base.Shotgun", "Base.AssaultRifle", "Base.Pistol" },
        rounds = { 40, 80 },
        melee = { "Base.Machete", "Base.Axe", "Base.BaseballBat_Spiked", "Base.HuntingKnife" },
        hpMul = 1.7, aggro = 25, camp = 14,
        outfits = { "Bandit_Late", "Bandit_Mid", "PrivateMilitia", "Survivalist04_Late",
                    "Survivalist05_Late", "Veteran", "Raider" },
        leaderOutfits = { "Survivalist_Late", "Survivalist02_Late", "BountyHunter" },
        bag = "Base.Bag_BigHikingBag",
        loot = {
            { "food", 14, 20 }, { "drink", 3, 5 }, { "medical", 6, 9 }, { "tools", 4, 7 },
            { "valuables", 4, 7 }, { "ammo", 5, 8 }, { "weapons", 2, 3 },
            { "yarn", 3, 4 },
        },
        cash = { { 80, 99 }, { 2, 4 }, 60 },
    },
}

function E.tier(index)
    return E.TIERS[math.floor(tonumber(index) or 0)]
end

-- A tier picked by chance: never a manual-only one.
function E.randomTier()
    local pool = {}
    for index, tier in ipairs(E.TIERS) do
        if not tier.manual then pool[#pool + 1] = index end
    end
    return pool[1 + NPCZ.rand(#pool)] or 1
end

-- Whether a tier may be fixed on a spot (and so be started by the scheduler).
function E.autoTier(index)
    local tier = E.tier(index)
    return tier ~= nil and not tier.manual
end

-- ------------------------------------------------------------------- loot

-- pool -> { { fullType, weight, min, max }, ... }. A type the installed
-- game does not know is skipped when the bag is packed (NPCZ.Arms.makeItem
-- gives nil), so a missing item costs one roll, never an error.
-- "Base.WaterBottle" is filled with water when packed.
E.LOOT = {
    food = {
        { "Base.TinnedBeans", 10, 1, 2 }, { "Base.CannedChili", 8, 1, 2 }, { "Base.CannedCorn", 8, 1, 2 },
        { "Base.CannedPeaches", 6, 1, 2 }, { "Base.TinnedSoup", 8, 1, 2 }, { "Base.CannedTomato", 6, 1, 1 },
        { "Base.CannedCornedBeef", 6, 1, 2 }, { "Base.TunaTin", 8, 1, 2 }, { "Base.BeefJerky", 6, 1, 2 },
        { "Base.GranolaBar", 6, 1, 3 }, { "Base.Crackers", 6, 1, 1 }, { "Base.PeanutButter", 4, 1, 1 },
        { "Base.Chocolate", 5, 1, 2 }, { "Base.Crisps", 5, 1, 1 }, { "Base.DehydratedMeatStick", 5, 1, 2 },
        { "Base.CannedCarrots", 5, 1, 1 }, { "Base.CannedPotato", 5, 1, 1 }, { "Base.Rice", 3, 1, 1 },
        { "Base.Pasta", 3, 1, 1 }, { "Base.Sugar", 2, 1, 1 }, { "Base.Coffee2", 3, 1, 1 },
    },
    drink = {
        { "Base.WaterBottle", 10, 1, 2 }, { "Base.Pop", 5, 1, 2 }, { "Base.Whiskey", 2, 1, 1 },
    },
    medical = {
        { "Base.Bandage", 10, 1, 3 }, { "Base.AlcoholBandage", 6, 1, 2 }, { "Base.Pills", 6, 1, 1 },
        { "Base.Disinfectant", 5, 1, 1 }, { "Base.SutureNeedle", 4, 1, 2 }, { "Base.Antibiotics", 3, 1, 1 },
        { "Base.PillsVitamins", 4, 1, 1 }, { "Base.PillsBeta", 3, 1, 1 }, { "Base.FirstAidKit", 2, 1, 1 },
    },
    tools = {
        { "Base.Lighter", 8, 1, 1 }, { "Base.Matches", 6, 1, 1 }, { "Base.HandTorch", 6, 1, 1 },
        { "Base.Battery", 8, 1, 3 }, { "Base.DuctTape", 6, 1, 1 }, { "Base.Glue", 4, 1, 1 },
        { "Base.Screwdriver", 5, 1, 1 }, { "Base.Rope", 4, 1, 1 }, { "Base.SheetRope", 3, 1, 1 },
        { "Base.WalkieTalkie3", 2, 1, 1 }, { "Base.CigarettePack", 6, 1, 2 }, { "Base.BookFirstAid1", 2, 1, 1 },
        { "Base.ElectronicsMag1", 2, 1, 1 }, { "Base.Tarp", 2, 1, 1 }, { "Base.Nails", 3, 5, 15 },
    },
    valuables = {
        { "Base.Necklace_Gold", 4, 1, 1 }, { "Base.Ring_Right_RingFinger_Gold", 4, 1, 2 },
        { "Base.GoldBar", 1, 1, 1 }, { "Base.x2Scope", 3, 1, 1 }, { "Base.x4Scope", 2, 1, 1 },
        { "Base.9mmClip", 3, 1, 1 }, { "Base.Vest_BulletCivilian", 1, 1, 1 },
    },
    ammo = {
        { "Base.Bullets9mmBox", 8, 1, 1 }, { "Base.ShotgunShellsBox", 6, 1, 1 },
        { "Base.Bullets357Box", 4, 1, 1 }, { "Base.308Box", 3, 1, 1 }, { "Base.556Box", 2, 1, 1 },
        { "Base.Bullets9mm", 6, 10, 30 }, { "Base.ShotgunShells", 5, 6, 18 },
    },
    -- Rolls of yarn (Base.Yarn): mending clothes, crafting.
    yarn = {
        { "Base.Yarn", 1, 1, 3 },
    },
    weapons = {
        { "Base.Pistol", 6, 1, 1 }, { "Base.Revolver", 5, 1, 1 }, { "Base.Shotgun", 3, 1, 1 },
        { "Base.HuntingRifle", 2, 1, 1 }, { "Base.AssaultRifle", 1, 1, 1 }, { "Base.Machete", 5, 1, 1 },
        { "Base.HandAxe", 5, 1, 1 }, { "Base.Axe", 3, 1, 1 }, { "Base.Katana", 1, 1, 1 },
    },
}

-- --------------------------------------------------------------- the role

-- Only used when a bandit is hired without an outfit of its own (never, from
-- here); it gives the role a label in the panels.
if NPCZ.Appearance and NPCZ.Appearance.defineRole then
    NPCZ.Appearance.defineRole(E.ROLE, {
        label = "Bandido",
        outfits = { "Bandit", "Thug", "Raider", "Redneck" },
    })
end

-- ------------------------------------------------------------------ lines

-- Shared: the server picks the key and index, every client shows the words.
NPCZ.Lines.define("ev_spot", {
    "Ei! Voce ai! Parado!", "Olha so, carne fresca.", "Achou o lugar errado, parceiro.",
    "Pega ele!", "Ninguem sai daqui vivo.", "Larga tudo e corre... brincadeira.",
    "Temos visita, pessoal!", "Esse ai tem cara de quem tem mochila cheia.",
    "Cerca ele, pessoal!", "Passa a mochila que ninguem se machuca!",
    "Mais um heroi. Adoro herois.", "Voce escolheu o caminho errado hoje.",
    "Olha o que o vento trouxe.", "Atira primeiro, pergunta depois!",
}, "angry")

-- The leader, when the fight starts: the boss talks like one.
NPCZ.Lines.define("ev_boss_spot", {
    "Voces entraram no territorio errado.", "Ninguem toca na minha mochila!",
    "Acabem com eles! Eu cuido do resto.", "Hoje alguem vira comida de zumbi.",
    "Achou que ia ser facil? Vem!", "Eu tenho bala pra todo mundo aqui.",
    "Quem manda aqui sou eu!", "Ninguem rouba o que e meu.",
    "Pessoal, mostrem pra eles como a gente trabalha!",
}, "angry")

NPCZ.Lines.define("ev_warn", {
    "Some daqui antes que eu mude de ideia.", "Ta olhando o que?", "Esse territorio e nosso.",
    "Da meia volta.", "Ultimo aviso, forasteiro.", "Aqui nao tem nada pra voce.",
    "Continua andando, se sabe o que e bom.",
}, "warn")

NPCZ.Lines.define("ev_leader_down", {
    "O chefe caiu!", "Mataram o chefe! Acaba com eles!", "Vinga o chefe!",
    "Nao! O chefe nao!", "Agora e pessoal!",
}, "angry")
