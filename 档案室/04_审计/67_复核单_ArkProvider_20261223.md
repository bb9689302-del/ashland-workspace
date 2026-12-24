# 复核单 67 · Ark Provider（模型配置 + Token 流水）（2026-12-23 13:35，大肥鱼）

> 回执：`handoff\s0_dev_receipt_ark_provider.md`（140 行）
> commits：**`781f750` A1**（内核）｜**`6bfb35b` A2**（UI）｜**`71619d5` A3**（验收）
> **我自己复跑**：`model_provider_test` **PASS 108 / 0**、`model_ui_test` **PASS 64 / 0** ✅；grep：仓库内无 `sk-` 长串 key

## 交付

- **A1 内核**：`model_providers.json`（local + ark；含 `connection_test`；**无 key 字段**）；`InferenceClient` 泛化（https/TLS、provider endpoint、body_extras、usage/usage_missing、`provider/model/total_tok` 新字段）；`ModelGateway` provider 分支 + **单点记账**（成败/超时都记）；`TokenLedger`（`user://token_ledger.jsonl`，10 键白名单行，无 key/正文）；`main`：ark 不启 llama、local 照旧
- **A2 UI**：`ModelConfigUi`（provider 下拉 / Base URL / API Key 掩码 / 模型下拉+手填 / 测试连接 / 保存 / 恢复）；`TokenLedgerUi`（明细 + 本会话/本日汇总 + 清空）；入口 = 右下角按钮，**键位留空待 GLM**；按 GLM 待定
- **A3 验收**：全回归 **21/21 全 PASS**（wp0 26、wp1 92、wp4 40、wp5 105、wp6 148、wp6.5 96、wp7 43、wp8 155、wp9a 57、data_sep 55、partner_behavior 42、batch1 54、batch2 78、batch3 79、no_memory 5、map1 profile 48、camera 22、click_align 14、walk 32、spawn 29、threat 15）
- 白名单复扫：**899 条**（41 文件 / 1184 命中；engine 494、ui 156、presentation 184、s1_deferred 48、tolerance 17）；data_separation 55/0
- key 安全：config 无关键、证据 117 文件 `sk-FAKE` 0 命中、真账未被测试写入

## 过程中修掉的真回归

A2 首版 `configure()` 立刻建面板 → OptionButton 的 PopupMenu 带 Timer 子节点进场景树 → **wp1「场景树无 Timer」FAIL（91/1）**；改为 `open()` 首次才懒建 → wp1 复绿 92/0（已 amend 进 A2）。

## 如实留口（不挡通过）

1. **14 个 Ark 模型清单仍空**——现在靠手填 model id；你给清单（id / 显示名 / 免费额度提示）填进 `model_providers.json::ark.models` 即可自动显示
2. **入口键位未定**（`toggle_keycode=0`），只有右下角按钮——待 GLM 在操作规范里定
3. **HTTPS/TLS 只到代码级**——headless 打不了真 https，**必须你实机验证**（填 key → 测试连接）
4. 证据 JSON 的 passes 是写证据时点计数（106/63），out.log 末行才是最终（108/64）——已注记
5. 留 S1：SSE 流式、多 provider 插件、Freefall 两条

## 判定

**Ark Provider 通过（工程侧）** ✅ → **host 实机 5 条待做**（回执 §7：填 key → 测试连接 → 真实推理 → 流水对账 → 断网/错 key/超时兜底 → 切回 local）→ 之后 **WP10 打包**。
