extends SceneTree
## S1 收口 · S1-D 玩家入口/渲染缺口（R-073 逐条）集成测试：
##   E 交互（行军床白天小憩/夜拒/取消；净化装置状态）；玩家四类遮挡 α（0.35 + 保脚环）；
##   mood 贴图挂 partner（s1_mood 1:1 → Sprite2D「Mood」）；sfx 占位（AudioStreamPlayer stream=null）；
##   M_REPAIR 代修（order_partner_repair → move_to → interact×1 → hp 回满 → 回 M_FOLLOW）。
## 运行：Godot --headless --path project/godot --script res://tests/s1_close_test.gd -- --evidence=<dir>

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}
var main: Node = null
var world: GameWorld = null
var tbl: GameTables = null
var il: InputMapLayer = null
var hud: S0Hud = null
var partner: PartnerEntity = null
var player: PlayerEntity = null
var base = null
var raid = null
var mood = null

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

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("s1_close_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	print("== S1 close · S1-D gaps test ==")
	GameTables.set_map_profile("fixture_wp9")
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(3)
	world = main.get_node("World") as GameWorld
	tbl = GameTables.get_shared()
	il = main.input_layer as InputMapLayer
	hud = main.hud as S0Hud
	partner = main.partner as PartnerEntity
	player = main.player as PlayerEntity
	base = main.s1_base
	raid = main.raid
	mood = main.mood_fx
	main.s1d_enabled = true
	base.enabled = true
	raid.enabled = true
	main.watch.enabled = true
	main.event_v0.auto_time = false
	main.event_v0.time_s = 10.0
	await _frames(2)

	# ---------- 0. 接线 ----------
	print("-- wiring")
	check(il.event_v0 == main.event_v0, "input_layer.event_v0 已注入（E 交互判昼夜）")
	check(main.sfx != null and (main.sfx as Node).get_child_count() >= 2, "Sfx 节点已建（AudioStreamPlayer 池 ≥2）")
	check(main.sfx.has_entry("hum") and main.sfx.has_entry("alert_tone") and main.sfx.has_entry("cheer") and main.sfx.has_entry("raid_warn"), "最小 sfx 表：hum/alert_tone/cheer/raid_warn 均在表")

	# ---------- 1. 摆放 行军床 + 净化装置 ----------
	print("-- place bed + purifier")
	var camp: Vector2 = world.home_point
	var r_bed: Dictionary = base.place("bed", base.anchor_cell("bed", camp + Vector2(96, 0)))
	var r_pur: Dictionary = base.place("purifier", base.anchor_cell("purifier", camp + Vector2(-128, 0)))
	check(bool(r_bed.get("ok", false)) and bool(r_pur.get("ok", false)), "放置：行军床 %s / 净化装置 %s" % [String(r_bed.get("reason", "")), String(r_pur.get("reason", ""))])
	var bed_id: String = String(r_bed.get("id", ""))
	var bed_pos: Vector2 = (r_bed.get("rec", {}) as Dictionary).get("pos", camp)
	var pur_id: String = String(r_pur.get("id", ""))
	var pur_pos: Vector2 = (r_pur.get("rec", {}) as Dictionary).get("pos", camp)

	# ---------- 2. E 交互：净化装置状态 ----------
	print("-- E · purifier")
	il.hovered_id = ""
	il.cursor_pos = pur_pos
	il._interact_e()
	var lc: Dictionary = il.get_last_command()
	check(String(lc.get("verb", "")) == "purifier_info" and bool(lc.get("ok", false)) and bool(lc.get("in_radius", false)) and absf(float(lc.get("factor", 1.0)) - 0.5) < 0.001, "E 净化装置 → purifier_info（圈内 ×0.5，radius=%.0f m）「%s」" % [float(lc.get("radius_m", 0.0)), String(lc.get("text", ""))])

	# ---------- 3. E 交互：行军床白天小憩 / 取消 / 夜拒 ----------
	print("-- E · bed nap")
	il.cursor_pos = bed_pos
	il._interact_e()
	lc = il.get_last_command()
	check(String(lc.get("verb", "")) == "nap" and bool(lc.get("ok", false)) and bool(base.nap_state().get("active", false)), "E 行军床（白天）→ nap_start：%s" % String(lc.get("text", "")))
	il._interact_e()
	lc = il.get_last_command()
	check(String(lc.get("verb", "")) == "nap_cancel" and not bool(base.nap_state().get("active", true)), "E 再次 → nap_cancel 停止小憩")
	main.event_v0.time_s = 400.0   # 夜段（daylight=300）
	il._interact_e()
	lc = il.get_last_command()
	check(String(lc.get("verb", "")) == "nap_reject" and String(lc.get("reason", "")) == "night", "E 行军床（夜晚）→ nap_reject/night：%s" % String(lc.get("text", "")))
	main.event_v0.time_s = 10.0
	# 无目标
	il.cursor_pos = Vector2(5, 5)
	il._interact_e()
	lc = il.get_last_command()
	check(String(lc.get("verb", "")) == "e" and not bool(lc.get("ok", true)) and String(lc.get("reason", "")) == "no_target", "E 无目标 → no_target（不崩）")

	# ---------- 4. 玩家遮挡 α（四类遮挡同搭子） ----------
	print("-- player occlusion")
	var ores: Dictionary = base.occlusion_alpha(player.pos, base.building_occluders())
	player.apply_occlusion(ores)
	var ps: Dictionary = player.get_occlusion_state()
	check(ps.has("occluded") and ps.has("alpha") and ps.has("keep_foot_ring") and absf(float(ps.get("alpha", 0.0)) - float(ores.get("alpha", -1.0))) < 0.001, "玩家 apply_occlusion：返回 %s" % JSON.stringify(ps))
	player.apply_occlusion({"occluded": true, "alpha": 0.35, "keep_foot_ring": true})
	ps = player.get_occlusion_state()
	check(bool(ps.get("occluded", false)) and absf(float(ps.get("alpha", 1.0)) - 0.35) < 0.001 and absf(float(ps.get("actor_alpha", 1.0)) - 0.35) < 0.001, "玩家被遮 → 主体 alpha=0.35（actor=%.2f）" % float(ps.get("actor_alpha", 1.0)))
	player.apply_occlusion({"occluded": false, "alpha": 1.0, "keep_foot_ring": true})
	check(absf(float(player.get_occlusion_state().get("actor_alpha", 0.0)) - 1.0) < 0.001, "未遮 → 玩家 alpha 回 1.0")

	# ---------- 5. mood 贴图挂 partner（s1_mood 1:1） ----------
	print("-- mood sprite")
	var m0: int = Time.get_ticks_msec()
	var mr: Dictionary = mood.request_mood("happy", m0)
	check(bool(mr.get("accepted", false)) and String(mr.get("art", "")) == "mood_happy", "mood 请求 happy → art=mood_happy")
	main._s1d_tick(0.0)
	var ms: Dictionary = partner.get_mood_state()
	check(String(ms.get("art", "")) == "mood_happy" and bool(ms.get("visible", false)) and bool(ms.get("has_tex", false)), "partner 表情挂点：art=mood_happy visible=%s has_tex=%s" % [str(ms.get("visible", false)), str(ms.get("has_tex", false))])
	var sad: Dictionary = partner.set_mood_art("mood_scared")
	check(bool(sad.get("ok", false)) and bool(sad.get("visible", false)), "partner.set_mood_art(mood_scared) → ok/visible")
	var hid: Dictionary = partner.set_mood_art("")
	check(bool(hid.get("ok", false)) and not bool(hid.get("visible", true)), "partner.set_mood_art(\"\") → 隐藏")
	var bad: Dictionary = partner.set_mood_art("mood_nope")
	check(not bool(bad.get("ok", true)) and String(bad.get("reason", "")) == "tex_missing", "不存在的 mood 贴图 → tex_missing 不崩")

	# ---------- 6. sfx 占位 ----------
	print("-- sfx placeholder")
	var p1: Dictionary = main.sfx.play("alert_tone", "test")
	check(not bool(p1.get("played", true)) and String(p1.get("reason", "")) == "placeholder_no_stream" and bool(p1.get("known", false)), "sfx.play(alert_tone) → played=false reason=placeholder_no_stream（占位：无 stream 不出声）")
	var mv: Dictionary = mood.request_mood("alert", m0 + 5000)
	if bool(mv.get("accepted", false)):
		main._play_sfx(String(mv.get("sfx", "")), "mood_alert")
	var st: Dictionary = main.sfx.get_state()
	check(int(st.get("played_calls", 0)) >= 2 or int((st.get("counts", {}) as Dictionary).get("alert_tone", 0)) >= 1, "sfx 计数记录：%s" % JSON.stringify(st.get("counts", {})))

	# ---------- 7. M_REPAIR 代修 ----------
	print("-- M_REPAIR")
	var full: Dictionary = main.order_partner_repair(bed_id)
	check(not bool(full.get("ok", true)) and String(full.get("reason", "")) == "full_hp", "满血下单 → full_hp 拒绝")
	var dmg: Dictionary = base.damage(bed_id, 80.0)
	check(float(dmg.get("hp_after", 999.0)) < 200.0, "损坏行军床 hp_after=%.0f" % float(dmg.get("hp_after", 0.0)))
	var need: Dictionary = base.repair_materials("bed")
	var bag: Dictionary = world.bag
	for k in need.keys():
		bag[String(k)] = int(bag.get(String(k), 0)) + int(need[k]) + 1
	var need_key: String = String(need.keys()[0]) if not need.is_empty() else ""
	var before: int = int(bag.get(need_key, 0))
	check(need_key != "" and before >= 1, "床修补材料表非空：%s" % JSON.stringify(need))
	check(String(partner.MACRO_SHORT.get("M_REPAIR", "")) == "代修", "MACRO_SHORT 含 M_REPAIR=代修")
	partner.pos = bed_pos + Vector2(-40, 0)
	var ord: Dictionary = main.order_partner_repair(bed_id)
	check(bool(ord.get("ok", false)) and String(ord.get("macro", "")) == "M_REPAIR" and partner.get_macro() == "M_REPAIR", "order_partner_repair → ok，搭子宏=M_REPAIR（move_to 建筑）")
	check(bool(main.get_repair_job_state().get("active", false)), "代修任务 active（id=%s）" % String(main.get_repair_job_state().get("id", "")))
	# 未到位 → 不修；同时验证 main._s1d_tick 把代修进度回喂 HUD
	partner.pos = bed_pos + Vector2(-120, 0)
	main._s1d_tick(0.0)
	var hps: Dictionary = hud.get_repair_panel_state()
	var hpr: Dictionary = hps.get("partner_repair", {})
	check(bool(hpr.get("active", false)) and String(hpr.get("id", "")) == bed_id, "main._s1d_tick → hud.set_partner_repair_state 回喂（搭子代修进度 active id=%s）" % String(hpr.get("id", "")))
	check(float(base.buildings[bed_id].get("hp", 0.0)) < 200.0 and bool(main.get_repair_job_state().get("active", false)), "未到位（120px）→ 不扣料不修补，任务仍 active")
	partner.pos = bed_pos + Vector2(-40, 0)
	main._repair_job_tick()
	var rec: Dictionary = base.buildings[bed_id]
	check(absf(float(rec.get("hp", 0.0)) - float(rec.get("hp_max", 1.0))) < 0.001 and not bool(main.get_repair_job_state().get("active", true)) and partner.get_macro() == "M_FOLLOW", "到位 → interact(material)×1 → hp 回满 (%.0f/%.0f)，任务清，回 M_FOLLOW" % [float(rec.get("hp", 0.0)), float(rec.get("hp_max", 1.0))])
	check(int(bag.get(need_key, 0)) == before - int(need[need_key]), "代修扣料 ×1：%s %d→%d" % [need_key, before, int(bag.get(need_key, 0))])
	# 宏被外部抢占 → 任务取消
	base.damage(bed_id, 60.0)
	for k in need.keys():
		bag[String(k)] = int(bag.get(String(k), 0)) + int(need[k])
	partner.pos = bed_pos + Vector2(-200, 0)
	main.order_partner_repair(bed_id)
	partner.set_macro("M_FOLLOW")
	main._repair_job_tick()
	check(not bool(main.get_repair_job_state().get("active", true)) and float(base.buildings[bed_id].get("hp", 0.0)) < 200.0, "宏被抢占 → 代修任务取消（耗时不修）")
	# HUD 行内「代修」按钮信号 → main.order_partner_repair（接线）
	partner.pos = bed_pos + Vector2(-200, 0)
	hud.partner_repair_requested.emit(bed_id)
	check(partner.get_macro() == "M_REPAIR" and bool(main.get_repair_job_state().get("active", false)), "hud.partner_repair_requested(id) → main.order_partner_repair（行内代修按钮接线）")

	ev = {"passes": passes, "fails": fails}
	_write_ev()
	print("== S1 close · S1-D gaps: PASS %d / FAIL %d ==" % [passes, fails.size()])
	quit(0 if fails.is_empty() else 1)