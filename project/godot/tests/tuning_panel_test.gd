extends SceneTree
## 全局调校面板 · 覆写层回归（host 2026-12-27 C；数据分离照旧）：
##   ① 覆写生效：set_num → GameTables 各低层 getter（状态/移速/伤害/exec_rules/rt/raid/再生/刷怪）返回覆写值，实时读取
##   ② 缺键不崩：未覆写键回落 config 真源值；user:// 坏 JSON → 覆写表置空不崩
##   ③ 恢复默认：reset_all() 清内存 + 删 user:// → 全部回落真源
##   ④ 持久化：save_to_user / load_from_user 往返一致；面板 spec 可构建（键与 getter 对齐）
##   ⑤ config 判据表零改动：覆写前后 config 文件内容逐字节一致
## 运行：Godot --headless --path project/godot --script res://tests/tuning_panel_test.gd

var passes: int = 0
var fails: Array[String] = []

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _initialize() -> void:
	call_deferred("_run")

func _finish() -> void:
	print("== RESULT: pass=%d fail=%d ==" % [passes, fails.size()])
	quit(0 if fails.is_empty() else 1)

func _run() -> void:
	print("== TUNING PANEL OVERRIDES TEST ==")
	var t := GameTables.get_shared()

	# ⑤ 基线：记录 config 判据表内容快照（覆写不得改真源）
	var cfg_files := ["s0_status.json", "s0_threat.json", "s1_world.json", "s1_raid.json", "s1_world_runtime.json"]
	var cfg_dir := GameTables.default_config_dir()
	var snapshot := {}
	for f in cfg_files:
		snapshot[f] = FileAccess.get_file_as_string(cfg_dir.path_join(String(f)))

	# ① 覆写生效（实时读取）
	TuningOverrides.reset_all()
	TuningOverrides.set_num("s0_status.hunger.decay_points_per_s", 0.05)
	check(is_equal_approx(t._st_float("hunger", "decay_points_per_s", 0.0222), 0.05), "覆写：饱食衰减 0.0222→0.05")
	TuningOverrides.set_num("s0_status.movement.player_px_s", 220.0)
	check(is_equal_approx(t.movement_px_s("player"), 220.0), "覆写：玩家移速→220")
	check(is_equal_approx(t.movement_px_s("partner"), 110.0), "未覆写键回落真源（搭子移速 110）")
	TuningOverrides.set_num("s0_threat.threat.player_unarmed_attack", 50.0)
	check(is_equal_approx(t.player_unarmed_attack(), 50.0), "覆写：玩家徒手伤害→50")
	TuningOverrides.set_num("s0_threat.threat.attack_damage_points", 20.0)
	check(is_equal_approx(t.threat_attack_damage(), 20.0), "覆写：威胁攻击伤害→20")
	TuningOverrides.set_num("s0_status.temp.night_decay_c_per_s", -0.1)
	check(is_equal_approx(t.night_decay_c_per_s(), -0.1), "覆写：夜寒→-0.1")
	TuningOverrides.set_num("s0_exec_rules.threat.spawn_cooldown_s", 3.0)
	check(is_equal_approx(t.exec_rule("threat", "spawn_cooldown_s", 999.0), 3.0), "覆写：exec_rules→3.0")
	TuningOverrides.set_num("s1_world_runtime.spawner.tick_interval_s", 2.0)
	check(is_equal_approx(t.rt_num("spawner", "tick_interval_s", 10.0), 2.0), "覆写：刷怪器 tick→2.0")
	TuningOverrides.set_num("s1_raid.raid.pre_warn_s", 30.0)
	check(is_equal_approx(float(t.raid_val("pre_warn_s", 60.0)), 30.0), "覆写：夜袭预警→30")
	TuningOverrides.set_num("s1_world.nodes.tree.regen_days", 5.0)
	check(t.s1_node_regen_days("tree") == 5, "覆写：树再生→5 天（取整）")
	TuningOverrides.set_num("s1_world.threat_spawn_s1.wander_max", 12.0)
	var sp := t.map_threat_spawn_cfg()
	check(int(sp.get("wander_max", 0)) == 12, "覆写：刷怪漫游上限→12")

	# ② 缺键不崩：未覆写键回落真源；reset 后回落
	TuningOverrides.set_num("s0_threat.threat.hp", 88.0)
	check(is_equal_approx(t.threat_hp(), 88.0), "覆写：威胁 HP→88")
	TuningOverrides.reset_all()
	check(is_equal_approx(t.threat_hp(), 60.0), "reset 后威胁 HP 回落真源 60")

	# ③④ 持久化往返 + 坏 JSON 不崩
	TuningOverrides.reset_all()
	TuningOverrides.set_num("s0_status.stamina.regen_points_per_s", 3.5)
	check(TuningOverrides.save_to_user(), "save_to_user 成功")
	TuningOverrides.get_shared().overrides = {}
	TuningOverrides.get_shared().load_from_user()
	check(is_equal_approx(TuningOverrides.num("s0_status.stamina.regen_points_per_s"), 3.5), "load 往返一致（3.5）")
	var upath := TuningOverrides.SAVE_PATH
	var gpath := ProjectSettings.globalize_path(upath)
	var f := FileAccess.open(gpath, FileAccess.WRITE)
	f.store_string("{bad json!!")
	f.close()
	TuningOverrides.get_shared().load_from_user()
	check(TuningOverrides.get_shared().overrides.is_empty(), "坏 JSON → 覆写表置空（缺键不崩）")
	check(is_equal_approx(t.stamina_regen_rate(), 1.5), "坏 JSON 后 getter 回落真源（体力回复 1.5）")
	TuningOverrides.reset_all()
	check(not FileAccess.file_exists(upath), "reset_all 删除 user:// 文件")

	# ④ 面板 spec 可构建（键与 getter 对齐；纯逻辑，不建 UI 节点）
	var panel := TuningPanel.new()
	var specs: Array = panel._specs()
	check(specs.size() >= 15, "面板 spec 数量=%d（应 ≥15）" % specs.size())
	var sp_keys_ok := true
	for s in specs:
		var k := String(s["key"])
		if k.begins_with("s1_world.threat_spawn_s1."):
			var sk := k.trim_prefix("s1_world.threat_spawn_s1.")
			if not sp.has(sk):
				sp_keys_ok = false
	panel.free()
	check(sp_keys_ok, "面板 spec 刷怪键与表字段对齐")
	check(specs.size() > 0 and String(specs[0]["key"]) == "s0_event.day_cycle.day_length_s", "面板时间键首位（日长）")

	# ⑤ config 判据表零改动
	var unchanged := true
	for f2 in cfg_files:
		if FileAccess.get_file_as_string(cfg_dir.path_join(String(f2))) != snapshot[f2]:
			unchanged = false
	check(unchanged, "config 判据表零改动（5 张表逐字节一致）")

	_finish()
