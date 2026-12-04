// Muzzle flash: a hot core with five uneven spikes, drawn on a camera-facing quad and added onto the scene.
// No texture: the shape is computed, so it stays sharp at any size and costs nothing to load.
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never;

instance uniform float spin = 0.0;

void vertex() {
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x) + spin;
	float spikes = pow(abs(cos(a * 2.5)), 6.0) * (0.75 + 0.25 * sin(a * 7.0 + spin * 3.0));
	float shape = smoothstep(0.32 + 0.62 * spikes, 0.0, r);
	float core = smoothstep(0.36, 0.0, r);
	vec3 color = mix(vec3(1.0, 0.55, 0.16), vec3(1.0, 0.95, 0.78), core);
	ALBEDO = color * (shape * 1.6 + core * 1.4);
	ALPHA = 1.0;
}
