class_name TDArena
extends Node2D
## 坠机现场（地图 2560×1440，屏幕的四倍大，相机只看得到四分之一）。
##
## 没有任何贴图：全部是 _draw() 里的绘图指令。随机数用固定种子，
## 所以每一局的地形一模一样（可复现，也方便截图对拍）。
##
## 布局读法（从地图中心往外）：
##   · 中心：运输机残骸。肚皮擦地降落、断成两截，从正上方看到的是破开的外框 + 内部甲板，
##     所以**不做碰撞**——玩家能走进机舱，也能从船壳裂口穿出去；敌人是直线追击的，
##     给残骸加碰撞只会让 AI 卡在墙上。
##   · 西南：机身擦着地面犁出来的沟，一直通到地图边界外（它就是坠落方向）。
##   · 西北：飞出去的一片机翼。 · 东北：折断的通讯塔。
##   · 东南：半埋的逃生舱（蓝色信标在闪）。 · 西边：散落的补给箱。
## 这几处地标不是为了好看——地图有 4 屏大，没有地标会完全失去方向感。
##
## 为了"一眼看出是飞机"，残骸上刻意保留了这几样东西：
##   机首的驾驶舱风挡（两片梯形玻璃）· 右翼还连着的翼根（左翼飞出去了）
##   机尾断口里的两个发动机喷口 · 躺在地上的一片垂尾 · 断掉的前起落架和轮子

const CRASH_FX := preload("res://scripts/crash_fx.gd")

const SEED := 20261207

## 主残骸：机身坐标系（x 沿机身纵轴，+x 是机首），整体再旋转 WRECK_ROT 摆到世界上。
## -0.55 弧度 ≈ -31.5°，斜着躺，视觉上比横平竖直有速度感。
const WRECK_C := Vector2(1182.0, 664.0)
const WRECK_ROT := -0.55
const HULL_XS := [-520.0, -400.0, -100.0, 300.0, 560.0, 660.0]
const HULL_HS := [96.0, 122.0, 152.0, 150.0, 134.0, 106.0]
## 机首：从 x=660 开始的钝圆头（不是尖头——尖头会被看成推进器）
const NOSE_PTS := [
	[660.0, -106.0], [702.0, -100.0], [736.0, -74.0], [754.0, -38.0],
	[754.0, 38.0], [736.0, 74.0], [702.0, 100.0], [660.0, 106.0],
]
## 船壳侧壁的 4 段，段与段之间的缝就是"裂口"（可以从这里钻进机舱）
const WALL_SEG := [[-520.0, -300.0], [-262.0, -44.0], [16.0, 296.0], [338.0, 604.0]]

const TRENCH_A := Vector2(10.0, 1352.0)
const TRENCH_B := Vector2(742.0, 932.0)

const WING_C := Vector2(610.0, 470.0)
const WING_ROT := 0.62
const POD_C := Vector2(2128.0, 1088.0)
const CRATE_C := Vector2(336.0, 302.0)
const MAST_A := Vector2(2168.0, 268.0)
const MAST_B := Vector2(2338.0, 372.0)

var rng := RandomNumberGenerator.new()

# 颜色：整体压得很暗、低饱和，保证敌人、子弹、兰花草在画面上永远是最亮的东西
var C_GROUND := Color("0c1119")
var C_GROUND_A := Color("121a24")
var C_GROUND_B := Color("080d14")
var C_GROUND_C := Color("151e29")
var C_SCORCH := Color("06070b")
var C_CRATER := Color("08090e")
var C_CRATER_DEEP := Color("04050a")
var C_BERM := Color("2b3140")
var C_GOUGE := Color("04050a")
var C_DECK := Color("171f2a")
var C_PLATE := Color("1c2632")
var C_PLATE_2 := Color("17202b")
var C_RIVET := Color("2c3a49")
var C_WALL := Color("222e3b")
var C_WALL_TOP := Color("405465")
var C_RIB := Color("11141b")
var C_GLASS := Color("183349")
var C_GLASS_LINE := Color("4e8ca8")
var C_SHARD := Color("1c2631")
var C_SHARD_TOP := Color("3b4e5e")
var C_EDGE := Color("15181f")
var C_ROCK := Color("191d26")
var C_ROCK_TOP := Color("2b3340")
var C_POD_HULL := Color("1d2430")
var C_POD_IN := Color("0a0d12")
var C_POD_RIM := Color("4a5a6e")
var C_CRATE := Color("232a33")
var C_HAZARD := Color("c9a227")


func _ready() -> void:
	z_index = -20
	# 会动的那部分（火、烟、火星、警示灯）拆成独立节点，只有它需要按帧重画
	var fx = CRASH_FX.new()
	fx.spots = [
		{"pos": _w(Vector2(-556.0, -70.0)), "r": 42.0},       # 撞断的发动机喷口（大）
		{"pos": _w(Vector2(-548.0, 66.0)), "r": 26.0},        # 另一个喷口（只冒小火）
		{"pos": TRENCH_A.lerp(TRENCH_B, 0.42), "r": 38.0},     # 擦地沟里烧起来的
		{"pos": WING_C + Vector2(78.0, -30.0), "r": 24.0},     # 断翼边上
		{"pos": POD_C + Vector2(-72.0, 52.0), "r": 18.0},      # 逃生舱附近的小火
	]
	fx.beacons = [
		{"pos": _w(Vector2(620.0, -96.0)), "color": Color("ff4b4b"), "period": 1.15},
		{"pos": _w(Vector2(-452.0, 132.0)), "color": Color("ffd45e"), "period": 1.75},
		{"pos": POD_C + Vector2(30.0, -24.0), "color": Color("6ef0ff"), "period": 2.10},
	]
	add_child(fx)


func _draw() -> void:
	# 每次重画都用同一个种子 → 地形固定；_draw 也可能被引擎重入（窗口尺寸变化），所以放这里最稳
	rng.seed = SEED
	_draw_ground()
	_draw_scorch()
	_draw_craters()
	_draw_trench()
	_draw_fissures()
	_draw_debris_field()
	_draw_wreck()
	_draw_wing()
	_draw_landmarks()
	_draw_edges()


# ---------------- 画笔工具 ----------------

## 覆盖式上色：只改 alpha，不改色相（叠很多层时颜色不会发灰）
func _tint(c: Color, alpha: float) -> Color:
	return Color(c.r, c.g, c.b, alpha)


## 椭圆（= 等比缩放的圆），用来画焦痕、弹坑、火光。squash 是纵向压扁比例。
func _ellipse(c: Vector2, r: float, squash: float, rot: float, color: Color, seg: int = 14) -> void:
	var pts := PackedVector2Array()
	for i in seg:
		var a := TAU * float(i) / float(seg)
		pts.append(c + Vector2(cos(a) * r, sin(a) * r * squash).rotated(rot))
	draw_colored_polygon(pts, color)


## 机身半宽：在 HULL_XS/HULL_HS 这些控制点之间线性插值
func _half(x: float) -> float:
	if x <= float(HULL_XS[0]):
		return float(HULL_HS[0])
	for i in range(HULL_XS.size() - 1):
		var x0: float = HULL_XS[i]
		var x1: float = HULL_XS[i + 1]
		if x <= x1:
			var t: float = clampf((x - x0) / maxf(x1 - x0, 0.001), 0.0, 1.0)
			return lerpf(float(HULL_HS[i]), float(HULL_HS[i + 1]), t)
	return float(HULL_HS[HULL_HS.size() - 1])


## 机身轮廓：上缘 → 机首圆弧 → 下缘倒着回来
func _hull_polygon(scale_h: float = 1.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in HULL_XS.size() - 1:
		pts.append(Vector2(float(HULL_XS[i]), -float(HULL_HS[i]) * scale_h))
	for p in NOSE_PTS:
		pts.append(Vector2(float(p[0]), float(p[1]) * scale_h))
	for i in range(HULL_XS.size() - 2, -1, -1):
		pts.append(Vector2(float(HULL_XS[i]), float(HULL_HS[i]) * scale_h))
	return pts


## 机身坐标 → 世界坐标
func _w(p: Vector2) -> Vector2:
	return WRECK_C + p.rotated(WRECK_ROT)


## 一块不规则碎片（3~5 边 + 一条亮边）。地图上撒了几百块，全是它。
func _shard(p: Vector2, s: float, rot: float, sides: int = 4) -> void:
	var pts := PackedVector2Array()
	for i in sides:
		var a := rot + TAU * float(i) / float(sides) + rng.randf_range(-0.45, 0.45)
		var rr := s * rng.randf_range(0.5, 1.3)
		pts.append(p + Vector2(cos(a) * rr, sin(a) * rr * 0.78))
	draw_colored_polygon(pts, C_SHARD)
	draw_line(pts[0], pts[1], _tint(C_SHARD_TOP, 0.5), 1.0)


## 石头：7 边形 + 上面一块受光的面
func _boulder(p: Vector2, r: float) -> void:
	var pts := PackedVector2Array()
	for i in 7:
		var a := TAU * float(i) / 7.0 + rng.randf_range(-0.2, 0.2)
		var rr := r * rng.randf_range(0.7, 1.15)
		pts.append(p + Vector2(cos(a) * rr, sin(a) * rr * 0.82))
	draw_colored_polygon(pts, C_ROCK)
	var top := PackedVector2Array()
	for i in 4:
		var a := PI * 1.1 + PI * 0.6 * float(i) / 3.0
		top.append(p + Vector2(cos(a) * r * 0.6, sin(a) * r * 0.5 - r * 0.16))
	draw_colored_polygon(top, _tint(C_ROCK_TOP, 0.5))


## 大块的蒙皮残片：比碎片大一圈，带两条铆接缝，用来填远处的空地
func _big_chunk(p: Vector2, s: float, rot: float) -> void:
	var pts := PackedVector2Array()
	for i in 5:
		var a := rot + TAU * float(i) / 5.0 + rng.randf_range(-0.3, 0.3)
		var rr := s * rng.randf_range(0.7, 1.2)
		pts.append(p + Vector2(cos(a) * rr, sin(a) * rr * 0.7))
	draw_colored_polygon(pts, C_PLATE_2)
	draw_polyline(pts, _tint(C_SHARD_TOP, 0.7), 2.0)
	draw_line(pts[0], pts[2], _tint(C_WALL_TOP, 0.35), 2.0)
	draw_line(pts[1], pts[3], _tint(C_WALL_TOP, 0.25), 2.0)


# ---------------- 地面 ----------------

func _draw_ground() -> void:
	draw_rect(Rect2(0.0, 0.0, GameData.ARENA_W, GameData.ARENA_H), C_GROUND)
	for i in 96:
		var c := Vector2(rng.randf_range(0.0, GameData.ARENA_W), rng.randf_range(0.0, GameData.ARENA_H))
		var r := rng.randf_range(120.0, 340.0)
		var roll := rng.randf()
		var col := C_GROUND_A if roll < 0.45 else (C_GROUND_B if roll < 0.75 else C_GROUND_C)
		_ellipse(c, r, rng.randf_range(0.42, 0.78), rng.randf_range(0.0, PI), _tint(col, 0.6), 9)
	# 地面的砂砾：小点比大色块更能撑住"土"的质感
	for i in 320:
		var p := Vector2(rng.randf_range(0.0, GameData.ARENA_W), rng.randf_range(0.0, GameData.ARENA_H))
		var col2 := C_BERM if rng.randf() < 0.35 else C_GROUND_B
		draw_rect(Rect2(p.x, p.y, rng.randf_range(2.0, 6.0), rng.randf_range(2.0, 4.0)),
			_tint(col2, rng.randf_range(0.06, 0.16)))


## 机身下面那一大片焦土：三层椭圆叠出"中心黑、边缘虚"的渐变
func _draw_scorch() -> void:
	_ellipse(WRECK_C, 880.0, 0.38, WRECK_ROT, _tint(C_SCORCH, 0.42), 22)
	_ellipse(WRECK_C, 660.0, 0.34, WRECK_ROT, _tint(C_SCORCH, 0.45), 20)
	_ellipse(WRECK_C, 430.0, 0.30, WRECK_ROT, _tint(C_SCORCH, 0.5), 18)


func _draw_craters() -> void:
	var list: Array = []
	# 擦地沟两侧最多（一路犁出来的坑）
	for i in 15:
		var base: Vector2 = TRENCH_A.lerp(TRENCH_B, rng.randf())
		list.append(base + Vector2(rng.randf_range(-180.0, 180.0), rng.randf_range(-180.0, 180.0)))
	# 残骸周围一圈
	for i in 14:
		var a := rng.randf_range(0.0, TAU)
		var d := rng.randf_range(320.0, 920.0)
		list.append(WRECK_C + Vector2.from_angle(a) * d)
	# 空地上零散的几处
	for i in 12:
		list.append(Vector2(rng.randf_range(90.0, GameData.ARENA_W - 90.0),
			rng.randf_range(90.0, GameData.ARENA_H - 90.0)))
	for c in list:
		_crater(c)


func _crater(c: Vector2) -> void:
	var r := rng.randf_range(20.0, 64.0)
	var rot := rng.randf_range(0.0, PI)
	var sq := rng.randf_range(0.55, 0.95)
	_ellipse(c, r * 2.1, sq, rot, _tint(C_SCORCH, 0.32), 16)
	_ellipse(c, r, sq, rot, C_CRATER, 14)
	_ellipse(c + Vector2(r * 0.14, r * 0.14), r * 0.66, sq, rot, C_CRATER_DEEP, 12)
	# 崩起来的土：只画小半圈，全画就变成甜甜圈了
	var pts := PackedVector2Array()
	for i in 12:
		var a := PI * 0.85 + PI * 1.25 * float(i) / 11.0
		pts.append(c + Vector2(cos(a) * r * 1.05, sin(a) * r * 1.05 * sq).rotated(rot))
	draw_polyline(pts, _tint(C_BERM, 0.5), 3.0)


## 擦地沟：机身从西南方向犁过来的那条沟（宽 → 窄，两侧有翻起的土）
func _draw_trench() -> void:
	var dir := (TRENCH_B - TRENCH_A).normalized()
	var nrm := dir.orthogonal()
	var steps := 16
	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in steps + 1:
		var t := float(i) / float(steps)
		var p := TRENCH_A.lerp(TRENCH_B, t)
		var w := lerpf(84.0, 58.0, t) + rng.randf_range(-7.0, 7.0)
		var jit := nrm * rng.randf_range(-9.0, 9.0)
		left.append(p + nrm * w + jit)
		right.append(p - nrm * w + jit)
	var poly := left.duplicate()
	for i in range(right.size() - 1, -1, -1):
		poly.append(right[i])
	draw_colored_polygon(poly, _tint(C_SCORCH, 0.88))
	# 沟底两道平行的刮痕（金属蒙皮蹭出来的）
	for side in [-20.0, 18.0]:
		var line := PackedVector2Array()
		for i in steps + 1:
			var t2 := float(i) / float(steps)
			line.append(TRENCH_A.lerp(TRENCH_B, t2) + nrm * side
				+ nrm * rng.randf_range(-3.0, 3.0))
		draw_polyline(line, C_GOUGE, 6.0)
	# 两侧翻起的土脊
	for side in [-1.0, 1.0]:
		var berm := PackedVector2Array()
		for i in steps + 1:
			var t3 := float(i) / float(steps)
			var w2 := lerpf(84.0, 58.0, t3) + 12.0
			berm.append(TRENCH_A.lerp(TRENCH_B, t3) + nrm * side * w2)
		draw_polyline(berm, _tint(C_BERM, 0.32), 11.0)
	# 沟的尽头（撞上机身的地方）堆一坨碎片，免得画面上"沟突然断了"
	var pile := TRENCH_B + dir * 18.0
	for i in 12:
		_shard(pile + Vector2(rng.randf_range(-70.0, 70.0), rng.randf_range(-60.0, 60.0)),
			rng.randf_range(7.0, 20.0), rng.randf_range(0.0, TAU), rng.randi_range(3, 5))
	# 沟里零星几块砸出来的碎片
	for i in 14:
		var t4 := rng.randf()
		var p2: Vector2 = TRENCH_A.lerp(TRENCH_B, t4) + nrm * rng.randf_range(-70.0, 70.0)
		_shard(p2, rng.randf_range(6.0, 18.0), rng.randf_range(0.0, TAU), rng.randi_range(3, 5))


## 地缝：从撞击点往外裂开的纹路。远处空地上有这些"结构"，看上去才不是一块空地。
func _draw_fissures() -> void:
	for i in 7:
		var ang := TAU * float(i) / 7.0 + rng.randf_range(-0.28, 0.28)
		var p := WRECK_C + Vector2.from_angle(ang) * rng.randf_range(430.0, 640.0)
		var dir := ang
		var pts := PackedVector2Array([p])
		var reach := rng.randf_range(300.0, 560.0)
		var steps := 8
		for k in steps:
			dir += rng.randf_range(-0.42, 0.42)
			p += Vector2.from_angle(dir) * (reach / float(steps))
			p.x = clampf(p.x, 40.0, GameData.ARENA_W - 40.0)
			p.y = clampf(p.y, 40.0, GameData.ARENA_H - 40.0)
			pts.append(p)
			# 每隔几步分个岔，别让它像一根直线
			if k == 3 or k == 5:
				var b := PackedVector2Array([p])
				var bd := dir + rng.randf_range(-1.0, 1.0)
				var bp := p
				for m in 3:
					bd += rng.randf_range(-0.5, 0.5)
					bp += Vector2.from_angle(bd) * rng.randf_range(40.0, 90.0)
					b.append(bp)
				draw_polyline(b, _tint(C_CRATER_DEEP, 0.85), 2.0)
		draw_polyline(pts, _tint(C_CRATER_DEEP, 0.9), 3.0)


func _draw_debris_field() -> void:
	for i in 360:
		var p := Vector2.ZERO
		var roll := rng.randf()
		if roll < 0.40:
			# 沿擦地沟撒（坠机路径上掉的东西最多）
			p = TRENCH_A.lerp(TRENCH_B, rng.randf()) \
				+ Vector2(rng.randf_range(-165.0, 165.0), rng.randf_range(-165.0, 165.0))
		elif roll < 0.76:
			# 机身周围
			var a := rng.randf_range(0.0, TAU)
			var d := rng.randf_range(220.0, 760.0)
			p = WRECK_C + Vector2.from_angle(a) * d
		else:
			# 空地上远处零零散散的
			p = Vector2(rng.randf_range(50.0, GameData.ARENA_W - 50.0),
				rng.randf_range(50.0, GameData.ARENA_H - 50.0))
		_shard(p, rng.randf_range(4.0, 18.0), rng.randf_range(0.0, TAU), rng.randi_range(3, 5))
	# 几堆集中的碎屑（一眼能看出"这里掉过东西"）
	for i in 9:
		var cp := Vector2(rng.randf_range(140.0, GameData.ARENA_W - 140.0),
			rng.randf_range(140.0, GameData.ARENA_H - 140.0))
		for k in rng.randi_range(5, 11):
			_shard(cp + Vector2(rng.randf_range(-80.0, 80.0), rng.randf_range(-60.0, 60.0)),
				rng.randf_range(5.0, 15.0), rng.randf_range(0.0, TAU), rng.randi_range(3, 5))
	# 远处的大块蒙皮：把四角那些"什么都没有"的地方填上
	for i in 16:
		var bp := Vector2(rng.randf_range(120.0, GameData.ARENA_W - 120.0),
			rng.randf_range(120.0, GameData.ARENA_H - 120.0))
		_big_chunk(bp, rng.randf_range(34.0, 78.0), rng.randf_range(0.0, TAU))
	# 石头：荒地上也得有地形
	for i in 34:
		var rp := Vector2(rng.randf_range(90.0, GameData.ARENA_W - 90.0),
			rng.randf_range(90.0, GameData.ARENA_H - 90.0))
		_boulder(rp, rng.randf_range(12.0, 34.0))


# ---------------- 主残骸 ----------------

func _draw_wreck() -> void:
	# 下面全部用机身坐标系画（省掉每个点都要手动旋转一遍）
	draw_set_transform(WRECK_C, WRECK_ROT, Vector2.ONE)

	# ① 甲板（机舱内部地面）
	draw_colored_polygon(_hull_polygon(1.0), C_DECK)

	# ② 甲板上的钢板：一格一格、错开明暗。随机空掉几格 = 被撕穿的地板。
	var row := 0
	for y in [-120.0, -60.0, 0.0, 60.0, 120.0]:
		var col := 0
		for x in [-455.0, -305.0, -155.0, -5.0, 145.0, 295.0, 445.0, 595.0]:
			var hw := 70.0
			var hh := 27.0
			if absf(y) + hh < _half(x - hw) - 12.0 and absf(y) + hh < _half(x + hw) - 12.0:
				if rng.randf() > 0.10:
					var colr := C_PLATE if (row + col) % 2 == 0 else C_PLATE_2
					draw_rect(Rect2(x - hw, y - hh, hw * 2.0, hh * 2.0), colr)
					for dx in [-hw + 7.0, hw - 7.0]:
						for dy in [-hh + 7.0, hh - 7.0]:
							draw_rect(Rect2(x + dx - 1.0, y + dy - 1.0, 2.0, 2.0), C_RIVET)
			col += 1
		row += 1

	# ③ 右翼（+y 那侧还连着）：翼根接在船壳上，往后掠，翼尖有个航行灯
	draw_colored_polygon(PackedVector2Array([
		Vector2(210.0, 128.0), Vector2(74.0, 424.0), Vector2(-96.0, 436.0), Vector2(-212.0, 146.0),
	]), C_PLATE_2)
	draw_polyline(PackedVector2Array([
		Vector2(210.0, 128.0), Vector2(74.0, 424.0), Vector2(-96.0, 436.0), Vector2(-212.0, 146.0),
	]), C_WALL_TOP, 3.0)
	# 翼梁 + 3 根翼肋
	draw_line(Vector2(-200.0, 137.0), Vector2(100.0, 380.0), _tint(C_WALL_TOP, 0.55), 4.0)
	for i in 3:
		var t := 0.25 + 0.25 * float(i)
		draw_line(Vector2(210.0, 128.0).lerp(Vector2(74.0, 424.0), t),
			Vector2(-212.0, 146.0).lerp(Vector2(-96.0, 436.0), t), _tint(C_WALL, 0.9), 2.0)
	draw_rect(Rect2(66.0, 418.0, 6.0, 6.0), Color("2a0f12"))
	_ellipse(Vector2(69.0, 421.0), 2.4, 1.0, 0.0, _tint(Color("ff4b4b"), 0.9), 8)

	# ④ 左翼（-y 那侧）：整片飞出去了，只剩撕裂的翼根
	var root := PackedVector2Array()
	var rx := -212.0
	var k := 0
	while rx < 214.0:
		root.append(Vector2(rx, -146.0 - rng.randf_range(0.0, 34.0)))
		rx += 26.0
		k += 1
	draw_polyline(root, C_WALL_TOP, 4.0)
	for i in 4:
		var bx := -180.0 + 110.0 * float(i)
		draw_line(Vector2(bx, -148.0), Vector2(bx + 20.0, -196.0 + 14.0 * float(i)),
			_tint(C_WALL_TOP, 0.6), 3.0)

	# ⑤ 隔框（横梁）
	for x in [-460.0, -300.0, -140.0, 20.0, 180.0, 340.0, 500.0, 620.0]:
		var h := _half(x) - 4.0
		draw_rect(Rect2(x - 7.0, -h, 14.0, h * 2.0), C_RIB)
		draw_line(Vector2(x - 7.0, -h), Vector2(x - 7.0, h), _tint(C_WALL_TOP, 0.45), 2.0)

	# ⑥ 船壳侧壁：4 段，中间留缝（缝 = 裂口，可以从这里进出机舱）
	for seg in WALL_SEG:
		var x0: float = seg[0]
		var x1: float = seg[1]
		for side in [-1.0, 1.0]:
			var h0 := _half(x0) - 6.0
			var h1 := _half(x1) - 6.0
			draw_colored_polygon(PackedVector2Array([
				Vector2(x0, side * h0), Vector2(x1, side * h1),
				Vector2(x1, side * (h1 - 26.0)), Vector2(x0, side * (h0 - 26.0)),
			]), C_WALL)
			draw_line(Vector2(x0, side * h0), Vector2(x1, side * h1), C_WALL_TOP, 2.0)
		# 裂口处翻出来的肋条（3 根短刺指向外侧）
		for side in [-1.0, 1.0]:
			var hx := _half(x1) - 6.0
			for j in 3:
				var base := Vector2(x1, side * hx)
				draw_line(base, base + Vector2(16.0 + 10.0 * float(j), side * (18.0 + 14.0 * float(j))),
					_tint(C_WALL_TOP, 0.7), 3.0)

	# ⑦ 机首：两片驾驶舱风挡（梯形）+ 中间的风挡框 + 撞裂纹
	var win_upper := PackedVector2Array([
		Vector2(692.0, -84.0), Vector2(742.0, -46.0), Vector2(742.0, -20.0), Vector2(692.0, -40.0),
	])
	var win_lower := PackedVector2Array([
		Vector2(692.0, 40.0), Vector2(742.0, 20.0), Vector2(742.0, 46.0), Vector2(692.0, 84.0),
	])
	for w in [win_upper, win_lower]:
		draw_colored_polygon(w, C_GLASS)
		draw_polyline(w, _tint(C_GLASS_LINE, 0.85), 2.0)
	draw_rect(Rect2(690.0, -18.0, 54.0, 36.0), _tint(C_RIVET, 0.9))
	draw_line(Vector2(742.0, -60.0), Vector2(726.0, -30.0), _tint(C_GLASS_LINE, 0.7), 2.0)
	draw_line(Vector2(730.0, -28.0), Vector2(748.0, 4.0), _tint(C_GLASS_LINE, 0.5), 2.0)

	# ⑧ 机尾断口：锯齿状的撕裂边，两个发动机喷口就卡在断口里
	var jag := PackedVector2Array()
	var jy := -96.0
	var kk := 0
	while jy < 96.0:
		jag.append(Vector2(-520.0 + (9.0 if kk % 2 == 0 else -7.0), jy))
		jy += 14.0
		kk += 1
	draw_polyline(jag, C_WALL_TOP, 3.0)
	for side in [-1.0, 1.0]:
		var nc := Vector2(-556.0, side * 68.0)
		_ellipse(nc, 46.0, 1.0, 0.0, Color("0b0e14"), 16)
		_ellipse(nc, 30.0, 1.0, 0.0, Color("141922"), 12)
		draw_arc(nc, 40.0, 0.0, TAU, 18, Color("2c333f"), 5.0)
		draw_arc(nc, 22.0, 0.0, TAU, 14, Color("3a4454"), 3.0)
	# 上面那个喷口外壳是破的：缺口里就是火
	draw_arc(Vector2(-556.0, -68.0), 46.0, 0.5, 2.6, 14, Color("3a2a22"), 6.0)

	# ⑨ 躺在地上的垂尾（整片从机尾撕下来了）
	draw_set_transform(WRECK_C + Vector2(-250.0, 210.0).rotated(WRECK_ROT), WRECK_ROT - 0.3, Vector2.ONE)
	draw_colored_polygon(PackedVector2Array([
		Vector2(-30.0, -42.0), Vector2(236.0, -16.0), Vector2(236.0, 54.0), Vector2(-30.0, 40.0),
	]), C_PLATE_2)
	draw_polyline(PackedVector2Array([
		Vector2(-30.0, -42.0), Vector2(236.0, -16.0), Vector2(236.0, 54.0), Vector2(-30.0, 40.0),
	]), C_WALL_TOP, 2.0)
	draw_line(Vector2(-20.0, 0.0), Vector2(232.0, 20.0), _tint(C_WALL_TOP, 0.4), 2.0)
	draw_set_transform(WRECK_C, WRECK_ROT, Vector2.ONE)

	# ⑩ 断掉的前起落架 + 甩出去的轮子
	draw_line(Vector2(540.0, -150.0), Vector2(586.0, -232.0), C_WALL, 8.0)
	draw_line(Vector2(540.0, -150.0), Vector2(586.0, -232.0), _tint(C_WALL_TOP, 0.6), 2.0)
	_ellipse(Vector2(602.0, -250.0), 28.0, 1.0, 0.0, Color("0e1118"), 14)
	_ellipse(Vector2(602.0, -250.0), 10.0, 1.0, 0.0, C_RIVET, 10)

	# ⑪ 敞开的舱门 + 掉在甲板上的一块门板
	draw_rect(Rect2(120.0, -96.0, 132.0, 92.0), _tint(C_SCORCH, 0.9))
	draw_rect(Rect2(120.0, -96.0, 132.0, 92.0), _tint(C_WALL_TOP, 0.8), false, 2.0)
	draw_colored_polygon(PackedVector2Array([
		Vector2(268.0, -30.0), Vector2(352.0, -64.0), Vector2(376.0, 6.0), Vector2(292.0, 40.0),
	]), C_WALL)

	# ⑫ 机舱里的警示地贴（黄黑斜条，脏得只剩几块）
	for i in 3:
		var hx2 := 430.0 + 44.0 * float(i)
		draw_colored_polygon(PackedVector2Array([
			Vector2(hx2, -30.0), Vector2(hx2 + 22.0, -30.0),
			Vector2(hx2 + 8.0, -6.0), Vector2(hx2 - 14.0, -6.0),
		]), _tint(C_HAZARD, 0.28))

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ---------------- 断翼 / 地标 ----------------

## 飞出去的那片机翼（左翼）：翼根是撕开的，所以边缘故意画成锯齿
func _draw_wing() -> void:
	draw_set_transform(WING_C, WING_ROT, Vector2.ONE)
	_ellipse(Vector2.ZERO, 190.0, 0.55, 0.0, _tint(C_SCORCH, 0.35), 14)
	var wing := PackedVector2Array([
		Vector2(-170.0, -26.0), Vector2(120.0, -46.0), Vector2(196.0, 6.0),
		Vector2(96.0, 40.0), Vector2(-150.0, 26.0),
	])
	draw_colored_polygon(wing, Color("1b202a"))
	draw_polyline(wing, Color("39424f"), 2.0)
	# 翼梁 + 翼肋
	draw_line(Vector2(-150.0, 0.0), Vector2(180.0, -6.0), _tint(C_WALL_TOP, 0.55), 3.0)
	for i in 6:
		var wx := -140.0 + 54.0 * float(i)
		draw_line(Vector2(wx, -30.0), Vector2(wx + 6.0, 30.0), _tint(C_WALL, 0.9), 2.0)
	# 翼根的撕裂口
	var tear := PackedVector2Array()
	for i in 7:
		tear.append(Vector2(-170.0, -26.0 + 8.0 * float(i)) + Vector2(rng.randf_range(-6.0, 10.0), 0.0))
	draw_polyline(tear, C_WALL_TOP, 3.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_landmarks() -> void:
	# ① 半埋的逃生舱：舱体 → 盖住下半截的土 → 舱门/舷窗/支腿 → 甩出去的舱门盖
	_ellipse(POD_C, 150.0, 0.5, 0.35, _tint(C_SCORCH, 0.4), 16)
	draw_set_transform(POD_C, 0.35, Vector2.ONE)
	# 舱体：一头圆一头方的胶囊
	var pod := PackedVector2Array([
		Vector2(-64.0, -34.0), Vector2(24.0, -40.0), Vector2(56.0, -24.0), Vector2(64.0, 0.0),
		Vector2(56.0, 24.0), Vector2(24.0, 40.0), Vector2(-64.0, 34.0), Vector2(-74.0, 0.0),
	])
	draw_colored_polygon(pod, C_POD_HULL)
	draw_polyline(pod, _tint(C_POD_RIM, 0.9), 2.0)
	# 埋进土里的那半边
	_ellipse(Vector2(-14.0, 34.0), 118.0, 0.42, 0.0, _tint(C_GROUND_A, 0.96), 12)
	_ellipse(Vector2(-14.0, 34.0), 118.0, 0.42, 0.0, _tint(C_BERM, 0.16), 12)
	# 被炸开的舱门：舱口是个黑窟窿，门盖甩在旁边
	_ellipse(Vector2(52.0, 0.0), 26.0, 0.95, 0.0, C_POD_IN, 12)
	draw_arc(Vector2(52.0, 0.0), 26.0, -1.4, 1.4, 10, _tint(C_POD_RIM, 0.8), 3.0)
	var lid := PackedVector2Array([
		Vector2(88.0, -26.0), Vector2(136.0, -18.0), Vector2(140.0, 20.0), Vector2(92.0, 26.0),
	])
	draw_colored_polygon(lid, Color("232b38"))
	draw_polyline(lid, _tint(C_POD_RIM, 0.7), 2.0)
	# 舷窗 + 支腿
	draw_arc(Vector2(-6.0, -12.0), 12.0, 0.0, TAU, 12, _tint(C_POD_RIM, 0.9), 3.0)
	_ellipse(Vector2(-6.0, -12.0), 7.0, 1.0, 0.0, _tint(Color("6ef0ff"), 0.22), 10)
	draw_line(Vector2(-40.0, 30.0), Vector2(-56.0, 58.0), C_POD_RIM, 5.0)
	draw_line(Vector2(8.0, 36.0), Vector2(0.0, 62.0), _tint(C_POD_RIM, 0.8), 5.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# ② 补给箱堆：4 个箱子，每个带十字绑带
	var crates := [
		Vector2(0.0, 0.0), Vector2(74.0, 18.0), Vector2(26.0, 76.0), Vector2(-58.0, 54.0),
	]
	for cr in crates:
		var c: Vector2 = CRATE_C + cr
		var rot := rng.randf_range(-0.35, 0.35)
		draw_set_transform(c, rot, Vector2.ONE)
		draw_rect(Rect2(-26.0, -22.0, 52.0, 44.0), C_CRATE)
		draw_rect(Rect2(-26.0, -22.0, 52.0, 44.0), _tint(C_WALL_TOP, 0.6), false, 2.0)
		draw_line(Vector2(-26.0, 0.0), Vector2(26.0, 0.0), _tint(C_WALL_TOP, 0.4), 2.0)
		draw_line(Vector2(0.0, -22.0), Vector2(0.0, 22.0), _tint(C_WALL_TOP, 0.4), 2.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# ③ 折断的通讯塔：底座 + 两截倒在地上，天线盘甩在一边
	_ellipse(MAST_A, 20.0, 1.0, 0.0, _tint(C_SCORCH, 0.6), 10)
	draw_rect(Rect2(MAST_A.x - 14.0, MAST_A.y - 14.0, 28.0, 28.0), C_CRATE)
	draw_line(MAST_A, MAST_B, Color("252c38"), 12.0)
	draw_line(MAST_A, MAST_B, _tint(C_WALL_TOP, 0.5), 2.0)
	for i in 5:
		var t := float(i) / 4.0
		var p := MAST_A.lerp(MAST_B, t)
		var n := (MAST_B - MAST_A).normalized().orthogonal() * 11.0
		draw_line(p - n, p + n, _tint(C_WALL_TOP, 0.45), 3.0)
	var dish := MAST_B + Vector2(40.0, 34.0)
	draw_arc(dish, 30.0, -2.2, 0.9, 12, C_POD_RIM, 4.0)
	draw_line(dish, dish + Vector2(-12.0, 22.0), _tint(C_POD_RIM, 0.7), 3.0)


## 地图边界：一圈塌下来的碎石山脊。玩家/敌人会被 clamp 挡住，所以这里只需要"看起来过不去"。
func _draw_edges() -> void:
	var w := GameData.ARENA_W
	var h := GameData.ARENA_H
	_edge_berm(Vector2(0.0, 0.0), Vector2(w, 0.0), Vector2(0.0, 1.0), 26.0)
	_edge_berm(Vector2(w, 0.0), Vector2(w, h), Vector2(-1.0, 0.0), 26.0)
	_edge_berm(Vector2(w, h), Vector2(0.0, h), Vector2(0.0, -1.0), 26.0)
	_edge_berm(Vector2(0.0, h), Vector2(0.0, 0.0), Vector2(1.0, 0.0), 26.0)
	for i in 110:
		var p := Vector2.ZERO
		var side := rng.randi_range(0, 3)
		var t := rng.randf()
		var off := rng.randf_range(8.0, 86.0)
		match side:
			0:
				p = Vector2(t * w, off)
			1:
				p = Vector2(w - off, t * h)
			2:
				p = Vector2(t * w, h - off)
			_:
				p = Vector2(off, t * h)
		if rng.randf() < 0.45:
			_boulder(p, rng.randf_range(9.0, 22.0))
		else:
			_shard(p, rng.randf_range(5.0, 24.0), rng.randf_range(0.0, TAU), rng.randi_range(3, 5))


func _edge_berm(from: Vector2, to: Vector2, inset: Vector2, depth: float) -> void:
	var steps := 34
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	for i in steps + 1:
		var t := float(i) / float(steps)
		var p := from.lerp(to, t)
		outer.append(p)
		inner.append(p + inset * depth * (0.55 + rng.randf_range(0.0, 0.9)))
	var poly := outer.duplicate()
	for i in range(inner.size() - 1, -1, -1):
		poly.append(inner[i])
	draw_colored_polygon(poly, C_EDGE)
	draw_polyline(inner, _tint(C_WALL_TOP, 0.3), 2.0)