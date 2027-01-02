extends SceneTree
## T-081 物件层小样回归（A-098-ENG §6）：
##   A 表载入 / B 物件生成与守卫 / C 实心碰撞+沿边滑 / D 辨识字段与交互拒绝 / E map2 生成解锁 / F 边界带。
## 运行：Godot --headless --path project/godot --script res://tests/t081_props_test.gd -- --evidence=<dir>
## 注意：首跑前需一次 --headless --import（新 class_name PropsGrid 重建类缓存）。

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""
var ev: Dictionary = {}

var main: Node = null
var api: EntityAPI = null
var world: GameWorld = null
var tbl: GameTables = null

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
        var f := FileAccess.open(ev_dir.path_join("t081_props_test.json"), FileAccess.WRITE)
        if f != null:
                f.store_string(JSON.stringify({"passes": passes, "fails": fails, "ev": ev}, "  "))

func _prop_by_id(pid: String) -> WorldObject:
        return api.get_entity(pid) as WorldObject

func _spawn_entry(pid: String) -> Dictionary:
        for e in world.props_spawn_log:
                var d: Dictionary = e as Dictionary
                if String(d.get("op", "")) == "spawn" and String(d.get("id", "")) == pid:
                        return d
        return {}

func _run() -> void:
        print("== T-081 props sample test ==")
        GameTables.set_map_profile("map2_v1")
        var scene: PackedScene = load("res://scenes/main.tscn")
        main = scene.instantiate()
        root.add_child(main)
        await _frames(3)
        api = main.get_node("EntityAPI")
        world = main.get_node("World")
        tbl = GameTables.get_shared()

        # ---- A. 表载入（56 号：全字段真源 s2_props.json）
        check(tbl.s2_props_enabled(), "s2_props 启用且非空表")
        check(tbl.s2_props_list().size() >= 12, "props 清单 ≥12 件，实得 %d" % tbl.s2_props_list().size())
        var defs := tbl.s2_props_defaults()
        for sub in ["tree", "grass", "rock", "boulder", "mushroom_big", "wall_wood"]:
                check(defs.has(sub), "defaults 含 %s" % sub)
        check(absf(tbl.s2_props_grid_cell_px() - 32.0) < 0.001, "grid_cell_px 读表 = 32")
        check(absf(tbl.s2_props_edge_band_px() - 24.0) < 0.001, "edge_band_px 读表 = 24")

        # ---- B. 物件生成 + 撒点守卫（skip 只允许 anchor_overlap / not_land / no_default_or_bad_pos）
        check(world.props_grid != null, "props_grid 建档注入")
        var info := world.props_info()
        ev["props_info"] = info
        var n_spawn := 0
        var n_h := 0
        var n_d := 0
        var subs_spawned := {}
        for e in world.props_spawn_log:
                var d: Dictionary = e as Dictionary
                if String(d.get("op", "")) == "spawn":
                        n_spawn += 1
                        subs_spawned[String(d.get("sub", ""))] = true
                        if bool(d.get("harvestable", false)):
                                n_h += 1
                        else:
                                n_d += 1
                elif String(d.get("op", "")) == "skip":
                        var reason := String(d.get("reason", ""))
                        check(reason in ["anchor_overlap", "not_land", "no_default_or_bad_pos"], "skip 原因合法：%s" % reason)
        check(n_spawn >= 8, "物件 spawn ≥8，实得 %d" % n_spawn)
        check(n_h >= 4, "可采集 spawn ≥4，实得 %d" % n_h)
        check(n_d >= 4, "不可采集 spawn ≥4，实得 %d" % n_d)
        check(subs_spawned.size() >= 3, "物件类目 ≥3，实得 %d" % subs_spawned.size())
        check(int(info["solid_cells"]) > 0, "实心格已登记 >0，实得 %d" % int(info["solid_cells"]))

        # ---- C. 实心碰撞 + 沿边滑（任选一件 blocking 物件）
        var slide_ok := false
        var block_ok := false
        var slide_ev := {}
        for pid in ["prop_tree_01", "prop_boulder_01", "prop_wall_wood_01", "prop_tree_02", "prop_boulder_02"]:
                var sp := _spawn_entry(pid)
                if sp.is_empty():
                        continue
                var fp: Array = sp.get("footprint_px", []) as Array
                var pos: Array = sp.get("pos", []) as Array
                if fp.size() < 2 or pos.size() < 2:
                        continue
                var c := Vector2(float(pos[0]), float(pos[1]))
                var half := Vector2(float(fp[0]), float(fp[1])) * 0.5
                # C1 撞实心被挡：从右侧 20px 处走向中心 → 不落中心（被挡或沿边滑）
                var from := Vector2(c.x + half.x + 20.0, c.y)
                var r1 := api.resolve_walkable(from, c)
                if r1.distance_to(c) > 1.0:
                        block_ok = true
                # C2 沿边滑：落点不在任何实心格上（或停在原地 from）
                var r2 := api.resolve_walkable(from, c)
                slide_ok = slide_ok or (r2 == from or not world.props_grid.blocked_point(r2))
                slide_ev[pid] = {"from": [from.x, from.y], "to_center": [c.x, c.y], "res": [r1.x, r1.y], "blocked_free": r2 == from or not world.props_grid.blocked_point(r2)}
        check(block_ok, "撞实心被挡（≥1 类物件）")
        check(slide_ok, "沿边滑/原地停（落点不入实心格）")
        ev["slide"] = slide_ev
        # C3 既有行为不回归：远离物件的空地移动仍直达
        var far_from := Vector2(700.0, 900.0)
        var far_to := Vector2(704.0, 904.0)
        if world.props_grid == null or not world.props_grid.blocked_point(far_to):
                var r3 := api.resolve_walkable(far_from, far_to)
                check(r3.distance_to(far_to) < 0.5, "空地移动直达（旧行为不回归）")

        # ---- D. 辨识字段 + 交互拒绝
        var tr := _prop_by_id("prop_tree_01")
        if tr != null and is_instance_valid(tr):
                check(tr.harvestable and tr.entity_kind == "resource", "树=可采集 resource")
                check(tr._prop_visual.get("ao_alpha", 0.0) > 0.0, "可采集物有接地 AO（读表）")
                check(float(tr._prop_visual.get("label_near_m", 0.0)) > 0.0, "可采集物近距才出名字（读表）")
        var bo := _prop_by_id("prop_boulder_01")
        if bo != null and is_instance_valid(bo):
                check(not bo.harvestable and bo.entity_kind == "prop", "巨岩=不可采集 prop")
                check(float(bo._prop_visual.get("ao_alpha", 1.0)) == 0.0, "不可采集物无 AO（读表）")
                check(float(bo._prop_visual.get("label_near_m", 1.0)) == 0.0, "不可采集物不出名字（读表）")
                var atk := world.apply_attack(bo.id, 30.0)
                check(not bool(atk.get("ok", true)), "攻击不可采集物被拒绝")
                var it := world.apply_interact(bo.id)
                check(not bool(it.get("ok", true)), "采集不可采集物被拒绝")
        # 可采集树可正常采集（走既有产出事务）
        if tr != null and is_instance_valid(tr):
                var rem0 := tr.remaining
                var ig := world.apply_interact(tr.id)
                check(bool(ig.get("ok", false)) and tr.remaining == rem0 - 1, "可采集树 interact 正常扣次（%d→%d）" % [rem0, tr.remaining])

        # ---- E. map2 生成解锁（撒点 + 铁节点）
        var res_count := 0
        for entry in world.layout_entries():
                if String((entry as Dictionary).get("kind", "")) == "resource":
                        res_count += 1
        check(res_count > 0, "map2 资源节点生成 >0，实得 %d" % res_count)
        ev["resource_count"] = res_count

        # ---- F. T-082 物理口径（A-099-ENG §B）
        var player := main.get_node_or_null("Entities/Player") as CharacterBody2D
        check(player != null, "玩家为 CharacterBody2D（物理体）")
        if player != null:
                check(player.motion_mode == CharacterBody2D.MOTION_MODE_FLOATING, "玩家浮空物理模式（俯视无重力）")
                check(player.collision_mask == 2, "玩家 mask=props/walls 层 2")
                # F1 撞实心被挡：走向巨岩中心 → 进不了 footprint
                var bo2 := _prop_by_id("prop_boulder_01")
                if bo2 != null and is_instance_valid(bo2):
                        var sp2 := _spawn_entry("prop_boulder_01")
                        var fp2: Array = sp2.get("footprint_px", []) as Array
                        var ppos: Array = sp2.get("pos", []) as Array
                        if fp2.size() >= 2 and ppos.size() >= 2:
                                var c2 := Vector2(float(ppos[0]), float(ppos[1]))
                                var half2 := float(fp2[0]) * 0.5
                                player.pos = c2 + Vector2(half2 + 40.0, 0.0)
                                player.set_move_target(c2)
                                for i in 90:
                                        await physics_frame
                                var d_in := c2.distance_to(player.pos)
                                check(d_in >= half2 - 2.0, "物理撞巨岩被挡（不入 footprint，距中心 %.1f ≥ %.1f-2）" % [d_in, half2])
                                player.cancel_move_target()
                # F2 边界墙：走向图外 → 出不了 map_rect
                var wr := world.map_rect
                player.pos = wr.position + Vector2(60.0, 640.0)
                player.set_move_target(wr.position + Vector2(-600.0, 640.0))
                for i in 120:
                        await physics_frame
                check(player.pos.x >= wr.position.x - 1.0, "物理边界墙挡住（不出图，x=%.1f ≥ %.1f-1）" % [player.pos.x, wr.position.x])
                player.cancel_move_target()
        # F3 Y-sort 同域（脚底排序）：Main/World/Entities 三级 y_sort 均启用
        check(root.get_node("Main").y_sort_enabled if root.has_node("Main") else main.y_sort_enabled, "Main y_sort_enabled")
        check(world.y_sort_enabled, "World y_sort_enabled")
        var ents := main.get_node_or_null("Entities")
        check(ents != null and ents.y_sort_enabled, "Entities y_sort_enabled")

        # ---- G. LAW-1702 收口（A-103-ENG）：walkmask mask bake 物理墙（深水/blocked 物理挡，深水 HACK 已删）
        var wb := world.mask_bake_info()
        ev["mask_bake"] = wb
        var n_shapes := 0
        var n_blocked := 0
        var bake_ms := 0
        for e2 in wb.get("log", []) as Array:
                var d2: Dictionary = e2 as Dictionary
                if String(d2.get("op", "")) == "summary":
                        n_shapes = int(d2.get("shapes", 0))
                        n_blocked = int(d2.get("blocked_cells", 0))
                        bake_ms = int(d2.get("ms", 0))
        check(n_shapes > 0, "mask bake 物理墙 shape >0（shapes=%d，blocked 格=%d，烘焙 %d ms）" % [n_shapes, n_blocked, bake_ms])
        var wall_body := world.get_node_or_null("WalkmaskWall") as StaticBody2D
        check(wall_body != null, "WalkmaskWall StaticBody2D 已挂载")
        if wall_body != null:
                check(wall_body.collision_layer == 2, "WalkmaskWall collision_layer=2（与玩家/NPC mask 对上）")
        # G1 深水物理挡：从 blocked 格邻近可走点走向 blocked 格 → 玩家进不了 blocked 格（mask bake 墙 + 10px 脚底圆）
        var pl := main.get_node_or_null("Entities/Player") as CharacterBody2D
        if pl != null and wall_body != null:
                var found := false
                var wpt := Vector2.ZERO
                var bpt := Vector2.ZERO
                var search0 := world.map_rect.get_center()
                for rad in [48.0, 96.0, 144.0, 192.0, 240.0, 288.0, 336.0, 384.0, 432.0, 480.0, 528.0, 576.0, 624.0]:
                        if found:
                                break
                        for i in 24:
                                var ang := TAU * float(i) / 24.0
                                var q := search0 + Vector2(cos(ang), sin(ang)) * rad
                                if api.walk_status_at(q) == EntityAPI.WALK_LAND:
                                        for j in 24:
                                                var ang2 := TAU * float(j) / 24.0
                                                var q2 := q + Vector2(cos(ang2), sin(ang2)) * 48.0
                                                if api.walk_status_at(q2) == EntityAPI.WALK_BLOCKED:
                                                        wpt = q
                                                        bpt = q2
                                                        found = true
                                                        break
                                        if found:
                                                break
                if found:
                        pl.pos = wpt
                        pl.set_move_target(bpt)
                        for i in 120:
                                await physics_frame
                        pl.cancel_move_target()
                        check(api.walk_status_at(pl.pos) != EntityAPI.WALK_BLOCKED, "深水物理挡：玩家脚底不入 blocked 格（停在 %s）" % str(pl.pos))
                        check(pl.pos.distance_to(bpt) >= 12.0, "深水物理挡：玩家未抵达 blocked 格中心（距 %.1f ≥ 12）" % pl.pos.distance_to(bpt))
                        ev["deep_water"] = {"wpt": [wpt.x, wpt.y], "bpt": [bpt.x, bpt.y], "final": [pl.pos.x, pl.pos.y]}
                else:
                        check(false, "深水物理挡：样方附近未找到 blocked 邻可走对（测试覆盖缺口）")

        ev["passes"] = passes
        ev["fails"] = fails
        _write_ev()
        print("== done: %d pass, %d fail ==" % [passes, fails.size()])
        if fails.size() > 0:
                OS.set_exit_code(1)
        quit(0)
