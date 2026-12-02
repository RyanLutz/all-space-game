shader_type spatial;
// Rocky / terrestrial / ice / barren / molten planet. Reads the textures baked once by
// planet_surface_bake.gdshader (colour + specular, object-space normal + emissive) and
// shades them (planet_shading.gdshaderinc). Backdrop body (visual Layer 2); ALPHA = 1 so
// the body composites into the celestial SubViewport. system-solar_system.md §3.
render_mode unshaded, cull_back, depth_draw_always, blend_mix, shadows_disabled, fog_disabled;

#include "res://gameplay/world/planet_shading.gdshaderinc"
#include "res://gameplay/world/planet_noise.gdshaderinc"

uniform sampler2D colour_tex : source_color, filter_linear, repeat_enable, hint_default_white;
uniform sampler2D detail_tex : filter_linear, repeat_enable, hint_default_black;
// Close-range detail (system-solar_system.md §3.2a): fades in near the surface only.
uniform float close_seed = 0.0;
uniform float close_detail_scale = 260.0;
uniform float close_detail_strength = 0.35;
uniform float close_bump_strength = 0.6;
uniform float close_fade_start = 0.15;
uniform float close_fade_end = 0.6;
uniform float close_warp = 2.0;   // lookup warp, in bake texels

varying vec3 v_obj;
varying vec3 v_wnormal;
varying vec3 v_wpos;
varying float v_rad;

void vertex() {
	v_obj = normalize(VERTEX);
	v_rad = length(VERTEX);
	v_wnormal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 dir = normalize(v_obj);
	float radius = length(MODEL_MATRIX[0].xyz) * v_rad;
	float fade = 1.0 - smoothstep(close_fade_start, close_fade_end, length(CAMERA_POSITION_WORLD - v_wpos) / max(radius, 0.001));
	vec3 sdir = dir;
	if (fade > 0.001) {
		// Domain warp of the lookup (close_warp texels): bake texel edges become fractal coasts.
		float texel = 6.2831853 / float(textureSize(colour_tex, 0).x);
		vec3 q = dir * close_detail_scale * 0.25 + vec3(close_seed);
		vec3 w = vec3(fbm(q + vec3(1.7), 4, 2.0, 0.5), fbm(q + vec3(5.3), 4, 2.0, 0.5), fbm(q + vec3(9.1), 4, 2.0, 0.5));
		sdir = normalize(dir + w * close_warp * texel * fade);
	}
	vec2 uv = vec2(fract(atan(sdir.z, sdir.x) / 6.2831853 + 0.5), acos(clamp(sdir.y, -1.0, 1.0)) / 3.14159265);
	vec4 c = texture(colour_tex, uv);
	vec4 d = texture(detail_tex, uv);
	vec3 n_obj = d.rgb * 2.0 - 1.0;
	vec3 D = normalize((MODEL_MATRIX * vec4(n_obj, 0.0)).xyz);
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_wpos);
	vec3 S = normalize(v_wnormal);
	if (fade > 0.001) {
		float land = 1.0 - smoothstep(0.05, 0.3, c.a);
		float h = fbm(dir * close_detail_scale + vec3(close_seed), 6, 2.0, 0.5);
		c.rgb *= 1.0 + close_detail_strength * h * fade * land;
		// Bump from screen-space derivatives (Mikkelsen): world-space gradient of h.
		vec3 dpdx = dFdx(v_wpos);
		vec3 dpdy = dFdy(v_wpos);
		vec3 r1 = cross(dpdy, S);
		vec3 r2 = cross(S, dpdx);
		float det = dot(dpdx, r1);
		vec3 grad = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
		vec3 nb = normalize(abs(det) * S - grad * close_bump_strength * radius * 0.002);
		D = normalize(D + (nb - S) * 2.0 * fade * land);
	}
	ALBEDO = shade_planet(c.rgb, c.a, S, D, d.a, V);
	ALPHA = 1.0;
}
