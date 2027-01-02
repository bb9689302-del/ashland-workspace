shader_type canvas_item;
// T-095 visual target prototype（temp）全屏后处理：冷雾/暗角/色温统一/细颗粒（HUD 在其上层 CanvasLayer 不受影响）
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float vignette = 0.52;
uniform float grain = 0.030;
uniform float fog_strength = 0.16;
uniform float time_override = 0.0;
uniform float grade_cool = 0.24;
uniform float grade_warm = 0.16;
uniform float contrast = 1.06;
uniform vec3 fog_color = vec3(0.58, 0.57, 0.78);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + vec2(11.3, 5.7);
		a *= 0.5;
	}
	return s / 0.875;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	float d = length(c * vec2(1.0, 1.06));
	vec3 col = texture(screen_tex, uv).rgb;
	// 对比度微提（画面更立起来）+ 色温：上部偏冷紫黄昏、下部略暖（统一角色与地表）
	col = (col - 0.5) * contrast + 0.5;
	col = mix(col, col * vec3(0.90, 0.88, 1.03), (0.45 + smoothstep(0.55, 0.0, uv.y)) * grade_cool);
	col = mix(col, col * vec3(1.05, 0.98, 0.91), smoothstep(0.50, 1.0, uv.y) * grade_warm);
	// 低频雾带（边缘更浓、中央轻），缓慢漂移
	float t = time_override;
	float f1 = fbm(vec2(uv.x * 2.6 + t * 0.02, uv.y * 2.0 - t * 0.01) + 4.0);
	float f2 = fbm(vec2(uv.x * 5.0 - t * 0.03, uv.y * 3.5 + t * 0.015) + 19.0);
	float fog = smoothstep(0.40, 0.86, f1 * 0.7 + f2 * 0.3);
	col = mix(col, fog_color, fog * fog_strength * (0.30 + 0.70 * smoothstep(0.10, 0.62, d)));
	// 暗角
	float vig = 1.0 - vignette * smoothstep(0.28, 0.84, d);
	col *= vig;
	// 细颗粒
	float g = hash21(uv * vec2(1920.0, 1080.0) + vec2(t * 31.0, t * 17.0)) - 0.5;
	col += g * grain;
	COLOR = vec4(col, 1.0);
}