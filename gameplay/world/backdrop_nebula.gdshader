shader_type spatial;
// System nebula (system-locations.md §4.5): a soft noise cloud on a camera-facing quad on the
// sky sphere, backdrop pass (Layer 2). Static; colour and noise offset per system.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 nebula_color : source_color = vec4(0.5, 0.3, 0.8, 0.5);
uniform sampler2D noise_tex : repeat_enable, filter_linear, hint_default_white;
uniform vec2 noise_offset = vec2(0.0);

void fragment() {
	vec2 p = UV - vec2(0.5);
	float edge = clamp(1.0 - length(p) * 2.0, 0.0, 1.0);
	float n1 = texture(noise_tex, UV * 0.9 + noise_offset).r;
	float n2 = texture(noise_tex, UV * 2.3 - noise_offset * 1.7).r;
	float cloud = smoothstep(0.35, 0.85, n1 * 0.7 + n2 * 0.3);
	float a = cloud * edge * edge * nebula_color.a;
	ALBEDO = nebula_color.rgb * (0.7 + 0.6 * n2);
	ALPHA = clamp(a, 0.0, 1.0);
}
