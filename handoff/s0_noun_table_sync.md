# S0 名词表同步回执（GLM《烬土_S0资源名词表_v1》定稿落地）

日期：2026-12-22　执行位：工程执行代理（o_000bZHWiXH6）　依据：`C:\Users\86182\Desktop\档案室\01_定稿规则\烬土_S0资源名词表_v1.md`（GLM 2026-12-21 定稿）§0 三原则 / §1 对照表 / §3 同步清单 / §5 验收

```
S0 名词表同步
- 原则：id / 键名 / 实体 id / bag 键 / 内部枚举一律不动，只改玩家可见显示名；火系（火把/营火/营地）不菌化、不改名
- 改动面：4 个文件（resource_names.json、wp1_input_test.gd、wp1_capture.gd 注释、partner.gd 注释）+ 本回执；无运行时逻辑改动
- 禁词自查：玩家可见范围 11 个旧通用词 0 命中（唯一 2 处：策划维护的 cheat_sheet.txt 对照注释、schema_gate.gd 技术词「场景树」，均在可见范围外）
- 回归：wp0_smoke PASS 26/0、wp1_input_test PASS 92/0、wp4_gate_test PASS 40/0（wp1_capture 仅改注释、无显示名断言，未重跑）
- 未做/待决：§5「HUD/悬停/死亡面板截图逐张检查」的窗口截图复检本轮未做（wp1_capture 无显示名断言）
```

## 1. 显示名对照（id 不变 → 新显示名）

| 内部 id / 键 | 旧显示名 | 新显示名（v1） | 说明 |
| --- | --- | --- | --- |
| `tree` / `tree_01..04` | 树 | **巨伞孢塔** | 节点（`entities.tree_0x`）与材料键同名 |
| `rock` / `rock_01..03` | 岩石 | **焦壳岩** | 节点 |
| `grass` / `grass_01..04` | 草 | 节点 **钙化枯菌** / 材料 **菌丝** | 「grass 节点」与「grass 材料」显示名分开：`entities.grass_0x`=钙化枯菌，`names.grass`=菌丝 |
| `threat` / `threat_01` | 野狗 | **腐犬** | 敌对目标 |
| `wood` / `item_wood_01` | 木材 | **菌材** | 材料 / 掉落物 |
| `stone` / `item_stone_01` | 石块 | **焦壳** | 材料 / 掉落物 |
| `flint` | 燧石 | **荧石** | 材料 |
| `berry` | 浆果 | **孢果** | 材料 |
| `torch` | 火把 | 火把（不变） | 火系不菌化 |
| `campfire` | 营火 | 营火（不变） | 火系不菌化 |
| `home_point`（anchor） | 营地（回营点） | 营地（回营点）（不变） | 火系不菌化 |
| `empty` | 空 | 空（不变） | 快捷栏空槽 |

## 2. 改动文件

| 文件 | 改动 |
| --- | --- |
| `project/config/resource_names.json` | 重写显示名：`names`（11 键：tree 巨伞孢塔 / rock 焦壳岩 / grass 菌丝 / threat 腐犬 / wood 菌材 / stone 焦壳 / flint 荧石 / torch 火把 / campfire 营火 / berry 孢果 / empty 空）；`entities`（14 个：tree_01–04 巨伞孢塔、rock_01–03 焦壳岩、grass_01–04 钙化枯菌、threat_01 腐犬、item_wood_01 菌材、item_stone_01 焦壳）；`anchors.home_point`=营地（回营点）；元数据 `version:2`、`status:"noun_table_v1_synced"`、`art_direction:"gemini_spec_v1"`、`glossary_ref:"烬土_S0资源名词表_v1.md（GLM 2026-12-21 定稿，档案室/01_定稿规则/）"`、`synced_at:"2026-12-22"`、`renamed:true`。**键名 / 实体 id 一条未动** |
| `project/godot/tests/wp1_input_test.gd` | 10 处显示文案断言/标签改经 `ResourceNames`（`entity_label`/`display`）取新名；**id 断言（`grass_01`/`item_wood_01`/`item_stone_01`/`bag.wood`/`bag.stone`/`threat_01`/hotbar 键 `wood`/`torch`/`empty`）一条未动**。其中 L198「强攻 %s（grass_01）」原为硬编码「强攻 草（grass_01）」（首轮遗漏），本轮一并改走 ResourceNames；L434「场景树内无 Timer 节点」为技术词保留 |
| `project/godot/tests/wp1_capture.gd` | 仅 2 行注释改新名（L120「菌材（item_wood_01）」、L148「「菌材」」）；无显示名断言，未重跑 |
| `project/godot/entities/partner.gd` | 注释：`资源节点/矿/掉落物 → M_GATHER；敌对目标 → M_ATTACK`（原「树/矿/掉落物」「怪」）；无逻辑改动 |

运行时显示链路**不需要改代码**（首轮已收口到单一数据表）：`world_object.gd` → `ResourceNames.entity_label(id, subkind)`；`world.gd` 反馈文案用 `o.label`、锚点用 `ResourceNames.anchor_label("home_point")`；`hud.gd` 快捷栏 `ResourceNames.hotbar_label(key)`；`input_map.gd` 快捷栏反馈用 `hud.hotbar_label(key)`；`model_gateway.gd::build_system_prompt` 只用英文 id，无中文资源名。

## 3. 禁词表自查（玩家可见范围）

**玩家可见范围（圈定）**：`project/config/**`（resource_names.json、action_schema.json、pool_sentences.json、macros.json、persona_anchor.txt、death_panel.txt、cheat_sheet.txt、runtime_manifest.json）+ `project/godot/**` 除 `tests/` 与 `.godot/` 的所有 `.gd/.tscn/.tres/.godot`（运行时脚本、场景、`pool_sentences` 等文本）。**不计**：`tests/**` 的断言/夹具（非玩家可见）、`qa/**` 历史证据与失败样本、`logs/**`、注释里的 Godot 技术词「场景树」、`handoff/**`、`docs/**`、`art/**`。

**正则（11 个旧通用词）**：`树|草|浆果|木材|石块|燧石|野狗|异星|外星|枯树|草皮`，扫描 32 个文件，**命中 2 处，均不在玩家可见路径**：

| 位置 | 原文 | 判定 |
| --- | --- | --- |
| `project/config/cheat_sheet.txt` L3 | `# 名词对照：木→菌材、草→菌丝、石→焦壳、浆果→孢果（内部 id 不变，仅显示名，见名词表 v1）。` | 策划侧 2026-12-22 自己写入的对照注释（开发用速查表，不渲染给玩家）。不改（他人产物） |
| `project/godot/bridge/schema_gate.gd` L8 | `…纯逻辑、不依赖场景树。` | Godot 技术词「场景树」（SceneTree），非资源名。保留 |

玩家可见文案（HUD / 悬停 label / 反馈条 / 快捷栏 / 死亡面板 / 兜底句池 / 提示）**0 命中**。

## 4. 快捷栏 1–8 标签核对（名词表 §5）

顺序取自 `input_map.gd::HOTBAR = ["torch","campfire","berry","wood","grass","stone","flint","empty"]`，标签经 `ResourceNames.hotbar_label(key)`：

| 键 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| id | torch | campfire | berry | wood | grass | stone | flint | empty |
| 显示名 | 火把 | 营火 | 孢果 | 菌材 | 菌丝 | 焦壳 | 荧石 | 空 |

（`wp1_input_test` PASS 行实测：「hotbar_changed 信号 8 次，格子映射 1=火把 … 4=菌材 … 8=空」「快捷栏标签：菌材 / 空（取自 resource_names.json）」「HUD 反馈：▶ 快捷栏 4：菌材」）

## 5. 回归实测（证据：`project/qa/gates/S0_WP4_20261222_noun_sync/`，未覆盖旧证据）

| 测试 | 结果 | 日志 | 新显示名实测行（节选） |
| --- | --- | --- | --- |
| `wp0_smoke.gd` | **PASS 26 / FAIL 0**（exit 0） | `wp0_smoke.out.log`（err 0 B） | HUD 显示搭子宏、跟随链路正常 |
| `wp1_input_test.gd` | **PASS 92 / FAIL 0**（exit 0） | `wp1_input_test.out.log`（err 0 B） | 「▶ 采集 巨伞孢塔（tree_01），剩 2 次」「钙化枯菌(grass_01) → attack」「强攻 钙化枯菌（grass_01），剩 1」「左键点 0.85m 外菌材 → 拾取（bag.wood=1）」「2.19 m 外焦壳：空格不拾取」「指向巨伞孢塔：搭子走到 1.4m 内」「▶ 快捷栏 4：菌材」「Shift+左键 腐犬 → 强攻 HP 60→30」「▶ 攻击 腐犬（threat_01）击杀」 |
| `wp4_gate_test.gd`（`--evidence=S0_WP4_20261222_noun_sync`） | **PASS 40 / FAIL 0**（exit 0） | `wp4_gate_test.out.log` + `wp4_gate_evidence.json` + 4 个 jsonl（gate 只用英文 id，不依赖显示名） | 日志 result 分布 reject 200 / timeout 6 / ok 25，与首轮一致 |
| `wp1_capture.gd` | 未重跑（仅注释改动，无显示名断言；窗口模式） | — | 名词表 §5 的截图逐张复检（HUD/悬停/死亡面板）本轮未做 |

复跑命令：
- `Godot_v4.8-stable_win64_console.exe --headless --path project/godot --script res://tests/wp0_smoke.gd`（stdout 重定向到 `wp0_smoke.out.log`）
- `… --script res://tests/wp1_input_test.gd`（→ `wp1_input_test.out.log`）
- `… --script res://tests/wp4_gate_test.gd -- --evidence=D:\GameDev\project\ashland\project\qa\gates\S0_WP4_20261222_noun_sync`

## 6. 未改（有意）与遗留

1. `project/config/cheat_sheet.txt` L3 对照注释（策划文件，开发用速查，不渲染给玩家）——未改。
2. `project/godot/tests/wp4_gate_test.gd`、`wp4_async_test.gd` 的中文夹具 / 真实 prompt（如「去把东边那棵树砍了」「野狗来了，迎战！」）属测试输入，非玩家可见；本轮未改（改了会连带改真模型输出预期与旧证据可比性）。如需要，可在 WP8 prompt 调优时一并改新名。
3. `project/qa/gates/*` 旧证据与 `project/qa/failures/*` 历史样本中的旧词：历史留档，不改不删。
4. 名词表 §5「HUD/悬停/死亡面板截图逐张检查」：本轮用 `wp1_input_test` 显示文案断言 + 禁词扫描代替，截图复检（`wp1_capture.gd` 窗口模式）未做。
5. 首轮回执 §6 已记的待 GLM 确认项不受本次同步影响：动词 9 vs 10、mood 6 枚举、状态包 14 vs 13 键。

## 7. 文件 diff（本同步，4 文件）

```
project/config/resource_names.json        | 56 ++++++++++++++++++-----------------
project/godot/entities/partner.gd         |  2 +-
project/godot/tests/wp1_capture.gd        |  4 +--
project/godot/tests/wp1_input_test.gd     | 20 ++++++-------
4 files changed, 42 insertions(+), 40 deletions(-)
```
另加本回执与 `project/qa/gates/S0_WP4_20261222_noun_sync/**`（10 文件）。未动 `art/raw/concept/jintu_v2_20261221/` 等他人产物。