# S0 交付回执 · WP9a（不接 LLM 的 15 分钟裸手工首夜 dry-run + 最小美术垂直切片）

日期：2026-12-22　执行位：工程执行代理（o_000bZHWiXH6）　依据：`handoff/s0_wp9a_kickoff_20261222.md`（含 2592cdd 地表修订）；`handoff/art_wp9a_vertical_slice_map_20261222.md`（12-22 v2 白名单）；`handoff/art_wp9a_terrain_combo_20261222.md`（地表底图接口口径）

> **一句话结论**：**Part B 最小美术垂直切片完成**——12-22 v2 白名单 18 件 + 烘焙总图 1 件入库（19 png + .import），地表层做成「可换一张底图」接口（`s0_art_ground.json` 现为 `mode=single`，图到位只换文件不改代码），`wp9a_art_test` **PASS 57 / FAIL 0**，wp0–wp8 回归 **8 项全过**（stderr 全 0 B）；**Part A 15 分钟裸手工首夜 dry-run 实跑完成**（墙钟 **905.3 s**、46 步、exit 0、err 0 B、framework_log 77 行 0 非法，8 张 1280×720 截图）→ `handoff/wp9a_dryrun_findings.md`（F-01…F-15 + S0-01…S0-10 现状对照表）。**裸手工首夜能走完全程但走不「完整」**：无夜色、HUD 天数写死、低温 33 ℃ → hp 0 无死亡结算、腐犬无 AI、采集不产出、无吃/无合成/无火把营火。S0-01…S0-10 正式定义仓库缺，findings 已注明「定义缺口，须 GLM 补」。**WP9 开工令先 hold**（见 `handoff/s0_wp9_hold_inputs_20261222.md`），本单收尾后不自行开 WP9。

```
S0 交付回执（WP9a）
- 可玩包路径：build/stage_S0/（属 WP10，本轮未做）；工程入口 project/godot，主场景 scenes/main.tscn 已接 v2 美术切片
- 门禁材料：project/qa/gates/S0_WP9a_20261222/（共 76 文件 / 15 770 538 B：wp9a_art_test PASS 57 / FAIL 0；wp9a_capture 5 张截图 + layout json；wp9a_dryrun 墙钟 905.3 s / 46 步 / 8 张 1280×720 截图 / 77 行 framework_log / 91 心跳；regress/ 8 项全过）
- 失败样本：project/qa/failures/（本批新增 2 份：S0_WP9a_dryrun_run1_testside_red.txt、S0_WP9a_art_run1_testside_red.txt；盘上累计 45 文件；不删）
- 文件 diff：见 §4（本 commit `feat(wp9a)` 单 commit）
- 未做项：WP9 / WP10 / WP8 补跑 soak 未动；未动 s0_*/s1_* 表值、pool_sentences.json、s1_mood.json、s1_buildings.json、art/、build/；营火/火把/背包合成 UI/建造链/其余 4 怪未接（白名单外）
- 已知缺陷：15 条发现（F-01…F-15）+ 8 条口径/实现说明（见 §6）；三问（F-07 首夜死亡、F-09 200 ms 边界、F-10 nightfall 时长）交复核/GLM 裁
```

## 1. 对应条目（开工令 Part A / Part B + 2592cdd 地表修订逐条 → 实现位置 → 实测证据）

### 1.1 Part A · 不接 LLM 的 15 分钟裸手工首夜 dry-run

| # | 条目（开工令） | 实现位置 | 实测证据 |
| --- | --- | --- | --- |
| A1 | **只走玩家键鼠输入通道**：InputEventKey / InputEventMouseButton / InputEventMouseMotion → `Input.parse_input_event` → InputMap；禁 ai_ops / runner / set_macro / world.apply_* 绕过输入 | `tests/wp9a_dryrun.gd`（`_key / _click_at / _move_to / _walk_near`；全文 `parse_input_event` 6 处；`ai_ops\\|macro_runner\\|set_macro\\|apply_*` 仅 1 处命中＝第 8 行注释，0 调用） | `wp9a_dryrun_summary.json::mode`：`llama_started=false, manual_submit=true, aliveness_enabled=false, status_ticker_enabled=true, stamina_enforced=true, windowed=true`；`llama.pid exists=false`、`proc_manager.state=idle`；观测只读 EntityAPI/HUD/EventV0 字段 |
| A2 | **≥900 真实秒，完整首夜路径**：采集 → 拾取 → 快捷栏 → 右键取消 → 腐犬 → 吹哨/指向/轮盘 → 锁定 → 点地移动 → nightfall → 入夜守候 → 天亮 → 第 2 天 | `tests/wp9a_dryrun.gd`（46 步） | 墙钟 **905 315 ms（905.3 s）**，game time 904.42 s，**exit 0**，err **0 B**；46 steps / **91 heartbeats** / 8 shots；`meets_900s=true`；`wp9a_dryrun_exit.txt`＝`EXITCODE=0` |
| A3 | **不硬造：缺的功能不绕，照实记问题清单** | `handoff/wp9a_dryrun_findings.md`（F-01…F-15） | 不启用 ai_ops/macro runner/aliveness；`ok=false` 步骤 2 条（试吃无入口 n=15、hp 0 无死亡 n=38）如实留；其余 44 步 ok=true 为「输入被执行」而非「功能存在」 |
| A4 | **`wp9a_dryrun_findings.md`**：表格式 `id \\| 步骤 \\| 现象 \\| 证据(t_ms/日志行/截图) \\| 归因 \\| 建议归属` + S0-01…S0-10 对照表（具备/缺/半） | `handoff/wp9a_dryrun_findings.md` | F-01…F-15 共 15 行；S0-01…S0-10 对照表 10 行（◐/✗/○ + 定义缺口行）；§1.1 首夜体温/生命曲线；§3 已跑通清单 |
| A5 | **证据**：summary/steps json、≥3 张 1280×720 截图、framework_log 导出 11 字段 0 非法 | `tests/wp9a_dryrun.gd::_write_outputs` | `wp9a_dryrun_summary.json` / `_steps.json` / `_heartbeats.json` / `_framework_log_rows.jsonl`（**77 行原样行**，字段序 `ts,tick,stage,evt,actor,target,src,tok_in,tok_out,lat_ms,result`，0 非法：`input`40 + `action`34[player 15 + partner 19(ok 13/interrupt 5/timeout 1)] + `nightfall`2 + `hp_low`1；无 hurt/threat_touch/model_call）；8 张 `wp9a_dryrun_0{1..8}_*.png` 均 1280×720（`shots[].err=0`） |
| A6 | **「搭子首个可见变化」200 ms 口径测量** | `wp9a_dryrun.gd::reaction_ms`；`event_v0.gd::note_input / input_ack_log` | 22 个样本（17 点击 + 4 按键 + 1 nightfall 等待窗）→ 有效 21 个：**17 个 ≤200 ms**（13 点击 8–134 ms + 4 按键 83–85 ms），**4 个 >200 ms**（417/436/500/751 ms，均为「已朝向 + 上一气泡 900 ms 未到期」→ `ack_text=""`）；nightfall 2000 ms 为等待起点误差（事件自身 `lat_ms=0`）；`input_ack_log` 41 条 = turned 8 + ack 13 + 无新反应 20 → **F-09 交复核裁口径** |
| A7 | **首夜曲线实测**（体温/生命/hp 0/天亮回血/第 2 夜） | 代码现状；findings §1.1 | temp 50.8 s 封顶 37.5 → 入夜 −0.05/s：350.1 s 34.99（frostbite −1hp/10s）→ 370.1 s 33.99（hp 97.9，severe −1/s）→ 390 s 33.0（min clamp）→ 438.0 s hp 30（hp_low，lat_ms=1，气泡「你血太低，不能再打了。」）→ 468.8 s **hp 0**（无死亡面板/重生，按 D 250 ms 仍能移动 95.3 px，场景节点数 17）→ 480 s day_index=2 → 白天 630.8 s 起（hunger 66>60, temp≥36）从 0 回血→ 810.8 s 36.0 → 第 2 夜 890.9 s 又 0；搭子镜像逐点相等 |
| A8 | **事件实测**：nightfall×2、hp_low×1；`event_end_log` | `event_v0.gd` | nightfall@241.47 s（`lat_ms 0`，气泡 2400 ms，「天要黑了，六十秒内回营地。」）与 @721.98 s（「太阳快落了，别再走远。」）；hp_low@439.6 s（气泡 2200 ms）；`event_end_log`：nightfall 2416/2418 ms 后 `reason=bubble_expired, end_macro=M_FOLLOW`（M_RETURN 只 2.4 s）→ **F-10 交 GLM 口径** |

### 1.2 Part B · 最小美术垂直切片（12-22 v2 白名单）

| # | 条目（白名单 / 修订） | 实现位置 | 实测证据 |
| --- | --- | --- | --- |
| B1 | **白名单 18 件 v2 资产入库**（只接：tree/rock/grass、shadow_*、player/companion/dog sheet、5 材料图标；camp 地表） | `project/godot/assets/jintu/{terrain,props,sheets,fx,icons}/` 19 png + 19 `.import`；`project/config/asset_sources.json` 加 18 条 `group=wp9a_v2_whitelist` | `wp9a_art_test.out.log` A 段：18 件存在、sha256 与 source 一致；`asset_sources.json` 18+1 条 `source` 前缀核对；`--import` exit 0 |
| B2 | **地表底图「可换一张」接口**（2592cdd）：`ground: {mode: "single"\\|"tile", path, rect}`；single＝1 张底图贴满 `PLAY_RECT 1216×520`；tile 只是占位，**代码不写死平铺**；换图只换文件不改代码 | `project/config/s0_art_ground.json`（`rect=[32,112,1216,520]`、`mode="single"`、`path=res://assets/jintu/terrain/wp9a_camp_baked_1216x520.png`、`placeholder=false`、`placeholder_path=…ground_camp_trampled_512.png`、`single_target_source_px=[2432,1040]`、`single_target_import_px=[1216,520]`）；`systems/world.gd::_load_ground_cfg / ground_mode / _ground_tex / _ground_rect / ground_draw_info / _draw` | 烘焙总图 `wp9a_camp_baked_1216x520.png`（1216×520 RGBA 1 103 726 B，sha256 `73bd7d0b…`，源 `art/raw/candidates_v2/20261222_s1_wp9a_terrain_pack/final/art/jintu/terrain/`；母版 2348×1004 未拷）→ `asset_sources.json` 1 条 `group=wp9a_v2_terrain_baked`；A/B 段：总图尺寸、`ground_draw_info().mode=single`、`path` 来自 config、`rect==PLAY_RECT`；E 段：**tile 回退**、**single 换图模拟**、`_load_ground_cfg()` 还原全过 |
| B3 | **渲染层**：y-sort、AO 落影、脚底锚点、树变体、贴图对象 | `systems/jintu_art.gd`（`TARGET_H tree104/rock28/grass20/item15`、`TARGET_ACTOR_H 48`、`TARGET_HOUND_W 46`、`FEET_OFF{tree18,rock15,grass11,item10,threat15,player15,partner15}`、`fit_prop / fit_shadow / prop_path / shadow_path_for`、SHEET_PLAYER/COMPANION cell 72×88 anchor(36,84)、SHEET_HOUND cell 64×48 anchor(32,42)）；`systems/jintu_actor_sprite.gd`（class_name JintuActorSprite extends Sprite2D：`setup / set_base / play_once / _apply_frame / _process`）；`entities/world_object.gd::_build_art`（"AO"/"Sprite"/"Sheet" 节点；tree 变体 `(n-1)%3`→ tree_01 a_tall / 02 b_wide / 03 c_cluster / 04 a_tall；threat→actor+hound+shadow_soft 宽 44）；`entities/player.gd`、`entities/partner.gd`（base 按 `_macro`：M_GATHER/M_FEED→gather、M_ATTACK→attack、其余 walk/idle；attack→play_once 420、interact→gather 420；气泡画在 Sprite 上层）；`scenes/main.tscn`（Main / World / Entities 三个 Node2D `y_sort_enabled=true`） | 离线 PASS：FEET_OFF/TARGET 精确、`fit_prop` 8 例、`fit_shadow` 3 例、tree 变体、actor scale/锚点/region/play_once/set_base；场景：14 物件、`hit_radius`（tree26/rock24/grass18/threat20/item15）**不变**、tree_01..04 贴图名、player/partner art、玩家 attack→idle、D 180 ms→walk、松键→idle、partner M_GATHER→gather、work 姿态 dy∈(0,2] 且 pos 不变、apply_attack 腐犬 hit→idle+modulate 复位、apply_interact 提亮→复位。实拍：`wp9a_cap_04_zoom_anchor_ao.png`（800×520 放大）+ AO 像素实测变暗（rock_02 AO 55.59 vs 旁 61.98；item_stone 57.34 vs 59.95） |
| B4 | **HUD 5 材料图标**（白名单 icons：berry/wood/grass/stone/flint） | `ui/hud.gd`（hotbar slot 加 "Icon" TextureRect 24×24 pos(4,29)） | E 段：HUD 5 图标 key 序 berry/wood/grass/stone/flint；槽数 8；`hotbar_label(wood)=菌材`、`hotbar_label(grass)=菌丝`；截图 `wp9a_dryrun_01_open.png` 底栏 8 槽 5 图标（1 火把×0, 2 营火×0, 3 孢果×2, 4 菌材×1, 5 菌丝×0, 6 焦壳×1, 7 荧石×0, 8 空×0） |
| B5 | **不接清单遵守**：不接营火/火把/背包合成 UI/建造链/其余 4 怪；动态暖光/Light2D 等营火系统本单不做；崖壁/边缘独立 sprite 不得改 PLAY_RECT / hit_radius / 测试坐标 | — | `wp9a_art_test` 旧方向扫描 token（拼接构造，跳过 asset_sources.json，扫 **79 文件**）**0 命中**；`res://assets` 下只有 fonts + jintu；`PLAY_RECT` 未改；无新增 Light2D/PointLight；未动 `s0_*`/`s1_*` 表值、`pool_sentences.json`、`s1_mood.json` |
| B6 | **双数值真源**：`src/data` 运行期读取 0 | 同上 | 旧方向扫描 token 含 `src/data`、`src/assets`、`_old_m2`、`_art_raw` → 0 命中 |
| B7 | **新测试 + 截图脚本** | `tests/wp9a_art_test.gd`（419 行，headless，`--evidence=`）、`tests/wp9a_capture.gd`（177 行，窗口模式，`--evidence=`） | `wp9a_art_test.out.log`：**PASS 57 / FAIL 0**（err 0 B）；`wp9a_capture`：5 张 PNG（`wp9a_cap_01_day_first_screen.png`、`_02_after_gather`、`_03_night`、`_04_zoom_anchor_ao`、`_05_threat_attack`）+ `wp9a_art_layout.json`，`wp9a_capture.err.log` 0 B |
| B8 | **回归**（最终代码上重跑，带 `--evidence=` 落 `regress/`） | — | wp0_smoke **26/0**、wp1_input_test **92/0**、wp4_gate_test **40/0**、wp5_macro_test **105/0**、wp6_fallback_test **148/0**、wp6_5_ai_ops_test **96/0**、wp7_direct_test **43/0**、wp8_aliveness_test **155/0**；**8 项 exit 0、stderr 全 0 B**（`regress/_regress_result.txt`） |

### 1.3 framework_log 导出核对

- 实跑写入 `project/logs/framework_log/2026-12-22.jsonl` 的 77 行（lines 18758→18835），导出文件 `wp9a_dryrun_framework_log_rows.jsonl` 为**原样行**（不做 JSON 重序列化，避免 int→float）：字段序 `ts,tick,stage,evt,actor,target,src,tok_in,tok_out,lat_ms,result`，**0 非法**。
- 分账：`input` 40（player/rule/ok）+ `action` 34（player 15 + partner 19：ok 13 / interrupt 5 / timeout 1）+ `nightfall` 2 + `hp_low` 1；**无 `hurt`、无 `threat_touch`、无 `model_call`**（F-11：腐犬无 AI 故无受击事件）。
- 导出方式说明：实跑后改了 `wp9a_dryrun.gd::_write_outputs` 为原样行导出（只影响导出格式，不动逻辑；`--check-only` exit 0），残留的 jsonl 已用 Python 改写为原样行，与实跑写入的 framework_log 逐行一致（见 §6-7）。

## 2. 可玩包路径 / 复跑命令

- 可玩包：`build/stage_S0/` 属 WP10，本轮未做；工程入口 `project/godot`，主场景 `scenes/main.tscn`。
- 复跑命令（PowerShell；`$g="D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe"`、`$gd="D:\GameDev\project\ashland\project\godot"`、`$ev="D:\GameDev\project\ashland\project\qa\gates\S0_WP9a_20261222"`）：
  - 导入：`& $g --headless --path $gd --import`（exit 0）
  - 离线美术测试（约 10 s）：`& $g --headless --path $gd --script res://tests/wp9a_art_test.gd -- --evidence=$ev` → `PASS 57 / FAIL 0`
  - 截图（窗口 1280×720，约 15 s）：`& $g --path $gd --script res://tests/wp9a_capture.gd -- --evidence=$ev` → 5 PNG + `wp9a_art_layout.json`
  - **15 分钟 dry-run**（窗口模式，**分离启动**，勿与长命令同 job）：`& $g --path $gd --script res://tests/wp9a_dryrun.gd -- --evidence=$ev --with-status-tick`（本身约 15 min；实际用 `Invoke-CimMethod Win32_Process Create` 起 cmd 包装重定向 + 写 `EXITCODE`，见 `C:\Users\86182\AppData\Local\Temp\wp9a_dryrun_launch.cmd`）→ 墙钟 905.3 s，exit 0
  - 回归：`tests/<name>.gd --headless --path $gd --script res://tests/<name>.gd -- --evidence=$ev\regress\<name>`（8 项，驱动脚本 `C:\Users\86182\AppData\Local\Temp\wp9a_regress.ps1`）
  - 语法检查：`& $g --headless --check-only --script res://tests/wp9a_dryrun.gd`（exit 0）

## 3. 证据路径（`D:\GameDev\project\ashland\project\qa\gates\S0_WP9a_20261222\`，共 76 文件 / 15 770 538 B）

- Part B 离线：`wp9a_art_test.out.log`（PASS 57 / FAIL 0）、`wp9a_art_test.err.log`（0 B）、`wp9a_art_test.json`
- Part B 截图：`wp9a_cap_01_day_first_screen.png`、`wp9a_cap_02_after_gather.png`、`wp9a_cap_03_night.png`、`wp9a_cap_04_zoom_anchor_ao.png`（800×520 放大）、`wp9a_cap_05_threat_attack.png`、`wp9a_art_layout.json`、`wp9a_capture.{out,err}.log`（err 0 B）
- Part A dry-run：`wp9a_dryrun.out.log`、`wp9a_dryrun.err.log`（0 B）、`wp9a_dryrun_exit.txt`（`EXITCODE=0`）、`wp9a_dryrun_summary.json`（mode / steps 46 / heartbeats_count 91 / shots 8 / reaction_ms / click_log / input_ack_log / event_log / event_end_log / framework_log / bag_final / final_snapshot）、`wp9a_dryrun_steps.json`、`wp9a_dryrun_heartbeats.json`、`wp9a_dryrun_framework_log_rows.jsonl`（77 行）
- Part A 截图 8 张（均 1280×720）：`wp9a_dryrun_01_open.png`、`_02_hover_grass.png`、`_03_nightfall.png`（240.04 s）、`_04_night_cold_hp_low.png`（438.0 s）、`_05_hp_zero_no_death.png`（468.0 s）、`_06_day2.png`（480.05 s）、`_07_nightfall_day2.png`（720.04 s）、`_08_end.png`（904.42 s）
- 回归：`regress/{wp0_smoke,wp1_input_test,wp4_gate_test,wp5_macro_test,wp6_fallback_test,wp6_5_ai_ops_test,wp7_direct_test,wp8_aliveness_test}/{out.log,err.log,+evidence}` + `regress/_regress_result.txt`（8 行全 PASS）

## 4. 文件 diff（相对 HEAD `c279576`）

本 commit `feat(wp9a): …` 单 commit：**136 文件**（`git diff --cached --name-only` 核对后提交；`git show --stat HEAD` 为准）：

- **改动（M，7）**：`project/config/asset_sources.json`（+19 条：18 `wp9a_v2_whitelist` + 1 `wp9a_v2_terrain_baked`，整文件格式统一 +167/−15）、`project/godot/entities/{partner,player,world_object}.gd`、`project/godot/scenes/main.tscn`（+3：3 个 Node2D y_sort）、`project/godot/systems/world.gd`、`project/godot/ui/hud.gd`（+14）—— git diff --stat：`7 files changed, 461 insertions(+), 35 deletions(-)`
- **新增（A）**：
  - `project/config/s0_art_ground.json`（1211 B）
  - `project/godot/systems/jintu_art.gd`（4861 B / 127 行）+ `.uid`、`systems/jintu_actor_sprite.gd`（2872 B / 85 行）+ `.uid`
  - `project/godot/assets/jintu/**`：19 png + 19 `.import`（fx×4 shadow_building/rock/soft/tree；icons×5 berry/flint/grass/stone/wood；props×5 grass/rock/tree_a_tall/tree_b_wide/tree_c_cluster；sheets×3 companion/monster_wasteland_dog/player；terrain×2 ground_camp_trampled_512 + wp9a_camp_baked_1216x520）
  - `project/godot/tests/wp9a_art_test.gd`（24 503 B / 419 行）+ `.uid`、`tests/wp9a_capture.gd`（8627 B / 177 行）+ `.uid`、`tests/wp9a_dryrun.gd`（42 344 B / 751 行）+ `.uid`
  - `project/qa/gates/S0_WP9a_20261222/**`（76 文件 / 15 770 538 B）
  - `project/qa/failures/S0_WP9a_dryrun_run1_testside_red.txt`、`project/qa/failures/S0_WP9a_art_run1_testside_red.txt`
  - `handoff/wp9a_dryrun_findings.md`、`handoff/s0_dev_receipt_WP9a.md`（本文）
- **未纳入（非本单/禁碰）**：`project/config/s1_buildings.json`、`project/config/s1_mood.json`（GLM 工作区改动，禁止 add）、`project/godot/tests/wp5_macro_test.gd.uid`、`art/raw/**`、`contracts/art_*`、`handoff/art_*.md`、`handoff/comm_*.md`、`project/qa/gates/S0_WP*_reviewer/`、`build/`

## 5. 失败样本（`project/qa/failures/`，盘上累计 45 文件；本批新增 2 份，不删）

1. `S0_WP9a_dryrun_run1_testside_red.txt` —— dry-run 第 1 次（21:54:11）：`_wait_time_s` 默认 `wall_cap_ms=60000` 使 238 s 等待在 time_s 102.7 s 提前返回 → STEP 31 空事件；进程在 ~120 s 被同 job 的 TaskStop 误杀（外因）。修法：`wall_cap_ms` → 300000；改用 WMI `Win32_Process Create` 分离启动；21:57:49 重跑 905.3 s 成功。
2. `S0_WP9a_art_run1_testside_red.txt` —— Part B 施工期 4 条红项按修复记录还原：R1 旧方向扫描自命中（token 拼接构造 + 跳过 asset_sources.json，复测 0/79）；R2 `player.gd` `_moving_frame` 在 `_process` 清零致 walk↔idle 每帧闪烁（改物理帧维护）；R3 地表先 `mode=tile` 占位 → 改 `single` + 拷总图 + `--import`；R4 烘焙总图交付后 `wp9a_capture` 未重跑（仅渲染，结论由 dry-run 夜段截图维持）。

## 6. 已知缺陷 / 口径约定（编号列表，含复现）

1. **无夜色表现、无 severe 视野压暗**（F-06）：夜段截图 `wp9a_dryrun_04_night_cold_hp_low.png`（438 s，体温 33.0 ℃）与白天 `wp9a_dryrun_01_open.png` 观感一致；`s0_status.json` `severe_extra` 的「视野边缘持续压暗」在代码中无实现。归属 S0-06 → WP9。
2. **HUD 天数写死**（F-08）：`hud.gd:91` `_day_label = _mk_label(top, "第 1 天 · 白昼", Rect2(510,6,260,26), 18, …)` 从不更新；day_index=2、tod=438 s（夜）仍显示「第 1 天 · 白昼」。归属 S0-06 → WP9。
3. **首夜低温必死 + hp 0 无死亡结算 + 白天自动回血**（F-07，交 GLM/host）：无火源时温度 350.1 s <35、370.1 s <34、390 s 触底 33.0、468.8 s hp 0；hp=0 后无死亡面板/重生（`death_panel.txt` 未被调用），按 D 250 ms 仍移动 95.3 px；白天 hunger>60 且 temp≥36 时从 0 回血到 36（810.8 s）。归属 S0-02/S0-03。
4. **腐犬无 AI**（F-05/F-11/F-15）：贴到 1.72 m（< aggro 4 m）干等 4 s 位移 0、hp 100→100、无 `threat_touch`/`hurt` 行；2 刀（60→30→0）可击杀但无掉落（`s0_threat.json` 无 `death_yield`，口径如此）。归属 S0-07。
5. **采集不产出 bag**（F-01，排 WP9 第一项）：`world.gd:93–104 apply_interact` 仅 `remaining -= amount` 不写 bag；grass_01×2、rock_01×3、tree_01×1、grass_03×2 后 bag 的 grass/stone/wood 仍 0（与 `s0_resource_nodes.json` `yield_per_action` 不符）；搭子采完 tree_03 同样无产出（F-14）。归属 WP9 / S0-01。
6. **保底掉落物只落 2 件**（F-02）：`api.count()==16`，表列 8 件 ground_items 缺 6 件（flint×2 / wood×2 / grass×3）。归属 WP9 / S0-01。
7. **无玩家吃/使用入口**（F-03）：InputMap 非 ui_ 动作 20 条无 use/eat；选中槽 3「孢果」后试 E/B/I/C/R/Enter 均只回 HUD 反馈、bag 不变。归属 S0-04/05 + 键位（GLM）。
8. **火把/营火快捷栏选中无效、无合成、无放置**（F-04）：按 1/2 只切选中并回 HUD 反馈；无合成界面；无放置入口。归属 S0-05/08。
9. **体力无感**（F-12）：全程最低 89.8（regen 3/s），未到 `block_below 25`；软观察记 GLM。
10. **无存档/重开**（F-13）：无 UI/键位。归属 WP9–WP10。
11. **200 ms 口径边界**（F-09，交复核）：有效 21 个样本中 17 ≤200 ms、4 次 >200 ms（417/436/500/751 ms，均为「已朝向 + 上一气泡 900 ms 未到期」→ `input_ack_log` 41 条里 20 条无新可见反应 `ack_text=""`）；根因 `event_v0.gd:376 note_input`：未转向且 `not bubble_is_override()` 才 `pool.say("idle","input_ack")`。若要求「任一有效输入 ≤200 ms 必有新可见反应」→ WP9 小修。
12. **nightfall 反射只持续 ~2.4 s**（F-10，交 GLM 口径）：`event_end_log` 显示 nightfall 2416/2418 ms 后 `reason=bubble_expired, end_macro=M_FOLLOW`（M_RETURN 只 2.4 s，未等到 60 s 入夜）；`event_v0.json` 无 M_RETURN 持续时长字段。
13. **S0-01…S0-10 正式定义不在仓库**：findings 对照表按零散线索（S0-03 死亡面板、S0-04/05 背包/制作键位、S0-07 红圈预警、S0-08 放置营火、S0-09 200 ms 口径、S0-01 保底物资）标注，S0-02/06/10 无线索 → 已标「定义缺口，须 GLM 补」。
14. **dry-run 导出补丁**：实跑后改 `wp9a_dryrun.gd::_write_outputs` 为原样行写 `wp9a_dryrun_framework_log_rows.jsonl`（实跑版曾 `JSON.parse` 后重序列化致 int→float）；残留文件已用 Python 改写为 `2026-12-22.jsonl` lines[18758:] 的 77 行原样行，字段序与实测一致；`--check-only` exit 0。**本次未重跑 15 分钟**（逻辑零改动）。
15. **`ground_draw_info()` 仅测试用**；地表配置 `rect` 与 `PLAY_RECT` 耦合于 `s0_art_ground.json`，改 `PLAY_RECT` 须同步改该配置（WP9a 未改 `PLAY_RECT`）。
16. **`wp9a_art_test`/`wp9a_capture` 在烘焙总图接入后未重跑全部截图**：`wp9a_cap_*` 为总图接入前（tile 占位期）渲染截图；总图接入后的实拍见 `wp9a_dryrun_0{1..8}_*.png`（8 张，含 `s0_art_ground.json mode=single`）。若需 `wp9a_cap_*` 与 current 配置一致，重跑 `wp9a_capture.gd` 即可（约 15 s）。

## 7. 汇总（真实数字，无占位符）

- 资产：v2 白名单 18 件 + 烘焙总图 1 件 = **19 png / 19 `.import`**；`asset_sources.json` 新增 **19 条**（18 `wp9a_v2_whitelist` + 1 `wp9a_v2_terrain_baked`）；`--import` exit 0
- 地表接口：`s0_art_ground.json` `mode="single"`、`rect=[32,112,1216,520]`、`path=res://assets/jintu/terrain/wp9a_camp_baked_1216x520.png`（1216×520，1 103 726 B，sha256 `73bd7d0b…`）；tile 回退 + single 换图模拟 PASS
- `wp9a_art_test`：**PASS 57 / FAIL 0**（err 0 B）；旧方向扫描 **0/79 文件**
- `wp9a_capture`：5 PNG + `wp9a_art_layout.json`（err 0 B）；AO 实测变暗（55.59 vs 61.98 / 57.34 vs 59.95）
- 回归：**8/8 PASS** — wp0 26/0（8513 ms）、wp1 92/0（8027 ms）、wp4_gate 40/0（1819 ms）、wp5 105/0（42375 ms）、wp6 148/0（137702 ms）、wp6.5 96/0（26284 ms）、wp7 43/0（113669 ms）、wp8 155/0（2168 ms）；stderr 全 0 B
- dry-run：墙钟 **905 315 ms（905.3 s）**，game 904.42 s，**exit 0**，err **0 B**；**46 steps / 91 heartbeats / 8 shots（1280×720）/ framework_log 77 行（0 非法）**；`mode`：`llama_started=false, manual_submit=true, aliveness_enabled=false, status_ticker_enabled=true, stamina_enforced=true, windowed=true`
- 首夜曲线：temp 37.5 封顶 → 入夜 −0.05/s → 34.99@350.1 s → 33.99@370.1 s（hp 97.9）→ 33.0@390 s → hp 30@438.0 s → **hp 0@468.8 s（无死亡结算，仍可行动）** → day2@480 s → 白天回血至 36.0@810.8 s → 第 2 夜 hp 0@890.9 s
- 事件：`nightfall`×2（lat_ms 0）、`hp_low`×1（lat_ms 1）；`hurt`/`threat_touch`/`model_call` = 0
- 反应：有效 21 样本中 **17 ≤200 ms**（13 点击 8–134 ms + 4 按键 83–85 ms）、**4 >200 ms**（417/436/500/751 ms）；`input_ack_log` 41 = turned 8 / ack 13 / 无新反应 20
- 代码改动：**+461 / −35**（7 个已跟踪文件）+ 新增 2 个系统脚本（127 + 85 行）+ 3 个测试脚本（419 + 177 + 751 行）+ 1 个配置 + 19 png/`.import` + 证据 76 文件 + 失败样本 2 份 + 2 份 handoff
- 失败样本：本批 2 份；盘上累计 **45 文件**