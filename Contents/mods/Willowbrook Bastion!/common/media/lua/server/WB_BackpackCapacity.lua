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

local SHORT2OPT = {
	["WB_Backpack"]       = "WillowbrookEffects.BackpackCapacity",
	["WB_Backpack_Desert"] = "WillowbrookEffects.BackpackCapacity",
	["WB_Backpack_Snow"]  = "WillowbrookEffects.BackpackCapacity",
	["WB_Backpack_Black"] = "WillowbrookEffects.BackpackCapacity",
	["cqnmBackpack"]      = "WillowbrookEffects.NiumaCapacity",
	["WB_Vest21"]         = "WillowbrookEffects.VestCapacity",
	["WB_Vest21_Desert"]  = "WillowbrookEffects.VestCapacity",
	["WB_Vest21_Snow"]    = "WillowbrookEffects.VestCapacity",
	["WB_Vest21_Black"]   = "WillowbrookEffects.VestCapacity",
	["WB_LegBag"]         = "WillowbrookEffects.LegBagCapacity",
	["WB_LegBag_Desert"]  = "WillowbrookEffects.LegBagCapacity",
	["WB_LegBag_Snow"]    = "WillowbrookEffects.LegBagCapacity",
	["WB_LegBag_Black"]   = "WillowbrookEffects.LegBagCapacity",
}

local FULL2OPT = {
	["HM.WB_Backpack"]       = "WillowbrookEffects.BackpackCapacity",
	["HM.WB_Backpack_Desert"] = "WillowbrookEffects.BackpackCapacity",
	["HM.WB_Backpack_Snow"]  = "WillowbrookEffects.BackpackCapacity",
	["HM.WB_Backpack_Black"] = "WillowbrookEffects.BackpackCapacity",
	["HM.WB_Vest21"]         = "WillowbrookEffects.VestCapacity",
	["HM.WB_Vest21_Desert"]  = "WillowbrookEffects.VestCapacity",
	["HM.WB_Vest21_Snow"]    = "WillowbrookEffects.VestCapacity",
	["HM.WB_Vest21_Black"]   = "WillowbrookEffects.VestCapacity",
	["HM.WB_LegBag"]         = "WillowbrookEffects.LegBagCapacity",
	["HM.WB_LegBag_Desert"]  = "WillowbrookEffects.LegBagCapacity",
	["HM.WB_LegBag_Snow"]    = "WillowbrookEffects.LegBagCapacity",
	["HM.WB_LegBag_Black"]   = "WillowbrookEffects.LegBagCapacity",
	["HM.cqnmBackpack"]      = "WillowbrookEffects.NiumaCapacity",
}

-- WeightReduction read path: old save instances persist stale WR (e.g. 49).
-- Items lying on the ground are NOT covered by applyToAll (player inventory
-- only), so picking them up used the stale value -> "overweight" refusals.
-- Hook the getter so every instance reports the current value regardless.
-- 减重率由沙盒选项控制(每类包一个), 此处只登记映射和脚本默认值(选项缺失时回退)。
local WR_DEFAULTS = {
	["WillowbrookEffects.BackpackWeightReduction"] = 95,
	["WillowbrookEffects.VestWeightReduction"]     = 90,
	["WillowbrookEffects.LegBagWeightReduction"]   = 92,
	["WillowbrookEffects.NiumaWeightReduction"]    = 95,
}

local FULL2WROPT = {
	["HM.WB_Backpack"]       = "WillowbrookEffects.BackpackWeightReduction",
	["HM.WB_Backpack_Desert"] = "WillowbrookEffects.BackpackWeightReduction",
	["HM.WB_Backpack_Snow"]  = "WillowbrookEffects.BackpackWeightReduction",
	["HM.WB_Backpack_Black"] = "WillowbrookEffects.BackpackWeightReduction",
	["HM.cqnmBackpack"]      = "WillowbrookEffects.NiumaWeightReduction",
	["HM.WB_Vest21"]         = "WillowbrookEffects.VestWeightReduction",
	["HM.WB_Vest21_Desert"]  = "WillowbrookEffects.VestWeightReduction",
	["HM.WB_Vest21_Snow"]    = "WillowbrookEffects.VestWeightReduction",
	["HM.WB_Vest21_Black"]   = "WillowbrookEffects.VestWeightReduction",
	["HM.WB_LegBag"]         = "WillowbrookEffects.LegBagWeightReduction",
	["HM.WB_LegBag_Desert"]  = "WillowbrookEffects.LegBagWeightReduction",
	["HM.WB_LegBag_Snow"]    = "WillowbrookEffects.LegBagWeightReduction",
	["HM.WB_LegBag_Black"]   = "WillowbrookEffects.LegBagWeightReduction",
}

local function wrForOption(name)
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName(name)
	local v = opt and opt:getValue()
	if v == nil then
		return WR_DEFAULTS[name]
	end
	v = math.floor(v)
	if v < 0 then v = 0 elseif v > 100 then v = 100 end
	return v
end

local function wrForFull(fullType)
	local name = FULL2WROPT[fullType]
	if not name then
		return nil
	end
	return wrForOption(name)
end

local function wrForShort(shortType)
	local name = FULL2WROPT["HM." .. shortType]
	if not name then
		return nil
	end
	return wrForOption(name)
end

-- WeightReduction is copied from the item script into the instance at creation
-- time AND persisted in the save (InventoryContainer.save/load). Old items keep
-- whatever the old script said (e.g. backpack 49). Force instance values back to
-- the current sandbox-configured values on every sweep.

local function optionValue(name)
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName(name)
	if not opt then
		return nil
	end
	local v = opt:getValue()
	if v == nil or v <= 0 then
		return nil
	end
	return math.floor(v)
end

local function capForShort(shortType)
	local name = SHORT2OPT[shortType]
	if not name then
		return nil
	end
	return optionValue(name)
end

local function capForFull(fullType)
	local name = FULL2OPT[fullType]
	if not name then
		return nil
	end
	return optionValue(name)
end

local TRAIT_ORGANIZED = CharacterTrait and CharacterTrait.ORGANIZED
local TRAIT_DISORGANIZED = CharacterTrait and CharacterTrait.DISORGANIZED

local function finalCap(player, cap)
	if player then
		if TRAIT_ORGANIZED and player:hasTrait(TRAIT_ORGANIZED) then
			local c = math.floor(cap * 1.3)
			if c < cap + 1 then c = cap + 1 end
			return c
		elseif TRAIT_DISORGANIZED and player:hasTrait(TRAIT_DISORGANIZED) then
			local c = math.floor(cap * 0.7)
			if c < 1 then c = 1 end
			return c
		end
	end
	return cap
end

-- ★★ 不要往 bag 容器的 capacityI 字段里写 >50 的值（2026-10-12 修 4872 条刷屏）
-- 引擎 zombie/inventory/ItemContainer.setCapacity 里有这道校验：
--   挂在物品上的容器，若「写入前」的 capacityI 已 >MAX_CAPACITY_BAG(50)，就打一条
--   WARN "Attempting to set capacity of <物品>:<容器> over maximum capacity of 50"。
-- （注意判的是写入前的旧值，不是入参；赋值本身无条件执行，所以值确实写进去了。）
-- 于是只要沙盒容量 >50（本模组当前 BackpackCapacity/NiumaCapacity = 77），
-- 每一轮扫描的 setCapacity(77) 都会打一条 WARN → 上一场 3.42 小时累积 4872 条。
--
-- ★ 正确做法（= 浣熊市模组 RaccoonCityB42/common/media/lua/shared/BackpackCapacityOverride.lua 的做法）：
--   容量 >50 完全靠 Lua 元表钩子提供 —— 覆写 ItemContainer.__index 的
--   getEffectiveCapacity / hasRoomFor，直接返回沙盒值，**从不调用 setCapacity**，
--   因此压根不触碰引擎的 50 告警。本文件下方的 installHooks() 就是同一套机制。
-- ⇒ 钩子装上后就不再写 capacityI；只有在钩子不可用时才回退到写字段（并去重，避免同一值反复写）。
local hookInstalled = false
local appliedCap = {}

local function applyContainer(container, depth)
	if not container or depth > 6 then
		return
	end
	local items = container:getItems()
	if not items then
		return
	end
	for i = 0, items:size() - 1 do
		local item = items:get(i)
		if item then
			local short = item:getType()
			local wr = wrForShort(short)
			if wr and item:getWeightReduction() ~= wr then
				item:setWeightReduction(wr)
			end
			-- NOTE: item:getContainer() returns the PARENT container (for a bag
			-- lying in the player inventory that is the MAIN inventory!) - the
			-- bag's own inner container is item:getItemContainer(). Using the
			-- wrong one clobbered the player's main inventory capacity with the
			-- bag's cap ("weight limit locked after wearing the leg bag").
			if instanceof(item, "InventoryContainer") then
				local cap = capForShort(short)
				if cap then
					local c = item:getItemContainer()
					-- 钩子在装上 -> 读写都会经过 getEffectiveCapacity，不需要也不该写字段
					--（写 >50 只会触发引擎告警）。钩子缺失时才回退写字段，并按目标值去重。
					if c and not hookInstalled and appliedCap[c] ~= cap then
						c:setCapacity(cap)
						appliedCap[c] = cap
					end
					applyContainer(c, depth + 1)
				end
			end
		end
	end
end

-- the bug above persisted into saves (IsoPlayer.save -> ItemContainer.save
-- writes capacity, load reads it back): a main inventory whose capacity got
-- clobbered kept the wrong value across sessions and nothing ever restored
-- it - that is the "irreversible" part. Vanilla main inventory capacity is
-- 50 (ItemContainer field default). Put it back whenever it holds a value
-- only a bag could have produced: a configured bag cap, or anything under
-- 50 with no legitimate reason to be there.
local function repairMainInventory(player)
	local inv = player and player:getInventory()
	if not inv then
		return
	end
	local caps = {}
	for _, opt in pairs(SHORT2OPT) do
		local v = optionValue(opt)
		if v then
			caps[v] = true
		end
	end
	local now = inv:getCapacity()
	if caps[now] or now < 50 then
		inv:setCapacity(50)
	end
end

local function applyToPlayer(player)
	if not player then
		return
	end
	local inv = player:getInventory()
	if inv then
		applyContainer(inv, 0)
	end
end

local function applyToAll()
	local ps = IsoPlayer.getPlayers()
	if not ps then
		return
	end
	for i = 0, ps:size() - 1 do
		applyToPlayer(ps:get(i))
	end
end

local function installHooks()
	local cms = __classmetatables
	if not cms then
		return
	end

	local icMt = ItemContainer and ItemContainer.class and cms[ItemContainer.class]
	if icMt and icMt.__index then
		local idx = icMt.__index
		if idx.getEffectiveCapacity then
			local orig = idx.getEffectiveCapacity
			idx.getEffectiveCapacity = function(self, player)
				local cap = capForShort(self:getType())
				if cap then
					return finalCap(player, cap)
				end
				return orig(self, player)
			end
			-- ★ 钩子就位 = 容量 >50 已由 getEffectiveCapacity 提供 →
			--   之后不再往容器写 capacityI，避免引擎的 "over maximum capacity of 50" 告警。
			hookInstalled = true
		end
		if idx.hasRoomFor then
			local orig = idx.hasRoomFor
			idx.hasRoomFor = function(self, player, item)
				local cap = capForShort(self:getType())
				if cap then
					local now = self:getContentsWeight()
					local nCap = finalCap(player, cap)
					if type(item) == "number" then
						return item + now <= nCap
					elseif instanceof(item, "InventoryItem") then
						return item:getUnequippedWeight() + now <= nCap
					end
				end
				return orig(self, player, item)
			end
		end
	end

	local itMt = InventoryContainer and InventoryContainer.class and cms[InventoryContainer.class]
	if itMt and itMt.__index then
		local idx = itMt.__index
		if idx.getCapacity then
			local orig = idx.getCapacity
			idx.getCapacity = function(self)
				local cap = capForFull(self:getFullType())
				if cap then
					return cap
				end
				return orig(self)
			end
		end
		if idx.getEffectiveCapacity then
			local orig = idx.getEffectiveCapacity
			idx.getEffectiveCapacity = function(self, player)
				local cap = capForFull(self:getFullType())
				if cap then
					return finalCap(player, cap)
				end
				return orig(self, player)
			end
		end
		if idx.getWeightReduction then
			local orig = idx.getWeightReduction
			idx.getWeightReduction = function(self)
				local wr = wrForFull(self:getFullType())
				if wr then
					return wr
				end
				return orig(self)
			end
		end
	end
end

safeEvent("OnGameStart", function()
	installHooks()
	applyToAll()
	local p = getSpecificPlayer and getSpecificPlayer(0)
	if p then
		repairMainInventory(p)
	end
end)
safeEvent("OnCreatePlayer", function(playerNum, player)
	applyToPlayer(player)
	repairMainInventory(player)
end)
Events.EveryTenMinutes.Add(safeEvent("EveryTenMinutes", applyToAll))
if Events.OnClothingUpdated then
	safeEvent("OnClothingUpdated", function()
		applyToAll()
		-- wearing/unequipping a bag used to leave the main inventory clobbered
		local ps = IsoPlayer.getPlayers()
		if not ps then
			return
		end
		for i = 0, ps:size() - 1 do
			repairMainInventory(ps:get(i))
		end
	end)
end
if Events.OnServerStarted then
	safeEvent("OnServerStarted", function()
		installHooks()
	end)
end

-- ★ 文件加载时就试着装一次钩子：OnCreatePlayer 可能早于 OnGameStart 触发，
--   若等到 OnGameStart 才装，第一次 applyToPlayer 会走"回退写字段"分支从而白打一条告警。
--   重复安装是安全的（包装后的钩子命中自身类型时直接返回，不会串链）。
pcall(installHooks)
