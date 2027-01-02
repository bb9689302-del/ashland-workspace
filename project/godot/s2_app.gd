extends Node2D
## S2.1 新主壳：世界舞台 + 相机 + API 配置 + 搭子状态 + 全新 UI Shell。
## --script 下也可实例化，不依赖 legacy main.gd。数值/文案全部来自 config。

var stage: S2WorldStage
var camera: Camera2D
var api_cfg: S2ApiConfig
var companion: S2CompanionState
var shell: S2UiShell
var _save: SaveManager
var _tokens: S2UiTokens

func _ready() -> void:
	_tokens = S2UiTokens.new()
	_window_title()
	call_deferred("_window_fit")
	_setup_world()
	_setup_camera()
	_setup_state()
	_setup_shell()
	_connect_signals()
	Engine.max_fps = _tokens.app_int("render.max_fps", 60)

func _window_fit() -> void:
	var win: Dictionary = _tokens.app_dict("window")
	if win.is_empty():
		return
	var fit := bool(win.get("fit_to_screen", true))
	var has_arg := false
	for a in OS.get_cmdline_user_args():
		if String(a) == "--no-window-fit":
			has_arg = true
	var in_script := OS.get_cmdline_args().has("--script")
	if not fit or has_arg or in_script:
		return
	var vw := int(win.get("w", 1280))
	var vh := int(win.get("h", 720))
	var min_w := int(win.get("min_w", 1152))
	var min_h := int(win.get("min_h", 648))
	var usable := DisplayServer.screen_get_usable_rect(0)
	var tw := mini(vw, usable.size.x)
	var th := mini(vh, usable.size.y)
	tw = maxi(tw, min_w)
	th = maxi(th, min_h)
	var win_node := get_window()
	win_node.size = Vector2i(tw, th)
	win_node.position = Vector2i((usable.size.x - tw) / 2, (usable.size.y - th) / 2)

func _config_dir() -> String:
	return ProcManager.default_project_dir().path_join("config")

func _window_title() -> void:
	get_window().title = str(_tokens.app_raw("window_title"))

func _setup_world() -> void:
	stage = S2WorldStage.new()
	add_child(stage)

func _setup_camera() -> void:
	camera = Camera2D.new()
	camera.position = stage.focus_world_pos()
	var cam: Dictionary = _tokens.app_dict("camera")
	camera.zoom = Vector2(float(cam.get("zoom", 1.0)), float(cam.get("zoom", 1.0)))
	add_child(camera)

func _setup_state() -> void:
	_save = SaveManager.new()
	_save.load_from_disk()
	api_cfg = S2ApiConfig.new()
	add_child(api_cfg)
	companion = S2CompanionState.new()
	companion.configure(_config_dir(), _save, _tokens)

func _setup_shell() -> void:
	shell = S2UiShell.new()
	shell.setup(self, api_cfg, companion)
	add_child(shell)
	shell.show_title()

func _connect_signals() -> void:
	shell.start_game.connect(func():
		hud().set_game_active(true)
		hud().refresh_identity(companion.get_state())
	)
	shell.persona_saved.connect(func(state: Dictionary):
		hud().refresh_identity(state)
	)
	shell.tuning_param_changed.connect(_on_tuning_param)
	shell.apply_requested.connect(func(): rebuild_world(); hud().set_hint(_tokens.txt("hud.hint_tuning")))
	shell.reset_all.connect(func(): rebuild_world(); _reset_live_values())

func hud() -> S2Hud:
	return shell.hud_node()

func _on_tuning_param(key: String, value: float, apply: String) -> void:
	match apply:
		"live_camera":
			if key == "s2_app.camera.zoom":
				_set_zoom(value)
			elif key == "s2_app.camera.pan_speed":
				pass
		"live_engine":
			if key == "s2_app.render.max_fps":
				Engine.max_fps = int(value)

func _reset_live_values() -> void:
	var cam: Dictionary = _tokens.app_dict("camera")
	camera.zoom = Vector2(float(cam.get("zoom", 1.0)), float(cam.get("zoom", 1.0)))
	Engine.max_fps = _tokens.app_int("render.max_fps", 60)

func _set_zoom(z: float) -> void:
	var cam: Dictionary = _tokens.app_dict("camera")
	var zmin := float(cam.get("zoom_min", 0.4))
	var zmax := float(cam.get("zoom_max", 2.4))
	var zc := clampf(z, zmin, zmax)
	camera.zoom = Vector2(zc, zc)

func _process(delta: float) -> void:
	if camera == null:
		return
	var cam: Dictionary = _tokens.app_dict("camera")
	var speed := float(cam.get("pan_speed", 320.0))
	var dir := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	camera.position += dir * speed * delta / maxf(camera.zoom.x, 0.01)

func _input(event: InputEvent) -> void:
	if camera == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var cam: Dictionary = _tokens.app_dict("camera")
		var step := float(cam.get("zoom_step", 0.1))
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_set_zoom(camera.zoom.x + step)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_set_zoom(camera.zoom.x - step)

func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed:
		return
	var kc := OS.find_keycode_from_string(_tokens.app_str("tuning.keycode", "F9"))
	if event.keycode == kc:
		shell.tuning_node().toggle_panel()
	elif event.keycode == KEY_ESCAPE:
		shell.handle_escape()

# ---- 公开方法（供测试/抓图）----
func open_page(id: String) -> void:
	shell.open_page(id)

func close_page() -> void:
	shell.close_page()

func start_game() -> void:
	shell.begin_game()

func back_to_title() -> void:
	shell.show_title()

func rebuild_world() -> void:
	stage.rebuild()
	camera.position = stage.focus_world_pos()

func ui_shell() -> S2UiShell:
	return shell

func stage_node() -> S2WorldStage:
	return stage

func api_config() -> S2ApiConfig:
	return api_cfg

func companion_state() -> S2CompanionState:
	return companion

func get_app_state() -> Dictionary:
	return {
		"shell": shell.get_state(),
		"stage": stage.stats(),
		"engine_max_fps": Engine.max_fps,
		"camera_zoom": camera.zoom.x if camera != null else 0.0,
	}
