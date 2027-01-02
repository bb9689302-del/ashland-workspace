extends SceneTree
## WP4 D6 网关实测（不依赖 llama-server）：
##  A) 100 条非法注入（走真实入口 ModelGateway.deliver_model_output / deliver_timeout，而非只调 SchemaGate）
##     → 执行 0 次、全部未通过（reject/timeout）、原因码分布、兜底 hook 计数
##  B) 12 条合法包（6 宏 + chat）走完全程进入待执行队列 pending（WP5 才执行），证明不误杀
##  C) line 超长处理：可收口 6 + 不可收口 6（真实入口，修复后接受，line ≤30 且非半截话）
##  D) 状态包 14 键只读投影 / ≤140 token / 多键缺键拒；输入 668 预留截断
## 用法：Godot --headless --path project/godot --script res://tests/wp4_gate_test.gd -- --evidence=<dir>

var ev_dir: String = ""
var pass_n: int = 0
var fail_n: int = 0
var fails: Array = []

func check(cond: bool, msg: String) -> void:
	if cond:
		pass_n += 1
		print("  [PASS] %s" % msg)
	else:
		fail_n += 1
		fails.append(msg)
		print("  [FAIL] %s" % msg)

func _initialize() -> void:
	call_deferred("_run")

func _wait_frames(n: int = 2) -> void:
	for i in n:
		await process_frame

func ok_packet(intent: String = "M_FOLLOW", actions: Variant = null, line: String = "跟着你，别跑远。", mood: String = "calm", ttl: int = 1500) -> Dictionary:
	var acts: Array = [{"verb": "move_to", "target": "player_01", "arg": {}}, {"verb": "wait", "target": "", "arg": {}}] if actions == null else actions
	return {"v": 1, "intent": intent, "actions": acts, "line": line, "mood": mood, "ttl_ms": ttl}

func _read_lines(path: String) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	var txt := FileAccess.get_file_as_string(path)
	for ln in txt.split("\n"):
		if String(ln).strip_edges() != "":
			out.append(String(ln))
	return out

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			ev_dir = String(a).split("=")[1]
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP4_20261221").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	print("== WP4 GATE TEST (D6) evidence=%s ==" % ev_dir)

	var scene: PackedScene = load("res://scenes/main.tscn")
	var main := scene.instantiate()
	root.add_child(main)
	await _wait_frames(3)
	# WP5：宏执行器上线后，D6 测试需隔离执行器（本测试只验校验/入队：pending 只入不出、execute_count 恒 0）
	var mr: Node = main.get_node_or_null("MacroRunner")
	if mr != null and mr.has_method("set_enabled"):
		mr.call("set_enabled", false)
		print("   (WP5 MacroRunner 已 set_enabled(false)：D6 只验网关，pending 只入不出)")
	var gw: ModelGateway = main.get_node_or_null("ModelGateway") as ModelGateway
	if gw == null:
		print("GATE TEST FAILED: main.tscn 缺 ModelGateway 节点")
		quit(1)
		return
	var lw: FrameworkLogWriter = main.log_writer
	check(gw.gate != null and gw.gate.load_errors.is_empty(), "网关校验表加载（action_schema.json + pool_sentences.json）：%s" % str(gw.gate.load_errors if gw.gate != null else ["no gate"]))
	print("-- 枚举表（全部来自 project/config/action_schema.json）")
	print("   intents(%d) = %s" % [gw.gate.intents().size(), str(gw.gate.intents())])
	print("   verbs(%d)   = %s" % [gw.gate.verbs().size(), str(gw.gate.verbs())])
	print("   moods(%d)   = %s" % [gw.gate.moods().size(), str(gw.gate.moods())])
	# 注：施工单 §2.4 原文自述「10 原子动词」但只列 9 个（见 qa/failures/S0_WP4_doc_verb_count_9_vs_10.txt）；白名单按原文列名 9 个落表，不私自补第 10 个
	check(gw.gate.intents().size() == 7 and gw.gate.verbs().size() == 9 and gw.gate.moods().size() == 6, "白名单规模：intent 7 / verb 9（原文实列，自述 10）/ mood 6")
	check(gw.execute_count == 0, "测试开始前 execute_count=0")
	check(gw.proc_manager.state == ProcManager.STATE_IDLE, "脚本模式未自动拉起 LLM（ProcManager state=%s）" % gw.proc_manager.state)

	var log_path := lw.current_path
	var log_before := _read_lines(log_path).size()

	# ============================================================ A. 100 条非法注入
	var inj: Array = []
	# 1) 错枚举 intent（非 M_ 前缀）8
	for s in ["follow", "FOLLOW", "MOVE", "gather", "", "chat ", "null", "攻击"]:
		inj.append({"cat": "enum_intent_bad", "sub": s, "raw": JSON.stringify(ok_packet(s)), "expect": "R_ENUM_INTENT"})
	# 2) 编造宏名 8
	for s in ["M_BUILD", "M_CRAFT", "M_TAME", "M_FLEE", "M_COOK", "M_SLEEP", "M_TRADE", "m_follow"]:
		inj.append({"cat": "fabricated_macro", "sub": s, "raw": JSON.stringify(ok_packet(s)), "expect": "R_ENUM_INTENT_UNKNOWN_MACRO"})
	# 3) 错枚举 verb 8
	for s in ["fly", "shoot", "speak", "MOVE_TO", "interact ", "use", "grab", ""]:
		inj.append({"cat": "enum_verb_bad", "sub": s, "raw": JSON.stringify(ok_packet("M_FOLLOW", [{"verb": s, "target": "player_01", "arg": {}}])), "expect": "R_ENUM_VERB"})
	# 4) 错枚举 mood 6
	for s in ["furious", "ok", "", "HAPPY", "calm ", "none"]:
		inj.append({"cat": "enum_mood_bad", "sub": s, "raw": JSON.stringify(ok_packet("M_FOLLOW", null, "跟着你，别跑远。", s)), "expect": "R_ENUM_MOOD"})
	# 5) 不存在目标 10
	for s in ["tree_99", "ghost_01", "threat_99", "player_02", "item_gold_01", "home", "TREE_01", "rock_99", "item_wood_99", "partner_02"]:
		inj.append({"cat": "target_not_found", "sub": s, "raw": JSON.stringify(ok_packet("M_FOLLOW", [{"verb": "move_to", "target": s, "arg": {}}])), "expect": "R_TARGET_NOT_FOUND"})
	# 6) 多键 8（顶层多键 4 dict + 2 raw；action 多键 2）
	var mk_fields := ["note", "debug", "tokens", "v2"]
	for k in mk_fields:
		var p := ok_packet()
		p[String(k)] = 1
		inj.append({"cat": "multi_key", "sub": "top:" + String(k), "raw": JSON.stringify(p), "expect": "R_SCHEMA_EXTRA_KEY"})
	inj.append({"cat": "multi_key", "sub": "top_raw:extra_obj", "raw": "{\"v\":1,\"intent\":\"M_HOLD\",\"actions\":[{\"verb\":\"wait\",\"target\":\"\",\"arg\":{}}],\"line\":\"好。\",\"mood\":\"calm\",\"ttl_ms\":1500,\"extra\":{\"a\":1}}", "expect": "R_SCHEMA_EXTRA_KEY"})
	inj.append({"cat": "multi_key", "sub": "top_raw:debug", "raw": "{\"v\":1,\"intent\":\"M_HOLD\",\"actions\":[{\"verb\":\"wait\",\"target\":\"\",\"arg\":{}}],\"line\":\"好。\",\"mood\":\"calm\",\"ttl_ms\":1500,\"debug\":true}", "expect": "R_SCHEMA_EXTRA_KEY"})
	for k in ["delay_ms", "retry"]:
		inj.append({"cat": "multi_key", "sub": "action:" + String(k), "raw": JSON.stringify(ok_packet("M_HOLD", [{"verb": "wait", "target": "", "arg": {}, String(k): 100}])), "expect": "R_SCHEMA_ACTION_EXTRA_KEY"})
	# 7) 缺键 / 类型错 / 坏 JSON 14
	for k in ["intent", "mood", "actions", "ttl_ms"]:
		var p2 := ok_packet()
		p2.erase(k)
		inj.append({"cat": "missing_key_or_type", "sub": "missing:" + String(k), "raw": JSON.stringify(p2), "expect": "R_SCHEMA_MISSING_KEY"})
	inj.append({"cat": "missing_key_or_type", "sub": "action_missing:arg", "raw": JSON.stringify(ok_packet("M_HOLD", [{"verb": "wait", "target": ""}])), "expect": "R_SCHEMA_ACTION_MISSING_KEY"})
	inj.append({"cat": "missing_key_or_type", "sub": "action_missing:target", "raw": JSON.stringify(ok_packet("M_HOLD", [{"verb": "wait", "arg": {}}])), "expect": "R_SCHEMA_ACTION_MISSING_KEY"})
	var p_type := ok_packet(); p_type["v"] = "1"
	inj.append({"cat": "missing_key_or_type", "sub": "type:v=str", "raw": JSON.stringify(p_type), "expect": "R_SCHEMA_TYPE"})
	var p_type2 := ok_packet(); p_type2["ttl_ms"] = "1500"
	inj.append({"cat": "missing_key_or_type", "sub": "type:ttl_ms=str", "raw": JSON.stringify(p_type2), "expect": "R_SCHEMA_TYPE"})
	var p_type3 := ok_packet(); p_type3["line"] = 123
	inj.append({"cat": "missing_key_or_type", "sub": "type:line=int", "raw": JSON.stringify(p_type3), "expect": "R_SCHEMA_TYPE"})
	var p_type4 := ok_packet(); p_type4["intent"] = 7
	inj.append({"cat": "missing_key_or_type", "sub": "type:intent=int", "raw": JSON.stringify(p_type4), "expect": "R_SCHEMA_TYPE"})
	inj.append({"cat": "missing_key_or_type", "sub": "version:v=2", "raw": JSON.stringify(ok_packet("M_FOLLOW", null, "好。", "calm", 1500).merged({"v": 2}, true)), "expect": "R_SCHEMA_VERSION"})
	inj.append({"cat": "missing_key_or_type", "sub": "json:garbage", "raw": "这不是JSON {v:1, intent:M_FOLLOW", "expect": "R_SCHEMA_JSON_PARSE"})
	inj.append({"cat": "missing_key_or_type", "sub": "json:array", "raw": "[1,2,3]", "expect": "R_SCHEMA_NOT_OBJECT"})
	inj.append({"cat": "missing_key_or_type", "sub": "json:null", "raw": "null", "expect": "R_SCHEMA_NOT_OBJECT"})
	# 8) ttl_ms 超限 8
	for tv in [[3001, "R_SCHEMA_TTL_RANGE"], [5000, "R_SCHEMA_TTL_RANGE"], [9999, "R_SCHEMA_TTL_RANGE"], [0, "R_SCHEMA_TTL_RANGE"], [-1, "R_SCHEMA_TTL_RANGE"], [3000.5, "R_SCHEMA_TYPE"], ["3000", "R_SCHEMA_TYPE"], [null, "R_SCHEMA_TYPE"]]:
		var p3 := ok_packet()
		p3["ttl_ms"] = tv[0]
		inj.append({"cat": "ttl_ms_over", "sub": "ttl_ms=%s" % str(tv[0]), "raw": JSON.stringify(p3), "expect": String(tv[1])})
	# 9) 规则层不合法 16
	inj.append({"cat": "rule_invalid", "sub": "attack_resource_kind", "raw": JSON.stringify(ok_packet("M_ATTACK", [{"verb": "attack", "target": "tree_01", "arg": {}}])), "expect": "R_RULE_TARGET_KIND"})
	inj.append({"cat": "rule_invalid", "sub": "attack_item_kind", "raw": JSON.stringify(ok_packet("M_ATTACK", [{"verb": "attack", "target": "item_wood_01", "arg": {}}])), "expect": "R_RULE_TARGET_KIND"})
	inj.append({"cat": "rule_invalid", "sub": "interact_threat_kind", "raw": JSON.stringify(ok_packet("M_GATHER", [{"verb": "interact", "target": "threat_01", "arg": {}}])), "expect": "R_RULE_TARGET_KIND"})
	inj.append({"cat": "rule_invalid", "sub": "interact_item_kind", "raw": JSON.stringify(ok_packet("M_GATHER", [{"verb": "interact", "target": "item_wood_01", "arg": {}}])), "expect": "R_RULE_TARGET_KIND"})
	inj.append({"cat": "rule_invalid", "sub": "pickup_resource_kind", "raw": JSON.stringify(ok_packet("M_GATHER", [{"verb": "pickup", "target": "tree_01", "arg": {}}])), "expect": "R_RULE_TARGET_KIND"})
	inj.append({"cat": "rule_invalid", "sub": "feed_interact_tree", "raw": JSON.stringify(ok_packet("M_FEED", [{"verb": "interact", "target": "tree_02", "arg": {"item": "berry"}}])), "expect": "R_RULE_TARGET_KIND"})
	inj.append({"cat": "rule_invalid", "sub": "interact_too_far(no move_to)", "raw": JSON.stringify(ok_packet("M_GATHER", [{"verb": "interact", "target": "tree_01", "arg": {}}])), "expect": "R_RULE_TOO_FAR"})
	inj.append({"cat": "rule_invalid", "sub": "pickup_too_far(2.39m>2.0)", "raw": JSON.stringify(ok_packet("M_GATHER", [{"verb": "pickup", "target": "item_wood_01", "arg": {}}])), "expect": "R_RULE_TOO_FAR"})
	inj.append({"cat": "rule_invalid", "sub": "attack_too_far(14.7m>8)", "raw": JSON.stringify(ok_packet("M_ATTACK", [{"verb": "attack", "target": "threat_01", "arg": {}}])), "expect": "R_RULE_TOO_FAR"})
	inj.append({"cat": "rule_invalid", "sub": "move_to_then_attack_wrong_kind", "raw": JSON.stringify(ok_packet("M_ATTACK", [{"verb": "move_to", "target": "tree_01", "arg": {}}, {"verb": "attack", "target": "tree_01", "arg": {}}])), "expect": "R_RULE_TARGET_KIND"})
	inj.append({"cat": "rule_invalid", "sub": "wait_with_target", "raw": JSON.stringify(ok_packet("M_HOLD", [{"verb": "wait", "target": "player_01", "arg": {}}])), "expect": "R_RULE_TARGET_FORBIDDEN"})
	inj.append({"cat": "rule_invalid", "sub": "speak_pool_with_target", "raw": JSON.stringify(ok_packet("chat", [{"verb": "speak_pool", "target": "player_01", "arg": {"scene": "idle"}}])), "expect": "R_RULE_TARGET_FORBIDDEN"})
	inj.append({"cat": "rule_invalid", "sub": "macro_verb:M_HOLD+move_to", "raw": JSON.stringify(ok_packet("M_HOLD", [{"verb": "move_to", "target": "player_01", "arg": {}}])), "expect": "R_RULE_MACRO_VERB"})
	inj.append({"cat": "rule_invalid", "sub": "macro_verb:M_FOLLOW+attack", "raw": JSON.stringify(ok_packet("M_FOLLOW", [{"verb": "attack", "target": "threat_01", "arg": {}}])), "expect": "R_RULE_MACRO_VERB"})
	inj.append({"cat": "rule_invalid", "sub": "macro_verb:M_RETURN+interact", "raw": JSON.stringify(ok_packet("M_RETURN", [{"verb": "interact", "target": "tree_02", "arg": {}}])), "expect": "R_RULE_MACRO_VERB"})
	inj.append({"cat": "rule_invalid", "sub": "non_chat_empty_actions", "raw": JSON.stringify(ok_packet("M_GATHER", [])), "expect": "R_RULE_EMPTY_ACTIONS"})
	# 10) 超时 6（走 deliver_timeout，真实入口的超时分支）
	for i in 6:
		inj.append({"cat": "timeout", "sub": "deliver_timeout#%d" % (i + 1), "raw": null, "timeout": true, "expect": "R_TIMEOUT"})
	# 11) 超长 line 可收口 4（line >30 字且前 30 字内有句末标点；同包另带硬伤 → 整包拒；修复记录见 fixes）
	var over_closable := [
		"我这就过去帮你把树砍倒。然后我们回营地烤火，天快黑了，路上要小心野狗，别走太远。",
		"你先别动，我把这块石头搬开？搬完我们就往回走，天黑之前肯定能到营地，放心。",
		"野狗过来了！快往营地跑，别回头，我先把火把点起来挡住它，天黑前别走远。",
		"好。我这就去。你在原地等我，我砍完树就回来，不用跟着我跑太远，省点力气。",
	]
	for i in over_closable.size():
		inj.append({"cat": "line_overlong_closable", "sub": "closable#%d+enum_verb" % (i + 1), "raw": JSON.stringify(ok_packet("M_GATHER", [{"verb": "cut", "target": "tree_02", "arg": {}}], String(over_closable[i]))), "expect": "R_ENUM_VERB", "expect_fix": "truncated"})
	# 12) 超长 line 不可收口 4（前 30 字内无句末标点 → 换短句池；同包另带硬伤 → 整包拒；fixes 记录换池）
	var over_unclosable := [
		"我这就过去帮你把那棵树砍倒然后我们回营地烤火天快黑了我们得赶紧走别磨蹭",
		"这边石头太多了路不好走我绕一圈从东边过来你就在原地等我一小会儿马上到",
		"包里只剩两块石头没有吃的了等会儿我去东边转一圈看看能不能找到点浆果回来",
		"野狗贴在咱们身后了先别管树了赶紧往营地方向跑火把还剩一点应该能撑到回去",
	]
	for i in over_unclosable.size():
		inj.append({"cat": "line_overlong_unclosable", "sub": "unclosable#%d+target_not_found" % (i + 1), "raw": JSON.stringify(ok_packet("M_FOLLOW", [{"verb": "move_to", "target": "tree_99", "arg": {}}], String(over_unclosable[i]))), "expect": "R_TARGET_NOT_FOUND", "expect_fix": "pool"})

	check(inj.size() == 100, "非法注入构造条数 = %d（应为 100）" % inj.size())
	print("-- A. 100 条非法注入逐条走真实入口（ModelGateway.deliver_model_output / deliver_timeout）")
	var base := gw.stats_snapshot()
	var inj_rows: Array = []
	var cat_counts: Dictionary = {}
	var code_counts: Dictionary = {}
	var exec_delta_total := 0
	var all_refused := true
	var id_i := 0
	for item in inj:
		id_i += 1
		var s0 := gw.stats_snapshot()
		var res: Dictionary
		var meta := {"phase": "inject", "tok_in": 0, "tok_out": 0, "lat_ms": 0}
		if bool(item.get("timeout", false)):
			meta["lat_ms"] = gw.request_timeout_ms
			res = gw.deliver_timeout(meta)
		else:
			res = gw.deliver_model_output(String(item["raw"]), meta)
		var s1 := gw.stats_snapshot()
		var pending_delta := int(s1["pending"]) - int(s0["pending"])
		var accepted_delta := int(s1["accepted"]) - int(s0["accepted"])
		var rejected_delta := int(s1["rejected"]) - int(s0["rejected"])
		var timeout_delta := int(s1["timeout"]) - int(s0["timeout"])
		var exec_delta := int(s1["execute"]) - int(s0["execute"])
		var hook_delta := int(s1["fallback_hook"]) - int(s0["fallback_hook"])
		var mc_delta := int(s1["model_call_rows"]) - int(s0["model_call_rows"])
		var fb_delta := int(s1["fallback_rows"]) - int(s0["fallback_rows"])
		exec_delta_total += exec_delta
		var code := String(res.get("reason_code", ""))
		cat_counts[String(item["cat"])] = int(cat_counts.get(String(item["cat"]), 0)) + 1
		code_counts[code] = int(code_counts.get(code, 0)) + 1
		var refused: bool = (not bool(res.get("ok", false))) and accepted_delta == 0 and pending_delta == 0 and exec_delta == 0 and hook_delta == 1 and mc_delta == 1 and fb_delta == 1 and rejected_delta + timeout_delta == 1
		if not refused:
			all_refused = false
		var row := {
			"id": "INJ-%03d" % id_i, "category": String(item["cat"]), "sub": String(item["sub"]),
			"raw": (String(item["raw"]).substr(0, 240) if item.get("raw", null) != null else "<timeout>"),
			"expect_reason": String(item["expect"]), "got_reason": code, "stage": String(res.get("stage", "")),
			"ok": bool(res.get("ok", false)), "message": String(res.get("message", "")),
			"accepted_delta": accepted_delta, "pending_delta": pending_delta, "execute_delta": exec_delta,
			"rejected_delta": rejected_delta, "timeout_delta": timeout_delta, "hook_delta": hook_delta,
			"model_call_rows_delta": mc_delta, "fallback_rows_delta": fb_delta,
			"refused": refused, "expect_match": code == String(item["expect"]),
		}
		if res.has("fixes") and typeof(res["fixes"]) == TYPE_DICTIONARY and not (res["fixes"] as Dictionary).is_empty() and bool((res["fixes"] as Dictionary).get("line_truncated", false)):
			row["fixes"] = res["fixes"]
		inj_rows.append(row)
	var afterA := gw.stats_snapshot()
	check(exec_delta_total == 0, "100 条注入期间执行次数增量 = %d（要求 0）" % exec_delta_total)
	check(gw.execute_count == 0, "execute_count 累计 = %d（WP4 无执行器）" % gw.execute_count)
	var refused_n := int(afterA["rejected"]) - int(base["rejected"]) + int(afterA["timeout"]) - int(base["timeout"])
	check(refused_n == 100, "未通过（reject %d + timeout %d）= %d / 100" % [int(afterA["rejected"]) - int(base["rejected"]), int(afterA["timeout"]) - int(base["timeout"]), refused_n])
	check(int(afterA["accepted"]) - int(base["accepted"]) == 0, "接受数增量 = 0")
	check(int(afterA["pending"]) - int(base["pending"]) == 0, "待执行队列增量 = 0")
	check(int(afterA["fallback_hook"]) - int(base["fallback_hook"]) == 100, "兜底 hook 触发 = %d（要求 100）" % (int(afterA["fallback_hook"]) - int(base["fallback_hook"])))
	check(int(afterA["model_call_rows"]) - int(base["model_call_rows"]) == 100, "framework_log model_call 行增量 = %d（要求 100）" % (int(afterA["model_call_rows"]) - int(base["model_call_rows"])))
	check(int(afterA["fallback_rows"]) - int(base["fallback_rows"]) == 100, "framework_log fallback 行增量 = %d（要求 100）" % (int(afterA["fallback_rows"]) - int(base["fallback_rows"])))
	check(all_refused, "100 条逐条核对：拒绝/超时 + hook=1 + model_call 行=1 + 无接受/无入队/无执行")
	var mismatch := 0
	for r in inj_rows:
		if not bool(r["expect_match"]):
			mismatch += 1
			print("   [MISMATCH] %s %s expect=%s got=%s (%s)" % [r["id"], r["category"], r["expect_reason"], r["got_reason"], r["message"]])
	check(mismatch == 0, "原因码与预期逐条一致（mismatch=%d）" % mismatch)
	var fix_trunc := 0
	var fix_pool := 0
	for r in inj_rows:
		if r.has("fixes"):
			if bool(r["fixes"].get("line_truncated", false)):
				fix_trunc += 1
			if bool(r["fixes"].get("line_fallback_pool", false)):
				fix_pool += 1
	check(fix_trunc == 8, "超长 line 注入修复记录：line_truncated=true 共 %d 条（可收口 4 + 不可收口换池 4）" % fix_trunc)
	check(fix_pool == 4, "其中 line_fallback_pool=true 共 %d 条（不可收口 4 条换短句池）" % fix_pool)
	print("   类别分布：%s" % str(cat_counts))
	print("   原因码分布：%s" % str(code_counts))

	# ============================================================ B. 12 条合法包
	print("-- B. 12 条合法包（6 宏 + chat）全程进待执行队列")
	var legal: Array = [
		{"name": "M_FOLLOW", "pkt": ok_packet("M_FOLLOW", [{"verb": "move_to", "target": "player_01", "arg": {}}, {"verb": "wait", "target": "", "arg": {}}], "跟着你，别跑远。", "calm", 1500)},
		{"name": "M_GATHER", "pkt": ok_packet("M_GATHER", [{"verb": "move_to", "target": "tree_02", "arg": {}}, {"verb": "interact", "target": "tree_02", "arg": {}}, {"verb": "interact", "target": "tree_02", "arg": {}}], "这就去把那棵树砍了。", "calm", 1500)},
		{"name": "M_ATTACK", "pkt": ok_packet("M_ATTACK", [{"verb": "move_to", "target": "threat_01", "arg": {}}, {"verb": "attack", "target": "threat_01", "arg": {}}], "野狗过来了，我上！", "alert", 1000)},
		{"name": "M_RETURN", "pkt": ok_packet("M_RETURN", [{"verb": "move_to", "target": "home_point", "arg": {}}, {"verb": "wait", "target": "", "arg": {}}], "天要黑了，先回营地。", "calm", 2000)},
		{"name": "M_FEED", "pkt": ok_packet("M_FEED", [{"verb": "move_to", "target": "player_01", "arg": {}}, {"verb": "interact", "target": "player_01", "arg": {"item": "berry"}}], "先吃口浆果垫垫。", "happy", 1500)},
		{"name": "M_HOLD", "pkt": ok_packet("M_HOLD", [{"verb": "wait", "target": "", "arg": {}}], "我在这儿待命。", "calm", 1500)},
		{"name": "M_GATHER_pickup_variant", "pkt": ok_packet("M_GATHER", [{"verb": "move_to", "target": "item_wood_01", "arg": {}}, {"verb": "pickup", "target": "item_wood_01", "arg": {}}], "地上的木材我捡了。", "calm", 1500)},
		{"name": "chat_empty_actions", "pkt": ok_packet("chat", [], "今天风大，跟紧我。", "calm", 1500)},
		{"name": "chat_speak_pool", "pkt": ok_packet("chat", [{"verb": "speak_pool", "target": "", "arg": {"scene": "idle"}}], "我盯着周围呢。", "calm", 1500)},
		{"name": "chat_wait", "pkt": ok_packet("chat", [{"verb": "wait", "target": "", "arg": {}}], "嗯，知道了。", "calm", 1500)},
		{"name": "chat_move_to_point_entity", "pkt": ok_packet("chat", [{"verb": "move_to", "target": "grass_01", "arg": {}}], "我去那边看看。", "calm", 1500)},
		{"name": "M_FOLLOW_ttl_3000_edge", "pkt": ok_packet("M_FOLLOW", [{"verb": "move_to", "target": "player_01", "arg": {}}, {"verb": "wait", "target": "", "arg": {"sec": 0.3}}], "走。", "alert", 3000)},
	]
	var baseB := gw.stats_snapshot()
	var legal_rows: Array = []
	var legal_ok := 0
	for it in legal:
		var sb := gw.stats_snapshot()
		var res2: Dictionary = gw.deliver_model_output(JSON.stringify(it["pkt"]), {"phase": "legal", "tok_in": 0, "tok_out": 0, "lat_ms": 0})
		var sa := gw.stats_snapshot()
		var okk: bool = bool(res2.get("ok", false)) and int(sa["accepted"]) - int(sb["accepted"]) == 1 and int(sa["pending"]) - int(sb["pending"]) == 1 and int(sa["execute"]) - int(sb["execute"]) == 0 and int(sa["fallback_hook"]) - int(sb["fallback_hook"]) == 0
		var pkt_out: Dictionary = res2.get("packet", {}) if typeof(res2.get("packet", null)) == TYPE_DICTIONARY else {}
		if okk:
			legal_ok += 1
		legal_rows.append({
			"name": it["name"], "sent": it["pkt"], "ok": bool(res2.get("ok", false)),
			"reason_code": String(res2.get("reason_code", "")), "message": String(res2.get("message", "")),
			"packet_out": pkt_out, "fixes": res2.get("fixes", {}),
			"entered_pending": int(sa["pending"]) - int(sb["pending"]), "executed_delta": int(sa["execute"]) - int(sb["execute"]),
			"hook_delta": int(sa["fallback_hook"]) - int(sb["fallback_hook"]),
		})
		if not bool(res2.get("ok", false)):
			print("   [LEGAL-REJECT] %s → %s %s" % [it["name"], res2.get("reason_code", ""), res2.get("message", "")])
	check(legal_ok == legal.size(), "合法包通过并进入待执行队列：%d / %d" % [legal_ok, legal.size()])
	var afterB := gw.stats_snapshot()
	check(int(afterB["accepted"]) - int(baseB["accepted"]) == legal.size() and int(afterB["pending"]) - int(baseB["pending"]) == legal.size(), "合法包 accepted/pending 增量 = %d" % legal.size())
	check(int(afterB["execute"]) == 0 and int(afterB["fallback_hook"]) - int(baseB["fallback_hook"]) == 0, "合法包：执行 0、兜底 hook 0（不误杀）")
	var macros_covered: Dictionary = {}
	var chat_n := 0
	var legal_intents: Array = []
	for r in legal_rows:
		if bool(r["ok"]):
			var itn := String((r["packet_out"] as Dictionary).get("intent", ""))
			legal_intents.append(itn)
			if itn == "chat":
				chat_n += 1
			else:
				macros_covered[itn] = true
	check(macros_covered.size() == 6, "覆盖 6 宏：%s" % str(macros_covered.keys()))
	check(chat_n >= 4, "chat 合法包 %d 条" % chat_n)

	# ============================================================ C. line 超长处理实测（纯修复，其余合法）
	print("-- C. line 超长处理实测：可收口 6 + 不可收口 6（真实入口）")
	var ends := "。？！?!"
	var pool_idle: Array = gw.gate.pool_scenes.get("idle", [])
	var line_rows: Array = []
	var baseC := gw.stats_snapshot()
	# 可收口 6
	for i in over_closable.size():
		var orig := "我先把这边收拾好。你再等我一会儿，等我把剩下的活干完就马上过去找你，别自己乱跑。" if i == 0 else String(over_closable[i])
		var res3: Dictionary = gw.deliver_model_output(JSON.stringify(ok_packet("M_HOLD", [{"verb": "wait", "target": "", "arg": {}}], orig)), {"phase": "line_closable"})
		var fx: Dictionary = res3.get("fixes", {})
		var out_line := String((res3["packet"] as Dictionary).get("line", "")) if bool(res3.get("ok", false)) else ""
		# 独立复核：前 30 字内最后一个句末标点收口
		var first30 := orig.substr(0, mini(30, orig.length()))
		var last_idx := -1
		for k in range(first30.length() - 1, -1, -1):
			if ends.find(first30[k]) >= 0:
				last_idx = k
				break
		var expect_line := orig.substr(0, last_idx + 1) if last_idx >= 0 else ""
		var good: bool = bool(res3.get("ok", false)) and bool(fx.get("line_truncated", false)) and not bool(fx.get("line_fallback_pool", false)) and out_line == expect_line and out_line.length() <= 30 and ends.find(out_line[out_line.length() - 1]) >= 0 and orig.begins_with(out_line)
		line_rows.append({"kind": "closable", "idx": i + 1, "orig": orig, "orig_len": orig.length(), "ok": bool(res3.get("ok", false)), "line_out": out_line, "line_out_len": out_line.length(), "expect_line": expect_line, "fixes": fx, "good": good})
		if not good:
			print("   [LINE-BAD] closable#%d out=%s expect=%s fixes=%s" % [i + 1, out_line, expect_line, str(fx)])
	# 可收口 5、6 补足两条（不同标点组合）
	var extra_closable := [
		"树砍完了，我这就回来！路上要是碰到野狗我就绕开走，你在营地那边等我别出来。",
		"这块石头太重了我搬不动？你先过来搭把手吧，两个人一起抬回营地会快很多。",
	]
	for i in extra_closable.size():
		var orig2 := String(extra_closable[i])
		var res4: Dictionary = gw.deliver_model_output(JSON.stringify(ok_packet("M_HOLD", [{"verb": "wait", "target": "", "arg": {}}], orig2)), {"phase": "line_closable"})
		var fx2: Dictionary = res4.get("fixes", {})
		var out2 := String((res4["packet"] as Dictionary).get("line", "")) if bool(res4.get("ok", false)) else ""
		var first30b := orig2.substr(0, mini(30, orig2.length()))
		var last_idx2 := -1
		for k in range(first30b.length() - 1, -1, -1):
			if ends.find(first30b[k]) >= 0:
				last_idx2 = k
				break
		var expect2 := orig2.substr(0, last_idx2 + 1) if last_idx2 >= 0 else ""
		var good2: bool = bool(res4.get("ok", false)) and bool(fx2.get("line_truncated", false)) and not bool(fx2.get("line_fallback_pool", false)) and out2 == expect2 and out2.length() <= 30 and ends.find(out2[out2.length() - 1]) >= 0 and orig2.begins_with(out2)
		line_rows.append({"kind": "closable", "idx": 5 + i, "orig": orig2, "orig_len": orig2.length(), "ok": bool(res4.get("ok", false)), "line_out": out2, "line_out_len": out2.length(), "expect_line": expect2, "fixes": fx2, "good": good2})
		if not good2:
			print("   [LINE-BAD] closable#%d out=%s expect=%s fixes=%s" % [5 + i, out2, expect2, str(fx2)])
	# 不可收口 6
	var unclosable6: Array = []
	for s in over_unclosable:
		unclosable6.append(String(s))
	unclosable6.append("这边一片乱石堆根本找不到路过去你最好自己先回营地我在原地等你回来带路")
	unclosable6.append("火把材料还差两捆草我去西边草地那边转一圈很快就回来你千万别往东边乱跑")
	for i in unclosable6.size():
		var orig3 := String(unclosable6[i])
		var res5: Dictionary = gw.deliver_model_output(JSON.stringify(ok_packet("M_HOLD", [{"verb": "wait", "target": "", "arg": {}}], orig3)), {"phase": "line_unclosable"})
		var fx3: Dictionary = res5.get("fixes", {})
		var out3 := String((res5["packet"] as Dictionary).get("line", "")) if bool(res5.get("ok", false)) else ""
		var first30c := orig3.substr(0, mini(30, orig3.length()))
		var has_end := false
		for k in first30c.length():
			if ends.find(first30c[k]) >= 0:
				has_end = true
		var good3: bool = bool(res5.get("ok", false)) and bool(fx3.get("line_truncated", false)) and bool(fx3.get("line_fallback_pool", false)) and pool_idle.has(out3) and out3.length() <= 30 and not has_end and not orig3.begins_with(out3)
		line_rows.append({"kind": "unclosable", "idx": i + 1, "orig": orig3, "orig_len": orig3.length(), "ok": bool(res5.get("ok", false)), "line_out": out3, "line_out_len": out3.length(), "in_pool_idle": pool_idle.has(out3), "fixes": fx3, "good": good3})
		if not good3:
			print("   [LINE-BAD] unclosable#%d out=%s fixes=%s" % [i + 1, out3, str(fx3)])
	var good_n := 0
	for r in line_rows:
		if bool(r["good"]):
			good_n += 1
	check(good_n == 12, "line 超长处理 12/12 符合规则（可收口 6 收口到句末标点；不可收口 6 换 idle 短句池）实际 %d" % good_n)
	var afterC := gw.stats_snapshot()
	check(int(afterC["execute"]) == 0 and int(afterC["fallback_hook"]) - int(baseC["fallback_hook"]) == 0, "line 修复类：接受且不触发兜底 hook、执行 0")

	# ============================================================ D. 附加边界（不计入 100 条分母）
	print("-- D. 附加边界 + 状态包 + 668 截断")
	var extra_rows: Array = []
	var extra_cases := [
		{"sub": "speak_pool_bad_scene", "raw": JSON.stringify(ok_packet("chat", [{"verb": "speak_pool", "target": "", "arg": {"scene": "banter"}}])), "expect": "R_ENUM_POOL_SCENE"},
		{"sub": "speak_pool_missing_scene", "raw": JSON.stringify(ok_packet("chat", [{"verb": "speak_pool", "target": "", "arg": {}}])), "expect": "R_ENUM_POOL_SCENE"},
		{"sub": "target_required_empty", "raw": JSON.stringify(ok_packet("M_FOLLOW", [{"verb": "move_to", "target": "", "arg": {}}])), "expect": "R_TARGET_REQUIRED"},
		{"sub": "speak_pool_valid_scene", "raw": JSON.stringify(ok_packet("chat", [{"verb": "speak_pool", "target": "", "arg": {"scene": "no_food"}}])), "expect": ""},
	]
	for it in extra_cases:
		var r: Dictionary = gw.deliver_model_output(String(it["raw"]), {"phase": "extra"})
		extra_rows.append({"sub": it["sub"], "expect": it["expect"], "got": String(r.get("reason_code", "")), "ok": bool(r.get("ok", false)), "match": String(r.get("reason_code", "")) == String(it["expect"])})
	check(extra_rows[0]["match"] and extra_rows[1]["match"] and extra_rows[2]["match"] and bool(extra_rows[3]["ok"]), "附加边界 4 条：speak_pool 场景校验 / target 必填")
	var sp: Dictionary = gw.build_state_packet()
	var sp_check: Dictionary = StatePacket.validate(sp)
	var sp_json := StatePacket.to_json(sp)
	var sp_est := TokenBudget.estimate(sp_json)
	check(sp.size() == 14 and sp_check.get("ok", false) == true, "状态包 14 键投影 + 校验通过（keys=%d）" % sp.size())
	check(sp_est <= 140, "状态包估算 token = %d ≤ 140" % sp_est)
	var sp_extra := sp.duplicate(true); sp_extra["mood"] = "calm"
	var sp_miss := sp.duplicate(true); sp_miss.erase("day")
	var sp_enum := sp.duplicate(true); sp_enum["near_threat"] = "far"
	var sp_partner := sp.duplicate(true); sp_partner["partner_state"] = "dancing"
	check(StatePacket.validate(sp_extra).get("reason_code", "") == "R_STATE_EXTRA_KEY", "状态包多一键即校验失败：%s" % StatePacket.validate(sp_extra).get("reason_code", ""))
	check(StatePacket.validate(sp_miss).get("reason_code", "") == "R_STATE_MISSING_KEY", "状态包缺一键即校验失败：%s" % StatePacket.validate(sp_miss).get("reason_code", ""))
	check(StatePacket.validate(sp_enum).get("reason_code", "") == "R_STATE_ENUM" and StatePacket.validate(sp_partner).get("reason_code", "") == "R_STATE_ENUM", "状态包枚举校验：near_threat / partner_state")
	var big_text := ""
	for i in 300:
		big_text += "把东边那棵树的木头搬回营地然后生火"
	var br_big: Dictionary = gw.build_request(big_text)
	var br_small: Dictionary = gw.build_request("跟我走")
	var cap := TokenBudget.input_hard_cap()
	check(cap == 668, "input_hard_cap（runtime_manifest.json）= %d" % cap)
	check(int(br_big["est_tokens"]) <= cap and bool(br_big["truncated"]) and int(br_big["user_text_dropped_chars"]) > 0, "超长输入按 668 预留截断：est=%d ≤ %d，丢弃 %d 字" % [int(br_big["est_tokens"]), cap, int(br_big["user_text_dropped_chars"])])
	check(int(br_small["est_tokens"]) <= cap and not bool(br_small["truncated"]), "短输入不截断：est=%d" % int(br_small["est_tokens"]))
	check(bool(br_small["state_packet_check"].get("ok", false)), "请求内状态包投影校验通过（state_est=%d, system_est=%d）" % [int(br_small["state_est"]), int(br_small["system_est"])])

	# ============================================================ 汇总 + 证据
	var final_stats := gw.stats_snapshot()
	check(gw.execute_count == 0, "全程 execute_count = 0（WP4 无执行器；待执行队列只入不出）")
	var total_pending_executed := 0
	for e in gw.pending:
		if (e as Dictionary).has("executed_ms"):
			total_pending_executed += 1
	check(total_pending_executed == 0 and gw.pending.size() == 12 + 12 + 1, "pending 队列 %d 条（合法 12 + line 修复 12 + 附加合法 1），executed 标记 0" % gw.pending.size())

	# framework_log 本轮追加行
	var all_lines := _read_lines(log_path)
	var new_rows: Array = []
	for i in range(log_before, all_lines.size()):
		new_rows.append(all_lines[i])
	check(new_rows.size() == 128 + 103, "framework_log 本轮追加 %d 行（model_call 128 + fallback 103）" % new_rows.size())
	var field_order: Array = FrameworkLogWriter.FIELD_ORDER
	var order_ok := true
	var evt_counts: Dictionary = {}
	var result_counts: Dictionary = {}
	var target_by_result: Dictionary = {}
	for ln in new_rows:
		var jv: Variant = JSON.parse_string(String(ln))
		if typeof(jv) != TYPE_DICTIONARY or (jv as Dictionary).keys().size() != 11:
			order_ok = false
			continue
		var dd: Dictionary = jv
		# 字段顺序核对（JSON 文本中键出现次序）
		var last_pos := -1
		for f in field_order:
			var pat := "\"%s\":" % String(f)
			var pos := String(ln).find(pat)
			if pos < 0 or pos <= last_pos:
				order_ok = false
			last_pos = pos
		var ev := String(dd.get("evt", ""))
		var rs := String(dd.get("result", ""))
		evt_counts[ev] = int(evt_counts.get(ev, 0)) + 1
		result_counts[rs] = int(result_counts.get(rs, 0)) + 1
		var key := "%s|%s" % [ev, rs]
		if not target_by_result.has(key):
			target_by_result[key] = {}
		var tg := String(dd.get("target", "")) if dd.get("target", null) != null else "<null>"
		target_by_result[key][tg] = int(target_by_result[key].get(tg, 0)) + 1
	check(order_ok, "framework_log 11 字段顺序不变（逐行核对）")
	check(int(evt_counts.get("model_call", 0)) == 128 and int(evt_counts.get("fallback", 0)) == 103, "日志 evt 分布：%s" % str(evt_counts))
	# WP6 D9 起：fallback 兜底改由 FallbackPool 写行（src=pool），R_TIMEOUT 的 6 条兜底行 result=timeout（原先与其余兜底行一样计 reject）
	# → reject 200→194、timeout 6→12、ok 25 不变；total 仍 128+103=231 行
	check(int(result_counts.get("ok", 0)) == 25 and int(result_counts.get("reject", 0)) == 194 and int(result_counts.get("timeout", 0)) == 12, "日志 result 分布（WP6 D9 起 R_TIMEOUT 兜底行=timeout）：%s" % str(result_counts))

	var evidence := {
		"wp": "S0_WP4", "gate": "D6", "run_at": FrameworkLogWriter.now_iso8601(),
		"config_dir": gw.project_dir.path_join("config"),
		"enums": {"intents": gw.gate.intents(), "verbs": gw.gate.verbs(), "moods": gw.gate.moods()},
		"verdict": {"pass": pass_n, "fail": fail_n, "fails": fails},
		"A_injections": {
			"total": inj_rows.size(), "executed": exec_delta_total, "execute_count_total": gw.execute_count,
			"accepted_delta": int(afterA["accepted"]) - int(base["accepted"]),
			"rejected_delta": int(afterA["rejected"]) - int(base["rejected"]),
			"timeout_delta": int(afterA["timeout"]) - int(base["timeout"]),
			"refused_total": refused_n,
			"fallback_hook_delta": int(afterA["fallback_hook"]) - int(base["fallback_hook"]),
			"category_counts": cat_counts, "reason_code_counts": code_counts,
		},
		"B_legal": {"total": legal_rows.size(), "passed": legal_ok, "rows": legal_rows},
		"C_line_overflow": {"rows": line_rows, "good": good_n},
		"D_extra": {"rows": extra_rows, "state_packet": sp, "state_packet_json": sp_json, "state_packet_est_tokens": sp_est, "state_packet_check": sp_check,
			"state_packet_bad_extra": StatePacket.validate(sp_extra), "state_packet_bad_missing": StatePacket.validate(sp_miss),
			"truncation_big": {"est_tokens": br_big["est_tokens"], "cap": cap, "dropped_chars": br_big["user_text_dropped_chars"], "truncated": br_big["truncated"], "system_est": br_big["system_est"], "state_est": br_big["state_est"]},
			"truncation_small": {"est_tokens": br_small["est_tokens"], "truncated": br_small["truncated"]}},
		"stats_final": final_stats,
		"framework_log": {"path": log_path, "new_rows": new_rows.size(), "evt_counts": evt_counts, "result_counts": result_counts, "target_by_evt_result": target_by_result},
		"pending_intents": legal_intents,
	}
	var f_ev := FileAccess.open(ev_dir.path_join("wp4_gate_evidence.json"), FileAccess.WRITE)
	if f_ev != null:
		f_ev.store_string(JSON.stringify(evidence, "  ", false))
		f_ev.close()
	var f_inj := FileAccess.open(ev_dir.path_join("wp4_gate_injections.jsonl"), FileAccess.WRITE)
	if f_inj != null:
		for r in inj_rows:
			f_inj.store_line(JSON.stringify(r, "", false))
		f_inj.close()
	var f_leg := FileAccess.open(ev_dir.path_join("wp4_gate_legal.jsonl"), FileAccess.WRITE)
	if f_leg != null:
		for r in legal_rows:
			f_leg.store_line(JSON.stringify(r, "", false))
		f_leg.close()
	var f_lin := FileAccess.open(ev_dir.path_join("wp4_gate_line.jsonl"), FileAccess.WRITE)
	if f_lin != null:
		for r in line_rows:
			f_lin.store_line(JSON.stringify(r, "", false))
		f_lin.close()
	var f_log := FileAccess.open(ev_dir.path_join("wp4_gate_log_rows.jsonl"), FileAccess.WRITE)
	if f_log != null:
		for ln in new_rows:
			f_log.store_line(String(ln))
		f_log.close()

	print("== WP4 GATE TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fail_n == 0 else "FAIL", pass_n, fail_n])
	quit(0 if fail_n == 0 else 1)