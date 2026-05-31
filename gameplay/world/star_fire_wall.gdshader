shader_type spatial;
// Vertical wall of fire standing at a star's exclusion radius. A scrolling
// noise field eroded by a vertical gradient produces rising flame tongues.
// `intensity` is driven from Star.gd by player proximity: faint/invisible far
// away, igniting as a ship nears the boundary. Visual only — never collides.
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec3 color_hot  : source_color = vec3(1.0, 0.85, 0.30);
uniform vec3 color_cool : source_color = vec3(0.9, 0.20, 0.05);
uniform float scroll_speed : hint_range(0.0, 4.0) = 0.6;
uniform float noise_scale  : hint_range(0.5, 8.0) = 2.0;
uniform float intensity    : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	// Scroll the noise upward over time; sample twice at different rates for
	// a layered, less-repetitive flame.
	vec2 uv = vec2(UV.x * noise_scale, UV.y * noise_scale - TIME * scroll_speed);
	float n1 = texture(noise_tex, uv).r;
	float n2 = texture(noise_tex, uv * 0.5 + vec2(0.3, -TIME * scroll_speed * 0.5)).r;
	float n = (n1 * 0.65 + n2 * 0.35);

	// Vertical gradient: hottest at the base, eroded toward the top so the
	// flames break into tongues instead of a solid band.
	float vgrad = 1.0 - UV.y;
	float flame = smoothstep(0.25, 0.85, n * (vgrad + 0.15));

	vec3 col = mix(color_cool, color_hot, flame);
	ALBEDO = col;
	ALPHA = clamp(flame * intensity, 0.0, 1.0);
}
