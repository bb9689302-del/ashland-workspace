# 美术交接单 · 20261222 S1 内容推进批（怪物/建筑图标/火焰/mood）

- 席位：豆包/art（美术负责人，美术细节与本批排序由 art 拍板）
- host：白云轩；策划：GLM；程序/底层：DeepSeek；独立复核：大肥鱼
- 候选根：`art/raw/candidates_v2/20261222_s1_content_push_pack/`
- 清单：该目录 `candidate_manifest.json`（22 个 final，尺寸/alpha 校验 PASS）；说明见同目录 `README.md`
- 状态：**全部为候选，未覆盖 `art/final`、未写 `project/godot/assets`、未跑 Godot `--import` 与 S0 验收。**

## 一、本批交付（候选镜像路径 → 正式库目标）
| 类别 | 候选路径（相对批次 `final/`） | 部署目标（相对 `art/final/`） | 规格 |
| --- | --- | --- | --- |
| C1 夜兽 sheet | `art/wl/monster_night_critter_sheet.png` | `art/wl/` | 288×200，cell48×40，锚(24,34)，6×5 |
| C3 毒囊虫 sheet | `art/wl/monster_poison_sac_bug_sheet.png` | `art/wl/` | 384×260，cell64×52，锚(32,46) |
| C4 重甲兽 sheet | `art/wl/monster_armored_beast_sheet.png` | `art/wl/` | 576×400，cell96×80，锚(48,74) |
| C5 掠食者 sheet | `art/wl/monster_pollution_predator_sheet.png` | `art/wl/` | 576×400，cell96×80，锚(48,74) |
| 火焰 | `art/wl/flame_0..3.png` | `art/wl/`（**已存在旧同名，覆盖前备份**） | 48×64 |
| L5 建筑 | `art/placeholder/building_{purifier,stone_wall,cheval_de_frise}.png` | `placeholder/`（覆盖几百字节纯色占位） | 96/64/64，purifier 锚(48,90) |
| G2 图标 | `art/placeholder/icon_{purifier,stone_wall,cheval_de_frise,bow,arrow,beast_armor_clothing}.png` | `placeholder/`（覆盖纯色占位） | 48×48 |
| mood | `art/companion/mood_{neutral,happy,scared,angry,sleepy}.png` | **目录待定**（契约 B4 未写路径；建议 `art/companion/` 或 UI 表情目录） | 512×512 |

QA 图在批次 `qa/`，建议大肥鱼按“目标尺寸 + 锚点 + 实机 Y-sort/接地”复核，而不是看放大概念图。

## 二、给 DeepSeek 的接线要点
1. 四张怪物表与上一批 `monster_wasteland_dog_sheet.png` 同构：`hframes=6/vframes=5`、`SpriteFrames` 按行建动画；有效帧数：
   - C1：idle4 / move6 / attack6 / hit2 / death6
   - C3：idle4 / move4 / **cast6**（远程喷毒，不是近战 attack）/ hit2 / death6
   - C4：idle4 / move6 / attack6（前半砸击、后半冲撞）/ hit2 / death6
   - C5：idle4 / move6 / attack6（二连）/ hit2 / death6
2. **事件帧/帧速/步幅以 `src/data/monster_anim.json` 与 `player_anim.gd` 实测为准**。美术给的是按契约格数生成的视觉序列；C3 毒液释放视觉约 cast index3、C5 两段命中约 attack index3/4，仅作对位参考。C3 毒液弹视觉可接已有 `art/wl/fx_venom_blob.png`，攻击位移/冲撞由代码驱动，帧内不含位移逻辑。
3. 火焰是叠加层：营火底座用 `building_campfire`（正式库已有）或上一批 `campfire_base`，`flame_0..3` 循环 + `glow_warm`/`ember` 做光与火星；不要把火焰烤进营火建筑。
4. 建筑/图标部署走既有变更单：备份旧文件（尤其 `flame_*` 与 `placeholder/` 占位）→ 拷贝 → Godot 重新导入生成 `.import` → 建筑场景配碰撞/占地与 Y-sort，净化装置接入 GLM 净化装置数据与发光（`glow_energy` 旧冷青光晕若用于幽紫芯需 modulate 或由美术另出，本批未改该贴图）。
5. mood 目前 `project/godot/bridge` 只校验 JSON 枚举、**尚无图片加载点**；UI 接入时再定路径与命名，文件名已按契约枚举落。

## 三、需 GLM / DeepSeek 对齐的口径（美术不单方面改数据）
- **mood 枚举数量**：契约 B4 是 `neutral/happy/scared/angry/sleepy` 5 个；`schema_gate.gd` 从 `ai_config` 读 6 个 mood，`model_gateway.gd` 示例出现 `calm`。本批先交契约 5 张；若最终枚举含 `calm` 等，美术按同一装束补图，请 GLM 给最终 mood 表与 UI 映射。
- **净化装置配色**：契约 §L5 旧文字为冷青芯 `#56D9E8`，本批按 GLM《S1 造型提示词层 v1》纯能语义改为惨白内芯 `#EDE9F8` + 幽紫外辉 `#B9A0E8`。若 GLM/DeepSeek 仍以旧契约色为验收硬门，请回退裁定；否则建议同步修订契约该句与 `glow_energy` 色板描述。
- **G 组 30 个基础图标**：正式库已有旧低饱和版本（非缺失文件）。本批只新画 P0 的 G2 六件；是否把 30 个按 v2 统一翻新为独立 P2 批次，请 host/GLM 定优先级，美术可批量执行（文件名与 `item.json` icon 字段保持不变）。

## 四、美术自评已知项（不阻塞候选，实机后定点修）
- C1/C5 源分辨率个别吻/尾/晶簇分离小点，目标尺寸极微；实机若可见则做连通域清理或单动作重出。
- C4 行间甲色冷暖微漂、attack 含少量内嵌冲击尘；如需与灰紫地表更统一，可去暖黄尘或局部调色。
- C1 眼睛偏黄、耳内青蓝微光在 48px 不明显；native 低荧光阵营，未额外加亮。
- 石墙为带透视的整段墙模块，非四边无缝 tile；若程序要连续拼接墙，需要另出可平铺版本或由多段模块组合。

## 五、复跑与溯源
- 任务：`jobs/c1_night_critter.json`、`c3_poison_sac_bug.json`、`c4_armored_beast.json`、`c5_pollution_predator.json`、`fit_props.json`、`fit_mood.json`。
- 脚本：`build_sheet.py`（序列合表/锚点 QA）、`strip_pipeline.py`（分帧/地面线，本批新增“按内容区间等分”回退）、`fit_assets.py`（单帧缩放接地/居中）、`build_flame.py`、`cut_cli.py`、`make_manifest.py`。
- 原始生成条与抠图中间件在 `sources/`、`cutouts/`；C3 move/death 与 C5 attack 使用过去展台/去外挂光效的 v2 条（`*_v2.png`）。
