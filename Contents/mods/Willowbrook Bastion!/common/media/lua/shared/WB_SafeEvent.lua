-- ===========================================================================
-- WB_SafeEvent —— 统一的「事件回调安全注册器」（第十轮x+）
--
-- 为什么要有这个文件：
--   我们被玩家报过四次崩溃，症状各不相同，但**结构完全一样**：
--
--       Events.SomeEvent.Add(function(player, weapon)
--           if not player or not player:isLocalPlayer() then return end
--           ...
--           weapon:getFullType()        <-- 裸调
--       end)
--
--   引擎/第三方 mod 在这类事件里传进来的对象，**不保证是它声明那个类**：
--     · Stay With Me 换装逐件 restore → OnEquipPrimary 的 player 不是 IsoPlayer
--     · 抱动物 / 手上戴表（没有 getSwingSound）→ OnWeaponSwing 的 weapon 不是武器
--     · 某些 mod 补发事件 → 直接传 nil / 普通 table
--   一旦方法不存在，Kahlua 抛 "Tried to call nil"，而且**会顺着引擎的事件
--   派发冒进 Java 栈**，玩家看到的是一条和 mod 毫无关系、
--   例如 `at zombie.characters.IsoPlayer.updateInternal2(IsoPlayer.java:2325)` 的报错。
--
--   过去的做法是"哪崩补哪"，于是永远在追。这里的做法是：
--   **把所有事件回调收进一个统一入口，在入口处就兜住所有异常**。
--   业务代码可以照旧裸调，异常只会被记一条日志，绝不会再冒进 Java。
--
-- 用法：
--   WB.safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
--       ...   -- 随便写，抛了也不会崩游戏
--   end)
--
--   想给某个回调开日志：
--   WB.safeEvent("OnWeaponSwing", fn, "WB_GunVolume")
--
-- ★ 注意：它不能替代"先验型"。验型是为了**不白跑**（省性能、避免误伤），
--   pcall 是为了**不崩**。两者都要有。这个文件只保证后者。
-- ===========================================================================
if WB_SafeEvent_LOADED then return end
WB_SafeEvent_LOADED = true

WB = WB or {}

-- 每个事件被兜住的次数（自检 / 线上排查用；不刷屏，只 +1）
WB.eventErrors = WB.eventErrors or {}

local MAX_REPORT = 3          -- 同一条回调最多打几条日志，之后只计数

-- 给一条回调套上"异常不上抛"的外壳
--   name = 事件名（用于日志）；tag = 模块名（可选）
local function wrap(name, fn, tag)
	if type(fn) ~= "function" then return fn end
	local reported = 0
	local key = (tag or "?") .. "@" .. name
	return function(...)
		-- ★ 不用 pcall(fn, ...)：Kahlua 的 pcall 支持多参，
		--   但为了兼容某些老版本 Lua 实现，用闭包形式更稳。
		local ok, err = pcall(function(...)
			return fn(...)
		end, ...)
		if not ok then
			WB.eventErrors[key] = (WB.eventErrors[key] or 0) + 1
			if reported < MAX_REPORT then
				reported = reported + 1
				-- 只打第一条消息，避免整段栈刷满 console
				local msg = tostring(err)
				if #msg > 240 then msg = msg:sub(1, 240) .. "..." end
				print("[WB_SafeEvent] " .. name .. " callback error"
					.. (tag and (" (" .. tag .. ")") or "")
					.. ": " .. msg)
				if reported == MAX_REPORT then
					print("[WB_SafeEvent] " .. key
						.. " —— 后续同类异常不再打印，仅计数（可用 WB.eventErrors 查）")
				end
			end
		end
	end
end

--- 注册一个「坏入参也不会崩」的事件回调。
--- 事件不存在时安静跳过（原版/B42 版本差异），不报错。
function WB.safeEvent(name, fn, tag)
	if type(name) ~= "string" or type(fn) ~= "function" then return nil end
	local ev = nil
	pcall(function() ev = Events[name] end)
	if ev == nil then return nil end
	local w = wrap(name, fn, tag)
	local ok = false
	pcall(function()
		if ev.Add ~= nil then
			ev.Add(w)
			ok = true
		end
	end)
	if not ok then
		pcall(function()
			if ev.AddListener ~= nil then ev.AddListener(w) ok = true end
		end)
	end
	return ok and w or nil
end

--- 把一段代码整体保护起来（用于 OnTick / OnPlayerUpdate 这类高频回调）
--- 与 safeEvent 相同，只是语义更明确。
function WB.safeRun(tag, fn)
	if type(fn) ~= "function" then return function() end end
	return wrap(tag or "safeRun", fn, nil)
end

--- 自检：当前兜住了多少异常
function WB.safeEventReport()
	local out = {}
	for k, v in pairs(WB.eventErrors) do
		out[#out + 1] = k .. "=" .. tostring(v)
	end
	table.sort(out)
	return #out == 0 and "(none)" or table.concat(out, " ")
end
