shader_type spatial;
// Camera-facing additive corona haze for the distant in-system star. No solid
// body, no analytic sphere — just a soft radial alpha falloff on a billboard
// quad. Robust by construction: it cannot "fail to render" like the old SDF.
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 corona_color : source_color = vec4(1.0, 0.9, 0.4, 1.0);
// Softness of the falloff: lower = tighter core, higher = broader haze.
uniform float falloff : hint_range(0.5, 4.0) = 1.6;

void vertex() {
	// Billboard: orient the quad to face the camera while preserving the node's
	// world position and the mesh's scale. (Godot 4 has no `billboard` render
	// mode for custom shaders — it must be built in the vertex stage.)
	mat4 m = mat4(
		normalize(INV_VIEW_MATRIX[0]),
		normalize(INV_VIEW_MATRIX[1]),
		normalize(INV_VIEW_MATRIX[2]),
		MODEL_MATRIX[3]);
	m = m * mat4(
		vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
		vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
		vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
		vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * m;
}

void fragment() {
	float d = distance(UV, vec2(0.5)) * 2.0; // 0 at center, 1 at quad edge
	float a = pow(clamp(1.0 - d, 0.0, 1.0), falloff);
	ALBEDO = corona_color.rgb;
	ALPHA = a * corona_color.a;
}
