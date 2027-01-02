---
doc_type: handoff_resume
id: art-design-resume-20261230
title: art-design 岗位 Skill · 阶段A现状卡与新岗位交接
ver: v1.0
date: 2026-12-30
owner: 豆包/art
status: 阶段A已对齐，等 host 确认后进 B；SKILL.md 尚未生成（本文件不是 A 回执）
arbiter: host
supersedes: []
---

# art-design 交接（2026-12-30）

> 给下一个执行岗位/新对话框：先读本文件 + `handoff/engine-arch/SKILL.md`（DS 兄弟 Skill，git `6108e25`）。
> 所有路径为 2026-12-30 实测；数值/ID/坐标用前以最新复核单和 `project/config/*` 为准，勿照抄本卡。

## 0. 当前停在哪

- 任务：把美术侧工作沉淀为 `name: art-design` 的可复用 Skill，四阶段 A 对齐 → B 写正文（六段、≤150 行、版本头、边界）→ C 三用例自检 → D 落 `handoff/art-design/SKILL.md` + `A-###-ART` 回执。
- **阶段 A 现状卡见下，尚未获 host 最终确认，未写 SKILL.md。** host 确认（或直接令继续）后进 B。
- 今晚更早的主线 T-097 未取消：63 件整理已被大肥鱼确认“已收”；当前 backlog 是三生态（T-085）+ 玩家/7 搭子真 8 向（T-084/087/088/089、T-091 P2）。

## 1. 四格现状卡

### ① 已定稿且现行
- 风格唯一入口：`档案室/01_定稿规则/烬土（Jintu）官方美术设计规范.md`（LAW-1301）：灰紫腐海菌潮×断代工业×残火暖光；2–2.5 头身 Q 版赛璐璐、禁纯黑；§8.1 亮色外勾边对 `#3A3342` 相对明度差 ≥0.40，可“外亮+内深”。旧暖黄/5.5–6.5 头身方向层作废，尺寸/锚点/帧格/manifest 技术层保留。
- 可读性与角色渲染**数值只认 config**：`project/config/s1_visual.json`、`s2_visual_proto.json`、`s2_actor_dir8.json`；微调改表不改渲染代码。
- 投影路线已拍板（R-086/T-093，DS A-119 同口径）：2:1 `DIAMOND_DOWN`、48×24、32 逻辑 px/m；逻辑/walkmask/寻路/建造/碰撞零改动；水走 walkmask、decal 独立、自由精灵底部锚点 + IsoYSort。
- 63 件上传包是唯一盘点/风格源；台账与命名碰撞建议见 §2。8 张角色身份源 sha 核查见 `art/processed/20261230_8dir/`。
- 引擎替换口：A-118（commit `db11cd7`）真帧同名替换 `project/godot/assets/jintu/dir8/bridge/`，walk 8 帧@12fps、绘制高 40px、锚 `(24,48)`、7 skin 临时 tint；A-117（commit `3f51ba1`）画面质量门 temp 原型。两者 `final=false`，非最终美术。

### ② 已停/作废但仍被引用（留档不删，不得当真件）
- A-112 `20261228_s2_p0_wl_oa_slice` 48 正方格程序地表、64×32/96×48、每格 slab 厚度、DualGrid/16-blob 程序替代：R-086 停续、A-116 标旧引用。
- S1 `20261223_map_v1` / `s1_map1_pack` 旧坐标与旧 HOME：S1 已结项，S2 不接旧坐标。
- 实验切件 `art/processed/20261230_gemini_iso_slices/`（`cuts/`58 候选、`batch_a_camp/`26 精选，**26 是 58 子集，不可相加**）、t086 bridge、A-117 proto、7-skin tint：均 temp/占位，DS 测试与 config 正在引用，等真件同名替换，不删但不算入库。
- `00_INDEX.md` 滞后在 12-27/R-080；R-081…086、T-094/T-097/T-098、A-112…119 未回写（档案员侧）。

### ③ 口径冲突 / 待 host 或 GLM 拍板
- **地形厚度是表现层问题，不是投影路线之争**：概念图/上传包是“带厚度菱形 slab + decal”，工程逻辑层是 flat 48×24 格且 R-086 停“每格 slab 厚度”。Skill 拟分层表述＝逻辑 flat 格 + 视觉 lip/厚度/decal/自由装饰件；LAW-1104 正文仍是 A/B/C 候选、未回写 2:1 48×24，需档案/ADR 跟进，Skill 不自行改 LAW。
- **7 张搭子表授权与映射门**：T-097/A-118 要求“身份源、不重新设计”，但 `art/raw/concept/gemini_ai_avatars/README`（旧仓路径，随旧仓移除，需从备份/源包核对）载明其为 7 个第三方 AI 品牌拟人、未授权不进运行/导出/商店包、不对应现行 persona。需 host 授权口径（授权或去品牌原创化）+ GLM 的游戏 id/persona 映射。玩家 `8e37ca98…` 无品牌门。
- **八向生成通道**：本机无 Holopix 专用 CLI/积分承诺；即梦为通用通道且不保证确定性 8 向序列与跨帧一致性，未获授权不耗积分生成；禁止用单张正面/假斜向/方块火柴人冒充真 8 向。
- **三生态与 S2 名词**：LAW-1301 主写 mu 腐海；wl/oa/mu（腐海/黄沙/绿洲）结构、攻击性、id/生成池/掉落散见 T-097、`handoff/阶段玩法清单_20261230_v2_T097.md`、T-079/GLM；`01_定稿规则` 仅有 S0 名词表。Skill 只指向真源，不编 id/数值。

### ④ 缺失（Skill 指向，不替 DS/GLM 造数）
- S2 无 `canonical=true` 正式美术入库 manifest（全仓 canonical 仅命中 `art/tools/external` 第三方文档）。
- 63 件批量切/抠/修/统一 PPU 与子件定名未完成（Gemini 新批 21、豆包 19 尚未切；近白底需抠图，标注板需去文字/选无标注帧，俯视 decal/hex/slab 不能直接当 2:1 flat tile）。
- 玩家+7 真 8 向帧、三生态 48×24 地表+过渡/lip/水岸、资源/建筑多状态、物品图标量。
- DS 定值：PPU/脚底锚点/碰撞多边形/walkmask/隐形墙/connector 禁建矩形、TileSet/IsoYSort 接入；GLM 定值：S2 id/可见名、7 搭子↔skin/persona、状态与配方。
- T-094 清库、T-097 积压尚无大肥鱼 R 复核单（最新 R-086）。

## 2. 文件地图（2026-12-30 实测存在）

**唯一源素材（两份内容一致，优先桌面档案室，s2 仓内为副本）**
- 63 件上传包：`C:\Users\86182\Desktop\档案室\06_美术素材\Gemini美术资产_20261229\`（63 文件）；副本 `D:\GameDev\project\ashland-s2\档案室\06_美术素材\Gemini美术资产_20261229\`
- 八向参考（5 图+摘要）：`C:\Users\86182\Desktop\档案室\06_美术素材\2.5D参考_20261227\AI辅助八向_20261227\`
- 玩家身份表：`…\06_美术素材\AI玩家形象\8e37ca9893098cab60449807192fd041.jpg`（Gemini 包内同名一份）

**本岗加工产物 `D:\GameDev\project\ashland-s2\art\processed\`**
- `整理清单_20261230.md` / `.csv`（63 行，21 列）
- `命名碰撞档位建议_20261230.csv`（63 行；PPU/碰撞/锚点均为待 DS 复核建议值）
- `inventory_20261230\`：`inventory63_raw.csv/json`、`inventory63_final.json`、`build_inventory_63.py`、`enrich_inventory_63.py`、`gen_collision_table.py`
- `20261230_8dir\`：`八向输入核查_20261230.csv/json`、`build_input_audit.py`（**注意：其中旧 `D:\GameDev\project\ashland\...` 路径已失效，旧仓目录现已不存在；按上面桌面/s2 新根替换，sha 不变**）
- `20261230_gemini_iso_slices\`：`cuts\`58 PNG、`batch_a_camp\`26 PNG + CSV/JSON、`qa\ spec\ tools\ README_交付说明.md`

**工程接口与最新交接（s2 仓根 `D:\GameDev\project\ashland-s2\`）**
- `project\config\s2_actor_dir8.json`、`project\config\s2_tiles.json`（art_status 仍 temp/pipeline_only）
- `handoff\t097_p2_actor_dir8_skeleton_20261230.md`、`handoff\t095_visual_target_prototype_20261230.md`、`handoff\p0_legacy_ref_switch_and_wl_intake_20261230.md`、`handoff\阶段玩法清单_20261230_v2_T097.md`
- DS 兄弟 Skill：`handoff\engine-arch\SKILL.md` + 现状卡 + 自检（git `6108e25`；若磁盘目录缺失，`git status` 后 `git restore handoff/engine-arch`）

**档案室判据/回执（`档案室\30_WORK\2026-W52\`）**
- 复核：`复核单\R-085_…美术重构优先…20261229.md`、`R-086_…T093三岗位一致性确认与放行_20261229.md`
- ART：`回执\A-112`（方格切片，已停续）、`A-115`（E1 等距壳）、`A-116`（旧引用标清）、`A-117`（T-095 质量门 temp）、`A-118`（T-097 八向骨架）
- 编号：`A-119-DS` 已被 DS Skill 沉淀占用（commit `6108e25`）；本岗 ART 回执号先查 `档案室\00_META\id_registry.md` 或交大肥鱼登记，**不要自拟 A-119**。

## 3. 进 B 时的契约（host 原始要求，勿稀释）

- 版本头：`name: art-design` / 触发式 `description`（写清“什么场景用”，不能只写岗位名）/ `owner=豆包/art` / `ver` / `date` / `supersedes` / `arbiter=host`。
- 固定六段：何时使用 / 开工先读什么 / 硬门槛 / 执行流程 / 禁止项 / 交付物与接口；正文 ≤150 行；不写死坐标/ID/数值/路径快照，只写“去哪读+用前核对”。
- 必覆盖：LAW-1301 风格硬门槛；资产板生成规范（一图多资产、网格、统一等距角与角色身高标尺、中性纯色底、无文字/UI/场景拼接，氛围预览另开单）；入库链（校验→切图抠透明→状态变体拆分→Godot Nearest/底部锚点/Y-sort→walkmask 三值/碰撞多边形/隐形墙→归档→实机 Y-sort/穿模/色偏/生态过渡）；跑偏判废（写实昆虫解剖、像素火柴人、噪点糊图、同建筑换皮、三生态只换色、示意图当可切资产）；三生态腐海/黄沙/绿洲的结构与攻击性**引用 GLM/LAW 真源而非自编**。
- 边界声明（与 A-119 镜像）：不管 walkmask/寻路/碰撞代码与 Godot 实现（归 DS/engine-arch），不管玩法数值、生态 id、角色↔persona 映射（归 GLM/gameplay-design），不替 host 拍板授权、风格变更与正式生成消耗；冲突以 host 拍板和最新复核单为准。
- C 阶段三用例必须给“第一步动作 + 是否与本卡一致”：①这批图能不能进游戏；②这张资产板怎么切、锚点放哪；③美术方向跑偏怎么诊断。
- D：落 `handoff/art-design/SKILL.md`，附 `A-###-ART` 回执（front-matter 九行、supersedes 指针；首版拟 `supersedes: []`，Skill 只打包流程，不替代 LAW 判据本身）。
