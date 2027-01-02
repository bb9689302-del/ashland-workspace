class_name ModelGateway
extends Node
## D5+D6 网关装配（WP4）：提交文本 → InferenceClient（独立线程 HTTP）→ 模型原文 → SchemaGate 四步校验
## → 通过则进「待执行」队列 pending（WP5 宏执行器消费）；失败整包丢弃 + framework_log(result=reject/timeout, target=原因码) + 兜底 hook（本体 WP6）。
## framework_log 行口径（11 字段顺序不变）：
##   evt=model_call  actor=partner  target=<intent 或 原因码>  src=model  tok_in/tok_out/lat_ms 实测  result=ok|reject|timeout
##   evt=fallback    actor=partner  target=<原因码>           src=rule   0/0/0                    result=reject   （WP6 兜底池落地后改为池命中结果）
## 队列语义（队首覆写 D7）、执行与熔断由 WP5 的 MacroRunner 消费本层 pending 实现（接包后调用 note_executed() 递增 execute_count）；
## WP4 的 D5/D6 测试以 MacroRunner.set_enabled(false) 隔离执行器，execute_count 仍为 0。

signal packet_accepted(packet: Dictionary, meta: Dictionary)
signal packet_rejected(reason_code: String, raw: String, meta: Dictionary)
signal fallback_requested(reason_code: String, raw: String, meta: Dictionary)
signal request_submitted(req_id: int, user_text: String, meta: Dictionary)   # WP6：玩家发指令/对话已提交（L0 立回用，不等模型）

const NEAR_THREAT_TOUCHING_M := 1.5
const NEAR_THREAT_NEAR_M := 4.0
const MSG_WRAPPER_RESERVE_TOKENS := 24
## WP8 · 修订 B：提示词组装器 —— 固定静态前缀（人设锚正文 + 小抄正文 + 输出协议固定文本，放最前、跨轮跨事件字节恒等）
##             + 动态尾巴（1 个事件短标签 + 状态包 ≤140 token 固定键 + 最近 2–4 轮 ≤100 token + 玩家话）
## 硬顶 668 = runtime_manifest.json::token_budget.input_hard_cap（不涨）；超了自动裁尾巴（先丢最旧轮，再截玩家话尾），不裁前缀。
## 池句（pool_sentences.json）不进 prompt 选项/不做 few-shot；防偷懒（抄池/复读/冷却）全在输出后检的代码里，不在提示词。
const CFG_ALIVENESS := "s1_aliveness.json"
const CFG_PROVIDERS := "model_providers.json"
const DEFAULT_USER_OVERRIDE := "user://model_provider.json"
const PROVIDER_LOCAL := "local"
const PROVIDER_ARK := "ark"
const DEFAULT_HTTP_PORT := 80
const DEFAULT_HTTPS_PORT := 443
const ANCHOR_FILE := "persona_anchor.txt"
const CHEAT_FILE := "cheat_sheet.txt"
const TAIL_EVENT_PREFIX := "事件："
const TAIL_STATE_PREFIX := "\n状态包："
const TAIL_HIST_PREFIX := "\n最近对话："
const TAIL_ASK_PREFIX := "\n玩家说："
const TAIL_HIST_NONE := "无"

var proc_manager: ProcManager = null
var log_writer: FrameworkLogWriter = null
var api: EntityAPI = null
var partner: Entity = null
var world: Node = null
var project_dir: String = ""
var gate: SchemaGate = null
var inference: InferenceClient = null
var request_timeout_ms: int = InferenceClient.DEFAULT_TIMEOUT_MS

## Ark-A1：provider 配置（config/model_providers.json + user://model_provider.json 覆盖，优先级 user:// > config）
var providers_cfg: Dictionary = {}
var provider_override: Dictionary = {}
var provider_id: String = PROVIDER_LOCAL
var user_override_path: String = DEFAULT_USER_OVERRIDE
## --script 模式下默认忽略 user:// 覆盖（保回归确定性）；测试/显式场景置 false 或加 --use-user-provider
var ignore_user_override_in_script: bool = true
var ledger: TokenLedger = null
var ledger_path_override: String = ""
var auto_start_proc: bool = false     # main 在非 --script（或 --with-llm）时置 true：切回 local 时按需 start_async()
var provider_switches: int = 0
var provider_load_errors: Array = []

signal provider_changed(provider_id: String, model: String)
signal connection_test_result(result: Dictionary)

## 「待执行」队列接口（WP5 宏执行器消费）：{packet, meta, accepted_ms, seq, fixes}
var pending: Array = []
var accepted_count: int = 0
var rejected_count: int = 0
var timeout_count: int = 0
var execute_count: int = 0        # WP4 无执行器 → 恒 0；WP5 宏执行器接包执行时经 note_executed() 递增
var executed_entries: Array = []  # WP5：被宏执行器接走的包（seq / intent / at_ms）
var fallback_hook_count: int = 0
var model_call_rows: int = 0
var fallback_rows: int = 0
var reason_counts: Dictionary = {}
var fallback_events: Array = []
var last_result: Dictionary = {}
## WP6：D9 兜底池（gateway 只负责把失败交给 pool；pool 写 evt=fallback src=pool 行 + 气泡 + 兜底宏 + 沉默动作）
var fallback_pool: Node = null
## WP8：活性通道（Aliveness，main 接线；未接/未 enabled 时网关行为与 WP7 相同）+ 对话浅层上下文（DialogueContext）
var aliveness: Node = null
var dialogue_ctx: DialogueContext = null
var prefix: String = ""
var prefix_sha256: String = ""
var prefix_est: int = 0
var prefix_parts: Dictionary = {}       # {"anchor":..,"cheat":..,"protocol":..}（token 估算/字数）
var prompt_parse_errors: Array = []
var default_event_label: String = "日常"
var output_max_chars: int = 20
## WP8：手动模式（离线测试/截屏）——submit_text 只组请求记入 submitted_log，不走 InferenceClient 线程；由测试扮演模型 deliver_*
var manual_submit: bool = false
var submitted_log: Array = []
var _manual_seq: int = 0
var late_dropped_count: int = 0
var in_flight: int = 0           # WP8 单飞：已提交给 InferenceClient 工作线程、尚未收到回包（含已 abandoned 的迟到请求）
## S1P · T-070 #8：退出收尾记账——shutdown() 时 drain 出来的结果条数 / 其中被停机 abort 的 cancelled 条数（证据用）
var shutdown_drained_count: int = 0
var shutdown_cancelled_count: int = 0
## WP6：D10 肌肉层抢占 epoch —— 危机事件触发 note_preempt() 后 epoch+1；事件前提交、事件后才回来的旧回包（epoch < 当前）一律作废不复燃
var epoch: int = 0
var stale_dropped_count: int = 0
var preempt_count: int = 0
var preempt_events: Array = []
## 主线程回调占用（证据：主线程零等待 —— 网关在主线程上单次最长 / 累计耗时，单位 usec）
var main_thread_callback_usec_max: int = 0
var main_thread_callback_usec_total: int = 0
## 主线程单帧 busy 的一部分：网关自身 _process 单次最长耗时（与 InferenceClient.drain_usec_max 同帧取 max，WP4 返工）
var process_usec_max: int = 0

func _process(_delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	var used := Time.get_ticks_usec() - t0
	if used > process_usec_max:
		process_usec_max = used

func configure(p_proc: ProcManager, p_log: FrameworkLogWriter, p_api: EntityAPI, p_partner: Entity, p_world: Node = null, p_project_dir: String = "") -> bool:
	proc_manager = p_proc
	log_writer = p_log
	api = p_api
	partner = p_partner
	world = p_world
	project_dir = p_project_dir if p_project_dir != "" else ProcManager.default_project_dir()
	var cfg_dir := project_dir.path_join("config")
	TokenBudget.configure(cfg_dir)
	gate = SchemaGate.new()
	var ok := gate.configure(cfg_dir)
	_load_prefix_assets(cfg_dir)
	inference = get_node_or_null("InferenceClient") as InferenceClient
	if inference == null:
		inference = InferenceClient.new()
		inference.name = "InferenceClient"
		add_child(inference)
	if not inference.response_received.is_connected(_on_response):
		inference.response_received.connect(_on_response)
	inference.proc_manager = proc_manager
	inference.request_timeout_ms = request_timeout_ms
	# Ark-A1：provider 表 + user:// 覆盖 + Token 流水账（单点记账在 _on_response）
	_setup_ledger()
	reload_providers()
	return ok

func _setup_ledger() -> void:
	ledger_path_override = ""
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--token-ledger=") and s.length() > "--token-ledger=".length():
			ledger_path_override = s.split("=", true, 1)[1]
	if ledger == null:
		ledger = TokenLedger.new()
	ledger.configure(ledger_path_override if ledger_path_override != "" else TokenLedger.DEFAULT_PATH)

# ------------------------------------------------------------------ Ark-A1：provider 表 / 覆盖 / 热切换

func _load_providers_cfg(cfg_dir: String) -> void:
	var p := cfg_dir.path_join(CFG_PROVIDERS)
	if not FileAccess.file_exists(p):
		provider_load_errors.append("缺 " + CFG_PROVIDERS)
		return
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(v) != TYPE_DICTIONARY:
		provider_load_errors.append(CFG_PROVIDERS + " 解析失败")
		return
	providers_cfg = v

func _load_user_override() -> void:
	provider_override = {}
	if ignore_user_override_in_script and OS.get_cmdline_args().has("--script") and not OS.get_cmdline_user_args().has("--use-user-provider"):
		return
	if user_override_path == "" or not FileAccess.file_exists(user_override_path):
		return
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(user_override_path))
	if typeof(v) == TYPE_DICTIONARY:
		provider_override = v

## 重读 config + user:// 覆盖并热生效（不重启）
func reload_providers() -> void:
	provider_load_errors.clear()
	providers_cfg = {}
	_load_providers_cfg(project_dir.path_join("config"))
	_load_user_override()
	_apply_provider(false)

func _providers_dict() -> Dictionary:
	if typeof(providers_cfg.get("providers", null)) == TYPE_DICTIONARY:
		return providers_cfg["providers"]
	return {}

func _resolve_provider_id() -> String:
	var ids := _providers_dict()
	var want := str(provider_override.get("provider", ""))
	if want == "" or not ids.has(want):
		want = String(providers_cfg.get("default_provider", ""))
	if want == "" or not ids.has(want):
		want = PROVIDER_LOCAL
	return want

func current_provider() -> String:
	return provider_id

func current_model() -> String:
	return str(effective_conf().get("model", ""))

func providers_list() -> Array:
	var out: Array = []
	var ids := _providers_dict()
	for k in ids.keys():
		var d: Dictionary = ids[k] if typeof(ids[k]) == TYPE_DICTIONARY else {}
		out.append({"id": str(k), "label": str(d.get("label", k))})
	return out

## 某 provider 的生效配置：config 表 + user:// 覆盖（api_key 可被空串清掉；其余键覆盖非空才生效）
func effective_conf(id: String = "") -> Dictionary:
	var pid := id if id != "" else provider_id
	var ids := _providers_dict()
	var base: Dictionary = (ids[pid] as Dictionary).duplicate(true) if ids.has(pid) and typeof(ids[pid]) == TYPE_DICTIONARY else {}
	var ov: Dictionary = {}
	if typeof(provider_override.get("providers", null)) == TYPE_DICTIONARY and typeof((provider_override["providers"] as Dictionary).get(pid, null)) == TYPE_DICTIONARY:
		ov = (provider_override["providers"] as Dictionary)[pid]
	for k in ["base_url", "model", "timeout_ms", "path"]:
		if ov.has(k) and str(ov[k]) != "":
			base[k] = ov[k]
	base["api_key"] = str(ov.get("api_key", base.get("api_key", "")))
	base["id"] = pid
	base["provider"] = pid
	return base

## 某 provider 的模型清单（统一成 [{id,label,note}]；表里可写字符串或字典）
func provider_models(pid: String = "") -> Array:
	var conf := effective_conf(pid)
	var out: Array = []
	var arr: Variant = conf.get("models", [])
	if typeof(arr) != TYPE_ARRAY:
		return out
	for m in (arr as Array):
		if typeof(m) == TYPE_DICTIONARY:
			var md: Dictionary = m
			out.append({"id": str(md.get("id", "")), "label": str(md.get("label", md.get("id", ""))), "note": str(md.get("note", ""))})
		else:
			out.append({"id": str(m), "label": str(m), "note": ""})
	return out

func _apply_provider(allow_start: bool) -> void:
	var want := _resolve_provider_id()
	provider_id = want
	var conf := effective_conf()
	var t := int(conf.get("timeout_ms", request_timeout_ms))
	if t > 0:
		request_timeout_ms = t
	if inference != null and is_instance_valid(inference):
		inference.request_timeout_ms = request_timeout_ms
	# 切回 local 时按需拉起本地 llama-server（ark 档不启，省 CPU）
	if allow_start and auto_start_proc and provider_id == PROVIDER_LOCAL and proc_manager != null and is_instance_valid(proc_manager):
		if proc_manager.state == ProcManager.STATE_IDLE or proc_manager.state == ProcManager.STATE_STOPPED:
			proc_manager.start_async()

## main.gd 用：按当前 provider 决定是否拉起本地 llama-server（local 且非 --script 或带 --with-llm）
func should_start_proc(script_mode: bool, force_llm: bool) -> bool:
	return ((not script_mode) or force_llm) and provider_id == PROVIDER_LOCAL

## 热切换 provider（opts：api_key / model / base_url / timeout_ms 可选）；persist=true 写 user:// 覆盖
func set_provider(p_id: String, opts: Dictionary = {}, persist: bool = true) -> bool:
	if not _providers_dict().has(p_id):
		return false
	var changed := p_id != provider_id
	provider_override["provider"] = p_id
	if not opts.is_empty():
		if typeof(provider_override.get("providers", null)) != TYPE_DICTIONARY:
			provider_override["providers"] = {}
		var pv: Dictionary = provider_override["providers"]
		if typeof(pv.get(p_id, null)) != TYPE_DICTIONARY:
			pv[p_id] = {}
		for k in ["api_key", "model", "base_url", "timeout_ms"]:
			if opts.has(k):
				(pv[p_id] as Dictionary)[k] = opts[k]
	if persist:
		save_user_override()
	_apply_provider(true)
	if changed:
		provider_switches += 1
	provider_changed.emit(provider_id, current_model())
	return true

func save_user_override() -> bool:
	var fh := FileAccess.open(user_override_path, FileAccess.WRITE)
	if fh == null:
		return false
	fh.store_string(JSON.stringify(provider_override, "  "))
	fh.close()
	return true

func reset_provider_defaults() -> void:
	provider_override = {}
	save_user_override()
	_apply_provider(true)
	provider_changed.emit(provider_id, current_model())

## 未就绪缘由（空串 = 就绪）；供 llm_ready() 与 UI 提示
func llm_not_ready_reason(pid: String = "") -> String:
	var id := pid if pid != "" else provider_id
	if id == PROVIDER_LOCAL:
		if manual_submit:
			return ""
		if proc_manager == null or not is_instance_valid(proc_manager):
			return ""
		if proc_manager.state == ProcManager.STATE_RUNNING and proc_manager.port > 0:
			return ""
		return "本地模型未就绪（state=%s）" % proc_manager.state
	var conf := effective_conf(id)
	if str(conf.get("api_key", "")) == "":
		return "缺少 API Key"
	if str(conf.get("model", "")) == "":
		return "未选择模型"
	if str(conf.get("base_url", "")) == "":
		return "缺少 Base URL"
	return ""

static func parse_base_url(u: String) -> Dictionary:
	var s := u.strip_edges()
	var scheme := "http"
	var rest := s
	var idx := s.find("://")
	if idx >= 0:
		scheme = s.substr(0, idx).to_lower()
		rest = s.substr(idx + 3)
	var slash := rest.find("/")
	var hostport := rest if slash < 0 else rest.substr(0, slash)
	var base_path := "" if slash < 0 else rest.substr(slash)
	var host := hostport
	var port := DEFAULT_HTTPS_PORT if scheme == "https" else DEFAULT_HTTP_PORT
	var ci := hostport.rfind(":")
	if ci >= 0:
		host = hostport.substr(0, ci)
		port = int(hostport.substr(ci + 1))
	while base_path.ends_with("/"):
		base_path = base_path.substr(0, base_path.length() - 1)
	return {"scheme": scheme, "host": host, "port": port, "base_path": base_path}

func _build_endpoint(conf: Dictionary, pid: String) -> Dictionary:
	var u := parse_base_url(str(conf.get("base_url", "http://127.0.0.1")))
	var pth := str(conf.get("path", "/v1/chat/completions"))
	var ep := {
		"provider": pid,
		"scheme": String(u["scheme"]),
		"host": String(u["host"]),
		"port": int(u["port"]),
		"path": String(u["base_path"]) + pth,
		"body_extras": (conf.get("body_extras", []) as Array).duplicate() if typeof(conf.get("body_extras", null)) == TYPE_ARRAY else [],
		"send_response_format": bool(conf.get("supports_response_format", true)),
		"model": str(conf.get("model", "")),
		"use_proc_manager": false,
	}
	if str(conf.get("port_from", "")) == "proc_manager":
		ep["use_proc_manager"] = true
		ep["host"] = "127.0.0.1"
		ep["port"] = -1
	else:
		ep["bearer_token"] = str(conf.get("api_key", ""))
	return ep

## 测试连接：发一条最小请求（max_tokens/prompt 读 model_providers.json::connection_test），走 InferenceClient；
## 结果不经 SchemaGate/搭子输出，回 connection_test_result 信号（同时记入 TokenLedger）。manual_submit 下返回 -1。
func request_connection_test(pid: String = "") -> int:
	if manual_submit or inference == null or not is_instance_valid(inference):
		return -1
	var id := pid if pid != "" else provider_id
	var conf := effective_conf(id)
	var ct: Dictionary = providers_cfg.get("connection_test", {}) if typeof(providers_cfg.get("connection_test", null)) == TYPE_DICTIONARY else {}
	var ep := _build_endpoint(conf, id)
	var opts := {
		"max_tokens": int(ct.get("max_tokens", 8)),
		"temperature": 0.0,
		"endpoint": ep,
		"model": str(conf.get("model", "")),
	}
	var msgs: Array = [{"role": "user", "content": str(ct.get("prompt", "ping"))}]
	var m := {"kind": "connection_test", "provider": id, "model": str(conf.get("model", ""))}
	var rid := inference.submit(msgs, opts, m)
	in_flight += 1
	return rid

func _connection_test_summary(res: Dictionary) -> Dictionary:
	return {
		"ok": bool(res.get("ok", false)),
		"provider": str(res.get("provider", "")),
		"model": str(res.get("model", "")),
		"lat_ms": int(res.get("lat_ms", 0)),
		"status": int(res.get("status", -1)),
		"tok_in": int(res.get("tok_in", 0)),
		"tok_out": int(res.get("tok_out", 0)),
		"usage_missing": bool(res.get("usage_missing", false)),
		"error": str(res.get("error", "")),
		"raw_len": str(res.get("raw", "")).length(),
	}

## 单点记账（主线程）：成功/超时/错误都记一行；失败 tok=0；绝不写 key/正文
func _record_ledger(res: Dictionary) -> void:
	if ledger == null:
		return
	var ok := bool(res.get("ok", false))
	var err := str(res.get("error", "")) if not ok else ""
	var result := TokenLedger.RESULT_OK if ok else (TokenLedger.RESULT_TIMEOUT if err == "timeout" else TokenLedger.RESULT_ERROR)
	var tok_in := int(res.get("tok_in", 0)) if ok else 0
	var tok_out := int(res.get("tok_out", 0)) if ok else 0
	var total := int(res.get("total_tok", tok_in + tok_out)) if ok else 0
	ledger.append({
		"provider": str(res.get("provider", provider_id)),
		"model": str(res.get("model", "")),
		"prompt_tokens": tok_in,
		"completion_tokens": tok_out,
		"total_tokens": total,
		"lat_ms": int(res.get("lat_ms", 0)),
		"result": result,
		"usage_missing": bool(res.get("usage_missing", false)) if ok else false,
		"error": err,
	})

## 退出前先停推理线程（main._exit_tree 调，先于 ProcManager.shutdown_async）
## S1P · T-070 #8：停机时有界时间返回——工作线程轮询查停机标志，在途 HTTP 立即 close 返回 cancelled（不等 timeout_ms）；
##   主线程还没排空的结果（含刚 cancelled 的）一次 drain 出来只记 ledger 一行（不走 SchemaGate/兜底/气泡）：
##   已完成的照实记 ok+token（不丢账），被停机 abort 的记 result=error / error=cancelled / tok=0（不写假 ok，行字段仍白名单）。
func shutdown() -> void:
	if inference != null and is_instance_valid(inference):
		inference.stop_thread()
		var left: Array = inference.drain_results()
		for res in left:
			if typeof(res) != TYPE_DICTIONARY:
				continue
			_record_ledger(res)
			shutdown_drained_count += 1
			if String((res as Dictionary).get("error", "")) == "cancelled":
				shutdown_cancelled_count += 1
		in_flight = 0

func clear_pending() -> void:
	pending.clear()

## WP5 宏执行器接包：标记「待执行 → 执行」并递增 execute_count（WP4 测试用 MacroRunner.set_enabled(false) 隔离，仍为 0）
func note_executed(entry: Dictionary) -> void:
	execute_count += 1
	executed_entries.append({
		"seq": int(entry.get("seq", 0)),
		"intent": String((entry.get("packet", {}) as Dictionary).get("intent", "")),
		"at_ms": Time.get_ticks_msec(),
	})

# ------------------------------------------------------------------ 输入侧：状态包 + 请求组装（硬顶 668 预留截断）

## 状态包（施工单 §2.4，14 键只读投影 ≤140 token）；数值取当前场景，S0 占位值（完整上下文组装/调优归 WP8/D13）
func build_state_packet() -> Dictionary:
	var player: Entity = null
	if partner != null and is_instance_valid(partner):
		var ft: Variant = partner.get("follow_target")
		if ft != null and is_instance_valid(ft):
			player = ft as Entity
	var st: Dictionary = {}
	if player != null:
		st = player.state
	elif partner != null and is_instance_valid(partner):
		st = partner.state
	var pos := Vector2(640.0, 400.0)
	if partner != null and is_instance_valid(partner):
		pos = partner.pos
	var zone := "z_%d_%d" % [int(floor(pos.x / 320.0)), int(floor(pos.y / 240.0))]
	var near_threat := "none"
	if api != null and is_instance_valid(api):
		var best := INF
		for e in api.all():
			if e == null or not is_instance_valid(e) or e.entity_kind != "threat":
				continue
			var d := e.pos.distance_to(pos) / EntityAPI.PX_PER_M
			if d < best:
				best = d
		if best <= NEAR_THREAT_TOUCHING_M:
			near_threat = "touching"
		elif best <= NEAR_THREAT_NEAR_M:
			near_threat = "near"
	var bag_used := 0
	if world != null and is_instance_valid(world):
		var bv: Variant = world.get("bag")
		if typeof(bv) == TYPE_DICTIONARY:
			for k in (bv as Dictionary).keys():
				bag_used += int((bv as Dictionary)[k])
	var pstate := "follow"
	if partner != null and is_instance_valid(partner) and partner.has_method("get_macro"):
		var m := String(partner.call("get_macro"))
		match m:
			"M_FOLLOW": pstate = "follow"
			"M_HOLD": pstate = "hold"
			_: pstate = "working"
		if float(partner.state.get("hp", 100.0)) <= 30.0:
			pstate = "hurt"
	return {
		"day": 1,
		"time_seg": "day",
		"weather": "clear",
		"hp": float(st.get("hp", 100.0)),
		"hunger": float(st.get("hunger", 100.0)),
		"stamina": float(st.get("stamina", 100.0)),
		"temp": float(st.get("temp", 36.5)),
		"pos_zone": zone,
		"bag_used": bag_used,
		"bag_cap": GameTables.get_shared().bag_slots(),   # S0 数据分离：读 s0_items.json::bag.bag_slots（12），原 DEFAULT_BAG_CAP 常量作废
		"equip": "none",
		"near_threat": near_threat,
		"partner_state": pstate,
		"last_action": "idle",
	}

## 读表取值（s1_aliveness.json 缺文件时用与表一致的兜底，不静默改数值）
func _cfg_aliveness(cfg_dir: String, key: String, fallback: Variant) -> Variant:
	var p := cfg_dir.path_join(CFG_ALIVENESS)
	if not FileAccess.file_exists(p):
		return fallback
	var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if typeof(v) != TYPE_DICTIONARY:
		return fallback
	var cur: Variant = v
	for k in key.split("."):
		if typeof(cur) != TYPE_DICTIONARY or not (cur as Dictionary).has(k):
			return fallback
		cur = (cur as Dictionary)[k]
	return cur

func _read_text_body(path: String) -> String:
	## 读正文：跳过 # 注释行与空行（注释行不许进 prompt）
	var out: Array = []
	if not FileAccess.file_exists(path):
		return ""
	for ln in FileAccess.get_file_as_string(path).split("\n"):
		var s := String(ln).strip_edges()
		if s == "" or s.begins_with("#"):
			continue
		out.append(s)
	return "\n".join(PackedStringArray(out))

static func _sha256_hex(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()

## WP8 · 修订 B：组固定静态前缀（人设锚正文 + 小抄正文 + 输出协议固定文本）——只建一次，跨轮跨事件字节恒等
func _load_prefix_assets(cfg_dir: String) -> void:
	prompt_parse_errors.clear()
	var anchor := _read_text_body(cfg_dir.path_join(ANCHOR_FILE))
	var cheat := _read_text_body(cfg_dir.path_join(CHEAT_FILE))
	if anchor == "":
		prompt_parse_errors.append("persona_anchor.txt 缺失或正文为空：%s" % cfg_dir.path_join(ANCHOR_FILE))
	if cheat == "":
		prompt_parse_errors.append("cheat_sheet.txt 缺失或正文为空：%s" % cfg_dir.path_join(CHEAT_FILE))
	output_max_chars = int(_cfg_aliveness(cfg_dir, "output.max_chars", 20))
	default_event_label = String(_cfg_aliveness(cfg_dir, "event_labels.default", "日常"))
	var intent_s := "|".join(PackedStringArray(gate.intents()))
	var verb_s := "|".join(PackedStringArray(gate.verbs()))
	var mood_s := "|".join(PackedStringArray(gate.moods()))
	var ttl_max := 3000
	if typeof(gate.cfg.get("ttl_ms", null)) == TYPE_DICTIONARY:
		ttl_max = int((gate.cfg["ttl_ms"] as Dictionary).get("max", 3000))
	# 输出协议：固定文本（只讲 JSON 形状/白名单/字数上限；**禁止写防偷懒规矩**——那在网关输出后检里）
	var proto := ("只输出一个JSON对象，不要解释、不要代码块。六个键固定：v=1、intent(%s)、actions(数组，每项{verb,target,arg}；verb取%s)、line(≤%d字)、mood(%s)、ttl_ms(≤%d)。纯说话用intent=chat、actions=[]。示例：{\"v\":1,\"intent\":\"chat\",\"actions\":[],\"line\":\"我在听。\",\"mood\":\"calm\",\"ttl_ms\":1500}" % [intent_s, verb_s, output_max_chars, mood_s, ttl_max])
	prefix = anchor + "\n" + cheat + "\n" + proto
	prefix_sha256 = _sha256_hex(prefix)
	prefix_est = TokenBudget.estimate(prefix)
	prefix_parts = {
		"anchor": {"chars": anchor.length(), "est": TokenBudget.estimate(anchor)},
		"cheat": {"chars": cheat.length(), "est": TokenBudget.estimate(cheat)},
		"protocol": {"chars": proto.length(), "est": TokenBudget.estimate(proto)},
		"prefix_chars": prefix.length(), "prefix_est": prefix_est, "prefix_sha256": prefix_sha256,
	}
	# 硬顶自检：静态前缀 + 最小尾巴（标签+状态包+空历史+空玩家话+封装预留）必须 ≤ 668，否则装配不通过（不涨预算、不裁前缀）
	var cap := TokenBudget.input_hard_cap()
	var min_tail := TokenBudget.estimate(TAIL_EVENT_PREFIX + default_event_label + TAIL_STATE_PREFIX) + TokenBudget.estimate(StatePacket.to_json(build_state_packet())) + TokenBudget.estimate(TAIL_HIST_PREFIX + TAIL_HIST_NONE + TAIL_ASK_PREFIX) + MSG_WRAPPER_RESERVE_TOKENS
	prefix_parts["min_total_est"] = prefix_est + min_tail
	if prefix_est + min_tail > cap:
		prompt_parse_errors.append("静态前缀 %d + 最小尾巴 %d = %d > 硬顶 %d（不许涨预算、不许裁前缀）" % [prefix_est, min_tail, prefix_est + min_tail, cap])

## 静态前缀（旧名保留：WP4 网关测试/文档沿用 build_system_prompt）—— 人设锚 + 小抄 + 输出协议，跨轮恒等
func build_system_prompt() -> String:
	if prefix == "":
		_load_prefix_assets(project_dir.path_join("config"))
	return prefix

## 组请求（WP8 · 修订 B 组装器）：
##   system = 静态前缀（人设锚正文 + 小抄正文 + 输出协议，跨轮恒等，永不裁）
##   user   = 事件：<1 个短标签>\n状态包：<14 键 JSON ≤140 token>\n最近对话：<最近 2–4 轮 ≤100 token 或 无>\n玩家说：<玩家话>
## 总估算 = prefix_est + estimate(user_block) + 24 ≤ input_hard_cap(668)，超了自动裁尾巴：先丢最旧轮，再截玩家话尾；不涨预算、不裁前缀。
func build_request(user_text: String, meta: Dictionary = {}) -> Dictionary:
	var sys := build_system_prompt()
	var state_pkt := build_state_packet()
	var state_json := StatePacket.to_json(state_pkt)
	var cap := TokenBudget.input_hard_cap()
	var sys_t := TokenBudget.estimate(sys)
	var state_t := TokenBudget.estimate(state_json)
	var tag := String(meta.get("event_tag", default_event_label))
	if tag == "":
		tag = default_event_label
	var head := TAIL_EVENT_PREFIX + tag + TAIL_STATE_PREFIX
	var fixed_t := TokenBudget.estimate(head) + TokenBudget.estimate(TAIL_HIST_PREFIX) + TokenBudget.estimate(TAIL_ASK_PREFIX)
	var reserve := MSG_WRAPPER_RESERVE_TOKENS
	var trim_log: Array = []
	var uest := TokenBudget.estimate(user_text)
	var n_rounds: int = dialogue_ctx.rounds.size() if dialogue_ctx != null else 0
	var hist_text := ""
	var hist_est := 0
	var hist_rounds := 0
	var dropped_oldest := 0
	# ① 先丢最旧轮（裁尾巴第一刀）直到 前缀+标签+状态包+历史+玩家话 放得下
	var idx := 0
	while dialogue_ctx != null and true:
		var hr: Dictionary = dialogue_ctx.render_dropped(idx)
		hist_text = String(hr.get("text", ""))
		hist_est = int(hr.get("est", 0))
		hist_rounds = int(hr.get("rounds_used", 0))
		dropped_oldest = idx + int(hr.get("dropped_for_budget", 0))
		var total_raw := sys_t + fixed_t + state_t + hist_est + uest + reserve
		if total_raw <= cap:
			break
		if idx < n_rounds:
			idx += 1
			trim_log.append({"kind": "drop_oldest_round", "at_idx": idx, "hist_est_before": hist_est})
		else:
			break
	if dialogue_ctx != null and dropped_oldest > 0 and hist_rounds < n_rounds:
		trim_log.append({"kind": "history_window_trimmed", "rounds_total": n_rounds, "rounds_kept": hist_rounds, "rounds_dropped": n_rounds - hist_rounds})
	# ② 再截玩家话尾巴（二分到 est ≤ 可用）
	var hist_for_block := hist_text if hist_text != "" else TAIL_HIST_NONE
	var prefix_block := head + state_json + TAIL_HIST_PREFIX + hist_for_block + TAIL_ASK_PREFIX
	var avail_text := cap - sys_t - TokenBudget.estimate(prefix_block) - reserve
	if avail_text < 0:
		avail_text = 0
	var used_text := user_text
	var dropped := 0
	if TokenBudget.estimate(used_text) > avail_text:
		var lo := 0
		var hi := user_text.length()
		while lo < hi:
			var mid := (lo + hi + 1) >> 1
			if TokenBudget.estimate(user_text.substr(0, mid)) <= avail_text:
				lo = mid
			else:
				hi = mid - 1
		used_text = user_text.substr(0, lo)
		dropped = user_text.length() - lo
		trim_log.append({"kind": "truncate_user_text", "dropped_chars": dropped, "avail_text": avail_text})
	var user_block := prefix_block + used_text
	var messages: Array = [
		{"role": "system", "content": sys},
		{"role": "user", "content": user_block},
	]
	var est_total := sys_t + TokenBudget.estimate(user_block) + reserve
	return {
		"messages": messages,
		"est_tokens": est_total,
		"cap": cap,
		"prefix_est": sys_t,
		"prefix_sha256": prefix_sha256,
		"prefix_parts": prefix_parts.duplicate(true),
		"system_est": sys_t,
		"tail_est": TokenBudget.estimate(user_block),
		"state_est": state_t,
		"history_est": hist_est,
		"history_rounds": hist_rounds,
		"history_dropped_for_budget": dropped_oldest,
		"event_tag": tag,
		"event_est": TokenBudget.estimate(head),
		"trim_log": trim_log,
		"user_text_est": TokenBudget.estimate(used_text),
		"user_text_used": used_text,
		"user_text_dropped_chars": dropped,
		"truncated": dropped > 0,
		"state_packet": state_pkt,
		"state_packet_check": StatePacket.validate(state_pkt),
	}

## 非阻塞提交一条模型请求：入队即返回（主线程无等待）；结果走 response_received → _on_response → deliver_model_output
## options 透传：max_tokens / temperature / seed（WP8 每次换 seed）/ cache_prompt（静态前缀吃 KV 缓存）/ response_format
func submit_text(user_text: String, meta: Dictionary = {}, options: Dictionary = {}) -> int:
	var m: Dictionary = meta.duplicate(true)
	var built := build_request(user_text, m)
	m["est_input_tokens"] = int(built["est_tokens"])
	m["input_truncated"] = bool(built["truncated"])
	m["user_text_dropped_chars"] = int(built["user_text_dropped_chars"])
	m["kind"] = meta.get("kind", "prompt")
	m["submitted_ms"] = Time.get_ticks_msec()
	m["epoch"] = epoch
	m["user_text"] = user_text
	m["prompt_metrics"] = {
		"est_tokens": int(built["est_tokens"]), "cap": int(built["cap"]),
		"prefix_est": int(built["prefix_est"]), "prefix_sha256": String(built["prefix_sha256"]),
		"state_est": int(built["state_est"]), "history_est": int(built["history_est"]),
		"history_rounds": int(built["history_rounds"]), "history_dropped": int(built["history_dropped_for_budget"]),
		"event_tag": String(built["event_tag"]), "event_est": int(built["event_est"]),
		"tail_est": int(built["tail_est"]), "user_text_est": int(built["user_text_est"]),
		"user_text_dropped_chars": int(built["user_text_dropped_chars"]), "truncated": bool(built["truncated"]),
		"trim_log": (built["trim_log"] as Array).duplicate(true),
	}
	var opts := options.duplicate(true)
	if not opts.has("max_tokens"):
		opts["max_tokens"] = 64
	m["options"] = opts.duplicate(true)
	m["max_tokens"] = int(opts.get("max_tokens", 64))
	if opts.has("seed"):
		m["seed"] = int(opts["seed"])
	if opts.has("temperature"):
		m["temperature"] = float(opts["temperature"])
	var id := _submit_built(built, opts, m)
	submitted_log.append({"id": id, "user_text": user_text, "meta": m.duplicate(true), "options": opts.duplicate(true), "built": built})
	request_submitted.emit(id, user_text, m)
	return id

## 真正入队（manual_submit=true 时不进 InferenceClient 线程，由测试/截屏脚本扮演模型 deliver_*）
## Ark-A1：按当前 provider 组 endpoint/opts（local 零差异；ark 不带 cache_prompt/seed、带 model 与 Bearer key）
func _submit_built(built: Dictionary, opts: Dictionary, m: Dictionary) -> int:
	if manual_submit:
		_manual_seq += 1
		return 900000 + _manual_seq
	var conf := effective_conf()
	var pid := provider_id
	var e_opts := opts.duplicate(true)
	if pid != PROVIDER_LOCAL:
		e_opts.erase("cache_prompt")
		e_opts.erase("seed")
	e_opts["endpoint"] = _build_endpoint(conf, pid)
	e_opts["model"] = str(conf.get("model", ""))
	var id_new := inference.submit(built["messages"], e_opts, m)
	in_flight += 1
	return id_new

## WP8 单飞：InferenceClient 只有 1 个工作线程（严格串行），一旦排队后一条就要等前一条跑完 → 撞层时限
## → 超时 → 事后补生成又入队 → 雪崩（2026-12-22 soak 首跑实测：2 条重叠即全部超时）。
## 所以 Aliveness 只在 !is_busy() 时提交下一条；迟到的旧回包（abandoned）在 _on_response 顶部丢弃并释放 in_flight。
func is_busy() -> bool:
	return in_flight > 0

## 推理是否可用：manual_submit（离线测试/截屏）恒可用；local → ProcManager 是否 STATE_RUNNING 且端口有效；
## Ark-A1：ark → 只要求 key + model 齐（不要求 llama 就绪），缺啥给缘由（llm_not_ready_reason）
func llm_ready() -> bool:
	if manual_submit:
		return true
	if provider_id != PROVIDER_LOCAL:
		return llm_not_ready_reason() == ""
	if proc_manager == null or not is_instance_valid(proc_manager):
		return true
	return proc_manager.state == ProcManager.STATE_RUNNING and proc_manager.port > 0

## WP8 重采样（防偷懒/复读命中）：同一轮、同一 user_text，换 seed、温度按后检给的步进，重新组请求入队
func _resubmit_aliveness(av: Dictionary, m: Dictionary) -> void:
	var meta2: Dictionary = m.duplicate(true)
	for k in ["req_id", "lat_ms", "tok_in", "tok_out", "timings", "http_status", "error"]:
		meta2.erase(k)
	meta2["attempt"] = int(m.get("attempt", 0)) + 1
	meta2["resample_reason"] = String(av.get("reason", ""))
	meta2["seed"] = int(av.get("seed", -1))
	meta2["temperature"] = float(av.get("temperature", 0.9))
	meta2["epoch"] = epoch
	meta2["submitted_ms"] = Time.get_ticks_msec()
	var user_text := String(meta2.get("user_text", ""))
	var built := build_request(user_text, meta2)
	meta2["est_input_tokens"] = int(built["est_tokens"])
	meta2["input_truncated"] = bool(built["truncated"])
	meta2["user_text_dropped_chars"] = int(built["user_text_dropped_chars"])
	var pm: Dictionary = meta2.get("prompt_metrics", {})
	pm["est_tokens"] = int(built["est_tokens"])
	pm["prefix_sha256"] = String(built["prefix_sha256"])
	pm["history_rounds"] = int(built["history_rounds"])
	pm["history_est"] = int(built["history_est"])
	pm["trim_log"] = (built["trim_log"] as Array).duplicate(true)
	meta2["prompt_metrics"] = pm
	var opts: Dictionary = (meta2.get("options", {}) as Dictionary).duplicate(true)
	opts["temperature"] = float(av.get("temperature", 0.9))
	opts["seed"] = int(av.get("seed", -1))
	meta2["options"] = opts.duplicate(true)
	meta2["max_tokens"] = int(opts.get("max_tokens", 64))
	var id := _submit_built(built, opts, meta2)
	submitted_log.append({"id": id, "user_text": user_text, "meta": meta2.duplicate(true), "options": opts.duplicate(true), "built": built, "resample_of": String(m.get("round_id", ""))})
	if aliveness != null and is_instance_valid(aliveness) and aliveness.has_method("note_resubmitted"):
		aliveness.call("note_resubmitted", String(meta2.get("round_id", "")), id, meta2)

## WP6 · D10：危机事件抢占 → 网关侧 epoch+1（旧回包作废不复燃）+ pending 清空 + 留痕
func note_preempt(evt_name: String) -> void:
	epoch += 1
	preempt_count += 1
	preempt_events.append({"evt": evt_name, "at_ms": Time.get_ticks_msec(), "epoch": epoch})
	pending.clear()

func _is_stale(meta: Dictionary) -> bool:
	return meta.has("epoch") and int(meta.get("epoch", 0)) < epoch

## 在当前帧同步取回某条请求的 meta（submit 时注入的 meta 已被复制进请求；测试用）
func last_accepted_packet() -> Dictionary:
	if pending.is_empty():
		return {}
	return pending[pending.size() - 1]

# ------------------------------------------------------------------ 输出侧：真实入口（HTTP 结果与注入样本都走这里）

func _on_response(res: Dictionary) -> void:
	# WP8 单飞：工作线程回包（任何结果，含迟到丢弃）→ 释放 in_flight
	if not manual_submit:
		in_flight = maxi(0, in_flight - 1)
	# Ark-A1：单点记账（主线程）——成功/超时/错误都记一行；迟到丢弃的回包也记（token 已花）
	_record_ledger(res)
	# Ark-A1：测试连接回包不进 SchemaGate/搭子输出，直接回 UI 信号
	if typeof(res.get("meta", null)) == TYPE_DICTIONARY and String((res["meta"] as Dictionary).get("kind", "")) == "connection_test":
		connection_test_result.emit(_connection_test_summary(res))
		return
	# WP8：该轮已在层时限到点兜底（abandoned）→ 迟到的回包丢弃，不复活、不顶替
	if typeof(res.get("meta", null)) == TYPE_DICTIONARY and aliveness != null and is_instance_valid(aliveness):
		var rid0 := String((res["meta"] as Dictionary).get("round_id", ""))
		if rid0 != "" and aliveness.has_method("is_round_abandoned") and bool(aliveness.call("is_round_abandoned", rid0)):
			late_dropped_count += 1
			if aliveness.has_method("note_late_response"):
				aliveness.call("note_late_response", rid0, int(res.get("lat_ms", 0)))
			return
	var t_us0 := Time.get_ticks_usec()
	var m: Dictionary = {}
	if typeof(res.get("meta", null)) == TYPE_DICTIONARY:
		m = (res["meta"] as Dictionary).duplicate(true)
	m["req_id"] = int(res.get("id", 0))
	m["lat_ms"] = int(res.get("lat_ms", 0))
	m["http_status"] = int(res.get("status", -1))
	if bool(res.get("ok", false)):
		m["tok_in"] = int(res.get("tok_in", 0))
		m["tok_out"] = int(res.get("tok_out", 0))
		if typeof(res.get("timings", null)) == TYPE_DICTIONARY:
			m["timings"] = res["timings"]
		deliver_model_output(String(res.get("raw", "")), m)
	else:
		var err := String(res.get("error", ""))
		m["error"] = err
		if err == "timeout":
			deliver_timeout(m)
		else:
			deliver_http_error(err, m)
	var used := Time.get_ticks_usec() - t_us0
	main_thread_callback_usec_total += used
	if used > main_thread_callback_usec_max:
		main_thread_callback_usec_max = used

## 真实入口：模型原文（String 或已解析 Dictionary）→ 四步校验 → 接受入待执行 / 拒绝走兜底 hook / 记 framework_log
func deliver_model_output(raw: Variant, meta: Dictionary = {}) -> Dictionary:
	var raw_text := ""
	if typeof(raw) == TYPE_STRING:
		raw_text = String(raw)
	else:
		raw_text = JSON.stringify(raw)
	var m: Dictionary = meta.duplicate(true)
	if not m.has("phase"):
		m["phase"] = ""
	if _is_stale(m):
		stale_dropped_count += 1
		_log_model_call("R_STALE_AFTER_EVENT", int(meta.get("tok_in", 0)), int(meta.get("tok_out", 0)), int(meta.get("lat_ms", 0)), "interrupt")
		var sres := {"ok": false, "stage": "stale", "reason_code": "R_STALE_AFTER_EVENT", "message": "事件抢占前提交的旧回包：epoch 过期，作废不复燃", "packet": null, "fixes": {}, "meta": m}
		last_result = sres
		packet_rejected.emit("R_STALE_AFTER_EVENT", raw_text, m)
		return sres
	var to_validate: Variant = raw
	if typeof(raw) == TYPE_STRING:
		var stripped := _strip_fences(raw_text)
		if stripped != raw_text:
			m["fence_stripped"] = true
			to_validate = stripped
	var res := gate.validate(to_validate, build_ctx())
	var tok_in := int(meta.get("tok_in", 0))
	var tok_out := int(meta.get("tok_out", 0))
	var lat_ms := int(meta.get("lat_ms", 0))
	# WP8 · 修订 A：网关输出后检（D6 schema 之后）——抄池 lazy_pool / 复读 repeat / 同句 600 s 冷却 → 拒收重采样或记违规
	if bool(res.get("ok", false)) and aliveness != null and is_instance_valid(aliveness) and m.has("round_id") and aliveness.has_method("audit_output"):
		var av: Dictionary = aliveness.call("audit_output", res, raw_text, m)
		var vd := String(av.get("verdict", "accept"))
		if vd == "resample":
			_resubmit_aliveness(av, m)
			res["meta"] = m
			last_result = res
			return res
		elif vd == "violation" or vd == "postgen_reject":
			var vcode := String(av.get("code", "R_LAZY_POOL"))
			rejected_count += 1
			reason_counts[vcode] = int(reason_counts.get(vcode, 0)) + 1
			_log_model_call(vcode, tok_in, tok_out, lat_ms, "reject")
			if vd == "violation":
				_fallback_hook(vcode, raw_text, m)   # 违规不得把抄池/复读当真话 → 走兜底池 + evt=fallback 行（免责分账）
			res["meta"] = m
			last_result = res
			packet_rejected.emit(vcode, raw_text, m)
			return res
	if bool(res.get("ok", false)):
		accepted_count += 1
		var pkt: Dictionary = res["packet"]
		var is_post := bool(m.get("post_gen", false))
		if not is_post:
			var entry := {
				"packet": pkt,
				"meta": m,
				"accepted_ms": Time.get_ticks_msec(),
				"seq": accepted_count,
				"fixes": res.get("fixes", {}),
			}
			pending.append(entry)
		_log_model_call(String(pkt.get("intent", "")), tok_in, tok_out, lat_ms, "ok")
		res["meta"] = m
		last_result = res
		if aliveness != null and is_instance_valid(aliveness) and aliveness.has_method("note_accepted"):
			aliveness.call("note_accepted", res, pkt, m, res.get("fixes", {}))
		if not is_post:
			packet_accepted.emit(pkt, m)
	else:
		rejected_count += 1
		var code := String(res.get("reason_code", ""))
		reason_counts[code] = int(reason_counts.get(code, 0)) + 1
		_log_model_call(code, tok_in, tok_out, lat_ms, "reject")
		_fallback_hook(code, raw_text, m)
		res["meta"] = m
		last_result = res
		packet_rejected.emit(code, raw_text, m)
	return res

## 超时入口（InferenceClient 返回 error=timeout，或测试直接注入超时）：result=timeout + 兜底 hook
func deliver_timeout(meta: Dictionary = {}) -> Dictionary:
	var m: Dictionary = meta.duplicate(true)
	if not m.has("phase"):
		m["phase"] = ""
	if _is_stale(m):
		stale_dropped_count += 1
		_log_model_call("R_STALE_AFTER_EVENT", int(meta.get("tok_in", 0)), int(meta.get("tok_out", 0)), int(meta.get("lat_ms", 0)), "interrupt")
		var sres := {"ok": false, "stage": "stale", "reason_code": "R_STALE_AFTER_EVENT", "message": "事件抢占前提交的旧请求超时：epoch 过期，作废不复燃", "packet": null, "fixes": {}, "meta": m}
		last_result = sres
		return sres
	timeout_count += 1
	reason_counts["R_TIMEOUT"] = int(reason_counts.get("R_TIMEOUT", 0)) + 1
	var lat_ms := int(meta.get("lat_ms", request_timeout_ms))
	_log_model_call("R_TIMEOUT", int(meta.get("tok_in", 0)), int(meta.get("tok_out", 0)), lat_ms, "timeout")
	_fallback_hook("R_TIMEOUT", "", m)
	var res := {"ok": false, "stage": "timeout", "reason_code": "R_TIMEOUT", "message": "模型调用超时（%d ms）" % lat_ms, "packet": null, "fixes": {}, "meta": m}
	last_result = res
	packet_rejected.emit("R_TIMEOUT", "", m)
	return res

## HTTP/传输类失败（非超时）：result=reject + 原因码 R_HTTP_ERROR + 兜底 hook
func deliver_http_error(error: String, meta: Dictionary = {}) -> Dictionary:
	var m: Dictionary = meta.duplicate(true)
	if _is_stale(m):
		stale_dropped_count += 1
		_log_model_call("R_STALE_AFTER_EVENT", int(meta.get("tok_in", 0)), int(meta.get("tok_out", 0)), int(meta.get("lat_ms", 0)), "interrupt")
		var sres := {"ok": false, "stage": "stale", "reason_code": "R_STALE_AFTER_EVENT", "message": "事件抢占前提交的旧请求失败：epoch 过期，作废不复燃", "packet": null, "fixes": {}, "meta": m}
		last_result = sres
		return sres
	rejected_count += 1
	reason_counts["R_HTTP_ERROR"] = int(reason_counts.get("R_HTTP_ERROR", 0)) + 1
	_log_model_call("R_HTTP_ERROR", int(meta.get("tok_in", 0)), int(meta.get("tok_out", 0)), int(meta.get("lat_ms", 0)), "reject")
	_fallback_hook("R_HTTP_ERROR", error, m)
	var res := {"ok": false, "stage": "transport", "reason_code": "R_HTTP_ERROR", "message": "HTTP/传输失败：%s" % error, "packet": null, "fixes": {}, "meta": m}
	last_result = res
	packet_rejected.emit("R_HTTP_ERROR", error, m)
	return res

func build_ctx() -> Dictionary:
	var ents: Dictionary = {}
	if api != null and is_instance_valid(api):
		for e in api.all():
			if e == null or not is_instance_valid(e):
				continue
			ents[e.id] = {"kind": e.entity_kind, "pos": e.pos}
	var va: Dictionary = gate.cfg.get("virtual_anchors", {})
	for k in va.keys():
		if not ents.has(String(k)):
			var d: Dictionary = va[k]
			var arr: Array = d.get("pos", [0, 0])
			ents[String(k)] = {"kind": String(d.get("kind", "anchor")), "pos": Vector2(float(arr[0]), float(arr[1]))}
	var actor := Vector2.ZERO
	if partner != null and is_instance_valid(partner):
		actor = partner.pos
	return {"entities": ents, "actor_pos": actor, "pool_scenes": gate.pool_scene_names()}

func _log_model_call(target: String, tok_in: int, tok_out: int, lat_ms: int, result: String) -> void:
	if log_writer != null and is_instance_valid(log_writer):
		if log_writer.write_row("model_call", "partner", target, "model", tok_in, tok_out, lat_ms, result):
			model_call_rows += 1

func _fallback_hook(reason_code: String, raw_text: String, meta: Dictionary) -> void:
	fallback_hook_count += 1
	# WP6 · D9：接了 FallbackPool → 由池子写 evt=fallback src=pool 行 + 气泡（池中文案）+ 兜底宏 + 沉默动作；没接 → 旧行为 src=rule
	var handled: Dictionary = {}
	var src_used := "rule"
	var scene_used := ""
	var sentence_used := ""
	if fallback_pool != null and is_instance_valid(fallback_pool) and bool(fallback_pool.get("enabled")):
		handled = fallback_pool.call("on_model_failure", reason_code, raw_text, meta)
		src_used = "pool"
		scene_used = String(handled.get("scene", ""))
		sentence_used = String(handled.get("sentence", ""))
		if bool(handled.get("wrote_row", false)):
			fallback_rows += 1
	else:
		if log_writer != null and is_instance_valid(log_writer):
			if log_writer.write_row("fallback", "partner", reason_code, "rule", 0, 0, 0, "reject"):
				fallback_rows += 1
	fallback_events.append({
		"seq": fallback_hook_count,
		"reason_code": reason_code,
		"raw_excerpt": raw_text.substr(0, 160),
		"phase": meta.get("phase", ""),
		"at_ms": Time.get_ticks_msec(),
		"src": src_used,
		"scene": scene_used,
		"sentence": sentence_used,
	})
	fallback_requested.emit(reason_code, raw_text, meta)

func _strip_fences(text: String) -> String:
	var s := text.strip_edges()
	if not s.begins_with("```"):
		return text
	var nl := s.find("\n")
	if nl >= 0:
		s = s.substr(nl + 1)
	if s.ends_with("```"):
		s = s.substr(0, s.length() - 3)
	return s.strip_edges()

## 统计快照（证据导出用）
func stats_snapshot() -> Dictionary:
	return {
		"accepted": accepted_count,
		"rejected": rejected_count,
		"timeout": timeout_count,
		"execute": execute_count,
		"fallback_hook": fallback_hook_count,
		"pending": pending.size(),
		"model_call_rows": model_call_rows,
		"fallback_rows": fallback_rows,
		"reason_counts": reason_counts.duplicate(true),
		"main_thread_callback_usec_max": main_thread_callback_usec_max,
		"main_thread_callback_usec_total": main_thread_callback_usec_total,
		"process_usec_max": process_usec_max,
		"epoch": epoch,
		"preempt_count": preempt_count,
		"stale_dropped": stale_dropped_count,
		"fallback_pool_attached": fallback_pool != null and is_instance_valid(fallback_pool),
		# Ark-A1
		"provider": provider_id,
		"model": current_model(),
		"provider_switches": provider_switches,
		"ledger_path": ledger.path if ledger != null else "",
		# S1P · T-070 #8：退出收尾记账计数
		"shutdown_drained": shutdown_drained_count,
		"shutdown_cancelled": shutdown_cancelled_count,
	}