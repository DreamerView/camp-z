shader_type spatial;
uniform sampler2D surface_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 swatch;
uniform int tier = 2;
varying vec3 world_at;
varying vec3 world_normal;
void vertex() {
	world_at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
vec3 stock(vec2 p) {
	vec2 f = fract(p);
	f = 1.0 - abs(2.0 * f - 1.0);
	return texture(surface_tex, swatch.xy + f * swatch.zw).rgb;
}
void fragment() {
	vec3 weights = pow(abs(normalize(world_normal)), vec3(7.0));
	weights /= (weights.x + weights.y + weights.z);
	vec3 p = world_at * (tier == 2 ? vec3(0.45, 2.3, 1.6) : vec3(0.82));
	vec3 texture_base = stock(p.zy) * weights.x + stock(p.xz) * weights.y + stock(p.xy) * weights.z;
	ALBEDO = texture_base * COLOR.rgb * (tier == 2 ? vec3(1.27, 1.12, 0.91) : vec3(1.14));
	ROUGHNESS = tier == 3 ? 0.63 : 0.9;
	METALLIC = tier == 3 ? 0.36 : 0.0;
}
