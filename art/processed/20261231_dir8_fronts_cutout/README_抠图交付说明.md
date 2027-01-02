# 角色正面立绘透明抠图（八向输入）— 2026-12-31

- 来源：player = `deliveries_refs\T-088_player_tachie\player_tachie_front_v1.png`（768×1344）；7 搭子 = `project\godot\assets\art\skins\<skin>_front.png`（260×660）
- 处理：mediakit-cli image remove-image-background（scene=general，PNG 透明底，保持原画布尺寸，未裁边）
- 画布/尺寸与原图一致，可直接当 Holopix 八向输入；本轮仅抠图，未修边/调色/改图
- 未入库：`project/config/s2_actor_dir8.json` 仍为 bridge_t086 占位，等真八向帧到后再替换

| 角色 | 文件 | 字节 | sha256(前16) |
|---|---|---|---|
| player | player_front_cutout.png | 727948 | dede725ad7901369 |
| archivist | archivist_front_cutout.png | 298877 | 033cb74c6784d0ff |
| botanist | botanist_front_cutout.png | 310503 | cbb30e34efdfdc85 |
| crafter | crafter_front_cutout.png | 309563 | 8dc1a16dc473b80e |
| explorer | explorer_front_cutout.png | 297949 | 2fcf1b50189f8d68 |
| mechanic | mechanic_front_cutout.png | 281338 | e74f2ba617362409 |
| scout | scout_front_cutout.png | 305282 | 7d8c66b44909f7b3 |
| survivalist | survivalist_front_cutout.png | 289162 | a53a388ebe1dedda |
