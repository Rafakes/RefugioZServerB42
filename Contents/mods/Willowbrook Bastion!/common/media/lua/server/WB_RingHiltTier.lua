--[[--------------------------------------------------------------------------
  柳溪镇 Willowbrook Bastion!  —— 武器「品阶 / 词条 / 等级加成」服务端实现
  常量与文案在 shared/WB_RingHiltTier_Def.lua，这里只管状态与事件。

  ★ 2026-10-14：本模块管的武器 = 汉环首刀 + 4 把地图刷新武器
    （重铸的灰烬使者 / 秦皇剑 / 少女之枪 / 环氧玻璃引拔棒，见 DEF.PROFILES）。
    5 把共用同一套计数 / 进阶 / 词条 / 等级加成机制，区别只在：
      · 环首刀       ：TIERS[i].roll 决定哪几阶抽词条（★ 精良起每档都抽），有先登倍率；
                       只在【第一次进阶=精良】固定给 1 条先登（rollOneForTier(…, true)）
      · 4 把地图武器 ：DEF.PROFILES[ft] 决定原生特效行解锁节奏 + rollFrom（史诗起抽词条）
    凡是原来写死 FULLTYPE 的地方，现在都改走 tracked(ft)。

  职责
    ① 击杀计数（每把武器一份，存 item modData）
    ② 进阶：到 50/150/350/1350/4350 → 恢复成新武器 + 抽词条 + 名字换品阶
    ③ 档内一次自动修复（耐久掉到 1 时回满，升级后重新发放）
    ④ 手持时把词条对应的技能等级【临时】顶上去（见下）

  为什么能突破 10、又不会把角色练废
    引擎只有一格等级：`IsoGameCharacter$PerkInfo.level`（getPerkLevel 直读）。
    战斗公式（HandWeapon.getDamageMod/getSpeedMod/getToHitMod、CombatManager
    .calculateHitChanceData 等）全读它，且【不像 LevelPerk 那样在 10 截断】。
    ⇒ 手持时把它临时设成 base+N，引擎就当真；离手立刻写回 base。
    ★ 但等级同时是"训练进度指针"：被顶高以后，升级判定
      `xp >= perk:getTotalXpForLevel(等级+1)` 会跟着变高，等于把练级拖慢
      （就是玩家吐槽的"不能升了"）。所以这里**自己接管升级判定**：
      每次 AddXP 用真实 XP 针对【真实基线 base】重算等级（上限 10），
      再写回 base+N。练级速度保持原样，只有武器加成能突破 10。
    ★ 存档安全：真实基线存在 player modData（WBRHT_ACTIVE，扁平字符串），
      任何时候重新进游戏都会先按它还原，绝不会把被顶高的等级写死进存档。
--------------------------------------------------------------------------]]

if WB_RHT_SRV_LOADED then return end
WB_RHT_SRV_LOADED = true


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

local DEF = WB_RHT
if DEF == nil then
	print("[WB_RHT] ERROR: shared definition missing, server module skipped")
	return
end

local FULLTYPE      = DEF.FULLTYPE
local CREDIT_WINDOW = 2500     -- 命中后多久内死亡算这把刀的击杀
local SWEEP_TICKS   = 30       -- 背包扫描间隔（tick）
local DEBUG         = false

-- 本模块管的武器 = 汉环首刀 + DEF.PROFILES 里的 4 把地图武器
local function tracked(ft)
	if type(ft) ~= "string" then return false end
	if ft == FULLTYPE then return true end
	return DEF.PROFILES ~= nil and DEF.PROFILES[ft] ~= nil
end

local UID2ITEM = {}
local uidSeq = 0

--------------------------------------------------------------------------
-- 小工具
--------------------------------------------------------------------------

local function effectsOn()
	local so = getSandboxOptions()
	local opt = so and so:getOptionByName("WillowbrookEffects.EnableEffects")
	if opt then return opt:getValue() end
	return false
end

local function mdOf(obj)
	if obj == nil then return nil end
	local ok, md = pcall(function() return obj:getModData() end)
	if ok and md ~= nil then return md end
	return nil
end

local function fullTypeOf(w)
	if w == nil then return nil end
	local ok, ft = pcall(function() return w:getFullType() end)
	if ok and type(ft) == "string" then return ft end
	return nil
end

-- 扁平 map 编解码：{k=v} <-> "k=v,k=v"（modData 里存字符串最稳）
local function encMap(t)
	local s = ""
	if type(t) ~= "table" then return s end
	for k, v in pairs(t) do
		if type(k) == "string" and type(v) == "number" then
			if s ~= "" then s = s .. "," end
			s = s .. k .. "=" .. tostring(math.floor(v))
		end
	end
	return s
end

local function decMap(s)
	local out = {}
	if type(s) ~= "string" or s == "" then return out end
	local a = 1
	while true do
		local b = s:find(",", a, true)
		local seg = b and s:sub(a, b - 1) or s:sub(a)
		local eq = seg:find("=", 1, true)
		if eq then
			local k = seg:sub(1, eq - 1)
			local v = tonumber(seg:sub(eq + 1))
			if k ~= "" and type(v) == "number" then out[k] = math.floor(v) end
		end
		if not b then break end
		a = b + 1
	end
	return out
end

local function getPerkObj(key)
	if type(key) ~= "string" then return nil end
	local ok, p = pcall(function() return Perks[key] end)
	if ok and p ~= nil then return p end
	return nil
end

-- perk 对象 -> 我们自己用的键名
-- （通用 6 项 + 环首刀的长刀 + 4 把地图武器的专属技能：长刀/长矛/长棍）
local KEYS = {}
do
	local seen = {}
	local function add(k)
		if type(k) == "string" and k ~= "" and not seen[k] then
			seen[k] = true
			KEYS[#KEYS + 1] = k
		end
	end
	for i = 1, #DEF.ATTR_PERKS do add(DEF.ATTR_PERKS[i]) end
	add(DEF.WEAPON_PERK)
	local P = DEF.PROFILES or {}
	for _, p in pairs(P) do
		if type(p) == "table" then add(p.perk) end
	end
end

local function perkKeyOf(perk)
	if perk == nil then return nil end
	for i = 1, #KEYS do
		local p = getPerkObj(KEYS[i])
		if p ~= nil and p == perk then return KEYS[i] end
	end
	return nil
end

local function halo(p, r, g, b, txt)
	if txt == nil or txt == "" then return end
	pcall(function() p:setHaloNote(txt, r or 255, g or 255, b or 255, 120) end)
end

--------------------------------------------------------------------------
-- 物品状态
--------------------------------------------------------------------------

local function ensureUid(w, md)
	if md == nil then md = mdOf(w) end
	if md == nil then return nil end
	local uid = md.WBRHT_UID
	if type(uid) ~= "string" or uid == "" then
		uidSeq = uidSeq + 1
		uid = string.format("rht%d_%d", getTimestampMs(), uidSeq)
		md.WBRHT_UID = uid
	end
	UID2ITEM[uid] = w
	return uid
end

local function killsOf(md)
	if md == nil then return 0 end
	local k = tonumber(md.WBRHT_KILLS)
	if type(k) ~= "number" or k < 0 then k = 0 end
	return math.floor(k)
end

local function affixListOf(md)
	if md == nil then return {} end
	local out = {}
	local s = md.WBRHT_AFFIX
	if type(s) ~= "string" or s == "" then return out end
	local a = 1
	while true do
		local b = s:find(",", a, true)
		local seg = b and s:sub(a, b - 1) or s:sub(a)
		local col = seg:find(":", 1, true)
		if col then
			local k = seg:sub(1, col - 1)
			local rest = seg:sub(col + 1)
			-- ★ 2026-10-15 百分比词条："Damage:2:35"（第三段 = 实际数值 v）
			-- ★★ 2026-10-15 本命词条："Resonance:2:7:31"
			--    （第三段 = 主值 v，第四段 = 副值 v2：气势耐力 / 同心爆伤 / 横扫目标数）
			local col2 = rest:find(":", 1, true)
			local nS, vS, v2S = rest, nil, nil
			if col2 then
				nS = rest:sub(1, col2 - 1)
				local tail = rest:sub(col2 + 1)
				local col3 = tail:find(":", 1, true)
				if col3 then
					vS = tail:sub(1, col3 - 1)
					v2S = tail:sub(col3 + 1)
				else
					vS = tail
				end
			end
			local n = tonumber(nS)
			if k ~= "" and type(n) == "number" then
				local item = { k = k, n = math.floor(n) }
				local v = vS and tonumber(vS) or nil
				if type(v) == "number" then item.v = math.floor(v) end
				local v2 = v2S and tonumber(v2S) or nil
				if type(v2) == "number" then item.v2 = math.floor(v2) end
				out[#out + 1] = item
			end
		end
		if not b then break end
		a = b + 1
	end
	return out
end

local function addAffix(md, a)
	if md == nil or type(a) ~= "table" then return end
	local cur = md.WBRHT_AFFIX
	if type(cur) ~= "string" then cur = "" end
	local seg = tostring(a.k) .. ":" .. tostring(math.floor(a.n))
	-- ★ 百分比词条带第三段（实际数值 v）
	local v = tonumber(a.v)
	if type(v) == "number" then seg = seg .. ":" .. tostring(math.floor(v)) end
	-- ★★ 本命词条再带第四段（副值 v2：气势耐力 / 同心爆伤 / 横扫目标数）
	local v2 = tonumber(a.v2)
	if type(v2) == "number" then seg = seg .. ":" .. tostring(math.floor(v2)) end
	if cur == "" then cur = seg else cur = cur .. "," .. seg end
	md.WBRHT_AFFIX = cur
end

local function tierOfMd(md)
	local t = tonumber(md and md.WBRHT_TIER)
	if type(t) ~= "number" then return 0 end
	t = math.floor(t)
	if t < 0 then t = 0 end
	if t > DEF.MAX_TIER then t = DEF.MAX_TIER end
	return t
end

--------------------------------------------------------------------------
-- 名字同步：只写本体名（品阶不进名字，靠名字颜色 / tooltip 表达）
--   ★ 2026-10-17 用户定案：特效总开关关闭时【不再加「已关闭·」前缀】——
--     关掉就当普通武器看，名字 / 颜色 / 提示全部回朴素。
--     （旧存档名字里已被写入的「已关闭·」由 cleanName 剥掉 + 这里 want≠cur 改回。）
--------------------------------------------------------------------------

local function syncName(w, md)
	if md == nil then return end
	local ok, cur = pcall(function() return w:getDisplayName() end)
	if not ok or type(cur) ~= "string" then return end
	-- ★ 本体名取自【物品脚本】（DEF.baseNameOf 内部优先 canonicalName）：
	--   名字字段被反复 setName 之后会残留看不见的垃圾字符（存档实测 customName
	--   尾部粘了 \x08 / U+FFFD / "o" / \t），靠"剥后缀"治不干净，用脚本名当基准
	--   才能一次写回干净的名字。拿不到脚本名时才回落到"剥后缀"。
	local base = DEF.baseNameOf(w)
	if type(base) ~= "string" or base == "" then return end
	local t = tierOfMd(md)
	local want = DEF.displayName(base, t)
	if want ~= cur then pcall(function() w:setName(want) end) end
end

--------------------------------------------------------------------------
-- 恢复成新武器
--------------------------------------------------------------------------

local function restoreNew(w, md)
	pcall(function() w:setCondition(w:getConditionMax()) end)
	pcall(function() w:setBloodLevel(0) end)
	-- 注意：B42 的 InventoryItem **没有** setDirtLevel / setDirtiness，
	-- 只有 setDirt(BloodBodyPartType, float)（那是衣服用的）。别乱调，会抛 nil 报错。
	pcall(function()
		if w.hasSharpness and w:hasSharpness() then w:setSharpness(1.0) end
	end)
	syncName(w, md)
end

--------------------------------------------------------------------------
-- 击杀计数
--------------------------------------------------------------------------

-- 前向声明（两个函数互相引用，避免用全局名互相打架）
local checkUpgrade
local reconcilePerks

-- 供其它模块（先登的额外攻击 / 斩杀）主动记账，避免重复
function DEF.creditKill(zombie, w)
	pcall(function()
		if zombie == nil or w == nil then return end
		local zmd = mdOf(zombie)
		if zmd ~= nil then
			if zmd.WBRHT_CREDITED then return end
			zmd.WBRHT_CREDITED = true
			zmd.WBRHT_KILLER = nil
		end
		local md = mdOf(w)
		if md == nil then return end
		ensureUid(w, md)
		md.WBRHT_KILLS = killsOf(md) + 1
		local p = nil
		pcall(function() p = getSpecificPlayer(0) end)
		checkUpgrade(w, md, p)
		syncName(w, md)
	end)
end

local function creditFromZombie(zombie)
	local zmd = mdOf(zombie)
	if zmd == nil then return end
	if zmd.WBRHT_CREDITED then
		zmd.WBRHT_CREDITED = nil
		zmd.WBRHT_KILLER = nil
		return
	end
	local uid = zmd.WBRHT_KILLER
	zmd.WBRHT_KILLER = nil
	if type(uid) ~= "string" or uid == "" then return end
	local ts = tonumber(zmd.WBRHT_KT) or 0
	if getTimestampMs() - ts > CREDIT_WINDOW then return end
	local w = UID2ITEM[uid]
	if w == nil then return end
	if not tracked(fullTypeOf(w)) then return end
	DEF.creditKill(zombie, w)
end

--------------------------------------------------------------------------
-- ★「永不磨损」词条（不占抽词条次数）
--------------------------------------------------------------------------

-- 套上「不再掉耐久」：把损耗几率顶到天文数字（1,000,000 分之一才掉 1 点）。
--   这是实例字段，读档不保证还原 ⇒ scanContainer 每轮都会重新套一遍。
local function applyNoBreak(w)
	pcall(function()
		if w.setConditionLowerChance ~= nil then w:setConditionLowerChance(1000000) end
	end)
end

local function hasUnbreak(md)
	if md == nil then return false end
	local s = md.WBRHT_AFFIX
	if type(s) ~= "string" then return false end
	return s:find(DEF.UNBREAK_PERK, 1, true) ~= nil
end

-- 升到 DEF.UNBREAK.tier 阶起，每次进阶掷一次；命中返回 true（拼进进阶提示）
--   ★ 自带品阶门禁（< UNBREAK.tier 直接不掷）：所以也能安全地被"随机生成"流程直接调用。
local function maybeGrantUnbreak(w, md)
	if md == nil then return false end
	if tierOfMd(md) < (DEF.UNBREAK.tier or 2) then return false end
	if hasUnbreak(md) then
		applyNoBreak(w)          -- 已有词条：读档/升级后补套一遍
		return false
	end
	local cm = 999
	pcall(function() cm = w:getConditionMax() end)
	if type(cm) ~= "number" or cm > DEF.UNBREAK.condMax then return false end
	if ZombRand(100) >= DEF.UNBREAK.chance then return false end
	addAffix(md, { k = DEF.UNBREAK_PERK, n = 1 })
	applyNoBreak(w)
	return true
end

--------------------------------------------------------------------------
-- ★★ 随机生成：新武器 = 无击杀 / 无品阶 / 无词条 ⇒ 掷一次随机品阶 + 随机词条
--    覆盖「掉落（僵尸/容器/地图）」「锻造」「配方产出」等一切来源 ——
--    武器第一次进到玩家视野就掷，掷完打上 WBRHT_ROLLED 标记，之后永不重掷。
--    品阶权重与开关在 shared 的 WB_RHT.SPAWN（任何品阶都可能，越高越稀有）。
--------------------------------------------------------------------------

local function isFreshWeapon(md)
	if md == nil then return false end
	if md.WBRHT_ROLLED ~= nil then return false end
	if killsOf(md) > 0 then return false end
	if tierOfMd(md) > 0 then return false end
	local s = md.WBRHT_AFFIX
	if type(s) == "string" and s ~= "" then return false end
	return true
end

-- p 可为 nil（世界里自动生成的容器就没有玩家）；有玩家时高品阶给一行头顶提示
local function rollSpawn(w, md, p)
	if md == nil then return false end
	local SP = DEF.SPAWN
	if type(SP) ~= "table" or SP.enabled == false then return false end
	local ft = fullTypeOf(w)
	if ft == nil or not tracked(ft) then return false end

	local t = DEF.rollTierForSpawn()
	if type(t) ~= "number" then return false end

	md.WBRHT_ROLLED = 1
	md.WBRHT_TIER   = t
	-- 击杀数取该阶门槛：品阶与击杀进度保持一致（tooltip 的「击杀 x / y」才有意义）
	md.WBRHT_KILLS  = DEF.TIERS[t + 1].kills

	-- 词条数量 = 按正常进阶节奏走到这一阶会抽到的条数（各武器节奏不同）
	--   ★ 2026-10-15：整条链走 DEF.rollAffixesForTier。
	--   ★★ 第五轮改定：世界生成/重掷【不传 useForce】⇒ 纯随机，不享受「固定给本命特效」
	--     （用户原话「其余的是跟其他词条随意抽的」；固定给只属于玩家自己升的那一次）。
	local list = DEF.rollAffixesForTier(ft, t)
	local n = #list
	for i = 1, n do addAffix(md, list[i]) end
	-- 低耐久锻造武器：天生高品阶也可能自带「永不磨损」（不占上面那些词条位）
	maybeGrantUnbreak(w, md)

	restoreNew(w, md)      -- 新武器：耐久/血渍归零
	syncName(w, md)

	if p ~= nil and type(SP.announceFrom) == "number" and t >= SP.announceFrom then
		local tpl = DEF.text("WB_RHT_spawn")
		local nm = DEF.baseNameOf(w) or fullTypeOf(w) or "?"
		local msg = nil
		if tpl then msg = DEF.fmt(tpl, DEF.tierLabel(t), nm) end
		if msg == nil then msg = "[" .. tostring(DEF.tierLabel(t)) .. "] " .. tostring(nm) end
		local rgb = DEF.tierRGB(t)
		halo(p, math.floor(rgb[1] * 255), math.floor(rgb[2] * 255), math.floor(rgb[3] * 255), msg)
	end

	print(string.format("[WB_RHT] spawn roll: %s -> tier %d (%s) affixes=%d md=%s",
		ft, t, tostring(DEF.tierLabel(t)), n, tostring(md.WBRHT_AFFIX)))
	return true
end

--------------------------------------------------------------------------
-- 进阶
--------------------------------------------------------------------------

checkUpgrade = function(w, md, p)
	if md == nil then return end
	local ft = fullTypeOf(w)
	local guard = 0
	while guard < 16 do
		guard = guard + 1
		local kills = killsOf(md)
		local want = DEF.tierOfKills(kills)
		local cur = tierOfMd(md)
		if want <= cur then break end

		md.WBRHT_TIER = want
		md.WBRHT_REPAIRT = nil        -- 新档重新发放一次自动修复
		restoreNew(w, md)             -- 升级必定「恢复成新武器」

		-- 词条：环首刀从精良(1) 起、4 把地图武器从史诗(2) 起，每升一档抽一条
		--   ★ 2026-10-15 第五轮：走 DEF.rollOneForTier(ft, want, true) —— useForce=true，
		--     环首刀【只在升到精良(蓝) 那一次】固定给 1 条先登，其余档全随机。
		--     （用户原话「升级蓝色固定给一个，其余的是跟其他词条随意抽的」）见 shared §FORCE_SPECIAL。
		local a = nil
		if DEF.shouldRoll(ft, want) then
			a = DEF.rollOneForTier(ft, want, true)
			if a ~= nil then
				addAffix(md, a)
				if DEBUG then print("[WB_RHT] affix rolled: " .. tostring(a.k) .. " +" .. tostring(a.n)) end
			end
		end

		-- ★「永不磨损」：耐久低的锻造武器（ConditionMax <= 20）史诗档起高概率白送
		local nb = maybeGrantUnbreak(w, md)

		if p ~= nil then reconcilePerks(p) end   -- 新词条立刻生效（升级同时恢复成新武器）

		if p ~= nil then
			local label = DEF.tierLabel(want)
			local lineKey = "WB_RHT_levelup"
			local lineTpl = DEF.text(lineKey)
			local note = nil
			local bname = DEF.baseNameOf(w)
			if ft ~= FULLTYPE and bname ~= nil then
				-- 地图武器：用通用模板「【%1】%2 进阶！」
				local tpl = DEF.text("WB_RHT_levelup_any")
				if tpl then note = DEF.fmt(tpl, label, bname) end
			end
			if note == nil and lineTpl then note = DEF.fmt(lineTpl, label) end
			if note == nil then note = "[" .. tostring(label) .. "]" end
			-- 这一步解锁了原生特效行的话，把名字也报出来
			local unlocked = DEF.unlockedLineNames(ft, want)
			local un = DEF.joinNames(unlocked)
			if un ~= nil then
				local tpl2 = DEF.text("WB_RHT_unlocknote")
				if tpl2 then note = note .. "  " .. DEF.fmt(tpl2, un) else note = note .. "  " .. un end
			end
			local txt = DEF.affixText(a)
			if txt then note = note .. "  " .. txt end
			if nb then
				local un = DEF.affixText({ k = DEF.UNBREAK_PERK, n = 1 })
				if un then note = note .. "  " .. un end
			end
			local rgb = DEF.tierRGB(want)
			-- ★ 诊断（玩家反馈「进阶提示后面跟着个 o」）：把提示原文 + 物品原始名字一起打进 console。
			--   名字尾部若残留可见垃圾（'o' / 'G'）会直接显示在这里，len 也能看出有没有隐形字符。
			local rawName = nil
			pcall(function() rawName = w:getDisplayName() end)
			print(string.format("[WB_RHT] note: %s | rawName=%s len=%s | canon=%s",
				tostring(note), tostring(rawName),
				tostring(type(rawName) == "string" and #rawName or -1),
				tostring(DEF.canonicalName(w))))
			halo(p, math.floor(rgb[1] * 255), math.floor(rgb[2] * 255), math.floor(rgb[3] * 255), note)
		end
		print(string.format("[WB_RHT] %s -> tier %d (%s) kills=%d", tostring(ft), want,
			tostring(DEF.tierLabel(want)), kills))
	end
end

--------------------------------------------------------------------------
-- 技能等级临时提升 / 还原
--------------------------------------------------------------------------

local function levelOf(chr, key)
	local perk = getPerkObj(key)
	if perk == nil then return nil end
	local ok, v = pcall(function() return chr:getPerkLevel(perk) end)
	if ok and type(v) == "number" then return math.floor(v) end
	return nil
end

local function setLevel(chr, key, n)
	local perk = getPerkObj(key)
	if perk == nil then return false end
	n = math.floor(n)
	if n < 0 then n = 0 end
	-- 引擎靠 setPerkLevelDebug 写 PerkInfo.level（LevelPerk 会封顶 10，这个不会）
	local ok = pcall(function() chr:setPerkLevelDebug(perk, n) end)
	return ok
end

-- 手持武器给的词条加成表 { perkKey -> 加成值 }
-- 注意：特殊词条「先登」不是技能，不在这里（走 xiandengBonusOf）
local function bonusOf(w)
	local out = {}
	local md = mdOf(w)
	if md == nil then return out end
	local list = affixListOf(md)
	local totals = DEF.affixTotals(list)
	for k, n in pairs(totals) do
		if k ~= DEF.XIANDENG_KEY and getPerkObj(k) ~= nil then out[k] = n end
	end
	return out
end

-- 特殊词条「先登」给武器加了多少次额外攻击（供 Xiandeng.lua 读）
local function xiandengBonusOf(w)
	local md = mdOf(w)
	if md == nil then return 0 end
	return DEF.xiandengBonus(affixListOf(md))
end
DEF.xiandengBonusOf = xiandengBonusOf

-- ★★★ 力量 >10 负重修正（2026-10-15 第二轮定案：每级 +2 点，且「拿掉加持要恢复原位」）
--
-- 引擎事实（字节码实证，本轮全部重新核对过）
-- ────────────────────────────────────────────────────────────
-- ① IsoGameCharacter.getWeightMod() 是【按力量等级查表】（2026-10-16 第二次核对，
--    逐条 ldc_w → struct.unpack 解码；旧记录 0.95/1.0/1.1/1.2/1.3/1.4/1.48/1.55 是错的）：
--      L1 0.9 / L2 1.07 / L3 1.24 / L4 1.41 / L5 1.58 /
--      L6 1.75 / L7 1.92 / L8 2.09 / L9 2.26 / L10 2.5
--    ★ 等差 0.9 + 0.17/级（L1..L9），10 级单独跳到 2.5。
--      验证：原版 8×2.26 = 18.08 → 18（9 力）、8×2.5 = 20（10 力）；
--      负重者（More Traits 基数 11）11×2.26 = 24.86 → 24、11×2.5 = 27。
--    ★ 其它任何等级（含 0 级、以及**所有 >10 的等级**）都掉进 default 分支
--      ⇒ 返回 0.8f（ldc_w #389 = 1061997773 = 0x3F4CCCCD，struct.unpack 实测）。
--      这就是「力量突破 10 之后负重反而掉到 6」的原因：8×0.8 = 6.4 → 6。
--    ★ 教训：旧记录把 getRecoveryMod 的表（0.7/0.8/…/1.55/1.6）错记成了负重表；
--      两张表必须在同一轮里各自 dump 核对，别互相抄。
-- ② BodyDamage.Update() 里调 UpdateStrength()，而 Update() 由
--      IsoGameCharacter.updateInternal() 调用（字节码 pc1538 实证）
--    ⇒ **每帧无条件重算**：
--      maxWeight = (int)(maxWeightBase * getWeightMod()) − 受伤惩罚
--      若 parentChar instanceof IsoPlayer ⇒ maxWeight = (int)(maxWeight * getMaxWeightDelta())
--    ★ 因为有这条每帧重算，「拿掉力量加持」时引擎自己就会写回正确值 ——
--      但我们仍然主动还原一次，免得依赖调用顺序（见下面 want = native 那条）。
--
-- 用户定案（2026-10-15）
-- ────────────────────────────────────────────────────────────
-- ① 「超过 10 力量 每级加 2 点负重」
--      ⇒ 目标值 = 【力量 10 级时的基准】+ (等级 − 10) × 2
-- ② 「拿掉力量加持要恢复原位」
--      ⇒ 等级掉回 ≤10 / 换掉武器后必须回到引擎原生值，不能把我们加的点留在身上。
--
-- 实现（增量记账，避免"越修越高"）
-- ────────────────────────────────────────────────────────────
--   strState[num] = { write = 我们上次写进去的值, raw = 当时推断的引擎原生值 }
--   每 tick：
--     cur = getMaxWeight()
--     raw = (cur == 上次我们写的) and 上次推断值 or cur
--          ↑ 引擎还没来得及重算就沿用旧推断值；否则说明引擎刚写过 ⇒ cur 就是原生值
--     lvl > 10 ⇒ want = 10级基准 + (raw − 引擎在当前等级的值) + (lvl−10)×2
--                          └────────── 受伤/生病等原版惩罚，照常保留 ──────────┘
--     lvl ≤ 10 ⇒ want = 引擎在当前等级应有的值（= 原位/还原）
--   ★ 必须每 tick 跑（见 OnTick 最前面那一段的说明）。
--   ★ 只有 >10 级才抬；≤10 级只做「还原」，绝不在低等级时把负重顶到 10 级的水准。

local STR_PER_LEVEL   = 2      -- 力量突破 10 级后：每级 +2 负重（用户定案）
local STR_LV10_MOD    = 2.5    -- 原版 10 级负重倍率（getWeightMod 字节码实证）
local STR_MOD_TABLE   = { 0.9, 1.07, 1.24, 1.41, 1.58, 1.75, 1.92, 2.09, 2.26, 2.5 }
local STR_MOD_DEFAULT = 0.8    -- 0 级 与 所有 >10 级 共用（ldc_w 0x3F4CCCCD = 0.8f）

local strState = {}            -- [playerNum] = { write = 上次写的值, raw = 推断的引擎原生值 }

local function engineWeightMod(lvl)
	if type(lvl) ~= "number" then return STR_MOD_DEFAULT end
	lvl = math.floor(lvl)
	if lvl >= 1 and lvl <= 10 then return STR_MOD_TABLE[lvl] end
	return STR_MOD_DEFAULT
end

-- ★ 兼容逃生门（2026-10-17，沙盒 WillowbrookEffects.DisableWeightFix）：
--   本 MOD 每帧写 maxWeight（对抗引擎力量>10 时 ×0.8 的查表落空），
--   与其它同样写 maxWeight 的负重类 mod（如 ETW）互踩。开启后交还控制权。
--   ★★ 2026-10-17 二修：UCWF 在场时这个开关**也要真的生效**（用户反馈
--     「禁用和开启没啥变化」）。语义统一为「本 MOD 对负重零干预」：
--       直写模式 → 直接 return；UCWF 模式 → 注册的 resolve 直接返回空表。
--     代价：力量>10 会退回引擎 ×0.8 的偏低值 —— 这正是本修正要治的东西，
--     所以只在其它负重 mod 冲突时开。
--   沙盒值按存档生效 ⇒ 每个档 OnGameStart 重读一次（同一进程换档时缓存不能沿用）。
local weightFixDisabled = nil
local function weightFixOff()
	if weightFixDisabled == nil then
		local ok, v = pcall(function()
			return getSandboxOptions():getOptionByName("WillowbrookEffects.DisableWeightFix"):getValue()
		end)
		weightFixDisabled = (ok and v == true) or false
	end
	return weightFixDisabled
end

safeEvent("OnGameStart", function() weightFixDisabled = nil end)

local g_offLogged = false
local function logWeightFixOffOnce()
	if g_offLogged then return end
	g_offLogged = true
	print("[WB_RHT] 负重修正已禁用（沙盒 「禁用负重修正」= true）：本 MOD 不再改负重上限")
end

-- ★★ UCWF 自动适配（2026-10-17，实测 UnifiedCarryWeightFramework 代码后定案）：
--   ETW 的 Hoarder/PackMouse/PackMule 修正全部经 UCWF.registerMaxModifier 注册，
--   由框架 recomputeAll 时通过 setMaxWeightDelta(相对量) 生效；ETW 自己从不写
--   maxWeight。而我们 fixStrengthWeight 每 tick 直写 setMaxWeight(绝对值) 会：
--     ① 抹掉框架 delta 表达的特质修正（玩家特质负重加成失效）；
--     ② 污染框架 recompute 时的 observed 推断（base 记忆漂移）。
--   ⇒ 检测到 UCWF 在场时【停用直写】，把「力量>10 修复」注册为框架的
--     maxModifier（mult = 目标值 / 引擎当前值），并入统一管道；
--     力量/特质签名变化 → syncCarryWeight → 框架 recomputeAll 重算。
local UCWF_MODE = nil          -- nil=未探测 / true=在场 / false=不在场或注册失败
local UCWF_REGISTERED = false

local function ucwfAvailable()
	if UCWF_MODE == nil then
		local F = _G.UnifiedCarryWeightFramework
		UCWF_MODE = (type(F) == "table"
			and type(F.registerMaxModifier) == "function"
			and type(F.recomputeAll) == "function") or false
	end
	return UCWF_MODE
end

local function ucwfRegisterStrengthFix()
	if UCWF_REGISTERED then return end
	UCWF_REGISTERED = true
	local F = _G.UnifiedCarryWeightFramework
	local ok, err = pcall(function()
		F.registerMaxModifier({
			id = "Willowbrook.StrengthOver10Fix",
			resolve = function(ctx)
				-- ★★ 沙盒「禁用负重修正」⇒ 我们不贡献任何量（2026-10-17 二修）：
				--   回归空表 = 框架按引擎原值算（力量>10 会吃到原版 ×0.8 查表缺陷），
				--   这才是「禁用」该有的可见效果。
				if weightFixOff() then return {} end
				local p = ctx ~= nil and ctx.player or nil
				if p == nil then return {} end
				local lvl = levelOf(p, "Strength")
				if type(lvl) ~= "number" or lvl <= 10 then return {} end
				lvl = math.floor(lvl)
				local base = 8
				pcall(function()
					local v = p:getMaxWeightBase()
					if type(v) == "number" and v > 0 then base = v end
				end)
				-- 与直写模式同一口径：10 力引擎基准 + 每级 +STR_PER_LEVEL
				-- ★ 注意这里的顺序【有意如此】：先算出 want（含每级 +2），
				--   再交给框架的 mult 去乘。所以装了 ETW 的「背包骡子」
				--   （mult = 1 + 50%/100 = 1.5）时：
				--     力量 11 ⇒ want = floor(8×2.5) + 2 = 22
				--             ⇒ 最终 (cur + (22−cur)) × 1.5 = 22 × 1.5 = 33
				--   也就是「每级 +2 也吃到 +50% 加成」。
				--   另一种口径（30 + 2 = 32）是把 +2 排在倍率之后，语义上是
				--   「固定 +2 不吃百分比」；用户 2026-10-17 问过这个 1 格差，
				--   这里是按「加成叠在总负重上」取的 33。
				local want = math.floor(math.floor(base * STR_LV10_MOD)) + (lvl - 10) * STR_PER_LEVEL
				local cur = nil
				pcall(function() cur = p:getMaxWeight() end)
				if type(cur) ~= "number" or cur <= 0 then return {} end
				-- ★★ 必须用 add 而不是 mult：框架管道是 (startValue + Σadd) × Πmult，
				--   用 mult（= want/cur）会被其它 mod 的 add 放大 ——
				--   例：力量11 时 (6 + ETW囤积鼠5.5) × (22/6) = 42（应 27.5）。
				--   add 与 ETW 的 add 天然相加、顺序无关。
				local add = want - cur
				if add == 0 then return {} end
				return { add = add }
			end,
		})
	end)
	if ok then
		print("[WB_RHT] 检测到 UnifiedCarryWeightFramework ⇒ 力量>10 负重修复改由框架 maxModifier 承担")
		-- 框架的初始 recompute 可能发生在我们注册之前 ⇒ 立即重算一次让修正生效
		pcall(F.recomputeAll)
	else
		print("[WB_RHT] UCWF maxModifier 注册失败: " .. tostring(err) .. " ⇒ 本会话回退直写模式")
		UCWF_MODE = false
	end
end

local function fixStrengthWeight(p)
	if p == nil then return end

	-- ★★ 沙盒「禁用负重修正」= 本 MOD 对负重零干预（2026-10-17 二修）：
	--   直写 / UCWF 两条路都受它控制，开关终于"看得见效果"。
	--   （上一版为了让「力量>10 掉到 9」不复现，把 UCWF 分支放在开关判断之前 ⇒
	--     玩家装了 UCWF 时开关完全失效，用户反馈「禁用和开启没啥变化」。）
	if weightFixOff() then
		logWeightFixOffOnce()
		return
	end

	-- UCWF 在场 ⇒ 停用每帧直写，改由框架 maxModifier 承担（协作、不互踩）
	if ucwfAvailable() then
		ucwfRegisterStrengthFix()
		return
	end

	local num = 0
	pcall(function() num = p:getPlayerNum() end)
	if type(num) ~= "number" then num = 0 end
	local st = strState[num]
	if type(st) ~= "table" then st = { write = nil, raw = nil }; strState[num] = st end

	local cur = nil
	pcall(function() cur = p:getMaxWeight() end)
	if type(cur) ~= "number" then return end

	local base = 8
	pcall(function()
		local v = p:getMaxWeightBase()
		if type(v) == "number" and v > 0 then base = v end
	end)
	local delta = 1.0
	pcall(function()
		local v = p:getMaxWeightDelta()
		if type(v) == "number" and v > 0 then delta = v end
	end)

	local lvl = levelOf(p, "Strength")
	if type(lvl) ~= "number" then lvl = 0 end
	lvl = math.floor(lvl)

	-- 引擎在「当前等级」会给出的值（不含受伤惩罚）
	local native = math.floor(math.floor(base * engineWeightMod(lvl)) * delta)

	-- 推断引擎原生值（把上一帧我们加的那部分剥掉）
	local raw = cur
	if st.write ~= nil and cur == st.write then
		raw = st.raw
	end
	if type(raw) ~= "number" then raw = native end

	local want
	if lvl > 10 then
		local penalty = raw - native                                -- 受伤等原版惩罚（通常 0）
		want = math.floor(math.floor(base * STR_LV10_MOD) * delta)  -- 力量 10 级基准
		want = want + penalty + (lvl - 10) * STR_PER_LEVEL
	else
		want = native                                               -- 原位 / 还原
	end
	if want < 0 then want = 0 end
	want = math.floor(want + 0.5)

	if want ~= cur then
		pcall(function() p:setMaxWeight(want) end)
	end
	st.write = want
	st.raw = raw
end

--------------------------------------------------------------------------
-- ★ 体格 >10 体力不回复修复（2026-10-16，用户报「体格出 BUG 了，不回复体力」）
--
-- 引擎证据（字节码实证，42.21）：
--   IsoGameCharacter.getRecoveryMod()F = 0..10 级 if 链查表：
--     L0 0.7 / L1 0.8 / L2 0.9 / L3 1.0 / L4 1.1 / L5 1.2 / L6 1.3 /
--     L7 1.4 / L8 1.5 / L9 1.55 / L10 1.6
--     ★ 没有 default 分支 —— 局部变量 f_2 初始值 fconst_0，>10 级一路落空
--       直接返回 0.0（比负重的 0.8 坑更狠：回复量 = 公式 × 0 = 0）
--   四个回复入口全部 × getRecoveryMod()（全部系数由 ldc_w / ldc2_w 实测解码）：
--     ① IsoPlayer.updateEndurance  静止：Stats.add(ENDURANCE,
--         imobileEnduranceReduce × sandboxRegen × recMod × [(1 − fatigue×**0.85**) × tm])
--         ★ 前置 !isPlayerMoving() 且 HEAVY_LOAD ≤ 1（超重 ≥2 时整段跳过）
--     ② 同上 走路：Stats.add(ENDURANCE,
--         (imobileEnduranceReduce ÷ **4.0**) × sandboxRegen × recMod × [(1 − fatigue) × tm])
--         ★ 前置 !isSprinting && !isRunning && currentSpeed>0 && ENDURANCE 心情<2 && HEAVY_LOAD≤1
--         ★ ENDURANCE 心情 ≥2 时引擎改走 remove(runningEnduranceReduce ÷ 7.0 × f1)（倒扣）
--     ③ updateEnduranceWhileSitting / WhileInVehicle：add(imobile × sandboxRegen
--         × recMod × [sittingEnduranceMultiplier × (1 − fatigue×0.8) × tm])
--     ④ updateStats_Sleeping：add(imobile × sandboxRegen × recMod × tm
--         × [2.0（allPlayersAsleep() 时再 × getDeltaMinutesPerDay()）])
--   跑 / 冲刺 / 拖尸：引擎走 remove 在【扣】体力 ⇒ 一律不补。
--
-- ★ 2026-10-16 第二轮修正：v1 有两处系数凭印象抄错（静止写 (1−fatigue×0.01)、
--   走路除数写 2.25）⇒ 补偿量比引擎偏大，且漏了 isDraggingCorpse 护栏、
--   睡觉分支的 allPlayersAsleep 条件。现全部按字节码逐条对齐。
-- 修复原则：只把 getRecoveryMod() 那一项从 0 换成【10 级系数 1.6】，其余照抄引擎
--   ⇒ 体格 12 的回复速度 == 体格 10 的回复速度。≤10 级引擎查表正常，绝不介入。
--------------------------------------------------------------------------

local FIT_REC_LV10     = 1.6    -- 引擎 10 级回复系数（ldc_w 1.6f）
local FIT_IDLE_FATIGUE = 0.85   -- 静止分支疲劳系数（ldc_w 1062836634 = 0.85f）
local FIT_WALK_DIV     = 4.0    -- 走路分支除数（ldc2_w #4456 = 4.0）
local FIT_SIT_FATIGUE  = 0.8    -- 坐姿/车内分支疲劳系数（ldc_w 0.8f）

-- ★ 是否让「体格 >10 的补偿」无视超重（HEAVY_LOAD ≥2）与「走路时 ENDURANCE 心情 ≥2」这两条
--   原版禁令。默认 false = 与原版逐条一致（这些状态下体格 ≤10 也一样不回复）。
--   想改成「体格 >10 就一定能回体力」，在控制台执行：WB_RHT.FIT_IGNORE_OVERLOAD = true
WB_RHT.FIT_IGNORE_OVERLOAD = false

-- 诊断（Ctrl+Alt+6 → 连续 5 秒逐帧追踪；WB_RHT.FitDiag() 也能单独开）
local FIT_DIAG_TICKS = 300
local fitDiagTicks = 0
local fitDiag = {}              -- [playerNum] = { n = 已统计帧, sec = 本秒累计, total = 总累计 }

function WB_RHT.FitDiag()
	fitDiag = {}
	fitDiagTicks = FIT_DIAG_TICKS
	print(string.format("[WB_FIT] ---- 开始 %.0f 秒逐帧追踪（每秒一行；跑/冲/拖尸/超重会显示为不补）----",
		FIT_DIAG_TICKS / 60))
	return true
end

local function fitReason(lvl, asleep, sitting, resting, moving, fatigue, heavy, endurMoodle)
	-- 返回「为什么这一帧补不了」；能补则返回 nil
	if lvl <= 10 then return "体格≤10（引擎查表正常，不介入）" end
	if (tonumber(heavy) or 0) >= 2 and not WB_RHT.FIT_IGNORE_OVERLOAD then return "HEAVY_LOAD≥2（原版就不回体力）" end
	if moving and not asleep and not (sitting or resting) then
		if (tonumber(endurMoodle) or 0) >= 2 and not WB_RHT.FIT_IGNORE_OVERLOAD then
			return "走路 + ENDURANCE 心情≥2（引擎在倒扣）"
		end
	end
	return nil
end

local function fixFitnessRecovery(p)
	if p == nil then return end

	local num = 0
	pcall(function() num = p:getPlayerNum() end)
	if type(num) ~= "number" then num = 0 end

	local lvl = levelOf(p, "Fitness")
	if type(lvl) ~= "number" then return end
	lvl = math.floor(lvl)
	if lvl <= 10 then return end      -- 引擎查表正常，不介入

	-- 引擎在【扣】体力的三种状态：跑 / 冲刺 / 拖尸
	local sprinting, running, dragging = false, false, false
	pcall(function() sprinting = p:isSprinting() end)
	pcall(function() running = p:isRunning() end)
	pcall(function() dragging = p:isDraggingCorpse() end)
	if sprinting or running or dragging then return end

	local stats = nil
	pcall(function() stats = p:getStats() end)
	if stats == nil then return end

	local imobile = 0.000021           -- 兜底（ZomboidGlobals 取不到时按同量级）
	pcall(function() imobile = tonumber(ZomboidGlobals.imobileEnduranceReduce) or imobile end)
	local regenMul = 1.0
	pcall(function() regenMul = SandboxOptions.instance:getEnduranceRegenMultiplier() or 1.0 end)
	local tm = 1.0
	pcall(function() tm = GameTime.instance:getMultiplier() or 1.0 end)
	local fatigue = 0
	pcall(function() fatigue = stats:get(CharacterStat.FATIGUE) or 0 end)
	local heavy = 0
	pcall(function() heavy = p:getMoodles():getMoodleLevel(MoodleType.HEAVY_LOAD) or 0 end)
	local endurMoodle = 0
	pcall(function() endurMoodle = p:getMoodles():getMoodleLevel(MoodleType.ENDURANCE) or 0 end)

	local asleep, sitting, resting, moving = false, false, false, false
	pcall(function() asleep = p:isAsleep() end)
	pcall(function() sitting = p:isSitting() end)
	pcall(function() resting = p:isResting() end)
	pcall(function() moving = p:isPlayerMoving() end)

	local comp = nil
	if asleep then
		-- ④ updateStats_Sleeping
		local mult = 2.0
		local all = false
		pcall(function() all = IsoPlayer.allPlayersAsleep() end)
		if all then
			local dmin = 1.0
			pcall(function() dmin = GameTime.instance:getDeltaMinutesPerDay() or 1.0 end)
			mult = mult * dmin
		end
		comp = imobile * regenMul * FIT_REC_LV10 * tm * mult
	elseif sitting or resting then
		-- ③ updateEnduranceWhileSitting
		local sitMul = 1.0
		pcall(function() sitMul = tonumber(ZomboidGlobals.sittingEnduranceMultiplier) or sitMul end)
		comp = imobile * regenMul * FIT_REC_LV10 * sitMul * (1 - fatigue * FIT_SIT_FATIGUE) * tm
	elseif not moving then
		-- ① 静止
		comp = imobile * regenMul * FIT_REC_LV10 * (1 - fatigue * FIT_IDLE_FATIGUE) * tm
	else
		-- ② 走路
		comp = imobile / FIT_WALK_DIV * regenMul * FIT_REC_LV10 * (1 - fatigue) * tm
	end

	-- 与引擎一致：这些状态下原版（体格≤10）也不回复 ⇒ 不补
	local why = fitReason(lvl, asleep, sitting, resting, moving, fatigue, heavy, endurMoodle)
	if why ~= nil then comp = nil end

	local added = 0
	if type(comp) == "number" and comp > 0 then
		pcall(function() stats:add(CharacterStat.ENDURANCE, comp) end)
		added = comp
	end

	-- 诊断累计（每秒一行）
	if fitDiagTicks > 0 then
		local d = fitDiag[num]
		if d == nil then d = { n = 0, sec = 0, total = 0, why = nil }; fitDiag[num] = d end
		d.n = d.n + 1
		d.sec = d.sec + added
		d.total = d.total + added
		d.why = why
		if d.n % 60 == 0 then
			local cur = -1
			pcall(function() cur = stats:get(CharacterStat.ENDURANCE) or -1 end)
			print(string.format(
				"[WB_FIT] 体格=%d 体力=%.4f | 本秒 %+.6f 累计 %+.5f | HEAVY=%d ENDUR=%d 疲劳=%.2f "
				.. "睡=%s 坐/躺=%s 移动=%s 跑=%s%s",
				lvl, tonumber(cur) or -1, d.sec, d.total,
				tonumber(heavy) or -1, tonumber(endurMoodle) or -1, tonumber(fatigue) or 0,
				tostring(asleep), tostring(sitting or resting), tostring(moving),
				tostring(running or sprinting or dragging),
				why ~= nil and ("  ⇒ 未补：" .. why) or ""))
			d.sec = 0
		end
	end
end

-- 静态诊断：一次看清「为什么现在补不了」
function WB_RHT.FitRecoveryInfo()
	local any = false
	for pi = 0, 3 do
		local p = nil
		pcall(function() p = getSpecificPlayer(pi) end)
		if p ~= nil then
			any = true
			local lvl = levelOf(p, "Fitness")
			lvl = math.floor(tonumber(lvl) or -1)
			local imobile, tm, regenMul, fatigue = 0, 1, 1, 0
			local heavy, endurMoodle = 0, 0
			local asleep, sitting, resting, moving = false, false, false, false
			local sprinting, running, dragging = false, false, false
			local cur = -1
			pcall(function() imobile = tonumber(ZomboidGlobals.imobileEnduranceReduce) or imobile end)
			pcall(function() tm = GameTime.instance:getMultiplier() or tm end)
			pcall(function() regenMul = SandboxOptions.instance:getEnduranceRegenMultiplier() or regenMul end)
			pcall(function() fatigue = p:getStats():get(CharacterStat.FATIGUE) or 0 end)
			pcall(function() cur = p:getStats():get(CharacterStat.ENDURANCE) or -1 end)
			pcall(function() heavy = p:getMoodles():getMoodleLevel(MoodleType.HEAVY_LOAD) or 0 end)
			pcall(function() endurMoodle = p:getMoodles():getMoodleLevel(MoodleType.ENDURANCE) or 0 end)
			pcall(function() asleep = p:isAsleep() end)
			pcall(function() sitting = p:isSitting() end)
			pcall(function() resting = p:isResting() end)
			pcall(function() moving = p:isPlayerMoving() end)
			pcall(function() sprinting = p:isSprinting() end)
			pcall(function() running = p:isRunning() end)
			pcall(function() dragging = p:isDraggingCorpse() end)

			print(string.format(
				"[WB_FIT] player%d 体格=%d 体力=%.4f | HEAVY=%d ENDUR=%d 疲劳=%.2f | 睡=%s 坐/躺=%s 移动=%s 跑/冲/拖=%s",
				pi, lvl, tonumber(cur) or -1, tonumber(heavy) or -1, tonumber(endurMoodle) or -1,
				tonumber(fatigue) or 0, tostring(asleep), tostring(sitting or resting),
				tostring(moving), tostring(running or sprinting or dragging)))
			print(string.format(
				"[WB_FIT]   ⇒ imobile=%s tm=%.2f 回复倍率=%.2f",
				tostring(imobile), tonumber(tm) or -1, tonumber(regenMul) or -1))

			if running or sprinting or dragging then
				print("[WB_FIT]   ⇒ 未补：引擎正在扣体力（跑/冲刺/拖尸）")
			else
				local why = fitReason(math.max(lvl, 0), asleep, sitting, resting, moving, fatigue, heavy, endurMoodle)
				if lvl <= 10 then
					print("[WB_FIT]   ⇒ 体格≤10：引擎自己会回复，本补偿不介入")
				elseif why ~= nil then
					print("[WB_FIT]   ⇒ 未补：" .. why)
				else
					print(string.format("[WB_FIT]   ⇒ 正常补偿中（按体格10级系数 %.1f）", FIT_REC_LV10))
				end
			end
		end
	end
	if not any then
		print("[WB_FIT] 拿不到本地玩家（联机 server 侧属正常）")
	end
	return any
end


--------------------------------------------------------------------------
-- ★ 让 More Traits / UCWF 的负重修正「立刻生效」（2026-10-16，用户报「加特质要重进游戏」）
--
-- 现象：中途加/删特质（背包骡子 packmule…）负重不跟着变，要重新进游戏才生效。
-- 原因：More Traits 把负重交给 UnifiedCarryWeightFramework（workshop 3682045254）——
--       它只在 Events.OnCreatePlayer 与 Events.EveryHours 里调 recomputeAll 重算
--       maxWeightBase / maxWeightDelta ⇒ 中途改特质要等游戏内 1 小时。
-- 做法：监视「影响 UCWF base 的那几个输入」的签名；一变就调它的公开入口
--       UnifiedCarryWeightFramework.recomputeAll(player)。
-- ★ 没装 UCWF 时整段空转（type 检查），不影响原版。
--
-- ★★ 签名为什么不枚举全部特质（2026-10-16 修崩溃）：
--   初版写的是「在 IsoGameCharacter 上调 getTraits」——**引擎根本没有这个方法**
--   （只有 getCharacterTraits，返回 CharacterTraits 对象，它自己的 getTraits 才返回 java.util.Map）。
--   而 Kahlua 里「调不存在的 Java 方法」抛的是 **Java 级 RuntimeException**，
--   **Lua 的 pcall 抓不住**（报 Object tried to call nil in pcall）⇒ 外层 OnTick 直接崩、每 30 tick 刷屏。
--   ➜ 结构断言见 outputs/tmp_verify/journal_ucwf_test.py 的 D 段（扫源码文本，防止再写回去）。
--   教训：这里不能靠 pcall 兜底，必须保证调用一定存在。
--   现在只查真正进 UCWF 公式的三个量，且每个都先做可见性检查：
--     More Traits 的 resolve 只用到 hasTrait(packmule) / hasTrait(packmouse) / floor(力量/5)
--     （见 MoreTraits_UCWF.lua registerBaseModifier）。
--   trait 对象从 More Traits 的 `ToadTraitsRegistries` 取（它的官方代码就是这么取的，已验证）。
--------------------------------------------------------------------------
local carrySig = {}        -- [playerNum] = 上次签名
local carryAcc = 0         -- 每 30 tick（0.5 秒）查一次，避免每帧拼字符串

-- 这两个 trait 就是 UCWF 公式里唯二的 hasTrait 分支（More Traits 的 packmule / packmouse）
-- ★ 取对象只走 More Traits 自己的注册表 `ToadTraitsRegistries`——
--   它的 MoreTraits_UCWF.lua 就是这么用的（hasTrait(ToadTraitsRegistries.packmule)），是已验证路径。
--   不用 CharacterTrait 上的静态取值方法：全 workshop 里没人用过，传 String 是否隐式转
--   ResourceLocation 无从验证 ⇒ 不引入未验证的 Java 调用（本文件刚因这类调用崩过）。
--   两条路径都取不到时**降级**：只按力量签名监视（不会崩，只是少了「加特质立刻重算」这一半）。
local carryTraitCache = nil
local function carryTraitList()
	if carryTraitCache ~= nil then return carryTraitCache end
	local list = {}
	local reg = _G.ToadTraitsRegistries
	if type(reg) == "table" then
		for _, k in ipairs({ "packmule", "packmouse" }) do
			local o = reg[k]
			if o ~= nil then list[#list + 1] = { key = k, obj = o } end
		end
	end
	carryTraitCache = list
	return list
end

local function carryWeightSig(p)
	local parts = {}
	-- ① 两个 trait 的持有状态（取不到 trait 对象 ⇒ 该位退化成 "?"，不影响其余位）
	for _, t in ipairs(carryTraitList()) do
		local has = false
		pcall(function() has = p:hasTrait(t.obj) == true end)
		parts[#parts + 1] = (has and "1" or "0")
	end
	-- ② 力量 / 5（packmule 的 base 加成含 floor(strength / 5)）
	local str5 = 0
	pcall(function() str5 = math.floor((p:getPerkLevel(Perks.Strength) or 0) / 5) end)
	parts[#parts + 1] = "str5=" .. tostring(str5)
	-- ③ 力量等级本身（2026-10-17）：我们的 >10 修复目标值依赖整级，
	--    floor(str/5) 检测不到 10→11 这种临界变化 ⇒ 必须单独入签名
	local lvl = 0
	pcall(function() lvl = p:getPerkLevel(Perks.Strength) or 0 end)
	parts[#parts + 1] = "lvl=" .. tostring(math.floor(lvl))
	return table.concat(parts, "|")
end

-- 初始化探测：没装 UCWF 时**永久关闭**本段（不刷日志、不每 tick 白跑）
local carryDisabled = false
local carryProbed = false
local function carryEnsureEnabled()
	if carryProbed then return not carryDisabled end
	carryProbed = true
	local F = _G.UnifiedCarryWeightFramework
	if type(F) ~= "table" or type(F.recomputeAll) ~= "function" then
		carryDisabled = true
		return false
	end
	if #carryTraitList() == 0 then
		-- trait 对象取不到也不致命（str5 位仍然有效），但记一笔方便排障
		print("[WB_RHT] 负重即时同步：ToadTraitsRegistries 不可用（More Traits 未加载？），只按力量签名监视")
	end
	return true
end

local function syncCarryWeight(p)
	if not carryEnsureEnabled() then return end
	local num = 0
	pcall(function() num = p:getPlayerNum() end)
	if type(num) ~= "number" then num = 0 end
	local sig = carryWeightSig(p)
	if sig == carrySig[num] then return end
	carrySig[num] = sig
	local F = _G.UnifiedCarryWeightFramework
	if type(F) == "table" and type(F.recomputeAll) == "function" then
		local ok, err = pcall(F.recomputeAll, p)
		if ok then
			print("[WB_RHT] 特质/力量签名变化 ⇒ 已请求 UCWF 立即重算负重")
		else
			print("[WB_RHT] UCWF.recomputeAll 调用失败: " .. tostring(err))
		end
	end
end

--------------------------------------------------------------------------
-- ★ 技能日志类 mod 不得收录「武器词条顶上去的技能」（2026-10-16，用户要求）
--
-- 背景：我们的 6 个通用技能词条是**真写技能等级**的（setPerkLevelDebug）；
--   引擎 IsoGameCharacter.getPerkLevel 只返回 PerkInfo.level，
--   而 XP 内部类的 setPerkBoost **不影响** getPerkLevel（字节码实证）⇒ 想生效只能真写等级。
--   代价：凡是从 getPerkLevel 取值的「技能快照 / 技能日志」都会把词条加成
--   当成玩家自己的等级存下来。存档里装的是 BurdSurvivalJournals（workshop 3639628777），
--   它的快照统一走 BurdJournals.getPlayerSkillEffectiveLevel(player, perk, skillName)
--   （BurdJournals_Client.lua 的「Capture skill levels」段）。
-- 做法：包装这个统一取值入口，把「当前生效武器给这门技能加了多少」减掉，
--   日志里只剩玩家真实等级；它恢复时用 setPerkLevelDebug(perk, targetLevel)，
--   读得干净 ⇒ 恢复出来也干净。
-- ★ 全程 pcall 包住、失败退回原值，绝不阻断对方 mod。
--------------------------------------------------------------------------
local function affixBonusForSkill(player, perk, skillName)
	if player == nil then return 0 end
	local list = {}
	if type(DEF.equippedWeapons) == "function" then
		local ok, r = pcall(DEF.equippedWeapons, player)
		if ok and type(r) == "table" then list = r end
	end
	local n = 0
	for i = 1, #list do
		local w = list[i]
		if w ~= nil and tracked(fullTypeOf(w)) then
			local okB, b = pcall(bonusOf, w)
			if okB and type(b) == "table" then
				for k, v in pairs(b) do
					if type(v) == "number" then
						local obj = getPerkObj(k)
						local hit = (obj ~= nil and perk ~= nil and obj == perk)
						if not hit and skillName ~= nil and tostring(k) == tostring(skillName) then hit = true end
						if hit then n = n + v end
					end
				end
			end
		end
	end
	return n
end

-- ★ 用模块级变量记「我们包的那个函数」来判断是否已装 / 有没有被对方覆盖。
--   ⚠ Lua 里函数**不能挂字段**（`f.__mark = true` 直接抛错），别想用标记属性。
local journalWrapper = nil

local function installJournalShield()
	local J = _G.BurdJournals
	if type(J) ~= "table" then return false end
	local cur = J.getPlayerSkillEffectiveLevel
	if type(cur) ~= "function" then return false end
	if journalWrapper ~= nil and cur == journalWrapper then return true end   -- 已是我们包的
	local orig = cur
	journalWrapper = function(player, perk, skillName)
		local lv = orig(player, perk, skillName)
		if type(lv) ~= "number" then return lv end
		local ok, n = pcall(affixBonusForSkill, player, perk, skillName)
		if ok and type(n) == "number" and n > 0 then
			lv = lv - n
			if lv < 0 then lv = 0 end
		end
		return lv
	end
	J.getPlayerSkillEffectiveLevel = journalWrapper
	print("[WB_RHT] 技能日志屏蔽已装：词条顶上的技能等级不会写进日志")
	return true
end

-- 诊断（游戏里 Ctrl+Alt+6 或控制台 WB_RHT.WeightInfo()）：
--   打出每个本地玩家的「力量等级 / 引擎原生值 / 目标值 / 引擎理论值」
function WB_RHT.WeightInfo()
	local any = false
	for pi = 0, 3 do
		local p = nil
		pcall(function() p = getSpecificPlayer(pi) end)
		if p ~= nil then
			any = true
			local lvl = levelOf(p, "Strength") or -1
			lvl = math.floor(tonumber(lvl) or -1)
			local base, delta, cur = 8, 1.0, -1
			pcall(function()
				local v = p:getMaxWeightBase(); if type(v) == "number" and v > 0 then base = v end
			end)
			pcall(function()
				local v = p:getMaxWeightDelta(); if type(v) == "number" and v > 0 then delta = v end
			end)
			pcall(function() cur = p:getMaxWeight() end)
			local native = math.floor(math.floor(base * engineWeightMod(lvl)) * delta)
			local lv10 = math.floor(math.floor(base * STR_LV10_MOD) * delta)
			local st = strState[pi]
			print(string.format(
				"[WB_W] player%d 力量=%d base=%d delta=%.2f | 当前=%.0f 引擎理论=%.0f 力量10级基准=%.0f 我们写入=%s",
				pi, lvl, base, delta, tonumber(cur) or -1, native, lv10,
				tostring(type(st) == "table" and st.write or "（未介入）")))
			if lvl > 10 then
				print(string.format("[WB_W]   ⇒ 力量>10：目标 = %.0f + (%d−10)×%d = %.0f",
					lv10, lvl, STR_PER_LEVEL, lv10 + (lvl - 10) * STR_PER_LEVEL))
			end
			local flvl = levelOf(p, "Fitness") or -1
			flvl = math.floor(tonumber(flvl) or -1)
			if flvl > 10 then
				print(string.format("[WB_W]   ⇒ 体格=%d >10：引擎体力回复系数=0（查表落空），已按 10 级系数 %.1f 逐帧补偿", flvl, FIT_REC_LV10))
			end
		end
	end
	if not any then
		print("[WB_W] 拿不到本地玩家（联机 server 侧属正常；本功能面向单机 / 主机玩家）")
	end
	return any
end

-- ★ 2026-10-16：每个玩家上一次「我们实际写进去的技能等级」（[playerNum][perkKey] = level）
--   只用于判断「引擎侧相对上次的净变化」是玩家升级还是词条数值变动，不落存档。
local appliedTgt = {}

-- 与当前手持状态对齐：多余的还原、需要的顶上、目标值不对的纠正
reconcilePerks = function(p)
	-- ★★ 2026-10-17 第十轮w（Stay With Me 报错 stack）：
	--   SWM 的换装链 dress → dressBody → wearSaved → restore(BridgeInventory)
	--   会逐个"恢复"存档里的物品，每恢复一件就触发一次 OnEquipPrimary，
	--   并把它的 player 原样转给所有监听者。第三方换装 mod 传进来的不保证是
	--   IsoPlayer（可能还没初始化完 / 可能是它自己的包装表）⇒ 下面的
	--   mdOf / p:getPlayerNum / equippedWeapons(p):getInventory() 一裸调就抛。
	--   本函数只对「世界里真实存在的玩家」有意义 ⇒ 先验型，不匹配直接返回。
	--   （OnHitZombie / AddXP 早就有同样的 instanceof 门槛，这里补上。）
	if p == nil then return end
	local isPlayer = false
	pcall(function() isPlayer = instanceof(p, "IsoPlayer") == true end)
	if not isPlayer then return end

	local pmd = mdOf(p)
	if pmd == nil then return end
	local active = decMap(pmd.WBRHT_ACTIVE)

	-- ★★ 2026-10-16 用户定案（最终版）：背挂优先、单选生效 ——
	--   「如果装备两个有词条的武器，只生效背上的，背上没有生效手持的，
	--     如果有玩家左手右手都拿，只生效右手的。」
	--   ⇒ DEF.equippedWeapons 现在至多返回 1 把（背挂带词条 > 手持带词条 > 空），
	--     技能词条 / 百分比词条 / 状态词条全部只吃这一把；左手副手永不生效。
	--   （want 归并保留累加写法 —— 列表至多 1 把时等价于单选）
	local want = {}
	local list = {}
	if type(DEF.equippedWeapons) == "function" then
		list = DEF.equippedWeapons(p)
	else
		-- 兜底：DEF 未加载时退回旧行为（只认主手）
		local okHand, hand = pcall(function() return p:getPrimaryHandItem() end)
		if okHand and hand ~= nil then list = { hand } end
	end
	for i = 1, #list do
		local w = list[i]
		if tracked(fullTypeOf(w)) then
			local b = bonusOf(w)
			for k, n in pairs(b) do
				want[k] = (want[k] or 0) + n
			end
		end
	end

	local dirty = false

	-- ★ 2026-10-16：记住「我们上次为这个玩家写了什么等级」，用来区分
	--   ① 引擎把等级抬高了（XP 升级 / 技能日志恢复）——要认账重定基准
	--   ② 词条数值本身变了（+3 → +2）——不是引擎行为，基准不能动
	--   （只用 base+n 当参照会把 ② 误判成 ①，曾把背挂 +3 换主手 +2 的场景算错）
	local pnum = 0
	pcall(function() pnum = p:getPlayerNum() end)
	if type(pnum) ~= "number" then pnum = 0 end
	local applied = appliedTgt[pnum]
	if type(applied) ~= "table" then applied = {}; appliedTgt[pnum] = applied end

	-- ① 先还掉不再需要的
	for k, base in pairs(active) do
		if want[k] == nil then
			setLevel(p, k, base)
			active[k] = nil
			applied[k] = nil
			dirty = true
			-- ★ 2026-10-16：还原留痕（排查「拿掉词条没还原」——没这行 = 还原根本没跑）
			print(string.format("[WB_RHT] perk %s restored to base %d (source removed)",
				tostring(k), base))
		end
	end

	-- ② 再应用 / 纠正
	for k, n in pairs(want) do
		local base = active[k]
		local cur = levelOf(p, k)
		if cur == nil then cur = 0 end
		if base == nil then
			base = cur
			active[k] = base
			dirty = true
		else
			-- 以「我们上次写进去的值」为参照算引擎侧的净变化
			local ref = applied[k]
			if ref == nil then ref = cur end      -- 本次会话没写过（刚读档）⇒ 不动基准
			if cur > ref then
				-- 引擎把等级抬高了 ⇒ 抬高那部分算玩家自己的，归入基准
				base = base + (cur - ref)
				active[k] = base
				dirty = true
				print(string.format("[WB_RHT] perk %s rebased to %d (engine %d > applied %d, affix %d)",
					tostring(k), base, cur, ref, n))
			elseif cur < ref and cur < base then
				-- 引擎侧真的掉级了（体格/力量长期不练会衰减，走 LoseLevel；
				-- 或技能日志死亡后把技能重置）⇒ 认账，
				-- 否则 reconcile 每 30 tick 会把引擎刚扣掉的等级又顶回去。
				base = cur
				active[k] = base
				dirty = true
			end
		end
		local target = base + n
		if cur ~= target then
			setLevel(p, k, target)
			-- ★ 诊断「有的词条没有效果」：每次实际顶等级都留痕，console 里能对出
			--   哪些词条应用了、哪些从没被应用（没这行 = 词条根本没进 bonusOf）
			print(string.format("[WB_RHT] perk %s -> %d (base %d + affix %d)", tostring(k), target, base, n))
		end
		applied[k] = target
	end

	if dirty then pmd.WBRHT_ACTIVE = encMap(active) end

	-- 力量突破 10 级后引擎查表掉 default（×0.8）⇒ 每轮对齐时把负重顶回去
	fixStrengthWeight(p)
end

-- 进游戏 / 读档时先把存档里可能被顶高的等级还原掉
local function restoreAll(p)
	local pmd = mdOf(p)
	if pmd == nil then return end
	local active = decMap(pmd.WBRHT_ACTIVE)
	local any = false
	for k, base in pairs(active) do
		setLevel(p, k, base)
		any = true
	end
	if any then
		print("[WB_RHT] restored perk levels from modData (save self-heal)")
	end
	pmd.WBRHT_ACTIVE = ""
	-- 还原后「上次写入值」作废，避免下一次 reconcile 拿旧参照误判引擎升级
	local pnum = 0
	pcall(function() pnum = p:getPlayerNum() end)
	if type(pnum) ~= "number" then pnum = 0 end
	appliedTgt[pnum] = nil
end

--------------------------------------------------------------------------
-- 事件
--------------------------------------------------------------------------

-- 命中：给僵尸打上"被这把刀打的"标记，用于死亡归因
safeEvent("OnHitZombie", function(zombie, wielder, bodyPart, weapon)
	pcall(function()
		if zombie == nil or wielder == nil then return end
		if not instanceof(wielder, "IsoPlayer") then return end
		if not instanceof(zombie, "IsoZombie") then return end
		-- ★ 只认【真实挥砍】：推搡 / 踩踏 / 擒抱时引擎给 `weapon` 传的是 Base.BareHands
		--   （反编译实证 IsoLivingCharacter.getAttackingWeapon()：
		--     isDoHandToHandAttack() = isDoShove()||isDoGrapple() ⇒ 直接 return bareHands，
		--     见 CombatManager.getWeapon → attackCollisionCheck → IsoMovingObject.Hit → OnHitZombie）。
		--   所以手里握着刀不能证明"这一下是用刀打的"，必须比对 weapon 参数，
		--   否则推搡也会给僵尸打上"被这把刀杀"的标记，白送击杀数。
		if weapon == nil then return end
		local wft = fullTypeOf(weapon)
		if wft == nil or not tracked(wft) then return end
		local hand = wielder:getPrimaryHandItem()
		if hand == nil or not tracked(fullTypeOf(hand)) then return end
		if fullTypeOf(hand) ~= wft then return end
		local md = mdOf(hand)
		if md == nil then return end
		local uid = ensureUid(hand, md)
		if uid == nil then return end
		local zmd = mdOf(zombie)
		if zmd ~= nil then
			zmd.WBRHT_KILLER = uid
			zmd.WBRHT_KT = getTimestampMs()
		end
		syncName(hand, md)
	end)
end)

safeEvent("OnZombieDead", function(zombie)
	if zombie == nil then return end
	pcall(function() creditFromZombie(zombie) end)
end)

-- 升级判定接管：用真实 XP 针对真实基线算等级，再钉回 base + 词条加成
local capWarned = {}   -- 诊断：本体 10 级硬闸提示，每个技能只打一次
safeEvent("AddXP", function(chr, perk, amount)
	pcall(function()
		if chr == nil or perk == nil then return end
		if not instanceof(chr, "IsoPlayer") then return end
		local pmd = mdOf(chr)
		if pmd == nil then return end
		local key = perkKeyOf(perk)
		if key == nil then return end
		local active = decMap(pmd.WBRHT_ACTIVE)
		local base = active[key]

		-- ★ 诊断②：「拿掉武器后好像不长经验」—— 本体对满级(10)技能有硬闸：
		--   XP.AddXP 开头 `if (getXP(perk) >= perk:getTotalXpForLevel(10) && amount >= 0) return;`
		--   （反编译实证）。这是本体行为：真到 10 级总经验后，加不加词条经验都不再涨。
		local xp0, need10 = nil, nil
		pcall(function() xp0 = chr:getXp():getXP(perk) end)
		pcall(function() need10 = perk:getTotalXpForLevel(10) end)
		if type(xp0) == "number" and type(need10) == "number" and xp0 >= need10 and not capWarned[key] then
			capWarned[key] = true
			print(string.format("[WB_RHT] XP %s: VANILLA CAP reached (xp %.0f >= need(10) %.0f) - engine will not add more XP for this perk",
				key, xp0, need10))
		end

		if base == nil then return end

		local xp = nil
		pcall(function() xp = chr:getXp():getXP(perk) end)
		if type(xp) ~= "number" then return end

		local changed = false
		local guard = 0
		while base < DEF.MAX_TRAIN_LEVEL and guard < 12 do
			guard = guard + 1
			local need = nil
			pcall(function() need = perk:getTotalXpForLevel(base + 1) end)
			if type(need) ~= "number" or xp < need then break end
			base = base + 1
			changed = true
		end
		if changed then
			active[key] = base
			pmd.WBRHT_ACTIVE = encMap(active)
			-- 诊断：这是【真实基线】升了一级（不是引擎那个被武器顶高的等级）。
			-- 玩家反馈「拿掉武器后技能等级没了也不长经验」——用这行核对经验到底走没走。
			local lv, need = nil, nil
			pcall(function() lv = chr:getPerkLevel(perk) end)
			pcall(function() need = perk:getTotalXpForLevel(base + 1) end)
			print(string.format("[WB_RHT] XP %s: real base -> %d (engine level %s, xp %.0f, next need %s)",
				key, base, tostring(lv), xp, tostring(need)))
		end
		reconcilePerks(chr)
	end)
end)

safeEvent("OnEquipPrimary", function(player, item)
	pcall(function() reconcilePerks(player) end)
end)
safeEvent("OnEquipSecondary", function(player, item)
	pcall(function() reconcilePerks(player) end)
end)

local function onPlayerReady(player)
	pcall(function()
		if player == nil then return end
		restoreAll(player)
		reconcilePerks(player)
	end)
end

safeEvent("OnGameStart", function() onPlayerReady(getSpecificPlayer(0)) end)
safeEvent("OnCreatePlayer", function(id, player) onPlayerReady(player) end)
safeEvent("OnPlayerDeath", function(player) pcall(function() restoreAll(player) end) end)

--------------------------------------------------------------------------
-- 周期扫描：uid、名字、自动修复、等级对齐
--------------------------------------------------------------------------

local function autoRepair(w, md, p)
	local ok, cond = pcall(function() return w:getCondition() end)
	if not ok or type(cond) ~= "number" then return end
	local maxc = 1
	pcall(function() maxc = w:getConditionMax() end)
	if type(maxc) ~= "number" or maxc <= 1 then return end
	if cond > 1 then return end
	local t = tierOfMd(md)
	local used = tonumber(md.WBRHT_REPAIRT)
	if type(used) == "number" and math.floor(used) == t then return end
	md.WBRHT_REPAIRT = t
	restoreNew(w, md)
	local key = "WB_RHT_repair"
	if fullTypeOf(w) ~= FULLTYPE then key = "WB_RHT_repair_any" end
	local txt = DEF.text(key)
	if txt == nil then txt = DEF.text("WB_RHT_repair") end
	if p ~= nil then halo(p, 255, 210, 120, txt) end
	print("[WB_RHT] auto repair at tier " .. tostring(t))
end

local function scanContainer(inv, p, depth)
	if inv == nil or depth > 2 then return end
	local ok, items = pcall(function() return inv:getItems() end)
	if not ok or items == nil then return end

	-- ★★ 2026-10-17：先取【快照】再遍历，别再 for i = 0, size-1 直接 get(i)。
	--   雷点：遍历途中我们自己就会改物品（rollSpawn 掷品阶 / restoreNew 重设属性 /
	--   syncName 改名）⇒ 容器一被改动，先前读到的 size 与 get(i) 就对不上，
	--   ArrayList.get 抛 IndexOutOfBounds。Kahlua 的 pcall 会把这个 Java 异常
	--   记进日志（就是玩家看到的那段 "dumping Lua stack trace" +
	--   WB_RingHiltTier.lua:1xxx）——不崩游戏，但每 30 tick 刷一次，看着像崩了。
	--   快照之后：容器再怎么变，也只是少扫/多扫一件，绝不会越界。
	local n = 0
	local okn = pcall(function() n = items:size() end)
	if not okn or type(n) ~= "number" or n <= 0 then return end
	if n > 4096 then n = 4096 end        -- 防御荒谬值（正常背包/箱子远小于此）

	local list = {}
	for i = 0, n - 1 do
		local it = nil
		pcall(function() it = items:get(i) end)
		if it ~= nil then list[#list + 1] = it end
	end

	for k = 1, #list do
		local it = list[k]
		if tracked(fullTypeOf(it)) then
			local md = mdOf(it)
			if md ~= nil then
				-- ★ 第一次见到的「新武器」（掉落/锻造/产出，无击杀无品阶无词条）
				--   ⇒ 当场掷随机品阶 + 随机词条。掷过就打标记，永不重掷。
				if isFreshWeapon(md) then rollSpawn(it, md, p) end
				ensureUid(it, md)
				-- 首次拿到手：按击杀数对齐品阶
				local t = DEF.tierOfKills(killsOf(md))
				if t > tierOfMd(md) then
					md.WBRHT_TIER = t
					restoreNew(it, md)
				end
				syncName(it, md)
				-- 读档后补套「永不磨损」（条件几率是实例字段，不保证存档还原）
				if hasUnbreak(md) then applyNoBreak(it) end
				autoRepair(it, md, p)
			end
		end
		local sub = nil
		-- ★ B42 里 `getInventory()` 只有 InventoryContainer（背包一类）才有，
		--   普通 InventoryItem 上调用会抛 "Object tried to call nil"，而且 pcall 兜不住，
		--   会每 30 tick 刷一次报错。必须先判断类型（同 client/WB_Xiyou.lua 的写法）。
		if instanceof(it, "InventoryContainer") then
			pcall(function() sub = it:getInventory() end)
		end
		if sub ~= nil then scanContainer(sub, p, depth + 1) end
	end
end

local tickAcc = 0
-- ★★ 2026-10-16 修复「拿掉力量词条后负重没还原」：
--   原版没有 OnUnequip 事件 —— 摘下武器 / 收进背包 / 扔地上都不触发 OnEquip*，
--   还原原来只能靠 30 tick 兜底扫描；而那条扫描里 scanContainer 和 reconcilePerks
--   共用一个 pcall，扫描一抛错还原就被连坐跳过。
--   ① 每 tick 监视「生效武器集合」签名（主手 ∪ 背挂，与词条同一判据），一变立刻 reconcile；
--   ② 兜底扫描拆成独立 pcall，扫描抛错不再连坐还原。
local lastEquipSig = {}

-- 当前「生效中」的武器集合签名（与 reconcilePerks / WB_StatAffix 同一判据）
local function equipSignature(p)
	local parts = {}
	if type(DEF.equippedWeapons) == "function" then
		local list = DEF.equippedWeapons(p)
		for i = 1, #list do
			local k = "-"
			if type(DEF.itemKeyOf) == "function" then k = tostring(DEF.itemKeyOf(list[i])) end
			parts[#parts + 1] = k
		end
	end
	return table.concat(parts, ",")
end

-- ★★ 2026-10-17 第十轮v：负重直写不再每帧无脑写。
--   引擎（BodyDamage.UpdateStrength）每帧用 getWeightMod() 重算 maxWeight，
--   但只有【引擎值变化时】才会覆盖我们写进去的数 —— 力量等级不变 ⇒ 引擎每帧
--   算出来的 raw 是同一个数，只要它已经被我们盖过就不会再变。
--   所以：
--     · 力量等级变化（加点 / 掉级 / 沙盒改）⇒ 当帧立刻写
--     · 等级不变 ⇒ 每 WEIGHT_VERIFY_TICKS 帧校验一次（受伤惩罚变动、读档、
--       其它 mod 改 maxWeight 都能在 ≤8 帧内修正回来，人眼无感）
--   ★ 别改成「只在事件里写」：原版没有「力量等级变化」事件，
--     getPerkLevel 每帧比对一个整数就是最便宜的变化检测。
local WEIGHT_VERIFY_TICKS = 8
local weightLevelAcc = 0
local lastStrengthLvl = {}

-- 读档 / 换人后清空等级快照 ⇒ 下一帧走「等级变了」分支强制重写一次
if Events.OnGameStart ~= nil then
	pcall(function()
		safeEvent("OnGameStart", function()
			lastStrengthLvl = {}
			weightLevelAcc = WEIGHT_VERIFY_TICKS
		end)
	end)
end

safeEvent("OnTick", function()
	if fitDiagTicks > 0 then fitDiagTicks = fitDiagTicks - 1 end

	-- 技能日志屏蔽 / UCWF 即时重算：每 30 tick 探一次（允许对方 mod 后加载）
	carryAcc = carryAcc + 1
	local doSlow = (carryAcc >= 30)
	if doSlow then carryAcc = 0 end

	weightLevelAcc = weightLevelAcc + 1
	local doVerify = (weightLevelAcc >= WEIGHT_VERIFY_TICKS)
	if doVerify then weightLevelAcc = 0 end

	pcall(function()
		for pi = 0, 3 do
			local p = nil
			pcall(function() p = getSpecificPlayer(pi) end)
			if p ~= nil and not p:isDead() then
				-- 力量等级变了 ⇒ 当帧立即写；没变 ⇒ 只在 doVerify 帧写
				local lv = levelOf(p, "Strength")
				if type(lv) ~= "number" then lv = 0 end
				lv = math.floor(lv)
				local lvChanged = (lastStrengthLvl[pi] ~= lv)
				if lvChanged then lastStrengthLvl[pi] = lv end
				if lvChanged or doVerify then
					fixStrengthWeight(p)
					-- ★★ 力量 >10 必须【连写两帧】：
					--   引擎 UpdateStrength 每帧先按当前等级重算 maxWeight（>10 落空 ⇒ ×0.8），
					--   然后调我们的修正。首帧修正值是按「引擎当前值」推断 raw 算出来的，
					--   若前一帧刚被引擎重置过，raw 推断会偏（实测写成 6）。
					--   第二帧引擎值已经稳定（= 上帧我们写的 22），raw 推断正确 ⇒ 覆盖成 22。
					--   只对 >10 做（≤10 是还原路径，幂等，多写一次没意义）。
					if lv > 10 then
						fixStrengthWeight(p)
					end
				end
				-- 体力补偿是「每帧按当前状态补一笔」，跳帧会直接少回复 ⇒ 保持每帧
				fixFitnessRecovery(p)   -- 体格>10：补回引擎查表落空的体力回复（见函数头注释）
				if doSlow then
					installJournalShield()   -- 让技能日志别收录词条顶上去的技能
					syncCarryWeight(p)       -- 特质/力量一变 ⇒ 请求 UCWF 立刻重算负重
				end
				-- 生效武器集合一变（装备 / 摘下 / 转移）⇒ 下一帧立刻对齐技能等级
				local sig = equipSignature(p)
				if sig ~= lastEquipSig[pi] then
					lastEquipSig[pi] = sig
					reconcilePerks(p)
				end
			end
		end
	end)
	tickAcc = tickAcc + 1
	if tickAcc < SWEEP_TICKS then return end
	tickAcc = 0
	for pi = 0, 3 do
		pcall(function()
			local p = nil
			pcall(function() p = getSpecificPlayer(pi) end)
			if p ~= nil and not p:isDead() then
				pcall(function() scanContainer(p:getInventory(), p, 0) end)  -- ★ 单独 pcall，别连坐
				reconcilePerks(p)
				lastEquipSig[pi] = equipSignature(p)
			end
		end)
	end
end)

--------------------------------------------------------------------------
-- ★ 世界容器生成战利品时也掷（房间里刚刷出来的箱子：手里的武器品阶当场就定）
--   好处：容器里的受管武器在【看】的时候就已经是最终品阶/词条（tooltip 直接对）；
--   玩家背包那条扫描（scanContainer）负责兜底：拾取、锻造、配方产出都跑不掉。
--   事件签名同本体 server/Items/LootLog.lua：OnFillContainer(roomName, containerType, itemContainer)
--------------------------------------------------------------------------
safeEvent("OnFillContainer", function(roomName, containerType, itemContainer)
	pcall(function()
		if itemContainer == nil then return end
		-- ★★ 42.21 实测修复（2026-10-17）：ItemPickerJava.doRollItemInternal 触发本事件时
		--   传的是 ItemPickerJava$ItemPickerContainer（roll 结果桶，字节码实证全类只有
		--   <init>/compact 两个方法，没有 getItems）。Kahlua 的 pcall 抓不住
		--   「调不存在的 Java 方法」这种 Java 级异常 ⇒ 必须先 instanceof 验类型再调，
		--   不能靠 pcall。IsoChunk / BaseVehicle / ItemSpawner 的触发点仍传真容器 ⇒ 正常走。
		local isRealContainer = false
		pcall(function()
			isRealContainer = instanceof(itemContainer, "zombie.inventory.ItemContainer") == true
		end)
		if not isRealContainer then return end
		local SP = DEF.SPAWN
		if type(SP) ~= "table" or SP.enabled == false then return end
		if not effectsOn() then return end
		local items = itemContainer:getItems()
		if items == nil then return end
		local n = items:size()
		for i = 0, n - 1 do
			local it = items:get(i)
			if it ~= nil and tracked(fullTypeOf(it)) then
				local md = mdOf(it)
				if md ~= nil and isFreshWeapon(md) then
					rollSpawn(it, md, nil)
					ensureUid(it, md)
				end
			end
		end
	end)
end)

--------------------------------------------------------------------------
-- ★ 调试入口（只为测试进阶流程；发布时把 DEF.DEBUG_API 置 false 即可整块失效）
--   和真实击杀走的是同一条路：加击杀数 → checkUpgrade（进阶 + 抽词条 + 弹提示）
--   → syncName。所以按出来的效果 = 真打出来的效果。
--   调用方：client/WB_RHT_Debug.lua（按键触发，见该文件顶部说明）。
--------------------------------------------------------------------------
if DEF.DEBUG_API then
	-- 给「主手那把受管的武器」加 n 个击杀；返回一行诊断文本
	function DEF.debugAddKills(n, reset)
		local out = "no player"
		pcall(function()
			local p = getSpecificPlayer(0)
			if p == nil or p:isDead() then return end
			local w = p:getPrimaryHandItem()
			if w == nil or not tracked(fullTypeOf(w)) then
				out = "primary hand is not a tracked weapon"
				return
			end
			local md = mdOf(w)
			if md == nil then out = "no modData"; return end
			ensureUid(w, md)
			if reset then
				md.WBRHT_KILLS = 0
				md.WBRHT_TIER = 0
				md.WBRHT_AFFIX = ""
				md.WBRHT_REPAIRT = nil
				-- 标记成"已掷过"：F9 得到的是干净的 优秀 起手武器（专门用来测进阶流程），
				-- 不会被随机生成流程立刻改成高品阶。想测随机品阶请用 debugReroll()。
				md.WBRHT_ROLLED = 1
				restoreNew(w, md)
				-- ★ 2026-10-15：清零后立刻对账一次，被顶上去的 perk 等级马上还原，
				--   不必等 OnTick 的 30 tick 兜底（否则按完看不出变化，像是"没作用"）。
				if p ~= nil then reconcilePerks(p) end
				out = string.format("RESET %s -> kills=0 tier=0 affix=''",
					tostring(fullTypeOf(w)))
				return
			end
			n = tonumber(n) or 50
			n = math.floor(n)
			if n < 0 then n = 0 end
			md.WBRHT_KILLS = killsOf(md) + n
			checkUpgrade(w, md, p)
			syncName(w, md)
			out = string.format("%s +%d -> kills=%d tier=%d affix='%s'",
				tostring(fullTypeOf(w)), n, killsOf(md), tierOfMd(md),
				tostring(md.WBRHT_AFFIX))
		end)
		return out
	end

	-- 把手里这把武器【重新掷一次随机生成】（掉落/锻造那套随机品阶 + 随机词条）
	function DEF.debugReroll()
		local out = "no player"
		pcall(function()
			local p = getSpecificPlayer(0)
			if p == nil or p:isDead() then return end
			local w = p:getPrimaryHandItem()
			if w == nil or not tracked(fullTypeOf(w)) then
				out = "primary hand is not a tracked weapon"
				return
			end
			local md = mdOf(w)
			if md == nil then out = "no modData"; return end
			md.WBRHT_KILLS = 0
			md.WBRHT_TIER = 0
			md.WBRHT_AFFIX = ""
			md.WBRHT_REPAIRT = nil
			md.WBRHT_ROLLED = nil
			rollSpawn(w, md, p)
			out = string.format("REROLL %s -> tier=%d affix='%s'",
				tostring(fullTypeOf(w)), tierOfMd(md), tostring(md.WBRHT_AFFIX))
		end)
		return out
	end
end

print("[WB_RHT] server module loaded (" .. FULLTYPE .. ", thresholds "
	.. DEF.TIERS[2].kills .. "/" .. DEF.TIERS[3].kills .. "/" .. DEF.TIERS[4].kills .. "/"
	.. DEF.TIERS[5].kills .. "/" .. DEF.TIERS[6].kills .. ")")
