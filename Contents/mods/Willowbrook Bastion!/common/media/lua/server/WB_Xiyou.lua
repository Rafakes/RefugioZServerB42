-- 西游记四件套特效（服务端）
--   金箍棒  [那是豆腐]  命中概率产生豆腐（原版 Base.Tofu）
--   九齿钉耙[色痞]      手持时女性僵尸主动掉头走开（OnZombieUpdate 持续压制 AI）
--   降魔禅杖[任劳任怨]  命中增加体格经验
--   袈裟    [万众瞩目]  在身上(含背包/容器)时吸引 200 格内所有僵尸
-- 只用本 MOD / 原版 lua / 已订阅 MOD 验证过的 API；不确定的一律 pcall。
-- 关键: 僵尸 AI 每帧都会重定目标, 慢速 tick 里 setTarget 会被反扑覆盖,
--       必须在 Events.OnZombieUpdate(参考 TchernoLib ZombieDontAttack)里持续压制。
if WB_XIYOU_LOADED then return end
WB_XIYOU_LOADED = true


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

-- ===== 可调参数 =====
local TOFU_CHANCE  = 1       -- 那是豆腐触发概率 %（2026-10-12 用户要求 20 -> 1）
local PERV_RADIUS  = 5.0     -- 色痞: 该半径内的女性僵尸主动走开
local PERV_FLEE_DIST = 10    -- 色痞: 逃离目标距离(格)
local PERV_REPATH  = 1500    -- 色痞: 多久重指一次逃离路径 (ms)
local FIT_XP       = 1.0     -- 任劳任怨: 每击体格经验
local FAME_RADIUS  = 200     -- 万众瞩目: 吸引半径
local REFRESH_MS   = 500     -- 手持/携带者名单刷新周期 (ms)

local JINGUBANG    = "Base.Jingubang"
local JIUCHIDINGPA = "Base.Jiuchidingpa"
local XIANGMOZHANG = "Base.Xiangmozhang"
local JIASHA       = "Base.Jiasha"

-- ===== 命中特效：豆腐 + 体格经验 =====
safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
	if not weapon or not zombie or not wielder then return end
	if not instanceof(wielder, "IsoPlayer") then return end
	if not instanceof(zombie, "IsoZombie") then return end
	local ft = weapon:getFullType()

	if ft == JINGUBANG then
		if ZombRand(100) >= TOFU_CHANCE then return end
		pcall(function()
			local sq = zombie:getSquare()
			if not sq then return end
			sq:AddWorldInventoryItem("Base.Tofu",
				0.3 + ZombRand(40) / 100.0, 0.3 + ZombRand(40) / 100.0, 0)
		end)
		pcall(function() wielder:setHaloNote(getText("Tooltip_xiyou_tofu"), 255, 240, 200, 150) end)

	elseif ft == XIANGMOZHANG then
		local ok = pcall(function() wielder:getXp():AddXP(Perks.Fitness, FIT_XP) end)
		if not ok then
			pcall(function() wielder:getXp():AddXP(Perks.Fitness, FIT_XP, false, false, false, false) end)
		end
	end
end)

-- ===== 持有者名单（慢速刷新, 供 OnZombieUpdate 快速查询）=====
local rakeHolders = {}   -- [player] = true
local kasayaHolders = {} -- [player] = true
local lastRepath = {}    -- [zombie] = ms
local lastRefresh = 0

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

local function refreshHolders()
	rakeHolders = {}
	kasayaHolders = {}
	local ps = IsoPlayer.getPlayers()
	if not ps then return end
	for i = 0, ps:size() - 1 do
		local p = ps:get(i)
		if p and not p:isDead() then
			local w = p:getPrimaryHandItem()
			if w and w:getFullType() == JIUCHIDINGPA then
				rakeHolders[p] = true
			end
			if containerHas(p:getInventory(), JIASHA) then
				kasayaHolders[p] = true
			end
		end
	end
end

-- ===== OnZombieUpdate: 逐僵尸持续压制/赋予目标 =====
local function onZombieUpdate(zombie)
	if not zombie then return end
	if zombie:isDead() then return end

	-- 色痞: 目标是持钉耙玩家的女性僵尸 → 清目标 + 指路逃离
	local t = zombie:getTarget()
	if t and rakeHolders[t] then
		local okF, female = pcall(function() return zombie:isFemale() end)
		if okF and female then
			pcall(function() zombie:setTarget(nil) end)
			local now = getTimestampMs()
			local last = lastRepath[zombie]
			if not last or now - last >= PERV_REPATH then
				lastRepath[zombie] = now
				local px, py = t:getX(), t:getY()
				local zx, zy = zombie:getX(), zombie:getY()
				local dx, dy = zx - px, zy - py
				local d = math.sqrt(dx * dx + dy * dy)
				if d > 0.05 and d < PERV_RADIUS then
					pcall(function()
						zombie:pathToLocation(
							math.floor(zx + dx / d * PERV_FLEE_DIST + 0.5),
							math.floor(zy + dy / d * PERV_FLEE_DIST + 0.5),
							zombie:getZ())
					end)
				end
			end
		end
	end

	-- 万众瞩目: 200格内有袈裟携带者 → 目标指向他
	-- (女性僵尸且持钉耙者在旁时, 色痞优先——上面已清过本轮目标, 这里不再覆盖)
	if not t or not rakeHolders[t] then
		local zx, zy = zombie:getX(), zombie:getY()
		for p in pairs(kasayaHolders) do
			if not p:isDead() then
				local dx = zx - p:getX()
				local dy = zy - p:getY()
				if dx * dx + dy * dy <= FAME_RADIUS * FAME_RADIUS
					and math.abs(zombie:getZ() - p:getZ()) < 2 then
					pcall(function() zombie:setTarget(p) end)
					break
				end
			end
		end
	end
end

if Events.OnZombieUpdate then
	Events.OnZombieUpdate.Add(safeEvent("OnZombieUpdate", onZombieUpdate))
end

-- 慢速刷新名单 + 清理过期重指记录
safeEvent("OnTick", function()
	local now = getTimestampMs()
	if now - lastRefresh >= REFRESH_MS then
		lastRefresh = now
		pcall(refreshHolders)
	end
	-- 重指表清理: 超过10分钟未更新的僵尸移除, 防表膨胀
	-- (量级很小, 每5分钟扫一次)
	if now % 300000 < 100 then
		for z, tms in pairs(lastRepath) do
			if now - tms > 600000 then lastRepath[z] = nil end
		end
	end
end)
