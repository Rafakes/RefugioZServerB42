--[[ ===========================================================
     WB_LootBeam 客户端组件（掉落音效）
     服务端（media/lua/server/WB_LootBeam.lua）负责：
       检测掉落 → 生成光柱物品(模型) → 僵尸武器搬到地面 → 清残留。
     本文件直接在客户端扫描 MOD 武器落到地面, 立即播放掉落音效:
       至臻暗金 → WB_LegendaryDropUber, 其余 → WB_LegendaryDrop。
     音效音量由沙盒选项「暗金掉落音效音量」控制
       (WillowbrookEffects.EnableLegendaryDropSound, 0~100, 默认 100, 0 = 静音;
        2026-10-13 由 boolean 改为 double 音量)。
     直接检测武器本体, 不等服务端光柱, 延迟 ≈0.1 秒。
     注意：光源方案（IsoCell:addLamppost）在当前 B42 构建的 LightingJNI
       中抛 IllegalStateException，已确认不可用，故不做光柱光源。
     =========================================================== ]]--

if WB_LOOTBEAM_CLIENT_LOADED then return end
WB_LOOTBEAM_CLIENT_LOADED = true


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

local WEAPONS = {
	["Base.Tangdao"] = true, ["Base.Liuyedao"] = true, ["Base.Miaodao"] = true,
	["Base.Daxialongque"] = true, ["Base.HanHuanshoudao"] = true,
	["Base.Yuchangjian"] = true, ["Base.Taishanbaohuan"] = true,
	["Base.Modao"] = true, ["Base.Zhanmadao"] = true, ["Base.WB_SaltyFish"] = true,
	["Base.Zilongchangqiang"] = true, ["Base.Mashuo"] = true,
	["Base.WB_Suppressor92"] = true, ["Base.WB_Suppressor192"] = true,
	["Base.WB_SuppressorShotgun"] = true, ["Base.WB_SuppressorCloth"] = true,
	["Base.WB_Scope8x"] = true, ["Base.WB_LaserGun"] = true,
	["Base.WB_ChickenGun"] = true, ["Base.West2Asnape Rifle"] = true,
	["Base.Type 97-1 Pump Shotgun"] = true, ["Base.NP4292G"] = true,
	["Base.QBZ192"] = true,
	["Base.Ashbringer"] = true, ["Base.Maiduo`s Spear"] = true,
	["Base.Epoxy Fiberglass Stick"] = true, ["Base.Hanjian"] = true,
	["Base.Jingubang"] = true, ["Base.Jiuchidingpa"] = true,
	["Base.Xiangmozhang"] = true, ["Base.Jiasha"] = true,
}

-- 与服务端 UBER 表保持一致：至臻暗金
local UBER = {
	["Base.WB_LaserGun"] = true, ["Base.WB_ChickenGun"] = true,
	["Base.WB_SaltyFish"] = true, ["Base.Hanjian"] = true,
	["Base.Ashbringer"] = true, ["Base.Maiduo`s Spear"] = true,
	-- 西游记四件 (2026-10-10): 按用户要求也走至臻暗金掉落音效
	["Base.Jingubang"] = true, ["Base.Jiuchidingpa"] = true,
	["Base.Xiangmozhang"] = true, ["Base.Jiasha"] = true,
}

local SOUND_NORMAL = "WB_LegendaryDrop"
local SOUND_UBER   = "WB_LegendaryDropUber"

local SCAN_RADIUS = 8      -- 扫描玩家周围多少格
local SCAN_TICKS  = 4      -- 静止时的「原地微扫」节流（≈0.07 秒 @60fps）
local SOUND_GAP   = 3000   -- 音效冷却（毫秒）

-- ★★ 2026-10-17 第十轮v：不再每 10 tick 盲扫 17×17 格（≈5000 格/次）。
--   玩家不动时视线内的东西不会变，所以只在【跨格】时才全量扫；
--   但「站着不动、附近僵尸死了掉武器」这种情况仍然需要兜住 ⇒
--   静止时保留一个更密的微扫节流（SCAN_TICKS）。
--   顺带从 OnTick 迁到 OnPlayerUpdate：主菜单/暂停/未载档时不再空跑。

local g_seen      = {}     -- [武器世界物品] = true，已触发过的不再响
local g_accum     = 0
local g_lastSound = 0
local g_first     = true   -- 首次扫描静默登记（存档里已有的武器不补响）
local g_nSeen     = 0
local g_lastX     = nil    -- 上一次扫描时的玩家格坐标（nil = 尚未扫过）
local g_lastY     = nil
local g_lastZ     = nil

-- ★ 沙盒音量：暗金掉落音效（WillowbrookEffects.EnableLegendaryDropSound，0~100）
-- 只能在运行时读 —— 文件顶层读沙盒拿不到玩家设置。
-- 选项不存在 / 读不到 / 解析失败时回退为 1.0（= 100，保持原「开」的行为）。
-- 注意：不要写成 `local opt = so and so:getOptionByName(...)` ——
-- 条件为假时 and 链返回的是 false 而不是 nil，后续判空会失手。
-- ★★ 严格转数值（KahluaUtil.type 反编译实证，2026-10-13）
--   type() 只把 java.lang.Double 认成 "number"；Float / Integer / Long / BigDecimal
--   这些装箱数值统统返回 "userdata"，而且【没有任何 Lua 可见的方法】。
--   ⇒ 千万别写 v:doubleValue()：v.doubleValue == nil ⇒ 调用 nil ⇒
--        java.lang.RuntimeException:   （空消息）at KahluaUtil.fail(KahluaUtil.java:100)
--   唯一安全路径：tostring() → tonumber()（KahluaUtil.tostring 对普通 Java 对象
--   走 o.toString()，Float 20.0 → "20.0"）。全程 pcall 包住，永不抛。
local function toNumStrict(v, dflt)
	if type(v) == "number" then return v end

	local ok, s = pcall(function() return tostring(v) end)
	if ok and type(s) == "string" then
		local n = tonumber(s)
		if type(n) == "number" then return n end
		-- 锚定整串为一个数字，避免从 "table: 0x7f3a9c" 里抠出 0
		local m = string.match(s, "^%s*([-+]?%d+%.?%d*[eE]?[-+]?%d*)%s*$")
		if type(m) == "string" then
			local n2 = tonumber(m)
			if type(n2) == "number" then return n2 end
		end
	end

	return dflt
end

local function dropSoundVolume()   -- 返回 0.0 ~ 1.0
	local so = getSandboxOptions()
	if so == nil then return 1.0 end
	local opt = so:getOptionByName("WillowbrookEffects.EnableLegendaryDropSound")
	if opt == nil then return 1.0 end
	local n = toNumStrict(opt:getValue(), 100)
	if n <= 0 then return 0.0 end
	if n >= 100 then return 1.0 end
	return n / 100.0
end

-- ★ 播放（2026-10-13：改为可按音量缩放）
-- 反编译实证：IsoGridSquare.playSound(name) 内部就是
--   IsoWorld.getFreeEmitter(x+0.5, y+0.5, z).playSound(name)   —— 没有音量参数。
-- BaseSoundEmitter / FMODSoundEmitter 都在 Lua 暴露类清单里（zombie.Lua.LuaManager$Exposer），
-- 其 setVolume(long soundId, float volume) 可对单条音效实例设音量（FMODSoundEmitter.setVolume
-- 内部是给 instances 里匹配的 Sound.volume 赋值，下一 tick 生效）。
-- 所以这里自己拿空闲发射器：拿得到 → 播放后 setVolume；拿不到/播放失败 → 回退 sq:playSound。
local function playDropSound(sq, soundName, x, y, z)
	local vol = dropSoundVolume()
	if vol <= 0 then return end
	local now = getTimestampMs()
	if now - g_lastSound < SOUND_GAP then return end
	g_lastSound = now

	local em, id
	local ok = pcall(function()
		em = getWorld():getFreeEmitter(x, y, z)
		if em ~= nil then
			id = em:playSound(soundName)
		end
	end)
	if not ok or em == nil or id == nil or id == 0 then
		-- 回退：原来的地块发声通路（满音量，保证一定能响）
		local ok2 = pcall(function()
			if sq ~= nil then sq:playSound(soundName) end
		end)
		if not ok2 then
			print("[WB_LootBeam] client sound FAILED")
		end
		return
	end
	-- ★ 音效已经开始播了：后面这一步即便失败也【绝不能】再补播，否则会响两次
	if vol < 0.999 then
		pcall(function() em:setVolume(id, vol) end)
	end
	print("[WB_LootBeam] sound " .. soundName .. " vol=" .. tostring(vol))
end

local function onTick()
	local player = getSpecificPlayer(0)
	if player == nil then return end
	local cell = getWorld():getCell()
	if cell == nil then return end

	local cx = math.floor(player:getX())
	local cy = math.floor(player:getY())
	local cz = math.floor(player:getZ())

	-- 跨格 ⇒ 立刻扫（重置节流）；没跨格 ⇒ 按 SCAN_TICKS 节流微扫
	if g_lastX == cx and g_lastY == cy and g_lastZ == cz then
		g_accum = g_accum + 1
		if g_accum < SCAN_TICKS then return end
	end
	g_accum = 0
	g_lastX, g_lastY, g_lastZ = cx, cy, cz

	for dx = -SCAN_RADIUS, SCAN_RADIUS do
		for dy = -SCAN_RADIUS, SCAN_RADIUS do
			local sq = cell:getGridSquare(cx + dx, cy + dy, cz)
			if sq ~= nil then
				local ok, objs = pcall(function() return sq:getWorldObjects() end)
				if ok and objs ~= nil then
					-- 倒序遍历, 列表被其他逻辑改动时不越界
					for i = objs:size() - 1, 0, -1 do
						if i < objs:size() then
							local o = objs:get(i)
							if o ~= nil and not g_seen[o] then
								local okIt, it = pcall(function() return o:getItem() end)
								if okIt and it ~= nil and WEAPONS[it:getFullType()] then
									g_seen[o] = true
									g_nSeen = g_nSeen + 1
									if not g_first then
										print("[WB_LootBeam] client drop: " .. it:getFullType())
										playDropSound(sq, UBER[it:getFullType()] and SOUND_UBER or SOUND_NORMAL,
											sq:getX() + 0.5, sq:getY() + 0.5, sq:getZ())
									end
								end
							end
						end
					end
				end
			end
		end
	end

	if g_first then
		print("[WB_LootBeam] client first scan done, known=" .. g_nSeen)
	end
	g_first = false
end

-- ★ 挂 OnPlayerUpdate 而不是 OnTick：主菜单 / 暂停 / 未载档时不再空跑
local function onPlayerUpdate(player)
	if player == nil then return end
	if not player:isLocalPlayer() then return end
	onTick()
end
Events.OnPlayerUpdate.Add(safeEvent("OnPlayerUpdate", onPlayerUpdate))

safeEvent("OnGameStart", function()
	g_seen = {}
	g_accum = 0
	g_lastSound = 0
	g_first = true
	g_nSeen = 0
	g_lastX, g_lastY, g_lastZ = nil, nil, nil
	-- 启动时打印一次音量实际取值，便于核对「沙盒读到了没有」
	print("[WB_LootBeam] legendary drop sound volume = " .. tostring(dropSoundVolume() * 100))
end)

print("[WB_LootBeam] client v2 loaded (emitter drop sound, ~0.1s reaction).")
