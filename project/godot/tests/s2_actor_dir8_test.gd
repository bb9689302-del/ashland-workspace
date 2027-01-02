extends SceneTree
## T-097 P2 角色八向 / 7 skin 引擎接入骨架测试（与豆包 8 向真帧配合；当前桥接 t086，final=false）
##   A. 配置：s2_actor_dir8.json enabled；player + 7 skin 全覆盖；walk 6–8 帧 @12fps；48×24 格下角色 40px；方向 8 向齐全；桥接诚实标注
##   B. JintuActorSprite：apply_dir8_profile → 8 向行/朝向/翻转；walk 12fps 逐帧；idle=朝向帧0静止；attack 6f；搭子缺动作回退 walk
##   C. 世界接入（main.tscn + map2_v1）：player/partner 8 向激活；7 skin 逐个切换世界内贴图/色温；Y-Sort 代理与脚底锚点
##   D. 预设/HUD/世界一致：confirm_selection → HUD 头像/名称 + partner.skin_id/identity_name + actor profile 三处一致；PresetUi 确认同理
## 运行：godot --headless --path project/godot --script res://tests/s2_actor_dir8_test.gd -- --evidence=<dir>

const DIR8_VEC := {
	"n": Vector2(0, -1), "ne": Vector2(1, -1), "e": Vector2(1, 0), "se": Vector2(1, 1),
	"s": Vector2(0, 1), "sw": Vector2(-1, 1), "w": Vector2(-1, 0), "nw": Vector2(-1, -1),
}
const IsoViewScript = preload("res://systems/iso_view.gd")
var passes: int = 0
var fails: Array[String] = []
var ev: Dictionary = {}

func check(cond: bool, name: String) -> void:
	if cond:
		passes += 1
		print("  [PASS] " + name)
	else:
		fails.append(name)
		print("  [FAIL] " + name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _near(a: float, b: float, tol: float = 0.01) -> bool:
	return absf(a - b) <= tol

func _run() -> void:
	print("== T-097 P2 s2_actor_dir8_test ==")
	var tbl := GameTables.get_shared()
	# ---------------- A. 表与 7 skin 全覆盖
	print("-- A. 配置 / 7 skin 表")
	check(tbl.actor_dir8_enabled(), "A1 s2_actor_dir8.json enabled")
	var ids: Array = tbl.actor_dir8_actor_ids()
	check(ids.has("player"), "A2 actors 含 player")
	var skin_ids: Array = []
	var skins_dict: Dictionary = tbl.skins_cfg.get("skins", {})
	for sid0 in skins_dict.keys():
		skin_ids.append(String(sid0))
	check(skin_ids.size() == 7, "A3 companion_skins 7 形象")
	var all_prof_ok := true
	var tints: Array = []
	var row_seen := {}
	for sid in skin_ids:
		var p: Dictionary = tbl.actor_dir8_for_skin(String(sid))
		if p.is_empty():
			all_prof_ok = false
			print("    missing profile skin:", sid)
			continue
		var d8: Dictionary = p.get("dirs8", {})
		var walk: Dictionary = (d8.get("anims", {}) as Dictionary).get("walk", {})
		var frames := int(walk.get("frames", 0))
		var fps := float(walk.get("fps", 0.0))
		var tex_ok: bool = JintuArt.tex(String(walk.get("tex", ""))) != null
		if not (frames >= 6 and frames <= 8 and _near(fps, 12.0, 0.01) and tex_ok and _near(float(p.get("target_h_px", 0.0)), 40.0) and bool(p.get("final", true)) == false):
			all_prof_ok = false
			print("    bad profile skin:", sid, " frames=", frames, " fps=", fps, " tex_ok=", tex_ok, " target=", p.get("target_h_px"))
		tints.append(str(p.get("tint", [])))
		for d in (d8.get("row_order", []) as Array):
			row_seen[String(d)] = true
	check(all_prof_ok, "A4 7 skin 均有 profile：walk 6–8 帧 @12fps、贴图可载、target 40px、final=false 桥接标注")
	check(tints.size() == 7 and tints.duplicate().size() == 7, "A5 7 skin tint 数量=7")
	var uniq := {}
	for t in tints:
		uniq[t] = true
	check(uniq.size() == 7, "A6 7 skin 色温桥接互不相同（世界内可见切换）")
	check(row_seen.size() == 8, "A7 row_order 覆盖 8 方向")
	var pl: Dictionary = tbl.actor_dir8_profile("player")
	var pl_anims: Dictionary = (pl.get("dirs8", {}) as Dictionary).get("anims", {})
	check(pl_anims.has("walk") and pl_anims.has("attack"), "A8 player 含 walk+attack")
	check(int((pl_anims.get("attack", {}) as Dictionary).get("frames", 0)) == 6, "A9 player attack 6 帧")
	var stat: String = tbl.actor_dir8_status()
	check(stat.contains("bridge"), "A10 art_status 诚实标注 bridge（" + stat + "）")
	ev["config"] = {"status": stat, "skins": skin_ids, "actors": ids}

	# ---------------- B. JintuActorSprite 8 向 / 12fps / 40px
	print("-- B. sprite 8 向 / 播放 / 脚底锚点")
	var a := JintuActorSprite.new()
	a.setup(JintuArt.SHEET_PLAYER, JintuArt.TARGET_ACTOR_H, "walk", 0.0, "player")
	var appl: Dictionary = a.apply_dir8_profile(pl)
	a.set_base("walk")
	check(bool(appl.get("ok", false)) and String(appl.get("id", "")) == "player", "B1 apply_dir8_profile(player) ok")
	check(String(appl.get("status", "")) == "bridge_t086" and bool(appl.get("final", true)) == false, "B2 profile 标 bridge/非最终")
	var s_walk: Dictionary = a.get_facing_state()
	check(bool(s_walk.get("dirs8_active", false)) and String(s_walk.get("profile", "")) == "player", "B3 dirs8_active + profile=player")
	check(int(s_walk.get("frames", 0)) == 8 and _near(float(s_walk.get("fps", 0.0)), 12.0), "B4 walk frames=8 fps=12")
	var row_order: Array = (pl.get("dirs8", {}) as Dictionary).get("row_order", [])
	var all_dir_ok := true
	var dir_rows: Dictionary = {}
	for d in DIR8_VEC.keys():
		a.set_facing(DIR8_VEC[d])
		var st: Dictionary = a.get_facing_state()
		var expect_row: int = row_order.find(String(d))
		dir_rows[d] = int(st.get("row", -1))
		if String(st.get("dir8", "")) != String(d) or int(st.get("row", -1)) != expect_row or bool(st.get("flip_h", true)) != false:
			all_dir_ok = false
			print("    dir mismatch ", d, " state=", st, " expect_row=", expect_row)
	check(all_dir_ok, "B5 8 方向各映射独立行且不翻转（真 8 向）")
	check(dir_rows.size() == 8, "B6 8 方向状态齐全")
	# 12fps 逐帧
	a.set_facing(DIR8_VEC["se"])
	var f0 := int(a.get_facing_state().get("frame", -1))
	a._process(0.085)
	var f1 := int(a.get_facing_state().get("frame", -1))
	a._process(0.170)
	var f2 := int(a.get_facing_state().get("frame", -1))
	check(f0 == 0 and f1 == 1 and f2 == 3, "B7 12fps 步进 frame 0→1→3（0.085s/0.17s）")
	var st_se: Dictionary = a.get_facing_state()
	var reg: Array = st_se.get("region", [])
	check(reg.size() == 4 and _near(float(reg[0]), float(f2) * 48.0) and _near(float(reg[1]), float(row_order.find("se")) * 48.0), "B8 region 随帧/朝向行移动（48×48 cell）")
	# 40px 目标高度与脚底锚点
	var walk_tex: Texture2D = JintuArt.tex(String(((pl_anims.get("walk", {}) as Dictionary).get("tex", ""))))
	var ur: Rect2i = JintuArt.used_rect(walk_tex, Rect2i(0, 0, 48, 48))
	var drawn_h := float(ur.size.y) * a.scale.y
	check(_near(drawn_h, 40.0, 0.6), "B9 角色绘制高度≈40px（实测 %.2f）" % drawn_h)
	var anchor_y := float((pl.get("dirs8", {}) as Dictionary).get("anchor", [24, 48])[1])
	check(_near(a.position.x, -24.0 * a.scale.x, 0.01) and _near(a.position.y + anchor_y * a.scale.y, a._feet_off_v, 0.01), "B10 脚底锚点 (24,48)×scale 落地公式成立")
	# idle → walk 帧 0 静止，不跳旧三视角
	a.set_base("idle")
	var st_idle: Dictionary = a.get_facing_state()
	check(String(st_idle.get("anim", "")) == "idle" and int(st_idle.get("frames", 0)) == 1 and String(st_idle.get("mode", "")) == "idle_hold" and String(st_idle.get("tex", "")).contains("player_walk_8dir"), "B11 idle=walk 朝向帧0 静止（不跳旧三视角）")
	a._process(0.25)
	check(int(a.get_facing_state().get("frame", -1)) == 0, "B12 idle 保持 frame 0")
	a.set_base("walk")
	a.set_facing(DIR8_VEC["n"])
	a.play_once("attack", 500)
	var st_atk: Dictionary = a.get_facing_state()
	check(String(st_atk.get("anim", "")) == "attack" and int(st_atk.get("frames", 0)) == 6 and _near(float(st_atk.get("fps", 0.0)), 12.0) and String(st_atk.get("tex", "")).contains("player_attack"), "B13 attack 6 帧 @12fps 切换")
	# 搭子缺 attack/gather → 回退 walk 8 向（不跳旧 sheet）
	var pa := JintuActorSprite.new()
	pa.setup(JintuArt.SHEET_COMPANION, JintuArt.TARGET_ACTOR_H, "idle", 0.0, "partner8")
	pa.apply_dir8_profile(tbl.actor_dir8_for_skin("archivist"))
	pa.set_facing(DIR8_VEC["nw"])
	pa.play_once("gather", 500)
	var st_fb: Dictionary = pa.get_facing_state()
	check(String(st_fb.get("mode", "")) == "fallback_walk" and String(st_fb.get("tex", "")).contains("partner_walk_8dir") and int(st_fb.get("frames", 0)) == 8, "B14 搭子缺动作回退 walk 8 向（mode=fallback_walk）")
	pa.free()
	a.free()

	# ---------------- C/D. main.tscn 世界接入 + HUD/预设一致
	print("-- C/D. 世界接入 / 7 skin 切换 / HUD-预设-世界一致")
	GameTables.set_map_profile("map2_v1")
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(8)
	var tmp_save := ProjectSettings.globalize_path("user://dir8_test_save")
	DirAccess.make_dir_recursive_absolute(tmp_save)
	if main.save_manager != null:
		main.save_manager.save_dir = tmp_save
	var pstate: Dictionary = main.player.get_dir8_state()
	check(bool(pstate.get("dirs8_active", false)) and String(pstate.get("profile", "")) == "player", "C1 世界内玩家 8 向激活")
	check(String(pstate.get("tex", "")).contains("player_walk_8dir") and bool(pstate.get("dirs8_active", false)) and (int(pstate.get("frames", 0)) == 8 or String(pstate.get("mode", "")) == "idle_hold"), "C2 玩家使用 8 向 walk 表（idle=walk 帧0 / walk=8帧）")
	# 真 8 向玩家朝向：世界内 set_facing 后 proxy Y-Sort 不动 pos
	var player: Node2D = main.player
	var partner: Node2D = main.partner
	var ir: Node = main.iso_render
	check(ir != null and bool(ir.ysort.y_sort_enabled), "C3 IsoYSort y_sort_enabled")
	partner.facing = Vector2(1, 1)
	await _frames(2)
	var pst: Dictionary = partner.get_dir8_state()
	check(bool(pst.get("dirs8_active", false)) and String(pst.get("dir8", "")) == "se" and int(pst.get("row", -1)) == row_order.find("se"), "C4 搭子世界内朝 SE → 8 向行正确")
	var proxy: Node2D = ir.proxies.get(partner.get_instance_id(), null)
	check(proxy != null and proxy.get_parent() == ir.ysort, "C5 搭子接入 IsoYSort 代理")
	if proxy != null:
		check(proxy.position.distance_to(IsoViewScript.to_render(partner.pos)) <= 0.01, "C6 proxy.position=IsoView.to_render(partner.pos)（脚底锚点）")
	var actor: Node = partner.get("_actor")
	var a_s: float = float(actor.scale.y)
	var anchor_cfg: Vector2 = Vector2(24, 48)
	check(_near(actor.position.y + anchor_cfg.y * a_s, actor._feet_off_v, 0.01), "C7 搭子脚底锚点落地（position.y = -anchor.y*scale）")
	# 7 skin 切换：世界内贴图 profile/色温逐个变化；HUD 头像/名称同步
	var switched_ok := true
	var tint_seen := {}
	var avatar_ok := true
	var hud_ok := true
	for sid in skin_ids:
		var nm := "测_" + String(sid)
		main.persona_state.confirm_selection("persona_generic", String(sid), nm)
		main.persona_state.apply_to_hud(main.hud)
		await _frames(2)
		var st: Dictionary = partner.get_dir8_state()
		var tint: Array = st.get("tint", [])
		var tw: Dictionary = main.persona_state.get_state()
		var hst: Dictionary = main.hud.get_partner_identity_state()
		if String(st.get("skin_id", "")) != String(sid) or String(partner.skin_id) != String(sid):
			switched_ok = false
			print("    skin not applied: ", sid, " state=", st)
		if tint.size() >= 3:
			tint_seen[str(tint)] = true
		else:
			switched_ok = false
		if not String(hst.get("avatar_path", "")).contains(String(sid)):
			avatar_ok = false
			print("    hud avatar mismatch: ", sid, " -> ", hst.get("avatar_path", ""))
		if String(hst.get("name", "")) != nm or String(partner.identity_name) != nm or String(tw.get("partner_name", "")) != nm:
			hud_ok = false
			print("    name mismatch: ", sid, " hud=", hst.get("name", ""), " world=", partner.identity_name, " state=", tw.get("partner_name", ""))
	check(switched_ok and tint_seen.size() == 7, "C8 世界内 7 skin 逐个切换：profile 生效且 7 色温互异")
	check(avatar_ok, "D1 HUD 头像随 7 skin 切换一致")
	check(hud_ok, "D2 预设/存档/世界内名称一致（partner.identity_name = HUD = state）")
	# PresetUi 确认路径同效
	main.preset_ui.open("test")
	main.preset_ui.click_skin("mechanic")
	main.preset_ui.set_name_input("阿机")
	main.preset_ui.click_confirm()
	await _frames(3)
	check(String(main.hud.get_partner_identity_state().get("avatar_path", "")).contains("mechanic") and String(main.partner.skin_id) == "mechanic" and String(main.partner.identity_name) == "阿机" and String(main.partner.get_dir8_state().get("skin_id", "")) == "mechanic", "D3 PresetUi 点击确认 → HUD/世界搭子/8向 profile 三处同步 mechanic")
	# 玩家朝向 8 向扫一遍（世界内，无翻转）
	var player_dirs_ok := true
	for d in DIR8_VEC.keys():
		player.facing = DIR8_VEC[d]
		await _frames(1)
		var ps: Dictionary = player.get_dir8_state()
		if String(ps.get("dir8", "")) != String(d) or int(ps.get("row", -1)) != row_order.find(String(d)):
			player_dirs_ok = false
	check(player_dirs_ok, "C9 世界内玩家 8 方向朝向逐向正确")
	ev["world"] = {"player": main.player.get_dir8_state(), "partner": partner.get_dir8_state(), "skins_switched": tint_seen.size(), "iso_ysort": bool(ir != null and ir.ysort.y_sort_enabled)}
	# 清理临时存档
	for fn in [SaveManager.SAVE_FILE, SaveManager.SAVE_FILE + ".tmp"]:
		var fp: String = tmp_save.path_join(fn)
		if FileAccess.file_exists(fp):
			DirAccess.remove_absolute(fp)
	DirAccess.remove_absolute(tmp_save)

	print("== s2_actor_dir8_test: pass=%d fail=%d ==" % [passes, fails.size()])
	ev["passes"] = passes
	ev["fails"] = fails
	var ev_dir := ""
	for arg in OS.get_cmdline_user_args():
		if String(arg).begins_with("--evidence="):
			ev_dir = String(arg).substr("--evidence=".length())
	if ev_dir != "":
		DirAccess.make_dir_recursive_absolute(ev_dir)
		var ef := FileAccess.open(ev_dir.path_join("s2_actor_dir8_test.json"), FileAccess.WRITE)
		if ef != null:
			ef.store_string(JSON.stringify(ev, "  "))
	quit(0 if fails.is_empty() else 1)

func _initialize() -> void:
	call_deferred("_run")