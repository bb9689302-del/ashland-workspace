---
id: art-s2-ui-visual-direction-v1
title: S2 UI 视觉方向 v1（灰紫×断代工业×残火暖光）
ver: v1.0
date: 2027-01-02
owner: 豆包/art
status: 与 ui_s2/ kit 同步落地；工程线按 kit_manifest.json 接 9-slice
judge: host 拍板；LAW-1301 v2.2；LAW-1702；56 号数据分离
supersedes: []
superseded_by: []
---

# S2 UI 视觉方向 v1（≤1 页）

> 配套素材：`project/godot/assets/ui_s2/`（26 件 9-slice/full PNG + `kit_manifest.json`）；本方向约束主题、状态与动效，具体颜色字号以 `s2_ui_theme.json` token 为准，素材内不写死业务坐标。

## 1. 色板（hex）

| 用途 | 色值 | 说明 |
|---|---|---|
| 底色深槽 | `#0E0B12` | 页面/bar_track 最深底 |
| 面板 | `#1B1622` | 主面板近不透明填充 |
| 面板描边 | `#3A3246` | 外描边 |
| 内高光 | `#6B5B7A` | 面板内侧 1px 高光 |
| 黄铜 | `#C89B5A` | 角标/铆钉/选中 tick/次级 hover 描边；暗黄铜 `#8C693C` |
| 残火橙 | `#E88A48` / `#FFB25C` / `#A8562A` | 主按钮渐变、active 条、强调亮部；`#FFB25C` 为最亮高光 |
| 冷数据青 | `#7FC8D8` | 冷信息/数值点缀，不用于主按钮 |
| 暖白文字 | `#F2E9DA` | 主文字；次级文字降透明度，不用纯白 |
| 次级板 | `#2A2434` / 描边 `#5A4E6E` | 次级按钮、卡槽底 |
| 危险 | `#8E3B36` / `#B84A40` / `#6E2C2A`，描边 `#F2665E` | 危险按钮 |
| 卡槽 | `#221C2C` | slot 底 |

## 2. 字体层级与字号

- 标题/徽标：LXGW WenKai（`assets/fonts/LXGWWenKai-Regular.ttf`）；面板标题 16–18px，主标题 20–24px。
- 正文/控件：系统雅黑；正文 13px，辅助说明/chip 11px。
- 字色暖白 `#F2E9DA`；禁用态文字随板去饱和，不单独提亮。
- 数值条不内置文字，由 HUD 控件叠加。

## 3. 9-slice 与描边规则

- 9-slice 边距以 `kit_manifest.json` 各件 `margin` 为准（面板 22/14、按钮 14、tab 12、bar 8、slot 16、chip 10、header 10）；四边稳定、中间拉伸不破相。
- 描边 2px 外描边 + 1px 内侧高光；圆角半径落在 margin 内，拉伸后圆角不变形。
- 面板带微噪点、顶部内阴影与边缘高光；边线不做复杂花纹。
- `bar_fill` 为白/亮灰渐变、不带色，由代码 `modulate` 按四值着色：血量红 / 饱食橙 / 体力绿 / 体温青。

## 4. 组件状态约定

- **主按钮（残火橙）**：normal 橙渐变；hover 提亮 + 暖描边；pressed 下沉压暗；disabled 去饱和灰紫。
- **次级按钮（钢紫）**：normal 钢紫板；hover 提亮 + 黄铜描边；pressed 压暗；disabled 灰。
- **危险按钮**：normal 锈红；hover 提亮；pressed 压暗；无 disabled 态。
- **选中（slot_selected / tab_active）**：残火橙描边或底部亮条 + 四角黄铜 tick；未选中为平底暗紫。
- 禁用/不可用：去饱和、降低对比，不投射高亮；不允许用主按钮色伪装可用。

## 5. 动效时长与反馈

- hover：120ms，提亮 + 微放大 1.02；press：220ms，下沉压暗；页面切换：400ms，fade + 上移。
- 反馈只做亮度/位移/光晕，不做旋转弹跳；FAB 光晕 hover 增亮。
- 占位元素必须带明确「待接/步7接线」标注，不以假帧冒充已接功能。

## 6. 红线

- 全新 `ui_s2/` 命名空间；旧 `assets/jintu/ui/`（S1 暖黄 kit）一行不改、不复用配色。
- 不走旧暖黄饥荒风、不瘦高写实；灰紫污染底色 + 断代工业金属板 + 残火局部暖光。
- 素材纯程序化绘制，不外部拼贴、不 AI 重画；缺口如实标注 temp/missing，不拿占位色块冒充真件。
- 颜色/字号/间距走主题 token 与 config，不硬编码进核心代码。
