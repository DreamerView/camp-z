shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

varying vec2 terrain_position;
uniform sampler2D trail_surface : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D turf_surface : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform float night : hint_range(0.0, 1.0) = 0.0;

float field_hash(vec2 p) {
	vec3 h = fract(vec3(p.xyx) * 0.1031);
	h += dot(h, h.yzx + 19.19);
	return fract((h.x + h.y) * h.z);
}

float noise_at(vec2 at) {
	vec2 cell = floor(at);
	vec2 w = fract(at);
	w = w * w * (3.0 - 2.0 * w);
	return mix(
		mix(field_hash(cell), field_hash(cell + vec2(1.0, 0.0)), w.x),
		mix(field_hash(cell + vec2(0.0, 1.0)), field_hash(cell + vec2(1.0)), w.x),
		w.y
	);
}

void vertex() {
	terrain_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 p = terrain_position;
	float patches = noise_at(p * 0.29);
	float grit = noise_at(p * 3.7);
	float road_center = sin(p.x * 0.12) * 1.7 + 3.4;
	float road_edge = abs(p.y - road_center);
	float clearing = length((p - vec2(-0.4, 0.6)) * vec2(0.82, 1.0));
	float path = max(
		1.0 - smoothstep(1.30, 1.64, road_edge + grit * 0.29),
		1.0 - smoothstep(1.99, 3.46, clearing + patches * 0.77 + grit * 0.28)
	);
	vec3 turf = texture(turf_surface, p * 0.53).rgb;
	mat2 surface_rotation = mat2(vec2(0.64, -0.77), vec2(0.77, 0.64));
	vec3 clover = texture(turf_surface, surface_rotation * p * 0.30 + vec2(0.37, 0.19)).rgb;
	vec3 meadow = mix(turf, clover, patches);
	meadow *= mix(vec3(0.77, 0.94, 0.95), vec3(1.19, 1.08, 0.90), patches);
	meadow = mix(vec3(0.23, 0.44, 0.13), meadow, 0.65) * vec3(0.88, 0.85, 0.97);
	vec3 loam = texture(trail_surface, p * 0.72, 0.5).rgb;
	float soil_detail = dot(loam, vec3(0.32, 0.52, 0.16));
	vec3 road = mix(vec3(0.52, 0.36, 0.24), vec3(0.79, 0.61, 0.41), soil_detail * 0.62 + patches * 0.38);
	float trail_edge = (1.0 - smoothstep(0.12, 0.22, abs(road_edge - 1.27))) * path;
	ALBEDO = mix(meadow, road * (1.0 - 0.06 * trail_edge), path) * mix(vec3(1.0), vec3(0.83, 0.84, 0.97), night);
	ROUGHNESS = 0.96;
}
