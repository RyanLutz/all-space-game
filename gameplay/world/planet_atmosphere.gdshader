shader_type spatial;
// Atmosphere shell — a sphere slightly larger than the planet. Per pixel, the view ray is
// intersected with the shell and the planet, and `steps` samples along the air segment add up
// density (exponential falloff with height) × sunlight. The path length goes to zero at the
// shell's outer silhouette, so the glow fades out with no hard edge; over the planet disc only
// the air in front of the surface adds (thin haze, thicker toward the limb). Day colour on the
// lit side, twilight colour near the terminator, a forward-scatter boost toward the star.
// Additive. Backdrop body (Layer 2). See docs/spec/system-solar_system/system-solar_system.md §3.3.
render_mode unshaded, cull_back, depth_draw_never, blend_add, shadows_disabled, fog_disabled;

uniform vec3 day_color : source_color = vec3(0.35, 0.6, 1.0);
uniform vec3 twilight_color : source_color = vec3(1.0, 0.45, 0.2);
uniform vec3 sun_direction = vec3(0.0, 0.0, 1.0);
uniform float density : hint_range(0.0, 4.0) = 1.0;
uniform float shell_radius = 630.0;      // object space
uniform float inner_ratio = 0.95;        // planet radius / shell radius
uniform float scale_height = 0.25;       // density falloff, fraction of the shell thickness
uniform float glow_scale = 0.15;         // overall brightness
uniform int steps = 8;

varying vec3 v_wpos;

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 C = MODEL_MATRIX[3].xyz;
	float rs = shell_radius * length(MODEL_MATRIX[0].xyz);
	float rp = rs * inner_ratio;
	vec3 ro = CAMERA_POSITION_WORLD - C;
	vec3 rd = normalize(v_wpos - CAMERA_POSITION_WORLD);
	vec3 L = normalize(sun_direction);

	float b = dot(ro, rd);
	float disc = b * b - (dot(ro, ro) - rs * rs);
	vec3 col = vec3(0.0);
	if (disc > 0.0) {
		float sq = sqrt(disc);
		float t0 = max(-b - sq, 0.0);
		float t1 = -b + sq;
		float dp = b * b - (dot(ro, ro) - rp * rp);
		if (dp > 0.0) {
			t1 = min(t1, -b - sqrt(dp));   // stop at the planet surface
		}
		float ds = max(t1 - t0, 0.0) / float(steps);
		for (int i = 0; i < steps; i++) {
			vec3 p = ro + rd * (t0 + (float(i) + 0.5) * ds);
			float r = length(p);
			float h01 = clamp((r - rp) / (rs - rp), 0.0, 1.0);
			float dens = exp(-h01 / scale_height);
			float mu = dot(p / r, L);
			float lit = smoothstep(-0.3, 0.3, mu);
			float twilight = exp(-mu * mu * 12.0);
			col += mix(day_color, twilight_color, twilight) * dens * (lit * 0.8 + twilight * 0.6) * ds;
		}
		float forward = pow(max(dot(rd, L), 0.0), 2.0);
		col *= (1.0 + forward * 0.5) * density * glow_scale / (rs - rp);
	}
	ALBEDO = col;
	ALPHA = clamp(max(col.r, max(col.g, col.b)), 0.0, 1.0);
}
