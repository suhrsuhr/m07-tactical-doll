class_name TDTitleArt
extends Control
## 标题页右侧的角色展示：不用外部插画，角色就是 game/art/player.png。
## 画面由"档案卡 + 瞄准框 + 大号编号 + 角色"组成，和左侧任务面板共用青 / 金两色。

const PORTRAIT := preload("res://art/player.png")
const CYAN := Color("79dce8")
const GOLD := Color("f2ce7b")
const INK := Color("0a101b")

var _font: Font


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func _line(a: Vector2, b: Vector2, c: Color, w: float = 1.0) -> void:
	draw_line(a, b, c, w, true)


func _draw() -> void:
	if _font == null:
		return
	# 右侧一块不切边的展示台：左侧留斜口，避免变成第二张同样大的设置面板。
	var panel := PackedVector2Array([
		Vector2(40, 20), Vector2(468, 20), Vector2(468, 500),
		Vector2(126, 500), Vector2(40, 414),
	])
	draw_colored_polygon(panel, Color(0.035, 0.065, 0.10, 0.84))
	_line(panel[0], panel[1], Color(CYAN, 0.42), 1.5)
	_line(panel[1], panel[2], Color(CYAN, 0.22), 1.5)
	_line(panel[3], panel[4], Color(CYAN, 0.42), 1.5)
	_line(panel[4], panel[0], Color(CYAN, 0.22), 1.5)

	# 背景标尺和巨大的编号。低对比，只负责给角色一个"空间"，不和角色争焦点。
	for y in range(62, 450, 24):
		_line(Vector2(62, y), Vector2(74, y), Color(0.42, 0.70, 0.78, 0.18))
	for x in range(100, 452, 40):
		_line(Vector2(x, 36), Vector2(x, 44), Color(0.42, 0.70, 0.78, 0.18))
	draw_string(_font, Vector2(84, 330), "07", HORIZONTAL_ALIGNMENT_LEFT, -1, 220,
		Color(0.30, 0.55, 0.65, 0.105))
	draw_string(_font, Vector2(66, 62), "TACTICAL DOLL / FIELD UNIT",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(CYAN, 0.82))

	# 角色背后的同心瞄准环与刻线。断环比完整圆更轻，不像把角色框在按钮里。
	var center := Vector2(268, 242)
	for r in [154.0, 166.0]:
		for j in 4:
			var a := float(j) * PI * 0.5 + 0.12
			draw_arc(center, r, a, a + 0.92, 24, Color(CYAN, 0.20), 1.2, true)
	for j in 12:
		var a := TAU * float(j) / 12.0
		var d := Vector2.from_angle(a)
		_line(center + d * 174.0, center + d * 182.0, Color(CYAN, 0.35))
	# 两条很淡的扫描线，给大块透明区域一点节奏。
	for y in [118.0, 366.0]:
		_line(Vector2(100, y), Vector2(430, y), Color(CYAN, 0.11))

	# 接触影 + 角色。放大的不是另一张人设，确保标题和局内是同一个角色。
	draw_circle(Vector2(272, 411), 66.0, Color(0.0, 0.0, 0.0, 0.26))
	draw_texture_rect(PORTRAIT, Rect2(120, 70, 304, 304), false,
		Color(0.10, 0.32, 0.42, 0.45))
	draw_texture_rect(PORTRAIT, Rect2(112, 62, 304, 304), false)

	# 四个角的对焦括号 + 一条身份色。
	var frame := Rect2(96, 48, 336, 340)
	for p in [frame.position, Vector2(frame.end.x, frame.position.y),
			Vector2(frame.position.x, frame.end.y), frame.end]:
		var sx := 1.0 if p.x == frame.position.x else -1.0
		var sy := 1.0 if p.y == frame.position.y else -1.0
		_line(p, p + Vector2(sx * 22, 0), Color(GOLD, 0.70), 2.0)
		_line(p, p + Vector2(0, sy * 22), Color(GOLD, 0.70), 2.0)
	draw_rect(Rect2(94, 404, 5, 48), Color("e95b73"))
	draw_string(_font, Vector2(116, 432), "M-07「短剑」", HORIZONTAL_ALIGNMENT_LEFT,
		-1, 27, Color("f5e7c4"))
	draw_string(_font, Vector2(118, 458), "WHITE COMET  /  SURVIVAL PROTOCOL",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.56, 0.68, 0.77))
	_line(Vector2(94, 478), Vector2(438, 478), Color(GOLD, 0.30))
	draw_string(_font, Vector2(94, 496), "●  UNIT ONLINE", HORIZONTAL_ALIGNMENT_LEFT,
		-1, 12, Color("82e6bd"))
	draw_string(_font, Vector2(314, 496), "SIGNAL  98%", HORIZONTAL_ALIGNMENT_LEFT,
		-1, 11, Color(CYAN, 0.75))