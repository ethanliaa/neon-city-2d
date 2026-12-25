class_name Lights
extends Node2D

## 加色混合灯光层：夜晚的路灯光晕、车灯锥形光、警灯闪烁。

var view := Vector2(1280.0, 720.0)
var zoom := 1.0
var _glow: Texture2D = null
var _t := 0.0


func _ready() -> void:
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = m
	_glow = _make_glow()


func set_view(v: Vector2, z: float) -> void:
	view = v
	zoom = max(0.05, z)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var d := GameState.darkness
	if d < 0.12:
		return
	var a := clampf((d - 0.12) / 0.88, 0.0, 1.0)
	var half := view / zoom * 0.5 + Vector2(120.0, 120.0)
	var area := Rect2(position - half, half * 2.0)

	if GameState.world != null:
		for g in GameState.world.get_glows(area):
			var gd: Dictionary = g
			var gp: Vector2 = gd["p"] - position
			var gc: Color = gd["c"]
			if bool(gd.get("big", false)):
				# 商铺霓虹招牌：更大更亮，带轻微呼吸
				var puls := 0.82 + 0.18 * sin(_t * 2.2 + gp.x * 0.02)
				draw_texture_rect(_glow, Rect2(gp - Vector2(46.0, 46.0), Vector2(92.0, 92.0)),
					false, Color(gc.r, gc.g, gc.b, 0.62 * a * puls))
			else:
				draw_texture_rect(_glow, Rect2(gp - Vector2(16.0, 16.0), Vector2(32.0, 32.0)),
					false, Color(gc.r, gc.g, gc.b, 0.46 * a))

	var lamps: Array = []
	if GameState.world != null:
		lamps = GameState.world.get_lamps(area)
	for l in lamps:
		var lp: Vector2 = l - position
		draw_texture_rect(_glow, Rect2(lp - Vector2(44.0, 44.0), Vector2(88.0, 88.0)),
			false, Color(1.0, 0.86, 0.58, 0.32 * a))

	for v in GameState.vehicles:
		var veh := v as Node2D
		if veh == null or not is_instance_valid(veh):
			continue
		if veh.position.distance_to(position) > half.length():
			continue
		var p := veh.position - position
		var hdg: float = veh.get("heading")
		var fwd := Vector2.from_angle(hdg)
		# 柔和的车灯光锥（三层叠加出渐变）
		var cone := [
			[1.0, 0.30, 170.0, 0.045],
			[0.7, 0.24, 140.0, 0.050],
			[0.4, 0.17, 105.0, 0.055],
		]
		for cf in cone:
			var k: float = cf[0]
			var half_ang: float = cf[1]
			var ln: float = cf[2]
			var al: float = cf[3]
			draw_colored_polygon(PackedVector2Array([
				p + fwd * 12.0,
				p + Vector2.from_angle(hdg - half_ang) * ln,
				p + Vector2.from_angle(hdg + half_ang) * ln,
			]), Color(1.0, 0.94, 0.78, al * a * k))
		draw_texture_rect(_glow, Rect2(p + fwd * 22.0 - Vector2(16.0, 16.0), Vector2(32.0, 32.0)),
			false, Color(1.0, 0.95, 0.80, 0.5 * a))
		# 尾灯
		var back := p - fwd * 25.0
		draw_texture_rect(_glow, Rect2(back - Vector2(11.0, 11.0), Vector2(22.0, 22.0)),
			false, Color(1.0, 0.20, 0.14, 0.42 * a))

		if bool(veh.get("is_police")):
			var ph := sin(_t * 9.0)
			var col := Color(0.25, 0.45, 1.0, 0.8 * a) if ph > 0.0 else Color(1.0, 0.25, 0.25, 0.8 * a)
			var side := Vector2(-fwd.y, fwd.x) * (16.0 if ph > 0.0 else -16.0)
			draw_texture_rect(_glow, Rect2(p + side - Vector2(34.0, 34.0), Vector2(68.0, 68.0)), false, col)


static func _make_glow() -> Texture2D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var dx := (float(x) - 31.5) / 31.5
			var dy := (float(y) - 31.5) / 31.5
			var r := sqrt(dx * dx + dy * dy)
			var al := clampf(1.0 - r, 0.0, 1.0)
			al = al * al
			img.set_pixel(x, y, Color(1.0, 0.88, 0.62, al))
	return ImageTexture.create_from_image(img)
