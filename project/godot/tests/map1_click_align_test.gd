extends SceneTree
## MAP1b · 点击对齐断言（相机生效时：世界点 → world_to_screen → 注入真键鼠 → InputMap._update_cursor 唯一入口 → 命中同一 id / 同一点）
## 运行：Godot --headless --path project/godot --script res://tests/map1_click_align_test.gd -- --evidence=<dir> --map-profile=map_v1
## 覆盖：① 实体拾取 3 类（巨伞孢塔 tree / 草 / 地面物资）屏幕点击 → hovered_id 与 command.target == 同 id；
##       ② 相机移动后同一实体屏幕坐标变化、再点仍命中同 id；③ 点地 move_to：屏幕 → 世界落点 == 目标世界点（落 walkable）；
##       ④ 点到湖面（blocked）→ 落点被 clamp 到最近可走点（非湖心）；⑤ cursor_pos 全程 == screen_to_world(屏幕点)。

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

var main: Node = null
var api: EntityAPI = null
var il: InputMapLayer = null
var player: PlayerEntity = null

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

func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func _mouse_move(screen_p: Vector2) -> void:
	var wp := _win(screen_p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(2)

func _mouse_click(screen_p: Vector2, btn: int = MOUSE_BUTTON_LEFT) -> void:
	var wp := _win(screen_p)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	Input.parse_input_event(mm)
	Input.flush_buffered_events()
	await _frames(1)
	var down := InputEventMouseButton.new()
	down.button_index = btn
	down.pressed = true
	down.position = wp
	down.global_position = wp
	Input.parse_input_event(down)
	Input.flush_buffered_events()
	await _frames(1)
	var up := InputEventMouseButton.new()
	up.button_index = btn
	up.pressed = false
	up.position = wp
	up.global_position = wp
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	await _frames(2)

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("map1_click_align_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _find_land_near(center: Vector2, min_px: float, max_px: float) -> Vector2:
	var r := GameTables.get_shared().map_rect()
	var best := Vector2.INF
	var best_d := INF
	for iy in range(-40, 41):
		for ix in range(-40, 41):
			var p := center + Vector2(float(ix), float(iy)) * 8.0
			if not r.has_point(p):
				continue
			var d := p.distance_to(center)
			if d < min_px or d > max_px or d >= best_d:
				continue
			if api.walk_status_at(p) == EntityAPI.WALK_LAND:
				best = p
				best_d = d
	return best

func _run() -> void:
	print("== MAP1b click align test ==")
	GameTables.set_map_profile("map_v1")
	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	api = main.get_node("EntityAPI")
	il = main.get_node("InputLayer")
	player = main.get_node("Entities/Player")
	var cam: Camera2D = main.map_camera
	check(cam != null and cam.is_current(), "map_v1 档相机已生效")

	# ---- 选 3 类目标实体：资源（巨伞孢塔）+ 资源（草）+ 地面物资
	var tree: Entity = api.get_entity("tree_01") if api.has_method("get_entity") else null
	if tree == null:
		for e in api.all():
			if e.entity_kind == "resource" and e.id.begins_with("tree_"):
				tree = e
				break
	var grass: Entity = null
	for e in api.all():
		if e.entity_kind == "resource" and e.id.begins_with("grass_"):
			grass = e
			break
	var item: Entity = null
	for e in api.all():
		if e.entity_kind == "item" or (e.id.begins_with("item_")):
			item = e
			break
	check(tree != null and grass != null and item != null, "地图撒点已生成目标实体：%s / %s / %s" % [str(tree.id if tree != null else "null"), str(grass.id if grass != null else "null"), str(item.id if item != null else "null")])

	# ---- A. 屏幕点击命中同 id（相机居中玩家 1112,576）
	var targets: Array = [tree, grass, item]
	var ok_a := true
	var rows: Array = []
	for e in targets:
		if e == null:
			continue
		var w: Vector2 = e.pos
		var s: Vector2 = main.world_to_screen(w)
		var is_off := s.distance_to(w) > 20.0
		await _mouse_move(s)
		var cur_ok: bool = il.cursor_pos.distance_to(w) < 1.0
		var hov: String = il.hovered_id
		await _mouse_click(s)
		var cmd: Dictionary = il.get_last_command()
		var hit: bool = String(cmd.get("target", "")) == e.id
		rows.append({"id": e.id, "world": str(w), "screen": str(s), "offset_px": snappedf(s.distance_to(w), 0.1), "hovered": hov, "cmd_target": String(cmd.get("target", "")), "cursor_err_px": snappedf(il.cursor_pos.distance_to(w), 0.01), "screen_off": is_off, "cur_ok": cur_ok, "hit": hit})
		if not (is_off and cur_ok and hov == e.id and hit):
			ok_a = false
		# 取消选中避免干扰下一个
		il._on_cancel()
		await _frames(1)
	check(ok_a, "世界点→屏幕→注入点击：3 类实体 hovered_id 与 command.target 均命中同一 id（且屏幕≠世界，证明换算生效）")
	for r in rows:
		print("    [row] " + JSON.stringify(r))

	# ---- B. 相机移动后（玩家到 1500,820），同一实体屏幕坐标变化、再点仍命中同 id
	player.pos = Vector2(1500.0, 820.0)
	main._update_map_camera()
	await _frames(3)
	var s1: Vector2 = main.world_to_screen(tree.pos)
	player.pos = Vector2(1112.0, 576.0)
	main._update_map_camera()
	await _frames(3)
	var s0: Vector2 = main.world_to_screen(tree.pos)
	player.pos = Vector2(1500.0, 820.0)
	main._update_map_camera()
	await _frames(3)
	var s2: Vector2 = main.world_to_screen(tree.pos)
	check(s2.distance_to(s0) > 20.0 and s1.distance_to(s2) < 1.0, "相机跟随玩家移动后 %s 屏幕坐标随之变化（%s → %s，偏移 %0.1f px）" % [tree.id, str(s0), str(s2), s2.distance_to(s0)])
	await _mouse_move(s2)
	var hov2: String = il.hovered_id
	await _mouse_click(s2)
	var cmd2: Dictionary = il.get_last_command()
	check(hov2 == tree.id and String(cmd2.get("target", "")) == tree.id, "相机移动后按新屏幕坐标再点 %s → hovered / target 仍同 id（实得 %s / %s）" % [tree.id, hov2, String(cmd2.get("target", ""))])
	il._on_cancel()
	await _frames(1)

	# ---- C. 点地 move_to：屏幕坐标 → 世界落点 == 目标世界点（walkable）
	player.pos = Vector2(1112.0, 700.0)
	main._update_map_camera()
	await _frames(3)
	var gp := _find_land_near(player.pos, 120.0, 260.0)
	check(gp != Vector2.INF, "找到可走点地目标 %s（距玩家 %0.1f m）" % [str(gp), (gp.distance_to(player.pos) / 32.0) if gp != Vector2.INF else 0.0])
	var gs: Vector2 = main.world_to_screen(gp)
	await _mouse_move(gs)
	var cur_g: Vector2 = il.cursor_pos
	await _mouse_click(gs)
	var cmdg: Dictionary = il.get_last_command()
	check(cur_g.distance_to(gp) < 1.0, "点地：cursor_pos(%s) == screen_to_world(屏幕点)（误差 %0.2f px；屏幕点 %s）" % [str(cur_g), cur_g.distance_to(gp), str(gs)])
	check(String(cmdg.get("kind", "")) == "move_to" and String(cmdg.get("target", "")) == "" and player.has_move_target() and player._move_target.distance_to(gp) < 1.5, "点地：move_to 落点 == 世界点（实得 %s，目标 %s）" % [str(player._move_target), str(gp)])
	check(gs.distance_to(gp) > 20.0, "点地屏幕坐标与世界坐标偏移 %0.1f px（非恒等，经过相机换算）" % gs.distance_to(gp))

	# ---- D. 点湖面（blocked）→ 落点 clamp 到最近可走点（不穿水）
	var lake := Vector2(559.0, 838.0)
	check(api.walk_status_at(lake) == EntityAPI.WALK_BLOCKED, "湖心 (559,838) walkmask = blocked")
	var ls: Vector2 = main.world_to_screen(lake)
	await _mouse_move(ls)
	var cur_l: Vector2 = il.cursor_pos
	await _mouse_click(ls)
	var cmdl: Dictionary = il.get_last_command()
	var landed: Vector2 = player._move_target
	check(cur_l.distance_to(lake) < 1.0, "点湖面：cursor_pos 仍是真实世界点 %s（误差 %0.2f px）" % [str(cur_l), cur_l.distance_to(lake)])
	check(String(cmdl.get("kind", "")) == "move_to" and api.is_walkable(landed) and landed.distance_to(lake) > 10.0, "点湖面：move_to 落点 %s 为可走格（离湖心 %0.1f px，不落 blocked）" % [str(landed), landed.distance_to(lake)])

	# ---- E. 全局：input_map._update_cursor 是唯一换算入口（静态）
	var im_src := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://systems/input_map.gd"))
	check(im_src.find("cursor_pos = api.screen_to_world(p)") >= 0 and im_src.count("screen_to_world(") == 1, "input_map：仅 _update_cursor 一处 screen_to_world 调用（单一入口）")
	var main_src := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://main.gd"))
	check(main_src.find("GameTables.map_profile_name() == GameTables.MAP_PROFILE_V1") >= 0, "main：仅 map_v1 档建相机/设锚点")

	ev = {"rows": rows, "ground_world": str(gp), "ground_screen": str(gs), "lake_landed": str(landed)}
	print("== MAP1B CLICK ALIGN: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	_write_ev()
	main.queue_free()
	await _frames(1)
	quit(0 if fails.is_empty() else 1)