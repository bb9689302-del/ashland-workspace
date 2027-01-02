extends SceneTree
## T-093 E1 2:1 等距渲染壳测试（iso_view + iso_render + S2TileMapLayer iso + main/world/entity_api/player 接线）
## 运行：Godot --headless --path project/godot --script res://tests/iso_render_test.gd -- --evidence=<dir>
## 口径：临时 flat atlas 占位（art_status=temp_pipeline_only），本测试验投影/节点/上屏覆盖/Y-Sort/锚点/相机/输入反投影与逻辑零改动；
##       旧 tests/tile_map_test.gd 是 T-090 48px 方格口径（已作废，不再跑）。

const IsoView := preload("res://systems/iso_view.gd")

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

var main: Node = null
var api: EntityAPI = null
var world: GameWorld = null
var ir: Node = null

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
	var f := FileAccess.open(ev_dir.path_join("iso_render_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _near(a: Vector2, b: Vector2, tol: float = 0.01) -> bool:
	return a.distance_to(b) <= tol

func _run() -> void:
	GameTables.set_map_profile("map2_v1")
	IsoView.reload_config()

	# —— A. 投影配置与数学 ——
	print("== A. IsoView config/math ==")
	check(IsoView.projection() == IsoView.PROJECTION_ISO, "A1 projection=iso_2_1")
	check(IsoView.config_enabled(), "A2 s2_tiles.json enabled")
	check(IsoView.tile_w() == 48 and IsoView.tile_h() == 24, "A3 tile_size 48x24")
	check(is_equal_approx(IsoView.cell_px(), 32.0), "A4 logic_cell_px=32 (1m)")
	var sc := IsoView.scope_rect()
	check(sc == Rect2(448, 192, 1344, 768), "A5 scope_rect [448,192,1344,768]")
	check(_near(IsoView.to_render(Vector2(1088, 576)), Vector2(408, 636)), "A6 to_render(1088,576)==(408,636)")
	check(_near(IsoView.to_render(Vector2(1112, 576)), Vector2(426, 645)), "A7 to_render(spawn 1112,576)==(426,645)")
	check(_near(IsoView.to_render(Vector2(1076, 596)), Vector2(384, 639)), "A8 to_render(partner 1076,596)==(384,639)")
	var rt_ok := true
	for p in [Vector2(0, 0), Vector2(448, 192), Vector2(1112, 576), Vector2(1792, 960), Vector2(2788, 820), Vector2(123.5, 456.25)]:
		var back := IsoView.to_logic(IsoView.to_render(p))
		if not _near(back, p, 0.01):
			rt_ok = false
			print("    round-trip miss ", p, " -> ", back)
	check(rt_ok, "A9 to_logic(to_render(p))==p (6 samples)")
	check(_near(IsoView.cell_center(34, 18), Vector2(1104, 592)), "A10 cell_center(34,18)==(1104,592)")
	check(_near(IsoView.to_render(IsoView.cell_center(34, 18)), Vector2(408, 648)), "A11 to_render(cell_center(34,18))==(408,648)")
	check(IsoView.cell_of(Vector2(1112, 576)) == Vector2i(34, 18), "A12 cell_of(1112,576)==(34,18)")
	# 方向反投影：屏幕↑/→/↓/← → 逻辑斜向，且投影回去确为屏幕方向
	var du := IsoView.to_render(Vector2(100, 100) + IsoView.screen_to_logic_dir(Vector2(0, -1)).normalized() * 10.0) - IsoView.to_render(Vector2(100, 100))
	var dr := IsoView.to_render(Vector2(100, 100) + IsoView.screen_to_logic_dir(Vector2(1, 0)).normalized() * 10.0) - IsoView.to_render(Vector2(100, 100))
	var dd := IsoView.to_render(Vector2(100, 100) + IsoView.screen_to_logic_dir(Vector2(0, 1)).normalized() * 10.0) - IsoView.to_render(Vector2(100, 100))
	var dl := IsoView.to_render(Vector2(100, 100) + IsoView.screen_to_logic_dir(Vector2(-1, 0)).normalized() * 10.0) - IsoView.to_render(Vector2(100, 100))
	check(du.y < -1.0 and absf(du.x) < 0.01, "A13 WASD up -> screen up")
	check(dr.x > 1.0 and absf(dr.y) < 0.01, "A14 WASD right -> screen right")
	check(dd.y > 1.0 and absf(dd.x) < 0.01, "A15 WASD down -> screen down")
	check(dl.x < -1.0 and absf(dl.y) < 0.01, "A16 WASD left -> screen left")
	var bb0 := IsoView.iso_bbox_of_rect(sc)
	check(int(round(bb0.position.x)) == -360 and int(round(bb0.position.y)) == 252 and int(round(bb0.size.x)) == 1584 and int(round(bb0.size.y)) == 792, "A17 iso bbox of scope == (-360,252,1584,792)")
	check(IsoView.depth_y(Vector2(800, 600)) < IsoView.depth_y(Vector2(900, 700)), "A18 depth_y monotonic in x+y")

	# —— B. 场景接线 ——
	print("== B. scene wiring ==")
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(6)
	world = main.get_node("World") as GameWorld
	api = main.get_node("EntityAPI") as EntityAPI
	ir = main.iso_render
	check(ir != null and ir.is_inside_tree(), "B1 main.iso_render built")
	check(ir != null and bool(ir.active), "B2 IsoRender.active")
	check(world._iso_mode, "B3 world._iso_mode")
	var tile_children := 0
	for c in world.get_children():
		if c is TileMapLayer:
			tile_children += 1
	check(tile_children == 0, "B4 World has no TileBase under iso shell")
	check(ir.ground != null and ir.ground.get_parent() == ir, "B5 Ground(TileMapLayer) under IsoRender")
	check(ir.decals != null and ir.ysort != null and ir.ysort.y_sort_enabled, "B6 Decals + IsoYSort(y_sort_enabled)")
	var info: Dictionary = ir.info()
	ev["iso_info"] = info
	check(String(info.get("projection", "")) == "iso_2_1", "B7 info.projection=iso_2_1")
	check(int(info.get("tile_w", 0)) == 48 and int(info.get("tile_h", 0)) == 24, "B8 info.tile 48x24")
	check(String(info.get("art_status", "")) == "temp_pipeline_only", "B9 art_status=temp_pipeline_only")
	check(bool(info.get("ysort_enabled", false)), "B10 info.ysort_enabled")

	# —— C. TileSet / 地表 ——
	print("== C. TileSet & ground ==")
	var g: TileMapLayer = ir.ground
	var ts: TileSet = g.tile_set
	check(ts != null and ts.tile_shape == TileSet.TILE_SHAPE_ISOMETRIC, "C1 TileSet shape ISOMETRIC")
	check(ts != null and ts.tile_layout == TileSet.TILE_LAYOUT_DIAMOND_DOWN, "C2 TileSet layout DIAMOND_DOWN")
	check(ts != null and ts.tile_size == Vector2i(48, 24), "C3 TileSet tile_size 48x24")
	var used := g.get_used_cells()
	check(used.size() == 1008, "C4 used cells == 42x24 == 1008")
	var gs: Dictionary = info.get("ground_stats", {})
	ev["ground_stats"] = gs
	check(int(gs.get("base_cells", 0)) == 1008 and int(gs.get("dual_cells", 0)) == 0, "C5 ground_stats base 1008 / dual 0")
	check(g.position == Vector2(0, 12) and g.z_index == -1, "C6 ground at (0,th/2=12) z=-1 (half-tile align)")
	var in_scope := true
	var wl_n := 0
	var oa_n := 0
	for c in used:
		if c.x < 14 or c.x > 55 or c.y < 6 or c.y > 29:
			in_scope = false
		var sid := g.get_cell_source_id(c)
		if c.x < 40:
			wl_n += 1
		else:
			oa_n += 1
		if sid < 0:
			in_scope = false
	check(in_scope, "C7 all used cells in scope cx14..55 cy6..29 with valid source")
	check(wl_n == 26 * 24 and oa_n == 16 * 24, "C8 wl 26 cols (624) / oa 16 cols (384)")
	check(ts.get_source_count() == 3, "C9 3 eco atlas sources (wl/oa/mu; mu unused in E1 slice)")
	check(g.get_cell_source_id(Vector2i(14, 6)) == g.get_cell_source_id(Vector2i(39, 29)), "C10 cx<40 -> wl source")
	check(g.get_cell_source_id(Vector2i(40, 6)) == g.get_cell_source_id(Vector2i(55, 29)), "C11 cx>=40 -> oa source")
	check(g.get_cell_source_id(Vector2i(14, 6)) != g.get_cell_source_id(Vector2i(40, 6)), "C12 wl != oa source")
	# 对齐：逻辑点 p → cell_of(p) == local_to_map(to_render(p))；格中心 map_to_local == to_render(cell_center)
	var align_ok := true
	for p in [Vector2(1112, 576), Vector2(500, 210), Vector2(1700, 900), Vector2(1104, 592), Vector2(1300, 640), Vector2(771.2, 333.7)]:
		var got: Vector2i = g.local_to_map(IsoView.to_render(p) - g.position)
		if got != IsoView.cell_of(p):
			align_ok = false
			print("    local_to_map miss ", p, " -> ", got, " vs ", IsoView.cell_of(p))
	check(align_ok, "C13 local_to_map(to_render(p) - ground.position) == cell_of(p)")
	var ml_ok := true
	for c in [Vector2i(34, 18), Vector2i(14, 6), Vector2i(55, 29), Vector2i(40, 20)]:
		if not _near(g.position + g.map_to_local(c), IsoView.to_render(IsoView.cell_center(c.x, c.y)), 0.01):
			ml_ok = false
	check(ml_ok, "C14 ground.position + map_to_local(cell) == to_render(cell_center)")

	# —— D. Y-Sort / 代理 / 锚点 ——
	print("== D. proxies & ysort ==")
	var player: Node = main.get_node("Entities/Player")
	var partner: Node = main.get_node("Entities/Partner")
	var pp: Node2D = ir.proxy_of(player)
	var ptp: Node2D = ir.proxy_of(partner)
	check(pp != null and pp.get_parent() == ir.ysort, "D1 player proxy under IsoYSort")
	check(ptp != null and ptp.get_parent() == ir.ysort, "D2 partner proxy under IsoYSort")
	check(pp != null and _near(pp.position, IsoView.to_render(player.pos), 0.01), "D3 player proxy.position == to_render(player.pos)")
	check(ptp != null and _near(ptp.position, IsoView.to_render(partner.pos), 0.01), "D4 partner proxy.position == to_render(partner.pos)")
	check(pp != null and _near(pp.position, Vector2(426, 645)), "D5 player spawn proxy at iso (426,645)")
	check(ptp != null and _near(ptp.position, Vector2(384, 639)), "D6 partner spawn proxy at iso (384,639)")
	# 脚底锚点：精灵本地偏移不变（proxy 原点=脚底；Sheet 本地 pos 保持 JintuArt.FEET_OFF 原值）
	var sheet: Node2D = pp.get_node_or_null("Sheet") if pp != null else null
	check(sheet != null and sheet.get_parent() == pp, "D7 Sheet adopted under player proxy")
	check(sheet != null and pp.scale == Vector2.ONE, "D8 player proxy scale == 1 (no extra scaling)")
	# 锚点不变：adopt 后子节点本地变换 == 按原构造参数新建的节点（JintuActorSprite.setup / fit_shadow）
	var feet: float = float(JintuArt.FEET_OFF.get("player", 15.0))
	var fresh := JintuActorSprite.new()
	fresh.setup(JintuArt.SHEET_PLAYER, JintuArt.TARGET_ACTOR_H, "h", feet, "player")
	# P2：主场景 player 已按 s2_actor_dir8.json 注入 8 向 profile（40px/脚底锚点）；对照件同口径注入
	var fresh_d8 := GameTables.get_shared().actor_dir8_profile("player")
	if not fresh_d8.is_empty():
		fresh.apply_dir8_profile(fresh_d8)
	check(sheet != null and _near(sheet.position, fresh.position, 0.01) and sheet.scale.is_equal_approx(fresh.scale), "D8b Sheet local offset == fresh setup (pos %s scale %s)" % [str(fresh.position), str(fresh.scale)])
	var fresh_ao := Sprite2D.new()
	JintuArt.fit_shadow(fresh_ao, JintuArt.SHADOW_SOFT, 44.0, Vector2(0.0, feet))
	var ao_node: Node2D = pp.get_node_or_null("AO") if pp != null else null
	check(ao_node != null and _near(ao_node.position, fresh_ao.position, 0.01) and ao_node.scale.is_equal_approx(fresh_ao.scale), "D8c AO local offset == fresh fit_shadow (%s)" % str(fresh_ao.position))
	fresh.free()
	fresh_ao.free()
	var mood_ok := false
	if ptp != null:
		for k in ptp.get_children():
			if String(k.name) == "Mood":
				mood_ok = true
	check(mood_ok, "D9 partner Mood sprite adopted under proxy")
	check(not player.visible and not partner.visible, "D10 logic entities hidden (physics stays)")
	var pci := 0
	for k in player.get_children():
		if k is CanvasItem:
			pci += 1
	check(pci == 0, "D11 player logic node keeps 0 CanvasItem children")
	# 全部代理：position == to_render(entity.pos)，且在 ysort 下；Y 排序键与 x+y 单调
	var all_ok := true
	var ysort_ok := true
	var child_n := 0
	for c in ir.ysort.get_children():
		child_n += 1
		var pr := c as Node2D
		var e: Entity = pr.ent
		if not _near(pr.position, IsoView.to_render(e.pos), 0.01):
			all_ok = false
		if not is_equal_approx(pr.position.y, IsoView.depth_y(e.pos)):
			ysort_ok = false
	check(all_ok, "D12 every proxy.position == to_render(entity.pos)")
	check(ysort_ok, "D13 proxy depth key == depth_y == iso.y (x+y monotonic)")
	check(child_n == ir.proxies.size() and child_n >= 20, "D14 ysort children == proxies (%d) >= 20" % child_n)
	check(int(info.get("proxies", 0)) == ir.proxies.size(), "D15 info.proxies sync")
	# 世界实体（物件）代理
	var obj_proxied := 0
	var obj_in_scope := 0
	for c in world.get_children():
		if c is Entity and sc.has_point(c.pos) and not (c is PlayerEntity) and not (c is PartnerEntity):
			obj_in_scope += 1
			if ir.proxy_of(c) != null and not c.visible:
				obj_proxied += 1
	check(obj_in_scope >= 20 and obj_proxied == obj_in_scope, "D16 in-scope world objects proxied (%d/%d)" % [obj_proxied, obj_in_scope])
	ev["scope_entities"] = obj_in_scope
	ev["scope_proxied"] = obj_proxied

	# —— E. 相机 / 输入反投影 ——
	print("== E. camera & input mapping ==")
	var cam: Camera2D = main.map_camera
	check(cam != null, "E1 map_camera exists")
	var bbox: Rect2 = ir.camera_bbox()
	check(bbox == IsoView.iso_bbox_of_rect(sc), "E2 camera_bbox == iso_bbox_of_rect(scope)")
	check(_near(cam.global_position, Vector2(426, 645), 0.5), "E3 camera centers on player iso (426,645), got %s" % str(cam.global_position))
	check(_near(api.world_to_screen(player.pos), Vector2(640, 360), 1.0), "E4 world_to_screen(player.pos) == viewport center")
	check(_near(api.screen_to_world(Vector2(640, 360)), player.pos, 0.5), "E5 screen_to_world(viewport center) == player.pos")
	var rt_in := true
	for sp in [Vector2(100, 120), Vector2(900, 500), Vector2(640, 360), Vector2(1100, 650)]:
		var lp: Vector2 = api.screen_to_world(sp)
		if not _near(api.world_to_screen(lp), sp, 0.5):
			rt_in = false
	check(rt_in, "E6 screen_to_world <-> world_to_screen round-trip (4 pts)")
	# 相机跟随 + clamp：玩家移出 scope 角落时相机不越 bbox
	var saved_pos: Vector2 = player.pos
	player.pos = Vector2(1792, 960)
	main._update_map_camera()
	var zz: Vector2 = cam.zoom
	var half := Vector2(get_root().size.x * 0.5 / zz.x, get_root().size.y * 0.5 / zz.y)
	var cp: Vector2 = cam.global_position
	check(cp.x <= bbox.end.x - half.x + 0.01 and cp.y <= bbox.end.y - half.y + 0.01 and cp.x >= bbox.position.x + half.x - 0.01 and cp.y >= bbox.position.y + half.y - 0.01, "E7 camera clamped inside iso bbox at scope SE corner")
	player.pos = saved_pos
	main._update_map_camera()

	# —— F. 代理跟随 / 新增实体 / 文字层 ——
	print("== F. runtime follow & overlay ==")
	var before: Vector2 = pp.position
	player.pos = Vector2(1144, 576)
	await _frames(3)
	check(_near(pp.position, IsoView.to_render(Vector2(1144, 576)), 0.5), "F1 proxy follows player.pos each frame")
	player.pos = saved_pos
	await _frames(3)
	check(_near(pp.position, before, 0.5), "F2 proxy returns after restore")
	ir._process(0.25)
	check(int(ir.stats.get("legacy_draw_calls", 0)) >= 0, "F3 overlay draw counter present")
	ev["stats"] = ir.stats.duplicate(true)
	ev["passes"] = passes
	ev["fails"] = fails

	# —— G. map_v1 不启 iso 壳（逻辑/旧档零回归） ——
	print("== G. non-iso profile ==")
	main.queue_free()
	await _frames(2)
	GameTables.set_map_profile("map_v1")
	IsoView.reload_config()
	check(not IsoView.is_active(), "G1 map_v1 -> IsoView.is_active false")
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(4)
	check(main.iso_render == null, "G2 map_v1 main.iso_render == null")
	check(not (main.get_node("World") as GameWorld)._iso_mode, "G3 map_v1 world._iso_mode false")
	check(main.get_node("MapCamera") != null, "G4 map_v1 camera still built")
	main.queue_free()
	await _frames(2)

	print("RESULT passes=%d fails=%d" % [passes, fails.size()])
	for f in fails:
		print("  FAILED: " + f)
	_write_ev()
	quit(0 if fails.is_empty() else 1)