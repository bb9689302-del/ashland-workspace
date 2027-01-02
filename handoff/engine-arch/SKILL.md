---
name: engine-arch
description: 在《烬土/Jintu》S2 工程侧进行底层架构、数据表接入、walkmask/connector 查询、渲染壳小样、回归测试、打包核对或 API key 安全审查时使用。凡涉及改 systems/entities/config、判断“这个改动能不能直接上”、写测试证据或打包前检查，先读本 Skill。
owner: DeepSeek（工程/底层架构；DS 岗位）
ver: v1.0
date: 2026-12-30
supersedes: []
arbiter: host
---

# engine-arch（工程侧工作 Skill）

> 本 Skill 只固化**纪律、入口、流程与交付接口**；所有数值、ID、坐标、路径快照以仓库当前配置与档案室最新复核单为真源，用前核对，不从本 Skill 抄参数。

## 1. 何时使用

- 新增/修改工程代码、配置表、底层数据、渲染壳或场景接线；
- 判断一个改动“能不能直接上”、要不要先评估/小样；
- 回归测试、证据归档、旧 gate 处理、打包前检查；
- 接入 connector overlay/三生态/角色八向等跨系统能力，或处理 API key/日志安全边界时。

## 2. 开工先读什么

1. 档案室唯一入口 `00_INDEX.md` → 读最新指令、最新复核单、最新回执（按 `30_WORK/` 与 `00_META/id_registry.md` 找最新；不按旧会话/旧快照干）。
2. 仓库：`git log -1`、`git status`（只 add 自己的文件，不把他人改动、旧 gate、档案室 M 混入 commit）。
3. 当前配置真源（只读、用前核对）：地图档与块表 `project/config/s0_map.json`、`s1_map2.json`、`map2_blocks_manifest.json`、`map2_connectors.json`；渲染壳 `s2_tiles.json`、`s2_visual_proto.json`、`systems/iso_view.gd`；三生态 `s2_ecos.json`；角色八向 `s2_actor_dir8.json`；视觉/预设 `s1_visual.json`、`persona.json`、`companion_skins.json`。
4. 现有代码入口：`systems/entity_api.gd`（walkmask/connector 合并查询）、`systems/game_tables.gd`（表访问与缺件回退）、`systems/world.gd`、`systems/s1_base.gd`、`systems/iso_render.gd`、`main.gd`。
5. 出 ≤1 页现状卡（四格：当前地图版本与 active 指向 / 未拍板路线冲突 / 待补项 / 旧 gate 证据状态）；对不上先停下报冲突。

## 3. 硬门槛

- **单一入口（不可绕）**：玩家、搭子、威胁、掉落、建造、寻路必须走同一个合并查询 `systems/entity_api.gd::walk_status_at` / `resolve_walkable`；规则为 **connector > block walkmask**（connector 未覆盖或为 0 时回退块 walkmask）。禁止绕过入口直读单块 walkmask/缓存图或自写第二套判定；建造落点走 `s1_base.can_place` + `GameTables` 的 connector 禁建区校验。
- **connector 口径**：叠加层 biome 用**新 id**，不复用旧 `path` 类 id（具体 id、颜色、群系只读当前 `map2_connectors.json::biome_override` 与 `s1_map2.json`/`s2_ecos.json`，不写死在代码或本 Skill）；connector 矩形全部列为**禁建红区**（`no_build_rects` → `GameTables` → `s1_base.can_place` 前置校验，新增/修改 connector 同表维护）。合并入口逻辑由 `world.gd` 与 `entity_api.gd` 共用，不得在渲染层改可走性。
- **walkmask 三值固定**：`0=blocked / 128=shallow / 255=land`（原图按 `Image.load_from_file` 原样解码，不新增第四值、不改语义）；三生态的水/深水阻挡只通过 walkmask 表达，不在 tile/群系层另造阻挡。
- **路线冲突纪律**：渲染路线未拍板前**不动生产代码**；先交 ≤1 页评估 + 真引擎一屏小样（temp 标清、非最终）；逻辑内核（`Entity.pos`、walkmask/物理墙、寻路、建造、碰撞）不动，只切渲染/投影/锚点/Y-Sort 层。路线已拍板后按档案室最新复核单执行，旧路线只留档、不续产。
- **数据分离/硬编码**：数值、文案、阈值、路径、锚点优先进 `project/config/*.json` 或只读表；新增硬编码字面量需走既有白名单门禁并重生成 `project/config/hardcode_whitelist.json`；UI/引擎常量按既有分类登记，不私开豁免。
- **测试纪律**：先实测/复跑再下结论，回执必须附证据路径 + commit 号；重测试**串行**——同一时刻只跑一个 Godot 进程，禁止并发跑批；证据只写**本批新 gate 目录** `project/qa/gates/<本批>/`，不覆写旧批；旧 gate 被回归污染用 `git checkout HEAD -- <旧文件>` 复原，且不混入本次 commit；既有基线 fail 必须如实标注来源，不得算作本次通过/失败。
- **打包纪律**：新增键位、菜单入口、玩法入口必须同步写进包内 README、操作卡与生成脚本模板（不只改代码和 pck）；打包前核对三处一致与默认值，并交付 manifest。
- **安全纪律**：API key 只存 `user://`；禁止进入 repo、`project/config`、日志、提交历史或 UI 完整明文（仅掩码）；提交前检查 `git diff`/配置/日志确认无 key 泄漏。

## 4. 执行流程

1. **对齐**：按 §2 读档 → 出 ≤1 页现状卡 → 有冲突先报 host/大肥鱼，不自行拍板。
2. **定范围**：只做当前指令/backlog 内单子；不扩玩法、不新增 backlog、不把旧占位或旧 temp 当最终。
3. **路线/评估**：涉及渲染/投影/架构且未拍板 → 先交 ≤1 页评估 + 真引擎一屏小样（放当前批 gate，标 temp/非最终），放行后再进生产代码。
4. **实现**：单一入口/配置真源/逻辑内核隔离；改动只落档案室最新指令指定的当前实机仓库；不删既有文件（替代用 front-matter/指针标注）；命名与目录沿用现有约定。
5. **测试**：先跑新测，再串行跑受影响回归与 `data_separation_test`；若 `--import` 等工具产生副作用，先记录并清掉非本单 `.import`/`.uid` 变更；证据落本批新 gate。
6. **交付**：更新 handoff + manifest（文件数、sha256、测试结果、commit）；超出当前阶段边界的内容只写风险/待决，不暗做。
7. **归档**：按档案室模板写回执（≤3 行结论 + 交付/风险；九行 front-matter），需要时同步桌面与 D 盘档案室；编号不撞号，待大肥鱼登记时注明。

## 5. 禁止项

- 禁止绕过 `walk_status_at`/`resolve_walkable` 直读单块 mask，或另写第二套可走性/寻路判定。
- 禁止给 walkmask 增加第四值、改三值语义，或把水/阻挡只画在 tile/群系层。
- 禁止 connector 复用旧 `path` 类 biome id，或漏配 connector 禁建红区。
- 禁止路线未拍板时直接改生产渲染/底层代码，或把评估脚本/小样当生产实现。
- 禁止覆盖旧 gate、拿旧基线 fail 冒充通过，或并发跑多个 Godot 重测试。
- 禁止把 API key 写入 repo/config/日志/提交；禁止把 provider 名写进 UI/人设/形象 id/文案。
- 禁止把 temp/占位/桥接（如桥接 8 向临时表）当最终美术；禁止无真件时自画/假造替代并标成最终。
- 禁止只改代码/pck 而不更新包内 README/操作卡/生成脚本模板；禁止把静态推断写成“已实跑”。
- 禁止未经授权改逻辑内核、walkmask、建造、碰撞、物理或删除既有文件。

## 6. 交付物与接口

- **现状卡**：≤1 页四格（地图/active、路线冲突、待补项、旧 gate 状态）。
- **代码/配置**：落 repo 路径 + 变更清单；配置表字段、默认值、缺件回退说明；对下游的调用接口（函数名/表键/返回字段）写进 handoff。
- **测试/证据**：本批新 gate 目录 + json/日志/截图 + manifest（sha256、文件数、commit、状态 temp/final）；回执 ≤3 行 + 证据路径 + commit。
- **handoff**：给下游 Agent 的最小复现命令、改动文件/接口、风险与待决、真件替换方式（同名/同字段）。
- **回执**：`A-###-<岗位>` 前缀编号 + 九行 front-matter + `supersedes` 指针；编号待大肥鱼登记时注明。

---
**边界声明**：本 Skill 不管——美术风格/资产选型/切图/出图与美术验收（归 art-design/豆包）；玩法规则/数值/验收口径与分段清单（归 gameplay-design/GLM）；阶段是否开工/是否通过的最终拍板与实机验收（归 host 与大肥鱼）；构建/发布流水线操作本身（归大肥鱼与发布单）。本 Skill 与档案室最新复核单冲突时，以 host 拍板/最新复核单为准；不覆盖其他岗位 Skill 的口径。
