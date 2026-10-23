if WB_XIANDENG_LOADED then return end
WB_XIANDENG_LOADED = true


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

-- ============================================================================
-- [先登]  ——  汉环首刀 (Base.HanHuanshoudao)
--
-- 手持汉环首刀, 5 格内存活僵尸超过 4 名 (= 含本次命中那只在内总数 >= 5) 时:
--   1) 额外攻击 N 个目标 (打向离你最近、且本次还没打过的僵尸)
--   2) 对每个目标掷一次 "直接斩杀" 判定
--
-- N 与斩杀率由【品阶】+【先登词条】决定 (见 shared/WB_RingHiltTier_Def.lua):
--   优秀(0)  = 不出特效 (白板)
--   精良(1)  = ×1 : 额外 1 个
--   史诗(2)  = ×2 : 额外 2 个
--   传奇(3)  = ×3
--   神话(4)  = ×4
--   至臻神话(5) = ×5
--   + 随机词条「先登」再往上叠 (★★ 2026-10-15 改为【每次抽到 +1~2 个】，可重复抽到 ⇒ 累加)
--   N = 品阶倍率 + 先登词条累计, 封顶 MAX_MULT。
--   ★★ 斩杀概率【固定 65%】(2026-10-15 用户定案)：
--      既不随品阶倍率上涨 (原式 65×倍率 ⇒ 史诗起就 99%)，也不受「先登」词条影响
--      (词条只加额外攻击【次数】)。用户原话：「先登的概率斩杀已经很高了 升级不要加斩杀率」。
-- 品阶由服务端模块写进武器 modData 的 WBRHT_TIER; 词条在 WBRHT_AFFIX 里; 这里只读, 不写。
--
-- 伤害不能在这里算: OnHitZombie 触发时引擎还没结算本次挥砍。
-- 所以沿用 Mashuo.lua 的做法 —— 先记下目标命中前的血量, 排进延迟队列,
-- 8 个 tick 之后再量 "命中前 - 命中后" 得到这一刀的真实伤害。
--
-- 额外攻击与斩杀造成的死亡会调 WB_RHT.creditKill() 记进品阶击杀数,
-- 否则自己打死的僵尸不算数 (引擎只认玩家普通挥砍的归因)。
--
-- 屏幕提示(halo note)按用户要求**已去掉**, 只用 console 诊断日志。
-- ============================================================================

local WEAPON_FULLTYPE = "Base.HanHuanshoudao"

local RADIUS         = 5.0    -- 判定半径 (格)
-- "周围超过 4 名僵尸": 排除本次命中那只后, 半径内至少还要有 4 只,
-- 即含目标在内总数 >= 5。想放宽/收紧只改这一个数字。
local NEED_IN_RADIUS = 4
local EXEC_BASE      = 65     -- 先登斩杀几率 (%) —— ★ 固定值, 不随品阶/词条变化
local MAX_EXEC       = 99     -- 历史常量: 已不再参与计算
local MAX_MULT       = 12     -- 额外攻击次数封顶（品阶 5 + 先登词条最多 9 = 14，这里收在 12）
local DMG_FALLBACK   = 1.5    -- 量不到伤害时的兜底值
local SWING_COOLDOWN = 250    -- 同一次挥砍只触发一次的冷却 (ms)
local RESOLVE_DELAY  = 8      -- 延迟结算的 tick 数

-- 诊断日志: 一直开着, 方便从 console.txt 查"触没触发、打了谁、斩没斩"。
local VERBOSE = true
local DEBUG   = false

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

local function log(msg)
	if VERBOSE then print("[Xiandeng] " .. msg) end
end

-- 品阶基础倍率 (0..5)。读不到就是 0 = 白板, 不出特效。
local function tierMultOf(w)
	if w == nil then return 0 end
	local ok, t = pcall(function()
		local md = w:getModData()
		local v = md and md.WBRHT_TIER
		if type(v) == "number" then return math.floor(v) end
		return 0
	end)
	if not ok or type(t) ~= "number" then t = 0 end
	if t < 0 then t = 0 elseif t > 5 then t = 5 end
	if WB_RHT == nil or WB_RHT.multOf == nil then return 0 end
	local ok2, m = pcall(WB_RHT.multOf, t)
	if ok2 and type(m) == "number" then return math.floor(m) end
	return 0
end

-- 这一刀实际要额外打几个 = 品阶倍率 + 先登词条加成（封顶）
local function multOfWeapon(w)
	local base = tierMultOf(w)
	local xd = 0
	if WB_RHT ~= nil and WB_RHT.xiandengBonusOf ~= nil then
		local ok, n = pcall(WB_RHT.xiandengBonusOf, w)
		if ok and type(n) == "number" then xd = math.floor(n) end
	end
	local mult = base + xd
	if mult < 0 then mult = 0 end
	if mult > MAX_MULT then mult = MAX_MULT end
	return mult, base, xd
end

-- ★★ 2026-10-15 用户定案：斩杀率【固定 65%】。
--   原式 c = EXEC_BASE * mult (封顶 99) ⇒ 史诗(×2) 起就是 99%，属于「升级加斩杀率」。
--   现在既不随品阶倍率、也不随「先登」词条变化；mult 参数保留只为不动调用点。
local function execChanceOf(mult)
	local m = tonumber(mult) or 0
	if m <= 0 then return 0 end          -- 优秀(白板)档不出特效
	return EXEC_BASE
end

local function credit(z, w)
	if z == nil or w == nil then return end
	if WB_RHT ~= nil and WB_RHT.creditKill ~= nil then
		pcall(function() WB_RHT.creditKill(z, w) end)
	end
end

local HP_CACHE = {}   -- [zombie] = 命中前的血量
local PENDING  = {}
local lastTrigger = 0

local function countAround(px, py, r2, exclude)
	local list = getCell() and getCell():getZombieList()
	if not list then return 0 end
	local n = 0
	for i = 0, list:size() - 1 do
		local z = list:get(i)
		if z and z ~= exclude and instanceof(z, "IsoZombie") and not z:isDead() then
			local dx, dy = z:getX() - px, z:getY() - py
			if dx * dx + dy * dy <= r2 then n = n + 1 end
		end
	end
	return n
end

-- excluded: { [zombie] = true }，本次已经打过的不再重复
local function nearestAround(px, py, r2, excluded)
	local list = getCell() and getCell():getZombieList()
	if not list then return nil end
	local best, bestD2 = nil, nil
	for i = 0, list:size() - 1 do
		local z = list:get(i)
		if z and instanceof(z, "IsoZombie") and not z:isDead()
			and not (excluded ~= nil and excluded[z] == true) then
			local dx, dy = z:getX() - px, z:getY() - py
			local d2 = dx * dx + dy * dy
			if d2 <= r2 and (bestD2 == nil or d2 < bestD2) then
				best, bestD2 = z, d2
			end
		end
	end
	return best
end

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
	if not weapon or not zombie or not wielder then return end
	if not instanceof(wielder, "IsoPlayer") then return end
	if not instanceof(zombie, "IsoZombie") then return end
	if wielder:getVehicle() then return end
	if zombie:isDead() then return end
	-- ★ 只认【真实挥砍】，两边都要对：
	--   ① `weapon` 参数必须是环首刀 —— 推搡 / 踩踏 / 擒抱时引擎传的是 Base.BareHands。
	--      反编译实证 IsoLivingCharacter.getAttackingWeapon()：
	--        isDoHandToHandAttack()(= isDoShove()||isDoGrapple()) ⇒ 直接 return bareHands
	--      而 CombatManager.getWeapon → attackCollisionCheck → IsoMovingObject.Hit →
	--      OnHitZombie 传的就是它。所以"推搡时手里握着刀"曾经会误触发（玩家反馈）。
	--   ② 手里确实握着环首刀 —— 取 modData / 档位加成要用这一把。
	local wft = nil
	pcall(function() wft = weapon:getFullType() end)
	if wft ~= WEAPON_FULLTYPE then return end
	local ph = wielder:getPrimaryHandItem()
	if not ph or ph:getFullType() ~= WEAPON_FULLTYPE then return end
	if not effectsOn() then return end

	local mult, base, xd = multOfWeapon(ph)
	if mult <= 0 then return end                 -- 优秀(白板): 特效不生效

	local now = getTimestampMs()
	if now - lastTrigger < SWING_COOLDOWN then return end

	local px, py = wielder:getX(), wielder:getY()
	local r2 = RADIUS * RADIUS
	-- 本次命中的那只不算进 "围观人数", 但它自己也在半径内 —— 统计时排除掉,
	-- 于是"周围超过 4 名"= 除目标外还有 4 名以上围着你(含目标共 5 只以上)。
	local around = countAround(px, py, r2, zombie)
	if around < NEED_IN_RADIUS then return end

	lastTrigger = now
	-- ★★ 2026-10-15：斩杀率【固定 65%】—— 不随品阶倍率、也不随「先登」词条
	--   （词条只加额外攻击次数）。用户要求「升级不要加斩杀率」。
	local exec = execChanceOf(base)

	local cur = zombie:getHealth()
	local pre = HP_CACHE[zombie]
	if pre == nil or cur > pre then pre = cur end

	PENDING[#PENDING + 1] = {
		z = zombie, p = wielder, w = ph, pre = pre,
		t = RESOLVE_DELAY, mult = mult, exec = exec,
	}
	log(string.format("TRIGGER: %d zombie(s) in range (need >=%d) -> x%d (tier base %d + xiandeng %d), execute %d%% queued",
		around + 1, NEED_IN_RADIUS + 1, mult, base, xd, exec))
end)

local function resolve(entry)
	pcall(function()
		local p = entry.p
		if not p or p:isDead() then return end
		local w = entry.w
		local mult = entry.mult or 1
		local exec = entry.exec or EXEC_BASE

		local dmg = DMG_FALLBACK
		local z = entry.z
		if z then
			if z:isDead() then
				-- 本次挥砍直接把它打死了 -> 这一刀至少打掉了它命中前的全部血量
				dmg = math.max(entry.pre, DMG_FALLBACK)
			else
				dmg = math.max(entry.pre - z:getHealth(), DMG_FALLBACK)
			end
		end

		local px, py = p:getX(), p:getY()
		local r2 = RADIUS * RADIUS
		local done = {}
		if z ~= nil then done[z] = true end

		for i = 1, mult do
			local target = nearestAround(px, py, r2, done)
			if target == nil then
				log(string.format("no more target in range (slot %d/%d, measured swing dmg=%.2f)", i, mult, dmg))
				break
			end
			done[target] = true

			-- 1) 额外攻击: 伤害 = 本次挥砍实测伤害
			local hpBefore = target:getHealth()
			local after = hpBefore - dmg
			local killed = false
			if after <= 0 then
				credit(target, w)
				target:setHealth(0)
				target:Kill(p)
				killed = true
			else
				target:setHealth(after)
			end
			pcall(function() target:addRandomVisualDamages() end)
			pcall(function() target:setStaggerBack(true) end)
			log(string.format("extra attack %d/%d: dmg=%.2f, target hp %.2f -> %.2f%s",
				i, mult, dmg, hpBefore, math.max(after, 0), killed and " (killed)" or ""))

			-- 2) 直接斩杀判定 (只在还活着时掷)
			if not killed then
				local roll = ZombRand(100)
				if roll < exec then
					credit(target, w)
					target:setHealth(0)
					target:Kill(p)
					log(string.format("EXECUTE %d/%d: roll %d < %d -> slain", i, mult, roll, exec))
				else
					log(string.format("execute %d/%d: roll %d >= %d -> survived", i, mult, roll, exec))
				end
			end
		end
	end)
end

local tickAccum = 0
safeEvent("OnTick", function()
	tickAccum = tickAccum + 1

	-- 每 10 tick 刷新一次命中前血量缓存 (只缓存玩家 3 格内的僵尸, 和 Mashuo 一致)
	if tickAccum % 10 == 0 then
		pcall(function()
			HP_CACHE = {}
			local p = getSpecificPlayer(0)
			if p == nil or p:isDead() then return end
			local w = p:getPrimaryHandItem()
			if w == nil or w:getFullType() ~= WEAPON_FULLTYPE then return end
			local list = getCell() and getCell():getZombieList()
			if not list then return end
			local px, py = p:getX(), p:getY()
			for i = 0, list:size() - 1 do
				local z = list:get(i)
				if z and not z:isDead() then
					local dx, dy = z:getX() - px, z:getY() - py
					if dx * dx + dy * dy <= 9 then HP_CACHE[z] = z:getHealth() end
				end
			end
		end)
	end

	if #PENDING > 0 then
		pcall(function()
			local keep = {}
			for i = 1, #PENDING do
				local e = PENDING[i]
				e.t = e.t - 1
				if e.t <= 0 then resolve(e) else keep[#keep + 1] = e end
			end
			PENDING = keep
		end)
	end
end)

if VERBOSE then print("[Xiandeng] loaded, weapon: " .. WEAPON_FULLTYPE
	.. " (radius " .. RADIUS .. ", need >" .. NEED_IN_RADIUS
	.. " zombies, exec base " .. EXEC_BASE .. "%, mult = tier x + xiandeng affix, cap " .. MAX_MULT .. ")") end
