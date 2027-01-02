class_name Aliveness
extends Node
## S0 WP8 · 四层通道 + 双槽 + 防「NPC 化」（GLM 活性系统 v1 §1/§4 + 审计 40 号修订）
##
## 四层：
##   L0 反射（WP6/WP7 已有，0 Token，池句/规则直连 src=rule，≤200 ms）—— 唯一合法池区；本节点只记 reflex_slot 供顶替
##   L1 反应（事件 hurt / hp_low / threat_touch / nightfall / 吹哨 whistle 后的真话）：模型现场生成 src=llm，时限 ≤3 s
##   L2 主动（chatter / observe / remind 心跳）：模型现场生成，≤3 s；受配额（≥3 且 ≤8 / 10 真实分钟）+ 冷却 + 日预算
##   L3 陪伴（玩家搭话自由对话）：模型现场生成，≤5 s
## 双槽：reflex_slot（L0 池句气泡）→ truth_slot（L1–L3 模型台词在时限内异步顶替/追加）：apply_truth() 顶替时记 reflex_to_truth_ms
## 防偷懒（修订 A：全在代码里，prompt 里不写）：lazy_pool 撞池 / 最近 20 条复读（同款 3 连）/ 同句 600 s 冷却
##   → 网关 SchemaGate 之后调用本节点 audit_output() → accept / resample（换 seed、温度 +0.15 步进，最多 1/2 次）/ violation
##   → 违规照实入 violations，并扣额度（不得把抄池当真话）；违规/pg 只进 evidence，framework_log 11 字段不动
## 兜底免责分账：L1/L2 超 3 s、L3 超 5 s、JSON 崩、断网 → 池兜底（evt=fallback 行由 FallbackPool 照旧写）
##   + evidence 侧 fallback_accounting[]：{reason, ms, post_generated, post_ms}；兜底后后台事后补生成（换 seed、不抢气泡）
## 数值全部读 project/config/s1_aliveness.json（不留裸常量；缺文件时兜底值与表一致）。

signal truth_applied(rec: Dictionary)
signal round_finished(rec: Dictionary)
signal violation_recorded(rec: Dictionary)
signal fallback_recorded(rec: Dictionary)

const CFG_NAME := "s1_aliveness.json"
const SENTENCE_NORM_CHARS := " \t\r\n　。，、！？；：“”‘’…—·,.!?;:\"'()（）【】[]{}<>《》"
const SENTENCE_ENDS := "。？！?!"

var cfg: Dictionary = {}
var parse_errors: Array = []

var gateway: ModelGateway = null
var dialogue_ctx: DialogueContext = null
var partner: PartnerEntity = null
var player: Entity = null
var pool: FallbackPool = null
var event_v0: EventV0 = null
var log_writer: FrameworkLogWriter = null
var project_dir: String = ""

var enabled: bool = false          # 总开关（--script 默认关；main 在非脚本模式或 --with-aliveness 打开）
var auto_proactive: bool = true    # L2 心跳自动触发（enabled 时有效）
var clock_ms: int = -1             # >=0 → 测试时钟（确定性）；<0 → Time.get_ticks_msec()
var bias: float = 0.0              # 情绪漂移（S0 恒 0；S1 接这里）
var easter_flag: bool = false      # 彩蛋位（S0 恒 false，不预埋彩蛋代码）
var _seed_base: int = 20261222
var _seed_counter: int = 0

# ---- 轮次数据
var rounds: Array = []             # 全部轮次（含 post_gen / stale）
var _active: Dictionary = {}       # round_id → round（未结束）
var _by_no: Dictionary = {}        # round 序号 → round
var _abandoned: Dictionary = {}    # round_id → true（层时限到点已兜底：迟到回包丢弃）
var _submit_queue: Array = []      # WP8 单飞：已建轮、等待工作线程空闲后再提交的轮次（FIFO）
var _round_seq: int = 0

# ---- 台词/双槽
var line_history: Array = []       # 最近 history_window(=20) 条台词 {text, norm, t_ms, layer, kind, source, round}
var sentence_log: Array = []       # 本次会话全部真话（同句 600 s 冷却用）
var truth_log: Array = []
var truth_slot: Dictionary = {}
var reflex_slot: Dictionary = {}
var post_queue: Array = []

# ---- 证据
var violations: Array = []
var fallback_accounting: Array = []
var prompt_metrics: Array = []
var gated_log: Array = []
var proactive_log: Array = []
var budget_log: Array = []

# ---- 配额/冷却/预算
var _proactive_times: Array = []
var _kind_last_ms: Dictionary = {}
var _last_proactive_ms: int = -1
var _last_player_msg_ms: int = -1
var _last_crisis_ms: int = -1
var _budget_day: int = -1
var _budget_spent: int = 0
var _quota_block_kinds: Dictionary = {}
var _heartbeat_rr: int = 0
var _last_heartbeat_poll_ms: int = -1

# ---- 计数
var dispatched: int = 0
var accepted_rounds: int = 0
var normal_return_rounds: int = 0
var violation_rounds: int = 0
var pool_substituted: int = 0
var proactive_dispatched: int = 0
var proactive_success: int = 0
var late_dropped: int = 0

# ================================================================== 装配

func _cfg(path: String, fallback: Variant) -> Variant:
	var cur: Variant = cfg
	for k in path.split("."):
		if typeof(cur) != TYPE_DICTIONARY or not (cur as Dictionary).has(k):
			return fallback
		cur = (cur as Dictionary)[k]
	return cur

func configure(p_gateway: ModelGateway, p_dialogue: DialogueContext, p_partner: PartnerEntity, p_player: Entity, p_pool: FallbackPool, p_ev: EventV0, p_log: FrameworkLogWriter, p_project_dir: String = "") -> bool:
	gateway = p_gateway
	dialogue_ctx = p_dialogue
	partner = p_partner
	player = p_player
	pool = p_pool
	event_v0 = p_ev
	log_writer = p_log
	project_dir = p_project_dir if p_project_dir != "" else ProcManager.default_project_dir()
	parse_errors.clear()
	cfg = {}
	var p := project_dir.path_join("config").path_join(CFG_NAME)
	if not FileAccess.file_exists(p):
		parse_errors.append("s1_aliveness.json 不存在：%s" % p)
	else:
		var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if typeof(v) != TYPE_DICTIONARY:
			parse_errors.append("s1_aliveness.json 不是 JSON 对象")
		else:
			cfg = v
	for k in ["channels", "proactive", "daily_budget", "output", "temperature", "bias", "seed", "repeat", "lazy_pool", "truth_slot", "fallback", "prompt", "event_labels"]:
		if not cfg.has(k):
			parse_errors.append("s1_aliveness.json 缺节：%s" % k)
	_seed_base = int(_cfg("seed.base", 20261222))
	bias = float(_cfg("bias.s0_value", 0.0))
	if int(_cfg("prompt.input_hard_cap", 668)) != TokenBudget.input_hard_cap():
		parse_errors.append("s1_aliveness.prompt.input_hard_cap=%d 与 runtime_manifest.token_budget.input_hard_cap=%d 不同源" % [int(_cfg("prompt.input_hard_cap", 668)), TokenBudget.input_hard_cap()])
	if gateway != null and is_instance_valid(gateway):
		if gateway.has_signal("fallback_requested") and not gateway.fallback_requested.is_connected(_on_fallback_requested):
			gateway.fallback_requested.connect(_on_fallback_requested)
		if gateway.has_signal("packet_rejected") and not gateway.packet_rejected.is_connected(_on_rejected):
			gateway.packet_rejected.connect(_on_rejected)
		if gateway.has_signal("request_submitted") and not gateway.request_submitted.is_connected(_on_request_submitted):
			gateway.request_submitted.connect(_on_request_submitted)
	return parse_errors.is_empty()

func set_enabled(v: bool, auto: bool = true) -> void:
	enabled = v
	auto_proactive = auto and v

func now_ms() -> int:
	if clock_ms >= 0:
		return clock_ms
	return Time.get_ticks_msec()

func set_clock(ms: int) -> void:
	clock_ms = ms

func clear_clock() -> void:
	clock_ms = -1

func advance_clock(delta_ms: int) -> int:
	if clock_ms < 0:
		clock_ms = Time.get_ticks_msec()
	clock_ms += delta_ms
	return clock_ms

# ================================================================== 温度 / seed / 天数 / 预算

## 温度 = base + bias_coef×|bias| + easter_bonus×彩蛋位，clamp [0.9, 1.15]（复核单 39；S0 bias=0 → 0.9）
func temp_for(bias_val: float = -999.0, easter: bool = false) -> float:
	var b := bias if bias_val <= -998.0 else bias_val
	var t: float = float(_cfg("temperature.base", 0.9)) + float(_cfg("temperature.bias_coef", 0.05)) * absf(float(b))
	if easter:
		t += float(_cfg("temperature.easter_bonus", 0.1))
	return clampf(t, float(_cfg("temperature.clamp_min", 0.9)), float(_cfg("temperature.clamp_max", 1.15)))

## 复读/抄池重采样温度：base 温度 + step×k（k=第几次重采样，1 起），clamp [0.9, 1.15]
func temp_resample(k: int, bias_val: float = -999.0, easter: bool = false) -> float:
	var step := float(_cfg("repeat.resample_temp_step", 0.15))
	var t := temp_for(bias_val, easter) + step * float(k)
	return clampf(t, float(_cfg("temperature.clamp_min", 0.9)), float(_cfg("temperature.clamp_max", 1.15)))

## 每次生成换 seed（禁固定）；重采样必换
func next_seed() -> int:
	_seed_counter += 1
	var s := (_seed_base + _seed_counter * 104729 + _seed_counter * _seed_counter * 31) % 2147483647
	if s <= 0:
		s += 104729
	return s

func _label(kind: String) -> String:
	var el: Dictionary = _cfg("event_labels", {})
	if el.has(kind):
		return String(el[kind])
	return String(el.get("default", "日常"))

func current_day() -> int:
	if event_v0 != null and is_instance_valid(event_v0):
		return int(event_v0.day_index)
	return 1

func _budget_limit() -> int:
	var per := int(_cfg("daily_budget.per_day", 25))
	var alt: Dictionary = _cfg("daily_budget.alt", {})
	if event_v0 != null and is_instance_valid(event_v0) and event_v0.has_method("_day_len"):
		var dl := float(event_v0.call("_day_len"))
		if dl >= float(alt.get("day_length_s", 660)) - 0.5:
			return int(alt.get("per_day", 34))
	return per

func _roll_day(now: int) -> void:
	var d := current_day()
	if d != _budget_day:
		if _budget_day >= 0:
			budget_log.append({"from_day": _budget_day, "to_day": d, "spent_prev": _budget_spent, "limit": _budget_limit(), "t_ms": now})
		_budget_day = d
		_budget_spent = 0
		_quota_block_kinds.clear()
		_proactive_times.clear()

func _budget_left(now: int) -> int:
	_roll_day(now)
	return _budget_limit() - _budget_spent

func _spend_budget(n: int) -> void:
	_budget_spent += n

# ================================================================== 入口：L1 事件 / 吹哨 / L2 心跳 / L3 搭话

## EventV0.event_fired 信号接线：L0 反射气泡已出（池句/规则 ≤200 ms）→ 记 reflex_slot + 派发 L1 真话
func on_event(rec: Dictionary) -> void:
	if not enabled:
		return
	var evt := String(rec.get("evt", ""))
	if evt == "":
		return
	var now := now_ms()
	_last_crisis_ms = now
	reflex_slot = {"text": String(rec.get("sentence", "")), "source": "event:" + evt, "t_ms": now, "layer": "L0", "event": evt}
	dispatch_layer("L1", evt, "", _label(evt), {"source_event": evt})

## AiOps.op_done 信号接线：吹哨 G 软召回（GLM 回执 58 ①）→ L0 池句/原因句照旧 0 ms 出 → ok 与 reject 都记 reflex_slot 并派发一次 L1
##   · ok：reflex 文本 = 应哨池句（source whistle:<scene>）；· reject：reflex 文本 = 拒绝原因句（source whistle_reject:<reason>）
func on_op_done(entry: Dictionary) -> void:
	if not enabled:
		return
	if String(entry.get("op", "")) != "whistle":
		return
	var res := String(entry.get("result", ""))
	if res == "ok":
		var now := now_ms()
		var sc := String(entry.get("bubble_scene", "whistle"))
		reflex_slot = {"text": String(entry.get("bubble_text", "")), "source": "whistle:" + sc, "t_ms": now, "layer": "L0", "event": "whistle"}
		dispatch_layer("L1", "whistle", "", _label("whistle"), {"source_op": "whistle"})
	elif res == "reject":
		var now2 := now_ms()
		var reason := String(entry.get("reason", ""))
		var rtxt := String(entry.get("reason_text", ""))
		if rtxt == "":
			rtxt = String(entry.get("bubble_text", ""))
		reflex_slot = {"text": rtxt, "source": "whistle_reject:" + reason, "t_ms": now2, "layer": "L0", "event": "whistle", "reason": reason}
		dispatch_layer("L1", "whistle", "", _label("whistle"), {"source_op": "whistle", "whistle_reason": reason})

## L3：玩家主动搭话（D13a：聊天输入窗 ChatInputUi 提交 → say_player；soak 测试脚本化调用同一入口）
## D13a 关键时序：L0 立回（转向 + idle 池句 ack 气泡 + 歪头 + ack_records + input_ack_log + reflex_slot）挪到本函数调用瞬间，
## 与 LLM 是否就绪 / 上一条是否在途无关（aliveness 单飞排队时 _submit 可能延后数秒，ack 不能等它）→ 提交即 ≤200 ms 可见反应（F-09）。
func say_player(text: String) -> int:
	if not enabled:
		return 0
	var now := now_ms()
	_last_player_msg_ms = now
	_roll_day(now)
	if _budget_left(now) <= 0:
		_gate_pool_fallback("L3", "chat", "budget_exhausted", _label("chat"))
		return 0
	_ack_chat_now(now, text)
	return dispatch_layer("L3", "chat", text, _label("chat"))

## D13a：聊天提交瞬间的 L0 立回（沿用 FallbackPool.ack_chat 现有 ack 池句/气泡/转向/歪头 + EventV0.log_chat_ack 记 input_ack_log + reflex_slot）
func _ack_chat_now(now: int, text: String) -> void:
	var info: Dictionary = {}
	if pool != null and is_instance_valid(pool) and bool(pool.get("enabled")) and pool.has_method("ack_chat"):
		info = pool.ack_chat(text, 0, {"layer": "L3", "kind": "chat", "phase": "aliveness_chat_ack", "submitted_ms": now})
	var ack_text := String(info.get("sentence", ""))
	if ack_text == "" and partner != null and is_instance_valid(partner) and partner.bubble_is_override():
		ack_text = String(partner.bubble_text)
	reflex_slot = {"text": ack_text, "source": "request_ack", "t_ms": now, "layer": "L0"}
	if event_v0 != null and is_instance_valid(event_v0) and event_v0.has_method("log_chat_ack"):
		event_v0.log_chat_ack(info)

## 派发一轮 L1 / L2 / L3：过配额/冷却/预算门 → 建轮次 → 组请求交网关（src=llm；0 池句进 prompt）
func dispatch_layer(layer: String, kind: String, user_text: String, event_tag: String = "", extra: Dictionary = {}) -> int:
	if not enabled:
		return 0
	var now := now_ms()
	_roll_day(now)
	if layer == "L2":
		var why := _l2_gate(now, kind)
		if why != "":
			proactive_log.append({"t_ms": now, "kind": kind, "result": "skip", "reason": why})
			return 0
	if _budget_left(now) <= 0:
		if layer == "L2":
			proactive_log.append({"t_ms": now, "kind": kind, "result": "skip", "reason": "budget"})
		else:
			_gate_pool_fallback(layer, kind, "budget_exhausted", event_tag)
		return 0
	var round := _new_round(layer, kind, user_text, event_tag, false, -1)
	if layer == "L2":
		_proactive_times.append(now)
		_last_proactive_ms = now
		_kind_last_ms[kind] = now
		proactive_dispatched += 1
		proactive_log.append({"t_ms": now, "kind": kind, "result": "dispatch", "round": round.round, "reason": ""})
	return int(round.round)

func _new_round(layer: String, kind: String, user_text: String, event_tag: String, post_gen: bool, parent_no: int) -> Dictionary:
	_round_seq += 1
	var now := now_ms()
	var rid := "r%03d" % _round_seq
	var deadline_ms := int(_cfg("fallback.post_generate_timeout_ms", 8000)) if post_gen else int(_cfg("channels.%s.deadline_ms" % layer, 3000))
	var tag := event_tag if event_tag != "" else _label(kind)
	var rd := {
		"round": _round_seq, "round_id": rid, "layer": layer, "kind": kind, "event_tag": tag,
		"post_gen": post_gen, "parent_round": parent_no, "user_text": user_text,
		"t_ms": now, "deadline_ms": deadline_ms, "deadline_at_ms": now + deadline_ms, "epoch": (gateway.epoch if gateway != null else 0),
		"seed": 0, "temperature": 0.0, "max_tokens": int(_cfg("output.max_tokens", 40)),
		"attempts": [], "resamples": [], "resample_reasons": [], "lazy_resamples": 0, "repeat_resamples": 0,
		"violation": "", "violation_code": "", "source": "", "final_line": "", "raw_reply": "",
		"done": false, "abandoned": false, "metrics_written": false, "lat_ms": -1, "t_end_ms": -1,
		"trim": {}, "prompt": {}, "post_generated": false, "displayed_ms": -1, "fallback_idx": -1,
		"truth_apply": {}, "post_gen_started": false,
	}
	rounds.append(rd)
	_by_no[_round_seq] = rd
	_active[rid] = rd
	_enqueue_round(rd)
	return rd

## WP8 单飞（2026-12-22 soak 首跑暴露：InferenceClient 单工作线程严格串行，重叠 2 条即互相挤爆层时限 → 超时 → 补生成再入队 → 雪崩）：
## 同一时刻只放 1 条在途；入队等待期间不计层时限，层时限从真正 _submit 那刻起算
func _enqueue_round(round: Dictionary) -> void:
	round["deadline_at_ms"] = -1
	_submit_queue.append(round)
	_drain_submit_queue()

func _drain_submit_queue() -> void:
	if _submit_queue.is_empty() or gateway == null or not is_instance_valid(gateway):
		return
	while not _submit_queue.is_empty():
		if not gateway.llm_ready() or gateway.is_busy():
			return
		var rd: Dictionary = _submit_queue.pop_front()
		if bool(rd.get("done", false)) or bool(rd.get("abandoned", false)):
			continue
		_submit(rd, 0)

func _submit(round: Dictionary, attempt_idx: int) -> void:
	if attempt_idx == 0:
		round["seed"] = next_seed()
		round["temperature"] = temp_resample(1) if bool(round.post_gen) else temp_for(bias, easter_flag)
	var now := now_ms()
	var att := {
		"attempt": attempt_idx, "seed": int(round.seed), "temperature": float(round.temperature),
		"submitted_ms": now, "req_id": -1, "lat_ms": -1, "tok_in": 0, "tok_out": 0,
		"raw_reply": "", "line": "", "verdict": "pending", "prompt_ms": null, "predicted_ms": null,
		"cached_tokens": null, "cache_n": null, "line_clipped": false,
	}
	round.attempts.append(att)
	round["deadline_at_ms"] = now + int(round.deadline_ms)
	var meta := {
		"phase": "aliveness_post" if bool(round.post_gen) else "aliveness",
		"layer": round.layer, "kind": round.kind, "round_id": round.round_id, "round": round.round,
		"event_tag": round.event_tag, "post_gen": bool(round.post_gen), "attempt": attempt_idx,
		"parent_round": int(round.parent_round),
		"no_ack": (String(round.layer) != "L3") or bool(round.post_gen),
		# D13a：L3 聊天已在 say_player 提交瞬间 ack（_ack_chat_now）→ 标记 ack_done，提交/重提交时 FallbackPool 与 _on_request_submitted 均不再二次 ack
		"ack_done": (String(round.layer) == "L3") and not bool(round.post_gen),
		"epoch": int(round.epoch),
	}
	var opts := {"max_tokens": int(round.max_tokens), "temperature": float(round.temperature), "seed": int(round.seed), "cache_prompt": true, "response_format": {"type": "json_object"}}
	var rid := gateway.submit_text(String(round.user_text), meta, opts)
	att["req_id"] = rid
	if not gateway.submitted_log.is_empty():
		var last: Dictionary = gateway.submitted_log[gateway.submitted_log.size() - 1]
		round["prompt"] = ((last.get("meta", {}) as Dictionary).get("prompt_metrics", {}) as Dictionary).duplicate(true)
	dispatched += 1

## 网关重采样入队后回填（新 req_id / 新 seed / 新温度 / 截止时间自本次尝试重计）
func note_resubmitted(round_id: String, new_req_id: int, meta2: Dictionary) -> void:
	if not _active.has(round_id):
		return
	var round: Dictionary = _active[round_id]
	if round.attempts.is_empty():
		return
	var att: Dictionary = round.attempts[round.attempts.size() - 1]
	att["req_id"] = new_req_id
	att["submitted_ms"] = now_ms()
	att["seed"] = int(meta2.get("seed", att.get("seed", 0)))
	att["temperature"] = float(meta2.get("temperature", att.get("temperature", 0.0)))
	round["seed"] = att["seed"]
	round["temperature"] = att["temperature"]
	round["deadline_at_ms"] = now_ms() + int(round.deadline_ms)
	if typeof(meta2.get("prompt_metrics", null)) == TYPE_DICTIONARY:
		round["prompt"] = (meta2["prompt_metrics"] as Dictionary).duplicate(true)

func _on_request_submitted(req_id: int, user_text: String, meta: Dictionary) -> void:
	if not enabled:
		return
	var rid := String(meta.get("round_id", ""))
	if rid == "" or not _active.has(rid):
		return
	if bool(meta.get("no_ack", false)):
		return
	# D13a：L3 的 ack 已在 say_player 提交瞬间完成（meta.ack_done=true，reflex_slot 已记）→ 提交时不再重复记/不二次 ack
	if bool(meta.get("ack_done", false)):
		return
	# L3：FallbackPool 的 ack 池句立回（0 ms 反射）已挂气泡 → 记 reflex_slot 供双槽顶替
	var now := now_ms()
	var bt := ""
	if partner != null and is_instance_valid(partner):
		bt = String(partner.bubble_text)
	reflex_slot = {"text": bt, "source": "request_ack", "t_ms": now, "layer": "L0"}

# ================================================================== 主循环：层时限 / 事后补生成队列 / L2 心跳

func _process(_delta: float) -> void:
	if not enabled:
		return
	var now := now_ms()
	# 0) WP8 单飞：工作线程空闲且 LLM 就绪 → 放队头一条提交（层时限此刻起算）
	_drain_submit_queue()
	# 1) 层时限到点 → 兜底（免责 + 事后补生成），并标 abandoned 丢弃迟到回包
	#    （仍在排队未提交的轮：等不到就绪超过 queue_max_wait_ms 也按兜底走，不无限挂着）
	var queued_max_wait_ms := int(_cfg("channels.queue_max_wait_ms", 15000))
	var expired: Array = []
	for rid in _active.keys():
		var r: Dictionary = _active[rid]
		if bool(r.get("done", false)) or bool(r.get("abandoned", false)):
			continue
		var dl_at := int(r.get("deadline_at_ms", -1))
		if dl_at < 0:
			if now - int(r.get("t_ms", now)) >= queued_max_wait_ms:
				expired.append(rid)
			continue
		if now >= dl_at:
			expired.append(rid)
	for rid in expired:
		if _active.has(rid):
			_timeout_round(_active[rid])
	# 2) 事后补生成台词队列：不抢气泡，当前无 override 气泡时上屏
	if not post_queue.is_empty() and partner != null and is_instance_valid(partner) and not partner.bubble_is_override():
		var head: Dictionary = post_queue[0]
		if not bool(head.get("shown", false)):
			var md := int(_cfg("truth_slot.min_display_ms", 2000))
			partner.set_bubble(String(head.get("line", "")), md, "truth_post:" + String(head.get("kind", "")))
			head["shown"] = true
			head["shown_ms"] = now
			var rn := int(head.get("round", 0))
			if _by_no.has(rn):
				(_by_no[rn] as Dictionary)["displayed_ms"] = now
			truth_log.append({"text": String(head.get("line", "")), "kind": String(head.get("kind", "")), "round": rn, "layer": String(head.get("layer", "")), "shown_ms": now, "until_ms": now + md, "replaced_reflex": false, "reflex_to_truth_ms": -1, "post_generated": true})
			post_queue.pop_front()
	# 3) L2 心跳
	if auto_proactive:
		_tick_heartbeat(now)

func _timeout_round(round: Dictionary) -> void:
	if bool(round.get("done", false)) or bool(round.get("abandoned", false)):
		return
	var rid := String(round.round_id)
	round["abandoned"] = true
	_abandoned[rid] = true
	var now := now_ms()
	var dl := int(round.deadline_ms)
	var waited := dl
	var sub_ms := now - dl
	var tkind := "layer_deadline"
	if int(round.get("deadline_at_ms", -1)) < 0:
		# 排队等不到 LLM 就绪（或一直忙）→ 未真正提交，按时限外等待计
		waited = now - int(round.get("t_ms", now))
		sub_ms = now - waited
		tkind = "queue_wait"
		round["deadline_at_ms"] = now
	var meta := {"round_id": rid, "layer": round.layer, "kind": round.kind, "round": round.round, "post_gen": bool(round.post_gen), "phase": "aliveness", "epoch": int(round.epoch), "submitted_ms": sub_ms, "lat_ms": waited, "timeout_kind": tkind}
	var res: Dictionary = gateway.deliver_timeout(meta)
	if String(res.get("reason_code", "")) == "R_STALE_AFTER_EVENT":
		_mark_stale(round)

func _mark_stale(round: Dictionary) -> void:
	if bool(round.get("done", false)):
		return
	round["done"] = true
	round["abandoned"] = true
	round["source"] = "stale"
	round["t_end_ms"] = now_ms()
	_abandoned[String(round.round_id)] = true
	_active.erase(String(round.round_id))
	_write_metrics(round)
	round_finished.emit(round)

func is_round_abandoned(round_id: String) -> bool:
	return _abandoned.has(round_id)

func note_late_response(round_id: String, lat_ms: int) -> void:
	late_dropped += 1
	var key := int(String(round_id).trim_prefix("r"))
	if _by_no.has(key):
		(_by_no[key] as Dictionary)["late_drop_ms"] = lat_ms

# ---- L2 门控

func _l2_gate(now: int, kind: String) -> String:
	if not auto_proactive:
		return "auto_off"
	if gateway != null and is_instance_valid(gateway):
		if not gateway.llm_ready():
			return "llm_not_ready"
		if gateway.is_busy() or not _submit_queue.is_empty():
			return "llm_busy"
	if not (_cfg("proactive.kinds_s0", ["chatter", "observe", "remind"]) as Array).has(kind):
		return "kind_not_s0"
	if _quota_block_kinds.has(kind):
		return "quota_blocked_by_violation"
	if event_v0 != null and is_instance_valid(event_v0) and not event_v0.active_event().is_empty():
		return "crisis_active"
	if _last_crisis_ms >= 0 and now - _last_crisis_ms < int(_cfg("proactive.crisis_yield_ms", 8000)):
		return "crisis_yield"
	var factor := 1.0
	if _last_player_msg_ms >= 0 and now - _last_player_msg_ms <= int(_cfg("proactive.player_reply_window_ms", 60000)):
		factor = float(_cfg("proactive.player_reply_cooldown_factor", 0.5))
	var g := int(_cfg("proactive.global_min_interval_ms", 45000))
	if _last_proactive_ms >= 0 and now - _last_proactive_ms < int(round(float(g) * factor)):
		return "global_cooldown"
	var kcd_map: Dictionary = _cfg("proactive.same_kind_cooldown_ms", {})
	if _kind_last_ms.has(kind) and now - int(_kind_last_ms[kind]) < int(round(float(kcd_map.get(kind, 0)) * factor)):
		return "kind_cooldown"
	_prune_proactive(now)
	if _proactive_times.size() >= int(_cfg("proactive.per_10min_max", 8)):
		return "per10min_max"
	if _budget_left(now) <= 0:
		return "budget"
	return ""

func _prune_proactive(now: int) -> void:
	var win := int(_cfg("proactive.window_ms", 600000))
	var keep: Array = []
	for t in _proactive_times:
		if now - int(t) < win:
			keep.append(t)
	_proactive_times = keep

func _tick_heartbeat(now: int) -> void:
	if now - _last_heartbeat_poll_ms < int(_cfg("proactive.heartbeat_poll_ms", 1000)):
		return
	_last_heartbeat_poll_ms = now
	var kinds: Array = _cfg("proactive.kinds_s0", ["chatter", "observe", "remind"])
	for i in kinds.size():
		var kind := String(kinds[(_heartbeat_rr + i) % kinds.size()])
		if _l2_gate(now, kind) == "":
			_heartbeat_rr = (_heartbeat_rr + i + 1) % kinds.size()
			dispatch_layer("L2", kind, "", _label("heartbeat"))
			return

func _gate_pool_fallback(layer: String, kind: String, reason: String, event_tag: String) -> void:
	var now := now_ms()
	var sentence := ""
	if (layer == "L3" or layer == "L2") and pool != null and is_instance_valid(pool) and bool(pool.get("enabled")):
		sentence = pool.say("idle", "gate:" + reason)
		if partner != null and is_instance_valid(partner):
			partner.set_bubble(sentence, int(_cfg("truth_slot.min_display_ms", 2000)), "gate:" + reason)
	gated_log.append({"layer": layer, "kind": kind, "reason": reason, "t_ms": now, "sentence": sentence, "event_tag": event_tag})

# ================================================================== 输出后检（修订 A：代码硬检查，不在 prompt）

## 网关 SchemaGate 通过后调用：返回 {verdict: accept | resample | violation | postgen_reject, ...}
func audit_output(res: Dictionary, raw_text: String, m: Dictionary) -> Dictionary:
	if not enabled:
		return {"verdict": "accept"}
	var rid := String(m.get("round_id", ""))
	if rid == "" or not _active.has(rid):
		return {"verdict": "accept"}
	var round: Dictionary = _active[rid]
	if bool(round.get("done", false)) or bool(round.get("abandoned", false)):
		return {"verdict": "accept"}
	var pkt: Dictionary = res.get("packet", {})
	var line := String(pkt.get("line", ""))
	var now := now_ms()
	_fill_attempt(round, raw_text, line, m, now)
	# 输出口径 ≤ max_chars(20)：超长按句末收口，收不住硬截（超长截断）
	var clip := _clip_line(line)
	if bool(clip["clipped"]):
		line = String(clip["line"])
		pkt["line"] = line
		if not round.attempts.is_empty():
			(round.attempts[round.attempts.size() - 1] as Dictionary)["line_clipped"] = true
	var lazy := _pool_hit(line)
	var rep := _repeat_check(line)
	var att: Dictionary = round.attempts[round.attempts.size() - 1] if not round.attempts.is_empty() else {}
	# 事后补生成轮：不重采样（后台一次机会），违规 → 静默失败
	if bool(round.get("post_gen", false)):
		if not lazy.is_empty() or not rep.is_empty():
			var typ := "lazy_pool" if not lazy.is_empty() else "repeat"
			round["violation"] = typ
			round["violation_code"] = "R_LAZY_POOL" if typ == "lazy_pool" else "R_REPEAT"
			att["verdict"] = "postgen_reject:" + typ
			return {"verdict": "postgen_reject", "code": String(round.violation_code), "reason": typ}
		att["verdict"] = "accept"
		return {"verdict": "accept"}
	# ① 抄池 lazy_pool
	if not lazy.is_empty():
		att["hit"] = lazy.duplicate(true)
		if int(round.get("lazy_resamples", 0)) < int(_cfg("lazy_pool.resample_max", 1)):
			round["lazy_resamples"] = int(round.get("lazy_resamples", 0)) + 1
			att["verdict"] = "resample:lazy_pool"
			return _begin_resample(round, "lazy_pool", line)
		round["violation"] = "lazy_pool"
		round["violation_code"] = "R_LAZY_POOL"
		att["verdict"] = "violation:lazy_pool"
		_record_violation(round, "lazy_pool", "R_LAZY_POOL", line, lazy)
		return {"verdict": "violation", "code": "R_LAZY_POOL", "reason": "lazy_pool"}
	# ② 复读 repeat（20 条历史同款 3 连 / 同句 600 s 冷却）
	if not rep.is_empty():
		att["hit"] = rep.duplicate(true)
		if int(round.get("repeat_resamples", 0)) < int(_cfg("repeat.resample_max", 2)):
			round["repeat_resamples"] = int(round.get("repeat_resamples", 0)) + 1
			att["verdict"] = "resample:repeat"
			return _begin_resample(round, "repeat:" + String(rep.get("reason", "")), line)
		round["violation"] = "repeat"
		round["violation_code"] = "R_REPEAT"
		att["verdict"] = "violation:repeat"
		_record_violation(round, "repeat", "R_REPEAT", line, rep)
		return {"verdict": "violation", "code": "R_REPEAT", "reason": "repeat"}
	att["verdict"] = "accept"
	return {"verdict": "accept"}

func _fill_attempt(round: Dictionary, raw_text: String, line: String, m: Dictionary, now: int) -> void:
	round["raw_reply"] = raw_text.substr(0, 240)
	if round.attempts.is_empty():
		return
	var att: Dictionary = round.attempts[round.attempts.size() - 1]
	att["raw_reply"] = raw_text.substr(0, 240)
	att["line"] = line
	att["lat_ms"] = maxi(0, now - int(att.get("submitted_ms", now)))
	att["tok_in"] = int(m.get("tok_in", 0))
	att["tok_out"] = int(m.get("tok_out", 0))
	if typeof(m.get("timings", null)) == TYPE_DICTIONARY:
		var tm: Dictionary = m["timings"]
		att["prompt_ms"] = tm.get("prompt_ms", null)
		att["predicted_ms"] = tm.get("predicted_ms", null)
		att["cached_tokens"] = tm.get("cached_tokens", null)
		att["cache_n"] = tm.get("cache_n", null)

func _begin_resample(round: Dictionary, why: String, line: String) -> Dictionary:
	var k := int(round.get("lazy_resamples", 0)) + int(round.get("repeat_resamples", 0))
	var t := temp_resample(k)
	var sd := next_seed()
	round["seed"] = sd
	round["temperature"] = t
	round.resamples.append({"k": k, "reason": why, "line": line, "seed": sd, "temperature": t, "t_ms": now_ms()})
	(round["resample_reasons"] as Array).append(why)
	var att := {"attempt": round.attempts.size(), "seed": sd, "temperature": t, "submitted_ms": now_ms(), "req_id": -1, "lat_ms": -1, "tok_in": 0, "tok_out": 0, "raw_reply": "", "line": "", "verdict": "pending", "prompt_ms": null, "predicted_ms": null, "cached_tokens": null, "cache_n": null, "line_clipped": false}
	round.attempts.append(att)
	round["deadline_at_ms"] = now_ms() + int(round.deadline_ms)
	return {"verdict": "resample", "reason": why, "seed": sd, "temperature": t}

func _record_violation(round: Dictionary, typ: String, code: String, line: String, hit: Dictionary) -> void:
	var now := now_ms()
	# 扣额度：本次不得把抄池/复读当真话 + 扣 1 条日预算 +（L2）当日该类型主动数 = 上限
	_spend_budget(1)
	if String(round.layer) == "L2":
		_quota_block_kinds[String(round.kind)] = now
	var v := {"round": round.round, "round_id": round.round_id, "layer": round.layer, "kind": round.kind, "type": typ, "code": code,
		"line": line, "hit": hit.duplicate(true), "attempts": round.attempts.size(), "resamples": round.resamples.duplicate(true),
		"t_ms": now, "quota_deducted": true}
	violations.append(v)
	violation_recorded.emit(v)

func _clip_line(line: String) -> Dictionary:
	var maxc := int(_cfg("output.max_chars", 20))
	if line.length() <= maxc:
		return {"line": line, "clipped": false}
	for i in range(mini(maxc, line.length()) - 1, -1, -1):
		if SENTENCE_ENDS.find(line[i]) >= 0:
			return {"line": line.substr(0, i + 1), "clipped": true}
	return {"line": line.substr(0, maxc), "clipped": true}

# ---- 文本工具：归一化 / 编辑距离 / 相似

func _norm(s: String) -> String:
	var out := ""
	for i in s.length():
		var ch := s[i]
		if SENTENCE_NORM_CHARS.find(ch) >= 0:
			continue
		out += ch
	return out

func _edit_distance(a: String, b: String) -> int:
	var la := a.length()
	var lb := b.length()
	if la == 0:
		return lb
	if lb == 0:
		return la
	var prev: Array = []
	for j in lb + 1:
		prev.append(j)
	for i in range(1, la + 1):
		var cur: Array = [i]
		for j in range(1, lb + 1):
			var cost := 0 if a[i - 1] == b[j - 1] else 1
			cur.append(mini(mini(int(prev[j]) + 1, int(cur[j - 1]) + 1), int(prev[j - 1]) + cost))
		prev = cur
	return int(prev[lb])

func _ngram_overlap(a: String, b: String, n: int) -> float:
	var sa: Dictionary = {}
	for i in range(0, a.length() - n + 1):
		sa[a.substr(i, n)] = true
	var sb: Dictionary = {}
	for i in range(0, b.length() - n + 1):
		sb[b.substr(i, n)] = true
	if sa.is_empty() or sb.is_empty():
		return 0.0
	var inter := 0
	for k in sa.keys():
		if sb.has(k):
			inter += 1
	return float(inter) / float(mini(sa.size(), sb.size()))

func _similar(a: String, b: String) -> bool:
	if a == b:
		return true
	var emax := int(_cfg("repeat.edit_distance_max", 2))
	var emin := int(_cfg("repeat.edit_min_len", 8))
	if a.length() >= emin and b.length() >= emin and absi(a.length() - b.length()) <= emax:
		if _edit_distance(a, b) <= emax:
			return true
	var nn := int(_cfg("repeat.ngram_n", 2))
	if a.length() >= nn and b.length() >= nn:
		if _ngram_overlap(a, b, nn) >= float(_cfg("repeat.ngram_overlap_ratio", 0.8)):
			return true
	return false

## 抄池检测：台词与池中任一句相同，或（长度 ≥ edit_min_len）编辑距离 ≤ edit_distance_max
func _pool_hit(line: String) -> Dictionary:
	if pool == null or not is_instance_valid(pool):
		return {}
	var n := _norm(line)
	if n == "":
		return {}
	var emax := int(_cfg("lazy_pool.edit_distance_max", 2))
	var emin := int(_cfg("lazy_pool.edit_min_len", 8))
	for sc in pool.scenes.keys():
		var arr: Variant = pool.scenes[sc]
		if typeof(arr) != TYPE_ARRAY:
			continue
		for s in (arr as Array):
			var ns := _norm(String(s))
			if ns == n:
				return {"kind": "equal", "sentence": String(s), "scene": String(sc), "edit": 0}
			if n.length() >= emin and ns.length() >= emin:
				var d := _edit_distance(n, ns)
				if d <= emax:
					return {"kind": "edit", "sentence": String(s), "scene": String(sc), "edit": d}
	return {}

## 复读检测：① 同句 600 s 冷却（会话内）② 最近 20 条同款连击（含本条将成 3 连）
func _repeat_check(line: String) -> Dictionary:
	var n := _norm(line)
	if n == "":
		return {}
	var now := now_ms()
	var cd := int(_cfg("repeat.same_sentence_cooldown_s", 600)) * 1000
	for i in range(sentence_log.size() - 1, -1, -1):
		var e: Dictionary = sentence_log[i]
		if now - int(e.get("t_ms", 0)) > cd:
			break
		if String(e.get("norm", "")) == n:
			return {"reason": "cooldown_600s", "since_ms": now - int(e.get("t_ms", 0)), "text": String(e.get("text", ""))}
	var streak := 0
	var win := int(_cfg("repeat.history_window", 20))
	for i in range(line_history.size() - 1, maxi(-1, line_history.size() - 1 - win), -1):
		var h: Dictionary = line_history[i]
		if _similar(String(h.get("norm", "")), n):
			streak += 1
		else:
			break
	if streak + 1 >= int(_cfg("repeat.violation_run", 3)):
		return {"reason": "run3", "streak": streak + 1}
	return {}

# ================================================================== 接受 / 兜底 / 分账 / 双槽

## 网关接受入队（post_gen 不发射 packet_accepted / 不进 pending 由网关处处理）后回调
func note_accepted(res: Dictionary, pkt: Dictionary, m: Dictionary, fixes: Dictionary = {}) -> void:
	var rid := String(m.get("round_id", ""))
	if rid == "" or not _active.has(rid):
		return
	var round: Dictionary = _active[rid]
	if bool(round.get("done", false)):
		return
	var now := now_ms()
	var line := String(pkt.get("line", ""))
	round["done"] = true
	round["source"] = "llm"
	round["final_line"] = line
	round["raw_reply"] = String(m.get("raw_reply", round.get("raw_reply", round.get("raw_reply", ""))))
	round["t_end_ms"] = now
	round["lat_ms"] = now - int(round.t_ms)
	round["accepted_ms"] = now
	round["fixes"] = fixes.duplicate(true)
	if not round.attempts.is_empty():
		var att: Dictionary = round.attempts[round.attempts.size() - 1]
		att["line"] = line
		att["verdict"] = "accept" if att.get("verdict", "") == "pending" else att.get("verdict", "accept")
	_register_line(line, round)
	if bool(round.post_gen):
		round["post_generated"] = true
		var pno := int(round.parent_round)
		if _by_no.has(pno):
			var ai := int((_by_no[pno] as Dictionary).get("fallback_idx", -1))
			if ai >= 0 and ai < fallback_accounting.size():
				fallback_accounting[ai]["post_generated"] = true
				fallback_accounting[ai]["post_ms"] = round.lat_ms
				fallback_accounting[ai]["post_line"] = line
				fallback_accounting[ai]["post_round"] = round.round
		post_queue.append({"line": line, "kind": String(round.kind), "round": round.round, "layer": String(round.layer), "queued_ms": now, "shown": false})
		if dialogue_ctx != null:
			dialogue_ctx.push_round("", line, now)
	else:
		normal_return_rounds += 1
		accepted_rounds += 1
		_spend_budget(1)
		if String(round.layer) == "L2":
			proactive_success += 1
		if dialogue_ctx != null:
			dialogue_ctx.push_round(String(round.user_text) if String(round.layer) == "L3" else "", line, now)
		_apply_truth(line, String(round.kind), round)
	_active.erase(rid)
	_write_metrics(round)
	round_finished.emit(round)

## 双槽：真话槽（L1–L3 模型台词）——若反射气泡仍在显示窗口 → 顶替并记 reflex_to_truth_ms；否则直接显示
func _apply_truth(line: String, kind: String, round: Dictionary) -> void:
	var now := now_ms()
	var replaced := false
	var rtt := -1
	var rsrc := ""
	var rtext := ""
	if partner != null and is_instance_valid(partner) and partner.bubble_is_override() and not reflex_slot.is_empty():
		replaced = true
		rtt = maxi(0, now - int(reflex_slot.get("t_ms", now)))
		rsrc = String(reflex_slot.get("source", ""))
		rtext = String(reflex_slot.get("text", ""))
		reflex_slot["replaced_by_round"] = round.round
	var md := int(_cfg("truth_slot.min_display_ms", 2000))
	if partner != null and is_instance_valid(partner):
		partner.set_bubble(line, md, "truth:" + kind)
	truth_slot = {"text": line, "kind": kind, "round": round.round, "layer": round.layer, "shown_ms": now, "until_ms": now + md,
		"replaced_reflex": replaced, "reflex_to_truth_ms": rtt, "reflex_source": rsrc, "reflex_text": rtext, "post_generated": false}
	round["truth_apply"] = {"replaced_reflex": replaced, "reflex_to_truth_ms": rtt, "reflex_source": rsrc, "reflex_text": rtext, "shown_ms": now, "line": line, "kind": kind}
	var rec := truth_slot.duplicate(true)
	rec["t_ms"] = now
	truth_log.append(rec)
	truth_applied.emit(rec)

func _register_line(line: String, round: Dictionary, source: String = "llm") -> void:
	var now := now_ms()
	var n := _norm(line)
	var rec := {"text": line, "norm": n, "t_ms": now, "layer": round.layer, "kind": round.kind, "source": source, "round": round.round}
	line_history.append(rec)
	while line_history.size() > int(_cfg("repeat.history_window", 20)):
		line_history.pop_front()
	sentence_log.append(rec.duplicate(true))

## 网关兜底信号（超时 / JSON 崩 / HTTP 错 / 违规拒收 / 层时限到点）：兜底分账 + 事后补生成；兜底本身由 FallbackPool 已做
func _on_fallback_requested(reason_code: String, raw_text: String, meta: Dictionary) -> void:
	if not enabled:
		return
	var rid := String(meta.get("round_id", ""))
	if rid == "" or not _active.has(rid):
		return
	var round: Dictionary = _active[rid]
	if bool(round.get("done", false)):
		return
	var now := now_ms()
	round["done"] = true
	round["source"] = "pool"
	round["t_end_ms"] = now
	round["lat_ms"] = now - int(round.t_ms)
	if not round.attempts.is_empty():
		var att: Dictionary = round.attempts[round.attempts.size() - 1]
		if String(att.get("verdict", "")) == "pending":
			att["verdict"] = "fallback:" + reason_code
	# 事后补生成轮失败 → 更新父账，不再递归补生成
	if bool(round.get("post_gen", false)):
		var pno := int(round.parent_round)
		if _by_no.has(pno):
			var ai := int((_by_no[pno] as Dictionary).get("fallback_idx", -1))
			if ai >= 0 and ai < fallback_accounting.size():
				fallback_accounting[ai]["post_generated"] = false
				fallback_accounting[ai]["post_ms"] = round.lat_ms
				fallback_accounting[ai]["post_attempt_ms"] = round.lat_ms
				fallback_accounting[ai]["post_reason"] = reason_code
		_active.erase(rid)
		_write_metrics(round)
		round_finished.emit(round)
		return
	var is_violation := reason_code == "R_LAZY_POOL" or reason_code == "R_REPEAT"
	var acc := {"round": round.round, "round_id": rid, "layer": round.layer, "kind": round.kind, "reason": reason_code,
		"ms": round.lat_ms, "t_ms": now, "timeout_source": String(meta.get("timeout_kind", "")),
		"post_generated": false, "post_ms": 0, "post_round": -1, "post_line": "", "post_attempt_ms": 0, "post_reason": "",
		"fallback_sentence": "", "fallback_scene": ""}
	if pool != null and is_instance_valid(pool) and not pool.fallback_records.is_empty():
		var fr: Dictionary = pool.fallback_records[pool.fallback_records.size() - 1]
		acc["fallback_sentence"] = String(fr.get("sentence", ""))
		acc["fallback_scene"] = String(fr.get("scene", ""))
		acc["t_ms"] = now
	fallback_accounting.append(acc)
	round["fallback_idx"] = fallback_accounting.size() - 1
	pool_substituted += 1
	if is_violation:
		violation_rounds += 1
	_active.erase(rid)
	_write_metrics(round)
	fallback_recorded.emit(acc)
	round_finished.emit(round)
	if not is_violation and bool(_cfg("fallback.post_generate", true)):
		_schedule_post_gen(round)

func _on_rejected(code: String, _raw: String, meta: Dictionary) -> void:
	if not enabled:
		return
	if code != "R_STALE_AFTER_EVENT":
		return
	var rid := String(meta.get("round_id", ""))
	if rid == "" or not _active.has(rid):
		return
	_mark_stale(_active[rid])

## 兜底后事后补生成：换 seed、温度 +step、不抢气泡、不执行动作；成功 → truth_slot 后续队列 + 标 post_generated=true
func _schedule_post_gen(parent: Dictionary) -> void:
	if bool(parent.get("post_gen_started", false)):
		return
	parent["post_gen_started"] = true
	var pg := _new_round(String(parent.layer), String(parent.kind), "", String(parent.event_tag), true, int(parent.round))
	pg["post_gen_started"] = true

# ================================================================== 指标 / 快照

func _write_metrics(round: Dictionary) -> void:
	if bool(round.get("metrics_written", false)):
		return
	round["metrics_written"] = true
	var att: Dictionary = round.attempts[round.attempts.size() - 1] if not round.attempts.is_empty() else {}
	var pm: Dictionary = round.get("prompt", {}) if typeof(round.get("prompt", null)) == TYPE_DICTIONARY else {}
	var row := {
		"round": round.round, "round_id": round.round_id, "layer": round.layer, "kind": round.kind,
		"post_gen": bool(round.post_gen), "parent_round": int(round.parent_round),
		"prompt_tok_est": int(pm.get("est_tokens", -1)), "prefix_sha256": String(pm.get("prefix_sha256", "")),
		"prefix_est": int(pm.get("prefix_est", -1)), "state_est": int(pm.get("state_est", -1)),
		"history_est": int(pm.get("history_est", -1)), "history_rounds": int(pm.get("history_rounds", 0)),
		"event_tag": String(pm.get("event_tag", round.event_tag)), "event_est": int(pm.get("event_est", -1)),
		"trim": pm.get("trim_log", []), "truncated": bool(pm.get("truncated", false)),
		"prompt_ms": att.get("prompt_ms", null), "predicted_ms": att.get("predicted_ms", null),
		"cached_tokens": att.get("cached_tokens", null), "cache_n": att.get("cache_n", null),
		"pool_share": pool_share(), "repeat_count": _max_same_run(),
		"violation": String(round.violation), "attempts": round.attempts.size(),
		"seed": int(round.seed), "temperature": float(round.temperature),
		"lat_ms": int(round.lat_ms), "source": String(round.source),
		"final_line": String(round.final_line), "raw_reply": String(round.raw_reply),
		"post_generated": bool(round.post_generated), "t_ms": int(round.t_ms),
		"resample_reasons": _resample_reasons(round),
	}
	prompt_metrics.append(row)

func _resample_reasons(round: Dictionary) -> Array:
	if typeof(round.get("resample_reasons", null)) == TYPE_ARRAY and not (round["resample_reasons"] as Array).is_empty():
		return (round["resample_reasons"] as Array).duplicate()
	var out: Array = []
	for r in (round.get("resamples", []) as Array):
		out.append(String((r as Dictionary).get("reason", "")))
	return out

## 池占比（门槛 #1）：池句 / 违规兜底顶替轮 / 正常返回轮次（分母 = 模型正常返回的 L1–L3 轮：正常接受 + 违规拒收；post_gen/预算闸门不计）
func pool_share() -> float:
	var denom := normal_return_rounds + violation_rounds
	if denom <= 0:
		return 0.0
	return float(pool_substituted) / float(denom)

## 本次会话出现过的最长「同款连击」（门槛 #2：≤2；3 连 = 违规）
func _max_same_run() -> int:
	var best := 0
	var run := 0
	var prev := ""
	for i in sentence_log.size():
		var n := String((sentence_log[i] as Dictionary).get("norm", ""))
		if i > 0 and (n == prev or _similar(prev, n)):
			run += 1
		else:
			run = 1
		if run > best:
			best = run
		prev = n
	return best

func gate_metrics() -> Dictionary:
	var fb_total := fallback_accounting.size()
	var fb_complete := 0
	for a in fallback_accounting:
		var d: Dictionary = a
		if d.has("reason") and d.has("ms") and d.has("post_generated") and (String(d["reason"]) != "" or int(d["ms"]) >= 0):
			fb_complete += 1
	return {
		"normal_return_rounds": normal_return_rounds,
		"violation_rounds": violation_rounds,
		"pool_substituted": pool_substituted,
		"pool_share": pool_share(),
		"violations": violations.size(),
		"max_same_run": _max_same_run(),
		"proactive_success": proactive_success,
		"proactive_dispatched": proactive_dispatched,
		"fallback_total": fb_total,
		"fallback_complete": fb_complete,
		"fallback_complete_rate": (float(fb_complete) / float(fb_total)) if fb_total > 0 else 1.0,
		"budget_spent": _budget_spent, "budget_limit": _budget_limit(),
		"accepted_rounds": accepted_rounds, "dispatched": dispatched, "late_dropped": late_dropped,
	}

func snapshot() -> Dictionary:
	return {
		"enabled": enabled, "auto_proactive": auto_proactive, "parse_errors": parse_errors.duplicate(),
		"counters": gate_metrics(),
		"rounds": rounds.duplicate(true),
		"line_history": line_history.duplicate(true),
		"sentence_log": sentence_log.duplicate(true),
		"truth_log": truth_log.duplicate(true),
		"truth_slot": truth_slot.duplicate(true),
		"reflex_slot": reflex_slot.duplicate(true),
		"post_queue": post_queue.duplicate(true),
		"violations": violations.duplicate(true),
		"fallback_accounting": fallback_accounting.duplicate(true),
		"prompt_metrics": prompt_metrics.duplicate(true),
		"gated_log": gated_log.duplicate(true),
		"proactive_log": proactive_log.duplicate(true),
		"budget_log": budget_log.duplicate(true),
	}