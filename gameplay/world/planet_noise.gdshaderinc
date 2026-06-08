// Shared 3D gradient (Perlin-style) noise + FBM for the planet shaders.
// Sampled in object space on the unit sphere so detail is seamless with no UV
// seams. Included by planet_surface, planet_gas_giant. No shader_type here.

vec3 _hash33(vec3 p) {
	p = vec3(dot(p, vec3(127.1, 311.7, 74.7)),
			 dot(p, vec3(269.5, 183.3, 246.1)),
			 dot(p, vec3(113.5, 271.9, 124.6)));
	return -1.0 + 2.0 * fract(sin(p) * 43758.5453123);
}

// Gradient noise in [-1, 1].
float gnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(dot(_hash33(i + vec3(0.0, 0.0, 0.0)), f - vec3(0.0, 0.0, 0.0)),
					   dot(_hash33(i + vec3(1.0, 0.0, 0.0)), f - vec3(1.0, 0.0, 0.0)), u.x),
				   mix(dot(_hash33(i + vec3(0.0, 1.0, 0.0)), f - vec3(0.0, 1.0, 0.0)),
					   dot(_hash33(i + vec3(1.0, 1.0, 0.0)), f - vec3(1.0, 1.0, 0.0)), u.x), u.y),
			   mix(mix(dot(_hash33(i + vec3(0.0, 0.0, 1.0)), f - vec3(0.0, 0.0, 1.0)),
					   dot(_hash33(i + vec3(1.0, 0.0, 1.0)), f - vec3(1.0, 0.0, 1.0)), u.x),
				   mix(dot(_hash33(i + vec3(0.0, 1.0, 1.0)), f - vec3(0.0, 1.0, 1.0)),
					   dot(_hash33(i + vec3(1.0, 1.0, 1.0)), f - vec3(1.0, 1.0, 1.0)), u.x), u.y), u.z);
}

// Fractal Brownian motion. Returns roughly [-1, 1]. `octaves` capped at 8.
float fbm(vec3 p, int octaves, float lacunarity, float gain) {
	float sum = 0.0;
	float amp = 0.5;
	float freq = 1.0;
	for (int i = 0; i < 8; i++) {
		if (i >= octaves) { break; }
		sum += amp * gnoise(p * freq);
		freq *= lacunarity;
		amp *= gain;
	}
	return sum;
}

// Ridged variant — sharp crests, good for mountains and lava cracks.
float ridged(vec3 p, int octaves, float lacunarity, float gain) {
	float sum = 0.0;
	float amp = 0.5;
	float freq = 1.0;
	for (int i = 0; i < 8; i++) {
		if (i >= octaves) { break; }
		float n = 1.0 - abs(gnoise(p * freq));
		sum += amp * n * n;
		freq *= lacunarity;
		amp *= gain;
	}
	return sum;
}
