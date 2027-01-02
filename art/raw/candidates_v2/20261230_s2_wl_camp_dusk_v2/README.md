# wl 营地黄昏 · T-095 画面方向 mock（v2）

- 任务：T-095 画面质量门（`档案室/30_WORK/2026-W52/指令/T-095_画面质量门_概念图效果目标_20261230.md`）
- 生态：wl 荒漠，**只做 wl 一屏**；不扩 oa/mu，不进 P1，P2 角色八向/动作不开。
- 状态：`offline_mock_v2_pending_host_and_DS`。这是**离线 PIL 合成的视觉方向样，不是 Godot 实机截图**；未改 `s2_tiles.json`/运行资产，未 commit。最终光影、过渡、动画以 DS 引擎原型和 host 实机观感为准。
- 分辨率：1280×720；几何 2:1 iso，基础 tile 48×24，离屏放大 2×（TW96/TH48）。逻辑 1 格=1m=32 逻辑 px，walkmask/寻路/建造口径不变。

## 先看哪张

| 文件 | 含义 |
|---|---|
| `mock/wl_camp_dusk_mock_1280x720.png` | **最终一屏**：冷暮环境 + 篝火暖光 + 暗角 + 颗粒，给 host 看氛围方向 |
| `mock/wl_camp_dusk_raw_1280x720.png` | 未打光的材质合成：连续地表/decal/道具/AO/Y-sort，便于看材质与融合 |
| `qa/base_v2_continuous_1x.png` | 纯地表：连续值噪声基底（无格、无离散菱形斑） |
| `qa/slice_decals.jpg` / `qa/slice_props.jpg` | decal 16 切件、五件道具+角色切件核对 |

## 针对 T-095 四条根因的做法

1. **低对比基底 + 大尺度变化，去掉拼格。**
   v1 的 8-kind 离散 patchwork 在 iso 投影下仍是斜向几何块，随机单格扰动成零星小菱形。本版 mock 不再用离散块选种，改为跨格连续 value-noise 明暗（亮部微暖、暗部微灰冷）+ 世界连续细颗粒 + 极轻踩实暖斑。8 个近色 tile 帧仍导出在 `tiles/` 与 `atlas/iso_wl_ground_v2_8kinds.png`（384×24），供 DS 做低频选种/材质变化，但 mock 的大尺度自然变化由连续场承担。
2. **decal 破界，不拿程序噪点/整砖铺。**
   源是 Gemini `d4318d6c…` 4×4 地面套件（带暖沙底的不透明材质照片，不是透明贴纸）。按**亮度**（不是 min 通道：暖沙蓝通道天然偏低）用 smoothstep 阈值（hi=188/lo=112）只提取裂缝/砖/石/锈/车辙等真暗细节，大羽化兜底切边，以 **multiply** 印到连续沙地上；浅沙照片底强度归零，因此不形成方形硬边或椭圆雾岛。当前疏点 9 件，只做旧路/残骸/龟裂点缀，保留大片沙地呼吸。
3. **一屏营地道具 + 脚底 AO + 同一排序。**
   从豆包(5)切出暖炉/金属箱/工作台/篝火盆/工具车（手工紧框 + 四边 flood 去底 + 轻羽化），各带模糊接触椭圆 AO；离线按脚底投影 y 排序（等价单一 IsoYSort，`y_sort_origin=feet`）。角色为 t086 第一行第 0 帧，仅 P0 占位。
4. **光影合成。**
   冷暮 grade（乘子 `[0.72,0.74,0.90]`、对比 1.10、亮度 −6、蓝偏移 +8）+ 径向暗角（边缘最多 −55%）；篝火外/核心/地面暖池与暖炉均用 **screen** 柔光（避免第一版线性加光死白），最后统一 1.8 颗粒。参数仅离线参考，见 `mock_manifest.json.light_reference`。

## 给 DS 引擎落地的对应关系（建议，不代改代码）

- 连续大尺度明暗/低频斑块：用 shader 噪声或大尺度 mask，不要靠逐格 kind 硬切；8 帧 atlas 若接入，建议 `ground_cols=8`，并做四角 color bleed、关闭内斜边羽化（沿用 v1 README 的 UV 结论）。
- decal：独立 decal 层（decal shader / 贴花 sprite + 边缘 mask），multiply 或按材质混合，支持旧路/龟裂/碎石/半埋件；不要 JPG 直切硬贴，也不要把整材质方块当地表 tile 铺。
- 灯光：`CanvasModulate` 冷环境 + 篝火/暖炉 `PointLight2D`（暖橙、衰减、避免 clip 白）+ 接触阴影/AO；道具遮挡可评估 `LightOccluder2D`。需在 Godot 内出 1280×720 实机截图再过质量门。
- 物件：自由精灵 + 脚底锚点进同一 IsoYSort；本包道具锚点比例见 `tools/build_camp_mock.py` 的 `objs`（ax/ay/AO 宽），接入时按统一 PPU/脚底锚点复核。

## 明确未做 / 缺口

- 角色是 t086 单帧占位，精度、比例、动作流畅度都不足；**P2 八向与 6–8 帧动画未启动**（host 令不提前开），“动作流畅”需 DS 引擎 + P2 帧共同成立。
- 缺帐篷/简易掩体、风格化岩、枯草等自由精灵与前景层次；wl 是否放醒目发光大菌需 GLM 给生态口径（发光大菌更偏 mu/oa），未自行定案。
- 道具自带的中性灰接触影偏冷/偏脏，后续需暖化或统一阴影色；当前 AO 是离线模糊椭圆。
- oa/mu 地表、iso 16 件过渡×2 对、水岸、南缘/外缘 lip、连接器桥精灵均未做。
- 未改 `project/godot/config/s2_tiles.json`，未跑 Godot 回归，未 git add/commit；复核与入库由大肥鱼/DS 按流程走。

## 复跑

```powershell
$env:PYTHONUTF8=1
python tools/slice_assets.py      # 可选：从 ref_desktop 重新切 decal/道具
python tools/build_camp_mock.py   # 生成 tiles/atlas/mock/qa 并刷新 mock_manifest.json
```

依赖 Python 3.13 + Pillow + numpy（本机已验证，无 cv2/scipy）。

## 源（包外，sha256 前 12 位）

- decal 源：`art/raw/ref_desktop_20261229_night/gemini_new/Gemini_Generated_Image_d4318d6c40265155.png` `B2646B00DC88`
- 道具源：`art/raw/ref_desktop_20261229_night/doubao/豆包 (5).png` `739BA7469134`
- 角色占位：`project/godot/assets/jintu/t086/player_walk_8dir_8x8.png` `9A5C2A6F066D`

包内每个产物的字节数与完整 sha256 见 `mock_manifest.json`（由构建脚本枚举生成）。
