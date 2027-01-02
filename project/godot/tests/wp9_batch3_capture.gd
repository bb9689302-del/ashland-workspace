extends SceneTree
## S0 WP9 · 批 3 实机截图（窗口模式 1280×720，不接 LLM）
## 运行：Godot --path project/godot --script res://tests/wp9_batch3_capture.gd -- --evidence=<dir>（不要 --headless）
## 覆盖：天黑前 60 s HUD 边缘压暗 / 制作面板「火把（现在能做）」置顶 / 孢果 tooltip「食用：饱食 +15」/ <35℃ 体温条闪烁
##       F-06 夜段夜色 + 火把 3 m 暖光 / 夜段夜色 + 营火 4 m 暖光 / <34℃ severe_extra 视野边缘压暗 + 夜色 / F-08 day2 夜段 HUD「第 2 天 · 夜晚」
##       批 1 缺口①「选孢果点树=采集」截图链（选中 3 孢果 → 悬停树 → 左键点树 = 采集 wood+1 不吃）与对照「选孢果点空地=吃」+ 搭子力竭气泡
## 证据：wp9_b3_01…12_*.png + wp9_b3_capture.json

var ev_dir: String = ""
var shots: Array = []
var results: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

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

func _wait_until(cond: Callable, timeout_ms: int) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		if bool(cond.call()):
			return true
		await process_frame
	return bool(cond.call())

func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func _mouse_move(p: Vector2) -> void:
	var wp := _win(p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(1)

func _mouse_click(p: Vector2) -> void:
	var wp := _win(p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(1)
	for pressed in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = pressed
		mb.position = wp
		mb.global_position = wp
		Input.parse_input_event(mb)
		Input.flush_buffered_events()
		await _frames(1)

func _key(k: int) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = k
		e.keycode = k
		e.pressed = pressed
		Input.parse_input_event(e)
		Input.flush_buffered_events()
		await _frames(1)

func _set_bag(world: GameWorld, d: Dictionary) -> void:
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

func _shot(name: String, note: String = "") -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := _out_dir().path_join(name)
	var err := img.save_png(path)
	print("SHOT %s -> %s (%dx%d, err=%d) %s" % [name, path, img.get_width(), img.get_height(), err, note])
	shots.append({"name": name, "w": img.get_width(), "h": img.get_height(), "err": err, "note": note, "t_ms": Time.get_ticks_msec()})

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await _frames(6)
	var world: GameWorld = main.get_node("World") as GameWorld
	var api: EntityAPI = main.get_node("EntityAPI") as EntityAPI
	var player: PlayerEntity = main.get_node("Entities/Player") as PlayerEntity
	var partner: PartnerEntity = main.get_node("Entities/Partner") as PartnerEntity
	var hud: S0Hud = main.get_node("HUD") as S0Hud
	var il: InputMapLayer = main.get_node("InputLayer") as InputMapLayer
	var ev0: EventV0 = main.get_node("EventV0") as EventV0
	var gw: ModelGateway = main.get_node("ModelGateway") as ModelGateway
	var tables: GameTables = GameTables.get_shared()
	var ticker: StatusTicker = main.status_ticker
	var bag_ui: BagUI = main.bag_ui
	var crafting: CraftingModel = main.crafting
	var threat_ai: ThreatAI = main.threat_ai
	var death: DeathManager = main.death_manager
	var runner: MacroRunner = main.macro_runner
	var ov: NightOverlay = main.night_overlay
	if gw != null:
		gw.manual_submit = true
	ev0.set_enabled(true)
	ev0.auto_time = false
	ev0.time_s = 60.0
	ticker.enabled = false
	tables.enforce_stamina_costs = false
	death.enabled = false
	threat_ai.enabled = false
	player.pos = GameWorld.SPAWN_PLAYER
	partner.pos = GameWorld.SPAWN_PARTNER
	partner.set_macro("M_HOLD")
	await _wait(400)
	print("== WP9 batch3 CAPTURE window=%s viewport=%s entities=%d bag=%s ==" % [str(DisplayServer.window_get_size()), str(root.get_visible_rect().size), api.count(), str(world.bag)])

	# ---- 01 天黑前 60 s：HUD 边缘压暗（tod=296 → alpha≈0.67）
	_set_bag(world, {"berry": 2, "wood": 1, "grass": 2})
	ev0.time_s = 296.0
	await _wait(200)
	await _shot("wp9_b3_01_prewarn_edge_dim.png", "天黑前 60 s HUD 边缘压暗（tod=296 alpha=%.2f）表盘「%s」天数「%s」" % [hud.get_edge_dim_alpha(), hud.get_dial_text(), hud.get_day_text()])
	results["prewarn"] = {"edge_alpha": hud.get_edge_dim_alpha(), "dial": hud.get_dial_text(), "day": hud.get_day_text()}
	# 收掉黑夜段的 nightfall（若 296 已过 240 未触发 → 触发 → 熄灯条件无 → 等 300 收）
	await _wait(300)
	ev0.time_s = 300.4
	await _wait(300)
	# ---- 02 制作面板「火把（现在能做）」置顶
	await _key(KEY_B)
	await _wait(200)
	var st_b: Dictionary = bag_ui.get_state()
	await _shot("wp9_b3_02_craft_top_torch.png", "B 界面制作区=%s" % str(st_b["craft_texts"]))
	results["craft_texts"] = st_b["craft_texts"]
	# ---- 03 孢果 tooltip「食用：饱食 +15」
	bag_ui.set_detail("berry")
	await _wait(150)
	var st_b2: Dictionary = bag_ui.get_state()
	await _shot("wp9_b3_03_berry_tooltip.png", "孢果 tooltip：%s" % String(st_b2["detail_text"]))
	results["berry_tooltip"] = String(st_b2["detail_text"])
	await _key(KEY_B)
	await _wait(150)

	# ---- 04 <35℃ 体温条闪烁（temp=34.3；白天）
	player.state["temp"] = 34.3
	for i in 4:
		await _wait(140)
	await _shot("wp9_b3_04_temp_flash.png", "temp=34.3℃ < 35℃ 体温条闪烁：flashing=%s color=%s" % [str(hud.get_temp_flash_state()["flashing"]), str(hud.get_temp_flash_state()["color"])])
	results["temp_flash"] = {"flashing": hud.get_temp_flash_state()["flashing"], "color": str(hud.get_temp_flash_state()["color"])}
	player.state["temp"] = 36.5

	# ---- 05 day2 夜段：夜色压暗 + 火把 3 m 暖光（HUD「第 2 天 · 夜晚」；选中即持握需包里 torch ≥ 1）
	_set_bag(world, {"berry": 2, "torch": 1})
	await _key(KEY_1)
	ev0.time_s = 480.0 + 320.0
	await _wait(350)
	var st_ov1: Dictionary = ov.get_state()
	await _shot("wp9_b3_05_night_torch_glow.png", "day2 夜段：night_factor=%.2f alpha=%.2f；火把暖光 lights=%s；HUD「%s」表盘「%s」" % [float(st_ov1["night_factor"]), float(st_ov1["night_alpha_now"]), str(st_ov1["lights"]), hud.get_day_text(), hud.get_dial_text()])
	results["night_torch"] = {"night_factor": st_ov1["night_factor"], "night_alpha_now": st_ov1["night_alpha_now"], "lights": st_ov1["lights"], "hud_day": hud.get_day_text(), "dial": hud.get_dial_text()}
	# ---- 06 夜段 + 营火 4 m 暖光（并保持火把 → 两盏）
	await _key(KEY_3)   # 先取消火把
	_set_bag(world, {"berry": 2, "campfire": 1})
	await _key(KEY_2)
	await _wait(100)
	player.pos = Vector2(620.0, 545.0)
	partner.pos = Vector2(430.0, 500.0)   # 挪开搭子，避免与落点 (560,470) 的重叠判定
	await _frames(1)
	await _mouse_move(Vector2(560.0, 470.0))
	await _mouse_click(Vector2(560.0, 470.0))
	var placed_ok := await _wait_until(func() -> bool: return world.lit_campfire_count() >= 1, 800)
	await _wait(150)
	var st_ov2: Dictionary = ov.get_state()
	var cmd_cf: Dictionary = il.get_last_command()
	await _shot("wp9_b3_06_night_campfire_glow.png", "day2 夜段 + 营火放置即点燃（lit=%d, placed=%s）：cmd=%s %s「%s」；lights=%s；HUD「%s」" % [world.lit_campfire_count(), str(placed_ok), String(cmd_cf.get("kind", "")), String(cmd_cf.get("color", "")), String(cmd_cf.get("text", "")), str(st_ov2["lights"]), hud.get_day_text()])
	results["night_campfire"] = {"lights": st_ov2["lights"], "lit": world.lit_campfire_count(), "cmd": cmd_cf.duplicate(true), "place_log": world.place_log.duplicate(true), "bag": world.bag.duplicate()}
	# ---- 07 <34℃ severe_extra：视野边缘持续压暗（叠加夜色）
	await _key(KEY_4)   # 取消选中
	player.state["temp"] = 33.5
	await _wait(400)
	var st_ov3: Dictionary = ov.get_state()
	await _shot("wp9_b3_07_night_severe_vignette.png", "temp=33.5℃ < 34℃：severe_factor=%.2f severe_alpha=%.2f + 夜色 alpha=%.2f" % [float(st_ov3["severe_factor"]), float(st_ov3["severe_alpha_now"]), float(st_ov3["night_alpha_now"])])
	results["severe"] = {"severe_factor": st_ov3["severe_factor"], "severe_alpha_now": st_ov3["severe_alpha_now"], "night_alpha_now": st_ov3["night_alpha_now"]}
	player.state["temp"] = 36.5
	# 收掉 day2 夜事件 + 拆营火
	ev0.time_s = 480.0 + 300.4
	await _wait(300)
	for cid in world.campfire_ids():
		world.dismantle_campfire(String(cid), "player")
	await _wait(150)

	# ---- 08 批 1 缺口①：选孢果点树=采集（真左键：选中 3 孢果 → 悬停 tree_02 → 左键 → wood+1、不吃）
	ev0.time_s = 480.0 + 60.0
	_restore(world, api)
	_set_bag(world, {"berry": 2})
	player.pos = Vector2(430.0, 560.0)
	await _key(KEY_3)
	await _frames(2)
	var tree02: WorldObject = api.get_entity("tree_02") as WorldObject
	var h_before := float(player.state["hunger"])
	var w_before := int(world.bag.get("wood", 0))
	await _mouse_move(tree02.pos)
	await _frames(2)
	await _shot("wp9_b3_08_berry_selected_tree_hover.png", "选中 3 孢果（selected=%d, HUD 选中=%s）→ 悬停 tree_02=%s：预选描边" % [il.get_selected_hotbar(), str(il.is_torch_held()), String(il.hovered_id)])
	await _mouse_click(tree02.pos)
	await _wait(250)
	var cmd_t: Dictionary = il.get_last_command()
	var h_after := float(player.state["hunger"])
	var w_after := int(world.bag.get("wood", 0))
	await _shot("wp9_b3_09_click_tree_gather_not_eat.png", "点树后：cmd.kind=%s ok=%s text=\"%s\"；wood %d→%d；hunger %.1f→%.1f（未进食）；tree_02 remaining=%d；选中仍=%d" % [String(cmd_t.get("kind", "")), str(cmd_t.get("ok", false)), String(cmd_t.get("text", "")), w_before, w_after, h_before, h_after, (api.get_entity("tree_02") as WorldObject).remaining if api.has_entity("tree_02") else -1, il.get_selected_hotbar()])
	results["berry_tree_gather"] = {"cmd": cmd_t.duplicate(true), "wood_before": w_before, "wood_after": w_after, "hunger_before": h_before, "hunger_after": h_after, "selected_after": il.get_selected_hotbar()}
	# ---- 09 对照：仍选中 3 孢果 → 左键点空地 = 吃（1.5 s，进食中截图）
	player.state["hunger"] = 40.0
	await _mouse_move(Vector2(640.0, 600.0))
	await _mouse_click(Vector2(640.0, 600.0))
	await _wait(350)
	var eat_st: Dictionary = il.get_eat_state() if il.has_method("get_eat_state") else {}
	await _shot("wp9_b3_10_berry_click_ground_eat.png", "选中孢果点空地：cmd.kind=%s text=\"%s\" eat_state=%s" % [String(il.get_last_command().get("kind", "")), String(il.get_last_command().get("text", "")), str(eat_st)])
	await _wait(1600)
	await _shot("wp9_b3_11_after_eat_hunger_plus15.png", "吃完：hunger=%.1f（40→55）；bag=%s" % [float(player.state["hunger"]), str(world.bag)])
	results["berry_ground_eat"] = {"cmd": il.get_last_command().duplicate(true), "eat_state": eat_st, "hunger_after": float(player.state["hunger"]), "bag": world.bag.duplicate()}
	await _key(KEY_4)

	# ---- 10 搭子力竭气泡（干不了给原因）
	tables.enforce_stamina_costs = true
	ticker._sync_last_stamina()
	partner.state["stamina"] = 20.0
	partner.pos = Vector2(410.0, 520.0)
	player.pos = Vector2(430.0, 500.0)
	await _frames(2)
	await _mouse_move(tree02.pos)
	await _frames(1)
	await _key(KEY_F)
	await _wait(200)
	await _shot("wp9_b3_12_partner_exhausted_bubble.png", "力竭拒单：partner.macro=%s bubble=\"%s\"(src=%s)" % [partner.get_macro(), partner.get_bubble_text(), partner.bubble_source])
	results["exhausted"] = {"macro": partner.get_macro(), "bubble_text": partner.get_bubble_text(), "bubble_source": partner.bubble_source}
	tables.enforce_stamina_costs = false
	runner.abort_direct("cap_end", "cap_end")

	var f := FileAccess.open(_out_dir().path_join("wp9_b3_capture.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"shots": shots, "results": results}, "  ", true))
		f.close()
	print("WP9 batch3 CAPTURE DONE -> %s (shots=%d)" % [_out_dir(), shots.size()])
	quit(0)

func _restore(world: GameWorld, api: EntityAPI) -> void:
	for entry in GameWorld.LAYOUT:
		var id := String(entry["id"])
		var sub := String(entry["sub"])
		var kind := String(entry["kind"])
		var p: Vector2 = entry["pos"]
		var rem := int(entry.get("remaining", 0))
		var hp := float(entry.get("hp", 0.0))
		if api.has_entity(id):
			var e: Entity = api.get_entity(id)
			if e is WorldObject:
				var o2 := e as WorldObject
				o2.remaining = rem
				o2.hp = hp
		else:
			var o := WorldObject.new()
			world.add_child(o)
			o.setup_entity(id, kind, p)
			o.configure(sub, rem, hp)
			api.register(o)
			world._objects[id] = o