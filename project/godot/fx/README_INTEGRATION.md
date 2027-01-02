# fx/README_INTEGRATION.md — A-106-VFX 施工包接入说明 v1.2（给全栈开发）
# v1.2 变更（A-109-VFX 收口，T-086）：① 单一接触阴影口径（blob 改专用影子子节点 + AO 隐藏策略，修双影与 blob/flash 材质冲突）；② 新增动画取消/输入缓冲（fx.combat 节 + FXKit ⑥组接口）。

## 1. 包内容
```
fx/
  s2_vfx.json                    # VFX 唯一真源表 v2（业务数值全在此，代码零硬编码）
  fx_kit.gd                      # FXKit autoload（单一接触阴影/闪白/顿帧/震动/击退参数/预警圈/取消缓冲）
  shaders/blob_shadow.gdshader   # 接地 blob 阴影（gl_compatibility 可用）
  shaders/hit_flash.gdshader     # 受击闪白（挂本体 Sprite 材质）
  shaders/telegraph_ring.gdshader# 预警圈由虚变实（三生态共用，换 uniform 不换代码）
tests/
  s2_vfx_test.gd                 # headless 回归（表结构/缺键回退/AO 隐藏/缓冲消费/无 HACK）
```

## 2. 单一接触阴影 · 收口口径（T-086 与幻影对齐结论，全栈按此接线）
问题：v1.1 里 blob 与既有可采集物 AO 贴片会双影；且 blob_shadow 与 hit_flash 都是 canvas_item
shader，若都挤在本体同一 Sprite 材质上，blob shader 只输出阴影会吃掉本体绘制（材质冲突）。
口径（四条，全场景唯一）：
1) **唯一接地阴影实现 = blob 专用影子子节点**：`FXKit.attach_blob_shadow(body, source_sprite)`，
   在实体根（脚底锚点）下建 `BlobShadow` Sprite2D（共用本体纹理，`show_behind_parent=true`），
   本体材质不占用——留给 hit_flash / 后续生态 tint。
2) **既有 AO 贴片**：`fx.blob_shadow.ao_policy` 默认 `hide_ao`，attach 时自动把本体子节点中
   group `ao_deco` 的 CanvasItem `visible=false`（不删，可回退）；也可显式传 `ao_node` 参数。
   全栈需给可采集物现有 AO 装饰节点加 group `ao_deco`（一行）。
3) **辨识语义不变**（A-100 口径）：可采集=有接触阴影（由 blob 承担）+近距出名；
   不可采集=无阴影/调暗/不出名。
4) **接口变更声明**：v1.1 的 `attach_blob_shadow(sprite)` 签名废弃，改
   `attach_blob_shadow(body: Node2D, source_sprite: Sprite2D, ao_node: CanvasItem = null)`；
   全栈尚未接线（A-108 记录「留下一批」），此刻切换零返工。

## 3. 接入步骤（全栈，均不碰现有判据表）
1. 拷贝 `fx/` 到工程根、`tests/s2_vfx_test.gd` 到 `tests/`；project.godot Autoload 注册：
   `FXKit="*res://fx/fx_kit.gd"`（建议放在 TuningOverrides 之后）。
2. 56 数据分离收口（已按 A-108 选 B 收口）：`s2_vfx.json` 并入 config 清单，GameTables
   getter `vfx_val(path)` / `vfx_biome(biome)` 吃 TuningOverrides，FXKit `_lookup` 一处接入，
   缺键行为不变（记 miss 回退默认，不崩）。
3. 接线点（v1.2）：
   - **单一接触阴影**：实体生成处 `FXKit.attach_blob_shadow(body, body_sprite)`
     （玩家/搭子/腐犬/可采集物；不可采集物不挂）。
   - **闪白**：受击回调处 `FXKit.flash(本体sprite)`（本体材质=hit_flash.gdshader，全栈挂上即可）。
   - **顿帧**：命中判定处 `FXKit.hitstop(true/false)`。
   - **震动**：相机创建后 `FXKit.register_camera(cam)`；受击 `FXKit.add_trauma(...)`（读表 fx.hit.shake_*）。
   - **击退**：顿帧结束后 `velocity = dir * FXKit.knockback_speed()`，摩擦用 `FXKit.knockback_friction()`（mover 已物理化）。
   - **预警圈**：威胁 AI 进 TELEGRAPH 状态 `FXKit.telegraph(node, warn_s, biome_key)`；
     warn_s 读各自预警表，计时归零才结算伤害（表现层不碰数值）。
   - **输入缓冲**（玩家状态机）：按键产生 `FXKit.buffer_input("attack"/"dodge"/...)`；
     状态机可切换时 `var act := FXKit.take_buffered()`，非空则转对应状态。
   - **动画取消**：攻击动画播放到 `cancel_window_ratio()`（表值 0.5=前摇后摇过半）后
     `FXKit.is_cancellable_into(目标动作)` 为真即允许硬取消。
4. 生态键名：`wl` / `oa` / `mu`（已与 A-106-PLAY ID 域对齐）。

## 4. 验证
- headless：`--headless --import` 后跑 `tests/s2_vfx_test.gd`（断言：表可加载、biomes=3、
  fx.combat 四键齐、AO 隐藏生效、缓冲消费/过期清空、缺键回退不崩、无 HACK 标记）。
- 实机：① 可采集物单影（AO 被隐藏、仅 blob）；② 闪白 0.08s 与 blob 影子同屏互不干扰；
  ③ 轻/重顿 0.04/0.07s + trauma² 震动；④ 攻击后摇前 0.18s 内按移动键可取消转向；
  ⑤ 三生态预警圈颜色/样式不同、由虚变实渐变。
- 参数全走 `s2_vfx.json` v2，运行时改表数值即时生效（FXKit 每次读内存字典）。

## 5. 边界声明
- 本包不动任何既有判据表/代码，不动 S1 现有腐犬逻辑；取消/缓冲的状态机接线由全栈执行，
  FXKit 只提供表驱动数值与缓冲存取，不替状态机做决定。
- Light2D 阴影、GPUParticles2D 环境粒子（沙尘/萤火/孢子）为第二批：需目标机性能实测后
  按 s2_vfx.json 增 `particles` 节再落地。
