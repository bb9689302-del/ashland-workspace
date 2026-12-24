# 美术交付 · S1-A1 四向序列（player 移动批）+ HUD 三层视觉稿

- 日期：2026-12-23　席位：豆包/art
- 依据：LAW-1502《阶段施工单_S1》S1-A 第 1/2/8 条、A-069-GLM §9/§11、R-070、A-070-ART
- 状态：**候选包，未拷 `project/godot`、未改 config、未跑 Godot 导入**；接入/帧表/朝向选择由 DeepSeek 执行，运行时坐标与配置以 DS 迁入值为准。
- 包根：
  - 方向 `art/raw/candidates_v2/20261223_s1_directional_pack/`
  - HUD `art/raw/candidates_v2/20261223_s1_hud_pack/`

> **更新 v1.2（2026-12-23 晚，A-073-ART）**
> 1. **搭子眼部返工 v2 已替换 final**：按 A-070-GLM §2 去掉圆框眼镜、回到无框紫色发光眼；接入文件名/帧格/锚点不变。新 sha16：`companion_sheet_down.png=7e2dd3700543d996`、`companion_sheet_up.png=49a4abf170804dd6`；预览 `qa/companion_directions_preview_v2.png=534294e345b7d0e0`。v1 戴眼镜版源条/jobs/QA 留档（`*_v1_glasses.png`、原 `companion_*.png` 条与 `jobs/companion_{down,up}.json`），**DS 接入请取当前 final（v2）**。
> 2. **可读性 v1.0 已对表**：`handoff/art_s1_readability_params_v1_20261223.md` 与 DS `project/config/s1_visual.json::outline/ao` 一致（亮五色 + `#FFF3D8`、base/hover 1/2px、AO shadow 参数）；LAW-1301 已升 v2.1 增「第八章 表现层可读性」。实机 before/after 美术 QA 仍待补，色宽微调只改 config。
> 3. **朝向文件封装待 DS B 选定**：DS `jintu_actor_sprite.gd` 当前为「单纹理 `tex` + `rows_by_facing` 行号」，而本包按「每方向独立文件」交付。推荐 B1 移动批按 facing 选纹理、方向×动作缺帧回退 side 纹理；若 DS 倾向单纹理行块表，美术可用现有 cutouts 立即拼三方向行块合并表并给行号映射。最终以 DS 实现与 config 为准，美术不拷工程、不改 `s1_visual.json`。

---

## 1. 四向角色：本批范围与文件

host/GLM 口径：**下 / 上 / 侧 + 左右翻转；6×5 动作轴不变，在动作之外加“方向轴”**。

实测现有三张 sheet 全部是**朝右的侧视（带轻微 3/4 斜俯）**，因此“侧”轴直接复用旧文件，本批只新增“下（面向镜头）”“上（背面）”。

### 1.1 新增/复用文件（player 先行）

| 方向键 | 含义 | 文件 | 状态 |
|---|---|---|---|
| `side`（右） | 朝右侧视 | `assets/jintu/sheets/player_sheet.png`（432×440，**不动**） | 复用，含 idle/walk/run/gather/attack 全行 |
| `down` | 面向镜头（Godot 屏幕 y+） | 本包 `final/art/jintu/sheets/player_sheet_down.png`（432×440） | **仅 row0 idle×4、row1 walk×6**，其余行透明 |
| `up` | 背面（屏幕 y−） | 本包 `final/art/jintu/sheets/player_sheet_up.png`（432×440） | **仅 row0 idle×4、row1 walk×6**，其余行透明 |
| `left` | 左侧 | 不单独出图 | 运行时对 `side`（及后续 down/up 一般无需翻转）按 `flip_h` 镜像 |

- 帧格/锚点/缩放与旧表完全一致：cell `72×88`、anchor `(36,84)`、sheet `432×440`、构建缩放 `0.088`；行号 `0 idle / 1 walk / 2 run / 3 gather / 4 attack`。
- 逐帧：`cutouts/player_down/{idle,walk}/f*.png`、`cutouts/player_up/...`；锚点 QA：`qa/player_down_sheet_x3.png`、`qa/player_up_sheet_x3.png`；三向对照：`qa/player_directions_preview.png`（灰紫底+AO 示意）。
- 源条带与可复跑脚本：`strips/*_strip.png`、`jobs/player_{down,up}.json`、`scripts/build_direction_sheet.py`（复用 `20261222_s1_character_pack/strip_pipeline.py` 的分帧/地面线对齐，绿幕色键，不依赖外部抠图 CLI）。
- `direction_manifest.json` 带尺寸/sha256。

> companion、腐犬的 `down/up` 与 player 的 `run/gather/attack` **不在本批**，见 §5 后续批次。命名预留：
> `companion_sheet_{down,up}.png`（同 432×440/72×88/(36,84)）；
> `monster_wasteland_dog_sheet_{down,up}.png`（384×240/64×48/(32,42)，行 `0 idle/1 move/2 attack/3 hit/4 death`）。

### 1.2 给 DeepSeek 的朝向接入建议（最终以 DS 配置/代码为准）

1. 方向选择（Godot 2D，**y 向下**）：
   - `|v.x| >= |v.y|` → `side`，`flip_h = v.x < 0`（素材默认朝右）；
   - 否则 `v.y > 0` → `down`；`v.y < 0` → `up`。
   - 八向输入归并到三视角；静止（零向量）保持最后方向，不回跳。
2. **缺帧回退必须做**：`down/up` 新表当前只有 idle/walk 两行，且后续逐动作补齐。方向×动作无可用帧时：
   - 移动类（idle/walk/run）缺方向 → 回退 `side` 对应动作行；
   - 单次动作（gather/attack/hit/death）在方向帧补齐前 → 一律回退旧 `player_sheet.png` 对应行；
   - **不要按空行/透明单元格播放**（新表 row2–4 为空，直接按 attack 取行会取到空帧）。建议帧表按 `directions -> actions -> {tex,row,n}` 声明，查询失败回退基础表。
3. `flip_h` 以脚底中心轴镜像；`jintu_actor_sprite` 现有 `centered=false` + 负锚点偏移需与镜像兼容，锚点 `(36,84)` 不变。
4. 逻辑位置、碰撞、命中半径、`FEET_OFF`、Y-sort 一律不动；朝向是纯表现层。
5. 旧 `fixture_wp9`/`map_v1` 回归与尺寸断言：原 `player_sheet.png` 尺寸未变；新增文件由 DS 加导入与断言，建议保留旧 profile 可跑。

### 1.3 已知质量项（AI 序列，非手绘逐帧，沿用角色包诚实边界）

- `up/walk` 个别抬脚帧鞋底有 AI 自带的浅色亮边（非绿幕残留，是生成的贴地高光）；缩到游戏尺寸并由脚底 AO/描边压住后弱化，若 DS 实机仍明显，美术在 A2 批做边缘净化或单帧返工。
- `down/walk` 步态偏保守、摆腿幅度小于 side，进引擎按 `SPEED=220` 看是否滑步，必要时单独重生成 walk。
- `down/up` 为正视/背视透视，与旧 `side` 的轻微 3/4 角度存在透视差；host/GLM 若要求统一斜俯角度，A2 批按同一镜头倾角重出。
- 帧间仍有轻微装备漂移（同旧角色包），以 1280×720/zoom1.2 实机循环为准。

### 1.4 S1-A2a 追加：companion（搭子）down/up 移动批（2026-12-23 晚）

命名/格制/锚点/缩放与 player 完全同构，左向仍由 side `flip_h`：

| 方向 | 文件（候选包 `final/art/jintu/sheets/`） | sha256 前16 | 内容 |
|---|---|---|---|
| down | `companion_sheet_down.png`（432×440） | `6a3bf8fc7adfea71` | row0 idle×4、row1 walk×6 |
| up | `companion_sheet_up.png`（432×440） | `fb0a9e45ebea1131` | row0 idle×4、row1 walk×6 |

- QA/预览：`qa/companion_down_sheet_x3.png`（`3b8bd31899873946`）、`qa/companion_up_sheet_x3.png`（`0fa81e4a74a36efc`）、三向对照 `qa/companion_directions_preview.png`（`5e4c865c6c2b74e6`）。
- 源条 `strips/companion_{down,up}_{idle,walk}_strip.png`（品红幕布，边缘取色键）、逐帧 `cutouts/companion_{down,up}/`、jobs `jobs/companion_{down,up}.json`；通用预览脚本 `scripts/make_actor_preview.py`（腐犬可传 `--cw 64 --ch 48 --ax 32 --ay 42` 复用）。
- **身高/锚点实测（alpha bbox，72×88 cell）**：旧 side 表 idle 高 62 / walk 高 46.5、脚底中位 82.5；新 down 61/46、up 63/46，脚底 82.5–83。统一 `scale=0.088` 即与旧表同尺度，**未做行级补偿**。注意 idle 与 walk 的 bbox 高差（约 62 vs 46）是旧 side 表既有现象（walk 前倾+抬腿使垂直包围盒变矮），新方向与其一致、方向间不引入新跳变；若 DS/复核认为 walk 整体偏小，应在 A2 对三角色所有方向统一做移动行身高归一，不要只改新方向。
- ~~眼部具象化待判定~~ **【A-070-GLM §2 已拍板：改回无框发光眼；v2 已覆盖同名 final，见顶部 v1.2 与 A-073-ART】**。v1 曾把旧表紫色发光眼落成圆框紫镜片眼镜，该版仅留档勿接入。
- 已知动作质量：down walk 摆腿/摆臂幅度保守、近似小碎步，up walk 循环更清楚；均需 zoom1.2 实机按搭子移速验滑步，必要时单方向重生成 walk。
- companion 的 run/gather/attack 三向未出，缺帧按 §1.2 回退旧 `companion_sheet.png` 对应行。

---

## 2. 轮廓 / AO / 地表对比（T-070 #1/#9）

- 参数真源已在 `handoff/art_s1_readability_params_20261223.md` v0.9（豆包，待 `pending_art_qa`）：
  - 常驻约 **1px** 源纹理勾边（玩家 `#241F2B`、搭子 `#2B2231`、敌对 `#2A1A22`、建筑 `#5A4642`），**禁纯黑 `#000`**；
  - 悬停/选中亮化到约 **2px** 屏显并保留现有 `HoverOutline` 金环；
  - 定向 rim：玩家暖白 `#FFF3E0`、搭子暖橙 `#FFB37A`、可交互淡金 `#E8C98A`；敌对不做 rim，靠剪影+荧光标志；
  - 接触 AO：`#141018` 径向椭圆，宽≈屏显宽 0.9、高≈宽 0.32，脚底对齐、不逐帧抖；优先评估复用 `assets/jintu/fx/shadow_soft.png`。
- 与灰紫地表（`#3A3342/#4D4356`）明度差 **≥40%**；描边/AO 不放大点击判定。
- 本批 `player_directions_preview.png` 脚下黑椭圆仅为**接地示意**，不是交付贴片；引擎 shader/阴影接入归 DS。美术 before/after 同机位包待 DS 有可运行描边/AO 后联合实拍，或在 A2 补三档 AO 贴片，参数届时升 v1.0。
- 相机 zoom `1.2` 已由 GLM 落 `s0_map.json::map_v1.camera_zoom`；HUD 必须在 `CanvasLayer` 屏幕空间，不随世界 zoom 缩放。

---

## 3. HUD 游戏化视觉（T-070 #11，GLM A-069 §11 三层）

视觉稿（1280×720，背景为 MAP1 正式地表裁切压暗，**仅构图示意；引擎内背景是实时地图**）：

- `final/hud_s1a_main_1280x720.png`：常驻 HUD + 情境 toast。
- `final/hud_s1a_esc_dev_1280x720.png`：Esc 菜单层 +「开发工具」子页。
- 生成脚本 `scripts/make_hud_mockup.py`（坐标/色值/字号可复跑、可量），`hud_manifest.json`。

### 3.1 三层与布局（稿内实测坐标，供 DS 照抄/微调）

1. **常驻 HUD**
   - 左上四值面板 `(20,18,272,148)`：生命 `#E06054`、饥饿 `#E0B25C`、体力 `#7EC478`、体温 `#60C4D6`；图标+标签+条+数值；体温显示 `33.8℃` 与状态词（温暖/发抖/失温危险），低量/受击闪红由程序做。
   - 顶部时间：进度环中心 `(640,44)` +「白昼 03:12」底板；GLM §7 要求“时段+剩余 mm:ss 进度环、昼亮夜暗”，入夜 8s 渐变（程序）。
   - 右上搭子状态 `(1002,18,258,40)`，暖橙点。
   - 底部快捷栏：8 槽 `56×56`、间距 8、`y=636`、居中；数字键、数量角标、选中金框 `#E8C98A`；现有 5 枚图标（wood/stone/grass/berry/flint，文件名与内容解耦沿用）直接可用。
   - 迷你提示区在快捷栏上方 `y≈596`（键位提示仅示意，以 GLM 操作规范为准，不新增键位）。
2. **情境 toast**：中上方横幅 `(470,92,810,140)`，示例“在发抖，快生火”（GLM §3c，一次性+冷却）；夜袭预警/受损清单同类，事件驱动、自动消失。
3. **菜单层（Esc）**：主菜单（继续 Esc / 背包 B / 建造 / 设置 / **开发工具**）→ 开发工具子页含「模型配置」「Token 流水」；**HUD 不常驻 dev 按钮**，另含“显示 dev 快捷入口”开关（默认关，测试期可在设置开，GLM §11）。

### 3.2 风格与字体

- LAW-1301：检修终端×电子页签；底色 `#1C1922/#262330`、描边 `#6E6373`、焦点金 `#E8C98A`/余烬橙 `#F59E0B`；正文不用等宽字体。
- 字体统一 `assets/fonts/LXGWWenKai-Regular.ttf`，稿内字号 12–30；DS 可用 `Theme/StyleBoxFlat` 先按参数实现，不必等位图切图。
- 文案为占位示例；**信息层级与最终文案以 GLM 为准**，玩家可见名按《S0 资源名词表》（内部 id/bag 键不改）。

### 3.3 HUD 未完成（明确不冒充切图 Kit）

- 四值状态图标目前是脚本矢量占位；正式状态/键位/面板 9-slice、进度条、槽位、toast、时间环、夜袭方向扇形等**位图 Kit 在 A2 HUD 批**出（待 GLM 字段不再大变，避免返工）。
- 背包/建造/聊天/死亡/设置等界面随 S1-D 各功能单另出，不在本两张稿内。

---

## 4. MAP2 扩容（T-070 #10 / LAW-1502 S1-C）

本批未生产。口径已锁：模块化预制地块拼装（非完整程序化区块），`map_v1` 核心块锚点/保底/营地圈不动，外围 4–6 块、世界约 128×80m，每块 `2048×1280@32px/m` 三件套（整图/walkmask/biome）+ 2m 过渡带与雾边接缝规范。美术在方向/HUD 样件确认后按 S1-C 排期另交候选包，不覆盖 `20261223_map_v1`。

---

## 5. 分批与下一步清单

| 批次 | 内容 | 依赖 |
|---|---|---|
| **S1-A1（本批）** | player down/up 的 idle+walk 候选；三向对照；HUD 主稿+Esc 开发工具稿；方向接入契约；readability 参数 v0.9 | 已交，待 DS 接朝向/相机/描边，GLM/host 看风格 |
| S1-A2a（已交，眼部 v2） | companion down/up idle+walk，见 §1.4 与顶部 v1.2（A-072/A-073）；眼镜已按 A-070-GLM 返工为无框发光眼 | 待 DS 按 §3 封装接入 |
| S1-A2b/c | 腐犬 down/up idle/move（64×48）；player/companion 剩余 run/gather/attack；按实机返工步态/亮边/透视；HUD 9-slice+状态图标 Kit；AO 贴片（如需） | A1/A2a 风格确认；DS 帧表方向结构；GLM 界面字段 |
| S1-A3（随功能） | 背包/建造/聊天/死亡/时间环等界面切图；轮廓/AO 实机 before-after 与参数 v1.0 | GLM S1-D 界面口径、DS 可运行 shader |
| S1-C | MAP2 4–6 地块三件套+接缝规范 | GLM 地块类型/连接点、DS 多块查询 |

## 6. 接入与证据约定

- DS 接入时从本包 `final/` 取文件拷入 `project/godot/assets/jintu/sheets/`，并在 `asset_sources.json` 登记来源（候选包相对路径+sha）；**旧 `player_sheet.png` 不删不改**。
- 美术不修改 `project/config`、`s0_map.json`、`s1_mood.json` 等；朝向帧表/zoom/描边配置由 DS/GLM 按数据分离落表。
- 若需 Godot 自测截图，串行单进程、证据写新 gate 目录，不覆写旧 gate。
