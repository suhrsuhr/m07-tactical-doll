class_name TDOrbital
extends Area2D
## 环绕武器：「环刃」。一排刃绕着玩家转，刃环扫到的敌人按冷却掉血。
## 不是投射物，所以不走 player 的开火循环，而是在 add_weapon 时挂到玩家身上。
##
## 三个已经踩过的坑：
##
## 1. **没接上乘区**（第十六轮修）。原来伤害只乘武器词条和武器等级，漏了通用伤害加成
##    （升级/强化剂）、浮游炮、补给、暴击，频率也漏了通用 rate_mult。
##    所以它前 60 秒还行、越往后越掉队。现在走 player.weapon_damage(wid)，和别的武器同一条公式。
##
## 2. **半径曾经是"螺旋"**（第十四~二十轮）：一圈里由内到外再回来，好处是贴脸那圈也扫得到，
##    坏处是看上去"刃一会儿缩回身上、一会儿又甩出去"。第二十一轮按需求改成
##    **固定在外圈、不缩回来**。
##    代价很实在：环里（< outer - 刃半径）那一段打不到了，实测总伤害 9595 → 6232（−35%）。
##    补偿办法是把碰撞圆从 16 加到 48（环变成 120~216），回到 7619；
##    再靠"四片刃"让观感和判定对上（见 3）。
##
## 3. **一片刃 + 2.4 次/秒的冷却 = 视觉说谎**：刃只在一个点上，却在整圈上按冷却扣血。
##    现在改成**四片刃均匀分布**：一片刃每秒扫 spin/2π 圈，四片合起来是 4×spin/2π 次。
##    spin = 4.2 时约 2.67 次/秒，和 hit_cd（rate 2.4 → 0.417 秒）基本吻合——
##    也就是说"这一下确实是某片刃扫过去的"，不是凭空的。
##    （spin 只影响**观感**和这个吻合度，不改伤害：伤害由 rate 的冷却卡着。）

const BLADES := 4               # 环上均匀分布的刃数（和命中冷却对齐，见文件头 3）
const BAND := 48.0              # 刃环的半宽：命中范围是 [outer-BAND, outer+BAND]

var game = null
var wid := "orbital"
var damage := 12.0
var orbit_radius := 88.0
var spin := 3.2
var hit_cd := 0.35
var angle := 0.0
var _cooldowns := {}
var _base_rate := 2.5
var _sprites: Array = []


## 必须在 add_child 之前调用。id 是武器 id（乘区要按各自的 id 取，不然会互相串数值）。
func setup(g, cfg: Dictionary, id: String = "orbital") -> void:
	game = g
	wid = id
	damage = float(cfg.get("damage", 12.0))
	orbit_radius = float(cfg.get("orbit_radius", 88.0))
	spin = float(cfg.get("spin", 3.2))
	hit_cd = 1.0 / maxf(float(cfg.get("rate", 2.5)), 0.1)
	_base_rate = float(cfg.get("rate", 2.5))
	var sc := float(cfg.get("sprite_scale", 1.0))
	# 贴图沿"半径方向"拉长：这样它看起来是一把长刃，而不是一颗飘在远处的小光点。
	# 拉长之后可见刃身大约横跨 96 px，正好盖住 BAND（±48）那条环带 —— 看到的和打到的是同一段。
	var st := float(cfg.get("sprite_stretch", 1.0))
	# 场景里自带的那片当第 0 片，其余补出来
	var first := $Sprite as Sprite2D
	first.scale = Vector2(sc, sc * st)
	_sprites = [first]
	var tex := first.texture
	for i in BLADES - 1:
		var sp := Sprite2D.new()
		sp.texture = tex
		sp.scale = Vector2(sc, sc * st)
		add_child(sp)
		_sprites.append(sp)
	# 圆形碰撞形状要独占一份（资源是共享的，不复制会改到别的实例）
	var shape := ($Shape as CollisionShape2D)
	shape.shape = shape.shape.duplicate()


func _physics_process(delta: float) -> void:
	if game == null or not game.is_playing():
		return
	angle += spin * delta
	var p = game.player
	# 伤害/频率/半径全部按"当前构筑"现算：和投射物武器共用同一套乘区
	var mods: Dictionary = p.weapon_mods.get(wid, {})
	damage = p.weapon_damage(wid)
	var rate: float = _base_rate * float(p.rate_mult) * float(mods.get("rate", 1.0))
	rate *= float(p.weapon_level_rate_mult(wid))
	if float(p.burst_timer) > 0.0:
		rate *= float(GameData.PLAYER["burst_rate_mult"])   # 冲刺后的战术爆发也算上
	hit_cd = 1.0 / maxf(rate, 0.1)

	var outer := orbit_radius * float(mods.get("radius", 1.0))

	# 本节点留在玩家身上，刃是它的子节点 —— 这样碰撞形状只需要跟着半径变，
	# 四片刃的方位各自算，不用四个 Area2D。
	global_position = p.global_position
	rotation = 0.0
	for i in _sprites.size():
		var a: float = angle + TAU * float(i) / float(BLADES)
		var sp := _sprites[i] as Sprite2D
		sp.position = Vector2.from_angle(a) * outer
		# 贴图是"竖着的一对刃"，让它的长轴朝向半径方向（外），而不是切线方向：
		# 局部 +Y 经过旋转 θ 之后指向 (cos a, sin a)，解得 θ = a - π/2。
		sp.rotation = a - PI * 0.5
	var circle := ($Shape as CollisionShape2D).shape as CircleShape2D
	if circle != null:
		circle.radius = outer + BAND

	for key in _cooldowns.keys():
		_cooldowns[key] = _cooldowns[key] - delta
		if _cooldowns[key] <= 0.0:
			_cooldowns.erase(key)

	var inner := maxf(outer - BAND, 0.0)
	for body in get_overlapping_bodies():
		if not body.is_in_group("enemies"):
			continue
		# 环的内侧不打：刃在外圈，扫不到贴在身上那一圈
		if p.global_position.distance_to(body.global_position) < inner:
			continue
		var id := body.get_instance_id()
		if _cooldowns.has(id):
			continue
		_cooldowns[id] = hit_cd
		# 暴击也走和子弹一样的判定（飘字金色 + 顿帧），推力从玩家指向敌人
		var crit: bool = randf() < float(p.crit_chance)
		var dmg: float = damage * (float(p.crit_dmg) if crit else 1.0)
		body.take_hit(dmg, false, crit, (body.global_position - p.global_position).normalized())