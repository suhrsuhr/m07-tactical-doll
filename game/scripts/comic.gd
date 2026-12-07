class_name TDComic
extends CanvasLayer
## 剧情漫画：开场四页 + 两种结局各两页。播完接"选主武器"或"结算页"。
##
## 三个决定：
##   1. **图里不烤字**。插画由 `.tools/gen_comic.py` 生成，文字全在引擎里排——
##      改一句台词不用重出图，字号也不会被缩放糊掉（图片是 JPG，字烤进去会带毛边）。
##   2. **它是一层独立的 CanvasLayer**，盖住战场和 HUD；状态机只需要多认 intro / outro，
##      其余实体照旧被 is_playing() 冻着。
##   3. **开场一次启动只播一次**（game.gd 里的内存标记）。5 分钟一局，重开还看四页会很烦；
##      但标题界面的"剧情回顾"随时能再看，所以没写进存档——重开游戏又会有。
##      结局不设这个限制：那是这一局的收尾，每局都该有。
##
## 交互：空格 / 回车 / 左键 = 下一页；ESC = 跳过整段；右下角按钮 = 跳过。

signal finished(mode: String)

## 每页：art 图、tag 章节标题、cap 旁白、radio 通讯（空则不出框）、
## holo 腕上倒计时（holo_at 是它的位置）、sfx 拟声词、sound 进这页时放的音
const INTRO := [
	{
		"art": "res://art/comic_1.jpg",
		"tag": "01 · 序章「五分钟」",
		"cap": "编号 07 的战术人形，去坠落区回收一支失联小队。\n她把脚搭在仪表盘上，哼着歌。",
	},
	{
		"art": "res://art/comic_2.jpg",
		"tag": "02 · 被击落",
		"cap": "第二句还没哼完，右舷先亮了。\n然后整片天都被撕开。",
		"sfx": "轰——！！",
		"sfx_at": Vector2(760, 150),
		"sfx_rot": -7.0,
		"sfx_size": 58,
		"sound": "boom",
	},
	{
		"art": "res://art/comic_3.jpg",
		"tag": "03 · 舱体还在",
		"cap": "坠毁。左臂报废，胸腔里断了两根支架。",
		"radio": "「M-07？听到请回答。」\n「武器在，强化剂也在，都是你的。\n强化剂是实验型——打进去变成什么，看运气。」\n「撑住五分钟。支援已经出发。」",
		"holo": "05:00",
		"sound": "radio",
	},
	{
		"art": "res://art/comic_4.jpg",
		"tag": "04 · 包围",
		"cap": "但它们先到了。",
	},
]

## 结局：活满 5 分钟
const OUTRO_WIN := [
	{
		"art": "res://art/comic_win_1.jpg",
		"tag": "终章 · 五分钟到了",
		"cap": "五分钟到了。\n天上一道光压下来，把怪物照得发白。",
		"holo": "00:00",
		"holo_at": Vector2(470, 458),
	},
	{
		"art": "res://art/comic_win_2.jpg",
		"tag": "终章 · 回收完毕",
		"cap": "「M-07，回收完毕。」\n她没回答——先睡着了。",
		"sound": "radio",
	},
]

## 结局：倒下（腕上那个剩余时间由 game.gd 按这一局的真实数字填进去）
const OUTRO_LOSE := [
	{
		"art": "res://art/comic_lose_1.jpg",
		"tag": "终章 · 听不见了",
		"cap": "通讯器里还有人在喊。\n她已经听不见了。",
		"holo": "00:00",
		"holo_at": Vector2(404, 458),
	},
	{
		"art": "res://art/comic_lose_2.jpg",
		"tag": "终章 · 未回收",
		"cap": "「M-07？M-07，回答。」\n信号中断。",
		"sound": "radio",
	},
]

var _pages: Array = INTRO
var _mode := "start"
var _idx := -1
var _busy := false
var _closed := false


func _ready() -> void:
	visible = false
	$Page.pivot_offset = Vector2(640, 360)
	$Skip.pressed.connect(_close)


## game.gd 调这个。pages 决定播哪一组；mode 决定放完去哪：
## start = 进选武器 / title = 回标题 / end = 进结算
func start(pages: Array, mode: String) -> void:
	_pages = pages
	_mode = mode
	_idx = -1
	_busy = false
	_closed = false
	visible = true
	$Skip.text = "跳过（ESC）" if mode == "end" else "跳过剧情（ESC）"
	# 开场第 1 页的哼歌：等被击落时才掐掉。结局不放哼歌。
	if mode != "end":
		Sfx.play_loop("hum")
	_render()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	# ESC = 整段跳过
	if event.is_action_pressed("pause"):
		get_viewport().set_input_as_handled()
		_close()
		return
	var go := event.is_action_pressed("dash") or event.is_action_pressed("ui_accept")
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			go = true
	if go and not _busy and event.is_pressed():
		get_viewport().set_input_as_handled()
		_render()


## 翻到下一页（越界就收尾）。_busy 挡 0.2 秒，防止一顿连点直接跳过两页
func _render() -> void:
	_idx += 1
	if _idx >= _pages.size():
		_close()
		return
	var p: Dictionary = _pages[_idx]
	print(">>> COMIC ", _idx + 1, "/", _pages.size(), " ", String(p.get("tag", "")))
	$Page.texture = load(String(p["art"]))

	# 翻页：淡入 + 轻微推近，比硬切像在翻页
	$Page.modulate.a = 0.0
	$Page.scale = Vector2(1.03, 1.03)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property($Page, "modulate:a", 1.0, 0.22)
	tw.tween_property($Page, "scale", Vector2.ONE, 0.30)
	if not _busy:
		_busy = true
		get_tree().create_timer(0.2).timeout.connect(func(): _busy = false)

	$CapPanel/CapTag.text = String(p.get("tag", ""))
	$CapPanel/CapText.text = String(p.get("cap", ""))
	$PageNo.text = "%02d / %02d" % [_idx + 1, _pages.size()]

	var radio := String(p.get("radio", ""))
	$RadioPanel.visible = radio != ""
	$RadioPanel/RadioText.text = radio

	var holo := String(p.get("holo", ""))
	$Holo.visible = holo != ""
	$Holo.text = holo
	if $Holo.visible:
		var hp: Vector2 = p.get("holo_at", Vector2(444, 452))
		$Holo.position = hp
		$Holo.size = Vector2(94, 44)

	var sfx := String(p.get("sfx", ""))
	$Sfx.visible = sfx != ""
	if $Sfx.visible:
		$Sfx.text = sfx
		$Sfx.size = Vector2(520, 96)
		$Sfx.position = (p.get("sfx_at", Vector2(640, 200)) as Vector2) - Vector2(260, 48)
		$Sfx.pivot_offset = Vector2(260, 48)
		$Sfx.rotation_degrees = float(p.get("sfx_rot", 0.0))
		$Sfx.add_theme_font_size_override("font_size", int(p.get("sfx_size", 54)))

	var last := _idx == _pages.size() - 1
	if last and _mode == "end":
		$Hint.text = "空格 / 左键　进入结算"
	elif last:
		$Hint.text = "空格 / 左键　进入战场"
	elif _mode == "end":
		$Hint.text = "空格 / 左键　继续　·　ESC 跳过"
	else:
		$Hint.text = "空格 / 左键　继续　·　ESC 跳过剧情"

	match String(p.get("sound", "")):
		"boom":
			Sfx.stop_loop("hum")                   # 哼歌被这一下打断
			Sfx.play("boom")
			_flash(Color(1.0, 0.94, 0.82), 0.55, 0.22)
		"radio":
			get_tree().create_timer(0.4).timeout.connect(func(): Sfx.play("radio"))


func _flash(col: Color, a: float, dur: float) -> void:
	$Flash.color = Color(col.r, col.g, col.b, a)
	create_tween().tween_property($Flash, "color:a", 0.0, dur)


func _close() -> void:
	if _closed:
		return              # 同一帧里 ESC 和按钮都被点到时，别把 finished 发两次
	_closed = true
	print(">>> COMIC_END mode=", _mode, " at_page=", _idx + 1)
	Sfx.stop_loop("hum")
	visible = false
	$Page.texture = null
	finished.emit(_mode)