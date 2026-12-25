class_name Pickup
extends Node2D

## 街边补给：kind 0 = 现金，1/2/3 = 手枪 / 霰弹 / 冲锋枪子弹。靠近自动拾取。

var value := 100
var kind := 0
var _t := 0.0
var taken := false


func setup(p: Vector2, k: int = 0) -> void:
	position = p
	kind = k
	_t = randf() * 6.0
	match kind:
		0:
			value = 40 + (randi() % 9) * 30
		1:
			value = 12 + (randi() % 3) * 8
		2:
			value = 4 + (randi() % 3) * 3
		_:
			value = 24 + (randi() % 4) * 14


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	var b := sin(_t * 3.2) * 2.5
	if kind == 0:
		draw_rect(Rect2(-11.0, -7.0 + b, 22.0, 14.0), Color(0.0, 0.0, 0.0, 0.22))
		draw_rect(Rect2(-12.0, -9.0 + b, 24.0, 15.0), Color(0.16, 0.44, 0.24))
		draw_rect(Rect2(-12.0, -9.0 + b, 24.0, 15.0), Color(0.42, 0.82, 0.52), false, 2.0)
		draw_circle(Vector2(0.0, -1.5 + b), 5.0, Color(0.42, 0.82, 0.52))
		return

	# 弹药箱
	var c := Color(0.72, 0.58, 0.22)
	var c2 := Color(0.90, 0.78, 0.36)
	if kind == 1:
		c = Color(0.60, 0.52, 0.28)
	elif kind == 2:
		c = Color(0.62, 0.28, 0.22)
	else:
		c = Color(0.34, 0.50, 0.30)
	draw_rect(Rect2(-11.0, -8.0 + b, 22.0, 15.0), Color(0.0, 0.0, 0.0, 0.22))
	draw_rect(Rect2(-12.0, -10.0 + b, 24.0, 16.0), c.darkened(0.28))
	draw_rect(Rect2(-12.0, -10.0 + b, 24.0, 16.0), c, false, 2.0)
	draw_rect(Rect2(-9.0, -7.0 + b, 18.0, 4.0), c2)
	draw_rect(Rect2(-9.0, -1.0 + b, 18.0, 4.0), c2)
