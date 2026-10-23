if WB_SHOTGUNSPREAD_LOADED then return end
WB_SHOTGUNSPREAD_LOADED = true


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

--[[
  WB_ShotgunSpread —— Type 97-1 泵动霰弹枪的「正面扇形」补伤 + 「穿透」（2026-10-16 第四版）

  前提：脚本 weapon_scripts.txt 里这一把已经补上 ProjectileSpread = 1.0
    ⇒ 引擎自己会把 9 颗弹丸铺开，命中列表里直接就是多只僵尸（真·散射）。
    本脚本负责两件事：
      ① 扇形补差：把扇形里【没被任何弹丸打中】的僵尸也吃掉伤害；
      ② 穿透：弹丸穿过被打中的僵尸，继续打它【正后方同一条线】上的僵尸（本枪最多再穿 2 只）。

  四版演进：
    一版：以「被弹丸命中的僵尸」为圆心溅射周围 3 只，各 50% 伤（不看朝向 ⇒ 打背后也算，废弃）。
    二版：以玩家正面扇形取最多 5 只、前 3 只满伤、其余递减；但（a）当时引擎散射是坏的
          （脚本缺 ProjectileSpread ⇒ 一次只命中 1 只），（b）「一命中就立刻补伤害」，
          引擎若同时命中多只就会触发多次事件 ⇒ 可能对同一只重复补刀。
    三版：先把【同一枪】里所有被弹丸命中的僵尸收集起来（合并窗口 RETRIGGER_MS），
          等弹丸结算完（RESOLVE_MS）再统一补扇形伤害，并且【跳过已被弹丸打中的那些】
          ⇒ 不重复计伤；扇形里前 3 个没被弹丸命中的吃满伤，第 4/5 个按 FALLOFF 递减。
    四版：加穿透 —— 用户 2026-10-16：「霰弹枪能不能在这个基础给个穿透，最多穿 2 个僵尸」。
          判据 = 把候选僵尸相对【被命中者】的位移投影到开火方向：纵向 > 0（在前面）
          且横向偏移 <= PIERCE_WIDTH（在同一条线上），按纵向距离由近到远最多穿 PIERCE_MAX 只，
          伤害每穿一层 ×PIERCE_FALLOFF。★ 穿透名额是【按枪】算的（本枪一共最多再穿 2 只），
          且被穿到的僵尸会登记进命中集合 ⇒ 扇形补伤会跳过它，绝不重复计伤。

  引擎事实（字节码确认）：近战与枪械的命中走同一条链
    PlayerHitZombie → PlayerHitCharacter.processHits（遍历命中列表）
    → WeaponHit.process → IsoZombie.Hit → 触发 Events.OnHitZombie。
    所以霰弹枪的每一只弹丸命中都会各触发一次 OnHitZombie（同一枪里多次）。
]]

local WEAPON_FULLTYPE  = "Base.Type 97-1 Pump Shotgun"

local RANGE             = 3.0   -- 扇形半径（格）
local HALF_ANGLE_DEG    = 30.0  -- 扇形半角（度），正面 ±30°
local MAX_TARGETS       = 5     -- 扇形里最多看几个（含已被弹丸命中的）
local FULL_DAMAGE_COUNT = 3     -- 补伤时前 N 个吃满伤害
local FALLOFF           = 0.5   -- 满伤之后每多一个目标 ×FALLOFF（第 4 个 50%，第 5 个 25%）
local RETRIGGER_MS      = 400   -- 同一枪的判定窗口（这之内的命中都算同一枪）
local RESOLVE_MS        = 120   -- 收集完弹丸命中后，再等这么久统一补扇形伤害

-- ★★ 穿透参数（2026-10-16 第四版；用户：「最多穿 2 个僵尸」）
local PIERCE_MAX        = 2     -- 本枪最多【再穿】几只（= 一条线上最多命中 1 + 2 = 3 只）
local PIERCE_WIDTH      = 0.55  -- 判定「同一条线」的横向半宽（格）
local PIERCE_RANGE      = 4.5   -- 穿透搜索的最大纵向距离（格，比扇形远一点）
local PIERCE_FALLOFF    = 0.65  -- 每多穿一层 ×这个系数（第 1 只穿透 65%，第 2 只 42%）

-- [IsoPlayer] = { t = 开火时刻, weapon = 武器, hits = { [IsoZombie] = true }, done = 是否已补伤,
--                 pierced = 本枪已经穿透了几只 }
local shots = {}

-- 正面扇形内挑选目标：按距离从近到远排序，最多取 MAX_TARGETS 个
local function pickTargets(wielder, zx, zy)
	local fx, fy = 0.0, 0.0
	pcall(function()
		local v = wielder:getForwardDirection()
		if v ~= nil then fx, fy = v:getX(), v:getY() end
	end)
	local fl = math.sqrt(fx * fx + fy * fy)
	if fl <= 0.0001 then return nil end          -- 没有朝向（极少见）就不结算
	fx, fy = fx / fl, fy / fl

	local cosLimit = math.cos(math.rad(HALF_ANGLE_DEG))
	local r2 = RANGE * RANGE

	local cell = getCell()
	local objects = cell and cell:getZombieList()
	if not objects then return nil end

	local list = {}
	for i = 0, objects:size() - 1 do
		local obj = objects:get(i)
		if obj and instanceof(obj, "IsoZombie") and not obj:isDead() then
			local dx, dy = obj:getX() - zx, obj:getY() - zy
			local d2 = dx * dx + dy * dy
			if d2 <= r2 and d2 > 0.0001 then
				local d = math.sqrt(d2)
				-- 点积判夹角：cosθ = (d·f)/|d| （f 已归一化）
				local cosA = (dx * fx + dy * fy) / d
				if cosA >= cosLimit then
					list[#list + 1] = { z = obj, d = d }
				end
			end
		end
	end

	-- 插入排序（按距离升序）
	for i = 2, #list do
		local cur = list[i]
		local j = i - 1
		while j >= 1 and list[j].d > cur.d do
			list[j + 1] = list[j]
			j = j - 1
		end
		list[j + 1] = cur
	end

	-- 截取最多 MAX_TARGETS 个
	local out = {}
	for i = 1, math.min(#list, MAX_TARGETS) do out[i] = list[i].z end
	return out
end

local function applyDamage(z, dmg, wielder)
	local after = z:getHealth() - dmg
	if after <= 0 then
		z:setHealth(0)
		z:Kill(wielder)
	else
		z:setHealth(after)
	end
	pcall(function() z:addRandomVisualDamages() end)
	pcall(function() z:setStaggerBack(true) end)
end

-- 扇形补伤：跳过本枪已经被弹丸打中的僵尸（hitSet），避免重复计伤
local function fanDamage(wielder, weapon, hitSet)
	if weapon == nil then return end
	local targets = pickTargets(wielder, wielder:getX(), wielder:getY())
	if targets == nil or #targets == 0 then return end

	local full = weapon:getMaxDamage() or 2.4
	local applied = 0
	for i = 1, #targets do
		local z = targets[i]
		if not hitSet[z] then
			applied = applied + 1
			-- 前 FULL_DAMAGE_COUNT 个满伤，之后每多一个 ×FALLOFF 递减
			--   （不用 math.pow：Kahlua 的 math 库不保证有它，累乘最稳）
			local frac = 1.0
			for _ = FULL_DAMAGE_COUNT + 1, applied do frac = frac * FALLOFF end
			applyDamage(z, full * frac, wielder)
		end
	end
end

-- ★★ 穿透（第四版）：弹丸穿过被打中的僵尸，继续打它正后方同一条线上的僵尸。
--   判据（把候选相对「被命中者」的位移 d 拆成纵向 t 与横向 cross）：
--       t     = d · f      （f = 玩家开火方向的单位向量）→ t > 0 表示在前面
--       cross = d × f      → |cross| <= PIERCE_WIDTH 表示「在同一条线上」
--   取满足条件里纵向最近的最多 (PIERCE_MAX - 已穿) 只，伤害每层 ×PIERCE_FALLOFF。
--   ★ 被穿到的僵尸登记进 hitSet ⇒ 扇形补伤会跳过它们（不会重复计伤）。
--   ★ 穿透名额按【整枪】算（st.pierced 累加），所以一次开火最多再穿 2 只。
local function pierceThrough(wielder, weapon, from, hitSet, st)
	if from == nil or hitSet == nil or st == nil then return end
	if st.pierced >= PIERCE_MAX then return end

	local fx, fy = 0.0, 0.0
	pcall(function()
		local v = wielder:getForwardDirection()
		if v ~= nil then fx, fy = v:getX(), v:getY() end
	end)
	local fl = math.sqrt(fx * fx + fy * fy)
	if fl <= 0.0001 then return end
	fx, fy = fx / fl, fy / fl

	local cell = getCell()
	local objects = cell and cell:getZombieList()
	if not objects then return end

	local hx, hy = from:getX(), from:getY()
	local r2 = PIERCE_RANGE * PIERCE_RANGE
	local cand = {}
	for i = 0, objects:size() - 1 do
		local obj = objects:get(i)
		if obj and instanceof(obj, "IsoZombie") and not obj:isDead()
			and obj ~= from and not hitSet[obj] then
			local dx, dy = obj:getX() - hx, obj:getY() - hy
			local t = dx * fx + dy * fy                 -- 纵向：>0 = 在命中者正前方
			if t > 0.05 and t * t <= r2 then
				local cross = dx * fy - dy * fx         -- 横向偏移
				if math.abs(cross) <= PIERCE_WIDTH then
					cand[#cand + 1] = { z = obj, t = t }
				end
			end
		end
	end

	-- 按纵向距离升序（先穿近的）—— 插入排序，Kahlua 的 table.sort 不保证可用
	for i = 2, #cand do
		local cur = cand[i]
		local j = i - 1
		while j >= 1 and cand[j].t > cur.t do
			cand[j + 1] = cand[j]
			j = j - 1
		end
		cand[j + 1] = cur
	end

	local full = weapon and weapon:getMaxDamage() or 2.4
	if type(full) ~= "number" or full <= 0 then full = 2.4 end

	for i = 1, #cand do
		if st.pierced >= PIERCE_MAX then break end
		local z = cand[i].z
		st.pierced = st.pierced + 1
		hitSet[z] = true        -- ★ 登记 ⇒ 扇形补伤会跳过它
		-- 每多穿一层 ×PIERCE_FALLOFF（不用 math.pow：Kahlua 不保证有，累乘最稳）
		local frac = 1.0
		for _ = 1, st.pierced do frac = frac * PIERCE_FALLOFF end
		applyDamage(z, full * frac, wielder)
	end
end

-- ① 收集：同一枪里的每一次弹丸命中都登记到同一条记录上
--   ★ 注意「已结算但仍在同一枪窗口内」的迟到命中：只并入命中集合、不再开新枪，
--     否则一颗迟到的弹丸会触发第二次扇形补伤（护栏测试 C5 就是打这个）。
local function recordHit(wielder, weapon, zombie)
	local now = getTimestampMs()
	local st = shots[wielder]
	if st ~= nil and (now - st.t) < RETRIGGER_MS then
		st.hits[zombie] = true
	else
		st = { t = now, weapon = weapon, hits = { [zombie] = true }, done = false, pierced = 0 }
		shots[wielder] = st
	end
	-- ★ 穿透：沿开火方向再穿最多 PIERCE_MAX 只（本枪名额，不重复计伤）
	pcall(pierceThrough, wielder, weapon, zombie, st.hits, st)
end

-- ② 结算：弹丸都落完之后再补扇形伤害（只补一次）
local function resolveShots(player)
	local st = shots[player]
	if st == nil then return end
	local now = getTimestampMs()
	if not st.done and (now - st.t) >= RESOLVE_MS then
		st.done = true
		if st.weapon ~= nil then fanDamage(player, st.weapon, st.hits) end
	end
	if (now - st.t) >= (RETRIGGER_MS + 2000) then shots[player] = nil end
end

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
	if not weapon or not zombie or not wielder then return end
	if not instanceof(wielder, "IsoPlayer") then return end
	if not instanceof(zombie, "IsoZombie") then return end
	if wielder:getVehicle() then return end
	if wielder:getPrimaryHandItem() ~= weapon then return end
	if weapon:getFullType() ~= WEAPON_FULLTYPE then return end
	recordHit(wielder, weapon, zombie)
end)

safeEvent("OnPlayerUpdate", function(player)
	if player == nil then return end
	resolveShots(player)
end)

safeEvent("OnGameStart", function() shots = {} end)
