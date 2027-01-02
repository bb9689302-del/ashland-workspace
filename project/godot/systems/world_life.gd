class_name WorldLife
extends Node
## S1-B 世界活性驱动器（LAW-1502 §1 批 S1-B #1/#2，工程侧）
##  ① 日时钟 → GameWorld.on_clock(day, time_s, day_len)：day 变更依次补跑黎明 day tick（再生排期 + ±30% 抖动），随后 update_regen(time_s) 复活到期节点；
##  ② 刷怪补充器节拍：每 s1_world_runtime.json::spawner.tick_interval_s 游戏秒 → ThreatAI.spawn_tick(now_ms, day, night, 屏幕中心, 半屏)。
## 开关：同 ThreatAI（真实运行默认开；`--script` 回归默认关，测试显式 set_enabled(true) / --with-status-tick 打开）。
## 时钟源：EventV0.time_s（ev0 表已载入即用，不看 ev0.enabled —— 测试可关 ev0 自动走时后手动设 ev0.time_s）；
##          ev0 无表 → 自身累加时钟；manual_clock=true → push_clock() 推时钟（测试快进，不依赖真实帧时间）。

const FALLBACK_DAY_LEN_S := 480.0
const FALLBACK_DAYLIGHT_S := 300.0

var tables: GameTables = null
var world: GameWorld = null
var api: EntityAPI = null
var player: Entity = null
var partner: Entity = null
var event_v0: EventV0 = null
var threat_ai: ThreatAI = null
## S1-D：夜袭调度（raid.normal_spawn_paused() 为真 → 夜袭预警/进行期间常规刷怪暂停，s1_raid.json::normal_spawn_paused_during_raid）
var raid = null
var enabled: bool = false
var manual_clock: bool = false
var manual_time_s: float = 0.0
var fallback_time_s: float = 0.0
var day: int = 1
var time_s: float = 0.0
var _prev_time_s: float = -1.0
var _since_spawn_s: float = 0.0
var _last_day_len: float = FALLBACK_DAY_LEN_S
var spawn_tick_count: int = 0
var life_log: Array = []

func configure(p_tables: GameTables, p_world: GameWorld, p_api: EntityAPI, p_player: Entity, p_partner: Entity, p_ev0: EventV0, p_threat_ai: ThreatAI) -> void:
	tables = p_tables
	world = p_world
	api = p_api
	player = p_player
	partner = p_partner
	event_v0 = p_ev0
	threat_ai = p_threat_ai
	_prev_time_s = -1.0
	_since_spawn_s = 0.0
	spawn_tick_count = 0
	life_log.clear()
	manual_clock = false
	manual_time_s = 0.0
	fallback_time_s = 0.0
	day = 1
	time_s = 0.0

func set_enabled(v: bool) -> void:
	enabled = v
	if world != null:
		world.regen_enabled = v

func _day_len() -> float:
	if event_v0 != null and is_instance_valid(event_v0) and not event_v0.cfg.is_empty():
		return maxf(1.0, float(event_v0._day_len()))
	return FALLBACK_DAY_LEN_S

func _daylight_s() -> float:
	if event_v0 != null and is_instance_valid(event_v0) and not event_v0.cfg.is_empty():
		return float(event_v0._daylight_s())
	return FALLBACK_DAYLIGHT_S

## 游戏内“时段”标签（搭子微行为状态输入 + 日志）：day / dusk / night
func phase_of(t_s: float) -> String:
	var dl := _day_len()
	var tod := fmod(maxf(0.0, t_s), dl)
	if tod >= _daylight_s():
		return "night"
	if tod >= _daylight_s() - _pre_warn_s():
		return "dusk"
	return "day"

func _pre_warn_s() -> float:
	if event_v0 != null and is_instance_valid(event_v0) and not event_v0.cfg.is_empty():
		return float(event_v0._pre_warn_s())
	return 60.0

## 测试快进：手动推时钟（manual_clock=true 时 _process 读 manual_time_s）
func push_clock(t_s: float, delta_for_spawn: float = 0.0) -> void:
	manual_clock = true
	manual_time_s = t_s
	_tick(t_s, delta_for_spawn)

func _process(delta: float) -> void:
	if not enabled:
		return
	var t_s := 0.0
	if manual_clock:
		t_s = manual_time_s
	elif event_v0 != null and is_instance_valid(event_v0) and not event_v0.cfg.is_empty():
		t_s = float(event_v0.time_s)
	else:
		fallback_time_s += delta
		t_s = fallback_time_s
	_tick(t_s, delta)

func _tick(t_s: float, delta: float) -> void:
	var dl := _day_len()
	_last_day_len = dl
	var d := int(floor(maxf(0.0, t_s) / dl)) + 1
	if d != day:
		life_log.append({"op": "day", "t_ms": Time.get_ticks_msec(), "day_from": day, "day_to": d, "time_s": snappedf(t_s, 0.01)})
	day = d
	time_s = t_s
	if world != null:
		world.on_clock(d, t_s, dl)
	# 补充器节拍（按游戏时钟差累计；时钟回退/手动跳变时按 delta 兜底）
	var adv: float = (t_s - _prev_time_s) if (_prev_time_s >= 0.0 and t_s >= _prev_time_s) else delta
	_prev_time_s = t_s
	_since_spawn_s += maxf(0.0, adv)
	var interval := _spawn_interval_s()
	if _since_spawn_s >= interval and threat_ai != null and is_instance_valid(threat_ai) and threat_ai.enabled:
		_since_spawn_s = 0.0
		run_spawn_tick()

func _spawn_interval_s() -> float:
	var iv := 10.0
	if tables != null:
		iv = tables.rt_num("spawner", "tick_interval_s", GameTables.FALLBACK_RT_SPAWNER_TICK)
	return maxf(0.1, iv)

## 屏幕范围（世界像素）：视口尺寸 / 相机 zoom 的一半；中心 = 玩家（map_v1 相机跟玩家并 clamp，近似够 gate 用）
func screen_view() -> Dictionary:
	var vp := Vector2(1280.0, 720.0)
	if is_inside_tree():
		vp = get_viewport().get_visible_rect().size
	var z := 1.0
	if tables != null:
		z = maxf(0.1, tables.map_camera_zoom())
	var half := vp * 0.5 / z
	var center := Vector2.ZERO
	if player != null and is_instance_valid(player):
		center = player.pos
	return {"center": center, "half": half}

## 一次补充尝试（外部/测试可直接调）；返回 ThreatAI.spawn_tick 的 {ok, reason, ...}
func run_spawn_tick(now_ms: int = -1) -> Dictionary:
	if threat_ai == null or not is_instance_valid(threat_ai):
		return {"ok": false, "reason": "no_threat_ai"}
	# S1-D：夜袭预警/进行期间常规刷怪暂停（读 s1_raid.json::normal_spawn_paused_during_raid；raid 未接线 → 不暂停）
	if raid != null and is_instance_valid(raid) and raid.normal_spawn_paused():
		life_log.append({"op": "spawn_paused_raid", "t_ms": Time.get_ticks_msec(), "day": day, "time_s": snappedf(time_s, 0.01), "raid_state": String(raid.state)})
		return {"ok": false, "reason": "raid_active"}
	var dl := _day_len()
	var tod := fmod(maxf(0.0, time_s), dl)
	var night := tod >= _daylight_s()
	var sv := screen_view()
	var r := threat_ai.spawn_tick(now_ms if now_ms >= 0 else Time.get_ticks_msec(), day, night, sv["center"] as Vector2, sv["half"] as Vector2)
	spawn_tick_count += 1
	return r

func snapshot() -> Dictionary:
	return {"enabled": enabled, "day": day, "time_s": snappedf(time_s, 0.01), "phase": phase_of(time_s), "spawn_tick_count": spawn_tick_count,
		"regen_enabled": world.regen_enabled if world != null else false, "pending_regen": world.pending_regen().size() if world != null else 0,
		"life_log": life_log.duplicate(true)}