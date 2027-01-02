shader_type canvas_item;
// T-095 visual target prototype（temp）：2:1 等距地表软混合地面
// 输入 = 豆包 wl 8-kinds 48×24 atlas（去透明角后 384×24），按逻辑格低频聚类选种 + 4 邻格双线性软混合
// → 打破菱形网格硬边/色块；叠加黄昏紫灰调色 + 营地清扫暖土 + 细颗粒/碎石/裂纹。
uniform sampler2D atlas_tex : source_color, filter_linear, repeat_disable;
uniform float atlas_cols = 8.0;
uniform float tile_px = 32.0;
uniform float iso_tw = 48.0;
uniform float iso_th = 24.0;
uniform vec2 clear_center = vec2(1112.0, 640.0);
uniform float clear_radius = 190.0;
uniform float low_freq = 0.052;
uniform float seed = 12.34;
uniform vec3 tint_shadow = vec3(0.30, 0.26, 0.37);
uniform vec3 tint_light = vec3(0.64, 0.58, 0.68);
uniform vec3 dirt_col = vec3(0.60, 0.50, 0.44);
uniform float clearing_mix = 0.72;
uniform float detail_strength = 1.0;
uniform vec2 path_p0 = vec2(950.0, 760.0);
uniform float path_slope = -0.75;
uniform float path_half = 70.0;
uniform float path_mix = 0.60;

varying vec2 v_world;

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
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 9.2);
		a *= 0.5;
	}
	return s / 0.9375;
}

vec3 sample_tile(float idx, vec2 f) {
	float u = (clamp(idx, 0.0, atlas_cols - 1.0) + clamp(f.x, 0.03, 0.97)) / atlas_cols;
	float v = clamp(f.y, 0.03, 0.97);
	return texture(atlas_tex, vec2(u, v)).rgb;
}

// 低频成块选种：噪声场决定该逻辑格主色在 8 kinds 序列上的位置，两相邻种按连续权重混合
vec3 cell_color(vec2 cell, vec2 f) {
	vec2 cc = cell + vec2(0.5);
	float n = fbm(cc * low_freq + vec2(seed, seed * 0.37));
	float n2 = fbm(cc * 0.137 + vec2(5.2, 11.7));
	float pos = clamp(n * 0.72 + n2 * 0.28, 0.0, 0.999) * (atlas_cols - 1.0);
	float i0 = floor(pos);
	float w = smoothstep(0.2, 0.8, fract(pos));
	vec3 a = sample_tile(i0, f);
	vec3 b = sample_tile(i0 + 1.0, f);
	return mix(a, b, w);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	vec2 uv0 = v_world / vec2(iso_tw, iso_th) - 1.0;
	vec2 lp = vec2(uv0.x + uv0.y, uv0.y - uv0.x) * 16.0;
	vec2 tc = lp / tile_px;
	vec2 base = floor(tc);
	vec2 f = fract(tc);
	// 4 邻格颜色 + smoothstep 双线性 → 格界无硬边
	vec3 c00 = cell_color(base, f);
	vec3 c10 = cell_color(base + vec2(1.0, 0.0), f);
	vec3 c01 = cell_color(base + vec2(0.0, 1.0), f);
	vec3 c11 = cell_color(base + vec2(1.0, 1.0), f);
	vec2 sf = f * f * (3.0 - 2.0 * f);
	vec3 warm = mix(mix(c00, c10, sf.x), mix(c01, c11, sf.x), sf.y);

	// 黄昏紫灰调色（保留明度/颗粒层次，把暖棕 wl 样压进概念图紫灰地表）
	float lum = dot(warm, vec3(0.299, 0.587, 0.114));
	vec3 dusk = mix(tint_shadow, tint_light, smoothstep(0.22, 0.78, lum));
	vec3 col = mix(dusk, warm * vec3(0.84, 0.78, 0.92), 0.18);

	// 低频大块色斑（紫苔 / 干尘）
	float p1 = fbm(lp * 0.0075 + vec2(4.3, 9.1));
	float p2 = fbm(lp * 0.021 + vec2(23.0, 2.0));
	float p3 = fbm(lp * 0.0042 + vec2(31.7, 15.2));
	col = mix(col, col * vec3(0.76, 0.72, 0.94), smoothstep(0.40, 0.72, p1) * 0.60);
	col = mix(col, col * vec3(0.98, 0.90, 0.82), smoothstep(0.48, 0.80, p2) * 0.42);
	col = mix(col, col * vec3(1.08, 1.00, 0.94), smoothstep(0.50, 0.82, p3) * 0.30);

	// 营地清扫暖土（噪声扰动边界，不成圆环）
	vec2 dv = lp - clear_center;
	float ang = fbm(lp * 0.012 + vec2(3.0, 8.0));
	float dd = length(dv) + (ang - 0.5) * clear_radius * 0.55;
	float clearing = 1.0 - smoothstep(clear_radius * 0.25, clear_radius, dd);
	vec3 dirt = mix(tint_shadow, dirt_col, smoothstep(0.2, 0.7, lum));
	dirt = mix(dirt, warm * vec3(0.95, 0.82, 0.72), 0.35);
	col = mix(col, dirt, clearing * clearing_mix);

	// 营地土路（斜向蜿蜒，噪声扰边；给画面构图/明度层次，不靠格子）
	float pline = abs(lp.y - (path_p0.y + path_slope * (lp.x - path_p0.x)));
	float pn = (fbm(lp * 0.013 + vec2(7.7, 2.2)) - 0.5) * path_half * 1.8;
	float pathmask = 1.0 - smoothstep(path_half * 0.55, path_half * 1.65, pline + pn);
	vec3 path_col = mix(vec3(0.44, 0.38, 0.37), vec3(0.59, 0.50, 0.44), smoothstep(0.22, 0.78, lum));
	path_col = mix(path_col, warm * vec3(0.92, 0.80, 0.72), 0.22);
	col = mix(col, path_col, pathmask * path_mix);

	// 细节：细颗粒 + 碎石 + 细裂纹（克制，不抢主体）
	float grain = fbm(lp * 0.26 + vec2(seed));
	col *= 0.90 + grain * 0.22 * detail_strength;
	vec2 pg = lp / 26.0;
	vec2 pc = floor(pg);
	vec2 pf = fract(pg);
	float ph = hash21(pc + 3.7);
	vec2 pp = vec2(hash21(pc + 7.1), hash21(pc + 13.3)) * 0.6 + 0.2;
	float pd = length((pf - pp) * vec2(1.0, 1.2));
	float peb = (ph > 0.72) ? smoothstep(0.085, 0.03, pd) : 0.0;
	col = mix(col, col * 0.58 + vec3(0.07, 0.06, 0.075), peb * 0.62 * detail_strength);
	// 细小冷紫苔点（成片出现）
	float mh = hash21(pc + 21.3);
	float moss = (ph < 0.30 && mh > 0.55) ? smoothstep(0.10, 0.03, pd) : 0.0;
	col = mix(col, vec3(0.56, 0.50, 0.68), moss * 0.35 * detail_strength);
	float rd = abs(fbm(lp * 0.028 + vec2(31.0, 5.0)) - 0.5);
	float crack = smoothstep(0.045, 0.015, rd);
	col *= 1.0 - crack * 0.10 * detail_strength;

	COLOR = vec4(col, 1.0);
}