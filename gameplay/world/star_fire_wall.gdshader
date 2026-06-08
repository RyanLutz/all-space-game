shader_type spatial;
// Vertical wall of fire standing at a star's exclusion radius. A domain-warped,
// dual-octave scrolling noise field eroded by a vertical gradient produces
// rising flame tongues with a white-hot base. `intensity` is driven from Star.gd
// by player proximity: faint/invisible far away, igniting as a ship nears the
// boundary. Visual only — never collides. See system-solar_system.md §6.3.
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform vec3 color_hot  : source_color = vec3(1.0, 0.85, 0.30);
uniform vec3 color_cool : source_color = vec3(0.9, 0.20, 0.05);
uniform vec3 color_core : source_color = vec3(1.0, 0.95, 0.80);
uniform float scroll_speed : hint_range(0.0, 4.0) = 0.6;
uniform float noise_scale  : hint_range(0.5, 8.0) = 2.0;
uniform float warp_amount  : hint_range(0.0, 0.5) = 0.15;
uniform float intensity    : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float t = TIME * scroll_speed;

	// Domain warp: offset the sample horizontally by a slow low-freq noise so the
	// flame tongues lick sideways instead of scrolling in straight columns.
	vec2 wuv = vec2(UV.x * noise_scale * 0.5, UV.y * noise_scale * 0.5 - t * 0.5);
	float warp = texture(noise_tex, wuv).r - 0.5;

	// Two octaves scrolled upward at different rates for a layered, less-repetitive flame.
	vec2 uv = vec2(UV.x * noise_scale + warp * warp_amount, UV.y * noise_scale - t);
	float n1 = texture(noise_tex, uv).r;
	float n2 = texture(noise_tex, uv * 0.5 + vec2(0.3, -t * 0.5)).r;
	float n = n1 * 0.65 + n2 * 0.35;

	// Vertical gradient: hottest at the base, eroded toward the top so the flames
	// break into tongues instead of a solid band.
	float vgrad = 1.0 - UV.y;
	float flame = smoothstep(0.20, 0.85, n * (vgrad + 0.15));

	vec3 col = mix(color_cool, color_hot, flame);

	// White-hot core: brightest flame near the base reads as the heart of the fire.
	float base = smoothstep(0.0, 0.35, vgrad);
	float core = base * smoothstep(0.55, 1.0, flame);
	col += color_core * core * 0.6;

	// Subtle flicker so the wall breathes even when fully ignited.
	float flick = 0.85 + 0.15 * texture(noise_tex, vec2(UV.x * 3.0, t * 0.7)).r;

	ALBEDO = col;
	ALPHA = clamp(flame * intensity * flick, 0.0, 1.0);
}
