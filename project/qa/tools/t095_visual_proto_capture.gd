extends SceneTree
## T-095 visual target prototype 取证：真实主场景（main.tscn + map2_v1）在 2:1 等距 + visual proto 下的出生点一屏/近景实拍
## 运行（窗口模式，真实渲染；headless 取不到画面）：
##   Godot --path project/godot --rendering-method gl_compatibility --resolution 1280x720 \
##     --script <abs>/t095_visual_proto_capture.gd -- --out=<abs png> [--json=<abs json>] [--freeze=3.2]
## 说明：--script 模式下 autoload（FXKit 等）不实例化属既有口径；地表为临时原型（temp_prototype_only）。

var _out: String = ""
var _json: String = ""
var _freeze: float = 3.2

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr("--out=".length())
		elif s.begins_with("--json="):
			_json = s.substr("--json=".length())
		elif s.begins_with("--freeze="):
			_freeze = float(s.substr("--freeze=".length()))
	call_deferred("_run")

func _run() -> void:
	GameTables.set_map_profile("map2_v1")
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 16:
		await process_frame
	var world: GameWorld = main.get_node("World")
	var player: Node2D = main.get("player")
	var partner: Node2D = main.get("partner")
	player.global_position = world.spawn_player
	partner.global_position = world.spawn_partner
	main._update_map_camera()
	for i in 8:
		await process_frame
	main._update_map_camera()
	var ir: Node = main.iso_render
	var vp: Node = ir.visual_proto if ir != null else null
	if vp != null:
		vp.freeze_for_capture(_freeze)
	for i in 6:
		await process_frame
	var img: Image = root.get_texture().get_image()
	var ok := img != null and not img.is_empty()
	if ok and _out != "":
		img.save_png(_out)
	print("SHOT ok=%s size=%s out=%s" % [str(ok), str(img.get_size()) if ok else "nil", _out])

	var cam: Camera2D = main.map_camera
	var shot2_ok := false
	if cam != null:
		cam.zoom = Vector2(1.8, 1.8)
		main._update_map_camera()
		for i in 8:
			await process_frame
		var img2: Image = root.get_texture().get_image()
		shot2_ok = img2 != null and not img2.is_empty()
		if shot2_ok and _out != "":
			img2.save_png(_out.replace(".png", "_closeup.png"))
		print("SHOT2 ok=%s size=%s" % [str(shot2_ok), str(img2.get_size()) if shot2_ok else "nil"])
		cam.zoom = Vector2(1.2, 1.2)
		main._update_map_camera()

	var ev := {
		"task": "T-095 visual target prototype capture",
		"shot_ok": ok,
		"shot2_ok": shot2_ok,
		"shot_size": [img.get_size().x, img.get_size().y] if ok else [],
		"visual_proto": vp.info() if vp != null else {},
		"iso_info": ir.info() if ir != null else {},
		"player_pos": [player.pos.x, player.pos.y],
		"partner_pos": [partner.pos.x, partner.pos.y],
		"freeze_t": _freeze,
	}
	if _json != "":
		var f := FileAccess.open(_json, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(ev, "  "))
			f.close()
	quit(0)