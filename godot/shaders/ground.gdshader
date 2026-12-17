shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

varying vec2 terrain_position;
uniform sampler2D trail_surface : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D turf_surface : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D settlement_tracks : repeat_disable, filter_linear_mipmap;
uniform vec2 track_extent = vec2(280.0, 200.0);
// the forest road to the camp and its yard (tools/bake_forest_road.gd): xy = the mask's min corner, zw = its size
uniform sampler2D forest_tracks : repeat_disable, filter_linear_mipmap;
uniform vec4 forest_rect = vec4(-120.0, 80.0, 240.0, 336.0);
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform int season = 0;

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
	// Forest floor (photo texture, like the camp levels' PBR ground) at two scales and angles against
	// tiling; moss patches from the turf texture, muted; trails and the camp clearing are trodden earth.
	vec2 p = terrain_position;
	float patches = noise_at(p * 0.21);
	float wide = noise_at(p * 0.045 + 7.3);
	float grit = noise_at(p * 3.7);
	vec2 tracks = max(texture(settlement_tracks, p / track_extent + 0.5).rg,
		texture(forest_tracks, (p - forest_rect.xy) / forest_rect.zw).rg);
	float erosion = (grit - 0.5) * 0.34 + (patches - 0.5) * 0.24;
	float path = smoothstep(0.12, 0.86, tracks.r + erosion);
	mat2 turn = mat2(vec2(0.64, -0.77), vec2(0.77, 0.64));
	vec3 floor_near = texture(trail_surface, p * 0.42).rgb;
	vec3 floor_far = texture(trail_surface, turn * p * 0.13 + vec2(0.37, 0.19)).rgb;
	vec3 forest = mix(floor_near, floor_far, 0.35 + 0.3 * patches);
	vec3 turf = texture(turf_surface, turn * p * 0.35).rgb;
	float turf_luma = dot(turf, vec3(0.3, 0.59, 0.11));
	vec3 moss = mix(vec3(turf_luma), turf, 0.35) * vec3(0.48, 0.55, 0.30);
	float moss_amount = smoothstep(0.35, 0.8, patches) * 0.55 + wide * 0.2;
	vec3 meadow = mix(forest * vec3(0.98, 1.04, 0.86), moss, moss_amount * 0.7);
	meadow *= mix(0.86, 1.08, wide);
	// late summer: the grass dries to straw in broad patches
	float meadow_luma = dot(meadow, vec3(0.3, 0.59, 0.11));
	meadow = mix(meadow, meadow_luma * vec3(1.18, 1.02, 0.66), 0.22 + 0.22 * smoothstep(0.4, 0.75, wide));
	float soil_detail = dot(floor_near, vec3(0.32, 0.52, 0.16));
	vec3 road = mix(vec3(0.30, 0.23, 0.16), vec3(0.52, 0.42, 0.31), soil_detail * 1.6 + patches * 0.25);
	road *= 0.97 - tracks.g * 0.20 + grit * 0.08;
	// Seasonal grades reuse the floor texture and the noise already evaluated above.
	if (season == 1) {
		float dry_leaves = smoothstep(0.25, 0.75, patches + (grit - 0.5) * 0.32);
		vec3 ochre = vec3(0.36, 0.14, 0.037) * (0.75 + soil_detail * 0.75);
		meadow = mix(meadow * vec3(1.07, 0.88, 0.63), ochre, 0.25 + 0.58 * dry_leaves);
		road *= vec3(1.05, 0.90, 0.79);
	} else if (season == 2) {
		vec3 snow = mix(vec3(0.47, 0.57, 0.65), vec3(0.78, 0.85, 0.90),
			0.2 + 0.57 * wide + 0.23 * grit);
		float coverage = 0.78 + 0.22 * smoothstep(0.12, 0.68, patches);
		meadow = mix(meadow * vec3(0.64, 0.75, 0.87), snow, coverage);
		// Well-used paths are darker: trampled snow with some exposed wet dirt.
		road = mix(road * vec3(0.64, 0.70, 0.79), snow * 0.71, 0.43 + 0.26 * wide);
	}
	ALBEDO = mix(meadow, road, path) * mix(vec3(1.0), vec3(0.83, 0.84, 0.97), night);
	ROUGHNESS = 0.97;
}
