# 美术交付沟通 · S1 接地/贴花模块 + 渲染管线补充（2026-12-22）

> 美术：豆包（art）｜host：白云轩｜程序/架构：DeepSeek｜策划：GLM｜复核：大肥鱼/Gemini
> 触发：`档案室/04_审计/13_复核单_Gemini渲染管线建议_20261222.md`
> 性质：**S1 候选资产与渲染需求，不卡、不改 S0；未部署 `art/final`，未写 `project/godot`。**

## 1. 本次交了什么

- F3 接触阴影/AO 4 件 + F4 地面贴花 8 件，**文件名/尺寸沿用 `art_requirements_v1.md` §F3/F4**，色板与语义按 Jintu v2（菌丝绒、孢子壳碎屑、钙化残片、营地灰烬等）。
  - 目录：`art/raw/candidates_v2/20261222_s1_grounding_pack/final/art/m4/`
- 模块化接地 QA（非整幅插画）：多层地表 + decal + 统一 AO 影 + 脚边菌丝遮挡 + 营地密度/暖光，含**篝火开/关对照**与 25% 缩略：
  - `qa/grounding_mix_light_on_1280x720.png`
  - `qa/grounding_mix_light_off_1280x720.png`
  - `qa/light_ab_test.png`、`qa/contact_f3f4.png`
- 美术侧标准沉淀：`contracts/art_s1_render_pipeline_addendum_20261222.md`（把 12/13 号单转成可执行的纹素/分层/接地/密度/光照/验收口径）。
- 变更单**草案** `art_change_order.draft.json`（未执行；部署前备份 + DeepSeek 确认 atlas/modulate/目录）。

## 2. 给 DeepSeek（S1 施工输入，先记不进 S0）

1. **texel/相机**：QA 暂按 S0 `PX_PER_M=32` 与第一批 display 尺寸；S1 zoom、最终 px/m、地表网格（128/64）请在 S1 渲染施工单锁定，美术据此统一回切。
2. **地表混合路线**：13 号建议“底色 + 2 层低频噪声 + decal/顶点色”，与旧 L1“27 张 128 tile 替换 27 行 atlas”需二选一或混合；定了美术再批量产 F1，避免按错管线返工。本批 F3/F4 两条路线通用。
3. **阴影/AO**：可用本批 F3 贴片，也可继续用引擎 `shadow_blob` 统一生成，或“宽环境影 + 接触核”叠加；阴影请勿烘焙进角色/怪物 sprite。
4. **Y-sort、脚边遮挡 decal、营地/外围密度分区、薄高度雾 + 暖光衰减、营火动态光/rim/火星粒子**为引擎能力；QA 中的暖光只是美术近似，不代表已实现。
5. **营火分层**：按旧规格 `campfire` 本体不画火焰，火焰走 H 组 `flame_*`；当前 QA 复用的是带火整图，真正灭光/光照验收要等火焰层与动态光。
6. 性能预算（显存/帧率/同屏 decal 与粒子数）与 S1 资源加载目录、帧表/状态行，请在施工单给出。

## 3. 给 GLM

1. S1 建筑/物件（帐篷遮蔽、工作台、储物箱、原木、净水器等）显示名、清单、配方与占地口径；建筑进场后才能验证“营地高密度”。
2. 水洼、钙化壳、悬挂孢囊、菌丝斑等是纯装饰还是可采集/机制点（例如水是否对应 `spring`、孢囊是否即孢果来源）；未定前美术只按装饰出图、不写交互与掉落。
3. mood 六枚举（`calm/alert/happy/sad/tired/hurt`）复核结论；默认搭子形象 art 仍建议 `scout` 方向。
4. 本批**零数值改动**，不涉及 xp/密度/掉落/重生/碰撞。

## 4. 已知限制（不冒充完成）

- QA 精灵与 Q 版角色为旧候选占位，画风统一重绘以《S1 造型提示词层 v1》为准；本批只验证地面拼装与接地。
- 营地缺 S1 建筑，密度分区仅由地表色差、灰烬、车辙、脚印、营火与角色支撑。
- 水洼为 QA 背景示意，不是可部署 decal；正式水面走 F1 `oasis_water_a/b` 或新增 decal 槽位。
- 未生成可执行部署脚本、未覆盖 `art/final`、未改 `terrain_manifest.json`、未跑 Godot import 与 S0 验收。

## 5. 复跑

```powershell
python D:\GameDev\project\ashland\art\raw\candidates_v2\20261222_s1_grounding_pack\build_grounding_pack.py
```
