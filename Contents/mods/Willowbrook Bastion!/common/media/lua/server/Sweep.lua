if WB_SWEEP_LOADED then return end
WB_SWEEP_LOADED = true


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

local WEAPON_FULLTYPE = "Base.Maiduo`s Spear"

local SWEEP_CHANCE    = 15     -- 基础值（WB_RHT.FX.SweepChance）；会被「横扫」词条累加
local SWEEP_ARC_DOT   = 0.35
local SWEEP_RADIUS    = 2.4
local SWEEP_MAX_TOTAL = 6      -- 基础值（WB_RHT.FX.SweepTargets）；会被「横扫」词条累加（每次 +1~2）

local DEBUG = false

-- ★★ 2026-10-15：本命词条「横扫」——每次抽到，几率 +2~5%、单次命中上限 +1~2。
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

if DEBUG then print("[Sweep] loaded (15% proc, up to " .. SWEEP_MAX_TOTAL .. " targets), weapon: " .. WEAPON_FULLTYPE) end

local HP_CACHE = {}
local PENDING = {}

local function playerAlive(p)
    if not p then return false end
    local ok, dead = pcall(function() return p:isDead() end)
    return ok and not dead
end

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
    if not effectsOn() then return end
    if weapon and weapon:getFullType() == WEAPON_FULLTYPE then
        -- ★ 品阶门禁（WB_RingHiltTier_Def.PROFILES["Base.Maiduo`s Spear"]）：
        --   [横扫] 是 tooltip 第 2 行，优秀档封印，精良(50 杀) 起解锁。
        --   [同心] 是第 1 行，不受影响。
        local hand = nil
        if wielder ~= nil and wielder.getPrimaryHandItem then
            pcall(function() hand = wielder:getPrimaryHandItem() end)
        end
        if hand ~= nil and hand:getFullType() == WEAPON_FULLTYPE
           and WB_RHT ~= nil and WB_RHT.lineUnlocked ~= nil then
            local oku, vu = pcall(WB_RHT.lineUnlocked, hand, WEAPON_FULLTYPE, 2)
            if not (oku and vu) then return end
        end

        local cur = zombie:getHealth()
        local cached = HP_CACHE[zombie]
        local pre = cached
        if pre == nil or cur > pre then pre = cur end

        local chance  = fx("SweepChance",  weapon, SWEEP_CHANCE)
        local maxTot  = fx("SweepTargets", weapon, SWEEP_MAX_TOTAL)

        local roll = ZombRand(100)
        if DEBUG then
            print("[Sweep] hit! roll " .. roll .. "/" .. chance
                  .. (roll < chance and " -> **SWEEP**" or ""))
        end
        if roll < chance then
            PENDING[#PENDING + 1] = { z = zombie, p = wielder, pre = pre, t = 8, w = weapon, max = maxTot }
        end
    end
end)

local function resolveQueue(entry)
    pcall(function()
        local z = entry.z
        if z == nil or z:isDead() then return end
        local p = entry.p
        if not playerAlive(p) then return end

        local dmg = entry.pre - z:getHealth()
        if dmg < 0.5 then
            dmg = (entry.w and entry.w.getMaxDamage and entry.w:getMaxDamage()) or 2.5
        end
        if DEBUG then print("[Sweep] primary dmg=" .. string.format("%.2f", dmg)) end

        local zl = getCell() and getCell():getZombieList()
        if not zl then return end

        local px, py = p:getX(), p:getY()
        local r2 = SWEEP_RADIUS * SWEEP_RADIUS
        -- ★ 横扫命中上限：取触发那次记录的词条累计值（含本体，故 -1 为额外目标数）
        local maxTotal = tonumber(entry.max) or SWEEP_MAX_TOTAL
        if maxTotal < 1 then maxTotal = 1 end
        local extra = maxTotal - 1
        local hitCount = 0

        for i = 0, zl:size() - 1 do
            if extra <= 0 then break end
            local obj = zl:get(i)
            if obj and obj ~= z and instanceof(obj, "IsoZombie") and not obj:isDead() then
                local dx = obj:getX() - px
                local dy = obj:getY() - py
                local d2 = dx * dx + dy * dy
                if d2 > 0.0001 and d2 <= r2 then
                    local dot = p:getDotWithForwardDirection(obj:getX(), obj:getY())
                    if dot and dot >= SWEEP_ARC_DOT then
                        local after = obj:getHealth() - dmg
                        obj:setHealth(after)
                        obj:addRandomVisualDamages()
                        hitCount = hitCount + 1
                        extra = extra - 1
                        if DEBUG then
                            print("[Sweep] splash dmg=" .. string.format("%.2f", dmg))
                        end
                        if after <= 0 then
                            obj:Kill(p)
                        end
                    end
                end
            end
        end

        if hitCount > 0 then
            local t = getText("Tooltip_md_sw")
            if t == nil or t == "Tooltip_md_sw" then t = "Sweep!" end
            p:setHaloNote(t, 255, 190, 60, 100)
            if DEBUG then print("[Sweep] swept " .. (hitCount + 1) .. " targets total.") end
        end
    end)
end

local tickAccum = 0
safeEvent("OnTick", function()
    tickAccum = tickAccum + 1

    if tickAccum % 10 == 0 then
        pcall(function()
            HP_CACHE = {}
            local pl = getSpecificPlayer(0)
            if pl ~= nil and not pl:isDead() then
                local cell = getCell()
                local zombies = cell and cell:getZombieList()
                if zombies then
                    local px, py = pl:getX(), pl:getY()
                    for i = 0, zombies:size() - 1 do
                        local zb = zombies:get(i)
                        if zb and not zb:isDead() then
                            local dx, dy = zb:getX() - px, zb:getY() - py
                            if dx * dx + dy * dy <= 9 then
                                HP_CACHE[zb] = zb:getHealth()
                            end
                        end
                    end
                end
            end
        end)
    end

    if #PENDING > 0 then
        pcall(function()
            local keep = {}
            for i = 1, #PENDING do
                local e = PENDING[i]
                e.t = e.t - 1
                if e.t <= 0 then
                    resolveQueue(e)
                else
                    keep[#keep + 1] = e
                end
            end
            PENDING = keep
        end)
    end
end)
