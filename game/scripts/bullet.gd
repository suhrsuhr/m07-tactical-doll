class_name TDBullet
extends Area2D
## 子弹。玩家子弹打敌人（layer 2），敌人子弹打玩家（layer 1）。
## 功能扩展 ④之后支持三种行为：
##   普通 projectile：直线命中即消失（可穿透）
##   爆炸 explosive：命中后对半径内所有敌人造成 70% 伤害
##   追踪 homing：飞行中持续朝最近敌人转向

var velocity := Vector2.ZERO
var damage := 0.0
var pierce := 0
var life := 1.4
var hostile := false
var slow := false
var crit := false          # 这一发是暴击（player.gd 开火时定，命中时决定飘字样式和顿帧）
var blast_radius := 0.0
var homing := 0.0
var game = null            # 父节点 TDGame；用来判断"现在是不是暂停中"（看成就页时）
var _spent := false        # 这一发是不是已经用掉了（爆炸弹同帧压到多只怪时只炸一次）
var _hit_count := 0        # 这一发命中过几个敌人（成就「一发入魂三连」用）
var max_dist := 0.0        # 射程：飞出这么远就消失（追踪弹不裁，见 _physics_process）
var _start := Vector2.ZERO


func _ready() -> void:
	add_to_group("bullets")       # 成就"乌兰巴托在下雨"要数同屏敌方子弹
	body_entered.connect(_on_body_entered)
	# 子弹都被 add_child 到主场景下，父节点就是 TDGame
	var parent := get_parent()
	if parent != null and parent.has_method("is_playing"):
		game = parent


## 必须在 add_child 之前调用。
func setup(start_pos: Vector2, dir: Vector2, dmg: float, spd: float,
		pierce_count: int, is_hostile: bool, tint: Color, slow_on_hit: bool = false,
		blast: float = 0.0, homing_rate: float = 0.0, reach: float = 0.0) -> void:
	position = start_pos
	_start = start_pos
	max_dist = reach          # 0 = 不裁（敌方子弹、以及没配射程的调用）
	velocity = dir.normalized() * spd
	damage = dmg
	pierce = pierce_count
	hostile = is_hostile
	slow = slow_on_hit
	blast_radius = blast
	homing = homing_rate
	collision_mask = (1 | 32) if hostile else 2   # 敌方子弹也会命中浮游炮（层 32）
	rotation = dir.angle()
	# 矢量弹丸：白色胶囊贴图 + modulate 染色，不同形态只改 scale（不再各画一张图）
	var visual := $Visual as Sprite2D
	visual.modulate = tint
	visual.scale = Vector2.ONE
	if blast_radius > 0.0:
		visual.scale = Vector2(1.5, 1.5)          # 榴弹：画大一圈，视觉上"重"
	if homing > 0.0:
		rotation = deg_to_rad(45.0)               # 追踪弹斜着起飞，看得出来在"转头"
	if pierce >= 90:
		# 贯穿激光：拉成一道 60×6 的光束（基础 16×8 → 3.75 × 0.75）
		visual.scale = Vector2(3.75, 0.75)
		visual.modulate = Color(0.75, 1.0, 1.0)
	queue_redraw()


## 弹丸的短尾迹：用同一颗子弹的颜色，尾迹在弹体后面，方向由节点 rotation 统一管理。
## 长度刻意只有十几像素——它负责"看清飞行方向"，不是把屏幕画成一张激光网。
func _draw() -> void:
	var visual := $Visual as Sprite2D
	var c: Color = visual.modulate
	var length := 16.0
	if blast_radius > 0.0:
		length = 10.0
	elif pierce >= 90:
		length = 34.0
	elif hostile:
		length = 9.0
	draw_line(Vector2(-length, 0), Vector2(-4, 0), Color(c, 0.13), 5.0, true)
	draw_line(Vector2(-length * 0.78, 0), Vector2(-4, 0), Color(c, 0.46), 1.5, true)


func _physics_process(delta: float) -> void:
	if game != null and not game.is_playing():
		return          # 升级面板 / 成就页打开时，子弹也冻住
	if homing > 0.0 and not hostile:
		var target = _nearest_enemy()
		if target != null:
			var desired: Vector2 = (target.global_position - global_position).normalized()
			var cur := velocity.normalized()
			var new_dir := cur.lerp(desired, clampf(homing * delta, 0.0, 1.0)).normalized()
			velocity = new_dir * velocity.length()
			rotation = new_dir.angle()
	position += velocity * delta
	life -= delta
	# 射程：普通弹飞出去这么远就没了（从**发射点**量，不是从玩家当前位置量）。
	# 追踪弹不裁——它的任务就是拐着弯追到人，按直线距离裁会把半路拐弯的它提前删掉。
	if max_dist > 0.0 and homing <= 0.0 and not hostile:
		if _start.distance_to(global_position) >= max_dist:
			queue_free()
			return
	if life <= 0.0:
		queue_free()


func _nearest_enemy():
	var best = null
	var best_d := 1e9
	var nodes: Array = get_tree().get_nodes_in_group("enemies")
	for e in nodes:
		if not is_instance_valid(e):
			continue
		var d: float = global_position.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best


func _on_body_entered(body) -> void:
	if _spent:
		return
	if hostile:
		if body.is_in_group("player"):
			body.take_damage(damage)
			_spent = true
			queue_free()
		elif body.is_in_group("pets"):
			body.take_damage(damage)   # 浮游炮替玩家挡下这一发
			_spent = true
			queue_free()
		return
	if body.is_in_group("enemies"):
		Sfx.play("hit")
		if blast_radius > 0.0:
			# 榴弹：一发只炸一次。Area2D 在同一物理帧里会对重叠的每一只怪各发一次
			# body_entered，而 queue_free 要到帧末才生效——不挡住就会连炸好几次，
			# 实测能刷出 5 万多次击杀。
			_spent = true
			_explode()
			return
		body.take_hit(damage, slow, crit, -velocity.normalized())
		# 穿透弹一路串糖葫芦：数到第 3 只就报一次「一发入魂三连」
		_hit_count += 1
		if _hit_count >= 3 and game != null:
			game.on_multi_hit(_hit_count)
		if pierce > 0:
			pierce -= 1
		else:
			_spent = true
			queue_free()


## 爆炸：命中点半径内的所有敌人吃 70% 伤害
func _explode() -> void:
	var nodes: Array = get_tree().get_nodes_in_group("enemies")
	var hits := 0
	for e in nodes:
		if not is_instance_valid(e):
			continue
		if global_position.distance_to(e.global_position) <= blast_radius + float(e.radius):
			# 爆炸的推力从爆心往外：命中的那只不吃推（方向为零），周围的被炸开
			e.take_hit(damage * 0.7, false, false,
				(e.global_position - global_position).normalized())
			hits += 1
	# 一发榴弹同时炸到 3 只，也算「一发入魂三连」
	if hits >= 3 and game != null:
		game.on_multi_hit(hits)
	FX.blast(get_tree().current_scene, global_position, blast_radius)
	queue_free()