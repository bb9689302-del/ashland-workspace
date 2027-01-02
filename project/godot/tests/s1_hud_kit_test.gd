extends SceneTree
## S1 收口 C2 · A-074 HUD 9-slice Kit v1 + R-073 HUD 侧缺口验收测试（headless）。
## 覆盖：
##  §1 29 张 Kit 资产存在 + bytes/sha256 对账（asset_entries_needed.json ↔ kit_manifest.json ↔ 盘上文件）
##  §2 Kit 贴图在 HUD 节点树生效（顶栏/快捷栏槽/反馈条/受损清单底板 StyleBoxTexture；四值图标 TextureRect 在位）
##  §3 受损清单：点击修补 / 上移下移改序 / 一键追踪 / 8s 修补进度 / 搭子代修进度 / 键盘选择接口
##  §4 夜袭预警方向扇形：active + deg + arc_deg（读表，缺省 56）+ label；非 warn 隐藏
##  §5 Esc 菜单面板 / 按钮挂 Kit 贴图
## 运行：Godot --headless --path project/godot --script res://tests/s1_hud_kit_test.gd -- --evidence=<dir>

var passes: int = 0
var fails: Array = []
var ev_dir: String = ""

var hud: S0Hud = null

class StubBase extends RefCounted:
	var buildings: Dictionary = {}
	var targets: Array = []
	var repair_calls: Array = []
	var repairing: Dictionary = {"active": false, "id": "", "elapsed": 0.0, "seconds": 0.0}
	func guide_state() -> Dictionary:
		return {"text": ""}
	func repair_targets() -> Array:
		return targets.duplicate(true)
	func start_repair(id: String, by: String = "player") -> Dictionary:
		repair_calls.append({"id": id, "by": by})
		repairing = {"active": true, "id": id, "elapsed": 0.0, "seconds": 8.0}
		return {"ok": true, "reason": "ok", "seconds": 8.0, "text": "修补中：木墙"}
	func repairing_info() -> Dictionary:
		return repairing.duplicate(true)

class StubCrafting extends RefCounted:
	var tracked: Array = []
	var track_calls: Array = []
	func track(rid: String) -> Dictionary:
		track_calls.append(rid)
		if not tracked.has(rid):
			tracked.append(rid)
		return {"ok": true, "reason": "ok", "tracked": true, "id": rid, "count": tracked.size()}

class StubRaid extends RefCounted:
	var info: Dictionary = {"active": false, "direction_deg": 0.0, "dir_label": ""}
	func warn_info() -> Dictionary:
		return info.duplicate(true)
	func hud_state() -> Dictionary:
		return {"banner": "", "bars": []}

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

func _sha256_of(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var data := f.get_buffer(f.get_length())
	f.close()
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(data)
	return hc.finish().hex_encode()

func _style_tex(c: Control, slot: String) -> Texture2D:
	var sb: StyleBox = c.get_theme_stylebox(slot)
	if sb is StyleBoxTexture:
		return (sb as StyleBoxTexture).texture
	return null

func _first_button(n: Node) -> Button:
	if n is Button:
		return n
	for c in n.get_children():
		var b := _first_button(c)
		if b != null:
			return b
	return null

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=", true, 1)[1]
	GameTables.reload_shared(ProcManager.default_project_dir())
	print("== S1 HUD KIT TEST ==")

	hud = S0Hud.new()
	root.add_child(hud)
	await process_frame

	# ============================================================ §1 资产存在 + sha/bytes 对账
	print("-- §1 29 张 Kit 资产：存在 / bytes / sha256 对账")
	var entries_path := ProjectSettings.globalize_path("res://").path_join("..").path_join("qa/gates/S1_CLOSE_20261223/hud/asset_entries_needed.json").simplify_path()
	var entries_doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(entries_path))
	check(entries_doc is Dictionary, "asset_entries_needed.json 可解析")
	var entries: Array = (entries_doc as Dictionary).get("entries", [])
	check(entries.size() == 29, "登记条目共 29 张（实际 %d）" % entries.size())
	check(String((entries_doc as Dictionary).get("group", "")) == "s1_hud_kit_v1", "group=s1_hud_kit_v1")

	var man: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://assets/jintu/ui/kit_manifest.json"))
	check(man is Dictionary, "kit_manifest.json 可解析")
	var man_names: Array = []
	for sec in ["nine_slice", "icons"]:
		for k in ((man as Dictionary)[sec] as Dictionary).keys():
			man_names.append(String(k))

	var entry_by_path: Dictionary = {}
	for e in entries:
		entry_by_path[String((e as Dictionary).get("path", ""))] = e

	var asset_ok := true
	var sha_bad: Array = []
	for name in man_names:
		var rel: String = "res://assets/jintu/ui/" + name
		if not entry_by_path.has(rel):
			asset_ok = false
			sha_bad.append("missing entry " + name)
			continue
		var e: Dictionary = entry_by_path[rel]
		if not FileAccess.file_exists(rel):
			asset_ok = false
			sha_bad.append("disk missing " + name)
			continue
		var f := FileAccess.open(rel, FileAccess.READ)
		var disk_bytes := f.get_length()
		f.close()
		if int(e.get("bytes", -1)) != int(disk_bytes):
			asset_ok = false
			sha_bad.append("bytes %s %d!=%d" % [name, int(e.get("bytes", -1)), disk_bytes])
		var disk_sha := _sha256_of(rel)
		if String(e.get("sha256", "")) != disk_sha:
			asset_ok = false
			sha_bad.append("sha " + name)
	check(asset_ok, "29 张盘上文件 bytes/sha256 与登记一致%s" % ("" if sha_bad.is_empty() else "；异常：" + str(sha_bad)))

	# 每张都能作为贴图加载
	var load_ok := true
	var load_bad: Array = []
	for rel in entry_by_path.keys():
		var t: Texture2D = load(String(rel))
		if t == null:
			load_ok = false
			load_bad.append(String(rel))
	check(load_ok, "29 张贴图均可被引擎加载%s" % ("" if load_bad.is_empty() else "；异常：" + str(load_bad)))

	# ============================================================ §2 Kit 贴图在 HUD 节点树生效
	print("-- §2 HUD 节点树：顶栏 / 槽位 / 反馈条 / 清单底板 / 四值图标 挂 Kit")
	var top_panel: Panel = hud.get_child(0) as Panel
	var top_tex := _style_tex(top_panel, "panel")
	check(top_tex != null and String(top_tex.resource_path).ends_with("panel.png"), "顶栏底板 StyleBoxTexture=panel.png（%s）" % String(top_tex.resource_path if top_tex != null else "null"))

	var slot_tex: Texture2D = null
	for s in hud._hotbar_slots:
		slot_tex = _style_tex((s as Dictionary)["panel"], "panel")
		if slot_tex != null:
			break
	check(slot_tex != null and String(slot_tex.resource_path).begins_with("res://assets/jintu/ui/slot_"), "快捷栏槽位底板 StyleBoxTexture=slot_*.png（%s）" % String(slot_tex.resource_path if slot_tex != null else "null"))

	# 反馈条底板（1248×36）
	var fb_tex: Texture2D = null
	for c in hud.get_children():
		if c is Panel and (c as Panel).size == Vector2(1248, 36):
			fb_tex = _style_tex(c as Panel, "panel")
			break
	check(fb_tex != null, "反馈条底板挂 Kit panel.png")

	var repair_tex := _style_tex(hud._repair_bg, "panel")
	check(repair_tex != null and String(repair_tex.resource_path).ends_with("panel_inset.png"), "受损清单底板 StyleBoxTexture=panel_inset.png（%s）" % String(repair_tex.resource_path if repair_tex != null else "null"))

	# 四值图标 TextureRect 前置（保留原 Label 文本与命名）
	var stat_icons: Array = []
	for c in top_panel.get_children():
		if c is TextureRect and (c as TextureRect).texture != null:
			var rp: String = String((c as TextureRect).texture.resource_path)
			if rp.begins_with("res://assets/jintu/ui/icon_"):
				stat_icons.append(c)
	check(stat_icons.size() == 4, "四值图标 TextureRect 共 4 个（实际 %d）" % stat_icons.size())
	var icon_tex_ok := true
	for ic in stat_icons:
		if (ic as TextureRect).texture == null:
			icon_tex_ok = false
	check(icon_tex_ok, "4 个四值图标贴图均在位")
	# 原 Label 文本保留
	check(hud.get_stat_text("hp").begins_with("生命"), "生命 Label 文本保留（%s）" % hud.get_stat_text("hp"))
	check(hud.get_stat_text("temp").begins_with("体温"), "体温 Label 文本保留（%s）" % hud.get_stat_text("temp"))

	# ============================================================ §3 受损清单交互
	print("-- §3 受损清单：点击修补 / 改序 / 追踪 / 进度 / 代修 / 键盘接口")
	var base := StubBase.new()
	var craft := StubCrafting.new()
	var raid_stub := StubRaid.new()
	base.targets = [
		{"id": "wall_wood", "kind": "wall_wood", "name": "木墙", "hp": 30.0, "hp_max": 100.0, "missing": {"wood": 2}},
		{"id": "campfire", "kind": "campfire", "name": "营火", "hp": 50.0, "hp_max": 100.0, "missing": {"stone": 1}},
	]
	hud.s1_base = base
	hud.crafting = craft
	hud.raid = raid_stub

	var opened := hud.open_repair_panel(1)
	check(bool(opened.get("visible", false)) and (opened.get("items", []) as Array).size() == 2, "打开受损清单：2 件")
	var st := hud.get_repair_panel_state()
	check(bool(st.get("visible", false)) and (st.get("items", []) as Array).size() == 2, "get_repair_panel_state：visible / items=2")

	# 点击修补 → 调 s1_base.start_repair，反馈走 set_feedback
	var rr: Dictionary = hud.click_repair("wall_wood")
	check(bool(rr.get("ok", false)), "click_repair(wall_wood) → start_repair ok")
	check(base.repair_calls.size() == 1 and String(base.repair_calls[0].get("id", "")) == "wall_wood", "start_repair 调用 id=wall_wood（by=player）")
	check(hud.get_feedback_text() != "", "修补结果反馈已写入反馈条")

	# 上移/下移改序（仅 HUD 显示序 overlay）
	var mv: Dictionary = hud.move_repair("wall_wood", 1)
	check(bool(mv.get("ok", false)), "move_repair(wall_wood,+1) ok")
	var order: Array = (hud.get_repair_panel_state().get("items", []) as Array)
	check(String((order[0] as Dictionary).get("id", "")) == "campfire", "下移后首位=营火")
	mv = hud.move_repair("wall_wood", -1)
	order = (hud.get_repair_panel_state().get("items", []) as Array)
	check(String((order[0] as Dictionary).get("id", "")) == "wall_wood", "上移后首位=木墙")

	# 一键追踪 → crafting.track(kind)
	var tr: Dictionary = hud.track_repair("wall_wood")
	check(bool(tr.get("ok", false)), "track_repair(wall_wood) ok")
	check(craft.track_calls.size() == 1 and String(craft.track_calls[0]) == "wall_wood", "crafting.track(kind=wall_wood) 已调用")
	check(String(hud.get_repair_panel_state().get("tracked_id", "")) == "wall_wood", "本地追踪高亮 id=wall_wood")

	# 8s 修补进度渲染
	base.repairing = {"active": true, "id": "campfire", "elapsed": 4.0, "seconds": 8.0}
	hud._sync_repair_state()
	hud._refresh_repair_status()
	var status_txt: String = hud._repair_status.text
	check(status_txt.contains("修补中") and status_txt.contains("4.0/8.0"), "修补进度文案「修补中 营火 4.0/8.0 s」（%s）" % status_txt)

	# 搭子代修进度（main 侧接线：get_repair_job_state → set_partner_repair_state）
	hud.set_partner_repair_state({"active": true, "id": "campfire", "pos": Vector2(1.0, 2.0)})
	status_txt = hud._repair_status.text
	check(status_txt.contains("搭子代修中") and status_txt.contains("营火"), "搭子代修文案「搭子代修中：营火」（%s）" % status_txt)
	var pr: Dictionary = hud.get_repair_panel_state().get("partner_repair", {})
	check(bool(pr.get("active", false)) and String(pr.get("id", "")) == "campfire", "partner_repair 状态快照 active/id=campfire")

	# 键盘选择接口
	var sel: Dictionary = hud.select_repair(1)
	check(bool(sel.get("ok", false)) and int(sel.get("index", -1)) == 1, "select_repair(1) 选中索引 1")
	sel = hud.move_selected_repair(-1)
	check(bool(sel.get("ok", false)), "move_selected_repair(-1) 键盘改序 ok")
	var ar: Dictionary = hud.activate_selected_repair()
	check(bool(ar.get("ok", false)), "activate_selected_repair() 键盘确认修补 ok")

	# ============================================================ §4 夜袭预警方向扇形
	print("-- §4 预警方向扇形：active / deg / arc_deg 读表 / label；非 warn 隐藏")
	raid_stub.info = {"active": true, "direction_deg": 135.0, "dir_label": "东南"}
	hud._sync_warn_sector()
	var ws: Dictionary = hud.get_warn_sector()
	check(bool(ws.get("active", false)), "warn active=true")
	check(absf(float(ws.get("deg", 0.0)) - 135.0) < 0.001, "方向角 deg=135（%s）" % str(ws.get("deg", 0.0)))
	check(absf(float(ws.get("arc_deg", 0.0)) - GameTables.get_shared().raid_warn_arc_deg()) < 0.001, "弧宽 arc_deg 读表=%.1f" % GameTables.get_shared().raid_warn_arc_deg())
	check(String(ws.get("label", "")) == "东南", "方向 label=东南")
	check(absf(GameTables.get_shared().raid_warn_arc_deg() - 56.0) < 0.001, "表缺省回退 56.0°（实得 %.1f）" % GameTables.get_shared().raid_warn_arc_deg())

	raid_stub.info = {"active": false, "direction_deg": 0.0, "dir_label": ""}
	hud._sync_warn_sector()
	ws = hud.get_warn_sector()
	check(not bool(ws.get("active", false)), "非 warn 态：扇形隐藏（active=false）")

	# ============================================================ §5 Esc 菜单挂 Kit
	print("-- §5 Esc 菜单：面板 / 按钮挂 Kit 贴图")
	var esc := EscMenu.new()
	root.add_child(esc)
	await process_frame
	esc.configure(hud, null, null)
	esc.open()
	var esc_panel_tex := _style_tex(esc._panel, "panel")
	check(esc_panel_tex != null and String(esc_panel_tex.resource_path).ends_with("panel.png"), "Esc 面板底板 StyleBoxTexture=panel.png")
	var esc_btn: Button = _first_button(esc._panel)
	check(esc_btn != null, "Esc 菜单存在按钮")
	if esc_btn != null:
		var bn: StyleBox = esc_btn.get_theme_stylebox("normal")
		check(bn is StyleBoxTexture and (bn as StyleBoxTexture).texture != null, "Esc 按钮 normal 挂 Kit btn_*.png")
	esc.close()

	# ============================================================ 证据落盘
	if ev_dir != "":
		DirAccess.make_dir_recursive_absolute(ev_dir)
		var ev := {
			"test": "s1_hud_kit_test",
			"passes": passes,
			"fails": fails.duplicate(),
			"asset_entries": entries.size(),
			"repair_state": hud.get_repair_panel_state(),
			"warn_sector": hud.get_warn_sector(),
		}
		_write_text(ev_dir.path_join("s1_hud_kit_test.json"), JSON.stringify(ev, "  "))

	print("== S1 HUD KIT TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
	if not fails.is_empty():
		for f in fails:
			print("  [FAILED] " + String(f))
	quit(0 if fails.is_empty() else 1)
