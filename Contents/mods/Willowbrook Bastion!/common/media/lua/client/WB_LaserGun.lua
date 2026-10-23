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

-- 喵喵激光枪：无限能量 + 强制低伤害/低射速 + 永远处于"已上膛"状态
-- 物品实例会缓存部分枪械属性（老枪永远保留旧数值），所以每 300ms 强制校正一次
local LASER_MINDMG = 0.001
local LASER_MAXDMG = 0.01
local LASER_SWING  = 0.33
local LASER_CYCLIC = 1.05
local CLIP = 99

local lastTick = 0

-- 把枪打到"随时可击发"的状态，等价于原版「上膛(rack)」之后的枪况。
-- 为什么必须由 mod 自己写：本枪 WeaponReloadType = handgun 但**没有 MagazineType**，
-- 原版 ISReloadWeaponAction.canRack 里那条"给膛内补一发"的分支要求
-- `haveChamber() and not isRoundChambered() and getMagazineType()` ——
-- getMagazineType() 为 nil，走不到；于是原版换弹流程只会装满弹匣、永远不往膛里塞子弹，
-- 表现就是「刷出来的枪必须手动退弹/上膛一次才能击发」。
-- 原版 rack 成功后的枪况（见 ISRackFirearm:rackBullet）= 下面这三个 set + 弹量足够。
local function arm(item)
    pcall(function()
        item:setJammed(false)
        item:setSpentRoundChambered(false)
        if item:haveChamber() then
            item:setRoundChambered(true)
        end
    end)
    if item:getCurrentAmmoCount() < CLIP then
        item:setCurrentAmmoCount(CLIP)
    end
end

local function enforce(item)
    pcall(function()
        if math.abs(item:getMinDamage() - LASER_MINDMG) > 1e-6 then
            item:setMinDamage(LASER_MINDMG)
        end
        if math.abs(item:getMaxDamage() - LASER_MAXDMG) > 1e-6 then
            item:setMaxDamage(LASER_MAXDMG)
        end
        if math.abs(item:getSwingTime() - LASER_SWING) > 1e-6 then
            item:setSwingTime(LASER_SWING)
        end
        if math.abs(item:getCyclicRateMultiplier() - LASER_CYCLIC) > 1e-6 then
            item:setCyclicRateMultiplier(LASER_CYCLIC)
        end
    end)
    arm(item)
end

local function onPlayerUpdate(playerObj)
    -- 手上的枪：立即校正 + 回满弹药 + 保证已上膛
    local w = playerObj:getPrimaryHandItem()
    if w and w:getType() == "WB_LaserGun" then
        enforce(w)
    end
    -- 背包里的枪：每 300ms 扫一次，防止旧枪拿出来还是高伤害/未上膛
    local now = getTimestampMs()
    if now - lastTick < 300 then return end
    lastTick = now
    local items = playerObj:getInventory():getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item and item:getType() == "WB_LaserGun" then
            enforce(item)
        end
    end
end

Events.OnPlayerUpdate.Add(safeEvent("OnPlayerUpdate", onPlayerUpdate))

-- 开枪瞬间兜底：本发子弹结算前把"已上膛"补回去，连发中间不会卡壳
safeEvent("OnWeaponSwing", function(player, weapon)
    if not player or not weapon then return end
    if weapon:getType() == "WB_LaserGun" then
        arm(weapon)
    end
end)
