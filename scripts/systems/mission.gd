class_name Mission
extends Node

## 送单任务：按 G 接单，开车/跑步抵达目标点领赏。

var player: Node2D = null
var active := false
var target := Vector2.ZERO
var reward := 0
var time_left := 0.0
var dist0 := 0.0


func toggle() -> void:
	if active:
		active = false
		GameState.toast("已放弃任务", 2.0)
		return
	start()


func start() -> void:
	if player == null:
		return
	var pp := player.position
	var p := pp + Vector2.from_angle(randf() * TAU) * randf_range(900.0, 2400.0)
	if randf() < 0.5:
		p.y = City.road_center(p.y)
	else:
		p.x = City.road_center(p.x)
	target = p
	dist0 = pp.distance_to(p)
	reward = int(dist0 * 0.5) + 180
	time_left = dist0 / 165.0 + 40.0
	active = true
	GameState.toast("新订单：送达目标点  赏金 ¥%d" % reward, 3.5)


func _process(delta: float) -> void:
	if not active or GameState.paused or GameState.indoor or player == null:
		return
	time_left -= delta
	var d := player.position.distance_to(target)
	if d < 80.0:
		GameState.money += reward
		GameState.toast("送达完成  +¥%d" % reward, 3.5)
		active = false
	elif time_left <= 0.0:
		GameState.toast("订单超时失败", 3.0)
		active = false
