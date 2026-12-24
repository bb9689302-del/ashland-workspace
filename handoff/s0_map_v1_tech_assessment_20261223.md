# 烬土 · 豆包地图 v1 方案 · 工程评估（工时 / 风险 / 建议）

日期：2026-12-23　评估：DeepSeek（底层架构/负责人）
答：`handoff/art_map_v1_proposal_20261223.md`（美术/空间建议稿，对应档案室 54 给豆包）
状态：**评估意见，不是开工令；先保 WP9 批 3 交付与复核，MAP1 另轮开工。**

## 结论先行

- **方向认同**：主岛 64×40 m（2048×1280 px @32 px/m）+ 外环水雾 ≈72×48 m，硬成本确实是 **Camera2D + 岸线/水域阻挡 + 固定种子撒点**，不是换一张图。美学路线（岸线→浅水→深水→烘焙雾，无墙）与 WP9a 踩过的坑（过渡带、密疏分区）也认可。
- **架构选「双档解耦」，不做整体迁移**：把布局/边界收进数据档 `s0_map.json` 两档——`fixture_wp9`（冻结现 1216×520 + 现 LAYOUT，**默认回归档**）与 `map_v1`（2048×1280 + walk mask + 种子撒点，**正式包唯一启用档**）。既有 9+ 套回归与 WP9 一批/二批/三批证据**一字不改**继续当守门；新图另开 `map1_*` 套件。
- **不建议做 M0 固定屏图**（豆包也这么说）：做完会作废，直接按 MAP1 出整图和 mask。
- **工时**：工程 **3.5–5 人日（22–40 h，含余量）**，分 MAP1a 解耦 / b 相机 / c 水岸+撒点 / d 证据 四个子包；美术整图+walkmask+群系权重并行；日历 2–3 天取决于 GLM 四项口径与美术 mask 到件。
- **开工时机**：等 WP9 批 3 交付 + 复核完结（54 号）之后再开 MAP1a——现在批 3 正在改 `world.gd`/`main.gd`/`input_map.gd`/`event_v0.gd`（批 3 已落 `night_overlay.gd`、`death_manager`、`threat_ai.gd` 等），MAP1 此时插进去必撞文件。

## 1. 现状事实（评估依据，均实查）

| 项 | 现状 | 对 MAP1 的含义 |
| --- | --- | --- |
| 坐标系 | `scenes\main.tscn` 无 Camera2D；`project.godot` 1280×720、stretch canvas_items | 世界坐标 = 屏幕坐标，全靠「固定屏」假设 |
| 可走边界 | `EntityAPI.PLAY_RECT = Rect2(32,112,1216,520)`（`entity_api.gd:7`）**同时兼任**「世界可走矩形」和「避开 HUD 的视口」；`clamp_to_play_area`（`:83`） | 上相机后必须拆成二：世界边界（大图/水岸）与视口（HUD 安全区由相机居中自然解决） |
| 边界消费方 | `player.gd:61`、`partner.gd:237`、`threat_ai.gd:153/190`、`ai_ops.gd:155/480`、`macro_runner.gd:689`、`input_map.gd:223/332/667`（点地/放置） | 粗改 10 处，全部走同一个 `resolve_walkable` 即可控 |
| 输入 | `input_map.gd` 鼠标 `event.position` **直接当世界坐标**（`:136–139`），`api.pick_at(cursor_pos)`、`wheel.pick_at(cursor_pos)`、F 指向、点地、放置全用 cursor_pos | 上相机后唯一 choke point 是 `_update_cursor`：改 `get_global_mouse_position()`（canvas transform 反算） |
| UI 层 | HUD / Wheel / AiOpsWindow / BagUI / DeathPanel **全是 CanvasLayer**；`HoverOutline`（Node2D 世界层）；批 3 新增 `NightOverlay`（独立 Node2D z50/51，见 `main.gd:216–228`） | UI 天然不随相机；要改的是 HoverOutline 与 NightOverlay（必改，否则夜色只压暗屏幕一角） |
| 布局 | `world.gd::LAYOUT` 写死：12 资源节点 + 1 threat + 8 掉落物 + `SPAWN_PLAYER(640,400)` / `SPAWN_PARTNER(590,432)` / `HOME_POINT(520,548)`；`reset_world()` 按此重铺 22 实体 | 必须数据化（收进 profile），否则无法撒点/复位/双档 |
| 地表 | `world.gd` 读 `s0_art_ground.json::mode/path/rect`，单图模式 `draw_texture_rect` 贴 `rect` | **加载代码不用改**：MAP1 只需换图 + `rect` 改 `[0,0,2048,1280]` |
| 夜色 | 批 3 `night_overlay.gd` 按 1280×720 固定视口画压暗 + 火光斑 | MAP1b 必带改造：跟相机（`CanvasModulate` 或视口尺寸屏幕层 + 光斑按 world→screen） |
| 尺度 | 视口 1280×720 = 40×22.5 m；可走 38×16.25 m；主岛 64×40 m = **面积 6.8 倍**；zoom1.2 视口 33.3×18.75 m（约主岛一半宽） | 玩家 220 px/s=6.875 m/s，横穿 64 m 约 9.3 s（全速）→ 「10 分钟」确实是体验时长口径，不是跑图距离 |

**测试/证据钉死规模（实查）**：含 `Vector2(数字)` 字面量的测试约 15 个文件、合计 **≈400 处**；大头：`wp6_fallback_test` 64、`wp1_input_test` 51、`wp9_batch2_test` 51、`wp5_macro_test` 37、`wp9_batch3_test` 35、`wp9_batch1_test` 33、`wp6_5_ai_ops_test` 18、`wp7_capture` 17、`wp2_soak` 16、`wp7_direct_test` 12、`wp9_dryrun` 12、`wp9a_dryrun` 14；`1216/520/1280/720/640/112` 常量命中 ≈170 处。WP9 三批证据图的真点击坐标（如 (384,430)、(503,221)）全是固定屏坐标。
→ **这些全部属于 fixture 档，冻结不动**；只有新套件 `map1_*` 跑 map_v1 档。

## 2. 工作量分解（工程侧，1 人日 = 8 h）

| 子包 | 内容 | 工时 | 依赖 | 风险 |
| --- | --- | --- | --- | --- |
| **MAP1a 解耦（数据化 + 双档）** | `s0_map.json` 两档：`fixture_wp9`（=`PLAY_RECT` 1216×520 + 现 22 实体坐标 + 现 SPAWN/HOME 冻结，默认档）+ `map_v1`（2048×1280 + bounds + walk + spawn + seed + 群系权重）；`EntityAPI`/`world.gd`/`player`/`partner`/`threat_ai`/`ai_ops`/`macro_runner`/`input_map` 全改从 profile 取；`s0_art_ground.rect` 随档。**硬要求：fixture 档下零行为差异，wp0…wp9_batch3、wp9a_art、wp9_dryrun、wp9_survive3 原样全绿**；新增 1 条「正式运行 profile 必须 = map_v1，fixture 不可进正式包」断言 | 4–8 h | 无（可最先做） | 低-中（纯搬家，靠回归守；防双轨漂移） |
| **MAP1b Camera2D + 指针换算** | 相机跟随玩家（平滑 + 夹地图边；zoom 1.0/1.2 定死）；`input_map._update_cursor` 唯一入口改世界坐标；`HoverOutline`、`NightOverlay`、气泡/飘字全部按世界层或 world→screen 换算；新增 `screen_to_world/world_to_screen` helper 供输入与测试共用；对齐断言「世界点→屏幕点→注入点击→命中同一 id」 | 6–12 h | a；批 3 完结 | 中（世界点击语义多但单点收敛） |
| **MAP1c 水岸阻挡 + 固定种子撒点** | `clamp_to_play_area` 升级 `resolve_walkable(from,to)`：读 `map_v1.walk`（**美术出的低分辨率 walkmask PNG 阈值化**，或简化多边形：外环+内湖+水洼；程序不从图色猜碰撞）；沿边滑动不卡死；玩家/搭子/腐犬/放置/拾取/ai_ops/macro 全走同一函数；资源/掉落/怪按 seed+群系权重撒点（GLM 出权重），营地安全圈不刷怪、**30 m 内保底 8 件**由生成器保证且全在陆地、营地 8 m 建造圈全在陆地；`reset_world()` 同 seed 同布局 | 8–12 h | a；美术 walkmask + 群系权重；GLM 刷怪口径 | 中（AI 卡边、保底落水） |
| **MAP1d 验收与证据** | `tests/map1_*.gd`（相机跟随/不越界、水/湖不可进且不卡死、同 seed 两开档布局逐 id 相等、30 m 保底 8 件可达、营地 8 m 圈全陆地、刷怪不在水、HUD 不随相机偏移）；`wp9_dryrun`/`wp9_survive3` 在 map_v1 档升级为「按实体 id 导航 + world_to_screen 点击」重跑；证据 → `S0_MAP1_20261223\`；回执 | 4–8 h | a/b/c | 中（dry-run 脚本坐标写死，按 id 导航要改一段） |

**合计 22–40 h → 按 1.25× 踩坑余量 = 3.5–5 人日。** 其中 a 是纯投资、不改变任何对外行为；b 是体验主线；c 的工期最大不确定项是**等美术 mask/群系图**与 GLM 刷怪权重。

## 3. 风险清单

| # | 风险 | 级 | 处置 |
| --- | --- | --- | --- |
| R1 | 整体迁测试到 map_v1 → ≈400 处坐标 + 全部 WP9 证据重录（2–4 人日纯返工，且冲掉已过审证据基线） | 高 → **中低** | 双档解耦：既有测试冻结在 `fixture_wp9` 档一字不改；`map_v1` 只跑新套件 + dry-run/survive3 重跑。正式包强断言 `profile==map_v1` |
| R2 | 指针换算错位（点击/悬停/放置红绿/轮盘/F 指向/拾取 2 m/墓碑/ai_ops） | 中 | 全部收敛到 `screen_to_world` 一个 helper + 「世界点→屏幕点击→命中同 id」对齐断言 1 组 |
| R3 | 水岸/AI 卡边：`threat_ai.gd:153/190` move_toward+clamp 换 mask 后沿边卡住；M_RETURN 穿湖 | 中 | `resolve_walkable` 做「沿边滑动 + 不可达返回原位」；搭子不可达给原因（S0-09 池句） |
| R4 | 撒点保证：30 m 保底 8 件 / 营地 8 m 合法圈落水 / 同 seed 不可复现 | 中 | 生成器先撒保底点（固定可达位）+ 后撒权重点；单测 3 条（可复现/保底/圈在陆地） |
| R5 | `NightOverlay`（批 3，1280×720 固定视口 Node2D）配相机后夜色只压暗一角 | 低-中 | **MAP1b 必带项**：改视口尺寸屏幕层或 CanvasModulate；验收夜段截图整屏有夜色 |
| R6 | 美术 2048×1280 清晰度：zoom1.2 下画面约 1067×600 源像素 | 低 | 2× 母版 4096×2560 + 1× 导入 2048×1280（同 WP9a 2348×1004→1216×520 路线）；`mode=single` 接口不用改 |
| R7 | 范围蔓延：取水/减速/游泳、动态雾粒子、运行时 tile 拼接、多局随机地形、多夜袭入口 | 中 | **MAP1 v1 全不做**，留 MAP2+；内湖/浅水初版一律不可进入 |
| R8 | 与 WP9 批 3 并行撞文件（world.gd / main.gd / input_map.gd / event_v0.gd 正在改） | 低 | 等批 3 交付 + 复核完结后再开 MAP1a |

## 4. 建议（给 host / 大肥鱼 / 豆包 / GLM）

1. **范围拍板**：MAP1 作为 WP9 复核完结后的独立小轮，不进 WP9；不做 M0 固定屏图；豆包直接按 64×40 m 主岛（2048×1280 px）+ 外环 72×48 m 出整图与 mask。
2. **架构拍板（我这边直接定）**：双档解耦 `s0_map.json`（`fixture_wp9` 回归夹具 / `map_v1` 正式唯一档）；`fixture_wp9` 保留到 S0 封板、S1 大图稳定后一次性退役；**不把现有测试整体迁 map_v1**。
3. **开工前必须到件的输入**：
   - 豆包：① 整图 2048×1280（2× 母版 4096×2560；只画地面+岸线+烘焙雾，不写程序碰撞）② `map_v1_walkmask.png`（同边比低分辨率，如 256×160 或 512×320；白=可走 / 黑=水 / 灰=浅滩给阈值；或简化多边形 JSON）③ 群系区块低分辨率图或 JSON 权重（营地安全圈 / 密区×2 / 开阔区 / 水域）④ 可选可平铺雾片 1 张（程序有余量再缓慢平移，不依赖）。
   - GLM：a 地图尺度 +「10 分钟=体验时长」口径确认；b 内湖/浅水是否可取水/减速（初版建议一律不可进入）；c 群系刷怪权重/上限/间隔与夜袭入口方向（与 `s1_raid` 夜袭 +1 对齐）；d 新图下「30 m 保底 8 件 + 营地 8 m 建造圈」口径；e 玩家移速 220 px/s 是否维持（**我建议不动数值**，64×40 m 下全速横穿 ≈9 s 是合理节奏，地图大不靠加速稀释）。
   - 与批 3 的对齐：批 3 夜色色调值（NightOverlay 的 tint/火光半径）在批 3 回执里固化后抄给豆包做 MAP1 烘焙雾色/水面色对齐，别两套调色板。
4. **排期建议**：WP9 批 3 交付 + 复核完结 → MAP1a（4–8 h，全回归验解耦）→ MAP1b（相机）→ MAP1c（水岸/撒点）→ MAP1d（证据/回执）→ 复核。每步一个独立 commit + 回执追加，不混 WP9。
5. **建议不做**：M0 图；测试整体迁图；MAP1 内做运行时分块/随机地形/取水/动态雾粒子。

## 5. 一页账

| 项 | 数值 |
| --- | --- |
| 主岛可走 | 64×40 m = 2048×1280 px @32 px/m（现可走 38×16.25 m 的 6.8 倍面积） |
| 视野 | zoom1.0 40×22.5 m；zoom1.2 33.3×18.75 m（≈主岛一半宽） |
| 新增工程件 | `s0_map.json` 双档、Camera2D、`screen_to_world`、`resolve_walkable`（walkmask）、种子撒点、`map1_*` 测试、NightOverlay 随相机 |
| 工程工时 | **3.5–5 人日**（22–40 h，1.25× 余量）：a 4–8 h / b 6–12 h / c 8–12 h / d 4–8 h |
| 测试迁移 | **不整体迁移**；既有 ≈400 处坐标字面量冻结 fixture 档；新增 map_v1 断言 20–30 条 |
| 关键依赖 | 豆包整图+walkmask+群系权重；GLM 5 项口径；host/大肥鱼拍范围 |
| 最大风险 | 整体迁移证据（已用 fixture 档规避）；指针换算（单点收敛）；NightOverlay 随相机（必带） |
| 当前动作 | **不动手**——等 WP9 批 3 交付 + 复核完结 |