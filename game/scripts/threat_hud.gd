extends Control
## 视野外威胁提示（功能扩展 ⑦）：屏幕四条边上的红色条，告诉你"这个方向有东西正在进来"。
##
## 为什么要做：这款游戏的地图是四屏大，敌人从**相机视野外**刷出来。Brotato 和
## 黎明前20分钟都是单屏，玩家没有"看不⻅的敌人"这个预期——不先把这件事讲清楚，
## 最招人恨的死法就是"被屏幕外的东西打死"。
##
## 画法：把每个视野外敌人投影到离它最近的那条边上（比 |dx|/half.x 与 |dy|/half.y 的大小），
## 越靠近视野边越亮，超出 560px 就基本不提示；每条边最多画 16 条，叠在一起自然变浓。
## 10Hz 重画够用，和战斗帧率无关。

const REDRAW_INTERVAL := 0.1
const FADE_DIST := 560.0     # 超过这个距离（视野外再往外）就几乎不提示
const STRIP_LEN := 120.0

var game = null
var _acc := 0.0
var _time := 0.0
var _was_playing := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(delta: float) -> void:
	_time += delta
	var playing := game != null and bool(game.is_playing())
	if not playing:
		# 面板打开时清一次，别让上一帧的红边停在屏幕上
		if _was_playing:
			_was_playing = false
			queue_redraw()
		return
	_was_playing = true
	_acc += delta
	if _acc >= REDRAW_INTERVAL:
		_acc = 0.0
		queue_redraw()


func _draw() -> void:
	if game == null or not bool(game.is_playing()):
		return
	var player = game.player
	if player == null or game.camera == null:
		return
	var half := size * 0.5
	var c: Vector2 = game.camera.get_screen_center_position()
	# 四条边各收一组 [沿边位置 0..1, 强度]，边上位置是"敌人在屏幕上的投影"
	var sides := [[], [], [], []]
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e):
			continue
		var rel: Vector2 = e.global_position - c
		var nx := absf(rel.x) / maxf(half.x, 1.0)
		var ny := absf(rel.y) / maxf(half.y, 1.0)
		if nx <= 1.0 and ny <= 1.0:
			continue                      # 在视野里：不用提示，玩家看得见
		var beyond := (maxf(nx, ny) - 1.0) * (half.x if nx >= ny else half.y)
		var w := clampf(1.0 - beyond / FADE_DIST, 0.0, 1.0)
		if w <= 0.05:
			continue
		var side := 0
		var t := 0.0
		if nx >= ny:
			side = 3 if rel.x > 0.0 else 2
			t = clampf((rel.y + half.y) / maxf(half.y * 2.0, 1.0), 0.0, 1.0)
		else:
			side = 1 if rel.y > 0.0 else 0
			t = clampf((rel.x + half.x) / maxf(half.x * 2.0, 1.0), 0.0, 1.0)
		sides[side].append([t, w])

	var pulse := 0.84 + 0.16 * sin(_time * 5.0)
	for side in 4:
		var arr: Array = sides[side]
		var n := mini(arr.size(), 16)
		for i in n:
			_draw_strip(int(side), float(arr[i][0]), (0.18 + 0.42 * float(arr[i][1])) * pulse)


## 一条"从屏幕边缘往里淡出"的红条：三层不同厚度/透明度叠出类似辉光的效果
## （_draw 没有模糊，堆三层是最便宜的假辉光，也和整体扁平矢量风格一致）。
func _draw_strip(side: int, t: float, a: float) -> void:
	var col := Color(1.0, 0.32, 0.30)
	var t0 := 6.0
	var t1 := 15.0
	var t2 := 28.0
	var a0 := a
	var a1 := a * 0.42
	var a2 := a * 0.16
	var x := t * size.x - STRIP_LEN * 0.5
	var y := t * size.y - STRIP_LEN * 0.5
	var c0 := Color(col.r, col.g, col.b, a0)
	var c1 := Color(col.r, col.g, col.b, a1)
	var c2 := Color(col.r, col.g, col.b, a2)
	match side:
		0:      # 上
			draw_rect(Rect2(Vector2(x, 0.0), Vector2(STRIP_LEN, t0)), c0)
			draw_rect(Rect2(Vector2(x, 0.0), Vector2(STRIP_LEN, t1)), c1)
			draw_rect(Rect2(Vector2(x, 0.0), Vector2(STRIP_LEN, t2)), c2)
		1:      # 下
			draw_rect(Rect2(Vector2(x, size.y - t0), Vector2(STRIP_LEN, t0)), c0)
			draw_rect(Rect2(Vector2(x, size.y - t1), Vector2(STRIP_LEN, t1)), c1)
			draw_rect(Rect2(Vector2(x, size.y - t2), Vector2(STRIP_LEN, t2)), c2)
		2:      # 左
			draw_rect(Rect2(Vector2(0.0, y), Vector2(t0, STRIP_LEN)), c0)
			draw_rect(Rect2(Vector2(0.0, y), Vector2(t1, STRIP_LEN)), c1)
			draw_rect(Rect2(Vector2(0.0, y), Vector2(t2, STRIP_LEN)), c2)
		_:      # 右
			draw_rect(Rect2(Vector2(size.x - t0, y), Vector2(t0, STRIP_LEN)), c0)
			draw_rect(Rect2(Vector2(size.x - t1, y), Vector2(t1, STRIP_LEN)), c1)
			draw_rect(Rect2(Vector2(size.x - t2, y), Vector2(t2, STRIP_LEN)), c2)