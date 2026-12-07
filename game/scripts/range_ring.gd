class_name TDRangeRing
extends Node2D
## 战场上的射程圈：以玩家为圆心，画出手上最远那把枪的射程。
##
## 为什么平时也画：射程是个"看不见"的属性，玩家只能靠感觉猜"我能不能打到它"。
## 一条很淡的虚线圆把它变成看得见的东西——子弹飞满这个圈就会消失（追踪弹除外），
## 所以这个圈同时也是"子弹的边界"。
##
## 只负责看，不参与任何判定：它不挡子弹、不挡敌人、不改任何状态。
## 节点顺序在 main.tscn 里排在 Arena 之后、玩家/敌人之前，所以压在地形上、角色下。

const DASH_SEGS := 84
const ON := 0.58          # 每段里"实线"占的比例
const ALPHA := 0.26       # 太淡了等于没画（0.15 时实测只在像素差 +10 上下）

var game = null


func setup(g) -> void:
	game = g


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if game == null or game.player == null:
		return
	var r := 0.0
	if game.player.weapons.size() > 0:
		r = game.player.max_range()
	if r <= 1.0:
		return
	var c: Vector2 = game.player.global_position
	var step := TAU / float(DASH_SEGS)
	var col := Color(0.55, 0.90, 1.0, ALPHA)
	for i in DASH_SEGS:
		if i % 3 == 0:
			continue                      # 每三段空一段，看起来是断续的
		draw_arc(c, r, step * float(i), step * float(i + ON), 6, col, 1.8, true)