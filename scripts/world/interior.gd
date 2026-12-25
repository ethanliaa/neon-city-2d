class_name Interior
extends Node2D

## 程序化生成的室内场景。
##
## 用固定种子做 BSP 分割出房间 → 隔墙开洞 → 摆放家具 → 生成碰撞与可搜刮点。
## 同一个建筑每次进入布局完全一致（种子来自建筑的哈希）。
##
## 「室内单调」的解法：室内布局要**跟外面那栋楼对得上**——
## 民宅是卧室/厨房/浴室，写字楼是工位/会议室/茶水间，仓库是货架/木箱/叉车。
## 再叠上三种地板材质、墙面挂饰、住户、浮尘、灯光闪烁，就不会每个房子都长一个样。

const W := 960.0
const H := 680.0
const WALL := 22.0
const DOOR_W := 84.0
const PART := 10.0          # 隔墙厚度

var solids: Array[Rect2] = []
var loots: Array = []        # {p, taken, kind}
var rooms: Array = []        # {r, kind, floor}
var furns: Array = []        # {r, kind, c, c2}
var walls: Array = []        # {a, b, t}  内部隔墙 + 门洞参数
var lamps: Array = []        # 吊灯位置
var decor: Array = []        # 墙面挂饰 {p, kind, sz, horiz}
var occs: Array = []         # 住户 {p, c, hair, ph}
var dust: Array = []         # 浮尘
var rugs: Array = []         # 地毯（不碰撞）
var shop := ""               # 非空则为商铺，值为 City.SHOPS 的 code
var bkind := "house"         # 外部建筑类型：house / office / tower / warehouse / shop
var counter := Rect2()       # 收银台，站到旁边才能买东西
var clerk := Vector2.ZERO    # 店员站位
var entry := Vector2.ZERO
var exit_pos := Vector2.ZERO
var title := "公寓"
var home := Vector2.ZERO     # 退出后回到室外的世界坐标
var _t := 0.0
var _fade := 0.0             # 进门淡入
var _f: Font = null


func setup(sd: int, tt: String, shop_code: String = "", bk: String = "") -> void:
	title = tt
	shop = shop_code
	bkind = bk if bk != "" else ("shop" if shop != "" else "house")
	var rng := RandomNumberGenerator.new()
	rng.seed = sd
	_generate(rng)
	queue_redraw()


## 进门时的淡入（InteriorManager.enter 会调）
func greet() -> void:
	_fade = 1.0


# ------------------------------------------------------------------ 主题

static func _theme(k: String) -> Dictionary:
	match k:
		"tower":
			return {
				"wc": Color(0.34, 0.37, 0.42),
				"floors": [Color(0.42, 0.40, 0.37), Color(0.34, 0.36, 0.40),
					Color(0.46, 0.44, 0.40), Color(0.30, 0.33, 0.38)],
				"acc": Color(0.60, 0.68, 0.78),
			}
		"office":
			return {
				"wc": Color(0.38, 0.40, 0.44),
				"floors": [Color(0.36, 0.38, 0.42), Color(0.44, 0.43, 0.39),
					Color(0.32, 0.35, 0.40), Color(0.48, 0.47, 0.44)],
				"acc": Color(0.42, 0.58, 0.72),
			}
		"warehouse":
			return {
				"wc": Color(0.34, 0.33, 0.30),
				"floors": [Color(0.30, 0.30, 0.29), Color(0.34, 0.33, 0.30),
					Color(0.27, 0.27, 0.26), Color(0.36, 0.34, 0.31)],
				"acc": Color(0.78, 0.62, 0.20),
			}
		"shop":
			# 店里要亮堂，用浅色水磨石/地砖，跟住宅暖木地板一眼区分开
			return {
				"wc": Color(0.46, 0.45, 0.42),
				"floors": [Color(0.52, 0.51, 0.48), Color(0.46, 0.48, 0.50),
					Color(0.56, 0.53, 0.48), Color(0.44, 0.47, 0.49)],
				"acc": Color(0.62, 0.64, 0.66),
			}
		_:
			return {
				"wc": Color(0.44, 0.40, 0.35),
				"floors": [Color(0.40, 0.29, 0.20), Color(0.34, 0.30, 0.24),
					Color(0.44, 0.40, 0.34), Color(0.30, 0.31, 0.33), Color(0.46, 0.35, 0.26)],
				"acc": Color(0.62, 0.44, 0.28),
			}


static func shop_tint(code: String) -> Color:
	match code:
		"mart":
			return Color(0.26, 0.60, 0.54)
		"diner":
			return Color(0.74, 0.30, 0.20)
		"gun":
			return Color(0.38, 0.44, 0.30)
		"garage":
			return Color(0.26, 0.38, 0.54)
		"clinic":
			return Color(0.52, 0.68, 0.80)
		"boutique":
			return Color(0.64, 0.32, 0.52)
	return Color(0.50, 0.48, 0.46)


## 每种建筑可能出现的房间类型
static func _pool(k: String) -> Array:
	match k:
		"tower":
			return ["living", "bedroom", "kitchen", "bath", "study", "gym"]
		"office":
			return ["lobby", "open", "meeting", "pantry", "server"]
		"warehouse":
			return ["storage", "crates", "nook", "loading"]
		_:
			return ["living", "bedroom", "kitchen", "bath", "study", "kids"]


## 进门第一间应该是什么：民宅是客厅，写字楼是前台大堂，仓库是库区
static func _entry_room(k: String) -> String:
	match k:
		"office":
			return "lobby"
		"warehouse":
			return "storage"
		_:
			return "living"


## 房间地面材质
static func _floor_of(rk: String, rng: RandomNumberGenerator) -> String:
	match rk:
		"kitchen", "bath", "pantry":
			return "tile"
		"living", "study", "kids":
			return "carpet" if rng.randf() < 0.55 else "wood"
		"bedroom":
			return "carpet" if rng.randf() < 0.75 else "wood"
		"gym":
			return "mat"
		"lobby":
			return "tile"
		"meeting", "open", "server":
			return "carpet" if rng.randf() < 0.45 else "tile"
		_:
			return "concrete"


# ------------------------------------------------------------------ 商品

## 各商铺的货架商品。act 决定结算行为：heal 回血 / ammo 加弹 / weapon 解锁 / fix 修车
static func goods_list(code: String) -> Array:
	match code:
		"mart":
			return [
				{"n": "瓶装水", "sub": "恢复 35 生命", "price": 60, "act": "heal", "v": 35.0},
				{"n": "便当套餐", "sub": "恢复 75 生命", "price": 130, "act": "heal", "v": 75.0},
				{"n": "手枪子弹", "sub": "+24 发", "price": 90, "act": "ammo", "i": 1, "v": 24},
				{"n": "街头周刊", "sub": "没什么用，据说值钱", "price": 40, "act": "trash"},
			]
		"diner":
			return [
				{"n": "汉堡", "sub": "恢复 45 生命", "price": 80, "act": "heal", "v": 45.0},
				{"n": "双层芝士堡", "sub": "恢复 100 生命", "price": 180, "act": "heal", "v": 100.0},
				{"n": "咖啡", "sub": "恢复 25 生命", "price": 45, "act": "heal", "v": 25.0},
				{"n": "霰弹", "sub": "+8 发（柜台后面卖的）", "price": 140, "act": "ammo", "i": 2, "v": 8},
			]
		"gun":
			return [
				{"n": "手枪子弹", "sub": "+36 发", "price": 130, "act": "ammo", "i": 1, "v": 36},
				{"n": "霰弹", "sub": "+16 发", "price": 220, "act": "ammo", "i": 2, "v": 16},
				{"n": "冲锋枪弹匣", "sub": "+60 发", "price": 300, "act": "ammo", "i": 3, "v": 60},
				{"n": "霰弹枪", "sub": "解锁武器", "price": 900, "act": "weapon", "i": 2},
				{"n": "冲锋枪", "sub": "解锁武器", "price": 1800, "act": "weapon", "i": 3},
			]
		"garage":
			return [
				{"n": "整车维修", "sub": "把你上次开过的车修好", "price": 300, "act": "fix"},
				{"n": "工具套装", "sub": "现金返还 ¥150", "price": 120, "act": "trash2"},
				{"n": "手枪子弹", "sub": "+18 发", "price": 90, "act": "ammo", "i": 1, "v": 18},
			]
		"clinic":
			return [
				{"n": "急救处理", "sub": "恢复 55 生命", "price": 160, "act": "heal", "v": 55.0},
				{"n": "全面治疗", "sub": "恢复 100 生命", "price": 320, "act": "heal", "v": 100.0},
				{"n": "止痛剂", "sub": "恢复 20 生命", "price": 60, "act": "heal", "v": 20.0},
			]
		"boutique":
			return [
				{"n": "街头夹克", "sub": "恢复 30 生命", "price": 240, "act": "heal", "v": 30.0},
				{"n": "限量球鞋", "sub": "现金返还 ¥320", "price": 260, "act": "trash2"},
				{"n": "手枪子弹", "sub": "+12 发", "price": 90, "act": "ammo", "i": 1, "v": 12},
			]
	return []


func goods() -> Array:
	return goods_list(shop)


# ------------------------------------------------------------------ 生成

func _generate(rng: RandomNumberGenerator) -> void:
	if shop != "":
		_gen_shop(rng)
	else:
		_gen_home(rng)

	# 出口：下墙正中
	var dx := W * 0.5
	exit_pos = Vector2(dx, H - WALL - 30.0)
	entry = Vector2(dx, H - WALL - 74.0)

	# 外墙碰撞（下墙留门洞，门板本身挡住）
	solids.append(Rect2(0.0, 0.0, W, WALL))
	solids.append(Rect2(0.0, 0.0, WALL, H))
	solids.append(Rect2(W - WALL, 0.0, WALL, H))
	solids.append(Rect2(0.0, H - WALL, dx - DOOR_W * 0.5, WALL))
	solids.append(Rect2(dx + DOOR_W * 0.5, H - WALL, W - dx - DOOR_W * 0.5, WALL))
	solids.append(Rect2(dx - DOOR_W * 0.5, H - WALL - 8.0, DOOR_W, WALL + 8.0))

	# 隔墙碰撞（扣除门洞）
	for w in walls:
		var wd: Dictionary = w
		var a: Vector2 = wd["a"]
		var b: Vector2 = wd["b"]
		var t: float = float(wd["t"])
		var seg := b - a
		var dt := DOOR_W / seg.length()
		var t0 := clampf(t - dt * 0.5, 0.0, 1.0)
		var t1 := clampf(t + dt * 0.5, 0.0, 1.0)
		_solid_seg(a, a.lerp(b, t0))
		_solid_seg(a.lerp(b, t1), b)

	# 吊灯按房间中心，商铺另有排灯
	if shop == "":
		for rm in rooms:
			var r: Rect2 = rm["r"]
			lamps.append(r.get_center())

	# 浮尘：让静止画面有点呼吸感
	for _i in 18:
		dust.append(Vector2(rng.randf() * W, rng.randf() * H))


## 一段隔墙的碰撞盒，厚度与绘制一致
func _solid_seg(a: Vector2, b: Vector2) -> void:
	if absf(b.x - a.x) > absf(b.y - a.y):
		var x0 := minf(a.x, b.x)
		var w := absf(b.x - a.x)
		if w < 1.0:
			return
		solids.append(Rect2(x0, a.y - PART * 0.5, w, PART))
	else:
		var y0 := minf(a.y, b.y)
		var h := absf(b.y - a.y)
		if h < 1.0:
			return
		solids.append(Rect2(a.x - PART * 0.5, y0, PART, h))


func _gen_home(rng: RandomNumberGenerator) -> void:
	var inner := Rect2(WALL, WALL, W - WALL * 2.0, H - WALL * 2.0)
	# 仓库是大开间，隔墙少一点；写字楼房间多
	var depth := 2
	var minside := 215.0
	match bkind:
		"office":
			depth = 3
			minside = 175.0
		"warehouse":
			depth = 2
			minside = 250.0
		"tower":
			depth = 2
			minside = 205.0
	_bsplit(inner, depth, minside, rng, rooms)

	_collect_walls(rng)

	var pool := _pool(bkind)
	for i in rooms.size():
		var rm: Rect2 = rooms[i]["r"]
		var kind := _entry_room(bkind) if i == 0 else String(pool[rng.randi_range(0, pool.size() - 1)])
		rooms[i]["kind"] = kind
		rooms[i]["floor"] = _floor_of(kind, rng)
		_furnish(rm, kind, rng)
		_decorate(rm, kind, rng)

	# 住户：住宅里 1~2 个，写字楼 2~4 个，仓库偶尔一个
	var n := 1
	match bkind:
		"office":
			n = 2 + rng.randi_range(0, 2)
		"warehouse":
			n = rng.randi_range(0, 1)
		_:
			n = 1 + rng.randi_range(0, 1)
	_people(n, rng)


## 商铺：一个大开间，上半区是成排货架，下半区是收银台和店员，没有隔墙
func _gen_shop(rng: RandomNumberGenerator) -> void:
	var pad := WALL + 16.0
	var inner := Rect2(pad, pad, W - pad * 2.0, H - pad * 2.0)
	var tint := shop_tint(shop)

	# 收银台靠下，留出进门的通道
	var cw := minf(360.0, inner.size.x * 0.66)
	counter = Rect2(W * 0.5 - cw * 0.5, H - WALL - 168.0, cw, 32.0)
	clerk = Vector2(counter.get_center().x, counter.position.y - 24.0)

	var top := inner.position.y + 12.0
	var avail := counter.position.y - 78.0 - top
	var rows := int(clampf(avail / 92.0, 2.0, 4.0))
	var gap := avail / float(rows)
	for r in rows:
		var y := top + float(r) * gap
		var seg_w := inner.size.x * 0.5 - 30.0
		for seg in 2:
			var x0 := inner.position.x + float(seg) * (inner.size.x * 0.5 + 10.0)
			_put(Rect2(x0, y, seg_w, 24.0), "shelf", rng)

	# 冰柜 / 堆头 / 购物篮，让每种店的摆设不一样
	match shop:
		"mart", "diner":
			_put(Rect2(inner.position.x, inner.end.y - 150.0, 74.0, 40.0), "cooler", rng)
			_put(Rect2(inner.end.x - 74.0, inner.end.y - 150.0, 74.0, 40.0), "cooler", rng)
		"garage":
			_put(Rect2(inner.position.x, inner.end.y - 152.0, 86.0, 44.0), "crate", rng)
			_put(Rect2(inner.end.x - 130.0, inner.end.y - 150.0, 60.0, 60.0), "barrel", rng)
		"clinic":
			_put(Rect2(inner.position.x + 20.0, inner.end.y - 150.0, 96.0, 40.0), "bed", rng)
		"boutique":
			_put(Rect2(inner.position.x + 10.0, inner.end.y - 146.0, 70.0, 40.0), "rack", rng)
			_put(Rect2(inner.end.x - 80.0, inner.end.y - 146.0, 70.0, 40.0), "rack", rng)
		_:
			_put(Rect2(inner.end.x - 90.0, inner.end.y - 150.0, 80.0, 44.0), "crate", rng)

	for i in 2 + rng.randi_range(0, 2):
		var bx := inner.position.x + rng.randf() * maxf(1.0, inner.size.x - 40.0)
		_put(Rect2(bx, counter.end.y + 16.0, 30.0, 24.0), "basket", rng)

	# 门口的地垫
	rugs.append(Rect2(W * 0.5 - 62.0, H - WALL - 44.0, 124.0, 30.0))

	furns.append({"r": counter, "kind": "counter", "c": Color(0.44, 0.33, 0.22), "c2": Color(0.30, 0.22, 0.15)})
	solids.append(counter)

	rooms.append({"r": Rect2(WALL, WALL, W - WALL * 2.0, H - WALL * 2.0),
		"kind": "shop", "floor": "tile"})
	# 商店要大通铺的顶灯，不能只有一个房间中心光源
	for i in 4:
		lamps.append(Vector2(W * (0.22 + 0.19 * float(i)), H * 0.30))
	lamps.append(Vector2(W * 0.5, H * 0.55))

	# 墙上的海报 / 价目牌
	for i in 3:
		decor.append({
			"p": Vector2(W * (0.24 + 0.26 * float(i)), WALL + 8.0),
			"kind": "poster", "sz": Vector2(64.0, 26.0), "horiz": true, "tint": tint,
		})
	decor.append({"p": Vector2(WALL + 10.0, H * 0.42), "kind": "clock",
		"sz": Vector2(20.0, 20.0), "horiz": false, "tint": tint})
	decor.append({"p": Vector2(W - WALL - 10.0, H * 0.34), "kind": "ac",
		"sz": Vector2(46.0, 20.0), "horiz": false, "tint": tint})

	_loot(Rect2(inner.position.x, counter.end.y + 12.0, inner.size.x, H - WALL - counter.end.y - 30.0), rng, 1)


static func _bsplit(r: Rect2, depth: int, minside: float, rng: RandomNumberGenerator, out: Array) -> void:
	var can_x := r.size.x >= minside * 2.0
	var can_y := r.size.y >= minside * 2.0
	if depth <= 0 or (not can_x and not can_y):
		out.append({"r": r, "kind": "living", "floor": "wood"})
		return
	var horiz := can_x and (not can_y or rng.randf() < 0.5)
	var t := rng.randf_range(0.40, 0.60)
	if horiz:
		var cx := r.size.x * t
		_bsplit(Rect2(r.position, Vector2(cx, r.size.y)), depth - 1, minside, rng, out)
		_bsplit(Rect2(r.position + Vector2(cx, 0.0), Vector2(r.size.x - cx, r.size.y)), depth - 1, minside, rng, out)
	else:
		var cy := r.size.y * t
		_bsplit(Rect2(r.position, Vector2(r.size.x, cy)), depth - 1, minside, rng, out)
		_bsplit(Rect2(r.position + Vector2(0.0, cy), Vector2(r.size.x, r.size.y - cy)), depth - 1, minside, rng, out)


## 收集房间边界作为隔墙，共享边只保留一条，并在中间随机位置开一个门洞
func _collect_walls(rng: RandomNumberGenerator) -> void:
	var seen := {}
	for rm in rooms:
		var r: Rect2 = rm["r"]
		var edges := [
			[Vector2(r.position.x, r.position.y), Vector2(r.end.x, r.position.y)],
			[Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.end.y)],
			[Vector2(r.position.x, r.position.y), Vector2(r.position.x, r.end.y)],
			[Vector2(r.end.x, r.position.y), Vector2(r.end.x, r.end.y)],
		]
		for e in edges:
			var a: Vector2 = e[0]
			var b: Vector2 = e[1]
			var outer := (absf(a.x - WALL) < 1.0 and absf(b.x - WALL) < 1.0) \
				or (absf(a.x - (W - WALL)) < 1.0 and absf(b.x - (W - WALL)) < 1.0) \
				or (absf(a.y - WALL) < 1.0 and absf(b.y - WALL) < 1.0) \
				or (absf(a.y - (H - WALL)) < 1.0 and absf(b.y - (H - WALL)) < 1.0)
			if outer:
				continue
			var key := "%d_%d_%d_%d" % [int(a.x), int(a.y), int(b.x), int(b.y)]
			if seen.has(key):
				continue
			seen[key] = true
			walls.append({"a": a, "b": b, "t": rng.randf_range(0.32, 0.68)})


# ------------------------------------------------------------------ 家具

func _furnish(rm: Rect2, kind: String, rng: RandomNumberGenerator) -> void:
	var inner := rm.grow(-16.0)
	match kind:
		"living":
			_put(_pick(inner, Vector2(120.0, 58.0), rng), "sofa", rng)
			_put(_pick(inner, Vector2(74.0, 46.0), rng), "coffee", rng)
			_put(_pick(inner, Vector2(96.0, 28.0), rng), "tv", rng)
			_put(_pick(inner, Vector2(40.0, 40.0), rng), "plant", rng)
			_put(_pick(inner, Vector2(30.0, 30.0), rng), "lamp", rng)
			_put(_pick(inner, Vector2(26.0, 26.0), rng), "bin", rng)
			rugs.append(Rect2(inner.get_center() - Vector2(85.0, 58.0), Vector2(170.0, 116.0)))
			_loot(inner, rng, 2)
		"bedroom":
			_put(_pick(inner, Vector2(96.0, 132.0), rng), "bed", rng)
			_put(_pick(inner, Vector2(42.0, 40.0), rng), "nightstand", rng)
			_put(_pick(inner, Vector2(74.0, 42.0), rng), "wardrobe", rng)
			_put(_pick(inner, Vector2(46.0, 40.0), rng), "cab", rng)
			_put(_pick(inner, Vector2(34.0, 34.0), rng), "plant", rng)
			_loot(inner, rng, 2)
		"kids":
			_put(_pick(inner, Vector2(84.0, 118.0), rng), "bed", rng)
			_put(_pick(inner, Vector2(60.0, 40.0), rng), "bookshelf", rng)
			_put(_pick(inner, Vector2(46.0, 46.0), rng), "box", rng)
			_put(_pick(inner, Vector2(56.0, 56.0), rng), "table", rng)
			_loot(inner, rng, 2)
		"kitchen":
			_put(_pick(inner, Vector2(126.0, 46.0), rng), "counter", rng)
			_put(_pick(inner, Vector2(48.0, 48.0), rng), "fridge", rng)
			_put(_pick(inner, Vector2(64.0, 46.0), rng), "stove", rng)
			_put(_pick(inner, Vector2(110.0, 66.0), rng), "table", rng)
			_put(_pick(inner, Vector2(30.0, 30.0), rng), "bin", rng)
			_loot(inner, rng, 1)
		"bath":
			_put(_pick(inner, Vector2(38.0, 52.0), rng), "toilet", rng)
			_put(_pick(inner, Vector2(56.0, 40.0), rng), "sink", rng)
			_put(_pick(inner, Vector2(112.0, 54.0), rng), "bathtub", rng)
			_loot(inner, rng, 1)
		"study":
			_put(_pick(inner, Vector2(106.0, 54.0), rng), "desk", rng)
			_put(_pick(inner, Vector2(38.0, 38.0), rng), "chair", rng)
			_put(_pick(inner, Vector2(66.0, 38.0), rng), "cab", rng)
			_put(_pick(inner, Vector2(52.0, 36.0), rng), "bookshelf", rng)
			_loot(inner, rng, 2)
		"gym":
			_put(_pick(inner, Vector2(112.0, 52.0), rng), "treadmill", rng)
			_put(_pick(inner, Vector2(52.0, 44.0), rng), "box", rng)
			_put(_pick(inner, Vector2(40.0, 40.0), rng), "plant", rng)
			_loot(inner, rng, 1)
		"lobby":
			_put(_pick(inner, Vector2(112.0, 52.0), rng), "sofa", rng)
			_put(_pick(inner, Vector2(52.0, 44.0), rng), "counter", rng)
			_put(_pick(inner, Vector2(40.0, 40.0), rng), "plant", rng)
			_put(_pick(inner, Vector2(30.0, 30.0), rng), "bin", rng)
			_loot(inner, rng, 1)
		"open":
			for _i in 2 + rng.randi_range(0, 1):
				_put(_pick(inner, Vector2(92.0, 66.0), rng), "cubicle", rng)
			_put(_pick(inner, Vector2(46.0, 44.0), rng), "printer", rng)
			_put(_pick(inner, Vector2(36.0, 36.0), rng), "plant", rng)
			_loot(inner, rng, 2)
		"meeting":
			_put(_pick(inner, Vector2(150.0, 84.0), rng), "meeting", rng)
			_put(_pick(inner, Vector2(88.0, 26.0), rng), "tv", rng)
			_put(_pick(inner, Vector2(38.0, 38.0), rng), "chair", rng)
			_loot(inner, rng, 1)
		"pantry":
			_put(_pick(inner, Vector2(108.0, 44.0), rng), "counter", rng)
			_put(_pick(inner, Vector2(46.0, 46.0), rng), "fridge", rng)
			_put(_pick(inner, Vector2(58.0, 48.0), rng), "table", rng)
			_put(_pick(inner, Vector2(30.0, 30.0), rng), "bin", rng)
			_loot(inner, rng, 1)
		"server":
			for _i in 2 + rng.randi_range(0, 1):
				_put(_pick(inner, Vector2(46.0, 74.0), rng), "rack", rng)
			_put(_pick(inner, Vector2(44.0, 44.0), rng), "crate", rng)
			_loot(inner, rng, 2)
		"storage":
			for _i in 2 + rng.randi_range(0, 1):
				_put(_pick(inner, Vector2(132.0, 34.0), rng), "rack", rng)
			_put(_pick(inner, Vector2(52.0, 52.0), rng), "crate", rng)
			_put(_pick(inner, Vector2(46.0, 46.0), rng), "barrel", rng)
			_loot(inner, rng, 2)
		"crates":
			for _i in 2 + rng.randi_range(0, 2):
				_put(_pick(inner, Vector2(56.0, 52.0), rng), "crate", rng)
			_put(_pick(inner, Vector2(48.0, 40.0), rng), "pallet", rng)
			_put(_pick(inner, Vector2(60.0, 44.0), rng), "barrel", rng)
			_loot(inner, rng, 2)
		"nook":
			_put(_pick(inner, Vector2(104.0, 52.0), rng), "desk", rng)
			_put(_pick(inner, Vector2(38.0, 38.0), rng), "chair", rng)
			_put(_pick(inner, Vector2(52.0, 36.0), rng), "cab", rng)
			_loot(inner, rng, 1)
		"loading":
			_put(_pick(inner, Vector2(96.0, 52.0), rng), "forklift", rng)
			_put(_pick(inner, Vector2(58.0, 54.0), rng), "pallet", rng)
			_put(_pick(inner, Vector2(50.0, 50.0), rng), "crate", rng)
			_loot(inner, rng, 2)
		_:
			_put(_pick(inner, Vector2(110.0, 58.0), rng), "sofa", rng)
			_loot(inner, rng, 1)


## 墙面挂饰：画框 / 窗 / 挂钟 / 空调外机，纯装饰不参与碰撞
func _decorate(rm: Rect2, kind: String, rng: RandomNumberGenerator) -> void:
	var th := _theme(bkind)
	var kinds := ["painting", "window", "painting"]
	match kind:
		"kitchen", "pantry":
			kinds = ["clock", "window", "painting"]
		"bath":
			kinds = ["window", "clock"]
		"server", "storage", "crates", "loading":
			kinds = ["ac", "poster"]
		"open", "meeting", "lobby":
			kinds = ["poster", "clock", "painting"]
		"study":
			kinds = ["bookshelf", "painting", "window"]
		"gym":
			kinds = ["poster", "window"]
	var n := 1 + rng.randi_range(0, 2)
	for _i in n:
		var k: String = String(kinds[rng.randi_range(0, kinds.size() - 1)])
		var side := rng.randi_range(0, 3)          # 0上 1下 2左 3右
		var horiz := side < 2
		var sz := Vector2(58.0, 22.0)
		match k:
			"window":
				sz = Vector2(72.0, 20.0)
			"clock":
				sz = Vector2(20.0, 20.0)
			"ac":
				sz = Vector2(46.0, 22.0)
			"poster":
				sz = Vector2(52.0, 30.0)
			"bookshelf":
				sz = Vector2(64.0, 22.0)
		var p := Vector2.ZERO
		var m := 26.0
		match side:
			0:
				p = Vector2(rng.randf_range(rm.position.x + m, rm.end.x - m), rm.position.y + 9.0)
			1:
				p = Vector2(rng.randf_range(rm.position.x + m, rm.end.x - m), rm.end.y - 9.0)
			2:
				p = Vector2(rm.position.x + 9.0, rng.randf_range(rm.position.y + m, rm.end.y - m))
			_:
				p = Vector2(rm.end.x - 9.0, rng.randf_range(rm.position.y + m, rm.end.y - m))
		if horiz:
			p.x = clampf(p.x, rm.position.x + sz.x * 0.5 + 8.0, rm.end.x - sz.x * 0.5 - 8.0)
			sz = Vector2(sz.x, sz.y)
		else:
			p.y = clampf(p.y, rm.position.y + sz.x * 0.5 + 8.0, rm.end.y - sz.x * 0.5 - 8.0)
		decor.append({"p": p, "kind": k, "sz": sz, "horiz": horiz, "tint": th["acc"]})


## 住户：站着轻微起伏，只是氛围，不参与碰撞
func _people(n: int, rng: RandomNumberGenerator) -> void:
	var shirts := [Color(0.36, 0.46, 0.66), Color(0.62, 0.36, 0.34), Color(0.34, 0.52, 0.42),
		Color(0.58, 0.52, 0.34), Color(0.44, 0.38, 0.54), Color(0.30, 0.34, 0.42)]
	var hairs := [Color(0.22, 0.16, 0.12), Color(0.38, 0.26, 0.16), Color(0.14, 0.13, 0.14),
		Color(0.52, 0.40, 0.24)]
	for _i in n:
		var rm: Rect2 = rooms[rng.randi_range(0, rooms.size() - 1)]["r"]
		var p := Vector2.ZERO
		var ok := false
		for _try in 24:
			p = Vector2(rng.randf_range(rm.position.x + 34.0, rm.end.x - 34.0),
				rng.randf_range(rm.position.y + 34.0, rm.end.y - 34.0))
			ok = true
			for f in furns:
				if (Rect2(f["r"])).grow(20.0).has_point(p):
					ok = false
					break
			if ok:
				break
		if not ok:
			continue
		occs.append({
			"p": p,
			"c": shirts[rng.randi_range(0, shirts.size() - 1)],
			"hair": hairs[rng.randi_range(0, hairs.size() - 1)],
			"ph": rng.randf() * TAU,
		})


## 在房间内随机挑一个不与已有家具重叠的位置
func _pick(inner: Rect2, size: Vector2, rng: RandomNumberGenerator) -> Rect2:
	var best := Rect2(inner.get_center() - size * 0.5, size)
	for _try in 26:
		var p := Vector2(
			inner.position.x + rng.randf() * maxf(1.0, inner.size.x - size.x),
			inner.position.y + rng.randf() * maxf(1.0, inner.size.y - size.y))
		var r := Rect2(p, size)
		var ok := true
		for f in furns:
			var fr: Rect2 = f["r"]
			if r.intersects(fr.grow(14.0)):
				ok = false
				break
		if not ok:
			continue
		# 不要挡住房间之间的门洞
		for w in walls:
			var wd: Dictionary = w
			var a: Vector2 = wd["a"]
			var b: Vector2 = wd["b"]
			var dp: Vector2 = a.lerp(b, float(wd["t"]))
			if r.grow(26.0).has_point(dp):
				ok = false
				break
		if ok:
			return r
	return Rect2(best.position, size)


func _put(r: Rect2, kind: String, _rng: RandomNumberGenerator) -> void:
	var c := Color(0.52, 0.38, 0.26)
	var c2 := Color(0.36, 0.26, 0.18)
	match kind:
		"sofa":
			c = Color(0.34, 0.36, 0.46)
			c2 = Color(0.24, 0.26, 0.34)
		"bed":
			c = Color(0.62, 0.60, 0.66)
			c2 = Color(0.36, 0.30, 0.32)
		"fridge":
			c = Color(0.78, 0.79, 0.82)
			c2 = Color(0.52, 0.54, 0.58)
		"tv":
			c = Color(0.14, 0.14, 0.17)
			c2 = Color(0.30, 0.34, 0.42)
		"toilet", "sink", "bathtub", "shower", "cooler":
			c = Color(0.86, 0.88, 0.90)
			c2 = Color(0.62, 0.66, 0.70)
		"plant":
			c = Color(0.20, 0.40, 0.22)
			c2 = Color(0.42, 0.28, 0.18)
		"cab", "box", "pallet", "basket", "nightstand":
			c = Color(0.44, 0.32, 0.22)
			c2 = Color(0.30, 0.22, 0.15)
		"shelf", "bookshelf", "rack":
			c = Color(0.50, 0.38, 0.28)
			c2 = Color(0.33, 0.24, 0.17)
		"counter":
			c = Color(0.42, 0.31, 0.21)
			c2 = Color(0.27, 0.19, 0.13)
		"crate", "barrel":
			c = Color(0.56, 0.42, 0.24)
			c2 = Color(0.36, 0.27, 0.15)
		"cubicle", "meeting", "printer", "treadmill", "forklift":
			c = Color(0.38, 0.40, 0.44)
			c2 = Color(0.26, 0.28, 0.32)
		"rug", "lamp", "bin":
			c = Color(0.46, 0.36, 0.30)
			c2 = Color(0.30, 0.24, 0.20)
	furns.append({"r": r, "kind": kind, "c": c, "c2": c2})
	if kind != "rug":
		solids.append(r)


func _loot(inner: Rect2, rng: RandomNumberGenerator, n: int) -> void:
	for _i in n:
		var p := Vector2(
			inner.position.x + 20.0 + rng.randf() * maxf(1.0, inner.size.x - 40.0),
			inner.position.y + 20.0 + rng.randf() * maxf(1.0, inner.size.y - 40.0))
		var ok := true
		for f in furns:
			var fr: Rect2 = f["r"]
			if fr.grow(10.0).has_point(p):
				ok = false
				break
		if not ok:
			continue
		loots.append({"p": p, "taken": false, "kind": rng.randi_range(0, 4)})


# ------------------------------------------------------------------ 绘制

func _process(delta: float) -> void:
	_t += delta
	if _fade > 0.0:
		_fade = maxf(0.0, _fade - delta * 2.2)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0.0, 0.0, W, H), Color(0.10, 0.10, 0.12))

	# 房间地板：材质随房间用途走
	for i in rooms.size():
		_draw_floor(rooms[i], i)

	# 地毯
	for rg in rugs:
		var rr: Rect2 = rg
		draw_rect(rr, Color(0.34, 0.24, 0.26))
		draw_rect(rr.grow(-9.0), Color(0.42, 0.29, 0.30))
		draw_rect(rr.grow(-20.0), Color(0.34, 0.24, 0.26))

	# 隔墙
	for w in walls:
		var wd: Dictionary = w
		var a: Vector2 = wd["a"]
		var b: Vector2 = wd["b"]
		var t: float = float(wd["t"])
		var seg := b - a
		var dt := DOOR_W / seg.length()
		var t0 := clampf(t - dt * 0.5, 0.0, 1.0)
		var t1 := clampf(t + dt * 0.5, 0.0, 1.0)
		_wall_seg(a, a.lerp(b, t0))
		_wall_seg(a.lerp(b, t1), b)
		# 门洞：地面阴影 + 两侧门框柱，让开口一眼可辨
		var dp := a.lerp(b, t)
		var horiz := absf(seg.x) > absf(seg.y)
		if horiz:
			draw_rect(Rect2(dp.x - DOOR_W * 0.5, dp.y - PART * 0.5, DOOR_W, PART), Color(0.20, 0.16, 0.13))
			for sx in [-1.0, 1.0]:
				draw_rect(Rect2(dp.x + sx * DOOR_W * 0.5 - 3.0, dp.y - PART * 0.5 - 3.0, 6.0, PART + 6.0),
					Color(0.34, 0.25, 0.17))
		else:
			draw_rect(Rect2(dp.x - PART * 0.5, dp.y - DOOR_W * 0.5, PART, DOOR_W), Color(0.20, 0.16, 0.13))
			for sy in [-1.0, 1.0]:
				draw_rect(Rect2(dp.x - PART * 0.5 - 3.0, dp.y + sy * DOOR_W * 0.5 - 3.0, PART + 6.0, 6.0),
					Color(0.34, 0.25, 0.17))

	# 墙面挂饰
	for d in decor:
		_draw_decor(d)

	# 家具
	for f in furns:
		_draw_furn(f)

	# 住户
	for o in occs:
		_draw_occ(o)

	if shop != "":
		_draw_clerk()

	# 可搜刮点
	for l in loots:
		var ld: Dictionary = l
		var lp: Vector2 = ld["p"]
		if bool(ld["taken"]):
			continue
		var pulse := 0.55 + 0.45 * sin(_t * 3.4 + lp.x * 0.05)
		draw_circle(lp, 15.0, Color(1.0, 0.86, 0.24, 0.16 * pulse))
		draw_arc(lp, 15.0, 0.0, TAU, 20, Color(1.0, 0.88, 0.32, 0.75 * pulse), 2.0, true)
		draw_rect(Rect2(lp.x - 7.0, lp.y - 5.0, 14.0, 10.0), Color(0.95, 0.80, 0.26))
		draw_rect(Rect2(lp.x - 7.0, lp.y - 5.0, 14.0, 10.0), Color(0.35, 0.26, 0.06), false, 1.5)

	# 外墙
	draw_rect(Rect2(0.0, 0.0, W, WALL), Color(0.26, 0.24, 0.23))
	draw_rect(Rect2(0.0, 0.0, WALL, H), Color(0.26, 0.24, 0.23))
	draw_rect(Rect2(W - WALL, 0.0, WALL, H), Color(0.22, 0.20, 0.19))
	var dx := W * 0.5
	draw_rect(Rect2(0.0, H - WALL, dx - DOOR_W * 0.5, WALL), Color(0.22, 0.20, 0.19))
	draw_rect(Rect2(dx + DOOR_W * 0.5, H - WALL, W - dx - DOOR_W * 0.5, WALL), Color(0.22, 0.20, 0.19))
	draw_rect(Rect2(0.0, 0.0, W, WALL), Color(0.13, 0.12, 0.12), false, 3.0)
	draw_rect(Rect2(0.0, 0.0, W, H), Color(0.13, 0.12, 0.12), false, 3.0)

	# 出口门 + 地垫 + 标识
	draw_rect(Rect2(dx - 34.0, H - WALL - 14.0, 68.0, 12.0), Color(0.38, 0.36, 0.34))
	draw_rect(Rect2(dx - DOOR_W * 0.5, H - WALL - 8.0, DOOR_W, WALL + 8.0), Color(0.42, 0.28, 0.17))
	draw_rect(Rect2(dx - DOOR_W * 0.5, H - WALL - 8.0, DOOR_W, WALL + 8.0), Color(0.24, 0.15, 0.09), false, 2.0)
	draw_circle(Vector2(dx + 26.0, H - WALL + 2.0), 2.4, Color(0.95, 0.82, 0.32))
	var ep := exit_pos
	var pulse2 := 0.6 + 0.4 * sin(_t * 3.0)
	draw_circle(ep, 20.0, Color(0.35, 0.95, 0.55, 0.16 * pulse2))
	draw_arc(ep, 20.0, 0.0, TAU, 22, Color(0.40, 1.0, 0.60, 0.70 * pulse2), 2.0, true)
	draw_colored_polygon(PackedVector2Array([
		ep + Vector2(0.0, -13.0), ep + Vector2(-9.0, 2.0), ep + Vector2(9.0, 2.0)
	]), Color(0.45, 1.0, 0.62, 0.90))
	draw_rect(Rect2(ep.x - 7.0, ep.y + 4.0, 14.0, 9.0), Color(0.45, 1.0, 0.62, 0.90))

	# 灯光：吊灯 + 光晕（夜里更亮，偶尔抽一下）
	for i in lamps.size():
		var p: Vector2 = lamps[i]
		var flick := 1.0
		if fmod(_t * 0.7 + float(i) * 1.7, 6.0) < 0.14:
			flick = 0.55
		var glow := (0.05 + 0.11 * GameState.darkness) * flick
		# 双层柔光：内圈亮、外圈散，比一个平盘子更像灯打下来的光
		draw_circle(p, 88.0 + 26.0 * GameState.darkness, Color(1.0, 0.87, 0.62, glow * 0.45))
		draw_circle(p, 52.0 + 14.0 * GameState.darkness, Color(1.0, 0.90, 0.68, glow))
		draw_circle(p, 9.0, Color(0.30, 0.28, 0.26))
		draw_circle(p, 6.0, Color(1.0, 0.93, 0.74, flick))

	# 浮尘：斜着缓慢飘
	for i in dust.size():
		var d: Vector2 = dust[i]
		var px := d.x + sin(_t * 0.25 + float(i)) * 26.0
		var py := d.y + fmod(_t * 7.0 + float(i) * 31.0, H)
		draw_circle(Vector2(px, py), 1.6, Color(1.0, 0.96, 0.86, 0.10 + 0.05 * sin(_t + float(i))))

	# 室内整体压暗（白天弱、夜晚强）
	var dk := 0.10 + 0.30 * GameState.darkness
	draw_rect(Rect2(0.0, 0.0, W, H), Color(0.05, 0.06, 0.10, dk))

	# 房间名铭牌（左上角）
	_nameplate()

	if _fade > 0.0:
		draw_rect(Rect2(0.0, 0.0, W, H), Color(0.02, 0.02, 0.04, _fade))


func _nameplate() -> void:
	if _f == null:
		_f = ThemeDB.fallback_font
	var f := _f
	var txt := title
	var sz := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15)
	draw_rect(Rect2(WALL + 10.0, WALL + 10.0, sz.x + 22.0, 30.0), Color(0.10, 0.10, 0.12, 0.55))
	draw_rect(Rect2(WALL + 10.0, WALL + 10.0, sz.x + 22.0, 30.0), Color(0.55, 0.47, 0.30, 0.55), false, 1.5)
	draw_string(f, Vector2(WALL + 21.0, WALL + 31.0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15,
		Color(0.96, 0.88, 0.66))


## 三种（其实是四种）地面材质，画法各不相同
func _draw_floor(rd: Dictionary, idx: int) -> void:
	var r: Rect2 = rd["r"]
	var th := _theme(bkind)
	var fp: Array = th["floors"]
	var base: Color = fp[idx % fp.size()]
	var style := String(rd.get("floor", "wood"))
	draw_rect(r, base)

	match style:
		"tile":
			var step := 44.0
			var x := r.position.x
			while x < r.end.x:
				draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), base.darkened(0.30), 1.0)
				x += step
			var y := r.position.y
			while y < r.end.y:
				draw_line(Vector2(r.position.x, y), Vector2(r.end.x, y), base.darkened(0.30), 1.0)
				y += step
			# 瓷砖高光
			var x2 := r.position.x + step * 0.5
			while x2 < r.end.x:
				draw_line(Vector2(x2, r.position.y), Vector2(x2, r.end.y), base.lightened(0.10), 1.0)
				x2 += step
		"carpet":
			draw_rect(r.grow(-6.0), base.lightened(0.06))
			draw_rect(r.grow(-6.0), base.darkened(0.28), false, 2.0)
			# 绒面颗粒
			var i := 0
			while i < 26:
				var a := float(i) * 2.399
				var px := r.position.x + fmod(float(i) * 61.0, maxf(1.0, r.size.x - 12.0)) + 6.0
				var py := r.position.y + fmod(float(i) * 97.0, maxf(1.0, r.size.y - 12.0)) + 6.0
				draw_rect(Rect2(px, py, 3.0, 3.0), base.lightened(0.10 + 0.06 * sin(a)))
				i += 1
		"mat":
			draw_rect(r.grow(-4.0), base.darkened(0.16))
			var yy := r.position.y + 12.0
			while yy < r.end.y:
				draw_line(Vector2(r.position.x + 4.0, yy), Vector2(r.end.x - 4.0, yy), base.lightened(0.08), 2.0)
				yy += 26.0
		"concrete":
			# 水泥地：裂纹 + 伸缩缝
			var x3 := r.position.x
			while x3 < r.end.x:
				draw_line(Vector2(x3, r.position.y), Vector2(x3, r.end.y), base.darkened(0.22), 1.0)
				x3 += 96.0
			var y3 := r.position.y
			while y3 < r.end.y:
				draw_line(Vector2(r.position.x, y3), Vector2(r.end.x, y3), base.darkened(0.22), 1.0)
				y3 += 96.0
			for i in 7:
				var px := r.position.x + fmod(float(i) * 137.0, maxf(1.0, r.size.x))
				var py := r.position.y + fmod(float(i) * 219.0, maxf(1.0, r.size.y))
				draw_line(Vector2(px, py), Vector2(px + 26.0, py + 12.0), base.darkened(0.34), 1.0)
		_:
			# 木地板：长条板 + 板缝
			var step := 30.0
			var y4 := r.position.y
			while y4 < r.end.y:
				draw_line(Vector2(r.position.x, y4), Vector2(r.end.x, y4), base.darkened(0.26), 1.0)
				# 错缝拼接
				var ox := 0.0 if int(y4 / step) % 2 == 0 else step * 1.5
				var x4 := r.position.x + ox
				while x4 < r.end.x:
					draw_line(Vector2(x4, y4), Vector2(x4, minf(y4 + step, r.end.y)), base.darkened(0.22), 1.0)
					x4 += step * 3.0
				y4 += step

	# 上沿压一道深色：俯视下当作墙根阴影，房间立刻有立体感
	draw_rect(Rect2(r.position.x, r.position.y, r.size.x, 9.0), Color(0.0, 0.0, 0.0, 0.20))
	draw_rect(Rect2(r.position.x, r.position.y, r.size.x, 2.0), Color(0.0, 0.0, 0.0, 0.28))


func _draw_decor(d: Dictionary) -> void:
	var p: Vector2 = d["p"]
	var sz: Vector2 = d["sz"]
	var horiz := bool(d["horiz"])
	var k := String(d["kind"])
	var tint: Color = d.get("tint", Color(0.6, 0.5, 0.4))
	var r: Rect2
	if horiz:
		r = Rect2(p.x - sz.x * 0.5, p.y - sz.y * 0.5, sz.x, sz.y)
	else:
		r = Rect2(p.x - sz.y * 0.5, p.y - sz.x * 0.5, sz.y, sz.x)

	match k:
		"window":
			draw_rect(r, Color(0.20, 0.16, 0.13))
			var day := 1.0 - GameState.darkness
			var glass := Color(0.62, 0.78, 0.92).lerp(Color(0.22, 0.26, 0.42), 1.0 - day)
			draw_rect(r.grow(-3.0), glass)
			draw_rect(r.grow(-3.0), Color(0.12, 0.11, 0.12), false, 1.5)
			# 窗棂
			if horiz:
				draw_line(Vector2(r.get_center().x, r.position.y), Vector2(r.get_center().x, r.end.y),
					Color(0.16, 0.14, 0.13), 2.0)
			else:
				draw_line(Vector2(r.position.x, r.get_center().y), Vector2(r.end.x, r.get_center().y),
					Color(0.16, 0.14, 0.13), 2.0)
		"painting":
			draw_rect(r, Color(0.34, 0.26, 0.16))
			draw_rect(r.grow(-3.0), Color(0.86, 0.84, 0.78))
			var hue := fmod(p.x * 0.0031 + p.y * 0.0017, 1.0)
			draw_rect(r.grow(-6.0), Color.from_hsv(hue, 0.42, 0.78))
			draw_rect(r.grow(-6.0), Color.from_hsv(fmod(hue + 0.4, 1.0), 0.50, 0.45), false, 3.0)
		"poster":
			draw_rect(r, tint.darkened(0.30))
			draw_rect(r.grow(-3.0), tint)
			draw_rect(Rect2(r.position.x + 5.0, r.get_center().y - 2.0, r.size.x - 10.0, 4.0),
				Color(1.0, 1.0, 1.0, 0.55))
			draw_rect(Rect2(r.position.x + 5.0, r.get_center().y + 5.0, r.size.x * 0.55, 3.0),
				Color(1.0, 1.0, 1.0, 0.35))
		"clock":
			draw_circle(p, sz.x * 0.5 + 2.0, Color(0.22, 0.20, 0.18))
			draw_circle(p, sz.x * 0.5, Color(0.94, 0.93, 0.88))
			var hh := GameState.time_of_day * 0.5
			draw_line(p, p + Vector2.from_angle(hh - PI * 0.5) * sz.x * 0.32, Color(0.18, 0.18, 0.20), 2.0)
			draw_line(p, p + Vector2.from_angle(fmod(_t * 0.5, TAU) - PI * 0.5) * sz.x * 0.44,
				Color(0.72, 0.24, 0.20), 1.5)
		"ac":
			draw_rect(r, Color(0.62, 0.63, 0.66))
			draw_rect(r, Color(0.34, 0.35, 0.38), false, 1.5)
			for i in 4:
				var yy := r.position.y + 4.0 + float(i) * (r.size.y - 8.0) / 4.0
				draw_line(Vector2(r.position.x + 3.0, yy), Vector2(r.end.x - 3.0, yy), Color(0.40, 0.41, 0.44), 1.5)
			# 排气：一点点抖动
			var w := sin(_t * 6.0) * 1.5
			draw_rect(Rect2(r.get_center().x - 8.0 + w, r.end.y, 16.0, 5.0), Color(0.72, 0.74, 0.78, 0.35))
		"bookshelf":
			draw_rect(r, Color(0.44, 0.32, 0.22))
			draw_rect(r, Color(0.28, 0.20, 0.14), false, 1.5)
			var n := int(maxf(2.0, (r.size.x if horiz else r.size.y) / 22.0))
			for i in n:
				var t := (float(i) + 0.5) / float(n)
				var bx := r.position.x + t * r.size.x if horiz else r.position.x + r.size.x * 0.5
				var by := r.get_center().y if horiz else r.position.y + t * r.size.y
				var hue := fmod(float(i) * 0.31 + p.x * 0.004, 1.0)
				draw_rect(Rect2(bx - 6.0, by - 9.0, 12.0, 18.0), Color.from_hsv(hue, 0.45, 0.72))
		_:
			draw_rect(r, Color(0.40, 0.36, 0.30))


## 店员：站在收银台后面，轻微呼吸起伏
func _draw_clerk() -> void:
	var bob := sin(_t * 1.7) * 1.6
	draw_set_transform(clerk, 0.0, Vector2.ONE)
	draw_circle(Vector2(3.0, 6.0), 11.0, Color(0.0, 0.0, 0.0, 0.22))
	draw_rect(Rect2(-8.0, -9.0 + bob, 16.0, 19.0), Color(0.28, 0.40, 0.62))
	draw_rect(Rect2(-8.0, -2.0 + bob, 16.0, 4.0), Color(0.22, 0.32, 0.50))
	draw_circle(Vector2(0.0, -15.0 + bob), 7.0, Color(0.90, 0.74, 0.58))
	draw_rect(Rect2(-7.5, -20.0 + bob, 15.0, 4.5), Color(0.26, 0.18, 0.13))
	draw_circle(Vector2(-2.6, -15.5 + bob), 1.2, Color(0.20, 0.16, 0.14))
	draw_circle(Vector2(2.6, -15.5 + bob), 1.2, Color(0.20, 0.16, 0.14))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## 住户：站着轻微起伏
func _draw_occ(o: Dictionary) -> void:
	var p: Vector2 = o["p"]
	var bob := sin(_t * 1.35 + float(o["ph"])) * 1.6
	var sw := sin(_t * 0.7 + float(o["ph"]) * 1.3) * 0.12
	draw_set_transform(p, sw, Vector2.ONE)
	draw_circle(Vector2(2.0, 6.0), 10.0, Color(0.0, 0.0, 0.0, 0.22))
	var sh: Color = o["c"]
	draw_rect(Rect2(-10.0, -6.0 + bob, 4.0, 12.0), sh.darkened(0.18))
	draw_rect(Rect2(6.0, -6.0 + bob, 4.0, 12.0), sh.darkened(0.18))
	draw_rect(Rect2(-7.0, -8.0 + bob, 14.0, 17.0), sh)
	draw_circle(Vector2(0.0, -1.5 + bob), 6.6, Color(0.90, 0.74, 0.58))
	draw_circle(Vector2(0.0, -3.4 + bob), 5.4, o["hair"])
	draw_circle(Vector2(-2.2, -1.0 + bob), 1.0, Color(0.20, 0.16, 0.14))
	draw_circle(Vector2(2.2, -1.0 + bob), 1.0, Color(0.20, 0.16, 0.14))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _wall_seg(a: Vector2, b: Vector2) -> void:
	if b.distance_to(a) < 1.0:
		return
	var horiz := absf(b.x - a.x) > absf(b.y - a.y)
	var r: Rect2
	if horiz:
		r = Rect2(minf(a.x, b.x), a.y - PART * 0.5, absf(b.x - a.x), PART)
	else:
		r = Rect2(a.x - PART * 0.5, minf(a.y, b.y), PART, absf(b.y - a.y))
	draw_rect(r, Color(0.52, 0.49, 0.45))
	draw_rect(r, Color(0.33, 0.30, 0.28), false, 1.5)


func _draw_furn(f: Dictionary) -> void:
	var r: Rect2 = f["r"]
	var c: Color = f["c"]
	var c2: Color = f["c2"]
	var k: String = f["kind"]

	if k != "rug":
		draw_rect(Rect2(r.position + Vector2(4.0, 5.0), r.size), Color(0.0, 0.0, 0.0, 0.26))

	match k:
		"bed":
			draw_rect(r, c2)
			draw_rect(Rect2(r.position.x, r.position.y, r.size.x, 24.0), Color(0.46, 0.34, 0.24))
			draw_rect(Rect2(r.position.x + 4.0, r.position.y + 24.0, r.size.x - 8.0, r.size.y - 28.0), c)
			draw_rect(Rect2(r.position.x + 6.0, r.position.y + 6.0, r.size.x * 0.38, 14.0), Color(0.88, 0.88, 0.90))
		"sofa":
			draw_rect(r, c)
			draw_rect(Rect2(r.position.x + 6.0, r.position.y + 6.0, r.size.x - 12.0, r.size.y - 12.0), c2)
			draw_rect(Rect2(r.position.x, r.position.y, 14.0, r.size.y), c.lightened(0.10))
			draw_rect(Rect2(r.end.x - 14.0, r.position.y, 14.0, r.size.y), c.lightened(0.10))
		"coffee":
			draw_rect(r, c)
			draw_rect(r, c2, false, 2.0)
			draw_rect(Rect2(r.get_center().x - 14.0, r.get_center().y - 8.0, 28.0, 16.0), Color(0.30, 0.32, 0.38))
		"tv":
			draw_rect(r, Color(0.30, 0.24, 0.18))
			draw_rect(Rect2(r.position.x + 8.0, r.position.y + 4.0, r.size.x - 16.0, r.size.y - 8.0), c)
			# 屏幕在放东西：颜色缓慢变化
			var hue := fmod(_t * 0.07 + r.position.x * 0.002, 1.0)
			draw_rect(Rect2(r.position.x + 12.0, r.position.y + 7.0, r.size.x - 24.0, r.size.y - 14.0),
				Color.from_hsv(hue, 0.55, 0.42 + 0.18 * sin(_t * 5.0)))
		"table":
			draw_rect(r, c)
			draw_rect(r, c2, false, 2.0)
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					var cp := r.get_center() + Vector2(sx * (r.size.x * 0.5 + 17.0), sy * (r.size.y * 0.5 + 15.0))
					draw_rect(Rect2(cp.x - 13.0, cp.y - 13.0, 26.0, 26.0), Color(0.44, 0.31, 0.21))
		"counter":
			draw_rect(r, c)
			draw_rect(Rect2(r.position.x, r.position.y, r.size.x, 6.0), Color(0.62, 0.63, 0.65))
			var n := int(r.size.x / 34.0)
			for i in n:
				draw_rect(Rect2(r.position.x + 6.0 + float(i) * 34.0, r.position.y + 14.0, 26.0, r.size.y - 20.0), c2)
		"fridge":
			draw_rect(r, c)
			draw_rect(Rect2(r.position.x, r.position.y + r.size.y * 0.34, r.size.x, 3.0), c2)
			draw_rect(Rect2(r.end.x - 9.0, r.position.y + 8.0, 4.0, 14.0), c2)
			draw_rect(Rect2(r.end.x - 9.0, r.position.y + r.size.y * 0.44, 4.0, 14.0), c2)
		"stove":
			draw_rect(r, c)
			for i in 2:
				for j in 2:
					draw_circle(Vector2(r.position.x + r.size.x * (0.28 + 0.44 * float(i)),
						r.position.y + r.size.y * (0.30 + 0.44 * float(j))), 8.0, Color(0.18, 0.18, 0.20))
		"toilet":
			draw_rect(Rect2(r.position.x + 4.0, r.position.y, r.size.x - 8.0, r.size.y * 0.42), c)
			draw_rect(r, c)
			draw_rect(r, c2, false, 2.0)
		"sink":
			draw_rect(r, c)
			draw_rect(Rect2(r.position.x + 5.0, r.position.y + 5.0, r.size.x - 10.0, r.size.y - 10.0), Color(0.74, 0.78, 0.82))
			draw_circle(r.get_center(), 4.0, Color(0.40, 0.44, 0.48))
		"bathtub":
			draw_rect(r, c)
			draw_rect(Rect2(r.position.x + 4.0, r.position.y + 4.0, r.size.x - 8.0, r.size.y - 8.0), Color(0.66, 0.78, 0.84))
			draw_rect(Rect2(r.position.x + 4.0, r.position.y + 4.0, r.size.x - 8.0, r.size.y - 8.0), c2, false, 2.0)
			draw_circle(Vector2(r.position.x + 9.0, r.get_center().y), 3.0, Color(0.42, 0.48, 0.54))
		"desk":
			draw_rect(r, c)
			draw_rect(Rect2(r.position.x + 6.0, r.position.y + 6.0, r.size.x - 12.0, r.size.y - 12.0), c2)
			draw_rect(Rect2(r.get_center().x - 16.0, r.position.y + 10.0, 32.0, 20.0), Color(0.22, 0.26, 0.34))
		"chair":
			draw_rect(r, c)
			draw_rect(r, c2, false, 2.0)
		"shelf":
			draw_rect(r, c2)
			draw_rect(Rect2(r.position.x, r.position.y, r.size.x, 6.0), c.lightened(0.12))
			# 货架上摆一排彩色商品
			var n2 := int(r.size.x / 30.0)
			for i in n2:
				var x := r.position.x + 6.0 + float(i) * 30.0
				if x + 20.0 > r.end.x:
					break
				var hue := fmod(float(i) * 0.27 + r.position.x * 0.004, 1.0)
				draw_rect(Rect2(x, r.position.y - 12.0, 18.0, 14.0), Color.from_hsv(hue, 0.52, 0.92))
				draw_rect(Rect2(x, r.position.y - 12.0, 18.0, 14.0), Color(0.0, 0.0, 0.0, 0.22), false, 1.0)
		"rack":
			draw_rect(r, c2)
			draw_rect(r, Color(0.24, 0.18, 0.13), false, 2.0)
			# 立体货架：横梁 + 竖立柱
			for i in 3:
				var y := r.position.y + float(i) * (r.size.y / 3.0)
				draw_rect(Rect2(r.position.x, y, r.size.x, 4.0), c.lightened(0.16))
			for i in 2:
				var x := r.position.x + float(i) * (r.size.x - 6.0)
				draw_rect(Rect2(x, r.position.y, 5.0, r.size.y), c.darkened(0.20))
			var nb := int(r.size.x / 26.0)
			for i in nb:
				var hue := fmod(float(i) * 0.19 + r.position.y * 0.003, 1.0)
				draw_rect(Rect2(r.position.x + 8.0 + float(i) * 26.0, r.position.y + 6.0, 16.0, 12.0),
					Color.from_hsv(hue, 0.40, 0.70))
		"bookshelf":
			draw_rect(r, c)
			draw_rect(r, c2, false, 2.0)
			var rows := 3
			for i in rows:
				var y := r.position.y + 4.0 + float(i) * (r.size.y - 8.0) / float(rows)
				draw_rect(Rect2(r.position.x + 3.0, y, r.size.x - 6.0, 3.0), c.darkened(0.30))
				for j in 6:
					var x := r.position.x + 6.0 + float(j) * ((r.size.x - 12.0) / 6.0)
					var hue := fmod(float(i) * 0.21 + float(j) * 0.13 + r.position.x * 0.001, 1.0)
					draw_rect(Rect2(x, y - 11.0, (r.size.x - 12.0) / 6.0 - 2.0, 11.0),
						Color.from_hsv(hue, 0.48, 0.66))
		"nightstand":
			draw_rect(r, c)
			draw_rect(r, c2, false, 2.0)
			draw_rect(Rect2(r.get_center().x - 7.0, r.position.y + 3.0, 14.0, 6.0), Color(0.85, 0.75, 0.45))
			# 台灯
			draw_circle(r.get_center() + Vector2(0.0, -2.0), 7.0, Color(1.0, 0.92, 0.68, 0.28))
			draw_circle(r.get_center() + Vector2(0.0, -2.0), 3.4, Color(1.0, 0.94, 0.76))
		"lamp":
			draw_circle(r.get_center(), r.size.x * 0.42, Color(0.30, 0.26, 0.22))
			draw_circle(r.get_center(), r.size.x * 0.34, Color(0.88, 0.84, 0.74))
			draw_circle(r.get_center(), 16.0 + 6.0 * GameState.darkness, Color(1.0, 0.92, 0.72, 0.10))
		"bin":
			draw_circle(r.get_center(), r.size.x * 0.46, c2)
			draw_circle(r.get_center(), r.size.x * 0.38, c)
			draw_circle(r.get_center(), r.size.x * 0.22, Color(0.18, 0.18, 0.20))
		"box":
			draw_rect(r, c)
			draw_rect(r, c2, false, 2.0)
			draw_line(r.position, r.end, c2, 1.5)
			draw_line(Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), c2, 1.5)
		"crate":
			draw_rect(r, c)
			draw_rect(r, c2, false, 2.5)
			draw_line(r.position, r.end, c.lightened(0.16), 2.0)
			draw_line(Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), c.lightened(0.16), 2.0)
		"pallet":
			draw_rect(r, c.darkened(0.10))
			for i in 4:
				var x := r.position.x + 3.0 + float(i) * (r.size.x - 6.0) / 4.0
				draw_rect(Rect2(x, r.position.y, 5.0, r.size.y), c)
		"barrel":
			draw_circle(r.get_center(), r.size.x * 0.48, c2)
			draw_circle(r.get_center(), r.size.x * 0.42, c)
			draw_circle(r.get_center(), r.size.x * 0.42, c2, false, 3.0)
			draw_circle(r.get_center(), r.size.x * 0.16, c.lightened(0.18))
		"basket":
			# 购物篮：斜口方筐 + 提手
			draw_rect(r, c2)
			draw_rect(Rect2(r.position.x + 3.0, r.position.y + 5.0, r.size.x - 6.0, r.size.y - 9.0),
				c.lightened(0.08))
			for i in 3:
				var x := r.position.x + 6.0 + float(i) * (r.size.x - 12.0) / 3.0
				draw_line(Vector2(x, r.position.y + 7.0), Vector2(x, r.end.y - 5.0), c2, 1.5)
			draw_arc(Vector2(r.get_center().x, r.position.y + 5.0), r.size.x * 0.30, PI, TAU, 10,
				c.darkened(0.25), 2.0, true)
		"cooler":
			draw_rect(r, c)
			draw_rect(Rect2(r.position.x, r.position.y, r.size.x, 7.0), Color(0.55, 0.72, 0.82))
			draw_rect(Rect2(r.position.x + 4.0, r.position.y + 10.0, r.size.x - 8.0, r.size.y - 14.0),
				Color(0.68, 0.82, 0.90, 0.75))
			for i in 3:
				var hue := fmod(float(i) * 0.33 + r.position.x * 0.005, 1.0)
				draw_rect(Rect2(r.position.x + 7.0 + float(i) * 15.0, r.position.y + 14.0, 11.0, 14.0),
					Color.from_hsv(hue, 0.5, 0.85))
		"cubicle":
			draw_rect(r, c2)
			draw_rect(r, c, false, 3.0)
			draw_rect(Rect2(r.position.x + 6.0, r.position.y + 8.0, r.size.x - 12.0, 18.0), Color(0.50, 0.48, 0.44))
			draw_rect(Rect2(r.get_center().x - 15.0, r.get_center().y - 6.0, 30.0, 18.0), Color(0.22, 0.26, 0.34))
			draw_rect(Rect2(r.get_center().x - 11.0, r.get_center().y - 3.0, 22.0, 12.0),
				Color.from_hsv(fmod(_t * 0.05 + r.position.x * 0.003, 1.0), 0.35, 0.45))
		"meeting":
			draw_rect(r, c)
			draw_rect(r.grow(-10.0), c.lightened(0.14))
			draw_rect(r, c2, false, 2.0)
			for sx in [-1.0, 1.0]:
				for sy in [-1.0, 1.0]:
					var cp := r.get_center() + Vector2(sx * (r.size.x * 0.5 - 12.0), sy * (r.size.y * 0.5 - 10.0))
					draw_rect(Rect2(cp.x - 12.0, cp.y - 12.0, 24.0, 24.0), Color(0.34, 0.36, 0.42))
		"printer":
			draw_rect(r, c)
			draw_rect(Rect2(r.position.x + 6.0, r.position.y + 5.0, r.size.x - 12.0, 8.0), Color(0.90, 0.90, 0.88))
			draw_rect(Rect2(r.position.x + 4.0, r.position.y + r.size.y - 12.0, r.size.x - 8.0, 7.0), c2)
			draw_circle(Vector2(r.end.x - 8.0, r.position.y + 9.0), 2.2,
				Color(0.35, 0.85, 0.45, 0.40 + 0.60 * absf(sin(_t * 2.2))))
		"treadmill":
			draw_rect(r, c2)
			draw_rect(Rect2(r.position.x, r.position.y + 6.0, r.size.x, r.size.y - 12.0), Color(0.18, 0.18, 0.20))
			draw_rect(Rect2(r.position.x + 4.0, r.position.y + 2.0, 22.0, r.size.y - 4.0), c)
			# 跑带在动
			var off := fmod(_t * 60.0, 16.0)
			var x := r.position.x + 26.0 + off
			while x < r.end.x - 4.0:
				draw_line(Vector2(x, r.position.y + 8.0), Vector2(x, r.end.y - 8.0), Color(0.32, 0.34, 0.38), 2.0)
				x += 16.0
		"forklift":
			draw_rect(r, c)
			draw_rect(Rect2(r.position.x, r.position.y + r.size.y * 0.28, r.size.x * 0.42, r.size.y * 0.44), Color(0.78, 0.62, 0.16))
			draw_circle(Vector2(r.position.x + r.size.x * 0.62, r.get_center().y), 7.0, Color(0.16, 0.16, 0.18))
			draw_rect(Rect2(r.end.x - 12.0, r.position.y + 6.0, 8.0, r.size.y - 12.0), Color(0.62, 0.64, 0.68))
			draw_rect(Rect2(r.end.x - 12.0, r.position.y + 6.0, 8.0, r.size.y - 12.0), c2, false, 1.5)
		"rug":
			draw_rect(r, c)
			draw_rect(r.grow(-8.0), c.lightened(0.12))
			draw_rect(r.grow(-18.0), c)
		"wardrobe", "cab":
			draw_rect(r, c)
			draw_rect(r, c2, false, 2.0)
			draw_line(Vector2(r.get_center().x, r.position.y + 3.0), Vector2(r.get_center().x, r.end.y - 3.0), c2, 2.0)
			draw_circle(Vector2(r.get_center().x - 8.0, r.get_center().y), 2.4, Color(0.85, 0.75, 0.45))
			draw_circle(Vector2(r.get_center().x + 8.0, r.get_center().y), 2.4, Color(0.85, 0.75, 0.45))
		"plant":
			draw_circle(r.get_center(), r.size.x * 0.45, Color(0.34, 0.24, 0.16))
			draw_circle(r.get_center(), r.size.x * 0.36, c)
			draw_circle(r.get_center() - Vector2(3.0, 3.0), r.size.x * 0.24, Color(0.28, 0.52, 0.28))
		_:
			draw_rect(r, c)
			draw_rect(r, c2, false, 2.0)
