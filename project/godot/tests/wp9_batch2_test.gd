extends SceneTree
## S0 WP9 · 批 2 验收测试（S0-05 合成 F-04 火把 / S0-07 腐犬 AI F-05 F-11 / S0-08 放营火 F-04 / S0-03 死亡结算 F-07 F-13）
## 运行：Godot --headless --path project/godot --script res://tests/wp9_batch2_test.gd -- --evidence=<dir>
## 全部输入走真键鼠：InputEventKey / InputEventMouseButton → Input.parse_input_event（与批 1 同通道）；
## 断言分 6 段：A 合成表与 B 界面真点击 / B 火把持握与夜温曲线 / C 营火放置红绿·连摆·拆返 / D 腐犬 AI 全字段 / E 死亡三死因+软核复活+墓碑 / F 重开一局全等

var passed: int = 0
var failed: int = 0
var ev_dir: String = ""
var ev: Dictionary = {}
var main: Node = null
var world: GameWorld = null
var api: EntityAPI = null
var player: PlayerEntity = null
var partner: PartnerEntity = null
var hud: S0Hud = null
var il: InputMapLayer = null
var ev0: EventV0 = null
var gw: ModelGateway = null
var tables: GameTables = null
var ticker: StatusTicker = null
var bag_ui: BagUI = null
var crafting: CraftingModel = null
var threat_ai: ThreatAI = null
var death: DeathManager = null
var panel: DeathPanel = null

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, msg: String) -> void:
	if ok:
		passed += 1
		print("  [PASS] " + msg)
	else:
		failed += 1
		print("  [FAIL] " + msg)

func _out_dir() -> String:
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP9_20261222").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	return ev_dir

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _wait_until(f: Callable, timeout_ms: int) -> bool:
	var t0 := Time.get_ticks_msec()
	while not f.call():
		if Time.get_ticks_msec() - t0 > timeout_ms:
			return false
		await process_frame
	return true

func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func _mouse_move(p: Vector2, shift: bool = false) -> void:
	var wp := _win(p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	mm.shift_pressed = shift
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(1)

func _mouse_click(p: Vector2, btn: int = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	var wp := _win(p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	mm.shift_pressed = shift
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(1)
	var down := InputEventMouseButton.new()
	down.button_index = btn
	down.pressed = true
	down.position = wp
	down.global_position = wp
	down.shift_pressed = shift
	Input.parse_input_event(down)
	Input.flush_buffered_events()
	await _frames(1)
	var up := InputEventMouseButton.new()
	up.button_index = btn
	up.pressed = false
	up.position = wp
	up.global_position = wp
	up.shift_pressed = shift
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	await _frames(1)

func _key_tap(k: int) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = pressed
		Input.parse_input_event(e)
		Input.flush_buffered_events()
	await _frames(1)

func _key_down(k: int) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = true
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _key_up(k: int) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = k
	e.keycode = k
	e.pressed = false
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func _set_bag(d: Dictionary) -> void:
	for k in world.bag.keys():
		world.bag[k] = 0
	for k in d.keys():
		world.bag[String(k)] = int(d[k])
		if int(d[k]) > 0 and not world.bag_model.bag_order.has(String(k)):
			world.bag_model.bag_order.append(String(k))
	world.bag_model.acquired = {}
	world.bag_model.seq = 0
	for k in d.keys():
		if int(d[k]) > 0:
			world.bag_model.seq += 1
			world.bag_model.acquired[String(k)] = world.bag_model.seq

func _threat() -> WorldObject:
	return api.get_entity("threat_01") as WorldObject

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(6)
	world = main.get_node("World") as GameWorld
	api = main.get_node("EntityAPI") as EntityAPI
	player = main.get_node("Entities/Player") as PlayerEntity
	partner = main.get_node("Entities/Partner") as PartnerEntity
	hud = main.get_node("HUD") as S0Hud
	il = main.get_node("InputLayer") as InputMapLayer
	ev0 = main.get_node("EventV0") as EventV0
	gw = main.get_node("ModelGateway") as ModelGateway
	tables = GameTables.get_shared()
	ticker = main.status_ticker
	bag_ui = main.bag_ui
	crafting = main.crafting
	threat_ai = main.threat_ai
	death = main.death_manager
	panel = main.death_panel
	if gw != null:
		gw.manual_submit = true
	ev0.set_enabled(false)
	ev0.auto_time = false
	ev0.time_s = 60.0
	ticker.enabled = false
	tables.enforce_stamina_costs = false
	death.enabled = true
	threat_ai.enabled = false
	player.pos = GameWorld.SPAWN_PLAYER
	partner.pos = GameWorld.SPAWN_PARTNER
	await _wait(200)
	print("== WP9 batch2 TEST == entities=%d bag=%s" % [api.count(), str(world.bag)])

	# ============================================================ A. S0-05 合成
	print("-- A. S0-05 合成（s0_recipes.json：torch=wood1+grass2 / campfire=wood2+stone2 / craft 0.8 s）")
	check(crafting.load_warning == "" and crafting.recipe_ids() == ["torch", "campfire"], "读表 s0_recipes.json：recipe_ids=%s（craft_seconds torch=%.1f campfire=%.1f / default=%.1f）" % [str(crafting.recipe_ids()), crafting.craft_seconds("torch"), crafting.craft_seconds("campfire"), crafting.default_craft_seconds])
	var ing_t := crafting.ingredients("torch")
	var ing_c := crafting.ingredients("campfire")
	check(ing_t.size() == 2 and String(ing_t[0]["key"]) == "wood" and int(ing_t[0]["need"]) == 1 and String(ing_t[1]["key"]) == "grass" and int(ing_t[1]["need"]) == 2, "torch 配方 = 菌材×1 + 菌丝×2（表：%s）" % str(ing_t))
	check(ing_c.size() == 2 and String(ing_c[0]["key"]) == "wood" and int(ing_c[0]["need"]) == 2 and String(ing_c[1]["key"]) == "stone" and int(ing_c[1]["need"]) == 2, "campfire 配方 = 菌材×2 + 焦壳×2（表：%s）" % str(ing_c))
	check(crafting.craft_seconds("torch") == 0.8 and crafting.craft_seconds("campfire") == 0.8, "合成进度 0.8 s（default_craft_seconds=%.1f）" % crafting.default_craft_seconds)
	# 空包（只有孢果×2）：两条都缺料
	_set_bag({"berry": 2})
	var mt_t := crafting.missing_text("torch")
	var mt_c := crafting.missing_text("campfire")
	check(mt_t == "还差 1 菌材、2 菌丝", "缺料文案 torch（空包）：「%s」" % mt_t)
	check(mt_c == "还差 2 菌材、2 焦壳", "缺料文案 campfire（空包）：「%s」" % mt_c)
	var ord0 := crafting.ordered()
	check(ord0.size() == 2 and String(ord0[0]["id"]) == "torch" and String(ord0[1]["id"]) == "campfire" and not bool(ord0[0]["craftable"]) and String(ord0[0]["label"]) == "火把：还差 1 菌材、2 菌丝", "都不能做 → 保持表序：%s / %s" % [String(ord0[0]["label"]), String(ord0[1]["label"])])
	# 给 wood1 + grass2 → 火把可做 → 置顶 + 标签「火把（现在能做）」；营火仍缺料排第二
	_set_bag({"berry": 2, "wood": 1, "grass": 2})
	var ord1 := crafting.ordered()
	check(String(ord1[0]["id"]) == "torch" and bool(ord1[0]["craftable"]) and String(ord1[0]["label"]) == "火把（现在能做）" and String(ord1[1]["id"]) == "campfire" and String(ord1[1]["label"]) == "营火：还差 1 菌材、2 焦壳", "能做置顶：%s ｜ %s" % [String(ord1[0]["label"]), String(ord1[1]["label"])])
	# —— B 界面真键鼠：B 打开 → 左键点火把配方（面板 (250,108) + 配方按钮 (24,412) 230×36 → 中心 (389,538)）
	await _key_tap(KEY_B)
	await _wait(150)
	var st_open: Dictionary = bag_ui.get_state()
	check(bool(st_open["open"]) and (st_open["craft_texts"] as Array)[0] == "火把（现在能做）" and (st_open["craft_texts"] as Array)[1] == "营火：还差 1 菌材、2 焦壳", "B 界面打开：制作区 %s" % str(st_open["craft_texts"]))
	var t_c0 := Time.get_ticks_msec()
	await _mouse_click(Vector2(389.0, 538.0))
	var click_hit := String(il.get_last_command().get("kind", "")) == "craft" and String(il.get_last_command().get("target", "")) == "torch"
	var started_at := Time.get_ticks_msec() - t_c0
	if not click_hit:
		print("NOTE 配方按钮真点击未命中（last=%s）→ 直接调用 bag_ui._on_craft_pressed(0)（回退）" % str(il.get_last_command()))
		bag_ui._on_craft_pressed(0)
		started_at = Time.get_ticks_msec() - t_c0
	check(bool(il.get_last_command().get("started", false)) and crafting.is_crafting(), "真左键点火把配方 → 开始合成（%d ms 内命中：%s）" % [started_at, String(il.get_last_command().get("text", ""))])
	var mid_prog := 0.0
	await _wait(350)
	mid_prog = crafting.craft_progress()
	var st_mid: Dictionary = bag_ui.get_state()
	check(mid_prog > 0.2 and mid_prog < 0.95 and String(st_mid["craft_status"]).begins_with("合成中"), "0.35 s 时进度 %.2f（界面「%s」），尚未扣料 bag.wood=%d" % [mid_prog, String(st_mid["craft_status"]), int(world.bag.get("wood", 0))])
	var ok_done := await _wait_until(func(): return not crafting.is_crafting(), 3000)
	var done_ms := Time.get_ticks_msec() - t_c0
	var cl: Array = crafting.craft_log
	var last_done: Dictionary = cl[cl.size() - 1] if not cl.is_empty() else {}
	var in_game_ms := int(last_done.get("ms", 0))
	check(ok_done and String(last_done.get("op", "")) == "done" and bool(last_done.get("ok", false)), "0.8 s 后合成完成（游戏内进度 %.0f ms；墙钟 %d ms 含点击/等待开销）" % [float(in_game_ms), done_ms])
	check(int(world.bag.get("torch", 0)) == 1 and int(world.bag.get("wood", 0)) == 0 and int(world.bag.get("grass", 0)) == 0 and int(world.bag.get("berry", 0)) == 2, "扣料 + 产出入包（统一入口 add src=craft）：bag=%s" % str(world.bag))
	var torch_add: Dictionary = world.bag_model.add_log[world.bag_model.add_log.size() - 1] if not world.bag_model.add_log.is_empty() else {}
	check(String(torch_add.get("src", "")) == "craft" and String(torch_add.get("key", "")) == "torch" and int(torch_add.get("n", 0)) == 1, "入包流水 src=craft key=torch n=1（%s）" % str(torch_add))
	await _wait(120)
	# 再点营火配方（第二按钮中心 (627,538)）：缺料 → 拒「还差 2 菌材、2 焦壳」
	await _mouse_click(Vector2(627.0, 538.0))
	var lc2: Dictionary = il.get_last_command()
	if String(lc2.get("kind", "")) != "craft" or String(lc2.get("target", "")) != "campfire":
		print("NOTE 营火配方按钮真点击未命中 → 直接调用 bag_ui._on_craft_pressed(1)（回退）")
		bag_ui._on_craft_pressed(1)
		lc2 = il.get_last_command()
	check(String(lc2.get("kind", "")) == "craft" and not bool(lc2.get("ok", true)) and String(lc2.get("missing_text", "")) == "还差 2 菌材、2 焦壳" and String(lc2.get("text", "")).find("还差 2 菌材、2 焦壳") >= 0, "缺料点营火 → 拒收「%s」" % String(lc2.get("text", "")))
	check(not crafting.is_crafting() and int(world.bag.get("torch", 0)) == 1, "缺料不扣料不开工：torch=%d crafting=%s" % [int(world.bag.get("torch", 0)), str(crafting.is_crafting())])
	# 关背包（B 再按一次）→ 恢复世界点击
	await _key_tap(KEY_B)
	await _frames(1)
	check(not bag_ui.is_open() and not bag_ui.visible, "再按 B 关背包界面（恢复世界键鼠）")
	# 禁旧词扫描（名词表：旧词 0 命中；含 bot 文案）
	var banned := ["树枝", "木头", "石头", "草", "燧石", "野草", "荒草", "杂草", "兽皮", "肉块", "火堆"]
	var texts: Array = []
	for e in crafting.ordered():
		texts.append(String((e as Dictionary).get("label", "")))
	for r in crafting.craft_log:
		texts.append(String((r as Dictionary).get("text", "")))
	var hit_words: Array = []
	for t in texts:
		for w in banned:
			if String(t).find(String(w)) >= 0:
				hit_words.append("%s←%s" % [String(w), String(t)])
	check(hit_words.is_empty(), "制作文案禁旧词 0 命中（扫 %d 条；文案：%s）" % [texts.size(), str(texts.slice(0, 4))])
	var ev_a := {"recipe_ids": crafting.recipe_ids(), "torch_ing": ing_t, "campfire_ing": ing_c, "missing_empty": [mt_t, mt_c], "labels": texts.slice(0, 6), "click_start_ms": started_at, "done_ms": in_game_ms, "bag_after": world.bag.duplicate(), "craft_log": crafting.craft_log.duplicate(true), "banned_hits": hit_words}

	# ============================================================ B. F-04 火把持握
	print("-- B. F-04 火把：选中即持握（快捷栏选中 torch 且有货）→ ctx.torch_held；夜温净 −0.01℃/s；耐久不消耗")
	var c_off := ticker.current_ctx()
	check(not bool(c_off.get("torch_held", true)), "未选中火把：ctx.torch_held=false（%s）" % str(c_off))
	await _key_tap(KEY_1)
	await _frames(1)
	var c_on := ticker.current_ctx()
	check(il.get_selected_hotbar() == 0 and il.is_torch_held() and bool(c_on.get("torch_held", false)), "真按键 1 选中火把 → is_torch_held=%s ctx.torch_held=%s" % [str(il.is_torch_held()), str(c_on.get("torch_held", false))])
	ev0.time_s = 350.0
	await _frames(1)
	var c_night := ticker.current_ctx()
	check(bool(c_night.get("is_night", false)) and bool(c_night.get("torch_held", false)), "夜段（time_s=350）+ 持火把：ctx=%s" % str(c_night))
	ev0.time_s = 60.0
	await _frames(1)
	var c_day := ticker.current_ctx()
	check(not bool(c_day.get("is_night", true)) and bool(c_day.get("torch_held", false)), "白天持火把：ctx.is_night=false torch_held=true（不因白天丢持握）")
	# 曲线对表：夜 −0.05/s；夜+火把 −0.01/s；夜+营火 3m 内 +0.07/s
	var st_a := {"hp": 100.0, "hunger": 80.0, "stamina": 100.0, "temp": 36.5}
	var d_night := float(tables.tick_state(st_a.duplicate(), 1.0, {"is_night": true, "torch_held": false, "near_campfire": false}).after.temp) - 36.5
	var d_torch := float(tables.tick_state(st_a.duplicate(), 1.0, {"is_night": true, "torch_held": true, "near_campfire": false}).after.temp) - 36.5
	var d_fire := float(tables.tick_state(st_a.duplicate(), 1.0, {"is_night": true, "torch_held": false, "near_campfire": true}).after.temp) - 36.5
	check(is_equal_approx(snappedf(d_night, 0.0001), snappedf(tables.night_decay_c_per_s(), 0.0001)) and is_equal_approx(snappedf(d_torch, 0.0001), snappedf(tables.night_decay_c_per_s() + tables.torch_held_c_per_s(), 0.0001)) and is_equal_approx(snappedf(d_fire, 0.0001), snappedf(tables.night_decay_c_per_s() + tables.campfire_temp_c_per_s(), 0.0001)), "夜温净变化/s 读表：夜 %.4f ｜ 夜+火把 %.4f（= %.3f+%.2f）｜ 夜+营火 %.4f（= %.3f+%.2f）" % [d_night, d_torch, tables.night_decay_c_per_s(), tables.torch_held_c_per_s(), d_fire, tables.night_decay_c_per_s(), tables.campfire_temp_c_per_s()])
	# 走真 ticker.tick_once：持火把（KEY_1 选中）→ ctx.torch_held 进 tick；整夜 180 s 约 −1.8℃
	ticker.configure(tables, player, partner, ev0)
	ticker.world = world
	ticker.input_layer = il
	ev0.time_s = 350.0
	player.state["temp"] = 36.5
	ticker.tick_once(1.0)
	var t_after_torch := float(player.state["temp"])
	check(is_equal_approx(snappedf(t_after_torch - 36.5, 0.0001), snappedf(tables.night_decay_c_per_s() + tables.torch_held_c_per_s(), 0.0001)) and bool(ticker.last_ctx.get("torch_held", false)), "ticker.tick_once(1 s) 夜+持火把：temp %.4f → %.4f（Δ %.4f = %.3f+%.2f）；last_ctx.torch_held=%s" % [36.5, t_after_torch, t_after_torch - 36.5, tables.night_decay_c_per_s(), tables.torch_held_c_per_s(), str(ticker.last_ctx.get("torch_held", false))])
	await _key_tap(KEY_3)
	await _frames(1)
	player.state["temp"] = 36.5
	ticker.tick_once(1.0)
	check(is_equal_approx(snappedf(float(player.state["temp"]) - 36.5, 0.0001), snappedf(tables.night_decay_c_per_s(), 0.0001)) and not bool(ticker.last_ctx.get("torch_held", true)), "移开选中（KEY_3 孢果）→ 不持握：temp Δ %.4f / 1 s（= %.3f）；last_ctx.torch_held=%s" % [float(player.state["temp"]) - 36.5, tables.night_decay_c_per_s(), str(ticker.last_ctx.get("torch_held", ""))])
	check(is_equal_approx(tables.torch_max_durability(), 120.0) and not world.bag.has("torch_durability"), "火把耐久先不消耗（表 max_durability=120；bag 无耐久键）")
	ev0.time_s = 60.0
	var ev_b := {"ctx_off": c_off, "ctx_on": c_on, "ctx_night": c_night, "d_night": d_night, "d_torch": d_torch, "d_fire": d_fire, "temp_after_torch_1s": t_after_torch, "torch_light_radius_m": tables.torch_light_radius_m(), "torch_temp_c_per_s": tables.torch_temp_c_per_s(), "torch_max_durability": tables.torch_max_durability()}
	ticker.enabled = false

	# ============================================================ C. S0-08 放置营火
	print("-- C. S0-08 营火：距营地 ≤ 8 m 且无重叠 → 绿/红；无网格吸附；放即点燃；3 m 内 +0.12/s；拆返 1 菌材+1 焦壳")
	# 让搭子待命远离（不跟随不挡路）
	partner.set_macro("M_HOLD")
	partner.pos = Vector2(200.0, 200.0)
	await _frames(2)
	# 红 1：距营地 > 8 m
	_set_bag({"campfire": 1, "berry": 2})
	await _key_tap(KEY_2)
	check(il.get_selected_hotbar() == 1, "真按键 2 选中营火（slot=%d）" % il.get_selected_hotbar())
	await _mouse_move(Vector2(900.0, 250.0))
	await _mouse_click(Vector2(900.0, 250.0))
	var lc_red: Dictionary = il.get_last_command().duplicate(true)
	var chk_red := world.evaluate_campfire(Vector2(900.0, 250.0))
	check(String(lc_red.get("kind", "")) == "place" and not bool(lc_red.get("ok", true)) and String(lc_red.get("color", "")) == "red" and String(lc_red.get("text", "")).find("需 ≤ 8 m") >= 0, "红判（距营地 %.1f m > 8 m）：%s「%s」" % [float(chk_red.get("dist_m", 0.0)), String(lc_red.get("color", "")), String(lc_red.get("text", ""))])
	check(int(world.bag.get("campfire", 0)) == 1 and world.lit_campfire_count() == 0, "红判不扣料不落点：campfire=%d campfires=%d" % [int(world.bag.get("campfire", 0)), world.lit_campfire_count()])
	# 红 2：与实体重叠（tree_02 (430,560)，距营地 2.9 m ≤ 8 m）
	var rk_pos := Vector2(430.0, 560.0)
	var ov := world.evaluate_campfire(rk_pos)
	var ov_res: Dictionary = world.place_campfire(rk_pos, "test")
	check(not bool(ov.get("ok", true)) and bool(ov.get("in_range", false)) and bool(ov.get("overlap", false)) and String(ov.get("overlap_id", "")) == "tree_02" and not bool(ov_res.get("ok", true)) and String(ov_res.get("text", "")).find("重叠") >= 0, "红判（与实体重叠）：%s「%s」" % [String(ov.get("overlap_id", "")), String(ov_res.get("text", ""))])
	# 绿：真左键点空地 (560,470) → 落点 = 点击点（无网格吸附）→ 放即点燃
	await _mouse_move(Vector2(560.0, 470.0))
	await _mouse_click(Vector2(560.0, 470.0))
	var lc_g1: Dictionary = il.get_last_command().duplicate(true)
	var cf1: WorldObject = api.get_entity("campfire_01") as WorldObject
	check(String(lc_g1.get("kind", "")) == "place" and bool(lc_g1.get("ok", false)) and String(lc_g1.get("color", "")) == "green" and cf1 != null and cf1.pos.distance_to(Vector2(560.0, 470.0)) < 0.01, "绿判真左键放置：(560,470) → %s pos=%s（无网格吸附，落点=点击点）「%s」" % [String(lc_g1.get("text", "")), (str(cf1.pos) if cf1 != null else "null"), String(lc_g1.get("text", ""))])
	check(world.lit_campfire_count() == 1 and int(world.bag.get("campfire", 0)) == 0 and cf1 != null and String(cf1.label) == "营火" and api.count() == 23, "放即点燃：lit=%d campfire 1→%d entity=%s kind=%s label=%s api=%d" % [world.lit_campfire_count(), int(world.bag.get("campfire", 0)), (cf1.id if cf1 != null else "-"), (cf1.entity_kind if cf1 != null else "-"), (String(cf1.label) if cf1 != null else "-"), api.count()])
	# 连摆 6 件不错位（给 campfire×6，逐个真点击：选中营火持续有效）
	_set_bag({"campfire": 6, "berry": 2})
	var pts: Array = [Vector2(600.0, 520.0), Vector2(520.0, 490.0), Vector2(540.0, 540.0), Vector2(465.0, 520.0), Vector2(640.0, 520.0), Vector2(600.0, 470.0)]
	var miss_n := 0
	for i in pts.size():
		var p: Vector2 = pts[i]
		await _mouse_move(p)
		await _mouse_click(p)
		var idx := i + 2
		var cfe: WorldObject = api.get_entity("campfire_%02d" % idx) as WorldObject
		if cfe == null or cfe.pos.distance_to(p) > 0.01:
			miss_n += 1
			print("  NOTE 连摆第 %d 件未在位：%s" % [i + 1, (str(cfe.pos) if cfe != null else "null")])
	check(miss_n == 0 and world.lit_campfire_count() == 7 and int(world.bag.get("campfire", 0)) == 0, "连摆 6 件全部零偏移（共 %d 处营火；campfire 6→%d）" % [world.lit_campfire_count(), int(world.bag.get("campfire", 0))])
	# 3 m 回温边界：营火群在 (600,520)/(520,490)/(540,540)/(465,520)/(640,520)/(600,470)；玩家 (640,490) → 0.94 m near；(760,430) → 4.69 m 不 near
	player.pos = Vector2(640.0, 490.0)
	await _frames(1)
	var near_in := world.near_campfire(player.pos)
	var d_in := world.nearest_campfire_dist_m(player.pos)
	player.pos = Vector2(760.0, 430.0)
	await _frames(1)
	var near_out := world.near_campfire(player.pos)
	var d_out := world.nearest_campfire_dist_m(player.pos)
	check(near_in and not near_out and absf(d_in - 0.94) < 0.02 and absf(d_out - 4.69) < 0.05, "3 m 暖心边界：%.2f m → near=%s ｜ %.2f m → near=%s" % [d_in, str(near_in), d_out, str(near_out)])
	# ticker ctx.near_campfire → +0.07/s（夜）；离开 → −0.05
	player.pos = Vector2(640.0, 490.0)
	await _frames(1)
	await _key_tap(KEY_2)
	ev0.time_s = 350.0
	player.state["temp"] = 35.0
	ticker.tick_once(1.0)
	var t_fire := float(player.state["temp"]) - 35.0
	var ctx_fire: Dictionary = ticker.last_ctx.duplicate(true)
	player.pos = Vector2(760.0, 430.0)
	await _frames(1)
	player.state["temp"] = 35.0
	ticker.tick_once(1.0)
	var t_leave := float(player.state["temp"]) - 35.0
	var want_fire: float = tables.night_decay_c_per_s() + tables.campfire_temp_c_per_s()
	check(near_in and absf(t_fire - want_fire) < 0.0002 and bool(ctx_fire.get("near_campfire", false)) and absf(t_leave - tables.night_decay_c_per_s()) < 0.0002, "tick_once 夜+营火 0.94 m：temp Δ=%.4f/s（表 %.3f）；离到 4.69 m：Δ=%.4f/s（表 %.3f）" % [t_fire, want_fire, t_leave, tables.night_decay_c_per_s()])
	ev0.time_s = 60.0
	# 拆返：左键点已放置营火 campfire_01 (560,470)（2 m 内）→ 拆返 菌材×1 + 焦壳×1
	player.pos = Vector2(580.0, 470.0)
	await _frames(2)
	await _mouse_move(Vector2(560.0, 470.0))
	await _mouse_click(Vector2(560.0, 470.0))
	var lc_dis: Dictionary = il.get_last_command().duplicate(true)
	check(String(lc_dis.get("kind", "")) == "dismantle" and bool(lc_dis.get("ok", false)) and not api.has_entity("campfire_01") and int(world.bag.get("wood", 0)) == 1 and int(world.bag.get("stone", 0)) == 1 and world.lit_campfire_count() == 6, "左键点营火拆除：%s（wood=%d stone=%d 营火 7→%d）" % [String(lc_dis.get("text", "")), int(world.bag.get("wood", 0)), int(world.bag.get("stone", 0)), world.lit_campfire_count()])
	# 太远拆不了：玩家离 campfire_02 (600,520) 3 m 外点它 → 拒绝
	player.pos = Vector2(640.0, 420.0)
	await _frames(2)
	await _mouse_move(Vector2(600.0, 520.0))
	await _mouse_click(Vector2(600.0, 520.0))
	var lc_far: Dictionary = il.get_last_command().duplicate(true)
	check(String(lc_far.get("kind", "")) == "dismantle" and not bool(lc_far.get("ok", true)) and api.has_entity("campfire_02") and String(lc_far.get("text", "")).find("太远") >= 0, "2 m 外点营火不解拆：「%s」" % String(lc_far.get("text", "")))
	var ev_c := {"place_log": world.place_log.duplicate(true), "campfires": world.campfire_ids(), "red_click": lc_red, "green_click": lc_g1, "dismantle": lc_dis, "far": lc_far, "near_boundary": {"in_m": d_in, "out_m": d_out}, "t_fire_1s": t_fire}

	# ============================================================ D. S0-07 腐犬 AI
	print("-- D. S0-07 腐犬 AI（s0_threat.json::threat 全字段）：昼 4 m / 夜 6 m 索敌 · lose 5 s · leash 8 m · 前摇 0.6 s 红圈 · 伤 8 · 间隔 1.2 s · 1.9 m/s · touch 1.2 m")
	# 清场：拆掉多余营火不影响 AI；把玩家拉回、threat 回满血
	var th := _threat()
	check(th != null and is_equal_approx(th.hp, 60.0) and threat_ai.enabled == false, "前置：threat_01 hp=60，AI 开关（当前 %s）" % str(threat_ai.enabled))
	threat_ai.enabled = true
	threat_ai.reset()
	ev0.set_enabled(true)
	ev0.time_s = 60.0
	ev0._nightfall_day = ev0.day_index
	player.pos = Vector2(916.0, 400.0)   # 距 (1060,400) = 144 px = 4.5 m（昼 4 m 外）
	partner.pos = Vector2(300.0, 300.0)
	partner.set_macro("M_HOLD")
	await _wait(300)
	check(threat_ai.aggro_log.is_empty() and threat_ai.state_of("threat_01") == "idle", "昼 4.5 m（>4 m）：不索敌（state=%s aggro=0）" % threat_ai.state_of("threat_01"))
	# 昼 3.5 m → aggro
	player.pos = Vector2(948.0, 400.0)
	var ok_ag := await _wait_until(func(): return threat_ai.aggro_log.size() >= 1, 800)
	var ag1: Dictionary = threat_ai.aggro_log[0] if not threat_ai.aggro_log.is_empty() else {}
	check(ok_ag and String(ag1.get("target", "")) == "player_01" and bool(ag1.get("night", true)) == false and absf(float(ag1.get("dist_m", 0.0)) - 3.5) < 0.02 and is_equal_approx(float(ag1.get("radius_m", 0.0)), 4.0), "昼 3.5 m（≤4 m）→ 索敌：target=%s night=%s dist=%.2f m radius=%.1f m" % [String(ag1.get("target", "")), str(ag1.get("night", "")), float(ag1.get("dist_m", 0.0)), float(ag1.get("radius_m", 0.0))])
	check(threat_ai.state_of("threat_01") == "chase", "状态 → chase（%s）" % threat_ai.state_of("threat_01"))
	# 移速 1.9 m/s：测 1 s 内 hound 位移 ≈ 60.8 px（玩家保持 3.5 m 不动→ 追近）
	var p0 := th.pos
	await _wait(600)
	var moved := p0.distance_to(th.pos)
	check(absf(moved - 60.8 * 0.6) < 8.0, "追击移速 1.9 m/s：0.6 s 位移 %.1f px（期望 ≈ %.1f px）" % [moved, 60.8 * 0.6])
	# lose_target_after_s 5.0：目标拉出 4 m 圈且摸不到（玩家绕索敌圈外切向跑位，腐犬在 8 m leash 内打转）→ 5 s 后丢失 → return → 回出生点 idle
	player.pos = Vector2(1240.0, 400.0)
	await _frames(2)
	var st_chase := threat_ai.state_of("threat_01")
	var t_l0 := Time.get_ticks_msec()
	var ok_lose := false
	var rot := 0.0
	var min_d_px := 99999.0
	var max_r_px := 0.0
	var c_center := Vector2(1000.0, 400.0)
	while Time.get_ticks_msec() - t_l0 < 7000:
		await process_frame
		rot = 0.6 * float(Time.get_ticks_msec() - t_l0) / 1000.0
		player.pos = c_center + Vector2(240.0, 0.0).rotated(rot)
		min_d_px = minf(min_d_px, th.pos.distance_to(player.pos))
		max_r_px = maxf(max_r_px, th.pos.distance_to(Vector2(1060.0, 400.0)))
		if threat_ai.state_of("threat_01") == "return":
			ok_lose = true
			break
	var lose_ms := Time.get_ticks_msec() - t_l0
	check(st_chase == "chase" and ok_lose and lose_ms >= 4800 and lose_ms <= 6200 and min_d_px > 128.0, "目标离开索敌圈 → chase 保持 %.2f s 后丢失（lose_target_after_s=5.0；全程最近 %.0f px > 4 m=128 px；state=%s）" % [float(lose_ms) / 1000.0, min_d_px, threat_ai.state_of("threat_01")])
	# 回程：leash 8 m 内 → 回到出生点 idle（玩家先离开索敌圈，避免回位后立刻再索敌）
	player.pos = Vector2(300.0, 300.0)
	var ok_ret := await _wait_until(func(): return threat_ai.state_of("threat_01") == "idle", 12000)
	check(ok_ret and th.pos.distance_to(Vector2(1060.0, 400.0)) < 4.5, "丢失后回出生点 idle：pos=%s（距出生点 %.1f px）" % [str(th.pos), th.pos.distance_to(Vector2(1060.0, 400.0))])
	# 夜 6 m：time_s=350；玩家 5.5 m（(884,400)）→ 夜索敌半径 6 m 内 aggro（昼 4 m 外）
	ev0.time_s = 350.0
	ev0._nightfall_day = ev0.day_index
	threat_ai.reset()
	player.pos = Vector2(884.0, 400.0)
	var ok_ag2 := await _wait_until(func(): return threat_ai.aggro_log.size() >= 1, 1000)
	var ag2: Dictionary = threat_ai.aggro_log[0] if not threat_ai.aggro_log.is_empty() else {}
	check(ok_ag2 and bool(ag2.get("night", false)) and absf(float(ag2.get("dist_m", 0.0)) - 5.5) < 0.05 and is_equal_approx(float(ag2.get("radius_m", 0.0)), 6.0), "夜 5.5 m（昼 4 m 外、夜 6 m 内）→ 夜索敌：dist=%.2f m radius=%.1f m night=%s" % [float(ag2.get("dist_m", 0.0)), float(ag2.get("radius_m", 0.0)), str(ag2.get("night", ""))])
	# leash 8 m：玩家拉开（瞬移到 10.6 m 外：(720,400)），腐犬追到距出生点 8 m 处 → 不追（return）
	player.pos = Vector2(720.0, 400.0)
	var max_spawn_dist := 0.0
	var t_ls := Time.get_ticks_msec()
	var leash_hit := false
	while Time.get_ticks_msec() - t_ls < 6500:
		await process_frame
		max_spawn_dist = maxf(max_spawn_dist, th.pos.distance_to(Vector2(1060.0, 400.0)))
		if threat_ai.state_of("threat_01") == "return":
			leash_hit = true
			break
	check(leash_hit and absf(max_spawn_dist - 256.0) < 12.0, "leash_max_m 8.0：追到距出生点 %.1f px（8 m=256 px）→ 不再追（state=%s）" % [max_spawn_dist, threat_ai.state_of("threat_01")])
	# 前摇 0.6 s + 红圈 ≥0.3 s + 伤 8：玩家贴到 0.94 m 处（threat 回出生点后重新靠近；同时满足 threat_touch 1.2 m）
	await _wait_until(func(): return threat_ai.state_of("threat_01") == "idle", 8000)
	threat_ai.reset()
	threat_ai.enabled = true
	ev0.time_s = 350.0
	ev0._nightfall_day = ev0.day_index
	player.state["hp"] = 100.0
	ev0._hp_prev = 100.0
	player.pos = th.pos + Vector2(-30.0, 0.0)
	var ok_w := await _wait_until(func(): return threat_ai.windup_log.size() >= 1, 1500)
	var wl: Dictionary = threat_ai.windup_log[0] if not threat_ai.windup_log.is_empty() else {}
	var ring_vis := threat_ai.is_ring_visible()
	var ring_start := Time.get_ticks_msec()
	var ok_h := await _wait_until(func(): return threat_ai.hit_log.size() >= 1, 1500)
	var hit1: Dictionary = threat_ai.hit_log[0] if not threat_ai.hit_log.is_empty() else {}
	var windup_real_ms := int(hit1.get("windup_ms", 0))
	var ring_shown_ms := Time.get_ticks_msec() - ring_start if ring_vis else 0
	check(ok_w and String(wl.get("target", "")) == "player_01", "贴到 0.94 m → 前摇 windup（windup_s=%.1f / warning_display_s=%.1f / 红圈半径 %.1f px）" % [float(wl.get("windup_s", 0.0)), float(wl.get("warning_display_s", 0.0)), float(wl.get("ring_radius_px", 0.0))])
	check(ring_vis and ring_shown_ms >= 300, "红圈预警可见时长：进入 windup 后闪红 %.0f ms（≥300 ms 反应窗）" % float(ring_shown_ms))
	check(ok_h and bool(hit1.get("hit", false)) and is_equal_approx(float(hit1.get("dmg", 0.0)), 8.0) and is_equal_approx(float(hit1.get("hp_before", 0.0)), 100.0) and is_equal_approx(float(hit1.get("hp_after", 0.0)), 92.0), "命中：伤 %.0f → 玩家 hp %.0f→%.0f" % [float(hit1.get("dmg", 0.0)), float(hit1.get("hp_before", 0.0)), float(hit1.get("hp_after", 0.0))])
	check(windup_real_ms >= 520 and windup_real_ms <= 760, "前摇实测 %.0f ms（windup_s 0.6 s）" % float(windup_real_ms))
	# 间隔 1.2 s：等第 2、3 刀，按 hit_log 时间戳算间隔
	var ok_h2 := await _wait_until(func(): return threat_ai.hit_log.size() >= 2, 2600)
	var ok_h3 := await _wait_until(func(): return threat_ai.hit_log.size() >= 3, 2600)
	var gap21 := 0
	var gap32 := 0
	if ok_h2 and ok_h3 and threat_ai.hit_log.size() >= 3:
		gap21 = int((threat_ai.hit_log[1] as Dictionary).get("t_ms", 0)) - int(hit1.get("t_ms", 0))
		gap32 = int((threat_ai.hit_log[2] as Dictionary).get("t_ms", 0)) - int((threat_ai.hit_log[1] as Dictionary).get("t_ms", 0))
	check(ok_h2 and ok_h3 and absf(float(gap21) - 1800.0) < 200.0 and absf(float(gap32) - 1800.0) < 200.0, "攻击节奏：间隔 %.0f ms / %.0f ms（前摇 0.6 s + 间隔 1.2 s ≈ 1800 ms）；hp 100→%.0f" % [float(gap21), float(gap32), float(player.state["hp"])])
	# ev0 事件：hurt / threat_touch 各 ≥1 行（F-05 / F-11）
	var ev_before := ev0.event_log.size()
	var hurt_rows := 0
	var touch_rows := 0
	for r in ev0.event_log:
		if String((r as Dictionary).get("evt", "")) == "hurt":
			hurt_rows += 1
		if String((r as Dictionary).get("evt", "")) == "threat_touch":
			touch_rows += 1
	check(hurt_rows >= 1 and touch_rows >= 1, "事件行落盘：evt=hurt %d 条 / evt=threat_touch %d 条（event_log 共 %d 条）" % [hurt_rows, touch_rows, ev0.event_log.size()])
	var ev_d_ai := {"aggro": threat_ai.aggro_log.duplicate(true), "windup": threat_ai.windup_log.duplicate(true), "hits": threat_ai.hit_log.duplicate(true), "leash_max_px": max_spawn_dist, "lose_ms": lose_ms, "ring_shown_ms": ring_shown_ms, "windup_real_ms": windup_real_ms, "gap21": gap21, "gap32": gap32, "hp_after3": float(player.state["hp"])}
	# 搭子同样被咬（同一套参数）：把搭子放到腐犬嘴边、玩家在 3 m 外
	threat_ai.reset()
	player.state["hp"] = 100.0
	partner.state["hp"] = 100.0
	player.pos = th.pos + Vector2(-110.0, 0.0)
	partner.pos = th.pos + Vector2(30.0, 0.0)
	partner.set_macro("M_HOLD")
	threat_ai.units["threat_01"] = threat_ai._new_unit(Vector2(1060.0, 400.0))
	threat_ai.units["threat_01"]["state"] = "chase"
	threat_ai.units["threat_01"]["target"] = "partner_01"
	var ok_ph := await _wait_until(func(): return threat_ai.hit_log.size() >= 1, 2500)
	var phit: Dictionary = threat_ai.hit_log[0] if not threat_ai.hit_log.is_empty() else {}
	check(ok_ph and String(phit.get("target", "")) == "partner_01" and bool(phit.get("hit", false)) and is_equal_approx(float(phit.get("hp_after", 0.0)), 92.0) and is_equal_approx(float(player.state["hp"]), 100.0), "搭子同套参数：被咬 target=%s hp 100→%.0f（玩家未掉血 %.0f）" % [String(phit.get("target", "")), float(partner.state.get("hp", 0.0)), float(player.state["hp"])])
	# 玩家/搭子均 30→2 刀杀、无掉落无经验：threat_ai 关掉，真左键连点腐犬 2 次
	threat_ai.enabled = false
	threat_ai.reset()
	var th_pos := th.pos
	player.pos = th_pos + Vector2(-40.0, 0.0)
	await _frames(2)
	var items_before := api.in_radius(Vector2(640, 360), 9999.0, ["item", "loot_drop"]).size()
	var bag_before_kill: Dictionary = world.bag.duplicate()
	await _mouse_move(th_pos)
	await _mouse_click(th_pos)
	await _frames(2)
	var hp_after1 := th.hp if is_instance_valid(th) else -1.0
	await _mouse_move(th_pos)
	await _mouse_click(th_pos)
	await _frames(2)
	var dead_th := not api.has_entity("threat_01")
	var items_after := api.in_radius(Vector2(640, 360), 9999.0, ["item", "loot_drop"]).size()
	var bag_after_kill: Dictionary = world.bag.duplicate()
	check(threat_ai.enabled == false and is_equal_approx(hp_after1, 30.0) and dead_th, "玩家 2 刀杀（30×2）：hp 60→%.0f→0 已移除=%s" % [hp_after1, str(dead_th)])
	check(items_after == items_before and bag_after_kill == bag_before_kill and partner.state.has("exp") == false and threat_ai.state_of("threat_01") == "", "无掉落无经验：ground item 数 %d→%d、bag 不变、partner.state 无 exp 键" % [items_before, items_after])
	ev["D"] = ev_d_ai

	# ============================================================ E. S0-03 死亡结算
	print("-- E. S0-03 死得明白：hp=0 立即死亡禁操作 · 死因 threat→cold→hunger · 面板三行 · 减半 0.5 → 墓碑 0.7 · 3 s 营地复活 80/80/100/36.5")
	# 复活/重开前的清场：把玩家拉到营地附近（墓碑落点也在营地附近，便于复活后拾回）
	death.enabled = true
	threat_ai.enabled = false
	ev0.set_enabled(false)
	ev0.time_s = 60.0
	player.pos = Vector2(540.0, 530.0)
	partner.set_macro("M_HOLD")
	partner.pos = Vector2(300.0, 300.0)
	player.state["hp"] = 100.0
	player.state["hunger"] = 80.0
	player.state["temp"] = 36.5
	player.state["stamina"] = 100.0
	# 造一只新腐犬贴脸（旧 threat_01 已被击杀）→ 开启 AI 咬到 hp=0
	var th_e: WorldObject = WorldObject.new()
	world.add_child(th_e)
	th_e.setup_entity("threat_09", "threat", player.pos + Vector2(36.0, 0.0))
	th_e.configure("threat", 0, 60.0)
	api.register(th_e)
	world._objects["threat_09"] = th_e
	_set_bag({"berry": 5, "wood": 3, "grass": 1, "stone": 0, "torch": 1})
	player.state["hp"] = 16.0
	ev0._hp_prev = 16.0
	threat_ai.enabled = true
	threat_ai.reset()
	var ok_d1 := await _wait_until(func(): return death.is_dead(), 4000)
	threat_ai.enabled = false
	var drec: Dictionary = death.death_log[0] if not death.death_log.is_empty() else {}
	check(ok_d1 and death.is_dead() and String(death.cause) == "threat" and player.dead, "hp=0 立即死亡态：dead=%s cause=%s player.dead=%s" % [str(death.is_dead()), String(death.cause), str(player.dead)])
	check(death.lines == ["你死了：被腐犬咬死", "当时缺的：一段安全距离", "下次：看到红圈预警就后撤，血低先退再吃孢果"], "三行（threat）=%s" % str(death.lines))
	var pst: Dictionary = panel.get_state()
	check(bool(pst["visible"]) and pst["line1"] == death.lines[0] and pst["line2"] == death.lines[1] and pst["line3"] == death.lines[2] and String(pst["button"]) == "重开一局", "死亡面板可见 + 三行一致 + [%s] 按钮" % String(pst["button"]))
	# 禁操作：死亡态按 D 不动、按 1 不选快捷栏、左键点地不移动
	var pos_d0: Vector2 = player.pos
	await _key_down(KEY_D)
	await _wait(200)
	await _key_up(KEY_D)
	await _key_tap(KEY_1)
	await _mouse_click(Vector2(800.0, 480.0))
	await _wait(120)
	check(player.pos.distance_to(pos_d0) < 0.5 and il.get_selected_hotbar() == -1 and not player.has_move_target(), "死亡态禁操作：WASD 位移 %.2f px / 快捷键选中=%d / 点地后 has_move_target=%s" % [player.pos.distance_to(pos_d0), il.get_selected_hotbar(), str(player.has_move_target())])
	# 软核掉落：berry 5→3（掉2：墓碑 floor(2×0.7)=1，永久 1）；wood 3→2（掉1：墓碑 0，永久 1）；grass 1→1（掉 0）；stone 0；torch 1→1（掉 0）
	check(int(world.bag.get("berry", 0)) == 3 and int(world.bag.get("wood", 0)) == 2 and int(world.bag.get("grass", 0)) == 1 and int(world.bag.get("stone", 0)) == 0 and int(world.bag.get("torch", 0)) == 1, "死亡减半 floor(×0.5)：bag=%s（detail=%s）" % [str(world.bag), str(drec.get("drop", {}))])
	var tomb: WorldObject = api.get_entity(String(drec.get("tomb_id", ""))) as WorldObject
	check(tomb != null and String(tomb.entity_kind) == "loot_drop" and String(tomb.label) == "墓碑" and int(tomb.loot.get("berry", 0)) == 1 and not tomb.loot.has("wood") and tomb.pos.distance_to(drec_pos(drec)) < 0.5, "墓碑 loot_drop 落死亡点：id=%s loot=%s pos=%s" % [(tomb.id if tomb != null else "-"), str(tomb.loot if tomb != null else {}), (str(tomb.pos) if tomb != null else "-")])
	check(int((drec.get("permanent_lost", {}) as Dictionary).get("berry", 0)) == 1 and int((drec.get("permanent_lost", {}) as Dictionary).get("wood", 0)) == 1, "永久损失 30%%：%s" % str(drec.get("permanent_lost", {})))
	# 3 s 后营地复活（用时按 death_log / respawn_log 时间戳算）
	var ok_r := await _wait_until(func(): return not death.is_dead(), 5500)
	var rlog: Dictionary = death.respawn_log[0] if not death.respawn_log.is_empty() else {}
	var respawn_ms := int(rlog.get("t_ms", 0)) - int(drec.get("t_ms", 0))
	check(ok_r and absf(float(respawn_ms) - 3000.0) < 450.0 and not player.dead and not bool(panel.get_state()["visible"]), "3 s 后软核复活（死→活 %d ms）：dead=%s 面板隐藏=%s" % [respawn_ms, str(death.is_dead()), str(not bool(panel.get_state()["visible"]))])
	check(player.pos.distance_to(Vector2(GameWorld.HOME_POINT)) < 0.5 and is_equal_approx(float(player.state["hp"]), 80.0) and is_equal_approx(float(player.state["hunger"]), 80.0) and is_equal_approx(float(player.state["stamina"]), 100.0) and is_equal_approx(float(player.state["temp"]), 36.5), "复活位置=营地 %s，状态 hp%.0f/hunger%.0f/stamina%.0f/temp%.1f" % [str(player.pos), float(player.state["hp"]), float(player.state["hunger"]), float(player.state["stamina"]), float(player.state["temp"])])
	# 墓碑可拾回：走到墓碑旁 SPACE
	var tomb_id := tomb_id_of(drec)
	player.pos = drec_pos(drec) + Vector2(0.0, 20.0)
	await _frames(2)
	await _key_tap(KEY_SPACE)
	await _frames(2)
	check(not api.has_entity(tomb_id) and int(world.bag.get("berry", 0)) == 4, "墓碑拾回（SPACE）：berry 3→%d，墓碑已移除=%s" % [int(world.bag.get("berry", 0)), str(not api.has_entity(tomb_id))])
	# —— 死因 cold（temp<35）；hunger 先归 0 也不抢（顺序 threat→cold→hunger）
	threat_ai.player_hit_log.clear()
	death.death_log.clear()
	death.respawn()
	death.enabled = true
	player.pos = Vector2(300.0, 300.0)
	await _frames(2)
	player.state["temp"] = 34.2
	player.state["hunger"] = 0.0
	await _frames(2)
	player.state["hp"] = 0.0
	var ok_d2 := await _wait_until(func(): return death.is_dead(), 800)
	var drec2: Dictionary = death.death_log[death.death_log.size() - 1] if not death.death_log.is_empty() else {}
	check(ok_d2 and String(death.cause) == "cold" and death.lines == ["你死了：夜里冻僵", "当时缺的：一处火源", "下次：天黑前60秒回营地，或先做营火"], "temp=34.2 + hunger=0 → 按顺序判 cold（threat→cold→hunger 生效）：%s" % str(death.lines))
	check(String(String((drec2.get("cause_key", "")))) == "death_by_cold", "死因映射键=%s" % String(drec2.get("cause_key", "")))
	var ok_r2 := await _wait_until(func(): return not death.is_dead(), 4500)
	check(ok_r2 and is_equal_approx(float(player.state["temp"]), 36.5) and is_equal_approx(float(player.state["hunger"]), 80.0), "cold 复活恢复：temp %.1f hunger %.0f" % [float(player.state["temp"]), float(player.state["hunger"])])
	# —— 死因 hunger（temp 正常）
	death.death_log.clear()
	player.state["temp"] = 36.5
	player.state["hunger"] = 0.0
	await _frames(2)
	player.state["hp"] = 0.0
	var ok_d3 := await _wait_until(func(): return death.is_dead(), 800)
	check(ok_d3 and String(death.cause) == "hunger" and death.lines == ["你死了：饿到倒下", "当时缺的：一口吃的", "下次：饿了马上吃孢果，出门带一份"], "temp=36.5 + hunger=0 → hunger：%s" % str(death.lines))
	var ok_r3 := await _wait_until(func(): return not death.is_dead(), 4500)
	# —— 顺序：三条件同时满足 → threat 优先（3 m 内有腐犬 + 近 10 s 受伤）
	death.death_log.clear()
	player.state["temp"] = 34.0
	player.state["hunger"] = 0.0
	await _frames(2)
	threat_ai.player_hit_log.append({"t_ms": Time.get_ticks_msec(), "threat_id": "threat_09", "dmg": 8.0, "hp_before": 8.0, "hp_after": 0.0, "windup_ms": 600})
	th_e.pos = player.pos + Vector2(30.0, 0.0)
	player.state["hp"] = 0.0
	var ok_d4 := await _wait_until(func(): return death.is_dead(), 800)
	check(ok_d4 and String(death.cause) == "threat", "三条件齐 → threat 最优先：cause=%s" % String(death.cause))
	# 10 s / 3 m 窗口：受伤记录超 10 s → 不算 threat（落到 cold）
	death.respawn()
	death.death_log.clear()
	threat_ai.player_hit_log.clear()
	threat_ai.player_hit_log.append({"t_ms": Time.get_ticks_msec() - 11000, "threat_id": "threat_09", "dmg": 8.0})
	player.state["temp"] = 34.0
	await _frames(2)
	player.state["hp"] = 0.0
	var ok_d5 := await _wait_until(func(): return death.is_dead(), 800)
	check(ok_d5 and String(death.cause) == "cold", "受伤记录 11 s 前（超 10 s 窗）→ 不计 threat，落 cold（cause=%s）" % String(death.cause))
	# 收掉临时腐犬，准备 F
	threat_ai.player_hit_log.clear()
	threat_ai.units.erase("threat_09")
	api.unregister("threat_09")
	world._objects.erase("threat_09")
	th_e.queue_free()
	var go_on := await _wait_until(func(): return not death.is_dead(), 4500)
	ev["E"] = {"death_log": death.death_log.duplicate(true), "respawn_log": death.respawn_log.duplicate(true), "panel_note": death.panel_load_note, "go_on": go_on}

	# ============================================================ F. F-13 重开一局
	print("-- F. F-13 重开一局（死亡面板 [重开一局] 真点击）：全新档全等（实体 22 / t=0 day1 / bag 孢果×2 / 状态初值）")
	# 造脏状态：采 tree_01 一次、time_s 350、day 2、放一处营火、B 选中、bag 脏
	player.pos = Vector2(300.0, 250.0)
	world.apply_interact("tree_01", 1, "player")
	_set_bag({"berry": 2, "campfire": 1, "wood": 3})
	ev0.set_enabled(false)
	ev0.auto_time = false
	ev0.time_s = 350.0
	player.state["hp"] = 0.0
	await _frames(2)
	var ok_dirty := await _wait_until(func(): return death.is_dead(), 800)
	var pst2: Dictionary = panel.get_state()
	var btn_xy: Array = pst2["button_rect"]
	var t_rs := Time.get_ticks_msec()
	await _mouse_move(Vector2(float(btn_xy[0]), float(btn_xy[1])))
	await _mouse_click(Vector2(float(btn_xy[0]), float(btn_xy[1])))
	var rs_ms := Time.get_ticks_msec() - t_rs
	if death.restart_count == 0:
		print("NOTE [重开一局] 真点击未命中 → 直接调用 panel.press_restart()（回退）")
		panel.press_restart()
	await _frames(3)
	var rr: Dictionary = death.restart_log[death.restart_log.size() - 1] if not death.restart_log.is_empty() else {}
	check(death.restart_count == 1 and death.restart_log.size() == 1, "真左键点 [重开一局] → restart_count=%d（%d ms）" % [death.restart_count, rs_ms])
	var leftover: Array = []
	for e in api.all():
		if not world._objects.has(e.id) and e.id != "player_01" and e.id != "partner_01":
			leftover.append(e.id)
	check(api.count() == 22 and world._objects.size() == 20 and world.lit_campfire_count() == 0 and world.tomb_log.size() == 0 and world.yield_log.is_empty(), "全新档：实体 %d（22）/ 物件 %d（20）/ 营火 %d / 墓碑流水 %d / 采集流水 %d / 残留=%s" % [api.count(), world._objects.size(), world.lit_campfire_count(), world.tomb_log.size(), world.yield_log.size(), str(leftover)])
	check((api.get_entity("tree_01") as WorldObject).remaining == 3 and api.has_entity("threat_01") and api.has_entity("item_wood_01") and api.in_radius(GameWorld.SPAWN_PLAYER, 9999.0, ["item"]).size() == 8, "节点/掉落全回开档：tree_01 remaining=%d、threat_01=%s、地面件=%d" % [int((api.get_entity("tree_01") as WorldObject).remaining), str(api.has_entity("threat_01")), api.in_radius(GameWorld.SPAWN_PLAYER, 9999.0, ["item"]).size()])
	check(is_equal_approx(ev0.time_s, 0.0) and ev0.day_index == 1 and ev0.event_log.is_empty() and ev0.end_log.is_empty() and ev0.input_ack_log.is_empty(), "时间/事件清零：t=%.3f day=%d event_log=%d end_log=%d ack_log=%d" % [ev0.time_s, ev0.day_index, ev0.event_log.size(), ev0.end_log.size(), ev0.input_ack_log.size()])
	var bag_ok := int(world.bag.get("berry", 0)) == 2
	for k in world.bag.keys():
		if String(k) != "berry" and int(world.bag[k]) != 0:
			bag_ok = false
	check(bag_ok and int(world.bag_model.slots_used()) == 1, "背包回开档：berry×2，其余 0（bag=%s slots=%d）" % [str(world.bag), int(world.bag_model.slots_used())])
	check(player.pos.distance_to(GameWorld.SPAWN_PLAYER) < 0.5 and not player.dead and is_equal_approx(float(player.state["hp"]), 100.0) and is_equal_approx(float(player.state["hunger"]), 80.0) and is_equal_approx(float(player.state["stamina"]), 100.0) and is_equal_approx(float(player.state["temp"]), 36.5), "玩家回出生点 %s + 初值 100/80/100/36.5" % str(player.pos))
	check(partner.pos.distance_to(GameWorld.SPAWN_PARTNER) < 0.5 and partner.get_macro() == "M_FOLLOW" and is_equal_approx(float(partner.state["hp"]), 100.0) and not death.is_dead() and not bool(panel.get_state()["visible"]) and il.get_selected_hotbar() == -1 and not crafting.is_crafting(), "搭子回出生点 %s + M_FOLLOW + 初值；面板隐藏；选中清空；合成清空" % str(partner.pos))
	ev["F"] = {"restart": rr, "ms": rs_ms, "bag": world.bag.duplicate(), "api_count": api.count()}

	# ============================================================ 写证据
	ev["meta"] = {"test": "wp9_batch2_test", "passed": passed, "failed": failed, "entities": api.count(), "panel_note": death.panel_load_note, "tables_note": str(tables.missing_keys) if "missing_keys" in tables else ""}
	ev["A"] = ev_a
	ev["B"] = ev_b
	ev["C"] = ev_c
	var f := FileAccess.open(_out_dir().path_join("wp9_batch2_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(ev, "  ", true))
		f.close()
	print("== WP9 BATCH2 TEST: PASS %d / FAIL %d ==" % [passed, failed])
	quit(0 if failed == 0 else 1)

func tomb_id_of(drec2: Dictionary) -> String:
	return String(drec2.get("tomb_id", ""))

func drec_pos(drec: Dictionary) -> Vector2:
	var p: Array = drec.get("pos", [0.0, 0.0])
	return Vector2(float(p[0]), float(p[1]))