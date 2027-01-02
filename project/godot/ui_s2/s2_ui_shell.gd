class_name S2UiShell
extends CanvasLayer
## S2.1 全新 UI 装配层：ScreenHost / HudLayer / OverlayHost / TuningLayer / ToastLayer。
## 路由单页+overlay 栈；Esc 统一语义：弹栈 → 局内开 pause → 关调参抽屉。

signal start_game
signal persona_saved(state: Dictionary)
signal tuning_param_changed(key: String, value: float, apply: String)
signal apply_requested
signal reset_all
signal menu_requested

var tokens: S2UiTokens
var kit: S2UiKit
var router: S2UiRouter
var app: Node2D
var api_cfg: Node
var companion: S2CompanionState

var screen_host: Control
var hud_layer: Control
var overlay_host: Control
var tuning_layer: Control
var toast_layer: Control
var hud: S2Hud
var tuning: S2TuningOverlay
var dim: ColorRect

var _in_game: bool = false
var _toast_timers: Array = []

func setup(p_app: Node2D, p_api: Node, p_companion: S2CompanionState) -> void:
	app = p_app
	api_cfg = p_api
	companion = p_companion
	tokens = S2UiTokens.new()
	kit = S2UiKit.new(tokens)
	router = S2UiRouter.new(tokens)

	screen_host = Control.new()
	screen_host.name = "ScreenHost"
	screen_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_layer = Control.new()
	hud_layer.name = "HudLayer"
	hud_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay_host = Control.new()
	overlay_host.name = "OverlayHost"
	overlay_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim = ColorRect.new()
	dim.name = "OverlayDim"
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = tokens.col("overlay_dim")
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.visible = false
	tuning_layer = Control.new()
	tuning_layer.name = "TuningLayer"
	tuning_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	toast_layer = Control.new()
	toast_layer.name = "ToastLayer"
	toast_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(screen_host)
	add_child(hud_layer)
	add_child(overlay_host)
	add_child(tuning_layer)
	add_child(toast_layer)

	hud = S2Hud.new()
	hud.setup(kit, tokens, self)
	hud_layer.add_child(hud)
	hud.menu_requested.connect(_on_menu_requested)

	tuning = S2TuningOverlay.new()
	tuning.setup(kit, tokens, self)
	tuning_layer.add_child(tuning)
	tuning.param_changed.connect(_on_tuning_param)
	tuning.apply_requested.connect(func(): apply_requested.emit())
	tuning.reset_all.connect(func(): reset_all.emit())

	router.page_opened.connect(_on_page_opened)
	router.page_closed.connect(_on_page_closed)

func show_title() -> void:
	close_all()
	_in_game = false
	hud.set_game_active(false)
	if app != null and app.stage_node() != null:
		app.stage_node().set_markers_visible(false)
	_open_router_page(tokens.start_screen())

func begin_game() -> void:
	_in_game = true
	close_all()
	_clear_host(screen_host)
	router.clear_screen()
	if app != null and app.stage_node() != null:
		app.stage_node().set_markers_visible(true)
	hud.set_game_active(true)
	start_game.emit()

func open_page(id: String, params: Dictionary = {}) -> void:
	var page := _open_router_page(id, params)
	if page != null and page.has_method("on_enter"):
		page.on_enter(params)

func close_page() -> void:
	var id := router.close()
	if id != "":
		_remove_page(id)
	_refresh_dim()

func close_all() -> void:
	for id in router.stack_ids().duplicate():
		if router.current_screen() != id:
			router.close(id)
	_clear_host(overlay_host)
	_refresh_dim()

func _refresh_dim() -> void:
	if dim != null:
		dim.visible = not router.top_id().is_empty()

func toast(text: String) -> void:
	var t := kit.toast(text)
	var tw := tokens.theme_int("pages.toast.panel_w", 360)
	var th := tokens.theme_int("pages.toast.height", 40)
	var vw := tokens.theme_int("pages.viewport.w", 1280)
	var vh := tokens.theme_int("pages.viewport.h", 720)
	t.set_anchors_preset(Control.PRESET_TOP_LEFT)
	t.custom_minimum_size = Vector2(tw, th)
	t.position = Vector2((vw - tw) / 2.0, vh - 120)
	toast_layer.add_child(t)
	var timer := get_tree().create_timer(tokens.dur("toast"))
	timer.timeout.connect(func():
		if is_instance_valid(t):
			t.queue_free()
	)
	_toast_timers.append(timer)

func handle_escape() -> void:
	if not router.top_id().is_empty():
		close_page()
		return
	if tuning.is_panel_open():
		tuning.close_panel()
		return
	if _in_game:
		open_page("pause")

func _open_router_page(id: String, params: Dictionary = {}) -> Control:
	var page := router.open(id, params)
	if page == null:
		return null
	var def := router.screen_def(id)
	var host: Control = overlay_host if String(def.get("kind", "")) == "overlay" else screen_host
	host.add_child(page)
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.size = host.size
	if page.has_method("setup"):
		page.setup(kit, tokens, self, id)
	if page.has_method("build"):
		page.build()
	_refresh_dim()
	return page

func _on_page_opened(id: String) -> void:
	pass

func _on_page_closed(id: String) -> void:
	_remove_page(id)

func _remove_page(id: String) -> void:
	for host in [overlay_host, screen_host]:
		for c in host.get_children():
			if c.get_meta("screen_id", "") == id:
				c.queue_free()

func _clear_host(host: Control) -> void:
	for c in host.get_children():
		c.queue_free()

func _on_menu_requested() -> void:
	menu_requested.emit()
	handle_escape()

func _on_tuning_param(key: String, value: float, apply: String) -> void:
	tuning_param_changed.emit(key, value, apply)

func get_state() -> Dictionary:
	return {
		"current_screen": router.current_screen(),
		"overlay_stack": router._overlays.duplicate(),
		"hud_visible": hud.is_visible(),
		"tuning_open": tuning.is_panel_open(),
		"in_game": _in_game,
	}

func hud_node() -> S2Hud:
	return hud

func tuning_node() -> S2TuningOverlay:
	return tuning
