shader_type spatial;
render_mode diffuse_lambert;

varying vec3 local_position;

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	vec3 p = local_position;
	float grain_position = p.x * 73.0 + p.z * 49.0;
	float grain_curve = 2.3 * sin(p.y * 6.0 + p.x * 15.1);
	float grain = sin(grain_position + grain_curve) * sin(grain_position * 0.38 - grain_curve);
	float fine = sin(grain_position * 2.81 + p.y * 24.0) * sin(p.y * 51.0);
	float detail = 1.0 - smoothstep(0.08, 0.38, length(fwidth(grain_position)));
	float painted = 0.94 + grain * (0.045 + 0.029 * detail) + fine * detail * 0.024;
	ALBEDO = COLOR.rgb * painted;
	ROUGHNESS = 0.83 + 0.11 * grain;
}
