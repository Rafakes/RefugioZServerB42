if WB_LINGDONG_LOADED then return end
WB_LINGDONG_LOADED = true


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
-- [灵动]  ——  唐刀 (Base.Tangdao)
--
-- 2026-10-15 用户定案：唐刀特效由[威仪]（无视僵尸护甲）换成[灵动]。
--   原话：「唐刀特效换成 [灵动] 你每次攻击都会对目标造成第二次伤害，
--         为第一次的攻击的30%，它可以暴击。」
--   [威仪] 的旧实现（ItemVisual 打洞伪造无护甲）随本文件替换一并删除，
--   不留痕迹（原 Weiyi.lua 已删，备份 outputs/removed_20261015/）。
--
-- 规则：
--   * 100% 触发（"每次攻击"）—— 没有掷骰。
--   * 第二次伤害 = 这一击【实测掉的血】× 30%（延迟取差，与先登/横扫同一套手法：
--     OnHitZombie 时引擎还没扣血，先记命中前血量，8 tick 后量差值）。
--   * "可以暴击"：这一击如果是暴击（IsoGameCharacter.isCriticalHit()，由
--     IsoPlayer.calculateCritChance 在出手阶段掷出），第二次伤害再乘暴伤倍率
--     —— 与引擎 processHitDamage 同口径 max(2.0, 武器暴伤倍率)。
--
-- ★★ 2026-10-16 接入品阶/词条系统（用户：「把其余锻造类武器全部加进词条系统」）：
--   · 门禁：优秀档 [灵动] 封印（tooltip 显示「【未觉醒】击杀 0 / 50 后解锁「灵动」」），
--     精良(50 杀) 起生效 —— 判据 WB_RHT.lineUnlocked(w, fullType, 1)。
--   · 数值：二段伤害比不再写死 30%，改读 WB_RHT.fxValue("LingdongPct")
--     = 基础 30% + 每次抽到「灵动」本命词条 +10~15%（封顶 60%）。
-- ============================================================================

local WEAPON_FULLTYPE = "Base.Tangdao"
-- ★ 品阶系统里 [灵动] 是 tooltip 第 1 行（也是唯一一行），优秀档封印、精良(50 杀) 起解锁
local LINE_INDEX    = 1

local SECOND_PCT    = 30     -- 兜底：第二次伤害 = 第一次的 30%（真值读 WB_RHT.FX.LingdongPct）
local DMG_FALLBACK  = 0.5    -- 量不到伤害时的兜底值
local RESOLVE_DELAY = 8      -- 延迟结算的 tick 数
local VERBOSE       = true   -- 诊断日志（console.txt 查 [Lingdong]）

local function log(msg)
	if VERBOSE then print("[Lingdong] " .. msg) end
end

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

-- ★ 品阶门禁（2026-10-16 接入品阶系统）：优秀档工具提示写「【未觉醒】击杀 0 / 50 后
--   解锁「灵动」」，所以这里也必须真的不生效，否则「显示的」和「生效的」对不上。
local function unlocked(w)
	if w == nil then return false end
	if WB_RHT ~= nil and type(WB_RHT.lineUnlocked) == "function" then
		local ok, r = pcall(WB_RHT.lineUnlocked, w, WEAPON_FULLTYPE, LINE_INDEX)
		return ok and r == true
	end
	return true
end

-- ★ 本命词条「灵动」换算：二段伤害比 = 30% + 每次抽到 +10~15%（封顶 60%）
local function fx(name, w, fallback)
	if WB_RHT ~= nil and type(WB_RHT.fxOfWeapon) == "function" then
		local ok, v = pcall(WB_RHT.fxOfWeapon, name, w)
		if ok and type(v) == "number" and v > 0 then return v end
	end
	return fallback
end

local HP_CACHE = {}   -- [zombie] = 命中前的血量（10 tick 刷新）
local PENDING  = {}
local cacheTick = 0

-- 暴伤倍率：与引擎 processHitDamage 同口径 max(2.0, 武器暴伤倍率)
local function critMult(weapon)
	local m = nil
	pcall(function() m = weapon:getCriticalDamageMultiplier() end)
	if type(m) ~= "number" or m < 2.0 then m = 2.0 end
	return m
end

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
	if not weapon or not zombie or not wielder then return end
	if not instanceof(wielder, "IsoPlayer") then return end
	if not instanceof(zombie, "IsoZombie") then return end
	if wielder:getVehicle() then return end
	if zombie:isDead() then return end
	-- ★ 只认真实挥砍：推搡/踩踏/擒抱时引擎传 Base.BareHands（weapon + 主手两边都要对）
	local wft = nil
	pcall(function() wft = weapon:getFullType() end)
	if wft ~= WEAPON_FULLTYPE then return end
	local ph = wielder:getPrimaryHandItem()
	if not ph or ph:getFullType() ~= WEAPON_FULLTYPE then return end
	if not effectsOn() then return end
	-- ★ 品阶门禁：优秀档 [灵动] 还没解锁（见 LINE_INDEX 注释）
	if not unlocked(ph) then return end

	-- 暴击标志此刻已由 calculateCritChance 掷出（结算内才读，但标志位已定）
	local isCrit = false
	pcall(function() isCrit = wielder:isCriticalHit() == true end)

	local cur = zombie:getHealth()
	local pre = HP_CACHE[zombie]
	if pre == nil or cur > pre then pre = cur end

	PENDING[#PENDING + 1] = { z = zombie, p = wielder, w = weapon,
		pre = pre, crit = isCrit, t = RESOLVE_DELAY }
	if VERBOSE then
		log(string.format("hit queued (crit=%s, pre-hp=%.3f)", tostring(isCrit), pre))
	end
end)

local function resolve(entry)
	pcall(function()
		local p, z, w = entry.p, entry.z, entry.w
		if not p or p:isDead() then return end
		if z == nil or z:isDead() then return end

		-- 第一次攻击的实测伤害（引擎真实扣掉的血）
		local dmg = entry.pre - z:getHealth()
		if dmg <= 0.01 then dmg = DMG_FALLBACK end

		-- ★ 二段伤害比：品阶系统算出来的真值（基础 30% + 「灵动」词条累计，封顶 60%）
		local pct = fx("LingdongPct", w, SECOND_PCT)
		local extra = dmg * (pct / 100)
		if entry.crit then extra = extra * critMult(w) end

		local hp = z:getHealth()
		local after = math.max(0, hp - extra)
		local killed = false
		if after <= 0 then
			z:setHealth(0)
			z:Kill(p)
			killed = true
		else
			z:setHealth(after)
		end
		pcall(function() z:addRandomVisualDamages() end)
		pcall(function() z:setStaggerBack(true) end)
		log(string.format("second hit: first=%.2f crit=%s extra=%.2f, hp %.2f -> %.2f%s",
			dmg, tostring(entry.crit), extra, hp, after, killed and " (killed)" or ""))
	end)
end

safeEvent("OnTick", function()
	-- 每 10 tick 刷新命中前血量缓存（玩家 3 格内；同 Mashuo/Xiandeng 手法）
	cacheTick = cacheTick + 1
	if cacheTick % 10 == 0 then
		pcall(function()
			HP_CACHE = {}
			local p = getSpecificPlayer(0)
			if p == nil or p:isDead() then return end
			local w = p:getPrimaryHandItem()
			if w == nil or w:getFullType() ~= WEAPON_FULLTYPE then return end
			if not unlocked(w) then return end   -- 未解锁就别刷缓存（也用不上）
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

if VERBOSE then print("[Lingdong] loaded, weapon: " .. WEAPON_FULLTYPE
	.. " (every hit -> second damage " .. SECOND_PCT .. "%, crits multiply)") end
