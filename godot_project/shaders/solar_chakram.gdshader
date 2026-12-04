shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

uniform sampler2D noise_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 core_color : source_color = vec4(1.0, 0.92, 0.52, 1.0);
uniform vec4 edge_color : source_color = vec4(1.0, 0.30, 0.06, 1.0);
uniform float hdr_intensity : hint_range(0.5, 6.0) = 3.4;
uniform float spin_speed : hint_range(-8.0, 8.0) = 4.2;
uniform float fade_alpha : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 p = UV * 2.0 - vec2(1.0);
	float r = length(p);
	float ring = smoothstep(0.46, 0.68, r) * (1.0 - smoothstep(0.84, 0.98, r));
	float ang = atan(p.y, p.x) + TIME * spin_speed;
	vec2 nuv = vec2(ang / 6.28318 + 0.5, r * 1.6 - TIME * 0.9);
	float n = texture(noise_tex, nuv).r;
	float flame = ring * (0.45 + 0.95 * n);
	vec3 col = mix(edge_color.rgb, core_color.rgb, smoothstep(0.45, 0.85, n)) * hdr_intensity;
	float alpha = clamp(flame * fade_alpha, 0.0, 1.0);
	if (alpha < 0.02) {
		discard;
	}
	ALBEDO = col;
	ALPHA = alpha;
}
