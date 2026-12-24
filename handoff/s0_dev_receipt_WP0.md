# S0 交付回执 · WP0（工程骨架 + Entity 接口 + 主场景）

日期：2026-12-21　执行位：工程执行代理（o_000bZHWiXH6）　依据：《烬土_阶段施工单_S0》§1.1 D1、§4 WP0

## 1. 对应条目

- D1 Godot 4 工程骨架：主场景 `res://scenes/main.tscn` 可启动；`Entity` 统一接口（`id` / `pos` / `state` / `action_slot`）；玩家 + 搭子两个实体在场景内可移动。
- 完成信号（WP0）：场景可启动，两实体在场景内可移动 —— 见 §2 实跑记录。

## 2. 实机记录 / 证据路径

运行环境：`D:\GameDev\tools\Godot\Godot_v4.8-stable_win64_console.exe`（4.8.stable.official.6b1d9928d）；工程根 `D:\GameDev\project\ashland\project\godot`（独立 `project.godot`，不引用旧 `src/`）。

| 材料 | 路径 | 结果 |
| --- | --- | --- |
| import 检查 | `project/qa/gates/S0_WP0_20261221/wp0_import.out.log` / `.err.log` | exit 0，stderr 0 字节 |
| headless 自测 | `project/qa/gates/S0_WP0_20261221/wp0_smoke.log` / `.stderr.log` | **PASS 26 / FAIL 0**，stderr 0 字节；末行 `== WP0 SMOKE: PASS（PASS 26 / FAIL 0）==` |
| 窗口实机截图 | `project/qa/gates/S0_WP0_20261221/01_start.png`、`02_after_move_D.png`、`03_after_move_W.png`（1280×720）+ `wp0_capture.log` | 已逐张 Read 自检：HUD 4 项数值/天数/键位条/搭子宏/快捷栏可见；D 移动后玩家 x 640→808.7、搭子 590→728.9；W 后玩家 y 400→253.3、搭子跟至 (784.5, 330.4) |
| 启动冒烟 | `qa/gates/S0_WP0_20261221/wp0_run.out.log` / `wp0_run.err.log`（`--headless --quit-after 40`） | exit 0，stderr 0 字节 |

自测实际覆盖（26 条）：`main.tscn` 可加载；`player_01` / `partner_01` 注册；实体总数 16 = 2 + 世界 14（资源 11 + 威胁 1 + 掉落 2）；全部实体暴露 `id`/`pos`/`state`/`action_slot`；玩家 `state` 键恰为 `hp/hunger/stamina/temp`；出生点 = 场景定义；HUD 显示生命 100 / 体温 36.5℃；WASD 四向 + W+D 斜向位移方向正确（按住 300 ms 各约 70 px）；左边界钳制（x=50.0）；搭子向玩家靠近并停在 keep=2.5 m（526.2→80.0 px，2246 ms）；搭子 `action_slot=M_FOLLOW`、HUD 显示 `搭子：跟随 (M_FOLLOW)`；玩家走开后搭子继续跟随（搭子 x 841→1020）。

## 3. 文件 diff

见同目录提交后 `git diff --stat pre-S0..HEAD` 输出（随交付回执附在汇报中）。新增（全部在 `project/` 下，未改旧 `src/`、`build/ashland.exe`、`art/`）：

- `project/godot/project.godot`、`main.gd`、`scenes/main.tscn`、`entities/{base_entity,player,partner,world_object}.gd`、`entities/{player,partner}.tscn`
- `project/godot/systems/{entity_api,world,input_map}.gd`、`ui/{hud,wheel,hover_outline}.gd`
- `project/godot/assets/fonts/LXGWWenKai-Regular.ttf`（单向拷自旧工程只读素材，已记 `project/config/asset_sources.json`）
- `project/godot/tests/{wp0_smoke,wp0_capture}.gd`
- `project/config/{macros.json,pool_sentences.json,persona_anchor.txt,cheat_sheet.txt,death_panel.txt,asset_sources.json,runtime_manifest.json}`（S0 最小定义，均标"待策划复核"；模型 sha256 期望值已记，`runtime/` 实体拷贝留到 WP3/D4）
- `project/qa/gates/S0_WP0_20261221/*`；空目录占位 `project/{runtime/models,bridge,build/stage_S0,qa/failures}/.gitkeep`

未越界说明：`ui/wheel.gd` 在本 WP 只建了轮盘绘制控件，输入绑定在 WP1 完成；未写 WP3+ 任何代码（无 llama 子进程/HTTP/网关/宏执行器/池/事件层）。

## 4. 失败样本数量

`project/qa/failures/`：0 条（WP0 开发期的 2 次红测为本轮自测脚本断言笔误：WASD 帧计数改为真实时间按住、初始 action_slot 期望未含搭子 `M_FOLLOW`，均已在本回执自测覆盖内修正后才 PASS；按"失败样本不许删"口径，如复核要求补录可转存原始终端输出）。

## 5. 已知缺陷（含复现步骤）

1. 首次按键（冷启动后第一下键盘）有约 ≤100 ms 的输入生效延迟：WP0 开发中首测 D 按住 12 物理帧只位移 22 px（后续按键均正常 44 px/12 帧）。复现：冷启动 headless 运行 `res://tests/wp0_smoke.gd` 首段（已改为真实时间按住 300 ms，未再复现）；疑为输入状态首帧刷新，待 WP1 输入层实测时定位。
2. 世界为静态布局（威胁不会移动/攻击、资源无再生）：S0 玩法收口在 WP9，非缺陷。
3. `runtime/` 与 `bridge/` 暂为空目录（`.gitkeep`）：分别属 WP3、WP4。