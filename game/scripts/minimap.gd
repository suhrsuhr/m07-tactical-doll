class_name TDMinimap
extends Control
## 左下角小地图。地图有 4 屏大，没有它就是瞎跑。
## 只画点、线、框——它的任务不是好看，是回答三个问题：敌人在哪、我在哪、视野覆盖了哪一块。
## 10Hz 重画就够（人眼在这块大小上分辨不出更高帧率），也不影响战斗帧率。

const ARENA := preload("res://scripts/arena.gd")
const REDRAW_INTERVAL := 0.1

var game = null
var _acc := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE      # 不要拦住鼠标点击


func _process(delta: float) -> void:
	if not visible:
		return
	_acc += delta
	if _acc >= REDRAW_INTERVAL:
		_acc = 0.0
		queue_redraw()


func _draw() -> void:
	var s := Vector2(size.x / GameData.ARENA_W, size.y / GameData.ARENA_H)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.024, 0.031, 0.043, 0.86))

	# 地形骨架：擦地沟（细线）+ 主残骸（粗线，才是这个地图的主角）
	draw_line(ARENA.TRENCH_A * s, ARENA.TRENCH_B * s, Color(0.16, 0.18, 0.24, 0.9), 1.5)
	var axis := Vector2(cos(ARENA.WRECK_ROT), sin(ARENA.WRECK_ROT))
	draw_line((ARENA.WRECK_C + axis * -520.0) * s, (ARENA.WRECK_C + axis * 772.0) * s,
		Color(0.30, 0.36, 0.47, 1.0), 4.0)
	# 地标：逃生舱（青）、补给箱（灰）、通讯塔（线）
	draw_rect(Rect2(ARENA.POD_C * s - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), Color(0.42, 0.85, 1.0, 0.8))
	draw_rect(Rect2(ARENA.CRATE_C * s - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), Color(0.55, 0.58, 0.66, 0.8))
	draw_line(ARENA.MAST_A * s, ARENA.MAST_B * s, Color(0.35, 0.38, 0.45, 0.8), 1.5)

	if game != null and game.player != null:
		# 敌人：普通红、蜂群橙、壁垒紫、狙手亮橙、精英亮紫（和游戏里的配色对得上）
		for e in get_tree().get_nodes_in_group("enemies"):
			if not is_instance_valid(e):
				continue
			var ek := String(e.get("kind"))
			var col := Color(1.0, 0.40, 0.42, 0.85)
			var sz := 2.0
			if ek == "swarm":
				col = Color(1.0, 0.62, 0.25, 0.85)
			elif ek == "brute":
				col = Color(0.72, 0.52, 1.0, 0.9)
			elif ek == "splitter":
				col = Color(0.48, 0.89, 0.69, 0.9)     # 薄荷绿：打碎会裂成两只
			elif ek == "lobber":
				col = Color(1.0, 0.48, 0.75, 0.9)      # 粉：躲在远处抛弹
			elif ek == "bomber":
				col = Color(1.0, 0.30, 0.30, 0.95)     # 正红：贴脸会炸，最好在小地图上就先看到
				sz = 3.0
			elif ek == "mortar":
				col = Color(1.0, 0.69, 0.40, 0.95)     # 土黄：往你脚下吊炮弹
				sz = 3.0
			elif ek == "beam":
				col = Color(0.50, 0.91, 1.0, 0.95)     # 青：站定打穿一条线
				sz = 3.0
			elif ek == "turret":
				col = Color(1.0, 0.56, 0.26, 0.95)
				sz = 3.0
			elif ek == "elite":
				col = Color(1.0, 0.35, 0.95, 1.0)
				sz = 3.0
			draw_rect(Rect2(e.global_position * s - Vector2(sz * 0.5, sz * 0.5), Vector2(sz, sz)), col)
		for o in get_tree().get_nodes_in_group("orchids"):
			if not is_instance_valid(o):
				continue
			draw_rect(Rect2(o.global_position * s - Vector2(1.0, 1.0), Vector2(2.0, 2.0)),
				Color(0.62, 1.0, 0.55, 0.9))
		# 宝箱：地图大了之后可能掉在视野外，不给标记就只能靠运气撞见
		for c in get_tree().get_nodes_in_group("chests"):
			if not is_instance_valid(c):
				continue
			var cp: Vector2 = c.global_position * s
			draw_rect(Rect2(cp - Vector2(2.0, 2.0), Vector2(4.0, 4.0)), Color(0.05, 0.05, 0.07))
			draw_rect(Rect2(cp - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), Color(1.0, 0.76, 0.28, 1.0))
		# 补给舱：比宝箱大一圈的金色菱形 + 外圈，一眼就能和"小箱子"分开
		for b in get_tree().get_nodes_in_group("beacons"):
			if not is_instance_valid(b):
				continue
			var bp: Vector2 = b.global_position * s
			draw_circle(bp, 6.5, Color(1.0, 0.78, 0.34, 0.18))
			var dia := PackedVector2Array([
				bp + Vector2(0.0, -5.0), bp + Vector2(5.0, 0.0),
				bp + Vector2(0.0, 5.0), bp + Vector2(-5.0, 0.0), bp + Vector2(0.0, -5.0),
			])
			draw_polyline(dia, Color(0.06, 0.05, 0.04, 0.95), 2.0)
			draw_colored_polygon(PackedVector2Array([dia[0], dia[1], dia[2], dia[3]]),
				Color(1.0, 0.86, 0.44, 1.0))
		# 相机视野：让人一眼看出"自己只占地图的 1/4"
		if game.camera != null:
			var cc: Vector2 = game.camera.get_screen_center_position()
			var half: Vector2 = get_viewport_rect().size * 0.5
			draw_rect(Rect2((cc - half) * s, half * 2.0 * s), Color(1.0, 1.0, 1.0, 0.30), false, 2.0)
		# 玩家：全场最亮的那一格（先铺一层深色底，深色地面上也看得见）
		var pp: Vector2 = game.player.global_position * s
		draw_rect(Rect2(pp - Vector2(3.5, 3.5), Vector2(7.0, 7.0)), Color(0.05, 0.05, 0.07, 0.95))
		draw_rect(Rect2(pp - Vector2(2.5, 2.5), Vector2(5.0, 5.0)), Color(1.0, 0.90, 0.58, 1.0))
		# 射程圈：悬停卡片时画**那张卡**的射程，平时画**手上最远那把枪**的射程。
		# 为什么平时也画：战场上的圈一旦超过屏幕对角线（≈734 px）就整个跑到画面外了，
		# 长射程武器反而什么都看不见。小地图是同一张地图的缩略，画在这里对任何射程都成立。
		var previewing := float(game.range_preview) > 0.0
		var r := float(game.range_preview)
		if not previewing and game.player != null and game.player.weapons.size() > 0:
			r = game.player.max_range()
		if r > 0.0:
			var rr := r * s.x
			# 虚线圈：24 段里画一半。半径小的时候段也短，1:1 下几乎连成实线，
			# 所以再加一层很淡的填充，让"这是个圈"一眼看得出来。
			var segs := 24
			var step := TAU / float(segs)
			for i in segs:
				if i % 2 == 1:
					continue
				draw_arc(pp, rr, step * float(i), step * float(i + 0.86), 5,
					Color(0.55, 0.95, 1.0, 0.90), 2.0, true)
			draw_circle(pp, rr, Color(0.40, 0.90, 1.0, 0.07))
			# 数字固定写在左上角（跟着圈走的话，圈大了会跑出小地图被裁掉），
			# 底下垫一块深色，免得和残骸的灰线糊在一起
			draw_rect(Rect2(3.0, 2.0, 84.0, 17.0), Color(0.02, 0.03, 0.045, 0.80))
			var font: Font = get_theme_font("font")
			draw_string(font, Vector2(7.0, 15.0), "距离 %d" % int(r),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.72, 0.97, 1.0, 1.0))
	# 外框
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.34, 0.39, 0.50, 0.95), false, 2.0)