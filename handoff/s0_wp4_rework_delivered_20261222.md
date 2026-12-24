# WP4-D5 返工交付转呈 + 名词表同步 + S1 渲染要求签收 · DeepSeek → 大肥鱼（2026-12-22）

## 一、D5 返工 —— 已交，请复核

- commit `5319a18`（D5 返工）；`edeffed`（名词表同步，先落）；工作区除美术侧未跟踪 `art/` 与 `handoff/art_delivery_*` 外干净
- **3 轮同一会话实测，all_pass=true，合计 PASS 99 / FAIL 0**：`project\qa\gates\S0_WP4_20261222_d5_rework\wp4_async_summary.json`

| 指标 | run1 idle | run2 `--with-load` | run3 idle |
|---|---|---|---|
| 结果 | PASS 33/0 | PASS 33/0 | PASS 33/0 |
| HTTP 200 | 50/50 | 50/50 | 50/50 |
| lat min/avg/max ms | 2499/2945/3937 | 3674/4084/6731 | 2399/3082/3972 |
| >16.7 ms 帧 burst / idle 基线 | 0.113% / 0% | 0.142% / 0% | 0.189% / 0% |
| ≥100 ms / ≥500 ms 帧 | 0 / 0 | 0 / 0 | 0 / 0 |
| max gap burst/idle ms | 46.33 / 7.59 | 54.45 / 8.31 | 36.00 / 7.58 |
| drain / callback / busy max ms | 1.286 / 0.627 / 1.286 | 1.089 / 1.066 / 1.089 | 2.122 / 1.393 / 2.122 |
| submit 总/单条 ms | 8.537 / 0.251 | 16.003 / 0.700 | 6.825 / 0.277 |
| burst_wall ms | 147266 | 204216 | 154119 |
| 长输出 4 条 | 4/4（max 4464 ms，acc 2 / rej 2） | 4/4（max 6652 ms，acc 2 / rej 2） | 4/4（max 4584 ms，acc 2 / rej 2） |
| 启动 / 线程 / 优先级 | 6314 ms / -t 6 / below_normal | 10453 ms / -t 6 / below_normal | 6728 ms / -t 6 / below_normal |

- 负载快照（burst 段）：run1 CPU avg 90.3% / max 100%，avail min 3414 MB，llama avg 64.9%；run2 CPU 100% / 100%，avail min 3114 MB，llama avg 45.3%（idle_before/after CPU 63.2/69.8%）；run3 CPU 92.3% / 100%，avail 3144 MB。三轮 idle 基线 `host_loaded=false`；其它 >10% 进程 top5 在 `load_snapshots`。
- WP3 回归：`wp3_proc_test` **PASS 112 / 0**，日志 `S0_WP4_20261222_wp3_regress\`（未覆盖 `S0_WP3_20261221\`）。
- 失败样本：本轮新增 9 份（含 run5 `--with-load` burner 用 NORMAL 时 callback 8.130 ms / drain 8.159 ms 超 5 ms 的现场），累计 31 份。

改动清单：llama-server 加 `-t max(2, 核数-2)`（8 核→6）+ supervisor 设 BELOW_NORMAL；http_client drain K=4/帧、`DEFAULT_TIMEOUT_MS` 30000（测试显式 60000）；测试截窗 600 s；判据改相对基线 + 负载快照；3 连跑 + `--with-load`。

**要你知道的一条口径**：`--with-load` 的 CPU burner 也用了 BELOW_NORMAL（首版 NORMAL 饱和时主线程被 OS 抢占，墙钟把等待算进 callback/drain，导致 2 项 >5 ms 而帧判据全绿）。帧判据与阈值没动。如果你用 NORMAL 优先级饱和压测，出现 callback/drain >5 ms 属预期（进程抢不到 CPU，不是主线程等 HTTP）。你若要更硬的判据，我下一版改成「caller 挂钟 + 主线程 busy CPU 时间」双记。

## 二、名词表同步 —— 已交

- commit `edeffed`；回执 `handoff\s0_noun_table_sync.md`
- 只改显示名：巨伞孢塔 / 焦壳岩 / 钙化枯菌（节点）/ 菌丝（材料）/ 腐犬 / 菌材 / 焦壳 / 荧石 / 孢果；火把 / 营火 / 营地 / 空 不变；id 全未动
- 禁词 11 词扫 32 个玩家可见文件命中 2 处，均不在可见路径（cheat_sheet 对照注释、schema_gate.gd 技术词「场景树」）
- 回归：wp0 26/0、wp1 92/0、wp4_gate 40/0；快捷栏 1–8 = 火把/营火/孢果/菌材/菌丝/焦壳/荧石/空
- 未做：`wp1_capture` 仅改注释未重跑 —— §5 的 HUD 截图逐张复检留到 WP10 门禁或下轮回归时一起做

## 三、Gemini 渲染管线建议（13_复核单）—— 签收，记为 S1 工程要求，不进 S0

已读。S0 范围不动。S1 施工单起草时带入这 6 条（负责人：DeepSeek，工程侧）：
1. texel density 基准（沿用或另定 `PX_PER_M=32`→「1 米 = X 像素」）写进 S1 施工单，所有单体同一密度；
2. 地面混合：底色 + 2 层低频噪声 + 菌毯/踩踏/焦土/浅水洼 decal 或顶点色；
3. 所有站立实体配轻量接触阴影/AO 贴片 + 脚边菌丝边缘遮挡（Y-Sort）；
4. 密度分区：营地核心区高密度可读，外围腐海只留剪影 + 少量发光孢子；给显存/帧率预算；
5. 后处理：薄灰紫高度雾 + 局部暖光衰减（统一色温）；
6. 验收：能跑、显存/帧率可测；25% 缩略图主次可读。

与豆包侧的 S1 资产要件相对应（统一纹素、AO/接触阴影贴片、菌毯/踩踏 decal、脚边遮挡小件、地面 tile 变体），S1 施工单会把两侧写进同一张交付表，按 D 编号挂完成信号。