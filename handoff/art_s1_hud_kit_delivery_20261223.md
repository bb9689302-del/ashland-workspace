# 美术交付 · S1 HUD 9-slice Kit v1（可切资源 + 字号/色值/间距接入表）

- 日期：2026-12-23　席位：豆包/art（A-074-ART）
- 依据：A-069-GLM §11（HUD 三层 + dev 收 Esc）、LAW-1502 S1、R-072、DS `s1_dev_receipt_B.md`（两张 HUD 稿仅入 `qa/.../ref/`，**9-slice Kit 未到、`hud.gd` 未改**）、2026-12-23 21:11 调度《S1B 通过后素材》③。
- 状态：**候选包，未拷 `project/godot`、未改 `hud.gd`/`esc_menu.gd`/`s1_visual.json`、未跑 Godot 导入**。接入方式与是否调整控件树/测试由 DeepSeek 决定；运行时布局以 DS 代码与配置为准。
- 包根：`art/raw/candidates_v2/20261223_s1_hud_kit/`
  - 切图：`final/assets/jintu/ui/*.png`（29 张）
  - 机器清单：`kit_manifest.json`（尺寸、`patch_margin`、`content_margin`、`bytes`、全量 `sha256`、用途）
  - 总览目检：`overview/hud_kit_overview.png`
  - 可复跑生成器：`scripts/build_hud_kit.py`（纯 PIL，无中文烤字；改色/改圆角后一键重出）

> 与早前 `20261223_s1_hud_pack/` 两张 1280×720 整屏视觉稿的关系：那两张是**方向稿**，其中快捷栏 56 槽/y636 等是美术示意坐标；**DS `hud.gd` 实测为槽 68×56、y652 等（见 §4），接入一律以代码现状为准**。本 Kit 只提供可拉伸底板/控件/图标，不要求照搬视觉稿坐标，旧稿留档不删。

---

## 1. 设计口径

- 风格：灰紫检修终端底 + 断代工业描边 + 残火暖金/余烬橙强调，服从 LAW-1301 与 S1 可读性增补；正文使用工程现有 LXGW 文楷（`res://assets/fonts/LXGWWenKai-Regular.ttf`），**禁等宽字体做正文**。
- **所有切图不含文字**：数值、名称、键位、toast 文案均由引擎 `Label` 叠加，便于 GLM 改文案与多语言；图标为独立透明 PNG。
- 三层映射（A-069 §11）：
  1. **常驻 HUD**：顶部四值（图标 + 数值，temp 带 ℃ 与状态词）、时段/时间进度环、搭子/锁定行、键位提示、快捷栏、底部迷你反馈条。
  2. **情境层**：夜袭/受损/寒冷/锁定等 toast 横幅（`banner_info` 金、`banner_warn` 红），事件驱动、自动消失，不常驻。
  3. **菜单层**：Esc 主菜单与「开发工具」子页（模型配置、Token 流水）；用 `panel/tab/button/toggle`。dev 快捷入口默认关（`settings.show_dev_shortcut=false`），测试期可开。

## 2. 切图清单与九宫格边距

`patch_margin = {l,t,r,b}` 为九宫格不缩放的圆角/描边区（Godot `texture_margin_*` / `NinePatchRect.patch_margin_*`）；`content_margin` 为建议文字内边距。全量 sha/bytes 以 `kit_manifest.json` 为准（DS 拷入后按实测登记 `asset_sources.json`，建议 group `s1_hud_kit_v1`）。

| 类别 | 文件 | 源尺寸 | patch(l,t,r,b) | 用途 |
|---|---|---|---|---|
| 面板 | `panel.png` | 72×72 | 18,18,18,18 | 顶栏/菜单/弹窗/toast 通用底板 |
| 面板 | `panel_inset.png` | 72×72 | 16,16,16,16 | 内凹列表/输入/子页 |
| 槽位 | `slot_normal.png` | 72×60 | 14,12,14,12 | 快捷栏/背包格普通 |
| 槽位 | `slot_hover.png` | 72×60 | 14,12,14,12 | 悬停 |
| 槽位 | `slot_selected.png` | 72×60 | 14,12,14,12 | 选中（暖金 2px + 内高光） |
| 槽位 | `slot_disabled.png` | 72×60 | 14,12,14,12 | 锁定/不可用 |
| 按钮 | `btn_primary_{normal,hover,pressed}.png` | 160×48 | 14,12,14,12 | 主操作（余烬橙） |
| 按钮 | `btn_secondary_{normal,hover,pressed}.png` | 160×48 | 14,12,14,12 | 次操作（灰紫） |
| 按钮 | `btn_danger_{normal,hover,pressed}.png` | 160×48 | 14,12,14,12 | 危险操作（红） |
| 状态条 | `bar_track.png` | 120×14 | 7,7,7,7 | 条轨道（内凹圆角） |
| 状态条 | `bar_fill.png` | 120×14 | 7,7,7,7 | **白色圆角填充，按状态 `modulate` 上色** |
| 横幅 | `banner_info.png` | 380×76 | 20,18,20,18 | 一般 toast（左金竖条） |
| 横幅 | `banner_warn.png` | 380×76 | 20,18,20,18 | 警告 toast（左红竖条、偏红底） |
| 页签 | `tab_active.png` / `tab_inactive.png` | 132×40 | 12,10,12,10 | Esc/菜单页签 |
| 开关 | `toggle_on.png` / `toggle_off.png` | 52×28 | 不拉伸 | dev/设置开关（旋钮已内置） |
| 图标 | `icon_hp.png` `icon_hunger.png` `icon_stamina.png` `icon_temp.png` | 64×64 | — | 四值；引擎缩到 24–32 |
| 图标 | `icon_fire.png` `icon_cold.png` | 64×64 | — | 生火/温暖、寒冷/失温告警 |

合计 21 张九宫格/可拉伸件 + 8 张固定尺寸（6 图标 + 2 开关）= 29。物品图标沿用工程现有 `assets/jintu/icons/{berry,flint,grass,stone,wood}.png`，本批不重做；时间进度环 DS 已用代码自绘（`s1_visual.json::hud.ring_*`，radius14/width3），不切图。

## 3. 色板 token（Kit 实际用色）

| token | hex | 说明 |
|---|---|---|
| panel top/bot | `#2B2735` / `#1C1922` | 纵向微渐变，1px 边 `#6E6373`，顶部内高光 alpha≈26 |
| inset top/bot | `#221E2B` / `#16131D` | 边 `#564E66` |
| slot top/bot | `#26222F` / `#1A1724` | 边 `#4A4358` |
| selected | 底 `#3A301C→#241E12`，边 `#E8C98A` 2px，内高光 `#FFF3D8` | 与 DS 选中金同源（DS 代码现用 `#FFD66B`） |
| primary | `#F0A93C→#D97706`，边 `#FFD98A` | hover 叠白、pressed 压暗（已出三态，无需运行时调色） |
| secondary | `#453E52→#322D3E`，边 `#6E6373` | |
| danger | `#E06A60→#C2453E`，边 `#F2665E` | |
| track | `#14111A` | fill 用白图 modulate：hp `#E65C4D` / hunger `#E6A33D` / stamina `#6BCC75` / temp `#6BCCE6` |
| info / warn | 金 `#E8C98A` / 红 `#F2665E` | 横幅左竖条 |
| 正文 | `#E8E2F0`；次要 `#A79BB5`；暖金文字 `#F4E2B0`/`#FFD18C` | 深底浅字，对比充足 |

> **与 `hud.gd` 现有暖棕常量的关系（需 DS/GLM 知悉，非冲突阻塞）**：DS 当前面板/槽位/状态色是代码 `Color` 常量（暖棕系，见 §4），Kit 是 LAW-1301 灰紫系。换成 `StyleBoxTexture` 后底板观感切到 Kit；Label 文字色沿用现值在深底上仍可读。是否把 `STAT_DEFS`/文字色常量统一到本表，由 DS 评估改动面与测试后决定；**美术不直接改 `hud.gd` 与 `s1_visual.json`**。若只换底板，建议优先保留 DS 现有状态条色与 `s1_visual.hud` 时间色，避免重复调色。

## 4. 对齐 `hud.gd` 实测布局（2026-12-23，465 行；坐标为源设计像素 1280×720）

Kit 九宫格可拉伸到任意控件尺寸，下列为 DS 已实现、本批**不要求移动**的矩形与字号（换底图即可适配）：

- 顶部容器 `(0,0) 1280×96`：现底 `rgba(14,12,11,.94)`、边 `#614F38` 1px。
- 四值：名称 Label `Rect(x,8,116,24)` fs16 `#F2E6CC`；条 `(x,34) 104×6`，轨道 `#29241F`；状态色 hp `#E65C4D`、hunger `#E6A33D`、stamina `#6BCC75`、temp `#6BCCE6`；失温闪 `#FF574D`（0.6s 周期）。
- 时段 `(510,6,236,26)` fs18 `#FAE6B3` 居中；日晷文字 `(760,8,170,24)` fs15（昼 `#F4E2B0`/夜 `#9FB0D8`，读 `s1_visual.hud`）；时间环控件 `(936,4) 32×32`。
- 寒冷提示 `(510,34,236,20)` fs14 `#FF8C80`；搭子 `(950,6,314,24)` fs15 `#FFD18C` 右对齐；锁定 `(950,28,314,22)` fs14 `#FF9E8C`；键位行 `y55` fs14 `#DBCAA3` 居中。
- 快捷栏 `y652`：槽 `68×56`；名 fs14、数量 fs13、物品 icon `24×24@(4,29)`；选中底 `rgba(107,82,36,.96)` + `#FFD66B` 2px/r4，普通底 `rgba(23,20,18,.90)` + `#574A38` 1px/r4。
- 底部反馈条 `(16,606,1248,36)` r4，底 `rgba(13,11,10,.86)`、边 `#4D4030`，文本 fs16 `#FAEDD1`。
- 字号阶建议（含 S1-D 面板）：caption 12 / body 14 / label 16 / title-s 18 / title 20 / title-l 24；DS 现用 13/14/15/16/18 可继续，新增标题取 20/24。

## 5. 给 DeepSeek 的接入方式（最终以 DS 实现为准）

1. 拷 `final/assets/jintu/ui/` 29 张到 `project/godot/assets/jintu/ui/`（**新建 `ui` 子目录**），Godot 导入由 DS 跑；若 `wp9a_art_test` 枚举 `assets/jintu` 子目录白名单，需同步加 `"ui"`。
2. 面板/槽位/横幅/页签：用 `StyleBoxTexture`（`texture_margin_*` = manifest `patch_margin`，`content_margin_*` = `content_margin`）替换对应 `StyleBoxFlat`；按钮三态给 `normal/hover/pressed`（disabled 可用 `slot_disabled` 或整体 modulate）。
3. 状态条：圆角方案可用 `NinePatchRect`/`TextureProgressBar`（track=`bar_track`、fill=`bar_fill` 并 `modulate`）。**注意 `hud.gd::get_bar_color()` 现依赖 `ColorRect.color`，若把条从 `ColorRect` 换成九宫格节点，请保留取色接口或同步改 HUD 测试**；若本批要零测试改动，可暂保留 `ColorRect` 条，只替换面板/槽位/按钮（P0），圆角条列 P1。
4. 四值图标：作为 Label 的兄弟 `TextureRect`（约 20–24px）前置加入；**保留原 Label 文本与命名**，避免按文本断言的测试失败。temp 状态词（温暖/发抖/失温危险）与 ℃ 文案仍按 GLM/`s1_visual`。
5. Esc「开发工具」子页：模型配置、Token 流水移入；HUD 不常驻；`settings.show_dev_shortcut` 默认 false，测试期可显式开。
6. 本包不生成 `.tres`/`.gd`：路径、uid、主题挂载与是否做全局 `Theme` 由 DS 决定；若 DS 希望美术直接产出 `.tres` 主题文件骨架，可在下批按 DS 节点结构补。

## 6. S1-D 界面待补（本批未臆造，等 GLM 层级稿/DS 界面施工单）

背包/物品格品质框、合成/建造配方卡、滚动条、复选/滑块/文本输入、聊天气泡（玩家/搭子分色，A-069 §6）、死亡/结算面板、地图(M)面板、建造轮盘等，复用本包 `panel/panel_inset/slot/button/tab` 为基底；缺的专用件随对应界面单补 Kit v1.1。物品可见名一律按 GLM《S0 资源名词表 v1》（LAW-1212），内部 id/bag 键/文件名不改。

## 7. 下一批美术

1. 腐犬 hound `down/up` 的 idle/move（`monster_wasteland_dog_sheet_{down,up}.png`，384×240/64×48/锚(32,42)，行 0/1；旧 jobs 行级 scale idle .09/move .112，measure 按体长 w≈46；怪物不 Q 版，锁荧光机制特征、不具象成民用配件）。
2. player/companion 的 run/gather/attack 新方向帧（行 2/3/4；当前 `sheet_ready_by_facing=false` 由 DS 回退 side，不阻塞）。
3. MAP2（S1-C）4–6 块 2048×1280 三件套 + 2m 接缝过渡规范，按 LAW-1502/A-069§10 与 DS「地块到哪接哪」。
4. readability 同机位实机 before/after 包（依赖 DS 可运行接入；只调 `s1_visual.json` 表值）。
