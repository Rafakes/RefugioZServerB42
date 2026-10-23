if REFZ_WB_BLOCK_LOADED then return end
REFZ_WB_BLOCK_LOADED = true

-- Blocks Willowbrook Bastion! mod loot, driven by two sandbox options:
--   REFZWillowbrook.BlockWeaponSpawn : only the special weapons
--   REFZWillowbrook.BlockAllModLoot  : every mod item + every special room
-- Spawn paths covered:
--   1. SuburbsDistributions room tables (map rooms, container-loot pool and
--      the guaranteed room top-up, which reads these tables)
--   2. OnFillContainer (any container the game fills with a blocked item)
--   3. OnZombieDead (zombie drops, easter-egg drops, worn mod gear)
--   4. Zombie outfit sets: base mod options forced to 0

local WEAPONS = {
	["Ashbringer"] = true,
	["Maiduo`s Spear"] = true,
	["Epoxy Fiberglass Stick"] = true,
	["Hanjian"] = true,
	["WB_SaltyFish"] = true,
	["WB_LaserGun"] = true,
	["WB_ChickenGun"] = true,
	["Jingubang"] = true,
	["Jiuchidingpa"] = true,
	["Xiangmozhang"] = true,
	["Jiasha"] = true,
}

-- everything else the mod defines (matched by item type, any module)
local OTHER_MOD_ITEMS = {
	["Tangdao"] = true, ["Liuyedao"] = true, ["Miaodao"] = true,
	["Daxialongque"] = true, ["HanHuanshoudao"] = true, ["Yuchangjian"] = true,
	["Taishanbaohuan"] = true, ["Modao"] = true, ["Zhanmadao"] = true,
	["Zilongchangqiang"] = true, ["Mashuo"] = true,
	["NP4292G"] = true, ["QBZ192"] = true, ["West2Asnape Rifle"] = true,
	["Type 97-1 Pump Shotgun"] = true,
	["WB_Scope8x"] = true, ["WB_Suppressor92"] = true, ["WB_Suppressor192"] = true,
	["WB_SuppressorShotgun"] = true, ["WB_SuppressorCloth"] = true,
	["cqnmBackpack"] = true, ["CqnmBackpack"] = true,
}
local GEAR_PREFIXES = { "WB_Backpack", "WB_Boots21", "WB_Helmet15", "WB_LegBag",
	"WB_TacticalCap", "WB_Vest21" }

local function optionValue(name)
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("REFZWillowbrook." .. name)
	if opt then return opt:getValue() end
	return false
end

local function sandboxReady()
	local so = getSandboxOptions()
	return so ~= nil and so:getOptionByName("REFZWillowbrook.BlockWeaponSpawn") ~= nil
		and so:getOptionByName("REFZWillowbrook.BlockAllModLoot") ~= nil
end

local function blockAll() return optionValue("BlockAllModLoot") end
local function blockAny() return optionValue("BlockWeaponSpawn") or optionValue("BlockAllModLoot") end

-- name may be "Type" or "Module.Type"
local function isBlockedName(name)
	if type(name) ~= "string" then return false end
	local module, short = string.match(name, "^([^.]+)%.(.+)$")
	if not short then short = name end
	if WEAPONS[short] then return true end
	if not blockAll() then return false end
	if module == "HM" or OTHER_MOD_ITEMS[short] then return true end
	for i = 1, #GEAR_PREFIXES do
		if string.sub(short, 1, #GEAR_PREFIXES[i]) == GEAR_PREFIXES[i] then return true end
	end
	return false
end

-- ===== 1. distribution tables =====
local function stripItems(items)
	local out = {}
	for i = 1, #items, 2 do
		if not isBlockedName(items[i]) then
			out[#out + 1] = items[i]
			out[#out + 1] = items[i + 1]
		end
	end
	return out
end

local function stripDistributions()
	if not SuburbsDistributions then return end
	local rooms = WB_LIUXI_ROOMS
	if not rooms then return end
	local all = blockAll()
	for key, _ in pairs(rooms) do
		local dist = SuburbsDistributions[key]
		if dist then
			for _, room in pairs(dist) do
				if type(room) == "table" and room.items then
					room.items = all and {} or stripItems(room.items)
				end
			end
		end
	end
end

-- base mod reads these every time a zombie spawns/dies, so forcing them to
-- 0 stops the mod gear sets and the weapon drops at the source
local function zeroBaseOptions()
	if not blockAll() then return end
	local so = getSandboxOptions()
	if not so then return end
	for _, name in ipairs({ "VestDropChance", "UniformDropChance", "ZombieDropChance" }) do
		pcall(function()
			local opt = so:getOptionByName("WillowbrookEffects." .. name)
			if opt then opt:setValue(0) end
		end)
	end
end

local runs = 0
local function apply()
	if not sandboxReady() or not blockAny() then return end
	stripDistributions()
	zeroBaseOptions()
	runs = runs + 1
end

Events.OnInitGlobalModData.Add(apply)
Events.OnGameStart.Add(apply)
if Events.OnServerStarted then Events.OnServerStarted.Add(apply) end
-- the base mod injects its container-loot pool on a retry timer, so keep
-- stripping for a while after start
Events.EveryOneMinute.Add(function()
	if runs < 12 then apply() end
end)

-- ===== 2/3. remove blocked items from freshly filled containers / corpses =====
local function purge(container)
	if not container then return end
	local items = container:getItems()
	if not items then return end
	local hits = {}
	for i = 0, items:size() - 1 do
		local it = items:get(i)
		if it and isBlockedName(it:getFullType()) then
			hits[#hits + 1] = it
		end
	end
	for i = 1, #hits do
		pcall(function() container:Remove(hits[i]) end)
	end
end

if Events.OnFillContainer then
	Events.OnFillContainer.Add(function(roomName, containerType, container)
		if not blockAny() then return end
		pcall(purge, container)
	end)
end

Events.OnZombieDead.Add(function(zombie)
	if not zombie or not blockAny() then return end
	pcall(function() purge(zombie:getInventory()) end)
end)

print("[REFZ_WillowbrookDurability] spawn blocker loaded.")
