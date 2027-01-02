# 美术交付 · WP9a 烘焙地表 v1（2026-12-22）

给 DeepSeek / 大肥鱼；对应 host“地图还是没优化、跟三张概念图差得远”的反馈与已定口径 `art_wp9a_terrain_combo_20261222.md`。

## 结论

WP9a 不硬上 4 层 shader，改用**一张按 PLAY_RECT 与固定 LAYOUT 定制的烘焙地表**。已完成候选并通过美术自检：道路明度、营地踩实圆、龟裂/菌毯分区、边缘密度与接地都成立，16 个底层对象叠合无悬浮、无画死资源重影。状态＝**候选待接入，未进 Godot**。

## 取图

- 导入用（1×，精确 PLAY 尺寸）：
  `art/raw/candidates_v2/20261222_s1_wp9a_terrain_pack/final/art/jintu/terrain/wp9a_camp_baked_1216x520.png`
- 原生母版（约 1.93×，2348×1004）：同包 `source/wp9a_camp_baked_native.png`
- QA：同包 `qa/wp9a_mockup_entities_1280x720.png`（净效果）、`wp9a_anchors_1280x720.png`（碰撞/脚底偏移）、`wp9a_zoom_x2.png`（局部）
- 清单：同包 `candidate_manifest.json`

## DeepSeek 接入要点

1. 用单个底图节点贴 `PLAY_RECT = Rect2(32,112,1216,520)`；**保留“可换一张底图”的接口，不要把 camp 平铺写死**（host/协调已明确：接入前单张 camp 仅占位）。
2. 底图**只有地面**。树/岩/草/掉落/玩家/搭子/腐犬仍按 `handoff/art_wp9a_vertical_slice_map_20261222.md` 用各自 sprite、统一 scale、脚底锚与接触 AO 叠加，并保持 Y-sort；不要把底图里的贴地纹理当成可碰撞/可采集对象。
3. 顶部 112 为 HUD 安全区、PLAY 外区域不由本图负责；QA 合成图上下黑边只是 mockup 背景。
4. 相机 zoom 1.2、32px/m、PLAY 与 LAYOUT 均不变；接入后以 1280×720 实机截图回传，美术据此微调各 `FEET_OFF` 与 scale，不改 `world.gd` 坐标和测试断言。
5. 资源拷贝/`.import`/`--headless --import`、wp0–wp8 回归归工程；美术未改任何 `.gd/.tscn/config`，未覆盖 `art/final`。

## 已知项 / 不阻塞

- 路径是视觉引导，未逐碰撞圆绕路；`tree_02(430,560)` 等贴近岔路，按“路边巨菌”可接受。若 host 实机判定挡路，美术定点弱化该脚底圈路面，不移动 LAYOUT。
- 本版边缘围合＝烘焙密菌/暗角 + 既有树石；未接 3/4 透视崖壁模块（WP9a 无对应实体，透视匹配留 S1）。
- 无营火/火把动态暖光（host 已排除该类实体进 WP9a）；营地暖调是烘焙土壤色。
- 水洼、崖壁转角、可平铺车辙段等拼缝件，等 S1 可重排地图/F1 权重管线再定点补，不影响本切片。

## 复跑

合成脚本：`art/raw/candidates_v2/20261222_s1_wp9a_slice_qa/compose_wp9a_qa.py`
换底图：环境变量 `WP9A_BG=<图路径>`、`WP9A_TAG=<输出后缀>`；不带变量时输出旧 camp 占位 QA。
