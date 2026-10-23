if WB_RECIPE_VIS_LOADED then return end
WB_RECIPE_VIS_LOADED = true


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

local WB_RECIPE_NAMES = {
	"Tangdao", "Liuyedao", "Miaodao", "HanHuanshoudao", "Taishanbaohuan",
	"Yuchangjian", "Modao", "Zhanmadao", "Zilongchangqiang", "Mashuo", "Daxialongque",
}

local function sb(name, fallback)
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects." .. name)
	if opt then return opt:getValue() end
	return fallback
end

local hideSet = nil

local function getHideSet()
	if hideSet then return hideSet end
	local sm = getScriptManager()
	if not sm then return nil end
	local set = {}
	for i = 1, #WB_RECIPE_NAMES do
		local name = WB_RECIPE_NAMES[i]
		local ft = nil
		local cr = sm:getCraftRecipe("Base." .. name) or sm:getCraftRecipe(name)
		if cr then
			local ok, v = pcall(function() return cr:getScriptObjectFullType() end)
			if ok and type(v) == "string" and v ~= "" then ft = v end
		end
		set[ft or ("Base." .. name)] = true
	end
	hideSet = set
	return set
end

local function filterList(list)
	local ok, sz = pcall(function() return list:size() end)
	if not ok or not sz or sz == 0 then return list end
	local hide = getHideSet()
	if not hide then return list end
	local filtered = ArrayList.new()
	local removed = 0
	for i = 0, sz - 1 do
		local r = list:get(i)
		local ft = nil
		if r and r.getScriptObjectFullType then
			local ok2, v = pcall(function() return r:getScriptObjectFullType() end)
			if ok2 then ft = v end
		end
		if ft and hide[ft] then
			removed = removed + 1
		else
			filtered:add(r)
		end
	end
	if removed == 0 then return list end
	if DEBUG then print("[WBRecipesVisibility] hidden " .. removed .. " recipes from crafting UI") end
	return filtered
end

local installed = false

local function findMethodTable(cls, name)
	local cms = __classmetatables
	if not cms or not cls then return nil, nil end
	local mt = cms[cls]
	local idx = mt and mt.__index
	local seen = {}
	while idx and not seen[idx] do
		seen[idx] = true
		local ok, f = pcall(rawget, idx, name)
		if ok and f ~= nil then return idx, f end
		local pmt = getmetatable(idx)
		idx = pmt and pmt.__index
	end
	return nil, nil
end

local function installHook()
	if installed then return end
	local cls = HandcraftLogic and HandcraftLogic.class
	if not cls then
		print("[WBRecipesVisibility] WARNING: HandcraftLogic class not found")
		return
	end
	local idx, orig = findMethodTable(cls, "setRecipes")
	if not orig then
		print("[WBRecipesVisibility] WARNING: setRecipes not found on HandcraftLogic metatable")
		return
	end
	installed = true
	idx.setRecipes = function(self, list)
		if list ~= nil and not sb("EnableRecipes", true) then
			local ok, nf = pcall(filterList, list)
			if ok and nf then list = nf end
		end
		return orig(self, list)
	end
	print("[WBRecipesVisibility] HandcraftLogic.setRecipes hook installed")
end

Events.OnGameStart.Add(safeEvent("OnGameStart", installHook))
