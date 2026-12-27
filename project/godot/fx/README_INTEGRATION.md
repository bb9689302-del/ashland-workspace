# fx/README_INTEGRATION.md — A-106-VFX 施工包接入说明（给全栈开发）

## 1. 包内容
```
fx/
  s2_vfx.json                    # VFX 唯一真源表（业务数值全在此，代码零硬编码）
  fx_kit.gd                      # FXKit autoload（闪白/顿帧/震动/blob阴影/预警圈驱动）
  shaders/blob_shadow.gdshader   # 接地阴影（单材质，gl_compatibility 可用）
  shaders/hit_flash.gdshader     # 受击闪白
  shaders/telegraph_ring.gdshader# 预警圈由虚变实（三生态共用，换 uniform 不换代码）
tests/
  s2_vfx_test.gd                 # headless 回归（真源表加载/缺键回退/无硬编码数值）
```

## 2. 接入步骤（全栈，均不碰现有判据表）
1. 拷贝 `fx/` 到工程根、`tests/s2_vfx_test.gd` 到 `tests/`；project.godot Autoload 注册：
   `FXKit="*res://fx/fx_kit.gd"`（建议放在 TuningOverrides 之后）。
2. 56 数据分离收口（推荐，二选一）：
   - A（最小改动）：FXKit 直接读 `res://fx/s2_vfx.json`（现状，零依赖）；
   - B（收口进 GameTables）：把 `s2_vfx.json` 并入 config 清单，GameTables 增 getter
     `vfx_val(path: Array)` / `vfx_biome(biome)`，FXKit 改走 getter 以吃到 TuningOverrides 覆写。
     缺键行为不变（记 miss 回退默认，不崩）。选 B 时 FXKit 仅改 `_lookup` 一处。
3. 首批接线点：
   - **blob 阴影**：在物件/角色 Sprite2D 生成处调 `FXKit.attach_blob_shadow(sprite)`
     （可采集=有 AO+阴影；不可采集=无阴影，沿用 A-100 辨识口径）。
   - **闪白**：威胁/玩家受击回调处调 `FXKit.flash(sprite)`。
   - **顿帧**：命中判定处调 `FXKit.hitstop(true/false)`（重/轻）。
   - **震动**：相机创建后 `FXKit.register_camera(cam)`；受击/近爆 `FXKit.add_trauma(0.25/0.5)`（值读表 fx.hit.shake_*）。
   - **击退**：顿帧结束后给 `knockback_px_s` 初速 + `knockback_friction_px_s2` 摩擦衰减（mover 已物理化，直接加 velocity）。
   - **预警圈**：威胁 AI 进 TELEGRAPH 状态时 `FXKit.telegraph(node, warn_s, biome_key)`；
     warn_s 读各自预警表，计时归零才结算伤害（表现层不碰数值）。
4. 生态键名：`wl` / `oa` / `mu`（与 s2_* 生态 ID 域对齐由火花定，接入时若改名只改 biomes 节键名）。

## 3. 验证
- headless：`--headless --import` 后跑 `tests/s2_vfx_test.gd`（断言：表可加载、biomes=3、缺键回退不崩、Engine.time_scale 复位、无 HACK 标记）。
- 实机：blob 阴影贴脚/闪白 0.08s/轻顿 0.04s 重顿 0.07s/震动 trauma² 衰减/三生态预警圈颜色样式不同。
- 参数全走 `s2_vfx.json`，运行时改表数值即时生效（FXKit 每次读内存字典；改文件需重启或后续接 reload）。

## 4. 边界声明
- 本包不动任何既有判据表/代码，不动 S1 现有腐犬逻辑；击退数值只提供表键，接不接由全栈定。
- Light2D 阴影、GPUParticles2D 环境粒子（沙尘/萤火/孢子）为第二批：需目标机性能实测后按 s2_vfx.json 增 `particles` 节再落地。
