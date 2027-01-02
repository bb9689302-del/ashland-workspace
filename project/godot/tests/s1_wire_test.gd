extends SceneTree
## S1-D 接线集成 smoke（main.gd / input_map / wheel / hud / partner / world_life / crafting / mood 资产）：
## 真场景 main.tscn → main.s1_base / raid / watch / bus_v1 / mood_fx；建造模式连摆；HUD 引导条/夜袭横幅/血条/受损清单；
## 轮盘 5 扇区「守夜」指派；夜袭全流程走 main._s1d_tick；world_life 刷怪暂停；遮挡 alpha 渲染挂钩；mood_sad 素材存在。
## 运行：Godot --headless --path project/godot --script res://tests/s1_wire_test.gd -- --evidence=<dir>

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
var craft: CraftingModel = null
var base = null
var raid = null
var watch = null
var bus = null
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
	var f := FileAccess.open(ev_dir.path_join("s1_wire_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _run() -> void:
	print("== S1-D wire test ==")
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
	craft = main.crafting as CraftingModel
	base = main.s1_base
	raid = main.raid
	watch = main.watch
	bus = main.bus_v1
	mood = main.mood_fx
	check(base != null and raid != null and watch != null and bus != null and mood != null, "main.gd 装配：s1_base / raid / watch / bus_v1 / mood_fx 五个系统均已创建")
	check(main.s1d_enabled == false and base.enabled == false and raid.enabled == false and craft.s1_enabled == false, "--script 回归默认关（s1d_enabled=false → base/raid/watch/crafting S1 均关；真实运行默认开）")
	check(il.s1_base == base and il.watch == watch and il.raid == raid and hud.s1_base == base and hud.raid == raid and hud.crafting == craft, "接线：input_map / hud 已注入 base·watch·raid·crafting（world_life.raid 已注入=%s）" % str(main.world_life.raid == raid))
	check(main.world_life.raid == raid, "world_life.raid = raid（常规刷怪暂停钩子）")
	check(main.event_v0 != null and main.event_v0._day_len() > 0.0, "时钟：EventV0 day_len=%.1f daylight=%.1f" % [main.event_v0._day_len(), main.event_v0._daylight_s()])

	# ---------- 轮盘 5 扇区 + 守夜指派 ----------
	print("-- wheel 5 + watch")
	var wheel: CommandWheel = main.wheel as CommandWheel
	check(wheel.option_count() == 5 and String((wheel.OPTIONS[3] as Dictionary)["id"]) == "watch", "轮盘 5 扇区：follow/hold/return/watch/stop（第 4 扇区=守夜）")
	il._toggle_wheel()
	check(il.wheel_open and wheel.is_open, "Q 打开轮盘（键位未改）")
	var wopt: Dictionary = wheel.pick_at(Vector2(564, 473))
	check(String(wopt.get("id", "")) == "watch", "左下手势点 (564,473) → 守夜扇区（id=%s）" % String(wopt.get("id", "")))
	var ret_opt: Dictionary = wheel.pick_at(Vector2(716, 473))
	check(String(ret_opt.get("id", "")) == "return", "右下 (716,473)（54° 扇心）→ 回营（id=%s）" % String(ret_opt.get("id", "<空>")))
	var down_opt: Dictionary = wheel.pick_at(Vector2(640, 498))
	check(String(down_opt.get("id", "")) == "return", "正下 (640,498)（90° 边界，取先到扇区）→ 回营（id=%s）" % String(down_opt.get("id", "<空>")))
	# 全开 S1-D（等价真实运行；--script 须显式开）
	main.s1d_enabled = true
	base.enabled = true
	raid.enabled = true
	watch.enabled = true
	craft.s1_enabled = true
	craft.reload()
	main.event_v0.auto_time = false
	main.event_v0.time_s = 10.0
	# 未指向 → 默认警戒位 = 营火光圈外沿 4 m 朝来袭方向（此时无预警 → 玩家朝向）
	il.last_point_ground = Vector2.INF
	il._choose_watch(Engine.get_process_frames())
	var camp: Vector2 = world.home_point
	check(watch.watching and absf(watch.post.distance_to(camp) - tbl.s1b_num("watch", "post_outside_m", 4.0) * EntityAPI.PX_PER_M) < 1.0, "守夜·未指向 → 警戒位=营地外沿 4 m（%.1f px）" % watch.post.distance_to(camp))
	check(partner.get_macro() == "M_HOLD" and il.get_last_command().get("target", "") == "watch", "选守夜 → 搭子 M_HOLD 走向警戒位，last_command target=watch（%s）" % String(il.get_last_command().get("text", "")))
	# 指向点 → post = 指向点
	il.last_point_ground = camp + Vector2(64, 0)
	il._choose_watch(Engine.get_process_frames())
	check(watch.watching and watch.post.distance_to(api_clamp(camp + Vector2(64, 0))) < 0.5, "守夜·指向点 → 警戒位=玩家当前指向点（%.0f,%.0f）" % [watch.post.x, watch.post.y])
	il._choose_wheel({"id": "follow", "label": "跟随", "macro": "M_FOLLOW"}, Engine.get_process_frames())
	check(not watch.watching and partner.get_macro() == "M_FOLLOW", "轮盘改选「跟随」→ 自动解除守夜并回 M_FOLLOW")

	# ---------- 建造模式：连摆 6 件（G1-1 接线侧） ----------
	print("-- build mode 6")
	il._toggle_build_mode()
	check(il.build_mode and il.build_kind == "workbench", "V 开关 建造模式 → 默认选 工作台")
	var wish: Array = ["workbench", "campfire", "chest", "bed", "wall_wood", "wall_wood", "wall_wood", "wall_wood"]
	var placed_ids: Array = []
	var place_fail: Array = []
	for i in wish.size():
		var kind: String = String(wish[i])
		var k0: int = il.BUILD_KINDS.find(kind)
		il._select_build_kind(k0)
		# 玩家式连摆：在营地 12 m 内按格步找空位，第一处 ok 即落（不写死坐标）
		var done: bool = false
		for gx in range(-5, 6):
			for gy in range(-3, 4):
				if done or (gx == 0 and gy == 0):
					continue
				il.cursor_pos = camp + Vector2(float(gx) * 48.0, float(gy) * 48.0)
				il._try_place_building(Engine.get_process_frames())
				var lc: Dictionary = il.get_last_command()
				if bool(lc.get("ok", false)) and String(lc.get("target", "")).begins_with("bldg_"):
					placed_ids.append(String(lc.get("target", "")))
					done = true
		if not done:
			place_fail.append(kind)
	check(base.buildings.size() == 8 and int(base.count_kind("wall_wood", true)) == 4 and place_fail.is_empty(), "建造模式连摆 8 件（工作台/营火/储物箱/行军床/菌木围挡×4）全部成功：%s（未落位=%s）" % [str(placed_ids), str(place_fail)])
	var cells_ok := true
	var seen: Dictionary = {}
	for bid in placed_ids:
		var rec: Dictionary = base.buildings.get(bid, {})
		if not bool(rec.get("ok", true)) and rec.is_empty():
			cells_ok = false
			continue
		var key := str(rec.get("cell", Vector2i(-1, -1)))
		if seen.has(key):
			cells_ok = false
		seen[key] = true
	var id_set: Dictionary = {}
	for bid0 in placed_ids:
		id_set[str(bid0)] = true
	check(cells_ok and id_set.size() == 8, "8 件不错位：id 互异、锚格互不重叠（%s）" % str(seen.keys()))
	# 红校验：同点重摆 → 拒 overlap/too_far 且不扣世界状态
	il.cursor_pos = base.buildings[placed_ids[4]]["pos"]
	il._try_place_building(Engine.get_process_frames())
	check(not bool(il.get_last_command().get("ok", true)) and String(il.get_last_command().get("color", "")) == "red" and base.buildings.size() == 8, "红绿校验：重叠点重摆 → ok=false color=red（reason=%s）不新增" % String(il.get_last_command().get("reason", "")))
	# 超距（>12m）红：营地远点
	il._select_build_kind(il.BUILD_KINDS.find("wall_wood"))
	il.cursor_pos = camp + Vector2(600.0, 0.0)
	il._try_place_building(Engine.get_process_frames())
	check(not bool(il.get_last_command().get("ok", true)) and String(il.get_last_command().get("color", "")) == "red" and base.buildings.size() == 8, "红绿校验：超 12m 点 → ok=false color=red（reason=%s）不新增" % String(il.get_last_command().get("reason", "")))
	# RC2：connector 禁建红区（MAP2 档）→ 红格 + 提示「栈桥/渡口上不能建」；切回 fixture 回归档
	GameTables.set_map_profile("map2_v1")
	var nbr_w: Array = tbl.map2_no_build_rects()
	il.cursor_pos = (nbr_w[0] as Rect2).get_center()
	il._try_place_building(Engine.get_process_frames())
	var lc_nb: Dictionary = il.get_last_command()
	check(nbr_w.size() == 3 and not bool(lc_nb.get("ok", true)) and String(lc_nb.get("color", "")) == "red" and String(lc_nb.get("reason", "")) == "no_build" and String(lc_nb.get("text", "")) == "栈桥/渡口上不能建" and base.buildings.size() == 8, "RC2 红格：渡口 rect 内放置 → ok=false color=red reason=no_build text「栈桥/渡口上不能建」不新增（实得 reason=%s / text=%s）" % [String(lc_nb.get("reason", "")), String(lc_nb.get("text", ""))])
	ev["no_build_wire"] = {"rect": str(nbr_w[0] if nbr_w.size() > 0 else Rect2()), "reason": String(lc_nb.get("reason", "")), "text": String(lc_nb.get("text", "")), "color": String(lc_nb.get("color", ""))}
	GameTables.set_map_profile("fixture_wp9")
	il._on_cancel()
	check(not il.build_mode, "右键退出建造模式")
	# HUD 引导条（await 一帧让 HUD._process 刷新）
	await _frames(2)
	var gt: String = hud.get_guide_text()
	check(gt.begins_with("建家引导 5/7") and gt.find("工作台✓") >= 0 and gt.find("菌木围挡✓") >= 0 and gt.find("拒马○") >= 0, "HUD 建家引导一行条（前 7 件=成型，现 5/7）：「%s」" % gt)
	check(hud.get_guide_text().find("净化装置") < 0, "建家引导一行条不含长线件净化装置（不计成型）")
	ev["guide"] = gt
	# 合成前置：已有工作台+营火 → 站置位
	check(craft.stations.get("workbench", false) == true and craft.stations.get("campfire", false) == true, "crafting 前置站同步：已有工作台+营火（可造 需工作台/需营火 配方）")

	# ---------- 遮挡渲染挂钩 ----------
	partner.pos = base.buildings[placed_ids[5]]["pos"]
	main._s1d_tick(0.05)
	var os1: Dictionary = partner.get_occlusion_state()
	check(bool(os1.get("occluded", false)) and absf(float(os1.get("actor_alpha", 1.0)) - tbl.s1_occlusion_cfg().get("alpha", 0.35)) < 0.001 and bool(os1.get("keep_foot_ring", false)), "遮挡渲染：搭子被菌木围挡遮 → actor alpha=%.2f、保留脚下描边环" % float(os1.get("actor_alpha", 1.0)))
	partner.pos = world.spawn_partner
	main._s1d_tick(0.05)
	check(absf(float(partner.get_occlusion_state().get("actor_alpha", 0.0)) - 1.0) < 0.001, "未遮挡 → alpha 回 1.0")
	ev["occlusion"] = os1

	# ---------- 夜袭全流程（main._s1d_tick 驱动；第 3 夜 3 只） ----------
	print("-- raid via main tick")
	var dl: float = main.event_v0._day_len()
	var day3_night: float = 2.0 * dl + main.event_v0._daylight_s() + 5.0
	main.event_v0.time_s = day3_night
	main.event_v0.day_index = 3
	main._s1d_tick(0.1)
	check(raid.state == "warn" and raid.warn_active(), "第 3 夜入夜 → 预警态 warn（90s）")
	var wi: Dictionary = raid.warn_info()
	check(String(main.partner.get_bubble_text()) == String(wi.get("partner_line", "")) and String(wi.get("partner_line", "")).find("夜袭") >= 0, "预警：搭子播报「%s」" % String(main.partner.get_bubble_text()))
	check(bus.count_op("accept") >= 1 and bus.log_arr.size() >= 1 and String((bus.log_arr[bus.log_arr.size() - 1] as Dictionary).get("evt", "")) == "raid_incoming", "预警 → 事件总线 raid_incoming 接单（priority 2，每夜 1 次）")
	await _frames(2)
	check(hud.get_raid_banner().find("夜袭预警") >= 0 and hud.get_raid_banner().find("只") >= 0, "HUD 夜袭横幅（预警）：「%s」" % hud.get_raid_banner())
	check(main.world_life.run_spawn_tick().get("reason", "") == "raid_active" and raid.normal_spawn_paused(), "夜袭预警期间常规刷怪暂停（world_life.run_spawn_tick → raid_active）")
	main._s1d_tick(tbl.raid_warn_s() + 0.5)
	check(raid.state == "active" and raid.remaining() == 3 and raid.units.size() == 3, "90s 后开袭：3 只（第 3 夜表值 3→3）")
	await _frames(2)
	check(hud.get_raid_banner() == "夜袭中 剩余 3 只", "HUD 夜袭横幅（交战）：「%s」" % hud.get_raid_banner())
	check((hud.get_raid_bars() as Array).size() == 3, "HUD 交战血条：3 条（%s）" % str(hud.get_raid_bars()))
	# 玩家点击夜袭单位：input_map._execute_on → raid.attack_unit（30 点/刀 → 腐犬 2 刀）
	var uid0: String = String(raid.units.keys()[0])
	var uent: Entity = main.get_node("EntityAPI").get_entity(uid0)
	check(uent != null and uent.entity_kind == "raid_threat", "夜袭单位实体 kind=raid_threat（不被 ThreatAI 接管）")
	var hp0: float = float(raid.units[uid0]["hp"])
	il._execute_on(uent, false, Engine.get_process_frames(), "hover")
	check(float(raid.units[uid0]["hp"]) == hp0 - 30.0, "玩家左键点夜袭单位 → -30 hp（%.0f→%.0f）" % [hp0, float(raid.units[uid0]["hp"])])
	il._execute_on(uent, false, Engine.get_process_frames(), "hover")
	check(not raid.units.has(uid0) and raid.kills == 1 and raid.remaining() == 2, "第 2 刀击杀（腐犬 60hp 两刀），剩余 2 只 kills=1")
	# 清场：余下 2 只击杀 → raid_end cleared
	for uid in raid.units.keys().duplicate():
		raid.attack_unit(String(uid), 999.0, "player")
	main._s1d_tick(0.1)
	check(raid.state != "active" and raid.remaining() == 0 and raid.raid_log[raid.raid_log.size() - 1].get("op", "") == "raid_end", "全灭 → 收尾 raid_end（op=%s）" % String(raid.raid_log[raid.raid_log.size() - 1].get("op", "")))
	await _frames(2)
	check(hud.get_raid_banner() == "" and (hud.get_raid_bars() as Array).is_empty(), "清场后 HUD 横幅/血条清空")
	check(not raid.normal_spawn_paused(), "清场后常规刷怪恢复（normal_spawn_paused=false）")
	ev["raid"] = {"kills": raid.kills, "raid_log_ops": raid.raid_log.map(func(e): return String((e as Dictionary).get("op", ""))), "warn_log_ops": raid.warn_log.map(func(e): return String((e as Dictionary).get("op", ""))), "bus_accepts": bus.count_op("accept")}

	# ---------- 半血事件 → 总线 base_damaged + 搭子播报；黎明受损清单 ----------
	print("-- damaged / repair panel")
	# 等 raid_incoming 的 3s 播报窗口过去（真实时钟），让 base_damaged 不被高优先级在手事件压掉
	await create_timer(3.3).timeout
	var wrec: Dictionary = base.buildings[placed_ids[4]]
	base.damage(String(wrec["id"]), float(wrec["hp_max"]) * 0.6)
	main._s1d_tick(0.05)
	var last_bus: Dictionary = bus.log_arr[bus.log_arr.size() - 1] if bus.log_arr.size() > 0 else {}
	check(String(last_bus.get("evt", "")) == "base_damaged" and String(last_bus.get("op", "")) == "accept", "hp<50%% → 事件总线 base_damaged（p3）接单（op=%s reason=%s）" % [String(last_bus.get("op", "")), String(last_bus.get("reason", ""))])
	check(main.partner.get_bubble_text() != "", "搭子播报 base_damaged：「%s」" % main.partner.get_bubble_text())
	check(String(mood.get_state().get("mood", "")) == "sad" and String(mood.get_state().get("art", "")) == "mood_sad", "base_damaged 接单 → MoodFx 切 sad / mood_sad（%s/%s）" % [String(mood.get_state().get("mood", "")), String(mood.get_state().get("art", ""))])
	# 入夜→黎明：HUD 自动弹受损清单
	main.event_v0.time_s = 2.0 * dl + main.event_v0._daylight_s() - 5.0
	main._s1d_tick(0.05)
	await _frames(2)
	main.event_v0.time_s = 3.0 * dl + 10.0
	main._s1d_tick(0.05)
	main.event_v0.day_index = 4
	await _frames(3)
	var rp: Dictionary = hud.get_repair_panel()
	check(bool(rp.get("visible", false)) and (rp.get("items", []) as Array).size() == 1 and String((rp.get("items", [])[0] as Dictionary).get("id", "")) == String(wrec["id"]), "黎明自动弹受损清单：1 件 %s（%s）" % [String(wrec["id"]), str((rp.get("items", [])[0] as Dictionary).get("missing", {}))])
	# 材料一键加入追踪（接 S1-03）
	craft.tracked.clear()
	var tr: Dictionary = hud.repair_track(String(wrec["id"]))
	check(bool(tr.get("ok", false)) and craft.tracked_ids().has("wall_wood"), "受损清单 [一键加入追踪] → crafting 追踪 wall_wood（%s）" % str(craft.tracked_ids()))
	# 单件 8s 引导修补（给料）
	world.bag_model.add("wood", 2, "test", "test")
	world.bag_model.add("grass", 2, "test", "test")
	var sr: Dictionary = base.start_repair(String(wrec["id"]), "player")
	check(bool(sr.get("ok", false)) and absf(float(sr.get("seconds", 0.0)) - 8.0) < 0.001, "受损清单点击 → 8s 引导修补 start_repair ok")
	main._s1d_tick(8.5)
	check(is_equal_approx(float(base.buildings[String(wrec["id"])]["hp"]), float(base.buildings[String(wrec["id"])]["hp_max"])), "8.5s 后修补完成 hp 回满 %d/%d" % [int(base.buildings[String(wrec["id"])]["hp"]), int(base.buildings[String(wrec["id"])]["hp_max"])])
	hud.close_repair_panel()
	ev["repair_panel"] = rp

	# ---------- mood_sad 素材 + mood 映射 ----------
	print("-- mood asset")
	check(FileAccess.file_exists("res://assets/jintu/companion/mood_sad.png"), "mood_sad 素材已拷入 res://assets/jintu/companion/mood_sad.png")
	var all6 := true
	var arts: Array = []
	for m in ["calm", "alert", "happy", "sad", "tired", "hurt"]:
		var a: String = tbl.mood_art(m)
		arts.append(a)
		if not FileAccess.file_exists("res://assets/jintu/companion/%s.png" % a):
			all6 = false
	check(all6 and arts == ["mood_neutral", "mood_scared", "mood_happy", "mood_sad", "mood_sleepy", "mood_angry"], "s1_mood.json v2 6 枚举 ↔ 6 图 1:1 且 6 张素材文件均在位：%s" % str(arts))
	if mood.has_method("reset"):
		mood.reset()
	var tnow: int = Time.get_ticks_msec() + 10
	var r1: Dictionary = mood.request_mood("calm", tnow)
	var r2: Dictionary = mood.request_mood("alert", tnow + 1000)
	check(bool(r1.get("accepted", false)) and bool(r2.get("accepted", false)) and String(r2.get("reason", "")) == "preempt" and String(mood.get_state().get("mood", "")) == "alert", "MoodFx 接线：calm → 1s 内 alert（危机抢占 reason=%s）当前 mood=%s art=%s" % [String(r2.get("reason", "")), String(mood.get_state().get("mood", "")), String(mood.get_state().get("art", ""))])
	ev["mood"] = mood.get_state()
	ev["arts"] = arts

	print("== S1-D WIRE: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	_write_ev()
	quit(0 if fails.is_empty() else 1)

func api_clamp(p: Vector2) -> Vector2:
	return main.get_node("EntityAPI").clamp_to_walkable(p)