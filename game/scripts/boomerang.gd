class_name TDBoomerang
extends Node2D
## 投掷近战：「收割」巨镰。甩出去 → 飞到底 → 回手，路上碰到的敌人按冷却掉血。
##
## 为什么不是又一个 `orbital`：原来的巨镰只是"环刃换了数值"（半径大一点、转速慢一点、
## 伤害高一点），实测输出 8976 vs 环刃 9063——同一个东西两套数字，玩家凭什么两把都抽？
## 所以改成**第三种投递方式**：
##   orbital   绕着人转，持续接触      （环刃）
##   arc       对着一个方向砍一刀      （长刀 / 链锯）
##   boomerang 甩出去再飞回来，去程回程各砍一遍（巨镰）
##
## 它的手感差别是实打实的：
##   - 有"空窗期"（飞出去和飞回来的那 0.5 秒），不像环刃一直贴着输出；
##   - 但它覆盖的是**一条线**，而且去回**各打一次**，对成串的敌人比环刃狠；
##   - 扔出去的时候可以继续走位，所以它是四把近战里唯一"能边跑边打远处"的。

const SPEED_OUT := 760.0
const SPEED_BACK := 1000.0      # 回程快一点，手感更"拽回来"
const IDLE := 0                 # 待机（等冷却）
const OUT = 1
const BACK = 2

var game = null
var wid := "scythe"
var base_reach := 230.0
var base_rate := 1.1
var base_damage := 30.0
var hit_radius := 30.0

var _state := IDLE
var _cd := 0.0
var _pos := Vector2.ZERO        # 相对玩家的位置
var _dir := Vector2.RIGHT
var _spin := 0.0
var _cooldowns := {}
var _sprite: Sprite2D
# 待机时刀收在"手上"（偏右一点点），不是压在人物正中间——
# 撇开观感，这也能让玩家一眼看出"武器在手上还是飞出去了"
const HAND := Vector2(20.0, 2.0)


func setup(g, cfg: Dictionary, id: String) -> void:
	game = g
	wid = id
	base_reach = float(cfg.get("range", 230.0))
	base_rate = float(cfg.get("rate", 1.1))
	base_damage = float(cfg.get("damage", 30.0))
	hit_radius = float(cfg.get("hit_radius", 30.0))
	var sc := float(cfg.get("sprite_scale", 1.5))
	_sprite = Sprite2D.new()
	# 自己的贴图：一片月牙 + 短柄。和环刃的"对称双刃"必须一眼分得开——
	# 两把是完全不同的投递方式（绕着转 vs 甩出去飞回来），共用一张图玩家只能靠颜色猜。
	_sprite.texture = load("res://art/boomerang.png")
	_sprite.scale = Vector2.ONE * sc
	add_child(_sprite)
	_pos = Vector2.RIGHT * 0.0


func _physics_process(delta: float) -> void:
	if game == null or not game.is_playing():
		return
	var p = game.player
	var mods: Dictionary = p.weapon_mods.get(wid, {})
	var damage: float = p.weapon_damage(wid)
	var rate: float = base_rate * float(p.rate_mult) * float(mods.get("rate", 1.0))
	rate *= float(p.weapon_level_rate_mult(wid))
	if float(p.burst_timer) > 0.0:
		rate *= float(GameData.PLAYER["burst_rate_mult"])
	var reach: float = base_reach * float(p.range_mult) * float(mods.get("range", 1.0))

	for key in _cooldowns.keys():
		_cooldowns[key] = _cooldowns[key] - delta
		if _cooldowns[key] <= 0.0:
			_cooldowns.erase(key)

	_spin += 9.0 * delta
	if _sprite != null:
		_sprite.rotation = _spin

	match _state:
		IDLE:
			_cd = maxf(_cd - delta, 0.0)
			# 待机时收在手上，冷却好了就找个最近的敌人扔
			global_position = p.global_position + HAND
			if _cd <= 0.0:
				var target = _pick_target(p, reach)
				if target != null:
					var to: Vector2 = target.global_position - p.global_position
					_dir = to.normalized() if to.length() > 0.5 else Vector2.RIGHT
					_pos = HAND
					_state = OUT
					_hit_targets(p, damage)
			return
		OUT:
			_pos += _dir * SPEED_OUT * delta
			if _pos.length() >= reach:
				_pos = _dir * reach
				_state = BACK
		BACK:
			_pos = _pos.move_toward(HAND, SPEED_BACK * delta)
			if _pos.distance_to(HAND) < 6.0:
				_state = IDLE
				_cd = 1.0 / maxf(rate, 0.1)

	global_position = p.global_position + _pos
	_hit_targets(p, damage)


## 扔出去的方向：最近的敌人（够不着就往前扔）
func _pick_target(p, reach: float):
	var best = null
	var best_d := reach * 1.2
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		var d: float = p.global_position.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best


## 路上碰到的都算：去程和回程各能打一次（按敌人各自的冷却）
func _hit_targets(p, damage: float) -> void:
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		if e.global_position.distance_to(global_position) > hit_radius + float(e.radius):
			continue
		var id := e.get_instance_id()
		if _cooldowns.has(id):
			continue
		_cooldowns[id] = 0.30
		var crit: bool = randf() < float(p.crit_chance)
		var dmg: float = damage * (float(p.crit_dmg) if crit else 1.0)
		e.take_hit(dmg, false, crit, _dir)