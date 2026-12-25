class_name City
extends RefCounted

## 城市几何与程序化布局生成。
## 世界按 PITCH 周期划分为「车行道带 + 街区」，一切由坐标哈希决定，因此无限且可复现。

const BLOCK := 420.0        # 街区尺寸
const ROAD := 110.0         # 车行道带总宽（含两侧人行道）
const PITCH := 530.0        # 一个街区 + 一条路的周期
const SIDEWALK := 18.0      # 人行道宽
const LANE := 18.0          # 车道中心线偏移
const CHUNK := 1060.0       # 区块边长（= 2 个周期）

const C_GROUND := Color(0.150, 0.155, 0.170)
const C_ASPHALT := Color(0.125, 0.130, 0.148)
const C_ASPHALT2 := Color(0.155, 0.160, 0.178)
const C_INTER := Color(0.145, 0.150, 0.168)
const C_SIDEWALK := Color(0.395, 0.403, 0.420)
const C_SIDEWALK_D := Color(0.330, 0.338, 0.355)
const C_GRASS := Color(0.150, 0.275, 0.170)
const C_GRASS2 := Color(0.175, 0.300, 0.180)
const C_WATER := Color(0.110, 0.265, 0.395)
const C_CONC := Color(0.195, 0.200, 0.215)
const C_YELLOW := Color(0.68, 0.60, 0.22)
const C_WHITE := Color(0.62, 0.63, 0.66)


# ---------------------------------------------------------------- 几何工具

static func band_index(v: float) -> int:
	return int(floor(v / PITCH))


static func band_local(v: float) -> float:
	return v - floor(v / PITCH) * PITCH


static func on_road_band(v: float) -> bool:
	return band_local(v) < ROAD


static func on_road(p: Vector2) -> bool:
	return on_road_band(p.x) or on_road_band(p.y)


static func at_intersection(p: Vector2) -> bool:
	return on_road_band(p.x) and on_road_band(p.y)


static func road_center(v: float) -> float:
	return floor(v / PITCH) * PITCH + ROAD * 0.5


static func inter_center(p: Vector2) -> Vector2:
	return Vector2(road_center(p.x), road_center(p.y))


## 把点吸附到 dir 方向对应的车道中心线
static func snap_lane(p: Vector2, dir: Vector2) -> Vector2:
	if absf(dir.x) > 0.5:
		p.y = road_center(p.y) + LANE * signf(dir.x)
	else:
		p.x = road_center(p.x) - LANE * signf(dir.y)
	return p


static func block_rect(bx: int, by: int) -> Rect2:
	return Rect2(float(bx) * PITCH + ROAD, float(by) * PITCH + ROAD, BLOCK, BLOCK)


static func block_at(p: Vector2) -> Vector2i:
	var bx := int(floor((p.x - ROAD) / PITCH))
	var by := int(floor((p.y - ROAD) / PITCH))
	return Vector2i(bx, by)


static func intersection_id(p: Vector2) -> int:
	return band_index(p.x) * 73856093 ^ band_index(p.y) * 19349663


# ---------------------------------------------------------------- 街区生成

static func gen_block(bx: int, by: int, sb: int) -> Dictionary:
	var rect := block_rect(bx, by)
	var h0 := WorldRng.f(bx, by, sb + 1)
	var ring := float(max(abs(bx), abs(by)))
	var type := "residential"

	if ring <= 2:
		type = "downtown" if h0 < 0.72 else "plaza"
	elif ring <= 6:
		if h0 < 0.12:
			type = "park"
		elif h0 < 0.26:
			type = "plaza"
		elif h0 < 0.62:
			type = "residential"
		else:
			type = "office"
	else:
		if h0 < 0.22:
			type = "park"
		elif h0 < 0.38:
			type = "industrial"
		elif h0 < 0.48:
			type = "plaza"
		else:
			type = "residential"

	var d := {
		"type": type,
		"rect": rect,
		"buildings": [],
		"trees": [],
		"tr": [],
		"water": [],
		"paths": [],
		"benches": [],
		"lamps": [],
		"parked": [],
		"stripes": [],
	}

	match type:
		"downtown":
			_gen_towers(d, bx, by, sb)
		"office":
			_gen_offices(d, bx, by, sb)
		"residential":
			_gen_houses(d, bx, by, sb)
		"industrial":
			_gen_industrial(d, bx, by, sb)
		"park":
			_gen_park(d, bx, by, sb)
		"plaza":
			_gen_plaza(d, bx, by, sb)

	_maybe_shops(d, bx, by, sb)
	_add_lamps(d)
	return d


static func _subdivide(rect: Rect2, depth: int, min_side: float, s: int, idx: int, out: Array) -> void:
	if depth <= 0:
		out.append(rect)
		return
	var can_x := rect.size.x >= min_side * 2.0
	var can_y := rect.size.y >= min_side * 2.0
	if not can_x and not can_y:
		out.append(rect)
		return
	var horiz: bool
	if can_x and can_y:
		horiz = WorldRng.f(idx, int(rect.position.x + rect.position.y), s) < 0.5
	else:
		horiz = can_x
	var t := 0.36 + 0.28 * WorldRng.f(idx + 31, int(rect.position.y - rect.position.x), s)
	if horiz:
		var cutx := rect.size.x * t
		_subdivide(Rect2(rect.position, Vector2(cutx, rect.size.y)), depth - 1, min_side, s, idx * 2 + 1, out)
		_subdivide(Rect2(rect.position + Vector2(cutx, 0.0), Vector2(rect.size.x - cutx, rect.size.y)), depth - 1, min_side, s, idx * 2 + 2, out)
	else:
		var cuty := rect.size.y * t
		_subdivide(Rect2(rect.position, Vector2(rect.size.x, cuty)), depth - 1, min_side, s, idx * 2 + 1, out)
		_subdivide(Rect2(rect.position + Vector2(0.0, cuty), Vector2(rect.size.x, rect.size.y - cuty)), depth - 1, min_side, s, idx * 2 + 2, out)


static func _palette(kind: String) -> Array:
	match kind:
		"tower":
			return [
				Color(0.215, 0.245, 0.315),   # 深色玻璃幕墙
				Color(0.330, 0.360, 0.415),   # 冷灰
				Color(0.470, 0.470, 0.450),   # 浅石材
				Color(0.255, 0.290, 0.345),   # 钢蓝
				Color(0.395, 0.360, 0.330),   # 暖褐
				Color(0.180, 0.205, 0.250),   # 深色
			]
		"office":
			return [
				Color(0.430, 0.360, 0.300),   # 砖红
				Color(0.360, 0.380, 0.380),   # 灰
				Color(0.500, 0.460, 0.390),   # 米黄
				Color(0.310, 0.345, 0.370),   # 冷灰
				Color(0.420, 0.400, 0.360),   # 砂
			]
		"house":
			return [
				Color(0.520, 0.440, 0.360),   # 米色
				Color(0.440, 0.460, 0.470),   # 白灰
				Color(0.560, 0.420, 0.350),   # 陶土
				Color(0.360, 0.430, 0.420),   # 青绿
				Color(0.600, 0.560, 0.480),   # 奶油
				Color(0.400, 0.380, 0.420),   # 灰紫
			]
		_:
			return [Color(0.300, 0.310, 0.300), Color(0.345, 0.330, 0.290), Color(0.265, 0.290, 0.315), Color(0.360, 0.350, 0.320)]
	return [Color(0.35, 0.35, 0.35)]


static func _mk_building(r: Rect2, kind: String, bx: int, by: int, i: int, sb: int) -> Dictionary:
	var pal := _palette(kind)
	var ci := WorldRng.ri(bx * 31 + i, by * 17 - i, sb + 77, 0, pal.size() - 1)
	var base: Color = pal[ci]
	var jit := 0.93 + 0.14 * WorldRng.f(bx + i * 3, by + i * 5, sb + 91)
	base = base * jit
	base.a = 1.0
	var roof: Color = base.lightened(0.16)
	if kind == "house":
		roof = Color(0.42, 0.24, 0.21).lerp(base, 0.22)
	elif kind == "warehouse":
		roof = base.lightened(0.09)
	roof.a = 1.0
	var h := 1
	match kind:
		"tower":
			h = 4
		"office":
			h = 2 + int(WorldRng.f(bx * i + 1, by + i, sb + 13) * 2.0)
		"warehouse":
			h = 2
		_:
			h = 1
	return {
		"r": r,
		"kind": kind,
		"c": base,
		"rc": roof,
		"h": h,
		"s": WorldRng.h(bx + i, by - i, sb + 3),
	}


## 按确定性哈希决定一栋建筑是否可以进入，并把门开在朝向街区外侧的那一面。
static func _maybe_entrance(bd: Dictionary, blk: Rect2, bx: int, by: int, i: int, sb: int) -> void:
	var chance := 0.0
	match String(bd["kind"]):
		"house":
			chance = 0.62
		"office":
			chance = 0.40
		"tower":
			chance = 0.30
		"warehouse":
			chance = 0.34
	if chance <= 0.0:
		return
	if WorldRng.f(bx + i * 7, by - i * 5, sb + 331) >= chance:
		return
	bd["enterable"] = true
	bd["door"] = _door_pos(bd["r"], blk)
	bd["title"] = ["公寓", "民宅", "写字楼", "仓库"][int(WorldRng.f(bx - i, by + i, sb + 337) * 3.99)]


## 门开在建筑离街区边缘最近的那一面的中点外侧
static func _door_pos(r: Rect2, blk: Rect2) -> Vector2:
	var dists := [
		r.position.y - blk.position.y,
		blk.end.y - r.end.y,
		r.position.x - blk.position.x,
		blk.end.x - r.end.x,
	]
	var bi := 0
	var bv: float = dists[0]
	for i in 3:
		if float(dists[i + 1]) < bv:
			bv = float(dists[i + 1])
			bi = i + 1
	var off := 22.0
	match bi:
		0:
			return Vector2(r.get_center().x, r.position.y - off)
		1:
			return Vector2(r.get_center().x, r.end.y + off)
		2:
			return Vector2(r.position.x - off, r.get_center().y)
		_:
			return Vector2(r.end.x + off, r.get_center().y)


static func _gen_towers(d: Dictionary, bx: int, by: int, sb: int) -> void:
	var lots: Array = []
	_subdivide(d["rect"], 2, 150.0, sb + bx * 7 + by * 13, 1, lots)
	for i in lots.size():
		var lot: Rect2 = lots[i]
		var ins := 10.0 + 12.0 * WorldRng.f(bx + i, by - i, sb + 5)
		var r := lot.grow(-ins)
		if r.size.x < 46.0 or r.size.y < 46.0:
			continue
		var kind := "tower" if (r.size.x > 150.0 or r.size.y > 150.0) else "office"
		var bd := _mk_building(r, kind, bx, by, i, sb)
		_maybe_entrance(bd, d["rect"], bx, by, i, sb)
		d["buildings"].append(bd)


static func _gen_offices(d: Dictionary, bx: int, by: int, sb: int) -> void:
	var lots: Array = []
	_subdivide(d["rect"], 2, 125.0, sb + bx * 5 - by * 9, 1, lots)
	for i in lots.size():
		var lot: Rect2 = lots[i]
		var ins := 12.0 + 14.0 * WorldRng.f(bx - i, by + i, sb + 15)
		var r := lot.grow(-ins)
		if r.size.x < 44.0 or r.size.y < 40.0:
			continue
		var bd := _mk_building(r, "office", bx, by, i, sb)
		_maybe_entrance(bd, d["rect"], bx, by, i, sb)
		d["buildings"].append(bd)


static func _gen_houses(d: Dictionary, bx: int, by: int, sb: int) -> void:
	var lots: Array = []
	_subdivide(d["rect"], 2, 112.0, sb + bx * 3 - by * 5, 1, lots)
	for i in lots.size():
		var lot: Rect2 = lots[i]
		var ins := 26.0 + 20.0 * WorldRng.f(bx - i, by + i, sb + 21)
		var r := lot.grow(-ins)
		if r.size.x < 34.0 or r.size.y < 30.0:
			continue
		var bd := _mk_building(r, "house", bx, by, i, sb)
		_maybe_entrance(bd, d["rect"], bx, by, i, sb)
		d["buildings"].append(bd)
		var nt := WorldRng.ri(bx + i, by - i * 2, sb + 41, 0, 2)
		for k in nt:
			var p := Vector2(
				lot.position.x + WorldRng.f(bx + i + k, by, sb + 51) * lot.size.x,
				lot.position.y + WorldRng.f(bx, by + i + k, sb + 52) * lot.size.y)
			var guard := Rect2(r.position - Vector2(16.0, 16.0), r.size + Vector2(32.0, 32.0))
			if not guard.has_point(p):
				d["trees"].append(p)
				d["tr"].append(9.0 + 6.0 * WorldRng.f(bx + k, by + i, sb + 53))


static func _gen_industrial(d: Dictionary, bx: int, by: int, sb: int) -> void:
	var lots: Array = []
	_subdivide(d["rect"], 1, 190.0, sb + bx * 11 + by * 3, 1, lots)
	for i in lots.size():
		var lot: Rect2 = lots[i]
		var ins := 18.0 + 22.0 * WorldRng.f(bx + i, by + i, sb + 25)
		var r := lot.grow(-ins)
		if r.size.x < 60.0 or r.size.y < 55.0:
			continue
		var bd := _mk_building(r, "warehouse", bx, by, i, sb)
		_maybe_entrance(bd, d["rect"], bx, by, i, sb)
		d["buildings"].append(bd)


static func _gen_park(d: Dictionary, bx: int, by: int, sb: int) -> void:
	var r: Rect2 = d["rect"]
	if WorldRng.f(bx, by, sb + 61) < 0.62:
		var w := r.size.x * (0.30 + 0.24 * WorldRng.f(bx, by, sb + 62))
		var h := r.size.y * (0.26 + 0.22 * WorldRng.f(bx, by, sb + 63))
		var px := r.position.x + (r.size.x - w) * (0.15 + 0.7 * WorldRng.f(bx, by, sb + 64))
		var py := r.position.y + (r.size.y - h) * (0.15 + 0.7 * WorldRng.f(bx, by, sb + 65))
		d["water"].append(Rect2(px, py, w, h))

	var pcx := r.get_center().x
	var pcy := r.get_center().y
	d["paths"].append(Rect2(r.position.x, pcy - 11.0, r.size.x, 22.0))
	d["paths"].append(Rect2(pcx - 11.0, r.position.y, 22.0, r.size.y))

	var n := 20 + int(WorldRng.f(bx, by, sb + 66) * 16)
	for i in n:
		var p := Vector2(
			r.position.x + WorldRng.f(bx * 7 + i, by, sb + 67) * r.size.x,
			r.position.y + WorldRng.f(bx, by * 7 + i, sb + 68) * r.size.y)
		var ok := true
		for w in d["water"]:
			var wr: Rect2 = w
			if Rect2(wr.position - Vector2(24.0, 24.0), wr.size + Vector2(48.0, 48.0)).has_point(p):
				ok = false
		if absf(p.y - pcy) < 22.0 or absf(p.x - pcx) < 22.0:
			ok = false
		if ok:
			d["trees"].append(p)
			d["tr"].append(11.0 + 11.0 * WorldRng.f(bx + i, by + i, sb + 69))

	for i in 6:
		var p := Vector2(r.position.x + 40.0 + WorldRng.f(bx + i, by, sb + 70) * (r.size.x - 80.0), pcy - 26.0)
		d["benches"].append(p)


static func _gen_plaza(d: Dictionary, bx: int, by: int, sb: int) -> void:
	var r: Rect2 = d["rect"]
	var n := 8 + int(WorldRng.f(bx, by, sb + 71) * 10)
	var rows := 2
	for i in n:
		var row := i % rows
		var col := i / rows
		var px := r.position.x + 34.0 + float(col) * 58.0
		var py := r.position.y + 62.0 + float(row) * 96.0
		if px > r.end.x - 44.0 or py > r.end.y - 40.0:
			continue
		var ang := PI * 0.5 * float(row)
		d["parked"].append({
			"p": Vector2(px, py),
			"a": ang,
			"c": car_color(bx + i, by - i, sb),
			"k": WorldRng.ri(bx + i, by + i, sb + 72, 0, 2),
		})
	var ns := int(r.size.x / 58.0)
	for i in ns:
		d["stripes"].append(Rect2(r.position.x + 16.0 + float(i) * 58.0, r.position.y + 20.0, 3.0, 22.0))


static func _add_lamps(d: Dictionary) -> void:
	var r: Rect2 = d["rect"].grow(SIDEWALK * 0.5)
	var pts := [
		Vector2(r.position.x + 18.0, r.position.y + 18.0),
		Vector2(r.end.x - 18.0, r.position.y + 18.0),
		Vector2(r.position.x + 18.0, r.end.y - 18.0),
		Vector2(r.end.x - 18.0, r.end.y - 18.0),
	]
	d["lamps"] = pts


# ---------------------------------------------------------------- 商业设施

## 沿街商铺。c/rc 是外墙与屋顶色，sign 是招牌霓虹色，code 用于查店内商品。
const SHOPS := [
	{"code": "mart",   "title": "24H 便利店", "c": Color(0.80, 0.28, 0.24), "rc": Color(0.88, 0.55, 0.30), "sign": Color(1.00, 0.82, 0.22)},
	{"code": "diner",  "title": "汉堡快餐",   "c": Color(0.86, 0.62, 0.20), "rc": Color(0.72, 0.26, 0.18), "sign": Color(1.00, 0.55, 0.14)},
	{"code": "gun",    "title": "枪械专门店", "c": Color(0.22, 0.30, 0.24), "rc": Color(0.30, 0.38, 0.30), "sign": Color(0.42, 1.00, 0.52)},
	{"code": "garage", "title": "汽车修理厂", "c": Color(0.26, 0.34, 0.48), "rc": Color(0.34, 0.44, 0.58), "sign": Color(0.36, 0.70, 1.00)},
	{"code": "clinic", "title": "社区诊所",   "c": Color(0.78, 0.80, 0.84), "rc": Color(0.62, 0.66, 0.72), "sign": Color(1.00, 0.38, 0.44)},
	{"code": "boutique", "title": "服装店",   "c": Color(0.52, 0.32, 0.52), "rc": Color(0.66, 0.46, 0.64), "sign": Color(1.00, 0.52, 0.86)},
]


## 按街区类型决定要不要把其中一栋改成商铺，确定性哈希保证每次生成一致
static func _maybe_shops(d: Dictionary, bx: int, by: int, sb: int) -> void:
	var chance := 0.0
	match String(d["type"]):
		"downtown":
			chance = 0.62
		"office":
			chance = 0.52
		"residential":
			chance = 0.44
		"industrial":
			chance = 0.26
		_:
			chance = 0.12
	if WorldRng.f(bx, by, sb + 421) >= chance:
		return
	var builds: Array = d["buildings"]
	if builds.size() == 0:
		return
	var idx := WorldRng.ri(bx, by, sb + 422, 0, builds.size() - 1)
	var bd: Dictionary = builds[idx]
	var si := WorldRng.ri(bx + idx, by - idx, sb + 423, 0, SHOPS.size() - 1)
	var sp: Dictionary = SHOPS[si]
	bd["kind"] = "shop"
	bd["shop"] = si
	bd["code"] = String(sp["code"])
	bd["sign"] = sp["sign"]
	bd["c"] = sp["c"]
	bd["rc"] = sp["rc"]
	bd["h"] = 1
	bd["enterable"] = true
	bd["door"] = _door_pos(bd["r"], d["rect"])
	bd["title"] = String(sp["title"])


# ---------------------------------------------------------------- 车辆配色

const CAR_COLORS := [
	Color(0.78, 0.80, 0.84), Color(0.22, 0.23, 0.27), Color(0.62, 0.16, 0.16),
	Color(0.15, 0.28, 0.48), Color(0.20, 0.42, 0.34), Color(0.72, 0.62, 0.22),
	Color(0.42, 0.42, 0.46), Color(0.55, 0.24, 0.42), Color(0.13, 0.13, 0.15),
	Color(0.30, 0.52, 0.62), Color(0.80, 0.44, 0.14), Color(0.36, 0.36, 0.40),
]


static func car_color(x: int, y: int, s: int) -> Color:
	var i := WorldRng.ri(x, y, s + 401, 0, CAR_COLORS.size() - 1)
	return CAR_COLORS[i]
