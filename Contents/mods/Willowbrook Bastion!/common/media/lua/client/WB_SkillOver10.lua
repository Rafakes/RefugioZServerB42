if WB_SKILLOVER10_LOADED then return end
WB_SKILLOVER10_LOADED = true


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
-- 技能面板 >10 级显示为「10 格 + +N」（2026-10-17，用户要求）
--
--   原版 ISSkillProgressBar:renderPerkRect（XpSystem/ISUI）的格子循环
--   for i=0,level-1 没有上限，而面板 new 时宽度固定 10 格 ⇒
--   力量/体格被词条顶到 11~13 级时格子溢出面板。
--
--   本 hook：等级 >10 时只画满 10 格（原版满级配色），技能名前画 "+N" 文本。
--   ≤10 级走原版渲染，完全不变。同步作用于角色面板 / 玩家属性 / tooltip
--   里所有 ISSkillProgressBar 实例。
--
--   ★ 依赖原版 local 常量（SKILL_POINT_HGT / SKILL_POINT_SPACING / TAR 颜色）
--     在文件内拿不到 ⇒ 按原版公式自行重算：
--       SKILL_POINT_HGT   = floor((getFontHeight(UIFont.Small) + 6) / 2)
--       SKILL_POINT_SPACING = getCore():getOptionFontSizeReal()
--       满级配色 TAR      = (1, 0.89, 0.38)
--
--   ★ 为什么包成 installHooks + 重试（2026-10-17「检查报错」）──────────
--     实测主菜单点 Mods 触发的那趟 getCore():ResetLua("default","modsChanged")
--     里，本文件被排在原版 ISUI 之前加载 ⇒ ISSkillProgressBar 还不存在
--     （日志原话：`[WB_SK10] ISSkillProgressBar not found -- hook skipped.`）。
--     那时若直接 return，本局剩下的时间里 >10 显示就失效了。
--     现在改成：文件级先装一次，没赶上就挂 OnMainMenuEnter / OnResetLua 重试。
-- ============================================================================

local g_hooked = false

local function installHooks()
	if g_hooked then return true end
	if ISSkillProgressBar == nil or ISSkillProgressBar.renderPerkRect == nil then
		return false
	end

	local SK_HGT = math.floor((getTextManager():getFontHeight(UIFont.Small) + 6) / 2)
	local SK_SPACING = getCore():getOptionFontSizeReal()
	local TAR_R, TAR_G, TAR_B = 1, 0.89, 0.38

	local __origRenderPerkRect = ISSkillProgressBar.renderPerkRect

	function ISSkillProgressBar:renderPerkRect()
		local lvl = nil
		if self.char ~= nil and self.perk ~= nil and self.char.getPerkLevel ~= nil then
			local ok, v = pcall(self.char.getPerkLevel, self.char, self.perk:getType())
			if ok then lvl = v end
		end

		if type(lvl) == "number" and lvl > 10 then
			-- 与原版开头保持字段同步（level 供 tooltip / parent 逻辑引用）
			self.level = lvl
			local x, y = 0, 0
			for _ = 1, 10 do
				self:drawTextureScaled(self.SkillUnitFilled, x, y, SK_HGT, SK_HGT, 1, TAR_R, TAR_G, TAR_B)
				self:drawTextureScaled(self.SkillUnitBorder, x, y, SK_HGT, SK_HGT, 1, TAR_R, TAR_G, TAR_B)
				x = x + SK_HGT + SK_SPACING
			end
			-- 超出部分写成 +N：画在【技能名前面】（名字左侧，2026-10-17 二改「字往前去」）
			--   第一版画在格子左侧 ⇒ 但名字列与格子列之间只有 10px
			--   （ISCharacterInfo: 名字在 left+2*spacing、进度条在 left+3*spacing+txtLen）
			--   ⇒ +N 直接怼在技能名上（截图实测：+1 糊在「力量」右边）。
			--   现在取 self.parent.txtLen（loadPerp 算好的最长技能名宽），
			--   把 +N 挪到名字起点再往左 3px ⇒ 渲染成「+1 力量 ■■■…」。
			--   拿不到 parent.txtLen（其它界面也用这个控件）就退回旧的格子左侧位置。
			-- ★★ 方法名必须是大写 M 的 MeasureStringX（原版 lua 里 745 处全是这个写法，
			--    小写 measureStringX 一处都没有）。写成小写 ⇒ 每帧
			--    "Object tried to call nil in renderPerkRect"（DebugLog 09:37 实测），
			--    而且异常发生在【画完 10 格之后】⇒ 格子正常、+N 永远不出现。
			local label = "+" .. tostring(lvl - 10)
			local tw = 0
			pcall(function() tw = getTextManager():MeasureStringX(UIFont.Small, label) or 0 end)
			if type(tw) ~= "number" then tw = 0 end
			local x = -tw - 3
			local p = self.parent
			if p ~= nil and type(p.txtLen) == "number" then
				x = -(p.txtLen + 10) - tw - 3     -- 名字起点(left+2*spacing) 相对进度条 = -(txtLen+10)
			end
			self:drawText(label, x, 0, TAR_R, TAR_G, TAR_B, 1, UIFont.Small)
			return
		end

		__origRenderPerkRect(self)
	end

	g_hooked = true
	print("[WB_SK10] skill panel >10 display hook installed (10 cells + \"+N\")")
	return true
end

if not installHooks() then
	print("[WB_SK10] ISSkillProgressBar not found -- will retry on main menu / reset")
	safeEvent("OnMainMenuEnter", function() installHooks() end)
	safeEvent("OnResetLua", function() installHooks() end)
end
