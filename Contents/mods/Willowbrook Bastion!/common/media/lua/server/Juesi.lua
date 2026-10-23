--[[==========================================================================
    [决死]  ——  陌刀 (Base.Modao)

    ★★ 2026-10-16 用户定案【重做】：
       「陌刀的决死特效重做。你不会因为恐惧，受伤疼痛而造成攻速与伤害降低。
        （意思就是你可以受伤，可以恐惧，但是不会降低攻速和伤害。
         此武器特效不可以抽，因为没有提升的价值。额外的次数给到词条池）」

    ⇒ 旧的「血量 <25% 击倒 5 格 + 10 分钟生命冻结」整段删除（含 ACTIVE/LAST_END/
      snapshot/freeze/knockDownAround），换成下面两条「取消惩罚」的实现。

    ------------------------------------------------------------------------
    一、攻速：引擎的「手臂受伤 ⇒ 挥砍变慢」是怎么来的（反编译实证）
    ------------------------------------------------------------------------
    IsoGameCharacter.calculateCombatSpeed() 里有一项
        combatSpeed ×= getArmsInjurySpeedModifier()
    而 getArmsInjurySpeedModifier()（88 字节，逐条解码）=
        1.0 − Σ calculateInjurySpeed(part, true)   over { Hand_R, ForeArm_R, UpperArm_R }
    再往下看 IsoGameCharacter.calculateInjurySpeed(part, bool)（333 字节）：
        它的输入只有 BodyPart 上的四种【受伤速度修正】
            getScratchSpeedModifier / getCutSpeedModifier /
            getBurnSpeedModifier  / getDeepWoundSpeedModifier
        （Foot_L/Foot_R 才会额外读 fracture/stitch/bite/glass 那一段；
         手臂部位直接走完这四个修正就返回）。
    ⇒ 只要把这四个修正在这三条手臂部位上归零，getArmsInjurySpeedModifier() 就恒为 1.0，
      「受伤 ⇒ 掉攻速」自然消失。**受伤本身（伤口/流血/疼痛）完全保留**。
      卸下陌刀 / 关特效 / 读档时把原值写回（见 restoreInjurySpeed）。

    ------------------------------------------------------------------------
    二、伤害：引擎的「疼痛 ⇒ 伤害降低」是怎么来的（反编译实证）
    ------------------------------------------------------------------------
    CombatManager.attackCollisionCheck 的字节码（本次逐条核对）：
        if (!weapon.isRanged()) {
            if (isAimAtFloor() && isDoShove()) {
                legPain = Σ BodyPart[UpperLeg_L .. Foot_R].getPain()
                if (legPain > 10) dmgMod /= PZMath.clamp(legPain / 10, 1, 64);
            } else {
                armPain = Σ BodyPart[Hand_L .. UpperArm_R].getPain()
                if (armPain > 10) dmgMod /= PZMath.clamp(armPain / 10, 1, 64);
            }
        }
    （另有一处 MoodlesUI.wiggle(PAIN/INJURED)，只是让图标抖一下，与数值无关。）
    ⇒ 疼痛惩罚是**乘除关系**：被惩罚后的伤害 = 原伤害 / factor，factor = clamp(painSum/10, 1, 64)。

    疼痛值本身无法下调（BodyPart.getPain() 是由 scratchTime/cutTime… 等伤口计时**派生**出来的
    只读量，没有 setPain），所以我们走**命中后补偿**：
        在 OnHitZombie 记下引擎会用的 factor（按上面完全相同的条件与部位集合算），
        8 tick 后取「实测掉血」dmg，把 dmg × (factor − 1) 补回去。
    这样「显示/生效」都对齐引擎，且不会动玩家的疼痛与伤口状态。

    ------------------------------------------------------------------------
    三、恐惧
    ------------------------------------------------------------------------
    引擎里 PANIC / STRESS 只通过 getMoodlesPenalty() 影响**命中率**，
    calculateCombatSpeed 与 attackCollisionCheck 里都没有恐慌项 ⇒
    「恐惧」本来就不会降低攻速与伤害，无需处理（也不去动玩家的恐慌状态）。

    ------------------------------------------------------------------------
    四、品阶门禁
    ------------------------------------------------------------------------
    优秀档 [决死] 封印（tooltip「【未觉醒】击杀 0 / 50 后解锁「决死」」），精良(50 杀) 起生效。
    本武器【不进 own 池】（纯机制型、无数值可涨）⇒ 腾出的 OWN_TICKETS 票回流通用词条池。
============================================================================]]

if WB_JUESI_LOADED then return end
WB_JUESI_LOADED = true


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

local WEAPON_FULLTYPE = "Base.Modao"
local LINE_INDEX     = 1

local RESOLVE_DELAY  = 8        -- 命中后多少 tick 取「实测掉血」（与其他特效脚本一致）
local PAIN_FREE      = 10       -- 引擎的免罚阈值（>10 才开罚）
local PAIN_CAP       = 64       -- 引擎的封顶除数
local VERBOSE        = true

-- 引擎 getArmsInjurySpeedModifier() 只看右臂这三节
local SPEED_PARTS = { "Hand_R", "ForeArm_R", "UpperArm_R" }
-- 引擎的疼痛求和范围（对应字节码里的 ToIndex(Hand_L) .. ToIndex(UpperArm_R)）
local ARM_PARTS   = { "Hand_L", "Hand_R", "ForeArm_L", "ForeArm_R", "UpperArm_L", "UpperArm_R" }
-- 引擎的推搡落地求和范围（ToIndex(UpperLeg_L) .. ToIndex(Foot_R)）
local LEG_PARTS   = { "UpperLeg_L", "UpperLeg_R", "LowerLeg_L", "LowerLeg_R", "Foot_L", "Foot_R" }

local function log(msg)
	if VERBOSE then print("[Juesi] " .. msg) end
end

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

-- ★ 品阶门禁
local function unlocked(w)
	if w == nil then return false end
	if WB_RHT ~= nil and type(WB_RHT.lineUnlocked) == "function" then
		local ok, r = pcall(WB_RHT.lineUnlocked, w, WEAPON_FULLTYPE, LINE_INDEX)
		return ok and r == true
	end
	return true
end

--------------------------------------------------------------------------
-- 部位取值（两条路兜底：getBodyPart(type) → getBodyParts():get(type:index())）
--------------------------------------------------------------------------

local function partOf(p, pt)
	if p == nil or pt == nil then return nil end
	local part = nil
	local ok = pcall(function() part = p:getBodyDamage():getBodyPart(pt) end)
	if ok and part ~= nil then return part end
	pcall(function()
		local bd = p:getBodyDamage()
		if bd == nil then return end
		local list = bd:getBodyParts()
		if list == nil then return end
		part = list:get(pt:index())
	end)
	return part
end

local function partNamed(p, name)
	local pt = nil
	pcall(function() pt = BodyPartType[name] end)
	if pt == nil then return nil end
	return partOf(p, pt)
end

--------------------------------------------------------------------------
-- 一、攻速：把手臂的四种「受伤速度修正」归零（连带原值快照）
--------------------------------------------------------------------------

local SAVED = {}      -- [部位名] = { scratch, cut, burn, dw }
local activeSpeed = false

local function applyNoInjurySpeed(p)
	local touched = false
	for i = 1, #SPEED_PARTS do
		local name = SPEED_PARTS[i]
		local part = partNamed(p, name)
		if part ~= nil then
			local rec = SAVED[name]
			if rec == nil then
				rec = {}
				pcall(function() rec.scratch = part:getScratchSpeedModifier() end)
				pcall(function() rec.cut     = part:getCutSpeedModifier() end)
				pcall(function() rec.burn    = part:getBurnSpeedModifier() end)
				pcall(function() rec.dw      = part:getDeepWoundSpeedModifier() end)
				SAVED[name] = rec
			end
			pcall(function() part:setScratchSpeedModifier(0) end)
			pcall(function() part:setCutSpeedModifier(0) end)
			pcall(function() part:setBurnSpeedModifier(0) end)
			pcall(function() part:setDeepWoundSpeedModifier(0) end)
			touched = true
		end
	end
	if touched and not activeSpeed then
		activeSpeed = true
		log("injury speed penalty suppressed (arm swing speed stays normal)")
	end
end

local function restoreInjurySpeed(p)
	if not activeSpeed then SAVED = {} ; return end
	activeSpeed = false
	if p ~= nil then
		for i = 1, #SPEED_PARTS do
			local name = SPEED_PARTS[i]
			local rec = SAVED[name]
			local part = partNamed(p, name)
			if rec ~= nil and part ~= nil then
				if rec.scratch ~= nil then pcall(function() part:setScratchSpeedModifier(rec.scratch) end) end
				if rec.cut     ~= nil then pcall(function() part:setCutSpeedModifier(rec.cut) end) end
				if rec.burn    ~= nil then pcall(function() part:setBurnSpeedModifier(rec.burn) end) end
				if rec.dw      ~= nil then pcall(function() part:setDeepWoundSpeedModifier(rec.dw) end) end
			end
		end
		log("injury speed modifiers restored")
	end
	SAVED = {}
end

--------------------------------------------------------------------------
-- 二、伤害：算引擎的疼痛惩罚系数（条件与部位集合逐字对齐 attackCollisionCheck）
--------------------------------------------------------------------------

local function painSum(p, names)
	local sum = 0
	for i = 1, #names do
		local part = partNamed(p, names[i])
		if part ~= nil then
			local ok, v = pcall(function() return part:getPain() end)
			if ok and type(v) == "number" then sum = sum + v end
		end
	end
	return sum
end

-- 返回引擎本次会用的除数（1 = 不惩罚）
local function painDivisor(p, weapon)
	if p == nil or weapon == nil then return 1 end
	local ranged = nil
	pcall(function() ranged = weapon:isRanged() end)
	if ranged == true then return 1 end

	local aimFloor, doShove = false, false
	pcall(function() aimFloor = p:isAimAtFloor() == true end)
	pcall(function() doShove = p:isDoShove() == true end)

	local sum
	if aimFloor and doShove then
		sum = painSum(p, LEG_PARTS)     -- 推搡落地 ⇒ 引擎改看腿
	else
		sum = painSum(p, ARM_PARTS)
	end
	if sum <= PAIN_FREE then return 1 end
	local f = sum / PAIN_FREE
	if f < 1 then f = 1 end
	if f > PAIN_CAP then f = PAIN_CAP end
	return f
end

local PENDING = {}

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
	if not weapon or not zombie or not wielder then return end
	if not instanceof(wielder, "IsoPlayer") then return end
	if not instanceof(zombie, "IsoZombie") then return end
	if wielder:getVehicle() then return end
	if zombie:isDead() then return end
	-- ★ 只认【真实挥砍】（推搡/踩踏/擒抱时 weapon 参数是 Base.BareHands）：weapon + 主手两边对
	local wft = nil
	pcall(function() wft = weapon:getFullType() end)
	if wft ~= WEAPON_FULLTYPE then return end
	local ph = wielder:getPrimaryHandItem()
	if ph == nil then return end
	local okf, ft = pcall(function() return ph:getFullType() end)
	if not okf or ft ~= WEAPON_FULLTYPE then return end
	if not effectsOn() then return end
	if not unlocked(ph) then return end

	local div = painDivisor(wielder, ph)
	if div <= 1 then return end            -- 本来就没被罚 ⇒ 不用排队

	-- ★ OnHitZombie 在 super.Hit 之前触发 ⇒ 此刻读到的是【受伤前】血量
	local pre = nil
	pcall(function() pre = zombie:getHealth() end)
	if type(pre) ~= "number" then return end

	PENDING[#PENDING + 1] = { z = zombie, p = wielder, pre = pre, div = div, t = RESOLVE_DELAY }
	if VERBOSE then
		log(string.format("pain penalty detected (x%.2f), compensation queued", div))
	end
end)

local function resolveCompensation(entry)
	pcall(function()
		local p, z = entry.p, entry.z
		if p == nil or p:isDead() then return end
		if z == nil or z:isDead() then return end

		local dmg = entry.pre - z:getHealth()
		if dmg <= 0.01 then return end

		local div = tonumber(entry.div) or 1
		local extra = dmg * (div - 1)
		if extra <= 0 then return end

		local hp = z:getHealth()
		local after = hp - extra
		if after <= 0 then
			z:setHealth(0)
			z:Kill(p)
		else
			z:setHealth(after)
		end
		z:addRandomVisualDamages()
		if VERBOSE then
			log(string.format("pain compensation: dmg %.2f x%.2f -> extra %.2f (hp %.2f -> %.2f)",
				dmg, div, extra, hp, math.max(0, after)))
		end
	end)
end

--------------------------------------------------------------------------
-- 主循环：攻速压制（手持陌刀才算）+ 补偿队列
--------------------------------------------------------------------------

local tickAccum = 0
safeEvent("OnTick", function()
	tickAccum = tickAccum + 1

	-- ① 攻速压制：每 5 tick 检查一次持械状态
	if tickAccum % 5 == 0 then
		pcall(function()
			local p = getSpecificPlayer(0)
			if p == nil or p:isDead() then
				restoreInjurySpeed(nil)
				return
			end
			local w = p:getPrimaryHandItem()
			local holding = false
			if w ~= nil then
				local ok, ft = pcall(function() return w:getFullType() end)
				holding = (ok and ft == WEAPON_FULLTYPE and unlocked(w) and effectsOn())
			end
			if holding then
				applyNoInjurySpeed(p)
			else
				restoreInjurySpeed(p)
			end
		end)
	end

	-- ② 疼痛伤害补偿队列
	if #PENDING > 0 then
		pcall(function()
			local keep = {}
			for i = 1, #PENDING do
				local e = PENDING[i]
				e.t = e.t - 1
				if e.t <= 0 then resolveCompensation(e) else keep[#keep + 1] = e end
			end
			PENDING = keep
		end)
	end
end)

--------------------------------------------------------------------------
-- 复原：读档 / 特效开关关闭 / 换人 ⇒ 把手臂速度修正写回
--------------------------------------------------------------------------

safeEvent("OnGameStart", function()
	pcall(function() restoreInjurySpeed(getSpecificPlayer(0)) end)
	PENDING = {}
end)

if Events.OnCreatePlayer then
	safeEvent("OnCreatePlayer", function()
		pcall(function() restoreInjurySpeed(nil) end)
		PENDING = {}
	end)
end

if VERBOSE then print("[Juesi] v3 loaded, weapon: " .. WEAPON_FULLTYPE
	.. " (no pain damage penalty / no arm-injury attack-speed penalty; gated by tier)") end
