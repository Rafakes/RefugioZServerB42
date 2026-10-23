-- 七宝狩猎（尖叫鸡）：命中回写血量（净伤害 0）+ 每 10 发命中下一颗真鸡蛋
if WB_CHICKENGUN_LOADED then return end
WB_CHICKENGUN_LOADED = true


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

local WEAPON_FULLTYPE = "Base.WB_ChickenGun"
local EGG_EVERY = 10

-- 待处理回写队列：{ z=僵尸, at=生效时间(ms), hp=命中时血量 }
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
				-- 只补到命中时的血量，绝不多加
				pcall(function()
					if z:getHealth() < j.hp then z:setHealth(j.hp) end
				end)
			end
		end
	end
end)

local function layEgg(zombie, wielder)
	-- B42 移除了小写 addWorldInventoryItem，只有 AddWorldInventoryItem
	local ok = pcall(function()
		local sq = zombie:getSquare()
		if sq then
			sq:AddWorldInventoryItem("Base.Egg", 0.3 + ZombRand(40) / 100.0, 0.3 + ZombRand(40) / 100.0, 0, 1)
		end
	end)
	pcall(function() wielder:setHaloNote(getText("Tooltip_chicken_egg"), 255, 220, 80, 200) end)
	if not ok then
		-- 地上生成失败（理论不会走到）：退而求其次放进玩家背包
		pcall(function() wielder:getInventory():AddItem("Base.Egg") end)
	end
end

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
	if not weapon or not zombie or not wielder then return end
	if not instanceof(wielder, "IsoPlayer") then return end
	if not instanceof(zombie, "IsoZombie") then return end
	if zombie:isDead() then return end
	if wielder:getPrimaryHandItem() ~= weapon then return end
	if weapon:getFullType() ~= WEAPON_FULLTYPE then return end

	local hp = zombie:getHealth()

	-- 命中计数存在武器实例上，换枪不共用、不丢失
	local md = weapon:getModData()
	local n = (md.chickenHits or 0) + 1
	md.chickenHits = n

	if n % EGG_EVERY == 0 then
		layEgg(zombie, wielder)
	end

	-- 100ms / 400ms 两次回写血量（覆盖伤害先/后结算两种情况）
	local now = getTimestampMs()
	JOBS[#JOBS + 1] = { z = zombie, at = now + 100, hp = hp }
	JOBS[#JOBS + 1] = { z = zombie, at = now + 400, hp = hp }
end)
