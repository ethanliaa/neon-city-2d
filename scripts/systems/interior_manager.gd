class_name InteriorManager
extends Node

## 进出建筑：把玩家从开放世界搬进程序化生成的室内，或从室内搬回门口。

var main: Node2D = null
var node: Node2D = null      # 挂载层（Main）
var player: Node2D = null
var cur: Interior = null
var home := Vector2.ZERO     # 门口世界坐标，退出后回到这里


func _process(_delta: float) -> void:
	if GameState.indoor:
		GameState.interior = cur


## 尝试进入附近的可进入建筑
func try_enter() -> bool:
	if player == null or GameState.world == null:
		return false
	if player.get("riding") != null:
		return false
	var area := Rect2(player.position - Vector2(160.0, 160.0), Vector2(320.0, 320.0))
	var list: Array = GameState.world.get_interiors(area)
	var best: Dictionary = {}
	var bd := 74.0
	for it in list:
		var d: Dictionary = it
		var dp: Vector2 = d["door"]
		var dist := dp.distance_to(player.position)
		if dist < bd:
			bd = dist
			best = d
	if best.is_empty():
		return false
	enter(best)
	return true


func enter(it: Dictionary) -> void:
	if cur != null or player == null:
		return
	home = player.position

	cur = Interior.new()
	cur.name = "Interior"
	cur.y_sort_enabled = true
	cur.z_as_relative = false
	cur.z_index = 5
	node.add_child(cur)
	var sd: int = int(it["s"])
	cur.setup(sd, String(it["title"]), String(it.get("code", "")), String(it.get("bk", "")))
	cur.home = home

	player.reparent(cur)
	player.position = cur.entry
	player.set("vel", Vector2.ZERO)

	GameState.indoor = true
	GameState.interior = cur
	main.world.visible = false
	main.entities.visible = false
	main.darkness.visible = false
	main.lights.visible = false
	_snap_camera()
	Sfx.play("door", 3.0, 0.3)
	cur.call("greet")
	GameState.toast("%s · 搜刮黄色标记，走到绿色出口按 F 离开" % cur.title, 5.0)


func exit() -> void:
	if cur == null or player == null:
		return
	player.reparent(main.entities)
	player.position = home
	player.set("vel", Vector2.ZERO)
	var sol: Array[Rect2] = GameState.world.get_solids(Rect2(home - Vector2(120.0, 120.0), Vector2(240.0, 240.0)))
	player.position = WorldManager.resolve(player.position, 13.0, sol)

	cur.queue_free()
	cur = null
	GameState.indoor = false
	GameState.interior = null
	main.world.visible = true
	main.entities.visible = true
	main.darkness.visible = true
	main.lights.visible = true
	_snap_camera()
	# 让区块以门口为中心立即重建
	if GameState.world.has_method("update_around"):
		GameState.world.set("_last", Vector2i(2147483647, 2147483647))
		GameState.world.update_around(home)


## 室内外坐标是两套空间，切换时必须让相机瞬间对齐，否则会看到画面长距离平移
func _snap_camera() -> void:
	var c := main.get("cam") as Camera2D
	if c == null or player == null:
		return
	c.position = player.position
	c.reset_smoothing()


## 室内按 F：优先搜刮，其次离开
func interact() -> void:
	if cur == null or player == null:
		return
	for l in cur.loots:
		var ld: Dictionary = l
		if bool(ld["taken"]):
			continue
		var lp: Vector2 = ld["p"]
		if lp.distance_to(player.position) > 46.0:
			continue
		ld["taken"] = true
		_grab(int(ld["kind"]))
		return
	if player.position.distance_to(cur.exit_pos) < 62.0:
		GameState.toast("离开 %s" % cur.title, 1.6)
		Sfx.play("door", 3.0, 0.3)
		exit()


## 站在收银台旁能否结账
func at_counter() -> bool:
	if not GameState.indoor or cur == null or player == null or cur.shop == "":
		return false
	return player.position.distance_to(cur.counter.get_center()) < 108.0


## 买下标号 i 的商品
func buy(i: int) -> void:
	if not at_counter():
		return
	var g: Array = cur.goods()
	if i < 0 or i >= g.size():
		return
	var it: Dictionary = g[i]
	var price := int(it["price"])
	if GameState.money < price:
		Sfx.play("deny", 0.0, 0.25)
		GameState.toast("现金不足，需要 ¥%d" % price, 2.2)
		return
	var act: String = String(it["act"])
	var w := GameState.weapons

	match act:
		"heal":
			if GameState.player_hp >= 99.5:
				GameState.toast("你的状态很好，不需要购买", 2.0)
				return
			GameState.player_hp = minf(100.0, GameState.player_hp + float(it["v"]))
		"ammo":
			if w == null:
				return
			w.add_ammo(int(it["i"]), int(it["v"]))
		"weapon":
			if w == null:
				return
			var wi := int(it["i"])
			if bool(w.unlocked[wi]):
				w.add_ammo(wi, int(Weapons.MAG[wi]) * 2)
				GameState.toast("已经有了，折算成 %s 子弹" % Weapons.NAME[wi], 2.6)
				GameState.money -= price
				return
			w.unlock(wi)
		"fix":
			var lv := GameState.last_vehicle
			if lv == null or not is_instance_valid(lv):
				GameState.toast("你还没有开过任何车", 2.4)
				return
			if (not bool(lv.get("wrecked"))) and float(lv.get("hp")) >= 99.5:
				GameState.toast("你的车状态良好，无需维修", 2.4)
				return
			lv.call("repair")
		_:
			# 道具类的兜底：给点现金回报
			GameState.money += int(round(float(price) * 1.6))
			GameState.toast("%s · 转手净赚 ¥%d" % [String(it["n"]), int(round(float(price) * 0.6))], 2.6)
			return

	GameState.money -= price
	Sfx.play("buy", 2.0, 0.25)
	GameState.toast("%s -¥%d" % [String(it["n"]), price], 2.4)


func _grab(kind: int) -> void:
	var w := GameState.weapons
	Sfx.play("pickup", 2.0, 0.12)
	match kind:
		0:
			var cash := 60 + randi() % 24 * 10
			GameState.money += cash
			GameState.toast("找到现金 +¥%d" % cash, 2.2)
		1:
			if w != null:
				w.add_ammo(1, 16)
			GameState.toast("找到手枪子弹 +16", 2.2)
		2:
			if w != null:
				w.add_ammo(2, 6)
			GameState.toast("找到霰弹 +6", 2.2)
		3:
			if w != null:
				w.add_ammo(3, 34)
			GameState.toast("找到冲锋枪子弹 +34", 2.2)
		_:
			if w != null:
				var got: String = w.unlock_random()
				GameState.toast(got, 2.6)
