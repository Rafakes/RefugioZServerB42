-- NPCZ Characters: the jewels a character may buy.
--
-- The staff turn "buys jewels" on in the editor ("Joias" tab): the player sells
-- every loose jewel in one go, at one price for the ones with a diamond and
-- another for the rest. A price of 0 means that group is not bought.
--
--   template.shop.jewels = { on (bool), pay = "money" | "caps" | "zpoints",
--                            diamond = 2, normal = 1 }
--
-- The two lists are the game's own jewellery (42.x item scripts). Left out on
-- purpose: wrist watches, bone / tusk / skull / teeth pieces, dog tags,
-- friendship bracelets, the locket and the ties. Shared: the server pays by
-- these lists and the editor counts them.

NPCZ = NPCZ or {}
NPCZ.Chars = NPCZ.Chars or {}

local Ch = NPCZ.Chars

Ch.JEWEL_PAY = { "money", "caps", "zpoints" }
Ch.JEWEL_PRICE_MAX = 1000
Ch.JEWEL_PRICE_DIAMOND = 2
Ch.JEWEL_PRICE_NORMAL = 1
-- Pieces taken in one sale at most (the pay is made of items, one by one).
Ch.JEWEL_BATCH = 200
-- The id of the shop row (an offer's id never has "@": cleanKey drops it).
Ch.JEWEL_ROW = "@jewels"

local KIND_OF = {}      -- [full type] = "diamond" | "normal"
local COUNT = { diamond = 0, normal = 0 }

local function add(kind, names)
    for name in string.gmatch(names, "%S+") do
        local fullType = "Base." .. name
        if KIND_OF[fullType] == nil then
            KIND_OF[fullType] = kind
            COUNT[kind] = COUNT[kind] + 1
        end
    end
end

-- With a diamond (and the loose diamond).
add("diamond", [[
    Diamond
    BellyButton_DangleSilverDiamond BellyButton_RingGoldDiamond BellyButton_RingSilverDiamond
    BellyButton_StudGoldDiamond BellyButton_StudSilverDiamond
    Earring_Dangly_Diamond
    Necklace_Choker_Diamond Necklace_GoldDiamond Necklace_SilverDiamond
    NecklaceLong_GoldDiamond NecklaceLong_SilverDiamond
    Ring_Left_MiddleFinger_GoldDiamond Ring_Left_MiddleFinger_SilverDiamond
    Ring_Left_RingFinger_GoldDiamond Ring_Left_RingFinger_SilverDiamond
    Ring_Right_MiddleFinger_GoldDiamond Ring_Right_MiddleFinger_SilverDiamond
    Ring_Right_RingFinger_GoldDiamond Ring_Right_RingFinger_SilverDiamond
]])

-- The other loose stones.
add("normal", [[ Amethyst Emerald Ruby Sapphire ]])

-- Belly button.
add("normal", [[
    BellyButton_DangleGold BellyButton_DangleGoldRuby BellyButton_DangleSilver
    BellyButton_RingGold BellyButton_RingGoldRuby BellyButton_RingSilver BellyButton_RingSilverAmethyst
    BellyButton_RingSilverRuby BellyButton_StudGold BellyButton_StudSilver
]])

-- Earrings.
add("normal", [[
    Earring_Dangly_Emerald Earring_Dangly_Pearl Earring_Dangly_Ruby Earring_Dangly_Sapphire
    Earring_LoopLrg_Gold Earring_LoopLrg_Silver Earring_LoopMed_Gold Earring_LoopMed_Silver
    Earring_LoopSmall_Gold_Both Earring_LoopSmall_Silver_Both
    Earring_LoopSmall_Gold_Top Earring_LoopSmall_Silver_Top
    Earring_Pearl Earring_Stone_Emerald Earring_Stone_Ruby Earring_Stone_Sapphire
    Earring_Stud_Gold Earring_Stud_Silver
]])

-- Necklaces, long chains and chokers.
add("normal", [[
    Necklace_Choker Necklace_Choker_Amber Necklace_Choker_Sapphire
    Necklace_Crucifix Necklace_Gold Necklace_GoldRuby Necklace_Pearl Necklace_Silver
    Necklace_SilverCrucifix Necklace_SilverSapphire Necklace_YingYang
    NecklaceLong_Amber NecklaceLong_Gold NecklaceLong_Silver NecklaceLong_SilverEmerald
    NecklaceLong_SilverSapphire
]])

-- Nose.
add("normal", [[ NoseRing_Gold NoseRing_Silver NoseStud_Gold NoseStud_Silver ]])

-- Rings.
add("normal", [[
    Ring_Left_MiddleFinger_Gold Ring_Left_MiddleFinger_GoldRuby Ring_Left_MiddleFinger_Signet
    Ring_Left_MiddleFinger_Silver
    Ring_Left_RingFinger_Gold Ring_Left_RingFinger_GoldRuby Ring_Left_RingFinger_Signet Ring_Left_RingFinger_Silver
    Ring_Right_MiddleFinger_Gold Ring_Right_MiddleFinger_GoldRuby Ring_Right_MiddleFinger_Signet
    Ring_Right_MiddleFinger_Silver
    Ring_Right_RingFinger_Gold Ring_Right_RingFinger_GoldRuby Ring_Right_RingFinger_Signet
    Ring_Right_RingFinger_Silver
]])

-- Bracelets.
add("normal", [[
    Bracelet_BangleLeftGold Bracelet_BangleLeftSilver Bracelet_ChainLeftGold Bracelet_ChainLeftSilver
    Bracelet_BangleRightGold Bracelet_BangleRightSilver Bracelet_ChainRightGold Bracelet_ChainRightSilver
]])

Ch.JEWEL_TYPES = KIND_OF
Ch.JEWEL_COUNT = COUNT

-- "diamond", "normal" or nil (not a jewel).
function Ch.jewelKind(fullType) return KIND_OF[tostring(fullType or "")] end

local PAY_SET = {}
for _, kind in ipairs(Ch.JEWEL_PAY) do PAY_SET[kind] = true end

local function price(value, fallback)
    return math.floor(NPCZ.clamp(value, 0, Ch.JEWEL_PRICE_MAX, fallback))
end

-- The jewel settings as they may be kept (a template with none: off, 2 and 1).
function Ch.cleanJewels(value)
    value = type(value) == "table" and value or {}
    return {
        on = value.on == true,
        pay = PAY_SET[value.pay] and value.pay or "money",
        diamond = price(value.diamond, Ch.JEWEL_PRICE_DIAMOND),
        normal = price(value.normal, Ch.JEWEL_PRICE_NORMAL),
    }
end

-- The character's jewel settings, or nil when they do not buy jewels (switched
-- off, or both prices 0).
function Ch.jewelsOf(def)
    local shop = type(def) == "table" and def.shop or nil
    if type(shop) ~= "table" or type(shop.jewels) ~= "table" then return nil end
    local jewels = Ch.cleanJewels(shop.jewels)
    if not jewels.on or (jewels.diamond <= 0 and jewels.normal <= 0) then return nil end
    return jewels
end
