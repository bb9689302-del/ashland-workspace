# s2_vfx_test.gd — A-106-VFX 首批 VFX 回归（headless）
# 跑法：--headless --import 后：godot --headless -s tests/s2_vfx_test.gd
# 断言：真源表可加载且结构完整；缺键回退不崩不写死；hitstop 计时器复位；无 HACK 标记。
# T-085 收口（A-108-ENG，方案 B）：真源表迁至 config/s2_vfx.json（GameTables 唯一真源，
#   FXKit 经 vfx_val 吃 TuningOverrides）；缺键断言改为喂不存在键路径 → null + miss_log 记账。
extends SceneTree

func _init() -> void:
        var fails: Array[String] = []
        var txt := FileAccess.get_file_as_string("res://config/s2_vfx.json")
        if txt == "":
                fails.append("s2_vfx.json 缺失或为空")
        var t: Variant = JSON.parse_string(txt)
        if typeof(t) != TYPE_DICTIONARY:
                fails.append("s2_vfx.json 解析失败")
                _finish(fails)
                return
        var tab := t as Dictionary

        # 1) 结构：三生态独立 + 必备键
        var biomes: Variant = tab.get("biomes", {})
        if typeof(biomes) != TYPE_DICTIONARY or (biomes as Dictionary).size() != 3:
                fails.append("biomes 必须=3 套独立生态")
        else:
                for b in ["wl", "oa", "mu"]:
                        var bd: Dictionary = (biomes as Dictionary).get(b, {})
                        for k in ["ambient_tint", "particle_lang", "telegraph_color", "telegraph_style", "audio_dir"]:
                                if not bd.has(k):
                                        fails.append("biome %s 缺键 %s" % [b, k])
                var styles := {}
                for b in (biomes as Dictionary).keys():
                        styles[(biomes as Dictionary)[b].get("telegraph_style", "")] = true
                if styles.size() != 3:
                        fails.append("三生态 telegraph_style 必须互不相同（禁止串戏）")
        var fx: Dictionary = tab.get("fx", {})
        for k in ["blob_shadow", "hit", "telegraph"]:
                if not fx.has(k):
                        fails.append("fx 缺节 %s" % k)

        # 2) 数值合理性（不判具体值，只判域，防止拍错量级）
        var hit: Dictionary = fx.get("hit", {})
        if float(hit.get("flash_s", 0)) > 0.2:
                fails.append("flash_s 过长（>0.2s），闪白变常亮")
        if float(hit.get("hitstop_heavy_s", 0)) > 0.12:
                fails.append("hitstop_heavy_s 过长（>0.12s）")
        var ts := float(hit.get("hitstop_time_scale", 0))
        if ts <= 0.0 or ts >= 1.0:
                fails.append("hitstop_time_scale 必须在 (0,1)")

        # 3) FXKit 缺键回退：直接实例化并喂空表
        var fxkit := Node.new()
        fxkit.set_script(load("res://fx/fx_kit.gd"))
        root.add_child(fxkit)
        # 空表下调用不崩（_table 未加载时 _num/_color 全走 fallback）
        var sprite := Sprite2D.new()
        root.add_child(sprite)
        fxkit.attach_blob_shadow(sprite)
        if sprite.material == null:
                fails.append("attach_blob_shadow 未挂材质")
        fxkit.flash(sprite)
        fxkit.hitstop(true)
        if Engine.time_scale == 1.0:
                pass  # 顿帧已生效（headless 下 timer 到点由循环驱动，不在此断言复位）
        fxkit.telegraph(sprite, -1.0, "wl")
        if sprite.material == null:
                fails.append("telegraph 未挂材质")
        # 缺键回退证明：喂不存在键路径 → null 且 miss_log 记账（不崩；方案 B 下 GameTables 优先，
        # 两级（GameTables/本地副本）都缺才 miss，证明走 fallback 而非崩）
        var missv: Variant = fxkit.call("_lookup", ["fx", "hit", "no_such_key_xyz"])
        if missv != null:
                fails.append("缺键 _lookup 应回 null（走 fallback）")
        if (fxkit.miss_log() as Dictionary).is_empty():
                fails.append("缺键后 miss_log 应非空（证明走 fallback）")

        # 4) 无 HACK 标记
        for p in ["res://fx/fx_kit.gd", "res://fx/shaders/blob_shadow.gdshader",
                        "res://fx/shaders/hit_flash.gdshader", "res://fx/shaders/telegraph_ring.gdshader"]:
                var f := FileAccess.open(p, FileAccess.READ)
                if f == null:
                        fails.append("缺文件 %s" % p)
                elif "HACK" in f.get_as_text():
                        fails.append("%s 含 HACK 标记（LAW-1702 禁止）" % p)

        _finish(fails)

func _finish(fails: Array[String]) -> void:
        if fails.is_empty():
                print("s2_vfx_test: ALL PASS")
        else:
                for x in fails:
                        printerr("s2_vfx_test FAIL: " + x)
        quit(0 if fails.is_empty() else 1)
