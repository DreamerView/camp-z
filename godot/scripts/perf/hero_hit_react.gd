extends SkeletonModifier3D
## Only attaches to the local hero. The animated hips, feet and movement remain unchanged.
const DURATION := 0.33
var chest := -1
var body_model: Node3D
var left := 0.0
var incoming := Vector2.ZERO
var amount := 0.0

func strike(from: Vector2, share: float, protected: bool) -> void:
	var power := (0.33 if protected else lerpf(0.56, 1.0, clampf(share / 0.24, 0.0, 1.0)))
	if left > DURATION - 0.10 and power < amount:
		return
	amount = power
	incoming = from if from.is_finite() else Vector2.ZERO
	left = DURATION

func intensity() -> float:
	var elapsed := DURATION - left
	return amount * smoothstep(0.0, 0.045, elapsed) * (1.0 - smoothstep(0.065, DURATION, elapsed))

func step(delta: float, first_person: bool, body_allowed: bool) -> void:
	if left <= 0.0 and not active:
		return
	left = maxf(0.0, left - delta)
	active = left > 0.0 and body_allowed and not first_person

func clear() -> void:
	left = 0.0
	active = false

func _process_modification() -> void:
	var rig := get_skeleton()
	var weight := intensity()
	if rig == null or chest < 0 or weight <= 0.0:
		return
	var parent := rig.get_bone_parent(chest)
	var pose := rig.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var to_parent := pose.inverse() * rig.global_basis.orthonormalized().inverse()
	var body := body_model.global_basis.orthonormalized() if is_instance_valid(body_model) else rig.global_basis.orthonormalized()
	var right := body.x
	var forward := body.z
	var hit := Vector3(incoming.x, 0.0, incoming.y)
	var side := hit.dot(right)
	var fore := hit.dot(forward)
	var bend := Quaternion((to_parent * right).normalized(), weight * (-0.10 - 0.29 * fore))
	var lean := Quaternion((to_parent * forward).normalized(), weight * 0.34 * side)
	rig.set_bone_pose_rotation(chest, lean * bend * rig.get_bone_pose_rotation(chest))
