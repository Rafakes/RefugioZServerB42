--[[--------------------------------------------------------------------------
  柳溪镇 Willowbrook Bastion!  ——  物品提示框上色
        武器名 = 紫色（剥掉 "(染血)" 等括号后缀——原版正文里本来就有「染血:」状态行）
        特效文字 = 传说橙，其中的【数字】= 金色 + 下划线
        一句话介绍（不以 [ 开头的行）= 粉色
  --------------------------------------------------------------------------
  为什么不能直接用颜色标签？（全部来自 projectzomboid.jar 反编译，别改回去）
    物品提示框走 Lua `ISToolTipInv` → `self.item:DoTooltip(self.tooltip)` →
    Java `InventoryItem.DoTooltipEmbedded`：
      名字行   DrawText(font, 名字, padLeft, padTop, 1.0,1.0,0.7,1.0)  ← 颜色写死
      正文行   layout.addItem():setLabel(getText(getTooltip()), 1,1,0.7,1) ← 颜色写死
    `ObjectTooltip.DrawText` 只是把参数透传给 `UIElement.DrawText` →
    `TextManager.DrawString` 纯色逐字绘制，`<RGB:>` 和 `[col:]` 两条富文本管线都不参与。
    而且 Java 建 layout → 画 → 释放全在一个调用里，中间没有 Lua 插入点。

  做法：接管 `ISToolTipInv.render`（复刻原版函数体），
        ① `item:setName("")` + `item:setTooltip(nil)` 藏掉原版的名字与特效文字
        ② 原版 `DoTooltip` 照画耐久/重量/配件等
        ③ 自己用 `tooltip:DrawText(font, 文字, x, y, r,g,b,a)` 在原位重画。

  ★★★ 五个关键坑（都踩过，别改回去） ★★★
  1) 名字绝不能用 `item:getName()` 取！`getName(IsoPlayer)` 是
     `this.name` 末尾经 `IGUI_ClothingNaming = "%2 (%1)"` 拼上 染血/破损/磨损/钝/激活
     的**派生字符串**。把它写回 setName 会【每帧追加一层括号后缀】→ 截图里刷屏的
     "(染血)(染血)(染血)…" 就是这么来的。必须用 `item:getDisplayName()`
     （字节码只有一行：`return this.name`，即原始字段，无任何后缀）。
  2) 坐标【不要读 `tooltip.padLeft` 等 Java 字段】！字段虽声明为 public，但 Lua 侧
     实测读到 nil（截图实证：自绘文字全部塌到 x=0、名字画到提示框外面）。
     改为自己按 Java `ObjectTooltip.checkFont()` 的同一算法算：
         w = MeasureStringX(font, "0")
         padLeft = padRight = w ;  padTop = padBottom = w / 2
     名字行与正文 layout.render 用的 x 都是这个 w，所以用它必然对齐。
     ⇒ 也绝对不要自己调 `beginLayout()`（会把实例 pad* 复位，且我们根本不用 Layout）。
  3) 行高：`LayoutItem.calcSizes` 里 `height = 行数 × ObjectTooltip.lineSpacing`，
     换行按字符 10（\n）数。lineSpacing = 字体 getLineHeight()，两者取大者保险。
  4) 剥后缀不要按翻译词条逐个对！原版把**所有**状态后缀包在同一层括号里
     （`"%2 (%1)"`），所以按「结尾括号组」剥即可，还能顺带治好旧版刷屏污染的存档名。
     只对 RECOLOR_LIST 里的武器调用，这些名字本体不含括号，安全。
  5) 名字行【不能靠 setName("") 藏】！反编译实证：
     `DoTooltip(tt)` → `DoTooltipEmbedded(tt, null, 0)`，名字行画在 (padLeft, padTop)，
     内容 = `getName(chr)`；而 `getName(IsoPlayer)` 用 isBloody() 等**状态**拼后缀，
     就算 name="" 也会画出 "(染血)" ⇒ 截图里紫色名字和原版 "(染血)" 两层叠加。
     正解：**不藏名字**，让原版把「名字 (后缀)」整行画出来，我们用紫色在
     【同一坐标】盖画名字本体（同字体同坐标，逐像素盖住），后缀保持原版颜色
     跟在名字后面 —— 谁也不挡谁。

  数字金色：`LayoutItem.setLabel` 一口气画整串、只有一个颜色，要给数字单独上色
  只能自己拆段 —— 把每行按「数字段 / 非数字段」切开（% . 也算数字字符，让
  "10%" "0.5" 保持完整），逐段推进 x 画，段宽用 `getTextManager():MeasureStringX`。

  数字下划线：`ObjectTooltip extends UIElement`，继承 `DrawTextureScaledColor(tex,x,y,w,h,r,g,b,a)`
  （ISUIElement:drawRect 内部就是调它，第一个参数传 nil 画纯色块），用 1px 高的色块当下划线。
  ★ 它【没有】measureOnly 保护（DrawText 有，DrawTextureScaledColor 没有），
    所以必须自己传标志：测量遍不画，绘制遍才画。

  一句话介绍 = Tooltip 文本里【不以 [ 开头】的行（如「圣光不灭 灰烬重生」「铸为龙雀 以耀大夏之威」），
  画成粉色；[技能名]： 开头的行才是特效行（橙）。这样咸鱼/彩蛋枪这种整段都是介绍的也自然全粉。
--------------------------------------------------------------------------]]

if WB_TOOLTIP_COLORS_LOADED then return end
WB_TOOLTIP_COLORS_LOADED = true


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

-- 颜色（0~1 浮点）
local EFFECT_RGB = { 1.00, 0.50, 0.00 }   -- 特效文字：传说橙 #FF8000
local NAME_RGB   = { 0.72, 0.45, 1.00 }   -- 武器名：  紫色   #B873FF
local NUM_RGB    = { 1.00, 0.84, 0.00 }   -- 数字：    金色   #FFD700
local INTRO_RGB  = { 1.00, 0.60, 0.80 }   -- 一句话介绍：粉色 #FF99CC
local AFFIX_RGB  = { 0.45, 0.85, 1.00 }   -- 随机词条行：冰蓝 #73D9FF

-- 下划线（贴在数字底下的一条 1px 色块）
local UNDERLINE_H = 1
local UNDERLINE_GAP = 2    -- 距行底的距离（y + 行高 - GAP 处）

-- 一句话介绍（粉）／特效行（橙）的判别：特效行以 [ 开头（半角/全角都认）
local function isEffectLine(line)
	if type(line) ~= "string" then return false end
	if line:sub(1, 1) == "[" then return true end
	if line:sub(1, #"［") == "［" then return true end
	return false
end

-- 微调：给所有自绘文字整体加的横向偏移（正常情况 0 就能对齐，需要时再调）
local LEFT_NUDGE = 0

-- 需要上色的物品（fullType）。增减改这里。
local RECOLOR_LIST = {
	-- 冷兵器
	"Base.Tangdao",                 -- 唐刀
	"Base.Liuyedao",                -- 柳叶刀
	"Base.Miaodao",                 -- 苗刀
	"Base.Daxialongque",            -- 大夏龙雀
	"Base.HanHuanshoudao",          -- 汉环首刀
	"Base.Yuchangjian",             -- 鱼肠剑
	"Base.Taishanbaohuan",          -- 八面汉剑
	"Base.Modao",                   -- 陌刀
	"Base.Zhanmadao",               -- 斩马刀
	"Base.Zilongchangqiang",        -- 子龙枪
	"Base.Mashuo",                  -- 马槊
	"Base.Ashbringer",              -- 灰烬使者
	"Base.Maiduo`s Spear",          -- 麦朵之枪
	"Base.Epoxy Fiberglass Stick",  -- 环氧玻纤棍
	"Base.Hanjian",                 -- 秦皇剑
	"Base.WB_SaltyFish",            -- 咸鱼
	-- 西游四件
	"Base.Jingubang",
	"Base.Jiuchidingpa",
	"Base.Xiangmozhang",
	"Base.Jiasha",
	-- 枪械
	"Base.West2Asnape Rifle",
	"Base.Type 97-1 Pump Shotgun",
	"Base.NP4292G",
	"Base.QBZ192",
	"Base.WB_LaserGun",
	"Base.WB_ChickenGun",
	-- 枪械配件
	"Base.WB_Suppressor92",
	"Base.WB_Suppressor192",
	"Base.WB_SuppressorShotgun",
	"Base.WB_SuppressorCloth",
	"Base.WB_Scope8x",
}

local RECOLOR = {}
for i = 1, #RECOLOR_LIST do RECOLOR[RECOLOR_LIST[i]] = true end

--------------------------------------------------------------------------
-- 名字：取原始名 + 剥掉括号后缀（含历史污染的叠加层）
--------------------------------------------------------------------------

-- 从后往前找子串（纯字节比较，不用 pattern，避免 Kahlua 实现差异）
local function rfindSub(s, pat)
	local n = #pat
	if n == 0 or #s < n then return nil end
	for i = #s - n + 1, 1, -1 do
		if s:sub(i, i + n - 1) == pat then return i end
	end
	return nil
end

local function rtrim(s)
	return (s:gsub("[ \t]+$", ""))
end

-- ★ 剥掉结尾的「名字 (后缀)」括号组（可叠加多层，兼收全角括号）。
--   原版 getName(IsoPlayer) 末尾用 IGUI_ClothingNaming = "%2 (%1)" 拼，
--   所有状态后缀都在同一层括号里 ⇒ 按结尾括号组剥即可，不必逐个翻译词条对。
--   只对 RECOLOR_LIST 的武器调用，这些名字本体不含括号，安全。
local function stripDescriptors(s)
	if type(s) ~= "string" then return nil end
	local PARENS = { { "(", ")" }, { "（", "）" } }
	for _ = 1, 256 do
		local hit = false
		for k = 1, #PARENS do
			local openC, closeC = PARENS[k][1], PARENS[k][2]
			if #s > #closeC and s:sub(#s - #closeC + 1) == closeC then
				local open = rfindSub(s, openC)
				if open and open >= 2 then
					s = rtrim(s:sub(1, open - 1))
					hit = true
					break
				end
			end
		end
		if not hit then break end
	end
	return s
end

-- 该物品是不是「带品阶的武器」：汉环首刀 + 4 把地图武器
--   （判据与 server/WB_RingHiltTier.lua 的 tracked() 一致）
local function isTiered(ft)
	if WB_RHT == nil or type(ft) ~= "string" then return false end
	if ft == WB_RHT.FULLTYPE then return true end
	return WB_RHT.profileOf ~= nil and WB_RHT.profileOf(ft) ~= nil
end

-- 原始名 + 品阶。顺手把被旧版 bug 刷屏污染的名字治回去。
-- ★ 品阶后缀「（精良）」属于名字本体（不是状态后缀），剥出来后要**原样写回去**，
--   否则每帧都把品阶洗掉、服务端又写回来，两边来回打架。
-- ★ V2（2026-10-14）：cleanName 已改为「先剥品阶再剥状态」，且会剥「已关闭·」前缀，
--   所以这里对**品阶武器**统一按 (名字 + 品阶) 重建；其它武器只在剥完不一样时才治。
local function baseName(item)
	local ft = nil
	pcall(function() ft = item:getFullType() end)
	local ok, n = pcall(function() return item:getDisplayName() end)
	if not ok or type(n) ~= "string" or n == "" then return nil, 0 end
	local clean, tier = nil, 0
	if WB_RHT ~= nil and WB_RHT.cleanName ~= nil then
		clean, tier = WB_RHT.cleanName(n)
	else
		clean = stripDescriptors(n)
	end
	-- ★ 品阶武器的本体名以【物品脚本名】为准（WB_RHT.canonicalName）：
	--   名字字段被反复 setName 后会残留看不见的垃圾字符（存档实测 customName
	--   尾部粘了 \x08 / U+FFFD / "o" / \t），只靠"剥后缀"治不干净。用脚本名
	--   当基准，setName 一次就彻底治回去。
	if isTiered(ft) and WB_RHT ~= nil and WB_RHT.canonicalName ~= nil then
		local canon = WB_RHT.canonicalName(item)
		if type(canon) == "string" and canon ~= "" then clean = canon end
	end
	if type(clean) ~= "string" or clean == "" then return nil, 0 end
	if type(tier) ~= "number" then tier = 0 end
	local want = clean
	if isTiered(ft) and WB_RHT.displayName ~= nil then
		want = WB_RHT.displayName(clean, tier) or clean
		-- ★ 2026-10-17：名字不再带「已关闭·」前缀（服务端已去掉）；
		--   旧存档名字里的前缀在这里被自然洗掉（want 不含前缀 ⇒ setName 治回），
		--   cleanName 内部的剥前缀逻辑保留，负责把旧前缀从本体名里剥干净。
	end
	if want ~= n then
		pcall(function() item:setName(want) end)   -- 治好存档里已被刷屏的名字
		if DEBUG then print("[WB_TooltipColors] healed name: " .. n .. " -> " .. want) end
	end
	return clean, tier
end

--------------------------------------------------------------------------
-- 文本工具
--------------------------------------------------------------------------

-- Java 侧走 Translator.getText(key, new Object[0]) = String.format（%% -> %）。
-- Lua 的 getText 未必格式化，补一次替换（没有 %% 时是空操作，两种情况都对）。
local function textOf(key)
	if type(key) ~= "string" or key == "" then return nil end
	local ok, s = pcall(getText, key)
	if not ok or type(s) ~= "string" or s == "" then return nil end
	s = s:gsub("%%%%", "%%")
	return s
end

-- 随机词条行：以 '*'（ASCII 星标，见 WB_RingHiltTier_Def.stars）或旧的 ★/⭐ 开头
--   （★/⭐ 是历史兼容：B42 中文字体没有这两个字形，新词条已改用 '*'）
local function isAffixLine(line)
	if type(line) ~= "string" then return false end
	if line:sub(1, 1) == "*" then return true end
	if line:sub(1, #"★") == "★" then return true end
	if line:sub(1, #"⭐") == "⭐" then return true end
	return false
end

-- ★ 星级分色（2026-10-15 用户要求「颜色能变更好」）：
--   数一下行首 '*' 的个数 —— 1★=冰蓝 / 2★=紫 / 3★=金；旧的 ★/⭐ 行按 1★ 处理
local AFFIX1_RGB = { 0.45, 0.85, 1.00 }   -- 1星：冰蓝 #73D9FF
local AFFIX2_RGB = { 0.78, 0.49, 1.00 }   -- 2星：紫   #C77DFF
local AFFIX3_RGB = { 1.00, 0.82, 0.30 }   -- 3星：金   #FFD24D

local function affixBase(line)
	local n, s = 0, line
	while s:sub(1, 1) == "*" do n = n + 1; s = s:sub(2) end
	if n == 0 then
		if line:sub(1, #"★") == "★" then n = 1 end
		if line:sub(1, #"⭐") == "⭐" then n = 1 end
	end
	if n >= 3 then return AFFIX3_RGB end
	if n == 2 then return AFFIX2_RGB end
	return AFFIX1_RGB
end

local function fontOf(tooltip)
	local ok, f = pcall(function() return tooltip:getFont() end)
	if ok and f ~= nil then return f end
	return UIFont.Small
end

local function lineH(tooltip, font)
	local h = 15
	pcall(function()
		local v = getTextManager():getFontFromEnum(font):getLineHeight()
		if type(v) == "number" and v > 8 then h = v end
	end)
	pcall(function()
		local v = tooltip:getLineSpacing()
		if type(v) == "number" and v > h then h = v end
	end)
	return h
end

local function textW(font, s)
	if s == "" then return 0 end
	local ok, w = pcall(function() return getTextManager():MeasureStringX(font, s) end)
	if ok and type(w) == "number" then return w end
	return 0
end

-- 按 \n 拆行
local function splitLines(s)
	s = s:gsub("\r\n", "\n")
	local lines, a = {}, 1
	while true do
		local b = s:find("\n", a, true)
		if not b then
			lines[#lines + 1] = s:sub(a)
			break
		end
		lines[#lines + 1] = s:sub(a, b - 1)
		a = b + 1
	end
	return lines
end

-- 数字字符（% 和 . 跟数字算一段，保证 "10%" "0.5" 不被拆开）
local function isNumByte(c)
	return (c >= "0" and c <= "9") or c == "%" or c == "."
end

-- 把一行拆成 { {t=文字, num=是否数字}, ... }
local function splitRuns(s)
	local runs, i, n = {}, 1, #s
	while i <= n do
		local num = isNumByte(s:sub(i, i))
		local j = i
		while j <= n and isNumByte(s:sub(j, j)) == num do j = j + 1 end
		runs[#runs + 1] = { t = s:sub(i, j - 1), num = num }
		i = j
	end
	return runs
end

--------------------------------------------------------------------------
-- 自动折行（2026-10-15：[先登] 那种长行一行拉满整屏，必须折）
--------------------------------------------------------------------------

-- 折行目标宽度（2026-10-15 v4）：400 还嫌长，再往前收 4 个中文字符 ≈ 340（下限 240）
local function maxTextW()
	local ok, w = pcall(function() return getCore():getScreenWidth() end)
	if ok and type(w) == "number" and w > 0 then
		return math.max(240, math.min(340, math.floor(w * 0.28)))
	end
	return 340
end

-- 按 UTF-8 字符切（Kahlua 的 string.sub 是按字节，多字节中文必须手动按头字节切）
local function utf8Chars(s)
	local out, i, n = {}, 1, #s
	while i <= n do
		local b = s:byte(i)
		local len = 1
		if b >= 0xF0 then len = 4 elseif b >= 0xE0 then len = 3 elseif b >= 0xC0 then len = 2 end
		if i + len - 1 > n then len = 1 end
		out[#out + 1] = s:sub(i, i + len - 1)
		i = i + len
	end
	return out
end

-- token 化：连续「数字/%/.」合成一段（保证 4800、99% 不被从中间折断），其余每字符一段
local function tokenize(s)
	local chars = utf8Chars(s)
	local toks, i = {}, 1
	while i <= #chars do
		if isNumByte(chars[i]) then
			local j = i
			while j <= #chars and isNumByte(chars[j]) do j = j + 1 end
			local buf = {}
			for k = i, j - 1 do buf[#buf + 1] = chars[k] end
			toks[#toks + 1] = table.concat(buf)
			i = j
		else
			toks[#toks + 1] = chars[i]
			i = i + 1
		end
	end
	return toks
end

-- 把一行按宽度折成多个物理行（中文逐字断行；行首 token 永远保留，避免死循环）
local function wrapLine(font, line, maxW)
	if type(line) ~= "string" or line == "" then return { line } end
	if textW(font, line) <= maxW then return { line } end
	local toks = tokenize(line)
	local out, cur, curW = {}, "", 0
	for k = 1, #toks do
		local t = toks[k]
		local tw = textW(font, t)
		if cur ~= "" and curW + tw > maxW then
			out[#out + 1] = cur
			cur, curW = t, tw
		else
			cur = cur .. t
			curW = curW + tw
		end
	end
	if cur ~= "" then out[#out + 1] = cur end
	if #out == 0 then out[1] = line end
	return out
end

--------------------------------------------------------------------------
-- 坐标：按 ObjectTooltip.checkFont() 的算法自己算，不读 Java 字段
--------------------------------------------------------------------------

-- 反编译实证（zombie/ui/ObjectTooltip）：
--   checkFont()   → w = MeasureStringX(font, "0")
--                   staticPadLeft = staticPadRight = w
--                   staticPadTop  = staticPadBottom = w / 2
--   beginLayout() → 把 staticPad* 拷进实例 pad*
--   名字行与正文 layout.render 的 x 都是它 ⇒ 用 w 必然与原版对齐。
--   （实例字段虽是 public，但 Lua 侧实测读到 nil，不能依赖。）
local function padsOf(tooltip, font)
	local w = 9
	local ok, v = pcall(function() return getTextManager():MeasureStringX(font, "0") end)
	if ok and type(v) == "number" and v > 0 then w = v end
	local half = math.floor(w / 2)
	return w, half, w, half      -- padL, padT, padR, padB
end

--------------------------------------------------------------------------
-- 上色绘制
--------------------------------------------------------------------------

local function drawColored(tooltip, name, nameRGB, text, measure)
	local font = fontOf(tooltip)
	local padL, padT, padR, padB = padsOf(tooltip, font)
	padL = padL + LEFT_NUDGE
	local lh = lineH(tooltip, font)

	local function grow(w)
		local want = padL + w + padR
		if want > (tonumber(tooltip:getWidth()) or 0) then
			tooltip:setWidth(want)
		end
	end

	-- ① 名字：原版把它画在 (padLeft, padTop)，我们在【同一坐标】用同字体盖画名字本体，
	--    原版的「 (染血)」等后缀留在原色、跟在名字后面（见文件头第 5 条）
	--    颜色 = 品阶色（汉环首刀）；其它武器仍是紫色 NAME_RGB。
	if name then
		local c = nameRGB or NAME_RGB
		tooltip:DrawText(font, name, padL, padT, c[1], c[2], c[3], 1)
		grow(textW(font, name))
	end

	-- ② 特效文字：原版把它放在 layout 的最后一项，所以接在内容底部
	--    ★ 一句话介绍（不以 [ 开头的行）= 粉色；[技能名]： 开头的特效行 = 橙色
	--    ★ 数字 = 金色 + 下划线；下划线用 DrawTextureScaledColor 画 1px 色块，
	--      它没有 measureOnly 保护 ⇒ 测量遍(measure=true)必须跳过
	if text then
		local y = (tonumber(tooltip:getHeight()) or 0) - padB
		local maxW = maxTextW()
		local lines = splitLines(text)
		for i = 1, #lines do
			local base = INTRO_RGB
			if isEffectLine(lines[i]) then base = EFFECT_RGB
			elseif isAffixLine(lines[i]) then base = affixBase(lines[i]) end
			-- ★ 自动折行：超宽的行按 maxW 折成多个物理行（测量遍/绘制遍结果一致）
			local phys = wrapLine(font, lines[i], maxW)
			for p = 1, #phys do
				local runs = splitRuns(phys[p])
				local w = 0
				for k = 1, #runs do
					local r = runs[k]
					local c = r.num and NUM_RGB or base
					tooltip:DrawText(font, r.t, padL + w, y, c[1], c[2], c[3], 1)
					local rw = textW(font, r.t)
					if r.num and not measure and rw > 0 then
						pcall(function()
							tooltip:DrawTextureScaledColor(nil, padL + w, y + lh - UNDERLINE_GAP,
								rw, UNDERLINE_H, c[1], c[2], c[3], 1)
						end)
					end
					w = w + rw
				end
				grow(w)
				y = y + lh
			end
		end
		tooltip:setHeight(y + padB)
	end
end

--------------------------------------------------------------------------
-- 钩子
--------------------------------------------------------------------------

-- 藏 / 还原正文（Tooltip=）。
-- ★ 名字【不再藏】！setName("") 并不能让原版名字行消失——getName(IsoPlayer) 仍会用
--   isBloody() 等状态拼出 "(染血)" 画在原位（截图实证：和紫色名字两层叠加）。
--   正解 = 让原版把「名字 (后缀)」整行画出来，我们用紫色在同一坐标盖画名字本体。
-- setTooltip / setName 都是纯字段写入；DoTooltipEmbedded 里 y 的推进是无条件的，
-- 所以正文留空不会导致内容上移。
local function suppressText(item, useText)
	if useText then pcall(function() item:setTooltip(nil) end) end
end

local function unsuppressText(item, key)
	pcall(function() item:setTooltip(key) end)
end

-- 一次性自检：进游戏悬停第一件上色武器时，往 console.txt 打一行现场数据，
-- 用来核对「pad* 字段是否可读 / 量出的 w 是多少 / 剥完的名字是什么」。
local reported = false
local function probeOnce(item, tooltip, name, rawName)
	if reported then return end
	reported = true
	local font = fontOf(tooltip)
	local okPad, vPad = pcall(function() return tooltip.padLeft end)
	local okW, vW = pcall(function() return getTextManager():MeasureStringX(font, "0") end)
	print(string.format(
		"[WB_TooltipColors] probe: %s font=%s MeasureStringX('0')=%s padLeft=%s(%s) rawLen=%s clean=%s",
		tostring(item:getFullType()), tostring(font), tostring(vW),
		okPad and "readable" or "nil/err", tostring(vPad),
		type(rawName) == "string" and tostring(#rawName) or "?", tostring(name)))
end

local installed = false

-- ★ 兼容逃生门（2026-10-17，沙盒 WillowbrookEffects.DisableTooltipHook）：
--   我们对 ISToolTipInv.render 的接管是【整体替换式】，与「显示武器详情」类 mod 的
--   同类接管结构性互斥（双方叠装时后渲染者被架空 —— 玩家实测反馈详情 mod 失效）。
--   开启沙盒开关后我们完全不装钩子，提示框交还给原版 / 详情 mod。
local function tooltipHookDisabled()
	local ok, v = pcall(function()
		return getSandboxOptions():getOptionByName("WillowbrookEffects.DisableTooltipHook"):getValue()
	end)
	return ok and v == true
end

local function installHook()
	if installed then return end
	if tooltipHookDisabled() then
		print("[WB_TooltipColors] 沙盒「禁用武器提示框上色」= true，未安装钩子（兼容模式）")
		installed = true   -- 标记已处理，避免每次进档反复尝试
		return
	end
	local ok = pcall(require, "ISUI/ISToolTipInv")
	if not (ok and ISToolTipInv and ISToolTipInv.render) then
		print("[WB_TooltipColors] WARNING: ISToolTipInv 未就绪，未安装钩子")
		return
	end
	installed = true
	local ORIG = ISToolTipInv.render

	-- 本函数是原版 ISToolTipInv:render() 的等价复刻，差别只在：
	-- 调用 DoTooltip 前后裹了 suppress/unsuppress，并在其后补画彩色文本。
	ISToolTipInv.render = function(self)
		-- ★★ 门槛检查整体包 pcall（2026-10-17，Steam 玩家反馈与 Tikitown Power Plant 叠装报错）：
		--   Tikitown 的 wrapper（TikitownPower_Tooltips.lua:16）会先调 originalRender(self)
		--   —— 也就是我们这条 —— 而它的 tooltip 里 self.item 可能【不是 InventoryItem】
		--   （它自己在 16 行之后才做 instanceof 检查）⇒ 我们这里 item:getFullType()
		--   直接炸（发布版 528 行）。原版 render 对任意 self 都不挑，我们不能比原版挑剔。
		--   任何异常都当作「不是我们的物品」⇒ 回落 ORIG（原版 / Tikitown 的 wrapper），
		--   双方按加载顺序自然链式共存：后装的人包住先装的人。
		local item, tooltip, ft = nil, nil, nil
		pcall(function()
			item = self.item
			tooltip = self.tooltip
			if item == nil or tooltip == nil then item, tooltip = nil, nil return end
			local okFt, f = pcall(function() return item:getFullType() end)
			if okFt and type(f) == "string" and RECOLOR[f] then
				ft = f
			end
		end)
		if ft == nil or item == nil or tooltip == nil then
			return ORIG(self)
		end
		-- 原版在右键菜单弹出时整段不画，保持一致（★ ISContextMenu 也要防 nil：
		--   原版敢裸写是因为它加载顺序必定在ContextMenu之后，我们被 Tikitown
		--   之类的 wrapper 提前调时不能跟着炸）
		if ISContextMenu ~= nil and ISContextMenu.instance
		   and ISContextMenu.instance.visibleCheck then
			return ORIG(self)
		end

		local key = item:getTooltip()
		local text = textOf(key)
		local okRaw, rawName = pcall(function() return item:getDisplayName() end)
		local name, tier = baseName(item)
		if name == nil and text == nil then return ORIG(self) end

		-- ★ 品阶武器（汉环首刀 + 4 把地图武器）：名字挂品阶后缀 + 品阶色；
		--   正文按品阶 / 词条现场生成（环首刀走 tooltipText，4 把地图武器走 profileTooltip）
		local nameRGB, dispName = NAME_RGB, name
		if isTiered(ft) then
			local md = nil
			pcall(function() md = item:getModData() end)
			local kills, mdtier = 0, nil
			if md ~= nil then
				if type(md.WBRHT_KILLS) == "number" then kills = math.floor(md.WBRHT_KILLS) end
				if type(md.WBRHT_TIER) == "number" then mdtier = math.floor(md.WBRHT_TIER) end
			end
			if WB_RHT.tierOfKills ~= nil then
				local fromKills = WB_RHT.tierOfKills(kills)
				if mdtier == nil or fromKills > mdtier then mdtier = fromKills end
			end
			if mdtier == nil then mdtier = tier end   -- 再兜底：名字里的（品阶）
			tier = mdtier

			-- ★ 2026-10-17 用户定案：特效总开关关闭 ⇒ 品阶一块去掉——
			--   标题不再用品阶色（回落到 mod 名紫色 NAME_RGB，与其它 mod 物品一致），
			--   名字也不带「已关闭·」前缀（服务端已去掉）。
			--   （off 要在配色之前算好，所以这段从下面挪上来。）
			local offKey = nil
			if WB_RHT.offKeyFor ~= nil then offKey = WB_RHT.offKeyFor(ft) end
			local off = (type(offKey) == "string" and key == offKey)

			if not off and WB_RHT.tierRGB ~= nil then nameRGB = WB_RHT.tierRGB(tier) end
			if name ~= nil and WB_RHT.displayName ~= nil then
				dispName = WB_RHT.displayName(name, tier) or name
			end

			local affixes = nil
			if md ~= nil and WB_RHT.parseAffix ~= nil then
				affixes = WB_RHT.parseAffix(md.WBRHT_AFFIX)
			end

			local dyn = nil
			if ft == WB_RHT.FULLTYPE then
				if WB_RHT.tooltipText ~= nil then
					dyn = WB_RHT.tooltipText(kills, tier, off, affixes)
				end
			elseif WB_RHT.profileTooltip ~= nil then
				dyn = WB_RHT.profileTooltip(ft, kills, tier, affixes, off)
			end
			if dyn ~= nil then text = dyn end
		end

		probeOnce(item, tooltip, name, rawName)

		local mx = getMouseX() + 24
		local my = getMouseY() + 24
		if not self.followMouse then
			mx = self:getX()
			my = self:getY()
			if self.anchorBottomLeft then
				mx = self.anchorBottomLeft.x
				my = self.anchorBottomLeft.y
			end
		end
		local PADX = 0

		tooltip:setX(mx + PADX)
		tooltip:setY(my)

		-- ① 测量遍：藏掉特效文字量尺寸，量完再把彩色行加回去
		tooltip:setWidth(50)
		tooltip:setMeasureOnly(true)
		suppressText(item, text ~= nil)
		item:DoTooltip(tooltip)
		unsuppressText(item, key)
		drawColored(tooltip, dispName, nameRGB, text, true)
		tooltip:setMeasureOnly(false)

		-- ② 夹取到屏幕内（照原版）
		local myCore = getCore()
		local maxX = myCore:getScreenWidth()
		local maxY = myCore:getScreenHeight()
		local tw = tooltip:getWidth()
		local th = tooltip:getHeight()
		tooltip:setX(math.max(0, math.min(mx + PADX, maxX - tw - 1)))
		if not self.followMouse and self.anchorBottomLeft then
			tooltip:setY(math.max(0, math.min(my - th, maxY - th - 1)))
		else
			tooltip:setY(math.max(0, math.min(my, maxY - th - 1)))
		end

		if self.contextMenu and self.contextMenu.joyfocus then
			tooltip:setX(getPlayerScreenLeft(self.contextMenu.player) + 60)
			tooltip:setY(getPlayerScreenTop(self.contextMenu.player) + 60)
		elseif self.contextMenu and self.contextMenu.currentOptionRect then
			if self.contextMenu.currentOptionRect.height > 32 then
				self:setY(my + self.contextMenu.currentOptionRect.height)
			end
			self:adjustPositionToAvoidOverlap(self.contextMenu.currentOptionRect)
		end

		self:setX(tooltip:getX() - PADX)
		self:setY(tooltip:getY())
		self:setWidth(tw + PADX)
		self:setHeight(th)

		if self.followMouse and (self.contextMenu == nil) then
			self:adjustPositionToAvoidOverlap({ x = mx - 24 * 2, y = my - 24 * 2, width = 24 * 2, height = 24 * 2 })
		end

		self:drawRect(0, 0, self.width, self.height, self.backgroundColor.a, self.backgroundColor.r, self.backgroundColor.g, self.backgroundColor.b)
		self:drawRectBorder(0, 0, self.width, self.height, self.borderColor.a, self.borderColor.r, self.borderColor.g, self.borderColor.b)

		-- ③ 绘制遍（此时位置已定）
		suppressText(item, text ~= nil)
		item:DoTooltip(tooltip)
		unsuppressText(item, key)
		drawColored(tooltip, dispName, nameRGB, text, false)

		if DEBUG then
			print(string.format("[WB_TooltipColors] %s name=%s", item:getFullType(), tostring(name)))
		end
	end

	print("[WB_TooltipColors] ISToolTipInv.render hook installed (pad=self-computed, name stripped)")
end

Events.OnGameStart.Add(safeEvent("OnGameStart", installHook))
