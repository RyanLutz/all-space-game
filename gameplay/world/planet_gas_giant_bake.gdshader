shader_type canvas_item;
// One-time bake of a gas giant into equirectangular textures (system-solar_system.md §3.1).
// u = longitude (-PI..PI), v = latitude (north pole at v = 0). Planet.gd renders each pass once
// into a SubViewport; planet_gas_giant.gdshader samples them every frame.
//   bake_pass 0: RGB band colours + storm, A unused (1)
//   bake_pass 1: RGB object-space normal from the band field (n * 0.5 + 0.5), A unused (1)
render_mode blend_disabled;

#include "res://gameplay/world/planet_noise.gdshaderinc"

uniform int bake_pass = 0;
uniform float seed = 0.0;
uniform float noise_scale = 2.0;
uniform float relief_strength = 0.25;
uniform float texel_angle = 0.006;
uniform vec3 band_color_a : source_color = vec3(0.82, 0.68, 0.48);
uniform vec3 band_color_b : source_color = vec3(0.55, 0.40, 0.27);
uniform vec3 band_color_c : source_color = vec3(0.95, 0.90, 0.80);
uniform float band_count = 9.0;
uniform float band_turbulence : hint_range(0.0, 1.0) = 0.35;
uniform vec3 storm_color : source_color = vec3(0.90, 0.50, 0.38);
uniform float storm_strength : hint_range(0.0, 2.0) = 1.0;

// x = band value, y = detail value (both 0..1).
vec2 band_field(vec3 dir) {
	vec3 sp = dir * noise_scale + vec3(seed);
	float warp = fbm(sp * 1.5, 6, 2.0, 0.5) * band_turbulence;
	float bands = sin((dir.y + warp) * band_count * 3.14159265) * 0.5 + 0.5;
	float detail = fbm(sp * 4.0 + 11.0, 6, 2.0, 0.5) * 0.5 + 0.5;
	return vec2(bands, detail);
}

float band_height(vec3 dir) {
	vec2 b = band_field(dir);
	return b.x * 0.6 + b.y * 0.4;
}

vec4 colour_pass(vec3 dir, float lon) {
	vec2 b = band_field(dir);
	vec3 col = mix(band_color_a, band_color_b, b.x);
	col = mix(col, band_color_c, smoothstep(0.6, 0.95, b.y) * 0.5);

	// Great-spot storm (rides with the band rotation).
	float lat = dir.y;
	float storm_lat = -0.30 + 0.55 * fract(seed * 0.31 + 0.17);
	float storm_lon = 6.2831853 * fract(seed * 0.73 + 0.41);
	float dlon = atan(sin(lon - storm_lon), cos(lon - storm_lon));
	float dlat = (lat - storm_lat) * 2.2;
	float r = length(vec2(dlon * 0.6, dlat));
	float storm = smoothstep(0.5, 0.0, r) * storm_strength;
	if (storm > 0.0) {
		float ang = atan(dlat, dlon);
		float swirl = fbm(vec3(cos(ang + r * 6.0), sin(ang + r * 6.0), r * 4.0) * 2.0
				+ vec3(seed), 5, 2.0, 0.5) * 0.5 + 0.5;
		col = mix(col, storm_color * (0.6 + 0.7 * swirl), storm);
	}
	return vec4(col, 1.0);
}

void fragment() {
	float lon = (UV.x * 2.0 - 1.0) * 3.14159265;
	float lat_a = (0.5 - UV.y) * 3.14159265;
	vec3 dir = vec3(cos(lat_a) * cos(lon), sin(lat_a), cos(lat_a) * sin(lon));

	if (bake_pass == 1) {
		vec3 t1 = abs(dir.y) < 0.999 ? normalize(cross(vec3(0.0, 1.0, 0.0), dir)) : vec3(1.0, 0.0, 0.0);
		vec3 t2 = cross(dir, t1);
		float h0 = band_height(dir);
		float h1 = band_height(normalize(dir + t1 * texel_angle));
		float h2 = band_height(normalize(dir + t2 * texel_angle));
		vec3 grad = t1 * (h1 - h0) / texel_angle + t2 * (h2 - h0) / texel_angle;
		COLOR = vec4(normalize(dir - relief_strength * grad) * 0.5 + 0.5, 1.0);
	} else {
		COLOR = colour_pass(dir, lon);
	}
}
