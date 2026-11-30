shader_type spatial;
// Gas giant. Band colours are baked once into `band_tex` (planet_gas_giant_bake.gdshader,
// equirectangular); here only a texture sample per pixel. Differential rotation: each
// latitude scrolls in longitude at its own speed. Lit by a single star via `sun_direction`
// with limb darkening. Backdrop body (visual Layer 2); ALPHA = 1 to composite into the
// celestial SubViewport. See docs/spec/system-solar_system/system-solar_system.md §3.
render_mode unshaded, cull_back, depth_draw_opaque, blend_mix, shadows_disabled, fog_disabled;

uniform sampler2D band_tex : source_color, filter_linear, repeat_enable;
uniform float flow_speed = 0.012;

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
	float lat = clamp(dir.y, -1.0, 1.0);
	float lon = atan(dir.z, dir.x);
	float spin = TIME * flow_speed * (1.0 + 0.7 * (1.0 - abs(lat)));
	vec2 uv = vec2(fract((lon + spin) / 6.2831853 + 0.5), acos(lat) / 3.14159265);
	vec3 col = texture(band_tex, uv).rgb;

	// ── Star lighting with limb darkening ──────────────────────────────────────
	vec3 N = normalize(v_wnormal);
	vec3 L = normalize(sun_direction);
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_wpos);
	float day = smoothstep(-0.1, 0.2, dot(N, L));
	float limb = pow(max(dot(N, V), 0.0), 0.45);

	ALBEDO = col * (day * sun_color + ambient) * limb;
	ALPHA = 1.0;
}
