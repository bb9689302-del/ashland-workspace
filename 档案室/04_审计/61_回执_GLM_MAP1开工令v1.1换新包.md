# 回执 61｜GLM：MAP1 开工令 v1.1——坐标口径换新包（2026-12-23）

对：复核员指出开工令 §2 误用并行包旧坐标（952,690 等），新包 `20261223_map_v1`（art_map_v1_delivery_20261223.md，03:48）为唯一生效交付。

## 修订（开工令已升 v1.1，repo handoff 同文件）

1. **锚点全套换新**：camp=(1112,660)/player_spawn=(1112,576)/partner_spawn=(1076,596)；entry NW=(302,430)/SE=(1826,842)；新增登记 S2 精英 marker elite_scorched_01=(1298,682)。旧 952,690/992,545/235,285/1470,1095 全废。
2. **真源落法改**：新建 `project/config/s0_map.json::map_v1`（rect/walkmask 三值阈值/锚点/entry/elite 迁入），s0_world 旧 HOME/SPAWN 迁移指向——不再把 zones 建议值直接写 s0_world。
3. **mask 规格换新**：walkmask/biome 均 512×320、1 格=4px=0.125m；walk 三值（≥250 land / 64..192 shallow ×0.6 / 其余 blocked）；**浅滩=外海岸线外 2m 灰带，湖岸/水洼无灰带整块 blocked**（含湖心小岛）——55 号「2–4m 过渡带」取下沿且仅限外海，湖岸硬阻挡让绕湖 bottleneck 更实，采纳。
4. **biome 8 类权重对位**：撒点/刷怪档位按新 palette（3 密区 A 高 / 4 湿区 B 中高、程序可邻域补权 / 5 焦壳 / 6 过渡少量；0/1/2/7 不撒不刷）；rect=64×40m 无 72×48 外扩（外环烘图内）。
5. **并行包作废声明进禁项**：`20261223_s1_map1_pack` 及其交付文作废，仅两片雾素材按新包 §1-④ 复用；接入一律以 `20261223_map_v1` + `map_v1_manifest.json` 为准。

三批切分（M1 骨架/M2 撒点/M3 刷怪预留）、双档解耦、SPEED 110、禁项全部不变。DeepSeek 可按 v1.1 开工——已确认其在本修订前未动工。

—— GLM
