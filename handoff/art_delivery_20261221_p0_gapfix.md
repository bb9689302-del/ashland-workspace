# 美术交接 · 2026-12-21 P0 缺件补齐第一批（L1 地表 + L4 透明底）

> 给 host / dev / planner。只作沟通与交接，不进 `src/data`、不改任何数值与代码。
> 候选包：`art/raw/candidates_v2/20261221_p0_gapfix/`（44 个 PNG，**尚未覆盖 `art/final`**）。
> 对账依据：`handoff/planner_comm_20261221_gap_fix.md`、更新版 `contracts/art_requirements_v1.md` §L、`handoff/00_current_state.md` §12–13、dev 真实加载代码。

---

## 1. 本批交付（44 件，全部 replace_existing）

### L1 F1 去格子感地表 27 件（128×128，`art/m4/`）
- `sand / gravel / forest / camp / danger / pollution / oasis_ground` 各 v1–v3（21）；`oasis_water_a`、`oasis_water_b` 各 v1–v3（6）。
- 做法：周期 value-noise fbm 低频大色块 + 中尺度土质/浮雕 + 细颗粒，群系专属特征（沙风纹、砾石、腐枝、营地碎龟裂与炭屑、焦土骨渣、污染多尺度绿紫软渍与稀疏脓点、湿土干草、水面 A 柔波/B 碎浪）；全部按强制色板，冷青=纯能、绿紫=污染、水青=绿洲未混用。
- 自测（脚本 `gen_terrain_l1.py`，可复跑）：
  - 同群系三变体平均亮度差 ≤ **0.67**（L1 要求 ≤6%）；
  - 普通群系 p95−p5 亮度跨度 ≤30、水面 ≤49（旧 §3 上限 12%/水面 30% 量级内，统计为简单均值口径，偏保守）；
  - 左右/上下边缘跳变与内部相邻差同量级（周期噪声 + wrap 细节，四边连续）；
  - QA：`qa/L1_contact_tiles.png`（9 群系×3）、`qa/L1_tiling_check.png`（代表群系 4×4 平铺）。
- 文件名、尺寸、`terrain_manifest.json`、群系分类与世界生成**全部不变**；`world.gd` 仍按 manifest 逐张 blit 成 atlas 行，shader/掩码/域扭曲无需改。
- **F2 断崖 9 / F3 阴影 4 / F4 贴花 8 本批未重画**：实测文件齐全、尺寸与 manifest 一致，且 M4 已由 ground shader、`CliffLayer`、`DecalLayer` 与统一柔影接管，`_selftest_m4_terrain.gd` 109 断言覆盖；它们不是“128 平涂重复地表”。`00_current_state.md` §6.1 的崖壁块状观感是独立遗留，若 host 实机仍点名，再按同尺寸单开 F2 批次，不与本次地表替换混在一起制造回归。

### L4 透明底抠图 17 件（尺寸不变）
- 七职业皮肤 14：`art/skins/<key>_avatar.png`（170×170）、`<key>_front.png`（260×660），key = archivist/botanist/crafter/explorer/mechanic/scout/survivalist。
- 主角 3：`art/player/player_avatar.png`（168×168）、`player_avatar_512.png`（512×512）、`player_front.png`（250×600）。
- 源图是**浅蓝网格坐标纸方底**（不是白圆盘本身）；头像经 UI 圆形遮罩后网格方底显成“圆盘”。本批用 general 抠图把网格纸整体转为真 alpha，发丝/望远镜/工具边缘无白边灰边；构图与人物在原画布中的位置、脚底基线保持不变（未做 crop 重排），UI 布局与圆裁逻辑不动。
- QA：`qa/contact_L4_cutout.png`（棋盘格底，头像行+全身行）。

> 数量/路径与策划文档两处出入，**以 dev 代码为准并请 planner 回写需求**：
> 1. §L4 标题写“9 件”，同条又写“7 皮肤 avatar/front + 主角 front/avatar”，实际游戏引用为 14+3=**17 个文件**（主角含 512）。
> 2. §L4 写主角目标 `art/wl/player_front.png / player_avatar.png`；实际 `scripts/ui/player_art.gd` 常量是 `res://assets/art/player/...`，dev §13 也部署在 `art/final/art/player/`。本包按 `art/player/` 交付，否则游戏读不到。

---

## 2. 部署与验收（硬门，美术不直接覆盖正式目录）

```powershell
# 默认 dry-run，只打印替换计数
pwsh -File D:\GameDev\project\ashland\art\raw\candidates_v2\20261221_p0_gapfix\deploy_to_final.ps1
# host 批准 / dev 接手后：自动备份到 art\final_backup\<时间戳>_p0_gapfix\ 再覆盖
pwsh -File D:\GameDev\project\ashland\art\raw\candidates_v2\20261221_p0_gapfix\deploy_to_final.ps1 -Apply
```
部署后：`Godot --headless --path src --import` → `src/tools/run_acceptance.ps1` 全量 PASS（断言只升不删）。
建议 1280×720 实拍目检：营地/沙地/砾石/污染区/绿洲水面 AB 交替；皮肤选择页 7 张卡、HUD 左上主角圆头像、暂停菜单主角立绘、队友头顶头像。

本批只替换 PNG，不碰 collider/攻击/伤害/掉落/刷新/存档/帧格。

---

## 3. 尚未入包的 P0 项与真实阻塞（不拿概念图冒充可接资产）

### L5 新建筑 3 + 新图标 6（下一批静态件，无阻塞）
目标与尺寸已核对，均为替换策划临时纯色占位：
- `placeholder/building_purifier.png` 96×96（锚点 48,90）、`building_stone_wall.png` 64×64、`building_cheval_de_frise.png` 64×64；
- `placeholder/icon_purifier/icon_stone_wall/icon_cheval_de_frise/icon_bow/icon_arrow/icon_beast_armor_clothing.png` 48×48。
按 §L5 造型与强制色板出图、抠底、缩放、QA 后走同一候选包流程。

### L2 角色动作图集 2 件（帧格无歧义，逐帧生产为主要工作量）
- `player_sheet.png` / `companion_sheet.png` 432×440、6×5、帧 72×88、锚点 (36,84)、朝右；`player_anim.gd` 已按 `frame=row*6+col`、行帧 `[4,6,6,5,5]`、fps `[4,10,14,10,18]` 接好，**图到位即可播**。
- 形象口径需留痕：§A1 文字是 5.5–6.5 头身瘦高旅人，但 host 在 2026-12-20 明确裁决玩家/队友采用已提供的 **Q 版大头形象**（缩小后辨识度与陪伴感），且已采用桌面玩家图与七职业包。美术按 host 最新裁决：**战斗帧沿用 Q 版比例与已采用服装/配色，帧格/帧数/锚点/fps 完全不变**；Q 版头像与战斗帧同一角色。若 planner 坚持瘦高，需 host 重新裁决后再换皮（同帧格，不影响代码）。
- 30 帧/角色需逐动作行生成、切帧、脚底基线对齐与接触表 QA，按专项批次产出，避免一次性整图导致帧漂移/多肢。

### L3 五怪战斗图集（有 dev 渲染缺口 + 帧布局数据冲突，需先锁切帧口径）
- 现状代码：`scripts/monsters/monster.gd` 仍是**单张静态纹理**（`sprite.texture=load(tex_path)`，约 L126；绘制 `draw_texture` 约 L713）。`monster_anim.json` 已驱动攻击时序、判定帧事件、位移/击退/顿帧，但**没有按动画帧切换贴图（无 hframes/SpriteFrames/AtlasTexture 帧推进）**。因此即使美术按 §L3 交出 6×5 sheet，当前 dev 渲染层也不会播放，属于“拿到暂时用不了”。
- 数据冲突：§L3 规定统一 6×5（idle4/move4/attack6/hit2/death6），但 `monster_anim.json` 实际为 move=6（毒虫 4）；攻击拆段后小兽 2+1+2=5、野犬 3+1+2=6、毒虫 cast 3+1+2=6、重甲 3+2+3=8 且另有 charge、掠食者 2+1+gap+1+2（含二连第二击与 gap）。6 列网格一行放不下重甲 8 攻击帧，事件帧 `melee_hit/melee_hit_2/cast_release/charge_impact` 也需要逐帧映射。
- 美术建议的可执行口径（请 dev+planner 二选一拍一个，美术立即批量）：
  1. **按状态独立 strip**（推荐，最贴 json）：每怪输出 `monster_<id>_<state>.png`，state ∈ idle/move/attack（或 cast）/hit/death，帧数严格等于 json，单帧尺寸与锚点沿用 §C；dev 用 SpriteFrames 按 json fps/事件帧建动画。
  2. 或仍出一张总 sheet，但由 dev 给出每状态的 `(起始列,起始行,帧数)` 帧表（允许攻击跨多行），美术按帧表排布。
- 造型/双阵营/污染痕迹/可动画拓扑以已批 `monster_rework_20261220` 概念稿与掠食者四足结构参考为准；在帧表锁定前先出**掠食者 idle/move/attack 一条 strip 样板**验证切帧与基线，不批量复制到五怪，避免整批返工。

---

## 4. 给 planner 的对账回复（请同步需求文档）
1. L4 实际为 17 个文件、主角目录是 `art/player/`（代码为准），不是“9 件 / `art/wl/`”。
2. L3 请与 dev 锁定“按状态 strip 或总 sheet 帧表”，并消除 §L3 行帧数与 `monster_anim.json` 的不一致；事件帧位置以 json 为准。
3. L2 战斗角色形象按 host Q 版裁决，帧格不变；如改回瘦高需 host 明确。
4. 策划临时占位的 L5 九件美术已核对路径尺寸，无数据阻塞，随下一批替换。

## 5. 美术自检结论
- 44 个 PNG 尺寸/路径与现网文件一一对应，dry-run 替换 44/新增 0；抠图四角 alpha 与接触表已目检；地表亮度/边缘数值见上。
- 未执行 `-Apply`、未跑 Godot 导入与全量验收；正式覆盖与验收由 host 批准、dev 执行。
