# Gemini 20261229 资产切件处理包（第一批）

日期：2026-12-30　美术：豆包/art　源包：`art/raw/ref_gemini_20261229/`（与旧档案室 `06_美术素材/Gemini美术资产_20261229` 同源）

## 1. 校验
- `assets_manifest.json` 登记 14 项（13 张生成图 + 联系表），逐文件 SHA256 + 字节数复核：**14/14 一致，无缺失/篡改**。

## 2. 分类与切分
- **9 张 RGBA 透明板**：低阈值保留接触影、高阈值找分割带的 XY 投影切分，共得 **58 个候选件**；切件在 `cuts/`，编号框 QA 在 `qa/*_boxes.jpg`，深底合成 QA 在 `qa/dark_*.jpg`，框坐标/sha 在 `spec/*_boxes.json`。
- **4 张 JPEG**（`97b9…`×2、`cd3a…`×2）：不透明场景/三生态展示/mu 俯视地表，**不是透明精灵板，不硬切**，仅作参考；其中 mu 正交俯视地表按清库旧判需按 2:1 iso 重制。
- **第一批 `batch_a_camp/`（26 件，f07c 四板）**：深灰紫底 QA 未见明显白边或硬雾矩形，接触影完整，已按稳定英文 id 命名并出清单 `batch_a_camp.csv/.json`。涵盖庇护棚、炉罐机组、瞭望棚、篝火吊锅、工作台、箱组、滤水器、矿岩、路障、路标、柴捆、油灯组及 mu 菌植/结构件。

## 3. 锚点 / 碰撞 / 光影口径（美术建议，非运行真值）
- 每件保留**烘焙接触影**；锚点暂统一 `bottom-center (0.5,1.0)`。因底边是阴影前缘而非硬脚底，`feet_review=true`，需在 Godot 按接触影内沿与 Y-sort 校准。
- `blocks_movement / collision_hint / walkmask_hint` 为按视觉脚底给的档位建议（L/M/S），**不是 `s2_tiles.json` 或碰撞层数据**；精确 extents、walkmask、隐形墙矩形由 DS 按引擎网格落。
- 本批**未自动定 PPU**：源板无同框角色。导入比例以 `art/refs/concept_realgame_iso_20261230.jpg` 的角色-物件关系校准（美术目测：大型建筑约 1.4–1.8×角色高，工作台/炉/滤水约 0.9–1.2×，篝火/箱/小件约 0.5–0.8×），需 DS/host 实机确认。
- 光影方向与暖灯点缀本批基本统一，暂不做全局 LUT，避免毁材质；环境冷光与篝火暖池建议进引擎后用灯光统一。

## 4. 已知待修（不混入第一批）
- `d658….png` 上排大菌/焦岩、`d658…(2).png` 石桥/木桥：接触影相连，当前手动框仍带入极小相邻碎片；下批改用主体连通域/局部 mask 精修。
- `cd3a…(1).png` 的 16 件是**俯视地表 decal 贴片**（带羽化地表底，非 iso 建筑精灵、非可拼 tile），按 decal/混合材质用途处理；能否转 2:1 iso 或仅作贴花，随 DS T-082 投影路线与 T-091 网格方案拍板。
- 其余 mu 组（cd3a 大件、d658 菌/岩/桥）切件已在 `cuts/`，命名与碰撞清单列第二批。

## 5. 边界与复跑
- 未改动 `project/godot`、未改 `s2_tiles.json`/碰撞/walkmask、未执行 git commit；Godot 导入预设、场景摆放、回归与实机玩验按 DS/大肥鱼/host 流程。
- 复跑脚本（均在 `tools/`）：`slice_gemini_xy.py`（切分，`manual_boxes.json` 管连体板）→ `dark_contact.py`（深底 QA）→ `build_batch_a.py`（命名+清单）。
- 未回写 host 正打开的 `art/cleanup/batch1_manifest.csv`，避免与在线表格冲突；需要把“已切件/批次”状态回写可再执行。

## 6. 下一步
1. host 看第一批深底 QA 与命名口径；
2. 确认后精修 mu 连体件并出第二批清单；
3. 同管线处理 `art/raw/ref_desktop_20261229_night/` 的 `gemini_new`（21）与 `doubao`（19）。
