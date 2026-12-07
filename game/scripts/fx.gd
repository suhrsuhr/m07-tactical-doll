class_name FX
extends RefCounted
## 通用特效：零素材，用 ColorRect 小方块做粒子。

## 爆炸：8 片碎片向外迸射并淡出
static func blast(parent: Node, pos: Vector2, radius: float,
		tint: Color = Color(1.0, 0.58, 0.28, 0.95)) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var root := Node2D.new()
	root.position = pos
	parent.add_child(root)
	for i in 8:
		var ang := TAU * float(i) / 8.0
		var shard := ColorRect.new()
		shard.color = tint
		shard.size = Vector2(8, 8)
		shard.position = -shard.size * 0.5
		root.add_child(shard)
		var dest := Vector2.from_angle(ang) * radius - shard.size * 0.5
		var tw := shard.create_tween()
		tw.tween_property(shard, "position", dest, 0.24)
		tw.parallel().tween_property(shard, "color:a", 0.0, 0.24)
	var tree := parent.get_tree()
	if tree != null:
		tree.create_timer(0.4).timeout.connect(root.queue_free)