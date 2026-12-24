# 美术沟通件 · D/E 场景“悬浮/不融入”诊断与接地需求（2026-12-20）

- 席位：art
- 致：dev（程序）、planner（千问）；host 反馈驱动
- 关联：候选包 `art/raw/candidates_v2/20261220_de_environment/`、预览 `qa/scene_mock_v3_grounded.png`、脚本 `art/raw/generators/preview_de_scene_v3.py`

## 1. host 反馈

D/E 物件单体可看，但摆在一起“悬浮、像飘着、突兀、不自然”。该反馈针对美术本地 1280×720 合成预览，不是 Godot 实机截图；但暴露的接地与地表问题在接入后大概率仍存在，需在 F 地表与阴影接线上一并解决。

## 2. 美术诊断（已核对现行代码）

1. **阴影被统一成固定宽度**：
   - 建筑 `building_manager.gd::_add_building_shadow` 与资源 `world.gd::_add_resource_shadow` 都把阴影贴图 `fit = 64 / tex_width`、`position=(0,6)`、`modulate=(0.18,0.12,0.08,0.38)`。
   - 结果 192 宽的 `shadow_tree`、128 宽的 `shadow_building/soft`、96 宽的 `shadow_rock` 最终都显示约 64 宽；96 宽工作台/大树影偏小，56 宽箱子影偏大，且 y 偏移不随每件脚底构图变化。
2. **地面缺承接层**：现行 `sand_v*` 是早期平涂 128 占位，营地 `camp_v*` 与建筑摆放位置不绑定；建筑脚下没有踩实土、压痕、积土或砾石密度，物体与地面之间缺少中间过渡，纯靠一个小椭圆影，容易像贴纸。
3. **透视俯仰有差异，但不建议逐件盲重画**：门偏正视、篝火/水源偏顶视、家具为 45° 斜俯。门/墙本质是立面拼接构件，当前墙没有门洞与无缝拼接模块，预览把它们当独立物摆放放大了违和；应随“墙-门拼接模块/占地”一起做，而不是单独重画一张门。
4. **装饰/掉落阴影分层需 dev 确认**：`_add_resource_shadow` 只覆盖 tree/rock/iron/bush/herb/berry/spring；`grass_tuft_dry`、`reed_dry` 可能走 decor 层（`z_index=-4`）而非 resource 实体，`loot_drop` 可能归掉落/拾取系统。是否补影、在哪一层补，由 dev 按节点类型决定；美术可提供 `shadow_soft` 与新接地贴花。

## 3. 美术建议的阴影/接地规格（数值为视觉建议，非已改代码）

- 阴影目标宽度按**物体 alpha body 宽 × 系数**，不再全局 64；y 偏移以“脚底接触边”为准，建议从 +6 收到约 +3~+5 并允许 per-id 微调。

| 类别 | 贴图 key | 宽系数(相对 body 宽) | 备注 |
| --- | --- | --- | --- |
| tree | shadow_tree | 0.90–0.95 | 高物可保留右下方向感，仍用柔边，不做硬长影 |
| rock / iron_ore | shadow_rock | 0.90–0.95 | |
| wall / workbench / spring | shadow_building 或 rock | 0.90–1.00 | 工作台/水源占地宽，影不能压到 64 |
| bed / campfire | shadow_building | 0.95–1.05 | 扁斜俯物体影呈横椭圆 |
| chest / door | shadow_building | 0.70–0.85 | 门若作为墙构件，影随墙段而非单门 |
| bush / berry / herb / reed | shadow_soft | 0.55–0.80 | 按丛幅，草苇取小值 |
| loot_drop（若掉落层需要） | shadow_soft | 0.55–0.65 | 由掉落物系统挂，不与资源函数混用 |

- 透明度维持深褐低 alpha（约 0.32–0.42），大树/建筑可略高；禁止把阴影烘焙进 sprite（需求与 Y-sort/翻转约束）。
- **接地压土/踩实层**：建议新增低对比暖褐不规则贴花（建筑地基、营地踩踏），放在 decal 层（`z_index=-6`）或建筑放置时由代码生成；美术可按 F4 规格出 `decal_ground_pack_*`，走 new_asset 变更与 manifest。营地建筑密集区可由 `camp` 地表变体 + 放置压土 decal 共同承接。
- 以上若改 `world.gd` / `building_manager.gd`，注意现行 M4 验收含 `_shadow_count>=120`、层级 `z_index`、投影件数量等断言；建议只改缩放/偏移/modulate 与 per-id 映射，不删节点、不改计数与层级，改后跑 `run_acceptance.ps1`。

## 4. 美术侧下一步（无需 host 选风格）

1. **F 组地表优先级前移**：先重做营地 `camp` 与沙地/砾石的低频大块变化、踩实与车辙砾石密度，让建筑有地面可落；保证 128 无缝、亮度差达标（需求 F1）。
2. 出建筑/营地**接地压土 decal** 样件（透明、低对比、可 modulate），与 F4 同管线。
3. 墙-门拼接/门洞、木墙无缝模块作为独立拼接需求，待 dev 给格距/朝向再出，不把单段墙当可平铺墙。
4. D/E 已导出的 16 个 sprite 底边锚点与 `bottom_gap` 不变；若 dev 实机发现某件脚底接触边与阴影仍有偏差，按 id 给我截图，我只调导出画布底边/必要时出接地 decal，不改碰撞数值。

## 5. 复现预览

```powershell
python art/raw/generators/preview_de_scene_v3.py
# 输出 art/raw/candidates_v2/20261220_de_environment/qa/scene_mock_v3_grounded.png
```

v1（弱统一影）、v2（轮廓压扁黑影，已证伪）、v3（F3 贴图按 body 宽）脚本分别为 `preview_de_scene.py`、`preview_de_scene_v2.py`、`preview_de_scene_v3.py`；仅用于本地视觉验证，不代表最终引擎阴影实现。
