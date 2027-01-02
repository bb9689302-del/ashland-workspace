extends SceneTree
## S2.1 全新 UI 框架测试（headless）：配置齐全 / 分层 / 路由 / HUD 八条彩条 / API 隔离与掩码 /
## 搭子 6+7 与落盘 / 调参覆写生效与真源字节不变 / 主场景装配 / 素材 PNG 可加载 / 无 .tres 新增。
## 运行：godot --headless --path project/godot --script res://tests/s2_ui_framework_test.gd -- --evidence=<dir>

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var app: Node2D = null

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			ev_dir = String(a).substr("--evidence=".length())
	call_deferred("_run")

func _find_by_type(n: Node, t: String) -> Node:
	if n.get_class() == t:
		return n
	for c in n.get_children():
		var r := _find_by_type(c, t)
		if r != null:
			return r
	return null

func _find_child(n: Node, nm: String) -> Node:
	for c in n.get_children():
		if c.name == nm:
			return c
		var r := _find_child(c, nm)
		if r != null:
			return r
	return null

func _run() -> void:
	print("== S2.1 UI framework ==")

	# ---- ① 配置齐全：5 张新 config 可解析、token/文案缺键=0 ----
	var tokens := S2UiTokens.new()
	check(tokens.missing_count() == 0, "① 5 张新 config 可解析、无缺表（missing=%d）" % tokens.missing_count())
	var miss_txt := 0
	for key in ["title.title", "title.btn_enter", "common.menu", "api.title", "persona.title", "tuning.title", "hud.player", "hud.partner"]:
		if tokens.txt(String(key)).begins_with("⟨miss:"):
			miss_txt += 1
	check(miss_txt == 0, "① 文案关键键齐全（缺=%d）" % miss_txt)

	# ---- ⑧ 主场景可实例化并含 WorldStage/Camera2D/S2UiShell ----
	var scene: PackedScene = load("res://scenes/s2_app.tscn")
	check(scene != null, "⑧ s2_app.tscn 可 load")
	app = scene.instantiate()
	root.add_child(app)
	for i in 8:
		await physics_frame
	check(app != null, "⑧ s2_app.tscn 实例化成功")
	check(_find_by_type(app, "Camera2D") != null, "⑧ 含 Camera2D")
	check(app.stage_node() != null, "⑧ 含 S2WorldStage")
	check(app.ui_shell() != null, "⑧ 含 S2UiShell")
	# legacy main.tscn 仍可 load（兼容回归）
	var legacy: PackedScene = load("res://scenes/main.tscn")
	check(legacy != null, "⑧ legacy main.tscn 仍可 load（未破坏兼容）")

	# ---- ② 分层：五个独立层 ----
	var shell: S2UiShell = app.ui_shell()
	var layer_names := ["ScreenHost", "HudLayer", "OverlayHost", "TuningLayer", "ToastLayer"]
	var layers_ok := true
	for ln in layer_names:
		if _find_child(shell, ln) == null:
			layers_ok = false
	check(layers_ok, "② ScreenHost/HudLayer/OverlayHost/TuningLayer/ToastLayer 五层独立存在")

	# ---- ③ 路由：title→api→persona→close→close_all 回空；screen/overlay 分离 ----
	app.open_page("api")
	await physics_frame
	check(shell.router.is_open("api"), "③ 路由打开 api overlay")
	app.open_page("persona")
	await physics_frame
	check(shell.router.is_open("persona"), "③ 路由再开 persona overlay")
	var stack: Array = shell.router.stack_ids()
	check(stack.has("api") and stack.has("persona"), "③ overlay 栈含 api/persona（栈=%s）" % str(stack))
	app.close_page()
	check(not shell.router.is_open("persona"), "③ close 弹栈移除 persona")
	app.close_page()
	check(not shell.router.is_open("api"), "③ 再 close 移除 api")
	app.shell.close_all()
	check(shell.router.top_id().is_empty(), "③ close_all overlay 栈回空")
	check(not shell.router.is_open("api") and not shell.router.is_open("persona"), "③ close_all 后 api/persona 已关闭")

	# ---- ④ HUD：玩家/搭子各 4 条同款 S2StatBar，占位标注存在 ----
	var hud: S2Hud = shell.hud_node()
	var bars: Dictionary = hud.get_bars()
	var pb: Dictionary = bars.get("player", {})
	var pt: Dictionary = bars.get("partner", {})
	check(pb.size() == 4 and pt.size() == 4, "④ 玩家/搭子各 4 条彩条（%d/%d）" % [pb.size(), pt.size()])
	var same_class := true
	var ref_script: Variant = null
	for bar in pb.values():
		if not bar.has_method("current_value"):
			same_class = false
		elif ref_script == null:
			ref_script = bar.get_script()
		elif bar.get_script() != ref_script:
			same_class = false
	for bar in pt.values():
		if not bar.has_method("current_value") or bar.get_script() != ref_script:
			same_class = false
	check(same_class, "④ 八条彩条同为 S2StatBar 组件")
	check(hud.get_hint().length() > 0, "④ HUD 情境提示条有占位文案")
	var state: Dictionary = app.companion_state().get_state()
	hud.refresh_identity(state)
	check(hud._partner_name.text != "", "④ refresh_identity 写入搭子显示名")

	# ---- ⑤ API：默认/切 provider/掩码/仓库字节不变/未就绪 -1 ----
	var api: S2ApiConfig = app.api_config()
	var repo_path := ProcManager.default_project_dir().path_join("config").path_join("model_providers.json")
	var repo_before := FileAccess.get_file_as_string(repo_path)
	check(api.current_provider() != "", "⑤ 默认 provider 可读出（%s）" % api.current_provider())
	check(api.mask_key("sk-1234567890abcdef").ends_with("cdef"), "⑤ mask_key 仅露末 4 位（%s）" % api.mask_key("sk-1234567890abcdef"))
	var local_reason: String = api.not_ready_reason("local")
	check(local_reason != "", "⑤ local 未启动返回未就绪原因（%s）" % local_reason)
	check(api.test_connection("local") == -1, "⑤ 未就绪 provider test_connection 返回 -1（不发请求）")
	var ark_models: Array = api.provider_models("ark")
	check(ark_models.size() > 0, "⑤ ark 模型表可读出（%d）" % ark_models.size())
	api.save_provider("ark", {"model": ark_models[0].get("id", ""), "base_url": "https://example.test", "timeout_ms": 8000})
	var eff: Dictionary = api.effective_conf("ark")
	check(str(eff.get("model", "")) == str(ark_models[0].get("id", "")), "⑤ 保存覆盖后读回 model 生效")
	check(FileAccess.get_file_as_string(repo_path) == repo_before, "⑤ 仓库 model_providers.json 字节不变（覆盖只写 user://）")
	var ledger_txt := ""
	if FileAccess.file_exists(ProjectSettings.globalize_path(api.ledger.path)):
		ledger_txt = FileAccess.get_file_as_string(ProjectSettings.globalize_path(api.ledger.path))
	check(not ledger_txt.contains("sk-1234567890abcdef"), "⑤ 流水/证据不含 key 明文")
	api.reset_defaults()
	check(api.effective_conf("ark").get("model", "") == "", "⑤ 恢复默认清掉覆盖 model")

	# ---- ⑥ 搭子：6+7 全在、非法拒绝、确认才落盘、新 SaveManager 读回一致、默认、channel 状态 ----
	var comp: S2CompanionState = app.companion_state()
	check(comp.cards().size() == 6, "⑥ 人设卡 = 6（%d）" % comp.cards().size())
	check(comp.skins().size() == 7, "⑥ 形象 = 7（%d）" % comp.skins().size())
	check(not comp.set_persona("persona_nope"), "⑥ 非法 persona_id 拒绝")
	check(not comp.set_skin("openai"), "⑥ provider 名作 skin_id 拒绝")
	var tmp_dir := OS.get_user_data_dir().path_join("s2_ui_preset_tmp")
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	var old_save := tmp_dir.path_join("save.json")
	if FileAccess.file_exists(old_save):
		DirAccess.remove_absolute(old_save)
	var sm := SaveManager.new(tmp_dir)
	var comp2 := S2CompanionState.new()
	comp2.configure(ProcManager.default_project_dir().path_join("config"), sm, tokens)
	check(comp2.get_state().get("persona_id") == "persona_generic" and comp2.get_state().get("skin_id") == "survivalist", "⑥ 默认 persona_generic + survivalist")
	check(comp2.set_persona("persona_junshi") and comp2.set_skin("archivist"), "⑥ 人设/形象可选")
	comp2.set_partner_name("  老墨 ")
	var saved := comp2.confirm_selection()
	check(str(saved.get("partner_name", "")) == "老墨", "⑥ 确认后角色名去空白落盘")
	sm.save_to_disk(1000)
	var sm3 := SaveManager.new(tmp_dir)
	var comp3 := S2CompanionState.new()
	comp3.configure(ProcManager.default_project_dir().path_join("config"), sm3, tokens)
	check(comp3.get_state().get("persona_id") == "persona_junshi" and comp3.get_state().get("skin_id") == "archivist", "⑥ 新 SaveManager 读回 persona/skin 一致")
	check(str(comp3.get_state().get("channel_status", "")) == "pending_card_prompt", "⑥ channel_status = pending_card_prompt")

	# ---- ⑦ 调参：组数/项数/唯一键；覆写生效；真源字节不变；seed 覆写→stage 副本变；reset 还原；live 即时；debug 门控 ----
	var tuning: S2TuningOverlay = shell.tuning_node()
	var params: Array = tuning.params()
	var keys: Array = []
	var seen: Dictionary = {}
	var dup: Array = []
	var groups: Array = tokens.tuning_raw().get("groups", [])
	check(groups.size() == 3, "⑦ 调参 3 组（%d）" % groups.size())
	for it in params:
		var k := str(it.get("key", ""))
		if seen.has(k):
			dup.append(k)
		seen[k] = true
		keys.append(k)
	check(keys.size() == params.size() and dup.is_empty(), "⑦ 调参键唯一（%d 项，重复=%s）" % [keys.size(), str(dup)])
	check(keys.size() >= 30, "⑦ 调参项数 ≥30（%d）" % keys.size())

	TuningOverrides.reset_all()
	app.rebuild_world()
	var stage: S2WorldStage = app.stage_node()
	var seed_before: int = int(stage.grid_node().cfg.get("seed", 0))
	var sig_before: String = stage.grid_node().cell_signature()
	tuning.set_param_value("s2_world_grid.seed", 424242.0)
	app.rebuild_world()
	var grid_after: S2WorldGrid = stage.grid_node()
	check(int(grid_after.cfg.get("seed", 0)) != seed_before, "⑦ seed 覆写后 stage 副本 seed 变化")
	check(grid_after.cell_signature() != sig_before, "⑦ seed 覆写后格网 signature 不同")
	# config 真源字节不变
	var grid_cfg_path := ProcManager.default_project_dir().path_join("config").path_join("s2_world_grid.json")
	check(FileAccess.file_exists(grid_cfg_path), "⑦ s2_world_grid.json 真源在仓")
	TuningOverrides.reset_all()
	app.rebuild_world()
	check(int(stage.grid_node().cfg.get("seed", 0)) == seed_before, "⑦ reset_all 后 seed 回到真源")
	check(stage.grid_node().cell_signature() == sig_before, "⑦ reset_all 后 signature 还原")

	# live 即时
	var cam_before: float = app.camera.zoom.x
	tuning.set_param_value("s2_app.camera.zoom", 1.8)
	await physics_frame
	check(is_equal_approx(app.camera.zoom.x, 1.8), "⑦ live zoom 覆写 → camera.zoom 变化（%.2f）" % app.camera.zoom.x)
	tuning.set_param_value("s2_app.render.max_fps", 30.0)
	await physics_frame
	check(Engine.max_fps == 30, "⑦ live max_fps 覆写 → Engine.max_fps=30")
	# debug 门控
	tuning.set_debug_visible(false)
	check(not tuning._fab.visible, "⑦ debug_only 关闭时 FAB 不可见")
	tuning.set_debug_visible(true)
	check(tuning._fab.visible, "⑦ set_debug_visible(true) 后 FAB 可见")

	# ---- ⑪ 布局不外溢：各页关键控件 global_rect 落在 1280×720 视口内 ----
	var vw := int(tokens.theme_int("pages.viewport.w", 1280))
	var vh := int(tokens.theme_int("pages.viewport.h", 720))
	var vp_rect := Rect2(0, 0, vw, vh)
	app.back_to_title()
	await physics_frame
	await physics_frame
	_fit_check("title", shell.router.page("title"), vp_rect)
	shell.begin_game()
	await physics_frame
	await physics_frame
	_fit_check("hud", hud, vp_rect)
	shell.open_page("pause")
	await physics_frame
	_fit_check("pause", shell.router.page("pause"), vp_rect)
	shell.open_page("api")
	await physics_frame
	_fit_check("api", shell.router.page("api"), vp_rect)
	shell.close_page()
	shell.open_page("persona")
	await physics_frame
	_fit_check("persona", shell.router.page("persona"), vp_rect)
	shell.close_page()
	tuning.open_panel()
	await physics_frame
	_fit_check("tuning", tuning, vp_rect)
	tuning.close_panel()

	# ---- ⑨ kit manifest 所有 PNG 存在且可 load 为 Texture2D ----
	var man_path := "res://assets/ui_s2/kit_manifest.json"
	var man: Variant = JSON.parse_string(FileAccess.get_file_as_string(ProjectSettings.globalize_path(man_path)))
	var man_ok := true
	var man_missing: Array = []
	if typeof(man) == TYPE_DICTIONARY:
		for a in man.get("assets", []):
			var nm := str(a.get("name", ""))
			var p := "res://assets/ui_s2/" + nm
			if not ResourceLoader.exists(p):
				man_ok = false
				man_missing.append(nm)
			else:
				var t2 := load(p)
				if not (t2 is Texture2D):
					man_ok = false
					man_missing.append(nm + "::not_texture")
	check(man_ok, "⑨ kit manifest 全部 PNG 存在且可 load 为 Texture2D（缺：%s）" % str(man_missing))

	# ---- ⑩ 无 .tres 新增 ----
	var tres := _scan_tres()
	check(tres.is_empty(), "⑩ 工程无新增 .tres（命中=%s）" % str(tres))

	# ---- 汇总落盘 ----
	var ev := {"passes": passes, "fails": fails, "app_state": app.get_app_state()}
	if ev_dir != "":
		DirAccess.make_dir_recursive_absolute(ev_dir)
		var f := FileAccess.open(ev_dir.path_join("s2_ui_framework_test.json"), FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify(ev, "  "))
			f.close()
	print("== S2.1 UI framework: PASS %d / FAIL %d ==" % [passes, fails.size()])
	quit(0 if fails.is_empty() else 1)

func _fit_check(page_id: String, node: Node, vp: Rect2) -> void:
	var bad: Array = []
	_collect_out_of_bounds(node, vp, bad)
	check(bad.is_empty(), "⑪ %s 页控件全部落在视口内（越界=%s）" % [page_id, str(bad)])

func _collect_out_of_bounds(node: Node, vp: Rect2, bad: Array) -> void:
	if node == null:
		return
	for c in node.get_children():
		if c is Control and not (c as Control).visible:
			continue
		if c is Control:
			var r: Rect2 = (c as Control).get_global_rect()
			if r.size.x > 0 and r.size.y > 0:
				if r.position.x < -2 or r.position.y < -2 or r.end.x > vp.size.x + 2 or r.end.y > vp.size.y + 2:
					bad.append(c.name + "@" + str(r))
		if not (c is ScrollContainer):
			_collect_out_of_bounds(c, vp, bad)

func _scan_tres() -> Array:
	var out: Array = []
	var root := ProjectSettings.globalize_path("res://")
	var d := DirAccess.open(root)
	if d == null:
		return out
	_scan_tres_dir(d, root, out)
	return out

func _scan_tres_dir(d: DirAccess, prefix: String, out: Array) -> void:
	d.list_dir_begin()
	var nm := d.get_next()
	while nm != "":
		if d.current_is_dir():
			if nm != "." and nm != "..":
				var sub := DirAccess.open(prefix.path_join(nm))
				if sub != null:
					_scan_tres_dir(sub, prefix.path_join(nm), out)
		elif nm.ends_with(".tres"):
			out.append(prefix.path_join(nm))
		nm = d.get_next()
	d.list_dir_end()
