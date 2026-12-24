# 密钥登记（只记来源与规则，**绝不记值**）

> 2026-12-24 整理：**key 文件已移出档案室/工作区** → `C:\Users\86182\Desktop\API key 别乱复制.txt`（host 维护）。
> 值只在该文件与本机 `user://model_provider.json`；本文件不存密钥。

## 现有（2026-12-24）

| 提供方 | 来源文件 | 备注 |
| --- | --- | --- |
| 火山方舟（Ark） | `C:\Users\86182\Desktop\API key 别乱复制.txt` | 12 个已开通模型，各 500,000 免费额度；S0 实机用过 |
| DeepSeek | 同上 | 备用 |
| **智谱 GLM-5.3** | 同上（2026-12-24 新增） | **500 万免费额度；host 指定后续调试用** |
| API key ID | 同上 | 仅作对账 |

## 规则（硬）

1. 密钥**不进**：git 仓库、`project/config/**`、测试证据、日志、回执、截图、聊天消息、**智谱工作区**。
2. 只写 `user://model_provider.json`（游戏内 `[模型配置]` 输入框粘贴）；测试用假 key（`sk-FAKE-…`）。
3. 引用密钥用**路径**不复制值；要贴屏先打码。
4. 代码/配置里不得出现 key 字段；构建脚本跑 `sk-` 扫描门禁。

## 待办（下一轮）

- **接入智谱 GLM-5.3 provider**：`project/config/model_providers.json` 增 `zhipu`（智谱开放平台 v4 base_url、path `/chat/completions`、requires_key true、timeout、body_extras 按智谱实际支持），`ModelConfigUi` 下拉自动出现；**model id 用 host 给的实际名**；Key 走 `user://`。
- 之后调试默认用智谱免费额度，Ark 备用；`seed`/`response_format`/`cache_prompt` 兼容按智谱实际配。