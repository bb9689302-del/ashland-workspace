# 《烬土》Ashland · M3「废土美术换血 + 动态与手感」验收与返工报告

> 日期：2026-12-19　引擎：Godot 4.8.stable（gl_compatibility）　工程：`D:\GameDev\project\ashland`
> 唯一口径契约：`docs/m3_visual_spec.md`　美术口径：`docs/art_bible.md`
> 本轮所有数字均来自当次真实运行输出（`tools/run_acceptance.ps1`、截图脚本、导出与冒烟），无估算、无转抄。

---

## 1. 本里程碑要解决的问题（来自用户对 M2 的差评）

| # | 差评 / 诉求 | M3 对应交付 | 状态 |
|---|---|---|---|
| 1 | 绿草地 + 松树 + 卡通少年，像模板小游戏 | 全套废土换血：黄沙荒原地表、枯树/枯灌木/裸岩/耐旱草药/沙棘丛/锈铁矿、原创变异怪、废土旅人主角与队友 | 完成，美术指导终审通过 |
| 2 | 拉起专职常驻「美术指导」子 Agent，以后视觉改动先过它 | 创建常驻美术指导（idle-resumable，可随时唤醒）：联网调研 → `docs/art_bible.md` → `tools/gen_wasteland_art.py` 生成素材 → 审查与打回权（§7 审查清单）；M3 内打回返工 2 轮 + 第 3 轮终审 | 完成，待命中 |
| 3 | 没有动态：滑动平移、采集攻击没动作、环境死板 | 角色 5 动作帧动画 + 程序化姿态 + 扬尘 + 弧光；怪物淡入/呼吸/前倾/闪白/击退/飘字/消散残影；篝火火焰帧 + 火星；水面波光；风沙/干叶/云影/污染光晕；120 个世界装饰；资源摇晃碎屑；建筑弹入与拆除尘烟；拾取吸附与合并飘字 | 完成 |
| 4 | 鼠标完全没用 | 《饥荒》式点地移动：点地走 / 点资源走过去采集 / 点怪走过去攻击 / 朝鼠标 / hover 高亮圈 + 名称 / 点击涟漪 / UI 不吞点击；右键、E、建造、WASD 照旧 | 完成 |

**明确不改的边界**（全部守住）：资源 id / 产出 / 采集时长、怪物数值与 AI 行为、五值生存数值、存档格式、HUD v2 木框羊皮纸样式与 UI 贴图（`ui_*` / `bar_*` / `stat_*` / `talent_*` / `debuff_*`）。

---

## 2. 常驻「美术指导」机制

- **定位**：长期常驻子 Agent（SuperDoubaoAgent，任务完成后进入 idle-resumable 待命，可用 `send_message` 直接唤醒并保留全部上下文与工作目录）。
- **职责**：① 维护 `docs/art_bible.md`（唯一美术依据）；② 维护 `tools/gen_wasteland_art.py` 与全部废土贴图（确定性 `SEED=20261219`，可重复生成）；③ 对每次视觉改动按 `art_bible §7` 审查，有打回权；打回项写明「现象 + 期望 + 归属（贴图 / 代码层级 / UI 拼接）」，贴图问题自己改生成器重跑自检与导入，代码类只标注归属、不动 `.gd`。
- **调研（2026-12-19 联网检索，详见 `docs/art_bible.md` §1）**：参考《There Swings a Skull: Grim Tidings》沙漠小镇与焦黑枯木剪影、后启示录俯视角 tileset 的沙包/废铁/锈橙/干裂泥地语言、Wasteland Remnants 毒泥沼与变异怪色板、ArtStation/CGTrader 变异生物设定（瘦长佝偻、肋骨/骨刺、多目、骨甲、毒囊、裂口利齿；剪影先于细节）、「Ash Land Survivors」灰尘风化土色板、《烬土行者》黑白灰 + 少量猩红。
- **提炼结论**：主地表暖黄沙土 + 风纹 + 砾石；植被全部枯死；水只在稀缺绿洲（青绿）；边界是焦黑断崖崖壁（不是水环）；大地黄褐/焦黑/枯灰/锈红为骨架，毒绿污染紫只给污染区与怪，水青只给绿洲水；手绘墨线 + 两到三层上色 + 细碎纹理；怪为「动物骨架 + 变异增生」原创体；白天暖黄 + 云影风沙、夜晚冷蓝紫、污染区病态光晕；主角为破斗篷 + 防沙围巾 + 护目镜 + 旧帆布包的废土旅人。
- **`docs/art_bible.md` 结构（14801 字符）**：1 参考调研摘要 / 2 废土色板（hex 与用途）/ 3 视觉设定（地表、植被岩石、5 怪、建筑道具图标、主角与阿禾、特效贴图）/ 4 素材清单（对照 m3_visual_spec §1 逐项落实）/ 5 光照与氛围规范 / 6 动画与特效规范 / 7 审查清单（6 组逐项打勾）/ §3.1 平铺量化标准（单格亮度差 ≤12%、标志元素每格 1–2 个 1–4px 低对比、`--tilegrid` 20×12 整屏自检）。
- **生成器 `tools/gen_wasteland_art.py`**：Pillow 程序化绘制；内置 `--tilegrid`（20×12 = 1280×768 整屏平铺模拟、奇偶列水平翻转模拟代码 `flip_h`、亮度分位差统计）与素材自检 **69/69 PASS**；接触表 `docs/art_preview_wasteland.png`（1066×1474）。
- **就绪标记机制**：`assets/art/wl/_ART_READY`。重跑生成器前先删标记，`--import` 后重建；`acceptance_m3_art.gd` 断言该标记存在，防止「贴图改了但没导入」。

---

## 3. 废土素材换血清单

| 类别 | 内容 | 位置 |
|---|---|---|
| 旧图备份 | M2 全部 96 个文件（含 `.gdignore`，不导入不打包） | `assets/_old_m2/` |
| 原地覆盖 37 张 | 地表（`tile_grass` 黄沙 / `tile_forest` 枯林地 / `tile_camp` 营地旱地 / `tile_danger` 危险焦土 / `tile_pollution` 污染区 / `tile_water` 边界断崖）、资源（树/石/灌木/草药/果丛/铁矿/水源）、5 怪、6 建筑图标、主角与队友图集 | `assets/placeholder/*.png`、`assets/art/*.png`（`player_sheet.png`、`companion_sheet.png`） |
| 新增 32 张 | `wl_ground_gravel`、`wl_ground_oasis`、`wl_water_oasis`、`wl_water_oasis_b`；特效 `dust_puff / dust_small / smoke_puff / chip_{wood,stone,fiber,meat} / slash_arc / ripple_ring / target_ring / ember / flame_0..3 / glow_warm / glow_pollution / shadow_blob / leaf_dry / sand_grain / cloud_shadow`；装饰 `decal_bones / decal_crack / decal_rust_wreck / grass_tuft_dry / reed_dry`；图集 `player_sheet.png / companion_sheet.png` | `assets/art/wl/` |
| 地图数据 | `data/world.json`：新增 `regions.oasis`（`centers` 与 `water_cells=[[24,37],[40,28]]`、`radius=2`、`ground_tile=wl_ground_oasis`、`water_tile=wl_water_oasis`、`water_tile_b=wl_water_oasis_b`）与 `regions.gravel`；资源显示名改为 枯树 / 裸岩 / 枯灌木 / 耐旱草药 / 沙棘丛 / 锈铁矿（水源点仍「水源点」）；spawns 与资源点数量不动（实测 176 个） | `data/world.json` |
| 昼夜色 | 仅两色：`DAY_MODULATE=Color(1.0,0.93,0.80,1)`、`NIGHT_MODULATE=Color(0.30,0.33,0.55,1)` | `scripts/core/constants.gd` |
| 角色图集 | 432×440，6 列 × 5 行，帧 72×88，锚点 (36,84)，朝右；行 0 idle 4 帧 / 行 1 walk 6 / 行 2 run 6 / 行 3 gather 5 / 行 4 attack 5 | `player_sheet.png`、`companion_sheet.png` |

**地表分类（`scripts/world/world.gd` 确定性）**：border → camp → pollution → danger → oasis_water / oasis_ground → forest → gravel（按格坐标哈希 `absi((x*73856093)^(y*19349663)^((x+y)*83492791))%100<22`）→ sand。绿洲水格为双纹理 0.6s 交替波光（`GroundDraw._process`）。实测：水面 2 格、绿洲湿土 24 格、砾石 499 格、边界 >400 格。

**界面**：HUD 木框羊皮纸 v2 全部保留，仅建筑图标（`icon_{workbench,campfire,bed,chest,wall_wood,door_wood}.png`）随素材换血更新。

---

## 4. 动态与手感清单

### 4.1 角色（`scripts/player/player_anim.gd`，挂在 `player.gd` 的 `Anim` 节点）
- 帧率：idle 4fps / walk 10 / run 14 / gather 10 / attack 18（单次播完回 idle）；`flip_h` 随朝向；脚下 `shadow_blob` 影子。
- 程序化姿态：walk/run 倾斜 ±0.05–0.07 rad、上下点动 2–2.5px；run 挤压 1.04/0.96。
- 扬尘：walk 每 0.28s、run 每 0.16s 一次 `Fx.dust`；挥砍 `Fx.slash`（前方 28px，色 `(1,0.9,0.62,0.95)`）。
- 触发：`Combat.player_try_attack` 返回 true → `play_attack()`；长按交互进行中 → `set_gathering(true)`；`status.damaged` → `play_hurt()`。
- 对外接口：`play_attack / set_gathering / play_gather / play_hurt / is_playing_attack / get_current_row / get_frame_index / force_state_for_test`；缺失图集时 `ResourceLoader.exists` 回退旧逻辑；所有 Fx 调用均容错。

### 4.2 静态特效工厂（`scripts/fx/fx.gd`，`class_name Fx`）
`dust(pos,scale,color)`、`smoke(pos,scale)`、`chips(pos,kind,count)`（wood/stone/fiber/meat/leaf）、`slash(pos,dir,color,scale)`、`float_text(pos,text,color,big)`、`ring(pos,color)`、`embers(pos,n)`、`attach(node)`、`get_layer()`、`get_spawned_count()`。层解析 `Main/World/FxLayer`（z=50，不存在时自动创建），取不到静默 return；节点 `_process` 自毁 0.2–0.9s；贴图缺失自绘兜底。

### 4.3 怪物（`scripts/monsters/monster.gd`）
影子 blob；出生 0.18s `modulate.a` 淡入 + scale 0.6→1；待机 bob ±1.5px；追击/攻击前倾 0.05 rad；扑击 6px/0.12s（仅 Sprite 局部）；受击 `flash_timer` → `modulate (2.2,2.2,2.2)` 0.08s 闪白 + 挤压 1−0.12 + 原击退与飘字；`_die()` 原流程（立即 `queue_free`）不变，额外 `Fx.dust` + `Fx.chips`（毒囊虫 fiber、其余 meat）+ `DeathGhost` 残影 0.3s 缩小淡出。

### 4.4 资源与拾取
- `resource_node.gd`：`hold_interact` 同入口触发 Sprite 衰减摇晃 0.07 rad + 按 kind 的碎屑（tree→wood；rock/iron_ore→stone；bush/herb_plant/berry_bush→fiber；spring 无）+ 尘 0.5s 节流；采空额外尘 + 碎屑。进度 / 时长 / 体力 / 采空 `remove_from_group(INTERACTABLE); queue_free()` 时机不变。
- `loot_drop.gd`：待机 bob ±2px + 微光；`on_interact` 立即入包 / 清 items / 无剩余 `queue_free` 不变；视觉上物品图标飞行精灵 0.18s 飞向玩家上方 24px 缩小淡出 + 金色合并飘字（如 `+木材×2、石头×1`）。

### 4.5 建筑
- `building.gd`：落成 Sprite scale 0.72→1.08→1.0（0.24s）+ 尘 + 烟；篝火 `Flame` 4 帧 ~10fps + 轻摆、`FireGlow` additive 呼吸、每 0.3s 火星；原 `PointLight2D` 不动；`get_flame_frame()`。
- `building_manager.gd`：拆除前补尘 + 烟。`monster_manager.gd` 未改。

### 4.6 环境（`scripts/world/ambience.gd` 新增 + `world.gd`）
- 风沙粒子 40、干叶 10（z=8，在实体前方）；云影 3（z=-1，压在地面）；污染区病态光晕 2（additive 呼吸，z=2）。
- 120 个世界装饰（骸骨、地裂纹、锈车残骸、枯草丛、芦苇；`z_index=-4`，无 group、无碰撞、alpha 0.85），在地表之上、实体之下。
- 层级：地表 `Ground.z_index=-10` < 装饰 `-4` < 实体 `0`（由 `_selftest_m3_world.gd` 断言）。
- 接口：`world.get_ground_cells() / get_decor_count() / get_ambience()`、`GroundDraw.get_water_cell_count()`、`Ambience.get_sand_count() / get_leaf_count() / get_cloud_count() / get_glow_count() / get_*_particles()`。

---

## 5. 《饥荒》式鼠标点地移动（`scripts/controllers/human_controller.gd` 重写为键鼠混合）

- **左键放行**：`attack` just_pressed 且 `viewport.gui_get_hovered_control()` 为 null 或 `MOUSE_FILTER_IGNORE`，且非 `ui_blocking_input`、非 `build_mode_active` → `_handle_click(actor.get_global_mouse_position())`。UI 面板上点击不触发点地/点怪；建造模式仍左键放置、右键拆除。
- **命中顺序**：怪物（30px）→ 可交互物（34px 或 `get_hit_rect()`；`interactable` 组优先、`buildings` 组兜底）→ 地面点（clamp 到地图 48px 边距）。
- **点地**：走到 12px 内到达；WASD 随时取消点击目标。
- **点资源**：距目标 `INTERACT_RANGE+16` 外自动走近；进入后长按类（`can_hold_interact`）持续 `KEY_INTERACT`，脉冲类一帧后清目标。
- **点怪**：48px 内 `KEY_ATTACK` 且 `aim_dir` 指向怪；`Combat.player_try_attack` 放行条件放宽为 `attack and (not target_in_range or ai_attack_only or combat_targeted)`。
- **朝向**：静止且 `aim_dir` 非零 → `facing = aim_dir`；行走时朝移动方向。
- **视觉反馈（`scripts/player/click_marker.gd`，仅 `controller is HumanController` 时挂到父节点）**：目标圈脉动 + 名称提示（按 `get_string_size` 实际宽度居中 + 深色阴影 + 按节点 `sprite_h` 偏移）、地面落点小圈、新落点 `ripple`、hover 扫描；UI / 建造模式下隐藏。
- **对外接口**：`simulate_click(world_pos) / aim_dir / has_move_target / get_move_target / cancel_move_target / get_goal_node / is_targeting_combat`。原有 8 意图键集合未改。

---

## 6. 审查与返工记录（真实过程）

### 6.1 美术指导打回返工

**第 1 轮（主线截图自检 → 美术自检缺陷 + 主线打回）**
- 美术自检发现并自修：图集被超采样放大 4 倍导致帧重叠；`slash` 月牙不可见（改多边形实心月牙）；`ripple / target` 环与骸骨贴花只画了左上 1/4（坐标未乘 SS）；断崖画成木板墙（改焦黑岩体）；掠食者高光坐标；阿禾调色板键名；火星/沙粒边角 alpha。
- 主线从截图打回：绿洲水面 `wl_water_oasis(_b).png` 是黑方底 + 青色圆盘（04 截图黑方块）；边界断崖像木板栅栏；砾石浅米色棋盘块；砾土 / 营地 / 污染 tile 64px 规律重复；角色 walk/attack 幅度小。→ 美术全部改：水面满铺青绿、断崖深灰褐岩体、砾石同色系、角色帧幅度加大（gather=前探→抬臂过顶→下劈→回收→复位；attack=戒备→后拉蓄力→前挥横斩→随势→收势）。

**第 2 轮（主线截图复看 → 打回）**
- 打回项：`tile_camp` 每格深色「爪印」团块（05/07 夜景像花格地毯）；`tile_pollution` 每格绿伞盖 + 紫条横排（06 更贴纸）；`tile_forest` 每格深团（01/04/06）；`tile_grass` 风纹同位置规则斜纹；`tile_danger` 滴点；`wl_ground_gravel` 偏单调。
- 处置（全部同意打回）：6 张地表改写为低对比细颗粒 + 稀疏 1–2px 标记（camp 灰烬点 + 细裂纹；pollution ≤6% 绿紫渍斑 + 脓光点 + 隐裂纹；forest 细线枯枝 + 叶屑；grass 3 条更淡风纹 + 3 暗点；danger 骨屑线 + 灼点；gravel 基底明度拉到接近沙地）；新增 `--tilegrid` 整屏平铺模拟自检；`art_bible §3.1` 补量化标准。
- 实测单格亮度差：grass 1.1% / forest 1.9% / camp 1.3% / danger 2.0% / pollution 3.9% / gravel 1.2% / oasis 湿土 1.7% / 水面 A·B 各 1.8%，普通地块全部 ≤12% PASS；断崖 51.4% 为边界崖壁设计高对比、豁免平铺亮度判定。生成器自检 69/69 PASS；`--import` exit 0。

**集成阶段主线发现并打回组 W 的缺陷（只有看实机截图才能发现）**
- 现象：重截后画面依然看不到任何风沙、云影、污染光晕、骸骨/残骸/枯草装饰。
- 根因：`GroundDraw` 是 `World` 子节点、z_index 默认 0（不透明 64×64 整格地表），而装饰为 -4、氛围为 -1 → z 小的先画，全被地表盖住。世界自测原先只数节点数 → 假绿。
- 修复：`world.gd` 地表 `z_index=-10`、装饰父 `-4`、子 Sprite `0`（相对父生效）；`ambience.gd` 云影 `-1`、污染光晕 `2`、沙粒/干叶 `8`；补 `get_*_particles()`；`_selftest_m3_world.gd` 增第 ⑧ 组 z 层级断言（ground(-10) < decor(-4) < entities(0)；装饰 Sprite 有效 z=-4 > ground；沙粒/干叶有效 z=8 ≥ 0；云影/光晕有效 z > ground），自测 22 → **32 条**。重截后画面已能看到云影、沙粒、干叶、污染区黄绿光晕、骸骨/锈车残骸/枯草装饰。

**第 3 轮 · 美术指导终审（重截后全量截图）**
- 逐张判定：01 / 01b / 02 / 03 / 04 / 05 / 06 / 07 两张 / 08–11 连续帧 / `anim_strip.png` / `anim_demo.gif` / 接触表 —— 全部通过。
- 终审总评：「已达到 M3 验收标准：废土黄沙荒原氛围成立、无绿草松树/绿框模板感、手绘墨线 + 两到三层上色 + 细碎纹理的原创质感统一，昼夜与污染区氛围层级清楚，怪物为原创变异体，地表平铺无一眼可抓的周期贴纸。」
- 结论：**终审通过**；美术指导进入待命状态（后续所有视觉改动先经其按 `art_bible.md` 定调与审查）。
- 非阻断观察（不打回，记入 §8 遗留）：① 荒原野犬毛色偏浅白/黄，红眼与獠牙变异特征对比偏弱（贴图，可选后续微调）；② 水面与湿土交界仍有轻微瓦片方块感（静态 64px 瓦片固有，需代码侧混合过渡）；③ 角色动作幅度中等，已达「帧间肉眼可辨」标准。

### 6.2 代码侧实测缺陷（主线发现 → 组 P 修复）
1. `HumanController._valid_node(n: Node)` 强类型形参遇到已释放目标，每帧刷 `previously freed is not a subclass` SCRIPT ERROR → 全改 `Variant` 形参 + 先 `is_instance_valid`；`poll_intent` 的 INTERACT / MONSTER 分支加防御；`get_goal_node()` 无效返回 null；鼠标自测补 3 条「目标释放后清目标」断言（20 → **23**）。
2. `click_marker.gd::_draw` 名称提示固定 100px 宽度导致截断 → 改按 `get_string_size` 实际宽度居中 + 阴影；`_valid_node` 同样改 `Variant`。

### 6.3 截图脚本自身修正
- `var _ctrl: Node` → `Variant`（`HumanController` 是 `RefCounted`）；第一版快捷栏空白（未注入道具）与 02 路过树留下衰减进度条 → 注入 8 件快捷栏道具、02 改用「直线路径 92px 内无其它可交互物」的出发位。

---

## 7. 验收真实结果

### 7.1 全量验收（`pwsh -NoProfile -File .\tools\run_acceptance.ps1`，最终代码状态）

| 步骤 | 脚本 | 真实输出 |
|---|---|---|
| 1 | `godot --import` | exit 0 |
| 2 | `acceptance_m1.gd` | `== ACCEPTANCE M1: ALL PASS (PASS 256 / FAIL 0) ==` |
| 3 | `acceptance_m2.gd` | `== ACCEPTANCE M2: ALL PASS (PASS 347 / FAIL 0) ==` |
| 4 | `acceptance_m3_art.gd` | `== ACCEPTANCE M3 ART: ALL PASS (PASS 47 / FAIL 0) ==` |
| 5 | `_selftest_m3_mouse.gd` | `== M3 mouse selftest 结束：PASS（PASS 23 / FAIL 0）==` |
| 6 | `_selftest_m3_world.gd` | `== M3 world selftest 结束：PASS（PASS 32 / FAIL 0）==` |
| 7 | `_selftest_m3_fx.gd` | `== M3 fx selftest 结束：PASS（PASS 34 / FAIL 0）==` |
| — | 判定 | `RUN_ACCEPTANCE: PASS` |

- 注：M1 断言计数随脚本采集 while 循环轮次浮动（M2 报告记 253 为当时实际值，本轮 256）；M2 347、M3 美术 47、鼠标 23、世界 32、动效 34 均为固定断言数。
- 错误门：三套 M3 自测 stderr 0 行；M1/M2 仅白名单内的验收脚本故意触发的坏数据 `[Config]` 报错与坏档 `[SaveSystem]` 告警。

### 7.2 `acceptance_m3_art.gd`（47 断言）覆盖内容
- 文档 / 文件存在：`art_bible.md`、`m3_visual_spec.md`、`gen_wasteland_art.py`、接触表；`assets/art/wl/` 32 张 + 覆盖 32 张 + 5 怪 + `assets/_old_m2/` 备份 + `_ART_READY`。
- 尺寸：图集 432×440、tiles 64×64、怪物贴图 == `monster.json sprite_size`、5 行 alpha 采样 `[1736, 2511, 2529, 2181, 2214]`。
- 色板：6 张地表平均色非绿主导 + 暖黄 `R−B > 0.12` + 断崖暗（R=0.20 G=0.18）+ 水面青绿（R=.45 G=.73 B=.67）+ 整格四角 alpha 1.0 + 5 怪平均亮度 > 0.18。
- 运行时装配：`controller.simulate_click` 与 `aim_dir` 存在、`Anim`、`ClickMarker`、Sprite 6×5 `player_sheet`、`fx.gd` 7 个静态函数可调用、Ambience 计数（沙 40 / 叶 10 / 云 3 / 光晕 2）、装饰 120（100–200）、地表格 water 2 / oasis 湿土 24（16–30）/ gravel 499（300–700）/ border > 400。

### 7.3 导出与冒烟
- 导出命令：`Godot_v4.8-stable_win64_console.exe --headless --path D:\GameDev\project\ashland --export-release "Windows Desktop" D:\GameDev\project\ashland\build\ashland.exe` → exit 0，`[ DONE ] savepack`，stderr 无 error/fail。
- 产物：`build\ashland.exe`，**124,507,168 字节**，2026-12-19 12:51:55（旧 M2 版为 124,179,400 字节 / 04:20:33）。
- 冒烟：`build\ashland.exe --headless --quit-after 90` → exit 0，stderr 0 行。

### 7.4 截图脚本真实输出（2026-12-19 重截）
```
[capture_m3] ctrl=RefCounted has_simulate_click=true anim=Anim st=Status
[capture_m3] 01 row=0 frame=1
[capture_m3] 02 start=(1354.0, 2460.0) bush=(1504.0, 2400.0) dist=161.6
[capture_m3] 02 dist=110.2 row=3 frame=1 saw_gather=true progress=0.05 guard=21
[capture_m3] 03 dog=(1477.366, 2438.095) dist=39.1 row=4 frame=1 saw_attack=true dog_hp 45.0 -> 39.0 guard=15
[capture_m3] 08 walk target=(1138.302, 2439.56) row=1 frame=0 guard=2 pos=(1430.969, 2439.56)
[capture_m3] 04 oasis player=(1632.0, 2464.0)
[capture_m3] 05 night fire=Campfire flame_frame=2 dark=1.0
[capture_m3] 06 mutants=[night_critter hp=30, wasteland_dog hp=45, poison_sac_bug hp=60, armored_beast hp=160, pollution_predator hp=220]
```
`tools/build_anim_gif.py`：`gif frames=14 size=(480, 420); strip=(984, 968)`。

---

## 8. 截图逐张自检记录（主线 Read 复看，第 3 轮终审版）

| 截图 | 肉眼结论 |
|---|---|
| 01_day_wasteland | 暖黄沙荒原成立；枯树灰白墨线剪影、枯灌木与草药点缀；原先绿草地/松树/深团纹理全无；云影斜掠、沙粒漂浮点可见；左侧骸骨、左下锈车残骸、枯草装饰可读；HUD 木框羊皮纸完整 |
| 01b_click_move | 点地移动中：落点涟漪 + 脚边扬尘，角色行走帧朝移动方向 |
| 02_gather_action | 点击枯灌木后自动走近（dist 161.6→110.2）、采集动作帧、灌木受击泛白 + 碎屑、进度条、目标圈与「按住 E/左键 采集 枯灌木」提示 |
| 03_attack_action | 扑击荒原野犬：主角挥砍姿态 + 暖白月牙弧光 + 野犬闪白 + 目标圈 + 名称 + 血条（45→39） |
| 04_oasis | 绿洲：湿土格 + 整格满铺青绿水面（无黑方块）+ 水纹涟漪 + 云影 + 干叶漂落；砾石盖过渡不再像浅色棋盘 |
| 05_night_camp | 冷蓝紫夜景压暗；篝火 4 帧火焰 + 暖光呼吸 + 火星；动物皮墙、门、床、工作台、箱、石剪影清楚；营地旱地低对比无「爪印」花格 |
| 06_mutants_pollution | 污染区低对比紫渍地（无绿伞盖/紫条网格）；中心黄绿光晕可见；5 种怪（夜行小兽 / 荒原野犬 / 毒囊虫 / 重甲巨兽 / 污染掠食者）剪影与血条清楚；边界焦黑断崖；沙粒在飘 |
| 07_hud_day / 07_hud_inventory | HUD 与背包/制作面板（木框 + 羊皮纸）完好，道具与配方图标齐全 |
| 08_anim_walk_f1..4 / 09_attack_f1..3 / 10_gather_f1..3 / 11_campfire_f1..4 | 连续帧 480×420 特写：迈步摆臂、戒备→后拉→横斩（弧光随方向）、前探→抬臂→下劈、火焰形状逐帧变化均可辨 |
| anim_strip.png / anim_demo.gif | 四类动作序列连贯（14 帧 130ms） |

自检临时裁图（`_tmp_sheet.png`、`_tmp_sheet2.png`、`_tmp_zoom.png`）与临时探针 `tools/_probe_monsters.gd(.uid)` 已清理。

---

## 9. 遗留项与建议（不影响 M3 验收）

1. **静态 64px 瓦片的残余周期感**：地表已压到单格亮度差 ≤3.9%，单张 tile 20×12 平铺自检通过，但固定位置细小标记在极近注视下仍可能隐约成 64px 呼吸。彻底消除需代码侧支持「同地块 2–3 套瓦片变体随机轮换」（美术可按变体规格补图）。
2. **水面 / 湿土边界**：目前为整格硬边方块，柔化过渡需代码侧相邻格混合或过渡边贴图。
3. **点空地走位朝向**：`aim_dir = ZERO`，角色朝移动方向而非先转向落点（任务书按《饥荒》行为执行）；点怪 / 点资源 / 可交互物时朝目标。若后续策划要求落点转身，在 `HumanController` GROUND 分支补 `aim_dir` 即可。
4. **荒原野犬毛色**：偏浅白/黄，红眼与獠牙对比偏弱（美术指导建议可选微调）。
5. **已知旧限制仍成立**：怪物直线追击无寻路、不拆建筑、`Monsters` 未并入 `Entities` y-sort；无音效；AI 仍为本地行为树 `mode: local`。
6. `03_attack_action.png` 中路径上路过资源会短暂出现衰减中的进度条细条（M2 既有 `HOLD_RELEASE_DECAY` 机制，非缺陷）。

---

## 10. 交付物索引

| 类别 | 路径 |
|---|---|
| 契约 / 美术口径 | `docs/m3_visual_spec.md`、`docs/art_bible.md`、`docs/art_preview_wasteland.png` |
| 本报告 | `docs/art_rework_report.md` |
| 素材生成 | `tools/gen_wasteland_art.py`（`--tilegrid` 自检）、`assets/placeholder/*.png`、`assets/art/*.png`、`assets/art/wl/`（32 张 + `_ART_READY`）、`assets/_old_m2/`（备份） |
| 代码（新增） | `scripts/fx/fx.gd`、`scripts/player/player_anim.gd`、`scripts/player/click_marker.gd`、`scripts/world/ambience.gd` |
| 代码（修改） | `scripts/controllers/human_controller.gd`、`scripts/player/player.gd`、`scripts/ai/companion_manager.gd`、`scripts/world/world.gd`、`scripts/world/resource_node.gd`、`scripts/world/loot_drop.gd`、`scripts/monsters/monster.gd`、`scripts/building/building.gd`、`scripts/building/building_manager.gd`、`scripts/core/constants.gd`、`data/world.json` |
| 测试 / 工具 | `tools/acceptance_m3_art.gd`(47)、`tools/_selftest_m3_mouse.gd`(23)、`tools/_selftest_m3_world.gd`(32)、`tools/_selftest_m3_fx.gd`(34)、`tools/run_acceptance.ps1`（7 步）、`tools/capture_screenshots_m3_art.gd`、`tools/build_anim_gif.py` |
| 截图 | `docs/screenshots_m3_art/`：01 / 01b / 02 / 03 / 04 / 05 / 06 / 07_hud_day / 07_hud_inventory、08–11 连续帧（480×420）、`anim_strip.png`（984×968）、`anim_demo.gif`（14 帧） |
| 可执行 | `build/ashland.exe`（124,507,168 字节，2026-12-19 12:51:55，headless 90 帧冒烟 exit 0） |
| 说明文档 | `README.md`（已更新到 M3） |
| 常驻子 Agent | 美术指导（idle-resumable 待命，可按需唤醒） |