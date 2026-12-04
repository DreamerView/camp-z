shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform vec4 tint : source_color = vec4(0.10, 0.18, 0.23, 0.43);
uniform float ring_inner = 0.0;
uniform float ground_height = 0.02;

void vertex() {
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	at.y = ground_height;
	VERTEX = (VIEW_MATRIX * vec4(at, 1.0)).xyz;
}

void fragment() {
	float distance = length(UV * 2.0 - 1.0);
	float inner = ring_inner > 0.0 ? smoothstep(ring_inner, ring_inner + 0.04, distance) : 1.0;
	ALBEDO = tint.rgb;
	ALPHA = tint.a * inner * (1.0 - smoothstep(0.87, 1.0, distance));
}
