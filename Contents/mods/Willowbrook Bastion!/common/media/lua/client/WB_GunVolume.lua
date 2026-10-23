if WB_GUNVOLUME_LOADED then return end
WB_GUNVOLUME_LOADED = true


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

-- ============================================================================
-- WB_GunVolume — 四把「强音效」枪 + 消音枪声的【音量】档位切换
--
-- ██ 结论先行（2026-10-17 第十轮t，反编译实证）██
--   引擎里没有任何【运行时】接口能改一条音效的响度。唯一看着像的那个是死的：
--
--     zombie/audio/GameSound.getUserVolume():
--         if (!SystemDisabler.getEnableAdvancedSoundOptions()) return 1.0F;
--         return this.userVolume;
--
--   `enableAdvancedSoundOptions` 在整个 projectzomboid.jar 里只有一个 setter，
--   而且【没有任何调用方】（原版 MainOptions.lua:2130 只是拿它判断要不要显示
--   「高级音效」按钮）⇒ 零售版恒为 false ⇒ getUserVolume() 恒等于 1.0
--   ⇒ GameSound:setUserVolume() 是个空操作，写多少都不影响播放。
--   ★ 第十轮q / 第十轮s 两版都栽在这一句上（玩家反馈「枪械音量调节没有用」）。
--
--   真正进入最终响度的只有 Sound.txt 里的 clip.volume：
--       GameSoundClip.getEffectiveVolume() = clip.volume * getUserVolume()(=1)
--       FMODSoundEmitter$Sound.getVolume() = Sound.volume * getEffectiveVolume()
--   clip.volume 是【脚本解析时】写进去的，运行期没有 setter。
--
-- ██ 所以做法 ██
--   把音量「预烘焙」成多个 sound 名（同一个 .ogg，不同 volume）：
--       QBZ192          → 100%（根名，原版行为，什么都不动）
--       QBZ192_v80      → 80%
--       QBZ192_v30      → 30%
--   （档位表由 tools/gen_gun_volume_sounds.py 生成，
--     落在 media/scripts/Willowbrook Bastion!GunVolumeLevels.txt）
--   运行时按沙盒值挑一个名字写进武器的 SwingSound：
--   枪声是动画事件里 `owner.playSound(weapon.getSwingSound())` 现取的，
--   所以改名当帧生效（WB_FunSounds 的喵喵枪就是靠这条路改本发枪声的）。
--   ★ SoundRadius 一个字都不动 ⇒ 引怪范围不受影响（半径才是引怪开关）。
--
-- ██ 历史坑（别再踩）██
--   ① gun:setSoundVolume()        —— HandWeapon.SoundVolume 对枪械是死字段：
--      IsoLivingCharacter.DoAttack 里那条 addSound / playSound 整段包在
--      `if (!weapon.isRanged())` 里，枪械根本不进。
--   ② GameSound:setUserVolume()   —— 见上，读端被死开关短路。
--   ③ 对没声明过的名字调 GameSounds.getSound —— 那是 getOrCreateSound，
--      会新建一条空 GameSound 并永久登记进 soundByName，之后补文件也不会重载。
--
-- ██ 档位口径 ██
--   沙盒值单位 %：100 = 原始音量（用根名，等价于没装本模块），0 = 静音，
--   200 = 加倍。步长 10%（= STEP），滑块也是 10% 一档，所见即所得。
--   沙盒值可能以 java.lang.Double 返回（Kahlua 里 type() 是 "userdata"），
--   一律 tostring -> tonumber，绝不对它调 Java 方法、绝不参与算术。
--
-- ██ 历史坑④（2026-10-17 第十轮x，多人模式报错）██
--   报错栈：
--     pcall(WB_GunVolume.lua:165) -> GunSoundApply(165) -> Add(262)
--     java.lang.RuntimeException: ... IsoPlayer.updateInternal2(IsoPlayer.java:2325)
--   2325 行 = `SafetySystemManager.update(p)`（pz_linetable.py 反查 + 反编译确认）。
--   链路：OnWeaponSwing = 开枪瞬间 -> owner.playSound(SwingSound)
--         -> IsoGameCharacter.playSound -> CharacterSoundEmitter.playSound
--         -> FMODSoundEmitter.playSound(String)
--         -> GameSounds.getSound(String)  ← ★ 是 getOrCreateSound（不是只读查询！）
--         -> 名字没登记过就【现建一条空 GameSound + 一条 clips 为空的 clip】
--           并永久写进 soundByName
--         -> GameSound.getRandomClip() 对空列表调 Rand.Next(0) -> 抛 RuntimeException
--         -> 异常冒到外层 pcall，而那时栈底还在 IsoPlayer.updateInternal2 里
--   ★★ 所以 wav 和 ogg 不是一回事：
--      .wav 能靠 getOrCreateSound 的自动探测现挂（Fudge 的 WB_Silent.wav 就是这么活的）；
--      .ogg 声明块里【没写 clip.file】时，引擎只去找 FMOD Studio event，
--      找不到就留一个空 clip ⇒ 一发枪响一条"空 GameSound"，然后开枪必崩。
--   ⇒ 本模块只允许把 SwingSound 指向【确认有文件】的名字：
--      · 运行时用 GameSound:getRandomClip() / GameSound:getClips() 现查（只读，不新建）
--      · 启动时用 media/scripts 解析出来的 Sound 目录再核一遍（双保险）
--      · 查不到就留在根名（根名是武器脚本自带的，本来就在播，天生安全）
--      · 另外为了完全堵死这条路，所有档位在 Sound.txt / GunVolumeLevels.txt 里
--        都显式写了 clip.file（见 tools/gen_gun_volume_sounds.py）
-- ============================================================================

WB = WB or {}

-- sound 根名 -> 沙盒选项短名
-- ★ 名字必须和 Sound.txt 的 sound 块、武器脚本的 SwingSound 完全一致
--   （带空格的那个也是原名，别改）
local SOUND_OPT = {
	-- 主枪声
	["NP4292G"]                = "GunVolumeNP4292G",
	["QBZ192"]                 = "GunVolumeQBZ192",
	["West2Asnape Rifle"]      = "GunVolumeWest2",
	["W2ARP"]                  = "GunVolumeType97",
	-- 消音枪声：四条统一跟「消音器枪声音量」
	["NP4292G_sup"]            = "SuppressorVolume",
	["QBZ192_sup"]             = "SuppressorVolume",
	["W2ARP_sup"]              = "SuppressorVolume",
	["WB_West2Sup"]            = "SuppressorVolume",
	-- ★ 三条 *_echo 已于第十轮s 连同 WB_GunEcho.lua 与 .ogg 一起删除
	--   （那是最早那版枪声素材，叠在主枪声后面听着就像"退回旧版"）。
}

local PREFIX = "WillowbrookEffects."
local MIN_PCT, MAX_PCT = 0, 200
local STEP = 10                 -- ★ 必须与 tools/gen_gun_volume_sounds.py 的 STEP 一致
local CACHE_MS = 1000           -- 沙盒值缓存：改完 1 秒内一定生效

local CACHE = {}
local LAST_STEPS = {}           -- opt -> 当前生效档位（10 的倍数），用于判断"滑块变了"

-- ★ 装箱数值（Double / Float / Integer）在 Kahlua 里是 "userdata"，
--   不能算术、不能调 .doubleValue()；唯一安全路径 = tostring → tonumber。
local function toNum(v, dflt)
	if type(v) == "number" then return v end
	local ok, s = pcall(function() return tostring(v) end)
	if ok and type(s) == "string" then
		local n = tonumber(s)
		if type(n) == "number" then return n end
	end
	return dflt
end

local function pctOf(name)
	local now = getTimestampMs()
	local c = CACHE[name]
	if c ~= nil and now >= c.t and (now - c.t) < CACHE_MS then
		return c.v
	end

	local v = 100
	local ok, val = pcall(function()
		local so = getSandboxOptions()
		if so == nil then return nil end
		local opt = so:getOptionByName(PREFIX .. name)
		if opt == nil then return nil end
		return opt:getValue()
	end)
	if ok and val ~= nil then
		local n = toNum(val, nil)
		if n ~= nil then v = n end
	end

	if v < MIN_PCT then v = MIN_PCT end
	if v > MAX_PCT then v = MAX_PCT end
	CACHE[name] = { t = now, v = v }
	return v
end

-- 百分比 -> 档位（10 的倍数，四舍五入）
local function stepOf(pct)
	local s = math.floor((pct + STEP / 2) / STEP) * STEP
	if s < MIN_PCT then s = MIN_PCT end
	if s > MAX_PCT then s = MAX_PCT end
	return s
end

-- 名字 -> 根名（剥掉 _v<数字> 后缀）
--   "QBZ192_v80"      -> "QBZ192"
--   "NP4292G_sup_v60" -> "NP4292G_sup"
local function baseOf(snd)
	return (string.gsub(snd, "_v%d+$", ""))
end

-- ===========================================================================
-- 「这条 sound 到底有没有声音」—— 第十轮x（多人模式 RuntimeException）
--
-- 为什么必须查：OnWeaponSwing 改完 SwingSound，引擎当帧就
--   owner.playSound(name) -> GameSounds.getSound(name)
-- 而 getSound = getOrCreateSound：名字没登记过就【现建一条空 GameSound】，
-- 它的 clips 是空列表，紧接着 GameSound.getRandomClip() 调 Rand.Next(0)
-- 直接抛 java.lang.RuntimeException（栈会挂到 IsoPlayer.updateInternal2 上）。
-- 建出来的空 sound 还永久留在 soundByName 里，之后每次播都崩。
--
-- 所以这里只做【只读】探测，三种途径，任一确认有文件才算安全：
--   ① GameSound:getRandomClip()  != nil      （运行时最快的判据）
--   ② GameSound:getClips():size() > 0
--   ③ 启动时从 media/scripts 解析出来的 Sound 目录（SCRIPT_OK）
-- 三样都拿不到 ⇒ 当成"不安全"，退回根名。宁可没变小声，也绝不崩。
-- ===========================================================================
-- ★ 注意：这两张表放进 WB 命名空间而不是 local。
--   原因：lupa 的 lua55 里 `local X = X` 这类写法右侧会取到 nil（Lua 5.4+ 语义），
--   实测会让缓存在测试里"永远写不进去"。真机是 Kahlua(5.1) 不受影响，
--   但放命名空间更直观、也方便自检直接读。
--
-- ★★ 铁律：这两张表【只许原地清空，不许重新绑定】。
--   `local VERIFIED = WB.GunVolumeVerified` 取的是引用快照；一旦写
--   `VERIFIED = {}`，模块内的 upvalue 指向新表，而 WB.GunVolumeVerified
--   还挂在旧表上 ⇒ 外部（自检 / 测试）看到的永远是过期快照，
--   怎么清都清不掉。统一走下面两个 wipe 函数。
WB.GunVolumeVerified = {}   -- 名字 -> true（确认有 clip）/ false（确认没有）
WB.GunVolumeScriptOK = nil  -- 名字 -> true（从 Sound 目录解析出来的"有 file / event"）
local VERIFIED = WB.GunVolumeVerified
local SCRIPT_OK = nil     -- 名字 -> true（从 Sound 目录解析出来的"有 file / event"）

-- 原地清空（保留表身份）。Kahlua(5.1) 与 lua55 行为一致。
local function wipeTable(t)
	if type(t) ~= "table" then return {} end
	local ks = {}
	for k in pairs(t) do ks[#ks + 1] = k end   -- ★ 先取快照再删（边遍历边删会漏）
	for i = 1, #ks do t[ks[i]] = nil end
	return t
end

local function wipeSoundCaches()
	wipeTable(VERIFIED)
	SCRIPT_OK = nil
end

-- Sound 目录：脚本系统解析完 Sound.txt 后的产物，只读遍历。
-- 字段名在不同版本间有出入（Sound / SoundScript / name / getName / m_Name），
-- 一律 pcall + 逐个试，拿不到就当没有（会退回运行时探测）。
local function buildScriptIndex()
	if SCRIPT_OK ~= nil then return SCRIPT_OK end
	SCRIPT_OK = {}
	local list = nil
	-- 1) getScriptManager():getAllSounds()  2) ScriptManager.instance.sounds
	pcall(function() list = getScriptManager():getAllSounds() end)
	if list == nil then
		pcall(function() list = ScriptManager.instance.sounds end)
	end
	if list == nil then return SCRIPT_OK end
	local n = 0
	pcall(function() n = list:size() end)
	if type(n) ~= "number" or n <= 0 then return SCRIPT_OK end
	if n > 4096 then n = 4096 end
	for i = 0, n - 1 do
		local snd = nil
		pcall(function() snd = list:get(i) end)
		if snd ~= nil then
			local nm = nil
			for _, getter in ipairs({ "getName", "getSoundName", "m_Name", "name" }) do
				if nm == nil then
					pcall(function()
						local v = snd[getter]
						if type(v) == "function" then nm = v(snd) else nm = v end
					end)
					if type(nm) ~= "string" or nm == "" then nm = nil end
				end
			end
			if nm ~= nil then SCRIPT_OK[nm] = true end
		end
	end
	return SCRIPT_OK
end

-- 纯函数：给定一个名字，判断它是否"有声音"。
--   true  = 确认有
--   false = 确认没有
--   nil   = 判断不了（运行时还没加载 / 名字还没解析）
local function hasAudio(name)
	if type(name) ~= "string" or name == "" then return false end
	-- ★ 用 rawget：VERIFIED 只存 true / false，false 也是"查过了"。
	--   （也顺手避开 `local X = X` 这类在 Lua 5.4+ 里含义已变的写法。）
	if rawget(VERIFIED, name) ~= nil then return VERIFIED[name] end

	local verdict = nil

	-- ① / ② 运行时：这条名字是否已有非空 clip
	local known = false
	pcall(function()
		if GameSounds ~= nil and GameSounds.isKnownSound ~= nil then
			known = GameSounds.isKnownSound(name) == true
		end
	end)
	if known then
		local snd = nil
		pcall(function() snd = GameSounds.getSound(name) end)
		if snd ~= nil then
			local clipOk = false
			pcall(function() clipOk = snd:getRandomClip() ~= nil end)
			if clipOk then
				verdict = true
			else
				local cnt = 0
				pcall(function() cnt = snd:getClips():size() end)
				if type(cnt) == "number" and cnt > 0 then verdict = true end
			end
			-- ★ 注意：这里已经是"确认没 clip"——哪怕 Sound 目录里写了 file，
			--   也说明这条 sound 在本次启动时就没挂上音频（解析失败 / 文件丢了）。
			if verdict == nil then verdict = false end
		end
		-- snd == nil 但 isKnownSound 为真 ⇒ 状态异常，交给下面的目录判断
	end

	-- ③ 脚本目录兜底（启动早期 soundByName 还没建时，靠这个）
	if verdict == nil then
		local idx = buildScriptIndex()
		if idx[name] == true then verdict = true end
	end

	-- ★ 判断不了就不缓存（下次再查），避免"启动早期没加载完"被永久记成 false
	if verdict ~= nil then VERIFIED[name] = verdict end
	return verdict
end

-- 某条 sound 根名在当前沙盒值下应该用的【最终名】
--   档位 100 ⇒ 直接返回根名（保证默认配置下与"没装本模块"完全一致）
--   档位表缺这条 / 文件不存在 ⇒ 回落根名，不会变哑、更不会崩
function WB.GunSoundVariant(baseName)
	local opt = SOUND_OPT[baseName]
	if opt == nil then return baseName end

	local step = stepOf(pctOf(opt))
	LAST_STEPS[opt] = step
	if step == 100 then return baseName end

	local full = baseName .. "_v" .. step
	-- ★ 第十轮x：必须确认这条声音真的有文件才敢切过去（见上面「历史坑④」）。
	--   hasAudio 只做只读探测，绝不 getOrCreateSound。
	if hasAudio(full) ~= true then return baseName end
	return full
end

WB.GunSoundBaseOf = baseOf
WB.GunSoundHasAudio = hasAudio   -- 供自检 / 其它模块查询

-- ===========================================================================
-- 主入口：把一把枪的 SwingSound 调到「逻辑名 + 当前音量档」
--   逻辑名从【武器当前的 SwingSound】反推（剥 _vNN 后缀）⇒ 不需要知道枪型、
--   也不需要知道消音器装没装：
--       NP4292G           -> 按「NP4292G」那条滑块
--       NP4292G_sup       -> 按「消音器枪声音量」
--       不在 SOUND_OPT 里的（喵喵枪的 WB_Meow01、原版枪声…）一律不碰
--   返回 true = 这把枪归我们管。
-- ===========================================================================
function WB.GunSoundApply(gun)
	if gun == nil then return false end
	-- ★★ 第十轮x3：先用 instanceof 挡住非武器，再碰任何方法。
	--   教训（你机器 console 里每秒一条 ERROR 的真凶）：pcall 只能"不崩"，
	--   **Kahlua 对 pcall 捕获的异常照样打红色 ERROR 日志**。主手拿一块表，
	--   getSwingSound 不存在 → 每秒抛一次 → 每秒刷一条，看起来像还在报错。
	--   先验型让异常根本不发生，这才是正解；pcall 只留作最后保险。
	local isHW = false
	pcall(function() isHW = instanceof(gun, "HandWeapon") == true end)
	if not isHW then return false end
	local ok, cur = pcall(function() return gun:getSwingSound() end)
	if not ok or type(cur) ~= "string" or cur == "" then return false end

	local base = baseOf(cur)
	if SOUND_OPT[base] == nil then return false end

	local want = WB.GunSoundVariant(base)
	if want ~= cur then
		-- ★ 第十轮x：写之前再确认一次目标名字有文件（GunSoundVariant 已经查过，
		--   这里防的是"根名本身"被写成空 sound 的情况 —— 例如武器脚本写了个
		--   不存在的声音名。写不上去最多不生效，绝不留给引擎去 getOrCreateSound）。
		-- ★ nil（探测不出来，例如启动早期 soundByName 还没建）也必须当成"不安全"：
		--   与上面 GunSoundVariant 的 `hasAudio(full) ~= true` 保持同一口径。
		--   早先写成 `== false`，nil 时判不出来反而放行 —— 而那正是最危险的时刻。
		if hasAudio(want) ~= true then return false end
		pcall(function() gun:setSwingSound(want) end)
	end
	return true
end

-- 旧名兼容（第十轮s 之前 WB_Suppressor 调的是 WB.GunVolumeApply）
WB.GunVolumeApply = WB.GunSoundApply

WB.GunVolumePctOf = pctOf     -- 供自检 / 其它模块查询
WB.GunVolumeStepOf = stepOf

-- ---------------------------------------------------------------------------
-- 滑块变化后的一次性全量对齐
--   只为了"包里/手上的枪名别留着旧档位"，开枪那一下本来就会再对齐一次
--   （OnWeaponSwing 在开火结算之前）。所以这里可以很省：签名没变就直接返回。
-- ---------------------------------------------------------------------------
local function refreshGuns(player)
	local inv = nil
	pcall(function() inv = player:getInventory() end)
	if inv ~= nil then
		local items = nil
		pcall(function() items = inv:getItems() end)
		if items ~= nil then
			local n = 0
			pcall(function() n = items:size() end)
			if type(n) == "number" and n > 0 then
				if n > 2048 then n = 2048 end
				for i = 0, n - 1 do
					local it = nil
					pcall(function() it = items:get(i) end)
					-- setSwingSound 不会增删物品 ⇒ 边遍历边改是安全的
					if it ~= nil and instanceof(it, "HandWeapon") then
						WB.GunSoundApply(it)
					end
				end
			end
		end
	end
	local w = nil
	pcall(function() w = player:getPrimaryHandItem() end)
	if w ~= nil then WB.GunSoundApply(w) end
end

-- 当前 5 个滑块的档位签名（变了才做全量对齐）
local function stepSignature()
	local s = ""
	for _, opt in pairs(SOUND_OPT) do
		local step = LAST_STEPS[opt]
		s = s .. tostring(step) .. "|"
	end
	return s
end

-- ---------------------------------------------------------------------------
-- 应用时机
--   ① OnGameStart：沙盒值/存档就绪，清缓存
--   ② OnPlayerUpdate：1 秒一次 —— 检测滑块是否变了（变了才全量扫），
--      外加每秒钟把【手上那把枪】对齐一次（换枪 / 刚读档）
--   ③ OnWeaponSwing：开火结算之前对齐本发要用的枪声（★ 主路径）
--      ——枪声在动画事件里读 weapon:getSwingSound()，这里改一定赶得上
-- ---------------------------------------------------------------------------
local lastTick = 0
local lastSig = nil

safeEvent("OnGameStart", function()
	CACHE = {}          -- pctOf 的缓存表：模块内 local，rebind 无副作用（下面每次都会重新取）
	LAST_STEPS = {}
	wipeSoundCaches()   -- ★ 第十轮x：每次开局重查（脚本目录/声音表都会重解析）
	lastSig = nil
	lastTick = 0
end)

-- ★ 第十轮x：ResetLua / 从主菜单进游戏时，Sound 目录可能已经换了一批
--   （mod 列表变了、脚本重解析）⇒ 清掉两份缓存重新核。
local function resetSoundCaches()
	CACHE = {}
	LAST_STEPS = {}
	wipeSoundCaches()
	lastSig = nil
end
WB.GunVolumeResetCaches = resetSoundCaches   -- 供自检 / 测试主动清
if Events.OnMainMenuEnter ~= nil then
	Events.OnMainMenuEnter.Add(safeEvent("OnMainMenuEnter", resetSoundCaches))
end
if Events.OnResetLua ~= nil then
	safeEvent("OnResetLua", function() resetSoundCaches() end)
end

-- ★★ 第十轮x：OnWeaponSwing 的 player 在多人下可能不是 IsoPlayer
--   （原版在 client 侧传的是 attacker，server 侧也是 attacker；但第三方
--    换装/兼容 mod 会在别的时机补发这个事件）。一律先验型再碰。
--   而且就算它确实是玩家，只要不是本地玩家就不关我们的事 ——
--   枪声只在【播放者本机】现取 weapon:getSwingSound()，
--   改别人的武器名字毫无意义，还会白白写日志。
local function isLocalIsoPlayer(p)
	if p == nil then return false end
	local r = false
	pcall(function() r = instanceof(p, "IsoPlayer") == true end)
	if not r then return false end
	local local_ = false
	pcall(function() local_ = p:isLocalPlayer() == true end)
	return local_
end

safeEvent("OnPlayerUpdate", function(player)
	if not isLocalIsoPlayer(player) then return end
	local now = getTimestampMs()
	if now - lastTick < 1000 then return end
	lastTick = now

	for sndName, opt in pairs(SOUND_OPT) do
		LAST_STEPS[opt] = stepOf(pctOf(opt))
	end
	local sig = stepSignature()
	if sig ~= lastSig then
		lastSig = sig
		refreshGuns(player)
		return
	end

	local w = nil
	pcall(function() w = player:getPrimaryHandItem() end)
	if w ~= nil then WB.GunSoundApply(w) end
end)

safeEvent("OnWeaponSwing", function(player, weapon)
	-- ★★ 第十轮x：这个回调【必须】整体 pcall。
	--   它在 SwipeStatePlayer.enter 里同步触发，外面包着的是引擎的 Lua
	--   事件派发 —— 一旦我们抛异常，Java 侧的 RuntimeException 会顺着
	--   IsoPlayer.updateInternal2 冒出去（玩家看到的就是那条"莫名"的栈）。
	if not isLocalIsoPlayer(player) then return end
	if weapon == nil then return end
	pcall(WB.GunSoundApply, weapon)
end)

print("[WB_GunVolume] loaded (swing-sound volume tiers: 8 sounds x 20 steps, SoundRadius untouched)")
