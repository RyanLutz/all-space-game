shader_type spatial;
// Asteroid backdrop (system-locations.md §4.5): rocks of a MultiMesh below the play plane,
// lit by the star lights. Each rock wraps on XZ into a square of side wrap_size centred on
// the camera, so the field never runs out while its layer root lags the camera (parallax).
// Space dust uses the same shader: self-lit triangles that tumble (tumble_speed > 0), so they
// shrink to an edge and flash face-on (glint_power): a sparkle.
render_mode world_vertex_coords, cull_disabled, depth_draw_always, shadows_disabled, fog_disabled;

uniform vec3 albedo : source_color = vec3(0.35, 0.33, 0.31);
uniform float wrap_size = 30000.0;
uniform vec3 emission : source_color = vec3(0.0);   // space dust: self-lit specks
uniform float tumble_speed = 0.0;   // rad/s; 0 = no tumble (rocks)
uniform float glint_power = 1.0;    // emission × |facing|^glint_power
uniform float pixel_size = 0.0;     // > 0: each instance spans this many screen pixels at any distance

float hash(float n) { return fract(sin(n) * 43758.5453); }

// Rodrigues rotation of v around unit axis k by angle a.
vec3 rotate(vec3 v, vec3 k, float a) {
	return v * cos(a) + cross(k, v) * sin(a) + k * dot(k, v) * (1.0 - cos(a));
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;   // MultiMesh: includes the instance transform
	vec2 d = origin.xz - CAMERA_POSITION_WORLD.xz;
	vec2 w = mod(d + 0.5 * wrap_size, wrap_size) - 0.5 * wrap_size;
	vec3 shift = vec3(w.x - d.x, 0.0, w.y - d.y);
	vec3 off = VERTEX - origin;
	if (pixel_size > 0.0) {
		// Unit mesh offset × world size of pixel_size px at this depth (perspective).
		float depth = -(VIEW_MATRIX * vec4(origin + shift, 1.0)).z;
		float world_px = 2.0 * depth / (PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y);
		off = off / length(MODEL_MATRIX[0].xyz) * 0.5 * pixel_size * world_px;
	}
	if (tumble_speed > 0.0) {
		float id = float(INSTANCE_ID);
		vec3 axis = normalize(vec3(hash(id + 1.0), hash(id + 2.0), hash(id + 3.0)) - 0.5 + 0.001);
		float a = TIME * tumble_speed * (0.5 + hash(id + 4.0)) + hash(id + 5.0) * TAU;
		off = rotate(off, axis, a);
		NORMAL = rotate(NORMAL, axis, a);
	}
	VERTEX = origin + shift + off;
}

void fragment() {
	ALBEDO = albedo;
	ROUGHNESS = 0.95;
	EMISSION = emission * pow(abs(dot(NORMAL, VIEW)), glint_power);
	ALPHA = 1.0;   // the celestial SubViewport composite reads alpha (system-solar_system.md §3)
}
