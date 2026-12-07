class_name TDBeacon
extends Node2D
## 坠落补给舱（功能扩展 ⑧）：每 55 秒在**视野外**投放一个，35 秒内走过去取才算数。
##
## 设计意图：四屏地图现在只是"跑得开"，没有一个机制逼玩家离开安全的中心区。
## 补给舱把大地图变成一个"要不要走这一趟"的决策，而不是纯靠跑图拖时间。
##
## 取到 = 回 15 生命 + 20 秒"补给强化"（全武器伤害 +25%）。
## 为什么是限时而不是永久：永久加成会把 5 次补给变成免费数值滚雪球；
## 限时反而多一层节奏——捡完这 20 秒你得往里压，别接着绕圈。
##
## 全部用 draw_* 画，没有贴图（和"美术全脚本生成"一致）。

var game = null
var life := 35.0
var max_life := 35.0
var taken := false
var _t := 0.0


func setup(g, life_seconds: float) -> void:
	game = g
	max_life = maxf(life_seconds, 1.0)
	life = max_life


func _ready() -> void:
	add_to_group("beacons")
	z_index = -2          # 在地上（地形之上、单位之下）


func _process(delta: float) -> void:
	if taken:
		return
	# 面板打开时和敌人/子弹一起冻结：不然会出现"看着升级面板，补给舱自己过期了"
	if game == null or not bool(game.is_playing()):
		return
	_t += delta
	life -= delta
	queue_redraw()
	if life <= 0.0:
		_expire()
		return
	# 拾取判定放在补给舱自己身上：谁被碰到谁负责，省得 game.gd 每帧遍历
	var pl = get_tree().get_first_node_in_group("player")
	if pl != null and global_position.distance_to(pl.global_position) <= float(GameData.BEACON["pickup_radius"]):
		taken = true
		if game != null:
			game.on_beacon_collected(self)
		queue_free()


## 过期：闪一下消失（不弹提示，别在最后一秒还在打架时刷屏）
func _expire() -> void:
	taken = true
	FX.blast(get_tree().current_scene, global_position, 30.0, Color(0.55, 0.62, 0.78, 0.7))
	queue_free()


func _draw() -> void:
	var frac := clampf(life / maxf(max_life, 0.01), 0.0, 1.0)
	var pulse := 0.5 + 0.5 * sin(_t * 4.0)
	var gold := Color(1.0, 0.78, 0.34)

	# 地面光圈：两层，外层随呼吸涨缩
	draw_circle(Vector2.ZERO, 30.0 + 3.0 * pulse, Color(gold.r, gold.g, gold.b, 0.09))
	draw_circle(Vector2.ZERO, 20.0, Color(gold.r, gold.g, gold.b, 0.15))

	# 光柱：三层由宽到窄、由亮到淡的梯形，越往上越散
	var h := 150.0
	for i in 3:
		var w0 := 17.0 - float(i) * 4.5
		var w1 := 12.0 - float(i) * 4.0
		var a := 0.20 - float(i) * 0.05
		draw_colored_polygon(PackedVector2Array([
			Vector2(-w0, 0.0), Vector2(w0, 0.0), Vector2(w1, -h), Vector2(-w1, -h),
		]), Color(gold.r, gold.g, gold.b, a))

	# 舱体：悬浮的胶囊（矩形 + 两个圆帽），金色灯带 + 顶部信号灯
	var bob := -8.0 + sin(_t * 3.0) * 2.5
	var body := Rect2(Vector2(-9.0, -16.0 + bob), Vector2(18.0, 24.0))
	draw_circle(Vector2(0.0, -16.0 + bob), 9.0, Color(0.16, 0.14, 0.12))
	draw_circle(Vector2(0.0, 8.0 + bob), 9.0, Color(0.16, 0.14, 0.12))
	draw_rect(body, Color(0.16, 0.14, 0.12))
	var inner := body.grow(-2.0)
	draw_circle(Vector2(0.0, -16.0 + bob), 7.0, Color(0.44, 0.36, 0.26))
	draw_circle(Vector2(0.0, 8.0 + bob), 7.0, Color(0.44, 0.36, 0.26))
	draw_rect(inner, Color(0.44, 0.36, 0.26))
	# 金色灯带（两横）
	draw_rect(Rect2(Vector2(-7.0, -9.0 + bob), Vector2(14.0, 3.0)), Color(gold.r, gold.g, gold.b, 0.95))
	draw_rect(Rect2(Vector2(-7.0, 2.0 + bob), Vector2(14.0, 3.0)), Color(gold.r, gold.g, gold.b, 0.95))
	# 顶部信号灯
	draw_circle(Vector2(0.0, -17.0 + bob), 3.2, Color(1.0, 0.94, 0.72, 0.6 + 0.4 * pulse))

	# 剩余时间圆环：从 12 点方向顺时针走完，走完就过期
	draw_arc(Vector2.ZERO, 26.0, -PI * 0.5, -PI * 0.5 + TAU * frac, 32,
		Color(gold.r, gold.g, gold.b, 0.75), 3.0, true)
	# 舱体轮廓（矢量风：一圈深色描边）
	draw_arc(Vector2(0.0, -8.0 + bob), 10.5, 0.0, TAU, 28, Color(0.06, 0.06, 0.08, 0.9), 1.5, true)