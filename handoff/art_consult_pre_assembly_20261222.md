# 开工前会诊 · 美术位意见（初版组装路线）

日期：2026-12-22　美术：豆包/art　对应：`档案室/04_审计/41_开工前会诊_制作路线摘要与提问_20261222.md`
性质：会诊建议，不是新施工单；WP8/WP9 正在跑的活不受影响。玩法砍留给 GLM/host 拍，本文只给美术侧事实、顺序与风险。

## 一句话结论

美术当前瓶颈**不是产量，是“最后一公里进引擎”**：`art/raw/candidates_v2/` 13 个包、`art/final/` 220 张 PNG，但 `project/godot/assets/` 只有字体，全工程 `.gd` 没有任何贴图加载（无 `load(png)`/`Sprite2D`/`AnimatedSprite`），WP0–WP8 实机画面均为代码 `_draw` 色块。按现路线到 WP10 打包前才一次性接图，锚点/帧格/缩放/地表混合/接地/动态光/Y-sort 会集中爆雷，host 从实机验收时大概率仍是“画面没变”。建议在 WP9 玩法收口同期或之前，插一个**最小美术垂直切片（渲染接入 spike）**，管线在一屏内跑通后再批量灌。

## 1. 最优顺序：先接通“一屏首夜”，再批量

不要先全量翻新 30 个旧图标或补满 48 件地表。先用首夜闭环最小集合在 Godot 里真跑起来，把已定口径（1m=32px、zoom1.2、F1=512、统一锚点/地面线、独立 AO、密度分区、雾+暖光后处理）在引擎内定死：

- 地表：`20261222_s1_terrain_depth_pack/.../terrain/ground_{mycelium,crust,camp_trampled,shallow_water}_512.png` + `20261222_s1_final_scene_pack/.../terrain/biome_weight_*_64x48.png` 遮罩；崖壁用 `terrain_depth_pack/cliffs/`。
- 接地/接触阴影/地表贴花：`20261222_s1_grounding_pack/final/art/m4/`（`shadow_soft/tree/building/rock`、`decal_*`）。
- 巨伞孢塔（内部 id `tree`）：`20261222_s1_tower_terrain_pack/.../props/tree_{a_tall,b_wide,c_cluster}_96x144.png`。
- 采集点（id 不变，显示名按 GLM 名词表）：焦壳岩 `rock`、焦壳 `stone`、荧石 `flint`、孢果 `berry`、钙化枯菌/菌丝 `grass`、营火 `campfire` 底座——见 `20261222_s1_final_scene_pack/final/art/jintu/props/` 与 `20261222_s1_jintu_pack/.../props/grass.png`。
- 角色与腐犬：`20261222_s1_character_pack/final/art/wl/` 的 `player_sheet.png`、`companion_sheet.png`、`monster_wasteland_dog_sheet.png`。
- 营火火焰：`20261222_s1_content_push_pack/final/art/wl/flame_0..3.png`。
- 首夜材料图标：`20261222_s1_jintu_pack/final/art/jintu/icons/` 的 `wood/grass/berry/stone/flint`（v2）。

管线验证通过后，建筑、其余怪物、mood、皮肤、剩余图标按同一“id→文件→帧格/锚点/事件帧”映射批量接入，边际成本低。

## 2. 首版缺什么、什么能占位（是否需要以 GLM WP9 范围为准）

- 若 WP9 的 S0 建造按名词表 §2 只有**火把 + 营火**：核心 v2 图基本够。缺的是**状态/表现帧**而非独立大图：采集前后（孢塔被采、枯菌采光、孢果丛空）、火把手持/掉落、材料掉落堆。这些首版可用同一静帧 + 缩放/变色/进度条/简单粒子占位，不阻塞组装。
- 若 WP9 还含**工作台/床/储物箱/门/木墙等建造链**：这些世界物件目前只有 `20261220_de_environment` 的旧方向图（暖黄旧造型），**不能当 v2 成品接**；美术需按灰紫菌海方向补，或在首版用明确统一的临时木构色块占位并在映射表标 `placeholder_temp`，不要把旧图精修后冒充新方向。本批已补的净化塔/石墙/拒马/弓箭/兽甲、其余 4 怪 sheet、搭子 mood 5 张、7 皮肤均为**已交候选但不阻塞首夜**：WP9/WP8 用到哪个系统就接哪个，没进首版就先不接。
- `art/final/`（art 179 + placeholder 41）与 12-19～12-21 候选混有大量**旧暖黄/瘦高方向资产**，且当前代码并未引用。建议接入只走 12-22 的 v2 包白名单，旧目录由工程/美术标记弃用或移出扫描路径，避免按文件名（`tree.png`/`campfire.png` 等）误接造成风格回潮。
- 图标：首夜 5 个材料已有 v2；`torch/campfire` 等图标仅旧包有，可快速翻新或临时用代码图标；G 组约 30 个旧图标全量翻新不卡首夜。
- mood 枚举：美术交付 `neutral/happy/scared/angry/sleepy` 5 个；工程 schema 另出现 `calm`，未新增前可用 `neutral` 映射，需 GLM/DeepSeek 在 WP8 口径里定唯一枚举。

## 3. 风险与卡点（建议在组装单里显式认领）

1. **“美术接入”在 WP8→WP9→WP10 序列里没有 owner/工作包。** 拷图不等于接入：需要 `res://assets` 导入、SpriteFrames/Atlas、地表权重混合材质、Light2D 火光、Y-sort、碰撞半径与脚底锚点、事件帧对位。现有实体是 `_draw` 实现，WP0–WP7 测试可能绑定其几何/绘制；改成节点/贴图后必须回归 wp0–wp8。建议把“首屏 v2 垂直切片 + 回归”作为 WP9 前或 WP9 内的显式里程碑并留预算，而不是并入 WP10 打包。
2. **帧/锚点/事件需引擎实测微调**：C3 喷毒 release、C4 砸/冲、C5 二连命中帧以 `monster_anim.json` 与实机为准；石墙当前是透视整段而非无缝 tile，连续墙需模块组合；净化塔幽紫芯与旧冷青光晕 `glow_energy.png` 不同色，需 modulate 或另出辉光；C1/C5 极小分离像素、C4 行间甲色微漂为已知项。建议接入时按实机截图定点修，不提前盲修。
3. **验收口径**：候选 `manifest PASS` 只证明尺寸/alpha，不证明接地、尺度、光照与可读性。建议初版组装门禁直接加“v2 首屏实机截图 + 15 分钟首夜录屏”，对照已定稿的地形深度/接地/定稿场景三张样图；host 从进入游戏验收。
4. **协作边界**：美术不直接写 `project/godot`、不改 `.gd/config`；可负责切图、部署目录建议、`id→文件/帧格/锚点` 映射表与接入 QA 对照图。资源拷贝、`.import`、场景节点、碰撞/光照与测试回归归 DeepSeek；玩法/配方/首夜范围归 GLM/host。

## 美术待命的下一步（等组装顺序拍板，不自行开工）

- 出“首夜最小接入映射表”（内部 id ↔ v2 文件 ↔ 尺寸/锚点/帧格 ↔ 占位标记），供 DeepSeek 直接接。
- 若 WP9 确有建造链：补工作台/床/箱/门/墙的 v2 世界图，或先交付一套统一临时占位规范。
- 按接入实测反馈定点修帧/锚点/辉光与采集状态表现。
