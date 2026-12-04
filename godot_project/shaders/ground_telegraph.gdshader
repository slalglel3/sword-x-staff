shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;

uniform int shape_mode = 0; // 0 = circle hazard, 1 = cone fan, 2 = beam lane, 3 = diamond rune
uniform vec4 main_color : source_color = vec4(1.0, 0.42, 0.12, 0.85);
uniform vec4 rim_color : source_color = vec4(1.0, 0.88, 0.35, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.5;
uniform float fan_half_angle : hint_range(0.1, 2.2) = 0.72;
uniform float hdr_intensity : hint_range(0.5, 5.0) = 2.1;

void fragment() {
	vec2 p = UV * 2.0 - vec2(1.0);
	float r = length(p);
	float mask = 0.0;
	float edge = 0.0;
	float fill_mask = 0.0;

	if (shape_mode == 0) {
		// Circular hazard ring + expanding inner charge circle
		mask = 1.0 - smoothstep(0.95, 1.0, r);
		edge = smoothstep(0.84, 0.92, r) * (1.0 - smoothstep(0.96, 1.0, r));
		fill_mask = (1.0 - smoothstep(max(progress - 0.04, 0.0), progress + 0.01, r)) * 0.55;
		mask *= (0.28 + fill_mask);
	} else if (shape_mode == 1) {
		// Directional fan wedge pointing along -Y (top of UV)
		float ang = atan(p.x, -p.y);
		float in_ang = 1.0 - smoothstep(fan_half_angle - 0.06, fan_half_angle, abs(ang));
		float in_rad = (1.0 - smoothstep(0.94, 1.0, r)) * smoothstep(0.06, 0.14, r);
		float outer_arc = smoothstep(0.85, 0.92, r) * (1.0 - smoothstep(0.96, 1.0, r));
		float side_rim = smoothstep(fan_half_angle - 0.10, fan_half_angle - 0.02, abs(ang)) * in_ang;
		float sweep = (1.0 - smoothstep(max(progress - 0.05, 0.0), progress + 0.02, r)) * 0.52;
		mask = in_ang * in_rad * (0.25 + sweep);
		edge = max(outer_arc * in_ang, side_rim * in_rad);
	} else if (shape_mode == 2) {
		// Beam lane along UV.y (bottom -> top)
		float side = 1.0 - smoothstep(0.84, 1.0, abs(p.x));
		float end_fade = 1.0 - smoothstep(0.92, 1.0, abs(p.y));
		float rim_x = smoothstep(0.68, 0.86, abs(p.x)) * side;
		float sweep_y = 1.0 - smoothstep(max(progress * 2.0 - 1.0, -1.0), progress * 2.0 - 0.85, p.y);
		mask = side * end_fade * (0.28 + 0.45 * sweep_y);
		edge = rim_x * end_fade;
	} else {
		// Golden diamond rune under heroine during Ultimate
		float d = abs(p.x) + abs(p.y);
		float border = smoothstep(0.76, 0.86, d) * (1.0 - smoothstep(0.94, 1.02, d));
		float inner = smoothstep(0.44, 0.52, d) * (1.0 - smoothstep(0.58, 0.65, d));
		mask = (1.0 - smoothstep(0.92, 1.0, d)) * 0.42;
		edge = max(border, inner);
	}

	vec3 col = mix(main_color.rgb, rim_color.rgb, clamp(edge * 1.4, 0.0, 1.0)) * hdr_intensity;
	float alpha = clamp(mask * main_color.a + edge * rim_color.a, 0.0, 0.96);
	if (alpha < 0.02) {
		discard;
	}
	ALBEDO = col;
	ALPHA = alpha;
}
