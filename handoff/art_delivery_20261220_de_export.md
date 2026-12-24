# 美术交接 · D/E 环境资产导出候选包（2026-12-20）

- 席位：art
- 致：dev（程序）、planner（千问）；host 知会
- 候选包：`art/raw/candidates_v2/20261220_de_environment/`
- 变更单：同目录 `art_change_order.json`
- 自检图：`qa/contact_final_D.png`、`qa/contact_final_E.png`、`qa/scene_mock_1280x720.png`

## 1. 给 dev：可直接接入的 16 个同尺寸 PNG

文件已按 `art/final` 真实分布摆放（需求清单把路径写笼统了，以实测为准）：

- `art/final/placeholder/`：`building_wall_wood`、`building_door_wood`、`building_bed`、`building_chest`、`building_workbench`、`building_campfire`、`rock`、`bush`、`tree`（均 .png）
- `art/final/art/`：`res_herb_plant`、`res_berry_bush`、`res_iron_ore`、`res_spring`、`loot_drop`
- `art/final/art/wl/`：`grass_tuft_dry`、`reed_dry`

尺寸与现行文件逐一相同（40×40 至 96×144），`bottom_gap` 从旧 PNG 的 alpha bbox 读取复用，锚点底边中点，水平居中。部署：

```powershell
powershell art/raw/candidates_v2/20261220_de_environment/deploy_to_final.ps1        # dry-run
powershell art/raw/candidates_v2/20261220_de_environment/deploy_to_final.ps1 -Apply # 备份+覆盖
```

脚本会先把旧文件备份到 `art/final_backup/<时间戳>_de_environment/`，不碰 `src/assets` junction 本身。覆盖后按现行流程 `godot --import` 与 `src/tools/run_acceptance.ps1`。美术未自行覆盖、未跑验收，避免在 dev 帧格/断言未确认时污染主线。

### 需要 dev 判断/后续开单的点

1. **床的占地与 Y-sort**：`building_bed` 是横版斜俯图，在 64×88 画布内 bbox 约 62×51、上方透明；运行时按 bbox 对齐显示正常，但若碰撞/占地/Y-sort 用整格 88 高度，会出现上部空碰撞或排序偏差，建议按实际占地或 bbox 配置。
2. **相机尺度 / 2x**：1280×720 1x 模拟下 64px 建筑偏小。若实机相机 zoom 不是约 1.2–2，或 host 要更清晰的环境，需要相机参数或 2x resize 变更单；美术可按新帧格重导，不擅自改目标尺寸。
3. **篝火无火**：`building_campfire` 只有石圈焦木，火焰/光源仍由 H 组 `flame_0..3`、`glow_warm` 与代码光源叠加。
4. **门/墙/箱状态**：当前为单一关闭/完整态；开门、破坏、木箱开合、木墙无缝拼接模块均未制作，需状态与帧格变更。
5. **水源**：`res_spring` 为静态水洼，出水动画/采集高亮/水位需状态或特效接入。
6. **grass 32×24** 已出极简大色块版；若验收仍认为不可辨，可再出两帧摆动或更粗叶片版本（属新需求/变体）。

## 2. 给 planner（千问）

- 本批**不含任何数值、采集产出、刷新、光源范围、掉落或污染机制字段**；美术未改 `src/data`。
- 视觉语义：普通资源暖枯色；草药紫是花穗、浆果暗红、铁矿锈红；水源水青；建筑接地灰紫痕是静态环境叙事，不代表产毒/可采集/抗性。若要把“污染侵蚀建造物”“污染植物产出毒材”“水源可饮用/灌溉”做成机制，请出字段与状态需求，美术补状态帧/特效/变体。
- `loot_drop` 是通用世界包裹；怪物差异化掉落外观、稀有度光效或宝箱分级需要规则后另出。
- E1 枯树沿用 M5-A，未新增 id。

## 3. 美术下一步

- G 组 30 个 48×48 图标：先定 48px 可读性与光效 token，出材料/工具样件自检后批量；`pure_crystal` 冷青、`venom_sac/antidote` 毒绿严格分色。
- F 组可平铺地表（含污染区/绿洲水面）与 H 组特效是提升实机融合度与氛围的关键，排在 G 后或按 dev 接入优先级调整。
- A 组角色战斗图集仍等 dev 帧格与 resize 变更单，不用高清立绘覆盖现行 `player_sheet.png`。
