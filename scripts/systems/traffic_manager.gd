class_name TrafficManager
extends Node

## 车流管理：在玩家周围的路网上维持一定数量的 AI 车辆与警车，并处理车辆之间的分离。
##
## 「车辆突然消失」这个 bug 就出在这里，三条规则一起修：
##   1. 警车不再因为通缉度衰减被凭空 queue_free —— 改成打标记后自己开走，
##      等它离开视野才回收（而且通缉度回升时还能重新加入追击）。
##   2. 回收半径跟视口大小挂钩（原来写死 2500，开大窗口/拉远镜头时不够），
##      并且只要还在画面里就绝不回收。
##   3. 刷新半径同样跟视口挂钩，车只会从画面外冒出来，不会凭空出现在眼前。

const MAX_TRAFFIC := 15

var node: Node2D = null
var vehicles: Array = []
var player: Node2D = null

var _despawn_r := 2600.0
var _view_r := 1200.0


func _process(_delta: float) -> void:
	if GameState.paused or GameState.indoor or player == null or node == null:
		return

	# 视口越大 / 镜头拉得越远，半径就要越大，否则会在画面边缘看到车凭空消失
	var vp := node.get_viewport()
	var z := 1.0
	if vp != null:
		var cam := vp.get_camera_2d()
		if cam != null:
			z = maxf(0.2, cam.zoom.x)
		_view_r = vp.get_visible_rect().size.length() * 0.5 / z
	_despawn_r = maxf(2600.0, _view_r + 900.0)

	var pp := player.position
	var cam_c := pp
	if vp != null:
		var cam := vp.get_camera_2d()
		if cam != null:
			cam_c = cam.get_screen_center_position()

	var guard := 0
	while vehicles.size() < MAX_TRAFFIC and guard < 4:
		guard += 1
		_spawn(false)

	_police(pp)

	var dead: Array = []
	for v in vehicles:
		if not is_instance_valid(v):
			dead.append(v)
			continue
		var o := v as Vehicle
		if o == null:
			continue
		if o.driver != null:
			continue                       # 玩家正在开的车绝对不能回收
		if o.keep and o != GameState.last_vehicle:
			# 玩家开过的车留着，但跑得太远（远超视野）还是放掉，免得越攒越多
			if o.position.distance_to(pp) < 4200.0:
				continue
		# 画面里的车一律不回收
		if o.position.distance_to(cam_c) < _view_r + 240.0:
			continue
		# 正在撤离的警车开远一点就走；普通车按回收半径
		var lim := _despawn_r * (0.55 if o.retiring else 1.0)
		if o.retiring and o.retire_t > 26.0:
			lim = _view_r + 700.0
		if o.position.distance_to(pp) > lim:
			dead.append(o)

	for d in dead:
		vehicles.erase(d)
		if is_instance_valid(d):
			(d as Node).queue_free()

	_separate()


## 警车数量：不够就（先召回撤离中的，再）刷新；多了就让最远的那辆开走，而不是删除
func _police(pp: Vector2) -> void:
	var want_police := int(GameState.wanted)
	var cops := 0
	var leaving: Array = []
	for v in vehicles:
		if not is_instance_valid(v):
			continue
		var o := v as Vehicle
		if o == null or not o.is_police:
			continue
		if o.retiring:
			leaving.append(o)
		elif o.driver == null:
			cops += 1

	if cops < want_police:
		if leaving.size() > 0:
			var back := leaving[0] as Vehicle
			back.retiring = false
			back.ai_mode = Vehicle.AI.CHASE
		else:
			_spawn(true)
		return
	if cops <= want_police:
		return

	var far: Vehicle = null
	var fd := -1.0
	for v in vehicles:
		if not is_instance_valid(v):
			continue
		var o := v as Vehicle
		if o == null or not o.is_police or o.retiring:
			continue
		if o.driver != null or o.keep:
			continue
		var d := o.position.distance_to(pp)
		if d > fd:
			fd = d
			far = o
	if far != null:
		far.retire()


func _spawn(police: bool) -> void:
	var pp := player.position
	# 刷新半径 = 视野外缘再往外一点，保证车是从画面外开进来的
	var near := maxf(900.0, _view_r + 260.0)
	var far2 := near + 700.0
	var ang := randf() * TAU
	var d := randf_range(near, far2) if police else randf_range(near, far2)
	var p := pp + Vector2.from_angle(ang) * d
	var dvec := Vector2.ZERO
	if randf() < 0.5:
		p.y = City.road_center(p.y)
		dvec = Vector2(1.0, 0.0) if randf() < 0.5 else Vector2(-1.0, 0.0)
	else:
		p.x = City.road_center(p.x)
		dvec = Vector2(0.0, 1.0) if randf() < 0.5 else Vector2(0.0, -1.0)
	p = City.snap_lane(p, dvec)

	var v := Vehicle.new()
	v.name = "V"
	node.add_child(v)
	v.setup(p, dvec.angle(), police)
	vehicles.append(v)


func _separate() -> void:
	var n := vehicles.size()
	for i in n:
		if not is_instance_valid(vehicles[i]):
			continue
		var a := vehicles[i] as Vehicle
		if a == null:
			continue
		for j in range(i + 1, n):
			if not is_instance_valid(vehicles[j]):
				continue
			var b := vehicles[j] as Vehicle
			if b == null:
				continue
			var d := b.position - a.position
			var dist := d.length()
			# 分离距离按两车的实际尺寸算，大巴/卡车不会被小车贴进去
			var want := maxf(a.crash_r, b.crash_r) * 2.0 + 12.0
			if dist < want and dist > 0.01:
				var push := d / dist * (want - dist) * 0.5
				a.position -= push
				b.position += push
				a.speed *= 0.94
				b.speed *= 0.94
