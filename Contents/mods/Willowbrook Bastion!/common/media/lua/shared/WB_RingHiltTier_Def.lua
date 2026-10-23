--[[--------------------------------------------------------------------------
  柳溪镇 Willowbrook Bastion!  —— 「武器品阶 + 随机词条」共享定义
  （client / server 都加载；只放常量、纯函数、文案生成，不碰事件）

  管两种武器（见 WB_RHT.PROFILES）：
    ① 汉环首刀（Base.HanHuanshoudao）—— 完整系统，正文由 tooltipText 生成
    ② 4 把地图刷新、不能锻造的武器 —— 复用同一套品阶/词条，区别是
       「原生特效行」按品阶逐条解锁（正文由 profileTooltip 生成）

  ── 品阶（2026-10-14 定稿）────────────────────────────────────────
    0 优秀     绿   0 杀
    1 精良     蓝   50
    2 史诗     紫   150
    3 传奇     橙   350
    4 神话     粉   1350
    5 至臻神话 暗金 4350
    阈值是【累计】击杀；每档升级都会「恢复成新武器」，且档内各有一次自动修复。
    环首刀  ：精良/史诗 = 先登 ×1/×2（固定特效）；传奇起每档抽 1 条随机词条。
    4 把地图：优秀只开一部分原生特效行；精良解锁剩下那行；史诗起每档抽 1 条随机词条。
              （重铸的灰烬使者额外规则：[净化] 触发几率随品阶 1%→6% 递增）

  ── 词条（★ 与档位无关，纯随机）──────────────────────────────────
    每次进阶只抽 1 条。抽两件事：
      ① 词条内容：通用 6 项（体格/力量/冲刺/潜行/灵活/轻巧）
                  + 百分比词条 9 项（伤害/穿甲/暴击/爆伤/攻速/亢奋/耐力/疼痛/恐惧）（移速已于 2026-10-15 移除）
                  + 本武器专属技能（环首刀/灰烬/秦皇 = 长刀；少女之枪 = 长矛；
                                      环氧玻纤棍 = 长棍）
                  + 「先登」（额外攻击次数 +1~2；**只有环首刀**能抽到，
                     因为 Xiandeng.lua 那套额外攻击特效只挂在它身上）
                  + ★★ 本命特效词条（2026-10-15）：多特效武器各自的
                     原生特效也能抽到并逐次累加 ——
                       灰烬使者：圣焰 +5~10% / 净化 +2~4%
                       环氧玻纤棍：气势 +2~5%(与耐力 +1~2%) / 僵直 +5~10%
                       少女之枪：同心 +5~10%(与爆伤 +20~40%) / 横扫 +2~5%(与目标 +1~2)
                       秦皇剑：王道 +5~10% / 威风 +2~5%
                     它们【不独占池子】，与上面所有通用抽法同池竞争，每种多 3 票。
      ② ★ 数：1★ / 2★ / 3★ **平均各 1/3**（属性技能 → 等级 +1/+2/+3；
                百分比与本命词条 → 星级由「掷出的数值落在区间的哪一段」推导）
    「可重复」= 同一词条能在多次升级里反复抽到，数值叠加显示、叠加生效。

  ── 等级突破 10 的原理（字节码实证）───────────────────────────
    引擎的技能等级只有一个存储位：`IsoGameCharacter$PerkInfo.level`
    （`getPerkLevel(perk)` 就是读它）。`HandWeapon.getDamageMod / getSpeedMod /
    getToHitMod / getRangeMod` 与 `CombatManager.calculateHitChanceData /
    getMovePenalty` 全都直接读 `getPerkLevel`，且**不像 LevelPerk 那样在 10 截断**。
    ⇒ 手持时把 PerkInfo.level 临时提到 10 以上，引擎所有战斗公式都会当真。
    但我们绝不永久改写它：装备瞬间记下 base，离手 / 升级 / 存档自愈时精确还原，
    所以「练」永远只能练到 10（LevelPerk 自己封顶），只有武器能把它顶上去。
--------------------------------------------------------------------------]]

if WB_RHT_DEF_LOADED then return end
WB_RHT_DEF_LOADED = true

WB_RHT = WB_RHT or {}

-- ★★ 2026-10-16：构建版本戳。
--   玩家多次反馈「感觉什么都没改」，而根因往往在【别处】（游戏没重开档 / 老存档武器品阶没到 /
--   被同名的旧会话日志误导 / 某个脚本崩了导致同一 OnTick 回调后半段不执行）。
--   进游戏后在 console.txt 搜 "WB_RHT BUILD" 就能确认**游戏到底加载了哪一版**，
--   以及"这一版该有什么效果" —— 每次改动这一行都要跟着动。
WB_RHT.BUILD = "2026-10-17 第十轮x3"
WB_RHT.BUILD_NOTES = "第十轮x3：修「主手拿非武器每秒刷 ERROR」—— 真机 Kahlua 对 pcall 捕获的异常照样打红字，GunSoundApply 入口加 instanceof(gun,HandWeapon) 门槛，异常根本不发生（pcall 只防崩、防不了刷屏）| 第十轮x2：事件回调统一收口 WB_SafeEvent —— 全 mod 256 处 Events.X.Add 全部改成 "
	.. "safeEvent(name, fn)（带内联兜底，不依赖加载顺序），异常只记一条日志、绝不冒进 Java 栈；"
	.. "同时修掉 FunSounds / Suppressor / LaserGun(client) / LaserGunServer / ChickenGun 五处 "
	.. "OnWeaponSwing 裸调（抱动物、手上戴表就会触发）| "
	.. "第十轮x：修多人模式开枪崩溃（java.lang.RuntimeException @ IsoPlayer.updateInternal2）——"
	.. "根因是 OnWeaponSwing 里切 SwingSound 后引擎同帧 GameSounds.getSound（= getOrCreateSound）"
	.. "对未挂音频的名字现建一条 clips 为空的 GameSound，随后 getRandomClip() 的 Rand.Next(0) 抛异常；"
	.. "对策：新增 hasAudio() 只读探测闸门（isKnownSound → getRandomClip → getClips:size → Sound 目录兜底，"
	.. "绝不 getOrCreateSound），档位探测不到一律回落根名；GunSoundApply 写前再验一次且 nil 也算不安全；"
	.. "OnWeaponSwing 回调整体 pcall + isLocalIsoPlayer 验型；档位表每条都显式带 file = | "
	.. "第十轮w：兼容第三方换装 mod（Stay With Me 报错修复）——"
	.. "reconcilePerks 入口加 instanceof(p,IsoPlayer) 门槛（SWM 的 dress/restore 逐件恢复物品会触发 OnEquipPrimary，"
	.. "传入的不一定是 IsoPlayer）；equippedWeapons / isBackAttached / hasAffixes 里所有 Java 调用包 pcall | "
	.. "第十轮v：把「每帧 O(n) 扫描」全部改成事件驱动（负重直写保留每 8 帧兜底）："
	.. "WB_GuaranteeLoot 房间保底从「每 tick 遍历 30 个房间算 bbox 距离」改成「格子索引 + OnPlayerMove 跨格触发」；"
	.. "WB_LootBeam 客户端掉落音效从「每 10 tick 盲扫 17x17 格」改成「跨格立刻扫 + 静止微扫」，并从 OnTick 迁到 OnPlayerUpdate；"
	.. "WB_RingHiltTier 负重直写改成「力量等级变化当帧写 + 每 8 帧校验」（>10 连写两帧修 raw 推断偏差），"
	.. "体力补偿仍每帧（跳帧会少回复）| "
	.. "第十轮t：枪械音量改成【预烘焙档位 + 切 SwingSound】（GameSound:setUserVolume 被 SystemDisabler 短路，零售版恒等于空操作 —— 这就是「沙盒调了没反应」的真因）："
	.. "Sound.txt 新增 8 条枪声 × 20 档（0~200% 步长10，100% 用根名）由 tools/gen_gun_volume_sounds.py 生成，"
	.. "WB_GunVolume 按滑块改武器 SwingSound、SoundRadius 一个数都不动；"
	.. "WB_Suppressor 只写逻辑名（_sup），档位后缀统一由 WB.GunSoundApply 追加；沙盒滑块步长同步改 10% | "
	.. "仍在：第十轮s 删掉尾音层（WB_GunEcho.lua + 三条 _echo.ogg）—— 那是最早那版枪声素材，每发子弹后又叠播一次 ⇒ 听感像「枪声退回旧版」 | "
	.. "第十轮r scanContainer 快照防越界 / 负重每级+2 会吃 UCWF mult(22×1.5=33) / "
	.. "第十轮q 三条主枪声显式声明 / "
	.. "第十轮p tooltip 门槛包 pcall / 第十轮o 技能面板 +N 挪到技能名前 / 第十轮n 四把枪+消音器沙盒音量带试听 / "
	.. "第十轮i~m 加载顺序修复 / 三本互斥 / 关特效=彻底朴素 / 负重开关=零干预 / "
	.. "技能>10 显示「10 格 +N」/ 君子=真变爬尸(toggleCrawling) / 霰弹枪穿透最多再穿2只 / "
	.. "OnFillContainer 验型 / 品阶系统性能优化 / 激光枪 server 伤害兜底 / "
	.. "不抽特效的4把(苗刀·八面汉剑·陌刀·大夏龙雀)精良档多给1条词条 / "
	.. "彩蛋掉落并入沙盒(EasterEggDropChance 0.2=1/500) / "
	.. "本命汇总行=[特效名]+数值 / 一身是胆ban勇气+耐力消耗 / 克己守心=20% / 诡道=影袭+斩击合并"

WB_RHT.FULLTYPE   = "Base.HanHuanshoudao"
WB_RHT.BASE_KEY   = "Tooltip_hhs"
WB_RHT.OFF_KEY    = "Tooltip_wbofftip_hhs"
WB_RHT.OFF_PREFIX = "WB_RHT_offPrefix"

-- 本武器对应的专属技能（决定词条里只出哪一项武器技能）
WB_RHT.WEAPON_PERK = "LongBlade"

WB_RHT.MAX_TRAIN_LEVEL = 10      -- 靠经验能练到的上限（引擎硬上限）
WB_RHT.EXEC_BASE       = 65      -- 先登「直接斩杀」几率 %（★ 固定值，见下）
WB_RHT.MAX_EXEC        = 99      -- 历史常量：已不再参与计算（斩杀率不再随品阶上涨）
WB_RHT.MAX_MULT        = 12      -- 先登额外攻击次数的安全上限（词条叠满也不会失控）

-- ★ 调试开关：true ⇒ server/WB_RingHiltTier.lua 里会注册 DEF.debugAddKills()，
--   配合 client/WB_RHT_Debug.lua 的按键，可以一键把手里这把武器的击杀数顶上去，
--   用来快速验证进阶 / 词条 / 特效解锁（走的是和真实击杀完全一样的流程）。
--   正式发布前置 false（或直接删掉 client/WB_RHT_Debug.lua）即可。
WB_RHT.DEBUG_API       = true

-- ★ 数：1 / 2 / 3 平均各 1/3（与品阶无关，纯随机）
--   ★ 星号字符必须用 ASCII '*'：B42 中文字体（media/fonts/CN 的位图字体）里
--     根本没有 U+2605『★』字形（实测 .fnt 无 id=9733），画出来就是透明；
--     ASCII '*'（id=42）所有语言字体都有。
WB_RHT.STAR_CHAR = "*"
WB_RHT.STAR_MIN = 1
WB_RHT.STAR_MAX = 3

-- index 从 1 起；TIERS[i] == 品阶 (i-1)
-- roll = 1 表示该档进阶时会抽词条
-- ★★ 2026-10-15 用户定案（第五轮）：环首刀改成【精良(1) 起，每档进阶都抽 1 条】。
--   原话：「武器白板升级后给1次本命特效。升级蓝色固定给一个，其余的是跟其他词条随意抽的。」
--   （品阶色：优秀=绿0 / **精良=蓝50** / 史诗=紫150 / 传奇=橙350 / 神话=粉1350 / 至臻=暗金4350）
--   ⇒ 精良那一次【固定】给 1 条先登（见 FORCE_SPECIAL），史诗/传奇/神话/至臻 各随机抽 1 条；
--     **世界生成 / Ctrl+Alt+4 重掷一律纯随机**（不享受固定给）。
--   ★ 改动影响面：info.roll 只被 shouldRoll() 读（已 grep 确认），且只作用于环首刀
--     —— 4 把地图武器走各自的 profile.rollFrom，不受影响。
WB_RHT.TIERS = {
	{ key = "WB_Tier_0", kills = 0,    cn = "优秀",     rgb = { 0.36, 0.78, 0.40 }, mult = 0, roll = 0 },
	{ key = "WB_Tier_1", kills = 50,   cn = "精良",     rgb = { 0.35, 0.65, 1.00 }, mult = 1, roll = 1 },
	{ key = "WB_Tier_2", kills = 150,  cn = "史诗",     rgb = { 0.72, 0.45, 1.00 }, mult = 2, roll = 1 },
	{ key = "WB_Tier_3", kills = 350,  cn = "传奇",     rgb = { 1.00, 0.55, 0.10 }, mult = 3, roll = 1 },
	{ key = "WB_Tier_4", kills = 1350, cn = "神话",     rgb = { 1.00, 0.60, 0.80 }, mult = 4, roll = 1 },
	{ key = "WB_Tier_5", kills = 4350, cn = "至臻神话", rgb = { 0.86, 0.71, 0.29 }, mult = 5, roll = 1 },
}
WB_RHT.MAX_TIER = #WB_RHT.TIERS - 1

-- 词条池：通用 6 项（键名 = Perks 表里的字段名）
-- ★★ 名字必须与 Perks 枚举完全一致（反编译 PerkFactory$Perks 实证）：
--   潜行在 B42 里叫 **Sneak**（不是 "Sneaking"）——写成 Sneaking 时
--   Perks["Sneaking"] = nil ⇒ 该词条静默失效（2026-10-15 玩家反馈「潜行/轻巧/灵活没效果」）。
WB_RHT.ATTR_PERKS = { "Fitness", "Strength", "Sprinting", "Sneak", "Lightfoot", "Nimble" }

--------------------------------------------------------------------------
-- ★★ 百分比词条（2026-10-15 新机制，用户定案）
--   星级 → 数值区间 [min, max)：随机取整数，【可以取到下限、取不到上限】。
--   增益类（伤害/穿甲/暴击/攻速）：      1星[20,30)  2星[30,40)  3星[40,50)
--   减免类（亢奋/耐力/苦痛/勇气）：      1星[20,30)  2星[30,40)  3星[50,60)
--   爆伤：                              1星[100,200) 2星[200,300) 3星[300,400)
--   词条结构 { k=键, n=星级, v=实际百分比 }（v 只在百分比词条上有）
--------------------------------------------------------------------------
--   sign 只控制【显示符号】：+1 → "名称 +v%"；-1 → "名称 -v%"
--   （需求来自玩家：能理解成"加"的一律写 +，"耐力消耗"这种减字义才写 -）
WB_RHT.STAT_SIGN = {
	Damage     =  1,   -- 伤害
	MaxRange   =  1,   -- 最大攻击范围（2026-10-15 替换原「穿甲」，穿甲已整体移除）
	Crit       =  1,   -- 暴击
	CritDmg    =  1,   -- 爆伤
	AtkSpeed   =  1,   -- 攻速
	FatigueRes =  1,   -- 亢奋（疲劳增长速度降低，显示 +）
	EndurRes   = -1,   -- 耐力消耗（显示 -）
	PainRes    =  1,   -- 无视苦痛（疼痛降低，显示 +）
	FearRes    =  1,   -- 勇气（恐慌降低，显示 +）
}
-- ★★★ 2026-10-15 用户定案：【移速词条已彻底移除】（原话「实在不行去掉移速吧」）。
--   原因：查遍字节码也找不到可从 Lua 生效的角色级移速入口 —— `speedMod` / `runSpeedModifier` /
--   `Clothing.getRunSpeedModifier` 三条路全是死代码，连"覆盖 AnimSets 动画节点"的方案也始终
--   验证不出效果。与其留一条"有词条没效果"的假货，不如整体撤掉：
--     · 从 STAT_AFFIXES 删除 ⇒ 升级池子里再也不出移速
--     · 从 STAT_SIGN 删除 ⇒ WB_RHT.isStatAffix("MoveSpeed") 变 false ⇒ 不再施加效果
--     · 旧存档武器上残留的 MoveSpeed 词条【不显示】：靠 WB_RHT.PERK_AFFIX_SET 白名单挡在
--       affixText 的兜底分支外（★ 2026-10-15 实测：光删 STAT_SIGN 不够 —— perkLabel 失败会
--         回落成 key 本身，结果仍画出「** MoveSpeed +1」一行，必须再加白名单）
--     · client/WB_MoveSpeed.lua + 两本各 7 个 media/AnimSets 覆盖文件已一并删除
--       （备份：outputs/removed_20261015/；生成器 tools/wb_animsets_movexml.py 保留，
--        以后真要恢复：重跑生成器 + 放回 WB_MoveSpeed.lua 即可）
--   ★ 不要把它加回来 —— 加回来只会让玩家再看到一条不起作用的词条。
WB_RHT.STAT_AFFIXES = {
	"Damage", "MaxRange", "Crit", "CritDmg", "AtkSpeed",
	"FatigueRes", "EndurRes", "PainRes", "FearRes",
}
-- ★★ MaxRange（2026-10-15 用户定案「删除所有穿甲痕迹 - 用最大攻击范围来替代」）：
--   星级固定值：1★=+10% / 2★=+20% / 3★=+30%（区间写成 {N, N+1} ⇒ 永远取到 N）。
--   显示特殊化：affixText 里 MaxRange 不按 "+v%" 而按 "+N (N0%)" 画（N = v/10）。
WB_RHT.STAT_RANGES = {
	Damage     = { {20,30}, {30,40}, {40,50} },
	MaxRange   = { {10,11}, {20,21}, {30,31} },
	Crit       = { {20,30}, {30,40}, {40,50} },
	-- 爆伤：三档 +100% / +200% / +300% 起，区间同规律（可取 100，取不到 200）
	CritDmg    = { {100,200}, {200,300}, {300,400} },
	AtkSpeed   = { {20,30}, {30,40}, {40,50} },
	FatigueRes = { {20,30}, {30,40}, {50,60} },
	EndurRes   = { {20,30}, {30,40}, {50,60} },
	PainRes    = { {20,30}, {30,40}, {50,60} },
	FearRes    = { {20,30}, {30,40}, {50,60} },
}

--------------------------------------------------------------------------
-- ★★★ 词条「生效范围」判定（2026-10-15 用户定案，全 mod 唯一一份）
--
--   需求原话：「把词条加持 改为背在背上，或者手持生效。不在背上 手上 不生效。」
--   ⇒ 只有【主手槽】或【背在背上】的武器，词条（技能等级加成 + 百分比词条）才生效；
--     躺在背包 / 箱子里的武器完全不生效。
--
--   PZ 的「背在背上」= 热键栏附件槽。实证（原版 Lua + 字节码）：
--     · media/lua/client/Hotbar/ISHotbarAttachDefinition.lua：
--         Back            = { type = "Back", name = "Back" }   —— 没背包时
--         BackReplacement = { type = "Bag",  name = "Back" }   —— 背了背包时（界面仍显示 Back）
--     · shared/TimedActions/ISAttachItemHotbar.lua → perform：
--         item:setAttachedSlot(slotIndex) / setAttachedSlotType(slotDef.type) /
--         setAttachedToModel(slot)
--     · zombie/inventory/InventoryItem.save / load 会把这三个字段一起持久化
--       （字节码 pc853-923 实证）⇒ 存档读回来仍然认得出「背挂中」，我们不用自己存。
--     · 背挂中的武器【仍然在玩家背包里】（原版 ISHotbar:update 就是这么判的：
--       `self.chr:getInventory():contains(item)`），所以扫一遍背包即可。
--
--   ★ 副手槽**不算**（用户明确选了「只认主手 + 背挂槽」）。
--   ★ 后摇（meleeDelay）缩短仍然只认主手。
--
--   ★ 调用方：server/WB_StatAffix.lua（百分比词条）、server/WB_RingHiltTier.lua
--     （reconcilePerks 的技能等级加成）。两处必须共用这一份，否则会出现
--     「技能加了但百分比词条没加」这种自相矛盾的现象。
--------------------------------------------------------------------------

WB_RHT.BACK_SLOT_TYPES = { Back = true, Bag = true }

-- 该物品是不是「背在背上」（热键栏 Back/Bag 附件槽）
-- ★ 2026-10-17 性能：getAttachedSlot()/getAttachedSlotType() 都是 InventoryItem 公开方法
--   （pz_methods 字节码实证），纯字段读写不抛异常 ⇒ 去 pcall。
--   本函数在 profiler 里 self 12.4% —— 每帧对全背包每物品两个 pcall 闭包就是主因。
-- ★ 2026-10-17 第十轮w：getAttachedSlot / getAttachedSlotType 是 InventoryItem 的方法。
--   背包里若混入非 InventoryItem 的对象（第三方 mod 塞的包装 / 已销毁引用），
--   裸调会抛 Java 异常；本函数在 equippedWeapons 的遍历热路径上 ⇒ 全 pcall。
function WB_RHT.isBackAttached(w)
	if w == nil then return false end
	local s = nil
	pcall(function() s = w:getAttachedSlot() end)
	if type(s) ~= "number" or s < 0 then return false end
	local t = nil
	pcall(function() t = w:getAttachedSlotType() end)
	local set = WB_RHT.BACK_SLOT_TYPES
	return type(t) == "string" and set ~= nil and set[t] == true
end

-- 物品去重键（Java 对象当 Lua 表键不可靠 ⇒ 用 getID()）
-- ★ 2026-10-17 性能：getID() 返回 int、不抛 Java 异常（pz_methods 字节码实证），
--   去掉 pcall 闭包 —— 本函数在 equippedWeapons 的热路径上（profiler pcall 6.4%）。
--   探测式调用：先索引方法引用（对 Java 对象和 Lua 桩都安全），存在才调用。
function WB_RHT.itemKeyOf(w)
	if w == nil then return "-" end
	local g = w.getID
	if type(g) ~= "function" then return "-" end
	local id = g(w)
	if id == nil then return "-" end
	return tostring(id)
end

-- 该武器是否带词条（品阶系统掷过 ⇒ modData.WBRHT_AFFIX 非空）
-- ★ 2026-10-17 性能：getModData() 是公开方法、返回 KahluaTable，取不到键就是 nil，
--   不抛异常 ⇒ 去 pcall。
-- ★ 2026-10-17 第十轮w：同上，getModData 也可能对非 InventoryItem 抛
function WB_RHT.hasAffixes(w)
	if w == nil then return false end
	local md = nil
	pcall(function() md = w:getModData() end)
	local s = (md ~= nil) and md.WBRHT_AFFIX or nil
	return type(s) == "string" and s ~= ""
end

-- 当前「生效中」的武器列表
-- ★★ 2026-10-16 用户定案（最终版）：背挂优先、单选生效 ——
--   原话「如果装备两个有词条的武器，只生效背上的，背上没有生效手持的，
--         如果有玩家左手右手都拿，只生效右手的。」
--   ⇒ ① 背挂槽（Back/Bag）上有【带词条】的武器 ⇒ 只生效它，主手那把不生效；
--     ② 背上没有带词条的武器（没背东西 / 背的武器不带词条）⇒ 生效手持那把；
--     ③ 副手（左手）永不生效；腰带 / 背包里没挂载的永不生效。
--   返回列表至多 1 把；都不带词条时返回空表（词条引擎对空表 = 无操作）。
-- ★★ 2026-10-17 性能修复（玩家 profiler 实测：equippedWeapons total 29.6%）：
--   两个调用方（WB_StatAffix.tick / WB_RingHiltTier.equipSignature）都在【每 tick】调它，
--   每次都全背包扫描。现在加 200ms 结果缓存 + 主手变化立即失效：
--   · 主手 ID 一变 ⇒ 立即重算（换武器必须马上生效）；
--   · 主手没变 ⇒ 200ms 内直接回缓存（背挂变化的生效延迟 ≤ 200ms，玩家无感；
--     且 WB_RingHiltTier 本来就有 30 tick 兜底扫描做最终对账）。
--   · 扫描内部全部去 pcall（List:size/get 与 getModData 均为安全公开调用）。
--
-- ★★ 2026-10-17 第十轮u（真正的性能大头）：为什么不用"每 tick 全扫"——
--   主背包 getItems() 返回的是那个 InventoryContainer 自己的 ArrayList，
--   容量 40 的包就 length 40（空格是 null），而「背包套背包」时子包的物品
--   是独立 ItemContainer、不在主列表里。所以全扫的成本 ≈ 主列表 length ×
--   isBackAttached 的两次类型判断（getBodyLocation + 字符串比较）。
--   在 60fps 下单人档这是白烧的 CPU（玩家 profiler 里它一度占 29.6%）。
--   ⇒ 现在改成「事件驱动为主 + 低频对账」：
--        ① 主手/副手/背挂 一变（OnEquipPrimary/Secondary 等）⇒ 立即重算 + 1 秒内关缓存；
--        ② 玩家改背包、换订阅（OnContainerUpdate / OnRefreshInventoryWindowContainers）
--           ⇒ 200ms 内连刷 3 次，覆盖「刚把武器拖到背上」这种没有原版事件的情况；
--        ③ 兜底：每 2 秒一次（原来每 tick，相当于 120 倍降频）。
--   ★ 判据没变，只是「多久算一次」变了 ⇒ 功能行为不变，只是不再每帧重算。
local EQ_CACHE_MS = 200
local eqCache = { untilMs = 0, handKey = "-", list = nil }
local eqDirtyUntil = 0          -- ★ 到此刻之前都绕过缓存（装备/背包事件后 1 秒内的"强刷窗口"）


function WB_RHT.equippedWeapons(p)
	-- ★ 2026-10-17 第十轮w：本函数被 server 的 reconcile / tick、client 的 tooltip、
	--   以及第三方换装 mod 间接调用，p 不一定是 IsoPlayer（见 server 里 reconcilePerks
	--   的入口注释）。所有 Java 调用一律 pcall，拿不到就当"没有"。
	local hand = nil
	if p ~= nil then pcall(function() hand = p:getPrimaryHandItem() end) end
	local hk = WB_RHT.itemKeyOf(hand)
	local now = 0
	if getTimestampMs ~= nil then now = getTimestampMs() end
	if type(now) ~= "number" then now = 0 end

	-- ★ now==0（环境没有时钟，如测试桩）⇒ 缓存整体停用，每次重算；
	--   否则 0 < untilMs 恒真，第一次之后永远吃旧列表。
	-- ★ eqDirtyUntil：装备/背包变动的"强刷窗口"内一律重算（见文件末尾的事件接线）
	if eqCache.list ~= nil and eqCache.handKey == hk
		and now > 0 and now >= eqDirtyUntil and now < eqCache.untilMs then
		return eqCache.list
	end

	local backs, seen = {}, {}
	if p == nil then return {} end

	local inv = nil
	pcall(function() inv = p:getInventory() end)
	if inv ~= nil then
		local items = nil
		pcall(function() items = inv:getItems() end)
		if items ~= nil then
			local n = items:size()
			for i = 0, n - 1 do
				local it = items:get(i)
				if WB_RHT.isBackAttached(it) then
					local k = WB_RHT.itemKeyOf(it)
					if not seen[k] then
						seen[k] = true
						backs[#backs + 1] = it
					end
				end
			end
		end
	end

	-- ① 背挂优先：背上有带词条的武器 ⇒ 只生效它
	local list = nil
	for i = 1, #backs do
		if WB_RHT.hasAffixes(backs[i]) then list = { backs[i] } break end
	end
	-- ② 背上没有（带词条的）⇒ 生效手持的
	if list == nil and hand ~= nil and WB_RHT.hasAffixes(hand) then list = { hand } end
	-- ③ 都不带词条 ⇒ 空表
	if list == nil then list = {} end

	eqCache.list = list
	eqCache.handKey = hk
	eqCache.untilMs = now + EQ_CACHE_MS
	return list
end

--------------------------------------------------------------------------
-- ★★ 2026-10-17 第十轮u：把「每 tick 扫背包」换成「事件驱动 + 低频对账」
--
--   为什么要扫背包：本 mod 的生效判据是「主手 ∪ 背挂（背挂优先单选）」，
--   而原版**没有**「东西被挂到背上 / 从背上摘下来 / 在背包之间搬动」的事件，
--   引擎也不会通知我们背包内容变了。所以只能自己去看背包里有没有带词条的背挂武器。
--   （tooltip 上色是例外：那条走 render 钩子，只查手上那一件，不扫背包。）
--
--   原来的做法是每 tick（≈60 次/秒）全量扫一遍，这纯粹是白烧 CPU：
--   · 主手一换 ⇒ 有原版事件，可以立即重算（不依赖扫描）；
--   · 背挂变化 ⇒ 玩家一定是在拖背包 / 右键装背 / 读档 ⇒ 都有别的信号可挂。
--
--   所以改成：
--     ① 装备事件（主手/副手/背挂）⇒ 立即重算 + 开 1 秒"强刷窗口"（eqDirtyUntil）
--     ② 背包变动事件 ⇒ 200ms 内连刷 3 次（覆盖拖到背上这种没有原生事件的情况）
--     ③ 兜底：每 2 秒一次（WB_StatAffix.tick / WB_RingHiltTier 的 equipSignature
--        都会走到这里；缓存过期就重算，所以真正决定频率的是宿主的调用节奏）
--   ★ 判据一个字没改，只改「多久算一次」⇒ 行为不变，只是不再每帧重算。
--   ★ 所有 On* 都用 pcall 包着挂：B42 不同小版本事件名略有出入，缺一个不该连累其它。
--------------------------------------------------------------------------
local function eqInvalidate(ms)
	local now = 0
	if getTimestampMs ~= nil then now = getTimestampMs() end
	if type(now) ~= "number" or now <= 0 then return end
	local until_ms = now + (ms or 1000)
	if until_ms > eqDirtyUntil then eqDirtyUntil = until_ms end
	eqCache.untilMs = 0          -- 缓存立即作废
end
WB_RHT.invalidateEquipped = eqInvalidate

local function hookEvt(name, fn)
	if type(Events) ~= "table" then return end
	local ev = Events[name]
	if ev == nil then return end
	pcall(function() ev.Add(fn) end)
end

-- ① 装备：主手/副手，以及「背挂」这种把武器挂到身上的动作
for _, n in ipairs({ "OnEquipPrimary", "OnEquipSecondary", "OnEquip", "OnClothingUpdated" }) do
	hookEvt(n, function() eqInvalidate(1000) end)
end

-- ② 背包变动：全部容器一改就刷（拖动物品、装箱、卸包都会走这里）
hookEvt("OnContainerUpdate", function() eqInvalidate(800) end)
hookEvt("OnRefreshInventoryWindowContainers", function() eqInvalidate(800) end)
hookEvt("OnLoadInventory", function() eqInvalidate(1000) end)

-- ③ 读档 / 换角色：缓存里的东西可能全变了
hookEvt("OnGameStart", function()
	eqCache.list = nil
	eqCache.handKey = "-"
	eqInvalidate(1000)
end)

function WB_RHT.isStatAffix(k)
	return type(k) == "string" and WB_RHT.STAT_SIGN[k] ~= nil
end

-- 星级 → 随机百分比（整数，开区间上界：可取下限、取不到上限）
function WB_RHT.statRollValue(k, star)
	local r = WB_RHT.STAT_RANGES[k]
	local lo, hi = 20, 30
	if type(r) == "table" and type(r[star]) == "table" then
		lo = tonumber(r[star][1]) or 20
		hi = tonumber(r[star][2]) or (lo + 10)
	end
	if hi <= lo then hi = lo + 1 end
	local v = lo
	if ZombRand ~= nil then
		v = lo + ZombRand(hi - lo)          -- ZombRand(n) ∈ [0, n-1] ⇒ 取不到 hi
	end
	if type(v) ~= "number" then v = lo end
	return math.floor(v)
end

--------------------------------------------------------------------------
-- ★★ 本命词条（2026-10-15 新增，用户定案）
--
--   多特效武器（灰烬使者 / 秦皇剑 / 少女之枪 / 环氧玻璃引拔棒 / 汉环首刀）
--   的原生特效，现在也【能被升级抽到】：每抽到一次，该特效的对应数值往上走一截。
--   与上面的「百分比词条」不同之处：
--     · 区间是【每次抽到独立掷一次】，同一个词条可重复抽到 ⇒ 数值累加
--     · 星级不再决定区间，而是【本次掷出的数值在区间里的位置】（三等分）——
--       纯粹是显示用的直观提示（掷得高就 3 星）
--     · 计数类（先登次数 / 横扫目标数）永远闭区间；百分比类默认也闭区间，
--       想恢复「取不到上限」的老规矩把 WB_RHT.OWN_EXCLUSIVE_UPPER 置 true（一处开关全生效）
--
--   字段：
--     lo/hi    主值区间        lo2/hi2  副值区间（只有 气势/同心/横扫 有副值）
--     cnt      主值是「个数」不是百分比      cnt2  副值是个数
--     key2     副值显示名（翻译键 Tooltip_WB_Sub_<key2>）
--------------------------------------------------------------------------
WB_RHT.OWN_EXCLUSIVE_UPPER = false

WB_RHT.OWN_AFFIX = {
	-- ── 重铸的灰烬使者 ───────────────────────────────────────────
	HolyFlame = { lo = 5, hi = 10 },                       -- 圣焰：点燃几率 +5~10%
	Purify    = { lo = 2, hi = 4  },                       -- 净化：触发几率 +2~4%
	-- ── 环氧玻璃引拔棒 ───────────────────────────────────────────
	Momentum  = { lo = 2, hi = 5, lo2 = 1, hi2 = 2, key2 = "Endur" },   -- 气势：几率 +2~5% / 回复耐力 +1~2%
	Stun      = { lo = 5, hi = 10 },                       -- 僵直：几率 +5~10%
	-- ── 少女之枪 ────────────────────────────────────────────────
	Resonance = { lo = 5, hi = 10, lo2 = 20, hi2 = 40, key2 = "CritDmg" }, -- 同心：几率 +5~10% / 爆伤 +20~40%
	Sweep     = { lo = 2, hi = 5, lo2 = 1, hi2 = 2, cnt2 = true, key2 = "Targets" }, -- 横扫：几率 +2~5% / 目标数 +1~2
	-- ── 秦皇剑 ──────────────────────────────────────────────────
	Wangdao   = { lo = 5, hi = 10 },                       -- 王道：击倒几率 +5~10%
	Weifeng   = { lo = 2, hi = 5  },                       -- 威风：处决几率 +2~5%
	-- ── 汉环首刀（可锻造）────────────────────────────────────────
	Xiandeng  = { lo = 1, hi = 2, cnt = true },            -- 先登：额外攻击个数 +1~2（斩杀概率不变）
	-- ★★ 2026-10-16 新增：其余 10 把【可锻造】武器的本命词条
	--   用户定案「把其余锻造类武器全部加进词条系统」，深度 = 完整对齐 4 把地图武器：
	--     · 精良(1) 解锁原生特效行（lineTier）→ 史诗(2) 起每阶随机抽 1 条词条
	--     · 本命词条与通用词条【同池竞争】，每种多拿 OWN_TICKETS 票
	--     · 每抽到一次 ⇒ 对应特效数值往上走一截（可重复抽到、累加）
	--   ★ 以下 4 把是【纯机制型】原生行 —— 没有任何"数值区间"可以往上走
	--     ⇒ 只给品阶 + 通用词条，不进 own 池（与灰烬使者把[圣洁]排除在池外同理）：
	--       八面汉剑[君子]  = 命中废腿（僵尸只能爬行）
	--       大夏龙雀[天道]  = 围攻震慑倒地
	--       苗刀[浴血奋战]  = 周围敌人够多时不损失疲劳与耐力
	--       陌刀[决死]      = 不会因恐惧/受伤疼痛而降攻速与伤害
	--     它们腾出的 OWN_TICKETS 票**自动回流**到通用词条池（rollAffix 里 own 为空即不加票）。
	-- ── 唐横刀 ── [灵动]
	Lingdong       = { lo = 10, hi = 15 },                 -- 灵动：二段伤害比 +10~15%/次（基准 30%，封顶 60）
	-- ★★ 2026-10-16 用户定案：苗刀[浴血奋战] 重做为「周围敌人够多就不损失疲劳与耐力」
	--   —— 这是**纯机制型、无数值可涨** ⇒ 不再进 own 池（OWN_AFFIX 里已删除该键，
	--   腾出的 OWN_TICKETS 票自动回流到通用词条池，见 rollAffix）。
	-- ── 柳叶刀 ── [刀客]
	Daoke          = { lo = 1,  hi = 2, cnt = true,
	                   lo2 = 2, hi2 = 5, key2 = "Dmg" },   -- 刀客：流血 +1~2 秒/次（基准 10 秒）
	                                                       --      · 对流血目标 +2~5%/次（基准 +20%）
	-- ── 鱼肠剑 ── [影袭] + [斩击]
	Yinying        = { lo = 10, hi = 20 },                 -- 影袭：背刺额外伤害 +10~20%/次（基准 = 额外 200% ⇒ 总 3 倍）
	Zhanji         = { lo = 2,  hi = 4  },                 -- 斩击：一击必杀几率 +2~4%/次（基准 8%）
	-- ── 斩马刀 ── [克己守心]
	Kejishouxin    = { lo = 10, hi = 15 },                 -- 克己守心：暴击/爆伤/攻速加成 +10~15%/次（基准 +50%）
	-- ★★ 2026-10-16 用户定案：陌刀[决死] 重做为「不会因恐惧/受伤疼痛而降攻速与伤害」
	--   —— 同属**纯机制型、无数值可涨** ⇒ 不进 own 池（OWN_AFFIX 里已删除该键）。
	-- ── 一身是胆 ── [无畏]
	Wuwei          = { lo = 10, hi = 20 },                 -- 无畏：体力回复速度 +10~20%/次（基准 0.3%/秒）
	-- ── 霸王槊 ── [万人敌]
	Wanrendi       = { lo = 5,  hi = 10 },                 -- 万人敌：触发几率 +5~10%/次（基准 10%）
}

function WB_RHT.isOwnAffix(k)
	return type(k) == "string" and WB_RHT.OWN_AFFIX[k] ~= nil
end

-- 在 [lo,hi] 上掷一个整数。计数类永远闭区间；百分比类看 OWN_EXCLUSIVE_UPPER。
function WB_RHT.ownRollBand(lo, hi, count)
	lo = math.floor(tonumber(lo) or 0)
	hi = math.floor(tonumber(hi) or lo)
	if hi < lo then hi = lo end
	local span = hi - lo + 1
	if (not count) and WB_RHT.OWN_EXCLUSIVE_UPPER then span = hi - lo end
	if span < 1 then span = 1 end
	local v = lo
	if ZombRand ~= nil then v = lo + ZombRand(span) end
	if type(v) ~= "number" then v = lo end
	return math.floor(v)
end

-- 星级 = 本次数值在区间里的位置（三等分）：下 1/3 → 1★、中 1/3 → 2★、上 1/3 → 3★
function WB_RHT.ownStar(lo, hi, v)
	lo = math.floor(tonumber(lo) or 0)
	hi = math.floor(tonumber(hi) or lo)
	v  = math.floor(tonumber(v) or lo)
	if hi <= lo then return 1 end
	local d = hi - lo + 1
	if d < 1 then d = 1 end
	local n = math.floor(((v - lo) * 3) / d) + 1
	if n < 1 then n = 1 end
	if n > 3 then n = 3 end
	return n
end

-- 掷一条本命词条 → { k=键, n=星级(由数值推导), v=主值, v2=副值(可选) }
function WB_RHT.rollOwnAffix(k)
	local d = WB_RHT.OWN_AFFIX[k]
	if d == nil then return { k = k, n = 1 } end
	local v = WB_RHT.ownRollBand(d.lo, d.hi, d.cnt == true)
	local a = { k = k, n = WB_RHT.ownStar(d.lo, d.hi, v), v = v }
	if type(d.lo2) == "number" then
		a.v2 = WB_RHT.ownRollBand(d.lo2, d.hi2, d.cnt2 == true)
	end
	return a
end

-- 归并本命词条数值：返回 (主值合计, 副值合计)，形如 ({HolyFlame=14}, {Momentum=3})
function WB_RHT.ownValueTotals(list)
	local v, v2 = {}, {}
	if type(list) ~= "table" then return v, v2 end
	for i = 1, #list do
		local a = list[i]
		if type(a) == "table" and WB_RHT.isOwnAffix(a.k) then
			local x = tonumber(a.v)
			if type(x) == "number" then v[a.k] = (v[a.k] or 0) + x end
			local y = tonumber(a.v2)
			if type(y) == "number" then v2[a.k] = (v2[a.k] or 0) + y end
		end
	end
	return v, v2
end
-- 允许作为武器专属词条的技能
WB_RHT.WEAPON_PERK_SET = { LongBlade = true, Blunt = true, Spear = true }
-- ★★ 合法「技能等级词条」键的并集（ATTR_PERKS ∪ WEAPON_PERK_SET）
--   ★ 2026-10-15 修 BUG：affixText 最后那条兜底分支以前无条件输出，
--     结果【旧存档里残留的 MoveSpeed 词条】仍会画出一行「** MoveSpeed +1」
--     （perkLabel 失败会回落成 key 本身，不是 nil）。加了这份白名单后，
--     池子里已经删掉的词条键 ⇒ affixText 返回 nil ⇒ 不显示也不生效（真自愈）。
WB_RHT.PERK_AFFIX_SET = {}
for i = 1, #WB_RHT.ATTR_PERKS do WB_RHT.PERK_AFFIX_SET[WB_RHT.ATTR_PERKS[i]] = true end
for k in pairs(WB_RHT.WEAPON_PERK_SET) do WB_RHT.PERK_AFFIX_SET[k] = true end
-- 特殊词条「先登」：不给技能等级，直接加先登的额外攻击次数
WB_RHT.XIANDENG_KEY = "Xiandeng"
-- 池子名额权重（★ 2026-10-16 订正：池子不止「技能」——百分比词条也在池里）
--   真实池子 = ATTR_PERKS(6) + STAT_AFFIXES(9) + WEAPON_TICKETS(1) + XIANDENG_TICKETS(1)
--            = 17 票（无 own 的武器，如环首刀）
--   ⇒ 先登单抽 1/17 ≈ 5.88%（实测 5.83%）；早先注释写的「8 选 1 = 12.5%」是漏算了 9 个百分比词条。
--   想让「本武器专属技能」更容易出 ⇒ 调大 WEAPON_TICKETS；
--   想让「先登」更容易出 ⇒ 调大 XIANDENG_TICKETS（用户 2026-10-16 定案：维持 1，与其它词条共用池子）。
WB_RHT.WEAPON_TICKETS   = 1
WB_RHT.XIANDENG_TICKETS = 1
-- ★ 本命特效词条的额外票数（2026-10-15）：
--   它们不独占池子，而是和通用词条同池竞争；给 3 票保证仍有存在感。
WB_RHT.OWN_TICKETS      = 3

--------------------------------------------------------------------------
-- ★★ 「固定给特效」的档位（2026-10-15 用户定案；第五轮【改成只给 1 次】）
--   旧版：传奇(3)、神话(4) 各固定给一次先登。
--   用户最初原话：「锻造类的武器因为特殊效果只有一个，所以升级1次给特效，2次加强特效。
--                   其余不要在固定给特效，可以随机但是不能固定给」
--   用户最新修正原话（第五轮）：
--     「武器白板升级后给1次本命特效。升级蓝色固定给一个，其余的是跟其他词条随意抽的。」
--   ⇒ 现在：【只有升到精良(蓝, 1) 那一次固定给 1 条先登】，其余全是随机：
--     · 史诗(2) / 传奇(3) / 神话(4) / 至臻(5)：从池子里随机抽（先登仍在池里，有 XIANDENG_TICKETS 票）
--     · 世界生成 / Ctrl+Alt+4 重掷：**一律纯随机**（见 rollAffixesForTier 的 useForce 参数）
--   ★ 4 把地图武器不在此表：它们各有 2 个本命词条，全部走随机池。
--   ★ 与「斩杀率」无关：先登只加额外攻击次数，斩杀率恒 65%，见 xiandengMult。
--
--   ★★ 2026-10-16 用户复核【为什么先登抽到的感觉那么频繁？每次都给？】
--      实测（tools 探针 probe_xiandeng.py，20 万次 rollAffix）：
--        · 池子 = 6 技能 + 9 百分比 + 1 武器技能 + 1 先登 = 17 票
--          ⇒ 单次随机抽到先登 = 5.88%（实测 5.83%）
--        · 玩家自己进阶共 5 抽：tier1【固定给】+ tier2/3/4/5 各随机
--          ⇒ 再抽到至少 1 次的概率 = 1 − 0.9412^4 ≈ 21.3%
--          ⇒ 全程期望条数 = 1 + 4×0.0588 ≈ 1.23 条
--      ⇒ 「每次都出」的体感只来自精良那一次 100%，其余档与其它词条【共用同一池子】。
--      用户定案（2026-10-16）：「其余的要跟别的词条共用词条池」⇒ 本表与
--      XIANDENG_TICKETS=1 都【保持不变】（先登不额外多拿票、也不独占档位）。
--------------------------------------------------------------------------
WB_RHT.FORCE_SPECIAL = {
	[WB_RHT.FULLTYPE] = { tiers = { 1 }, key = "Xiandeng" },
}

-- 第 tier 阶是不是「固定给特效」的档；是则返回该词条键，否则 nil
function WB_RHT.forcedSpecialFor(fullType, tier)
	local M = WB_RHT.FORCE_SPECIAL
	if type(M) ~= "table" or type(fullType) ~= "string" then return nil end
	local e = M[fullType]
	if type(e) ~= "table" or type(e.key) ~= "string" then return nil end
	if type(tier) ~= "number" then tier = tonumber(tier) end
	if type(tier) ~= "number" then return nil end
	tier = math.floor(tier)
	local list = e.tiers
	if type(list) ~= "table" then return nil end
	for i = 1, #list do
		local t = tonumber(list[i])
		if t ~= nil and math.floor(t) == tier then return e.key end
	end
	return nil
end

--------------------------------------------------------------------------
-- ★★ 本命特效的「基础值」与换算（2026-10-15）
--   每一个本命词条 = 一条原生特效的数值往上走一截。这里放【基础值】与【换算函数】，
--   特效模块（server/*.lua）与 tooltip 都读这一份，保证「显示的」＝「生效的」。
--   改数值只改这里（各特效文件里的同名常量已改成引用本表）。
--------------------------------------------------------------------------
WB_RHT.FX = {
	MomentumChance  = 10,    -- [气势] 触发几率 %
	MomentumEndur   = 2,     -- [气势] 回复耐力 %
	StunChance      = 10,    -- [僵直] 触发几率 %
	ResonanceChance = 20,    -- [同心] 触发几率 %
	ResonanceCdmg   = 200,   -- [同心] 爆伤加成 %（一次「同心一击」额外再打 200% ⇒ 总伤害 ×3.0；
	                         --   见 server/DoubleStrike.lua：extra = 实测伤害 × cdmg/100）
	SweepChance     = 15,    -- [横扫] 触发几率 %
	SweepTargets    = 6,     -- [横扫] 单次最多命中数（含本体）
	WangdaoChance   = 10,    -- [王道] 击倒几率 %
	WeifengChance   = 2,     -- [威风] 处决几率 %
	-- ★★ 2026-10-16 新增：10 把可锻造武器的原生特效基础值
	--   ★ 这里就是「基础值」的唯一出处：各特效脚本里的同名常量已改成读本表，
	--     tooltip 的动态行也读本表 ⇒ 「显示的」永远 = 「生效的」。
	LingdongPct     = 30,    -- [灵动] 二段伤害 = 第一段的 30%（词条累加，封顶 LINGDONG_CAP）
	-- ★★ 2026-10-16 重做：苗刀[浴血奋战] —— 周围敌人够多时不损失疲劳与耐力
	YuxueRadius     = 6,     -- [浴血奋战] 判定半径（格）
	YuxueNeed       = 5,     -- [浴血奋战] 半径内僵尸【超过】这个数（即 >= 6）才生效
	-- ★★ 2026-10-16：旧的 [浴血奋战] 数值（窗口/受击次数/震慑半径/伤害倍率/攻速倍率/持续）
	--   随重做一并删除；[决死] 的旧数值（无伤窗口/半径/血量阈值）同理。
	DaokeSecs       = 10,    -- [刀客] 流血持续（秒）
	DaokeDmg        = 20,    -- [刀客] 对流血目标伤害加成 %
	YinyingPct      = 200,   -- [影袭] 背刺【额外】伤害 %（总倍率 = 1 + N/100 = 3.0）——鱼肠剑[诡道] 的一部分
	ZhanjiChance    = 8,     -- [斩击] 一击必杀几率 %——鱼肠剑[诡道] 的另一部分
	KejishouxinPct  = 20,    -- [克己守心] 暴击率/暴击伤害/攻速加成 %（★ 2026-10-16 从 50 削弱到 20）
	WuweiRegen      = 0.3,   -- [无畏] 体力每秒回复 %（= 0.00005/tick × 60）
	WanrendiChance  = 10,    -- [万人敌] 触发几率 %
	WanrendiRadius  = 2,     -- [万人敌] 半径（格）
	-- ★★ 2026-10-16 新增：万人敌的伤害随范围内敌人数量上涨
	WanrendiPerEnemy = 20,   -- [万人敌] 半径内【每多 1 名敌人】这次伤害 +20%
	WanrendiCountCap = 10,   -- [万人敌] 计数封顶（最多算 10 名额外敌人 ⇒ 最高 +200% = ×3.0）
}

-- [灵动] 二段伤害比的封顶（每次抽到 +10~15%，最多 3 次 ⇒ 自然到 30+45=75，这里留到 60）
WB_RHT.LINGDONG_CAP = 60

-- 通用数值钳制（FX 上限、特效脚本共用）
function WB_RHT.clampNum(v, hi)
	v = tonumber(v)
	if type(v) ~= "number" then v = 0 end
	if type(hi) == "number" and v > hi then v = hi end
	return v
end

-- ★ 数值显示：最多两位小数，去掉末尾多余的 0 与小数点
--   （3.00 → "3"；3.15 → "3.15"；0.30 → "0.3"）
--   用于「%1 倍伤害」「体力每秒回复 %1%」这类本来就不是整数的行。
function WB_RHT.num(v)
	v = tonumber(v)
	if type(v) ~= "number" then return "0" end
	local s = string.format("%.2f", v)
	if s:find(".", 1, true) then
		s = s:gsub("0+$", "")
		s = s:gsub("%.$", "")
	end
	if s == "" then s = "0" end
	return s
end

-- ★ 本命特效实际数值 = 基础值 + 该词条的累计加成
--   name 取 WB_RHT.FX 的键（另有两个特殊项：FlameChance / PurifyChance）
--   list = 词条列表（parseAffix 的结果）；tier 只有净化用到
function WB_RHT.fxValue(name, list, tier)
	local V, V2 = WB_RHT.ownValueTotals(list)
	local F = WB_RHT.FX
	if name == "FlameChance"  then return WB_RHT.holyFlameChance(V.HolyFlame or 0) end
	if name == "PurifyChance" then return WB_RHT.purifyTotal(tier or 0, V.Purify or 0) end
	if name == "MomentumChance"  then return F.MomentumChance  + (V.Momentum  or 0) end
	if name == "MomentumEndur"   then return F.MomentumEndur   + (V2.Momentum or 0) end
	if name == "StunChance"      then return F.StunChance      + (V.Stun      or 0) end
	if name == "ResonanceChance" then return F.ResonanceChance + (V.Resonance or 0) end
	if name == "ResonanceCdmg"   then return F.ResonanceCdmg   + (V2.Resonance or 0) end
	if name == "SweepChance"     then return F.SweepChance     + (V.Sweep     or 0) end
	if name == "SweepTargets"    then return F.SweepTargets    + (V2.Sweep    or 0) end
	if name == "WangdaoChance"   then return F.WangdaoChance   + (V.Wangdao   or 0) end
	if name == "WeifengChance"   then return F.WeifengChance   + (V.Weifeng   or 0) end
	-- ★★ 2026-10-16 新增：10 把可锻造武器（分支与上面同构：基础值 + 本命词条累计）
	if name == "LingdongPct"    then return WB_RHT.clampNum(F.LingdongPct + (V.Lingdong or 0), WB_RHT.LINGDONG_CAP) end
	-- ★ 2026-10-16：苗刀[浴血奋战] 与 陌刀[决死] 已重做为纯机制型 ⇒ 这两条词条不再存在，
	--   对应的 fxValue 分支（YuxueSecs / JuesiMin）一并删除（特效脚本回落兜底值 = 不再用到）。
	if name == "DaokeSecs"      then return F.DaokeSecs     + (V.Daoke  or 0) end
	if name == "DaokeDmg"       then return F.DaokeDmg      + (V2.Daoke or 0) end
	-- [诡道]（鱼肠剑：原[影袭]+[斩击] 合并）——对外给的是【总倍率】（1 + 额外 200%/100 = 3.0）
	if name == "YinyingMult"    then return 1 + (F.YinyingPct   + (V.Yinying or 0)) / 100 end
	if name == "ZhanjiChance"   then return F.ZhanjiChance  + (V.Zhanji or 0) end
	if name == "KejishouxinPct" then return F.KejishouxinPct + (V.Kejishouxin or 0) end
	-- [无畏] 体力回复速度：按「基准 × (1 + 词条%/100)」放大（返回单位 = 每秒回复 %）
	if name == "WuweiRegen"     then return F.WuweiRegen * (1 + (V.Wuwei or 0) / 100) end
	if name == "WanrendiChance" then return F.WanrendiChance + (V.Wanrendi or 0) end
	-- ★★ 2026-10-16：[万人敌] 的伤害随范围内敌人数量上涨
	--   · WanrendiPerEnemy = 每多 1 名敌人 +N%
	--   · WanrendiMaxPct   = 计数封顶时的总加成%（= perEnemy × countCap，只给 tooltip 用）
	if name == "WanrendiPerEnemy" then return F.WanrendiPerEnemy end
	if name == "WanrendiMaxPct"   then return F.WanrendiPerEnemy * F.WanrendiCountCap end
	return F[name] or 0
end

-- 便捷：直接读一件武器上的本命特效值（特效模块用）
function WB_RHT.fxOfWeapon(name, w, tier)
	local list = nil
	if w ~= nil then
		local ok, md = pcall(function() return w:getModData() end)
		if ok and md ~= nil then list = WB_RHT.parseAffix(md.WBRHT_AFFIX) end
	end
	if tier == nil and w ~= nil then tier = WB_RHT.tierOfItem(w) end
	return WB_RHT.fxValue(name, list, tier)
end

--------------------------------------------------------------------------
-- ★ 多武器档案（2026-10-14 新增；2026-10-16 扩到 14 把）
--    除汉环首刀之外，所有走品阶/词条系统的武器都在这里登记：
--      · 4 把「地图刷新、不能锻造」：重铸的灰烬使者 / 秦皇剑 / 少女之枪 / 环氧玻璃引拔棒
--      · 10 把「可锻造」      ：唐横刀 / 苗刀 / 柳叶刀 / 八面汉剑 / 鱼肠剑 /
--                              斩马刀 / 陌刀 / 一身是胆 / 霸王槊 / 大夏龙雀
--    它们共用同一套机制，区别只在【原生特效行的解锁节奏】：
--      优秀   只显示一部分原生特效行（藏掉最后 hide 行）
--      精良   解锁被藏的行 ⇒ 原生特效全开
--      史诗起 每次进阶抽 1 条随机词条（跟环首刀同一套池子、同一套星级规则）
--    字段
--      key      原生 tooltip 翻译键          offKey  总开关关闭时的 tooltip 键
--      perk     本武器专属技能（进词条池）    native  原生特效行数
--      hide     优秀档藏起几行（默认 1）      unlock  解锁被藏行所需品阶（默认 1）
--      rollFrom 从第几阶起抽随机词条（默认 2）
--      dyn      可选：个别行文案随品阶变化 { [行号] = { key = ..., args = fn(tier) } }
--------------------------------------------------------------------------
WB_RHT.PROFILES = {
	["Base.Ashbringer"] = {
		key = "Tooltip_fr", offKey = "Tooltip_wbofftip_fr",
		perk = "LongBlade", native = 3, hide = 1, unlock = 1, rollFrom = 2,
		-- ★★ 本命词条（2026-10-15 用户定案）：圣焰 + 净化
		--   · 圣焰：每次抽到 点燃几率 +5~10%（基准 = 武器脚本 FireStartingChance = 25，封顶 55）
		--   · 净化：每次抽到 触发几率 +2~4%（基准 = 品阶曲线 1%→6%，封顶 30）
		--   · 「圣洁」不进池（回退比例由固定曲线驱动，保持原样）
		--   本命词条【不独占池子】：与通用技能/百分比词条同池竞争，靠 OWN_TICKETS 多拿票。
		own = { "HolyFlame", "Purify" },
		dyn = {
			[1] = { key = "WB_FR_flame",
				args = function(t, affixes) return { WB_RHT.fxValue("FlameChance", affixes) } end },
			[2] = { key = "WB_FR_purify",
				args = function(t, affixes) return { WB_RHT.fxValue("PurifyChance", affixes, t) } end },
			[3] = { key = "WB_FR_holy",
				args = function(t, affixes)
					local h = 0
					if type(affixes) == "table" and WB_RHT.affixTotals ~= nil then
						local tot = WB_RHT.affixTotals(affixes)
						h = tot.Holy or 0
					end
					return { WB_RHT.holyPct(h) }
				end },
		},
	},
	["Base.Hanjian"] = {
		key = "Tooltip_ha", offKey = "Tooltip_wbofftip_ha",
		perk = "LongBlade", native = 3, hide = 1, unlock = 1, rollFrom = 2,
		-- ★★ 本命词条：王道 + 威风（第 3 行「高贵」是技能经验翻倍，没有数值可涨，不进池）
		own = { "Wangdao", "Weifeng" },
		dyn = {
			[1] = { key = "WB_HA_wangdao",
				args = function(t, affixes) return { WB_RHT.fxValue("WangdaoChance", affixes) } end },
			[2] = { key = "WB_HA_weifeng",
				args = function(t, affixes) return { WB_RHT.fxValue("WeifengChance", affixes) } end },
		},
	},
	["Base.Maiduo`s Spear"] = {
		key = "Tooltip_ma", offKey = "Tooltip_wbofftip_ma",
		perk = "Spear", native = 2, hide = 1, unlock = 1, rollFrom = 2,
		-- ★★ 本命词条：同心 + 横扫
		--   · 同心：每次抽到 几率 +5~10% / 爆伤 +20~40%
		--   · 横扫：每次抽到 几率 +2~5% / 目标数 +1~2
		own = { "Resonance", "Sweep" },
		dyn = {
			[1] = { key = "WB_MA_resonance",
				args = function(t, affixes)
					return { WB_RHT.fxValue("ResonanceChance", affixes), WB_RHT.fxValue("ResonanceCdmg", affixes) }
				end },
			[2] = { key = "WB_MA_sweep",
				args = function(t, affixes)
					return { WB_RHT.fxValue("SweepChance", affixes), WB_RHT.fxValue("SweepTargets", affixes) }
				end },
		},
	},
	["Base.Epoxy Fiberglass Stick"] = {
		key = "Tooltip_hu", offKey = "Tooltip_wbofftip_hu",
		perk = "Blunt", native = 2, hide = 1, unlock = 1, rollFrom = 2,
		-- ★★ 本命词条：气势 + 僵直
		--   · 气势：每次抽到 几率 +2~5% / 回复耐力 +1~2%
		--   · 僵直：每次抽到 几率 +5~10%
		own = { "Momentum", "Stun" },
		dyn = {
			[1] = { key = "WB_HU_momentum",
				args = function(t, affixes)
					return { WB_RHT.fxValue("MomentumChance", affixes), WB_RHT.fxValue("MomentumEndur", affixes) }
				end },
			[2] = { key = "WB_HU_stun",
				args = function(t, affixes) return { WB_RHT.fxValue("StunChance", affixes) } end },
		},
	},

	------------------------------------------------------------------------
	-- ★★ 10 把【可锻造】武器（2026-10-16 新增）
	--
	--   用户定案：「把其余锻造类武器全部加进词条系统」，深度 = 完整对齐 4 把地图武器。
	--   节奏与 4 把地图武器一致：
	--     优秀(0)  原生特效行【封印】（只有一句话介绍 + 「【未觉醒】击杀 0 / 50 后解锁…」）
	--     精良(1)  解锁原生特效行 ⇒ 特效开始生效（用户原话「升级1次给特效」）
	--     史诗(2)起 每进阶随机抽 1 条词条（rollFrom = 2）
	--   与环首刀的差别：这 10 把【不】进 FORCE_SPECIAL ——
	--     它们各有自己的本命词条，全部走随机池（和 4 把地图武器一样）。
	--   native/hide/unlock：
	--     这 10 把现在**全部**是 native = 1, hide = 1, unlock = 1（优秀封印、精良解锁）。
	--     （2026-10-16 之前鱼肠剑是唯一 native = 2 的双原生行武器；用户要求把
	--      [影袭]+[斩击] 合并成一条 [诡道] 后，也变成单行了。）
	--   ★ 每个 deftype 的数值基准都来自 WB_RHT.FX，动态行只吃 fxValue()
	--     ⇒ 改数值只改 FX / OWN_AFFIX 一处。
	------------------------------------------------------------------------

	-- ── 唐横刀 ── [灵动] 二段伤害 30%
	["Base.Tangdao"] = {
		key = "Tooltip_ta", offKey = "Tooltip_wbofftip_ta",
		perk = "LongBlade", native = 1, hide = 1, unlock = 1, rollFrom = 2,
		own = { "Lingdong" },
		dyn = {
			[1] = { key = "WB_TA_lingdong",
				args = function(t, affixes) return { WB_RHT.fxValue("LingdongPct", affixes) } end },
		},
	},
	-- ── 苗刀（戚家刀）── [浴血奋战]
	-- ★★ 2026-10-16 重做：周围敌人够多时【不损失疲劳与耐力】——
	--   纯机制型、无数值可涨 ⇒ 不进 own 池。
	--   文案写死在 Tooltip_mi 里（用户要求只写那句话，不列数字）⇒ 无 dyn。
	-- ★★ 2026-10-16 夜 用户定案：「不抽特效（抽特效价值没提升）的那几个武器 要多一个词条次数，
	--   默认其他武器不是第一次给特效，第二次给加强特效吗？你就按照第二次给词条这样。」
	--   ⇒ 这类武器【不抽特效】⇒ 精良(1) 那一档没有本命特效可给 ⇒ 改为也给 1 条普通词条，
	--     也就是把 rollFrom 从 2 提前到 1（比同族武器多一次词条机会，与环首刀同为 5 条）。
	["Base.Miaodao"] = {
		key = "Tooltip_mi", offKey = "Tooltip_wbofftip_mi",
		perk = "LongBlade", native = 1, hide = 1, unlock = 1, rollFrom = 1,
	},
	-- ── 柳叶刀 ── [刀客] 流血 + 对流血目标加成
	["Base.Liuyedao"] = {
		key = "Tooltip_li", offKey = "Tooltip_wbofftip_lyd",
		perk = "LongBlade", native = 1, hide = 1, unlock = 1, rollFrom = 2,
		own = { "Daoke" },
		dyn = {
			[1] = { key = "WB_LI_daoke",
				args = function(t, affixes)
					return { WB_RHT.fxValue("DaokeSecs", affixes), WB_RHT.fxValue("DaokeDmg", affixes) }
				end },
		},
	},
	-- ── 八面汉剑 ── [君子] 命中废腿（僵尸只能爬行）
	--   纯机制型，无数值可涨 ⇒ 无 own / 无 dyn（2026-10-16 用户定案：不可以抽）
	--   ★ rollFrom = 1：不抽特效 ⇒ 精良那一档没有本命特效可给，改为给 1 条普通词条
	--     （用户定案「不抽特效的那几个武器要多一个词条次数」，见苗刀处注释）。
	["Base.Taishanbaohuan"] = {
		key = "Tooltip_tai", offKey = "Tooltip_wbofftip_tai",
		perk = "LongBlade", native = 1, hide = 1, unlock = 1, rollFrom = 1,
	},
	-- ── 鱼肠剑 ── [诡道]（★ 2026-10-16：原[影袭]+[斩击] 两行合并成一条原生行，机制不变）
	--   背刺 3 倍 + 8% 一击必杀；两个本命词条（影袭 / 斩击）照旧可抽。
	["Base.Yuchangjian"] = {
		key = "Tooltip_yu", offKey = "Tooltip_wbofftip_yu",
		perk = "LongBlade", native = 1, hide = 1, unlock = 1, rollFrom = 2,
		own = { "Yinying", "Zhanji" },
		dyn = {
			[1] = { key = "WB_YU_guidao",
				args = function(t, affixes)
					return { WB_RHT.num(WB_RHT.fxValue("YinyingMult", affixes)),
					         WB_RHT.fxValue("ZhanjiChance", affixes) }
				end },
		},
	},
	-- ── 斩马刀 ── [克己守心]
	-- ★ 2026-10-16 用户定案【削弱】：50% → 20%（跑尸：暴击率/暴击伤害；走尸·慢速：攻速）。
	--   基准值改在 WB_RHT.FX.KejishouxinPct（20），本命词条仍是每次 +10~15%。
	["Base.Zhanmadao"] = {
		key = "Tooltip_zmd", offKey = "Tooltip_wbofftip_zmd",
		perk = "LongBlade", native = 1, hide = 1, unlock = 1, rollFrom = 2,
		own = { "Kejishouxin" },
		dyn = {
			[1] = { key = "WB_ZMD_kejishouxin",
				args = function(t, affixes)
					local v = WB_RHT.fxValue("KejishouxinPct", affixes)
					return { v, v }
				end },
		},
	},
	-- ── 陌刀 ── [决死]
	-- ★★ 2026-10-16 重做：不会因恐惧 / 受伤疼痛而降攻速与伤害 ——
	--   纯机制型、无数值可涨 ⇒ 不进 own 池。
	--   文案写死在 Tooltip_mo 里 ⇒ 无 dyn。
	--   ★ rollFrom = 1：不抽特效 ⇒ 精良那一档改给 1 条普通词条（同苗刀）。
	["Base.Modao"] = {
		key = "Tooltip_mo", offKey = "Tooltip_wbofftip_mo",
		perk = "LongBlade", native = 1, hide = 1, unlock = 1, rollFrom = 1,
	},
	-- ── 一身是胆 ── [无畏]（长矛）
	["Base.Zilongchangqiang"] = {
		key = "Tooltip_zi", offKey = "Tooltip_wbofftip_zi",
		perk = "Spear", native = 1, hide = 1, unlock = 1, rollFrom = 2,
		own = { "Wuwei" },
		-- ★★ 2026-10-16 用户定案：不吃「勇气」与「耐力消耗」两条百分比词条。
		--   [无畏] 自身就是「永不恐惧（= 勇气）+ 体力回复」，这两条对它纯属冗余
		--   （用户原话：「一身是胆 不要加勇气和耐力减免，自身特效就是这个效果」）。
		--   三处一起挡：池子不抽 / tooltip 不显示 / 不生效（见 WB_RHT.statBanned）。
		banStat = { FearRes = true, EndurRes = true },
		dyn = {
			[1] = { key = "WB_ZI_wuwei",
				args = function(t, affixes)
					return { WB_RHT.num(WB_RHT.fxValue("WuweiRegen", affixes)) }
				end },
		},
	},
	-- ── 霸王槊 ── [万人敌]（长矛）
	["Base.Mashuo"] = {
		key = "Tooltip_mas", offKey = "Tooltip_wbofftip_mas",
		perk = "Spear", native = 1, hide = 1, unlock = 1, rollFrom = 2,
		own = { "Wanrendi" },
		dyn = {
			[1] = { key = "WB_MAS_wanrendi",
				args = function(t, affixes)
					-- ★ 2026-10-16 新增第 3/4 个参数：每多 1 名敌人 +N% / 封顶 +N%
					return { WB_RHT.fxValue("WanrendiChance", affixes),
					         WB_RHT.fxValue("WanrendiRadius", affixes),
					         WB_RHT.fxValue("WanrendiPerEnemy", affixes),
					         WB_RHT.fxValue("WanrendiMaxPct", affixes) }
				end },
		},
	},
	-- ── 大夏龙雀 ── [天道] 纯机制型，无数值可涨 ⇒ 无 own / 无 dyn
	--   ★ rollFrom = 1：不抽特效 ⇒ 精良那一档改给 1 条普通词条（同苗刀）。
	["Base.Daxialongque"] = {
		key = "Tooltip_da", offKey = "Tooltip_wbofftip_da",
		perk = "LongBlade", native = 1, hide = 1, unlock = 1, rollFrom = 1,
	},
}

function WB_RHT.profileOf(fullType)
	if type(fullType) ~= "string" then return nil end
	local P = WB_RHT.PROFILES
	if P == nil then return nil end
	return P[fullType]
end

-- ★★ 2026-10-16 用户定案：个别武器【不吃】某些百分比词条。
--   档案里写一行 `banStat = { FearRes = true, EndurRes = true }` 即生效，三处一起挡：
--     ① 抽取：rollAffix 构造池子时跳过（世界生成 / 玩家进阶 / Ctrl+Alt+4 重掷 全走它）
--     ② 显示：profileTooltip 的词条行直接不输出
--     ③ 生效：WB_StatAffix.statTotals 收集时跳过（老存档里已经抽到的也一并失效，
--             不留「看不见却在生效」的隐形词条）
--   为什么用「排除」而不是给武器配独立池：这几种词条对个别武器是【冗余】的 ——
--   例：一身是胆的 [无畏] 自带「永不恐惧」（= 勇气）与体力回复，
--   再抽「勇气 / 耐力消耗」没有意义（用户原话：「不要加勇气和耐力减免，自身特效就是这个效果」）。
function WB_RHT.statBanned(fullType, k)
	if type(k) ~= "string" then return false end
	local p = WB_RHT.profileOf(fullType)
	if p == nil then return false end
	local b = p.banStat
	return type(b) == "table" and b[k] == true
end

-- 该武器的专属技能（没档案就回落到环首刀的长刀）
function WB_RHT.perkFor(fullType)
	local p = WB_RHT.profileOf(fullType)
	if p ~= nil and type(p.perk) == "string" then return p.perk end
	return WB_RHT.WEAPON_PERK
end

-- 总开关关闭时 EffectsSwitch 写进 Tooltip 字段的那个键
function WB_RHT.offKeyFor(fullType)
	local p = WB_RHT.profileOf(fullType)
	if p ~= nil and type(p.offKey) == "string" then return p.offKey end
	if fullType == WB_RHT.FULLTYPE then return WB_RHT.OFF_KEY end
	return nil
end

-- 灰烬使者 [净化] 触发几率：优秀 1% → 每进阶 +1% → 至臻神话 6%
WB_RHT.PURIFY_BASE = 1
WB_RHT.PURIFY_MAX  = 6
-- 灰烬使者 [净化] 的封顶（★ 2026-10-16 用户定案复述并核准）
--   用户原话：「净化 只加概率 要有冷却不然无敌了」
--   ⇒ 本词条【只加触发概率】，不缩冷却、不加点燃目标数；「圣光烈焰」的
--     10 秒冷却（PermanentWeaponEffects.FIREWALL_COOLDOWN）保持不变 ——
--     它才是真正的强度闸门（长刀每 10 秒约 15 次命中：6% 时约 60% 的冷却段
--     能打出来，22% 时约 98%，再往上加几率几乎全被冷却吃掉）。
--   实际可达上限 = 基础 6（至臻）+ 4 条净化 × 4% = 22%
--     （灰烬 rollFrom=2 ⇒ 史诗/传奇/神话/至臻各 1 抽，共 4 条）
--   PURIFY_CAP = 30 只是【防御性】上限，正常玩不会触及（防存档/调试改坏产生离谱数值）。
WB_RHT.PURIFY_CAP  = 30

function WB_RHT.purifyChance(tier)
	if type(tier) ~= "number" then tier = tonumber(tier) end
	if type(tier) ~= "number" then tier = 0 end
	tier = math.floor(tier)
	if tier < 0 then tier = 0 end
	if tier > WB_RHT.MAX_TIER then tier = WB_RHT.MAX_TIER end
	local c = WB_RHT.PURIFY_BASE + tier
	if c > WB_RHT.PURIFY_MAX then c = WB_RHT.PURIFY_MAX end
	return c
end

-- ★ [净化] 实际几率 = 品阶曲线 + 「净化」词条累计（每次抽到 +2~4%），封顶 PURIFY_CAP
function WB_RHT.purifyTotal(tier, bonus)
	local c = WB_RHT.purifyChance(tier)
	local b = tonumber(bonus)
	if type(b) == "number" and b > 0 then c = c + b end
	if c > WB_RHT.PURIFY_CAP then c = WB_RHT.PURIFY_CAP end
	return math.floor(c + 0.5)
end

-- 灰烬使者 [圣洁]：每次击杀让尸毒进度回退的比例（词条「圣洁 +N」每点 +5%）
WB_RHT.HOLY_BASE = 0.05
WB_RHT.HOLY_STEP = 0.05
WB_RHT.HOLY_MAX  = 0.30

function WB_RHT.holyFraction(holy)
	if type(holy) ~= "number" then holy = tonumber(holy) end
	if type(holy) ~= "number" then holy = 0 end
	if holy < 0 then holy = 0 end
	local f = WB_RHT.HOLY_BASE + WB_RHT.HOLY_STEP * math.floor(holy)
	if f > WB_RHT.HOLY_MAX then f = WB_RHT.HOLY_MAX end
	return f
end

-- 显示用百分数（5 / 10 / 15 / …）
function WB_RHT.holyPct(holy)
	return math.floor(WB_RHT.holyFraction(holy) * 100 + 0.5)
end

-- ★ 灰烬使者 [圣焰]（2026-10-15 起可被本命词条提升）：
--   基础点燃几率 = 武器脚本 FireStartingChance（灰烬 = 25）。
--   「圣焰」词条每次抽到 +5~10%，累加后直接加到基准上，封顶 55%。
WB_RHT.FLAME_BASE = 25
WB_RHT.FLAME_MAX  = 55

-- bonus = 「圣焰」词条累计加成（百分点，不是点数）
function WB_RHT.holyFlameChance(bonus, base)
	if type(bonus) ~= "number" then bonus = tonumber(bonus) end
	if type(bonus) ~= "number" or bonus < 0 then bonus = 0 end
	local b = tonumber(base)
	if type(b) ~= "number" or b <= 0 then b = WB_RHT.FLAME_BASE end
	local c = b + bonus
	if c > WB_RHT.FLAME_MAX then c = WB_RHT.FLAME_MAX end
	return math.floor(c + 0.5)
end

--------------------------------------------------------------------------
-- ★「永不磨损」词条（不占用抽词条次数）
--   耐久低的锻造武器（ConditionMax <= condMax）在升到 tier 阶（史诗=2）时，
--   有 chance% 概率额外白送一条「永不磨损」：耐久从此不再下降。
--   后面每一阶进阶都会再掷一次（所以总体是「高概率」）。
--------------------------------------------------------------------------
WB_RHT.UNBREAK_PERK = "Unbreakable"
WB_RHT.UNBREAK      = { tier = 2, chance = 50, condMax = 20 }

--------------------------------------------------------------------------
-- ★★ 随机生成（2026-10-14 新增）：掉落 / 锻造 / 产出的新武器
--    直接带【随机品阶 + 对应数量的随机词条】，任何品阶都可能出（越高越稀有）。
--    触发：武器第一次出现在玩家视野（背包 / 手里的容器）时掷一次，之后永久固定。
--      · 掉落（僵尸、容器、地图刷新）  → 拾取时掷
--      · 锻造 / 配方产出 / 任何新造出来的 → 出现在背包时掷
--    实现见 server/WB_RingHiltTier.lua 的 rollSpawn()（新武器 = 无击杀/无品阶/无词条）。
--------------------------------------------------------------------------
WB_RHT.SPAWN = {
	enabled   = true,
	-- 各品阶出现权重（1=优秀 2=精良 3=史诗 4=传奇 5=神话 6=至臻神话）
	--   默认 26/26/20/15/9/4 ⇒ 优秀 26%、至臻神话 4%（任何品阶都可能，越高越稀有）
	weights   = { 26, 26, 20, 15, 9, 4 },
	-- 品阶 >= 该值时，掷出后在玩家头顶提示一行「获得【品阶】武器名」
	announceFrom = 3,
}

-- 按权重掷一个品阶（返回 0..MAX_TIER）
function WB_RHT.rollTierForSpawn()
	local wt = WB_RHT.SPAWN.weights
	if type(wt) ~= "table" then return 0 end
	local total = 0
	for i = 1, WB_RHT.MAX_TIER + 1 do
		local v = wt[i]
		if type(v) ~= "number" then v = tonumber(v) end
		if type(v) == "number" and v > 0 then total = total + v end
	end
	if total <= 0 then return 0 end
	local r = ZombRand(total) + 1
	local acc = 0
	for i = 1, WB_RHT.MAX_TIER + 1 do
		local v = wt[i]
		if type(v) ~= "number" then v = tonumber(v) end
		if type(v) == "number" and v > 0 then
			acc = acc + v
			if r <= acc then return i - 1 end
		end
	end
	return 0
end

-- 这件武器「天生就是 tier 阶」时该带几条词条
-- = 按正常进阶节奏，从 1 阶一路升到 tier 阶会抽到几条
function WB_RHT.affixCountFor(fullType, tier)
	if type(tier) ~= "number" then tier = tonumber(tier) end
	if type(tier) ~= "number" then return 0 end
	tier = math.floor(tier)
	if tier < 0 then tier = 0 end
	if tier > WB_RHT.MAX_TIER then tier = WB_RHT.MAX_TIER end
	local n = 0
	for t = 1, tier do
		if WB_RHT.shouldRoll(fullType, t) then n = n + 1 end
	end
	return n
end

--------------------------------------------------------------------------
-- 小工具
--------------------------------------------------------------------------

local function T(key)
	if type(key) ~= "string" or key == "" then return nil end
	-- ★★ B42 的 Translator.getTextInternal 是纯前缀分派（字节码实证）：
	--   键必须以 Tooltip_ 等白名单前缀开头才会去对应 map 查；不匹配任何前缀的键
	--   连查都不查，直接按缺失返回键名。我们自定义键以 WB_ 开头，因此统一补上
	--   Tooltip_ 前缀（Tooltip.json 里的键也是 Tooltip_WB_*，两边对应）。
	local q = key
	if q:sub(1, 3) == "WB_" then q = "Tooltip_" .. q end
	-- ★★ 2026-10-15 修 console 刷屏 WARN（本轮实测 5000+ 条）：
	--   引擎载入翻译时会把模板里的 %N 规范化成 Java 位置格式（%1 → %1$s）。
	--   这时若【零参】调 getText 取模板，Translator 内部 String.formatted 会因缺参抛
	--   MissingFormatArgumentException，被 reportMissingArgumentsFromPastAbuse 当成
	--   「误用」打到 console（"ERROR: Missing arguments for \"Tooltip_...\""）。
	--   对策：固定传 4 个「回填占位符」当哑参 —— 引擎把 %1$s 还原成 "%1"、%2$s→"%2"、
	--   %3$s→"%3"、%4$s→"%4"、%%→"%"（Java 忽略多余实参，不会抛异常、也不会报缺参）。
	--   ★★ 2026-10-16：哑参必须 >= 模板里用到的【最大占位序号】。Translator.getText 内部
	--   是 `text.formatted(fixupArgs(args))`（即 String.format），Java 对「索引超界的
	--   位置占位」抛 MissingFormatArgumentException；引擎 catch 住只打一条 console WARN
	--   并把【原始模板】原样返回（此时 %4$s 没被还原成 %4）⇒ fmt() 按 %4 去替换时会
	--   把 "%4" 吃掉、把尾部 "$s" 留在界面上（就是「残留 $s」那个观感 bug）。
	--   ⇒ 霸王槊 [万人敌] 的动态行用到 %4，所以这里给到 %4。
	--   于是拿到的仍是【含 %N 的干净模板】，照旧交给 fmt() 用 Lua 的 tostring 填值
	--   （不把真实实参直接丢给 getText 的原因：Kahlua 的 number 到 Java 是 Double，
	--    虽然 Translator.fixupArgs 会把整数值转成 "5"，但走 Lua 这一层更可控）。
	local ok, s = pcall(getText, q, "%1", "%2", "%3", "%4")
	-- 注意：getText 未命中时返回【查询键 q】本身，所以回落判断要跟 q 比（不是跟 key 比），
	-- 否则补前缀后会把 "Tooltip_WB_..." 当成有效译文显示出来。
	if ok and type(s) == "string" and s ~= "" and s ~= q then return s end
	return nil
end
WB_RHT.text = T

local function rtrim(s) return (s:gsub("[ \t]+$", "")) end

local function rfindSub(s, pat)
	local n = #pat
	if n == 0 or #s < n then return nil end
	for i = #s - n + 1, 1, -1 do
		if s:sub(i, i + n - 1) == pat then return i end
	end
	return nil
end

local function fmt(s, a, b, c, d)
	if type(s) ~= "string" then return s end
	-- ★★ 引擎载入翻译时会把模板里的 %N 规范化成 Java 位置格式 %N$s（2026-10-15 实证：
	--   游戏里显示「额外攻击 +5$s」「累计击杀 4800$s」）。所以这里匹配 %N / %N$s 两种写法，
	--   替换成参数后 $s 不会再残留。
	-- ★ 2026-10-16：[万人敌] 那行要 4 个参数（几率/半径/每名敌人加成/封顶），所以扩到 %4。
	local function rep(n)
		local v = ({ a, b, c, d })[tonumber(n)]
		if v == nil then return nil end
		return tostring(v)
	end
	s = s:gsub("%%(%d)%$?s?", rep)
	return s
end
WB_RHT.fmt = fmt

-- 从「[圣洁]： 每次击杀…」里取出技能名（圣洁）。半角/全角方括号都认。
local function lineName(ln)
	if type(ln) ~= "string" then return nil end
	local a = ln:find("[", 1, true)
	local b = ln:find("]", 1, true)
	if a == nil or b == nil or b <= a + 1 then
		a = ln:find("［", 1, true)
		b = ln:find("］", 1, true)
	end
	if a == nil or b == nil or b <= a + 1 then return nil end
	return ln:sub(a + 1, b - 1)
end
WB_RHT.lineName = lineName

-- 用「、」拼一串名字（不用 table.concat，避免 Kahlua 差异）
local function joinNames(list)
	if type(list) ~= "table" or #list == 0 then return nil end
	local s = ""
	for i = 1, #list do
		local v = list[i]
		if type(v) == "string" and v ~= "" then
			if s ~= "" then s = s .. "、" end
			s = s .. v
		end
	end
	if s == "" then return nil end
	return s
end
WB_RHT.joinNames = joinNames

--------------------------------------------------------------------------
-- 品阶查询
--------------------------------------------------------------------------

function WB_RHT.tierInfo(t)
	if type(t) ~= "number" then t = tonumber(t) end
	if type(t) ~= "number" then t = 0 end
	t = math.floor(t)
	if t < 0 then t = 0 end
	if t > WB_RHT.MAX_TIER then t = WB_RHT.MAX_TIER end
	return WB_RHT.TIERS[t + 1], t
end

function WB_RHT.tierLabel(t)
	local info = WB_RHT.tierInfo(t)
	return T(info.key) or info.cn
end

function WB_RHT.tierRGB(t)
	local info = WB_RHT.tierInfo(t)
	return info.rgb
end

function WB_RHT.multOf(t)
	local info = WB_RHT.tierInfo(t)
	return info.mult
end

function WB_RHT.tierOfKills(k)
	if type(k) ~= "number" then k = tonumber(k) end
	if type(k) ~= "number" then k = 0 end
	local t = 0
	for i = 2, #WB_RHT.TIERS do
		if k >= WB_RHT.TIERS[i].kills then t = i - 1 else break end
	end
	return t
end

function WB_RHT.nextKills(t)
	local info, idx = WB_RHT.tierInfo(t)
	if idx >= WB_RHT.MAX_TIER then return nil end
	return WB_RHT.TIERS[idx + 2].kills
end

-- ★★ 2026-10-15 用户定案：先登的「直接斩杀」几率【固定 65%】。
--   原式 = EXEC_BASE(65) × 品阶倍率，封顶 99% ⇒ 史诗(×2) 起就已经 99%，"升级会加斩杀率"。
--   用户原话：「先登的概率斩杀已经很高了 升级不要加斩杀率」⇒ 现在：
--     · 不随品阶倍率变化（精良/史诗/传奇/神话/至臻 全是 65%）
--     · 也不受「先登」词条影响（词条只加【额外攻击次数】，见 xiandengMult）
--   参数 mult 保留只为不动调用点；mult<=0（优秀白板档）仍返回 0。
function WB_RHT.execChanceForMult(mult)
	if type(mult) ~= "number" then mult = tonumber(mult) end
	if type(mult) ~= "number" or mult <= 0 then return 0 end
	return WB_RHT.EXEC_BASE
end

function WB_RHT.execChance(t) return WB_RHT.execChanceForMult(WB_RHT.multOf(t)) end

function WB_RHT.extraTargets(t) return WB_RHT.multOf(t) end

-- 把 mult 夹到安全范围内（词条叠满也不失控）
function WB_RHT.clampMult(mult)
	if type(mult) ~= "number" then mult = tonumber(mult) end
	if type(mult) ~= "number" then return 0 end
	mult = math.floor(mult)
	if mult < 0 then mult = 0 end
	if mult > WB_RHT.MAX_MULT then mult = WB_RHT.MAX_MULT end
	return mult
end

function WB_RHT.offPrefix() return T(WB_RHT.OFF_PREFIX) or "" end

--------------------------------------------------------------------------
-- 武器当前品阶 / 原生特效行解锁（server 各特效文件共用）
--------------------------------------------------------------------------

-- 读一件武器当前的品阶：优先 item modData.WBRHT_TIER，其次按击杀数折算。
-- （没有 modData 的新武器 = 0 = 优秀，正好是设计上的默认档。）
function WB_RHT.tierOfItem(w)
	if w == nil then return 0 end
	local md = nil
	local ok = pcall(function() md = w:getModData() end)
	if not ok or md == nil then return 0 end
	local t = 0
	local v = tonumber(md.WBRHT_TIER)
	if type(v) == "number" then
		t = math.floor(v)
		if t < 0 then t = 0 end
		if t > WB_RHT.MAX_TIER then t = WB_RHT.MAX_TIER end
	end
	local k = tonumber(md.WBRHT_KILLS)
	if type(k) == "number" then
		local tk = WB_RHT.tierOfKills(k)
		if tk > t then t = tk end
	end
	return t
end

-- 原生特效行（1 起）在第几阶解锁；0 = 一开始就有
function WB_RHT.lineTier(fullType, i)
	local p = WB_RHT.profileOf(fullType)
	if p == nil then return 0 end
	if type(i) ~= "number" then i = tonumber(i) end
	if type(i) ~= "number" then return 0 end
	i = math.floor(i)
	local n = p.native or 0
	local hide = p.hide or 1
	local first = n - hide + 1
	if first < 1 then first = 1 end
	if i < first then return 0 end
	local u = p.unlock or 1
	if u < 0 then u = 0 end
	return u
end

-- 这件武器现在解锁第 i 条原生特效了吗
function WB_RHT.lineUnlocked(w, fullType, i)
	local need = WB_RHT.lineTier(fullType, i)
	if need <= 0 then return true end
	return WB_RHT.tierOfItem(w) >= need
end

-- 这个品阶刚好解锁了哪几条原生特效行（给进阶提示用）
function WB_RHT.unlockedLineNames(fullType, tier)
	local p = WB_RHT.profileOf(fullType)
	if p == nil then return {} end
	local raw = T(p.key)
	if type(raw) ~= "string" or raw == "" then return {} end
	raw = raw:gsub("%%%%", "%%")
	local out = {}
	local n = 0
	local a = 1
	while true do
		local b = raw:find("\n", a, true)
		local ln = b and raw:sub(a, b - 1) or raw:sub(a)
		if ln:sub(1, 1) == "[" or ln:sub(1, #"［") == "［" then
			n = n + 1
			if WB_RHT.lineTier(fullType, n) == tier then
				local nm = lineName(ln)
				if nm then out[#out + 1] = nm end
			end
		end
		if not b then break end
		a = b + 1
	end
	return out
end

-- ★ 这件物品的【权威显示名】—— 优先走 ItemName.json 的翻译表
--   （getItemNameFromFullType，本体 Lua 自己在用的全局函数），拿不到才回落到物品脚本名。
--
--   ★★ 为什么不能用 getScriptItem():getDisplayName()（2026-10-14 修）：
--     反编译 zombie/scripting/objects/Item.getDisplayName() 只有三行 ——
--         return (displayName 为空) ? getFullName() : displayName;
--     它【不查翻译】，返回的是脚本里的原文，甚至可能直接是 module.type：
--         HanHuanshoudao → "Base.HanHuanshoudao"（结尾就是个 o！）
--         Hanjian        → "Base.Hanjian"
--         Ashbringer     → "Ashbringer"（英文，且脚本里没有 DisplayName 的武器会给 fullName）
--     写回名字 / 拼进提示就变成「汉环首刀 o」「Base.Hanjian」这种垃圾。
--   ⇒ 改用 getItemNameFromFullType(fullType)：查 ItemName.json（"Base.Ashbringer" → "重铸的灰烬使者"），
--     命中就是干净的中文名；未命中时它内部会回落脚本名并缓存，所以再判一次 != fullType。
function WB_RHT.canonicalName(w)
	if w == nil then return nil end
	local ft = nil
	pcall(function() ft = w:getFullType() end)
	if type(ft) == "string" and ft ~= "" then
		local ok, n = pcall(getItemNameFromFullType, ft)
		if ok and type(n) == "string" and n ~= "" and n ~= ft then return n end
	end
	local ok2, n2 = pcall(function()
		local si = w:getScriptItem()
		if si == nil then return nil end
		return si:getDisplayName()
	end)
	if ok2 and type(n2) == "string" and n2 ~= "" and n2 ~= ft and n2 ~= ("Base." .. tostring(ft)) then
		return n2
	end
	return nil
end

-- 从物品名里取「本体名」（优先物品脚本名，回落：剥掉品阶与状态后缀）
function WB_RHT.baseNameOf(w)
	if w == nil then return nil end
	local canon = WB_RHT.canonicalName(w)
	if type(canon) == "string" and canon ~= "" then return canon end
	local ok, n = pcall(function() return w:getDisplayName() end)
	if not ok or type(n) ~= "string" then return nil end
	return (WB_RHT.cleanName(n))
end

--------------------------------------------------------------------------
-- 词条
--------------------------------------------------------------------------

function WB_RHT.perkLabel(key)
	if type(key) ~= "string" then return "" end
	return T("WB_Perk_" .. key) or key
end

function WB_RHT.stars(n)
	if type(n) ~= "number" then n = tonumber(n) end
	if type(n) ~= "number" or n < 1 then n = 1 end
	if n > 3 then n = 3 end
	n = math.floor(n)
	-- ★ 必须用 ASCII '*'：中文字体没有 U+2605『★』字形（见 STAR_CHAR 注释）
	return string.rep(WB_RHT.STAR_CHAR, n)
end

-- 展示形式："★★★ 长刀 +3"；「永不磨损」是布尔词条，不显示 +N
-- ★ 百分比词条："★★ 伤害 +35%" / "★★ 亢奋 -35%"（减免类带负号）
function WB_RHT.affixText(a)
	if type(a) ~= "table" then return nil end
	local k, n = a.k, a.n
	if type(k) ~= "string" then return nil end
	if k == WB_RHT.UNBREAK_PERK then
		return WB_RHT.stars(1) .. " " .. WB_RHT.perkLabel(k)
	end
	if WB_RHT.isStatAffix(k) then
		if type(n) ~= "number" then n = tonumber(n) end
		if type(n) ~= "number" then n = 1 end
		n = math.floor(n)
		if n < 1 then n = 1 end
		if n > 3 then n = 3 end
		local v = tonumber(a.v)
		if v == nil then
			-- 旧数据没有 v：回落到该星级区间下限，保证显示不为空
			local r = WB_RHT.STAT_RANGES[k]
			v = (type(r) == "table" and type(r[n]) == "table") and r[n][1] or 20
		end
		v = math.floor(tonumber(v) or 20)
		if k == "MaxRange" then
			-- ★ 2026-10-15 用户定案：最大攻击范围显示 "+1 (10%) / +2 (20%) / +3 (30%)"
			--   （v 恒为 10/20/30，N = v/10；效果 = 武器最大攻击范围 ×(1+v%)）
			local nn = math.floor(v / 10 + 0.5)
			return WB_RHT.stars(n) .. " " .. WB_RHT.perkLabel(k) .. " +" .. nn
				.. " (" .. v .. "%)"
		end
		if WB_RHT.STAT_SIGN[k] == -1 then
			return WB_RHT.stars(n) .. " " .. WB_RHT.perkLabel(k) .. " -" .. v .. "%"
		end
		return WB_RHT.stars(n) .. " " .. WB_RHT.perkLabel(k) .. " +" .. v .. "%"
	end
	if WB_RHT.isOwnAffix(k) then
		-- ★★ 本命词条（2026-10-15）："★★ 圣焰 +7%" / "★★ 同心 +8% · 爆伤 +31%" / "★ 先登 +2"
		local d = WB_RHT.OWN_AFFIX[k]
		local v = tonumber(a.v)
		if v == nil then v = d.lo end
		v = math.floor(v)
		if type(n) ~= "number" then n = tonumber(n) end
		if type(n) ~= "number" then n = WB_RHT.ownStar(d.lo, d.hi, v) end
		n = math.floor(n)
		local s = WB_RHT.stars(n) .. " " .. WB_RHT.perkLabel(k)
		if d.cnt == true then s = s .. " +" .. v
		else s = s .. " +" .. v .. "%" end
		local v2 = tonumber(a.v2)
		if v2 ~= nil and type(d.key2) == "string" then
			v2 = math.floor(v2)
			local nm = T("WB_Sub_" .. d.key2) or d.key2
			if d.cnt2 == true then s = s .. " · " .. nm .. " +" .. v2
			else s = s .. " · " .. nm .. " +" .. v2 .. "%" end
		end
		return s
	end
	if type(n) ~= "number" then n = tonumber(n) end
	if type(n) ~= "number" then n = 1 end
	n = math.floor(n)
	-- ★★ 2026-10-15：只认白名单里的技能键（ATTR_PERKS ∪ WEAPON_PERK_SET）。
	--   旧存档里已经删掉的词条（如 MoveSpeed）落到这里 ⇒ 返回 nil ⇒ 不显示。
	local set = WB_RHT.PERK_AFFIX_SET
	if set == nil or set[k] ~= true then return nil end
	return WB_RHT.stars(n) .. " " .. WB_RHT.perkLabel(k) .. " +" .. n
end

-- ★★ 本命特效词条汇总行（2026-10-15 新增；2026-10-16 按用户要求改格式）
--   把该武器【已经抽到的】本命特效词条按累计加成汇成一行，说明这件武器
--   的原生特效被词条强化到了什么程度：
--     "[圣焰] +7% · [净化] +3%"
--     "[同心] +8% · 爆伤 +31%"
--     "[横扫] +4% · 目标 +2"
--     "[先登] +3"
--   ★★ 2026-10-16 用户定案：**不要 [本命] 前缀**，就按「[特效名字] +数值」列出来。
--     方括号与原生特效行（"[无畏]： …"）、先登倍率行（"[先登 ×N] …"）同款，
--     所以这里不再套 WB_RHT_ownline 模板，直接返回拼好的字符串。
--   与「逐条词条行」的关系：本命词条【不再】在下面的词条列表里重复出现一遍
--     （profileTooltip 会跳过 isOwnAffix 的条目），这一行是它们唯一的落点。
--   与「先登」那行的关系：先登自己有品阶倍率（[先登 ×N] 额外攻击 +N · 直接斩杀 M%），
--   所以环首刀不再额外输出这一行（own 名单为空 ⇒ 本函数返回 nil）。
--   注意：这里显示的是【词条累计出来的加成】，不含品阶基准；
--   各武器原生特效行（"[圣焰]： 命中时 32% 几率…"）显示的是加上基准后的最终值。
--   一个都没抽到 ⇒ 返回 nil（不输出这一行）。
function WB_RHT.ownSummary(list, ownList)
	if type(ownList) ~= "table" or #ownList == 0 then return nil end
	local V, V2 = WB_RHT.ownValueTotals(list)
	local parts = {}
	for i = 1, #ownList do
		local k = ownList[i]
		local d = (type(k) == "string") and WB_RHT.OWN_AFFIX[k] or nil
		if d ~= nil then
			local v  = tonumber(V[k])
			local v2 = tonumber(V2[k])
			local h1 = (type(v)  == "number") and v  > 0
			local h2 = (type(v2) == "number") and v2 > 0
			if h1 or h2 then
				-- ★★ 2026-10-16：特效名套方括号 —— "[无畏] +15%"
				local s = "[" .. WB_RHT.perkLabel(k) .. "]"
				if h1 then
					v = math.floor(v)
					if d.cnt == true then s = s .. " +" .. v
					else s = s .. " +" .. v .. "%" end
				end
				if h2 and type(d.key2) == "string" then
					v2 = math.floor(v2)
					local nm = T("WB_Sub_" .. d.key2) or d.key2
					if d.cnt2 == true then s = s .. " · " .. nm .. " +" .. v2
					else s = s .. " · " .. nm .. " +" .. v2 .. "%" end
				end
				parts[#parts + 1] = s
			end
		end
	end
	if #parts == 0 then return nil end
	-- ★★ 2026-10-16：不写 [本命] 前缀，直接「特效名 +数值 · …」
	return table.concat(parts, " · ")
end

-- 该武器在第 tier 阶进阶时要不要抽词条（各武器节奏不同，所以按武器判）
--   汉环首刀  ：看 TIERS[i].roll（★ 精良 1 / 史诗 2 / 传奇 3 / 神话 4 / 至臻神话 5 —— 每档都抽）
--   4 把地图武器：profile.rollFrom（默认 2 = 史诗起，每档都抽）
function WB_RHT.shouldRoll(fullType, tier)
	if type(fullType) ~= "string" or fullType == WB_RHT.FULLTYPE then
		local info = WB_RHT.tierInfo(tier)
		return info.roll ~= nil and info.roll >= 1
	end
	local p = WB_RHT.profileOf(fullType)
	if p == nil then return false end
	if type(tier) ~= "number" then tier = tonumber(tier) end
	if type(tier) ~= "number" then tier = 0 end
	tier = math.floor(tier)
	local rf = p.rollFrom or 2
	return tier >= rf
end

-- 该武器能不能抽到「先登」词条。
--   「先登」= 额外攻击次数，靠 server/Xiandeng.lua 实现，而那套特效只挂在
--   汉环首刀上。4 把地图武器没有这个特效 ⇒ 默认不放进池子，否则会抽到空词条。
--   想让它们也能出「先登」：把对应 profile 里加一行 xiandeng = true。
function WB_RHT.xiandengTicketsFor(fullType)
	local p = WB_RHT.profileOf(fullType)
	if p ~= nil and p.xiandeng ~= true then return 0 end
	return WB_RHT.XIANDENG_TICKETS
end

-- ★ 该武器的「本命特效词条」名单（profile.own）。
--   ★★ 2026-10-15 改版：own 不再独占池子 —— 这几种本命词条与通用词条【同池竞争】，
--   只是每种多拿 OWN_TICKETS 票（见 WB_RHT.rollAffix）。每一项都是这件武器自己
--   原生特效的加强，由对应特效模块通过 WB_RHT.fxOfWeapon 读并生效。
function WB_RHT.ownAffixesFor(fullType)
	local p = WB_RHT.profileOf(fullType)
	if p == nil or type(p.own) ~= "table" or #p.own == 0 then return nil end
	return p.own
end

-- 抽一条词条（不做档位门禁，调用方用 shouldRoll 决定）。
--   perk 省略时用环首刀的长刀；xdTickets 省略时用全局配额；
--   own 传了非空名单 ⇒ 这几种「本命特效词条」每种额外多 OWN_TICKETS 票，
--   与通用词条（属性技能 + 百分比词条 + 专属技能 + 先登）同池竞争。
--   星级与内容都是随机的：★ 数 1/2/3 平均各 1/3。
function WB_RHT.rollAffix(tier, perk, xdTickets, own, ban)
	-- ① 星级：1..3 等概率
	local span = WB_RHT.STAR_MAX - WB_RHT.STAR_MIN + 1
	if span < 1 then span = 1 end
	local n = ZombRand(span) + WB_RHT.STAR_MIN
	if type(n) ~= "number" then n = WB_RHT.STAR_MIN end
	n = math.floor(n)
	if n < WB_RHT.STAR_MIN then n = WB_RHT.STAR_MIN end
	if n > WB_RHT.STAR_MAX then n = WB_RHT.STAR_MAX end

	-- ② 内容
	local function ticketsOf(v)
		if type(v) ~= "number" then v = tonumber(v) end
		if type(v) ~= "number" then v = 1 end
		v = math.floor(v)
		if v < 0 then v = 0 end
		if v > 20 then v = 20 end
		return v
	end

	local pool = {}

	local wk = perk
	if type(wk) ~= "string" then wk = WB_RHT.WEAPON_PERK end

	for i = 1, #WB_RHT.ATTR_PERKS do pool[#pool + 1] = WB_RHT.ATTR_PERKS[i] end
	-- ★ 百分比词条：每种 1 票（伤害/最大攻击范围/暴击/爆伤/攻速/亢奋/耐力/疼痛/勇气；移速已移除）
	-- ★★ 2026-10-16：ban 表里的键不进球（该武器档案的 banStat，见 WB_RHT.statBanned）
	for i = 1, #WB_RHT.STAT_AFFIXES do
		local k = WB_RHT.STAT_AFFIXES[i]
		if not (type(ban) == "table" and ban[k] == true) then pool[#pool + 1] = k end
	end
	if type(wk) == "string" and WB_RHT.WEAPON_PERK_SET[wk] then
		for _ = 1, ticketsOf(WB_RHT.WEAPON_TICKETS) do pool[#pool + 1] = wk end
	end

	local xd = xdTickets
	if type(xd) ~= "number" then xd = tonumber(xd) end
	if type(xd) ~= "number" then xd = WB_RHT.XIANDENG_TICKETS end
	for _ = 1, ticketsOf(xd) do pool[#pool + 1] = WB_RHT.XIANDENG_KEY end

	-- ★★ 本命特效词条（2026-10-15）：不再独占池子，与上面所有通用词条同池竞争，
	--   只多拿 OWN_TICKETS 票。用户要求「多特效武器也要跟其他武器一样随机」。
	--   注意：配了 own 但通用池为空的情况（理论上不会）也兜住。
	if type(own) == "table" and #own > 0 then
		for i = 1, #own do
			if type(own[i]) == "string" and own[i] ~= "" then
				for _ = 1, ticketsOf(WB_RHT.OWN_TICKETS) do pool[#pool + 1] = own[i] end
			end
		end
	end
	if #pool == 0 then return nil end

	local idx = ZombRand(#pool) + 1
	if type(idx) ~= "number" then idx = 1 end
	idx = math.floor(idx)
	if idx < 1 then idx = 1 end
	if idx > #pool then idx = #pool end

	local key = pool[idx]
	-- ★ 百分比词条带上实际数值 v（星级区间内随机）
	if WB_RHT.isStatAffix(key) then
		return { k = key, n = n, v = WB_RHT.statRollValue(key, n) }
	end
	-- ★★ 本命词条（2026-10-15）：带上本次掷出的数值 v / v2；
	--    星级由数值在区间里的位置推导，不用上面随机出来的那个 n
	--    （避免出现「3 星却只有下限数值」这种自相矛盾的显示）。
	if WB_RHT.isOwnAffix(key) then
		return WB_RHT.rollOwnAffix(key)
	end
	return { k = key, n = n }
end

-- ★ 抽「第 tier 阶」这一档该给的那一条词条（进阶与生成共用同一节奏）：
--   ① 该档若不抽词条（shouldRoll 为 false）⇒ nil
--   ② useForce 为 true 且该档在 FORCE_SPECIAL 里 ⇒ 【固定】给那个特效（数值照常随机 ⇒ 重复抽到即累加 = 加强）
--   ③ 否则走普通随机池（含先登票 / own 票 / 通用词条）
--   ★★ useForce【默认 false】：只有「玩家自己进阶」（checkUpgrade）传 true；
--     世界生成 / Ctrl+Alt+4 重掷（rollSpawn → rollAffixesForTier）不传 ⇒ 纯随机。
--     用户定案（2026-10-15 第五轮）：「其余的是跟其他词条随意抽的」——固定给只属于玩家自己升的那一次。
function WB_RHT.rollOneForTier(fullType, tier, useForce)
	if not WB_RHT.shouldRoll(fullType, tier) then return nil end
	if useForce then
		local fk = WB_RHT.forcedSpecialFor(fullType, tier)
		if type(fk) == "string" then return WB_RHT.rollOwnAffix(fk) end
	end
	local ban = nil
	local prof = WB_RHT.profileOf(fullType)
	if prof ~= nil then ban = prof.banStat end
	return WB_RHT.rollAffix(tier, WB_RHT.perkFor(fullType),
		WB_RHT.xiandengTicketsFor(fullType), WB_RHT.ownAffixesFor(fullType), ban)
end

-- ★ 从第 1 阶一路走到第 tier 阶会拿到的全部词条（世界生成高品阶武器用）。
--   ★★ 2026-10-15 第五轮：useForce 缺省 false ⇒ 世界生成的武器【不再】享受「固定给本命特效」，
--     全部从随机池里抽（用户原话「其余的是跟其他词条随意抽的」）。
function WB_RHT.rollAffixesForTier(fullType, tier, useForce)
	local out = {}
	if type(tier) ~= "number" then tier = tonumber(tier) end
	if type(tier) ~= "number" then return out end
	tier = math.floor(tier)
	if tier < 0 then return out end
	for t = 0, tier do
		local a = WB_RHT.rollOneForTier(fullType, t, useForce)
		if a ~= nil then out[#out + 1] = a end
	end
	return out
end

-- 词条列表里「先登」的总加成（供先登特效换算额外攻击次数）
-- ★ 2026-10-15：从「点数求和」改为「数值求和」——每次抽到先登给 +1~2 次额外攻击。
function WB_RHT.xiandengBonus(list)
	local V = WB_RHT.ownValueTotals(list)
	local n = V[WB_RHT.XIANDENG_KEY]
	if type(n) ~= "number" then return 0 end
	return math.floor(n)
end

-- 「先登」的额外攻击次数 = 品阶倍率 + 词条累计（两者都封顶在 clampMult）
-- ★ 斩杀概率【固定 65%】：既不随品阶倍率、也不随词条变化（2026-10-15 用户定案）
function WB_RHT.xiandengMult(tier, list)
	local base = WB_RHT.multOf(tier)
	local xd = 0
	if type(list) == "table" then xd = WB_RHT.xiandengBonus(list) end
	local total = WB_RHT.clampMult(base + xd)
	local execv = WB_RHT.execChanceForMult(WB_RHT.clampMult(base))
	return total, execv
end

-- "Fitness:3,LongBlade:2" / "Damage:2:35" / "Resonance:2:7:31"
--   -> { {k="Fitness",n=3}, {k="LongBlade",n=2}, {k="Damage",n=2,v=35},
--        {k="Resonance",n=2,v=7,v2=31} }
--   （保持抽取顺序；第 3 段 v = 百分比词条的实际值 / 本命词条的主值；
--     第 4 段 v2 = 本命词条的副值（气势的耐力回复、同心的爆伤、横扫的目标数），可省略）
function WB_RHT.parseAffix(s)
	local out = {}
	if type(s) ~= "string" or s == "" then return out end
	local a = 1
	while true do
		local b = s:find(",", a, true)
		local seg = b and s:sub(a, b - 1) or s:sub(a)
		local col = seg:find(":", 1, true)
		if col then
			local k = seg:sub(1, col - 1)
			local rest = seg:sub(col + 1)
			local nS, vS, v2S = rest, nil, nil
			local col2 = rest:find(":", 1, true)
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

-- 把词条列表归并成 { perk -> 总加成 }（"可重复" ⇒ 叠加）
function WB_RHT.affixTotals(list)
	local out = {}
	if type(list) ~= "table" then return out end
	for i = 1, #list do
		local a = list[i]
		if type(a) == "table" and type(a.k) == "string" then
			local n = tonumber(a.n) or 1
			out[a.k] = (out[a.k] or 0) + n
		end
	end
	return out
end

--------------------------------------------------------------------------
-- 名字解析（剥「品阶」与历史污染的状态后缀）
--------------------------------------------------------------------------

-- 只剥【一层】结尾括号组；没剥到返回 nil。
-- 用在 cleanName 的逐层剥离里：品阶与状态后缀可能交替嵌套
-- （例：'汉环首刀（精良） (染血)' —— 状态在外、品阶在内）。
local function stripOneStatus(s)
	if type(s) ~= "string" then return nil end
	local PARENS = { { "(", ")" }, { "（", "）" } }
	for k = 1, #PARENS do
		local openC, closeC = PARENS[k][1], PARENS[k][2]
		if #s > #closeC and s:sub(#s - #closeC + 1) == closeC then
			local open = rfindSub(s, openC)
			if open and open >= 2 then
				return rtrim(s:sub(1, open - 1))
			end
		end
	end
	return nil
end

function WB_RHT.stripStatus(s)
	if type(s) ~= "string" then return s end
	for _ = 1, 256 do
		local b = stripOneStatus(s)
		if b == nil or #b >= #s then break end
		s = b
	end
	return s
end

function WB_RHT.splitTier(s)
	if type(s) ~= "string" or s == "" then return s, 0 end
	for t = WB_RHT.MAX_TIER, 1, -1 do
		local a = WB_RHT.tierLabel(t)
		local b = WB_RHT.TIERS[t + 1].cn
		local cands = { a, b }
		for i = 1, #cands do
			local L = cands[i]
			if type(L) == "string" and L ~= "" then
				local p1 = "（" .. L .. "）"
				local p2 = "(" .. L .. ")"
				if #s > #p1 and s:sub(#s - #p1 + 1) == p1 then
					return rtrim(s:sub(1, #s - #p1)), t
				end
				if #s > #p2 and s:sub(#s - #p2 + 1) == p2 then
					return rtrim(s:sub(1, #s - #p2)), t
				end
			end
		end
	end
	return s, 0
end

-- 清掉名字里的控制字符 / U+FFFD。
-- ★ 实测（2026-10-14 存档解码 players.db）：被品阶系统写过的武器，名字尾部会粘上一串垃圾，
--   而且【一定是从一个控制字符开始的】：
--      秦皇剑 → '秦皇剑' + \x08 + \x18 + U+FFFD + \t
--      灰烬   → '…使者' + \x08 + ' ' + 'G' + \t
--      环首刀 → '汉环首刀' + \x08 + U+FFFD + 'o' + \t
--   ★ 早期版本把这些控制字符【删掉】，结果把后面的可见垃圾（'o' / 'G'）并进了名字本体 ——
--     这就是玩家看到的「升级提示后面跟着个 o」的真凶。现在改成【从第一个控制字符处截断】。
local function sanitize(s)
	if type(s) ~= "string" then return s end
	local ok, r = pcall(function()
		local i = s:find("[%c]")            -- 第一个控制字符 = 垃圾起点
		if i ~= nil then s = s:sub(1, i - 1) end
		s = s:gsub("\239\191\189", "")      -- U+FFFD（可能残留）
		return s
	end)
	if ok and type(r) == "string" then return r end
	return s
end
WB_RHT.sanitize = sanitize

-- ★ 逐层从尾部剥括号组：遇见品阶就记下来，遇见状态（染血/破损/磨损…）直接丢。
--   为什么不能「先整体剥状态再找品阶」：引擎是 `name .. " (" .. 后缀 .. ")"`，
--   所以状态后缀是包在【最外层】的 —— '汉环首刀（精良） (染血)'。先整体剥状态
--   会把里面的「（精良）」一并剥掉 ⇒ 品阶读成 0，客户端每帧 setName 把品阶洗掉、
--   服务端再写回来，两边来回打架。逐层剥就两种顺序都能吃。
--   顺带也剥掉总开关关闭时的「已关闭·」前缀，否则 syncName 会一层层叠加。
function WB_RHT.cleanName(name)
	if type(name) ~= "string" then return nil, 0 end
	local s = sanitize(name)

	-- ① 「已关闭·」前缀（可叠多层，全剥）
	local pfx = T(WB_RHT.OFF_PREFIX)
	if type(pfx) == "string" and pfx ~= "" then
		local guard = 0
		while guard < 8 and #s > #pfx and s:sub(1, #pfx) == pfx do
			guard = guard + 1
			s = s:sub(#pfx + 1)
		end
	end

	-- ② 逐层剥尾部括号组
	local t = 0
	local guard = 0
	while guard < 64 do
		guard = guard + 1
		local b1, t1 = WB_RHT.splitTier(s)
		if t1 > 0 and #b1 < #s then
			s = b1
			if t1 > t then t = t1 end
		else
			local b2 = stripOneStatus(s)
			if b2 == nil or #b2 >= #s then break end
			s = b2
		end
	end

	s = rtrim(s)
	if s == "" then return nil, 0 end
	return s, t
end

-- ★ 品阶要不要写进物品名后缀（"汉环首刀（精良）"）？
--   false（默认，2026-10-14 定案）：名字只留本体。
--     原因：引擎的 `getName(IsoPlayer)` 会在名字末尾拼状态后缀（" (染血)"），
--     品阶括号又在里面一层，两边每帧 setName 来回打架；实测存档里被写过品阶的
--     名字尾部粘过 \b(退格) / \t / U+FFFD，肉眼看不见但会让后缀永远对不上
--     （就是玩家反馈的"升级后的（品阶）不显示"）。干脆把品阶从名字里拿掉，
--     改用【名字颜色 = 品阶色】+【tooltip 里的「品阶：精良」行】来表达。
--   true：恢复旧行为（名字带货真价实的品阶括号）。
WB_RHT.NAME_TIER_SUFFIX = false

function WB_RHT.displayName(base, t)
	if type(base) ~= "string" or base == "" then return nil end
	if not WB_RHT.NAME_TIER_SUFFIX then return base end
	return base .. "（" .. WB_RHT.tierLabel(t) .. "）"
end

--------------------------------------------------------------------------
-- Tooltip 文案
--------------------------------------------------------------------------

local function splitLines(s)
	s = s:gsub("\r\n", "\n")
	local out, a = {}, 1
	while true do
		local b = s:find("\n", a, true)
		if not b then
			out[#out + 1] = s:sub(a)
			break
		end
		out[#out + 1] = s:sub(a, b - 1)
		a = b + 1
	end
	return out
end

-- off=true 返回 nil（调用方回落到原版「已关闭」文本）
function WB_RHT.tooltipText(kills, tier, off, affixes)
	if off then return nil end
	local raw = T(WB_RHT.BASE_KEY)
	if type(raw) ~= "string" or raw == "" then return nil end
	raw = raw:gsub("%%%%", "%%")

	if type(kills) ~= "number" then kills = tonumber(kills) end
	if type(kills) ~= "number" then kills = 0 end
	kills = math.floor(kills)
	if type(tier) ~= "number" then tier = tonumber(tier) end
	if type(tier) ~= "number" then tier = 0 end
	tier = math.floor(tier)

	local lines = splitLines(raw)
	local intro, skill = {}, {}
	for i = 1, #lines do
		local ln = lines[i]
		if ln:sub(1, 1) == "[" or ln:sub(1, #"［") == "［" then
			skill[#skill + 1] = ln
		else
			intro[#intro + 1] = ln
		end
	end

	local out = {}
	for i = 1, #intro do out[#out + 1] = intro[i] end

	-- 品阶行：品阶不再写进物品名（名字只留本体），改成在 tooltip 里明说，
	-- 名字则按品阶上色（client/WB_TooltipColors.lua 用 tierRGB）。
	-- ★ 2026-10-15 用户要求：品阶文字去掉，只保留传奇——优秀/精良/史诗不再出
	--   「品阶：XX」行（名字颜色本身就是品阶色，看颜色也能分出来）。
	local tline = T("WB_RHT_tiertag")
	if tline and tier >= 3 then out[#out + 1] = fmt(tline, WB_RHT.tierLabel(tier)) end

	if tier >= 1 then
		for i = 1, #skill do out[#out + 1] = skill[i] end
		-- 有效次数 = 品阶基础倍率 + 先登词条累计（封顶 MAX_MULT）
		-- ★ 2026-10-15：斩杀概率【只按品阶算】，先登词条不再抬高它（用户要求「斩杀概率不变」）
		local mult, exec = WB_RHT.xiandengMult(tier, affixes)
		local line = T("WB_RHT_tierline")
		if line then
			out[#out + 1] = fmt(line, WB_RHT.tierLabel(tier), mult, exec)
		end
		-- ★★ 2026-10-16 第七轮：把「品阶基础」和「先登词条累计」拆开写清楚。
		--   玩家第七轮报障原话：「先登还是一直给」。
		--   根因不是抽取逻辑（那是精良 100% 固定 + 其余档 5.88% 共用池，见 §FORCE_SPECIAL），
		--   而是上面那个 ×N —— N = 品阶倍率 base + 先登词条累计 xd，
		--   而 base 本身就等于档位（1..5，见 TIERS[i].mult）⇒ **一档都没抽到先登，×N 也在涨**
		--   ⇒ 玩家每升一级都看见「先登」那个数字变大，自然以为「一直在给先登」。
		--   ⇒ 抽到先登（xd > 0）时额外补一行，明说这 +N 里究竟有几是词条给的；
		--     xd == 0（这档走的是普通随机池、没抽到先登）⇒ 不输出，避免多一行废话。
		local xd = 0
		if type(affixes) == "table" then xd = WB_RHT.xiandengBonus(affixes) end
		if xd > 0 then
			local sline = T("WB_RHT_tierline_src")
			if sline then out[#out + 1] = fmt(sline, xd, WB_RHT.multOf(tier)) end
		end
	else
		local nk = WB_RHT.nextKills(0)
		local line = T("WB_RHT_progress")
		if line and nk then out[#out + 1] = fmt(line, kills, nk) end
	end

	-- ★★ 2026-10-16 用户定案：本命词条【不再逐条重复】。
	--   环首刀的「先登」上面已经有一行倍率行 ——「[先登 ×N] 额外攻击 +N · 直接斩杀 M%」，
	--   而那个 ×N 已经把【品阶基础 + 先登词条累计】一起算进去了（见 WB_RHT.xiandengMult）。
	--   所以再来一条「* 先登 +1」就是同一件事说两遍。
	--   用户原话：「说了先登有问题，老抽到先登…你这每次又给词条又给先登」。
	--   （与 2026-10-16 第五轮 profileTooltip 的处理同策：那边是汇总行，这边是倍率行。）
	if type(affixes) == "table" then
		for i = 1, #affixes do
			local a = affixes[i]
			local skip = (type(a) == "table" and type(a.k) == "string" and WB_RHT.isOwnAffix(a.k))
			if not skip then
				local s = WB_RHT.affixText(a)
				if s then out[#out + 1] = s end
			end
		end
	end

	if tier >= 1 then
		local nk = WB_RHT.nextKills(tier)
		local line = T("WB_RHT_killcount")
		if line then
			if nk then out[#out + 1] = fmt(line, kills, nk, WB_RHT.tierLabel(tier + 1))
			else out[#out + 1] = fmt(T("WB_RHT_maxed"), kills) end
		end
	end

	return table.concat(out, "\n")
end

--------------------------------------------------------------------------
-- ★ 多武器提示框正文（4 把地图武器）
--   与环首刀的区别：环首刀的正文是「品阶倍率 + 击杀进度」，这 4 把是
--   「按品阶逐条解锁的原生特效行 + 随机词条」。
--     tier < unlock ：只显示前 (native - hide) 行 + 一行「还差多少解锁哪一项」
--     tier >= unlock：原生特效全开 + 一行「击杀 / 下一阶」
--     任何时候都把已抽到的词条行接在最后
--------------------------------------------------------------------------
function WB_RHT.profileTooltip(fullType, kills, tier, affixes, off)
	if off then return nil end
	local p = WB_RHT.profileOf(fullType)
	if p == nil then return nil end
	local raw = T(p.key)
	if type(raw) ~= "string" or raw == "" then return nil end
	raw = raw:gsub("%%%%", "%%")

	if type(kills) ~= "number" then kills = tonumber(kills) end
	if type(kills) ~= "number" then kills = 0 end
	kills = math.floor(kills)
	if type(tier) ~= "number" then tier = tonumber(tier) end
	if type(tier) ~= "number" then tier = 0 end
	tier = math.floor(tier)
	if tier < 0 then tier = 0 end
	if tier > WB_RHT.MAX_TIER then tier = WB_RHT.MAX_TIER end

	local lines = splitLines(raw)
	local intro, skill = {}, {}
	for i = 1, #lines do
		local ln = lines[i]
		if ln:sub(1, 1) == "[" or ln:sub(1, #"［") == "［" then
			skill[#skill + 1] = ln
		else
			intro[#intro + 1] = ln
		end
	end

	local n = p.native
	if type(n) ~= "number" or n > #skill then n = #skill end
	if n < 0 then n = 0 end
	local hide = p.hide or 1
	local unlock = p.unlock or 1
	local vis = n - hide
	if vis < 0 then vis = 0 end
	if tier >= unlock then vis = n end

	local out = {}
	for i = 1, #intro do out[#out + 1] = intro[i] end

	-- 品阶行：品阶不再写进物品名（名字只留本体，避免和状态后缀互相污染），
	-- 改成在 tooltip 里明说 + 名字用品阶颜色。
	-- ★ 同上：只保留传奇（含神话/至臻）的品阶行，低品阶不再显示。
	local tline = T("WB_RHT_tiertag")
	if tline and tier >= 3 then out[#out + 1] = fmt(tline, WB_RHT.tierLabel(tier)) end

	-- 原生特效行：按品阶逐条解锁，只显示前 vis 条（未解锁的藏起来）
	for i = 1, n do
		if i <= vis then
			local ln = skill[i]
			local ov = nil
			if type(p.dyn) == "table" then ov = p.dyn[i] end
			if type(ov) == "table" and type(ov.key) == "string" then
				local raw2 = T(ov.key)
				if type(raw2) == "string" and raw2 ~= "" then
					raw2 = raw2:gsub("%%%%", "%%")
					local a = nil
					if type(ov.args) == "function" then
						local ok, r = pcall(ov.args, tier, affixes)
						if ok and type(r) == "table" then a = r end
					end
					if a ~= nil then ln = fmt(raw2, a[1], a[2], a[3], a[4]) else ln = raw2 end
				end
			end
			out[#out + 1] = ln
		end
	end

	if tier < unlock and vis < n then
		local line = T("WB_RHT_sealed")
		local nk = WB_RHT.nextKills(tier)
		if line and nk then
			out[#out + 1] = fmt(line, kills, nk, lineName(skill[vis + 1]) or "?")
		end
	else
		local nk = WB_RHT.nextKills(tier)
		local line = T("WB_RHT_killcount")
		if line then
			if nk then out[#out + 1] = fmt(line, kills, nk, WB_RHT.tierLabel(tier + 1))
			else out[#out + 1] = fmt(T("WB_RHT_maxed"), kills) end
		end
	end

	-- ★★ 本命特效词条汇总行（2026-10-15）：与「先登」那行同款、同位置（词条行之前），
	--   让玩家在 tooltip 里直接看到本命特效被词条强化到了多少。
	local ownl = WB_RHT.ownSummary(affixes, p.own)
	if ownl ~= nil then out[#out + 1] = ownl end

	if type(affixes) == "table" then
		for i = 1, #affixes do
			local a = affixes[i]
			local skip = false
			if type(a) == "table" and type(a.k) == "string" then
				-- ★★ 2026-10-16 用户定案：本命特效词条【不再逐条列出】。
				--   上面那行「特效名 +数值」（ownSummary，如「无畏 +15%」）已经把
				--   该武器所有本命词条的累计加成汇总成一行了，逐条再列一遍是重复；
				--   而且逐条行带星级（"★★★ 无畏 +15%"）跟汇总行数字一模一样，
				--   玩家看到的就是同一件事说两遍。用户原话：「[本命]要删掉，
				--   就默认 [特效名字]+数字 就可以了」⇒ 只保留汇总行。
				if WB_RHT.isOwnAffix(a.k) then skip = true end
				-- ★★ 该武器 ban 掉的百分比词条也不显示（见 WB_RHT.statBanned）
				if WB_RHT.statBanned(fullType, a.k) then skip = true end
			end
			if not skip then
				local s = WB_RHT.affixText(a)
				if s then out[#out + 1] = s end
			end
		end
	end

	return table.concat(out, "\n")
end

if type(WB_RHT_VERBOSE) == "nil" then WB_RHT_VERBOSE = true end
if WB_RHT_VERBOSE then
	-- ★★ 构建横幅：进档后 console 搜 "WB_RHT BUILD" 即可确认游戏加载的是哪一版、
	--    以及这一版包含哪些定案（排查「感觉没改」的第一手依据；只打 ASCII + 中文说明）。
	print("[WB_RHT BUILD] " .. tostring(WB_RHT.BUILD) .. " | " .. tostring(WB_RHT.BUILD_NOTES))
	local np = 0
	for _ in pairs(WB_RHT.PROFILES or {}) do np = np + 1 end
	print("[WB_RHT] shared definition loaded (" .. WB_RHT.FULLTYPE .. " + " .. np .. " profiled weapons, "
		.. WB_RHT.MAX_TIER .. " tiers, weapon perk " .. WB_RHT.WEAPON_PERK .. ")")

	-- ★ 模板自检（2026-10-15；2026-10-16 把 10 把锻造武器的动态行/词条名一起纳入）：
	--   确认带占位符的键都能取到、且取回来的模板形态干净
	--   （应只剩 %1..%3 与 %；不该残留 "$s" 这类未替换的 Java 位置格式尾巴）。
	--   只打 ASCII，避免 console.txt 里中文变单字节乱码。
	local probe = {
		"WB_RHT_tiertag", "WB_RHT_tierline", "WB_RHT_tierline_src", "WB_RHT_killcount", "WB_RHT_maxed",
		"WB_RHT_progress", "WB_RHT_sealed", "WB_RHT_levelup", "WB_RHT_levelup_any",
		"WB_RHT_unlocknote", "WB_RHT_spawn", "WB_FR_purify", "WB_FR_holy", "WB_FR_flame",
		-- 4 把地图武器的动态行
		"WB_HA_wangdao", "WB_HA_weifeng", "WB_MA_resonance", "WB_MA_sweep",
		"WB_HU_momentum", "WB_HU_stun",
		-- 10 把锻造武器的动态行（★ 2026-10-16：鱼肠剑两行合并为 [诡道] 一行；
		--   苗刀/陌刀重做为纯机制型，文案写死在 Tooltip_mi / Tooltip_mo 里，无动态行）
		"WB_TA_lingdong", "WB_LI_daoke", "WB_YU_guidao",
		"WB_ZMD_kejishouxin", "WB_ZI_wuwei", "WB_MAS_wanrendi",
		-- 本命词条名 + 副值名
		"WB_Perk_Lingdong", "WB_Perk_Daoke",
		"WB_Perk_Yinying", "WB_Perk_Zhanji", "WB_Perk_Kejishouxin",
		"WB_Perk_Wuwei", "WB_Perk_Wanrendi", "WB_Sub_Dmg",
	}
	local miss, bad, okn = {}, {}, 0
	for i = 1, #probe do
		local s = T(probe[i])
		if s == nil then
			miss[#miss + 1] = probe[i]
		else
			okn = okn + 1
			if s:find("$s", 1, true) then bad[#bad + 1] = probe[i] end
		end
	end
	local function jn(t)
		if #t == 0 then return "-" end
		return table.concat(t, ",")
	end
	print("[WB_RHT] template check ok=" .. okn .. "/" .. #probe
		.. " missing=" .. jn(miss) .. " malformed=" .. jn(bad))
end
