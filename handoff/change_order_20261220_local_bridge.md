# 变更单 · 本地 1.5B 桥接与 warp 动作接入（策划 → 程序）

> 提出：策划·阿策｜2026-12-20｜依据：contracts/ai_m5b_local_addendum.md（守火人计划转向）
> 隔离：策划本批已写 ai_config.json 新增节（local_inference/compact/warp，Config 未知键忽略、基线不受影响）+ rules_companion.gd + rules_memory.prompt_digest + 自测扩展（实测 PASS 72/FAIL 0）；桥接/校验器/白名单/持久化/断言由 dev 代改，全量 PASS 才合入。

## 1. 请 dev 实施（L1/L2 最小集）
1. **LocalBridge provider**：Ollama REST（http://127.0.0.1:11434/api/generate，开发期）→ llama-server（打包期）；复用 LlmDecisionSource 接口与 ByokBridge 信号体系；设置页 local/byok 下拉（byok_switch=true）；采样参数读 ai_config.local_inference.sampling；异步非阻塞、并发 1、latest_wins 队列。
2. **紧凑协议 v3 校验器**：输入 8 字段+persona_digest≤60字+memory_digest≤200字（调 RulesMemory.prompt_digest）；输出 reply≤25字/action∈7宏/mood∈5枚举；宏→白名单经 RulesCompanion.macro_to_action；JSON 兜底正则→chat_follow 降级。
3. **warp 入白名单**：ai_config.whitelist 追加 "warp" + action_schema/校验器/断言同批升级（只升不删）；规则读 ai_config.warp（CD3s/≥8格或血≤30%/身后1格/energy_cyan 粒子/不禁无敌）；RulesCompanion.warp_allowed/warp_destination 已锚定断言。
4. **framework_log.json 持久化**（天数/坐标/死亡/库存）+ 睡觉/下线日切钩子调 RulesMemory.day_summary（本地模板 0 Token）；SaveSystem 扩展槽沿用 memory 节口径。
5. **熔断**：5s 无增益打断+注入报错态；显存<1.5GB CPU 回退探测；进程静默拉起/退出 SIGTERM；0.01s 思考气泡+转头演出。
6. **budget 语义**：三档与 budget_tokens 仅约束 byok 模式；本地模式算力护栏按 addendum §5。
7. 验收：_selftest_rules.gd（72 断言）挂验收步骤；新增本地桥接断言按 addendum §8；L1 验收 50 连话帧率波动<5% 均延<800ms。

## 2. 不变量
scripts/ai/ 禁 SaveSystem/FileAccess 红线不变；ByokBridge B1 三键（retry_backoff 0.5/2.0/4.0）不动；人设卡入口不变（蓝图示例名不硬编码）；M2 行为树肌肉层保留。

## 3. 策划侧待办（L3 前置）
LoRA 样本模板与配比规格（60/25/15，persona+bark_library 衍生）由策划出，host 审样后 dev/训练侧执行；训练机显存待 host 确认。