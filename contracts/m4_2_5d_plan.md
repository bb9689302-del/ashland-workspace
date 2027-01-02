# 《烬土》M4-play「真 2.5D」地形美术方案（定稿）

> 日期：2026-12-19　配套契约：`docs/m4_playable_spec.md` §4 §5；色板与设定沿用 `docs/art_bible.md` §2 §3。
> 美术独占：本文件、`docs/art_bible.md`、`tools/gen_m4_art.py`、`assets/art/m4/*`、`docs/art_preview_m4.png`。不改 `.gd/.json/.tscn`，不改 `assets/art/wl` 与 `tools/gen_wasteland_art.py` 既有产物。

## 1. 核心目标

1280×720 全屏画面第一眼**不再是 64px 方格拼图**：无规则阵列、无直线接缝、无同形团块点阵；群系之间自然过渡；世界边界是带高度截面与投影的断崖；统一光照方向 + 软投影；地面有云影、暗角、车辙/裂痕 decals 的层次。M1/M2/M3 既有验收断言与接口不得破坏。

## 2. 选型与取舍

| 方案 | 结论 | 理由 |
|---|---|---|
| **CanvasItem shader 域扭曲 + 多采样权重混合 + 每格哈希选变体/旋转翻转**（采用） | ✅ 主方案 | CPU 生成 64×64 群系 ID 掩码传 shader；shader 内噪声域扭曲采样，按群系权重在 ≥3 个变体间软混合；变体按坐标哈希随机 90° 旋转/翻转/UV 偏移。既消除方格硬边，又保留地表细节与性能（不在 `_process` 重建图像）。 |
| Autotile 边缘四向拼接 | ❌ 不采用 | 本质仍是逐格贴图，边界形态受限，仍会读出瓦片网格；只作为旧 `_draw` 兜底路径。 |
| 大块手绘地片（整图铺地） | ❌ 不采用 | 细节密度不足、难覆盖随机群系分布，重复感反而更强。 |
| 断崖独立节点层（崖顶沿 + 崖壁截面 + 崖底投影条） | ✅ 配合 shader | 视觉边界由贴图层给出高度截面与软投影；碰撞仍用既有边界形状，视觉与碰撞允许 ≤1 格误差，玩家不可走出可走区。 |

## 3. 群系变体清单（`assets/art/m4/`，128×128 无缝可平铺）

> 除标注外均为不透明地面贴图；色系沿用 M3 废土色板；变体本身低对比细颗粒，不含任何可被一眼抓出的醒目图元（无重复绿芽/花朵/团块/同向条纹）。单格亮度 p5/p95 差 ≤12%（断崖、水面放宽）。

| 群系 | 文件名 | 尺寸 | 透明 | 设定要点 |
|---|---|---|---|---|
| 沙地 sand | `sand_v1.png` `sand_v2.png` `sand_v3.png` | 128×128 | 否 | 暖黄沙底，低频柔斑 + 稀疏淡风纹（方向略随机、不是每格成排），零星 1–2px 细砾。 |
| 砾石 gravel | `gravel_v1.png` `gravel_v2.png` `gravel_v3.png` | 128×128 | 否 | 与沙地同色系灰棕砾石，明度差 ≤8%，只靠细碎砾石颗粒区分；无浅色棋盘块。 |
| 枯林 forest | `forest_v1.png` `forest_v2.png` `forest_v3.png` | 128×128 | 否 | 暗褐腐土低对比杂色，稀疏 2–8px 细线枯枝/叶屑，不成团块。 |
| 营地 camp | `camp_v1.png` `camp_v2.png` `camp_v3.png` | 128×128 | 否 | 压实暖土底，极低对比色噪 + 稀疏 2–4px 灰烬点/细裂纹，无成团暗斑。 |
| 危险 danger | `danger_v1.png` `danger_v2.png` `danger_v3.png` | 128×128 | 否 | 暗红褐骨土/焦土，低对比，细小骨片/灼点，无大块黑团。 |
| 污染 pollution | `pollution_v1.png` `pollution_v2.png` `pollution_v3.png` | 128×128 | 否 | 低对比绿紫渍斑（明度差 ≤6%），每格至多 1–2 个 2–3px 脓光点（位置随机），隐裂纹。 |
| 绿洲湿土 oasis_ground | `oasis_ground_v1.png` `oasis_ground_v2.png` `oasis_ground_v3.png` | 128×128 | 否 | 暗润土色 + 贴地短干草簇，边缘微潮深褐；与水面相邻。 |
| 绿洲水面 A 帧 | `oasis_water_a_v1.png` … `v3.png` | 128×128 | 否 | 整格满铺青绿清透水底，深浅柔斑 + 同心柔波纹；无黑底、无封边椭圆。 |
| 绿洲水面 B 帧 | `oasis_water_b_v1.png` … `v3.png` | 128×128 | 否 | 满铺青绿水底上断续亮浪带与碎波光点，与 A 帧波光差异肉眼可辨；供帧切换/叠加。 |

## 4. 断崖构成（横向可平铺；挂在边界层）

| 件 | 文件名 | 尺寸 | 设定 |
|---|---|---|---|
| 崖顶沿 | `cliff_top_v1.png` … `v3.png` | 128×64 | 可走区地表向崖口过渡的窄沿：浅沙/腐土接岩缘亮边，顶部亮边读出落差。 |
| 崖壁立面 | `cliff_wall_v1.png` … `v3.png` | 128×128 | 深灰褐岩体不规则竖向裂隙 + 岩石颗粒 + 受光短边线；不做红褐木色、不等距竖条，避免读成木板栅栏。 |
| 崖底投影 | `cliff_shadow_v1.png` … `v3.png` | 128×32 | 崖壁下方软边暗带，上深下淡，叠在可走区边缘；横向可平铺。 |

排布：外缘断崖由「崖顶沿（贴地表边）→ 崖壁立面（向下截面）→ 崖底投影（落地面）」三层叠出高度感；边界掩码不规则，可走区边缘为自然曲线而非直线方格。

## 5. 统一光照与投影规范

- **光照方向**：左上光源 → 右下投影（与既有 M3 暖黄日光一致，不另立光向）。
- **投影形状**：实体下方贴地椭圆软影；高物（枯树/建筑）带右下长影，影长按实体高度 0.35–0.5 倍，随距离渐淡。
- **投影颜色**：`rgba(30, 20, 14, 0.25–0.40)`，暖褐黑，软边（羽化 4–6px），不要硬边黑块。
- **投影层级**：地表之上、实体之下；不随实体翻转/倾斜。
- 投影贴图（透明底，白/灰留给代码 modulate 上色）：

| 文件 | 尺寸 | 用途 |
|---|---|---|
| `shadow_soft.png` | 128×64 | 通用椭圆软影（角色/怪物/中小物）。 |
| `shadow_tree.png` | 192×64 | 枯树右下长影（斜向拖尾）。 |
| `shadow_building.png` | 128×64 | 建筑/工作台/床/箱下方影。 |
| `shadow_rock.png` | 96×48 | 裸岩/矿石贴地岩影。 |

## 6. 地面 Decals（透明底，z=-6..-4，不参与交互/碰撞，散布 40–80 个）

| 文件 | 尺寸 | 内容 |
|---|---|---|
| `decal_rut_wheel.png` | 128×64 | 浅车辙双轮痕，低对比土褐压痕。 |
| `decal_rut_foot.png` | 96×48 | 散落脚印串，淡沙褐。 |
| `decal_crack_large.png` | 128×96 | 主裂缝 + 细支杈，深褐墨线。 |
| `decal_tuft_patch.png` | 96×64 | 贴地干草簇小片，枯灰偏黄。 |
| `decal_gravel_pile.png` | 96×64 | 细砾小堆，灰棕颗粒。 |
| `decal_bone_pile.png` | 96×64 | 半埋碎骨片堆，石灰枯灰。 |
| `decal_leaf_patch.png` | 96×48 | 卷曲干叶散落小片，枯黄褐。 |
| `decal_ash_smudge.png` | 128×64 | 营地灰烬/炭屑污迹，低对比炭灰。 |

## 7. 主菜单背景插画 `menu_bg.png`（1280×720，无文字）

- **构图**：前景暖黄沙土缓坡从右下压入；中景左侧一两棵枯树骨架剪影；远处横贯断崖与风蚀岩剪影；低垂落日暖光从左上偏中洒下，长影斜拖右下；可在右下远处留一个持长物的孤身旅人剪影（极小、不点题）。
- **留白**：左侧/中上部约 45% 画面留给主标题与按钮组（组 U 叠加木框羊皮纸 UI）；背景该区域明度压低、细节减少，保证金字与按钮可读。
- **色调**：与 HUD 木框羊皮纸、M3 废土色板统一；暖橙日落 + 土褐剪影 + 冷灰远崖；禁蓝天碧水、鲜绿、糖果色。
- 菜单缺失时由程序渐变色兜底，本图不承载任何文字/按钮。

## 8. 给组 W 的 `terrain_manifest.json` 结构

```json
{
  "version": "m4",
  "tile_size": 128,
  "lighting": { "direction": "upper_left", "shadow_color": "rgba(30,20,14,0.32)" },
  "biomes": {
    "sand":           { "opaque": true,  "water": false, "variants": ["sand_v1.png", "sand_v2.png", "sand_v3.png"] },
    "gravel":         { "opaque": true,  "water": false, "variants": ["gravel_v1.png", "gravel_v2.png", "gravel_v3.png"] },
    "forest":         { "opaque": true,  "water": false, "variants": ["forest_v1.png", "forest_v2.png", "forest_v3.png"] },
    "camp":           { "opaque": true,  "water": false, "variants": ["camp_v1.png", "camp_v2.png", "camp_v3.png"] },
    "danger":         { "opaque": true,  "water": false, "variants": ["danger_v1.png", "danger_v2.png", "danger_v3.png"] },
    "pollution":      { "opaque": true,  "water": false, "variants": ["pollution_v1.png", "pollution_v2.png", "pollution_v3.png"] },
    "oasis_ground":   { "opaque": true,  "water": false, "variants": ["oasis_ground_v1.png", "oasis_ground_v2.png", "oasis_ground_v3.png"] },
    "oasis_water":    { "opaque": true,  "water": true,  "frames": { "a": ["oasis_water_a_v1.png", "oasis_water_a_v2.png", "oasis_water_a_v3.png"], "b": ["oasis_water_b_v1.png", "oasis_water_b_v2.png", "oasis_water_b_v3.png"] } }
  },
  "cliff": { "top": ["cliff_top_v1.png", "cliff_top_v2.png", "cliff_top_v3.png"],
             "wall": ["cliff_wall_v1.png", "cliff_wall_v2.png", "cliff_wall_v3.png"],
             "shadow": ["cliff_shadow_v1.png", "cliff_shadow_v2.png", "cliff_shadow_v3.png"] },
  "shadows": ["shadow_soft.png", "shadow_tree.png", "shadow_building.png", "shadow_rock.png"],
  "decals": ["decal_rut_wheel.png", "decal_rut_foot.png", "decal_crack_large.png", "decal_tuft_patch.png",
             "decal_gravel_pile.png", "decal_bone_pile.png", "decal_leaf_patch.png", "decal_ash_smudge.png"]
}
```

## 9. 兼容边界（不可破坏）

- `world.get_ground_cells()` 结构、水格 2 / 湿土 24 / 砾石 499 / 边界 >400 数量不变；`Ground` z=-10、`Decor` z=-4、`Entities` z=0、氛围层级不变；`GroundDraw.get_water_cell_count()` 仍为 2。
- M3 图集 432×440、帧 72×88、锚点 (36,84)、6×5、帧数列 4/6/6/5/5；5 怪 sprite_size；6 张 64×64 覆盖图与色板；M3 自检 69/69 继续全 PASS。
- 本轮不重生 M3 既有素材；枯树/裸岩/建筑/角色的立面厚度升级留待下一轮，且必须同尺寸、过 M3 断言后再替换。
- 生成器 `tools/gen_m4_art.py` 固定种子、可重复运行；`--check` 含 M3 回归、尺寸/透明角、无缝接缝、亮度差断言；`--tilegrid` 出整屏平铺模拟图供复核。
