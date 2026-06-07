shader_type spatial;
render_mode unshaded, blend_add, cull_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.9, 0.7, 0.8);
uniform float glow_softness : hint_range(0.01, 1.0) = 0.3;

void fragment() {
    vec2 uv = UV - 0.5;
    float dist = length(uv);
    float glow = smoothstep(0.5, 0.5 - glow_softness, dist);
    ALBEDO = color.rgb;
    ALPHA = color.a * glow;
}
