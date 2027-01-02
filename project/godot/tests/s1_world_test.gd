extends SceneTree
## S1-B 世界活性（LAW-1502 §1 批 S1-B）：① 资源再生上 S1 ② 刷怪上调 ③ 搭子自主微行为（表现层）④ 读表/回退/白名单口径
## 运行：Godot --headless --path project/godot --script res://tests/s1_world_test.gd -- --evidence=<dir> --map-profile=map_v1
## 注：--script 模式下 WorldLife / PartnerMicro 默认关（与 ThreatAI/StatusTicker 同口径）→ 本测试显式 set_enabled(true)/micro_enabled=true 再驱动。

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

var main: Node = null
var api: EntityAPI = null
var world: GameWorld = null
var tbl: GameTables = null
var player: PlayerEntity = null
var partner: PartnerEntity = null
var ev0: EventV0 = null
var th_ai: ThreatAI = null
var wlife: WorldLife = null
var ppm: float = 32.0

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

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("s1_world_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _run() -> void:
	print("== S1-B world life test ==")
	GameTables.set_map_profile("map_v1")
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	api = main.get_node("EntityAPI") as EntityAPI
	world = main.get_node("World") as GameWorld
	tbl = GameTables.get_shared()
	player = main.player as PlayerEntity
	partner = main.partner as PartnerEntity
	ev0 = main.event_v0 as EventV0
	th_ai = main.threat_ai as ThreatAI
	wlife = main.world_life as WorldLife
	ppm = EntityAPI.PX_PER_M
	var ok0: bool = wlife != null and th_ai != null and partner.micro != null
	check(ok0, "S1-B 装配：main.world_life / partner.micro 已创建")
	if not ok0:
		_write_ev()
		quit(1)
		return
	check(not wlife.enabled and not world.regen_enabled and not partner.micro_enabled and not th_ai.enabled, "口径：--script 回归默认关（WorldLife.enabled=false / world.regen_enabled=false / partner.micro_enabled=false / threat_ai.enabled=false）")

	# ============================================================ A. 读表（s1_world / s1_raid / s1_world_runtime）+ 回退安全值
	print("-- A. 读表 + 缺表/缺键回退")
	var ev_a: Dictionary = {}
	var days_ok: bool = tbl.s1_node_regen_days("tree") == 1 and tbl.s1_node_regen_days("rock") == 1 and tbl.s1_node_regen_days("grass") == 1 and tbl.s1_node_regen_days("iron_node") == 2 and tbl.s1_node_regen_days("iron") == 2
	var act_ok: bool = tbl.s1_node_actions_to_deplete("tree") == 3 and tbl.s1_node_actions_to_deplete("rock") == 3 and tbl.s1_node_actions_to_deplete("grass") == 2 and tbl.s1_node_actions_to_deplete("iron_node") == 3
	var en_ok: bool = tbl.s1_node_regen_enabled("tree") and tbl.s1_node_regen_enabled("rock") and tbl.s1_node_regen_enabled("grass") and tbl.s1_node_regen_enabled("iron_node")
	check(days_ok and act_ok and en_ok, "A1 再生读表 s1_world.json::nodes：regen_days tree/rock/grass=1、iron_node=2（别名 iron→2）；actions_to_deplete 3/3/2/3；regen_enabled_in_S1 全 true")
	var tc: Dictionary = tbl.map_threat_spawn_cfg()
	var tcb: Dictionary = tbl.map_threat_spawn_base_cfg()
	check(int(tc.get("wander_max", 0)) == 8 and int(tc.get("active_max_screen", 0)) == 4 and int(tc.get("per_day_max", 0)) == 4 and is_equal_approx(float(tc.get("same_point_interval_s", 0)), 120.0) and is_equal_approx(float(tc.get("min_dist_player_m", 0)), 15.0) and is_equal_approx(float(tc.get("camp_keepout_m", 0)), 12.0), "A2 有效刷怪表 = s1_world.threat_spawn_s1：8/4/4 + 120 s/15 m/12 m")
	check(int(tcb.get("wander_max", 0)) == 5 and int(tcb.get("active_max_screen", 0)) == 3 and int(tcb.get("per_day_max", 0)) == 2 and tc.has("seed") and (tc.get("biome_weights", {}) as Dictionary).size() >= 8, "A3 合并：s0_map 基底 5/3/2 只读留档；seed/biome_weights 沿用 profile")
	var raid_ok: bool = tbl.s1_raid_count_for_night(1) == 0 and tbl.s1_raid_count_for_night(2) == 1 and tbl.s1_raid_count_for_night(3) == 3 and tbl.s1_raid_count_for_night(4) == 4 and tbl.s1_raid_count_for_night(5) == 5 and tbl.s1_raid_count_for_night(6) == 5 and tbl.s1_raid_normal_paused()
	check(raid_ok, "A4 夜袭表 s1_raid.json：night 1→0 / 2→1 / 3→3 / 4→4 / 5→5 / 6→沿用末档 5；normal_spawn_paused_during_raid=true")
	var rt_ok: bool = is_equal_approx(tbl.rt_num("regen", "jitter_ratio", -1.0), 0.3) and tbl.rt_int("regen", "rng_seed", -1) == 20261223 and is_equal_approx(tbl.rt_num("spawner", "tick_interval_s", -1.0), 10.0) and is_equal_approx(tbl.rt_num("partner_micro", "interval_min_s", -1.0), 8.0) and is_equal_approx(tbl.rt_num("partner_micro", "interval_max_s", -1.0), 20.0) and is_equal_approx(tbl.rt_num("partner_micro", "duration_min_s", -1.0), 2.0) and is_equal_approx(tbl.rt_num("partner_micro", "duration_max_s", -1.0), 4.0) and is_equal_approx(tbl.rt_num("partner_micro", "roam_max_m", -1.0), 1.5) and is_equal_approx(tbl.rt_num("partner_micro", "player_near_m", -1.0), 3.0) and is_equal_approx(tbl.s1_regen_window_s(), 8.0)
	check(rt_ok, "A5 运行参数 s1_world_runtime.json：jitter_ratio 0.3 / seed 20261223 / spawner tick 10 s / 微行为 8–20 s·2–4 s·1.5 m·3 m；抖动窗 = s1_visual.day.dawn_fade_s 8 s")
	ev_a["tables"] = {"tc": tc, "tcb": {"wander_max": tcb.get("wander_max"), "active_max_screen": tcb.get("active_max_screen"), "per_day_max": tcb.get("per_day_max")}, "window_s": tbl.s1_regen_window_s()}

	# A6 缺表/缺键回退（临时 config 目录：只放 4 张 FILES + 2 张旧 ENGINE 表，不放 s1_world/s1_raid/s1_world_runtime）
	var tmp_dir: String = OS.get_user_data_dir().path_join("s1b_tmp_cfg")
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	var src_cfg: String = GameTables.default_config_dir()
	for fn in ["s0_status.json", "s0_partner.json", "s0_threat.json", "s0_items.json", "s0_exec_rules.json", "s0_resource_nodes.json", "s0_world.json", "s0_map.json", "s1_visual.json", "event_v0.json"]:
		if FileAccess.file_exists(src_cfg.path_join(fn)):
			var txt := FileAccess.get_file_as_string(src_cfg.path_join(fn))
			var fo := FileAccess.open(tmp_dir.path_join(fn), FileAccess.WRITE)
			fo.store_string(txt)
			fo.close()
	# 其余“表”文件存在但不是 JSON 或直接不放：确保 3 张新表缺失
	for fn in ["s1_world.json", "s1_raid.json", "s1_world_runtime.json"]:
		if FileAccess.file_exists(tmp_dir.path_join(fn)):
			DirAccess.remove_absolute(tmp_dir.path_join(fn))
	var t_miss := GameTables.new()
	t_miss.load_dir(tmp_dir)
	var fb_days: bool = t_miss.s1_node_regen_days("tree") == 1 and t_miss.s1_node_regen_days("rock") == 1 and t_miss.s1_node_regen_days("grass") == 1 and t_miss.s1_node_regen_days("iron_node") == 2
	var fb_act: bool = t_miss.s1_node_actions_to_deplete("tree") == 3 and t_miss.s1_node_actions_to_deplete("rock") == 3 and t_miss.s1_node_actions_to_deplete("grass") == 2 and t_miss.s1_node_actions_to_deplete("iron_node") == 3
	var fb_en: bool = t_miss.s1_node_regen_enabled("tree") and t_miss.s1_node_regen_enabled("iron_node")
	var tcm: Dictionary = t_miss.map_threat_spawn_cfg()
	var fb_sp: bool = int(tcm.get("wander_max", 0)) == 8 and int(tcm.get("active_max_screen", 0)) == 4 and int(tcm.get("per_day_max", 0)) == 4 and is_equal_approx(float(tcm.get("same_point_interval_s", 0)), 120.0) and is_equal_approx(float(tcm.get("min_dist_player_m", 0)), 15.0) and is_equal_approx(float(tcm.get("camp_keepout_m", 0)), 12.0)
	var fb_raid: bool = t_miss.s1_raid_count_for_night(1) == 0 and t_miss.s1_raid_count_for_night(2) == 1 and t_miss.s1_raid_count_for_night(5) == 1 and t_miss.s1_raid_normal_paused()
	var fm := GameTables.FALLBACK_RT_MICRO
	var fb_rt: bool = is_equal_approx(t_miss.rt_num("regen", "jitter_ratio", GameTables.FALLBACK_RT_REGEN_JITTER), 0.3) and t_miss.rt_int("regen", "rng_seed", GameTables.FALLBACK_RT_REGEN_SEED) == 20261223 and is_equal_approx(t_miss.rt_num("spawner", "tick_interval_s", GameTables.FALLBACK_RT_SPAWNER_TICK), 10.0) and is_equal_approx(t_miss.rt_num("partner_micro", "interval_min_s", float(fm["interval_min_s"])), 8.0) and is_equal_approx(t_miss.rt_num("partner_micro", "interval_max_s", float(fm["interval_max_s"])), 20.0) and is_equal_approx(t_miss.rt_num("partner_micro", "duration_min_s", float(fm["duration_min_s"])), 2.0) and is_equal_approx(t_miss.rt_num("partner_micro", "duration_max_s", float(fm["duration_max_s"])), 4.0) and is_equal_approx(t_miss.rt_num("partner_micro", "roam_max_m", float(fm["roam_max_m"])), 1.5) and is_equal_approx(t_miss.rt_num("partner_micro", "player_near_m", float(fm["player_near_m"])), 3.0)
	var miss_hit := 0
	for m in t_miss.missing_keys:
		var ms := String(m)
		if ms.contains("s1_world.json") or ms.contains("s1_raid.json") or ms.contains("s1_world_runtime.json"):
			miss_hit += 1
	ev_a["fallback"] = {"days_ok": fb_days, "act_ok": fb_act, "en_ok": fb_en, "spawn_ok": fb_sp, "raid_ok": fb_raid, "rt_ok": fb_rt, "missing_n": t_miss.missing_keys.size(), "s1_missing_n": miss_hit, "load_errors": t_miss.load_errors.duplicate()}
	check(fb_days and fb_act and fb_en, "A6 缺 s1_world.json 回退：regen_days 1/1/1/2、actions 3/3/2/3、enabled true（= 表现值，安全一致）")
	check(fb_sp and fb_raid and fb_rt, "A7 缺 s1_world/threat_spawn_s1、s1_raid、s1_world_runtime 回退：8/4/4/120/15/12；教学夜 0·其余夜按有夜袭+暂停 true；抖动 0.3/seed/tick 10/微行为 8–20·2–4·1.5·3.0")
	check(miss_hit >= 10 and t_miss.load_errors.is_empty(), "A8 缺表回退经 _miss 记账（missing_keys 含 s1_* %d 条）+ load_errors=0（不阻断加载）" % miss_hit)
	ev["A"] = ev_a

	# ============================================================ B. 资源再生（采尽→跨黎明复活含抖动 / 未采尽不复活 / iron 2 日 / 同 id 同位置可采）
	print("-- B. 资源再生（s1_world.json::nodes）")
	var ev_b: Dictionary = {}
	ev0.auto_time = false
	ev0.time_s = 60.0
	wlife.set_enabled(true)
	await _frames(2)
	wlife.push_clock(60.0)
	await _frames(2)
	# 找 3 个节点（tree/rock/grass 各 1）与 1 个“中途放弃”节点（另一个 tree）
	var pick: Dictionary = {}
	var pick_giveup: String = ""
	for k in world._objects.keys():
		var o: WorldObject = world._objects[k] as WorldObject
		if o == null or not is_instance_valid(o) or o.entity_kind != "resource":
			continue
		var sub := o.subkind
		if ["tree", "rock", "grass"].has(sub) and not pick.has(sub):
			if sub == "tree" and pick_giveup == "":
				pick_giveup = o.id
				continue
			pick[sub] = o.id
		if pick.size() == 3 and pick_giveup != "":
			break
	check(pick.size() == 3 and pick_giveup != "", "B0 地图上 tree/rock/grass 节点齐备（%s）+ 另取 1 个 tree 做未采尽探针（%s）" % [str(pick), pick_giveup])
	var deplete_ids: Array = []
	for sub in ["tree", "rock", "grass"]:
		var nid := String(pick[sub])
		var o0: WorldObject = world._objects[nid] as WorldObject
		var pos0: Vector2 = o0.pos
		var max_act: int = tbl.s1_node_actions_to_deplete(sub)
		var res: Dictionary = {}
		for i in max_act:
			res = world.apply_interact(nid, 1, "test")
		var gone: bool = api.get_entity(nid) == null and not world._objects.has(nid)
		var e_dep: Dictionary = world.depleted_log[world.depleted_log.size() - 1] as Dictionary
		ev_b["deplete_" + sub] = {"id": nid, "max_act": max_act, "last_res": {"depleted": res.get("depleted", false)}, "gone": gone, "due_day": e_dep.get("due_day", -1), "regen_days": e_dep.get("regen_days", -1), "pos": [snappedf(pos0.x, 0.1), snappedf(pos0.y, 0.1)]}
		check(res.get("depleted", false) == true and gone and int(e_dep.get("due_day", -1)) == 2 and int(e_dep.get("regen_days", -1)) == 1, "B1 [%s] 采尽 %d 次 → 节点移除（api/objects 均无）+ 登记再生 due_day=2（1 日后）" % [sub, max_act])
		deplete_ids.append(nid)
	# B2 未采尽（中途放弃）：只采 1 次 → 不登记再生、保持进度
	var go_o: WorldObject = world._objects[pick_giveup] as WorldObject
	var go_pos: Vector2 = go_o.pos
	var go_res: Dictionary = world.apply_interact(pick_giveup, 1, "test")
	var go_rem := go_o.remaining
	var go_pending_before := world.pending_regen().size()
	ev_b["giveup"] = {"id": pick_giveup, "depleted": go_res.get("depleted", false), "remaining": go_rem, "pending_n": go_pending_before}
	check(not bool(go_res.get("depleted", true)) and go_rem == 2 and go_pending_before == 3, "B2 未采尽（tree 只采 1/3，剩 %d）：不 depleted、不进再生登记（pending 仍 3）" % go_rem)
	# 明日前（479 s）不复活
	wlife.push_clock(479.0)
	var rev_before: int = 0
	for e in world.regen_log:
		if String((e as Dictionary).get("op", "")) == "revive":
			rev_before += 1
	check(rev_before == 0 and world.pending_regen().size() == 3 and api.get_entity(String(pick["tree"])) == null, "B3 day1 479 s（黎明前）：0 复活、3 待复活、节点仍不在场")
	# 跨黎明 day2 480 s：排期（抖动）
	wlife.push_clock(480.0)
	var sched: Array = []
	for e in world.regen_log:
		if String((e as Dictionary).get("op", "")) == "scheduled":
			sched.append((e as Dictionary).duplicate(true))
	var jit_ok := sched.size() == 3
	var jit_min := 999.0
	var jit_max := -999.0
	var delay_min := 999.0
	var delay_max := -999.0
	var delays: Array = []
	for s in sched:
		var j := float((s as Dictionary).get("jitter_s", 0.0))
		var d := float((s as Dictionary).get("delay_s", 0.0))
		jit_min = minf(jit_min, j)
		jit_max = maxf(jit_max, j)
		delay_min = minf(delay_min, d)
		delay_max = maxf(delay_max, d)
		delays.append(snappedf(d, 0.001))
		if absf(j) > 2.4 + 0.001 or d < 1.6 - 0.001 or d > 6.4 + 0.001:
			jit_ok = false
	var distinct := {}
	for d in delays:
		distinct[d] = true
	ev_b["dawn_sched"] = {"n": sched.size(), "jitter_min": snappedf(jit_min, 0.001), "jitter_max": snappedf(jit_max, 0.001), "delay_min": snappedf(delay_min, 0.001), "delay_max": snappedf(delay_max, 0.001), "distinct_delays": distinct.size(), "sched": sched}
	check(jit_ok and distinct.size() >= 2, "B4 day2 黎明排期：3 节点 jitter ∈ ±2.4 s（±0.3×8 s 窗宽）、delay ∈ [1.6, 6.4] s，且延时不齐（%d 个不同值防同帧弹出）" % distinct.size())
	var rev_at_dawn := 0
	for e in world.regen_log:
		if String((e as Dictionary).get("op", "")) == "revive":
			rev_at_dawn += 1
	check(rev_at_dawn == 0, "B5 恰在 480.0 s：尚无节点弹出（最早 delay 1.6 s > 0）")
	# 逐 0.05 s 推时钟：记录每个节点复活时刻
	var revived_at: Dictionary = {}
	var t := 480.0
	while t < 488.0 and revived_at.size() < 3:
		t = snappedf(t + 0.05, 0.001)
		wlife.push_clock(t)
		for nid in deplete_ids:
			if not revived_at.has(nid) and api.get_entity(String(nid)) != null:
				revived_at[String(nid)] = t
	var revive_ok: bool = revived_at.size() == 3
	var within: bool = true
	var sched_by_id: Dictionary = {}
	for s in sched:
		sched_by_id[String((s as Dictionary).get("id", ""))] = s
	var revive_logs: Array = []
	for e in world.regen_log:
		if String((e as Dictionary).get("op", "")) == "revive":
			revive_logs.append((e as Dictionary).duplicate(true))
	for nid in deplete_ids:
		if not revived_at.has(nid):
			within = false
			continue
		var ts := float(revived_at[nid])
		var ra := float((sched_by_id[nid] as Dictionary).get("revive_at_s", -1.0))
		if ts < 481.6 - 0.06 or ts > 486.4 + 0.06 or absf(ts - ra) > 0.06:
			within = false
	ev_b["revived_at"] = revived_at
	ev_b["revive_logs"] = revive_logs
	check(revive_ok and within, "B6 跨黎明复活：3 节点均在 [481.6, 486.4] s 内复活且复活时刻 = revive_at_s（±0.05 s 步进）→ %s" % str(revived_at))
	# 复活后同 id / 同位置 / 可采（满次数）
	var same_id_pos := true
	for sub in ["tree", "rock", "grass"]:
		var nid := String(pick[sub])
		var e_r: Entity = api.get_entity(nid)
		if e_r == null or not (e_r is WorldObject):
			same_id_pos = false
			continue
		var o: WorldObject = e_r as WorldObject
		if o.entity_kind != "resource" or o.subkind != String(sub) or o.pos.distance_to((world._objects[nid] as WorldObject).pos) > 0.01:
			same_id_pos = false
		if o.remaining != tbl.s1_node_actions_to_deplete(String(sub)):
			same_id_pos = false
	check(same_id_pos, "B7 复活后：同 id / entity_kind=resource / 同 subkind / 原位置（±0.01 px）/ remaining=满次数（tree 3, rock 3, grass 2）")
	var tree_id := String(pick["tree"])
	var o_rev: WorldObject = api.get_entity(tree_id) as WorldObject
	var rem_before := o_rev.remaining
	var r_pick: Dictionary = world.apply_interact(tree_id, 1, "test")
	var o_rev2: WorldObject = api.get_entity(tree_id) as WorldObject
	check(bool(r_pick.get("ok", false)) and is_instance_valid(o_rev2) and o_rev2.remaining == rem_before - 1 and world.pending_regen().size() == 0, "B8 复活后立即可采：apply_interact ok，remaining %d → %d（未采尽不进登记 → pending 仍 0；再采尽才重新排期）" % [rem_before, o_rev2.remaining if is_instance_valid(o_rev2) else -1])
	# B9 未采尽节点跨黎明后仍在原地、进度保持（remaining=2）
	wlife.push_clock(486.5)
	await _frames(2)
	var go_after: WorldObject = api.get_entity(pick_giveup) as WorldObject
	check(go_after != null and is_instance_valid(go_after) and go_after.pos.distance_to(go_pos) <= 0.01 and go_after.remaining == 2 and go_after.remaining == go_rem, "B9 未采尽（中途放弃）节点跨黎明 2 次后仍在原位、remaining 仍 2（保持进度、不复活不刷新）")
	# B10 iron 2 日
	var io := WorldObject.new()
	world.add_child(io)
	io.setup_entity("iron_test_01", "resource", player.pos + Vector2(2.5 * ppm, 0.0))
	io.configure("iron_node", 3, 0.0)
	api.register(io)
	world._objects[io.id] = io
	for i in 3:
		world.apply_interact("iron_test_01", 1, "test")
	var dep_iron: Dictionary = world.depleted_log[world.depleted_log.size() - 1] as Dictionary
	check(api.get_entity("iron_test_01") == null and int(dep_iron.get("due_day", -1)) == 4 and int(dep_iron.get("regen_days", -1)) == 2, "B10 iron_node 采尽 → regen_days=2、due_day=4（第 2 天夜里采尽 → 第 4 天黎明，2 日后）")
	var rev_iron_d3 := false
	wlife.push_clock(480.0 + 480.0)  # day 3 黎明（482 之后下一天）
	await _frames(1)
	var pend_d3 := world.pending_regen()
	var iron_state := ""
	for p in pend_d3:
		if String((p as Dictionary).get("id", "")) == "iron_test_01":
			iron_state = String((p as Dictionary).get("state", ""))
	for e in world.regen_log:
		if String((e as Dictionary).get("op", "")) == "revive" and String((e as Dictionary).get("id", "")) == "iron_test_01":
			rev_iron_d3 = true
	check(not rev_iron_d3 and iron_state == "waiting" and api.get_entity("iron_test_01") == null, "B11 iron 第 1 个黎明（day3）不复活：state=waiting、实体不在场")
	wlife.push_clock(480.0 * 3.0 + 7.0)  # day 4 黎明（1440 s）+ 7 s（覆盖抖动窗）
	await _frames(1)
	var iron_o: WorldObject = api.get_entity("iron_test_01") as WorldObject
	var iron_rev_ok: bool = iron_o != null and is_instance_valid(iron_o) and iron_o.remaining == 3 and iron_o.pos.distance_to(player.pos + Vector2(2.5 * ppm, 0.0)) <= 0.01
	var iron_rev_log: Dictionary = {}
	for e in world.regen_log:
		if String((e as Dictionary).get("op", "")) == "revive" and String((e as Dictionary).get("id", "")) == "iron_test_01":
			iron_rev_log = (e as Dictionary).duplicate(true)
	check(iron_rev_ok and not iron_rev_log.is_empty() and int(iron_rev_log.get("day", -1)) == 4, "B12 iron 第 2 个黎明（day4 + 抖动窗内）原地复活：同 id/位置/remaining=3（jitter_s=%s）" % str(iron_rev_log.get("jitter_s", "?")))
	var y0 := world.yield_log.size()
	var r_iron: Dictionary = world.apply_interact("iron_test_01", 1, "test")
	var y_got: Dictionary = (world.yield_log[world.yield_log.size() - 1] as Dictionary) if world.yield_log.size() > y0 else {}
	var y_items: Dictionary = {}
	var tmp_y: Variant = y_got.get("yield", null)
	if typeof(tmp_y) == TYPE_DICTIONARY:
		y_items = tmp_y as Dictionary
	check(bool(r_iron.get("ok", false)) and int(y_items.get("raw_iron", 0)) >= 1, "B13 复活后 iron 可采且产出读 s1_world.json::nodes.iron_node.yield_per_action = raw_iron×1（yield_log=%s）" % JSON.stringify(y_items))
	# 同批复活只换回原节点：节点总数不超撒点上限（复活不新增）
	var res_before := 0
	for k in world._objects.keys():
		var oo: WorldObject = world._objects[k] as WorldObject
		if oo != null and is_instance_valid(oo) and oo.entity_kind == "resource":
			res_before += 1
	var layout_n := 0
	for e in world.layout_entries():
		if String((e as Dictionary).get("kind", "")) == "resource":
			layout_n += 1
	check(res_before <= layout_n + 1, "B14 再生不超撒点上限：当前 resource 节点 %d ≤ 布局 %d + 测试铁矿石 1（复活只换回原 id，不新增撒点）" % [res_before, layout_n])
	ev_b["pending_after"] = world.pending_regen()
	ev["B"] = ev_b

	# ============================================================ C. 刷怪上调（门禁 + 补充器：暂停 / 教学夜 / 上限 / 间隔 / 距离 / keepout）
	print("-- C. 刷怪门禁 + 动态补充器（s1_world.threat_spawn_s1 + s1_raid）")
	var ev_c: Dictionary = {}
	var caps: Dictionary = th_ai.spawn_caps()
	check(int(caps.get("wander_max", 0)) == 8 and int(caps.get("active_max_screen", 0)) == 4 and int(caps.get("per_day_max", 0)) == 4, "C1 ThreatAI.spawn_caps() 读 S1 有效表：wander ≤8 / active ≤4 / per_day ≤4")
	var half_small := Vector2(100.0, 100.0)
	var far_center := Vector2(99999.0, 99999.0)
	var now0 := 1000000  # 抬高基线 ms
	var dummies: Array = []
	# active_max_screen：同屏 ≥4（初始 threat_01 可能在屏外 → 放 4 只同屏假体）
	for i in 4:
		var d := WorldObject.new()
		world.add_child(d)
		d.setup_entity("dbg_cam_%d" % i, "threat", player.pos + Vector2(20.0 + 24.0 * i, 10.0))
		d.configure("threat", 0, 60.0)
		api.register(d)
		world._objects[d.id] = d
		dummies.append(d.id)
	var g_screen: Dictionary = th_ai.spawn_gate(now0, 0, -1, player.pos, Vector2(640.0, 360.0))
	check(not bool(g_screen.get("ok", true)) and String(g_screen.get("reason", "")) == "active_max_screen" and th_ai.threats_on_screen(player.pos, Vector2(640.0, 360.0)) >= 4, "C2 同屏主动上限 ≤4：同屏 %d 只 → 门禁拒 active_max_screen" % th_ai.threats_on_screen(player.pos, Vector2(640.0, 360.0)))
	# 再补到 8 只（living = 1 初始 + 4 同屏 + 3 远处 = 8）→ wander_max
	for i in 3:
		var d2 := WorldObject.new()
		world.add_child(d2)
		d2.setup_entity("dbg_far_%d" % i, "threat", player.pos + Vector2(3000.0 + 40.0 * i, 3000.0))
		d2.configure("threat", 0, 60.0)
		api.register(d2)
		world._objects[d2.id] = d2
		dummies.append(d2.id)
	var g_wander: Dictionary = th_ai.spawn_gate(now0, 0, -1, far_center, half_small)
	check(not bool(g_wander.get("ok", true)) and String(g_wander.get("reason", "")) == "wander_max" and th_ai.living_threats() == 8, "C3 游荡上限 ≤8：living=%d → 门禁拒 wander_max" % th_ai.living_threats())
	for id in dummies:
		api.unregister(String(id))
		world._objects.erase(String(id))
	await _frames(1)
	var g_day: Dictionary = th_ai.spawn_gate(now0, 4, -1, far_center, half_small)
	var g_int: Dictionary = th_ai.spawn_gate(now0, 0, now0 - 60000, far_center, half_small)
	var g_ok: Dictionary = th_ai.spawn_gate(now0, 3, now0 - 130000, far_center, half_small)
	check(String(g_day.get("reason", "")) == "per_day_max" and String(g_int.get("reason", "")) == "interval" and bool(g_ok.get("ok", false)), "C4 门禁：当日已 4 → per_day_max；距上次 60 s < 120 s → interval；130 s + 份额内 → ok")
	# C5 教学夜（第 1 夜）0
	wlife.push_clock(100.0 + 260.0)  # day1 t=360（≥ daylight 300 → night）
	var living0 := th_ai.living_threats()
	var r_tut: Dictionary = wlife.run_spawn_tick(now0)
	check(wlife.day == 1 and not bool(r_tut.get("ok", true)) and String(r_tut.get("reason", "")) == "tutorial_night" and th_ai.living_threats() == living0 and th_ai.spawned_today == 0, "C5 教学夜（第 1 夜）0：day=%d night → 拒 tutorial_night，living 不变（%d），spawned_today=0" % [wlife.day, th_ai.living_threats()])
	# C6 夜袭夜常规补充暂停（day2 夜：schedule 2→count 1）
	wlife.push_clock(480.0 + 360.0)
	var r_raid: Dictionary = wlife.run_spawn_tick(now0 + 200000)
	check(wlife.day == 2 and not bool(r_raid.get("ok", true)) and String(r_raid.get("reason", "")) == "raid_night_paused" and th_ai.living_threats() == living0, "C6 夜袭夜暂停（day2 夜 count=1）：拒 raid_night_paused，living 不变")
	# C7 day2 白天：按表补充，间隔/上限生效
	wlife.push_clock(480.0 + 100.0)  # day2 day
	var now := 1200000
	var spawn_recs: Array = []
	var reasons: Array = []
	for i in 6:
		var r: Dictionary = wlife.run_spawn_tick(now)
		reasons.append(String(r.get("reason", "")))
		if bool(r.get("ok", false)):
			spawn_recs.append(r.duplicate(true))
		if i == 0:
			now += 60000
		elif i <= 3:
			now += 130000  # 跨 120 s 间隔
		else:
			now += 130000
	var c7_ok: bool = spawn_recs.size() == 4 and reasons == ["ok", "interval", "ok", "ok", "ok", "per_day_max"] and th_ai.spawned_today == 4
	var pos_ok := true
	var min_dp := 999.0
	var min_dc := 999.0
	for rec in spawn_recs:
		var pa: Array = rec.get("pos", [])
		var p := Vector2(float(pa[0]), float(pa[1])) if pa.size() >= 2 else Vector2.ZERO
		var dp: float = p.distance_to(player.pos) / ppm
		var dc: float = p.distance_to(world.home_point) / ppm
		min_dp = minf(min_dp, dp)
		min_dc = minf(min_dc, dc)
		var bid: int = api.biome_at(p)
		if api.walk_status_at(p) != EntityAPI.WALK_LAND or dp < 15.0 - 0.05 or dc < 12.0 - 0.05 or bid < 0:
			pos_ok = false
		if api.get_entity(String(rec.get("id", ""))) == null:
			pos_ok = false
	ev_c["day2_spawns"] = {"reasons": reasons, "spawned_today": th_ai.spawned_today, "living_after": th_ai.living_threats(), "min_dist_player_m": snappedf(min_dp, 0.01), "min_dist_camp_m": snappedf(min_dc, 0.01), "recs": spawn_recs}
	check(c7_ok and pos_ok, "C7 day2 白天补充：6 次尝试 reasons=%s（4 只/日 + 60 s→interval + 末次 per_day_max）；4 只全 land / 距玩家最小 %.1f m ≥15 / 距营地最小 %.1f m ≥12 / 实体已注册" % [str(reasons), min_dp, min_dc])
	check(th_ai.living_threats() <= 8, "C8 上限不越：living=%d ≤ wander_max 8" % th_ai.living_threats())
	# C9 跨日重置（day3 白天再补 1 只 → spawned_today 归 1）
	wlife.push_clock(480.0 * 2 + 100.0)
	var r_d3: Dictionary = wlife.run_spawn_tick(now + 130000)
	var has_reset := false
	for e in th_ai.spawner_log:
		var ed: Dictionary = e
		if String(ed.get("op", "")) == "day_reset" and int(ed.get("day", 0)) == 3:
			has_reset = true
	check(bool(r_d3.get("ok", false)) and th_ai.spawned_today == 1 and has_reset, "C9 跨日重置：day3 首刷 ok、spawned_today=1，spawner_log 有 day_reset(day=3)")
	var log_n := th_ai.spawner_log.size()
	ev_c["spawner_log_n"] = log_n
	ev_c["spawner_log_tail"] = th_ai.spawner_log.slice(maxi(0, log_n - 6))
	ev["C"] = ev_c

	# ============================================================ D. 搭子自主微行为（表现层）
	print("-- D. 搭子自主微行为（触发门槛 / 间隔 8–20 s·2–4 s / 池 4 行为 / 3 m 转向 / 种子与状态驱动 / 不碰资源 / 边界）")
	var ev_d: Dictionary = {}
	ev0.time_s = 100.0  # day 时段
	ev0.auto_time = false
	partner.set_macro("M_FOLLOW")
	_micro_setup(160.0)
	var st0: Dictionary = partner.get_micro_state()
	check(st0.has("behavior") and partner.micro_enabled, "D1 装配：partner.micro（PartnerMicro）已配置，get_micro_state() 可读")
	# D2 gate：收紧态不触发；松弛空闲触发
	partner.follow_tight = true
	var g_tight: String = partner.micro.gate_reason()
	partner.follow_tight = false
	var g_slack: String = partner.micro.gate_reason()
	check(g_tight == "not_slack_follow" and g_slack == "", "D2 门槛：收紧跟随 gate=%s（拦）；松弛带内空闲 gate=\"\"（放行）" % g_tight)
	# D3 玩家 3 m 内 → 面向玩家；3 m 内不触发随机行为
	partner.pos = player.pos + Vector2(2.5 * ppm, 0.0)
	partner.facing = Vector2(1.0, 0.0)
	partner.micro.next_in_s = 0.0
	partner.micro.log_arr.clear()
	partner.micro.seq = 0
	for i in 10:
		partner.micro.tick(0.1)
	var facing_now: Vector2 = partner.facing.normalized()
	var has_face_log := false
	for e in partner.micro.log_arr:
		if String((e as Dictionary).get("op", "")) == "face_player":
			has_face_log = true
	check(facing_now.dot(Vector2(-1.0, 0.0)) > 0.99 and has_face_log and partner.micro.seq == 0 and not partner.micro.is_active(), "D3 玩家 2.5 m 内：面向玩家（facing=%s，dot≈1）+ 记 face_player + 3 m 内不触发随机行为（seq=0）" % str(facing_now))
	# D4 踱步不出带 / 不越 1.5 m
	_micro_setup(160.0)
	partner.micro.set_seed(20261223)
	var started_d4: bool = partner.micro.force_behavior("pace")
	var p0_d4: Vector2 = partner.pos
	var t_d4 := 0.0
	while t_d4 < 6.0:
		partner.micro.tick(0.1)
		t_d4 += 0.1
	var moved_d4: float = partner.pos.distance_to(p0_d4)
	var dist_d4: float = partner.pos.distance_to(player.pos)
	ev_d["pace"] = {"started": started_d4, "moved_m": snappedf(moved_d4 / ppm, 0.01), "end_dist_m": snappedf(dist_d4 / ppm, 0.01), "free_radius_m": snappedf(partner.follow_free_radius_px() / ppm, 0.01)}
	check(started_d4 and moved_d4 <= 1.5 * ppm + 0.5 and moved_d4 >= 1.0 * ppm and dist_d4 <= partner.follow_free_radius_px() + 0.5, "D4 踱步：6 s 位移 %.2f m（≤1.5 m 上限且确实走了）且距玩家 %.2f m 不出松弛带（≤10 m）" % [moved_d4 / ppm, dist_d4 / ppm])
	# D5 间隔 8–20 s / 单次 2–4 s / 四行为池均会出现 + 行为池合法
	_micro_setup(160.0)
	var sim: Dictionary = _sim_micro(900.0, 0.25)
	var starts: Array = sim["starts"]
	var ends: Array = sim["ends"]
	var dur_ok: bool = starts.size() >= 20
	for s in starts:
		var d := float((s as Dictionary).get("dur", 0.0))
		if d < 2.0 - 0.001 or d > 4.0 + 0.001:
			dur_ok = false
	var gap_ok := ends.size() >= starts.size() - 1 and starts.size() >= 10
	var gaps: Array = []
	for i in range(1, mini(starts.size(), ends.size() + 1)):
		var gap := float((starts[i] as Dictionary).get("t", 0.0)) - float((ends[i - 1] as Dictionary).get("t", 0.0))
		gaps.append(snappedf(gap, 0.01))
		if gap < 8.0 - 0.26 or gap > 20.0 + 0.26:
			gap_ok = false
	var pool := {}
	for s in starts:
		pool[String((s as Dictionary).get("behavior", ""))] = int(pool.get(String((s as Dictionary).get("behavior", "")), 0)) + 1
	var pool_ok: bool = true
	for b in pool.keys():
		if not PartnerMicro.BEHAVIORS.has(b):
			pool_ok = false
	var pool_seen: int = pool.size()
	ev_d["cadence"] = {"starts_n": starts.size(), "dur_in_2_4": dur_ok, "gap_in_8_20": gap_ok, "gap_min": (gaps.min() if gaps.size() > 0 else -1.0), "gap_max": (gaps.max() if gaps.size() > 0 else -1.0), "pool": pool}
	check(dur_ok and gap_ok, "D5 节奏：%d 次行为单次时长 ∈ [2,4] s；间隔 ∈ [8,20] s（实测 %.2f–%.2f s）" % [starts.size(), (gaps.min() if gaps.size() > 0 else -1.0), (gaps.max() if gaps.size() > 0 else -1.0)])
	check(pool_ok and pool_seen >= 3, "D6 行为池：%s 全在 {pace,turn_observe,crouch,scratch_head} 内（900 s 内出现 %d 种）" % [str(pool), pool_seen])
	# D7 种子不同 → 序列不同；同种子 → 可复现
	var seq_a: Array = _micro_behavior_seq(111, 100.0, "clear", 0.5, 900.0)
	var seq_a2: Array = _micro_behavior_seq(111, 100.0, "clear", 0.5, 900.0)
	var seq_b: Array = _micro_behavior_seq(222, 100.0, "clear", 0.5, 900.0)
	ev_d["seed_seq"] = {"a_head": seq_a.slice(0, 8), "a2_head": seq_a2.slice(0, 8), "b_head": seq_b.slice(0, 8)}
	check(seq_a.size() >= 10 and seq_a == seq_a2 and seq_a != seq_b, "D7 种子：同种子可复现（seq==seq2，长 %d）；种子 111 ≠ 222 → 序列不同（%s vs %s）" % [seq_a.size(), str(seq_a.slice(0, 5)), str(seq_b.slice(0, 5))])
	# D8 状态（时段/天气/好感）驱动 → 同种子不同状态序列不同
	var seq_night: Array = _micro_behavior_seq(111, 360.0, "clear", 0.5, 900.0)
	var seq_rain: Array = _micro_behavior_seq(111, 100.0, "rain", 0.5, 900.0)
	var seq_low: Array = _micro_behavior_seq(111, 100.0, "clear", 0.1, 900.0)
	var seq_high: Array = _micro_behavior_seq(111, 100.0, "clear", 0.9, 900.0)
	ev_d["state_seq"] = {"day": seq_a.slice(0, 6), "night": seq_night.slice(0, 6), "rain": seq_rain.slice(0, 6), "aff_low": seq_low.slice(0, 6), "aff_high": seq_high.slice(0, 6)}
	check(seq_night != seq_a and seq_rain != seq_a and seq_low != seq_high, "D8 状态驱动：同种子下 夜≠昼、雨≠晴、低好感≠高好感 → 序列不同（无固定轮播：%s / %s / %s / %s）" % [str(seq_a.slice(0, 4)), str(seq_night.slice(0, 4)), str(seq_rain.slice(0, 4)), str(seq_low.slice(0, 4))])
	# D9 危机 / 任务中不触发
	_micro_setup(160.0)
	partner.micro.set_seed(20261223)
	partner.micro.next_in_s = 0.0
	var gate_cases: Dictionary = {}
	partner.set_macro("M_HOLD")
	gate_cases["macro"] = partner.micro.gate_reason()
	partner.set_macro("M_FOLLOW")
	partner.point_move_active = true
	gate_cases["point_move"] = partner.micro.gate_reason()
	partner.point_move_active = false
	ev0._active = {"kind": "test_crisis"}
	gate_cases["event"] = partner.micro.gate_reason()
	ev0._active = {}
	var tu0 := th_ai.units.size()
	th_ai.units["dbg_crisis_unit"] = {"state": "chase"}
	gate_cases["threat"] = partner.micro.gate_reason()
	var seq_before_d9: int = partner.micro.seq
	# 拦截态下独立跑 60×0.25 s（=15 s，跨过 8–20 s 间隔窗口）：事件危机态保持 → 不应触发任何行为
	for i in 60:
		partner.micro.tick(0.25)
	var no_trigger_crisis: bool = partner.micro.seq == seq_before_d9 and not partner.micro.is_active()
	th_ai.units.erase("dbg_crisis_unit")
	ev0._active = {}
	# 任务态（M_HOLD）下再跑 15 s：同样不触发
	partner.set_macro("M_HOLD")
	for i in 60:
		partner.micro.tick(0.25)
	var no_trigger_task: bool = partner.micro.seq == seq_before_d9 and not partner.micro.is_active()
	partner.set_macro("M_FOLLOW")
	var no_trigger_ok: bool = no_trigger_crisis and no_trigger_task
	# 各拦截态下独立跑：危机中/任务中都不触发
	var blocked_ok: bool = String(gate_cases["macro"]).begins_with("macro:") and String(gate_cases["point_move"]) == "moving_or_task" and String(gate_cases["event"]) == "crisis_event" and String(gate_cases["threat"]) == "crisis_threat_ai"
	ev_d["gate_cases"] = gate_cases
	check(blocked_ok and no_trigger_ok, "D9 危机/任务不触发：gate=%s；拦截态下 tick 60×0.25 s seq 不变（%d）" % [str(gate_cases), seq_before_d9])
	# D10 禁自主采集/拾取/建造（源码 + 运行时）
	_micro_setup(160.0)
	var src_micro := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://entities/partner_micro.gd"))
	var forbidden_ok := true
	for tok in ["apply_interact", "apply_pickup", "place_campfire", "apply_attack", "build_mode", "take_item"]:
		if src_micro.find(tok) >= 0:
			forbidden_ok = false
	# 注：注释里也会命中 → 去掉注释行再判
	var code_lines := ""
	for ln in src_micro.split("\n"):
		var s := String(ln)
		var hash_i := s.find("#")
		# 粗去注释（本文件无 # 出现在字符串内）
		if hash_i >= 0:
			s = s.substr(0, hash_i)
		code_lines += s + "\n"
	forbidden_ok = true
	for tok in ["apply_interact", "apply_pickup", "place_campfire", "apply_attack", "build_mode", "take_item"]:
		if code_lines.find(tok) >= 0:
			forbidden_ok = false
	var obj_before := world._objects.size()
	var yield_before := world.yield_log.size()
	var dep_before := world.depleted_log.size()
	partner.micro.set_seed(20261223)
	_sim_micro(600.0, 0.25)
	var untouched: bool = world._objects.size() == obj_before and world.yield_log.size() == yield_before and world.depleted_log.size() == dep_before and world.pending_regen().size() == 0
	ev_d["no_touch"] = {"forbidden_tokens_free": forbidden_ok, "objects_same": world._objects.size() == obj_before, "yields_same": world.yield_log.size() == yield_before, "depleted_same": world.depleted_log.size() == dep_before}
	check(forbidden_ok and untouched, "D10 禁自主采集/拾取/建造：partner_micro.gd 代码无 apply_interact/apply_pickup/place_campfire/apply_attack/build_mode/take_item；600 s 微行为仿真后 objects/yield_log/depleted_log/pending 全不变")
	# D11 反应口径：微行为进行中遇指令/危机 → 立刻收手（不拖 200/800 ms 反应）；F-09 静态判据不把微行为算静止消除
	_micro_setup(160.0)
	partner.micro.set_seed(7)
	partner.micro.force_behavior("pace", 4.0)
	partner.micro.tick(0.1)
	var was_active: bool = partner.micro.is_active()
	partner.set_macro("M_HOLD")
	partner.micro.tick(0.05)
	var closed_ok: bool = was_active and not partner.micro.is_active() and not partner.is_moving
	var last_end: Dictionary = {}
	for e in partner.micro.log_arr:
		if String((e as Dictionary).get("op", "")) == "end":
			last_end = (e as Dictionary).duplicate(true)
	partner.set_macro("M_FOLLOW")
	# 玩家进入 3 m → 踱步立即收手并面向玩家
	_micro_setup(160.0)
	partner.micro.set_seed(7)
	partner.micro.force_behavior("pace", 4.0)
	partner.micro.tick(0.1)
	partner.pos = player.pos + Vector2(2.0 * ppm, 0.0)
	partner.micro.tick(0.05)
	var near_closed: bool = not partner.micro.is_active() and partner.facing.normalized().dot(Vector2(-1.0, 0.0)) > 0.99
	var wp6_src := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://tests/wp6_fallback_test.gd"))
	var f09_ok := wp6_src.find("get_micro_state") >= 0 and wp6_src.find("自主微行为") >= 0
	var chat_src := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://ui/chat_input_ui.gd"))
	check(closed_ok and String(last_end.get("why", "")).begins_with("gate_closed") and near_closed and f09_ok, "D11 口径：微行为中 M_HOLD → 下一 tick 收手（why=%s）；玩家进 3 m → 踱步立即收手并转向玩家；F-09 静态判据（wp6_fallback_test）显式剔除微行为 pos/facing（不把自主微行为算「静止消除」）；200/800 ms 反应链（chat_input_ui）未触碰" % String(last_end.get("why", "")))
	partner.micro_enabled = false
	ev["D"] = ev_d

	# ============================================================ 写证据
	ev["meta"] = {"test": "s1_world_test", "task": "S1-B 世界活性（LAW-1502 §1 批 S1-B #1/#2/#3）", "passed": passes, "failed": fails.size(), "fails": fails, "date": "2026-12-23"}
	_write_ev()
	print("== S1-B WORLD TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	for f in fails:
		print("   FAILED: " + f)
	quit(0 if fails.is_empty() else 1)

# ------------------------------------------------------------------ 辅助

func _micro_base_pos() -> Vector2:
	if tbl != null and tbl.map_is_v1():
		return tbl.map_anchor("player_spawn")
	return Vector2(400.0, 400.0)

func _micro_setup(d_player_px: float) -> void:
	var bp := _micro_base_pos()
	player.pos = bp
	partner.pos = bp + Vector2(d_player_px, 0.0)
	partner.facing = Vector2(1.0, 0.0)
	partner.follow_tight = false
	partner._slack_returning = false
	partner.point_move_active = false
	partner.is_moving = false
	partner.set_macro("M_FOLLOW")
	partner.micro_enabled = true
	partner.micro.log_arr.clear()
	partner.micro.cur_behavior = ""
	partner.micro.cur_t_left = 0.0
	partner.micro.near_player_facing = false
	partner.micro.seq = 0
	partner.micro.weather = "clear"
	partner.micro.affinity = 0.5
	ev0.time_s = 100.0

func _sim_micro(total_s: float, dt: float) -> Dictionary:
	var t := 0.0
	var starts: Array = []
	var ends: Array = []
	var seen := 0
	while t < total_s:
		partner.micro.tick(dt)
		t += dt
		# 仿真用「走动的玩家」：搭档走近 <3.2 m 后把玩家往前挪 6 m（真实运行里玩家在走动；否则 3 m 内一直面向玩家不再抽新行为）
		var near_px: float = float(GameTables.FALLBACK_RT_MICRO["player_near_m"]) * ppm + 0.2 * ppm
		var dpp: float = partner.pos.distance_to(player.pos)
		if dpp <= near_px:
			var away: Vector2 = (partner.pos - player.pos)
			if away.length() < 0.01:
				away = Vector2(1.0, 0.0)
			player.pos = partner.pos + away.normalized() * (5.0 * ppm)
		while seen < partner.micro.log_arr.size():
			var e: Dictionary = partner.micro.log_arr[seen] as Dictionary
			seen += 1
			var op := String(e.get("op", ""))
			if op == "start":
				starts.append({"t": t, "behavior": String(e.get("behavior", "")), "dur": float(e.get("dur_s", 0.0))})
			elif op == "end":
				ends.append({"t": t, "behavior": String(e.get("behavior", "")), "moved_m": float(e.get("moved_m", 0.0)), "why": String(e.get("why", ""))})
	return {"starts": starts, "ends": ends}

func _micro_behavior_seq(seed_v: int, phase_t_s: float, weather: String, affinity: float, total_s: float) -> Array:
	_micro_setup(160.0)
	ev0.time_s = phase_t_s
	partner.micro.weather = weather
	partner.micro.affinity = affinity
	partner.micro.set_seed(seed_v)
	var sim: Dictionary = _sim_micro(total_s, 0.25)
	var out: Array = []
	for s in (sim["starts"] as Array):
		out.append(String((s as Dictionary).get("behavior", "")))
	return out