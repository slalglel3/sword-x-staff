shader_type spatial;
render_mode unshaded, cull_back, blend_add, depth_draw_never;

uniform sampler2D noise_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 core_color : source_color = vec4(0.68, 0.32, 0.98, 1.0);
uniform vec4 edge_color : source_color = vec4(0.24, 0.04, 0.62, 1.0);
uniform float hdr_intensity : hint_range(0.5, 6.0) = 1.65;
uniform float fade_alpha : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	vec2 uv1 = vec2(UV.x * 2.4, UV.y * 1.6 - TIME * 2.4);
	vec2 uv2 = vec2(UV.x * 1.6 + 0.35, UV.y * 2.4 - TIME * 1.7);
	float n = texture(noise_tex, uv1).r * 0.55 + texture(noise_tex, uv2).r * 0.45;
	float v_fade = smoothstep(0.0, 0.14, UV.y) * (1.0 - smoothstep(0.75, 1.0, UV.y));
	float fres = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.65);
	float streak = pow(n, 1.35);
	vec3 col = mix(edge_color.rgb, core_color.rgb, smoothstep(0.32, 0.85, streak)) * hdr_intensity;
	float alpha = clamp((0.28 + streak * 0.72) * v_fade * fres * fade_alpha, 0.0, 0.90);
	ALBEDO = col;
	ALPHA = alpha;
}
