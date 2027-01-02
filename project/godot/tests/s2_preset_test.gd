extends SceneTree
## T-089 搭子预设断言（host 验收口径全覆盖）：
##   A. 6/7 全在：persona.json 6 卡 + companion_skins.json 7 形象 + 14 张图全部在仓
##   B. 默认 + 持久化：首局默认 persona_generic + survivalist；s2_preset 分节写→读回读一致；角色名自由命名优先
##   C. 全可选 + 独立：6/7 全部可选；persona 与 skin 互不覆盖；非法 id / provider 名 id 拒绝
##   D. 无 provider 名：人设/形象 id + 文案 + 状态串不含任何 provider 名；言行通道诚实标注 pending_card_prompt
##   E. HUD 切换：头像贴图随形象切换、人设名/言行状态随选择变化
##   F. PresetUi：6+7 同一步选、选中态=存档值、确认才生效并落盘、Esc 设置页可再换
## 运行：godot --headless --path project/godot --script res://tests/s2_preset_test.gd -- --save-dir=<abs tmp dir> [--evidence=<dir>]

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

func _run() -> void:
	print("== T-089 s2_preset_test（全在/默认/持久化/可选/独立/无provider名/HUD切换/预设界面）==")
	var dir := ""
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--save-dir="):
			dir = String(a).substr("--save-dir=".length())
	if dir == "":
		dir = "user://save_test_t089"
	DirAccess.remove_absolute(dir.path_join(SaveManager.SAVE_FILE))
	DirAccess.remove_absolute(dir.path_join(SaveManager.SAVE_FILE) + ".tmp")

	var tbl := GameTables.get_shared()

	# ---------------- A. 6/7 全在（表 + 素材文件）
	print("-- A. 全在")
	var p_ids: Array = tbl.persona_cards().map(func(c): return String((c as Dictionary).get("id", "")))
	check(p_ids.size() == 6, "persona.json 人设卡 = 6（实测 %d）" % p_ids.size())
	var expect_p := ["persona_generic", "persona_sunyou", "persona_laobing", "persona_bailan", "persona_junshi", "persona_fengyu"]
	var p_missing: Array = []
	for pid in expect_p:
		if not p_ids.has(String(pid)):
			p_missing.append(pid)
	check(p_missing.is_empty(), "6 卡 id 与真源表一致（无自造；缺：%s）" % str(p_missing))
	check(tbl.persona_default_id() == "persona_generic", "默认人设 = persona_generic（表 default_card）")
	var s_ids: Array = tbl.skin_ids()
	check(s_ids.size() == 7, "companion_skins.json 形象 = 7（实测 %d）" % s_ids.size())
	var expect_s := ["archivist", "scout", "mechanic", "crafter", "explorer", "botanist", "survivalist"]
	var s_missing: Array = []
	for sid in expect_s:
		if not s_ids.has(String(sid)):
			s_missing.append(sid)
	check(s_missing.is_empty(), "7 形象 id 与真源表一致（无自造；缺：%s）" % str(s_missing))
	check(tbl.skin_default_id() == "survivalist", "默认形象 = survivalist（host T-089 口径）")
	var img_ok := true
	var img_missing: Array = []
	for sid in expect_s:
		var s: Dictionary = tbl.skin(String(sid))
		for k in ["avatar", "front"]:
			var path := String(s.get(k, ""))
			if path == "" or not FileAccess.file_exists(path):
				img_ok = false
				img_missing.append(path)
	check(img_ok, "7 形象 avatar+front 共 14 张全部在仓（缺失：%s）" % str(img_missing))
	var sprite_all_null := true
	for sid in expect_s:
		var s2: Dictionary = tbl.skin(String(sid))
		if s2.get("sprite", null) != null:
			sprite_all_null = false
	check(sprite_all_null, "sprite 槽保持 null（战斗 8 向沿用现有，不拿静态 front 冒充动效）")

	# ---------------- B. 默认 + 持久化
	print("-- B. 默认 + 持久化")
	var sm := SaveManager.new(dir)
	var ps := PersonaState.new()
	ps.configure(sm, tbl)
	var rl := sm.load_from_disk()
	check(String(rl.get("status", "")) == "fresh", "首启无档 → fresh")
	ps.restore_from_save()
	check(ps.persona_id == "persona_generic" and ps.skin_id == "survivalist", "默认 persona_generic + survivalist")
	check(ps.display_name() == "AI 队友", "角色名留空 → 人设卡 display_name「AI 队友」")
	check(ps.set_persona("persona_junshi"), "set_persona 毒舌军师 ok")
	check(ps.set_skin("archivist"), "set_skin 档案/知识管理 ok")
	ps.set_partner_name("  老墨  ")
	check(ps.partner_name == "老墨", "角色名去边缘空白")
	check(bool(sm.save_to_disk(1000).get("ok", false)), "s2_preset 分节落盘 ok")
	var sm2 := SaveManager.new(dir)
	var ps2 := PersonaState.new()
	ps2.configure(sm2, tbl)
	var rl2 := sm2.load_from_disk()
	check(String(rl2.get("status", "")) == "ok", "读档 status ok")
	ps2.restore_from_save()
	check(ps2.persona_id == "persona_junshi", "persona_id 持久化回读一致")
	check(ps2.skin_id == "archivist", "skin_id 持久化回读一致")
	check(ps2.partner_name == "老墨", "角色名持久化回读一致")
	check(ps2.display_name() == "老墨", "自由命名优先于 display_name")

	# ---------------- C. 全可选 + 独立
	print("-- C. 全可选 + 独立")
	var all_ok := true
	for pid in expect_p:
		if not ps2.set_persona(String(pid)):
			all_ok = false
	check(all_ok, "6 人设卡全部可选")
	all_ok = true
	for sid in expect_s:
		if not ps2.set_skin(String(sid)):
			all_ok = false
	check(all_ok, "7 形象全部可选")
	ps2.set_persona("persona_generic")
	ps2.set_skin("scout")
	check(ps2.persona_id == "persona_generic" and ps2.skin_id == "scout", "先人设后形象互不覆盖")
	ps2.set_persona("persona_bailan")
	check(ps2.persona_id == "persona_bailan" and ps2.skin_id == "scout", "换人设不动形象（独立）")
	ps2.set_skin("mechanic")
	check(ps2.persona_id == "persona_bailan" and ps2.skin_id == "mechanic", "换形象不动人设（独立）")
	check(not ps2.set_persona("persona_nonexistent"), "非法 persona_id 拒绝")
	check(not ps2.set_skin("chatgpt"), "provider 名作为 skin_id 拒绝（不在 7 形象表）")
	check(ps2.persona_id == "persona_bailan" and ps2.skin_id == "mechanic", "拒绝后现状不变")

	# ---------------- D. 无 provider 名 + 言行通道诚实标注
	print("-- D. 无 provider 名")
	var forbidden := ["chatgpt", "openai", "kimi", "claude", "gemini", "grok", "qwen", "deepseek", "ollama"]
	var texts: Array = []
	for c in tbl.persona_cards():
		var cd: Dictionary = c as Dictionary
		texts.append(String(cd.get("id", "")))
		texts.append(String(cd.get("display_name", "")))
		texts.append(String(cd.get("identity", "")))
	for sid in expect_s:
		texts.append(String(sid))
	var st: Dictionary = ps2.get_state()
	texts.append(JSON.stringify(st))
	var hit := ""
	for t in texts:
		var low := String(t).to_lower()
		for f in forbidden:
			if low.contains(String(f)):
				hit = String(f)
				break
		if hit != "":
			break
	check(hit == "", "人设/形象 id+文案+状态串无 provider 名（命中：%s）" % hit)
	check(String(st.get("channel_status", "")) == "pending_card_prompt", "言行通道状态 = pending_card_prompt（诚实待接）")
	check(String(st.get("channel_note", "")).contains("待接"), "言行通道文案含「待接」")
	check(String(st.get("persona_id", "")) != "", "persona_id 真实写入状态（非 UI 假选）")

	# ---------------- E. HUD 头像/人设名/言行状态切换
	print("-- E. HUD 切换")
	var hud := S0Hud.new()
	root.add_child(hud)
	var r1: Dictionary = hud.set_partner_identity(String(tbl.skin("archivist").get("avatar", "")), "老墨", PersonaState.CHANNEL_NOTE)
	check(bool(r1.get("ok", false)) and bool(r1.get("has_tex", false)), "HUD 头像贴图加载（archivist avatar）")
	check(String(hud.get_partner_identity_state().get("avatar_path", "")).contains("archivist"), "HUD 头像路径 = archivist")
	check(String(hud.get_partner_identity_state().get("name", "")) == "老墨", "HUD 人设名=自由命名")
	var r2: Dictionary = hud.set_partner_identity(String(tbl.skin("scout").get("avatar", "")), "AI 队友", PersonaState.CHANNEL_NOTE)
	check(bool(r2.get("has_tex", false)), "HUD 头像贴图加载（scout avatar）")
	check(String(hud.get_partner_identity_state().get("avatar_path", "")).contains("scout"), "HUD 头像路径切换 = scout")
	check(String(hud.get_partner_identity_state().get("status", "")).contains("待接"), "HUD 言行状态诚实标注待接")

	# ---------------- F. PresetUi（6+7 同一步选 / 选中态 / 确认生效 / Esc 入口）
	print("-- F. PresetUi")
	var ui := PresetUi.new()
	root.add_child(ui)
	ui.configure(ps2, hud)
	ui.open("test")
	check(ui.is_open(), "PresetUi open")
	var us: Dictionary = ui.get_state()
	check((us.get("persona_options", []) as Array).size() == 6, "预设界面人设卡 6 张（与人设区同一步）")
	check((us.get("skin_options", []) as Array).size() == 7, "预设界面形象卡 7 张（与形象区同一步）")
	check(bool(us.get("has_name_input", false)), "角色名输入框在位")
	check(String(us.get("pending_persona", "")) == "persona_bailan", "打开选中态=当前人设（存档值）")
	check(String(us.get("pending_skin", "")) == "mechanic", "打开选中态=当前形象（存档值）")
	ui.click_persona("persona_fengyu")
	ui.click_skin("survivalist")
	ui.set_name_input("疯鱼本鱼")
	check(String((ui.get_state() as Dictionary).get("pending_persona", "")) == "persona_fengyu", "点选人设卡选中态变化")
	check(bool(ui.click_confirm()), "确认进图 ok")
	check(ps2.persona_id == "persona_fengyu" and ps2.skin_id == "survivalist", "确认后 persona+skin 生效")
	check(ps2.partner_name == "疯鱼本鱼", "确认后角色名生效")
	check(not ui.is_open(), "确认后关闭")
	check(String(hud.get_partner_identity_state().get("avatar_path", "")).contains("survivalist"), "HUD 头像随确认切换 = survivalist")
	check(String(hud.get_partner_identity_state().get("name", "")) == "疯鱼本鱼", "HUD 人设名随确认切换")
	var em := EscMenu.new()
	root.add_child(em)
	em.configure(hud, null, null)
	em.preset_ui = ui
	em.click_settings()
	em.click_open_preset()
	check(ui.is_open() and String((ui.get_state() as Dictionary).get("open_source", "")) == "esc_menu", "Esc 设置页「搭子预设」可再换（入口打开）")
	ui.close()

	# ---------------- 汇总
	print("== s2_preset_test: pass=%d fail=%d ==" % [passes, fails.size()])
	DirAccess.remove_absolute(dir.path_join(SaveManager.SAVE_FILE))
	DirAccess.remove_absolute(dir)
	var ev_dir := ""
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			ev_dir = String(a).substr("--evidence=".length())
	if ev_dir != "":
		DirAccess.make_dir_recursive_absolute(ev_dir)
		var ef := FileAccess.open(ev_dir.path_join("s2_preset_test.json"), FileAccess.WRITE)
		if ef != null:
			ef.store_string(JSON.stringify({"passes": passes, "fails": fails}, "  ", false))
	quit(0 if fails.is_empty() else 1)
