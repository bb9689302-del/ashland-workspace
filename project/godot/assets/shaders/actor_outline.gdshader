shader_type canvas_item;
// S1-A #2（LAW-1502 / A-069-GLM §9）：常驻 1px 勾边 + 悬停/选中 2px 亮化（alpha 邻域膨胀，只改渲染，不改命中）
// 参数由 systems/outline_fx.gd 从 project/config/s1_visual.json::outline 注入。
// 说明：region_enabled Sprite2D 的 UV 归一到 region（0..1）；tex_size = cell 尺寸；UV 越出本帧格按 alpha=0 → 不串邻帧。

uniform vec4 outline_color : source_color = vec4(1.0, 0.914, 0.769, 1.0);
uniform vec4 highlight_color : source_color = vec4(1.0, 0.953, 0.847, 1.0);
uniform float base_px = 1.0;        // 常驻勾边宽度（texel）
uniform float hover_px = 2.0;       // 悬停/选中亮化宽度（texel）
uniform float outline_alpha = 0.92;
uniform float highlight_alpha = 1.0;
uniform float highlight = 0.0;      // 0 = 常驻；1 = 悬停/选中亮化
uniform vec2 tex_size = vec2(72.0, 88.0);
// T-086（A-109-VFX v1.2 §3）：受击闪白并入本材质（本体材质被 outline 常驻占用，单一材质承载，
// 避免与 blob/flash 双材质冲突）；参数由 FXKit.flash() 注入（读 s2_vfx.json::fx.hit.flash_*）。
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
        vec4 mod = COLOR;
        vec4 c = texture(TEXTURE, UV);
        float h = clamp(highlight, 0.0, 1.0);
        float w = mix(base_px, hover_px, h);
        vec2 px = 1.0 / tex_size;
        float ring = 0.0;
        // 8 向 × 两步（外圈 w / 内圈 max(1, 0.55w)），clamp 采样 + 越界乘 0
        for (int i = 0; i < 8; i++) {
                float ang = float(i) * 0.78539816;
                vec2 d = vec2(cos(ang), sin(ang));
                vec2 u1 = UV + d * px * w;
                vec2 u2 = UV + d * px * max(1.0, w * 0.55);
                float m1 = (u1.x >= 0.0 && u1.x <= 1.0 && u1.y >= 0.0 && u1.y <= 1.0) ? 1.0 : 0.0;
                float m2 = (u2.x >= 0.0 && u2.x <= 1.0 && u2.y >= 0.0 && u2.y <= 1.0) ? 1.0 : 0.0;
                ring = max(ring, texture(TEXTURE, clamp(u1, vec2(0.0), vec2(1.0))).a * m1);
                ring = max(ring, texture(TEXTURE, clamp(u2, vec2(0.0), vec2(1.0))).a * m2);
        }
        if (c.a < 0.5 && ring > 0.5) {
                vec3 oc = mix(outline_color.rgb, highlight_color.rgb, h);
                float oa = mix(outline_alpha, highlight_alpha, h);
                COLOR = vec4(oc * mod.rgb, oa * mod.a);
        } else {
                COLOR = c * mod;
        }
        // 受击闪白：整帧向 flash_color 提亮（含勾边），flash_amount 由 FXKit 计时归零
        COLOR.rgb = mix(COLOR.rgb, flash_color.rgb, clamp(flash_amount, 0.0, 1.0));
}