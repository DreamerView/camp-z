extends Node3D
## Lightweight distinct shell, locked attack lane and readable opened flank.

const KIND := "zombie_shell"
const NIGHT := 5
const ARRIVAL := 0.34
const WINDUP := 1.20
const RECOVER := 0.36
const OPEN := 2.50
const REACH := 3.15
const HALF_WIDTH := 1.04
const FLOOR := 0.66

var left: Node3D
var right: Node3D
var telegraph: Node3D
var core: Node3D
static var plate: StandardMaterial3D
static var band: StandardMaterial3D
static var weak: StandardMaterial3D
static var warn: StandardMaterial3D
static var warn_line: StandardMaterial3D

static func planar_facing(yaw: float) -> Vector2:
	return Vector2(sin(yaw), cos(yaw))

static func lane(distance: Vector2, ahead: Vector2, margin: float) -> bool:
	var forward := distance.dot(ahead)
	return forward >= -0.12 and forward <= REACH + margin and absf(distance.cross(ahead)) <= HALF_WIDTH + margin

static func damage_scale(ahead: Vector2, from_hit: Vector2, opened: bool) -> float:
	if from_hit.length_squared() < 0.0001:
		return 1.0
	var angle := ahead.dot(from_hit.normalized())
	if angle >= 0.55:
		return 0.27
	if opened and absf(angle) <= 0.51:
		return 1.75
	return 1.0

static func mat(color: Color, bright := false) -> StandardMaterial3D:
	var out := StandardMaterial3D.new()
	out.albedo_color = color
	out.metallic = 0.18 if not bright else 0.0
	out.roughness = 0.82
	if bright:
		out.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if color.a < 1.0:
		out.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return out

func box(parent: Node3D, at: Vector3, size: Vector3, skin: Material) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var geometry := BoxMesh.new()
	geometry.size = size
	mesh.mesh = geometry
	mesh.material_override = skin
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh)
	mesh.position = at
	return mesh

func beveled(parent: Node3D, at: Vector3, dimensions: Vector3, skin: Material) -> MeshInstance3D:
	# Irregular chamfered edge, thin facing and inset rear avoid floating rectangular blocks.
	var x := dimensions.x * 0.5
	var y := dimensions.y * 0.5
	var z := dimensions.z * 0.5
	var points := [Vector2(-x * 0.72, -y), Vector2(x * 0.50, -y * 0.90), Vector2(x, -y * 0.38),
		Vector2(x, y * 0.64), Vector2(x * 0.67, y), Vector2(-x * 0.42, y),
		Vector2(-x, y * 0.55), Vector2(-x, -y * 0.50)]
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in points.size():
		var a: Vector2 = points[i]
		var b: Vector2 = points[(i + 1) % points.size()]
		var front_a := Vector3(a.x * 0.87, a.y * 0.87, z)
		var front_b := Vector3(b.x * 0.87, b.y * 0.87, z)
		var corner_a := Vector3(a.x, a.y, z * 0.24)
		var corner_b := Vector3(b.x, b.y, z * 0.24)
		var back_a := Vector3(a.x * 0.90, a.y * 0.90, -z)
		var back_b := Vector3(b.x * 0.90, b.y * 0.90, -z)
		for v in [Vector3(0.0, 0.0, z), front_b, front_a, front_a, front_b, corner_b,
				front_a, corner_b, corner_a, corner_a, corner_b, back_b, corner_a, back_b, back_a,
				Vector3(0.0, 0.0, -z), back_a, back_b]:
			surface.add_vertex(v)
	surface.generate_normals()
	var mesh := MeshInstance3D.new()
	mesh.mesh = surface.commit()
	mesh.material_override = skin
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mesh)
	mesh.position = at
	return mesh

func build() -> void:
	if plate == null:
		plate = mat(Color("#59584e"))
		band = mat(Color("#9f793b"))
		weak = mat(Color("#fa6e37"), true)
		warn = mat(Color(0.96, 0.62, 0.17, 0.32), true)
		warn_line = mat(Color("#ffbc36"), true)
	left = Node3D.new()
	right = Node3D.new()
	core = Node3D.new()
	telegraph = Node3D.new()
	add_child(left)
	add_child(right)
	add_child(core)
	add_child(telegraph)
	left.position = Vector3(-0.37, 1.52, 0.25)
	right.position = Vector3(0.37, 1.52, 0.25)
	for panel in [left, right]:
		var side := signf(panel.position.x)
		var wing := beveled(panel, Vector3(side * 0.17, 0.0, 0.03), Vector3(0.46, 0.54, 0.18), plate)
		wing.rotation.z = side * -0.18
		beveled(panel, Vector3(side * 0.16, 0.125, 0.12), Vector3(0.33, 0.075, 0.025), band)
		var skirt := beveled(panel, Vector3(side * 0.40, -0.16, -0.10), Vector3(0.27, 0.26, 0.13), plate)
		skirt.rotation.y = side * 0.65
	beveled(self, Vector3(0.0, 1.43, 0.43), Vector3(0.54, 0.44, 0.15), plate)
	beveled(self, Vector3(0.0, 1.47, 0.51), Vector3(0.43, 0.064, 0.028), band)
	for side in [-1, 1]:
		var gap := beveled(core, Vector3(0.57 * side, 1.45, -0.02), Vector3(0.30, 0.34, 0.11), weak)
		gap.rotation.y = side * PI * 0.5
		for rib in 2:
			box(core, Vector3(0.632 * side, 1.37 + 0.12 * rib, -0.03), Vector3(0.017, 0.034, 0.21), plate)
	box(telegraph, Vector3(0.0, 0.075, 0.5 * REACH), Vector3(2.0 * HALF_WIDTH, 0.023, REACH), warn)
	for side in [-1, 1]:
		box(telegraph, Vector3(HALF_WIDTH * side, 0.087, REACH * 0.5), Vector3(0.045, 0.027, REACH), warn_line)
	box(telegraph, Vector3(0.0, 0.087, REACH), Vector3(2.0 * HALF_WIDTH, 0.027, 0.055), warn_line)
	show_state(false, false)

func show_state(winding: bool, open: bool) -> void:
	telegraph.visible = winding
	core.visible = open
	left.rotation.y = -1.16 if open else 0.18
	right.rotation.y = 1.16 if open else -0.18
	left.position = Vector3(-0.32, 1.64, 0.43) if open else Vector3(-0.35, 1.52, 0.24)
	right.position = Vector3(0.32, 1.64, 0.43) if open else Vector3(0.35, 1.52, 0.24)
