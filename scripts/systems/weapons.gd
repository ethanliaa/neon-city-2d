class_name Weapons
extends Node2D

## 武器系统：赤手空拳 / 手枪 / 霰弹枪 / 冲锋枪。
## 负责开火、换弹、切换、子弹生成与命中特效，同时对外提供 fire_bullet() 供警车使用。

const NAME := ["赤手空拳", "手枪", "霰弹枪", "冲锋枪"]
const MAG := [0, 12, 6, 30]
const DMG := [26.0, 34.0, 16.0, 19.0]
const RATE := [0.42, 0.26, 0.82, 0.085]
const RANGE := [46.0, 660.0, 430.0, 720.0]
const SPREAD := [0.0, 0.030, 0.150, 0.072]
const PELLETS := [1, 1, 8, 1]
const RELOAD_T := [0.0, 1.15, 1.70, 1.50]
const SPEED := [0.0, 1550.0, 1250.0, 1650.0]
const AUTO := [true, false, false, true]     # 是否按住连发
const SFX := ["melee", "pistol", "shotgun", "smg"]
const SHAKE := [0.06, 0.10, 0.27, 0.055]     # 每种武器开火时的镜头震动量

var unlocked := [true, true, false, false]
var mag := [0, 12, 0, 0]
var reserve := [0, 24, 0, 0]
var cur := 1
var cd := 0.0
var reload_t := 0.0
var shots := 0

var bullets: Array = []
var solid_cache: Array[Rect2] = []
var _fx: Array = []
var _sref := Vector2(1e18, 1e18)
var _st := 0.0

var player: Node2D = null


func _process(delta: float) -> void:
	if GameState.paused or player == null:
		return

	_switch()
	if cd > 0.0:
		cd -= delta

	if reload_t > 0.0:
		reload_t -= delta
		if reload_t <= 0.0:
			_finish_reload()
	elif Input.is_action_just_pressed("reload"):
		start_reload()

	var want := Input.is_action_pressed("fire") if AUTO[cur] else Input.is_action_just_pressed("fire")
	if want and cd <= 0.0 and reload_t <= 0.0:
		_fire()

	_refresh_solids(delta)
	_cull()

	for i in range(_fx.size() - 1, -1, -1):
		var f: Dictionary = _fx[i]
		f["t"] = float(f["t"]) - delta
		if float(f["t"]) <= 0.0:
			_fx.remove_at(i)
	queue_redraw()


func _switch() -> void:
	for i in 4:
		if Input.is_action_just_pressed("w%d" % (i + 1)):
			select(i)
	if Input.is_action_just_pressed("next_weapon"):
		for k in 4:
			var i := (cur + 1 + k) % 4
			if bool(unlocked[i]):
				select(i)
				break


func select(i: int) -> void:
	if i < 0 or i > 3 or not bool(unlocked[i]) or i == cur:
		return
	cur = i
	reload_t = 0.0
	# 只有自动武器需要"切枪后别立刻泼弹"的保护。单发武器若也设冷却，
	# 玩家切枪后紧接着点的那一下会被 just_pressed 窗口吃掉（表现为左键没反应）。
	if AUTO[i]:
		cd = maxf(cd, 0.18)
	GameState.toast("切换到 %s" % NAME[cur], 1.4)


func start_reload() -> void:
	if cur == 0 or mag[cur] >= MAG[cur] or reserve[cur] <= 0:
		return
	reload_t = RELOAD_T[cur]
	Sfx.play("reload", -7.0, 0.2)
	GameState.toast("换弹…", 0.9)


func _finish_reload() -> void:
	var need := int(MAG[cur]) - int(mag[cur])
	var take := mini(need, int(reserve[cur]))
	mag[cur] += take
	reserve[cur] -= take
	if take > 0:
		Sfx.play("click", -9.0, 0.12)


func add_ammo(i: int, n: int) -> void:
	if not bool(unlocked[i]):
		unlocked[i] = true
	reserve[i] += n
	if mag[i] <= 0 and cur == i:
		_finish_reload()


func unlock(i: int) -> void:
	if bool(unlocked[i]):
		reserve[i] += MAG[i] * 2
		return
	unlocked[i] = true
	mag[i] = MAG[i]
	reserve[i] += MAG[i] * 2
	select(i)


func unlock_random() -> String:
	var cand := []
	for i in range(1, 4):
		if bool(unlocked[i]):
			cand.append(i)
	if cand.size() > 0 and randf() < 0.55:
		var i := int(cand[randi() % cand.size()])
		var n := 12 + randi() % 20
		reserve[i] += n
		return "找到 %s 子弹 +%d" % [NAME[i], n]
	var i2 := 1 + randi() % 3
	if bool(unlocked[i2]):
		reserve[i2] += 20
		return "找到 %s 子弹 +20" % NAME[i2]
	unlocked[i2] = true
	mag[i2] = MAG[i2]
	reserve[i2] += MAG[i2] * 2
	select(i2)
	return "找到武器：%s！" % NAME[i2]


# ------------------------------------------------------------------ 开火

func _fire() -> void:
	if not bool(player.get("alive")) or player.get("riding") != null:
		return
	cd = RATE[cur]

	if cur == 0:
		_melee()
		return

	if mag[cur] <= 0:
		if reserve[cur] > 0:
			start_reload()
		else:
			Sfx.play("empty", -6.0, 0.25)
			GameState.toast("%s 没子弹了（室内搜刮可补给）" % NAME[cur], 1.6)
			cd = 0.4
		return

	Sfx.play(SFX[cur], 0.0, 0.03, randf_range(0.95, 1.05))
	GameState.shake(SHAKE[cur])
	mag[cur] -= 1
	shots += 1
	var aim: float = float(player.get("aim"))
	var origin := player.position + Vector2.from_angle(aim) * 24.0
	for _p in PELLETS[cur]:
		var a := aim + randf_range(-SPREAD[cur], SPREAD[cur])
		fire_bullet(origin, Vector2.from_angle(a), float(SPEED[cur]), DMG[cur], RANGE[cur] / float(SPEED[cur]), true)
	player.set("muzzle", 0.07)
	if shots % 4 == 1:
		GameState.add_wanted(0.10)
		GameState.shots_fired += 1


func _melee() -> void:
	Sfx.play("melee", -8.0, 0.15)
	GameState.shake(0.05)
	player.set("punch", 0.26)
	var aim: float = float(player.get("aim"))
	var fwd := Vector2.from_angle(aim)
	for pd in GameState.peds:
		var o := pd as Node2D
		if o == null or not is_instance_valid(o) or o == player:
			continue
		var d := o.position - player.position
		if d.length() < RANGE[0] and d.normalized().dot(fwd) > 0.35:
			if o.has_method("hit"):
				o.hit(DMG[0])
			GameState.add_wanted(0.25)
			blood(o.position)
	for v in GameState.vehicles:
		if not is_instance_valid(v):
			continue
		var c := v as Node2D
		var d2 := c.position - player.position
		if d2.length() < RANGE[0] + 12.0 and d2.normalized().dot(fwd) > 0.35:
			if c.has_method("damage"):
				c.damage(DMG[0] * 0.6, true)
			spark(c.position)


func fire_bullet(p: Vector2, dir: Vector2, speed: float, dmg: float, life: float, by_player: bool) -> void:
	var b := Bullet.new()
	b.name = "B"
	add_child(b)
	b.fire(p, dir, speed, dmg, life, by_player)
	bullets.append(b)


func spark(p: Vector2) -> void:
	Sfx.at("impact", p, -6.0, 0.07)
	_fx.append({"p": p, "t": 0.20, "life": 0.20, "c": Color(1.0, 0.85, 0.45), "r": 9.0})
	for _i in 3:
		_fx.append({
			"p": p, "t": 0.26, "life": 0.26,
			"c": Color(1.0, 0.72, 0.30), "r": 3.0,
			"v": Vector2.from_angle(randf() * TAU) * randf_range(60.0, 190.0),
		})


func blood(p: Vector2) -> void:
	for _i in 5:
		_fx.append({
			"p": p, "t": 0.45, "life": 0.45,
			"c": Color(0.72, 0.12, 0.12), "r": 3.4,
			"v": Vector2.from_angle(randf() * TAU) * randf_range(20.0, 90.0),
		})


## 清理已经销毁的子弹引用，否则数组会无限增长
func _cull() -> void:
	for i in range(bullets.size() - 1, -1, -1):
		# 注意：必须先 is_instance_valid 再 cast，否则对象已释放时会抛错
		if not is_instance_valid(bullets[i]):
			bullets.remove_at(i)


## 当前仍然在飞的子弹数量
func live_bullets() -> int:
	return bullets.size()


func _refresh_solids(delta: float) -> void:
	if GameState.indoor or GameState.world == null:
		return
	_st -= delta
	var p := player.position
	if _st > 0.0 and p.distance_to(_sref) < 300.0:
		return
	_st = 0.25
	_sref = p
	solid_cache = GameState.world.get_solids(Rect2(p - Vector2(760.0, 760.0), Vector2(1520.0, 1520.0)))


func _draw() -> void:
	for f in _fx:
		var fd: Dictionary = f
		var k := clampf(float(fd["t"]) / float(fd["life"]), 0.0, 1.0)
		var p: Vector2 = fd["p"]
		if fd.has("v"):
			p += Vector2(fd["v"]) * (1.0 - k) * 0.30
		var c: Color = fd["c"]
		draw_circle(p, float(fd["r"]) * k, Color(c.r, c.g, c.b, 0.85 * k))
