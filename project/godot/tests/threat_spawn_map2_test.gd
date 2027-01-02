extends SceneTree
## T-084（2026-12-27）· map2_v1 档刷怪门禁回归（修「host 实机看不到刷怪」根因）
## 运行：Godot --headless --path project/godot --script res://tests/threat_spawn_map2_test.gd -- --evidence=<dir>
## 覆盖：
##   A 档位：默认 active=map2_v1 → map_is_map2()/map_mask_active() 真；spawn_caps() 非空且六键= s1_world.threat_spawn_s1（8/4/4/120/15/12）
##   B pick_spawn_point() 返回合法点（非 INF）且距玩家 ≥ min_dist_player_m
##   C spawn_tick() ok=true：产出 threat id + dist_player_m ≥15 + occupancy_tries 记录；此前旧门禁 map_is_v1 在本档恒 false → 每 tick not_map_v1（根因）

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""

var main: Node = null
var api: EntityAPI = null
var world: GameWorld = null
var player: PlayerEntity = null
var partner: PartnerEntity = null
var threat_ai: ThreatAI = null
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
        var f := FileAccess.open(ev_dir.path_join("threat_spawn_map2_test.json"), FileAccess.WRITE)
        if f != null:
                f.store_string(JSON.stringify({"passes": passes, "fails": fails}, "  "))

func _run() -> void:
        print("== T-084 threat spawn gate test (map2_v1) ==")
        tbl = GameTables.get_shared()
        tbl.set_map_profile("map2_v1")
        var scene: PackedScene = load("res://scenes/main.tscn")
        main = scene.instantiate()
        root.add_child(main)
        await _frames(6)

        api = main.get_node("EntityAPI")
        world = main.get_node("World")
        player = main.get_node("Entities/Player")
        partner = main.get_node("Entities/Partner")
        threat_ai = main.threat_ai
        check(tbl.map_is_map2() and tbl.map_mask_active(), "A active=map2_v1 → map_is_map2 且走掩码档")
        check(threat_ai != null and api != null and world != null, "A main 接线齐（threat_ai/api/world）")

        var caps := threat_ai.spawn_caps()
        check(not caps.is_empty(), "A map2_v1 档 spawn_caps() 非空（旧门禁返回空 → not_map_v1）")
        check(int(caps.get("wander_max", 0)) == 8 and int(caps.get("active_max_screen", 0)) == 4 and int(caps.get("per_day_max", 0)) == 4, "A 六键覆盖生效 8/4/4（s1_world.threat_spawn_s1）")
        check(float(caps.get("same_point_interval_s", 0.0)) == 120.0 and float(caps.get("min_dist_player_m", 0.0)) == 15.0 and float(caps.get("camp_keepout_m", 0.0)) == 12.0, "A 间隔/距离/keepout = 120/15/12")

        var p := threat_ai.pick_spawn_point(1)
        check(p != Vector2.INF, "B pick_spawn_point() map2_v1 档返回合法点（旧门禁恒 INF → no_point）")
        if p != Vector2.INF and player != null:
                var d_m := p.distance_to(player.pos) / EntityAPI.PX_PER_M
                check(d_m >= float(caps.get("min_dist_player_m", 15.0)), "B 刷怪点距玩家 %.1f m ≥ min_dist_player_m 15" % d_m)

        threat_ai.enabled = true
        threat_ai.spawner_enabled = true
        threat_ai.reset()
        var cam_center: Vector2 = player.pos if player != null else Vector2.ZERO
        var rec := threat_ai.spawn_tick(Time.get_ticks_msec(), 1, false, cam_center, Vector2(640.0, 360.0))
        check(bool(rec.get("ok", false)), "C spawn_tick() ok=true（旧根因：本档恒 not_map_v1）")
        check(String(rec.get("reason", "")) == "ok", "C reason=ok")
        check(rec.has("id") and String(rec.get("id", "")) != "", "C 产出 threat id=%s" % String(rec.get("id", "")))
        check(float(rec.get("dist_player_m", -1.0)) >= 15.0, "C dist_player_m ≥15（实读 %s）" % str(rec.get("dist_player_m", -1.0)))
        check(rec.has("occupancy_tries"), "C 回执带 occupancy_tries（T-084 不卡物件重试口径）")
        var tid := String(rec.get("id", ""))
        var oe: WorldObject = null
        if tid != "" and world._objects.has(tid):
                oe = world._objects[tid] as WorldObject
        check(oe != null and is_instance_valid(oe) and oe.entity_kind == "threat", "C 实体在册 entity_kind=threat")

        _write_ev()
        print("== T-084 SPAWN MAP2 TEST: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
        for f in fails:
                print("   FAILED: " + f)
        quit(0 if fails.is_empty() else 1)
