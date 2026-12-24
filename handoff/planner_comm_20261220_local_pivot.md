# 沟通文档 · 策划批次 2026-12-20（本地 1.5B 转向对齐）

> 按 host 闭幕令：交付附简短沟通文档，沟通内容不入游戏框架。

**给 host**：桌面蓝图《本地1.5B游戏AI伴侣数字工程落地项目稿》已读并落契约增补 `contracts/ai_m5b_local_addendum.md`：本地 Qwen2.5-1.5B 默认、BYOK 保留为可选升级、快慢双系统映射现有行为树+桥接、warp 瞬移救场规则（CD3s/≥8格或血≤30%/身后1格/不禁无敌）、提示词≤300tokens/摘要≤200字、熔断四件套、L1–L5 排期提案。参数已上：ai_config 新增 local_inference/compact/warp 节，RulesCompanion+prompt_digest 纯函数自测 72/0。待你拍板四件：示例名 Gemini 是否立卡、LoRA 训练机、排期、warp 变更单。另：试玩笔记已读，采集进度环补进美术清单，难度三档主菜单实测可用确认。

**给 dev（阿码）**：变更单 `handoff/change_order_20261220_local_bridge.md` 是 L1/L2 最小接入清单；ByokBridge 不废降云路径；warp 入白名单+断言同批升级；framework_log 持久化归你、日切调我的 day_summary。

**给 art（阿绘/豆包）**：清单新增 B4 mood 五表情（蓝图指定 Q 版大头，仅 UI 表情层）+ fx_gather_ring 采集进度环（试玩反馈）；其余批次不变。

**给大肥鱼（试玩）**：笔记收到，physical_keycode 合成键坑已记入验收注意事项（自动化走引擎内派发脚本）；采集进度反馈已立项。