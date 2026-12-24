# AI 玩家公平性定稿 v1 · config 对齐与分工（DeepSeek，2026-12-22）

对应：复核员转达「GLM《AI 玩家公平性定稿 v1》的数值清单 config 还是旧值（搭子伤害 15、投喂 +30、守夜 -2/10s），请和 GLM 对齐谁落地」。

## 一、repo 现状核对（project/config，逐个字段实读，非口述）

| GLM 定稿 §5 变更项 | repo 实值 | 状态 |
|---|---|---|
| `s0_threat.json` `partner_attack_damage` 15→30 | **30**（`_partner_note` 写明「原 15 作废」） | GLM 已于 17:46 改 ✔ |
| `s0_partner.json` 删 `feed_effect_points:30` | 该键已删除（`_feed_note` 只剩说明）；`FEED_HUNGER_GAIN: 15`、`mirror_player_status: true`、`feed_food_id: berry` 保留 | GLM 已于 17:47 改 ✔ |
| `s1_raid.json` 夜袭每夜 +1 | night2=1 / 3=3 / 4=4 / 5=5（含 elite，4–5 随机+elite） | GLM 已改 ✔ |
| `s1_raid.json` `watch_duty.partner_attack_damage` 15→30 | **30** | ✔ |
| `s1_raid.json` 删 `stamina_cost_points_per_10s` | 值为 `null`（`_stamina_note` 写明取消） | ✔（null=取消） |
| `s0_status.json` + `partner_mirror: true` | 原文件（03:04 版）**缺** —— 唯一漏项 | **我方已补录：`partner_mirror: true` + `_partner_mirror_note`**，commit `c5e1982`，请 GLM 过目确认 |
| 技能库 SK-03/05/10 文案改 30 / 删守夜惩罚 | `烬土_可复用技能库_v1.md` SK-03 仍写「搭子攻击 15 点/刀…约 4 刀=3.6s」 | **GLM 侧待改**（属策划文档） |
| 13 个数值表入库 | 原全为 **untracked**（GLM 直接写进 `project/config`，未入 git） | 我方已提交：`event_v0.json` 随 WP6 进 `4821f03`，其余 12 个进 `c5e1982` |

结论：复核员看到的 15 / +30 / −2 是 17:46 之前的旧值（或没入 git 的旧文件）；17:46–17:47 GLM 已按定稿改完代码读取用表，**唯一实漏是 `s0_status.json` 缺 `partner_mirror`，已由我方补上**。

**代码侧未闭环的一条**：`macro_runner.gd` 的 `FEED_HUNGER_GAIN := 15.0`、`ATTACK_DAMAGE := 30.0`，`input_map.gd` 的 `ATTACK_DAMAGE := 30.0` 目前是**硬编码常量**（数值已与定稿一致，但没读表）；`s0_status.json` 还没有代码在读（WP6 的搭子状态衰减未接表）。→ 归入 WP6.5「只读表」改造。

## 二、分工定案（不悬空）

| 事项 | 落地人 | 验收 |
|---|---|---|
| 数值口径 / 各表内容（s0_*、s1_*、event_v0.json 的值、注释、版本） | **GLM（策划）** | 定稿文档与表一致；SK-03/05/10 文档改 30/删守夜惩罚（GLM 侧待办） |
| 表入库（git 跟踪）、代码只读表不写死、搭子与玩家共用同一状态/衰减函数（`partner_mirror` 生效）| **DeepSeek / 工程**（WP6.5） | ① `macro_runner` 的 `FEED_HUNGER_GAIN`、`ATTACK_DAMAGE` 与 `input_map.ATTACK_DAMAGE` 改从 `s0_partner.json::executor_constants` / `s0_threat.json` 读（grep 硬编码数值常量 0 残留）；② `s0_status.json` 由状态 tick 读取并 `partner_mirror: true` → 玩家/搭子挂同一函数；③ 公平性实测对照表（同起点同时间 hunger/stamina/temp 变化相等、吃同一食物恢复相等、受同种攻击掉血相等） |
| 数值再改 | GLM 改 `project/config/*.json` 后**提交或告知我提交**（此前 13 个表全是 untracked，就是因此出现"看到的不是最新"） | git 跟踪 |

## 三、附：两个 commit（并发提交撞车说明）

- `4821f03`：**WP6 交付**（57 文件：event_v0/fallback_pool/partner/macro_runner/gateway、WP6 证据与回执等）；因我与工程执行位同秒提交，标题串成了我那条 config 标题，**内容 = WP6，未改写历史**（避免改哈希）；复核 WP6 请以 `4821f03` 为准。
- `c5e1982`：12 个数值表入库 + `s0_status.partner_mirror: true`。
- 另：WP6 回执 `handoff\s0_dev_receipt_WP6.md` §7 模板块仍有 `@@NEWF@@ / @@MODF@@ / @@STAGED@@ / @@NDEF@@` 占位符未填，已叫工程侧用真实数字补一个小 commit。