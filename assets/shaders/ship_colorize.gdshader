shader_type spatial;

// Vertex colour codes (system-ship.md §Faction colour scheme): each channel is on (> 0.5) or off.
// R = primary, G = secondary, R+G = glow, B = engine. Other codes fall back to primary.

uniform vec4 color_primary : source_color = vec4(0.3, 0.5, 0.7, 1.0);
uniform vec4 color_secondary : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform vec4 glow_color : source_color = vec4(1.0);
uniform float glow_strength = 2.0;
uniform vec4 engine_color : source_color = vec4(0.5, 0.75, 1.0, 1.0);
uniform float engine_strength = 4.0;

// Surface per slot: x roughness, y metallic, z clearcoat, w clearcoat roughness.
uniform vec4 surface_primary = vec4(0.5, 0.2, 0.0, 0.3);
uniform vec4 surface_secondary = vec4(0.5, 0.2, 0.0, 0.3);
// Rim per slot: x rim, y rim tint.
uniform vec2 rim_primary = vec2(0.0, 0.5);
uniform vec2 rim_secondary = vec2(0.0, 0.5);
// Baked detail (rivets, vents) per class, in the mesh UV (prototype, system-ship.md). Unset = flat.
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap_anisotropic;

void fragment() {
    vec3 k = step(vec3(0.5), COLOR.rgb);
    float glow = k.r * k.g * (1.0 - k.b);
    float engine = k.b * (1.0 - k.r) * (1.0 - k.g);
    float sec = k.g * (1.0 - k.r) * (1.0 - k.b);
    float prim = 1.0 - glow - engine - sec;

    ALBEDO = color_primary.rgb * prim + color_secondary.rgb * sec
           + glow_color.rgb * glow + engine_color.rgb * engine;

    vec4 surf = mix(surface_primary, surface_secondary, sec);
    vec2 rim = mix(rim_primary, rim_secondary, sec);
    ROUGHNESS = surf.x;
    METALLIC = surf.y;
    CLEARCOAT = surf.z;
    CLEARCOAT_ROUGHNESS = surf.w;
    RIM = rim.x;
    RIM_TINT = rim.y;

    NORMAL_MAP = texture(detail_normal, UV).rgb;

    EMISSION = glow_color.rgb * glow * glow_strength + engine_color.rgb * engine * engine_strength;
}
