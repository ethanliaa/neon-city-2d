class_name Darkness
extends Node2D

## 夜色叠加层：跟随相机铺满屏幕，按时间把画面压暗，并在清晨/黄昏混入暖色。

var view := Vector2(1280.0, 720.0)
var zoom := 1.0


func set_view(v: Vector2, z: float) -> void:
	view = v
	zoom = max(0.05, z)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var d := GameState.darkness
	if d <= 0.01:
		return
	var half := view / zoom * 0.5 + Vector2(24.0, 24.0)
	var c := Color(0.04, 0.06, 0.15)
	var t := GameState.time_of_day
	var golden := 0.0
	if t < 7.5:
		golden = clampf(1.0 - absf(t - 6.4) / 1.4, 0.0, 1.0)
	elif t > 16.5:
		golden = clampf(1.0 - absf(t - 18.4) / 1.6, 0.0, 1.0)
	c = c.lerp(Color(0.22, 0.10, 0.06), golden * 0.65)
	c.a = 0.72 * d
	draw_rect(Rect2(-half, half * 2.0), c)
