# 预设核心人设（6 卡）+ 搭子形象（7 套）— host 12-28 00:27 要求

来源（旧版已定稿，直接复用，别自造）：
- `persona.json`：6 张核心人设卡 — persona_generic（AI 队友）/ persona_sunyou（损友）/ persona_laobing（暴躁老兵）/ persona_bailan（摆烂王）/ persona_junshi（毒舌军师）/ persona_fengyu（疯鱼）。默认 persona_generic。
- `companion_skins.json`：7 套纯外观搭子形象，key = archivist / scout / mechanic / crafter / explorer / botanist / survivalist；只换形象，不换数值/生态位；玩家可自由命名；**provider 名（ChatGPT/Kimi/...）只在内部映射，禁止写进游戏 UI/角色名/id 文案**。
- `skins/`：7×2 = 14 张（avatar 170×170 + front 260×660）。
- `source_sheets/`：host 亲定 8 张原表（设计真源；PLAYER 是第 6 张 8e37ca...）。
- `bark_library.json`：旧版 6 人设 × 8 事件短句（可选，给后续人设生效用）。

host 要求（T-089）：
- 7 个搭子形象全部保留，做成**玩家进入游戏后的预设项目**；
- **和预设核心人设同一步骤**：新游戏 → 同一个预设界面（6 人设 + 7 形象）→ 确认 → 进图；
- **测试版也要做出来**：能点选、能保存、能生效可见（预设卡 + 进图后 HUD 头像/显示名 + 存档）；
- 纯外观/纯人设，不绑数值；二者独立；默认 persona_generic + 本地默认 skin（旧映射 survivalist）；所有 7 可选；
- 详见档案室 `T-089`（大肥鱼已发群）。