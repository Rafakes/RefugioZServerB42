if WB_FL_LOADED then return end
WB_FL_LOADED = true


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

-- ★★ 2026-10-16 接入品阶/词条系统（用户：「把其余锻造类武器全部加进词条系统」）：
--   · 门禁：优秀档 [无畏] 封印（tooltip「【未觉醒】击杀 0 / 50 后解锁「无畏」」），
--     精良(50 杀) 起生效 —— 判据 WB_RHT.lineUnlocked(w, fullType, 1)。
--     未解锁时不但不回体力，连「攻速 ×2」的增益也不会挂上（会顺手还原）。
--   · 数值：体力回复速度改读 WB_RHT.fxValue("WuweiRegen")
--     = 基础 0.3%/秒 + 每次抽到「无畏」本命词条 +10~20%（相对基准）。
local WEAPON_FULLTYPE = "Base.Zilongchangqiang"
local LINE_INDEX      = 1

local ENDURANCE_REGEN     = 0.00005   -- 兜底值（= 0.3%/秒 ÷ 100 ÷ 60 tick）；真值读 WB_RHT.FX.WuweiRegen
local DEBUG               = false

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

-- ★ 品阶门禁（见上方 2026-10-16 说明）
local function unlocked(w)
	if w == nil then return false end
	if WB_RHT ~= nil and type(WB_RHT.lineUnlocked) == "function" then
		local ok, r = pcall(WB_RHT.lineUnlocked, w, WEAPON_FULLTYPE, LINE_INDEX)
		return ok and r == true
	end
	return true
end

-- ★ 本命词条「无畏」换算：每 tick 回多少体力
--   返回单位 = 每秒回复 %  ⇒ /100 变 0..1 标度，/60 变每 tick
--   ★ 这个值只在升级抽到/丢掉「无畏」词条时才会变，而本函数是【每 tick】调的
--     ⇒ 按武器缓存 + 每 30 tick 重算一次，避免每帧解析词条表。
local regenItem, regenVal, regenTick = nil, nil, 0
local function tickRegen(w)
	regenTick = regenTick + 1
	if regenVal ~= nil and regenItem == w and regenTick % 30 ~= 0 then return regenVal end
	local v = nil
	if WB_RHT ~= nil and type(WB_RHT.fxOfWeapon) == "function" then
		local ok, r = pcall(WB_RHT.fxOfWeapon, "WuweiRegen", w)
		if ok and type(r) == "number" and r > 0 then v = r / 100 / 60 end
	end
	regenItem, regenVal = w, (v or ENDURANCE_REGEN)
	return regenVal
end

if DEBUG then print("[Fearless] loaded, weapon: " .. WEAPON_FULLTYPE .. " (gated by tier)") end

local BUFFED = false
local buffedItem = nil   -- the weapon the buff was applied to

local function repairIfBuffed(item)
    if item == nil then return false end
    local ok, wasBuffed = pcall(function()
        return item:getModData().fl_buffed == true
    end)
    if ok and wasBuffed then
        pcall(function()
            local md = item:getModData()
            if md.fl_swing then item:setSwingTime(md.fl_swing) end
            if md.fl_minswing then item:setMinimumSwingTime(md.fl_minswing) end
            md.fl_buffed = nil
        end)
        if DEBUG then print("[Fearless] repaired swing time from ModData") end
        return true
    end
    return false
end

safeEvent("OnEquipPrimary", function(player, item)
    if item ~= nil and item:getFullType() == WEAPON_FULLTYPE then
        if repairIfBuffed(item) then BUFFED = false end
    end
end)

safeEvent("OnGameStart", function()
    pcall(function()
        local p = getSpecificPlayer(0)
        if p ~= nil and repairIfBuffed(p:getPrimaryHandItem()) then BUFFED = false end
    end)
end)

safeEvent("OnTick", function()
    pcall(function()
        local p = getSpecificPlayer(0)
        if p == nil or p:isDead() then return end
        local wielding = false
        local w = p:getPrimaryHandItem()
        if w ~= nil and w:getFullType() == WEAPON_FULLTYPE and effectsOn() and unlocked(w) then
            wielding = true
        end

        if wielding and (not BUFFED) then

            pcall(function()
                local md = w:getModData()
                if md.fl_swing == nil then md.fl_swing = w:getSwingTime() end
                if md.fl_minswing == nil then md.fl_minswing = w:getMinimumSwingTime() end
                if md.fl_speed == nil then md.fl_speed = w:getBaseSpeed() end
                md.fl_buffed = true
                w:setSwingTime(md.fl_swing * 0.5)
                w:setMinimumSwingTime(md.fl_minswing * 0.5)
                w:setBaseSpeed(md.fl_speed * 2)
                buffedItem = w
                if DEBUG then
                    print("[Fearless] buff on: swing " .. string.format("%.2f", md.fl_swing)
                          .. " -> " .. string.format("%.2f", md.fl_swing * 0.5)
                          .. ", baseSpeed " .. string.format("%.2f", md.fl_speed)
                          .. " -> " .. string.format("%.2f", md.fl_speed * 2))
                end
            end)
            BUFFED = true
        elseif (not wielding) and BUFFED then

            pcall(function()
                -- w is already the NEW hand item here; restore the weapon
                -- the buff was actually applied to
                local target = buffedItem or w
                local md = target and target:getModData()
                if md and md.fl_buffed then
                    if md.fl_swing then target:setSwingTime(md.fl_swing) end
                    if md.fl_minswing then target:setMinimumSwingTime(md.fl_minswing) end
                    if md.fl_speed then target:setBaseSpeed(md.fl_speed) end
                    md.fl_buffed = nil
                end
            end)
            buffedItem = nil
            BUFFED = false
            if DEBUG then print("[Fearless] buff off (unequipped)") end
        end

        if wielding then

            pcall(function() p:getStats():set(CharacterStat.PANIC, 0) end)

            pcall(function()
                local stats = p:getStats()
                local e = stats:get(CharacterStat.ENDURANCE)
                if e < 1.0 then
                    stats:set(CharacterStat.ENDURANCE, math.min(1.0, e + tickRegen(w)))
                end
            end)
        end
    end)
end)
