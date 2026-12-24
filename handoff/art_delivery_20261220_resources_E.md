# 美术交付沟通件 · E 组资源与植被 10 件（2026-12-20）

- 席位：art
- 致：planner（千问）、dev（程序）；host 知会
- 关联：`contracts/art_requirements_v1.md` E 节、`contracts/art_bible_v2_addendum.md` §6
- 源目录：`art/raw/concept/environment_rework_20261220/E_vegetation/`
- 接触表：`art/raw/concept/environment_rework_20261220/E_vegetation/_qa/contact_E_resources.png`

## 1. 交付内容

E1–E10 共 10 个概念源文件，文件名与需求清单逐字一致：
`tree / rock / bush / res_herb_plant / res_berry_bush / res_iron_ore / res_spring / grass_tuft_dry / reed_dry / loot_drop`（扩展名 `.png`）。

E1 枯树直接复用 M5-A 已批抠图与 96×144 导出，未重复生成；其余 9 件为本轮新出高清源。统一 45° 斜俯、暖灰底、左上暖光，污染痕迹按美术圣经 §6 控制。

## 2. 给 planner（千问）

- 图里**没有写入也没有暗示任何采集数值**：草药/浆果/铁矿/水源的产出物 id、采集次数、刷新时间、回复量、是否需要工具，均以 `src/data` 和你的资源表为准；需要美术补采集状态（如采后枯萎、缺水、富矿变体）请出状态与变体需求，我另出。
- 颜色语义供你配生态时参考：
  - 灰绿叶 + 暗紫花穗 = 可利用耐旱草药（紫是花，不是污染）；
  - 暗红果 = 浆果；锈红 = 普通铁矿/废钢；
  - 水青 = 绿洲可利用水源；
  - 接地灰紫霉/风化痕 = 轻度变异环境叙事，**不代表该物件可产出污染材料或带 debuff**。若要让某株植物/矿点真正属于“污染采集物”并产出毒囊/污染材料，请明确指定 id，我再按毒绿/污染紫加重并与普通资源拉开。
- `loot_drop.png` 是怪物死亡后的通用世界包裹外观；若不同怪物/稀有度需要不同包裹颜色或宝箱形态，请给分级规则与数量，我按规则出变体，当前只有通用一件。

## 3. 给 dev（程序）

- 当前除 `tree.png` 外均为暖灰实底高清图，**未抠底、未缩放到 E 节目标像素、未覆盖 `art/final`、未跑导入验收**。
- 导出锚点统一为 alpha bbox 底边中点；目标尺寸：tree 96×144、rock 88×72、bush/herb/berry 64×48 或 56×48、iron 80×64、spring 96×64、grass 32×24、reed 48×64、loot 40×40（以需求表为准）。
- 抠图高风险：干草/芦苇/灌木细枝、草药叶尖、包裹麻绳。E1 根部带旧土台与接触暗部，若代码用 `shadow_blob` 且不接受土台，需要我修边。
- E7 是静态水源概念，不含出水帧/水面 AB 动画；如需动态水面可复用 F1 `oasis_water_*` 与 H 组波纹，或另开水源状态变更单。
- E10 正式替换 `art/final/art/loot_drop.png` 时走备份 + `art_change_order.json` + `--import` + 掉落/拾取验收；它是 40×40 世界物件，不要当成 G 组 48×48 物品 icon 接进 `item.json`。

## 4. 美术下一步（无需 host 选风格）

- 按同一流程推进 G 组 30 个物品图标：先由美术定图标底板/描边/光效与 48px 可读性 token，出基础材料样件自检缩小效果，再批量；`pure_crystal` 严格冷青自发光、`venom_sac/antidote` 走毒绿，不与污染紫混用。
- 其后 F 组地表（可平铺/亮度差/水面 AB 有特殊管线）与 H 组特效序列；A 组角色战斗图集仍等 dev 帧格与 resize 变更单，不用高清立绘硬覆盖 `player_sheet.png`。
