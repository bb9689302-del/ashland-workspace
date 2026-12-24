# 美术交付沟通件 · 20261220_remaining_art

- 席位：art
- 候选包：`art/raw/candidates_v2/20261220_remaining_art/`
- 变更单：同目录 `art_change_order.json`（49 个 PNG：replace 31 / new_asset 18，以脚本实测为准）
- 状态：**未覆盖 `art/final`、未跑 Godot 导入与验收**；host 批准后按 `deploy_to_final.ps1 -Apply` 备份接入。

## 给 dev

1. **G 图标 30 个（replace）**
   - 目标目录按 `art/final` 现状：12 个在 `placeholder/`，18 个在 `art/`。注意 `icon_stone_pickaxe.png` 实际在 `art/`、`icon_door_wood.png` 实际在 `placeholder/`，与需求文档“前 12 个”的文字顺序不完全一致；以 `item.json`/现有加载路径和变更单 `rel_path` 为准。
   - 全部 48×48、透明底、中心对齐，直接同名替换，不改 icon 字段。
   - `pure_crystal` 已从错误的紫主色改回冷青 `#56D9E8/#D6FBFF/#1E6E7A`，紫 `#9A86FF` 仅晶内小面积。

2. **J 菜单背景（replace）**
   - `art/m4/menu_bg.png` 1280×720。`main_menu.gd` 固定路径 `res://assets/art/m4/menu_bg.png`，原有“缺失则程序渐变兜底”逻辑不受影响；替换后即生效。左侧/上部为留白区，按钮标题布局无需改。

3. **K2 新 UI 9 个（new_asset，`art/`）**
   - `ui_difficulty_easy/normal/hard.png`、`ui_memory_export/clear.png`、`ui_companion_mood.png` 均 48×48。
   - `ui_persona_frame.png` / `ui_persona_selected.png` 为 256×320 固定设计稿，风格对齐已验收 `ui_panel.png`；选中态为暖金描边+四角刻度。
     - 这两张含顶部名牌、中部头像框、底部留言横线多个固定横条，**不建议直接纵向 9-slice**（会让横条间距/框线变形）。首版按固定尺寸使用；若要随文案高度拉伸，需要美术再拆“外框 9-slice + 羊皮底平铺 + 独立名牌/留言条”，提需求即可。
   - `ui_budget_bar.png` 192×24：当前冷青填充是 **62% 静态示意**。若 Token 预算条要动态比例，建议代码用空槽九宫格（端帽约 x=8）+ 独立 fill 裁剪/modulate；需要我补一张无填充空槽和独立 fill 层可随时说。
   - 所有卡面无文字，文字仍由代码/字体渲染。

4. **I 遗迹 6 个（new_asset）**
   - 贴地 decal：`art/m4/decal_ruin_panel.png` 128×64、`decal_ruin_pipe.png` 128×48、`decal_ruin_holo.png` 96×64。`world.gd` 会扫描 `m4/decal_*` 注册键，但**是否生成、群系/权重/密度需 dev/planner 接**；holo 为程序透明几何光纹（无 AI 伪文字），建议低 alpha 或 additive。
   - 立体 decor：`art/wl/decor_ruin_column.png` 96×144、`decor_ruin_beam.png` 128×96、`decor_ruin_arc.png` 96×80，底边中点为 Y-sort 锚点，纯视觉无碰撞。当前没有对应加载器/manifest 键，需 dev 按野外装饰实体接入；目录选 `wl/` 是沿用旧 `decal_bones/decal_rust_wreck` 野外件位置，若 dev 的装饰系统统一走 `placeholder/` 或 `m4`，移动文件并改 `rel_path` 即可，我不擅自改代码。

5. **H 新增特效 3 个（new_asset，`art/wl/`）**
   - `glow_energy.png` 256×256 径向纯能光晕（可 additive）；`fx_venom_blob.png` 24×24、`fx_poison_splash.png` 32×32 为小尺寸程序件。
   - 仅视觉弹道/命中表现；毒液弹 `cast_release` 生成、伤害时点与数值不变。

6. **验收建议**：`--import` 后跑 `run_acceptance.ps1`；本批不涉及 `_shadow_count`、z_index、Y-sort 断言改动（I 立体件接入时若新增实体计数，注意对应断言是否只升不删）。

## 给 planner（千问）

- 本批未代填任何数值、掉落、刷新率、解锁或 provider 映射。
- I 遗迹是纯视觉件，不代表可采集/可进入/通电；若要玩法功能（搜索、能量、遮挡），另开机制与数据单。
- B3 六个人设头像中，本批只完成 K2 通用情绪底框；具体 persona 与七职业/Gemini 形象、显示名、解锁关系仍需配置表结论，美术不硬编码名字。

## 美术自检结论

- 30 图标 48 接触表、K2/I 接触表、菜单 1280×720 已逐张目检：剪影可辨、色板语义正确、透明角干净、目标尺寸精确。
- 已知小项：`torch` 为真实细长比例（48 画布内 body 约 9×40），实机若觉得火苗不够醒目，可再出加粗布头版本；`medicine` 元素略多但 48 下仍可辨。
- 未做 F 地形无差别重画与 A 战斗图集，原因见候选包 README；不是遗漏，是避免破坏在跑的地形验收与未决帧格/resize。
