# S2.1 步1 静态资产包交付说明 v1（2027-01-02）

> 口径：GLM《S2.1_步1_最小口径_v1》§1/§4；LAW-1301 v2.2 / LAW-1702 / 56 号。旧 S0/S1、MAP1/MAP2 烘焙大图与 walkmask 不接新地基。本包不含工程配置改动，DS 按 manifest 落 config；美术岗不改 config、不跑 Godot。

## 1. 统计

| 分组 | 数量 | 说明 |
|---|---|---|
| props（可上屏候选） | 74 | oa final 39 + mu final 9 + oa temp_candidate 15 + mu temp_candidate 11 |
| decals（贴地贴片） | 16 | 全部 oa；水面/岸缘贴片的可行走类型由格网 kind 决定，decal 只作视觉层 |
| ground_tile | 0 | 三生态地表 tile 全部缺（见 §3） |
| 留档不进运行时 | 30 | 图鉴图标 14、VFX 9、设定/标注参考板 3、方形底板微缩场景 2、残边件 1、自评未达标地表 1 |

- final = 美术岗自检通过（透明底、2:1 等距、风格对齐、字段齐全），仍待实机上屏复核后再置最终 final。
- temp_candidate = 12-29 切件实验件，eco 归类与 footprint/遮挡为档位建议，需 GLM/DS 复核。

## 2. 落盘位置

- 运行时素材：`project/godot/assets/jintu/s2_1/props/`（74）、`.../decals/`（16）；`.../ground/` 暂空（无合格地表真件）。
- 清单：`manifest.json`（机器读）、`manifest.csv`（人工读）；每件含 asset_id / eco / category / path / blocking / footprint_m / anchor / target_h / height_px / quality_status / source_ref / sha256 / w / h。
- QA 联系表：`../20270102_s2_1_step1_assets_qa/contacts/`（深灰紫底分组合成）。

## 3. 地表判定（最关键）：三生态全部缺

**没有任何一件可直接进新地基的合格等距地表 tile。** 现有源板均不满足「48×24 等距菱形 / 可平铺无缝 + 透明底 + 风格达标」：

- **wl 荒原黄沙：缺。** 候选源板：`97b9…jpeg` 顶行 8 块 iso 石板/沙板（带侧厚与投影、JPEG 灰底、非重复无缝）；`d4318…png` 17 块俯视土路/残板碎片（白/透明底、不规则毛边、俯视非 2:1）。均需专门 tile 制作步切投影、去侧厚、做无缝后才能上格网，本步不冒充真件。
- **oa 绿洲：缺。** 候选源板：`97b9…(1).jpeg` 顶行 8 块草甸/土路/石板/水面/卵石板（同 wl 板问题：带侧厚投影、JPEG 底）；`2702…jpeg` 四象限俯视纹理（多肉草皮/碎石板/睡莲水面/卵石岸，纯俯视）。上一批 `iso_oa_ground` 象限投影自评未达标（偏暗、格间未无缝），输出文件已缺失，不沿用。
- **mu 菌林：缺。** 仅 `cd3a615c` 实验切件里有紫灰菌土/根裂碎片，毛边与切图残留，未验证可平铺；无真地表源板。

## 4. 未接入 / 留档清单（30）

- 图鉴/材料/药剂图标 14（oa 7、mu 7）：步 4 采集合成 UI 再接。
- 特效 9（mu 烟团/喷发/旋风/迸溅/池光/泼溅/涟漪/根网/飘孢）：步 5 环境特效再接。
- 设定/标注参考板 3：怪物变异体设定板、测量标注板、四宫格地表纹理源板，含文字/引导线，不入成品。
- 方形底板微缩场景 2：`oa_half_submerged_boat_diorama`、`oa_ruined_pump_diorama`（自带地块底板，非可落格 prop）。
- 残边件 1：`oa_support_bracket`（右缘天线盘残边，文件缺失）。
- 自评未达标地表 1：`iso_oa_ground`。
- 其余未切源板整体留档：2637 工业废墟组、5eecb 武器/荒漠件、6afe 营地基件、746d 岩石组、5b3c 装配场景、d93f 怪物板、豆包旧图层、角色 turnaround 立绘参考，均不在 S2.1 步1 上屏范围。

## 5. 待 host / GLM / DS 拍板

- 三生态地表 tile 的制作路线与补画优先级（wl 优先还是 oa 优先）；97b9/d4318/2702 候选板是否走二次切图，还是出新美术源。
- batch_a 15 件 oa / 11 件 mu 的 eco 归类复核（现按营地件→oa、菌蕈/菌丛→mu 的建议归）。
- footprint/遮挡档位与 target_h 高度档为美术建议，DS 落 config 前复核。
- 投影口径 tile 48×24、px_per_m 32 为 GLM 建议值，待 host 拍板。
