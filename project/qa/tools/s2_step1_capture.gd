extends SceneTree
## S2.1 步1 · 实机抓图（窗口模式，非 headless 才出画面）。
## v2 产出（--outdir=<abs>）：
##   s2_step1_panorama_v2.png  三生态全景：oa/mu 真 props 落区，wl 占位
##   s2_step1_closeup_v2.png   近景：真 prop footprint 阻挡 + 青圈 hit_shape 点选分离
##   s2_step1_capture.json      格网/物件/池/hooks 数据与真实/占位标注
## 运行：Godot --path project/godot --rendering-method gl_compatibility --resolution 1280x720 \
##   --script res://qa/tools/s2_step1_capture.gd -- --outdir=<abs dir>

var _outdir: String = ""
var _labels: Array = []
var grid: S2WorldGrid
var objects: S2WorldObjects
var pool: S2ObjectPool
var hooks: S2Hooks
var view: S2WorldView

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--outdir="):
			_outdir = s.substr("--outdir=".length())
	if _outdir == "":
		_outdir = "user://s2_step1_capture"
	DirAccess.make_dir_recursive_absolute(_outdir)
	call_deferred("_run")

func _label(parent: Node, text: String, pos: Vector2, size: int, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	_labels.append(l)

func _clear_labels() -> void:
	for l in _labels:
		if is_instance_valid(l):
			l.free()
	_labels.clear()

func _marker(parent: Node, pos: Vector2, color: Color, name: String) -> Node2D:
	var n := Node2D.new()
	n.name = name
	n.position = pos
	var poly := Polygon2D.new()
	var r := 10.0
	poly.polygon = PackedVector2Array([Vector2(0, -r), Vector2(r, r), Vector2(-r, r)])
	poly.color = color
	n.add_child(poly)
	parent.add_child(n)
	return n

func _shot(name: String) -> Dictionary:
	for i in 4:
		await process_frame
	var img: Image = root.get_texture().get_image()
	var ok := img != null and not img.is_empty()
	var p := _outdir.path_join(name)
	if ok:
		img.save_png(p)
	print("SHOT %s ok=%s size=%s" % [name, str(ok), str(img.get_size()) if ok else "nil"])
	return {"ok": ok, "path": p, "size": [img.get_size().x, img.get_size().y] if ok else []}

func _world_aabb() -> Rect2:
	var min := Vector2(1e9, 1e9)
	var max := Vector2(-1e9, -1e9)
	for c in grid.cols:
		for r in grid.rows:
			var p := grid.world_of_cell(Vector2i(c, r))
			min = min.min(p)
			max = max.max(p)
	return Rect2(min, max - min)

func _first_blocking_real() -> Dictionary:
	for pl in objects.placements:
		if bool(pl["def"].get("blocking", false)) and not bool(pl["def"].get("placeholder", true)):
			return pl
	return objects.placements[0]

func _run() -> void:
	var cfg := S2WorldConfig.new()
	var all := cfg.load_all()
	grid = S2WorldGrid.new()
	grid.setup(all["grid"])
	objects = S2WorldObjects.new()
	objects.setup(all["objects"], grid)
	pool = S2ObjectPool.new()
	pool.configure(all["hooks"])
	hooks = S2Hooks.new()
	hooks.configure(all["hooks"])
	view = S2WorldView.new()
	view.setup(grid, objects, pool)

	var bg := ColorRect.new()
	bg.color = Color(0.09, 0.08, 0.11, 1.0)
	bg.size = Vector2(1280, 720)
	root.add_child(bg)
	var board := Node2D.new()
	root.add_child(board)
	board.add_child(view)

	# 玩家 / 怪占位标记（步6 真动作到件替换；逻辑位先占）
	var anchor := grid.anchor_cell()
	_marker(view, grid.world_of_cell(anchor), Color(0.95, 0.85, 0.4), "PlayerPlaceholder")
	var mu_cell := Vector2i(54, 16)
	if grid.in_bounds(mu_cell.x, mu_cell.y):
		_marker(view, grid.world_of_cell(mu_cell), Color(0.85, 0.4, 0.5), "MonsterPlaceholder")

	# ---- 全景：board 缩放 + 平移把世界包围盒居中到 1280×720 ----
	for i in 12:
		await process_frame
	var aabb := _world_aabb()
	var zoom_x := 1280.0 / aabb.size.x
	var zoom_y := 720.0 / aabb.size.y
	var z := minf(zoom_x, zoom_y) * 0.92
	board.scale = Vector2(z, z)
	board.position = Vector2(640.0, 360.0) - aabb.get_center() * z
	_label(root, "S2.1 步1 v2：oa/mu 真 props 落区（紫环=temp_candidate），wl 占位；三生态地表仍缺，占位色块", Vector2(20, 16), 15, Color(0.96, 0.82, 0.56))
	var shot_pan: Dictionary = await _shot("s2_step1_panorama_v2.png")

	# ---- 近景：聚焦第一个真实 blocking 物件，画点选命中高亮 ----
	_clear_labels()
	var focus_pl: Dictionary = _first_blocking_real()
	var focus_world := grid.world_of_cell(focus_pl["cell"])
	board.scale = Vector2(1.8, 1.8)
	board.position = Vector2(640.0, 360.0) - focus_world * 1.8
	var hl := Polygon2D.new()
	var hr := objects.hit_radius_px(focus_pl["def"])
	hl.polygon = PackedVector2Array([Vector2(hr, 0), Vector2(0, hr), Vector2(-hr, 0), Vector2(0, -hr)])
	hl.color = Color(0.4, 0.9, 1.0, 0.25)
	hl.position = focus_world
	board.add_child(hl)
	var qs := str(focus_pl["def"].get("quality_status", ""))
	_label(root, "近景：真 prop（%s）；青圈=hit_shape 点选命中，与 footprint 阻挡分离" % qs, Vector2(20, 16), 15, Color(0.72, 0.9, 1.0))
	var shot_close: Dictionary = await _shot("s2_step1_closeup_v2.png")

	var od := objects.dump()
	var ev := {
		"grid": grid.dump(),
		"objects": od,
		"pool": pool.stats(),
		"hooks": hooks.snapshot(),
		"placeholders": {
			"ground": "三生态地表 tile 全缺（manifest ground status=missing）；地表由 eco_colors 程序色块占位，ground_tex 空，不冒充真帧",
			"objects": "wl 两件占位方块；oa/mu props 与 oa decals 为 manifest 真件；temp_candidate 件上屏带紫环标注",
			"actors": "Player/Monster 占位三角，步6 真八向到件替换",
		},
		"shots": {"panorama_v2": shot_pan, "closeup_v2": shot_close},
	}
	var jf := FileAccess.open(_outdir.path_join("s2_step1_capture.json"), FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(ev, "  "))
		jf.close()
	view.free()
	quit(0)
