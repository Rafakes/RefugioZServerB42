if WB_DS_LOADED then return end
WB_DS_LOADED = true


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

-- ══════════════════════════════════════════════════════════════════════════
-- [同心] 少女之枪（Base.Maiduo`s Spear）
--
-- ★★★ 2026-10-15 重做（用户要求「真实暴击伤害不受任何负面影响」）：
--   旧版做法是触发时 setCriticalChance(100) 把武器暴击率顶到 100，指望引擎
--   自己在下一击算暴击伤害，随后按实测伤害再补一份。这条路子有两个硬伤：
--     1) 引擎的暴击【不是】由武器暴击率单独决定：
--        IsoZombie.Hit → IsoGameCharacter.Hit → processHitDamage 里真正乘伤害的
--        分支是 `if (attacker.isCriticalHit() && !flag) dmg *= max(2.0, w.getCriticalDamageMultiplier())`，
--        即只认攻击者身上的 isCriticalHit 标志；而这个标志由 IsoPlayer.calculateCritChance()
--        掷骰得出，里面会扣耐力 moodle(−5×级)、负重 moodle(−5×级)、恐慌 moodle(−1.3×级)、
--        体重偏差等 ⇒ **玩家越累越背得多，同心越不出暴击**（正是用户抱怨的点）。
--     2) 玩家「指向地面」时（isAimAtFloor）引擎走的是 max(5.0, 倍率) 那条支线，倍率被覆盖，
--        补伤口径对不上。
--   ⇒ 现在【完全自己算】：触发后记住本次的爆伤系数 cdmg（基础 200 = 伤害 ×3），
--      下一击结算时按【实测掉的真实血量】补足 —— 伤害多少就按多少算，与任何负面状态无关。
--
--   modData 里不再写 ds_crit / ds_buffed（不再改武器暴击率），
--   名字里的「必定暴击」由我们自己兑现：下一击伤害必然被抬到 ×(1 + cdmg/100)。
-- ══════════════════════════════════════════════════════════════════════════

local WEAPON_FULLTYPE = "Base.Maiduo`s Spear"

local CHANCE    = 20    -- 基础触发几率（WB_RHT.FX.ResonanceChance）；会被「同心」词条累加
local CDMG_BASE = 200   -- 基础爆伤加成 %（WB_RHT.FX.ResonanceCdmg）；会被「同心」词条累加
local BUFF_TIME = 6
local DEBUG     = false

-- ★★ 本命词条「同心」：每次抽到 触发几率 +5~10%、爆伤 +20~40%。
--   实际值从武器 modData 的 WBRHT_AFFIX 累加得出；WB_RHT 缺失时回落基础常量。
local function fx(name, weapon, fallback)
	if WB_RHT ~= nil and type(WB_RHT.fxOfWeapon) == "function" then
		local ok, v = pcall(WB_RHT.fxOfWeapon, name, weapon)
		if ok and type(v) == "number" and v > 0 then return v end
	end
	return fallback
end

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

if DEBUG then print("[DoubleStrike] loaded v4 (self-computed crit damage), weapon: " .. WEAPON_FULLTYPE) end

local PENDING = nil
local TICKS_PER_SEC = 60

local DMG_QUEUE = nil
local HP_CACHE = {}
local CACHE_INTERVAL = 10
local cacheTick = 0

local function halo(p, ints)
	if p == nil then return end
	pcall(function() p:setHaloNote(getText("Tooltip_ds_buff"), 255, 210, 80, ints or 100) end)
end

local function clearBuff(why)
	if not PENDING then return end
	if PENDING.player then
		pcall(function() PENDING.player:setHaloNote("") end)
	end
	if DEBUG then print("[DoubleStrike] buff cleared (" .. why .. ")") end
	PENDING = nil
end

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)

    -- 记录这一击的出手前后血量：下一个 tick 用差值算出【引擎真实扣掉的血】
    if weapon and zombie and weapon:getFullType() == WEAPON_FULLTYPE then
        local cur = zombie:getHealth()
        local cached = HP_CACHE[zombie]
        local pre = cached
        if pre == nil or cur > pre then pre = cur end
        DMG_QUEUE = { z = zombie, pre = pre, player = wielder,
                      crit = (PENDING ~= nil),
                      cdmg = PENDING and PENDING.cdmg or 0,
                      t = 8 }
    end

    -- 缓冲期内再次命中 ⇒ 这一击就是「同心一击」，消耗掉缓冲
    if PENDING then
        if weapon ~= nil and weapon == PENDING.weapon then
            clearBuff("resonance hit landed")
        end
        return
    end

    if not weapon or not zombie or not wielder then return end
    if not instanceof(wielder, "IsoPlayer") then return end
    if not instanceof(zombie, "IsoZombie") then return end
    if wielder:getVehicle() then return end
    if zombie:isDead() then return end
    if wielder:getPrimaryHandItem() ~= weapon then return end
    if weapon:getFullType() ~= WEAPON_FULLTYPE then return end

    if not effectsOn() then return end

    local chance = fx("ResonanceChance", weapon, CHANCE)
    local roll = ZombRand(100)
    if DEBUG then
        print("[DoubleStrike] hit! roll " .. roll .. "/" .. chance
              .. (roll >= chance and " -> no" or " -> **TRIGGER** next hit boosted"))
    end
    if roll >= chance then return end

    PENDING = {
        player  = wielder,
        weapon  = weapon,
        cdmg    = fx("ResonanceCdmg", weapon, CDMG_BASE),   -- 本次一击的爆伤系数（%）
        ticks   = BUFF_TIME * TICKS_PER_SEC,
        refresh = 0,
    }
    halo(wielder)

    if DEBUG then print("[DoubleStrike] resonance armed, cdmg=" .. tostring(PENDING.cdmg) .. "%") end
end)

safeEvent("OnTick", function()

    -- 血量缓存（10 tick 刷新一次，避免每帧遍历僵尸列表）
    pcall(function()
        cacheTick = cacheTick + 1
        if cacheTick >= CACHE_INTERVAL then
            cacheTick = 0
            HP_CACHE = {}
            local p = getSpecificPlayer(0)
            if p ~= nil and (not p:isDead()) then
                local w = p:getPrimaryHandItem()
                if w ~= nil and w:getFullType() == WEAPON_FULLTYPE then
                    local cell = getCell()
                    local zombies = cell and cell:getZombieList()
                    if zombies then
                        local px, py = p:getX(), p:getY()
                        for i = 0, zombies:size() - 1 do
                            local zb = zombies:get(i)
                            if zb and (not zb:isDead()) then
                                local dx, dy = zb:getX() - px, zb:getY() - py
                                if dx * dx + dy * dy <= 9 then
                                    HP_CACHE[zb] = zb:getHealth()
                                end
                            end
                        end
                    end
                end
            end
        end
    end)

    -- 「同心一击」结算：按实测伤害补足爆伤
    if DMG_QUEUE then
        DMG_QUEUE.t = DMG_QUEUE.t - 1
        if DMG_QUEUE.t <= 0 then
            local q = DMG_QUEUE
            DMG_QUEUE = nil
            pcall(function()
                local z = q.z
                if z == nil or z:isDead() then return end
                local hp = z:getHealth()
                local dmg = q.pre - hp                    -- 引擎实际扣掉的血（真实伤害）
                if dmg <= 0.01 then return end

                if q.crit then
                    -- ★ 爆伤 = 实测伤害 × cdmg% —— 完全由我们算，不受任何负面状态影响
                    local mult  = (tonumber(q.cdmg) or CDMG_BASE) / 100
                    local extra = dmg * mult
                    local after = math.max(0, hp - extra)
                    z:setHealth(after)
                    pcall(function() z:setStaggerBack(true) end)
                    pcall(function() z:addRandomVisualDamages() end)
                    if DEBUG then
                        print("[DoubleStrike] resonance: dmg=" .. string.format("%.2f", dmg)
                              .. " cdmg=" .. tostring(q.cdmg) .. "%"
                              .. " extra=" .. string.format("%.2f", extra)
                              .. " hp " .. string.format("%.2f", hp)
                              .. " -> " .. string.format("%.2f", after))
                    end
                    if (not z:isDead()) and after <= 0 then
                        pcall(function() z:Kill(q.player or getSpecificPlayer(0)) end)
                    end
                elseif DEBUG then
                    print("[DoubleStrike] hit dmg=" .. string.format("%.2f", dmg))
                end
            end)
        end
    end

    if not PENDING then return end
    PENDING.ticks = PENDING.ticks - 1
    PENDING.refresh = PENDING.refresh + 1

    if PENDING.refresh >= 30 then
        PENDING.refresh = 0
        if PENDING.player and (not PENDING.player:isDead()) then
            halo(PENDING.player, 60)
        end
    end
    if PENDING.ticks <= 0 then
        clearBuff("timeout")
    end
end)
