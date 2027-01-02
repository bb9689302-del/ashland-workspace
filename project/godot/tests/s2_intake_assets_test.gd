extends SceneTree
## T-099 三生态新增美术入库断言（intake20261230）：decals 16 件可加载；新 oa/mu props 全 spawn 非 skip、贴图非空、
## blocking 件挂 PropBody；新 oa 件全被 iso 代理；walkmask/biome 掩码 sha 与改前一致（逻辑内核未动）。
## 运行：Godot --headless --path project/godot --script res://tests/s2_intake_assets_test.gd -- --evidence=<dir>
## 口径：仅断言本次入库的 intake20261230 物件；既有基线断言不动。

const IsoView = preload("res://systems/iso_view.gd")

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

var main: Node = null
var api: EntityAPI = null
var world: GameWorld = null
var ir: Node = null

## 本次入库的新物件（intake20261230，final=true，引擎有槽位）
const NEW_OA := [
	"oa_stilt_house_intact", "oa_unfinished_frame_stilt", "oa_damaged_bunker_stilt", "oa_overgrown_pod_house",
	"oa_steel_truss_walkway", "oa_concrete_highway_bridge", "oa_rusty_ramp_bridge", "oa_ruined_pump_pipe_building",
	"oa_crane_work_boat", "oa_rock_cliff_broken_rails", "oa_succulent_banyan_tree", "oa_vine_wall_segment",
	"oa_vine_chainlink_fence", "oa_pipe_root_bundle", "oa_low_stone_wall", "oa_battery_rack_intact",
]
const NEW_MU := [
	"mu_pod_cluster", "mu_cracked_pod", "mu_valve_root", "mu_valve_root_b", "mu_hollow_stump",
	"mu_sapling_root_hole", "mu_valve_root_pods", "mu_slime_pod_cluster", "mu_root_bundle",
]
const NEW_DECAL_COUNT := 16

## 改前掩码 sha256（T-099 备份前快照）
const BASELINE_MASK_SHA := {
	"res://assets/jintu/map/map1_walkmask_512x320.png": "859aaf212f5d51a933f73070998b2ada289ac3780f0610a89a0928d8cb709397",
	"res://assets/jintu/map/map1_biome_mask_512x320.png": "87818a334c3b757162f86a2cb748d94c391a300a20bec6f165719f2ea457e779",
	"res://assets/jintu/map2/myco_forest_walkmask_512x320.png": "267237328a694fe2f934e0b60a47bf0d96760f53dc30519466a0d0aa105cb011",
	"res://assets/jintu/map2/myco_forest_biome_mask_512x320.png": "cfeb9e8b96915607d285dbd7b735f3e996ce218b23b0d294289b74c198c69112",
	"res://assets/jintu/map2/marsh_walkmask_512x320.png": "df00867e222aa57733fc868f1b857ed4022bcc0d9d2d2784ef746a14d5969a11",
	"res://assets/jintu/map2/marsh_biome_mask_512x320.png": "430d83ee251702e363506717da3c3ba3f8a53d51488e257474ae29343cc46e12",
	"res://assets/jintu/map2/scorch_waste_walkmask_512x320.png": "267237328a694fe2f934e0b60a47bf0d96760f53dc30519466a0d0aa105cb011",
	"res://assets/jintu/map2/scorch_waste_biome_mask_512x320.png": "6c939f0871406eec0e3984de15222baeaa162c877128f925a7074f8f049cb355",
}

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if String(a).begins_with("--evidence="):
			ev_dir = String(a).substr("--evidence=".length())
	call_deferred("_run")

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

func _write_ev() -> void:
	if ev_dir == "":
		return
	DirAccess.make_dir_recursive_absolute(ev_dir)
	var f := FileAccess.open(ev_dir.path_join("s2_intake_assets_test.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _sha256_res(res_path: String) -> String:
	var f := FileAccess.open(res_path, FileAccess.READ)
	if f == null:
		return ""
	var data := f.get_buffer(f.get_length())
	f.close()
	var hc := HashingContext.new()
	hc.start(HashingContext.HASH_SHA256)
	hc.update(data)
	return hc.finish().hex_encode()

func _run() -> void:
	GameTables.set_map_profile("map2_v1")
	IsoView.reload_config()

	print("== T-099 intake assets ==")
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await _frames(6)
	world = main.get_node("World") as GameWorld
	api = main.get_node("EntityAPI") as EntityAPI
	ir = main.iso_render

	# ---- 1. decals 条数 + 贴图可加载（ProtoDecor 为视觉小样节点，不计入 decal 层） ----
	var decal_count := 0
	var decal_ok := true
	var decal_names: Array[String] = []
	if ir != null and ir.decals != null:
		for c in ir.decals.get_children():
			var spr := c as Sprite2D
			if spr == null:
				continue
			decal_count += 1
			decal_names.append(c.name)
			if spr.texture == null:
				decal_ok = false
	check(decal_count == NEW_DECAL_COUNT, "D1 decals 条数=%d（期望 %d）" % [decal_count, NEW_DECAL_COUNT])
	check(decal_ok, "D2 全部 decal 贴图可加载非空")
	ev["decal_count"] = decal_count
	ev["decal_names"] = decal_names

	# ---- 2. spawn log 汇总：新件全 spawn 非 skip ----
	var log_by_id: Dictionary = {}
	for e in world.props_spawn_log:
		var eid := String(e.get("id", ""))
		if eid != "":
			log_by_id[eid] = e

	var missing_oa: Array[String] = []
	var missing_mu: Array[String] = []
	var skip_oa: Array[String] = []
	var skip_mu: Array[String] = []
	for id in NEW_OA:
		var rec: Dictionary = log_by_id.get(id, {})
		if rec.is_empty():
			missing_oa.append(id)
		elif String(rec.get("op", "")) != "spawn":
			skip_oa.append(id)
	for id in NEW_MU:
		var rec: Dictionary = log_by_id.get(id, {})
		if rec.is_empty():
			missing_mu.append(id)
		elif String(rec.get("op", "")) != "spawn":
			skip_mu.append(id)
	check(missing_oa.is_empty() and skip_oa.is_empty(), "O1 新 OA 16 件全 spawn（缺=%d skip=%d）" % [missing_oa.size(), skip_oa.size()])
	check(missing_mu.is_empty() and skip_mu.is_empty(), "M1 新 MU 9 件全 spawn（缺=%d skip=%d）" % [missing_mu.size(), skip_mu.size()])
	ev["oa_missing"] = missing_oa
	ev["mu_missing"] = missing_mu

	# ---- 3. 贴图非空 + blocking PropBody + oa 全代理 ----
	var tex_bad: Array[String] = []
	var body_bad: Array[String] = []
	var proxy_bad: Array[String] = []
	var spawned := 0
	for id in NEW_OA + NEW_MU:
		var o: WorldObject = api.get_entity(id) as WorldObject
		if o == null:
			continue
		spawned += 1
		if o._sprite == null or o._sprite.texture == null:
			tex_bad.append(id)
		var rec: Dictionary = log_by_id.get(id, {})
		if bool(rec.get("blocking", false)):
			var proxy: Node = ir.proxies.get(o.get_instance_id(), null) if ir != null else null
			var body := o.get_node_or_null("PropBody")
			if body == null and proxy != null:
				body = proxy.get_node_or_null("PropBody")
			if body == null:
				body_bad.append(id)
			if id.begins_with("oa_"):
				if ir == null or ir.proxies.get(o.get_instance_id(), null) == null:
					proxy_bad.append(id)
		else:
			if id.begins_with("oa_"):
				if ir == null or ir.proxies.get(o.get_instance_id(), null) == null:
					proxy_bad.append(id)
	check(tex_bad.is_empty(), "A1 新件贴图全部非空（异常=%d）" % tex_bad.size())
	check(body_bad.is_empty(), "A2 blocking 件均挂 PropBody（异常=%d）" % body_bad.size())
	check(proxy_bad.is_empty(), "A3 新 OA 件全被 iso 代理（未代理=%d）" % proxy_bad.size())
	ev["spawned"] = spawned
	ev["tex_bad"] = tex_bad
	ev["body_bad"] = body_bad
	ev["proxy_bad"] = proxy_bad

	# ---- 4. 掩码 sha 未变（逻辑内核未动） ----
	var sha_bad: Array[String] = []
	for res_path in BASELINE_MASK_SHA:
		var actual := _sha256_res(res_path)
		if actual != String(BASELINE_MASK_SHA[res_path]):
			sha_bad.append(res_path)
	check(sha_bad.is_empty(), "K1 walkmask/biome 掩码 sha 与改前一致（变更=%d）" % sha_bad.size())
	ev["sha_bad"] = sha_bad

	_write_ev()
	print("== T-099 intake assets: PASS %d / FAIL %d ==" % [passes, fails.size()])
	quit(fails.size())
