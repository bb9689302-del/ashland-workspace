extends SceneTree
func _initialize() -> void:
	GameTables.set_map_profile("map2_v1")
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 30:
		await process_frame
	var gt := GameTables.get_shared()
	print("DBG dirs8 cfg=", str(gt.visual_path(["facing","views","player","dirs8"], null)))
	for n in root.find_children("*", "", true, false):
		if n is Node and n.get_script() != null and String(n.get_script().resource_path).ends_with("jintu_actor_sprite.gd"):
			print("DBG sprite ", n.get_path(), " view=", n.get("view_id"), " d8_ready=", n.get("_d8_ready"), " cfg_empty=", (n.get("dirs8_cfg") as Dictionary).is_empty(), " curtex=", n.get("cur_tex_path"))
	print("DBG has_cached_t086=", ResourceLoader.has_cached("res://assets/jintu/t086/player_walk_8dir_8x8.png"))
	quit(0)
