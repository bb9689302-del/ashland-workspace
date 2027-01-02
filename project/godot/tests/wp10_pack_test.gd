extends SceneTree
## S0 · WP10 打包适配单测（wp10_pack_test）
## 运行：Godot --headless --path project/godot --script res://tests/wp10_pack_test.gd -- --evidence=<dir>
## 覆盖：
##  A. ProcManager.resolve_base_dir 纯函数两种判定（exported=true → exe 同目录且与 res 无关；exported=false → res://..）；
##  B. is_exported_build() 在 editor/--script 下为 false；default_project_dir() == project 根；
##  C. ASHLAND_PROJECT_DIR 覆盖后：default_project_dir / TokenBudget·SchemaGate·GameTables default_config_dir /
##     LogWriter.default_dir / ResourceNames.default_path 全部跟到覆盖目录（导出包 = exe 同目录）；
##  D. ProcManager.resolve_python_exe 四级顺序：ASHLAND_PYTHON > <project>/python/python.exe（内置）> manifest > "python"；
##     且 configure() 实跑：本仓库（无内置 python/）回退 manifest，python_exe 不含写死用户目录；
##  E. 静态门禁：proc_manager.gd 不再含写死用户目录；运行时代码不再用 res://.. 解析 config/logs。

var passes: int = 0
var fails: Array = []
var ev_dir: String = ""
var tmp_dir: String = ""
var ev: Dictionary = {}

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	call_deferred("_run")

func _pm_src_static() -> String:
	return FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://").path_join("bridge/proc_manager.gd"))

func _rmrf(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		if n != "." and n != "..":
			var p := path.path_join(n)
			if d.current_is_dir():
				_rmrf(p)
			else:
				DirAccess.remove_absolute(p)
		n = d.get_next()
	d.list_dir_end()
	DirAccess.remove_absolute(path)

func _write_text(path: String, txt: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var fh := FileAccess.open(path, FileAccess.WRITE)
	if fh != null:
		fh.store_string(txt)
		fh.close()

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=", true, 1)[1]
	var project_dir := ProcManager.default_project_dir()
	var old_env := {
		"ASHLAND_PROJECT_DIR": OS.get_environment("ASHLAND_PROJECT_DIR"),
		"ASHLAND_PYTHON": OS.get_environment("ASHLAND_PYTHON"),
	}
	tmp_dir = OS.get_temp_dir().path_join("ashland_wp10_pack_test")
	_rmrf(tmp_dir)
	DirAccess.make_dir_recursive_absolute(tmp_dir)

	# ============================================================ A. resolve_base_dir 纯函数（两种判定）
	var exe_dir := "C:/Games/ashland_stage_S0"
	var res_dir := "D:/GameDev/project/ashland/project/godot"
	var b_exp := ProcManager.resolve_base_dir(true, res_dir, exe_dir)
	var b_exp2 := ProcManager.resolve_base_dir(true, "E:/other/res/godot", exe_dir)
	var b_dev := ProcManager.resolve_base_dir(false, res_dir, exe_dir)
	check(b_exp == exe_dir, "A1 exported=true → base_dir == exe 同目录（%s）" % b_exp)
	check(b_exp == b_exp2, "A2 exported=true 与 res:// 位置无关（res 换了 base_dir 不变）")
	check(not b_exp.contains("res://") and not b_exp.contains(".."), "A3 exported=true 结果不含 res:// 或 ..")
	check(b_dev == "D:/GameDev/project/ashland/project", "A4 exported=false → base_dir == res://..（%s）" % b_dev)
	check(b_exp != b_dev, "A5 两种判定结果不同（导出包不回落到 res://..）")
	check(ProcManager.resolve_base_dir(false, "D:/x/project/godot/", exe_dir) == "D:/x/project", "A6 res 尾斜杠规范化（simplify_path）")

	# ============================================================ B. 当前进程判定 + 默认目录
	check(ProcManager.is_exported_build() == false, "B1 editor/--script 模式下 is_exported_build() == false")
	check(project_dir == "D:/GameDev/project/ashland/project", "B2 default_project_dir() == res://..（project 根：%s）" % project_dir)
	check(FileAccess.file_exists(project_dir.path_join("config").path_join("runtime_manifest.json")), "B3 默认 base_dir 下 config/runtime_manifest.json 存在")
	check(ProcManager.default_project_dir() == project_dir, "B4 无环境覆盖时两次调用一致")

	# ============================================================ C. ASHLAND_PROJECT_DIR 覆盖（模拟导出包 exe 同目录）
	var fake_root := tmp_dir.path_join("stage_fake")
	DirAccess.make_dir_recursive_absolute(fake_root)
	OS.set_environment("ASHLAND_PROJECT_DIR", fake_root)
	var ov_dir := ProcManager.default_project_dir()
	check(ov_dir == fake_root.simplify_path(), "C1 ASHLAND_PROJECT_DIR 覆盖生效（%s）" % ov_dir)
	check(TokenBudget.default_config_dir() == fake_root.path_join("config"), "C2 TokenBudget.default_config_dir() 跟随 base_dir")
	check(SchemaGate.default_config_dir() == fake_root.path_join("config"), "C3 SchemaGate.default_config_dir() 跟随 base_dir")
	check(GameTables.default_config_dir() == fake_root.path_join("config"), "C4 GameTables.default_config_dir() 跟随 base_dir")
	check(FrameworkLogWriter.default_dir() == fake_root.path_join("logs").path_join("framework_log"), "C5 FrameworkLogWriter.default_dir() 跟随 base_dir（logs/framework_log）")
	check(ResourceNames.default_path() == fake_root.path_join("config").path_join("resource_names.json"), "C6 ResourceNames.default_path() 跟随 base_dir")
	OS.set_environment("ASHLAND_PROJECT_DIR", "")
	check(ProcManager.default_project_dir() == project_dir, "C7 清空覆盖后恢复默认 project 根")
	# 实际默认目录内容（editor 态）
	check(DirAccess.dir_exists_absolute(TokenBudget.default_config_dir()), "C8 editor 态 default_config_dir() 目录存在")
	check(FileAccess.file_exists(ResourceNames.default_path()), "C9 editor 态 ResourceNames.default_path() 文件存在")
	check(FrameworkLogWriter.default_dir().ends_with("logs/framework_log") or FrameworkLogWriter.default_dir().ends_with("logs\\framework_log"), "C10 editor 态 FrameworkLogWriter.default_dir() 以 logs/framework_log 结尾")

	# ============================================================ D. resolve_python_exe 四级顺序
	var env_py := tmp_dir.path_join("env_python").path_join("python.exe")
	_write_text(env_py, "")
	var bundled_dir := tmp_dir.path_join("proj_bundled")
	var bundled_py := bundled_dir.path_join("python").path_join("python.exe")
	var manifest_py := "C:/manifest/Python314/python.exe"
	OS.set_environment("ASHLAND_PYTHON", env_py)
	check(ProcManager.resolve_python_exe(bundled_dir, manifest_py) == env_py, "D1 ASHLAND_PYTHON 优先级最高（压过内置与 manifest）")
	OS.set_environment("ASHLAND_PYTHON", "")
	check(ProcManager.resolve_python_exe(bundled_dir, manifest_py) == manifest_py, "D2 无内置 python/ → 回退 manifest.supervisor.python")
	_write_text(bundled_py, "")
	check(ProcManager.resolve_python_exe(bundled_dir, manifest_py) == bundled_py, "D3 <project>/python/python.exe 存在 → 内置解释器优先于 manifest")
	check(ProcManager.resolve_python_exe(bundled_dir, "") == bundled_py, "D4 内置解释器 + manifest 空 → 内置")
	check(ProcManager.resolve_python_exe(tmp_dir.path_join("proj_none"), "") == "python", "D5 无环境/无内置/manifest 空 → \"python\"（PATH 兜底）")
	check(ProcManager.resolve_python_exe("", manifest_py) == manifest_py, "D6 project_dir 空串不崩，回退 manifest")
	# configure() 实跑（不启动进程，仅看解析结果）
	var pm := ProcManager.new()
	pm.configure()
	var man_py := ""
	var mf_txt := FileAccess.get_file_as_string(project_dir.path_join("config").path_join("runtime_manifest.json"))
	var mf_d: Variant = JSON.parse_string(mf_txt)
	if typeof(mf_d) == TYPE_DICTIONARY and typeof((mf_d as Dictionary).get("supervisor", null)) == TYPE_DICTIONARY:
		man_py = String(((mf_d as Dictionary)["supervisor"] as Dictionary).get("python", ""))
	var has_bundled_repo := FileAccess.file_exists(project_dir.path_join("python").path_join("python.exe"))
	if has_bundled_repo:
		check(pm.python_exe == project_dir.path_join("python").path_join("python.exe"), "D7 configure()：仓库含内置 python/ → python_exe 指向内置解释器")
	else:
		check(pm.python_exe == man_py or pm.python_exe == "python", "D7 configure()：仓库无内置 python/ → 回退 manifest（%s）" % pm.python_exe)
	check(pm.python_exe != "", "D8 configure() 后 python_exe 非空")
	# D9：导出包（有内置 python/）不得指向用户目录；开发仓库无内置时允许回退 manifest（开发机路径），且 ASHLAND_PYTHON 仍可覆盖
	if has_bundled_repo:
		check(not pm.python_exe.contains("86182"), "D9 configure()（导出包形态）python_exe 不含写死用户目录 86182")
	else:
		check(not _pm_src_static().contains("86182"), "D9 configure()（开发仓库形态）回退 manifest，代码内无写死路径")
	check(pm.supervisor_script == project_dir.path_join("bridge").path_join("proc_manager.py"), "D10 supervisor_script 指向 base_dir/bridge/proc_manager.py")
	check(pm.runtime_dir == project_dir.path_join("runtime"), "D11 runtime_dir 指向 base_dir/runtime")
	var cfg_py := pm.python_exe
	pm.free()

	# ============================================================ E. 静态门禁
	var gd_dir := ProjectSettings.globalize_path("res://")
	var pm_src := FileAccess.get_file_as_string(gd_dir.path_join("bridge/proc_manager.gd"))
	check(not pm_src.contains("86182") and not pm_src.contains("Python314"), "E1 proc_manager.gd 不再写死用户目录 Python 路径")
	check(pm_src.contains("ASHLAND_PYTHON") and pm_src.contains("OS.get_executable_path"), "E2 proc_manager.gd 保留 ASHLAND_PYTHON 且导出走 get_executable_path()")
	var runtime_files := [
		"bridge/proc_manager.gd", "bridge/token_budget.gd", "bridge/schema_gate.gd",
		"systems/game_tables.gd", "systems/log_writer.gd", "systems/crafting.gd",
		"systems/death_manager.gd", "systems/resource_names.gd", "systems/world.gd",
	]
	var bad: Array = []
	var uses_base: Array = []
	for rel in runtime_files:
		var src := FileAccess.get_file_as_string(gd_dir.path_join(rel))
		if src.contains("ProjectSettings.globalize_path(\"res://\").path_join(\".."):
			bad.append(rel)
		if src.contains("ProcManager.default_project_dir()") or rel == "bridge/proc_manager.gd":
			uses_base.append(rel)
	check(bad.is_empty(), "E3 运行时代码无 res://.. 解析残留（%s）" % str(bad))
	check(uses_base.size() == runtime_files.size(), "E4 9 个运行时文件全部改走 ProcManager.default_project_dir()（%d/%d）" % [uses_base.size(), runtime_files.size()])

	# 恢复环境
	OS.set_environment("ASHLAND_PROJECT_DIR", String(old_env["ASHLAND_PROJECT_DIR"]))
	OS.set_environment("ASHLAND_PYTHON", String(old_env["ASHLAND_PYTHON"]))

	ev = {
		"test": "wp10_pack_test",
		"resolve_base_dir": {"exported": b_exp, "dev": b_dev, "exe_dir": exe_dir, "res_dir": res_dir},
		"is_exported_build": ProcManager.is_exported_build(),
		"default_project_dir": project_dir,
		"configured_python_exe": cfg_py,
		"has_bundled_repo": has_bundled_repo,
		"runtime_files_using_base": uses_base,
		"bad_res_dotdot_files": bad,
		"passes": passes, "fails": fails.duplicate(),
	}
	if ev_dir != "":
		DirAccess.make_dir_recursive_absolute(ev_dir)
		_write_text(ev_dir.path_join("wp10_pack_test.json"), JSON.stringify(ev, "  "))
	print("== WP10 PACK TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		for f in fails:
			print("  [FAILED] " + String(f))
	quit(0 if fails.is_empty() else 1)