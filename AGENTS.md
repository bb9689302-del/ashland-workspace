# AGENTS.md — 《烬土》Ashland 仓库级 AI 协作规范

> ⚠ **2026-12-24 标记：本文件已过期（旧工程根 src\ / 旧数据路径）。请以 档案室\00_INDEX.md 与 档案室\01_定稿规则\_主线.md 为准；本文件仅供历史参考。**

> 面向任何后续 Agent（与人类协作者）：开工前先读本文件，再按「必读顺序」进入对应文档。
> 仓库根：`D:\GameDev\project\ashland`　｜　Godot 工程根：`src\`　｜　引擎：Godot 4.8-stable（gl_compatibility，1280×720，canvas_items/expand，60Hz 逻辑帧）。

## 1. 仓库结构总览与读写边界

| 目录 / 文件 | 职责 | 读写边界 |
|---|---|---|
| `docs\` | 需求清单、里程碑计划、验收报告（`.md`） | 只读引用；新报告按里程碑写入 |
| `contracts\` | 定稿口径契约（美术圣经、视觉/玩法规格、2.5D 方案、终审记录、AI 状态包示例） | 只读；口径变更走契约增补，禁止在代码里另立口径 |
| `src\` | Godot 工程根：`project.godot`、`export_presets.cfg`、`scenes\`、`scripts\`、`data\`、`tools\`、`.godot\` | 玩法/代码/测试改动在此目录内完成 |
| `src\assets\` | NTFS junction → `..\art\final`；游戏内 `res://assets/...` 路径不变 | **禁止删除、重建或改成普通目录**；素材本体不在此直接改 |
| `art\final\` | 成品素材真身：`placeholder\`、`art\`（`m4\`、`wl\` 及顶层图标/UI/怪物/资源/天赋/状态）、`fonts\` | 只通过生成器或约定替换流程更新；保持文件名/尺寸/manifest |
| `art\raw\` | 原始线：`_art_raw\`（AI 原画）、`_old_m2\`（旧图备份）、`generators\`（7 个 Python/Pillow 生成器） | 新增生成器放 `generators\`；路径定位只走脚本头部常量 |
| `screenshots\` | 各里程碑窗口实拍截图与接触表（`screenshots_v2\` / `screenshots_m2\` / `screenshots_m3_art\` / `screenshots_m4_playable\` / `screenshots\` / `_art_previews\`） | 截图脚本自动产出；人工复核逐张 Read |
| `logs\` | 验收与 Godot stderr 日志（`acceptance_<时间戳>.log`、`godot_stderr_<时间戳>.log`） | 只追加，不改写历史日志 |
| `build\` | 导出产物 `ashland.exe` | 由导出流程生成，不手工编辑 |
| `handoff\` | 角色交接文档（索引 + 现状 + 美术/玩法/监理三份角色手册） | 接手与交接时更新 |
| `README.md` | 仓库根项目总览（主线程维护） | 只读 |

## 2. 必读顺序

1. 仓库根 `README.md`（项目背景与总览）
2. 本文件 `AGENTS.md`（协作硬规则与自检清单）
3. `handoff\00_current_state.md`（现状快照、命令入口、已交付清单、终审遗留、未决注意）
4. 按分工选读角色手册：
   - 美术方向 → `handoff\art_director.md`
   - 玩法/代码方向 → `handoff\gameplay.md`
   - 验收/交付方向 → `handoff\supervisor.md`
5. 深入 `contracts\` 下与当前任务相关的口径契约（清单见 `handoff\README.md` §3）。

## 3. 硬规则

### 3.1 事实与数字
- **严禁编造验收数字 / 时间 / 结论**：断言计数、PASS/FAIL、截图张数、导出体积、耗时，只能来自真实运行输出或 `logs\` 日志；未实跑不得写具体总数。
- 引用验收结果注明来源日志与步骤；历史报告数字是当时记录，复跑后以新日志为准。
- 事实与推测分离：不确定的实现细节先读源码确认，不靠猜。

### 3.2 美术与 2.5D 红线
- 真 2.5D 画面**禁止**：方格阵列、直线接缝、棋盘格、扁平灰盒、绿色草原松树、平涂圆块纯色方块。
- 素材替换必须**保持文件名 / 尺寸 / manifest 不变**；新增条目同步更新 manifest 并保持一一对应、无悬空/未引用瓦片。
- 素材改动先过 M3 断言（图集帧格、怪物 `sprite_size`、色板、覆盖图尺寸），不破坏既有兼容回归。
- `_ART_READY` 就绪标记必须在位（`art\final\art\m4\`、`art\final\art\wl\`）。

### 3.3 断言与代码兼容
- **M1/M2/M3 既有断言只能合理扩展**：不得删除、不得放宽阈值、不得把失败用例改成跳过；M3 三套自测与 art 契约原数保持。
- 信号只追加、不改名；`PlayerController` 意图键只追加；公开 API 向后兼容（M1 契约口径）。
- 测试隔离优先修隔离：改设置的测试结束必须还原快照；不依赖外部 cfg 状态。

### 3.4 目录与文件
- **不要删除或重建 `src\assets` junction**；不要把素材物理复制进 `src\assets`。
- Python 生成器统一放 `art\raw\generators\`；路径定位只通过脚本头部常量 `REPO_ROOT / ART_FINAL / PREVIEW_DIR / RAW_ROOT`（及 `GEN_DIR`），**不在脚本里写死本机绝对路径**。
- 临时文件放 `%TEMP%`，不落仓库；验收日志天然写入 `logs\`。
- 不改动与当前任务无关的现有文件、目录与配置；不删除用户自有文件。

### 3.5 AI 队友代码约束
- `scripts\ai\*.gd` 不得直改状态/存档；源码不得出现 `SaveSystem` / `save_game` / `load_game` / `FileAccess`（M2 断言兜底）。
- AI 动作必须走白名单 + Schema 校验；非法动作丢弃并计数，不覆盖当前动作。

## 4. 常用命令速查

> PowerShell；`--path` 已写全工程根。Godot 可执行文件：`D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe`

### 4.1 全量验收（11 步，自动落日志）
```powershell
cd D:\GameDev\project\ashland\src
pwsh -NoProfile -File .\tools\run_acceptance.ps1
```
- 日志：`logs\acceptance_<yyyyMMdd_HHmmss>.log`、`logs\godot_stderr_<yyyyMMdd_HHmmss>.log`；收尾 `RUN_ACCEPTANCE: PASS/FAIL`。

### 4.2 单脚本 headless（调试）
```powershell
& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path D:\GameDev\project\ashland\src --script res://tools/<脚本名>.gd
```

### 4.3 窗口级验证（真实键鼠，headless 不派发 GUI 点击）
```powershell
# 点击级断言
& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --path D:\GameDev\project\ashland\src --script res://tools/verify_clicks_m4.gd

# 实拍截图（输出 screenshots\screenshots_m4_playable\，1280×720）
& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --path D:\GameDev\project\ashland\src --script res://tools/capture_screenshots_m4.gd
```

### 4.4 导出与冒烟
```powershell
# 导出（预设 "Windows Desktop"，export_path ../build/ashland.exe）
& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path D:\GameDev\project\ashland\src --export-release "Windows Desktop" D:\GameDev\project\ashland\build\ashland.exe

# 冒烟
D:\GameDev\project\ashland\build\ashland.exe --headless --quit-after 90
```

### 4.5 素材重新导入（素材变更后必做）
```powershell
& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path D:\GameDev\project\ashland\src --import
```

## 5. 改动后自检清单

1. **`--import` clean**：素材/场景变更后先跑 `--import`，无 ERROR / SCRIPT ERROR / Parse Error。
2. **全量验收 PASS**：`run_acceptance.ps1` 收尾 `RUN_ACCEPTANCE: PASS`；各步判定行齐全、无未过滤 WARNING/ERROR；断言计数以新日志为准。
3. **UI / 美术改动回归截图**：涉及界面或素材时，重拍对应截图到约定 `OUT_DIR`，并**逐张 Read 自检**（对照 `art_bible.md` §7/§8）；不允许只看文件名或脚本输出判通过。
4. **导出 + 冒烟**：交付前重新导出 `build\ashland.exe`，跑 `--headless --quit-after 90` 冒烟，退出码 0、stderr 空。
5. **文档同步**：改动公开 API、素材清单、验收结论后，同步更新 `handoff\` 对应文档与 `contracts\` 口径；遗留项如实写入现状快照。

## 6. 关键口径文档入口

- 美术圣经（色板/五怪/动画规范/§7 审查清单/§8 2.5D 验收标准）：`contracts\art_bible.md`
- M1 集成契约增补：`contracts\m1_contract_addendum.md`
- M3 视觉换血 + 动态手感契约：`contracts\m3_visual_spec.md`
- M4-play 唯一口径契约：`contracts\m4_playable_spec.md`
- M4 真 2.5D 地形方案：`contracts\m4_2_5d_plan.md`
- M4 两轮终审记录（§六 R2 终审）：`contracts\m4_playable_review_r1.md`
- AI 状态包示例：`contracts\ai_state_packet_example.json`
- 需求清单：`docs\requirements_v1.1.md`　｜　里程碑计划：`docs\m1_plan.md`、`docs\m2_plan.md`　｜　交付报告：`docs\m1_acceptance_report.md`、`docs\m2_acceptance_report.md`、`docs\art_rework_report.md`、`docs\m4_playable_report.md`

- 状态与数值契约（改数值前必读）：`contracts\status_values.md`
- UI 布局契约（改 UI 前必读）：`contracts\ui_layout.md` + `contracts\ui_layout.png`

> 注：`contracts\status_values.md`、`contracts\ui_layout.md`（含标注图）均已落盘；五值数据源仍是 `src\data\status.json`。
