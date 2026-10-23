if WB_DIWEI_LOADED then return end
WB_DIWEI_LOADED = true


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

local DEBUG = false

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

-- ★★ 2026-10-16 接入品阶/词条系统（用户：「把其余锻造类武器全部加进词条系统」）：
--   · 门禁：优秀档 [天道] 封印（tooltip「【未觉醒】击杀 0 / 50 后解锁「天道」」），
--     精良(50 杀) 起生效 —— 判据 WB_RHT.lineUnlocked(w, fullType, 1)。
--   · 本武器【不进 own 池】：天道是纯机制型（围攻震慑倒地），
--     没有任何数值区间可以随词条往上走 ⇒ 只吃品阶 + 通用词条
--     （与八面汉剑[君子] 同理，见 WB_RingHiltTier_Def.OWN_AFFIX 注释）
local WEAPON_FULLTYPE = "Base.Daxialongque"
local LINE_INDEX = 1
local SCAN_EVERY = 3
local SHOVE_COOLDOWN_TICKS = 15
local RADIUS = 2.2
local ATTACKERS_NEEDED = 2

local frame = 0
local shoveCd = 0

-- ★ 品阶门禁（见上方 2026-10-16 说明）
local function unlocked(w)
	if w == nil then return false end
	if WB_RHT ~= nil and type(WB_RHT.lineUnlocked) == "function" then
		local ok, r = pcall(WB_RHT.lineUnlocked, w, WEAPON_FULLTYPE, LINE_INDEX)
		return ok and r == true
	end
	return true
end

local function isLocal(player)
	local ok, v = pcall(function() return player:isLocalPlayer() end)
	if ok then return v end
	local ok2, p = pcall(getPlayer)
	return ok2 and p == player
end

safeEvent("OnPlayerUpdate", function(player)
	if not player or not isLocal(player) then return end

	frame = frame + 1
	if shoveCd > 0 then shoveCd = shoveCd - 1 end

	local w = player:getPrimaryHandItem()
	if not w then return end
	local okT, ft = pcall(function() return w:getFullType() end)
	if not okT or ft ~= WEAPON_FULLTYPE then return end
	if not effectsOn() then return end
	-- ★ 品阶门禁：优秀档 [天道] 还没解锁
	if not unlocked(w) then return end

	local okD, dragging = pcall(function() return player:isDeathDragDown() end)
	if okD and dragging then
		player:setDeathDragDown(false)
		local okG, z = pcall(function() return player:getGrappledBy() end)
		if okG and z then
			pcall(function() z:setKnockedDown(true) end)
		end
		player:setHaloNote(getText("Tooltip_da_po"), 255, 210, 80, 100)
		if DEBUG then print("[Diwei] death drag down canceled (fallback).") end
		shoveCd = SHOVE_COOLDOWN_TICKS
		return
	end

	if frame % SCAN_EVERY ~= 0 then return end

	local okL, zl = pcall(function() return getCell():getZombieList() end)
	if not okL or not zl then return end
	local px, py = player:getX(), player:getY()

	local n = 0
	local inRadius = {}
	local okI, size = pcall(function() return zl:size() end)
	if not okI or not size then return end
	for i = 0, size - 1 do
		local z = zl:get(i)
		if z and not z:isDead() then
			local dx, dy = z:getX() - px, z:getY() - py
			if dx * dx + dy * dy < RADIUS * RADIUS then
				n = n + 1
				inRadius[#inRadius + 1] = z
			end
		end
	end

	if n >= ATTACKERS_NEEDED and shoveCd <= 0 then
		for i = 1, #inRadius do
			pcall(function() inRadius[i]:setKnockedDown(true) end)
		end
		shoveCd = SHOVE_COOLDOWN_TICKS
		player:setHaloNote(getText("Tooltip_da_wei"), 120, 200, 255, 100)
		if DEBUG then print("[Diwei] aegis shove: " .. n .. " enemies around, ALL knocked down.") end
	elseif DEBUG and shoveCd <= 0 then
		print("[Diwei] scan: " .. n .. " enemies around (need " .. ATTACKERS_NEEDED .. "), no trigger.")
	end
end)

print("[Diwei] v3 loaded: Daxialongque mass aegis shove (never surrounded, gated by tier).")
