-- 咸鱼大剑：命中 100% 让僵尸滑倒，且净伤害为 0（彩蛋武器，不受沙盒开关限制）
-- 0 伤害在僵毁里会被当默认值，所以脚本给的是 0.01；这里命中后把血量回写，保证打不死。
if WB_SALTYFISH_LOADED then return end
WB_SALTYFISH_LOADED = true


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

local WEAPON_FULLTYPE = "Base.WB_SaltyFish"

-- 待处理队列：{ z=僵尸, at=生效时间(ms), hp=命中时血量, kd=是否补击倒 }
local JOBS = {}

safeEvent("OnTick", function()
	if #JOBS == 0 then return end
	local now = getTimestampMs()
	for i = #JOBS, 1, -1 do
		local j = JOBS[i]
		if now >= j.at then
			table.remove(JOBS, i)
			local z = j.z
			if z and not z:isDead() then
				-- 只补到命中时的血量，绝不会多加（不会给僵尸回血）
				pcall(function()
					if z:getHealth() < j.hp then z:setHealth(j.hp) end
				end)
				if j.kd then
					-- 二次确认击倒：僵尸的攻击/踉跄动画可能盖掉第一次击倒
					pcall(function() z:setKnockedDown(true) end)
				end
			end
		end
	end
end)

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
	if not weapon or not zombie or not wielder then return end
	if not instanceof(wielder, "IsoPlayer") then return end
	if not instanceof(zombie, "IsoZombie") then return end
	if wielder:getVehicle() then return end
	if zombie:isDead() then return end
	if wielder:getPrimaryHandItem() ~= weapon then return end
	if weapon:getFullType() ~= WEAPON_FULLTYPE then return end

	local hp = zombie:getHealth()

	pcall(function() zombie:setKnockedDown(true) end)
	pcall(function() zombie:setStaggerBack(true) end)
	pcall(function() zombie:setTarget(nil) end)

	-- 命中抽脸声: 原版服务端发声方式(IsoGameCharacter:playSound)
	local SLAPS = { "WB_Slap01", "WB_Slap02", "WB_Slap03", "WB_Slap04" }
	local slap = SLAPS[ZombRand(#SLAPS) + 1]
	pcall(function() zombie:playSound(slap) end)

	if ZombRand(100) < 10 then
		pcall(function() wielder:setHaloNote(getText("Tooltip_fish_slip"), 120, 200, 255, 150) end)
	end

	-- 100ms 后回写血量 + 补击倒；400ms 再回写一次（防伤害在事件之后才结算）
	local now = getTimestampMs()
	JOBS[#JOBS + 1] = { z = zombie, at = now + 100, hp = hp, kd = true }
	JOBS[#JOBS + 1] = { z = zombie, at = now + 400, hp = hp, kd = false }
end)
