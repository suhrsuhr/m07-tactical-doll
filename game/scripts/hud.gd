extends CanvasLayer
## 局内 UI：只负责显示，不保存任何游戏状态（状态都在 game.gd 里）。

var game = null
var _choices: Array = []
var _ach_queue: Array = []      # 成就提示排队：同时解锁两条时一条一条弹
var _ach_playing := false
var _ach_cells: Array = []      # 成就一览的格子（两列 × 6 行，内容在代码里生成）
var _tip_tween: Tween = null    # 底部提示条的淡出动画（同类提示直接顶掉旧的）
var _title_art: Control = null

const UI_CYAN := Color("79dce8")
const UI_GOLD := Color("f2ce7b")
const UI_TEXT := Color("e5edf5")


func setup(g) -> void:
	game = g
	($Minimap as Control).game = g
	($ThreatHint as Control).game = g


func _ready() -> void:
	$UpgradePanel.visible = false
	$DeathPanel.visible = false
	$PausePanel.visible = false
	$TitleDim.visible = false
	$TitleCard.visible = false
	$Tip.visible = false
	$Controls.visible = false        # 标题界面自带操作说明，别让底部那块叠上来
	for i in 3:
		var b := get_node("UpgradePanel/Opt%d" % (i + 1)) as Button
		b.pressed.connect(_on_option.bind(i))
		# 鼠标移上去 / 键盘 Tab 聚焦到这张卡：让左下角小地图画出它的射程
		b.mouse_entered.connect(_on_option_hover.bind(i, true))
		b.mouse_exited.connect(_on_option_hover.bind(i, false))
		b.focus_entered.connect(_on_option_hover.bind(i, true))
		b.focus_exited.connect(_on_option_hover.bind(i, false))
		var d := get_node("TitleCard/Diff%d" % (i + 1)) as Button
		d.pressed.connect(_on_difficulty.bind(i))
	($UpgradePanel/Refresh as Button).pressed.connect(_on_refresh_pressed)
	for i in 3:
		_style_button(get_node("UpgradePanel/Opt%d" % (i + 1)) as Button)
	_style_button($UpgradePanel/Refresh)
	($TitleCard/Start as Button).pressed.connect(_on_start)
	($TitleCard/Story as Button).pressed.connect(_on_story)
	($TitleCard/Ach as Button).pressed.connect(_on_ach_button)
	_build_ach_grid()
	_build_ach_wheel()
	_build_codex()
	_add_vignette()
	_build_settings()
	_add_settings_entries()
	_build_title_presentation()
	_polish_hud()
	set_hud_visible(false)           # 所有视觉节点建完后再统一隐藏


## 视觉样式集中在这里：同一套青 / 金 / 米白，不再让每个按钮各用一套灰。
func _ui_box(bg: Color, border: Color, accent_side: bool = false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.corner_radius_top_left = 6
	s.corner_radius_top_right = 6
	s.corner_radius_bottom_left = 6
	s.corner_radius_bottom_right = 6
	if accent_side:
		s.border_width_left = 3
	else:
		s.set_border_width_all(1)
	s.content_margin_left = 12.0
	s.content_margin_right = 12.0
	return s


func _style_button(b: Button, accent: Color = UI_CYAN, primary: bool = false) -> void:
	var bg := Color("111b2a")
	if primary:
		bg = Color("302716")
	b.add_theme_stylebox_override("normal", _ui_box(bg, Color(accent, 0.72 if primary else 0.32), primary))
	b.add_theme_stylebox_override("hover", _ui_box(bg.lightened(0.10), Color(accent, 0.95), primary))
	b.add_theme_stylebox_override("pressed", _ui_box(bg.darkened(0.08), accent, primary))
	b.add_theme_stylebox_override("focus", _ui_box(Color(0, 0, 0, 0), Color(accent, 0.90)))
	b.add_theme_color_override("font_color", Color("fff0c9") if primary else UI_TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _rect(c: Control, x: float, y: float, w: float, h: float) -> void:
	c.offset_left = x
	c.offset_top = y
	c.offset_right = x + w
	c.offset_bottom = y + h


## 标题页重排为"左任务卡 + 右角色档案"。只改布局与绘制，按钮信号和流程保持原样。
func _build_title_presentation() -> void:
	var card := $TitleCard as Panel
	_rect(card, 64, 76, 640, 544)
	var ps := _ui_box(Color(0.028, 0.045, 0.072, 0.97), Color(UI_GOLD, 0.52))
	ps.corner_radius_top_left = 10
	ps.corner_radius_top_right = 10
	ps.corner_radius_bottom_left = 10
	ps.corner_radius_bottom_right = 10
	ps.border_width_top = 3
	ps.shadow_color = Color(0, 0, 0, 0.48)
	ps.shadow_size = 18
	ps.shadow_offset = Vector2(0, 8)
	card.add_theme_stylebox_override("panel", ps)

	_title_art = TDTitleArt.new()
	_title_art.name = "TitleArt"
	_title_art.position = Vector2(744, 76)
	_title_art.size = Vector2(508, 520)
	_title_art.visible = false
	add_child(_title_art)
	move_child(_title_art, card.get_index())   # 在压暗层之上、标题卡之下

	var eyebrow := Label.new()
	eyebrow.text = "M-07  //  TACTICAL SURVIVAL PROTOCOL"
	eyebrow.add_theme_font_size_override("font_size", 11)
	eyebrow.add_theme_color_override("font_color", UI_CYAN)
	card.add_child(eyebrow)
	_rect(eyebrow, 42, 14, 570, 22)

	_rect($TitleCard/Title, 40, 38, 580, 52)
	$TitleCard/Title.add_theme_font_size_override("font_size", 42)
	$TitleCard/Title.add_theme_color_override("font_color", Color("ffe7ad"))
	_rect($TitleCard/Sub, 42, 94, 576, 26)
	$TitleCard/Sub.add_theme_font_size_override("font_size", 14)
	$TitleCard/Sub.add_theme_color_override("font_color", Color("9fb5c8"))
	_rect($TitleCard/Rule, 40, 130, 580, 1)
	_rect($TitleCard/SecLabel, 40, 140, 250, 28)
	$TitleCard/SecLabel.add_theme_font_size_override("font_size", 15)
	_rect($TitleCard/Best, 320, 144, 300, 22)
	$TitleCard/Best.add_theme_font_size_override("font_size", 12)
	$TitleCard/Best.add_theme_color_override("font_color", Color("8fa5b9"))
	for i in 3:
		var d := get_node("TitleCard/Diff%d" % (i + 1)) as Button
		_rect(d, 40 + i * 197, 176, 186, 48)
		d.add_theme_font_size_override("font_size", 18)
		_style_button(d)
	_rect($TitleCard/DiffDesc, 40, 232, 580, 38)
	$TitleCard/DiffDesc.add_theme_font_size_override("font_size", 13)
	_rect($TitleCard/Start, 40, 284, 360, 62)
	$TitleCard/Start.add_theme_font_size_override("font_size", 24)
	_style_button($TitleCard/Start, UI_GOLD, true)
	_rect($TitleCard/Story, 412, 284, 208, 62)
	$TitleCard/Story.add_theme_font_size_override("font_size", 16)
	_style_button($TitleCard/Story)
	_rect($TitleCard/Ach, 40, 360, 180, 42)
	_rect(get_node("TitleCard/SettingsButton") as Control, 230, 360, 180, 42)
	_rect(get_node("TitleCard/CodexButton") as Control, 420, 360, 200, 42)
	for path in ["Ach", "SettingsButton", "CodexButton"]:
		var b := get_node("TitleCard/" + path) as Button
		b.add_theme_font_size_override("font_size", 15)
		_style_button(b)
	_rect($TitleCard/Hints, 40, 420, 580, 70)
	$TitleCard/Hints.add_theme_font_size_override("font_size", 12)
	$TitleCard/Hints.add_theme_color_override("font_color", Color("a0b2c4"))
	_rect($TitleCard/Footer, 40, 500, 580, 24)
	$TitleCard/Footer.add_theme_font_size_override("font_size", 11)
	$TitleCard/Footer.add_theme_color_override("font_color", Color("6f879d"))


func _bar(path: String, fill: Color, border: Color) -> void:
	var b := get_node(path) as ProgressBar
	b.add_theme_stylebox_override("background", _ui_box(Color("0b1320"), border))
	b.add_theme_stylebox_override("fill", _ui_box(fill, Color(fill, 0.75)))


func _panel_chrome(path: String, accent: Color) -> void:
	var p := get_node(path) as Panel
	var s := _ui_box(Color(0.035, 0.055, 0.085, 0.97), Color(accent, 0.48))
	s.border_width_top = 3
	s.shadow_color = Color(0, 0, 0, 0.42)
	s.shadow_size = 16
	s.shadow_offset = Vector2(0, 7)
	p.add_theme_stylebox_override("panel", s)


## 战斗 HUD：统一条形材质与文字阴影。血条 / 时间区域不再加整块底板，
## 让战场尽量露出来；条形自身保留细边，文字带 1 px 阴影，复杂地形上也读得清。
func _polish_hud() -> void:
	_panel_chrome("UpgradePanel", UI_CYAN)
	_panel_chrome("DeathPanel", Color("d96878"))
	_panel_chrome("AchPanel", UI_GOLD)
	# 图鉴 / 设置在 AchPanel 换肤前已经建好，这里同步一次，避免同一游戏出现两代面板。
	if _cdx_panel != null:
		_cdx_panel.add_theme_stylebox_override("panel", ($AchPanel as Panel).get_theme_stylebox("panel"))
	if _set_panel != null:
		_set_panel.add_theme_stylebox_override("panel", ($AchPanel as Panel).get_theme_stylebox("panel"))
	_bar("HPBar", Color("c95163"), Color("56333f"))
	_bar("XPBar", Color("4faebf"), Color("294b5c"))
	_bar("DashBar", Color("65c99a"), Color("294b42"))
	_bar("TimeBar", Color("d6ad5c"), Color("55462b"))
	for path in ["HPLabel", "LevelLabel", "TimeLabel", "KillsLabel", "DashLabel",
			"SurgeLabel", "AegisLabel"]:
		var l := get_node(path) as Label
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("shadow_offset_x", 1)
		l.add_theme_constant_override("shadow_offset_y", 1)
	$HPLabel.add_theme_color_override("font_color", UI_TEXT)
	$LevelLabel.add_theme_color_override("font_color", UI_CYAN)
	$TimeLabel.add_theme_color_override("font_color", Color("ffe7ad"))
	$KillsLabel.add_theme_color_override("font_color", Color("b7c7d8"))


## 标题界面第二排的三个入口：成就（H）/ 设置（O）/ 图鉴（C）。
## 原来这一排只有"成就一览"，右侧挂着"历史最佳"；加两个按钮之后放不下，
## 所以把历史最佳挪到下面一行（y426），三个按钮各占 176 / 176 / 176 px。
func _add_settings_entries() -> void:
	var ach := $TitleCard/Ach as Button
	ach.offset_right = 236.0
	var tb := Button.new()
	tb.name = "SettingsButton"
	tb.text = "设置（O）"
	tb.offset_left = 244.0
	tb.offset_top = 378.0
	tb.offset_right = 420.0
	tb.offset_bottom = 418.0
	tb.add_theme_font_size_override("font_size", 16)
	tb.pressed.connect(_on_settings_pressed)
	($TitleCard as Control).add_child(tb)

	var cb := Button.new()
	cb.name = "CodexButton"
	cb.text = "图鉴（C）"
	cb.offset_left = 428.0
	cb.offset_top = 378.0
	cb.offset_right = 604.0
	cb.offset_bottom = 418.0
	cb.add_theme_font_size_override("font_size", 16)
	cb.pressed.connect(_on_codex_pressed)
	($TitleCard as Control).add_child(cb)

	var best := $TitleCard/Best as Label
	# 第二排被三个按钮占满，历史最佳挪到"选择难度"那一行的右侧：
	# 那里本来就空着 340 px，右对齐刚好，也不会压到下面的操作说明（它从 y432 开始）
	best.offset_left = 380.0
	best.offset_top = 158.0
	best.offset_right = 720.0
	best.offset_bottom = 182.0
	best.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	best.add_theme_font_size_override("font_size", 13)

	var pb := Button.new()
	pb.text = "设置（O）"
	pb.offset_left = 36.0
	pb.offset_top = 254.0
	pb.offset_right = 200.0
	pb.offset_bottom = 292.0
	pb.add_theme_font_size_override("font_size", 14)
	_style_button(pb)
	pb.pressed.connect(_on_settings_pressed)
	($PausePanel as Control).add_child(pb)


func _on_settings_pressed() -> void:
	if game != null:
		game.open_settings()


func _on_codex_pressed() -> void:
	if game != null:
		game.toggle_codex()


## 全屏暗角：一张径向渐变，垫在 HUD 最底层（所有面板/血条/提示的下方）。
## 只压画面四角、不碰 UI，所以读数字一点都不受影响；
## 但整个世界立刻"收"进画面里——这是最便宜的一张"镜头感"。
## 用 GradientTexture2D 现生成，不额外加素材文件。
func _add_vignette() -> void:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.52, 1.0])
	g.colors = PackedColorArray([
		Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.06), Color(0, 0, 0, 0.62)])
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 1.0)
	tex.width = 256
	tex.height = 144
	var tr := TextureRect.new()
	tr.name = "Vignette"
	tr.texture = tex
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(tr)
	move_child(tr, 0)


# ---------------- 设置面板（O 键 / 标题与暂停里的按钮） ----------------
##
## 整个面板在代码里搭：hud.tscn 里已经有 5 个面板，再加一个会让场景文件越来越难读；
## 而设置就是"三根滑条 + 两个开关"，代码里 40 行能写完，还顺手复用了成就面板的底样式。

var _set_panel: Panel
var _set_dim: ColorRect
var _set_sliders := {}          # id -> HSlider
var _set_vals := {}             # id -> Label（右侧百分比）
var _set_toggles := {}          # id -> Button
var _set_sync := false          # 程序写 value 时不要回头触发保存


func _build_settings() -> void:
	# 先铺一层全屏压暗：设置是模态的，后面那层（标题 / 暂停 / 战场）要明显退到后面去
	var dim := ColorRect.new()
	dim.name = "SettingsDim"
	dim.visible = false
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)
	_set_dim = dim

	var p := Panel.new()
	p.name = "SettingsPanel"
	p.visible = false
	p.position = Vector2(370.0, 140.0)
	p.size = Vector2(540.0, 430.0)
	var style := ($AchPanel as Panel).get_theme_stylebox("panel")
	if style != null:
		p.add_theme_stylebox_override("panel", style)
	add_child(p)
	_set_panel = p

	var title := Label.new()
	title.text = "设置"
	title.position = Vector2(28.0, 16.0)
	title.size = Vector2(200.0, 36.0)
	title.add_theme_font_size_override("font_size", 22)
	p.add_child(title)

	var rule := ColorRect.new()
	rule.position = Vector2(28.0, 56.0)
	rule.size = Vector2(484.0, 1.0)
	rule.color = Color(1.0, 0.83, 0.37, 0.28)
	p.add_child(rule)

	var rows := [["master", "主音量"], ["music", "音乐"], ["sfx", "音效"], ["ambient", "环境音"]]
	var y := 82.0
	for row in rows:
		var id := String(row[0])
		var lab := Label.new()
		lab.text = String(row[1])
		lab.position = Vector2(32.0, y)
		lab.size = Vector2(110.0, 26.0)
		lab.add_theme_font_size_override("font_size", 16)
		p.add_child(lab)

		var sl := HSlider.new()
		sl.position = Vector2(150.0, y + 2.0)
		sl.size = Vector2(300.0, 22.0)
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.05
		sl.value = 1.0
		sl.value_changed.connect(_on_set_volume.bind(id))
		p.add_child(sl)
		_set_sliders[id] = sl

		var val := Label.new()
		val.text = "100%"
		val.position = Vector2(462.0, y)
		val.size = Vector2(56.0, 26.0)
		val.add_theme_font_size_override("font_size", 14)
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		p.add_child(val)
		_set_vals[id] = val
		y += 44.0

	y += 8.0
	for row in [["shake", "屏幕震动"], ["fullscreen", "全屏"]]:
		var id := String(row[0])
		var b := Button.new()
		b.text = String(row[1])
		b.position = Vector2(150.0, y)
		b.size = Vector2(300.0, 34.0)
		b.add_theme_font_size_override("font_size", 15)
		b.pressed.connect(_on_set_toggle.bind(id))
		p.add_child(b)
		_set_toggles[id] = b
		y += 44.0

	var foot := Label.new()
	foot.text = "O / ESC 关闭　·　设置会写进存档"
	foot.position = Vector2(32.0, 380.0)
	foot.size = Vector2(480.0, 24.0)
	foot.add_theme_font_size_override("font_size", 12)
	foot.add_theme_color_override("font_color", Color(0.45, 0.49, 0.57))
	p.add_child(foot)


func _on_set_volume(v: float, id: String) -> void:
	if _set_sync:
		return
	if _set_vals.has(id):
		(_set_vals[id] as Label).text = "%d%%" % int(round(v * 100.0))
	if game != null:
		game.on_settings_volume(id, v)


func _on_set_toggle(id: String) -> void:
	if game != null:
		game.on_settings_toggle(id)


func show_settings(master: float, music: float, sfx: float, ambient: float,
		shake: bool, full: bool) -> void:
	_set_dim.visible = true
	_set_panel.visible = true
	refresh_settings(master, music, sfx, ambient, shake, full)
	(_set_panel as Panel).move_to_front()


## 把数据倒回控件（打开面板、读档、切换开关之后都走这里，保证界面和实际值一致）
func refresh_settings(master: float, music: float, sfx: float, ambient: float,
		shake: bool, full: bool) -> void:
	_set_sync = true
	var vols := {"master": master, "music": music, "sfx": sfx, "ambient": ambient}
	for id in vols:
		var v := clampf(float(vols[id]), 0.0, 1.0)
		(_set_sliders[id] as HSlider).value = v
		(_set_vals[id] as Label).text = "%d%%" % int(round(v * 100.0))
	_set_sync = false
	(_set_toggles["shake"] as Button).text = "屏幕震动：%s" % ("开" if shake else "关")
	(_set_toggles["fullscreen"] as Button).text = "全屏：%s" % ("开" if full else "关")


func hide_settings() -> void:
	if _set_panel != null:
		_set_panel.visible = false
	if _set_dim != null:
		_set_dim.visible = false


func settings_open() -> bool:
	return _set_panel != null and _set_panel.visible


## 成就一览的格子：两列 × 6 行 = 一页，格子在代码里生成，换页只是往里重新填内容。
## 为什么生成而不是在 tscn 里摆 36 个 Label：成就条数会变（已经从 12 条长到 21 条），
## 摆死之后每加一条都要改场景 + 改循环上限，改一次错一次。
func _build_ach_grid() -> void:
	var grid := $AchPanel/Grid as GridContainer
	for i in ACH_PER_PAGE:
		var cell := VBoxContainer.new()
		cell.custom_minimum_size = Vector2(276.0, 64.0)
		var line := HBoxContainer.new()
		var name_l := Label.new()
		# 名字特别长的（那条英文长句）自动缩一号并允许换行：宁可字小，也不要被裁掉
		name_l.add_theme_font_size_override("font_size", 15)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.clip_text = true
		var status_l := Label.new()
		status_l.add_theme_font_size_override("font_size", 11)
		status_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		line.add_child(name_l)
		line.add_child(status_l)
		var hint_l := Label.new()
		hint_l.add_theme_font_size_override("font_size", 11)
		hint_l.add_theme_color_override("font_color", Color(0.62, 0.66, 0.74))
		hint_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cell.add_child(line)
		cell.add_child(hint_l)
		grid.add_child(cell)
		_ach_cells.append({"cell": cell, "name": name_l, "status": status_l, "hint": hint_l})


## 翻页：**只留滚轮**。
## 之前这里有两个 ◀ / ▶ 按钮 + ← → 键，三种入口都能翻；实际用起来那两个箭头既占地方、
## 又让人觉得"这一页得像幻灯片一样点着看"。现在整块面板就是一个滚轮：
## 鼠标在面板上任何位置滚一下翻一页（面板是 MOUSE_FILTER_STOP，格子和文字都是 PASS/IGNORE，
## 所以滚在列表上也能收到）。
func _build_ach_wheel() -> void:
	($AchPanel as Panel).gui_input.connect(_on_ach_gui_input)


## 滚轮翻页（上 = 上一页，下 = 下一页）。只有一页时 ach_page 自己会忽略。
func _on_ach_gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb == null or not mb.pressed:
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		ach_page(-1)
		($AchPanel as Panel).accept_event()
	elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		ach_page(1)
		($AchPanel as Panel).accept_event()


func _mmss(sec: float) -> String:
	var s := int(maxf(sec, 0.0))
	return "%d:%02d" % [s / 60, s % 60]


## 局内 HUD（血条/经验/计时/击杀）的显隐：标题界面藏起来，开局再显
func set_hud_visible(on: bool) -> void:
	for n in ["HPBar", "HPLabel", "XPBar", "LevelLabel", "TimeLabel", "TimeBar",
			"KillsLabel", "Minimap", "SurgeLabel", "DashBar", "DashLabel", "AegisLabel",
			"ThreatHint"]:
		(get_node(n) as CanvasItem).visible = on


func update_all(s: Dictionary) -> void:
	var hp := float(s["hp"])
	var max_hp := float(s["max_hp"])
	$HPBar.max_value = max_hp
	$HPBar.value = hp
	$HPLabel.text = "%d / %d" % [int(hp), int(max_hp)]
	$XPBar.max_value = float(s["xp_need"])
	$XPBar.value = float(s["xp"])
	$LevelLabel.text = "Lv.%d" % int(s["level"])
	# 不显示"第几波"：只给存活时间，和目标放在一起
	$TimeLabel.text = "%s / %s" % [_mmss(float(s["elapsed"])), _mmss(float(s["target"]))]
	$TimeBar.max_value = float(s["target"])
	$TimeBar.value = minf(float(s["elapsed"]), float(s["target"]))
	$KillsLabel.text = "击杀 %d" % int(s["kills"])
	# 冲刺：条走满 + 绿字"就绪"，冷却中显示剩余秒数（冲刺是唯一主动技能，必须一眼看到）
	var dcd := maxf(float(s.get("dash_cd", 0.0)), 0.0)
	var dmax := maxf(float(s.get("dash_max", 3.0)), 0.01)
	var ready := dcd <= 0.001
	$DashBar.max_value = dmax
	$DashBar.value = dmax if ready else clampf(dmax - dcd, 0.0, dmax)
	$DashLabel.text = "冲刺 就绪" if ready else "冲刺 %.1f 秒" % dcd
	$DashLabel.add_theme_color_override("font_color",
		Color(0.55, 1.0, 0.62) if ready else Color(0.62, 0.66, 0.74))
	# 补给强化剩余秒数：只在生效时出现，别让血条下面永远挂一行字
	var surge := float(s.get("surge", 0.0))
	$SurgeLabel.visible = surge > 0.0
	if surge > 0.0:
		$SurgeLabel.text = "补给强化 %.1f 秒 · 全武器伤害 +%d%%" % [
			surge, int(round(float(GameData.BEACON["surge_mult"]) * 100.0))]
	# 相位护盾：拿到之后常驻一行 —— 就绪倒计时 / 生效中的剩余秒数
	# （它是每 10 秒触发一次的被动，玩家需要"看得到下一次什么时候来"，否则等于摸黑）
	var aegis_on := bool(s.get("aegis_on", false))
	$AegisLabel.visible = aegis_on
	if aegis_on:
		var shield_left := float(s.get("aegis_left", 0.0))
		if shield_left > 0.0:
			$AegisLabel.text = "相位护盾 生效中 %.1f 秒" % shield_left
			$AegisLabel.add_theme_color_override("font_color", Color(0.45, 0.95, 1.0))
		else:
			$AegisLabel.text = "相位护盾 %.1f 秒后就绪" % float(s.get("aegis_cd", 0.0))
			$AegisLabel.add_theme_color_override("font_color", Color(0.50, 0.66, 0.80))


# ---------------- 标题界面 ----------------

## 打开标题界面。data 里有当前难度、历史最佳、成就进度。
func show_title(data: Dictionary) -> void:
	$TitleDim.visible = true
	$TitleCard.visible = true
	if _title_art != null:
		_title_art.visible = true
	var cur := String(data["difficulty"])
	for i in 3:
		var cfg: Dictionary = GameData.DIFFICULTIES[i]
		var b := get_node("TitleCard/Diff%d" % (i + 1)) as Button
		var selected := String(cfg["id"]) == cur
		b.text = ("▶ " if selected else "　 ") + String(cfg["name"])
		b.modulate = Color.WHITE
		_style_button(b, UI_GOLD, selected)
		if selected:
			$TitleCard/DiffDesc.text = String(cfg["desc"])
	$TitleCard/Best.text = "历史最佳：%s · %d 击杀　·　成就 %d / %d" % [
		_mmss(float(data["best_time"])), int(data["best_kills"]),
		int(data["ach_count"]), int(data["ach_total"]),
	]


func hide_title() -> void:
	$TitleDim.visible = false
	$TitleCard.visible = false
	if _title_art != null:
		_title_art.visible = false


func _on_difficulty(index: int) -> void:
	if game == null:
		return
	game.on_difficulty_pressed(String(GameData.DIFFICULTIES[index]["id"]))


func _on_start() -> void:
	if game != null:
		game.on_start_pressed()


func _on_story() -> void:
	if game != null:
		game.on_story_pressed()


func _on_ach_button() -> void:
	if game != null:
		game.toggle_achievements()


# ---------------- 操作说明 ----------------

func show_controls() -> void:
	$Controls.visible = true


func hide_controls() -> void:
	$Controls.visible = false


## 屏幕底部的一行提示（开局的世界说明、补给舱投放/到手）。
## 同类提示互相顶掉，不排队：它只负责"这一秒发生了什么"，不是日志。
func flash_tip(text: String, dur: float = 5.0) -> void:
	$Tip.visible = true
	($Tip/Label as Label).text = text
	($Tip as CanvasItem).modulate.a = 1.0
	if _tip_tween != null and _tip_tween.is_valid():
		_tip_tween.kill()
	_tip_tween = create_tween()
	_tip_tween.tween_interval(maxf(dur, 0.5))
	_tip_tween.tween_property($Tip, "modulate:a", 0.0, 0.5)
	_tip_tween.tween_callback(_hide_tip)


func _hide_tip() -> void:
	$Tip.visible = false


# ---------------- 三选一面板 ----------------

func set_panel_title(title: String) -> void:
	$UpgradePanel/Title.text = title


func show_upgrades(choices: Array, subtitle: String = "", allow_refresh: bool = true) -> void:
	_choices = choices
	$UpgradePanel.visible = true
	($UpgradePanel/Sub as Label).text = subtitle
	var refresh := $UpgradePanel/Refresh as Button
	refresh.visible = allow_refresh
	refresh.disabled = false
	refresh.text = "刷新（本次 1 次）"
	($UpgradePanel/RefreshHint as Label).visible = allow_refresh
	for i in 3:
		var b := get_node("UpgradePanel/Opt%d" % (i + 1)) as Button
		var d := get_node("UpgradePanel/Detail%d" % (i + 1)) as Label
		var t := get_node("UpgradePanel/Tag%d" % (i + 1)) as Label
		if i < choices.size():
			b.visible = true
			d.visible = true
			t.visible = true
			b.text = String(choices[i]["name"])
			d.text = String(choices[i].get("detail", ""))
			var tag := _tag_for(String(choices[i].get("kind", "")))
			t.text = String(tag[0])
			t.add_theme_color_override("font_color", tag[1])
		else:
			b.visible = false
			d.visible = false
			t.visible = false
	# 一打开就先把第一张卡的射程画出来：不然玩家不知道"悬停能看射程"这件事
	if game != null:
		game.preview_range(_range_of(choices[0]) if not choices.is_empty() else 0.0)


## 卡片左上角那个小标签：颜色区分"词条 / 武器 / 被动 / 微量强化剂 / 重注强化剂"
func _tag_for(kind: String) -> Array:
	match kind:
		"start_weapon":
			return ["主 武 器", Color(1.0, 0.88, 0.55)]
		"weapon":
			return ["武 器", Color(0.55, 1.0, 0.62)]
		"weapon_mod":
			return ["武器强化", Color(0.54, 0.88, 1.0)]
		"weapon_level":
			return ["武器升级", Color(1.0, 0.72, 0.35)]
		"orchid":
			return ["被动 · 兰花草", Color(0.85, 0.65, 1.0)]
		"aegis":
			# 和兰花草同一个颜色：标签表达的是"类别（被动）"，不是具体功能，
			# 所以两种被动都该是紫的——青色留给"武器强化"
			return ["被动 · 相位护盾", Color(0.85, 0.65, 1.0)]
		"blessing":
			return ["微 量", Color(1.0, 0.83, 0.37)]      # 微量强化剂：纯收益
		"curse":
			return ["重 注", Color(1.0, 0.45, 0.42)]      # 重注强化剂：收益大，但有代价
		"pet":
			return ["浮游炮", Color(0.85, 0.65, 1.0)]
	return ["词 条", Color(0.62, 0.72, 0.9)]


func hide_upgrades() -> void:
	$UpgradePanel.visible = false
	_choices = []
	if game != null:
		game.preview_range(0.0)


## 鼠标悬停 / 键盘聚焦到第 i 张卡时，把它的射程交给小地图去画圈。
## 不是武器的卡（词条 / 强化剂 / 浮游炮）就没有圈——它们本来就没有射程。
func _on_option_hover(index: int, on: bool) -> void:
	if game == null or index >= _choices.size():
		return
	game.preview_range(_range_of(_choices[index]) if on else 0.0)


func _range_of(choice: Dictionary) -> float:
	var kind := String(choice.get("kind", ""))
	var wid := String(choice.get("id", ""))
	if not GameData.WEAPONS.has(wid):
		return 0.0
	if kind == "start_weapon" or kind == "weapon":
		return float(GameData.WEAPONS[wid]["range"])       # 还没拿到，按基础值
	if kind == "weapon_level" or kind == "weapon_mod":
		if game.player != null:
			return float(GameData.WEAPONS[wid]["range"]) * float(game.player.range_mult)
	return 0.0


func _on_option(index: int) -> void:
	if game == null or index >= _choices.size():
		return
	var choice: Dictionary = _choices[index]
	game.on_upgrade_picked(choice)


func _on_refresh_pressed() -> void:
	if game != null:
		game.on_refresh_pressed()


# ---------------- 成就提示（右上角） ----------------

## 解锁一条成就：进队列，淡入 → 停留 3.2 秒 → 淡出，然后弹下一条。
func show_achievement(ach_name: String) -> void:
	_ach_queue.append(ach_name)
	if not _ach_playing:
		_next_achievement()


func _next_achievement() -> void:
	if _ach_queue.is_empty():
		_ach_playing = false
		($AchToast as Panel).visible = false
		return
	_ach_playing = true
	var toast := $AchToast as Panel
	($AchToast/Name as Label).text = String(_ach_queue.pop_front())
	toast.visible = true
	toast.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(toast, "modulate:a", 1.0, 0.18)
	tw.tween_interval(3.2)
	tw.tween_property(toast, "modulate:a", 0.0, 0.45)
	tw.tween_callback(_next_achievement)


## 调试/测试用：当前是否还有提示在播
func achievement_busy() -> bool:
	return _ach_playing


# ---------------- 成就一览（H 键） ----------------

## 一页 12 格（两列 × 6 行）。成就条数超过 12 就翻页：
## 面板高度是写死的，不翻页只剩"缩字号"和"砍条数"两条路，两样都难看。
const ACH_PER_PAGE := 12
var _ach_rows: Array = []
var _ach_page := 0


## rows 来自 TDAchievements.rows(ctx)：id / name / hint / done / status
func show_achievements(rows: Array) -> void:
	_ach_rows = rows
	_ach_page = 0
	$AchPanel.visible = true
	_render_ach_page()


## 翻页的唯一入口：鼠标滚轮（面板的 gui_input 里调）。只有一页时不动。
func ach_page(delta: int) -> void:
	var pages := _ach_pages()
	if pages <= 1:
		return
	var p := clampi(_ach_page + delta, 0, pages - 1)
	if p == _ach_page:
		return
	_ach_page = p
	_render_ach_page()


func _ach_pages() -> int:
	if _ach_rows.is_empty():
		return 1
	return int(ceil(float(_ach_rows.size()) / float(ACH_PER_PAGE)))


func _render_ach_page() -> void:
	var unlocked := 0
	for r in _ach_rows:
		if bool(r["done"]):
			unlocked += 1
	var pages := _ach_pages()
	var head := "已解锁 %d / %d" % [unlocked, _ach_rows.size()]
	if pages > 1:
		head += "　·　第 %d / %d 页" % [_ach_page + 1, pages]
	$AchPanel/Count.text = head
	# 只有一页时不要把"翻页"写上去，不然玩家会去找一个不存在的页
	var multi := pages > 1
	if multi:
		$AchPanel/Footer.text = "H / ESC 关闭　·　鼠标滚轮翻页"
	else:
		$AchPanel/Footer.text = "H / ESC 关闭　·　打开时游戏暂停"
	var base := _ach_page * ACH_PER_PAGE
	for i in _ach_cells.size():
		var c: Dictionary = _ach_cells[i]
		var cell := c["cell"] as Control
		var idx := base + i
		if idx >= _ach_rows.size():
			cell.visible = false
			continue
		var row: Dictionary = _ach_rows[idx]
		var done := bool(row["done"])
		cell.visible = true
		var name_l := c["name"] as Label
		var status_l := c["status"] as Label
		var hint_l := c["hint"] as Label
		name_l.text = String(row["name"])
		# 长名字（英文长句那条）换行 + 缩字号，短名字保持单行 15 px
		var long_name := name_l.text.length() > 24
		name_l.clip_text = not long_name
		name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if long_name else TextServer.AUTOWRAP_OFF
		name_l.add_theme_font_size_override("font_size", 11 if long_name else 15)
		name_l.add_theme_color_override("font_color",
			Color("ffd45e") if done else Color("8f97a8"))
		status_l.text = String(row["status"])
		status_l.add_theme_color_override("font_color",
			Color("8dff9e") if done else Color("7fb6ff"))
		hint_l.text = String(row["hint"])


func hide_achievements() -> void:
	$AchPanel.visible = false


func achievements_open() -> bool:
	return ($AchPanel as Panel).visible


# ---------------- 图鉴（C 键 / 标题按钮） ----------------
##
## 和成就一览同一套路（代码里搭、不占 tscn），但结构不同：成就是"一长条、按页翻"，
## 图鉴是"四类、每类一屏"——因为四类各自都不超过 12 条（武器 10 / 敌人 10 / 强化剂 12 / 浮游炮 3），
## 一屏放得下就不需要翻页，页签比页码好用得多。
##
## 没收录的条目显示"？？？"，但**标题栏仍然告诉玩家这一类有多少条**：
## "还有 4 种敌人没遇到"本身就是继续玩的理由。

const CDX_W := 640.0
const CDX_H := 552.0
var _cdx_panel: Panel
var _cdx_tabs: Array = []        # 4 个页签按钮
var _cdx_cells: Array = []       # 2 列 × 6 行
var _cdx_groups: Array = []      # 来自 game._codex_groups()
var _cdx_tab := 0
var _cdx_count: Label
var _cdx_where: Label
var _cdx_footer: Label


func _build_codex() -> void:
	var p := Panel.new()
	p.name = "CodexPanel"
	p.visible = false
	p.position = Vector2(320.0, 72.0)
	p.size = Vector2(CDX_W, CDX_H)
	var style := ($AchPanel as Panel).get_theme_stylebox("panel")
	if style != null:
		p.add_theme_stylebox_override("panel", style)   # 和成就一览同一块底，视觉上是一家人
	add_child(p)
	_cdx_panel = p

	var title := Label.new()
	title.text = "图鉴"
	title.position = Vector2(28.0, 14.0)
	title.size = Vector2(200.0, 38.0)
	title.add_theme_font_size_override("font_size", 22)
	p.add_child(title)

	_cdx_count = Label.new()
	_cdx_count.position = Vector2(300.0, 20.0)
	_cdx_count.size = Vector2(312.0, 26.0)
	_cdx_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_cdx_count.add_theme_font_size_override("font_size", 14)
	p.add_child(_cdx_count)

	var rule := ColorRect.new()
	rule.position = Vector2(28.0, 54.0)
	rule.size = Vector2(584.0, 1.0)
	rule.color = Color(1.0, 0.83, 0.37, 0.28)
	p.add_child(rule)

	for i in 4:
		var b := Button.new()
		b.position = Vector2(28.0 + 146.0 * i, 64.0)
		b.size = Vector2(138.0, 32.0)
		b.add_theme_font_size_override("font_size", 13)
		b.focus_mode = Control.FOCUS_NONE      # 页签只靠点：别让 Tab / 方向键把焦点抢走
		_style_button(b)
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.pressed.connect(_on_cdx_tab.bind(i))
		p.add_child(b)
		_cdx_tabs.append(b)

	var grid := GridContainer.new()
	grid.name = "CdxGrid"
	grid.position = Vector2(28.0, 104.0)
	grid.size = Vector2(584.0, 392.0)
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 4)
	p.add_child(grid)
	for i in 12:
		var cell := VBoxContainer.new()
		cell.custom_minimum_size = Vector2(286.0, 60.0)
		cell.add_theme_constant_override("separation", 2)
		var line := HBoxContainer.new()
		var name_l := Label.new()
		name_l.add_theme_font_size_override("font_size", 15)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.clip_text = true
		var tag_l := Label.new()
		tag_l.add_theme_font_size_override("font_size", 11)
		tag_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		line.add_child(name_l)
		line.add_child(tag_l)
		var l1 := Label.new()
		l1.add_theme_font_size_override("font_size", 11)
		l1.clip_text = true
		var l2 := Label.new()
		l2.add_theme_font_size_override("font_size", 11)
		l2.add_theme_color_override("font_color", Color(0.58, 0.63, 0.72))
		l2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		cell.add_child(line)
		cell.add_child(l1)
		cell.add_child(l2)
		grid.add_child(cell)
		_cdx_cells.append({"cell": cell, "name": name_l, "tag": tag_l, "l1": l1, "l2": l2})

	_cdx_where = Label.new()
	_cdx_where.position = Vector2(28.0, 498.0)
	_cdx_where.size = Vector2(584.0, 20.0)
	_cdx_where.add_theme_font_size_override("font_size", 11)
	_cdx_where.add_theme_color_override("font_color", Color(0.55, 0.60, 0.70))
	p.add_child(_cdx_where)

	_cdx_footer = Label.new()
	_cdx_footer.position = Vector2(28.0, 520.0)
	_cdx_footer.size = Vector2(584.0, 24.0)
	_cdx_footer.text = "C / ESC 关闭　·　点上方页签切换　·　打开时游戏暂停"
	_cdx_footer.add_theme_font_size_override("font_size", 12)
	_cdx_footer.add_theme_color_override("font_color", Color(0.62, 0.66, 0.74))
	p.add_child(_cdx_footer)


func show_codex(groups: Array) -> void:
	_cdx_groups = groups
	_cdx_tab = 0
	(_cdx_panel as Panel).visible = true
	(_cdx_panel as Panel).move_to_front()      # 打开时压在标题卡/其它面板上面
	_render_codex()


func hide_codex() -> void:
	if _cdx_panel != null:
		(_cdx_panel as Panel).visible = false


## 切页签：只有"点"这一条路（四个页签一直摆在面板顶部，比记方向键直观）。
func _on_cdx_tab(index: int) -> void:
	if index < 0 or index >= _cdx_groups.size():
		return
	if index == _cdx_tab:
		return
	_cdx_tab = index
	_render_codex()


func _render_codex() -> void:
	if _cdx_groups.is_empty():
		return
	var total := 0
	var found := 0
	for i in _cdx_groups.size():
		var g: Dictionary = _cdx_groups[i]
		var entries: Array = g["entries"]
		var n := 0
		for e in entries:
			if bool(e["found"]):
				n += 1
		total += entries.size()
		found += n
		var b := _cdx_tabs[i] as Button
		b.text = "%s %d / %d" % [String(g["title"]), n, entries.size()]
		var on := i == _cdx_tab
		b.modulate = Color(1.0, 1.0, 1.0) if on else Color(0.70, 0.74, 0.82)
		# 当前页签用金色描边标出来（文字颜色不够显眼）
		b.add_theme_color_override("font_color",
			Color(1.0, 0.86, 0.45) if on else Color(0.78, 0.82, 0.90))
	_cdx_count.text = "已收录 %d / %d　·　第 %d / %d 类" % [found, total,
		_cdx_tab + 1, _cdx_groups.size()]

	var group: Dictionary = _cdx_groups[_cdx_tab]
	var entries: Array = group["entries"]
	_cdx_where.text = "收录条件：%s" % String(group["where"])
	for i in _cdx_cells.size():
		var c: Dictionary = _cdx_cells[i]
		var cell := c["cell"] as Control
		if i >= entries.size():
			cell.visible = false
			continue
		var e: Dictionary = entries[i]
		var got := bool(e["found"])
		cell.visible = true
		var name_l := c["name"] as Label
		var tag_l := c["tag"] as Label
		var l1 := c["l1"] as Label
		var l2 := c["l2"] as Label
		# 未收录：名字打码，但位置照样占着——"这里还有东西"比"少一行"更有收集感
		name_l.text = String(e["name"]) if got else "？？？"
		name_l.add_theme_color_override("font_color",
			Color("ffd45e") if got else Color("6f7686"))
		tag_l.text = "已收录" if got else "未收录"
		tag_l.add_theme_color_override("font_color",
			Color("8dff9e") if got else Color("7f8798"))
		l1.text = String(e["l1"]) if got else "—"
		l1.add_theme_color_override("font_color",
			Color(0.72, 0.77, 0.86) if got else Color(0.45, 0.49, 0.57))
		l2.text = String(e["l2"]) if got else ""


# ---------------- 暂停（ESC） ----------------

## summary 来自 game._build_summary()：存活/击杀/武器/模组/浮游炮/词条/强化剂
func show_pause(summary: String) -> void:
	($PausePanel/Build as Label).text = summary
	$PausePanel.visible = true


func hide_pause() -> void:
	$PausePanel.visible = false


func show_death(won: bool, survived: float, target: float, kills: int,
		best_time: float, best_kills: int, diff_name: String,
		ach_count: int, ach_total: int) -> void:
	$DeathPanel.visible = true
	var title := "存活成功" if won else "机体损毁"
	$DeathPanel/Result.text = "%s\n存活 %s / %s　（%s）\n击杀 %d" % [
		title, _mmss(survived), _mmss(target), diff_name, kills
	]
	$DeathPanel/Hint.text = "历史最佳：%s · %d 击杀\n成就 %d / %d　（H 查看）\n\n按 R 再来一局" % [
		_mmss(best_time), best_kills, ach_count, ach_total
	]