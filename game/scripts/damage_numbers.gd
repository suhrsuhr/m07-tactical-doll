class_name TDDamageNumbers
extends Node2D
## 伤害飘字。
##
## 三个设计决定：
##   1. **不是 CanvasLayer，是 Node2D**：数字放在世界坐标里，敌人往后闪它就跟着走；
##      镜头抖动的时候数字也跟着抖 —— 抖的是"这一下打中了"，不是"屏幕在抖"。
##   2. **用 _draw() 自己画，不用 Label 节点**：一场 5 分钟要出几千个数字，
##      Label 节点创建/回收的开销和排版开销都白给；draw_string 一次就画完。
##   3. **有上限**（MAX_ITEMS）：超了就丢最早的那个。SMG 一秒钟能打二十下，
##      不设上限的话满屏数字，"看得清"这件事就没了。
##
## 合并显示（0.12 秒内的多次命中合成一个数）在 enemy.gd 里做，不在这里：
## 只有敌人自己知道"这几下是打在我身上的"。

const MAX_ITEMS := 40
const TTL := 0.66
const RISE := 96.0            # 起跳速度（px/s）
const GRAVITY := 190.0        # 轻微下落，数字是抛物线不是匀速上升
const FADE_TAIL := 0.26       # 最后这段时间淡出

var _items: Array = []
var _font: Font
var game = null            # TDGame：战场冻结（暂停 / 三选一 / 设置 / 结算）时飘字也要停


func _ready() -> void:
	z_index = 60
	_font = ThemeDB.fallback_font


## 打出一串数字。amount 已经算好（累加过的总和），crit 决定颜色和字号。
func pop(world_pos: Vector2, amount: float, crit: bool) -> void:
	var shown := int(round(amount))
	if shown <= 0:
		return
	if _items.size() >= MAX_ITEMS:
		_items.pop_front()
	_items.append({
		"pos": world_pos + Vector2(randf_range(-7.0, 7.0), 0.0),
		"vel": Vector2(randf_range(-26.0, 26.0), -RISE * (1.12 if crit else 1.0)),
		"life": TTL,
		"text": str(shown),
		"crit": crit,
	})


func _process(delta: float) -> void:
	# 冻结态里数字不许继续飘：整个战场都停了，数字还在动就显得"没停干净"
	if game != null and not game.is_playing():
		return
	if _items.is_empty():
		return
	var keep: Array = []
	for it in _items:
		var life: float = float(it["life"]) - delta
		if life <= 0.0:
			continue
		it["life"] = life
		var v: Vector2 = it["vel"]
		v.y += GRAVITY * delta
		v.x *= 0.94                     # 横向迅速收敛，纵向才是主运动
		it["vel"] = v
		it["pos"] = it["pos"] + v * delta
		keep.append(it)
	_items = keep
	queue_redraw()


func _draw() -> void:
	if _font == null:
		return
	for it in _items:
		var life: float = float(it["life"])
		var a: float = clampf(life / FADE_TAIL, 0.0, 1.0)
		var crit: bool = it["crit"]
		# 弹出：暴击的头 0.12 秒放大到 1.35 倍再落回 1.0
		var age: float = TTL - life
		var pop_k := 1.0
		if crit and age < 0.12:
			pop_k = 1.0 + 0.35 * (1.0 - age / 0.12)
		var fs := int(round((19.0 if crit else 14.0) * pop_k))
		var text: String = it["text"]
		var col := Color(1.0, 0.86, 0.36, a) if crit else Color(0.97, 0.97, 1.0, a)
		var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x
		var p: Vector2 = it["pos"] - Vector2(w * 0.5, 0.0)
		# 先描黑边再画字：战场底色从地面到火光什么都有，不描边会糊
		draw_string_outline(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs,
			maxi(3, int(fs * 0.22)), Color(0.02, 0.02, 0.03, a * 0.85))
		draw_string(_font, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs, col)


## 换成弹药清屏 / 重开时，把没飘完的旧数字清掉（免得新一局里飘着上一局的数）
func clear_all() -> void:
	if _items.is_empty():
		return
	_items.clear()
	queue_redraw()


func count() -> int:
	return _items.size()