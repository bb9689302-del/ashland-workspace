# 现状卡 · engine-arch 沉淀前对齐（2026-12-30，≤1 页）

> 依据：仓库最新 commit `db11cd7`（前序 `3f51ba1` / `2ee3610` / `0c7768e`）；档案室最新复核单 `R-086`（T-093 三岗位一致性确认与放行）；最新工程侧回执 `A-118-ART`（T-097 P2 八向/7 skin 引擎接入，committed `db11cd7`；最近 `-ENG` 回执 `A-105-ENG` 为 T-084 对齐汇总）；最新指令 `T-098` / `T-097` / `T-096` / `T-095` / `T-091`。仅读档出卡，未改代码、未做重构。

| 格 | 现状（真源指针 + 核对结果） |
|---|---|
| **① 当前地图版本与 active 指向** | `project/config/s0_map.json::active` = `map2_v1`；`s1_map2.json::profile` = `map2_v1`（四块拼装 + connector overlay；world 尺寸/锚点/块表读该表）。`s2_tiles.json`：`enabled=true`、`projection=iso_2_1`、`tile_size=[48,24]`、`logic_cell_px=32`、`scope_rect_px` 仍为 P0 切片（P1 全图时置空/删除）、`art_status=temp_pipeline_only`（E1 临时 flat 占位，真 48×24 地表到件同名替换）。当前地图档与渲染壳已切到 2:1 等距，逻辑/物理仍走原 map2_v1 walkmask + connector。 |
| **② 未拍板路线冲突（方格 vs 等距）** | **无未拍板冲突**：T-093 / R-086 已拍板 2:1 等距 + 48×24 + 逻辑内核不动 + Gemini 美术真源；48px 方格真 tile 停更，T-090/T-092 仅留历史证据；T-097 解除冻结并把三生态/八向纳入当前 backlog。仍须遵守路线纪律：以后若出现新渲染路线争议，未拍板前不动生产代码，先交 ≤1 页评估 + 真引擎一屏小样，逻辑内核不动只切渲染层。 |
| **③ 待补项清单** | 按 T-091 分段：**P0** E1 壳已交，wl/oa/mu 真 48×24 地表样与全图前接件未齐（豆包 63/63 清单已交，oa/wl 缺失 host 明天补；T-096 冻结整理已由 T-097 解除）；T-095 visual target prototype 仍 `temp_prototype_only`（地表 shader/营火/青菌/decal 均 temp，等真件同名替换）。**P1** 三生态全图替换 baked（scope 置空/全图 TileMapLayer）。**P2** 8 向真帧：当前仅 t086 桥接（`bridge_t086_pending_real_dir8`，`final=false`，7 skin 仅 tint 区分；搭子缺 attack/gather 回退 walk 占位），等豆包真帧到件同名/同字段替换；persona 6 卡言行通道仍待接。**P3-P6** S2-01~07、T-079 生物/图鉴、记忆/心跳、总验收按 T-091 顺次，不扩新玩法；t086 原位 `.import` 未启（旧 s1_visual dirs8 保持不激活）。 |
| **④ 旧 gate 证据状态** | `project/qa/gates/` 整目录按仓惯例未入 git（`git ls-files project/qa/gates` = 0），现存 `T-090_20261228` / `T-092_20261229` / `T-093_20261229` / `T-094_20261230` / `T-095_20261230` / `T-097_20261230`，只读留档、不得覆盖。已知既定基线 fail：`s1_visual_test` 的 `threat sheet_ready=false` 1 条（T-093/T-095/T-097 一致），`wp9a_art_test` 的 `assets/art` 目录断言 1 条（历史遗留）；当前 T-097 gate 主证据：`s2_actor_dir8_test` 36/0、`iso_render` 74/0、`s2_preset` 52/0、`data_separation` 55/0、`map2_world` 52/0、`map2_connectivity` 13/0、`s1_close` 31/0、`s1_visual` 97/1。若旧 gate 被回归污染，用 `git checkout HEAD -- <旧文件>` 复原且不混入本次 commit。 |

**结论**：档案室与仓库真源一致，无阻塞性冲突；可进入 engine-arch Skill 撰写。Skill 只固化纪律/入口/流程，所有坐标、ID、数值、路径快照以 `project/config/*` 与代码当前真值为准（用前核对）。
