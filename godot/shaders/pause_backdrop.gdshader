shader_type canvas_item;

uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_linear_mipmap;

void fragment() {
	vec2 from_center = (SCREEN_UV - 0.5) * vec2(1.25, 1.0);
	float edge = smoothstep(0.2, 0.78, length(from_center));
	vec3 camp = textureLod(scene, SCREEN_UV, 2.65).rgb;
	COLOR = vec4(camp * mix(0.66, 0.39, edge), 1.0);
}
