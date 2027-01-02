extends SceneTree
## T-090 P0 取证：把出生点实际画面存 PNG（QA 证据用，游戏内不引用）

var _out: String = ""

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--out="):
			_out = String(a).substr("--out=".length())
	call_deferred("_run")

func _run() -> void:
	GameTables.set_map_profile("map2_v1")
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 12:
		await process_frame
	# 传送到出生点并让相机对位
	var world: GameWorld = main.get_node("World")
	if main.get("player") != null:
		(main.get("player") as Node2D).global_position = world.spawn_player
		main._update_map_camera()
	for i in 6:
		await process_frame
	var img: Image = root.get_texture().get_image()
	var ok := img != null and not img.is_empty()
	if ok and _out != "":
		img.save_png(_out)
	print("SHOT ok=%s size=%s out=%s" % [str(ok), str(img.get_size()) if ok else "nil", _out])
	quit(0)