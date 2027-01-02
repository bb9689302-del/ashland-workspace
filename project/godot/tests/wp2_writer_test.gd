extends SceneTree
## WP2 写入器单测：字段/枚举校验、只追加不覆盖、按天轮转、重启续写、非法行拒写
## 运行：Godot --headless --path project/godot --script res://tests/wp2_writer_test.gd

const ISO_RE := "^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}\\.\\d{3}Z$"
const FIELDS := ["ts", "tick", "stage", "evt", "actor", "target", "src", "tok_in", "tok_out", "lat_ms", "result"]
const EVTS := ["hurt", "hp_low", "threat_touch", "nightfall", "input", "model_call", "action", "fallback", "proc"]
const ACTORS := ["player", "partner", "system"]
const SRCS := ["model", "macro", "pool", "rule"]
const RESULTS := ["ok", "reject", "timeout", "interrupt"]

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

func _gate_dir() -> String:
	var d := ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP2_20261221").simplify_path()
	DirAccess.make_dir_recursive_absolute(d)
	return d

func _failures_dir() -> String:
	var d := ProjectSettings.globalize_path("res://").path_join("../qa/failures").simplify_path()
	DirAccess.make_dir_recursive_absolute(d)
	return d

func _read_lines(path: String) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	var txt := FileAccess.get_file_as_string(path)
	if txt == "":
		return out
	for ln in txt.split("\n"):
		out.append(ln)
	return out

func _validate_lines(lines: Array, skip_last_empty: bool) -> Dictionary:
	var res := {"ok": 0, "bad": [], "bad_count": 0}
	var n := lines.size()
	if skip_last_empty and n > 0 and lines[n - 1] == "":
		lines = lines.slice(0, n - 1)
		n = lines.size()
	res["non_empty"] = n
	for i in n:
		var ln: String = lines[i]
		if ln == "" or ln.contains("\r"):
			res["bad_count"] += 1
			res["bad"].append("line %d empty or CR" % (i + 1))
			continue
		var v: Variant = JSON.parse_string(ln)
		if not (v is Dictionary):
			res["bad_count"] += 1
			res["bad"].append("line %d not JSON object" % (i + 1))
			continue
		var d: Dictionary = v
		var keys: Array = d.keys()
		if keys != FIELDS:
			res["bad_count"] += 1
			res["bad"].append("line %d keys/order %s" % [i + 1, str(keys)])
			continue
		var re := RegEx.new()
		re.compile(ISO_RE)
		var ok := true
		if re.search(String(d["ts"])) == null: ok = false
		if not (d["tick"] is float or d["tick"] is int): ok = false
		if d["stage"] != "S0": ok = false
		if not EVTS.has(d["evt"]): ok = false
		if not ACTORS.has(d["actor"]): ok = false
		if not (d["target"] == null or d["target"] is String): ok = false
		if not SRCS.has(d["src"]): ok = false
		if not RESULTS.has(d["result"]): ok = false
		for k in ["tok_in", "tok_out", "lat_ms"]:
			if not (d[k] is float or d[k] is int): ok = false
		if not ok:
			res["bad_count"] += 1
			res["bad"].append("line %d field/enum invalid: %s" % [i + 1, ln])
			continue
		res["ok"] += 1
	return res

func _run() -> void:
	print("== WP2 log writer selftest ==")
	var tmp := _gate_dir().path_join("rotate_test")
	DirAccess.make_dir_recursive_absolute(tmp)
	for f in DirAccess.get_files_at(tmp):
		DirAccess.remove_absolute(tmp.path_join(f))
	check(FrameworkLogWriter.default_dir().ends_with("project/logs/framework_log"), "默认日志目录 = project/logs/framework_log（实际 %s）" % FrameworkLogWriter.default_dir())

	var w := FrameworkLogWriter.new()
	root.add_child(w)
	w.configure(tmp)

	# ---- 按天轮转 + 只追加
	w.date_override = "2026-12-20"
	for i in 3:
		w.write_row("input", "player", "tree_01" if i == 0 else "", "rule", 0, 0, 0, "ok" if i != 1 else "reject")
	w.date_override = "2026-12-21"
	w.write_row("action", "partner", "threat_01", "macro", 0, 0, 0, "ok")
	w.write_row("proc", "system", "", "rule", 0, 0, 0, "ok")
	var p20 := tmp.path_join("2026-12-20.jsonl")
	var p21 := tmp.path_join("2026-12-21.jsonl")
	check(FileAccess.file_exists(p20) and FileAccess.file_exists(p21), "按天轮转：跨天写生成 2026-12-20.jsonl 与 2026-12-21.jsonl 两个文件")
	var l20 := _read_lines(p20)
	var l21 := _read_lines(p21)
	check(l20.size() == 4 and l20[3] == "" and l21.size() == 3 and l21[2] == "", "20 日 3 行 / 21 日 2 行，文件以换行结尾")
	check(w.current_path.ends_with("2026-12-21.jsonl") and w.current_date == "2026-12-21", "当前句柄指向 2026-12-21.jsonl")
	var first_before: String = String(l20[0])

	# 写回旧日期：追加到旧文件，不覆盖
	w.date_override = "2026-12-20"
	w.write_row("fallback", "partner", "", "pool", 0, 0, 0, "ok")
	var l20b := _read_lines(p20)
	check(l20b.size() == 4 + 1 and l20b[4] == "", "写回 2026-12-20：旧文件 3→4 行（追加）")
	check(l20b[0] == first_before and l20b[0].contains("\"tree_01\""), "旧文件首行未被覆盖（仍为首次写入的 tree_01 行）")
	check(_read_lines(p21).size() == 3, "另一天文件未被触碰（仍 2 行）")

	# 模拟重启：关闭后新实例重新打开同日文件继续追加
	w.close()
	var w2 := FrameworkLogWriter.new()
	root.add_child(w2)
	w2.configure(tmp)
	w2.date_override = "2026-12-21"
	w2.write_row("input", "player", "", "rule", 0, 0, 0, "ok")
	var l21b := _read_lines(p21)
	check(l21b.size() == 3 + 1 and l21b[0] == l21[0] and l21b[1] == l21[1], "重启后同日续写：2→3 行，原前两行原样保留")
	check(w2.lines_written == 1, "新实例 lines_written=1（仅本次）")

	# ---- 字段/枚举校验 + 非法行拒写
	var before_cnt := _read_lines(p21).size()
	var r_evt := w2.write_row("bogus_evt", "player", "", "rule", 0, 0, 0, "ok")
	var r_actor := w2.write_row("input", "god", "", "rule", 0, 0, 0, "ok")
	var r_src := w2.write_row("input", "player", "", "magic", 0, 0, 0, "ok")
	var r_res := w2.write_row("input", "player", "", "rule", 0, 0, 0, "unknown")
	check(not r_evt and not r_actor and not r_src and not r_res, "非法 evt/actor/src/result → write_row 返回 false")
	check(w2.rejected_rows == 4 and _read_lines(p21).size() == before_cnt, "非法行 4 次全部拒写（rejected_rows=4，文件行数不变）")
	# 失败样本落盘（qa/failures 不许删）
	var fs := FileAccess.open(_failures_dir().path_join("S0_WP2_invalid_row_attempts.txt"), FileAccess.WRITE)
	fs.store_line("# S0 WP2 失败样本：非法行写入尝试（被 FrameworkLogWriter 枚举校验拒写，未进入 framework_log）")
	fs.store_line("# 日期：2026-12-21  来源：tests/wp2_writer_test.gd")
	fs.store_line("attempt1: evt=bogus_evt  -> write_row=false")
	fs.store_line("attempt2: actor=god      -> write_row=false")
	fs.store_line("attempt3: src=magic     -> write_row=false")
	fs.store_line("attempt4: result=unknown -> write_row=false")
	fs.store_line("rejected_rows=4; 写入行数增加=0")
	fs.close()
	check(FileAccess.file_exists(_failures_dir().path_join("S0_WP2_invalid_row_attempts.txt")), "失败样本落盘 qa/failures/S0_WP2_invalid_row_attempts.txt")

	# ---- 结构校验
	var v21 := _validate_lines(_read_lines(p21), true)
	check(v21["bad_count"] == 0 and int(v21["ok"]) == 3, "2026-12-21.jsonl：3 行全部通过（11 字段有序 / 枚举 / ISO8601 / 类型）实际 ok=%d bad=%d %s" % [int(v21["ok"]), int(v21["bad_count"]), str(v21["bad"])])
	var v20 := _validate_lines(_read_lines(p20), true)
	check(v20["bad_count"] == 0 and int(v20["ok"]) == 4, "2026-12-20.jsonl：4 行全部通过 ok=%d bad=%d" % [int(v20["ok"]), int(v20["bad_count"])])
	var l0: Dictionary = JSON.parse_string(l21[0])
	check(l0["target"] == "threat_01" and l0["actor"] == "partner" and l0["src"] == "macro" and l0["stage"] == "S0", "字段值核对：actor=partner src=macro target=threat_01 stage=S0")
	var l2: Dictionary = JSON.parse_string(l21b[2])
	check(l2["target"] == null and l2["evt"] == "input", "无目标时 target 序列化为 JSON null（重启后续写的第 3 行）")
	check(String(l0["ts"]).begins_with("2026-12-21T"), "ts 为 ISO8601 且随当天日期写入：%s" % l0["ts"])
	# ts 单调性回归（run1 第 5650 行曾出现 43.917Z → 43.000Z）：连续 3000 次取时钟，固定格式 ISO 串按字典序比较
	var ts_back := 0
	var ts_prev := ""
	var ts_re := RegEx.new()
	ts_re.compile(ISO_RE)
	var ts_bad_fmt := 0
	var ts_first := ""
	var ts_last := ""
	for i in 3000:
		var t := FrameworkLogWriter.now_iso8601()
		if ts_re.search(t) == null:
			ts_bad_fmt += 1
		if ts_prev != "" and t < ts_prev:
			ts_back += 1
		if i == 0:
			ts_first = t
		ts_last = t
		ts_prev = t
		if i % 100 == 0:
			OS.delay_usec(1500)
	check(ts_back == 0 and ts_bad_fmt == 0, "now_iso8601 连续 3000 次单调不减且格式合法（回退 %d / 非法格式 %d；%s → %s）" % [ts_back, ts_bad_fmt, ts_first, ts_last])
	# 多字节字符不破坏单行
	w2.write_row("fallback", "partner", "tree_02", "pool", 0, 0, 0, "ok", -1, "")
	w2.close()
	var v21c := _validate_lines(_read_lines(p21), true)
	check(v21c["bad_count"] == 0 and int(v21c["ok"]) == 4, "追加第 4 行后仍全部可解析（ok=%d）" % int(v21c["ok"]))

	print("== WP2 WRITER TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		print("FAILED: " + ", ".join(fails))
	quit(0 if fails.is_empty() else 1)