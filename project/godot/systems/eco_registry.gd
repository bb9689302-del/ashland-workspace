class_name EcoRegistry
extends RefCounted
## T-085 三生态独立体系（A-106-ENG）：biome→eco 映射查询 + 过渡带判定 + 生态查询。
## 全读 config/s2_ecos.json（映射/边界）与 s1_map2.json 色板口径（biome 类名）；
## 代码零硬编码数值；表未启用/映射缺失 → 空结果（调用方回退旧口径，行为不变）。

## biome id（entity_api.biome_at 口径）→ 生态 id；无效/未映射 → 空串
static func eco_id_for_biome_id(biome_id: int, tbl: GameTables) -> String:
        if tbl == null or biome_id < 0:
                return ""
        var classes := tbl.map_biome_classes()
        if biome_id >= classes.size():
                return ""
        var m := tbl.s2_ecos_biome_map()
        var eco: Variant = m.get(String(classes[biome_id]), "")
        return String(eco)

## 世界坐标 → {eco_id, eco}；无生态（深水/连接器/表未启用）→ {}
static func eco_at(api: EntityAPI, tbl: GameTables, pos: Vector2) -> Dictionary:
        if api == null or tbl == null:
                return {}
        var eco_id := eco_id_for_biome_id(api.biome_at(pos), tbl)
        if eco_id == "":
                return {}
        var eco := tbl.s2_ecos_by_id(eco_id)
        if eco.is_empty():
                return {}
        return {"eco_id": eco_id, "eco": eco}

## 过渡带判定：落点四向/斜向 band_m 采样，任一命中 transition_biomes → 真。
## （band_m 读 s2_ecos.json::boundary.prop_keepout_band_m；=0 或无过渡带定义 → 恒假）
static func in_transition_band(api: EntityAPI, tbl: GameTables, pos: Vector2) -> bool:
        if api == null or tbl == null:
                return false
        var bd := tbl.s2_ecos_boundary()
        var trans: Array = bd.get("transition_biomes", []) as Array
        if trans.is_empty():
                return false
        var band_m := float(bd.get("prop_keepout_band_m", 0.0))
        if band_m <= 0.0:
                return false
        var classes := tbl.map_biome_classes()
        var band_px := band_m * EntityAPI.PX_PER_M
        var offs: Array = [
                Vector2(band_px, 0.0), Vector2(-band_px, 0.0),
                Vector2(0.0, band_px), Vector2(0.0, -band_px),
                Vector2(band_px, band_px), Vector2(-band_px, -band_px),
                Vector2(band_px, -band_px), Vector2(-band_px, band_px),
        ]
        for off_v in offs:
                var off := off_v as Vector2
                var bid := api.biome_at(pos + off)
                if bid < 0 or bid >= classes.size():
                        continue
                if trans.has(String(classes[bid])):
                        return true
        return false
