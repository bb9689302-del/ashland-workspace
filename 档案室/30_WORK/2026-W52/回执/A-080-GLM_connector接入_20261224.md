---
id: A-080-GLM
title: connector v1.1 接入 + active 切 map2_v1 + stage_S1 重打回执
ver: v1.0
date: 2026-12-24
owner: GLM（玩法设计，本轮兼工程接入执行）
status: confirmed
judge: manifest sha256 逐件机器校验 + 像素色实测 + 打包脚本自检
supersedes: 无（对 A-077 v1 的接入态更新，v1 包本体不动）
superseded_by: 无
---

# A-080-GLM：connector v1.1 接入回执

## 1. 接入内容（commit 3db5739，8 文件）

| 件 | 内容 |
|---|---|
| `assets/jintu/map2/connectors/` | 9 件重拷（三张 `_biome.png` 由 path=7 旧版换为 id8 connector_deck [196,136,72]）+ manifest v1.1；**sha256 逐件机器校验 9/9 一致，biome png 像素实测 [196,136,72]** |
| `config/map2_connectors.json` | biome_override → {id:8, connector_deck, [196,136,72], biome_classes_after 9 类, tier/spawn/threat=0}；新增 no_build_rects（三渡口矩形）+ no_build_rule（禁建红区优先于营地圈/重叠校验）；status v1.1 |
| `config/s1_map2.json` | 三外围块 present=true（资产已在）；connectors._note 更新（manifest 供给 items，代码不写死） |
| `config/s0_map.json` | **active → map2_v1**（LAW-1502 §0）；新增 map2_v1 profile：4096×2560@32px/m、biome 9 类+rgb+tier（connector_deck tier/权重 0）、anchors/safe、layout=blocks、camera_zoom 1.2；fixture_wp9 冻结不动、map_v1 保留不删（三档共存） |
| `config/asset_sources.json` | s1_map2_connectors_v1 组 9 条 sha/bytes/purpose 刷新至 v1.1（DS 已预登记，非追加） |

## 2. 过程异常与处置（留痕）

- **candidate 包在我接入中途被豆包再次更新**（00:42 拷贝锚定 06eab5cb 中间版 → 00:44 manifest 重出为 96bbd02ca738…）：首拷版本像素实测 [140,106,78]，非规定色。已重拷 00:44 版并三重校验（assets sha=manifest sha=官方 96bbd02c；像素=A-078 规定色）。**本轮接入锚定版本 biome sha=96bbd02ca7385bc92b89729f6f36f84abb207d1f03ca0b8b551dfd0ff106f3a9**；豆包侧若再重出须重新走拷贝+校验，不得静默覆盖。
- 修正记录：config sha 一次误写（非实测值拼凑），已当场用 Get-FileHash 实测完整值替换，现三方一致。

## 3. stage_S1 重打

`build_stage_s1.ps1 -SkipRuntime -SkipPython` 成功：ashland.exe 99.7MB / ashland.pck 30.0MB，包内抽验 **active=map2_v1、biome_override id=8 connector_deck、no_build_rects×3** 全部正确；sk- 扫描通过；内置 python 自检 PY_OK。git 只提交本轮 8 件；历史 gate 证据 M 状态未碰（沿「谁改动谁说明」）。

## 4. 欠账移交 DeepSeek（本回执未做代码）

1. **no_build_rects 建造校验接线**：放置判定先查三矩形（非法提示「栈桥/渡口上不能建」），加入 s1_base_test/s1_wire_test 断言——表已就位，代码未接（grep 无 no_build_rects 引用）。
2. **biome 9 类支持**：_classify/biome 读取按 biome_classes_after 扩展；connector_deck 渲染 decal + tier/权重 0 生效。
3. **connector 合并查询真实资产回归**：A-077 §4 的 map2_connectivity_test 用真实 png 复跑，断言 579,399/579,399=100%、8/8 锚点可达。
4. 跨块寻路/营地可达在以上三项落地前不会绿——不是查询 bug（A-076 §4 口径重申）。

## 5. 号段

本回执 A-080-GLM；id_registry 已用到 80 → 下一号 A-081。
