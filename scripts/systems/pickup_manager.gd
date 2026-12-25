class_name PickupManager
extends Node

## 散落在人行道上的现金。

const MAX := 9

var node: Node2D = null
var player: Node2D = null
var items: Array = []


func _process(_delta: float) -> void:
	if GameState.paused or GameState.indoor or player == null or node == null:
		return

	var guard := 0
	while items.size() < MAX and guard < 3:
		guard += 1
		_spawn()

	for it in items.duplicate():
		if not is_instance_valid(it):
			items.erase(it)
			continue
		var o := it as Node2D
		var d := o.position.distance_to(player.position)
		if d < 30.0 and (player.get("riding") == null):
			_grab(o)
			items.erase(o)
			o.queue_free()
		elif d > 1500.0:
			items.erase(o)
			o.queue_free()


func _spawn() -> void:
	var pp := player.position
	var b0 := City.block_at(pp)
	for _try in 8:
		var bx := b0.x + randi_range(-2, 2)
		var by := b0.y + randi_range(-2, 2)
		var ring := City.block_rect(bx, by).grow(9.0)
		var p := PedManager._point_on(ring, randf() * 2.0 * (ring.size.x + ring.size.y))
		var d := p.distance_to(pp)
		if d < 160.0 or d > 900.0:
			continue
		var k := 0
		if randf() < 0.36:
			k = 1 + randi() % 3
		var it := Pickup.new()
		it.name = "M"
		node.add_child(it)
		it.setup(p, k)
		items.append(it)
		return


func _grab(o: Node2D) -> void:
	var k := int(o.get("kind"))
	var v := int(o.get("value"))
	var w := GameState.weapons
	if k == 0:
		GameState.money += v
		GameState.toast("拾取现金 +¥%d" % v, 1.6)
		return
	var unl: Array = w.get("unlocked") if w != null else []
	if w != null and bool(unl[k]):
		w.add_ammo(k, v)
		GameState.toast("拾取 %s子弹 +%d" % [["", "手枪", "霰弹", "冲锋枪"][k], v], 1.6)
	else:
		var cash := v * 7
		GameState.money += cash
		GameState.toast("拾取现金 +¥%d" % cash, 1.6)
