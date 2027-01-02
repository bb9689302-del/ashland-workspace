# P0 旧引用标清 + P0→P1 引用切换/移除清单 + wl 8-kinds 接样准备（2026-12-30）

任务：T-091 当前 P0（T-094 复位后）；范围＝只列清单/备好测试与路径，**不改逻辑内核、不删文件、不接 P1/P2、不回 48 方格**。
仓库：`D:\GameDev\project\ashland-s2`，HEAD=`0c7768e`（E1 等距渲染壳）。实测口径：Godot `4.8-stable` headless，加载 `main.tscn + map2_v1`（iso）12 帧后查 `ResourceLoader.has_cached`（逐图缓存清单见 `project/qa/gates/T-094_20261230/p0_ref_loaded_probe.txt`）。

## 1. P0 运行实际用到 / 不用（实测）

- 缓存纹理 37 张：iso 临时地表 3（`iso_{wl,oa,mu}_ground.png`）+ props 5 + **旧 sheets 5**（player/companion/monster_dog 主表 + player_down/companion_down）+ icons 5 + fx 3 + ui 14。
- **旧地表 baked / connector ground / terrain wp9a / A-112 程序方格 tile：0 张被加载**（iso `world.gd::_draw` 直接 return；`_load_ground` 仅非 iso 分支）。
- **角色仍是旧 sheets 回退**：`s1_visual.json` 里 player/partner 的 `dirs8.sheet_ready=true`，但 `assets/jintu/t086/*.png` 5 件**无 `.import` 边车** → `JintuArt.tex()` 的 `ResourceLoader.exists` 为 false → `_d8_ready=false`（实测 `project/qa/gates/T-094_20261230/p0_ref_dirs8_probe.gd`）→ E1 实拍角色=旧 sheets。**坑**：一旦跑 `--import`/编辑器导入，dirs8 会立刻激活并把玩家/搭子外观切成 t086 48×48（1.2:1），属 P2 事项，需单独复验 iso 锚点/比例。
- 逻辑数据（walkmask/biome/connector mask，按 Image 读取不在纹理缓存内）P0 全用，**永不动**。

完整逐组清单（含引用点/责任人/移除闸门）见 `project/qa/gates/T-094_20261230/p0_ref_switch_matrix.csv`（14 组，107 PNG 全覆盖）。要点：

| 组 | 件数 | P0 | P1 切换/移除动作（不删文件，仅标+切引用） |
|---|---|---|---|
| G1 旧地表 baked（map1+map2 4 张） | 4 | 不用 | P1 三生态 iso 全图 tile 替换后停用；P1 验收 + 非 iso 旧 profile 明确废弃后由 host/大肥鱼移出 |
| G2 connector ground（3 旧桥） | 3 | 不用 | P1 渡口/栈道改 iso 地表瓦片或 Gemini 桥/栈道精灵承载；mask 留 |
| G3 terrain wp9a / camp_trampled | 2 | 不用 | wp9a 弃；camp_trampled 仅可作营地 decal 候选 |
| G4 walkmask/biome/connector mask | 14 | 逻辑用 | **保留不动**（逻辑内核） |
| G5 旧 sheets | 8 | **当前生效** | 角色 8 向属 P2，**P1 期间原样保留**；P2 真 8 向后切 |
| G6 t086 8 向 5 件 | 5 | 配置指但未生效（缺 .import） | P2 补 .import + iso 锚点复验后启用；注意导入副作用 |
| G7 props 占位 5 | 5 | 用到 | P1 随物件真件替换；换时同步 `JintuArt.PROP_*`、`s2_props.json`、`IsoRender.FEET_OFF` |
| G8 iso 临时地表 3 | 3 | 用到（temp_pipeline_only） | **同名替换真 48×24 8-kinds atlas**；先 wl（本单流程），再 oa/mu；`eco_*.art_status` 逐生态标 real，全 real 后再改顶层 `art_status` 与 B9 断言 |
| G9 A-112 方格 tile 5 | 5 | 不用 | 留档不接入；`mu_trans.png`/`oa_trans.png` 零文本引用可优先移出（host/大肥鱼执行） |
| G10–G12 fx/icons/ui/mood/skins | 58 | fx/ui/icons 用到 | 留用/暂留；skins 属 P2 重设 |
| G13 旧路径清单（asset_sources/map2_*_manifest/s0_art_ground） | — | 仅登记 | P1 后清 ground 字段/注记，mask 字段与逻辑保留 |

## 2. E1 接豆包 wl 48×24 8-kinds 地表样：最小测试/截图/路径（已备好，到件即跑）

- 到件约定：原件放 `art/raw/candidates_v2/20261230_wl48x24_kinds/`（任意文件名 PNG，RGBA，宽高为 48×24 整数倍，cols×rows 恰好 8；8×1 或 4×2 排列脚本自适应）。
- 工具（已提交）：`project/qa/tools/p0_wl_intake.py`（校验+安装+补 `s2_tiles.json::ecos.eco_wl`）、`project/qa/tools/run_p0_wl_intake.ps1`（一键校验/安装/重导/回归/实拍/manifest）。自测：临时 4 格灰盒被拦（exit 2）、合成 8×1 与 4×2 均 PASS、`s2_tiles` 补丁在临时副本上验证为合法 JSON 且只动 `eco_wl`。
- 到件命令：`pwsh -File project\qa\tools\run_p0_wl_intake.ps1 -Src <wl.png> -CheckOnly`（先验，不动仓）→ 去掉 `-CheckOnly` 正式接样。
- 脚本固定动作：校验 → 备份旧灰盒与 `s2_tiles` 快照 → 覆盖 `project/godot/assets/jintu/tiles/iso/iso_wl_ground.png` → 写 `eco_wl.ground_cols/rows` + `art_status:"real_candidate_wl"` + `intake_src/sha256`（顶层 `art_status` 保持 `temp_pipeline_only`，B9 仍绿）→ `--import` 并自动清掉未跟踪 `t086/*.import`、被改写的已跟踪 `*.import` 与新生 `*.uid` → 跑 `tests/iso_render_test.gd`（74/0 基线，产出 `iso_render_test.json`）→ 复用 `qa/tools/e1_iso_capture.gd` 实拍 1280×720 出生点 + zoom1.8 近景 → 写 `p0_wl_intake_manifest.json`。
- 证据落盘：`project/qa/gates/T-094_20261230/`：`wl_intake_report.json`、`s2_tiles_before_intake.json`、`backup_iso_wl_ground_before_intake.png`、`iso_render_test.json`、`p0_wl_spawn_1280x720.png` + `_closeup.png`、`p0_wl_capture.json`、`p0_wl_intake_manifest.json`。
- 验收断言：intake PASS（8 kinds/RGBA/48×24 整除/无空格）；`iso_render_test` fails=0；实拍非空且 1280×720、地表确实换 wl 新图（`iso_render_test` 的 wl=624 格不变；`info()` 变体统计会由 4→8）；P1 前不接 oa/mu、不扩 scope。
- 回滚：`git checkout -- project/godot/assets/jintu/tiles/iso/iso_wl_ground.png project/config/s2_tiles.json`（未提交前）。

## 3. 结论 / 待决

- 结论：E1 渲染壳 P0 可直接接 wl 真样，**零逻辑改动**；当前唯一风险是 t086 无 `.import` 导致“导入即变外观”，接样脚本已规避，P2 需正式拍板。
- 待决（host/大肥鱼）：① `mu_trans/oa_trans` 是否移出；② t086 启用时机（建议 P2）；③ G1/G2 旧地面图在 P1 验收后是否移出 pck。