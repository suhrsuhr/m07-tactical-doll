extends Area2D
## 宝箱（功能扩展 ③）：击杀掉落，玩家碰到就开，弹一次三选一。

var game = null


func _ready() -> void:
	add_to_group("chests")        # 小地图靠这个组把宝箱标出来（地图大了，宝箱可能掉在视野外）
	body_entered.connect(_on_body_entered)
	# 上下轻微浮动，提示"这是一个可拾取物"（贴图已经是 42 px 的目标尺寸，不用再放大）
	$Sprite.scale = Vector2.ONE
	var tween := create_tween().set_loops()
	tween.tween_property($Sprite, "position:y", -5.0, 0.55)
	tween.parallel().tween_property($Sprite, "modulate", Color(1.6, 1.5, 1.2), 0.55)
	tween.tween_property($Sprite, "position:y", 0.0, 0.55)
	tween.parallel().tween_property($Sprite, "modulate", Color.WHITE, 0.55)


func _on_body_entered(body) -> void:
	if not body.is_in_group("player"):
		return
	Sfx.play("pickup")
	if game != null:
		game.on_chest_picked()
	queue_free()