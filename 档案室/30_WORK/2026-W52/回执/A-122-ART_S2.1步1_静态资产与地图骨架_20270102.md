---
id: A-122-ART
title: S2.1 步1「静态资产导入 + 地图骨架」交付回执（AD 汇总：DS 工程线 / 豆包美术线 / GLM 口径线）
ver: v1.0
date: 2027-01-02
owner: 豆包/art（主管汇总）
status: delivered_pending_host_acceptance（步1 出门验收待 host 实机/复跑；工作区无 .git，证据 sha256 见 gate manifest）
judge: T-099(20270101) 步1 出门验收 + 问题表 #1/#2/#5/#7/#8；LAW-1104 / LAW-1301 v2.2 / LAW-1702 / 56 号；GLM《S2.1_步1_最小口径_v1》
supersedes: []
superseded_by: null
---

# A-122-ART · S2.1 步1 交付回执（2027-01-02）

> 施工单：`档案室\30_WORK\2026-W52\指令\T-099_S2.1重建派单_静态地图到搭子出场_20270101.md`（旧 12-30 T-099 已作废留档，勿混号）。纪律：只依据 `D:\Ashland_Full_20261230`；数值文案全进 config；不引入 .tres；占位不冒充真帧；旧件不裸删；回执精简。

## 1. 交付物

- **口径（GLM 线）**：`handoff\gameplay-design\S2.1_步1_最小口径_v1.md`（三生态 17 kind：wl 5 / oa 7 / mu 5；walk land/shallow/blocked + speed_mult + height 档；格网 schema；合法生成格/flood；资产字段；步2 五条判据仅预留）。
- **工程（DS 线）**：`handoff\engine-arch\交付_S2.1_步1_世界地基_20270102.md`
  - config：`project\config\s2_world_grid.json`、`s2_world_objects.json`、`s2_world_hooks.json`（全部标 `draft_pending_host_approval`，JSON only、0 .tres）
  - 代码：`project\godot\systems\s2\` 6 文件（`s2_world_config.gd / s2_world_grid.gd / s2_world_objects.gd / s2_object_pool.gd / s2_hooks.gd / s2_world_view.gd`）；未改 legacy `world.gd`
  - 测试 `project\godot\tests\s2_step1_world_foundation_test.gd`；抓图 `project\qa\tools\s2_step1_capture.gd`
  - 旧件清退登记：gate `legacy_cleanup.json`（76 件：73 暂留待替换 / 3 零引用旧过渡 tile 待后续步清；本步不做物理移动、不裸删）
- **美术（art 线）**：`handoff\art-design\S2.1_步1_静态资产接入结论_v1.md`；`art\processed\20270102_s2_1_step1_assets\{manifest.json,.csv,README}` + QA `art\processed\20270102_s2_1_step1_assets_qa\contacts\`；PNG 落 `project\godot\assets\jintu\s2_1\{props,decals}\`
  - 三生态地表 **17 个 kind 全 missing**（无合格可平铺 48×24 等距真件；候选源板带侧厚/JPEG 底/俯视毛边，需专门 tile 步）；未用程序 tile/旧占位冒充
  - 可进新地基：props **74**（oa final 39 / oa temp_candidate 15 / mu final 9 / mu temp_candidate 11）+ decals **16**（oa final）；留档 30（图标14/VFX9/参考3/微缩2/残边1/未达标地表1）
- **证据 gate**：`project\qa\gates\S2.1_step1_20270102\`
  - 测试：新地基测试 **PASS 38 / FAIL 0**；`data_separation_test` **55/0**；硬编码扫描 70 文件 / 2332 命中、未入册 0、白名单失效 0；`--import` 无 ERROR/SCRIPT ERROR；工程 0 个 .tres
  - 截图 1280×720（已目检）：`s2_step1_panorama.png` / `_closeup.png`（v1 全占位）；`s2_step1_panorama_v2.png` / `_closeup_v2.png`（v2：oa/mu 真 props 上屏，紫环=temp_candidate 标注；地表色块占位、wl 无真件、玩家/怪占位三角）
  - `s2_step1_capture.json`、`manifest.json`（逐文件 sha256，missing=[]）、`_backup\`

## 2. 出门验收对照（待 host 实机/复跑确认）

| 验收项 | 状态 | 证据 |
|---|---|---|
| 地表上屏且逻辑格网可查 | ✅（地表为明确标注的程序色块占位，非真 tile；三生态分区可辨） | 截图 panorama_v2 + 测试格网查询段 |
| 墙/物 footprint 挡人挡怪 | ✅ | 测试 31/38 中的 footprint 阻挡/沿边滑动/怪阻挡段 |
| 点选命中与物理碰撞分开 | ✅（hit_shape 半径与 footprint 分离，青圈可点） | closeup_v2 + 测试 |
| 无烘焙大图当碰撞物 | ✅（新代码零引用旧 walkmask/烘焙图；碰撞全来自格网+footprint） | 测试 + 硬编码扫描 |
| #1 逻辑世界地基 | ✅ 三值 walk + speed + height 字段 + 锚点三合一 + Y-Sort | 测试 |
| #2 对象池与视距回收口 | ✅ release/acquire 复用、节点有界 | 测试 |
| #5 光效壳/粒子挂点 | ✅ 空壳挂点（细节待步5） | 测试 |
| #7 状态四值/技能库/事件总线/兜底池接口 | ✅ hooks 适配器无 AI 可调 | 测试 |
| #8 旧件清退 | 部分：登记 76 件（73 暂留待替换 / 3 待清），未做物理隔离 | `legacy_cleanup.json` |

## 3. 缺件 / 遗留 / 待 host 拍板

- **缺件**：三生态地表 tile 全部缺（wl 5 / oa 7 / mu 5 kind）；wl props 全缺；`oa_support_bracket` 残边；玩家/怪真八向仍占位（步6）。
- **遗留**：26 件 temp_candidate 待复核转 final；props 全自动落点后视觉偏簇（落点合法但密集），留步2/3 调分布；新地基目前由 `qa/tools/s2_step1_capture.gd` 驱动新视图上屏，旧 main/legacy world 未切换（暂留待替换）；测试退出有 2 条 RID/ObjectDB 告警（非错误）。
- **待 host 拍板**：图幅 cols/rows、px_per_m、过渡带宽、出生/营地/入口最小距离、height 档位、A/B+ 渲染路线闭环；地表 tile 补画路线（97b9/d4318/2702 候选板二次切图 vs 新美术源）与 wl/oa/mu 优先级；GLM 补资源白名单与掉落映射（步3/4）。

## 4. 档案室同步（本单已做 / 待做）

- 已做：本回执 `A-122-ART`；`00_META\进度对账表.md` S2.1 行改为进行中（步1 待 host 验收 + gate 指针）；`00_META\stage_board.md` 五态总览/阶段表/新增 2027-01-02 时间线条目；S0/S1 失败阶段过程件（旧 T-070~T-098、旧 R、旧 A-046~A-121、会诊、参考）下沉至 `80_ARCHIVE\S0_S1_failed_20270101\process\`（不删），新建 `80_ARCHIVE\S0_S1_failed_20270101\_CLOSED.md`；`00_INDEX.md` §3 路径指针同步。
- 保留在 `30_WORK\2026-W52`：`指令\T-099_S2.1重建派单…20270101.md`、`回执\A-122-ART…`、`草稿\烬土_小剧场事件系统_v0骨架.md`。
- 待做：步 2 开工前 GLM 冻结五条验收判据；S2.1 整阶段结案（步7 后）时再把本步件下沉到 `80_ARCHIVE\S2.1_closed_<日期>\`。
