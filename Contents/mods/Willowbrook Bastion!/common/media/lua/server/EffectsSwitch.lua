if WB_ESW_LOADED then return end
WB_ESW_LOADED = true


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

-- ============================================================================
-- 特效总开关（WillowbrookEffects.EnableEffects）· 冷兵器侧
--
--   本表只负责一件事：开关关闭时，把武器的 **Tooltip 字段** 换成
--   「已关闭」版本的翻译键（Tooltip_wbofftip_*），开启时再换回脚本里的原文。
--
--   ★★ 名字【一律不在这里改】（2026-10-16）：
--     这 15 把武器全部已接入品阶系统，名字由 server/WB_RingHiltTier.lua 的
--     syncName() 统一写（只写本体名；2026-10-17 起关闭特效也【不加】「已关闭·」
--     前缀，每 30 tick 随背包扫描刷新）。两套逻辑同时写同名会每帧互相覆盖，
--     名字尾部会粘上看不见的垃圾字符（历史踩过的坑，见 Def 的 sanitize 注释）。
--     ⇒ 所以表里【不再提供 name 字段】，只保留 tip。
--       （若将来有武器只想要开关改名而不进品阶系统，可以在条目里加
--         name = "Tooltip_wboff_xx"，applyItem 里的 offName 分支仍然有效。）
--
--   ★ 15 把 = 4 把地图武器（灰烬使者/少女之枪/环氧玻璃引拔棒/秦皇剑）
--            + 汉环首刀
--            + 10 把可锻造（唐横刀/苗刀/柳叶刀/八面汉剑/鱼肠剑/
--                          斩马刀/陌刀/一身是胆/霸王槊/大夏龙雀）
-- ============================================================================
local WEAPONS = {
	-- ── 4 把地图武器 ────────────────────────────────────────────────
	["Base.Ashbringer"]             = { tip = "Tooltip_wbofftip_fr" },
	["Base.Maiduo`s Spear"]         = { tip = "Tooltip_wbofftip_ma" },
	["Base.Epoxy Fiberglass Stick"] = { tip = "Tooltip_wbofftip_hu" },
	["Base.Hanjian"]                = { tip = "Tooltip_wbofftip_ha" },
	-- ── 汉环首刀 ────────────────────────────────────────────────────
	["Base.HanHuanshoudao"]         = { tip = "Tooltip_wbofftip_hhs" },
	-- ── 可锻造 10 把（2026-10-16 补齐八面汉剑 / 斩马刀）──────────────
	["Base.Tangdao"]                = { tip = "Tooltip_wbofftip_ta" },
	["Base.Miaodao"]                = { tip = "Tooltip_wbofftip_mi" },
	["Base.Liuyedao"]               = { tip = "Tooltip_wbofftip_lyd" },
	["Base.Taishanbaohuan"]         = { tip = "Tooltip_wbofftip_tai" },
	["Base.Yuchangjian"]            = { tip = "Tooltip_wbofftip_yu" },
	["Base.Zhanmadao"]              = { tip = "Tooltip_wbofftip_zmd" },
	["Base.Modao"]                  = { tip = "Tooltip_wbofftip_mo" },
	["Base.Zilongchangqiang"]       = { tip = "Tooltip_wbofftip_zi" },
	["Base.Mashuo"]                 = { tip = "Tooltip_wbofftip_mas" },
	["Base.Daxialongque"]           = { tip = "Tooltip_wbofftip_da" },
}

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

local function txt(key)
	if not key then return nil end
	local v = getText(key)
	if v == nil or v == "" or v == key then return nil end
	return v
end

local function scriptTooltip(item)
	local ok, tip = pcall(function()
		local script = item:getScriptItem()
		if script and script.getTooltip then return script:getTooltip() end
		return nil
	end)
	if ok and tip and tip ~= "" then return tip end
	return nil
end

local function canonName(ft)
	local n = getItemNameFromFullType(ft)
	if n and n ~= "" and n ~= ft then return n end
	return nil
end

local function applyItem(item)
	if item == nil then return end
	local ok, ft = pcall(function() return item:getFullType() end)
	if not ok or not ft then return end
	local w = WEAPONS[ft]
	if not w then return end

	-- 只有显式配了 name 的武器才在这里改名（当前 15 把都没有 —— 名字归品阶系统）
	local offName = txt(w.name)
	local offTip = txt(w.tip)

	if effectsOn() then
		if offName and item:getName() == offName then
			local canon = canonName(ft)
			if canon then
				item:setName(canon)
				if DEBUG then print("[ESW] name restored: " .. tostring(ft)) end
			end
		end
		if w.tip then
			local cur = item:getTooltip()
			if cur == w.tip or (offTip and cur == offTip) then
				local tip = scriptTooltip(item)
				if tip then
					item:setTooltip(tip)
					if DEBUG then print("[ESW] tooltip restored: " .. tostring(ft)) end
				end
			elseif cur == nil or cur == "" then
				local tip = scriptTooltip(item)
				if tip then
					item:setTooltip(tip)
					if DEBUG then print("[ESW] tooltip healed (nil -> script): " .. tostring(ft)) end
				end
			end
		end
	else
		if offName and item:getName() ~= offName then
			item:setName(offName)
			if DEBUG then print("[ESW] name -> off: " .. tostring(ft)) end
		end
		if w.tip and offTip and item:getTooltip() ~= w.tip then
			item:setTooltip(w.tip)
			if DEBUG then print("[ESW] tooltip -> off(key): " .. tostring(ft)) end
		end
	end
end

local function sweepInventory()
	local ok = pcall(function()
		local p = getSpecificPlayer(0)
		local inv = p and p:getInventory()
		if not inv then return end
		local items = inv:getItems()
		for i = 0, items:size() - 1 do
			applyItem(items:get(i))
		end
	end)
	if not ok and DEBUG then print("[ESW] sweep failed") end
end

safeEvent("OnGameStart", function()
	sweepInventory()
	if DEBUG then print("[ESW] OnGameStart sweep done.") end
end)

safeEvent("OnEquipPrimary", function(player, item)
	pcall(function() applyItem(item) end)
end)

-- ★★ 2026-10-17 第十轮u：原来只有 OnEquipPrimary + 每 120 tick 全背包扫一次。
--   现在补上背包变动事件 —— 玩家把武器从背包拖到另一个包 / 捡起来 / 读档，
--   都会立刻重扫，不用等那 2 秒。全量 sweep 仍保留作兜底（降到 300 tick ≈ 5 秒，
--   因为它只做名字/tooltip 的幂等对齐，晚几秒无感）。
safeEvent("OnEquipSecondary", function(player, item)
	pcall(function() applyItem(item) end)
end)
if Events.OnContainerUpdate then
	safeEvent("OnContainerUpdate", function() pcall(sweepInventory) end)
end
if Events.OnLoadInventory then
	safeEvent("OnLoadInventory", function() pcall(sweepInventory) end)
end

local tickAccum = 0
safeEvent("OnTick", function()
	tickAccum = tickAccum + 1
	if tickAccum < 300 then return end
	tickAccum = 0
	sweepInventory()
end)
