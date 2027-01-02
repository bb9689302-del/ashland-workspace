class_name MacroRunner
extends Node
## S0 WP5：宏执行器（施工单 §2.2 六宏原子序列 + 六条失败补偿 / §2.4 D7 队列与熔断）
##
## 唯一数据源：
##   project/config/macros.json   —— 六宏 atoms 字符串在 configure() 里**逐条解析**成步骤模板（时长/次数/间距/保持距离全部来自字符串本身），
##                                   本文件不另抄一套宏定义；无法识别的 atom 记 parse_errors（configure 返回 false）。
##   project/config/pool_sentences.json —— speak_pool 文案（stuck / no_target / no_food），按 dedup_window 去重。
##
## 入口：ModelGateway 校验通过 → pending.append(entry) → packet_accepted → 本执行器 _process 取包执行。
## framework_log（11 字段顺序不变，见 systems/log_writer.gd）：
##   evt=action    actor=partner target=<intent> src=macro  → 作业终态：ok（完成 / 进入循环稳态）| interrupt（覆写作废 / 补偿结束 / 连续 3 次无进展）| timeout（5 s 熔断）
##   evt=fallback  actor=partner target=COMP_*   src=macro  → 六宏失败补偿留痕（result=reject；细分原因在 evidence trace）
##
## 口径（同步写进 handoff/s0_dev_receipt_WP5.md「已知缺陷/口径」）：
##   1) 5 s 熔断：从宏执行器接包（job.started_ms）起算，不含模型传输往返（传输超时归 D5）；只作用于有限宏
##      （M_GATHER / M_ATTACK / M_RETURN / M_FEED）。循环常驻宏（macros.json loop=true：M_FOLLOW / M_HOLD）是稳态而非「一次执行」，
##      不按 5 s 墙钟熔断，改由「同宏连续 3 次无进展」约束（否则「被卡 2 s 绕行一次、仍失败 speak_pool(stuck)、继续尝试」永远来不及说出口）。
##   2) 同宏连续 3 次无进展：每触发 1 次失败补偿 = 1 次无进展；任一宏 ok（含稳态进入）清空全部计数；第 3 次 → 中断 + 兜底 M_HOLD。
##   3) 队首覆写：同意图新包 accepted 时，pending 里同 intent 旧包全部作废（不补执行，log result=interrupt）；
##      正在执行 / 稳态的同 intent 作业立即中断（作废）并改执行最新包。不同意图不抢占（pending 排队），
##      但稳态循环宏（M_FOLLOW / M_HOLD / M_RETURN 到位后）遇不同意图新包让位。
##   4) M_ATTACK 不追击超过 8 m：位移预算 8 m（自接包位置起算）——「接包位置→威胁」距离 − keep(1.6 m) > 8 m 则不移动、停手 + wait；
##      另：移动/挥砍途中目标消失或不可达 → 停手 + wait（COMP_TARGET_GONE），不追击。
##   5) 作业结束落位：M_GATHER / M_ATTACK / M_FEED ok → M_FOLLOW（回随，技能库 SK-01「被抢占后自动回到本技能」）；M_RETURN → 原地 wait；
##      补偿结束 / 熔断 / 中断 → M_HOLD（安全动作）。
##   6) chat 等非宏 intent 不进本执行器（留在 pending，由 WP6 兜底池 / chat 管线消费）。

signal job_started(job: Dictionary)
signal job_ended(job: Dictionary)
signal spoke(scene: String, text: String)
signal compensated(job: Dictionary, code: String, scene: String)
signal preempted(evt_name: String, summary: Dictionary)

# ================================================================== S0 数据分离（2026-12-23）：执行器数值全部读表，常量作废（A 类接表；B 类进 s0_exec_rules.json）
#   执行器缺省常量 ← s0_partner.json::partner.executor_constants（FEED_MS / HOLD_WAIT_MS / HOME_STOP_PX / KEEP_M）
#   追击上限 ← s0_partner.json::partner.chase_max_m；拾取半径 ← s0_resource_nodes.json::pickup_radius_m；投喂食物 ← partner.feed_food_id
#   D7 熔断 / 看门狗 / 容差 ← project/config/s0_exec_rules.json（工程自持，status=dev_default_pending_glm）
#   （FEED_HUNGER_GAIN 15 / ATTACK_DAMAGE 30 自 WP6.5 起已读表：GameTables.feed_hunger_gain() / partner_attack_damage()）

## D7 熔断 ms（自接包起算）← s0_exec_rules.json::macro.breaker_ms（5000）
func breaker_ms() -> int:
	return _tbl().exec_rule_int("macro", "breaker_ms", 5000)

## D7 同宏连续无进展上限 ← s0_exec_rules.json::macro.no_progress_limit（3）
func no_progress_limit() -> int:
	return _tbl().exec_rule_int("macro", "no_progress_limit", 3)

## §2.2 M_FOLLOW「被卡住 N ms」← s0_exec_rules.json::macro.block_ms（2000）
func block_ms() -> int:
	return _tbl().exec_rule_int("macro", "block_ms", 2000)

## 绕行一次时长 ms ← s0_exec_rules.json::macro.detour_ms（600）
func detour_ms() -> int:
	return _tbl().exec_rule_int("macro", "detour_ms", 600)

## 绕行侧向位移 px ← s0_exec_rules.json::tolerance.detour_px（96）
func detour_px() -> float:
	return _tbl().exec_rule("tolerance", "detour_px", 96.0)

## move_to 到位容差 px ← s0_exec_rules.json::tolerance.arrive_eps_px（4）
func arrive_eps_px() -> float:
	return _tbl().exec_rule("tolerance", "arrive_eps_px", 4.0)

## 看门狗「有进展」判定 px ← s0_exec_rules.json::tolerance.progress_eps_px（3）
func progress_eps_px() -> float:
	return _tbl().exec_rule("tolerance", "progress_eps_px", 3.0)

## attack xN 兜底刀数 ← s0_exec_rules.json::macro.max_attacks（20）
func max_attacks() -> int:
	return _tbl().exec_rule_int("macro", "max_attacks", 20)

## M_ATTACK 追击上限 m ← s0_partner.json::partner.chase_max_m（8.0）
func chase_limit_m() -> float:
	return _tbl().partner_chase_max_m()

## 拾取/接近半径 m ← s0_resource_nodes.json::pickup_radius_m（2.0）
func pickup_radius_m() -> float:
	return _tbl().pickup_radius_m()

## 投喂动作时长 ms ← s0_partner.json::partner.executor_constants.FEED_MS（1500）
func feed_ms() -> int:
	return int(round(_tbl().feed_ms()))

## M_HOLD 裸 wait 循环节拍 ms ← executor_constants.HOLD_WAIT_MS（300）
func hold_wait_ms() -> int:
	return int(round(_tbl().hold_wait_ms()))

## 回营停靠 px ← executor_constants.HOME_STOP_PX（24）
func home_stop_px() -> float:
	return _tbl().home_stop_px()

## macros.json 未写 keep 时的默认停靠 m（role: player/node/threat → KEEP_M feed/work/attack）
func default_keep_m(role: String) -> float:
	return _tbl().keep_m(role)

## 唯一可投喂食物 id ← s0_partner.json::partner.feed_food_id（berry）
func food_key() -> String:
	return _tbl().feed_food_id()

const COMP_STUCK := "COMP_STUCK"                   # M_FOLLOW 卡住：绕行一次仍失败 → speak_pool(stuck)
const COMP_NO_TARGET := "COMP_NO_TARGET"           # M_GATHER 节点消失/不可达 → speak_pool(no_target) + 回 M_FOLLOW
const COMP_TARGET_GONE := "COMP_TARGET_GONE"       # M_ATTACK 目标消失 / 不可达 / 超 8 m 追击上限 → 停手 + wait
const COMP_UNREACHABLE := "COMP_UNREACHABLE"       # M_RETURN 路径不可达 → 给原因 + 原地待命（M_FEED 够不着玩家同码兜底）
const COMP_NO_FOOD := "COMP_NO_FOOD"               # M_FEED 无食物 → speak_pool(no_food)，不扣食物 / 不改饥饿
const COMP_NO_STAMINA := "COMP_NO_STAMINA"         # WP6.5：体力 < block_below_points(25) 且动作 ∈ blocked_actions → 停工（读 s0_status.json::stamina）

var gateway: ModelGateway = null
## WP6.5：只读数值表实例（空则用 GameTables.get_shared()，即 s0_status/s0_partner/s0_threat/s0_items）
var tables: GameTables = null
var direct_log: Array = []             # WP6.5/WP7：直连执行记录（execute_direct / abort_direct）
var direct_seq: int = 0
var partner: PartnerEntity = null
var player: Entity = null
var api: EntityAPI = null
var world: GameWorld = null
var log_writer: FrameworkLogWriter = null
var project_dir: String = ""
var enabled: bool = true

var parse_errors: Array = []
## S1 RC2：macros.json v3（GLM A-079）追加的说明性宏（如 M_REPAIR：atoms 为中文说明文字，真执行走 main.order_partner_repair）。
## atoms 无法全部按 atom 文法解析的宏记入本表，不注册为 runner 可执行宏（不挡六宏载入），也不进 ai_ops/兜底白名单的执行入口。
var descriptive_macros: Array = []
var job_records: Array = []            # 已结束（含稳态让位）的作业记录（含 trace）
var trace_all: Array = []              # 全部轨迹事件（每条带 job_seq / t_rel_ms / ts）
var superseded_log: Array = []         # 队首覆写作废记录
var compensation_log: Array = []       # 六宏失败补偿记录
var spoken_log: Array = []             # speak_pool 短句记录
var action_rows: Array = []            # 本执行器写出的 evt=action 行（镜像，便于证据导出）
var fallback_rows: Array = []          # 本执行器写出的 evt=fallback 行（镜像）
var executed_total: int = 0
var preempt_log: Array = []             # WP6 · D10 肌肉层抢占记录（EventV0 触发时作废的作业 / 丢弃的 pending）

var _defs: Dictionary = {}             # intent → {name, loop, atoms, steps, fail_compensation}
var _def_order: Array = []
var _pool: Dictionary = {}
var _dedup_window: int = 3
## WP9 批 3 · S0-09：event_v0.json::fallback（工程自持）—— exhausted_text：力竭拒单给原因（pool_sentences 为策划官方池不增改）
var _evt_fallback: Dictionary = {}
var _recent_sentences: Array = []
var _speak_cursor: Dictionary = {}
var _home_pos: Vector2 = Vector2(520.0, 548.0)
var _job: Dictionary = {}
var _job_seq: int = 0
var _no_progress: Dictionary = {}      # intent → 连续无进展次数

# ================================================================== 装配

func configure(p_gateway: ModelGateway, p_partner: PartnerEntity, p_player: Entity, p_api: EntityAPI, p_world: GameWorld, p_log: FrameworkLogWriter, p_project_dir: String = "") -> bool:
	gateway = p_gateway
	partner = p_partner
	player = p_player
	api = p_api
	world = p_world
	log_writer = p_log
	project_dir = p_project_dir if p_project_dir != "" else ProcManager.default_project_dir()
	parse_errors.clear()
	descriptive_macros.clear()
	_defs.clear()
	_def_order.clear()
	_load_configs()
	if partner != null and partner.follow_target == null and player != null:
		partner.follow_target = player
	if world != null and is_instance_valid(world):
		_home_pos = world.home()
	if gateway != null:
		if gateway.gate != null:
			var va: Dictionary = gateway.gate.cfg.get("virtual_anchors", {})
			if va.has("home_point") and typeof(va["home_point"]) == TYPE_DICTIONARY:
				var arr: Array = (va["home_point"] as Dictionary).get("pos", [520.0, 548.0])
				_home_pos = Vector2(float(arr[0]), float(arr[1]))
	# MAP1：map_v1 档回营点以 s0_map.json::anchors.camp 为唯一真源（覆盖 action_schema 的 fixture 旧锚点）
	if world != null and is_instance_valid(world) and GameTables.map_profile_name() == GameTables.MAP_PROFILE_V1:
		_home_pos = world.home()
	if gateway != null and not gateway.packet_accepted.is_connected(_on_packet_accepted):
		gateway.packet_accepted.connect(_on_packet_accepted)
	return parse_errors.is_empty()

## WP4 的 D5/D6 测试只验网关（pending 只入不出），调用 set_enabled(false) 隔离执行器
func set_enabled(v: bool) -> void:
	enabled = v

func _load_configs() -> void:
	var cfg_dir := project_dir.path_join("config")
	var mp := cfg_dir.path_join("macros.json")
	if not FileAccess.file_exists(mp):
		parse_errors.append("macros.json 不存在：%s" % mp)
	else:
		var mv: Variant = JSON.parse_string(FileAccess.get_file_as_string(mp))
		if typeof(mv) != TYPE_DICTIONARY:
			parse_errors.append("macros.json 不是 JSON 对象")
		else:
			for md in ((mv as Dictionary).get("macros", []) as Array):
				if typeof(md) != TYPE_DICTIONARY:
					continue
				var def: Dictionary = md
				var mname := String(def.get("name", ""))
				if mname == "":
					continue
				var loop := bool(def.get("loop", false))
				var atoms: Array = def.get("atoms", [])
				var steps: Array = []
				var bad_atoms: Array = []
				for a in atoms:
					var st := _parse_atom(String(a), loop)
					if (st as Dictionary).is_empty():
						bad_atoms.append(String(a))
					else:
						if String(st.get("op", "")) == "move_to" and float(st.get("keep_m", -1.0)) > 0.0:
							st["keep_px"] = float(st["keep_m"]) * EntityAPI.PX_PER_M
						steps.append(st)
				if not bad_atoms.is_empty():
					# S1 RC2：atoms 含说明性文本（如 GLM A-079 的 M_REPAIR）→ 非 runner 执行宏：不注册、不记 parse_errors（不挡六宏载入）
					descriptive_macros.append(mname)
					push_warning("MacroRunner: %s 为非 runner 执行的说明性宏（atoms 不可按 atom 文法解析），已跳过注册" % mname)
					continue
				if atoms.is_empty() or steps.size() != atoms.size():
					parse_errors.append("%s: atoms=%d 解析出 steps=%d" % [mname, atoms.size(), steps.size()])
				_defs[mname] = {"name": mname, "loop": loop, "atoms": atoms.duplicate(), "steps": steps, "fail_compensation": String(def.get("fail_compensation", ""))}
				_def_order.append(mname)
	var pp := cfg_dir.path_join("pool_sentences.json")
	if not FileAccess.file_exists(pp):
		parse_errors.append("pool_sentences.json 不存在：%s" % pp)
	else:
		var pv: Variant = JSON.parse_string(FileAccess.get_file_as_string(pp))
		if typeof(pv) != TYPE_DICTIONARY:
			parse_errors.append("pool_sentences.json 不是 JSON 对象")
		else:
			var sc: Variant = (pv as Dictionary).get("scenes", {})
			if typeof(sc) == TYPE_DICTIONARY:
				_pool = sc
			_dedup_window = maxi(0, int((pv as Dictionary).get("dedup_window", 3)))
	var ep := cfg_dir.path_join("event_v0.json")
	if FileAccess.file_exists(ep):
		var evv: Variant = JSON.parse_string(FileAccess.get_file_as_string(ep))
		if typeof(evv) == TYPE_DICTIONARY and typeof((evv as Dictionary).get("fallback", null)) == TYPE_DICTIONARY:
			_evt_fallback = (evv as Dictionary)["fallback"]
	for need in ["stuck", "no_target", "no_food"]:
		if not _pool.has(need) or ((_pool[need] as Array).is_empty() if typeof(_pool.get(need, null)) == TYPE_ARRAY else true):
			parse_errors.append("pool_sentences.json 缺场景 %s" % need)

func _re_first(pattern: String, text: String) -> String:
	var re := RegEx.new()
	if re.compile(pattern) != OK:
		return ""
	var m := re.search(text)
	if m == null:
		return ""
	return m.get_string(1)

## macros.json atom 字符串 → 步骤模板（唯一解析入口；认不出返回 {}）
func _parse_atom(atom: String, loop: bool) -> Dictionary:
	var s := atom.strip_edges()
	if s.begins_with("move_to(") and s.contains(")"):
		var inner := s.substr(s.find("(") + 1, s.find(")") - s.find("(") - 1)
		var parts := inner.split(",")
		var role := String(parts[0]).strip_edges()
		var keep_m := -1.0
		for i in range(1, parts.size()):
			var kv := String(parts[i]).strip_edges()
			if kv.begins_with("keep=") and kv.ends_with("m"):
				keep_m = float(kv.substr(5, kv.length() - 6))
		if keep_m <= 0.0:
			if role == "home_point":
				return {"op": "move_to", "role": role, "keep_m": -1.0, "keep_px": home_stop_px(), "atom": s}
			keep_m = default_keep_m(role)
		return {"op": "move_to", "role": role, "keep_m": keep_m, "keep_px": keep_m * EntityAPI.PX_PER_M, "atom": s}
	if s.begins_with("wait(") and s.contains(")"):
		var inner2 := s.substr(s.find("(") + 1, s.find(")") - s.find("(") - 1).strip_edges()
		if inner2.ends_with("s"):
			return {"op": "wait", "dur_ms": int(round(inner2.substr(0, inner2.length() - 1).to_float() * 1000.0)), "atom": s}
		return {}
	if s == "wait":
		if loop:
			return {"op": "hold_wait", "dur_ms": hold_wait_ms(), "atom": s}
		return {"op": "steady_wait", "atom": s}
	if s.begins_with("interact(") and s.contains(")"):
		var inner3 := s.substr(s.find("(") + 1, s.find(")") - s.find("(") - 1).strip_edges()
		if inner3 == "food":
			return {"op": "feed", "dur_ms": feed_ms(), "atom": s}
		var rest := s.substr(s.find(")") + 1)
		var cmin := int(_re_first("x(\\d+)-\\d+", rest))
		var cmax := int(_re_first("x\\d+-(\\d+)", rest))
		var each_ms := int(round(_re_first("([0-9.]+)s/次", rest).to_float() * 1000.0))
		var gap_ms := int(round(_re_first("([0-9.]+)s\\s*间隔", rest).to_float() * 1000.0))
		if cmin <= 0 or cmax < cmin or each_ms <= 0:
			return {}
		return {"op": "interact_repeat", "role": inner3, "count_min": cmin, "count_max": cmax, "each_ms": each_ms, "gap_ms": gap_ms, "atom": s}
	if s.begins_with("attack"):
		var each_ms2 := int(round(_re_first("([0-9.]+)s/次", s).to_float() * 1000.0))
		if each_ms2 <= 0:
			return {}
		var n_fixed := -1
		var nm := _re_first("x(\\d+)", s)
		if nm != "":
			n_fixed = int(nm)
		return {"op": "attack_repeat", "role": "threat", "count": n_fixed, "each_ms": each_ms2, "atom": s}
	if s == "pickup":
		return {"op": "pickup", "atom": s}
	if s == "面向玩家":
		return {"op": "face_player", "atom": s}
	return {}

# ================================================================== WP6.5：直连执行入口（ai_ops 通道 / WP7 三通路复用）

func _tbl() -> GameTables:
	return tables if tables != null else GameTables.get_shared()

## 直连接管：当前作业立即作废（interrupt，记 superseded_log/preempt trace）+ gateway.pending 全部作废（宏包记 interrupt 行）
## opts: {where, preempt_reason, src}
func execute_direct(intent: String, actions: Array = [], opts: Dictionary = {}) -> Dictionary:
	if not enabled:
		return {"ok": false, "reason": "runner_disabled", "intent": intent}
	if not _defs.has(intent):
		return {"ok": false, "reason": "unknown_macro", "intent": intent}
	var now := Time.get_ticks_msec()
	var where := String(opts.get("where", "direct"))
	var out := {"ok": true, "intent": intent, "job_seq": -1, "interrupted_job": {}, "dropped_pending": [], "reason": ""}
	_takeover(where, String(opts.get("preempt_reason", "superseded_by_direct:%s" % where)), now, out)
	_no_progress.clear()
	direct_seq += 1
	var pkt := {"v": 1, "intent": intent, "actions": actions.duplicate(true), "line": String(opts.get("line", "")), "mood": String(opts.get("mood", "calm")), "ttl_ms": int(opts.get("ttl_ms", 3000))}
	var entry := {"packet": pkt, "meta": {"path": String(opts.get("src", "rule")), "where": where, "src": String(opts.get("src", "rule"))}, "accepted_ms": now, "seq": -direct_seq, "fixes": {}}
	var records0 := job_records.size()
	_start_job(entry, now)   # 同步起跑：partner.set_macro 在调用栈内生效（等价网关接包 accepted → 执行器立即取包）
	out["job_seq"] = _job_seq
	if _job.is_empty() and job_records.size() > records0:
		# 接包即补偿结束（如 M_FEED 无食物）：如实回 ok=false + 原因
		var rec: Dictionary = job_records[job_records.size() - 1]
		out["ok"] = false
		out["reason"] = String(rec.get("reason", ""))
		out["result"] = String(rec.get("result", ""))
	direct_log.append({"t_ms": now, "op": "execute_direct", "intent": intent, "where": where, "src": String(opts.get("src", "rule")), "job_seq": _job_seq, "interrupted": not (out["interrupted_job"] as Dictionary).is_empty(), "dropped": (out["dropped_pending"] as Array).size(), "ok": bool(out["ok"])})
	return out

## 仅作废当前作业 + 清 pending（不启动新作业）：供 WP7「F 指向地面 → move_to 动词直连」使用
func abort_direct(where: String, reason: String = "") -> Dictionary:
	var now := Time.get_ticks_msec()
	var out := {"ok": true, "interrupted_job": {}, "dropped_pending": []}
	_takeover(where, reason if reason != "" else "superseded_by:%s" % where, now, out)
	direct_log.append({"t_ms": now, "op": "abort_direct", "intent": "", "where": where, "src": "rule", "interrupted": not (out["interrupted_job"] as Dictionary).is_empty(), "dropped": (out["dropped_pending"] as Array).size(), "ok": true})
	return out

func _takeover(where: String, reason: String, now: int, out: Dictionary) -> void:
	if not _job.is_empty():
		var job: Dictionary = _job
		var acc := int(job.get("accepted_ms", now))
		out["interrupted_job"] = {"job_seq": int(job.get("seq", 0)), "intent": String(job.get("intent", "")), "packet_seq": int(job.get("packet_seq", 0)), "started_ms": int(job.get("started_ms", now)), "elapsed_ms": now - int(job.get("started_ms", now)), "steady": bool(job.get("steady", false))}
		superseded_log.append({"intent": String(job.get("intent", "")), "packet_seq": int(job.get("packet_seq", 0)), "where": "direct_running:" + where, "accepted_ms": acc, "superseded_ms": now, "waited_ms": maxi(0, now - acc)})
		_trace(job, {"kind": "preempt", "evt": where, "desc": "直连指令接管（%s）：当前作业立即作废（interrupt，%s）" % [where, reason]})
		_finish_job(job, "interrupt", reason, "", now)
	if gateway != null and not gateway.pending.is_empty():
		for i in range(gateway.pending.size() - 1, -1, -1):
			var e: Dictionary = gateway.pending[i]
			var ei := String((e.get("packet", {}) as Dictionary).get("intent", ""))
			var acc2 := int(e.get("accepted_ms", now))
			var waited := maxi(0, now - acc2)
			(out["dropped_pending"] as Array).append({"packet_seq": int(e.get("seq", 0)), "intent": ei, "waited_ms": waited})
			superseded_log.append({"intent": ei, "packet_seq": int(e.get("seq", 0)), "where": "direct_pending:" + where, "accepted_ms": acc2, "superseded_ms": now, "waited_ms": waited})
			if _defs.has(ei):
				_write_action_row(ei, waited, "interrupt", "superseded_direct:%s（直连指令接管：旧 pending 作废不补执行）" % where, now)
		gateway.pending.clear()

# ================================================================== D7 队列：接包 / 队首覆写

func _on_packet_accepted(pkt: Dictionary, _meta: Dictionary) -> void:
	if not enabled or gateway == null:
		return
	var intent := String(pkt.get("intent", ""))
	if not _defs.has(intent):
		return
	var now := Time.get_ticks_msec()
	var last_i := gateway.pending.size() - 1
	if last_i < 0:
		return
	# 1) pending 里同 intent 旧包：作废，不补执行（新包 = 网关刚 append 的最后一条）
	for i in range(last_i - 1, -1, -1):
		var e: Dictionary = gateway.pending[i]
		var ei := String((e.get("packet", {}) as Dictionary).get("intent", ""))
		if ei != intent:
			continue
		gateway.pending.remove_at(i)
		_log_superseded(e, intent, "pending", now)
	# 2) 正在执行 / 稳态的同 intent 作业：立即中断（作废），执行权交给最新包（终态 action 行由 _finish_job 记，result=interrupt）
	if not _job.is_empty() and String(_job.get("intent", "")) == intent:
		var acc := int(_job.get("accepted_ms", now))
		superseded_log.append({"intent": intent, "packet_seq": int(_job.get("packet_seq", 0)), "where": "running", "accepted_ms": acc, "superseded_ms": now, "waited_ms": maxi(0, now - acc)})
		_finish_job(_job, "interrupt", "superseded_by_newer_packet", "", now)

func _log_superseded(entry: Dictionary, intent: String, where: String, now: int) -> void:
	var accepted_ms := int(entry.get("accepted_ms", now))
	var waited := maxi(0, now - accepted_ms)
	var rec := {"intent": intent, "packet_seq": int(entry.get("seq", 0)), "where": where, "accepted_ms": accepted_ms, "superseded_ms": now, "waited_ms": waited}
	superseded_log.append(rec)
	_write_action_row(intent, waited, "interrupt", "superseded:%s（队首覆写：只保留最新一包，旧包作废不补执行）" % where, now)

# ================================================================== D10 肌肉层抢占（WP6 · EventV0 调用）

## 危机事件触发 → 抢当前动作：
##  1) 正在跑的宏作业立即作废（interrupt，reason=preempted_by_event:<evt>，不回调 after_macro——由事件反射动作接管搭子）
##  2) gateway.pending 全部丢弃、不补执行（宏 intent 逐条记 interrupt 行 + superseded_log where=preempted:<evt>；chat 等非宏包也丢弃只留痕）
##  3) 清 _no_progress 计数（抢占不算无进展）
## 另：ModelGateway.note_preempt(evt) 让 epoch+1，事件前提交、事件后才回来的旧回包一律作废（不复燃）
func preempt_by_event(evt_name: String, now_ms: int = -1) -> Dictionary:
	var now := now_ms if now_ms >= 0 else Time.get_ticks_msec()
	var summary := {"evt": evt_name, "at_ms": now, "interrupted_job": {}, "dropped_pending": []}
	if not _job.is_empty():
		var job: Dictionary = _job
		var acc := int(job.get("accepted_ms", now))
		summary["interrupted_job"] = {"job_seq": int(job.get("seq", 0)), "intent": String(job.get("intent", "")), "packet_seq": int(job.get("packet_seq", 0)), "started_ms": int(job.get("started_ms", now)), "elapsed_ms": now - int(job.get("started_ms", now)), "steady": bool(job.get("steady", false))}
		superseded_log.append({"intent": String(job.get("intent", "")), "packet_seq": int(job.get("packet_seq", 0)), "where": "preempted_running:" + evt_name, "accepted_ms": acc, "superseded_ms": now, "waited_ms": maxi(0, now - acc)})
		_trace(job, {"kind": "preempt", "evt": evt_name, "desc": "D10 肌肉层抢占：%s 触发 → 当前作业立即作废（interrupt），旧包不补执行" % evt_name})
		_finish_job(job, "interrupt", "preempted_by_event:%s" % evt_name, "", now)
	# pending：全部丢弃不补执行（新包 = 已被清空；不调用 _take_next）
	if gateway != null:
		for i in range(gateway.pending.size() - 1, -1, -1):
			var e: Dictionary = gateway.pending[i]
			var ei := String((e.get("packet", {}) as Dictionary).get("intent", ""))
			var acc2 := int(e.get("accepted_ms", now))
			var waited := maxi(0, now - acc2)
			(summary["dropped_pending"] as Array).append({"packet_seq": int(e.get("seq", 0)), "intent": ei, "waited_ms": waited})
			superseded_log.append({"intent": ei, "packet_seq": int(e.get("seq", 0)), "where": "preempted_pending:" + evt_name, "accepted_ms": acc2, "superseded_ms": now, "waited_ms": waited})
			if _defs.has(ei):
				_write_action_row(ei, waited, "interrupt", "preempted:%s（D10 肌肉层抢占：旧 pending 丢弃不补执行）" % evt_name, now)
		gateway.pending.clear()
	_no_progress.clear()
	preempt_log.append(summary)
	preempted.emit(evt_name, summary)
	return summary

# ================================================================== 执行主循环

func _process(_delta: float) -> void:
	if not enabled or gateway == null:
		return
	var now := Time.get_ticks_msec()
	if _job.is_empty():
		_take_next(now)
		if _job.is_empty():
			return
	_tick_job(now)

func _take_next(now: int) -> void:
	if gateway == null or gateway.pending.is_empty():
		return
	var idx := -1
	for i in gateway.pending.size():
		var e: Dictionary = gateway.pending[i]
		var intent := String((e.get("packet", {}) as Dictionary).get("intent", ""))
		if _defs.has(intent):
			idx = i
			break
	if idx < 0:
		return
	var entry: Dictionary = gateway.pending[idx]
	gateway.pending.remove_at(idx)
	if gateway.has_method("note_executed"):
		gateway.note_executed(entry)
	_start_job(entry, now)

func _start_job(entry: Dictionary, now: int) -> void:
	_job_seq += 1
	var pkt: Dictionary = entry.get("packet", {})
	var intent := String(pkt.get("intent", ""))
	var def: Dictionary = _defs[intent]
	# 实体目标：packet 里 move_to 指向 resource / threat 的实体 id（宏表 role=node/threat 的落点；每帧重新 get_entity，消失即判补偿）
	var entity_target := ""
	for a in (pkt.get("actions", []) as Array):
		if typeof(a) != TYPE_DICTIONARY:
			continue
		var verb := String((a as Dictionary).get("verb", ""))
		var tid := String((a as Dictionary).get("target", ""))
		if verb == "move_to" and tid != "" and api != null:
			var ent: Entity = api.get_entity(tid)
			if ent != null and is_instance_valid(ent) and (ent.entity_kind == "resource" or ent.entity_kind == "threat"):
				entity_target = tid
				break
	var job := {
		"seq": _job_seq, "intent": intent, "packet_seq": int(entry.get("seq", 0)), "packet": pkt.duplicate(true),
		"accepted_ms": int(entry.get("accepted_ms", now)), "started_ms": now, "ended_ms": -1,
		"steps": def.get("steps", []), "step_idx": 0, "step_inited": false, "step_started_ms": now,
		"sub": 0, "sub_started_ms": now, "sub_phase": "action",
		"entity_target": entity_target, "cycle": 0, "steady": false, "ended": false, "result": "", "reason": "",
		"blocked_episodes": 0, "detour_used": 0, "detouring": false, "detour_until_ms": 0, "detour_flip": false,
		"step_best": -1.0, "watch_last_ms": now, "goal": Vector2.ZERO, "keep_px": 24.0,
		"chase_origin": (partner.pos if partner != null else Vector2.ZERO), "interact_n": 0,
		"compensations": [], "spoken": [], "trace": [], "trace_omitted": 0, "logged_ok": false, "last_face_dot": 1.0,
		# WP7：日志来源 —— 直连包（轮盘/指向/吹哨/ai_ops）meta.src="rule"；模型网关包缺省 "macro"
		"src": String((entry.get("meta", {}) as Dictionary).get("src", "macro")),
	}
	_job = job
	executed_total += 1
	if partner != null and partner.follow_target == null and player != null:
		partner.follow_target = player
	_trace(job, {"kind": "accept", "intent": intent, "packet_seq": int(job.packet_seq), "accepted_to_start_ms": now - int(job.accepted_ms), "entity_target": entity_target, "atoms": (def.get("atoms", []) as Array).duplicate(), "pos": _pos_arr(partner.pos if partner != null else Vector2.ZERO)})
	if partner != null:
		partner.set_macro(intent)
	job_started.emit(job)
	# M_FEED 前置（技能库 SK-05）：无食物 → speak_pool(no_food)，不假装喂了（不扣食物 / 不改饥饿 / 不移动）
	if intent == "M_FEED" and not _has_food():
		_compensate(job, COMP_NO_FOOD, "no_food", true, "M_HOLD", "no_food_at_accept")
		return
	# WP9 批 2 · S0-09：力竭（stamina < stop_work_below_points 25）→ 不接采集/攻击活，给原因（COMP_NO_STAMINA）直接待命；投喂 + 回体力 ≥25 后下一条指令可复岗
	if (intent == "M_GATHER" or intent == "M_ATTACK") and partner != null and _tbl().enforce_stamina_costs and _tbl().partner_exhausted(partner.state):
		_trace(job, {"kind": "exhausted_refuse", "intent": intent, "stamina": float(partner.state.get("stamina", 0.0)), "stop_below": _tbl().partner_stop_work_below()})
		_compensate(job, COMP_NO_STAMINA, "", true, "M_HOLD", "partner_exhausted_at_accept")

func _tick_job(now: int) -> void:
	var job: Dictionary = _job
	if job.is_empty():
		return
	var def: Dictionary = _defs.get(String(job.get("intent", "")), {})
	if def.is_empty():
		_job = {}
		return
	var loop := bool(def.get("loop", false))
	# 0) WP7：搭子宏被外部切走（测试/直接 partner.set_macro 等）→ 本作业静默让位（interrupt，不补偿、不抢回）
	#    （绕行期间借 M_RETURN 走路属作业内部行为，跳过）
	if partner != null and is_instance_valid(partner) and not bool(job.get("detouring", false)):
		var pm := String(partner.get_macro())
		if pm != String(job.intent):
			_trace(job, {"kind": "yield", "desc": "搭子宏被外部切为 %s（≠ 作业 %s）→ 作业静默让位（interrupt，不补偿）" % [pm, String(job.intent)]})
			_finish_job(job, "interrupt", "yield_external_macro", "", now)
			return
	# 1) D7 5 s 熔断（有限宏；自接包起算，不含模型传输）
	var brk := breaker_ms()
	if not loop and now - int(job.get("started_ms", now)) > brk:
		var el := now - int(job.get("started_ms", now))
		_trace(job, {"kind": "timeout", "desc": "单次意图执行 %d ms > %d ms（自接包起算）→ 强制中断 + 兜底动作 M_HOLD" % [el, brk]})
		_finish_job(job, "timeout", "breaker_5s", "M_HOLD", now)
		return
	# 2) 稳态循环宏：遇不同意图新包 → 让位（稳态静默结束）
	if bool(job.get("steady", false)):
		var diff := _pending_macro_name_diff(String(job.intent))
		if diff != "":
			_trace(job, {"kind": "yield", "desc": "稳态循环让位给新意图包（%s）" % diff})
			_close_steady_job(job, "yield_to:new_intent", now)
			_take_next(now)
			if _job.is_empty():
				return
			job = _job
	_advance(job, now)

func _close_steady_job(job: Dictionary, reason: String, now: int) -> void:
	if bool(job.get("ended", false)):
		return
	job["ended"] = true
	job["ended_ms"] = now
	job["reason"] = String(job.get("reason", "")) + ("+" + reason if String(job.get("reason", "")) != "" else reason)
	_trace(job, {"kind": "end", "result": String(job.get("result", "ok")), "reason": reason, "elapsed_ms": now - int(job.started_ms)})
	job_records.append(_job_record(job))
	_job = {}
	job_ended.emit(job)

func _advance(job: Dictionary, now: int) -> void:
	var def: Dictionary = _defs[String(job.intent)]
	var steps: Array = job.get("steps", [])
	var guard := 0
	while guard < 8:
		guard += 1
		if bool(job.get("ended", false)):
			return
		if int(job.get("step_idx", 0)) >= steps.size():
			# 一个序列周期走完
			if bool(def.get("loop", false)):
				job["step_idx"] = 0
				job["step_inited"] = false
				job["detouring"] = false
				job["step_best"] = -1.0
				job["watch_last_ms"] = now
				job["cycle"] = int(job.get("cycle", 0)) + 1
				if not bool(job.get("steady", false)):
					job["steady"] = true
					_trace(job, {"kind": "steady", "desc": "%s 完成首个序列周期 → 进入循环稳态（loop=true）" % job.intent})
					_log_ok(job, now, "steady_loop")
				continue
			_finish_job(job, "ok", "completed", _after_ok_macro(String(job.intent)), now)
			return
		var st: Dictionary = steps[int(job.get("step_idx", 0))]
		var op := String(st.get("op", ""))
		var done := false
		match op:
			"move_to":
				done = _step_move(job, st, now)
			"wait", "hold_wait":
				done = _step_wait(job, st, now)
			"face_player":
				done = _step_face_player(job, now)
			"interact_repeat":
				done = _step_interact(job, st, now)
			"attack_repeat":
				done = _step_attack(job, st, now)
			"pickup":
				done = _step_pickup(job, st, now)
			"feed":
				done = _step_feed(job, st, now)
			"steady_wait":
				done = _step_steady_wait(job, now)
			_:
				done = true
		if bool(job.get("ended", false)):
			return
		if not done:
			return
		# 进下一步
		job["step_idx"] = int(job.get("step_idx", 0)) + 1
		job["step_inited"] = false
		job["step_started_ms"] = now
		job["sub"] = 0
		job["sub_phase"] = "action"
		job["sub_started_ms"] = now
		job["detouring"] = false
		job["step_best"] = -1.0
		job["watch_last_ms"] = now

# ================================================================== 原子步：move_to

func _step_move(job: Dictionary, st: Dictionary, now: int) -> bool:
	var role := String(st.get("role", ""))
	var keep_px := float(st.get("keep_px", 24.0))
	var intent := String(job.intent)
	var target_id := String(job.get("entity_target", ""))
	var goal := Vector2.ZERO
	var has_target := true
	match role:
		"player":
			if player == null or not is_instance_valid(player):
				has_target = false
			else:
				goal = player.pos
		"node", "threat":
			var ent: Entity = null
			if api != null and target_id != "":
				ent = api.get_entity(target_id)
			if ent == null or not is_instance_valid(ent):
				has_target = false
			else:
				goal = ent.pos
		"home_point":
			goal = _home_pos
		_:
			has_target = false
	if not has_target:
		if intent == "M_GATHER":
			_compensate(job, COMP_NO_TARGET, "no_target", true, "M_FOLLOW", "target_missing_in_move")
		elif intent == "M_ATTACK":
			_compensate(job, COMP_TARGET_GONE, "", true, "M_HOLD", "target_missing_in_move")
		# M_FOLLOW（玩家引用失效）不补偿：等下一帧
		return false
	job["goal"] = goal
	job["keep_px"] = keep_px
	# —— M_ATTACK：8 m 追击上限（自接包位置的位移预算）——先判再动
	if intent == "M_ATTACK" and role == "threat":
		var origin: Vector2 = job.get("chase_origin", partner.pos)
		var need_px := origin.distance_to(goal) - keep_px
		if need_px > chase_limit_m() * EntityAPI.PX_PER_M:
			_trace(job, {"kind": "chase_limit", "desc": "追击上限 8 m：接包位置→目标 %.2f m − keep %.1f m = %.2f m > 8 m → 不移动（不追击超过 8 m），停手 + wait" % [origin.distance_to(goal) / EntityAPI.PX_PER_M, keep_px / EntityAPI.PX_PER_M, need_px / EntityAPI.PX_PER_M], "chase_origin": _pos_arr(origin), "target_pos": _pos_arr(goal)})
			_compensate(job, COMP_TARGET_GONE, "", true, "M_HOLD", "chase_limit_8m_stop_and_wait")
			return false
	# 步初始化：把移动交给 partner 自己的 _physics_process（M_FOLLOW 走 follow_target + KEEP_PX；其余走 _goal + stop_px）
	if not bool(job.get("step_inited", false)):
		job["step_inited"] = true
		job["step_started_ms"] = now
		job["sub"] = 0
		job["sub_phase"] = "action"
		job["sub_started_ms"] = now
		job["detour_used"] = 0
		job["detouring"] = false
		job["step_best"] = -1.0
		job["watch_last_ms"] = now
		if partner != null:
			if intent == "M_FOLLOW":
				partner.set_macro("M_FOLLOW")
			else:
				# WP9.5：执行器起非跟随宏（采集/攻击/回营/喂食）→ 清收紧标志（回松弛带）
				partner.set_follow_tight(false)
				partner.set_macro(intent, goal, true, keep_px)
				partner.macro_retarget(goal, keep_px)
		_trace(job, {"kind": "atom_begin", "idx": int(job.step_idx), "op": "move_to", "role": role, "target": target_id, "keep_m": snappedf(keep_px / EntityAPI.PX_PER_M, 0.01), "from": _pos_arr(partner.pos), "goal": _pos_arr(goal)})
	# 绕行中（借 M_RETURN 分支走侧向点；M_FOLLOW 分支忽略 _has_goal）：到点后恢复本宏移动
	if bool(job.get("detouring", false)):
		if now >= int(job.get("detour_until_ms", 0)):
			job["detouring"] = false
			if partner != null:
				if intent == "M_FOLLOW":
					partner.set_macro("M_FOLLOW")
				else:
					partner.set_macro(intent, goal, true, keep_px)
					partner.macro_retarget(goal, keep_px)
			job["step_best"] = -1.0
			job["watch_last_ms"] = now
			_trace(job, {"kind": "detour_end", "pos": _pos_arr(partner.pos), "dist_m": snappedf(partner.pos.distance_to(goal) / EntityAPI.PX_PER_M, 0.01)})
		return false
	var dist := partner.pos.distance_to(goal)
	# WP9.5：松弛态 M_FOLLOW（未收紧且无事件 keep_override）以 follow_band.free_radius_m（10 m）判到位 —— 带内原地不动不追
	var slack_in_band := false
	if intent == "M_FOLLOW" and partner != null and partner.is_slack_following():
		slack_in_band = dist <= partner.follow_free_radius_px()
	if dist <= keep_px + arrive_eps_px() or slack_in_band:
		_trace(job, {"kind": "atom_end", "idx": int(job.step_idx), "op": "move_to", "pos": _pos_arr(partner.pos), "dist_m": snappedf(dist / EntityAPI.PX_PER_M, 0.01), "elapsed_ms": now - int(job.get("step_started_ms", now)), "slack_in_band": slack_in_band})
		return true
	if intent != "M_FOLLOW" and partner != null:
		partner.macro_retarget(goal, keep_px)
	# 看门狗：距目标（扣 keep）连续 block_ms 无下降 → blocked
	var remain := dist - keep_px
	if float(job.get("step_best", -1.0)) < 0.0 or remain < float(job.step_best) - progress_eps_px():
		job["step_best"] = remain
		job["watch_last_ms"] = now
	if now - int(job.get("watch_last_ms", now)) >= block_ms():
		_on_blocked(job, now)
	return false

func _on_blocked(job: Dictionary, now: int) -> void:
	var intent := String(job.intent)
	job["blocked_episodes"] = int(job.get("blocked_episodes", 0)) + 1
	_trace(job, {"kind": "blocked", "stuck_ms": block_ms(), "episode": int(job.blocked_episodes), "pos": _pos_arr(partner.pos), "goal": _pos_arr(job.goal), "dist_m": snappedf(partner.pos.distance_to(job.goal) / EntityAPI.PX_PER_M, 0.01)})
	match intent:
		"M_FOLLOW":
			if int(job.get("detour_used", 0)) < 1 and "M_RETURN" in _defs and _first_move_op("M_RETURN") == "move_to":
				_start_detour(job, now)
				return
			# 绕行一次后仍失败 → speak_pool(stuck)，继续尝试（技能库 SK-01）；第 3 次由 _compensate 统一熔断
			_compensate(job, COMP_STUCK, "stuck", false, "", "blocked_after_detour")
			job["detour_used"] = 0
			job["step_best"] = -1.0
			job["watch_last_ms"] = now
		"M_GATHER":
			_compensate(job, COMP_NO_TARGET, "no_target", true, "M_FOLLOW", "node_unreachable")
		"M_ATTACK":
			_compensate(job, COMP_TARGET_GONE, "", true, "M_HOLD", "threat_unreachable_stop_and_wait")
		"M_RETURN":
			_compensate(job, COMP_UNREACHABLE, "no_target", true, "M_HOLD", "path_unreachable_reason_and_hold")
		"M_FEED":
			_compensate(job, COMP_UNREACHABLE, "no_target", true, "M_HOLD", "player_unreachable")
		_:
			job["step_best"] = -1.0
			job["watch_last_ms"] = now

func _first_move_op(intent: String) -> String:
	var d: Dictionary = _defs.get(intent, {})
	for st in (d.get("steps", []) as Array):
		return String((st as Dictionary).get("op", ""))
	return ""

func _start_detour(job: Dictionary, now: int) -> void:
	var dir: Vector2 = (job.goal as Vector2) - partner.pos
	if dir.length() < 0.5:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var side := Vector2(-dir.y, dir.x)
	if bool(job.get("detour_flip", false)):
		side = -side
	job["detour_flip"] = not bool(job.get("detour_flip", false))
	var pt: Vector2 = partner.pos + (side * 0.85 + dir * 0.5).normalized() * detour_px()
	if api != null:
		pt = api.clamp_to_walkable(pt)
	job["detour_used"] = int(job.get("detour_used", 0)) + 1
	job["detouring"] = true
	job["detour_until_ms"] = now + detour_ms()
	job["detour_pt"] = pt
	if partner != null:
		# M_FOLLOW 的 _physics_process 忽略 _has_goal → 绕行借 M_RETURN 分支走 _goal
		partner.set_macro("M_RETURN", pt, true, 12.0)
		partner.macro_retarget(pt, 12.0)
	_trace(job, {"kind": "detour", "desc": "被卡 %d ms → 绕行一次（侧向 %.0f px / %d ms，借 M_RETURN 目标点分支）" % [block_ms(), detour_px(), detour_ms()], "from": _pos_arr(partner.pos), "to": _pos_arr(pt)})

# ================================================================== 原子步：wait / face_player / steady_wait

func _step_wait(job: Dictionary, st: Dictionary, now: int) -> bool:
	var dur := int(st.get("dur_ms", 0))
	if not bool(job.get("step_inited", false)):
		job["step_inited"] = true
		job["step_started_ms"] = now
		_trace(job, {"kind": "atom_begin", "idx": int(job.step_idx), "op": String(st.get("op", "wait")), "dur_ms": dur})
	if now - int(job.get("step_started_ms", now)) >= dur:
		_trace(job, {"kind": "atom_end", "idx": int(job.step_idx), "op": String(st.get("op", "wait")), "waited_ms": now - int(job.get("step_started_ms", now))})
		return true
	return false

func _step_face_player(job: Dictionary, now: int) -> bool:
	if player != null and is_instance_valid(player) and partner != null:
		var d := player.pos - partner.pos
		if d.length() > 0.5:
			partner.facing = d.normalized()
			partner.queue_redraw()
			var dot := partner.facing.normalized().dot(d.normalized())
			job["last_face_dot"] = dot
			if int(job.get("cycle", 0)) <= 2:
				_trace(job, {"kind": "face_player", "dot": snappedf(dot, 0.001), "facing": _pos_arr(partner.facing), "elapsed_ms": now - int(job.get("step_started_ms", now))})
	return true

func _step_steady_wait(job: Dictionary, now: int) -> bool:
	if not bool(job.get("steady", false)):
		job["steady"] = true
		_trace(job, {"kind": "steady", "desc": "%s 末步 wait：到位后原地等待（稳态，无补偿，等新包）" % job.intent, "pos": _pos_arr(partner.pos)})
		_log_ok(job, now, "steady_wait")
	return false

# ================================================================== 原子步：interact ×2–3 → pickup

func _step_interact(job: Dictionary, st: Dictionary, now: int) -> bool:
	var node_id := String(job.get("entity_target", ""))
	var each_ms := int(st.get("each_ms", 800))
	var gap_ms := int(st.get("gap_ms", 200))
	if not bool(job.get("step_inited", false)):
		job["step_inited"] = true
		job["step_started_ms"] = now
		var ent: Entity = api.get_entity(node_id) if (api != null and node_id != "") else null
		if ent == null or not is_instance_valid(ent):
			_compensate(job, COMP_NO_TARGET, "no_target", true, "M_FOLLOW", "node_gone_before_interact")
			return false
		var rem := int(ent.get("remaining"))
		job["interact_n"] = clampi(rem, int(st.get("count_min", 2)), int(st.get("count_max", 3)))
		job["sub"] = 0
		job["sub_phase"] = "action"
		job["sub_started_ms"] = now
		_trace(job, {"kind": "atom_begin", "idx": int(job.step_idx), "op": "interact", "target": node_id, "n": int(job.interact_n), "node_remaining": rem, "each_ms": each_ms, "gap_ms": gap_ms})
	if String(job.get("sub_phase", "action")) == "action":
		if now - int(job.get("sub_started_ms", now)) >= each_ms:
			# WP6.5：采集体力消耗读 s0_status.json::stamina.cost_points.gather（玩家输入层与搭子同一函数）
			var cr_g: Dictionary = _tbl().apply_stamina_cost(partner.state if partner != null else {}, "gather")
			if not bool(cr_g.get("ok", true)):
				_trace(job, {"kind": "stamina_blocked", "action": "gather", "cost": float(cr_g.get("cost", 0.0)), "stamina_after": float(cr_g.get("stamina_after", 0.0)), "feedback": String(cr_g.get("feedback", ""))})
				_compensate(job, COMP_NO_STAMINA, "", true, "M_HOLD", "stamina_blocked_gather")
				return false
			# WP9 批 1 · F-14：搭子采集与玩家同一产出函数（by="partner"，同源入包 → 同一 bag）
			var res: Dictionary = world.apply_interact(node_id, 1, "partner")
			job["sub"] = int(job.get("sub", 0)) + 1
			if not bool(res.get("ok", false)):
				_trace(job, {"kind": "interact", "idx": int(job.sub), "ok": false, "text": String(res.get("text", ""))})
				if bool(res.get("bag_full", false)):
					_compensate(job, COMP_NO_TARGET, "", true, "M_HOLD", "bag_full")
				else:
					_compensate(job, COMP_NO_TARGET, "no_target", true, "M_FOLLOW", "node_gone_mid_interact")
				return false
			var ent2: Entity = api.get_entity(node_id)
			var rem2 := int(ent2.get("remaining")) if (ent2 != null and is_instance_valid(ent2)) else 0
			_trace(job, {"kind": "interact", "idx": int(job.sub), "of": int(job.interact_n), "ok": true, "depleted": bool(res.get("depleted", false)), "remaining_after": rem2, "text": String(res.get("text", ""))})
			if bool(res.get("depleted", false)):
				_trace(job, {"kind": "atom_end", "idx": int(job.step_idx), "op": "interact", "done": int(job.sub), "depleted": true})
				return true
			job["sub_phase"] = "gap"
			job["sub_started_ms"] = now
		return false
	if now - int(job.get("sub_started_ms", now)) >= gap_ms:
		if int(job.get("sub", 0)) >= int(job.get("interact_n", 0)):
			_trace(job, {"kind": "atom_end", "idx": int(job.step_idx), "op": "interact", "done": int(job.sub)})
			return true
		job["sub_phase"] = "action"
		job["sub_started_ms"] = now
	return false

func _step_pickup(job: Dictionary, _st: Dictionary, _now: int) -> bool:
	var rad_m := pickup_radius_m()
	_trace(job, {"kind": "atom_begin", "idx": int(job.step_idx), "op": "pickup", "radius_m": rad_m, "pos": _pos_arr(partner.pos)})
	var rad_px := rad_m * EntityAPI.PX_PER_M
	var best: Entity = null
	var best_d := INF
	if api != null and partner != null:
		for e in api.all():
			if e == null or not is_instance_valid(e) or e.entity_kind != "item":
				continue
			var d := e.pos.distance_to(partner.pos)
			if d <= rad_px and d < best_d:
				best = e
				best_d = d
	if best == null:
		_trace(job, {"kind": "pickup", "ok": false, "note": "%.1f m 内无可拾取掉落物（S0 世界层采集不产掉落；非失败，拾取步照常结束）" % rad_m})
		_trace(job, {"kind": "atom_end", "idx": int(job.step_idx), "op": "pickup", "done": false})
		return true
	var res: Dictionary = world.apply_pickup(best.id)
	_trace(job, {"kind": "pickup", "ok": bool(res.get("ok", false)), "item": best.id, "dist_m": snappedf(best_d / EntityAPI.PX_PER_M, 0.01), "bag_after": (world.bag as Dictionary).duplicate(true), "text": String(res.get("text", ""))})
	_trace(job, {"kind": "atom_end", "idx": int(job.step_idx), "op": "pickup", "done": bool(res.get("ok", false))})
	return true

# ================================================================== 原子步：attack ×N

func _step_attack(job: Dictionary, st: Dictionary, now: int) -> bool:
	var threat_id := String(job.get("entity_target", ""))
	var each_ms := int(st.get("each_ms", 900))
	var ent: Entity = api.get_entity(threat_id) if (api != null and threat_id != "") else null
	if ent == null or not is_instance_valid(ent):
		_compensate(job, COMP_TARGET_GONE, "", true, "M_HOLD", "target_gone_before_attack")
		return false
	if not bool(job.get("step_inited", false)):
		job["step_inited"] = true
		job["step_started_ms"] = now
		job["sub"] = 0
		job["sub_started_ms"] = now
		_trace(job, {"kind": "atom_begin", "idx": int(job.step_idx), "op": "attack", "target": threat_id, "each_ms": each_ms, "hp": float(ent.get("hp")), "dist_m": snappedf(partner.pos.distance_to(ent.pos) / EntityAPI.PX_PER_M, 0.01)})
	if now - int(job.get("sub_started_ms", now)) >= each_ms:
		# WP6.5：攻击体力消耗读 s0_status.json::stamina.cost_points.attack；伤害读 s0_threat.json::threat.partner_attack_damage
		var cr_a: Dictionary = _tbl().apply_stamina_cost(partner.state if partner != null else {}, "attack")
		if not bool(cr_a.get("ok", true)):
			_trace(job, {"kind": "stamina_blocked", "action": "attack", "cost": float(cr_a.get("cost", 0.0)), "stamina_after": float(cr_a.get("stamina_after", 0.0)), "feedback": String(cr_a.get("feedback", ""))})
			_compensate(job, COMP_NO_STAMINA, "", true, "M_HOLD", "stamina_blocked_attack")
			return false
		var res: Dictionary = world.apply_attack(threat_id, _tbl().partner_attack_damage())
		job["sub"] = int(job.get("sub", 0)) + 1
		if not bool(res.get("ok", false)):
			_trace(job, {"kind": "attack", "idx": int(job.sub), "ok": false, "text": String(res.get("text", ""))})
			_compensate(job, COMP_TARGET_GONE, "", true, "M_HOLD", "target_gone_mid_attack")
			return false
		var ent2: Entity = api.get_entity(threat_id)
		var hp2 := float(ent2.get("hp")) if (ent2 != null and is_instance_valid(ent2)) else 0.0
		_trace(job, {"kind": "attack", "idx": int(job.sub), "ok": true, "depleted": bool(res.get("depleted", false)), "hp_after": hp2, "text": String(res.get("text", ""))})
		if bool(res.get("depleted", false)):
			_trace(job, {"kind": "atom_end", "idx": int(job.step_idx), "op": "attack", "done": int(job.sub), "kill": true})
			return true
		if int(job.sub) >= max_attacks():
			_trace(job, {"kind": "atom_end", "idx": int(job.step_idx), "op": "attack", "done": int(job.sub), "kill": false, "note": "达到 %d 刀上限仍未击杀（attack xN：N=至目标 hp≤0 或脱离）" % max_attacks()})
			return true
		job["sub_started_ms"] = now
	return false

# ================================================================== 原子步：interact(food)

func _step_feed(job: Dictionary, _st: Dictionary, now: int) -> bool:
	var feed_dur := feed_ms()
	var fkey := food_key()
	if not bool(job.get("step_inited", false)):
		job["step_inited"] = true
		job["step_started_ms"] = now
		if not _has_food():
			_compensate(job, COMP_NO_FOOD, "no_food", true, "M_HOLD", "no_food_at_feed")
			return false
		_trace(job, {"kind": "atom_begin", "idx": int(job.step_idx), "op": "feed", "dur_ms": feed_dur, "bag_berry": int(world.bag.get(fkey, 0)), "player_hunger": float(player.state.get("hunger", 0.0))})
	if now - int(job.get("step_started_ms", now)) >= feed_dur:
		# WP6.5：投喂/自吃同一函数同一表（GameTables.eat_food → s0_items.json::items.berry.use_effect.hunger=15，缺字段回退 FEED_HUNGER_GAIN）
		var eat_res: Dictionary = _tbl().eat_food(player.state, world.bag, fkey)
		if not bool(eat_res.get("ok", false)):
			_compensate(job, COMP_NO_FOOD, "no_food", true, "M_HOLD", "no_food_at_feed")
			return false
		_trace(job, {"kind": "feed", "ok": true, "bag_berry_before": int(eat_res.get("bag_after", 0)) + 1, "bag_berry_after": int(eat_res.get("bag_after", 0)), "hunger_before": float(eat_res.get("hunger_before", 0.0)), "hunger_after": float(eat_res.get("hunger_after", 0.0)), "gain": float(eat_res.get("gain", 0.0))})
		_trace(job, {"kind": "atom_end", "idx": int(job.step_idx), "op": "feed"})
		return true
	return false

# ================================================================== 补偿 / 终态 / 日志

func _compensate(job: Dictionary, code: String, scene: String, ends_job: bool, after_macro: String, tag: String) -> void:
	if bool(job.get("ended", false)):
		return
	var now := Time.get_ticks_msec()
	var intent := String(job.intent)
	var elapsed := now - int(job.started_ms)
	var sentence := ""
	if scene != "":
		sentence = _speak(scene)
		(job["spoken"] as Array).append({"scene": scene, "text": sentence})
	# WP9 批 3 · S0-09「干不了给原因」：力竭/体力阻挡拒单时给可见原因文本（event_v0.json::fallback.exhausted_text，工程自持）
	if sentence == "" and code == COMP_NO_STAMINA:
		sentence = String(_evt_fallback.get("exhausted_text", ""))
		if sentence != "":
			(job["spoken"] as Array).append({"scene": "stamina_exhausted", "text": sentence})
			if partner != null and is_instance_valid(partner):
				partner.set_bubble(sentence, 1800, "stamina_exhausted")
	var n := int(_no_progress.get(intent, 0)) + 1
	_no_progress[intent] = n
	var rec := {"ts": FrameworkLogWriter.now_iso8601(), "t_ms": now, "job_seq": int(job.seq), "intent": intent, "code": code, "tag": tag, "scene": scene, "sentence": sentence, "no_progress_n": n, "elapsed_ms": elapsed, "after_macro": after_macro, "ends_job": ends_job}
	compensation_log.append(rec)
	(job["compensations"] as Array).append(rec.duplicate(true))
	if log_writer != null and is_instance_valid(log_writer):
		log_writer.write_row("fallback", "partner", code, "macro", 0, 0, elapsed, "reject")
	fallback_rows.append({"ts": String(rec["ts"]), "evt": "fallback", "actor": "partner", "target": code, "src": "macro", "tok_in": 0, "tok_out": 0, "lat_ms": elapsed, "result": "reject", "tag": tag, "scene": scene, "sentence": sentence})
	_trace(job, {"kind": "compensation", "code": code, "tag": tag, "scene": scene, "sentence": sentence, "no_progress_n": n, "ends_job": ends_job})
	compensated.emit(job, code, scene)
	# D7：同宏连续 N 次无进展 → 强制中断 + 兜底 M_HOLD（N ← s0_exec_rules.json::macro.no_progress_limit=3）
	var npl := no_progress_limit()
	if n >= npl:
		_no_progress[intent] = 0
		_trace(job, {"kind": "no_progress_limit", "desc": "同宏连续 %d 次无进展（%s）→ 强制中断 + 兜底 M_HOLD" % [npl, intent]})
		_finish_job(job, "interrupt", "no_progress_limit:%s" % tag, "M_HOLD", now)
		return
	if ends_job:
		_finish_job(job, "interrupt", code, after_macro, now)

func _log_ok(job: Dictionary, now: int, how: String) -> void:
	if bool(job.get("logged_ok", false)):
		return
	var elapsed := now - int(job.get("started_ms", now))
	job["logged_ok"] = true
	job["result"] = "ok"
	job["reason"] = how
	_write_action_row(String(job.intent), elapsed, "ok", how, now, String(job.get("src", "macro")))
	_no_progress.clear()
	_trace(job, {"kind": "ok", "how": how, "elapsed_ms": elapsed})

func _finish_job(job: Dictionary, result: String, reason: String, after_macro: String, now: int) -> void:
	if bool(job.get("ended", false)):
		return
	var elapsed := now - int(job.get("started_ms", now))
	if not (result == "ok" and bool(job.get("logged_ok", false))):
		job["result"] = result
		job["reason"] = reason
		_write_action_row(String(job.intent), elapsed, result, reason, now, String(job.get("src", "macro")))
		if result == "ok":
			_no_progress.clear()
	job["ended"] = true
	job["ended_ms"] = now
	# WP9 批 2 · S0-09 代搬 −12/轮（s0_partner.partner.haul_cost_points_per_trip）：M_GATHER 作业 ok 收尾对搭子扣一次（enforce 关时不生效）
	if result == "ok" and String(job.get("intent", "")) == "M_GATHER" and not bool(job.get("haul_charged", false)) and partner != null and is_instance_valid(partner):
		job["haul_charged"] = true
		var hr: Dictionary = _tbl().apply_partner_haul_cost(partner.state)
		_trace(job, {"kind": "haul_cost", "ok": bool(hr.get("ok", false)), "cost": float(hr.get("cost", 0.0)), "stamina_before": float(hr.get("stamina_before", 0.0)), "stamina_after": float(hr.get("stamina_after", 0.0)), "enforced": bool(hr.get("enforced", false))})
	if after_macro != "":
		_partner_macro(after_macro)
	_trace(job, {"kind": "end", "result": String(job.get("result", result)), "reason": reason, "elapsed_ms": elapsed, "after_macro": after_macro})
	job_records.append(_job_record(job))
	_job = {}
	job_ended.emit(job)

func _after_ok_macro(intent: String) -> String:
	match intent:
		"M_GATHER", "M_ATTACK", "M_FEED":
			return "M_FOLLOW"
		_:
			return ""

func _partner_macro(name: String) -> void:
	if partner != null and is_instance_valid(partner):
		partner.set_macro(name)

func _write_action_row(intent: String, lat_ms: int, result: String, note: String, _now: int, src: String = "macro") -> void:
	if log_writer != null and is_instance_valid(log_writer):
		log_writer.write_row("action", "partner", intent, src, 0, 0, lat_ms, result)
	action_rows.append({"ts": FrameworkLogWriter.now_iso8601(), "evt": "action", "actor": "partner", "target": intent, "src": src, "tok_in": 0, "tok_out": 0, "lat_ms": lat_ms, "result": result, "note": note})

func _job_record(job: Dictionary) -> Dictionary:
	var ended := int(job.get("ended_ms", -1))
	return {
		"seq": int(job.seq), "intent": String(job.intent), "packet_seq": int(job.get("packet_seq", 0)),
		"src": String(job.get("src", "macro")),
		"result": String(job.get("result", "")), "reason": String(job.get("reason", "")),
		"accepted_ms": int(job.get("accepted_ms", 0)), "started_ms": int(job.get("started_ms", 0)), "ended_ms": ended,
		"elapsed_ms": (ended - int(job.get("started_ms", 0))) if ended >= 0 else -1,
		"steady": bool(job.get("steady", false)), "cycles": int(job.get("cycle", 0)),
		"compensations": (job.get("compensations", []) as Array).duplicate(true),
		"spoken": (job.get("spoken", []) as Array).duplicate(true),
		"trace": (job.get("trace", []) as Array).duplicate(true),
		"trace_omitted": int(job.get("trace_omitted", 0)),
	}

func _trace(job: Dictionary, ev: Dictionary) -> void:
	var now := Time.get_ticks_msec()
	ev["job_seq"] = int(job.get("seq", 0))
	ev["intent"] = String(job.get("intent", ""))
	ev["t_rel_ms"] = now - int(job.get("started_ms", now))
	ev["ts"] = FrameworkLogWriter.now_iso8601()
	var kind := String(ev.get("kind", ""))
	if bool(job.get("steady", false)) and int(job.get("cycle", 0)) > 2 and (kind == "atom_begin" or kind == "atom_end" or kind == "face_player"):
		job["trace_omitted"] = int(job.get("trace_omitted", 0)) + 1
		return
	(job["trace"] as Array).append(ev)
	trace_all.append(ev)

# ================================================================== speak_pool（文案只来自 pool_sentences.json）

func _speak(scene: String) -> String:
	var arr: Array = _pool.get(scene, [])
	if arr.is_empty():
		return ""
	var cur := int(_speak_cursor.get(scene, 0))
	var pick := ""
	for i in arr.size():
		var s := String(arr[(cur + i) % arr.size()])
		if not _recent_sentences.has(s):
			pick = s
			cur = (cur + i + 1) % arr.size()
			break
	if pick == "":
		pick = String(arr[cur % arr.size()])
		cur = (cur + 1) % arr.size()
	_speak_cursor[scene] = cur
	_recent_sentences.append(pick)
	while _recent_sentences.size() > _dedup_window:
		_recent_sentences.pop_front()
	spoken_log.append({"ts": FrameworkLogWriter.now_iso8601(), "scene": scene, "text": pick})
	spoke.emit(scene, pick)
	return pick

func _has_food() -> bool:
	return world != null and is_instance_valid(world) and int((world.bag as Dictionary).get(food_key(), 0)) >= 1

func _pending_macro_name_diff(intent: String) -> String:
	if gateway == null:
		return ""
	for e in gateway.pending:
		var ei := String(((e as Dictionary).get("packet", {}) as Dictionary).get("intent", ""))
		if _defs.has(ei) and ei != intent:
			return ei
	return ""

# ================================================================== 供证据/测试读取的快照

func active_job() -> Dictionary:
	return _job.duplicate(true)

func active_job_intent() -> String:
	return String(_job.get("intent", "")) if not _job.is_empty() else ""

## WP9.5：在跑作业的实体目标 id（M_ATTACK 判「锁定威胁存活」用）
func active_job_target() -> String:
	return String(_job.get("entity_target", "")) if not _job.is_empty() else ""

func is_idle() -> bool:
	return _job.is_empty()

## F-13 重开一局：作废在跑作业、清流水/队列/去抖，回开档（搭子 M_FOLLOW 由 DeathManager 设）
func reset_for_new_game() -> void:
	_job = {}
	_job_seq = 0
	_no_progress.clear()
	_recent_sentences.clear()
	_speak_cursor.clear()
	job_records.clear()
	trace_all.clear()
	superseded_log.clear()
	compensation_log.clear()
	spoken_log.clear()
	action_rows.clear()
	fallback_rows.clear()
	preempt_log.clear()
	direct_log.clear()
	direct_seq = 0
	executed_total = 0

func no_progress_snapshot() -> Dictionary:
	return _no_progress.duplicate(true)

func macro_names() -> Array:
	return _def_order.duplicate()

func macro_steps(intent: String) -> Array:
	return (_defs.get(intent, {}) as Dictionary).get("steps", []).duplicate(true)

## S1 RC2：说明性宏名单（macros.json 里 atoms 非 atom 文法、真执行不在 MacroRunner 的宏，如 M_REPAIR）
func descriptive_macro_names() -> Array:
	return descriptive_macros.duplicate()

func snapshot() -> Dictionary:
	return {
		"enabled": enabled, "parse_errors": parse_errors.duplicate(),
		"descriptive_macros": descriptive_macros.duplicate(),
		"executed_total": executed_total, "active_intent": active_job_intent(), "active_job": active_job(),
		"no_progress": _no_progress.duplicate(), "job_records": job_records.duplicate(true),
		"superseded_log": superseded_log.duplicate(true), "compensation_log": compensation_log.duplicate(true),
		"spoken_log": spoken_log.duplicate(true), "action_rows": action_rows.duplicate(true), "fallback_rows": fallback_rows.duplicate(true),
		"direct_log": direct_log.duplicate(true),
		"pending_left": (gateway.pending.size() if gateway != null else -1),
	}

static func _pos_arr(v: Vector2) -> Array:
	return [snappedf(v.x, 0.1), snappedf(v.y, 0.1)]