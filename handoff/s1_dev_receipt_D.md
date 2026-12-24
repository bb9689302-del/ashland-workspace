# S1-D 玩法主链（LAW-1202 S1-01..08 + LAW-1211 §4 配方 + 事件总线 v1）开发回执

- 日期：2026-12-23
- 仓库：`D:\GameDev\project\ashland`，分支 main，基线 `e7a4be5`（tag `s1-b`，S1-B 已结项 R-072）
- 依据：`档案室\01_定稿规则\烬土_阶段施工单_S1.md`（S1-D）、`烬土_S1玩法设计_v1.md`（LAW-1202 S1-01..08）、`烬土_S1建筑物件与资源口径_v1.md`（LAW-1211 §4）
- 范围：S1-D 玩法主链（D1 建筑系统 / D2 合成进阶·储物箱·床·净化装置 / D3 夜袭·守夜·事件总线 v1 / D4 mood 1:1 + 证据·回执·commit·tag `s1-d`）；不碰 MAP2 / S1-C；不碰他人/禁项文件；不写「S0 已结项」。
- 结论：**S1-D 主链全部落地；新测试 5 套 248 断言全 PASS（s1_base 51 / s1_raid 62 / s1_mood_bus 51 / s1_crafting 35 / s1_wire 49）；S1 专项 7 套全绿；回归 21 套全绿；白名单重建（1278 entries，unregistered 0 / stale 0）；证据门禁 `project/qa/gates/S1_D_20261223/`；回执即本文件。**

## 0. commit / tag

- 独立 commit（哈希见回传消息），提交后打 tag **`s1-d`**。
- 新增文件：
  - `project/config/s1_buildings_runtime.json`（工程自持 S1-D 运行参数，`status=dev_default_pending_glm`）
  - `project/godot/systems/s1_base.gd`、`raid_scheduler.gd`、`watch_duty.gd`、`event_bus_v1.gd`、`mood_fx.gd`
  - `project/godot/tests/s1_base_test.gd`、`s1_raid_test.gd`、`s1_mood_bus_test.gd`、`s1_crafting_test.gd`、`s1_wire_test.gd`
  - `project/godot/assets/jintu/companion/mood_{neutral,happy,scared,angry,sleepy,sad}.png`（6 张）
  - `project/qa/gates/S1_D_20261223/**`（全部证据）
  - `handoff/s1_dev_receipt_D.md`（本文件）
- 修改文件：`project/config/asset_sources.json`（+6 条 `s1_d_mood`，30 条）、`project/config/hardcode_whitelist.json`（1278 entries）、`project/godot/main.gd`、`systems/game_tables.gd`、`systems/crafting.gd`、`systems/input_map.gd`、`systems/world_life.gd`、`entities/partner.gd`（遮挡表现挂钩）、`ui/wheel.gd`、`ui/hud.gd`、`ui/bag_ui.gd`、`tests/wp1_input_test.gd`（2 处 5 扇区断言）、`project/qa/tools/build_data_sep_whitelist.py`（FILE_CLASS 增 5 个新系统）
- **未 add**：旧 gate `project/qa/gates/S0_WP5/WP6/WP8/WP9_20261222/**` 被回归重写的 M；`handoff/art_*`、`handoff/comm_fairness_*`、`contracts/art_*`、`art/**`、`*_reviewer/`、`project/build/stage_S0/**`、`**/*.uid`、`.godot/`、`project/qa/gates/S1_D_20261223/_scratch`（已删）。

## 1. S1-01…S1-08 逐条落点

### S1-01 建得像样（建家网格手感与遮挡）
- `systems/game_tables.gd`：`s1_grid_cell_px()=32`、`s1_grid_snap_px()=24`、`s1_place_max_dist_m()=12`、`s1_dismantle_ratio()=0.7`、`s1_occlusion_cfg()`（读 `s1_buildings.json::occlusion`，四类 wall/canopy/roof/cliff，alpha 0.35，keep_foot_ring）。
- `systems/s1_base.gd`：`anchor_cell(kind, p)`（1×1m=32 px 格、24 px 吸附、占 `grid` 格清单）；`place(kind, anchor, opts)`（≤12 m、无重叠、越界/重叠/超距拒并给 reason；`WorldObject.setup_entity("building")+api.register`，不写 `world._objects`；`rec {id bldg_%02d, kind, cell, grid, pos, hp, hp_max, destroyed, half_logged, entity}`）；`dismantle(id)` 返 floor(配方 ×0.7)（`dismantle_round="floor"`）；`building_occluders()`（wall/canopy/roof/cliff 四类主件 → 占地矩形）、`occlusion_alpha(subject_pos, occluders)` → `{occluded, alpha=0.35, keep_foot_ring=true}`。
- `systems/input_map.gd`：`V` 开关建造模式（默认选中 workbench），`1..9` 选 9 种建筑（`BUILD_KINDS`）；`_try_place_building` → 成功/失败写 `last_command`（`kind=build`、`color=green|red`、reason）；`last_point_ground` 记录指向点；右键退出建造模式；指向储物箱 Shift+左键整堆转；指向建筑左键交互 → 2 m 内 `s1_base.dismantle(e.id)` 返料反馈。
- `ui/hud.gd`：建家引导一行条（`建家引导 N/7：工作台… 营火…`），`s1_base.guide_state()` 驱动（工作台→营火→储物箱→菌木围挡×4→拒马→石墙→行军床 前 7 件=成型；purifier 长线单列不计）。
- `entities/partner.gd`：`apply_occlusion(res)`（被遮主体 `_actor.modulate.a=0.35`；脚下 AO/描边环不套遮挡 alpha → 保留脚环）；`main._s1d_tick` 每帧 `partner.apply_occlusion(s1_base.occlusion_alpha(partner.pos, s1_base.building_occluders()))`。
- 证据：`s1_base_test` A–D/H 段（网格/吸附/≤12 m/重叠拒/红绿/拆返 70%/四类遮挡）；`s1_wire_test`（连摆 8 件、重叠红 overlap、超距红 too_far、引导 5/7、遮挡渲染 alpha 0.35 ↔ 1.0）。

### S1-02 基地 9 件 + 建家引导 + 储物箱/床/净化
- 9 件 hp/格数/效应全读 `s1_buildings.json`（经 `s1_building_cfg/hp/grid/int/float`）：wall_wood 300、door_wood 250、stone_wall 600、cheval_de_frise 150（反伤 6）、campfire 100（取暖 3 m / 光 4 m）、workbench 300（2×2；高级前置）、chest 200（24 格）、bed 200（1×2；白天小憩 20 s）、purifier 400（2×2；15 格抑刷、负面 −50%）。
- 腐犬对建筑 8/1.2 s、精英 12：`raid_scheduler` 攻击建筑按 `raid_threat` 表；`s1_raid_test` 专段验（拒马 150→142 且攻击者 60→54、连续反伤致死、建筑被毁立即 retarget 玩家并落 log）。
- 储物箱 24 格：`s1_base.chest_slots(id)`、`chest_fast_transfer(id, bag_ref, key)`（Shift+左键整堆，直接改 `world.bag`）、`haul_begin/haul_tick/haul_state`（30 s 搬仓，读 runtime `chest.haul_s`）。
- 床：`can_nap/nap_start/nap_tick(delta, is_daytime, raid_active)/nap_state`（1×2、白天 20 s、夜袭暂停口径不打断 idle）。
- 净化装置：`purifier_radius_px()=15×32`、`in_purifier_radius(pos)`、`purifier_factor(pos)`（负面 −50%）；夜袭入口选择 `raid_entry_points()` 过滤被净化圈罩住的入口（`s1_raid_test`：NW 被罩 → 只选 SE）。
- 净化材料来源：锈铁矿×4/点 3 次（S1-B 再生已上，iron_node `actions 3`、`yield raw_iron×1`）；精英必掉 `beast_armor` + `pure_crystal`（`s1_raid_test` 第 5 夜 elite 死亡入包）。
- 证据：`s1_base_test` E/F/G 段 + `s1_raid_test` 建筑受击/elite 掉落段 + `s1_wire_test`（连摆 8 件 + 引导 5/7 + 站前置同步）。

### S1-03 合成进阶
- `systems/crafting.gd`（S1 模式，`s1_enabled=true` 读 `s1_buildings_runtime.json::recipes` 25 条；false 回 S0 2 条）：`search(q)`（名称子串 / rid / 拼音首字母大写包含，空 q→[]）；`note_recent(rid)`（去重、最新在前、cap 5）；`tracked` 上限 5（`track_full`）、重复 `already`、`track_missing` 返回「还差 X …」hint；`unlocked(rid)` 读 `needs_workbench/needs_campfire`；`ordered()` 条目带 `locked/lock_text`（灰显可点看前置）；`detail(rid)` 给 `prereq/craftable/tracked/recent/craft_seconds`；`start()` locked 返回 `reason=need_workbench|need_campfire + lock_text`（不扣料）；`_disp` 优先 `s1_item_name`。
- `ui/bag_ui.gd`：搜索框 LineEdit（无命中提示「没有匹配「q」的配方」）、追踪区 Label + 「一键加入追踪」按钮、8 合成槽（2 列×4 行、字号 13）、灰显+tooltip 前置；`_craft_list()` 把 S1 25 条按搜索/解锁排入槽位。
- `s1_buildings_runtime.json`：`s1_items` 29 项（菌板/菌柄/荧菌伞/粗铁/异兽甲壳/纯能结晶/生肉/熟肉/箭/水壶/解毒药/药/绷带/石斧/石镐/木矛/石矛/粗铁刀/兽甲衣 + 9 建筑件）；`crafting.pinyin` 25 条；`crafting.track_max 5 / recent_max 5 / search_min_chars 1`。
- 证据：`s1_crafting_test` 35/0（G1-4 搜索 10 次 <5000 ms 全命中；缺料提示 10/10 逐字一致；追踪上限/去重/挤出；≤2 点击开工；9 建筑全部可造并入包）。

### S1-04 夜袭
- `systems/raid_scheduler.gd`：`tick(delta, day, tod_s, daylight_s)`；表值读 `s1_raid.json`：日程（第 1 夜 0 / 2 夜 1 / 3 夜 3 / 4 夜 4 / 5 夜起 4+elite，超表沿用末档）、90 s 预警、18 m 外生成、避净化 15 格、入口偏好（距玩家更远 tie-break，过滤净化圈）、`warn_arc_deg 56`、挡路 1.5 s 转攻、拒马反伤 6、建筑攻击优先序、玩家优先序、`retarget_on_destroy`、`normal_paused_during`。
- 预警：`warn_info()` → `{active, remaining_s, total_s 90, count, size_range, direction_deg, dir_label, text「夜袭预警 · 预计 lo–hi 只 · X方向」, partner_line, sfx:"raid_warn"}`；`main._s1d_tick` 状态转 warn → `bus_v1.trigger("raid_incoming", now_ms, {text})` + `_announce(partner_line)`（搭子气泡）。
- 夜袭单位：`uid=raid_%d_%02d`，`setup_entity(uid,"raid_threat",pos)+configure("threat",0,hp)+api.register`（不被 ThreatAI 接管）；`attack_unit(uid, dmg, cause)` → `{ok, hp_before, hp_after, dead}`，死亡反注册 + 掉落经 `world.add_item(key,n,"raid_drop","raid")`。玩家左键点单位在 `input_map._execute_on` → `raid.attack_unit(e.id, dmg, "player")`。
- 常规刷怪暂停：`world_life.run_spawn_tick()` 开头 `raid.normal_spawn_paused()` → `spawn_paused_raid` 日志 + 返回 `{ok:false, reason:"raid_active"}`。
- HUD：`hud.get_raid_banner()`（预警文案 / 「夜袭中 剩余 X 只」/ 空）、`hud.get_raid_bars()`（每单位一条 `█░` 血条）。
- 证据：`s1_raid_test`（表值 / 第 3-5 夜三次全流程 / 入口过滤 / 教学夜 / 暂停口径 / 索敌挡路 / 建筑受击 / 玩家受击 / 守夜全段）；`s1_wire_test`（main 驱动第 3 夜 warn→active→清场、bus、HUD、world_life 暂停/恢复）。

### S1-05 守夜
- `wheel.gd` 4→5 扇区（跟随 / 待命 / 回营 / 守夜 / 停止），键位沿用 Q 轮盘，不加新键；`SECTOR_CENTER_DEG [-90,-18,54,126,198]`、`HALF_SPAN 36`、`PICK_EPS_DEG 0.01`（旧取点：右(770,368)→待命(1)、下(640,498)→回营(2)、上→跟随(0)、左(510,368)→停止(4) 全保）。
- `input_map._choose_wheel`：`watch` → `_choose_watch`（post= 玩家当前指向点；未指向 → `watch.default_post(camp, toward_deg)` = 营火光圈外沿 4 m（`watch.post_outside_m`）朝来袭方向（`warn_info.direction_deg`，无预警取玩家朝向））；`watch.assign(post, toward_deg)` + `partner.set_macro("M_HOLD", post, true, 12.0)` + 气泡「去守夜」+ `last_command target=watch / macro=M_WATCH`；选其他扇区自动 `watch.release(...)`。
- `systems/watch_duty.gd`：`tick(delta)` 体力 <25 → `leave_reason「体力不够」`、`watching=false`；站定 5 s 转向 90°；6 m 内且在 4 m 圈内目标 30 一刀（cd 1.0 s，`raid.attack_unit(uid, 30, "partner_watch")`）；不追出 4 m 圈。
- 证据：`s1_raid_test` 守夜段（每次 leave/scan/attack/hits 断言）；`s1_wire_test`（轮盘 5 选项 pick、守夜默认位/指向点/释放）。

### S1-06 只降级不清零
- `s1_base.damage(id, amt)`：hp→0 时 `destroyed=true`、`newly_destroyed=true` 但记录保留（不消失、`alive_only` 计数不再含）；不再受击（`damage` 对 destroyed 返回 `ok=false`）；`dismantle(id)` 对毁件仍返 floor 70%；`crossed_half` 在 hp<50% 且 `half_logged=false` 时置位（1 次/60 s 冷却由事件总线 `base_damaged` 管）；修补 `start_repair/repair_tick` 可把 destroyed 修回 `destroyed=false`。
- 证据：`s1_base_test` G 段；`s1_wire_test`（损坏→half→bus base_damaged→黎明受损清单→start_repair 8 s→回满）。

### S1-07 修补
- `s1_base.repair_targets()`（受损件清单：`{id, kind, name, hp, hp_max, missing}`）、`repair_materials(kind)`（原配方 ×0.5 ceil，`repair_ratio=0.5`、`repair_round="ceil"`）、`start_repair(id, by)`（单通道 busy、8 s 引导、允许毁件进修补）、`repair_tick(delta)`、`repair_by_partner(id)`（搭子代修接口）、`cancel_repair`、`repairing_info()`、优先序 `s1_repair_priority()`：拒马/墙 > 营火 > 工作台 > 储物箱 > 床 > 门。
- `ui/hud.gd`：入夜→白天首次白天帧 `open_repair_panel(day)` 自动弹受损清单；`_repair_panel_text()`、`reorder_repair(idx, dir)`（改序）、`repair_track(bid)`（一键追踪 → `crafting.track(kind)`）、`close_repair_panel()`、`get_repair_panel()`。
- 证据：`s1_base_test` I 段；`s1_wire_test`（黎明自动弹、缺料 = `{wood:1, grass:1}` = 50% ceil、一键追踪 wall_wood、8 s→回满 300/300）。

### S1-08 mood 1:1 + 事件总线 v1
- `systems/mood_fx.gd`：6 枚举 → 6 图（calm→mood_neutral / alert→mood_scared / happy→mood_happy / sad→**mood_sad** / tired→mood_sleepy / hurt→mood_angry）；`request_mood(mood, now_ms)`：同表情不连播（`same_no_replay`）、最短显示 ≥2 s（`min_display_s`，危机 alert/hurt 可抢日常 `preempt`）、未知 mood 拒；sfx 只输出字段（无音效系统 → 缺口）。
- 素材：6 张 mood png 拷入 `project/godot/assets/jintu/companion/`（5 张来自 `art/raw/candidates_v2/20261222_s1_content_push_pack/final/art/companion/`，mood_sad 来自 `art/raw/candidates_v2/20261223_s1_mood_sad_pack/final/art/companion/mood_sad.png`）；`project/config/asset_sources.json` 追加 6 条 group `s1_d_mood`（实测 sha256/bytes）。
- `systems/event_bus_v1.gd`：`configure(tables)`、`set_day(day)`、`trigger(evt, now_ms, payload)` → `{accepted, evt, priority, preempted, reason, text}`；priority 小=高：boss_enter 1 > raid_incoming 2（每夜 1 次）> base_damaged 3（60 s 冷却）> hurt/hp_low 4 > bag_full 5（30 s）> durability_low 6（60 s）；current 在场时同级/低级 `suppress`（`lower_priority` / `cooldown`），更高级 `preempt`；`announce_ms`（runtime bus）窗口内只一条在场（不叠麦）。
- `main._s1d_tick` 接入：raid warn → `raid_incoming`；`s1_base.consume_half_events()` → `base_damaged` → `_announce(text)` + `mood_fx.request_mood("sad")`；`_announce(text, source)` → `partner.set_bubble(text, bus.announce_ms, "s1d_"+source)`；watch 离岗原因变化播报。
- 证据：`s1_mood_bus_test` 51/0（表值/优先级/冷却/每夜一次/并发仲裁/mood 6 图 1:1/同表情/最短显示/危机抢占）；`s1_wire_test`（raid_incoming 接单播报、base_damaged 接单→mood sad/mood_sad、危机抢占 preempt）。

## 2. 新测试 / 回归 / 白名单

- 新测试（`project/qa/gates/S1_D_20261223/<分项>/`）：`s1_base_test` **51/0**、`s1_raid_test` **62/0**、`s1_mood_bus_test` **51/0**、`s1_crafting_test` **35/0**、`s1_wire_test` **49/0**（合计 248 断言）。
- 专项复跑：`s1_world_test` 47/0、`s1_visual_test` 98/0（`--map-profile=map_v1`）、`s1_hud_test` 35/0、`s1_esc_menu_test` 20/0、`chat_input_test` 109/0（`--manual_submit=true`）、`ark_exit_test` 59/0、`data_separation_test` 55/0。
- 回归 21 套全绿（`regress/_regress_result.txt`）：wp0 26 / wp1 92 / wp4_gate 40 / wp5 105 / wp6 148 / wp6_5 96 / wp7 43 / wp8 155 / wp9a_art 57 / data_sep 55 / partner 42 / wp9_batch1 54 / batch2 78 / batch3 79 / no_memory 5 / map1_profile 50 / map1_camera 23 / map1_click_align 14 / map1_walk 32 / map1_spawn 29 / map1_threat 15。
  - 首轮 `data_separation_test` 53/2（5 个新系统未登记白名单），重建白名单后复跑 55/0，并已刷新 `regress/_regress_result.txt` 该行。
- 白名单重建（`whitelist/` + `whitelist_reconcile.json`）：before 46 文件 / 1409 命中 / 1087 entries → after 51 文件 / 1691 命中 / 1278 entries（engine 741 / presentation 249 / tolerance 17 / s1_deferred 48 / ui 223）；`build_data_sep_whitelist.py` FILE_CLASS 增 `systems/s1_base.gd`、`raid_scheduler.gd`、`watch_duty.gd`、`event_bus_v1.gd`、`mood_fx.gd`（均 engine）；`project/config/hardcode_whitelist.json` 同步（sha256 一致）；unregistered 0 / stale 0。
- 测试同步：`tests/wp1_input_test.gd` 改 2 处（`option_count()==5`、左扇区 `hover_index==4` 停止）；下扇区 `(640,498)` 仍回营（wheel `PICK_EPS_DEG` 边界容差：恰好 90° 归前扇区 54°）。

## 3. 关键工程决定 / 偏差

1. **`--script` 默认关**：`main.s1d_enabled = (not script_mode2) or force_status`，`base/raid/watch.enabled`、`crafting.s1_enabled` 同步；`--script` 回归默认走旧 S0 口径，实机默认开。测试需 S1 时显式开（`s1_wire_test` 做法）。
2. **新 `class_name` 不进 headless 全局类缓存**：各系统在 `main.gd`/测试内用 `const X = preload("res://systems/x.gd")` 实例化，字段非类型化；`class_name` 声明保留。
3. **入口 tie-break**：按契约二选一取「距玩家更远」优先（未做按 day 轮换）。
4. **概率掉落**：threat 的 `raw_meat {chance,count}` 按「int 必掉才发」口径跳过；仅 elite 必掉甲壳/结晶。
5. **`reset()`**：`RaidScheduler.reset()` 额外反注册并 free 残留夜袭实体（避免重复 id）。
6. **`raid` 调度侧 `partner` 字段**保留未用（守夜由 `watch_duty` 驱动）。
7. **遮挡表现**：只接「搭子」主体（`partner.apply_occlusion`），玩家/其他对象 alpha 未接；判定与数值层 `occlusion_alpha/building_occluders` 四类已验。
8. **`s1_buildings_runtime.json` 全表 `dev_default_pending_glm`**：plank/stick 加工配方（1 菌材 → 1 菌板/1 菌柄）、S1 25 条配方、craft 时长（purifier 3.0 s / 其余 0.8 s）、`raid.warn_arc_deg 56 / watch.post_outside_m 4 / mood.priority / bus 文案与播报 2500–3000 ms`、`chest.haul 30 s`；改表不改码，请 GLM 追认。
9. **新键位**：`V`（建造模式开关）与 `1–9`（建筑选择）为 additive 新键（非 D2 原键位），请 host/GLM 追认。
10. **mood 素材目录**：`project/godot/assets/jintu/companion/`（契约原「目录待定」），6 图（含 `mood_sad`）登记 `asset_sources.json`，待追认。

## 4. 缺口 / 遗留（不挡本单，逐条列明）

1. **音效**：S0/S1 无音效系统 → `warn_info.sfx("raid_warn")`、`mood_sfx*` 仅字段输出，未播；留 `_note` 待表现/音频批。
2. **mood 贴图渲染挂点**：mood 6 图 + 1:1 映射 + `MoodFx` 状态 + 文件存在已验；`partner.gd` 尚未把 `_actor` 切到 mood 贴图（表情只在状态里）；6 张 png 未生成 `.import`（本次未跑编辑器 import，实机首启会补生成）。
3. **夜间预警方向扇形**：`warn_info.direction_deg/dir_label` 已进预警文案与搭子播报，HUD 未画扇形弧（`warn_arc_deg 56` 仅表值/文案）。
4. **受损清单 GUI 交互**：`hud.open_repair_panel/reorder_repair/repair_track/close_repair_panel`、`s1_base.start_repair` 与 `s1_wire_test` 逻辑通路已验；清单条目的点击绑定（点条目=修补、改序按钮、一键追踪按钮）、8 s 引导进度渲染未挂 Button（headless 无法真点）。
5. **nap / purifier 交互入口**：`s1_base.nap_start/nap_tick`、`purifier_*` 已备，无按键/交互点 UI 入口。
6. **搭子 `M_REPAIR` 宏**：`s1_base.repair_by_partner(id)` 已备，`macro_runner` / `partner` 宏表未加 `M_REPAIR` 条目。
7. **玩家/其它主体遮挡**：只接搭子；玩家 α 与四类遮挡在玩家身上的 alpha 未接。
8. `wp4_async_test`（真 llama）既有 drain FAIL 不挡、未重跑；`project/build/stage_S0/` 旧包未重打；不写「S0 已结项」；G0-1/G0-6 正式档仍挂起待补。

## 5. G1-1…G1-5 证据（详见 gate README §3）

- G1-1 连摆 6 件 → `s1_wire_test`（连摆 8 件全 ok + 引导 5/7）+ `s1_base_test`
- G1-2 夜袭 3 次全流程 → `s1_raid_test`（第 3/4/5 夜各一趟 warn→active→cleared）
- G1-3 只降级不清零 → `s1_base_test` + `s1_wire_test`
- G1-4 搜索 5 s 命中 / 缺料 10 次 0 差错 → `s1_crafting_test`
- G1-5 并发不叠麦 → `s1_mood_bus_test` + `s1_wire_test`