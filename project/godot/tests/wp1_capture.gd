extends SceneTree
## WP1 实机截图（窗口模式，真实 1280×720 渲染）：逐项键位操作 → 截图存 project/qa/gates/S0_WP1_20261221/
## 运行：Godot --path project/godot --script res://tests/wp1_capture.gd

const OUT_SUB := "../qa/gates/S0_WP1_20261221"

var il: InputMapLayer
var _step: int = 0

func _initialize() -> void:
	call_deferred("_run")

func _out_dir() -> String:
	var d := ProjectSettings.globalize_path("res://").path_join(OUT_SUB).simplify_path()
	DirAccess.make_dir_recursive_absolute(d)
	return d

func _shot(name: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := _out_dir().path_join(name)
	var err := img.save_png(path)
	_step += 1
	print("SHOT %02d %s -> %s (%dx%d err=%d) | hover=%s locked=%s hotbar=%d fb=%s" % [_step, name, path, img.get_width(), img.get_height(), err, il.get_hovered_id() if il != null else "-", il.get_locked_id() if il != null else "-", il.get_selected_hotbar() if il != null else -9, il.hud.get_feedback_text() if il != null else "-"])

func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func mouse_move(p: Vector2, shift: bool = false) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = _win(p)
	ev.global_position = _win(p)
	ev.shift_pressed = shift
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func mouse_click(p: Vector2, btn: int = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	mouse_move(p, shift)
	var ev := InputEventMouseButton.new()
	ev.position = _win(p)
	ev.global_position = _win(p)
	ev.button_index = btn
	ev.pressed = true
	ev.shift_pressed = shift
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	var ev2 := InputEventMouseButton.new()
	ev2.position = _win(p)
	ev2.global_position = _win(p)
	ev2.button_index = btn
	ev2.pressed = false
	ev2.shift_pressed = shift
	Input.parse_input_event(ev2)
	Input.flush_buffered_events()

func key_tap(k: int) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.keycode = k
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await physics_frame

func _run() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main := scene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	il = main.get_node("InputLayer")
	var player: PlayerEntity = main.get_node("Entities/Player")
	var partner: PartnerEntity = main.get_node("Entities/Partner")
	print("capture start: player=%s partner=%s" % [str(player.pos), str(partner.pos)])
	await _wait(250)

	# 01 悬停预选：tree_01 描边 + 动作图标「采集」
	mouse_move(Vector2(300, 220))
	await _wait(120)
	await _shot("01_hover_tree.png")

	# 02 左键立即执行：采集 tree_01
	mouse_click(Vector2(300, 220))
	await _wait(120)
	await _shot("02_click_gather.png")

	# 03 悬停 + Shift：动作图标「强攻」（grass_01）
	mouse_move(Vector2(520, 300), true)
	await _wait(120)
	await _shot("03_hover_shift_force_attack.png")

	# 04 Shift+左键：强攻 grass_01
	mouse_click(Vector2(520, 300), MOUSE_BUTTON_LEFT, true)
	await _wait(120)
	await _shot("04_force_attack_done.png")

	# 05 Tab 锁定：悬停 rock_01 → Tab（红色锁定环）
	mouse_move(Vector2(200, 470), false)
	await _wait(80)
	key_tap(KEY_TAB)
	await _wait(120)
	await _shot("05_tab_lock.png")

	# 06 锁定后左键点别的目标：仍只作用于 rock_01
	mouse_click(Vector2(980, 250))
	await _wait(120)
	await _shot("06_locked_click_other.png")

	# 07 右键取消：解除锁定
	mouse_click(Vector2(980, 250), MOUSE_BUTTON_RIGHT)
	await _wait(120)
	await _shot("07_rightclick_cancel.png")

	# 08 空格拾取 2 米内：玩家回到出生点，菌材（item_wood_01）在 0.85m 外
	player.pos = GameWorld.SPAWN_PLAYER
	mouse_move(Vector2(640, 610))
	await _wait(120)
	key_tap(KEY_SPACE)
	await _wait(120)
	await _shot("08_space_pickup.png")

	# 09 Q 轮盘：打开并把鼠标放到「回营」扇区
	key_tap(KEY_Q)
	await _wait(60)
	mouse_move(Vector2(640, 498))
	await _wait(150)
	await _shot("09_wheel_open.png")

	# 10 点选「回营」→ 直连宏 M_RETURN
	mouse_click(Vector2(640, 498))
	await _wait(200)
	await _shot("10_wheel_return_chosen.png")

	# 11 F 指向：指向 tree_03 → 搭子 M_GATHER + 青色指向线
	mouse_move(Vector2(980, 250))
	await _wait(60)
	key_tap(KEY_F)
	await _wait(200)
	await _shot("11_f_point_tree.png")
	print("after F: partner macro=%s target=%s pos=%s" % [partner.get_macro(), partner.get_action_target(), str(partner.pos)])

	# 12 快捷栏：按 4 选中「菌材」（显示名取自 config/resource_names.json）
	key_tap(KEY_4)
	await _wait(150)
	await _shot("12_hotbar_slot4.png")

	# 13 左键点空地面：move_to
	mouse_click(Vector2(760, 190))
	await _wait(450)
	await _shot("13_click_ground_move.png")
	print("capture done: player=%s action=%s move_target=%s | partner=%s macro=%s" % [str(player.pos), player.get_action_verb(), str(player.has_move_target()), str(partner.pos), partner.get_macro()])
	quit(0)