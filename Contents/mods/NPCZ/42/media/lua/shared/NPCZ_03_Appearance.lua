-- NPCZ: what an NPC looks like and what it is called.
--
-- Outfit names are vanilla ones, read out of media/clothing/clothing.xml of
-- the installed game; hair models come from media/hairStyles/hairStyles.xml.
-- Nothing here invents a name: an outfit the engine does not know gives a
-- body in underwear, and a hair model it does not know gives a bald head.
--
-- A role is a preset: the outfits it may wear plus a label. Other mods add
-- their own with NPCZ.Appearance.defineRole.

NPCZ = NPCZ or {}
NPCZ.Appearance = NPCZ.Appearance or {}

local A = NPCZ.Appearance

-- Hair that reads as kempt. Long unwashed styles are left out on purpose:
-- these are people holding a post, not survivors found in a ditch.
local HAIR_MALE = {
    "Short", "CrewCut", "CentreParting", "FlatTop", "GreasedBack",
    "Recede", "Messy", "Picard", "Bald", "Cornrows",
}

local HAIR_FEMALE = {
    "Bob", "Bun", "PonyTail", "Back", "Kate", "ShortCurly",
    "CentreParting", "Rachel", "Braids", "Cornrows",
}

A.roles = {
    -- The default: a posted guard in military kit, which is what a
    -- fortified outpost puts on its gate.
    guard = {
        label = "Guarda",
        outfits = {
            "ArmyCamoGreen", "ArmyCamoDesert", "ArmyServiceUniform",
            "ArmyInstructor", "PrivateMilitia",
        },
    },
    -- Same kit, different job title. Kept separate so a server can dress
    -- shopkeepers down later without touching the guards.
    trader = {
        label = "Comerciante",
        outfits = {
            "ArmyCamoGreen", "ArmyCamoDesert", "ArmyServiceUniform",
            "PrivateMilitia", "Ranger",
        },
    },
    medic = {
        label = "Medico",
        outfits = { "Doctor", "Nurse", "AmbulanceDriver" },
    },
    mechanic = {
        label = "Mecanico",
        outfits = { "Mechanic", "ConstructionWorker", "Foreman" },
        -- all three exist only for men
        femaleOutfits = { "AirportWorkerTarmac", "Trucker" },
    },
    farmer = {
        label = "Agricultor",
        outfits = { "Farmer", "Fisherman", "Hunter" },
    },
    ranger = {
        label = "Batedor",
        outfits = { "Ranger", "Hunter", "Camper" },
    },
    -- The counter clerk: work clothes. The first three exist only for men;
    -- a woman gets the two that exist for both (A.outfitFor).
    clerk = {
        label = "Atendente",
        outfits = { "ConstructionWorker", "Foreman", "MetalWorker", "AirportWorkerTarmac", "Trucker" },
    },
}

-- The engine dresses a body only in an outfit its sex has: clothing.xml keeps
-- one list for men and one for women, and a woman spawned in a men-only
-- outfit (Mechanic, Foreman, Hunter...) is not dressed in it. Read from the
-- engine once per sex; nil when it cannot say (then every outfit fits).
local outfitSets = {}

local function outfitSet(female)
    local key = female and "f" or "m"
    if outfitSets[key] ~= nil then return outfitSets[key] or nil end
    outfitSets[key] = false
    if getAllOutfits == nil then return nil end
    local ok, list = pcall(getAllOutfits, female == true)
    if not ok or list == nil then return nil end
    local size = NPCZ.invoke(list, "size")
    if type(size) ~= "number" or size <= 0 then return nil end
    local set = {}
    for index = 0, size - 1 do
        local name = NPCZ.invoke(list, "get", index)
        if name then set[tostring(name)] = true end
    end
    outfitSets[key] = set
    return set
end

function A.fits(outfit, female)
    local set = outfitSet(female)
    return set == nil or set[tostring(outfit or "")] == true
end

-- What someone of this sex in this role wears: one of the role's outfits
-- their sex has, else one of the role's femaleOutfits / maleOutfits, else a
-- plain everyday one.
local FALLBACK_OUTFITS = { "Generic01", "Generic02", "Generic03", "Generic04", "Generic05" }

function A.outfitFor(role, female)
    local lists = { role.outfits, female and role.femaleOutfits or role.maleOutfits, FALLBACK_OUTFITS }
    for _, list in ipairs(lists) do
        if type(list) == "table" then
            local choices = {}
            for _, outfit in ipairs(list) do
                if A.fits(outfit, female) then choices[#choices + 1] = outfit end
            end
            if #choices > 0 then return NPCZ.pick(choices) end
        end
    end
    return NPCZ.pick(role.outfits) or "Generic01"
end

function A.defineRole(id, preset)
    if type(id) ~= "string" or type(preset) ~= "table" then return false end
    if type(preset.outfits) ~= "table" or #preset.outfits == 0 then return false end
    A.roles[id] = {
        label = NPCZ.trim(preset.label, 40),
        outfits = preset.outfits,
        femaleOutfits = type(preset.femaleOutfits) == "table" and preset.femaleOutfits or nil,
        maleOutfits = type(preset.maleOutfits) == "table" and preset.maleOutfits or nil,
    }
    return true
end

function A.role(id)
    return A.roles[tostring(id or "")] or A.roles.guard
end

-- Invented on purpose: names that sound like people without being the
-- common real ones (no "Pedro Souza" who is somebody's neighbour). First
-- names pronounceable in Portuguese and English; surnames mostly compound,
-- the backwoods Kentucky way, and a few made-up Latin ones. ASCII only: they
-- are drawn over heads with the game's fonts. Thousands of combinations per
-- gender, and a hire re-rolls a name a living NPC already has
-- (NPCZ_11_Registry).
local FIRST_MALE = {
    "Aldren", "Arvel", "Bardo", "Brammel", "Brannoc", "Caiven", "Cassario", "Corvin",
    "Dairon", "Dasten", "Davor", "Eldan", "Emrick", "Evandrel", "Faron", "Fenric",
    "Gavrel", "Garrik", "Halden", "Haskel", "Ivarn", "Ivalo", "Jarel", "Joren",
    "Kaelen", "Kastor", "Lorcan", "Lucaren", "Malvo", "Mavren", "Nabor", "Norrin",
    "Odran", "Orrik", "Perrin", "Petrovan", "Quillon", "Radek", "Ravel", "Rurik",
    "Soren", "Sandrel", "Tobren", "Tavin", "Ulric", "Urso", "Varric", "Vasko",
    "Wendel", "Wystan", "Yorin", "Yano", "Zarek", "Zorvan", "Aurelo", "Brennar",
    "Cirelo", "Doran", "Estevo", "Floriel",
}

local FIRST_FEMALE = {
    "Aveline", "Anweth", "Briella", "Brisael", "Caelia", "Celyn", "Darya", "Delphie",
    "Elowen", "Eiriel", "Faelin", "Fenna", "Galena", "Greyla", "Heska", "Halia",
    "Isovel", "Ilsa", "Jessamy", "Jorie", "Kaela", "Kerys", "Lirael", "Lune",
    "Maelis", "Mirren", "Nerisa", "Nyla", "Oriel", "Orlaine", "Perlane", "Pria",
    "Quenna", "Quilla", "Rhosyn", "Ravena", "Saphra", "Sela", "Tamsira", "Tovarra",
    "Ullane", "Undine", "Veyra", "Vesmira", "Wrenna", "Wyla", "Xara", "Yselle",
    "Zaria", "Zinnia", "Albrina", "Beraldina", "Cleovira", "Dalvina", "Estrelva",
    "Filomara", "Gildora", "Iolenna", "Lucivar", "Marzela",
}

local SURNAME = {
    "Ashgrove", "Blackmere", "Coldwater", "Duskfield", "Emberly", "Fallowby",
    "Greyhollow", "Hollowell", "Ironwood", "Kettleby", "Larkspur", "Marrowfield",
    "Nettlefield", "Oakhart", "Pellbrook", "Quarrell", "Ravensworth", "Stonebridge",
    "Thornwell", "Underhill", "Wickmoor", "Yarrowby", "Ambercroft", "Briarwood",
    "Cinderhill", "Deepwell", "Elderbrook", "Flintlock", "Gallowmere", "Hawkridge",
    "Ivywater", "Junipermoor", "Knotwood", "Longhollow", "Millbrand", "Northmallow",
    "Owlsbury", "Pinecrest", "Quillfeather", "Rustwater", "Saltmarsh", "Tallowby",
    "Umberfield", "Vexley", "Whitbarrow", "Yellowthorn", "Ashcombe", "Barrowdale",
    "Crowhurst", "Dunhallow", "Fernwick", "Glasswell", "Hearthstone", "Kilnworth",
    "Lockridge", "Mossgrove", "Nightbarrow", "Oxenbridge", "Pollwick", "Redmallow",
    "Silverbrook", "Tinderfield", "Wolfhill", "Brackenridge", "Coalbrook", "Dimbrook",
    "Castelvar", "Montavo", "Ferrasco", "Belmira", "Valdrino", "Corvasco",
    "Brandella", "Sarvento", "Tavorra", "Quintaro", "Lobardo", "Vessoni",
    "Marandola", "Pernetti", "Ruvaldo", "Estrova", "Galvoro", "Montesso",
}

-- A name a player typed, made safe to keep and to draw over a head: the
-- accented letters of Portuguese become plain ones (the game's fonts draw
-- ASCII), anything else that is not printable ASCII goes, runs of spaces
-- become one. "" when fewer than two letters are left.
A.NAME_MAX = 30

local PLAIN = {}
for from, to in pairs({
    a = "89", A = "929394959697",
    e = "", E = "",
    i = "89", I = "",
    o = "¢£¤¥¦", O = "",
    u = "9¨©ª", U = "89",
    c = "", C = "99", n = "¡", N = "9",
}) do
    for index = 1, #to do PLAIN[string.byte(to, index)] = from end
end

function A.cleanName(text)
    text = tostring(text or "")
    local out = {}
    local letters = 0
    for index = 1, math.min(#text, 120) do
        local code = string.byte(text, index)
        local char = nil
        if code and code >= 32 and code <= 126 then
            char = string.char(code)
        elseif code and PLAIN[code] then
            char = PLAIN[code]
        elseif code == 9 then
            char = " "
        end
        if char then
            if char ~= " " or (#out > 0 and out[#out] ~= " ") then
                out[#out + 1] = char
                if string.find(char, "%a") then letters = letters + 1 end
            end
        end
    end
    local name = NPCZ.trim(table.concat(out), A.NAME_MAX)
    if letters < 2 then return "" end
    return name
end

function A.randomName(female)
    local first = female and NPCZ.pick(FIRST_FEMALE) or NPCZ.pick(FIRST_MALE)
    return tostring(first) .. " " .. tostring(NPCZ.pick(SURNAME))
end

function A.randomHair(female)
    if female then return NPCZ.pick(HAIR_FEMALE) end
    return NPCZ.pick(HAIR_MALE)
end

-- Roll a whole appearance. `spec` may pin any field (an outpost that wants
-- a specific outfit, an admin who typed a name); whatever it leaves out is
-- rolled here, once, and then lives on the record forever.
function A.roll(spec)
    spec = spec or {}
    local role = A.role(spec.role)

    local female = spec.female
    local outfit = NPCZ.trim(spec.outfit, 40)
    if female == nil then
        female = NPCZ.rand(2) == 0
        -- A pinned outfit only one sex has decides the sex.
        if outfit ~= "" and not A.fits(outfit, female) and A.fits(outfit, not female) then
            female = not female
        end
    end
    female = female == true
    -- No outfit pinned, or one the chosen sex does not have: one from the
    -- role that fits.
    if outfit == "" or not A.fits(outfit, female) then outfit = A.outfitFor(role, female) end

    local name = A.cleanName(spec.name)
    if name == "" then name = A.randomName(female) end

    local hair = NPCZ.trim(spec.hair, 40)
    if hair == "" then hair = A.randomHair(female) end

    return {
        name = name,
        female = female == true,
        outfit = outfit,
        hair = hair,
        skin = math.floor(NPCZ.clamp(spec.skin, 1, 3, 1 + NPCZ.rand(3))),
    }
end
