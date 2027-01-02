extends SceneTree
## S2.1 UI 实拍：实例化 s2_app，逐页单进程出图（本机关 Intel 显卡同进程多帧回读会冻结，故每页单独起进程）。
## 运行：godot --resolution 1280x720 --path <root> --script res://qa/tools/s2_ui_capture.gd -- --outdir=<gate> --page=<id> --shot=<name>
## --page=summary 汇总各页 state 写 s2_ui_capture.json。

var app: Node2D = null
var outdir: String = ""
var page: String = "title"
var shot_name: String = ""

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--outdir="):
			outdir = s.substr("--outdir=".length())
		elif s.begins_with("--page="):
			page = s.substr("--page=".length())
		elif s.begins_with("--shot="):
			shot_name = s.substr("--shot=".length())
	call_deferred("_run")

func _wait_frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _shot(name: String) -> Dictionary:
	await process_frame
	RenderingServer.force_draw()
	await RenderingServer.frame_post_draw
	await _wait(120)
	var img := root.get_texture().get_image()
	var p := outdir.path_join(name + ".png")
	img.save_png(p)
	return {"ok": true, "size": [img.get_width(), img.get_height()], "path": p}

func _hud_bars_record(hud: S2Hud) -> Dictionary:
	var out: Dictionary = {}
	var total := 0
	var bars: Dictionary = hud.get_bars()
	for block_name in bars.keys():
		var block: Dictionary = bars[block_name]
		var keys: Array = block.keys()
		out[str(block_name)] = keys
		total += keys.size()
	out["_count"] = total
	return out

func _fit_checks(node: Node) -> Dictionary:
	var vw := 1280
	var vh := 720
	var vp := Rect2(0, 0, vw, vh)
	var bad: Array = []
	_collect_oob(node, vp, bad)
	return {"ok": bad.is_empty(), "out_of_bounds": bad, "viewport": [vw, vh]}

func _collect_oob(node: Node, vp: Rect2, bad: Array) -> void:
	if node == null:
		return
	for c in node.get_children():
		if c is Control and not (c as Control).visible:
			continue
		if c is Control:
			var r: Rect2 = (c as Control).get_global_rect()
			if r.size.x > 0 and r.size.y > 0:
				if r.position.x < -2 or r.position.y < -2 or r.end.x > vp.size.x + 2 or r.end.y > vp.size.y + 2:
					bad.append(str(c.name) + "@" + str(r))
		if not (c is ScrollContainer):
			_collect_oob(c, vp, bad)

func _navigate() -> void:
	var shell: S2UiShell = app.ui_shell()
	match page:
		"hud":
			shell.begin_game()
			_wait_frames(8)
		"pause":
			shell.begin_game()
			_wait_frames(4)
			shell.open_page("pause")
			_wait_frames(6)
		"api":
			shell.begin_game()
			_wait_frames(4)
			shell.open_page("api")
			_wait_frames(6)
		"persona":
			shell.open_page("persona")
			_wait_frames(6)
			var persona := shell.router.page("persona")
			if persona != null:
				persona._sel_persona = "persona_sunyou"
				persona._sel_skin = "scout"
				persona._rebuild_persona_highlight()
				persona._rebuild_skin_highlight()
				persona._refresh_preview()
				_wait_frames(3)
		"tuning":
			shell.begin_game()
			_wait_frames(4)
			var tuning: S2TuningOverlay = shell.tuning_node()
			tuning.set_debug_visible(true)
			tuning.open_panel()
			_wait_frames(6)
		"tuning_regen":
			shell.begin_game()
			_wait_frames(4)
			var tuning2: S2TuningOverlay = shell.tuning_node()
			tuning2.set_debug_visible(true)
			tuning2.open_panel()
			tuning2.set_param_value("s2_world_grid.seed", 777777.0)
			tuning2.set_param_value("s2_world_grid.cols", 40.0)
			app.rebuild_world()
			_wait_frames(8)
		"toast":
			shell.begin_game()
			_wait_frames(4)
			var comp: S2CompanionState = app.companion_state()
			comp.set_persona("persona_sunyou")
			comp.set_skin("scout")
			var state: Dictionary = comp.confirm_selection()
			var toks := S2UiTokens.new()
			shell.persona_saved.emit(state)
			shell.toast(toks.txt("persona.saved_toast"))
			shell.hud_node().refresh_identity(state)
			_wait_frames(20)
		_:
			_wait_frames(8)

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(outdir)
	if page == "summary":
		_write_summary()
		quit(0)
		return
	var scene: PackedScene = load("res://scenes/s2_app.tscn")
	app = scene.instantiate()
	root.add_child(app)
	_wait_frames(8)
	# 每次拍图前回到真源默认态（清 user:// 覆写），保证非 regen 图为默认世界
	TuningOverrides.reset_all()
	app.rebuild_world()
	_wait_frames(4)
	await _navigate()
	if shot_name == "":
		shot_name = "ui_" + page
	var rec := await _shot(shot_name)
	var shell: S2UiShell = app.ui_shell()
	var fit_node: Node = shell.router.page(page)
	if fit_node == null:
		fit_node = shell.hud_node() if page == "hud" else shell.tuning_node()
	var stage_stats: Dictionary = app.stage_node().stats()
	var summary := {
		"page": page,
		"shot": rec,
		"stack": shell.router.stack_ids(),
		"hud_bars": _hud_bars_record(shell.hud_node()),
		"fit_checks": _fit_checks(fit_node if fit_node != null else app),
		"stage_summary": {
			"seed": stage_stats.get("grid", {}).get("seed", 0),
			"cols": stage_stats.get("grid", {}).get("cols", 0),
			"rows": stage_stats.get("grid", {}).get("rows", 0),
			"eco": stage_stats.get("grid", {}).get("eco_counts", {}),
			"walk": stage_stats.get("grid", {}).get("walk_counts", {}),
			"pool": stage_stats.get("pool", {}),
		},
		"overrides": TuningOverrides.get_shared().overrides.duplicate(),
		"applied": stage_stats.get("overrides_applied", []),
	}
	var f := FileAccess.open(outdir.path_join(shot_name + ".state.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(summary, "  "))
		f.close()
	print("== capture page: " + page + " ==")
	quit(0)

func _write_summary() -> void:
	var tex_loaded := 0
	var man_path := ProjectSettings.globalize_path("res://assets/ui_s2/kit_manifest.json")
	if FileAccess.file_exists(man_path):
		var man: Variant = JSON.parse_string(FileAccess.get_file_as_string(man_path))
		if typeof(man) == TYPE_DICTIONARY:
			for a in man.get("assets", []):
				if ResourceLoader.exists("res://assets/ui_s2/" + str(a.get("name", ""))):
					tex_loaded += 1
	var shots: Dictionary = {}
	var dir := DirAccess.open(outdir)
	if dir != null:
		dir.list_dir_begin()
		var fn := dir.get_next()
		while fn != "":
			if fn.ends_with(".state.json"):
				var st: Variant = JSON.parse_string(FileAccess.get_file_as_string(outdir.path_join(fn)))
				if typeof(st) == TYPE_DICTIONARY:
					var nm := fn.trim_suffix(".state.json")
					shots[nm] = st
			fn = dir.get_next()
		dir.list_dir_end()
	var out := {"shots": shots, "texture_loaded": tex_loaded}
	var f := FileAccess.open(outdir.path_join("s2_ui_capture.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(out, "  "))
		f.close()
	print("== summary written, shots=%d ==" % shots.size())
