shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

uniform sampler2D albedo_tex : source_color, filter_linear, repeat_disable;
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 hit_flash_color : source_color = vec4(1.0, 0.94, 0.90, 1.0);
uniform float hit_flash_amount : hint_range(0.0, 1.0) = 0.0;
uniform float alpha_cutoff : hint_range(0.05, 0.8) = 0.32;
uniform float y_pivot_offset = 0.5;
uniform bool flip_x = false;

void vertex() {
	VERTEX.y += y_pivot_offset;
	// True scale-preserving camera billboard anchored around local node origin (feet at y=0)
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	float sz = length(MODEL_MATRIX[2].xyz);
	mat4 bb = mat4(
		INV_VIEW_MATRIX[0] * sx,
		INV_VIEW_MATRIX[1] * sy,
		INV_VIEW_MATRIX[2] * sz,
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
}

void fragment() {
	vec2 uv = UV;
	if (flip_x) {
		uv.x = 1.0 - uv.x;
	}
	vec4 tex = texture(albedo_tex, uv);
	float alpha_val = tex.a * tint_color.a;
	if (alpha_val < alpha_cutoff) {
		discard;
	}
	vec3 base = tex.rgb * tint_color.rgb;
	ALBEDO = mix(base, hit_flash_color.rgb * 1.45, hit_flash_amount);
}
