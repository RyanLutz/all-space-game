shader_type spatial;
// Gas giant. Reads the textures baked once by planet_gas_giant_bake.gdshader (bands +
// storm, band normal) with differential rotation: each latitude scrolls in longitude at its
// own speed, and the normal is turned back by the same angle so relief stays on its band.
// Shaded by planet_shading.gdshaderinc, plus limb darkening. Backdrop body (visual Layer 2);
// ALPHA = 1 to composite into the celestial SubViewport. system-solar_system.md §3.
render_mode unshaded, cull_back, depth_draw_always, blend_mix, shadows_disabled, fog_disabled;

#include "res://gameplay/world/planet_shading.gdshaderinc"

uniform sampler2D band_tex : source_color, filter_linear, repeat_enable;
uniform sampler2D detail_tex : filter_linear, repeat_enable;
uniform float flow_speed = 0.012;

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
	vec3 n = texture(detail_tex, uv).rgb * 2.0 - 1.0;
	// The texel is the direction turned by +spin about Y: turn its normal back by -spin.
	float cs = cos(spin);
	float sn = sin(spin);
	n = vec3(cs * n.x + sn * n.z, n.y, -sn * n.x + cs * n.z);
	vec3 D = normalize((MODEL_MATRIX * vec4(n, 0.0)).xyz);
	vec3 S = normalize(v_wnormal);
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_wpos);
	float limb = pow(max(dot(S, V), 0.0), 0.45);
	ALBEDO = shade_planet(col, 0.0, S, D, 0.0, V) * limb;
	ALPHA = 1.0;
}
