## Health and armour bars over a character's head: red health on top, blue armour below, always facing
## the camera. One quad and one shared material for everyone; the fill levels are per-instance shader
## parameters, so a crowd of bars costs one cheap draw each and no material copies.
##
##   var bar := StatusBar.attach(model, 2.05)
##   bar.show_values(hp / max_hp, armor / max_armor)
class_name StatusBar
extends MeshInstance3D

const SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled, depth_draw_never;

instance uniform float health = 1.0;
instance uniform float armor = 0.0;
instance uniform bool stamina_mode = false;
uniform sampler2D stamina_icon : source_color, filter_linear;

const vec4 FRAME = vec4(0.02, 0.02, 0.03, 0.78);
const vec3 HEALTH = vec3(0.89, 0.16, 0.15);
const vec3 HEALTH_BACK = vec3(0.26, 0.05, 0.05);
const vec3 ARMOR = vec3(0.20, 0.52, 0.96);
const vec3 ARMOR_BACK = vec3(0.05, 0.11, 0.25);

void vertex() {
	// Billboard: keep the bar's centre, take the camera's axes.
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]);
}

void fragment() {
	vec2 uv = UV;
	vec4 color = FRAME;
	float x = (uv.x - 0.035) / 0.93;
	if (x >= 0.0 && x <= 1.0) {
		if (uv.y > 0.12 && uv.y < 0.50) {
			color = vec4(x <= health ? HEALTH : HEALTH_BACK, 1.0);
		} else if (uv.y > 0.60 && uv.y < 0.88) {
			color = vec4(x <= armor ? ARMOR : ARMOR_BACK, 1.0);
		}
	}
	if (stamina_mode) {
		vec2 p = uv * vec2(550.0, 96.0);
		vec2 c = vec2(clamp(p.x, 48.0, 502.0), 48.0);
		float distance = length(p - c);
		float edge = 1.0 - smoothstep(39.0, 40.5, distance);
		float border = smoothstep(37.0, 39.0, distance);
		color = vec4(mix(vec3(0.015, 0.014, 0.008), vec3(0.9, 0.38, 0.05), border), edge * mix(0.78, 0.95, border));
		vec2 start = vec2(115.0, 48.0);
		vec2 end = vec2(115.0 + 386.0 * health, 48.0);
		vec2 nearest = vec2(clamp(p.x, start.x, end.x), 48.0);
		float fill = (1.0 - smoothstep(14.0, 15.5, length(p - nearest))) * step(0.001, health);
		vec3 orange = mix(vec3(1.7, 0.68, 0.02), vec3(1.35, 0.35, 0.005), smoothstep(33.0, 63.0, p.y));
		orange += vec3(0.035) * (1.0 - smoothstep(0.0, 2.0, abs(p.y - 43.0)));
		color = mix(color, vec4(orange, 1.0), fill);
		vec2 icon_uv = (p - vec2(17.0, 8.0)) / vec2(64.0, 80.0);
		if (all(greaterThanEqual(icon_uv, vec2(0.0))) && all(lessThanEqual(icon_uv, vec2(1.0)))) {
			vec4 icon = texture(stamina_icon, icon_uv);
			color.rgb = mix(color.rgb, vec3(1.55, 0.62, 0.015), icon.a);
			color.a = max(color.a, icon.a);
		}
		color.a *= 0.75;
	}

	ALBEDO = color.rgb;
	ALPHA = color.a;
}
"""

static var shared_mesh: QuadMesh
static var shared_material: ShaderMaterial

var health := -1.0
var armor := -1.0
var rig: Skeleton3D
var bone := -1
var lift := 0.0
var screen_vertical := false

## The shared quad (its shader is compiled the first time it is drawn: warm it up behind a menu).
static func quad() -> QuadMesh:
	if shared_mesh == null:
		var shader := Shader.new()
		shader.code = SHADER
		shared_material = ShaderMaterial.new()
		shared_material.shader = shader
		shared_material.set_shader_parameter("stamina_icon", load("res://assets/ui/stamina_lightning.png"))
		shared_material.render_priority = 1
		shared_mesh = QuadMesh.new()
		shared_mesh.size = Vector2(1.0, 0.17)
		shared_mesh.material = shared_material
	return shared_mesh

static func attach(parent: Node3D, height: float, width := 0.62) -> StatusBar:
	var bar := StatusBar.new()
	bar.name = "StatusBar"
	bar.mesh = quad()
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bar.position = Vector3(0.0, height, 0.0)
	bar.scale = Vector3(width, width, width)
	parent.add_child(bar)
	bar.show_values(1.0, 0.0)
	return bar

## Keep the bar `height` metres above a bone (e.g. "Head") instead of a fixed spot over the model, so it
## rides along with crouches, lunges and leaps. Returns false (bar stays put) if the model has no such bone.
func follow(model: Node3D, bone_name: String, height: float) -> bool:
	var rigs := model.find_children("*", "Skeleton3D", true, false)
	if rigs.is_empty():
		return false
	rig = rigs[0]
	bone = rig.find_bone(bone_name)
	if bone < 0 and bone_name == "Head":
		for index in rig.get_bone_count():
			if rig.get_bone_name(index).ends_with("Head"):
				bone = index
				break
	lift = height
	set_process(bone >= 0 and visible)
	return bone >= 0

func set_displayed(value: bool) -> void:
	if visible == value:
		return
	visible = value
	set_process(value and bone >= 0)

func _process(_delta: float) -> void:
	if rig == null or not is_instance_valid(rig):
		set_process(false)
		return
	var up := Vector3.UP
	if screen_vertical:
		var camera := get_viewport().get_camera_3d()
		if camera != null:
			up = camera.global_basis.y.normalized()
	global_position = rig.global_transform * rig.get_bone_global_pose(bone).origin + up * lift

## Fill fractions 0..1. Cheap to call every frame: the GPU is only told when a value changes.
func show_values(health_fraction: float, armor_fraction: float) -> void:
	health_fraction = clampf(health_fraction, 0.0, 1.0)
	armor_fraction = clampf(armor_fraction, 0.0, 1.0)
	if not is_equal_approx(health_fraction, health):
		health = health_fraction
		set_instance_shader_parameter(&"health", health)
	if not is_equal_approx(armor_fraction, armor):
		armor = armor_fraction
		set_instance_shader_parameter(&"armor", armor)
