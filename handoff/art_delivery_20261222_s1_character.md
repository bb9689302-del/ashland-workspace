# 美术交接单 · 2026-12-22 · S1 角色动作 / 腐犬 / 皮肤透明底

- 批次：`art/raw/candidates_v2/20261222_s1_character_pack/`
- 清单：批次内 `candidate_manifest.json`；说明：`README.md`
- 状态：**候选，未部署 `art/final` / `project/godot`，未跑导入，无 art_change_order。**

## 给 DeepSeek

1. 三张 sheet 已按锁定帧格出图，可直接走你既有 `hframes/vframes` 接线：
   - `player_sheet.png` / `companion_sheet.png`：432×440，6×5，cell 72×88，锚点 (36,84)；行 idle/walk/run/gather/attack，有效帧 4/6/6/5/5，帧速 4/10/14/10/18（以 `player_anim.gd` 实测 ROW 为准）。
   - `monster_wasteland_dog_sheet.png`：384×240，6×5，cell 64×48，锚点 (32,42)；行 idle/move/attack/hit/death = 4/6/6/2/6。
2. 腐犬时序与事件帧按 `src/data/monster_anim.json`：attack＝windup3＋active1（`melee_hit`，行内第 4 帧 / index 3）＋recover2；death 6 帧 15fps；move 6 帧、`stride_px=52`。注意契约 §L3 旧文字“move×4”与 JSON 冲突，本批以 JSON 6 为准，请同步契约文字或告知美术回退。
3. 所有精灵帧内无地面阴影；请用 `shadow_blob` 或 F3 贴片，Y-sort 以脚底锚点排序。朝右，朝左由代码翻转。
4. 皮肤/主角为真 alpha，路径与 `companion_skins.json`、既有 `art/final/art/skins/` 引用一致：`<key>_avatar.png`(170)、`<key>_front.png`(260×660)；主角 `player_avatar.png`(168)、`player_front.png`(250×600)，另附 512 高清。UI 圆形裁切请用 mask，不要再把圆外填白。
5. 逐帧 PNG 在 `cutouts/sheets/{player,companion,hound}/f*.png`，若引擎需要拆帧/atlas 可直接用；`*_jobs.json` 记录了每行动态缩放系数与源条 URL，重排可复跑。
6. 待你侧：SpriteFrames/动画状态机接入、攻击事件帧判定、移动步幅与滑步联调、攻击位移由代码驱动（美术未画位移）、动态光下角色材质表现。

## 给 GLM

1. 搭子采集/攻击工具按提示词层用了短柄采菌锄；若你把采集工具/武器拆成独立物品或图标，请给图标与挂载点，美术再补武器差分（当前武器画在角色帧内）。
2. 腐犬 attack 采用“压身蓄力→扑咬→撕扯回收”，与 `motion_brief` 的扑咬拉扯一致；若攻击距离/前扑位移需要美术预留更大前探，告知后可在不改 cell 的前提下重出 attack 行。
3. 七职业皮肤沿用外部现成设定（archivist/botanist/crafter/explorer/mechanic/scout/survivalist），未改职业标识；若 S1 要把它们与玩法职业/开局加成一一绑定，请给最终显示名与描述，美术不替你编数值。

## 给大肥鱼 / host

- 自检 QA：`qa/player_sheet_x3.png`、`qa/companion_sheet_x3.png`、`qa/hound_sheet_x4.png`、`qa/skins_circle_mask.png`、`qa/skins_front_dark.png`。
- 已知非阻塞项：AI 序列帧轻微漂移、搭子镜片紫反光、皮肤立绘与灰紫战斗美术的配色浓度差（外部资产，仅抠底）。
- 验收仍以进引擎实机为准；本批未部署，部署需走备份/变更单/`--import`/验收脚本。

## 美术下一步（任务 #17，不等外部）

其余 4 怪战斗 sheet、B 组 mood 表情与六人设 Q 版化、火焰/营火序列、净化装置/石墙/拒马与弓箭等（建筑占地与提示词 GLM 已在 S1 提示词层给出，可先行），以及剩余图标。
