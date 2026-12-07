class_name TDGame
extends Node2D
## 关卡总控：按时间刷怪、经验与升级、三选一、成就、暂停、结算、存档。
## 状态机：title / intro / weapon_select / pet_select / playing / upgrade / blessing / paused / achievements / codex / settings / dead / outro。
## 所有实体都靠 is_playing() 判断要不要动，所以除 playing 外都是"战场冻结"。

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const ENEMY_SCENE := preload("res://scenes/enemy.tscn")
const CHEST_SCENE := preload("res://scenes/chest.tscn")
const ORCHID_SCENE := preload("res://scenes/orchid.tscn")
const BEACON_SCENE := preload("res://scenes/beacon.tscn")
const ARENA := preload("res://scripts/arena.gd")     # 只读它的残骸坐标（"先过中门"要判定机舱）

var player: TDPlayer
var camera: Camera2D
var hud = null

var state := "title"
var difficulty: Dictionary = GameData.DIFFICULTIES[1]   # 默认"普通"
var spawn_accum := 0.0
var kills := 0
var xp := 0
var level := 1
var xp_need := 9
var xp_mult := 1.0
var elapsed := 0.0        # 本局存活秒数 = 刷怪时间轴
var pending_picks := 0
var rng := RandomNumberGenerator.new()
var best_time := 0.0
var best_kills := 0
var _elite_index := 0     # 下一次该出第几只精英（GameData.ELITE_TIMES 的下标）
var _orchid_timer := 0.0  # 兰花草的播种倒计时
var _next_blessing := 60.0   # 下一次"强化剂"的时间点（每 60 秒一次）
var _next_beacon := 0.0   # 下一次"坠落补给舱"的投放时间点
var _event_index := 0     # 下一个该触发的局内事件（GameData.EVENTS 的下标）
var _horde_time := 0.0    # 尸潮剩余秒数（>0 时刷怪速率翻倍）
# —— 设置（写进存档的 [settings] 段）——
var master_vol := 1.0
var sfx_vol := 1.0
var ambient_vol := 1.0
var music_vol := 1.0
var shake_on := true
var fullscreen_on := false
var _state_before_settings := "title"
var beacon = null         # 场上当前的补给舱（同一时间只放一个，新的会顶掉旧的）
var _refresh_left := 0    # 当前这次三选一还能刷新几次（每次弹出只给 1 次）
var achievements: TDAchievements
var codex: TDCodex             # 图鉴：只记"见过谁"，见 codex.gd
var save_path := "user://save.cfg"     # 测试时改成 res:// 就能在本机写盘验证
var _state_before_ach := "playing"     # 打开成就一览前是什么状态，关掉时回到哪里
var _state_before_codex := "playing"   # 打开图鉴前是什么状态
var _shake_time := 0.0                 # 屏幕抖动剩余时间
var _shake_amp := 0.0                  # 抖动幅度（px）
var blessings_taken := 0               # 本局注射的强化剂支数（微量 + 带代价，暂停页与结算用）
var curses_taken := 0
var _mid_side := 0                     # 机身坐标下，玩家上次在机舱的哪一侧（-1/0/1）——"先过中门"
var _rain_timer := 0.0                 # 敌方子弹采样的节流（4 Hz 够）
var _dash_check := 0.0                 # "法尔孔战舞"：冲刺后还活着的确认倒计时
var _ach_state := 0                    # 成就检查的节流计数（不用每帧全查）
var comic = null                       # 开场 / 结局漫画（CanvasLayer，main.tscn 里的实例）
var _comic_played := false             # 这次启动是否已经播过开场漫画（只记在内存，不写存档）
var _lifesteal_kills := 0          # 杀戮回馈的计数（每 10 杀结算一次）
var _won := false                      # 这一局是存活还是倒下（结算页与结局漫画都要用）
var _pending_toasts: Array = []        # 漫画挡屏期间解锁的成就，进结算页再一起弹
var range_preview := 0.0               # 选卡时鼠标悬停的那把武器的射程（小地图据此画圈）
# —— 第十一轮那 8 条成就用的计数器（每局 _start_run 归零）——
var _last_hurt_t := 0.0                # 上一次受伤在第几秒（「六十秒真男人」= now - 这个 >= 60）
var _streak_best := 0.0                # 本局最长无伤时长（面板显示进度用）
var _graze_count := 0                  # 擦着光棱光束躲过去的次数
var _max_multi := 0                    # 单发子弹一次打中过最多几个敌人
var _beacons_taken := 0                # 本局取到的补给数

const SHAKE_TIME := 0.16               # 抖动衰减时间（秒）
const QUICK_START_META := "td_quick_start"   # R 重开用的跨场景标记

# ---------------- 打击感（顿帧 / 飘字） ----------------
# 顿帧用 Engine.time_scale 做：把整帧的时间压到 5%，持续几十毫秒，再弹回 1.0。
# 为什么不用"冻结实体"那套：is_playing() 已经管着全体冻结，顿帧也要冻住同一批东西，
# 而 time_scale 天然就是"整个游戏慢下来"，不需要在每个 _process 里再加一个条件。
# 代价是**时间尺度被改过**，所以恢复必须按真实时间（Time.get_ticks_msec）算，
# 而且暂停 / 设置 / 结算这几条路径必须主动清掉（否则弹回不了 1.0）。
const HITSTOP_SCALE := 0.05
# 顿帧的"预算"：令牌桶。顿帧是真的在吃游戏时间（0.045 秒的顿帧只推进 2 ms 游戏时间），
# 按冷却时间限流挡不住"后期一秒死两只厚怪"的密度 —— 实测 300 秒一局丢了 15% 游戏时间，
# 一局要从 5:00 拖到 5:50。改成每 0.65 秒回一个令牌、最多攒 6 个：
# 连续开火时像是"顿一下停一下"，不会变成整局慢放；爆发时（暴击 + 击杀挨在一起）仍然能连顿。
const HITSTOP_TOKENS := 6.0
const HITSTOP_REFILL := 0.90
const HITSTOP_CRIT := 0.045
const HITSTOP_HURT := 0.030
const HITSTOP_KILL := 0.055
const HITSTOP_ELITE := 0.085
var hitstop_enabled := true            # 回归脚本可以关掉：顿帧会拖慢"按秒数断言"的用例
var _hitstop_until := 0                # 顿帧结束的真实时刻（毫秒，0 = 没在顿）
var _hs_tokens := HITSTOP_TOKENS       # 剩下的顿帧次数
var _hs_tick := 0                      # 上一次回令牌的真实时刻（毫秒）
var damage_numbers = null              # TDDamageNumbers，飘字（代码里建，不进场景文件）
var _tension := 0.0                    # 音乐张力（0~1），由 _update_music_tension 每 4 帧算一次


func _ready() -> void:
	# 第一件事就是把时间尺度归位：Engine.time_scale 是**全局**的，R 重开时如果上一局
	# 正好停在顿帧里（0.05），新场景的 _hitstop_until 是 0，_update_hitstop 会直接返回，
	# 于是整局永久慢放。这条不能靠别处兜。
	_clear_hitstop()
	_normalize_input_devices()
	rng.randomize()
	achievements = TDAchievements.new()
	codex = TDCodex.new()
	_load_save()
	_apply_settings()
	xp_need = GameData.xp_need_for(level)

	player = PLAYER_SCENE.instantiate() as TDPlayer
	player.game = self
	player.position = Vector2(GameData.ARENA_W * 0.5, GameData.ARENA_H * 0.5)
	add_child(player)

	# 地图是 4 屏大（见 data.gd 的 ARENA_W/H），镜头跟着人走，但不许露出地图外面。
	# 平滑是为了大地图上"走得远一点也不会晃"，相机贴到地图边缘时自己就停住了。
	camera = $Camera as Camera2D
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(GameData.ARENA_W)
	camera.limit_bottom = int(GameData.ARENA_H)
	camera.global_position = player.global_position
	camera.reset_smoothing()

	hud = $HUD
	hud.setup(self)
	comic = $Comic
	comic.finished.connect(_on_comic_finished)
	($RangeRing as TDRangeRing).setup(self)
	# 飘字节点：挂在 Main 下面（不是 CanvasLayer），这样数字就在世界坐标里，
	# 会跟着敌人一起被镜头移动，也会被镜头抖动带着一起抖 —— 这正是想要的。
	damage_numbers = TDDamageNumbers.new()
	damage_numbers.game = self
	add_child(damage_numbers)
	_show_title()
	_grant("first_run")          # 第一次进游戏：这条只在没有存档时弹一次
	_refresh_hud()

	# R 重开：局内/结算界面按 R 时，reload 之后直接进"选主武器"，不再回标题。
	# 用 Engine 的 meta 当跨场景的一次性信使（场景重载会丢掉一切成员变量，但 meta 活着）。
	if Engine.has_meta(QUICK_START_META):
		var nd := String(Engine.get_meta(QUICK_START_META))
		Engine.remove_meta(QUICK_START_META)
		difficulty = GameData.difficulty_by_id(nd)   # 沿用这一局的难度，别退回存档里那次
		_comic_played = true                        # R 重开不再看一遍漫画
		on_start_pressed()


## 标题界面：难度、开始、成就、历史最佳
func _show_title() -> void:
	state = "title"
	hud.show_title({
		"difficulty": String(difficulty["id"]),
		"best_time": best_time,
		"best_kills": best_kills,
		"ach_count": achievements.count(),
		"ach_total": achievements.total(),
	})


func on_difficulty_pressed(diff_id: String) -> void:
	if state != "title":
		return
	difficulty = GameData.difficulty_by_id(diff_id)
	hud.show_title({
		"difficulty": String(difficulty["id"]),
		"best_time": best_time,
		"best_kills": best_kills,
		"ach_count": achievements.count(),
		"ach_total": achievements.total(),
	})


## 标题界面点"开始游戏"（或按空格）→ 先看开场漫画（只第一次），再选主武器、浮游炮
func on_start_pressed() -> void:
	if state != "title":
		return
	hud.hide_title()
	if not _comic_played:
		_comic_played = true
		_open_comic(TDComic.INTRO, "start")
		return
	_begin_setup()


## 标题界面的"剧情回顾"：只放漫画，看完回标题（不开始新的一局）
func on_story_pressed() -> void:
	if state != "title":
		return
	hud.hide_title()
	_open_comic(TDComic.INTRO, "title")


## 正式开局的入口：HUD 亮起来、操作提示亮起来、三选一弹出来
func _begin_setup() -> void:
	hud.set_hud_visible(true)
	hud.show_controls()
	_open_weapon_select()


## 放漫画。mode: start = 开场（看完选武器）/ title = 剧情回顾（看完回标题）/
## end = 结局（看完进结算）。三处共用同一层 UI，只是页表和去向不同。
func _open_comic(pages: Array, mode: String) -> void:
	print(">>> COMIC_OPEN mode=", mode, " pages=", pages.size())
	state = "outro" if mode == "end" else "intro"
	hud.set_hud_visible(false)
	hud.hide_controls()
	comic.start(pages, mode)


func _on_comic_finished(mode: String) -> void:
	print(">>> COMIC_DONE mode=", mode)
	match mode:
		"start":
			_begin_setup()
		"title":
			_show_title()
		_:
			_show_settlement()


func _process(delta: float) -> void:
	# 镜头每一帧都跟着人（标题界面也一样：开局镜头就停在坠机点上）
	_update_camera()
	_update_hitstop()
	if state != "playing":
		# 标题 / 三选一 / 暂停 / 结算：音乐退回只有底噪层，给"喘口气"留出听觉上的落差。
		# 剧情漫画（intro / outro）例外：那几页有自己的哼歌、爆炸和通讯音，
		# 底鼓垫在下面会串味，所以整条音乐压到 0（1.5 秒淡出，不是硬切）。
		var duck := 0.0 if (state == "intro" or state == "outro") else 1.0
		Sfx.set_music_tension(0.0, duck)
		_tension = 0.0
		return

	elapsed += delta

	# 按时间连续刷怪：速率随存活时间上涨，再乘难度系数（尸潮期间再翻一倍）
	var rate_mult := float(GameData.HORDE_MULT) if _horde_time > 0.0 else 1.0
	spawn_accum += GameData.spawn_rate(elapsed) * float(difficulty["spawn"]) * rate_mult * delta
	while spawn_accum >= 1.0:
		spawn_accum -= 1.0
		_spawn_enemy(GameData.pick_enemy(elapsed, rng))

	# 尸潮倒计时
	if _horde_time > 0.0:
		_horde_time = maxf(_horde_time - delta, 0.0)
		if _horde_time <= 0.0:
			print(">>> EVENT horde_end t=", int(elapsed))

	# 精英按时间点出场（中期一次、收尾一次）
	while _elite_index < GameData.ELITE_TIMES.size() \
			and elapsed >= float(GameData.ELITE_TIMES[_elite_index]):
		_elite_index += 1
		_spawn_enemy("elite")

	# 坠落补给舱：视野外投放一个，逼你离开安全的中心区去拿（见 GameData.BEACON）
	if elapsed >= _next_beacon:
		_next_beacon += float(GameData.BEACON["interval"])
		_spawn_beacon()

	# 局内事件（空投 / 尸潮）：时间点写在 GameData.EVENTS，一局四次
	while _event_index < GameData.EVENTS.size() \
			and elapsed >= float(GameData.EVENTS[_event_index]["at"]):
		var ev: Dictionary = GameData.EVENTS[_event_index]
		_event_index += 1
		_fire_event(ev)

	# 兰花草：按玩家的播种间隔长出来，场上到上限就不再长
	if player.orchid_owned:
		_orchid_timer -= delta
		if _orchid_timer <= 0.0:
			_orchid_timer = player.orchid_interval()
			if get_tree().get_nodes_in_group("orchids").size() < player.orchid_cap():
				_spawn_orchid()

	# 成就条件（节流到 4 Hz：都是"状态判断"，不需要每帧查）
	_ach_state = (_ach_state + 1) % 4
	if _ach_state == 0:
		_check_achievements()
		_update_music_tension()

	# 「法尔孔战舞」：冲刺那一刻贴近 3 只，0.3 秒后还活着才算（死了就说明只是白给）
	if _dash_check > 0.0:
		_dash_check = maxf(_dash_check - delta, 0.0)
		if _dash_check <= 0.0:
			_grant("falcon_dance")

	# 每 60 秒：强化剂三选一。
	# **但离终点不到 5 秒就不再开**：300 秒那一次正好压在终点线上，开了之后玩家要在
	# "已经赢了"的那一瞬间多点一张卡，而且这张卡也不可能影响这一局。
	# 所以这一次直接跳过（计时照样往后走一格，不会每帧重试）。
	if elapsed >= _next_blessing:
		var due := _next_blessing
		_next_blessing += 60.0
		if due < GameData.RUN_TIME - 5.0:
			print(">>> BLESS t=", due)
			_open_blessing()
			return

	if elapsed >= GameData.RUN_TIME:
		_finish(true)
		return

	_refresh_hud()


## 镜头 = 玩家位置（平滑和边界在 main.tscn 的 Camera 节点上设）
## 抖动写在 camera.offset 上，不碰跟随目标：这样跟着人走的平滑不会被抖动打断。
func _update_camera() -> void:
	if camera == null or player == null:
		return
	camera.global_position = player.global_position
	if _shake_time > 0.0:
		_shake_time = maxf(_shake_time - get_process_delta_time(), 0.0)
		var k := _shake_amp * (_shake_time / SHAKE_TIME)
		camera.offset = Vector2(randf_range(-k, k), randf_range(-k, k))
		if _shake_time <= 0.0:
			camera.offset = Vector2.ZERO
			_shake_amp = 0.0
	elif camera.offset != Vector2.ZERO:
		camera.offset = Vector2.ZERO


## 加一次抖动：取当前值和这次值的较大者，连着挨打不会叠成一场地震
func add_shake(amount: float) -> void:
	if not shake_on:
		return                  # 设置里关掉震屏：只跳过镜头抖动，其它反馈照旧
	_shake_amp = maxf(_shake_amp, amount)
	_shake_time = SHAKE_TIME


# ---------------- 打击感：顿帧 ----------------

## 顿一帧。seconds 是**真实秒数**（不是游戏时间——游戏时间正在被它压慢）。
func hit_stop(seconds: float) -> void:
	if not hitstop_enabled:
		return
	_refill_tokens()
	if _hs_tokens < 1.0:
		return
	_hs_tokens -= 1.0
	_hitstop_until = maxi(_hitstop_until, Time.get_ticks_msec() + int(seconds * 1000.0))
	Engine.time_scale = HITSTOP_SCALE


## 按真实时间回令牌。用墙钟而不是 delta：delta 已经被 time_scale 压成 0.05 倍了。
func _refill_tokens() -> void:
	var now := Time.get_ticks_msec()
	if _hs_tick > 0:
		var dt := float(now - _hs_tick) / 1000.0
		_hs_tokens = minf(_hs_tokens + dt / HITSTOP_REFILL, HITSTOP_TOKENS)
	_hs_tick = now


## 每帧检查：顿帧到期就弹回 1.0。
func _update_hitstop() -> void:
	if _hitstop_until <= 0:
		return
	if Time.get_ticks_msec() >= _hitstop_until:
		_clear_hitstop()


## 暂停 / 设置 / 结算 / 重开前必须调：不然时间尺度会一直卡在 0.05。
func _clear_hitstop() -> void:
	_hitstop_until = 0
	Engine.time_scale = 1.0


## 飘字（受击伤害数字）。enemy.gd 已经把 0.12 秒内的多次命中合并成一个数了，
## 这里只负责显示：暴击金色加大，普通白色。
func show_damage(world_pos: Vector2, amount: float, crit: bool) -> void:
	if damage_numbers == null:
		return
	damage_numbers.pop(world_pos, amount, crit)


# ---------------- 自适应 BGM 的张力 ----------------

## 每 4 帧算一次（要遍历敌人节点组，不用每帧做）。
## 张力 = 场上人数 / 血量 / 尸潮 / 精英 / 收尾 五种信号取最大：
## 取最大而不是相加，是为了"任何一个信号拉满，音乐就到位"，不会因为信号同时变小而突然掉层。
func _update_music_tension() -> void:
	if player == null:
		return
	var t := 0.0
	if state == "playing":
		var alive := get_tree().get_nodes_in_group("enemies").size()
		t = clampf(float(alive) / 42.0, 0.0, 1.0) * 0.82
		if _horde_time > 0.0:
			t = maxf(t, 0.95)                       # 尸潮：直接全开
		var hp_frac := clampf(player.hp / maxf(player.max_hp, 1.0), 0.0, 1.0)
		t = maxf(t, (1.0 - hp_frac) * 0.9)          # 血少：不用看人数也知道危险
		if elapsed >= GameData.RUN_TIME - 30.0:
			t = maxf(t, 0.72)                       # 最后 30 秒：不管场上多少人都推起来收口
		if _count_kind("elite") > 0:
			t = maxf(t, 0.80)
	_tension = clampf(t, 0.0, 1.0)
	Sfx.set_music_tension(_tension)


# ---------------- 设置 ----------------

## 设置面板也是一个"冻结态"：状态切成 settings，玩家/敌人/子弹靠 is_playing() 全部停住。
## 打开前记一下来源状态，关掉时回到原处（标题就回标题，暂停就回暂停）。
func open_settings() -> void:
	if hud == null or state == "settings" or state == "intro" or state == "outro":
		return
	_state_before_settings = state
	_clear_hitstop()            # 顿帧中途开设置：不弹回 1.0 的话，面板会一直慢动作
	hud.show_settings(master_vol, music_vol, sfx_vol, ambient_vol, shake_on, fullscreen_on)
	state = "settings"


func close_settings() -> void:
	if state != "settings":
		return
	hud.hide_settings()
	state = _state_before_settings


func settings_open() -> bool:
	return state == "settings"


## 四条音量滑条：把 0~1 直接喂给总线（Master / Music / SFX / Ambient）
func on_settings_volume(which: String, v: float) -> void:
	var x := clampf(v, 0.0, 1.0)
	match which:
		"master":
			master_vol = x
			Sfx.set_bus_linear("Master", x)
		"music":
			music_vol = x
			Sfx.set_bus_linear(Sfx.BUS_MUSIC, x)
		"sfx":
			sfx_vol = x
			Sfx.set_bus_linear(Sfx.BUS_SFX, x)
		"ambient":
			ambient_vol = x
			Sfx.set_bus_linear(Sfx.BUS_AMB, x)
	_save()


## 两个开关：屏幕震动 / 全屏。全屏立刻生效，不用重启。
func on_settings_toggle(which: String) -> void:
	match which:
		"shake":
			shake_on = not shake_on
		"fullscreen":
			fullscreen_on = not fullscreen_on
			_apply_fullscreen()
	_save()
	if hud != null:
		hud.refresh_settings(master_vol, music_vol, sfx_vol, ambient_vol, shake_on, fullscreen_on)


## 全屏开关。**只在"确实要换模式"时才碰窗口**：
## 这段会在每次 `_ready`（含按 R 重载场景）跑一遍。原来 else 分支无条件
## `window_set_mode(WINDOWED)`——窗口本来就是窗口模式时它会把用户手动最大化的窗口打回 1280×720，
## 表现就是"每按一次 R，界面就缩小一圈"。
## 现在只在两种情况下动：要全屏、且当前不是全屏；或不要全屏、且当前是全屏（用户刚关掉开关）。
func _apply_fullscreen() -> void:
	if DisplayServer.get_name() == "headless":
		return          # 无头模式（截图/回归）没有窗口，调用会报无效操作
	var mode := DisplayServer.window_get_mode()
	var is_full := mode == DisplayServer.WINDOW_MODE_FULLSCREEN \
			or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	if fullscreen_on and not is_full:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif not fullscreen_on and is_full:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)


## 读档后 / 启动时把设置推给引擎（总线音量不会因为读档自动变）
func _apply_settings() -> void:
	Sfx.set_bus_linear("Master", master_vol)
	Sfx.set_bus_linear(Sfx.BUS_MUSIC, music_vol)
	Sfx.set_bus_linear(Sfx.BUS_SFX, sfx_vol)
	Sfx.set_bus_linear(Sfx.BUS_AMB, ambient_vol)
	_apply_fullscreen()


func _unhandled_input(event: InputEvent) -> void:
	if state == "intro":
		return          # 开场漫画自己吃输入（空格翻页 / ESC 跳过），别在这里重开或暂停
	# 设置面板：O / ESC 关闭；其余按键吃掉，免得在调音量时按 R 把局重开了
	if state == "settings":
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode == KEY_O or event.keycode == KEY_ESCAPE:
				close_settings()
			return
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_O:
		open_settings()
		return
	if event.is_action_pressed("restart"):
		# 局内 / 结算界面按 R = 直接开下一局（沿用当前难度）；标题界面按 R = 重新加载标题。
		# 否则死亡面板写着"按 R 再来一局"，实际却退回标题，还得再点两次才能开。
		# 图鉴 / 成就一览是"冻结态"，R 的语义要和按 ESC 回到原状态之后一致：
		# 之前这里只看 state，面板里按一下 R 就会把一整局无声地退回标题（自检发现的）。
		var base := state
		if state == "codex":
			base = _state_before_codex
		elif state == "achievements":
			base = _state_before_ach
		if base == "playing" or base == "paused" or base == "upgrade" \
				or base == "blessing" or base == "dead" or base == "outro":
			Engine.set_meta(QUICK_START_META, String(difficulty["id"]))
		get_tree().reload_current_scene()
		return
	if event.is_action_pressed("pause"):
		toggle_pause()
		return
	if event.is_action_pressed("achievements"):
		toggle_achievements()
		return
	if event.is_action_pressed("codex"):
		toggle_codex()
		return
	if state == "title" and event.is_action_pressed("dash"):
		on_start_pressed()          # 标题界面按空格 = 开始
		return


## C：打开 / 关闭图鉴（标题界面也能开）。冻结战场的做法和成就一览完全一样。
func toggle_codex() -> void:
	if state == "upgrade" or state == "weapon_select" or state == "pet_select" \
			or state == "paused" or state == "intro" or state == "outro" \
			or state == "achievements" or state == "settings":
		return
	if state == "codex":
		hud.hide_codex()
		state = _state_before_codex
		return
	_state_before_codex = state
	hud.show_codex(_codex_groups())
	state = "codex"


## 图鉴的一条记录。"见过"= 在局内出现过，所以 mark 点放在"给出选项/刷出敌人"的地方。
## 新收录会顺手存一次盘：图鉴总共只有 35 条，这个频率不会伤硬盘，
## 而好处是中途关游戏也不丢（不用等到结算）。
func _mark_codex(group: String, id: String) -> void:
	if codex == null:
		return
	if codex.mark(group, id):
		_save()


## H：打开 / 关闭成就一览（标题界面也能开）。
## 打开时把状态切成 "achievements"：玩家、敌人、刷怪、子弹都靠 is_playing() 判断，
## 所以它同时是一个"暂停"——不会一边看面板一边被围死。
func toggle_achievements() -> void:
	# 已经有面板在等选择（开局选枪 / 选浮游炮 / 升级 / 暂停）、或者漫画在播，不往上叠。
	# "开局选枪"以前漏在外面：那时按 H 也能开，面板会显示默认武器的假进度（1 / 3 把）。
	if state == "upgrade" or state == "weapon_select" or state == "pet_select" \
			or state == "paused" or state == "intro" or state == "outro" \
			or state == "codex":
		return
	if state == "achievements":
		hud.hide_achievements()
		state = _state_before_ach
		return
	_state_before_ach = state
	hud.show_achievements(achievements.rows(_ach_ctx()))
	state = "achievements"


## 成就面板的"这一局进度"。
## 标题界面虽然已经有 player 节点（_ready 里就实例化了），但武器还是默认值，
## 拿它当进度会显示"Lv.1 / 5""1 / 3 把"这种没开局就有的假进度——所以标题界面一律给 0。
func _ach_ctx() -> Dictionary:
	var ctx := {"weapon_slots": 0, "max_weapon": 0, "max_mod": 0,
		"streak": _streak_best, "graze": _graze_count,
		"multi": _max_multi, "beacons": _beacons_taken,
		"melee": 0, "ranged": 0}
	if player != null and state != "title":
		ctx["weapon_slots"] = player.weapons.size()
		ctx["max_weapon"] = player.max_weapon_level()
		ctx["max_mod"] = player.max_mod_level()
		# 源氏那条要看"近战 / 远程各有几把"：只有全近战才可能解锁
		for w in player.weapons:
			if GameData.is_melee(String(w)):
				ctx["melee"] = int(ctx["melee"]) + 1
			else:
				ctx["ranged"] = int(ctx["ranged"]) + 1
	return ctx


# ---------------- 图鉴 ----------------

## 图鉴的四个页签。**文案全部从 GameData 现算**，不另写一份资料表——
## 否则改了数值（伤害/射程/生命），图鉴还写着旧数字，比没有图鉴更糟。
## 每条：name / found / l1（数值行）/ l2（一句话说明）；没收录时 HUD 显示"？？？"。
func _codex_groups() -> Array:
	var groups: Array = []

	var weapons: Array = []
	for wid in GameData.WEAPONS.keys():
		var w: Dictionary = GameData.WEAPONS[wid]
		var wtype := String(w.get("type", "projectile"))
		# 近战不写"环绕 / 挥砍 / 投掷"：那一格由 _weapon_reach_text() 写在后面，
		# 两处都写会变成"近战 · 环绕 · … · 环绕 168 px"（自检时发现的重复）
		var kind := "近战" if GameData.is_melee(String(wid)) else "远程"
		if wtype == "explosive":
			kind = "远程 · 爆炸"
		elif wtype == "homing":
			kind = "远程 · 追踪"
		weapons.append({
			"name": String(w["name"]), "found": codex.has("weapon", String(wid)),
			"l1": "%s · 伤害 %d · %.1f 次/秒 · %s" % [
				kind, int(w["damage"]), float(w["rate"]), _weapon_reach_text(w)],
			"l2": "%s（DPS %d）" % [String(w.get("desc", "")),
				int(round(float(w["damage"]) * float(w["rate"])))],
		})
	groups.append({"title": "武器", "where": "开局三选一 / 升级卡池里出现即收录", "entries": weapons})

	var enemies: Array = []
	for eid in GameData.ENEMIES.keys():
		var e: Dictionary = GameData.ENEMIES[eid]
		enemies.append({
			"name": String(e["name"]), "found": codex.has("enemy", String(eid)),
			"l1": "生命 %d · 移速 %d · 接触伤害 %d · 经验 %d" % [
				int(e["hp"]), int(e["speed"]), int(e["damage"]), int(e["xp"])],
			"l2": String(e.get("note", "")),
		})
	groups.append({"title": "敌人", "where": "在战斗里刷出来即收录", "entries": enemies})

	var blessings: Array = []
	for b in GameData.BLESSINGS:
		blessings.append({
			"name": String(b["name"]), "found": codex.has("blessing", String(b["id"])),
			"l1": String(b["desc"]),
			"l2": "微量 · 纯收益",
		})
	for c in GameData.CURSES:
		blessings.append({
			"name": String(c["name"]), "found": codex.has("blessing", String(c["id"])),
			"l1": "%s　代价：%s" % [String(c["desc"]), String(c["cost"])],
			"l2": "重注 · 收益大，代价也大",
		})
	groups.append({"title": "强化剂", "where": "每 60 秒的面板里出现即收录", "entries": blessings})

	var pets: Array = []
	for p in GameData.PETS:
		pets.append({
			"name": String(p["name"]), "found": codex.has("pet", String(p["id"])),
			"l1": String(p["desc"]),
			"l2": "开局第二选（三选一）",
		})
	groups.append({"title": "浮游炮", "where": "开局选浮游炮时即收录", "entries": pets})

	return groups


## ESC：暂停 / 继续。和成就页一样用状态机冻结战场（is_playing() 变假），
## 不碰 get_tree().paused——那样会把 HUD 的 tween 和结算一起冻住。
func toggle_pause() -> void:
	if state == "paused":
		hud.hide_pause()
		state = "playing"
		return
	if state == "achievements":
		toggle_achievements()       # ESC 也能把成就页关掉
		return
	if state == "codex":
		toggle_codex()              # ESC 也能把图鉴关掉
		return
	if state != "playing":
		return              # 标题 / 选卡 / 结算时不叠
	hud.show_pause(_build_summary())
	_clear_hitstop()
	state = "paused"


## 一把武器"能打多远"该怎么说：枪说射程，环刃说环绕半径，长刀/链锯说长度，回旋镰说投掷。
## 三种近战本来就是三种距离概念，用"射程"一概而论才是不协调的来源（开局卡和暂停页共用这一处）。
## mult 是"攻击距离"乘区：环刃是绕身接触，不吃这个加成，所以不乘。
func _weapon_reach_text(wdef: Dictionary, mult: float = 1.0) -> String:
	var wtype := String(wdef.get("type", "projectile"))
	if wtype == "orbital":
		return "环绕 %.0f px" % float(wdef.get("orbit_radius", 88.0))
	if wtype == "arc":
		return "长度 %d px" % int(float(wdef["range"]) * mult)
	if wtype == "boomerang":
		return "投掷 %d px" % int(float(wdef["range"]) * mult)
	return "射程 %d px" % int(float(wdef["range"]) * mult)


## 暂停页里那段"我现在是什么构筑"——不做成结算页也能一眼看懂自己养成了什么
func _build_summary() -> String:
	var s := int(elapsed)
	var lines: Array = []
	lines.append("存活 %d:%02d / 5:00　·　击杀 %d　·　Lv.%d" % [s / 60, s % 60, kills, level])
	var ws: Array = []
	for wid in player.weapons:
		var lv := player.weapon_level(String(wid))
		var mods: Array = []
		var wdef: Dictionary = GameData.WEAPONS[String(wid)]
		for m in wdef.get("mods", []):
			var mlv := player.mod_level(String(wid), String(m["id"]))
			if mlv > 0:
				mods.append("%s %d/5" % [String(m["name"]), mlv])
		var line := "%s Lv.%d（%s）" % [String(wdef["short"]), lv,
			_weapon_reach_text(wdef, player.range_mult)]
		if not mods.is_empty():
			line += "（%s）" % "、".join(mods)
		ws.append(line)
	lines.append("武器：" + ("　·　".join(ws) if not ws.is_empty() else "无"))
	var pet_name := "无"
	if player.pet != null and is_instance_valid(player.pet):
		pet_name = String(player.pet.cfg.get("short", "浮游炮"))
	lines.append("浮游炮：%s　·　兰花草：%s" % [
		pet_name, ("已解锁" if player.orchid_owned else "未解锁")])
	# 相位护盾：把"每 X 秒 / 免疫 Y 秒 / 还有多久"写清楚，方便自己核对数值（也方便验收）
	if player.aegis_owned:
		var shield_state := "%.1f 秒后就绪" % player.aegis_timer
		if player.aegis_left > 0.0:
			shield_state = "生效中，还剩 %.1f 秒" % player.aegis_left
		lines.append("相位护盾：每 %.1f 秒免疫 %.1f 秒（%s）" % [
			player.aegis_interval(), player.aegis_duration(), shield_state])
	lines.append("词条 %d 条　·　强化剂 %d 支（带代价 %d 支）" % [
		player.upgrade_count(), blessings_taken + curses_taken, curses_taken])
	return "\n".join(lines)


func is_playing() -> bool:
	return state == "playing"


## 选卡面板悬停时调用：0 = 清除。小地图会把射程画成圈。
func preview_range(r: float) -> void:
	if not is_equal_approx(range_preview, r):
		print(">>> RANGE_PREVIEW ", int(r))
	range_preview = r


## 输入映射兜底：project.godot 里的按键事件可能被序列化成某个具体 device 号（本机曾写成 16），
## 那样换台机器或换个键盘，键盘事件就对不上，按 WASD 会没反应。
## 这里统一改成 -1（匹配所有设备），保证在哪台机器上都能操作。
func _normalize_input_devices() -> void:
	var actions := ["move_left", "move_right", "move_up", "move_down", "dash", "restart", "pause"]
	for action in actions:
		if not InputMap.has_action(action):
			continue
		var events := InputMap.action_get_events(action)
		InputMap.action_erase_events(action)
		for ev in events:
			if ev is InputEventKey:
				ev.device = -1
			InputMap.action_add_event(action, ev)


# ---------------- 刷怪 ----------------

## 开始一局：计时归零，精英出场表、兰花草播种、强化剂与补给舱计时全部重置
func _start_run() -> void:
	elapsed = 0.0
	spawn_accum = 0.0
	_elite_index = 0
	_orchid_timer = 0.0
	_next_blessing = 60.0
	_next_beacon = float(GameData.BEACON["first_at"])
	beacon = null
	blessings_taken = 0
	curses_taken = 0
	_lifesteal_kills = 0
	_shake_time = 0.0
	_shake_amp = 0.0
	_clear_hitstop()
	_event_index = 0
	if damage_numbers != null:
		damage_numbers.clear_all()      # 上一局没飘完的数字不许飘进新一局
	_horde_time = 0.0
	_last_hurt_t = 0.0
	_streak_best = 0.0
	_graze_count = 0
	_max_multi = 0
	_beacons_taken = 0
	state = "playing"
	# 开局把"世界比屏幕大"这件事讲一遍：敌人是从视野外进来的，不是凭空贴脸
	hud.flash_tip("敌人从视野外涌进来 —— 盯住左下角的小地图", 9.0)


## 在玩家附近随机长出一株兰花草（太远敌人走不到，太近又看不清）
func _spawn_orchid() -> void:
	var ang := rng.randf_range(0.0, TAU)
	var dist := rng.randf_range(float(GameData.ORCHID["spawn_min"]), float(GameData.ORCHID["spawn_max"]))
	var pos: Vector2 = player.global_position + Vector2.from_angle(ang) * dist
	pos.x = clampf(pos.x, 34.0, GameData.ARENA_W - 34.0)
	pos.y = clampf(pos.y, 34.0, GameData.ARENA_H - 34.0)
	var o := ORCHID_SCENE.instantiate() as TDOrchid
	o.setup(self, player.orchid_damage(), player.orchid_life())
	o.position = pos
	add_child(o)


## 刷怪位置：**视野外一圈**，不是地图边缘。
## 地图现在 2560×1440（4 屏），玩家站在中间时离地图边缘有 600~1000px；如果还像以前那样从边界刷，
## 敌人得走上两三秒才露面，节奏会塌掉。所以改成在"相机真正看到的那块矩形"外面刷：
## 注意相机贴到地图边时会被 clamp，所以取视野中心要用 get_screen_center_position()，不能用玩家坐标。
## 四条边随机挑一条**可用的**（地图只有 2×2 屏，所以至少一条、通常三条可用）。
func _spawn_enemy(kind: String) -> void:
	# 狙手是"按概率单独骰"的，不在权重池里，所以必须自己管数量：
	# 到上限就退化成游猎，避免 8 只/秒的刷怪速率把它刷成一面炮台墙。
	if kind == "turret" and _count_kind("turret") >= GameData.TURRET_CAP:
		kind = "runner"
	elif (kind == "lobber" or kind == "beam") and _count_kind(kind) >= GameData.KEEP_CAP:
		# 站桩远程同理：它们不会主动走近，没有上限就会一直攒在视野边缘
		kind = "runner"
	# 图鉴记的是**真正刷出来的那种**：上面两处退化之后再记，别把"想刷但没刷成"的也算上
	_mark_codex("enemy", kind)
	var view := get_viewport_rect().size
	var half := view * 0.5
	var c: Vector2 = camera.get_screen_center_position()
	var pad := 46.0
	var order: Array = [0, 1, 2, 3]
	for i in 4:
		var j := rng.randi_range(i, 3)
		var tmp = order[i]
		order[i] = order[j]
		order[j] = tmp
	for side in order:
		var p := _spawn_point(int(side), c, half, pad)
		if absf(p.x - c.x) > half.x - 8.0 or absf(p.y - c.y) > half.y - 8.0:
			spawn_enemy_at(kind, p)
			return
	# 兜底：离视野最远的地图角（正常情况走不到这里，留一手免得极端位置刷在脸上）
	spawn_enemy_at(kind, _farthest_corner(c))


## 在第 side 条边外面取一个点，并 clamp 进地图
func _spawn_point(side: int, c: Vector2, half: Vector2, pad: float) -> Vector2:
	var jit := rng.randf_range(0.0, 70.0)
	var p := Vector2.ZERO
	match side:
		0:
			p = Vector2(c.x + rng.randf_range(-half.x - pad, half.x + pad), c.y - half.y - pad - jit)
		1:
			p = Vector2(c.x + rng.randf_range(-half.x - pad, half.x + pad), c.y + half.y + pad + jit)
		2:
			p = Vector2(c.x - half.x - pad - jit, c.y + rng.randf_range(-half.y - pad, half.y + pad))
		_:
			p = Vector2(c.x + half.x + pad + jit, c.y + rng.randf_range(-half.y - pad, half.y + pad))
	p.x = clampf(p.x, 26.0, GameData.ARENA_W - 26.0)
	p.y = clampf(p.y, 26.0, GameData.ARENA_H - 26.0)
	return p


## 场上某一种敌人还有几只（狙手上限用）
func _count_kind(k: String) -> int:
	var n := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and String(e.get("kind")) == k:
			n += 1
	return n


func _farthest_corner(c: Vector2) -> Vector2:
	var pts := [
		Vector2(40.0, 40.0), Vector2(GameData.ARENA_W - 40.0, 40.0),
		Vector2(40.0, GameData.ARENA_H - 40.0),
		Vector2(GameData.ARENA_W - 40.0, GameData.ARENA_H - 40.0),
	]
	var best: Vector2 = pts[0]
	for p in pts:
		if c.distance_to(p) > c.distance_to(best):
			best = p
	return best


## 在指定位置生成敌人（死亡分裂也走这里）。
## 血量按"存活时间"放大，再乘难度系数；伤害倍率一起传给敌人。
func spawn_enemy_at(kind: String, pos: Vector2) -> void:
	if state == "dead":
		return
	var e := ENEMY_SCENE.instantiate() as TDEnemy
	e.setup(kind, self, GameData.hp_mult(elapsed) * float(difficulty["hp"]),
		float(difficulty["dmg"]))
	e.position = pos
	add_child(e)
	if kind == "elite":
		Sfx.play("elite", 2.0)      # 精英出场：低频轰鸣 + 一点加音量


# ---------------- 事件回调 ----------------

func on_enemy_killed(enemy) -> void:
	kills += 1
	achievements.total_kills += 1
	# 打死"厚"的那几种给一点顿帧：普通杂兵每秒死好几个，停一下就成卡顿了，
	# 精英 / 壁垒 / 炮手的死亡是"这一波清掉了"的信号，值得停半拍。
	# 狙手和光棱不进这个名单：它们后期数量多、血薄，顿帧密度会上去（令牌桶就是在兜这个底）。
	var k := String(enemy.kind)
	if k == "elite":
		hit_stop(HITSTOP_ELITE)
		add_shake(4.0)
	elif k == "brute" or k == "mortar":
		hit_stop(HITSTOP_KILL)
	if achievements.total_kills >= 100:
		_grant("kills_100")
	xp += int(round(float(enemy.xp_value) * xp_mult))
	if player.lifesteal > 0.0:
		# 杀戮回馈：不是每杀一个就回，是攒够 LIFESTEAL_KILLS 个才回一次。
		# 计数器只在有这张卡时才走，没卡的时候不会白攒。
		_lifesteal_kills += 1
		if _lifesteal_kills >= int(GameData.LIFESTEAL_KILLS):
			_lifesteal_kills = 0
			player.heal(player.lifesteal)
	# 宝箱掉落（功能扩展 ③）
	var chance := float(GameData.CHEST_DROP.get(String(enemy.kind), 0.0))
	if rng.randf() < chance:
		_spawn_chest(enemy.global_position)
	while xp >= xp_need:
		xp -= xp_need
		level += 1
		xp_need = GameData.xp_need_for(level)
		pending_picks += 1
		Sfx.play("level")
		# 升级不回血：生命只靠"角色自带 0.3/秒 + 补给舱（主动去拿）+ 杀戮回馈（击杀才回）"，
		# 一次踩空要过好一会儿才补得回来，走位的价值依然被拉高。
	if pending_picks > 0 and state == "playing":
		_open_upgrade()


func _spawn_chest(pos: Vector2) -> void:
	var c := CHEST_SCENE.instantiate()
	c.game = self
	c.position = pos
	# 必须延后一帧：这个方法是从子弹的 body_entered 回调里链式调到的，
	# 当场 add_child 会让引擎报 "Can't change this state while flushing queries"，
	# 而且箱子可能变成"捡不起来"的状态（实测玩家一局触发过 3 次）。
	add_child.call_deferred(c)


## 玩家碰到宝箱：和升级共用同一个三选一面板
func on_chest_picked() -> void:
	pending_picks += 1
	if state == "playing":
		_open_upgrade()


# ---------------- 局内事件（空投 / 尸潮） ----------------

## 到点触发一条事件。两类都不引入新系统：
## 空投是"一个更值钱的宝箱 + 一个必须离开中心区的理由"，尸潮是"刷怪速率临时翻倍"。
func _fire_event(ev: Dictionary) -> void:
	var kind := String(ev["kind"])
	print(">>> EVENT ", kind, " t=", int(elapsed), " tip=", String(ev["tip"]))
	if hud != null:
		hud.flash_tip(String(ev["tip"]), 6.0)
	match kind:
		"airdrop":
			_spawn_airdrop()
		"horde":
			_spawn_horde()
		_:
			pass


## 空投：落在离玩家 520~900 px 的地方（小地图上一个金色标记，逼你走过去）。
## 复用宝箱节点：金光染色 + 放大 1.25 倍，捡起来还是同一次三选一。
func _spawn_airdrop() -> void:
	var ang := rng.randf_range(0.0, TAU)
	var dist := rng.randf_range(float(GameData.AIRDROP_DIST[0]), float(GameData.AIRDROP_DIST[1]))
	var p: Vector2 = player.global_position + Vector2.from_angle(ang) * dist
	p.x = clampf(p.x, 80.0, GameData.ARENA_W - 80.0)
	p.y = clampf(p.y, 80.0, GameData.ARENA_H - 80.0)
	var c := CHEST_SCENE.instantiate()
	c.game = self
	c.position = p
	c.modulate = Color(1.35, 1.2, 0.72)     # 金色：和普通掉落区分开
	c.scale = Vector2(1.25, 1.25)
	c.add_to_group("airdrop")
	add_child.call_deferred(c)
	print(">>> AIRDROP d=", int(p.distance_to(player.global_position)),
		" pos=", p.round())


## 尸潮：22 秒内刷怪翻倍 + 立刻甩 8 只出来。
## 额外那 8 只走正常刷怪取点（`_spawn_enemy`），保证在视野外，不会凭空出现在屏幕上。
func _spawn_horde() -> void:
	_horde_time = float(GameData.HORDE_TIME)
	for i in int(GameData.HORDE_BURST):
		_spawn_enemy(GameData.pick_enemy(elapsed, rng))
	print(">>> HORDE start t=", int(elapsed), " burst=", int(GameData.HORDE_BURST),
		" dur=", int(GameData.HORDE_TIME))


# ---------------- 补给舱 ----------------

## 投放一个补给舱：先取一个"视野外"的点（复用刷怪取点），再沿同一方向往外推一段。
## 推这一段是关键：不能落在屏幕边上"顺手就捡"，得是小地图上看着金点走过去的东西。
func _spawn_beacon() -> void:
	if beacon != null and is_instance_valid(beacon):
		beacon.queue_free()
	var view := get_viewport_rect().size
	var half := view * 0.5
	var c: Vector2 = camera.get_screen_center_position()
	var p := _spawn_point(rng.randi_range(0, 3), c, half, 90.0)
	var outward := (p - c).normalized()
	p += outward * rng.randf_range(120.0, 500.0)
	p.x = clampf(p.x, 80.0, GameData.ARENA_W - 80.0)
	p.y = clampf(p.y, 80.0, GameData.ARENA_H - 80.0)
	var b := BEACON_SCENE.instantiate() as TDBeacon
	b.setup(self, float(GameData.BEACON["life"]))
	b.position = p
	add_child(b)
	beacon = b
	hud.flash_tip("补给舱已投放：%d 秒内取到（小地图上的金点）" % int(GameData.BEACON["life"]), 6.0)
	print(">>> BEACON spawn t=", int(elapsed), " d=", int(p.distance_to(player.global_position)))


## 取到补给：回血 + 限时增伤（由 player 自己管计时，HUD 显示剩余秒数）
func on_beacon_collected(b) -> void:
	var heal := float(GameData.BEACON["heal"])
	var secs := float(GameData.BEACON["surge_time"])
	var pct := int(round(float(GameData.BEACON["surge_mult"]) * 100.0))
	player.heal(heal)
	player.add_surge(secs)
	Sfx.play("pickup")
	if b != null and is_instance_valid(b):
		FX.blast(self, b.global_position, 48.0, Color(1.0, 0.84, 0.42, 0.95))
	beacon = null
	_beacons_taken += 1
	if _beacons_taken >= 3:
		_grant("beacon_3")          # 捡垃圾专业户：一局取到 3 个补给
	hud.flash_tip("补给到手：生命 +%d · 全武器伤害 +%d%%（%d 秒）" % [int(heal), pct, int(secs)], 5.0)
	print(">>> BEACON pickup t=", int(elapsed), " hp=", int(player.hp), " n=", _beacons_taken)


## 光棱开火但从身边擦过去（enemy.gd 算完垂直距离后回调）：没掉血，但很近
func on_graze() -> void:
	_graze_count += 1
	print(">>> GRAZE n=", _graze_count)
	if _graze_count >= 3:
		_grant("graze")             # 头发丝那么细：擦线 3 次


## 单发子弹一次打中多个敌人（穿透或爆炸弹）：由 bullet.gd 回调
func on_multi_hit(n: int) -> void:
	if n <= _max_multi:
		return
	_max_multi = n
	print(">>> MULTI n=", n)
	if n >= 3:
		_grant("triple")            # 一发入魂三连


func on_player_hurt() -> void:
	add_shake(4.5)          # 被打了：抖一下，让"挨打"这件事有感觉
	hit_stop(HITSTOP_HURT)  # 再停半拍：挨打瞬间画面一滞，比单纯飘红更容易"感觉到"
	_last_hurt_t = elapsed  # 无伤计时从这一刻重新开始


## 相位护盾触发（每 10 秒一次）：只给一记很轻的镜头一颤。
## 不震的话"突然免疫了"完全没有实感；但它是每 10 秒一次的常态，振幅必须比挨打（4.5）小一半。
func on_aegis_triggered() -> void:
	add_shake(2.0)


## 冲刺的瞬间由 player 回调：判断附近有没有 3 只以上敌人（法尔孔战舞的第一步）
func on_player_dashed(pos: Vector2) -> void:
	if achievements.is_unlocked("falcon_dance"):
		return
	var n := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(e) and pos.distance_to(e.global_position) <= 70.0:
			n += 1
	if n >= 3:
		_dash_check = 0.3      # 0.3 秒后还活着才发（见 _process）


func on_player_died() -> void:
	if player.dash_count == 0:
		_grant("softlegs")     # 软脚虾：一次冲刺都没用就倒下
	if level >= 20:
		_grant("empty_sorrow") # 空悲切：练到 20 级还是没活过 5:00
	_grant("defeat")
	add_shake(9.0)
	_finish(false)


## ---------------- 成就 ----------------

## 解锁并弹提示。返回 true 表示这次确实是新解锁（重复触发不会重复弹）。
func _grant(ach_id: String) -> bool:
	if achievements == null or not achievements.unlock(ach_id):
		return false
	var ach_name := GameData.achievement_name(ach_id)
	if hud != null:
		# 结局那一局常在这时候解锁（软脚虾 / 空悲切 / 困难通关）——
		# 漫画盖着整块屏幕，现在弹出来等于白弹。先存着，进结算页再一起弹。
		if state == "intro" or state == "outro":
			_pending_toasts.append(ach_name)
		else:
			hud.show_achievement(ach_name)
	_save()                      # 解锁立刻落盘，中途关游戏也不丢
	print(">>> ACH ", ach_id, " ", ach_name)
	return true


# ---------------- 三选一 ----------------

func _open_upgrade() -> void:
	state = "upgrade"
	_refresh_left = 1                     # 每次弹出三选一，只给一次刷新
	hud.set_panel_title("选择一项强化")
	hud.show_upgrades(_pick_choices(3), _panel_sub(), _refresh_left > 0)


## 重抽：把三个选项重新滚一遍（每面板仅一次）
func on_refresh_pressed() -> void:
	if state != "upgrade" or _refresh_left <= 0:
		return
	_refresh_left -= 1
	hud.show_upgrades(_pick_choices(3), _panel_sub(), _refresh_left > 0)


## 面板副标题：让玩家随时知道自己在第几级、活了多久
func _panel_sub() -> String:
	var s := int(elapsed)
	return "Lv.%d　·　存活 %d:%02d　·　击杀 %d" % [level, s / 60, s % 60, kills]


## 每 60 秒一次：2 支微量强化剂 + 1 支带代价的，打乱顺序后三选一
## 注意：调用点在 _process 里（那里还有"离终点不到 5 秒就不开"的判断）
func _open_blessing() -> void:
	state = "blessing"
	hud.set_panel_title("强化剂 · 注射一支（每 60 秒一次）")
	hud.show_upgrades(_pick_blessings(), _panel_sub(), false)   # 强化剂不给重抽


func _pick_blessings() -> Array:
	var out: Array = []
	var blessings: Array = GameData.BLESSINGS.duplicate()
	blessings.shuffle()
	for i in 2:
		var b: Dictionary = blessings[i]
		out.append({
			"kind": "blessing", "id": String(b["id"]),
			"name": String(b["name"]),
			"detail": String(b["desc"]),
			"stat": String(b["stat"]), "delta": float(b["delta"]),
		})
	var curses: Array = GameData.CURSES.duplicate()
	curses.shuffle()
	var c: Dictionary = curses[0]
	out.append({
		"kind": "curse", "id": String(c["id"]),
		"name": String(c["name"]),
		"detail": "%s\n代价：%s" % [String(c["desc"]), String(c["cost"])],
		"stat": String(c["stat"]), "delta": float(c["delta"]),
		"cost_stat": String(c["cost_stat"]), "cost_delta": float(c["cost_delta"]),
	})
	out.shuffle()          # 带代价那支的位置不固定，别让人一眼认出"第三张就是亏的"
	# 图鉴：强化剂"在面板里出现过"就算见过（不要求真的选它）
	for card in out:
		_mark_codex("blessing", String(card["id"]))
	return out


## 开局第一步：主武器三选一。
## 为什么要有这一步：三槽 × 七把枪，如果每局都从步枪开局，前三局基本一模一样；
## 换成"开局三选一"，同一套内容能多出一倍的开局差异，而且不用新增任何一把武器。
##
## 但三把**不能全随机**：慢枪（精确步枪 1.3 发/秒、榴弹 1.1）开局会让前 90 秒完全没有节奏，
## 而这一局只有 5 分钟——开局的 90 秒太贵了。所以固定保证三张里至少有一把高射速枪
## （步枪 4.5 / 冲锋枪 9.0），另外两张完全随机。高射速那把不固定位置。
func _open_weapon_select() -> void:
	state = "weapon_select"
	var fast := ["rifle", "smg"]
	var offer: Array = [String(fast[rng.randi_range(0, fast.size() - 1)])]
	var rest: Array = []
	for wid in GameData.WEAPONS.keys():
		if not offer.has(String(wid)):
			rest.append(String(wid))
	rest.shuffle()
	for i in mini(2, rest.size()):
		offer.append(rest[i])
	offer.shuffle()
	var cards: Array = []
	for wid in offer:
		_mark_codex("weapon", String(wid))      # 图鉴：出现在开局三选一里就算见过
		var w: Dictionary = GameData.WEAPONS[wid]
		var reach := _weapon_reach_text(w)
		# 没有适配组合的武器不写"适配：无"，省一行噪音
		var syn := String(w.get("synergy", "无"))
		var extra := "" if syn == "无" else "\n适配：%s" % syn
		cards.append({
			"kind": "start_weapon", "id": String(wid),
			"name": String(w["name"]),
			"detail": "%s\n伤害 %d · 射速 %.1f 次/秒 · %s%s" % [
				String(w.get("desc", "")), int(w["damage"]), float(w["rate"]),
				reach, extra],
		})
	_start_cards(cards, "选择主武器（三选一 · 局内最多带 3 把）")


## 开局三选一：输出 / 加 buff / 挡子弹
func _open_pet_select() -> void:
	state = "pet_select"
	var cards: Array = []
	for p in GameData.PETS:
		_mark_codex("pet", String(p["id"]))     # 图鉴：浮游炮这一页开局就全亮了
		cards.append({
			"kind": "pet", "id": String(p["id"]),
			"name": String(p["name"]),
			"detail": String(p["desc"]),
		})
	_start_cards(cards, "选择你的浮游炮（只能选一个，之后不能更换）")


## 开局的两个三选一共用这一段：面板标题 + 选项。
## 单独抽出来是因为测试脚本只认这一行来判断"该自动往下走了"，两处复用才不会漏。
func _start_cards(cards: Array, title: String) -> void:
	hud.set_panel_title(title)
	hud.show_upgrades(cards, "", false)     # 开局不给刷新：还没开局，没什么可挑的


func _pick_choices(count: int) -> Array:
	var pool: Array = []
	for u in GameData.UPGRADES:
		var uid := String(u["id"])
		# 已经叠满的词条不再进池，避免抽出"选了也没用"的死卡
		if uid == "multishot" and player.extra_shots >= 3:
			continue
		if uid == "crit" and player.crit_chance >= 0.8:
			continue
		if uid == "summon" and player.summon_lv >= 2:
			continue          # 通灵卡最多 2 张
		pool.append({
			"kind": "upgrade", "id": uid,
			"name": String(u["name"]),
			"detail": "效果：" + String(u["short"]),
		})
	var slots := "%d / %d" % [player.weapons.size(), GameData.MAX_WEAPONS]
	if player.weapons.size() < GameData.MAX_WEAPONS:
		for wid in GameData.WEAPONS.keys():
			if player.weapons.has(wid):
				continue
			var w: Dictionary = GameData.WEAPONS[wid]
			var dps := int(round(float(w["damage"]) * float(w["rate"])))
			pool.append({
				"kind": "weapon", "id": String(wid),
				"name": "新武器：" + String(w["short"]),
				"detail": "攻击：%s\n适配：%s　·　武器槽 %s（最多 %d 把）\n获得后 Lv.1 / 5，最多再强化 4 次" % [
					String(w.get("desc", "")), String(w.get("synergy", "无")),
					slots, GameData.MAX_WEAPONS,
				],
			})
	# 已持有武器的两条线：**升级**（等级 1→5）和 **适配强化**（各 5 级，满级追加 bonus）
	for wid in player.weapons:
		var wdef: Dictionary = GameData.WEAPONS[wid]
		var mods: Array = wdef.get("mods", [])
		# ① 武器升级：和强化完全独立的一条线
		var lv_now := player.weapon_level(wid)
		if lv_now < int(GameData.MAX_WEAPON_LEVEL):
			pool.append({
				"kind": "weapon_level", "id": String(wid),
				"name": "武器升级：%s Lv.%d → Lv.%d" % [String(wdef["short"]), lv_now, lv_now + 1],
				"detail": "基础数值：伤害 +8%%、攻速 +4%%\n（和这把武器的适配强化是两条独立的线）",
			})
		# ② 适配强化：每把武器都有，自己最多 5 级
		if mods.is_empty():
			continue
		var avail: Array = []
		for m in mods:
			if player.mod_level(String(wid), String(m["id"])) < int(GameData.MAX_WEAPON_LEVEL):
				avail.append(m)
		if avail.is_empty():
			continue
		var pick: Dictionary = avail[rng.randi_range(0, avail.size() - 1)]
		var mod_lv := player.mod_level(String(wid), String(pick["id"]))
		var max_lv := int(GameData.MAX_WEAPON_LEVEL)
		var bonus_text := ""
		if pick.has("bonus"):
			var b: Dictionary = pick["bonus"]
			if mod_lv + 1 >= max_lv:
				bonus_text = "满级追加：%s" % String(b["desc"])
			else:
				bonus_text = "满级追加：%s（还差 %d 级）" % [String(b["desc"]), max_lv - mod_lv - 1]
		pool.append({
			"kind": "weapon_mod", "id": String(wid), "mod_id": String(pick["id"]),
			"name": "%s · %s" % [String(wdef["short"]), String(pick["name"])],
			"detail": "强化 %d/%d → %d/%d　·　武器 Lv.%d\n效果：%s\n%s" % [
				mod_lv, max_lv, mod_lv + 1, max_lv, lv_now,
				String(pick["desc"]), bonus_text,
			],
		})

	# 兰花草（被动）：先解锁，再分别升级"花期 / 播种 / 增殖"
	if not player.orchid_owned:
		pool.append({
			"kind": "orchid", "id": "unlock", "name": "被动：兰花草",
			"detail": "每 10 秒在附近长出一株，敌人靠近会被灼伤；5 秒后枯萎，最多 3 株",
		})
	else:
		var max_lv := int(GameData.ORCHID["max_level"])
		var lv_life := int(player.orchid_lv["life"])
		var lv_int := int(player.orchid_lv["interval"])
		var lv_cap := int(player.orchid_lv["cap"])
		if lv_life < max_lv:
			pool.append({
				"kind": "orchid", "id": "life",
				"name": "兰花草 · 花期 +4 秒",
				"detail": "Lv.%d / %d：从 %.1f 秒延长到 %.1f 秒" % [
					lv_life, max_lv, player.orchid_life(),
					player.orchid_life() + float(GameData.ORCHID["life_step"])],
			})
		if lv_int < max_lv and player.orchid_interval() > float(GameData.ORCHID["interval_min"]) + 0.01:
			pool.append({
				"kind": "orchid", "id": "interval",
				"name": "兰花草 · 播种更快",
				"detail": "Lv.%d / %d：间隔从 %.1f 秒缩短到 %.1f 秒" % [
					lv_int, max_lv, player.orchid_interval(),
					maxf(player.orchid_interval() - float(GameData.ORCHID["interval_step"]),
						float(GameData.ORCHID["interval_min"]))],
			})
		if lv_cap < max_lv:
			pool.append({
				"kind": "orchid", "id": "cap",
				"name": "兰花草 · 数量上限 +1",
				"detail": "Lv.%d / %d：上限从 %d 株提高到 %d 株，并立刻补种一株" % [
					lv_cap, max_lv, player.orchid_cap(), player.orchid_cap() + 1],
			})

	# 相位护盾（被动）：先解锁，再分别升级"间隔 / 时长"。
	# 和兰花草同一个套路：解锁卡只出现一次，升级卡在两条线各自没满级时都在池里。
	if not player.aegis_owned:
		pool.append({
			"kind": "aegis", "id": "unlock", "name": "被动：相位护盾",
			"detail": "每 %.0f 秒相位化 %.0f 秒，这 %.0f 秒内免疫一切伤害\n（可再升级：间隔更短 / 相位更久）" % [
				float(GameData.AEGIS["interval"]), float(GameData.AEGIS["duration"]),
				float(GameData.AEGIS["duration"])],
		})
	else:
		var ag_max := int(GameData.AEGIS["max_level"])
		var ag_int := int(player.aegis_lv["interval"])
		var ag_dur := int(player.aegis_lv["duration"])
		if ag_int < ag_max:
			pool.append({
				"kind": "aegis", "id": "interval",
				"name": "相位护盾 · 间隔更短",
				"detail": "Lv.%d / %d：间隔从 %.1f 秒缩短到 %.1f 秒" % [
					ag_int, ag_max, player.aegis_interval(),
					maxf(player.aegis_interval() - float(GameData.AEGIS["interval_step"]),
						float(GameData.AEGIS["interval_min"]))],
			})
		if ag_dur < ag_max:
			pool.append({
				"kind": "aegis", "id": "duration",
				"name": "相位护盾 · 相位更久",
				"detail": "Lv.%d / %d：时长从 %.1f 秒延长到 %.1f 秒" % [
					ag_dur, ag_max, player.aegis_duration(),
					minf(player.aegis_duration() + float(GameData.AEGIS["duration_step"]),
						float(GameData.AEGIS["duration_max"]))],
			})

	# 兜底：万一池子被过滤空了，至少给出伤害卡，不能让面板卡在 0 个选项
	if pool.is_empty():
		pool.append({"kind": "upgrade", "id": "damage", "name": "杀伤强化", "detail": "效果：伤害 +15%"})
	pool.shuffle()
	var out: Array = []
	for i in mini(count, pool.size()):
		out.append(pool[i])
	# 图鉴：只有**真被摆到面板上**的那几张算"见过"。
	# （池子里有 ≠ 玩家看得到：池子每轮最多抽 3 张，武器卡还可能排在第 4 张之后）
	for c in out:
		if String(c["kind"]) == "weapon":
			_mark_codex("weapon", String(c["id"]))
	return out


func on_upgrade_picked(choice: Dictionary) -> void:
	if choice["kind"] == "start_weapon":
		player.set_starting_weapon(String(choice["id"]))
		print(">>> START_WPN ", String(choice["id"]))
		_open_pet_select()
		return
	if choice["kind"] == "pet":
		player.give_pet(String(choice["id"]))
		hud.hide_controls()
		hud.hide_upgrades()
		_start_run()
		return
	if choice["kind"] == "blessing" or choice["kind"] == "curse":
		_apply_choice_stat(String(choice["stat"]), float(choice["delta"]))
		if choice["kind"] == "curse":
			_apply_choice_stat(String(choice["cost_stat"]), float(choice["cost_delta"]))
			curses_taken += 1
		else:
			blessings_taken += 1
		hud.hide_upgrades()
		state = "playing"
		return
	if choice["kind"] == "orchid":
		if String(choice["id"]) == "unlock":
			player.orchid_owned = true
			_orchid_timer = minf(_orchid_timer, 0.5)      # 解锁后别等满 10 秒，马上长一株
		else:
			player.upgrade_orchid(String(choice["id"]))
			if String(choice["id"]) == "cap":
				_spawn_orchid()                            # 上限升级顺手补种，立刻能看见效果
	elif choice["kind"] == "aegis":
		if String(choice["id"]) == "unlock":
			player.aegis_owned = true
			# 拿到后第一次相位化要等满一个间隔：这张卡不能当"立刻无敌 2 秒"的救命卡用
			player.aegis_timer = player.aegis_interval()
			hud.flash_tip("相位护盾：每 %.0f 秒免疫 %.0f 秒 —— 等它转好" % [
				player.aegis_interval(), player.aegis_duration()], 3.5)
		else:
			player.upgrade_aegis(String(choice["id"]))
	elif choice["kind"] == "weapon_level":
		player.add_weapon_level(String(choice["id"]))
	elif choice["kind"] == "weapon_mod":
		var wdef: Dictionary = GameData.WEAPONS[String(choice["id"])]
		for m in wdef.get("mods", []):
			if String(m["id"]) == String(choice["mod_id"]):
				player.add_weapon_mod(String(choice["id"]), m)
				break
	elif choice["kind"] == "weapon":
		player.add_weapon(String(choice["id"]))
		if player.weapons.size() >= GameData.MAX_WEAPONS:
			_grant("three_weapons")
	elif String(choice["id"]) == "xp":
		xp_mult += 0.15
	else:
		player.apply_upgrade(String(choice["id"]))

	pending_picks -= 1
	if pending_picks > 0:
		_open_upgrade()
		return

	hud.hide_upgrades()
	state = "playing"


## 强化剂统一入口：xp 走 game 自己的倍率，其余交给 player
func _apply_choice_stat(stat: String, delta: float) -> void:
	if stat == "xp":
		xp_mult = maxf(xp_mult + delta, 0.3)
	else:
		player.apply_stat(stat, delta)


# ---------------- 成就条件（玩梗那几条） ----------------

## 4 Hz 调用：这几条都是"现在是不是这个状态"，不需要每帧算
func _check_achievements() -> void:
	# 通灵：浮游炮养到 5 级（词条数 + 通灵卡）
	if not achievements.is_unlocked("summon") and player.pet != null and is_instance_valid(player.pet):
		if int(player.pet.stats()["level"]) >= 5:
			_grant("summon")
	# 饭后闲步：活到 2:00，一次冲刺都没按过
	if not achievements.is_unlocked("stroll") and elapsed >= 120.0 and player.dash_count == 0:
		_grant("stroll")
	# 乌兰巴托在下雨：同屏敌方子弹数过线
	if not achievements.is_unlocked("rain") and _hostile_bullets() >= int(GameData.ACH_RAIN_BULLETS):
		_grant("rain")
	# 这把枪我认了：任意一把武器练满 5 级（武器升级和适配强化是两条线，这里看第一条）
	if not achievements.is_unlocked("max_weapon") \
			and player.max_weapon_level() >= int(GameData.MAX_WEAPON_LEVEL):
		_grant("max_weapon")
	# 一辈子只干一件事：任意一条适配强化升满（升满会追加 bonus，所以是真质变）
	if not achievements.is_unlocked("mod_master") \
			and player.max_mod_level() >= int(GameData.MAX_WEAPON_LEVEL):
		_grant("mod_master")
	# 六十秒真男人：从上次受伤到现在满 60 秒。开局 60 秒内一次没挨打也算。
	var streak := elapsed - _last_hurt_t
	_streak_best = maxf(_streak_best, streak)
	if not achievements.is_unlocked("untouched_60") and streak >= 60.0:
		_grant("untouched_60")
	# 满汉全席：跨局累计击杀 1000（total_kills 存在存档里）
	if not achievements.is_unlocked("kills_1000") and achievements.total_kills >= 1000:
		_grant("kills_1000")
	# 先过中门再谈未来：从运输机机舱里横穿
	_check_mid_gate()


## 场上敌方子弹数（不放组里，直接数子节点：子弹都挂在 TDGame 下面）
func _hostile_bullets() -> int:
	var n := 0
	for c in get_children():
		if c is TDBullet and (c as TDBullet).hostile:
			n += 1
	return n


## "先过中门"：把玩家坐标换到机身坐标系里，看有没有从机舱一侧走到另一侧。
## 只认"在机身宽度以内"的穿越（|v| 在 90~140 之间），所以绕着船壳外面走一圈不算。
func _check_mid_gate() -> void:
	if achievements.is_unlocked("mid_gate"):
		return
	var local: Vector2 = (player.global_position - ARENA.WRECK_C).rotated(-ARENA.WRECK_ROT)
	if local.x < -100.0 or local.x > 300.0:
		return                      # 只认机身中段（机舱），机首/机尾不算
	if absf(local.y) < 90.0 or absf(local.y) > 140.0:
		return                      # 还没贴到舱壁，或者已经从外面绕过去了
	var side := 1 if local.y > 0.0 else -1
	if _mid_side != 0 and side != _mid_side:
		_grant("mid_gate")
	_mid_side = side


# ---------------- 结算与存档 ----------------

## 源氏：手上所有武器都是近战，且至少有一把。
## 武器只增不减，所以"通关这一帧全近战"就等于"整局没碰过远程武器"。
func _melee_only_equipped() -> bool:
	if player == null or player.weapons.is_empty():
		return false
	for w in player.weapons:
		if not GameData.is_melee(String(w)):
			return false
	return true


func _finish(won: bool) -> void:
	if state == "dead" or state == "outro":
		return
	_won = won
	# 唯一的难度向成就：困难模式活满 5:00
	if won and String(difficulty["id"]) == "hard":
		_grant("champion")
	# 普通人也有春天：普通难度通关。和困难那条分开——
	# 先给一个"我终于赢了一次"的锚点，再让人自己往困难上撞。
	if won and String(difficulty["id"]) == "normal":
		_grant("normal_clear")
	# 源氏：通关时手上只有近战武器。判定放在"赢的那一帧"，因为武器拿进来就卸不掉，
	# 所以"此刻全近战"等价于"整局没用过远程武器"——不用逐帧记账。
	if won and _melee_only_equipped():
		_grant("genji")
	best_time = maxf(best_time, elapsed)
	best_kills = maxi(best_kills, kills)
	print(">>> FINISH won=", won, " t=", elapsed, " kills=", kills, " lvl=", level,
		" hp=", int(player.hp), " melee_only=", _melee_only_equipped(),
		" weapons=", player.weapons)
	_save()
	_clear_hitstop()
	if damage_numbers != null:
		damage_numbers.clear_all()      # 结算时半空里的数字不许飘到漫画上
	hud.hide_upgrades()
	hud.hide_title()
	hud.hide_pause()
	# 先放两页结局漫画，再进结算页（state 在漫画期间是 outro，战场照样冻着）
	var pages: Array = (TDComic.OUTRO_WIN if won else TDComic.OUTRO_LOSE).duplicate(true)
	if not won:
		# 倒下那张的腕上投影显示"还剩多少秒"——这一局的真实数字，不是写死的
		pages[0]["holo"] = _mmss(GameData.RUN_TIME - elapsed)
	_open_comic(pages, "end")


## 结局漫画放完才进结算：保证成就提示（晋级/未回收）一定看得见
func _show_settlement() -> void:
	state = "dead"
	hud.show_death(_won, elapsed, GameData.RUN_TIME, kills, best_time, best_kills,
		String(difficulty["name"]), achievements.count(), achievements.total())
	for n in _pending_toasts:
		hud.show_achievement(String(n))
	_pending_toasts.clear()


func _mmss(sec: float) -> String:
	var s := int(maxf(sec, 0.0))
	return "%d:%02d" % [s / 60, s % 60]


func _refresh_hud() -> void:
	if hud == null or player == null:
		return
	hud.update_all({
		"hp": player.hp,
		"max_hp": player.max_hp,
		"elapsed": elapsed,
		"target": GameData.RUN_TIME,
		"level": level,
		"xp": xp,
		"xp_need": xp_need,
		"kills": kills,
		"surge": player.surge_timer,
		"dash_cd": player.dash_cd,
		"dash_max": player.dash_cooldown_total(),
		"aegis_on": player.aegis_owned,
		"aegis_cd": player.aegis_timer,
		"aegis_left": player.aegis_left,
	})


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("record", "best_time", best_time)
	cfg.set_value("record", "best_kills", best_kills)
	cfg.set_value("record", "difficulty", String(difficulty["id"]))   # 下次打开还是这档
	achievements.save_to(cfg)
	codex.save_to(cfg)          # 图鉴只写"见过的"（没见过的用默认值，读的时候不用遍历全表）
	# 设置单独一段：旧存档没有这段，读的时候给默认值，不会把老存档读坏
	cfg.set_value("settings", "master", master_vol)
	cfg.set_value("settings", "music", music_vol)
	cfg.set_value("settings", "sfx", sfx_vol)
	cfg.set_value("settings", "ambient", ambient_vol)
	cfg.set_value("settings", "shake", shake_on)
	cfg.set_value("settings", "fullscreen", fullscreen_on)
	cfg.save(save_path)


func _load_save() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(save_path) != OK:
		return          # 第一次玩：没有存档，成就和记录都从零开始
	best_time = float(cfg.get_value("record", "best_time", -1.0))
	if best_time < 0.0:
		# 旧存档只有 best_wave（8 波 × 25 秒）：折算成存活时间，别让老记录直接归零
		best_time = minf(float(cfg.get_value("record", "best_wave", 0)) * 25.0, GameData.RUN_TIME)
	best_kills = int(cfg.get_value("record", "best_kills", 0))
	difficulty = GameData.difficulty_by_id(String(cfg.get_value("record", "difficulty", "normal")))
	achievements.load_from(cfg)
	codex.load_from(cfg)
	# 设置（旧存档没有 [settings] 段 → 全是默认值：音量 1.0、震屏开、全屏关）
	master_vol = clampf(float(cfg.get_value("settings", "master", 1.0)), 0.0, 1.0)
	music_vol = clampf(float(cfg.get_value("settings", "music", 1.0)), 0.0, 1.0)
	sfx_vol = clampf(float(cfg.get_value("settings", "sfx", 1.0)), 0.0, 1.0)
	ambient_vol = clampf(float(cfg.get_value("settings", "ambient", 1.0)), 0.0, 1.0)
	shake_on = bool(cfg.get_value("settings", "shake", true))
	fullscreen_on = bool(cfg.get_value("settings", "fullscreen", false))