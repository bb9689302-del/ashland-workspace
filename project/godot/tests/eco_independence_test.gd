extends SceneTree
## T-085（2026-12-27）· 三生态独立体系回归（A-106-ENG，占位素材版）
## 运行：Godot --headless --path project/godot --script res://tests/eco_independence_test.gd -- --evidence=<dir>
## 覆盖：
##   A 表独立：s2_ecos 启用；三生态齐（前缀互异）；各生态 props/threat/drops/sfx/codex 全带本生态前缀；跨生态零重 ID
##   B 映射完备：s1_map2 biome_classes 9 类每类都在 biome_to_eco 有键；值非空则必是三生态之一
##   C 产出独立：yield_for(wl_tree)→wl_scrap（生态 drops 命中，不经旧资源表）
##   D 实机（map2_v1）：三生态物件均落地且落点 eco 复核一致；无 eco_mismatch/transition_band skip；spawn_tick rec 带 eco 字段

var passes: int = 0
var fails: Array[String] = []
var ev_dir: String = ""

var main: Node = null
var api: EntityAPI = null
var world: GameWorld = null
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
        var f := FileAccess.open(ev_dir.path_join("eco_independence_test.json"), FileAccess.WRITE)
        if f != null:
                f.store_string(JSON.stringify({"passes": passes, "fails": fails}, "  "))

func _run() -> void:
        print("== T-085 eco independence test (map2_v1) ==")
        tbl = GameTables.get_shared()
        tbl.set_map_profile("map2_v1")

        # ---- A. 表独立
        check(tbl.s2_ecos_enabled(), "A s2_ecos 启用且非空")
        var ecos := tbl.s2_ecos_list()
        check(ecos.has("eco_wl") and ecos.has("eco_oa") and ecos.has("eco_mu"), "A 三生态齐（废土荒原/绿洲/变异区）")
        var prefixes := tbl.s2_ecos_prefixes()
        check(prefixes.size() == 3, "A 前缀清单 = 3 项")
        var pref_ok := true
        for e_id in ecos.keys():
                var eco: Dictionary = ecos[e_id] as Dictionary
                var px := String(eco.get("prefix", ""))
                if px == "" or not prefixes.has(px):
                        pref_ok = false
                        break
        check(pref_ok, "A 各生态 prefix 均在前缀清单内")
        var mutual := true
        for p1 in prefixes:
                for p2 in prefixes:
                        if p1 != p2 and String(p1).begins_with(String(p2)):
                                mutual = false
        check(mutual, "A 前缀互不为前缀（互异）")

        var all_ids := {}
        var dup_free := true
        var pref_match := true
        var parts_ok := true
        for e_id2 in ecos.keys():
                var eco2: Dictionary = ecos[e_id2] as Dictionary
                var pre := String(eco2.get("prefix", ""))
                for pe in (eco2.get("props", []) as Array):
                        var pd: Dictionary = pe as Dictionary
                        var pid := String(pd.get("id", ""))
                        if all_ids.has(pid):
                                dup_free = false
                        all_ids[pid] = e_id2
                        if not pid.begins_with(pre):
                                pref_match = false
                if String((eco2.get("threat", {}) as Dictionary).get("id", "")).begins_with(pre) == false:
                        parts_ok = false
                if (eco2.get("drops", []) as Array).is_empty() or (eco2.get("sfx", {}) as Dictionary).is_empty() or (eco2.get("codex", []) as Array).is_empty():
                        parts_ok = false
                for dr in (eco2.get("drops", []) as Array):
                        if not String((dr as Dictionary).get("id", "")).begins_with(pre):
                                parts_ok = false
                for cx in (eco2.get("codex", []) as Array):
                        if not String((cx as Dictionary).get("id", "")).begins_with(pre + "codex_"):
                                parts_ok = false
        check(dup_free, "A 跨生态零重复物件 ID")
        check(pref_match, "A 物件 ID 全带本生态前缀")
        check(parts_ok, "A threat/drops/sfx/codex 齐（drops/codex ID 带前缀）")

        # ---- B. 映射完备
        var bmap := tbl.s2_ecos_biome_map()
        var classes := tbl.map_biome_classes()
        var mapped := true
        var val_ok := true
        for cls in classes:
                if not bmap.has(String(cls)):
                        mapped = false
                        break
                var v: Variant = bmap[String(cls)]
                if v != null and not ecos.has(String(v)):
                        val_ok = false
        check(mapped, "B map2 全部 %d 个 biome 类都在 biome_to_eco 有键" % classes.size())
        check(val_ok, "B 映射值 = null 或三生态之一")

        # ---- C. 产出独立
        var y_wst := tbl.s2_eco_yield_for("wl_tree")
        check(y_wst.has("wl_scrap"), "C yield_for(wl_tree) → wl_scrap（生态 drops 独立域）")
        check(tbl.s2_eco_yield_for("tree").is_empty(), "C 旧 tree 不在生态 drops（不串产）")

        # ---- D. 实机（map2_v1）
        var scene: PackedScene = load("res://scenes/main.tscn")
        main = scene.instantiate()
        root.add_child(main)
        await _frames(6)
        api = main.get_node("EntityAPI")
        world = main.get_node("World")
        threat_ai = main.threat_ai
        check(api != null and world != null, "D main 接线齐（api/world）")

        var spawn_entries := []
        var mismatch := 0
        var band := 0
        var eco_seen := {}
        for rec in world.props_spawn_log:
                var rd: Dictionary = rec as Dictionary
                if String(rd.get("op", "")) != "spawn":
                        if String(rd.get("reason", "")) == "eco_mismatch" or String(rd.get("reason", "")) == "transition_band":
                                if rd.has("eco"):
                                        if String(rd.get("reason", "")) == "eco_mismatch":
                                                mismatch += 1
                                        else:
                                                band += 1
                        continue
                if rd.has("eco"):
                        spawn_entries.append(rd)
                        eco_seen[String(rd.get("eco", ""))] = true
                        # 落点 eco 复核（串戏保护：ID 前缀生态 == 落点映射生态）
                        var pos_arr: Array = rd.get("pos", []) as Array
                        var p := Vector2(float(pos_arr[0]), float(pos_arr[1]))
                        var hit := EcoRegistry.eco_at(api, tbl, p)
                        if String(hit.get("eco_id", "")) != String(rd.get("eco", "")):
                                mismatch += 1
        check(spawn_entries.size() >= 3, "D 三生态物件落地 ≥3 条（实得 %d）" % spawn_entries.size())
        check(eco_seen.size() == 3, "D 三生态均有物件落地（实得 %d 种）" % eco_seen.size())
        check(mismatch == 0, "D 无串戏：落点 eco 复核零 mismatch")
        check(band == 0, "D 无过渡带违例 skip")

        var y_wst2 := world.yield_for("wl_tree")
        check(y_wst2.has("wl_scrap"), "D world.yield_for(wl_tree) → wl_scrap（实机接线）")

        threat_ai.enabled = true
        threat_ai.spawner_enabled = true
        threat_ai.reset()
        var player := main.get_node("Entities/Player")
        var cam_center: Vector2 = player.pos if player != null else Vector2.ZERO
        var rec2 := threat_ai.spawn_tick(Time.get_ticks_msec(), 1, false, cam_center, Vector2(640.0, 360.0))
        check(bool(rec2.get("ok", false)), "D spawn_tick() ok=true")
        check(rec2.has("eco"), "D spawn_tick rec 带 eco 字段（生态怪分派）")
        var valid_ecos := ["eco_wl", "eco_oa", "eco_mu"]
        check(valid_ecos.has(String(rec2.get("eco", ""))), "D spawn_tick eco ∈ 三生态（实得 %s）" % String(rec2.get("eco", "")))

        print("== passes=%d fails=%d" % [passes, fails.size()])
        for f in fails:
                print("   FAILED: " + f)
        _write_ev()
        quit(0 if fails.is_empty() else 1)
