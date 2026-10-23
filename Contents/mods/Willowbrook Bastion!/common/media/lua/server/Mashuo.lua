if WB_MASHUO_LOADED then return end
WB_MASHUO_LOADED = true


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

-- ★★ 2026-10-16 接入品阶/词条系统（用户：「把其余锻造类武器全部加进词条系统」）：
--   · 门禁：优秀档 [万人敌] 封印（tooltip「【未觉醒】击杀 0 / 50 后解锁…」），
--     精良(50 杀) 起生效 —— 判据 WB_RHT.lineUnlocked(w, fullType, 1)。
--   · 数值：触发几率/半径改读 WB_RHT.fxValue，
--     几率吃「万人敌」本命词条（每次抽到 +5~10%，基准 10%）。
--
-- ★★ 2026-10-16 用户新增需求：
--   「霸王槊的特效 加一个条件触发的伤害且根据周围的敌人数量来定，数量越多伤害越高」
--   ⇒ [万人敌] 触发时，先数一遍半径内的敌人数量 n，本次 AoE 的伤害按
--        倍率 = 1 + (perEnemy/100) × min(n − 1, countCap)
--      放大（n 含本体；perEnemy 默认 20%/名、countCap 默认 10 名 ⇒ 最高 ×3.0）。
--      两个参数都在 WB_RHT.FX（WanrendiPerEnemy / WanrendiCountCap），tooltip 动态行读同一份。
local WEAPON_FULLTYPE = "Base.Mashuo"
local LINE_INDEX = 1

-- ★ 兜底值；真值来自 WB_RHT.FX
local WANREN_CHANCE   = 10
local WANREN_RADIUS   = 2.0
local WANREN_FALLBACK = 1.5
local WANREN_PER_ENEMY = 20   -- 半径内每多 1 名敌人，这次伤害 +20%
local WANREN_COUNT_CAP = 10   -- 计数封顶（最高 +200%）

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

-- ★ 本命词条「万人敌」换算
local function fx(name, weapon, fallback)
	if WB_RHT ~= nil and type(WB_RHT.fxOfWeapon) == "function" then
		local ok, v = pcall(WB_RHT.fxOfWeapon, name, weapon)
		if ok and type(v) == "number" and v > 0 then return v end
	end
	return fallback
end

if DEBUG then print("[Mashuo] loaded, weapon: " .. WEAPON_FULLTYPE .. " (gated by tier)") end

local HP_CACHE = {}
local PENDING = {}

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
	if not weapon or not zombie or not wielder then return end
	if not instanceof(wielder, "IsoPlayer") then return end
	if not instanceof(zombie, "IsoZombie") then return end
	if wielder:getVehicle() then return end
	if zombie:isDead() then return end
	if wielder:getPrimaryHandItem() ~= weapon then return end
	if weapon:getFullType() ~= WEAPON_FULLTYPE then return end
	if not effectsOn() then return end
	-- ★ 品阶门禁：优秀档 [万人敌] 还没解锁
	if not unlocked(weapon) then return end

	local cur = zombie:getHealth()
	local cached = HP_CACHE[zombie]
	local pre = cached
	if pre == nil or cur > pre then pre = cur end

	-- ★ 数值：几率吃「万人敌」本命词条；半径/每名敌人加成在这里定住，8 tick 后结算时照用
	local chance = fx("WanrendiChance", weapon, WANREN_CHANCE)
	local radius = fx("WanrendiRadius", weapon, WANREN_RADIUS)
	-- ★ 这两个是「按敌人数量加伤」的参数，不在命中时刻算 n（结算时数更准）
	local perEnemy = fx("WanrendiPerEnemy", weapon, WANREN_PER_ENEMY)
	local cap      = WANREN_COUNT_CAP
	if WB_RHT ~= nil and type(WB_RHT.FX) == "table" then
		local c = tonumber(WB_RHT.FX.WanrendiCountCap)
		if type(c) == "number" and c > 0 then cap = math.floor(c) end
	end
	local wanRen = ZombRand(100) < chance
	if DEBUG then
		print("[Mashuo] hit! wanRen=" .. tostring(wanRen) .. " roll<" .. chance
			.. " r=" .. string.format("%.2f", radius)
			.. " perEnemy=+" .. perEnemy .. "% cap=" .. cap)
	end

	PENDING[#PENDING + 1] = {
		z = zombie, p = wielder, pre = pre,
		wanRen = wanRen, radius = radius, perEnemy = perEnemy, cap = cap, t = 8,
	}
end)

-- 半径内敌人数 n（含本体）→ 伤害倍率：每多 1 名 +perEnemy%，最多算 cap 名
local function countMult(n, perEnemy, cap)
	if type(n) ~= "number" or n <= 1 then return 1 end
	local extra = n - 1
	if type(cap) == "number" and cap > 0 and extra > cap then extra = cap end
	local pct = tonumber(perEnemy) or WANREN_PER_ENEMY
	return 1 + (pct / 100) * extra
end

local function resolveQueue(entry, now)
	pcall(function()
		local z = entry.z
		local dmg = 0
		if z ~= nil and not z:isDead() then
			dmg = entry.pre - z:getHealth()
		end

		if entry.wanRen and entry.p and not entry.p:isDead() then
			-- [万人敌] one strike against every enemy within the radius
			local base = math.max(dmg, WANREN_FALLBACK)
			pcall(function()
				entry.p:setHaloNote(getText("Tooltip_mas_wn"), 255, 90, 60, 100)
			end)
			local cell = getCell()
			local objects = cell and cell:getZombieList()
			if objects then
				local radius = tonumber(entry.radius) or WANREN_RADIUS
				local px, py = entry.p:getX(), entry.p:getY()
				local r2 = radius * radius

				-- ★★ 2026-10-16 新增：先数一遍半径内的敌人数 ⇒ 数量越多伤害越高
				local n = 0
				local hit = {}
				for i = 0, objects:size() - 1 do
					local obj = objects:get(i)
					if obj and instanceof(obj, "IsoZombie") and not obj:isDead() then
						local dx, dy = obj:getX() - px, obj:getY() - py
						if dx * dx + dy * dy <= r2 then
							n = n + 1
							hit[#hit + 1] = obj
						end
					end
				end

				local mult = countMult(n, entry.perEnemy, entry.cap)
				local dmgEach = base * mult
				for i = 1, #hit do
					local obj = hit[i]
					local after = obj:getHealth() - dmgEach
					if after <= 0 then
						obj:setHealth(0)
						obj:Kill(entry.p)
					else
						obj:setHealth(after)
					end
					obj:addRandomVisualDamages()
					pcall(function() obj:setStaggerBack(true) end)
				end
				if DEBUG then
					print("[Mashuo] WanRenDi AoE: n=" .. n
						.. " mult=x" .. string.format("%.2f", mult)
						.. " dmg=" .. string.format("%.2f", dmgEach))
				end
			end
		end
	end)
end

local tickAccum = 0
safeEvent("OnTick", function()
	tickAccum = tickAccum + 1

	if tickAccum % 10 == 0 then
		pcall(function()
			HP_CACHE = {}
			local p = getSpecificPlayer(0)
			if p ~= nil and not p:isDead() then
				local w = p:getPrimaryHandItem()
				if w ~= nil and w:getFullType() == WEAPON_FULLTYPE and unlocked(w) then
					local cell = getCell()
					local zombies = cell and cell:getZombieList()
					if zombies then
						local px, py = p:getX(), p:getY()
						for i = 0, zombies:size() - 1 do
							local zb = zombies:get(i)
							if zb and not zb:isDead() then
								local dx, dy = zb:getX() - px, zb:getY() - py
								if dx * dx + dy * dy <= 9 then
									HP_CACHE[zb] = zb:getHealth()
								end
							end
						end
					end
				end
			end
		end)
	end

	if #PENDING > 0 then
		pcall(function()
			local now = getTimestampMs()
			local keep = {}
			for i = 1, #PENDING do
				local e = PENDING[i]
				e.t = e.t - 1
				if e.t <= 0 then
					resolveQueue(e, now)
				else
					keep[#keep + 1] = e
				end
			end
			PENDING = keep
		end)
	end
end)
