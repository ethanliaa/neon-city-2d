class_name Chunk
extends Node2D

## 一个城市区块：在 _draw() 中一次性绘制道路 / 人行道 / 建筑 / 植被 / 静态车辆，
## 并导出 solids（碰撞矩形）与 lamps（路灯位置）供外部查询。

var cx := 0
var cy := 0
var solids: Array[Rect2] = []
var lamps: Array[Vector2] = []
var glows: Array = []      # 夜间窗户灯火 {p: Vector2, c: Color}
var interiors: Array = []  # 可进入建筑 {r, door, s, title}
var _blocks: Array = []


func setup(x: int, y: int) -> void:
	cx = x
	cy = y
	position = Vector2(float(x) * City.CHUNK, float(y) * City.CHUNK)
	_generate()
	queue_redraw()


func _generate() -> void:
	var ox := float(cx) * City.CHUNK
	var oy := float(cy) * City.CHUNK
	var b0x := int(floor(ox / City.PITCH)) - 1
	var b1x := int(floor((ox + City.CHUNK) / City.PITCH)) + 1
	var b0y := int(floor(oy / City.PITCH)) - 1
	var b1y := int(floor((oy + City.CHUNK) / City.PITCH)) + 1

	for by in range(b0y, b1y + 1):
		for bx in range(b0x, b1x + 1):
			var br := City.block_rect(bx, by)
			var c := br.get_center()
			if c.x < ox or c.x >= ox + City.CHUNK or c.y < oy or c.y >= oy + City.CHUNK:
				continue
			var b := City.gen_block(bx, by, GameState.seed_base)
			_blocks.append(b)

			for bd in b["buildings"]:
				solids.append(bd["r"])
				_make_glows(bd)
				if bool(bd.get("enterable", false)):
					interiors.append({
						"r": bd["r"],
						"door": bd["door"],
						"s": bd["s"],
						"title": bd.get("title", "公寓"),
						"shop": int(bd.get("shop", -1)),
						"code": String(bd.get("code", "")),
						"bk": String(bd.get("kind", "")),
					})
					lamps.append(bd["door"])   # 门口灯，夜晚会亮
				# 商铺招牌：夜间自己也发亮
				if bd.has("sign"):
					var dp: Vector2 = bd["door"]
					var r1: Rect2 = bd["r"]
					var nrm := (dp - r1.get_center()).normalized()
					var sp := dp + nrm * 6.0
					var sc: Color = bd["sign"]
					glows.append({"p": sp, "c": sc, "big": true})
					glows.append({"p": sp + Vector2(22.0, 14.0), "c": sc, "big": true})
					glows.append({"p": sp - Vector2(22.0, 14.0), "c": sc, "big": true})

			for i in b["trees"].size():
				var tp: Vector2 = b["trees"][i]
				var tr: float = float(b["tr"][i]) * 0.42
				solids.append(Rect2(tp.x - tr, tp.y - tr, tr * 2.0, tr * 2.0))

			for pk in b["parked"]:
				var pp: Vector2 = pk["p"]
				solids.append(Rect2(pp.x - 15.0, pp.y - 13.0, 30.0, 26.0))

			for lp in b["lamps"]:
				lamps.append(lp)


func _make_glows(bd: Dictionary) -> void:
	var r: Rect2 = bd["r"]
	var h := int(bd["h"])
	var ins := 4.0 + float(h) * 0.8
	var rr := r.grow(-ins)
	if rr.size.x < 10.0 or rr.size.y < 10.0:
		return
	var s := int(bd["s"])
	for j in 3:
		for i in 2:
			var px := rr.position.x + (float(i) + 0.5) * rr.size.x * 0.5
			var py := rr.position.y + (float(j) + 0.5) * rr.size.y * 0.3333
			var hh := WorldRng.f(int(px), int(py), s + 611)
			if hh < 0.46:
				continue
			var warm := WorldRng.f(int(py), int(px), s + 612)
			var col := Color(1.0, 0.84, 0.52) if warm < 0.62 else Color(0.72, 0.86, 1.0)
			glows.append({"p": Vector2(px, py), "c": col})


# ------------------------------------------------------------------ 绘制

func _draw() -> void:
	var S := City.CHUNK
	draw_rect(Rect2(0.0, 0.0, S, S), City.C_GROUND)

	var gb0y := int(floor((float(cy) * City.CHUNK) / City.PITCH)) - 1
	var gb1y := int(floor((float(cy) * City.CHUNK + S) / City.PITCH)) + 1
	var gb0x := int(floor((float(cx) * City.CHUNK) / City.PITCH)) - 1
	var gb1x := int(floor((float(cx) * City.CHUNK + S) / City.PITCH)) + 1

	# 车行道带
	for b in range(gb0y, gb1y + 1):
		var y0 := float(b) * City.PITCH - float(cy) * City.CHUNK
		draw_rect(Rect2(0.0, y0, S, City.ROAD), City.C_ASPHALT)
	for b in range(gb0x, gb1x + 1):
		var x0 := float(b) * City.PITCH - float(cx) * City.CHUNK
		draw_rect(Rect2(x0, 0.0, City.ROAD, S), City.C_ASPHALT)

	# 路口略亮
	for by in range(gb0y, gb1y + 1):
		for bx in range(gb0x, gb1x + 1):
			var x0 := float(bx) * City.PITCH - float(cx) * City.CHUNK
			var y0 := float(by) * City.PITCH - float(cy) * City.CHUNK
			draw_rect(Rect2(x0 + City.SIDEWALK, y0 + City.SIDEWALK,
				City.ROAD - City.SIDEWALK * 2.0, City.ROAD - City.SIDEWALK * 2.0), City.C_INTER)

	_marks(gb0y, gb1y, false)
	_marks(gb0x, gb1x, true)

	for b in _blocks:
		_draw_block(b)


func _marks(g0: int, g1: int, vertical: bool) -> void:
	var S := City.CHUNK
	for b in range(g0, g1 + 1):
		var v0 := float(b) * City.PITCH - (float(cy) if not vertical else float(cx)) * City.CHUNK
		if v0 > S or v0 + City.ROAD < 0.0:
			continue
		var mid := v0 + City.ROAD * 0.5
		var e1 := v0 + City.SIDEWALK + 3.0
		var e2 := v0 + City.ROAD - City.SIDEWALK - 3.0
		if vertical:
			draw_line(Vector2(e1, 0.0), Vector2(e1, S), City.C_WHITE, 2.0)
			draw_line(Vector2(e2, 0.0), Vector2(e2, S), City.C_WHITE, 2.0)
			var y := 0.0
			while y < S:
				var gy := float(cy) * City.CHUNK + y
				if not City.on_road_band(gy + 13.0):
					draw_line(Vector2(mid, y), Vector2(mid, y + 26.0), City.C_YELLOW, 3.0)
				y += 46.0
		else:
			draw_line(Vector2(0.0, e1), Vector2(S, e1), City.C_WHITE, 2.0)
			draw_line(Vector2(0.0, e2), Vector2(S, e2), City.C_WHITE, 2.0)
			var x := 0.0
			while x < S:
				var gx := float(cx) * City.CHUNK + x
				if not City.on_road_band(gx + 13.0):
					draw_line(Vector2(x, mid), Vector2(x + 26.0, mid), City.C_YELLOW, 3.0)
				x += 46.0


func _draw_block(b: Dictionary) -> void:
	var ox := float(cx) * City.CHUNK
	var oy := float(cy) * City.CHUNK
	var r: Rect2 = b["rect"]
	var lr := Rect2(r.position.x - ox, r.position.y - oy, r.size.x, r.size.y)

	var sw := lr.grow(City.SIDEWALK)
	draw_rect(sw, City.C_SIDEWALK)
	draw_rect(sw, City.C_SIDEWALK_D, false, 2.0)

	match b["type"]:
		"park":
			draw_rect(lr, City.C_GRASS)
		"residential":
			draw_rect(lr, City.C_GRASS2)
		"plaza":
			draw_rect(lr, City.C_ASPHALT2)
		_:
			draw_rect(lr, City.C_CONC)

	for p in b["paths"]:
		var pr: Rect2 = p
		draw_rect(Rect2(pr.position.x - ox, pr.position.y - oy, pr.size.x, pr.size.y), Color(0.43, 0.40, 0.35))

	for w in b["water"]:
		var wr: Rect2 = w
		var lx := wr.position.x - ox
		var ly := wr.position.y - oy
		draw_rect(Rect2(lx - 5.0, ly - 5.0, wr.size.x + 10.0, wr.size.y + 10.0), Color(0.20, 0.24, 0.19))
		draw_colored_polygon(_ellipse(Vector2(lx + wr.size.x * 0.5, ly + wr.size.y * 0.5),
			wr.size.x * 0.5, wr.size.y * 0.5, 22), City.C_WATER)

	for st in b["stripes"]:
		var sr: Rect2 = st
		draw_rect(Rect2(sr.position.x - ox, sr.position.y - oy, sr.size.x, sr.size.y), City.C_WHITE)

	for bd in b["buildings"]:
		_draw_building(bd, ox, oy)
		if bool(bd.get("enterable", false)):
			_draw_door(bd, ox, oy)

	for i in b["trees"].size():
		var tp: Vector2 = b["trees"][i]
		_draw_tree(tp.x - ox, tp.y - oy, float(b["tr"][i]))

	for bp in b["benches"]:
		var bpt: Vector2 = bp
		draw_rect(Rect2(bpt.x - ox - 9.0, bpt.y - oy - 3.0, 18.0, 6.0), Color(0.42, 0.30, 0.20))

	for pk in b["parked"]:
		_draw_parked(pk, ox, oy)

	for lp in b["lamps"]:
		var lpt: Vector2 = lp
		draw_circle(Vector2(lpt.x - ox, lpt.y - oy), 3.2, Color(0.30, 0.31, 0.34))
		draw_circle(Vector2(lpt.x - ox, lpt.y - oy), 1.6, Color(0.62, 0.60, 0.48))


func _draw_building(bd: Dictionary, ox: float, oy: float) -> void:
	var r: Rect2 = bd["r"]
	var lr := Rect2(r.position.x - ox, r.position.y - oy, r.size.x, r.size.y)
	var h := int(bd["h"])

	var so := 3.0 + float(h) * 3.4
	draw_rect(Rect2(lr.position + Vector2(so, so * 1.15), lr.size), Color(0.0, 0.0, 0.0, 0.26))
	draw_rect(lr, bd["c"])

	var ins := 4.0 + float(h) * 0.8
	var rr := lr.grow(-ins)
	if rr.size.x < 3.0 or rr.size.y < 3.0:
		rr = lr
	draw_rect(rr, bd["rc"])

	match bd["kind"]:
		"tower":
			_det_tower(rr, bd, r)
		"office":
			_det_office(rr, bd, r)
		"warehouse":
			_det_warehouse(rr, bd)
		"shop":
			_det_shop(lr, bd)
		_:
			_det_house(rr, bd)

	draw_rect(lr, bd["c"].darkened(0.45), false, 2.0)


## 商铺：沿街一侧画门前铺装 + 落地橱窗 + 通长雨棚 + 霓虹灯箱招牌
## 注意：门线（bd["door"]）在楼体街侧墙外 22 单位，所以门面要沿「外法线」方向摊开，
## 否则朝南 / 朝东的门会把雨棚画到楼体那一侧去。
func _det_shop(lr: Rect2, bd: Dictionary) -> void:
	var r: Rect2 = bd["r"]
	var ox := float(cx) * City.CHUNK
	var oy := float(cy) * City.CHUNK
	var dp: Vector2 = bd["door"]
	var p := Vector2(dp.x - ox, dp.y - oy)
	var nrm := (dp - r.get_center()).normalized()
	var vert := absf(nrm.x) > absf(nrm.y)
	var sign_c: Color = bd.get("sign", Color(1.0, 0.85, 0.30))

	var along := lr.size.y if vert else lr.size.x
	var half := along * 0.44
	if half < 8.0:
		return

	# 外法线的轴向单位方向（+1 / -1）
	var nx := 0.0
	var ny := 0.0
	if vert:
		nx = 1.0 if nrm.x >= 0.0 else -1.0
	else:
		ny = 1.0 if nrm.y >= 0.0 else -1.0

	var glass := Color(0.52, 0.68, 0.78, 0.92)
	var dark := Color(0.085, 0.085, 0.105)
	var step := half * 2.0 / float(maxi(2, int(half * 2.0 / 24.0)))
	var nw := int(half * 2.0 / step)

	# 1) 门前铺装：把悬空的门线与楼体连起来
	var ap_l := 22.0
	var ap_w := half * 1.15
	var ac := p - nrm * (ap_l * 0.5)
	var ar: Rect2
	if vert:
		ar = Rect2(ac.x - ap_l * 0.5, ac.y - ap_w * 0.5, ap_l, ap_w)
	else:
		ar = Rect2(ac.x - ap_w * 0.5, ac.y - ap_l * 0.5, ap_w, ap_l)
	draw_rect(ar, Color(0.225, 0.232, 0.248))

	# 2) 落地橱窗：沿门线一排玻璃
	for i in nw:
		var c := -half + (float(i) + 0.5) * step
		var wrec: Rect2
		if vert:
			wrec = Rect2(p.x - 4.0, p.y + c - 8.0, 8.0, 16.0)
		else:
			wrec = Rect2(p.x + c - 8.0, p.y - 4.0, 16.0, 8.0)
		draw_rect(wrec, glass)
		draw_rect(wrec, Color(0.0, 0.0, 0.0, 0.30), false, 1.0)

	# 3) 雨棚：从门线往外一整条
	var aw_o := 3.0                                  # 雨棚起点离门线
	var aw_t := 6.0                                  # 雨棚厚度
	var span0 := -half - 5.0
	var span := half * 2.0 + 10.0
	var aw_r: Rect2
	if vert:
		aw_r = Rect2(minf(p.x + nx * aw_o, p.x + nx * (aw_o + aw_t)), p.y + span0, aw_t, span)
	else:
		aw_r = Rect2(p.x + span0, minf(p.y + ny * aw_o, p.y + ny * (aw_o + aw_t)), span, aw_t)
	draw_rect(aw_r, sign_c.darkened(0.40))

	# 4) 霓虹灯箱招牌：贴在雨棚外侧
	var sg_o := aw_o + aw_t + 1.0
	var sg_t := 8.0
	var sh := half * 1.44
	var sy0 := p.y - half * 0.72 if vert else 0.0
	var sr: Rect2
	if vert:
		sr = Rect2(minf(p.x + nx * sg_o, p.x + nx * (sg_o + sg_t)), sy0, sg_t, sh)
	else:
		sr = Rect2(p.x - half * 0.72, minf(p.y + ny * sg_o, p.y + ny * (sg_o + sg_t)), sh, sg_t)
	draw_rect(sr.grow(1.5), dark)
	draw_rect(sr, sign_c)
	draw_rect(sr.grow(-2.0), sign_c.lightened(0.30))

	# 招牌灯珠
	var nb := maxi(3, int(maxf(sr.size.x, sr.size.y) / 18.0))
	for i in nb:
		var t := (float(i) + 0.5) / float(nb)
		var bp := Vector2(sr.get_center().x, sr.position.y + t * sr.size.y) if vert \
			else Vector2(sr.position.x + t * sr.size.x, sr.get_center().y)
		draw_circle(bp, 1.8, Color(1.0, 1.0, 0.93, 0.95))

	# 5) 屋顶设备
	var thick := lr.size.x if vert else lr.size.y
	draw_rect(Rect2(lr.get_center().x - thick * 0.16, lr.get_center().y - thick * 0.12, thick * 0.32, thick * 0.24),
		bd["rc"].darkened(0.30))


## 可进入建筑的门：门框 + 门板 + 台阶 + 黄色「可进入」门牌
func _draw_door(bd: Dictionary, ox: float, oy: float) -> void:
	var r: Rect2 = bd["r"]
	var dp: Vector2 = bd["door"]
	var n := (dp - r.get_center()).normalized()
	var p := Vector2(dp.x - ox, dp.y - oy)
	var vert := absf(n.x) > absf(n.y)

	var frame: Rect2
	var panel: Rect2
	if vert:
		frame = Rect2(p.x - 5.0, p.y - 15.0, 10.0, 30.0)
		panel = Rect2(p.x - 3.5, p.y - 13.0, 7.0, 26.0)
	else:
		frame = Rect2(p.x - 15.0, p.y - 5.0, 30.0, 10.0)
		panel = Rect2(p.x - 13.0, p.y - 3.5, 26.0, 7.0)

	# 门前台阶
	draw_rect(Rect2(p.x - 15.0, p.y - 11.0, 30.0, 22.0), Color(0.47, 0.46, 0.44))
	draw_rect(Rect2(p.x - 15.0, p.y - 11.0, 30.0, 22.0), Color(0.30, 0.30, 0.29), false, 2.0)
	draw_rect(frame, Color(0.34, 0.22, 0.15))
	draw_rect(panel, Color(0.50, 0.33, 0.20))
	draw_rect(panel, Color(0.24, 0.15, 0.10), false, 1.5)
	draw_circle(p + (Vector2(0.0, 8.0) if vert else Vector2(8.0, 0.0)), 1.8, Color(0.92, 0.78, 0.30))

	# 门牌：黄底 + 深色门形，提示这里能进
	var sp := p + n * 27.0
	draw_rect(Rect2(sp.x - 9.0, sp.y - 7.0, 18.0, 14.0), Color(0.96, 0.80, 0.18))
	draw_rect(Rect2(sp.x - 9.0, sp.y - 7.0, 18.0, 14.0), Color(0.35, 0.26, 0.06), false, 2.0)
	draw_rect(Rect2(sp.x - 4.0, sp.y - 4.5, 8.0, 9.0), Color(0.28, 0.20, 0.08))
	draw_circle(Vector2(sp.x + 2.0, sp.y), 1.3, Color(1.0, 0.95, 0.60))


func _windows(rr: Rect2, g: Rect2, bd: Dictionary, maxn: int) -> void:
	var step := 19.0
	var cols := int(rr.size.x / step)
	var rows := int(rr.size.y / step)
	if cols < 1 or rows < 1:
		return
	var total := cols * rows
	var skip := int(max(1.0, ceil(float(total) / float(maxn))))
	var cold := Color(0.19, 0.23, 0.29, 0.85)
	var warm := Color(0.34, 0.37, 0.44, 0.85)
	var k := 0
	for j in rows:
		for i in cols:
			k += 1
			if k % skip != 0:
				continue
			var lit := WorldRng.f(int(g.position.x) + i, int(g.position.y) + j, int(bd["s"]) + 17)
			var p := Vector2(rr.position.x + (float(i) + 0.5) * step - 5.0,
				rr.position.y + (float(j) + 0.5) * step - 5.0)
			draw_rect(Rect2(p, Vector2(10.0, 10.0)), cold.lerp(warm, 0.2 + 0.75 * lit))


func _det_tower(rr: Rect2, bd: Dictionary, g: Rect2) -> void:
	_windows(rr, g, bd, 22)
	if rr.size.x > 40.0 and rr.size.y > 40.0:
		draw_rect(Rect2(rr.position + Vector2(6.0, 6.0), Vector2(18.0, 14.0)), Color(0.34, 0.35, 0.38))
		draw_rect(Rect2(rr.end - Vector2(26.0, 22.0), Vector2(20.0, 16.0)), Color(0.29, 0.30, 0.33))
		var c := rr.get_center()
		draw_line(c, c + Vector2(0.0, -16.0), Color(0.52, 0.52, 0.58), 2.0)
		draw_circle(c + Vector2(0.0, -17.0), 2.6, Color(0.95, 0.22, 0.20))


func _det_office(rr: Rect2, bd: Dictionary, g: Rect2) -> void:
	_windows(rr, g, bd, 14)
	draw_rect(Rect2(rr.get_center().x - 12.0, rr.end.y - 9.0, 24.0, 9.0), Color(0.17, 0.18, 0.21))


func _det_warehouse(rr: Rect2, bd: Dictionary) -> void:
	var n := int(rr.size.y / 17.0)
	for i in n:
		var y := rr.position.y + 9.0 + float(i) * 17.0
		draw_line(Vector2(rr.position.x + 3.0, y), Vector2(rr.end.x - 3.0, y), bd["rc"].darkened(0.20), 3.0)
	draw_rect(Rect2(rr.get_center().x - 16.0, rr.end.y - 13.0, 32.0, 13.0), Color(0.21, 0.22, 0.24))


func _det_house(rr: Rect2, bd: Dictionary) -> void:
	var top_h := rr.size.y * 0.46
	draw_rect(Rect2(rr.position.x + 2.0, rr.position.y + 2.0, rr.size.x - 4.0, top_h - 2.0), bd["rc"].lightened(0.07))
	draw_rect(Rect2(rr.position.x + 2.0, rr.position.y + top_h, rr.size.x - 4.0, rr.size.y - top_h - 2.0), bd["rc"].darkened(0.10))
	draw_line(Vector2(rr.position.x + 2.0, rr.position.y + top_h), Vector2(rr.end.x - 2.0, rr.position.y + top_h), Color(0.24, 0.17, 0.15), 2.0)
	if rr.size.x > 30.0 and rr.size.y > 30.0:
		draw_rect(Rect2(rr.get_center().x - 5.0, rr.end.y - 11.0, 10.0, 10.0), Color(0.25, 0.18, 0.14))
		draw_rect(Rect2(rr.position.x + 5.0, rr.position.y + top_h + 3.0, 8.0, 8.0), Color(0.32, 0.42, 0.50))
		draw_rect(Rect2(rr.end.x - 13.0, rr.position.y + top_h + 3.0, 8.0, 8.0), Color(0.32, 0.42, 0.50))


func _draw_tree(x: float, y: float, r: float) -> void:
	draw_circle(Vector2(x + r * 0.38, y + r * 0.46), r, Color(0.0, 0.0, 0.0, 0.22))
	draw_circle(Vector2(x, y), r, Color(0.13, 0.25, 0.14))
	draw_circle(Vector2(x - r * 0.18, y - r * 0.20), r * 0.72, Color(0.18, 0.33, 0.18))
	draw_circle(Vector2(x - r * 0.30, y - r * 0.34), r * 0.44, Color(0.24, 0.42, 0.23))


func _draw_parked(pk: Dictionary, ox: float, oy: float) -> void:
	var p: Vector2 = pk["p"]
	var c: Color = pk["c"]
	draw_set_transform(Vector2(p.x - ox, p.y - oy), float(pk["a"]), Vector2.ONE)
	draw_rect(Rect2(-22.0, -9.0, 48.0, 24.0), Color(0.0, 0.0, 0.0, 0.22))
	draw_rect(Rect2(-24.0, -12.0, 48.0, 24.0), c)
	draw_rect(Rect2(-9.0, -10.0, 20.0, 20.0), c.darkened(0.30))
	draw_rect(Rect2(6.0, -9.0, 5.0, 18.0), Color(0.55, 0.68, 0.78, 0.85))
	draw_rect(Rect2(-24.0, -11.0, 4.0, 5.0), Color(0.88, 0.83, 0.48))
	draw_rect(Rect2(-24.0, 6.0, 4.0, 5.0), Color(0.88, 0.83, 0.48))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


static func _ellipse(c: Vector2, rx: float, ry: float, n: int) -> PackedVector2Array:
	var a := PackedVector2Array()
	for i in n:
		var t := float(i) / float(n) * TAU
		a.append(c + Vector2(cos(t) * rx, sin(t) * ry))
	return a
