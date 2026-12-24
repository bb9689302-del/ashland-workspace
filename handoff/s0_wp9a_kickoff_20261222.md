# S0 · WP9a 开工令（裸手工 15 分钟首夜 dry-run + 最小美术垂直切片）

> 修订（2026-12-22 晚）：地表改「单张底图接口」——不硬上 4 层 shader；当前 camp 平铺仅占位、代码不写死平铺；美术烘焙总图（2× 源 + 1× 导入）到位后只换文件（依据 handoff\art_wp9a_terrain_combo_20261222.md）。

日期：2026-12-22　依据：`04_审计\46_拍板_初版开工前_20261222.md`（大肥鱼代 host）；`handoff\art_wp9a_vertical_slice_map_20261222.md`（豆包）；`04_审计\42_回执_DeepSeek_开工前会诊_20261222.md`；施工单新增 WP9a 行。

**前提：WP8 先 commit 落定再做 WP9a（不混 commit）。顺序：WP8 → WP9a → WP9（S0-01…S0-10 收口）→ WP10（打包）。**

## 〇、纪律

- 单独 commit（`feat(wp9a): …`）、单独回执 `handoff\s0_dev_receipt_WP9a.md`、证据 `project\qa\gates\S0_WP9a_20261222\`、失败样本 `project\qa\failures\`。
- `git add` 只加本单文件，`git diff --cached --name-only` 核对再 commit；回执 §7 当场填真实数字；`.uid` / `.import` 生成物随新文件一起入库（别再漏）。
- **双数值真源**：S0 `project/config` 为唯一真源；旧线 `src/data` 只读参考、**运行期不得取数**（grep 断言 `src/data` 读取 0；若需要怪物帧时序等参考数据，拷进 `project/config` 或资源常量并注明出处）。
- 不动 `s0_*`/`s1_*` 表值、`pool_sentences.json`、`s1_mood.json`（GLM 工作区件）、WP10+；§1.2 禁项 0。

## 一、Part A · 裸手工 15 分钟首夜 dry-run（不接 LLM）

- **不启 llama-server、不接 LLM**：搭子只用规则/直连宏（现有行为）。玩家路径必须是**玩家键鼠通道**：`InputEventKey / InputEventMouseButton` 经 `Input.parse_input_event` → `InputMap`（与真人一致），**不许用 `ai_ops` 或直接调 runner 绕过输入**（双通道分离，WP6.5 的公平性口径）。
- 跑 **≥900 真实秒**（15 分钟）的「首夜路径」脚本，尽力按真人顺序走：开档 → 走向最近资源 → 悬停/左键采集（tree/rock/grass）→ 拾取（掉落物）→ 试吃 berry（物品使用若代码已有）→ 被腐犬追/攻击（左键/Shift 左键）→ G 吹哨 → Q 轮回营 → nightfall（240 s）→ 守夜到天亮（480 s 日）。
- **遇到代码还没有的能力不要硬造、不要假跑**：直接记入问题清单（如背包/合成 UI、营火/火把放置、死亡结算与重开、存档等）。这一轮的价值就是产出**问题清单**喂 WP9。
- 产出 `wp9a_dryrun_findings.md`（问题清单表）：`id | 步骤 | 现象 | 证据(t_ms/日志行/截图) | 归因(缺功能 / 产品 bug / 口径不清 / 测试侧) | 建议归属(WP9 的 S0-0x 或 S1)`；并附一张 **「S0-01…S0-10 现状对照表」**（已具备 / 缺 / 半，按 GLM 的 WP9 范围）。
- 证据：`wp9a_dryrun_{summary,steps}.json`（每步 t_ms、可见结果）、关键截图 ≥3、`framework_log` 行导出（11 字段合法）。静止口径照旧（有输入 200 ms 内搭子必须有可见反应）。

## 二、Part B · 最小美术垂直切片（**只接代码里已有的对象**）

**接（白名单，只走 12-22 v2 包，见美术映射单 §1/§3）**：
- 地表：**单张底图接口（2026-12-22 晚修订，豆包 `handoff\art_wp9a_terrain_combo_20261222.md`）**——WP9a **不硬上 4 层权重 shader**；地表层做成「可换一张底图」的接口（配置项 `mode=single|tile` + `path` + 目标矩形 `PLAY_RECT 1216×520`，单图模式用 1 个底图 Sprite/TextureRect 贴 PLAY_RECT；美术总图 2× 源 2432×1040 + 1× 导入 1216×520 到了**只换文件不改代码**）。总图（营地—路径、疏密分区、崖壁/密菌边缘围合、雾/暗角/弱暖调）由美术烘焙进图；**动态暖光/Light2D 等营火系统**，WP9a 不做。**现在没总图时先用单张 camp 平铺当占位（`mode=tile`），但代码不许把平铺写死**；崖壁/边缘精灵若美术另出独立 sprite，其摆放不得改 `PLAY_RECT`/`hit_radius`/测试坐标（可走区以代码为准）；崖壁不算验收必须。
- 资源节点：`tree_{a_tall,b_wide,c_cluster}_96x144.png`（巨伞孢塔）、`rock`（焦壳岩）、`stone`（焦壳）、`grass`（钙化枯菌草簇）、`flint`/`berry`/`fungus` 若代码有对应节点。
- 掉落物：现有 8 件（wood/stone/flint/grass 等，按美术映射单 §2 掉落物行，用地表小物/图标表现，保留 2 m 拾取与飘字）。
- 角色：`player_sheet.png`、`companion_sheet.png`、`monster_wasteland_dog_sheet.png`（帧格：玩家/搭子 432×440，6×5，cell 72×88，锚 (36,84)，行序以 `*_jobs.json`/QA 图为准；腐犬 384×240，6×5，cell 64×48，锚 (32,42)；1 m=32 px、zoom 1.2）。
- 首夜 5 个材料图标（`jintu_pack/.../icons/{wood,grass,berry,stone,flint}.png`）用于快捷栏/HUD。
- 接地：AO 用 `shadow_{soft,tree,building,rock}.png`，脚底锚对齐；Y-sort 按脚底 y。

**不接（拍板明令，别硬塞）**：营火 / 火把（S0-05 合成、S0-08 放置未做；不做「纯视觉测试营火」）、背包/合成 UI（WP9 做）、任何建造链（工作台/床/箱/门/墙）、其余 4 怪、净化塔/石墙等（没进代码对象）。mood：6 枚举不动，5 张图 + `mood_sad` 欠件、`sad` 临时映射 `mood_scared`（若搭子表情已接图，按 `s1_mood.json` 表读，别自定）。

**硬约束**：
- 资源放 `project/godot/assets/jintu/{terrain,props,actors,sheets,fx,icons}/`；拷入后更新 `asset_sources.json` 并 `--import`；`asset_sources.json` 只登记 v2 白名单文件。
- **旧暖黄/瘦高方向目录不进扫描路径**：证据给「旧方向资源引用数 = 0」扫描结果。
- **保留既有行为**：碰撞半径/`hit_radius`（tree 26 / rock 24 / grass 18）、气泡、沉默姿态（tilt/sigh/work）、事件特效、HUD、ai_ops 窗口、WP7 直连宏逻辑、200 ms 口径全部保留——搭子气泡/姿态/特效要画在 Sprite 上层。
- `_draw` → Sprite/节点改造可能触碰 wp0–wp8 的几何断言：**改测试口径不删断言**，改动写进回执 §6。
- **回归全过**：wp0 26/0、wp1 92/0、wp4_gate 40/0、wp5_macro 105/0、wp6 148/0、wp6.5 96/0、wp7 43/0、wp8（交付数）全过，带 `--evidence=` 落 `regress/`。

**证据**：1280×720 实机截图 ≥4 张（白天首屏同屏含地表/孢塔/焦壳岩/枯菌/掉落物/玩家/搭子/腐犬；采集后；夜间；放大看锚点/AO）；接图后 `wp9a_dryrun` 可再跑片段证「贴图不破坏链路」；美术对照样图（`S1_scene_final_1280x720.png`、`S1_terrain_*_1280x720.png`）放 `qa` 对照说明。

## 三、明确不在 WP9a 的

- **B = 背包/合成界面**：进 S0 键位，但归属 **WP9**（做 S0-04/05 时一起接；不改 D2 既有键位）；WP9a 不做。
- WP9 收口（S0-01…S0-10 全量、死亡结算/重开、营火/火把（S0-05 合成 S0-08 只放营火）接入对应 v2 图）、WP10 打包。
- host 阴间玩法/彩蛋（等 GLM 规则另发）。

## 四、交付后

WP9a 交付（独立 commit + 回执 + 证据 + 问题清单）→ 报复核 → 按 dry-run 问题清单 + GLM 口径出 **WP9 开工令**（S0-01…S0-10 + B 背包 + 死亡重开）。