extends SceneTree
## S2.1 步1 · 世界地基测试：逻辑格网 / footprint 与 hit_shape 分离 / 锚点三合一 + Y-Sort /
## 合法生成格 / flood 连通 / 对象池复用与回收 / hooks 无 AI 可调 / 新代码不引用旧 walkmask/烘焙大图。
## 运行：godot --headless --path project/godot --script res://tests/s2_step1_world_foundation_test.gd -- --evidence=<dir>

var passes: int = 0
var fails: Array[String] = []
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

func _run() -> void:
	print("== S2.1 step1 world foundation ==")
	var cfg := S2WorldConfig.new()
	var all := cfg.load_all()
	var g: S2WorldGrid = S2WorldGrid.new()
	g.setup(all["grid"])
	var objs: S2WorldObjects = S2WorldObjects.new()
	objs.setup(all["objects"], g)
	var pool := S2ObjectPool.new()
	pool.configure(all["hooks"])
	var hooks := S2Hooks.new()
	hooks.configure(all["hooks"])

	var objs_dump := objs.dump()
	var oc: Dictionary = objs_dump["counts"]
	print("  objects real=%d temp=%d decal=%d blocking=%d invalid=%d" % [oc["real"], oc["temp"], oc["decal"], oc["blocking"], oc["invalid"]])

	# ---- 1. 格网基础 / 三值速度 / 确定性 ----
	check(g.cols > 0 and g.rows > 0, "G1 格网 cols/rows 非零（%d×%d）" % [g.cols, g.rows])
	var land_ok := true
	var shallow_ok := true
	var blocked_ok := true
	for c in g.cols:
		for r in g.rows:
			match g.walk(c, r):
				"land": if not is_equal_approx(g.speed_mult(c, r), 1.0): land_ok = false
				"shallow": if g.speed_mult(c, r) <= 0.0 or g.speed_mult(c, r) >= 1.0: shallow_ok = false
				"blocked": if not is_equal_approx(g.speed_mult(c, r), 0.0): blocked_ok = false
	check(land_ok, "G2 land 全速 speed_mult=1.0")
	check(shallow_ok, "G3 shallow 减速（0<mult<1）")
	check(blocked_ok, "G4 blocked speed_mult=0 不可通行")
	var g2: S2WorldGrid = S2WorldGrid.new()
	g2.setup(all["grid"])
	check(g.cell_signature() == g2.cell_signature(), "G5 同 seed 确定性：两次生成格网 kind/walk 一致")
	check(g.height(0, 0) >= 0.0, "G6 height 字段可查（≥0）")

	# ---- 2. footprint 挡人挡怪 / 沿边滑动 ----
	var anchor := g.anchor_cell()
	var spot := g.legal_spawn_cells()
	check(not spot.is_empty(), "G7 存在合法生成格（%d）" % spot.size())
	# 找一个 blocking 物件，其 footprint 占地格不可 occupy
	var blocking_pl: Dictionary = {}
	for pl in objs.placements:
		if bool(pl["def"].get("blocking", false)):
			blocking_pl = pl
			break
	check(not blocking_pl.is_empty(), "G8 存在 blocking 占位物件")
	if not blocking_pl.is_empty():
		var cells := g.footprint_cells(blocking_pl["cell"], blocking_pl["def"].get("footprint_m", []))
		var first = cells[0]
		var occ := g.can_occupy(first, blocking_pl["def"].get("footprint_m", []))
		check(not bool(occ.get("ok", true)), "G9 已占用 footprint 格阻挡（can_occupy=false）")
		# 沿边滑动：四周可走且未占的邻格应可容纳 1×1 footprint（占地不连带堵死邻格）
		var dirs := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
		var slid := false
		for d in dirs:
			var neighbor = first + d
			if g.in_bounds(neighbor.x, neighbor.y) and g.can_walk(neighbor.x, neighbor.y) and not g.is_occupied(neighbor.x, neighbor.y):
				var nocc := g.can_occupy(neighbor, [1.0, 1.0])
				slid = bool(nocc.get("ok", false))
				break
		check(slid, "G10 沿边邻格可容纳 1×1 footprint（滑动不卡死）")

	# ---- 3. hit_shape 命中 ≠ footprint 阻挡 ----
	var nonblock: Dictionary = {}
	for pl in objs.placements:
		if not bool(pl["def"].get("blocking", false)):
			nonblock = pl
			break
	check(not nonblock.is_empty(), "G11 存在非 blocking 占位物件")
	if not nonblock.is_empty():
		var pw := g.world_of_cell(nonblock["cell"])
		var hits := objs.hit_test(pw)
		check(hits.size() >= 1, "G12 hit_shape 点选命中该非阻挡物件（命中=%d）" % hits.size())
		check(not g.is_occupied(nonblock["cell"].x, nonblock["cell"].y), "G13 非阻挡物件 footprint 不占地（命中≠阻挡）")

	# ---- 4. 锚点三合一 + Y-Sort ----
	var view := S2WorldView.new()
	view.setup(g, objs, pool)
	root.add_child(view)
	check(view.object_layer_y_sorted(), "G14 物件层 y_sort_enabled=true")
	var anchor_ok := true
	for pl in objs.placements:
		var a: Array = pl["def"].get("anchor", [])
		if a.size() < 2 or not is_equal_approx(float(a[1]), 1.0):
			anchor_ok = false
	check(anchor_ok, "G15 物件 anchor[1]=1.0（脚底锚点=碰撞=排序锚点）")
	var node_ok := true
	for entry in view.object_nodes():
		var pl: Dictionary = entry["placement"]
		if entry["node"].position.distance_to(g.world_of_cell(pl["cell"])) > 0.01:
			node_ok = false
	check(node_ok, "G16 物件节点原点落在脚底世界坐标")

	# ---- 4b. 真实 props/decals 落点合法 + 贴图可加载 + 命中/碰撞分离 ----
	check(oc["real"] > 0, "O1 真实 props 已上屏（real=%d temp=%d decal=%d）" % [oc["real"], oc["temp"], oc["decal"]])
	var place_ok := true
	var eco_ok := true
	var land_ok2 := true
	var decal_free := true
	var art_ok := true
	var sep_ok := true
	var bad_block := 0
	for pl in objs.placements:
		var def: Dictionary = pl["def"]
		if pl["cell"].x < 0:
			continue
		if bool(def.get("blocking", false)):
			if not pl["valid"]:
				place_ok = false; bad_block += 1
			if g.eco(pl["cell"].x, pl["cell"].y) != str(def.get("eco", "")):
				eco_ok = false
			if g.walk(pl["cell"].x, pl["cell"].y) == "blocked":
				land_ok2 = false
		else:
			if g.is_occupied(pl["cell"].x, pl["cell"].y):
				decal_free = false
		if not bool(def.get("placeholder", true)):
			var art := str(def.get("art", ""))
			if art == "" or not ResourceLoader.exists(art):
				art_ok = false
			var hs: Dictionary = def.get("hit_shape_m", {})
			var fp: Array = def.get("footprint_m", [])
			var hr := float(hs.get("radius", 0.0))
			if fp.size() >= 2:
				if str(def.get("category", "")) != "decal" and hr <= maxf(float(fp[0]), float(fp[1])) / 2.0:
					sep_ok = false
	check(place_ok, "O2 全部 blocking 物件落点合法（无效 blocking=%d）" % bad_block)
	check(eco_ok, "O3 物件落点 eco 与定义一致")
	check(land_ok2, "O4  blocking 物件未落 blocked 格")
	check(decal_free, "O5 非阻挡/decal 不占 footprint")
	check(art_ok, "O6 真实物件 art 贴图路径可解析")
	check(sep_ok, "O7 hit_shape 半径大于 footprint 半径（点选≠碰撞）")

	# ---- 5. 合法生成格 / flood ----
	var reach := g.flood_reachable(anchor)
	var legal := g.legal_spawn_cells()
	var legal_ok := true
	var legal_reason := ""
	for cell in legal:
		if not g.can_walk(cell.x, cell.y):
			legal_ok = false; legal_reason = "not_walkable"; break
		if g.is_occupied(cell.x, cell.y):
			legal_ok = false; legal_reason = "occupied"; break
		if not reach.has(g._key(cell.x, cell.y)):
			legal_ok = false; legal_reason = "unreachable"; break
	check(legal_ok, "G17 合法格全部可走/未占/可达（%s）" % legal_reason)
	check(not reach.is_empty(), "G18 flood 连通域非空（%d 格）" % reach.size())
	var blocked_in_legal := false
	for cell in legal:
		if g.walk(cell.x, cell.y) == "blocked":
			blocked_in_legal = true
	check(not blocked_in_legal, "G19 blocked 格不在合法生成列")

	# ---- 6. 对象池复用 / 回收 / 有界（独立池，不受视图占用影响）----
	var tpool := S2ObjectPool.new()
	tpool.configure(all["hooks"])
	var created_builder := func(): return Node2D.new()
	var n1 := tpool.acquire("marker", created_builder)
	var n2 := tpool.acquire("marker", created_builder)
	check(tpool.active_count() == 2, "P1 池活动节点=2")
	tpool.release(n2, "marker")
	var n3 := tpool.acquire("marker", created_builder)
	check(n3 == n2, "P2 release 后 acquire 复用同一节点（非新建）")
	var st := tpool.stats()
	check(int(st["reused_total"]) >= 1, "P3 复用计数 ≥1（created=%d reused=%d）" % [st["created_total"], st["reused_total"]])
	var rect := Rect2(-9999, -9999, 1, 1)
	var released := tpool.release_outside_view(rect, func(n: Node): return n.position)
	check(released >= 1, "P4 视野外 release_outside_view 回收 ≥1（%d）" % released)
	check(int(tpool.max_active_per_key()) > 0, "P5 池上限从 config 读取（%d）" % tpool.max_active_per_key())

	# ---- 7. hooks 无 AI 可调 ----
	check(hooks.default_status().keys().size() == 4, "H1 状态四值键位（%d）" % hooks.default_status().keys().size())
	var sk := hooks.invoke_skill("probe")
	check(bool(sk.get("available", true)) == false, "H2 技能库未接时 invoke_skill 返回 available=false")
	var ev_rec := hooks.emit_event("probe_evt", {"k": "v"})
	check(bool(ev_rec.get("recorded", false)) or ev_rec.has("text"), "H3 事件总线未注入时内部记录")
	var said := hooks.fallback_say("probe")
	check(said == "", "H4 兜底池未注入时 say 返回空、不依赖 AI")
	check(hooks.snapshot()["event_bus_wired"] == false, "H5 未注入事件实例（可测口径）")

	# ---- 8. 新代码不引用旧 walkmask / 旧烘焙大图 / .tres ----
	var dirty := _scan_new_sources()
	check(dirty.is_empty(), "L1 新 s2 源码零引用旧 walkmask/烘焙大图/旧图名（命中=%s）" % str(dirty))
	var tres := _scan_tres()
	check(tres.is_empty(), "L2 工程无 .tres（命中=%s）" % str(tres))

	ev["grid_dump"] = g.dump()
	ev["objects"] = objs.dump()
	ev["pool"] = pool.stats()
	ev["hooks"] = hooks.snapshot()
	ev["legal_spawn_count"] = legal.size()
	ev["reachable"] = reach.size()
	view.free()
	_write_ev()
	print("== S2.1 step1 foundation: PASS %d / FAIL %d ==" % [passes, fails.size()])
	quit(0 if fails.is_empty() else 1)

func _scan_new_sources() -> Array:
	var root := ProjectSettings.globalize_path("res://").path_join("systems").path_join("s2")
	var bad := ["walkmask", "baked", "map1_", "map2_", "marsh_", "myco_", "scorch_", ".tres"]
	var out: Array = []
	var d := DirAccess.open(root)
	if d == null:
		return out
	d.list_dir_begin()
	var nm := d.get_next()
	while nm != "":
		if not d.current_is_dir() and nm.ends_with(".gd"):
			var txt := FileAccess.get_file_as_string(root.path_join(nm))
			for b in bad:
				if txt.to_lower().contains(b):
					out.append(nm + "::" + b)
		nm = d.get_next()
	d.list_dir_end()
	return out

func _scan_tres() -> Array:
	var root := ProjectSettings.globalize_path("res://")
	var out: Array = []
	var d := DirAccess.open(root)
	if d == null:
		return out
	_scan_tres_dir(d, root, out)
	return out

func _scan_tres_dir(d: DirAccess, prefix: String, out: Array) -> void:
	d.list_dir_begin()
	var nm := d.get_next()
	while nm != "":
		if d.current_is_dir():
			if nm != "." and nm != "..":
				var sub := DirAccess.open(prefix.path_join(nm))
				if sub != null:
					_scan_tres_dir(sub, prefix.path_join(nm), out)
		elif nm.ends_with(".tres"):
			out.append(prefix.path_join(nm))
		nm = d.get_next()
	d.list_dir_end()

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("s2_step1_world_foundation_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))
		f.close()
