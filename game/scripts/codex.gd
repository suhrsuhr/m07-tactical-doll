class_name TDCodex
extends RefCounted
## 图鉴的"记住见过谁"。
## 和 TDAchievements 一样：只碰数据、不碰节点，也不自己读写文件（ConfigFile 由 game 传进来）。
##
## "见过"的门槛故意放低：**在局内出现过就算**（开局三选一的卡、升级池里的武器卡、
## 每 60 秒的强化剂面板、刷出来的敌人），不要求拿到、也不要求打死。
## 理由很实际：如果要求"拿到过"，图鉴就会变成"运气好不好"的收集，
## 而它本来该回答的是"这个游戏里到底有些什么东西"。

const GROUPS := ["weapon", "enemy", "blessing", "pet"]

var seen := {}          # "组:id" -> true


## 记一条。返回 true 表示"这次是新出现的"，用来决定要不要顺手存档。
func mark(group: String, id: String) -> bool:
	var key := "%s:%s" % [group, id]
	if seen.has(key):
		return false
	seen[key] = true
	return true


func has(group: String, id: String) -> bool:
	return seen.has("%s:%s" % [group, id])


## 某一类收录了几条 / 一共几条。**总数从 GameData 现数**，不写死——
## 以后加一把武器、加一种敌人，图鉴的"x / y"自己就对了，不用改这里。
func count(group: String) -> int:
	var n := 0
	for id in ids_of(group):
		if has(group, String(id)):
			n += 1
	return n


func total(group: String) -> int:
	return ids_of(group).size()


func count_all() -> int:
	var n := 0
	for g in GROUPS:
		n += count(g)
	return n


func total_all() -> int:
	var n := 0
	for g in GROUPS:
		n += total(g)
	return n


## 每一类有哪些 id。顺序就是 data.gd 里的顺序（武器按射程从近到远、敌人按出现时间），
## 所以图鉴的排列不用另外维护一份。
func ids_of(group: String) -> Array:
	match group:
		"weapon":
			return GameData.WEAPONS.keys()
		"enemy":
			return GameData.ENEMIES.keys()
		"blessing":
			var out: Array = []
			for b in GameData.BLESSINGS:
				out.append(String(b["id"]))
			for c in GameData.CURSES:
				out.append(String(c["id"]))
			return out
		"pet":
			var pets: Array = []
			for p in GameData.PETS:
				pets.append(String(p["id"]))
			return pets
	return []


## 存档只写"见过的"（没见过的用默认 false，读的时候不用遍历全表）
func save_to(cfg: ConfigFile) -> void:
	for k in seen.keys():
		cfg.set_value("codex", String(k), true)


func load_from(cfg: ConfigFile) -> void:
	if not cfg.has_section("codex"):
		return
	for k in cfg.get_section_keys("codex"):
		if bool(cfg.get_value("codex", k, false)):
			seen[String(k)] = true