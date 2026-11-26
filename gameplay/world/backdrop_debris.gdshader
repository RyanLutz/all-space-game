shader_type spatial;
// Asteroid backdrop (system-locations.md §4.5): rocks of a MultiMesh below the play plane,
// lit by the star lights. Each rock wraps on XZ into a square of side wrap_size centred on
// the camera, so the field never runs out while its layer root lags the camera (parallax).
render_mode world_vertex_coords, cull_back, depth_draw_always, shadows_disabled, fog_disabled;

uniform vec3 albedo : source_color = vec3(0.35, 0.33, 0.31);
uniform float wrap_size = 30000.0;

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;   // MultiMesh: includes the instance transform
	vec2 d = origin.xz - CAMERA_POSITION_WORLD.xz;
	vec2 w = mod(d + 0.5 * wrap_size, wrap_size) - 0.5 * wrap_size;
	VERTEX.xz += w - d;
}

void fragment() {
	ALBEDO = albedo;
	ROUGHNESS = 0.95;
	ALPHA = 1.0;   // the celestial SubViewport composite reads alpha (system-solar_system.md §3)
}
