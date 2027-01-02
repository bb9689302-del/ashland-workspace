extends SceneTree
## S1-D 建筑子系统测试（LAW-1202 S1-D / LAW-1211 §4）：读表 / 网格摆放 / 拆除 / 受击 / 修补 / 引导 / 遮挡 / 储物箱 / 行军床 / 净化装置。
## 运行：Godot --headless --path project/godot --script res://tests/s1_base_test.gd -- --evidence=<dir>
## 装配：main.tscn → World/EntityAPI/player/partner；自建 S1Base 并 configure（不依赖 main 既有 S1Base）。

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

var main: Node = null
var api: EntityAPI = null
var world: GameWorld = null
var tbl: GameTables = null
var player: Entity = null
var partner: Entity = null
const S1BaseScript = preload("res://systems/s1_base.gd")

var b: Node = null
var b2: Node = null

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
	var f := FileAccess.open(ev_dir.path_join("s1_base_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _run() -> void:
	print("== S1-D base building test ==")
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
	b = S1BaseScript.new()
	root.add_child(b)
	b.configure(tbl, world, api, player, partner)
	b.enabled = true
	b2 = S1BaseScript.new()
	root.add_child(b2)
	b2.configure(tbl, world, api, player, partner)
	b2.enabled = true
	b2.seq = 100  # 与 b 错开 id 段，避免共享 EntityAPI 重复注册

	# ============================================================ A. 读表（实表回退值）
	print("-- A. 读表：HP / 网格 / 遮挡 / 修补 / 引导")
	var hp_exp: Dictionary = {"wall_wood": 300.0, "door_wood": 250.0, "stone_wall": 600.0, "cheval_de_frise": 150.0, "campfire": 100.0, "workbench": 300.0, "chest": 200.0, "bed": 200.0, "purifier": 400.0}
	var hp_ok: bool = true
	var hp_got: Dictionary = {}
	for k in hp_exp.keys():
		var v: float = tbl.s1_building_hp(String(k))
		hp_got[String(k)] = v
		if not is_equal_approx(v, float(hp_exp[k])):
			hp_ok = false
	check(hp_ok, "A1 HP 读表：wall_wood 300 / door_wood 250 / stone_wall 600 / cheval 150 / campfire 100 / workbench 300 / chest 200 / bed 200 / purifier 400")
	check(is_equal_approx(tbl.s1_grid_cell_px(), 32.0) and is_equal_approx(tbl.s1_grid_snap_px(), 24.0) and is_equal_approx(tbl.s1_place_max_dist_m(), 12.0) and is_equal_approx(tbl.s1_dismantle_ratio(), 0.7), "A2 网格：cell 32px / snap 24px / 最远 12m / 拆返 0.7")
	var occ: Dictionary = tbl.s1_occlusion_cfg()
	var types: Array = occ.get("types", [])
	check(is_equal_approx(float(occ.get("alpha_when_occluded", 0.0)), 0.35) and bool(occ.get("keep_foot_ring", false)) and types.size() == 4 and types.has("wall") and types.has("canopy") and types.has("roof") and types.has("cliff"), "A3 遮挡：alpha 0.35 / 保留脚底圈 / 四类 wall·canopy·roof·cliff")
	check(is_equal_approx(tbl.s1_repair_seconds(), 8.0) and is_equal_approx(tbl.s1_repair_ratio(), 0.5) and tbl.s1_repair_round() == "ceil", "A4 修补：8s / 材料比 0.5 / 向上取整 ceil")
	var pri: Array = tbl.s1_repair_priority()
	check(pri == ["cheval_de_frise", "wall_wood", "stone_wall", "campfire", "workbench", "chest", "bed", "door_wood"], "A5 修补优先序：拒马→围挡→石墙→营火→工作台→储物箱→行军床→门")
	var guide: Array = tbl.s1_build_guide_order()
	check(guide == ["workbench", "campfire", "chest", "wall_wood", "cheval_de_frise", "stone_wall", "bed"] and tbl.s1_build_guide_long_term() == "purifier", "A6 建家引导 7 件顺序 + 长线件 purifier（不计成型）")
	ev["A"] = {"hp": hp_got, "grid": {"cell_px": tbl.s1_grid_cell_px(), "snap_px": tbl.s1_grid_snap_px(), "max_dist_m": tbl.s1_place_max_dist_m(), "dismantle_ratio": tbl.s1_dismantle_ratio()}, "occlusion": occ, "repair_priority": pri, "guide_order": guide}

	# ============================================================ B. 网格摆放（6 件，故意偏离格心）
	print("-- B. 网格吸附摆放：workbench / campfire / chest / wall_wood×2 / cheval")
	var camp: Vector2 = world.home_point
	var camp_cell: Vector2i = b.cell_of(camp)
	var plan: Array = [
		{"kind": "workbench", "off": Vector2i(-3, -3), "jitter": Vector2(3, -2)},
		{"kind": "campfire", "off": Vector2i(0, -3), "jitter": Vector2(4, 1)},
		{"kind": "chest", "off": Vector2i(1, -3), "jitter": Vector2(-3, 2)},
		{"kind": "wall_wood", "off": Vector2i(-3, 0), "jitter": Vector2(2, -3)},
		{"kind": "wall_wood", "off": Vector2i(-2, 0), "jitter": Vector2(-4, 1)},
		{"kind": "cheval_de_frise", "off": Vector2i(-1, 0), "jitter": Vector2(3, 3)},
	]
	var placed: Array = []
	var b_ok: bool = true
	var ev_b: Array = []
	for entry in plan:
		var kind: String = String(entry["kind"])
		var anchor: Vector2i = camp_cell + Vector2i(entry["off"])
		var p: Vector2 = b.cell_center(anchor) + Vector2(entry["jitter"])
		var res: Dictionary = b.place(kind, anchor)
		if not bool(res.get("ok", false)):
			b_ok = false
			continue
		var rec: Dictionary = res["rec"]
		var rect: Rect2 = b.footprint_rect(anchor, rec["grid"])
		var rec_ok: bool = rec["cell"] == anchor and Vector2(rec["pos"]).distance_to(rect.get_center()) <= 0.01 and b.is_within_snap(p)
		if not rec_ok:
			b_ok = false
		placed.append(rec)
		ev_b.append({"id": String(rec["id"]), "kind": kind, "cell": [anchor.x, anchor.y], "pos": [snappedf(float(rec["pos"].x), 0.1), snappedf(float(rec["pos"].y), 0.1)], "hp": float(rec["hp"])})
	check(b_ok, "B1 6 件摆放：rec.cell==anchor_cell、rec.pos==footprint 中心、偏离点均在 snap 半径 24px 内")
	# 两两不占格相交
	var overlap_ok: bool = true
	for i in placed.size():
		for j in range(i + 1, placed.size()):
			var ca: Array = b._cells_of(placed[i])
			var cb: Array = b._cells_of(placed[j])
			for c in ca:
				if cb.has(c):
					overlap_ok = false
	check(overlap_ok, "B2 6 件占地互不重叠（含 destroyed 判定口径）")
	ev["B"] = {"camp": [camp.x, camp.y], "placements": ev_b}

	# ============================================================ C. 摆放拒绝：overlap / too_far / unknown_kind
	print("-- C. 摆放门禁：overlap / too_far / unknown_kind")
	var r_overlap: Dictionary = b.place("campfire", camp_cell + Vector2i(0, -3))
	check(not bool(r_overlap.get("ok", true)) and String(r_overlap.get("reason", "")) == "overlap", "C1 重叠拒：同格再摆 campfire → overlap")
	var far_anchor: Vector2i = camp_cell + Vector2i(13, 0)
	var far_grid: Vector2i = tbl.s1_building_grid("wall_wood")
	var far_center: Vector2 = b.footprint_rect(far_anchor, far_grid).get_center()
	var far_m: float = far_center.distance_to(camp) / EntityAPI.PX_PER_M
	var r_far: Dictionary = b.place("wall_wood", far_anchor)
	check(not bool(r_far.get("ok", true)) and String(r_far.get("reason", "")) == "too_far" and far_m > 12.0, "C2 超距拒：距营地 %.1fm → too_far（>12m）" % far_m)
	var r_unk: Dictionary = b.place("dragon", camp_cell)
	check(not bool(r_unk.get("ok", true)) and String(r_unk.get("reason", "")) == "unknown_kind", "C3 未知建筑拒：dragon → unknown_kind")

	# ============================================================ D. 拆除返料 70% floor
	print("-- D. 拆除返料：wall_wood → wood 1 / grass 0；workbench → plank 2")
	var ww_ids: Array = []
	var wb_id: String = ""
	for rec in placed:
		if String(rec["kind"]) == "wall_wood":
			ww_ids.append(String(rec["id"]))
		elif String(rec["kind"]) == "workbench":
			wb_id = String(rec["id"])
	var dis1: Dictionary = b.dismantle(String(ww_ids[0]))
	var ref1: Dictionary = dis1.get("refund", {})
	check(bool(dis1.get("ok", false)) and int(ref1.get("wood", -1)) == 1 and int(ref1.get("grass", -1)) == 0 and not b.buildings.has(String(ww_ids[0])) and api.get_entity(String(ww_ids[0])) == null, "D1 拆 wall_wood：返 floor(2×0.7)=1 wood、floor(1×0.7)=0 grass；建筑与 api 实体均移除")
	var dis2: Dictionary = b.dismantle(wb_id)
	var ref2: Dictionary = dis2.get("refund", {})
	check(bool(dis2.get("ok", false)) and int(ref2.get("plank", -1)) == 2 and not b.buildings.has(wb_id), "D2 拆 workbench：返 floor(4×0.7)=2 plank；建筑移除")

	# ============================================================ E. 受击：半血事件 / 归 0 destroyed / 再打拒绝 / 毁后可拆
	print("-- E. 受击：crossed_half 单次事件；归 0 destroyed 留场；再打 rejected；毁后拆返 70%")
	var ww2: String = String(ww_ids[1])
	var d1: Dictionary = b.damage(ww2, 151.0)
	check(bool(d1.get("ok", false)) and is_equal_approx(float(d1.get("hp_after", -1.0)), 149.0) and bool(d1.get("crossed_half", false)) and not bool(d1.get("destroyed", false)), "E1 wall_wood 300 → 151 伤：hp=149，crossed_half=true，未毁")
	var ev_first: Array[String] = b.consume_half_events()
	check(ev_first.size() == 1 and ev_first.has(ww2), "E2 半血事件只出一次（consume_half_events 返回 1 条）")
	var ev_second: Array[String] = b.consume_half_events()
	check(ev_second.is_empty(), "E3 二次 consume 为空（事件已排空）")
	var d2: Dictionary = b.damage(ww2, 149.0)
	check(bool(d2.get("ok", false)) and bool(d2.get("destroyed", false)) and bool(d2.get("newly_destroyed", false)) and b.buildings.has(ww2) and api.get_entity(ww2) != null, "E4 再打 149：hp=0 → destroyed=true，建筑仍在 buildings、api 实体非空")
	var d3: Dictionary = b.damage(ww2, 10.0)
	check(not bool(d3.get("ok", true)) and String(d3.get("reason", "")) == "destroyed", "E5 已毁建筑拒绝再受击：reason=destroyed（不清零消失）")
	var dis3: Dictionary = b.dismantle(ww2)
	var ref3: Dictionary = dis3.get("refund", {})
	check(bool(dis3.get("ok", false)) and int(ref3.get("wood", -1)) == 1 and int(ref3.get("grass", -1)) == 0, "E6 已毁建筑可拆：同返 70%（wood 1 / grass 0）")

	# ============================================================ F. 修补：清单顺序 / 材料 / 8s 引导 / busy / 搭子代修
	print("-- F. 修补：优先序 / ceil 材料 / 8s 计时 / busy / partner 即时修好")
	var chev_id: String = ""
	var cf_id: String = ""
	var chest_id: String = ""
	for rec in placed:
		if String(rec["kind"]) == "cheval_de_frise":
			chev_id = String(rec["id"])
		elif String(rec["kind"]) == "campfire":
			cf_id = String(rec["id"])
		elif String(rec["kind"]) == "chest":
			chest_id = String(rec["id"])
	b.damage(chev_id, 50.0)
	b.damage(cf_id, 40.0)
	var targets: Array = b.repair_targets()
	var t_order: Array = []
	for t in targets:
		t_order.append(String((t as Dictionary).get("kind", "")))
	check(targets.size() == 2 and t_order[0] == "cheval_de_frise" and t_order[1] == "campfire", "F1 修补清单：拒马在前、营火在后（按 s1_repair_priority 排序）")
	var rm_wb: Dictionary = b.repair_materials("workbench")
	var rm_ww: Dictionary = b.repair_materials("wall_wood")
	check(int(rm_wb.get("plank", -1)) == 2 and int(rm_ww.get("wood", -1)) == 1 and int(rm_ww.get("grass", -1)) == 1, "F2 修补材料：workbench ceil(4×0.5)=2 plank；wall_wood ceil(2×0.5)=1 wood、ceil(1×0.5)=1 grass")
	b.bag = {"stick": 3, "stone": 2, "wood": 2, "grass": 2}
	var sr: Dictionary = b.start_repair(chev_id, "player")
	check(bool(sr.get("ok", false)) and is_equal_approx(float(sr.get("seconds", 0.0)), 8.0), "F3 开始修补拒马：ok / 8s")
	b.repair_tick(7.9)
	var info79: Dictionary = b.repairing_info()
	var rec_chev: Dictionary = b.buildings[chev_id]
	check(bool(info79.get("active", false)) and is_equal_approx(float(info79.get("elapsed", 0.0)), 7.9) and is_equal_approx(float(rec_chev.get("hp", -1.0)), 100.0), "F4 7.9s 未好：仍在修补、hp 未回满")
	b.repair_tick(0.2)
	var rec_chev2: Dictionary = b.buildings[chev_id]
	check(not b.repairing_info().get("active", false) and is_equal_approx(float(rec_chev2.get("hp", -1.0)), 150.0) and int(b.bag.get("stick", -1)) == 1 and int(b.bag.get("stone", -1)) == 1, "F5 +0.2s 修好：hp 回满 150、材料扣掉（stick 3→1、stone 2→1）")
	b.damage(cf_id, 40.0)
	var sr2: Dictionary = b.start_repair(cf_id, "player")
	b.damage(chev_id, 50.0)
	var busy_r: Dictionary = b.start_repair(chev_id, "player")
	check(bool(sr2.get("ok", false)) and not bool(busy_r.get("ok", true)) and String(busy_r.get("reason", "")) == "busy", "F6 单通道：营火修补中 → 拒马开始修补被拒 busy")
	b.cancel_repair()
	b.damage(cf_id, 60.0)
	var pr: Dictionary = b.repair_by_partner(cf_id)
	var rec_cf2: Dictionary = b.buildings[cf_id]
	check(bool(pr.get("ok", false)) and is_equal_approx(float(pr.get("hp_after", -1.0)), 100.0) and is_equal_approx(float(rec_cf2.get("hp", -1.0)), 100.0) and int(b.bag.get("wood", -1)) == 1, "F7 搭子代修：即时修好营火 hp=100、扣料 wood 2→1")
	ev["F"] = {"targets": t_order, "repair_materials": {"workbench": rm_wb, "wall_wood": rm_ww}}

	# ============================================================ G. 建家引导：0/7 → 墙未齐 → 7/7 → purifier 不影响成型
	print("-- G. 建家引导：formed / done_count / text / 长线件不计入")
	var g0: Dictionary = b2.guide_state()
	check(int(g0.get("done_count", -1)) == 0 and int(g0.get("total", -1)) == 7 and not bool(g0.get("formed", true)) and String(g0.get("text", "")).contains("0/7"), "G1 空基地：0/7、formed=false、text 含 0/7")
	b2.place("wall_wood", b2.cell_of(world.home_point) + Vector2i(-4, -2))
	var g1: Dictionary = b2.guide_state()
	var wall_step: Dictionary = {}
	for s in g1["steps"]:
		if String((s as Dictionary).get("id", "")) == "wall_wood":
			wall_step = s
	check(int(wall_step.get("have", -1)) == 1 and int(wall_step.get("required", -1)) == 4 and not bool(wall_step.get("done", true)), "G2 墙只造 1：wall_wood 步 have=1/required=4 未完成")
	var g_plan: Array = ["workbench", "campfire", "chest", "wall_wood", "wall_wood", "wall_wood", "cheval_de_frise", "stone_wall", "bed"]
	var g_off: Array = [Vector2i(-4, -4), Vector2i(-2, -4), Vector2i(0, -4), Vector2i(-3, -2), Vector2i(-2, -2), Vector2i(-1, -2), Vector2i(1, -2), Vector2i(2, -2), Vector2i(3, -2)]
	for i in g_plan.size():
		b2.place(String(g_plan[i]), b2.cell_of(world.home_point) + Vector2i(g_off[i]))
	var g2: Dictionary = b2.guide_state()
	check(int(g2.get("done_count", -1)) == 7 and bool(g2.get("formed", false)) and String(g2.get("text", "")).contains("7/7"), "G3 7 件齐：done_count=7、formed=true、text 含 7/7")
	b2.place("purifier", b2.cell_of(world.home_point) + Vector2i(4, -2))
	var g3: Dictionary = b2.guide_state()
	var pur_step: Dictionary = {}
	for s in g3["steps"]:
		if String((s as Dictionary).get("id", "")) == "purifier":
			pur_step = s
	check(bool(g3.get("formed", false)) and int(g3.get("done_count", -1)) == 7 and bool(pur_step.get("long_term", false)), "G4 净化装置为长线件：不计入 total/done_count，formed 不受影响")
	ev["G"] = {"text_empty": String(g0.get("text", "")), "text_full": String(g2.get("text", ""))}

	# ============================================================ H. 遮挡：四类命中 alpha 0.35 / 未遮挡 1.0
	print("-- H. 遮挡判定：wall·canopy·roof·cliff")
	var occ_rect := Rect2(-50.0, -50.0, 100.0, 100.0)
	var h_ev: Dictionary = {}
	for t in ["wall", "canopy", "roof", "cliff"]:
		var res: Dictionary = b.occlusion_alpha(Vector2(0, 0), [{"type": t, "rect": occ_rect}])
		h_ev[t] = {"occluded": bool(res.get("occluded", false)), "alpha": float(res.get("alpha", 1.0)), "keep_foot_ring": bool(res.get("keep_foot_ring", false))}
		check(bool(h_ev[t].get("occluded", false)) and is_equal_approx(float(h_ev[t].get("alpha", 1.0)), 0.35) and bool(h_ev[t].get("keep_foot_ring", false)), "H1 遮挡命中 %s：occluded=true / alpha 0.35 / 保留脚底圈" % t)
	var res_out: Dictionary = b.occlusion_alpha(Vector2(200, 200), [{"type": "wall", "rect": occ_rect}])
	check(not bool(res_out.get("occluded", true)) and is_equal_approx(float(res_out.get("alpha", 0.0)), 1.0), "H2 未遮挡：alpha=1.0")
	var occ_b: Array = b2.building_occluders()
	var occ_kinds: Array = []
	for o in occ_b:
		occ_kinds.append(String((o as Dictionary).get("type", "")))
	check(occ_b.size() >= 3 and occ_kinds.has("wall"), "H3 建筑遮挡物：wall_wood/stone_wall 等非毁建筑转 wall 型 footprint（%d 件）" % occ_b.size())
	ev["H"] = h_ev

	# ============================================================ I. 储物箱：24 格 / 整堆快转 / 拖运 30s
	print("-- I. 储物箱：slots / fast_transfer / haul 30s")
	var chest_b2: String = ""
	for rec in b2.buildings.values():
		if String(rec.get("kind", "")) == "chest":
			chest_b2 = String(rec.get("id", ""))
	check(b2.chest_slots(chest_b2) == 24, "I1 储物箱容量：24 格（container_slots）")
	var bag_ref: Dictionary = {"plank": 5, "herb": 2}
	var ft: Dictionary = b2.chest_fast_transfer(chest_b2, bag_ref, "plank")
	check(bool(ft.get("ok", false)) and int(ft.get("moved", -1)) == 5 and int(bag_ref.get("plank", -1)) == 0 and int(b2.chest_store[chest_b2].get("plank", -1)) == 5, "I2 整堆快转：plank×5 入箱、背包清空、箱内累计 5")
	var cf_b2: String = ""
	for rec in b2.buildings.values():
		if String(rec.get("kind", "")) == "campfire":
			cf_b2 = String(rec.get("id", ""))
	b2.damage(cf_b2, 100.0)
	var ft_bad: Dictionary = b2.chest_fast_transfer(cf_b2, bag_ref, "herb")
	check(not bool(ft_bad.get("ok", true)) and String(ft_bad.get("reason", "")) == "destroyed", "I3 已毁箱子存取拒：reason=destroyed")
	b2.bag = {"herb": 3, "wood": 2}
	var hb: Dictionary = b2.haul_begin(chest_b2)
	check(bool(hb.get("ok", false)), "I4 开始拖运：ok")
	b2.haul_tick(29.0)
	var hs29: Dictionary = b2.haul_state()
	check(bool(hs29.get("active", false)) and float(hs29.get("remaining_s", 0.0)) > 0.5, "I5 29s 未完：拖运中、剩余 >0.5s")
	b2.haul_tick(1.1)
	var hs_done: Dictionary = b2.haul_state()
	check(not bool(hs_done.get("active", true)) and int(b2.bag.get("herb", -1)) == 0 and int(b2.bag.get("wood", -1)) == 0 and int(b2.chest_store[chest_b2].get("herb", -1)) == 3 and int(b2.chest_store[chest_b2].get("wood", -1)) == 2, "I6 30.1s 完成：材料类全部搬入箱子（herb 3、wood 2）、背包清空")

	# ============================================================ J. 行军床：夜拒 / 夜袭拒 / 白天 20s 回满
	print("-- J. 行军床：nap 规则 + 白天恢复 hp/stamina")
	var bed_b2: String = ""
	for rec in b2.buildings.values():
		if String(rec.get("kind", "")) == "bed":
			bed_b2 = String(rec.get("id", ""))
	check(String(b2.can_nap(bed_b2, false, false).get("reason", "")) == "night", "J1 夜晚不可睡：reason=night")
	check(String(b2.can_nap(bed_b2, true, true).get("reason", "")) == "raid", "J2 夜袭期间不可睡：reason=raid")
	check(bool(b2.can_nap(bed_b2, true, false).get("ok", false)), "J3 白天无夜袭：可睡")
	var init: Dictionary = tbl.status_init()
	player.state = {"hp": 20.0, "stamina": 30.0, "hunger": 80.0, "temp": 36.5}
	b2.nap_start(bed_b2)
	b2.nap_tick(20.0, true, false)
	check(is_equal_approx(float(player.state.get("hp", -1.0)), float(init.get("hp", 100.0))) and is_equal_approx(float(player.state.get("stamina", -1.0)), float(init.get("stamina", 100.0))), "J4 白天睡满 20s：hp/stamina 恢复到 status_init 初值")
	b2.nap_start(bed_b2)
	b2.nap_tick(1.0, false, false)
	check(not b2.nap_state().get("active", false), "J5 入睡后入夜：nap_abort 中断，不在睡眠态")

	# ============================================================ K. 净化装置：半径内 factor 0.5 / 外 1.0 / 毁后 1.0
	print("-- K. 净化装置：抑制半径与 debuff 倍率")
	var pur_b2: String = ""
	for rec in b2.buildings.values():
		if String(rec.get("kind", "")) == "purifier":
			pur_b2 = String(rec.get("id", ""))
	var pur_rec: Dictionary = b2.buildings[pur_b2]
	var pur_pos: Vector2 = Vector2(pur_rec["pos"])
	var radius: float = b2.purifier_radius_px()
	check(is_equal_approx(radius, 15.0 * 32.0) and b2.in_purifier_radius(pur_pos) and is_equal_approx(b2.purifier_factor(pur_pos), 0.5), "K1 半径内：15 格×32px、factor=0.5")
	var far_pt: Vector2 = pur_pos + Vector2(500.0, 0.0)
	check(not b2.in_purifier_radius(far_pt) and is_equal_approx(b2.purifier_factor(far_pt), 1.0), "K2 半径外：factor=1.0")
	b2.damage(pur_b2, 400.0)
	check(bool(b2.buildings[pur_b2].get("destroyed", false)) and is_equal_approx(b2.purifier_factor(pur_pos), 1.0), "K3 净化装置被毁：抑刷/减累积失效，factor=1.0")

	# ============================================================ L. 反伤
	print("-- L. 拒马反伤 thorns")
	var chev_b2: String = ""
	for rec in b2.buildings.values():
		if String(rec.get("kind", "")) == "cheval_de_frise":
			chev_b2 = String(rec.get("id", ""))
	check(is_equal_approx(b2.thorns_of(chev_b2), 6.0), "L1 拒马 thorns=6.0（怪物命中自受 6 点）")

	# ============================================================ M. RC2：connector 禁建红区（no_build_rects，仅 MAP2 档）
	print("-- M. 禁建红区：三渡口 rect 内 0 格可建 / rect 部分相交即非法 / 优先于 12m 圈 / rect 外照常")
	GameTables.set_map_profile("map2_v1")
	var nbr: Array = tbl.map2_no_build_rects()
	check(nbr.size() == 3, "M1 map2_no_build_rects 3 条（manifest no_build_rects→Rect2），实得 %d" % nbr.size())
	var m_ev: Array = []
	var cellpx: float = tbl.s1_grid_cell_px()
	var m_all_no_build := true
	for rect in nbr:
		var rr: Rect2 = rect
		for probe in [rr.position + Vector2(cellpx * 0.5, cellpx * 0.5), rr.get_center(), rr.end - Vector2(cellpx * 0.5, cellpx * 0.5)]:
			var a: Vector2i = b2.anchor_cell("wall_wood", probe)
			var gate: Dictionary = b2.can_place("wall_wood", a)
			var pr_nb: Dictionary = b2.place("wall_wood", a)
			var is_nb: bool = not bool(gate.get("ok", true)) and String(gate.get("reason", "")) == "no_build" and String(gate.get("text", "")) == "栈桥/渡口上不能建" and not bool(pr_nb.get("ok", true)) and String(pr_nb.get("reason", "")) == "no_build" and String(pr_nb.get("text", "")) == "栈桥/渡口上不能建"
			if not is_nb:
				m_all_no_build = false
			m_ev.append({"rect": str(rr), "anchor": [a.x, a.y], "ok": bool(gate.get("ok", false)), "reason": String(gate.get("reason", "")), "text": String(gate.get("text", ""))})
	check(m_all_no_build, "M2 三渡口 rect 内多点（角格/中心/尾格）can_place 与 place 全拒：reason=no_build、text=「栈桥/渡口上不能建」、0 格可建")
	# 任意占格落 rect 内即非法：取非格对齐的渡口 rect（x=777），其左边界格 768..800 只咬入 23 px → 部分相交仍 no_build
	var rr1: Rect2 = nbr[1] as Rect2
	var edge_cell := Vector2i(int(floor(rr1.position.x / cellpx)), int(floor(rr1.position.y / cellpx)))
	var edge_rect: Rect2 = b2.footprint_rect(edge_cell, tbl.s1_building_grid("wall_wood"))
	check(not rr1.encloses(edge_rect) and edge_rect.intersects(rr1), "M3 前置：边界格 %s 与 rect %s 部分相交（非全含）" % [str(edge_rect), str(rr1)])
	var g_edge: Dictionary = b2.can_place("wall_wood", edge_cell)
	check(not bool(g_edge.get("ok", true)) and String(g_edge.get("reason", "")) == "no_build" and String(g_edge.get("text", "")) == "栈桥/渡口上不能建", "M3 任意占格落 rect 内即非法：边格部分相交 → no_build（不是 overlap/too_far）")
	var rr0: Rect2 = nbr[0] as Rect2
	var nb_center: Vector2 = rr0.get_center()
	var dist0: float = nb_center.distance_to(camp) / EntityAPI.PX_PER_M
	var g_pri: Dictionary = b2.can_place("wall_wood", b2.anchor_cell("wall_wood", nb_center))
	check(dist0 > 12.0 and String(g_pri.get("reason", "")) == "no_build", "M4 优先级：rect 内点距营地 %.1fm（>12m）仍先报 no_build（优先于 12m 圈 / 重叠校验）" % dist0)
	var cnt_before: int = b2.buildings.size()
	var pr_rej: Dictionary = b2.place("wall_wood", b2.anchor_cell("wall_wood", nb_center))
	check(not bool(pr_rej.get("ok", true)) and String(pr_rej.get("reason", "")) == "no_build" and b2.buildings.size() == cnt_before, "M5 place 被拒后不落建筑（buildings 数不变 %d），返回带 text" % cnt_before)
	var ok_anchor: Vector2i = b2.cell_of(camp) + Vector2i(4, 1)
	var g_ok: Dictionary = b2.can_place("wall_wood", ok_anchor)
	check(bool(g_ok.get("ok", false)) and String(g_ok.get("reason", "")) == "ok" and not b2.in_no_build_rect(b2.footprint_rect(ok_anchor, tbl.s1_building_grid("wall_wood"))), "M6 rect 外（营地旁格）照常可建：ok")
	GameTables.set_map_profile("map_v1")
	check(not b2.in_no_build_rect(rr0) and String(b2.can_place("wall_wood", b2.anchor_cell("wall_wood", nb_center)).get("reason", "")) != "no_build", "M7 切回 map_v1 档：in_no_build_rect 恒 false（回归档无渡口红区，仍是 too_far）")
	ev["M"] = {"no_build_rects": nbr.size(), "probes": m_ev}

	# ============================================================ 写证据
	ev["meta"] = {"test": "s1_base_test", "task": "S1-D 建筑子系统（LAW-1202 / LAW-1211 §4）", "passed": passes, "failed": fails.size(), "fails": fails, "date": "2026-12-23"}
	_write_ev()
	print("== S1-D BASE TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	for f in fails:
		print("   FAILED: " + f)
	quit(0 if fails.is_empty() else 1)
