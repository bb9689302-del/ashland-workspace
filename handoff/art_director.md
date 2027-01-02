# 「美术指导」角色交接（art_director）

> 接手美术方向前，先读 `handoff\00_current_state.md` §6（终审结论与遗留项）与本文件。
> 美术口径一律以 `contracts\art_bible.md` 为准；代码侧实现口径以 `contracts\m3_visual_spec.md`、`contracts\m4_playable_spec.md`、`contracts\m4_2_5d_plan.md` 为准。
>
> **【2026-12-19 美术重构 v2 已立项】** 制作人已拍板：转向风格化半写实厚涂、AI 高清源 + 程序精修混合管线；角色动画走方案 A（保留 6×5 帧状态机）；先做 M5-A 垂直切片。开工先读 `handoff/art_rebuild_v2.md`。在 `contracts/` 增补与尺寸/帧格/`sprite_size` 断言变更落地前，本手册的文件名/尺寸/manifest/锚点红线继续有效；不得直接覆盖 `art/final`，替换前先备份并跑回归。

## 1. 美术指导职责

1. **定调**：维护废土美术基调（色板、群系地表、植被岩石、五怪、建筑道具、主角队友、特效贴图），保证不跑偏成方格像素风 / 扁平灰盒 / 绿草松树森林风。
2. **换血**：按里程碑产出或替换素材；新增生成器放 `art\raw\generators\`，成品落 `art\final\`；素材替换必须保持文件名 / 尺寸 / manifest 不变。
3. **终审**：按 `art_bible.md` §7 审查清单与 §8 2.5D 验收标准，对窗口实拍截图逐张复核，给出通过 / 有条件通过 / 不合格结论与返工清单；终审记录写入 `contracts\m4_playable_review_r1.md` 同类文档。

## 2. 美术口径在哪（`contracts\art_bible.md`）

| 章节 | 内容 | 接手后要对照的点 |
|---|---|---|
| §2 废土色板 | hex 色值与用途（沙地/枯林/营地/断崖/危险/污染/绿洲水面等） | 新素材主色不得偏离色板；绿洲水面向 `#6FB8A8` / `#A8D8CC` 靠 |
| §3 视觉设定 | §3.1 地表、§3.2 植被岩石、§3.3 五怪设定（尺寸以 `data\monster.json` `sprite_size` 为准）、§3.4 建筑道具图标、§3.5 主角与队友、§3.6 特效贴图 | 五怪剪影互不混淆；透明底规则（白/灰可被代码 modulate 上色） |
| §6 动画与特效规范 | §6.1 角色图集帧规划（`player_sheet.png` / `companion_sheet.png`，432×440，6 列 × 5 行）、§6.2 动画参数、§6.3 怪物视觉反馈、§6.4 粒子与飘字 | 换图集不得破坏帧格与锚点；M3 兼容回归断言会核尺寸 |
| §7 审查清单 | 第一眼废土感 / 素材质量 / 角色怪物 / 动画特效 / 场景氛围 / 边界复核 | 截图终审逐项打勾 |
| §8 2.5D 验收标准 | §8.1 消除方格拼接感、§8.2 群系过渡与世界边界、§8.3 光照投影与立面厚度、§8.4 纵深氛围、§8.5 兼容回归 | M4 起截图终审的主表；§8.5 要求复核 M3 图集/帧格/怪物尺寸/色板与 `_ART_READY` |

## 3. 素材两条线

### 3.1 生成器线（`art\raw\generators\`，7 个 Pillow 脚本）

> **铁律**：跑任何生成器前，先读该脚本头部文档字符串，确认实际用法、参数（`--check` / `--preview` / `--tilegrid` 等）、输出目录与种子；不要凭本文件记忆传参。
> 每个脚本头部都用 `GEN_DIR / RAW_ROOT / REPO_ROOT / ART_FINAL / PREVIEW_DIR` 常量定位路径，**不要在脚本里写死仓库绝对路径**；新增生成器沿用同一套常量。

| 生成器 | 产出到哪 | 跑法（以脚本头部注释为准） | 备注 |
|---|---|---|---|
| `gen_placeholder_art.py` | `art\final\placeholder\`（M1 占位：地块/物件/建筑/特效/图标/槽位底框） | `python gen_placeholder_art.py`（生成全部 + 自检）；`--check` 仅自检 | 旧灰盒画法；`gen_ui_extra_art.py` 头部明确提醒：**不要跑本脚本覆盖已换的新图** |
| `gen_ui_extra_art.py` | `art\final\art\`（UI 派生：`ui_panel_9s` / `ui_wood_bar` / `ui_card_bg` / `ui_card_sel` / `bar_frame` / `bar_fill` / `stat_badge` / `ghost_ok` / `ghost_bad` / `ui_divider`） | `python gen_ui_extra_art.py` | 只写派生/装饰贴图，不覆盖用户提供的新美术 |
| `gen_m2_art.py` | `art\final\art\`（M2 物品图标等素材） | 默认生成全部 + 自检；`--check` 仅自检；`--preview` 生成并拼接触表到 `screenshots\_art_previews\` | 4× 超采样再 LANCZOS 缩小；固定种子可复现 |
| `gen_wasteland_art.py` | `art\final\art\`（`wl\` 目录新图 + 原地覆盖图，尺寸先读旧图 size） | 默认生成 + 自检；`--check` 仅自检；`--tilegrid` 整屏平铺模拟自检；`--preview` 拼接触表 | M3 废土换血主生成器；禁止平涂圆块/纯色方块/灰盒 |
| `gen_m4_art.py` | `art\final\art\m4\`（9 群系地表 ×3、水面 A/B ×3、断崖三件 ×3、投影 4 种、decals 8 种、`menu_bg.png` 1280×720、`terrain_manifest.json`、`_ART_READY`） | 默认生成 + 自检 + 接触表；`--check` 仅自检（含 M3 69/69 回归）；`--tilegrid` 平铺模拟；`--preview` 拼接触表 | 确定性种子；不改 `.gd/.json/.tscn`，不重生 M3 既有产物 |
| `process_art.py` | 输入 `art\raw\_art_raw\` AI 原画；输出覆盖 `art\final\placeholder\` 对应 PNG，并出 `art\stat_*.png`、`ui_panel.png`、`ui_slot.png`、`ui_slot_selected` | 按脚本内函数处理：地块 64×64 不透明；物件/建筑去透明边 → 等比缩放 → 底部居中进目标画布；图标居中 48×48 | 人工筛选原画后再跑；处理结果仍需过尺寸/色板断言 |
| `build_anim_gif.py` | 读 `screenshots\screenshots_m3_art\` 连续帧，裁 480×420 特写，拼 `anim_demo.gif`（14 帧循环）+ `anim_strip.png` | `python build_anim_gif.py` | 截图产物的二次加工，不是素材生成器 |

### 3.2 成品线（`art\final\`）

- 目录：`placeholder\`（M1 占位）、`art\m4\`（M4 真 2.5D 图集，完整路径 `art\final\art\m4\`）、`art\wl\`（M3 废土图集，完整路径 `art\final\art\wl\`）、`art\` 顶层（M2/M3 图标、UI、怪物、资源、天赋、状态贴图）、`fonts\`（`LXGWWenKai-Regular.ttf`）。
- 每个成品 PNG 配套 `.import`；素材在游戏内通过 `res://assets/...` 引用（`src\assets` 为 junction，指向 `..\art\final`）。
- 成品只通过上述生成器或约定替换流程更新；**不要**直接在 `src\assets` 里改图。

## 4. 素材硬约束

1. **文件名 / 尺寸 / manifest 不变**：同尺寸替换；新增条目必须同步更新 `terrain_manifest.json`（M4）或对应契约清单，并保持 manifest 与文件一一对应、无悬空引用、无未引用瓦片（`menu_bg.png` 为菜单专用，不入 tile manifest）。
2. **`_ART_READY` 标记**：M4（`art\final\art\m4\`）与 Wl（`art\final\art\wl\`）目录各有 `_ART_READY` 就绪标记；素材就绪后标记必须在位，验收会核。
3. **改完必须跑的校验**：
   - 先 `godot --headless --path <工程根> --import` 重新导入（junction 素材路径变更后必须做）；
   - 跑美术相关验收：`acceptance_m3_art.gd`（美术契约：文档/素材/尺寸/色板/装配）、`acceptance_m4_play.gd`（M4 素材清单/manifest/`_ART_READY`/尺寸）、`_selftest_m4_terrain.gd`（图集行数/断崖/decals/投影/层级 z 断言）；
   - 生成器侧 `--check` 自检（M3 回归 69/69、M4 49/49 为上一轮真实记录，复跑以新输出为准）。
4. **兼容红线**：不得破坏 M3 图集帧格（432×440、6 列 × 5 行、锚点）、怪物 `sprite_size`、色板覆盖图尺寸；这些由 M3 断言兜底，只能合理扩展。
5. **禁忌画面**：方格阵列 / 直线接缝 / 棋盘格、平涂灰盒、绿色草原松树、平涂圆块纯色方块；水面不得发灰不显青绿。

## 5. 终审方法与当前遗留项

### 5.1 终审流程

1. 用 `capture_screenshots_m4.gd`（或对应里程碑截图脚本）窗口实拍，输出到 `screenshots\screenshots_m4_playable\`（1280×720）。
2. **逐张 Read 截图**，对照 `art_bible.md` §7 / §8 逐项打勾；记录通过项与问题项。
3. 给出分级结论：通过 / 有条件通过 / 不合格；不合格项写清返工方向（美术侧 / 组 W 参数侧），尺寸口径不变。
4. 终审记录落 `contracts\m4_playable_review_r1.md` 同类文档；当前 R2 终审结论为**有条件可交付**（见 `contracts\m4_playable_review_r1.md` §六 6.3）。

### 5.2 三项遗留（下一轮处理）

1. **断崖墙柔化**（`cliff_wall`，美术为主 + 组 W 配合）：两排叠厚处仍偏暗块石墙、个别竖裂略板条。方向：弱化矩形砌块边界、岩面斜向错落两面分层、横向层理不等距、竖向裂缝短小不通顶、加风化缺口与碎岩角；三变体裂纹走向不同，避免 tile 中心竖裂簇。`cliff_top` 保持岩唇受光窄带 + 暗侧衔接，下沿波浪随变体变化；`cliff_shadow` 软边四角 alpha 0 保持。先过 M3 69/69 断言。
2. **水面饱和**（美术 tile + 组 W 混合参数）：08 水色可辨但偏灰绿。方向：water tile 基底向 `#6FB8A8` / `#A8D8CC` 再提半档饱和/提亮；`oasis_ground` 邻水边缘压暗半档；组 W 复核 water 混合 alpha 与 `water_boost`。
3. **§9 立面厚度升级（未做）**：枯树树干竖条感、裸岩/建筑/角色立面厚度。方向：同尺寸替换，先过 M3 图集帧格 / 怪物尺寸 / 色板断言，不破坏既有兼容回归。

### 5.3 附记（不阻塞）

- 主菜单背景插画细节为程序化低对比表达，丰富度留待 §9 再补。
- 空气透视偏弱、夜景细节偏少；可补贴地 decal，但不得破坏昼夜色断言。

## 6. 截图自检要求（硬性）

- 每一张实拍截图都必须用 Read 打开逐张复核，**禁止**只凭脚本 stdout 文件名或计数判定通过。
- 自检要点：无方格/接缝/棋盘格；群系交界自然羽化；角色/怪物剪影可辨不混淆；投影方向一致；UI 文字无重叠裁切；水面一眼可辨；夜景明显更暗。
- 复核结论（通过/遗留/打回）写入终审记录；截图存放目录与脚本 `OUT_DIR` 一致（`screenshots\screenshots_m4_playable\`）。
