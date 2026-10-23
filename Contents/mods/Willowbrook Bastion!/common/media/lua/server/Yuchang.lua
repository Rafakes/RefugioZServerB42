if WB_YUCHANG_LOADED then return end
WB_YUCHANG_LOADED = true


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

-- ★★ 2026-10-16 用户定案：原[影袭]+[斩击]【合并成一条原生行 [诡道]】，机制不变。
--   ⇒ tooltip 只剩 1 行，节奏与其余 9 把完全一致：
--       优秀(0)  [诡道] 封印
--       精良(1)  解锁 ⇒ 背刺 3 倍 + 8% 一击必杀同时生效
--       史诗(2)起 每进阶抽 1 条词条（含本命词条 [影袭] / [斩击]）
--   · 数值：背刺倍率与必杀几率改读 WB_RHT.fxValue，随本命词条累加。
--   · 代码里原来按两个行号分别判门禁，现在统一按第 1 行 —— 但机制逐字不变。

local WEAPON_FULLTYPE = "Base.Yuchangjian"
-- ★ [诡道] = 第 1 行（唯一一行，优秀档封印、精良解锁）
local LINE_GUDAO = 1

-- ★ 兜底值；真值 = WB_RHT.FX（基础）+ OWN_AFFIX.Yinying/Zhanji（词条累计）
local BACKSTAB_MULT   = 2.0   -- [影袭] 背刺【额外】伤害倍率（总倍率 = 1 + 2.0 = 3 倍）
local BACKSTAB_DOT    = -0.2
local EXECUTE_CHANCE  = 8     -- [斩击] 一击必杀几率 %

local DEBUG = false

local function effectsOn()
    local so = getSandboxOptions()
    local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
    if opt then return opt:getValue() end
    return false
end

-- ★ 品阶门禁（见上方 2026-10-16 说明）
local function unlocked(weapon, lineIndex)
    if weapon == nil then return false end
    if WB_RHT ~= nil and type(WB_RHT.lineUnlocked) == "function" then
        local ok, r = pcall(WB_RHT.lineUnlocked, weapon, WEAPON_FULLTYPE, lineIndex)
        return ok and r == true
    end
    return true
end

-- ★ 本命词条换算
local function fx(name, weapon, fallback)
    if WB_RHT ~= nil and type(WB_RHT.fxOfWeapon) == "function" then
        local ok, v = pcall(WB_RHT.fxOfWeapon, name, weapon)
        if ok and type(v) == "number" and v > 0 then return v end
    end
    return fallback
end

if DEBUG then print("[Yuchang] loaded, weapon: " .. WEAPON_FULLTYPE .. " (gated by tier)") end

local HP_CACHE = {}
local PENDING = {}

local function isBackstab(wielder, zombie)
    local ok, dot, dist = pcall(function()
        local dx = wielder:getX() - zombie:getX()
        local dy = wielder:getY() - zombie:getY()
        local dist = math.sqrt(dx * dx + dy * dy)
        if dist < 0.001 then return 0, 0 end
        local fx = zombie:getForwardDirectionX()
        local fy = zombie:getForwardDirectionY()
        return (dx * fx + dy * fy) / dist, dist
    end)
    if not ok or dot == nil then return false, nil end
    return dot < BACKSTAB_DOT, dot
end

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

    local cur = zombie:getHealth()
    local cached = HP_CACHE[zombie]
    local pre = cached
    if pre == nil or cur > pre then pre = cur end

    local behind, dot = isBackstab(wielder, zombie)
    -- ★ [诡道] 整体走品阶门禁：优秀档封印 ⇒ 背刺与必杀都不生效
    local guidaoOn = unlocked(weapon, LINE_GUDAO)
    behind = (behind == true) and guidaoOn
    local zhanjiOn = guidaoOn
    local zhanjiChance = fx("ZhanjiChance", weapon, EXECUTE_CHANCE)
    local roll = ZombRand(100)
    local execute = zhanjiOn and roll < zhanjiChance

    -- ★ [影袭] 总倍率（1 + 额外 200%/100 = 3.0），随本命词条累加
    local totalMult = fx("YinyingMult", weapon, 1 + BACKSTAB_MULT)

    if DEBUG then
        print("[Yuchang] hit! dot=" .. string.format("%.3f", dot or 99) ..
              " behind=" .. tostring(behind) ..
              " roll=" .. roll .. "/" .. zhanjiChance .. (zhanjiOn and "" or " (locked)") ..
              (execute and " -> **DUANHUN**" or ""))
    end

    PENDING[#PENDING + 1] = {
        z = zombie, p = wielder, pre = pre,
        behind = behind, execute = execute, mult = totalMult, t = 8,
    }
end)

local function resolveQueue(entry)
    pcall(function()
        local z = entry.z
        if z == nil or z:isDead() then return end

        if entry.execute then
            z:setHealth(0)
            pcall(function() z:Kill(entry.p) end)
            if playerAlive(entry.p) then
                pcall(function() entry.p:setHaloNote(getText("Tooltip_yu_dh"), 255, 60, 60, 100) end)
            end
            if DEBUG then print("[Yuchang] EXECUTE proc, zombie slain.") end
            return
        end

        local dmg = entry.pre - z:getHealth()
        if dmg <= 0.01 then return end

        if entry.behind then
            -- ★ 总倍率 3.0 = 本体 1 + 额外 2.0（随本命词条累加）
            local mult = tonumber(entry.mult) or (1 + BACKSTAB_MULT)
            local extra = dmg * (mult - 1)
            local after = z:getHealth() - extra
            z:setHealth(after)
            z:addRandomVisualDamages()
            if DEBUG then
                print("[Yuchang] BACKSTAB x" .. string.format("%.2f", mult) ..
                      " bonus dmg=" .. string.format("%.2f", extra))
            end
            if playerAlive(entry.p) then
                pcall(function() entry.p:setHaloNote(getText("Tooltip_yu_cf"), 120, 220, 255, 100) end)
            end
            if after <= 0 then
                z:Kill(entry.p)
                if DEBUG then print("[Yuchang] backstab killed zombie") end
            end
        end
    end)
end

local tickAccum = 0
safeEvent("OnTick", function()
    tickAccum = tickAccum + 1

    if tickAccum % 10 == 0 then
        pcall(function()
            HP_CACHE = {}
            local p = getSpecificPlayer(0)
            if p ~= nil and not p:isDead() then
                local cell = getCell()
                local zombies = cell and cell:getZombieList()
                if zombies then
                    local px, py = p:getX(), p:getY()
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
