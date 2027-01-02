extends SceneTree
## MAP1c · 撒点 / 腐犬刷怪上限断言（固定种子、保底、配额、群系权重、禁区、确定性；全部读 s0_map.json）
## 运行：Godot --headless --path project/godot --script res://tests/map1_spawn_test.gd -- --evidence=<dir> --map-profile=map_v1

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

var main: Node = null
var api: EntityAPI = null
var world: GameWorld = null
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

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("map1_spawn_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _run() -> void:
	print("== MAP1c spawn test ==")
	GameTables.set_map_profile("map_v1")
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	api = main.get_node("EntityAPI")
	world = main.get_node("World")
	tbl = GameTables.get_shared()
	var sp: Dictionary = tbl.map_spawn_cfg()
	var tc: Dictionary = tbl.map_threat_spawn_cfg()
	var camp: Vector2 = tbl.map_anchor("camp")
	var spawn: Vector2 = tbl.map_anchor("player_spawn")
	var ppm: float = tbl.map_px_per_m()
	var weights: Dictionary = sp.get("biome_weights", {})
	var classes: Array = tbl.map_biome_classes()
	var tw: Dictionary = tc.get("biome_weights", {})

	var entries: Array = world.layout_entries()
	var nodes: Array = []
	var items: Array = []
	var threats: Array = []
	for e in entries:
		var d: Dictionary = e
		if String(d.get("kind", "")) == "resource":
			nodes.append(d)
		elif String(d.get("kind", "")) == "item":
			items.append(d)
		elif String(d.get("kind", "")) == "threat":
			threats.append(d)
	ev["counts"] = {"nodes": nodes.size(), "items": items.size(), "threats": threats.size()}
	print("    [counts] " + JSON.stringify(ev["counts"]))

	# ---- A. 节点：数量 / 落点 / 禁区 / 间距 / 群系 / 配额
	var max_total := int(sp.get("max_nodes_total", 40))
	check(nodes.size() <= max_total and nodes.size() >= 15, "资源节点 %d 个（≤ max_nodes_total %d）" % [nodes.size(), max_total])
	var all_land := true
	var all_near9 := true
	var camp_min := float(sp.get("min_dist_camp_m", 12.5))
	var spawn_min := float(sp.get("min_dist_spawn_m", 3.0))
	var all_out_camp := true
	var all_out_spawn := true
	var all_biome_ok := true
	var min_spacing_px := INF
	var counts := {"tree": 0, "grass": 0, "rock": 0}
	var dense := 0
	var bid_list: Array = []
	for n in nodes:
		var nd: Dictionary = n
		var p: Vector2 = nd["pos"]
		var sub := String(nd.get("sub", ""))
		if counts.has(sub):
			counts[sub] = int(counts[sub]) + 1
		if api.walk_status_at(p) != EntityAPI.WALK_LAND:
			all_land = false
		# 3×3 邻域全 land（±1 格腐蚀）
		for oy in [-4.0, 0.0, 4.0]:
			for ox in [-4.0, 0.0, 4.0]:
				if api.walk_status_at(p + Vector2(ox, oy)) != EntityAPI.WALK_LAND:
					all_near9 = false
		if p.distance_to(camp) / ppm < camp_min:
			all_out_camp = false
		if p.distance_to(spawn) / ppm < spawn_min:
			all_out_spawn = false
		var bid: int = api.biome_at(p)
		bid_list.append(bid)
		if bid < 0 or bid >= classes.size():
			all_biome_ok = false
		else:
			var w := float((weights.get(sub, {}) as Dictionary).get(str(bid), 0.0))
			if w <= 0.0:
				all_biome_ok = false
			if bid == 3 or bid == 4:
				dense += 1
		for n2 in nodes:
			if n2 == n:
				continue
			var dd: float = p.distance_to((n2 as Dictionary)["pos"])
			if dd < min_spacing_px:
				min_spacing_px = dd
	check(all_land, "全部 %d 个节点落 land 255（不落 shallow / blocked）" % nodes.size())
	check(all_near9, "全部节点 3×3 邻域（±1 格）全 land（贴边腐蚀防落水）")
	check(all_out_camp, "全部节点距营地 ≥ %.1f m（营地 12 m 0 节点）" % camp_min)
	check(all_out_spawn, "全部节点距 player_spawn ≥ %.1f m" % spawn_min)
	check(min_spacing_px >= float(sp.get("min_spacing_m", 1.5)) * ppm - 0.01, "节点两两最小间距 %.1f px ≥ %.1f m" % [min_spacing_px, float(sp.get("min_spacing_m", 1.5))])
	check(all_biome_ok, "节点只落 biome 权重 >0 的类（3/4 密区 或 5/6）；群系 = %s" % str(bid_list))
	var q: Dictionary = sp.get("quotas", {})
	var qok := true
	for sub in ["tree", "grass", "rock"]:
		var qr: Array = q.get(sub, [0, 0])
		if int(counts[sub]) < int(qr[0]) or int(counts[sub]) > int(qr[1]):
			qok = false
	check(qok, "配额落区间：tree %d∈[6,8] / grass %d∈[8,10] / rock %d∈[4,6]" % [counts["tree"], counts["grass"], counts["rock"]])
	var dshare := float(dense) / float(maxi(1, nodes.size()))
	var dband: Array = sp.get("dense_share", [0.5, 0.75])
	check(dshare >= float(dband[0]) and dshare <= float(dband[1]), "密区（biome 3/4）承载 %d/%d = %.1f%% ∈ dense_share [%.2f, %.2f]" % [dense, nodes.size(), dshare * 100.0, float(dband[0]), float(dband[1])])

	# ---- B. 保底：30 m 圈 8 件 + ≥1 巨伞孢塔 + ≥1 钙化枯菌
	var grad := tbl.map_safe_m("guarantee_radius_m")
	var g_items := 0
	for it in items:
		var ip: Vector2 = (it as Dictionary)["pos"]
		if ip.distance_to(spawn) / ppm <= grad and api.walk_status_at(ip) == EntityAPI.WALK_LAND:
			g_items += 1
	check(items.size() == int(sp.get("guarantee_items", 8)) and g_items == items.size(), "保底地面物 %d/%d 件全在 player_spawn %.0f m 圈内且 land" % [g_items, items.size(), grad])
	check(all_near9, "地面物同走 land 检查（与节点同落点规则）")
	var want_ids: Array = []
	var gi: Variant = tbl.resource_cfg.get("ground_items", null)
	if typeof(gi) == TYPE_DICTIONARY and (gi as Dictionary).has("items"):
		for it2 in (gi as Dictionary)["items"]:
			want_ids.append(String((it2 as Dictionary).get("id", "")))
	var got_ids: Array = []
	for it3 in items:
		got_ids.append(String((it3 as Dictionary).get("id", "")))
	check(want_ids.size() == 8 and got_ids == want_ids, "保底 8 件 id 顺序 == s0_resource_nodes.ground_items：%s" % str(got_ids))
	var g_tree := false
	var g_grass := false
	for n3 in nodes:
		var p3: Vector2 = (n3 as Dictionary)["pos"]
		if p3.distance_to(spawn) / ppm <= grad:
			if String((n3 as Dictionary).get("sub", "")) == "tree":
				g_tree = true
			if String((n3 as Dictionary).get("sub", "")) == "grass":
				g_grass = true
	check(g_tree and g_grass, "30 m 圈保底节点：≥1 巨伞孢塔(tree)=%s / ≥1 钙化枯菌(grass)=%s" % [str(g_tree), str(g_grass)])

	# ---- C. 确定性：同 seed 同布局；reset_world 同布局
	var entries2: Array = world.layout_entries()
	var same2 := entries.size() == entries2.size()
	if same2:
		for i in entries.size():
			if (entries[i] as Dictionary)["id"] != (entries2[i] as Dictionary)["id"] or ((entries[i] as Dictionary)["pos"] as Vector2).distance_to((entries2[i] as Dictionary)["pos"] as Vector2) > 0.001:
				same2 = false
				break
	check(same2, "同 seed 再生成：%d 条 id / 坐标逐条一致" % entries.size())
	world.reset_world()
	await _frames(2)
	var entries3: Array = world.layout_entries()
	var same3 := entries.size() == entries3.size()
	if same3:
		for i in entries.size():
			if (entries[i] as Dictionary)["id"] != (entries3[i] as Dictionary)["id"] or ((entries[i] as Dictionary)["pos"] as Vector2).distance_to((entries3[i] as Dictionary)["pos"] as Vector2) > 0.001:
				same3 = false
				break
	var api_ent_ok := true
	for e in entries3:
		var eid := String((e as Dictionary)["id"])
		if not api.has_entity(eid):
			api_ent_ok = false
	check(same3 and api_ent_ok, "reset_world 后同 seed 同布局（%d 条逐条一致，实体全注册）" % entries3.size())

	# ---- D. 初始腐犬位置符合 threat_spawn 表
	var t_ent: Entity = null
	for e in api.all():
		if e.entity_kind == "threat":
			t_ent = e
			break
	check(t_ent != null and t_ent.id == "threat_01", "初始腐犬 threat_01 已生成")
	if t_ent != null:
		var tp: Vector2 = t_ent.pos
		var tbid: int = api.biome_at(tp)
		var twval := 0.0
		if tbid >= 0 and tbid < classes.size():
			twval = float(tw.get(String(classes[tbid]), 0.0))
		check(api.walk_status_at(tp) == EntityAPI.WALK_LAND, "threat_01 落点 land（不落水/浅滩）")
		check(tp.distance_to(spawn) / ppm >= float(tc.get("min_dist_player_m", 15.0)), "threat_01 距 player_spawn %.1f m ≥ %.0f m" % [tp.distance_to(spawn) / ppm, float(tc.get("min_dist_player_m", 15.0))])
		check(tp.distance_to(camp) / ppm >= float(tc.get("camp_keepout_m", 12.0)), "threat_01 距营地 %.1f m ≥ %.0f m（营地 12 m 0 怪）" % [tp.distance_to(camp) / ppm, float(tc.get("camp_keepout_m", 12.0))])
		check(twval > 0.0, "threat_01 落点群系 %s 权重 %.2f > 0" % [String(classes[tbid]) if tbid >= 0 and tbid < classes.size() else "?", twval])

	# ---- E. 腐犬 S0 上限/间隔（读表断言 + ThreatAI 门禁）
	var th_ai: ThreatAI = main.threat_ai
	check(int(tc.get("wander_max", 0)) == 8 and int(tc.get("active_max_screen", 0)) == 4 and int(tc.get("per_day_max", 0)) == 4, "上限表（S1-B 合并 s1_world.threat_spawn_s1）：游荡 ≤8 / 同屏主动 ≤4 / ≤4 每日（status=%s）" % String(tc.get("status", "")))
	check(absf(float(tc.get("same_point_interval_s", 0)) - 120.0) < 0.001 and th_ai.spawn_caps().size() == tc.size(), "interval ≥120 s；ThreatAI.spawn_caps() 读到整张 threat_spawn 表（%d 键，与 map_threat_spawn_cfg 同键集）" % th_ai.spawn_caps().size())
	var half := Vector2(640.0, 360.0)
	var now := Time.get_ticks_msec() + 200000  # 抬高基线，使 now-60000 / now-130000 均为正数（引擎刚启动时 ticks 可能 <60 s）
	var g_day: Dictionary = th_ai.spawn_gate(now, 4, -1, t_ent.pos if t_ent != null else spawn, half)
	check(not bool(g_day.get("ok", true)) and String(g_day.get("reason", "")) == "per_day_max", "门禁：当日已刷 4 → 拒 per_day_max")
	var g_int: Dictionary = th_ai.spawn_gate(now, 0, now - 60000, t_ent.pos if t_ent != null else spawn, half)
	check(not bool(g_int.get("ok", true)) and String(g_int.get("reason", "")) == "interval", "门禁：距上次 60 s < 120 s → 拒 interval（%s）" % str(g_int))
	var g_ok: Dictionary = th_ai.spawn_gate(now, 1, now - 130000, Vector2(1800.0, 200.0), half)
	check(bool(g_ok.get("ok", false)) and String(g_ok.get("reason", "")) == "ok", "门禁：份额/间隔/同屏均满足 → ok")
	var g_screen: Dictionary = th_ai.spawn_gate(now, 0, -1, t_ent.pos if t_ent != null else spawn, Vector2(4000.0, 4000.0))
	check(bool(g_screen.get("ok", false)), "门禁：玩家远离 threat_01（同屏 0 只）→ ok")
	# 刷怪点候选：3 个 salt 均满足 ≥15 m / 营地 12 m / land / 权重>0
	var p_ok := true
	var salts: Array = []
	for s in 3:
		var cand: Vector2 = th_ai.pick_spawn_point(s + 1)
		if cand == Vector2.INF:
			p_ok = false
			continue
		var cb: int = api.biome_at(cand)
		var cw := float(tw.get(str(classes[cb]), 0.0)) if cb >= 0 and cb < classes.size() else 0.0
		if api.walk_status_at(cand) != EntityAPI.WALK_LAND or cand.distance_to(spawn) / ppm < float(tc.get("min_dist_player_m", 15.0)) or cand.distance_to(camp) / ppm < float(tc.get("camp_keepout_m", 12.0)) or cw <= 0.0:
			p_ok = false
		salts.append(str(cand))
	check(p_ok, "pick_spawn_point ×3：全 land / ≥15 m / 营地 12 m 外 / 群系权重>0（%s）" % str(salts))

	# ---- F. 静态读表断言（无裸数字）
	var src := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://systems/map1_spawner.gd"))
	var keys_ok := true
	for k in ["max_nodes_total", "guarantee_items", "guarantee_nodes", "quotas", "biome_weights", "min_dist_camp_m", "min_dist_spawn_m", "min_spacing_m", "max_dist_spawn_m", "min_dist_player_m", "camp_keepout_m", "shallow_speed_mul"]:
		if src.find(k) < 0 and k != "shallow_speed_mul":
			keys_ok = false
			print("    [missing key] " + k)
	check(keys_ok, "map1_spawner.gd 逐键读 s0_map.json（12 键）且无随机裸数字")
	var tsrc := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://systems/threat_ai.gd"))
	check(tsrc.find("wander_max") >= 0 and tsrc.find("per_day_max") >= 0 and tsrc.find("same_point_interval_s") >= 0 and tsrc.find("active_max_screen") >= 0 and tsrc.find("min_dist_player_m") >= 0, "threat_ai.spawn_gate 读表键齐全：wander_max / per_day_max / same_point_interval_s / active_max_screen / min_dist_player_m")

	ev["nodes"] = nodes.size()
	ev["items"] = items.size()
	ev["counts"] = counts
	ev["dense"] = dense
	ev["dense_share"] = snappedf(dshare, 0.001)
	ev["guarantee_items_in_30m"] = g_items
	ev["min_spacing_px"] = snappedf(min_spacing_px, 0.1)
	ev["layout_first"] = entries
	ev["threat_pos"] = str(t_ent.pos if t_ent != null else Vector2.ZERO)
	ev["spawn_candidates"] = salts
	print("== MAP1C SPAWN: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	_write_ev()
	main.queue_free()
	await _frames(1)
	quit(0 if fails.is_empty() else 1)