class_name TDPlayer
extends CharacterBody2D
## 玩家：WASD 移动 + 空格冲刺 + 全自动索敌射击。
## 手感参数都在 GameData.PLAYER 里，改那一个字典就能调。

const BULLET := preload("res://scenes/bullet.tscn")
const ORBITAL := preload("res://scenes/orbital.tscn")
const PET := preload("res://scenes/pet.tscn")

var game = null            # TDGame，故意不标注类型以避免脚本循环引用

var max_hp := 100.0
var hp := 100.0
var move_speed := 220.0
var radius := 14.0

var weapons: Array = ["rifle"]
var cooldowns: Array = [0.0]

var damage_mult := 1.0
var rate_mult := 1.0
var move_mult := 1.0
var crit_chance := 0.0
var extra_shots := 0
var crit_dmg := 1.5
var armor_mult := 1.0
var lifesteal := 0.0
var thorns := 0.0
var pierce_bonus := 0
var range_mult := 1.0
var dash_cd_mult := 1.0
var slow_on_hit := false

# 功能扩展 ⑤：突变状态
var owned := {}        # 词条 id -> 拥有次数
var mutations := {}    # 武器 id -> 突变配置
var weapon_mods := {}  # 武器 id -> {属性: 值}（武器自身的升级）
# 武器升级（和"适配强化"是两条独立的线）：Lv.1 → Lv.5，每级 +8% 伤害、+4% 射速
var weapon_levels := {}    # 武器 id -> 升级次数（0..4，等级 = 次数 + 1）
var weapon_mod_lv := {}    # 武器 id -> {强化 id -> 次数（0..5）}

# 功能扩展 ⑥：宠物
var pet = null
var pet_bonus := 0.0   # 浮游炮给的伤害加成（由 pet 每帧写入）

# 兰花草（被动）
var orchid_owned := false
var orchid_lv := {"life": 0, "interval": 0, "cap": 0}

# 相位护盾（被动）：每 aegis_interval() 秒相位化 aegis_duration() 秒，期间免疫伤害。
# aegis_timer 是"还有多久触发"，aegis_left 是"这次无敌还剩多久"（纯倒计时，真正拦伤害的是 take_damage）。
var aegis_owned := false
var aegis_lv := {"interval": 0, "duration": 0}
var aegis_timer := 0.0
var aegis_left := 0.0

# 「通灵」词条：每张给浮游炮 +1 级（最多 2 张）。宠物等级本来只按词条数量算，
# 加这一张是为了让"通灵"成一个可以主动去搭的流派，而不是等运气。
var summon_lv := 0

# 冲刺次数（成就用：饭后闲步 = 120 秒内 0 次；软脚虾 = 一次没用就倒下）
var dash_count := 0

# 补给舱的限时增伤（见 GameData.BEACON）：timer 到 0 就自动失效
var surge_timer := 0.0

var invuln := 0.0
var dash_timer := 0.0
var dash_cd := 0.0
var burst_timer := 0.0
var hurt_flash := 0.0      # 受击闪红的剩余时间（纯视觉，不参与任何判定）
var _last_dir := Vector2.RIGHT


func _ready() -> void:
	add_to_group("player")
	max_hp = float(GameData.PLAYER["max_hp"])
	hp = max_hp
	move_speed = float(GameData.PLAYER["speed"])
	radius = float(GameData.PLAYER["radius"])
	var shape := $Shape as CollisionShape2D
	shape.shape = shape.shape.duplicate()
	var circle := shape.shape as CircleShape2D
	circle.radius = radius
	# 像素贴图：64×64 原生图，1:1 显示（任何非整数缩放都会让像素变得不方）
	var sprite := $Sprite as Sprite2D
	sprite.texture = preload("res://art/player.png")
	sprite.scale = Vector2.ONE


func _physics_process(delta: float) -> void:
	invuln = maxf(invuln - delta, 0.0)
	dash_cd = maxf(dash_cd - delta, 0.0)
	burst_timer = maxf(burst_timer - delta, 0.0)

	if game == null or not game.is_playing():
		velocity = Vector2.ZERO
		return

	var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if dir.length() > 0.1:
		_last_dir = dir.normalized()

	# 冲刺：给无敌帧 + 触发被动「战术爆发」
	if Input.is_action_just_pressed("dash") and dash_cd <= 0.0:
		dash_timer = float(GameData.PLAYER["dash_time"])
		dash_cd = float(GameData.PLAYER["dash_cd"]) * dash_cd_mult
		invuln = maxf(invuln, float(GameData.PLAYER["dash_invuln"]))
		burst_timer = float(GameData.PLAYER["burst_time"])
		dash_count += 1
		if game != null:
			game.on_player_dashed(global_position)

	if dash_timer > 0.0:
		dash_timer -= delta
		velocity = _last_dir * float(GameData.PLAYER["dash_speed"])
	else:
		velocity = dir * move_speed * move_mult

	move_and_slide()
	# 贴图比碰撞圆高一截（64px 的立绘 vs 半径 18 的圆），所以留 12px 边，免得头顶被屏幕裁掉
	global_position = Vector2(
		clampf(global_position.x, radius + 12.0, GameData.ARENA_W - radius - 12.0),
		clampf(global_position.y, radius + 12.0, GameData.ARENA_H - radius - 12.0)
	)
	# 朝左走时镜像（素材只画了朝右）
	if absf(_last_dir.x) > 0.1:
		($Sprite as Sprite2D).flip_h = _last_dir.x < 0.0

	_update_sprite_fx(delta)

	# 回血三条路：角色自带 0.3/秒（第三十四轮加回）、补给舱（主动去取）、杀戮回馈（击杀才回）。
	# 自带回血只在"真在打"的时候走秒——面板打开时冻住，不然翻图鉴就能白回血。
	if hp > 0.0 and hp < max_hp:
		hp = minf(hp + float(GameData.PLAYER["regen"]) * delta, max_hp)
	# 补给强化：只在真正能打的时候走秒（面板打开时冻住，不然会白掉）
	surge_timer = maxf(surge_timer - delta, 0.0)

	_update_aegis(delta)
	_update_weapons(delta)


## 相位护盾：只在"真在打"的时候走秒（面板打开时冻住，不然 2 秒无敌会白掉）。
## 触发时把 invuln 顶到 duration，但**额外**记 aegis_left：invuln 在 take_damage 里也被受击用，
## 两个计时器分开，界面和判定才不会打架（take_damage 两个都看）。
func _update_aegis(delta: float) -> void:
	if not aegis_owned:
		return
	aegis_left = maxf(aegis_left - delta, 0.0)
	queue_redraw()                  # 环的亮度跟着 aegis_left 走
	aegis_timer = maxf(aegis_timer - delta, 0.0)
	if aegis_timer > 0.0:
		return
	aegis_timer = aegis_interval()
	aegis_left = aegis_duration()
	invuln = maxf(invuln, aegis_left)
	Sfx.play("shield")
	if game != null:
		game.on_aegis_triggered()


func aegis_interval() -> float:
	return maxf(float(GameData.AEGIS["interval"])
		- float(GameData.AEGIS["interval_step"]) * float(aegis_lv["interval"]),
		float(GameData.AEGIS["interval_min"]))


func aegis_duration() -> float:
	return minf(float(GameData.AEGIS["duration"])
		+ float(GameData.AEGIS["duration_step"]) * float(aegis_lv["duration"]),
		float(GameData.AEGIS["duration_max"]))


## 升级：缩短间隔 / 延长时长。缩短间隔后把当前这一格也压短，不然刚升完还要等满旧的 10 秒。
## 等级在这里再夹一次上限：池子里已经过滤了满级的卡，但"防御性编程"比"相信调用方"便宜。
func upgrade_aegis(stat: String) -> void:
	var cap := int(GameData.AEGIS["max_level"])
	aegis_lv[stat] = mini(int(aegis_lv.get(stat, 0)) + 1, cap)
	if stat == "interval":
		aegis_timer = minf(aegis_timer, aegis_interval())


func _update_weapons(delta: float) -> void:
	# 兜底：cooldowns 必须和 weapons 等长，否则新增武器时会越界
	while cooldowns.size() < weapons.size():
		cooldowns.append(0.0)
	for i in weapons.size():
		cooldowns[i] = maxf(cooldowns[i] - delta, 0.0)
		var w: Dictionary = GameData.WEAPONS[weapons[i]]
		if String(w.get("type", "projectile")) == "orbital" \
				or String(w.get("type", "projectile")) == "arc" \
				or String(w.get("type", "projectile")) == "boomerang":
			continue    # 近战武器（环绕 / 挥砍 / 投掷）由挂载的节点自己处理，不走开火循环
		if cooldowns[i] > 0.0:
			continue
		var wmod: Dictionary = weapon_mods.get(weapons[i], {})
		var reach := float(w["range"]) * range_mult * float(wmod.get("range", 1.0))
		var target = _nearest_enemy(reach)
		if target == null:
			continue
		var wid := String(weapons[i])
		_fire(w, target, wid, reach)
		var rate := float(w["rate"]) * rate_mult
		rate *= float(weapon_mods.get(wid, {}).get("rate", 1.0))
		rate *= weapon_level_rate_mult(wid)          # 武器升级（和强化分开算）
		var mut: Dictionary = mutations.get(wid, {})
		if not mut.is_empty():
			rate *= float(mut.get("rate_mult", 1.0))
		if burst_timer > 0.0:
			rate *= float(GameData.PLAYER["burst_rate_mult"])
		cooldowns[i] = 1.0 / maxf(rate, 0.01)


func _nearest_enemy(max_range: float) -> Node2D:
	var best: Node2D = null
	var best_d := max_range
	var nodes: Array = get_tree().get_nodes_in_group("enemies")   # 转成无类型 Array，避免静态类型推断报错
	for e in nodes:
		if not is_instance_valid(e):
			continue
		var d: float = global_position.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best


## 单发伤害 = 武器基础伤害 × 通用伤害加成 × 宠物加成 × 武器等级 × 这把武器自己的强化 × 补给强化。
## 关键点：强化只从 weapon_mods[自己] 里取，不存在"升级了步枪、冲锋枪一起变强"。
func weapon_damage(wid: String) -> float:
	var wmod: Dictionary = weapon_mods.get(wid, {})
	var surge := 1.0 + (float(GameData.BEACON["surge_mult"]) if surge_timer > 0.0 else 0.0)
	return (float(GameData.WEAPONS[wid]["damage"]) * damage_mult * (1.0 + pet_bonus)
		* weapon_level_damage_mult(wid) * float(wmod.get("damage", 1.0)) * surge)


func _fire(w: Dictionary, target: Node2D, wid: String, reach: float) -> void:
	Sfx.play("shoot")          # 每次扣扳机一声（多弹丸不重复播）
	# target 必须有类型：否则 (target.global_position - global_position) 是 Variant，`:=` 推断不出来
	var base := (target.global_position - global_position).normalized()

	# 突变覆盖：散射弹幕 / 弹链过载 / 贯穿激光
	var mut: Dictionary = mutations.get(wid, {})
	var wmod: Dictionary = weapon_mods.get(wid, {})
	var shots := int(w["shots"]) + extra_shots + int(wmod.get("shots", 0))
	var dmg := weapon_damage(wid)
	var spread := 0.12
	var speed := float(w["speed"]) * float(wmod.get("speed", 1.0))
	var pierce := int(w["pierce"]) + pierce_bonus + int(wmod.get("pierce", 0))
	var blast := float(w.get("blast", 0.0)) + float(wmod.get("blast", 0.0))
	var homing := float(w.get("homing", 0.0)) + float(wmod.get("homing", 0.0))
	var jitter := 0.0
	if not mut.is_empty():
		shots = int(mut.get("shots", shots))
		dmg *= float(mut.get("damage_mult", 1.0))
		spread = float(mut.get("spread", spread))
		speed = float(mut.get("speed", speed))
		pierce = int(mut.get("pierce", pierce))
		jitter = float(mut.get("jitter", 0.0))

	var crit := randf() < (crit_chance + float(wmod.get("crit", 0.0)))
	if crit:
		dmg *= crit_dmg
	var tint := Color(String(w["color"]))
	if crit or pierce >= 90:
		tint = Color("ffffff")

	for s in shots:
		var offset := 0.0
		if shots > 1:
			offset = (float(s) - float(shots - 1) * 0.5) * spread
		offset += randf_range(-jitter, jitter)
		var b := BULLET.instantiate() as TDBullet
		b.setup(global_position, Vector2.from_angle(base.angle() + offset),
			dmg, speed, pierce, false, tint, slow_on_hit, blast, homing, reach)
		# 射程 = 这发子弹真的能飞多远。以前寿命写死 1.4 秒，导弹（射程 760 / 弹速 430）
		# 实际只能飞 602 px —— 卡面上的数字是假的。现在两头都管：
		#   ① 普通弹由 bullet.max_dist 在飞满射程时直接消失（不裁剪会打到索敌半径外面去）；
		#   ② 追踪弹例外：它拐弯追人，按直线距离裁会把它半路删掉，所以只留一个够长的寿命兜底。
		b.life = maxf(1.4, reach / maxf(speed, 1.0) * (1.3 if homing > 0.0 else 1.0))
		b.crit = crit          # 暴击随子弹走：命中时才知道"这一下是暴击"（飘字+顿帧用）
		get_tree().current_scene.add_child(b)


## 当前手上武器里最远的那个射程（含词条加成）。战场上的射程圈用它。
## 环刃是"绕身接触"，没有射程，跳过。
func max_range() -> float:
	var best := 0.0
	for wid in weapons:
		var w: Dictionary = GameData.WEAPONS[String(wid)]
		if String(w.get("type", "projectile")) == "orbital":
			continue
		var wmod: Dictionary = weapon_mods.get(String(wid), {})
		best = maxf(best, float(w["range"]) * range_mult * float(wmod.get("range", 1.0)))
	return best


func take_damage(amount: float) -> void:
	if invuln > 0.0 or aegis_left > 0.0 or hp <= 0.0:
		return
	hp -= amount * armor_mult
	invuln = float(GameData.PLAYER["invuln_time"])
	hurt_flash = 0.18
	Sfx.play("hurt")
	if thorns > 0.0:
		_damage_nearby(thorns)
	if game != null:
		game.on_player_hurt()
	if hp <= 0.0:
		hp = 0.0
		if game != null:
			game.on_player_died()


## 受击闪红 + 无敌期闪烁：两件事叠在同一个 modulate 上算，避免互相覆盖。
## （之前挨打只是血条数字变一下，玩家根本不知道自己被打——这一条就是补这个）
func _update_sprite_fx(delta: float) -> void:
	hurt_flash = maxf(hurt_flash - delta, 0.0)
	var m := Color.WHITE
	if hurt_flash > 0.0:
		m = Color(1.9, 0.5, 0.5, 1.0)
	if invuln > 0.0:
		m.a = 0.45 if int(invuln * 22.0) % 2 == 0 else 1.0
	($Sprite as Sprite2D).modulate = m


## 地面接触影与身份弧：贴图仍然是那张角色，但脚下有"站在地面上"的重量。
## 环是断开的两段短弧，不做完整选中圈——完整圆在尸潮里会和技能范围混在一起。
func _ground_ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 32:
		var a := TAU * float(i) / 32.0
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, col)


## 相位护盾的视觉：身周一圈青色细环，越接近结束越淡。
## 画在 _draw 里（在 Sprite 下面一层），不额外加节点；半径比贴图（可见半宽 42）大一点，
## 所以是"绕在人物外面的一圈"，不会糊在身上。
func _draw() -> void:
	_ground_ellipse(Vector2(0, 32), 29.0, 10.0, Color(0.0, 0.0, 0.0, 0.24))
	_ground_ellipse(Vector2(0, 32), 21.0, 7.0, Color(0.0, 0.0, 0.0, 0.22))
	for seg in [[0.12, 1.18], [3.26, 4.32]]:
		var pts := PackedVector2Array()
		for i in 18:
			var a: float = lerpf(float(seg[0]), float(seg[1]), float(i) / 17.0)
			pts.append(Vector2(cos(a) * 36.0, 31.0 + sin(a) * 13.0))
		draw_polyline(pts, Color(0.47, 0.86, 0.91, 0.58), 1.5, true)
	if aegis_left <= 0.0:
		return
	var k := clampf(aegis_left / maxf(aegis_duration(), 0.01), 0.0, 1.0)
	var a := 0.25 + 0.65 * k
	draw_arc(Vector2.ZERO, 46.0, 0.0, TAU, 40, Color(0.45, 0.95, 1.0, a), 2.5, true)
	# 环内侧再补一层很淡的填充，深色地面上才看得出"罩着一层"
	draw_circle(Vector2.ZERO, 46.0, Color(0.35, 0.85, 1.0, 0.06 * k))


## 冲刺的总冷却（等级/词条会改倍率，HUD 的进度条要按"当前"这条算）
func dash_cooldown_total() -> float:
	return float(GameData.PLAYER["dash_cd"]) * dash_cd_mult


## 反击装甲：受伤时对周围敌人造成伤害
func _damage_nearby(amount: float) -> void:
	var nodes: Array = get_tree().get_nodes_in_group("enemies")
	for e in nodes:
		if not is_instance_valid(e):
			continue
		if global_position.distance_to(e.global_position) <= 130.0:
			e.take_hit(amount)


func heal(value: float) -> void:
	hp = minf(hp + value, max_hp)


## 拿到过多少个词条（宠物用它算等级）
func upgrade_count() -> int:
	var n := 0
	for k in owned.keys():
		n += int(owned[k])
	return n


## 开局三选一之后调用，生成对应类型的浮游炮
func give_pet(kind: String) -> void:
	if pet != null and is_instance_valid(pet):
		pet.queue_free()
	pet = PET.instantiate() as TDPet
	pet.setup(game, self, kind)
	add_child(pet)


## 局内升级实际生效的地方。id 与 GameData.UPGRADES 里的 id 对应。
func apply_upgrade(id: String) -> void:
	owned[id] = int(owned.get(id, 0)) + 1
	match id:
		"damage":
			damage_mult += 0.15
		"rate":
			rate_mult += 0.12
		"crit":
			crit_chance = minf(crit_chance + 0.08, 0.8)
		"hp":
			max_hp += 20.0
			hp = minf(hp + 20.0, max_hp)
		"speed":
			move_mult += 0.10
		"multishot":
			extra_shots = mini(extra_shots + 1, 3)
		"crit_dmg":
			crit_dmg += 0.25
		"dash_cd":
			dash_cd_mult = maxf(dash_cd_mult - 0.16, 0.4)   # 2.5s × 0.16 ≈ 0.4s
		"lifesteal":
			lifesteal += 1.0
		"range":
			range_mult += 0.15
		"pierce":
			pierce_bonus += 1
		"thorns":
			thorns += 15.0
		"slow":
			slow_on_hit = true
		"summon":
			summon_lv = mini(summon_lv + 1, 2)      # 「通灵」：浮游炮 +1 级，最多 2 张
	_refresh_mutations()


## 浮游炮的"资历"：词条数 + 每张通灵算 3 个（正好一级）
func pet_level_score() -> int:
	return upgrade_count() + 3 * summon_lv


## 检查"武器 + 词条"组合是否满足突变条件
func _refresh_mutations() -> void:
	for wid in weapons:
		var m: Dictionary = GameData.MUTATIONS.get(String(wid), {})
		if m.is_empty():
			continue
		if int(owned.get(String(m["requires"]), 0)) > 0:
			mutations[wid] = m


## 武器强化（和"升级"分开）：强化自己最多 5 级，**升满时追加一条 bonus（数值或机制）**。
func add_weapon_mod(wid: String, mod: Dictionary) -> void:
	var mod_id := String(mod["id"])
	if mod_level(wid, mod_id) >= int(GameData.MAX_WEAPON_LEVEL):
		return
	_apply_weapon_stat(wid, String(mod["stat"]), float(mod["delta"]))
	var lv: Dictionary = weapon_mod_lv.get(wid, {})
	var new_lv := int(lv.get(mod_id, 0)) + 1
	lv[mod_id] = new_lv
	weapon_mod_lv[wid] = lv
	# 满级追加：走同一条 stat 通道再加一次
	if new_lv >= int(GameData.MAX_WEAPON_LEVEL) and mod.has("bonus"):
		var b: Dictionary = mod["bonus"]
		_apply_weapon_stat(wid, String(b["stat"]), float(b["delta"]))


## 武器升级（独立于强化）：每级 +8% 伤害、+4% 射速
func add_weapon_level(wid: String) -> void:
	if weapon_level(wid) >= int(GameData.MAX_WEAPON_LEVEL):
		return
	weapon_levels[wid] = int(weapon_levels.get(wid, 0)) + 1


func _apply_weapon_stat(wid: String, stat: String, delta: float) -> void:
	var cur: Dictionary = weapon_mods.get(wid, {})
	if stat == "damage" or stat == "rate" or stat == "speed" or stat == "range" or stat == "radius":
		cur[stat] = float(cur.get(stat, 1.0)) * (1.0 + delta)
	else:
		cur[stat] = float(cur.get(stat, 0.0)) + delta
	weapon_mods[wid] = cur


## 武器等级：拿到就是 Lv.1，每升一级 +1，最高 5 级
func weapon_level(wid: String) -> int:
	var lv := 1 + int(weapon_levels.get(wid, 0))
	return mini(lv, int(GameData.MAX_WEAPON_LEVEL))


## 成就「这把枪我认了」：手上最高的武器等级（只在成就是否满足时用）
func max_weapon_level() -> int:
	var best := 0
	for w in weapons:
		best = maxi(best, weapon_level(String(w)))
	return best


## 成就「一辈子只干一件事」：升级次数最多的一条适配强化（满级 = MAX_WEAPON_LEVEL 次）
func max_mod_level() -> int:
	var best := 0
	for wid in weapon_mod_lv.keys():
		var lv: Dictionary = weapon_mod_lv[wid]
		for mod_id in lv.keys():
			best = maxi(best, int(lv[mod_id]))
	return best


## 等级带来的伤害/射速加成（和强化分开算）
func weapon_level_damage_mult(wid: String) -> float:
	return 1.0 + float(GameData.WEAPON_LEVEL_STEP["damage"]) * float(weapon_level(wid) - 1)


func weapon_level_rate_mult(wid: String) -> float:
	return 1.0 + float(GameData.WEAPON_LEVEL_STEP["rate"]) * float(weapon_level(wid) - 1)


## 这个强化已经拿过几次（0..MAX_WEAPON_LEVEL）
func mod_level(wid: String, mod_id: String) -> int:
	var lv: Dictionary = weapon_mod_lv.get(wid, {})
	return int(lv.get(mod_id, 0))


## 近战武器不是投射物：挂一个自己跑的节点到玩家身上（环绕 / 挥砍两种行为）。
## 抽成一个函数是因为"开局选的主武器"和"局内捡到的第二把"都要走同一段，
## 之前是复制粘贴的两份，加第三种类型时一定会漏改一处。
func _attach_melee(wid: String) -> bool:
	var w: Dictionary = GameData.WEAPONS[wid]
	match String(w.get("type", "")):
		"orbital":
			var orb := ORBITAL.instantiate() as TDOrbital
			orb.setup(game, w, wid)
			add_child(orb)
			return true
		"arc":
			var a := TDArcBlade.new()
			a.setup(game, w, wid)
			add_child(a)
			return true
		"boomerang":
			var b := TDBoomerang.new()
			b.setup(game, w, wid)
			add_child(b)
			return true
	return false


## 开局选的主武器：替换掉默认的步枪（这是"第一个槽"，不占 MAX_WEAPONS 之外的额外名额）
func set_starting_weapon(id: String) -> void:
	if not GameData.WEAPONS.has(id):
		return
	weapons = [id]
	cooldowns = [0.0]
	_attach_melee(id)
	_refresh_mutations()


## 补给强化：只延长计时、不叠加数值（拿两次不会变成 +50%）
func add_surge(seconds: float) -> void:
	surge_timer = maxf(surge_timer, seconds)


func add_weapon(id: String) -> void:
	if weapons.size() >= GameData.MAX_WEAPONS:
		return
	weapons.append(id)
	cooldowns.append(0.0)
	_attach_melee(id)
	_refresh_mutations()


# ---------------- 兰花草（被动） ----------------

## 花期（秒）：基础 5 秒，每级 +1.5
func orchid_life() -> float:
	return float(GameData.ORCHID["life"]) + float(GameData.ORCHID["life_step"]) * int(orchid_lv["life"])


## 播种间隔（秒）：基础 10 秒，每级 -1.5，最低 4 秒
func orchid_interval() -> float:
	var base := float(GameData.ORCHID["interval"])
	var step := float(GameData.ORCHID["interval_step"])
	return maxf(base - step * int(orchid_lv["interval"]), float(GameData.ORCHID["interval_min"]))


## 场上上限：基础 3，每级 +1，最多 6
func orchid_cap() -> int:
	return mini(int(GameData.ORCHID["cap"]) + int(GameData.ORCHID["cap_step"]) * int(orchid_lv["cap"]),
		int(GameData.ORCHID["cap_max"]))


## 每次脉冲的伤害：吃通用伤害倍率和浮游炮加成，所以后面抽到伤害卡它也一起变强
func orchid_damage() -> float:
	return float(GameData.ORCHID["damage"]) * damage_mult * (1.0 + pet_bonus)


func upgrade_orchid(stat: String) -> void:
	var lv := int(orchid_lv.get(stat, 0))
	if lv >= int(GameData.ORCHID["max_level"]):
		return
	orchid_lv[stat] = lv + 1


## 祝福 / 诅咒用的通用加成（stat 见 GameData.BLESSINGS / CURSES）
func apply_stat(stat: String, delta: float) -> void:
	match stat:
		"damage":
			damage_mult += delta
		"rate":
			rate_mult += delta
		"move":
			move_mult = maxf(move_mult + delta, 0.6)
		"max_hp":
			max_hp = maxf(max_hp + delta, 20.0)
			hp = minf(hp + maxf(delta, 0.0), max_hp)
			hp = minf(hp, max_hp)
		"armor":
			armor_mult += delta
		"crit":
			crit_chance = minf(crit_chance + delta, 0.9)
		"range":
			range_mult = maxf(range_mult + delta, 0.5)