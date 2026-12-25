class_name HUD
extends Node2D

## 抬头显示：金钱 / 时钟 / 通缉星 / 体力 / 武器 / 小地图 / 车速表 / 任务指示 / 提示 / 暂停帮助。

var main: Node2D = null
var _f: Font = null


func _ready() -> void:
	_f = ThemeDB.fallback_font


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var vs := get_viewport().get_visible_rect().size
	var gs := GameState
	var player := gs.player

	# ---- 受伤红屏
	if gs.flash > 0.01:
		draw_rect(Rect2(Vector2.ZERO, vs), Color(0.75, 0.06, 0.06, 0.30 * gs.flash))

	# ---- 左上状态面板
	_panel(Rect2(14.0, 14.0, 232.0, 124.0))
	_text(Vector2(30.0, 46.0), "¥ %d" % gs.money, 24, Color(0.58, 0.95, 0.58))
	_text(Vector2(30.0, 74.0), gs.clock_string(), 19, Color(0.84, 0.88, 0.96))
	if gs.wanted > 0.12:
		_text(Vector2(30.0, 98.0), "通缉", 15, Color(1.0, 0.72, 0.42))
		for i in int(ceil(gs.wanted)):
			draw_colored_polygon(_star(Vector2(86.0 + float(i) * 24.0, 92.0), 10.0), Color(1.0, 0.78, 0.25))
	_health(Vector2(30.0, 108.0))

	# ---- 小地图
	_minimap(vs)

	# ---- 车速
	if player != null and player.get("riding") != null and not gs.indoor:
		_speedo(vs, player.get("riding") as Node2D)

	# ---- 任务
	if main != null and main.mission.active and not gs.indoor:
		_mission(vs)

	# ---- 武器面板与准星
	_weapon(vs)
	_crosshair(vs)

	# ---- 提示
	_hint(vs)

	# ---- 商店收银台
	_shop(vs)

	# ---- 浮动消息
	if gs.message != "":
		var s := gs.message
		var w := float(_f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x)
		var p := Vector2(vs.x * 0.5 - w * 0.5, vs.y - 148.0)
		_panel(Rect2(p.x - 16.0, p.y - 26.0, w + 32.0, 40.0))
		_text(p, s, 19, Color(1.0, 0.92, 0.55))

	# ---- 暂停
	if gs.paused:
		draw_rect(Rect2(Vector2.ZERO, vs), Color(0.02, 0.03, 0.05, 0.72))
		var cx := vs.x * 0.5
		_text(Vector2(cx - 150.0, vs.y * 0.5 - 150.0), "霓虹都市 NEON CITY", 30, Color(0.60, 0.90, 1.0))
		var lines := [
			"WASD / 方向键   移动",
			"Shift           疾跑",
			"F / E           上车 / 下车 / 进屋 / 搜刮",
			"W / S           油门 / 刹车倒车",
			"A / D           转向",
			"空格            手刹",
			"鼠标左键        开火（瞄准跟随鼠标）",
			"R               换弹",
			"1 / 2 / 3 / 4   拳头 / 手枪 / 霰弹 / 冲锋枪",
			"Q               切换武器",
			"F               在店里走到收银台，按 5~9 结账",
			"G               接单 / 放弃送单",
			"H               鸣笛（视觉提示 + 喇叭声）",
			"M               音效开 / 关",
			"ESC             继续游戏",
		]
		var y := vs.y * 0.5 - 92.0
		for l in lines:
			_text(Vector2(cx - 150.0, y), l, 19, Color(0.88, 0.92, 1.0))
			y += 28.0


# ------------------------------------------------------------------ 组件

func _panel(r: Rect2) -> void:
	draw_rect(r, Color(0.04, 0.05, 0.08, 0.66))
	draw_rect(r, Color(0.52, 0.60, 0.72, 0.34), false, 2.0)


func _text(p: Vector2, s: String, size: int, c: Color) -> void:
	if _f == null:
		return
	draw_string(_f, p + Vector2(1.0, 1.0), s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.0, 0.0, 0.0, 0.75))
	draw_string(_f, p, s, HORIZONTAL_ALIGNMENT_LEFT, -1, size, c)


func _star(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var ang := -PI * 0.5 + float(i) * PI / 5.0
		var rr := r if i % 2 == 0 else r * 0.44
		pts.append(c + Vector2.from_angle(ang) * rr)
	return pts


func _health(p: Vector2) -> void:
	var w := 200.0
	draw_rect(Rect2(p.x, p.y, w, 13.0), Color(0.10, 0.11, 0.14, 0.90))
	draw_rect(Rect2(p.x, p.y, w, 13.0), Color(0.45, 0.50, 0.60, 0.45), false, 1.5)
	var k := clampf(GameState.player_hp / 100.0, 0.0, 1.0)
	var c := Color(0.35, 0.90, 0.45).lerp(Color(0.95, 0.25, 0.22), 1.0 - k)
	draw_rect(Rect2(p.x + 1.5, p.y + 1.5, (w - 3.0) * k, 10.0), c)
	_text(Vector2(p.x + w + 10.0, p.y + 12.0), "%d" % int(GameState.player_hp), 14, Color(0.85, 0.90, 0.96))


func _minimap(vs: Vector2) -> void:
	var mm := Rect2(vs.x - 258.0, 14.0, 244.0, 244.0)
	draw_rect(mm, Color(0.03, 0.04, 0.06, 0.80))
	draw_rect(mm, Color(0.52, 0.60, 0.72, 0.36), false, 2.0)

	if GameState.indoor:
		_minimap_indoor(mm)
		return

	var focus := Vector2.ZERO
	if GameState.player != null:
		focus = GameState.player.position
		if GameState.player.get("riding") != null:
			var r := GameState.player.get("riding") as Node2D
			if r != null:
				focus = r.position

	var sc := 0.085
	var wv := mm.size / sc
	var x0 := focus.x - wv.x * 0.5
	var y0 := focus.y - wv.y * 0.5

	# 路网
	var b0 := int(floor(x0 / City.PITCH)) - 1
	var b1 := int(floor((x0 + wv.x) / City.PITCH)) + 1
	for b in range(b0, b1 + 1):
		var sx := mm.position.x + (float(b) * City.PITCH - x0) * sc
		var a := clampf(sx, mm.position.x, mm.end.x)
		var c := clampf(sx + City.ROAD * sc, mm.position.x, mm.end.x)
		if c > a:
			draw_rect(Rect2(a, mm.position.y, c - a, mm.size.y), Color(0.26, 0.28, 0.32))
	var c0 := int(floor(y0 / City.PITCH)) - 1
	var c1 := int(floor((y0 + wv.y) / City.PITCH)) + 1
	for b in range(c0, c1 + 1):
		var sy := mm.position.y + (float(b) * City.PITCH - y0) * sc
		var a := clampf(sy, mm.position.y, mm.end.y)
		var c := clampf(sy + City.ROAD * sc, mm.position.y, mm.end.y)
		if c > a:
			draw_rect(Rect2(mm.position.x, a, mm.size.x, c - a), Color(0.26, 0.28, 0.32))

	# 可进入建筑
	if main != null:
		for it in main.world.get_interiors(Rect2(x0, y0, wv.x, wv.y)):
			var d: Dictionary = it
			var dp: Vector2 = d["door"]
			var mp := Vector2(mm.position.x + (dp.x - x0) * sc, mm.position.y + (dp.y - y0) * sc)
			if mm.has_point(mp):
				draw_rect(Rect2(mp.x - 2.5, mp.y - 2.5, 5.0, 5.0), Color(1.0, 0.84, 0.30))

	# 任务点
	if main != null and main.mission.active:
		var mp := Vector2(mm.position.x + (main.mission.target.x - x0) * sc,
			mm.position.y + (main.mission.target.y - y0) * sc)
		if mm.has_point(mp):
			draw_circle(mp, 5.0, Color(1.0, 0.84, 0.20))

	# 车辆
	for v in GameState.vehicles:
		if not is_instance_valid(v):
			continue
		var o := v as Node2D
		var p := Vector2(mm.position.x + (o.position.x - x0) * sc, mm.position.y + (o.position.y - y0) * sc)
		if not mm.has_point(p):
			continue
		draw_circle(p, 3.0, Color(0.35, 0.85, 1.0) if bool(o.get("is_police")) else Color(0.95, 0.35, 0.35))

	# 玩家
	if GameState.player != null:
		var pp := Vector2(mm.position.x + (focus.x - x0) * sc, mm.position.y + (focus.y - y0) * sc)
		var ang := 0.0
		if GameState.player.get("riding") != null:
			var r := GameState.player.get("riding") as Node2D
			if r != null:
				ang = float(r.get("heading"))
		elif GameState.player.get("facing") != null:
			ang = float(GameState.player.get("facing"))
		var fwd := Vector2.from_angle(ang)
		var side := Vector2(-fwd.y, fwd.x)
		draw_colored_polygon(PackedVector2Array([
			pp + fwd * 8.0, pp - fwd * 5.0 + side * 5.0, pp - fwd * 5.0 - side * 5.0
		]), Color(1.0, 1.0, 1.0))

	_text(Vector2(mm.position.x + 8.0, mm.end.y - 10.0), "N", 15, Color(0.7, 0.75, 0.85))


## 室内小地图：墙体、家具、战利品与出口
func _minimap_indoor(mm: Rect2) -> void:
	var cur := GameState.interior
	if cur == null:
		return
	var sc: float = minf(mm.size.x / Interior.W, mm.size.y / Interior.H)
	var ox := mm.position.x + (mm.size.x - Interior.W * sc) * 0.5
	var oy := mm.position.y + (mm.size.y - Interior.H * sc) * 0.5

	draw_rect(Rect2(ox, oy, Interior.W * sc, Interior.H * sc), Color(0.24, 0.20, 0.17))
	for s in cur.solids:
		var sr: Rect2 = s
		draw_rect(Rect2(ox + sr.position.x * sc, oy + sr.position.y * sc, sr.size.x * sc, sr.size.y * sc),
			Color(0.55, 0.50, 0.44))

	for l in cur.loots:
		var ld: Dictionary = l
		if bool(ld["taken"]):
			continue
		var lp: Vector2 = ld["p"]
		draw_rect(Rect2(ox + lp.x * sc - 2.0, oy + lp.y * sc - 2.0, 4.0, 4.0), Color(1.0, 0.84, 0.20))

	var ep: Vector2 = cur.exit_pos
	draw_circle(Vector2(ox + ep.x * sc, oy + ep.y * sc), 4.0, Color(0.40, 1.0, 0.60))

	if GameState.player != null:
		draw_circle(Vector2(ox + GameState.player.position.x * sc, oy + GameState.player.position.y * sc),
			4.0, Color(1.0, 1.0, 1.0))
	_text(Vector2(mm.position.x + 8.0, mm.end.y - 10.0), "室内", 15, Color(0.7, 0.75, 0.85))


func _speedo(vs: Vector2, car: Node2D) -> void:
	var c := Vector2(vs.x - 108.0, vs.y - 108.0)
	draw_circle(c, 76.0, Color(0.04, 0.05, 0.08, 0.66))
	draw_arc(c, 76.0, PI * 0.75, PI * 2.25, 40, Color(0.45, 0.52, 0.65, 0.55), 3.0, true)
	var sp := absf(float(car.get("speed")))
	var mx := maxf(1.0, float(car.get("max_speed")))
	var frac := clampf(sp / mx, 0.0, 1.0)
	draw_arc(c, 76.0, PI * 0.75, PI * 0.75 + PI * 1.5 * frac, 40, Color(0.35, 0.85, 1.0), 5.0, true)
	var ang := PI * 0.75 + PI * 1.5 * frac
	draw_line(c, c + Vector2.from_angle(ang) * 62.0, Color(1.0, 0.85, 0.35), 3.0, true)
	var kmh := int(sp * 0.36)
	var s := "%d" % kmh
	var w := float(_f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x)
	_text(Vector2(c.x - w * 0.5, c.y + 10.0), s, 26, Color(0.95, 0.97, 1.0))
	var u := "km/h"
	var w2 := float(_f.get_string_size(u, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x)
	_text(Vector2(c.x - w2 * 0.5, c.y + 30.0), u, 14, Color(0.65, 0.70, 0.80))

	# 倒挡指示：挂 R 挡时亮琥珀色 R，车尾灯同步变白
	var raw := float(car.get("speed"))
	var rv := bool(car.get("gear_rev")) or raw < -6.0
	var g := "R" if rv else "D"
	var gc := Color(1.0, 0.62, 0.22) if rv else Color(0.55, 0.80, 1.0)
	var gw := float(_f.get_string_size(g, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x)
	_text(Vector2(c.x - gw * 0.5, c.y - 44.0), g, 22, gc)
	if rv:
		var tip := "倒车 · 转向与前进相反"
		var tw := float(_f.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x)
		_text(Vector2(c.x - tw * 0.5, c.y + 50.0), tip, 14, Color(1.0, 0.72, 0.35))


func _weapon(vs: Vector2) -> void:
	var w := GameState.weapons
	if w == null:
		return
	var ci := int(w.get("cur"))
	var r := Rect2(14.0, vs.y - 104.0, 258.0, 90.0)
	_panel(r)
	var nm: String = w.NAME[ci]
	_text(Vector2(r.position.x + 16.0, r.position.y + 28.0), nm, 20, Color(0.95, 0.96, 1.0))

	if ci == 0:
		_text(Vector2(r.position.x + 16.0, r.position.y + 58.0), "近战 · 鼠标左键挥拳", 16, Color(0.72, 0.78, 0.88))
	else:
		var m: int = w.mag[ci]
		var rv: int = w.reserve[ci]
		var ms: String = "%d / %d" % [m, rv]
		_text(Vector2(r.position.x + 16.0, r.position.y + 64.0), ms, 30,
			Color(1.0, 0.92, 0.55) if m > 0 else Color(1.0, 0.42, 0.36))
		var cap: String = "弹匣 %d" % w.MAG[ci]
		_text(Vector2(r.position.x + 150.0, r.position.y + 62.0), cap, 15, Color(0.70, 0.76, 0.86))

		var rt := float(w.get("reload_t"))
		if rt > 0.0:
			var k := 1.0 - clampf(rt / float(w.RELOAD_T[ci]), 0.0, 1.0)
			draw_rect(Rect2(r.position.x + 16.0, r.position.y + 74.0, 226.0, 8.0), Color(0.12, 0.13, 0.16, 0.9))
			draw_rect(Rect2(r.position.x + 16.0, r.position.y + 74.0, 226.0 * k, 8.0), Color(0.40, 0.85, 1.0))

	# 未解锁提示
	var slots := ""
	for i in range(1, 4):
		if bool(w.unlocked[i]):
			slots += "%d:%s  " % [i + 1, ["", "手枪", "霰弹", "冲锋"][i]]
	_text(Vector2(r.position.x + 16.0, vs.y - 8.0), slots, 14, Color(0.62, 0.68, 0.80))


func _crosshair(vs: Vector2) -> void:
	var mp := get_viewport().get_mouse_position()
	if mp.x < 0.0 or mp.y < 0.0 or mp.x > vs.x or mp.y > vs.y:
		return
	var w := GameState.weapons
	var armed := w != null and int(w.get("cur")) > 0
	var c := Color(1.0, 0.35, 0.32, 0.92) if armed else Color(1.0, 1.0, 1.0, 0.75)
	var g := 6.0
	var l := 13.0
	draw_line(mp + Vector2(g, 0.0), mp + Vector2(g + l, 0.0), c, 2.0)
	draw_line(mp - Vector2(g, 0.0), mp - Vector2(g + l, 0.0), c, 2.0)
	draw_line(mp + Vector2(0.0, g), mp + Vector2(0.0, g + l), c, 2.0)
	draw_line(mp - Vector2(0.0, g), mp - Vector2(0.0, g + l), c, 2.0)
	draw_circle(mp, 1.8, c)


func _mission(vs: Vector2) -> void:
	var t: Vector2 = main.mission.target
	var cam: Camera2D = main.cam
	var sp := (t - cam.get_screen_center_position()) * cam.zoom.x + vs * 0.5
	var inner := Rect2(Vector2.ZERO, vs).grow(-70.0)
	if inner.has_point(sp):
		draw_circle(sp, 9.0, Color(1.0, 0.84, 0.20, 0.90))
		draw_circle(sp, 17.0, Color(1.0, 0.84, 0.20, 0.22))
	else:
		var d := (sp - vs * 0.5)
		if d.length() < 1.0:
			d = Vector2(0.0, -1.0)
		var dirv := d.normalized()
		# 沿方向射线与屏幕内框求交，把箭头贴在边缘上
		var kx := (inner.size.x * 0.5) / maxf(absf(dirv.x), 0.0001)
		var ky := (inner.size.y * 0.5) / maxf(absf(dirv.y), 0.0001)
		var ep := vs * 0.5 + dirv * minf(kx, ky)
		draw_colored_polygon(PackedVector2Array([
			ep + dirv * 24.0, ep + dirv.rotated(2.5) * 17.0, ep + dirv.rotated(-2.5) * 17.0
		]), Color(1.0, 0.84, 0.20, 0.92))

	var d0: float = main.player.position.distance_to(t)
	var w := 350.0
	var r := Rect2(vs.x * 0.5 - w * 0.5, 14.0, w, 58.0)
	_panel(r)
	_text(Vector2(r.position.x + 18.0, r.position.y + 26.0), "送单目标   %d m" % int(d0 * 0.09), 19, Color(1.0, 0.92, 0.55))
	_text(Vector2(r.position.x + 18.0, r.position.y + 48.0), "剩余 %ds   赏金 ¥%d" % [int(max(0.0, main.mission.time_left)), main.mission.reward], 16, Color(0.82, 0.88, 0.96))


func _hint(vs: Vector2) -> void:
	var s := ""
	var player := GameState.player
	if player == null:
		return

	if GameState.indoor:
		var cur := GameState.interior
		if cur != null:
			if String(cur.get("shop")) != "" and main != null and main.get("interiors") != null:
				if (main.get("interiors") as Node).call("at_counter"):
					s = "按 5 ~ 9 结账购买 · 绿色出口离开"
			var near_loot := false
			for l in cur.loots:
				var ld: Dictionary = l
				if bool(ld["taken"]):
					continue
				var lp: Vector2 = ld["p"]
				if lp.distance_to(player.position) < 46.0:
					near_loot = true
					break
			if near_loot:
				s = "F 搜刮"
			elif player.position.distance_to(cur.exit_pos) < 62.0:
				s = "F 离开 %s" % cur.title
			else:
				s = "搜刮黄色标记 · 走到绿色出口离开"
	elif player.get("riding") == null:
		var near_car := false
		for v in GameState.vehicles:
			if not is_instance_valid(v):
				continue
			var o := v as Node2D
			if o.get("driver") != null or bool(o.get("wrecked")):
				continue
			if o.position.distance_to(player.position) < 100.0:
				near_car = true
				break
		var door := _nearest_door()
		if not door.is_empty():
			var dp: Vector2 = door["door"]
			_marker(dp, String(door["title"]))
			if dp.distance_to(player.position) < 74.0:
				s = "F 进入 %s" % String(door["title"])
			elif near_car:
				s = "F 上车"
		elif near_car:
			s = "F 上车"
		else:
			s = "WASD 移动 · Shift 疾跑 · 左键开火 · G 接单 · ESC 帮助"
	else:
		s = "W/S 油门·刹车倒车   A/D 转向   空格 手刹   F 下车"

	if s == "":
		return
	var w := float(_f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 17).x)
	_text(Vector2(vs.x * 0.5 - w * 0.5, vs.y - 40.0), s, 17, Color(0.80, 0.86, 0.95))


## 商店收银台：站在柜台旁时列出商品，按 5~9 购买
func _shop(vs: Vector2) -> void:
	var gs := GameState
	if not gs.indoor or gs.interior == null or main == null:
		return
	var inter := gs.interior
	if String(inter.get("shop")) == "":
		return
	var im := main.get("interiors") as Node
	if im == null or not bool(im.call("at_counter")):
		return
	var g: Array = inter.call("goods")
	if g.size() == 0:
		return

	var row_h := 44.0
	var pw := 470.0
	var ph := 62.0 + float(g.size()) * row_h
	var px := vs.x - pw - 24.0
	var py := vs.y * 0.5 - ph * 0.5

	_panel(Rect2(px, py, pw, ph))
	_text(Vector2(px + 18.0, py + 36.0), String(inter.get("title")) + " · 收银台", 21, Color(0.62, 0.92, 1.0))

	for i in g.size():
		var it: Dictionary = g[i]
		var y := py + 54.0 + float(i) * row_h
		var afford := gs.money >= int(it["price"])
		var nc := Color(0.92, 0.94, 1.0) if afford else Color(0.60, 0.52, 0.52)
		var pc := Color(0.60, 0.96, 0.62) if afford else Color(0.92, 0.46, 0.44)

		_text(Vector2(px + 18.0, y + 18.0), "[%d]" % (i + 5), 17, Color(1.0, 0.86, 0.34))
		_text(Vector2(px + 60.0, y + 18.0), String(it["n"]), 18, nc)
		var ps := "¥%d" % int(it["price"])
		var psw := float(_f.get_string_size(ps, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x)
		_text(Vector2(px + pw - 20.0 - psw, y + 18.0), ps, 18, pc)
		_text(Vector2(px + 60.0, y + 36.0), String(it["sub"]), 13, Color(0.64, 0.68, 0.76))


func _nearest_door() -> Dictionary:
	if main == null or GameState.player == null:
		return {}
	var pp: Vector2 = GameState.player.position
	var list: Array = main.world.get_interiors(Rect2(pp - Vector2(240.0, 240.0), Vector2(480.0, 480.0)))
	var best := {}
	var bd := 220.0
	for it in list:
		var d: Dictionary = it
		var dp: Vector2 = d["door"]
		var dist := dp.distance_to(pp)
		if dist < bd:
			bd = dist
			best = d
	return best


## 在可进入的门口上方画一个提示标记
func _marker(wp: Vector2, title: String) -> void:
	var cam: Camera2D = main.cam
	var vs := get_viewport().get_visible_rect().size
	var sp := (wp - cam.get_screen_center_position()) * cam.zoom.x + vs * 0.5
	if not Rect2(Vector2.ZERO, vs).grow(-30.0).has_point(sp):
		return
	var p := sp + Vector2(0.0, -34.0)
	var w := float(_f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x)
	draw_rect(Rect2(p.x - w * 0.5 - 8.0, p.y - 16.0, w + 16.0, 21.0), Color(0.04, 0.05, 0.08, 0.72))
	draw_rect(Rect2(p.x - w * 0.5 - 8.0, p.y - 16.0, w + 16.0, 21.0), Color(0.96, 0.80, 0.24, 0.85), false, 1.5)
	_text(Vector2(p.x - w * 0.5, p.y), title, 15, Color(1.0, 0.90, 0.45))
	draw_colored_polygon(PackedVector2Array([
		sp + Vector2(0.0, -6.0), sp + Vector2(-7.0, -17.0), sp + Vector2(7.0, -17.0)
	]), Color(0.96, 0.80, 0.24, 0.90))
