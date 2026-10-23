if WB_MOM_LOADED then return end
WB_MOM_LOADED = true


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

local WEAPON_FULLTYPE = "Base.Epoxy Fiberglass Stick"

local RESTORE_CHANCE    = 10     -- 基础值（WB_RHT.FX.MomentumChance）；会被「气势」词条累加
local ENDURANCE_RESTORE = 0.02   -- 基础值（WB_RHT.FX.MomentumEndur = 2%）；会被「气势」词条累加
local DEBUG             = false

-- ★★ 2026-10-15：本命词条「气势」——每次抽到，几率 +2~5%、回复耐力 +1~2%。
--   实际数值由 WB_RHT.fxOfWeapon 从武器 modData 的 WBRHT_AFFIX 里累加得出。
--   WB_RHT 未加载时回落基础常量（保持旧行为）。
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

if DEBUG then print("[Momentum] loaded, weapon: " .. WEAPON_FULLTYPE) end

local XP_CHECK_INTERVAL = 10
local XP_PERK = Perks.Blunt

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
    if not weapon or not wielder or not zombie then return end
    if not instanceof(wielder, "IsoPlayer") then return end
    if not instanceof(zombie, "IsoZombie") then return end
    if wielder:getVehicle() then return end
    if wielder:getPrimaryHandItem() ~= weapon then return end
    if weapon:getFullType() ~= WEAPON_FULLTYPE then return end
    if not effectsOn() then return end

    -- ★ 气势：几率与回复量都按词条累计后的实际值（每次抽到 +2~5% / +1~2%）
    local chance  = fx("MomentumChance", weapon, RESTORE_CHANCE)
    local restore = fx("MomentumEndur",  weapon, ENDURANCE_RESTORE * 100) / 100

    local roll = ZombRand(100)
    if DEBUG then
        print("[Momentum] hit! roll " .. roll .. "/" .. chance
              .. (roll >= chance and " -> no" or " -> **RESTORE**"))
    end
    if roll >= chance then return end

    pcall(function()

        local stats = wielder:getStats()
        local before = stats:get(CharacterStat.ENDURANCE)
        stats:set(CharacterStat.ENDURANCE, math.min(1.0, before + restore))
        if DEBUG then
            print("[Momentum] endurance " .. string.format("%.2f", before)
                  .. " -> " .. string.format("%.2f", stats:get(CharacterStat.ENDURANCE)))
        end
    end)
end)

local XP_STATE = nil

local function isWielding(player)
    if player == nil or player:isDead() then return false end
    local w = player:getPrimaryHandItem()
    return w ~= nil and w:getFullType() == WEAPON_FULLTYPE and effectsOn()
end

local tickAccum = 0
safeEvent("OnTick", function()
    tickAccum = tickAccum + 1
    if tickAccum < XP_CHECK_INTERVAL then return end
    tickAccum = 0

    pcall(function()
        local p = getSpecificPlayer(0)
        if not isWielding(p) then
            XP_STATE = nil
            return
        end

        local cur = p:getXp():getXP(XP_PERK)
        if XP_STATE == nil then
            XP_STATE = { xp = cur }
            return
        end

        local delta = cur - XP_STATE.xp
        if delta > 0.001 then
            local isEcho = XP_STATE.lastBonus ~= nil
                           and math.abs(delta - XP_STATE.lastBonus) < 0.001
            if isEcho then
                XP_STATE.xp = cur
                XP_STATE.lastBonus = nil
            else
                p:getXp():AddXP(XP_PERK, delta, false, false, false, false)
                XP_STATE.lastBonus = delta
                XP_STATE.xp = p:getXp():getXP(XP_PERK)
                if DEBUG then
                    print("[Momentum] xp bonus +" .. string.format("%.3f", delta))
                end
            end
        else
            XP_STATE.xp = cur
            XP_STATE.lastBonus = nil
        end
    end)
end)
