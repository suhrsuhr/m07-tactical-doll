class_name TDEnemy
extends CharacterBody2D
## 敌人：追击玩家 + 五种攻击行为（功能扩展 ②），参数在 GameData.ATTACKS 里。
##   游猎 runner：冲一段刺（每 3.5 秒，距离够了才冲）
##   蜂群 swarm ：被击杀时自爆（范围伤害），贴身清理会被炸到
##   壁垒 brute ：每 3 秒打一发扇形弹幕；被击杀时裂成 2 只蜂群
##   精英 elite ：每 2.5 秒一发更宽的扇形弹幕
##   狙手 turret：停在 430px 外，蓄力 1.2 秒画红线，到点打一发高伤慢弹；不追脸
## 不做寻路、不做物理碰撞（mask = 0），保证大量同屏时也不卡。

const BULLET := preload("res://scenes/bullet.tscn")

## 每种敌人的矢量贴图
const TEXTURES := {
	"runner": preload("res://art/enemy_runner.png"),
	"swarm": preload("res://art/enemy_swarm.png"),
	"brute": preload("res://art/enemy_brute.png"),
	"elite": preload("res://art/enemy_elite.png"),
	"turret": preload("res://art/enemy_turret.png"),
	"splitter": preload("res://art/enemy_splitter.png"),
	"lobber": preload("res://art/enemy_lobber.png"),
	"bomber": preload("res://art/enemy_bomber.png"),
	"mortar": preload("res://art/enemy_mortar.png"),
	"beam": preload("res://art/enemy_beam.png"),
}

var game = null            # TDGame，故意不标注类型以避免脚本循环引用
var kind := "runner"
var hp := 10.0
var max_hp := 10.0
var move_speed := 90.0
var contact_damage := 8.0
var xp_value := 1
var radius := 12.0
var hit_flash := 0.0
var damage_scale := 1.0     # 难度系数：接触伤害和弹幕伤害都乘它

# 打击感（功能扩展：顿帧 / 飘字 / 击退）
var knock := Vector2.ZERO   # 击退速度，每帧衰减到 0（不写进 velocity：AI 每帧都会重算方向）
var _dmg_acc := 0.0         # 待显示的伤害累计
var _dmg_t := 0.0           # 合并窗口剩余时间（0.12 秒内的多次命中显示成一个数）
var _dmg_crit := false      # 这一批里有没有暴击（有一个就按暴击样式显示）

const KNOCK_BASE := 380.0       # 击退初速（px/s）—— 只给"重击/暴击"，普通点射不推
const KNOCK_DECAY := 1500.0     # 击退衰减（px/s²）：小杂兵被推 ~15 px，壁垒 ~9 px，精英 ~5 px
const KNOCK_CAP := 420.0
const DMG_MERGE := 0.12         # 合并窗口（秒）

# 攻击状态
var attack_cd := 0.0
var charging := false
var charge_timer := 0.0
var charge_dir := Vector2.ZERO
var fuse := -1.0
var slow_timer := 0.0
# 狙手专用：aiming 时站定不动，aim_dir 在蓄力开始那一帧就定死（玩家看红线躲）
var aiming := false
var aim_timer := 0.0
var aim_dir := Vector2.ZERO
# 光棱专用：蓄力 beam 秒（画细线，方向锁死）→ 瞬间打穿一条宽度 width 的直线
var beam_charge := 0.0
var beam_dir := Vector2.ZERO
var beam_flash := 0.0
var _visual_clock := 0.0
var _visual_phase := 0.0


## 必须在 add_child 之前调用（_ready 里会读这些值）。
func setup(k: String, g, hp_scale: float, dmg_scale: float = 1.0) -> void:
	kind = k
	game = g
	damage_scale = dmg_scale
	var d: Dictionary = GameData.ENEMIES[k]
	max_hp = float(d["hp"]) * hp_scale
	hp = max_hp
	move_speed = float(d["speed"])
	contact_damage = float(d["damage"]) * dmg_scale
	xp_value = int(d["xp"])
	radius = float(d["radius"])


func _ready() -> void:
	add_to_group("enemies")
	var sprite := $Sprite as Sprite2D
	sprite.texture = TEXTURES[kind]
	# 按碰撞半径反推缩放：贴图多大，就长多大
	var tex_h := float(sprite.texture.get_height())
	sprite.scale = Vector2.ONE * ((radius * 2.3) / tex_h)
	var shape := $Shape as CollisionShape2D
	shape.shape = shape.shape.duplicate()   # 必须复制：否则所有实例共用同一个形状资源
	var circle := shape.shape as CircleShape2D
	circle.radius = radius
	var cfg: Dictionary = attack_config()
	attack_cd = float(cfg.get("cd", 2.0)) * randf_range(0.5, 1.0)   # 错开，避免整屏同时开火
	_visual_phase = fposmod(global_position.x * 0.017 + global_position.y * 0.013, TAU)
	queue_redraw()


func attack_config() -> Dictionary:
	return GameData.ATTACKS.get(kind, {})


func _physics_process(delta: float) -> void:
	if game == null or not game.is_playing():
		velocity = Vector2.ZERO
		return

	_visual_clock += delta
	var target = game.player
	var to_target: Vector2 = target.global_position - global_position
	var dist := to_target.length()
	slow_timer = maxf(slow_timer - delta, 0.0)
	# 飘字的合并窗口到期：把攒下来的伤害一次性打出去（不在这里结算的话，
	# 一个只挨了两下的敌人会永远不显示第二个数字——没人再来触发它了）
	if _dmg_t > 0.0:
		_dmg_t = maxf(_dmg_t - delta, 0.0)
		if _dmg_t <= 0.0:
			_flush_damage()
	var cfg := attack_config()
	var atype := String(cfg.get("type", ""))

	# ---- 自爆中的蜂群：停下、闪红、倒计时 ----
	if fuse >= 0.0:
		fuse -= delta
		velocity = Vector2.ZERO
		var blink := int(fuse * 30.0) % 2 == 0
		($Sprite as Sprite2D).modulate = Color(2.5, 0.6, 0.6) if blink else Color.WHITE
		if fuse <= 0.0:
			_explode(cfg, target)
			return
		move_and_slide()
		_update_flash(delta)
		return

	# ---- 移动 ----
	if aiming:
		velocity = Vector2.ZERO      # 蓄力时站定：和红线一起构成"这一发可以躲"的信号
	elif beam_charge > 0.0:
		velocity = Vector2.ZERO      # 光棱蓄力也站定：0.9 秒不动，玩家才敢贴着线走位
	elif charging:
		charge_timer -= delta
		velocity = charge_dir * float(cfg.get("speed", 400.0))
		if charge_timer <= 0.0:
			charging = false
	elif atype == "snipe" or cfg.has("keep"):
		# "keep" 是通用的：狙手靠它站 430 px 外，投手靠它站 340 px 外。
		# 判断顺序放在 charge 之后——会冲的敌人就算配了 keep 也照冲。
		velocity = _snipe_move(to_target, dist, cfg)
	else:
		var spd := move_speed
		if slow_timer > 0.0:
			spd *= 0.75
		velocity = to_target / maxf(dist, 1.0) * spd

	# 击退：加在 move_and_slide 之前，所以这一帧的位置是"走位 + 被推开"的合成。
	# 不直接改 global_position 是为了让它照样被上面的地图 clamp 管住。
	velocity += knock
	knock = knock.move_toward(Vector2.ZERO, KNOCK_DECAY * delta)

	move_and_slide()
	var sprite := $Sprite as Sprite2D
	sprite.flip_h = to_target.x < 0.0
	# 悬浮单位只有 1 px 的上下浮动：够分出贴图与地面，又不会让碰撞位置看起来漂移。
	var bob := 0.0 if kind == "turret" or kind == "brute" else 1.1
	sprite.position.y = sin(_visual_clock * 3.2 + _visual_phase) * bob
	if kind == "elite":
		queue_redraw()
	global_position = Vector2(
		clampf(global_position.x, radius, GameData.ARENA_W - radius),
		clampf(global_position.y, radius, GameData.ARENA_H - radius)
	)

	# ---- 接触伤害（自爆型在点火后不再靠贴身掉血）----
	if dist < radius + float(target.radius) and float(target.invuln) <= 0.0:
		target.take_damage(contact_damage)

	# ---- 主动攻击 ----
	if atype == "charge":
		attack_cd -= delta
		if not charging and attack_cd <= 0.0 and dist < float(cfg.get("range", 320.0)):
			charging = true
			charge_timer = float(cfg.get("time", 0.35))
			charge_dir = to_target.normalized()
			attack_cd = float(cfg.get("cd", 3.5))
	elif atype == "fan":
		attack_cd -= delta
		if attack_cd <= 0.0:
			attack_cd = float(cfg.get("cd", 3.0))
			_fan_shoot(to_target, cfg)
	elif atype == "snipe":
		_snipe_tick(delta, dist, to_target, cfg)
	elif atype == "beam":
		_beam_tick(delta, dist, to_target, cfg)
	elif atype == "mortar":
		attack_cd -= delta
		if attack_cd <= 0.0 and dist <= float(cfg.get("range", 520.0)):
			attack_cd = float(cfg.get("cd", 3.4))
			_mortar_fire(cfg)

	_update_flash(delta)


## 狙手走位：太远就靠近、太近就后撤、在射程带里站住。
## 它不会像游猎那样往脸上扑——所以"绕圈"对它无效，你只能过去打掉它。
func _snipe_move(to_target: Vector2, dist: float, cfg: Dictionary) -> Vector2:
	var keep := float(cfg.get("keep", 430.0))
	var band := float(cfg.get("band", 70.0))
	var spd := move_speed * (0.75 if slow_timer > 0.0 else 1.0)
	if dist > keep + band:
		return to_target / maxf(dist, 1.0) * spd
	if dist < keep - band:
		return -to_target / maxf(dist, 1.0) * spd * 0.9
	return Vector2.ZERO


## 狙手：cd 到了 → 蓄力（方向锁定）→ 到点开火。
func _snipe_tick(delta: float, dist: float, to_target: Vector2, cfg: Dictionary) -> void:
	if aiming:
		aim_timer -= delta
		queue_redraw()
		if aim_timer <= 0.0:
			aiming = false
			_snipe_fire(cfg)
			attack_cd = float(cfg.get("cd", 2.8))
			queue_redraw()
		return
	attack_cd -= delta
	if attack_cd <= 0.0 and dist <= float(cfg.get("range", 620.0)):
		aiming = true
		aim_timer = float(cfg.get("charge", 1.2))
		aim_dir = to_target.normalized()
		queue_redraw()


func _snipe_fire(cfg: Dictionary) -> void:
	var b := BULLET.instantiate() as TDBullet
	b.setup(global_position, aim_dir, float(cfg.get("bullet_damage", 16.0)) * damage_scale,
		float(cfg.get("bullet_speed", 540.0)), 0, true, Color("ff9a6a"))
	# 比扇形弹幕的子弹画长一些：让玩家一眼看出这是"一发狙击弹"，不是散弹
	var v := b.get_node("Visual") as Sprite2D
	v.scale = Vector2(1.7, 0.8)
	get_tree().current_scene.add_child(b)
	FX.blast(get_tree().current_scene, global_position, 20.0, Color(1.0, 0.55, 0.3, 0.7))


## 光棱：蓄力 0.9 秒（方向锁死）→ 瞬间打穿一条直线。
## 和狙手的区别：狙手打出去的是"一颗慢弹"，光棱打的是"整条线"——只要不在线上就没事。
func _beam_tick(delta: float, dist: float, to_target: Vector2, cfg: Dictionary) -> void:
	if beam_flash > 0.0:
		beam_flash -= delta
		queue_redraw()
	if beam_charge > 0.0:
		beam_charge -= delta
		queue_redraw()
		if beam_charge <= 0.0:
			_beam_fire(cfg)
			attack_cd = float(cfg.get("cd", 3.2))
		return
	attack_cd -= delta
	if attack_cd <= 0.0 and dist <= float(cfg.get("range", 560.0)):
		beam_charge = float(cfg.get("charge", 0.9))
		beam_dir = to_target.normalized()
		Sfx.play("radio", -14.0)          # 充能提示：给玩家一个"要开火了"的听觉信号
		queue_redraw()


func _beam_fire(cfg: Dictionary) -> void:
	beam_flash = 0.14
	var reach := float(cfg.get("range", 560.0))
	var half_w := float(cfg.get("width", 30.0)) * 0.5
	var target = game.player
	if target != null:
		var to_p: Vector2 = target.global_position - global_position
		var along := clampf(to_p.dot(beam_dir), 0.0, reach)
		var perp := (to_p - beam_dir * along).length()
		if perp <= half_w + float(target.radius):
			target.take_damage(float(cfg.get("beam_damage", 16.0)) * damage_scale)
		elif along > 0.0 and to_p.length() <= reach \
				and perp <= half_w + float(target.radius) + 46.0:
			# 擦线：光束没扫到你，但差一点点。成就会数这个，用来奖励"横跨一步"而不是"跑远"。
			if game != null:
				game.on_graze()
		FX.blast(get_tree().current_scene, global_position + beam_dir * reach,
			22.0, Color(0.6, 0.95, 1.0, 0.7))
	Sfx.play("shoot", -2.0)
	queue_redraw()


## 炮手：把炮弹吊到玩家**此刻**站的位置。落点先画 0.75 秒的圈，走开就没事。
func _mortar_fire(cfg: Dictionary) -> void:
	var target = game.player
	if target == null:
		return
	var shell := TDMortarShell.new()
	shell.setup(game, target.global_position, float(cfg.get("delay", 0.75)),
		float(cfg.get("radius", 72.0)), float(cfg.get("blast_damage", 14.0)) * damage_scale)
	get_tree().current_scene.add_child(shell)
	queue_redraw()


## 蓄力瞄准线：从自己指向锁定方向，越接近开火越亮、越粗。
## 画在敌人自身的 CanvasItem 上（贴图是子节点，会盖住线头），不额外建节点。
func _draw() -> void:
	# 接触影：贴图下面是地面，阴影把"角色"和"地板上的碎片"分开。
	# 只做两层椭圆，不开灯、不用粒子节点；几十只同屏时也只是一次 draw call 里的图元。
	var sy := radius * 0.52
	for j in 2:
		var pts := PackedVector2Array()
		var rx := radius * (0.88 - float(j) * 0.20)
		var ry := radius * (0.28 - float(j) * 0.06)
		for i in 20:
			var a := TAU * float(i) / 20.0
			pts.append(Vector2(cos(a) * rx, sy + sin(a) * ry))
		draw_colored_polygon(pts, Color(0.0, 0.0, 0.0, 0.22))
	if kind == "elite":
		# 精英独有四段括号：不画完整光圈，避免遮住身边的弹幕和杂兵。
		var rr := radius * 1.20
		var rot := _visual_clock * 0.22
		for i in 4:
			var a := rot + float(i) * PI * 0.5
			draw_arc(Vector2.ZERO, rr, a, a + 0.48, 12,
				Color(1.0, 0.48, 0.56, 0.48), 2.0, true)
	if hit_flash > 0.0:
		# 受击瞬间的四枚短火花。和闪白同寿命，不需要额外定时器。
		for i in 4:
			var d := Vector2.from_angle(float(i) * PI * 0.5 + 0.4)
			draw_line(d * radius * 0.82, d * radius * 1.16,
				Color(1.0, 0.90, 0.66, 0.80), 2.0, true)
	if aiming:
		var cfg := attack_config()
		var charge := maxf(float(cfg.get("charge", 1.2)), 0.01)
		var t := 1.0 - clampf(aim_timer / charge, 0.0, 1.0)
		var a := 0.22 + 0.55 * t
		var end := aim_dir * float(cfg.get("range", 620.0))
		draw_line(Vector2.ZERO, end, Color(1.0, 0.30, 0.26, a * 0.45), 7.0)
		draw_line(Vector2.ZERO, end, Color(1.0, 0.46, 0.36, a), 2.0)
		draw_circle(end, 4.0 + 4.0 * t, Color(1.0, 0.40, 0.30, a * 0.55))
	if beam_charge > 0.0:
		# 蓄力：一条细红线，长度就是射程；越接近开火越亮
		var cfg2 := attack_config()
		var charge2 := maxf(float(cfg2.get("charge", 0.9)), 0.01)
		var k := 1.0 - clampf(beam_charge / charge2, 0.0, 1.0)
		var end2 := beam_dir * float(cfg2.get("range", 560.0))
		draw_line(Vector2.ZERO, end2, Color(1.0, 0.35, 0.30, 0.18 + 0.35 * k), 1.5)
	if beam_flash > 0.0:
		# 开火：一整条粗白线 + 外圈青光，闪 0.14 秒
		var cfg3 := attack_config()
		var end3 := beam_dir * float(cfg3.get("range", 560.0))
		var w3 := float(cfg3.get("width", 30.0))
		draw_line(Vector2.ZERO, end3, Color(0.45, 0.95, 1.0, 0.35), w3)
		draw_line(Vector2.ZERO, end3, Color(0.90, 1.0, 1.0, 0.95), maxf(w3 * 0.3, 3.0))


func _update_flash(delta: float) -> void:
	if hit_flash > 0.0:
		hit_flash -= delta
		queue_redraw()
		if hit_flash <= 0.0:
			($Sprite as Sprite2D).modulate = Color.WHITE
		return
	var sprite := $Sprite as Sprite2D
	# 狙手蓄力时贴图渐渐发红，和地面红线同一个进度
	if kind == "turret" and aiming:
		var cfg := attack_config()
		var charge := maxf(float(cfg.get("charge", 1.2)), 0.01)
		var t := 1.0 - clampf(aim_timer / charge, 0.0, 1.0)
		sprite.modulate = Color(1.0 + 0.7 * t, 1.0 - 0.42 * t, 1.0 - 0.42 * t)
	elif sprite.modulate != Color.WHITE:
		sprite.modulate = Color.WHITE


func _fan_shoot(to_target: Vector2, cfg: Dictionary) -> void:
	var base_angle := to_target.angle()
	var shots := int(cfg.get("shots", 3))
	var spread := float(cfg.get("spread", 0.5))
	for i in shots:
		var t := 0.0 if shots <= 1 else (float(i) / float(shots - 1) - 0.5) * 2.0
		var ang := base_angle + t * spread
		var b := BULLET.instantiate() as TDBullet
		b.setup(global_position, Vector2.from_angle(ang),
			float(cfg.get("bullet_damage", 8.0)) * damage_scale, float(cfg.get("bullet_speed", 260.0)),
			0, true, Color("ff8a99"))
		get_tree().current_scene.add_child(b)


func _explode(cfg: Dictionary, target) -> void:
	var blast := float(cfg.get("radius", 62.0))
	var dmg := contact_damage * float(cfg.get("damage_mult", 1.6))
	if target != null and global_position.distance_to(target.global_position) <= blast + float(target.radius):
		target.take_damage(dmg)
	_fx_blast(blast)
	if game != null:
		game.on_enemy_killed(self)
	queue_free()


## 爆炸特效：8 片小碎片向外迸射并淡出（零素材）。
## 第一版用一个放大淡出的方块，截图上看起来像"地形障碍物"，所以换成碎片。
func _fx_blast(blast: float) -> void:
	var root := Node2D.new()
	root.position = position
	get_tree().current_scene.add_child(root)
	for i in 8:
		var ang := TAU * float(i) / 8.0
		var shard := ColorRect.new()
		shard.color = Color(1.0, 0.58, 0.28, 0.95)
		shard.size = Vector2(8, 8)
		shard.position = -shard.size * 0.5
		root.add_child(shard)
		var dest := Vector2.from_angle(ang) * blast - shard.size * 0.5
		var tw := shard.create_tween()
		tw.tween_property(shard, "position", dest, 0.24)
		tw.parallel().tween_property(shard, "color:a", 0.0, 0.24)
	if is_inside_tree():
		get_tree().create_timer(0.4).timeout.connect(root.queue_free)


## dmg：伤害；apply_slow：冰缓；crit：暴击（决定飘字样式与顿帧）；
## imp：命中方向的单位向量（只用于"重击/暴击"的击退）。
func take_hit(dmg: float, apply_slow: bool = false, crit: bool = false,
		imp: Vector2 = Vector2.ZERO) -> void:
	if hp <= 0.0:
		return          # 已经死了：同一帧里被第二发打中时不能再结算一次（会重复计击杀）
	hp -= dmg
	if apply_slow:
		slow_timer = 1.0
	hit_flash = 0.06
	($Sprite as Sprite2D).modulate = Color(3.0, 3.0, 3.0)   # 受击闪白
	_apply_damage_feedback(dmg, crit)
	# 击退：只给"重击"（≥18 伤害，比如 DMR/榴弹）和暴击。
	# 不加这个限制的话，SMG 每秒 20 下会把所有杂兵顶在原地 —— 那是暗改平衡，不是打击感。
	if imp != Vector2.ZERO and (crit or dmg >= 18.0):
		var mass := 1.0 + radius / 12.0            # 越大越推不动：壁垒约等于不动的
		knock = (knock + imp.normalized() * (KNOCK_BASE / mass)).limit_length(KNOCK_CAP)
	if crit and game != null:
		game.hit_stop(game.HITSTOP_CRIT)           # 暴击停半拍：这一下"重"
	if hp <= 0.0:
		_flush_damage()                            # 致命一击的数字不能随着节点一起消失
		_die()


## 飘字：把这次伤害累加进去。第一下立刻出数（否则要等窗口到期才冒字，手感是"延迟的"），
## 之后 0.12 秒内的命中并进同一个数 —— 三连击显示"48"比显示三个"16"清楚得多。
func _apply_damage_feedback(dmg: float, crit: bool) -> void:
	_dmg_acc += dmg
	_dmg_crit = _dmg_crit or crit
	if _dmg_t <= 0.0:
		_flush_damage()
		_dmg_t = DMG_MERGE


func _flush_damage() -> void:
	if _dmg_acc <= 0.0:
		return
	var shown := _dmg_acc
	var crit := _dmg_crit
	_dmg_acc = 0.0
	_dmg_crit = false
	if game != null:
		game.show_damage(global_position + Vector2(0.0, -radius * 0.8), shown, crit)


func _die() -> void:
	Sfx.play("die")
	var cfg := attack_config()
	# 死亡自爆：蜂群 / 爆裂体被打死时炸开，贴身清理会被波及
	if String(cfg.get("type", "")) == "deathblast" or bool(cfg.get("blast_on_death", false)):
		_explode(cfg, game.player)
		return
	# 死亡分裂：壁垒碎成两只蜂群
	if cfg.has("split_into") and game != null:
		var child := String(cfg["split_into"])
		var count := int(cfg.get("split_count", 2))
		for i in count:
			var ang := TAU * float(i) / float(max(count, 1))
			var off := Vector2.from_angle(ang) * 20.0
			game.call_deferred("spawn_enemy_at", child, global_position + off)
	if game != null:
		game.on_enemy_killed(self)
	queue_free()