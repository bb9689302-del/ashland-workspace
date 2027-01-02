# 现状快照（00_current_state）

> 接手第一件事：先读本文，确认当前里程碑、目录职责、命令入口与遗留项。
> 所有验收数字以 `logs\` 下最新 `acceptance_<时间戳>.log` 的真实运行输出为准；本文件不臆造未实跑的计数。

## 1. 当前里程碑

- **M4-play「可玩底座 + 真 2.5D」已完成收尾**，随后按新结构执行了**仓库目录重组**（工程根迁到 `src\`，素材经 junction 暴露为 `res://assets`）。
- 重组后已按新路径重新导入、重跑全量验收、重新导出并冒烟；证据见 `logs\acceptance_20261219_153221.log`（结尾 `RUN_ACCEPTANCE: PASS`）与 `build\ashland.exe`。
- 下一轮工作方向：**M5-A 美术重构垂直切片**（`handoff/art_rebuild_v2.md`，已立项待开工）与 **M5-B AI 玩家层**（`contracts/ai_m5b_spec.md` + `docs/m5b_plan.md`，2026-12-19 晚落盘）两轨并行；M4 美术终审遗留 3 项（见 §6）并入 M5-A 处理。最新裁决（清除硬编码人设「阿禾」）与回归证据见 §9。

## 2. 仓库目录职责表

仓库根：`D:\GameDev\project\ashland`

| 目录 / 文件 | 职责 | 读写边界 |
|---|---|---|
| `docs\` | 需求清单、各里程碑计划、验收报告（`.md`） | 只读引用；新报告由对应角色写入 |
| `contracts\` | 定稿口径契约：美术圣经、视觉规格、玩法规格、2.5D 方案、终审记录、AI 状态包示例 | 只读；口径变更需走契约增补，不得在代码里另立口径 |
| `src\` | **Godot 工程根**：`project.godot`、`export_presets.cfg`、`scenes\`、`scripts\`、`data\`、`tools\`、`.godot\` | 玩法/代码/测试改动在此目录内完成 |
| `src\assets\` | NTFS junction，指向 `..\art\final`；游戏内 `res://assets/...` 路径不变 | **禁止删除、重建或改成普通目录**；素材本体不在此目录直接改 |
| `art\final\` | 成品素材真身：`placeholder\`（M1 占位）、`art\`（M2/M3/M4 图集，含 `m4\`、`wl\`）、`fonts\` | 只通过生成器或约定替换流程更新；保持文件名/尺寸/manifest |
| `art\raw\` | 素材原始线：`_art_raw\`（AI 原画待处理）、`_old_m2\`（旧图备份）、`generators\`（7 个 Python/Pillow 生成器） | 生成器新增放 `generators\`；路径定位只走脚本头部常量 |
| `screenshots\` | 各里程碑窗口实拍截图与接触表：`screenshots_v2\`(4)、`screenshots_m2\`(6)、`screenshots_m3_art\`(25)、`screenshots_m4_playable\`(14)、`screenshots\`(4)、`_art_previews\`(4) | 截图脚本自动产出；人工复核逐张 Read |
| `logs\` | 验收与 Godot stderr 日志：`acceptance_<时间戳>.log`、`godot_stderr_<时间戳>.log` | 只追加，不手动改写历史日志 |
| `build\` | 导出产物：`ashland.exe` | 由导出流程生成，不手工编辑 |
| `README.md` | 仓库根项目总览（由主线程维护，本交接包不写它） | 只读 |
| `AGENTS.md` | 仓库级 AI 协作规范 | 开工前必读 |

## 3. 工程与运行关键路径

- **Godot 可执行文件**：`D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe`
- **Godot 工程根**：`D:\GameDev\project\ashland\src`（`project.godot` 所在目录；`--path` 一律指向 `src`，不要指向仓库根）
- **渲染/窗口基线**：`gl_compatibility`，1280×720，stretch `canvas_items` / aspect `expand`，逻辑帧固定 60Hz（见 `src\project.godot`）
- **用户设置文件**：`C:\Users\86182\AppData\Roaming\Godot\app_userdata\烬土 Ashland\settings.cfg`
  - 现有键：`master_volume`、`sfx_volume`、`music_volume`、`fullscreen`、`camera_zoom`（默认值与 clamp 见 `src\scripts\autoload\game_settings.gd`）
- **存档**：走 `user://`，由 `src\scripts\autoload\save_system.gd` 管理；不要在仓库内找存档文件。

## 4. 常用命令（绝对路径，可直接复用）

> PowerShell 环境；以下命令默认工作目录可任意，`--path` 已写全。

### 4.1 全量验收（11 步，runner 自动落日志）

```powershell
cd D:\GameDev\project\ashland\src
pwsh -NoProfile -File .\tools\run_acceptance.ps1
```

- 日志：`logs\acceptance_<yyyyMMdd_HHmmss>.log`（整段 stdout）与 `logs\godot_stderr_<yyyyMMdd_HHmmss>.log`（每步 stderr 一段，空也留头）。
- 收尾判定行：`RUN_ACCEPTANCE: PASS`；任一步超时、退出码非 0、缺判定行、出现未过滤的 `SCRIPT ERROR` / `Parse Error` / `ERROR:` / `WARNING:` 即判 FAIL。
- 最新一次实跑证据：`logs\acceptance_20261219_153221.log`，结尾 `RUN_ACCEPTANCE: PASS`。各步 PASS/FAIL 计数以该日志为准（M1 / M2 / M3 art / mouse / world / fx / M4 play / menu / items / terrain 共 10 个测试脚本，runner 第 1 步为 `--import`）。

### 4.2 单脚本 headless 跑（调试用）

```powershell
& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path D:\GameDev\project\ashland\src --script res://tools/<脚本名>.gd
```

### 4.3 窗口级验证（真实鼠标/键盘，headless 不派发 GUI 点击）

```powershell
# 点击级断言验证（verify_clicks_m4.gd，须窗口模式）
& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --path D:\GameDev\project\ashland\src --script res://tools/verify_clicks_m4.gd

# 实拍截图（capture_screenshots_m4.gd，窗口模式 1280×720，输出到 screenshots\screenshots_m4_playable\）
& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --path D:\GameDev\project\ashland\src --script res://tools/capture_screenshots_m4.gd
```

> 两个脚本的参数与覆盖范围以脚本头部注释为准；验收报告中记录的窗口验证结果（点击断言 40/0、实拍 14 张）来自 `docs\m4_playable_report.md` §5.2，复跑后以新输出为准。

### 4.4 导出与冒烟

```powershell
# 导出（预设名 "Windows Desktop"，export_path 为 ../build/ashland.exe，见 src\export_presets.cfg）
& "D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe" --headless --path D:\GameDev\project\ashland\src --export-release "Windows Desktop" D:\GameDev\project\ashland\build\ashland.exe

# 冒烟：headless 启动后 90 帧退出，检查退出码与 stderr
D:\GameDev\project\ashland\build\ashland.exe --headless --quit-after 90
```

## 5. 已交付内容清单（M1 ~ M4）

### M1 — 生存底座：采集 / 工具 / 建造 / 昼夜睡觉
- 一句话：空手出生后能砍树、采石、做石斧、做工作台、做篝火；进入建造模式放墙、门、床、箱子；昼夜正常切换、夜里变暗、睡觉跳到第二天；开局到床睡全程无报错。
- 计划：`docs\m1_plan.md`　｜　验收报告：`docs\m1_acceptance_report.md`　｜　契约：`contracts\m1_contract_addendum.md`

### M2 — 会饿会病会死，怪会追会打 + AI 穿插 MVP
- 一句话：五值真实消耗与 debuff（流血/中毒/生病）、体力↔饱食三档联动、精力归零强制睡眠；5 种怪物锁敌/追杀/攻击/脱战、掉落包裹、击杀经验升级、12 项天赋、死亡复活（经验 -20%、原料 30% 掉原地可拾回）；AI 队友 MVP（结构化状态包 + 动作白名单 + 本地行为树，不接真 API）；全部数值进 `data\*.json` 由 `Config` 校验。
- 计划：`docs\m2_plan.md`　｜　验收报告：`docs\m2_acceptance_report.md`

### M3 — 废土美术换血 + 动态手感
- 一句话：地表/植被/五怪/特效/UI 贴图整体废土化替换；点地移动、角色翻帧动画、Fx 飘字闪白、资源摇晃、怪物受击反馈、篝火火焰、掉落拾取、建筑放置拆除等动态手感落地。
- 验收与返工报告：`docs\art_rework_report.md`　｜　实现契约：`contracts\m3_visual_spec.md`　｜　美术口径：`contracts\art_bible.md`

### M4-play — 可玩底座 + 真 2.5D
- 一句话：整幅地表改由 canvas_item shader 按群系掩码 + 图集混合渲染（世界连续 UV、域扭曲、多 tap 混合、fbm 变体加权、水面 A/B 帧动画）；断崖层重写为软投影→受光岩唇→错层波浪层理岩壁；decals、资源软投影、建筑投影到位；完整菜单系统（主菜单/暂停/设置 + `settings.cfg` + 三音频总线 + 程序生成音效）；物品右键使用、配方点击制作、开局 5 条引导；全量回归通过。
- 交付报告：`docs\m4_playable_report.md`　｜　唯一口径契约：`contracts\m4_playable_spec.md`　｜　2.5D 方案：`contracts\m4_2_5d_plan.md`　｜　两轮终审记录：`contracts\m4_playable_review_r1.md`（§六为 R2 终审结论）

## 6. 美术终审结论与遗留项

**终审判定：有条件可交付**（依据 `contracts\m4_playable_review_r1.md` §六 6.3）——无致命穿帮/丑图阻塞项；下列遗留不阻塞 M4-play 交付，按下一轮归属处理。

1. **断崖立面残留块状石墙感**（B 遗留，美术 §9 为主 + 组 W 参数配合）
   - 现象：`cliff_wall` 两排叠厚处仍偏暗块石墙，个别竖裂略板条（实拍 07/09）。
   - 方向：柔化块边界、加大斜向不规则裂隙、压短近竖裂；组 W 可再压一档 wall modulate 明暗对比。口径：尺寸/文件名/manifest 不变，先过 M3 断言。
2. **水面偏灰绿**（C 遗留，美术 tile + 组 W 混合参数）
   - 现象：08 水色可辨但饱和未到清亮青绿，与沙地对比中等。
   - 方向：water tile 基底再提半档饱和/提亮（向 `#6FB8A8` / `#A8D8CC` 靠）；组 W 复核 water 混合 alpha 与 `water_boost`，保证整屏一眼辨水。
3. **§9 立面厚度升级未做**（下一轮）
   - 枯树树干竖条感、裸岩/建筑/角色立面厚度未升级；须同尺寸替换，先过 M3 图集帧格 / 怪物尺寸 / 色板断言，不破坏既有兼容回归。

## 7. 未决 / 注意事项

- **`acceptance_m1.gd` 偶发读档时序**：headless 下曾偶发 1–4 条读档位置/会话重建时序抖动，单独重跑均通过；主线已把退化会话重建改为同步 `_teardown_session() → _build_session()`（旧节点 `remove_child` + `free()`），之后连跑与最终全量 runner 均未复现。若再出现，先看是否时序问题，不要直接放宽断言。
- **`talent_ui.gd` 的 T 键关闭**：仍在 `_unhandled_input` 处理；未确认有 bug、本轮未改。改动 Talents 面板时顺带复核关闭路径。
- **`sfx_bank.gather` 仅 API**：采集音效只挂了接口，未挂接采集事件；其余 click / craft_done / hit 已接按钮、制作成功、玩家受伤、击杀。
- **junction 访问已验证**：Godot 经 `src\assets` junction 访问 `res://assets` 素材，已由 `--import` 与全量验收验证；不要把素材物理复制回 `src\assets`。
- **附记（不阻塞）**：设置页遮罩 alpha 0.55 下主菜单仍隐约透底；空气透视偏弱、夜景细节偏少（见报告 §9 与终审 §6.4 附记）。

## 8. 下一步开工前自检

- [ ] 已读 `AGENTS.md` 硬规则与自检清单
- [ ] 改动目标与 §5 里程碑清单、§6 遗留项对得上
- [ ] 不编造数字；需要验收结论时先跑 §4.1 并读 `logs\` 最新日志
- [ ] 涉及 UI/美术的改动，按 `supervisor.md` 流程重拍截图并逐张 Read 自检

## 9. 最新裁决与下一步（2026-12-19 晚，玩法设计师）

### 9.1 用户裁决：清除硬编码人设「阿禾」（已执行）

- 「阿禾」是此前开发轮次未经批准的编造身份，用户裁决"没有阿禾"。本轮已将代码/配置/HUD/速查契约/README 中的身份统一改为通用「AI 队友」（id `companion_local`）：`data/ai_config.json`、`scripts/ai/companion_manager.gd`、`companion_agent.gd`、`world_state_builder.gd`、`scripts/ui/hud.gd`、`tools/_selftest_ai.gd`、`tools/capture_screenshots_m2.gd`、`contracts/status_values.md` §10.3、`contracts/ui_layout.md` §4.6、`handoff/art_rebuild_v2.md` §2.2、README 键位表。
- **队友机制保留**（M2 已验收的本地行为树队友属需求内批准范围）；真实身份/名字自 M5-B 起由人设卡入口提供，禁止再硬编码具名人设。
- 历史文档（m2_plan / m2_acceptance_report / art_rework_report / art_bible §3.5 / m3_visual_spec / 美术生成器注释与 manifest 标签）按仓库规则保留旧名为历史记录，指代对象读作"AI 队友默认外观"；美术资产文件名/尺寸/manifest 未动；存档不存 id/name，无兼容问题。

### 9.2 本轮回归证据（全部实跑）

- 全量验收：`logs\acceptance_20261219_170449.log` → `RUN_ACCEPTANCE: PASS`，**1150 断言 / 0 失败**（M1 256 / M2 347 / M3 art 47 / mouse 23 / world 32 / fx 34 / M4 play 149 / menu 80 / items 73 / terrain 109），与改名前基线一致。
- 窗口真实键鼠：`verify_clicks_m4.gd` → PASS 40 / FAIL 0，退出码 0。
- M2 截图 6 张重拍（`screenshots\screenshots_m2\`）并逐张 Read：队友行与全部 toast 已显示「AI 队友」，其余画面无回归。
- 导出 + 冒烟：`build\ashland.exe` 124,854,240 字节（2026-12-19 17:10:34），导出退出码 0 / stderr 空；`--headless --quit-after 90` 退出码 0 / stderr 空。
- 说明：全量验收对应改名功能改动；其后的改动仅为 2 处 .gd 头部注释与文档，导出重编译已复核。

### 9.3 下一步：M5-B AI 玩家层（底层架构 Agent 接手入口）

- **唯一口径契约**：`contracts\ai_m5b_spec.md`（裁决记录 §0 / BYOK Bridge / 人设卡 / 四层提示词 / 心跳触发 / 内部驱动 / 三层记忆 / Token 预算 / 离线降级 / 验收 §14 / 架构硬约束 §13）。
- **里程碑计划**：`docs\m5b_plan.md`（B1 Bridge+mock → B2 人设卡+提示词+管线 → B3 心跳+记忆 → B4 预算+降级+总验收）。
- 与 **M5-A 美术重构**（`handoff\art_rebuild_v2.md`）并行，责任面边界见契约 §13.7。
- 关键架构提醒：`scripts\ai\*.gd` 禁 FileAccess/SaveSystem 的 M2 断言仍在，Bridge/Key/记忆持久化必须放 `scripts\ai\` 之外（建议 autoload `byok_bridge.gd`）。
- **暂定默认（用户可推翻）**：① 不设服从度数值，桌面说明的"服从权重"公式转提示词侧引导（契约 §0.3、§5.2）；② 顺序 M5-A/M5-B 并行 → 净化装置闭环 → 局域网 → 开源（§0.4）；③ 首版 1 个真 API AI，4 槽位架构预留（§0.5）。
- 净化装置 / 怪物攻建筑 / 防御件 / 局域网经源码核查均未实现，属 requirements M3/M4 遗留，排在 M5 之后。

### 9.4 M5-B 数据件落盘与交接会（2026-12-19 晚，策划 planner）

- 已落盘：`src/data/persona.json`（6 卡）、`src/data/bark_library.json`（6 人设×8 事件）、`src/data/art_brief.json`（玩法列首批 7 条，视觉列待美术回填双签）、`ai_config.json` 新节（persona_file/bark_library_file/heartbeat/drives/memory/budget，provider B1 三键未动，schema_version 保持 1）、`contracts/ai_state_packet_example_v2.json`、字段清单 `contracts/ai_m5b_data_fields_v1.md`、交接契约草案 `contracts/handoff_contract_v1_draft.md`。速查同步：`status_values.md` §10.4。
- 回归证据：`logs/acceptance_20261219_184648.log` —— 玩法/美术 11 步 1150 断言全绿、Config 0 报错；M5-B BRIDGE 233 中 2 败（normal 链路 mock 首请求冷启动 >1.5s 超时→重试→attempts=2），已按交接规则回传 dev（建议 mock 预热探针，测试隔离修复，不放宽断言），日志原文见会议发言与 logs。
- 会议口径：energy_cyan 语义=可用纯能（冷青）/ 污染=绿紫（策划已确认）；遗迹命名 decal_ruin_*(z-6)/decor_ruin_*(z-4)；2x 视觉升级玩法不变量（collider/攻击距离/命中/行帧语义不变）；art_brief 策划+美术双签。表决与纪要由主持组织。

## 10. M5-B B1 现状（2026-12-19 傍晚，底层架构 Agent）

- **已完成**：M5-B B1「BYOK Bridge 通电（纯本地 mock，不碰真 Key）」落地。新增 autoload `ByokBridge`（`src\scripts\autoload\byok_bridge.gd`，`project.godot [autoload]` 第 7 项，原 6 项顺序不动）、`src\scripts\ai\llm_decision_source.gd`（只经 `/root/ByokBridge` 消费，过 scripts/ai 禁词守卫）、`src\tools\mock_llm_server.py`（9 模式）、`src\tools\_selftest_m5b_bridge.gd`（runner 第 12 步，233 断言）；`ai_config.json` provider 补 `retry_backoff_sec=0.5 / retry_backoff_mult=2.0 / retry_backoff_max_sec=4.0` 并由 `config.gd::_validate_ai_config` 校验（既校验未删未放宽）；`scripts/ai` 既有 5 个 .gd、art/、manifest、尺寸断言均未动。
- **Key 裁决**：Windows DPAPI（CurrentUser，PowerShell ProtectedData，Key 明文只走 stdin、脚本经 -EncodedCommand，不留副本）密文落 `user://byok_key.dat`（scheme `dpapi_currentuser`）；DPAPI 不可用降级为"仅内存、绝不落盘明文"；`api_key_env` 环境变量可用且不落盘；日志/信号/请求体/配置不含 Key。
- **回归证据（全部实跑）**：`logs\acceptance_20261219_175241.log` → `RUN_ACCEPTANCE: PASS`，**1383 断言 / 0 失败** = 旧 10 步 1150（M1 256 / M2 347 / M3 art 47 / mouse 23 / world 32 / fx 34 / M4 play 149 / menu 80 / items 73 / terrain 109，原数不降）+ 新第 12 步 M5-B BRIDGE **233 / 0**；`logs\godot_stderr_20261219_175241.log` step12 `exit=0 stderr_lines=0`、未过滤 ERROR/WARNING 0；验收日志 grep 测试 Key 明文 0 命中。
- **导出 + 冒烟**：`build\ashland.exe` 124,917,832 字节（2026-12-19 17:54:59，SHA256 B040F70B…612EA09A），导出退出码 0 / stderr 空；`--headless --quit-after 90` 退出码 0 / stderr 0 行（stdout 含 `[ByokBridge] ByokBridge 就绪：… key=无 storage=dpapi`）。
- **报告与交接**：`docs\m5b_b1_report.md`（改动清单 / DPAPI 裁决 / API·信号·错误码速查 / mock 模式 / 实测数字）、`handoff\m5b_arch_notes.md`（接口 + B2 接入点）。
- **未做（下一步）**：B2–B4 全部未开始（`persona.json`、四层提示词组装、决策管线接 `companion_agent`、心跳/事件/内部驱动、三层记忆与存档迁移、台词库、预算面板/三档、离线降级、人设入口 UI）；真实 Key（方舟/DeepSeek/Ollama）未实测（B4 用户提供 Key 后做，当前 `base_url/model` 为空、`mode` 仍为 `local`）。
- **注意**：本机 Windows 对 loopback 关闭端口不立即回 RST，Godot 报 `RESULT_TIMEOUT(13)` → Bridge 归 `timeout`；`network` 由 `RESULT_CANT_RESOLVE(3)`（不可解析主机）/`RESULT_CONNECTION_ERROR(4)`（对端断连）触发——两种都属"不可达/断网 → 重试后降级"。
## 11. M5-B 整合开工：P0 B1 修复 + P1 数据件 + P2 难度/存档 v3 + P3 AI 快响应与成本控制（2026-12-19 晚，dev·阿码）

- **P0（已完成）**：`logs\acceptance_20261219_184648.log` 的 B1 2 败根因不是 mock 冷启动，而是测试 `_sec_key()` 同帧 3 次 DPAPI 让帧 delta ≥ timeout 1.5s → Godot HTTPRequest 超时 Timer 首帧归零 → RESULT_TIMEOUT → 重试 → attempts=2。测试隔离修复（`_settle_frames()` + `_prewarm_mock()` 预热握手）；生产代码零改动；断言 233→235，原 2 断言不放宽。详见 `docs\m5b_b1_report.md` §8、`docs\m5b_dev_integration_report_20261219.md`。
- **P1（已完成）**：`config.gd` 可选件加载 + 校验 persona/bark_library/difficulty/memory（`[Config] 配置校验失败: <文件>: <原因>`）+ 新 getter；`_selftest_m5b_data.gd` 118 断言（含 art_brief 交叉引用）。`budget.modes.berserk` 无 `summary` 键已在 validator 兼容（策划可决定是否补）。
- **P2（已完成）**：存档 v3（顶层 `difficulty` / `memory`；v1/v2 自动迁移；v3 容错）；`main.gd` 难度状态与 `set/get_difficulty(…)`；`main_menu.gd` 难度三选（`DifficultyBox/DifficultyLabel/DifficultyButtons/DifficultyEasy|Normal|HardButton`，默认 normal）；rules 接线 `player_status.gd / combat.gd / monster.gd`（normal 逐位等价）；`acceptance_m2.gd` §12 升级 347→378；`_selftest_m5b_p2.gd` 170；策划 `_selftest_rules.gd` 57 已挂 runner。
- **P3（已完成主体，详见 `docs\m5b_p3_report.md`）**：新 `scripts\ai\{ai_drives,ai_memory,bark_library,prompt_builder,decision_director}.gd`；`companion_manager.gd` 增 `to_memory_dict/apply_memory/get_ai_status/set_budget_mode/get_budget_mode/set_local_only/is_local_only/set_persona_card/get_persona_card_id/get_decision_director`；`byok_bridge.gd` 预算闸门接 `budget` 节（`get_budget_limit/get_budget_degrade_on_exceed`；`configure({"budget_tokens":N})` 覆盖优先）；`hud.gd` 增 `show_companion_bark/update_ai_status`；`_selftest_m5b_agent.gd` 165 断言（等待期本地续跑 7 次采样 / 动作日志 1→8；节流拒绝 2；预算 60/60 降级恢复；非法输出 1/1 不覆盖动作；往返 55ms；usage 120=80/40）。`project.godot [autoload]` 仍 7 项；`scripts\ai\*.gd` 禁词 0 命中。
- **最终验收（实跑）**：`logs\acceptance_20261219_204836.log` → `RUN_ACCEPTANCE: PASS`，**16 步 1926 断言 / 0 失败**（M1 256 / M2 378 / M3 art 47 / mouse 23 / world 32 / fx 34 / M4 play 149 / menu 80 / items 73 / terrain 109 / BRIDGE 235 / DATA 118 / P2 170 / AGENT 165 / RULES 57）；`logs\godot_stderr_20261219_204836.log` 未过滤 ERROR/WARNING 0 条（step2 402 行、step3 49、step13 18、step14 28 为白名单预期）。
- **导出 + 冒烟**：`build\ashland.exe` 125,087,984 B（2026-12-19 20:51:14，SHA256 `4E9A11EE949F74DB6FCEB8AD9274E9EDEFDEF2672C2D9A3649842654D22895B2`）；`--headless --quit-after 90` exit 0 / stderr 0 行（`logs\smoke_20261219_2051_stdout.log` / `_stderr.log`）。
- **文档**：`docs\m5b_dev_integration_report_20261219.md`、`docs\m5b_p3_report.md`、`docs\m5b_b1_report.md` §8、`handoff\m5b_arch_notes.md` §6、`handoff\dev_delivery_note_20261219.md`、本文件 §11；`handoff\gameplay.md` §3.1 追加 Config/SaveSystem 新接口。
- **遗留 / 待确认**：真实 Key 与真实网络延迟待实测（本轮全程 mock）；HUD 档位（省钱/标准/狂暴）、纯本地开关、人设切换按钮未接线（Manager/Director 方法已就绪）；`ai_config.mode` 仍 `local`；怪物→玩家难度双乘口径（`monster_damage_mult` 再 `damage_taken_mult`：hard ×1.56 / easy ×0.56 / normal 1.0）待策划确认；多槽位 / 联机 / Claude 原生 / 美术不在本轮。
## 12. 新版组装 + 试运行（2026-12-20 深夜跨 12-21，dev·阿码）

- **美术部署（完成）**：两份 `deploy_to_final.ps1 -Apply`（自动备份 `art\final_backup\20261220_233737_de_environment` 16 件、`20261220_233738_remaining_art` 31 件；de_environment 16 替换，remaining_art 31 替换 + 18 新增）；皮肤从 `art\raw\concept\companion_skins\<key>\` 复制 14 文件到 `art\final\art\skins\<key>_avatar.png / <key>_front.png`（archivist/scout/mechanic/crafter/explorer/botanist/survivalist）；`--headless --import` exit 0。`art\final\art\wl\player_sheet.png` 未替换；床按 bbox 62×51 判碰撞（`building.gd`）；人设卡框 256×320 固定、无纵向 9-slice。
- **策划数据接线（完成）**：`monster_anim.json` → `monster.gd / monster_manager.gd`（状态机帧时长、帧事件、M1 群仇 / M2 冲撞 / M3 二连、hitstun、knockback_mult、`EventBus.pack_call`）；`companion_skins.json` → 新 `scripts\ui\companion_skins.gd`（`CompanionSkins`）+ `scripts\ui\skin_card.gd`（`SkinCard`）+ `GameSettings.skin_id` + `settings_panel` 皮肤行 + `CompanionManager` 名称/`skin_id` 存档字段（`name / skin_id`；`get_effective_skin_id` 解析链 settings→存档→provider 默认映射；显示名只读解析禁入运行数据）；`ruin_decor.json` → 新 `scripts\world\ruin_decor_layer.gd`（`RuinDecorLayer`，`world.gd::get_ruin_decor_layer()`；纯视觉无碰撞，RuinDecals z −6 / RuinDecorYSort z −4；同键间距 DFS + 低密度保底 + 唯一命名；计数 decor column 3 / beam 2 / arc 2，decal holo 1 / panel 4 / pipe 2）。Config 新 getter：`get_monster_anim_config / get_monster_anim_global / get_monster_anim_def / get_companion_skins / resolve_skin_id / get_ruin_decor / get_ruin_decor_z`。
- **warp 同批升级**：`ai_config.whitelist` 15→16（含 warp）+ `action_schema.action.enum` 补 warp + `config.gd` `AI_REQUIRED_ACTIONS` 16 动作硬校验 + `acceptance_m2.gd` 白名单 16 断言 + `_selftest_assembly.gd` 反例断言；`ai_config.local_inference / compact / warp` 新节纳入 Config 校验（本地 1.5B / LocalBridge 运行时按 host 指示暂缓；ByokBridge B1 三键未动）。
- **验收**：`run_acceptance.ps1` 加第 ⑰ `_selftest_monster_anim.gd`（180s）、第 ⑱ `_selftest_assembly.gd`（240s）共 18 步；新增 `_selftest_assembly.gd` 100 断言。最终实跑 `logs\acceptance_20261221_001122.log` → `RUN_ACCEPTANCE: PASS`，**18 步 2138 断言 / 0 失败**（M1 256 / M2 378 / M3 art 47 / mouse 23 / world 32 / fx 34 / M4 play 149 / menu 80 / items 73 / terrain 109 / BRIDGE 235 / DATA 118 / P2 170 / AGENT 165 / RULES 96 / MONSTER_ANIM 73 / ASSEMBLY 100）；`logs\godot_stderr_20261221_001122.log` 515 行、各步 exit=0、未过滤 ERROR/WARNING 0 条（step2 402 / step3 49 / step13 18 / step14 28 为白名单预期，step17/18 均 0 行）。mock 冷启动 2 败（12-19 P0）本轮全量与 bridge 单跑均未复现（235/0、tries=1 attempts=1）。过程日志 `acceptance_20261220_235804.log`（首次全量，ObjectDB 2 泄漏已修）与 `acceptance_20261221_000130.log`（hud FILL_SRC 最终修正前）不作 PASS 引用。
- **导出 + 冒烟**：`build\ashland.exe` **127,947,456 B**（2026-12-21 00:14:38，SHA256 `A6D6B8E7323629FC9BB839D44D1E8F974FE6ED51A9E632E5870A6D096B750B24`），`logs\export_20261221_0014.log` exit 0 / stderr 0 B；`--headless --quit-after 90` **exit 0**、stdout 257 B / stderr 0 B（`logs\smoke_20261221_0014_stdout.log` / `_stderr.log`）。
- **试运行截图**：`screenshots\assembly_20261220\` 8 张（`01_menu_bg`、`02_skin_cards_7class`、`03_ruin_decor_zorder`、`04_campfire_flame_layers`、`05_budget_bar_dynamic(+closeup)` 35% 实测 39/111=0.351、`05b_budget_bar_dynamic_80(+closeup)` 80% 实测 89/111=0.802），脚本 `src\tools\capture_screenshots_assembly.gd`，逐张 Read 自检。HUD `BudgetBarControl`：整图绘制 + `EMPTY_SLOT_COLOR(122,96,58)` 盖平静态填充 + `FILL_SRC = Rect2(6,7,111,11)` 裁切；新增 `Hud.set_ai_budget(used, limit)`。
- **文档**：`handoff\dev_delivery_note_20261220.md`（交付沟通）、`docs\assembly_dev_report_20261220.md`（dev 报告）、本文件 §12。
- **遗留 / 待确认**：① monster_anim 的 `hitstop / screenshake / player_knockback` 纯视觉字段未接；② ruin_decor 口径由 dev 解释（`min_dist_cells` 按同键间距；`pollution_edge` 环带含 forest 格；低密度贴花加「≥1 件保底」）待策划确认；③ 皮肤概念图非透明底（白底圆盘），待美术透明底另开单；④ `settings_panel` 皮肤行后设置页未单独截图目检；⑤ `SkinCard.INNER_RECT` 为像素估算值；⑥ LocalBridge / 1.5B 按 host 指示暂缓，`ai_config.mode` 仍 `local`，ByokBridge B1 三键未动。
## 13. 全量对账 + 装配收尾（2026-12-21，dev·阿码）

- **host 反馈的 3 个问题（皮肤/主角图不可见、入口找不到、画面没变）**：① 队友皮肤上线：`companion_manager.gd` `_ensure_companion_portrait()` 在 `spawn_companion` 时创建子节点 `CompanionPortrait`（Sprite2D，头顶右上，≈38px），`_refresh_companion_skin` 缺节点自补建，`setup()` 连 `Settings.changed`（skin_id）→ 即时刷新；`settings_panel` 的「队友皮肤」行改为打开新 `scripts\ui\skin_picker.gd`（`SkinPicker`：7 张 `SkinCard` 256×320 原尺寸 + 顶部「自动」项 + 关闭按钮；点卡写 `settings.skin_id` 并高亮；Esc 自关；只在 `companion_skins.json` 的 7 个职业 key 内，不新增人设名）。② 主角形象上线：`art\raw\concept\player\{player_avatar,player_avatar_512,player_front}.png` 复制到 `art\final\art\player\`；新 `scripts\ui\player_art.gd`（`PlayerArt` 圆头像 168×168 / 立绘 250×600 / `DEFAULT_DISPLAY_NAME="幸存者"`）；HUD 左上等级条旁 `PlayerPortrait` 60×60；暂停菜单 `PlayerHeader`（`PlayerAvatar` 88×88 + `PlayerNameLabel`）+ 面板改 480×600（400,60）；`player_sheet.png` 未动。③ 入口可见化：HUD `EntryButtons/BtnInventory`（「背包 / 制作  Tab」→ `main.request_toggle_inventory()`）与 `BtnSettings`（「设置  Esc」→ `main.open_settings_in_game()`：开设置 + paused + `set_ui_blocked("settings")`，关闭自动恢复），均 mouse_filter=STOP 不穿透点地；常驻键位提示条 `KeyHintBar`「左键点怪攻击 · 点地移动 ｜ Tab 背包与制作 ｜ B 建造 ｜ Esc 暂停」；新手引导 `onboarding_seconds` 默认 0.0（不再 16s 自动消失），卡片加 `OnboardingCloseButton`「知道了（关闭提示）`，首次打开背包（false→true 跳变）自动消失，>0 仍按秒淡出（旧测试 0.2s 分支保留）。顺手修：暂停中 Esc 恢复（原 main PAUSABLE 收不到输入）→ `pause_menu._unhandled_input`（menu_layer=ALWAYS）发 `resume_requested`；`settings_panel._unhandled_input` Esc 关设置。
- **对账（基线 需求清单 v1.0）**：有 — 移动/采集/建造/快捷栏/状态/昼夜/存档/主菜单/死亡复活/天赋/怪物AI；本轮补齐 — 战斗攻击提示、背包、合成、设置、队友(G)皮肤、新手引导、主角形象、暂停 Esc；半有 — 地表（M4 shader 接管但仍是 128px 旧平贴图）；无 — 净化装置(P0)、怪物攻击建筑/拒马(P1)、弓箭、局域网联机(P1)。详见 `handoff\dev_delivery_note_20261221.md` §一/§四。
- **验收**：`_selftest_assembly.gd` 新增 ⑦ 段（100→**148** 断言，覆盖本轮全部改动）；全量 18 步 `logs\acceptance_20261221_012046.log` → **RUN_ACCEPTANCE: PASS，2186 断言 / 0 失败**（M1 256 / M2 378 / M3art 47 / mouse 23 / world 32 / fx 34 / M4play 149 / menu 80 / items 73 / terrain 109 / BRIDGE 235 / DATA 118 / P2 170 / AGENT 165 / RULES 96 / MONSTER_ANIM 73 / ASSEMBLY 148）；`logs\godot_stderr_20261221_012046.log` 515 行（白名单预期同前：step2 402 / step3 49 / step13 18 / step14 28；step8/9/10/11/17/18 新增改动点 0 行）。mock 预热 tries=1 attempts=1 61ms。
- **导出 + 冒烟**：`build\ashland.exe` **128,375,680 B**（2026-12-21 01:24:46，SHA256 `A4E0FF72D2807E3F1DDF552EDBA541490CB872A070B87B93F7EF0B157604CC2E`），`logs\export_20261221_0124.log` exit 0 / stderr 0 B；`--headless --quit-after 90` exit 0、stdout 257 B / stderr 0 B（`logs\smoke_20261221_0124_stdout.log` / `_stderr.log`）。
- **截图**：`screenshots\closeout_20261221\` 4 张（`01_main_menu.png`、`02_hud_portrait_buttons.png`、`03_skin_picker.png`、`04_companion_portrait.png`），脚本 `src\tools\capture_screenshots_closeout.gd`（真实点击 HUD 设置→SkinButton→scout 卡→返回），逐张 Read 自检。
- **文档**：`handoff\dev_delivery_note_20261221.md`（对账简表 + 改动 + 实跑证据 + 缺件清单）、本文件 §13。
- **缺件（非 dev）**：美术 — F 组去格子感地表 48 件、A 组角色动作图集（6×5 旧图集）、怪物战斗精灵图（5 怪仍旧图，rework 只有概念图）、透明底抠图（皮肤/主角圆头像白底）；策划 — 净化装置(P0)数据、弓箭、怪物攻击建筑/拒马(P1)规则；dev 自列 — 局域网联机(P1)未实现，净化装置等数据到位后仍需 dev 实现。

## 14. 策划席交接与对账（2026-12-21 上午，planner 新任）

- **缺件清单⑤⑥⑦已补**（见 §13 之后落盘的 `handoff\change_order_20261221_siege_purifier_bow.md`）：净化装置/弓箭/兽甲衣/石墙/拒马/怪物攻建筑数据+规则（siege.json + rules_siege.gd），数值逐条对需求 v1.1 原文；美术清单增 §L（P0-2：F48/A 图集/怪物战斗图集 5/透明底 9/新建筑 3+图标 6，规格逐条写死）；placeholder/ 9 张纯色临时占位为策划越权放行（仅解锁链路，§L5 成品覆盖后退役）。
- **当前仓库状态：M1/M2 验收为红（预期）**。上批新增数据撞破 acceptance_m1/m2 写死数量断言，实跑 M1 FAIL 3（items 25→29、recipes 15→19、buildings 6→9）；升级变更单 `handoff\change_order_20261221_acceptance_counts_and_confirm.md` 已出，dev 升级断言+复跑后出新基线。`_selftest_rules.gd` 112/0、Config 校验 0 错。
- **策划已拍板**：难度双乘 hard ×1.56 确认为设计意图；ruin_decor dev 解释接受（保底件限 decal）；皮肤白底等美术 §L4。
- **会议服务**：127.0.0.1:8765 上午实查拒绝连接，恢复后补发言。
- **策划下一步**：① 等 dev 出 M3 实现与新基线；② 美术 §L P0-2 候选包验收；③ requirements P0/P1 逐条勾对表已立（planner_comm_20261221_gap_fix.md），每批交付附勾对。