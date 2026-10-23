-- 彩蛋武器音效随机化（客户端）
-- 喵喵枪 / 尖叫鸡：开火时随机挑一个叫声，约 1/4 的射击静音（隔几枪不放）。
-- 机制：OnWeaponSwing（开枪必然触发）里改写 SwingSound，
-- 引擎随即播放池内声音；txt 基础音效也已是池内第一个声音，
-- 所以无论播放发生在改写的同帧还是下一发，都只会是喵/鸡叫，绝不漏激光音。
-- 咸鱼大剑的命中抽脸声在服务端 WB_SaltyFish.lua。
if WB_FUNSOUNDS_LOADED then return end
WB_FUNSOUNDS_LOADED = true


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

local POOLS = {
	WB_LaserGun = {
		skip = 25, -- 静音概率(%)
		sounds = { "WB_Meow01", "WB_Meow02", "WB_Meow03", "WB_Meow04",
		           "WB_Meow05", "WB_Meow06", "WB_Meow07" },
	},
	WB_ChickenGun = {
		skip = 25,
		sounds = { "WB_Chicken01", "WB_Chicken02", "WB_Chicken03",
		           "WB_Chicken04", "WB_Chicken05", "WB_Chicken06" },
	},
}

local lastPick = {}

-- ★★ 第十轮x：OnWeaponSwing 里拿到的东西【不保证是它声明的类】。
--   抱动物 / 双手拿非武器（手表、绳子、水壶）时引擎同样会触发本事件，
--   weapon 可能是一块没有 getType 的物品，player 甚至可能是第三方换装 mod
--   传进来的普通表。裸调 player:isLocalPlayer() / weapon:getType() 会抛
--   "Tried to call nil"，而且会顺着引擎的事件派发冒进 Java 栈
--   （玩家看到的就是一条与 mod 无关的 IsoPlayer.java:NNNN 报错）。
--   所以：① 先验型 → ② 整体 pcall → ③ 业务函数里自己再 pcall 一层。
local function isLocalPlayer(p)
	if p == nil then return false end
	local r = false
	pcall(function() r = instanceof(p, "IsoPlayer") == true end)
	if not r then return false end
	local loc = false
	pcall(function() loc = p:isLocalPlayer() == true end)
	return loc
end

local function applyFunSound(weapon)
	local t = nil
	pcall(function() t = weapon:getType() end)
	if type(t) ~= "string" then return end
	local cfg = POOLS[t]
	if cfg == nil then return end

	local pick
	if cfg.skip > 0 and ZombRand(100) < cfg.skip then
		pick = "WB_Silent"
	else
		local n = #cfg.sounds
		local idx = ZombRand(n) + 1
		-- 尽量不与上一声重复
		if n > 1 and cfg.sounds[idx] == lastPick[weapon] then
			idx = (idx % n) + 1
		end
		pick = cfg.sounds[idx]
		lastPick[weapon] = pick
	end
	pcall(function() weapon:setSwingSound(pick) end)
end

safeEvent("OnWeaponSwing", function(player, weapon)
	if not isLocalPlayer(player) then return end
	if weapon == nil then return end
	pcall(applyFunSound, weapon)
end)
