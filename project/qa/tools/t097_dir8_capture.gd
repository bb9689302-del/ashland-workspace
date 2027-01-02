extends SceneTree
## T-097 P2 角色八向 / 7 skin 取证实拍（窗口模式；headless 无画面）
## 产出（--outdir=<abs>）：
##   s2_dir8_world_archivist.png  主场景 map2_v1：player SW + partner(archivist) SE，HUD 头像/名称 archivist 一致
##   s2_dir8_world_mechanic.png   预设确认切 mechanic 后：player NE + partner NW，HUD 同步
##   s2_dir8_sheet_preview.png    引擎实拍预览板：player 8 向 / 7 skin（桥接色温）/ archivist 8 向（当前全为 t086 桥接，final=false）
##   s2_dir8_capture.json         证据（每张尺寸、8 向状态、skin、HUD 状态、bridge 标注）
## 运行：
##   Godot --path project/godot --rendering-method gl_compatibility --resolution 1280x720 \
##     --script <abs>/t097_dir8_capture.gd -- --outdir=<abs dir>

const IsoViewScript = preload("res://systems/iso_view.gd")
const DIR8_VEC := {
	"n": Vector2(0, -1), "ne": Vector2(1, -1), "e": Vector2(1, 0), "se": Vector2(1, 1),
	"s": Vector2(0, 1), "sw": Vector2(-1, 1), "w": Vector2(-1, 0), "nw": Vector2(-1, -1),
}
const DIRS_ORDER := ["n", "ne", "e", "se", "s", "sw", "w", "nw"]
var _outdir: String = ""

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--outdir="):
			_outdir = s.substr("--outdir=".length())
	if _outdir == "":
		_outdir = "user://dir8_capture"
	DirAccess.make_dir_recursive_absolute(_outdir)
	call_deferred("_run")

func _shot(name: String) -> Dictionary:
	await process_frame
	var img: Image = root.get_texture().get_image()
	var ok := img != null and not img.is_empty()
	var p := _outdir.path_join(name)
	if ok:
		img.save_png(p)
	print("SHOT %s ok=%s size=%s" % [name, str(ok), str(img.get_size()) if ok else "nil"])
	return {"ok": ok, "path": p, "size": [img.get_size().x, img.get_size().y] if ok else []}

func _world_shot(main: Node, skin: String, persona: String, pname: String, pdir: String, kdir: String, fname: String) -> Dictionary:
	main.persona_state.confirm_selection(persona, skin, pname)
	main.persona_state.apply_to_hud(main.hud)
	for i in 3:
		await process_frame
	main.player.facing = DIR8_VEC[pdir]
	main.partner.facing = DIR8_VEC[kdir]
	# 保证走动动画在跑（不是 idle 帧 0），方便确认 6–8 帧 12fps 桥接
	main.player._actor.set_base("walk")
	main.partner._actor.set_base("walk")
	main.player._actor._t = 0.18
	main.partner._actor._t = 0.18
	main._update_map_camera()
	for i in 4:
		await process_frame
	var ir: Node = main.iso_render
	var vp: Node = ir.visual_proto if ir != null else null
	if vp != null:
		vp.freeze_for_capture(3.2)
	for i in 4:
		await process_frame
	var r: Dictionary = await _shot(fname)
	r["skin"] = skin
	r["persona"] = persona
	r["name"] = pname
	r["player_dir"] = pdir
	r["partner_dir"] = kdir
	r["player_dir8"] = main.player.get_dir8_state()
	r["partner_dir8"] = main.partner.get_dir8_state()
	r["hud"] = main.hud.get_partner_identity_state()
	r["partner_pos"] = [main.partner.pos.x, main.partner.pos.y]
	return r

func _label(parent: Node, text: String, pos: Vector2, size: int = 14, color: Color = Color(0.9, 0.92, 0.95)) -> void:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)

func _make_actor(parent: Node, pos: Vector2, profile: Dictionary, dir_vec: Vector2, frame_t: float) -> JintuActorSprite:
	var a := JintuActorSprite.new()
	a.setup(JintuArt.SHEET_PLAYER if String(profile.get("id", "")) == "player" else JintuArt.SHEET_COMPANION, JintuArt.TARGET_ACTOR_H, "h", 0.0, "preview_" + String(profile.get("id", "")))
	a.apply_dir8_profile(profile)
	a.set_base("walk")
	a.set_facing(dir_vec)
	a._t = frame_t
	a._process(0.0)
	var holder := Node2D.new()
	holder.position = pos
	parent.add_child(holder)
	holder.add_child(a)
	return a

func _build_preview_board() -> Dictionary:
	var bg := ColorRect.new()
	bg.color = Color(0.075, 0.065, 0.105, 1.0)
	bg.size = Vector2(1280, 720)
	root.add_child(bg)
	var board := Node2D.new()
	root.add_child(board)
	var tbl := GameTables.get_shared()
	_label(board, "P2 DIR8 SKELETON  |  bridge=t086 (temp, final=false)  |  walk 6-8f @12fps  |  target 40px", Vector2(24, 12), 17, Color(0.96, 0.82, 0.56))
	# 1) player 8 dirs
	_label(board, "PLAYER 8-DIR (walk f2)", Vector2(24, 48), 14, Color(0.72, 0.86, 1.0))
	var pl: Dictionary = tbl.actor_dir8_profile("player")
	var dirs_state: Dictionary = {}
	for i in DIRS_ORDER.size():
		var d: String = DIRS_ORDER[i]
		var x := 100.0 + float(i) * 148.0
		var a := _make_actor(board, Vector2(x, 132.0), pl, DIR8_VEC[d], 0.18)
		_label(board, d.to_upper(), Vector2(x - 10.0, 140.0), 14, Color(0.9, 0.9, 0.9))
		dirs_state[d] = a.get_facing_state()
	# 2) 7 skins (facing SE)
	_label(board, "PARTNER 7 SKINS (facing SE, tint bridge; same t086 sheet until real frames arrive)", Vector2(24, 198), 14, Color(0.72, 0.86, 1.0))
	var skin_ids: Array = []
	for sid in (tbl.skins_cfg.get("skins", {}) as Dictionary).keys():
		skin_ids.append(String(sid))
	var skin_states: Dictionary = {}
	for i in skin_ids.size():
		var sid: String = skin_ids[i]
		var x := 110.0 + float(i) * 172.0
		var prof: Dictionary = tbl.actor_dir8_for_skin(sid)
		var a := _make_actor(board, Vector2(x, 290.0), prof, DIR8_VEC["se"], 0.18)
		_label(board, sid, Vector2(x - 32.0, 300.0), 13, Color(0.92, 0.92, 0.92))
		skin_states[sid] = a.get_facing_state()
	# 3) archivist 8 dirs
	_label(board, "PARTNER 'archivist' 8-DIR (walk f2)", Vector2(24, 372), 14, Color(0.72, 0.86, 1.0))
	var ap: Dictionary = tbl.actor_dir8_for_skin("archivist")
	var partner_dirs_state: Dictionary = {}
	for i in DIRS_ORDER.size():
		var d: String = DIRS_ORDER[i]
		var x := 100.0 + float(i) * 148.0
		var a := _make_actor(board, Vector2(x, 466.0), ap, DIR8_VEC[d], 0.18)
		_label(board, d.to_upper(), Vector2(x - 10.0, 476.0), 14, Color(0.9, 0.9, 0.9))
		partner_dirs_state[d] = a.get_facing_state()
	_label(board, "NOTE: all sprites above are engine-rendered from t086 8-dir bridge sheets (art_status=bridge_t086_pending_real_dir8); real sheets replace same paths/fields.", Vector2(24, 560), 13, Color(0.78, 0.78, 0.82))
	_label(board, "No logic/walkmask/build/physics changes. 7-skin tint is a temporary visual marker so world switching is visible; final art replaces tint.", Vector2(24, 586), 13, Color(0.78, 0.78, 0.82))
	for i in 5:
		await process_frame
	var shot: Dictionary = await _shot("s2_dir8_sheet_preview.png")
	shot["player_dirs"] = dirs_state
	shot["skins"] = skin_states
	shot["partner_archivist_dirs"] = partner_dirs_state
	return shot

func _run() -> void:
	GameTables.set_map_profile("map2_v1")
	IsoViewScript.reload_config()
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 16:
		await process_frame
	var world: GameWorld = main.get_node("World")
	main.player.pos = world.spawn_player
	main.partner.pos = world.spawn_partner
	main.player.global_position = main.player.pos
	main.partner.global_position = main.partner.pos
	main._update_map_camera()
	for i in 6:
		await process_frame
	var ev := {"task": "T-097 P2 actor dir8 capture", "art_status": GameTables.get_shared().actor_dir8_status(), "shots": {}}
	ev["shots"]["world_archivist"] = await _world_shot(main, "archivist", "persona_generic", "阿绿", "sw", "se", "s2_dir8_world_archivist.png")
	ev["shots"]["world_mechanic"] = await _world_shot(main, "mechanic", "persona_generic", "阿机", "ne", "nw", "s2_dir8_world_mechanic.png")
	# 拆主场景 → 预览板
	root.remove_child(main)
	main.queue_free()
	for i in 3:
		await process_frame
	ev["shots"]["sheet_preview"] = await _build_preview_board()
	var jf := FileAccess.open(_outdir.path_join("s2_dir8_capture.json"), FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(ev, "  "))
		jf.close()
	quit(0)