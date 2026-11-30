// Planet shading model (system-solar_system.md §3.2), shared by planet_surface and
// planet_gas_giant. Reference: Sebastian Lague, Geographical Adventures, Terrain.shader.
// Lit by one star through `sun_direction` (render_mode unshaded). No shader_type here.

uniform vec3 sun_direction = vec3(0.0, 0.0, 1.0);   // world space, planet -> star
uniform vec3 sun_color : source_color = vec3(1.0, 0.96, 0.9);
uniform float normal_detail_weight = 1.25;
uniform float terminator_width = 0.25;
uniform float brightness_add = 0.0;
uniform float brightness_mul = 1.0;
uniform float contrast = 1.0;
uniform vec3 night_ambient : source_color = vec3(0.03, 0.035, 0.05);
uniform vec3 night_rim_color : source_color = vec3(0.04, 0.06, 0.12);
uniform vec3 emissive_color : source_color = vec3(1.0, 0.85, 0.5);
uniform float emissive_intensity = 1.0;
uniform bool emissive_on_day = false;   // lava glows by itself; city lights only at night
uniform float emissive_pulse_speed = 0.0;

// S: sphere normal (world), D: detail normal (world), V: surface -> camera (unit).
vec3 shade_planet(vec3 albedo, float spec, vec3 S, vec3 D, float emissive_mask, vec3 V) {
	vec3 L = normalize(sun_direction);
	vec3 N = normalize(S * 2.0 + D * normal_detail_weight);
	float t = smoothstep(-terminator_width, terminator_width, dot(S, L));
	float f = pow(max(dot(N, S), 0.0), 3.0);

	vec3 day = albedo * clamp(dot(N, L) + brightness_add, 0.0, 1.0) * brightness_mul * sun_color;
	if (spec > 0.0) {
		vec3 H = normalize(L + V);
		day += sun_color * pow(max(dot(N, H), 0.0), mix(8.0, 140.0, spec)) * spec * t;
	}
	day = mix(vec3(0.5), day, contrast);
	day *= mix(f, 1.0, 0.5);   // relief still shows with the sun straight above

	float grey = dot(albedo, vec3(0.299, 0.587, 0.114));
	vec3 night = (pow(grey, 0.67) * f + f * 0.3) * night_ambient;
	night += clamp(1.5 * pow(1.0 - max(dot(V, N), 0.0), 5.0), 0.0, 1.0) * night_rim_color;

	vec3 col = mix(night, day, t);
	float pulse = emissive_pulse_speed > 0.0 ? 1.0 + 0.3 * sin(TIME * emissive_pulse_speed) : 1.0;
	vec3 em = emissive_color * emissive_mask * emissive_intensity * pulse;
	return col + (emissive_on_day ? em : em * (1.0 - t));
}
