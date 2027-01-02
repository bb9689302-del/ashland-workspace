---
id: A-119-DS
title: engine-arch 岗位 Skill 沉淀（阶段 A 现状卡 + 阶段 B SKILL.md + 阶段 C 三用例自检）
ver: v1.0
date: 2026-12-30
owner: DeepSeek（工程/底层架构；DS 岗位）
status: delivered_committed（commit 6108e25；待大肥鱼复核 + host 拍板；未改生产代码）
judge: 公共契约 7 条；阶段 A 对齐 R-086 / T-091 / T-097 / T-098 与最新仓 commit
stage: S2（Skill 沉淀，非功能单）
supersedes: []
superseded_by: null
---

# A-119-DS · engine-arch Skill 沉淀（2026-12-30）

## 0. 阶段 A：先对齐（未写代码、未做重构）

已读：最新 commit `db11cd7`（T-097 P2 八向桥接；本单交付后为 `6108e25` docs(skill)）、档案室最新复核单 `R-086`（T-093 三岗位一致性确认与放行）、最新工程侧回执 `A-118-ART`（T-097，committed `db11cd7`；最近 `-ENG` 回执 `A-105-ENG`）、`T-098`/`T-097`/`T-096`/`T-095`/`T-091`。现状卡落 `handoff/engine-arch/现状卡_engine-arch_20261230.md`（≤1 页四格）：
1. **地图/active**：`s0_map.json::active=map2_v1`、`s1_map2.json::profile=map2_v1`；`s2_tiles.json` enabled=true / projection=`iso_2_1` / art_status=`temp_pipeline_only`（E1 临时 flat 占位；scope 仍 P0 切片，P1 全图置空）。
2. **路线冲突**：方格 vs 等距**已拍板**为 2:1 等距 + 逻辑内核不动（R-086/T-093），48px 方格停更仅留历史证据；当前无未拍板路线冲突，纪律已入 Skill（未拍板不动生产代码，先 ≤1 页评估 + 真引擎一屏小样）。
3. **待补项**：P0 真实 48×24 地表/接件（oa/wl 缺失 host 明天补）；P1 三生态全图替换 baked；P2 真 8 向/7 skin 真帧（当前仅 t086 桥接 `final=false`、7 skin 仅 tint 占位；搭子缺 attack/gather 回退 walk；persona 6 卡言行通道待接）；P3-P6（S2-01~07、T-079 生物/图鉴、记忆/心跳、总验收）按 T-091 顺次，不扩新玩法；T-095 visual proto 仍 temp；t086 原位 `.import` 未启。
4. **旧 gate**：`project/qa/gates/` 未入 git（tracked=0），T-090~T-097 只读留档；既定基线 fail：`s1_visual_test` threat `sheet_ready=false` 1 条、`wp9a_art_test` `assets/art` 目录断言 1 条；旧 gate 污染用 `git checkout HEAD --` 复原不混 commit。

## 1. 阶段 B：SKILL.md（`handoff/engine-arch/SKILL.md`）

- 版本头：`name: engine-arch` / 触发式 `description` / `owner: DeepSeek` / `ver: v1.0` / `date: 2026-12-30` / `supersedes: []` / `arbiter: host`。
- 结构：固定六段（何时使用 / 开工先读什么 / 硬门槛 / 执行流程 / 禁止项 / 交付物与接口）+ 文末边界声明；正文 **72 行 ≤150**；不写死坐标/ID/数值/路径快照，只写“去哪读 + 用前核对”（配置真源指向 `project/config/*` 与代码入口）。
- 硬门槛覆盖：单一入口 `entity_api.gd::walk_status_at`/`resolve_walkable`（connector > block walkmask，禁直读单块 mask）；connector biome 用新 id 不复用旧 path、矩形=禁建红区（具体见当前配置表）；walkmask `0/128/255` 固定不加第四值；路线未拍板不动生产代码（先评估+真引擎一屏小样、逻辑内核不动只切渲染层）；测试先实测复跑、回执附证据+commit、重测试串行同一时刻仅一个 Godot、证据只写本批新 gate、旧 gate 污染 `git checkout HEAD --` 且不混入 commit；打包新增键位/入口同步 README/操作卡/生成脚本模板；API key 只存 `user://` 禁入 repo/config/日志。
- 边界声明：美术/资产归 art-design/豆包；玩法数值/验收口径归 gameplay-design/GLM；最终拍板/实机验收归 host/大肥鱼；构建发布流水线归大肥鱼/发布单；冲突以 host 拍板/最新复核单为准。

## 2. 阶段 C：三用例自检（`handoff/engine-arch/自检_三个用例_20261230.md`）

| 用例 | 第一步动作 | 判定 |
|---|---|---|
| ① 这个改动能不能直接上？ | 读最新复核单 + `git diff` + `entity_api.gd` 调用链，核对路线与单一入口 | 不能直接上（直读单块 mask 且未拍板改渲染）→ 退回走合并查询+先评估/小样 |
| ② 测试证据该写哪？ | 确认本批新 gate 目录、同刻仅一个 Godot、查旧 gate 是否被污染 | 只写本批新 gate；旧 gate 污染 `git checkout HEAD --` 复原且不混入 commit；回执附路径+commit |
| ③ 打包前还差什么？ | 对照 README/操作卡/生成脚本模板 + key 扫描 + manifest | 缺任一同步/key 扫描/manifest 不得交包；补齐后交 |

三例第一步均指向“读档/门禁”而非直接写码，通过；未改 Skill。

## 3. 阶段 D：交付物（落 `handoff/engine-arch/`，已 commit `6108e25`）

- `handoff/engine-arch/SKILL.md`（72 行，六段 + 版本头 + 边界）
- `handoff/engine-arch/现状卡_engine-arch_20261230.md`（阶段 A 四格）
- `handoff/engine-arch/自检_三个用例_20261230.md`（阶段 C）
- 本回执 `A-119-DS_engine-arch_Skill沉淀_20261230.md`（D 盘与桌面档案室 `30_WORK/2026-W52/回执` 各一份）
- `supersedes: []`（首版，不替代任何既有规范/复核单；与档案室最新复核单冲突以 host 拍板/复核单为准）；编号 A-119-DS 为自拟下一可用（沿用任务指定 `-DS` 后缀，旧工程回执用 `-ENG`，待大肥鱼统一登记 id_registry）。

## 4. 风险 / 待决

- Skill 为工程岗位纪律文件，**未改任何生产代码/配置**；`6108e25` 仅新增 `handoff/engine-arch/` 三个文档。
- 三份岗位 Skill 齐后需做交叉冲突扫描（本单只交 engine-arch；art-design / gameplay-design 未在本单范围）。
- 若 host/大肥鱼认为 `-DS` 与既有 `-ENG` 编号规则冲突，请统一登记口径后替换本回执编号；正文与 Skill 不受影响。