extends SceneTree
## S0 · Ark-A2 UI 测试（model_ui_test，headless，不打真网）
## 运行：Godot --headless --path project/godot --script res://tests/model_ui_test.gd -- --token-ledger=<tmp>\ledger.jsonl --evidence=<dir>
## 覆盖：ModelConfigUi 开关/下拉/Base URL/API Key 掩码(secret)/保存热生效/手填 model/模型下拉+免费额度提示/恢复默认/清除 Key/
##      测试连接 manual 提示 + connection_test_result ✓/✗ 文案/一行状态不崩/键位留口 toggle_keycode=0；
##      TokenLedgerUi 明细行/会话+本日汇总/清空本日二次确认/静态格式化；key 不进状态标签与证据。

const FAKE_KEY := "sk-FAKE-ui-test-77ab12cd-DO-NOT-LEAK"

var passes: int = 0
var fails: Array = []
var ev_dir: String = ""
var tmp_dir: String = ""
var project_dir: String = ""
var ledger_arg: String = ""

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	call_deferred("_run")

func _write_text(path: String, txt: String) -> void:
	var fh := FileAccess.open(path, FileAccess.WRITE)
	if fh != null:
		fh.store_string(txt)
		fh.close()

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=", true, 1)[1]
		if s.begins_with("--token-ledger="):
			ledger_arg = s.split("=", true, 1)[1]
	project_dir = ProcManager.default_project_dir()
	tmp_dir = OS.get_temp_dir().path_join("ashland_ark_a2_test")
	DirAccess.make_dir_recursive_absolute(tmp_dir)
	var ov_path := tmp_dir.path_join("user_model_provider.json")
	var ledger_path := ledger_arg if ledger_arg != "" else tmp_dir.path_join("ledger_ui.jsonl")
	_write_text(ov_path, "{}")
	_write_text(ledger_path, "")
	print("== ARK MODEL UI TEST ==")

	var stub := StubProc.new()
	stub.state = ProcManager.STATE_IDLE
	stub.port = -1
	var gw := ModelGateway.new()
	gw.name = "GwUiTest"
	root.add_child(gw)
	gw.manual_submit = true
	gw.ignore_user_override_in_script = false
	gw.user_override_path = ov_path
	gw.configure(stub, null, null, null, null, project_dir)
	gw.ledger.set_path(ledger_path)
	_write_text(ledger_path, "")
	gw.ledger.configure(ledger_path)

	# ============================================================ §1 ModelConfigUi 构建 / 开关 / 键位留口
	print("-- §1 ModelConfigUi 构建 / 开关 / 键位留口")
	var ui := ModelConfigUi.new()
	ui.name = "ModelConfigUiTest"
	root.add_child(ui)
	await process_frame
	ui.configure(gw)
	check(ui.toggle_keycode == 0, "toggle_keycode 默认 0（键位留口，待 GLM 定）")
	var k_ev := InputEventKey.new()
	k_ev.keycode = KEY_F9
	k_ev.pressed = true
	check(ui.try_toggle(k_ev) == false and ui.is_open() == false, "toggle_keycode=0 时 try_toggle 不消费任何键")
	var _mc_toggle := ui.get_node_or_null("ModelConfigToggle") as Button
	check(_mc_toggle is Button and not _mc_toggle.visible, "S1-A #8：模型配置常驻按钮存在但默认隐藏（入口收进 EscMenu 开发工具子页）")
	ui.toggle("test")
	check(ui.is_open() == true and ui.open_count == 1, "toggle 打开面板（open_count=1）")
	ui.toggle("test")
	check(ui.is_open() == false, "再 toggle 关闭")
	ui.toggle_keycode = KEY_F9
	ui.toggle("test")
	check(ui.is_open() == true, "重新打开（供后续表单断言）")
	var opened_after_key := ui.open_count
	var k2 := InputEventKey.new()
	k2.keycode = KEY_F9
	k2.pressed = true
	check(ui.try_toggle(k2) == true and ui.is_open() == false and ui.open_count == opened_after_key, "赋 toggle_keycode=F9 后响应开合（键位留口生效示例）")
	ui.toggle("test")

	# ============================================================ §2 表单：下拉 / Base URL / API Key 掩码 / 保存热生效
	print("-- §2 表单 / 掩码 / 保存热生效")
	check(ui._provider_ids.size() == 2 and String(ui._provider_ids[0]) == "local" and String(ui._provider_ids[1]) == "ark", "Provider 下拉 2 项：local / ark")
	check(ui._api_key_edit.secret == true, "API Key 输入框 secret=true（掩码输入）")
	check(ui._api_key_edit.text == "" and ui._key_hint_lbl.text.contains("未设置"), "初始（local 无 key）：Key 框空 + 提示未设置")
	check(ui._base_url_edit.text == "http://127.0.0.1", "初始 Base URL = local 表值（http://127.0.0.1）")
	check(ui._effective_lbl.text.begins_with("当前生效：local /"), "当前生效提示：" + ui._effective_lbl.text.substr(0, 24))
	# 切到 ark
	var ark_idx := ui._provider_ids.find("ark")
	ui._provider_opt.select(ark_idx)
	ui._on_provider_selected(ark_idx)
	check(ui._base_url_edit.text == "https://ark.cn-beijing.volces.com/api/v3", "选 ark → Base URL 显示 ark 表值")
	# S1P：config 表已填 12 个已开通模型（T-070）→ 下拉 12 项 + 手填项；未选模型时额度行给「手填 id」兜底提示
	check(ui._model_edit.text == "" and ui._model_ids.size() == 13 and String(ui._model_ids[10]) == "glm-5-3-flash-260828" and String(ui._model_ids[11]) == "GLM-5.2" and String(ui._model_ids[12]) == "", "Ark 模型下拉：config 12 模型 + 手填项（共 13；index10=glm-5-3-flash-260828）")
	check(ui._model_opt.item_count == 13 and ui._model_opt.get_item_text(10) == "GLM-5.3-Flash" and ui._model_opt.get_item_text(12).contains("手填"), "Ark 下拉文案：index10 显示 GLM-5.3-Flash / 末项「（手填 model id →）」")
	check(ui._quota_lbl.text.contains("手填") and ui._quota_lbl.text.contains("12 个"), "免费额度提示（未选模型）：" + ui._quota_lbl.text.substr(0, 40))
	ui._model_opt.select(10)
	ui._on_model_selected(10)
	check(ui._model_edit.text == "glm-5-3-flash-260828" and ui._quota_lbl.text.contains("免费额度 500,000（实测 id）"), "选下拉 GLM-5.3-Flash → 手填框同步实测 id + 额度提示：" + ui._quota_lbl.text)
	ui._model_edit.text = ""
	ui._model_opt.select(12)
	ui._on_model_selected(12)
	check(ui._model_edit.text == "" and ui._quota_lbl.text.contains("手填"), "选「（手填 model id →）」→ model 框清空 + 回到手填提示")
	# 填 key + 手填 model → 保存
	ui._api_key_edit.text = FAKE_KEY
	ui._model_edit.text = "doubao-manual-model-id"
	ui._on_save_pressed()
	check(gw.current_provider() == "ark" and gw.current_model() == "doubao-manual-model-id", "保存：provider=ark / model=doubao-manual-model-id 热生效")
	check(String(gw.effective_conf().get("api_key", "")) == FAKE_KEY and gw.llm_ready() == true, "保存：key 进内存 effective_conf，ark llm_ready=true")
	check(ui._api_key_edit.text == "", "保存后 Key 输入框清空（不回显明文）")
	check(ui._api_key_edit.placeholder_text.contains(ModelConfigUi.mask_key(FAKE_KEY)) and not ui._api_key_edit.placeholder_text.contains(FAKE_KEY), "已存 key 仅显示掩码：%s" % ModelConfigUi.mask_key(FAKE_KEY))
	check(ui._key_hint_lbl.text.contains("sk-****") and not ui._key_hint_lbl.text.contains(FAKE_KEY), "Key 提示行只显示掩码 sk-****1234（无明文）")
	check(ui.last_status.begins_with("已保存并生效：ark / doubao-manual-model-id"), "一行状态：已保存并生效")
	check(ui._effective_lbl.text.contains("ark / doubao-manual-model-id") and ui._effective_lbl.text.contains("就绪"), "当前生效提示刷新：" + ui._effective_lbl.text)
	var ov: Variant = JSON.parse_string(FileAccess.get_file_as_string(ov_path))
	check(typeof(ov) == TYPE_DICTIONARY and String(((ov as Dictionary).get("providers", {}) as Dictionary).get("ark", {}).get("api_key", "")) == FAKE_KEY, "保存写 user:// 覆盖文件（tmp 隔离）：含 key + provider")
	check(String((ov as Dictionary).get("provider", "")) == "ark" and String(((ov as Dictionary).get("providers", {}) as Dictionary).get("ark", {}).get("model", "")) == "doubao-manual-model-id", "user:// 覆盖文件：provider=ark / model 落盘")
	# 模型下拉（注入 2 条模型样例行：id/label/note 免费额度提示）
	gw.providers_cfg["providers"]["ark"]["models"] = [{"id": "ep-aaa", "label": "豆包·样例行A", "note": "新用户免费 50 万 tokens"}, {"id": "ep-bbb", "label": "豆包·样例行B", "note": "免费 10 万 tokens / 月"}]
	ui._refresh()
	check(ui._model_ids.size() == 3 and String(ui._model_ids[0]) == "ep-aaa" and String(ui._model_ids[2]) == "", "Ark 模型下拉：表有 models → 2 项 + 手填项")
	ui._model_opt.select(0)
	ui._on_model_selected(0)
	check(ui._model_edit.text == "ep-aaa" and ui._quota_lbl.text.contains("免费 50 万 tokens"), "选下拉模型 → 手填框同步 ep-aaa + 免费额度提示：" + ui._quota_lbl.text)
	ui._on_save_pressed()
	check(gw.current_model() == "ep-aaa", "选下拉模型后保存 → current_model=ep-aaa")
	gw.providers_cfg["providers"]["ark"]["models"] = []
	gw.reload_providers()
	check(gw.current_provider() == "ark" and gw.current_model() == "ep-aaa", "reload 后仍 ark / ep-aaa（user:// 覆盖持久化）")
	# 清除 Key
	ui._on_clear_key_pressed()
	check(String(gw.effective_conf().get("api_key", "")) == "" and ui._key_hint_lbl.text.contains("未设置"), "清除 Key：effective api_key 清空 + 提示未设置")
	check(ui.last_status.contains("已清除 ark 的已存 Key"), "一行状态：已清除 Key")
	# 无 key → 真实模式（非 manual）当前生效提示「未就绪：缺少 API Key」
	gw.manual_submit = false
	ui._refresh()
	check(ui._effective_lbl.text.contains("未就绪：缺少 API Key"), "当前生效提示（非 manual）：未就绪：缺少 API Key「" + ui._effective_lbl.text + "」")
	gw.manual_submit = true
	ui._refresh()
	# 测试连接：先缺 key → 未就绪提示（不发真请求）
	ui._on_test_pressed()
	check(ui.last_status.begins_with("✗ 未就绪：缺少 API Key"), "测试连接（缺 key）：一行 ✗ 未就绪提示，不发真请求")
	# 测试连接（manual 模式，带 key 但不进线程 → 不发真请求）
	ui._api_key_edit.text = FAKE_KEY
	ui._on_test_pressed()
	check(ui.last_status.begins_with("✗ 当前为离线/manual 模式"), "测试连接（manual）：一行 ✗ 离线提示，不发真请求")
	check(ui._api_key_edit.text == "", "测试连接保存后 Key 输入框清空（不回显明文）")
	# 模拟连接结果 ✓
	gw.connection_test_result.emit({"ok": true, "provider": "ark", "model": "ep-aaa", "lat_ms": 820, "status": 200, "tok_in": 12, "tok_out": 7, "usage_missing": false, "error": "", "raw_len": 48})
	check(ui.last_status.begins_with("✓ 连接成功 ark / ep-aaa · 820 ms · tokens 12+7=19"), "connection_test_result ✓ 文案：" + ui.last_status)
	check(bool(ui.last_test_result.get("ok", false)) == true and int(ui.last_test_result.get("lat_ms", 0)) == 820, "last_test_result 记录成功结果")
	# 模拟连接结果 ✗（401 / timeout / connect_err）
	gw.connection_test_result.emit({"ok": false, "provider": "ark", "model": "ep-aaa", "lat_ms": 135, "status": 401, "tok_in": 0, "tok_out": 0, "usage_missing": false, "error": "http_401", "raw_len": 60})
	check(ui.last_status.begins_with("✗ 连接失败：鉴权失败（http_401"), "connection_test_result ✗ 401 文案：" + ui.last_status)
	gw.connection_test_result.emit({"ok": false, "provider": "ark", "model": "ep-aaa", "lat_ms": 30012, "status": -1, "tok_in": 0, "tok_out": 0, "usage_missing": false, "error": "timeout", "raw_len": 0})
	check(ui.last_status.contains("超时"), "connection_test_result ✗ 超时文案：" + ui.last_status)
	check(ModelConfigUi.humanize_error("connect_err_25").begins_with("连不上"), "humanize_error(connect_err_*) → 连不上")
	check(ModelConfigUi.humanize_error("http_429").contains("限频"), "humanize_error(http_429) → 限频/额度不足")
	check(ModelConfigUi.humanize_error("http_404").contains("地址/模型不存在"), "humanize_error(http_404) → 地址/模型不存在")
	check(ui._status_lbl.clip_text == true, "状态 Label clip_text（一行，不撑爆面板）")
	# 恢复默认
	ui._on_reset_pressed()
	check(gw.current_provider() == "local" and gw.effective_conf().get("api_key", "") == "", "恢复默认 → provider=local / 无 key")
	var ov2_txt := FileAccess.get_file_as_string(ov_path)
	check(not ov2_txt.contains(FAKE_KEY), "恢复默认后 user:// 覆盖文件不含 key")
	check(ui.last_status.begins_with("已恢复默认"), "一行状态：已恢复默认")
	# key 不进状态标签 / 生效提示
	var ui_texts := ui._status_lbl.text + ui._effective_lbl.text + ui._key_hint_lbl.text + ui._api_key_edit.placeholder_text
	check(not ui_texts.contains(FAKE_KEY), "UI 状态/提示/占位文本不含明文 key")

	# ============================================================ §3 TokenLedgerUi
	print("-- §3 TokenLedgerUi 明细 / 汇总 / 清空本日二次确认")
	gw.ledger.append({"provider": "ark", "model": "ep-aaa", "prompt_tokens": 120, "completion_tokens": 30, "total_tokens": 150, "lat_ms": 800, "result": "ok", "usage_missing": false})
	gw.ledger.append({"provider": "ark", "model": "ep-aaa", "prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0, "lat_ms": 0, "result": "ok", "usage_missing": true})
	gw.ledger.append({"provider": "ark", "model": "ep-aaa", "lat_ms": 30000, "result": "timeout", "error": "timeout"})
	gw.ledger.append({"provider": "ark", "model": "ep-aaa", "lat_ms": 120, "result": "error", "error": "http_401"})
	var lui := TokenLedgerUi.new()
	lui.name = "TokenLedgerUiTest"
	root.add_child(lui)
	await process_frame
	lui.configure(gw)
	check(lui.toggle_keycode == 0, "TokenLedgerUi toggle_keycode 默认 0（键位留口）")
	var _ll_toggle := lui.get_node_or_null("TokenLedgerToggle") as Button
	check(_ll_toggle is Button and not _ll_toggle.visible, "S1-A #8：Token 流水常驻按钮存在但默认隐藏（入口收进 EscMenu 开发工具子页）")
	lui.open("test")
	check(lui.is_open() == true and lui.open_count == 1, "open 打开流水面板")
	check(lui.rows_shown == 4 and lui._rows_box.get_child_count() == 4, "明细行数 = 4（可滚 ScrollContainer 内 4 行）")
	check(lui._session_lbl.text.contains("本会话：调用 4 次（ok 2 / timeout 1 / error 1）"), "本会话汇总：" + lui._session_lbl.text)
	check(lui._session_lbl.text.contains("tokens 入 120 出 30 合计 150") and lui._session_lbl.text.contains("usage_missing 1"), "本会话 tokens/usage_missing 汇总")
	check(lui._session_lbl.text.contains("平均延迟 7730 ms") and lui._session_lbl.text.contains("最大 30000 ms"), "本会话延迟汇总（sum=30920/4=7730, max=30000）")
	check(lui._today_lbl.text.begins_with("本日(" + TokenLedger.today_str() + ")：调用 4 次"), "本日汇总：" + lui._today_lbl.text.substr(0, 40))
	# 最新一行（index 3 = error http_401）排在最上
	var top_lbl := lui._rows_box.get_child(0) as Label
	check(top_lbl != null and top_lbl.text.contains("ark/ep-aaa") and top_lbl.text.contains("error [http_401]"), "明细最新在上：%s" % (top_lbl.text if top_lbl != null else ""))
	var bottom_lbl := lui._rows_box.get_child(3) as Label
	check(bottom_lbl != null and bottom_lbl.text.contains("ok") and bottom_lbl.text.contains("tot 150"), "最旧一行含 ok / tot 150")
	# 清空本日：二次确认
	lui._on_clear_pressed()
	check(lui._confirm_clear == true and lui._clear_btn.text == "再点一次确认清空" and gw.ledger.read_rows(0, true).size() == 4, "第一次点清空：只进入确认态，不删数据")
	lui._on_clear_pressed()
	check(lui._confirm_clear == false and gw.ledger.read_rows(0, true).is_empty() and lui.rows_shown == 0, "第二次点清空：本日行清空")
	check(lui._session_lbl.text.contains("本会话：调用 4 次") and lui._today_lbl.text.contains("调用 0 次"), "清空后：本会话保留 4（内存）/ 本日归零（文件）")
	check(lui.status_text().begins_with("已清空本日流水 4 行"), "状态：已清空本日流水 4 行")
	check(lui._rows_box.get_child_count() == 1, "空态显示 1 行提示（本日暂无流水）")
	# 静态格式
	check(TokenLedgerUi.fmt_row({"ts": "2026-12-23T12:40:01+08:00", "provider": "ark", "model": "m", "prompt_tokens": 1, "completion_tokens": 2, "total_tokens": 3, "lat_ms": 45, "result": "ok"}).begins_with("12:40:01  ark/m  in 1 out 2 tot 3  45 ms  ok"), "fmt_row 时间取时分秒 + 字段顺序")

	# ============================================================ §4 key 不出现在证据
	print("-- §4 key 泄露检查（证据）")
	var lu_txt := JSON.stringify({"s1": ui._status_lbl.text, "s2": ui._effective_lbl.text, "s3": ui._key_hint_lbl.text, "s4": ui._api_key_edit.placeholder_text, "ledger_rows": gw.ledger.read_rows(0, false)})
	check(not lu_txt.contains(FAKE_KEY), "UI 文本 + 流水行序列化 grep 假 key：0 命中")
	if ev_dir != "":
		DirAccess.make_dir_recursive_absolute(ev_dir)
		var ev := {"test": "model_ui_test", "passes": passes, "fails": fails.duplicate(), "key_mask_sample": ModelConfigUi.mask_key(FAKE_KEY), "session_summary": lui._session_lbl.text, "today_summary": lui._today_lbl.text, "ledger_path": gw.ledger.path}
		var ev_path := ev_dir.path_join("model_ui_test.json")
		_write_text(ev_path, JSON.stringify(ev, "  "))
		var fh := FileAccess.open(ev_path, FileAccess.READ)
		var ev_txt := fh.get_as_text()
		fh.close()
		check(not ev_txt.contains(FAKE_KEY), "证据文件 grep 假 key：0 命中")

	# 收尾
	ui.queue_free()
	lui.queue_free()
	await process_frame
	gw.shutdown()
	root.remove_child(gw)
	gw.queue_free()
	stub.free()
	await process_frame
	print("== ARK MODEL UI TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		for f in fails:
			print("  [FAILED] " + String(f))
	quit(0 if fails.is_empty() else 1)

class StubProc extends ProcManager:
	var start_calls: int = 0
	func start_async() -> void:
		start_calls += 1