extends SceneTree
## S1-D 事件总线 v1 + mood 表情防乱切 纯逻辑测试（LAW-1202 S1-D）
## 运行：Godot --headless --path project/godot --script res://tests/s1_mood_bus_test.gd -- --evidence=<dir>
## 覆盖：读表（events_v1 7 键 priority / announce_ms / mood 6 枚举 1:1）、同事件冷却、每夜 1 次、
##       优先级仲裁（不叠麦 / 抢占 / 不延长）、文案回退、mood 防乱切（≥2 s / 同表情不连播 / 危机>日常）。
## 两个模块为纯逻辑 RefCounted，不需要 main 场景；表走 GameTables.get_shared()。

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

var tbl: GameTables = null

const BUS_SCRIPT := "res://systems/event_bus_v1.gd"
const MOOD_SCRIPT := "res://systems/mood_fx.gd"

const EXPECTED_PRIORITY: Dictionary = {
	"boss_enter_circle": 1,
	"raid_incoming": 2,
	"base_damaged": 3,
	"hurt": 4,
	"hp_low": 4,
	"bag_full": 5,
	"durability_low": 6,
}

const EXPECTED_ART: Dictionary = {
	"calm": "mood_neutral",
	"alert": "mood_scared",
	"happy": "mood_happy",
	"sad": "mood_sad",
	"tired": "mood_sleepy",
	"hurt": "mood_angry",
}

const EXPECTED_PRIO: Dictionary = {"hurt": 4, "alert": 3, "sad": 3, "happy": 2, "tired": 1, "calm": 0}

func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for i in args.size():
		var a: String = String(args[i])
		if a == "--evidence" or a == "--evidence=":
			if i + 1 < args.size():
				ev_dir = String(args[i + 1])
		elif a.begins_with("--evidence="):
			ev_dir = a.substr("--evidence=".length())
	call_deferred("_run")

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("s1_mood_bus_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _new_bus() -> Variant:
	var b: Variant = load(BUS_SCRIPT).new()
	b.configure(tbl)
	return b

func _new_fx() -> Variant:
	var m: Variant = load(MOOD_SCRIPT).new()
	m.configure(tbl)
	return m

func _run() -> void:
	print("== S1-D mood bus test ==")
	tbl = GameTables.get_shared()

	# ============================================================ A. 读表
	print("-- A. 读表（events_v1 / bus / mood）")
	var ev_a: Dictionary = {}
	var ev_cfg: Dictionary = tbl.events_v1()
	check(ev_cfg.size() == 7, "A1 events_v1 恰 7 键（%d）" % ev_cfg.size())

	var pri_ok: bool = true
	for evt in EXPECTED_PRIORITY.keys():
		if tbl.events_v1_priority(String(evt)) != int(EXPECTED_PRIORITY[evt]):
			pri_ok = false
	check(pri_ok, "A2 priority == 1/2/3/4/4/5/6：boss_enter_circle=1 raid_incoming=2 base_damaged=3 hurt=4 hp_low=4 bag_full=5 durability_low=6")

	var order_ok: bool = tbl.events_v1_priority("boss_enter_circle") < tbl.events_v1_priority("raid_incoming") \
		and tbl.events_v1_priority("raid_incoming") < tbl.events_v1_priority("base_damaged") \
		and tbl.events_v1_priority("base_damaged") < tbl.events_v1_priority("hurt") \
		and tbl.events_v1_priority("hurt") == tbl.events_v1_priority("hp_low") \
		and tbl.events_v1_priority("hp_low") < tbl.events_v1_priority("bag_full") \
		and tbl.events_v1_priority("bag_full") < tbl.events_v1_priority("durability_low")
	check(order_ok, "A3 序链：boss > raid > base > hurt=hp_low > bag_full > durability_low（小=高）")

	check(is_equal_approx(tbl.s1b_num("bus", "announce_ms", 3000.0), 3000.0), "A4 bus.announce_ms = 3000 ms")
	check(tbl.events_v1_priority("no_such_event") == 99, "A5 未知 evt → priority 99（可接受，最低）")
	check(is_equal_approx(tbl.mood_min_display_s(), 2.0), "A6 mood.min_display_s = 2.0 s")

	var mood_prio_ok: bool = true
	for m in EXPECTED_PRIO.keys():
		if tbl.mood_priority(String(m)) != int(EXPECTED_PRIO[m]):
			mood_prio_ok = false
	check(mood_prio_ok, "A7 mood.priority：hurt 4 / alert 3 / sad 3 / happy 2 / tired 1 / calm 0")
	ev_a["events_v1"] = ev_cfg
	ev_a["announce_ms"] = tbl.s1b_num("bus", "announce_ms", 3000.0)
	ev["A"] = ev_a

	# ============================================================ B. 同事件冷却
	print("-- B. 同事件冷却 + 每夜 1 次")
	var ev_b: Dictionary = {}

	# B1 base_damaged 60 s
	var b1: Variant = _new_bus()
	var r1: Dictionary = b1.trigger("base_damaged", 0)
	var r2: Dictionary = b1.trigger("base_damaged", 59000)
	var r3: Dictionary = b1.trigger("base_damaged", 60000)
	check(bool(r1.get("accepted", false)), "B1a base_damaged @0 accept")
	check(not bool(r2.get("accepted", true)) and String(r2.get("reason", "")) == "cooldown", "B1b base_damaged @59000 reject cooldown（60 s 窗内）")
	check(bool(r3.get("accepted", false)), "B1c base_damaged @60000 accept（冷却到期）")
	ev_b["base_damaged"] = [r1, r2, r3]

	# B2 bag_full 30 s
	var b2: Variant = _new_bus()
	var g1: Dictionary = b2.trigger("bag_full", 0)
	var g2: Dictionary = b2.trigger("bag_full", 29999)
	var g3: Dictionary = b2.trigger("bag_full", 30000)
	check(bool(g1.get("accepted", false)), "B2a bag_full @0 accept")
	check(not bool(g2.get("accepted", true)) and String(g2.get("reason", "")) == "cooldown", "B2b bag_full @29999 reject cooldown（30 s 窗内）")
	check(bool(g3.get("accepted", false)), "B2c bag_full @30000 accept（冷却到期）")
	ev_b["bag_full"] = [g1, g2, g3]

	# B3 durability_low 60 s
	var b3: Variant = _new_bus()
	var d1: Dictionary = b3.trigger("durability_low", 0)
	var d2: Dictionary = b3.trigger("durability_low", 59999)
	var d3: Dictionary = b3.trigger("durability_low", 60000)
	check(bool(d1.get("accepted", false)), "B3a durability_low @0 accept")
	check(not bool(d2.get("accepted", true)) and String(d2.get("reason", "")) == "cooldown", "B3b durability_low @59999 reject cooldown（60 s 窗内）")
	check(bool(d3.get("accepted", false)), "B3c durability_low @60000 accept（冷却到期）")
	ev_b["durability_low"] = [d1, d2, d3]

	# B4 raid_incoming 每夜 1 次
	var b4: Variant = _new_bus()
	var n1: Dictionary = b4.trigger("raid_incoming", 0)
	var n2: Dictionary = b4.trigger("raid_incoming", 5000)
	b4.set_day(2)
	var n3: Dictionary = b4.trigger("raid_incoming", 10000)
	check(bool(n1.get("accepted", false)), "B4a raid_incoming day1 @0 accept")
	check(not bool(n2.get("accepted", true)) and String(n2.get("reason", "")) == "cooldown", "B4b raid_incoming 同日第二次 reject cooldown（每夜 1 次）")
	check(bool(n3.get("accepted", false)), "B4c set_day(2) 后 raid_incoming 可再 accept")
	ev_b["raid_incoming"] = [n1, n2, n3]
	ev["B"] = ev_b

	# ============================================================ C. 仲裁（G1-5 并发不叠麦）
	print("-- C. 优先级仲裁：不叠麦 / 抢占 / 不延长")
	var ev_c: Dictionary = {}
	var bus: Variant = _new_bus()
	var trace: Array = []

	var c0: Dictionary = bus.trigger("raid_incoming", 0)
	trace.append(c0)
	check(bool(c0.get("accepted", false)), "C1 t=0 raid_incoming accept")
	check(bus.busy(0), "C2 t=0 播报在场 busy()=true")

	var c1: Dictionary = bus.trigger("base_damaged", 500)
	var c2: Dictionary = bus.trigger("hurt", 500)
	var c3: Dictionary = bus.trigger("bag_full", 500)
	trace.append(c1); trace.append(c2); trace.append(c3)
	check(not bool(c1.get("accepted", true)) and String(c1.get("reason", "")) == "lower_priority" and String(c1.get("preempted", "")) == "", "C3 t=500 base_damaged suppress lower_priority（winner=raid_incoming）")
	check(not bool(c2.get("accepted", true)) and String(c2.get("reason", "")) == "lower_priority", "C4 t=500 hurt suppress lower_priority（winner=raid_incoming）")
	check(not bool(c3.get("accepted", true)) and String(c3.get("reason", "")) == "lower_priority", "C5 t=500 bag_full suppress lower_priority（winner=raid_incoming）")
	var act500: Dictionary = bus.active(500)
	check(String(act500.get("evt", "")) == "raid_incoming", "C6 t=500 在场仍是 raid_incoming（未被替换/延长）")

	var c4: Dictionary = bus.trigger("boss_enter_circle", 1000)
	trace.append(c4)
	check(bool(c4.get("accepted", false)) and String(c4.get("preempted", "")) == "raid_incoming", "C7 t=1000 boss_enter_circle 抢占 accept，preempted=raid_incoming")

	var c5: Dictionary = bus.trigger("raid_incoming", 1500)
	trace.append(c5)
	check(not bool(c5.get("accepted", true)), "C8 t=1500 raid_incoming reject（在场 boss + 每夜 1 次）")
	var act1500: Dictionary = bus.active(1500)
	check(String(act1500.get("evt", "")) == "boss_enter_circle", "C9 t=1500 在场仍是 boss_enter_circle")

	var c6: Dictionary = bus.trigger("base_damaged", 4000)
	trace.append(c6)
	check(bool(c6.get("accepted", false)), "C10 t=4000（announce 3000 过期）base_damaged accept")

	var c7: Dictionary = bus.trigger("hurt", 4100)
	trace.append(c7)
	check(not bool(c7.get("accepted", true)) and String(c7.get("reason", "")) == "lower_priority", "C11 t=4100 hurt suppress lower_priority（在场 base_damaged）")

	var c8: Dictionary = bus.trigger("hurt", 7000)
	trace.append(c8)
	check(bool(c8.get("accepted", false)), "C12 t=7000 hurt accept（base 播报已过期）")

	# 不叠麦：任意时刻在场 ≤1 条
	var state: Dictionary = bus.get_state()
	var no_stack: bool = true
	for t in [0, 500, 1000, 1500, 4000, 4100, 7000]:
		if bus.busy(t) and bus.active(t).is_empty():
			no_stack = false
	check(no_stack, "C13 全程 busy() ⇒ active() 非空，任意时刻在场播报 ≤1 条（不叠麦）")

	var accepts: int = int(state.get("accepts", -1))
	var suppresses: int = int(state.get("suppresses", -1))
	var preempts: int = int(state.get("preempts", -1))
	var log_count: int = int(state.get("log_count", -1))
	check(accepts == 4 and suppresses == 5 and preempts == 1 and log_count == 10, "C14 统计一致：accepts=4 suppresses=5 preempts=1 log_count=10（实测 a=%d s=%d p=%d log=%d）" % [accepts, suppresses, preempts, log_count])
	ev_c["trace"] = trace
	ev_c["state"] = state
	ev["C"] = ev_c

	# ============================================================ D. 文案
	print("-- D. 文案回退")
	var d_bus: Variant = _new_bus()
	var txt_payload: String = d_bus.text_of("hurt", {"text": "payload 自定义文案"})
	var txt_table: String = d_bus.text_of("raid_incoming")
	var txt_unknown: String = d_bus.text_of("no_such_event")
	check(txt_payload == "payload 自定义文案", "D1 payload.text 非空优先于表文案")
	check(txt_table == "夜袭预警！", "D2 表文案 bus.texts[raid_incoming] 命中")
	check(txt_unknown == "no_such_event", "D3 未知 evt → 回退 evt 名")
	ev["D"] = {"payload": txt_payload, "table": txt_table, "unknown": txt_unknown}

	# ============================================================ E. mood 映射 1:1
	print("-- E. mood 6 枚举 ↔ 美术 1:1 / sfx")
	var ev_e: Dictionary = {}
	var art_map: Dictionary = {}
	var art_distinct: Dictionary = {}
	var reverse_ok: bool = true
	var sfx_ok: bool = true
	for m in EXPECTED_ART.keys():
		var m_s: String = String(m)
		var art: String = tbl.mood_art(m_s)
		var sfx: String = tbl.mood_sfx(m_s)
		art_map[m_s] = art
		art_distinct[art] = true
		if art != String(EXPECTED_ART[m]):
			reverse_ok = false
		if sfx == "":
			sfx_ok = false
	check(reverse_ok, "E1 1:1 映射：calm→neutral alert→scared happy→happy sad→sad tired→sleepy hurt→angry")
	check(art_distinct.size() == 6, "E2 6 张 art 互不相同（%d 个唯一）" % art_distinct.size())
	check(sfx_ok, "E3 6 个 sfx 非空 6/6")

	var fx0: Variant = _new_fx()
	var rev_ok: bool = true
	for art in art_distinct.keys():
		if String(fx0.mood_for_art(String(art))) == "":
			rev_ok = false
	check(rev_ok, "E4 mood_for_art 反查 6/6 全部命中")
	ev_e["art_by_mood"] = art_map
	ev_e["art_reverse"] = fx0.art_by_mood()
	ev["E"] = ev_e

	# ============================================================ F. mood 防乱切
	print("-- F. 防乱切：≥2 s / 同表情不连播 / 危机>日常")
	var ev_f: Dictionary = {}
	var fx: Variant = _new_fx()
	var m_trace: Array = []

	var f0: Dictionary = fx.request_mood("calm", 0)
	m_trace.append(f0)
	check(bool(f0.get("accepted", false)), "F1 初始 calm @0 accept")

	var f1: Dictionary = fx.request_mood("happy", 1000)
	m_trace.append(f1)
	check(not bool(f1.get("accepted", true)) and String(f1.get("reason", "")) == "min_display", "F2 1 s 后 happy reject min_display（未到 2 s）")

	var f2: Dictionary = fx.request_mood("happy", 2001)
	m_trace.append(f2)
	check(bool(f2.get("accepted", false)), "F3 2.001 s 后 happy accept")

	var f3: Dictionary = fx.request_mood("happy", 2001)
	m_trace.append(f3)
	check(not bool(f3.get("accepted", true)) and String(f3.get("reason", "")) == "same_no_replay", "F4 happy 立刻再请求 reject same_no_replay（同表情不连播）")

	var f4: Dictionary = fx.request_mood("alert", 2500)
	m_trace.append(f4)
	check(bool(f4.get("accepted", false)) and String(f4.get("reason", "")) == "preempt" and String(f4.get("preempted", "")) == "happy", "F5 2.5 s alert（危机）抢占 happy（日常）accept，preempted=happy")

	var f5: Dictionary = fx.request_mood("calm", 3500)
	m_trace.append(f5)
	check(not bool(f5.get("accepted", true)) and String(f5.get("reason", "")) == "min_display", "F6 alert 后 1 s calm（日常）reject min_display（危机窗口内不被日常打断）")

	var f6: Dictionary = fx.request_mood("calm", 4500)
	m_trace.append(f6)
	check(bool(f6.get("accepted", false)), "F7 2 s 后 calm accept")

	var f7: Dictionary = fx.request_mood("tired", 6500)
	m_trace.append(f7)
	check(bool(f7.get("accepted", false)), "F8 tired @6500 accept（日常切换，窗口已过）")

	var f8: Dictionary = fx.request_mood("hurt", 7000)
	m_trace.append(f8)
	check(bool(f8.get("accepted", false)) and String(f8.get("reason", "")) == "preempt" and String(f8.get("preempted", "")) == "tired", "F9 hurt（危机）抢占 tired（日常）accept，preempted=tired")

	var m_state: Dictionary = fx.get_state()
	check(String(m_state.get("mood", "")) == "hurt" and String(m_state.get("art", "")) == "mood_angry" and int(m_state.get("priority", -1)) == 4, "F10 终态：hurt / mood_angry / priority 4")

	var m_accept: int = 0
	var m_suppress: int = 0
	for e in fx.log_arr:
		var op: String = String((e as Dictionary).get("op", ""))
		if op == "mood":
			m_accept += 1
		elif op == "suppress":
			m_suppress += 1
	check(m_accept == 6 and m_suppress == 3, "F11 mood 日志计数：mood=6 suppress=3（实测 m=%d s=%d）" % [m_accept, m_suppress])
	ev_f["trace"] = m_trace
	ev_f["state"] = m_state
	ev["F"] = ev_f

	# ============================================================ 写证据
	ev["meta"] = {"test": "s1_mood_bus_test", "task": "S1-D 事件总线 v1 + mood 防乱切", "passed": passes, "failed": fails.size(), "fails": fails, "date": "2026-12-23"}
	_write_ev()
	print("== S1-D MOOD BUS TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	for f in fails:
		print("   FAILED: " + f)
	quit(0 if fails.is_empty() else 1)
