if WB_LOOT_LOADED then return end
WB_LOOT_LOADED = true


-- ==== WB_SAFEEVENT_SHIM ====
-- ★ 第十轮x+：本文件的全部事件回调都改走 safeEvent()，异常只记日志、
--   绝不冒进 Java 栈（详见 shared/WB_SafeEvent.lua 头部说明）。
--   这里自带兜底定义，不依赖 shared 目录的加载顺序。
local safeEvent = (WB and WB.safeEvent) or function(name, fn)
	if type(fn) ~= "function" then return nil end
	local ev = nil
	pcall(function() ev = Events[name] end)
	if ev == nil or ev.Add == nil then return nil end
	local w = function(...)
		pcall(fn, ...)
	end
	pcall(function() ev.Add(w) end)
	return w
end
-- ==== /WB_SAFEEVENT_SHIM ====

local DEBUG = false

local function sb(name, fallback)
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects." .. name)
	if opt then return opt:getValue() end
	return fallback
end

local function sbReady(name)
	local so = getSandboxOptions()
	return (so and so:getOptionByName("WillowbrookEffects." .. name)) ~= nil
end

-- 柳溪镇实际范围: 出生点 8776-9474 / 9707-10080, 留余量
local LX_MIN, LX_MAX = 8650, 9600
local LY_MIN, LY_MAX = 9580, 10200

local function inLiuXi(x, y)
	return x >= LX_MIN and x <= LX_MAX and y >= LY_MIN and y <= LY_MAX
end

local MELEE_POOL = {
	"Ashbringer", 0.5,
	"Maiduo`s Spear", 0.5,
	"Epoxy Fiberglass Stick", 0.5,
	"Hanjian", 0.5,
}
local GUN_POOL = {
	"NP4292G", 0.5,
	"West2Asnape Rifle", 0.5,
	"Type 97-1 Pump Shotgun", 0.5,
	"QBZ192", 0.5,
}

local function injectPool(room, pool)
	for i = 1, #pool, 2 do
		table.insert(room.items, pool[i])
		table.insert(room.items, pool[i + 1])
	end
end

local function registerLoot()
	if WB_LOOT_POOLS_DONE then return end
	if not (sbReady("EnableContainerLoot") and sbReady("EnableMapSpawns")
		and sbReady("ZombieDropChance") and sbReady("EnableRecipes")
		and sbReady("EnableGunLoot") and sbReady("EasterEggDropChance")) then
		print("[WillowbrookLoot] sandbox not ready yet -> retry on next event")
		return
	end
	WB_LOOT_POOLS_DONE = true
	local gunLoot = sb("EnableGunLoot", false)
	print("[WillowbrookLoot] sandbox read: EnableContainerLoot=" .. tostring(sb("EnableContainerLoot", false))
		.. ", EnableMapSpawns=" .. tostring(sb("EnableMapSpawns", true))
		.. ", ZombieDropChance=" .. tostring(sb("ZombieDropChance", 0.001))
		.. ", EasterEggDropChance=" .. tostring(sb("EasterEggDropChance", 0.2))
		.. ", EnableRecipes=" .. tostring(sb("EnableRecipes", true))
		.. ", EnableGunLoot=" .. tostring(gunLoot))
	if not sb("EnableContainerLoot", false) then return end
	local rooms = WB_LIUXI_ROOMS
	if not rooms then
		print("[WillowbrookLoot] WARNING: WB_LIUXI_ROOMS not found (Distributions.lua not loaded?)")
		return
	end
	local injected = 0
	for key, _ in pairs(rooms) do
		local dist = SuburbsDistributions[key]
		if dist then
			for _, room in pairs(dist) do
				if type(room) == "table" and room.items then
					injectPool(room, MELEE_POOL)
					if gunLoot then injectPool(room, GUN_POOL) end
					injected = injected + 1
				end
			end
		end
	end
	if DEBUG then print("[WillowbrookLoot] world-pool injected into " .. injected .. " containers") end
end

Events.OnInitGlobalModData.Add(safeEvent("OnInitGlobalModData", registerLoot))
Events.OnGameStart.Add(safeEvent("OnGameStart", registerLoot))
-- dedicated servers never fire OnGameStart: retry there, and keep retrying
-- on a timer until the sandbox options are actually readable, otherwise the
-- loot tables never get injected and MP containers roll without the weapons
if Events.OnServerStarted then
	Events.OnServerStarted.Add(safeEvent("OnServerStarted", registerLoot))
end
safeEvent("EveryOneMinute", function()
	if not WB_LOOT_POOLS_DONE then
		registerLoot()
	end
end)

local ZOMBIE_DROP_CHANCE = 0.001

local MELEE_WEAPONS = {
	{ item = "Base.Ashbringer",             weight = 6 },
	{ item = "Base.Maiduo`s Spear",         weight = 4 },
	{ item = "Base.Epoxy Fiberglass Stick", weight = 6 },
	{ item = "Base.Hanjian",                weight = 3 },
}
local GUNS = {
	{ item = "Base.NP4292G",           weight = 3 },
	{ item = "Base.West2Asnape Rifle", weight = 3 },
	{ item = "Base.Type 97-1 Pump Shotgun",             weight = 2 },
	{ item = "Base.QBZ192",            weight = 2 },
}
local function isArmyZombie(zombie)
	local outfit = zombie:getOutfitName()
	if not outfit then return false end
	local low = string.lower(outfit)
	return string.find(low, "army", 1, true) ~= nil
		or string.find(low, "milit", 1, true) ~= nil
end

local function rollWeighted(list)
	local total = 0
	for _, d in ipairs(list) do total = total + d.weight end
	local roll = ZombRand(total)
	for _, d in ipairs(list) do
		roll = roll - d.weight
		if roll < 0 then return d.item end
	end
	return list[1].item
end

local EASTER_EGGS = {
	{ item = "Base.WB_LaserGun",   weight = 1 },
	{ item = "Base.WB_ChickenGun", weight = 1 },
	{ item = "Base.WB_SaltyFish",  weight = 1 },
	-- 西游记四件 (2026-10-10 补): 此前只在 scripts/WB_Xiyou.txt 里定义过,
	-- 未写进任何掉落表, 游戏内无自然获得途径。并入彩蛋池后与他人共用
	-- 同一个 1/500 判定 (仅在柳溪镇范围内僵尸死亡时触发)。
	-- 掉率手感旋钮 = weight; 想让某件更常见就把它调大。
	{ item = "Base.Jingubang",     weight = 1 },
	{ item = "Base.Jiuchidingpa",  weight = 1 },
	{ item = "Base.Xiangmozhang",  weight = 1 },
	{ item = "Base.Jiasha",        weight = 1 },
}

local function OnZombieDead(zombie)
	if not zombie or not zombie:getInventory() then return end
	if not inLiuXi(zombie:getX(), zombie:getY()) then return end
	-- ★ 2026-10-16：彩蛋武器掉落并入沙盒（EasterEggDropChance，百分比）。
	--   旧版写死 ZombRand(500)==0 = 1/500 = 0.2%；新公式
	--   ZombRand(1000000) < chance*10000 在 chance=0.2 时完全等价（2000/1000000），
	--   chance=0 则完全关闭。与 ZombieDropChance 用同一套换算，行为可预期。
	local eggChance = tonumber(sb("EasterEggDropChance", 0.2)) or 0.2
	if eggChance > 0 and ZombRand(1000000) < eggChance * 10000 then
		local egg = rollWeighted(EASTER_EGGS)
		zombie:getInventory():AddItem(egg)
		if DEBUG then print("[WillowbrookLoot] easter egg drop: " .. egg) end
	end
	if ZombRand(1000000) < sb("ZombieDropChance", ZOMBIE_DROP_CHANCE) * 10000 then
		local gunsOn = sb("EnableGunLoot", false)
		local item = rollWeighted((gunsOn and isArmyZombie(zombie)) and GUNS or MELEE_WEAPONS)
		zombie:getInventory():AddItem(item)
		if DEBUG then print("[WillowbrookLoot] zombie drop: " .. item) end
	end
end

Events.OnZombieDead.Add(safeEvent("OnZombieDead", OnZombieDead))

local WB_RECIPES = {
	"Tangdao", "Liuyedao", "Miaodao", "HanHuanshoudao", "Taishanbaohuan",
	"Yuchangjian", "Modao", "Zilongchangqiang", "Mashuo", "Daxialongque",
}

-- the craft UI decides "learned" via knownRecipes.contains(recipe.getName())
-- (IsoGameCharacter.isRecipeKnown(CraftRecipe, true)) - NOT the script full
-- type. Learn every plausible key so the recipe registers no matter which
-- form this build uses.
local function craftRecipeIds(name)
	local ids = {}
	local sm = getScriptManager()
	local cr = sm:getCraftRecipe("Base." .. name) or sm:getCraftRecipe(name)
	if cr then
		local ok, n = pcall(function() return cr:getName() end)
		if ok and type(n) == "string" and n ~= "" then
			table.insert(ids, n)
		end
		local ok2, mr = pcall(function() return cr:getMetaRecipe() end)
		if ok2 and type(mr) == "string" and mr ~= "" then
			table.insert(ids, mr)
		end
	end
	table.insert(ids, "Base." .. name)
	table.insert(ids, name)
	return ids
end

local function applyRecipes(player)
	if not player then return end
	local known = player:getKnownRecipes()
	if not known then return end
	local on = sb("EnableRecipes", true)
	for i = 1, #WB_RECIPES do
		local ids = craftRecipeIds(WB_RECIPES[i])
		for j = 1, #ids do
			local rid = ids[j]
			if on then
				if not player:isRecipeKnown(rid) then
					player:learnRecipe(rid)
					if DEBUG then print("[WillowbrookLoot] recipe learned: " .. rid) end
				end
			else
				local ok, had = pcall(function() return player:isRecipeKnown(rid) end)
				if ok and had then
					local ok2 = pcall(function() known:remove(rid) end)
					if not ok2 then print("[WillowbrookLoot] knownRecipes remove failed: " .. rid) end
				end
			end
		end
	end
end

local function OnCreatePlayer(index, player)
	applyRecipes(player)
	if DEBUG then print("[WillowbrookLoot] recipes applied to player " .. tostring(index)) end
end

Events.OnCreatePlayer.Add(safeEvent("OnCreatePlayer", OnCreatePlayer))
safeEvent("OnGameStart", function()
	applyRecipes(getSpecificPlayer(0))
end)

print("[WillowbrookLoot] loaded (LiuXi-only world loot + zombie death drops + sandbox recipes).")
