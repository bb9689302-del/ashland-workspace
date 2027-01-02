// telegraph_ring.gdshader — 敌人预警圈由虚变实（A-106-VFX 首批落地项 4）
// 原理：单个 canvas_item shader，三生态共用，仅换 uniform（颜色/样式/速度）实现
// dashed_rotate(废土) / ripple_expand(绿洲) / pulse_breathe(变异区) 三种表现，不三套代码。
// fill_progress: 0=虚(仅虚线/低透明边框) → 1=实(实心圈)，FXKit 按 warn_s 驱动。
// 来源：codingquests.io/labs/attack-telegraphs（TELEGRAPH 状态计时归零才结算伤害）。
shader_type canvas_item;

uniform float fill_progress : hint_range(0.0, 1.0) = 0.0;
uniform vec4 ring_color : source_color = vec4(1.0, 0.55, 0.2, 1.0);
uniform float ring_radius : hint_range(0.0, 0.5) = 0.42;
uniform float ring_width : hint_range(0.005, 0.2) = 0.04;
uniform float dash_count : hint_range(0.0, 32.0) = 14.0;   // 0=连续实线
uniform float style_mode : hint_range(0.0, 2.0) = 0.0;     // 0=dashed_rotate 1=ripple_expand 2=pulse_breathe
uniform float anim_time : hint_range(0.0, 1000.0) = 0.0;   // FXKit 累计时间
uniform float speed_hz : hint_range(0.0, 8.0) = 0.5;
uniform float solid_interior_alpha : hint_range(0.0, 1.0) = 0.25;

void fragment() {
	vec2 p = UV - vec2(0.5);
	float d = length(p) * 2.0;                       // 0中心→1贴边
	float r = ring_radius * 2.0;
	float band = smoothstep(ring_width, 0.0, abs(d - r));

	float alpha = 0.0;
	// 虚线/呼吸调制
	float angle = atan(p.y, p.x);
	float dash = 1.0;
	if (dash_count > 0.5) {
		float phase = fract(angle / 6.2831853 * dash_count + anim_time * speed_hz * style_mode);
		dash = step(0.4, phase);
	}
	if (style_mode > 1.5) {
		// pulse_breathe：整圈亮度随时间呼吸，无虚线
		dash = 0.75 + 0.25 * sin(anim_time * speed_hz * 6.2831853);
	}
	alpha += band * dash * mix(0.35, 1.0, fill_progress);

	// 实心进度：从圆心向外长出的实心内部（ripple 用外→内反向收拢）
	float front = mix(r, 0.0, fill_progress);
	float interior = step(d, front);
	if (style_mode > 0.5 && style_mode < 1.5) {
		interior = step(d, mix(r, r * 0.15, fill_progress));
	}
	alpha += interior * solid_interior_alpha * fill_progress;

	COLOR = vec4(ring_color.rgb, alpha * ring_color.a);
}
