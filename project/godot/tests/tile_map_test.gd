extends SceneTree
## T-090 / T-091 P0 地块化地图垂直切片测试：真实 TileMapLayer + TileSet（三生态 ground 变体 + Dual Grid 过渡）
## 运行：Godot --headless --path project/godot --script res://tests/tile_map_test.gd -- --evidence=<dir>
## 口径：贴图为 P0 管线临时件（art_status=temp_pipeline_only）；本测试验节点/数据/上屏覆盖/过渡/与旧接口兼容，不判美术质量。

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
	var f := FileAccess.open(ev_dir.path_join("tile_map_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _load_json(p: String) -> Dictionary:
	if not FileAccess.file_exists(p):
		return {}
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	return d if d is Dictionary else {}

func _run() -> void:
	print("== T-090 P0 tile map vertical slice test ==")
	GameTables.set_map_profile("map2_v1")
	var cfg := _load_json(ProcManager.default_project_dir().path_join("config").path_join("s2_tiles.json"))
	ev["cfg_exists"] = not cfg.is_empty()
	ev["art_status"] = String(cfg.get("art_status", ""))
	check(not cfg.is_empty(), "s2_tiles.json 存在且可解析")
	check(bool(cfg.get("enabled", false)), "s2_tiles.json enabled=true")
	var tile_px := int(cfg.get("tile_px", 0))
	check(tile_px == 48, "tile_px=48（T-084/LAW-1104 §17 试产：tile 宽 48 : 角色高≈40 ≈1.2:1），实得 %d" % tile_px)
	check(String(cfg.get("art_status", "")) == "temp_pipeline_only", "art_status=temp_pipeline_only（真 tile 到件后同名替换）")

	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	api = main.get_node("EntityAPI")
	world = main.get_node("World")
	tbl = GameTables.get_shared()

	# ---- A. 节点骨架
	var info: Dictionary = world.tile_layer_info()
	ev["world_info"] = info
	check(bool(info.get("enabled", false)), "world.tile_layer_info().enabled=true（TileMapLayer 生效）")
	check(String(info.get("art_status", "")) == "temp_pipeline_only", "world info 带 art_status 标记")
	check(bool(info.get("has_dual", false)), "Dual 层已创建")
	var base := world.get_node_or_null("TileBase") as TileMapLayer
	var dual := world.get_node_or_null("TileBase/TileDual") as TileMapLayer
	check(base != null, "World/TileBase 为 TileMapLayer（真实节点，非 _draw 假格）")
	check(dual != null, "World/TileBase/TileDual 为 TileMapLayer 子节点")
	if base == null or dual == null:
		_write_ev()
		print("== RESULT passes=%d fails=%d ==" % [passes, fails.size()])
		quit(1)
		return
	check(base is S2TileMapLayer, "TileBase 为 S2TileMapLayer")
	check(base.tile_set != null, "TileBase 挂 TileSet")
	check(base.tile_set.tile_size == Vector2i(tile_px, tile_px), "TileSet.tile_size == 48×48，实得 %s" % str(base.tile_set.tile_size))
	check(dual.tile_set == base.tile_set, "TileDual 共用同一 TileSet")
	check(base.z_index < 0, "TileBase.z_index=%d <0（压在 World 自身 _draw 的雾带/connector/边界带之下）" % base.z_index)
	check(dual.get_parent() == base and dual.z_index == 0, "TileDual 挂在 TileBase 下（z 相对父层叠在其上）")
	check(dual.position == Vector2(-tile_px, -tile_px) / 2, "TileDual.position=(-24,-24) 半格偏移（Dual Grid 四角对齐），实得 %s" % str(dual.position))
	check(base.position == world.map_rect.position, "TileBase.position=世界原点 %s" % str(world.map_rect.position))

	# ---- B. TileSet atlas：三生态 ground 4 变体 + 2 张 trans(4×4=16 件)
	var ts := base.tile_set
	var src_n := ts.get_source_count()
	ev["tileset_sources"] = src_n
	check(src_n == 5, "TileSet 源数 = 3 ground + 2 trans = 5，实得 %d" % src_n)
	var src_ids: Array = []
	var ground_src: Dictionary = {}   # source_id -> cols
	var trans_src: Dictionary = {}    # source_id -> cols
	var srcs_ok := true
	for i in range(src_n):
		var sid := ts.get_source_id(i)
		src_ids.append(sid)
		var s := ts.get_source(sid) as TileSetAtlasSource
		if s == null or s.texture == null or s.texture_region_size != Vector2i(tile_px, tile_px):
			srcs_ok = false
			continue
		var tc := s.get_tiles_count()
		if tc == 4:
			ground_src[sid] = tc
		elif tc == 16:
			trans_src[sid] = tc
		else:
			srcs_ok = false
	check(srcs_ok, "每个 atlas 源贴图非空、region=48×48、tile 数 4(ground)/16(trans)")
	check(ground_src.size() == 3, "ground atlas 源 3 个（wl/oa/mu 各 4 变体），实得 %d" % ground_src.size())
	check(trans_src.size() == 2, "trans atlas 源 2 个（oa 压 wl / mu 压 oa 各 16 件），实得 %d" % trans_src.size())

	# ---- C. Base 上屏：scope 单元覆盖 + 生态分区 + 变体
	var st: Dictionary = info.get("stats", {})
	ev["stats"] = st
	var sc: Array = info.get("scope_cells", [0, 0, 0, 0])
	var sc_c0 := int(sc[0])
	var sc_r0 := int(sc[1])
	var sc_cn := int(sc[2])
	var sc_rn := int(sc[3])
	ev["scope_cells"] = sc
	var expect_cells := sc_cn * sc_rn
	var base_used: Array = base.get_used_cells()
	check(base_used.size() == expect_cells and int(st.get("base_cells", -1)) == expect_cells, "Base 铺满 scope：%d 格（scope %d×%d），实得 used=%d stat=%d" % [expect_cells, sc_cn, sc_rn, base_used.size(), int(st.get("base_cells", -1))])
	var eco_wl_n := int((st.get("eco_cells", {}) as Dictionary).get("eco_wl", 0))
	var eco_oa_n := int((st.get("eco_cells", {}) as Dictionary).get("eco_oa", 0))
	var eco_mu_n := int((st.get("eco_cells", {}) as Dictionary).get("eco_mu", 0))
	ev["eco_cells"] = {"eco_wl": eco_wl_n, "eco_oa": eco_oa_n, "eco_mu": eco_mu_n}
	check(eco_wl_n > 0 and eco_oa_n > 0 and eco_mu_n == 0, "scope 跨 wl→oa 硬边界（x=1280）：wl=%d oa=%d mu=%d" % [eco_wl_n, eco_oa_n, eco_mu_n])
	check(eco_wl_n + eco_oa_n == expect_cells, "scope 内每格均归属生态（wl+oa=%d=scope 格数）" % (eco_wl_n + eco_oa_n))

	# 逐格校验：cell 有合法 source/atlas tile；wl 区列全 wl 源、oa 区列全 oa 源（x=1280 落 col 26/27 之间：col≤26 wl、col≥27 oa）
	var boundary_px := 1280.0
	var bad_cells := 0
	var wl_src_id := -1
	var oa_src_id := -1
	var col_wl_ok := true
	var col_oa_ok := true
	var col_boundary := int(boundary_px / float(tile_px))   # 26：中心 1272<1280；col 27 中心 1320
	for cy in range(sc_r0, sc_r0 + sc_rn):
		for cx in range(sc_c0, sc_c0 + sc_cn):
			var co := Vector2i(cx, cy)
			var sid := base.get_cell_source_id(co)
			var ac := base.get_cell_atlas_coords(co)
			if sid < 0 or not ground_src.has(sid):
				bad_cells += 1
				continue
			var s := ts.get_source(sid) as TileSetAtlasSource
			if not s.has_tile(ac):
				bad_cells += 1
				continue
			if cx <= col_boundary:
				if wl_src_id < 0:
					wl_src_id = sid
				elif sid != wl_src_id:
					col_wl_ok = false
			else:
				if oa_src_id < 0:
					oa_src_id = sid
				elif sid != oa_src_id:
					col_oa_ok = false
	check(bad_cells == 0, "Base 逐格均有合法 TileSet 源与 atlas tile（非法 %d 格）" % bad_cells)
	check(wl_src_id >= 0 and oa_src_id >= 0 and wl_src_id != oa_src_id, "wl/oa 用不同 ground 源（wl=%d oa=%d）" % [wl_src_id, oa_src_id])
	check(col_wl_ok and col_oa_ok, "按 x=1280 分界：col≤26 全 wl 源、col≥27 全 oa 源（与 s2_ecos rect_px 分区一致）")

	# 变体使用：wl / oa 各自至少用 2 个变体（期望 4）
	var vu: Dictionary = st.get("variant_used", {})
	var wl_vars := 0
	var oa_vars := 0
	for k in vu.keys():
		if String(k).begins_with("eco_wl:"):
			wl_vars += 1
		elif String(k).begins_with("eco_oa:"):
			oa_vars += 1
	ev["variant_used"] = vu
	check(wl_vars >= 2 and oa_vars >= 2, "ground 变体按格哈希混用：wl %d 变体 / oa %d 变体（≥2）" % [wl_vars, oa_vars])

	# ---- D. Dual Grid 过渡：仅在生态分界处有 tile，mask/atlas 对应 oa_trans(压 wl)
	var dual_used: Array = dual.get_used_cells()
	var dual_n := int(st.get("dual_cells", -1))
	ev["dual_cells"] = dual_n
	ev["dual_mask_used"] = st.get("dual_mask_used", {})
	ev["dual_used_count"] = dual_used.size()
	check(dual_n > 0 and dual_used.size() == dual_n, "Dual 层有过渡 tile：%d 格（used=%d）" % [dual_n, dual_used.size()])
	# 竖直线分界：只有分界交界的一列 dual 格（dx=27：角 mac col 26/27）非空，且每行都有
	var dual_cols: Dictionary = {}
	var dual_masks: Dictionary = {}
	var dual_src_ok := true
	var dual_atlas_ok := true
	for co in dual_used:
		dual_cols[co.x] = int(dual_cols.get(co.x, 0)) + 1
		var dsid := dual.get_cell_source_id(co)
		var dac := dual.get_cell_atlas_coords(co)
		if not trans_src.has(dsid):
			dual_src_ok = false
			continue
		var s2 := ts.get_source(dsid) as TileSetAtlasSource
		if not s2.has_tile(dac):
			dual_atlas_ok = false
		var m := int(dac.y) * 4 + int(dac.x)
		dual_masks[m] = int(dual_masks.get(m, 0)) + 1
	ev["dual_cols"] = dual_cols
	ev["dual_masks_from_atlas"] = dual_masks
	check(dual_cols.size() == 1 and dual_cols.has(col_boundary + 1), "Dual 格只落在生态分界列 dx=%d（实得列 %s）" % [col_boundary + 1, str(dual_cols.keys())])
	check(int(dual_cols.get(col_boundary + 1, 0)) == sc_rn + 1, "分界列 dual 格逐行铺满 %d 格（scope 行数+1）" % (sc_rn + 1))
	check(dual_src_ok and dual_atlas_ok, "Dual 逐格均为合法 trans atlas 源与 tile")
	# 竖线分界：右半（TR+BR=2+8=10）为 oa overlay → atlas (10%4=2, 10/4=2)
	check(dual_masks.size() == 1 and dual_masks.has(10), "竖线分界 mask=10（TR|BR，右侧 oa 压左侧 wl）→ 实得 mask %s" % str(dual_masks.keys()))
	check(int(dual_masks.get(10, 0)) == sc_rn + 1, "mask=10 格数 = %d（整列）" % (sc_rn + 1))
	var sample := Vector2i(col_boundary + 1, sc_r0 + sc_rn / 2)
	check(dual.get_cell_atlas_coords(sample) == Vector2i(2, 2), "过渡格 %s atlas=(2,2)（mid mask=10），实得 %s" % [str(sample), str(dual.get_cell_atlas_coords(sample))])
	# 非分界处无冗余 dual 格
	var inner := Vector2i(sc_c0 + 2, sc_r0 + 2)
	check(dual.get_cell_source_id(inner) == -1, "生态内部 dual 格 %s 无冗余 tile（四角同生态已跳过）" % str(inner))
	# scope 外不铺 tile（切片区，baked 大图保留）
	var outside := Vector2i(sc_c0 + sc_cn + 5, sc_r0 + sc_rn + 5)
	check(base.get_cell_source_id(outside) == -1, "scope 外 %s 不铺 Base tile（保留 baked 大图，P1 再全图）" % str(outside))

	# ---- E. 出生点一屏全 tile 覆盖（视口 1280×720 居中玩家出生点 1112,576）
	var vp_half := Vector2(640, 360)
	var vp := Rect2(world.spawn_player - vp_half, vp_half * 2)
	var vc0 := int(floor(vp.position.x / float(tile_px)))
	var vr0 := int(floor(vp.position.y / float(tile_px)))
	var vc1 := int(ceil(vp.end.x / float(tile_px)))
	var vr1 := int(ceil(vp.end.y / float(tile_px)))
	var vp_miss := 0
	for cy in range(vr0, vr1):
		for cx in range(vc0, vc1):
			if base.get_cell_source_id(Vector2i(cx, cy)) < 0:
				vp_miss += 1
	ev["viewport_cells"] = [vc0, vr0, vc1 - vc0, vr1 - vr0]
	ev["viewport_missing"] = vp_miss
	check(vp_miss == 0, "出生点一屏（视口格 %d×%d）Base tile 全覆盖，缺 %d 格" % [vc1 - vc0, vr1 - vr0, vp_miss])

	# ---- F. 与旧接口/旧口径兼容（不改世界框、锚点、walkmask 语义、ground_draw_info 键）
	check(world.map_rect == Rect2(0, 0, 4096, 2560), "世界框不变 4096×2560，实得 %s" % str(world.map_rect))
	check(world.spawn_player == Vector2(1112, 576) and world.spawn_partner == Vector2(1076, 596) and world.home_point == Vector2(1112, 660), "出生/搭子/营地锚点不变")
	var gd: Dictionary = world.ground_draw_info()
	check(gd.has("map2_blocks") and gd.has("seam") and gd.has("connectors"), "ground_draw_info() 旧键（map2_blocks/seam/connectors）保留")
	check((gd.get("map2_blocks", []) as Array).size() == 5 and (gd.get("connectors", []) as Array).size() == 3, "ground_draw_info 块表 5 条 / connector 3 条不变")
	check(api.walk_status_at(Vector2(1112, 660)) == EntityAPI.WALK_LAND, "营地 (1112,660) 仍可行走（walkmask 语义未动）")
	check(api.walk_status_at(Vector2(559, 838)) == EntityAPI.WALK_BLOCKED, "核心块深水 (559,838) 仍阻挡（walkmask 语义未动）")
	check(api.walk_status_at(Vector2(2788, 820)) == EntityAPI.WALK_LAND, "myco 铁矿 (2788,820) 仍可行走")
	check(world.has_method("_draw_tex_minus_rect"), "baked 大图按 scope 挖洞绘制函数在位（scope 外仍出 baked）")
	check(world._tile_active(), "world._tile_active()=true")

	_write_ev()
	print("== RESULT passes=%d fails=%d ==" % [passes, fails.size()])
	quit(0 if fails.is_empty() else 1)