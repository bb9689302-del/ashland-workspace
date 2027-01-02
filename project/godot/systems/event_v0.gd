class_name EventV0
extends Node
## S0 WP6 · D11 危机事件 v0（0 Token / L0 反射：不进模型、不过网关）+ D10 肌肉层抢占触发 + L0 输入回应
##
## 只监听 4 类：hurt / hp_low / threat_touch / nightfall（阈值/冷却/反射动作读 project/config/event_v0.json）
##   触发条件：hurt = 玩家 hp 单帧净减少 ≥ min_hp_drop（冷却 5 s 去抖）
##             hp_low = hp ≤ 30 进入低血态一次，hp > 50 才复位可再触发（优先级最高）
##             threat_touch = 任一 threat 与玩家距离 ≤ 1.2 m（持续接触只报 1 次；脱离 >1.8 m 且冷却 5 s 后才可再触发）
##             nightfall = 游戏日计时到 240 s（天黑前 60 s）每游戏日一次
##   反射动作：hurt/hp_low → 收拢到玩家 1.2 m（收紧 keep）+ 正对玩家 + 气泡喊话
##             threat_touch → 立刻迎战（M_ATTACK 锁定贴身腐犬 keep 1.6 m）
##             nightfall → 提醒回营（M_RETURN 朝 home_point 起步）
##   气泡：FallbackPool.say(scene) 取 pool_sentences.json 对应场景原句（dedup_window 去重）
##   抢占（D10）：触发即 MacroRunner.preempt_by_event(evt)（当前作业 interrupt + pending 全丢弃）+ ModelGateway.note_preempt(evt)
##             （epoch+1：事件前提交、事件后才回来的旧回包一律作废，不复燃）
##   结束：气泡时长到（threat_touch 等威胁脱离/死亡）→ 回安全默认 M_FOLLOW（event_v0.json::reflex.end_macro）
##   framework_log：evt=<hurt|hp_low|threat_touch|nightfall> actor=partner target=<player_01|threat_id|home_point>
##                  src=rule tok_in=0 tok_out=0 lat_ms=<检测→反应 实测 ms> result=ok（被同帧更高优先级抢占者 result=interrupt）
##
## 另：L0 输入回应（notify：input_map.command_executed）——玩家任一有效输入 → 搭子转向输入焦点（朝向变化即「转向」可见反应）；
## 已朝焦点转不动（如再次点选「跟随」）→ 用池中 idle 短句气泡应一声（input_ack），保证任一有效输入 ≤200 ms 有可见变化。

signal event_fired(rec: Dictionary)
signal event_ended(rec: Dictionary)
signal input_acked(rec: Dictionary)

const EVENTS: Array = ["hurt", "hp_low", "threat_touch", "nightfall"]
const CFG_NAME := "event_v0.json"

var gateway: Node = null
var runner: MacroRunner = null
var pool: FallbackPool = null
var partner: PartnerEntity = null
var player: Entity = null
var api: EntityAPI = null
var world: GameWorld = null
var log_writer: FrameworkLogWriter = null
var project_dir: String = ""
## WP9 批 3 · F-10：nightfall 三结束条件之一「点燃火源」= input_layer.is_torch_held()（选中即持握）
var input_layer: InputMapLayer = null

var enabled: bool = true
var auto_time: bool = true
var time_s: float = 0.0
var day_index: int = 1
var cfg: Dictionary = {}
var parse_errors: Array = []

var event_log: Array = []          # 触发记录（含被抢占者）：{evt, result, target, at_ms, detect_us, lat_ms, sentence, preempted_by, reflex, priority}
var end_log: Array = []            # 结束记录：{evt, fired_ms, ended_ms, duration_ms, end_macro, reason}
var input_ack_log: Array = []      # L0 输入回应记录（WP9 批 3 · F-09：含 verdict=new/refresh/supersede + 反应判据）
var nightfall_interrupt_log: Array = []  # WP9 批 3 · F-10：nightfall 期内被玩家输入打断记录（一次）
var row_mirror: Array = []         # 本节点写出的 evt=<四类> 行镜像
var preempt_summary_log: Array = []  # 每次抢占（传给 MacroRunner.preempt_by_event 的返回摘要）
var _ack_last: Dictionary = {}     # F-09：同款指令 800 ms 合并窗状态 {kind, target, t_ms, seq}

var _hp_prev: float = 100.0
var _low_hp_active: bool = false
var _last_fire_ms: Dictionary = {}
var _nightfall_day: int = 0
var _touch_active: bool = false
var _active: Dictionary = {}
var _home_pos: Vector2 = Vector2(520.0, 548.0)

# ================================================================== 装配 / 配置

func configure(p_gateway: Node, p_runner: MacroRunner, p_pool: FallbackPool, p_partner: PartnerEntity, p_player: Entity, p_api: EntityAPI, p_world: GameWorld, p_log: FrameworkLogWriter, p_project_dir: String = "") -> bool:
	gateway = p_gateway
	runner = p_runner
	pool = p_pool
	partner = p_partner
	player = p_player
	api = p_api
	world = p_world
	log_writer = p_log
	project_dir = p_project_dir if p_project_dir != "" else ProcManager.default_project_dir()
	parse_errors.clear()
	cfg = {}
	var path := project_dir.path_join("config").path_join(CFG_NAME)
	if not FileAccess.file_exists(path):
		parse_errors.append("%s 不存在：%s" % [CFG_NAME, path])
	else:
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if typeof(v) != TYPE_DICTIONARY:
			parse_errors.append("%s 不是 JSON 对象" % CFG_NAME)
		else:
			cfg = v
	# 必需节校验
	for sec in ["day_cycle", "events", "reflex"]:
		if typeof(cfg.get(sec, null)) != TYPE_DICTIONARY:
			parse_errors.append("%s 缺 %s 节" % [CFG_NAME, sec])
	if typeof(cfg.get("reflex", null)) == TYPE_DICTIONARY:
		var rx: Dictionary = cfg["reflex"]
		for e in EVENTS:
			if typeof(rx.get(e, null)) != TYPE_DICTIONARY:
				parse_errors.append("%s::reflex 缺 %s" % [CFG_NAME, e])
				continue
			var m := String((rx[e] as Dictionary).get("macro", ""))
			if runner != null and not runner.macro_names().has(m):
				parse_errors.append("%s::reflex.%s.macro=%s 不在 macros.json 六宏内" % [CFG_NAME, e, m])
		var em := String(rx.get("end_macro", "M_FOLLOW"))
		if runner != null and not runner.macro_names().has(em):
			parse_errors.append("%s::reflex.end_macro=%s 不在 macros.json 六宏内" % [CFG_NAME, em])
	if typeof(cfg.get("events", null)) == TYPE_DICTIONARY:
		for e2 in EVENTS:
			if typeof((cfg["events"] as Dictionary).get(e2, null)) != TYPE_DICTIONARY:
				parse_errors.append("%s::events 缺 %s" % [CFG_NAME, e2])
	# 归位
	_hp_prev = float(player.state.get("hp", 100.0)) if player != null else 100.0
	_low_hp_active = false
	_last_fire_ms.clear()
	_nightfall_day = 0
	_touch_active = false
	_active = {}
	event_log.clear()
	end_log.clear()
	input_ack_log.clear()
	nightfall_interrupt_log.clear()
	_ack_last = {}
	row_mirror.clear()
	preempt_summary_log.clear()
	time_s = 0.0
	day_index = 1
	if world != null and is_instance_valid(world):
		_home_pos = world.home()
	if gateway != null and gateway.has_method("gate") and gateway.gate != null:
		var va: Dictionary = gateway.gate.cfg.get("virtual_anchors", {})
		if va.has("home_point") and typeof(va["home_point"]) == TYPE_DICTIONARY:
			var arr: Array = (va["home_point"] as Dictionary).get("pos", [520.0, 548.0])
			_home_pos = Vector2(float(arr[0]), float(arr[1]))
	# MAP1：map_v1 档回营点以 s0_map.json::anchors.camp 为唯一真源
	if world != null and is_instance_valid(world) and GameTables.map_profile_name() == GameTables.MAP_PROFILE_V1:
		_home_pos = world.home()
	return parse_errors.is_empty()

func set_enabled(v: bool) -> void:
	enabled = v

func _day_len() -> float:
	# 调校面板覆写（日长，只写内存/user://，不改表）
	var _tun := TuningOverrides.num("s0_event.day_cycle.day_length_s")
	if not is_nan(_tun):
		return maxf(1.0, _tun)
	return maxf(1.0, float((cfg.get("day_cycle", {}) as Dictionary).get("day_length_s", 480.0)))

func _daylight_s() -> float:
	# 调校面板覆写（白天时长/时段划分，不改表）
	var _tun := TuningOverrides.num("s0_event.day_cycle.daylight_s")
	if not is_nan(_tun):
		return _tun
	return float((cfg.get("day_cycle", {}) as Dictionary).get("daylight_s", 300.0))

func _pre_warn_s() -> float:
	return float((cfg.get("day_cycle", {}) as Dictionary).get("pre_warn_s", 60.0))

func _ev(name: String) -> Dictionary:
	return ((cfg.get("events", {}) as Dictionary).get(name, {}) as Dictionary)

func _rx(name: String) -> Dictionary:
	return ((cfg.get("reflex", {}) as Dictionary).get(name, {}) as Dictionary)

func _priority() -> Array:
	return ((cfg.get("reflex", {}) as Dictionary).get("priority", ["hp_low", "threat_touch", "hurt", "nightfall"]) as Array)

func _bubble_ms(evt: String) -> int:
	var bm: Dictionary = (cfg.get("reflex", {}) as Dictionary).get("bubble_ms", {})
	return maxi(200, int(bm.get(evt, 1800)))

func time_of_day() -> float:
	return fmod(maxf(0.0, time_s), _day_len())

# ================================================================== 主循环

func _process(delta: float) -> void:
	if not enabled or cfg.is_empty():
		return
	if auto_time:
		time_s += delta
	var di := int(floor(maxf(0.0, time_s) / _day_len())) + 1
	if di != day_index:
		day_index = di
	var now := Time.get_ticks_msec()
	# 1) 激活事件结束判定
	if not _active.is_empty():
		_maybe_end_active(now)
	# 2) 检测（usec 起点 = 触发检测时刻；lat_ms = 检测→反应 实测）
	var us0 := Time.get_ticks_usec()
	var triggered: Array = []
	var hp := float(player.state.get("hp", 100.0)) if player != null else 100.0
	# hp_low 复位
	var low_thr := float(_ev("hp_low").get("threshold", 30.0))
	var low_reset := float(_ev("hp_low").get("reset_above", 50.0))
	if _low_hp_active and hp > low_reset:
		_low_hp_active = false
	# hurt：hp 单帧净减少 ≥ min_hp_drop
	if hp <= _hp_prev - float(_ev("hurt").get("min_hp_drop", 1.0)):
		if now - int(_last_fire_ms.get("hurt", -999999)) >= int(round(float(_ev("hurt").get("cooldown_s", 5.0)) * 1000.0)):
			triggered.append({"evt": "hurt", "target": (String(player.id) if player != null else "player_01")})
	_hp_prev = hp
	# hp_low：进入低血态一次
	if hp <= low_thr and not _low_hp_active:
		triggered.append({"evt": "hp_low", "target": (String(player.id) if player != null else "player_01")})
	# threat_touch：任一 threat 与玩家距离 ≤ radius_m（持续接触不刷屏）
	var tcfg := _ev("threat_touch")
	var rad_px := float(tcfg.get("radius_m", 1.2)) * EntityAPI.PX_PER_M
	var th: Entity = _nearest_threat_to_player(rad_px)
	if th == null:
		_touch_active = false
	elif not _touch_active:
		if now - int(_last_fire_ms.get("threat_touch", -999999)) >= int(round(float(tcfg.get("cooldown_s", 5.0)) * 1000.0)):
			triggered.append({"evt": "threat_touch", "target": String(th.id), "threat": th})
	# nightfall：天黑前 pre_warn_s 触发一次 / 每游戏日
	var tod := time_of_day()
	var warn_at := _daylight_s() - _pre_warn_s()
	if tod >= warn_at and _nightfall_day != day_index:
		triggered.append({"evt": "nightfall", "target": "home_point"})
	if triggered.is_empty():
		return
	# 3) 同帧多事件：按 priority（高→低）裁决，最高者得气泡+反射，其余记 interrupt（被抢占）
	var pr: Array = _priority()
	var best_idx := 0
	var best_rank := 99
	for i in triggered.size():
		var rk := pr.find(String((triggered[i] as Dictionary).get("evt", "")))
		if rk < 0:
			rk = 99
		if rk < best_rank:
			best_rank = rk
			best_idx = i
	var winner: Dictionary = triggered[best_idx]
	for i in triggered.size():
		if i == best_idx:
			continue
		_preempt_loser(String((triggered[i] as Dictionary).get("evt", "")), winner, now, us0)
	_fire(winner, now, us0)

func _mark_state(evt: String, now: int) -> void:
	_last_fire_ms[evt] = now
	match evt:
		"hp_low":
			_low_hp_active = true
		"nightfall":
			_nightfall_day = day_index
		"threat_touch":
			_touch_active = true

## 同帧被更高优先级事件抢占的次事件：状态照记（去抖/每日本一次），日志记 result=interrupt
func _preempt_loser(evt: String, winner: Dictionary, now: int, us0: int) -> void:
	_mark_state(evt, now)
	var lat_ms := int(round(float(Time.get_ticks_usec() - us0) / 1000.0))
	var wtarget := String(winner.get("target", ""))
	var rec := {
		"ts": FrameworkLogWriter.now_iso8601(), "t_ms": now, "evt": evt, "result": "interrupt",
		"target": wtarget, "lat_ms": lat_ms, "sentence": "",
		"preempted_by": String(winner.get("evt", "")), "reflex": {}, "priority_preempt": true,
	}
	if log_writer != null and is_instance_valid(log_writer):
		log_writer.write_row(evt, "partner", wtarget, "rule", 0, 0, lat_ms, "interrupt")
	row_mirror.append({"ts": String(rec["ts"]), "evt": evt, "actor": "partner", "target": wtarget, "src": "rule", "tok_in": 0, "tok_out": 0, "lat_ms": lat_ms, "result": "interrupt"})
	event_log.append(rec)

func _fire(item: Dictionary, now: int, us0: int) -> void:
	var evt := String(item.get("evt", ""))
	var target := String(item.get("target", ""))
	_mark_state(evt, now)
	# 旧事件未结束就被新事件顶掉 → 记 end（preempted）
	if not _active.is_empty():
		_close_active(now, "preempted_by:%s" % evt)
	# ① 气泡文案 = pool_sentences.json 对应场景原句
	var sentence := ""
	if pool != null and is_instance_valid(pool):
		sentence = pool.say(evt, "event:%s" % evt)
	# ② D10 抢占：当前宏/推理包立即作废、旧 pending 丢弃不补执行；网关 epoch+1（旧回包不复燃）
	var pre: Dictionary = {}
	if runner != null and is_instance_valid(runner):
		pre = runner.preempt_by_event(evt, now)
		preempt_summary_log.append(pre)
	if gateway != null and is_instance_valid(gateway) and gateway.has_method("note_preempt"):
		gateway.note_preempt(evt)
	# ③ 反射动作（先转身/换宏，再挂气泡 → 同一帧内全部可见）
	var reflex := _apply_reflex(evt, item, now)
	# ④ 气泡
	var bms := _bubble_ms(evt)
	if partner != null and is_instance_valid(partner):
		partner.set_bubble(sentence, bms, "event:%s" % evt)
	# ⑤ 实测毫秒（检测→反应完成）
	var lat_ms := int(round(float(Time.get_ticks_usec() - us0) / 1000.0))
	# ⑥ framework_log
	if log_writer != null and is_instance_valid(log_writer):
		log_writer.write_row(evt, "partner", target, "rule", 0, 0, lat_ms, "ok")
	row_mirror.append({"ts": FrameworkLogWriter.now_iso8601(), "evt": evt, "actor": "partner", "target": target, "src": "rule", "tok_in": 0, "tok_out": 0, "lat_ms": lat_ms, "result": "ok"})
	var rec := {
		"ts": FrameworkLogWriter.now_iso8601(), "t_ms": now, "evt": evt, "result": "ok", "target": target,
		"lat_ms": lat_ms, "sentence": sentence, "bubble_ms": bms, "reflex": reflex, "priority_preempt": false,
		"day": day_index, "tod": snappedf(time_of_day(), 0.01),
		"preempt": {"interrupted_job": pre.get("interrupted_job", {}), "dropped_pending": pre.get("dropped_pending", [])},
	}
	event_log.append(rec)
	_active = {"evt": evt, "scene": evt, "sentence": sentence, "target": target, "fired_ms": now, "until_ms": now + bms,
		"force_end_ms": now + 8000, "reflex": reflex, "threat": item.get("threat", null)}
	event_fired.emit(rec)

func _apply_reflex(evt: String, item: Dictionary, now: int) -> Dictionary:
	var rx: Dictionary = _rx(evt)
	var macro_name := String(rx.get("macro", "M_FOLLOW"))
	var keep_px := float(rx.get("keep_m", 1.2)) * EntityAPI.PX_PER_M
	var out := {"macro": macro_name, "keep_px": keep_px, "facing": Vector2.ZERO, "keep_override_set": false, "target_pos": Vector2.ZERO, "pos_before": (partner.pos if partner != null else Vector2.ZERO)}
	if partner == null:
		return out
	match evt:
		"hurt", "hp_low":
			partner.set_keep_override_px(keep_px)
			out["keep_override_set"] = true
			partner.set_macro("M_FOLLOW")
			if player != null and is_instance_valid(player):
				var d := player.pos - partner.pos
				if d.length() > 0.5:
					partner.facing = d.normalized()
					out["facing"] = partner.facing
				out["target_pos"] = player.pos
		"threat_touch":
			var th: Entity = item.get("threat", null)
			partner.set_keep_override_px(-1.0)
			if th != null and is_instance_valid(th):
				partner.set_attack_target(th, keep_px)
				partner.facing = (th.pos - partner.pos).normalized() if th.pos.distance_to(partner.pos) > 0.5 else partner.facing
				out["facing"] = partner.facing
				out["target_pos"] = th.pos
				out["target"] = String(th.id)
		"nightfall":
			partner.set_keep_override_px(-1.0)
			partner.set_macro(macro_name, _home_pos, true, keep_px)
			partner.macro_retarget(_home_pos, keep_px)
			var dh := _home_pos - partner.pos
			if dh.length() > 0.5:
				partner.facing = dh.normalized()
				out["facing"] = partner.facing
			out["target_pos"] = _home_pos
	partner.queue_redraw()
	out["pos_after_reflex"] = partner.pos
	return out

func _maybe_end_active(now: int) -> void:
	var evt := String(_active.get("evt", ""))
	var until_ms := int(_active.get("until_ms", 0))
	if evt == "threat_touch":
		var th: Variant = _active.get("threat", null)
		var rel_px := float(_ev("threat_touch").get("radius_m", 1.2)) * float(_ev("threat_touch").get("release_radius_mult", 1.5)) * EntityAPI.PX_PER_M
		var touching := th != null and is_instance_valid(th) and player != null and (th as Entity).pos.distance_to(player.pos) <= rel_px
		if not touching and now >= until_ms:
			_close_active(now, "threat_released")
		elif now >= int(_active.get("force_end_ms", now + 8000)):
			_close_active(now, "max_hold")
		return
	# WP9 批 3 · F-10 修订（event_v0.json::events.nightfall）：event_end 三条件先到 —— daylight_landed / fire_lit / home_3m；
	# 气泡到期（bubble_expired）不再结束 nightfall；期内提醒一次 + M_RETURN 一次，可被玩家任意输入打断（reflex 让位，事件续到三条件之一）
	if evt == "nightfall":
		if time_of_day() >= _daylight_s():
			_close_active(now, "daylight_landed")
			return
		if _nightfall_fire_lit():
			_close_active(now, "fire_lit")
			return
		var hr_px := float(_ev("nightfall").get("home_radius_m", 3.0)) * EntityAPI.PX_PER_M
		if player != null and is_instance_valid(player) and player.pos.distance_to(_home_pos) <= hr_px:
			_close_active(now, "home_3m")
			return
		return
	if now >= until_ms:
		_close_active(now, "bubble_expired")

## F-10 · 点燃火源：任一已点燃营火（放置即点燃）或 快捷栏选中火把（选中即持握）
func _nightfall_fire_lit() -> bool:
	if world != null and is_instance_valid(world) and world.lit_campfire_count() > 0:
		return true
	if input_layer != null and is_instance_valid(input_layer) and input_layer.is_torch_held():
		return true
	return false

func _close_active(now: int, reason: String) -> void:
	if _active.is_empty():
		return
	var a := _active
	_active = {}
	var end_macro := String((cfg.get("reflex", {}) as Dictionary).get("end_macro", "M_FOLLOW"))
	var reflex: Dictionary = a.get("reflex", {})
	if partner != null and is_instance_valid(partner):
		if bool(reflex.get("keep_override_set", false)):
			partner.set_keep_override_px(-1.0)
		# 回安全默认（写死宏 end_macro）：若已有新宏作业在跑（事件后新包）则让位给它
		var busy := runner != null and runner.active_job_intent() != ""
		if not busy:
			partner.set_macro(end_macro)
	var rec := {"evt": String(a.get("evt", "")), "fired_ms": int(a.get("fired_ms", 0)), "ended_ms": now,
		"duration_ms": now - int(a.get("fired_ms", now)), "end_macro": end_macro, "reason": reason}
	end_log.append(rec)
	event_ended.emit(rec)

func _nearest_threat_to_player(radius_px: float) -> Entity:
	if api == null or player == null:
		return null
	var best: Entity = null
	var best_d := radius_px
	for e in api.all():
		if e == null or not is_instance_valid(e) or e.entity_kind != "threat":
			continue
		var d := e.pos.distance_to(player.pos)
		if d <= best_d:
			best = e
			best_d = d
	return best

# ================================================================== L0 输入回应（转向输入焦点）

## 接 input_map.command_executed：玩家任一有效输入 → 搭子转向输入焦点（朝向变化 = 「转向」可见反应）
func note_input(cmd: Dictionary) -> void:
	if not enabled or partner == null or not is_instance_valid(partner):
		return
	var now := Time.get_ticks_msec()
	var focus := Vector2.INF
	var tid := String(cmd.get("target", ""))
	if tid != "" and api != null:
		var e: Entity = api.get_entity(tid)
		if e != null and is_instance_valid(e):
			focus = e.pos
	# WP7：F 指向地面（cmd 带 point、无 target）→ 焦点 = 该地面点（不退回玩家，避免把搭子从指向点转开）
	if focus == Vector2.INF and typeof(cmd.get("point", null)) == TYPE_VECTOR2:
		focus = cmd["point"]
	if focus == Vector2.INF and player != null and is_instance_valid(player):
		focus = player.pos
	if focus == Vector2.INF:
		return
	var d := focus - partner.pos
	if d.length() < 1.0:
		return
	var dir := d.normalized()
	var dot_before := partner.facing.normalized().dot(dir) if partner.facing.length() > 0.001 else -2.0
	var turned := 1.0 - dot_before > 0.0005
	if turned:
		partner.facing = dir
		partner.queue_redraw()
	# WP9 批 3 · F-10：nightfall 期内玩家任意有效输入 → 打断一次（reflex 的 M_RETURN 让位回默认宏；事件本身续到三条件之一）
	if not _active.is_empty() and String(_active.get("evt", "")) == "nightfall" and not bool(_active.get("interrupted", false)):
		_active["interrupted"] = true
		_active["interrupted_ms"] = now
		var em := String((cfg.get("reflex", {}) as Dictionary).get("end_macro", "M_FOLLOW"))
		var runner_busy := runner != null and runner.active_job_intent() != ""
		var macro_after := partner.get_macro()
		if not runner_busy and partner.get_macro() == "M_RETURN":
			partner.set_macro(em)
			macro_after = partner.get_macro()
		nightfall_interrupt_log.append({"ts": FrameworkLogWriter.now_iso8601(), "t_ms": now, "kind": String(cmd.get("kind", "")), "target": tid, "interrupted_by": "player_input", "macro_after": macro_after})
	# WP9 批 3 · F-09：L0 ack —— 顶替 + 叠发（不再有「已朝向 + 上一气泡未到期 → 无新可见反应」的死角）：
	#   ① 同款指令（kind+target）ack_merge_ms(800) 合并窗内 → 反应层刷新（同一 ack 气泡续计时 / 被盖住则补发一句），不新起句；
	#   ② 不同款 / 窗外 → 新句顶替（覆盖事件/兜底气泡也顶，记录 superseded_source/superseded_text）。
	#   合并窗只作用于本反应层：游戏动作已在 InputLayer 同帧零延迟执行，不在此路径上。
	var fb_cfg: Dictionary = cfg.get("fallback", {}) as Dictionary
	var ack_ms := int(fb_cfg.get("ack_bubble_ms", 900))
	var merge_ms := int(fb_cfg.get("ack_merge_ms", 800))
	var kind := String(cmd.get("kind", ""))
	var seq := input_ack_log.size() + 1
	var prev_override := partner.bubble_is_override()
	var prev_src := partner.bubble_source if prev_override else ""
	var prev_text := partner.bubble_text if prev_override else ""
	var same := not _ack_last.is_empty() and String(_ack_last.get("kind", "")) == kind and String(_ack_last.get("target", "")) == tid and (now - int(_ack_last.get("t_ms", -999999))) <= merge_ms
	var verdict := ""
	var ack_text := ""
	var refreshed := false
	var superseded_source := ""
	var superseded_text := ""
	# WP9 批 3 回归修：本次输入同一次派发内「通路自带」的可见气泡 —— G 吹哨（ai_ops.whistle_recall → source「whistle:<scene>」）、
	#   力竭拒单给原因（MacroRunner → source「stamina_exhausted」）—— 判据 = partner.bubble_log 末条与本次输入同一毫秒级（≤2 ms）。
	#   → 该次输入已有专属气泡（cause/吹哨句），L0 ack 不再用 idle 句顶替它（verdict="path_bubble"；不改气泡、不续时）。
	#   判据 = 气泡 source 属「通路自带」白名单（whistle:<scene> / stamina_exhausted）且 partner.bubble_log 末条与本次输入同一毫秒级（≤2 ms）。
	#   （不用纯时间判据：测试/事件在输入前 1 帧设的 event:test 气泡也会落在 ≤2 ms 内，必须按 source 白名单区分）
	#   → 该次输入已有专属气泡（cause/吹哨句），L0 ack 不再用 idle 句顶替它（verdict="path_bubble"；不改气泡、不续时）。
	var cmd_bubble := false
	#   WP9.5：吹哨软召回拒绝气泡 source「whistle_reject:<reason>」同属通路自带气泡（含原因句），ack 不顶替。
	if prev_override and (prev_src.begins_with("whistle:") or prev_src.begins_with("whistle_reject:") or prev_src == "stamina_exhausted") and not partner.bubble_log.is_empty():
		var tail_b: Dictionary = partner.bubble_log[partner.bubble_log.size() - 1]
		cmd_bubble = String(tail_b.get("source", "")) == prev_src and absi(int(tail_b.get("t_ms", -999999)) - now) <= 2
	var path_bubble := cmd_bubble
	if path_bubble:
		verdict = "path_bubble"
		ack_text = prev_text
	elif same:
		verdict = "refresh"
		if prev_override and prev_src == "input_ack":
			# 同款合并：不新起句，刷新当前 ack 气泡计时（反应层合并窗的唯一作用点）
			partner.set_bubble(prev_text, ack_ms, "input_ack")
			refreshed = true
			ack_text = prev_text
	else:
		verdict = "supersede" if prev_override else "new"
		if prev_override:
			superseded_source = prev_src
			superseded_text = prev_text
	if not refreshed and not path_bubble:
		if pool != null and is_instance_valid(pool):
			ack_text = pool.say("idle", "input_ack")
		if ack_text != "":
			partner.set_bubble(ack_text, ack_ms, "input_ack")
			if same and prev_override and prev_src != "input_ack":
				# 合并窗内但上一气泡被事件/兜底盖住 → 新句顶替，记为 supersede
				verdict = "supersede"
				superseded_source = prev_src
				superseded_text = prev_text
	_ack_last = {"kind": kind, "target": tid, "t_ms": now, "seq": seq}
	var reaction := "turn" if turned else ("path_bubble" if verdict == "path_bubble" else ("bubble_refresh" if refreshed else ("bubble_supersede" if verdict == "supersede" else "bubble_new")))
	input_ack_log.append({
		"ts": FrameworkLogWriter.now_iso8601(), "t_ms": now, "seq": seq, "kind": kind, "target": tid, "macro": partner.get_macro(),
		"turned": turned, "dot_before": snappedf(dot_before, 0.001), "focus": [snappedf(focus.x, 0.1), snappedf(focus.y, 0.1)],
		"ack_text": ack_text, "verdict": verdict, "same_window": same, "bubble_refreshed": refreshed,
		"superseded_source": superseded_source, "superseded_text": superseded_text,
		"reaction": reaction, "visible": true, "visible_kind": ("turn" if turned else "bubble"),
	})
	input_acked.emit(input_ack_log[input_ack_log.size() - 1])

## D13a：聊天提交瞬间的 L0 立回记账（气泡/转向/歪头已由 FallbackPool.ack_chat 完成；这里只写 input_ack_log，不再另发气泡 → 同拍只一条 ack）
## info = FallbackPool.ack_chat() 返回 {sentence, turned, dot_before, focus}；verdict 沿用 F-09 口径：同款 chat 800 ms 合并窗内=new→refresh
func log_chat_ack(info: Dictionary) -> Dictionary:
	if partner == null or not is_instance_valid(partner):
		return {}
	var now := Time.get_ticks_msec()
	var fb_cfg: Dictionary = cfg.get("fallback", {}) as Dictionary
	var merge_ms := int(fb_cfg.get("ack_merge_ms", 800))
	var seq := input_ack_log.size() + 1
	var ack_text := String(info.get("sentence", ""))
	if ack_text == "" and partner.bubble_is_override():
		ack_text = String(partner.bubble_text)
	var turned := bool(info.get("turned", false))
	var same := false
	if not _ack_last.is_empty() and String(_ack_last.get("kind", "")) == "chat":
		same = (now - int(_ack_last.get("t_ms", 0))) <= merge_ms
	var verdict := "refresh" if same else "new"
	var reaction := "turn" if turned else ("bubble_refresh" if same else "bubble_new")
	_ack_last = {"kind": "chat", "target": "", "t_ms": now, "seq": seq}
	var rec := {
		"ts": FrameworkLogWriter.now_iso8601(), "t_ms": now, "seq": seq, "kind": "chat", "target": "", "macro": partner.get_macro(),
		"turned": turned, "dot_before": info.get("dot_before", null), "focus": info.get("focus", []),
		"ack_text": ack_text, "verdict": verdict, "same_window": same, "bubble_refreshed": same,
		"superseded_source": "", "superseded_text": "",
		"reaction": reaction, "visible": true, "visible_kind": ("turn" if turned else "bubble"),
	}
	input_ack_log.append(rec)
	input_acked.emit(rec)
	return rec

# ================================================================== F-13 重开一局

## 全新档：t=0 / day 1 / 去抖状态 / 激活事件 / 日志 全清（新档全等）
func restart() -> void:
	time_s = 0.0
	day_index = 1
	_hp_prev = 100.0
	_low_hp_active = false
	_last_fire_ms.clear()
	_nightfall_day = 0
	_touch_active = false
	_active = {}
	event_log.clear()
	end_log.clear()
	input_ack_log.clear()
	nightfall_interrupt_log.clear()
	_ack_last = {}
	row_mirror.clear()
	preempt_summary_log.clear()

# ================================================================== 快照

func active_event() -> Dictionary:
	return _active.duplicate(true)

## WP9.5（GLM 回执 58 ①）：threat_touch 危机窗口是否激活（吹哨软召回优先级 ① 判定用）
func is_threat_touch_window() -> bool:
	return not _active.is_empty() and String(_active.get("evt", "")) == "threat_touch"

func snapshot() -> Dictionary:
	return {
		"enabled": enabled, "parse_errors": parse_errors.duplicate(), "time_s": time_s, "day_index": day_index,
		"low_hp_active": _low_hp_active, "touch_active": _touch_active, "nightfall_day": _nightfall_day,
		"last_fire_ms": _last_fire_ms.duplicate(), "active": _active.duplicate(true),
		"event_log": event_log.duplicate(true), "end_log": end_log.duplicate(true),
		"input_ack_log": input_ack_log.duplicate(true), "nightfall_interrupt_log": nightfall_interrupt_log.duplicate(true),
		"row_mirror": row_mirror.duplicate(true), "preempt_summary_log": preempt_summary_log.duplicate(true),
	}