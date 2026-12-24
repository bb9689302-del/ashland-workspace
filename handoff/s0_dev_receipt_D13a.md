# S0 · D13a（最小聊天输入窗 + 提交即 200 ms ack）开发回执

- 日期：2026-12-23
- 仓库：`D:\GameDev\project\ashland`，分支 main（基线 `da14175`，WP10）
- 开工令：host「D13a 最小聊天窗 + 重打 WP10 包」
- 依据：GLM 裁定 `C:\Users\86182\Desktop\档案室\30_WORK\2026-W52\回执\A-068-GLM_S0聊天窗D13a与STT裁定.md`（Enter 入操作规范 LAW-1401 §1；placeholder「跟搭子说点什么…（Enter 发送 / Esc 取消）」；maxlength=50 超长截断提示「最多 50 字」；只走气泡不做聊天历史面板；L3 等待期 ack/歪头走现有 L0 管线（F-09 200 ms 新/刷新）、回复 ≤5 s 顶替；超时/断网/无 key 走兜底池不崩不刷屏；防 NPC 化禁写死剧本；provider local/ark 一致、Ark 照记 token_ledger；STT 归 S3 本轮不做）
- 结论：**D13a 已落地并过门：`tests/chat_input_test.gd` PASS 88 / FAIL 0；全量回归 21 套 21/21 PASS（FAIL 全 0）；数据分离白名单复扫 unreg 0 / stale 0（42 文件 / 1201 命中 / 915 条）；独立 commit + tag `s0-d13a`。** 不进 S0 十条、不新增 S0-11；STT 本轮不做。

## 1. commit / tag

| 项 | 值 |
|---|---|
| commit | 本回执所在 commit（哈希见回传消息；标题 `S0 D13a: 最小聊天输入窗 ChatInputUi + L3 提交即 200 ms ack + chat_input_test`） |
| tag | `s0-d13a`（指向该 commit） |
| 基线 | `da14175`（WP10） |

改动清单（全部本单文件，不混他人/禁项）：
- 新：`project/godot/ui/chat_input_ui.gd`（+ 同目录 `chat_input_ui.gd.uid`，随脚本入库，同 bag_ui.gd.uid 先例）、`project/godot/tests/chat_input_test.gd`、`project/qa/gates/S0_D13a_20261223/**`、`handoff/s0_dev_receipt_D13a.md`（本文件）
- 改：`project/godot/systems/aliveness.gd`、`systems/fallback_pool.gd`、`systems/event_v0.gd`、`systems/input_map.gd`、`project/godot/main.gd`、`project/godot/entities/player.gd`、`project/config/hardcode_whitelist.json`、`project/qa/tools/build_data_sep_whitelist.py`
- 不 add：`project/godot/tests/*.uid`（含新生成的 `chat_input_test.gd.uid` 若有）、`project/qa/failures/**`、他人/禁项文件（`handoff/s0_map1_kickoff_20261223.md`、`handoff/s0_play_acceptance_defs_v1.md`、`project/config/{event_v0,s0_exec_rules,s0_partner,s1_buildings,s1_mood}.json`、旧 gate、`art/**` 等）

## 2. 实现（按落点）

### 2.1 `project/godot/ui/chat_input_ui.gd`（新，`class_name ChatInputUi extends CanvasLayer`，layer=7）
- 底部居中输入条（懒建：`open()` 首次 `_ensure_built()/_layout()`，启动场景树无子节点 → `wp1_input_test`「场景树无 Timer」约束不受影响）；控件 root Control(IGNORE) → Label `ChatTip` + Panel `ChatInputBar`(STOP) → LineEdit `ChatLineEdit`。
- `PLACEHOLDER`「跟搭子说点什么…（Enter 发送 / Esc 取消）」、`MAX_LEN=50`（`_edit.max_length`）、`TOO_LONG_TIP`「最多 50 字」；`toggle_keycode = KEY_ENTER`（GLM 裁定已定，不是待定；`try_toggle` 兼容小键盘 KP_ENTER，echo/释放不触发）。
- API：`open(via)`（死亡态 `death.is_dead()` → `refuse_count+1`/`refuse_log`、return false；否则建/布局、`_open=true`、`visible=true`、`player.cancel_move_target()` + `player.input_locked=true`、清空、`grab_focus()` + `edit()`；未获焦时 `call_deferred("grab_focus")` 兜底）、`close(via)`（`_open=false`、`visible=false`、清 tip、`release_focus()`、`text=""`、`player.input_locked=false`）、`cancel(via)`（`cancel_count`/`cancel_log`/`cancelled` 信号 → `close`）、`is_open()/is_built()/get_state()/get_line_edit()/get_panel()`；信号 `opened/submitted/cancelled`；记账 `open_count/submit_count/cancel_count/empty_submit_count/truncated_count/refuse_count/submitted_log/cancel_log/refuse_log/last_submitted/tip_text`。
- Esc 双保险：`_unhandled_input`（仅开窗时：Esc → `cancel("esc")`；Enter → `_on_text_submitted` 兜底）＋ `_on_edit_gui_input`（Esc → `accept_event()` + `cancel`）。
- 提交：`_on_text_submitted(text)` → >50 截断 + 提示；`strip_edges()` 后空串 → `empty_submit_count+1`、**不提交、保持打开**；非空 → `_do_submit(s,"enter")`：`round_no = aliveness.say_player(s)`（唯一入口，不直连 gateway）→ `submitted_log` / `submit_count` / `last_submitted` / `submitted` 信号 → 清空 → `close("submit")`。
- 超长截断提示：`_on_text_changed`（>MAX_LEN 主动截断 + 提示）+ `_on_edit_gui_input`（已满 50 字再敲可打印字符 `unicode>=32` → `accept_event()` + `truncated_count+1` + 提示）+ `_process` 轮询 `_note_len()`（Godot 4.8 `max_length` 对 `insert_text_at_caret()/text=` 是静默截断，不发 `text_changed` → 轮询补提示）；提示 1500 ms 后自动清（`_process`）。
- Godot 4.8 实测坑：LineEdit `keep_editing_on_text_submit` 默认 false → Enter 提交后退出编辑态，下一次 Enter 只“恢复编辑”不提交（吞键）；本窗置 `true`，`open()` 里 `edit()`，空串提交后若 `not is_editing()` 再 `edit()` → 实测不再吞键（否则 `chat_input_test` 会丢提交）。
- 只走气泡，不做聊天历史面板（源码无 history/聊天记录）。

### 2.2 200 ms ack 时序（关键）：L3 的 L0 立回从 gateway 提交时刻挪到 `say_player` 调用瞬间
- `systems/aliveness.gd`：`say_player(text)` 在预算门（`_budget_left<=0` → `_gate_pool_fallback` 返回 0，不走 ack）之后、`dispatch_layer("L3","chat",text,_label("chat"))` 之前调用新 `_ack_chat_now(now, text)`：`pool.ack_chat(text, 0, {layer:L3, kind:chat, phase:aliveness_chat_ack, submitted_ms:now})`（转向 + idle 池句 + `set_bubble(...,"request_ack")` + 歪头 + `ack_records`）→ `reflex_slot={text:ack_text, source:"request_ack", t_ms:now, layer:"L0"}` → `event_v0.log_chat_ack(info)`；**与 `gateway.llm_ready()` / `is_busy()` 无关**（排队/未就绪时同拍 ack）。
- `systems/fallback_pool.gd`：新增 `ack_chat(user_text, req_id, meta) -> Dictionary`（原 `_on_request_submitted` 的 ack 逻辑原样搬入，返回 `{handled, sentence, req_id, lat_ms, turned, dot_before, focus}`），`_on_request_submitted` 在 `no_ack` 判断后加 `if bool(meta.get("ack_done", false)): return`，否则委托 `ack_chat(user_text, req_id, meta)`；`wp6_fallback_test` 直接 `gw.submit_text(...)`（meta 无 `ack_done`）→ 仍走 ack，旧断言不变。
- `systems/aliveness.gd::_submit` meta 新增 `"ack_done": (layer=="L3") and not post_gen`（`no_ack` 保持原语义：`layer!="L3" or post_gen`，wp8 断言 L3 `no_ack==false` 不动）；`_on_request_submitted` 在 `no_ack` 之后 `if bool(meta.get("ack_done", false)): return` → L3 `_submit` 时不再二次 ack（同拍只 1 个气泡；重采样 `note_resubmitted` 后也不会再 ack）；L1/L2 `no_ack` 原样不动；post_gen（事后补生成）`no_ack=true ack_done=false` 不 ack。
- `systems/event_v0.gd`：新增 `log_chat_ack(info)` — 不另发气泡，只 append `input_ack_log`（`kind:"chat"`, `target:""`, `verdict:"new"` 或 800 ms 合并窗内 `"refresh"`, `reaction:"turn"/"bubble_refresh"`, `ack_text`=info.sentence, `dot_before`/`focus`/`turned` 来自 info），更新 `_ack_last={kind:"chat",...}`，emit `input_acked`；不检查 `enabled`（`note_input` 语义）；chat 提交**不**走 `input_map.command_executed`（避免第二个 input_ack 气泡覆盖 request_ack）。

### 2.3 输入态挂起 / 世界不暂停
- `systems/input_map.gd`：`_unhandled_input` 顶部新顺序：`api==null → return` → `chat_ui!=null and chat_ui.is_open() → return`（键鼠世界操作全挂起；LineEdit 文本由 GUI 通道收）→ `chat_ui.try_toggle(event)` 命中 → `set_input_as_handled(); return` → `death.is_dead() → return` → 原逻辑；`on_death()` 与 `reset_state()` 里若输入条开着 → `chat_ui.close("death"/"restart")`；新增 `var chat_ui: ChatInputUi`。
- `entities/player.gd`：新增 `var input_locked: bool = false`，`_physics_process` 顶部 `if dead or input_locked: return`（WASD 直读 `Input.get_vector`，仅拦 `_unhandled_input` 挡不住）；`open()` 时 `cancel_move_target()` + `input_locked=true`，`close()` 复位。
- 世界不暂停：不调用 `get_tree().paused`、不暂停任何节点；测试实测帧号照走、SceneTree 未 paused。
- `main.gd`：`var chat_ui: ChatInputUi`；在 aliveness 配置后 `add_child` + `configure(aliveness, partner, player, event_v0, death_manager)`、`toggle_keycode = KEY_ENTER`、`input_layer.chat_ui = chat_ui`。

## 3. 测试（`project/godot/tests/chat_input_test.gd`，headless，`gw.manual_submit=true`，离线 mock 模型）

命令：`Godot --headless --path project/godot --script res://tests/chat_input_test.gd -- --evidence=<dir> --log-file=<dir>\framework_log.jsonl` → **PASS 88 / FAIL 0**（quit 0、err.log 0 B）；证据 `project/qa/gates/S0_D13a_20261223/chat_input_test/{chat_input_test.json, framework_log.jsonl, out.log, err.log}`。
输入注入走真实通路：`Input.parse_input_event` + `Input.flush_buffered_events()`（同 wp1/wp8 先例）；模型由测试扮演（读 `submitted_log[-1].meta` → `gw.deliver_model_output` / `alive._timeout_round`）。

| GLM D13a 验收条 | 证据（`chat_input_test.json`） |
|---|---|
| ① Enter 开关 | B 段：Enter 开（`has_focus=true`）、Esc 取消、空串不发（保持开）；开窗时 WASD 220 ms `pos` 不变 + 点地不执行（`last_command` 不变）+ 帧照走/未 paused；关窗后 D 键 250 ms x 640.0→667.5、点地 `move_to` 恢复 |
| ② 发送后 200 ms 内 ack | D 段：Enter→提交→ack 全程 **0 ms**；`ack_records+1`、`bubble_log` 仅 +1（去重）、`request_ack`、`reflex_slot.source=request_ack`、`input_ack_log[-1] kind=chat visible=true`、`_last_player_msg_ms` 同拍；**E 段：`gw.in_flight=1` 忙碌排队时同样 0 ms ack（`submitted_log` 未增、`_submit_queue` 0→1），放行后 `_submit` 不二次 ack**；mock 回复 `truth:chat` 顶替（`replaced_reflex=true`, rtt=11 ms）、`dialogue_ctx` 收到 `{user, assistant}` |
| ③ IME/英文/空串/50 字截断/断网兜底 | C 段：unicode 逐字符「跟我a」、`insert_text_at_caret` 中文「走，天黑前回去」、Esc 不提交；插 60 字 → 50 字 + 「最多 50 字」、满 50 再敲字再提示、纯空格不发；G 段：`_timeout_round(r16)` → `R_TIMEOUT` → idle 池句「你说了算，我听你的。」`fallback:R_TIMEOUT` + 分账 + 自动 post_gen，其后新轮 r18 正常（不崩不刷屏） |
| ④ 连续 10 轮 ≤668 预算不重复 | F 段：逐轮 `est_tokens` = 494,524,553,584,583,581,578,580,580,578（**max 584 ≤ 668**）；10 轮回复全不重复 10/10；violations 0；dctx 保 3 轮丢 9 轮 |
| ⑤ 同问两次回复不同（防写死） | F2 段：同问「天黑了吗」→ 轮次 r14 / r15、seed 21733504 / 21839132、回复「还没，快了。」/「快了，回营地吧。」、ack 池句「我在这儿，有事就喊我。」/「我就在你旁边跟着呢。」均不同；A 段静态：aliveness.gd 无预设问答；不写死剧本 |
| ⑥ 全量回归 + 门禁 + key 不出现日志 | 见 §4；framework_log 本轮新增 24 行 11 字段合法 `bad=0`（无 key 字面；包内 config 无 key 由重打包脚本 `sk-` 扫描把关，见 WP10 回执追加段） |
| 补：死亡态拒开 | H 段：死亡瞬间 `input_layer.on_death` 关窗解锁；死亡态 Enter 拒开（`refuse_count+1`、`open_count` 不变、reason=dead）；`death.respawn()` 后可开 |
| 补：预算/记账 | `chat_ui_final_state`：open 21 / submit 17（≤ 25/日预算）/ cancel 3 / empty_submit 2 / truncated 2 / refuse 1 |

## 4. 回归 + 数据分离门禁

- 全量回归（local 档，串行单 godot 进程）：`pwsh project/qa/tools/run_regress_map1.ps1 -Base ...\S0_D13a_20261223\regress` → **21/21 PASS**（`regress/_regress_result.txt`）：wp0 26/0、wp1 92/0（含「场景树无 Timer」）、wp4_gate 40/0、wp5 105/0、wp6_fallback 148/0、wp6_5 96/0、wp7 43/0、**wp8_aliveness 155/0**、wp9a_art 57/0、**data_separation 55/0**、s0_partner_behavior 42/0、wp9_batch1 54/0、wp9_batch2 78/0、**wp9_batch3 79/0**、s0_no_memory_gate 5/0、map1_profile 48/0、map1_camera 22/0、map1_click_align 14/0、map1_walk 32/0、map1_spawn 29/0、map1_threat 15/0。`qa/failures/` 未被改写。
- 白名单复扫：`scan_hardcode.py project/godot` → files 41→**42**、hits 1184→**1201**；entries 899→**915**（+16 ui：`ui/chat_input_ui.gd`；fallback_pool 3 条符号 `_on_request_submitted()`→`ack_chat()` class engine 不变）；unreg 0 / stale 0（`whitelist_reconcile.json`、`rescan_after.json`）；`build_data_sep_whitelist.py` FILE_CLASS 增 `ui/chat_input_ui.gd` 一行。
- 门禁目录：`project/qa/gates/S0_D13a_20261223/`（README + chat_input_test/ + regress/ + rescan_after.json + whitelist_reconcile.json；重打包证据随后落 `repack/`，见 §6 / WP10 回执追加段）。旧 gate 未动。

## 5. 不做 / 说明
- STT 归 S3，本轮不做；不进 S0 十条、不新增 S0-11。
- 未改 `pool_sentences` / `framework_log` 11 字段结构 / MAP1 `map_v1` / S0 玩法数值；未动根 `build/ashland.exe`、`project/build/stage_S0/.gitkeep`。
- 已知边界：`say_player` 在 `enabled==false` 或日预算耗尽时返回 0 且不走 ack（预算门原样：走 `_gate_pool_fallback`）；聊天 ack 的 `input_ack_log` 不计入 F-09 `reactions` 列表（`map1_dryrun._summarize_acks` 口径原样）；聊天窗不开时 Enter 无任何行为变化（`try_toggle` 只在开窗态被 LineEdit 消费）。

## 6. WP10 重打包（`project/build/stage_S0/`，含 ChatInputUi）
- 重打：`pwsh project/qa/tools/build_stage_s0.ps1`（全量导出 + 组装）→ **741 文件（含 `build_info.json`）/ 1,353,482,751 B ≈ 1290.8 MB**，`build_info.json::git_head=05ab94c`。
- `sha256_manifest.txt` 7 项：`ashland.pck` 新哈希 **`bf1ad55bc6806aa1f1f2945c863e0c595952f771b8ba8b052974807458991415`**（20852572 B，pck 内含 `ChatInputUi`）；`ashland.exe 582330ed…f1f9eb` 与其余 5 项不变（`bridge/proc_manager.py 0799b5d1…6733566`、`config/model_providers.json fba22879…ff534`、`python/python.exe d718435b…c7a000`、`runtime/llama-server.exe c2e2e386…3a009`、`runtime/models/qwen2.5-1.5b-q4_k_m.gguf 6a1a2eb6…e9407e`）；包内 config 无 key、14 模型表仍空。
- 验收实跑（证据 `project/qa/gates/S0_D13a_20261223/repack/`，README 同目录）：
  - `wp10_pack_test` **PASS 35 / FAIL 0**；
  - 冷启动×5 + 进程清理（正常退出×3 + 强杀×3）**全 PASS**：窗口 1580–4249 ms、可操作 3513–7247 ms、llm_ready 8448–13982 ms、hang 0、6/6 次 `residual(llama/python/ashland)=0/0/0`、`llama.pid` 已删、端口释放；
  - 新档首夜×3（`map1_survive3 --runs=1 --map-profile=map_v1 --timescale=4`）**3/3 survived=true、steps_ok=true**（hp=100.0 / temp=35.90 / day_index=2 / game_t≈483.4 / wall≈124.5 s）；
  - `boot1_fw.jsonl` 仍见旧已知缺陷（首次 `model_call` R_TIMEOUT 4500 ms → fallback 1 条；llm_ready 13.98 s），其后正常。
- 细节与对照表见 `handoff/s0_dev_receipt_WP10.md` 追加段 §11；重打包 commit 为「WP10 repack」独立 commit（tag `s0-d13a` 仍指 D13a 代码 commit `05ab94c`）。

—— 工程执行代理（o_000bZHWiXH6），2026-12-23