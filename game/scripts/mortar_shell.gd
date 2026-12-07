class_name TDMortarShell
extends Node2D
## 炮手的落点炮弹：先在地上画一个红圈，delay 秒后炸开。
##
## 为什么不做成"一颗飞行的子弹"：
##   · 飞行的东西可以半路打掉/穿过去，威胁就变成了"再躲一次子弹"；
##   · 落点圈是**位置威胁**——它逼你在圈合拢之前离开脚下这块地，
##     和"看到红线横移"（狙手）、"绕着走"（投掷手）是三种不同的躲法。
##
## 圈会从 0 长到 radius（填充）+ 外圈固定，越接近爆炸越亮。

var game = null
var delay := 0.75
var radius := 72.0
var damage := 14.0
var t := 0.0


func setup(g, pos: Vector2, dly: float, rad: float, dmg: float) -> void:
	game = g
	global_position = pos
	delay = maxf(dly, 0.05)
	radius = rad
	damage = dmg


func _process(delta: float) -> void:
	if game != null and not game.is_playing():
		return
	t += delta
	queue_redraw()
	if t >= delay:
		_boom()


func _draw() -> void:
	var k := clampf(t / delay, 0.0, 1.0)
	# 外圈：固定的"最终范围"，一直在
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, Color(1.0, 0.42, 0.30, 0.45 + 0.30 * k), 2.0, true)
	# 内圈：随倒计时长大，填满即炸
	draw_circle(Vector2.ZERO, radius * k, Color(1.0, 0.34, 0.24, 0.10 + 0.16 * k))
	# 中心一个十字准星，告诉玩家"这就是落点"
	draw_line(Vector2(-6, 0), Vector2(6, 0), Color(1.0, 0.6, 0.45, 0.5 + 0.4 * k), 1.5)
	draw_line(Vector2(0, -6), Vector2(0, 6), Color(1.0, 0.6, 0.45, 0.5 + 0.4 * k), 1.5)


func _boom() -> void:
	if game != null and game.player != null:
		var p = game.player
		if global_position.distance_to(p.global_position) <= radius + float(p.radius):
			p.take_damage(damage)
		FX.blast(game, global_position, radius * 0.8, Color(1.0, 0.55, 0.3, 0.9))
		Sfx.play("boom", -10.0)
	queue_free()