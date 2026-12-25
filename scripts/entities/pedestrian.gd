class_name Pedestrian
extends Node2D

## 行人：沿街区人行道环行走，遇车躲避，被高速车辆撞倒后倒地一段时间。

var ring := Rect2()
var _t := 0.0
var _peri := 0.0
var _dir := 1.0
var speed := 52.0
var downed := false
var _down_t := 0.0
var _pause := 0.0
var _color := Color.WHITE
var _skin := Color(0.88, 0.72, 0.56)
var _phase := 0.0


func setup(p: Vector2, bx: int, by: int, cw: bool) -> void:
	ring = City.block_rect(bx, by).grow(10.0)
	_peri = 2.0 * (ring.size.x + ring.size.y)
	_t = _t_of(p)
	_dir = 1.0 if cw else -1.0
	position = p
	var s := WorldRng.h(bx, by, 991)
	_color = [Color(0.36, 0.44, 0.62), Color(0.58, 0.34, 0.32), Color(0.34, 0.52, 0.42),
		Color(0.62, 0.56, 0.34), Color(0.42, 0.38, 0.48), Color(0.30, 0.34, 0.40)][s % 6]
	_skin = [Color(0.90, 0.75, 0.58), Color(0.80, 0.62, 0.46), Color(0.68, 0.50, 0.36),
		Color(0.94, 0.83, 0.70)][(s >> 3) % 4]
	speed = 44.0 + float(s % 30)
	queue_redraw()


func _t_of(p: Vector2) -> float:
	# 反向求周长参数（吸附到最近的环上点）
	var best := 0.0
	var bd := 1e18
	var steps := 64
	for i in steps:
		var t := float(i) / float(steps) * _peri
		var q := _point_on(t)
		var d := q.distance_squared_to(p)
		if d < bd:
			bd = d
			best = t
	return best


func _point_on(t: float) -> Vector2:
	var x0 := ring.position.x
	var y0 := ring.position.y
	var x1 := ring.end.x
	var y1 := ring.end.y
	var w := ring.size.x
	var h := ring.size.y
	var tt := t
	if tt < w:
		return Vector2(x0 + tt, y0)
	tt -= w
	if tt < h:
		return Vector2(x1, y0 + tt)
	tt -= h
	if tt < w:
		return Vector2(x1 - tt, y1)
	tt -= w
	return Vector2(x0, y1 - min(tt, h))


func _process(delta: float) -> void:
	if GameState.paused:
		return

	if downed:
		_down_t -= delta
		if _down_t <= 0.0:
			downed = false
		queue_redraw()
		return

	# 躲避车辆
	var flee := false
	for v in GameState.vehicles:
		var o := v as Node2D
		if o == null or not is_instance_valid(o):
			continue
		if o.position.distance_to(position) < 78.0 and absf(float(o.get("speed"))) > 60.0:
			flee = true
			break

	if _pause > 0.0:
		_pause -= delta
	else:
		var sp := speed * (1.85 if flee else 1.0)
		_t += _dir * sp * delta
		if _t < 0.0:
			_t += _peri
		elif _t > _peri:
			_t -= _peri
		position = _point_on(_t)
		_phase += sp * delta * 0.06

	check_impact()


## 被子弹/拳头命中：比被撞倒躺得更久
func hit(_dmg: float) -> void:
	if downed:
		return
	downed = true
	_down_t = 13.0
	GameState.add_wanted(0.7)
	GameState.toast("袭击平民！通缉度上升", 2.5)


func check_impact() -> void:
	if downed:
		return
	for v in GameState.vehicles:
		var o := v as Node2D
		if o == null or not is_instance_valid(o):
			continue
		var sp := absf(float(o.get("speed")))
		if sp < 55.0:
			continue
		if o.position.distance_to(position) < 21.0:
			downed = true
			_down_t = 7.0
			var drv = o.get("driver")
			if drv == GameState.player:
				GameState.add_wanted(0.5)
				GameState.toast("撞到行人！通缉度 +1", 2.5)
			return


func _draw() -> void:
	if downed:
		draw_circle(Vector2(2.0, 3.0), 11.0, Color(0.0, 0.0, 0.0, 0.24))
		draw_rect(Rect2(-11.0, -5.0, 22.0, 10.0), _color.darkened(0.25))
		draw_circle(Vector2(11.0, 0.0), 5.4, _skin)
		draw_circle(Vector2(4.0, 9.0), 4.0, Color(0.75, 0.20, 0.18, 0.55))
		return

	var bob := sin(_phase) * 2.0
	draw_circle(Vector2(2.0, 3.5), 9.0, Color(0.0, 0.0, 0.0, 0.24))
	draw_rect(Rect2(-3.5 - bob, -4.0, 5.0, 3.6), Color(0.18, 0.19, 0.24))
	draw_rect(Rect2(-3.5 + bob, 0.6, 5.0, 3.6), Color(0.18, 0.19, 0.24))
	draw_rect(Rect2(-5.0, -5.0, 10.0, 10.0), _color)
	draw_circle(Vector2(0.0, 0.0), 5.0, _skin)
	draw_circle(Vector2(0.6, -0.6), 3.6, Color(0.24, 0.17, 0.13))
