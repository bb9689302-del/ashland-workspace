# M5-B 增补 · 本地 1.5B 转向（守火人计划 Project Hearth-Keeper）

> 出具：策划·阿策｜2026-12-20｜依据：host 桌面《本地1.5B游戏AI伴侣数字工程落地项目稿 (1).md》（2026-12-20 20:21）
> 地位：本增补与 `ai_m5b_spec.md` 冲突处**以本增补为准**（云优先→本地优先）；未冲突处（人设卡入口/四层提示词骨架/记忆三层/离线降级/架构硬约束）沿用原契约。
> 红线不变：禁止硬编码具名人设（蓝图示例名"Gemini"只作示例，身份仍由人设卡入口提供，新增具名卡需 host 批）；AI 完整自主决策、玩家指令只作建议；scripts/ai/ 禁 SaveSystem/FileAccess。

## 0. 转向裁决
1. **默认本地 1.5B**（Qwen2.5-1.5B-Instruct Q4_K_M，~1.1GB），0 Token 成本；**BYOK 云 API 保留为设置页可选升级**（蓝图 §7.3），两路共用同一 JSON 决策协议与 LlmDecisionSource 接口，dev 的 ByokBridge（B1）不废、降为云路径。
2. 快慢双系统映射到现有代码：**肌肉层=M2 本地行为树+宏脚本库（0ms）**；慢系统=本地推理中间件（开发期 Ollama REST，打包期嵌入 llama-server）。模型只输出枚举宏/已验证宏脚本，禁直连底层。
3. 脆弱感保留：AI 会受伤/掉饥饿，禁无敌禁一击必杀；瞬移救场是位移特权不是战斗特权。

## 1. 运行时参数（采纳蓝图 §5.1，落 ai_config.json `local_inference`）
temperature 0.65 / top_p 0.90 / repeat_penalty 1.15 / max_tokens 128 / num_ctx 1024；**单次 Prompt ≤300 tokens**；并发 1、队列 latest_wins（新输入丢弃旧排队）；显存<1.5GB 自动纯 CPU AVX2 回退；进程静默拉起、退出 SIGTERM；全程异步禁主线程同步等待。

## 2. 紧凑协议 v3（local profile，1.5B 专用）
- 输入（游戏底层拼接，蓝图 §4.2）：`day/time/hp_pct/hunger_pct/near_enemy/dist_to_player/last_action_result/player_msg` + `persona_digest≤60字` + `memory_digest≤200字`（RulesMemory.prompt_digest 硬截断，存储层 6000 字预算不变）。
- 输出：`{reply≤25字, action∈7宏枚举, mood∈neutral/happy/scared/angry/sleepy}`。
- 宏↔白名单映射（RulesCompanion.MACRO_MAP）：FOLLOW→follow / GATHER_WOOD→gather(tree) / GATHER_ORE→gather(iron_ore) / FIGHT→attack / FLEE→retreat / WARP_TO_PLAYER→warp(新) / CHAT→talk。云 BYOK 仍可用全 15 动作；本地校验器只收 7 宏。
- **warp 新动作规则**（ai_config `warp`，RulesCompanion 纯函数已锚定断言）：CD 3s；触发=距离≥8 格 或 玩家血≤30%；落点=玩家身后 1 格（逆 facing）；粒子走 energy_cyan 纯能跃迁语义；**不禁无敌**、状态照常消耗。warp 入白名单+校验器+断言升级由 dev 变更单同批合入（本批策划不动 whitelist，保基线绿）。

## 3. 熔断与兜底（蓝图 §6，策划口径）
- JSON 失败：正则提取→仍败则纯气泡聊天+身体强制 FOLLOW（json_fallback=chat_follow）。
- 死循环：连续 5s 坐标/背包无增益→强制打断+注入报错状态迫切换（no_gain_timeout_sec=5）。
- 并发鬼畜：latest_wins + WARP 3s CD。
- 0.01s 缓冲反馈：发送第 1 帧冒"思考中"气泡+转头看玩家（代码演出，掩盖 ~500ms 推理）。

## 4. 记忆与账本对齐
- `framework_log.json`（天数/坐标/死亡/库存确定性账本）= dev 持久化；与我的 memory.ledger（跨局关系）分离互补。
- 日切钩子：睡觉/下线结算触发 RulesMemory.day_summary **本地模板默认 0 Token**；BYOK 模式可选模型日记。名场面/关系/人设核心永不丢红线不变。
- mood 字段驱动立绘表情（见 §6 美术新增）。

## 5. 预算语义修订
本地模式 Token 成本=0，原 budget 三档（saver/standard/berserk）与 budget_tokens 200000 **仅约束 BYOK 云模式**；本地模式算力护栏=并发 1/队列覆写/CPU 回退/显存探测。ai_config `budget` 节语义按此解释，dev 校验器同步。

## 6. 里程碑修订提案（待 host 排期）
M5-B B1（云桥）已交付保留；新增本地轨 L1–L5 对应蓝图五阶段：
- L1 链路：Ollama+异步 HTTP+紧凑协议闭环；验收 50 连话帧率波动<5%、均延<800ms（目标<500ms）。
- L2 宏库+账本+日切：6 宏+framework_log+睡觉钩子；验收"砍点木头"自主 30s 伐木期间 0 推理。
- L3 LoRA：1500–2000 样本（60% 生存对话+JSON / 25% 危机拟人 / 15% 拌嘴整活），Unsloth r16/alpha32/lr2e-4/3epochs；验收 JSON 合法率>98%。**样本由策划出模板与配比规格（persona+bark_library 衍生），host 审样后训练**。
- L4 嵌入打包：LoRA merge→GGUF Q4_K_M ~1.1GB→llama-server 随游戏启停。
- L5 压测：4h 挂机显存稳定+20 次恶意输入 0 崩溃。
顺序提案：L1→L2 与 M5-A 美术并行→L3→L4→L5；净化装置/局域网仍排其后（暂定可推翻）。

## 7. 美术新增（已同步 art_requirements_v1.md）
- B4 mood 表情集：Q 版大头立绘 5 表情（neutral/happy/scared/angry/sleepy）512×512，蓝图 §7.2 指定 Q 版大头（与半写实世界资产分层，仅 UI 表情用）。
- H 组 fx_gather_ring.png 96×96 采集进度环底（试玩笔记建议：按住采集无进度反馈）。
- 思考中气泡/转头演出=代码，无需贴图。

## 8. 验收增量（只升不删）
本地桥接断言：JSON 兜底降级、latest_wins、warp CD/触发/落点、digest≤200 字、reply≤25 字、mood 枚举、CPU 回退探测、进程生命周期；rules 自测已含摘要/瞬移/宏映射（实测 PASS 72/FAIL 0）。

## 9. 待 host 拍板
① 蓝图示例名"Gemini"是否立为正式人设卡（默认不立，沿用通用卡+5 卡）；② LoRA 训练机（需 8G+ 显存，用户本机配置待确认）；③ L1–L5 与 M5-A/净化/局域网排期；④ warp 入白名单变更单批准。