class_name Player
extends Node2D

## 俯视视角的玩家角色：WASD 移动 / Shift 疾跑 / F 上下车或进屋 / 鼠标瞄准开火。

const RADIUS := 13.0
const WALK := 265.0
const SPRINT := 440.0
const ACCEL := 2600.0

var vel := Vector2.ZERO
var facing := 0.0
var aim := 0.0
var walk_phase := 0.0
var riding: Node2D = null
var alive := true
var down_t := 0.0
var muzzle := 0.0
var punch := 0.0
var hurt_cd := 0.0

var _solids: Array[Rect2] = []
var _sref := Vector2(1e18, 1e18)
var _step := 0.0


func _process(delta: float) -> void:
	if GameState.paused:
		return

	if not alive:
		down_t -= delta
		if down_t <= 0.0:
			_respawn()
		queue_redraw()
		return

	if riding != null:
		if is_instance_valid(riding):
			position = riding.position
		else:
			riding = null
		visible = false
		return

	visible = true
	_update_aim()
	var dir := Input.get_vector("left", "right", "up", "down")
	var spd := SPRINT if Input.is_action_pressed("sprint") else WALK
	var target := dir * spd
	vel = vel.move_toward(target, ACCEL * delta)

	var armed := _armed()
	if armed:
		facing = aim
	elif vel.length() > 8.0:
		facing = lerp_angle(facing, vel.angle(), 1.0 - exp(-16.0 * delta))

	position += vel * delta
	position = WorldManager.resolve(position, RADIUS, _near_solids())
	walk_phase += vel.length() * delta * 0.05

	# 脚步声：按走过的距离触发，站着不动不会响
	_step += vel.length() * delta
	if _step > 62.0:
		_step = 0.0
		Sfx.at("step", position, -10.0, 0.16)
	_step = minf(_step, 200.0)

	if not GameState.indoor:
		_car_hit()

	muzzle = maxf(0.0, muzzle - delta)
	punch = maxf(0.0, punch - delta)
	hurt_cd = maxf(0.0, hurt_cd - delta)
	queue_redraw()


## 把鼠标屏幕坐标换算成世界坐标，得出瞄准角度。
## 相机开了位置平滑，cam.position 不等于实际渲染中心，必须用
## get_screen_center_position()，否则移动时准星和弹道会整体偏移。
func _update_aim() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var mp := vp.get_mouse_position()
	var vs := vp.get_visible_rect().size
	var cam := vp.get_camera_2d()
	var world_m: Vector2
	if cam != null:
		var z := maxf(0.001, cam.zoom.x)
		world_m = (mp - vs * 0.5) / z + cam.get_screen_center_position()
	else:
		world_m = get_global_mouse_position()
	var d := world_m - position
	# 死区：鼠标压在角色身上时角度会剧烈抖动，保持上一次朝向
	if d.length() > 6.0:
		aim = d.angle()


func _armed() -> bool:
	var w := GameState.weapons
	if w == null:
		return false
	return int(w.get("cur")) > 0


func _car_hit() -> void:
	if hurt_cd > 0.0:
		return
	for v in GameState.vehicles:
		if not is_instance_valid(v):
			continue
		var o := v as Node2D
		var sp := absf(float(o.get("speed")))
		if sp < 105.0:
			continue
		var d := position - o.position
		if d.length() < 27.0:
			GameState.hurt(sp * 0.05)
			vel += d.normalized() * 210.0
			hurt_cd = 0.7
			Sfx.at("crash", position, 4.0, 0.20)
			GameState.shake(0.55)
			GameState.kick(0.28)
			GameState.toast("被车撞了！", 1.4)
			break


func _respawn() -> void:
	alive = true
	GameState.player_hp = 100.0
	GameState.wanted = 0.0
	GameState.money = maxi(0, GameState.money - 150)
	position = Vector2(City.road_center(position.x), City.road_center(position.y))
	position = WorldManager.resolve(position, RADIUS, _near_solids())
	vel = Vector2.ZERO
	GameState.toast("在医院醒来 · 医疗费 ¥150", 4.0)


func _near_solids() -> Array[Rect2]:
	if GameState.indoor:
		if GameState.interior != null:
			return GameState.interior.solids
		return _solids
	if position.distance_to(_sref) > 90.0:
		_sref = position
		if GameState.world != null:
			_solids = GameState.world.get_solids(Rect2(position - Vector2(160.0, 160.0), Vector2(320.0, 320.0)))
	return _solids


func _try_enter() -> bool:
	var best: Node2D = null
	var bd := 100.0
	for v in GameState.vehicles:
		if not is_instance_valid(v):
			continue
		var veh := v as Node2D
		if veh.get("driver") != null or bool(veh.get("wrecked")):
			continue
		var d := veh.position.distance_to(position)
		if d < bd:
			bd = d
			best = veh
	if best == null:
		return false
	enter_car(best)
	return true


func enter_car(v: Node2D) -> void:
	riding = v
	v.set("driver", self)
	v.set("ai_mode", 0)          # AI.NONE
	v.set("keep", true)
	GameState.last_vehicle = v
	visible = false
	Sfx.at("door_car", v.position, 2.0, 0.15)
	GameState.toast("上车：W/S 油门·刹车·倒车 · A/D 转向 · 空格 手刹 · F 下车", 4.0)


func exit_car() -> void:
	if riding == null:
		return
	var v := riding
	riding = null
	v.set("driver", null)
	v.set("ai_mode", 1)          # AI.IDLE
	v.set("speed", 0.0)
	var side := Vector2.from_angle(float(v.get("heading")) + PI * 0.5) * 34.0
	position = v.position + side
	position = WorldManager.resolve(position, RADIUS, _near_solids())
	vel = Vector2.ZERO
	visible = true
	Sfx.at("door_car", v.position, 2.0, 0.15)


# ------------------------------------------------------------------ 绘制

func _draw() -> void:
	if riding != null:
		return

	if not alive:
		draw_circle(Vector2(2.0, 4.0), 12.0, Color(0.0, 0.0, 0.0, 0.26))
		draw_rect(Rect2(-13.0, -6.0, 26.0, 12.0), Color(0.66, 0.24, 0.22))
		draw_circle(Vector2(13.0, 0.0), 6.0, Color(0.90, 0.74, 0.58))
		draw_circle(Vector2(4.0, 10.0), 4.5, Color(0.75, 0.20, 0.18, 0.55))
		return

	draw_set_transform(Vector2.ZERO, facing, Vector2.ONE)

	draw_circle(Vector2(3.0, 5.0), 12.0, Color(0.0, 0.0, 0.0, 0.26))

	var bob := sin(walk_phase) * 3.0
	# 腿
	draw_rect(Rect2(-10.0 + bob, -7.5, 9.0, 6.5), Color(0.16, 0.18, 0.26))
	draw_rect(Rect2(-10.0 - bob, 1.0, 9.0, 6.5), Color(0.16, 0.18, 0.26))
	# 手臂
	draw_rect(Rect2(-4.0 - bob, -10.5, 11.0, 4.5), Color(0.20, 0.22, 0.30))
	draw_rect(Rect2(-4.0 + bob, 6.0, 11.0, 4.5), Color(0.20, 0.22, 0.30))
	# 躯干
	draw_rect(Rect2(-7.0, -8.0, 15.0, 16.0), Color(0.86, 0.30, 0.28))
	draw_rect(Rect2(-7.0, -8.0, 15.0, 16.0), Color(0.30, 0.32, 0.40), false, 2.0)
	# 头
	draw_circle(Vector2(6.5, 0.0), 6.2, Color(0.90, 0.74, 0.58))
	draw_circle(Vector2(7.6, 0.0), 4.6, Color(0.22, 0.16, 0.12))

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	if punch > 0.0:
		draw_set_transform(Vector2.ZERO, aim, Vector2.ONE)
		var k := punch / 0.26
		var reach := 16.0 + 22.0 * (1.0 - absf(k * 2.0 - 1.0))
		draw_circle(Vector2(reach, 0.0), 6.5, Color(0.90, 0.74, 0.58))
		draw_circle(Vector2(reach, 0.0), 6.5, Color(0.30, 0.24, 0.20), false, 2.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return

	if not _armed():
		return

	# 持枪：手臂 + 枪身随瞄准方向
	draw_set_transform(Vector2.ZERO, aim, Vector2.ONE)
	var w := GameState.weapons
	var ci := int(w.get("cur"))
	draw_rect(Rect2(2.0, -8.5, 14.0, 5.0), Color(0.20, 0.22, 0.30))
	draw_rect(Rect2(2.0, 3.5, 12.0, 5.0), Color(0.20, 0.22, 0.30))

	var gun_c := Color(0.16, 0.17, 0.20)
	match ci:
		1:
			draw_rect(Rect2(13.0, -4.0, 17.0, 8.0), gun_c)
			draw_rect(Rect2(15.0, 2.0, 6.0, 8.0), Color(0.12, 0.12, 0.14))
		2:
			draw_rect(Rect2(11.0, -4.5, 30.0, 9.0), gun_c)
			draw_rect(Rect2(16.0, -1.5, 20.0, 3.0), Color(0.30, 0.20, 0.12))
		3:
			draw_rect(Rect2(12.0, -4.5, 25.0, 9.0), gun_c)
			draw_rect(Rect2(17.0, 3.0, 5.0, 11.0), Color(0.13, 0.13, 0.16))
			draw_rect(Rect2(30.0, -2.0, 5.0, 4.0), Color(0.26, 0.26, 0.30))
		_:
			pass

	if muzzle > 0.0:
		var mz := Vector2(34.0, 0.0)
		draw_circle(mz, 9.0, Color(1.0, 0.88, 0.42, 0.85))
		draw_circle(mz, 5.0, Color(1.0, 0.98, 0.80, 0.95))

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
