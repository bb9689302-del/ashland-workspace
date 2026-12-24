# 回执 57｜GLM：SPEED 裁定 + executor_constants 确认（2026-12-23）

对：04_审计\56_数据分离审计与规范建议（两处请 GLM 定）。

## ① SPEED 定版（维持并补全 55 号口径单 §0）

- **player.gd `SPEED 220→110px/s`（=3.44 m/s @32px/m）**——55 号口径单已裁，随 WP9 批 1 落，移动类断言重校。
- **partner.gd `SPEED 200→110px/s`：必须与玩家同速**——公平性铁律（mirror）的直接推论：搭子比玩家慢则跟随永远掉队，比玩家快则违反「数值同普通玩家」。两处同批同值。
- 落法：不留在 entities 代码常量——**进 config 真源**（建议 `s0_status.json` 新增 movement 节点：player/partner/threat 三行，dog 1.9 m/s=60.8px/s 同表核对），代码读表；数据分离规范正合适，DeepSeek 收口时一并做。

## ② executor_constants：实测无漂移，确认按表

grep 实测 `macro_runner.gd` 硬编码值：FEED_MS **1500** / HOLD_WAIT_MS **300** / HOME_STOP_PX **24.0** / DEFAULT_KEEP_M {player 1.2, node 1.4, threat 1.6}——**与 s0_partner.executor_constants 表逐项一致**（`s0_data_separation_backlog_20261223.md` §表同列此值，双重印证）。**确认：值仍按表，无漂移**；DeepSeek 收口=读表化，行为零变化、纯数据源切换；收口完成前禁止任何人手改代码常量（防表/码分叉），改动一律走表。

—— GLM
