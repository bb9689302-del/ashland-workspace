extends SceneTree
## WP2 framework_log 10 分钟连跑（D3 验收）：真实输入驱动游戏（Input.parse_input_event），
## 日志持续追加到 project/logs/framework_log/YYYY-MM-DD.jsonl。
## 运行：Godot --headless --path project/godot --script res://tests/wp2_soak.gd [-- --duration=600]

const DEFAULT_SEC := 600.0

var il: InputMapLayer
var lw: FrameworkLogWriter
var hud: S0Hud
var player: PlayerEntity
var partner: PartnerEntity
var api: EntityAPI

func _initialize() -> void:
	call_deferred("_run")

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
	var duration := DEFAULT_SEC
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--duration="):
			duration = float(a.split("=")[1])
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main := scene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	il = main.get_node("InputLayer")
	lw = main.get_node("LogWriter")
	hud = main.get_node("HUD")
	player = main.get_node("Entities/Player")
	partner = main.get_node("Entities/Partner")
	api = main.get_node("EntityAPI")
	await _wait(200)
	var rows_before := lw.lines_written
	var t_start := Time.get_ticks_msec()
	lw.write_row("proc", "system", "soak_start", "rule", 0, 0, 0, "ok")
	print("SOAK start: file=%s duration=%.0fs" % [lw.current_path, duration])

	var ground_pts := [Vector2(740, 230), Vector2(640, 300), Vector2(560, 380), Vector2(820, 300), Vector2(700, 560)]
	var hot_keys := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8]
	var wheel_pts := [Vector2(640, 238), Vector2(770, 368), Vector2(640, 498), Vector2(510, 368)]
	var cyc := 0
	while (Time.get_ticks_msec() - t_start) < int(duration * 1000.0):
		cyc += 1
		# 1) 点地移动（input+action）
		mouse_click(ground_pts[cyc % ground_pts.size()])
		await _wait(90)
		# 2) 快捷栏 1–8 轮按（input+action）
		key_tap(hot_keys[cyc % 8])
		await _wait(90)
		# 3) 悬停资源 + 左键（前几轮打在 rock_03/tree_04/grass_02 上，耗尽后自动退化为点地移动）
		var res_pt: Vector2 = [Vector2(1190, 240), Vector2(1150, 540), Vector2(900, 420), Vector2(300, 220)][cyc % 4]
		mouse_click(res_pt)
		await _wait(90)
		# 4) F 指向（轮换资源/怪/地面）
		mouse_move(res_pt)
		Input.flush_buffered_events()
		key_tap(KEY_F)
		await _wait(90)
		# 5) Tab 锁定 + 点空处（锁定仅对悬停目标生效；目标消失后变 reject 行）
		mouse_move(res_pt)
		Input.flush_buffered_events()
		key_tap(KEY_TAB)
		await _wait(60)
		mouse_click(Vector2(640, 330))
		await _wait(60)
		key_tap(KEY_TAB)   # 解除锁定（或再次尝试锁定 → 均为合法 input 行）
		await _wait(70)
		# 6) 空格拾取（2 米内无物品时为 reject 行）
		key_tap(KEY_SPACE)
		await _wait(80)
		# 7) Q 轮盘：打开 → 悬停扇区 → 点选（input + action/macro）
		key_tap(KEY_Q)
		await _wait(50)
		mouse_move(wheel_pts[cyc % 4])
		Input.flush_buffered_events()
		await _wait(40)
		mouse_click(wheel_pts[cyc % 4])
		await _wait(80)
		# 8) 右键取消
		mouse_click(Vector2(640, 330), MOUSE_BUTTON_RIGHT)
		await _wait(60)
		# 9) WASD 短按
		mouse_move(Vector2(700, 200))
		Input.flush_buffered_events()
		for k in [KEY_D, KEY_W, KEY_A, KEY_S]:
			var kev := InputEventKey.new()
			kev.physical_keycode = k
			kev.keycode = k
			kev.pressed = true
			Input.parse_input_event(kev)
			Input.flush_buffered_events()
			await _wait(45)
			var ku := InputEventKey.new()
			ku.physical_keycode = k
			ku.keycode = k
			ku.pressed = false
			Input.parse_input_event(ku)
			Input.flush_buffered_events()
			await _wait(25)
		if cyc % 60 == 0:
			print("SOAK progress: cycle=%d elapsed=%.1fs rows=%d player=%s partner=%s" % [cyc, (Time.get_ticks_msec() - t_start) / 1000.0, lw.lines_written - rows_before, str(player.pos.round()), str(partner.pos.round())])

	lw.write_row("proc", "system", "soak_end", "rule", 0, 0, 0, "ok")
	var elapsed_ms := Time.get_ticks_msec() - t_start
	var rows := lw.lines_written - rows_before
	var ok := rows >= 1000 and elapsed_ms >= int(duration * 1000.0) - 500
	print("== WP2 SOAK: %s（cycles=%d rows=%d elapsed=%.1fs bytes=%d file=%s rejected=%d write_failures=%d）==" % ["PASS" if ok else "FAIL", cyc, rows, elapsed_ms / 1000.0, FileAccess.get_file_as_bytes(lw.current_path).size(), lw.current_path, lw.rejected_rows, lw.write_failures])
	quit(0 if ok else 1)