extends SceneTree
## MAP1e · 腐犬 AI 在 map_v1 档的定点复现 / 回归（复核单 63 · STEP 19 定性）
## 运行：Godot --headless --path project/godot --script res://tests/map1_threat_test.gd -- --evidence=<dir> --map-profile=map_v1
## 覆盖：
##   A 前置：map_v1 撒点 threat_01（Map1Spawner）hp=60；玩家在 player_spawn（距腐犬 >6 m）→ 不索敌 idle
##   B 复刻 dry-run 第 01 步（grass_01 ≈ (1734,690)，距腐犬出生点 2.93 m，昼 4 m 圈内）→ 昼索敌 night=false radius 4.0 → chase
##     → 玩家走远 → return（leash/lose）→ 回出生点 idle；全程腐犬不落 blocked（map_v1 resolve_walkable）
##   C 复刻 dry-run 第 07 步：夜（time_s=350，is_night=true）玩家站腐犬出生点 −150 px（4.69 m：昼圈外夜圈内）
##     → 夜 6 m 索敌 → windup（红圈）→ 0.6 s 后命中 −8（hp 100→92）→ hit_log hit=true
##   D 复刻 STEP 19 artifact：狗 return 途中玩家按旧写法站「狗 live pos −150 px」→ 狗回巢 idle 时距玩家 ≈10 m（>6 m 夜圈）
##     → 不索敌（smoke STEP 19「state=return / 无 windup」的成因）；玩家改站「出生点 −150 px」→ 立刻夜索敌 → windup（AI 无回归）

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

var main: Node = null
var api: EntityAPI = null
var world: GameWorld = null
var player: PlayerEntity = null
var partner: PartnerEntity = null
var ev0: EventV0 = null
var threat_ai: ThreatAI = null
var tbl: GameTables = null

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			ev_dir = String(a).substr("--evidence=".length())
	call_deferred("_run")

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait_ms(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _wait_until(f: Callable, timeout_ms: int) -> bool:
	var t0 := Time.get_ticks_msec()
	while not f.call():
		if Time.get_ticks_msec() - t0 > timeout_ms:
			return false
		await process_frame
	return true

func _obj(id: String) -> WorldObject:
	if not world._objects.has(id):
		return null
	var o: Variant = world._objects[id]
	if o == null or not is_instance_valid(o):
		return null
	return o as WorldObject

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("map1_threat_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _run() -> void:
	print("== MAP1e threat test (map_v1) ==")
	GameTables.set_map_profile("map_v1")
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(6)
	api = main.get_node("EntityAPI")
	world = main.get_node("World")
	player = main.get_node("Entities/Player")
	partner = main.get_node("Entities/Partner")
	ev0 = main.get_node("EventV0")
	threat_ai = main.threat_ai
	tbl = GameTables.get_shared()
	var gw := main.get_node_or_null("ModelGateway") as ModelGateway
	if gw != null:
		gw.manual_submit = true
	ev0.set_enabled(true)
	ev0.auto_time = false
	ev0.time_s = 60.0
	ev0._nightfall_day = ev0.day_index
	if main.status_ticker != null:
		main.status_ticker.enabled = false
	tbl.enforce_stamina_costs = false
	threat_ai.enabled = false
	partner.set_macro("M_HOLD")
	partner.pos = tbl.map_anchor("camp")
	player.pos = tbl.map_anchor("player_spawn")
	await _wait_ms(200)

	# ---- A 前置
	var th := api.get_entity("threat_01") as WorldObject
	check(th != null, "前置：map_v1 撒点 threat_01 在册（%s）" % (str(th.pos) if th != null else "null"))
	if th == null:
		print("== MAP1E THREAT: FAIL（threat_01 不存在）==")
		_write_ev()
		quit(1)
		return
	var sp0: Vector2 = th.pos
	check(is_equal_approx(th.hp, 60.0), "前置：threat_01 hp=%.0f（s0_threat.json）" % th.hp)
	threat_ai.enabled = true
	threat_ai.reset()
	await _wait_ms(300)
	var d0_m: float = player.pos.distance_to(th.pos) / EntityAPI.PX_PER_M
	check(threat_ai.aggro_log.is_empty() and threat_ai.state_of("threat_01") == "idle", "前置：玩家在 player_spawn，距腐犬 %.2f m（>6 m）→ idle 不索敌" % d0_m)

	# ---- B 复刻 dry-run 第 01 步：昼 4 m 圈内 2.93 m
	var g1 := _obj("grass_01")
	var day_pt: Vector2 = g1.pos if g1 != null else sp0 + Vector2(-32.0, 88.0)
	var d_day_m: float = day_pt.distance_to(sp0) / EntityAPI.PX_PER_M
	player.pos = day_pt
	var ok_ag1 := await _wait_until(func(): return threat_ai.aggro_log.size() >= 1, 1500)
	var a1: Dictionary = threat_ai.aggro_log[0] if not threat_ai.aggro_log.is_empty() else {}
	check(ok_ag1 and bool(a1.get("night", true)) == false and is_equal_approx(float(a1.get("radius_m", 0.0)), 4.0) and absf(float(a1.get("dist_m", 0.0)) - d_day_m) < 0.05, "昼 %.2f m（≤4 m，dry-run 第 01 步 grass_01 站位）→ 昼索敌 night=%s radius=%.1f m dist=%.2f m target=%s" % [d_day_m, str(a1.get("night", "")), float(a1.get("radius_m", 0.0)), float(a1.get("dist_m", 0.0)), String(a1.get("target", ""))])
	check(threat_ai.state_of("threat_01") == "chase", "昼索敌后状态 → chase（%s）" % threat_ai.state_of("threat_01"))
	var t1 := _obj("tree_01")
	var far_pt: Vector2 = t1.pos if t1 != null else tbl.map_anchor("player_spawn")
	player.pos = far_pt
	var blocked_seen := false
	var t_ret := Time.get_ticks_msec()
	var ok_ret := false
	var max_spawn_d := 0.0
	while Time.get_ticks_msec() - t_ret < 9000:
		await process_frame
		max_spawn_d = maxf(max_spawn_d, th.pos.distance_to(sp0))
		if api.walk_status_at(th.pos) == EntityAPI.WALK_BLOCKED:
			blocked_seen = true
		if threat_ai.state_of("threat_01") == "return":
			ok_ret = true
			break
	var ret_ms := Time.get_ticks_msec() - t_ret
	check(ok_ret and not blocked_seen and max_spawn_d <= 270.0, "玩家走远 → chase %.2f s 后 → return（最远距出生点 %.0f px，leash 8 m=256 px；全程不落 blocked=%s）" % [float(ret_ms) / 1000.0, max_spawn_d, str(blocked_seen)])
	var t_i := Time.get_ticks_msec()
	var ok_idle := false
	while Time.get_ticks_msec() - t_i < 8000:
		await process_frame
		if api.walk_status_at(th.pos) == EntityAPI.WALK_BLOCKED:
			blocked_seen = true
		if threat_ai.state_of("threat_01") == "idle":
			ok_idle = true
			break
	var home_ms := Time.get_ticks_msec() - t_i
	check(ok_idle and th.pos.distance_to(sp0) <= 4.5 and not blocked_seen, "回出生点 idle：距出生点 %.1f px（回程 %.2f s；不落 blocked=%s）" % [th.pos.distance_to(sp0), float(home_ms) / 1000.0, str(blocked_seen)])

	# ---- C 复刻 dry-run 第 07 步：夜 6 m 圈内 4.69 m（出生点 −150 px）
	ev0.time_s = 350.0
	ev0._nightfall_day = ev0.day_index
	await _frames(3)
	check(threat_ai.is_night(), "夜段判定：time_s=350 → is_night=true（threat_ai.is_night）")
	threat_ai.reset()
	player.state["hp"] = 100.0
	var night_pt: Vector2 = sp0 + Vector2(-150.0, 0.0)
	check(api.is_walkable(night_pt), "夜段站位 %s 可走（距出生点 %.2f m）" % [str(night_pt), night_pt.distance_to(sp0) / EntityAPI.PX_PER_M])
	player.pos = night_pt
	var ok_ag2 := await _wait_until(func(): return threat_ai.aggro_log.size() >= 1, 1500)
	var a2: Dictionary = threat_ai.aggro_log[0] if not threat_ai.aggro_log.is_empty() else {}
	check(ok_ag2 and bool(a2.get("night", false)) and is_equal_approx(float(a2.get("radius_m", 0.0)), 6.0) and absf(float(a2.get("dist_m", 0.0)) - night_pt.distance_to(sp0) / EntityAPI.PX_PER_M) < 0.05 and String(a2.get("target", "")) == "player_01", "夜 %.2f m（昼 4 m 外、夜 6 m 内）→ 夜索敌 night=%s radius=%.1f m dist=%.2f m target=%s" % [float(a2.get("dist_m", 0.0)), str(a2.get("night", "")), float(a2.get("radius_m", 0.0)), float(a2.get("dist_m", 0.0)), String(a2.get("target", ""))])
	var ok_w := await _wait_until(func(): return threat_ai.windup_log.size() >= 1, 5000)
	var ring_now: bool = threat_ai.is_ring_visible()
	var wl1: Dictionary = threat_ai.windup_log[0] if not threat_ai.windup_log.is_empty() else {}
	var t_w := Time.get_ticks_msec()
	while threat_ai.state_of("threat_01") == "windup" and Time.get_ticks_msec() - t_w < 2000:
		await process_frame
	var windup_ms := Time.get_ticks_msec() - t_w
	var ok_h := await _wait_until(func(): return threat_ai.hit_log.size() >= 1, 1500)
	var h1: Dictionary = threat_ai.hit_log[0] if not threat_ai.hit_log.is_empty() else {}
	check(ok_w and ring_now and absf(float(wl1.get("windup_s", 0.0)) - 0.6) < 0.001, "夜索敌 → windup（windup_log=1，windup_s=%.2f，红圈可见=%s）" % [float(wl1.get("windup_s", 0.0)), str(ring_now)])
	check(ok_h and bool(h1.get("hit", false)) and is_equal_approx(float(h1.get("dmg", 0.0)), 8.0) and absf(float(h1.get("hp_before", 0.0)) - 100.0) < 0.01 and absf(float(h1.get("hp_after", 0.0)) - 92.0) < 0.01 and windup_ms >= 300 and windup_ms <= 900, "0.6 s 后命中：hit=%s dmg=%.0f hp %.1f→%.1f（观测前摇剩余 %.0f ms∈[300,900]）" % [str(h1.get("hit", false)), float(h1.get("dmg", 0.0)), float(h1.get("hp_before", 0.0)), float(h1.get("hp_after", 0.0)), float(windup_ms)])
	check(absf(float(player.state.get("hp", 0.0)) - 92.0) < 0.01, "玩家 state.hp 100 → %.1f（±8）；partner hp=%.1f 未被误伤" % [float(player.state.get("hp", 0.0)), float(partner.state.get("hp", 0.0))])

	# ---- D 复刻 STEP 19 artifact：狗 return 途中按「狗 live pos −150 px」站位 → 狗回巢后距玩家 >6 m → 不索敌
	player.pos = far_pt
	var ok_ret2 := await _wait_until(func(): return threat_ai.state_of("threat_01") == "return", 9000)
	var aggro_before: int = threat_ai.aggro_log.size()
	var p_left: Vector2 = EntityAPI.active().clamp_to_walkable(th.pos + Vector2(-150.0, 0.0))
	player.pos = p_left
	var ok_home2 := await _wait_until(func(): return threat_ai.state_of("threat_01") == "idle", 9000)
	var d_home_m: float = player.pos.distance_to(sp0) / EntityAPI.PX_PER_M
	await _wait_ms(900)
	var no_aggro: bool = threat_ai.aggro_log.size() == aggro_before and threat_ai.state_of("threat_01") == "idle"
	check(ok_ret2 and ok_home2 and d_home_m > 6.0 and no_aggro, "artifact 复现：狗 return 途中玩家站 (狗 live−150 px)=%s → 狗回巢 idle，距玩家 %.2f m（>6 m 夜圈）→ 不索敌（aggro 仍 %d）＝ smoke STEP 19 的 state=return/无 windup 成因" % [str(p_left), d_home_m, aggro_before])
	player.pos = night_pt
	var ok_ag3 := await _wait_until(func(): return threat_ai.aggro_log.size() >= aggro_before + 1, 1500)
	var ok_w3 := await _wait_until(func(): return threat_ai.windup_log.size() >= 2, 5000)
	check(ok_ag3 and ok_w3, "修正站位（距狗 live pos 4.69 m）→ 立刻夜索敌 → windup（aggro %d→%d，windup_log %d）" % [aggro_before, threat_ai.aggro_log.size(), threat_ai.windup_log.size()])

	ev = {"threat_spawn": str(sp0), "threat_hp": th.hp, "day_pt": str(day_pt), "day_dist_m": snappedf(d_day_m, 0.01), "day_aggro": a1, "return_ms": ret_ms, "max_spawn_px": snappedf(max_spawn_d, 0.1), "home_ms": home_ms, "night_aggro": a2, "windup_log": threat_ai.windup_log.duplicate(true), "hit_log": threat_ai.hit_log.duplicate(true), "windup_obs_ms": windup_ms, "artifact_p_left": str(p_left), "artifact_d_home_m": snappedf(d_home_m, 0.01), "aggro_total": threat_ai.aggro_log.size()}
	print("== MAP1E THREAT: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	_write_ev()
	main.queue_free()
	await _frames(1)
	quit(0 if fails.is_empty() else 1)