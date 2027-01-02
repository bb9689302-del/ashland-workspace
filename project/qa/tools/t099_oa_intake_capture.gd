extends SceneTree
## T-099 OA 新增美术入库实拍（窗口模式；headless 无画面）
## 产出（--outdir=<abs>）：
##   t099_oa_intake_world.png      OA 新件区全屏 1280x720（相机对准 oa 高脚屋/桥/泵房簇）
##   t099_oa_intake_closeup_1.png  近景 zoom1.8：高脚屋簇
##   t099_oa_intake_closeup_2.png  近景 zoom1.8：桥/围栏/墙段簇
##   t099_oa_intake_capture.json   证据（物件数/proxies/decals/相机位置/各件贴图状态）
## 说明：MU 件在 scope 外（x≥2688），本工具不上屏截 MU；仅数据断言见 s2_intake_assets_test.gd。
## 运行：
##   Godot --path project/godot --rendering-method gl_compatibility --resolution 1280x720 \
##     --script <abs>/t099_oa_intake_capture.gd -- --outdir=<abs dir>

const IsoViewScript = preload("res://systems/iso_view.gd")

var _outdir: String = ""

## OA 新件锚点（逻辑 px；ppm=32）：两簇
const CAM_FULL := Vector2(1450, 300)
const CAM_CLOSE1 := Vector2(1280, 224)
const CAM_CLOSE2 := Vector2(1600, 368)

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--outdir="):
			_outdir = s.substr("--outdir=".length())
	if _outdir == "":
		_outdir = "user://t099_capture"
	DirAccess.make_dir_recursive_absolute(_outdir)
	call_deferred("_run")

func _shot(name: String) -> Dictionary:
	await process_frame
	var img: Image = root.get_texture().get_image()
	var ok := img != null and not img.is_empty()
	var p := _outdir.path_join(name)
	if ok:
		img.save_png(p)
	print("SHOT %s ok=%s size=%s" % [name, str(ok), str(img.get_size()) if ok else "nil"])
	return {"ok": ok, "path": p, "size": [img.get_size().x, img.get_size().y] if ok else []}

func _center_at(main: Node, world: GameWorld, pt: Vector2, zoom: Vector2) -> void:
	main.player.pos = pt
	main.player.global_position = pt
	main.partner.pos = pt
	main.partner.global_position = pt
	var cam: Camera2D = main.map_camera
	if cam != null:
		cam.zoom = zoom
	main._update_map_camera()
	for i in 6:
		await process_frame

func _run() -> void:
	GameTables.set_map_profile("map2_v1")
	IsoViewScript.reload_config()
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 16:
		await process_frame
	var world: GameWorld = main.get_node("World")
	var api: EntityAPI = main.get_node("EntityAPI")
	var ir: Node = main.iso_render

	var ev := {"task": "T-099 OA intake capture", "shots": {}}

	# 全屏 OA 簇
	await _center_at(main, world, CAM_FULL, Vector2(1.0, 1.0))
	ev["shots"]["world"] = await _shot("t099_oa_intake_world.png")
	# 近景 1：高脚屋簇
	await _center_at(main, world, CAM_CLOSE1, Vector2(1.8, 1.8))
	ev["shots"]["closeup_1"] = await _shot("t099_oa_intake_closeup_1.png")
	# 近景 2：桥/墙/围栏簇
	await _center_at(main, world, CAM_CLOSE2, Vector2(1.8, 1.8))
	ev["shots"]["closeup_2"] = await _shot("t099_oa_intake_closeup_2.png")

	if ir != null:
		var info: Dictionary = ir.info()
		ev["iso"] = {
			"proxies": int(info.get("proxies", 0)),
			"decals": ir.decals.get_child_count() if ir.decals != null else 0,
			"scope_entities": int(info.get("scope_entities", 0)),
			"scope_proxied": int(info.get("scope_proxied", 0)),
		}
	var rec: Array = world.props_spawn_log
	var spawned := 0
	var solid := 0
	var new_pos: Array = []
	var NEW := ["oa_stilt_house_intact","oa_unfinished_frame_stilt","oa_damaged_bunker_stilt","oa_overgrown_pod_house",
		"oa_steel_truss_walkway","oa_concrete_highway_bridge","oa_rusty_ramp_bridge","oa_ruined_pump_pipe_building",
		"oa_crane_work_boat","oa_rock_cliff_broken_rails","oa_succulent_banyan_tree","oa_vine_wall_segment",
		"oa_vine_chainlink_fence","oa_pipe_root_bundle","oa_low_stone_wall","oa_battery_rack_intact"]
	for e in rec:
		if String(e.get("op", "")) == "spawn":
			spawned += 1
			if bool(e.get("blocking", false)):
				solid += 1
			var eid := String(e.get("id", ""))
			if NEW.has(eid):
				var p := Vector2(float(e["pos"][0]), float(e["pos"][1]))
				new_pos.append({"id": eid, "pos": [p.x, p.y], "screen": [api.world_to_screen(p).x, api.world_to_screen(p).y]})
	ev["props"] = {"spawned": spawned, "blocking": solid, "log_total": rec.size(), "new_pos": new_pos}
	var cam: Camera2D = main.map_camera
	ev["camera"] = {"pos": [cam.global_position.x, cam.global_position.y] if cam != null else []}

	var jf := FileAccess.open(_outdir.path_join("t099_oa_intake_capture.json"), FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(ev, "  "))
		jf.close()
	quit(0)
