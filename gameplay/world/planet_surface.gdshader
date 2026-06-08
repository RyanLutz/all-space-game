shader_type spatial;
// Procedural planet surface for rocky / terrestrial / ice / molten worlds.
// Backdrop body (visual Layer 2), lit manually by a single star through the
// `sun_direction` uniform (render_mode unshaded). Object-space noise drives
// continents, oceans, biomes, and polar caps; the mesh spins so continents
// scroll through a world-fixed day/night terminator. Water and ice get a
// specular sun-glint; the night side of inhabited worlds lights up with
// clustered cities. ALPHA = 1 so the body composites into the celestial
// SubViewport (the Forward+ opaque pass would otherwise leave alpha 0).
// See docs/spec/system-solar_system/system-solar_system.md §3.
render_mode unshaded, cull_back, depth_draw_opaque, blend_mix, shadows_disabled, fog_disabled;

#include "res://gameplay/world/planet_noise.gdshaderinc"

// ── Mode ──────────────────────────────────────────────────────────────────────
uniform int surface_mode = 0;          // 0 rocky/terrestrial, 1 ice, 2 molten
uniform float seed = 0.0;              // per-planet noise offset
uniform float noise_scale = 2.6;

// ── Palette ─────────────────────────────────────────────────────────────────
uniform vec3 color_low : source_color = vec3(0.30, 0.34, 0.18);     // lowlands / vegetation
uniform vec3 color_high : source_color = vec3(0.52, 0.45, 0.34);    // highlands / rock
uniform vec3 color_accent : source_color = vec3(0.55, 0.50, 0.28);  // biome tint (desert/forest)
uniform vec3 color_polar : source_color = vec3(0.92, 0.95, 1.00);   // ice caps

// ── Water / liquid ─────────────────────────────────────────────────────────
uniform bool has_water = false;
uniform float water_level : hint_range(0.0, 1.0) = 0.5;
uniform vec3 color_water_deep : source_color = vec3(0.02, 0.07, 0.22);
uniform vec3 color_water_shallow : source_color = vec3(0.05, 0.32, 0.52);
uniform float water_specular : hint_range(0.0, 1.0) = 0.9;

// ── Polar caps ───────────────────────────────────────────────────────────────
uniform float polar_extent : hint_range(0.0, 1.0) = 0.0;  // 0 = none

// ── Night-side cities ────────────────────────────────────────────────────────
uniform bool has_cities = false;
uniform vec3 city_color : source_color = vec3(1.0, 0.85, 0.5);
uniform float city_intensity = 3.0;
uniform float city_density : hint_range(0.0, 1.0) = 0.5;

// ── Molten ───────────────────────────────────────────────────────────────────
uniform vec3 lava_color : source_color = vec3(1.0, 0.35, 0.05);
uniform vec3 rock_color : source_color = vec3(0.10, 0.07, 0.06);

// ── Lighting ─────────────────────────────────────────────────────────────────
uniform vec3 sun_direction = vec3(0.0, 0.0, 1.0);   // world-space, planet → star
uniform vec3 sun_color : source_color = vec3(1.0, 0.96, 0.9);
uniform float ambient : hint_range(0.0, 0.5) = 0.04;

varying vec3 v_obj;       // object-space surface direction (rides the spin)
varying vec3 v_wnormal;   // world-space normal (for the fixed terminator)
varying vec3 v_wpos;      // world position (for the view vector)

void vertex() {
	v_obj = normalize(VERTEX);
	v_wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 dir = normalize(v_obj);
	vec3 sp = dir * noise_scale + vec3(seed);

	// Elevation: FBM continents blended with ridged mountains.
	float elev = fbm(sp, 6, 2.0, 0.5) * 0.5 + 0.5;
	float ridge = ridged(sp * 2.0 + 7.3, 5, 2.0, 0.5);
	elev = mix(elev, elev * 0.55 + ridge * 0.45, 0.5);

	float biome = fbm(sp * 0.7 + 19.1, 4, 2.0, 0.5) * 0.5 + 0.5;
	float lat = abs(dir.y);   // 0 at equator, 1 at the poles

	vec3 albedo;
	float spec = 0.0;
	vec3 emissive = vec3(0.0);

	if (surface_mode == 2) {
		// Molten — lava in the lows (glows on its own), dark basalt on the highs.
		float lava_mask = smoothstep(water_level + 0.06, water_level - 0.06, elev);
		float flow = fbm(sp * 3.0 + vec3(TIME * 0.03), 4, 2.0, 0.5) * 0.5 + 0.5;
		float cracks = ridged(sp * 5.0 + 3.0, 4, 2.0, 0.5);
		vec3 lava = lava_color * (0.5 + 1.0 * flow);
		albedo = mix(rock_color, lava, lava_mask);
		// Glowing cracks across the rock too.
		emissive = lava * (lava_mask * (0.7 + 0.6 * flow) + smoothstep(0.6, 1.0, cracks) * 0.5);
	} else {
		bool water = has_water && elev < water_level;
		if (water) {
			float shallow = smoothstep(0.0, water_level, elev);
			albedo = mix(color_water_deep, color_water_shallow, shallow);
			spec = water_specular;
		} else {
			float land_t = smoothstep(water_level, 1.0, elev);
			vec3 land = mix(color_low, color_high, land_t);
			land = mix(land, color_accent, biome * 0.6 * float(surface_mode == 0));
			albedo = land;
		}
		// Ice worlds: push toward white with a frozen sheen.
		if (surface_mode == 1) {
			float ice = smoothstep(0.3, 0.7, biome);
			albedo = mix(albedo, color_polar, 0.45 + 0.4 * ice);
			spec = max(spec, 0.45);
		}
		// Polar caps — noisy edge so they don't read as a clean band.
		float cap = smoothstep(1.0 - polar_extent, 1.0 - polar_extent * 0.4,
				lat + (biome - 0.5) * 0.12);
		albedo = mix(albedo, color_polar, cap);
		spec = mix(spec, max(spec, 0.3), cap);
	}

	// ── Star lighting (single light, manual) ───────────────────────────────────
	vec3 N = normalize(v_wnormal);
	vec3 L = normalize(sun_direction);
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_wpos);
	float ndl = dot(N, L);
	float day = smoothstep(-0.08, 0.18, ndl);   // soft terminator

	float spec_term = 0.0;
	if (spec > 0.0) {
		vec3 H = normalize(L + V);
		float shininess = mix(8.0, 140.0, spec);
		spec_term = pow(max(dot(N, H), 0.0), shininess) * spec * day;
	}

	vec3 lit = albedo * (day * sun_color + ambient) + sun_color * spec_term;

	// ── Night-side cities — clustered, land only, dark side only ───────────────
	if (has_cities && surface_mode == 0) {
		bool land = !(has_water && elev < water_level);
		if (land) {
			float pop = smoothstep(0.45, 0.78, fbm(sp * 1.3 + 4.7, 4, 2.0, 0.5) * 0.5 + 0.5);
			float grid = fbm(sp * 16.0 + 31.0, 3, 2.0, 0.5) * 0.5 + 0.5;
			float lights = smoothstep(1.0 - city_density * 0.55, 1.0, grid) * pop;
			emissive += city_color * lights * city_intensity * (1.0 - day);
		}
	}

	ALBEDO = lit + emissive;
	ALPHA = 1.0;
}
