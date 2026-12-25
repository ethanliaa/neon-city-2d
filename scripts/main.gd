extends Node2D

## 游戏入口：全部层级在代码中创建，无需在编辑器里手动连线。
## 打开项目后直接按 F5 即可运行。

var world: WorldManager
var entities: Node2D
var player: Player
var cam: Camera2D
var darkness: Darkness
var lights: Lights
var ui_layer: CanvasLayer
var ui: HUD
var mission: Mission
var traffic: TrafficManager
var peds: PedManager
var pickups: PickupManager
var weapons: Weapons
var interiors: InteriorManager
var camfx: CameraFx


func _ready() -> void:
	randomize()

	# 世界层（道路 / 建筑 / 街区）
	world = WorldManager.new()
	world.name = "World"
	world.z_as_relative = false
	world.z_index = 0
	add_child(world)

	# 实体层（按 y 排序，实现前后遮挡）
	entities = Node2D.new()
	entities.name = "Entities"
	entities.y_sort_enabled = true
	entities.z_as_relative = false
	entities.z_index = 10
	add_child(entities)

	player = Player.new()
	player.name = "Player"
	player.position = Vector2(City.road_center(0.0), City.road_center(0.0))
	entities.add_child(player)

	cam = Camera2D.new()
	cam.name = "Camera"
	cam.zoom = Vector2(1.0, 1.0)
	cam.position = player.position
	add_child(cam)

	# 镜头反馈（震动 / 冲击变焦 / 驾驶前瞻）：接管平滑，所以引擎平滑由它关掉
	camfx = CameraFx.new()
	camfx.name = "CameraFx"
	camfx.setup(cam)
	add_child(camfx)

	# 夜色层与灯光层（世界坐标系，跟随相机真实中心）
	darkness = Darkness.new()
	darkness.name = "Darkness"
	darkness.z_as_relative = false
	darkness.z_index = 50
	add_child(darkness)

	lights = Lights.new()
	lights.name = "Lights"
	lights.z_as_relative = false
	lights.z_index = 51
	add_child(lights)

	# 武器层（子弹与命中特效，室内外都要可见，所以挂在根节点下）
	weapons = Weapons.new()
	weapons.name = "Weapons"
	weapons.z_as_relative = false
	weapons.z_index = 60
	weapons.player = player
	add_child(weapons)

	# 系统
	mission = Mission.new()
	mission.name = "Mission"
	mission.player = player
	add_child(mission)

	traffic = TrafficManager.new()
	traffic.name = "TrafficManager"
	traffic.node = entities
	traffic.player = player
	add_child(traffic)

	peds = PedManager.new()
	peds.name = "PedManager"
	peds.node = entities
	peds.player = player
	add_child(peds)

	pickups = PickupManager.new()
	pickups.name = "PickupManager"
	pickups.node = entities
	pickups.player = player
	add_child(pickups)

	interiors = InteriorManager.new()
	interiors.name = "InteriorManager"
	interiors.main = self
	interiors.node = self
	interiors.player = player
	add_child(interiors)

	# 界面层
	ui_layer = CanvasLayer.new()
	ui_layer.name = "UILayer"
	ui_layer.layer = 20
	add_child(ui_layer)

	ui = HUD.new()
	ui.name = "HUD"
	ui.main = self
	ui_layer.add_child(ui)

	GameState.world = world
	GameState.player = player
	GameState.main = self
	GameState.vehicles = traffic.vehicles
	GameState.peds = peds.peds
	GameState.weapons = weapons

	world.update_around(player.position)
	GameState.toast("霓虹都市 · WASD 移动 · F 上车/进屋 · 鼠标左键开火 · ESC 帮助", 6.0)


func _process(delta: float) -> void:
	# 循环音的音量渐变按真实帧间隔推进（高刷屏才不会跑快）
	Sfx.set_frame_delta(delta)

	if Input.is_action_just_pressed("pause"):
		GameState.paused = not GameState.paused

	if Input.is_action_just_pressed("mute"):
		var m := bool(Sfx.toggle_mute())
		GameState.toast("音效已%s" % ("关闭" if m else "开启"), 1.6)

	var in_car := player.riding != null and is_instance_valid(player.riding)
	# 相机焦点始终跟随玩家的真实位置（室内坐标自成一套）
	camfx.focus = player.position

	# 区块流式加载要用室外坐标：室内时用门口，驾驶时用车
	var wfocus := player.position
	if GameState.indoor:
		wfocus = interiors.home
	elif in_car:
		wfocus = player.riding.position
	if not GameState.indoor:
		world.update_around(wfocus)

	# 驾驶时轻微拉远视野，并按行进方向往前带一点，速度感更足；室内拉近一点
	var vs := get_viewport().get_visible_rect().size
	var z := 1.0
	camfx.look = Vector2.ZERO
	if GameState.indoor:
		z = 1.35
	elif in_car:
		var sp := absf(float(player.riding.get("speed")))
		var mx := maxf(1.0, float(player.riding.get("max_speed")))
		var k := clampf(sp / mx, 0.0, 1.0)
		z = 1.0 - 0.18 * k
		var fwd := Vector2.from_angle(float(player.riding.get("heading")))
		if sp > 2.0 and float(player.riding.get("speed")) < -2.0:
			fwd = -fwd
		camfx.look = fwd * 96.0 * k
	camfx.zoom_target = z
	_audio(delta, in_car)

	# 相机有平滑，实际呈现中心要用 get_screen_center_position()
	var vcenter := cam.get_screen_center_position()
	darkness.position = vcenter
	lights.position = vcenter
	darkness.set_view(vs, cam.zoom.x)
	lights.set_view(vs, cam.zoom.x)

	if Input.is_action_just_pressed("interact"):
		if GameState.indoor:
			interiors.interact()
		elif in_car:
			player.exit_car()
		elif not interiors.try_enter():
			player._try_enter()

	if Input.is_action_just_pressed("job"):
		mission.toggle()

	for i in 5:
		if Input.is_action_just_pressed("buy%d" % (i + 1)):
			interiors.buy(i)
			break

	if Input.is_action_just_pressed("horn"):
		_horn()


## 循环音：引擎 / 胎噪 / 警笛，都由玩家周围的状态驱动
func _audio(_delta: float, in_car: bool) -> void:
	if GameState.paused:
		Sfx.engine(false, 0.0, 0.0)
		Sfx.tire(0.0)
		Sfx.siren(Vector2.ZERO, false)
		return

	# 引擎：只有玩家开的车才有，速度决定音高，油门决定音量
	if in_car and not GameState.indoor:
		var v := player.riding
		var sp := absf(float(v.get("speed")))
		var mx := maxf(1.0, float(v.get("max_speed")))
		var thr := 1.0 if Input.is_action_pressed("up") else 0.0
		if Input.is_action_pressed("down"):
			thr = maxf(thr, 0.35)
		Sfx.engine(true, clampf(sp / mx, 0.0, 1.0), thr)

		# 胎噪：手刹甩尾，或高速大角度转向
		var steer := absf(Input.get_axis("left", "right"))
		var scr := 0.0
		if Input.is_action_pressed("handbrake") and sp > 70.0:
			scr = clampf(sp / 260.0, 0.0, 1.0)
		elif sp > 190.0 and steer > 0.55:
			scr = clampf((sp - 190.0) / 240.0, 0.0, 1.0) * steer
		Sfx.tire(scr)
	else:
		Sfx.engine(false, 0.0, 0.0)
		Sfx.tire(0.0)

	# 警笛：跟着最近的一辆在追击的警车
	var sp2 := Vector2.ZERO
	var sd := 1500.0
	var src := player.position
	if in_car:
		src = player.riding.position
	if not GameState.indoor:
		for v in GameState.vehicles:
			if not is_instance_valid(v):
				continue
			var o: Node2D = v as Node2D
			if o == null:
				continue
			if not bool(o.get("is_police")) or bool(o.get("wrecked")):
				continue
			if bool(o.get("retiring")):
				continue
			var d := o.position.distance_to(src)
			if d < sd:
				sd = d
				sp2 = o.position
	Sfx.siren(sp2, sd < 1500.0)


## 供各系统触发镜头震动（GameState.shake 转发到这里）
func shake(v: float) -> void:
	camfx.shake(v)


func kick(v: float) -> void:
	camfx.kick(v)


func _horn() -> void:
	var at := player.position
	var in_car := player.riding != null and is_instance_valid(player.riding)
	if in_car:
		at = player.riding.position
	var n := 0
	for v in GameState.vehicles:
		var o := v as Vehicle
		if o == null or not is_instance_valid(o):
			continue
		if o.driver != null:
			continue
		if o.position.distance_to(at) < 300.0:
			o.horn_freeze = 1.4
			n += 1
	if in_car:
		Sfx.play("horn", 1.0, 0.5)
	else:
		Sfx.at("horn", at, 2.0, 0.5)
	GameState.toast("嘟——" if n > 0 else "嘟——（附近没有车辆）", 1.2)
