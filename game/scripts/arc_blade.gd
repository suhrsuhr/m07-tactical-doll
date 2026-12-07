class_name TDArcBlade
extends Node2D
## 挥砍型近战：「斩马刀」「链锯」走这里。
##
## 和环绕刃（TDOrbital）的区别：
##   orbital 是"绕着人转、扫到谁算谁"——自动、连续、但只碰得到刃经过的地方；
##   arc 是"对着最近的敌人砍一刀"——有节奏、扇形内一次砍几个（有上限），砍完要等。
## 所以 arc 强在清一片、弱在"砍完这一刀就得站着等"，走位被压住的时候最难受。
##
## 为什么不是物理判定：扇形 + 数量上限用一次距离/夹角循环就够了，
## 建 Area2D 反而要处理"同一帧多个重叠体"的老问题（见 bullet.gd 的 _spent）。

const SWING_TIME := 0.16       # 刃光的持续时间（纯表现，不影响伤害）

var game = null
var wid := "saber"
var base_reach := 150.0
var base_arc := 0.70           # 半角（弧度）：±0.70 约等于 80°
var max_targets := 4
var base_rate := 1.2
var tint := Color("ffd7a0")

var _cd := 0.0
var _swing := 0.0
var _dir := Vector2.RIGHT
var _reach := 150.0
var _half := 0.70


func setup(g, w: Dictionary, id: String) -> void:
	game = g
	wid = id
	base_reach = float(w.get("range", 150.0))
	base_arc = float(w.get("arc", 0.7))
	max_targets = int(w.get("max_targets", 4))
	base_rate = float(w.get("rate", 1.2))
	tint = Color(String(w.get("color", "ffd7a0")))


func _physics_process(delta: float) -> void:
	if game == null or not game.is_playing():
		return
	var p = game.player
	var mods: Dictionary = p.weapon_mods.get(wid, {})

	# 和投射物武器共用同一套乘区：通用伤害/射速、武器等级、武器词条、冲刺爆发
	var damage := float(p.weapon_damage(wid))
	var rate: float = base_rate * float(p.rate_mult) * float(mods.get("rate", 1.0))
	rate *= float(p.weapon_level_rate_mult(wid))
	if float(p.burst_timer) > 0.0:
		rate *= float(GameData.PLAYER["burst_rate_mult"])
	_reach = base_reach * float(p.range_mult) * float(mods.get("range", 1.0))
	_half = base_arc + float(mods.get("arc", 0.0))

	_cd = maxf(_cd - delta, 0.0)
	if _swing > 0.0:
		_swing = maxf(_swing - delta, 0.0)
		queue_redraw()

	if _cd > 0.0:
		return
	var target = _pick_target(p)
	if target == null:
		return
	_swing_now(p, target, damage, rate)


## 瞄最近的那个敌人（自动索敌，和全自动射击的口径一致）；够不着就不挥空
func _pick_target(p):
	var best = null
	var best_d := _reach * 1.15
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		var d: float = p.global_position.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best


func _swing_now(p, target, damage: float, rate: float) -> void:
	var to: Vector2 = target.global_position - p.global_position
	_dir = to.normalized() if to.length() > 0.5 else Vector2.RIGHT
	_cd = 1.0 / maxf(rate, 0.1)
	_swing = SWING_TIME
	Sfx.play("slash", -2.0)

	# 扇形内、由近到远，最多 max_targets 个
	var hits: Array = []
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		var rel: Vector2 = e.global_position - p.global_position
		if rel.length() > _reach + float(e.radius):
			continue
		if absf(_dir.angle_to(rel.normalized())) > _half:
			continue
		hits.append([rel.length(), e])
	hits.sort_custom(func(a, b): return float(a[0]) < float(b[0]))

	for i in mini(hits.size(), max_targets):
		var e = hits[i][1]
		var crit: bool = randf() < float(p.crit_chance)
		var dmg: float = damage * (float(p.crit_dmg) if crit else 1.0)
		e.take_hit(dmg, false, crit, _dir)
	queue_redraw()


## 刃光：一道由内向外推出去的弧 + 两侧收边的细线，0.16 秒淡出。
## 画在玩家身上（本节点是 player 的子节点、坐标 0,0），所以不用追位置。
func _draw() -> void:
	if _swing <= 0.0:
		return
	var k: float = clampf(_swing / SWING_TIME, 0.0, 1.0)     # 1 → 0
	var a: float = k * k                                      # 末尾收得更快，像刀光
	draw_set_transform(Vector2.ZERO, _dir.angle(), Vector2.ONE)
	var r: float = _reach * (0.55 + 0.45 * (1.0 - a))
	draw_arc(Vector2.ZERO, r, -_half, _half, 22, Color(tint, 0.16 * a), 22.0)
	draw_arc(Vector2.ZERO, r, -_half, _half, 22, Color(1, 1, 1, 0.75 * a), 7.0)
	draw_arc(Vector2.ZERO, r * 0.62, -_half * 0.9, _half * 0.9, 18, Color(tint, 0.5 * a), 3.0)
	# 两端各一道短边线，把"扇形"的边界说清楚
	for sgn in [-1.0, 1.0]:
		var v := Vector2.from_angle(sgn * _half)
		draw_line(v * r * 0.35, v * r, Color(tint, 0.45 * a), 2.0)