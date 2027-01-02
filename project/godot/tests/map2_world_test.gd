extends SceneTree
## S1-C MAP2 框架测试：2×2 块世界框 / 多块 walk 查询 / 锚点 / 接缝配置 / manifest 回退 / 缺块 _miss。
## 运行：Godot --headless --path project/godot --script res://tests/map2_world_test.gd -- --evidence=<dir> [--map-profile=map2_v1]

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
	var f := FileAccess.open(ev_dir.path_join("map2_world_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _run() -> void:
	print("== MAP2 world framework test ==")
	GameTables.set_map_profile("map2_v1")
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	api = main.get_node("EntityAPI")
	world = main.get_node("World")
	tbl = GameTables.get_shared()

	# ---- A. 世界框 / 块尺寸 / 比例尺
	var rect: Rect2 = world.map_rect
	check(rect == Rect2(0, 0, 4096, 2560), "世界框 4096×2560（128×80m），实得 %s" % str(rect))
	var tile := tbl.map2_tile_size()
	check(tile == Vector2(2048, 1280), "块尺寸 2048×1280，实得 %s" % str(tile))
	check(absf(tbl.map2_px_per_m() - 32.0) < 0.001, "比例尺 32 px/m，实得 %.1f" % tbl.map2_px_per_m())

	# ---- B. 块表（读 manifest/config，不写死块数/id）
	var blocks: Array = tbl.map2_blocks()
	var by_id: Dictionary = {}
	for b in blocks:
		by_id[String(b.get("id", ""))] = b
	ev["blocks"] = []
	for b in blocks:
		ev["blocks"].append({"id": String(b.get("id", "")), "col": b.get("col"), "row": b.get("row"), "present": bool(b.get("present", false))})
	check(by_id.has("core") and int(by_id["core"].get("col", -1)) == 0 and int(by_id["core"].get("row", -1)) == 0 and bool(by_id["core"].get("present", false)), "core 块落 (0,0)=NW，present=true")
	check(by_id.has("myco_forest") and int(by_id["myco_forest"].get("col", -1)) == 1 and int(by_id["myco_forest"].get("row", -1)) == 0 and bool(by_id["myco_forest"].get("present", false)), "myco_forest 落 (1,0)=NE，present=true")
	check(by_id.has("marsh") and int(by_id["marsh"].get("col", -1)) == 0 and int(by_id["marsh"].get("row", -1)) == 1 and bool(by_id["marsh"].get("present", false)), "marsh 落 (0,1)=SW，present=true")
	check(by_id.has("scorch_waste") and int(by_id["scorch_waste"].get("col", -1)) == 1 and int(by_id["scorch_waste"].get("row", -1)) == 1 and bool(by_id["scorch_waste"].get("present", false)), "scorch_waste 落 (1,1)=SE，present=true")
	check(by_id.has("fungal_sea_edge") and by_id["fungal_sea_edge"].get("col", null) == null and by_id["fungal_sea_edge"].get("row", null) == null and not bool(by_id["fungal_sea_edge"].get("present", false)), "备用件 fungal_sea_edge 未落格（col/row=null，present=false）")
	check(blocks.size() == 5, "块表 5 条（core + 3 落格 + 1 备用件），实得 %d" % blocks.size())

	# ---- C. 核心块语义不变（map_v1 原锚点 / 原 walkmask；T-086 采 A-109-PLAN 竖三带零搬迁）
	check(world.spawn_player == Vector2(1112, 576), "玩家出生点回核心块 (1112,576)，实得 %s" % str(world.spawn_player))
	check(world.spawn_partner == Vector2(1076, 596), "搭子出生点回核心块 (1076,596)，实得 %s" % str(world.spawn_partner))
	check(world.home_point == Vector2(1112, 660), "营地锚点回核心块 (1112,660)，实得 %s" % str(world.home_point))
	check(api.walk_status_at(Vector2(1112, 660)) == EntityAPI.WALK_LAND, "核心营地 (1112,660) 陆 255")
	check(api.walk_status_at(Vector2(559, 838)) == EntityAPI.WALK_BLOCKED, "核心块深水 (559,838) 阻 0（map_v1 口径不变）")

	# ---- D. 外围块 walk 真值（manifest：myco/scorch 全陆；marsh 含浅水/深水）
	check(api.walk_status_at(Vector2(2788, 820)) == EntityAPI.WALK_LAND, "myco 铁矿 (2788,820) 陆 255")
	check(api.walk_status_at(Vector2(2662, 1536)) == EntityAPI.WALK_LAND, "scorch 铁矿 (2662,1536) 陆 255")
	check(api.walk_status_at(Vector2(3645, 2330)) == EntityAPI.WALK_LAND, "scorch 铁矿 2 (3645,2330) 陆 255")
	check(api.walk_status_at(Vector2(676, 1570)) == EntityAPI.WALK_LAND, "marsh 铁矿 (676,1570) 陆 255（落 walk=255）")
	var marsh_counts := {"land": 0, "shallow": 0, "blocked": 0}
	for gy in range(320):
		for gx in range(512):
			var st := api.walk_status_at(Vector2(gx * 4 + 2, 1280 + gy * 4 + 2))
			if st == EntityAPI.WALK_LAND:
				marsh_counts["land"] += 1
			elif st == EntityAPI.WALK_SHALLOW:
				marsh_counts["shallow"] += 1
			else:
				marsh_counts["blocked"] += 1
	ev["marsh_cells"] = marsh_counts
	check(marsh_counts["land"] > 0 and marsh_counts["shallow"] > 0 and marsh_counts["blocked"] > 0, "marsh 块含陆 / 浅水 / 深水三类（真值扫描：%s）" % JSON.stringify(marsh_counts))

	# ---- E. 越界不可走
	check(api.walk_status_at(Vector2(-100, -100)) == EntityAPI.WALK_BLOCKED, "世界外 (-100,-100) 不可走")
	check(api.walk_status_at(Vector2(5000, 3000)) == EntityAPI.WALK_BLOCKED, "世界外 (5000,3000) 不可走")

	# ---- F. 多块移动 / 钳制（无连接器前外围为海缝，落点钳回可行走区）
	var camp := Vector2(1112, 660)
	var resolved := api.resolve_walkable(camp, Vector2(2788, 820))
	check(api.is_walkable(resolved), "resolve_walkable 落点可行走（目标 myco 渡口未通时钳回可行走区），实得 %s" % str(resolved))
	check(rect.has_point(resolved), "resolve_walkable 落点在世界框内")
	var blocked_marsh := Vector2(-1, -1)
	for gy in range(320):
		for gx in range(512):
			if api.walk_status_at(Vector2(gx * 4 + 2, 1280 + gy * 4 + 2)) == EntityAPI.WALK_BLOCKED:
				blocked_marsh = Vector2(gx * 4 + 2, 1280 + gy * 4 + 2)
				break
		if blocked_marsh.x >= 0:
			break
	if blocked_marsh.x >= 0:
		var clamped := api.clamp_to_walkable(blocked_marsh)
		check(api.is_walkable(clamped), "clamp_to_walkable 深水格 %s 就近钳到可行走点 %s" % [str(blocked_marsh), str(clamped)])
	else:
		check(false, "marsh 扫描到深水格用于钳制断言")

	# ---- G. 接缝配置（manifest seam 覆盖 config 回退）
	var seam := tbl.map2_seam()
	check(int(seam.get("band_px", 0)) == 64, "接缝雾带 64px（2m），实得 %s" % str(seam.get("band_px")))
	check(bool(seam.get("fog", false)), "接缝 fog=true")
	var fc: Array = seam.get("fog_color", [])
	check(fc.size() == 3 and int(fc[0]) == 14 and int(fc[1]) == 12 and int(fc[2]) == 18, "雾色 [14,12,18]，实得 %s" % str(fc))
	check(absf(float(seam.get("fog_alpha", 0.0)) - 0.82) < 0.001, "缝心雾 α 0.82，实得 %.2f" % float(seam.get("fog_alpha", 0.0)))

	# ---- H. 锚点（manifest 真值；核心块原 2 entry 保留）
	var iron: Array = tbl.map2_iron_nodes()
	check(iron.size() == 4, "锈铁矿 ×4，实得 %d" % iron.size())
	var iron_outside := true
	for n in iron:
		var p: Vector2 = n.get("pos", Vector2.ZERO)
		if not (p.x >= 2048.0 or p.y >= 1280.0):
			iron_outside = false
	ev["iron_nodes"] = iron.duplicate(true)
	check(iron_outside, "4 个铁矿锚点均在核心块外（NE/SW/SE 方位）")
	var entries: Array = tbl.map2_entry_markers()
	ev["entry_markers"] = entries.duplicate(true)
	check(entries.size() == 5, "夜袭口 5 个（核心原 2 + 新块 3），实得 %d" % entries.size())
	var elites: Array = tbl.map2_elite_markers()
	check(elites.size() == 1 and (elites[0] as Dictionary).get("pos", Vector2.ZERO) == Vector2(3072, 1920), "精英 elite_scorch_01 (3072,1920)，实得 %s" % str(elites))

	# ---- I. manifest 就位 / 缺表回退
	check(tbl.map2_manifest_loaded, "块 manifest 已加载")
	check(tbl.map2_missing().is_empty(), "已落格三块 walkmask 齐全（无 _miss 块），实得 %s" % str(tbl.map2_missing()))
	# connector（A-077）到货 → 3 条就位，manifest 加载
	var conns: Array = tbl.map2_connectors()
	check(conns.size() == 3, "A-077 三条 connector 就位，实得 %d" % conns.size())
	check(tbl.map2_connectors_manifest_loaded(), "connector manifest 已加载")
	var conn_ok := true
	for c in conns:
		if not bool(c.get("present", false)):
			conn_ok = false
	check(conn_ok, "三条 connector walkmask 文件齐全（无 _miss）")

	# ---- I2. RC2：biome 第 9 类 connector_deck id8 / connector biome 不再落 path(7) / 禁建红区 / 夜袭 5 口
	var bcls: Array = tbl.map_biome_classes()
	check(bcls.size() == 9 and String(bcls[8]) == "connector_deck", "map2_v1 biome_classes 9 类（末位 connector_deck），实得 %d" % bcls.size())
	var prof9: Dictionary = GameTables.map_profile_static("map2_v1")
	var rgb9: Array = prof9.get("biome_rgb", []) as Array
	check(rgb9.size() == 9 and int((rgb9[8] as Array)[0]) == 196 and int((rgb9[8] as Array)[1]) == 136 and int((rgb9[8] as Array)[2]) == 72, "biome_rgb 9 项，第 9 项 [196,136,72]")
	check(api.biome_id_from_rgb(Color8(196, 136, 72)) == 8, "biome_id_from_rgb([196,136,72]) == 8（connector_deck，非 path 7）")
	for c in conns:
		var cr: Rect2 = c.get("rect", Rect2())
		var cp: Vector2 = cr.get_center()
		check(api.walk_status_at(cp) == EntityAPI.WALK_LAND and api.biome_at(cp) == 8, "%s 中心 (%d,%d)：walk=LAND / biome=8 connector_deck（不再解析成 path 7）" % [String(c.get("id", "")), int(cp.x), int(cp.y)])
	var nbr: Array = tbl.map2_no_build_rects()
	var nbr_match := nbr.size() == 3
	for c in conns:
		if not nbr.has(c.get("rect", Rect2())):
			nbr_match = false
	check(nbr_match and nbr.has(Rect2(1856, 448, 256, 256)) and nbr.has(Rect2(777, 1088, 256, 256)) and nbr.has(Rect2(1920, 1360, 256, 256)), "no_build_rects 3 条 = 三条 connector rect（禁建红区），实得 %s" % str(nbr))
	check(tbl.raid_entry_points().size() == 5, "MAP2 raid_entry_points() 5 口（夜袭调度实读），实得 %d" % tbl.raid_entry_points().size())
	check(tbl.map2_elite_point() == Vector2(3072, 1920), "MAP2 精英出生点 = manifest elite marker (3072,1920)，实得 %s" % str(tbl.map2_elite_point()))
	var w2: Dictionary = ((prof9.get("spawn", {}) as Dictionary).get("biome_weights", {}) as Dictionary)
	check(absf(float((w2.get("tree", {}) as Dictionary).get("8", -1.0))) < 0.0001 and absf(float(((prof9.get("threat_spawn", {}) as Dictionary).get("biome_weights", {}) as Dictionary).get("connector_deck", -1.0))) < 0.0001, "map2_v1 撒点/刷怪权重第 9 类 = 0（栈道不撒点不刷怪）")

	# ---- J. 渲染层信息（按块地面 + 雾带 + connector decal 槽位）
	var info: Dictionary = world.ground_draw_info()
	check((info.get("map2_blocks", []) as Array).size() == 5, "地面按 5 块记录（含备用件占位）")
	check(info.has("connectors"), "ground_draw_info 暴露 connectors 槽位")

	# ---- K. 静态读表断言：代码不写死块数 / 块 id
	var src_api := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://systems/entity_api.gd"))
	var src_world := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://systems/world.gd"))
	check(src_api.find("map2_block_at") >= 0 and src_api.find("map2_connectors") >= 0, "entity_api 经 GameTables 访问器读块表 / connector 表")
	check(src_api.find("myco_forest") < 0 and src_api.find("scorch_waste") < 0, "entity_api 不写死外围块 id")
	check(src_world.find("map2_blocks") >= 0 and src_world.find("map2_connectors") >= 0, "world.gd 按表遍历块 / connector 渲染")

	ev["world_rect"] = [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
	ev["missing_keys"] = tbl.missing_keys.duplicate()
	print("== MAP2 WORLD: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	_write_ev()
	main.queue_free()
	await _frames(1)
	quit(0 if fails.is_empty() else 1)
