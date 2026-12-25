extends Node

## 程序化音效系统（Autoload: Sfx）。
##
## 项目要求「拷进 Godot 就能跑」，所以不引入任何音频素材文件——
## 所有音效在运行时用数学方法合成 PCM，塞进 AudioStreamWAV 播放。
##
## 用法：
##   Sfx.play("pistol")            # 无方位（UI、玩家自己的动作）
##   Sfx.at("crash", pos)          # 有方位（世界里的事件，按距离衰减）
##   Sfx.engine(...) / Sfx.tire(...)  # 循环音，由 Main 每帧驱动

const MR := 22050                 # 采样率：音效都是短促的噪声/脉冲，22k 足够
const MAX_POS := 26               # 同时存在的方位音效上限（防爆音 + 省节点）

var muted := false
var _cache: Dictionary = {}
var _pool: Array = []
var _pi := 0
var _last: Dictionary = {}
var _pos_n := 0
var _engine: AudioStreamPlayer = null
var _tire: AudioStreamPlayer = null
var _siren: AudioStreamPlayer2D = null


func _ready() -> void:
	name = "Sfx"
	# 暂停时音效也该停（比如 ESC 打开帮助后不该还有引擎声）
	process_mode = Node.PROCESS_MODE_INHERIT
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.name = "Sfx%d" % i
		p.volume_db = -8.0
		add_child(p)
		_pool.append(p)

	_engine = AudioStreamPlayer.new()
	_engine.name = "Engine"
	_engine.volume_db = -60.0
	_engine.stream = stream("engine")
	add_child(_engine)

	_tire = AudioStreamPlayer.new()
	_tire.name = "Tire"
	_tire.volume_db = -60.0
	_tire.stream = stream("tire")
	add_child(_tire)

	_siren = AudioStreamPlayer2D.new()
	_siren.name = "Siren"
	_siren.volume_db = -60.0
	_siren.max_distance = 2200.0
	_siren.attenuation = 1.1
	_siren.stream = stream("siren")
	add_child(_siren)

	_engine.play()
	_tire.play()
	_siren.play()


## 退出时把 3 个循环音停掉并释放缓存。
## 不停的话，退出时 AudioStreamPlayer 仍持有 playback 引用，
## Godot 会在退出报告里刷 3 个 AudioStreamWAV + 3 个 AudioStreamPlaybackWAV 泄漏。
func _exit_tree() -> void:
	for p in [_engine, _tire, _siren]:
		if p != null and is_instance_valid(p):
			p.stop()
			p.stream = null
	_cache.clear()


# ------------------------------------------------------------------ 对外接口

func toggle_mute() -> bool:
	muted = not muted
	AudioServer.set_bus_mute(0, muted)
	return muted


## 无方位播放。gap 是同名音效的最小间隔（秒），防止同一帧被叠成爆音。
func play(nm: String, vol: float = 0.0, gap: float = 0.04, pitch: float = 1.0) -> void:
	if muted:
		return
	var st := stream(nm)
	if st == null:
		return
	if _last.has(nm):
		if Time.get_ticks_msec() - int(_last[nm]) < int(gap * 1000.0):
			return
	_last[nm] = Time.get_ticks_msec()
	var p := _pool[_pi] as AudioStreamPlayer
	_pi = (_pi + 1) % _pool.size()
	p.stream = st
	p.volume_db = -8.0 + vol
	p.pitch_scale = pitch
	p.play()


## 有方位播放：在 pos 处生成一个短命的 AudioStreamPlayer2D，播完自动销毁。
func at(nm: String, pos: Vector2, vol: float = 0.0, gap: float = 0.03) -> void:
	if muted:
		return
	if _pos_n >= MAX_POS:
		return
	var st := stream(nm)
	if st == null:
		return
	var key := "pos_" + nm
	if _last.has(key):
		if Time.get_ticks_msec() - int(_last[key]) < int(gap * 1000.0):
			return
	_last[key] = Time.get_ticks_msec()
	var p := AudioStreamPlayer2D.new()
	p.stream = st
	p.position = pos
	p.volume_db = -6.0 + vol
	p.max_distance = 2000.0
	p.attenuation = 1.25
	p.pitch_scale = randf_range(0.94, 1.06)
	add_child(p)
	_pos_n += 1
	p.finished.connect(func() -> void:
		_pos_n -= 1
		p.queue_free())


## 循环音的音量渐变速率要用真实帧间隔，否则 144Hz 屏上会快 2.4 倍。
## 由调用方（Main._process）在每帧开头写入，默认退回 60fps 的 1/60。
var _frame := 1.0 / 60.0


func set_frame_delta(d: float) -> void:
	_frame = clampf(d, 1.0 / 480.0, 0.1)


## 引擎循环音：ratio 是速度占比，thr 是油门 0..1
func engine(on: bool, ratio: float, thr: float) -> void:
	if _engine == null:
		return
	if not on:
		_engine.volume_db = move_toward(_engine.volume_db, -60.0, 240.0 * _frame)
		if _engine.volume_db < -55.0:
			_engine.stream_paused = true
		return
	_engine.stream_paused = false
	_engine.pitch_scale = 0.85 + 2.35 * clampf(ratio, 0.0, 1.0)
	_engine.volume_db = move_toward(_engine.volume_db,
		-26.0 + 7.0 * clampf(thr, 0.0, 1.0) + 4.0 * clampf(ratio, 0.0, 1.0), 200.0 * _frame)


## 轮胎摩擦：0 = 无声，1 = 全力尖叫
func tire(v: float) -> void:
	if _tire == null:
		return
	var target := -60.0 if v < 0.04 else -34.0 + 16.0 * clampf(v, 0.0, 1.0)
	_tire.volume_db = move_toward(_tire.volume_db, target, 260.0 * _frame)
	_tire.pitch_scale = 0.85 + 0.5 * clampf(v, 0.0, 1.0)


## 警笛：跟随最近的警车，没警车就静音
func siren(pos: Vector2, on: bool) -> void:
	if _siren == null:
		return
	if not on:
		_siren.volume_db = move_toward(_siren.volume_db, -60.0, 180.0 * _frame)
		return
	_siren.position = pos
	_siren.volume_db = move_toward(_siren.volume_db, -20.0, 150.0 * _frame)


# ------------------------------------------------------------------ 合成

func stream(nm: String) -> AudioStreamWAV:
	if _cache.has(nm):
		return _cache[nm] as AudioStreamWAV
	var s := _build(nm)
	if s != null:
		_cache[nm] = s
	return s


static func _wav(a: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = MR
	if loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = a.size()
	else:
		s.loop_mode = AudioStreamWAV.LOOP_DISABLED
	var bytes := PackedByteArray()
	bytes.resize(a.size() * 2)
	for i in a.size():
		var v := clampf(a[i], -1.0, 1.0)
		bytes.encode_s16(i * 2, int(round(v * 32000.0)))
	s.data = bytes
	return s


## 白噪声 + 一阶低通。lp 越小越闷
static func _noise(n: int, lp: float, sd: int) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(n)
	var r := RandomNumberGenerator.new()
	r.seed = sd
	var prev := 0.0
	for i in n:
		var w := r.randf_range(-1.0, 1.0)
		prev += (w - prev) * lp
		a[i] = prev
	return a


## 指数衰减包络。pow_ 越大衰减越快
static func _env(n: int, atk: int, pow_: float) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(n)
	for i in n:
		var v := 1.0
		if i < atk:
			v = float(i) / float(maxi(1, atk))
		else:
			var t := float(i - atk) / float(maxi(1, n - atk))
			v = pow(1.0 - t, pow_)
		a[i] = v
	return a


static func _osc(n: int, f: float, harm: Array) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(n)
	for i in n:
		var t := float(i) / float(MR)
		var v := 0.0
		var ph := TAU * f * t
		for h in harm:
			var hi := int(h)
			v += sin(ph * float(hi)) / float(hi)
		a[i] = v
	return a


## 噪声爆破（枪声 / 撞击 / 爆炸的骨架）
static func _burst(dur: float, lp: float, pow_: float, sd: int,
		body_f: float, body_amp: float, body_dur: float) -> PackedFloat32Array:
	var n := int(dur * float(MR))
	var a := _noise(n, lp, sd)
	var e := _env(n, maxi(1, int(float(MR) * 0.001)), pow_)
	for i in n:
		a[i] *= e[i]
	if body_f > 0.0:
		var bn := int(body_dur * float(MR))
		var b := _osc(bn, body_f, [1, 2, 3])
		var be := _env(bn, 2, 3.0)
		for i in mini(n, bn):
			a[i] += b[i] * be[i] * body_amp
	# 归一化
	var mx := 0.0
	for i in n:
		mx = maxf(mx, absf(a[i]))
	if mx > 0.0001:
		for i in n:
			a[i] /= mx
	return a


func _build(nm: String) -> AudioStreamWAV:
	match nm:
		# ---- 武器 ----
		"pistol":
			return _wav(_burst(0.20, 0.55, 3.2, 11, 150.0, 0.55, 0.12), false)
		"shotgun":
			return _wav(_burst(0.38, 0.34, 2.1, 22, 95.0, 0.70, 0.22), false)
		"smg":
			return _wav(_burst(0.11, 0.72, 4.4, 33, 210.0, 0.35, 0.07), false)
		"melee":
			return _wav(_swoosh(), false)
		"reload":
			return _wav(_blip([880.0, 1320.0], [0.05, 0.09], 0.35), false)
		"click":
			return _wav(_burst(0.04, 0.9, 8.0, 44, 0.0, 0.0, 0.0), false)
		"impact":
			return _wav(_burst(0.06, 0.85, 6.0, 55, 0.0, 0.0, 0.0), false)
		"flesh":
			return _wav(_burst(0.13, 0.20, 3.0, 66, 70.0, 0.30, 0.10), false)
		"empty":
			return _wav(_burst(0.05, 0.95, 7.0, 77, 0.0, 0.0, 0.0), false)

		# ---- 载具 ----
		"crash":
			return _wav(_burst(0.34, 0.40, 2.4, 88, 120.0, 0.60, 0.20), false)
		"boom":
			return _wav(_burst(0.95, 0.16, 1.5, 99, 62.0, 0.85, 0.70), false)
		"horn":
			return _wav(_horn(), false)
		"door_car":
			return _wav(_burst(0.16, 0.30, 2.6, 111, 90.0, 0.35, 0.12), false)
		"engine":
			return _wav(_engine_loop(), true)
		"tire":
			return _wav(_tire_loop(), true)
		"siren":
			return _wav(_siren_loop(), true)

		# ---- 人物 / 交互 ----
		"step":
			return _wav(_burst(0.055, 0.30, 6.0, 122, 80.0, 0.18, 0.05), false)
		"hurt":
			return _wav(_burst(0.24, 0.26, 2.6, 133, 90.0, 0.45, 0.16), false)
		"down":
			return _wav(_burst(0.70, 0.14, 1.4, 144, 55.0, 0.60, 0.60), false)
		"door":
			return _wav(_creak(), false)
		"pickup":
			return _wav(_blip([740.0, 1110.0], [0.06, 0.11], 0.22), false)
		"buy":
			return _wav(_blip([523.0, 659.0, 784.0, 1046.0], [0.07, 0.13, 0.19, 0.30], 0.16), false)
		"deny":
			return _wav(_blip([240.0, 170.0], [0.10, 0.22], 0.45), false)
		"wanted":
			return _wav(_blip([1200.0, 900.0], [0.10, 0.26], 0.30), false)
	return null


## 挥拳的风声：先扬后抑的窄带噪声
static func _swoosh() -> PackedFloat32Array:
	var n := int(0.20 * float(MR))
	var a := _noise(n, 0.55, 202)
	for i in n:
		var t := float(i) / float(n)
		var e := sin(PI * pow(t, 0.65)) * (1.0 - t * 0.35)
		a[i] *= e
	_norm(a)
	return a


## 汽车喇叭：两个方波音一起响
static func _horn() -> PackedFloat32Array:
	var n := int(0.52 * float(MR))
	var a := PackedFloat32Array()
	a.resize(n)
	var e := _env(n, int(float(MR) * 0.02), 1.1)
	for i in n:
		var t := float(i) / float(MR)
		var s1 := 1.0 if sin(TAU * 438.0 * t) > 0.0 else -1.0
		var s2 := 1.0 if sin(TAU * 552.0 * t) > 0.0 else -1.0
		a[i] = (s1 * 0.6 + s2 * 0.4) * e[i] * 0.55
	return a


## 引擎循环：整数个周期保证无缝。基频 40Hz，靠 pitch_scale 拉到怠速/红线
static func _engine_loop() -> PackedFloat32Array:
	var f0 := 40.0
	var cyc := 4
	var n := int(float(MR) / f0) * cyc
	var a := PackedFloat32Array()
	a.resize(n)
	var lp := 0.0
	for i in n:
		var t := float(i) / float(MR)
		var ph := TAU * f0 * t
		# 锯齿 + 谐波，模拟活塞的粗糙感
		var v := sin(ph) * 0.62 + sin(ph * 2.0) * 0.34 \
			+ sin(ph * 3.0) * 0.20 + sin(ph * 5.0) * 0.10
		# 每 2 个周期一次的排气脉冲
		v *= 0.82 + 0.18 * sin(ph * 0.5)
		lp += (v - lp) * 0.55          # 一阶低通，去掉刺耳的高次毛刺
		a[i] = lp * 0.62
	_norm(a)
	return a


## 轮胎摩擦：带通噪声，首尾交叉淡化保证循环无爆音
static func _tire_loop() -> PackedFloat32Array:
	var n := int(0.34 * float(MR))
	var raw := _noise(n, 0.62, 303)
	var a := PackedFloat32Array()
	a.resize(n)
	var lo := 0.0
	var hi := 0.0
	for i in n:
		lo += (raw[i] - lo) * 0.06      # 低频成分
		hi += (raw[i] - hi) * 0.85      # 保留高频嘶嘶
		a[i] = (hi - lo) * 1.6
	var fade := int(float(MR) * 0.012)
	for i in fade:
		var k := float(i) / float(fade)
		a[i] = a[i] * k + a[n - fade + i] * (1.0 - k)
	_norm(a)
	return a


## 警笛：700 / 900Hz 双音循环，中间交叉淡化
static func _siren_loop() -> PackedFloat32Array:
	var n := int(1.50 * float(MR))
	var a := PackedFloat32Array()
	a.resize(n)
	var half := n / 2
	var fade := int(float(MR) * 0.05)
	for i in n:
		var t := float(i) / float(MR)
		var f := 700.0 if i < half else 900.0
		var v := sin(TAU * f * t) * 0.55 + sin(TAU * f * 2.0 * t) * 0.18
		var e := 1.0
		var d0 := mini(i, n - i)
		if d0 < fade:
			e = float(d0) / float(fade)
		var d1 := absi(i - half)
		if d1 < fade:
			e *= float(d1) / float(fade)
		a[i] = v * e
	_norm(a)
	return a


## 开门的吱呀声：慢速扫频 + 噪声
static func _creak() -> PackedFloat32Array:
	var n := int(0.42 * float(MR))
	var a := PackedFloat32Array()
	a.resize(n)
	var nz := _noise(n, 0.14, 404)
	for i in n:
		var t := float(i) / float(MR)
		var f := 220.0 + 260.0 * t
		var ph := TAU * (220.0 * t + 130.0 * t * t)
		var v := sin(ph) * 0.30 + nz[i] * 0.35
		var e := sin(PI * clampf(t / 0.42, 0.0, 1.0))
		a[i] = v * e * 0.7
	_norm(a)
	return a


## 几个短音叠成的提示音（捡钱、结账、拒绝）
static func _blip(freqs: Array, times: Array, amp: float) -> PackedFloat32Array:
	var n := int((float(times[times.size() - 1]) + 0.16) * float(MR))
	var a := PackedFloat32Array()
	a.resize(n)
	for k in freqs.size():
		var f := float(freqs[k])
		var t0 := int(float(times[k]) * float(MR))
		var len := int(0.13 * float(MR))
		for i in len:
			var idx := t0 + i
			if idx >= n:
				break
			var t := float(i) / float(MR)
			a[idx] += sin(TAU * f * t) * pow(1.0 - float(i) / float(len), 2.4) * amp
	_norm(a)
	return a


static func _norm(a: PackedFloat32Array) -> void:
	var mx := 0.0
	for i in a.size():
		mx = maxf(mx, absf(a[i]))
	if mx > 0.0001:
		for i in a.size():
			a[i] /= mx
