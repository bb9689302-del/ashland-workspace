---
id: A-120-ART
title: art-design 岗位 Skill 沉淀（阶段A现状卡 + B SKILL.md + C 三用例自检）
ver: v1.0
date: 2026-12-30
owner: 豆包/art
status: delivered_uncommitted_pending_review（仅新增文档，未改游戏代码/配置/资产；未 git commit，待 host 或 DS 按仓库纪律提交）
judge: 公共契约 7 条；阶段A对齐 00_INDEX、R-086、A-117/A-118/A-119、LAW-1301
supersedes: []
superseded_by: null
---

# A-120-ART · art-design Skill 沉淀（2026-12-30）

## 交付物（`handoff/art-design/`）

- `SKILL.md`：71 行（≤150），版本头 `name/description/owner/ver/date/supersedes/arbiter=host`，固定六段（何时使用/开工先读什么/硬门槛/执行流程/禁止项/交付物与接口）+ 文末边界声明；真源优先，不写死易变坐标、commit、积分与绝对路径。
- `现状卡_art-design_20261230.md`：阶段 A 四格（现行 / 作废仍被引用 / 冲突待拍 / 缺失）。
- `自检_三个用例_20261230.md`：①能否进游戏 ②怎么切与锚点 ③跑偏诊断；三例第一步均为读档/核验/分级/出建议，结论与现状卡一致，自检通过。

## 口径要点

- 风格硬门槛按 LAW-1301：灰紫菌海×断代工业×残火暖光、2–2.5 头身 Q 版赛璐璐、怪物不 Q、禁纯黑、亮色外勾边明度差以当前 visual 表为准（历史判据 ≥0.40）。
- 地形按“逻辑 flat 48×24 格 + 视觉厚度/lip/decal/自由件”分层，承接 R-086/T-093，不恢复每格厚 slab 程序替代；具体值只指向 `s2_tiles.json` 等配置。
- 入库链、资产板规范、八向流程、三生态区分与跑偏判废已写入；第三方品牌授权、GLM id/persona 映射、Holopix 通道仍为外部待决，Skill 只设门不替 host/GLM 拍板。
- 边界与 A-119-DS 镜像：引擎/walkmask/碰撞/测试/发布归 `engine-arch`/DS，玩法数值与 id 归 `gameplay-design`/GLM，编号归档归大肥鱼，最终拍板归 host；首版 `supersedes: []`，不替代 LAW/ADR/复核单。

## 编号与同步

- `A-120-ART` 为自拟下一可用号：已见最新回执 `A-119-DS`（commit `6108e25`），`id_registry` 未检索到 A-117～A-120 登记；待大肥鱼统一登记，若号段冲突以登记为准并改文件名/正文指针。
- 本回执同步桌面档案室 `30_WORK/2026-W52/回执/`。

## 未做（遵守“只沉淀 Skill、不动资产与工程”）

- 未继续切图/抠图、未改 `project/config` 与 Godot 工程、未消耗生成积分、未 commit；63 件整理与八向真帧线保持在原状态，由 host/小队后续指令恢复。
