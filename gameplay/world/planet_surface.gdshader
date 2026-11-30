shader_type spatial;
// Rocky / terrestrial / ice / barren / molten planet. Reads the textures baked once by
// planet_surface_bake.gdshader (colour + specular, object-space normal + emissive) and
// shades them (planet_shading.gdshaderinc). Backdrop body (visual Layer 2); ALPHA = 1 so
// the body composites into the celestial SubViewport. system-solar_system.md §3.
render_mode unshaded, cull_back, depth_draw_opaque, blend_mix, shadows_disabled, fog_disabled;

#include "res://gameplay/world/planet_shading.gdshaderinc"

uniform sampler2D colour_tex : source_color, filter_linear, repeat_enable, hint_default_white;
uniform sampler2D detail_tex : filter_linear, repeat_enable, hint_default_black;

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
	vec2 uv = vec2(fract(atan(dir.z, dir.x) / 6.2831853 + 0.5), acos(clamp(dir.y, -1.0, 1.0)) / 3.14159265);
	vec4 c = texture(colour_tex, uv);
	vec4 d = texture(detail_tex, uv);
	vec3 n_obj = d.rgb * 2.0 - 1.0;
	vec3 D = normalize((MODEL_MATRIX * vec4(n_obj, 0.0)).xyz);
	vec3 V = normalize(CAMERA_POSITION_WORLD - v_wpos);
	ALBEDO = shade_planet(c.rgb, c.a, normalize(v_wnormal), D, d.a, V);
	ALPHA = 1.0;
}
