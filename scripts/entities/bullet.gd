class_name Bullet
extends Node2D

## 子弹：直线飞行，命中固体 / 行人 / 车辆 / 玩家后消失。

var vel := Vector2.ZERO
var dmg := 0.0
var ttl := 0.0
var from_player := false
var _prev := Vector2.ZERO


func fire(p: Vector2, dir: Vector2, speed: float, dmgv: float, life: float, by_player: bool) -> void:
	position = p
	vel = dir * speed
	dmg = dmgv
	ttl = life
	from_player = by_player
	_prev = p


func _process(delta: float) -> void:
	if GameState.paused:
		return
	ttl -= delta
	if ttl <= 0.0:
		queue_free()
		return

	_prev = position
	position += vel * delta

	if _hit_solid():
		GameState.weapons.spark(position)
		queue_free()
		return

	if from_player:
		for pd in GameState.peds:
			if not is_instance_valid(pd):
				continue
			var o := pd as Node2D
			if o.position.distance_to(position) < 13.0:
				if o.has_method("hit"):
					o.hit(dmg)
				GameState.weapons.blood(position)
				queue_free()
				return
		for v in GameState.vehicles:
			if not is_instance_valid(v):
				continue
			var c := v as Node2D
			if c.position.distance_to(position) < 27.0:
				if c.has_method("damage"):
					c.damage(dmg, true)
				GameState.weapons.spark(position)
				queue_free()
				return
	else:
		var pl := GameState.player
		if pl != null and is_instance_valid(pl) and bool(pl.get("alive")):
			if pl.position.distance_to(position) < 14.0:
				GameState.hurt(dmg)
				GameState.weapons.blood(position)
				queue_free()
				return

	queue_redraw()


func _hit_solid() -> bool:
	if GameState.indoor:
		if GameState.interior != null:
			for s in GameState.interior.solids:
				if s.has_point(position):
					return true
		return false
	if GameState.weapons == null:
		return false
	for s in GameState.weapons.solid_cache:
		if s.has_point(position):
			return true
	return false


func _draw() -> void:
	var a := _prev - position
	if a.length() > 1.0:
		draw_line(a.normalized() * 12.0, Vector2.ZERO, Color(1.0, 0.88, 0.55, 0.85), 2.0)
	draw_circle(Vector2.ZERO, 2.4, Color(1.0, 0.92, 0.62))
