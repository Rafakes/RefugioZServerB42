if WB_MODEXCLUSIVE_LOADED then return end
WB_MODEXCLUSIVE_LOADED = true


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
-- 模组列表互斥 = 勾选时自动取消对方（2026-10-17，用户要求「点一个其他俩自动x」）
--
--   原版行为：mod.info 的 incompatible= 会把目标标成 isIncompatible，
--   勾选时直接【拒绝】（ModSelectorModel.forceActivateMods 的
--   `not self.mods[modId].isIncompatible` 拦截）——点不动，对方也不会被取消。
--
--   本 hook：activate=true 时，先把互斥列表里【已启用】的 mod 逐个自动取消
--   （走原函数，含其 require 级联与 refreshMods），刷新 isIncompatible 后
--   再启用自己。角色主菜单 ModSelector 与暂停菜单共用同一 Model ⇒ 两处生效。
--
--   ★ 为什么包成 installHooks + 重试（2026-10-17「检查报错」）──────────
--     实测主菜单点 Mods 触发的那趟 getCore():ResetLua("default","modsChanged")
--     里，本文件被排在原版 OptionScreens 之前加载 ⇒ ModSelector 还不存在
--     （日志原话：`[WB_ModX] ModSelector.Model not found -- hook skipped.`）。
--     那时若直接 return，本局剩下的时间里互斥就彻底失效了。
--     现在改成：文件级先装一次，没赶上就挂 OnMainMenuEnter / OnResetLua 重试。
-- ============================================================================

local g_hooked = false

local function installHooks()
	if g_hooked then return true end
	if ModSelector == nil or ModSelector.Model == nil
		or ModSelector.Model.forceActivateMods == nil then
		return false
	end

	local __origForceActivateMods = ModSelector.Model.forceActivateMods

	function ModSelector.Model:forceActivateMods(modInfo, activate)
		if activate and modInfo ~= nil then
			local modId = modInfo:getId()
			local data = (self.mods ~= nil) and self.mods[modId] or nil
			local inc = (data ~= nil) and data.incompatibleWith or nil
			if inc ~= nil then
				local deactivated = false
				for id, _ in pairs(inc) do
					local other = self.mods[id]
					if other ~= nil and other.isActive and other.modInfo ~= nil then
						__origForceActivateMods(self, other.modInfo, false)
						deactivated = true
					end
				end
				if deactivated and self.refreshMods ~= nil then
					-- 取消分支内部已 refresh 过一次；再刷确保本 mod 的 isIncompatible 归零
					self:refreshMods()
				end
			end
		end
		return __origForceActivateMods(self, modInfo, activate)
	end

	g_hooked = true
	print("[WB_ModX] mod selector exclusive auto-deactivate hook installed")
	return true
end

if not installHooks() then
	print("[WB_ModX] ModSelector.Model not found -- will retry on main menu / reset")
	safeEvent("OnMainMenuEnter", function() installHooks() end)
	safeEvent("OnResetLua", function() installHooks() end)
end
