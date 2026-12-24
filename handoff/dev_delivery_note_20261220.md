# 新版组装 + 试运行 · dev 交付沟通（2026-12-20）

给：host 白云轩 / 策划·阿策 / 美术·豆包。本文件只作交付沟通，不进游戏代码/数据；所有数字均取自本轮实跑 `logs\`。

## 结论先行

**新版组装完成，试运行通过。** 美术两批部署 + 7 职业皮肤落盘、策划三件新数据（monster_anim / companion_skins / ruin_decor）全部接线、warp 与 15→16 动作硬校验同批升级、全量验收 18 步全绿、导出 exe 冒烟 exit 0、5 项验收截图已逐张自检。本地 1.5B LocalBridge / 内嵌模型框架按 host 指示**本轮暂缓**（ai_config 新节只做 Config 校验，ByokBridge B1 三键未动）。

## 一、实跑证据（最终版，全部在最终代码上重跑）

| 项 | 结果 | 路径（`D:\GameDev\project\ashland\` 下） |
|---|---|---|
| 全量验收（18 步） | **RUN_ACCEPTANCE: PASS，2138 断言 / 0 失败** | `logs\acceptance_20261221_001122.log`、`logs\godot_stderr_20261221_001122.log` |
| 分项断言 | M1 256 / M2 378 / M3 art 47 / mouse 23 / world 32 / fx 34 / M4 play 149 / menu 80 / items 73 / terrain 109 / BRIDGE 235 / DATA 118 / P2 170 / AGENT 165 / RULES 96 / MONSTER_ANIM 73 / ASSEMBLY 100 | 同上 |
| stderr 未过滤 ERROR/WARNING | 0 条（step2 402 / step3 49 / step13 18 / step14 28 行为白名单预期；新增 step17/18 均 0 行） | `logs\godot_stderr_20261221_001122.log` |
| 导出 | 退出码 0，stderr 0 字节 | `logs\export_20261221_0014.log`、`logs\export_20261221_0014_stderr.log` |
| build\ashland.exe | **127,947,456 字节**，2026-12-21 00:14:38，SHA256 `A6D6B8E7323629FC9BB839D44D1E8F974FE6ED51A9E632E5870A6D096B750B24` | `build\ashland.exe` |
| 冒烟 `--headless --quit-after 90` | **exit 0**，stdout 257 B / stderr 0 B | `logs\smoke_20261221_0014_stdout.log`、`logs\smoke_20261221_0014_stderr.log` |

说明：`logs\acceptance_20261221_000130.log` 与 `export_20261221_0005.log` 对应的是 HUD 预算条最后一次像素修正前的构建（hud.gd `FILL_SRC` 宽 110→111、高 12→11），已全部重跑覆盖为上表最终版；`logs\acceptance_20261220_235804.log` 为首次全量（仅因 `_selftest_assembly.gd` 退出时 2 个 AudioStream ObjectDB 泄漏警告判 FAIL，已修 `_cleanup`），**不作为 PASS 引用**。

## 二、截图（5 项验收点，`screenshots\assembly_20261220\`）

| 文件 | 对应验收点 |
|---|---|
| `01_menu_bg.png` | 主菜单新背景 menu_bg（1280×720，左上留白无文字） |
| `02_skin_cards_7class.png` | 七职业头像卡（SkinCard 4+3，人设卡框 256×320，未做 9-slice） |
| `03_ruin_decor_zorder.png` | 遗迹装饰 z 序（玩家/弧壳/立柱/decal/holo 前后关系） |
| `04_campfire_flame_layers.png` | 篝火火焰叠层（石圈 + 代码火焰） |
| `05_budget_bar_dynamic.png` / `05_budget_bar_dynamic_closeup.png` | 预算条 70000/200000（实测填充 39/111 px = 0.351） |
| `05b_budget_bar_dynamic_80.png` / `05b_budget_bar_dynamic_80_closeup.png` | 预算条 160000/200000（实测填充 89/111 px = 0.802） |

## 三、美术部署

- 两份 `deploy_to_final.ps1` 已 `-Apply`（含自动备份）：`art\final_backup\20261220_233737_de_environment`（16 件）、`art\final_backup\20261220_233738_remaining_art`（31 件）；de_environment 16 件替换，remaining_art 31 替换 + 18 新增（共 49）。
- 皮肤：`art\final\art\skins\<key>_avatar.png / <key>_front.png` 共 14 文件（7 key：archivist / scout / mechanic / crafter / explorer / botanist / survivalist）。
- `art\final\art\wl\player_sheet.png` 未替换（仍为 2026-12-19 12:40 旧版，按验收注意第 2 条）。
- 床按 bbox≈62×51 判碰撞/命中（`building.gd`），不按 64×88 画布；人设卡框固定 256×320、无纵向 9-slice。
- `--headless --import` 退出码 0，全量验收 step1/step4 资源无缺。

## 四、策划数据接线

| 数据件 | 接线 | 公开接口（速查） |
|---|---|---|
| `monster_anim.json` | `monster.gd` / `monster_manager.gd`：状态机帧时长、M1 群仇 / M2 冲撞 / M3 二连帧事件、硬直、击退倍率、`EventBus.pack_call` | `Config.get_monster_anim_config() / get_monster_anim_global() / get_monster_anim_def(type_id)` |
| `companion_skins.json` | 新 `scripts\ui\companion_skins.gd`（`CompanionSkins`）+ `scripts\ui\skin_card.gd`（`SkinCard`）；`GameSettings.skin_id`（`get_skin_id/set_skin_id`）+ `settings_panel` 皮肤行；`CompanionManager` 存档字段 `name` / `skin_id`（`get_effective_skin_id` 解析链 settings→存档→provider 默认映射；名称/提供方显示名只读解析、不写入运行数据） | `Config.get_companion_skins()`、`Config.resolve_skin_id(provider_key, want)`、`CompanionSkins.get_avatar_circle(id) / get_front(id) / audit()` |
| `ruin_decor.json` | 新 `scripts\world\ruin_decor_layer.gd`（`RuinDecorLayer`，`world.gd` `get_ruin_decor_layer()`）：纯视觉无碰撞，manifest 键对齐；`RuinDecals` z −6、`RuinDecorYSort` z −4 y_sort；营地/资源/刷怪点净空 | `get_decal_layer/get_decor_layer/get_decal_counts/get_decor_counts/get_total_decals/get_total_decor/get_placements/is_pure_visual_ok/get_decal_z/get_decor_z` |
| warp | 同批升级：`ai_config.whitelist` 15→**16**（含 warp）、`action_schema.action.enum` 补 warp、`config.gd` `AI_REQUIRED_ACTIONS` 16 动作硬校验、`acceptance_m2.gd` 断言、`_selftest_assembly.gd` 反例校验 | `Config.get_ai_config()` |
| ai_config 新节 | `local_inference / compact / warp` 新节纳入 `config.gd` 校验（只校合法性，**运行时未接**） | 同上 |

## 五、验收脚本改动

- `src\tools\run_acceptance.ps1`：新增第 ⑰ 步 `_selftest_monster_anim.gd`（180s）、第 ⑱ 步 `_selftest_assembly.gd`（240s），共 18 步；原 16 步判定不变、断言未删未放宽。
- 新增 `src\tools\_selftest_assembly.gd`（100 断言：Config 新节 / warp16 硬校验正反例 / 皮肤与存档命名隔离 / ruin 计数·区域·净空·间距锚定 / HUD 预算条 6 断言 / 床 bbox / M1M2M3 运行时）。
- mock 冷启动 2 败（12-19 日志 `acceptance_20261219_184648.log`）：根因为测试同帧 3 次 DPAPI 阻塞帧 delta（非 mock 冷启动），修复已在 12-19 P0 落在 `_selftest_m5b_bridge.gd`（`_settle_frames/_prewarm_mock`）。本轮全量 18 步与 bridge 单跑两次均 **235/0、exit 0、预热握手 tries=1 attempts=1**，未复现；B1 生产代码本轮零改动。

## 六、遗留 / 待确认（不阻塞本轮交付）

1. **monster_anim 纯视觉字段**：`hitstop` / `screenshake` / `player_knockback` 本轮未接（数据保留；`hitstun` / `knockback_mult` / attack 帧事件 / M1 M2 M3 机制已接）。
2. **ruin_decor 口径由 dev 解释，需策划确认**：(a) `min_dist_cells` 按「同键最小间距」实现（异键仅不占同格）；若原意为跨键全局最小间距，48 格环带放不满 7 件，需策划/美术确认；(b) `pollution_edge` 取「到污染中心距离 ∈ (r, r+3) 且非 border/camp/pollution/danger」，其中含 forest 格（森林圈 (48,48) r9 与污染圈重叠）；(c) `decal_ruin_holo` 密度 0.004×污染区 65 格期望 0.26 件，纯抽样会整类为 0，dev 侧对 `density>0` 的低密度贴花加了「哈希首位合法格保底 1 件」（未改策划数据）；(d) column×3 / arc×2 同键间距 6.0 靠 DFS 组合搜索在环带放满（column 3 / beam 2 / arc 2；holo 1 / panel 4 / pipe 2）。
3. **皮肤图为非透明底概念图**（白底圆盘头像，美术验收已注「透明底抠图另开单」），卡面与 HUD 圆形头像在深底上可见白底圆盘；待美术透明底批次。
4. **本地 1.5B / LocalBridge**：按 host 指示暂缓；`ai_config.mode` 仍 `local`，`local_inference/compact/warp` 仅配置校验。ByokBridge B1 三键未动。
5. 设置页新增皮肤行后总高度靠 `KeybindScroll` 最小高度 150→112 缓解；`_selftest_m4_menu` 已过，设置页未单独截图目检。
6. 美术后续单（不阻塞）：F 地形 48 件、A 战斗图集、B3 命名头像、透明底抠图。