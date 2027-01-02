extends SceneTree
## MAP1e · 查账 H2 门禁：S0 禁记忆层（可失败的静态 + 接口检查；不动 data_separation 硬编码扫描）
## 运行：Godot --headless --path project/godot --script res://tests/s0_no_memory_gate_test.gd -- --evidence=<dir>
## 口径：S0 运行时代码（project/godot 除 tests/ 与 .godot/）+ S0 配置（project/config/*.json|*.txt）不得引用三层记忆 / 知识库 /
##       记忆星图 / 小剧场骨架的 memory= 字段（标识符 AiMemory/RulesMemory/ai_memory/PromptBuilder/memory_digest/relationship_ledger/
##       short_ring/mid_threshold/budget_chars/persona_core/knowledge_base + 中文 记忆/知识库/小剧场）。
##       运行时接口：model_gateway.build_request() 的 messages 文本、build_state_packet() 与 build_request() 返回字典的键名均不得含 memory/记忆/知识库/小剧场。
##       不在禁令内（S0 自有、已验收）：搭子活性 L2 心跳（aliveness.gd）与 proc_manager 子进程健康心跳——口径按 2026-12-23 host 记忆层裁定：
##       S0 不预埋记忆层/记忆星图，留 S1。门禁带正控：合成样本 `,"memory": {}` 必须被匹配器命中（证明可失败）。

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

const BAN_PATTERNS: Array = [
	"(?i)\\bmemory\\b", "(?i)ai_memory", "(?i)rulesmemory", "(?i)promptbuilder", "(?i)memory_digest", "(?i)relationship_ledger",
	"(?i)short_ring", "(?i)mid_threshold", "(?i)budget_chars", "(?i)persona_core", "(?i)knowledge_base",
	"记忆", "知识库", "小剧场",
]

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			ev_dir = String(a).substr("--evidence=".length())
	call_deferred("_run")

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("s0_no_memory_gate_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _collect(base_abs: String, rel: String, exts: Array, out: Array) -> void:
	var abs_dir := base_abs if rel == "" else base_abs.path_join(rel)
	var d := DirAccess.open(abs_dir)
	if d == null:
		return
	d.list_dir_begin()
	var nm := d.get_next()
	while nm != "":
		if nm.begins_with("."):
			nm = d.get_next()
			continue
		var child_rel := nm if rel == "" else rel.path_join(nm)
		if d.current_is_dir():
			if not (rel == "" and nm == "tests"):
				_collect(base_abs, child_rel, exts, out)
		else:
			var dot := nm.rfind(".")
			var ext := nm.substr(dot + 1).to_lower() if dot >= 0 else ""
			if exts.has(ext):
				out.append(child_rel)
		nm = d.get_next()
	d.list_dir_end()

func _scan_text(text: String) -> Array:
	var hits: Array = []
	for pat in BAN_PATTERNS:
		var rx := RegEx.new()
		if rx.compile(String(pat)) != OK:
			continue
		var m := rx.search(text)
		if m != null:
			hits.append("%s→%s" % [String(pat), m.get_string()])
	return hits

func _scan_files(base_abs: String, files: Array) -> Dictionary:
	var total := 0
	var hit_files := 0
	var first_hits: Array = []
	for rel in files:
		var text := FileAccess.get_file_as_string(base_abs.path_join(String(rel)))
		if text == "":
			continue
		total += 1
		var hs := _scan_text(text)
		if not hs.is_empty():
			hit_files += 1
			if first_hits.size() < 8:
				first_hits.append("%s :: %s" % [String(rel), str(hs)])
	return {"files": total, "hit_files": hit_files, "first_hits": first_hits}

func _collect_keys(v: Variant, prefix: String, out: Array) -> void:
	if typeof(v) == TYPE_DICTIONARY:
		var d: Dictionary = v
		for k in d.keys():
			var kp := String(k)
			out.append(prefix + kp)
			_collect_keys(d[k], prefix + kp + ".", out)
	elif typeof(v) == TYPE_ARRAY:
		var arr: Array = v
		for i in mini(arr.size(), 64):
			_collect_keys(arr[i], prefix + "[%d]." % i, out)

func _run() -> void:
	print("== MAP1e H2 gate: S0 禁记忆层 ==")
	# ---- A. 正控（先证明匹配器会打中）
	var ctl_hits := _scan_text("{\"memory\": {\"short_ring\": 20, \"ledger\": 1}}")
	var ctl_zh := _scan_text("小剧场事件：memory={\"favor\":1} 记忆层")
	check(not ctl_hits.is_empty() and not ctl_zh.is_empty(), "正控：合成样本 memory= / 小剧场 / 记忆层 均被匹配器命中（%s ｜ %s）" % [str(ctl_hits), str(ctl_zh)])

	# ---- B. 静态：S0 运行时代码（res:// 除 tests/）
	var res_abs := ProjectSettings.globalize_path("res://").simplify_path()
	var code_files: Array = []
	_collect(res_abs, "", ["gd", "json", "tscn", "txt", "cfg"], code_files)
	var sc := _scan_files(res_abs, code_files)
	check(sc["files"] >= 30 and int(sc["hit_files"]) == 0, "静态 · S0 运行时代码：扫描 %d 个文件（res:// 除 tests/）→ 命中 %d 个文件%s" % [int(sc["files"]), int(sc["hit_files"]), ("" if (sc["first_hits"] as Array).is_empty() else " :: " + str(sc["first_hits"]))])

	# ---- C. 静态：S0 配置（project/config/*.json|*.txt）
	var cfg_abs := res_abs.path_join("../config").simplify_path()
	var cfg_files: Array = []
	_collect(cfg_abs, "", ["json", "txt"], cfg_files)
	var scc := _scan_files(cfg_abs, cfg_files)
	check(scc["files"] >= 10 and int(scc["hit_files"]) == 0, "静态 · S0 配置：扫描 %d 个文件（project/config）→ 命中 %d 个文件%s" % [int(scc["files"]), int(scc["hit_files"]), ("" if (scc["first_hits"] as Array).is_empty() else " :: " + str(scc["first_hits"]))])

	# ---- D. 接口：运行时提示词 / 状态包不得出现 memory/记忆/知识库/小剧场
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await _frames(8)
	var gw := main.get_node_or_null("ModelGateway") as ModelGateway
	check(gw != null, "接口前置：ModelGateway 在册")
	if gw != null:
		var pkt: Dictionary = gw.build_state_packet()
		var keys: Array = []
		_collect_keys(pkt, "state_packet.", keys)
		var req: Dictionary = gw.build_request("你好", {"event_tag": "搭话"})
		_collect_keys(req, "request.", keys)
		var msg_text := ""
		for m in req.get("messages", []):
			msg_text += String((m as Dictionary).get("content", "")) + "\n"
		var bad_keys: Array = []
		for k in keys:
			if not _scan_text(String(k)).is_empty():
				bad_keys.append(String(k))
		var msg_hits := _scan_text(msg_text)
		check(bad_keys.is_empty() and msg_hits.is_empty(), "接口 · build_state_packet / build_request：键名 %d 个（含嵌套）命中 0；messages 文本 %d 字符命中 0%s" % [keys.size(), msg_text.length(), ("" if (bad_keys.is_empty() and msg_hits.is_empty()) else " :: keys=%s hits=%s" % [str(bad_keys), str(msg_hits)])])
		ev = {"code_files": sc["files"], "code_hit_files": sc["hit_files"], "cfg_files": scc["files"], "cfg_hit_files": scc["hit_files"], "keys_checked": keys.size(), "msg_chars": msg_text.length(), "bad_keys": bad_keys, "msg_hits": msg_hits, "ctl_hits": ctl_hits}
	else:
		ev = {"code_files": sc["files"], "code_hit_files": sc["hit_files"], "cfg_files": scc["files"], "cfg_hit_files": scc["hit_files"], "ctl_hits": ctl_hits}
	print("== MAP1E H2 NO-MEMORY GATE: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	_write_ev()
	main.queue_free()
	await _frames(1)
	quit(0 if fails.is_empty() else 1)