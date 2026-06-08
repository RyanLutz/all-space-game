shader_type spatial;
// Camera-facing additive corona haze for the distant in-system star. No solid
// body, no analytic sphere — just layered radial falloff on a billboard quad,
// animated by a seamless noise field. Robust by construction: it cannot "fail
// to render" like the old SDF. Reads as a living glowing landmark, never a
// hard-edged disc. See system-solar_system.md §3.
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled, fog_disabled;

// TAU is a built-in shader constant in Godot 4 — do not redefine it.

uniform vec4 corona_color : source_color = vec4(1.0, 0.9, 0.4, 1.0);
uniform sampler2D corona_noise : repeat_enable, filter_linear, hint_default_white;
// Tight bright centre. Lower = broader core.
uniform float core_falloff : hint_range(1.0, 12.0) = 5.0;
// Broad soft halo. Lower = wider haze.
uniform float halo_falloff : hint_range(0.5, 4.0) = 1.6;
uniform float core_strength : hint_range(0.0, 2.0) = 1.1;
uniform float halo_strength : hint_range(0.0, 2.0) = 0.65;
// How much the animated noise modulates the halo edge (corona flares).
uniform float flare_amount : hint_range(0.0, 1.0) = 0.45;
uniform float swirl_speed : hint_range(0.0, 0.5) = 0.04;
uniform float pulse_speed : hint_range(0.0, 4.0) = 0.7;
uniform float pulse_depth : hint_range(0.0, 0.3) = 0.08;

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
	vec2 p = UV - vec2(0.5);
	float d = length(p) * 2.0; // 0 at centre, 1 at quad edge
	float edge = clamp(1.0 - d, 0.0, 1.0);

	// Animated corona turbulence, sampled in polar coordinates so flares wrap
	// smoothly around the rim and drift over time.
	float ang = atan(p.y, p.x) / TAU;
	float turb = texture(corona_noise, vec2(ang + TIME * swirl_speed,
			d * 0.5 - TIME * swirl_speed * 0.6)).r;

	// Two layers: a tight bright core and a broad soft halo. The halo edge is
	// broken up by the noise so it flickers like a real corona instead of a disc.
	float core = pow(edge, core_falloff);
	float halo = pow(edge, halo_falloff);
	halo *= mix(1.0 - flare_amount, 1.0 + flare_amount, turb);

	float pulse = 1.0 - pulse_depth + pulse_depth * sin(TIME * pulse_speed);
	float a = (core * core_strength + halo * halo_strength) * pulse;

	ALBEDO = corona_color.rgb;
	ALPHA = clamp(a, 0.0, 1.0) * corona_color.a;
}
