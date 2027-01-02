extends SceneTree
## S0 WP9a 最小美术垂直切片 —— 实机截图（窗口模式 1280×720）+ 美术布局度量 JSON
## 运行：Godot --path project/godot --script res://tests/wp9a_capture.gd -- --evidence=<dir>（不要 --headless）
## 手法：main.tscn 实例化；不启 llama-server（gateway.manual_submit=true，Aliveness 默认关）；
##       采集/攻击用真实输入通道 Input.parse_input_event(InputEventMouseMotion / InputEventMouseButton) → InputMap。
## 证据落盘：wp9a_cap_01_day_first_screen.png / wp9a_cap_02_after_gather.png / wp9a_cap_03_night.png /
##           wp9a_cap_04_zoom_anchor_ao.png / wp9a_cap_05_threat_attack.png + wp9a_art_layout.json

var ev_dir: String = ""

func _initialize() -> void:
	call_deferred("_run")

func _out_dir() -> String:
	if ev_dir == "":
		ev_dir = ProjectSettings.globalize_path("res://").path_join("../qa/gates/S0_WP9a_20261222").simplify_path()
	DirAccess.make_dir_recursive_absolute(ev_dir)
	return ev_dir

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _wait(ms: int) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < ms:
		await process_frame

func _shot(name: String) -> Image:
	await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	var path := _out_dir().path_join(name)
	var err := img.save_png(path)
	print("SHOT %s -> %s (%dx%d, err=%d)" % [name, path, img.get_width(), img.get_height(), err])
	return img

func _win(p: Vector2) -> Vector2:
	return root.get_final_transform() * p

## 真实鼠标：移动 → 左键按下 → 抬起（走 Input.parse_input_event → InputMap._unhandled_input）
func _mouse_click_world(world_pt: Vector2, shift: bool = false) -> void:
	var wp := _win(world_pt)
	var mm := InputEventMouseMotion.new()
	mm.position = wp
	mm.global_position = wp
	mm.shift_pressed = shift
	Input.parse_input_event(mm)
	await _frames(2)
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = wp
	down.global_position = wp
	down.shift_pressed = shift
	Input.parse_input_event(down)
	await _frames(2)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = wp
	up.global_position = wp
	up.shift_pressed = shift
	Input.parse_input_event(up)
	await _frames(2)

func _run() -> void:
	for a in OS.get_cmdline_user_args():
		var s := String(a)
		if s.begins_with("--evidence="):
			ev_dir = s.split("=")[1]
	var scene: PackedScene = load("res://scenes/main.tscn")
	var main: Node = scene.instantiate()
	root.add_child(main)
	await _frames(6)
	var world: GameWorld = main.get_node("World") as GameWorld
	var player: PlayerEntity = main.get_node("Entities/Player") as PlayerEntity
	var partner: PartnerEntity = main.get_node("Entities/Partner") as PartnerEntity
	var hud: S0Hud = main.get_node("HUD") as S0Hud
	var ev0: EventV0 = main.get_node("EventV0") as EventV0
	var gw: ModelGateway = main.get_node("ModelGateway") as ModelGateway
	var il = main.get_node("InputLayer")
	if gw != null:
		gw.manual_submit = true
	if ev0 != null:
		ev0.set_enabled(false)
		ev0.auto_time = false
		ev0.time_s = 60.0
	player.pos = GameWorld.SPAWN_PLAYER
	partner.pos = GameWorld.SPAWN_PARTNER
	partner.set_macro("M_FOLLOW")
	await _wait(300)
	print("== WP9a CAPTURE window=%s viewport=%s ==" % [str(DisplayServer.window_get_size()), str(root.get_visible_rect().size)])

	# ---- 01 白天首屏：地表 / 孢塔×4 / 焦壳岩×3 / 枯菌×4 / 掉落物×2 / 玩家 / 搭子 / 腐犬 同屏
	await _shot("wp9a_cap_01_day_first_screen.png")

	# ---- 02 采集后：真实鼠标左键点 grass_03（900,420，钙化枯菌）→ 短标 / 反馈行 / 快捷栏计数
	await _mouse_click_world(Vector2(900.0, 420.0))
	await _wait(120)
	await _shot("wp9a_cap_02_after_gather.png")
	var g3 = (world.get("_objects") as Dictionary).get("grass_03")
	print("CAP02 gather grass_03 → remaining=%s feedback=「%s」 player_verb=%s" % [str(g3.remaining if g3 != null else "?"), hud.get_feedback_text(), player.get_action_verb()])

	# ---- 05 攻击腐犬：Shift+左键点 threat_01（1060,400）→ 受击闪白 + hit 帧 + HP 文本
	await _mouse_click_world(Vector2(1060.0, 400.0), true)
	await _frames(2)
	await _shot("wp9a_cap_05_threat_attack.png")
	var th = (world.get("_objects") as Dictionary).get("threat_01")
	print("CAP05 attack threat_01 → hp=%s feedback=「%s」" % [str(th.hp if th != null else "?"), hud.get_feedback_text()])
	await _wait(400)

	# ---- 03 夜间：游戏时钟推到夜间（time_s=420 > 240 s 天黑线；当前无夜色遮罩 → 记入 findings）
	ev0.time_s = 420.0
	await _wait(200)
	await _shot("wp9a_cap_03_night.png")

	# ---- 04 放大看锚点 / AO：回到白天，玩家走到营地旁，裁 (380,380)-(760,620) 放大 2×
	ev0.time_s = 60.0
	player.pos = Vector2(560.0, 500.0)
	partner.pos = Vector2(500.0, 470.0)
	partner.set_macro("M_FOLLOW")
	await _wait(500)
	var img := await _shot("wp9a_cap_04_full_for_zoom_src.png")
	var crop := Rect2i(380, 360, 400, 260)
	var z := img.get_region(crop)
	var zimg: Image = z.duplicate()
	zimg.resize(z.get_width() * 2, z.get_height() * 2, Image.INTERPOLATE_NEAREST)
	var zpath := _out_dir().path_join("wp9a_cap_04_zoom_anchor_ao.png")
	var zerr := zimg.save_png(zpath)
	print("SHOT wp9a_cap_04_zoom_anchor_ao.png -> %s (%dx%d, err=%d, crop=%s)" % [zpath, zimg.get_width(), zimg.get_height(), zerr, str(crop)])
	DirAccess.remove_absolute(_out_dir().path_join("wp9a_cap_04_full_for_zoom_src.png"))

	# ---- 布局度量 JSON：每个对象的 Sprite / AO 几何（锚点、缩放、脚底、hit_radius 不变）
	var objs: Dictionary = world.get("_objects")
	var arr: Array = []
	var ids := objs.keys()
	ids.sort()
	for id in ids:
		var o: WorldObject = objs[id] as WorldObject
		var d := {
			"id": o.id, "subkind": o.subkind, "kind": o.entity_kind,
			"pos": [o.pos.x, o.pos.y], "hit_radius": o.get_hit_radius(),
			"has_sprite": o._sprite != null, "has_actor": o._actor != null, "has_ao": o._shadow != null,
			"feet_off": o._feet_off, "art_vis_w": snappedf(o._art_vis_w, 0.1),
			"ao_w_target": snappedf(maxf(12.0, o._art_vis_w * 0.9), 0.1) if o._sprite != null else 44.0,
		}
		if o._sprite != null:
			var t := o._sprite.texture
			var ur := JintuArt.used_rect(t)
			d["tex"] = t.resource_path.get_file()
			d["tex_h"] = t.get_height()
			d["scale"] = snappedf(o._sprite.scale.x, 0.001)
			d["vis_h"] = snappedf(float(ur.size.y) * o._sprite.scale.y, 0.1)
			d["vis_w"] = snappedf(float(ur.size.x) * o._sprite.scale.x, 0.1)
			d["sprite_top_y"] = snappedf(o.pos.y + o._sprite.position.y + float(ur.position.y) * o._sprite.scale.y, 0.1)
			d["sprite_bottom_y"] = snappedf(o.pos.y + o._sprite.position.y + float(ur.end.y) * o._sprite.scale.y, 0.1)
		if o._actor != null:
			d["sheet"] = o._actor.texture.resource_path.get_file()
			d["actor_scale"] = snappedf(o._actor.scale_s, 0.001)
			d["actor_anim"] = o._actor.cur_anim
		arr.append(d)
	var extra := {
		"player": {"pos": [player.pos.x, player.pos.y], "scale": snappedf(player._actor.scale_s, 0.001) if player._actor != null else -1.0, "cur_anim": player._actor.cur_anim if player._actor != null else "", "base_anim": player._actor.base_anim if player._actor != null else "", "sprite_pos": [snappedf(player._actor.position.x, 0.1), snappedf(player._actor.position.y, 0.1)] if player._actor != null else []},
		"partner": {"pos": [partner.pos.x, partner.pos.y], "scale": snappedf(partner._actor.scale_s, 0.001) if partner._actor != null else -1.0, "cur_anim": partner._actor.cur_anim if partner._actor != null else "", "base_anim": partner._actor.base_anim if partner._actor != null else "", "sprite_pos": [snappedf(partner._actor.position.x, 0.1), snappedf(partner._actor.position.y, 0.1)] if partner._actor != null else []},
		"y_sort": {"Main": main.y_sort_enabled, "World": world.y_sort_enabled, "Entities": main.get_node("Entities").y_sort_enabled},
		"hud_icon_slots": 0,
	}
	for s in hud._hotbar_slots:
		if (s["panel"] as Panel).get_node_or_null("Icon") != null:
			extra["hud_icon_slots"] = int(extra["hud_icon_slots"]) + 1
	var f := FileAccess.open(_out_dir().path_join("wp9a_art_layout.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"objects": arr, "actors": extra}, "  ", false))
	f.close()
	print("ART LAYOUT objects=%d player_scale=%.3f partner_scale=%.3f y_sort=%s hud_icons=%d" % [arr.size(), float(extra["player"]["scale"]), float(extra["partner"]["scale"]), str(extra["y_sort"]), int(extra["hud_icon_slots"])])
	print("WP9a CAPTURE DONE → %s" % _out_dir())
	quit(0)