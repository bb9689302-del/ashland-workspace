extends SceneTree
## WP0 实机截图（窗口模式）：01 启动初始画面 → 按住 D 移动 0.7s → 02 移动后（搭子跟随）
## 运行：Godot --path project/godot --script res://tests/wp0_capture.gd

const OUT_SUB := "../qa/gates/S0_WP0_20261221"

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
	print("SHOT %s -> %s (%dx%d, err=%d)" % [name, path, img.get_width(), img.get_height(), err])

func _key(k: int, pressed: bool) -> void:
	var ev := InputEventKey.new()
	ev.physical_keycode = k
	ev.pressed = pressed
	Input.parse_input_event(ev)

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
	await _wait(300)
	await _shot("01_start.png")
	var player: PlayerEntity = main.get_node("Entities/Player")
	var partner: PartnerEntity = main.get_node("Entities/Partner")
	print("before: player=%s partner=%s" % [str(player.pos), str(partner.pos)])
	_key(KEY_D, true)
	await _wait(700)
	_key(KEY_D, false)
	await _wait(200)
	await _shot("02_after_move_D.png")
	print("after D 0.7s: player=%s partner=%s macro=%s" % [str(player.pos), str(partner.pos), partner.get_macro()])
	# W 上移后（第二个方向的移动证据）
	_key(KEY_W, true)
	await _wait(600)
	_key(KEY_W, false)
	await _wait(200)
	await _shot("03_after_move_W.png")
	print("after W 0.6s: player=%s partner=%s" % [str(player.pos), str(partner.pos)])
	quit(0)