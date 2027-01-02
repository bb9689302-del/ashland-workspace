# 「监理 / 验收」角色交接（supervisor）

> 接手验收与交付判定前，先读 `handoff\00_current_state.md` §3、§4 与本文件。
> 本文件是验收执行口径；与 `contracts\` 下契约冲突时，以契约 + 真实运行日志为准。

## 1. 验收哲学（最高优先级）

1. **严禁编造任何验收数字 / 时间 / 结论**：断言计数、PASS/FAIL、截图张数、导出体积、耗时，只能来自真实运行输出或 `logs\` 日志；未实跑不得写具体总数。
2. **数字可追溯**：引用验收结果时注明来源日志（`logs\acceptance_<时间戳>.log`）与对应步骤；历史报告（`docs\m*_report.md`）里的数字是当时实跑记录，复跑后以新日志为准。
3. **不放宽断言**：M1/M2/M3 既有断言只能合理扩展，不得删除或降低判定标准；测试隔离问题（如设置快照污染）应通过修复隔离解决，而不是改断言迁就。
4. **窗口行为不在 headless 判**：headless 下 Viewport 不派发 GUI 悬停/点击，真实键鼠链路必须窗口模式单独跑（见 §3）。
5. **预期错误要过滤，其余 ERROR/WARNING 一律判失败**（过滤规则见 §2.4）。

## 2. 全量验收（11 步 runner）

### 2.1 运行命令

```powershell
cd D:\GameDev\project\ashland\src
pwsh -NoProfile -File .\tools\run_acceptance.ps1
```

- Godot 可执行文件：`D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe`
- 工程根：`D:\GameDev\project\ashland\src`（`--path` 指向 `src`）
- 超时：import 120s；M1 180s；M2 300s；其余各步 180s（见脚本头部注释）。

### 2.2 11 步构成与判定行

| 步 | 脚本（`res://tools/`） | 超时 | 判定行（输出必须包含） |
|---|---|---|---|
| 1 | `--import` | 120s | 退出码 0（无独立文本判定行） |
| 2 | `acceptance_m1.gd` | 180s | `== ACCEPTANCE M1: ALL PASS` |
| 3 | `acceptance_m2.gd` | 300s | `== ACCEPTANCE M2: ALL PASS` |
| 4 | `acceptance_m3_art.gd` | 120s | `== ACCEPTANCE M3 ART: ALL PASS` |
| 5 | `_selftest_m3_mouse.gd` | 180s | `== M3 mouse selftest 结束：PASS` |
| 6 | `_selftest_m3_world.gd` | 180s | `== M3 world selftest 结束：PASS` |
| 7 | `_selftest_m3_fx.gd` | 180s | `== M3 fx selftest 结束：PASS` |
| 8 | `acceptance_m4_play.gd` | 180s | `== ACCEPTANCE M4 PLAY: ALL PASS` |
| 9 | `_selftest_m4_menu.gd` | 180s | `== M4 menu selftest 结束：PASS` |
| 10 | `_selftest_m4_items.gd` | 180s | `== M4 items selftest 结束：PASS` |
| 11 | `_selftest_m4_terrain.gd` | 180s | `== M4 terrain selftest 结束：PASS` |

收尾判定：所有步骤退出码 0、判定行齐全、无未过滤错误 → `RUN_ACCEPTANCE: PASS`；否则 `RUN_ACCEPTANCE: FAIL` 并注明原因（超时 / 退出码非 0 / 缺判定行 / 存在未过滤 ERROR 或 WARNING）。

### 2.3 各步覆盖范围（验收时对照）

- **Step 2 M1**：数据加载 schema 校验、节点树、玩家出生、资源/建筑装配、移动跑步、背包堆叠与工具耐久、制作回滚、昼夜切换与告警、夜晚明暗、采集耗时产出、工作台/篝火/墙/门/床/箱放置与拆除、睡眠跳天、存档往返与版本号、坏档拒绝。
- **Step 3 M2**：五值消耗与回血条件、体力三档联动、debuff（流血/中毒/生病）、强制睡眠与庇护所/野外恢复、食物药品水壶、战斗伤害/暴击/耐久/冷却、怪物 AI 状态与刷新节奏、掉落包裹、经验升级曲线、12 天赋效果、死亡锁/经验损失/原料掉落/复活、存档 v1→v2 迁移与坏档、AI 状态包与动作白名单校验、队友跟随/采集/攻击/撤退/姿态循环与存档隔离。
- **Step 4 M3 art**：美术契约文档存在性与内容、素材清单齐全、图集/覆盖图/怪物贴图尺寸、非绿色主导与色板方向、水面满铺不透明、非黑团占位、旧图备份目录。
- **Step 5–7 M3 动态**：鼠标点地移动与 WASD 取消、采集/攻击动画行与翻帧、朝向 flip、脚步扬尘；世界地表/群系/氛围装饰/昼夜色/层级 z；Fx 计数自毁、资源摇晃、受击飘字闪白、击杀消散、篝火火焰、掉落拾取、拆除尘烟。
- **Step 8 M4 play**：M4 契约/方案/圣经文档、素材清单（manifest、群系变体、水 A/B、断崖三件、投影、decals、49 PNG、menu_bg 尺寸）、源码护栏（Settings autoload、shader vertex varying + MODEL_MATRIX、item desc 关键词）、Settings API 默认/往返/clamp/静音/写盘/读档/reset、菜单状态机与节点、PLAYING 装配（图集 27 行、shader_active、4096 格兼容、水格、断崖/decals/投影数量与 z）、引导 5 条与显隐、tooltip 与右键使用入口、站点提示、音效库 4 种。
- **Step 9 M4 menu**：设置默认值与 clamp、写盘读档、三总线、主菜单/暂停/设置节点与按钮、无存档继续禁用、新游戏/继续/暂停/恢复/返回主菜单链路、覆盖确认框、Esc 层级。
- **Step 10 M4 items**：背包/制作面板显隐、toast 置顶与窄条、tooltip 文案与操作行、Q 使用与右键使用、各类消耗品效果、空壶不丢本体、材料不足行 disabled、点击配方行进制作与进度条、完成 toast 与数量变化、站点范围内外提示、引导文案与暂停隐藏提示。
- **Step 11 M4 terrain**：manifest 与各群系/水面/断崖/投影/decals 尺寸存在、Ground z=-10、ShaderMaterial 与掩码/图集绑定、CliffLayer z=-8 与子节点/边界采样/四边闭合、DecalLayer z=-6 与数量/无碰撞/非交互、投影数量与 z 区间、4096 格与水格、群系格数、氛围飘物、`_ART_READY`。

### 2.4 预期错误过滤规则（runner 内置，验收不得放宽）

- stderr 中以 `ERROR: [Config]` 开头的行，及其后续缩进续行块（3 空格开头的 at:/backtrace/[n] 等）整体跳过。
- stdout 中以 `[Config] 配置校验失败` 开头的行跳过。
- 仅 `acceptance_m2.gd` 允许 `WARNING: [SaveSystem] 存档缺少 time/player/buildings… / 存档 JSON 解析失败… / 存档版本不支持…`（坏档拒绝用例故意写坏存档触发的预期告警）。
- 其余任何 `SCRIPT ERROR` / `Parse Error` / `ERROR:` / `WARNING:` 都判失败并原样打印。

## 3. 窗口级验证（headless 不替代）

### 3.1 点击级断言：`verify_clicks_m4.gd`

- **必须窗口模式**运行（headless Viewport 不派发 GUI 悬停/点击）：

```powershell
& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --path D:\GameDev\project\ashland\src --script res://tools/verify_clicks_m4.gd
```

- 覆盖链路（以脚本头部注释为准）：无存档时「继续」禁用 → 点设置 → 真实点缩放滑条值变化 → 返回 → 点开始新游戏 → 引导可见 → Tab 真键开背包 → 悬停槽位 tooltip → 右键熟肉（饱食 +35、数量 -1）→ 左键点「木板」可制作行 → 进度条推进 → 制作成功 toast + 背包变化 → Tab 真键关背包 → Esc 真键暂停 → 点「继续」恢复 → Esc → 点「设置」→ 点「返回」→ Esc → 点「返回主菜单」（自动存档）→ 主菜单点「继续游戏」→ 玩家位置一致。
- 脚本结束时还原 Settings 快照，避免把缩放/音量写进 `settings.cfg` 污染后续自测；复跑后以新输出为准。
- 上一轮记录：点击断言 40/0、exit 0、stderr 空（来源 `docs\m4_playable_report.md` §5.2）。

### 3.2 实拍截图：`capture_screenshots_m4.gd`

- 窗口模式 1280×720，真实点击走全链并截图；输出目录 `OUT_DIR = D:/GameDev/project/ashland/screenshots/screenshots_m4_playable/`。

```powershell
& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --path D:\GameDev\project\ashland\src --script res://tools/capture_screenshots_m4.gd
```

- 截图清单（脚本头部注释）：`01_main_menu` / `02_settings` / `03_confirm_overwrite` / `04_pause_menu` / `05_onboarding_hints` / `06_day_terrain` / `07_cliff_border` / `08_oasis` / `09_pollution_mutants` / `10_night_camp` / `10b_night_campfire_close` / `11_inventory_tooltip` / `12_inventory_rightclick_use` / `13_crafting_progress` / `14_crafting_done`。
- 脚本先删存档；演示用物品/怪物/建筑为运行时注入；结尾删档并恢复设置默认。
- **截图自检硬性要求**：每张截图必须用 Read 逐张复核（禁只看文件名或 stdout），对照 `contracts\art_bible.md` §7/§8；验收报告里的截图结论必须来自逐张复核。

## 4. 导出与冒烟

### 4.1 导出配置（`src\export_presets.cfg`）

- 预设名：`Windows Desktop`；平台 `Windows Desktop`；`export_path = ../build/ashland.exe`（相对工程根 `src`）；`embed_pck=true`；`script_export_mode=2`。

### 4.2 导出命令

```powershell
& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path D:\GameDev\project\ashland\src --export-release "Windows Desktop" D:\GameDev\project\ashland\build\ashland.exe
```

### 4.3 冒烟

```powershell
D:\GameDev\project\ashland\build\ashland.exe --headless --quit-after 90
```

- 判定：退出码 0、stderr 空；上一轮记录：exit 0、stderr 空（来源 `docs\m4_playable_report.md` §7）。导出体积等信息以本次实跑文件属性为准，不沿用历史数字。

## 5. 断言红线

1. **M1/M2/M3 既有断言只能合理扩展**：允许补数据计数、存档版本号、集成段暂停刷怪等兼容项；**不得删除、不得放宽判定阈值、不得把失败用例改成跳过**。
2. M3 三套自测（mouse/world/fx）与 art 契约断言原数保持；M4 新增断言归属对应脚本，不回填削弱旧脚本。
3. 断言失败也继续跑完剩余项（`acceptance_m4_play.gd` 等均为失败不中断）；退出码 `quit(0 if fails==0 else 1)`。
4. 测试隔离优先修隔离：例如 verify 脚本改设置后必须还原快照；menu 自测默认值小节开头先 `reset_defaults()`，不依赖外部 cfg 状态。

## 6. 日志文件命名与位置

- 目录：`logs\`（仓库根下）。
- 验收日志：`acceptance_<yyyyMMdd_HHmmss>.log`，整段运行 stdout / Write-Log 输出；每次运行新建一份带时间戳文件，不覆盖历史。
- Godot stderr 日志：`godot_stderr_<yyyyMMdd_HHmmss>.log`；每个 Godot 步骤一段，头部 `== [StepLabel] exit=<退出码> stderr_lines=<行数> ==`，stderr 为空也留头。
- runner 临时目录：`%TEMP%\ashland_acceptance`（自建并清理）；`tools\_g.ps1` 辅助运行器的 stdout/stderr 临时文件落 `%TEMP%`（`godot_out.txt` / `godot_err.txt`）。
- 验收结论引用格式：`logs\acceptance_<时间戳>.log` → 对应步骤 PASS/FAIL 行 + 收尾 `RUN_ACCEPTANCE: PASS/FAIL`。

## 7. 目录重组后脚本注意点

1. **工程根 = `src\`**：所有 `--path` 指向 `D:\GameDev\project\ashland\src`；`res://` 内路径不变，素材经 `src\assets` junction（→ `..\art\final`）暴露为 `res://assets/...`。不要把素材物理复制进 `src\assets`，不要删除/重建 junction。
2. **`_repo()` helper**：`acceptance_m3_art.gd`（约第 24 行）与 `acceptance_m4_play.gd`（约第 47 行）提供：
   ```gdscript
   func _repo(rel: String) -> String:
       return ProjectSettings.globalize_path("res://").path_join("../").path_join(rel).simplify_path()
   ```
   用于定位仓库根下 `contracts/`、`screenshots/`、`art/raw/` 等工程外文档与素材。**新验收脚本需要读仓库外文件时复用此 helper，不要写死本机绝对路径。**
3. **`OUT_DIR`**：`capture_screenshots_m4.gd` 顶部常量 `OUT_DIR` 指向 `screenshots\screenshots_m4_playable\`；调整截图目录时同步改脚本与验收报告引用。
4. **路径常量位置**：
   - runner：`run_acceptance.ps1` 内 `$g`（Godot 路径）、`$Project`（工程根）、`$LogDir`。
   - 辅助运行器：`tools\_g.ps1` 内 `$g`。
   - Python 生成器：`art\raw\generators\*.py` 头部 `GEN_DIR / RAW_ROOT / REPO_ROOT / ART_FINAL / PREVIEW_DIR`；新生成器沿用，不在脚本里写死仓库绝对路径。
5. **素材引用分两类**：游戏内素材走 `res://assets/...`；验收脚本读文档/契约/截图/原始素材走 `_repo()` 相对仓库根。新增断言时先确认目标路径属于哪一类。
6. **重组后已验证项**：`--import` 经 junction 访问素材通过；全量 11 步 PASS；导出与冒烟通过（见 `logs\acceptance_20261219_153221.log` 与 `build\ashland.exe`）。后续改动按 §2 → §3 → §4 顺序回归。
