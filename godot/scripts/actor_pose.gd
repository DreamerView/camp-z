extends RefCounted

# Procedural rigs from build_models.py name their bones Leg_L, Arm_L ... and rest at identity.
# Mixamo characters are imported with Godot's humanoid BoneMap (tools/apply_mixamo_retarget.gd), so their
# bones are named after SkeletonProfileHumanoid and carry real rest rotations.
const HUMANOID := {"Leg_L": "LeftUpperLeg", "Leg_R": "RightUpperLeg", "Arm_L": "LeftUpperArm", "Arm_R": "RightUpperArm", "Head": "Head"}

var skeleton: Skeleton3D
var humanoid := false
var left_leg := -1
var right_leg := -1
var left_arm := -1
var right_arm := -1
var head := -1
# Per bone: rest rotation and the model's side-to-side axis expressed in that bone's rest frame, so a swing
# turns the limb forward/back in model space whatever the bone's own axes are.
var rest_rotation: Dictionary = {}
var swing_axis: Dictionary = {}

func _init(model: Node3D) -> void:
	var rigs := model.find_children("*", "Skeleton3D", true, false)
	if rigs.is_empty():
		return
	skeleton = rigs[0] as Skeleton3D
	humanoid = skeleton.find_bone("Hips") >= 0 and skeleton.find_bone("Leg_L") < 0
	left_leg = find("Leg_L")
	right_leg = find("Leg_R")
	left_arm = find("Arm_L")
	right_arm = find("Arm_R")
	head = find("Head")

func find(procedural: String) -> int:
	var bone := skeleton.find_bone(HUMANOID[procedural] if humanoid else procedural)
	if bone >= 0 and humanoid:
		var rest := skeleton.get_bone_global_rest(bone).basis.orthonormalized()
		rest_rotation[bone] = skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
		swing_axis[bone] = (rest.inverse() * Vector3.RIGHT).normalized()
	return bone

func step(phase: float, length: float, reaching := 0.0) -> void:
	if skeleton == null:
		return
	var stride := sin(phase) * length
	rotate_limb(left_leg, stride)
	rotate_limb(right_leg, -stride)
	rotate_limb(left_arm, reaching - stride * 0.31)
	rotate_limb(right_arm, reaching * 0.83 + stride * 0.26)
	rotate_limb(head, -0.11 * cos(phase * 2.0) * length)

func strike(progress: float) -> void:
	if skeleton == null:
		return
	var windup := smoothstep(0.0, 0.23, progress)
	var strike_down := smoothstep(0.24, 0.48, progress)
	var recover := smoothstep(0.53, 1.0, progress)
	var reach := lerpf(0.74 * windup, -1.52, strike_down) * (1.0 - recover)
	rotate_limb(left_arm, reach * 0.84)
	rotate_limb(right_arm, reach)
	rotate_limb(left_leg, strike_down * (1.0 - recover) * 0.19)
	rotate_limb(right_leg, -reach * 0.13)
	rotate_limb(head, -reach * 0.20)

func rotate_limb(bone: int, angle: float) -> void:
	if bone < 0:
		return
	if humanoid:
		skeleton.set_bone_pose_rotation(bone, rest_rotation[bone] * Quaternion(swing_axis[bone], angle))
	else:
		skeleton.set_bone_pose_rotation(bone, Quaternion(Vector3.RIGHT, angle))
