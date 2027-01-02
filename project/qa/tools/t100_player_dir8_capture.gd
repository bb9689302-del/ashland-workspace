extends SceneTree
## T-100 玩家八向静态真件预览（方案 2：未接运行时 anims，仅数据登记 + 预览对照）。
## 产出（--outdir=<abs>）：
##   t100_static_sheet_preview.png  静态 8 向 1 帧 sheet（左）与 bridge walk sheet（右）对照板
##   t100_capture.json              证据（sheet 路径/尺寸/方向/bridge 标注；未接线说明）
## 注意：本板为素材预览，不作实机运行证据；运行时 idle/walk 仍走 t086 bridge。
## 运行：Godot --path project/godot --rendering-method gl_compatibility --resolution 1280x720 \
##   --script <abs>/t100_player_dir8_capture.gd -- --outdir=<abs dir>

const STATIC_SHEET := "res://assets/jintu/dir8/player/player_stand_8dir_1f.png"
const BRIDGE_WALK := "res://assets/jintu/dir8/bridge/player_walk_8dir_8x8.png"
const ROW_ORDER := ["s", "sw", "w", "nw", "n", "ne", "e", "se"]
const DIR8_VEC := {
	"n": Vector2(0, -1), "ne": Vector2(1, -1), "e": Vector2(1, 0), "se": Vector2(1, 1),
	"s": Vector2(0, 1), "sw": Vector2(-1, 1), "w": Vector2(-1, 0), "nw": Vector2(-1, -1),
}

var _outdir: String = ""

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--outdir="):
			_outdir = s.substr("--outdir=".length())
	if _outdir == "":
		_outdir = "user://t100_capture"
	DirAccess.make_dir_recursive_absolute(_outdir)
	call_deferred("_run")

func _label(parent: Node, text: String, pos: Vector2, size: int = 14, color: Color = Color(0.9, 0.92, 0.95)) -> void:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)

func _row_sprite(parent: Node, tex: Texture2D, row: int, pos: Vector2, scale_v: float) -> Sprite2D:
	var sp := Sprite2D.new()
	sp.texture = tex
	sp.centered = false
	sp.region_enabled = true
	sp.region_rect = Rect2(0, row * 48, 48, 48)
	sp.scale = Vector2(scale_v, scale_v)
	sp.position = pos
	parent.add_child(sp)
	return sp

func _shot(name: String) -> Dictionary:
	await process_frame
	var img: Image = root.get_texture().get_image()
	var ok := img != null and not img.is_empty()
	var p := _outdir.path_join(name)
	if ok:
		img.save_png(p)
	print("SHOT %s ok=%s size=%s" % [name, str(ok), str(img.get_size()) if ok else "nil"])
	return {"ok": ok, "path": p, "size": [img.get_size().x, img.get_size().y] if ok else []}

func _run() -> void:
	GameTables.set_map_profile("map2_v1")
	IsoViewScriptReload()
	var board := Node2D.new()
	var bg := ColorRect.new()
	bg.color = Color(0.075, 0.065, 0.105, 1.0)
	bg.size = Vector2(1280, 720)
	root.add_child(bg)
	root.add_child(board)

	var static_tex: Texture2D = JintuArt.tex(STATIC_SHEET)
	var bridge_tex: Texture2D = JintuArt.tex(BRIDGE_WALK)
	_label(board, "T-100 PLAYER 8-DIR STATIC INTAKE  |  方案 2：静态真件已登记，未接运行时 anims", Vector2(24, 16), 17, Color(0.96, 0.82, 0.56))
	_label(board, "LEFT: player_stand_8dir_1f.png （8 行 x 1 列, 48x384, 1 帧/向, target 40px）", Vector2(24, 56), 14, Color(0.72, 0.86, 1.0))
	_label(board, "RIGHT: bridge t086 player_walk_8dir_8x8.png （运行时 idle/walk 仍用此桥接件）", Vector2(660, 56), 14, Color(0.86, 0.82, 0.72))

	# 左：静态 sheet 8 向
	for i in ROW_ORDER.size():
		var d: String = ROW_ORDER[i]
		var x := 60.0 + float(i) * 70.0
		_row_sprite(board, static_tex, i, Vector2(x, 150.0), 1.6)
		_label(board, d.to_upper(), Vector2(x + 12.0, 232.0), 13, Color(0.9, 0.9, 0.9))

	# 右：bridge walk 8 向（row 0 = s 行；取每向帧 0）
	for i in ROW_ORDER.size():
		var d: String = ROW_ORDER[i]
		var x := 700.0 + float(i) * 66.0
		_row_sprite(board, bridge_tex, ROW_ORDER.find(d), Vector2(x, 150.0), 1.6)
		_label(board, d.to_upper(), Vector2(x + 12.0, 232.0), 12, Color(0.9, 0.9, 0.9))

	_label(board, "NOTE: 静态件仅作 idle/待机帧与 walk 帧0 候选；walk 6-8 帧序列未达循环/质量门，未冒充多帧 walk。", Vector2(24, 320), 13, Color(0.78, 0.78, 0.82))
	_label(board, "本板为素材预览，不作实机运行证据；待 walk 帧到齐后由 engine 一次接线。", Vector2(24, 346), 13, Color(0.78, 0.78, 0.82))
	_label(board, "art_status 仍 = bridge_t086_pending_real_dir8；player final=false；7 搭子 bridge 未动。", Vector2(24, 372), 13, Color(0.78, 0.78, 0.82))

	for i in 5:
		await process_frame
	var shot: Dictionary = await _shot("t100_static_sheet_preview.png")

	var tbl := GameTables.get_shared()
	var pl: Dictionary = tbl.actor_dir8_profile("player")
	var ev := {
		"task": "T-100 player dir8 static intake (plan 2, data-only registration)",
		"wired_runtime": false,
		"static_sheet": STATIC_SHEET,
		"static_size": [48, 384],
		"static_dirs": ROW_ORDER,
		"static_frames": 1,
		"bridge_walk": BRIDGE_WALK,
		"art_status": tbl.actor_dir8_status(),
		"player_status": pl.get("status", ""),
		"player_final": pl.get("final", false),
		"shots": {"sheet_preview": shot},
	}
	var jf := FileAccess.open(_outdir.path_join("t100_capture.json"), FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(ev, "  "))
		jf.close()
	quit(0)

func IsoViewScriptReload() -> void:
	var IsoViewScript := preload("res://systems/iso_view.gd")
	IsoViewScript.reload_config()
