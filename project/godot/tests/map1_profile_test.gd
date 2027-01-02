extends SceneTree
## MAP1a · 地图档位解耦断言（s0_map.json 唯一真源；RC2：S1 默认 map2_v1 / map_v1 回归档 / fixture_wp9 冻结）
## 运行：Godot --headless --path project/godot --script res://tests/map1_profile_test.gd -- --evidence=<dir>
## 断言：① s0_map.json.active == "map2_v1"（S1 默认档）；② map_v1 数值与美术定稿 20261223_map_v1 一致（rect/anchors/thresholds/shallow/spawn/threat）；
##       ③ fixture_wp9 冻结旧值（rect 1216×520、anchors 旧 SPAWN/HOME、LAYOUT 20 条）；④ --script 默认落 fixture，--map-profile=map_v1 可强制；
##       ⑤ s0_art_ground.json / s0_world.json 未改（profile 优先于 art_ground）；⑥ 消费方已改读 profile（静态扫描标志）；
##       ⑦ RC2 map2_v1 默认启动：4096×2560 / 4 块 + 3 connector / 9 类 biome / no_build_rects 3 条 / 夜袭 5 口 / 精英 marker (3072,1920)。

var fails: Array[String] = []
var passes: int = 0
var ev_dir: String = ""
var ev: Dictionary = {}

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			ev_dir = String(a).substr("--evidence=".length())
	call_deferred("_run")

func _arr_eq(v: Variant, want: Array) -> bool:
	if typeof(v) != TYPE_ARRAY or (v as Array).size() != want.size():
		return false
	for i in want.size():
		if absf(float((v as Array)[i]) - float(want[i])) > 0.0001:
			return false
	return true

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("map1_profile_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _run() -> void:
	print("== MAP1a profile test ==")
	var t: GameTables = GameTables.reload_shared()
	var mapcfg: Dictionary = t.map_cfg

	# ---- A. s0_map.json 结构 / 正式出口（RC2：S1 默认 map2_v1；map_v1 保留为 --map-profile=map_v1 回归档；fixture_wp9 冻结）
	check(GameTables.map_active() == "map2_v1", "s0_map.json::active == \"map2_v1\"（S1 默认 128×80m MAP2 档）")
	var profs: Dictionary = mapcfg.get("profiles", {})
	check(profs.has("map2_v1") and profs.has("map_v1") and profs.has("fixture_wp9"), "profiles 含 map2_v1 / map_v1 / fixture_wp9 三档")
	var p1: Dictionary = (profs.get("map_v1", {}) as Dictionary)
	var p2: Dictionary = (profs.get("map2_v1", {}) as Dictionary)
	var pf: Dictionary = (profs.get("fixture_wp9", {}) as Dictionary)
	check(String(p1.get("layout", "")) == "seeded" and String(pf.get("layout", "")) == "frozen" and String(p2.get("layout", "")) == "blocks", "map_v1 layout=seeded / map2_v1 layout=blocks / fixture_wp9 layout=frozen")
	var p2_cls: Array = p2.get("biome_classes", []) as Array
	var p2_rgb: Array = p2.get("biome_rgb", []) as Array
	check(p2_cls.size() == 9 and String(p2_cls[8]) == "connector_deck" and p2_rgb.size() == 9 and _arr_eq(p2_rgb[8], [196, 136, 72]) and int((p2.get("biome_tier", {}) as Dictionary).get("connector_deck", -1)) == 0, "map2_v1 biome 9 类：末位 connector_deck / rgb [196,136,72] / tier 0")
	var p2w: Dictionary = ((p2.get("spawn", {}) as Dictionary).get("biome_weights", {}) as Dictionary)
	var w8_ok := true
	for sub in ["tree", "grass", "rock"]:
		var wd: Dictionary = p2w.get(sub, {}) as Dictionary
		if not wd.has("8") or absf(float(wd.get("8", -1.0))) > 0.0001:
			w8_ok = false
	var p2tc: Dictionary = (p2.get("threat_spawn", {}) as Dictionary)
	check(w8_ok and absf(float((p2tc.get("biome_weights", {}) as Dictionary).get("connector_deck", -1.0))) < 0.0001, "map2_v1 spawn/threat biome_weights：第 9 类（8 / connector_deck）权重 = 0（不撒点不刷怪）")
	var scfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../config/s1_map2.json").simplify_path()))
	check(scfg.has("biome_classes") and (scfg.get("biome_classes", []) as Array).size() == 9 and String((scfg.get("biome_classes", []) as Array)[8]) == "connector_deck" and (scfg.get("biome_rgb", []) as Array).size() == 9 and _arr_eq((scfg.get("biome_rgb", []) as Array)[8], [196, 136, 72]), "s1_map2.json biome_classes/biome_rgb 9 项（末位 connector_deck [196,136,72]）")

	# ---- B. 默认档位规则（--script → fixture；--map-profile=force → 指定档）
	GameTables._map_profile = ""
	var nm0: String = GameTables.map_profile_name()
	check(nm0 == "fixture_wp9", "--script 回归入口默认落 fixture_wp9（实得 %s）" % nm0)
	GameTables.set_map_profile("map_v1")
	check(GameTables.map_profile_name() == "map_v1" and t.map_is_v1(), "set_map_profile(\"map_v1\") → 正式档生效")

	# ---- C. map_v1 真源数值（美术定稿 20261223_map_v1）
	var r1: Rect2 = t.map_rect()
	check(r1 == Rect2(0.0, 0.0, 2048.0, 1280.0), "map_v1 world_rect = [0,0,2048,1280]（实得 %s）" % str(r1))
	check(absf(t.map_px_per_m() - 32.0) < 0.0001, "map_v1 px_per_m = 32.0")
	check(t.map_anchor("camp") == Vector2(1112.0, 660.0), "map_v1 camp = (1112,660)")
	check(t.map_anchor("player_spawn") == Vector2(1112.0, 576.0), "map_v1 player_spawn = (1112,576)")
	check(t.map_anchor("partner_spawn") == Vector2(1076.0, 596.0), "map_v1 partner_spawn = (1076,596)")
	check(absf(t.map_safe_m("camp_build_radius_m") - 8.0) < 0.0001 and absf(t.map_safe_m("camp_settle_radius_m") - 12.0) < 0.0001, "map_v1 营地 8 m 建造圈 / 12 m 踩实圈")
	var g1: Dictionary = t.map_ground()
	check(String(g1.get("mode", "")) == "single" and String(g1.get("path", "")).ends_with("map1_ground_baked_2048x1280.png"), "map_v1 ground 单图 map1_ground_baked_2048x1280.png（profile 优先于 s0_art_ground.json）")
	check(t.map_walkmask_path().ends_with("map1_walkmask_512x320.png") and t.map_walkmask_size() == Vector2i(512, 320) and absf(t.map_walkmask_cell_px() - 4.0) < 0.0001, "map_v1 walkmask 512×320 / 1 格=4 px")
	var th: Dictionary = t.map_walk_thresholds()
	check(int(th.get("land_min", 0)) == 250 and int(th.get("shallow_min", 0)) == 64 and int(th.get("shallow_max", 0)) == 192, "walk 判读阈值 ≥250 land / 64..192 shallow / 其余 blocked")
	check(absf(t.map_shallow_speed_mul() - 0.6) < 0.0001, "浅水 speed_mul = 0.6")
	check(t.map_biome_mask_path().ends_with("map1_biome_mask_512x320.png") and t.map_biome_classes().size() == 8, "biome mask 512×320 / 8 类")
	var mk: Dictionary = t.map_markers()
	check(_arr_eq(mk.get("raid_entry_nw", []), [302, 430]) and _arr_eq(mk.get("raid_entry_se", []), [1826, 842]) and _arr_eq(mk.get("elite_scorched_01", []), [1298, 682]), "markers（S0 只落表不消费）：NW/SE/elite")
	var sp: Dictionary = t.map_spawn_cfg()
	check(String(sp.get("status", "")) in ["pending_glm", "planner_confirmed"], "spawn 数值已落表并标状态：%s（GLM 回执 62 追认后 planner_confirmed）" % String(sp.get("status", "")))
	check(int(sp.get("max_nodes_total", 0)) == 40 and int(sp.get("guarantee_items", 0)) == 8, "spawn: max_nodes_total=40 / guarantee_items=8")
	var tc: Dictionary = t.map_threat_spawn_cfg()
	check(String(tc.get("status", "")) in ["pending_glm", "planner_confirmed"], "threat_spawn 已落表标状态：%s" % String(tc.get("status", "")))
	# S1-B（LAW-1502 §1 · A-069-GLM §3b）：有效上限 = map_v1 基底（5/3/2 保留在 map_threat_spawn_base_cfg）+ s1_world.json::threat_spawn_s1 覆盖 → 8/4/4
	check(int(tc.get("wander_max", 0)) == 8 and int(tc.get("active_max_screen", 0)) == 4 and int(tc.get("per_day_max", 0)) == 4 and absf(float(tc.get("same_point_interval_s", 0)) - 120.0) < 0.0001 and absf(float(tc.get("min_dist_player_m", 0)) - 15.0) < 0.0001 and absf(float(tc.get("camp_keepout_m", 0)) - 12.0) < 0.0001, "威胁上限（S1 有效表）：≤8 游荡 / ≤4 同屏 / ≤4 日 / ≥120 s / ≥15 m / 营地 12 m")
	var tcb: Dictionary = t.map_threat_spawn_base_cfg()
	check(int(tcb.get("wander_max", 0)) == 5 and int(tcb.get("active_max_screen", 0)) == 3 and int(tcb.get("per_day_max", 0)) == 2, "s0_map profile 基底仍为 S0 旧口径 5/3/2（只读留档，被 s1_world.threat_spawn_s1 覆盖）")
	check(tc.has("seed") and (tc.get("biome_weights", {}) as Dictionary).size() >= 8, "合并后保留 map profile 的 seed 与 biome_weights（s1_world.threat_spawn_s1 只给六键数值）")
	check(t.map_biome_classes().size() == 8 and (p1.get("biome_rgb", []) as Array).size() == 8, "map_v1 档 biome 仍 8 类 / 8 色（回归口径，0–7 值不变）")

	# ---- C2. RC2：map2_v1 默认启动断言（128×80m / 四块 + 三渡口 / 9 类 biome / 禁建红区 / 夜袭 5 口 + 精英 marker）
	GameTables.set_map_profile("map2_v1")
	check(t.map_is_map2() and t.map_mask_active(), "set_map_profile(\"map2_v1\") → MAP2 档生效（走掩码档）")
	var r2: Rect2 = t.map_rect()
	check(r2 == Rect2(0.0, 0.0, 4096.0, 2560.0), "map2_v1 world_rect = [0,0,4096,2560]（128×80 m，实得 %s）" % str(r2))
	check(absf(t.map_px_per_m() - 32.0) < 0.0001 and absf(t.map_camera_zoom() - 1.2) < 0.0001, "map2_v1 px_per_m=32.0 / camera_zoom=1.2")
	check(t.map_biome_classes().size() == 9 and String(t.map_biome_classes()[8]) == "connector_deck", "map2_v1 运行档 biome_classes = 9 类（末位 connector_deck）")
	var blocks: Array = t.map2_blocks()
	var present := 0
	for b in blocks:
		if bool((b as Dictionary).get("present", false)):
			present += 1
	check(present == 4, "map2_v1 块 present=true ×4（core + myco_forest + marsh + scorch_waste，实得 %d）" % present)
	var conns: Array = t.map2_connectors()
	var conn_ok := conns.size() == 3
	for c in conns:
		if not bool((c as Dictionary).get("present", false)):
			conn_ok = false
	check(conn_ok and t.map2_connectors_manifest_loaded(), "map2_v1 三渡口 connector 就位且 manifest 已加载")
	var nbr: Array = t.map2_no_build_rects()
	check(nbr.size() == 3 and nbr.has(Rect2(1856, 448, 256, 256)) and nbr.has(Rect2(777, 1088, 256, 256)) and nbr.has(Rect2(1920, 1360, 256, 256)), "map2_v1 no_build_rects 3 条 = 三渡口 rect（禁建红区，实得 %s）" % str(nbr))
	check(t.map_anchor("camp") == Vector2(1112, 660) and t.map_anchor("player_spawn") == Vector2(1112, 576) and t.map_anchor("partner_spawn") == Vector2(1076, 596), "T-086 map2_v1 营地/出生三锚点（A-109-PLAN 竖三带零搬迁 (1112,660)/(1112,576)/(1076,596)，x<40 落 wl 带）")
	check(t.map2_iron_nodes().size() == 4, "map2_v1 锈铁矿 4 锚点（manifest）")
	var eps: Array = t.raid_entry_points()
	var ep_pos: Array = []
	for e in eps:
		ep_pos.append((e as Dictionary).get("pos", Vector2.ZERO))
	check(eps.size() == 5 and ep_pos.has(Vector2(3072, 60)) and ep_pos.has(Vector2(60, 1980)) and ep_pos.has(Vector2(4036, 1980)) and ep_pos.has(Vector2(302, 430)) and ep_pos.has(Vector2(1826, 842)), "map2_v1 夜袭入口 5 口：NW(302,430)/SE(1826,842)/NE(3072,60)/SW(60,1980)/SE右(4036,1980)，实得 %s" % str(ep_pos))
	check(t.map2_elite_point() == Vector2(3072, 1920), "MAP2 精英 marker = (3072,1920)")
	var tc2: Dictionary = t.map_threat_spawn_cfg()
	check(String(tc2.get("status", "")) == "planner_confirmed" and int(tc2.get("wander_max", 0)) == 8 and int(tc2.get("active_max_screen", 0)) == 4 and int(tc2.get("per_day_max", 0)) == 4 and absf(float(tc2.get("camp_keepout_m", 0)) - 12.0) < 0.0001, "map2_v1 威胁上限有效值 8/4/4（s1_world 六键覆盖仍生效）")
	var sp2: Dictionary = t.map_spawn_cfg()
	check(not sp2.is_empty() and int(sp2.get("max_nodes_total", 0)) == 40 and int(sp2.get("guarantee_items", 0)) == 8, "map2_v1 spawn 表就位（max_nodes_total=40 / guarantee_items=8，核心块撒点沿用 map_v1 口径）")
	# map_v1 回归档：夜袭仍 2 口（s1_raid 原值），不被 MAP2 5 口污染
	GameTables.set_map_profile("map_v1")
	check(t.raid_entry_points().size() == 2 and t.map2_no_build_rects().size() == 3, "map_v1 回归档：raid_entry_points 仍 2 口；no_build_rects 表恒 3 条（仅 MAP2 档参与 can_place）")
	GameTables.set_map_profile("map2_v1")

	# ---- D. 素材存在（拷入 project/godot/assets/jintu/map/）
	for fname in ["map1_ground_baked_2048x1280.png", "map1_walkmask_512x320.png", "map1_biome_mask_512x320.png"]:
		var ap := ProjectSettings.globalize_path("res://assets/jintu/map/").path_join(fname)
		check(FileAccess.file_exists(ap), "asset 已拷入 res://assets/jintu/map/" + fname)

	# ---- E. fixture_wp9 冻结旧值（一字不差的旧口径）
	check(_arr_eq(pf.get("world_rect", []), [32, 112, 1216, 520]), "fixture world_rect 冻结 [32,112,1216,520]")
	var pfa: Dictionary = pf.get("anchors", {}); check(_arr_eq(pfa.get("camp", []), [520, 548]) and _arr_eq(pfa.get("player_spawn", []), [640, 400]) and _arr_eq(pfa.get("partner_spawn", []), [590, 432]), "fixture anchors 冻结（camp 520,548 / spawn 640,400 / partner 590,432）")
	GameTables.set_map_profile("fixture_wp9")
	check(not t.map_is_v1(), "切回 fixture：map_is_v1()==false")
	check(t.map_rect() == EntityAPI.PLAY_RECT, "fixture map_rect == EntityAPI.PLAY_RECT（32,112,1216,520）")
	check(t.map_anchor("camp") == Vector2(GameWorld.HOME_POINT) and t.map_anchor("player_spawn") == Vector2(GameWorld.SPAWN_PLAYER) and t.map_anchor("partner_spawn") == Vector2(GameWorld.SPAWN_PARTNER), "fixture anchors == GameWorld.HOME_POINT / SPAWN_PLAYER / SPAWN_PARTNER")
	check(t.map_ground().is_empty(), "fixture ground 为空（回退读 s0_art_ground.json，旧 WP9a 切片不动）")
	check(GameWorld.LAYOUT.size() == 20, "fixture LAYOUT 20 条实体冻结（旧 WP0 口径）")
	GameTables.set_map_profile("map_v1")

	# ---- F. s0_art_ground.json / s0_world.json 未改（真源兼容口径）
	var ag: Variant = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../config/s0_art_ground.json").simplify_path()))
	check(typeof(ag) == TYPE_DICTIONARY and String((ag as Dictionary).get("mode", "")) == "single" and String((ag as Dictionary).get("path", "")).find("wp9a_camp_baked_1216x520.png") >= 0 and _arr_eq((ag as Dictionary).get("rect", []), [32, 112, 1216, 520]), "s0_art_ground.json 未改（仍为 wp9a 1216×520 切片；map_v1 靠 profile 优先）")
	var wcfg: Variant = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("../config/s0_world.json").simplify_path()))
	check(typeof(wcfg) == TYPE_DICTIONARY and int((wcfg as Dictionary).get("player_speed_px_s", 0)) == 0, "s0_world.json 未改动（SPEED 仍在 s0_exec_rules/status 层；world 旧段无新增键）")

	# ---- G. 消费方接入静态断言
	var root := ProjectSettings.globalize_path("res://")
	for item in [["systems/world.gd", "_load_map_profile"], ["systems/world.gd", "Map1Spawner"], ["systems/entity_api.gd", "resolve_walkable"], ["systems/entity_api.gd", "walk_status_at"], ["systems/entity_api.gd", "screen_to_world"], ["main.gd", "MapCamera"], ["systems/input_map.gd", "screen_to_world"], ["systems/input_map.gd", "clamp_to_walkable"], ["systems/threat_ai.gd", "resolve_walkable"], ["systems/macro_runner.gd", "clamp_to_walkable"], ["systems/ai_ops.gd", "clamp_to_walkable"], ["entities/player.gd", "resolve_walkable"], ["entities/partner.gd", "resolve_walkable"], ["ui/night_overlay.gd", "_screen_rect_to_world"]]:
		var txt := FileAccess.get_file_as_string(root.path_join(String(item[0])))
		check(txt.find(String(item[1])) >= 0, "消费方已接 profile：%s 含 %s" % [item[0], item[1]])
	# 旧测试文件零改动（fixture 口径）：统计 tests/ 下 wp*.gd 数量 = 14 + s0_partner_behavior
	var wp_count := 0
	for f in DirAccess.get_files_at(root.path_join("tests")):
		if f.begins_with("wp") and f.ends_with(".gd"):
			wp_count += 1
	check(wp_count >= 15, "tests/wp*.gd %d 个（≥15，零删）" % wp_count)

	# 还原（--script 默认）
	GameTables.set_map_profile("fixture_wp9")
	ev = {"active": GameTables.map_active(), "profiles": profs.keys(), "map_v1_rect": str(r1), "fixture_rect": str(EntityAPI.PLAY_RECT), "spawn_status": sp.get("status"), "threat_status": tc.get("status")}
	print("== MAP1A PROFILE: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	_write_ev()
	quit(0 if fails.is_empty() else 1)