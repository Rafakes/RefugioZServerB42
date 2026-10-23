if WB_LOOTBEAM_LOADED then return end
WB_LOOTBEAM_LOADED = true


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

-- WB_LootBeam(服务端): 光柱系统已移除, 只保留两件事:
--   1) 僵尸死亡时, 尸体身上的 MOD 武器直接甩到地面;
--   2) 清理存档里可能残留的旧光柱物品(金/红两种)。
-- 掉落音效由客户端 media/lua/client/WB_LootBeam_Client.lua 负责。

local WEAPONS = {
	["Base.Tangdao"] = true, ["Base.Liuyedao"] = true, ["Base.Miaodao"] = true,
	["Base.Daxialongque"] = true, ["Base.HanHuanshoudao"] = true,
	["Base.Yuchangjian"] = true, ["Base.Taishanbaohuan"] = true,
	["Base.Modao"] = true, ["Base.Zhanmadao"] = true, ["Base.WB_SaltyFish"] = true,
	["Base.Zilongchangqiang"] = true, ["Base.Mashuo"] = true,
	["Base.WB_Suppressor92"] = true, ["Base.WB_Suppressor192"] = true,
	["Base.WB_SuppressorShotgun"] = true, ["Base.WB_SuppressorCloth"] = true,
	["Base.WB_Scope8x"] = true, ["Base.WB_LaserGun"] = true,
	["Base.WB_ChickenGun"] = true, ["Base.West2Asnape Rifle"] = true,
	["Base.Type 97-1 Pump Shotgun"] = true, ["Base.NP4292G"] = true,
	["Base.QBZ192"] = true,
	["Base.Ashbringer"] = true, ["Base.Maiduo`s Spear"] = true,
	["Base.Epoxy Fiberglass Stick"] = true, ["Base.Hanjian"] = true,
	["Base.Jingubang"] = true, ["Base.Jiuchidingpa"] = true,
	["Base.Xiangmozhang"] = true, ["Base.Jiasha"] = true,
}

local BEAM_GOLD = "Base.WB_LootBeam"     -- 旧光柱(已移除物品定义, 仅用于清残留)
local BEAM_RED  = "Base.WB_LootBeamRed"
local SCAN_RADIUS = 6
local SCAN_TICKS  = 120   -- ~2s @60fps

local function isBeamType(ft)
	return ft == BEAM_GOLD or ft == BEAM_RED
end

local function removeWorldItem(item)
	if item == nil then return end
	pcall(function()
		local wi = item:getWorldItem()
		if wi ~= nil and wi:getSquare() ~= nil then
			wi:getSquare():transmitRemoveItemFromSquare(wi)
			return
		end
		local cont = item:getContainer()
		if cont ~= nil then cont:Remove(item) end
	end)
end

-- 僵尸死亡: 尸体上的 MOD 武器直接甩到地面。
-- 注意: WillowbrookLoot.lua 也有 OnZombieDead(往尸体塞武器), 文件加载顺序
-- 无法保证谁先跑, 所以这里只排队, 下一帧再搬: 保证对方的武器已经进尸体背包。
-- 搬运顺序: 先放地上, 确认 getWorldItem() 成功后再从尸体移除, 任何一步失败
-- 都保留原物品, 绝不在搬运中丢武器。
local g_pendingZombies = {}

local function moveWeaponToGround(cont, sq, it)
	local fx = ZombRand(20, 80) / 100
	local fy = ZombRand(20, 80) / 100
	-- 只用品重载(已在 B42 验证); 4参字符串重载已移除, 调用会刷错误
	local attempts = {
		function() sq:AddWorldInventoryItem(it, fx, fy, 0) end,
		function() sq:AddWorldInventoryItem(it, fx, fy, 0, false) end,
	}
	for _, fn in ipairs(attempts) do
		local ok = pcall(fn)
		if ok and it:getWorldItem() ~= nil then
			pcall(function() cont:Remove(it) end)
			print("[WB_LootBeam] zombie dropped weapon: " .. it:getFullType())
			return true
		end
	end
	print("[WB_LootBeam] zombie drop FAILED (item kept in corpse): " .. it:getFullType())
	return false
end

local function processDeadZombies()
	if #g_pendingZombies == 0 then return end
	local list = g_pendingZombies
	g_pendingZombies = {}
	for _, zombie in ipairs(list) do
		pcall(function()
			local cont = zombie:getInventory()
			local sq = zombie:getCurrentSquare()
			if cont == nil or sq == nil then return end
			local items = cont:getItems()
			for i = items:size() - 1, 0, -1 do
				local it = items:get(i)
				if it ~= nil and WEAPONS[it:getFullType()] then
					moveWeaponToGround(cont, sq, it)
				end
			end
		end)
	end
end

local function onZombieDead(zombie)
	g_pendingZombies[#g_pendingZombies + 1] = zombie
end

-- 清理玩家附近(含背包)残留的旧光柱物品
local function purgeBeamsAround(player)
	pcall(function()
		local cell = getWorld():getCell()
		if cell == nil then return end
		local cx = math.floor(player:getX())
		local cy = math.floor(player:getY())
		local cz = math.floor(player:getZ())
		for dx = -SCAN_RADIUS, SCAN_RADIUS do
			for dy = -SCAN_RADIUS, SCAN_RADIUS do
				local sq = cell:getGridSquare(cx + dx, cy + dy, cz)
				if sq ~= nil then
					local objs = sq:getWorldObjects()
					for i = objs:size() - 1, 0, -1 do
						if i < objs:size() then
							local o = objs:get(i)
							if o ~= nil then
								local okIt, it = pcall(function() return o:getItem() end)
								if okIt and it ~= nil and isBeamType(it:getFullType()) then
									removeWorldItem(it)
								end
							end
						end
					end
				end
			end
		end
		-- 背包兜底
		local items = player:getInventory():getItems()
		for j = items:size() - 1, 0, -1 do
			local it = items:get(j)
			if it ~= nil and isBeamType(it:getFullType()) then
				player:getInventory():Remove(it)
			end
		end
	end)
end

local g_accum = 0
local function onBeamTick()
	-- 1) 搬运上一帧死亡的僵尸身上的 MOD 武器到地面
	processDeadZombies()

	-- 2) 定期清理残留旧光柱
	g_accum = g_accum + 1
	if g_accum < SCAN_TICKS then return end
	g_accum = 0
	local pl = getOnlinePlayers()
	if pl ~= nil then
		for i = 0, pl:size() - 1 do
			local p = pl:get(i)
			if p ~= nil then purgeBeamsAround(p) end
		end
	end
	local sp = getSpecificPlayer(0)
	if sp ~= nil then purgeBeamsAround(sp) end
end

Events.OnTick.Add(safeEvent("OnTick", onBeamTick))
Events.OnZombieDead.Add(safeEvent("OnZombieDead", onZombieDead))

print("[WB_LootBeam] loaded (zombie weapon drops + legacy beam cleanup; beams removed).")
