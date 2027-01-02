# 新增美术资产入库交付说明（20261230）

## 1. 范围与口径
- 源：`art/raw/new_gemini_20261230/`（11 个桌面原件逐字节归档，sha256 台账 `source_manifest.json`；桌面原件未改动）。
- 只做切分 / 抠底 / 去标注 / 修边 / 轻度统一；未 AI 重画、未改造型配色、未调用生成模型。
- 风格真源：LAW-1301《烬土官方美术设计规范》（灰紫污染菌海×断代工业×残火暖光；禁纯黑描边；亮底勾边明度差 ≥0.40）。
- 锚点 / 碰撞体 / PPU / 高度档均为美术建议值，真值由 DS 按引擎网格复核；玩家可见名以 GLM 名词表为准。

## 2. 交付清单
| 路径 | 内容 |
|---|---|
| `01_校验清点.md` / `01_清点.json` | 11 张源图逐张：sha256 / 字节 / 分辨率 / alpha 类型 / 辨识 / 生态 / 瑕疵 / 处置 / 预估件数 |
| `slices/` | 90 件切出透明成品（RGBA，保留烘焙接触影）；`slices/decals/` 16 件过渡贴片 |
| `slices/`（其余） | 51 件 prop（建筑/废墟/桥/大件/道具）、14 件 icon、9 件 vfx |
| `tiles/iso_oa_ground.png` | 48×24 菱形 ×4 格 ×1 行 oa 地表图集（自评未达标，见 §4） |
| `qa/` | 深灰紫底联系表 `contact_*.jpg` + 每板切框标号图 `*_boxes.jpg`，供逐张 Read 自检 |
| `manifest.json` / `manifest.csv` | 每件一条：asset_id / name_cn / eco / category / final / path / w / h / sha256 / source_file / src_bbox / anchor_norm / footprint_m_hint / blocking_hint / target_h_px_hint / qa_note |
| `tools/` | 复跑脚本：`archive_sources.py` / `cut_rgba_boards.py` / `key_checkerboard.py` / `build_iso_tiles.py` / `qa_contact_sheet.py` / `build_manifest.py` / `build_audit.py` |

## 3. 统计（manifest 共 94 条）
- 入库 `final=true`：**89** 件（prop 50、decal 16、icon 14、vfx 9）。
- 未入库 `final=false`：**5** 件（prop 支架 1、ground_tile 1、reference 3），逐条见 §4。
- 生态：oa 67、mu 26、mixed 1。
- 分类：prop 51、decal 16、icon 14、vfx 9、ground_tile 1、reference 3。

## 4. 未达标 / 未入库清单
| asset_id | 原因 |
|---|---|
| `oa_support_bracket` | 双 L 支架右缘带相邻天线盘残边，需重切后再入库 |
| `iso_oa_ground` | 象限投影后纹理偏暗、格间未做无缝，自评未达「可替换 temp 占位」；仅作管线占位，待实机复核 |
| `ref_c5fe_monster_sheet` | 四变异体设定板，英文/中文标题+网格纸标注未去除，引擎无对应接线，留档参考 |
| `ref_c5fe_annotation_board` | 测量标注板（红框/虚线/箭头/格网/准星），引导标注不入成品，留档参考 |
| `ref_2702_ground_texture` | 四宫格地表纹理源；睡莲水面象限弃用，陆地象限供 tile 投影 |

## 5. 缺件
- **mu / wl 地表 tile**：本批无可用 mu 变异区、wl 废土荒原地表纹理；仅 oa 陆地/碎石/卵石象限产出图集，水面象限未入陆地 tile。
- 角色八向帧不在本批范围（见八向桥接台账，另单跟进）。
- `oa_lily_pond_patch` 为水面岸缘贴片，非陆地 tile。

## 6. 复跑
```powershell
# 源目录作为参数传入（默认指向本工作区 raw 归档）
python tools\archive_sources.py [源目录]
python tools\cut_rgba_boards.py
python tools\key_checkerboard.py
python tools\build_iso_tiles.py
python tools\qa_contact_sheet.py
python tools\build_manifest.py
python tools\build_audit.py
```

## 7. 待下游复核
- 引擎接入前核对 anchor（默认 0.5,1.0）、footprint、blocking、target_h 档位是否与网格/角色 40px 身高匹配。
- 图标/道具中文名按 GLM《S0 资源名词表 v1》回填；内部 id 不改。
- 棋盘格抠底件保留了软接触影，深底实机如见灰晕，再做边缘 alpha 收紧。
