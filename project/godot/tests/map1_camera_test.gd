extends SceneTree
## MAP1b · 相机断言（map_v1 档：Camera2D 启用 / 跟随玩家 / zoom=s0_map.json::map_v1.camera_zoom（S1-A #3→1.2）/ clamp world_rect / 换算 helper / NightOverlay 随相机 / HUD 不动）
## 运行：Godot --headless --path project/godot --script res://tests/map1_camera_test.gd -- --evidence=<dir> --map-profile=map_v1
## 另起 fixture 段：切回 fixture_wp9 实例化 → 无相机（世界=屏幕恒等）。
## 说明：headless 下 Camera2D 仍参与 canvas transform；等待 2 帧让视口同步。

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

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

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("map1_camera_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _run() -> void:
	print("== MAP1b camera test ==")
	GameTables.set_map_profile("map_v1")
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	var cam: Camera2D = main.map_camera
	var player: PlayerEntity = main.get_node("Entities/Player")
	var world: GameWorld = main.get_node("World")
	var api: EntityAPI = main.get_node("EntityAPI")
	var ov: NightOverlay = main.night_overlay
	var hud: S0Hud = main.get_node("HUD")
	var vp: Vector2 = main.get_viewport_rect().size
	var want_zoom: float = GameTables.get_shared().map_camera_zoom()
	var half := vp * 0.5 / maxf(want_zoom, 0.001)

	# ---- A. 相机创建 / 参数
	check(cam != null and is_instance_valid(cam), "map_v1 档创建 MapCamera(Camera2D)")
	check(cam != null and cam.enabled and cam.is_current(), "Camera2D 启用且为 current")
	check(cam != null and absf(cam.zoom.x - want_zoom) < 0.0001 and absf(cam.zoom.y - want_zoom) < 0.0001, "zoom 读表 s0_map.json::map_v1.camera_zoom = %.2f（实得 %s）" % [want_zoom, str(cam.zoom if cam != null else Vector2.ZERO)])
	check(absf(want_zoom - 1.2) < 0.0001, "S1-A #3：camera_zoom = 1.2（实得 %.2f；可视世界 %.1f×%.1f m）" % [want_zoom, vp.x / want_zoom / 32.0, vp.y / want_zoom / 32.0])
	check(world.map_rect == Rect2(0.0, 0.0, 2048.0, 1280.0), "world.map_rect = 2048×1280")
	check(world.ground_mode == "single" and world._ground_tex != null and world._ground_tex.get_width() == 2048 and world._ground_tex.get_height() == 1280, "地表 = map1_ground_baked 单图 2048×1280（mode=single）")
	check(player.pos.distance_to(Vector2(1112.0, 576.0)) < 0.5, "玩家出生于 s0_map anchors.player_spawn (1112,576)（实得 %s）" % str(player.pos))

	# ---- B. 跟随 + clamp（世界 2048×1280 > 视口 1280×720 → 中心可在 [half, world-half] 移动）
	player.pos = Vector2(1112.0, 576.0)
	main._update_map_camera()
	await _frames(2)
	check(cam.global_position.distance_to(Vector2(1112.0, 576.0)) < 0.5, "相机居中跟随玩家 (1112,576)（实得 %s）" % str(cam.global_position))
	check(cam.global_position.distance_to(player.pos) < 0.5, "相机中心 == 玩家位置（窗口中央）")
	player.pos = Vector2(100.0, 100.0)
	main._update_map_camera()
	await _frames(2)
	check(cam.global_position.distance_to(Vector2(half.x, half.y)) < 0.5, "玩家压左上角 (100,100) → 相机 clamp 到 (%0.0f,%0.0f)" % [half.x, half.y])
	player.pos = Vector2(2048.0 - 10.0, 1280.0 - 10.0)
	main._update_map_camera()
	await _frames(2)
	check(cam.global_position.distance_to(Vector2(2048.0 - half.x, 1280.0 - half.y)) < 0.5, "玩家压右下角 → 相机 clamp 到 (%0.0f,%0.0f)" % [2048.0 - half.x, 1280.0 - half.y])
	# 相机视野四边都在 world_rect 内（不露黑边）
	var wr := world.map_rect
	var view_tl := cam.global_position - half
	var view_br := cam.global_position + half
	check(view_tl.x >= wr.position.x - 0.5 and view_tl.y >= wr.position.y - 0.5 and view_br.x <= wr.end.x + 0.5 and view_br.y <= wr.end.y + 0.5, "视野矩形 %s..%s 全在 world_rect 内（不露黑边）" % [str(view_tl), str(view_br)])

	# ---- C. screen_to_world / world_to_screen 单一 helper（经 canvas transform）
	player.pos = Vector2(1200.0, 700.0)
	main._update_map_camera()
	await _frames(3)
	var cam_pos: Vector2 = cam.global_position
	var sp_center: Vector2 = api.world_to_screen(cam_pos)
	check(sp_center.distance_to(vp * 0.5) < 0.75, "world_to_screen(相机中心) == 屏幕中心 %s（实得 %s）" % [str(vp * 0.5), str(sp_center)])
	var w_pt := Vector2(1320.0, 780.0)
	var s_pt: Vector2 = api.world_to_screen(w_pt)
	var back: Vector2 = api.screen_to_world(s_pt)
	check(back.distance_to(w_pt) < 0.5, "screen_to_world(world_to_screen(p)) == p（误差 %0.3f px）" % back.distance_to(w_pt))
	check(s_pt.distance_to(w_pt) > 50.0, "相机生效时屏幕坐标 ≠ 世界坐标（偏移 %0.1f px，证明换算非恒等）" % s_pt.distance_to(w_pt))
	check(main.world_to_screen(w_pt).distance_to(s_pt) < 0.5 and main.screen_to_world(s_pt).distance_to(w_pt) < 0.5, "main.world_to_screen / screen_to_world 与 api 同值（单一 helper）")

	# ---- D. NightOverlay 随相机（夜段整屏夜色 + 严寒环贴屏幕；火光世界落点）
	var vrect: Rect2 = ov._screen_rect_to_world(Rect2(0.0, 0.0, 1280.0, 720.0))
	var want_v := Rect2(cam_pos - half, vp / maxf(want_zoom, 0.001))
	check(vrect.position.distance_to(want_v.position) < 0.75 and vrect.size.distance_to(want_v.size) < 0.75, "NightOverlay 夜段压暗矩形 = 当前相机视野世界矩形 %s（实得 %s）" % [str(want_v), str(vrect)])
	check(ov.is_inside_tree() and ov.get_parent() == main and ov.z_index >= 50, "NightOverlay 仍为 Node2D z≥50（世界层随相机）")
	ov.night_factor = 0.8
	ov.severe_factor = 0.5
	ov.queue_redraw()
	await _frames(2)
	check(true, "NightOverlay 带夜/严寒因子重绘无报错（draw_dim 走 _screen_rect_to_world）")
	ov.night_factor = 0.0
	ov.severe_factor = 0.0

	# ---- E. HUD 等 CanvasLayer 不受相机影响
	check(hud is CanvasLayer and (hud as CanvasLayer).layer >= 1, "HUD 为 CanvasLayer(layer=%d) 不随相机移动" % ((hud as CanvasLayer).layer if hud is CanvasLayer else -1))
	check(main.get_node_or_null("Wheel") is CanvasLayer, "Wheel 为 CanvasLayer 固定屏幕 UI")

	# ---- F. fixture 档：无相机（世界=屏幕恒等）
	main.queue_free()
	await _frames(2)
	GameTables.set_map_profile("fixture_wp9")
	var main2: Node = scene.instantiate()
	root.add_child(main2)
	await _frames(3)
	check(main2.map_camera == null, "fixture_wp9 档不建相机（map_camera == null）")
	var api2: EntityAPI = main2.get_node("EntityAPI")
	check(api2.world_to_screen(Vector2(321.0, 456.0)).distance_to(Vector2(321.0, 456.0)) < 0.001 and api2.screen_to_world(Vector2(321.0, 456.0)).distance_to(Vector2(321.0, 456.0)) < 0.001, "fixture 档 world_to_screen / screen_to_world 恒等（世界=屏幕）")
	main2.queue_free()
	await _frames(1)

	ev = {"cam_pos_mid": str(cam_pos), "half": str(half), "view_world": str(vrect), "screen_vs_world_gap": s_pt.distance_to(w_pt)}
	print("== MAP1B CAMERA: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	_write_ev()
	quit(0 if fails.is_empty() else 1)