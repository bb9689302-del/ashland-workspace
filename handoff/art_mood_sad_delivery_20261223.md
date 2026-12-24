# mood_sad 美术欠件补齐交付（art → DeepSeek/GLM）

- 日期：2026-12-23（夜间自主批次）　美术：豆包/art
- 对应：`project/config/s1_mood.json` schema v2 中 `sad.art=mood_sad`、`art_missing=true`；触发=搭子被打倒 / 玩家死亡复活，sfx=`low_tone`。
- 状态：**候选完成，未拷入 `project/godot`，未改 `s1_mood.json` / `asset_sources.json`**；接入与登记归 DeepSeek（与 MAP1 工程批次错开，避免夜间并发改工程）。

## 产物（包 `art/raw/candidates_v2/20261223_s1_mood_sad_pack/`）

| 文件 | 说明 |
|---|---|
| `final/art/companion/mood_sad.png` | **512×512 RGBA 透明底**，对齐既有 5 张 mood 的最终件 |
| `cutouts/mood/mood_sad_cut.png` | 同图抠图/裁切留档（本件 AI 直接出透明底，未二次抠图） |
| `source/mood_sad_a_1536.png` | 选定母版 A（1536×1536） |
| `source/mood_sad_b_1536.png` | 备选 B（低头泪滴更强，但紫反光过强、缩 512 表情偏弱，未选） |
| `qa/mood_sad_compare6.png` | 与 neutral/happy/scared/angry/sleepy 六宫格对照 |
| `qa/mood_sad_on_dark.png` | 深底边缘检查（无白/黑边、无残留背景块） |
| `qa/mood_sad_on_checker.png` | 棋盘格透明检查 |
| `qa/mood_sad_align_neutral.png` | 与 neutral 半透明叠合查构图跳位 |
| `mood_sad_manifest.json` | 字节数 / SHA256 / 锚点 / 来源 |

## 规格与一致性

- 既有 5 张统一 alpha 锚点：512 画布，主体高 **491**、top=10、bottom=501、水平中心 x=256。
- mood_sad 落位 bbox=`(61,10,451,501)`，高 491、中心 256，与 neutral `(54,10,458,501)` 同尺度；仅因“低头难过”有自然的脸部/刘海位移，切换不产生整体缩放或底边跳动。
- 表情刻意区别于 `sleepy`：sad 为睁眼含泪、八字眉、嘴角下撇；不张嘴打哈欠、不做半闭眼困态。服装/护目镜/紫围巾/挎包徽记与其余张一致。

## 接入建议（DeepSeek）

1. 与既有 `mood_neutral/happy/scared/angry/sleepy` 放同一资源目录、同一导入设置（透明、最近邻或沿用现 mood 导入）；当前 `project/godot` 内尚未检索到任何 `mood_*.png`，应随 content_push 表情批次统一接入，不必为单图插队 MAP1。
2. 在 `asset_sources.json` 按既有 content_push 分组登记本候选包来源；接入验证后由程序/GLM 把 `s1_mood.json::moods.sad.art_missing` 移除或置 false（美术未自行改该 config）。
3. 若实机 UI 头像框对胸像裁切与 512 原张不同，按现有 mood 同一裁切/缩放逻辑处理，不单独为 sad 改框。

## 未做 / 边界

- 未生成新尺寸或图集打包；现有 mood 为单张 512，无帧格动画要求。
- 未碰 MAP1 唯一生效包 `20261223_map_v1` 及其开工令/配置（夜间 MAP1a–d 归 DeepSeek，引用清尾见档案室 62 号）。
- 任务板 #28「G 组约 30 旧图标 v2 翻新」仍标注待 host/GLM 定优先级，host 睡前未提升优先级，本批不擅自铺开。
