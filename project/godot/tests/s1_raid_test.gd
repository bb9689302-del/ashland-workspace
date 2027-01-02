extends SceneTree
## S1-D 夜袭调度 + 守夜子系统自测（LAW-1202 S1-D）。
## 运行：Godot --headless --path project/godot --script res://tests/s1_raid_test.gd -- --evidence=<dir>
## 证据：<dir>/s1_raid_test.json（{passes, fails, ev}）。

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
var raid = null
var watch = null
var base = null
var ppm: float = 32.0

## S1Base 缺失时的本地兜底基座（与 systems/s1_base.gd 同接口；真实 S1Base 存在时优先用真实件）。
class StubBase extends RefCounted:
	var buildings: Dictionary = {}
	var thorns_map: Dictionary = {}
	var purifier_pos: Vector2 = Vector2(-99999.0, -99999.0)
	var purifier_radius_m: float = 0.0

	func add_building(p_id: String, p_kind: String, p_pos: Vector2, p_hp: float, p_thorns: float = 0.0) -> void:
		buildings[p_id] = {"id": p_id, "kind": p_kind, "cell": Vector2i.ZERO, "grid": Vector2i(1, 1),
			"pos": p_pos, "hp": p_hp, "hp_max": p_hp, "destroyed": false, "entity": null}
		thorns_map[p_id] = p_thorns

	func damage(id: String, amount: float) -> Dictionary:
		var b: Dictionary = buildings[id]
		var hp0: float = float(b["hp"])
		var hp1: float = maxf(0.0, hp0 - amount)
		var was: bool = bool(b["destroyed"])
		b["hp"] = hp1
		b["destroyed"] = hp1 <= 0.0
		return {"ok": true, "hp_before": hp0, "hp_after": hp1, "destroyed": b["destroyed"],
			"newly_destroyed": hp1 <= 0.0 and not was, "crossed_half": hp1 <= float(b["hp_max"]) * 0.5}

	func thorns_of(id: String) -> float:
		return float(thorns_map.get(id, 0.0))

	func in_purifier_radius(pos: Vector2) -> bool:
		return purifier_radius_m > 0.0 and pos.distance_to(purifier_pos) <= purifier_radius_m * 32.0

	func purifier_factor(pos: Vector2) -> float:
		return 1.0

	func snapshot() -> Dictionary:
		return {"buildings": buildings.duplicate(true)}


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
	var f := FileAccess.open(ev_dir.path_join("s1_raid_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))
		f.close()


func _clear_buildings() -> void:
	if base != null:
		base.buildings.clear()


## 统一建筑落位：真实 S1Base 走 place(kind, cell)；闸门拒收时直接注入记录（测试绕过重叠/距离门禁）；兜底桩走 add_building。
func _add_building(kind: String, pos: Vector2, thorns: float = 0.0) -> String:
	if base.has_method("place"):
		var anchor := Vector2i(floor(pos.x / 32.0), floor(pos.y / 32.0))
		var res: Dictionary = base.place(kind, anchor, {})
		var bid: String = String(res.get("id", ""))
		if bool(res.get("ok", false)):
			return bid
		if bid == "":
			bid = "b_%02d" % base.buildings.size()
		var hp: float = tbl.s1_building_hp(kind)
		base.buildings[bid] = {"id": bid, "kind": kind, "cell": anchor, "grid": Vector2i(1, 1),
			"pos": pos, "hp": hp, "hp_max": hp, "destroyed": false, "entity": ""}
		return bid
	var stub_id: String = "b_%02d" % base.buildings.size()
	base.add_building(stub_id, kind, pos, tbl.s1_building_hp(kind), thorns)
	return stub_id


func _reset_fight() -> void:
	raid.reset()
	_clear_buildings()
	player.state["hp"] = 100.0
	player.state["stamina"] = 100.0
	partner.pos = player.pos + Vector2(2.0 * ppm, 0.0)
	watch.reset()


func _place_unit_at(uid: String, p: Vector2) -> void:
	var u: Dictionary = raid.units[uid]
	var o: WorldObject = u["entity"] as WorldObject
	o.pos = p
	u["pos"] = p
	u["target"] = ""
	u["cooldown"] = 0.0
	u["blocked_s"] = 0.0


func _unit_keys() -> Array:
	return raid.units.keys()


func _run() -> void:
	print("== S1-D raid / watch duty test ==")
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
	ppm = EntityAPI.PX_PER_M

	# 基座：真实 S1Base 存在则用真实件，否则兜底 StubBase。
	var s1base_path := ProjectSettings.globalize_path("res://systems/s1_base.gd")
	if FileAccess.file_exists(s1base_path):
		var S1BaseScript: GDScript = load("res://systems/s1_base.gd")
		if S1BaseScript != null:
			var b = S1BaseScript.new()
			main.add_child(b)
			if b.has_method("configure"):
				b.configure(tbl, world, api, player, partner)
			base = b
	if base == null:
		base = StubBase.new()

	var RaidScript: GDScript = load("res://systems/raid_scheduler.gd")
	raid = RaidScript.new()
	raid.name = "RaidScheduler"
	main.add_child(raid)
	raid.configure(tbl, world, api, player, partner, base, null)
	raid.enabled = true

	var WatchScript: GDScript = load("res://systems/watch_duty.gd")
	watch = WatchScript.new()
	watch.configure(tbl, partner, player, api, raid, base)

	# ============================================================ A. 读表
	print("-- A. 读表对账")
	var cnt_ok: bool = tbl.s1_raid_count_for_night(1) == 0 and tbl.s1_raid_count_for_night(2) == 1 and tbl.s1_raid_count_for_night(3) == 3 and tbl.s1_raid_count_for_night(4) == 4 and tbl.s1_raid_count_for_night(5) == 5 and tbl.s1_raid_count_for_night(6) == 5
	check(cnt_ok, "A1 夜袭日程 count：1→0 / 2→1 / 3→3 / 4→4 / 5→5 / 6→沿用末档 5")
	var comp5: Array = tbl.s1_raid_composition_for_night(5)
	var comp3: Array = tbl.s1_raid_composition_for_night(3)
	check(comp5.has("elite") and comp5.size() == 5 and comp3.size() == 3 and not comp3.has("elite"), "A2 编成：第 5 夜含 1 elite（共 5），第 3 夜全 threat（共 3）")
	var elite: Dictionary = tbl.raid_threat("elite")
	var thr: Dictionary = tbl.raid_threat("threat")
	var elite_ok: bool = is_equal_approx(float(elite["hp"]), 120.0) and is_equal_approx(float(elite["damage_player"]), 12.0) and is_equal_approx(float(elite["damage_building"]), 12.0) and is_equal_approx(float(elite["move_speed_mps"]), 1.7)
	check(elite_ok, "A3 elite 表：hp 120 / 咬玩家 12 / 拆建筑 12 / 移速 1.7")
	var ed_drop: Dictionary = elite.get("drop", {})
	var elite_drop_ok: bool = int(ed_drop.get("beast_armor", 0)) >= 1 and int(ed_drop.get("pure_crystal", 0)) >= 1
	check(elite_drop_ok, "A4 elite 必掉：异兽甲壳≥1 + 纯能结晶≥1")
	var thr_ok: bool = is_equal_approx(float(thr["hp"]), 60.0) and is_equal_approx(float(thr["damage_player"]), 8.0) and is_equal_approx(float(thr["damage_building"]), 8.0) and is_equal_approx(float(thr["attack_cooldown_s"]), 1.2) and is_equal_approx(float(thr["move_speed_mps"]), 1.9)
	check(thr_ok, "A5 threat 表：hp 60 / 咬玩家 8 / 拆建筑 8 / cd 1.2s / 移速 1.9")
	var warn_ok: bool = is_equal_approx(tbl.raid_warn_s(), 90.0) and is_equal_approx(tbl.raid_block_seconds(), 1.5) and is_equal_approx(tbl.raid_thorns(), 6.0)
	check(warn_ok, "A6 预警 90s / 挡路 1.5s 转攻 / 拒马反伤 6.0")
	var prio: Array = tbl.raid_building_priority()
	check(prio[0] == "cheval_de_frise" and prio[1] == "wall_wood" and prio[2] == "stone_wall" and prio[3] == "door_wood", "A7 建筑优先序：拒马→菌木围挡→石墙→菌木门")
	var watch_ok: bool = is_equal_approx(tbl.watch_num("stop_below_points", 25.0), 25.0) and is_equal_approx(tbl.watch_num("engage_radius_m", 6.0), 6.0) and is_equal_approx(tbl.watch_num("partner_attack_damage", 30.0), 30.0) and is_equal_approx(tbl.watch_num("chase_limit_from_post_m", 4.0), 4.0) and is_equal_approx(tbl.watch_num("scan_turn_s", 5.0), 5.0)
	check(watch_ok, "A8 守夜表：体力阈值 25 / 迎敌 6m / 一刀 30 / 追击圈 4m / 扫视 5s")
	var hp_ok: bool = is_equal_approx(tbl.s1_building_hp("cheval_de_frise"), 150.0) and is_equal_approx(tbl.s1_building_hp("wall_wood"), 300.0)
	check(hp_ok, "A9 建筑 hp：拒马 150 / 菌木围挡 300")
	ev["A"] = {"counts": {"1": tbl.s1_raid_count_for_night(1), "2": tbl.s1_raid_count_for_night(2), "3": tbl.s1_raid_count_for_night(3), "4": tbl.s1_raid_count_for_night(4), "5": tbl.s1_raid_count_for_night(5), "6": tbl.s1_raid_count_for_night(6)},
		"elite": elite, "threat": thr, "priority": prio}

	# ============================================================ B. 全流程（第 3/4/5 夜）
	print("-- B. 夜袭全流程：warn → active → cleared")
	var flow_summary: Array = []
	for night in [3, 4, 5]:
		_reset_fight()
		raid.tick(0.01, night, 360.0, 300.0)
		var wi: Dictionary = raid.warn_info()
		var exp_hi: int = tbl.s1_raid_count_for_night(night)
		var exp_lo: int = exp_hi
		for k in tbl.s1_raid_composition_for_night(night):
			if String(k) == "elite":
				exp_lo -= 1
		check(bool(wi["active"]) and wi["size_range"] == [exp_lo, exp_hi], "B%d 第 %d 夜预警：active=true，规模区间 %s" % [night, night, str(wi["size_range"])])
		check(String(wi["dir_label"]) != "" and String(wi["text"]).begins_with("夜袭预警"), "B%d 第 %d 夜方向：dir_label=%s，text=%s" % [night, night, String(wi["dir_label"]), String(wi["text"])])
		raid.tick(89.0, night, 360.0, 300.0)
		check(raid.units.is_empty(), "B%d 第 %d 夜预警 89s 后仍无单位" % [night, night])
		raid.tick(1.5, night, 360.0, 300.0)
		var exp_n: int = tbl.s1_raid_count_for_night(night)
		check(raid.is_active() and raid.units.size() == exp_n, "B%d 第 %d 夜开袭：active，单位 %d 只" % [night, night, exp_n])
		var min_dist: float = 9999.0
		for uid in raid.units.keys():
			var u: Dictionary = raid.units[uid]
			var o: WorldObject = u["entity"] as WorldObject
			min_dist = minf(min_dist, o.pos.distance_to(world.home_point) / ppm)
		check(min_dist >= 18.0 - 0.05, "B%d 第 %d 夜生成点距营地 ≥18m（实测最小 %.2f m）" % [night, night, min_dist])
		var hud: Dictionary = raid.hud_state()
		check(String(hud["banner"]) == "夜袭中 剩余 %d 只" % exp_n and (hud["bars"] as Array).size() == exp_n, "B%d HUD：banner=「夜袭中 剩余 %d 只」，bars 数=单位数" % [night, exp_n])
		# 全部击杀
		for uid in _unit_keys().duplicate():
			raid.attack_unit(String(uid), 99999.0, "test")
		raid.tick(0.05, night, 360.0, 300.0)
		check(raid.state == "done" and raid.remaining() == 0, "B%d 第 %d 夜全灭后收尾：done / 剩余 0" % [night, night])
		var end_ok: bool = false
		for e in raid.raid_log:
			var ed2: Dictionary = e
			if String(ed2.get("op", "")) == "raid_end" and String(ed2.get("reason", "")) == "cleared":
				end_ok = true
		check(end_ok, "B%d raid_log 有 raid_end(cleared)" % night)
		flow_summary.append({"night": night, "units": exp_n, "min_dist_m": snappedf(min_dist, 0.01), "kills": raid.kills})
		# 第 5 夜：elite 死亡掉落入包
		if night == 5:
			var armor: int = int(world.bag.get("beast_armor", 0))
			var crystal: int = int(world.bag.get("pure_crystal", 0))
			check(armor >= 1 and crystal >= 1, "B5 第 5 夜 elite 死亡：背包 beast_armor≥1、pure_crystal≥1（实测 %d/%d）" % [armor, crystal])
	ev["B"] = {"flows": flow_summary, "raid_log": raid.raid_log.duplicate(true), "combat_log": raid.combat_log.duplicate(true), "drop_log": raid.drop_log.duplicate(true)}

	# 净化半径过滤：把 NW 入口罩进净化圈 → 只留 SE 入口。
	print("-- B2. 入口净化半径过滤")
	_reset_fight()
	var pts: Array = tbl.raid_entry_points()
	var nw_pos: Vector2 = Vector2.ZERO
	for ep in pts:
		var epd: Dictionary = ep
		if String(epd.get("name", "")).contains("nw"):
			nw_pos = Vector2(epd.get("pos", Vector2.ZERO))
	# 测试直接注入净化装置记录（绕过放置距离门禁；真实/兜底基座同口径）。
	base.buildings["pur_test"] = {"id": "pur_test", "kind": "purifier", "cell": Vector2i.ZERO,
		"grid": Vector2i(2, 2), "pos": nw_pos, "hp": 400.0, "hp_max": 400.0, "destroyed": false, "entity": ""}
	if base.has_method("add_building"):
		base.purifier_pos = nw_pos
		base.purifier_radius_m = 30.0
	raid.tick(0.01, 3, 360.0, 300.0)
	check(raid.warn_active(), "B2 净化圈压住 NW 后仍进入预警态（SE 入口合法）")
	var entry_se: bool = String(raid._entry_name).contains("se")
	check(entry_se, "B2 被过滤后选中 SE 入口（entry=%s）" % raid._entry_name)

	# ============================================================ C. 教学夜 / 第 2 夜
	print("-- C. 教学夜 0 / 第 2 夜 1 只")
	_reset_fight()
	raid.tick(0.01, 1, 360.0, 300.0)
	check(raid.state == "done" and raid.units.is_empty(), "C1 第 1 夜（教学夜）：done，无单位")
	var no_raid: bool = false
	for e in raid.raid_log:
		var ed_c: Dictionary = e
		if String(ed_c.get("op", "")) == "no_raid":
			no_raid = true
	check(no_raid, "C1 raid_log 记 no_raid(schedule_zero)")
	_reset_fight()
	raid.tick(0.01, 2, 360.0, 300.0)
	raid.tick(89.0, 2, 360.0, 300.0)
	raid.tick(1.5, 2, 360.0, 300.0)
	check(raid.is_active() and raid.units.size() == 1, "C2 第 2 夜教学夜袭：1 只单位出场")

	# ============================================================ E. 常规刷怪暂停
	print("-- E. 常规刷怪暂停口径")
	_reset_fight()
	check(not raid.normal_spawn_paused(), "E1 idle 期：常规刷怪不暂停")
	raid.tick(0.01, 3, 360.0, 300.0)
	check(raid.normal_spawn_paused(), "E2 warn 期：常规刷怪暂停")
	raid.tick(89.0, 3, 360.0, 300.0)
	raid.tick(1.5, 3, 360.0, 300.0)
	check(raid.normal_spawn_paused(), "E3 active 期：常规刷怪暂停")

	# ============================================================ F. 索敌 / 挡路转攻
	print("-- F. 索敌与挡路")
	_reset_fight()
	raid.tick(0.01, 3, 360.0, 300.0)
	raid._start_raid(3)
	var f_uid: String = String(_unit_keys()[0])
	var f_u: Dictionary = raid.units[f_uid]
	_place_unit_at(f_uid, player.pos + Vector2(2.0 * ppm, 0.0))
	raid.tick(0.1, 3, 360.0, 300.0)
	check(String(f_u["target"]) == player.id, "F1 单位进入 6m 夜索敌圈 → target=玩家")
	# 挡路：玩家与单位之间放围挡 + 拒马（优先序拒马在前）。
	var p1: Vector2 = player.pos
	var u1: Vector2 = f_u["pos"]
	var mid: Vector2 = (p1 + u1) * 0.5
	var wall_id: String = _add_building("wall_wood", mid)
	var chev_id: String = _add_building("cheval_de_frise", mid + Vector2(6.0, 0.0), tbl.raid_thorns())
	raid.tick(1.6, 3, 360.0, 300.0)
	check(String(f_u["target"]) != player.id, "F2 挡路累计 1.5s 后目标离开玩家")
	var tgt_kind: String = ""
	if base.buildings.has(String(f_u["target"])):
		tgt_kind = String(base.buildings[String(f_u["target"])].get("kind", ""))
	check(tgt_kind == "cheval_de_frise", "F3 转攻建筑按优先序先选拒马（实际 kind=%s）" % tgt_kind)
	var block_log: bool = false
	for e in raid.combat_log:
		var ed_f: Dictionary = e
		if String(ed_f.get("op", "")) == "block_retarget":
			block_log = true
	check(block_log, "F3 combat_log 记 block_retarget")

	# ============================================================ G. 建筑受击 / 拒马反伤
	print("-- G. 建筑受击与反伤")
	_reset_fight()
	raid.tick(0.01, 3, 360.0, 300.0)
	raid._start_raid(3)
	var g_uid: String = String(_unit_keys()[0])
	var g_u: Dictionary = raid.units[g_uid]
	var g_chev: String = _add_building("cheval_de_frise", world.home_point + Vector2(4.0 * ppm, 0.0), tbl.raid_thorns())
	var chev_rec0: Dictionary = base.buildings[g_chev]
	_place_unit_at(g_uid, Vector2(chev_rec0["pos"]) + Vector2(18.0, 18.0))
	g_u["target"] = g_chev
	raid.tick(0.05, 3, 360.0, 300.0)
	var chev_rec: Dictionary = base.buildings[g_chev]
	check(is_equal_approx(float(chev_rec["hp"]), 142.0), "G1 拒马命中 1 次：hp 150→142（threat 拆建筑 8）")
	check(is_equal_approx(float(g_u["hp"]), 54.0), "G1 命中后攻击者反伤 6：单位 hp 60→54")
	var g_before: int = raid.kills
	var g_units_before: int = raid.units.size()
	# 10 次命中反伤 60 → 单位死；循环驱动到单位消失。
	var ticks: int = 0
	while raid.units.has(g_uid) and ticks < 400:
		raid.tick(0.05, 3, 360.0, 300.0)
		ticks += 1
	check(not raid.units.has(g_uid) and raid.kills == g_before + 1, "G2 连续反伤致死：单位移除、kills+1（units %d→%d，kills %d→%d）" % [g_units_before, raid.units.size(), g_before, raid.kills])

	# ============================================================ H. 建筑被毁 → 回索玩家
	print("-- H. 建筑被毁 retarget 玩家")
	_reset_fight()
	raid.tick(0.01, 3, 360.0, 300.0)
	raid._start_raid(3)
	var h_uid: String = String(_unit_keys()[0])
	var h_u: Dictionary = raid.units[h_uid]
	var h_wall: String = _add_building("wall_wood", player.pos + Vector2(3.0 * ppm, 0.0))
	_place_unit_at(h_uid, player.pos + Vector2(5.0 * ppm, 0.0))
	h_u["target"] = h_wall
	base.damage(h_wall, 300.0)
	raid.tick(0.05, 3, 360.0, 300.0)
	check(String(h_u["target"]) == player.id, "H1 建筑被毁后单位立即回索玩家")
	var retarget_log: bool = false
	for e in raid.combat_log:
		var ed_h: Dictionary = e
		if String(ed_h.get("op", "")) == "retarget_player":
			retarget_log = true
	check(retarget_log, "H2 combat_log 记 retarget_player(building_destroyed)")

	# ============================================================ I. 玩家受击
	print("-- I. 玩家受击")
	_reset_fight()
	raid.tick(0.01, 3, 360.0, 300.0)
	raid._start_raid(3)
	var i_uid: String = String(_unit_keys()[0])
	var i_u: Dictionary = raid.units[i_uid]
	_place_unit_at(i_uid, player.pos + Vector2(1.5 * ppm, 0.0))
	var hp0: float = float(player.state["hp"])
	raid.tick(0.05, 3, 360.0, 300.0)
	var hp1: float = float(player.state["hp"])
	check(hp1 < hp0 and is_equal_approx(hp0 - hp1, 8.0), "I1 贴近玩家后 cooldown 到点咬 8（hp %.1f→%.1f）" % [hp0, hp1])
	check(raid.player_hit_log.size() >= 1, "I2 player_hit_log 记玩家被咬记录")

	# ============================================================ J. 守夜
	print("-- J. 守夜 WatchDuty")
	_reset_fight()
	# J1 派岗
	var post: Vector2 = player.pos + Vector2(4.0 * ppm, 0.0)
	watch.assign(post, 0.0)
	check(watch.watching, "J1 assign 后 watching=true")
	# J2 体力不足离岗
	player.state["stamina"] = 100.0
	partner.state["stamina"] = 20.0
	var lr: Dictionary = watch.tick(0.1)
	check(bool(lr["leave"]) and not watch.watching, "J2 体力 20<25 → leave=true、watching=false")
	check(String(lr["reason"]) == "体力不够" and watch.leave_reason == "体力不够", "J2 离岗原因=体力不够")
	# J3 扫视转向
	partner.state["stamina"] = 100.0
	watch.assign(post, 0.0)
	var f0: Vector2 = watch.facing
	watch.tick(5.0)
	var f1: Vector2 = watch.facing
	check(absf(f0.dot(f1)) < 0.01, "J3 扫视满 5s 朝向转 90°（dot≈0）")
	var scan_log: bool = false
	for e in watch.log_arr:
		var ed_j: Dictionary = e
		if String(ed_j.get("op", "")) == "scan_turn":
			scan_log = true
	check(scan_log, "J3 log_arr 记 scan_turn")
	# J4 敌人在 post 4m 内 → 30 一刀，2 刀杀 60hp 狗
	raid.tick(0.01, 3, 360.0, 300.0)
	raid._start_raid(3)
	var j_uid: String = String(_unit_keys()[0])
	var j_u: Dictionary = raid.units[j_uid]
	var je: WorldObject = j_u["entity"] as WorldObject
	je.pos = post + Vector2(1.0 * ppm, 0.0)
	j_u["pos"] = je.pos
	watch.tick(0.1)
	check(watch.hits == 1 and is_equal_approx(float(j_u["hp"]), 30.0), "J4 post 4m 内迎敌：一刀 30（狗 hp 60→30），hits=1")
	watch.tick(1.1)
	check(not raid.units.has(j_uid) and watch.hits == 2, "J4 第二刀击杀（hits=2，单位移除）")
	# J5 敌人在 6m 外 → 不攻击、partner 不出 post 4m
	_reset_fight()
	raid.tick(0.01, 3, 360.0, 300.0)
	raid._start_raid(3)
	var j5_uid: String = String(_unit_keys()[0])
	var j5_u: Dictionary = raid.units[j5_uid]
	var je5: WorldObject = j5_u["entity"] as WorldObject
	partner.pos = post
	je5.pos = post + Vector2(8.0 * ppm, 0.0)
	j5_u["pos"] = je5.pos
	watch.assign(post, 0.0)
	var hits0: int = watch.hits
	watch.tick(0.1)
	watch.tick(0.1)
	check(watch.hits == hits0 and is_equal_approx(float(j5_u["hp"]), 60.0), "J5 敌人 8m 外：无攻击、狗 hp 不变")
	check(partner.pos.distance_to(post) <= 4.0 * ppm + 1.0, "J5 partner 不出 post 4m 圈")

	ev["J"] = {"watch_state": watch.get_state(), "watch_log": watch.log_arr.duplicate(true)}
	ev["meta"] = {"test": "s1_raid_test", "task": "S1-D 夜袭调度 + 守夜", "date": "2026-12-23",
		"passes": passes, "fails": fails.size()}
	_write_ev()
	print("== S1-D RAID TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	for f in fails:
		print("   FAILED: " + f)
	quit(0 if fails.is_empty() else 1)
