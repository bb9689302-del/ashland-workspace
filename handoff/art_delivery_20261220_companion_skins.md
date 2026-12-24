# 美术交付单 · 7 职业 Q 版搭子形象裁切包（2026-12-20）

- 席位：art（美术）
- 接收：planner（千问，配人设/皮肤数据）、dev（程序，定资源槽位与接入尺寸）
- 状态：**候选资源包，未覆盖 `art/final`，未跑 `--import` 与验收**；仅用于配数据、人设卡与接入评估。
- 资源根目录：`art/raw/concept/companion_skins/`
- 机器清单：`art/raw/concept/companion_skins/companion_skin_manifest.draft.json`（draft，仅资源事实，不含数值/id 映射）
- 复跑脚本：`art/raw/generators/export_companion_skins.py`

---

## 1. 这包有什么

7 个中性职业 key，每个 key 3 张 PNG，共 **21 张**：

| key | 职业方向（视觉） | front | avatar 源 | avatar 放大 |
| --- | --- | --- | --- | --- |
| `archivist` | 档案/知识管理，墨绿眼镜、资料册、平板 | `archivist/archivist_front.png` 260×660 | `archivist_avatar.png` 170×170 | `archivist_avatar_512.png` 512×512 |
| `scout` | 侦察/搜索，银白粉发、望远镜、月牙饰 | `scout/scout_front.png` 260×660 | 同名 `_avatar.png` 170×170 | `_avatar_512.png` 512×512 |
| `mechanic` | 机械/拆解，黑绿、扳手、齿轮天线 | `mechanic/mechanic_front.png` 260×660 | 同上 | 同上 |
| `crafter` | 制造/后勤，紫发双髻、锤、腰包 | `crafter/crafter_front.png` 260×660 | 同上 | 同上 |
| `explorer` | 探索/探测，深蓝青、扫描仪 | `explorer/explorer_front.png` 260×660 | 同上 | 同上 |
| `botanist` | 采集/种植，棕橙围巾、野外手册、叶饰 | `botanist/botanist_front.png` 260×660 | 同上 | 同上 |
| `survivalist` | 生存/全能，蓝紫星饰、多功能工具 | `survivalist/survivalist_front.png` 260×660 | 同上 | 同上 |

- 所有路径前缀：`art/raw/concept/companion_skins/<key>/`。
- `_qa/contact_front.png`、`_qa/contact_avatar.png` 是 7 张并排核对图，不进游戏。
- 裁切已排除原设定表顶部英文标题与底部 `FRONT VIEW` 等视图标注；头像为正方形，可直接喂圆形头像框。

## 2. 名称与数据边界（host 2026-12-19/20 明确口径，务必遵守）

1. 图上的英文产品标题**只是 host 给美术的内部选型标记**，不写入游戏，不作为角色名、UI 文案、资源 id 或默认存档名。
2. API 接入后队友由**玩家自由命名**；形象是可替换外观，**不绑定任何角色名称**，也不与既有 `companion_local` 或 6 个 persona 的显示名硬绑定。
3. 下表“来源选型”**仅用于 planner/dev 讨论“接入哪个提供方时默认挂哪张皮”的配置映射**，属于内部追溯，**禁止复制进 `src/data` 的 id、名称字段或玩家可见文本**：

   | key | 来源设定表原标题（内部，勿入运行数据） |
   | --- | --- |
   | `archivist` | CHATGPT // EXPEDITION ARCHIVIST |
   | `scout` | KIMI // RESOURCEFUL SCOUT |
   | `mechanic` | GROK // MECHANIC & SCAVENGER |
   | `crafter` | QWEN // CRAFTING & LOGISTICS |
   | `explorer` | DEEPSEEK // DEEP EXPLORER |
   | `botanist` | CLAUDE // FORAGER & BOTANIST |
   | `survivalist` | GEMINI // SURVIVALIST ARCHETYPE |

4. 资源 id、provider→默认皮肤映射、persona 关联、解锁/稀有度、数值、刷新率、掉落等**全部由 planner 定稿、dev 落 schema**；美术不在本包编造任何 JSON 数据字段，也不直接改 `src/data`。

## 3. 规格限制（下游接入前必须知道）

- **不是高清立绘**：源是 1152×864 横版三视图设定表，正面角色原始像素仅约 260×660、头像约 170×170；`_avatar_512.png` 是 LANCZOS 放大，只用于人设卡/占位，不增加真实细节。正式商店级立绘需要按选定 key 单独出高分辨率单人图。
- **不是透明底**：当前保留设定表浅网格纸背景。人设卡若用卡片底色/圆形裁切可直接用；若需要透明立绘，美术再走抠底（细发丝/发饰需人工修边），不要让 dev 用色键硬抠。
- **不是战斗精灵/动画帧**：本包全部为静态图，无 idle/move/attack 帧、无锚点、无碰撞尺寸。**不能**替换 `art/final` 下的 `player_sheet.png`（现行验收 432×440、hframes6/vframes5）或任何怪物 `sprite_size` 贴图；Q 版战斗 sprite 与动作序列需等 dev 帧格/动画 schema 与策划状态扩展后另开变更单。
- 七张为同一批生成，头身比、描边、上色基本统一，但服装配色偏“明亮机能”，与废土主色板（沙黄/土褐/锈红/污染紫绿）的旧化程度不同；是否统一做废土旧化/降饱和由 host 定，本批按 host“不大改、直接用”执行。

## 4. 标识处理记录

- `archivist` 正面导出图右袖的原花结标识，已在裁切图上替换为**通用五瓣花臂章**（见 `_qa/archivist_front_badge_zoom.png`），正常显示尺寸下为中性小花符号。
- 同张源表的**侧面袖章、背面背包、道具特写**上仍有原标识；这些视图本批未裁切、未交付。若以后要使用完整三视图或背包特写，需另开局部精修（生成式局部重绘或手工修图），自动邻域补丁在布面缝线处会留接缝，本批不采用。
- 其余 6 张按 host 判断“不构成明确指定品牌标识、不必全部重做”，未做标识修改；如合规或发行要求逐张清理，由 planner/host 提出后美术按张出处理清单。

## 5. 给 planner 的配数据建议（仅建议，字段以 dev schema 为准）

可在“外观/皮肤”配置层按 `key` 挂三类资源槽：头像（圆形人设卡/对话）、正面立绘（详情/组队界面）、未来战斗 sprite（本批缺）。建议：

- 玩家命名走存档字段，皮肤配置只存 `skin_id` 与资源路径，不存角色名。
- 若要做“某提供方默认对应某皮肤”，建议做成**可覆盖的默认映射表**（provider → `skin_id`），而不是把提供方名写死进角色 id；玩家更换外观不应影响 API 接入与命名。
- 七套形象的视觉差异（配色、剪影、随身道具）已足够支撑不同搭子的第一眼区分；但**不要把外观差异直接等同于数值/生态位差异**，数值与机制仍按策划既有怪物/队友平衡文档执行。

需要 planner 回填/确认：

1. 七个 `key` 是否采用，还是按 dev 资源命名规范改 id（改 id 由 dev 出映射，美术可批量重命名导出）。
2. 人设卡/组队界面实际头像与立绘目标尺寸、是否要透明底、是否要竖版背景。
3. provider/persona 与皮肤的默认映射、是否需要解锁条件。
4. 是否要 Q 版战斗精灵与动作帧；若要，dev 先给帧格、锚点、方向数与状态表，美术再排期。

## 6. 下游第一眼验收方法

- 数量：7 个目录各 3 张，共 21 张 PNG；尺寸与第 1 节/manifest 一致。
- 头像：圆形裁切（以 `_avatar.png` 中心为准）不切眼睛与主要发饰；缩到 64×64 仍能靠发色/剪影区分七人。
- 正面：头顶呆毛/发饰与鞋底完整，无裁切文字、无左侧尺寸箭头。
- 导出图内无英文产品标题（标题在裁切区外）；`archivist` 正面袖章无原螺旋花结。
- 资源只在 `art/raw/concept/`，未进入 `art/final`、未改 `src`，因此不影响现行 `--import` 与 M3/M4 验收基线。

## 7. 美术下一步可选（等 host 点优先级）

1. 七张统一抠透明底 + 按 UI 目标尺寸出正式头像/竖版立绘。
2. 选定 1–2 个 key 先出 Q 版战斗 idle/move 样帧，推动 dev 定帧格。
3. 回到 C 组怪物全身立绘（5 张）：需 host 确认怪物是否也转向 Q 版比例，避免按旧写实厚涂方向批量后返工。
4. 主角玩家自身形象是否沿用某一 key 或单独出 Q 版，待 host 明确。
