extends SceneTree
## B0 存档地基断言（A-090-ENG §二 B0；A-092-PLAY §3 回退约定为测试输入）：
##   A 注册+写节 → 落盘（写→校验→改名）；B 新实例读档回读一致；
##   C 损坏文件 → bad_json + 回退默认值 + warns；D 版本不符 → version_mismatch + 回退默认值；D2 未知节记 warn 不吞档；
##   E 节流：未 dirty 跳过 / dirty 落盘 / 间隔未到跳过 / 间隔已到落盘。
## 运行：Godot --headless --path project/godot --script res://tests/s2_save_test.gd -- --save-dir=<abs tmp dir> [--evidence=<dir>]

var passes: int = 0
var fails: Array[String] = []

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	print("== B0 s2_save_test（写→读→损坏→回退 + 节流）==")
	var dir := ""
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--save-dir="):
			dir = String(a).substr("--save-dir=".length())
	if dir == "":
		dir = "user://save_test_b0"
	DirAccess.remove_absolute(dir.path_join(SaveManager.SAVE_FILE))
	DirAccess.remove_absolute(dir.path_join(SaveManager.SAVE_FILE) + ".tmp")

	# ---------------- A. 注册 + 写节 + 落盘
	print("-- A. 注册/写节/落盘")
	var sm := SaveManager.new(dir)
	sm.register_section("s2_markers", {"v": 1, "list": []})
	sm.register_section("s2_settings", {"volume": 0})
	var sec := sm.section("s2_markers").duplicate(true)
	sec["list"] = [{"id": 1}]
	sm.write_section("s2_markers", sec)
	check(sm.dirty, "write_section 置 dirty")
	var r1 := sm.save_to_disk(1000)
	check(bool(r1.get("ok", false)), "save_to_disk ok")
	check(FileAccess.file_exists(String(r1.get("path", ""))), "存档文件已生成")
	check(not FileAccess.file_exists(String(r1.get("path", "")) + ".tmp"), "临时文件已改名（原子写）")
	check(not sm.dirty, "落盘后 dirty 复位")

	# ---------------- B. 新实例读档回读一致
	print("-- B. 读档回读")
	var sm2 := SaveManager.new(dir)
	sm2.register_section("s2_markers", {"v": 1, "list": []})
	sm2.register_section("s2_settings", {"volume": 0})
	var rb := sm2.load_from_disk()
	check(String(rb.get("status", "")) == "ok", "load status ok")
	check(sm2.section("s2_markers").get("list", []).size() == 1, "s2_markers 覆写值回读一致")
	check(int(sm2.section("s2_settings").get("volume", -1)) == 0, "未覆写节=注册默认值")
	check(not sm2.dirty, "读档后 dirty=false")

	# ---------------- C. 损坏文件 → bad_json + 回退默认
	print("-- C. 损坏→回退")
	var fp := dir.path_join(SaveManager.SAVE_FILE)
	var f := FileAccess.open(fp, FileAccess.WRITE)
	f.store_string("{not valid json!!!")
	f.close()
	var sm3 := SaveManager.new(dir)
	sm3.register_section("s2_markers", {"v": 1, "list": []})
	var rc := sm3.load_from_disk()
	check(String(rc.get("status", "")) == "bad_json", "损坏→status bad_json")
	check(sm3.warns.size() > 0 and String(sm3.warns[0]).begins_with("bad_json"), "warns 记录 bad_json（_warn 口径）")
	check((sm3.section("s2_markers").get("list", []) as Array).is_empty(), "损坏→回退注册默认值（不崩）")

	# ---------------- D. 版本不符 → version_mismatch + 回退默认
	print("-- D. 版本不符→回退")
	var f2 := FileAccess.open(fp, FileAccess.WRITE)
	f2.store_string(JSON.stringify({"schema_version": "s2_save/0-old", "sections": {"s2_markers": {"v": 9, "list": [1, 2, 3]}}}))
	f2.close()
	var sm4 := SaveManager.new(dir)
	sm4.register_section("s2_markers", {"v": 1, "list": []})
	var rd := sm4.load_from_disk()
	check(String(rd.get("status", "")) == "version_mismatch", "版本不符→status version_mismatch")
	check(String(rd.get("got", "")) == "s2_save/0-old", "回执带 got 版本")
	check(int(sm4.section("s2_markers").get("v", -1)) == 1, "版本不符→回退默认值（旧档不误读）")
	check(sm4.warns.size() > 0 and String(sm4.warns[0]).begins_with("version_mismatch"), "warns 记录 version_mismatch")

	# ---------------- D2. 未知节 → 记 warn 不吞档
	print("-- D2. 未知节")
	var f3 := FileAccess.open(fp, FileAccess.WRITE)
	f3.store_string(JSON.stringify({"schema_version": SaveManager.SAVE_SCHEMA_VERSION, "sections": {"s2_markers": {"v": 2, "list": [7]}, "s2_unknown_future": {"x": 1}}}))
	f3.close()
	var sm5 := SaveManager.new(dir)
	sm5.register_section("s2_markers", {"v": 1, "list": []})
	var ru := sm5.load_from_disk()
	check(String(ru.get("status", "")) == "ok", "含未知节→status ok")
	check(int(sm5.section("s2_markers").get("v", -1)) == 2, "已知节正常回读")
	check(sm5.warns.has("unknown_section:s2_unknown_future"), "未知节记 unknown_section warn（前瞻兼容）")

	# ---------------- E. 节流
	print("-- E. 节流")
	var sm6 := SaveManager.new(dir)
	sm6.register_section("s2_markers", {"v": 1, "list": []})
	check(sm6.tick_autosave(1000).is_empty(), "未 dirty → tick 跳过")
	sm6.mark_dirty()
	check(not sm6.tick_autosave(1000).is_empty(), "dirty → tick 落盘（首存不受间隔限制）")
	sm6.mark_dirty()
	check(sm6.tick_autosave(1001).is_empty(), "间隔未到（< AUTOSAVE_MIN_INTERVAL_MS）→ 跳过")
	check(not sm6.tick_autosave(1000 + SaveManager.AUTOSAVE_MIN_INTERVAL_MS).is_empty(), "间隔已到 → 落盘")
	sm6.mark_dirty()
	sm6.restore_defaults()
	check(not sm6.dirty, "restore_defaults 复位 dirty")

	# ---------------- 汇总
	print("== s2_save_test: pass=%d fail=%d ==" % [passes, fails.size()])
	DirAccess.remove_absolute(fp)
	DirAccess.remove_absolute(dir)
	var ev_dir := ""
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			ev_dir = String(a).substr("--evidence=".length())
	if ev_dir != "":
		DirAccess.make_dir_recursive_absolute(ev_dir)
		var ef := FileAccess.open(ev_dir.path_join("s2_save_test.json"), FileAccess.WRITE)
		if ef != null:
			ef.store_string(JSON.stringify({"passes": passes, "fails": fails}, "  ", false))
	quit(0 if fails.is_empty() else 1)
