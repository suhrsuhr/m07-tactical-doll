class_name GameData
extends RefCounted
## 所有数值集中在这里。调平衡只改这个文件，不要散到各处。
## 注意：const 里不写 Color()/Vector2() 构造，颜色统一用十六进制字符串，运行时再转。

## 地图 2560×1440 = 屏幕（1280×720）的 2×2 倍，也就是 4 屏。相机跟着人走，只看得到四分之一。
## 地形画在 scripts/arena.gd 里（那部分是"现场布置"，不是平衡数值，所以放在那边）。
## 这里的两个数只管"边界"：玩家、敌人都被 clamp 在这块矩形里。
const ARENA_W := 2560.0
const ARENA_H := 1440.0

const PLAYER := {
	"max_hp": 60.0,
	"regen": 0.3,            # 角色自带回血：每秒 0.3 生命（面板打开时冻住，见 player.gd）
	"speed": 200.0,
	"radius": 18.0,
	"invuln_time": 0.6,
	"dash_speed": 720.0,
	"dash_time": 0.16,
	"dash_invuln": 0.15,
	"dash_cd": 3.0,
	"burst_time": 2.0,
	"burst_rate_mult": 1.3,
}

## 武器数值：2026-12-01 第二轮整体削弱（所有武器伤害 ×0.8），射速不动。
## 削弱后"几枪打死一个"的阈值随时间变化：开局 1 枪，约 45 秒后开始 2 枪。
## 武器升级（和"适配强化"是两条独立的线）：每级 +8% 伤害、+4% 射速，Lv.1 → Lv.5。
const WEAPON_LEVEL_STEP := {"damage": 0.08, "rate": 0.04}

## 每把武器 2 个"适配强化"。强化自己也能升到 5 级，**升满时追加一条数值或机制**（bonus）。
## 这样"满级"不是一个数字，而是一个看得见的质变点。
const WEAPONS := {
	"rifle": {
		"name": "M-07 制式步枪", "short": "制式步枪", "type": "projectile",
		"damage": 16.0, "rate": 4.3, "range": 420.0, "speed": 900.0,
		"pierce": 0, "shots": 1, "color": "ffe08a",
		"desc": "直线单发，射程中等", "synergy": "多重射击 → 散射弹幕",
		"mods": [
			{"id": "dmg", "name": "穿甲弹芯", "desc": "伤害 +20%", "stat": "damage", "delta": 0.20,
			 "bonus": {"desc": "穿透 +1", "stat": "pierce", "delta": 1}},
			{"id": "pierce", "name": "贯穿靶心", "desc": "穿透 +1", "stat": "pierce", "delta": 1,
			 "bonus": {"desc": "伤害 +10%", "stat": "damage", "delta": 0.10}},
		],
	},
	"smg": {
		"name": "「蜂鸟」冲锋枪", "short": "冲锋枪", "type": "projectile",
		"damage": 8.5, "rate": 7.0, "range": 300.0, "speed": 800.0,
		"pierce": 0, "shots": 1, "color": "8ae0ff",
		"desc": "高射速，射程最短", "synergy": "快速出手 → 弹链过载",
		"mods": [
			{"id": "dmg", "name": "空尖弹", "desc": "伤害 +18%", "stat": "damage", "delta": 0.18,
			 "bonus": {"desc": "暴击率 +10%", "stat": "crit", "delta": 0.10}},
			{"id": "rate", "name": "轻量枪机", "desc": "射速 +20%", "stat": "rate", "delta": 0.20,
			 "bonus": {"desc": "每次 +1 发", "stat": "shots", "delta": 1}},
		],
	},
	"dmr": {
		"name": "「长弓」精确步枪", "short": "精确步枪", "type": "projectile",
		"damage": 49.0, "rate": 1.2, "range": 720.0, "speed": 1400.0,
		"pierce": 1, "shots": 1, "color": "c08aff",
		"desc": "高伤、射程最远、自带穿透", "synergy": "弱点洞察 → 贯穿激光",
		"mods": [
			{"id": "dmg", "name": "重弹头", "desc": "伤害 +20%", "stat": "damage", "delta": 0.20,
			 "bonus": {"desc": "穿透 +1", "stat": "pierce", "delta": 1}},
			{"id": "pierce", "name": "穿甲弹道", "desc": "穿透 +1", "stat": "pierce", "delta": 1,
			 "bonus": {"desc": "弹速 +25%", "stat": "speed", "delta": 0.25}},
		],
	},
	"drone": {
		"name": "「守望」支援无人机", "short": "支援无人机", "type": "projectile",
		"damage": 12.0, "rate": 2.7, "range": 380.0, "speed": 700.0,
		"pierce": 0, "shots": 3, "color": "7dffb0",
		"desc": "每次 3 发扇形，覆盖面广", "synergy": "无",
		"mods": [
			{"id": "shots", "name": "加装枪管", "desc": "每次 +1 发", "stat": "shots", "delta": 1,
			 "bonus": {"desc": "伤害 +10%", "stat": "damage", "delta": 0.10}},
			{"id": "dmg", "name": "高能弹", "desc": "伤害 +15%", "stat": "damage", "delta": 0.15,
			 "bonus": {"desc": "射程 +15%", "stat": "range", "delta": 0.15}},
		],
	},
	"grenade": {
		"name": "「雷鸣」榴弹炮", "short": "榴弹炮", "type": "explosive",
		"damage": 32.0, "rate": 1.0, "range": 450.0, "speed": 520.0,
		"pierce": 0, "shots": 1, "color": "ffb066", "blast": 110.0,
		"desc": "命中爆炸，半径 110 范围伤害", "synergy": "无",
		"mods": [
			{"id": "blast", "name": "扩容药室", "desc": "爆炸半径 +30", "stat": "blast", "delta": 30,
			 "bonus": {"desc": "弹速 +20%", "stat": "speed", "delta": 0.20}},
			{"id": "dmg", "name": "高爆装药", "desc": "伤害 +20%", "stat": "damage", "delta": 0.20,
			 "bonus": {"desc": "爆炸半径 +20", "stat": "blast", "delta": 20}},
		],
	},
	"orbital": {
		"name": "「环刃」浮游刃", "short": "浮游刃", "type": "orbital",
		"damage": 17.0, "rate": 2.4, "range": 0.0, "speed": 0.0,
		"pierce": 0, "shots": 1, "color": "8ae0ff", "orbit_radius": 168.0, "spin": 4.2,
		"sprite_scale": 1.5, "sprite_stretch": 2.1,
		"desc": "由内到外扫过身边一圈，接触即伤害", "synergy": "无",
		"mods": [
			{"id": "dmg", "name": "刀刃镀层", "desc": "伤害 +20%", "stat": "damage", "delta": 0.20,
			 "bonus": {"desc": "环绕半径 +15%", "stat": "radius", "delta": 0.15}},
			{"id": "rate", "name": "高速轴承", "desc": "命中频率 +25%", "stat": "rate", "delta": 0.25,
			 "bonus": {"desc": "伤害 +10%", "stat": "damage", "delta": 0.10}},
		],
	},
	# ---------------- 近战（第十六轮新增，第十七轮扩成四把） ----------------
	# 四种投递方式，不是一个模子：
	#   环刃      orbital  绕着人扫（持续接触）
	#   长刀/链锯 arc      对着一个方向砍一刀（扇形、有次数上限、砍完要等）
	#   回旋镰    boomerang 甩出去再飞回来（去程回程各砍一遍，有"空窗期"）
	# 巨镰原来是第二把 orbital，实测输出和环刃差不到 1%（8976 vs 9063）——
	# 同一套机制换两套数值，所以第十八轮改成了投掷型。
	"scythe": {
		"name": "「收割」回旋镰", "short": "回旋镰", "type": "boomerang",
		"damage": 30.0, "rate": 1.1, "range": 230.0, "speed": 0.0,
		"pierce": 0, "shots": 1, "color": "c8b6ff", "hit_radius": 30.0, "sprite_scale": 1.5,
		"desc": "甩出去再飞回来，去程回程各砍一遍", "synergy": "无",
		"mods": [
			{"id": "dmg", "name": "加重镰身", "desc": "伤害 +25%", "stat": "damage", "delta": 0.25,
			 "bonus": {"desc": "投掷距离 +12%", "stat": "range", "delta": 0.12}},
			{"id": "rate", "name": "平衡配重", "desc": "回旋频率 +20%", "stat": "rate", "delta": 0.20,
			 "bonus": {"desc": "投掷距离 +10%", "stat": "range", "delta": 0.10}},
		],
	},
	"saber": {
		"name": "「斩马」长刀", "short": "长刀", "type": "arc",
		"damage": 40.0, "rate": 1.2, "range": 150.0, "speed": 0.0,
		"pierce": 0, "shots": 1, "color": "ffd7a0", "arc": 0.70, "max_targets": 4,
		"desc": "朝最近的敌人砍一刀，扇形内最多砍 4 个", "synergy": "无",
		"mods": [
			{"id": "arc", "name": "加宽刃口", "desc": "扇形张角 +9°", "stat": "arc", "delta": 0.157,
			 "bonus": {"desc": "伤害 +15%", "stat": "damage", "delta": 0.15}},
			{"id": "reach", "name": "接长刀柄", "desc": "长度 +15%", "stat": "range", "delta": 0.15,
			 "bonus": {"desc": "扇形张角 +6°", "stat": "arc", "delta": 0.105}},
		],
	},
	"chainsaw": {
		"name": "「啃咬」链锯", "short": "链锯", "type": "arc",
		"damage": 13.0, "rate": 4.0, "range": 96.0, "speed": 0.0,
		"pierce": 0, "shots": 1, "color": "ff9f6a", "arc": 0.50, "max_targets": 2,
		"desc": "短而快的连续切，扇形内最多 2 个", "synergy": "无",
		"mods": [
			{"id": "rate", "name": "高扭矩电机", "desc": "切削频率 +25%", "stat": "rate", "delta": 0.25,
			 "bonus": {"desc": "长度 +10%", "stat": "range", "delta": 0.10}},
			{"id": "dmg", "name": "硬化齿链", "desc": "伤害 +18%", "stat": "damage", "delta": 0.18,
			 "bonus": {"desc": "扇形张角 +6°", "stat": "arc", "delta": 0.105}},
		],
	},
	"missile": {
		"name": "「追猎」导弹舱", "short": "追踪导弹", "type": "homing",
		"damage": 25.0, "rate": 1.5, "range": 610.0, "speed": 430.0,
		"pierce": 0, "shots": 1, "color": "ffd0ff", "homing": 3.4,
		"desc": "自动追踪，射程最远", "synergy": "无",
		"mods": [
			{"id": "shots", "name": "并联发射架", "desc": "每次 +1 发", "stat": "shots", "delta": 1,
			 "bonus": {"desc": "伤害 +10%", "stat": "damage", "delta": 0.10}},
			{"id": "homing", "name": "制导升级", "desc": "转向率 +1.5", "stat": "homing", "delta": 1.5,
			 "bonus": {"desc": "弹速 +20%", "stat": "speed", "delta": 0.20}},
		],
	},
}

const ENEMIES := {
	"runner": {"name": "游猎", "hp": 22.0, "speed": 95.0, "damage": 9.0, "xp": 1, "radius": 16.0, "color": "e08a3c", "note": "最基础的追击者：一路直冲，没有花样。"},
	"brute": {"name": "壁垒", "hp": 68.0, "speed": 55.0, "damage": 16.0, "xp": 3, "radius": 26.0, "color": "9a6cff", "note": "慢、厚、疼：撞上来掉一大截血，绕着走比硬顶划算。"},
	"swarm": {"name": "蜂群", "hp": 10.0, "speed": 150.0, "damage": 6.0, "xp": 1, "radius": 10.0, "color": "ffe14d", "note": "最快也最脆：成群扑上来，靠数量把你堵在原地。"},
	"elite": {"name": "守望者", "hp": 720.0, "speed": 45.0, "damage": 23.0, "xp": 40, "radius": 44.0, "color": "ff5a6e", "note": "每 3:30 / 4:45 出现：血厚、会冲锋，打死掉一大把经验。"},
	# 狙手：唯一"不贴脸"的敌人。停在 430 px 外蓄力打你，逼你主动去找它。
	# 三围比游猎厚一点，但移速慢、不会冲脸，所以它的威胁在"弹"不在"身"。
	"turret": {"name": "狙手", "hp": 44.0, "speed": 78.0, "damage": 14.0, "xp": 3, "radius": 20.0, "color": "ff8a4d", "note": "不贴脸：停在 430 px 外蓄力打一条直线，看到红线就横移。"},
	# ---- 第八轮新增的三种（区别写在"它逼你做什么"上，不是换个颜色）----
	# 裂体：冲过来，死了裂成两只游猎。逼你算"现在打还是等它走近再打"。
	# XP 故意只给 1：它死后再裂两只游猎（各 1），一次击杀实际给 3 点，已经比游猎肥了。
	"splitter": {"name": "裂体", "hp": 24.0, "speed": 88.0, "damage": 9.0, "xp": 1, "radius": 19.0, "color": "7ae3b0", "note": "死了裂成两只游猎：先算好从哪边打，别站在裂开的地方。"},
	# 投手：躲在 340 px 外朝你抛慢弹。逼你离开掩体/主动压过去，和狙手是同一类"位置威胁"。
	"lobber": {"name": "投手", "hp": 34.0, "speed": 70.0, "damage": 8.0, "xp": 2, "radius": 21.0, "color": "ff7ac0", "note": "躲在 340 px 外朝你抛慢弹：要么压过去，要么绕开。"},
	# 爆裂体：冲得最快、血最少，但死在你脸上会炸。逼你别用近战贴脸清它。
	"bomber": {"name": "爆裂体", "hp": 20.0, "speed": 118.0, "damage": 7.0, "xp": 1, "radius": 16.0, "color": "ff4d4d", "note": "冲得最快、血最少，死在你脸上会炸：别用近战贴脸清。"},
	# ---- 第九轮：两种"位置威胁"，各换一种躲法 ----
	# 炮手：边走边把炮弹吊到你**脚下**，落点先画圈。躲法是"离开这块地"，不是横移、不是绕圈。
	"mortar": {"name": "炮手", "hp": 40.0, "speed": 62.0, "damage": 10.0, "xp": 3, "radius": 22.0, "color": "ffb066", "note": "把炮弹吊到你脚下，落点先画圈：躲法是离开这块地。"},
	# 光棱：站住蓄力 0.9 秒，到点打穿一条直线。躲法是"往线的侧面跨一步"。
	"beam": {"name": "光棱", "hp": 52.0, "speed": 55.0, "damage": 12.0, "xp": 4, "radius": 22.0, "color": "7fe8ff", "note": "站住蓄力 0.9 秒后打穿一条线：往线的侧面跨一步。"},
}

## 通用词条：**全武器**生效，所以近战那 4 把也吃。
## 名字里不能出现"弹头 / 击发 / 瞄具"这类只属于枪的词——一把长刀吃到「强化弹头」的加成、
## 面板上却写着"弹头 +15%"，是这一版最容易被一眼看出来的不协调（第二十七轮统一改过名）。
## 真正只作用于子弹的三条保留枪械说法：穿甲弹头（穿透）/ 多重射击（多发）/ 减速弹（命中减速），
## 它们对近战没有任何加成，所以名字不需要跟着改。
const UPGRADES := [
	{"id": "damage", "name": "杀伤强化", "short": "伤害 +15%"},
	{"id": "rate", "name": "快速出手", "short": "攻速 +12%"},
	{"id": "crit", "name": "弱点洞察", "short": "暴击率 +8%"},
	{"id": "crit_dmg", "name": "要害打击", "short": "暴击伤害 +25%"},
	{"id": "hp", "name": "复合护甲", "short": "生命 +20"},
	{"id": "speed", "name": "机动推进", "short": "移速 +10%"},
	{"id": "dash_cd", "name": "战术滑步", "short": "冲刺冷却 -0.4s"},
	{"id": "lifesteal", "name": "杀戮回馈", "short": "每 10 次击杀回复 1 生命"},
	{"id": "xp", "name": "数据回收", "short": "经验 +15%"},
	{"id": "range", "name": "延伸模块", "short": "攻击距离 +15%"},
	{"id": "pierce", "name": "穿甲弹头", "short": "穿透 +1（仅子弹）"},
	{"id": "multishot", "name": "多重射击", "short": "每次多打 1 发（仅子弹）"},
	{"id": "thorns", "name": "反击装甲", "short": "受伤时反击周围敌人"},
	{"id": "slow", "name": "减速弹", "short": "命中使敌人减速 25%（仅子弹）"},
	# 配套「通灵」成就的卡：把浮游炮的等级直接抬一级（最多拿 2 次）
	{"id": "summon", "name": "通灵", "short": "浮游炮等级 +1（最多 2 次）"},
]

## 武器突变（功能扩展 ⑤）：武器 + 指定词条 → 换一种打法。
## 键是武器 id，requires 是必须拥有的词条 id。玩家一旦同时满足两者，武器立刻变形。
const MUTATIONS := {
	"rifle": {
		"requires": "multishot", "name": "散射弹幕",
		"damage_mult": 0.85, "shots": 5, "spread": 0.30,
	},
	"smg": {
		"requires": "rate", "name": "弹链过载",
		"rate_mult": 2.0, "jitter": 0.14,
	},
	"dmr": {
		"requires": "crit", "name": "贯穿激光",
		"damage_mult": 1.6, "pierce": 99, "speed": 2600.0,
	},
}

## 宝箱掉落率（功能扩展 ③）：杂兵极低，硬怪和精英才掉。
## 按一局 ~900 杀估算：杂兵 0.8% 约 7 个 + 壁垒 30% 约 12 个 + 精英 1 个 ≈ 20 个宝箱，
## 但壁垒只有第 5 波后才出，实际节奏是前中期零星、后期变多。
const CHEST_DROP := {
	"runner": 0.003,
	"swarm": 0.002,
	"brute": 0.12,
	"turret": 0.05,
	"splitter": 0.04,
	"lobber": 0.06,
	"bomber": 0.03,
	"mortar": 0.05,
	"beam": 0.08,
	"elite": 1.0,
}

## 坠落补给舱：每 55 秒在视野外投放一个，35 秒内取到才算数。
## 取到 = 回 15 生命 + 20 秒"补给强化"（全武器伤害 +25%）。
## 为什么不做成"永久 +5% 伤害"：那会把 5 次补给变成免费的数值滚雪球；
## 限时强化是"拿了就得马上用掉"，反而多了一层节奏——捡完要立刻往里压，别接着绕圈。
const BEACON := {
	"first_at": 30.0,
	"interval": 55.0,
	"life": 35.0,
	"heal": 15.0,
	"surge_time": 20.0,
	"surge_mult": 0.25,
	"pickup_radius": 36.0,
}

## 局内事件（第十二轮）：几次"打断节奏"的插曲。
##
## 为什么不做成"每 30 秒一次"：那样它就是第二条刷怪曲线，玩家会开始数秒。
## 现在只放四次，而且刻意错开奖励节奏（60 / 120 / 180 / 240 的强化剂）：
## 空投逼你离开中心区去拿（和补给舱是同一个动作，但更远、更值），
## 尸潮是"别贪、先清场"的压力测试。两类交替，一局里各两次。
const EVENTS := [
	{"at": 96.0, "kind": "airdrop", "tip": "空投坐标确认 —— 金色宝箱，去拿"},
	{"at": 158.0, "kind": "horde", "tip": "尸潮压境 —— 22 秒刷怪翻倍"},
	{"at": 222.0, "kind": "airdrop", "tip": "第二次空投 —— 别错过"},
	{"at": 268.0, "kind": "horde", "tip": "最后一波尸潮 —— 撑住"},
]
const HORDE_TIME := 22.0      # 尸潮持续秒数
const HORDE_MULT := 2.0       # 期间刷怪速率倍数
const HORDE_BURST := 8        # 触发瞬间额外甩出去的数量（走正常刷怪取点，不会贴脸）
const AIRDROP_DIST := [520.0, 900.0]   # 空投离玩家多远：太近没意义，太远懒得去

## 同一时间最多几只狙手：它不进权重池，是按概率单独骰的，所以必须用上限管住数量，
## 否则 8 只/秒的刷怪速率会把它刷成"满场炮台"。
const TURRET_CAP := 4

## 站桩远程（投手 / 光棱）的同屏上限。
## 它们保持距离、不往脸上扑，而自动索敌只打最近的那只——没有上限的话，
## 跑满 5 分钟会攒下 30+ 只，屏幕变成一堵不会消失的炮台墙（实测：光棱刷 36 只、36 只全活着）。
const KEEP_CAP := 5

## "乌兰巴托在下雨"的门槛：同屏敌方子弹数。
## 实测一局 300 秒的峰值是 36 发、每 20 秒采样均值 18，所以 22 是"明显进入弹幕阶段"的位置：
## 定 30 以上会变成"要看运气"，定 15 就几乎每局都秒过。
const ACH_RAIN_BULLETS := 22

## 一局的目标：活满 5 分钟。**没有波次**——刷怪按时间连续进行（见 spawn_rate），
## HUD 上只显示存活时间，不显示"第几波"。
const RUN_TIME := 300.0

## 精英出场的时间点（秒）：中期压一次，2/3 处再压一次，最后 15 秒收尾。
const ELITE_TIMES := [210.0, 285.0]

## 难度：标题界面三选一。spawn / hp / dmg 分别乘到刷怪速率、敌人血量、敌人伤害上。
const DIFFICULTIES := [
	{
		"id": "easy", "name": "简单",
		"desc": "敌人更少、更脆、打人更轻，适合先摸清玩法",
		"spawn": 0.80, "hp": 0.85, "dmg": 0.85,
	},
	{
		"id": "normal", "name": "普通",
		"desc": "设计基准：敌人数量和血量随时间平稳上涨",
		"spawn": 1.00, "hp": 1.00, "dmg": 1.00,
	},
	{
		"id": "hard", "name": "困难",
		"desc": "敌人更多更硬，挨一下很疼，只适合已经熟了的玩家",
		"spawn": 1.25, "hp": 1.15, "dmg": 1.20,
	},
]

const XP_LEVEL_BASE := 5
const XP_LEVEL_STEP := 9
## 杀戮回馈：每 N 次击杀才回一次血（原来是每杀一个就回 1，太强了）
const LIFESTEAL_KILLS := 10

const MAX_WEAPONS := 3

## 单把武器最多被强化 5 次；同一个强化本身也最多 5 次（自己抽自己抽到顶就进不了卡池）。
const MAX_WEAPON_LEVEL := 5

## 敌人攻击方式（功能扩展 ②）。四种行为：冲刺突脸 / 自爆 / 扇形弹幕 / 死亡分裂。
## 死亡分裂写在 brute 上：壁垒被打碎后裂成两只蜂群，不加新敌人类型也能有"质变"感。
const ATTACKS := {
	"runner": {
		"type": "charge", "cd": 3.5, "speed": 480.0, "time": 0.35, "range": 320.0,
	},
	"swarm": {
		# 原本想做"贴近后点火自爆"，但实测触发 0 次：自动索敌在 500px 外就把 5 血的蜂群点掉了，
		# 它根本走不到近身。改成"被击杀时自爆"——远程点杀安全，贴身清理会被炸到，机制才成立。
		"type": "deathblast", "radius": 90.0, "damage_mult": 1.4,
	},
	"brute": {
		"type": "fan", "cd": 3.0, "shots": 5, "spread": 0.55, "bullet_speed": 260.0, "bullet_damage": 9.0,
		"split_into": "swarm", "split_count": 2,
	},
	"elite": {
		"type": "fan", "cd": 2.5, "shots": 5, "spread": 0.45, "bullet_speed": 300.0, "bullet_damage": 12.0,
	},
	# 狙手：站在 keep 距离上，蓄力 charge 秒（这条时间就是玩家的反应窗口），
	# 锁定方向在**蓄力开始那一刻**定死——所以看到红线就该横移，别等它开火。
	# 太近了会后退（band 是"太远/太近"的宽容带），不会像游猎那样往脸上扑。
	"turret": {
		"type": "snipe", "cd": 2.8, "charge": 1.2, "range": 620.0,
		"keep": 430.0, "band": 70.0, "bullet_speed": 540.0, "bullet_damage": 18.0,
	},
	# 裂体：冲一段刺，死了裂成两只游猎（split 走的是壁垒同一条代码）
	"splitter": {
		"type": "charge", "cd": 3.0, "speed": 460.0, "time": 0.30, "range": 300.0,
		"split_into": "runner", "split_count": 2,
	},
	# 投手：站在 340 px 外抛一发慢弹。"keep" 让它在远处停住，别写成 snipe（那条会画红线）
	"lobber": {
		"type": "fan", "cd": 2.6, "shots": 1, "spread": 0.0,
		"bullet_speed": 210.0, "bullet_damage": 12.0,
		"keep": 340.0, "band": 80.0,
	},
	# 爆裂体：冲得最快，死在你脸上会炸（blast_on_death 在 enemy.gd 的 _die 里处理）
	"bomber": {
		"type": "charge", "cd": 4.0, "speed": 520.0, "time": 0.30, "range": 380.0,
		"blast_on_death": true, "radius": 84.0, "damage_mult": 1.6,
	},
	# 炮手：每 3.4 秒朝玩家当前位置吊一发，落点先画 0.75 秒的圈再炸。
	# 打的是"你现在站的地方"，所以只要你一直在动，它就打不中——这正是想要的
	# "别停下来"的压力。它自己走得不快，也不会保持距离，会一直往你身上贴。
	"mortar": {
		"type": "mortar", "cd": 3.4, "range": 520.0,
		"delay": 0.75, "radius": 72.0, "blast_damage": 14.0,
	},
	# 光棱：站住蓄力 0.9 秒（方向在蓄力开始就锁死）→ 瞬间打穿一条直线。
	# 和狙手的区别：狙手是一发慢弹（可以边躲边看），光棱是一整条线（只要不在线上就行）。
	"beam": {
		"type": "beam", "cd": 3.2, "charge": 0.9, "range": 560.0,
		"width": 30.0, "beam_damage": 16.0,
		"keep": 340.0, "band": 60.0,
	},
}


## 三种宠物（功能扩展 ⑥ 扩充）：开局三选一，只能选一个。
const PETS := [
	{
		"id": "dps", "name": "突击型浮游炮", "short": "高输出",
		"desc": "自动开火，伤害 10/级 · 射速 1.6/s · 不挡子弹",
		"damage": 10.0, "rate": 1.6, "buff": 0.0, "hp": 24.0, "block": false,
	},
	{
		"id": "buff", "name": "指挥型浮游炮", "short": "加伤害",
		"desc": "不开火，但给玩家全武器伤害 +12%/级",
		"damage": 0.0, "rate": 0.0, "buff": 0.12, "hp": 24.0, "block": false,
	},
	{
		"id": "shield", "name": "护盾型浮游炮", "short": "挡子弹",
		"desc": "替你吃掉敌方子弹，生命 60/级 · 伤害很低",
		"damage": 3.0, "rate": 0.8, "buff": 0.0, "hp": 60.0, "block": true,
	},
]

## 成就：一次性解锁，解锁瞬间在屏幕右上角弹一条提示。
## 存档里存的是 id，所以 id 定了就别改；名字可以随便改。
## 兰花草（被动）：每 interval 秒在玩家附近随机长出一株，敌人周期性掉血，life 秒后枯萎；
## 场上最多 cap 株。三个升级分别改"花期 / 播种间隔 / 数量上限"，每种最多升 3 次。
##
## 为什么花期每级 +4 秒而不是 +1："每 10 秒长一株、每株活 5 秒"意味着同一时刻最多 1 株，
## 那样"上限 3"和上限升级就永远是废卡。花期拉到 17 秒、间隔压到 4 秒之后，
## 同时存在的株数能到 4 株，上限才会真正卡住玩家——三张升级卡才算都有用。
const ORCHID := {
	"interval": 10.0,       # 播种间隔（秒）
	"life": 5.0,            # 花期（秒）
	"cap": 3,               # 场上上限
	"damage": 12.0,         # 每次脉冲的基础伤害（还会乘玩家的伤害倍率）
	"pulse": 0.45,          # 脉冲间隔（秒）
	"radius": 70.0,         # 伤害半径
	"spawn_min": 140.0,     # 长在离玩家这个距离之间——太远敌人走不到，太近看不清
	"spawn_max": 220.0,
	"life_step": 4.0,
	"interval_step": 2.0,
	"interval_min": 4.0,
	"cap_step": 1,
	"cap_max": 6,
	"max_level": 3,
}

## 相位护盾（被动）：每 interval 秒相位化 duration 秒，这段时间**免疫一切伤害**。
## 和兰花草一样是"先解锁、再升级"的两段式：解锁卡 1 张，之后"间隔更短 / 相位更久"各最多升 2 级。
##
## 为什么上限只到「7 秒里 3 秒」：满级 3.0 / 7.0 = **43% 的无敌覆盖**，已经是这一局第二强的防御向投资
## （要花 5 次三选一：1 解锁 + 2 间隔 + 2 时长）；再往上（比如 5 秒里 3 秒 = 60%）会让"站撸"变成正解，
## 而这款游戏的核心是走位。基础档 2 / 10 = 20% 的免伤覆盖，相当于"每 5 秒里有 1 秒完全不怕",
## 但只能挡那 1 秒——和"每一下都少掉一点"的减伤比，它更刺激，也更依赖你判断什么时候该站住。
const AEGIS := {
	"interval": 10.0,        # 基础间隔（秒）
	"duration": 2.0,         # 基础无敌时长（秒）
	"interval_step": 1.5,    # 每级缩短
	"interval_min": 6.5,     # 间隔下限
	"duration_step": 0.5,    # 每级延长
	"duration_max": 3.0,     # 时长上限
	"max_level": 2,          # 两条升级线各自最多 2 级
}

## 每 60 秒一次的"强化剂"（内部还叫 blessing / curse，玩家看到的一律叫强化剂）。
## 一支**微量**：小幅纯收益，不冒险的保底；
## 一支**重注**：大幅收益 + 明确代价，赌不赌由你。
## 名字直接写清作用，玩家不用先记"贪婪=加经验"这种映射。
##
## 微量那一档第二轮砍过一半：原来是 +8%（生命 +15），现在统一 +4%（生命 +8）——
## 微量剂的定位是"保底"，收益一旦接近重注剂，重注剂的代价就没人愿意付了。
const BLESSINGS := [
	{"id": "dmg", "name": "伤害强化剂·微量", "desc": "全武器伤害 +4%", "stat": "damage", "delta": 0.04},
	{"id": "rate", "name": "攻速强化剂·微量", "desc": "全武器攻速 +4%", "stat": "rate", "delta": 0.04},
	{"id": "move", "name": "移速强化剂·微量", "desc": "移速 +4%", "stat": "move", "delta": 0.04},
	{"id": "hp", "name": "生命强化剂·微量", "desc": "最大生命 +8，并回复 8", "stat": "max_hp", "delta": 8.0},
	{"id": "crit", "name": "暴击强化剂·微量", "desc": "暴击率 +3%", "stat": "crit", "delta": 0.03},
	{"id": "range", "name": "距离强化剂·微量", "desc": "全武器攻击距离 +4%", "stat": "range", "delta": 0.04},
]

const CURSES := [
	{"id": "blood", "name": "伤害强化剂·重注", "desc": "全武器伤害 +22%", "cost": "最大生命 -20",
	 "stat": "damage", "delta": 0.22, "cost_stat": "max_hp", "cost_delta": -20.0},
	{"id": "glass", "name": "伤害强化剂·极限", "desc": "全武器伤害 +30%", "cost": "受到伤害 +20%",
	 "stat": "damage", "delta": 0.30, "cost_stat": "armor", "cost_delta": 0.20},
	{"id": "haste", "name": "攻速强化剂·重注", "desc": "全武器攻速 +30%", "cost": "移速 -12%",
	 "stat": "rate", "delta": 0.30, "cost_stat": "move", "cost_delta": -0.12},
	{"id": "greed", "name": "经验强化剂·重注", "desc": "经验获取 +35%", "cost": "最大生命 -15",
	 "stat": "xp", "delta": 0.35, "cost_stat": "max_hp", "cost_delta": -15.0},
	{"id": "berserk", "name": "移速强化剂·重注", "desc": "移速 +22%", "cost": "受到伤害 +12%",
	 "stat": "move", "delta": 0.22, "cost_stat": "armor", "cost_delta": 0.12},
	{"id": "overload", "name": "攻速强化剂·过载", "desc": "全武器攻速 +25%", "cost": "攻击距离 -15%",
	 "stat": "rate", "delta": 0.25, "cost_stat": "range", "cost_delta": -0.15},
]

const ACHIEVEMENTS := [
	{"id": "first_run", "name": "康神开播了我靠真的假的", "hint": "第一次进入游戏"},
	{"id": "kills_100", "name": "酱味大鸡", "hint": "累计击杀 100 个敌人"},
	{"id": "three_weapons", "name": "收到，暴力了啊", "hint": "同时持有 3 把武器"},
	{"id": "defeat", "name": "好，我承认我打不过CXY好吧", "hint": "第一次被击败"},
	# —— 下面这几条是"玩梗"成就，条件都写死在这款游戏自己的机制上 ——
	{"id": "summon", "name": "通灵", "hint": "把浮游炮养到 5 级"},
	{"id": "stroll", "name": "饭后闲步", "hint": "活到 2:00 一次都没冲刺"},
	{"id": "softlegs", "name": "软脚虾", "hint": "一次冲刺都没用就倒下"},
	{"id": "rain", "name": "乌兰巴托在下雨", "hint": "同屏 22 发以上敌方子弹"},
	{"id": "empty_sorrow", "name": "空悲切", "hint": "练到 20 级还是没活过 5:00"},
	{"id": "falcon_dance", "name": "法尔孔战舞", "hint": "一次冲刺穿过 3 只敌人还活着"},
	{"id": "mid_gate", "name": "先过中门再谈未来", "hint": "从运输机机舱里横穿一次"},
	# 唯一的"难度向"成就：困难模式通关。名字是一整句，故意让它长——
	# 面板一页 12 格装不下，所以面板改成翻页了（鼠标滚轮翻页）。
	{"id": "champion", "name": "maybe not today, maybe not tomorrow, maybe not next month, but one day i will be the champion",
	 "hint": "通关困难难度"},
	# —— 第十一轮新增 8 条 ——
	# 标准是"这件小事在这款游戏里真的做得到"，而且每条对应一个不同的动作：
	# 练枪 / 练强化 / 无伤走位 / 擦线 / 群伤 / 捡补给 / 长线积累 / 通关。
	{"id": "max_weapon", "name": "这把枪我认了", "hint": "把任意一把武器练到 Lv.5"},
	{"id": "mod_master", "name": "一辈子只干一件事", "hint": "把任意一条适配强化升满"},
	{"id": "untouched_60", "name": "六十秒真男人", "hint": "连续 60 秒不受伤"},
	{"id": "graze", "name": "头发丝那么细", "hint": "擦着光棱光束躲过去 3 次"},
	{"id": "triple", "name": "一发入魂三连", "hint": "同一发子弹打中 3 个敌人"},
	{"id": "beacon_3", "name": "捡垃圾专业户", "hint": "一局里取到 3 个补给"},
	{"id": "kills_1000", "name": "满汉全席", "hint": "累计击杀 1000 个敌人"},
	{"id": "normal_clear", "name": "普通人也有春天", "hint": "通关普通难度"},
	# —— 第二十六轮新增：武器类型向 ——
	# 名字借的是"只会用刀的那位"：这款游戏里近战 4 把（环刃 / 回旋镰 / 长刀 / 链锯），
	# 输出全靠贴脸，和一个只会挥刀的角色是同一路数。
	{"id": "genji", "name": "源氏", "hint": "只用近战武器通关"},
]


static func achievement_name(ach_id: String) -> String:
	for a in ACHIEVEMENTS:
		if String(a["id"]) == ach_id:
			return String(a["name"])
	return ach_id


## 近战判定只有这一处：orbital（环刃）/ arc（长刀、链锯）/ boomerang（回旋镰）。
## 成就「源氏」和成就面板的进度文字都读它——两边各写一遍迟早会走样。
## 远程那 6 把的 type 是 projectile（默认值），所以这里只列近战三种。
static func is_melee(wid: String) -> bool:
	var w: Dictionary = WEAPONS.get(wid, {})
	var t := String(w.get("type", "projectile"))
	return t == "orbital" or t == "arc" or t == "boomerang"


## 刷怪速率（只/秒）按**存活时间**连续上涨：开局 4.3，每秒 +0.0125，5 分钟时到 8.0 封顶。
## 曲线是一路的斜坡而不是台阶——玩家不会感觉到"第几波突然变难"，而是慢慢被压住。
## 刷怪速率：**开局 40 秒缓入**，之后接回原来的曲线。
## 原来 0 秒就是 4.3 只/秒，第一波敌人在 4~6 秒就贴到脸上，而这时候玩家只有一把 Lv1 的枪、
## 没有词条、也没有移速加成。实测（`tools/make_earlycheck.py`，会死人的风筝机器人）：
## 四个种子里三个在 14~16 秒就倒下。缓入后在同样的种子上是 20 / 34 / 121 / 21 秒。
## 40 秒之后完全回到原曲线，后期一点没动。
static func spawn_rate(t: float) -> float:
	var base := minf(4.3 + 0.0125 * t, 8.0)
	if t >= 40.0:
		return base
	return lerpf(2.4, base, t / 40.0)


## 敌人血量倍率：同样按时间连续上涨，5 分钟时约 1.89 倍。
static func hp_mult(t: float) -> float:
	return 0.9 + 0.0033 * t


static func xp_need_for(level: int) -> int:
	return XP_LEVEL_BASE + XP_LEVEL_STEP * level


## 加权抽取：游猎 6 / 蜂群 3 / 壁垒 1。
## 不做等权——等权会让 55 血的壁垒占到三分之一，波内平均血量突然翻倍（仿真里验证过）。
## 新敌人按时间"解锁"：蜂群 50 秒后出现，壁垒 120 秒后出现。
static func pick_enemy(t: float, rng: RandomNumberGenerator) -> String:
	# 狙手（远程炮台）：100 秒后按独立概率出现，**不进权重池**——
	# 它不该像杂兵那样成批刷，数量由 GameData.TURRET_CAP 管住。
	if t >= 100.0 and rng.randf() < 0.10:
		return "turret"
	var pool: Array = []
	for i in 6:
		pool.append("runner")
	if t >= 45.0:
		for i in 2:
			pool.append("splitter")      # 会裂成两只游猎
	if t >= 50.0:
		for i in 3:
			pool.append("swarm")
	if t >= 90.0:
		pool.append("lobber")            # 隔着一段距离抛弹
	if t >= 120.0:
		pool.append("brute")
	if t >= 150.0:
		pool.append("bomber")            # 贴脸自爆
	if t >= 110.0:
		pool.append("mortar")            # 往你脚下吊炮弹
	if t >= 175.0:
		pool.append("beam")              # 站定打穿一条线
	return String(pool[rng.randi_range(0, pool.size() - 1)])


## 难度按 id 取配置；找不到就退回普通
static func difficulty_by_id(diff_id: String) -> Dictionary:
	for d in DIFFICULTIES:
		if String(d["id"]) == diff_id:
			return d
	return DIFFICULTIES[1]