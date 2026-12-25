class_name PedManager
extends Node

## 行人管理：在玩家附近的街区人行道上维持行人。

const MAX := 20

var node: Node2D = null
var player: Node2D = null
var peds: Array = []


func _process(_delta: float) -> void:
	if GameState.paused or GameState.indoor or player == null or node == null:
		return

	var guard := 0
	while peds.size() < MAX and guard < 3:
		guard += 1
		_spawn()

	for p in peds.duplicate():
		if not is_instance_valid(p):
			peds.erase(p)
			continue
		var o := p as Node2D
		if o.position.distance_to(player.position) > 1400.0:
			peds.erase(o)
			o.queue_free()


func _spawn() -> void:
	var pp := player.position
	var b0 := City.block_at(pp)
	for _try in 8:
		var bx := b0.x + randi_range(-3, 3)
		var by := b0.y + randi_range(-3, 3)
		var ring := City.block_rect(bx, by).grow(10.0)
		var peri := 2.0 * (ring.size.x + ring.size.y)
		var p := _point_on(ring, randf() * peri)
		if p.distance_to(pp) < 220.0 or p.distance_to(pp) > 1150.0:
			continue
		var ped := Pedestrian.new()
		ped.name = "P"
		node.add_child(ped)
		ped.setup(p, bx, by, randf() < 0.5)
		peds.append(ped)
		return


static func _point_on(r: Rect2, t: float) -> Vector2:
	var w := r.size.x
	var h := r.size.y
	var tt := t
	if tt < w:
		return Vector2(r.position.x + tt, r.position.y)
	tt -= w
	if tt < h:
		return Vector2(r.end.x, r.position.y + tt)
	tt -= h
	if tt < w:
		return Vector2(r.end.x - tt, r.end.y)
	tt -= w
	return Vector2(r.position.x, r.end.y - min(tt, h))
