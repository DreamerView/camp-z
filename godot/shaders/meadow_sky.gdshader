shader_type sky;

uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform int season = 0;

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
	vec3 horizon = mix(vec3(0.76, 0.78, 0.72), vec3(0.17, 0.19, 0.29), night);
	vec3 zenith = mix(vec3(0.44, 0.55, 0.64), vec3(0.04, 0.055, 0.12), night);
	COLOR = mix(horizon, zenith, horizon_fade);
	if (!AT_CUBEMAP_PASS && height > 0.015) {
		vec2 layer = EYEDIR.xz / (0.21 + height) * vec2(1.55, 2.55);
		float bank = 0.77 * cloud_noise(layer + vec2(6.51, 3.87))
			+ 0.23 * cloud_noise(layer * 2.35);
		float edge = smoothstep(0.42, 0.66, bank);
		float clouds = edge * smoothstep(0.015, 0.095, height) * (1.0 - smoothstep(0.52, 0.71, height));
		vec3 cloud_lit = mix(vec3(0.92, 0.9, 0.84), vec3(0.26, 0.28, 0.4), night);
		vec3 cloud_shade = mix(vec3(0.62, 0.66, 0.66), vec3(0.15, 0.18, 0.28), night);
		COLOR = mix(COLOR, mix(cloud_shade, cloud_lit, smoothstep(0.59, 0.78, bank)), clouds);
	}
	// Daylight changes visibly; night keeps the original contrast and silhouette readability.
	if (season == 1) {
		COLOR = mix(COLOR, COLOR * vec3(1.0, 0.89, 0.74), (1.0 - night) * 0.55);
	} else if (season == 2) {
		float gray = dot(COLOR, vec3(0.299, 0.587, 0.114));
		COLOR = mix(COLOR, vec3(gray) * vec3(0.98, 1.03, 1.1), (1.0 - night) * 0.5);
	}
}
