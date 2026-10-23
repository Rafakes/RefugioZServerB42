if WB_PWE_LOADED then return end
WB_PWE_LOADED = true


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

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

local WEAPON_FULLTYPES = {
	["Base.Ashbringer"] = true,
}

local FIRE_DPS      = 0.5
local FIRE_DURATION = 6

local FIREWALL_RADIUS    = 3.5
local FIREWALL_MAX       = 12
local FIREWALL_DPS       = 1.2
local FIREWALL_DURATION  = 10
-- ★★ 2026-10-16 用户定案（复述原话）：「净化 只加概率 要有冷却不然无敌了」
--   ⇒ 「净化」本命词条【只把触发概率】往上加（每条 +2~4%，见 shared 的 OWN_AFFIX.Purify），
--     冷却【永远保持 10 秒】—— 不允许被词条缩短、也不允许靠词条加点燃目标数。
--   为什么冷却才是真闸门（复算）：长刀每 10 秒约 15 次命中，
--     · 概率 6%（至臻基础）  ⇒ 该冷却段能打出来的概率 = 1 − 0.94^15 ≈ 60%
--     · 概率 22%（至臻 + 4 条净化全中）⇒ 1 − 0.78^15 ≈ 98%
--   ⇒ 加了 16 个百分点，实际只把「圣光烈焰」的覆盖率从约 6 成推到接近满载；
--     再往上加就几乎全被冷却吃掉（这也是抽查时看上像「加的不对」的原因）。
local FIREWALL_COOLDOWN  = 10000
local PURIFY_CHANCE      = 1

local PURGE_FRACTION     = 0.05
local PURGE_CURE_EPS     = 0.02
local PURGE_FALLBACK_DUR = 48

local KILL_CREDIT = 5000

local BURNING  = {}
local KILL_LOG = {}
local seenTypes = {}
local FW_WARNED = false
local BURAN_WARNED = false

local PROBED = false
local function probeApis()
    if PROBED then return end
    PROBED = true
    local p = getSpecificPlayer(0)
    if not p then return end
    local ok, err = pcall(function()
        local bd = p:getBodyDamage()
        if not bd then error("getBodyDamage() -> nil") end
        bd:isInfected()
        bd:getInfectionTime()
        bd:getInfectionMortalityDuration()
        bd:setInfectionTime(bd:getInfectionTime())
        bd:setInfected(bd:isInfected())
        p:getHoursSurvived()
        p:getStats():get(CharacterStat.ZOMBIE_INFECTION)
        p:getDotWithForwardDirection(p:getX(), p:getY())
    end)
    if ok then
        print("[PWE] API probe OK: holy flame / firewall / sanctify all ready")
    else
        print("[PWE] *** API PROBE FAILED *** " .. tostring(err))
    end
end
Events.OnGameStart.Add(safeEvent("OnGameStart", probeApis))

local function plog(s)
    if DEBUG then print("[PWE] " .. s) end
end

local function T(key, fallback)
    local s = getText(key)
    if s == nil or s == key then return fallback end
    return s
end

local function T1(key, fallback, a)
    local s = getText(key, a)
    if s == nil or s == key then return string.format(fallback, a) end
    return s
end

local function ignite(zombie, attacker, dps, durationSec)
    if not zombie or zombie:isDead() then return false end

    if zombie.setFireSpreadProbability then
        zombie:setFireSpreadProbability(0)
    end
    if not zombie:isOnFire() then
        zombie:SetOnFire()
    end

    local now = getTimestampMs()
    local cur = BURNING[zombie]
    if cur then
        cur.expire = now + durationSec * 1000
        if dps > cur.dps then cur.dps = dps end
        return false
    end

    zombie:getModData().PWEIgnitedByWeapon = true
    BURNING[zombie] = {
        attacker = attacker,
        dps      = dps,
        expire   = now + durationSec * 1000,
        lastHurt = now,
    }
    return true
end

local function firewall(player)
    local cell = getCell()
    local list = cell and cell:getZombieList()
    if not list then return 0 end

    local px, py = player:getX(), player:getY()
    local r2 = FIREWALL_RADIUS * FIREWALL_RADIUS
    local n = 0
    local size = list:size()

    for i = 0, size - 1 do
        if n >= FIREWALL_MAX then break end
        local z = list:get(i)
        if z and instanceof(z, "IsoZombie") and not z:isDead() then
            local dx, dy = z:getX() - px, z:getY() - py
            local d2 = dx * dx + dy * dy
            if d2 > 0.0001 and d2 <= r2 then
                if ignite(z, player, FIREWALL_DPS, FIREWALL_DURATION) then
                    n = n + 1
                end
            end
        end
    end
    return n
end

local function purgeInfection(player, frac)
	local ok, purged, cured, pct = pcall(function()
		local bd = player:getBodyDamage()
		if not bd then return false, false, nil end
		local inf = bd:isInfected()
		plog(string.format("purge check: infected=%s, infectionTime=%s, cur=%s",
			 tostring(inf), tostring(bd:getInfectionTime()), tostring(player:getHoursSurvived())))
		if not inf then return false, false, nil end

		-- ★ 词条「圣洁 +N」：每次击杀的回退比例从 5% 提到 (5 + 5N)%，封顶 30%
		local step = PURGE_FRACTION
		if type(frac) == "number" and frac > step then step = frac end

        -- Engine facts (BodyDamage, decompiled 2026-10-10):
        --   <init>:      infectionTime = -1.0   <- sentinel: "infection clock not armed"
        --   Update():    if (isInfected() && infectionTime < 0) {
        --                    infectionTime = getCurrentTimeForInfection();
        --                    infectionMortalityDuration = pickMortalityDuration();
        --                }   // the init block ONLY fires while infectionTime < 0
        --   death check: progress = (now - infectionTime) / infectionMortalityDuration;
        --                if (progress >= 1) ReduceGeneralHealth(110);  // instant death
        -- setInfected() is a bare field write and resets nothing, so a real cure
        -- MUST hand the sentinel back. The old code wrote the current hours here,
        -- which kept the clock armed forever: the next scratch/bite started with
        -- progress already at (or past) 1.0 -- "grabbed -> instantly a zombie".
        local start = bd:getInfectionTime()
        if start == nil or start < 0 then return false, false, nil end

        local dur = bd:getInfectionMortalityDuration()
        if dur == nil or dur <= 0 then dur = PURGE_FALLBACK_DUR end

        local cur     = player:getHoursSurvived()
        local elapsed = cur - start
        if elapsed <= 0 then return false, false, 0 end

        local left = elapsed * (1 - step)
        bd:setInfectionTime(cur - left)
        local leftPct = elapsed / dur * 100 * (1 - step)

        if left <= dur * PURGE_CURE_EPS then
            local parts = bd:getBodyParts()
            for i = 0, parts:size() - 1 do
                local part = parts:get(i)
                if part and part:IsInfected() then part:SetInfected(false) end
            end
            bd:setInfected(false)

            -- Cure = return the clock to the engine in its unarmed state.
            -- Must happen AFTER setInfected(false): Update() only re-arms
            -- infectionTime while it is still negative.
            bd:setInfectionTime(-1)
            bd:setInfectionMortalityDuration(-1)

            player:getStats():set(CharacterStat.ZOMBIE_INFECTION, 0)
            player:getStats():set(CharacterStat.ZOMBIE_FEVER, 0)
            return true, true, 0
        end
        return true, false, leftPct
    end)
    if not ok then
        if not BURAN_WARNED then
            BURAN_WARNED = true
            print("[PWE] Sanctify disabled (API call failed, printed once): " .. tostring(purged))
        end
        return false, false, nil
    end
    return purged, cured, pct
end

safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
    if not weapon or not zombie or not wielder then return end
    if not instanceof(wielder, "IsoPlayer") then return end
    if not instanceof(zombie, "IsoZombie") then return end
    if wielder:getVehicle() then return end
    if zombie:isDead() then return end
    if wielder:getPrimaryHandItem() ~= weapon then return end

    local ft = weapon:getFullType()
    if not seenTypes[ft] then
        seenTypes[ft] = true
        plog("hit weapon fulltype = " .. tostring(ft) .. " (looking for Base.Ashbringer)")
    end
    if not WEAPON_FULLTYPES[ft] then return end
    if not effectsOn() then return end

    -- ★ 品阶门禁（WB_RingHiltTier_Def.PROFILES["Base.Ashbringer"]）：
    --   优秀档只开 2 行，[圣洁]（第 3 行，击杀回退尸毒）要到精良(50 杀)才解锁。
    --   这里把「这一刀算不算数」记在 KILL_LOG 上，击杀结算时按它决定给不给净化。
    local holyOK = true
    if WB_RHT ~= nil and WB_RHT.lineUnlocked ~= nil then
        local okh, vh = pcall(WB_RHT.lineUnlocked, weapon, ft, 3)
        holyOK = (okh and vh) and true or false
    end

    -- ★ [净化] 的触发几率随品阶提高（优秀 1% → 精良 2% → … → 至臻神话 6%），
    --   ★★ 2026-10-15：「净化」现在是灰烬的本命词条 —— 每次抽到 +2~4%（封顶 30%）。
    --   实际值统一由 WB_RHT.fxValue("PurifyChance", 词条表, 品阶) 换算。
    local list = nil
    if WB_RHT ~= nil and WB_RHT.parseAffix ~= nil then
        local okl, l = pcall(function() return WB_RHT.parseAffix(weapon:getModData().WBRHT_AFFIX) end)
        if okl then list = l end
    end
    local tier = 0
    if WB_RHT ~= nil and WB_RHT.tierOfItem ~= nil then
        local okt, vt = pcall(WB_RHT.tierOfItem, weapon)
        if okt and type(vt) == "number" then tier = vt end
    end
    local purify = PURIFY_CHANCE
    if WB_RHT ~= nil and WB_RHT.fxValue ~= nil then
        local okp, vp = pcall(WB_RHT.fxValue, "PurifyChance", list, tier)
        if okp and type(vp) == "number" then purify = vp end
    end

    -- ★ [圣洁]：2026-10-15 起【不再进升级池】（用户定案），但旧存档里可能还有
    --   「圣洁 +N」点数 ⇒ 保留读取：每次击杀的尸毒回退比例 5% + 5%/点，封顶 30%。
    local holyFrac = PURGE_FRACTION
    if WB_RHT ~= nil and WB_RHT.affixTotals ~= nil and WB_RHT.holyFraction ~= nil then
        local oka, tot = pcall(WB_RHT.affixTotals, list or {})
        if oka and type(tot) == "table" then
            local okh, hf = pcall(WB_RHT.holyFraction, tonumber(tot.Holy) or 0)
            if okh and type(hf) == "number" and hf > holyFrac then holyFrac = hf end
        end
    end
    KILL_LOG[zombie] = { p = wielder, t = getTimestampMs(), holy = holyOK, holyFrac = holyFrac }

    local now = getTimestampMs()
    local pdata = wielder:getModData()
    if ZombRand(100) < purify and now - (pdata.WB_FW_LAST or 0) >= FIREWALL_COOLDOWN then
        local okfw, res = pcall(firewall, wielder)
        if okfw then
            if (res or 0) > 0 then
                pdata.WB_FW_LAST = now
                wielder:setHaloNote(getText("Tooltip_fr_purge"), 255, 220, 120, 100)
            end
        elseif not FW_WARNED then
            FW_WARNED = true
            print("[PWE] FIREWALL ERROR: " .. tostring(res))
        end
    end

    if zombie:isOnFire() then return end

    -- ★ [圣焰] 点燃几率 = 武器脚本基准（灰烬 FireStartingChance = 25）
    --   ★★ 2026-10-15：「圣焰」现在是可抽词条 —— 每次抽到 +5~10%，直接加到基准上，封顶 55%。
    --   换算统一走 WB_RHT.fxValue("FlameChance", 词条表)。
    local chance = 0
    if weapon.getFireStartingChance then
        chance = weapon:getFireStartingChance() or 0
    end
    if chance > 0 and WB_RHT ~= nil and WB_RHT.fxValue ~= nil then
        local okc, vc = pcall(WB_RHT.fxValue, "FlameChance", list, tier)
        if okc and type(vc) == "number" and vc > 0 then chance = vc end
    end
    if chance <= 0 then return end

    local roll = ZombRand(100)
    if roll >= chance then return end

    plog("IGNITE zombie (chance=" .. chance .. ", roll=" .. roll .. ")")
    ignite(zombie, wielder, FIRE_DPS, FIRE_DURATION)
end)

local tickAccum = 0
safeEvent("OnTick", function()
    tickAccum = tickAccum + 1
    if tickAccum < 10 then return end
    tickAccum = 0
    if not effectsOn() then return end

    local ok, err = pcall(function()
        local now = getTimestampMs()

        for zombie, burn in pairs(BURNING) do
            if zombie:isDead() or not zombie:isOnFire() then
                BURNING[zombie] = nil
            elseif now >= burn.expire then
                if zombie.StopBurning then zombie:StopBurning() end
                BURNING[zombie] = nil
            else
                local dt = math.min((now - burn.lastHurt) / 1000, 0.5)
                if dt > 0 then
                    burn.lastHurt = now
                    local hp = zombie:getHealth() - burn.dps * dt
                    if hp <= 0 then
                        zombie:setHealth(0)
                        zombie:Kill(burn.attacker)
                        BURNING[zombie] = nil
                    else
                        zombie:setHealth(hp)
                    end
                end
            end
        end

        for z, log in pairs(KILL_LOG) do
            if now - log.t > 30000 then KILL_LOG[z] = nil end
        end
    end)
    if not ok then
        print("[PWE] TICK ERROR: " .. tostring(err))
    end
end)

safeEvent("OnZombieDead", function(zombie)
    if not zombie then return end
    BURNING[zombie] = nil

    local log = KILL_LOG[zombie]
    KILL_LOG[zombie] = nil

    local md = zombie:getModData()
    if md.PWEIgnitedByWeapon then
        md.PWEIgnitedByWeapon = nil
        local ok2, onFire = pcall(function() return zombie:isOnFire() end)
        if ok2 and onFire and zombie.StopBurning then zombie:StopBurning() end
    end

    if not log or not log.p then return end
    -- [圣洁] 未解锁（优秀档）时不给净化
    if log.holy == false then return end
    local player = log.p
    if player:isDead() then return end
    local now = getTimestampMs()
    if now - log.t > KILL_CREDIT then return end
    if not effectsOn() then return end

    pcall(function()
        local purged, cured, pct = purgeInfection(player, log.holyFrac)

        local msg = nil
        if purged then
            local bn
            if cured then
                bn = T("Tooltip_fr_bn2", "Zombie virus purged!")
            else
                bn = T1("Tooltip_fr_bn", "Unsullied! Infection %s%%",
                        string.format("%.1f", pct or 0))
            end
            msg = msg and (msg .. bn) or bn
        end
        if msg then
            player:setHaloNote(msg, 255, 150, 60, 100)
        end
    end)
end)
