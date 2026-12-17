## Drives a humanoid character from one shared AnimationLibrary through an AnimationTree.
##
## Reusable and game-agnostic: give it a model whose skeleton was imported with Godot's humanoid BoneMap
## (see tools/apply_mixamo_retarget.gd), a library and an AnimationProfile, then feed it movement every frame.
##
##   var animator := CharacterAnimator.attach(model, library, AnimationProfile.mixamo_shooter())
##   animator.move(horizontal_speed, grounded, delta)       # every frame, forward motion only
##   animator.move_local(Vector2(right, forward), grounded, delta)   # any direction (strafe, backpedal)
##   animator.aim(true) / animator.play("fire") / animator.die()
##
## Pack clips only: at any moment the character plays exactly one clip of the library, as authored. Clips
## are never mixed into in-between poses (no blend spaces); changing clip is a short cross-fade, and the
## clip's playback rate follows the real ground speed so the feet do not slide.
##
## Tree:  gait (one clip per locomotion role: idle plus walk / run / sprint in up to eight directions,
##        see AnimationProfile.GAIT_DIRECTIONS)
##        -> stride rate -> [aim pose, upper body, only with an aim clip] -> one-shots (only roles with clips)
##        -> state cross-fade ground / air / dead / down (knocked down: death clip, else kneeling) -> output
## The library and the tree graph are shared by every character using the same library and profile;
## each character only owns its AnimationPlayer, AnimationTree and parameters (cheap on WASM).
class_name CharacterAnimator
extends Node

const LIBRARY := &"shared"
## Below this speed (m/s) the character stands.
const STAND_SPEED := 0.3
## Degrees of hysteresis before the direction clip changes, so a heading between two clips does not flicker.
const TURN_HYSTERESIS := 12.0
static var graph_cache: Dictionary = {}

## The packs have level aim clips but no aim-up/down tracks. Keep their authored grip and feet and
## add a single bounded rotation about the chest, after AnimationTree evaluates. Both hands and the
## existing bone-attached weapon are descendants, so the support hand cannot drift off its grip.
class LocalAimPitch extends SkeletonModifier3D:
	var chest := -1
	var angle := 0.0

	func _process_modification() -> void:
		var rig := get_skeleton()
		if rig == null or chest < 0 or absf(angle) < 0.001:
			return
		var parent := rig.get_bone_parent(chest)
		var axis := (rig.global_basis.inverse() * (rig.get_parent() as Node3D).global_basis.x).normalized()
		if parent >= 0:
			axis = rig.get_bone_global_pose(parent).basis.orthonormalized().inverse() * axis
		rig.set_bone_pose_rotation(chest, Quaternion(axis.normalized(), angle) * rig.get_bone_pose_rotation(chest))

var aim_pitch_layer: LocalAimPitch
var aim_pitch := 0.0
var profile: AnimationProfile
var library: AnimationLibrary
var roles: Dictionary = {}          # role -> clip name in the library
var player: AnimationPlayer
var tree: AnimationTree
var gaits: Array[String] = []       # locomotion roles present: idle, then tier + direction
var gait_speed := {}                # role -> its clip's ground speed (m/s)
var directions := {}                # direction suffix present -> its angle (degrees, 0 forward, + right)
var gait := "idle"
var heading := ""                   # direction suffix of the current clip
var state := "ground"
var aiming := 0.0
var aim_target := 0.0
var speed := 0.0
var motion_scale := 1.0             # hip height: retargeted position tracks are in hip heights

## Builds the player and tree under `model`. Returns null when the model has no humanoid skeleton or the
## library has no idle clip, so the caller can keep its fallback animation.
static func attach(model: Node3D, shared: AnimationLibrary, use_profile: AnimationProfile) -> CharacterAnimator:
	if model == null or shared == null or use_profile == null:
		return null
	var rigs := model.find_children("*", "Skeleton3D", true, false)
	if rigs.is_empty() or (rigs[0] as Skeleton3D).find_bone(use_profile.root_bone) < 0:
		return null
	var found := use_profile.resolve(shared)
	if not found.has("idle"):
		return null
	var animator := CharacterAnimator.new()
	animator.name = "CharacterAnimator"
	animator.profile = use_profile
	animator.library = shared
	animator.roles = found
	animator.motion_scale = maxf((rigs[0] as Skeleton3D).motion_scale, 0.01)
	model.add_child(animator)
	animator.build(model)
	return animator

func build(model: Node3D) -> void:
	player = AnimationPlayer.new()
	player.name = "AnimationPlayer"
	model.add_child(player)
	player.root_node = player.get_path_to(model)
	player.add_animation_library(LIBRARY, library)
	tree = AnimationTree.new()
	tree.name = "AnimationTree"
	model.add_child(tree)
	tree.root_node = tree.get_path_to(model)
	tree.anim_player = tree.get_path_to(player)
	tree.tree_root = shared_graph()
	tree.active = true
	set_param("state/transition_request", "ground")
	set_param("gait/transition_request", "idle")
	if has_role("aim"):
		set_param("aim/blend_amount", 0.0)

func has_role(role: String) -> bool:
	return roles.has(role)

## Horizontal speed in m/s; the walk/run blend and stride rate follow it so the feet do not slide.
func move(horizontal_speed: float, grounded: bool, delta: float) -> void:
	move_local(Vector2(0.0, horizontal_speed), grounded, delta)

## Velocity in the character's own frame (x = to its right, y = forward), m/s. With backward and strafe
## clips the character backpedals and side-steps; otherwise only the speed is used.
func move_local(velocity: Vector2, grounded: bool, delta: float) -> void:
	if tree == null:
		return
	speed = velocity.length()
	if state != "dead" and state != "down":
		var wanted := "ground" if grounded or not has_role("air") else "air"
		if wanted != state:
			state = wanted
			set_param("state/transition_request", state)
	var next := gait_for(velocity)
	if next != gait:
		gait = next
		heading = gait_heading(gait)
		set_param("gait/transition_request", gait)
	var own := float(gait_speed.get(gait, 0.0))
	set_param("stride/scale", clampf(speed / own, profile.min_time_scale, profile.max_time_scale) if own > 0.05 and speed > STAND_SPEED else 1.0)
	if has_role("aim"):
		aiming = move_toward(aiming, aim_target, delta / maxf(profile.aim_blend, 0.001))
		set_param("aim/blend_amount", aiming)

## The one clip for this velocity: the nearest direction the pack has (forward, diagonals, sides, back),
## then the tier (walk / run / sprint) whose own speed needs the least rate change.
func gait_for(velocity: Vector2) -> String:
	if velocity.length() < STAND_SPEED or directions.is_empty():
		return "idle"
	var angle := atan2(velocity.x, velocity.y)
	var best_dir := ""
	var best_gap := INF
	for suffix in directions:
		var gap := rad_to_deg(absf(angle_difference(angle, deg_to_rad(float(directions[suffix])))))
		if suffix == heading and gait != "idle":
			gap -= TURN_HYSTERESIS
		if gap < best_gap:
			best_gap = gap
			best_dir = suffix
	var best := ""
	var best_cost := INF
	for tier in AnimationProfile.GAIT_TIERS:
		var role: String = tier + best_dir
		if not has_role(role):
			continue
		var own := float(gait_speed[role])
		var cost := absf(log(velocity.length() / own)) if own > 0.05 else 10.0
		if cost < best_cost:
			best_cost = cost
			best = role
	return best if best != "" else "idle"

func aim(on: bool) -> void:
	aim_target = 1.0 if on else 0.0

## Only the local gameplay hero gets an elevation layer. Remote characters and menu previews do
## not allocate it. Absence of a compatible chest leaves the authored animation untouched.
func set_local_aim_pitch(rig: Skeleton3D, wanted: float, delta: float) -> void:
	if not is_instance_valid(rig):
		return
	if state in ["dead", "down"] or is_playing("reload") or is_playing("interact"):
		wanted = 0.0
	aim_pitch = lerpf(aim_pitch, wanted, 1.0 - exp(-13.0 * delta))
	if absf(aim_pitch) < 0.002:
		aim_pitch = 0.0
		if is_instance_valid(aim_pitch_layer):
			aim_pitch_layer.active = false
		return
	if not is_instance_valid(aim_pitch_layer):
		var chest := rig.find_bone("Chest")
		if chest < 0:
			return
		aim_pitch_layer = LocalAimPitch.new()
		aim_pitch_layer.chest = chest
		rig.add_child(aim_pitch_layer)
	aim_pitch_layer.angle = aim_pitch
	aim_pitch_layer.active = true

## Plays a one-shot role (fire, reload, hit, interact, strike). `duration` > 0 stretches it to game timing.
func play(role: String, duration := -1.0) -> bool:
	if tree == null or state == "dead" or not has_role(role):
		return false
	var clip := library.get_animation(roles[role])
	set_param("%s_speed/scale" % role, clip.length / duration if duration > 0 else 1.0)
	set_param("%s/request" % role, AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)
	return true

func is_playing(role: String) -> bool:
	return tree != null and has_role(role) and bool(tree.get("parameters/%s/active" % role))

func die() -> void:
	if tree == null:
		return
	state = "dead"
	for role in Array(profile.upper_actions) + Array(profile.full_actions):
		if has_role(role):
			set_param("%s/request" % role, AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
	set_param("state/transition_request", "dead" if has_role("dead") else "ground")

## Knocked down and held there (the hunter's pin): lies on the death clip, or kneels where the pack has no
## death (the pistol pack). revive() gets the character up again.
func knock_down() -> void:
	if tree == null or state == "dead":
		return
	state = "down"
	set_param("state/transition_request", "down")

func revive() -> void:
	state = ""
	move(0.0, true, 0.0)

## Removes the player, the tree and this node at once (e.g. the character changed weapon and clip pack).
func detach() -> void:
	for node in [aim_pitch_layer, tree, player]:
		if is_instance_valid(node):
			node.get_parent().remove_child(node)
			node.free()
	tree = null
	player = null
	get_parent().remove_child(self)
	queue_free()

func set_param(path: String, value: Variant) -> void:
	tree.set("parameters/" + path, value)

func clip_speed(role: String) -> float:
	var clip := library.get_animation(roles[role])
	var measured := float(clip.get_meta("ground_speed", 0.0)) * motion_scale
	if measured > 0.05:
		return measured
	return float(profile.default_speed.get(role, 0.0))

func gait_heading(role: String) -> String:
	for tier in AnimationProfile.GAIT_TIERS:
		if role.begins_with(tier):
			return role.substr(tier.length())
	return ""

func shared_graph() -> AnimationNodeBlendTree:
	gaits.clear()
	gaits.append("idle")
	gait_speed["idle"] = 0.0
	for tier in AnimationProfile.GAIT_TIERS:
		for suffix in AnimationProfile.GAIT_DIRECTIONS:
			var role: String = tier + suffix
			if has_role(role):
				gaits.append(role)
				gait_speed[role] = clip_speed(role)
				directions[suffix] = AnimationProfile.GAIT_DIRECTIONS[suffix]
	var key := "%d:%d:%s" % [library.get_instance_id(), profile.get_instance_id(), gaits]
	if graph_cache.has(key):
		return graph_cache[key]
	var graph := AnimationNodeBlendTree.new()
	var x := 0.0
	var gait_node := AnimationNodeTransition.new()
	gait_node.xfade_time = profile.state_blend
	gait_node.input_count = gaits.size()
	gait_node.allow_transition_to_self = false
	for i in gaits.size():
		gait_node.set_input_name(i, gaits[i])
		graph.add_node(StringName(gaits[i] + "_clip"), clip_node(gaits[i]), Vector2(x - 200, i * 140))
	graph.add_node(&"gait", gait_node, Vector2(x, 0))
	for i in gaits.size():
		graph.connect_node(&"gait", i, StringName(gaits[i] + "_clip"))
	graph.add_node(&"stride", AnimationNodeTimeScale.new(), Vector2(x + 200, 0))
	graph.connect_node(&"stride", 0, &"gait")
	var last := &"stride"
	x += 400
	if has_role("aim"):
		var aim := AnimationNodeBlend2.new()
		filter_upper(aim)
		graph.add_node(&"aim", aim, Vector2(x, 0))
		graph.connect_node(&"aim", 0, last)
		graph.add_node(&"aim_pose", clip_node("aim"), Vector2(x - 200, 160))
		graph.connect_node(&"aim", 1, &"aim_pose")
		last = &"aim"
		x += 200
	for role in Array(profile.upper_actions) + Array(profile.full_actions):
		if not has_role(role):
			continue
		var shot := AnimationNodeOneShot.new()
		shot.fadein_time = profile.action_fade
		shot.fadeout_time = profile.action_fade
		if role in profile.upper_actions:
			filter_upper(shot)
		graph.add_node(StringName(role), shot, Vector2(x, 0))
		graph.add_node(StringName(role + "_clip"), clip_node(role), Vector2(x - 200, 160))
		graph.add_node(StringName(role + "_speed"), AnimationNodeTimeScale.new(), Vector2(x - 20, 160))
		graph.connect_node(StringName(role + "_speed"), 0, StringName(role + "_clip"))
		graph.connect_node(StringName(role), 0, last)
		graph.connect_node(StringName(role), 1, StringName(role + "_speed"))
		last = StringName(role)
		x += 220
	var states := AnimationNodeTransition.new()
	states.xfade_time = profile.state_blend
	states.input_count = 4
	for i in 4:
		states.set_input_name(i, ["ground", "air", "dead", "down"][i])
	states.allow_transition_to_self = false
	graph.add_node(&"state", states, Vector2(x, 0))
	graph.connect_node(&"state", 0, last)
	graph.add_node(&"air_clip", clip_node("air" if has_role("air") else "idle"), Vector2(x - 200, 200))
	graph.connect_node(&"state", 1, &"air_clip")
	graph.add_node(&"dead_clip", clip_node("dead" if has_role("dead") else "idle"), Vector2(x - 200, 360))
	graph.connect_node(&"state", 2, &"dead_clip")
	var down := "dead" if has_role("dead") else ("kneel" if has_role("kneel") else "idle")
	graph.add_node(&"down_clip", clip_node(down), Vector2(x - 200, 520))
	graph.connect_node(&"state", 3, &"down_clip")
	graph.connect_node(&"output", 0, &"state")
	graph_cache[key] = graph
	return graph

func clip_node(role: String) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = StringName("%s/%s" % [LIBRARY, roles[role]])
	return node

func filter_upper(node: AnimationNode) -> void:
	node.filter_enabled = true
	var skeleton_path := skeleton_track_prefix()
	for bone in profile.upper_body:
		node.set_filter_path(NodePath("%s:%s" % [skeleton_path, bone]), true)

## Node part of the library's bone tracks ("%GeneralSkeleton" after humanoid retargeting).
func skeleton_track_prefix() -> String:
	var clip := library.get_animation(roles["idle"])
	for t in clip.get_track_count():
		var path := String(clip.track_get_path(t))
		if path.contains(":"):
			return path.get_slice(":", 0)
	return "%GeneralSkeleton"
