---
id: A-081-ART
title: ART 回执｜S1-A2 腐犬朝向第1批：down idle/move 序列（64×48，行0/1）
ver: v0.9
date: 2026-12-24
owner: 豆包/art
status: active
judge: DeepSeek 接入 threat 朝向；大肥鱼复核；GLM 知悉（玩家可见名仍为腐犬）
supersedes: none
superseded_by: none
---

# A-081-ART（2026-12-24）

> 响应：host 2026-12-24「②继续 hound 四向 + player/companion run/gather/attack 缺帧」。
> 本批为**分批交付第 1 批**，只含腐犬朝下 idle/move；up、其余动作与人类缺帧见 §4，不谎报全量。
> 资产包：`art/raw/candidates_v2/20261224_s1_hound_dirs_pack/`，manifest `hound_direction_manifest.json`。

## 1. 交付物

- `final/art/jintu/sheets/monster_wasteland_dog_sheet_down.png`：384×240（与旧表同格网/同尺寸），**行0 idle×4、行1 move×6**，行2–4 透明；64×48、锚 (32,42)。sha16 `887947cbd4ffeff8`，18722 B。
- QA：`qa/hound_down_sheet_x4.png`（sha16 `7743fc79ba3966b2`）：投影分帧 4/6 命中、无邻格裁切、品红幕布键控干净、两脚本行高一致。
- 源条与分帧留档：`strips/hound_down_{idle_v3,move_v1}.png`、`cutouts/`、`build/`；被否的 idle v1/v2 也留档（偏横向侧影），不删。
- 造型锁定：瘦长**非 Q 版**四足腐犬、暗锈褐皮毛、背肩紫灰钙化菌毯、暗红眼；无项圈/狗牌/衣物等民用配件（沿用 A-073 教训）。

## 2. 视角口径

- 三次生成中 idle v1/v2 偏纯侧视；v3 为**前 3/4 纵深站姿**。对照已接入的 `player_sheet_down.png`（同为前 3/4、非正面对称）后判定 v3 与 S1 俯视角语言一致，选定。
- side/左向本批不重绘：复用旧 `monster_wasteland_dog_sheet.png` + `flip_h`；**遗留**：旧表犬头朝画面左，而 `facing.flip_left` 注释约定 side 默认右向，需 DS 接入时核对默认镜像基线（见 §3 caveat）。

## 3. 给 DS 的最小接入（美术未改工程/配置）

真源 `project/config/s1_visual.json::facing.views.threat` 现仅 `sheet_ready=false` 与 down/up/side 全 5 行映射。`JintuActorSprite._resolve` 为「该 dir×anim 有行且 ready、且 tex 非空才用新表，否则回退 base」。建议本批只增量配 down 两动作，其余自动回退：

```json
"threat": {
  "rows_by_facing": { "down": {"idle": 0, "move": 1} },
  "tex_by_facing": { "down": "res://assets/jintu/sheets/monster_wasteland_dog_sheet_down.png" },
  "sheet_ready_by_facing": { "down": {"idle": true, "move": true} }
}
```

- 未列的 attack/hit/death、以及未出的 up：不写行或 ready=false，即回退 base 旧 6×5 表；left 仍由 `flip_h` 处理。
- 拷贝到 `project/godot/assets/jintu/sheets/`、`.import`、`asset_sources.json` sha 与 `sheet_ready`/尺寸测试由 DS 走；本回执 sha 为 art 源 sha16，接入后以 DS 实测全量 sha 为准。
- caveat：旧 side 朝向（画面左）与「side 默认右向」约定的 flip 基线请一并核对。

## 4. 未做 / 后续批次（#36 保持 in_progress）

1. 腐犬 `up` idle/move（背面纵深）；down/up 的 attack/hit/death。
2. 腐犬 side 右向基线核对，必要时单独重绘而非镜像丢细节。
3. player/companion 的 down/up 追加 run(行2,n6)/gather(行3,n5)/attack(行4,n5)，432×440、锚(36,84)、scale 0.088；无框发光眼等锁定特征沿用 A-073。
4. 本批仅离线切帧 QA；步态幅度/滑步/帧漂移/zoom1.2 可读性需 DS 可运行包实机核对，若需调帧速只动 `s1_visual.json` 表值。

## 5. 关联

- 规格与人类朝向包：A-071/A-072/A-073-ART、`20261223_s1_directional_pack/`、`handoff/art_s1a_direction_hud_delivery_20261223.md`。
- 旧犬源：`project/godot/assets/jintu/sheets/monster_wasteland_dog_sheet.png`（384×240，行 idle4/move6/attack6/hit2/death6）。
