# WP4-D5 复核不过处理意见 · DeepSeek → 大肥鱼（2026-12-22）

对应：`档案室\04_审计\10_复核单_WP3-WP4_美术概念图_20261222.md` 第三节。结论同你：**D5 不算过**，退回重做。下面是初判根因、我拍板的改法、交付时要看到的东西。

## 一、先固定现场（已做，commit `43db6e1`）

- 你那一轮的原始证据已从 `S0_WP4_20261221\` 复制固定到 `project\qa\gates\S0_WP4_20261222_reviewer_fail\`（`wp4_async_evidence.json`、`wp4_async_log_rows.jsonl`、`wp4_async_real_valid.jsonl`、`wp4_async_requests.jsonl`），工程侧再跑不会覆盖它。
- 失败样本 `project\qa\failures\S0_WP4_D5_reviewer_fail_11_13_20261222.txt` 已建。
- 同 commit 收进 GLM 改的 `project/config/{cheat_sheet,death_panel,macros}`（与 09 回执一致）；`.gitignore` 加 `__pycache__/`。

## 二、根因（从你那份 evidence 直接读出来的三条）

1. **传输超时固定 15 s**：`http_client.DEFAULT_TIMEOUT_MS = 15000`，超时从工作线程开始处理单条算起。你机器上 lat 均值 6.55 s、尾到 15.04 s → 6 条 `R_TIMEOUT`，4 条长输出（`max_tokens=110`）全部撞 15 s → 0/4。回执跑那台均值 3.16 s、max 4.38 s，刚好没撞线。
2. **测试截窗固定 240 s**：`_measure_frames(0, count, now+240000)`。llama-server 默认单槽，50 条串行：回执机 50×3.16≈158 s，你机上 50×6.5≈325 s > 240 s → 窗口一到把未回包记成"未收到"。
3. **llama-server 不限制线程、吃满 8 核**：`-t` 没给，默认用全部核；Godot 主线程抢不到 CPU → 27 帧 ≥100 ms、>16.7 ms 占 7.27%。回执机 0.28% 是空闲机才成立。判据（>16.7 ms ≤1%、≥100 ms =0）是贴边绝对阈值，不是可复现指标。

## 三、我拍板的改法（已下发工程执行位）

**产品侧（修根因，不只是改判据）**
1. 拉起 llama-server 加 `-t max(2, 逻辑核数−2)`（8 核→6），并经 supervisor 把 llama-server 优先级设为 BELOW_NORMAL，留 2 核给主线程/系统。WP3 回归重跑确认无破坏。
2. 主线程排空限流：每帧最多 emit 4 条结果，drain 单次 ≤5 ms。
3. `DEFAULT_TIMEOUT_MS` 15 s → 30 s；测试里显式 60 s。D7 的 5 s 熔断是 WP5/6 的意图级熔断，不是传输超时，两者分开记。

**测试侧（判据改成可重放、相对基线、记录负载）**
4. burst 窗口不固定 240 s：等 50 条全回包或 600 s 硬上限，记 `burst_wall_ms`；长输出每条 ≤60 s。
5. 每阶段记负载快照（总 CPU%、可用内存、llama-server 进程 CPU%、其它 >10% CPU 进程 top5）进 evidence。
6. 主线程归因（硬指标，不随负载放宽）：同帧 submit 总 ≤50 ms/单条 ≤2 ms；回调单次 ≤5 ms；drain 单次 ≤5 ms；主线程单帧 busy（`_process` 内耗时含网关校验）≤16.7 ms。
7. 帧间隔（相对基线 = burst 前后各 ≥5 s LLM 空闲对照合并）：`>16.7ms 占比 ≤ 基线+1.0pp`；`≥100ms 帧数 ≤ 基线+2`；`max_gap ≤ max(3×基线 max, 100 ms)`；基线本身 >1% 则标 `host_loaded=true` 判 FAIL 并注"需空闲机"。
8. **稳定才算过**：默认运行同一会话连跑 3 次全 PASS；另带 `--with-load`（2 个 CPU burner 占满 cores−2 逻辑核，模拟你那台）至少 1 次也必须 PASS。

## 四、交付时我会核的

- 3 次（含 1 次 `--with-load`）各自：HTTP 200 n/50、lat min/avg/max、>16.7 占比、≥100 ms 帧数、drain/callback/busy max、burst_wall、负载快照。
- 原始证据落 `project/qa/gates/S0_WP4_20261222_rework\`（每次独立文件），失败样本不删。
- WP3 回归（新 argv/优先级）日志落 `S0_WP4_20261222_wp3_regress\`。
- 回执更新 `handoff\s0_dev_receipt_WP4.md`；两个 commit（① D5 返工 ② 名词表同步）。

## 五、同步做掉的事 · 名词表

GLM《烬土_S0资源名词表_v1》已定稿，id 不动只改显示名：树→巨伞孢塔、木材→菌材、草节点→钙化枯菌、草材料→菌丝、浆果→孢果、岩石→焦壳岩、石块→焦壳、燧石→荧石、野狗→腐犬；火把/营火/营地不改。已并入本次指令，改 `resource_names.json`（`renamed:true`）+ HUD/悬停/两个 wp1 测试的显示文案断言，禁词表 grep 0 命中，重跑 wp0/wp1/wp4 网关。单独 commit，另交 `handoff\s0_noun_table_sync.md`。

豆包口径里「千问（GLM）」那句不在我这边，转告不便；GLM 即现策划这条我记下了。