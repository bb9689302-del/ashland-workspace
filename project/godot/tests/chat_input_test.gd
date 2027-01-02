extends SceneTree
## S1-A D13b · 聊天输入窗 + 历史面板（LAW-1502 S1-A #6 / A-069-GLM §6）离线确定性测试（headless，无 llama-server；manual_submit=true）
## 运行：Godot --headless --path project/godot --script res://tests/chat_input_test.gd -- --evidence=<dir> --manual_submit=true --log-file=<dir>/godot.log
## 口径（A-069-GLM §6）：
##   Enter 开关同键（关闭态开；开启态有字=提交不关窗；开启态空串=关窗）/ Esc 关；
##   历史面板最近 history_max 条玩家/搭子分色气泡，关窗保留、clear_history() 清空；面板内容不进 dialogue_ctx / prompt；
##   等待态 waiting_text + 既有 ack 机制；回复高亮最新搭子气泡；超时灰字 timeout_text（接 aliveness 现成 deadline，不自建计时）；
##   双击历史条目=复制进输入框不发送；D13a 保留：50 字截断提示「最多 50 字」/ 死亡态拒开 / 提交唯一入口 aliveness.say_player / 懒建 / 输入态挂起。
## 手法：widget 输入经 Input.parse_input_event（与真实键鼠同一通路）；模型由测试扮演（读 submitted_log[-1].meta → deliver_model_output / _timeout_round）。

const ROW_KEYS: Array = ["ts", "tick", "stage", "evt", "actor", "target", "src", "tok_in", "tok_out", "lat_ms", "result"]

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

var main: Node = null
var gw: ModelGateway = null
var alive: Aliveness = null
var dctx: DialogueContext = null
var partner: PartnerEntity = null
var player: PlayerEntity = null
var ev0: EventV0 = null
var fb_pool: FallbackPool = null
var runner: MacroRunner = null
var lw: FrameworkLogWriter = null
var input_layer: InputMapLayer = null
var chat_ui: ChatInputUi = null
var death: DeathManager = null
var log_path: String = ""
var log_before: int = 0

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

func wait_ms(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await physics_frame

func _wait_until(pred: Callable, timeout_ms: int) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		if pred.call():
			return true
		await process_frame
	return pred.call()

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

# ---------------------------------------------------------------- 输入注入（与 wp1 同口径）

func key_down(k: int, pressed: bool) -> void:
	var evk := InputEventKey.new()
	evk.physical_keycode = k
	evk.keycode = k
	evk.pressed = pressed
	Input.parse_input_event(evk)
	Input.flush_buffered_events()

func key_tap(k: int) -> void:
	key_down(k, true)
	key_down(k, false)

func type_char(ch: String) -> void:
	var u := ch.unicode_at(0)
	for pressed in [true, false]:
		var evk := InputEventKey.new()
		evk.keycode = KEY_NONE
		evk.physical_keycode = KEY_NONE
		evk.unicode = u if pressed else 0
		evk.pressed = pressed
		Input.parse_input_event(evk)
		Input.flush_buffered_events()

func win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

func mouse_move(p: Vector2, shift: bool = false) -> void:
	var m := InputEventMouseMotion.new()
	m.position = win(p)
	m.global_position = win(p)
	m.shift_pressed = shift
	Input.parse_input_event(m)
	Input.flush_buffered_events()

func mouse_click(p: Vector2, btn: int = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	mouse_move(p, shift)
	var b := InputEventMouseButton.new()
	b.position = win(p)
	b.global_position = win(p)
	b.button_index = btn
	b.pressed = true
	b.shift_pressed = shift
	Input.parse_input_event(b)
	Input.flush_buffered_events()
	var b2 := InputEventMouseButton.new()
	b2.position = win(p)
	b2.global_position = win(p)
	b2.button_index = btn
	b2.pressed = false
	b2.shift_pressed = shift
	Input.parse_input_event(b2)
	Input.flush_buffered_events()

# ---------------------------------------------------------------- mock 模型（同 wp8 口径）

func _raw_line(line: String, mood: String = "calm") -> String:
	return JSON.stringify({"v": 1, "intent": "chat", "actions": [], "line": line, "mood": mood, "ttl_ms": 1500})

func _last_meta() -> Dictionary:
	if gw.submitted_log.is_empty():
		return {}
	var e: Dictionary = gw.submitted_log[gw.submitted_log.size() - 1]
	return (e.get("meta", {}) as Dictionary).duplicate(true)

func _answer(line: String, mood: String = "calm") -> Dictionary:
	var meta := _last_meta()
	meta["tok_in"] = 430
	meta["tok_out"] = 12
	meta["lat_ms"] = 700
	meta["timings"] = {"prompt_ms": 60, "predicted_ms": 640, "cached_tokens": 384, "cache_n": 384, "prompt_n": 430}
	return gw.deliver_model_output(_raw_line(line, mood), meta)

func _round_by_no(no: int) -> Dictionary:
	for r in alive.rounds:
		if int((r as Dictionary).get("round", -1)) == no:
			return r
	return {}

func _last_sub_round() -> int:
	return int(_last_meta().get("round", -1))

func _in_pool(scene: String, s: String) -> bool:
	var arr: Variant = fb_pool.scenes.get(scene, [])
	if typeof(arr) != TYPE_ARRAY:
		return false
	for x in (arr as Array):
		if String(x) == s:
			return true
	return false

## 保证开窗（关闭态按 Enter 打开；已开则不动）；填字 → Enter 提交；返回记账快照
func submit_via_ui(text: String, via_caret: bool = true) -> Dictionary:
	if not chat_ui.is_open():
		key_tap(KEY_ENTER)
	if (not via_caret) and chat_ui.get_line_edit() != null:
		chat_ui.get_line_edit().text = text
		chat_ui.get_line_edit().caret_column = text.length()
	else:
		if chat_ui.get_line_edit() != null:
			chat_ui.get_line_edit().insert_text_at_caret(text)
	var t0 := Time.get_ticks_msec()
	key_tap(KEY_ENTER)
	var t1 := Time.get_ticks_msec()
	return {"t0": t0, "t1": t1, "lat_ms": t1 - t0, "last": chat_ui.last_submitted.duplicate(true)}

# ================================================================== 主流程

func _run() -> void:
	var manual_submit := false
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
		elif s == "--manual_submit=true":
			manual_submit = true
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S1_A_20261223/chat_input_test").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	print("== D13b CHAT INPUT TEST（聊天窗 + 历史面板 + 提交即 ≤200 ms ack + L3 chat 通道）evidence=%s ==" % ev_dir)

	var scene: PackedScene = load("res://scenes/main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await _frames(4)
	gw = main.get_node_or_null("ModelGateway") as ModelGateway
	alive = main.get_node_or_null("Aliveness") as Aliveness
	dctx = main.dialogue_ctx
	partner = main.get_node_or_null("Entities/Partner") as PartnerEntity
	player = main.get_node_or_null("Entities/Player") as PlayerEntity
	ev0 = main.get_node_or_null("EventV0") as EventV0
	fb_pool = main.get_node_or_null("FallbackPool") as FallbackPool
	runner = main.get_node_or_null("MacroRunner") as MacroRunner
	lw = main.get_node_or_null("LogWriter") as FrameworkLogWriter
	input_layer = main.get_node_or_null("InputLayer") as InputMapLayer
	chat_ui = main.get_node_or_null("ChatInputUi") as ChatInputUi
	death = main.get_node_or_null("DeathManager") as DeathManager
	if gw == null or alive == null or dctx == null or partner == null or player == null or ev0 == null or fb_pool == null or runner == null or lw == null or input_layer == null or chat_ui == null or death == null:
		check(false, "main.tscn 装配缺节点（gateway/aliveness/dialogue_ctx/partner/player/event_v0/fallback_pool/runner/log_writer/input_layer/chat_ui/death）")
		quit(1)
		return
	log_path = lw.current_path
	log_before = _read_lines(log_path).size()
	# 测试口径：离线 mock 模型；停事件自动检测/自动时钟（避免夜袭/心跳插进断言）；活性系统打开（auto_proactive=false）；死亡管理器按需开
	gw.manual_submit = true
	ev0.set_enabled(true)
	ev0.auto_time = false
	alive.set_enabled(true, false)
	alive._budget_day = -1
	alive._budget_spent = 0
	InputMapLayer.ensure_actions()

	# 读 s1_visual.json::chat 段（面板参数断言基准）
	var _gt_vis: Variant = GameTables.get_shared()
	var chat_cfg_ref: Dictionary = _gt_vis.visual_cfg.get("chat", {}) if _gt_vis != null else {}

	# ============================================================ A. 装配 / 静态
	print("")
	print("================ A. 装配 / 静态约束 ================")
	check(chat_ui is ChatInputUi and main.chat_ui == chat_ui and input_layer.chat_ui == chat_ui, "main 装配 ChatInputUi 并接进 InputLayer（main.chat_ui / input_layer.chat_ui）")
	check(chat_ui.aliveness == alive and chat_ui.partner == partner and chat_ui.player == player and chat_ui.event_v0 == ev0 and chat_ui.death == death, "ChatInputUi.configure 接线：aliveness/partner/player/event_v0/death")
	check(chat_ui.toggle_keycode == KEY_ENTER, "toggle_keycode == KEY_ENTER（GLM A-068-GLM §1.1 键位已定：Enter）")
	check(not chat_ui.is_built() and chat_ui.get_child_count() == 0, "控件懒建：启动时未建输入条控件（场景树干净，wp1「无 Timer」约束不受影响）")
	var src := FileAccess.get_file_as_string("res://ui/chat_input_ui.gd")
	check(src.contains("跟搭子说点什么…（Enter 发送 / Esc 取消）") and src.contains("最多 50 字") and src.contains("const MAX_LEN := 50") and src.contains("max_length = MAX_LEN"), "文案字面量：placeholder / 「最多 50 字」/ max_length=50")
	check(src.contains("aliveness.say_player") and not src.contains("submit_text") and not src.contains("ModelGateway") and not src.contains("gw."), "提交唯一入口 = aliveness.say_player（不直连 gateway / 不另写通道）")
	# D13b：历史面板存在；clear_history() 公开；面板内容不回灌对话上下文（源码不引用 dialogue_ctx / DialogueContext）
	check(src.contains("func clear_history()") and src.contains("history") and src.contains("waiting_text") and src.contains("timeout_text"), "D13b 源码含：clear_history() / 历史面板 / waiting_text / timeout_text")
	check(not src.contains("dialogue_ctx") and not src.contains("DialogueContext") and not src.contains("push_round"), "历史面板不触碰对话上下文（源码无 dialogue_ctx / push_round）")
	var alive_src := FileAccess.get_file_as_string("res://systems/aliveness.gd")
	check(not alive_src.contains("今晚会冷吗") and not alive_src.contains("天黑了吗") and not alive_src.contains("跟着我"), "防 NPC 化静态：aliveness.gd 无预设问答/写死对话表")
	var al_src_check: Dictionary = {"chat_input_ui_gd_chars": src.length(), "aliveness_has_say_player_ack": alive_src.contains("_ack_chat_now") and alive_src.contains("ack_done"), "fallback_pool_has_ack_chat": FileAccess.get_file_as_string("res://systems/fallback_pool.gd").contains("func ack_chat")}
	check(bool(al_src_check["aliveness_has_say_player_ack"]) and bool(al_src_check["fallback_pool_has_ack_chat"]), "ack 时序落点：aliveness._ack_chat_now + meta.ack_done 去重 + FallbackPool.ack_chat")
	ev["A_static"] = al_src_check

	# ============================================================ B. Enter 开窗 / 焦点 / 输入态挂起 / Esc / 空串关窗 / 恢复
	print("")
	print("================ B. Enter 开窗 / 输入态挂起 / Esc / 空 Enter 关窗 / 关窗恢复 ================")
	check(not chat_ui.is_open(), "初始：输入条关闭")
	key_tap(KEY_ENTER)
	check(chat_ui.is_open(), "按 Enter（未开状态）→ 输入条打开（InputMapLayer._unhandled_input → try_toggle）")
	await _frames(2)
	var st_b: Dictionary = chat_ui.get_state()
	check(bool(st_b["visible"]) and bool(st_b["has_focus"]), "打开后可见 + LineEdit 抢到焦点（grab_focus）")
	check(String(st_b["placeholder"]) == "跟搭子说点什么…（Enter 发送 / Esc 取消）", "placeholder 文案 =「%s」" % String(st_b["placeholder"]))
	check(int(st_b["max_length"]) == 50, "LineEdit.max_length == 50")
	check(chat_ui.find_children("*", "Timer", true, false).is_empty(), "输入条打开后场景子树无 Timer 节点")
	# 输入态：WASD 不执行
	var pos0: Vector2 = player.pos
	key_down(KEY_D, true)
	await wait_ms(220)
	key_down(KEY_D, false)
	await wait_ms(40)
	check(player.pos.distance_to(pos0) < 0.01 and not player.has_move_target() and player.input_locked, "输入态 WASD 挂起：按住 D 220 ms 玩家静止（pos 不变，input_locked=true）")
	# 输入态：点击不执行
	var cmd_before: Dictionary = input_layer.last_command.duplicate(true)
	mouse_click(Vector2(660, 250))
	await _frames(1)
	check(not player.has_move_target() and input_layer.last_command == cmd_before and player.pos.distance_to(pos0) < 0.01, "输入态左键点地不执行（无 move_to；last_command 不变）")
	# 世界不暂停（帧照走；Tree 未暂停；搭子/世界节点照常 process）
	var f0 := Engine.get_process_frames()
	var t0 := Time.get_ticks_msec()
	await wait_ms(120)
	check(Engine.get_process_frames() > f0 and Time.get_ticks_msec() - t0 >= 100 and not paused and chat_ui.is_open(), "世界不暂停：帧 %d→%d 照跑、SceneTree 未 paused、输入条仍开" % [f0, Engine.get_process_frames()])
	# 空串 Enter → 关窗（D13b §3：开启态 Enter 且为空=关窗；不提交、释放走位锁）
	var es0 := chat_ui.empty_submit_count
	key_tap(KEY_ENTER)
	await _frames(1)
	check(chat_ui.empty_submit_count == es0 + 1 and chat_ui.submit_count == 0 and chat_ui.submitted_log.is_empty() and not chat_ui.is_open() and not player.input_locked, "空 Enter 关窗：不提交、输入条关闭、走位锁解除")
	# 重新开窗
	key_tap(KEY_ENTER)
	await _frames(1)
	check(chat_ui.is_open(), "关窗后再按 Enter 重新打开输入条")
	# Esc 取消
	key_tap(KEY_ESCAPE)
	await _frames(1)
	check(not chat_ui.is_open() and chat_ui.cancel_count == 1 and not player.input_locked and String(chat_ui.cancel_log[0].get("via", "")) == "esc", "Esc 取消：关窗、cancel_count=1、玩家走位锁解除")
	# 关窗恢复：WASD 可走 + 点地可执行
	var x0: float = player.pos.x
	key_down(KEY_D, true)
	await wait_ms(250)
	key_down(KEY_D, false)
	await wait_ms(40)
	check(player.pos.x > x0 + 10.0, "关窗恢复：D 键 250 ms → x %.1f→%.1f（走位恢复）" % [x0, player.pos.x])
	mouse_click(Vector2(660, 250))
	await _frames(1)
	check(player.has_move_target(), "关窗恢复：左键点地 → move_to 执行")
	mouse_click(Vector2(660, 250), MOUSE_BUTTON_RIGHT)
	await _frames(1)
	check(not player.has_move_target(), "右键取消 move_to（清场）")
	ev["B_open_close"] = {"state_after_open": st_b, "cancel_log": chat_ui.cancel_log.duplicate(true), "wasd_resumed_dx": player.pos.x - x0}

	# ============================================================ C. 文本输入 / 中文 IME / 50 字截断 / 提交不关窗
	print("")
	print("================ C. 文字输入 / 中文 IME 模拟 / 50 字截断 / 提交保留开窗 ================")
	key_tap(KEY_ENTER)
	await _frames(1)
	check(chat_ui.is_open(), "再按 Enter 重新打开输入条")
	var le := chat_ui.get_line_edit()
	# C1：逐字符输入事件（中文 + 英文）
	type_char("跟")
	type_char("我")
	type_char("a")
	check(le.text == "跟我a", "逐字符键事件输入（unicode）→ LineEdit.text=「%s」" % le.text)
	# C2：IME 提交模拟（insert_text_at_caret）
	le.insert_text_at_caret("走，天黑前回去")
	check(le.text == "跟我a走，天黑前回去", "中文 IME 提交模拟（insert_text_at_caret）→「%s」" % le.text)
	key_tap(KEY_ESCAPE)
	await _frames(1)
	check(not chat_ui.is_open() and chat_ui.cancel_count == 2, "IME 文本后 Esc 取消：关窗、不提交（cancel_count=2）")
	# C3：50 字截断 + 提示「最多 50 字」
	key_tap(KEY_ENTER)
	await _frames(1)
	var le2 := chat_ui.get_line_edit()
	var s60 := "一二三四五六七八九十".repeat(6)
	check(s60.length() == 60, "（前置）构造 60 字输入")
	var tr0 := chat_ui.truncated_count
	le2.insert_text_at_caret(s60)
	await _frames(1)   # LineEdit 静默截断不发 text_changed → 本窗 _process 轮询补提示（同下一帧生效）
	check(le2.text.length() == 50 and chat_ui.truncated_count > tr0 and chat_ui.tip_text == "最多 50 字" and chat_ui.get_state()["tip_label"] == "最多 50 字", "超长截断：插入 60 字 → text.length=%d（=50）+ 提示「最多 50 字」" % le2.text.length())
	var tr1 := chat_ui.truncated_count
	type_char("啊")
	check(le2.text.length() == 50 and chat_ui.truncated_count > tr1 and chat_ui.tip_text == "最多 50 字", "已满 50 字再敲字：文本仍 50 字 + 再提示「最多 50 字」（truncated_count %d→%d）" % [tr1, chat_ui.truncated_count])
	# C4：纯空格 → trim 后空串：Enter 关窗
	le2.text = "   "
	var es1 := chat_ui.empty_submit_count
	key_tap(KEY_ENTER)
	await _frames(1)
	check(chat_ui.empty_submit_count == es1 + 1 and chat_ui.submit_count == 0 and not chat_ui.is_open(), "纯空格 Enter → trim 后空串：不提交、关窗")
	# C5：50 字文本提交 → 截断后原文 50 字进 L3；提交后不关窗、清空、保焦点
	key_tap(KEY_ENTER)
	await _frames(1)
	le2.text = s60
	le2.caret_column = le2.text.length()
	check(le2.text.length() == 50, "LineEdit.text 设为 60 字 → max_length 自动截到 50")
	var t0c := Time.get_ticks_msec()
	key_tap(KEY_ENTER)
	var t1c := Time.get_ticks_msec()
	check(chat_ui.submit_count == 1 and String(chat_ui.last_submitted.get("text", "")).length() == 50 and int(chat_ui.last_submitted.get("len", -1)) == 50, "50 字文本 Enter 提交：首尾截断后 50 字整进 L3（len=%d）" % int(chat_ui.last_submitted.get("len", -1)))
	check(chat_ui.is_open() and chat_ui.get_line_edit().text == "" and chat_ui.get_state()["has_focus"], "提交后不关窗：输入条保持打开、已清空、保留焦点（可连续聊）")
	# 等待行：玩家气泡 + waiting_text 挂起
	var st_c5: Dictionary = chat_ui.get_state()
	check(int(st_c5["history_count"]) == 2 and String(st_c5["history"][0].get("role", "")) == "player" and bool(st_c5["waiting_visible"]), "提交后面板：1 条玩家气泡 + 等待行（waiting_text 挂起）")
	var m_c5 := _last_meta()
	var ut_c5 := String(m_c5.get("user_text", ""))
	check(String(m_c5.get("layer", "")) == "L3" and String(m_c5.get("kind", "")) == "chat" and ut_c5.length() == 50, "网关提交 meta：layer=L3 kind=chat，user_text 50 字")
	var iack_c5: Dictionary = ev0.input_ack_log[ev0.input_ack_log.size() - 1] if not ev0.input_ack_log.is_empty() else {}
	check(String(iack_c5.get("kind", "")) == "chat" and String(iack_c5.get("verdict", "")) == "new" and String(iack_c5.get("ack_text", "")) != "", "首次聊天提交即记 input_ack_log：kind=chat verdict=new ack_text=「%s」" % String(iack_c5.get("ack_text", "")))
	_answer("记住了，我们走。")
	await _frames(1)
	var st_c5b: Dictionary = chat_ui.get_state()
	check(int(st_c5b["history_count"]) == 2 and String(st_c5b["history"][1].get("role", "")) == "partner" and not bool(st_c5b["waiting_visible"]) and st_c5b["last_partner"] == "记住了，我们走。", "回复到达：等待行替换为搭子气泡「记住了，我们走。」，最新一条高亮")
	ev["C_text_input"] = {"ime_text": "跟我a走，天黑前回去", "cut_len": le2.text.length(), "tip": chat_ui.tip_text, "truncated_count": chat_ui.truncated_count, "submit_c5_lat_ms": t1c - t0c, "first_chat_input_ack": iack_c5, "c5_meta": {"layer": m_c5.get("layer", ""), "kind": m_c5.get("kind", ""), "est_tokens": int((m_c5.get("prompt_metrics", {}) as Dictionary).get("est_tokens", -1))}}

	# ============================================================ D. 提交 → L3 通道 + 200ms ack（同拍）
	print("")
	print("================ D. 提交 → L3 chat + 200 ms ack（同拍，不等 _submit） ================")
	var ack_n := fb_pool.ack_records.size()
	var ial_n := ev0.input_ack_log.size()
	var bl_n := partner.bubble_log.size()
	var sub_n := gw.submitted_log.size()
	var sub_d := submit_via_ui("跟着我")
	check(chat_ui.submit_count == 2 and String(sub_d["last"].get("text", "")) == "跟着我" and int(sub_d["last"].get("round", 0)) > 0 and chat_ui.is_open(), "Enter 提交「跟着我」：submit_count=2、round=r%d、输入条保持打开" % int(sub_d["last"].get("round", 0)))
	check(int(sub_d["lat_ms"]) <= 200 and int(sub_d["lat_ms"]) >= 0, "提交同拍完成（Enter→提交→ack 全程 %d ms ≤ 200）" % int(sub_d["lat_ms"]))
	check(fb_pool.ack_records.size() == ack_n + 1 and partner.bubble_source == "request_ack" and _in_pool("idle", partner.bubble_text), "L0 立回同拍：ack_records+1、气泡=idle 池句「%s」source=request_ack" % partner.bubble_text)
	check(partner.bubble_log.size() == bl_n + 1, "去重：一次提交只出 1 个气泡（bubble_log +1，不二次 ack）")
	check(String(alive.reflex_slot.get("source", "")) == "request_ack" and String(alive.reflex_slot.get("text", "")) == partner.bubble_text, "reflex_slot 记 request_ack（供真话顶替计时）")
	var ack_rec: Dictionary = ev0.input_ack_log[ev0.input_ack_log.size() - 1] if ev0.input_ack_log.size() > ial_n else {}
	var verdict_d := String(ack_rec.get("verdict", ""))
	check(ev0.input_ack_log.size() == ial_n + 1 and String(ack_rec.get("kind", "")) == "chat" and (verdict_d == "new" or verdict_d == "refresh") and String(ack_rec.get("ack_text", "")) != "" and bool(ack_rec.get("visible", false)), "F-09 input_ack_log 记 1 条：kind=chat verdict=%s（200 ms 新/刷新）ack_text=「%s」visible=true" % [verdict_d, String(ack_rec.get("ack_text", ""))])
	check(absf(float(alive._last_player_msg_ms) - float(sub_d["t0"])) <= 200.0, "_last_player_msg_ms 置位（t=%d，与提交同拍）" % alive._last_player_msg_ms)
	var m_d := _last_meta()
	check(String(m_d.get("layer", "")) == "L3" and String(m_d.get("kind", "")) == "chat" and String(m_d.get("event_tag", "")) == "搭话" and bool(m_d.get("no_ack", false)) == false and bool(m_d.get("ack_done", false)) == true and String(m_d.get("user_text", "")) == "跟着我", "L3 meta：layer=L3 kind=chat event_tag=搭话 no_ack=false ack_done=true user_text=「跟着我」")
	check(gw.submitted_log.size() == sub_n + 1 and int(m_d.get("round", -1)) == int(sub_d["last"].get("round", 0)), "aliveness → gateway.submit_text 走现有通道（submitted_log+1，无独立聊天通道）")
	# 回复顶替（≤5 s 由层时限 5000 ms 保底；mock 立即回包）
	var res_d: Dictionary = _answer("好，我跟着你。")
	await _frames(1)
	check(bool(res_d.get("ok", false)) and partner.bubble_source == "truth:chat" and partner.bubble_text == "好，我跟着你。", "模型回复顶替 ack：气泡「%s」source=truth:chat" % partner.bubble_text)
	check(bool(alive.truth_slot.get("replaced_reflex", false)) and String(alive.truth_slot.get("reflex_source", "")) == "request_ack" and int(alive.truth_slot.get("reflex_to_truth_ms", -1)) >= 0, "双槽：reflex ack 被真话顶替（rtt=%d ms）" % int(alive.truth_slot.get("reflex_to_truth_ms", -1)))
	var dr: Dictionary = dctx.rounds[dctx.rounds.size() - 1] if not dctx.rounds.is_empty() else {}
	check(String(dr.get("user", "")) == "跟着我" and String(dr.get("assistant", "")) == "好，我跟着你。", "DialogueContext 收到 user=「跟着我」/ assistant=「好，我跟着你。」")
	check(fb_pool.ack_records.size() == ack_n + 1, "回包/接受后仍无二次 ack（ack_records 保持 +1）")
	ev["D_submit_ack"] = {"lat_ms": int(sub_d["lat_ms"]), "ack_records_delta": fb_pool.ack_records.size() - ack_n, "bubble_log_delta": partner.bubble_log.size() - bl_n, "input_ack_rec": ack_rec, "meta": {"layer": m_d.get("layer", ""), "kind": m_d.get("kind", ""), "event_tag": m_d.get("event_tag", ""), "no_ack": m_d.get("no_ack", null), "ack_done": m_d.get("ack_done", null), "round": m_d.get("round", -1), "seed": m_d.get("seed", -1)}, "truth_rtt_ms": int(alive.truth_slot.get("reflex_to_truth_ms", -1)), "dialogue_last": dr}

	# ============================================================ E. LLM 忙碌排队时同样 200 ms ack + 提交时不二次 ack
	print("")
	print("================ E. LLM 忙碌/排队：ack 与是否就绪无关 ================")
	var in_flight0 := gw.in_flight
	gw.in_flight = 1   # 模拟上一条在途（is_busy()=true → _drain_submit_queue 不提交）
	var ack_e := fb_pool.ack_records.size()
	var ial_e := ev0.input_ack_log.size()
	var sub_e := gw.submitted_log.size()
	var q_e := alive._submit_queue.size()
	var sd_e := submit_via_ui("在忙吗")
	check(int(sd_e["lat_ms"]) <= 200, "忙碌排队时提交同拍返回（%d ms ≤ 200）" % int(sd_e["lat_ms"]))
	check(fb_pool.ack_records.size() == ack_e + 1 and partner.bubble_source == "request_ack" and ev0.input_ack_log.size() == ial_e + 1, "忙碌时仍立刻 L0 立回：ack_records+1 / input_ack_log+1 / 气泡 request_ack")
	check(gw.submitted_log.size() == sub_e and alive._submit_queue.size() == q_e + 1, "排队中：尚未 _submit（submitted_log 未增，_submit_queue %d→%d）" % [q_e, alive._submit_queue.size()])
	await _frames(3)
	check(gw.submitted_log.size() == sub_e and fb_pool.ack_records.size() == ack_e + 1, "持续忙碌 3 帧：仍未提交、ack 不重复累计（仍 +1）")
	gw.in_flight = in_flight0
	await _frames(3)
	check(gw.submitted_log.size() == sub_e + 1 and bool(_last_meta().get("ack_done", false)) == true and bool(_last_meta().get("no_ack", false)) == false, "空闲后放行 _submit：submitted_log+1，meta.ack_done=true no_ack=false")
	check(fb_pool.ack_records.size() == ack_e + 1 and ev0.input_ack_log.size() == ial_e + 1, "去重：提交瞬间不再二次 ack（ack_records / input_ack_log 均仍 +1）")
	_answer("不忙，我在。")
	await _frames(1)
	check(partner.bubble_source == "truth:chat", "排队轮回包正常顶替（truth:chat）")
	ev["E_busy_queue"] = {"submit_lat_ms": int(sd_e["lat_ms"]), "ack_delta": fb_pool.ack_records.size() - ack_e, "input_ack_delta": ev0.input_ack_log.size() - ial_e, "queue_before": q_e, "queue_during": q_e + 1}

	# ============================================================ F. 连续 10 轮：≤668 预算、不重复、真 UI 路径
	print("")
	print("================ F. 连续 10 轮对话（真 UI 路径）：≤668 预算 / 不重复 / 防写死 ================")
	dctx.clear()
	var v0 := alive.violations.size()
	var est_list: Array = []
	var lines10: Array = []
	var rounds10: Array = []
	var texts10: Array = ["今晚会冷吗", "火够不够烧", "你累不累", "营火还旺吗", "要不要回去", "外面有动静吗", "你冷不冷", "再守一会儿", "天亮还有多久", "先歇口气吧"]
	var replies10: Array = ["嗯，冷，你把火看着。", "柴不多了，省着点。", "还行，手上还有劲。", "旺着呢，别添太快。", "等这阵风过去。", "像是风刮菌盖。", "手有点僵，搓搓就好。", "好，我盯着。", "还早，先别睡。", "歇会儿，我守着。"]
	for i in 10:
		if not chat_ui.is_open():
			key_tap(KEY_ENTER)
		chat_ui.get_line_edit().insert_text_at_caret(String(texts10[i]))
		key_tap(KEY_ENTER)
		var m10 := _last_meta()
		est_list.append(int((m10.get("prompt_metrics", {}) as Dictionary).get("est_tokens", -1)))
		rounds10.append({"round": int(m10.get("round", -1)), "est": int((m10.get("prompt_metrics", {}) as Dictionary).get("est_tokens", -1)), "history_rounds": int((m10.get("prompt_metrics", {}) as Dictionary).get("history_rounds", -1)), "user": String(m10.get("user_text", ""))})
		var rr: Dictionary = _answer(String(replies10[i]))
		lines10.append(String(partner.bubble_text))
		await _frames(1)
		check(bool(rr.get("ok", false)) and String(partner.bubble_source) == "truth:chat" and String(partner.bubble_text) == String(replies10[i]), "第 %d 轮：「%s」→ 回复「%s」上位（truth:chat）" % [i + 1, String(texts10[i]), String(replies10[i])])
	var max_est := 0
	for e10 in est_list:
		max_est = maxi(max_est, int(e10))
	var uniq := {}
	for l10 in lines10:
		uniq[String(l10)] = true
	check(max_est <= 668 and est_list.size() == 10, "10 轮 prompt 估算 max=%d ≤ 668 硬顶（逐轮：%s）" % [max_est, str(est_list)])
	check(uniq.size() == 10 and alive.violations.size() == v0, "10 轮回复全不重复（10/10）+ 0 违规（lazy_pool/repeat 均未命中）")
	check(dctx.rounds.size() <= dctx.max_rounds and dctx.dropped_total >= 6, "DialogueContext 窗口 ≤%d 轮（现 %d，丢旧 %d）：保留最新轮次" % [dctx.max_rounds, dctx.rounds.size(), dctx.dropped_total])
	check(alive.accepted_rounds >= 10 and alive.normal_return_rounds >= 10, "正常返回计数：accepted=%d normal_return=%d" % [alive.accepted_rounds, alive.normal_return_rounds])
	# 同一提问两次：seed/轮次/措辞不同（真生成 + 池句轮转，防写死）
	if not chat_ui.is_open():
		key_tap(KEY_ENTER)
	chat_ui.get_line_edit().insert_text_at_caret("天黑了吗")
	key_tap(KEY_ENTER)
	var mq1 := _last_meta()
	var rq1 := int(mq1.get("round", -1))
	var ackq1 := String(fb_pool.ack_records[fb_pool.ack_records.size() - 1].get("text", ""))
	_answer("还没，快了。")
	await _frames(1)
	if not chat_ui.is_open():
		key_tap(KEY_ENTER)
	chat_ui.get_line_edit().insert_text_at_caret("天黑了吗")
	key_tap(KEY_ENTER)
	var mq2 := _last_meta()
	var rq2 := int(mq2.get("round", -1))
	var ackq2 := String(fb_pool.ack_records[fb_pool.ack_records.size() - 1].get("text", ""))
	_answer("快了，回营地吧。")
	await _frames(1)
	check(rq1 != rq2 and rq1 > 0 and rq2 > 0, "同问两次 → 两个独立轮次（r%d / r%d）" % [rq1, rq2])
	check(int(mq1.get("seed", 0)) != int(mq2.get("seed", 0)) and int(mq1.get("seed", 0)) > 0, "同问两次 seed 不同（%s vs %s，真生成非写死）" % [str(mq1.get("seed", "")), str(mq2.get("seed", ""))])
	check(String(lines10[0]) != "还没，快了。" and partner.bubble_text == "快了，回营地吧。", "同问两次回复措辞不同（「还没，快了。」/「快了，回营地吧。」）")
	check(ackq1 != "" and ackq2 != "", "两次 ack 池句来自 idle 池（「%s」/「%s」）" % [ackq1, ackq2])
	ev["F_ten_rounds"] = {"est_list": est_list, "max_est": max_est, "lines": lines10, "rounds": rounds10, "dctx_rounds_kept": dctx.rounds.size(), "dctx_dropped_total": dctx.dropped_total, "violations": alive.violations.size() - v0, "same_q": {"r1": rq1, "r2": rq2, "seed1": int(mq1.get("seed", 0)), "seed2": int(mq2.get("seed", 0)), "ack1": ackq1, "ack2": ackq2}}

	# ============================================================ G. 超时 → 兜底池（不崩不刷屏）
	print("")
	print("================ G. 超时 → 兜底池 R_TIMEOUT → idle 句（不崩不刷屏） ================")
	if not chat_ui.is_open():
		key_tap(KEY_ENTER)
	chat_ui.get_line_edit().insert_text_at_caret("快过来")
	key_tap(KEY_ENTER)
	var rno_g := _last_sub_round()
	var fr_g := fb_pool.fallback_records.size()
	var fa_g := alive.fallback_accounting.size()
	var sub_g := gw.submitted_log.size()
	alive._timeout_round(_round_by_no(rno_g))
	await _frames(2)
	var fr_g_rec: Dictionary = fb_pool.fallback_records[fb_pool.fallback_records.size() - 1] if fb_pool.fallback_records.size() > fr_g else {}
	check(fb_pool.fallback_records.size() == fr_g + 1 and String(fr_g_rec.get("reason_code", "")) == "R_TIMEOUT" and String(fr_g_rec.get("result", "")) == "timeout", "L3 超时 → 兜底池 1 条（R_TIMEOUT / result=timeout）")
	check(String(fr_g_rec.get("scene", "")) == "idle" and _in_pool("idle", String(fr_g_rec.get("sentence", ""))) and partner.bubble_source == "fallback:R_TIMEOUT", "兜底气泡=idle 池句「%s」source=fallback:R_TIMEOUT + 叹气 sigh" % String(fr_g_rec.get("sentence", "")))
	check(alive.fallback_accounting.size() == fa_g + 1 and String((alive.fallback_accounting[fa_g] as Dictionary).get("reason", "")) == "R_TIMEOUT" and String(_round_by_no(rno_g).get("source", "")) == "pool", "分账 +1（reason=R_TIMEOUT），超时轮 source=pool")
	check(gw.submitted_log.size() == sub_g + 1 and bool(_last_meta().get("post_gen", false)) == true, "兜底后自动排 1 条事后补生成（post_gen=true）")
	_answer("缓过来了，我在这。")
	await _frames(1)
	check(String(partner.bubble_source) == "fallback:R_TIMEOUT" or String(partner.bubble_source).begins_with("truth"), "补生成不抢气泡（仍兜底气泡或后续 truth）：source=%s" % partner.bubble_source)
	# 超时后再发一条正常对话：不崩、能继续
	if not chat_ui.is_open():
		key_tap(KEY_ENTER)
	chat_ui.get_line_edit().insert_text_at_caret("还在吗")
	key_tap(KEY_ENTER)
	var rno_g2 := _last_sub_round()
	check(rno_g2 > rno_g and String(partner.bubble_source) == "request_ack", "超时后继续聊天：新轮 r%d 正常派发 + 同拍 ack" % rno_g2)
	_answer("在，别怕。")
	await _frames(1)
	check(String(partner.bubble_text) == "在，别怕。" and String(partner.bubble_source) == "truth:chat", "超时后新轮正常回复（truth:chat）")
	ev["G_timeout_fallback"] = {"round": rno_g, "fallback": fr_g_rec, "accounting": alive.fallback_accounting[fa_g] if alive.fallback_accounting.size() > fa_g else {}, "post_queue": alive.post_queue.duplicate(true), "after_round": rno_g2}

	# ============================================================ H. 死亡态拒开 / 死亡瞬间关窗 / 复活恢复
	print("")
	print("================ H. 死亡态 ================")
	if not chat_ui.is_open():
		key_tap(KEY_ENTER)
		await _frames(1)
	check(chat_ui.is_open(), "（前置）死亡前输入条已打开")
	death.enabled = true
	player.state["hp"] = 0.0
	var died := await _wait_until(func(): return death.is_dead(), 1500)
	await _frames(2)
	check(died and death.is_dead() and not chat_ui.is_open() and not player.input_locked, "hp=0 死亡：input_layer.on_death 关闭输入条并解锁（open=%s）" % str(chat_ui.is_open()))
	var oc := chat_ui.open_count
	var rc := chat_ui.refuse_count
	key_tap(KEY_ENTER)
	await _frames(1)
	check(not chat_ui.is_open() and chat_ui.open_count == oc and chat_ui.refuse_count == rc + 1 and String(chat_ui.refuse_log[chat_ui.refuse_log.size() - 1].get("reason", "")) == "dead", "死亡态按 Enter：拒开（open_count 不变、refuse_count+1 reason=dead）")
	death.enabled = false
	death.respawn()
	await _frames(2)
	check(not death.is_dead() and float(player.state.get("hp", 0.0)) > 0.0, "（清场）软核复活：hp=%.0f" % float(player.state.get("hp", 0.0)))
	key_tap(KEY_ENTER)
	await _frames(1)
	check(chat_ui.is_open(), "复活后按 Enter 可正常开输入条")
	key_tap(KEY_ESCAPE)
	await _frames(1)
	check(not chat_ui.is_open(), "Esc 关闭（清场）")
	ev["H_death"] = {"refuse_count": chat_ui.refuse_count, "refuse_log": chat_ui.refuse_log.duplicate(true), "state": chat_ui.get_state()}

	# ============================================================ J. D13b 历史面板专项（保留 / 上限 / 清空 / 双击复制 / 超时灰字 / 上下文隔离）
	print("")
	print("================ J. D13b 历史面板专项 ================")
	# J0：面板参数读表与 s1_visual.json 一致
	var st_j0: Dictionary = chat_ui.get_state()
	var cfg_j: Dictionary = st_j0["chat_cfg"]
	check(String(cfg_j.get("waiting_text", "")) == String(chat_cfg_ref.get("waiting_text", "搭子正在想…")) and String(cfg_j.get("timeout_text", "")) == String(chat_cfg_ref.get("timeout_text", "（它走神了，没接上话）")), "waiting_text / timeout_text 读 s1_visual.json::chat（不硬编码）")
	check(int(cfg_j.get("history_max", -1)) == int(chat_cfg_ref.get("history_max", 20)) and absf(float(cfg_j.get("panel_max_h", -1.0)) - float(chat_cfg_ref.get("panel_max_h", 260.0))) < 0.01 and absf(float(cfg_j.get("row_h", -1.0)) - float(chat_cfg_ref.get("row_h", 26.0))) < 0.01 and absf(float(cfg_j.get("row_gap", -1.0)) - float(chat_cfg_ref.get("row_gap", 4.0))) < 0.01, "history_max / panel_max_h / row_h / row_gap 读表一致")
	check(String(cfg_j.get("player_color", "")) == String(chat_cfg_ref.get("bubble_player_color", "#D9E8FF")).to_lower() and String(cfg_j.get("partner_color", "")) == String(chat_cfg_ref.get("bubble_partner_color", "#FFD9A8")).to_lower(), "玩家/搭子气泡颜色读表（bubble_player_color / bubble_partner_color）")

	# J1：清空后跑一轮 → 面板 玩家+搭子；关窗保留、重开仍在
	chat_ui.clear_history()
	check(chat_ui.get_history().is_empty(), "clear_history()：本会话内存历史清空、面板重建为空")
	var dctx_before_j := dctx.rounds.size()
	var sub_before_j := gw.submitted_log.size()
	var sub_j1 := submit_via_ui("面板断言一")
	await _frames(1)
	check(chat_ui.is_open() and bool(chat_ui.get_state()["waiting_visible"]), "J1 提交后：输入条保持打开 + 等待行可见（ack 沿用既有机制）")
	_answer("面板回一。")
	await _frames(1)
	var st_j1: Dictionary = chat_ui.get_state()
	check(int(st_j1["history_count"]) == 2 and String(st_j1["history"][0].get("role", "")) == "player" and String(st_j1["history"][1].get("role", "")) == "partner" and st_j1["last_partner"] == "面板回一。", "J1 一轮后面板：玩家气泡 + 高亮搭子气泡「面板回一。」")
	key_tap(KEY_ESCAPE)
	await _frames(1)
	check(not chat_ui.is_open() and chat_ui.get_history().size() == 2, "J1 关窗保留本会话历史（不关窗即清空）")
	key_tap(KEY_ENTER)
	await _frames(1)
	check(chat_ui.is_open() and chat_ui.get_history().size() == 2 and chat_ui.get_state()["last_partner"] == "面板回一。", "J1 重开：历史仍在面板（玩家+搭子两条）")

	# J2：超时灰字（接 aliveness 现成 deadline，不自建计时）
	chat_ui.clear_history()
	var sub_j2 := submit_via_ui("面板超时轮")
	var rno_j2b := int(sub_j2["last"].get("round", 0))
	alive._timeout_round(_round_by_no(rno_j2b))
	await _frames(2)
	var st_j2: Dictionary = chat_ui.get_state()
	var last_role := String(st_j2["history"][st_j2["history"].size() - 1].get("role", ""))
	check(last_role == "timeout" and String(st_j2["history"][st_j2["history"].size() - 1].get("text", "")) == String(chat_cfg_ref.get("timeout_text", "（它走神了，没接上话）")) and not bool(st_j2["waiting_visible"]), "J2 超时：等待行替换为灰字超时行「%s」" % String(chat_cfg_ref.get("timeout_text", "")))

	# J3：上限 history_max（直接走内部追加入口模拟 21 条持久条目 → 只留最近 20）
	chat_ui.clear_history()
	for k in 21:
		chat_ui._append_entry({"role": "player", "text": "上限条目%d" % k, "round": k, "highlight": false})
	chat_ui._rebuild_panel()
	var hist_j3 := chat_ui.get_history()
	check(hist_j3.size() == int(chat_cfg_ref.get("history_max", 20)), "J3 超 %d 条只保留最近 %d 条（现 %d）" % [int(chat_cfg_ref.get("history_max", 20)), int(chat_cfg_ref.get("history_max", 20)), hist_j3.size()])
	check(String(hist_j3[0].get("text", "")) == "上限条目1" and String(hist_j3[hist_j3.size() - 1].get("text", "")) == "上限条目20", "J3 最旧条目被挤出，最新 20 条在面板")
	chat_ui.clear_history()

	# J4：双击历史条目 = 复制进输入框，不直接发送
	var sub_before_j4 := chat_ui.submit_count
	var sub_j4 := submit_via_ui("双击复制原句")
	_answer("双击回。")
	await _frames(1)
	var hist_j4 := chat_ui.get_history()
	var partner_entry: Dictionary = {}
	for e4 in hist_j4:
		if String((e4 as Dictionary).get("role", "")) == "partner":
			partner_entry = e4
	check(not partner_entry.is_empty(), "J4 前置：面板存在搭子条目供双击")
	var mb_j4 := InputEventMouseButton.new()
	mb_j4.button_index = MOUSE_BUTTON_LEFT
	mb_j4.pressed = true
	mb_j4.double_click = true
	chat_ui._on_row_gui_input(mb_j4, partner_entry)
	check(chat_ui.get_line_edit().text == String(partner_entry.get("text", "")) and chat_ui.get_line_edit().has_focus(), "J4 双击搭子条目 → 文本复制进输入框并抢焦点（不直接发送）")
	check(chat_ui.submit_count == sub_before_j4 + 1, "J4 双击不产生新提交（submit_count 不增）")
	key_tap(KEY_ESCAPE)
	await _frames(1)

	# J5：上下文隔离 —— 面板内容不进 dialogue_ctx / gateway prompt
	# 5a：本轮 gateway 提交的 user_text 全部为真实玩家消息，不含等待/超时面板文案
	var leaked := false
	for sl in gw.submitted_log:
		var ut := String(((sl as Dictionary).get("meta", {}) as Dictionary).get("user_text", ""))
		if ut == String(chat_cfg_ref.get("waiting_text", "")) or ut == String(chat_cfg_ref.get("timeout_text", "")):
			leaked = true
	check(not leaked, "J5a：发给 gateway 的 user_text 不含 waiting_text / timeout_text（面板文案不进 prompt）")
	# 5b：dialogue_ctx 保留的轮次文本不含面板等待/超时文案；面板 history 条数独立于 dctx 轮次
	var ctx_render: Dictionary = dctx.render()
	var ctx_text := String(ctx_render.get("text", ""))
	check(not ctx_text.contains(String(chat_cfg_ref.get("waiting_text", ""))) and not ctx_text.contains(String(chat_cfg_ref.get("timeout_text", ""))), "J5b：DialogueContext 渲染文本不含等待/超时面板文案（面板不回灌上下文）")
	check(dctx.rounds.size() <= dctx.max_rounds, "J5c：dialogue_ctx 窗口未被面板历史撑大（现 %d ≤ %d）" % [dctx.rounds.size(), dctx.max_rounds])
	ev["J_panel"] = {"history_final": chat_ui.get_history().duplicate(true), "dctx_rounds": dctx.rounds.size(), "submitted_total": gw.submitted_log.size(), "cfg": cfg_j}

	# ============================================================ I. framework_log 11 字段
	print("")
	print("================ I. framework_log 11 字段（本轮新增行） ================")
	var rows := _rows()
	var bad := 0
	var bad_samples: Array = []
	for rw in rows:
		var d := rw as Dictionary
		var keys := d.keys()
		var okr: bool = keys.size() == 11
		for ki in ROW_KEYS.size():
			if ki >= keys.size() or String(keys[ki]) != String(ROW_KEYS[ki]):
				okr = false
		if not okr:
			bad += 1
			if bad_samples.size() < 3:
				bad_samples.append(JSON.stringify(d).substr(0, 160))
	check(rows.size() > 0 and bad == 0, "本轮 framework_log 新增 %d 行，11 字段顺序/枚举全合法（bad=%d）" % [rows.size(), bad])
	var evts := {}
	for rw2 in rows:
		var e12 := String((rw2 as Dictionary).get("evt", ""))
		evts[e12] = int(evts.get(e12, 0)) + 1
	ev["I_framework_log"] = {"new_rows": rows.size(), "bad_rows": bad, "bad_samples": bad_samples, "evt_counts": evts}
	ev["chat_ui_final_state"] = chat_ui.get_state()
	ev["passes"] = passes
	ev["fails"] = fails
	ev["total_fails"] = fails.size()
	_write_json(ev_dir.path_join("chat_input_test.json"), ev)
	print("== D13B CHAT INPUT TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		print("FAILED: " + ", ".join(fails))
	quit(0 if fails.is_empty() else 1)
