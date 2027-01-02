extends SceneTree
## T-093 E1 取证：真实主场景（main.tscn + map2_v1）在 2:1 等距渲染壳下的出生点一屏实拍
## 运行（窗口模式，真实渲染；headless 取不到画面）：
##   Godot --path project/godot --rendering-method gl_compatibility --resolution 1280x720 \
##     --script <abs path>/e1_iso_capture.gd -- --out=<abs png> [--json=<abs json>]
## 说明：--script 模式下 autoload（FXKit 等）不实例化属既有口径；地表为临时 flat atlas（temp_pipeline_only）。

const IsoView := preload("res://systems/iso_view.gd")

var _out: String = ""
var _json: String = ""

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--out="):
			_out = s.substr("--out=".length())
		elif s.begins_with("--json="):
			_json = s.substr("--json=".length())
	call_deferred("_run")

func _run() -> void:
	GameTables.set_map_profile("map2_v1")
	IsoView.reload_config()
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 14:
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
	for i in 4:
		await process_frame

	var img: Image = root.get_texture().get_image()
	var ok := img != null and not img.is_empty()
	if ok and _out != "":
		img.save_png(_out)
	print("SHOT ok=%s size=%s out=%s" % [str(ok), str(img.get_size()) if ok else "nil", _out])

	# 近景（zoom 1.8）：看脚底锚点 / Y-Sort / 文字层 / 比例（tile_w 48 : 角色可见高 ≈37）
	var cam: Camera2D = main.map_camera
	var shot2_ok := false
	if cam != null:
		cam.zoom = Vector2(1.8, 1.8)
		main._update_map_camera()
		for i in 6:
			await process_frame
		var img2: Image = root.get_texture().get_image()
		shot2_ok = img2 != null and not img2.is_empty()
		if shot2_ok and _out != "":
			img2.save_png(_out.replace(".png", "_closeup.png"))
		print("SHOT2 ok=%s size=%s" % [str(shot2_ok), str(img2.get_size()) if shot2_ok else "nil"])
		cam.zoom = Vector2(1.2, 1.2)
		main._update_map_camera()

	var ir: Node = main.iso_render
	var api: EntityAPI = main.get_node("EntityAPI")
	var info: Dictionary = ir.info() if ir != null else {}
	var pp: Node2D = ir.proxy_of(player) if ir != null else null
	var ptp: Node2D = ir.proxy_of(partner) if ir != null else null
	var vp_size: Vector2 = Vector2(root.size.x, root.size.y)
	var ev := {
		"task": "T-093 E1 iso capture",
		"shot_ok": ok,
		"shot_closeup_ok": shot2_ok,
		"out": _out,
		"image_size": [img.get_size().x, img.get_size().y] if ok else [],
		"viewport": [vp_size.x, vp_size.y],
		"iso_render": info,
		"camera": {"pos": [cam.global_position.x, cam.global_position.y] if cam != null else [], "zoom": [cam.zoom.x, cam.zoom.y] if cam != null else []},
		"player_logic": [player.pos.x, player.pos.y],
		"player_iso": [pp.position.x, pp.position.y] if pp != null else [],
		"partner_logic": [partner.pos.x, partner.pos.y],
		"partner_iso": [ptp.position.x, ptp.position.y] if ptp != null else [],
		"world_to_screen_player": [api.world_to_screen(player.pos).x, api.world_to_screen(player.pos).y],
		"screen_center_to_world": [api.screen_to_world(vp_size * 0.5).x, api.screen_to_world(vp_size * 0.5).y],
	}
	if _json != "":
		var f := FileAccess.open(_json, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(ev, "  "))
	quit(0)