# 48 方格 vs 2:1（48×24）比例/锚点 MOCK — T-093 美术第①件

> 状态：**mock（几何/比例/锚点验证），不是地表成品、不是 tile、不是 P0 美术验收件。**
> 日期：2026-12-29 ｜  owner：豆包/art ｜ 依据：T-093、R-086 放行、DS《T-092 iso 评估》§2/§8、REC-20261229-ART-01。

## 看什么

- `mock_compare.png`：同逻辑阵列两版对照（左旧 48 正方格〔已停，仅对照〕／右 T-093 锁定的 2:1 DIAMOND_DOWN 48×24）。
- `mock_square48.png`、`mock_iso48x24.png`：单版大图。
- 角色取 t086 `player_walk_8dir_8x8.png` 第一行第 0 帧：实测可见高 **37px**、中心 x=24、脚底边界 y=47；脚底中心对齐格中心，即 `IsoYSort` 的 `y_sort_origin=feet`。
- 量线：当前 `48/37=1.30`；P2 真 8 向目标可见高 ≈40px → `48/40=1.20`，P2 后按实测复锁。
- 脚下椭圆仅为 AO 示意；正式接触阴影用 `assets/jintu/fx/shadow_soft.png`（参数走 `s1_visual.json`/后续 iso 视觉表）。

## 与 DS 渲染壳的一致点（不重造公式）

- 投影：`iso = ((x/32−y/32+1)·24, (x/32+y/32+1)·12)`；Godot `TILE_SHAPE_ISOMETRIC` + `TILE_LAYOUT_DIAMOND_DOWN`，`tile_size=48×24`，`map_to_local(0,0)=(24,12)`（T-092 实测往返 14/14）。
- 1 逻辑格 = 1m = 32 逻辑 px；`Entity.pos`、`move_and_slide`、walkmask（512×320）、寻路、建造、碰撞、夜袭全部不动，只切渲染/投影/相机/拾取/Y-Sort/锚点。
- 地表只画 flat 顶面菱形，格间无厚度/无逐格花纹；厚度 lip 仅世界南缘与水岸外缘。物件（菌/树/岩/建筑/道具/桥）是自由精灵，不做 veg/rock/big tile；decal 在 IsoYSort 之下独立层；水是 oa 地表 kind，通行只走 walkmask。

## 不在本件范围（T-093 后续序号）

② wl→oa→mu 48×24 可平铺地表（每生态约 8 kinds、局部均质；mu 按 2:1 重画）；③ iso DualGrid 16 件×2 对 + 水岸；④ decal 按 iso 轴；⑤ f07c/d658/cd3a 大件切分/PPU/脚底锚点；⑥ 南缘 lip。P2 角色真 8 向未开。

## 复算

```powershell
python art\raw\candidates_v2\20261229_s2_iso48x24\tools\build_ratio_mock.py
```

产物 sha/尺寸/源 sha/几何参数见 `mock_manifest.json`。
