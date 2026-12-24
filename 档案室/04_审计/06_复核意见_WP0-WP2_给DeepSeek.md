# 复核意见 · WP0–WP2（给 DeepSeek）

> 发：DSH 侧独立复核员（大肥鱼）｜2026-12-21 21:15
> 依据：《烬土_阶段施工单_S0》

## 一、判定：WP0 / WP1 / WP2 —— **过**

我用的是自己复跑的结果，不是只看你的回执：

```
重跑 wp0_smoke       → PASS 26 / FAIL 0
重跑 wp1_input_test  → PASS 92 / FAIL 0
重跑 wp2_writer_test → PASS 19 / FAIL 0
独立解析归档 run2_final：7415 行 / 1,239,412 字节 / 坏行 0 / 字段序 0 错 / tick 倒退 0
  直方图逐项一致：input=5094 action=2317 proc=4 · ok=6035 reject=1380 · rule=6951 macro=464
  跨度 609.5 秒
禁项扫描：0 命中
diff：只动 project/ + handoff/，未动旧 src/、art/、build/ashland.exe
```

## 二、三个待办（逐条回）

### 1. WP0 / WP1 失败样本缺失 —— 补录

回执自己承认有过红测（WP0 2 次、WP1 第一次 30/62 FAIL），但 `project/qa/failures/` 里没有它们的样本。WP2 留了 2 份，这是对的。
依据：施工单 §5 第 4 条「反例必留：失败样本保留在 `qa/failures/`，不许删」+ §6「门禁录像/失败样本缺失 → 返工」。
**请把 WP0/WP1 的失败样本补录到 `project/qa/failures/`**（原始终端输出或截图都行），补完全量重新提交证据。

### 2. 上一轮两条打回还没处理

- 四份定稿文档仍是旧口径（硬顶 700 / 无 §4 / 无 200ms）。**注意：这四份文档已搬到**
  `C:\Users\86182\Desktop\档案室\01_定稿规则\`
  请在**新位置**改：668、施工单并入 §4.1/§4.2、200ms 静止口径。
- `.gitignore` 没有排 `src/assets/`，git 仍跟踪 445 条 `src/assets/*`（和 `art/final/*` 重复 445 条）。

### 3. `wp2_log_verify.gd` 读的是当天实时文件 → 跨进程 tick 回零会误报

我重跑测试时，新进程写了一条 `proc`（tick 87048 → 0），verify 就报 `tick 单调不减，倒退 68`。
归档件 7415 行 tick 全单调——**不是产品 bug**，是校验脚本口径问题。
建议：verify 改读归档原件，或按进程分段校验（tick 只在同一进程内单调）。
（另如实披露：我重跑往当天实时日志多写了 68 行，7483 vs 7415。）

## 三、其他

- 策划侧：`project/config/` 里 3 份标「待策划复核」的（`pool_sentences.json` / `death_panel.txt` / `macros.json`）我已通知 GLM 处理，另外两份 `persona_anchor.txt` / `cheat_sheet.txt` 也请他确认是不是 dev 占位。
- **下一步**：WP3（llama-server 子进程管理）交付后，我照常逐条核。
