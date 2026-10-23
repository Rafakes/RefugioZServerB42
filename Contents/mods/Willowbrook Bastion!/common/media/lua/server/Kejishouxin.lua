--[[==========================================================================
    克己守心 · 斩马刀  (Base.Zhanmadao)

    手持斩马刀时，按你「当前最可能打到的那个僵尸」的速度类型切换增益：

      · 高速目标（跑尸 Sprinter）        → 暴击率 ×1.5、暴击伤害 ×1.5
      · 低速僵尸（快速蹒跚 / 普通 / 爬行）→ 攻速 ×1.5

    为什么不用 OnHitZombie
    ---------------------
    引擎读取这几个字段的时机在「命中结算」内部：
      IsoPlayer.calculateCritChance(IsoGameCharacter) → HandWeapon.getCriticalChance()
      伤害结算读 HandWeapon.getCriticalDamageMultiplier()
    反编译 zombie/characters/IsoZombie.class 可见，它在 triggerEvent("OnHitZombie", ...)
    的同一个方法里已经先读了 isCriticalHit() —— 也就是说 Lua 收到 OnHitZombie 时，
    本次攻击的暴击已经判完了，此时再改武器字段对「这一刀」无效。

    所以本脚本改用「低频目标跟随」：
      每 SCAN_INTERVAL 个 tick 重新判定一次你现在最可能打到的僵尸，
      按它的速度类型把斩马刀的字段切到对应的增益态；类型变了 / 换武器 /
      收刀 / 上车 / 死亡 → 立刻按「上增益前的快照」还原。
    这样引擎无论在哪一帧读这几个字段，读到的都是正确的值，
    而且武器实例永远不会被永久污染。

    速度类型枚举（反编译 zombie/characters/IsoZombie 实证，speedTypeI 字段）
      doSprinter()      → 1   跑尸
      doFastShambler()  → 2   快速蹒跚
      doShambler()      → 3   普通
      doCrawlerSpeed(I) → 爬行（>=2）
============================================================================]]

if WB_KJSX_LOADED then return end
WB_KJSX_LOADED = true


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

local WEAPON_FULLTYPE = "Base.Zhanmadao"

-- ★★ 2026-10-16 接入品阶/词条系统（用户：「把其余锻造类武器全部加进词条系统」）：
--   · 门禁：优秀档 [克己守心] 封印（tooltip「【未觉醒】击杀 0 / 50 后解锁…」），
--     精良(50 杀) 起生效 —— 判据 WB_RHT.lineUnlocked(w, fullType, 1)。
--   · 数值：倍率不再写死 1.5，改读 WB_RHT.fxValue("KejishouxinPct")
--     = 基础 +50% + 每次抽到「克己守心」本命词条 +10~15%。
local LINE_INDEX = 1

-- ★ 兜底值；真值来自 WB_RHT.FX.KejishouxinPct（+50%）
--   两种模式共用同一个加成值（50% → 倍率 1.5），所以 buffMult 的兜底用 CRIT_BONUS 即可。
local CRIT_BONUS   = 1.5    -- 暴击率 / 暴击伤害 倍率
local SPEED_BONUS  = 1.5    -- 攻速 倍率（挥砍时间 = 原值 / SPEED_BONUS）；与 CRIT_BONUS 同值，仅供对照
local SCAN_RADIUS  = 2.2    -- 兜底找目标的半径（格）
local SCAN_CELLS   = 3      -- 兜底扫描：以玩家为中心 (2n+1)² 格
local SCAN_INTERVAL = 3     -- 每 N 个 tick 重扫一次

local DEBUG = false

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

-- ★ 品阶门禁（见上方 2026-10-16 说明）
local function unlocked(w)
	if w == nil then return false end
	if WB_RHT ~= nil and type(WB_RHT.lineUnlocked) == "function" then
		local ok, r = pcall(WB_RHT.lineUnlocked, w, WEAPON_FULLTYPE, LINE_INDEX)
		return ok and r == true
	end
	return true
end

-- ★ 本命词条「克己守心」换算：返回倍率（1 + (50 + 词条%)/100）
local function buffMult(w)
	if WB_RHT ~= nil and type(WB_RHT.fxOfWeapon) == "function" then
		local ok, v = pcall(WB_RHT.fxOfWeapon, "KejishouxinPct", w)
		if ok and type(v) == "number" and v > 0 then return 1 + v / 100 end
	end
	return CRIT_BONUS
end

if DEBUG then print("[Kejishouxin] loaded, weapon: " .. WEAPON_FULLTYPE .. " (gated by tier)") end

-- 当前已施加的增益 { w = weapon, mode = "crit" | "speed" }
local ACTIVE = nil

-- 前向声明：applyBuff 要用它清残留（见下）
local restoreItem

--------------------------------------------------------------------------
-- 目标判定
--------------------------------------------------------------------------

-- 僵尸速度类型 → 增益模式
--   1            = 跑尸          → "crit"
--   >= 2         = 慢速/普通/爬行 → "speed"
--   0 / 读不到    = 不处理
local function classify(z)
	local st = nil
	local ok = pcall(function() st = z:getSpeedType() end)
	if not ok or type(st) ~= "number" then return nil end
	if st == 1 then return "crit" end
	if st >= 2 then return "speed" end
	return nil
end

local function zombieOnSquare(sq)
	if sq == nil then return nil end
	local objs = nil
	local ok = pcall(function() objs = sq:getMovingObjects() end)
	if not ok or objs == nil then return nil end
	for i = 0, objs:size() - 1 do
		local o = objs:get(i)
		if o and instanceof(o, "IsoZombie") and (not o:isDead()) then
			return o
		end
	end
	return nil
end

-- 双手武器在 PZ 里占主手槽；副手再兜一次，防止手感差异
local function wieldedWeapon(p)
	local w = p:getPrimaryHandItem()
	local ok, ft = pcall(function() return w and w:getFullType() end)
	if ok and w ~= nil and ft == WEAPON_FULLTYPE then return w end
	local w2 = p:getSecondaryHandItem()
	ok, ft = pcall(function() return w2 and w2:getFullType() end)
	if ok and w2 ~= nil and ft == WEAPON_FULLTYPE then return w2 end
	return nil
end

-- 优先用引擎登记的「攻击目标格」（O(1)）；
-- 拿不到时退化到玩家周围 SCAN_CELLS 格窗口内的最近僵尸
-- （比遍历 cell:getZombieList() 便宜得多）
local function pickTarget(p)
	local sq = nil
	pcall(function() sq = p:getAttackTargetSquare() end)
	local z = zombieOnSquare(sq)
	if z then return z end

	local cell = getCell()
	if cell == nil then return nil end

	local px, py = p:getX(), p:getY()
	local bx, by = math.floor(px), math.floor(py)
	local bz = math.floor(p:getZ())
	local best, bestD = nil, SCAN_RADIUS * SCAN_RADIUS
	for ox = -SCAN_CELLS, SCAN_CELLS do
		for oy = -SCAN_CELLS, SCAN_CELLS do
			local g = cell:getGridSquare(bx + ox, by + oy, bz)
			if g ~= nil then
				local objs = g:getMovingObjects()
				if objs ~= nil then
					for i = 0, objs:size() - 1 do
						local o = objs:get(i)
						if o and instanceof(o, "IsoZombie") and (not o:isDead()) then
							local dx, dy = o:getX() - px, o:getY() - py
							local d = dx * dx + dy * dy
							if d <= bestD then best, bestD = o, d end
						end
					end
				end
			end
		end
	end
	return best
end

--------------------------------------------------------------------------
-- 增益 施加 / 还原
--------------------------------------------------------------------------

local function applyBuff(w, mode)
	local md = w:getModData()
	if md.kjsx_buff ~= nil then
		-- 残留（上一次没走到 restore，例如中途读档）：先还原再重新施加
		restoreItem(w, "stale")
		md = w:getModData()
	end

	-- ★ 倍率 = 基础 +50% + 本命词条累计（施加时定住，还原用快照，不需要再读）
	local bonus = buffMult(w)

	-- 先快照原值（用 modData 落盘，崩溃后也能靠 repair 还原）
	local crit, critDmg, swing, minSwing, baseSpeed
	pcall(function() crit      = w:getCriticalChance()           end)
	pcall(function() critDmg   = w:getCriticalDamageMultiplier() end)
	pcall(function() swing     = w:getSwingTime()               end)
	pcall(function() minSwing  = w:getMinimumSwingTime()        end)
	pcall(function() baseSpeed = w:getBaseSpeed()               end)

	md.kjsx_buff     = mode
	md.kjsx_crit     = crit
	md.kjsx_critdmg  = critDmg
	md.kjsx_swing    = swing
	md.kjsx_minswing = minSwing
	md.kjsx_speed    = baseSpeed

	if mode == "crit" then
		if crit ~= nil then    pcall(function() w:setCriticalChance(crit * bonus) end) end
		if critDmg ~= nil then pcall(function() w:setCriticalDamageMultiplier(critDmg * bonus) end) end
	elseif mode == "speed" then
		if swing ~= nil then    pcall(function() w:setSwingTime(swing / bonus) end) end
		if minSwing ~= nil then pcall(function() w:setMinimumSwingTime(minSwing / bonus) end) end
		if baseSpeed ~= nil then pcall(function() w:setBaseSpeed(baseSpeed * bonus) end) end
	end

	if DEBUG then
		print("[Kejishouxin] buff ON " .. mode .. " x" .. string.format("%.2f", bonus)
			.. " | crit " .. tostring(crit) .. " -> " .. tostring(crit and crit * bonus)
			.. " | swing " .. tostring(swing) .. " -> " .. tostring(swing and swing / bonus))
	end
end

-- 按 modData 快照还原（幂等；没有标记则什么都不做）
function restoreItem(w, why)
	if w == nil then return false end
	local md = nil
	local ok = pcall(function() md = w:getModData() end)
	if not ok or md == nil then return false end
	local mode = md.kjsx_buff
	if mode == nil then return false end

	pcall(function()
		if mode == "crit" then
			if md.kjsx_crit ~= nil then    w:setCriticalChance(md.kjsx_crit) end
			if md.kjsx_critdmg ~= nil then w:setCriticalDamageMultiplier(md.kjsx_critdmg) end
		elseif mode == "speed" then
			if md.kjsx_swing ~= nil then    w:setSwingTime(md.kjsx_swing) end
			if md.kjsx_minswing ~= nil then w:setMinimumSwingTime(md.kjsx_minswing) end
			if md.kjsx_speed ~= nil then    w:setBaseSpeed(md.kjsx_speed) end
		end
		md.kjsx_buff     = nil
		md.kjsx_crit     = nil
		md.kjsx_critdmg  = nil
		md.kjsx_swing    = nil
		md.kjsx_minswing = nil
		md.kjsx_speed    = nil
	end)

	if DEBUG then print("[Kejishouxin] buff OFF (" .. tostring(why) .. ")") end
	return true
end

--------------------------------------------------------------------------
-- 主循环
--------------------------------------------------------------------------

local function update()
	local p = getSpecificPlayer(0)
	if p == nil or p:isDead() or p:getVehicle() ~= nil then
		if ACTIVE then restoreItem(ACTIVE.w, "no-player"); ACTIVE = nil end
		return
	end

	local w = wieldedWeapon(p)
	if w == nil or (not effectsOn()) or (not unlocked(w)) then
		if ACTIVE then restoreItem(ACTIVE.w, "unwield"); ACTIVE = nil end
		return
	end

	local z = pickTarget(p)
	local mode = nil
	if z then mode = classify(z) end

	-- 目标类型变了 / 换了武器 → 先把上一把刀还原
	if ACTIVE and (ACTIVE.w ~= w or ACTIVE.mode ~= mode) then
		restoreItem(ACTIVE.w, "switch")
		ACTIVE = nil
	end

	if mode ~= nil and ACTIVE == nil then
		applyBuff(w, mode)
		ACTIVE = { w = w, mode = mode }
	end
end

local tickAccum = 0
safeEvent("OnTick", function()
	tickAccum = tickAccum + 1
	if tickAccum < SCAN_INTERVAL then return end
	tickAccum = 0
	pcall(update)
end)

-- 挥砍瞬间再刷一次，避免「刚转身就砍」的那一刀落在旧状态上
if Events.OnWeaponSwing then
	safeEvent("OnWeaponSwing", function(player, weapon)
		if weapon == nil then return end
		local ok, ft = pcall(function() return weapon:getFullType() end)
		if not ok or ft ~= WEAPON_FULLTYPE then return end
		pcall(update)
	end)
end

if Events.OnPlayerAttackFinished then
	safeEvent("OnPlayerAttackFinished", function(player, weapon)
		pcall(update)
	end)
end

--------------------------------------------------------------------------
-- 复原：读档 / 换武器 / 上线时，清掉任何残留的增益态
--------------------------------------------------------------------------

local function repairWeapon(w)
	if w ~= nil and w:getFullType() == WEAPON_FULLTYPE then
		restoreItem(w, "repair")
		if ACTIVE and ACTIVE.w == w then ACTIVE = nil end
	end
end

local function repairAll()
	pcall(function()
		local p = getSpecificPlayer(0)
		if p == nil then return end
		repairWeapon(p:getPrimaryHandItem())
		repairWeapon(p:getSecondaryHandItem())
		local inv = p:getInventory()
		local items = inv and inv:getItems()
		if items then
			for i = 0, items:size() - 1 do
				local it = items:get(i)
				if it ~= nil and it:getFullType() == WEAPON_FULLTYPE then
					restoreItem(it, "repair-inv")
				end
			end
		end
	end)
end

Events.OnGameStart.Add(safeEvent("OnGameStart", repairAll))
safeEvent("OnCreatePlayer", function() pcall(repairAll) end)

if Events.OnEquipPrimary then
	safeEvent("OnEquipPrimary", function(player, item)
		pcall(function() repairWeapon(item) end)
	end)
end
