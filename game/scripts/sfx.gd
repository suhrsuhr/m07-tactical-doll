extends Node
## 音效总控（Autoload 名：Sfx）。
## 12 种音效 + 1 段环境底噪全部由 `.tools/gen_sfx.py` 合成，三层 BGM 由 `.tools/gen_bgm.py` 合成，
## 没有外部素材——所以"零外部素材"这条依然成立。
##
## 三个设计点：
##   1. **8 路播放器池**：射击 / 命中这种一秒好几次的音不能各开一个播放器，否则节点数会乱涨；
##      池子用完就从最旧的开始复用（最旧的本来也快放完了）。
##   2. **每种音效有最小间隔**：同屏 40 只怪时命中音会 20+ 次/秒，不限流就是一片糊。
##   3. **射击 / 命中带随机音高**：同一个采样重复 2000 次会听出"电子味"，±6% 的随机就够了。
##
## 为什么用 `load()` 而不是 `preload()`：preload 在**脚本解析时**就要解析资源，
## 而全新克隆（没有 .import / .godot 缓存）第一次打开工程时，wav 还没被导入，
## preload 会直接让这个脚本解析失败、连带 autoload 建不起来（实测就是这样）。
## 改成 `_ready` 里 load + 空判断之后，最坏情况只是"这一次没声音"，不会报错。

const PATHS := {
	"shoot": "res://audio/shoot.wav",
	"hit": "res://audio/hit.wav",
	"die": "res://audio/die.wav",
	"hurt": "res://audio/hurt.wav",
	"pickup": "res://audio/pickup.wav",
	"level": "res://audio/level.wav",
	"elite": "res://audio/elite.wav",
	"hum": "res://audio/hum.wav",
	"boom": "res://audio/boom.wav",
	"radio": "res://audio/radio.wav",
	"slash": "res://audio/slash.wav",
	"shield": "res://audio/shield.wav",
}
const AMBIENT_PATH := "res://audio/ambient.wav"

## 自适应 BGM：三层循环同时播放，只靠音量交叉淡入淡出来表达紧张度。
## 三层是同一份乐谱主轴（96 BPM / 20 秒 / 同样的和弦进行）叠出来的，
## 所以任意组合都在拍上；只开第 0 层也成立（标题界面就是这样）。
const MUSIC_PATHS := [
	"res://audio/bgm_l0.wav",     # 底鼓 + 铺底 + 贝斯：一直在
	"res://audio/bgm_l1.wav",     # 琶音 + 踩镲 + 四拍底鼓：场上人多时进来
	"res://audio/bgm_l2.wav",     # 失真重音 + 军鼓 + 十六分镲：尸潮 / 血少 / 收尾
]
const MUSIC_DB := [-14.0, -11.0, -9.5]
const MUSIC_FADE := 1.5           # 层间淡入淡出秒数（太短会"啪"，太长会跟不上战况）

## 音量（dB）。hurt / level / pickup 要压在音乐感最强的位置，shoot / hit 必须往后躲
const VOLUME := {
	"shoot": -11.0, "hit": -17.0, "die": -13.0,
	"hurt": -5.0, "pickup": -7.0, "level": -6.0, "elite": -7.0,
	"hum": -19.0, "boom": -8.0, "radio": -7.0, "slash": -8.0,
	"shield": -10.0,
}

## 最小间隔（秒）
const MIN_GAP := {
	"shoot": 0.045, "hit": 0.035, "die": 0.05,
	"hurt": 0.05, "pickup": 0.1, "level": 0.2, "elite": 0.5,
	"boom": 0.3, "radio": 0.1, "slash": 0.12,
	"shield": 0.5,
}

## 随机音高幅度（1.0 = 不变调）
const PITCH_JITTER := {"shoot": 0.06, "hit": 0.08, "die": 0.05}

const AMBIENT_DB := -23.0
const VOICES := 8

## 三条总线：Master → SFX / Ambient。设置面板的三条滑条直接改总线音量，
## 而不是逐个播放器改——播放器是从池子里轮换的，逐个改一定会漏。
const BUS_SFX := "SFX"
const BUS_AMB := "Ambient"
const BUS_MUSIC := "Music"

var _players: Array = []
var _next := 0
var _last := {}
var _streams := {}
var _ambient: AudioStreamPlayer
var _loops := {}         # id -> 正在循环的播放器（开场漫画的哼歌走这里）
var _clock := 0.0        # 游戏内时间（不是墙钟）：限流按游戏时间算，快进/掉帧都不会变味
var _music: Array = []   # 3 个 AudioStreamPlayer，和 MUSIC_PATHS 一一对应
var _music_gain := [0.0, 0.0, 0.0]   # 当前实际增益（0~1）
var _music_want := [0.0, 0.0, 0.0]   # 目标增益


## 取一条总线，没有就建（总线布局没有落成资源文件，所以只能运行时保证存在）
func _ensure_bus(bus_name: String) -> int:
	if bus_name == "Master":
		return 0
	var idx := AudioServer.get_bus_index(bus_name)
	if idx >= 0:
		return idx
	idx = AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, bus_name)
	AudioServer.set_bus_send(idx, "Master")
	return idx


## 线性音量 0~1 → 总线。0 直接静音（linear_to_db(0) 是 -inf，会把总线推出有效范围）
func set_bus_linear(bus_name: String, v: float) -> void:
	var idx := _ensure_bus(bus_name)
	var x := clampf(v, 0.0, 1.0)
	AudioServer.set_bus_mute(idx, x <= 0.002)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(x, 0.002)))


func _process(delta: float) -> void:
	_clock += delta
	_update_music(delta)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS      # 暂停/结算时也让它继续（音效很短）
	_ensure_bus(BUS_SFX)
	_ensure_bus(BUS_AMB)
	_ensure_bus(BUS_MUSIC)
	for id in PATHS:
		var s: AudioStream = load(String(PATHS[id]))
		if s != null:
			_streams[id] = s
	for i in VOICES:
		var p := AudioStreamPlayer.new()
		p.bus = BUS_SFX
		add_child(p)
		_players.append(p)
	# 环境音：8 秒一段，放完自动接上（比依赖导入时的 loop 设置更稳）
	var amb: AudioStream = load(AMBIENT_PATH)
	if amb != null:
		_ambient = AudioStreamPlayer.new()
		_ambient.stream = amb
		_ambient.bus = BUS_AMB
		_ambient.volume_db = AMBIENT_DB
		_ambient.finished.connect(_ambient.play)
		add_child(_ambient)
		_ambient.play()
	_start_music()


## 起 BGM：三层同时 play()，之后永不停、永不 seek，只改音量。
## 为什么不用 finished 重播（环境音那种做法）：重播的时机取决于"上一圈放完那一下"
## 在哪个音频块里被检测到，三层的误差会一点点累积，几十秒后就错半拍。
## 改成把 loop 标在 AudioStreamWAV 资源上、交给引擎做采样级循环，三层就永远锁死。
func _start_music() -> void:
	for i in MUSIC_PATHS.size():
		var s: AudioStream = load(String(MUSIC_PATHS[i]))
		if s == null:
			continue
		if s is AudioStreamWAV:
			var w := s as AudioStreamWAV
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			w.loop_begin = 0
			w.loop_end = int(round(w.get_length() * float(w.mix_rate)))
		var p := AudioStreamPlayer.new()
		p.stream = s
		p.bus = BUS_MUSIC
		p.volume_db = -80.0
		add_child(p)
		p.play()
		_music.append(p)
	_music_gain[0] = 1.0
	_music_want[0] = 1.0


## 0 = 只有底噪层；1 = 三层全开。由 game.gd 按"场上人数 / 血量 / 尸潮 / 收尾"算。
## base 是整个音乐的总开关（0~1）：剧情漫画期间要压到 0——那几页有自己的哼歌和爆炸，
## 底下再垫一个底鼓就串味了。分层增益都乘 base，所以压到 0 就是整条音乐淡出。
func set_music_tension(t: float, base: float = 1.0) -> void:
	var x := clampf(t, 0.0, 1.0)
	var b := clampf(base, 0.0, 1.0)
	_music_want[0] = b
	_music_want[1] = smoothstep(0.18, 0.60, x) * b
	_music_want[2] = smoothstep(0.55, 0.95, x) * b


func music_gain(i: int) -> float:
	if i < 0 or i >= _music_gain.size():
		return 0.0
	return float(_music_gain[i])


func _update_music(delta: float) -> void:
	if _music.is_empty():
		return
	var step := delta / MUSIC_FADE
	for i in _music.size():
		var g := move_toward(float(_music_gain[i]), float(_music_want[i]), step)
		_music_gain[i] = g
		var p := _music[i] as AudioStreamPlayer
		# 增益 0 时留 -80 dB 而不是 stop()：播放器一停，就再也对不齐另外两层了
		p.volume_db = float(MUSIC_DB[i]) + linear_to_db(clampf(g, 0.0001, 1.0))


func play(id: String, volume_offset: float = 0.0) -> void:
	if not _streams.has(id) or _players.is_empty():
		return
	if _clock - float(_last.get(id, -99.0)) < float(MIN_GAP.get(id, 0.05)):
		return
	_last[id] = _clock
	var p := _players[_next] as AudioStreamPlayer
	_next = (_next + 1) % _players.size()
	p.stream = _streams[id]
	p.volume_db = float(VOLUME.get(id, -10.0)) + volume_offset
	var jitter := float(PITCH_JITTER.get(id, 0.0))
	p.pitch_scale = randf_range(1.0 - jitter, 1.0 + jitter)
	p.play()


## 循环播放（目前只有开场漫画的哼歌用）。
## 和 ambient 一样靠 finished 重放，而不是依赖导入时写进 wav 的 loop 标记——
## 那份标记在全新克隆第一次导入时还没生成，靠它会有一半概率只响一遍。
func play_loop(id: String, db_offset: float = 0.0) -> void:
	if not _streams.has(id) or _loops.has(id):
		return
	var p := AudioStreamPlayer.new()
	p.stream = _streams[id]
	p.bus = BUS_SFX
	p.volume_db = float(VOLUME.get(id, -12.0)) + db_offset
	p.finished.connect(_on_loop_finished.bind(p, id))
	add_child(p)
	_loops[id] = p
	p.play()


func stop_loop(id: String) -> void:
	if not _loops.has(id):
		return
	var p: AudioStreamPlayer = _loops[id]
	_loops.erase(id)
	p.stop()
	p.queue_free()


func _on_loop_finished(p: AudioStreamPlayer, id: String) -> void:
	if _loops.get(id) == p and is_instance_valid(p):
		p.play()