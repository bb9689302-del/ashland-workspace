# T-093 E1 交接 · 2:1 等距渲染壳：Y-Sort 深度 / 脚底锚点 / 投影公式（给 GLM / 豆包）

- 日期：2026-12-29　任务：T-093（E1 一屏渲染壳，P0 内）　落盘：`D:\GameDev\project\ashland-s2`
- 规格锁：**2:1 等距**、TileSet `ISOMETRIC + DIAMOND_DOWN`、tile **48×24**、1 逻辑格 = 32px = 1m、地表 flat 无厚度（临时 flat atlas 占位，`art_status=temp_pipeline_only`，真件同名替换）。
- 逻辑内核 / walkmask / 寻路 / 建造 / 物理 / 碰撞**零改动**；只切渲染层（投影 / TileSet / 锚点 / Y-Sort / 相机 / 输入映射）。

## 1. 唯一公式源：`res://systems/iso_view.gd`（静态，无 class_name，调用方 preload）

令逻辑坐标 `p = (x, y)`（px，原点世界左上，32px=1m）；`cx = floor(x/32), cy = floor(y/32)` 为逻辑格。

```
to_render(x, y) = ( ((x - y)/32 + 1) * 24 , ((x + y)/32 + 1) * 12 )      # 逻辑 px → 等距画布 px（节点用，screen = canvas * camera）
to_logic(rx, ry): u = rx/24 - 1 ; v = ry/12 - 1 ; x = (u + v) * 16 ; y = (v - u) * 16
cell_center(cx, cy) = ((cx + 0.5) * 32, (cy + 0.5) * 32)
cell_of(p) = (floor(x/32), floor(y/32))
screen_to_logic_dir(d) : 屏幕 WASD 方向 → 逻辑方向（未归一）：↑(0,-1)→(-1,-1)；→(1,0)→(1,-1)；↓(0,1)→(1,1)；←(-1,0)→(-1,1)
iso_bbox_of_rect(Rect2) : 逻辑矩形 4 角投影后的最小包围盒
depth_y(p) = to_render(p).y
```

实测锚点：`to_render(1088,576) = (408,636)`；`to_render(1104,592) = (408,648)`（= `cell_center(34,18)` 的等距中心）；出生点 `to_render(1112,576) = (426,645)`；搭子 `to_render(1076,596) = (384,639)`；scope `Rect2(448,192,1344,768)` 的等距包围盒 `(-360, 252, 1584, 792)`。

## 2. 脚底锚点公式（精灵 / 物件美术接入用）

- **proxy 节点原点 = 实体逻辑 `pos` 经 `to_render` 投影后的点 = 脚底（逻辑坐标里约定的落地点）**。
- 精灵/物件直接用现有本地偏移，**锚点公式不变**：`proxy.position + sprite.position(本地)`，其中 `JintuArt.FEET_OFF = {tree:18, rock:15, grass:11, item:10, threat:15, player:15, partner:15}`；`JintuActorSprite.setup(..., feet_off)` 的本地偏移/缩放同上屏一致。
- 也就是说：画一屏新贴图时，**脚底落在贴图 (0, y_feet) 位置**，与 `JintuArt.FEET_OFF` 同口径即可；不必自己再套一遍等距矩阵（渲染壳的 `IsoProxy` 已把逻辑实体子节点 reparent 到 proxy，本地变换不变）。
- 地上菱形覆盖：逻辑格 `(cx,cy)` 的投影菱形中心 = `to_render(cell_center(cx,cy))`，宽 48 高 24；Godot `TileMapLayer.map_to_local(cx,cy)` 自带半格偏移，所以地表层 `Ground.position = (0, 12)`（`tile_h/2`）——**新 atlas 只换 PNG，不要改层位置**。
- 世界物件/角色贴图是屏幕正向的竖立精灵（不斜切不变形），只按 proxy 的 `position.y` 参与 Y 排序。

## 3. Y-Sort 深度键（统一 `IsoYSort`）

- 唯一 Y-Sort 容器：`IsoRender/IsoYSort`（`y_sort_enabled = true`），每个逻辑实体（World 下 + Entities 下的 `Entity`）一个 `IsoProxy` 子节点。
- **深度键 = `proxy.position.y = depth_y(p) = ((x + y)/32 + 1) * 12`**；与逻辑 `x + y` 严格单调（`x+y` 越大越靠前 / 屏幕越靠下）。
- 贴地物件/建筑的"占位基点"写**逻辑脚底位置**即可；同一格或对角线相邻想抢前后，用逻辑 `x+y` 调（差 1m 即差 12px 深度）。
- 逻辑实体本体 `visible=false`，物理体/`move_and_slide`/碰撞/mask 全留在原逻辑树照常跑；子节点 CanvasItem（Sheet/AO/BlobShadow/Mood/deco Sprite）被 reparent 进 proxy（保留本地偏移）。
- 新增实体无需手动建 proxy：`IsoRender` 每 0.2s 扫 `World`/`Entities` 下新增 `Entity` 自动建代理（其后补 CanvasItem 子节点也会被收编）。

## 4. 各生态当前覆盖与替换口

- E1 只铺 scope：逻辑 `cx 14..55 × cy 6..29`（42×24=1008 格）；`cx < 40` = `eco_wl`，`cx >= 40` = `eco_oa`（世界逻辑 x=1280 硬边界，**无过渡件**）；`eco_mu` 源已挂 TileSet 但 scope 内未使用（P1 全图才用，且 mu 地表需重画成等距）。
- 替换真件：同名覆盖 `res://assets/jintu/tiles/iso/iso_{wl,oa,mu}_ground.png`（每生态 `ground_cols × ground_rows` 格，每格 48×24 flat 菱形，透明处透暗底）；如变体数/行列变，改 `project/config/s2_tiles.json::ecos.<eco>.ground_cols / ground_rows`，代码零改动。
- decal 层：`IsoRender/Decals`（IsoYSort 之下）；`s2_tiles.json::decals` 条目 `{name, path, pos_px:[逻辑x, 逻辑y], offset_px:[dx,dy], scale}`，自动按 `to_render(pos_px)` 落位。E1 为空。
- 过渡（Dual Grid 16 件）与 wl/oa 之外的新生态（P1）按 T-091 排期，不在 E1。

## 5. 输入 / 相机 / 叠加层口径（已接线）

- 左键点地/悬停拾取：`EntityAPI.world_to_screen / screen_to_world` 已按 `IsoView` 复合（屏幕→等距画布→逻辑 px）；逻辑 `pick_at / clamp_to_walkable / walk_status_at / 建造吸附` 全部照旧吃逻辑坐标。
- WASD：屏幕方向经 `screen_to_logic_dir` 反投影成逻辑方向，速度/限长/物理墙滑动不变（屏幕↑沿等距左上走）。
- 相机：靶心 = `to_render(player.pos)`，clamp 到 `iso_bbox_of_rect(scope)`；zoom 仍读表（map2 zoom=1.2）。
- 叠加层：`HoverOutline`（锁定/悬停弧、徽章、提示行、F 指向线）与 `ThreatAI._draw`（前摇红圈）均已走 `to_render(e.pos)`；**弧/圈半径仍按逻辑 px 画（屏幕圆）**——如需贴合菱形可后续改椭圆，E1 不铺。
- 实体文字层（你 / 动作槽 / 搭子气泡+名+沉默姿态 / 物件近距名+剩次/HP）由 proxy `_draw` 镜像复画；**纯 `_draw_legacy`（无 CanvasItem 子节点、贴图缺失兜底）实体不被代理不隐藏**（`stats.unmirrored_legacy` 计数，E1 限制）。

## 6. 文件 / 接口

| 文件 | 角色 |
|---|---|
| `project/godot/systems/iso_view.gd`（新） | 投影唯一真源静态类；`is_active = s2_tiles.json enabled && projection==iso_2_1 && map_profile==map2_v1` |
| `project/godot/systems/iso_render.gd`（新） | 渲染壳：Ground / Decals / IsoYSort / IsoProxy / 文字层镜像 / `setup(world, entities_root)` / `info()` / `camera_bbox()` / `proxy_of(e)` |
| `project/godot/systems/s2_tile_map.gd`（改 iso-only） | `ISOMETRIC+DIAMOND_DOWN 48×24`，`position=(0,12)`，每生态 Atlas 源（`JintuArt.tex`），只铺 scope；`info()` 含 scope/stats/art_status |
| `project/config/s2_tiles.json`（v2） | `projection:"iso_2_1"` / `tile_size:[48,24]` / `logic_cell_px:32` / `scope_rect_px` / ecos / `dual_grid.enabled:false` / `decals:[]` / `art_status:"temp_pipeline_only"` |
| `project/godot/main.gd`（改） | `_setup_iso_render()`（world.build + 锚点后建 IsoRender 挂 Main）、`_update_map_camera()` iso 分支、`var iso_render` |
| `project/godot/systems/world.gd`（改） | `_iso_mode`；iso 时 `_setup_tile_layers()` 不建 TileBase、`_draw()` 整段跳过（逻辑/物理墙代码未动） |
| `project/godot/systems/entity_api.gd`（改） | `world_to_screen / screen_to_world` 经 `IsoView` 复合（iso 时） |
| `project/godot/entities/player.gd`（改） | WASD 经 `screen_to_logic_dir` |
| `project/godot/ui/hover_outline.gd` / `systems/threat_ai.gd`（改） | `_rp()` / 圆心 `to_render` |
| `project/godot/tests/iso_render_test.gd`（新） | E1 门禁 74 项（A 数学 / B 接线 / C TileSet 对齐 / D Y-Sort 代理锚点 / E 相机输入 / F 跟随 / G map_v1 不启） |
| `project/qa/tools/build_iso_e1_tiles.py`（新） | 临时 flat iso 地表生成（由 T-090 临时 48px 地表投影） |
| `project/qa/tools/e1_iso_capture.gd`（新） | 窗口模式实拍（spawn 一屏 + zoom1.8 近景） |
| `project/godot/assets/jintu/tiles/iso/iso_{wl,oa,mu}_ground.png`（新，临时） | 192×24（4 格）flat 菱形占位 |
| `project/config/hardcode_whitelist.json`（重生成） | 登记 `iso_view.gd`(engine) / `iso_render.gd`(presentation) |
| `project/qa/tools/build_data_sep_whitelist.py`（改） | FILE_CLASS 增 2 条 + 表头口径更新 |

## 7. 给美术的替换清单（P1 前）

1. wl / oa：按 Gemini 板（每生态≈8 kinds）切 48×24 flat 菱形、可平铺、无厚度无描边 → 同名 `iso_{wl,oa}_ground.png`（`ground_cols` 改 8，`ground_rows` 可 1）；须透明边 alpha 干净。
2. mu：等距重画（现菌区展示图为正交方格板不可直接用）。
3. 过渡：三生态 16 件 iso Dual Grid（wl↔oa、oa↔mu）+ 水岸重点对；到件前 E1 保持硬边界。
4. 物件/角色：沿用现透明 PNG 竖立精灵 + 脚底 `FEET_OFF` 偏移即可上屏；不要预烘焙等距斜切。