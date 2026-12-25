extends Node

## 全局状态（Autoload: GameState）

const WORLD_SEED := 20261001
const DAY_LENGTH := 720.0   # 现实秒数 = 游戏内 24 小时

var seed_base := WORLD_SEED
var time_of_day := 8.5       # 0..24
var darkness := 0.0          # 0..1
var money := 1200
var wanted := 0.0            # 通缉等级 0..5
var paused := false
var player_hp := 100.0
var flash := 0.0             # 受伤红屏
var shots_fired := 0
var indoor := false          # 是否在建筑内部

var message := ""
var msg_time := 0.0

# 运行时引用（由 Main 注入）
var world: Node2D = null
var player: Node2D = null
var main: Node2D = null
var vehicles: Array = []
var peds: Array = []
var weapons: Node = null
var interior: Node = null
var last_vehicle: Node2D = null   # 玩家最近开过的车，修车铺维修用


## 按键全部定义在 project.godot 的 [input] 段（含 fire / reload / w1~w4 / next_weapon），
## 与 WASD 等保持一致，方便在编辑器的 Input Map 面板里查看和改键。


func _process(delta: float) -> void:
	time_of_day = fmod(time_of_day + delta * 24.0 / DAY_LENGTH, 24.0)
	darkness = compute_darkness(time_of_day)
	if wanted > 0.0:
		wanted = max(0.0, wanted - delta * 0.035)
	if flash > 0.0:
		flash = max(0.0, flash - delta * 1.8)
	if msg_time > 0.0:
		msg_time -= delta
		if msg_time <= 0.0:
			message = ""


static func compute_darkness(t: float) -> float:
	if t < 5.0:
		return 1.0
	if t < 7.0:
		return 1.0 - (t - 5.0) / 2.0
	if t < 17.0:
		return 0.0
	if t < 19.5:
		return (t - 17.0) / 2.5
	return 1.0


func clock_string() -> String:
	var hh := int(time_of_day)
	var mm := int((time_of_day - float(hh)) * 60.0)
	return "%02d:%02d" % [hh, mm]


## 镜头震动：转发给 Main，各系统不用自己找相机
func shake(v: float) -> void:
	if main != null:
		main.call("shake", v)


## 冲击变焦（爆炸、撞车那种"猛地一顶"）
func kick(v: float) -> void:
	if main != null:
		main.call("kick", v)


func toast(text: String, dur: float = 3.5) -> void:
	message = text
	msg_time = dur


func add_wanted(v: float) -> void:
	var before := int(wanted)
	wanted = min(5.0, wanted + v)
	if int(wanted) > before:
		Sfx.play("wanted", 2.0, 0.4)
		shake(0.18)


func hurt(v: float) -> void:
	if player_hp <= 0.0 or player == null:
		return
	player_hp = maxf(0.0, player_hp - v)
	flash = minf(1.0, flash + 0.5)
	Sfx.play("hurt", 1.0, 0.18)
	shake(0.28)
	if player_hp <= 0.0:
		player.set("alive", false)
		player.set("down_t", 3.0)
		Sfx.play("down", 4.0, 0.5)
		shake(0.9)
		toast("你被制服了…", 3.0)
