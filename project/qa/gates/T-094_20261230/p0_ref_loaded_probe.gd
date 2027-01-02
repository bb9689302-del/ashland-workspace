extends SceneTree
func _initialize() -> void:
	GameTables.set_map_profile("map2_v1")
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	for i in 12:
		await process_frame
	var all: Array = []
	_scan("res://assets", all)
	all.sort()
	var loaded: Array = []
	var unloaded: Array = []
	for p in all:
		if ResourceLoader.has_cached(p):
			loaded.append(p)
		else:
			unloaded.append(p)
	print("== LOADED_CACHED (%d) ==" % loaded.size())
	for p in loaded: print("  L ", p)
	print("== NOT_CACHED (%d) ==" % unloaded.size())
	for p in unloaded: print("  U ", p)
	quit(0)
func _scan(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null: return
	d.list_dir_begin()
	var n := d.get_next()
	while n != "":
		if not n.begins_with("."):
			var p := dir + "/" + n
			if d.current_is_dir():
				_scan(p, out)
			elif n.ends_with(".png") or n.ends_with(".jpg"):
				out.append(p)
		n = d.get_next()
