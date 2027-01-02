# T-097 P2 · 角色八向 / 7 skin 引擎接入骨架（bridge_t086，2026-12-30）

> 状态：**bridge_t086_pending_real_dir8**（已打通加载/7 skin 切换/8 向播放/世界替换/HUD 与预设一致/Y-Sort 接地；当前贴图暂用 t086 8 向作桥接，**非最终**；豆包 8 向真帧到后同名/同字段替换，engine 不改）
> 边界：只改表现层；逻辑 `pos`/walkmask/寻路/建造/碰撞/物理未动；不接 P1/P2 之外 backlog、不扩玩法、不回 48 方格；未运行 `--import` 于 t086（仅复制到 `dir8/bridge` 后单独导入，已清理 tracked `.import` 副作用）。

## 1. 结论（≤3 行）

1. **骨架已通**：新增 `project/config/s2_actor_dir8.json`（player + 7 搭子 skin → 8 向 profile 表）；`JintuActorSprite.apply_dir8_profile()` 统一加载 8 向行/帧数/fps/cell/anchor/40px/色温；player/partner 入场自动注入，`main` 按 `persona_state.skin_id` 热切换世界内搭子，`PresetUi` 确认同步 HUD+世界。
2. **播放口径**：walk 8 帧 **12fps**（`row_order` 逐向独立行，真 8 向不翻转）；`idle` 未配 → 取 walk 当前朝向帧 0 静止（不跳旧三视角）；player attack 6 帧 12fps、gather 4 / hit 3（单朝向桥接）；搭子缺 attack/gather → 回退 walk 8 向占位（`mode=fallback_walk`），待真帧补齐。角色绘制高度 **40px**（48×24 格宽:高≈1.2:1），脚底锚点 `(24,48)` 按 scale 落地，Y-Sort 仍由 `IsoRender.IsoYSort` 代理承担。
3. **测试与截图**：`s2_actor_dir8_test` **36/0**；回归 `s2_preset_test` 52/0、`iso_render_test` 74/0、`map2_world_test` 52/0、`map2_connectivity_test` 13/0、`s1_close_test` 31/0、`data_separation_test` 55/0（白名单 1694→1705）；`s1_visual_test` 97/1 与 T-095 基线一致（t086 无 `.import` 的 threat 既定 fail，非本次引入）。实拍 `s2_dir8_world_archivist.png`、`s2_dir8_world_mechanic.png`、`s2_dir8_sheet_preview.png`。

## 2. 改动 / 新增文件

| 文件 | 性质 | 说明 |
|---|---|---|
| `project/config/s2_actor_dir8.json` | 新 | `enabled=true`、`art_status=bridge_t086_pending_real_dir8`、`fps=12`、`target_h_px=40`、`cell=[48,48]`、`anchor=[24,48]`、`row_order`（t086 行序 `s,sw,w,nw,n,ne,e,se`）、`mirror_fallback`、`actors`（`player` + `skin:<7 id>`）。每个 actor 含 `status/final/tint/dirs8.anims`。 |
| `project/godot/assets/jintu/dir8/bridge/`（5 PNG + 5 `.import`） | 新 temp | 从 t086 复制的桥接图：`player_walk_8dir_8x8.png`、`partner_walk_8dir_8x8.png`、`player_attack_8dir_6f.png`、`player_gather_S_4f.png`、`player_hit_S_3f.png`。**真帧同名替换或改配置 tex 路径。** |
| `project/godot/systems/game_tables.gd`（M） | 改 | 载入 `actor_dir8` 表；新增 `actor_dir8_enabled/profile/for_skin/defaults/status/actor_ids`（缺表/缺 skin 安全回退 `{}`，不崩）。 |
| `project/godot/systems/jintu_actor_sprite.gd`（M） | 改 | 新增 `apply_dir8_profile(profile)`（覆盖 dirs8 表/几何/fps/target_h/tint，失败保持旧表现）；`_resolve` 支持 exact/idle_hold/fallback_walk；`_process` 按 profile fps/frames 步进；`_apply_frame` 支持 dirs8 动作不依赖旧 rows 表并按帧 clamp；`get_facing_state` 增 `frames/fps/mode/profile/profile_status/final/scale/flip_h/tint/region`。 |
| `project/godot/entities/player.gd`（M） | 改 | `_build_art` 入场注入 `player` profile；新增 `get_dir8_state()`。 |
| `project/godot/entities/partner.gd`（M） | 改 | 新增 `skin_id/identity_name/dir8_state`、`set_skin_id()/set_identity_name()/get_dir8_state()`；入场默认 skin profile；切 skin 后更新 `_actor_base_y`（保证 40px 脚底锚点/上下微晃基线正确）；世界内名字跟随人设/自由命名。 |
| `project/godot/main.gd`（M） | 改 | `_ready` 读档后 `_apply_actor_identity()`；`_process` 监听 `persona_state.skin_id/display_name()` 变化 → `partner.set_skin_id()` + `set_identity_name()`（只表现层）。 |
| `project/godot/ui/preset_ui.gd`（M） | 改 | 说明文案更新为：「8 向桥接：player + 7 形象已接 8 向表（temp t086，真帧到后同名替换）；确认后 HUD/世界内同步」。 |
| `project/godot/tests/s2_actor_dir8_test.gd` | 新 | 36 条断言（表/7 skin/8 向/12fps/40px/idle/attack/fallback/世界/7 skin 热切/Y-Sort/接地/HUD/预设一致）。 |
| `project/godot/tests/iso_render_test.gd`（M） | 改 | D8b 对照件按 P2 注入同一 dir8 profile 后再比较本地变换（主场景 player 已合法变 8 向 40px）。 |
| `project/godot/tests/s1_visual_test.gd`（M） | 改 | main 的朝向/贴图断言按 `dirs8_active` 分支：开启时断言真 8 向 + walk 帧0 idle；关闭/单测旧路径保持原断言。 |
| `project/qa/tools/t097_dir8_capture.gd` | 新 | 窗口实拍脚本（世界两张 + 引擎预览板 + json）。 |
| `project/config/hardcode_whitelist.json`（M） | 改 | 重扫重生成 1694→1705（`data_sep_rescan_t097.json` 对账）。 |

## 3. 接口（给引擎后续/真帧交接）

**表结构（`s2_actor_dir8.json`）**
```json
{
  "enabled": true, "art_status": "bridge_t086_pending_real_dir8",
  "fps": 12.0, "target_h_px": 40.0, "cell": [48, 48], "anchor": [24, 48],
  "row_order": ["s","sw","w","nw","n","ne","e","se"],
  "mirror_fallback": {"w":"e","sw":"ne","nw":"se","e":"w","ne":"sw","se":"nw"},
  "actors": {
    "player": {"status":"bridge_t086","final":false,"tint":[1,1,1],
      "dirs8":{"anims":{"walk":{"tex":"res://...","frames":8,"fps":12.0},"attack":{...},"gather":{...},"hit":{...}}}},
    "skin:archivist": {"status":"bridge_t086","final":false,"tint":[...],
      "dirs8":{"anims":{"walk":{"tex":"res://...","frames":8,"fps":12.0}}}}
  }
}
```
- 真帧到件替换三种方式任一：① 同名覆盖 `assets/jintu/dir8/bridge/*.png`（保持 8 列×8 行、cell 48×48）；② 改表内 `tex` 到 `res://assets/jintu/dir8/<actor>/...`；③ 真帧行序若为 `N,NE,E,SE,S,SW,W,NW`，直接把该 actor/全局 `row_order` 改为该序、`status` 改 `real_dir8`、`final=true`。
- 6–8 帧任意：改 `anims.<anim>.frames`（6/7/8），fps 默认 12；`single_dir=true` 用于单朝向动作。
- 切 skin：`PartnerEntity.set_skin_id(skin_id)`（main 已按 `persona_state.skin_id` 自动调用）；切完 `get_dir8_state()` 返回 `profile/skin_id/status/final/tint/scale`。
- 40px：`target_h_px=40.0`，绘制高=`used_rect(48×48).size.y * (40/used_h)=40`（实测 40.00）；脚底锚点公式 `position = (-anchor.x*scale, feet_off - anchor.y*scale)`；`PartnerEntity._actor_base_y` 随之更新，微晃在此基线上 ±2/+3 px。

## 4. 测试 / 实拍证据（`project/qa/gates/T-097_20261230/`）

- 新测：`s2_actor_dir8_test.json`（pass=36, fail=0）— 覆盖 A 表/7 skin、B sprite 8 向/12fps/40px/idle/attack/fallback、C 世界 7 skin 热切 + IsoYSort/脚底锚点、D HUD/预设/世界名称与头像一致。
- 回归：`s2_preset_test.json` 52/0；`iso_render_test.json` 74/0；`map2_world_test.json` 52/0；`map2_connectivity_test.json` 13/0；`s1_close_test.json` 31/0；`data_separation_test_result.json` 55/0；`s1_visual_test.json` 97/1（threat 既定 fail，与 T-095 基线同）；`hardcode_scan_after.json` + `data_sep_rescan_t097.json`。
- 截图（1280×720）：`s2_dir8_world_archivist.png`（世界内 archivist 绿+阿绿，player SW / partner SE，HUD 头像/名同步）；`s2_dir8_world_mechanic.png`（切 mechanic 绿+阿机，player NE / partner NW）；`s2_dir8_sheet_preview.png`（引擎实拍预览板：player 8 向 / 7 skin SE 色温 / archivist 8 向）；`s2_dir8_capture.json` 含每张状态数据。

## 5. 复现命令

```powershell
# 新测（headless）
& 'D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe' --headless --path project\godot `
  --script res://tests/s2_actor_dir8_test.gd -- --evidence=<abs gate>
# 实拍（窗口 1280×720）
& 'D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe' --path project\godot `
  --rendering-method gl_compatibility --resolution 1280x720 `
  --script <abs>\project\qa\tools\t097_dir8_capture.gd -- --outdir=<abs gate>
# 切片
& $g --headless --path project\godot --script res://tests/iso_render_test.gd -- --evidence=<abs gate>
& $g --headless --path project\godot --script res://tests/s2_preset_test.gd -- --evidence=<abs gate>
& $g --headless --path project\godot --script res://tests/data_separation_test.gd -- --evidence=<abs gate>
```

## 6. 风险 / 待决

1. **全部 8 向贴图仍是 t086 桥接**（`status=bridge_t086, final=false`）：7 个 skin 共用同一张 `partner_walk_8dir_8x8.png`，仅用 `tint` 色温区分（临时可视化标记，非最终身份）；豆包真帧到件后按 §3 替换，`tint` 应回 `[1,1,1]` 或删除。
2. **搭子缺 attack/gather/hit 8 向真帧**：当前回退 walk 8 向播放（`mode=fallback_walk`，不跳旧三视角）；真帧补齐后写入 `dirs8.anims` 即可。
3. **角色 40px** 已按 T-097 落地；若 host/GLM 决定沿用 48px，只改 `s2_actor_dir8.json::target_h_px`（不改代码）。
4. **未跑 t086 原位 `--import`**（保持旧 s1_visual dirs8 不激活，旧测基线不变）；桥接件已复制到 `dir8/bridge` 并单独导入。若后续开启 t086 真件，需重新评估 `s1_visual_test` 与 `iso_render_test` 的 legacy 断言。
5. 未接 P1/P2 之外 backlog、未动逻辑/walkmask/建造/物理；截图里 `visual_proto` 仍为 T-095 temp 原型（`enabled=true`），不替代最终美术。