# 美术交付 · 20261222 · S1 灰紫菌海候选包第一批（不进 S0 工程）

> 发：art（豆包）→ host / DeepSeek（程序）/ GLM（策划）/ 大肥鱼（复核）
> 依据：`档案室\01_定稿规则\烬土（Jintu）官方美术设计规范.md`、`04_审计\08_裁定_美术方向_v2.md`、`04_审计\10_复核单_WP3-WP4_美术概念图_20261222.md`、GLM《烬土_S0资源名词表_v1》
> 候选根目录：`art\raw\candidates_v2\20261222_s1_jintu_pack\`
> **状态：候选样件，待 host 看尺度/方向；未写 `project/godot`、未覆盖 `art/final`、未跑部署。**
>
> ⚠️ **2026-12-22 场景做法更新（Gemini 12 号复核单）**：本批 `qa/mockup_s0_layout_1280x720.png` 的“平铺地表 + 独立 PNG 硬盖”做法已被判定不通过，**不再作为 S1 画面验收标准**；id/显示名/尺寸锚点/抠底归一化/manifest/HUD 图标仍有效。S1 场景视觉以 `../20261222_s1_scene_rework/` 两张靶图与 `handoff/art_delivery_20261222_s1_scene_rework.md` 为准。

---

## 1. 本批交付（5 精灵 + 地表 tile + QA）

| 内部 id（不改） | GLM 显示名 | 文件（相对候选根） | @2x 画布 | 建议 @1x 显示 | 锚点 |
| --- | --- | --- | --- | --- | --- |
| `tree` | 巨伞孢塔 | `final/art/jintu/props/tree.png` | 192×240 | 96×120 | bottom-center |
| `grass`（节点） | 钙化枯菌 | `final/art/jintu/props/grass.png` | 80×68 | 40×34 | bottom-center |
| `rock` | 焦壳岩 | `final/art/jintu/props/rock.png` | 112×84 | 56×42 | bottom-center |
| `campfire` | 营火 | `final/art/jintu/props/campfire.png` | 104×88 | 52×44 | bottom-center |
| `threat` | 腐犬 | `final/art/jintu/actors/threat.png` | 128×96 | 64×48 | bottom-center |
| 地表 | 灰紫菌丝地毯 | `final/art/jintu/tiles/jintu_ground_v{1,2,3}_{128,64}.png` | 128/64 | 平铺 | wrap |

- 机器清单：`final/art/jintu/manifest.json`（含 anchor、display、来源）。
- QA：
  - `qa/mockup_s0_layout_1280x720.png`：**按 `project/godot/systems/world.gd` 真实 LAYOUT 坐标**拼的 1280×720 模拟实机（含营火暖光、角色脚底柔影）。
  - `qa/contact_actors.png`：单体与显示尺寸接触表。
  - `qa/terrain_contact.png` / `qa/terrain_wrap.png`：地表变体与 2×2/3×3 无缝检查。
- 地表自测（实跑 `gen_terrain_jintu.py`）：三变体均值 ≈(56.5,49.6,64.5)、互差 <1；p95−p5≈13（低对比）；边缘跳变 0.72–1.24，不高于内部相邻差 0.98–1.17，周期整数波矢天然 wrap。

### 1.1 HUD/背包材料图标（2026-12-22 追加）

| id | 显示名 | 文件 | 纹理/建议显示 |
| --- | --- | --- | --- |
| `wood` | 菌材 | `final/art/jintu/icons/wood.png` | 256² / 44² |
| `grass` | 菌丝 | `final/art/jintu/icons/grass.png` | 256² / 44² |
| `berry` | 孢果 | `final/art/jintu/icons/berry.png` | 256² / 44² |
| `stone` | 焦壳 | `final/art/jintu/icons/stone.png` | 256² / 44² |
| `flint` | 荧石 | `final/art/jintu/icons/flint.png` | 256² / 44² |

- 透明底单体，**不含格子底板/数量/文字**（底板由 S1 HUD 控件统一出）；清单同步进 `manifest.json` 的 `icons` 段。
- QA：`qa/contact_icons.png`（140 展示 + 48/32 小尺寸校验）。
- 返工留档：`wood_v1` 是带年轮树皮的普通木桩，违背“菌材=巨伞孢塔纤维茎干”，以 `wood_v2`（放射状菌肉纤维截面）替换；`grass_v1` 紫色部分为光滑粗管（像线缆），以 `grass_v2`（细密绒毛菌丝）替换。未采用的 v1 源图保留在 `sources/icons/`。
- 已知小风险：菌丝纤维过密，32px 以下偏糊；若 S1 图标位小于 40px，再出简化轮廓版。

## 2. 口径与边界

- **命名**：只使用 GLM 名词表已定名；`tree/grass/rock/threat/campfire` 等内部 id、bag 键、实体 id 一律未改。`grass` 精灵对应“钙化枯菌”**节点**，材料“菌丝”对应 HUD 图标 `icons/grass.png`（见 §1.1），二者是节点与产出物的区别。
- **火系不菌化**：营火保持正常篝火与余烬橙，承担冷紫环境的暖光焦点。
- **腐犬不 Q 版**：四足、无多余肢体、收敛狰狞，紫色污染脉络 + 克制青蓝变异光；是静态样件，不是动作图集。
- **角色为占位**：mockup 中玩家/搭子取自 `20261221_p0_gapfix` 既有透明资产（`player_front.png`、`skins/scout_front.png`），仅验证尺度与接地，**非本批新图**；服装/材质 S1 再按陶钢工装规范校准。默认搭子形象 art 建议先用 `scout`（银白发，与玩家棕发区分），host 未另指定即按此推进。
- **接地**：五件 AI 原图基部的土盘/烤地/阴影经抠底保留；Q 版角色在拼版中补了对应 S0 `_draw()` 的脚底椭圆柔影。接入时不要再叠一层完全相同的硬阴影。

## 3. 给 DeepSeek（程序）的接入事实（不是要求现在改 S0）

- S0 当前 `world_object.gd` / `player.gd` / `partner.gd` 为纯 `_draw()` 色块：`PX_PER_M=32`，玩家 r16、搭子 r14，`hit_radius` tree26/rock24/grass18/threat20，脚底阴影约在实体原点 `y+12`。
- 若 S1 引入图片：建议 `Sprite2D` 以**底边中心**对齐 `pos + (0,12)`；上表 display 为美术建议初值，**不是断言**，碰撞半径、遮挡四类、相机 zoom 由你按 S1 施工单定，美术可按最终常量回切尺寸。
- 本批**没有** `art_change_order.json` / 部署脚本：S1 资源加载目录（是否仍 `res://assets/art/jintu/`）、tile 网格是否 64、是否需要 @1x 切图与帧表未定，定了美术再补变更单与备份部署，不直接写 `project/godot`。

## 4. 待办与依赖（后续批次）

1. ~~HUD/背包五材料图标~~ **已完成**（见 §1.1）。后续可补 `torch` 火把 / `campfire` 营火 / 掉落包裹 `loot_drop` 图标（火系不菌化），等 host 或 DeepSeek 确认 S1 快捷栏实际图标位尺寸。
2. **S1 建家建筑**：储物箱/栅栏/工作台/火种/净水器等——**等 GLM 出 S1 物件显示名**（内部 id 沿用 dev 数据键），并等 DeepSeek 的放置网格/占地/遮挡锚点口径。
3. **mood 立绘**：`action_schema.json` 现落 `calm/alert/happy/sad/tired/hurt` 六枚举（表内自注“待策划复核”）；**以 GLM 复核版为准**后再出搭子六表情。
4. **动作/战斗图集**：旧 L2 角色 6×5（432×440、帧 72×88、锚 36,84、行 4-6-6-5-5）与旧怪物帧规格属保留技术层，但新工程渲染/帧状态尚未接，且怪物状态时序与旧 `monster_anim.json` 帧数有冲突；先交静态精灵（腐犬为首个尺度样板），**帧表/状态行由 DeepSeek 在 S1 渲染方案中定后美术再出图集**，避免再次批量返工。
5. 旧暖黄 L1 地表 27 张按 `08` 裁定不部署；本批 `gen_terrain_jintu.py` 复用了无缝噪声/wrap 技术框架并换灰紫色板。

## 5. 复跑

```powershell
python art\raw\candidates_v2\20261222_s1_jintu_pack\gen_terrain_jintu.py
python art\raw\candidates_v2\20261222_s1_jintu_pack\run_cutout.py
python art\raw\candidates_v2\20261222_s1_jintu_pack\build_exports.py
```

源图在 `sources/`（1536²），抠底在 `cutouts/`，可追溯 CLI 原始返回 `cutouts/*_cli.txt`。
