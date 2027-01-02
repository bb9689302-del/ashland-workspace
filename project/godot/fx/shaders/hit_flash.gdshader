// hit_flash.gdshader — 受击闪白（A-106-VFX 首批落地项 2）
// 原理：canvas_item shader 把颜色向 flash_color 混合，FXKit 受击瞬间置 flash_amount=1，0.05–0.1s 内归零。
// 来源：godotshaders.com/shader/hit-flash-effect-shader。数值全走 s2_vfx.json。
shader_type canvas_item;

uniform float flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	COLOR = vec4(mix(c.rgb, flash_color.rgb, flash_amount), c.a);
}
