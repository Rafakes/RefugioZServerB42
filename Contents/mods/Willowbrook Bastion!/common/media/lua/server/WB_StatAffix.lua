--[[==========================================================================
 柳溪镇 · 百分比词条应用引擎（2026-10-15 新机制，用户定案）

 词条存在武器 modData.WBRHT_AFFIX（"K:N:V,..." / 本命词条 "K:N:V:V2,..."，V = 实际百分比/个数）。
 本模块只处理【百分比词条】（键必须在 WB_RHT.STAT_SIGN 里）；本命特效词条由各自的特效模块
 （Momentum/Stun/Sweep/Shockwave/DoubleStrike/PermanentWeaponEffects/Xiandeng）读 WB_RHT.fxOfWeapon 生效。
 本模块把百分比词条真正落到玩家 / 武器上，按 API 实证选落点：

   ★★ 生效范围（2026-10-15 用户定案「背在背上，或者手持生效。不在背上 手上 不生效」）：
      只有【主手槽】或【背挂槽（热键栏 Back/Bag 附件）】上的武器才生效；
      躺在背包 / 箱子里的武器完全不生效。详见下面「生效范围判定」一节。
      ★ 副手槽不算；后摇只认主手。

   Damage     生效时武器 MaxDamage / MinDamage ×(1+v%)     —— 武器字段快照，离开生效范围还原
   Crit       生效时武器 CriticalChance +v                 —— 同上（引擎读它在结算内，
                                                            生效时改、失效还原与「克己守心」同套路）
   AtkSpeed   生效时武器 BaseSpeed ×(1+v%)                 —— ★ swingTime 在 B42 已失效（全引擎
                                                            零调用），BaseSpeed 是唯一有效的
                                                            武器攻速字段（字节码实证）
              ★★ 2026-10-15 追加：同时把【挥砍后摇】按 v% 缩短
                 （引擎的 meleeDelay 计时器，见下「后摇」一节 —— 玩家按空格
                  「卡后摇取消」压的就是它；只改 BaseSpeed 只能让动画播得快，
                  后摇计时器是另一条独立的锁定，必须一起改才是「真攻速」）
   MoveSpeed  ★★★ 2026-10-15 用户定案【整体移除】，本文件与整个 mod 已无任何移速逻辑。
              原因：找不到可从 Lua 生效的角色级移速入口 —— speedMod / runSpeedModifier /
              Clothing.getRunSpeedModifier 三条路全是死代码；"覆盖 AnimSets 动画节点"那套
              也验证不出效果。与其留一条"有词条没效果"的假货，不如撤掉。
              ⇒ 词条池 / STAT_SIGN / client/WB_MoveSpeed.lua / 两本各 7 个 media/AnimSets
                覆盖文件全部删除（备份 outputs/removed_20261015/）。★ 不要加回来。
   FatigueRes 疲劳增长速度 -v%                           —— CharacterStat.FATIGUE 每帧增量扣回
   EndurRes   耐力消耗 -v%                               —— CharacterStat.ENDURANCE
   PainRes    疼痛增长 -v%                               —— CharacterStat.PAIN
   FearRes    恐慌增长 -v%                               —— CharacterStat.PANIC
   MaxRange   生效时武器 MaxRange ×(1+v%)                —— 武器字段快照（同 Damage 套路）。
               ★★ 2026-10-15 用户定案「删除所有穿甲痕迹 - 用最大攻击范围来替代」：
               原「穿甲」词条（命中后延迟取差补伤）已整体删除，星级固定 1★=+10% / 2★=+20% / 3★=+30%，
               显示为 "+1 (10%) / +2 (20%) / +3 (30%)"。引擎依据：HandWeapon.setMaxRange(F)V
               / getMaxRange()F（字节码实证，public，Lua 可写，与 setMaxDamage 同一套路）。

 快照存武器 modData（跟武器走，读档不丢）；状态基准存模块内（每次会话重新锚定）。
============================================================================]]

if WB_STATAFFIX_LOADED then return end
WB_STATAFFIX_LOADED = true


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

WB_StatAffix = WB_StatAffix or {}

-- 只认真实挥砍：推搡 / 踩踏 / 擒抱的 OnHitZombie 传 Base.BareHands，全部跳过
local function realWeapon(weapon)
	local ok, ft = pcall(function() return weapon and weapon:getFullType() end)
	if not ok or type(ft) ~= "string" then return false end
	if ft == "Base.BareHands" then return false end
	return true
end

--------------------------------------------------------------------------
-- 词条读取：武器 modData -> { Damage=35, AtkSpeed=22, ... }（同名叠加）
--------------------------------------------------------------------------

-- ★ ft = 武器全限定名（如 "Base.Zilongchangqiang"），用于按武器排除词条。
--   ★★ 2026-10-16：该武器档案 banStat 里的键直接不收集 ⇒ 既不显示也不生效
--   （与 WB_RHT.statBanned 同源；老存档里已经抽到的词条也一并失效，
--    不留「看不见却在暗中生效」的隐形词条）。ft 省略时行为与旧版完全一致。
local function statTotals(md, ft)
	local out = {}
	if md == nil or WB_RHT == nil or WB_RHT.parseAffix == nil then return out end
	local list = WB_RHT.parseAffix(md.WBRHT_AFFIX)
	if type(list) ~= "table" then return out end
	local banned = (type(ft) == "string" and type(WB_RHT.statBanned) == "function")
	for i = 1, #list do
		local a = list[i]
		if type(a) == "table" and type(a.k) == "string" and WB_RHT.STAT_SIGN ~= nil
			and WB_RHT.STAT_SIGN[a.k] ~= nil then
			local skip = false
			if banned then
				local ok, b = pcall(WB_RHT.statBanned, ft, a.k)
				skip = ok and b == true
			end
			if not skip then
				local v = tonumber(a.v)
				if type(v) == "number" then out[a.k] = (out[a.k] or 0) + v end
			end
		end
	end
	return out
end

--------------------------------------------------------------------------
-- 武器字段类：Damage / Crit / AtkSpeed（快照-应用-还原，快照存武器 modData）
--------------------------------------------------------------------------

local function applyWeapon(w, tot)
	local md = nil
	pcall(function() md = w:getModData() end)
	if md == nil then return end

	-- 攻速：BaseSpeed 乘算（唯一有效字段）
	local v = tonumber(tot.AtkSpeed) or 0
	if v > 0 then
		if md.WB_ST_BSPD == nil then
			local ok, b = pcall(function() return w:getBaseSpeed() end)
			if ok and type(b) == "number" then md.WB_ST_BSPD = b end
		end
		if md.WB_ST_BSPD ~= nil then
			pcall(function() w:setBaseSpeed(md.WB_ST_BSPD * (1 + v / 100)) end)
		end
	elseif md.WB_ST_BSPD ~= nil then
		pcall(function() w:setBaseSpeed(md.WB_ST_BSPD) end)
		md.WB_ST_BSPD = nil
	end

	-- 伤害：Max / Min 同倍率
	local v2 = tonumber(tot.Damage) or 0
	if v2 > 0 then
		if md.WB_ST_MAXD == nil then
			local ok, b = pcall(function() return w:getMaxDamage() end)
			if ok and type(b) == "number" then md.WB_ST_MAXD = b end
		end
		if md.WB_ST_MIND == nil then
			local ok, b = pcall(function() return w:getMinDamage() end)
			if ok and type(b) == "number" then md.WB_ST_MIND = b end
		end
		local m = 1 + v2 / 100
		if md.WB_ST_MAXD ~= nil then pcall(function() w:setMaxDamage(md.WB_ST_MAXD * m) end) end
		if md.WB_ST_MIND ~= nil then pcall(function() w:setMinDamage(md.WB_ST_MIND * m) end) end
	elseif md.WB_ST_MAXD ~= nil or md.WB_ST_MIND ~= nil then
		if md.WB_ST_MAXD ~= nil then
			pcall(function() w:setMaxDamage(md.WB_ST_MAXD) end)
			md.WB_ST_MAXD = nil
		end
		if md.WB_ST_MIND ~= nil then
			pcall(function() w:setMinDamage(md.WB_ST_MIND) end)
			md.WB_ST_MIND = nil
		end
	end

	-- 暴击：加法
	local v3 = tonumber(tot.Crit) or 0
	if v3 > 0 then
		if md.WB_ST_CRIT == nil then
			local ok, b = pcall(function() return w:getCriticalChance() end)
			if ok and type(b) == "number" then md.WB_ST_CRIT = b end
		end
		if md.WB_ST_CRIT ~= nil then
			pcall(function() w:setCriticalChance(md.WB_ST_CRIT + v3) end)
		end
	elseif md.WB_ST_CRIT ~= nil then
		pcall(function() w:setCriticalChance(md.WB_ST_CRIT) end)
		md.WB_ST_CRIT = nil
	end

	-- 爆伤：倍率加算（+100% ⇒ CriticalDamageMultiplier +1.0）
	local v4 = tonumber(tot.CritDmg) or 0
	if v4 > 0 then
		if md.WB_ST_CDMG == nil then
			local ok, b = pcall(function() return w:getCriticalDamageMultiplier() end)
			if ok and type(b) == "number" then md.WB_ST_CDMG = b end
		end
		if md.WB_ST_CDMG ~= nil then
			pcall(function() w:setCriticalDamageMultiplier(md.WB_ST_CDMG + v4 / 100) end)
		end
	elseif md.WB_ST_CDMG ~= nil then
		pcall(function() w:setCriticalDamageMultiplier(md.WB_ST_CDMG) end)
		md.WB_ST_CDMG = nil
	end

	-- 最大攻击范围：MaxRange 乘算（2026-10-15 替换原穿甲词条）
	local v5 = tonumber(tot.MaxRange) or 0
	if v5 > 0 then
		if md.WB_ST_MAXR == nil then
			local ok, b = pcall(function() return w:getMaxRange() end)
			if ok and type(b) == "number" then md.WB_ST_MAXR = b end
		end
		if md.WB_ST_MAXR ~= nil then
			pcall(function() w:setMaxRange(md.WB_ST_MAXR * (1 + v5 / 100)) end)
		end
	elseif md.WB_ST_MAXR ~= nil then
		pcall(function() w:setMaxRange(md.WB_ST_MAXR) end)
		md.WB_ST_MAXR = nil
	end
end

local function restoreWeapon(w)
	if w == nil then return end
	local md = nil
	pcall(function() md = w:getModData() end)
	if md == nil then return end
	if md.WB_ST_BSPD ~= nil then
		pcall(function() w:setBaseSpeed(md.WB_ST_BSPD) end)
		md.WB_ST_BSPD = nil
	end
	if md.WB_ST_MAXD ~= nil then
		pcall(function() w:setMaxDamage(md.WB_ST_MAXD) end)
		md.WB_ST_MAXD = nil
	end
	if md.WB_ST_MIND ~= nil then
		pcall(function() w:setMinDamage(md.WB_ST_MIND) end)
		md.WB_ST_MIND = nil
	end
	if md.WB_ST_CRIT ~= nil then
		pcall(function() w:setCriticalChance(md.WB_ST_CRIT) end)
		md.WB_ST_CRIT = nil
	end
	if md.WB_ST_CDMG ~= nil then
		pcall(function() w:setCriticalDamageMultiplier(md.WB_ST_CDMG) end)
		md.WB_ST_CDMG = nil
	end
	if md.WB_ST_MAXR ~= nil then
		pcall(function() w:setMaxRange(md.WB_ST_MAXR) end)
		md.WB_ST_MAXR = nil
	end
end

--------------------------------------------------------------------------
-- 生效范围：★★ 主手槽 ∪ 背挂槽（2026-10-15 用户定案）
--
--   需求原话：「把词条加持 改为背在背上，或者手持生效。不在背上 手上 不生效。」
--   ⇒ 只有【拿在手上】或【背在背上】的武器，词条才生效；背包/箱子里的不生效。
--
--   PZ 的「背在背上」= 热键栏附件槽。实证（原版 Lua + 字节码）：
--     · media/lua/client/Hotbar/ISHotbarAttachDefinition.lua：
--         Back            = { type = "Back", name = "Back" }       —— 没背包时
--         BackReplacement = { type = "Bag",  name = "Back" }       —— 背了背包时（界面仍显示 Back）
--     · shared/TimedActions/ISAttachItemHotbar.lua → perform：
--         item:setAttachedSlot(slotIndex) / setAttachedSlotType(slotDef.type) / setAttachedToModel(slot)
--     · zombie/inventory/InventoryItem.save / load 会把 attachedSlot /
--       attachedSlotType / attachedToModel 一起持久化（字节码 pc853-923 实证）
--       ⇒ 存档读回来仍然认得出「背挂中」，不需要我们自己存任何东西。
--
--   判定 = 主手槽，或（attachedSlotType ∈ {Back, Bag} 且 attachedSlot ~= -1）。
--   ★ 副手槽**不算**：用户明确选了「只认主手 + 背挂槽」。
--   ★ 后摇（meleeDelay）仍然只认主手 —— 后摇是"当前这把武器"挥砍后的锁定。
--
--   ★★★ 移速（MoveSpeed）已于 2026-10-15 整体移除：
--   查遍字节码找不到可从 Lua 生效的角色级移速入口（speedMod / runSpeedModifier /
--   Clothing.getRunSpeedModifier 全是死代码），"覆盖 AnimSets 动画节点"那套也验证不出效果。
--   与其留一条"有词条没效果"的假货，不如撤掉 —— 词条池、STAT_SIGN、client/WB_MoveSpeed.lua
--   与两本各 7 个 media/AnimSets 覆盖文件全部删除（备份在 outputs/removed_20261015/）。
--   ⇒ 本文件【不再有任何移速逻辑】，也不要再加回来。

--------------------------------------------------------------------------
-- ★★ 生效范围判定：主手 / 背挂
--
--   实现【只有一份】，放在 shared/WB_RingHiltTier_Def.lua：
--     WB_RHT.isBackAttached(w)        —— 是不是挂在热键栏 Back/Bag 槽上
--     WB_RHT.itemKeyOf(w)             —— 去重键（用 getID()，Java 对象当 Lua 表键不可靠）
--     WB_RHT.equippedWeapons(player)  —— 当前生效中的武器（背挂优先单选，至多 1 把；10-16 定案）
--   这里只做别名引用 —— ★ 两处（本文件 / WB_RingHiltTier.lua 的技能加成）
--   必须用同一套判据，否则会出现「技能加了但百分比词条没加」这种自相矛盾的现象。
--------------------------------------------------------------------------

local equippedWeapons = (WB_RHT and WB_RHT.equippedWeapons) or function() return {} end
local keyOf           = (WB_RHT and WB_RHT.itemKeyOf)      or function() return "-" end

-- 玩家状态类词条（多把武器同时生效时【累加】）
local CS_KEY_SET = { FatigueRes = true, EndurRes = true, PainRes = true, FearRes = true }

-- 诊断（游戏里 Ctrl+Alt+6 或控制台 WB_StatAffix.EquipInfo()）：
--   列出当前生效中的武器（主手 + 背挂）与各自的百分比词条累计
function WB_StatAffix.EquipInfo()
	local p = nil
	pcall(function() p = getSpecificPlayer(0) end)
	if p == nil then
		print("[WB_EQ] 拿不到本地玩家（联机 server 侧属正常；本功能面向单机 / 主机玩家）")
		return
	end
	local hand = nil
	pcall(function() hand = p:getPrimaryHandItem() end)
	local hk = keyOf(hand)

	local list = equippedWeapons(p)
	print(string.format("[WB_EQ] 生效中的武器 %d 把（背挂优先、单选生效；背包/箱子/副手不算）", #list))
	for i = 1, #list do
		local w = list[i]
		local ft, slot = "?", "?"
		pcall(function() ft = w:getFullType() end)
		if keyOf(w) == hk then
			slot = "主手"
		else
			local t, s = nil, nil
			pcall(function() t = w:getAttachedSlotType() end)
			pcall(function() s = w:getAttachedSlot() end)
			slot = "背挂(" .. tostring(t) .. "#" .. tostring(s) .. ")"
		end
		local md = nil
		pcall(function() md = w:getModData() end)
		local t = statTotals(md, ft)
		local parts = {}
		for k, v in pairs(t) do
			if (tonumber(v) or 0) > 0 then parts[#parts + 1] = tostring(k) .. "+" .. tostring(v) end
		end
		table.sort(parts)
		print(string.format("[WB_EQ]   [%s] %s  词条: %s", slot, tostring(ft),
			(#parts > 0) and table.concat(parts, " · ") or "(无百分比词条)"))
	end
end
--------------------------------------------------------------------------
--------------------------------------------------------------------------
-- ★★ 后摇（meleeDelay）—— 「攻速」词条的第二条落点（2026-10-15 定案）
--
-- 为什么需要第二条落点（字节码实证）：
--   · BaseSpeed 只决定【近战动画的播放速度】：
--       IsoPlayer.pressedAttack → setCombatSpeed(calculateCombatSpeed())
--       → 动画变量 CombatSpeed → 近战节点 <m_SpeedScale>CombatSpeed</m_SpeedScale>
--       → AnimationTrack.setSpeedDelta ⇒ 整段挥砍动画变快。
--   · 但挥砍结束还有一条【独立】的锁定计时器 meleeDelay：
--       近战动画节点在 <m_Time>End</m_Time> 触发动画事件 SetMeleeDelay
--       （1H/2H/重武器命中节点 = 12，长矛 = 8，Miss 节点没有该事件）
--       → SwipeStatePlayer.OnAnimEvent_SetMeleeDelay → IsoGameCharacter.setMeleeDelay(12)
--       每帧 IsoGameCharacter.updateInternal 里 meleeDelay -= RecoilDelayDecrease(0.625) × getMultiplier()
--       （pz_fieldflags: RecoilDelayDecrease 就是 ldc 0x3F200000 = 0.625f）
--     IsoPlayer.updateInternal2 里两条攻击入口都带 `getMeleeDelay() <= 0` 闸门
--     （空格/近战键分支 pc2288、瞄准分支 pc2530）⇒ meleeDelay > 0 期间引擎拒收下一次挥砍。
--     ★ 玩家熟知的「按空格卡后摇取消 / 刷平A」压的就是它：
--       空格分支第一件事就是 setMeleeDelay(min(getMeleeDelay(), 2f))（pc2300-2309），
--       把 12 直接砍成 2 ⇒ 后摇缩短 ≈ 83%（这就是那个技巧的字节码真身）。
--
-- 我们的做法：把【引擎本次新写入的那一段增量】按词条百分比缩短。
--   meleeDelay_new = meleeDelay_prev + (raw − meleeDelay_prev) × (1 − v%)
--   · 只在「本帧值比上帧大」时动手（即引擎刚写完 12 那一刻），不会连乘、不会改到衰减过程
--   · 不挥砍时不碰它；词条消失（换武器）后立刻停止修正
--------------------------------------------------------------------------

local lastMeleeDelay = {}   -- [playerNum] = 上一 tick 修正后的值

local function applySwingRecovery(p, v)
	local ok, cur = pcall(function() return p:getMeleeDelay() end)
	if not ok or type(cur) ~= "number" then return end
	local num = 0
	pcall(function() num = p:getPlayerNum() end)
	if type(num) ~= "number" then num = 0 end
	local prev = lastMeleeDelay[num]
	if v > 0 and type(prev) == "number" and cur > prev + 0.001 then
		local target = prev + (cur - prev) * (1 - v / 100)
		if target < 0 then target = 0 end
		pcall(function() p:setMeleeDelay(target) end)
		if DEBUG then
			print(string.format("[WB_ATK] meleeDelay %.2f -> %.2f (raw %.2f, +%d%%)",
				prev, target, cur, v))
		end
		cur = target
	end
	lastMeleeDelay[num] = cur
end

-- 对所有本地玩家（分屏 0..3）都做一次；每个人手里可能是不同的武器 ⇒ 各自读一次词条
-- ★ 2026-10-17 性能：本函数每 tick 跑，去 pcall —— 所用方法（getSpecificPlayer/
--   isDead/getPrimaryHandItem/getModData/getFullType/getPlayerNum/getMeleeDelay/
--   setMeleeDelay）全部为已验证存在的公开调用，不会抛 Java 异常。
--   （pcall 闭包每帧创建 30+ 个是 profiler 实测的性能大户。）
local function swingRecoveryAll()
	for i = 0, 3 do
		local p = getSpecificPlayer(i)
		if p ~= nil and not p:isDead() then
			local v = 0
			local w = p:getPrimaryHandItem()
			if w ~= nil then
				local md = w:getModData()
				local ft = w:getFullType()
				v = tonumber(statTotals(md, ft).AtkSpeed) or 0
			end
			applySwingRecovery(p, v)
		end
	end
end

-- 诊断（游戏里 Ctrl+Alt+7 或控制台 WB_StatAffix.SwingRecoveryInfo()）：
--   打印每个本地玩家「手持武器的攻速词条%」与「当前 meleeDelay」，
--   并给出该词条把 12 压到了多少，用来验证「后摇真的缩短了」。
function WB_StatAffix.SwingRecoveryInfo()
	local any = false
	for i = 0, 3 do
		local p = nil
		pcall(function() p = getSpecificPlayer(i) end)
		if p ~= nil then
			any = true
			local v, d, nm = 0, -1, "-"
			local w = nil
			pcall(function() w = p:getPrimaryHandItem() end)
			if w ~= nil then
				local md, ft = nil, nil
				pcall(function() md = w:getModData() end)
				pcall(function() ft = w:getFullType() end)
				pcall(function() v = tonumber(statTotals(md, ft).AtkSpeed) or 0 end)
				pcall(function() nm = w:getFullType() end)
			end
			pcall(function() d = p:getMeleeDelay() end)
			print(string.format("[WB_ATK] player%d %s AtkSpeed=+%d%%  meleeDelay=%.2f (引擎原值12 -> %.2f)",
				i, tostring(nm), v, tonumber(d) or -1, 12 * (1 - v / 100)))
		end
	end
	if not any then
		print("[WB_ATK] 拿不到本地玩家（联机 server 侧属正常；本功能面向单机 / 主机玩家）")
	end
	return any
end

--------------------------------------------------------------------------
-- 状态类：FatigueRes / EndurRes / PainRes / FearRes（每 tick 增量扣回）
--   增长类（FATIGUE/PAIN/PANIC）：把本帧的增量按 v% 撤销
--   消耗类（ENDURANCE）：把本帧的消耗按 v% 补回
--   prev 记录【修正后的值】⇒ 下一帧的 delta 只含引擎增量，不会把我们的修正算两次
--------------------------------------------------------------------------

local CS_KEYS = {
	{ key = "FatigueRes", stat = "FATIGUE",   grow = true  },
	{ key = "EndurRes",   stat = "ENDURANCE", grow = false },
	{ key = "PainRes",    stat = "PAIN",      grow = true  },
	{ key = "FearRes",    stat = "PANIC",     grow = true  },
}
local statPrev = nil

local function applyStats(p, tot)
	local ok, stats = pcall(function() return p:getStats() end)
	if not ok or stats == nil then return end
	local prev = statPrev or {}
	local new = {}
	for i = 1, #CS_KEYS do
		local e = CS_KEYS[i]
		local v = tonumber(tot[e.key]) or 0
		local cs = nil
		if CharacterStat ~= nil then cs = CharacterStat[e.stat] end
		if cs ~= nil then
			local cur = nil
			pcall(function() cur = stats:get(cs) end)
			if type(cur) == "number" then
				local adjusted = cur
				local pv = tonumber(prev[e.stat])
				if v > 0 and type(pv) == "number" then
					local d = cur - pv
					if e.grow and d > 0 then
						adjusted = cur - d * (v / 100)          -- 增长的 v% 撤销
						pcall(function() stats:set(cs, adjusted) end)
					elseif (not e.grow) and d < 0 then
						adjusted = cur - d * (v / 100)          -- d<0 ⇒ 补回消耗的 v%
						pcall(function() stats:set(cs, adjusted) end)
					end
				end
				-- prev 只在词条生效时记录；词条消失时记 nil，重新锚定
				new[e.stat] = (v > 0) and adjusted or nil
			end
		end
	end
	statPrev = new
end

--------------------------------------------------------------------------
-- 主循环（每 tick）
--
-- ★★ 2026-10-15 改：从「只认主手那一把」改成「主手 ∪ 背挂」多把并行。
--   · 武器字段类词条（伤害/暴击/爆伤/攻速）对每把生效中的武器各自快照 + 施加，
--     离开生效范围（抽下背挂 / 换武器 / 收进背包）时逐把还原；
--   · 玩家状态类词条（亢奋/耐力/苦痛/勇气）在多把武器之间【累加】；
--   · 后摇缩短只认主手（见 swingRecoveryAll）。
--------------------------------------------------------------------------

local appliedWeapons = {}   -- 上一 tick 已快照并施加过字段词条的武器
local lastSig = nil         -- 生效武器集合的签名（变了就重新锚定状态基准）
local fieldAcc = 0          -- 字段写入节流（稳定期每 3 tick，签名一变立即写，2026-10-17）
local tickAcc = 0           -- ★ 第十轮u：tick() 自身节流（3 tick ≈ 50ms 一次）
local TICK_EVERY = 3

local function tick()
	local p = getSpecificPlayer(0)
	if p == nil or p:isDead() then
		for i = 1, #appliedWeapons do restoreWeapon(appliedWeapons[i]) end
		appliedWeapons = {}
		lastSig = nil
		statPrev = nil
		return
	end

	local list = equippedWeapons(p)

	-- ① 归还「已经不在生效范围」的武器字段快照
	local live, sigParts = {}, {}
	for i = 1, #list do
		local k = keyOf(list[i])
		live[k] = true
		sigParts[#sigParts + 1] = k
	end
	local keep = {}
	for i = 1, #appliedWeapons do
		local w = appliedWeapons[i]
		if live[keyOf(w)] then
			keep[#keep + 1] = w
		else
			restoreWeapon(w)
		end
	end
	appliedWeapons = keep

	-- 生效集合变了 ⇒ 状态基准重新锚定（否则增量扣回会算错）
	local sig = table.concat(sigParts, ",")
	local sigChanged = (sig ~= lastSig)
	if sigChanged then
		lastSig = sig
		statPrev = nil
	end

	-- ② 逐把施加武器字段词条，并把状态类词条累加
	-- ★ 2026-10-17 性能：字段写入（applyWeapon）改为节流 ——
	--   稳定期每 3 tick 一次；但生效集合一变（sigChanged）立即写，
	--   保证捡起/换武器当帧生效。它是幂等写（用快照基准算绝对值，
	--   不会复利）；每帧重复 set 5 个字段纯属浪费（profiler pcall
	--   6.4% 的大头之二）。还原检查（①）与状态类扣回（applyStats）保持每 tick。
	local tracked = {}
	for i = 1, #keep do tracked[keyOf(keep[i])] = true end

	fieldAcc = fieldAcc + 1
	local doApply = (fieldAcc >= 3) or sigChanged
	if doApply then fieldAcc = 0 end

	local tot = {}
	local has = false
	for i = 1, #list do
		local w = list[i]
		local md = w:getModData()
		local ft = w:getFullType()
		local t = statTotals(md, ft)

		if doApply then applyWeapon(w, t) end
		if not tracked[keyOf(w)] then
			appliedWeapons[#appliedWeapons + 1] = w
			tracked[keyOf(w)] = true
		end

		for key, v in pairs(t) do
			if CS_KEY_SET[key] == true then
				local n = tonumber(v) or 0
				if n > 0 then
					tot[key] = (tot[key] or 0) + n
					has = true
				end
			end
		end
	end

	applyStats(p, has and tot or {})
end

safeEvent("OnTick", function()
	-- ★★ 2026-10-17 第十轮u：tick() 不再每帧跑。
	--   它是 equippedWeapons（背包扫描）的调用方之一，而原版没有「背挂变化」
	--   事件 ⇒ 以前只能每帧扫。现在扫描改成了「事件驱动 + 200ms 缓存」
	--   （见 shared/WB_RingHiltTier_Def.lua 的 eqInvalidate 段），tick 本身再降频到 3 tick：
	--     · 换武器 / 改背包 ⇒ 事件把缓存打掉 ⇒ 下一个 tick 立刻重算（≤50ms，无感）；
	--     · 没变化 ⇒ 只做纯算术（读 modData 算合计），背包扫描走缓存，几乎零成本；
	--     · tick 也负责「离开生效范围就还原字段」⇒ 不能彻底停，3 tick 是安全下限
	--       （还原是幂等的，晚 50ms 也不会出错，只是那 50ms 里旧词条仍在）。
	tickAcc = tickAcc + 1
	if tickAcc >= TICK_EVERY then
		tickAcc = 0
		tick()
	end
	-- ★ 后摇缩短：必须每 tick 都跑（引擎会在动画 End 事件里把 meleeDelay 重新写成 12，
	--   我们要在它写完之后的那一帧把增量按词条 % 压回去）
	swingRecoveryAll()
end)

print("[WB_StatAffix] loaded (percent affix engine)")
