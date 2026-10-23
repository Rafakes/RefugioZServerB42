if WB_SW_LOADED then return end
WB_SW_LOADED = true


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

local WEAPON_FULLTYPE = "Base.Hanjian"

local CHANCE     = 10     -- [王道] 基础击倒几率（WB_RHT.FX.WangdaoChance）；会被「王道」词条累加
local RADIUS     = 3
local SOUND      = "ZombieBurning"

-- Weifeng: zombies knocked down shortly after being hit by this weapon
-- have EXEC_CHANCE percent chance to be executed outright.
local EXEC_CHANCE = 2     -- [威风] 基础处决几率（WB_RHT.FX.WeifengChance）；会被「威风」词条累加
local EXEC_WINDOW = 5000

-- ★★ 2026-10-15：本命词条（秦皇剑）——[王道] 每次抽到击倒几率 +5~10%；
--   [威风] 每次抽到 处决几率 +2~5%。实际值从武器 modData 的 WBRHT_AFFIX 累加得出。
local function fx(name, weapon, fallback)
	if WB_RHT ~= nil and type(WB_RHT.fxOfWeapon) == "function" then
		local ok, v = pcall(WB_RHT.fxOfWeapon, name, weapon)
		if ok and type(v) == "number" and v > 0 then return v end
	end
	return fallback
end

-- Noble: LongBlade XP gain is doubled while this weapon is held.
-- NOTE: an earlier version granted +2 LongBlade levels via setPerkLevelDebug.
-- That API desyncs the XP pool from the perk level: the skill panel shows
-- garbage values (e.g. "75/75") and XP can stop registering after switching
-- weapons. Level hacking was removed entirely; doubling XP is the safe way
-- to speed up LongBlade progression. The effect list lives in the weapon
-- tooltip (Tooltip_ha), not in a halo note.

local DEBUG = false

-- [威凤] 2% 处决的埋点。这道判定以前**完全没有日志**, 所以"到底触没触发"
-- 无法从 console.txt 判断。现在每次掷骰都计数, "没中"的行做 1 秒节流,
-- "中了"的行永远打印。VERBOSE=false 可整体关掉。
local VERBOSE = true
local g_wfRolls = 0
local g_wfKills = 0
local g_wfLastLog = 0

-- Hanjian hit diagnostics - kept behind DEBUG and off in production.
-- These were the TEMP probe used to find why the shockwave never fired.
-- Root cause: for shove / stomp hits the engine hands Base.BareHands to
-- OnHitZombie as the `weapon` argument, so comparing that argument against
-- the item actually in hand rejected every such hit. The guard below now
-- reads getPrimaryHandItem() directly. Set DEBUG = true to bring it back.
local lastDiag = 0
local function diag(msg)
	if not DEBUG then return end
	local now = getTimestampMs()
	if now - lastDiag < 1000 then return end
	lastDiag = now
	print("[Shockwave:DIAG] " .. msg)
end
if DEBUG then print("[Shockwave:DIAG] loaded, watching for " .. WEAPON_FULLTYPE) end

local function T(key, fallback)
	local s = getText(key)
	if s == nil or s == key then return fallback end
	return s
end

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

local PENDING = {}   -- [zombie] = {expire = ms, killer = player}
local g_xpBusy = false

-- [王道]: on hit, chance to knock down every zombie around the wielder
safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
    if not weapon or not zombie or not wielder then return end
    if not instanceof(wielder, "IsoPlayer") then return end
    if not instanceof(zombie, "IsoZombie") then return end
    if wielder:getVehicle() then return end
    if zombie:isDead() then return end
    -- ★ Only a real swing counts. For shove / stomp / grapple the engine passes
    -- Base.BareHands as `weapon` (decompiled IsoLivingCharacter.getAttackingWeapon():
    -- isDoHandToHandAttack() == isDoShove()||isDoGrapple() -> returns bareHands), so
    -- looking at the hand item alone lets a shove trigger this effect. Check both.
    local wft = nil
    pcall(function() wft = weapon:getFullType() end)
    if wft ~= WEAPON_FULLTYPE then
        diag("REJECT weapon-arg: " .. tostring(wft))
        return
    end
    local ph = wielder:getPrimaryHandItem()
    if not ph or ph:getFullType() ~= WEAPON_FULLTYPE then
        diag("REJECT primary-hand: " .. tostring(ph and ph:getFullType()))
        return
    end
    if not effectsOn() then
        diag("REJECT sandbox OFF")
        return
    end
    diag("HIT ok, rolling for knockdown")

    -- Weifeng: mark this zombie for an execution roll while it is downed
    -- ★ 记下触发时的武器与「威风」实际几率（词条累计），供 tick 里的处决掷骰用
    PENDING[zombie] = { expire = getTimestampMs() + EXEC_WINDOW, killer = wielder,
                        w = weapon, exec = fx("WeifengChance", weapon, EXEC_CHANCE) }

    local wdChance = fx("WangdaoChance", weapon, CHANCE)
    local roll = ZombRand(100)
    if DEBUG then
        print("[Shockwave] hit! roll " .. roll .. " / " .. wdChance
              .. (roll >= wdChance and " -> no" or " -> **TRIGGER**"))
    end
    if roll >= wdChance then return end

    if SOUND ~= "" then
        pcall(function() wielder:playSound(SOUND) end)
    end

    local cell = getCell()
    local objects = cell and cell:getZombieList()
    if not objects then return end

    local px, py = wielder:getX(), wielder:getY()
    local r2 = RADIUS * RADIUS
    local hitCount = 0

    for i = 0, objects:size() - 1 do
        local obj = objects:get(i)

        if obj and instanceof(obj, "IsoZombie") and not obj:isDead()
           and not obj:isOnFloor() then
            local dx, dy = obj:getX() - px, obj:getY() - py
            if dx * dx + dy * dy <= r2 then
                hitCount = hitCount + 1

                obj:setKnockedDown(true)
            end
        end
    end
    -- [王道] halo note: the other weapon effects all announce themselves above
    -- the player's head (cf. Diwei / Mashuo / Yuchang), so this one does too.
    -- Only fire it when something actually went down -- otherwise the text
    -- would claim "all foes knocked down" on an empty swing.
    if hitCount > 0 then
        pcall(function()
            wielder:setHaloNote(T("Tooltip_qhj_wangdao", "Kneel before the Emperor!"), 255, 210, 80, 100)
        end)
    end

    if DEBUG then print("[Shockwave] knocked down: " .. tostring(hitCount)) end
end)

-- Weifeng executor: on knockdown, roll for an instant kill
local execAccum = 0
safeEvent("OnTick", function()
    execAccum = execAccum + 1
    if execAccum < 10 then return end
    execAccum = 0
    -- pairs over an empty table is cheap; no early-exit needed

    local now = getTimestampMs()
    for zombie, rec in pairs(PENDING) do
        if zombie:isDead() then
            PENDING[zombie] = nil
        elseif now > rec.expire then
            PENDING[zombie] = nil
        elseif zombie:isKnockedDown() or zombie:isOnFloor() then
            PENDING[zombie] = nil
            -- ★ 注：本文件是【秦皇剑】(Base.Hanjian)。八面汉剑是另一把剑
            --   (Base.Taishanbaohuan，Junzi.lua 的 [君子])，两把剑特效互不相干，
            --   因此这里不需要任何"君子"门禁 —— [威凤] 处决照常掷骰。
            local roll = ZombRand(100)
            -- ★ [威风] 处决几率按触发时记录的词条累计值（没有记录就回落基础值）
            local execC = tonumber(rec.exec) or EXEC_CHANCE
            g_wfRolls = g_wfRolls + 1
            if roll < execC then
                g_wfKills = g_wfKills + 1
                zombie:setHealth(0)
                zombie:Kill(rec.killer)
                print(string.format("[Shockwave] WEIFENG EXECUTED! roll %d < %d  (total %d/%d rolls hit)",
                    roll, execC, g_wfKills, g_wfRolls))
                if rec.killer and rec.killer.setHaloNote then
                    pcall(function()
                        rec.killer:setHaloNote(T("Tooltip_qhj_weifeng", "Weifeng: Executed!"), 255, 120, 120, 100)
                    end)
                end
            elseif VERBOSE and now - g_wfLastLog > 1000 then
                g_wfLastLog = now
                print(string.format("[Shockwave] weifeng roll %d >= %d -> no  (%d rolls so far, %d hit)",
                    roll, execC, g_wfRolls, g_wfKills))
            end
        end
    end
end)

-- [高贵]: doubled LongBlade XP while the weapon is actually in hand.
-- Checked live on every AddXP event: no persistent flags and no perk-level
-- manipulation, so unequipping or switching weapons can never corrupt the
-- skill panel or stop XP from registering.
safeEvent("AddXP", function(chr, perk, amount)
    if g_xpBusy then return end
    if not chr or not instanceof(chr, "IsoPlayer") then return end
    if perk ~= Perks.LongBlade then return end
    if not amount or amount <= 0 then return end
    local w = chr:getPrimaryHandItem()
    if w == nil or w:getFullType() ~= WEAPON_FULLTYPE then return end
    if not effectsOn() then return end
    -- ★ 品阶门禁（WB_RingHiltTier_Def.PROFILES["Base.Hanjian"]）：
    --   [高贵] 是 tooltip 第 3 行，优秀档封印，精良(50 杀) 起解锁。
    --   [王道] 第 1 行 / [威凤] 第 2 行不受影响。
    if WB_RHT ~= nil and WB_RHT.lineUnlocked ~= nil then
        local oku, vu = pcall(WB_RHT.lineUnlocked, w, WEAPON_FULLTYPE, 3)
        if not (oku and vu) then return end
    end
    g_xpBusy = true
    local ok, err = pcall(function() chr:getXp():AddXP(perk, amount) end)
    g_xpBusy = false
    if DEBUG and not ok then print("[Shockwave] noble xp error: " .. tostring(err)) end
end)

if VERBOSE then print("[Shockwave] loaded, weapon: " .. WEAPON_FULLTYPE
	.. " (wangdao " .. CHANCE .. "%, weifeng " .. EXEC_CHANCE .. "% within " .. (EXEC_WINDOW / 1000) .. "s)") end
