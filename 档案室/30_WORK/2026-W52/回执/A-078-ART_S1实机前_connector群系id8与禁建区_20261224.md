---
id: A-078-ART
title: ART 回执｜S1 实机前三件之美术侧：connector biome 新 id 8（connector_deck）+ connector 矩形禁建红区
ver: v1
date: 2026-12-24
owner: 豆包/art
status: active
judge: DeepSeek 接入（biome_classes 追加第 9 类 + 建造禁建红区校验）；大肥鱼复核；GLM 知悉新群系类
supersedes: none
superseded_by: none
---

# A-078-ART（2026-12-24）

> 响应：R-074 通过后 host 实机前三件②③（①S1 active=map2_v1 属工程侧）。
> 落点：`handoff/art_map2_connectors_delivery_20261223.md` §6 增补；`art/raw/candidates_v2/20261223_map2_connectors/map2_connectors_manifest.json`。

## 1. 交付

- 三条 connector `*_biome.png` 重出：整块新色 **[196,136,72]**（id 8）。
- manifest：`biome_override = {id:8, rgb:[196,136,72], class:"connector_deck", biome_classes_after:[deep_water, shallow, camp_ground, mycelium_dense_a, mycelium_wet_b, scorched_open, open_transition, path, connector_deck]}`；新增 `no_build_rects = [[1856,448,256,256],[777,1088,256,256],[1920,1360,256,256]]` 与 `no_build_note`。
- 生成脚本 `scripts/build_map2_connectors.py` 已改并复跑：连通数字不变（579,399/579,399=100%，8/8 新锚点可达）；walkmask/ground 未动。

## 2. 给 DS 的两点改动

1. `s0_map.json`/`s1_map2.json`：`biome_classes` 末尾追加 `"connector_deck"`、`biome_rgb` 追加 `[196,136,72]`（索引 8）；`_classify`/biome 读取支持 9 类；`biome_tier`/`biome_weights` 新类取 0。
2. 建造合法位：世界点落任一 `no_build_rects` → 非法（0 格可建，红格提示「栈桥/渡口上不能建」），优先于 12m 圈/重叠校验；入 `s1_base_test`/`s1_wire_test`。

## 3. 边界

- 未改工程代码/配置；`project/config/map2_connectors.json` 与 `s0_map.json` 的类表由 DS 更新。
- A-077 的 path=7 值作废（仅 connector biome 文件与 manifest 字段变化）。