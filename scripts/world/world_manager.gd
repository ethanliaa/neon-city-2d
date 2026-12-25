class_name WorldManager
extends Node2D

## 区块流式管理：以玩家为中心保持 3x3 区块常驻，远离时卸载。
## 同时提供碰撞矩形与路灯的空间查询。

const VIEW_RADIUS := 1

var chunks := {}
var _last := Vector2i(2147483647, 2147483647)


func update_around(pos: Vector2) -> void:
	var cc := Vector2i(int(floor(pos.x / City.CHUNK)), int(floor(pos.y / City.CHUNK)))
	if cc == _last:
		return
	_last = cc

	for dy in range(-VIEW_RADIUS, VIEW_RADIUS + 1):
		for dx in range(-VIEW_RADIUS, VIEW_RADIUS + 1):
			var k := Vector2i(cc.x + dx, cc.y + dy)
			if chunks.has(k):
				continue
			var c := Chunk.new()
			c.name = "C_%d_%d" % [k.x, k.y]
			c.setup(k.x, k.y)
			add_child(c)
			chunks[k] = c

	var dead := []
	for k in chunks.keys():
		if abs(k.x - cc.x) > VIEW_RADIUS + 1 or abs(k.y - cc.y) > VIEW_RADIUS + 1:
			dead.append(k)
	for k in dead:
		var c: Node = chunks[k]
		chunks.erase(k)
		c.queue_free()


func get_solids(area: Rect2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for c in chunks.values():
		var ch := c as Chunk
		for s in ch.solids:
			if s.intersects(area):
				out.append(s)
	return out


func get_glows(area: Rect2) -> Array:
	var out := []
	for c in chunks.values():
		var ch := c as Chunk
		for g in ch.glows:
			if area.has_point(g["p"]):
				out.append(g)
	return out


func get_interiors(area: Rect2) -> Array:
	var out := []
	for c in chunks.values():
		var ch := c as Chunk
		for it in ch.interiors:
			var r: Rect2 = it["r"]
			if r.grow(70.0).intersects(area):
				out.append(it)
	return out


func get_lamps(area: Rect2) -> Array:
	var out := []
	for c in chunks.values():
		var ch := c as Chunk
		for l in ch.lamps:
			if area.has_point(l):
				out.append(l)
	return out


## 圆 vs 轴对齐矩形求解，返回修正后的位置
static func resolve(pos: Vector2, radius: float, solids: Array[Rect2]) -> Vector2:
	for _it in 2:
		for s in solids:
			var cpx := clampf(pos.x, s.position.x, s.position.x + s.size.x)
			var cpy := clampf(pos.y, s.position.y, s.position.y + s.size.y)
			var d := pos - Vector2(cpx, cpy)
			var dist := d.length()
			if dist < radius:
				if dist > 0.001:
					pos += d / dist * (radius - dist)
				else:
					var lft := pos.x - s.position.x
					var rgt := s.position.x + s.size.x - pos.x
					var top := pos.y - s.position.y
					var bot := s.position.y + s.size.y - pos.y
					var m := minf(minf(lft, rgt), minf(top, bot))
					if m == lft:
						pos.x = s.position.x - radius
					elif m == rgt:
						pos.x = s.position.x + s.size.x + radius
					elif m == top:
						pos.y = s.position.y - radius
					else:
						pos.y = s.position.y + s.size.y + radius
	return pos
