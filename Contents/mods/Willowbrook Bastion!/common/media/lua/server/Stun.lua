if WB_STUN_LOADED then return end
WB_STUN_LOADED = true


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

local STUN_CHANCE = 10   -- 基础值（WB_RHT.FX.StunChance）；会被「僵直」词条累加（每次 +5~10%）
local STUN_MS = 2000

local DEBUG = false

-- ★★ 2026-10-15：本命词条「僵直」——每次抽到几率 +5~10%。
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

if DEBUG then print("[Stun] loaded, weapon: " .. WEAPON_FULLTYPE) end

local STUNNED = {}

local function playerAlive(p)
    if not p then return false end
    local ok, dead = pcall(function() return p:isDead() end)
    return ok and not dead
end

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
    if not weapon or not zombie or not wielder then return end
    if not instanceof(wielder, "IsoPlayer") then return end
    if not instanceof(zombie, "IsoZombie") then return end
    if wielder:getVehicle() then return end
    if zombie:isDead() then return end
    if wielder:getPrimaryHandItem() ~= weapon then return end
    if weapon:getFullType() ~= WEAPON_FULLTYPE then return end
    if not effectsOn() then return end
    -- ★ 品阶门禁（WB_RingHiltTier_Def.PROFILES["Base.Epoxy Fiberglass Stick"]）：
    --   [僵直] 是 tooltip 第 2 行，优秀档封印，精良(50 杀) 起解锁。
    --   [气势] 是第 1 行，不受影响。
    if WB_RHT ~= nil and WB_RHT.lineUnlocked ~= nil then
        local oku, vu = pcall(WB_RHT.lineUnlocked, weapon, WEAPON_FULLTYPE, 2)
        if not (oku and vu) then return end
    end

    local chance = fx("StunChance", weapon, STUN_CHANCE)
    local roll = ZombRand(100)
    if DEBUG then print("[Stun] hit! roll " .. roll .. "/" .. chance) end
    if roll >= chance then return end

    STUNNED[zombie] = getTimestampMs() + STUN_MS
    pcall(function() zombie:setStaggerBack(true) end)
    pcall(function() zombie:setTarget(nil) end)
    if playerAlive(wielder) then
        pcall(function() wielder:setHaloNote(getText("Tooltip_ep_st"), 180, 120, 255, 100) end)
    end
    if DEBUG then print("[Stun] **STAGGERED** zombie for " .. STUN_MS .. "ms") end
end)

safeEvent("OnTick", function()
    pcall(function()
        local now = getTimestampMs()
        for z, exp in pairs(STUNNED) do
            local ok, dead = pcall(function() return z:isDead() end)
            if not ok or dead then
                STUNNED[z] = nil
            elseif now >= exp then
                pcall(function() z:setStaggerBack(false) end)
                STUNNED[z] = nil
            else
                pcall(function() z:setTarget(nil) end)
            end
        end
    end)
end)
