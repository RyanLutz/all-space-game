shader_type spatial;
// Fullscreen background that displays the celestial SubViewport (over the system sky) behind all
// gameplay geometry. Its depth is pinned to the far plane and depth-tested, so
// opaque ships (which write depth) always stay on top. render_priority -1: after
// the galaxy stars (-2), before transparent gameplay effects (0). Premultiplied: the
// SubViewport already holds colour × alpha over a transparent background (Q2).
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, blend_premul_alpha;

uniform sampler2D backdrop : source_color, hint_default_black, filter_linear;
// System sky (system-locations.md §4.7), drawn under the celestial pass. Premultiplied too.
uniform sampler2D system_sky : source_color, hint_default_transparent, filter_linear;

void vertex() {
	vec4 clip = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	// Far plane: reverse Z (Forward+ / Mobile) = 0, standard Z (Compatibility) = w.
	clip.z = PROJECTION_MATRIX[2][2] > 0.0 ? 0.0 : clip.w;
	POSITION = clip;
}

void fragment() {
	vec4 top = texture(backdrop, SCREEN_UV);
	vec4 under = texture(system_sky, SCREEN_UV);
	ALBEDO = top.rgb + under.rgb * (1.0 - top.a);
	ALPHA = top.a + under.a * (1.0 - top.a);
}
