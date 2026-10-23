--[[ ===========================================================
     WB_SandboxVolumeUI — 沙盒音量滑块 + 试听按钮（通用版）
     ===========================================================
     起点：2026-10-13 用户「暗金音效做成可调音量 + 右边放一个试听按钮」
     扩展：2026-10-17 用户「把 4 把强音效加入沙盒可调整，包括消音器要有试听按钮」
     ⇒ 从「只认一个选项」改成「SPECS 表里每一项都有一套 滑块 + 试听」，
       以后再加音效只需要往 SPECS 里加一行 + 在 Sound.txt 里给个 is3D=false 试听变体。

     ── 反编译/源码实证（B42.20）────────────────────────────────
     1) 沙盒界面 = media/lua/client/OptionScreens/SandboxOptions.lua
        · SandboxOptionsScreen:createControlForSetting(setting, tooltip) 按 setting.type 造控件
        · setting.type 由 ServerSettingsScreen.lua:5158-5190 决定：
              boolean → "checkbox"      double → "entry"（ISTextEntryBox）
              enum    → "enum"          integer→ "entry"
          ★ 也就是说原生沙盒里【根本没有滑块控件】，double 只能手打数字。
        · createPanel 负责右对齐排版：control:setX(panel:getWidth() - xOffset - control:getWidth())
          并用 control:getWidth()/getHeight() 参与布局 ⇒ 我们返回自定义控件即可无缝接入。
     2) 数值同步走 SandboxOptionsScreen:settingsToUI / settingsFromUI：
              double 类型 → control:setText(v) / option:parse(control:getText())
        ★ settingsFromUI 在 SandboxOptionsScreen:prerender() 里被【每帧】调用
          （self:settingsFromUI(self.nonDefaultOptions)），所以我们的控件 getText()
          必须永远返回可解析的数字字符串，否则 DoubleConfigOption.parse 每帧抛一次
          NumberFormatException（虽然它内部有 try/catch 不会崩，但会刷 DebugLog 日志）。
     3) 原生滑块控件：media/lua/client/RadioCom/ISUIRadio/ISSliderPanel.lua
        （有 setValues(min,max,step,shift) / setCurrentValue(v, ignoreOnChange) /
          getCurrentValue() / onValueChange(target, newValue, slider)）

     ── 实现 ────────────────────────────────────────────────────
     hook A：SandboxOptionsScreen.createControlForSetting
             → SPECS 里的选项返回「WB_SandboxVolumeControl」（ISSliderPanel + 右侧数值），
               仍保留 setText/getText 以兼容原生同步逻辑。
     hook B：SandboxOptionsScreen.createPanel
             → 每个控件右对齐后，在它右边补一个「试听」按钮（逐项各一个）。
     两处 hook 全部 pcall 包裹；任何异常都静默回退到原版行为（原生数字输入框 + 无按钮），
     保证最坏情况下沙盒界面依旧可用。

     ── 试听音效为什么要另做一份 ─────────────────────────────────
     GameSound.is3d 默认 true（反编译 GameSound.<init> 实证）。
     主菜单里的沙盒界面没有世界/玩家，只能 getSoundManager():getUIEmitter() + setPos(0,0,0)，
     3D 音效在那个位置会被距离衰减吃掉 ⇒ 完全听不见。
     所以试听用脚本里另做的 is3D = false 的 2D 变体（Sound.txt 里 WB_*Preview / WB_Prev*）。
     音量用 FMODSoundEmitter:setVolume(soundId, volume)。
     反编译 fmod.fmod.FMODSoundEmitter.setVolume(JF)V 实证：它遍历 toStart/instances，
     找到 ref == id 的 Sound 就 `Sound.volume = v`（正在播放也能改）⇒ 这条路是对的。
     ★★ 但 setVolume 只能用在【我们亲手拿到的 soundId】上（试听就是这样：playUISound
        之后立刻 setVolume）。游戏内开枪的 soundId 在引擎里，Lua 拿不到 ⇒
        枪声音量走的是「预烘焙音量档位 + 切 SwingSound」，见 client/WB_GunVolume.lua
        与 tools/gen_gun_volume_sounds.py。两者数值口径一致（档位 = 音量百分比）。

     ── ★★ 试听音量为什么"没变化"（2026-10-13 定案）──────────────
     SandboxOptions.lua 的真相：
       · 面板打开时【每帧】只走 prerender:937 → settingsFromUI(self.nonDefaultOptions)
         ⇒ 改的值先落在 **影子实例 nonDefaultOptions**（1164 行 new 出来的）
       · 只有点按钮时才 setSandboxVars():946 → settingsFromUI(getSandboxOptions()) 提交
     ⇒ optionVolume() 读 getSandboxOptions() 永远读到旧值（100）
       ⇒ 试听恒定 vol=1，滑块怎么拖都没反应。
     正解：**试听音量必须从【控件自己】读**（控件持有滑块真值），不去读沙盒选项。
     =========================================================== ]]--

if WB_SANDBOX_VOLUME_UI_LOADED then return end
WB_SANDBOX_VOLUME_UI_LOADED = true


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

-- 原生滑块控件（debug UI 也在用）；显式 require 以免加载顺序不确定
pcall(require, "RadioCom/ISUIRadio/ISSliderPanel")

local BTN_KEY = "Sandbox_WillowbrookEffects_Preview"

local MIN_V, MAX_V, STEP_V, SHIFT_V = 0, 100, 5, 25   -- 默认档（暗金音效沿用）
local VALUE_W = 44          -- 控件右侧留给数字的宽度
local BTN_GAP = 6

-- ============================================================
-- ★★ 音量项总表（沙盒选项名 / 范围 / 试听音效）
--   alt = 按住 Shift 试听的另一档声音（只有暗金音效有至臻档）
--   新增一行就自动获得「滑块 + 试听按钮」，不需要改 hook 逻辑。
-- ============================================================
local SPECS = {
	{
		name = "WillowbrookEffects.EnableLegendaryDropSound",
		min = 0, max = 100, step = 5, shift = 25,
		snd = "WB_LegendaryDropPreview",
		alt = "WB_LegendaryDropUberPreview",
	},
	{
		name = "WillowbrookEffects.GunVolumeNP4292G",
		min = 0, max = 200, step = 10, shift = 50,   -- 10% 一档：音频档位表就是 10% 一档（见 tools/gen_gun_volume_sounds.py）
		snd = "WB_PrevNP42",
	},
	{
		name = "WillowbrookEffects.GunVolumeQBZ192",
		min = 0, max = 200, step = 10, shift = 50,   -- 10% 一档：音频档位表就是 10% 一档（见 tools/gen_gun_volume_sounds.py）
		snd = "WB_PrevQBZ",
	},
	{
		name = "WillowbrookEffects.GunVolumeWest2",
		min = 0, max = 200, step = 10, shift = 50,   -- 10% 一档：音频档位表就是 10% 一档（见 tools/gen_gun_volume_sounds.py）
		snd = "WB_PrevWest2",
	},
	{
		name = "WillowbrookEffects.GunVolumeType97",
		min = 0, max = 200, step = 10, shift = 50,   -- 10% 一档：音频档位表就是 10% 一档（见 tools/gen_gun_volume_sounds.py）
		snd = "WB_Prev971",
	},
	{
		name = "WillowbrookEffects.SuppressorVolume",
		min = 0, max = 200, step = 10, shift = 50,   -- 10% 一档：音频档位表就是 10% 一档（见 tools/gen_gun_volume_sounds.py）
		snd = "WB_PrevQBZSup",
	},
}

local SPEC_BY_NAME = {}
for _, s in ipairs(SPECS) do SPEC_BY_NAME[s.name] = s end

-- ============================================================
-- ★★ 严格转数值（必须校验 type！）
--   KahluaUtil.type() 反编译实证（se.krka.kahlua.vm.KahluaUtil.type）：
--       null→"nil"  String→"string"  **Double→"number"**  Boolean→"boolean"
--       JavaFunction/LuaClosure→"function"  KahluaTable→"table"
--       Coroutine→"coroutine"  **其余一切 → "userdata"**
--     ★ 关键：只有 java.lang.Double 算 number，Float / Integer / Long / BigDecimal
--       这些装箱数值统统被报成 "userdata"！
--   ----------
--   ★★ 所以【绝对不能】对 v 调用任何 Java 方法（:doubleValue()/:intValue()/:longValue()）：
--     它们不是 Lua 可见成员 ⇒ v.doubleValue == nil ⇒ 调用 nil ⇒
--     走 Kahlua 的 "Object tried to call nil in <函数名>" 分支 →
--        java.lang.RuntimeException:            （消息是空串！因为匿名闭包名是空的）
--         at KahluaUtil.fail(KahluaUtil.java:100)
--     实测：拖一下滑块就是一行「dumping Lua stack trace」，单个会话 183 次。
--   ----------
--   ★ 唯一安全的转换路径 = tostring() → tonumber()。
--     反编译 KahluaUtil.tostring 实证：普通 Java 对象走到最后一步 `o.toString()`
--     （offset 342-346），所以 Float 20.0 → "20.0"，tonumber 能解。
--     pcall 再包一层，任何意外都只返回默认值，永不抛。
--   ----------
--   为什么上一版会写 `self.value + 0.5` 抛 `__add not defined for operands`：
--     同一个坑的另一面 —— 装箱数值在 Lua 里不能参与算术。
--     所以任何进入本控件的数字都必须过这里，并保证返回【纯 Lua number】。
-- ============================================================
local function toNum(v, dflt)
	if type(v) == "number" then return v end

	local ok, s = pcall(function() return tostring(v) end)
	if ok and type(s) == "string" then
		-- 先直接试（"100" / "100.0" / "1.0E2" 都能解）
		local n = tonumber(s)
		if type(n) == "number" then return n end

		-- 再试"整串就是一个数"（锚定 + 允许前后空白/正负号/科学计数法）
		-- ★ 必须锚定 ^...$：否则 "table: 0x7f3a9c" 会被抠出个 0 来
		local m = string.match(s, "^%s*([-+]?%d+%.?%d*[eE]?[-+]?%d*)%s*$")
		if type(m) == "string" then
			local n2 = tonumber(m)
			if type(n2) == "number" then return n2 end
		end
	end

	return dflt
end

local function clamp(v, lo, hi)
	if v == nil then return nil end
	if type(v) ~= "number" then return nil end
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

-- ============================================================
-- 读某个沙盒音量（0~100 / 0~200，按项范围夹取）
-- ============================================================
local function optionValue(name, lo, hi)
	if lo == nil then lo = MIN_V end
	if hi == nil then hi = MAX_V end
	local so = getSandboxOptions()
	if so == nil then return hi end
	local opt = so:getOptionByName(name)
	if opt == nil then return hi end
	local n = toNum(opt:getValue(), hi)     -- ★ 必须过严格转换：这个函数会被每帧调用
	if type(n) ~= "number" then return hi end
	return clamp(n, lo, hi)
end

-- ============================================================
-- 一次性自检（只打一次，便于下次从 console.txt 定位）
-- ============================================================
local g_diagDone = false
local function wbDiag(self, where)
	if g_diagDone then return end
	g_diagDone = true
	local sv = "n/a"
	if self ~= nil and self.slider ~= nil then
		local ok, v = pcall(function() return self.slider:getCurrentValue() end)
		sv = ok and (tostring(v) .. "(" .. type(v) .. ")") or "ERR"
	end
	print(string.format(
		"[WB_SandboxVolumeUI] diag@%s: opt=%s value=%s(%s) slider=%s sliderVal=%s",
		tostring(where), tostring(self and self.optName),
		tostring(self and self.value), type(self and self.value),
		tostring(self ~= nil and self.slider ~= nil), sv))
end

-- 滑块回调原始值自检：只打一次。
-- ★ 这一条是 2026-10-13 那个空消息 RuntimeException 的定位器：
--   如果 v 的 type 是 userdata，就证实了「Java 装箱数值（Float/Integer/Long）
--   在 Lua 里是 userdata」，而 toNum 走的 tostring 路线能把它救回来。
local g_sliderDiagDone = false
local function wbSliderDiag(v, n)
	if g_sliderDiagDone then return end
	g_sliderDiagDone = true
	local ok, s = pcall(function() return tostring(v) end)
	print(string.format("[WB_SandboxVolumeUI] slider callback: raw=%s type=%s -> toNum=%s(%s)",
		ok and s or "ERR", type(v), tostring(n), type(n)))
end

-- ============================================================
-- 试听
-- ============================================================
local g_prevEm, g_prevId = nil, 0

local function stopPreview()
	if g_prevEm ~= nil and g_prevId ~= nil and g_prevId ~= 0 then
		pcall(function() g_prevEm:stopSound(g_prevId) end)
	end
	g_prevEm, g_prevId = nil, 0
end

-- ★ pct: 0~100(200) 的 Lua number。没传就读沙盒选项（兜底）。
--   注意：面板打开期间 getSandboxOptions() 里【还是旧值】（改动只在 nonDefaultOptions
--   影子实例里，要到点按钮 setSandboxVars() 才提交），所以调用方必须传控件真值。
local function playPreview(name, pct, spec)
	stopPreview()
	if type(name) ~= "string" or name == "" then return end

	local lo, hi = MIN_V, MAX_V
	if spec ~= nil then
		lo = spec.min or MIN_V
		hi = spec.max or MAX_V
	end

	local p = toNum(pct, nil)
	if p == nil and spec ~= nil then p = optionValue(spec.name, lo, hi) end
	if p == nil then p = hi end
	p = clamp(p, lo, hi)

	local vol = p / 100.0
	if type(vol) ~= "number" then vol = 1.0 end
	-- 音量为 0 时按 25% 播一次，否则按钮看起来像坏了（用户至少在听得到的前提下知道音效长什么样）
	if vol <= 0.001 then vol = 0.25 end

	local em, id, why = nil, nil, ""
	local ok = pcall(function()
		local sm = getSoundManager()
		if sm == nil then why = "no SoundManager" return end
		em = sm:getUIEmitter()
		if em == nil then why = "no UIEmitter" return end
		em:setPos(0, 0, 0)
		id = em:playSound(name)
	end)

	-- ★ id 是 Java long 的装箱（Long），type() 是 "userdata" ⇒ 必须过 toNum，不能直接 == 0
	local idNum = toNum(id, 0)
	if not ok or em == nil or id == nil or idNum <= 0 then
		-- 回退：直接走 UI 音效通路（无法单独控音量）
		local ok2 = pcall(function() getSoundManager():playUISound(name) end)
		print(string.format("[WB_SandboxVolumeUI] preview FALLBACK(%s) %s pct=%s uisound=%s",
			why, tostring(name), tostring(p), tostring(ok2)))
		return
	end

	g_prevEm, g_prevId = em, id

	local setOk = true
	if vol < 0.999 or vol > 1.001 then
		-- FMODSoundEmitter.setVolume(long id, float v) 反编译实证：直接写 Sound.volume，在播也能改
		local okv = pcall(function() em:setVolume(id, vol) end)
		if not okv then
			setOk = false
			pcall(function() em:setVolumeAll(vol) end)
		end
	end
	print(string.format("[WB_SandboxVolumeUI] preview %s pct=%s vol=%s setVolume=%s",
		name, tostring(p), tostring(vol), tostring(setOk)))
end

-- ============================================================
-- 自定义控件：滑块 + 数值（范围按 SPECS 逐项配置）
-- 原生 settingsToUI/settingsFromUI 只会调 setText/getText，所以把这两个补齐即可无缝对接。
--
-- ★★ 为什么整块塞进函数（2026-10-17「检查报错」定案）──────────
--   实测 DebugLog：主菜单点 Mods 触发 getCore():ResetLua("default","modsChanged")
--   的那一趟里，本文件被排在 ISPanel 之前加载 ⇒ 原来文件级的
--       WB_SandboxVolumeControl = ISPanel:derive(...)
--   直接抛 attempted index: derive of non-table: null，
--   而且【中断了整个文件】⇒ 后面所有 hook 一个都没装上。
--   ★ 同一趟里原版自己也在抛同样的错（ISVehicleSeatUI.lua:61、
--     ISVehicleRoadtripDebug.lua:3 都是 derive of non-table）⇒
--     这是那一趟的加载顺序问题，不是我们的锅；但我们不该跟着刷栈。
--   现在改成「按需建类」：谁要用谁调 ensureControlClass()，
--   ISPanel 还没就绪就返回 nil ⇒ 调用方回退原版数字输入框；
--   等 OnMainMenuEnter / OnResetLua 重试时自然建好。
--   （★ 不用 require("ISUI/ISPanel") 自助补加载：同一趟里实测
--     require 对「尚未执行」的文件也会直接失败刷 WARN，靠重试更干净。）
-- ============================================================
local function ensureControlClass()
	if WB_SandboxVolumeControl ~= nil then return WB_SandboxVolumeControl end
	if ISPanel == nil then return nil end

	local C = ISPanel:derive("WB_SandboxVolumeControl")
	WB_SandboxVolumeControl = C

	function C:createChildren()
		local w = self:getWidth()
		local h = self:getHeight()
		local sliderW = w - VALUE_W - 2
		if sliderW < 60 then sliderW = 60 end

		local slider = ISSliderPanel:new(0, 0, sliderW, h, self, C.onSliderChanged)
		slider:initialise()
		slider:instantiate()
		-- true = 不要重置当前值
		slider:setValues(self.minV, self.maxV, self.stepV, self.shiftV, true)
		slider.doToolTip = false                               -- 关掉箭头上的「加大步长」提示
		slider.toolTip = nil
		-- ★ 一定喂纯 Lua number（toNum 保证），否则 setCurrentValue 里的算术会抛
		local init = toNum(self.value, nil)
		if init == nil then init = optionValue(self.optName, self.minV, self.maxV) end
		if init == nil then init = self.maxV end
		init = clamp(init, self.minV, self.maxV)
		self.value = init
		slider:setCurrentValue(init, true)
		self.slider = slider
		self:addChild(slider)
	end

	-- 滑块回调：签名必须能被 ISSliderPanel:doOnValueChange 直接调用
	--   doOnValueChange → self.onValueChange(self.target, _newvalue, self)
	function C:onSliderChanged(_target, v)
		local n = toNum(v, nil)
		-- ★ 兜底：万一回调参数是奇怪的装箱值，直接问滑块本人要（currentValue 一定是 Lua number）
		if n == nil and self.slider ~= nil then
			local ok, sv = pcall(function() return self.slider:getCurrentValue() end)
			if ok then n = toNum(sv, nil) end
		end
		wbSliderDiag(v, n)
		if n == nil then
			wbDiag(self, "onSliderChanged(bad type)")
			return
		end
		self.value = clamp(n, self.minV, self.maxV)
	end

	-- 返回控件当前的音量百分比（纯 Lua number）。
	-- ★ 试听必须走这里：面板打开期间沙盒选项里还是旧值。
	function C:getVolumePct()
		local v = nil
		if self.slider ~= nil then
			local ok, sv = pcall(function() return self.slider:getCurrentValue() end)
			if ok then v = toNum(sv, nil) end
		end
		if v == nil then v = toNum(self.value, nil) end
		if v == nil then v = optionValue(self.optName, self.minV, self.maxV) end
		if v == nil then v = self.maxV end
		if type(v) ~= "number" then v = self.maxV end   -- 最后一道保险
		v = clamp(v, self.minV, self.maxV)
		self.value = v
		return v
	end

	-- 供 SandboxOptionsScreen:settingsToUI 调用
	function C:setText(s)
		local n = toNum(s, nil)
		if n == nil then n = optionValue(self.optName, self.minV, self.maxV) end
		if type(n) ~= "number" then n = self.maxV end
		n = clamp(n, self.minV, self.maxV)
		self.value = n
		if self.slider ~= nil then
			pcall(function() self.slider:setCurrentValue(n, true) end)
		end
	end

	-- 供 SandboxOptionsScreen:settingsFromUI 调用
	-- ★ 每帧都会调（prerender → settingsFromUI → option:parse(control:getText())），
	--   所以必须【永远返回可解析的整数字符串】且【绝不抛异常】。
	--   真值以滑块为准（self.value 只当缓存）；滑块不在就直接读沙盒选项。
	function C:getText()
		local v = self:getVolumePct()   -- 内部已做全套 type 校验 + 夹取
		if type(v) ~= "number" then v = self.maxV end
		wbDiag(self, "getText")
		return string.format("%d", math.floor(v + 0.5))
	end

	function C:render()
		ISPanel.render(self)
		local txt = "100"
		local ok, s = pcall(function() return self:getText() end)
		if ok and type(s) == "string" then txt = s end
		local font = UIFont.Small
		local fh = getTextManager():getFontHeight(font)
		self:drawTextRight(txt, self:getWidth() - 2, (self:getHeight() - fh) / 2 + 1, 1, 1, 1, 1, font)
	end

	function C:new(x, y, width, height, initialValue, spec)
		local o = ISPanel:new(x, y, width, height)
		setmetatable(o, self)
		self.__index = self
		o.background = false
		o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
		o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
		o.slider = nil

		o.optName = (spec ~= nil and spec.name) or nil
		o.minV   = (spec ~= nil and spec.min)   or MIN_V
		o.maxV   = (spec ~= nil and spec.max)   or MAX_V
		o.stepV  = (spec ~= nil and spec.step)  or STEP_V
		o.shiftV = (spec ~= nil and spec.shift) or SHIFT_V
		if type(o.minV)   ~= "number" then o.minV = MIN_V end
		if type(o.maxV)   ~= "number" then o.maxV = MAX_V end
		if type(o.stepV)  ~= "number" then o.stepV = STEP_V end
		if type(o.shiftV) ~= "number" then o.shiftV = SHIFT_V end

		o.value = toNum(initialValue, nil)
		if o.value == nil and o.optName ~= nil then
			o.value = optionValue(o.optName, o.minV, o.maxV)
		end
		if o.value == nil then o.value = o.maxV end
		if type(o.value) ~= "number" then o.value = o.maxV end
		o.value = clamp(o.value, o.minV, o.maxV)
		return o
	end

	return C
end

-- 文件级先试建一次：ISPanel 已在就直接建好；不在则等 hook 调用/事件重试时再建。
pcall(ensureControlClass)

-- 用于兜底：把 setting.text 转成初始值
local function controlMetrics()
	local h = getTextManager():getFontHeight(UIFont.Medium) + 6
	-- 与 SandboxOptions.lua 里的 CONTROL_WIDTH 保持一致
	local w = 150 + ((getCore():getOptionFontSizeReal() - 1) * 50)
	if w < 120 then w = 120 end
	return w, h
end

-- ============================================================
-- 安装 hook
-- ============================================================
local function installHooks()
	if SandboxOptionsScreen == nil then return false end
	if SandboxOptionsScreen.__wbVolumeHooked then return true end

	-- ISPanel 已就绪就先建好（幂等）；没就绪也不拦着装 hook —— hook A 调用时会再试
	ensureControlClass()

	local ORIG_CTRL  = SandboxOptionsScreen.createControlForSetting
	local ORIG_PANEL = SandboxOptionsScreen.createPanel
	if type(ORIG_CTRL) ~= "function" or type(ORIG_PANEL) ~= "function" then
		return false
	end

	-- ---- hook A：把我们关心的那几项换成滑块 ----
	SandboxOptionsScreen.createControlForSetting = function(self, setting, tooltip)
		local spec = nil
		if setting ~= nil and setting.name ~= nil then spec = SPEC_BY_NAME[setting.name] end
		if spec ~= nil then
			local ok, ctl = pcall(function()
				-- ★ 按需建类：ISPanel 那一趟没就绪时返回 nil ⇒ error 落到下面 fallback
				local C = ensureControlClass()
				if C == nil then error("ISPanel not ready", 0) end
				local w, h = controlMetrics()
				local iv = toNum(setting.text, nil)
				local c = C:new(0, 0, w, h, iv, spec)
				c:initialise()
				c:instantiate()
				-- 每次建面板打一行，方便定位「值到底是什么类型」
				print(string.format("[WB_SandboxVolumeUI] ctl created: %s text=%s(%s) init=%s -> value=%s(%s)",
					tostring(spec.name), tostring(setting.text), type(setting.text), tostring(iv),
					tostring(c.value), type(c.value)))
				return c
			end)
			if ok and ctl ~= nil then
				return ctl
			end
			print("[WB_SandboxVolumeUI] custom slider failed, fallback to native control")
		end
		return ORIG_CTRL(self, setting, tooltip)
	end

	-- ---- hook B：每个控件右边补一个「试听」按钮 ----
	SandboxOptionsScreen.createPanel = function(self, page)
		local panel = ORIG_PANEL(self, page)
		local okb, errb = pcall(function()
			if panel == nil then return end
			if panel.controls == nil then return end
			if panel.__wbPreview ~= nil then return end
			panel.__wbPreview = {}

			local label = getText(BTN_KEY)
			local bw = getTextManager():MeasureStringX(UIFont.Small, label) + 14
			if bw < 46 then bw = 46 end

			for _, spec in ipairs(SPECS) do
				local ctl = panel.controls[spec.name]
				if ctl ~= nil then
					local btn = ISButton:new(ctl:getX() + ctl:getWidth() + BTN_GAP, ctl:getY(),
						bw, ctl:getHeight(), label, nil, nil)
					btn:initialise()
					btn:instantiate()
					btn.onclick = function()
						-- ★ 音量必须取【控件真值】：面板打开期间沙盒选项里还是旧值
						local pct = nil
						local okp, p = pcall(function() return ctl:getVolumePct() end)
						if okp then pct = p end
						-- 只有暗金音效有至臻档：Shift+点 试听 alt
						local snd = spec.snd
						if spec.alt ~= nil and isShiftKeyDown() then snd = spec.alt end
						playPreview(snd, pct, spec)
					end
					panel:addChild(btn)
					panel.__wbPreview[spec.name] = { btn = btn, ctl = ctl }

					-- 老代码/老测试认这两个字段（暗金音效那一项）
					if spec.name == "WillowbrookEffects.EnableLegendaryDropSound" then
						panel.__wbVolumeBtn = btn
						panel.__wbVolumeCtl = ctl
					end
				end
			end
		end)
		if not okb then
			print("[WB_SandboxVolumeUI] preview buttons failed: " .. tostring(errb))
		end
		return panel
	end

	SandboxOptionsScreen.__wbVolumeHooked = true
	print(string.format("[WB_SandboxVolumeUI] hooks installed (control class=%s, rows=%d)",
		tostring(WB_SandboxVolumeControl ~= nil), #SPECS))
	return true
end

-- 多重兜底：OnGameBoot 之后 SandboxOptionsScreen 一定存在；万一没赶上，进主菜单再试。
safeEvent("OnGameBoot", function()
	if not installHooks() then
		print("[WB_SandboxVolumeUI] SandboxOptionsScreen not ready at boot, will retry on main menu")
	end
end)

safeEvent("OnMainMenuEnter", function()
	installHooks()
end)

-- ★ Lua 重置（主菜单点 Mods / 改选项都会触发）后重装一次（2026-10-17）：
--   那一趟的加载顺序可能让本文件早于 ISUI 加载 ⇒ 文件级 pcall(ensureControlClass)
--   建不出类、hook 也没装。重置结束时这些原版类必定已就绪 ⇒ 在这里补上。
safeEvent("OnResetLua", function()
	installHooks()
end)

print("[WB_SandboxVolumeUI] loaded (volume sliders + preview buttons).")
