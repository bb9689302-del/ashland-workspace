# 《烬土》Ashland · 交接文档索引

> 仓库根：`D:\GameDev\project\ashland`　｜　Godot 工程根：`src\`
> 本目录面向任何接手的 AI / 人类：先读本索引，再按下方顺序读对应文档。
> 所有文档中的验收数字，一律以 `logs\` 下最新 `acceptance_<时间戳>.log` 的真实运行输出为准；未实跑不得写具体计数。

## 一、文档清单与用途

| 文件 | 是什么 | 什么时候读 |
|---|---|---|
| `handoff\README.md`（本文件） | 交接索引：文档地图、推荐阅读顺序、各角色分工入口 | 最先读，定位自己需要的文档 |
| `handoff\00_current_state.md` | **现状快照**：当前里程碑、仓库目录职责表、运行/验收/导出/截图命令、已交付内容清单、美术终审结论与遗留项、未决注意事项 | 接手第一步必读；任何改动前先确认现状与遗留 |
| `handoff\art_director.md` | **「美术指导」角色交接**：美术口径在哪、素材两条线（生成器 + 成品）、素材约束、终审方法与遗留项、截图自检要求 | 要改美术素材、出新图集、做美术终审时读 |
| `handoff\art_rebuild_v2.md` | **美术重构 v2 / M5-A 垂直切片**：半写实厚涂 + AI/程序混合管线、保留与代码协同清单、切片任务包、断言耦合、分工与本轮源图 | 参与美术重构、替换 v2 素材、同步尺寸/动画契约前读 |
| `handoff\gameplay.md` | **「玩法/系统」角色交接**：生存/战斗/成长/死亡/AI 队友/建造/昼夜存档的模块地图、数据驱动文件、关键 API 速查、已知未验证项 | 要改玩法逻辑、接新系统、调数值时读 |
| `handoff\supervisor.md` | **「监理/验收」角色交接**：验收哲学、11 步验收构成与判定行、窗口级验证、导出与冒烟、断言红线、日志规范、重组后脚本注意点 | 要跑验收、做交付判定、回归截图前必读 |
| `handoff\assembly_handoff_20261220.md` | **组装交接单→dev**：美术两批部署顺序、策划新数据接线表、warp 同批升校验器、本地 1.5B 桥接口径、验收口径 | dev 组装新版前必读 |
| `handoff\planner_comm_20261220_acceptance_assembly.md` | 策划沟通文档：四批美术验收结论、机制/皮肤/遗迹定稿、warp 白名单踩坑与回退、待 host 拍板项 | 了解 2026-12-20 批次全貌时读 |
| `docs\art_acceptance_20261220_planner.md` | 美术候选包策划侧验收报告：四批核对结果、8 条组装注意、后续美术单 | 美术部署/组装前读 |
| `handoff\change_order_20261221_siege_purifier_bow.md` | 变更单→dev：净化装置/弓箭/兽甲衣/石墙拒马/怪物攻建筑 数据已落盘+实现清单 7 条+M3 验收口径 | dev 接 M3 核心闭环前必读 |
| `handoff\planner_comm_20261221_gap_fix.md` | 策划欠账认领与补齐沟通：⑤⑥⑦数据+美术§L 增补+防再犯勾对规矩 | 了解 2026-12-21 补欠账全貌时读 |
| `handoff\dev_delivery_note_20261220.md` | **dev 交付沟通（2026-12-20 新版组装+试运行）**：实跑日志/断言数/导出 exe/截图路径、美术部署与策划数据接线摘要、遗留与待确认 | 核对本轮组装交付、接手下一步前读 |
| `docs\assembly_dev_report_20261220.md` | dev 组装报告：改动文件清单、接口速查、关键实现与踩坑、验收/导出/截图实测数字 | 要改组装批涉及的模块（monster_anim / companion_skins / ruin_decor / HUD 预算条 / warp16）前读 |
| `handoff\dev_delivery_note_20261221.md` | **dev 交付沟通（2026-12-21 全量对账 + 装配收尾）**：需求基线对账简表、皮肤/主角形象/HUD 入口修复、实跑日志与 exe 数字、4 张截图、**非 dev 缺件清单（美术/策划）** | host 复核收尾批、向美术/策划追缺件时读 |
| `AGENTS.md`（仓库根） | **仓库级 AI 协作规范**：目录读写边界、必读顺序、硬规则、常用命令速查、改动后自检清单 | 任何 Agent 开工前先读；与本目录文档配套使用 |

## 二、推荐阅读顺序

### 路线 A：全面接手（新成员 / 新 Agent 第一次进仓库）
1. 仓库根 `README.md`（项目背景与总览）
2. `AGENTS.md`（协作硬规则与自检清单）
3. `handoff\00_current_state.md`（现状、命令、遗留项）
4. 按自己的分工选读：
   - 美术方向 → `handoff\art_director.md`
   - 玩法/代码方向 → `handoff\gameplay.md`
   - 验收/交付方向 → `handoff\supervisor.md`
5. 再深入 `contracts\` 下与当前任务相关的口径契约（见 `00_current_state.md` 的清单）。

### 路线 B：只做某一类任务
- **改素材 / 出新图**：`00_current_state.md` → `art_director.md` → `contracts\art_bible.md`（§7 审查清单、§8 2.5D 验收标准）→ 对应生成器脚本头部注释。
- **改玩法 / 调数值**：`00_current_state.md` → `gameplay.md` → `contracts\m4_playable_spec.md`、`docs\m2_plan.md`（数值口径）。
- **接 AI 真 API / 人设卡 / 记忆预算**：`00_current_state.md` §9 → `contracts\ai_m5b_spec.md` → `docs\m5b_plan.md`（M5-B；与 M5-A 美术轨并行，边界见契约 §13.7）。
- **跑验收 / 出交付包**：`00_current_state.md` → `supervisor.md`，严格按其中命令与判定行执行。

## 三、口径文档位置速查（`contracts\`）

| 口径 | 文件 |
|---|---|
| 美术圣经（色板 / 五怪设定 / 动画规范 / §7 审查清单 / §8 2.5D 验收标准） | `contracts\art_bible.md` |
| 美术需求总清单 v1（给豆包出图：全形象件提示词+尺寸锚点硬规格+批次 P1–P4+验收点） | `contracts\art_requirements_v1.md` |
| M1 集成契约增补（素材清单 / 节点树 / EventBus / 公开 API） | `contracts\m1_contract_addendum.md` |
| M3 视觉换血 + 动态手感实现契约 | `contracts\m3_visual_spec.md` |
| M4-play 可玩底座 + 真 2.5D 唯一口径契约 | `contracts\m4_playable_spec.md` |
| M4 真 2.5D 地形美术方案定稿 | `contracts\m4_2_5d_plan.md` |
| M4 美术两轮终审记录（§六为 R2 终审结论） | `contracts\m4_playable_review_r1.md` |
| AI 状态包示例 | `contracts\ai_state_packet_example.json` |
| AI 玩家层 M5-B 唯一口径契约（裁决记录 / 人设卡 / 四层提示词 / 心跳触发 / 记忆 / Token 预算 / 离线降级 / 验收） | `contracts\ai_m5b_spec.md`（计划：`docs\m5b_plan.md`） |
| M5-B 增补·本地 1.5B 转向（守火人计划：本地优先/BYOK 可选/紧凑协议 v3/warp 规则/熔断/L1–L5，冲突处以此为准） | `contracts\ai_m5b_local_addendum.md` |
| 状态与数值契约（五值/战斗/成长/配方，逐项标注来源） | `contracts\status_values.md` |
| UI 布局契约（各界面坐标/尺寸/节点名/快捷键/层级） | `contracts\ui_layout.md` + 标注对照图 `contracts\ui_layout.png` |

> 注：`contracts\status_values.md`、`contracts\ui_layout.md`（含标注图 `contracts\ui_layout.png`）均已落盘。

## 四、纪律提醒（摘要，完整版见 `AGENTS.md`）

- 严禁编造任何验收数字 / 时间 / 结论；数字只能来自真实运行输出与 `logs\` 日志。
- 截图必须逐张 Read 自检，不允许只看文件名或脚本输出。
- M1/M2/M3 既有断言只能合理扩展，不得删除或放宽。
- 素材替换必须保持文件名 / 尺寸 / manifest 不变，并先过 M3 断言。
- 不要删除或重建 `src\assets`（NTFS junction → `..\art\final`）。
- 临时文件放 `%TEMP%`，不落仓库；验收日志天然写入 `logs\`。
