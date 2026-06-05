shader_type spatial;
// Atmosphere shell — a sphere slightly larger than the planet. A fresnel limb
// glow fades from a bright rim to a transparent centre (the planet shows
// through). Brightest on the day hemisphere, warming to a sunset tone near the
// terminator, with a forward-scatter crescent where the line of sight points
// toward the star. Additive so it reads as glowing air. Backdrop body (Layer 2);
// ALPHA carries into the celestial SubViewport composite.
// See docs/spec/system-solar_system/system-solar_system.md §3.
render_mode unshaded, cull_back, depth_draw_never, blend_add, shadows_disabled, fog_disabled;

uniform vec3 day_color : source_color = vec3(0.35, 0.6, 1.0);
uniform vec3 twilight_color : source_color = vec3(1.0, 0.45, 0.2);
uniform vec3 sun_direction = vec3(0.0, 0.0, 1.0);
uniform float density : hint_range(0.0, 4.0) = 1.0;
uniform float rim_power : hint_range(0.5, 8.0) = 3.0;

varying vec3 v_wnormal;
varying vec3 v_wpos;

void vertex() {
	v_wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 N = normalize(v_wnormal);
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_wpos);
	vec3 L = normalize(sun_direction);

	float fres = pow(1.0 - max(dot(N, V), 0.0), rim_power);
	float ndl = dot(N, L);
	float day = smoothstep(-0.25, 0.35, ndl);
	float twilight = exp(-ndl * ndl * 12.0);            // peaks at the terminator
	float forward = pow(max(dot(V, -L), 0.0), 2.0);     // crescent toward the star

	vec3 col = mix(day_color, twilight_color, twilight);
	float intensity = fres * (day * 0.8 + twilight * 0.6 + forward * 0.5) * density;

	ALBEDO = col * intensity;
	ALPHA = clamp(intensity, 0.0, 1.0);
}
