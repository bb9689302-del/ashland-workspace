extends SceneTree
## S1-A #8 Esc 菜单验收测试（headless，不打真网）。
## 覆盖：EscMenu 开合 / 主菜单·设置·开发工具子页切换；开发工具子页可打开模型配置窗与 Token 流水窗；
##      dev 入口默认不在 HUD 常驻；设置开关 show_dev_shortcut 切换后露出快捷入口；菜单自身不绑键盘键。
## 运行：Godot --headless --path project/godot --script res://tests/s1_esc_menu_test.gd -- --evidence=<dir>

var passes: int = 0
var fails: Array = []
var ev_dir: String = ""
var project_dir: String = ""

var hud: S0Hud = null
var mui: ModelConfigUi = null
var lui: TokenLedgerUi = null
var esc: EscMenu = null

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	call_deferred("_run")

func _write_text(path: String, txt: String) -> void:
	var fh := FileAccess.open(path, FileAccess.WRITE)
	if fh != null:
		fh.store_string(txt)
		fh.close()

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=", true, 1)[1]
	project_dir = ProcManager.default_project_dir()
	GameTables.reload_shared(project_dir)
	print("== S1 ESC MENU TEST ==")

	hud = S0Hud.new()
	root.add_child(hud)
	await process_frame

	mui = ModelConfigUi.new()
	mui.name = "ModelConfigUi"
	root.add_child(mui)
	await process_frame
	mui.configure(null)

	lui = TokenLedgerUi.new()
	lui.name = "TokenLedgerUi"
	root.add_child(lui)
	await process_frame
	lui.configure(null)

	# ============================================================ §1 默认不常驻 HUD
	print("-- §1 dev 入口默认不在 HUD 常驻")
	var m_btn := mui.get_node_or_null("ModelConfigToggle") as Button
	var l_btn := lui.get_node_or_null("TokenLedgerToggle") as Button
	check(m_btn is Button and not m_btn.visible, "模型配置常驻按钮默认隐藏（不占 HUD）")
	check(l_btn is Button and not l_btn.visible, "Token 流水常驻按钮默认隐藏（不占 HUD）")

	# ============================================================ §2 EscMenu 开合 / 页面切换
	print("-- §2 EscMenu 开合 / 主菜单·设置·开发工具子页")
	esc = EscMenu.new()
	esc.name = "EscMenu"
	root.add_child(esc)
	await process_frame
	esc.configure(hud, mui, lui)

	check(not esc.is_open(), "初始：菜单关闭")
	check(bool(esc.get_state().get("show_dev_shortcut", true)) == false, "初始：show_dev_shortcut=false")
	check(bool(esc.get_state().get("has_model_ui", false)) and bool(esc.get_state().get("has_ledger_ui", false)), "configure 注入模型配置/Token 流水引用")

	esc.open()
	check(esc.is_open(), "open()：菜单打开")
	check(String(esc.get_state().get("page", "")) == "main", "默认页：main")

	esc.click_settings()
	check(String(esc.get_state().get("page", "")) == "settings", "进设置页：settings")
	esc.click_dev_tab()
	check(String(esc.get_state().get("page", "")) == "dev", "进开发工具子页：dev")
	esc.click_back()
	check(String(esc.get_state().get("page", "")) == "main", "返回主菜单：main")

	# ============================================================ §3 开发工具子页打开两个窗口
	print("-- §3 开发工具子页 → 模型配置 / Token 流水")
	esc.click_dev_tab()
	esc.click_open_model()
	check(mui.is_open(), "点「模型配置」→ 模型配置窗打开")
	esc.click_open_ledger()
	check(lui.is_open(), "点「Token 流水」→ Token 流水窗打开")
	# 程序化 toggle/open 入口保留
	mui.toggle("test")
	check(not mui.is_open(), "ModelConfigUi.toggle() 程序化入口保留（再点关闭）")
	lui.close()
	check(not lui.is_open(), "TokenLedgerUi.close() 程序化入口保留")

	# ============================================================ §4 设置开关：show_dev_shortcut 控制快捷入口
	print("-- §4 设置开关 show_dev_shortcut：切换后露出/隐藏快捷入口")
	esc.click_settings()
	check(not m_btn.visible and not l_btn.visible, "开关关：常驻按钮隐藏")
	esc.toggle_show_dev_shortcut()
	check(bool(esc.get_state().get("show_dev_shortcut", false)) == true, "toggle 后：show_dev_shortcut=true")
	check(m_btn.visible and l_btn.visible, "开关开：模型配置/Token 流水快捷入口露出")
	esc.toggle_show_dev_shortcut()
	check(bool(esc.get_state().get("show_dev_shortcut", false)) == false, "再 toggle：show_dev_shortcut=false")
	check(not m_btn.visible and not l_btn.visible, "开关关：快捷入口重新隐藏")

	esc.close()
	check(not esc.is_open(), "close()：菜单关闭")

	# ============================================================ 证据落盘
	if ev_dir != "":
		DirAccess.make_dir_recursive_absolute(ev_dir)
		var ev := {
			"test": "s1_esc_menu_test",
			"passes": passes,
			"fails": fails.duplicate(),
			"state": esc.get_state(),
			"model_ui_open": mui.is_open(),
			"ledger_ui_open": lui.is_open(),
		}
		_write_text(ev_dir.path_join("s1_esc_menu_test.json"), JSON.stringify(ev, "  "))

	print("== S1 ESC MENU TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		for f in fails:
			print("  [FAILED] " + String(f))
	quit(0 if fails.is_empty() else 1)
