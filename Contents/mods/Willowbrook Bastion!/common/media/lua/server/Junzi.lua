--[[==========================================================================
    君子 · 八面汉剑  (Base.Taishanbaohuan)

    ★★ 注意：八面汉剑的脚本名是 Taishanbaohuan（ItemName: "八面汉剑"）。
       `Base.Hanjian` 是另一把剑 —— **秦皇剑**（[王道]/[威凤]/[高贵]，Shockwave.lua）。
       两者是不同的武器，特效互不相干。

    ------------------------------------------------------------------------
    ★★ 2026-10-16 用户定案【重做】：
       「八面汉剑有点怪怪的，我要的效果就是原版僵尸被伤到腿 不能走路和奔跑 那种效果
        （此武器特效不可以抽，因为没有提升的价值。额外的次数给到词条池）」

    ⇒ 效果 = 僵尸腿废 ⇒ 不能走路、不能奔跑，只能爬行。

    ------------------------------------------------------------------------
    ★★ 2026-10-16 晚【修 · 用户报「爬都不能爬」】：
       初版手搓 setCrawler(true) / doCrawlerSpeed(1) / knockDown(true) ⇒ 僵尸趴着没速度没动画。
       改成「只写状态位、转爬交回引擎」（setBecomeCrawler + setCanWalk）。

    ★★ 2026-10-16 夜【再修 · 用户报「不能把僵尸变成爬尸了」】：
       上一版只写意图标记，而引擎那条转爬链路要求僵尸先【倒地】进 ZombieOnGroundState，
       实战里几乎等不到 ⇒ 僵尸照常走路。
       ⇒ 现在改用【原版自己的入口 z:toggleCrawling()】（见 crippleLegs 注释与下方长注释），
         再用 setCanWalk(false) 把爬行状态锁死（shouldGetUpFromCrawl 会因 canWalk=false 直接 false）。

    ------------------------------------------------------------------------
    为什么要「一次性打标记 + 每 N tick 重申」，而不是打完那一下就不管
    ------------------------------------------------------------------------
    为什么要「一次性生效 + 每 N tick 重申」，而不是打完那一下就不管
    ------------------------------------------------------------------------
    · 爬行状态（crawling）与 canWalk 平时不会被 AI 自己改回去；
      但 `resetForReuse()`（僵尸对象池复用）会把僵尸重置成「能走 + 不爬」
      ⇒ 会「原地复活」成普通僵尸，所以按过期时间重申一次。
    · 重申做同样两件事：不在爬行就 toggleCrawling()、并补 setCanWalk(false)。
      （canWalk=false 的爬尸不会被 shouldGetUpFromCrawl 放起来，所以状态是稳的。）
    · 重申间隔取 10 tick，既压得住状态漂移，也不会每帧刷 Java 调用。

    ------------------------------------------------------------------------
    品阶门禁（2026-10-16 接入品阶/词条系统）
    ------------------------------------------------------------------------
    · 优秀档 [君子] 封印（tooltip「【未觉醒】击杀 0 / 50 后解锁「君子」」），
      精良(50 杀) 起生效 —— 判据 WB_RHT.lineUnlocked(w, fullType, 1)。
    · 本武器【不进 own 池】：君子是纯机制型（命中即废腿），没有任何数值区间可以
      随词条往上走 ⇒ 只吃品阶 + 通用词条。腾出的 OWN_TICKETS 票自动回流通用池。
============================================================================]]

if WB_JZ_LOADED then return end
WB_JZ_LOADED = true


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

local WEAPON_FULLTYPE = "Base.Taishanbaohuan"
-- ★ [君子] 是 tooltip 第 1 行（也是唯一一行），优秀档封印、精良起解锁
local LINE_INDEX     = 1

local CRIPPLE_MS     = 600000    -- 断腿压制的维持时长（每击重新计时；10 分钟足够打完一场）
local REASSERT_TICKS = 10        -- 每 10 tick 重申一次断腿状态
local DEBUG          = false

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

-- ★ 品阶门禁（见上方说明）
local function unlocked(w)
	if w == nil then return false end
	if WB_RHT ~= nil and type(WB_RHT.lineUnlocked) == "function" then
		local ok, r = pcall(WB_RHT.lineUnlocked, w, WEAPON_FULLTYPE, LINE_INDEX)
		return ok and r == true
	end
	return true
end

if DEBUG then print("[Junzi] loaded, weapon: " .. WEAPON_FULLTYPE .. " (leg-cripple, gated by tier)") end

--------------------------------------------------------------------------
-- 断腿：z:toggleCrawling() 转爬（原版入口）+ setCanWalk(false) 锁死
--------------------------------------------------------------------------

local function crippleLegs(z, firstTime)
	if z == nil then return end
	if z:isDead() then return end
	-- ① 转爬：调用【原版自己的入口】toggleCrawling()
	--    反编译实证 IsoZombie.toggleCrawling()V（crawling==false 分支）：
	--        setCrawler(true) → setOnFloor(true) → DoZombieStats() → walkVariant = "ZombieWalk"
	--    ★ 这一串才是「真·变爬尸」：爬行标志 + 落地 + 重算僵尸属性 + 爬行动画变体。
	--    原版自己的调试菜单也是这么切的（media/lua/client/DebugUIs/DebugContextMenu.lua:
	--    OnSelectedZombieToggleCrawling → zombie:toggleCrawling()）。
	--    ★★ 我们前两版都错在「手写这套」：
	--      v1 只写 setCrawler(true)  → 漏掉 setOnFloor / DoZombieStats / walkVariant
	--                                ⇒ 僵尸趴着但没速度没动画（第五轮「爬都不能爬」）；
	--      v2 只写 setBecomeCrawler(true) → 那只是「躺地上时别爬起来」的开关，引擎要等它
	--          【自己倒地】才在 ZombieOnGroundState.execute() 里转爬，而倒地依赖
	--          shouldBecomeCrawler 的 1/30 随机 + 必须先被击倒 ⇒ 实战里几乎不转
	--          ⇒ 僵尸照常走路（第六轮报障）。
	--    注意 toggleCrawling 是「开关」：已在爬行时再调会把它扶起来 ⇒ 必须先判 isCrawling。
	if not z:isCrawling() then
		pcall(function() z:toggleCrawling() end)
	end
	-- ② 腿废：不能走路、不能奔跑。
	--    ★ 这一步同时把爬行状态【锁死】：反编译实证 IsoZombie.shouldGetUpFromCrawl()Z
	--        41: isCrawling()Z → if (!isCrawling()) return false;
	--        50: isCanWalk()Z → if (!isCanWalk())  return false;
	--      ⇒ canWalk=false 的爬尸永远不会爬起来 ⇒ 不用反复重申也能保持"只能爬"。
	pcall(function() z:setCanWalk(false) end)
	if firstTime then
		-- ③ 爬行类型 1 = 普通爬尸
		pcall(function() z:setCrawlerType(1) end)
	end
end

--[[ ★★ 2026-10-16 用户报障【第三修】：僵尸「不能把它变成爬尸了」
    第六轮我按「只写状态位，别抢引擎的活」把代码收成 setBecomeCrawler(true) + setCanWalk(false)。
    结果反而【完全不转爬】——原因是「转爬」在引擎里只有一条路：
      · setBecomeCrawler(true) 只是【意图标记】，唯一消费者在
        zombie/ai/states/ZombieOnGroundState.enter()（`if (isBecomeCrawler()) return;`
        —— 表示"躺地上别爬起来"）；
        真正把僵尸变成爬尸的是 ZombieOnGroundState.execute()：
            if (isBecomeCrawler()) {
                if (isBeingSteppedOn() || isUnderVehicle()) return;
                setCrawler(true); setCanWalk(false); setReanimate(true); setBecomeCrawler(false);
            }
      · 也就是说：必须先【倒地】进入 OnGroundState，引擎才会转爬；
        而「倒地」在实战里来自 shouldBecomeCrawler() 的 Rand.NextBool(30)（1/30 随机）
        + 必须先被击倒 ⇒ 我们只写标记根本等不到那一天，僵尸照常走路。
      · 而 shouldBecomeCrawler() 的完整分支（反编译）：
        ① isBecomeCrawler() → true    ② isCrawling() → false
        ③ Core.lastStand / isDead / isCloseKilled → false
        ④ 玩家按住推搡且没瞄地面 → false
        ⑤ 默认 1/30；瞄地面+推搡时 1/15（打腿倒地时 1/7）

    ⇒ 正解 = 直接用原版封装好的 toggleCrawling()（它把 setCrawler + setOnFloor +
      DoZombieStats + walkVariant="ZombieWalk" 一次做完），再用 setCanWalk(false) 锁死不许起身。
      结构断言见 outputs/tmp_verify/junzi_crawl_test.py，防止再写回「手搓状态位」或「只写意图」。
--]]

--------------------------------------------------------------------------
-- 状态表：[zombie] = 过期时间戳
--------------------------------------------------------------------------

local CRIPPLED = {}

--------------------------------------------------------------------------
-- 事件
--------------------------------------------------------------------------

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
	if zombie == nil or wielder == nil then return end
	if not instanceof(wielder, "IsoPlayer") then return end
	if not instanceof(zombie, "IsoZombie") then return end
	if wielder:getVehicle() then return end
	if zombie:isDead() then return end
	-- ★ 只认【真实挥砍】：推搡 / 踩踏 / 擒抱时引擎给 `weapon` 传 Base.BareHands
	-- （IsoLivingCharacter.getAttackingWeapon()：isDoHandToHandAttack() ⇒ bareHands），
	-- 只用"手里握着什么"会被推搡骗到，所以 weapon 参数与手里物品都要对。
	local wft = nil
	pcall(function() wft = weapon:getFullType() end)
	if wft ~= WEAPON_FULLTYPE then return end
	local ph = wielder:getPrimaryHandItem()
	if ph == nil then return end
	local ok, ft = pcall(function() return ph:getFullType() end)
	if not ok or ft ~= WEAPON_FULLTYPE then return end
	if not effectsOn() then return end
	-- ★ 品阶门禁：优秀档 [君子] 还没解锁
	if not unlocked(ph) then return end

	CRIPPLED[zombie] = getTimestampMs() + CRIPPLE_MS
	pcall(crippleLegs, zombie, true)   -- firstTime=true：这一次连爬行类型与趴下一起设

	if DEBUG then print("[Junzi] hit: legs crippled (canWalk=false)") end
end)

local tickAccum = 0
safeEvent("OnTick", function()
	tickAccum = tickAccum + 1
	if tickAccum < REASSERT_TICKS then return end
	tickAccum = 0

	local now = getTimestampMs()
	for z, t in pairs(CRIPPLED) do
		if now > t or z:isDead() then
			CRIPPLED[z] = nil
		else
			-- 重申只补两个状态位（腿仍废、仍该爬）；爬行类型/趴下已经在首次设过，
			-- 不再重复写 —— 那两步只在"第一次命中"时做一次即可（见 crippleLegs 注释）。
			pcall(crippleLegs, z, false)
		end
	end
end)

-- 读档 / 换人清账（会话内状态，不入存档）
if Events.OnGameStart then
	safeEvent("OnGameStart", function() CRIPPLED = {} end)
end
if Events.OnCreatePlayer then
	safeEvent("OnCreatePlayer", function() CRIPPLED = {} end)
end
