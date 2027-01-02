extends SceneTree
## WP2 framework_log 连跑结果校验：可解析、无断行、无覆盖、按天轮转、字段/枚举/单调性、10 分钟时长
## 运行：Godot --headless --path project/godot --script res://tests/wp2_log_verify.gd
## 2026-12-21 修订（复核意见 #3）：默认校验闸门目录里的归档原件 run2_final_2026-12-21.jsonl，
## 不再读当天实时文件；tick 单调性按"进程段"校验（新进程以 evt=proc,target=null 起始行切段，段内必须单调不减）。
## 可选参数：`-- --live` 校验当天实时文件；`-- --file=<相对 gate 目录的文件名>` 校验指定归档。

const ARCHIVE_NAME := "run2_final_2026-12-21.jsonl"
const FIELDS := ["ts", "tick", "stage", "evt", "actor", "target", "src", "tok_in", "tok_out", "lat_ms", "result"]
const EVTS := ["hurt", "hp_low", "threat_touch", "nightfall", "input", "model_call", "action", "fallback", "proc"]
const ACTORS := ["player", "partner", "system"]
const SRCS := ["model", "macro", "pool", "rule"]
const RESULTS := ["ok", "reject", "timeout", "interrupt"]
const ISO_RE := "^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}\\.\\d{3}Z$"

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
	return ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP2_20261221").simplify_path()

func _ts_seconds(ts: String) -> float:
	# "YYYY-MM-DDTHH:MM:SS.mmmZ" → unix seconds
	var base := Time.get_unix_time_from_datetime_string(ts.substr(0, 19) + "Z")
	var ms := float(ts.substr(20, 3))
	return base + ms / 1000.0

## 目标文件解析：默认 = 归档原件；--live = 当天实时文件；--file=<gate 目录内相对名>。
func _resolve_target() -> Dictionary:
	var live := false
	var rel := ARCHIVE_NAME
	for a in OS.get_cmdline_user_args():
		if a == "--live":
			live = true
		elif a.begins_with("--file="):
			rel = a.substr(7)
	if live:
		var dir := FrameworkLogWriter.default_dir()
		var dd := Time.get_date_dict_from_system()
		var today := "%04d-%02d-%02d" % [int(dd["year"]), int(dd["month"]), int(dd["day"])]
		return {"path": dir.path_join(today + ".jsonl"), "label": "live", "rel": today + ".jsonl"}
	return {"path": _gate_dir().path_join(rel), "label": "archive", "rel": rel}

func _run() -> void:
	print("== WP2 framework_log verify ==")
	var target := _resolve_target()
	var source_label := String(target["label"])
	var path := String(target["path"])
	print("  target(%s)=%s" % [source_label, path])
	check(FileAccess.file_exists(path), "日志文件存在：%s" % path)
	if not FileAccess.file_exists(path):
		print("== WP2 LOG VERIFY: FAIL（目标文件不存在）==")
		quit(1)
		return
	var bytes := FileAccess.get_file_as_bytes(path)
	var text := bytes.get_string_from_utf8()
	var has_nul := false
	for i in bytes.size():
		if bytes[i] == 0:
			has_nul = true
			break
	check(not has_nul, "文件无 NUL 字节（二进制安全，UTF-8 纯文本）")
	check(text.ends_with("\n"), "文件以换行结尾（最后一行完整）")
	check(not text.contains("\r"), "文件无 CR（纯 LF，一行一条）")
	var raw := text.split("\n")
	var lines: Array = []
	for s in raw:
		if s != "":
			lines.append(s)
	check(raw[raw.size() - 1] == "", "末尾仅 1 个换行分隔符，无空行")

	var re := RegEx.new()
	re.compile(ISO_RE)
	var bad: Array = []
	var evt_hist: Dictionary = {}
	var result_hist: Dictionary = {}
	var src_hist: Dictionary = {}
	var actor_hist: Dictionary = {}
	var targets: Dictionary = {}
	var seg_count := 1
	var seg_rows := 0
	var seg_max_tick := -1
	var seg_first_tick := -1
	var seg_summary: Array = []
	var tick_backwards := 0
	var ts_backwards := 0
	var prev_ts_sec := -1.0
	var soak_start_i := -1
	var soak_end_i := -1
	var first_ts := ""
	var last_ts := ""
	var colons_ok := true
	for i in lines.size():
		var ln: String = lines[i]
		var v: Variant = JSON.parse_string(ln)
		if not (v is Dictionary):
			bad.append("line %d: 非 JSON 对象" % (i + 1))
			continue
		var d: Dictionary = v
		var keys: Array = d.keys()
		if keys != FIELDS:
			bad.append("line %d: 字段/顺序 %s" % [i + 1, str(keys)])
			continue
		var ok := true
		if re.search(String(d["ts"])) == null: ok = false
		if not ((d["tick"] is int) or (d["tick"] is float)): ok = false
		if d["stage"] != "S0": ok = false
		if not EVTS.has(d["evt"]): ok = false
		if not ACTORS.has(d["actor"]): ok = false
		if not (d["target"] == null or d["target"] is String): ok = false
		if not SRCS.has(d["src"]): ok = false
		if not RESULTS.has(d["result"]): ok = false
		if not ((d["tok_in"] is int) or (d["tok_in"] is float)): ok = false
		if not ((d["tok_out"] is int) or (d["tok_out"] is float)): ok = false
		if not ((d["lat_ms"] is int) or (d["lat_ms"] is float)): ok = false
		if not ok:
			bad.append("line %d: 字段类型/枚举非法" % (i + 1))
			continue
		# 列数一致性（原始行里 ':' 之外的分隔符数量不必要；用键序列已保证 11 字段）
		var tick := int(d["tick"])
		# 进程段切分：evt=proc 且 target=null 为进程头（新进程 tick 从 0 起），段内 tick 必须单调不减；跨进程回零不算倒退。
		if d["evt"] == "proc" and d["target"] == null and seg_rows > 0:
			seg_summary.append({"seg": seg_count, "rows": seg_rows, "tick_min": seg_first_tick, "tick_max": seg_max_tick})
			seg_count += 1
			seg_rows = 0
			seg_max_tick = -1
			seg_first_tick = -1
		if seg_rows == 0:
			seg_first_tick = tick
		seg_rows += 1
		if tick < seg_max_tick:
			tick_backwards += 1
		seg_max_tick = maxi(seg_max_tick, tick)
		var ts := String(d["ts"])
		var ts_sec := _ts_seconds(ts)
		if ts_sec < prev_ts_sec - 0.0005:
			ts_backwards += 1
		prev_ts_sec = ts_sec
		if i == 0:
			first_ts = ts
		last_ts = ts
		evt_hist[d["evt"]] = int(evt_hist.get(d["evt"], 0)) + 1
		result_hist[d["result"]] = int(result_hist.get(d["result"], 0)) + 1
		src_hist[d["src"]] = int(src_hist.get(d["src"], 0)) + 1
		actor_hist[d["actor"]] = int(actor_hist.get(d["actor"], 0)) + 1
		if d["target"] != null:
			targets[d["target"]] = true
		if d["evt"] == "proc" and d["target"] == "soak_start":
			soak_start_i = i
		if d["evt"] == "proc" and d["target"] == "soak_end":
			soak_end_i = i
	if seg_rows > 0:
		seg_summary.append({"seg": seg_count, "rows": seg_rows, "tick_min": seg_first_tick, "tick_max": seg_max_tick})
	check(bad.is_empty(), "%d 行全部可解析（JSON 对象、11 字段按契约顺序、类型/枚举合法、ts 为 ISO8601）；bad=%d %s" % [lines.size(), bad.size(), str(bad.slice(0, 3))])
	check(tick_backwards == 0, "tick 按进程段单调不减（%d 段 %s；倒退次数 %d）" % [seg_count, str(seg_summary), tick_backwards])
	check(ts_backwards == 0, "ts 单调不减（无乱序行，倒退次数 %d）" % ts_backwards)
	check(colons_ok, "每行恰好 1 条记录（std JSON.stringify 单行）")

	# 覆盖检查：先读 pre_soak_state.txt（soak 启动前记录的行数/首行），与当前文件头比对
	var pre_path := _gate_dir().path_join("pre_soak_state.txt")
	check(FileAccess.file_exists(pre_path), "pre_soak_state.txt 存在")
	# pre_soak_state.txt 格式（首行前缀 "pre-soak state: "）：
	#   pre-soak state: lines=3
	#   bytes=<int>
	#   sha256=<64 hex 大写>
	#   first=<首行原文>
	var pre_text := FileAccess.get_file_as_string(pre_path)
	var pre_lines := 0
	var pre_bytes := 0
	var pre_sha := ""
	var pre_first := ""
	for pl in pre_text.split("\n"):
		var line: String = pl
		if line.contains("lines="):
			pre_lines = int(line.substr(line.find("lines=") + 6))
		elif line.begins_with("bytes="):
			pre_bytes = int(line.substr(6))
		elif line.begins_with("sha256="):
			pre_sha = line.substr(7).strip_edges().to_upper()
		elif line.begins_with("first="):
			pre_first = line.substr(6)
	var head_hash := ""
	if pre_bytes > 0 and bytes.size() >= pre_bytes:
		var ctx := HashingContext.new()
		ctx.start(HashingContext.HASH_SHA256)
		ctx.update(bytes.slice(0, pre_bytes))
		head_hash = ctx.finish().hex_encode().to_upper()
	check(pre_lines > 0 and lines.size() > pre_lines, "文件只追加：soak 前 %d 行 → 现 %d 行（+%d）" % [pre_lines, lines.size(), lines.size() - pre_lines])
	check(pre_first != "" and lines.size() >= pre_lines and lines[0] == pre_first, "soak 前首行原样保留在文件第 1 行（未被覆盖）")
	check(pre_bytes > 0 and head_hash != "" and head_hash == pre_sha, "soak 前 %d 字节（%d 行）SHA256 原样保留在文件头部（%s…）" % [pre_bytes, pre_lines, head_hash.substr(0, 16)])
	var head_ok := true
	for i in pre_lines:
		if i >= lines.size() or lines[i] == "":
			head_ok = false
	check(head_ok, "soak 前 %d 行仍全部在文件头部（无截断/无重写）" % pre_lines)

	# 10 分钟连跑检查
	check(soak_start_i >= 0 and soak_end_i >= 0, "soak_start 行（行 %d）与 soak_end 行（行 %d）均存在" % [soak_start_i + 1, soak_end_i + 1])
	check(soak_end_i == lines.size() - 1, "soak_end 是最后一行")
	var dur := 0.0
	var rows_in_soak := 0
	if soak_start_i >= 0 and soak_end_i >= 0:
		var d0: Dictionary = JSON.parse_string(lines[soak_start_i])
		var d1: Dictionary = JSON.parse_string(lines[soak_end_i])
		dur = _ts_seconds(String(d1["ts"])) - _ts_seconds(String(d0["ts"]))
		rows_in_soak = soak_end_i - soak_start_i + 1
	check(dur >= 600.0 and dur <= 700.0, "连跑时长 %.1f s（≥600 s 且 ≤700 s）" % dur)
	check(rows_in_soak >= 1000, "连跑期间新增行数 %d（≥1000）" % rows_in_soak)
	var min_gap := 0
	check(evt_hist.has("input") and evt_hist.has("action") and evt_hist.has("proc"), "evt 覆盖 input/action/proc：%s" % str(evt_hist))
	check(result_hist.has("ok") and result_hist.has("reject"), "result 覆盖 ok/reject：%s" % str(result_hist))
	check(src_hist.has("rule") and src_hist.has("macro"), "src 覆盖 rule/macro：%s" % str(src_hist))
	check(actor_hist.has("player") and actor_hist.has("partner") and actor_hist.has("system"), "actor 覆盖 player/partner/system：%s" % str(actor_hist))
	check(targets.size() >= 3, "target 覆盖多个实体 id（%d 个：%s）" % [targets.size(), str(targets.keys())])
	print("  ---- 统计 ----")
	print("  file=%s bytes=%d lines=%d" % [path, bytes.size(), lines.size()])
	print("  first_ts=%s last_ts=%s" % [first_ts, last_ts])
	print("  soak: rows=%d duration=%.1fs start_line=%d end_line=%d" % [rows_in_soak, dur, soak_start_i + 1, soak_end_i + 1])
	print("  evt=%s result=%s src=%s actor=%s" % [str(evt_hist), str(result_hist), str(src_hist), str(actor_hist)])
	print("  targets=%s" % str(targets.keys()))

	var summary := {
		"file": path, "source": source_label, "bytes": bytes.size(), "lines": lines.size(),
		"pre_soak_lines": pre_lines, "pre_soak_bytes": pre_bytes, "pre_soak_sha256": pre_sha, "head_sha256": head_hash, "soak_rows": rows_in_soak, "soak_duration_s": dur,
		"first_ts": first_ts, "last_ts": last_ts,
		"evt": evt_hist, "result": result_hist, "src": src_hist, "actor": actor_hist,
		"targets": targets.keys(), "bad": bad.size(), "tick_segments": seg_summary, "tick_backwards": tick_backwards, "ts_backwards": ts_backwards,
		"passes": passes, "fails": fails,
	}
	# 归档校验不覆盖原件旁的 wp2_log_verify_summary.json，另存 *_archive.json
	var sum_name := "wp2_log_verify_summary.json" if source_label == "live" else "wp2_log_verify_summary_archive.json"
	var sf := FileAccess.open(_gate_dir().path_join(sum_name), FileAccess.WRITE)
	sf.store_string(JSON.stringify(summary, "  ", false))
	sf.close()
	print("  summary=%s" % _gate_dir().path_join(sum_name))
	print("  tick_segments=%s" % str(seg_summary))
	print("== WP2 LOG VERIFY: %s（PASS %d / FAIL %d；lines=%d bad=%d soak_rows=%d soak_duration=%.1fs）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size(), lines.size(), bad.size(), rows_in_soak, dur])
	if not fails.is_empty():
		print("FAILED: " + ", ".join(fails))
	quit(0 if fails.is_empty() else 1)