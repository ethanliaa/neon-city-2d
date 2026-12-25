class_name Vehicle
extends Node2D

## 载具：玩家驾驶物理 + AI 车流 + 警车追击。
## 车型见 KIND_* 常量，尺寸 / 性能 / 绘制细节各不相同。

enum AI { NONE, IDLE, TRAFFIC, CHASE, LEAVE }

# 车型
const K_SEDAN := 0
const K_VAN := 1
const K_SPORTS := 2
const K_SUV := 3
const K_PICKUP := 4
const K_TRUCK := 5
const K_BUS := 6
const K_TAXI := 7
const K_MOTO := 8
const K_POLICE := 9

const KIND_NAME := ["轿车", "厢式货车", "跑车", "SUV", "皮卡", "卡车", "巴士", "出租车", "摩托", "警车"]
# 车流生成权重（不含警车，警车由通缉度单独刷）
const KIND_W := [24, 10, 7, 13, 9, 5, 3, 8, 4]

var ai_mode: int = AI.TRAFFIC
var heading := 0.0
var speed := 0.0
var max_speed := 330.0
var accel := 300.0
var brake := 620.0
var turn_rate := 3.1
var crash_r := 19.0       # 碰撞半径，随车型变化

var color := Color.WHITE
var is_police := false
var kind := 0
var driver: Node2D = null
var keep := false
var retiring := false          # 警车放弃追击、正在开走（不会被凭空删除）
var retire_t := 0.0
var horn_freeze := 0.0
var hp := 100.0
var wrecked := false
var _burn := 0.0
var _shoot_t := 0.0

var dir := Vector2(1.0, 0.0)
var _turning := false
var _turn_dir := Vector2.ZERO
var _exit := Vector2.ZERO
var _decided := -1
var _blink := 0.0

# 倒车（仅玩家）
# REV_ENGAGE：前进剩余速度高于它时 S 只是刹车，低于它才挂 R 挡，避免和刹车来回打架
const REV_ENGAGE := 16.0
const REV_RATIO := 0.40     # 倒挡最高速占前进最高速的比例
var reversing := false
var gear_rev := false        # HUD 用：当前是否处于倒挡输入
var _move_sign := 1.0        # 转向符号：倒车时车头反向摆

# AI 被堵时的侧让蠕行状态（NPC 不倒车）
var _stuck := 0.0
var _nudge := 0.0
var _hit_cd := 0.0

var _L := 52.0
var _W := 26.0

var _solids: Array[Rect2] = []
var _sref := Vector2(1e18, 1e18)


## 车型参数：L/W 绘制尺寸，spd 最高速，acc 加速度，turn 转向速率，r 碰撞半径
static func spec(k: int) -> Dictionary:
	match k:
		K_VAN:
			return {"L": 58.0, "W": 30.0, "spd": 255.0, "acc": 240.0, "turn": 2.6, "r": 20.0}
		K_SPORTS:
			return {"L": 50.0, "W": 23.0, "spd": 350.0, "acc": 330.0, "turn": 3.6, "r": 17.0}
		K_SUV:
			return {"L": 56.0, "W": 29.0, "spd": 275.0, "acc": 258.0, "turn": 2.9, "r": 20.0}
		K_PICKUP:
			return {"L": 58.0, "W": 28.0, "spd": 265.0, "acc": 250.0, "turn": 2.8, "r": 19.0}
		K_TRUCK:
			return {"L": 78.0, "W": 31.0, "spd": 218.0, "acc": 188.0, "turn": 2.1, "r": 24.0}
		K_BUS:
			return {"L": 98.0, "W": 32.0, "spd": 205.0, "acc": 172.0, "turn": 1.9, "r": 26.0}
		K_TAXI:
			return {"L": 52.0, "W": 26.0, "spd": 290.0, "acc": 275.0, "turn": 3.1, "r": 19.0}
		K_MOTO:
			return {"L": 40.0, "W": 15.0, "spd": 340.0, "acc": 330.0, "turn": 4.3, "r": 12.0}
		K_POLICE:
			return {"L": 54.0, "W": 26.0, "spd": 395.0, "acc": 360.0, "turn": 3.2, "r": 19.0}
		_:
			return {"L": 52.0, "W": 26.0, "spd": 285.0, "acc": 270.0, "turn": 3.1, "r": 19.0}


## 按权重随机挑一个民用车型
static func random_civ_kind() -> int:
	var tot := 0
	for w in KIND_W:
		tot += int(w)
	var r := randi() % maxi(1, tot)
	var acc := 0
	for i in KIND_W.size():
		acc += int(KIND_W[i])
		if r < acc:
			return i
	return K_SEDAN


func setup(p: Vector2, h: float, police: bool) -> void:
	position = p
	heading = h
	is_police = police
	if police:
		ai_mode = AI.CHASE
		kind = K_POLICE
		color = Color(0.13, 0.14, 0.17)
	else:
		ai_mode = AI.TRAFFIC
		kind = random_civ_kind()
		if kind == K_TAXI:
			color = Color(0.94, 0.76, 0.13)
		elif kind == K_BUS:
			color = [Color(0.30, 0.44, 0.62), Color(0.55, 0.28, 0.24), Color(0.34, 0.50, 0.36)][randi() % 3]
		elif kind == K_TRUCK:
			color = City.car_color(int(p.x), int(p.y), GameState.seed_base + 9).lerp(Color(0.80, 0.80, 0.82), 0.55)
		else:
			color = City.car_color(int(p.x), int(p.y), GameState.seed_base + 9)
	_apply_spec()
	dir = Vector2.from_angle(heading).round()
	if dir.x != 0.0 and dir.y != 0.0:
		dir.y = 0.0
	queue_redraw()


func _apply_spec() -> void:
	var sp: Dictionary = spec(kind)
	_L = float(sp["L"])
	_W = float(sp["W"])
	max_speed = float(sp["spd"])
	accel = float(sp["acc"])
	turn_rate = float(sp["turn"])
	crash_r = float(sp["r"])


func _process(delta: float) -> void:
	if GameState.paused:
		return

	if wrecked:
		_burn += delta
		speed = move_toward(speed, 0.0, 420.0 * delta)
		position += Vector2.from_angle(heading) * speed * delta
		queue_redraw()
		return

	if retiring:
		retire_t += delta

	var steer := 0.0
	var thr := 0.0
	var brk := 0.0
	var rev := 0.0
	var hand := false

	if driver != null:
		var has_player := (driver == GameState.player)
		if has_player:
			steer = Input.get_axis("left", "right")
			var up := Input.is_action_pressed("up")
			var dn := Input.is_action_pressed("down")
			if up:
				thr = 1.0
			if dn:
				if up or speed > REV_ENGAGE:
					brk = 1.0          # 还在向前滚：S 只是刹车
				else:
					rev = 1.0          # 车已经慢下来了：自然衔接倒挡
			hand = Input.is_action_pressed("handbrake")
	elif horn_freeze > 0.0:
		horn_freeze -= delta
		brk = 1.0
	else:
		match ai_mode:
			AI.IDLE:
				brk = 1.0
			AI.TRAFFIC:
				_ai_traffic(delta)
				steer = _ai_steer
				thr = _ai_thr
				brk = _ai_brk
			AI.CHASE:
				_ai_chase(delta)
				steer = _ai_steer
				thr = _ai_thr
				brk = _ai_brk
			AI.LEAVE:
					_ai_leave(delta)
					steer = _ai_steer
					thr = _ai_thr
					brk = _ai_brk

	if ai_mode == AI.NONE and driver == null:
		return

	# 转向：低速时转向能力下降（摩托天生灵活，靠 turn_rate 区分）
	# 倒车时是车尾推着走，车头绕后轴反向摆——乘上行进方向符号才是真车的手感
	if absf(speed) > 2.0:
		_move_sign = signf(speed)
	if rev > 0.0 and absf(speed) < REV_ENGAGE:
		_move_sign = -1.0
	var grip := clampf(absf(speed) / 130.0, 0.18, 1.0)
	if hand:
		grip *= 0.55
	heading += steer * turn_rate * grip * _move_sign * delta

	# 纵向：油门 / 刹车 / 倒挡
	if thr > 0.0:
		if speed < -REV_ENGAGE * 0.5:
			speed += brake * thr * delta            # 倒着走时给油：先把倒挡刹停
		elif speed < 0.0:
			speed += accel * 1.15 * thr * delta     # 出倒挡时给足动力，衔接不拖沓
		else:
			speed += accel * thr * delta
	if brk > 0.0:
		speed = move_toward(speed, 0.0, brake * brk * delta)
	if rev > 0.0:
		speed = move_toward(speed, -max_speed * REV_RATIO, accel * 0.45 * rev * delta)

	var drag := 0.75
	if hand:
		drag = 3.4
	speed -= speed * drag * delta
	speed = clampf(speed, -max_speed * REV_RATIO, max_speed)

	gear_rev = rev > 0.0
	reversing = speed < -6.0

	var prev := position
	position += Vector2.from_angle(heading) * speed * delta
	position = WorldManager.resolve(position, crash_r, _near_solids())

	# 撞上东西的证据：实际位移与「想走的方向」相反 → 掉速。
	# 注意要用 _move_sign 带上行进方向，否则倒车会被误判成撞击，一路被压到半速。
	var moved := position - prev
	if moved.length() > 0.5 and absf(speed) > 40.0:
		var want_dir := Vector2.from_angle(heading) * _move_sign
		if moved.normalized().dot(want_dir) < -0.5:
			_impact(absf(speed))
			speed *= 0.25

	_hit_cd = maxf(0.0, _hit_cd - delta)
	_burn += delta
	_police_gun(delta)
	_blink += delta
	queue_redraw()


## 通缉度到 3 星以上，警车会向玩家开枪
func _police_gun(delta: float) -> void:
	if not is_police or driver != null or GameState.weapons == null:
		return
	if retiring:
		return
	if GameState.wanted < 3.0 or GameState.player == null:
		return
	if GameState.indoor:
		return
	_shoot_t -= delta
	var tp: Vector2 = GameState.player.position
	if _shoot_t > 0.0 or position.distance_to(tp) > 560.0:
		return
	_shoot_t = randf_range(0.75, 1.55)
	var d := (tp - position).normalized().rotated(randf_range(-0.10, 0.10))
	GameState.weapons.fire_bullet(position + d * 34.0, d, 720.0, 8.0, 1.2, false)


func damage(v: float, by_player: bool) -> void:
	if wrecked:
		return
	hp -= v
	if by_player:
		GameState.add_wanted(0.22)
	if hp <= 0.0:
		hp = 0.0
		wrecked = true
		var d := driver
		if d != null and d.has_method("exit_car"):
			d.exit_car()
			if d == GameState.player:
				GameState.hurt(22.0)
		driver = null
		ai_mode = AI.IDLE
		speed = 0.0
		Sfx.at("boom", position, 3.0, 0.0)
		GameState.shake(0.85)
		GameState.kick(0.45)


## 修理到满血（修车铺使用）
func repair() -> void:
	hp = 100.0
	wrecked = false


## 放弃追击：不再直接删除，而是自己开走，出了视野才被回收
func retire() -> void:
	if retiring:
		return
	retiring = true
	retire_t = 0.0
	ai_mode = AI.LEAVE
	horn_freeze = 0.0


## 撞击反馈：音效 + 镜头震动 + 掉血。带冷却，避免贴着墙每帧都触发
func _impact(force: float) -> void:
	if _hit_cd > 0.0:
		return
	_hit_cd = 0.32
	var heavy := clampf(force / 95.0, 0.10, 1.0)
	Sfx.at("crash", position, 0.0, 0.10)
	if driver == GameState.player:
		GameState.shake(0.16 + 0.44 * heavy)
		GameState.kick(0.08 + 0.24 * heavy)
		damage(5.0 + 24.0 * heavy, false)
	elif GameState.player != null and not GameState.indoor:
		var d := position.distance_to(GameState.player.position)
		if d < 760.0:
			GameState.shake(0.10 * heavy * (1.0 - d / 760.0))


var _ai_steer := 0.0
var _ai_thr := 0.0
var _ai_brk := 0.0


func _near_solids() -> Array[Rect2]:
	if position.distance_to(_sref) > 110.0:
		_sref = position
		if GameState.world != null:
			_solids = GameState.world.get_solids(Rect2(position - Vector2(180.0, 180.0), Vector2(360.0, 360.0)))
	return _solids


func _blocked_ahead(look: float) -> bool:
	var fwd := Vector2.from_angle(heading)
	for v in GameState.vehicles:
		if not is_instance_valid(v):
			continue
		var o := v as Node2D
		if o == null or o == self:
			continue
		var d := o.position - position
		var along := d.dot(fwd)
		if along < 8.0 or along > look:
			continue
		var lat := absf(d.dot(Vector2(-fwd.y, fwd.x)))
		if lat < 26.0:
			return true
	return false


## AI 被堵住时的处理：NPC 不会倒车，改成往空的一侧微打方向 + 低速蠕行挤过去。
## delta 用于平滑 nudge 的增减。
func _creep_around(delta: float, blocked: bool, base_steer: float, strength: float) -> float:
	if blocked:
		_stuck += delta
		if _stuck > 0.6:
			var fwd := Vector2.from_angle(heading)
			var right := Vector2(-fwd.y, fwd.x)
			var side := 1.0
			if _car_near(position + fwd * 82.0 + right * 46.0, 30.0):
				side = -1.0
			_nudge = move_toward(_nudge, side * strength, delta * 2.2)
	else:
		_stuck = maxf(0.0, _stuck - delta * 2.0)
		_nudge = move_toward(_nudge, 0.0, delta * 3.0)
	return clampf(base_steer + _nudge, -1.0, 1.0)


## 某个世界坐标附近有没有别的车
func _car_near(p: Vector2, r: float) -> bool:
	for v in GameState.vehicles:
		if not is_instance_valid(v):
			continue
		var o := v as Node2D
		if o == null or o == self:
			continue
		if o.position.distance_to(p) < r:
			return true
	return false


func _ai_traffic(delta: float) -> void:
	var t := position + dir * 165.0
	t = City.snap_lane(t, dir)

	if City.at_intersection(position):
		var iid := City.intersection_id(position)
		if iid != _decided:
			_decided = iid
			var r := randf()
			var nd := dir
			if r < 0.17:
				nd = Vector2(-dir.y, dir.x)
			elif r < 0.34:
				nd = Vector2(dir.y, -dir.x)
			if nd != dir:
				_turning = true
				_turn_dir = nd
				_exit = City.snap_lane(City.inter_center(position) + nd * 175.0, nd)
	else:
		_decided = -1

	if _turning:
		t = _exit
		if (position - City.inter_center(position)).dot(_turn_dir) > 62.0:
			_turning = false
			dir = _turn_dir

	var want_angle := (t - position).angle()
	var blocked := _blocked_ahead(105.0)
	var want := max_speed * (0.42 if _turning else 0.92)
	# 被堵住就低速蠕行（不倒车），靠侧方偏移慢慢蹭出去
	if blocked and _stuck > 0.6:
		want = 30.0

	_ai_steer = _creep_around(delta, blocked, clampf(wrapf(want_angle - heading, -PI, PI) * 2.4, -1.0, 1.0), 0.5)
	if speed < want:
		_ai_thr = 1.0
		_ai_brk = 0.0
	else:
		_ai_thr = 0.0
		_ai_brk = 1.0 if speed > want + 25.0 else 0.0


func _ai_chase(delta: float) -> void:
	var tp := GameState.player.position if GameState.player != null else position
	var d := tp - position
	var dist := d.length()
	var want := max_speed if dist > 200.0 else max_speed * 0.55
	var blocked := _blocked_ahead(85.0)
	if blocked:
		want = 60.0

	_ai_steer = _creep_around(delta, blocked, clampf(wrapf(d.angle() - heading, -PI, PI) * 2.6, -1.0, 1.0), 0.65)
	if speed < want:
		_ai_thr = 1.0
		_ai_brk = 0.0
	else:
		_ai_thr = 0.0
		_ai_brk = 1.0 if speed > want + 25.0 else 0.0


## 撤离：背对玩家开走，走出视野后由 TrafficManager 回收
func _ai_leave(delta: float) -> void:
	var tp := GameState.player.position if GameState.player != null else position
	var away := position - tp
	if away.length() < 1.0:
		away = Vector2.from_angle(heading)
	var want := max_speed * 0.85
	var blocked := _blocked_ahead(85.0)
	if blocked:
		want = 60.0
	_ai_steer = _creep_around(delta, blocked, clampf(wrapf(away.angle() - heading, -PI, PI) * 2.4, -1.0, 1.0), 0.55)
	if speed < want:
		_ai_thr = 1.0
		_ai_brk = 0.0
	else:
		_ai_thr = 0.0
		_ai_brk = 1.0 if speed > want + 25.0 else 0.0


# ------------------------------------------------------------------ 绘制

func _draw() -> void:
	draw_set_transform(Vector2.ZERO, heading, Vector2.ONE)

	var L := _L
	var W := _W
	var body: Color = color.darkened(0.62) if wrecked else color

	# 影子
	draw_rect(Rect2(-L * 0.5 + 3.0, -W * 0.5 + 4.0, L, W), Color(0.0, 0.0, 0.0, 0.30))

	match kind:
		K_MOTO:
			_draw_moto(L, W, body)
		K_TRUCK:
			_draw_truck(L, W, body)
		K_BUS:
			_draw_bus(L, W, body)
		_:
			_draw_base(L, W, body)

	# 报废 / 受损
	if hp < 62.0 and not wrecked:
		var k := 1.0 - hp / 62.0
		var sy := -fmod(_burn * 26.0, 26.0)
		draw_circle(Vector2(-6.0, sy - 12.0), 7.0 + k * 5.0, Color(0.16, 0.15, 0.15, 0.34 * k))
	if wrecked:
		draw_circle(Vector2.ZERO, 17.0, Color(0.05, 0.04, 0.04, 0.62))
		for i in 5:
			var a := _burn * 4.2 + float(i) * 1.7
			var p := Vector2(sin(a) * 12.0, cos(a * 1.27) * 7.0)
			var rr := 7.0 + sin(a * 2.1) * 3.0
			draw_circle(p, rr, Color(1.0, 0.42 + 0.24 * sin(a), 0.08, 0.72))
			draw_circle(p, rr * 0.5, Color(1.0, 0.90, 0.55, 0.65))

	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## 车轮。size 是轮子沿车身方向的长度，摩托只有两个轮子
func _wheels(L: float, W: float, four: bool = true) -> void:
	var wlen := 11.0
	var wth := 6.0
	if kind == K_SUV or kind == K_PICKUP:
		wth = 7.0
	for sy in [-1.0, 1.0]:
		draw_rect(Rect2(L * 0.28 - wlen * 0.5, sy * (W * 0.5 - 1.0) - wth * 0.5, wlen, wth), Color(0.08, 0.08, 0.09))
		if four:
			draw_rect(Rect2(-L * 0.30 - wlen * 0.5, sy * (W * 0.5 - 1.0) - wth * 0.5, wlen, wth), Color(0.08, 0.08, 0.09))


## 前后灯。倒车时尾灯变白并加亮
func _lights(L: float, W: float) -> void:
	var reverse_now := reversing
	# 前大灯
	draw_rect(Rect2(L * 0.5 - 4.0, -W * 0.5 + 3.0, 4.0, 6.0), Color(0.98, 0.94, 0.72))
	draw_rect(Rect2(L * 0.5 - 4.0, W * 0.5 - 9.0, 4.0, 6.0), Color(0.98, 0.94, 0.72))
	# 尾灯 / 倒车灯
	if reverse_now:
		draw_rect(Rect2(-L * 0.5, -W * 0.5 + 3.0, 3.5, 6.0), Color(1.0, 0.99, 0.92))
		draw_rect(Rect2(-L * 0.5, W * 0.5 - 9.0, 3.5, 6.0), Color(1.0, 0.99, 0.92))
		draw_circle(Vector2(-L * 0.5 - 8.0, -W * 0.5 + 6.0), 5.0, Color(1.0, 0.98, 0.90, 0.35))
		draw_circle(Vector2(-L * 0.5 - 8.0, W * 0.5 - 6.0), 5.0, Color(1.0, 0.98, 0.90, 0.35))
	else:
		draw_rect(Rect2(-L * 0.5, -W * 0.5 + 3.0, 3.5, 6.0), Color(0.85, 0.18, 0.14))
		draw_rect(Rect2(-L * 0.5, W * 0.5 - 9.0, 3.5, 6.0), Color(0.85, 0.18, 0.14))


func _draw_base(L: float, W: float, body: Color) -> void:
	_wheels(L, W)
	draw_rect(Rect2(-L * 0.5, -W * 0.5, L, W), body)
	draw_rect(Rect2(-L * 0.5, -W * 0.5, L, W), body.darkened(0.5), false, 2.0)

	match kind:
		K_VAN:
			_det_van(L, W, body)
		K_SPORTS:
			_det_sports(L, W, body)
		K_SUV:
			_det_suv(L, W, body)
		K_PICKUP:
			_det_pickup(L, W, body)
		K_TAXI:
			_det_taxi(L, W, body)
		K_POLICE:
			_det_police(L, W, body)
		_:
			_det_sedan(L, W, body)

	_lights(L, W)


func _cabin_base(L: float, W: float, body: Color) -> Rect2:
	return Rect2(-L * 0.20, -W * 0.5 + 3.0, L * 0.44, W - 6.0)


func _det_sedan(L: float, W: float, body: Color) -> void:
	var cab := _cabin_base(L, W, body)
	draw_rect(cab, body.darkened(0.34))
	_draw_glass(L, W, cab)


func _det_van(L: float, W: float, body: Color) -> void:
	# 主厢体占大部分，左侧到尾门；前面一小段引擎盖
	var boxW := L * 0.66
	draw_rect(Rect2(-L * 0.5, -W * 0.5, boxW, W), body.lightened(0.06))
	draw_rect(Rect2(-L * 0.5, -W * 0.5, boxW, W), body.darkened(0.45), false, 2.0)
	# 厢体侧面两条凹线
	for i in 2:
		var y := -W * 0.5 + 8.0 + float(i) * (W - 16.0)
		draw_line(Vector2(-L * 0.5 + 4.0, y), Vector2(-L * 0.5 + boxW - 4.0, y), body.darkened(0.30), 1.5)
	# 驾驶座舱 + 挡风
	var cab := Rect2(L * 0.5 - L * 0.30, -W * 0.5 + 3.0, L * 0.28, W - 6.0)
	draw_rect(cab, body.darkened(0.34))
	draw_rect(Rect2(cab.position.x + cab.size.x - 2.0, -W * 0.5 + 4.5, 8.0, W - 9.0), Color(0.52, 0.66, 0.76, 0.92))
	draw_rect(Rect2(-L * 0.5 + 4.0, -W * 0.5 + 5.0, 5.0, W - 10.0), Color(0.34, 0.40, 0.48, 0.85))


func _det_sports(L: float, W: float, body: Color) -> void:
	# 长引擎盖 + 靠后的矮座舱 + 尾翼
	draw_rect(Rect2(L * 0.5 - L * 0.34, -W * 0.5 + 4.0, L * 0.30, W - 8.0), body.darkened(0.16))
	var cab := Rect2(-L * 0.10, -W * 0.5 + 4.0, L * 0.34, W - 8.0)
	draw_rect(cab, body.darkened(0.42))
	draw_rect(Rect2(cab.position.x + cab.size.x - 2.0, -W * 0.5 + 5.0, 9.0, W - 10.0), Color(0.46, 0.60, 0.74, 0.94))
	# 侧裙 + 尾翼
	draw_rect(Rect2(-L * 0.24, -W * 0.5 - 1.0, L * 0.44, 3.0), body.darkened(0.55))
	draw_rect(Rect2(-L * 0.5 + 2.0, -W * 0.5 - 2.0, 5.0, W + 4.0), body.darkened(0.50))
	# 双排气
	for sy in [-1.0, 1.0]:
		draw_circle(Vector2(-L * 0.5 + 1.0, sy * 6.0), 2.6, Color(0.30, 0.30, 0.33))


func _det_suv(L: float, W: float, body: Color) -> void:
	var cab := Rect2(-L * 0.26, -W * 0.5 + 3.0, L * 0.50, W - 6.0)
	draw_rect(cab, body.darkened(0.32))
	draw_rect(Rect2(cab.position.x + cab.size.x - 2.0, -W * 0.5 + 4.5, 8.0, W - 9.0), Color(0.50, 0.64, 0.74, 0.92))
	draw_rect(Rect2(cab.position.x - 5.0, -W * 0.5 + 5.0, 5.0, W - 10.0), Color(0.34, 0.42, 0.52, 0.88))
	# 车顶行李架
	for sy in [-1.0, 1.0]:
		draw_rect(Rect2(cab.position.x + 4.0, sy * (W * 0.5 - 7.0) - 1.0, cab.size.x - 10.0, 2.5), Color(0.28, 0.28, 0.30))
	# 底盘护杠
	draw_rect(Rect2(-L * 0.5, -W * 0.5 - 1.5, L * 0.30, 3.0), Color(0.22, 0.22, 0.24))


func _det_pickup(L: float, W: float, body: Color) -> void:
	var cab := Rect2(L * 0.5 - L * 0.52, -W * 0.5 + 3.0, L * 0.42, W - 6.0)
	draw_rect(cab, body.darkened(0.34))
	draw_rect(Rect2(cab.position.x + cab.size.x - 2.0, -W * 0.5 + 4.5, 8.0, W - 9.0), Color(0.52, 0.66, 0.76, 0.92))
	# 货斗
	var bed := Rect2(-L * 0.5, -W * 0.5, L * 0.44, W)
	draw_rect(bed, Color(0.30, 0.28, 0.26))
	draw_rect(bed, Color(0.22, 0.21, 0.20), false, 2.0)
	for i in 3:
		var y := -W * 0.5 + 5.0 + float(i) * (W - 10.0) * 0.42
		draw_line(Vector2(bed.position.x + 3.0, y), Vector2(bed.end.x - 3.0, y), Color(0.38, 0.36, 0.34), 1.5)


func _det_taxi(L: float, W: float, body: Color) -> void:
	var cab := _cabin_base(L, W, body)
	draw_rect(cab, body.darkened(0.30))
	_draw_glass(L, W, cab)
	# 车身侧面棋盘格
	var n := 7
	for i in n:
		var x := -L * 0.5 + 5.0 + float(i) * (L - 10.0) / float(n)
		if i % 2 == 0:
			continue
		draw_rect(Rect2(x, -W * 0.5 + 1.0, (L - 10.0) / float(n), W - 2.0), Color(0.16, 0.16, 0.20, 0.55))
	# 车顶灯箱
	draw_rect(Rect2(-7.0, -W * 0.5 - 5.0, 14.0, 6.0), Color(0.95, 0.80, 0.16))
	draw_rect(Rect2(-7.0, -W * 0.5 - 5.0, 14.0, 6.0), Color(0.35, 0.28, 0.06), false, 1.2)


func _det_police(L: float, W: float, body: Color) -> void:
	var cab := _cabin_base(L, W, body)
	draw_rect(cab, Color(0.85, 0.87, 0.90))
	_draw_glass(L, W, cab)
	# 前后白色涂装段
	draw_rect(Rect2(L * 0.5 - L * 0.22, -W * 0.5, L * 0.22, W), Color(0.88, 0.90, 0.93))
	draw_rect(Rect2(-L * 0.5, -W * 0.5, L * 0.16, W), Color(0.88, 0.90, 0.93))
	if not wrecked:
		var on := sin(_blink * 11.0) > 0.0
		draw_rect(Rect2(-5.0, -6.0, 10.0, 5.0), Color(0.25, 0.45, 1.0) if on else Color(0.20, 0.22, 0.30))
		draw_rect(Rect2(-5.0, 1.0, 10.0, 5.0), Color(1.0, 0.25, 0.25) if not on else Color(0.20, 0.22, 0.30))
		draw_rect(Rect2(-L * 0.20, -W * 0.5, L * 0.44, 4.0), Color(0.90, 0.92, 0.95))


func _draw_glass(_L: float, W: float, cab: Rect2) -> void:
	draw_rect(Rect2(cab.position.x + cab.size.x - 2.0, -W * 0.5 + 4.0, 7.0, W - 8.0), Color(0.50, 0.64, 0.74, 0.92))
	draw_rect(Rect2(cab.position.x - 6.0, -W * 0.5 + 4.5, 5.0, W - 9.0), Color(0.36, 0.46, 0.56, 0.90))


func _draw_truck(L: float, W: float, body: Color) -> void:
	_wheels(L, W)
	var cabW := L * 0.32
	# 货箱
	var box := Rect2(-L * 0.5, -W * 0.5 - 2.0, L - cabW - 4.0, W + 4.0)
	draw_rect(box, Color(0.72, 0.73, 0.75))
	draw_rect(box, Color(0.44, 0.45, 0.47), false, 2.0)
	var n := int(box.size.x / 22.0)
	for i in n:
		draw_line(Vector2(box.position.x + 6.0 + float(i) * 22.0, box.position.y + 4.0),
			Vector2(box.position.x + 6.0 + float(i) * 22.0, box.end.y - 4.0), Color(0.60, 0.61, 0.63), 1.5)
	# 车头
	var cab := Rect2(L * 0.5 - cabW, -W * 0.5, cabW, W)
	draw_rect(cab, body)
	draw_rect(cab, body.darkened(0.5), false, 2.0)
	draw_rect(Rect2(cab.position.x + cab.size.x - 4.0, -W * 0.5 + 4.0, 7.0, W - 8.0), Color(0.50, 0.64, 0.74, 0.92))
	draw_rect(Rect2(cab.position.x + 4.0, -W * 0.5 + 4.0, 4.0, W - 8.0), Color(0.34, 0.42, 0.52, 0.85))
	# 保险杠
	draw_rect(Rect2(L * 0.5 - 3.0, -W * 0.5 - 1.0, 3.0, W + 2.0), Color(0.26, 0.27, 0.29))
	_lights(L, W)


func _draw_bus(L: float, W: float, body: Color) -> void:
	_wheels(L, W)
	draw_rect(Rect2(-L * 0.5, -W * 0.5, L, W), body)
	draw_rect(Rect2(-L * 0.5, -W * 0.5, L, W), body.darkened(0.5), false, 2.0)
	# 一整排侧窗
	var n := int(L / 15.0)
	for i in n:
		var x := -L * 0.5 + 4.0 + float(i) * 15.0
		if x + 9.0 > L * 0.5 - 6.0:
			break
		draw_rect(Rect2(x, -W * 0.5 + 3.0, 9.0, W - 6.0), Color(0.42, 0.55, 0.66, 0.88))
	# 侧面广告条
	draw_rect(Rect2(-L * 0.5 + 4.0, W * 0.5 - 9.0, L - 12.0, 5.0), body.lightened(0.28))
	# 前后门线
	draw_line(Vector2(L * 0.5 - 12.0, -W * 0.5), Vector2(L * 0.5 - 12.0, W * 0.5), body.darkened(0.45), 1.5)
	draw_line(Vector2(-L * 0.5 + 14.0, -W * 0.5), Vector2(-L * 0.5 + 14.0, W * 0.5), body.darkened(0.45), 1.5)
	# 司机窗
	draw_rect(Rect2(L * 0.5 - 9.0, -W * 0.5 + 3.5, 6.0, W - 7.0), Color(0.50, 0.64, 0.74, 0.94))
	_lights(L, W)


func _draw_moto(L: float, W: float, body: Color) -> void:
	# 轮子
	draw_rect(Rect2(L * 0.34, -W * 0.5 - 1.0, 10.0, W + 2.0), Color(0.07, 0.07, 0.08))
	draw_rect(Rect2(-L * 0.44, -W * 0.5 - 1.0, 10.0, W + 2.0), Color(0.07, 0.07, 0.08))
	# 车架 + 油箱
	draw_rect(Rect2(-L * 0.30, -W * 0.30, L * 0.62, W * 0.60), body)
	draw_rect(Rect2(L * 0.02, -W * 0.22, L * 0.20, W * 0.44), body.lightened(0.14))
	draw_rect(Rect2(-L * 0.30, -W * 0.30, L * 0.62, W * 0.60), body.darkened(0.5), false, 1.5)
	# 车把
	draw_rect(Rect2(L * 0.28, -W * 0.9, 4.0, W * 1.8), Color(0.24, 0.25, 0.28))
	# 骑手：身体 + 头盔
	draw_rect(Rect2(-L * 0.16, -W * 0.26, L * 0.26, W * 0.52), Color(0.24, 0.26, 0.34))
	draw_circle(Vector2(L * 0.02, 0.0), W * 0.34, Color(0.82, 0.84, 0.88))
	draw_circle(Vector2(L * 0.05, 0.0), W * 0.22, Color(0.30, 0.44, 0.58, 0.85))
	# 前灯
	draw_circle(Vector2(L * 0.42, 0.0), 2.8, Color(1.0, 0.96, 0.76))
	draw_circle(Vector2(-L * 0.44, 0.0), 2.0, Color(0.85, 0.18, 0.14))
