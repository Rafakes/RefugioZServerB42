if WB_DAOKE_LOADED then return end
WB_DAOKE_LOADED = true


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
-- [刀客] v2  ——  柳叶刀 (Base.Liuyedao)
--
-- 2026-10-15 用户定案：柳叶刀特效重做。
--   原话：「柳叶刀[刀客] 你的攻击每次都会命中要害。使目标流血，每秒造成
--         少量伤害持续10秒。你对流血的敌人伤害提高20%」
--   旧版（10% 概率二连 + 剑气特效）整段删除：DaokeVFX.lua 与
--   media/textures/FX/daoke/{slash,slashr}/ 纹理一并删掉，不留痕迹。
--
-- 规则：
--   * 每次真实命中（"每次都会命中要害"，100%，无掷骰）⇒ 目标开始流血：
--     每秒 BLEED_DPS 点伤害（僵尸血量 0..1 标度），持续 BLEED_SECS 秒。
--   * ★★ 2026-10-16 用户要求：每一次流血跳伤都附带一次「被攻击后摇」
--     （setStaggerBack(true) + setHitTime —— 与引擎近战命中躯干时的做法一致）。
--   * 流血中的目标被柳叶刀命中 ⇒ 这一击的实测伤害再补 20%（延迟取差）。
--   * 流血伤害可杀死目标（setHealth(0) + Kill，归属攻击者）。
--   * 表键 = 僵尸对象（会话内有效；死亡/清空即移除，不落存档）。
--
-- ★★ 2026-10-16 接入品阶/词条系统（用户：「把其余锻造类武器全部加进词条系统」）：
--   · 门禁：优秀档 [刀客] 封印（tooltip「【未觉醒】击杀 0 / 50 后解锁「刀客」」），
--     精良(50 杀) 起生效 —— 判据 WB_RHT.lineUnlocked(w, fullType, 1)。
--   · 数值：流血时长与「对流血目标加成」不再写死，改读 WB_RHT.fxValue：
--     时长 = 10 秒 + 每次抽到「刀客」+1~2 秒；加成 = 20% + 每次抽到 +2~5%。
-- ============================================================================

local WEAPON_FULLTYPE = "Base.Liuyedao"
-- ★ [刀客] 是 tooltip 第 1 行（也是唯一一行），优秀档封印、精良起解锁
local LINE_INDEX    = 1

-- ★ 兜底值；真值来自 WB_RHT.FX（基础）+ OWN_AFFIX.Daoke（词条累计）
local BLEED_DPS    = 0.02   -- 每秒流血伤害（僵尸血量 0..1；10 秒共 0.2 = 少量）
local BLEED_STAGGER_TICKS = 8 -- 每次流血跳伤附带的受击硬直（tick），8 ≈ 0.13 秒
local BLEED_SECS   = 10     -- 流血持续时间（秒）
local DMG_BONUS    = 20     -- 对流血目标：实测伤害 +20%
local DMG_FALLBACK = 0.3    -- 补伤量不到实测伤害时的兜底值
local RESOLVE_DELAY = 8     -- 补伤延迟结算的 tick 数
local VERBOSE      = true

local function log(msg)
	if VERBOSE then print("[Daoke] " .. msg) end
end

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

-- ★ 品阶门禁（见文件头 2026-10-16 说明）
local function unlocked(w)
	if w == nil then return false end
	if WB_RHT ~= nil and type(WB_RHT.lineUnlocked) == "function" then
		local ok, r = pcall(WB_RHT.lineUnlocked, w, WEAPON_FULLTYPE, LINE_INDEX)
		return ok and r == true
	end
	return true
end

-- ★ 本命词条「刀客」换算
local function fx(name, w, fallback)
	if WB_RHT ~= nil and type(WB_RHT.fxOfWeapon) == "function" then
		local ok, v = pcall(WB_RHT.fxOfWeapon, name, w)
		if ok and type(v) == "number" and v > 0 then return v end
	end
	return fallback
end

-- 流血表：[zombie] = { left = 剩余秒数, p = 攻击者 }
local BLEED = {}
-- 补伤队列：对流血目标的命中，8 tick 后按实测掉血补 20%
local HP_CACHE = {}
local PENDING  = {}
local cacheTick = 0

local function stopBleed(z, why)
	BLEED[z] = nil
	if VERBOSE then log("bleed stop (" .. tostring(why) .. ")") end
end

--------------------------------------------------------------------------
-- 命中：上流血 + （已在流血则）排队补伤
--------------------------------------------------------------------------

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
	if not weapon or not zombie or not wielder then return end
	if not instanceof(wielder, "IsoPlayer") then return end
	if not instanceof(zombie, "IsoZombie") then return end
	if wielder:getVehicle() then return end
	if zombie:isDead() then return end
	-- ★ 只认真实挥砍（推搡/踩踏/擒抓传 Base.BareHands）：weapon + 主手两边对
	local wft = nil
	pcall(function() wft = weapon:getFullType() end)
	if wft ~= WEAPON_FULLTYPE then return end
	local ph = wielder:getPrimaryHandItem()
	if not ph or ph:getFullType() ~= WEAPON_FULLTYPE then return end
	if not effectsOn() then return end
	-- ★ 品阶门禁：优秀档 [刀客] 还没解锁
	if not unlocked(ph) then return end

	-- ★ 数值（品阶系统）：流血时长吃「刀客」词条；加成同样吃词条
	local secs = fx("DaokeSecs", ph, BLEED_SECS)
	local pct  = fx("DaokeDmg",  ph, DMG_BONUS)

	-- ① 流血：每次命中刷新到满时长
	--    ★ 先记「命中前是否已在流血」：+20% 加成只认【已经流血中】的目标
	--    （首击只上流血不加成；从第二击起才有加成 —— 「对流血的敌人」的字面义）
	local wasBleeding = BLEED[zombie] ~= nil
	local b = BLEED[zombie]
	if b == nil then
		BLEED[zombie] = { left = secs, p = wielder }
		log("target starts bleeding (" .. BLEED_DPS .. "/s x " .. secs .. "s)")
	else
		b.left = secs
		b.p = wielder
	end

	-- ② 对（命中前已）流血目标：本击实测伤害 +pct%（pct 在这里定住，防结算途中改品阶）
	if wasBleeding then
		local cur = zombie:getHealth()
		local pre = HP_CACHE[zombie]
		if pre == nil or cur > pre then pre = cur end
		PENDING[#PENDING + 1] = { z = zombie, p = wielder, pre = pre, pct = pct, t = RESOLVE_DELAY }
	end
end)

local function resolveBonus(entry)
	pcall(function()
		local p, z = entry.p, entry.z
		if not p or p:isDead() then return end
		if z == nil or z:isDead() then return end
		if BLEED[z] == nil then return end          -- 流血已停（下同，不再补）

		local dmg = entry.pre - z:getHealth()
		if dmg <= 0.01 then dmg = DMG_FALLBACK end
		local pct = tonumber(entry.pct) or DMG_BONUS
		local extra = dmg * (pct / 100)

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
		log(string.format("bleed-bonus: first=%.2f +%.0f%% extra=%.2f, hp %.2f -> %.2f%s",
			dmg, pct, extra, hp, after, killed and " (killed)" or ""))
	end)
end

--------------------------------------------------------------------------
-- 每 tick：流血跳秒 + 补伤队列
--------------------------------------------------------------------------

local secAccum = 0

safeEvent("OnTick", function()
	-- 每 10 tick 刷新命中前血量缓存（玩家 3 格内）
	cacheTick = cacheTick + 1
	if cacheTick % 10 == 0 then
		pcall(function()
			HP_CACHE = {}
			local p = getSpecificPlayer(0)
			if p == nil or p:isDead() then return end
			local w = p:getPrimaryHandItem()
			if w == nil or w:getFullType() ~= WEAPON_FULLTYPE then return end
			if not unlocked(w) then return end   -- 未解锁就别刷缓存（用不上）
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

	-- 流血跳秒（每 60 tick = 1 秒）
	secAccum = secAccum + 1
	if secAccum >= 60 then
		secAccum = 0
		pcall(function()
			for z, b in pairs(BLEED) do
				local dead = false
				pcall(function() dead = z:isDead() end)
				if dead then
					BLEED[z] = nil
				else
					local hp = z:getHealth()
					local after = math.max(0, hp - BLEED_DPS)
					if after <= 0 then
						z:setHealth(0)
						z:Kill(b.p)
						BLEED[z] = nil
						log(string.format("bleed kill (hp was %.3f)", hp))
					else
						z:setHealth(after)
						-- ★★ 2026-10-16 用户要求：每一次流血伤害都让目标吃一次「被攻击后摇」。
						--   与引擎近战命中躯干时的做法逐字一致（CombatManager 在
						--   reaction == HitReaction.NONE 的分支里对 IsoZombie 调
						--   setStaggerBack(true)，AI 随即进 StaggerBackState 播受击动画）。
						--   setHitTime 顺手把硬直计时对齐，视觉上就是"挨了一下"。
						pcall(function() z:setStaggerBack(true) end)
						pcall(function() z:setHitTime(BLEED_STAGGER_TICKS) end)
						b.left = b.left - 1
						if b.left <= 0 then stopBleed(z, "expired") end
					end
				end
			end
		end)
	end

	-- 补伤队列
	if #PENDING > 0 then
		pcall(function()
			local keep = {}
			for i = 1, #PENDING do
				local e = PENDING[i]
				e.t = e.t - 1
				if e.t <= 0 then resolveBonus(e) else keep[#keep + 1] = e end
			end
			PENDING = keep
		end)
	end
end)

safeEvent("OnGameStart", function()
	BLEED = {}
	PENDING = {}
	HP_CACHE = {}
end)

if VERBOSE then print("[Daoke] loaded v2, weapon: " .. WEAPON_FULLTYPE
	.. string.format(" (base: bleed %.2f/s x %ds; +%d%% dmg to bleeding; gated by tier)",
		BLEED_DPS, BLEED_SECS, DMG_BONUS)) end
