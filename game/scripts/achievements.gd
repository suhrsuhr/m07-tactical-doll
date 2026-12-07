class_name TDAchievements
extends RefCounted
## 成就与累计数据。
## 只做两件事：remember 哪些成就已解锁、记住跨局累计击杀数。
## 弹提示归 hud 管，什么时候解锁归 game 管——这里不碰节点，方便单独测。

var unlocked := {}          # 成就 id -> true
var total_kills := 0        # 跨局累计击杀（存档里持久化）


## 解锁一个成就。返回 true 表示"这次是新解锁"，只有新解锁才值得弹提示 + 写盘。
func unlock(ach_id: String) -> bool:
	if unlocked.has(ach_id):
		return false
	unlocked[ach_id] = true
	return true


func is_unlocked(ach_id: String) -> bool:
	return unlocked.has(ach_id)


func count() -> int:
	return unlocked.size()


func total() -> int:
	return GameData.ACHIEVEMENTS.size()


## 成就一览面板的数据源：每条一行，含名称/说明/是否解锁/进度文字。
## ctx 是"这一局目前的进度"（由 game._ach_ctx() 给）：武器槽 / 最高武器等级 /
## 最高强化等级 / 最长无伤秒数 / 擦线次数 / 单发最多命中 / 本局补给数。
## 标题界面开局前这些全是 0，进度就显示 0，不会假装自己有进度。
func rows(ctx: Dictionary) -> Array:
	var out: Array = []
	for a in GameData.ACHIEVEMENTS:
		var ach_id := String(a["id"])
		var done: bool = unlocked.has(ach_id)
		out.append({
			"id": ach_id,
			"name": String(a["name"]),
			"hint": String(a["hint"]),
			"done": done,
			"status": "已解锁" if done else _progress_text(ach_id, ctx),
		})
	return out


## 没解锁时显示"还差多少"，让玩家知道怎么拿
func _progress_text(ach_id: String, ctx: Dictionary) -> String:
	match ach_id:
		"kills_100":
			return "%d / %d" % [mini(total_kills, 100), 100]
		"kills_1000":
			return "%d / %d" % [mini(total_kills, 1000), 1000]
		"three_weapons":
			return "%d / 3 把" % mini(int(ctx.get("weapon_slots", 0)), 3)
		"max_weapon":
			return "Lv.%d / 5" % clampi(int(ctx.get("max_weapon", 0)), 0, 5)
		"mod_master":
			return "%d / 5 级" % clampi(int(ctx.get("max_mod", 0)), 0, 5)
		"untouched_60":
			return "%d / 60 秒" % mini(int(ctx.get("streak", 0)), 60)
		"graze":
			return "%d / 3" % mini(int(ctx.get("graze", 0)), 3)
		"triple":
			return "%d / 3 个" % mini(int(ctx.get("multi", 0)), 3)
		"beacon_3":
			return "%d / 3 个" % mini(int(ctx.get("beacons", 0)), 3)
		"genji":
			# 远程 > 0 就直接说明"这一局不可能了"，玩家不用猜为什么没解锁
			var m := int(ctx.get("melee", 0))
			var r := int(ctx.get("ranged", 0))
			if m + r == 0:
				return "未开局"
			return "%d 近战 · %d 远程" % [m, r]
	return "未解锁"


func save_to(cfg: ConfigFile) -> void:
	for a in GameData.ACHIEVEMENTS:
		var ach_id := String(a["id"])
		cfg.set_value("achievements", ach_id, unlocked.has(ach_id))
	cfg.set_value("stats", "total_kills", total_kills)


## 老存档没有 [achievements] / [stats] 段，get_value 带默认值，读出来就是"没解锁 / 0 杀"
func load_from(cfg: ConfigFile) -> void:
	for a in GameData.ACHIEVEMENTS:
		var ach_id := String(a["id"])
		if bool(cfg.get_value("achievements", ach_id, false)):
			unlocked[ach_id] = true
	total_kills = int(cfg.get_value("stats", "total_kills", 0))