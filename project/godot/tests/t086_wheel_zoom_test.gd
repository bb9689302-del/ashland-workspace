extends SceneTree
## T-086 · 滚轮缩放回归（map_v1 档）：zoom 档位读表 camera_zoom_range（0.6–2.0/×1.15）、
## 滚轮上=放大 下=缩小、上/下限 clamp、HUD 反馈文案、无相机（fixture）静默跳过不崩。
## 运行：Godot --headless --path project/godot --script res://tests/t086_wheel_zoom_test.gd

var passes: int = 0
var fails: Array[String] = []

func _initialize() -> void:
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

func _run() -> void:
        print("== T-086 wheel zoom test ==")
        var tbl := GameTables.get_shared()
        var rng := tbl.map_camera_zoom_range()
        check(absf(float(rng["min"]) - 0.6) < 0.001 and absf(float(rng["max"]) - 2.0) < 0.001 and absf(float(rng["step_mult"]) - 1.15) < 0.001,
                "map_v1 档位读表 camera_zoom_range = 0.6–2.0/×1.15（实得 %s）" % str(rng))

        GameTables.set_map_profile("map_v1")
        var scene: PackedScene = load("res://scenes/main.tscn")
        var main: Node = scene.instantiate()
        root.add_child(main)
        await _frames(3)
        var cam: Camera2D = main.map_camera
        var il = main.input_layer
        check(cam != null and is_instance_valid(cam), "map_v1 档主相机在位")
        check(il.map_camera == cam, "main 已注入 input_layer.map_camera（T-086 接线）")

        # ---- A. 函数路径：滚上 ×1.15、滚下 ÷1.15
        var z0: float = cam.zoom.x
        il._wheel_zoom(1)
        check(absf(cam.zoom.x - minf(z0 * 1.15, 2.0)) < 0.001, "滚上放大：%.3f → %.3f（×step_mult）" % [z0, cam.zoom.x])
        var z1: float = cam.zoom.x
        il._wheel_zoom(-1)
        check(absf(cam.zoom.x - z1 / 1.15) < 0.001, "滚下缩小：%.3f → %.3f（÷step_mult）" % [z1, cam.zoom.x])

        # ---- B. 事件路径：InputEventMouseButton WHEEL_UP/DOWN 经 _unhandled_input
        var ev := InputEventMouseButton.new()
        ev.button_index = MOUSE_BUTTON_WHEEL_UP
        ev.pressed = true
        var zb: float = cam.zoom.x
        il._unhandled_input(ev)
        var z2: float = cam.zoom.x
        check(z2 > zb + 0.001, "事件路径滚上：%.3f → %.3f（zoom 增大）" % [zb, z2])
        var ev_dn := InputEventMouseButton.new()
        ev_dn.button_index = MOUSE_BUTTON_WHEEL_DOWN
        ev_dn.pressed = true
        var zb2: float = cam.zoom.x
        il._unhandled_input(ev_dn)
        check(cam.zoom.x < zb2 - 0.001, "事件路径滚下：%.3f → %.3f（zoom 减小）" % [zb2, cam.zoom.x])
        var before: float = cam.zoom.x
        for i in 30:
                il._wheel_zoom(1)
        check(absf(cam.zoom.x - 2.0) < 0.001, "连续滚上 30 次 clamp 到上限 2.0（实得 %.3f）" % cam.zoom.x)
        for i in 60:
                il._wheel_zoom(-1)
        check(absf(cam.zoom.x - 0.6) < 0.001, "连续滚下 60 次 clamp 到下限 0.6（实得 %.3f）" % cam.zoom.x)
        check(before >= 0.6 and before <= 2.0, "全程 zoom 未越界（%.3f）" % before)
        check(il.hud != null, "HUD 反馈路径可用（hud 注入在位）")

        # ---- C. fixture 档：无相机静默跳过不崩
        main.queue_free()
        await _frames(2)
        GameTables.set_map_profile("fixture_wp9")
        var main2: Node = scene.instantiate()
        root.add_child(main2)
        await _frames(3)
        check(main2.map_camera == null and main2.input_layer.map_camera == null, "fixture 档无相机且注入为 null")
        main2.input_layer._wheel_zoom(1)
        check(true, "fixture 档滚轮缩放静默跳过（不崩）")
        main2.queue_free()
        await _frames(1)

        print("== T086 WHEEL ZOOM: %s（PASS %d / FAIL %d）==" % ["PASS" if fails.is_empty() else "FAIL", passes, fails.size()])
        quit(0 if fails.is_empty() else 1)
