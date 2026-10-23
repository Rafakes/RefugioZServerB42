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

-- 七宝狩猎（尖叫鸡）：无限"鸡蛋" + 强制低伤害/射速 + 永远处于"已上膛"状态
-- 连发射速 = M16 的 50%（RecoilDelay=35 是主旋钮：192 用 15≈M16×1.2，M16≈18，一半≈35）
local GUN_MINDMG = 0.001
local GUN_MAXDMG = 0.01
local GUN_SWING  = 0.5
local GUN_CYCLIC = 0.5
local GUN_RECOIL = 14
local CLIP = 99

-- ★ 开枪动画速度（手感总旋钮，觉得射速不对就只改这一个数）
-- 七宝的 SwingAnim = Handgun，而手qiang动画的 m_SpeedScale 读的是
-- `singleShootSpeed`（见原版 AnimSets/player/ranged/handgun/HandgunDefault.xml）。
-- 但引擎 SwipeStatePlayer.enter 只在「非 Auto」分支才写这个变量：
--     if (player.getFireMode().equals("Auto")) { setVariable("autoShootSpeed", ...) }   // 七宝走这支
--     else { setVariable("singleShootSpeed", max(0.5, 0.8 * getRecoilDelay(chr)/getRecoilDelay())) }
-- 七宝是 FireMode = Auto，所以引擎**永远不更新** singleShootSpeed，
-- 它会一直沿用"上一把枪"留下的值：
--   · 用喵喵(单发)开过枪 -> 残留 0.8     -> 七宝射速/姿势变成喵喵的
--   · 用 QBZ192/步枪开过枪 -> 残留 3.0（WB_GunFix 为那几把枪写的）-> 动画飞快、姿势会扭曲
-- 这里由 mod 自己钉死，保证任何情况下七宝都是同一个手感。
-- 默认 0.5 = 它自己的 CyclicRateMultiplier，也约等于"引擎若把它当单发枪会算出的值"。
local GUN_ANIM_SPEED = 0.5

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
        if math.abs(item:getMinDamage() - GUN_MINDMG) > 1e-6 then
            item:setMinDamage(GUN_MINDMG)
        end
        if math.abs(item:getMaxDamage() - GUN_MAXDMG) > 1e-6 then
            item:setMaxDamage(GUN_MAXDMG)
        end
        if math.abs(item:getSwingTime() - GUN_SWING) > 1e-6 then
            item:setSwingTime(GUN_SWING)
        end
        if math.abs(item:getCyclicRateMultiplier() - GUN_CYCLIC) > 1e-6 then
            item:setCyclicRateMultiplier(GUN_CYCLIC)
        end
        if item:getRecoilDelay() ~= GUN_RECOIL then
            item:setRecoilDelay(GUN_RECOIL)
        end
    end)
    arm(item)
end

local function onPlayerUpdate(playerObj)
    -- 手上的鸡：立即校正 + 回满弹药 + 保证已上膛 + 钉住开枪动画速度
    local w = playerObj:getPrimaryHandItem()
    if w and w:getType() == "WB_ChickenGun" then
        enforce(w)
        pcall(function() playerObj:setVariable("singleShootSpeed", GUN_ANIM_SPEED) end)
    end
    -- 背包里的鸡：每 300ms 扫一次，防止旧实例还是旧数值
    local now = getTimestampMs()
    if now - lastTick < 300 then return end
    lastTick = now
    local items = playerObj:getInventory():getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item and item:getType() == "WB_ChickenGun" then
            enforce(item)
        end
    end
end

Events.OnPlayerUpdate.Add(safeEvent("OnPlayerUpdate", onPlayerUpdate))

-- 开枪瞬间兜底：本发子弹结算前把"已上膛"和动画速度补回去，
-- 连发中间不会卡壳、也不会被上一把枪的残留速度带跑。
safeEvent("OnWeaponSwing", function(player, weapon)
    if not player or not weapon then return end
    if weapon:getType() == "WB_ChickenGun" then
        arm(weapon)
        pcall(function() player:setVariable("singleShootSpeed", GUN_ANIM_SPEED) end)
    end
end)
