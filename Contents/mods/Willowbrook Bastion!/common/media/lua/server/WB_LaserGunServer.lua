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

-- 喵喵激光枪 · server 侧伤害兜底（2026-10-17）
--
-- 背景：玩家反馈「激光枪一枪 50 左右」（正常应为 0.001 ~ 0.01）。
-- client/WB_LaserGun.lua 的 enforce() 每 300ms 把手上的枪压回正确数值；
-- 但如果 client 钩子因任何原因失效（mod 加载顺序 / 被 其它 mod 干扰），
-- 伤害就会放飞。这里在 server 侧加一道【独立】兜底，双保险：
--   · 每 30 tick（约 500ms）压一次主手的激光枪；
--   · 每次挥枪时再压一次（OnWeaponSwing 在 server 侧也会触发）。
-- 与 client 的 enforce 写的是同一个值，两边幂等、不冲突。
-- ★ 所用方法（getMinDamage/setMinDamage/getMaxDamage/setMaxDamage/getFullType）
--   均为 HandWeapon 公开调用（pz_methods 字节码实证），不抛 Java 异常。

local MINDMG, MAXDMG = 0.001, 0.01
local FULLTYPE = "Base.WB_LaserGun"

local function enforce(w)
	if w:getMinDamage() ~= MINDMG then w:setMinDamage(MINDMG) end
	if w:getMaxDamage() ~= MAXDMG then w:setMaxDamage(MAXDMG) end
end

local acc = 0
safeEvent("OnTick", function()
	acc = acc + 1
	if acc < 30 then return end
	acc = 0
	local p = getSpecificPlayer(0)
	if p == nil or p:isDead() then return end
	local w = p:getPrimaryHandItem()
	if w ~= nil and w:getFullType() == FULLTYPE then
		enforce(w)
	end
end)

-- ★★ 第十轮x：抱动物 / 手上拿非武器时引擎也会触发 OnWeaponSwing，
--   weapon 不保证有 getFullType（手表、绳子、动物都可能塞进来）。
--   裸调会抛 "Tried to call nil" 并冒进 Java 栈 ⇒ 先验型 + 整体 pcall。
local function isLaserGun(w)
	if w == nil then return false end
	local t = nil
	pcall(function() t = w:getFullType() end)
	return type(t) == "string" and t == FULLTYPE
end

safeEvent("OnWeaponSwing", function(player, weapon)
	pcall(function()
		if isLaserGun(weapon) then enforce(weapon) end
	end)
end)

print("[WB_LaserGunServer] loaded (server-side damage clamp 0.001~0.01)")
