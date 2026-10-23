if WB_GUNFIX_LOADED then return end
WB_GUNFIX_LOADED = true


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

-- WB_GunFix: one job - re-assert the intended firearm stats on the guns the
-- local player carries. fireMode / fireModePossibilities / recoilDelay /
-- cyclicRateMultiplier are all SAVED per item instance, so guns created by an
-- older version of the mod keep their old stats forever and script defaults
-- only apply to freshly spawned guns. This scans the inventory every 2 s
-- (cheap) and fixes any mismatch, covering old saves and guns picked up later.
-- Pure stat normalisation, no behaviour change beyond the intended values.
--
-- 2026-10-16 追加：QBZ192 按【当前射击模式】校 RecoilDelay（Single=1 / Auto=15），
--   且只在 Single 模式套扳机锁（见文件下半段）——即「单点能连点、按住不复射，
--   连发模式照旧全自动」。

local function fixSemi(item, cyclic)
	local changed = false
	pcall(function()
		-- pinned to semi-auto: possibilities = Single means the game never
		-- offers the fire-mode switch, so the player can only ever single-fire
		if item:getFireMode() ~= "Single" then
			item:setFireMode("Single")
			changed = true
		end
		local poss = item:getFireModePossibilities()
		if not poss or poss:size() ~= 1 or poss:get(0) ~= "Single" then
			local l = ArrayList:new()
			l:add("Single")
			item:setFireModePossibilities(l)
			changed = true
		end
		if item:getRecoilDelay() ~= 1 then
			item:setRecoilDelay(1)
			changed = true
		end
		if math.abs(item:getCyclicRateMultiplier() - cyclic) > 0.001 then
			item:setCyclicRateMultiplier(cyclic)
			changed = true
		end
	end)
	return changed
end

-- ================= QBZ192：只有【单点模式】套用手枪/射手步枪手感 =================
-- 2026-10-16 用户要求：192 的「单点模式」要跟手枪、射手步枪一样能连点，
--   但按住鼠标不能连发（Auto 模式照旧全自动，不许动）。
-- 做法：这一把【不】锁死射击模式（possibilities 保持 Auto/Single），而是按当前
--   模式切换实例参数：
--     Single → RecoilDelay = 1（拉低单发间隔）+ OnWeaponSwing 里的 singleShootSpeed=3.0
--     Auto   → RecoilDelay = 15（脚本原值 ⇒ 全自动速率与 M16 同级，不变）
--   再配合下面的扳机锁（只在 Single 生效）⇒ 按住不放绝不会复射。
local QBZ192_TYPE          = "QBZ192"
local QBZ192_RECOIL_SINGLE = 1     -- 单点：与 NP4292G / West2Asnape 同级的单发间隔
local QBZ192_RECOIL_AUTO   = 15    -- 连发：脚本 RecoilDelay 原值

local function qbzIsSingle(item)
	local m = nil
	pcall(function() m = item:getFireMode() end)
	return m == "Single"
end

local function fixQbz192(item)
	local changed = false
	local want = qbzIsSingle(item) and QBZ192_RECOIL_SINGLE or QBZ192_RECOIL_AUTO
	pcall(function()
		if item:getRecoilDelay() ~= want then
			item:setRecoilDelay(want)
			changed = true
		end
		-- 自愈：Auto/Single 两种模式都得在（老存档若只剩一种，这里补回）
		local poss = item:getFireModePossibilities()
		if not poss or poss:size() ~= 2 then
			local l = ArrayList:new()
			l:add("Auto")
			l:add("Single")
			item:setFireModePossibilities(l)
			changed = true
		end
	end)
	return changed
end

local GUN_FIX = {
	NP4292G              = function(item) return fixSemi(item, 3.0) end,
	["West2Asnape Rifle"] = function(item) return fixSemi(item, 1.0) end,
	QBZ192               = function(item) return fixQbz192(item) end,
}

-- guns that use the click-discipline trigger lock + fast swing recovery
-- (B42 按住鼠标会无视射击模式自动复射; 这个锁保证打一发必须松一次键。
--  霰弹枪也在此列 - 拉一下打一下的泵动手感全靠它, 纯 TXT 做不到。)
local FAST_CLICK = {
	NP4292G = true,
	["West2Asnape Rifle"] = true,
	["Type 97-1 Pump Shotgun"] = true,
}

-- 是否要套扳机锁：192 只在【单点模式】要（Auto 模式按住就该连发）
local function needsTriggerLock(w)
	if w == nil then return false end
	local t = nil
	pcall(function() t = w:getType() end)
	if t == nil then return false end
	if FAST_CLICK[t] then return true end
	if t == QBZ192_TYPE then return qbzIsSingle(w) end
	return false
end

local lastFix = 0

local function fixGuns(player)
	local now = getTimestampMs()
	if now - lastFix < 2000 then return end
	lastFix = now
	local items = player:getInventory():getItems()
	for i = 0, items:size() - 1 do
		local item = items:get(i)
		if item and instanceof(item, "HandWeapon") then
			local fix = GUN_FIX[item:getType()]
			if fix then fix(item) end
		end
	end
end

-- (defined below, used in the per-frame driver)
local updateTriggerLock = nil

-- ★ 手上的这把枪每帧再校一次：192 切换射击模式后必须在【下一帧】就把
--   RecoilDelay 换成对应值（2 秒扫描太慢 ⇒ Auto 模式会有一小段被当成单点速率打）。
local function syncHeldGun(player)
	local w = nil
	pcall(function() w = player:getPrimaryHandItem() end)
	if w == nil then return end
	local fix = nil
	pcall(function() fix = GUN_FIX[w:getType()] end)
	if fix ~= nil then pcall(fix, w) end
end

local function onPlayerUpdate(player)
	if not player or not player:isLocalPlayer() then return end
	fixGuns(player)
	syncHeldGun(player)
	if updateTriggerLock then updateTriggerLock(player) end
end

Events.OnPlayerUpdate.Add(safeEvent("OnPlayerUpdate", onPlayerUpdate))

-- ================= fast-click trigger discipline =================
-- These guns are pinned to Single fire mode (no in-game switch), but the
-- engine still refires any gun while the button is held once the recoil
-- delay elapses - so holding the button would turn the gun into a hose.
-- After each shot, ban further attacks until the button is RELEASED: one
-- click = one shot, and rapid clicking (button released between shots) is
-- completely unaffected. Failsafes: weapon swap and a 5 s timeout both
-- unlock, so a stuck mouse read can never soft-lock combat.
-- ★ 192 走同一个锁，但【只在 Single 模式】生效（Auto 模式 needsTriggerLock
--   返回 false ⇒ 立刻解锁，按住就是全自动）。

local g_lockShot = false
local g_lockStamp = 0

local function unlockTrigger(player, reason)
	if not g_lockShot then return end
	g_lockShot = false
	pcall(function() player:setBannedAttacking(false) end)
end

updateTriggerLock = function(player)
	if not g_lockShot then return end
	local w = player:getPrimaryHandItem()
	if not needsTriggerLock(w) then
		unlockTrigger(player, "weapon swap / fire mode")
		return
	end
	local held = isMouseButtonDown and isMouseButtonDown(0)
	if not held then
		unlockTrigger(player, "button released")
	elseif getTimestampMs() - g_lockStamp > 5000 then
		unlockTrigger(player, "5s timeout")
	else
		-- B42 ignores bBannedAttacking on the auto-refire path (verified via
		-- log: shots kept coming every ~0.85 s while the ban flag was set), so
		-- additionally hold the gun down - force aim off every frame until the
		-- button is released. Click again and aim/fire resume instantly.
		pcall(function() player:setBannedAttacking(true) end)
		pcall(function() player:setIsAiming(false) end)
	end
end

safeEvent("OnWeaponSwing", function(player, weapon)
	if not player or not player:isLocalPlayer() then return end
	if weapon and needsTriggerLock(weapon) then
		-- the engine derives singleShootSpeed from the recoil delay and, with
		-- RecoilDelay = 1, lands on 0.8 - i.e. the shot animation plays SLOWER
		-- than base and click-spam caps at ~2 shots/s. Override the anim
		-- variable right after every shot so the swing recovers ~3x faster.
		pcall(function() player:setVariable("singleShootSpeed", 3.0) end)
		g_lockShot = true
		g_lockStamp = getTimestampMs()
		pcall(function() player:setBannedAttacking(true) end)
	end
end)

safeEvent("OnGameStart", function()
	g_lockShot = false
end)
