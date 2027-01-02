extends SceneTree
## S1-A #4/#7/#8 HUD 验收测试（headless，不打真网）。
## 覆盖：35℃ 失温提示文案/一次性/60s 冷却/回升重武装；时段表盘格式（白昼/夜晚）+ 进度环 fraction 单调 + 昼夜颜色取自表；
##      三层文案（搭子/锁定不带内部宏 id 尾巴）；反馈行 toast 自动消失；天黑前 60s 边缘压暗保留。
## 运行：Godot --headless --path project/godot --script res://tests/s1_hud_test.gd -- --evidence=<dir>

var passes: int = 0
var fails: Array = []
var ev_dir: String = ""
var project_dir: String = ""

var hud: S0Hud = null
var ev0: EventV0 = null
var player: PlayerEntity = null
var partner: PartnerEntity = null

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
	project_dir = ProcManager.default_project_dir()
	GameTables.reload_shared(project_dir)
	print("== S1 HUD TEST ==")

	hud = S0Hud.new()
	root.add_child(hud)
	await process_frame

	ev0 = EventV0.new()
	ev0.configure(null, null, null, null, null, null, null, null, project_dir)
	ev0.enabled = false
	ev0.auto_time = false
	root.add_child(ev0)
	await process_frame
	hud.bind_events(ev0)

	player = PlayerEntity.new()
	player.state = {"hp": 100.0, "hunger": 80.0, "stamina": 100.0, "temp": 36.5}
	partner = PartnerEntity.new()
	hud.bind(player, partner, {})

	var tbl := GameTables.get_shared()

	# ============================================================ §1 35℃ 失温一次性提示
	print("-- §1 35℃ 失温提示：文案 / 一次性 / 冷却 / 回升重武装")
	hud._refresh_stats()
	check(hud.get_shiver_tip_state() == "armed", "初始 36.5℃：提示状态 armed")
	check(hud.get_shiver_tip_count() == 0, "初始：提示计数 0")
	check(hud.get_shiver_tip_text() == "", "初始：提示文案为空")

	player.state["temp"] = 34.5
	hud._refresh_stats()
	check(hud.get_shiver_tip_count() == 1, "降到 34.5℃：提示计数 1（同一次失温只提示一次）")
	check(hud.get_shiver_tip_text() == tbl.visual_str(["hud", "shiver_tip_text"], "在发抖，快生火"), "提示文案读表 shiver_tip_text：「%s」" % hud.get_shiver_tip_text())
	check(hud.get_shiver_tip_state() == "active", "刚提示：状态 active")

	hud._refresh_stats()
	check(hud.get_shiver_tip_count() == 1, "仍低于阈值：不重复提示（计数仍 1）")
	check(hud.get_shiver_tip_state() == "cooldown", "冷却中：状态 cooldown")

	# 冷却 60s 后仍低于阈值 → 可再次提示
	hud._shiver_last_fire_s = Time.get_ticks_msec() / 1000.0 - 61.0
	hud._refresh_stats()
	check(hud.get_shiver_tip_count() == 2, "冷却 60s 后仍失温：可再提示（计数 2）")

	# 回升到阈值以上 → 重新武装
	player.state["temp"] = 36.5
	hud._refresh_stats()
	check(hud.get_shiver_tip_state() == "armed", "回升 36.5℃：重新武装 armed")
	check(hud.get_shiver_tip_text() == "", "回升后：提示文案清空")
	check(hud.get_shiver_tip_count() == 2, "回升不增加计数（仍 2）")

	# 再次失温 → 再次提示
	player.state["temp"] = 34.0
	hud._refresh_stats()
	check(hud.get_shiver_tip_count() == 3, "重新武装后再失温：再次提示（计数 3）")

	# 体温条闪烁语义保留（<35℃ flashing=true）
	var flash: Dictionary = hud.get_temp_flash_state()
	check(bool(flash.get("flashing", false)) == true and float(flash.get("below", 0.0)) == tbl.frostbite_below_c(), "temp 条闪烁状态保留：flashing=true / below=%.1f℃" % tbl.frostbite_below_c())

	# ============================================================ §2 时段表盘 + 进度环
	print("-- §2 表盘格式（白昼/夜晚 mm:ss）+ 进度环 fraction + 昼夜颜色")
	ev0.time_s = 60.0
	hud._refresh_day()
	check(hud.get_dial_period() == "day", "tod=60：时段 day")
	check(hud.get_dial_text() == "白昼 04:00", "tod=60：表盘「白昼 04:00」（剩 240s）")
	check(absf(hud.get_dial_remaining_s() - 240.0) < 0.01, "tod=60：剩余 240s")
	check(absf(hud.get_ring_fraction() - 0.8) < 0.001, "tod=60：环 fraction=0.8（240/300）")
	var day_col := tbl.visual_color_hex(["hud", "dial_color_day"], "#F4E2B0")
	check(hud.get_dial_color() == day_col, "白昼表盘颜色取表 dial_color_day")

	ev0.time_s = 360.0
	hud._refresh_day()
	check(hud.get_dial_period() == "night", "tod=360：时段 night")
	check(hud.get_dial_text() == "夜晚 02:00", "tod=360：表盘「夜晚 02:00」（剩 120s）")
	check(absf(hud.get_dial_remaining_s() - 120.0) < 0.01, "tod=360：剩余 120s")
	check(absf(hud.get_ring_fraction() - 120.0 / 180.0) < 0.001, "tod=360：环 fraction≈0.667（120/180）")
	var night_col := tbl.visual_color_hex(["hud", "dial_color_night"], "#9FB0D8")
	check(hud.get_dial_color() == night_col, "夜晚表盘颜色取表 dial_color_night")

	# 环 fraction 随时段推进单调下降（夜晚 310→350）
	ev0.time_s = 310.0
	hud._refresh_day()
	var frac1 := hud.get_ring_fraction()
	ev0.time_s = 350.0
	hud._refresh_day()
	var frac2 := hud.get_ring_fraction()
	check(frac2 < frac1, "环 fraction 随时段推进单调下降（%.3f → %.3f）" % [frac1, frac2])

	# 天黑前 60s 边缘压暗保留
	ev0.time_s = 295.0
	hud._refresh_day()
	check(hud.get_edge_dim_alpha() > 0.0, "tod=295（天黑前 5s）：边缘压暗 alpha>0（get_edge_dim_alpha 保留）")
	ev0.time_s = 100.0
	hud._refresh_day()
	check(hud.get_edge_dim_alpha() == 0.0, "tod=100：边缘压暗 alpha=0")

	# ============================================================ §3 三层文案：不带内部宏 id 尾巴
	print("-- §3 玩家可见文案：搭子 / 锁定不带 (M_) 内部 id")
	check(hud.get_partner_text() == "搭子：跟随", "搭子文案「搭子：跟随」（无 (M_FOLLOW) 尾巴）")
	check(not hud.get_partner_text().contains("(M_"), "搭子文案不含 (M_ 内部宏 id")

	hud.set_lock("rock_01")
	check(hud.get_lock_text() == "锁定：焦壳岩", "锁定名词表命中：「锁定：焦壳岩」（不裸 rock_01）")
	hud.set_lock("unknown_99")
	check(hud.get_lock_text() == "锁定：已锁定", "锁定名词表未命中：「锁定：已锁定」")
	hud.set_lock("")
	check(hud.get_lock_text() == "锁定：—", "解除锁定：「锁定：—」")

	var all_txt := hud.get_partner_text() + hud.get_lock_text() + hud.get_dial_text() + hud.get_day_text()
	check(not all_txt.contains("M_"), "HUD 可见文本整体 grep M_：0 命中")

	# ============================================================ §4 反馈行 toast（事件驱动，到期回落）
	print("-- §4 反馈行 toast：show_toast / 到期自动回落")
	hud.show_toast("测试 toast", 100)
	check(hud.get_toast_text() == "测试 toast", "show_toast 写入反馈行")
	hud._toast_until_ms = Time.get_ticks_msec() - 1
	hud._tick_toast()
	check(hud.get_toast_text() == "", "toast 到期后自动回落（文案清空）")

	# ============================================================ 证据落盘
	if ev_dir != "":
		DirAccess.make_dir_recursive_absolute(ev_dir)
		var ev := {
			"test": "s1_hud_test",
			"passes": passes,
			"fails": fails.duplicate(),
			"shiver": {"count": hud.get_shiver_tip_count(), "state": hud.get_shiver_tip_state(), "text": hud.get_shiver_tip_text()},
			"dial": {"period": hud.get_dial_period(), "text": hud.get_dial_text(), "remaining_s": hud.get_dial_remaining_s(), "ring_fraction": hud.get_ring_fraction()},
			"partner_text": hud.get_partner_text(),
			"lock_text": hud.get_lock_text(),
		}
		_write_text(ev_dir.path_join("s1_hud_test.json"), JSON.stringify(ev, "  "))

	print("== S1 HUD TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		for f in fails:
			print("  [FAILED] " + String(f))
	quit(0 if fails.is_empty() else 1)
