shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// Flat grid for the station builder plan view. Lines are drawn in world space,
// one minor line per cell and a stronger line every `major_every` cells.

uniform float cell = 50.0;
uniform int major_every = 5;
uniform float line_px = 1.0;
uniform vec4 minor_color : source_color = vec4(1.0, 1.0, 1.0, 0.06);
uniform vec4 major_color : source_color = vec4(1.0, 1.0, 1.0, 0.14);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Share of the pixel covered by a line on a grid of the given period.
float line_cover(vec2 p, float period) {
	vec2 g = p / period;
	vec2 w = fwidth(g) * line_px;
	vec2 d = abs(fract(g - 0.5) - 0.5);
	vec2 a = 1.0 - smoothstep(vec2(0.0), w, d);
	return max(a.x, a.y);
}

void fragment() {
	vec2 p = world_pos.xz;
	float minor = line_cover(p, cell);
	float major = line_cover(p, cell * float(major_every));
	ALBEDO = mix(minor_color.rgb, major_color.rgb, major);
	ALPHA = max(minor * minor_color.a, major * major_color.a);
}
