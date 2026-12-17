// Procedural scenery (trees, rocks, grass, shed, wreck, buildings) toned to match the camp levels and the
// Mixamo characters: their PBR textures are muted and weathered, so the bright vertex colours of the
// generated props are desaturated, shifted toward olive and broken up with world-space mottling. Foliage
// sways a little in the wind; tall props darken toward the ground (cheap contact occlusion).
shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx, cull_disabled;

uniform float saturation : hint_range(0.0, 1.5) = 0.55;
uniform float value : hint_range(0.0, 1.5) = 0.8;
uniform vec3 tint : source_color = vec3(0.96, 0.97, 0.88);
uniform vec3 season_tint = vec3(1.0);
uniform float mottle : hint_range(0.0, 0.6) = 0.18;
uniform float ground_shade : hint_range(0.0, 1.0) = 0.35;
uniform float sway : hint_range(0.0, 0.3) = 0.0;
uniform float grain : hint_range(0.0, 1.0) = 0.0;
uniform float roughness_base : hint_range(0.0, 1.0) = 0.86;
uniform float night : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_position;
varying vec3 local_position;

float cell_hash(vec2 p) {
	vec3 h = fract(vec3(p.xyx) * 0.1031);
	h += dot(h, h.yzx + 19.19);
	return fract((h.x + h.y) * h.z);
}

float value_noise(vec2 at) {
	vec2 cell = floor(at);
	vec2 w = fract(at);
	w = w * w * (3.0 - 2.0 * w);
	return mix(mix(cell_hash(cell), cell_hash(cell + vec2(1.0, 0.0)), w.x),
		mix(cell_hash(cell + vec2(0.0, 1.0)), cell_hash(cell + vec2(1.0)), w.x), w.y);
}

void vertex() {
	local_position = VERTEX;
	vec3 origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	if (sway > 0.0) {
		// the higher the vertex, the more it moves; each tree has its own phase
		float bend = max(0.0, VERTEX.y - 0.4);
		float phase = origin.x * 0.37 + origin.z * 0.23;
		VERTEX.x += sin(TIME * 1.15 + phase) * sway * bend * 0.12;
		VERTEX.z += sin(TIME * 0.83 + phase * 1.7) * sway * bend * 0.08;
	}
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 c = COLOR.rgb;
	float luma = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(luma), c, saturation);
	// greens drift to olive and moss, reds and blues to faded paint
	float green = clamp((COLOR.g - max(COLOR.r, COLOR.b)) * 2.5, 0.0, 1.0);
	c = mix(c, vec3(0.30, 0.34, 0.19) * (0.55 + luma), green * 0.45);
	c *= value * tint * season_tint;
	float n = value_noise(world_position.xz * 1.6 + world_position.y * 0.9) * 0.65
		+ value_noise(world_position.xz * 5.3 - world_position.y * 2.1) * 0.35;
	c *= 1.0 - mottle + mottle * 2.0 * n;
	if (grain > 0.0) {
		vec3 p = local_position;
		float along = p.x * 73.0 + p.z * 49.0;
		float curve = 2.3 * sin(p.y * 6.0 + p.x * 15.1);
		float g = sin(along + curve) * sin(along * 0.38 - curve);
		c *= 1.0 + g * 0.07 * grain;
	}
	c *= mix(1.0 - ground_shade, 1.0, smoothstep(0.0, 1.4, world_position.y));
	ALBEDO = c * mix(vec3(1.0), vec3(0.86, 0.88, 1.0), night);
	ROUGHNESS = roughness_base;
}
