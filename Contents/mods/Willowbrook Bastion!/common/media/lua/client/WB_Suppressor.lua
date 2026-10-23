if WB_SUPPRESSOR_LOADED then return end
WB_SUPPRESSOR_LOADED = true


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

-- WB_Suppressor: sound/behaviour side of the native weapon-part suppressors
-- (items WB_Suppressor92 / WB_Suppressor192 / WB_SuppressorShotgun / WB_SuppressorCloth,
--  all with PartType = WB_Suppressor).
-- Install/uninstall is handled by the engine's own weapon-part UI - right
-- click the GUN and pick the part; the part model renders on the gun's
-- "muzzle" attachment automatically. This script only watches whether the
-- part is attached, swaps the gun's SwingSound to the quiet recording and
-- pins SoundRadius low (originals stored in the gun's modData, restored when
-- the part comes off). Volume is NOT handled here - see WB_GunVolume.lua.
--
-- ===========================================================================
-- 半径为什么必须 < 50（引擎硬门槛，勿随意调高）
-- ===========================================================================
-- 近战挥击的噪音由「手上那把 HandWeapon 实例」决定：
--   IsoLivingCharacter.DoAttack ->
--     WorldSoundManager.addSound(this, x, y, z, w.getSoundRadius(), w.getSoundVolume())
-- 而真正把声音喂给僵尸种群的是 ZombiePopulationManager.addWorldSound，它第一句就是
--     if (ws.radius < 50) return;      // 半径 < 50 格 -> 直接丢弃，完全不惊动僵尸
-- 过了这道门槛才按 ceil(radius * 听力倍率) 扩散；近身僵尸
-- (IsoZombie.RespondToSound -> getBiggestSoundZomb/getSoundAttract) 则按
-- `距离 <= radius * 听力倍率` 判定，SoundVolume 只影响吸引强度、不影响范围。
-- ★★ 2026-10-17 反编译更正：上面这条 addSound 只在 `if (!weapon.isRanged())`
--    分支里，**枪械不经过它**。枪声走的是动画事件 ->
--    SwipeStatePlayer.OnAnimEvent_PlaySwingSoundAlways -> owner.playSound(SwingSound)
--    -> IsoGameCharacter.playSound(String) -> emitter.playSound(name)，全程没有
--    radius / volume 形参（FMODSoundEmitter 的 playSound 重载全部如此）。
--    所以消音器的【听感】压制真正来自「换成 *_sup 那套录音 + 它自己的
--    GameSound.userVolume」，半径压制仍然保留（无害；若某条路径/版本会消费
--    GunSoundRadius 就继续有效），但别把它当成安静的保证。
-- 所以：消音后的 radius 一旦 >= 50，就等于"装了消音器照样把一屏外的僵尸拉过来"。
-- 下面是原版参照值（SoundRadius/SoundVolume）：
--   Pistol 100/30、Revolver 100/65、AssaultRifle 150/35、Shotgun 200/200、
--   短左轮 60/25、玩具左轮 30/15。
-- ===========================================================================
--
-- 刷新时机（三保险）：
--   ① 每 300ms 全量扫描（主背包 + 手上那把枪）
--   ② 手上的武器"配件数变化" -> 重建手模（原生配件不重建就看不见）
--   ③ OnWeaponSwing 开枪瞬间再兜一次 —— 盖掉"刚装上/刚读档就开枪"的空窗
--      （注意：SoundRadius 不入存档，读档后实例会回到脚本原值，必须靠这里压回去）

local SLOT = "WB_Suppressor"

-- Sound swap: while the suppressor part is attached each gun uses its own
-- suppressed shot sound (the *_sup / WB_West2Sup files in media/sound);
-- originals are restored on detach from modData.
--
-- radius 一律 < 50：低于引擎门槛，屏幕外僵尸群收不到信号；近身也只有十几格。
-- ★ 这里【没有 volume】：枪械的 HandWeapon.SoundVolume 是死字段
--   （IsoLivingCharacter.DoAttack 只在 !isRanged() 时才读，枪声走
--    SwipeStatePlayer -> playSound(SwingSound)，而 playSound 不带音量参数）。
--   实际响度 = Sound.txt 里那条 sound 的 clip.volume，由
--   client/WB_GunVolume.lua 按「音量档位」切 SwingSound 实现
--   （<根名>_v<档位>，见 tools/gen_gun_volume_sounds.py）。
--   消音枪声（*_sup）走「消音器枪声音量」那一档。
local GUN_SUP = {
	NP4292G  = { sound = "NP4292G_sup", radius = 8  },   -- 手枪，最安静
	QBZ192   = { sound = "QBZ192_sup",  radius = 12 },
	["West2Asnape Rifle"] = { sound = "WB_West2Sup", radius = 12 },
	["Type 97-1 Pump Shotgun"] = { sound = "W2ARP_sup", radius = 15 }, -- 霰弹，最响
}

-- ===========================================================================
-- 换枪声之后的音量档位对齐（2026-10-17 第十轮t 重写）
-- ---------------------------------------------------------------------------
-- 换了 SwingSound => 播的是另一条声音 => 该跟另一条沙盒滑块
-- （枪声档 -> 消音器档）。写完【逻辑名】（不带音量档）之后立刻让
-- WB_GunVolume 把档位后缀补上去，并统一定义"谁最后写 SwingSound"：
--   ★ 本模块只负责「逻辑名」（NP4292G / NP4292G_sup），
--     后缀 _v80 这种由 WB.GunSoundApply 追加 ⇒ 两边永不打架。
-- ★ 本模块【一个字都不写 SoundVolume】—— 写了对枪械也无效，只会误导后来人。
-- ===========================================================================
local function soundBase(snd)
	if type(snd) ~= "string" then return snd end
	if WB ~= nil and type(WB.GunSoundBaseOf) == "function" then
		return WB.GunSoundBaseOf(snd)
	end
	return (string.gsub(snd, "_v%d+$", ""))
end

local function notifyVolume(gun)
	local wb = WB
	if wb ~= nil and type(wb.GunSoundApply) == "function" then
		pcall(wb.GunSoundApply, gun)
	end
end

local function refreshGun(gun)
	local cfg = GUN_SUP[gun:getType()]
	if not cfg then return end
	local md = gun:getModData()
	local suppressed = gun:getWeaponPart(SLOT) ~= nil

	if suppressed then
		if not md.WB_sup then md.WB_sup = {} end
		if not md.WB_sup.orig then
			md.WB_sup.orig = { radius = gun:getSoundRadius() }
		end
		pcall(function()
			gun:setSoundRadius(cfg.radius)
		end)
		if cfg.sound then
			-- ★ 比较【逻辑名】（剥掉 _v80 这种音量档后缀），否则本模块会把
			--   WB_GunVolume 刚补上的档位反复抹掉
			local cur = soundBase(gun:getSwingSound())
			if cur ~= cfg.sound then
				if not md.WB_sup.origSound then
					md.WB_sup.origSound = cur
				end
				pcall(function()
					gun:setSwingSound(cfg.sound)
				end)
			end
		end
		notifyVolume(gun)     -- 补上当前音量档后缀（_v80 …）
	elseif md.WB_sup and md.WB_sup.orig then
		local o = md.WB_sup.orig
		pcall(function()
			gun:setSoundRadius(o.radius)
			if md.WB_sup.origSound then
				gun:setSwingSound(md.WB_sup.origSound)   -- 逻辑名（不带档位）
			end
		end)
		notifyVolume(gun)     -- 再把档位补回去
		md.WB_sup = nil
	end
end

local lastScan = 0
local lastPartTick = 0
local lastPartCount = {}

-- 手里的枪：每 300ms 校正一次，并检查配件数变化（变了就重建手模）
local function tickHeldWeapon(playerObj, now)
	if now - lastPartTick < 300 then return end
	lastPartTick = now
	local w = playerObj:getPrimaryHandItem()
	if not w or not instanceof(w, "HandWeapon") then return end

	local ok, parts = pcall(function() return w:getAllWeaponParts() end)
	if ok and parts then
		local pn = parts:size()
		local prev = lastPartCount[w]
		if prev ~= nil and prev ~= pn then
			pcall(function() playerObj:resetEquippedHandsModels() end)
		end
		lastPartCount[w] = pn
	end

	if GUN_SUP[w:getType()] then
		refreshGun(w)
	end
end

local function onPlayerUpdate(playerObj)
	if not playerObj or not playerObj:isLocalPlayer() then return end
	local now = getTimestampMs()

	tickHeldWeapon(playerObj, now)

	-- 300ms 全量扫描主背包（原来 2000ms，读档/刚装上会漏 2 秒）
	if now - lastScan < 300 then return end
	lastScan = now
	local inv = playerObj:getInventory()
	if not inv then return end
	local items = inv:getItems()
	for i = 0, items:size() - 1 do
		local it = items:get(i)
		if GUN_SUP[it:getType()] then
			refreshGun(it)
		end
	end
end

Events.OnPlayerUpdate.Add(safeEvent("OnPlayerUpdate", onPlayerUpdate))

-- 开枪瞬间兜底：OnWeaponSwing 在本发子弹结算之前触发
-- （mod 里 WB_FunSounds.lua 就是靠这个事件改本发枪声的），所以在这里刷新
-- 半径一定赶得上本次 addSound。
-- ★★ 第十轮x：同一族崩溃——抱动物 / 拿非武器时引擎也会触发本事件，
--   player 可能不是 IsoPlayer、weapon 可能没有 getType。
--   一律 ① 先验型 ② 整体 pcall，绝不把异常冒进 Java 栈。
local function isLocalPlayer(p)
	if p == nil then return false end
	local r = false
	pcall(function() r = instanceof(p, "IsoPlayer") == true end)
	if not r then return false end
	local loc = false
	pcall(function() loc = p:isLocalPlayer() == true end)
	return loc
end

local function swingRefresh(weapon)
	local t = nil
	pcall(function() t = weapon:getType() end)
	if type(t) ~= "string" then return end
	if not GUN_SUP[t] then return end
	refreshGun(weapon)
end

safeEvent("OnWeaponSwing", function(player, weapon)
	if not isLocalPlayer(player) then return end
	if weapon == nil then return end
	pcall(swingRefresh, weapon)
end)

-- ---------------------------------------------------------------------------
-- Model refresh on attach/detach.
-- The engine builds the handheld weapon model (and its weapon-part
-- sub-models) only when the character's equipped-hand models are (re)built.
-- Attaching a part via the native UI does NOT rebuild them, so the
-- suppressor model would stay invisible until re-equip. The WeaponPart
-- script keys OnAttach/OnDetach point here; we force a rebuild next frame.
-- ---------------------------------------------------------------------------
WB = WB or {}

local function refreshHands(character)
	if not character then return end
	pcall(function()
		character:resetEquippedHandsModels()
	end)
end

function WB.SuppressorOnAttach(character, weapon, part)
	refreshHands(character)
end

function WB.SuppressorOnDetach(character, weapon, part)
	refreshHands(character)
end

-- Generic aliases for non-suppressor parts (scopes) - same refresh.
function WB.PartOnAttach(character, weapon, part)
	refreshHands(character)
end

function WB.PartOnDetach(character, weapon, part)
	refreshHands(character)
end
