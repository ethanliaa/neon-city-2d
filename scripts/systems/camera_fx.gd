class_name CameraFx
extends Node

## 镜头反馈：撞击/开火的屏幕震动、冲击变焦、驾驶时的前瞻偏移。
##
## 自己接管平滑与偏移，所以 Camera2D 的 position_smoothing 要关掉——
## 否则震动会被平滑滤掉一大半，手感全无。

const SMOOTH := 9.0          # 位置跟随速度
const ZSMOOTH := 3.0         # 变焦跟随速度
const DECAY := 1.55          # 震动衰减速度（每秒）
const MAX_OFF := 34.0        # 最大位移（像素）
const MAX_ROLL := 0.045      # 最大滚转（弧度）

var cam: Camera2D = null

var focus := Vector2.ZERO    # 本帧目标焦点
var pos := Vector2.ZERO      # 平滑后的位置
var look := Vector2.ZERO     # 前瞻偏移（驾驶时往前带一点）
var zoom_target := 1.0
var zoom := 1.0

var trauma := 0.0            # 0..1，震动强度
var punch := 0.0             # 冲击变焦（负值 = 拉近）
var _t := 0.0
var _snap := true
var _seed := 0.0


func setup(c: Camera2D) -> void:
	cam = c
	# 关掉引擎自带的位置平滑，改由本脚本统一处理，否则抖动会被吃掉
	c.position_smoothing_enabled = false


## 立刻对齐到某点（切场景 / 进出室内时用，避免长距离拉镜）
func snap_to(p: Vector2) -> void:
	pos = p
	focus = p
	_snap = true


## 触发一次震动。v 大致 0.05（轻）~ 1.0（爆炸）
func shake(v: float) -> void:
	trauma = minf(1.0, trauma + v)
	_seed = randf() * 100.0


## 冲击变焦：k 越大，画面先猛地拉近再回弹
func kick(k: float) -> void:
	punch = minf(0.6, punch + k)


func _process(delta: float) -> void:
	if cam == null:
		return
	_t += delta
	trauma = maxf(0.0, trauma - DECAY * delta)
	punch = maxf(0.0, punch - delta * 1.9)

	if _snap:
		pos = focus
		zoom = zoom_target
		_snap = false
	else:
		pos = pos.lerp(focus + look, 1.0 - exp(-SMOOTH * delta))
		zoom = lerpf(zoom, zoom_target, 1.0 - exp(-ZSMOOTH * delta))

	# 用 trauma 的平方做强度：小撞击几乎看不出，大撞击非常明显
	var amp := trauma * trauma
	var ox := (sin(_t * 47.0 + _seed) * 0.65 + sin(_t * 23.3 + _seed * 1.7) * 0.35) * amp * MAX_OFF
	var oy := (cos(_t * 41.0 + _seed * 0.7) * 0.65 + cos(_t * 19.7 + _seed * 2.3) * 0.35) * amp * MAX_OFF
	cam.position = pos + Vector2(ox, oy)
	cam.rotation = sin(_t * 33.0 + _seed) * amp * MAX_ROLL

	var z := zoom * (1.0 + punch * 0.11)
	cam.zoom = Vector2(z, z)
