shader_type canvas_item;
// One-time bake of a rocky / terrestrial / ice / barren / molten planet into
// equirectangular textures (system-solar_system.md §3.1). u = longitude (-PI..PI),
// v = latitude (north pole at v = 0). Planet.gd renders it once per pass into a SubViewport:
//   bake_pass 0: RGB albedo, A specular mask
//   bake_pass 1: RGB object-space normal (n * 0.5 + 0.5), A emissive mask (cities / lava)
render_mode blend_disabled;

#include "res://gameplay/world/planet_noise.gdshaderinc"

uniform int bake_pass = 0;
uniform int surface_mode = 0;          // 0 rocky/terrestrial, 1 ice, 2 molten
uniform float seed = 0.0;
uniform float noise_scale = 2.6;
uniform float relief_strength = 1.0;
uniform float texel_angle = 0.006;     // one texel in radians: finite-difference step

uniform vec3 color_low : source_color = vec3(0.30, 0.34, 0.18);
uniform vec3 color_high : source_color = vec3(0.52, 0.45, 0.34);
uniform vec3 color_accent : source_color = vec3(0.55, 0.50, 0.28);
uniform vec3 color_polar : source_color = vec3(0.92, 0.95, 1.00);

uniform bool has_water = false;
uniform float water_level : hint_range(0.0, 1.0) = 0.5;
uniform vec3 color_water_deep : source_color = vec3(0.02, 0.07, 0.22);
uniform vec3 color_water_shallow : source_color = vec3(0.05, 0.32, 0.52);
uniform float water_specular : hint_range(0.0, 1.0) = 0.9;

uniform float polar_extent : hint_range(0.0, 1.0) = 0.0;

uniform bool has_cities = false;
uniform float city_density : hint_range(0.0, 1.0) = 0.5;

uniform vec3 lava_color : source_color = vec3(1.0, 0.35, 0.05);
uniform vec3 rock_color : source_color = vec3(0.10, 0.07, 0.06);

float elevation(vec3 sp) {
	float elev = fbm(sp, 7, 2.0, 0.5) * 0.5 + 0.5;
	float ridge = ridged(sp * 2.0 + 7.3, 6, 2.0, 0.5);
	return mix(elev, elev * 0.55 + ridge * 0.45, 0.5);
}

// Height for normals: water and lava lows are flat.
float height(vec3 dir) {
	float e = elevation(dir * noise_scale + vec3(seed));
	if (surface_mode == 2 || has_water) {
		e = max(e, water_level);
	}
	return e;
}

vec3 dir_of(vec2 uv) {
	float lon = (uv.x * 2.0 - 1.0) * 3.14159265;
	float lat = (0.5 - uv.y) * 3.14159265;
	return vec3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon));
}

vec4 detail_pass(vec3 dir, vec3 sp) {
	// Normal from the height field: two tangent offsets of one texel.
	vec3 t1 = abs(dir.y) < 0.999 ? normalize(cross(vec3(0.0, 1.0, 0.0), dir)) : vec3(1.0, 0.0, 0.0);
	vec3 t2 = cross(dir, t1);
	float h0 = height(dir);
	float h1 = height(normalize(dir + t1 * texel_angle));
	float h2 = height(normalize(dir + t2 * texel_angle));
	vec3 grad = t1 * (h1 - h0) / texel_angle + t2 * (h2 - h0) / texel_angle;
	vec3 n = normalize(dir - relief_strength * grad);

	float emissive = 0.0;
	float elev = elevation(sp);
	if (surface_mode == 2) {
		float lava_mask = smoothstep(water_level + 0.06, water_level - 0.06, elev);
		float flow = fbm(sp * 3.0, 4, 2.0, 0.5) * 0.5 + 0.5;
		float cracks = ridged(sp * 5.0 + 3.0, 4, 2.0, 0.5);
		emissive = lava_mask * (0.4 + 0.6 * flow) + smoothstep(0.6, 1.0, cracks) * 0.4;
	} else if (has_cities && surface_mode == 0 && !(has_water && elev < water_level)) {
		float pop = smoothstep(0.45, 0.78, fbm(sp * 1.3 + 4.7, 4, 2.0, 0.5) * 0.5 + 0.5);
		float grid = fbm(sp * 16.0 + 31.0, 3, 2.0, 0.5) * 0.5 + 0.5;
		emissive = smoothstep(1.0 - city_density * 0.55, 1.0, grid) * pop;
	}
	return vec4(n * 0.5 + 0.5, clamp(emissive, 0.0, 1.0));
}

vec4 colour_pass(vec3 dir, vec3 sp) {
	float elev = elevation(sp);
	float biome = fbm(sp * 0.7 + 19.1, 5, 2.0, 0.5) * 0.5 + 0.5;
	float lat = abs(dir.y);
	vec3 albedo;
	float spec = 0.0;
	if (surface_mode == 2) {
		float lava_mask = smoothstep(water_level + 0.06, water_level - 0.06, elev);
		float flow = fbm(sp * 3.0, 4, 2.0, 0.5) * 0.5 + 0.5;
		albedo = mix(rock_color, lava_color * (0.5 + 1.0 * flow), lava_mask);
	} else {
		if (has_water && elev < water_level) {
			albedo = mix(color_water_deep, color_water_shallow, smoothstep(0.0, water_level, elev));
			spec = water_specular;
		} else {
			vec3 land = mix(color_low, color_high, smoothstep(water_level, 1.0, elev));
			albedo = mix(land, color_accent, biome * 0.6 * float(surface_mode == 0));
		}
		if (surface_mode == 1) {
			albedo = mix(albedo, color_polar, 0.45 + 0.4 * smoothstep(0.3, 0.7, biome));
			spec = max(spec, 0.45);
		}
		float cap = smoothstep(1.0 - polar_extent, 1.0 - polar_extent * 0.4, lat + (biome - 0.5) * 0.12);
		albedo = mix(albedo, color_polar, cap);
		spec = mix(spec, max(spec, 0.3), cap);
	}
	return vec4(albedo, spec);
}

void fragment() {
	vec3 dir = dir_of(UV);
	vec3 sp = dir * noise_scale + vec3(seed);
	COLOR = bake_pass == 1 ? detail_pass(dir, sp) : colour_pass(dir, sp);
}
