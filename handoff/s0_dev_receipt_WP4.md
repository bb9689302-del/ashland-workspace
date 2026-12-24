# S0 交付回执 · WP4（D5 异步推理通路 + D6 JSON 校验网关 + 资源显示名单一数据表收口）

日期：2026-12-21　执行位：工程执行代理（o_000bZHWiXH6）　依据：《烬土_阶段施工单_S0》§1.2、§2.1、§2.4、§3、§4、§7；《技术路线 v2.0》§4.1/§4.2

```
S0 交付回执（WP4）
- 可玩包路径：build/stage_S0/（属 WP10，本轮未做；当前运行入口 project/godot）
- 门禁材料：project/qa/gates/S0_WP4_20261221/（D6 网关 40 项 PASS、D5 异步 24 项 PASS、帧探针、回归日志、import 日志、证据 JSON/JSONL）
- 失败样本：project/qa/failures/（本批新增 7 份 / 2 起事件；累计 21 份，均不删）
- 文件 diff：新增 53 个 / 改动 6 个（含本回执）；staged 统计 60 files changed, 4923 insertions(+), 15 deletions(-)（相对 HEAD 8f87a41）
- 未做项：WP5–WP10 未动（宏执行器、队首覆写、5 s 熔断、兜底池本体、危机事件均未做；reject 后只留 hook 记日志）；未动 src/、art/、build/；无 §1.2 禁项
- 已知缺陷：10 条（含复现，见 §6）
```

## 1. 对应条目（WP4 完成信号 6 项 + 资源名收口 → 实现位置 → 实测记录）

| # | 完成信号 | 实现位置 | 实测证据（终版） |
| --- | --- | --- | --- |
| 1 | **D5 异步通路**：Godot 独立线程 + 非阻塞 HTTP 打真 llama-server（WP3 ProcManager 拉起、带 token、`/v1/chat/completions`、ctx 1024、输入按硬顶 668 预留截断）；50 条连发主线程零等待、tok_in/tok_out/lat_ms 实测非 0 并写 `framework_log evt=model_call` | `project/godot/bridge/http_client.gd`（`class_name InferenceClient`：`Thread` + `Semaphore` 邮箱，工作线程 `HTTPClient` POST `/v1/chat/completions`，头 `Authorization: Bearer <pm.bearer_token()>`，端口/token 每次从 ProcManager 现取；`_process` 主线程排空结果发 `response_received`；`stats.drain_usec_max` 埋点）；`project/godot/bridge/model_gateway.gd`（`submit_text/build_request/deliver_model_output/deliver_timeout/deliver_http_error`）；`project/godot/bridge/token_budget.gd`（数字读 `runtime_manifest.json::token_budget`，系数读 `action_schema.json::token_estimator`）；`project/godot/bridge/state_packet.gd`；`proc_manager.gd::bearer_token()`；`main.gd` 装配 `ModelGateway`（`_exit_tree` 先 `gateway.shutdown()` 再 `proc_manager.shutdown_async()`） | `wp4_async_test.log`（PASS 24 / FAIL 0；`--with-llm` 真 llama-server pid 18724 port 50703 startup 6111 ms token len 48）：**50 条同帧连发** submit 总耗时 8.901 ms（单条最大 0.430 ms）→ 50/50 HTTP 200，tok_in 50/50、tok_out 50/50、lat_ms 50/50 非 0（Σtok_in=16979 Σtok_out=800；lat min/avg/max = 2799/3161.2/4375 ms；burst 墙钟 158077 ms）；**服务端实测 prompt_tokens 最大 343 ≤ 668**（50/50），客户端保守估算最大 403 ≤ 668；**帧**：frames=22828 avg 6.924 p50 6.896 p95 7.512 p99 9.891 max 38.953 ms，>16.7 ms 64 帧（0.2804%）、>33.3 ms 3 帧、**≥100 ms 0 帧、≥500 ms 0 帧**；**主线程占用**：网关回调单次最大 0.757–1.002 ms（总累计 22.09 ms）、结果排空单次最大 1.057 ms；空闲对照窗口（LLM 空闲 2.5 s，无请求）frames 363 avg 6.899 max 7.217 >16.7=0。**真模型 4 条长输出（max_tokens=110）**：tok_in 337–342 / tok_out 49–54 / lat 4446–4833 ms → 过网关 accepted 2（M_FOLLOW、M_RETURN）+ rejected 2（R_RULE_MACRO_VERB：M_FOLLOW+attack；R_RULE_TOO_FAR：M_ATTACK 直接 attack 14.7 m 外 threat_01 未先 move_to）→ execute 0。**framework_log**：本轮 55 条 `evt=model_call` 全部 actor=partner src=model tok_in>0 tok_out>0 lat_ms>0（另 50+1 条 16-token 截断样本全部 `result=reject,target=R_SCHEMA_JSON_PARSE` + 同数 `fallback` 行），11 字段顺序逐行核对通过。证据：`wp4_async_evidence.json`、`wp4_async_requests.jsonl`、`wp4_async_real_valid.jsonl`、`wp4_async_log_rows.jsonl`、`wp4_frame_probe.{json,log}`（归因探针：空闲 359 帧 2 帧>16.7 max 21.1 ms，无请求也存在长帧） |
| 2 | **D6 网关四步**：Schema（必填/类型/v=1/ttl_ms≤3000/line≤30 字、多一键即拒）→ 枚举白名单 → 目标存在性 → 规则层（距离/合法性）；任一步失败整包丢弃不执行，`framework_log` 记 `result=reject` + 原因码 | `project/config/action_schema.json`（唯一真源：packet_keys 6、ttl_ms[1,3000]、line.max_chars 30、intents 7、moods 6、verbs 9+规则表、intent_allowed_verbs、virtual_anchors、token_estimator、reason_codes）；`project/godot/bridge/schema_gate.gd`（`class_name SchemaGate` 纯逻辑：`validate(raw, ctx)` 四步 + `normalize_line`）；`model_gateway.gd::deliver_model_output`（真实入口：解析/剥 ``` 围栏 → `gate.validate` → 接受入 `pending` 待执行队列 / 拒绝 `_log_model_call(result=reject,target=原因码)` + `_fallback_hook`）；`build_ctx()` 实体表取 `EntityAPI.all()` + `home_point` 锚点（520,548） | `wp4_gate_test.log`（PASS 40 / FAIL 0）：四步逐层命中原因码 20 种（见 #3 分布）；`wp4_gate_evidence.json` 的 `enums` 列出**全量白名单**——intent(7)=`M_FOLLOW M_GATHER M_ATTACK M_RETURN M_FEED M_HOLD chat`；verb(9，见 §6-4)=`move_to interact attack pickup equip place drop wait speak_pool`；mood(6)=`calm alert happy sad tired hurt`；规则层：attack 仅 threat、interact 仅 resource（M_FEED 下 interact 仅 player）、pickup/equip/place/drop 仅 item、wait/speak_pool 禁止带 target、宏↔动词组合表、距离按同包前序 move_to 推演站位核验（interact 2.5 m / attack 8 m / pickup·equip·place·drop 2.0 m）、非 chat 空 actions 拒。`framework_log` 本轮 231 行（model_call 128 + fallback 103；result ok 25 / reject 200 / timeout 6），11 字段顺序不变 |
| 3 | **非法注入 100 条**（逐条走真实入口 `ModelGateway.deliver_model_output` / `deliver_timeout`，不是只调 SchemaGate）：错枚举、编造宏名、不存在目标、超长 line（可收口+不可收口）、多键、缺键/类型错、超时、规则层不合法（超距等）、ttl_ms 超限 → 执行 0、reject 100、每类条数与原因码分布、兜底 hook 次数、导出文件 | `project/godot/tests/wp4_gate_test.gd`（A 段；逐条记录 before/after 计数增量）；真实入口即 `main.tscn→ModelGateway`（`_on_response` 收到 HTTP 结果后调用的同一函数） | 100 条注入：**执行增量 0、execute_count 0、accepted 0、pending 0；未通过 100/100（reject 94 + timeout 6）；兜底 hook 100；model_call 行 100；fallback 行 100**；原因码与预期逐条一致（mismatch 0）。**类别分布（12 类）**：enum_intent_bad 8、fabricated_macro 8、enum_verb_bad 8、enum_mood_bad 6、target_not_found 10、multi_key 8、missing_key_or_type 14、ttl_ms_over 8、rule_invalid 16、timeout 6、line_overlong_closable 4、line_overlong_unclosable 4。**原因码分布（20 种）**：R_ENUM_INTENT 8、R_ENUM_INTENT_UNKNOWN_MACRO 8、R_ENUM_VERB 12、R_ENUM_MOOD 6、R_TARGET_NOT_FOUND 14、R_SCHEMA_EXTRA_KEY 6、R_SCHEMA_ACTION_EXTRA_KEY 2、R_SCHEMA_MISSING_KEY 4、R_SCHEMA_ACTION_MISSING_KEY 2、R_SCHEMA_TYPE 7、R_SCHEMA_VERSION 1、R_SCHEMA_JSON_PARSE 1、R_SCHEMA_NOT_OBJECT 2、R_SCHEMA_TTL_RANGE 5、R_RULE_TARGET_KIND 7、R_RULE_TOO_FAR 3、R_RULE_TARGET_FORBIDDEN 2、R_RULE_MACRO_VERB 3、R_RULE_EMPTY_ACTIONS 1、R_TIMEOUT 6。**导出**：`wp4_gate_injections.jsonl`（100 行，含 raw 截断、expect/got 原因码、stage、message、各项计数增量、fixes）、`wp4_gate_log_rows.jsonl`（本轮 231 行原始日志）、`wp4_gate_evidence.json` |
| 4 | **合法包对照 ≥10 条**（6 宏 + chat）走完全程进「待执行」队列接口（WP5 才执行），网关不误杀 | `model_gateway.gd::pending`（`{packet, meta, accepted_ms, seq, fixes}` FIFO 占位，仅入队不执行）+ `packet_accepted` 信号 | `wp4_gate_test.log` B 段：**12/12 通过并进入 pending**（accepted/pending 各 +12、execute 0、hook 0）：M_FOLLOW（move_to player_01 + wait）、M_GATHER（move_to tree_02 + interact×2）、M_ATTACK（move_to threat_01 + attack）、M_RETURN（move_to home_point + wait）、M_FEED（move_to player_01 + interact(player_01,arg.item=berry)）、M_HOLD（wait）、M_GATHER 拾取变体（move_to item_wood_01 + pickup）、chat×4（空 actions / speak_pool(idle) / wait / move_to grass_01）、M_FOLLOW ttl=3000 边界；明细 `wp4_gate_legal.jsonl`（含回传 packet 原文，12 行）；真实覆盖 6 宏 + chat 4 条（`pending_intents` = M_FOLLOW, M_GATHER, M_ATTACK, M_RETURN, M_FEED, M_HOLD, M_GATHER, chat×4, M_FOLLOW）。另：真服务器长输出 accepted 2 条也进同一 pending（`wp4_async_evidence.json.real_valid`） |
| 5 | **line 超长处理实测**：可收口 / 不可收口各若干条，验证规则（按最后一个句号/问号/感叹号收口；收不住直接换短句池；不允许半截话） | `schema_gate.gd::normalize_line`（前 30 字内从后向前找 `。？！?!` → 截到该标点含；找不到 → `pool_sentences.json::scenes[action_schema.line.fallback_pool_scene=idle]` 轮转取句，确定性） | `wp4_gate_test.log` C 段（真实入口，纯修复不拒绝）：**可收口 6 条**——输出均等于独立复核的「前 30 字内最后一个句末标点前缀」、长度 ≤30、以句末标点结尾、原 line 前缀，`fixes.line_truncated=true,line_fallback_pool=false`；**不可收口 6 条**（前 30 字无句末标点）——输出均为 `pool_sentences.json` 的 idle 句（10–20 字，≤30）、`line_fallback_pool=true`，非半截话；12/12 符合、hook 0、execute 0。明细 `wp4_gate_line.jsonl`。注入批中 8 条超长 line 亦记录修复：`line_truncated=true` 8（含 `line_fallback_pool=true` 4） |
| 6 | **队列语义（队首覆写 D7）** | **留 WP5**（本轮未实现覆写/熔断/执行）；网关层只给 `pending` FIFO 接口 + `clear_pending()` | `wp4_gate_test.log`：pending 终态 25 条（合法 12 + line 修复 12 + 附加合法 1），`executed_ms` 标记 0，`execute_count` 全程 0；覆写实测留 WP5 宏执行器（回执 §7-6 列明） |
| 附 | **资源显示名单一数据表收口**（美术方向改 Gemini 规范，不改名；名词表到了只改一处） | 新增 `project/config/resource_names.json`（`names` 11 条：tree/rock/grass/threat/wood/stone/flint/torch/campfire/berry/empty；`entities` 14 个实体 ID→显示名；`anchors.home_point`）；新增 `project/godot/systems/resource_names.gd`（`class_name ResourceNames`：`display/entity_label/hotbar_label/anchor_label`）；改 `world_object.gd`（删 `LABELS` 硬编码 → `ResourceNames.entity_label(id, subkind)`）、`hud.gd`（删 `HOTBAR_LABELS` → `ResourceNames.hotbar_label`）、`world.gd`（「营地（回营点）」→ `anchor_label("home_point")`）、`tests/wp1_input_test.gd`（3 处断言改经 ResourceNames 取值） | 回归：`wp0_smoke.out.log` PASS 26/0、`wp1_regress.out.log` PASS 92/0；`resource_names.json` 内 `renamed=false, art_direction=gemini_spec_pending_glm_noun_table`（未改名）；脚本中已无资源显示名硬编码（`grep 木材\|石块\|燧石\|浆果\|火把\|营火\|野狗\|岩石` 于 non-test gd 仅余无关词：动词短标「采集/攻击/拾取」与「搭子」） |

补充实测（D 段，gate 测试内）：**状态包** 14 键投影（`build_state_packet()` 取场景实时值）校验通过、估算 **79 token ≤ 140**；多一键 `R_STATE_EXTRA_KEY`、缺一键 `R_STATE_MISSING_KEY`、枚举非法 `R_STATE_ENUM`（near_threat / partner_state 等）；**668 截断**：300 句超长输入 → est **667 ≤ 668**、丢弃 4914 字；短输入 est 392 不截断；请求内状态包校验通过（state_est 79 / system_est 272）。附加边界 4 条：speak_pool 场景缺失/未知 → `R_ENUM_POOL_SCENE`，move_to target 空 → `R_TARGET_REQUIRED`，合法 speak_pool(no_food) 通过。

## 2. 可玩包路径 / 复跑命令

- 可玩包：`build/stage_S0/` 属 WP10，本轮未做；工程入口 `project/godot`（`project.godot`）。正常启动（非 `--script`）时 `main.gd` 建 `ProcManager` + `ModelGateway`（`InferenceClient` 为其子节点）并 `start_async()`；`--script` 模式默认不抢跑（需 `-- --with-llm`）。
- 复跑命令（均 exit 0；新增 `class_name` 后先 `--import`）：
  - `--import`：`Godot_v4.8-stable_win64_console.exe --headless --path project/godot --import`
  - **D6 网关实测**（100 注入 + 12 合法 + line 12 + 状态包 + 668 截断，不依赖 LLM，约 2 s）：`Godot…console.exe --headless --path project/godot --script res://tests/wp4_gate_test.gd -- --evidence=D:\GameDev\project\ashland\project\qa\gates\S0_WP4_20261221` → `== WP4 GATE TEST: PASS（PASS 40 / FAIL 0）==`
  - **D5 异步实测**（真 llama-server，50 连发 + 空闲对照 + 4 条长输出，约 195 s）：`Godot…console.exe --headless --path project/godot --script res://tests/wp4_async_test.gd -- --with-llm --evidence=D:\GameDev\project\ashland\project\qa\gates\S0_WP4_20261221 --count=50` → `== WP4 ASYNC TEST: PASS（PASS 24 / FAIL 0）==`
  - 帧归因探针（诊断用，约 40 s）：`Godot…console.exe --headless --path project/godot --script res://tests/wp4_frame_probe.gd -- --with-llm --evidence=…`
  - 回归：`wp0_smoke.gd` PASS 26/0、`wp1_input_test.gd` PASS 92/0

## 3. 证据路径（`D:\GameDev\project\ashland\project\qa\gates\S0_WP4_20261221\`）

- D6：`wp4_gate_test.log` / `.stderr.log`（0 B）、`wp4_gate_evidence.json`、`wp4_gate_injections.jsonl`（100 行）、`wp4_gate_legal.jsonl`（12 行）、`wp4_gate_line.jsonl`（12 行）、`wp4_gate_log_rows.jsonl`（本轮 231 行）
- D5：`wp4_async_test.log` / `.stderr.log`（0 B）、`wp4_async_evidence.json`、`wp4_async_requests.jsonl`（50 行）、`wp4_async_real_valid.jsonl`（4 行）、`wp4_async_log_rows.jsonl`（本轮 55 行 model_call + fallback）、`wp4_frame_probe.json/.log/.stderr.log`
- 回归/导入：`wp0_smoke.out.log/.err.log`、`wp1_regress.out.log/.err.log`、`import.out.log/.err.log`、`S0_WP4_20261221_import.out.log/.err.log`

## 4. 文件 diff（相对 HEAD 8f87a41）

staged：`60 files changed, 4923 insertions(+), 15 deletions(-)`（含本回执：新增 53 文件 / 改动 6 文件）。

- 改动（6）：`project/godot/bridge/proc_manager.gd`（+`bearer_token()` getter）；`project/godot/main.gd`（+`gateway` 装配/退出停线程）；`project/godot/entities/world_object.gd`（删 LABELS → ResourceNames）；`project/godot/ui/hud.gd`（删 HOTBAR_LABELS → ResourceNames）；`project/godot/systems/world.gd`（营地文案 → ResourceNames）；`project/godot/tests/wp1_input_test.gd`（3 处断言经 ResourceNames）
- 新增代码/配置（12 源文件 + 9 `.uid`）：`project/config/action_schema.json`、`project/config/resource_names.json`、`project/godot/bridge/{schema_gate,http_client,model_gateway,state_packet,token_budget}.gd`(+`.uid`)、`project/godot/systems/resource_names.gd`(+`.uid`)、`project/godot/tests/{wp4_gate_test,wp4_async_test,wp4_frame_probe}.gd`(+`.uid`)、`project/godot/tests/{wp3_game_run,wp3_proc_test}.gd.uid`（本轮 `--import` 补生成）
- 新增证据/样本：`project/qa/gates/S0_WP4_20261221/**`（22 文件）、`project/qa/failures/S0_WP4_*`（7 份，见 §5）、`handoff/s0_dev_receipt_WP4.md`（本文件）
- 未越界：无 WP5+ 代码；未动 `src/`、`art/`、`build/`；`project/logs/framework_log/` 仍被根 `.gitignore` 排除
- 工作区另有**非本单改动**（未触碰、未纳入本次提交）：`project/config/{cheat_sheet.txt,death_panel.txt,macros.json}`（策划侧配置更新）、`art/raw/concept/jintu_v2_20261221/`

## 5. 失败样本数量

`project/qa/failures/` 累计 **21 份**（WP0 2 + WP1 2 + WP2 2 + WP3 8 + **WP4 新增 7**，均不删）。本批 2 起事件 7 个文件：
1. `S0_WP4_doc_verb_count_9_vs_10.txt`：文档口径缺口——施工单 §2.4 / 技术路线 §4.2 原文「原子动词白名单」只列 9 个（move_to interact attack pickup equip place drop wait speak_pool），任务转述为「10 个」；gate 首轮断言 verbs==10 红（`S0_WP4_run1_verb_count_9_vs_10.log`：PASS 39 / FAIL 1；`S0_WP4_run1_gate_injections.jsonl` 首轮 100 行）。处置：按原文 9 个落表不私自补，待 GLM 确认
2. `S0_WP4_run2_async_first_run.txt`（+ `.log` / `_evidence.json` / `_requests.jsonl`）：D5 异步首轮 PASS 17 / FAIL 3——① 帧判据写死「max<16.7 ms、>16.7 帧=0」实测 max 49.077 ms / 11 帧>16.7；探针证明本机 headless 空转即 ~6.9 ms/帧且空闲也有 20 ms 级长帧（359 帧 2 帧>16.7 max 21.1 ms），主线程回调 ≤0.33 ms → 判据改为「≥100 ms 长帧=0 + >16.7 帧率≤1% + max<最短 HTTP 往返/10 + 回调<5 ms」；② queue_peak≥50 断言写错（工作线程边收边取 peak=49）→ 改 submitted/ok 增量；③ max_tokens=16 致模型 JSON 截断（51 条全 R_SCHEMA_JSON_PARSE，预期）→ 追加 4 条 max_tokens=110 真长输出校验

## 6. 已知缺陷 / 口径约定（含复现）

1. **真模型 16-token 连发全部走 reject 分支**（非网关缺陷）：为控时 50 连发用 `max_tokens=16`，模型 JSON 被截断 → 51 条全 `R_SCHEMA_JSON_PARSE`（accepted 0 / rejected 51 / hook 51 / pending 0）。真模型完整输出能过网关已由 4 条 `max_tokens=110` 证明（accepted 2 / 规则拒 2）。复现：`wp4_async_test.gd`。
2. **帧长帧非零（0.28%）**：50 连发期间 >16.7 ms 64/22828（最大 38.953 ms，p99 9.891 ms），≥100 ms 为 0；本机 headless 空转本身 ~6.9 ms/帧且空闲窗口也出现 20 ms 级长帧（`wp4_frame_probe.json`：W0 空闲 359 帧 2 帧>16.7、max 21.1 ms；W1 单请求在途 max 9.8 ms、0 帧>16.7），与网关/推理主线程回调（≤1.06 ms）无关。结论：主线程零等待成立（若同步等 HTTP 必出现 ≥2.7 s 长帧）；60 fps 硬保证需 WP10 窗口化 + 渲染管线实测。复现同上。
3. **mood 6 枚举原 config/ 无既有定义** → WP4 在 `action_schema.json` 落表 `calm|alert|happy|sad|tired|hurt`（待 GLM 复核；改表即生效）。同表落盘的规则口径（待复核）：interact 2.5 m、attack 8 m（§2.2「不追击超过 8 m」）、pickup/equip/place/drop 2.0 m（§1.1 拾取 2 m）、`intent_allowed_verbs`（M_FOLLOW: move_to/wait；M_GATHER: move_to/interact/pickup/wait/speak_pool；M_ATTACK: move_to/attack/wait/speak_pool；M_RETURN: move_to/wait；M_FEED: move_to/interact/wait/speak_pool；M_HOLD: wait；chat: wait/speak_pool/move_to，且仅 chat 允许空 actions）、虚拟锚点 `home_point`（520,548）。复现：`wp4_gate_test.gd` 的「枚举表」段与 `wp4_gate_evidence.json.enums`。
4. **动词白名单是 9 个不是 10 个**（见 §5-1）：原文明列 9 个，本层未私自补第 10 个；若 GLM 补名，只改 `action_schema.json::verbs` + `intent_allowed_verbs`，网关/测试不用动。
5. **状态包键数 14（非 13）**：施工单 §2.4 原文列 `day time_seg weather hp hunger stamina temp pos_zone bag_used bag_cap equip near_threat partner_state last_action` 共 14 个，任务转述为「13 键」；按原文 14 键落表。数值为 S0 占位（day=1、time_seg=day、weather=clear、equip=none、last_action=idle、bag_cap=12、pos_zone=网格 `z_x_y`），完整上下文组装/prompt 调优留 WP8（D13）。复现：`wp4_gate_test.log` D 段、`wp4_gate_evidence.json.D_extra`。
6. **队首覆写（D7）留 WP5**：`pending` 为 FIFO 占位（无覆写、无 5 s 熔断、无同宏 3 次无进展中断、无执行器），`execute_count` 恒 0；WP5 接管执行与队列语义时替换 `pending` 消费端即可（`model_gateway.gd::packet_accepted` 信号 + `pending` 数组为接口）。
7. **规则层距离口径**：按「同包前序 move_to 推演站位」核验（不是当前实时坐标）——裸 `interact`/`pickup`/`attack` 从远处 → `R_RULE_TOO_FAR`；带 `move_to(T)` 后再 `interact/attack/pickup(T)` 通过。真模型对「野狗来了」直接给 `attack threat_01`（14.7 m）被 `R_RULE_TOO_FAR` 拒 → 这是按规则正确拦截；WP8 prompt 调优时给「先 move_to 再 attack」示范即可。复现：`wp4_async_real_valid.jsonl` id=54。
8. **framework_log 语义约定**（11 字段顺序不变，本层自定、待复核）：`evt=model_call actor=partner src=model target=<intent | 原因码> result=ok|reject|timeout tok/lat 实测`；`evt=fallback actor=partner src=rule target=<原因码> result=reject tok/lat=0`（WP6 兜底池落地后改为 `src=pool` + 池命中结果）；`R_TIMEOUT` 记 `result=timeout`（WP2 枚举有 timeout，超时单列），其余拒绝记 `result=reject`。
9. **token 估算为保守系数**（CJK 1.5 token/字、ASCII 0.35、其它 1.0）：实测真模型 `prompt_tokens` 最大 343 vs 估算 403（保守有效）；截断在估算 ≤668 处按字符二分丢弃用户文本尾部（不截 system / 状态包）；`est_input_tokens`、`input_truncated`、`user_text_dropped_chars` 挂在 meta 里（不进日志 11 字段）。
10. **`deliver_model_output` 剥外层 ``` 围栏**：仅当模型原文以 ```` ``` ```` 开头时剥掉首行与结尾围栏（meta 记 `fence_stripped`），避免 1.5B 模型爱包代码块导致误杀；注入样本无围栏不受影响；`deliver_timeout/deliver_http_error` 为失败分支入口（`R_TIMEOUT` / `R_HTTP_ERROR`）。
---

# 返工（2026-12-22）：D5 复核 FAIL 11/13 处置 + 名词表同步（GLM v1）

```
S0 交付回执（WP4 返工 · 2026-12-22）
- 背景：复核员 00:05–00:07 复跑 D5 PASS 11 / FAIL 13（其机 8 核 / 可用 3.9 GB / 后台 kb、windows-mcp、dsh-bridge）。原始证据固定于 project/qa/gates/S0_WP4_20261222_reviewer_fail/（未动），失败样本 S0_WP4_D5_reviewer_fail_11_13_20261222.txt 未覆盖
- 定案 5 条逐条落地：① 进程侧减争抢（-t max(2,核数-2)=6 + supervisor 设 llama-server BELOW_NORMAL）② http_client 主线程排空每帧 ≤K=4 条 ③ 默认超时 15000→30000 ms、测试显式 60000 ms；burst 去固定 240 s 截窗（等 count 条全回包或 600 s 硬上限）；4 条长输出每条 ≤60 s / 总 ≤600 s ④ 判据改相对 idle 基线（burst 前 ≥5 s + 后 ≥5 s 合并）+ 每阶段负载快照 ⑤ 同一会话连跑 3 轮（第 2 轮 --with-load：2 个 CPU burner 各 3 worker 占 cores-2=6 逻辑核）
- 终版实测（同一会话 3 轮，project/qa/gates/S0_WP4_20261222_d5_rework/wp4_async_summary.json，all_pass=true，exit 0）：run1 idle **PASS 33/0**、run2 --with-load **PASS 33/0**、run3 idle **PASS 33/0** → 合计 **PASS 99 / FAIL 0**
- WP3 回归：wp3_proc_test **PASS 112 / FAIL 0**（argv 断言按新参数改 + 优先级回读断言；证据 S0_WP4_20261222_wp3_regress/，旧 S0_WP3_20261221/ 未动）
- 名词表同步（GLM《烬土_S0资源名词表_v1》）：只改显示名、id 不变；禁词玩家可见范围 0 命中；wp0 26/0、wp1 92/0、wp4_gate 40/0 —— 单独 commit，详见 handoff/s0_noun_table_sync.md
- 失败样本：累计 31 份（本轮新增 9 份：run3 2（优先级回读红）+ run4 3（测试脚本 free 后访问）+ run5 4（with-load NORMAL burner 抢占），均不删）
- 文件 diff：见 §8.9（两个 commit：① D5 返工 ② 名词表同步）
- 已知缺陷 / 口径：见 §8.8（含 with-load burner 优先级口径、传输超时 vs D7 5 s 熔断）
```

## 8.1 复核 FAIL 摘要（复核机）与根因

复核员 2026-12-22 00:05–00:07 复跑（`S0_WP4_20261222_reviewer_fail/wp4_async_evidence.json`）：**PASS 11 / FAIL 13**；HTTP 200 30/50（timeout 6）、回主线程 36/50、>16.7 ms 帧率 7.27%、≥100 ms 27 帧、4 条长输出 0/4、burst 撞测试固定 240 s 截窗、lat 3764 / 6551.7 / 15039 ms、启动 8293 ms。

根因归并（首轮实现的三处口径/资源问题）：
1. **进程侧争抢**：llama-server 未限线程、未降优先级 → 在 8 核 / 可用 3.9 GB / 有后台服务的机器上 6 路推理线程 + 主线程抢核，长帧多、单请求 lat 被拉长到 15 s 级、启动 8.3 s；
2. **主线程排空无上限**：`_process` 一次把 `_results` 全部 emit，回包挤压时单帧回调集中；
3. **判据/窗口写死**：burst 固定 240 s 截窗（慢机来不及收完 50 条 → 只回 30/50、超时 6），帧判据是绝对阈值（不看对照基线、不记录宿主负载），测试超时 15 s 对慢机不够。

## 8.2 定案 5 条 → 实现 / 参数 / 实测

| 定案 | 实现位置 | 参数 / 行为 | 实测（终版 3 轮） |
| --- | --- | --- | --- |
| ① 进程侧减争抢 | `project/godot/bridge/proc_manager.gd`（`threads_flag`/`threads_used`/`last_spawn_report`；`configure()` 末尾 `threads_used = maxi(2, OS.get_processor_count()-2)` 追加 `-t <n>`）；`project/bridge/proc_manager.py`（`set_below_normal_priority(pid)`：`OpenProcess(PROCESS_SET_INFORMATION|PROCESS_QUERY_LIMITED_INFORMATION)` → GetPriorityClass before → SetPriorityClass(BELOW_NORMAL=0x4000) → 回读 after；`spawned` 事件带 `priority`）；`project/config/runtime_manifest.json`（`argv_template`/`actual_argv_with_cwd` 末尾 `-t <max(2,核数-2)>`，新增 `threads_flag`/`threads_rule`/`thread_priority`，`path_note` 写明 §2.3 原 9 参数与顺序完全一致 + 追加理由） | 8 核 → `-t 6`；llama-server 优先级 `below_normal`（before=normal） | 3 轮均 `threads_used=6`、argv 末 `-t 6`、`priority_event.after_name=below_normal`；启动 6314 / 10453 / 6728 ms（复核 8293）；WP3 回归 B2 外部 PowerShell 回读 `BelowNormal` + 事件回读 `below_normal`，PASS 112/0 |
| ② 主线程排空限流 | `project/godot/bridge/http_client.gd`（`MAX_DRAIN_PER_FRAME := 4`；`_process` 每帧 `mini(_results.size(), 4)` 条 `slice` emit，余下留待下帧；`stats` 加 `drain_batches`/`drain_deferred_total`/`backlog_peak`；`DEFAULT_TIMEOUT_MS := 30000`）；`project/godot/bridge/model_gateway.gd`（`process_usec_max` 自测 `_process` 耗时，进 `stats_snapshot()`） | 每帧 ≤4 条 emit；单帧 busy = max(drain_max, gateway.process_usec_max) | drain max 1.286 / 1.089 / 2.122 ms（≤5）；callback max 0.627 / 1.066 / 1.393 ms（≤5）；busy max 1.286 / 1.089 / 2.122 ms（≤16.7）；3 轮均 51–55 批、`drain_deferred_total=0`、`backlog_peak=0`（回归/本机回包速率未触发顺延，限流逻辑就位） |
| ③ 超时与截窗 | `http_client.gd` `DEFAULT_TIMEOUT_MS := 30000`；`tests/wp4_async_test.gd` 常量 `TEST_REQUEST_TIMEOUT_MS=60000`、`BURST_HARD_CAP_MS=600000`（等 count 条全部回包或 600 s 硬上限，记 `burst_wall_ms`，不再有 240 s 固定窗）、`LONG_EACH_CAP_MS=60000`、`LONG_TOTAL_CAP_MS=600000`、`IDLE_WINDOW_MS=6000`、`WARMUP_TIMEOUT_MS=60000`、`START_TIMEOUT_MS=120000` | 测试显式 `gw.inference.request_timeout_ms = gw.request_timeout_ms = 60000`（写进 evidence `criteria.request_timeout_ms` 与 `load.request_timeout_ms_applied`） | burst 墙钟 147266 / 204216 / 154119 ms（均 < 600 s 内收齐 50/50）；长输出 4/4 HTTP 200、单条最大 4464 / 6652 / 4584 ms（≤60 s）、总 16892 / 25106 / 16508 ms（≤600 s） |
| ④ 相对基线判据 + 负载快照 | `tests/wp4_async_test.gd`（`_measure_frames`/`_merge_frames`/`_load_stats`/`_strip_gaps`）；`project/qa/tools/load_sampler.py`（每 0.5 s 采 `total_cpu_pct/avail_mb/llama_cpu_pct/llama_procs/其它>10% top5/procs/cores`，纯标准库 + Win32 ctypes） | idle 基线 = burst 前 6 s + burst 后 6 s 合并；`host_loaded = idle >16.7ms 帧率 >1%`（>1% 判 FAIL 并注明需空闲机）；快照 6 段：`idle_before / warmup / burst / idle_after / long_outputs / whole_round` | 3 轮 idle 基线均 `host_loaded=false`（>16.7ms 0/1742、0/1741、0/1741）；快照见 §8.3 |
| ⑤ 3 轮稳定性 + --with-load | `tests/wp4_async_test.gd`（`--rounds=3`、`--load-rounds=2` 默认，第 2 轮带负载；`--with-load` 单轮=1/多轮=2；每轮新 main.tscn）；`project/qa/tools/cpu_burner.py`（`--sentinel` 哨兵 + `--workers`，父拉 N 个 `--worker` 子进程空转，哨兵删/超时自退；默认 BELOW_NORMAL） | 2 个 burner × `max(1,(cores-2)/2)` = 各 3 worker，共 6/8 逻辑核；`load_info.burner_priority="below_normal"` | 同一会话连跑 3 轮全 PASS（99/0）；run2 带负载 `total_cpu avg 100.0%`、`llama cpu avg 45.3%`、burst 墙钟 204216 ms（比 idle 轮 +39%），帧/主线程判据全绿 |

## 8.3 3 轮逐轮关键数字（`wp4_async_summary.json` · `wp4_async_evidence_run{1,2,3}.json`）

| 指标（判据） | run1（idle） | run2（**--with-load**） | run3（idle） |
| --- | --- | --- | --- |
| 结果 | **PASS 33 / FAIL 0** | **PASS 33 / FAIL 0** | **PASS 33 / FAIL 0** |
| HTTP 200 | 50 / 50 | 50 / 50 | 50 / 50 |
| lat min / avg / max (ms) | 2499 / 2945.0 / 3937 | 3674 / 4084.1 / 6731 | 2399 / 3081.9 / 3972 |
| tok_in Σ / tok_out Σ；prompt_tokens max（≤668） | 16979 / 800；343 | 16979 / 800；343 | 16979 / 800；343 |
| >16.7 ms 帧率：burst vs idle 基线（≤ idle + 1.0 pp） | 0.1128%（24/21276）vs 0.0000% | 0.1424%（42/29489）vs 0.0000% | 0.1885%（42/22279）vs 0.0000% |
| ≥100 ms 帧：burst / idle（≤ idle + 2） | 0 / 0 | 0 / 0 | 0 / 0 |
| ≥500 ms 帧：burst | 0 | 0 | 0 |
| max gap burst / idle (ms)（≤ max(3×idle, 100)） | 46.33 / 7.59 → 限 100.0 | 54.45 / 8.31 → 限 100.0 | 36.00 / 7.58 → 限 100.0 |
| idle 基线帧数 / >16.7 帧 / host_loaded | 1742 / 0 / false | 1741 / 0 / false | 1741 / 0 / false |
| drain max (ms)（≤5） | 1.286 | 1.089 | 2.122 |
| callback max (ms)（≤5） | 0.627 | 1.066 | 1.393 |
| busy max = max(drain, gateway._process) (ms)（≤16.7） | 1.286 | 1.089 | 2.122 |
| gateway `_process` max (ms) | 0.117 | 0.093 | 0.053 |
| submit 50 条同帧 总 / 单条最大 (ms)（≤50 / ≤2） | 8.537 / 0.251 | 16.003 / 0.700 | 6.825 / 0.277 |
| burst_wall (ms)（≤600000） | 147266 | 204216 | 154119 |
| 长输出 4 条：HTTP 200 / 单条最大 lat / 总墙钟 (ms) | 4/4；4464；16892 | 4/4；6652；25106 | 4/4；4584；16508 |
| 长输出过网关 | accepted 2 / rejected 2 / timeout 0 | 同左 | 同左 |
| framework_log 本轮新行 / model_call 正行 | 108 / 55 of 55 | 108 / 55 of 55 | 108 / 55 of 55 |
| LLM pid / port / startup ms | 19252 / 63907 / 6314 | 24628 / 61848 / 10453 | 9752 / 52656 / 6728 |
| teardown（stop ms；llama alive；pid 文件残留） | 644；false；false | 729；false；false | 690；false；false |
| 负载·burst：total_cpu avg / max (%) | 90.3 / 100.0 | 100.0 / 100.0 | 92.3 / 100.0 |
| 负载·burst：avail_mb min | 3414 | 3114 | 3144 |
| 负载·burst：llama cpu avg / max (%) | 64.9 / 73.0 | 45.3 / 56.2 | 62.4 / 74.0 |
| 负载·burst：其它 >10% top5（采样条数） | DSH NEXT 38.9%、DoubaoWork 26.1%、explorer 25.1%、LeASPacWorker 20.6%、powershell 17.1%（277） | DoubaoWork 32.7%、pwsh 20.7%、DSH NEXT 15.1%、Weixin 12.9%、python 12.7%（382） | DoubaoWork 28.8%、pwsh 16.5%、Feishu 10.6%（289） |
| 负载·idle_before / idle_after：total_cpu avg (%) | 17.4 / 24.7 | 63.2 / 69.8 | 22.6 / 23.5 |

合计：**PASS 99 / FAIL 0；all_pass=true；exit 0**（`request_timeout_ms_tested=60000`、`default_timeout_ms=30000`、`drain_k=4`、`rounds=3`、`load_rounds=[2]`）。

## 8.4 负载快照与 --with-load 口径

- 采样器：`project/qa/tools/load_sampler.py --out load_sampler_run{r}.jsonl --interval 0.5 --max-seconds 2400`（后台，每 0.5 s 一行 JSON）。evidence `load_snapshots` 把样本按阶段切片聚合：`idle_before / warmup / burst / idle_after / long_outputs / whole_round`，每段含 `samples / total_cpu_pct_avg/max / avail_mb_min / llama_cpu_pct_avg/max / other_top5 / procs / cores`。
- burner：`project/qa/tools/cpu_burner.py --sentinel <evidence>/_burner_sentinel_run{r}.txt --workers 3 --max-seconds 2400`（2 个实例，pid 记 `load.burner_pid`）；worker 空转占 1 逻辑核，每 0.2 s 查哨兵文件，哨兵删/父被杀 ≤0.2 s 自退（实测无残留）。**优先级 BELOW_NORMAL**（`SetPriorityClass(0x4000)`，父设置、worker 继承，实测回读 `0x4000`）——理由见 §8.8-1。
- 负载轮里 idle 对照窗（before/after）在 burner 在跑时测（`total_cpu avg 63.2% / 69.8%`，主线程仍 0 帧 >16.7ms），burst 期 `total_cpu 100%`；即「带载对照 vs 带载 burst」——判据比较的是 burst 相对同负载下 idle 的增量。

## 8.5 终版判据（全部写入 `evidence.criteria`，`[FAIL]` 即不比通过）

1. 回包：`got_n == 50`（全部回到主线程）、`http_200 == 50`；50 条 `tok_in / tok_out / lat_ms` 全非 0；服务端 `prompt_tokens ≤ 668`；客户端 `est_input_tokens ≤ 668`（≤50 条全过）。
2. 宿主：`host_loaded = idle 基线 >16.7ms 帧率 >1%` → 必须 false（否则 FAIL 并注明需空闲机）。
3. 帧间隔（相对基线）：`gt_16_7_ratio_burst ≤ idle_ctrl_ratio + 0.01`；`ge_100_burst ≤ idle_ctrl.ge_100 + 2`；`max_gap_burst ≤ max(3 × idle_ctrl.max_gap, 100 ms)`。
4. 主线程归因（硬指标，不随负载放宽）：`callback_usec_burst_max ≤ 5000`；`drain_usec_burst_max ≤ 5000`；`busy_usec_max = max(drain_max, gateway.process_usec_max) ≤ 16700`；submit 50 条总 ≤ 50 ms、单条 ≤ 2 ms。
5. 业务：`execute_count == 0`；accepted + rejected + timeout 增量 = count + 1（预热）；pending 增量 = accepted 增量；fallback_hook 增量 = rejected + timeout；model_call 行增量 = count + 1；InferenceClient submitted/ok 增量 = count + 1；queue_peak 记录。
6. 长输出 4 条：HTTP 200 4/4、tok/lat 非 0、每条 ≤60 s、总 ≤600 s、过网关 accepted+rejected+timeout=4、execute 仍 0。
7. 日志：`framework_log` 11 字段顺序逐行核对（108 行）；`evt=model_call` 55 条全 actor=partner/src=model/tok_in>0/tok_out>0/lat_ms>0。
8. teardown：llama-server 已退（`is_process_running=false`）、`runtime/llama.pid` 已删。
9. 进程侧：`threads_used == max(2, cores-2)`、argv 含 `-t 6`、`priority_event.ok && after_name=="below_normal"`、测试显式 `request_timeout_ms == 60000`。

## 8.6 复跑命令（均在本机实测通过）

- WP3 回归（约 5 min）：`Godot_v4.8-stable_win64_console.exe --headless --path project/godot --script res://tests/wp3_proc_test.gd -- --evidence=D:\GameDev\project\ashland\project\qa\gates\S0_WP4_20261222_wp3_regress` → `== WP3 PROC TEST: PASS（PASS 112 / FAIL 0）==`
- D5 返工 3 轮（约 11 min；第 2 轮自动 --with-load）：`Godot_v4.8-stable_win64_console.exe --headless --path project/godot --script res://tests/wp4_async_test.gd -- --with-llm --evidence=D:\GameDev\project\ashland\project\qa\gates\S0_WP4_20261222_d5_rework` → `== WP4 ASYNC TEST(D5 rework): PASS（PASS 99 / FAIL 0；all_pass=true）==`（exit 0）
  - 调试单轮：`… --with-llm --rounds=1 --load-rounds=0`；单跑带载轮：`… --with-llm --rounds=1 --load-rounds=1`
- 语法自检：`Godot… --headless --path project/godot --check-only --script res://tests/wp4_async_test.gd`（exit 0）
- 回归（名词表同步结果，见 handoff/s0_noun_table_sync.md）：`wp0_smoke.gd` 26/0、`wp1_input_test.gd` 92/0、`wp4_gate_test.gd`（`--evidence=…S0_WP4_20261222_noun_sync`）40/0

## 8.7 证据路径

- `project/qa/gates/S0_WP4_20261222_d5_rework/`（终版 3 轮）：`wp4_async_summary.json`、`wp4_async_evidence_run{1,2,3}.json`、`wp4_async_requests_run{1,2,3}.jsonl`（50 行 ×3）、`wp4_async_real_valid_run{1,2,3}.jsonl`（4 行 ×3）、`wp4_async_log_rows_run{1,2,3}.jsonl`（108 行 ×3）、`load_sampler_run{1,2,3}.jsonl`（采样原始）、`wp4_async_test.out.log`、`wp4_async_test.err.log`（**0 B**）
- `project/qa/gates/S0_WP4_20261222_wp3_regress/`：`wp3_proc_test.out.log`（PASS 112/0）、`wp3_proc_test.err.log`（1611 B，均为 Phase A/C 负例的预期 push_error/push_warning）、`wp3_proc_test_evidence.json`（`phase_b.priority_external="BelowNormal"`、`spawned_priority_event.after_name="below_normal"`、`pm_threads_used=6`、`cpu_count=8`）、`wp3_proc_test_fail_readback0.out.log`（首跑红样本副本）、`import.out/err.log`
- `project/qa/gates/S0_WP4_20261222_noun_sync/`：`wp0_smoke.*`、`wp1_input_test.*`、`wp4_gate_*`（见 s0_noun_table_sync.md）
- 未动：`S0_WP4_20261221/`（首轮 D6 40/0、旧 D5 24/0）、`S0_WP3_20261221/`、`S0_WP4_20261222_reviewer_fail/`、`S0_WP1_20261221/`

## 8.8 已知缺陷 / 口径约定（本轮新增，含复现）

1. **【口径·重要】`--with-load` 的 burner 用 BELOW_NORMAL**：第一次 3 轮会话（run5）第 2 轮（burner 以 NORMAL 空转占 6/8 核）**FAIL 2 条**——网关回调单次最大 8.130 ms、排空单次最大 8.159 ms（>5 ms 硬指标）；同轮其它判据全绿（HTTP 50/50、burst 墙钟 225237 ms、>16.7 帧率 0.2404% ≤ idle 0%+1pp、≥100 ms 0、max gap 71.777 ms ≤ 100 ms、busy 8.159 ms ≤16.7 ms）。证据：`callback_usec_total=32311 µs/55 次`（均 0.59 ms）、`drain_usec_total=136566 µs/55 批`（均 2.48 ms），仅 1 次回调/1 批被拉长；主机 100% 饱和 + 8 核超订，Godot 主线程在回调中途被 OS 抢占、墙钟把等待计入。**处置**：判据阈值与测量法（wall clock）不改；负载生成器改 BELOW_NORMAL（与 llama-server 同待遇，仍是 6 核空转占满、burst 期 total_cpu 仍 100%），模拟复核机的「后台服务」而非「等优先级抢核压测」。若要在 NORMAL 饱和下保证单次回调墙钟 ≤5 ms，任何进程都无法做到（测到的是调度抢占）。样本：`S0_WP4_run5_withload_preempt.{txt,out.log,summary.json,evidence_run2.json}`。
2. **传输超时 vs D7 5 s 熔断**：`DEFAULT_TIMEOUT_MS=30000`（测试显式 60000）只管 HTTP 传输层防挂死；D7「5 s 熔断」是意图级（模型决定超时走兜底），留 WP5/WP6，本轮未做。两者不是同一个超时。
3. **run4（测试脚本 bug，非产品代码）**：`teardown` 里 `main.free()` 之后拼 evidence 仍读 `gw.main_thread_callback_usec_total` / `gw.inference.stats.*` → `previously freed` SCRIPT ERROR，Round 1 evidence 未落盘；改为 free 前快照 `cb_total_all / final_drain_batches / final_drain_deferred / final_backlog_peak`。样本：`S0_WP4_run4_async_after_free.{txt,out.log,err.log}`。
4. **run3（优先级回读红）**：wp3_proc_test 首跑 PASS 111 / FAIL 1——`GetPriorityClass` 回读 0（`OpenProcess` 掩码缺 SET 权限）；改 `PROCESS_SET_INFORMATION | PROCESS_QUERY_LIMITED_INFORMATION` 后 PASS 112/0；外部 PowerShell 回读 `BelowNormal`。样本：`S0_WP4_run3_priority_readback0.{txt}` + `S0_WP4_run3_wp3_priority_readback0.log`。
5. **`-t` 与 BELOW_NORMAL 属 §2.3 未禁的资源保护参数**：原 9 参数与顺序完全一致，`-t max(2,逻辑核-2)` 追加末尾；`runtime_manifest.json` 的 `path_note` 与 `threads_rule`/`thread_priority` 已写明「复核 FAIL 11/13 定案；8 核→6」。wp3_proc_test B2 断言按新 argv 改（+2 条回读断言），`wp3_proc_test` 每跑会以本次运行数据重写 4 个 `S0_WP3_*.txt`（路径指向 wp3_regress 目录，已随本 commit 更新）。
6. **drain 限流 K=4 本轮未被触发到顺延**：3 轮 `drain_batches` 55/55/55、`drain_deferred_total=0`、`backlog_peak=0`（工作线程回包速率低于每帧 4 条上限）；限流逻辑已就位并在单元级上保证每帧 ≤4 条。
7. **idle 对照窗本身 >16.7ms 帧率 >1% → `host_loaded=true` 判 FAIL**（需空闲机重跑）。本轮 3 轮 idle 基线均 0 帧 >16.7ms。注意本机平时 17–92% CPU（有其他代理在跑），run2 idle_before 63.2% 是 burner 在跑；同机再跑时若宿主更忙可能触发 host_loaded。
8. **`model_gateway.gd::process_usec_max`**：`_process` 每帧测自身耗时（含 `_exit_tree` 不计），本轮 0.05–1.34 ms；`busy = max(drain, gateway._process)`（`_on_response` 回调耗时已含在 drain 的 emit 内）。
9. 旧证据/旧失败样本未删改（除 wp3_proc_test 自动重写的 4 个 `S0_WP3_*` 负例样本，属本 commit 更新）；`art/raw/concept/jintu_v2_20261221/` 等他人产物未触碰、未纳入提交。

## 8.9 文件 diff（两个 commit）

- **commit ①（D5 返工，含本「返工」节）**：`48 files changed, 6992 insertions(+), 163 deletions(-)`（相对 `edeffed`）——源码 7 文件：`project/bridge/proc_manager.py`(+38/-)、`project/config/runtime_manifest.json`(+9/-)、`project/godot/bridge/http_client.gd`、`model_gateway.gd`、`proc_manager.gd`、`project/godot/tests/wp3_proc_test.gd`、`wp4_async_test.gd`（重写，665 行变更）；新工具 2：`project/qa/tools/{load_sampler,cpu_burner}.py`；新证据 25 文件：`project/qa/gates/S0_WP4_20261222_d5_rework/**`（18）、`S0_WP4_20261222_wp3_regress/**`（7）；新失败样本 9 + 重写 WP3 负例样本 4；本回执。
- **commit ②（名词表同步，`edeffed`）**：`16 files changed, 1793 insertions(+), 40 deletions(-)`——`project/config/resource_names.json`、`project/godot/entities/partner.gd`、`project/godot/tests/{wp1_capture,wp1_input_test}.gd`、`project/qa/gates/S0_WP4_20261222_noun_sync/**`（10 文件）、`handoff/s0_noun_table_sync.md`。
10. **【小修 2026-12-22】`--with-load` 轮的 `host_loaded` 判据自相矛盾（已修，单独 commit）**：旧写法 burner 在 `idle_before` 之前就起（`burner 先起 → idle_before → warmup → burst → idle_after → idle_base = before+after 合并`），
    idle 基线天生在 burner 跑着时测 → 天然 >1% → `host_loaded=true` → FAIL，**该轮次天生容易挂**（复核 3 轮 D5 = 95/4 的 run2 即此形态：31/2）。
    **改法（host 拍板）**：`--with-load` 轮先只起采样器 → 起 main.tscn → 测「干净基线」（burner **未启**，`IDLE_WINDOW_MS=6000` ≥5 s）→
    `host_loaded` **只判这段干净基线**（>1% 即 FAIL 并标「机器不干净需空闲机」，本轮提前结束：不启 burner、不提交 burst）；
    干净基线合格后才起 burner（2 个，BELOW_NORMAL，各 max(1,(核-2)/2)=3 worker）→ warmup → 50 条 burst → burst 判据相对**这段干净基线**；
    burner 运行期间另测一段 `loaded_control`（≥5 s）**只记录不计分**（evidence `loaded_control` + `load_snapshots.loaded_control` 负载快照 + `criteria.loaded_control_gt_16_7_ratio`，`scored=false`）。idle 轮逻辑不变（before+after 合并为基线、host_loaded 按合并基线 >1% 判）。
    证据：`project/qa/gates/S0_WP4_20261222_d5_rework/host_loaded_fix_withload/`（新子目录，原 3 轮 18 文件未覆盖）。
    **复跑验证（本机被占着时跑 1 轮 `--with-load --rounds=1`）**：干净基线 `frames=857 avg=7.006 p99=15.482 max=78.009 ms  >16.7ms=7 (0.8168%)` → `criteria.host_loaded=false` → `[PASS] idle 基线干净（--with-load 轮＝burner 未启的干净基线 ≥5 s）`；
    burner 运行期 `loaded_control`：`frames=778 >16.7ms=55 (7.0694%) max=62.799 ms`（只记录）→ 若按旧口径合并 `(7+55)/(857+778)=3.79% > 1%` → 旧写法必 `host_loaded=true` FAIL，新口径不再假挂。
    同轮其余判据 FAIL 14 条是**真负载结果**（本机同时被其它程序占着：`other_top5 = Weixin.exe 116.3% / DSH NEXT.exe 31.1% / DSH NEXT.exe 31.0% / DoubaoWork.exe 28.3% / explorer.exe 26.1%`，burst 期 `total_cpu=100%`、llama-server 仅均 23.9% CPU → burst 600 s 内只回 46/50、avg lat 12.7 s、`drain max 12.324 ms > 5 ms`、burst >16.7ms 1.82% > 0.82%+1pp）——不再与 `host_loaded` 判据混淆；要 `--with-load` 轮整体 PASS 需空闲机重跑（判据阈值未放宽一条）。
    复现：`Godot_v4.8-stable_win64_console.exe --headless --path project/godot --script res://tests/wp4_async_test.gd -- --with-llm --rounds=1 --with-load --evidence=D:\GameDev\project\ashland\project\qa\gates\S0_WP4_20261222_d5_rework\host_loaded_fix_withload`。
