# 美术候选包验收报告（策划侧）2026-12-20

验收人：planner·阿策（玩法设计师）。对象：豆包今日四批交付。结论：**四批全部通过策划侧验收，可交 dev 组装**；附 6 条组装注意与 2 条后续美术单。

## 1. 批次与核对结果

| 批次 | 件数 | 尺寸核对 | 目检 | 结论 |
|---|---|---|---|---|
| 20261220_de_environment（D 六建筑+E 九资源+loot_drop） | 16 | 16/16 与变更单 target_size 一致 | qa/scene_mock_1280x720.png：沙地接地软影一致、45° 视角统一、废土色板；篝火无火（火焰代码叠，正确）、水源水青、床/工作台/箱/墙/门语义正确 | PASS |
| 20261220_remaining_art（G30 图标+J 主菜单+K2 UI9+I 遗迹6+H 特效3） | 49 | 49/49 一致（脚本逐件比对 files[].target_size） | contact_G_48：30 图标 48px 剪影可辨，pure_crystal 冷青、venom_sac 毒绿分色正确；contact_K2_ui：难度三图标/记忆双图标/心情圆框/人设卡双态/预算条语义正确；contact_I_ruins：锈铁半埋+冷青仅能量位、全息无假文字；menu_bg：废土峡谷落日+远处遗迹冷青、左上留白无文字 | PASS |
| concept/player（Q 版主角 front 250×600 / avatar 168×512） | 2 | 与 manifest 一致 | host 指定桌面图直接采用；静态立绘/头像合格 | PASS（仅概念/静态用途） |
| concept/companion_skins（7 职业×3=21） | 21 | 与 manifest 一致 | contact_avatar：七职业发色/配饰区分度足够（眼镜资料册/望远镜/齿轮扳手/双髻锤/扫描仪/围巾手册/星饰工具） | PASS（概念/静态用途） |

## 2. 组装注意（dev 必读）

1. **部署走脚本**：两批 deploy_to_final.ps1 默认 dry-run；host 已批组装，dev 执行 `-Apply`（自动备份 art/final_backup/<ts>_*），随后 `--import` + 全量验收。
2. **player_sheet.png 432×440 6×5 不得替换**：Q 版主角仅静态立绘/头像；战斗帧图等 dev 帧格规格后另出（A 战斗图集批次）。
3. **皮肤裁切复制**：concept/companion_skins 的 avatar/front 复制到 art/final/art/skins/<key>_avatar.png / <key>_front.png（companion_skins.json 路径已按此写）；sprite 槽 null 待帧格。
4. **预算条 62% 为静态填充**：dev 用代码裁剪/填充层做动态值；如需空槽+fill 分层另开美术单（不阻塞）。
5. **床 bbox≈62×51 在 64×88 画布**：Y-sort/碰撞盒按 bbox 判，不按画布；dev 联调。
6. **人设卡框 256×320 固定尺寸**：不做纵向 9-slice；头像圆形中心裁切不切眼睛/发饰。
7. **warp 白名单**：当前 ai_config.whitelist=15（校验器硬校验）；dev 组装同批加 warp 并升校验器+断言（自测已做 15/16 双态兼容）。
8. **遗迹装饰加载器**：按 src/data/ruin_decor.json 接（纯视觉、无碰撞、z −6/−4、营地净空）。

## 3. 后续美术单（不阻塞本批）

- F 地形 48 件、A 战斗图集、B3 命名头像：等帧格规格/resize/host 形象点单。
- 透明底抠图（主角/七职业/怪物）：另开单（本批概念图非透明底，卡底色上可用）。
- 小瑕疵记录（不返工）：torch 48px 偏细、medicine 元素略挤——下一轮图标精修时顺带。

## 4. 策划侧配套已落盘（同批交 dev）

monster_anim.json 机制定稿（M1 群仇/M2 冲撞/M3 二连）、companion_skins.json、ruin_decor.json、status_values.md §5.5/§10.5/§10.7 同步；自测实测：_selftest_rules.gd **96/0**、_selftest_monster_anim.gd **73/0**（2026-12-20 本机复跑）。组装交接单：handoff/assembly_handoff_20261220.md。