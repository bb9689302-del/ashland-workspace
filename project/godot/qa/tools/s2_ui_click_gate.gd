extends SceneTree
## S2.1 UI 真实点击验收 gate（Muse 规矩 1：只认真实输入事件，不调 open_page/begin_game 等测试入口）。
## 做法：启动真主场景 s2_app.tscn（1280x720 真窗口，与桌面入口同分辨率），所有交互只经
##   Input.parse_input_event 发「鼠标移动 → 左键按下 → 左键抬起 / 键盘按下 → 抬起」，
##   每一步断言「点击后状态真的变了」（shell/companion/api/tuning 的可读状态），并写 JSON 证据。
##
## 运行（在 Godot 工程根）：
##   godot --resolution 1280x720 --path <godot根> --script res://qa/tools/s2_ui_click_gate.gd -- ^
##     --tuning --outdir=<证据目录> --stage=flow|quit ^
##     --save-dir=<临时存档目录> --user-override=<临时override> --token-ledger=<临时流水>
## 隔离：--save-dir/--user-override/--token-ledger 都指向临时路径，不碰用户真实存档与配置。

var app: Node2D = null
var shell: S2UiShell = null
var toks: S2UiTokens = null
var outdir: String = ""
var stage: String = "flow"
var steps: Array = []
var fails: int = 0

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--outdir="):
			outdir = s.substr("--outdir=".length())
		elif s.begins_with("--stage="):
			stage = s.substr("--stage=".length())
	call_deferred("_run")

# ---------------- 基础 ----------------
func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _check(id: String, desc: String, ok: bool, detail: Dictionary = {}) -> bool:
	steps.append({"id": id, "desc": desc, "ok": ok, "detail": detail})
	if not ok:
		fails += 1
	print(("[PASS] " if ok else "[FAIL] ") + id + " " + desc + ("" if detail.is_empty() else " :: " + JSON.stringify(detail)))
	return ok

func _find_button(node: Node, text: String) -> Button:
	if node is Button and (node as Button).text == text:
		return node as Button
	for c in node.get_children():
		var r := _find_button(c, text)
		if r != null:
			return r
	return null

func _find_scroll(node: Node) -> ScrollContainer:
	if node is ScrollContainer:
		return node as ScrollContainer
	for c in node.get_children():
		var r := _find_scroll(c)
		if r != null:
			return r
	return null

func _wheel_at(pos: Vector2, down: bool, times: int) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	Input.parse_input_event(mm)
	await _frames(1)
	for i in times:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP
		ev.pressed = true
		ev.position = pos
		ev.global_position = pos
		ev.factor = 1.0
		Input.parse_input_event(ev)
		await _frames(1)
		var up := InputEventMouseButton.new()
		up.button_index = ev.button_index
		up.pressed = false
		up.position = pos
		up.global_position = pos
		Input.parse_input_event(up)
		await _frames(1)

func _page(id: String) -> Control:
	return shell.router.page(id)

# ---------------- 真实输入 ----------------
func _click_at(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	Input.parse_input_event(mm)
	await _frames(2)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = pos
	down.global_position = pos
	down.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(down)
	await _frames(2)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = pos
	up.global_position = pos
	Input.parse_input_event(up)
	await _frames(3)

func _click_control(c: Control) -> bool:
	if c == null or not is_instance_valid(c) or not c.is_visible_in_tree():
		return false
	var r := c.get_global_rect()
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return false
	await _click_at(r.get_center())
	return true

func _key(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code as Key
	ev.physical_keycode = code as Key
	ev.pressed = true
	Input.parse_input_event(ev)
	await _frames(2)
	var up := InputEventKey.new()
	up.keycode = code as Key
	up.physical_keycode = code as Key
	up.pressed = false
	Input.parse_input_event(up)
	await _frames(2)

func _type_text(s: String) -> void:
	for i in range(s.length()):
		var ev := InputEventKey.new()
		ev.unicode = s.unicode_at(i)
		ev.pressed = true
		Input.parse_input_event(ev)
		await _frames(1)

func _drag_slider(slider: HSlider, frac_to: float) -> void:
	var r := slider.get_global_rect()
	var y := r.position.y + r.size.y * 0.5
	var x0 := r.position.x + r.size.x * 0.5
	var x1 := r.position.x + r.size.x * frac_to
	var mm := InputEventMouseMotion.new()
	mm.position = Vector2(x0, y)
	mm.global_position = mm.position
	Input.parse_input_event(mm)
	await _frames(2)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = mm.position
	down.global_position = mm.position
	down.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(down)
	await _frames(2)
	for i in range(1, 7):
		var m := InputEventMouseMotion.new()
		m.position = Vector2(lerpf(x0, x1, float(i) / 6.0), y)
		m.global_position = m.position
		m.relative = Vector2((x1 - x0) / 6.0, 0.0)
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(m)
		await _frames(1)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = Vector2(x1, y)
	up.global_position = up.position
	Input.parse_input_event(up)
	await _frames(3)

# ---------------- 状态读取 ----------------
func _st() -> Dictionary:
	return shell.get_state()

func _stack() -> Array:
	return shell.router.stack_ids()

# ---------------- 主流程 ----------------
func _run() -> void:
	DirAccess.make_dir_recursive_absolute(outdir)
	var scene: PackedScene = load("res://scenes/s2_app.tscn")
	app = scene.instantiate()
	root.add_child(app)
	await _frames(8)
	shell = app.ui_shell()
	toks = S2UiTokens.new()

	if stage == "quit":
		await _stage_quit()
		return

	# ---- G0 结构护栏：全屏层不得吞点击；页面撑满视口 ----
	var layer_filters := {}
	var all_ignore := true
	for layer in [shell.screen_host, shell.hud_layer, shell.overlay_host, shell.tuning_layer, shell.toast_layer]:
		layer_filters[str(layer.name)] = int(layer.mouse_filter)
		if layer.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			all_ignore = false
	_check("G0.layers_click_through", "五层容器 mouse_filter 全为 IGNORE(2)，不吞点击", all_ignore, layer_filters)
	var title_page := _page("title")
	_check("G0.page_full_rect", "页面根撑满视口 1280x720", title_page != null and title_page.size == Vector2(1280, 720), {"size": title_page.size if title_page != null else Vector2.ZERO})
	var hud_node: S2Hud = shell.hud_node()
	_check("G0.hud_root_click_through", "HUD 根节点 MOUSE_FILTER_IGNORE（只有菜单钮可点）", hud_node.mouse_filter == Control.MOUSE_FILTER_IGNORE, {"filter": int(hud_node.mouse_filter)})
	_check("G0.tuning_root_click_through", "调参层根节点 MOUSE_FILTER_IGNORE（只有 FAB/抽屉可点）", shell.tuning_node().mouse_filter == Control.MOUSE_FILTER_IGNORE, {"filter": int(shell.tuning_node().mouse_filter)})

	# ---- S1 标题页：点「进入荒原」 ----
	var enter_btn := _find_button(title_page, toks.txt("title.btn_enter"))
	_check("S1.find_enter", "标题页找到「进入荒原」按钮", enter_btn != null)
	if enter_btn != null:
		await _click_control(enter_btn)
	var s1 := _st()
	_check("S1.click_enter", "真实点击「进入荒原」→ in_game=true、HUD 可见、标题页已撤", bool(s1.get("in_game", false)) and bool(s1.get("hud_visible", false)) and str(s1.get("current_screen", "")) == "", s1)

	# ---- S2 HUD 菜单钮：点「菜单 Esc」→ 暂停 ----
	var menu_btn := _find_button(hud_node, toks.txt("common.menu"))
	_check("S2.find_menu", "HUD 找到「菜单」按钮", menu_btn != null)
	if menu_btn != null:
		await _click_control(menu_btn)
	_check("S2.click_menu", "真实点击 HUD 菜单钮 → overlay_stack=[pause]", _stack() == ["pause"], {"stack": _stack()})

	# ---- S3 暂停页：点「搭子角色设定」→ persona overlay ----
	var pause_page := _page("pause")
	var persona_btn := _find_button(pause_page, toks.txt("pause.persona")) if pause_page != null else null
	_check("S3.find_persona_btn", "暂停页找到「搭子角色设定」按钮", persona_btn != null)
	if persona_btn != null:
		await _click_control(persona_btn)
	_check("S3.click_persona_btn", "真实点击 → overlay_stack=[pause, persona]", _stack() == ["pause", "persona"], {"stack": _stack()})

	# ---- S4 搭子设定页：点人设卡 / 形象卡 / 命名 / 确认 ----
	var comp: S2CompanionState = app.companion_state()
	var before_state: Dictionary = comp.get_state()
	var persona_page := _page("persona")
	var cards: Array = comp.cards()
	var target_pid := ""
	for c in cards:
		if str(c.get("id", "")) != str(before_state.get("persona_id", "")):
			target_pid = str(c.get("id", ""))
			break
	var pcards: GridContainer = persona_page.get("_persona_cards_box") if persona_page != null else null
	var target_card: Control = null
	if pcards != null:
		for i in range(pcards.get_child_count()):
			var cd := pcards.get_child(i) as Control
			if cd != null and str(cards[i].get("id", "")) == target_pid:
				target_card = cd
				break
	if target_card != null:
		await _click_control(target_card)
	_check("S4.click_persona_card", "真实点击另一张人设卡 → 选中项改变（尚未落盘）", str(persona_page.get("_sel_persona")) == target_pid and str(comp.get_state().get("persona_id", "")) == str(before_state.get("persona_id", "")), {"picked": target_pid, "sel": str(persona_page.get("_sel_persona")), "saved": str(comp.get_state().get("persona_id", ""))})

	var skins: Array = comp.skins()
	var before_skin := str(before_state.get("skin_id", ""))
	var target_sid := ""
	for s in skins:
		if str(s.get("id", "")) != before_skin:
			target_sid = str(s.get("id", ""))
			break
	var scards: HBoxContainer = persona_page.get("_skin_cards_box") if persona_page != null else null
	var target_skin_card: Control = null
	if scards != null:
		for i in range(scards.get_child_count()):
			var cd2 := scards.get_child(i) as Control
			if cd2 != null and str(skins[i].get("id", "")) == target_sid:
				target_skin_card = cd2
				break
	if target_skin_card != null:
		await _click_control(target_skin_card)
	_check("S4.click_skin_card", "真实点击另一张形象卡 → 选中形象改变", str(persona_page.get("_sel_skin")) == target_sid, {"picked": target_sid, "sel": str(persona_page.get("_sel_skin"))})

	var name_edit: LineEdit = persona_page.get("_name_edit")
	var new_name := "灰雀"
	if name_edit != null:
		# 名字输入框在滚动区下方：先用真实滚轮往下滚到可见，再点。
		var sc := _find_scroll(persona_page)
		var scrolled := false
		if sc != null:
			var sc_center := sc.get_global_rect().get_center()
			for i in 12:
				if sc.get_global_rect().encloses(name_edit.get_global_rect()):
					scrolled = true
					break
				await _wheel_at(sc_center, true, 1)
				await _frames(2)
			if sc.get_global_rect().encloses(name_edit.get_global_rect()):
				scrolled = true
		_check("S4.wheel_scroll", "真实滚轮下滚 → 名字输入框滚入可视区", scrolled, {"scroll": str(sc.scroll_vertical) if sc != null else "", "edit_rect": str(name_edit.get_global_rect())})
		_check("S4.wheel_keeps_selection", "滚轮划过卡片区后已选人设/形象不被改动", str(persona_page.get("_sel_persona")) == target_pid and str(persona_page.get("_sel_skin")) == target_sid, {"persona": str(persona_page.get("_sel_persona")), "skin": str(persona_page.get("_sel_skin"))})
		await _click_control(name_edit)
		var focus_ok: bool = root.gui_get_focus_owner() == name_edit
		_check("S4.click_name_focus", "点击名字输入框 → 获得键盘焦点", focus_ok, {"focus": str(root.gui_get_focus_owner())})
		await _type_text(new_name)
		_check("S4.type_name", "真实键盘输入两字 → 输入框文本更新", name_edit.text.strip_edges() == new_name or name_edit.text.ends_with(new_name), {"text": name_edit.text})

	var confirm_btn := _find_button(persona_page, toks.txt("common.confirm")) if persona_page != null else null
	_check("S4.find_confirm", "搭子设定页找到「确认并保存」按钮", confirm_btn != null)
	if confirm_btn != null:
		await _click_control(confirm_btn)
	await _frames(3)
	var after_state: Dictionary = comp.get_state()
	_check("S4.click_confirm", "真实点击「确认并保存」→ 存档态改变并关闭 persona", str(after_state.get("persona_id", "")) == target_pid and str(after_state.get("skin_id", "")) == target_sid and str(after_state.get("partner_name", "")) == new_name and _stack() == ["pause"], {"state": after_state, "stack": _stack()})
	_check("S4.hud_identity", "HUD 搭子显示名随确认刷新", str(hud_node._partner_name.text) == new_name or str(hud_node._partner_name.text) == str(after_state.get("display_name", "")), {"hud_name": str(hud_node._partner_name.text)})
	var toast_n := shell.toast_layer.get_child_count()
	_check("S4.toast_shown", "确认后出现 toast 提示", toast_n >= 1, {"toast_children": toast_n})

	# ---- S5 暂停页「继续」→ 回到局内 ----
	var resume_btn := _find_button(_page("pause"), toks.txt("pause.continue")) if _page("pause") != null else null
	if resume_btn != null:
		await _click_control(resume_btn)
	_check("S5.click_resume", "真实点击「继续」→ overlay 清空、仍在局内", _stack() == [] and bool(_st().get("in_game", false)), {"stack": _stack(), "state": _st()})

	# ---- S6 键盘 Esc：开/关暂停 ----
	await _key(KEY_ESCAPE)
	_check("S6.esc_open_pause", "真实键盘 Esc → 打开暂停 overlay", _stack() == ["pause"], {"stack": _stack()})
	await _key(KEY_ESCAPE)
	_check("S6.esc_close_pause", "再次 Esc → 关闭暂停 overlay", _stack() == [], {"stack": _stack()})

	# ---- S7 HUD 菜单 → 暂停 → 「API 配置」→ 保存/恢复默认/测试/返回 ----
	if menu_btn != null and is_instance_valid(menu_btn):
		await _click_control(menu_btn)
	var api_btn := _find_button(_page("pause"), toks.txt("pause.api")) if _page("pause") != null else null
	_check("S7.find_api_btn", "暂停页找到「API 配置」按钮", api_btn != null)
	if api_btn != null:
		await _click_control(api_btn)
	_check("S7.click_api_btn", "真实点击 → overlay_stack=[pause, api]", _stack() == ["pause", "api"], {"stack": _stack()})

	var api_page := _page("api")
	var api_node: S2ApiConfig = app.api_config()
	var api_status: Label = api_page.get("_status") if api_page != null else null
	var status_before := api_status.text if api_status != null else ""
	var save_btn := _find_button(api_page, toks.txt("api.save")) if api_page != null else null
	if save_btn != null:
		await _click_control(save_btn)
	var status_after := api_status.text if api_status != null else ""
	_check("S7.click_save", "真实点击「保存并生效」→ 状态行变为已保存", status_after == toks.txt("api.status_ok") and status_after != status_before, {"before": status_before, "after": status_after})
	var ov_path: String = str(api_node._override_path())
	_check("S7.override_written", "保存写入 user override（隔离路径）", ov_path != "" and FileAccess.file_exists(ov_path), {"path": ov_path})

	var reset_btn := _find_button(api_page, toks.txt("common.reset_defaults")) if api_page != null else null
	if reset_btn != null:
		await _click_control(reset_btn)
	_check("S7.click_reset_defaults", "真实点击「恢复默认」→ override 清空", (api_node._override as Dictionary).is_empty(), {"override_keys": (api_node._override as Dictionary).keys()})

	var test_btn := _find_button(api_page, toks.txt("api.test_conn")) if api_page != null else null
	var reason := api_node.not_ready_reason(api_node.current_provider())
	if test_btn != null:
		await _click_control(test_btn)
		await _frames(3)
		var st_txt := api_status.text if api_status != null else ""
		if reason != "":
			_check("S7.click_test_conn", "真实点击「测试连接」→ 未就绪即时回执（" + reason + "）", st_txt.begins_with(toks.txt("api.status_fail")), {"status": st_txt, "reason": reason})
		else:
			_check("S7.click_test_conn", "真实点击「测试连接」→ 进入请求态（状态行有变化）", st_txt != status_after, {"status": st_txt})

	var api_back := _find_button(api_page, toks.txt("common.back")) if api_page != null else null
	if api_back != null:
		await _click_control(api_back)
	_check("S7.click_back", "真实点击「返回」→ 回到 pause", _stack() == ["pause"], {"stack": _stack()})

	# ---- S8 暂停页「返回主菜单」→ title ----
	var home_btn := _find_button(_page("pause"), toks.txt("pause.back_to_menu")) if _page("pause") != null else null
	_check("S8.find_home", "暂停页找到「返回主菜单」按钮", home_btn != null)
	if home_btn != null:
		await _click_control(home_btn)
	var s8 := _st()
	_check("S8.click_home", "真实点击「返回主菜单」→ 回标题页、HUD 隐藏、in_game=false", str(s8.get("current_screen", "")) == "title" and not bool(s8.get("hud_visible", true)) and not bool(s8.get("in_game", true)), s8)

	# ---- S9 标题页直接开「API 配置」「搭子角色设定」再返回 ----
	var t_api_btn := _find_button(_page("title"), toks.txt("title.btn_api"))
	if t_api_btn != null:
		await _click_control(t_api_btn)
	_check("S9.title_api_open", "标题页点「API 配置」→ 打开 api overlay", _stack() == ["title", "api"], {"stack": _stack()})
	var ap2 := _page("api")
	var ap2_back := _find_button(ap2, toks.txt("common.back")) if ap2 != null else null
	if ap2_back != null:
		await _click_control(ap2_back)
	_check("S9.title_api_back", "api 点「返回」→ 回标题页", _stack() == ["title"], {"stack": _stack()})

	var t_per_btn := _find_button(_page("title"), toks.txt("title.btn_persona"))
	if t_per_btn != null:
		await _click_control(t_per_btn)
	_check("S9.title_persona_open", "标题页点「搭子角色设定」→ 打开 persona overlay", _stack() == ["title", "persona"], {"stack": _stack()})
	var pp2 := _page("persona")
	var pp2_back := _find_button(pp2, toks.txt("common.back")) if pp2 != null else null
	if pp2_back != null:
		await _click_control(pp2_back)
	_check("S9.title_persona_back", "persona 点「返回」→ 回标题页", _stack() == ["title"], {"stack": _stack()})

	# ---- S10 调参面板：FAB 打开 / 滑块拖动 / 全部重置 / 关闭 ----
	var tuning: S2TuningOverlay = shell.tuning_node()
	var fab: Button = tuning.get("_fab")
	_check("S10.find_fab", "调参 FAB 可见可点", fab != null and fab.is_visible_in_tree())
	if fab != null:
		await _click_control(fab)
	_check("S10.click_fab_open", "真实点击 FAB → 抽屉打开", tuning.is_panel_open(), {"open": tuning.is_panel_open()})

	var pick_key := ""
	var pick_slider: HSlider = null
	var drawer: PanelContainer = tuning.get("_drawer")
	if drawer != null:
		for key in tuning.get("_rows").keys():
			var sl: HSlider = tuning.get("_slider_by_key").get(key)
			if sl == null or sl.mouse_filter != Control.MOUSE_FILTER_STOP:
				continue
			if not sl.is_visible_in_tree():
				continue
			var sr := sl.get_global_rect()
			var dr := drawer.get_global_rect()
			if sr.size.x > 20.0 and dr.encloses(sr):
				pick_key = str(key)
				pick_slider = sl
				break
	_check("S10.find_slider", "抽屉内找到可见可拖的滑杆", pick_slider != null, {"key": pick_key})
	if pick_slider != null:
		var v_before: float = pick_slider.value
		await _drag_slider(pick_slider, 0.8)
		var rs: Dictionary = tuning.row_state(pick_key)
		_check("S10.drag_slider", "真实拖动滑杆 → 数值变化且出现「已覆写」标记", pick_slider.value != v_before and bool(rs.get("overridden", false)), {"key": pick_key, "before": v_before, "after": pick_slider.value, "overridden": rs.get("overridden")})

	var reset_all_btn := _find_button(drawer, toks.txt("tuning.reset_all")) if drawer != null else null
	_check("S10.find_reset_all", "找到「全部重置」按钮", reset_all_btn != null)
	if reset_all_btn != null:
		await _click_control(reset_all_btn)
		await _frames(3)
	var ov_empty: bool = TuningOverrides.get_shared().overrides.is_empty()
	_check("S10.click_reset_all", "真实点击「全部重置」→ 覆写表清空、标记消失", ov_empty and (pick_key == "" or not bool(tuning.row_state(pick_key).get("overridden", true))), {"overrides": TuningOverrides.get_shared().overrides.keys()})

	var close_btn: Button = tuning.get("_close_btn")
	if close_btn != null:
		await _click_control(close_btn)
	_check("S10.click_drawer_close", "真实点击抽屉「关闭」→ 面板收起", not tuning.is_panel_open(), {"open": tuning.is_panel_open()})

	# ---- 落盘 ----
	var summary := {
		"gate": "S2.1_ui_real_click",
		"input_mode": "Input.parse_input_event (mouse motion/button, key)",
		"viewport": [1280, 720],
		"steps": steps,
		"total": steps.size(),
		"fails": fails,
		"pass": fails == 0,
	}
	var f := FileAccess.open(outdir.path_join("s2_ui_click_gate.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(summary, "  "))
		f.close()
	print("== click gate done: total=%d fails=%d ==" % [steps.size(), fails])
	quit(0 if fails == 0 else 1)

func _stage_quit() -> void:
	var title_page := _page("title")
	var quit_btn := _find_button(title_page, toks.txt("title.btn_quit"))
	if quit_btn == null:
		print("[FAIL] quit button not found")
		quit(3)
		return
	print("[STEP] quit_click_sent")
	await _click_control(quit_btn)
	await _frames(240)
	print("[FAIL] quit button click did not terminate the app")
	quit(3)
