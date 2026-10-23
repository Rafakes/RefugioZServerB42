--[[==========================================================================
    [浴血奋战]  ——  苗刀 (Base.Miaodao)

    ★★ 2026-10-16 用户定案【重做】：
       「苗刀特效重做、浴血奋战，半径6格内僵尸数量超过5
        （文字描述就写周围有敌人一定数量的时候你不会损失疲劳和耐力.
         此武器特效不可以抽，因为没有提升的价值。额外的次数给到词条池）」

    ⇒ 旧实现（10 秒内被僵尸打中 3 次 ⇒ 震慑 12 格 + 伤害×2 / 攻速×1.5 持续 20 秒）
      整段删除，换成一条纯粹的「环境压制」：

        手持苗刀时，若半径 6 格内的僵尸【超过 5 个】，
        你不会再损失疲劳（FATIGUE）与耐力（ENDURANCE）。

    ------------------------------------------------------------------------
    实现要点
    ------------------------------------------------------------------------
    ① 判定：每 SURROUND_CHECK 个 tick 扫一次 cell:getZombieList()，
       统计玩家半径 YuxueRadius 格内、未死亡的僵尸数；> YuxueNeed 即进入「被围」态。
       退出条件与进入条件分开（退出用 >= YuxueNeed，留一格迟滞，避免边界抖动）。
    ② 压制：进入被围态时给两个 stat 各拍一次「地板值」：
           FATIGUE   —— 越小越好 ⇒ 只许往下走（变好），往上涨就压回地板
           ENDURANCE —— 越大越好 ⇒ 只许往上走（变好），往下掉就顶回地板
       每一 tick 都对比一次（stat 的写入在引擎里是每帧结算的，所以必须每帧兜）。
       ★ 两个 stat 的方向必须分清：ENDURANCE = 剩余体力，越大越好；FATIGUE = 越累越大。
    ③ 不写武器字段：本特效不碰 maxDamage / baseSpeed，所以不需要 WB_ST_* 快照配合。
    ④ 旧档迁移：上一版往武器 modData 里写过 WB_YX_MAXD / MIND / BSPD（伤害/攻速增益快照）。
       若存档里还留着，读档时把它写回武器并清空 —— 防止「重做后伤害还停在被加强的数值上」。

    ------------------------------------------------------------------------
    品阶门禁
    ------------------------------------------------------------------------
    优秀档 [浴血奋战] 封印（tooltip「【未觉醒】击杀 0 / 50 后解锁「浴血奋战」」），
    精良(50 杀) 起生效 —— 判据 WB_RHT.lineUnlocked(w, fullType, 1)。
    本武器【不进 own 池】（纯机制型、无数值可涨）⇒ OWN_TICKETS 票回流通用词条池。
============================================================================]]

if WB_YUXUE_LOADED then return end
WB_YUXUE_LOADED = true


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

local WEAPON_FULLTYPE = "Base.Miaodao"
local LINE_INDEX      = 1

-- ★ 兜底值；真值来自 WB_RHT.FX（YuxueRadius / YuxueNeed）
local RADIUS_FALLBACK = 6     -- 判定半径（格）
local NEED_FALLBACK   = 5     -- 半径内僵尸【超过】这个数才生效（>5 即 >= 6）
local SURROUND_CHECK  = 10    -- 每 N tick 重扫一次周围僵尸
local VERBOSE         = true

local function log(msg)
	if VERBOSE then print("[Yuxue] " .. msg) end
end

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

-- ★ 品阶门禁（见文件头说明）
local function unlocked(w)
	if w == nil then return false end
	if WB_RHT ~= nil and type(WB_RHT.lineUnlocked) == "function" then
		local ok, r = pcall(WB_RHT.lineUnlocked, w, WEAPON_FULLTYPE, LINE_INDEX)
		return ok and r == true
	end
	return true
end

-- ★ 本命特效值（本特效已无数值可涨，这里只为让「判据」与 FX 表保持一致）
local function fx(name, w, fallback)
	if WB_RHT ~= nil and type(WB_RHT.fxOfWeapon) == "function" then
		local ok, v = pcall(WB_RHT.fxOfWeapon, name, w)
		if ok and type(v) == "number" and v > 0 then return v end
	end
	return fallback
end

--------------------------------------------------------------------------
-- 被围判定
--------------------------------------------------------------------------

local surrounded = false
local lastCount   = 0
local baseFatigue = nil    -- 疲劳地板：只许更小
local baseEndur   = nil    -- 耐力地板：只许更大

local function countZombiesAround(p, radius)
	local list = getCell() and getCell():getZombieList()
	if not list then return 0 end
	local px, py = p:getX(), p:getY()
	local r2 = radius * radius
	local n = 0
	local size = list:size()
	for i = 0, size - 1 do
		local z = list:get(i)
		if z ~= nil and not z:isDead() then
			local dx, dy = z:getX() - px, z:getY() - py
			if dx * dx + dy * dy <= r2 then n = n + 1 end
		end
	end
	return n
end

--------------------------------------------------------------------------
-- 疲劳 / 耐力压制
--------------------------------------------------------------------------

local function statOf(p, key)
	local st = p:getStats()
	if st == nil then return nil end
	return st:get(key)
end

local function setStat(p, key, v)
	local st = p:getStats()
	if st == nil then return end
	st:set(key, v)
end

local function enterSurround(p, n)
	surrounded = true
	if baseFatigue == nil then baseFatigue = statOf(p, CharacterStat.FATIGUE) end
	if baseEndur == nil   then baseEndur   = statOf(p, CharacterStat.ENDURANCE) end
	log(string.format("surrounded (%d zombies within radius) -> fatigue/endurance frozen", n))
end

local function exitSurround(why)
	if surrounded then log("no longer surrounded (" .. tostring(why) .. ") -> penalties restored") end
	surrounded = false
	baseFatigue = nil
	baseEndur = nil
end

-- 每 tick：只允许两个 stat 往「更好」的方向走
local function holdStats(p)
	if baseFatigue ~= nil then
		local cur = statOf(p, CharacterStat.FATIGUE)
		if type(cur) == "number" then
			if cur < baseFatigue then
				baseFatigue = cur                 -- 变好 ⇒ 地板跟着往下抬
			elseif cur > baseFatigue then
				setStat(p, CharacterStat.FATIGUE, baseFatigue)
			end
		end
	end
	if baseEndur ~= nil then
		local cur = statOf(p, CharacterStat.ENDURANCE)
		if type(cur) == "number" then
			if cur > baseEndur then
				baseEndur = cur                   -- 变好 ⇒ 天花板跟着往上抬
			elseif cur < baseEndur then
				setStat(p, CharacterStat.ENDURANCE, baseEndur)
			end
		end
	end
end

--------------------------------------------------------------------------
-- 旧档迁移：清掉上一版留下的武器字段快照（WB_YX_*）
--------------------------------------------------------------------------

local function migrateWeapon(w)
	if w == nil then return end
	local md = nil
	pcall(function() md = w:getModData() end)
	if md == nil or md.WB_YX_MAXD == nil then return end
	pcall(function() w:setMaxDamage(md.WB_YX_MAXD) end)
	pcall(function() w:setMinDamage(md.WB_YX_MIND) end)
	pcall(function() w:setBaseSpeed(md.WB_YX_BSPD) end)
	md.WB_YX_MAXD = nil
	md.WB_YX_MIND = nil
	md.WB_YX_BSPD = nil
	md.WB_ST_MAXD = nil
	md.WB_ST_MIND = nil
	md.WB_ST_BSPD = nil
	log("legacy WB_YX_* buff snapshot cleared")
end

--------------------------------------------------------------------------
-- 主循环
--------------------------------------------------------------------------

local tickAccum = 0
safeEvent("OnTick", function()
	tickAccum = tickAccum + 1

	if tickAccum % SURROUND_CHECK == 0 then
		pcall(function()
			local p = getSpecificPlayer(0)
			if p == nil or p:isDead() then
				exitSurround("no player/dead")
				return
			end
			local w = p:getPrimaryHandItem()
			local holding = false
			local radius, need = RADIUS_FALLBACK, NEED_FALLBACK
			if w ~= nil then
				local ok, ft = pcall(function() return w:getFullType() end)
				if ok and ft == WEAPON_FULLTYPE and unlocked(w) and effectsOn() then
					holding = true
					radius = fx("YuxueRadius", w, RADIUS_FALLBACK)
					need   = fx("YuxueNeed",   w, NEED_FALLBACK)
				end
			end
			if not holding then
				exitSurround("not wielding Miaodao")
				return
			end
			lastCount = countZombiesAround(p, radius)
			if surrounded then
				if lastCount < need then exitSurround("cleared") end   -- 迟滞：掉到 need 以下才解除
			else
				if lastCount > need then enterSurround(p, lastCount) end
			end
		end)
	end

	if surrounded then
		pcall(function()
			local p = getSpecificPlayer(0)
			if p ~= nil and not p:isDead() then holdStats(p) end
		end)
	end
end)

safeEvent("OnGameStart", function()
	pcall(function()
		local p = getSpecificPlayer(0)
		if p ~= nil then migrateWeapon(p:getPrimaryHandItem()) end
	end)
	exitSurround("game start")
	lastCount = 0
end)

if VERBOSE then print("[Yuxue] v3 loaded, weapon: " .. WEAPON_FULLTYPE
	.. " (no fatigue/endurance loss while " .. NEED_FALLBACK .. "+ zombies within "
	.. RADIUS_FALLBACK .. " tiles; gated by tier)") end
