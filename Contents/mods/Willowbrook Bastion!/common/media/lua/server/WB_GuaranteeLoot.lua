if WB_GUARANTEE_LOADED then return end
WB_GUARANTEE_LOADED = true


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

-- WB_GuaranteeLoot: 特定房间保底刷新。
-- 玩家把物资沙盒调匮乏时, 房间容器 roll 货可能什么都没出。
-- 本脚本: 玩家接近特定房间(WB_LIUXI_ROOMS)时, 检查房间内容器;
--   若房间里找不到该房间的"指定物品"(= SuburbsDistributions 里这个房间
--   第一个容器的第一个物品), 就补 1 个进去, 保证每个特定房间至少刷 1 个。
-- 每房间每存档只补一次(ModData 持久化), 读档/重启不会重复补。
-- 枪支房间若 EnableGunLoot 关闭, Distributions 里物品已被清空,
--   查不到指定物品 -> 自动跳过, 与枪支沙盒开关保持一致。
-- 由 EnableMapSpawns 沙盒总开关门控(默认开)。

local DEBUG = false

local ACTIVATE_DIST = 20   -- 玩家距房间 bbox 多少格内开始检查
local MAX_PER_ROUND = 2    -- 每轮最多补 2 个房间

-- ★★ 2026-10-17 第十轮v：不再用 OnTick。
--   旧版每 tick 遍历 30 个房间做 bbox 距离计算（O(房间数)/帧），
--   而玩家的格坐标只在【跨格】时才可能进入新房间的 ACTIVATE_DIST 范围。
--   现在改成:
--     · 建一张「房间 bbox 外扩 ACTIVATE_DIST」的格子索引 g_grid["x:y"] = {def,...}
--       （只在 scanRooms 发现新房间时补建，房间数有限 ⇒ 一次性成本）
--     · OnPlayerMove 里只在格坐标(x,y)变化时才查索引（O(1) 哈希）
--     · OnGameStart 补一次（读档时玩家已经在房间里，不该等走一步才补）

local DEFAULT_ROOMS = {
	xiaozhangware = true, ketana = true, sls = true, dachui = true,
	anpeiyao = true, miaozhun = true, fangzhi = true, chaye = true,
	lymm = true, hexian = true, Ash = true, Maiduo = true,
	dianxin = true, jyg = true, tangdao = true, qsz = true,
	qbu = true, qbup = true, qbz = true, dianhan = true,
	taoyi = true, ganxian = true, ganxiancangku = true, yanjiu = true,
	yanjiucangku = true, zhadan = true,
	mujujiagong = true, mujujiagong2 = true, mujujiagong3 = true, Niumabao = true,
}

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

-- ===== persisted state =====
local g_state = nil
local function state()
	if g_state then return g_state end
	local ok, t = pcall(function() return ModData.getOrCreate("WB_GuaranteeLoot_v1") end)
	g_state = (ok and t) or {}
	g_state.rooms = g_state.rooms or {}   -- [roomKey] = true 已保底
	return g_state
end

local function roomKey(def)
	return tostring(def:getName()) .. "@" .. def:getX() .. "," .. def:getY()
		.. "," .. def:getZ() .. "-" .. def:getX2() .. "," .. def:getY2()
end

-- g_rooms[RoomDef] = RoomDef
local g_rooms = {}
local g_registered = false
local g_done = {}   -- [RoomDef] = true 本轮会话已处理

-- 格子索引：g_grid["x:y"] = { def, ... }（bbox 外扩 ACTIVATE_DIST 后覆盖到的格）
local g_grid = {}
local g_cell = nil          -- 索引所属 cell（换 cell 视为失效重建）
local g_lastCell = {}       -- [playerNum] = { x, y } 上一次已知格坐标

local function gridClear()
	g_grid = {}
	g_cell = nil
	g_lastCell = {}
end

local function gridAdd(def)
	local x1, y1 = def:getX() - ACTIVATE_DIST, def:getY() - ACTIVATE_DIST
	local x2, y2 = def:getX2() + ACTIVATE_DIST, def:getY2() + ACTIVATE_DIST
	for x = x1, x2 do
		for y = y1, y2 do
			local k = x .. ":" .. y
			local t = g_grid[k]
			if t == nil then
				t = {}
				g_grid[k] = t
			end
			local dup = false
			for i = 1, #t do
				if t[i] == def then dup = true; break end
			end
			if not dup then t[#t + 1] = def end
		end
	end
end

local function scanRooms(wl)
	local cell = getWorld():getCell()
	if cell == nil then return end
	if g_cell ~= nil and g_cell ~= cell then gridClear() end   -- 换 cell ⇒ 旧索引全失效
	g_cell = cell
	local list = cell:getRoomList()
	if list == nil then return end
	for i = 0, list:size() - 1 do
		local r = list:get(i)
		if r ~= nil then
			local def = r:getRoomDef()
			if def ~= nil and g_rooms[def] == nil then
				local nm = def:getName()
				if nm ~= nil and wl[nm] then
					g_rooms[def] = def
					gridAdd(def)
				end
			end
		end
	end
end

-- 该房间的保底物品 = SuburbsDistributions 第一个容器表的第一个物品名
local function targetItemFor(roomName)
	local dist = SuburbsDistributions[roomName]
	if not dist then return nil end
	for _, room in pairs(dist) do
		if type(room) == "table" and room.items and #room.items >= 1 then
			return room.items[1]
		end
	end
	return nil
end

-- 在房间 bbox 内(z 与 z+1)查找:
--   找到指定物品 -> 返回 "found"
--   没找到但发现可放物品的容器 -> 返回 "container", container
--   什么都没有 -> 返回 "none"
local function roomSearch(def, itemName)
	local cell = getWorld():getCell()
	if cell == nil then return "none" end
	local firstCont = nil
	for z = def:getZ(), def:getZ() + 1 do
		for x = def:getX(), def:getX2() do
			for y = def:getY(), def:getY2() do
				local sq = cell:getGridSquare(x, y, z)
				if sq ~= nil then
					local objs = sq:getObjects()
					for i = 0, objs:size() - 1 do
						local obj = objs:get(i)
						if obj ~= nil then
							local cont = obj:getContainer()
							if cont ~= nil then
								if firstCont == nil then
									firstCont = cont
								end
								local items = cont:getItems()
								for j = 0, items:size() - 1 do
									local it = items:get(j)
									if it ~= nil and (it:getType() == itemName or it:getFullType() == itemName) then
										return "found"
									end
								end
							end
						end
					end
				end
			end
		end
	end
	if firstCont ~= nil then return "container", firstCont end
	return "none"
end

-- 房间里找不到容器时, 在 bbox 内找空格直接放地上
local function dropInRoom(def, fullType)
	local cell = getWorld():getCell()
	if cell == nil then return false end
	for t = 1, 40 do
		local x = ZombRand(def:getX(), def:getX2() + 1)
		local y = ZombRand(def:getY(), def:getY2() + 1)
		local sq = cell:getGridSquare(x, y, def:getZ())
		if sq ~= nil and sq:isFree(false) then
			sq:AddWorldInventoryItem(fullType, 0.3 + ZombRand(40) / 100.0, 0.3 + ZombRand(40) / 100.0, 0)
			return true
		end
	end
	return false
end

local function topUpRoom(def, roomName)
	local itemName = targetItemFor(roomName)
	if itemName == nil then
		return true -- 该房间没有指定物品(或被沙盒清空), 视为已处理
	end
	local fullType = itemName
	if not string.find(fullType, "%.") then
		fullType = "Base." .. fullType
	end
	local res, cont = roomSearch(def, itemName)
	if res == "found" then
		if DEBUG then print("[WB_GuaranteeLoot] " .. roomName .. " already has " .. itemName) end
		return true
	end
	if res == "container" and cont ~= nil then
		local ok = pcall(function()
			local item = instanceItem(fullType)
			if item then cont:AddItem(item) end
		end)
		if ok then
			print("[WB_GuaranteeLoot] topped up " .. roomName .. " with " .. fullType .. " (container)")
			return true
		end
	end
	-- 容器放失败 / 没容器: 丢地上
	if dropInRoom(def, fullType) then
		print("[WB_GuaranteeLoot] topped up " .. roomName .. " with " .. fullType .. " (ground)")
		return true
	end
	return false -- 下轮重试
end

-- 命中检查：O(1) 哈希查索引，只在玩家【跨格】时才走到这里。
local function checkAt(def)
	if def == nil then return end
	if g_done[def] then return end
	local st = state()
	if st.rooms[roomKey(def)] then g_done[def] = true; return end
	local nm = def:getName()
	if nm == nil then return end
	if topUpRoom(def, tostring(nm)) then
		st.rooms[roomKey(def)] = true
		g_done[def] = true
	end
end

-- 查 (x,y) 命中哪些房间；命中后按 z 过滤（房间可能只占某层）
local function checkCellXY(x, y, z)
	local t = g_grid[x .. ":" .. y]
	if t == nil then return end
	local done = 0
	for i = 1, #t do
		if done >= MAX_PER_ROUND then return end
		local def = t[i]
		local z1, z2 = def:getZ(), def:getZ() + 1   -- 与 roomSearch 的 z..z+1 一致
		if z >= z1 and z <= z2 then
			done = done + 1
			checkAt(def)
		end
	end
end

local function checkPlayer(p, idx)
	if p == nil or p:isDead() then return end
	local x = math.floor(p:getX())
	local y = math.floor(p:getY())
	local last = g_lastCell[idx]
	if last ~= nil and last[1] == x and last[2] == y then return end
	g_lastCell[idx] = { x, y }
	checkCellXY(x, y, math.floor(p:getZ()))
end

-- OnPlayerMove(player)：每帧都会调，但这里只比对格坐标，相同就直接 return
local function onPlayerMove(p)
	if p == nil then return end
	local idx = 0
	pcall(function() idx = p:getPlayerNum() end)
	if type(idx) ~= "number" then idx = 0 end
	checkPlayer(p, idx)
end

-- 读档/重开：玩家可能一开局就站在房间里 ⇒ 不等他走第一步，立刻查一次
local function primeAll()
	local wl = WB_LIUXI_ROOMS or DEFAULT_ROOMS
	scanRooms(wl)
	local pl = getOnlinePlayers()
	if pl ~= nil then
		for i = 0, pl:size() - 1 do
			local p = pl:get(i)
			if p ~= nil then
				local idx = 0
				pcall(function() idx = p:getPlayerNum() end)
				if type(idx) ~= "number" then idx = 0 end
				g_lastCell[idx] = nil
				checkPlayer(p, idx)
			end
		end
	end
	local sp = getSpecificPlayer(0)
	if sp ~= nil then
		g_lastCell[0] = nil
		checkPlayer(sp, 0)
	end
end

local function setup()
	if g_registered then return end
	if not sbReady("EnableMapSpawns") then return end
	g_registered = true
	if not sb("EnableMapSpawns", true) then
		print("[WB_GuaranteeLoot] EnableMapSpawns=off -> guarantee loot NOT loaded.")
		return
	end
	gridClear()
	Events.OnPlayerMove.Add(safeEvent("OnPlayerMove", onPlayerMove))
	Events.OnGameStart.Add(safeEvent("OnGameStart", primeAll))
	print("[WB_GuaranteeLoot] active (grid-indexed, OnPlayerMove; one guaranteed item per special room).")
end

Events.OnInitGlobalModData.Add(safeEvent("OnInitGlobalModData", setup))
Events.OnGameStart.Add(safeEvent("OnGameStart", setup))

print("[WB_GuaranteeLoot] loaded (special-room guaranteed loot).")
