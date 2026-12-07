class_name TDPet
extends StaticBody2D
## 浮游炮（功能扩展 ⑥）：三种可选，三选一。
##   dps    突击型：自动开火，伤害/射速高
##   buff   指挥型：不开火，给玩家加伤害
##   shield 护盾型：吃掉敌方子弹（碰撞层 32 才生效），伤害很低
## 被打爆后 6 秒复活。等级随玩家拿到的词条数增长。

const BULLET := preload("res://scenes/bullet.tscn")

var game = null
var player = null
var kind := "dps"
var cfg: Dictionary = {}
var hp := 24.0
var max_hp := 24.0
var fire_timer := 0.6
var level := 1
var active := true
var respawn_timer := 0.0
var orbit_angle := 0.0


func setup(g, p, pet_kind: String) -> void:
	game = g
	player = p
	kind = pet_kind
	for e in GameData.PETS:
		if String(e["id"]) == pet_kind:
			cfg = e
			break
	max_hp = float(cfg.get("hp", 24.0))
	hp = max_hp
	# 只有护盾型才真正挡子弹：其余把碰撞层关掉，敌方子弹会直接穿过它
	collision_layer = 32 if bool(cfg.get("block", false)) else 0


func _ready() -> void:
	add_to_group("pets")


func stats() -> Dictionary:
	var owned := 0
	if player != null:
		owned = player.pet_level_score()      # 词条数 + 每张「通灵」算 3 个
	level = clampi(1 + int(owned / 3), 1, 5)
	var lv := float(level - 1)
	return {
		"level": level,        # 成就"通灵"要看这个值，别只当它是内部变量
		"damage": float(cfg.get("damage", 0.0)) + 2.0 * lv,
		"rate": float(cfg.get("rate", 0.0)) * (1.0 + 0.05 * lv),
		"buff": float(cfg.get("buff", 0.0)) * (1.0 + 0.25 * lv),
	}


func _physics_process(delta: float) -> void:
	if player == null or game == null or not game.is_playing():
		return

	if not active:
		respawn_timer -= delta
		if respawn_timer <= 0.0:
			_revive()
		return

	orbit_angle += delta * 1.2
	var offset := Vector2.from_angle(orbit_angle) * 46.0 + Vector2(0.0, -26.0)
	global_position = player.global_position + offset

	var st := stats()
	player.pet_bonus = float(st["buff"])

	if float(st["rate"]) <= 0.0:
		return
	fire_timer -= delta
	if fire_timer > 0.0:
		return
	var target = _nearest_enemy(440.0)
	if target == null:
		fire_timer = 0.2
		return
	fire_timer = 1.0 / float(st["rate"])
	var dir: Vector2 = (target.global_position - global_position).normalized()
	var b := BULLET.instantiate() as TDBullet
	b.setup(global_position, dir, float(st["damage"]), 780.0, 0, false,
		Color("fff0a0"), false, 0.0, 0.0)
	get_tree().current_scene.add_child(b)


func _nearest_enemy(max_range: float):
	var best = null
	var best_d := max_range
	var nodes: Array = get_tree().get_nodes_in_group("enemies")
	for e in nodes:
		if not is_instance_valid(e):
			continue
		var d: float = global_position.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best


func take_damage(amount: float) -> void:
	if not active or not bool(cfg.get("block", false)):
		return          # 非护盾型不吸收伤害
	hp -= amount
	if hp <= 0.0:
		hp = 0.0
		_deactivate()


func _deactivate() -> void:
	active = false
	respawn_timer = 6.0
	visible = false
	set_deferred("collision_layer", 0)
	if player != null:
		player.pet_bonus = 0.0
	FX.blast(get_tree().current_scene, global_position, 40.0)


func _revive() -> void:
	active = true
	hp = max_hp
	visible = true
	if bool(cfg.get("block", false)):
		set_deferred("collision_layer", 32)