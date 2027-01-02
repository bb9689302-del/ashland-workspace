---
id: A-117-ART
title: T-095 画面质量门 · visual target prototype（一屏 2:1 等距小样，temp_prototype_only）
ver: v1.0
date: 2026-12-30
owner: 豆包/art（DS 侧程序实现）
status: active（一屏小样+对比+回归已落盘；全部 temp 资产，未接 P1/P2、未动逻辑/walkmask/建造/物理）
judge: T-095 当前 P0 visual target prototype；大肥鱼复核 + host 实机验目标效果
stage: S2-P0
supersedes: []
superseded_by: null
---

# A-117-ART · T-095 visual target prototype（2026-12-30）

## 1. 三行结论

1. **一屏目标小样已出**：`project/qa/gates/T-095_20261230/t095_proto_v6.png`（1280×720 实机）+ `_closeup.png`；对比图 `t095_compare_before_after.png`（旧 E1 vs v6）与 `t095_compare_vs_target.png`（旧 E1 / 原型 / host 概念目标三联，仅效果参考不抄元素）。观感：菱形硬边消失、紫灰黄昏地表 + 暖营火光池 + 冷光菌 + 羽化 decal + 接触 AO + 暗角/雾/细颗粒，HUD 保持清晰。
2. **做法（纯表现层）**：地表低频成块选种 + 4 邻格双线性 smoothstep 软混合 shader（反算逻辑 px）+ 紫灰调色/苔尘/土路/细颗粒；黄昏 `CanvasModulate` + 暖营火 `PointLight2D` + 2 冷光菌灯；羽化 Gemini mu_decal + temp 营火/青菌/18 点孢子；每 IsoProxy 接触 AO；角色 `self_modulate` 统一色温；后处理在 layer=0（HUD layer=1 未被压暗）。开/关=`project/config/s2_visual_proto.json::enabled`，`false` 即回 T-093 E1 原画面。逻辑/walkmask/建造/物理/`s2_tile_map` tile 数据未改一行。
3. **回归与提交**：commit `3f51ba1`；`iso_render_test` 74/0、`data_separation_test` 55/0（白名单 1600→1694，新增 94 条全属 `iso_visual_proto.gd`）、`map2_world_test` 52/0、`map2_connectivity_test` 13/0、`s1_close_test` 31/0；`s1_visual_test` 97/1 与 T-093 基线逐条一致（t086 `.import` 缺失既定 fail，非本次引入）。

## 2. 交付物（已落 ashland-s2）

- 说明：`handoff/t095_visual_target_prototype_20261230.md`
- 代码/配置：`project/config/s2_visual_proto.json`、`project/godot/systems/iso_visual_proto.gd`(+`.uid`)、`project/godot/systems/shaders/iso_ground_fx.gdshader`、`iso_post_fx.gdshader`、`iso_render.gd`（仅 setup hook + info 键）
- temp 资产（10 PNG + 10 `.import`，真件同名替换）：`project/godot/assets/jintu/proto/`（wl8_inpaint_atlas、glow_soft_white、light_radial、campfire_proto、mushroom_cyan_proto、spore_dot、proto_mu_decal_02/09/10/15）
- 工具：`project/qa/tools/build_iso_visual_proto_assets.py`、`t095_visual_proto_capture.gd`、`t095_make_compare.py`；`build_data_sep_whitelist.py` + `project/config/hardcode_whitelist.json`（重生成）
- 证据：`project/qa/gates/T-095_20261230/`（v1..v6 迭代+json、v6 主图/近景、两张对比图+metrics、各测试 json、`T-095_20261230_manifest.json` 32 项 sha256+commit）

## 3. 关键风险 / 待决

- **全为 temp 原型**：`art_status=temp_prototype_only`；地表仍由 shader 从豆包 wl 8-kinds 软混出，非真 8-kinds tile 工艺；营火/青菌/光晕/decal 均 temp，等豆包真件同名替换。
- **角色仍在旧 sheets 回退**（t086 无 `.import`，T-091 既定）→ 仅加 `self_modulate` 补光；P2 启用 t086 后需复验锚点/色温/AO。
- **性能**：全屏地表 shader 在 1280×720 gl_compatibility 实拍正常，未测 1920×1080/低端机帧时间（P1 前补测）。
- 指标读法：v6 相对旧 E1 饱和度 0.4296→0.3583、边缘密度 0.0263→0.0225、高频占比 0.1122→0.1012（硬边/色块减弱）；对比概念目标仍偏暗/偏饱和，属 temp 资产上限，不在本单扩范围。
- 未接 P1/P2、未扩玩法、未回 48 方格、未动逻辑/walkmask/建造/物理；编号 A-117-ART 为自拟下一可用，待大肥鱼登记 id_registry。