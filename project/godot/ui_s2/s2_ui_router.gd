class_name S2UiRouter
extends RefCounted
## S2.1 UI 路由：screen 单页 + overlay 栈。读 s2_ui_screens.json；页面脚本独立加载，互不耦合。

signal page_opened(id: String)
signal page_closed(id: String)
signal stack_changed(ids: Array)

var tokens: S2UiTokens
var _screen_id: String = ""
var _overlays: Array = []
var _pages: Dictionary = {}

func _init(t: S2UiTokens) -> void:
	tokens = t

func screen_def(id: String) -> Dictionary:
	return tokens.screen(id)

func open(id: String, params: Dictionary = {}) -> Control:
	var def := screen_def(id)
	if def.is_empty():
		push_warning("router: 未知页面 " + id)
		return null
	var script_path := str(def.get("script", ""))
	var script: GDScript = load(script_path) as GDScript
	if script == null:
		push_warning("router: 页面脚本加载失败 " + script_path)
		return null
	var page: Control = script.new()
	if String(def.get("kind", "")) == "screen":
		_screen_id = id
	else:
		_overlays.append(id)
	_pages[id] = page
	page.set_meta("screen_id", id)
	page_opened.emit(id)
	stack_changed.emit(stack_ids())
	return page

func close(id: String = "") -> String:
	if id == "":
		if _overlays.is_empty():
			return ""
		id = _overlays[_overlays.size() - 1]
	if _overlays.has(id):
		_overlays.erase(id)
		_pages.erase(id)
		page_closed.emit(id)
		stack_changed.emit(stack_ids())
		return id
	return ""

func close_all() -> void:
	for id in _overlays.duplicate():
		_pages.erase(id)
		page_closed.emit(id)
	_overlays.clear()
	stack_changed.emit(stack_ids())

func top_id() -> String:
	if _overlays.is_empty():
		return ""
	return _overlays[_overlays.size() - 1]

func stack_ids() -> Array:
	var out: Array = []
	if _screen_id != "":
		out.append(_screen_id)
	out.append_array(_overlays)
	return out

func current_screen() -> String:
	return _screen_id

func clear_screen() -> void:
	_pages.erase(_screen_id)
	_screen_id = ""
	stack_changed.emit(stack_ids())

func is_open(id: String) -> bool:
	return _pages.has(id)

func page(id: String) -> Control:
	return _pages.get(id, null)
