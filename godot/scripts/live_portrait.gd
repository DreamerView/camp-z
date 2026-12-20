extends Node
## A rate-limited mirror of the playable hero. No duplicated game world or animation tree.
const RESOLUTION := Vector2i(256, 256)
const FRAME := 1.0 / 15.0
const CAMERA_OFFSET := Vector3(1.16, 0.18, 2.32)

var target: SubViewport
var camera: Camera3D
var body: Node3D
var rig: Skeleton3D
var head := -1
var hero := ""
var rendered := false
var generation := 0
var samples := 0
var since_draw := 0.0

static func permitted(touch: bool) -> bool:
	if touch or DisplayServer.get_name() == "headless" or OS.get_cmdline_user_args().has("--portrait-off"):
		return false
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('portrait') || ''", true)) != "0"
	return true

func build() -> void:
	target = SubViewport.new()
	target.name = "PortraitViewport"
	target.size = RESOLUTION
	target.transparent_bg = true
	target.world_3d = World3D.new()
	target.gui_disable_input = true
	target.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(target)
	# No sky is attached, so the viewport's clear pixels stay transparent.
	var environment := Environment.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#d0dcf4")
	environment.ambient_light_energy = 0.46
	target.world_3d.environment = environment
	var key := DirectionalLight3D.new()
	key.light_color = Color("#ffe8d2")
	key.light_energy = 1.14
	key.shadow_enabled = false
	key.rotation_degrees = Vector3(-33, 25, 0)
	target.add_child(key)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = 0.93
	camera.near = 0.05
	camera.far = 8.0
	target.add_child(camera)
	camera.current = true

func prepare(world, id: String) -> void:
	if hero == id:
		return
	hero = id
	source_rig = null
	if is_instance_valid(weapon_copy):
		weapon_copy.hide()
	rendered = false
	generation += 1
	if target == null:
		build()
	if is_instance_valid(body):
		target.remove_child(body)
		body.queue_free()
	rig = null
	head = -1
	body = world.instance_model(id)
	target.add_child(body)
	var rigs := body.find_children("*", "Skeleton3D", true, false)
	if rigs.is_empty():
		return
	rig = rigs[0] as Skeleton3D
	head = rig.find_bone("Head")
	if head < 0:
		return
	hand = rig.find_bone("RightHand")
	chest = rig.find_bone("Chest")
	hips = rig.find_bone("Hips")
	disable_shadows(body)
	# Relax the existing humanoid from its import pose, without running another animation tree.
	# Bone axes can differ between rigs; calculate the rotation from actual joint directions.
	set_arm_direction("LeftUpperArm", "LeftLowerArm", Vector3(-0.25, -1.0, 0.10))
	set_arm_direction("RightUpperArm", "RightLowerArm", Vector3(0.25, -1.0, 0.10))
	set_arm_direction("LeftLowerArm", "LeftHand", Vector3(-0.08, -1.0, 0.28))
	set_arm_direction("RightLowerArm", "RightHand", Vector3(0.08, -1.0, 0.28))
	frame_upper_body()
	since_draw = 0.0
	draw()
	var request := generation
	RenderingServer.frame_post_draw.connect(func(): mark_ready(request), CONNECT_ONE_SHOT)

func set_arm_direction(bone_name: String, child_name: String, desired: Vector3) -> void:
	var bone := rig.find_bone(bone_name)
	var child := rig.find_bone(child_name)
	if bone < 0 or child < 0:
		return
	var joint := rig.get_bone_global_pose(bone)
	var tip := rig.get_bone_global_pose(child)
	var current := (tip.origin - joint.origin).normalized()
	if current.length_squared() < 0.9:
		return
	var parent := rig.get_bone_parent(bone)
	var basis := rig.get_bone_global_pose(parent).basis.orthonormalized() if parent >= 0 else Basis.IDENTITY
	var neutral := desired
	neutral.x = absf(neutral.x) * signf((rig.global_basis * current).x)
	var wanted := (rig.global_basis.inverse() * neutral).normalized()
	var adjustment := Quaternion((basis.inverse() * current).normalized(), (basis.inverse() * wanted).normalized())
	rig.set_bone_pose_rotation(bone, adjustment * rig.get_bone_pose_rotation(bone))
	rig.force_update_all_bone_transforms()

func mark_ready(request: int) -> void:
	if request == generation:
		rendered = true

func draw() -> void:
	samples += 1
	target.render_target_update_mode = SubViewport.UPDATE_ONCE

var source_rig: Skeleton3D
var weapon_copy: Node3D
var equipped := ""
var hand := -1
var chest := -1
var hips := -1

## Mirror the real model's pose, not an AnimationTree or a second character.
## The root is centered in portrait space, with the camera following its facing.
func sync_actor(game) -> void:
	if not is_instance_valid(game.hero_model) or not is_instance_valid(rig):
		return
	var source: Node3D = game.hero_model
	if not is_instance_valid(source_rig) or not source.is_ancestor_of(source_rig):
		var rigs := source.find_children("*", "Skeleton3D", true, false)
		source_rig = rigs[0] as Skeleton3D if not rigs.is_empty() else null
	if source_rig == null or source_rig.get_bone_count() != rig.get_bone_count():
		return
	body.basis = Basis(Vector3.UP, -source.rotation.y) * source.basis
	body.position = Vector3.ZERO
	var climbing: bool = not game.wall_ladder.is_empty()
	for i in rig.get_bone_count():
		var local := source_rig.get_bone_pose(i)
		if climbing:
			var parent := source_rig.get_bone_parent(i)
			var final_pose := source_rig.get_bone_global_pose(i)
			local = source_rig.get_bone_global_pose(parent).affine_inverse() * final_pose if parent >= 0 else final_pose
		rig.set_bone_pose(i, local)
	# The gameplay hit modifier is applied only during the source rig's own render pass.
	# Reuse its exact calculation on the mirrored rig, never touch the gameplay skeleton.
	if is_instance_valid(game.hero_hit_react) and game.hero_hit_react.left > 0.0 and not climbing and game.pinned_by == null:
		var source_basis := source.global_basis.orthonormalized()
		var hit: Vector2 = game.hero_hit_react.incoming
		var local_hit := source_basis.inverse() * Vector3(hit.x, 0.0, hit.y)
		var in_portrait := body.global_basis.orthonormalized() * local_hit
		game.hero_hit_react.apply_pose(rig, chest, body.global_basis, in_portrait, game.hero_hit_react.intensity())
	rig.force_update_all_bone_transforms()
	sync_weapon(game, source)
	frame_upper_body()

func frame_upper_body() -> void:
	var face_at := rig.to_global(rig.get_bone_global_pose(head).origin)
	var waist := rig.to_global(rig.get_bone_global_pose(hips).origin) + Vector3.UP * 0.10 if hips >= 0 else face_at - Vector3.UP * 0.66
	var view := Basis.looking_at(-CAMERA_OFFSET, Vector3.UP)
	var view_up := view.y
	var midpoint := face_at.lerp(waist, 0.5)
	var head_room := 0.25
	camera.size = clampf((face_at - waist).dot(view_up) + head_room, 0.76, 1.01)
	var focus := midpoint + view_up * (camera.size * 0.5 - (midpoint - waist).dot(view_up))
	# Shift the subject right to leave room on the weapon side of the HUD.
	var armed := is_instance_valid(weapon_copy) and weapon_copy.visible
	var lead := (0.11 if equipped == "pistol" else 0.155) if armed else 0.04
	focus -= view.x * lead
	camera.look_at_from_position(focus + CAMERA_OFFSET, focus)

func sync_weapon(game, actor: Node3D) -> void:
	if not is_instance_valid(game.weapon_model) or not game.weapon_model.visible:
		if is_instance_valid(weapon_copy):
			weapon_copy.hide()
		return
	var original: Node3D = game.weapon_model
	if not is_instance_valid(weapon_copy) or equipped != game.weapon:
		if is_instance_valid(weapon_copy):
			weapon_copy.hide()
			weapon_copy.queue_free()
		equipped = game.weapon
		weapon_copy = game.world.instance_model(equipped)
		target.add_child(weapon_copy)
		disable_shadows(weapon_copy)
	if hand >= 0 and original.get_parent() is BoneAttachment3D:
		weapon_copy.global_transform = rig.global_transform * rig.get_bone_global_pose(hand) * original.transform
	else:
		weapon_copy.global_transform = body.global_transform * actor.global_transform.affine_inverse() * original.global_transform
	weapon_copy.show()

func disable_shadows(model: Node3D) -> void:
	for mesh in model.find_children("*", "GeometryInstance3D", true, false):
		(mesh as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func step(delta: float, visible: bool, game) -> void:
	if not visible or not rendered or head < 0:
		since_draw = 0.0
		return
	since_draw += delta
	if since_draw < FRAME:
		return
	since_draw = fmod(since_draw, FRAME)
	sync_actor(game)
	draw()
