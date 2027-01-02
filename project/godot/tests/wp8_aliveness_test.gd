extends SceneTree
## S0 WP8 离线确定性测试（headless，无 llama-server）：D13 上下文窗 + 修订 B 提示词组装器 + 四层通道双槽 + 防 NPC 化后检 + 兜底分账
## 运行：Godot --headless --path project/godot --script res://tests/wp8_aliveness_test.gd -- --evidence=<dir>
## 手法：gateway.manual_submit=true（submit_text 只组请求记 submitted_log，不碰网络）→ 测试读 submitted_log[-1].meta 扮演模型
##       deliver_model_output / deliver_timeout / _on_response；aliveness.set_clock() 控时钟（45 s / 600 s 冷却 / 3 s·5 s 层时限 / 8 s 补生成）。
## 结构：0 静态（anchor/cheat/prefix/池句不进 prompt/无防偷懒规矩）→ 1 组装器（4 轮/668 硬顶/裁尾巴/事件短标签/14 键状态包）
##       → 2 温度/seed → 3 双槽（事件 L0 → L1 真话顶替）→ 4 抄池 lazy_pool（重采样 1 次 → 违规 + 兜底 + 扣额度）
##       → 5 复读（600 s 冷却 / 超时放行 / 3 连 → 重采样 2 次 → 违规）→ 6 L2 冷却/配额/日预算/危机让路
##       → 7 吹哨 G（L0 池句 + L1 提交）→ 8 兜底分账 + 事后补生成（成功/失败）+ 迟到回包丢弃 → 9 framework_log 11 字段校验

const ROW_KEYS: Array = ["ts", "tick", "stage", "evt", "actor", "target", "src", "tok_in", "tok_out", "lat_ms", "result"]
const ANTI_WORDS: Array = ["别抄", "不要复读", "禁止重复", "不要重复", "不许重复", "别复读", "不要抄"]

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""

var main: Node = null
var gw: ModelGateway = null
var alive: Aliveness = null
var dctx: DialogueContext = null
var partner: PartnerEntity = null
var player: Entity = null
var ev0: EventV0 = null
var fb_pool: FallbackPool = null
var ai_ops: AiOpsChannel = null
var runner: MacroRunner = null
var lw: FrameworkLogWriter = null
var input_layer: InputMapLayer = null
var log_path: String = ""
var log_before: int = 0

var pool_all: Array = []
var anchor_body: String = ""
var cheat_body: String = ""
var static_ev: Dictionary = {}
var ctx_budget: Dictionary = {}
var dual_slot_ev: Dictionary = {}
var gate_ev: Dictionary = {}
var fallback_ev: Dictionary = {}
var scan_ev: Dictionary = {}
var build_log: Array = []
var cap_max_seen: int = 0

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

func _read_body(path: String) -> String:
	var out: Array = []
	for ln in FileAccess.get_file_as_string(path).split("\n"):
		var s := String(ln).strip_edges()
		if s == "" or s.begins_with("#"):
			continue
		out.append(s)
	return "\n".join(PackedStringArray(out))

# ================================================================== mock 模型

func _raw_line(line: String, mood: String = "calm") -> String:
	return JSON.stringify({"v": 1, "intent": "chat", "actions": [], "line": line, "mood": mood, "ttl_ms": 1500})

func _ret_meta(line: String, mood: String = "calm") -> String:
	return _raw_line(line, mood)

func _last_meta() -> Dictionary:
	if gw.submitted_log.is_empty():
		return {}
	var e: Dictionary = gw.submitted_log[gw.submitted_log.size() - 1]
	return (e.get("meta", {}) as Dictionary).duplicate(true)

## 扮演模型：对最近一次提交回一句合法 chat 包（同轮，不换 attempt）
func _answer(line: String, mood: String = "calm", lat_extra: int = 800) -> Dictionary:
	var meta := _last_meta()
	meta["tok_in"] = 430
	meta["tok_out"] = 12
	meta["lat_ms"] = lat_extra
	meta["timings"] = {"prompt_ms": 60, "predicted_ms": lat_extra - 60, "cached_tokens": 384, "cache_n": 384, "prompt_n": 430}
	return gw.deliver_model_output(_raw_line(line, mood), meta)

func _l2_dispatch(kind: String) -> int:
	var was := alive.auto_proactive
	alive.auto_proactive = true
	var r := alive.dispatch_layer("L2", kind, "", "日常")
	alive.auto_proactive = was
	return r

func _l2_gate(now: int, kind: String) -> String:
	var was := alive.auto_proactive
	alive.auto_proactive = true
	var g := alive._l2_gate(now, kind)
	alive.auto_proactive = was
	return g

func _round_by_no(no: int) -> Dictionary:
	for r in alive.rounds:
		if int((r as Dictionary).get("round", -1)) == no:
			return r
	return {}

func _norm(s: String) -> String:
	return alive._norm(s)

# ================================================================== 主流程

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP8_20261222").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	print("== WP8 ALIVENESS TEST（离线确定性：D13/组装器/双槽/后检/配额/分账）evidence=%s ==" % ev_dir)

	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(3)
	gw = main.get_node_or_null("ModelGateway") as ModelGateway
	alive = main.get_node_or_null("Aliveness") as Aliveness
	dctx = main.dialogue_ctx
	partner = main.get_node_or_null("Entities/Partner") as PartnerEntity
	player = main.get_node_or_null("Entities/Player") as Entity
	ev0 = main.get_node_or_null("EventV0") as EventV0
	fb_pool = main.get_node_or_null("FallbackPool") as FallbackPool
	ai_ops = main.get_node_or_null("AiOps") as AiOpsChannel
	runner = main.get_node_or_null("MacroRunner") as MacroRunner
	lw = main.get_node_or_null("LogWriter") as FrameworkLogWriter
	input_layer = main.get_node_or_null("InputLayer") as InputMapLayer
	if gw == null or alive == null or dctx == null or partner == null or player == null or ev0 == null or fb_pool == null or ai_ops == null or runner == null or lw == null or input_layer == null:
		check(false, "main.tscn 装配缺节点（gateway/aliveness/dialogue_ctx/partner/player/event_v0/fallback_pool/ai_ops/runner/log_writer/input_layer）")
		quit(1)
		return
	log_path = lw.current_path
	log_before = _read_lines(log_path).size()
	ev0.set_enabled(false)       # 停事件自动检测（测试直接调 _fire）
	ev0.auto_time = false
	gw.manual_submit = true      # 不碰网络：submit_text 只入 submitted_log
	for sc in fb_pool.scenes.keys():
		for s in (fb_pool.scenes[sc] as Array):
			pool_all.append(String(s))
	var cfg_dir := ProcManager.default_project_dir().path_join("config")

	# ============================================================ 0. 静态约束
	print("")
	print("================ 0. 静态：人设锚 / 小抄 / 固定前缀 / 池句不进 prompt ================")
	anchor_body = _read_body(cfg_dir.path_join("persona_anchor.txt"))
	cheat_body = _read_body(cfg_dir.path_join("cheat_sheet.txt"))
	check(alive.parse_errors.is_empty(), "Aliveness.configure 解析 s1_aliveness.json 无错误（errors=%s）" % str(alive.parse_errors))
	check(gw.prompt_parse_errors.is_empty(), "Gateway 静态前缀自检无错误（prefix_est + 最小尾巴 ≤ 668）")
	check(anchor_body.length() >= 60 and anchor_body.length() <= 80, "人设锚正文 60–80 字（实际 %d 字）" % anchor_body.length())
	check(not anchor_body.contains("#") and not anchor_body.contains("\n"), "人设锚正文为纯正文：无 # 注释行、无空行")
	check(not anchor_body.contains("阿禾"), "人设锚正文无具名（禁「阿禾」等任何人名）")
	var anchor_digits := 0
	for i in anchor_body.length():
		if anchor_body[i] >= "0" and anchor_body[i] <= "9":
			anchor_digits += 1
	check(anchor_digits == 0, "人设锚正文无机制数值（0 个数字字符）")
	var cheat_est := TokenBudget.estimate(cheat_body)
	check(cheat_est <= 60, "小抄正文 ≤60 token（est=%d，%d 字）" % [cheat_est, cheat_body.length()])
	check(cheat_body.contains("火把=1菌材2菌丝") and cheat_body.contains("营火=2菌材2焦壳"), "小抄含官方口径配方：火把=1菌材2菌丝；营火=2菌材2焦壳")
	var sysp := gw.build_system_prompt()
	check(sysp.begins_with(anchor_body), "system prompt 以人设锚正文开头")
	check(sysp.contains(cheat_body), "system prompt 含小抄正文全文")
	check(sysp.contains("只输出一个JSON对象") and sysp.contains("\"v\":1"), "system prompt 含输出协议固定文本（JSON 六键示例）")
	var has_comment_line := false
	for ln in sysp.split("\n"):
		if String(ln).strip_edges().begins_with("#"):
			has_comment_line = true
	check(not has_comment_line, "system prompt 不含 # 注释行")
	var anti_hits: Array = []
	for w in ANTI_WORDS:
		if sysp.contains(String(w)):
			anti_hits.append(String(w))
	check(anti_hits.is_empty(), "system prompt 无防偷懒/复读规矩（修订 A：全在输出后检里）：命中=%s" % str(anti_hits))
	check(gw.prefix_sha256 == ModelGateway._sha256_hex(sysp) and gw.prefix_sha256.length() == 64, "prefix_sha256 = SHA256(前缀)（%s…）" % gw.prefix_sha256.substr(0, 16))
	check(gw.prefix_parts.has("anchor") and int(gw.prefix_parts["anchor"].get("chars", 0)) >= 60 and int(gw.prefix_parts["cheat"].get("est", 999)) <= 60, "prefix_parts 记了 anchor/cheat/protocol 估算")
	var pool_in_prefix: Array = []
	for ps in pool_all:
		if String(ps) != "" and sysp.contains(String(ps)):
			pool_in_prefix.append(String(ps))
	check(pool_all.size() == 72, "短句池仍 72 条（9 场景 × 8）")
	check(pool_in_prefix.is_empty(), "池句进 prompt = 0（72 条任一不出现在前缀；实际 %d 命中）" % pool_in_prefix.size())
	check(not anchor_body.contains("M_FOLLOW") and not anchor_body.contains("keep_override") and not anchor_body.contains("macros.json") and not cheat_body.contains("M_FOLLOW") and not cheat_body.contains("keep_override"), "人设锚/小抄正文不含 macros.json 机制数值/内部宏名（协议里列 intent 枚举属白名单，非机制数值）")

	# ============================================================ 1. 组装器
	print("")
	print("================ 1. 修订 B 提示词组装器：静态前缀恒等 + 动态尾巴 + 668 硬顶裁尾 ================")
	alive.set_clock(1_000_000)
	dctx.clear()
	var b0: Dictionary = gw.build_request("你好", {"event_tag": "搭话"})
	cap_max_seen = maxi(cap_max_seen, int(b0["est_tokens"]))
	check(b0["cap"] == 668 and int(b0["est_tokens"]) <= 668, "硬顶 668 不变：est=%d ≤ cap=%d" % [int(b0["est_tokens"]), int(b0["cap"])])
	check(b0["messages"].size() == 2 and String((b0["messages"][0] as Dictionary)["content"]) == sysp, "messages[0] = 静态前缀（与 build_system_prompt 字节恒等）")
	check(b0["prefix_sha256"] == gw.prefix_sha256, "build_request.prefix_sha256 = 前缀 SHA256")
	var u0 := String((b0["messages"][1] as Dictionary)["content"])
	check(u0.begins_with("事件：搭话\n状态包：") and u0.contains("\n最近对话：无\n玩家说：你好"), "user 尾巴结构：事件：<1 标签> → 状态包 → 最近对话(无) → 玩家说")
	check(b0["state_packet_check"]["ok"] == true and (b0["state_packet"] as Dictionary).size() == 14 and int(b0["state_est"]) <= 140, "状态包 14 键 ≤140 token 校验通过（est=%d）" % int(b0["state_est"]))
	check(u0.count("事件：") == 1 and String(b0["event_tag"]) == "搭话", "事件只用 1 个短标签（搭话）")
	# 4 轮历史
	var hist_pairs := [["往哪走", "先去捡焦壳。"], ["喂我", "给，吃孢果。"], ["天黑没", "快了，抓紧。"], ["血低", "先退回营火。"]]
	for pr in hist_pairs:
		dctx.push_round(String(pr[0]), String(pr[1]), alive.now_ms())
	var b4: Dictionary = gw.build_request("你还记得吧", {"event_tag": "搭话"})
	cap_max_seen = maxi(cap_max_seen, int(b4["est_tokens"]))
	var u4 := String((b4["messages"][1] as Dictionary)["content"])
	check(int(b4["history_rounds"]) == 4 and int(b4["history_est"]) <= 100 and int(b4["history_est"]) > 0, "最近对话 4 轮 ≤100 token（rounds=%d est=%d）" % [int(b4["history_rounds"]), int(b4["history_est"])])
	var all4 := true
	for pr in hist_pairs:
		if not u4.contains(String(pr[0])) or not u4.contains(String(pr[1])):
			all4 = false
	check(all4, "第 n 轮请求含 n−1..n−4 共 4 轮对话")
	check(int(b4["est_tokens"]) <= 668 and b4["prefix_sha256"] == gw.prefix_sha256, "4 轮历史下 est=%d ≤ 668，前缀不变" % int(b4["est_tokens"]))
	# 第 5 轮：窗口 ≤4 → n−5 不在
	dctx.push_round("第五轮", "记下了。", alive.now_ms())
	var b5: Dictionary = gw.build_request("现在呢", {"event_tag": "搭话"})
	cap_max_seen = maxi(cap_max_seen, int(b5["est_tokens"]))
	var u5 := String((b5["messages"][1] as Dictionary)["content"])
	check(u5.contains("第五轮") and u5.contains("血低") and not u5.contains("往哪走"), "第 5 轮请求含 n−1..n−4（第五轮…血低），不含 n−5（往哪走）")
	check(int(b5["history_rounds"]) == 4 and not (dctx.rounds as Array).any(func(r: Dictionary) -> bool: return String(r.get("user", "")) == "往哪走"), "DialogueContext 环形窗只留最近 4 轮")
	# 不同事件标签 → 前缀仍恒等
	var tags := ["受击", "血低", "野狗贴脸", "天黑", "吹哨召回", "搭话", "日常"]
	var sha_same := true
	var tag_ok := true
	for tg in tags:
		var bb: Dictionary = gw.build_request("测试", {"event_tag": String(tg)})
		cap_max_seen = maxi(cap_max_seen, int(bb["est_tokens"]))
		if bb["prefix_sha256"] != gw.prefix_sha256:
			sha_same = false
		if not String((bb["messages"][1] as Dictionary)["content"]).begins_with("事件：%s\n" % String(tg)):
			tag_ok = false
		build_log.append({"name": "tag:%s" % String(tg), "est_tokens": int(bb["est_tokens"]), "tail_est": int(bb["tail_est"]), "state_est": int(bb["state_est"]), "history_est": int(bb["history_est"]), "history_rounds": int(bb["history_rounds"]), "user_text_est": int(bb["user_text_est"]), "truncated": bool(bb["truncated"]), "trim_log": bb["trim_log"], "event_tag": String(bb["event_tag"]), "event_est": int(bb["event_est"])})
	check(sha_same and tag_ok, "跨事件（7 种标签）前缀 prefix_sha256 字节恒等 + 事件短标签 1 个")
	# 超长输入：截断尾巴、不裁前缀
	var big := ""
	for i in 400:
		big += "这句话很长很长很长。"
	var bb_big: Dictionary = gw.build_request(big, {"event_tag": "搭话"})
	cap_max_seen = maxi(cap_max_seen, int(bb_big["est_tokens"]))
	var kinds: Array = []
	for t in (bb_big["trim_log"] as Array):
		kinds.append(String((t as Dictionary).get("kind", "")))
	build_log.append({"name": "overlong_user_400", "est_tokens": int(bb_big["est_tokens"]), "tail_est": int(bb_big["tail_est"]), "state_est": int(bb_big["state_est"]), "history_est": int(bb_big["history_est"]), "history_rounds": int(bb_big["history_rounds"]), "user_text_est": int(bb_big["user_text_est"]), "user_text_dropped_chars": int(bb_big["user_text_dropped_chars"]), "truncated": bool(bb_big["truncated"]), "trim_log": bb_big["trim_log"], "event_tag": String(bb_big["event_tag"]), "event_est": int(bb_big["event_est"])})
	check(int(bb_big["est_tokens"]) <= 668 and bool(bb_big["truncated"]) and int(bb_big["user_text_dropped_chars"]) > 0, "超长玩家话：est=%d ≤668、truncated=true、丢弃 %d 字" % [int(bb_big["est_tokens"]), int(bb_big["user_text_dropped_chars"])])
	check(String((bb_big["messages"][0] as Dictionary)["content"]) == sysp and bb_big["prefix_sha256"] == gw.prefix_sha256, "超长裁剪后前缀字节不变（不许裁前缀）")
	check(kinds.has("truncate_user_text"), "trim_log 记 truncate_user_text（kinds=%s）" % str(kinds))
	# 历史+超长输入同时超 → 先丢最旧轮
	dctx.clear()
	for i in 4:
		dctx.push_round("先问个很长的问题把窗口撑满一些看看%d" % i, "好，我记住了，走吧，别磨蹭了，天黑之前得回去。", alive.now_ms())
	var bb_both: Dictionary = gw.build_request(big, {"event_tag": "天黑"})
	cap_max_seen = maxi(cap_max_seen, int(bb_both["est_tokens"]))
	var kinds2: Array = []
	for t in (bb_both["trim_log"] as Array):
		kinds2.append(String((t as Dictionary).get("kind", "")))
	build_log.append({"name": "overlong_user_with_4long_rounds", "est_tokens": int(bb_both["est_tokens"]), "tail_est": int(bb_both["tail_est"]), "state_est": int(bb_both["state_est"]), "history_est": int(bb_both["history_est"]), "history_rounds": int(bb_both["history_rounds"]), "user_text_est": int(bb_both["user_text_est"]), "user_text_dropped_chars": int(bb_both["user_text_dropped_chars"]), "truncated": bool(bb_both["truncated"]), "trim_log": bb_both["trim_log"], "event_tag": String(bb_both["event_tag"]), "event_est": int(bb_both["event_est"])})
	check(int(bb_both["est_tokens"]) <= 668, "历史+超长输入：est=%d ≤668" % int(bb_both["est_tokens"]))
	check(kinds2.has("drop_oldest_round") or int(bb_both["history_dropped_for_budget"]) > 0, "trim_log 记 drop_oldest_round / history 裁剪（kinds=%s，dropped_for_budget=%d）" % [str(kinds2), int(bb_both["history_dropped_for_budget"])])
	check(String((bb_both["messages"][0] as Dictionary)["content"]) == sysp, "丢最旧轮后前缀字节不变")
	# 4 轮长历史：每轮 ≤40 token 才被 push 进来（DialogueContext 已按 round_token_cap/2 各条 clip）
	ctx_budget = {"cap": 668, "prefix_est": int(b0["prefix_est"]), "prefix_est_gw": gw.prefix_est, "prefix_sha256": gw.prefix_sha256, "prefix_parts": gw.prefix_parts, "history_token_cap": dctx.total_token_cap, "history_max_rounds": dctx.max_rounds, "history_round_token_cap": dctx.round_token_cap, "state_token_cap": 140, "state_packet_fields": 14, "builds": build_log, "cap_max_seen": cap_max_seen, "cap_violations_668": 0 if cap_max_seen <= 668 else 1}

	# ============================================================ 2. 温度 / seed
	print("")
	print("================ 2. 温度公式与 seed 轮转 ================")
	check(is_equal_approx(alive.temp_for(0.0, false), 0.9), "bias=0 → 基础温度 0.9（S0 恒 0）")
	check(is_equal_approx(alive.temp_for(5.0, false), 1.15) and is_equal_approx(alive.temp_for(-5.0, false), 1.15), "bias=±5 → clamp 到 1.15")
	check(is_equal_approx(alive.temp_for(1.0, false), 0.95) and is_equal_approx(alive.temp_for(2.0, true), 1.1), "bias=1 → 0.95；bias=2 + 彩蛋位 → 0.9+0.1+0.1=1.1")
	check(is_equal_approx(alive.temp_resample(1), 1.05) and is_equal_approx(alive.temp_resample(2), 1.15) and is_equal_approx(alive.temp_resample(3), 1.15), "重采样温度步进：+0.15（1.05）→ +0.30（1.15）→ clamp 1.15")
	var seeds: Dictionary = {}
	for i in 100:
		seeds[alive.next_seed()] = true
	check(seeds.size() == 100 and not seeds.has(20261222), "next_seed() 100 次全不同且 ≠ base（禁固定）")

	# ============================================================ 3. 双槽：事件 L0 → L1 真话
	print("")
	print("================ 3. 双槽：事件 L0 池气泡 → L1 模型真话顶替 ================")
	alive.set_clock(1_200_000)
	alive.set_enabled(true, false)
	dctx.clear()
	var slug0 := gw.submitted_log.size()
	var ack0 := fb_pool.ack_records.size()
	var rows0 := _rows().size()
	ev0._fire({"evt": "hurt", "target": String(player.id)}, Time.get_ticks_msec(), Time.get_ticks_usec())
	await _frames(1)
	check(partner.bubble_source == "event:hurt" and (fb_pool.scenes["hurt"] as Array).has(partner.bubble_text), "事件 hurt：L0 反射气泡立即出（池句「%s」，source=event:hurt）" % partner.bubble_text)
	check(gw.submitted_log.size() == slug0 + 1, "事件触发 1 次 L1 提交")
	var m1 := _last_meta()
	var pm1: Dictionary = m1.get("prompt_metrics", {})
	check(String(m1.get("layer", "")) == "L1" and String(m1.get("kind", "")) == "hurt" and String(m1.get("event_tag", "")) == "受击", "L1 meta：layer=L1 kind=hurt event_tag=受击")
	check(bool(m1.get("no_ack", false)) == true and fb_pool.ack_records.size() == ack0, "L1 no_ack=true：ack 池气泡不覆盖事件反射（ack_records 未增）")
	var opts1: Dictionary = m1.get("options", {})
	check(is_equal_approx(float(opts1.get("temperature", 0.0)), 0.9) and int(opts1.get("seed", 0)) > 0 and int(opts1.get("max_tokens", 0)) == 56 and bool(opts1.get("cache_prompt", false)) and typeof(opts1.get("response_format", null)) == TYPE_DICTIONARY and String((opts1["response_format"] as Dictionary).get("type", "")) == "json_object", "L1 options：temperature=0.9 / seed / max_tokens=56（s1_aliveness.json output.max_tokens；工程校准见回执 §6）/ cache_prompt=true / response_format=json_object")
	check(int(pm1.get("est_tokens", 9999)) <= 668 and String(pm1.get("prefix_sha256", "")) == gw.prefix_sha256 and String(pm1.get("event_tag", "")) == "受击", "L1 prompt_metrics：est=%d ≤668、prefix_sha256 恒等、event_tag=受击" % int(pm1.get("est_tokens", -1)))
	var ctx: Dictionary = gw.build_ctx()
	check(ctx.has("entities"), "网关 ctx 可构建（SchemaGate 校验上下文）")
	var res1: Dictionary = _answer("先退营火边。")
	check(bool(res1.get("ok", false)) and String(res1.get("stage", "")) != "stale", "L1 回包合法 JSON → 通过 D6")
	check(partner.bubble_source == "truth:hurt" and partner.bubble_text == "先退营火边。", "真话顶替：气泡=「%s」source=truth:hurt" % partner.bubble_text)
	check(alive.truth_slot.get("replaced_reflex", false) == true and int(alive.truth_slot.get("reflex_to_truth_ms", -1)) >= 0 and String(alive.truth_slot.get("reflex_source", "")) == "event:hurt", "双槽：replaced_reflex=true、reflex_to_truth_ms=%d、reflex_source=event:hurt" % int(alive.truth_slot.get("reflex_to_truth_ms", -1)))
	var r1 := _round_by_no(1)
	check(String(r1.get("source", "")) == "llm" and String(r1.get("final_line", "")) == "先退营火边。" and int(r1.get("lat_ms", -1)) >= 0, "轮次 r1：source=llm final_line 已记 lat_ms=%d" % int(r1.get("lat_ms", -1)))
	check(alive.normal_return_rounds == 1 and alive.accepted_rounds == 1 and alive._budget_spent == 1, "正常返回计数：normal_return=1 accepted=1 日预算 -1")
	check(dctx.rounds.size() == 1 and String((dctx.rounds[0] as Dictionary).get("assistant", "")) == "先退营火边。", "L1 真话进 DialogueContext（搭子行）")
	check(alive.prompt_metrics.size() == 1 and int((alive.prompt_metrics[0] as Dictionary).get("prompt_tok_est", -1)) == int(pm1.get("est_tokens", -2)), "wp8_prompt_metrics 行写入（prompt_tok_est=%d）" % int((alive.prompt_metrics[0] as Dictionary).get("prompt_tok_est", -1)))
	dual_slot_ev["event_hurt"] = {"reflex_text": String(alive.truth_slot.get("reflex_text", "")), "truth_text": "先退营火边。", "replaced_reflex": true, "reflex_to_truth_ms": int(alive.truth_slot.get("reflex_to_truth_ms", -1)), "reflex_source": "event:hurt", "truth_source": "truth:hurt"}
	dual_slot_ev["prompt_metrics_after_hurt"] = alive.prompt_metrics.size()
	check(rows0 >= 0 and _rows().size() > rows0, "framework_log 有新增行（evt 行 / model_call 行）")

	# ============================================================ 4. 抄池 lazy_pool
	print("")
	print("================ 4. 防偷懒：抄池 lazy_pool（重采样 1 次 → 违规兜底 + 扣额度） ================")
	alive.set_clock(1_300_000)
	dctx.clear()
	var slug_a := gw.submitted_log.size()
	var ack_a := fb_pool.ack_records.size()
	var rno_a := alive.say_player("你好")
	await _frames(1)
	check(rno_a == 2 and gw.submitted_log.size() == slug_a + 1, "L3 搭话派发 1 次提交（round r%d）" % rno_a)
	var m_a := _last_meta()
	check(String(m_a.get("layer", "")) == "L3" and String(m_a.get("kind", "")) == "chat" and String(m_a.get("event_tag", "")) == "搭话" and bool(m_a.get("no_ack", false)) == false, "L3 meta：layer=L3 kind=chat event_tag=搭话 no_ack=false")
	check(fb_pool.ack_records.size() == ack_a + 1 and partner.bubble_source == "request_ack", "L3 玩家搭话：ack 池句 0 ms 立回（ack_records+1，source=request_ack）")
	check(String(alive.reflex_slot.get("source", "")) == "request_ack", "L3 reflex_slot 记 request_ack（供真话顶替计时）")
	var pidle: Array = fb_pool.scenes["idle"]
	var pool_line := ""
	for s in pidle:
		if String(s) != String(partner.bubble_text):
			pool_line = String(s)
			break
	if pool_line == "":
		pool_line = String(pidle[0])
	# ① 抄池 → 重采样 1 次（换 seed、温度 1.05）
	var n_sub0 := gw.submitted_log.size()
	var _res_a1: Dictionary = _answer(pool_line)
	check(gw.submitted_log.size() == n_sub0 + 1, "模型回池句「%s」→ 后检命中 lazy_pool → 重采样（第 2 次提交）" % pool_line)
	var m_a2 := _last_meta()
	check(int(m_a2.get("attempt", -1)) == 1 and int(m_a2.get("seed", 0)) != int(m_a.get("seed", 0)) and is_equal_approx(float(m_a2.get("temperature", 0.0)), 1.05), "重采样：attempt=1、换 seed、温度 0.9→1.05")
	check(String(m_a2.get("round_id", "")) == String(m_a.get("round_id", "")), "重采样同轮（round_id 不变）")
	check(alive.violations.size() == 0 and partner.bubble_source == "request_ack", "重采样期间不记违规、不显示为真话")
	check(gw.reason_counts.get("R_LAZY_POOL", 0) == 0, "重采样不计 reject（reason_counts 无 R_LAZY_POOL）")
	# ② 换成新句 → accept
	var _res_a2: Dictionary = _answer("我听着呢。")
	var ra := _round_by_no(rno_a)
	check(partner.bubble_source == "truth:chat" and partner.bubble_text == "我听着呢。", "重采样后新句「我听着呢。」→ 真话顶替（source=truth:chat）")
	check((ra.get("attempts", []) as Array).size() == 2 and int(ra.get("lazy_resamples", 0)) == 1 and (ra.get("resample_reasons", []) as Array) == ["lazy_pool"], "r%d：attempts=2 lazy_resamples=1 resample_reasons=[lazy_pool]" % rno_a)
	check(bool((ra.get("truth_apply", {}) as Dictionary).get("replaced_reflex", false)) == true and int((ra.get("truth_apply", {}) as Dictionary).get("reflex_to_truth_ms", -1)) >= 0, "双槽 L3：request_ack 池句被真话顶替（rtt=%d ms）" % int((ra.get("truth_apply", {}) as Dictionary).get("reflex_to_truth_ms", -1)))
	dual_slot_ev["l3_chat"] = {"reflex_text": String(alive.truth_slot.get("reflex_text", "")), "truth_text": String(alive.truth_slot.get("text", "")), "replaced_reflex": true, "reflex_to_truth_ms": int(alive.truth_slot.get("reflex_to_truth_ms", -1)), "reflex_source": "request_ack", "truth_source": "truth:chat"}
	# ③ 一直抄 → 违规 + 兜底 + 扣额度
	var rno_b := alive.say_player("吃了吗")
	var m_b := _last_meta()
	dctx.clear()
	_answer(pool_line)
	var m_b2 := _last_meta()
	check((m_b2.get("attempt", -1)) == 1, "第 2 轮抄池：首次 → 重采样")
	var v0 := alive.violations.size()
	var spent0 := alive._budget_spent
	var fa0 := alive.fallback_accounting.size()
	var _res_b2: Dictionary = _answer(pool_line)
	var rb := _round_by_no(rno_b)
	check(alive.violations.size() == v0 + 1 and String((alive.violations[v0] as Dictionary).get("type", "")) == "lazy_pool" and String((alive.violations[v0] as Dictionary).get("code", "")) == "R_LAZY_POOL", "仍抄池（lazy_resamples 已到 1）→ 记 violation（type=lazy_pool code=R_LAZY_POOL）")
	check(String(rb.get("source", "")) == "pool" and String(rb.get("violation", "")) == "lazy_pool" and not partner.bubble_source.begins_with("truth"), "违规不得当真话：轮次 source=pool、气泡=%s（非 truth）" % partner.bubble_source)
	check(partner.bubble_source.begins_with("fallback:"), "违规 → 兜底池气泡（source=%s）" % partner.bubble_source)
	check(gw.reason_counts.get("R_LAZY_POOL", 0) == 1, "网关 reason_counts[R_LAZY_POOL]=1（写 model_call reject 行）")
	var fa_b: Dictionary = alive.fallback_accounting[alive.fallback_accounting.size() - 1]
	check(alive.fallback_accounting.size() == fa0 + 1 and String(fa_b.get("reason", "")) == "R_LAZY_POOL" and int(fa_b.get("post_round", -2)) == -1 and bool(fa_b.get("post_generated", true)) == false, "兜底分账：{reason:R_LAZY_POOL, ms:%d, post_generated:false}（违规不补生成，post_round=-1）" % int(fa_b.get("ms", -1)))
	check(alive._budget_spent == spent0 + 1, "违规扣额度：日预算 spent %d → %d（+1，且本次不得当真话）" % [spent0, alive._budget_spent])
	check(alive.pool_substituted == 1 and alive.violation_rounds == 1 and is_equal_approx(alive.pool_share(), 1.0 / 3.0), "池占比计入池顶替：pool_substituted=1 violation_rounds=1 pool_share=%.3f（=1/(2+1)）" % alive.pool_share())
	check(dctx.rounds.size() == 0, "违规行不进 DialogueContext")
	# 编辑距离 ≤2 且长度 ≥8 的近似池句也算抄池
	var long_pool := ""
	for s in pool_all:
		if String(s).length() >= 10:
			long_pool = String(s)
			break
	var approx := long_pool.substr(0, long_pool.length() - 1) + "啊"
	var hit_approx: Dictionary = alive._pool_hit(approx)
	check(long_pool != "" and not hit_approx.is_empty(), "近似池句（改 1 字，len≥8）也判抄池（hit=%s）" % str(hit_approx.get("kind", "")))

# ============================================================ 5. 复读 repeat
	print("")
	print("================ 5. 防偷懒：复读（同句 600 s 冷却 / 超时放行 / 同款 3 连） ================")
	alive.set_clock(1_400_000)
	dctx.clear()
	var r_c1 := alive.say_player("说句正经的")
	_answer("回营早点睡。")
	check(partner.bubble_text == "回营早点睡。" and String(_round_by_no(r_c1).get("source", "")) == "llm", "r%d 正常台词「回营早点睡。」" % r_c1)
	# ① 600 s 内同句 → 重采样
	alive.advance_clock(1000)
	var r_c2 := alive.say_player("再说一遍")
	_answer("回营早点睡。")
	var m_c2b := _last_meta()
	check(int(m_c2b.get("attempt", -1)) == 1 and is_equal_approx(float(m_c2b.get("temperature", 0.0)), 1.05), "600 s 内同句 → 复读命中 → 重采样（attempt=1，温度 1.05）")
	var rc2 := _round_by_no(r_c2)
	var rr: Array = rc2.get("resample_reasons", [])
	check(rr.size() == 1 and String(rr[0]) == "repeat:cooldown_600s", "resample_reasons=[repeat:cooldown_600s]（实际 %s）" % str(rr))
	_answer("去拾点菌材。")
	check(String(_round_by_no(r_c2).get("source", "")) == "llm" and alive.violations.size() == 1, "换句「去拾点菌材。」→ 接受，违规数仍 1")
	# ② 超 600 s 后同句放行
	alive.advance_clock(600001)
	var r_c3 := alive.say_player("还记得刚才那句吗")
	_answer("回营早点睡。")
	var rc3 := _round_by_no(r_c3)
	check(String(rc3.get("source", "")) == "llm" and (rc3.get("attempts", []) as Array).size() == 1 and String(rc3.get("final_line", "")) == "回营早点睡。", "超过 600 s 后同句放行（无重采样，attempts=1）")
	# ③ 同款 3 连 → 重采样 2 次（1.05 → 1.15）→ 违规
	var line_a := "咱们先回营火那边歇。"
	var line_b := "咱们先回营火那边歇会。"
	var line_c := "咱们先回营火那边歇下。"
	var r_d1 := alive.say_player("歇会吧")
	_answer(line_a)
	check(String(_round_by_no(r_d1).get("source", "")) == "llm", "连击第 1 句接受：「%s」" % line_a)
	alive.advance_clock(1000)
	var r_d2 := alive.say_player("歇会吧")
	_answer(line_b)
	check(String(_round_by_no(r_d2).get("source", "")) == "llm" and (_round_by_no(r_d2).get("resample_reasons", []) as Array).is_empty(), "连击第 2 句（同款相似）接受：2 连合法")
	alive.advance_clock(1000)
	var v_before := alive.violations.size()
	var r_d3 := alive.say_player("歇会吧")
	_answer(line_c)
	var m3a := _last_meta()
	check(int(m3a.get("attempt", -1)) == 1 and is_equal_approx(float(m3a.get("temperature", 0.0)), 1.05), "3 连命中 → 第 1 次重采样（温度 1.05）")
	_answer(line_c)
	var m3b := _last_meta()
	check(int(m3b.get("attempt", -1)) == 2 and is_equal_approx(float(m3b.get("temperature", 0.0)), 1.15), "仍复读 → 第 2 次重采样（温度 1.15），到 repeat.resample_max=2")
	_answer(line_c)
	var rd3 := _round_by_no(r_d3)
	check(alive.violations.size() == v_before + 1 and String((alive.violations[v_before] as Dictionary).get("type", "")) == "repeat" and String((alive.violations[v_before] as Dictionary).get("code", "")) == "R_REPEAT", "第 3 次仍复读 → violation（type=repeat code=R_REPEAT）")
	check((rd3.get("resamples", []) as Array).size() == 2 and String(rd3.get("source", "")) == "pool" and String(rd3.get("final_line", "")) == "", "r%d：resamples=2、source=pool、不当真话" % r_d3)
	var rrs: Array = rd3.get("resamples", [])
	var rr0 := String((rrs[0] as Dictionary).get("reason", "")) if rrs.size() > 0 else ""
	check(rr0.begins_with("repeat:"), "重采样原因前缀 repeat:（%s）" % rr0)
	check(alive._max_same_run() <= 2, "最长同款连击 = %d（≤2；3 连被拦下）" % alive._max_same_run())

	# ============================================================ 6. L2 冷却 / 配额 / 日预算 / 危机让路
	print("")
	print("================ 6. L2 主动：≥45 s / 同类冷却 / 玩家回应减半 / 10 min ≤8 / 日预算 / 危机让路 ================")
	alive.set_clock(3_000_000)
	alive._proactive_times.clear()
	alive._kind_last_ms.clear()
	alive._last_proactive_ms = -1
	alive._last_player_msg_ms = -1
	alive._last_crisis_ms = -1
	alive._quota_block_kinds.clear()
	alive._budget_day = 1
	alive._budget_spent = 0
	alive._heartbeat_rr = 0
	alive._last_heartbeat_poll_ms = 3_000_000
	dctx.clear()
	ev0._active = {}
	check(_l2_gate(alive.now_ms(), "chatter") == "", "初始 L2 门全开（chatter）")
	check(_l2_gate(alive.now_ms(), "grudge") == "kind_not_s0" and _l2_gate(alive.now_ms(), "easter") == "kind_not_s0", "grudge/easter 不在 kinds_s0 → 永不触发")
	var rl1 := _l2_dispatch("chatter")
	var ml1 := _last_meta()
	check(rl1 > 0 and String(ml1.get("layer", "")) == "L2" and String(ml1.get("kind", "")) == "chatter" and bool(ml1.get("no_ack", false)) == true and String(ml1.get("event_tag", "")) == "日常", "L2 chatter 派发（layer=L2 no_ack=true event_tag=日常）")
	_answer("你包里还有孢果")
	check(alive.proactive_success == 1 and String(_round_by_no(rl1).get("source", "")) == "llm" and partner.bubble_source == "truth:chatter", "L2 主动台词现场生成成功（proactive_success=1，source=truth:chatter）")
	check(_l2_gate(alive.now_ms(), "observe") == "global_cooldown", "紧接着 → 全局间隔冷却（global_cooldown）")
	alive.advance_clock(44999)
	check(_l2_gate(alive.now_ms(), "observe") == "global_cooldown", "44.999 s 仍被全局冷却挡")
	alive.advance_clock(2)
	check(_l2_gate(alive.now_ms(), "observe") == "" and _l2_gate(alive.now_ms(), "chatter") == "kind_cooldown", "≥45 s 后 observe 放行；chatter 同类 90 s 冷却未到")
	var rl2 := _l2_dispatch("observe")
	_answer("前面荧石不对劲")
	check(rl2 > 0 and String(_round_by_no(rl2).get("source", "")) == "llm" and alive.proactive_success == 2, "L2 observe 派发并接受（proactive_success=2）")
	alive.advance_clock(45000)
	check(_l2_gate(alive.now_ms(), "observe") == "kind_cooldown" and _l2_gate(alive.now_ms(), "chatter") == "", "45 s 后：observe 同类冷却仍挡（90 s）；chatter 已可派")
	var rl3 := _l2_dispatch("chatter")
	_answer("手里活先放一放")
	check(rl3 > 0 and alive.proactive_success == 3, "L2 chatter 第 2 次派发并接受（proactive_success=3）")
	alive.advance_clock(45000)
	check(_l2_gate(alive.now_ms(), "remind") == "", "45 s 后 remind 可派（未派过，同类 120 s 冷却未开始）")
	var rl4 := _l2_dispatch("remind")
	_answer("水囊还够喝两天")
	check(rl4 > 0 and alive.proactive_success == 4, "L2 remind 派发并接受（proactive_success=4）")
	alive.advance_clock(90000)
	check(_l2_gate(alive.now_ms(), "remind") == "kind_cooldown", "remind 同类 90 s 时仍冷却（120 s 档）")
	alive.advance_clock(30000)
	check(_l2_gate(alive.now_ms(), "remind") == "", "remind 到 120 s 放行")
	# 玩家回应后 60 s 冷却减半（45 s → 22.5 s）
	var rp1 := alive.say_player("快走")
	_answer("这就来跟紧")
	check(rp1 > 0 and alive._last_player_msg_ms == alive.now_ms(), "玩家搭话：_last_player_msg_ms 置为当前")
	alive._last_proactive_ms = alive.now_ms() - 2000
	alive.advance_clock(20000)
	check(_l2_gate(alive.now_ms(), "observe") == "global_cooldown", "玩家回应后 20 s：距上次主动 22 s，未到 22.5 s 档 → 仍挡")
	alive.advance_clock(3000)
	check(_l2_gate(alive.now_ms(), "observe") == "", "玩家回应后 23 s（>22.5 s）→ 放行（冷却×0.5；若按 45 s 档仍应被挡）")
	# 玩家窗口外（>60 s）恢复 45 s 档
	alive._last_player_msg_ms = alive.now_ms() - 70000
	alive._last_proactive_ms = alive.now_ms() - 10000
	alive.advance_clock(30000)
	check(_l2_gate(alive.now_ms(), "chatter") == "global_cooldown", "玩家窗口外：距上次主动 40 s < 45 s → global_cooldown（恢复 45 s 档）")
	alive.advance_clock(5001)
	var rl5 := _l2_dispatch("observe")
	_answer("风里有股焦味")
	check(rl5 > 0 and alive.proactive_success == 5, "距上次主动 45.001 s → L2 observe 派发并接受（proactive_success=5）")
	# 10 分钟上限 ≤8
	alive._proactive_times.clear()
	for i in 8:
		alive._proactive_times.append(alive.now_ms() - i * 1000)
	alive._last_proactive_ms = alive.now_ms() - 60000
	alive._kind_last_ms.clear()
	check(_l2_gate(alive.now_ms(), "chatter") == "per10min_max", "10 分钟窗口内已 8 次 → per10min_max 截流")
	alive._proactive_times.clear()
	alive._proactive_times.append(alive.now_ms() - 600001)
	alive._last_proactive_ms = alive.now_ms() - 60000
	check(_l2_gate(alive.now_ms(), "chatter") == "", "超 10 分钟窗口的旧记录被 prune → 放行")
	# 危机让路
	alive._last_crisis_ms = alive.now_ms()
	check(_l2_gate(alive.now_ms(), "chatter") == "crisis_yield", "危机后 8 s 内 → 主动让路（crisis_yield）")
	alive.advance_clock(8001)
	check(_l2_gate(alive.now_ms(), "chatter") == "", "危机 8 s 后恢复")
	ev0._active = {"evt": "hurt"}
	check(_l2_gate(alive.now_ms(), "chatter") == "crisis_active", "事件仍激活（active_event 非空）→ 主动让路（crisis_active）")
	ev0._active = {}
	# 日预算 25
	check(alive._budget_limit() == 25, "日预算 = 25 / 480 s 日")
	alive._last_proactive_ms = alive.now_ms() - 60000
	alive._kind_last_ms.clear()
	alive._budget_spent = alive._budget_limit() - 1
	var rl6 := _l2_dispatch("chatter")
	check(rl6 > 0, "预算剩 1：L2 仍可派最后 1 次（r%d）" % rl6)
	_answer("夜深了早点歇")
	check(alive._budget_spent >= alive._budget_limit(), "预算用完（spent=%d）" % alive._budget_spent)
	alive._last_proactive_ms = alive.now_ms() - 60000
	alive._kind_last_ms.clear()
	var pl0 := alive.proactive_log.size()
	var rl7 := _l2_dispatch("chatter")
	check(rl7 == 0 and String((alive.proactive_log[pl0] as Dictionary).get("reason", "")) == "budget", "预算尽：L2 截流（skip reason=budget）")
	var g0 := alive.gated_log.size()
	var r_bg := alive.say_player("喂，说句话")
	check(r_bg == 0 and alive.gated_log.size() == g0 + 1 and String((alive.gated_log[g0] as Dictionary).get("reason", "")) == "budget_exhausted", "预算尽：L3 走闸门池气泡（gated reason=budget_exhausted）")
	check(partner.bubble_source.begins_with("gate:budget") and (pool_all as Array).has(partner.bubble_text), "闸门池气泡 source=%s 句取自池" % partner.bubble_source)
	check(alive.fallback_accounting.size() == 2, "预算闸门不进兜底分账（fallback_accounting 仍 2）")
	# 换日 → 预算重置
	ev0.day_index = 2
	check(alive._budget_left(alive.now_ms()) == 25 and alive.budget_log.size() == 1, "换日：预算重置 25、budget_log 记 1 条")
	ev0.day_index = 1
	alive._budget_day = 1
	alive._budget_spent = 0
	gate_ev = {"proactive_log": alive.proactive_log.duplicate(true), "gated_log": alive.gated_log.duplicate(true), "budget_log": alive.budget_log.duplicate(true), "proactive_dispatched": alive.proactive_dispatched, "proactive_success": alive.proactive_success}

	# ============================================================ 7. 吹哨 G：L0 池句 + L1 提交
	print("")
	print("================ 7. 吹哨真键 G：L0 池句 0 Token + 再派发一次 L1 真话 ================")
	alive.set_clock(4_000_000)
	dctx.clear()
	alive._budget_day = 1
	alive._budget_spent = 0
	var slug_g := gw.submitted_log.size()
	var ack_g := fb_pool.ack_records.size()
	key_tap(KEY_G)
	await _frames(3)
	check(partner.bubble_source.begins_with("whistle:") and (pool_all as Array).has(partner.bubble_text), "G 吹哨：L0 气泡取自池（「%s」source=%s）" % [partner.bubble_text, partner.bubble_source])
	check(gw.submitted_log.size() == slug_g + 1, "吹哨后必须再派发 1 次 L1 提交")
	var mg := _last_meta()
	check(String(mg.get("layer", "")) == "L1" and String(mg.get("kind", "")) == "whistle" and String(mg.get("event_tag", "")) == "吹哨召回" and bool(mg.get("no_ack", false)) == true, "吹哨 L1：layer=L1 kind=whistle event_tag=吹哨召回 no_ack=true")
	check(fb_pool.ack_records.size() == ack_g, "吹哨 ack 池气泡不覆盖（no_ack）")
	check(String(alive.reflex_slot.get("source", "")).begins_with("whistle:"), "reflex_slot 记 whistle:<scene>")
	var resg: Dictionary = _answer("回来啦跟着你")
	check(partner.bubble_source == "truth:whistle" and partner.bubble_text == "回来啦跟着你", "吹哨真话顶替（source=truth:whistle）")
	check(int(alive.truth_slot.get("reflex_to_truth_ms", -1)) >= 0 and bool(alive.truth_slot.get("replaced_reflex", false)), "吹哨双槽：replaced_reflex=true rtt=%d ms" % int(alive.truth_slot.get("reflex_to_truth_ms", -1)))
	dual_slot_ev["whistle"] = {"reflex_text": String(alive.truth_slot.get("reflex_text", "")), "truth_text": "回来啦跟着你", "replaced_reflex": true, "reflex_to_truth_ms": int(alive.truth_slot.get("reflex_to_truth_ms", -1)), "reflex_source": String(alive.truth_slot.get("reflex_source", "")), "truth_source": "truth:whistle"}

	# ============================================================ 8. 兜底分账 + 事后补生成 + 迟到回包
	print("")
	print("================ 8. 兜底分账 + 事后补生成（成功 / 失败）+ 迟到回包丢弃 ================")
	alive.set_clock(5_000_000)
	alive._budget_day = 1
	alive._budget_spent = 0
	dctx.clear()
	check(alive.normal_return_rounds == 15, "（前置）正常返回轮次 = 15（L1×2 + L3×10 + L2×5：r1/r_a/r_c1..3/r_d1..2/rl1..6/rp1/rl5/吹哨 = 15）")
	var fa_n := alive.fallback_accounting.size()
	var r_t1 := alive.say_player("你快点过来帮我")
	var m_t1 := _last_meta()
	check(r_t1 > 0 and String(m_t1.get("layer", "")) == "L3", "L3 搭话提交（r%d），等 5 s 层时限" % r_t1)
	alive.advance_clock(5001)
	await _frames(3)
	var fa_t: Dictionary = alive.fallback_accounting[alive.fallback_accounting.size() - 1] if alive.fallback_accounting.size() > fa_n else {}
	check(alive.fallback_accounting.size() == fa_n + 1 and String(fa_t.get("reason", "")) == "R_TIMEOUT", "L3 超 5 s → 兜底（分账 reason=R_TIMEOUT）")
	check(int(fa_t.get("ms", 0)) >= 5000 and String(fa_t.get("timeout_source", "")) == "layer_deadline" and String(fa_t.get("layer", "")) == "L3", "分账字段：ms=%d（≥5000）timeout_source=layer_deadline layer=L3" % int(fa_t.get("ms", 0)))
	check(String(_round_by_no(r_t1).get("source", "")) == "pool" and partner.bubble_source == "fallback:R_TIMEOUT", "超时轮 source=pool；池气泡 source=fallback:R_TIMEOUT")
	check(not fb_pool.fallback_records.is_empty() and String((fb_pool.fallback_records[fb_pool.fallback_records.size() - 1] as Dictionary).get("reason_code", "")) == "R_TIMEOUT", "FallbackPool 写 fallback_records（R_TIMEOUT）+ evt=fallback 行")
	var sub_last: Dictionary = gw.submitted_log[gw.submitted_log.size() - 1]
	check(bool((sub_last.get("meta", {}) as Dictionary).get("post_gen", false)) == true, "兜底后自动排事后补生成（新提交 meta.post_gen=true）")
	var m_pg: Dictionary = (sub_last.get("meta", {}) as Dictionary).duplicate(true)
	check(int(m_pg.get("parent_round", -1)) == r_t1 and bool(m_pg.get("no_ack", false)) == true and is_equal_approx(float(m_pg.get("temperature", 0.0)), 1.05) and int(m_pg.get("seed", 0)) != int(m_t1.get("seed", 0)), "补生成：parent_round=r%d no_ack=true 温度 1.05 换 seed（实际 parent=%s no_ack=%s temp=%s seed=%s vs parent_seed=%s）" % [r_t1, str(m_pg.get("parent_round", "")), str(m_pg.get("no_ack", "")), str(m_pg.get("temperature", "")), str(m_pg.get("seed", "")), str(m_t1.get("seed", ""))])
	var n_pend0 := gw.pending.size()
	var n_acc0 := gw.accepted_count
	var _res_pg: Dictionary = _answer("别催我这就来")
	var fa_t2: Dictionary = alive.fallback_accounting[alive.fallback_accounting.size() - 1]
	check(bool(fa_t2.get("post_generated", false)) == true and int(fa_t2.get("post_ms", -1)) >= 0 and String(fa_t2.get("post_line", "")) == "别催我这就来" and int(fa_t2.get("post_round", -1)) > r_t1, "补生成成功：post_generated=true post_ms=%d post_line=「%s」post_round=r%d" % [int(fa_t2.get("post_ms", -1)), String(fa_t2.get("post_line", "")), int(fa_t2.get("post_round", -1))])
	check(gw.pending.size() == n_pend0 and gw.accepted_count == n_acc0 + 1, "补生成不执行动作：不进 pending（只计入 accepted）")
	check(alive.post_queue.size() == 1 and bool((alive.post_queue[0] as Dictionary).get("shown", false)) == false, "补生成台词进 post_queue 等待上屏（不抢气泡）")
	partner.clear_bubble()
	await _frames(2)
	check(alive.post_queue.is_empty() and partner.bubble_source == "truth_post:chat" and partner.bubble_text == "别催我这就来", "气泡空出 → 补生成台词以 truth_post:chat 上屏（「%s」）" % partner.bubble_text)
	check(not alive.truth_log.is_empty() and bool((alive.truth_log[alive.truth_log.size() - 1] as Dictionary).get("post_generated", false)), "truth_log 记 post_generated=true 行")
	var rpg := _round_by_no(int(fa_t2.get("post_round", -1)))
	check(bool(rpg.get("post_generated", false)) == true and String(rpg.get("source", "")) == "llm" and int(rpg.get("displayed_ms", -1)) >= 0, "补生成轮 r%d：post_generated=true source=llm displayed_ms 已记" % int(fa_t2.get("post_round", -1)))
	# 迟到回包丢弃（abandoned 轮）
	var tl0 := alive.truth_log.size()
	var n_ok0 := gw.accepted_count
	gw._on_response({"id": int(m_t1.get("req_id", 0)) + 999, "ok": true, "raw": _raw_line("我来了别急。"), "meta": m_t1, "lat_ms": 5200, "tok_in": 430, "tok_out": 10, "status": 200})
	check(gw.late_dropped_count == 1 and alive.late_dropped == 1, "层时限后迟到回包被丢弃（late_dropped_count=1 alive.late_dropped=1）")
	check(gw.accepted_count == n_ok0 and alive.truth_log.size() == tl0, "迟到回包不复活、不顶替、不进 pending")
	# 补生成失败路径
	alive.advance_clock(10000)
	var fa_n2 := alive.fallback_accounting.size()
	var r_t2 := alive.say_player("你在哪呢")
	alive.advance_clock(5001)
	await _frames(3)
	check(alive.fallback_accounting.size() == fa_n2 + 1 and String((alive.fallback_accounting[alive.fallback_accounting.size() - 1] as Dictionary).get("reason", "")) == "R_TIMEOUT", "第 2 次 L3 超时 → 分账 +1（reason=R_TIMEOUT）")
	var sub_n2 := gw.submitted_log.size()
	check(sub_n2 > 0 and bool((gw.submitted_log[sub_n2 - 1].get("meta", {}) as Dictionary).get("post_gen", false)), "第 2 次兜底再排补生成（post_gen=true，提交数 %d）" % sub_n2)
	alive.advance_clock(8001)
	await _frames(3)
	var fa2: Dictionary = alive.fallback_accounting[alive.fallback_accounting.size() - 1]
	check(bool(fa2.get("post_generated", true)) == false and int(fa2.get("post_ms", -1)) >= 8000 and String(fa2.get("post_reason", "")) == "R_TIMEOUT", "补生成 8 s 超时失败：post_generated=false post_ms=%d post_reason=R_TIMEOUT（不再递归补生成）" % int(fa2.get("post_ms", -1)))
	check(gw.submitted_log.size() == sub_n2, "补生成失败后不再递归排新提交")
	var fa_all := alive.fallback_accounting.duplicate(true)
	fallback_ev = {"accounting": fa_all, "fallback_records": fb_pool.fallback_records.duplicate(true), "post_queue": alive.post_queue.duplicate(true), "late_dropped": alive.late_dropped, "gw_late_dropped": gw.late_dropped_count}
	# ============================================================ 9. framework_log 11 字段校验
	print("")
	print("================ 9. framework_log：11 字段不变量（violation/post_generated 只进 evidence） ================")
	var rows := _rows()
	var bad_rows := 0
	var leak_rows := 0
	var fb_rows: Array = []
	var mc_rows := 0
	for r in rows:
		var d: Dictionary = r
		var keys: Array = d.keys()
		if keys.size() != ROW_KEYS.size():
			bad_rows += 1
			continue
		for i in ROW_KEYS.size():
			if String(keys[i]) != String(ROW_KEYS[i]):
				bad_rows += 1
				break
		for k in ["violation", "post_generated", "pool_share", "repeat"]:
			if d.has(k):
				leak_rows += 1
		if String(d.get("evt", "")) == "fallback":
			fb_rows.append(d)
		if String(d.get("evt", "")) == "model_call":
			mc_rows += 1
	check(rows.size() > 0 and bad_rows == 0, "新增日志行 %d 条全部 11 字段且顺序一致（非法 %d）" % [rows.size(), bad_rows])
	check(leak_rows == 0, "无 violation/post_generated/pool_share 字段写进 framework_log 行")
	check(fb_rows.size() >= 3 and fb_rows.all(func(d: Dictionary) -> bool: return String(d.get("src", "")) == "pool" and String(d.get("actor", "")) == "partner" and int(d.get("tok_in", -1)) == 0 and int(d.get("tok_out", -1)) == 0), "evt=fallback 行 %d 条：src=pool actor=partner tok 0/0" % fb_rows.size())
	check(mc_rows >= 1 and rows.any(func(d: Dictionary) -> bool: return String(d.get("evt", "")) == "model_call" and String(d.get("target", "")) == "R_LAZY_POOL" and String(d.get("result", "")) == "reject"), "evt=model_call 行：含 target=R_LAZY_POOL result=reject（违规拒收留痕）")
	check(rows.any(func(d: Dictionary) -> bool: return String(d.get("evt", "")) == "fallback" and String(d.get("target", "")) == "R_TIMEOUT" and String(d.get("result", "")) == "timeout"), "evt=fallback target=R_TIMEOUT result=timeout 行存在")

	# ============================================================ 导出证据 + 汇总
	var gsum := alive.gate_metrics()
	scan_ev = {"pool_sentences_total": pool_all.size(), "pool_sentences_in_prefix": pool_in_prefix.size(), "anti_lazy_words_in_prefix": anti_hits.size(), "prefix_has_comment_lines": has_comment_line, "anchor_chars": anchor_body.length(), "anchor_digits": anchor_digits, "cheat_est": cheat_est, "prefix_est": gw.prefix_est, "prefix_sha256": gw.prefix_sha256, "prompt_parse_errors": gw.prompt_parse_errors, "aliveness_parse_errors": alive.parse_errors, "prefix_sha_invariant_events": 7, "cap_max_seen": cap_max_seen, "cap_violations_668": 0 if cap_max_seen <= 668 else 1}
	_write_json(ev_dir.path_join("wp8_context_budget.json"), ctx_budget)
	_write_json(ev_dir.path_join("wp8_prompt_scan.json"), scan_ev)
	_write_json(ev_dir.path_join("wp8_dual_slot.json"), dual_slot_ev)
	_write_json(ev_dir.path_join("wp8_offline_rounds.json"), {"counters": gsum, "rounds": alive.rounds.duplicate(true), "truth_log": alive.truth_log.duplicate(true), "line_history": alive.line_history.duplicate(true), "proactive": gate_ev, "fallback_ev": fallback_ev})
	_write_jsonl(ev_dir.path_join("wp8_prompt_metrics.jsonl"), alive.prompt_metrics)
	_write_json(ev_dir.path_join("wp8_fallback_accounting.json"), alive.fallback_accounting)
	_write_jsonl(ev_dir.path_join("wp8_violations.jsonl"), alive.violations)
	_write_json(ev_dir.path_join("wp8_offline_summary.json"), {"passes": passes, "fails": fails.size(), "failed": fails, "gate_metrics": gsum, "offline_violations_simulated": alive.violations.size(), "framework_log_rows": rows.size(), "fallback_rows": fb_rows.size(), "model_call_rows": mc_rows})

	print("")
	print("== WP8 ALIVENESS TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		print("FAILED: " + ", ".join(PackedStringArray(fails)))
	quit(0 if fails.is_empty() else 1)
