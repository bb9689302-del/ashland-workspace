# wl 废土黄沙地表工艺样 · 48×24 / 8-kinds（T-093/R-086，T-094 后 P0 第一件）

- id: `wl_ground_48x24_craft_v1`
- owner: 豆包 / art
- date: 2026-12-30
- status: **craft_sample_v1，待 host 屏幕观感 + DS 接缝/选种确认**；未改运行资产、未跑 Godot 回归、未 commit。
- 替代/停用：A-112 程序 48 方格噪声地表（降级管线占位、停更）；64×32/96×48 候选；JPG 方块直切；纯色/临时贴图。几何以 T-093/R-086 为准（48×24、2:1、flat、无厚度、无格间描边）。

## 这是什么

wl 生态 **base 地表层**的最小可验工艺样：8 个低 motif、局部均质的沙系材质变体 + 单行 atlas + patchwork/接缝 QA。
**不是**过渡带、水岸、外缘 lip、decal、物件或最终全图；强裂纹、车辙、沙纹、半埋管道、锈铁片、碎石堆等逐格特征按 T-093 全部留给后续独立 decal / 物件层，不做进 base。

## 真源与工艺（可复算，非程序白噪）

- 唯一颜色/颗粒真源：Gemini `Gemini_Generated_Image_d4318d6c40265155.jpeg`（2×2 wl 满铺材质板），仓内副本 `source/`，sha256 见 `ground_manifest.json`。
- 每个 kind 取人工均质采样框（见 `qa/qa_source_boxes.jpg` 与 manifest 的 `source_box_norm`），避开大管道/粗裂缝/完整铁片等强 motif。
- 材质 = 源框稳健中位基色（与目标暖沙色板混合）+ 同源高频残差细颗粒（FFT 周期滤波、限幅）。程序只做选取/分解/周期化/降采样，**不合成随机噪声冒充手绘材质，不直接 JPG 切块**。
- 直接在 48×24 菱形屏幕空间生成（Godot DIAMOND_DOWN 原样显示 PNG，不做方形 UV 重投影；DS `build_iso_e1_tiles.py` 的 iso_flat 是 temp 占位，其 UV 仅采半张源，真件不沿用该 UV）。
- 菱形内完全不透明、无内描边/内阴影/倒角；仅矩形四角 alpha=0，四角 RGB 填基色做 color bleed，避免引擎线性过滤采到透明黑边。

## 8 kinds

| # | id | 名称 | 倾向 |
|---|---|---|---|
| 1 | wl01_drift | 风蚀流沙 | 最浅最细，弱颗粒 |
| 2 | wl02_packed | 压实沙泥 | 中暖、略实 |
| 3 | wl03_gravel | 细砾沙 | 颗粒稍强 |
| 4 | wl04_hardpan | 干硬龟壳土 | 灰暖、细颗粒（粗龟裂走 decal） |
| 5 | wl05_concrete | 沙化混凝土 | 暖灰（破碎板/钢筋走 decal/物件） |
| 6 | wl06_scorch | 焦砾锈土 | 较深暖褐（焦壳/锈件走 decal/物件） |
| 7 | wl07_redrock | 赤岩风化沙 | 赭红沙（岩块走物件/decal） |
| 8 | wl08_rustsand | 锈染沙砾 | 暖锈沙 |

8 种刻意收在同一暖沙明度带，做 patchwork 近色微差；深/红种类建议成块、低权重出现，避免逐格椒盐。

## 目录与 QA

- `tiles/wl01..08_*.png`：8 个独立 48×24 菱形（四角透明）。
- `atlas/iso_wl_ground_8kinds.png`：单行 8 帧，**384×24**，DS 同名替换候选。
- `qa/qa_patchwork_clustered_1x.png`：低频成块选种，原尺寸拼合（主观感）。
- `qa/qa_patchwork_clustered.png`：同上 2× NEAREST。
- `qa/qa_patchwork_hash.png`：近似 DS 现逐格哈希选种的 2× 对照（更碎，供选种策略判断）。
- `qa/qa_tileable_seams.png`：drift/gravel/scorch 同 kind 5×3 连片，检查内部无菱形描边。
- `qa/qa_kinds_strip_5x.png`：8 帧放大带标签。
- `qa/qa_source_boxes.jpg`：源板采样框位置。
- `qa/qa_source_to_tile.png`：源裁切 → 周期材质 → 菱形对照。
- `tools/build_wl_ground.py`：确定性生成器（固定种子，无时间戳）。
- `ground_manifest.json`：逐文件 bytes/sha256、源 sha、采样框、参数、状态、接入说明。

## DS 接入建议（美术不直接改运行资产/配置）

1. 复核通过后由 DS/大肥鱼把 `atlas/iso_wl_ground_8kinds.png` 合入为
   `project/godot/assets/jintu/tiles/iso/iso_wl_ground.png`，并把 `project/config/s2_tiles.json`
   的 `ground_cols` 由 4 改为 **8**、`ground_rows=1`（变体数变化需同步配置；当前 E1 临时件为 4 列 192×24）。
2. 选种建议：同生态 8 近色材质用**低频成块噪声**选种（见 clustered QA），现逐格 prime 哈希会偏碎；此项在 DS 选种层调整，美术不改逻辑。
3. 纹理过滤/接缝：四角已 bleed；若 Godot 该材质开线性过滤，斜边会有约 1px 柔化且不黑；walkmask/寻路/建造/碰撞/Y-sort 零改动。
4. 世界外缘暗底与南缘/水岸 lip 属另一件（T-093：仅外缘与南缘做厚度，base 内部无厚度）。

## 下一步（按 host 给定顺序，未开工）

wl 色板/接缝确认后：oa → mu（mu 正交俯视源按 2:1 重画）；iso DualGrid 过渡 16 件×2 对（wl↔oa、oa↔mu）+ 水岸；外缘/南缘 lip；wl decal（沙纹/龟裂/车辙/旧路/小斑块，承接 Gemini `d431….png` 套件）；Gemini/豆包不规则大件切分与 PPU/脚底 AO/atlas；再进 P1。P2 角色真 8 向不开。

## 复算

```powershell
$env:PYTHONUTF8=1
python art/raw/candidates_v2/20261230_s2_wl_ground48x24/tools/build_wl_ground.py
```
