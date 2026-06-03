shader_type spatial;
// Fullscreen background that displays the celestial SubViewport behind all
// gameplay geometry. Drawn first (low render_priority) with depth test/write
// disabled so any gameplay object on Layer 1 always composites on top.
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled, blend_mix;

uniform sampler2D backdrop : source_color, hint_default_black, filter_linear;

void fragment() {
	vec4 sample = texture(backdrop, SCREEN_UV);
	ALBEDO = sample.rgb;
	ALPHA = sample.a;
}
