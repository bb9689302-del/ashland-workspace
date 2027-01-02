// blob_shadow.gdshader — 接地 blob 阴影（A-106-VFX 首批落地项 1）
// 原理：贴在本体 Sprite2D 上，对本体 alpha 做竖向压扁 + 偏移采样，输出单色阴影。
// 单材质零额外节点，gl_compatibility 实测可用（来源：dev.to/atelier10e Godot4 drop-shadow shader；spritecook.ai 2D 阴影方案对比）。
// 所有业务数值经 FXKit 从 s2_vfx.json 写入 uniform，shader 本身零业务数值。
shader_type canvas_item;

uniform vec4 shadow_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float alpha_scale : hint_range(0.0, 1.0) = 0.38;
uniform float offset_px_y : hint_range(-64.0, 64.0) = 6.0;
uniform float squash_y : hint_range(0.1, 1.0) = 0.55;
uniform float softness : hint_range(0.0, 1.0) = 0.5;
uniform float visible : hint_range(0.0, 1.0) = 1.0;

void fragment() {
        // 把 UV 变换到"阴影空间"：先归一化到中心，竖向压扁，再按纹素高度偏移
        vec2 centered = (UV - vec2(0.5)) / vec2(1.0, squash_y);
        float tex_h = 1.0 / max(TEXTURE_PIXEL_SIZE.y, 0.0001);
        centered.y += offset_px_y / tex_h;
        vec2 shadow_uv = centered * vec2(1.0, squash_y) + vec2(0.5);

        // 越界即无阴影（T-086：fragment 内禁止 return，改用分支控制）
        float a = 0.0;
        if (any(lessThan(shadow_uv, vec2(0.0))) || any(greaterThan(shadow_uv, vec2(1.0)))) {
                a = 0.0;
        } else {
                a = texture(TEXTURE, shadow_uv).a;
        }
        // softness：边缘按 alpha 距离做一次软阈值；越界分支 a=0 自然输出透明
        float edge = mix(a, smoothstep(0.15, 0.85, a), softness);
        COLOR = vec4(shadow_color.rgb, edge * alpha_scale * visible);
}
