# 美术重构 v2 交接（风格化半写实厚涂 + AI/程序混合管线）

> 立项：2026-12-19　状态：**已决策，M5-A 待开工**
> 关联：`handoff/art_director.md`、`handoff/00_current_state.md` §6、`contracts/art_bible.md`、`contracts/m4_2_5d_plan.md`、`contracts/m4_playable_review_r1.md`
> 本文件是交接与任务包，**不替代 `contracts/` 定稿契约**；尺寸/帧格/断言变更必须走契约增补并同步代码与测试。
> 数字口径：本文件引用的 1150/0、M3 art 47/0、M4 play 149/0、terrain 109/0、点击 40/0、exe 124,854,224 字节均来自 `README.md` 与 `logs/acceptance_20261219_153221.log`；重构改动后以新验收日志为准，本文件撰写时未复跑。

---

## 0. 制作人已拍板的决策

1. **目标**：美术视觉方向升级（不是继续给旧程序化素材打补丁），风格为**风格化半写实厚涂**。
2. **世界观浓度**：以暖黄废土生存为主体，旧黄金时代文明只做**少量半埋高科技遗迹 + 纯能异象**点缀；不做完整星际都市、飞行器、旧科技树复刻（与 `docs/requirements_v1.1.md` 第一部分口径一致）。
3. **生产方式**：**AI 高清原画/设定源 + 人工/程序精修 + 按原接口导出**；Pillow 生成器降级为占位、打包、自检工具。
4. **角色动画路线：A —— 高清帧图集**。保留 `AnimatedSprite` 与 6×5 动作状态机，AI 出关键帧 + 精修/补间；骨骼化（方案 B）仅在 A 实测不达标时另立预研。
5. **节奏**：先做 **M5-A 垂直切片**，真实相机验证后再批量替换。
6. **落盘**：本交接写入 `handoff/`；源图归档 `art/raw/concept/`。

> 当前边界：本轮**只新增了 `art/raw/concept/v2_round1/` 源图与本文件、索引指引**；未改 `src/`、未覆盖 `art/final/`、未改 `monster.json`/断言/manifest，未跑验收。

---

## 1. 为什么重构（实拍诊断）

依据 `screenshots/screenshots_m4_playable/` 实拍（06 白天林地、09 污染与五怪、10 夜晚营地）与两轮终审：

- **P0 角色可读性**：主角单帧 72×88 且为程序平涂，`camera_zoom=1.2` 下斗篷/围巾/背包/铁刀全部丢失，呈小方块人。
- **P0 植被贴纸感**：枯树为重复灰白竖条 Y 形，资源/草药变体少，Y 排序只解决遮挡不解决体积。
- **P0 群系与断崖**：污染区像大块紫灰羽化矩形；断崖残留黑色砌块砖墙感（终审 B 遗留）；地表 shader 消除方格后，低细节源图被混合成模糊大渐变。
- **P1 怪物低幼化**：五怪偏大眼圆身矢量卡通，与高难度变异废土定位不符；48–96px 源尺寸限制材质。
- **P1 光影与建筑**：夜景靠简单径向光圈与压暗，建筑立面/接地/磨损弱；空气透视与夜景细节不足（终审附记）。
- **保留**：HUD/快捷栏/昼夜表盘/羊皮纸面板/霞鹜文楷的信息架构与完成度；地形 shader、断崖三层、Y 排序层级、碰撞与玩法数值、junction、manifest 与验收框架。

结论：调裂纹/水色等参数只能解决终审遗留项，无法解决整体表现力；需要换美术生产管线并评估分辨率。

---

## 2. 保留 / 协同 / 废弃

### 2.1 保留不动（除非契约变更）

- 玩法数值：`collider_radius`、速度、攻击距离/冷却、伤害、掉落、经济、状态消耗。
- 层级：Ground(-10) < Cliff(-8) < Decal(-6) < Decor(-4) < 投影(-1) < 实体(0) < Fx(50)；Y 排序。
- M4 地形机制：`ground_2_5d.gdshader` 群系掩码/连续 UV/域扭曲/多 tap/水面 AB；`terrain_manifest.json` 一一对应。
- 断崖三层结构与碰撞边界处理。
- UI 布局（`contracts/ui_layout.md`）、字体、节点路径；`src/assets` junction → `art/final`。
- 验收脚本与日志流程；M1–M4 断言只可同步升级、不得删除或放宽。
- 废土色板内核（`contracts/art_bible.md` §2）与污染/水青/篝火的用色面积约束。

### 2.2 换源升级（文件名/路径优先保持）

地表 8 群系与水面、断崖三件、decals、植被岩石、资源点、建筑、物品与 UI 图标、五怪、主角/AI 队友图集、菜单背景、特效贴图。

### 2.3 必须组 W / 监理协同的结构项

1. 分辨率与显示缩放：`monster.json` 的 `sprite_size`；玩家图集 `432×440`、单帧 `72×88`、锚点 `(36,84)`、`hframes=6/vframes=5`；`acceptance_m3_art.gd` 中对应硬编码与像素采样。
2. 若 2x 资源：纹理导入过滤/mipmap/压缩；显示缩放与碰撞半径解耦（视觉放大不改 `collider_radius`/攻击距离）。
3. 地形若提分辨率：shader 世界 UV/采样 region/图集行、`cliff_layer.gd` 进深与错缝常量（README 记录：软投影 48、岩唇 38、wall 每排进深 80、错缝 80、步长 96，**改前以源码为准**）。
4. 动态光：篝火/污染/纯能的加法光、夜间雾与空气透视。
5. 新增旧科技遗迹：M5-A 先做**纯 decor/decal**（无碰撞、无玩法）；可采集/可探索化另立需求与断言。

### 2.4 废弃定位（不删历史）

Pillow 生成器不再作为最终画风来源，转为占位/图集打包/尺寸色板校验/平铺模拟。切换前把当前 `art/final` 快照到 `art/raw/_backup_pre_v2_<时间戳>/`；旧图已在 `art/raw/_old_m2/`。

---

## 3. 美术风格基线 v2（契约增补前的执行口径）

- 风格化半写实厚涂：弱墨线随材质与光向变化，多层明暗与可见笔触；5.5–6.5 头身瘦高幸存者（最终以 `zoom=1.2` 实拍可读为准）。
- 固定左上暖光、右下暖褐软投影，高物长影；黄昏/篝火允许暖金轮廓光与体积光；夜冷蓝紫且明显更暗。
- 沙黄/土褐/枯灰/焦黑/锈红占 85% 以上；污染绿紫、纯能冷青、绿洲水青、篝火橙为小面积强调。
- **污染 vs 纯能**：污染浑浊病态绿紫；纯能结晶更通透、偏冷青到青紫自发光（同源但更「可用」），色相差需在色板固定，避免与危险区混淆。
- 怪物延续「动物骨架 + 变异增生」，提高解剖/材质完成度，弱化大眼圆身；缩小后剪影仍可辨；风格化生存恐怖，不做血腥猎奇。
- 遗迹：半埋合金弧板、几何断梁、能量柱残段、旧管线、将熄全息/纯能微光；克制、残破、被沙掩埋。
- 所有单体按脚底锚点与占地格生产；验收以 1280×720、默认 `camera_zoom=1.2` 真实窗口为准。

---

## 4. 生产管线与目录

```text
art/raw/
├─ concept/v2_round1/      # 本轮 4 张源图（风格 + 主角 + 掠食者）
├─ source-2x/              # 后续高清精修源/分层（待建）
├─ candidates_v2/          # 待验收导出件与接触表（待建）
├─ _backup_pre_v2_<ts>/    # 覆盖 final 前快照（待建）
├─ _art_raw/  _old_m2/
└─ generators/             # 现有 7 个；新增抠图/缩放/打包脚本沿用路径常量
```

1. 设定签字 → 2. AI 源图 + prompt/模型/参考归档（AI 不可像素复现，**可追溯替代固定种子**）→ 3. 抠图/去白边/对齐锚点/缩放/图集打包（Python 或手工）→ 4. 候选目录 + 接触表 + 尺寸/色板/透明角自检 → 5. 实拍与断言通过、备份后按原文件名覆盖 `art/final` → 6. `--import`、全量验收、截图逐张 Read、导出冒烟。

---

## 5. M5-A 垂直切片任务包

> 目标：用最小集合跑通「AI 源 → 精确导出 → Godot 实拍 → 断言/回归」，验证分辨率、锚点、过滤、帧一致性与性能，不追求数量。

建议资产（可按制作人意见增减）：

1. **首个单帧接入件（建议先做）**：污染区掠食者 `monster_pollution_predator.png`（现 `sprite_size=[96,80]`、`collider_radius=26`）或枯树 `tree.png`（96×144）。单帧、无动画，最适合先验证抠图/锚点/尺寸/导入/实拍全链路。
2. **主角动作关键帧**：先 idle/walk（路线 A），朝右、脚底锚点；验证角色一致性后再补 run/gather/attack。
3. **地形一段**：沙地或污染地 3 变体 + 断崖 wall/top/shadow 各 1（文件名与 manifest 不变）。
4. **建筑/环境**：篝火（含火焰帧与光）+ 枯树。
5. **遗迹装饰**：1 件半埋纯能残柱，纯 decor/decal，新增文件不接玩法。
6. **图标**：纯能结晶或木材 1 枚（48×48 降采样可读性）。

M5-A 完成判据：

- 候选件在 1280×720、`zoom=1.2` 实拍中比旧件明显提升，脚底不滑、投影方向统一、无白边/糊边/接缝；
- 目标尺寸下剪影可辨；怪物/角色不出现明显形变或帧跳动；
- `--import` 无 ERROR；相关验收（至少 `acceptance_m3_art.gd`、`acceptance_m4_play.gd`、`_selftest_m4_terrain.gd`）通过；若改尺寸/帧格，断言与 `monster.json`/场景常量已在同一变更中同步升级；
- 窗口截图（至少复刻 06/07/09/10 机位）逐张 Read 并留档到 `screenshots/` 新目录（建议 `screenshots_m5_art/`）；
- 组 W 记录显存/FPS/包体变化（实测，不预设阈值）；
- 旧 `art/final` 已备份，可一键回滚。

---

## 6. 关键代码/断言耦合（改前必读源码复核）

- `src/tools/acceptance_m3_art.gd`：玩家图集 `432×440`、行高 88、`hframes=6/vframes=5`、`player_sheet.png` 路径；怪物贴图尺寸必须等于 `monster.json.sprite_size`；含帧像素采样。
- `src/data/monster.json`：五怪 `sprite` 与 `sprite_size`：夜行小兽 48×40、荒原野犬 64×48、毒囊虫 64×52、重甲巨兽 96×80、污染掠食者 96×80；`collider_radius` 14/17/18/26/26 不变。
- 玩家/队友场景与动画脚本、朝向翻转、攻击特效挂点、`shadow_blob`。
- `src/scripts/world/ground_2_5d.gdshader`、`cliff_layer.gd`、`art/final/art/m4/terrain_manifest.json`。
- 导入过滤/mipmap：按目录调整 `art/final/**/*.import`（由 Godot `--import` 生成，不手改缓存）。
- 命令以 `handoff/00_current_state.md` §4 与 `AGENTS.md` §4 为准（`--path` 指向 `src/`）。

---

## 7. 分工

- **美术（本角色）**：设定/源图/精修/候选导出/接触表/截图美术自审；维护本文件与后续 `art_bible_v2` 增补草案。
- **组 W（代码）**：导入设置、2x 显示与碰撞解耦、json/shader/cliff/动画常量、动态光与遗迹 decor 接入、截图脚本机位。
- **监理**：契约增补评审、备份与切换、全量 `run_acceptance.ps1`、窗口点击验证、导出冒烟与日志归档。
- **制作人（白云轩）**：形象与风格签字、分辨率/帧规格授权、遗迹玩法深度、每批返工指令。

## 8. 待决项

1. 首个接入件选「掠食者」还是「枯树」（本文件建议掠食者）。
2. 是否授权 2x 源与显示缩放方案（需组 W 评估并同步断言）；若暂不授权，首版按原尺寸导出，细节上限受限。
3. 遗迹是否仅做装饰；可采集/探索化另立玩法。
4. 主角头身比、服饰与掠食者晶簇浓度/配色的最终确认（见本轮源图，可直接提修改指令）。

## 9. 本轮源图（已归档）

| 文件 | 内容 |
|---|---|
| `../art/raw/concept/v2_round1/style_camp_dusk.png` | 营地黄昏氛围探索（非实机机位） |
| `../art/raw/concept/v2_round1/style_pollution_ruins.png` | 污染 + 旧科技遗迹 + 纯能光氛围探索 |
| `../art/raw/concept/v2_round1/player_wanderer_concept.png` | 主角废土旅人设定（行走姿势） |
| `../art/raw/concept/v2_round1/monster_predator_concept.png` | 污染区掠食者设定 |

> 注意：设定图为平视/低角度电影机位，用于锁定造型、材质与光影；转成游戏资产时必须重绘为 45° 斜俯、朝右、统一光源与脚底锚点，不能直接裁切进游戏。

---

## 10. 与程序（dev）对齐的交付契约（2026-12-19 圆桌会议）

> 来源：本地分工会议 dev 发言。验收总步数/断言数以 `logs/` 最新日志为准（dev 会中称为 12 步、1383 断言；美术侧不把未复跑数字当作自己的验收结论）。

### 10.1 程序接收规则（dev 明确）

- 运行时只收 `art/final/`（经 `src/assets` junction 映射为 `res://assets/...`）；文件名/尺寸/manifest 一一对应，`_ART_READY` 在位。
- 新美术先放 `art/raw/candidates_v2/<批次>/`，过美术终审 + 备份后再覆盖 `art/final`；不直接在 junction 内改图。
- 任何规格变化必须随附**规格变更单**，由 dev 同步 `monster.json.sprite_size`、玩家图集常量、shader/cliff 常量与测试断言；断言只升级、不删除、不放宽。
- 视觉放大不得改变 `collider_radius`（五怪 14/17/18/26/26）与速度/攻击距离等数值。
- 图标最小 48×48；数据/素材进仓库后以 `run_acceptance.ps1` 与窗口实拍为准。

### 10.2 美术每批交付包结构（给 dev / 监理）

```text
art/raw/candidates_v2/<yyyyMMdd>_<batch_id>/
├─ final/                    # 按 art/final 相对路径摆放的待覆盖 PNG（路径即目标路径）
│  └─ art/...、art/m4/...、art/wl/...
├─ contact_sheet.png         # 本批接触表（含目标尺寸缩览，不只给大图）
├─ art_change_order.json     # 规格变更单（无尺寸变化也要显式写 unchanged）
├─ sources/                  # AI 原图/精修源或其说明（大源可只放路径与 prompt 记录）
└─ README.md                # 批次说明：id 清单、风格版本、prompt/模型、已知问题、建议截图机位
```

- `final/` 内文件相对路径必须与 `art/final/` 目标路径一致，dev 可直接比对/覆盖。
- 涉及 `terrain_manifest.json` 的批次，同时给出**新增/修改后的 manifest 片段**；不得制造悬空或未引用条目。
- 覆盖前由美术/监理把当前 `art/final` 备份到 `art/raw/_backup_pre_v2_<时间戳>/`。

### 10.3 `art_change_order.json` 模板

```json
{
  "schema_version": 1,
  "batch_id": "20261219_m5a_predator",
  "style_version": "art_bible_v2_draft",
  "changes": [
    {
      "asset_id": "pollution_predator",
      "target_path": "art/final/art/monster_pollution_predator.png",
      "change_type": "replace_same_spec | resize | new_asset | manifest_only",
      "old_size": [96, 80],
      "new_size": [96, 80],
      "frames": { "hframes": 1, "vframes": 1, "frame_w": 96, "frame_h": 80 },
      "anchor": [48, 74],
      "anchor_kind": "bottom_center_inset6",
      "facing_default": "right",
      "sprite_size_json": [96, 80],
      "collider_radius": 26,
      "collider_unchanged": true,
      "manifest_keys_added": [],
      "manifest_keys_removed": [],
      "import_hint": { "filter": "linear", "mipmap": true },
      "backup_path": "art/raw/_backup_pre_v2_<ts>/art/monster_pollution_predator.png",
      "source_refs": ["art/raw/concept/v2_round1/monster_predator_concept.png"],
      "acceptance": ["acceptance_m3_art", "acceptance_m4_play"],
      "screenshot_cases": ["09_pollution_mutants"]
    }
  ],
  "notes": "首件按原 96×80 单帧替换，不改 sprite_size/帧格/碰撞，验证抠图-锚点-导入-实拍链路；2x 与角色帧格升级另开变更单。"
}
```

> 锚点口径已经 dev 按源码校正（2026-12-19 会议）：怪物为居中贴图、`offset=(0,-h/2+6)`，脚底接触点 = 帧坐标 `(w/2, h-6)`；96×80 掠食者为 `[48,74]`，`anchor_kind=bottom_center_inset6`；玩家/队友 `(36,84)` 是脚底在帧底边上方 4px（`bottom_center`，`sprite.offset=-36,-84`）。资源点（枯树/裸岩/草药等）**不填锚点**，`resource_node.gd` 按贴图 alpha bbox 底边中点自动对齐原点；导出要求内容底边中点即脚底、四周不留大片透明底或白边，否则 bbox 失真会歪。

### 10.4 M5-A 首件策略（不阻塞、低风险）

- 首选**污染区掠食者单帧**：保持 `96×80`、`sprite_size` 与 `collider_radius=26` 不变，仅升级画风与导出质量；不触发尺寸/帧格断言修改。
- 同批可带枯树 `tree.png`（96×144）作为植被立面件，同样同规格替换。
- 2x 高清化、玩家 `432×440/72×88/(36,84)` 帧格调整、地形 128→更高分辨率，均属 `resize` 变更单，需 dev 先给显示缩放/shader/断言改动评估，不与首件混批。

### 10.5 仍待策划（planner）确认

- `art_brief` 设定卡字段与落表位置（美术建议 `src/data/art_brief.json` 或策划表导出；最终以 dev 的 Config 校验口径为准）。
- `energy_cyan`（纯能可利用能源）与污染紫绿的色相差/使用边界；旧科技遗迹是否仅为装饰。
- 在策划字段落地前，掠食者可先依据 `monster.json`（污染区/夜间/流血/掉落 `pure_crystal`）与 `art_bible.md` 既有设定生产，不等待新增表。

### 10.6 dev 第二轮确认的实现口径（会议原话提炼，施工以源码为准）

- **两步走换规格**：① 掠食者先按原 `96×80` 单帧替换，验证抠图→锚点→导入→实拍，零代码/零断言改动；② 同一造型再出 2x 版做一次 resize 变更单演练（dev 同步 `monster.json.sprite_size` 与断言）。首接件一致选定污染掠食者。
- **玩家动画（方案 A）**：`player_anim.gd` 常量 `SHEET_PATH`、`ANCHOR(-36,-84)`、`hframes=6`、`vframes=5`；行帧 idle 4 / walk 6 / run 6 / gather 5 / attack 5；帧速 4/10/14/10/18 fps；默认朝右，朝左用 `scale.x` 翻转。2x 等比：单帧 `144×176`、锚点 `(72,168)`、整图 `864×880`，行列帧数与帧速不变。
- **帧内容要求**：脚底贴齐帧底边中点；朝右时武器/手位于帧右侧；挥砍动作前探约 `0.5–0.9` 格（约 `32–58px`，按 64px/格）。**帧内不要画死地面阴影**：代码 `shadow_blob`（scale 0.55×0.5，z=-1）统一生成；最多保留极淡接触影。攻击判定走逻辑碰撞体，不依赖贴图；刀光/扬尘/碎屑由 Fx 层（z=50）在玩家位置生成。
- **地形/manifest**：M5-A 保持 tile `128×128` 与现有键结构（`version/tile_size/lighting.shadow_color=rgba(30,20,14,0.32)`、8 群系×3 变体、`oasis_water.frames{a:[3],b:[3]}`、`cliff{top,wall,shadow 各3}`、`shadows[4]`、`decals[8]`）；新增只加键不删旧键。升 256 需改 `tile_size` 并牵动 shader 世界 UV、`cliff_layer.gd` 进深/错缝/步长与 terrain 自测（dev 称 109 断言），属独立 resize 变更单。
- **导入设置**：现 m4 为 lossless（compress/mode=0）且 mipmaps 关；2x 素材由 dev 在切换包统一改 `.import`（建议开 mipmaps limit=0）后跑 `--import`，美术在变更单 `import_hint` 标明批次。
- **水面**：保持 `oasis_water_a_v1..3` / `_b_v1..3` 两族各 3 变体，shader 周期交替。
- **旧科技遗迹（M5-A 纯 decor）**：贴地贴花用 `decal_ruin_<name>_v<n>.png`（z=-6，进 manifest `decals` 或新键）；立体残骸用 `decor_ruin_<name>_v<n>.png`（按脚底锚点 Y-sort，z=-4 起步）；新增 `art/final/art/m4/decor_manifest.json` 或在 `terrain_manifest.json` 增加 `decor` 数组，dev 补一一对应断言。可采集/可交互化另立玩法契约。
- **验收第六条（dev 硬门）**：素材进 `art/final` 后必须由 dev 跑 `--import` 与 `run_acceptance.ps1` 全量 PASS（dev 会中称当前 12 步、1383 断言基线，**只升不降；美术引用前以最新 `logs/` 为准**），失败按日志失败行原文退回。接触表输出到 `screenshots/_art_previews/`。
- **art_brief**：认可落 `src/data/art_brief.json`；非运行时数据、不强制走 Config 校验，由美术与策划双签，id 与 `data/*.json` 对齐。

### 10.7 纯能色 `energy_cyan` 美术提案（待策划确认语义 / dev 加色板断言）

| token | HEX | 用途 |
|---|---|---|
| `energy_cyan` | `#56D9E8` | 可用纯能主色：结晶受光面、能量装置微光、净化相关光效 |
| `energy_cyan_hi` | `#D6FBFF` | 高光/芯部亮边 |
| `energy_teal_deep` | `#1E6E7A` | 结晶暗面、旧能源金属反光 |
| `energy_violet_inner` | `#9A86FF` | 仅结晶内部小面积过渡，不与污染紫同面积使用 |

区分口径：绿洲水青 `#6FB8A8/#A8D8CC` 偏绿、灰、低饱和且只用于水面；污染 `#7A5C9E/#6E9A52` 浑浊低亮、用于危险区与变异体；纯能冷青偏蓝、高明度且自发光，只用于可利用能源/净化/旧科技供能部位。策划确认「冷青=可利用纯能、绿紫=污染」后，由美术写入 `contracts/art_bible_v2_addendum.md`，dev 再补色板约束断言。

### 10.8 会议闭合状态（art 侧，2026-12-19）

- **首件批次（dev 已同意零代码接入）**：污染掠食者 `monster_pollution_predator.png` 96×80（anchor `[48,74]` / `bottom_center_inset6`，`collider_radius=26` 不变）+ 枯树 `tree.png` 96×144（资源点走 alpha bbox，不留大白边）。同规格替换，不触发尺寸/帧格断言修改。
- **dev 固定收包流程**：读 `art_change_order.json` → 校验 target 路径与包内 `final/` 一致、PNG 宽高等于 frames 计算值、`collider_unchanged=true`、manifest diff 无悬空 → 备份 `art/final` 到 `art/raw/_backup_pre_v2_<ts>/` → 覆盖 → `--import` → `run_acceptance.ps1` 12 步 PASS → 涉窗批次重拍截图 → 归档；失败按 `logs/` 失败行原文退回。dev 会中给出的最新基线：`logs/acceptance_20261219_175241.log` 为 12 步 1383 断言 / 0 失败，`build/ashland.exe` 124,917,832 B（美术侧未亲自复跑，引用以该日志为准）。
- **art_brief 分工**：planner 落 `src/data/art_brief.json` 玩法字段（id/中文名/类别/行为关键词/污染或纯能属性/群系昼夜/数值关联）；art 回填视觉列（主色/剪影/关键标志物/资源路径/导出尺寸/锚点类型）并双签；id 与 `monster.json`/`item.json`/`world.json` 对齐；该文件非 Config 运行时校验项。
- **美术下一步**：在 `art/raw/candidates_v2/20261219_m5a_predator_tree/` 产出掠食者 + 枯树交付包（按 `art/final` 相对路径摆放的 `final/`、`contact_sheet.png`、`art_change_order.json`、`sources/`、`README.md`），完成后交 dev 按上述流程接入并实拍 `09_pollution_mutants` 等机位。
- **未闭合**：策划对 `energy_cyan` 语义与 HEX 的确认；2x/玩家帧格/地形 256 的 resize 变更单（dev 先出影响评估，不在首件混批）；旧科技遗迹可采集化另立玩法契约。
