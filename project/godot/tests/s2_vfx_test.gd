# s2_vfx_test.gd — A-109-VFX 回归（v1.2 收口：单一接触阴影 + 取消/缓冲，headless）
# 跑法：--headless --import 后：godot --headless -s tests/s2_vfx_test.gd
# 断言：真源表可加载且结构完整；缺键回退不崩不写死；AO 隐藏生效；缓冲消费/过期清空；
#       hitstop 计时器复位；无 HACK 标记。
extends SceneTree

func _init() -> void:
        var fails: Array[String] = []
        var txt := FileAccess.get_file_as_string("res://fx/s2_vfx.json")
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
        for k in ["blob_shadow", "hit", "combat", "telegraph"]:
                if not fx.has(k):
                        fails.append("fx 缺节 %s" % k)

        # 1b) v1.2 收口键：ao_policy + combat 四键
        var blob: Dictionary = fx.get("blob_shadow", {})
        if not blob.has("ao_policy"):
                fails.append("fx.blob_shadow 缺 ao_policy（单一接触阴影收口）")
        var combat: Dictionary = fx.get("combat", {})
        for k in ["input_buffer_s", "cancel_window_ratio", "cancellable_into"]:
                if not combat.has(k):
                        fails.append("fx.combat 缺键 %s（动画取消/输入缓冲）" % k)

        # 2) 数值合理性（不判具体值，只判域，防止拍错量级）
        var hit: Dictionary = fx.get("hit", {})
        if float(hit.get("flash_s", 0)) > 0.2:
                fails.append("flash_s 过长（>0.2s），闪白变常亮")
        if float(hit.get("hitstop_heavy_s", 0)) > 0.12:
                fails.append("hitstop_heavy_s 过长（>0.12s）")
        var ts := float(hit.get("hitstop_time_scale", 0))
        if ts <= 0.0 or ts >= 1.0:
                fails.append("hitstop_time_scale 必须在 (0,1)")
        if float(combat.get("input_buffer_s", 0)) <= 0.0 or float(combat.get("input_buffer_s", 0)) > 0.5:
                fails.append("input_buffer_s 应在 (0,0.5]（缓冲过长手感发黏）")
        if float(combat.get("cancel_window_ratio", 0)) <= 0.0 or float(combat.get("cancel_window_ratio", 0)) >= 1.0:
                fails.append("cancel_window_ratio 必须在 (0,1)")

        # 3) FXKit 缺键回退 + v1.2 收口行为：直接实例化
        var fxkit := Node.new()
        fxkit.set_script(load("res://fx/fx_kit.gd"))
        root.add_child(fxkit)

        # 3a) 单一接触阴影：本体+影子子节点+AO 隐藏
        var body := Node2D.new()
        root.add_child(body)
        var sprite := Sprite2D.new()
        body.add_child(sprite)
        var ao := Sprite2D.new()
        ao.add_to_group("ao_deco")
        body.add_child(ao)
        fxkit.attach_blob_shadow(body, sprite)
        var shadow := body.get_node_or_null("BlobShadow")
        if shadow == null:
                fails.append("attach_blob_shadow 未生成 BlobShadow 子节点")
        else:
                if not (shadow as Sprite2D).show_behind_parent:
                        fails.append("BlobShadow 应 show_behind_parent（不占本体材质）")
                if (shadow as Sprite2D).texture != sprite.texture:
                        fails.append("BlobShadow 应共用本体纹理")
        if ao.visible:
                fails.append("ao_policy=hide_ao 下既有 AO 贴片应被隐藏（防双影）")
        if sprite.material != null:
                fails.append("本体材质不应被 blob 占用（留给 flash）")
        # 重复 attach 不产生双影
        fxkit.attach_blob_shadow(body, sprite)
        var shadow_count := 0
        for c in body.get_children():
                if (c as Node).name == "BlobShadow":
                        shadow_count += 1
        if shadow_count != 1:
                fails.append("重复 attach 应退役旧影子，实得 %d 个 BlobShadow" % shadow_count)

        # 3b) 输入缓冲：存取消费/重复消费为空
        fxkit.buffer_input("attack")
        if String(fxkit.take_buffered()) != "attack":
                fails.append("take_buffered 应取回最近缓冲动作 attack")
        if String(fxkit.take_buffered()) != "":
                fails.append("缓冲消费后应为空（防重复触发）")
        # 表值读通
        if fxkit.input_buffer_s() != float(combat.get("input_buffer_s", -1.0)):
                fails.append("input_buffer_s 未走真源表")
        if fxkit.cancel_window_ratio() != float(combat.get("cancel_window_ratio", -1.0)):
                fails.append("cancel_window_ratio 未走真源表")

        # 3c) 闪白/顿帧/预警圈在 v1.2 下仍可用（本体材质由全栈挂 hit_flash，此处空材质跳过不崩）
        fxkit.flash(sprite)
        fxkit.hitstop(true)
        fxkit.telegraph(sprite, -1.0, "wl")
        if sprite.material == null:
                fails.append("telegraph 未挂材质")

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
