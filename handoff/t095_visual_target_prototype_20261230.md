# T-095 画面质量门 · visual target prototype（2026-12-30）

> 状态：**temp_prototype_only**（临时工艺样，仅作画面目标验证；真件由豆包/美术按同名接口替换，不接 P1/P2、不改逻辑/walkmask/建造/物理，不回 48 方格）
> 范围：在 T-093 E1 2:1 等距渲染壳（`systems/iso_render.gd` + `iso_view.gd`）之上叠加纯表现层；开/关由 `project/config/s2_visual_proto.json::enabled` 控制（false 则完全不建节点、回到 E1 原画面）。

## 1. 结论（≤3 行）

1. **画面目标小样已出一屏**：`project/qa/gates/T-095_20261230/t095_proto_v6.png`（1280×720 实机）+ `_closeup.png`（zoom 1.8），对比图 `t095_compare_before_after.png`、`t095_compare_vs_target.png`（旧 E1 / 原型 / host 概念目标三联）。
2. **做法**：地表改为低频成块选种 + 4 邻格双线性 smoothstep 软混合（shader 反算逻辑 px），叠加紫灰黄昏调色/紫苔干尘/暖土路/细颗粒；2D 光照=黄昏 `CanvasModulate` + 暖营火 `PointLight2D`（光池+衰减+轻闪）+ 2 个冷光菌 `PointLight2D`；装饰=羽化 Gemini `mu_decal` 地面贴片、临时营火/青菌精灵与 18 点克制孢子；每个 IsoProxy 加接触 AO 软椭圆；角色 `self_modulate` 统一色温；全屏后处理=冷紫/暖下色温 + 低频雾带 + 暗角 + 细颗粒 + 轻对比（layer=0，位于 HUD layer=1 之下，HUD 不被压暗）。
3. **回归**：`iso_render_test` 74/0、`data_separation_test` 55/0、`map2_world_test` 52/0、`map2_connectivity_test` 13/0、`s1_close_test` 31/0；`s1_visual_test` 97/1 与 T-093 基线完全一致（`threat 仍 sheet_ready=false（未接入新表）`，为 t086 `.import` 缺失的既定基线，非本次引入）。

## 2. 改动文件 / 接口

| 文件 | 性质 | 说明 |
|---|---|---|
| `project/config/s2_visual_proto.json` | 新 | 全部表现参数（`enabled`、`art_status=temp_prototype_only`、ground/lighting/decor/ao/actor_fill/post）。调参只改此表后重拍，无需 `--import`。 |
| `project/godot/systems/iso_visual_proto.gd` (+`.uid`) | 新 | 表现层节点 `VisualProto`：`setup(render)` / `process` / `info()` / `freeze_for_capture(t)`；内部 `ProtoGroundFX`、`ProtoDecor`、`ProtoSpores`、`ProtoPostFX`，并管理 `CanvasModulate`、`PointLight2D`、接触 AO、角色 fill。 |
| `project/godot/systems/shaders/iso_ground_fx.gdshader` | 新 | 地表软混合 + 调色 + 细节/土路（`v_world = MODEL_MATRIX*VERTEX` 反算逻辑 px）。 |
| `project/godot/systems/shaders/iso_post_fx.gdshader` | 新 | 后处理：色温/雾/暗角/颗粒/对比（`hint_screen_texture`）。 |
| `project/godot/systems/iso_render.gd`（M） | 改 | `setup()` 末尾建 `VisualProto` 子节点并 `vp.setup(self)`；`info()` 增加 `visual_proto`；其余（tile 逻辑/扫描/ysort/文字层）不动。 |
| `project/godot/assets/jintu/proto/`（10 PNG + 10 `.import`） | 新 temp | `wl8_inpaint_atlas.png`（豆包 wl 8-kinds 去透明角膨胀）、`glow_soft_white.png`、`light_radial.png`、`campfire_proto.png`、`mushroom_cyan_proto.png`、`spore_dot.png`、`proto_mu_decal_02/09/10/15.png`（Gemini mu_decal 切片椭圆羽化）。**全部标 temp，真件同名替换。** |
| `project/qa/tools/build_iso_visual_proto_assets.py` | 新 | 由 wl atlas / Gemini decals 生成上述 temp 资产。 |
| `project/qa/tools/t095_visual_proto_capture.gd` | 新 | 实拍脚本：map2_v1 + main.tscn，16 帧→设 spawn→`freeze_for_capture(3.2)`→zoom1.2 主图 + zoom1.8 近景 + json。 |
| `project/qa/tools/t095_make_compare.py` | 新 | 对比合成图 + 轻量画面指标。 |
| `project/qa/tools/build_data_sep_whitelist.py`（M）+ `project/config/hardcode_whitelist.json`（M） | 改 | `FILE_CLASS` 增 `systems/iso_visual_proto.gd`（presentation，纯表现）；白名单复扫重生成 1600→1694 条（新增 94 条全属该文件），其余 0 变化。 |

**复用与边界**
- 逻辑内核（`world.gd`、walkmask、寻路、建造、碰撞、`s2_tile_map.gd` 的 tile cell 数据、`iso_view.gd` 投影公式与反投影、相机/输入）**未改一行**；全部为渲染层叠加。
- 复用 `iso_render.gd` 的 `ground/decals/ysort` 节点与 `IsoProxy` Y-Sort；装饰挂 `render.decals`（不进 `IsoYSort` 子节点计数，D14 保持绿）。
- 接触 AO 是每个 `IsoProxy` 的子节点 `ContactAO`（`show_behind_parent=true`、`z_index=-1`，不叫 `AO`，不破坏 D8c）。
- 开关：`s2_visual_proto.json::enabled=false` → 不建节点，回到 T-093 E1 画面；`--headless` 测试不依赖该原型。
- 切换真件：豆包真件用同名替换 `project/godot/assets/jintu/proto/*.png` 或另给 `s2_visual_proto.json` 的 `decor.*_tex` 路径；地表若要接 8-kinds 真 atlas，只需替换 `wl8_inpaint_atlas.png`（保持 384×24，8 个 48×24 菱形顺序不变）。

## 3. 关键参数（`s2_visual_proto.json`）

- 地表：`tint_shadow=[0.25,0.21,0.32]`、`tint_light=[0.60,0.54,0.66]`、`dirt_col=[0.58,0.48,0.42]`、`clearing_mix=0.60`、`detail_strength=1.10`、`path={x0:950,y0:760,slope:-0.75,half_px:70,mix:0.62}`。
- 光照：`dusk_color=[0.86,0.82,0.98]`；营火 `color=[1.0,0.64,0.36] energy=0.84 texture_scale=1.65 flicker=0.07`（逻辑 `(1112,650)`）；冷光菌 2 灯 `energy=0.30/0.28 texture_scale=0.72/0.70`。
- 装饰：营火 `scale=1.75 glow_scale=1.05`；青菌 `modulate=[1.25,1.32,1.28]`；6 个羽化 mu_decal（alpha≈0.4，紫灰 mod）；孢子 `count=18 size=16 rise=54 alpha=0.95`。
- 角色 fill：player `[1.32,1.24,1.34]`、partner `[1.30,1.22,1.32]`、threat `[1.20,1.15,1.24]`。
- AO：`alpha=0.38`、`aspect=0.42`，宽度按 view/subkind（player/partner 46、threat 50、tree 74、rock 48、grass 22、default 28）；实测 `ao_nodes=55`。
- 后处理：`layer=0`、`vignette=0.50 grain=0.028 fog=0.14 grade_cool=0.22 grade_warm=0.14 contrast=1.06`；复现参数 `time_override=3.2`。

## 4. 造价/对比指标（1280×720，见 `t095_compare_metrics.json`）

| 指标 | 旧 E1 | 原型 v6 | 概念目标（仅参考） |
|---|---|---|---|
| 亮度均值 | 0.2945 | 0.2724 | 0.3921 |
| 亮度 std | 0.1778 | 0.1417 | 0.1256 |
| 饱和度均值 | 0.4296 | 0.3583 | 0.2003 |
| Sobel 边缘均值 | 0.02628 | 0.02249 | 0.02946 |
| 高频能量占比 | 0.1122 | 0.1012 | 0.0788 |

读法：v6 相对旧 E1 饱和度下降（紫灰黄昏压住暖棕/绿地色块）、边缘密度下降（菱形硬边消失）；与原目标相比仍偏暗/偏饱和，属“用 temp 资产能到的上限”，等真件（wl 真工艺地表 + 真角色/建筑/营火 sprite + normal map）再收口，不在本单扩范围。

## 5. 取证命令

```powershell
# 实拍（窗口模式）
& 'D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe' --path project\godot --rendering-method gl_compatibility --resolution 1280x720 `
  --script <abs>\project\qa\tools\t095_visual_proto_capture.gd -- --out=<abs>\t095_proto_v6.png --json=<abs>\t095_capture_v6.json
# 回归（headless，串行）
& $g --headless --path project\godot --script res://tests/iso_render_test.gd -- --evidence=<gate>
& $g --headless --path project\godot --script res://tests/data_separation_test.gd -- --evidence=<gate>
# 对比图 + 指标
python project\qa\tools\t095_make_compare.py D:\GameDev\project\ashland-s2
```

## 6. 证据（`project/qa/gates/T-095_20261230/`）

- 最终图：`t095_proto_v6.png`、`t095_proto_v6_closeup.png`；迭代留档 `t095_proto_v1..v5(.png/_closeup.png)` + `t095_capture_v1..v6.json`（`SHOT ok=true size=(1280,720)`、`SHOT2 ok=true`）。
- 对比：`t095_compare_before_after.png`、`t095_compare_vs_target.png`、`t095_compare_metrics.json`。
- 测试：`iso_render_test.json`（74/0，`ev.iso_info.visual_proto.active=true`、`ao_nodes=55`、`post_layer_index=0`）、`data_separation_test_result.json`（55/0）、`map2_world_test.json`（52/0）、`map2_connectivity_test.json`（13/0）、`s1_close_test.json`（31/0）、`s1_visual_test.json`（97/1，与 T-093 基线同 fails）、`hardcode_scan_after.json`、`data_sep_rescan_t095.json`。
- 清单：`T-095_20261230_manifest.json`（含全部交付文件 sha256）。

## 7. 风险 / 待决

1. **全部资产为 temp**：`proto/` 下营火/青菌/柔光/径向光/孢子/羽化 decal 均由脚本生成，只为验证效果；真件到位后同名替换或改 `decor.*_tex` 路径，`art_status` 仍为 `temp_prototype_only`。
2. **角色仍走旧 sheets 回退**：t086 5 件无 `.import` → dirs8 未启用（T-091 既定状态），角色 fill 仅 +`self_modulate`；P2 启用 t086 后需复验 fill/颜色与脚底锚点。本次未跑 `--import`。
3. **性能**：地表 shader 仅一块全屏 ColorRect，按像素算 fbm/4 邻格插值，gl_compatibility 1280×720 实拍正常；未在低端机/大分辨率下度量帧时间（P1 前需测一次 1920×1080）。
4. **后处理与 HUD**：后处理在 `layer=0`，HUD 在 layer=1 实测未被压暗；若后续 HUD 层序调整需复验。
5. **范围**：未接 P1/P2、未扩玩法、未回 48 方格、未动逻辑/walkmask/建造/物理；mu decal 只用了 4 张 Gemini 羽化切片，未批量纳入。
6. **测试证据**：`s1_visual_test` 的 1 条 fail 为 t086 已知基线，不是本单回归；如大肥鱼要求，可另开 P2 处理。