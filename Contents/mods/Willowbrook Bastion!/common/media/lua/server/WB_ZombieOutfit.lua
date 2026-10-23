if WB_ZOMBIEOUTFIT_LOADED then return end
WB_ZOMBIEOUTFIT_LOADED = true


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

local ZX_MIN, ZX_MAX = 8600, 9600
local ZY_MIN, ZY_MAX = 9550, 10200

local ARMY_OUTFITS = {
	armycamogreen = true,
	armycamodesert = true,
	armyinstructor = true,
	armyserviceuniform = true,
	ghillie = true,
	privatemilitia = true,
}

local POLICE_OUTFITS = {
	police = true,
	policestate = true,
	policeriot = true,
	police_swat = true,
	prisonguard = true,
}

local CAMO_SUFFIX = { "", "_Desert", "_Snow" }
local POLICE_SUFFIX = "_Black"

local CAP = "HM.WB_TacticalCap"
local HELMET = "HM.WB_Helmet15"

local RETRY_TICKS = 30
local RETRY_MAX = 4
local RETRY_BATCH = 80
local RETRY_CAP = 400

local PENDING = {}

local function sb(name, fallback)
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects." .. name)
	if opt then return opt:getValue() end
	return fallback
end

local function sbReady(name)
	local so = getSandboxOptions()
	return (so and so:getOptionByName("WillowbrookEffects." .. name)) ~= nil
end

local function inLiuXi(x, y)
	return x >= ZX_MIN and x <= ZX_MAX and y >= ZY_MIN and y <= ZY_MAX
end

local function outfitKind(zombie)
	local name = zombie:getOutfitName()
	if name == nil or name == "" then
		-- 服务端未必暴露此方法（原版只在 client 侧调用过），包一层防刷报错
		pcall(function() zombie:dressInRandomOutfit() end)
		name = zombie:getOutfitName()
	end
	if name == nil or name == "" then return nil end
	local low = string.lower(name)
	if ARMY_OUTFITS[low] then return "army" end
	if POLICE_OUTFITS[low] then return "police" end
	return nil
end

local function applySet(zombie, suffix, useCap)
	local items = {
		"HM.WB_Vest21" .. suffix,
		"HM.WB_LegBag" .. suffix,
		"HM.WB_Backpack" .. suffix,
		"HM.WB_Boots21" .. suffix,
	}
	if useCap then
		items[#items + 1] = CAP .. suffix
	else
		items[#items + 1] = HELMET .. suffix
	end
	local hv = zombie:getHumanVisual()
	local iv = zombie:getItemVisuals()
	if hv == nil or iv == nil then return 0, #items end
	local sm = getScriptManager()
	local added = 0
	for i = 1, #items do
		local si = sm:getItem(items[i])
		if si ~= nil then
			if hv:addClothingItem(iv, si) ~= nil then
				added = added + 1
			end
		end
	end
	if added > 0 then
		zombie:resetModelNextFrame()
		zombie:onWornItemsChanged()
	end
	return added, #items
end

local function queueRetry(zombie, suffix, useCap, n)
	if #PENDING >= RETRY_CAP then return end
	PENDING[#PENDING + 1] = {
		z = zombie,
		suffix = suffix,
		cap = useCap,
		n = n,
	}
end

local function onZombieCreate(zombie)
	if zombie == nil then return end
	if not inLiuXi(zombie:getX(), zombie:getY()) then return end
	if zombie:isReanimatedPlayer() or zombie:wasFakeDead() then return end
	local kind = outfitKind(zombie)
	if kind == nil then return end
	local optName = (kind == "army") and "VestDropChance" or "UniformDropChance"
	if not sbReady(optName) then return end
	local chance = sb(optName, 10.0)
	if chance == nil or chance <= 0 then return end
	if ZombRand(1000000) >= chance * 10000 then return end
	local suffix
	if kind == "army" then
		suffix = CAMO_SUFFIX[ZombRand(#CAMO_SUFFIX) + 1]
	else
		suffix = POLICE_SUFFIX
	end
	local useCap = (ZombRand(2) == 0)
	local added, total = applySet(zombie, suffix, useCap)
	if DEBUG then
		print("[WB-ZombieOutfit] " .. kind .. " " .. suffix .. " " .. tostring(added) .. "/" .. tostring(total))
	end
	if added < total then
		queueRetry(zombie, suffix, useCap, 1)
	end
end

local tickAccum = 0

safeEvent("OnTick", function()
	tickAccum = tickAccum + 1
	if tickAccum < RETRY_TICKS then return end
	tickAccum = 0
	if #PENDING == 0 then return end
	local keep = {}
	local done = 0
	for i = 1, #PENDING do
		local e = PENDING[i]
		if done >= RETRY_BATCH then
			keep[#keep + 1] = e
		else
			done = done + 1
			local z = e.z
			if z ~= nil and z:getHumanVisual() ~= nil then
				local added, total = applySet(z, e.suffix, e.cap)
				if added < total and e.n < RETRY_MAX then
					e.n = e.n + 1
					keep[#keep + 1] = e
				end
			end
		end
	end
	PENDING = keep
end)

Events.OnZombieCreate.Add(safeEvent("OnZombieCreate", onZombieCreate))

print("[WillowbrookOutfit] loaded (LiuXi army/police zombies may spawn wearing mod gear).")
