class_name TDOrchid
extends Node2D
## 兰花草（被动）：长在玩家附近，周期性灼伤范围内的敌人，几秒后枯萎。
## 不参与物理，靠距离判定——同屏大量敌人时比 Area2D 便宜，也不会和子弹互相干扰。

var game = null
var damage := 9.0
var radius := 70.0
var pulse_cd := 0.45
var life := 5.0
var max_life := 5.0

var _pulse_timer := 0.0
var _ring := 0.0                       # 脉冲环的扩散进度（1 → 0）
var _sprite: Sprite2D


func setup(g, dmg: float, life_time: float) -> void:
	game = g
	damage = dmg
	life = life_time
	max_life = maxf(life_time, 0.01)
	radius = float(GameData.ORCHID["radius"])
	pulse_cd = float(GameData.ORCHID["pulse"])


func _ready() -> void:
	add_to_group("orchids")
	# 不要设 z_index = -1：主场景的 Arena 是同级节点、z 为 0，负 z 会把整株花藏到地面下面
	z_index = 0
	_sprite = $Sprite as Sprite2D
	_sprite.texture = preload("res://art/orchid.png")
	_sprite.position = Vector2(0, -4)  # 花立在格子上，稍微上移一点


func _process(delta: float) -> void:
	if game != null and not game.is_playing():
		return
	life -= delta
	_pulse_timer -= delta
	_ring = maxf(_ring - delta * 2.2, 0.0)
	if _pulse_timer <= 0.0:
		_pulse_timer = pulse_cd
		_ring = 1.0
		_pulse_damage()
	# 快枯萎时闪一下，提示"要没了"
	if _sprite != null:
		_sprite.modulate.a = 1.0 if life > 1.0 else 0.35 + 0.65 * absf(sin(life * 12.0))
	if life <= 0.0:
		queue_free()
	queue_redraw()


func _pulse_damage() -> void:
	if game == null:
		return
	var nodes: Array = get_tree().get_nodes_in_group("enemies")
	for e in nodes:
		if not is_instance_valid(e):
			continue
		if global_position.distance_to(e.global_position) <= radius + float(e.radius):
			e.take_hit(damage)


func _draw() -> void:
	# 范围圈必须"看得见"：第一版 alpha 0.30/0.07 在近黑底上几乎读不出来，
	# 渲染帧里只剩一朵花、看不出它管多大一片。加深 + 加宽。
	draw_circle(Vector2.ZERO, radius, Color(0.36, 0.72, 1.0, 0.10))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, Color(0.55, 0.86, 1.0, 0.62), 3.0, true)
	if _ring > 0.0:
		draw_arc(Vector2.ZERO, radius * (0.30 + 0.70 * (1.0 - _ring)), 0.0, TAU, 48,
			Color(0.75, 0.96, 1.0, 0.85 * _ring), 3.0, true)