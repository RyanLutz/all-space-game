shader_type spatial;
render_mode unshaded, blend_add, cull_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.9, 0.7, 0.8);
uniform float falloff : hint_range(0.1, 4.0) = 1.0;

void vertex() {
	// Billboard: align the quad with the camera view plane.
	// Preserve the particle scale from MODEL_MATRIX so runtime params work.
	vec3 scale = vec3(
		length(MODEL_MATRIX[0].xyz),
		length(MODEL_MATRIX[1].xyz),
		length(MODEL_MATRIX[2].xyz)
	);
	mat4 billboard_matrix = mat4(
		vec4(normalize(INV_VIEW_MATRIX[0].xyz) * scale.x, 0.0),
		vec4(normalize(INV_VIEW_MATRIX[1].xyz) * scale.y, 0.0),
		vec4(normalize(INV_VIEW_MATRIX[2].xyz) * scale.z, 0.0),
		MODEL_MATRIX[3]
	);
	MODELVIEW_MATRIX = VIEW_MATRIX * billboard_matrix;
}

void fragment() {
	vec2 uv = UV - 0.5;
	float dist = length(uv);
	// Radial gradient: bright center, transparent edge.
	// falloff < 1 = soft / diffuse; falloff > 1 = sharp / crisp.
	float glow = pow(max(0.0, 1.0 - dist * 2.0), falloff);
	ALBEDO = color.rgb;
	ALPHA = color.a * glow;
}
