extends SceneTree
## S1-C MAP2 连通性测试：connector 合并查询单测 + 营地 flood 全局可达（A-077 真资产）。
## 口径：1024×640 mask 格（cell 4px=0.125m），合并 walk = connector > block walkmask。
## 运行：Godot --headless --path project/godot --script res://tests/map2_connectivity_test.gd -- --evidence=<dir> [--map-profile=map2_v1]

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {"unit": {}, "real": {}}

var main: Node = null
var api: EntityAPI = null
var world: GameWorld = null
var tbl: GameTables = null

const CELL := 4
const GW := 1024
const GH := 640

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
	var f := FileAccess.open(ev_dir.path_join("map2_connectivity_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _solid_img(w: int, h: int, v: int) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGB8)
	img.fill(Color(float(v) / 255.0, float(v) / 255.0, float(v) / 255.0))
	return img

## 合并 walk：营地起点 BFS（4 邻域，cell 4px）
func _flood() -> Dictionary:
	var seen := PackedByteArray()
	seen.resize(GW * GH)
	var total_walkable := 0
	var reachable := 0
	var per_block := {"core": 0, "myco_forest": 0, "marsh": 0, "scorch_waste": 0, "unknown": 0}
	var walk_per_block := {"core": 0, "myco_forest": 0, "marsh": 0, "scorch_waste": 0, "unknown": 0}
	var queue: Array = []
	var start := Vector2i(1112 / CELL, 660 / CELL)
	queue.append(start)
	seen[start.y * GW + start.x] = 1
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for dy in [-1, 0, 1]:
			for dx in [-1, 0, 1]:
				if abs(dx) + abs(dy) != 1:
					continue
				var nx: int = cur.x + int(dx)
				var ny: int = cur.y + int(dy)
				if nx < 0 or ny < 0 or nx >= GW or ny >= GH:
					continue
				if seen[ny * GW + nx] == 1:
					continue
				var st := api.walk_status_at(Vector2(nx * CELL + 2, ny * CELL + 2))
				if st == EntityAPI.WALK_BLOCKED:
					continue
				seen[ny * GW + nx] = 1
				queue.append(Vector2i(nx, ny))
	for gy in GH:
		for gx in GW:
			var st := api.walk_status_at(Vector2(gx * CELL + 2, gy * CELL + 2))
			if st == EntityAPI.WALK_BLOCKED:
				continue
			var col := int(gx * CELL / 2048)
			var row := int(gy * CELL / 1280)
			var blk := tbl.map2_block_at(col, row)
			var bid := String(blk.get("id", "unknown")) if not blk.is_empty() else "unknown"
			walk_per_block[bid] = int(walk_per_block.get(bid, 0)) + 1
			total_walkable += 1
			if seen[gy * GW + gx] == 1:
				reachable += 1
				per_block[bid] = int(per_block.get(bid, 0)) + 1
	return {"seen": seen, "per_block": per_block, "walk_per_block": walk_per_block, "reachable": reachable, "total": total_walkable}

func _reachable(seen: PackedByteArray, p: Vector2) -> bool:
	var gx := int(floor(p.x / CELL))
	var gy := int(floor(p.y / CELL))
	if gx < 0 or gy < 0 or gx >= GW or gy >= GH:
		return false
	return seen[gy * GW + gx] == 1

func _run() -> void:
	print("== MAP2 connectivity test ==")
	GameTables.set_map_profile("map2_v1")
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	api = main.get_node("EntityAPI")
	world = main.get_node("World")
	tbl = GameTables.get_shared()

	# ---- ① connector 合并查询单测：矩形内 255 / 128 / 0 三种 + 越界回退块值
	var unit_img := _solid_img(32, 32, 255)
	unit_img.set_pixel(0, 0, Color(128.0 / 255.0, 128.0 / 255.0, 128.0 / 255.0))  # 128 浅水
	unit_img.set_pixel(1, 0, Color(0, 0, 0))                                    # 0 回退块
	var unit_conn := {
		"id": "unit_c", "kind": "causeway", "rect": Rect2(3000, 300, 128, 128),
		"walkmask": "", "biome": "", "cell_px": CELL, "present": true, "walk_image": unit_img,
	}
	tbl.set_map2_connectors_override([unit_conn])
	check(api.walk_status_at(Vector2(3000 + 16 * CELL + 2, 300 + 16 * CELL + 2)) == EntityAPI.WALK_LAND, "connector 矩形内 255 → 陆（connector 覆盖块值）")
	check(api.walk_status_at(Vector2(3000 + 2, 300 + 2)) == EntityAPI.WALK_SHALLOW, "connector 128 → 浅水×0.6")
	var fb := api.walk_status_at(Vector2(3000 + 1 * CELL + 2, 300 + 2))
	check(fb != EntityAPI.WALK_SHALLOW, "connector cell=0 → 回退块 walkmask（myco 陆，非浅水），实得态 %d" % fb)
	check(api.walk_status_at(Vector2(100, 100)) != EntityAPI.WALK_SHALLOW, "矩形外 → 块 walkmask（核心块）")
	tbl.set_map2_connectors_override([])

	# ---- ② 真实 A-077 connector：营地 flood 合并 walk
	var real_conns: Array = tbl.map2_connectors()
	ev["real"]["connectors"] = []
	for c in real_conns:
		ev["real"]["connectors"].append({"id": String(c.get("id", "")), "kind": String(c.get("kind", "")), "rect": c.get("rect", Rect2()), "present": bool(c.get("present", false))})
	check(real_conns.size() == 3, "A-077 三条 connector 就位，实得 %d" % real_conns.size())
	check(tbl.map2_connectors_manifest_loaded(), "connector manifest 已加载")

	var flood := _flood()
	var seen: PackedByteArray = flood["seen"]
	var pb: Dictionary = flood["per_block"]
	var wb: Dictionary = flood["walk_per_block"]
	var ratio := float(flood["reachable"]) / float(maxi(1, flood["total"]))
	ev["real"]["per_block"] = pb
	ev["real"]["walk_per_block"] = wb
	ev["real"]["reachable"] = flood["reachable"]
	ev["real"]["total"] = flood["total"]
	ev["real"]["ratio"] = ratio
	print("    [real flood] per_block=%s walk=%s reachable=%d/%d" % [JSON.stringify(pb), JSON.stringify(wb), flood["reachable"], flood["total"]])

	check(ratio >= 0.999, "全局连通率 %.2f%%（可达/全可行走 ≥99.9%%），实得 %d/%d" % [ratio * 100.0, flood["reachable"], flood["total"]])
	# 每块：可达格 == 可行走格（无孤岛）
	var block_ok := true
	for bid in ["core", "myco_forest", "marsh", "scorch_waste"]:
		if int(pb.get(bid, 0)) != int(wb.get(bid, 0)):
			block_ok = false
	check(block_ok, "四块全部无孤岛：可达格 == 可行走格（core %d/%d, myco %d/%d, marsh %d/%d, scorch %d/%d）" % [
		pb.get("core", 0), wb.get("core", 0), pb.get("myco_forest", 0), wb.get("myco_forest", 0),
		pb.get("marsh", 0), wb.get("marsh", 0), pb.get("scorch_waste", 0), wb.get("scorch_waste", 0)])
	check(int(pb.get("myco_forest", 0)) == 163840, "myco_forest 全陆 163840 格全可达，实得 %d" % int(pb.get("myco_forest", 0)))
	check(int(pb.get("scorch_waste", 0)) == 163840, "scorch_waste 全陆 163840 格全可达，实得 %d" % int(pb.get("scorch_waste", 0)))

	# ---- ③ 锚点：8 新锚点（4 铁 / 3 entry / 1 精英）+ 核心原 2 entry 全可达
	var new_anchors: Array = []
	for n in tbl.map2_iron_nodes():
		new_anchors.append(n)
	for e in tbl.map2_entry_markers():
		if String(e.get("id", "")).begins_with("entry_"):
			new_anchors.append(e)
	for el in tbl.map2_elite_markers():
		new_anchors.append(el)
	var core_entries: Array = []
	for e in tbl.map2_entry_markers():
		if String(e.get("id", "")) in ["raid_entry_nw", "raid_entry_se"]:
			core_entries.append(e)

	var anchor_report: Array = []
	var new_ok := true
	for a in new_anchors:
		var p: Vector2 = a.get("pos", Vector2.ZERO)
		var ok := _reachable(seen, p)
		anchor_report.append({"id": String(a.get("id", "")), "pos": [p.x, p.y], "reachable": ok})
		if not ok:
			new_ok = false
	var core_report: Array = []
	var core_ok := true
	for e in core_entries:
		var p: Vector2 = e.get("pos", Vector2.ZERO)
		var ok := _reachable(seen, p)
		core_report.append({"id": String(e.get("id", "")), "pos": [p.x, p.y], "reachable": ok})
		if not ok:
			core_ok = false
	ev["real"]["new_anchors"] = anchor_report
	ev["real"]["core_entries"] = core_report
	check(new_anchors.size() == 8, "待达新锚点 8 个（4 铁 / 3 entry / 1 精英），实得 %d" % new_anchors.size())
	check(new_ok, "8 个新锚点全部可达：%s" % JSON.stringify(anchor_report))
	check(core_entries.size() == 2 and core_ok, "核心原 2 entry 仍可达：%s" % JSON.stringify(core_report))

	print("== MAP2 CONNECTIVITY: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	_write_ev()
	main.queue_free()
	await _frames(1)
	quit(0 if fails.is_empty() else 1)
