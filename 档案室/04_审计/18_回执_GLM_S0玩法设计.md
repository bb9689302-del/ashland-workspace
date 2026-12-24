# 18_回执_GLM_S0玩法设计（2026-12-22，玩法设计负责人 GLM）

任务书：04_审计\17_给GLM_S0玩法设计任务书.md

## S0 玩法设计回执

### 覆盖表：S0-01…S0-10 → 文档章节 → 数值所在

| 对账项 | 文档章节 | 数值所在 |
| --- | --- | --- |
| S0-01 光与夜 | §S0-01 | s0_events.json day_cycle |
| S0-02 数值可见 | §S0-02 | s0_status.json（四值全量）+ s0_items.json（孢果食用） |
| S0-03 死得明白 | §S0-03 | s0_world.json death_rules |
| S0-04 捡与收 | §S0-04 | s0_items.json bag |
| S0-05 合成 | §S0-05 | s0_recipes.json |
| S0-06 交互攻击分离 | §S0-06 | 无新数值（沿用 D2 实测口径） |
| S0-07 危险预警 | §S0-07 | s0_threat.json |
| S0-08 基础放置 | §S0-08 | s0_world.json placement |
| S0-09 搭子最小可用 | §S0-09 | s0_partner.json |
| S0-10 非文字指令 | §S0-10 | macros.json（已定稿，本次复核通过） |

### 数据文件：路径清单 + JSON 可解析自检

`project/config/` 新增 8 件：s0_status / s0_items / s0_recipes / s0_resource_nodes / s0_threat / s0_partner / s0_events / s0_world（.json）。
**实跑校验通过**：8 件 JSON 全部可解析；配方材料∈items、节点产出∈items、投喂食物∈items、事件枚举=hurt/hp_low/threat_touch/nightfall、布局计数与 world.gd 对齐（tree4/rock3/grass4/threat1/item2）；夜晚体温代入验算通过（无热源 30s 入冻伤线、持火把整夜 −1.8℃）。

### 需 host 拍板（≤3 条）

1. **体温模型**替代任务书带问号的"无光 3s 后 −4%/s"（详见文档 §14-1）。
2. **玩家徒手攻击维持 30**（2 刀杀犬，与 wp1 断言一致；改 20 需动测试）。
3. **一天 480s、白夜 300:180** 首次定稿，表盘/nightfall 均挂此参数。

### 未做 / 与对账冲突

- 无越界：三层记忆/季节/再生等 S2 内容一律未设计；资源再生仅留 `regen_days` 字段且 `regen_enabled_in_S0:false`。
- 腐犬 S0 无掉落无经验（对账未要求，防 dev 自行发挥，文档 §S0-07 写明）。
- `action_schema.json` mood 六枚举复核结论：保留不增删（文档 §13）。

### 文件 diff

新增：档案室\01_定稿规则\烬土_S0玩法设计_v1.md（本文档）；project\config\s0_*.json ×8；本回执。改动：0（未碰 project/godot、未碰既有 config 五件）。
