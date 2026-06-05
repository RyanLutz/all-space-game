shader_type spatial;
// Procedural gas giant. Latitude banding warped by domain noise so the bands are
// wavy and turbulent, animated with differential rotation (bands at different
// latitudes drift at different speeds). A seeded "great spot" storm slowly drifts
// and swirls. Lit by a single star via `sun_direction` with limb darkening.
// Backdrop body (visual Layer 2); ALPHA = 1 to composite into the celestial
// SubViewport. See docs/spec/system-solar_system/system-solar_system.md §3.
render_mode unshaded, cull_back, depth_draw_opaque, blend_mix, shadows_disabled, fog_disabled;

#include "res://gameplay/world/planet_noise.gdshaderinc"

uniform float seed = 0.0;
uniform float noise_scale = 2.0;

uniform vec3 band_color_a : source_color = vec3(0.82, 0.68, 0.48);
uniform vec3 band_color_b : source_color = vec3(0.55, 0.40, 0.27);
uniform vec3 band_color_c : source_color = vec3(0.95, 0.90, 0.80);
uniform float band_count = 9.0;
uniform float band_turbulence : hint_range(0.0, 1.0) = 0.35;
uniform float flow_speed = 0.012;

uniform vec3 storm_color : source_color = vec3(0.90, 0.50, 0.38);
uniform float storm_strength : hint_range(0.0, 2.0) = 1.0;

uniform vec3 sun_direction = vec3(0.0, 0.0, 1.0);
uniform vec3 sun_color : source_color = vec3(1.0, 0.96, 0.9);
uniform float ambient : hint_range(0.0, 0.5) = 0.05;

varying vec3 v_obj;
varying vec3 v_wnormal;
varying vec3 v_wpos;

void vertex() {
	v_obj = normalize(VERTEX);
	v_wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 dir = normalize(v_obj);
	float lat = dir.y;                 // -1 .. 1
	float lon = atan(dir.z, dir.x);    // -PI .. PI
	float t = TIME * flow_speed;

	// Differential rotation: spin the sample frame faster near the equator.
	vec3 sp = dir * noise_scale + vec3(seed);
	float spin = t * (1.0 + 0.7 * (1.0 - abs(lat)));
	float cs = cos(spin);
	float sn = sin(spin);
	vec3 sp_anim = vec3(cs * sp.x - sn * sp.z, sp.y, sn * sp.x + cs * sp.z);

	// Wavy bands: warp the latitude with turbulence, then slice into bands.
	float warp = fbm(sp_anim * 1.5, 5, 2.0, 0.5) * band_turbulence;
	float band_v = lat + warp;
	float bands = sin(band_v * band_count * 3.14159265) * 0.5 + 0.5;
	float detail = fbm(sp_anim * 4.0 + 11.0, 5, 2.0, 0.5) * 0.5 + 0.5;

	vec3 col = mix(band_color_a, band_color_b, bands);
	col = mix(col, band_color_c, smoothstep(0.6, 0.95, detail) * 0.5);

	// Great-spot storm: seeded oval vortex drifting in longitude.
	float storm_lat = -0.30 + 0.55 * fract(seed * 0.31 + 0.17);
	float storm_lon = 6.2831853 * fract(seed * 0.73 + 0.41) + t * 0.5;
	float dlon = atan(sin(lon - storm_lon), cos(lon - storm_lon));   // wrapped
	float dlat = (lat - storm_lat) * 2.2;
	float r = length(vec2(dlon * 0.6, dlat));
	float storm = smoothstep(0.5, 0.0, r) * storm_strength;
	float ang = atan(dlat, dlon);
	float swirl = fbm(vec3(cos(ang + r * 6.0), sin(ang + r * 6.0), r * 4.0) * 2.0
			+ vec3(seed), 4, 2.0, 0.5) * 0.5 + 0.5;
	col = mix(col, storm_color * (0.6 + 0.7 * swirl), storm);

	// ── Star lighting with limb darkening ──────────────────────────────────────
	vec3 N = normalize(v_wnormal);
	vec3 L = normalize(sun_direction);
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_wpos);
	float day = smoothstep(-0.1, 0.2, dot(N, L));
	float limb = pow(max(dot(N, V), 0.0), 0.45);

	ALBEDO = col * (day * sun_color + ambient) * limb;
	ALPHA = 1.0;
}
