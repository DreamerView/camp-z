shader_type sky;

uniform float night : hint_range(0.0, 1.0) = 0.0;

float hash_cell(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float cloud_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	return mix(mix(hash_cell(cell), hash_cell(cell + vec2(1.0, 0.0)), t.x),
		mix(hash_cell(cell + vec2(0.0, 1.0)), hash_cell(cell + vec2(1.0, 1.0)), t.x), t.y);
}

void sky() {
	float height = max(0.0, EYEDIR.y);
	float horizon_fade = pow(height, 0.46);
	vec3 horizon = mix(vec3(0.73, 0.92, 0.94), vec3(0.24, 0.28, 0.48), night);
	vec3 zenith = mix(vec3(0.24, 0.62, 0.87), vec3(0.064, 0.088, 0.22), night);
	COLOR = mix(horizon, zenith, horizon_fade);
	if (!AT_CUBEMAP_PASS && height > 0.015) {
		vec2 layer = EYEDIR.xz / (0.21 + height) * vec2(1.55, 2.55);
		float bank = 0.77 * cloud_noise(layer + vec2(6.51, 3.87))
			+ 0.23 * cloud_noise(layer * 2.35);
		float edge = smoothstep(0.53, 0.66, bank);
		float clouds = edge * smoothstep(0.015, 0.095, height) * (1.0 - smoothstep(0.52, 0.71, height));
		vec3 cloud_lit = mix(vec3(1.0, 0.96, 0.84), vec3(0.38, 0.41, 0.58), night);
		vec3 cloud_shade = mix(vec3(0.76, 0.87, 0.95), vec3(0.23, 0.28, 0.45), night);
		COLOR = mix(COLOR, mix(cloud_shade, cloud_lit, smoothstep(0.59, 0.78, bank)), clouds);
	}
}
