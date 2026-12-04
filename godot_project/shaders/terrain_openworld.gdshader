shader_type spatial;
render_mode diffuse_toon, specular_toon, cull_back;

uniform vec4 grass_color : source_color = vec4(0.24, 0.58, 0.25, 1.0);
uniform vec4 grass_bright : source_color = vec4(0.36, 0.72, 0.30, 1.0);
uniform vec4 dirt_color : source_color = vec4(0.50, 0.43, 0.34, 1.0);
uniform vec4 stone_color : source_color = vec4(0.36, 0.45, 0.50, 1.0);
uniform vec4 rune_color : source_color = vec4(0.20, 0.92, 0.88, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.20, 0.30, 0.42, 1.0);

varying vec3 v_world_pos;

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

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// COLOR.r = dirt path mask, COLOR.g = stone arena mask, COLOR.b = cyan rune glow mask
	float n1 = vnoise(v_world_pos.xz * 0.22);
	float n2 = vnoise(v_world_pos.xz * 0.95);
	vec3 grass = mix(grass_color.rgb, grass_bright.rgb, smoothstep(0.35, 0.75, n1));
	grass *= (0.94 + 0.12 * n2);

	vec3 dirt = dirt_color.rgb * (0.90 + 0.16 * n2);
	vec3 stone = stone_color.rgb * (0.88 + 0.18 * n2);

	float dirt_w = clamp(COLOR.r + (n2 - 0.5) * 0.12, 0.0, 1.0);
	float stone_w = clamp(COLOR.g, 0.0, 1.0);
	float rune_w = clamp(COLOR.b, 0.0, 1.0);

	vec3 col = mix(grass, dirt, smoothstep(0.22, 0.78, dirt_w));
	col = mix(col, stone, smoothstep(0.25, 0.75, stone_w));

	ALBEDO = col;
	EMISSION = rune_color.rgb * rune_w * 2.4;
	ROUGHNESS = 0.88;
	METALLIC = 0.0;
}

void light() {
	float ndotl = dot(NORMAL, LIGHT);
	float band = smoothstep(0.02, 0.16, ndotl * ATTENUATION);
	vec3 lit = mix(shadow_tint.rgb, vec3(1.0), band);
	DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * lit * 0.68;
}
