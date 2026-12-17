extends Node3D
## A single fixed-height telegraph, lob and acid patch. Pure visuals and timing; Game owns damage.

const KIND := "zombie_spitter"
const FIRST_NIGHT := 6
const RANGE := 10.5
const MIN_RANGE := 3.0
const WINDUP := 1.20
const FLIGHT := 0.48
const PUDDLE := 3.2
const RADIUS := 1.65
const FLOOR_TOLERANCE := 0.62

var origin := Vector3.ZERO
var landing := Vector3.ZERO
var age := 0.0
var damage := 0.0
var hit_players: Dictionary = {}
var ring: MeshInstance3D
var pool: MeshInstance3D
var glob: MeshInstance3D
var motes: Array[MeshInstance3D] = []
static var ink: StandardMaterial3D
static var acid: StandardMaterial3D
static var wet: StandardMaterial3D
static var marker_mesh: TorusMesh
static var pool_mesh: CylinderMesh
static var droplet_mesh: SphereMesh

static func _material(color: Color) -> StandardMaterial3D:
	var out := StandardMaterial3D.new()
	out.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	out.albedo_color = color
	if color.a < 1.0:
		out.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return out

func _part(mesh: Mesh, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part

func configure(from: Vector3, to: Vector3, points: float) -> void:
	origin = from
	landing = to
	damage = points
	if marker_mesh == null:
		ink = _material(Color("#edc45a"))
		acid = _material(Color("#9cfa49"))
		wet = _material(Color(0.32, 0.75, 0.13, 0.62))
		marker_mesh = TorusMesh.new()
		marker_mesh.inner_radius = RADIUS - 0.12
		marker_mesh.outer_radius = RADIUS
		marker_mesh.rings = 32
		marker_mesh.ring_segments = 8
		pool_mesh = CylinderMesh.new()
		pool_mesh.top_radius = RADIUS - 0.04
		pool_mesh.bottom_radius = RADIUS - 0.04
		pool_mesh.height = 0.025
		pool_mesh.radial_segments = 24
		droplet_mesh = SphereMesh.new()
		droplet_mesh.radius = 0.13
		droplet_mesh.height = 0.26
		droplet_mesh.radial_segments = 12
		droplet_mesh.rings = 6
	ring = _part(marker_mesh, ink)
	ring.position = landing + Vector3.UP * 0.06
	ring.scale.y = 0.27
	pool = _part(pool_mesh, wet)
	pool.position = landing + Vector3.UP * 0.027
	glob = _part(droplet_mesh, acid)
	for i in 7:
		var droplet := _part(droplet_mesh, acid)
		droplet.visible = false
		motes.append(droplet)
	update_visual()

func update_visual() -> void:
	var flight := clampf((age - WINDUP) / FLIGHT, 0.0, 1.0)
	var wet_age := age - WINDUP - FLIGHT
	ring.visible = wet_age < PUDDLE
	ring.material_override = acid if wet_age >= 0.0 else ink
	ring.scale.y = 0.27 if wet_age >= 0.0 else 0.27 + 0.45 * (0.5 + 0.5 * sin(age * 28.0))
	glob.visible = age >= WINDUP and wet_age < 0.0
	glob.position = origin.lerp(landing + Vector3.UP * 0.08, flight) + Vector3.UP * (sin(flight * PI) * 1.65)
	pool.visible = wet_age >= 0.0
	for i in motes.size():
		var angle := float(i) * TAU / float(motes.size())
		var progress := clampf(wet_age / 0.48, 0.0, 1.0)
		motes[i].visible = wet_age >= 0.0 and wet_age < 0.48
		motes[i].position = landing + Vector3(cos(angle) * progress, 0.12 + sin(progress * PI) * 0.52, sin(angle) * progress)
		motes[i].scale = Vector3.ONE * (0.70 - progress * 0.36)

func expired() -> bool:
	return age >= WINDUP + FLIGHT + PUDDLE

func covers(at: Vector2, feet: float) -> bool:
	return age >= WINDUP + FLIGHT and not expired() and absf(feet - landing.y) <= FLOOR_TOLERANCE \
		and at.distance_squared_to(Vector2(landing.x, landing.z)) <= RADIUS * RADIUS
