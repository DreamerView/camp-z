shader_type spatial;
render_mode diffuse_lambert;

uniform float night : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.74;
	float pulse = 0.94 + 0.06 * sin(TIME * 2.2);
	float rim = pow(1.0 - max(dot(normalize(NORMAL), normalize(VIEW)), 0.0), 3.0);
	EMISSION = rim * mix(vec3(0.048, 0.056, 0.042), vec3(0.055, 0.080, 0.140), night);
	EMISSION += COLOR.a * COLOR.rgb * mix(0.16, 0.84, night) * pulse;
}
