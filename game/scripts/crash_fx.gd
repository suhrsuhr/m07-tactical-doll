class_name TDCrashFx
extends Node2D
## 坠机现场"会动的那部分"：火苗闪烁、烟柱、火星、警示灯。
## 拆成单独节点是因为地形（TDArena）只需要画一次，而这里要按帧重画；
## 分开之后重画的图元只有几十个，20Hz 也不会掉帧。

const REDRAW_INTERVAL := 0.05   # 20Hz：像素画的手感，比每秒 60 次闪烁更像老游戏

var spots: Array = []      # [{ "pos": Vector2, "r": float }] 着火点
var beacons: Array = []    # [{ "pos": Vector2, "color": Color, "period": float }] 闪烁的灯

var _t := 0.0
var _acc := 0.0


func _ready() -> void:
	z_index = -19


func _process(delta: float) -> void:
	_t += delta
	_acc += delta
	if _acc >= REDRAW_INTERVAL:
		_acc = 0.0
		queue_redraw()


func _draw() -> void:
	for s in spots:
		var p: Vector2 = s["pos"]
		var r: float = float(s["r"])
		_flame(p, r)
		_smoke(p, r)
	for b in beacons:
		_beacon(b["pos"], b["color"], float(b["period"]))


func _tint(c: Color, alpha: float) -> Color:
	return Color(c.r, c.g, c.b, alpha)


func _ellipse(c: Vector2, r: float, squash: float, color: Color, seg: int = 12) -> void:
	var pts := PackedVector2Array()
	for i in seg:
		var a := TAU * float(i) / float(seg)
		pts.append(c + Vector2(cos(a) * r, sin(a) * r * squash))
	draw_colored_polygon(pts, color)


## 一簇火：分层地面光 + 收尖的外焰 / 内焰 + 焰心 + 往上飘的菱形火星。
## 两层不同频率的正弦叠起来，火苗就不会像心脏一样规律地跳。
func _flame(p: Vector2, r: float) -> void:
	var f1 := 1.0 + 0.16 * sin(_t * 11.0 + p.x * 0.01) + 0.09 * sin(_t * 27.0 + p.y * 0.02)
	var f2 := 1.0 + 0.22 * sin(_t * 17.0 + p.y * 0.013 + 2.0) + 0.10 * sin(_t * 31.0)
	# 地面光分三层，边缘不再是一个能看出轮廓的橙色椭圆。
	for j in range(3, 0, -1):
		var k := float(j) / 3.0
		_ellipse(p, r * (1.4 + 2.0 * k) * f1, 0.60,
			_tint(Color("ff7a2e"), 0.018 + 0.018 * (1.0 - k)))
	var sway := sin(_t * 13.0 + p.x * 0.02) * r * 0.18
	# 外焰是向上收尖的不规则多边形，不再像三个叠在一起的圆。
	var outer := PackedVector2Array([
		p + Vector2(-r * 0.58, 0), p + Vector2(-r * 0.48, -r * 0.48),
		p + Vector2(-r * 0.18 + sway, -r * 1.20 * f1),
		p + Vector2(-r * 0.02, -r * 0.72),
		p + Vector2(r * 0.20 + sway * 0.7, -r * 1.58 * f2),
		p + Vector2(r * 0.46, -r * 0.52), p + Vector2(r * 0.58, 0),
	])
	draw_colored_polygon(outer, _tint(Color("f27a32"), 0.72))
	var inner := PackedVector2Array([
		p + Vector2(-r * 0.34, 0), p + Vector2(-r * 0.20, -r * 0.52),
		p + Vector2(sway * 0.5, -r * 1.08 * f1), p + Vector2(r * 0.26, -r * 0.42),
		p + Vector2(r * 0.34, 0),
	])
	draw_colored_polygon(inner, _tint(Color("ffc768"), 0.88))
	_ellipse(p + Vector2(0, -r * 0.18), r * 0.22, 1.35,
		_tint(Color("fff0b0"), 0.90), 10)
	for i in 7:
		var ph := float(i) * 1.7 + p.x * 0.03
		var life := fposmod(_t * 0.55 + ph, 1.0)
		var x := p.x + sin(ph * 3.0 + _t * 2.0) * r * 0.6
		var y := p.y - life * (r * 2.4 + 40.0)
		var s := 1.0 + (1.0 - life) * 1.2
		var diamond := PackedVector2Array([
			Vector2(x, y - s), Vector2(x + s, y), Vector2(x, y + s), Vector2(x - s, y)])
		draw_colored_polygon(diamond, _tint(Color("ffd479"), (1.0 - life) * 0.72))


## 烟柱：几个椭圆一边升高一边放大、变淡
func _smoke(p: Vector2, r: float) -> void:
	for i in 3:
		var ph := float(i) * 0.34
		var life := fposmod(_t * 0.16 + ph, 1.0)
		var c := p + Vector2(sin(life * 5.0 + ph * 6.0) * 26.0, -life * (r + 120.0))
		var rr := (10.0 + life * 46.0) * (r / 40.0)
		_ellipse(c, rr, 0.85, _tint(Color("454b5c"), 0.16 * (1.0 - life)), 8)


## 警示灯：亮 0.18 秒、灭一整个周期。亮的时候带一圈很小的光晕。
func _beacon(p: Vector2, col: Color, period: float) -> void:
	var on := fposmod(_t, period) < 0.18
	_ellipse(p, 4.0, 1.0, _tint(col, 0.95 if on else 0.22), 8)
	if on:
		_ellipse(p, 16.0, 1.0, _tint(col, 0.18), 10)