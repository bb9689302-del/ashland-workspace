class_name PartnerMicro
extends RefCounted
## S1-B #3 搭子自主微行为（LAW-1502 §1 · A-069-GLM §4）—— 纯表现层，不碰资源（禁自主采集/拾取/建造：本文件不调用 apply_interact / apply_pickup / place_campfire / apply_attack）。
## 触发门槛（gate_reason()=="" 才动）：无指令/无任务/无危机 + 松弛带内空闲（M_FOLLOW 且未收紧、keep_override<0、未在移动/回带、点地移动未开）；
##   危机 = EventV0 活动事件 / threat_touch 窗口 / ThreatAI 有 chase|windup 单元；任务 = 宏不是 M_FOLLOW / action_slot 动词非跟随。
## 节奏：间隔 8–20 s 随机、单次 2–4 s（读 s1_world_runtime.json::partner_micro）；行为池 pace（踱步 ≤1.5 m 不出带）/ turn_observe（朝玩家·营地·最近兴趣点）/ crouch（蹲看）/ scratch_head（挠头）。
## 驱动：权重 = base_weights × phase_mul[时段] × weather_mul[天气] × affinity_mul[好感档]，轮盘由种子化 RNG 抽（无固定轮播；种子不同/状态不同 → 序列不同）。
## 玩家 3 m 内 → 立即结束踱步并面向玩家（3 m 内不触发随机行为）。

const BEHAVIORS: Array = ["pace", "turn_observe", "crouch", "scratch_head"]

var partner: PartnerEntity = null
var tables: GameTables = null
var event_v0: EventV0 = null
var world: GameWorld = null
var threat_ai: ThreatAI = null

var seed_i: int = 20261223
var weather: String = "clear"
var affinity: float = 0.5
var rng: RandomNumberGenerator = null
var log_arr: Array = []

var cur_behavior: String = ""
var cur_t_left: float = 0.0
var cur_dur: float = 0.0
var cur_dir: Vector2 = Vector2.RIGHT
var cur_origin: Vector2 = Vector2.ZERO
var cur_target: String = ""
var cur_target_pos: Vector2 = Vector2.ZERO
var cur_moved_px: float = 0.0
var next_in_s: float = 0.0
var seq: int = 0
var near_player_facing: bool = false
var blocked_reason: String = ""

func configure(p_partner: PartnerEntity, p_tables: GameTables, p_ev0: EventV0, p_world: GameWorld, p_threat_ai: ThreatAI) -> void:
	partner = p_partner
	tables = p_tables
	event_v0 = p_ev0
	world = p_world
	threat_ai = p_threat_ai
	seed_i = tables.rt_int("partner_micro", "seed", int(GameTables.FALLBACK_RT_MICRO["seed"]))
	set_seed(seed_i)

func set_seed(s: int) -> void:
	seed_i = s
	rng = RandomNumberGenerator.new()
	rng.seed = s
	cur_behavior = ""
	cur_t_left = 0.0
	seq = 0
	_roll_next()

func _roll_next() -> void:
	var lo := _f("interval_min_s")
	var hi := maxf(lo, _f("interval_max_s"))
	next_in_s = rng.randf_range(lo, hi)

func _f(key: String) -> float:
	return tables.rt_num("partner_micro", key, float(GameTables.FALLBACK_RT_MICRO.get(key, 0.0)))

func phase() -> String:
	if event_v0 != null and is_instance_valid(event_v0):
		var dl := maxf(1.0, float(event_v0._day_len()))
		var tod := fmod(maxf(0.0, float(event_v0.time_s)), dl)
		var daylight := float(event_v0._daylight_s())
		if tod >= daylight:
			return "night"
		if tod >= daylight - float(event_v0._pre_warn_s()):
			return "dusk"
		return "day"
	return "day"

func affinity_bucket() -> String:
	if affinity < 0.34:
		return "low"
	if affinity < 0.67:
		return "mid"
	return "high"

## 当前状态签名（日志/证据用）
func state_sig() -> Dictionary:
	return {"phase": phase(), "weather": weather, "affinity": snappedf(affinity, 0.01), "affinity_bucket": affinity_bucket(), "seed": seed_i}

func is_active() -> bool:
	return cur_behavior != ""

## 触发门槛："" = 可触发；否则返回拦截原因
func gate_reason() -> String:
	if partner == null:
		return "no_partner"
	if not partner.micro_enabled:
		return "disabled"
	if partner.get_macro() != "M_FOLLOW":
		return "macro:" + partner.get_macro()
	if not partner.is_slack_following():
		return "not_slack_follow"
	if partner.point_move_active or partner._slack_returning:
		return "moving_or_task"
	if partner.is_moving and cur_behavior != "pace":
		return "moving_or_task"
	if partner.follow_target == null or not is_instance_valid(partner.follow_target):
		return "no_target"
	if event_v0 != null and is_instance_valid(event_v0):
		if not event_v0.active_event().is_empty():
			return "crisis_event"
		if event_v0.is_threat_touch_window():
			return "crisis_threat_touch"
	if threat_ai != null and is_instance_valid(threat_ai):
		for k in threat_ai.units.keys():
			var st := String((threat_ai.units[k] as Dictionary).get("state", ""))
			if st == "chase" or st == "windup":
				return "crisis_threat_ai"
	return ""

## 行为权重（种子化 RNG 之外的确定性部分）：base × 时段 × 天气 × 好感档
func weight_of(b: String) -> float:
	var w: float = tables.rt_map_num("partner_micro", "base_weights", b, 0.25)
	w *= tables.rt_map2_num("partner_micro", "phase_mul", phase(), b, 1.0)
	w *= tables.rt_map2_num("partner_micro", "weather_mul", weather, b, 1.0)
	w *= tables.rt_map2_num("partner_micro", "affinity_mul", affinity_bucket(), b, 1.0)
	return maxf(0.0, w)

func _pick_behavior() -> String:
	var tot := 0.0
	var ws: Array = []
	for b in BEHAVIORS:
		var w := weight_of(String(b))
		ws.append(w)
		tot += w
	if tot <= 0.0:
		return "turn_observe"
	var roll := rng.randf() * tot
	var acc := 0.0
	for i in BEHAVIORS.size():
		acc += float(ws[i])
		if roll <= acc:
			return String(BEHAVIORS[i])
	return String(BEHAVIORS[BEHAVIORS.size() - 1])

func tick(delta: float) -> void:
	if partner == null:
		return
	var why := gate_reason()
	blocked_reason = why
	if why != "":
		if cur_behavior != "":
			_end_behavior("gate_closed:" + why)
		return
	var player: Entity = partner.follow_target
	var near_px := _f("player_near_m") * EntityAPI.PX_PER_M
	var d_player: float = partner.pos.distance_to(player.pos) if player != null else 99999.0
	# 玩家 3 m 内 → 立即面向玩家（踱步收掉；3 m 内不触发随机行为）
	if d_player <= near_px and d_player > 0.01:
		if cur_behavior == "pace":
			_end_behavior("player_near")
		var want := (player.pos - partner.pos).normalized()
		var was_near := near_player_facing and partner.facing.normalized().dot(want) > 0.995
		partner.facing = want
		if not was_near:
			log_arr.append({"op": "face_player", "seq": seq, "t_ms": Time.get_ticks_msec(), "dist_m": snappedf(d_player / EntityAPI.PX_PER_M, 0.01), "state": state_sig()})
		near_player_facing = true
		return
	near_player_facing = false
	if cur_behavior == "":
		next_in_s -= delta
		if next_in_s > 0.0:
			return
		_start_behavior("")
		if cur_behavior == "":
			_roll_next()
			return
	else:
		cur_t_left -= delta
		_step_behavior(delta)
		if cur_behavior != "" and cur_t_left <= 0.0:
			_end_behavior("done")

## 测试/证据用：立刻开始指定行为（仍要过 gate）；返回是否开始
func force_behavior(b: String, dur_s: float = -1.0) -> bool:
	if partner == null or gate_reason() != "":
		return false
	return _start_behavior(b, dur_s)

func _start_behavior(force_b: String = "", force_dur: float = -1.0) -> bool:
	var b := force_b if force_b != "" else _pick_behavior()
	if not BEHAVIORS.has(b):
		b = "turn_observe"
	var lo := _f("duration_min_s")
	var hi := maxf(lo, _f("duration_max_s"))
	var dur := force_dur if force_dur > 0.0 else rng.randf_range(lo, hi)
	cur_behavior = b
	cur_dur = dur
	cur_t_left = dur
	cur_moved_px = 0.0
	cur_target = ""
	cur_origin = partner.pos
	if b == "pace":
		if not _pick_pace_dir():
			cur_behavior = ""
			_roll_next()
			return false
	elif b == "turn_observe":
		_pick_observe_target()
	seq += 1
	log_arr.append({"op": "start", "seq": seq, "t_ms": Time.get_ticks_msec(), "behavior": b, "dur_s": snappedf(dur, 0.01), "target": cur_target, "state": state_sig()})
	return true

func _pick_pace_dir() -> bool:
	var player: Entity = partner.follow_target
	var roam_px := _f("roam_max_m") * EntityAPI.PX_PER_M
	var band_px := partner.follow_free_radius_px() - _f("band_margin_px")
	for _i in 12:
		var ang := rng.randf_range(0.0, TAU)
		var dir := Vector2(cos(ang), sin(ang))
		var dest := partner.pos + dir * roam_px
		if player != null and dest.distance_to(player.pos) > band_px:
			continue
		if not _walkable(dest):
			continue
		cur_dir = dir
		return true
	return false

func _walkable(p: Vector2) -> bool:
	var api_p := EntityAPI.active()
	if api_p != null and api_p.map_v1_active():
		return api_p.walk_status_at(p) == EntityAPI.WALK_LAND
	var r := EntityAPI.PLAY_RECT
	return r.grow(-16.0).has_point(p)

func _nearest_interest() -> WorldObject:
	if world == null:
		return null
	var best: WorldObject = null
	var best_d := _f("interest_radius_m") * EntityAPI.PX_PER_M
	for k in world._objects.keys():
		var o: WorldObject = world._objects[k] as WorldObject
		if o == null or not is_instance_valid(o) or o.entity_kind != "resource":
			continue
		var d := partner.pos.distance_to(o.pos)
		if d <= best_d:
			best_d = d
			best = o
	return best

func _pick_observe_target() -> void:
	var player: Entity = partner.follow_target
	var camp: Vector2 = world.home_point if world != null else partner.pos
	var interest := _nearest_interest()
	var cands: Array = []
	if player != null:
		cands.append("player")
	if world != null:
		cands.append("camp")
	if interest != null:
		cands.append("interest:" + interest.id)
	if cands.is_empty():
		cur_target = ""
		return
	var pick: String = String(cands[rng.randi_range(0, cands.size() - 1)])
	cur_target = pick
	match pick:
		"player":
			cur_target_pos = player.pos
		"camp":
			cur_target_pos = camp
		_:
			cur_target_pos = interest.pos
	_face_point(cur_target_pos)

func _face_point(pt: Vector2) -> void:
	var v := pt - partner.pos
	if v.length_squared() > 0.01:
		partner.facing = v.normalized()

func _step_behavior(delta: float) -> void:
	match cur_behavior:
		"pace":
			var roam_px := _f("roam_max_m") * EntityAPI.PX_PER_M
			var speed: float = partner.speed_px_s() * _f("walk_speed_mul")
			var step: float = minf(speed * delta, roam_px - cur_moved_px)
			if step <= 0.0:
				_end_behavior("roam_limit")
				return
			var moved_from: Vector2 = partner.pos
			var next: Vector2 = moved_from + cur_dir * step
			var api_p := EntityAPI.active()
			if api_p != null and api_p.map_v1_active():
				# T-082 物理化（A-103-ENG）：pace 走搭子物理体 velocity + move_and_slide()，
				# 撞树/石/深水 mask bake 墙沿边滑；gate 已保证本帧 partner 主移动器不动（无双驱动）
				partner.velocity = cur_dir * (step / maxf(delta, 0.0001))
				partner.move_and_slide()
				partner.velocity = Vector2.ZERO
				next = partner.pos
			else:
				var r := EntityAPI.PLAY_RECT
				next = Vector2(clampf(next.x, r.position.x + 16.0, r.end.x - 16.0), clampf(next.y, r.position.y + 16.0, r.end.y - 16.0))
			# 不出带：距玩家 ≤ free_radius − 余量（越界即停，不回弹）
			var player: Entity = partner.follow_target
			var band_px: float = partner.follow_free_radius_px() - _f("band_margin_px")
			if player != null and next.distance_to(player.pos) > band_px:
				_end_behavior("band_limit")
				return
			cur_moved_px += moved_from.distance_to(next)
			partner.pos = next
			partner.facing = cur_dir
			partner.is_moving = true
			if cur_moved_px >= roam_px - 0.01:
				_end_behavior("roam_limit")
		"turn_observe":
			if cur_target == "player" and partner.follow_target != null and is_instance_valid(partner.follow_target):
				_face_point(partner.follow_target.pos)
		"crouch":
			pass
		"scratch_head":
			pass

func _end_behavior(why: String) -> void:
	if cur_behavior == "":
		return
	var b := cur_behavior
	cur_behavior = ""
	cur_t_left = 0.0
	if b == "pace" and partner != null:
		partner.is_moving = false
	log_arr.append({"op": "end", "seq": seq, "t_ms": Time.get_ticks_msec(), "behavior": b, "moved_px": snappedf(cur_moved_px, 0.01), "moved_m": snappedf(cur_moved_px / EntityAPI.PX_PER_M, 0.001), "why": why})
	_roll_next()

func get_state() -> Dictionary:
	return {"behavior": cur_behavior, "t_left": snappedf(cur_t_left, 0.01), "moved_px": snappedf(cur_moved_px, 0.01), "moved_m": snappedf(cur_moved_px / EntityAPI.PX_PER_M, 0.001),
		"next_in_s": snappedf(next_in_s, 0.01), "seq": seq, "target": cur_target, "blocked_reason": blocked_reason, "state": state_sig(), "enabled": partner.micro_enabled if partner != null else false}