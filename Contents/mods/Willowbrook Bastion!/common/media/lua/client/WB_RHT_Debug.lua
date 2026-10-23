--[[--------------------------------------------------------------------------
  柳溪镇 Willowbrook Bastion!  ——  品阶系统「快速测试」按键（开发用工具）

  ★ 这是调试工具：正式发布前把本文件的 ENABLE 置 false（或直接删文件），
    并把 shared/WB_RingHiltTier_Def.lua 里的 WB_RHT.DEBUG_API 置 false。

  为什么需要它：品阶要 0 / 50 / 150 / 350 / 1350 / 4350 累计击杀才升一档，
  真打要很久。这里给几个按键，直接把手里那把武器的状态顶上去，
  走的是【和真实击杀 / 真实掉落完全一样的流程】。

  ★★ 为什么不用 F7/F8/F9（2026-10-14 改）：
     F7/F8/F9 在别人机器上被占用了（键盘媒体键 / 其它模组的调试菜单都会吃这几个键），
     按下去没反应。现在改成【Ctrl + Alt + 数字】组合键 —— 组合键不会被单键绑定吃掉，
     也不需要按功能键（笔记本要按 Fn 的那种键盘同样能用）。

  用法：手里【拿着】要测的武器（汉环首刀 / 灰烬使者 / 秦皇剑 / 少女之枪 /
        环氧玻璃引拔棒），然后按键：

      Ctrl + Alt + 1  →  +50 击杀（优秀 0 → 精良 50；连按可一路顶到至臻神话）
      Ctrl + Alt + 2  →  +1000 击杀（一次跨好几档，快速看高品阶效果）
      Ctrl + Alt + 3  →  清零（击杀 / 品阶 / 词条全清，回到干净的「优秀」）
      Ctrl + Alt + 4  →  重掷随机生成（= 掉落/锻造那套：随机品阶 + 随机词条）
      Ctrl + Alt + 6  →  【负重 / 装备词条诊断】：打出
                        ① 力量等级、引擎原生 maxWeight、我们写进去的目标值
                           （力量 >10 时 = 10 级基准 + 每级 2 点）
                        ② 当前【生效中】的武器（主手 + 背挂槽）各自有哪些词条
                        —— 「词条加持只在手上/背上生效」这条改动的验证键。
                        ★ 移速诊断键已于 2026-10-15 移除（移速词条整体撤掉了）

      Ctrl + Alt + 7  →  【后摇诊断】：打出「手持武器攻速词条% + 当前 meleeDelay」。
                        引擎每次挥砍结束会把 meleeDelay 写成 12（长矛 8），
                        攻速词条 +v% 会把它压成 12×(1−v%) —— 这就是「后摇」。
                        想看过程：把 WB_StatAffix 里的 DEBUG 置 true，会打
                        [WB_ATK] meleeDelay 12.00 -> 7.20 (raw 12.00, +40%)

      （备用：Shift + F7 / F8 / F9 等价于上面 1 / 2 / 3 —— 键盘上功能键能用的话）

  每次按键都会往 console.txt（%UserProfile%/Zomboid/console.txt）打一行结果，
  里面有 kill / tier / 当前词条，方便核对。背包里其它武器不受影响。
--------------------------------------------------------------------------]]

if WB_RHT_DEBUG_LOADED then return end
WB_RHT_DEBUG_LOADED = true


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

local ENABLE = true
if not ENABLE then return end

-- ★★ 2026-10-15 修复「清零没作用」：
--   原实现只传一个参数 ⇒ 清零键（Ctrl+Alt+3 / Shift+F9）实际执行的是
--   debugAddKills(0)，而它的签名是 (n, reset)；reset 为 nil 时走的是
--   「+0 击杀」分支 —— 也就是【什么都不做】。这就是清零键失灵的原因。
--   现在改为传两个参数：say(fn, n, reset)。
local function say(fn, a, b)
	if WB_RHT == nil or type(WB_RHT[fn]) ~= "function" then
		print("[WB_RHT_Debug] " .. fn .. " 不可用（WB_RHT.DEBUG_API = false ?）")
		return
	end
	local ok, r = pcall(WB_RHT[fn], a, b)
	print("[WB_RHT_Debug] " .. (ok and tostring(r) or ("ERROR: " .. tostring(r))))
end

local function kills(n) say("debugAddKills", n) end
local function reset()   say("debugAddKills", 0, true) end   -- 第 2 参 true = 走清零分支
local function reroll()  say("debugReroll") end

-- ★ 2026-10-15：负重 / 装备词条诊断
--   ① 力量突破 10 级后的负重修正（10 级基准 + 每级 2 点，取消加成后要能还原）
--   ② 「词条加持只在 主手 / 背挂槽 生效」这条改动的验证：列出当前生效中的武器
--   （原来的移速诊断随移速词条一起删除了）
local function equipDebug()
	print("[WB_RHT_Debug] ---- 负重（力量>10 修正）----")
	if WB_RHT ~= nil and type(WB_RHT.WeightInfo) == "function" then
		WB_RHT.WeightInfo()
	else
		print("[WB_RHT_Debug] WB_RHT.WeightInfo 不可用（WB_RingHiltTier.lua 未加载？）")
	end
	-- ★ 2026-10-16：体格>10 体力回复诊断（用户报「不回复体力」）+ 5 秒逐帧追踪
	print("[WB_RHT_Debug] ---- 体力回复（体格>10 修正）----")
	if WB_RHT ~= nil and type(WB_RHT.FitRecoveryInfo) == "function" then
		WB_RHT.FitRecoveryInfo()
		if type(WB_RHT.FitDiag) == "function" then WB_RHT.FitDiag() end
	else
		print("[WB_RHT_Debug] WB_RHT.FitRecoveryInfo 不可用（WB_RingHiltTier.lua 未加载？）")
	end
	print("[WB_RHT_Debug] ---- 生效中的武器词条（主手 + 背挂）----")
	if WB_StatAffix ~= nil and type(WB_StatAffix.EquipInfo) == "function" then
		WB_StatAffix.EquipInfo()
	else
		print("[WB_RHT_Debug] WB_StatAffix.EquipInfo 不可用（WB_StatAffix 未加载？）")
	end
end

-- ★ 2026-10-15：后摇诊断（攻速词条的第二条落点 = 缩短 meleeDelay）
local function swingRecoveryDebug()
	if WB_StatAffix == nil or type(WB_StatAffix.SwingRecoveryInfo) ~= "function" then
		print("[WB_RHT_Debug] 后摇诊断不可用（WB_StatAffix 未加载？）")
		return
	end
	print("[WB_RHT_Debug] ---- 后摇（meleeDelay）现状 ----")
	WB_StatAffix.SwingRecoveryInfo()
end

-- 修饰键状态（Keyboard.isKeyDown 本体 Lua 自己在用，见 ISSetKeybindDialog.lua）
local function ctrlDown()
	return Keyboard.isKeyDown(Keyboard.KEY_LCONTROL) or Keyboard.isKeyDown(Keyboard.KEY_RCONTROL)
end
local function altDown()
	return Keyboard.isKeyDown(Keyboard.KEY_LMENU) or Keyboard.isKeyDown(Keyboard.KEY_RMENU)
end
local function shiftDown()
	return Keyboard.isKeyDown(Keyboard.KEY_LSHIFT) or Keyboard.isKeyDown(Keyboard.KEY_RSHIFT)
end

-- ★ 用 OnKeyStartPressed：一次按下只触发一次（OnKeyPressed 会连发）
safeEvent("OnKeyStartPressed", function(key)
	if key == nil then return end

	-- 主键位：Ctrl + Alt + 1/2/3/4
	if ctrlDown() and altDown() then
		if key == Keyboard.KEY_1 or key == Keyboard.KEY_NUMPAD1 then
			kills(50)
			return
		elseif key == Keyboard.KEY_2 or key == Keyboard.KEY_NUMPAD2 then
			kills(1000)
			return
		elseif key == Keyboard.KEY_3 or key == Keyboard.KEY_NUMPAD3 then
			reset()
			return
		elseif key == Keyboard.KEY_4 or key == Keyboard.KEY_NUMPAD4 then
			reroll()
			return
		elseif key == Keyboard.KEY_6 or key == Keyboard.KEY_NUMPAD6 then
			equipDebug()
			return
		elseif key == Keyboard.KEY_7 or key == Keyboard.KEY_NUMPAD7 then
			swingRecoveryDebug()
			return
		end
	end

	-- 备用键位：Shift + F7/F8/F9（功能键没被占用的键盘）
	if shiftDown() then
		if key == Keyboard.KEY_F7 then
			kills(50)
			return
		elseif key == Keyboard.KEY_F8 then
			kills(1000)
			return
		elseif key == Keyboard.KEY_F9 then
			reset()
			return
		end
	end
end)

print("[WB_RHT_Debug] quick-test keys ready: Ctrl+Alt+1 = +50, +2 = +1000, +3 = reset, +4 = reroll, "
	.. "+6 = weight/equip/fit-recovery debug (also starts a 5s fit trace), +7 = swing-recovery debug "
	.. "(Shift+F7/F8/F9 = first three)")
