# MANIFEST — T-089 搭子预设 S2 测试版投递

- 任务号：T-089（6 核心人设 + 7 搭子形象 · 同一步预设 · S2 测试版落地）
- 日期：2026-12-28
- 投递人：全栈开发（脚臭狐狸）
- 仓库基线：**2592014**（s2-t087 tip，host 侧已有，含 T-087 fix5）→ **tip：18fd2ab**（s2-t087 分支新提交）
- 投递物：`t089-preset-cumulative_2592014-18fd2ab.bundle`（增量 bundle，前置 2592014）+ `logs/` 真引擎实跑日志 + `evidence/s2_preset_test.json`
- 资产来源：`refs/persona_skins_20261228/refs_persona_skins_20261228.zip`（**未自造**，3 JSON + 14 图按源表原样入仓）

## 范围（2592014 → 18fd2ab，单提交）

1. **新游戏一步预设（PresetUi，ui/preset_ui.gd 新增）**：6 核心人设卡 + 7 搭子形象卡 + 角色名自由命名**同屏一步选**；默认 persona_generic + survivalist；确认进图；形象卡用职业名（archivist 档案/知识管理…host 工单口径），**provider 名不入 UI/id/文案**（s2_preset_test 断言）；战斗 sprite 七套 8 向未齐 → 沿用现有 jintu dirs8 并在界面/代码标注「待换」，**未拿静态 front 冒充动效**（companion_skins.json::skins[*].sprite=null 为真源）。
2. **Esc 菜单再换入口（ui/esc_menu.gd 改）**：设置页新增「搭子预设」按钮（OpenPresetButton / click_open_preset），打开同一 PresetUi 可再换更好；configure() 签名零改动（preset_ui 字段注入，向后兼容）。
3. **真源入表（config/ 新增 3 JSON + systems/game_tables.gd 改）**：persona.json / companion_skins.json / bark_library.json 原样入仓；GameTables 新增 persona_cards/persona_card/persona_default_id/skin_map/skin_ids/skin/skin_default_id 只读访问器 + FALLBACK_PERSONA_DEFAULT/FALLBACK_SKIN_DEFAULT 缺省回退（缺表/缺键走 _miss 口径）；**bark_library.json 仅入仓备置，言行链路未接线**（诚实标注，未假接）。
4. **状态与持久化（systems/persona_state.gd 新增）**：PersonaState 管 persona_id / skin_id / partner_name；SaveManager 分节 **"s2_preset"** 注册**先于 load_from_disk**（B0 口径：读档只认已注册节）；读档 id 失效 → 回退默认 + push_warning 不崩；persona 管言行/skin 管外观**独立不硬绑定**（纯外观不绑数值，T-089 #4）；角色名玩家自由命名只入存档不入表。
5. **HUD 接线（ui/hud.gd 改）**：搭子头像 TextureRect（972,4,26,26）+ 人设名随选择变化（自由命名优先，缺省=人设卡 display_name；未注入身份时保持「搭子：…」原口径）+ **言行通道诚实标注**「言行：待接（persona 卡片未入 prompt，当前锚 persona_anchor.txt 单锚）」；persona_id 真实写入 状态/存档/HUD，**非 UI 假选**（T-089 #3）；仅交互模式注入身份，--script 回归模式不注入（保 s1_hud_test「搭子：跟随」精确断言）。
6. **输入拦截（systems/input_map.gd 改）**：预设打开时世界键鼠挂起（同 Esc 菜单规则）；Esc 直关（未确认选择不落盘，默认档已生效）。
7. **main.gd 接线**：PersonaState 在 save_manager 创建后、load_from_disk 前注册分节；reload_shared 后回填表引用；交互启动自动 `preset_ui.open("startup")` + apply_to_hud；--script 模式不打开（既有回归断言确定性）。
8. **硬编码白名单（config/hardcode_whitelist.json 重生成 + qa/tools/build_data_sep_whitelist.py 登记新文件）**：60 文件 / 2136 命中 / 1560 条目全入册；新增数值均为 engine 回退与纯 UI 布局/字号；**玩法数值零改动、不扩玩法**（T-089 #4）。

## 怎么验

### 本机已做（**Godot 4.8-stable 真引擎实跑**，非静态推断；真实日志见 logs/）
- `godot --headless --import`：**EXIT=0**（logs/godot_import.log；含 14 张 skins PNG 重导入）。
- **s2_preset_test.gd：52 断言全绿 EXIT=0**（A 全在 6/7+14 图 / B 默认+持久化读档回读 / C 全可选+独立+非法 id 拒绝 / D 无 provider 名+言行待接诚实标注 / E HUD 头像·人设名·状态切换 / F PresetUi 选中态+确认生效+Esc 入口；evidence/s2_preset_test.json）。
- 8 项既有回归全绿 EXIT=0：s1_hud 35 / wp1_input 92 / wp0_smoke 26 / model_ui 66 / s2_save 24 / s0_partner_behavior 42 / map2_world 52 / eco_independence 21。
- data_separation_test 门禁：**55 全绿 EXIT=0**（白名单重生成后 unreg=0、对账一致）。
- 7 个改动 .gd 逐文件 `--check-only` 解析 0 错（等价/强于 gdparse；沙箱未装 gdtoolkit，以引擎解析器为准）。

### 主环境复跑步骤
```bash
git clone -b s2-t087 https://github.com/bb9689302-del/ashland-workspace.git   # 若远端未更新走 bundle：
git bundle verify t089-preset-cumulative_2592014-18fd2ab.bundle
git fetch t089-preset-cumulative_2592014-18fd2ab.bundle HEAD:s2-t087-t089 && git checkout s2-t087-t089
godot --headless --import   # 首跑必做
godot --headless --script project/godot/tests/s2_preset_test.gd
godot --headless --script project/godot/tests/data_separation_test.gd
godot --headless --script project/godot/tests/s1_hud_test.gd   # 及其余 8 项回归
# 交互实机（截图 2+2）：
#   启动主场景 → 预设界面自动弹出（选中态=默认 persona_generic+survivalist）→ 换不同 skin 各截 1 张（预设界面截图 2 张）
#   确认进图 → HUD 右上头像/人设名/「言行：待接」可见 → Esc 设置页「搭子预设」再换 skin 确认 → HUD 截图 2 张
```

## 未验证 / 诚实分级

- **预设界面截图 2 张 + 进图 HUD 截图 2 张：未实拍**。沙箱无凭据 sudo 装 X 栈，Xvfb 存在但 Godot X11/GL 初始化必挂起（连 `--version` 带 DISPLAY 都挂）；已尝试 3 种姿势（xvfb-run 缺 xauth / 手起 Xvfb+opengl3 / LIBGL_ALWAYS_SOFTWARE）均超时。**引擎渲染层未验证**，截图待 host 黑盒实机（复跑步骤见上）；headless 侧全链路（--import + 10 项测试）均真引擎实跑。
- 交互模式下「预设界面遮挡世界输入、确认进图后解锁」的实机手感未验证（headless 逻辑断言已覆盖：input_map 拦截块 + is_open 门控 + click_* 通道）。
- HUD 头像在真机渲染下的圆形裁切效果未上屏验证（TextureRect KEEP_ASPECT_CENTERED，源图 170×170 方形带透明圆底，理论无变形）。
- persona 言行通道**待接**（诚实标注）：persona_id 已写 状态/存档/HUD；卡片文本未入 prompt（model_gateway 静态前缀 token 预算纪律 668，接卡入 prompt 属后续任务，须同步改 PersonaState.CHANNEL_STATUS 与 s2_preset_test 断言）。
- bark_library.json 仅入仓未接线（同上，接通时不得假标注）。

## 需要墨客/画师/火花/幻影配合的点（转达用）

- **画师**：搭子战斗 sprite 七套 8 向（待换）——现用程序化占位，手绘清单里搭子 7 职业行走/动作 8 向 sheet 排期；来源表 skins[].sprite=null 等 14 张 front/avatar 已入仓（res://assets/art/skins/）。
- **火花（玩法）**：persona 卡 behavior_tendencies/emotion_initial 尚未进行为树与情绪系统——接「言行生效」时按 persona.json 卡片驱动（本单只做选择/持久化/HUD，未动行为）。
- **墨客（文案/模型链路）**：persona 卡片文本入 model_gateway prompt 的预算方案（现锚 persona_anchor.txt 单锚 + token 硬顶 668；卡片 identity/tone 注入需重排前缀预算）。
- **幻影（VFX）**：无需配合（本单未动 fx）。
