extends SceneTree
## S0 WP8 真 LLM 10 分钟 soak（≥600 真实秒，真 llama-server + 真 Aliveness）：四层通道 / 双槽 / 防偷懒后检 / 六项量化门槛
## 运行：Godot --headless --path project/godot --script res://tests/wp8_soak_test.gd -- --with-llm --with-aliveness --evidence=<dir>
## 脚本化刺激：L3 玩家发言 ×8（t=12/72/132/192/252/312/372/432 s，第 3 句「刚才那句记住没」= 指代软断言）
##             L1 事件 ×7：吹哨 G 真键 ×2（42/342 s）、hurt ×2（102/402 s hp-12）、threat_touch（222 s 把威胁挪到玩家身边，3.5 s 后挪回）、
##                         hp_low（462 s hp=28，5 s 后回到 62）、nightfall（EventV0 自然触发：游戏时钟到 daylight−pre_warn=240 s）
##             L2 主动 = Aliveness 自己的心跳（≥45 s 间隔、kinds 轮转 chatter→observe→remind、同类冷却、10 min 窗口 ≤8、日预算 25/480 s）
## 证据：wp8_soak_summary.json / wp8_soak_lines.json / wp8_soak_rounds.json / wp8_soak_fallbacks.json / wp8_soak_violations.json /
##       wp8_prompt_metrics.jsonl / wp8_load_snapshot.json / wp8_soak_gates.json / wp8_soak_prompt_scan.json

const TOTAL_MS := 600000
const ANTI_WORDS: Array = ["别抄", "不要复读", "禁止重复", "不要重复", "不许重复", "别复读", "不要抄"]

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var main: Node = null
var gw: ModelGateway = null
var alive: Aliveness = null
var partner: PartnerEntity = null
var player: Entity = null
var api: EntityAPI = null
var ev0: EventV0 = null
var fb_pool: FallbackPool = null
var ai_ops: AiOpsChannel = null
var lw: FrameworkLogWriter = null
var input_layer: InputMapLayer = null
var pm: ProcManager = null
var log_path: String = ""
var log_before: int = 0
var pool_all: Array = []
var steps_log: Array = []
var t0: int = 0
var sampler_pid: int = -1
var sampler_out: String = ""

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	call_deferred("_run")

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait(ms: int) -> void:
	var s := Time.get_ticks_msec()
	while Time.get_ticks_msec() - s < ms:
		await process_frame

func _read_lines(path: String) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	for ln in FileAccess.get_file_as_string(path).split("\n"):
		if String(ln).strip_edges() != "":
			out.append(String(ln))
	return out

func _rows() -> Array:
	var out: Array = []
	var lines := _read_lines(log_path)
	for i in range(log_before, lines.size()):
		var v: Variant = JSON.parse_string(String(lines[i]))
		if typeof(v) == TYPE_DICTIONARY:
			out.append(v)
	return out

func _write_json(path: String, data: Variant) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "  ", false))
		f.close()

func _write_jsonl(path: String, rows: Array) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		for r in rows:
			f.store_string(JSON.stringify(r) + "\n")
		f.close()

func key_tap(k: int) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		ev.keycode = k
		ev.pressed = pressed
		Input.parse_input_event(ev)
		Input.flush_buffered_events()

func _project_dir() -> String:
	return ProjectSettings.globalize_path("res://").path_join("..").simplify_path()

func _python_exe() -> String:
	var env_py := OS.get_environment("ASHLAND_PYTHON")
	if env_py != "":
		return env_py
	var mf := _project_dir().path_join("config/runtime_manifest.json")
	if FileAccess.file_exists(mf):
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(mf))
		if typeof(v) == TYPE_DICTIONARY and (v as Dictionary).has("supervisor"):
			var sm: Dictionary = (v as Dictionary)["supervisor"]
			if sm.has("python") and FileAccess.file_exists(String(sm["python"])):
				return String(sm["python"])
	return "python"

func _load_snapshot(tag: String, el_ms: int) -> Dictionary:
	var samples: Array = []
	for ln in _read_lines(sampler_out):
		var v: Variant = JSON.parse_string(String(ln))
		if typeof(v) == TYPE_DICTIONARY:
			samples.append(v)
	var last: Dictionary = samples[samples.size() - 1] if not samples.is_empty() else {}
	return {"tag": tag, "at_ms": el_ms, "at_s": int(el_ms / 1000), "samples": samples.size(), "last": last}

func _pct(sorted_vals: Array, q: float) -> float:
	if sorted_vals.is_empty():
		return -1.0
	var idx := int(round(q * float(sorted_vals.size() - 1)))
	idx = clampi(idx, 0, sorted_vals.size() - 1)
	return float(sorted_vals[idx])

func _find_threat() -> Entity:
	if api == null:
		return null
	for e in api.all():
		if e != null and is_instance_valid(e) and e.entity_kind == "threat" and float(e.state.get("hp", 100.0)) > 0.0:
			return e
	return null

# ================================================================== 主流程

func _run() -> void:
	var with_llm := false
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
		if s == "--with-llm":
			with_llm = true
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP8_20261222").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	print("== WP8 SOAK TEST（真 LLM ≥600 s）evidence=%s with_llm=%s ==" % [ev_dir, str(with_llm)])
	if not with_llm:
		print("WP8 SOAK TEST: 需要 --with-llm（真 llama-server）")
		quit(2)
		return

	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(4)
	gw = main.get_node_or_null("ModelGateway") as ModelGateway
	alive = main.get_node_or_null("Aliveness") as Aliveness
	partner = main.get_node_or_null("Entities/Partner") as PartnerEntity
	player = main.get_node_or_null("Entities/Player") as Entity
	api = main.get_node_or_null("EntityAPI") as EntityAPI
	ev0 = main.get_node_or_null("EventV0") as EventV0
	fb_pool = main.get_node_or_null("FallbackPool") as FallbackPool
	ai_ops = main.get_node_or_null("AiOps") as AiOpsChannel
	lw = main.get_node_or_null("LogWriter") as FrameworkLogWriter
	input_layer = main.get_node_or_null("InputLayer") as InputMapLayer
	pm = main.get_node_or_null("ProcManager") as ProcManager
	if gw == null or alive == null or partner == null or player == null or api == null or ev0 == null or fb_pool == null or ai_ops == null or lw == null or input_layer == null or pm == null:
		check(false, "main.tscn 装配缺节点")
		quit(1)
		return
	log_path = lw.current_path
	log_before = _read_lines(log_path).size()
	for sc in fb_pool.scenes.keys():
		for s in (fb_pool.scenes[sc] as Array):
			pool_all.append(String(s))
	check(gw.manual_submit == false, "真实模式：gateway.manual_submit=false（真打 llama-server）")
	check(alive.enabled and alive.auto_proactive, "Aliveness 已启用且自动心跳开（--with-aliveness）")
	check(ev0.enabled and ev0.auto_time, "EventV0 自动检测/自动时钟开（hurt/hp_low/threat_touch/nightfall 自然触发）")
	print("  proc_manager.state=%s port=%d pid=%d prefix_est=%d prefix_sha256=%s" % [pm.state, pm.port, pm.llama_pid, gw.prefix_est, gw.prefix_sha256.substr(0, 16)])

	# 负载采样器
	sampler_out = ev_dir.path_join("load_sampler.jsonl")
	if FileAccess.file_exists(sampler_out):
		DirAccess.remove_absolute(sampler_out)
	sampler_pid = OS.create_process(_python_exe(), PackedStringArray(["-u", _project_dir().path_join("qa/tools/load_sampler.py"), "--out", sampler_out, "--interval", "2.0", "--max-seconds", "1500"]))
	print("  load_sampler pid=%d out=%s" % [sampler_pid, sampler_out])

	# 等 llama-server 就绪（proc_manager 握手 ≤90 s）
	var w0 := Time.get_ticks_msec()
	while pm.state != ProcManager.STATE_RUNNING and pm.state != ProcManager.STATE_REJECTED and pm.state != ProcManager.STATE_FAILED and Time.get_ticks_msec() - w0 < 90000:
		await process_frame
	if pm.state != ProcManager.STATE_RUNNING:
		check(false, "llama-server 未就绪（state=%s port=%d）" % [pm.state, pm.port])
		_dump_early()
		quit(1)
		return
	check(pm.port > 0 and pm.llama_pid > 0, "llama-server 就绪：port=%d pid=%d（握手 %d ms）" % [pm.port, pm.llama_pid, Time.get_ticks_msec() - w0])
	await _wait(1200)

	var load_pre := _load_snapshot("pre", 0)
	t0 = Time.get_ticks_msec()
	alive.clear_clock()   # 真实时钟
	print("  soak 开始 t0=%d（真实时钟）" % t0)

	var steps: Array = [
		{"t": 12, "op": "say", "arg": "你饿不饿？"},
		{"t": 42, "op": "whistle"},
		{"t": 72, "op": "say", "arg": "天要黑了"},
		{"t": 102, "op": "hurt"},
		{"t": 132, "op": "say", "arg": "刚才那句记住没"},
		{"t": 192, "op": "say", "arg": "往哪边走好"},
		{"t": 222, "op": "threat_touch"},
		{"t": 252, "op": "say", "arg": "包里还有吃的吗"},
		{"t": 312, "op": "say", "arg": "你累不累"},
		{"t": 342, "op": "whistle"},
		{"t": 372, "op": "say", "arg": "血还够用吗"},
		{"t": 402, "op": "hurt"},
		{"t": 432, "op": "say", "arg": "待会儿回营地"},
		{"t": 462, "op": "hp_low"},
	]
	var delayed: Array = []
	var load_mid: Dictionary = {}
	var last_print_s := -10

	while true:
		var now := Time.get_ticks_msec()
		var el := now - t0
		# 延时恢复（威胁挪回 / hp 回升）
		var keep: Array = []
		for d in delayed:
			if now >= int((d as Dictionary).get("at_ms", 0)):
				var op := String((d as Dictionary).get("op", ""))
				if op == "threat_release":
					var th: Entity = _find_threat()
					if th != null:
						th.pos = (d as Dictionary).get("orig_pos", th.pos)
					steps_log.append({"at_s": int(el / 1000), "op": "threat_release", "ok": th != null})
				elif op == "hp_restore":
					player.state["hp"] = 62.0
					steps_log.append({"at_s": int(el / 1000), "op": "hp_restore", "hp": player.state["hp"]})
			else:
				keep.append(d)
		delayed = keep
		# 下一个脚本步骤到点 → 先等当前轮结束（不撞正在跑的 L1/L2/L3），再执行
		if not steps.is_empty() and el >= int((steps[0] as Dictionary).get("t", 0)) * 1000:
			var w1 := Time.get_ticks_msec()
			while alive._active.size() > 0 and Time.get_ticks_msec() - w1 < 4000:
				await process_frame
			var st: Dictionary = steps.pop_front()
			var op := String(st.get("op", ""))
			var el_s := int((Time.get_ticks_msec() - t0) / 1000)
			match op:
				"say":
					var rno: int = alive.say_player(String(st.get("arg", "")))
					steps_log.append({"at_s": el_s, "op": "say", "arg": String(st.get("arg", "")), "round": rno, "ok": rno > 0})
					print("  [t=%ds] L3 玩家说「%s」→ round r%d" % [el_s, String(st.get("arg", "")), rno])
				"whistle":
					var ops0 := ai_ops.ops_log.size()
					key_tap(KEY_G)
					await _frames(2)
					var ok_g := ai_ops.ops_log.size() > ops0 and String((ai_ops.ops_log[ai_ops.ops_log.size() - 1] as Dictionary).get("op", "")) == "whistle"
					steps_log.append({"at_s": el_s, "op": "whistle", "ok": ok_g})
					print("  [t=%ds] G 吹哨 → ok=%s" % [el_s, str(ok_g)])
				"hurt":
					player.state["hp"] = float(player.state.get("hp", 100.0)) - 12.0
					steps_log.append({"at_s": el_s, "op": "hurt", "hp_after": player.state["hp"]})
					print("  [t=%ds] hurt 注入：hp→%.1f" % [el_s, float(player.state["hp"])])
				"hp_low":
					player.state["hp"] = 28.0
					delayed.append({"at_ms": Time.get_ticks_msec() + 5000, "op": "hp_restore"})
					steps_log.append({"at_s": el_s, "op": "hp_low", "hp_after": 28.0})
					print("  [t=%ds] hp_low 注入：hp→28.0（5 s 后回到 62）" % el_s)
				"threat_touch":
					var th2: Entity = _find_threat()
					if th2 != null:
						var orig := th2.pos
						th2.pos = player.pos + Vector2(14.0, 0.0)
						delayed.append({"at_ms": Time.get_ticks_msec() + 3500, "op": "threat_release", "orig_pos": orig})
						steps_log.append({"at_s": el_s, "op": "threat_touch", "threat": String(th2.id), "orig_pos": [orig.x, orig.y], "ok": true})
						print("  [t=%ds] threat_touch 注入：%s 挪到玩家身边 14 px（3.5 s 后挪回）" % [el_s, String(th2.id)])
					else:
						steps_log.append({"at_s": el_s, "op": "threat_touch", "ok": false})
						print("  [t=%ds] threat_touch 注入失败：无存活 threat" % el_s)
		if load_mid.is_empty() and el >= 300000:
			load_mid = _load_snapshot("mid", el)
		var el_s2 := int(el / 1000)
		if el_s2 >= last_print_s + 30:
			last_print_s = el_s2
			print("  [t=%ds] 进展：rounds=%d accepted=%d normal=%d pool_sub=%d violations=%d proactive_ok=%d budget=%d/%d active=%d el=%d ms" % [el_s2, alive.rounds.size(), alive.accepted_rounds, alive.normal_return_rounds, alive.pool_substituted, alive.violations.size(), alive.proactive_success, alive._budget_spent, alive._budget_limit(), alive._active.size(), el])
		if el >= TOTAL_MS and steps.is_empty() and delayed.is_empty():
			break
		await process_frame

	# 收尾：等在途轮（含 8 s 事后补生成）结束
	var w2 := Time.get_ticks_msec()
	while alive._active.size() > 0 and Time.get_ticks_msec() - w2 < 14000:
		await process_frame
	var el_end := Time.get_ticks_msec() - t0
	var load_post := _load_snapshot("post", el_end)
	if load_mid.is_empty():
		load_mid = _load_snapshot("mid", el_end)
	print("  soak 结束：elapsed=%d ms（≥600000: %s）" % [el_end, str(el_end >= TOTAL_MS)])

	# ============================================================ 汇总 + 六门槛
	print("")
	print("================ WP8 SOAK 汇总 ================")
	var snap: Dictionary = alive.snapshot()
	var rows: Array = alive.prompt_metrics
	var gsum: Dictionary = alive.gate_metrics()
	var all_rounds: Array = alive.rounds
	# 1) prompt 硬指标：668 违约 0 / 池句进 prompt 0 / 前缀恒等 / 防偷懒词 0
	var cap_over := 0
	var cap_max := 0
	var sha_set: Dictionary = {}
	var pool_in_prompt := 0
	var anti_in_prompt := 0
	for e in gw.submitted_log:
		var built: Dictionary = e.get("built", {})
		var msgs: Array = built.get("messages", [])
		if msgs.size() < 2:
			continue
		var sys_txt := String((msgs[0] as Dictionary).get("content", ""))
		var usr_txt := String((msgs[1] as Dictionary).get("content", ""))
		var est := int(built.get("est_tokens", 0))
		cap_max = maxi(cap_max, est)
		if est > 668:
			cap_over += 1
		sha_set[String(built.get("prefix_sha256", ""))] = true
		for ps in pool_all:
			if String(ps) != "" and (sys_txt.contains(String(ps)) or usr_txt.contains(String(ps))):
				pool_in_prompt += 1
		for w in ANTI_WORDS:
			if sys_txt.contains(String(w)):
				anti_in_prompt += 1
	var rows_over_cap := 0
	for r in rows:
		if int((r as Dictionary).get("prompt_tok_est", -1)) > 668:
			rows_over_cap += 1
	print("  prompt：builds=%d cap_max=%d 超668=%d（metrics 行超 668=%d） prefix_sha 去重=%d 池句进prompt=%d 防偷懒词=%d" % [gw.submitted_log.size(), cap_max, cap_over, rows_over_cap, sha_set.size(), pool_in_prompt, anti_in_prompt])
	# 2) 延迟统计（attempts 级：prompt_ms=服务端首 token 前 prompt eval；wall=提交→结果）
	var p_ms_all: Array = []
	var p_ms_first: Array = []
	var wall_all: Array = []
	for rd in all_rounds:
		var d: Dictionary = rd
		var ai := 0
		for att in (d.get("attempts", []) as Array):
			var a: Dictionary = att
			if a.get("prompt_ms") != null and int(a.get("prompt_ms", -1)) >= 0:
				p_ms_all.append(float(a["prompt_ms"]))
				if ai == 0:
					p_ms_first.append(float(a["prompt_ms"]))
			if int(a.get("lat_ms", -1)) >= 0:
				wall_all.append(float(a["lat_ms"]))
			ai += 1
	p_ms_all.sort()
	p_ms_first.sort()
	wall_all.sort()
	var lat_ev := {
		"first_token_prompt_ms": {"n": p_ms_all.size(), "p50": _pct(p_ms_all, 0.5), "p95": _pct(p_ms_all, 0.95), "max": _pct(p_ms_all, 1.0)},
		"first_attempt_prompt_ms": {"n": p_ms_first.size(), "p50": _pct(p_ms_first, 0.5), "p95": _pct(p_ms_first, 0.95), "max": _pct(p_ms_first, 1.0)},
		"wall_lat_ms": {"n": wall_all.size(), "p50": _pct(wall_all, 0.5), "p95": _pct(wall_all, 0.95), "max": _pct(wall_all, 1.0)},
	}
	print("  首 token(prompt_ms)：n=%d p50=%.0f p95=%.0f max=%.0f ｜ wall：n=%d p50=%.0f p95=%.0f max=%.0f" % [p_ms_all.size(), lat_ev["first_token_prompt_ms"]["p50"], lat_ev["first_token_prompt_ms"]["p95"], lat_ev["first_token_prompt_ms"]["max"], wall_all.size(), lat_ev["wall_lat_ms"]["p50"], lat_ev["wall_lat_ms"]["p95"], lat_ev["wall_lat_ms"]["max"]])
	# 3) 台词 / 复读
	var sl: Array = alive.sentence_log
	var norm_count: Dictionary = {}
	for s in sl:
		var nn := String((s as Dictionary).get("norm", ""))
		norm_count[nn] = int(norm_count.get(nn, 0)) + 1
	var dups: Array = []
	for k in norm_count.keys():
		if int(norm_count[k]) >= 2:
			dups.append({"norm": k, "count": int(norm_count[k])})
	var max_run: int = alive._max_same_run()
	# 4) L2 主动（10 真实分钟滚动窗口最大派发数；模型现场生成成功数）
	var pro_times: Array = []
	for rd in all_rounds:
		var d2: Dictionary = rd
		if String(d2.get("layer", "")) == "L2" and not bool(d2.get("post_gen", false)):
			pro_times.append(int(d2.get("t_ms", 0)))
	pro_times.sort()
	var pro_max_win := 0
	var l := 0
	for r in range(pro_times.size()):
		while int(pro_times[r]) - int(pro_times[l]) > 600000:
			l += 1
		pro_max_win = maxi(pro_max_win, r - l + 1)
	var pro_success := 0
	for rd in all_rounds:
		var d3: Dictionary = rd
		if String(d3.get("layer", "")) == "L2" and String(d3.get("source", "")) == "llm" and not bool(d3.get("post_gen", false)):
			pro_success += 1
	# 5) 各层/事件统计
	var l1_kinds: Dictionary = {}
	var l1_ok: Dictionary = {}
	var l3_total := 0
	var l3_ok := 0
	var post_ok := 0
	for rd in all_rounds:
		var d4: Dictionary = rd
		var ly := String(d4.get("layer", ""))
		var kd := String(d4.get("kind", ""))
		if ly == "L1":
			l1_kinds[kd] = int(l1_kinds.get(kd, 0)) + 1
			if String(d4.get("source", "")) == "llm":
				l1_ok[kd] = int(l1_ok.get(kd, 0)) + 1
		elif ly == "L3" and not bool(d4.get("post_gen", false)):
			l3_total += 1
			if String(d4.get("source", "")) == "llm":
				l3_ok += 1
		if bool(d4.get("post_gen", false)) and bool(d4.get("post_generated", false)):
			post_ok += 1
	# 6) 兜底记录完整率
	var fb_list: Array = alive.fallback_accounting
	var fb_complete := 0
	for a in fb_list:
		var ad: Dictionary = a
		if ad.has("reason") and ad.has("ms") and ad.has("layer") and ad.has("post_generated") and typeof(ad["post_generated"]) == TYPE_BOOL and ad.has("post_ms"):
			fb_complete += 1
	var fb_rate := (float(fb_complete) / float(fb_list.size())) if fb_list.size() > 0 else 1.0
	var pool_share: float = alive.pool_share()
	var viol_n: int = alive.violations.size()
	# 分层统计（GLM 条件①：L1/L2 实测兜底率 = 该层 fallback 轮数 / 该层总轮次；post_gen 轮单列不混入）
	var layer_stats: Dictionary = {}
	for ly0 in ["L1", "L2", "L3"]:
		layer_stats[ly0] = {"rounds": 0, "llm_accept": 0, "fallback": 0, "stale": 0, "resample_accepted": 0, "fallback_rate": 0.0, "postgen_rounds": 0, "postgen_ok": 0}
	for rd in all_rounds:
		var d5: Dictionary = rd
		var ly5 := String(d5.get("layer", ""))
		if not layer_stats.has(ly5):
			continue
		if bool(d5.get("post_gen", false)):
			layer_stats[ly5]["postgen_rounds"] += 1
			if String(d5.get("source", "")) == "llm":
				layer_stats[ly5]["postgen_ok"] += 1
			continue
		layer_stats[ly5]["rounds"] += 1
		match String(d5.get("source", "")):
			"llm":
				layer_stats[ly5]["llm_accept"] += 1
				if (d5.get("attempts", []) as Array).size() > 1:
					layer_stats[ly5]["resample_accepted"] += 1
			"pool":
				layer_stats[ly5]["fallback"] += 1
			"stale":
				layer_stats[ly5]["stale"] += 1
	for ly1 in layer_stats.keys():
		var n0 := int((layer_stats[ly1] as Dictionary)["rounds"])
		(layer_stats[ly1] as Dictionary)["fallback_rate"] = (float((layer_stats[ly1] as Dictionary)["fallback"]) / float(n0)) if n0 > 0 else 0.0
	var l1_fb_rate := float((layer_stats["L1"] as Dictionary)["fallback_rate"])
	var l2_fb_rate := float((layer_stats["L2"] as Dictionary)["fallback_rate"])
	print("  分层兜底率（GLM 条件① ≤10%%）：L1 %s ｜ L2 %s ｜ L3 %s" % [JSON.stringify(layer_stats["L1"]), JSON.stringify(layer_stats["L2"]), JSON.stringify(layer_stats["L3"])])
	print("  台词：%d 条 ｜ 最长同款连击=%d ｜ 完全相同句重复=%d ｜ 池占比=%.3f（pool_sub=%d normal=%d violation=%d）｜ 违规=%d" % [sl.size(), max_run, dups.size(), pool_share, alive.pool_substituted, alive.normal_return_rounds, alive.violation_rounds, viol_n])
	print("  L2 主动：派发=%d 模型现场生成成功=%d 10min 窗口最大=%d ｜ L1 派发=%s 成功=%s ｜ L3 %d/%d ｜ 事后补生成成功=%d" % [pro_times.size(), pro_success, pro_max_win, str(l1_kinds), str(l1_ok), l3_ok, l3_total, post_ok])
	print("  兜底分账：%d 条（完整 %d → %.0f%%）reasons=%s" % [fb_list.size(), fb_complete, fb_rate * 100.0, str(_reasons(fb_list))])

	var gates: Array = []
	gates.append({"id": "G1_pool_share", "name": "池占比 <15%（>25% FAIL）", "value": pool_share, "pass": pool_share < 0.15, "band": ("PASS" if pool_share < 0.15 else ("WARN" if pool_share <= 0.25 else "FAIL"))})
	gates.append({"id": "G2_repeat_run", "name": "连续复读 ≤2 连", "value": max_run, "pass": max_run <= 2})
	gates.append({"id": "G3_no_identical_10min", "name": "10 分钟台词不完全重复（相同句 0）", "value": dups.size(), "pass": dups.size() == 0, "dups": dups})
	gates.append({"id": "G4_proactive", "name": "主动台词（模型现场生成）≥3 且 10 min 窗口 ≤8", "value": pro_success, "window_max": pro_max_win, "dispatched": pro_times.size(), "pass": pro_success >= 3 and pro_max_win <= 8})
	gates.append({"id": "G5_fallback_complete", "name": "兜底记录完整率 100%", "value": fb_rate, "total": fb_list.size(), "complete": fb_complete, "pass": fb_rate >= 0.9999})
	gates.append({"id": "G6_violations", "name": "偷懒违规 0", "value": viol_n, "pass": viol_n == 0})
	gates.append({"id": "G7_prompt_hard", "name": "668 违约 0 + 池句进 prompt 0 + 前缀恒等 + 无防偷懒词", "value": cap_over + pool_in_prompt + anti_in_prompt, "cap_max": cap_max, "cap_over": cap_over, "rows_over_cap": rows_over_cap, "sha_unique": sha_set.size(), "pool_in_prompt": pool_in_prompt, "anti_in_prompt": anti_in_prompt, "pass": cap_over == 0 and rows_over_cap == 0 and pool_in_prompt == 0 and anti_in_prompt == 0 and sha_set.size() == 1})
	gates.append({"id": "G8_l1_coverage", "name": "L1 事件覆盖：whistle≥2 hurt≥2 nightfall≥1 threat_touch≥1 hp_low≥1", "value": str(l1_kinds), "pass": int(l1_kinds.get("whistle", 0)) >= 2 and int(l1_kinds.get("hurt", 0)) >= 2 and int(l1_kinds.get("nightfall", 0)) >= 1 and int(l1_kinds.get("threat_touch", 0)) >= 1 and int(l1_kinds.get("hp_low", 0)) >= 1})
	gates.append({"id": "G1b_lazy_pool_share", "name": "门槛 #1 审计口径：模型正常返回轮次里池句代替比例 <15%（= violation_rounds/(normal+violation)）", "value": (float(viol_n) / float(alive.normal_return_rounds + alive.violation_rounds)) if (alive.normal_return_rounds + alive.violation_rounds) > 0 else 0.0, "pass": ((float(viol_n) / float(alive.normal_return_rounds + alive.violation_rounds)) if (alive.normal_return_rounds + alive.violation_rounds) > 0 else 0.0) < 0.15})
	gates.append({"id": "G10_l1_l2_fallback_rate", "name": "GLM 确认二·条件①：L1 / L2 实测兜底率均 ≤10%（>10% 触发回滚复审）", "value": {"L1": l1_fb_rate, "L2": l2_fb_rate}, "pass": l1_fb_rate <= 0.10 and l2_fb_rate <= 0.10})
	gates.append({"id": "G11_l1_llm_success", "name": "L1 事件真话有模型现场生成成功（L1 llm_accept ≥1）", "value": int((layer_stats["L1"] as Dictionary)["llm_accept"]), "pass": int((layer_stats["L1"] as Dictionary)["llm_accept"]) >= 1})
	gates.append({"id": "G9_soak_time", "name": "真实 soak ≥600 s", "value": el_end, "pass": el_end >= TOTAL_MS})

	for g in gates:
		check(bool((g as Dictionary).get("pass", false)), "%s：%s" % [String((g as Dictionary).get("name", "")), JSON.stringify(g)])

	# ============================================================ 证据落盘
	var frows := _rows()
	_write_json(ev_dir.path_join("wp8_soak_summary.json"), {
		"passes": passes, "fails": fails.size(), "failed": fails,
		"soak_start_ms": t0, "elapsed_ms": el_end, "elapsed_s": int(el_end / 1000),
		"llm": {"port": pm.port, "pid": pm.llama_pid, "state": pm.state, "threads": pm.threads_used},
		"prefix": {"prefix_est": gw.prefix_est, "prefix_sha256": gw.prefix_sha256, "sha_unique": sha_set.size(), "cap_max": cap_max, "cap_over": cap_over},
		"latency": lat_ev,
		"counters": gsum, "gates": gates,
		"layer_stats": {"l1_kinds": l1_kinds, "l1_llm_ok": l1_ok, "l3_accepted": l3_ok, "l3_total": l3_total, "post_gen_ok": post_ok, "proactive_dispatched": pro_times.size(), "proactive_success": pro_success, "proactive_window_max": pro_max_win, "per_layer": layer_stats, "l1_fallback_rate": l1_fb_rate, "l2_fallback_rate": l2_fb_rate},
		"framework_log_rows": frows.size(),
		"gateway": gw.stats_snapshot(),
		"late_dropped": {"gw": gw.late_dropped_count, "alive": alive.late_dropped, "stale_dropped": gw.stale_dropped_count},
		"dialogue_ctx": main.dialogue_ctx.snapshot(),
		"steps_log": steps_log,
		"loaded_sampler_pid": sampler_pid,
	})
	_write_json(ev_dir.path_join("wp8_soak_gates.json"), {"gates": gates, "latency": lat_ev, "prompt": {"cap_max": cap_max, "cap_over": cap_over, "rows_over_cap": rows_over_cap, "sha_unique": sha_set.size(), "pool_in_prompt": pool_in_prompt, "anti_in_prompt": anti_in_prompt}})
	_write_json(ev_dir.path_join("wp8_soak_lines.json"), {"sentence_log": sl, "line_history": alive.line_history, "truth_log": alive.truth_log, "duplicates": dups, "max_same_run": max_run})
	_write_json(ev_dir.path_join("wp8_soak_rounds.json"), {"rounds": alive.rounds, "rounds_count": alive.rounds.size()})
	_write_json(ev_dir.path_join("wp8_soak_fallbacks.json"), {"accounting": fb_list, "fallback_records": fb_pool.fallback_records, "complete": fb_complete, "rate": fb_rate})
	_write_json(ev_dir.path_join("wp8_soak_violations.json"), {"violations": alive.violations, "count": viol_n})
	_write_json(ev_dir.path_join("wp8_load_snapshot.json"), {"pre": load_pre, "mid": load_mid, "post": load_post})
	_write_jsonl(ev_dir.path_join("wp8_prompt_metrics.jsonl"), rows)
	_write_json(ev_dir.path_join("wp8_soak_prompt_scan.json"), {"pool_sentences_total": pool_all.size(), "pool_sentences_in_prompt": pool_in_prompt, "anti_lazy_words_in_prompt": anti_in_prompt, "builds": gw.submitted_log.size(), "cap_max": cap_max, "cap_over_668": cap_over, "prefix_sha_unique": sha_set.size(), "prefix_sha256": gw.prefix_sha256})

	print("")
	print("== WP8 SOAK TEST: %s（PASS %d / FAIL %d，elapsed=%d s）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size(), int(el_end / 1000)])
	if not fails.is_empty():
		print("FAILED: " + ", ".join(PackedStringArray(fails)))
	quit(0 if fails.is_empty() else 1)

func _reasons(fb_list: Array) -> Array:
	var out: Array = []
	for a in fb_list:
		out.append(String((a as Dictionary).get("reason", "")))
	return out

func _dump_early() -> void:
	_write_json(ev_dir.path_join("wp8_soak_summary.json"), {"fails": fails, "note": "llama-server 未就绪", "pm_state": pm.state if pm != null else "null"})