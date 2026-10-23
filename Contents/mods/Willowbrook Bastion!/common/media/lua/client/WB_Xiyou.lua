-- 西游记特效（客户端）：色痞 + 万众瞩目
-- 色痞: 5格内女性僵尸腿软倒地(每人3秒冷却, 爬起来再倒)
-- 万众瞩目: 携带袈裟时周期性发出全图范围世界声音, 僵尸闻声赶来
-- 世界声音 addSound 为原版 API (ZombiePopulationWindow/Challenge1 同款用法)。
if WB_XIYOU_CLIENT_LOADED then return end
WB_XIYOU_CLIENT_LOADED = true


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

local PERV_RADIUS  = 5.0    -- 色痞: 该半径内的女性僵尸倒地
local PERV_COOLDOWN = 3000  -- 色痞: 同一僵尸多久倒一次 (ms)
local FAME_RADIUS  = 200    -- 万众瞩目: 吸引半径
local FAME_TICK    = 3000   -- 万众瞩目: 多久发一次声音 (ms)
local REFRESH_MS   = 2000   -- 携带状态兜底刷新周期 (ms)
                            -- ★ 2026-10-17 第十轮u：原来 500ms（每秒 2 次全背包递归扫描），
                            --   现在靠背包/装备事件立即刷新，兜底降到 2 秒 —— 拿掉袈裟/钉耙
                            --   的那一下由事件触发，最坏也只是多等 2 秒。判据一个字没改。

local JIUCHIDINGPA = "Base.Jiuchidingpa"
local JIASHA       = "Base.Jiasha"

local dbg = { updates = 0, knocked = 0, sounds = 0 }

local hasRake = false
local hasKasaya = false
local knockCd = {}   -- [zombie] = ms
local lastSound = 0
local lastRefresh = 0
local forceRefresh = false   -- ★ 事件触发的"下一次 tick 立刻刷"标记（见 pokeRefresh）

local function containerHas(container, fullType)
	local items = container:getItems()
	for i = 0, items:size() - 1 do
		local it = items:get(i)
		if it:getFullType() == fullType then return true end
		if instanceof(it, "InventoryContainer") then
			local inv = it:getInventory()
			if inv and containerHas(inv, fullType) then return true end
		end
	end
	return false
end

local function refresh()
	hasRake = false
	hasKasaya = false
	local p = getSpecificPlayer(0)
	if not p or p:isDead() then return end
	local w = p:getPrimaryHandItem()
	if w and w:getFullType() == JIUCHIDINGPA then hasRake = true end
	hasKasaya = containerHas(p:getInventory(), JIASHA)
end

local function onZombieUpdate(zombie)
	if not zombie or zombie:isDead() then return end
	if not hasRake then return end
	local p = getSpecificPlayer(0)
	if not p or p:isDead() then return end

	dbg.updates = dbg.updates + 1
	if dbg.updates % 300 == 1 then
		print(string.format("[XiyouClient] updates=%d knocked=%d sounds=%d rake=%s kasaya=%s",
			dbg.updates, dbg.knocked, dbg.sounds, tostring(hasRake), tostring(hasKasaya)))
	end

	-- 色痞: 5格内女性僵尸腿软倒地
	local dx = zombie:getX() - p:getX()
	local dy = zombie:getY() - p:getY()
	if dx * dx + dy * dy > PERV_RADIUS * PERV_RADIUS then return end
	if math.abs(zombie:getZ() - p:getZ()) >= 1.5 then return end

	local okF, female = pcall(function() return zombie:isFemale() end)
	if not okF or not female then return end

	local now = getTimestampMs()
	local last = knockCd[zombie]
	if last and now - last < PERV_COOLDOWN then return end
	knockCd[zombie] = now
	dbg.knocked = dbg.knocked + 1
	pcall(function() zombie:setKnockedDown(true) end)
end

if Events.OnZombieUpdate then
	Events.OnZombieUpdate.Add(safeEvent("OnZombieUpdate", onZombieUpdate))
end

-- ★★ 2026-10-17 第十轮u：装备/背包一变就立刻重算携带状态（把 REFRESH_MS 从 500 抬到 2000 的补偿）。
--   hasRake 直接由「手上那一件」判断，本来就不需要扫描；只有 hasKasaya 要翻背包。
local function pokeRefresh()
	-- ★ 不能把 lastRefresh 置 0：真机 getTimestampMs 是「开机以来毫秒」，
	--   置 0 后 now - 0 恒 >= REFRESH_MS，等于每 tick 都扫。改成标记位。
	forceRefresh = true
end
for _, n in ipairs({ "OnEquipPrimary", "OnEquipSecondary", "OnClothingUpdated" }) do
	if Events[n] then pcall(function() Events[n].Add(pokeRefresh) end) end
end
if Events.OnContainerUpdate then
	pcall(function() Events.OnContainerUpdate.Add(safeEvent("OnContainerUpdate", pokeRefresh)) end)
end
if Events.OnLoadInventory then
	pcall(function() Events.OnLoadInventory.Add(safeEvent("OnLoadInventory", pokeRefresh)) end)
end

safeEvent("OnTick", function()
	local now = getTimestampMs()
	if forceRefresh or (now - lastRefresh >= REFRESH_MS) then
		forceRefresh = false
		lastRefresh = now
		pcall(refresh)
	end
	-- 万众瞩目: 周期性世界声音, 僵尸闻声而来
	if hasKasaya and now - lastSound >= FAME_TICK then
		lastSound = now
		local p = getSpecificPlayer(0)
		if p and not p:isDead() then
			dbg.sounds = dbg.sounds + 1
			pcall(function()
				addSound(p, math.floor(p:getX()), math.floor(p:getY()),
					math.floor(p:getZ()), FAME_RADIUS, FAME_RADIUS)
			end)
		end
	end
	-- 清理过期冷却
	if now % 300000 < 100 then
		for z, tms in pairs(knockCd) do
			if now - tms > 600000 then knockCd[z] = nil end
		end
	end
end)
